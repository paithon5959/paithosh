import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.WindowManager

Scope {
    id: adapter

    required property var service

    readonly property string _cfgScript: Quickshell.shellDir + "/scripts/wm/mango_adapter.py"
    property int _activeTag: 1
    property var _occupiedTags: ({})

    Component.onCompleted: {
        versionProc.running = true;
        visualReadProc.running = true;
        tagWatchProc.running = true;
    }

    Process {
        id: versionProc
        command: ["sh", "-c", "mango -v 2>/dev/null | head -n1"]
        stdout: StdioCollector {
            onStreamFinished: {
                const v = (this.text || "").trim();
                service.compositorVersion = (v !== "" ? v : "MangoWM") + " (Wayland • wlroots)";
            }
        }
    }

    Process {
        id: visualReadProc
        command: ["python3", adapter._cfgScript, "read-visual"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const cfg = JSON.parse(this.text);
                    if (typeof cfg.animationsEnabled === "boolean") service.animationsEnabled = cfg.animationsEnabled;
                    if (typeof cfg.blurEnabled === "boolean") service.blurEnabled = cfg.blurEnabled;
                    if (typeof cfg.blurSize === "number") service.blurSize = cfg.blurSize;
                    if (typeof cfg.blurPasses === "number") service.blurPasses = cfg.blurPasses;
                    if (typeof cfg.gapsIn === "number") service.gapsIn = cfg.gapsIn;
                    if (typeof cfg.gapsOut === "number") service.gapsOut = cfg.gapsOut;
                    if (typeof cfg.borderSize === "number") service.borderSize = cfg.borderSize;
                    if (typeof cfg.cornerRounding === "number") service.cornerRounding = cfg.cornerRounding;
                    if (typeof cfg.shadowEnabled === "boolean") service.shadowEnabled = cfg.shadowEnabled;
                    if (typeof cfg.inactiveOpacity === "number") service.inactiveOpacity = cfg.inactiveOpacity;
                    if (typeof cfg.layoutName === "string") service.layoutName = (cfg.layoutName === "floating") ? "floating" : "tiling";
                } catch (e) {}
            }
        }
    }

    // Watch MangoWM tag/event stream via mmsg -w when available
    Process {
        id: tagWatchProc
        command: ["sh", "-c", "command -v mmsg >/dev/null 2>&1 && exec mmsg -w -t || true"]
        stdout: SplitParser {
            onRead: (line) => {
                const parts = String(line || "").trim().split(/\s+/);
                // Format typically: "<monitor> tag <idx> <state> <clients> <focused>"
                for (let i = 0; i + 2 < parts.length; ++i) {
                    if (parts[i] === "tag") {
                        const tagIdx = parseInt(parts[i + 1], 10);
                        const state = parseInt(parts[i + 2], 10);
                        if (tagIdx >= 1 && tagIdx <= 10) {
                            if (state === 1) {
                                if (adapter._activeTag !== tagIdx) {
                                    adapter._activeTag = tagIdx;
                                    service.workspaceEvent(String(tagIdx));
                                }
                            }
                            service.overviewChanged();
                        }
                        break;
                    }
                }
            }
        }
    }

    function workspaceIdFor(_screen) {
        if (WindowManager && WindowManager.windowsets) {
            const list = WindowManager.windowsets;
            for (let i = 0; i < list.length; ++i) {
                if (list[i] && list[i].active) return i + 1;
            }
        }
        return _activeTag;
    }

    function workspaceIdsFor(_screen) {
        return [1, 2, 3, 4, 5, 6, 7, 8, 9];
    }

    function switchWorkspace(id) {
        const ws = Math.max(1, Math.min(9, id));
        _activeTag = ws;
        service.previewWs = ws;
        Quickshell.execDetached(["mmsg", "-s", "-t", String(ws)]);
        service.workspaceEvent(String(ws));
    }

    function moveWindowToWorkspace(wsId) {
        const ws = Math.max(1, Math.min(9, wsId));
        Quickshell.execDetached(["mmsg", "-d", "tag," + ws]);
    }

    function workspacesMeta() {
        const out = [];
        for (let i = 1; i <= 9; ++i) {
            out.push({
                id: i,
                name: String(i),
                isFocused: i === _activeTag,
                monitorName: ""
            });
        }
        return out;
    }

    function persistDisplay(output, mode, pos, scale, transform) {
        Quickshell.execDetached(["python3", _cfgScript, "apply-display", output, mode, pos, String(scale), String(transform)]);
    }

    function _writeVisual(extra) {
        const payload = Object.assign({
            gapsIn: service.gapsIn,
            gapsOut: service.gapsOut,
            borderSize: service.borderSize,
            cornerRounding: service.cornerRounding,
            shadowEnabled: service.shadowEnabled,
            inactiveOpacity: service.inactiveOpacity,
            blurEnabled: service.blurEnabled,
            blurSize: service.blurSize,
            blurPasses: service.blurPasses,
            animationsEnabled: service.animationsEnabled,
            layoutName: service.layoutName
        }, extra || {});
        Quickshell.execDetached(["python3", _cfgScript, "write-visual", JSON.stringify(payload)]);
    }

    function syncThemeColors(c) { _writeVisual({ themeColors: c }); }
    function setAnimationsEnabled() { _writeVisual({}); }
    function setBlurConfig() { _writeVisual({}); }
    function setGapsAndBorder() { _writeVisual({}); }
    function setDecoration() { _writeVisual({}); }
    function setLayout() { _writeVisual({}); }

    function reloadCompositor() {
        Quickshell.execDetached(["mmsg", "-d", "reload_config"]);
    }

    function exitCompositor() {
        Quickshell.execDetached(["sh", "-c", "mmsg -d quit 2>/dev/null || loginctl terminate-user \"$USER\""]);
    }
}
