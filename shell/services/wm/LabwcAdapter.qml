import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.WindowManager

Scope {
    id: adapter

    required property var service

    readonly property string _cfgScript: Quickshell.shellDir + "/scripts/wm/labwc_adapter.py"

    Component.onCompleted: {
        versionProc.running = true;
    }

    Process {
        id: versionProc
        command: ["sh", "-c", "labwc --version 2>/dev/null | head -n1"]
        stdout: StdioCollector {
            onStreamFinished: {
                const v = (this.text || "").trim();
                service.compositorVersion = (v !== "" ? v : "Labwc") + " (Wayland • wlroots)";
            }
        }
    }

    Connections {
        target: WindowManager
        function onWindowsetsChanged() {
            service.overviewChanged();
        }
    }

    function _parseWsNum(ws, fallbackIdx) {
        const s = String(ws.name || ws.id || "");
        const m = s.match(/(\d+)/);
        if (m) return parseInt(m[1], 10);
        return fallbackIdx + 1;
    }

    function workspaceIdFor(screen) {
        if (WindowManager && WindowManager.windowsets) {
            const proj = screen ? WindowManager.screenProjection(screen) : null;
            const list = (proj && proj.windowsets && proj.windowsets.length > 0) ? proj.windowsets : WindowManager.windowsets;
            for (let i = 0; i < list.length; ++i) {
                if (list[i] && list[i].active) return _parseWsNum(list[i], i);
            }
        }
        return service.previewWs;
    }

    function workspaceIdsFor(screen) {
        if (WindowManager && WindowManager.windowsets && WindowManager.windowsets.length > 0) {
            const proj = screen ? WindowManager.screenProjection(screen) : null;
            const list = (proj && proj.windowsets && proj.windowsets.length > 0) ? proj.windowsets : WindowManager.windowsets;
            const ids = [];
            for (let i = 0; i < list.length; ++i) {
                if (list[i]) ids.push(_parseWsNum(list[i], i));
            }
            if (ids.length > 0) return ids;
        }
        return [1, 2, 3, 4];
    }

    function switchWorkspace(id) {
        const target = Math.max(1, Math.min(10, id));
        service.previewWs = target;
        if (WindowManager && WindowManager.windowsets) {
            const list = WindowManager.windowsets;
            for (let i = 0; i < list.length; ++i) {
                const ws = list[i];
                if (ws && _parseWsNum(ws, i) === target && ws.canActivate) {
                    ws.activate();
                    service.workspaceEvent(String(target));
                    return;
                }
            }
        }
    }

    function workspacesMeta() {
        const out = [];
        if (WindowManager && WindowManager.windowsets && WindowManager.windowsets.length > 0) {
            const list = WindowManager.windowsets;
            for (let i = 0; i < list.length; ++i) {
                const ws = list[i];
                if (!ws) continue;
                const num = _parseWsNum(ws, i);
                const scr = (ws.projection && ws.projection.screens && ws.projection.screens.length > 0)
                    ? ws.projection.screens[0].name : "";
                out.push({
                    id: num,
                    name: ws.name ? String(ws.name) : String(num),
                    isFocused: Boolean(ws.active),
                    monitorName: scr
                });
            }
        }
        return out;
    }

    function persistDisplay(output, mode, pos, scale, transform) {
        Quickshell.execDetached(["python3", _cfgScript, "apply-display", output, mode, pos, String(scale), String(transform)]);
    }

    function syncThemeColors(c) {
        Quickshell.execDetached(["python3", _cfgScript, "write-visual", JSON.stringify({ themeColors: c })]);
    }

    function reloadCompositor() {
        Quickshell.execDetached(["labwc", "--reconfigure"]);
    }

    function exitCompositor() {
        Quickshell.execDetached(["sh", "-c", "labwc --exit 2>/dev/null || loginctl terminate-user \"$USER\""]);
    }
}
