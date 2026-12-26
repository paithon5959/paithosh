import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root

    required property var api
    required property string moduleId
    required property string moduleDir

    readonly property string scriptPath: moduleDir + "/scripts/paithosh-automation.py"

    property var presets: []
    property var settings: ({
        keybindsEnabled: true,
        modifier: "SUPER + ALT",
        closeKey: "X",
        stashWorkspace: "special:paithosh_auto_stash",
        focusFirstWorkspace: true
    })
    property var session: null
    readonly property string activePresetId: (session && session.activePresetId) ? String(session.activePresetId) : ""

    property bool busy: false
    property string statusMessage: ""
    property string statusTone: "" // "" | "ok" | "warn"
    property int revision: 0

    property var _activeProcs: []
    property bool _destroyed: false

    function _applyPayload(payload, okMsg) {
        if (!payload || typeof payload !== "object") return;
        if (Array.isArray(payload.presets)) {
            presets = payload.presets;
        }
        if (payload.settings && typeof payload.settings === "object") {
            settings = payload.settings;
        }
        session = (payload.session && typeof payload.session === "object" && payload.session.activePresetId)
            ? payload.session
            : null;
        revision += 1;
        _syncSplitPill();

        if (payload.error) {
            statusMessage = String(payload.error);
            statusTone = "warn";
        } else if (okMsg) {
            statusMessage = okMsg;
            statusTone = "ok";
        }
    }

    function _syncSplitPill() {
        if (_destroyed || !api) return;
        if (session && session.activePresetId) {
            api.setSplitPill(moduleId, {
                icon: String(session.activePresetIcon || "bolt"),
                text: String(session.activePresetName || "Preset"),
                tone: "accent",
                onClick: function() {
                    api.openModule(moduleId);
                }
            });
        } else {
            api.clearSplitPill(moduleId);
        }
    }

    function _runScript(args, stdinText, okMsg, cb) {
        if (_destroyed) return;
        const cmd = ["python3", scriptPath].concat(args || []);
        const proc = procComp.createObject(root, {
            _cmd: cmd,
            _stdin: stdinText !== undefined && stdinText !== null ? String(stdinText) : "",
            _okMsg: okMsg || "",
            _cb: cb || null
        });
        if (!proc) return;
        _activeProcs = _activeProcs.concat([proc]);
        busy = true;
        proc.running = true;
        if (proc._stdin !== "") {
            proc.write(proc._stdin);
            proc.stdinEnabled = false;
        }
    }

    function refresh() {
        _runScript(["status"], null, "", function(ok, data) {
            if (ok && data) _applyPayload(data, "");
        });
    }

    function saveAll(nextPresets, nextSettings, okMsg) {
        const body = JSON.stringify({
            presets: Array.isArray(nextPresets) ? nextPresets : presets,
            settings: nextSettings || settings
        });
        _runScript(
            ["save", "--stdin", "--script-path", scriptPath, "--shell-dir", api.shellDir],
            body,
            okMsg || "Saved",
            function(ok, data) {
                if (ok && data) _applyPayload(data, okMsg || "Saved");
            }
        );
    }

    function activatePreset(presetId) {
        const pid = String(presetId || "").trim();
        if (pid === "") return;
        _runScript(
            ["activate", "--id", pid, "--shell-dir", api.shellDir],
            null,
            "Preset active",
            function(ok, data) {
                if (data) _applyPayload(data, ok ? "Preset active" : "");
            }
        );
    }

    function closeActivePreset() {
        _runScript(
            ["close", "--shell-dir", api.shellDir],
            null,
            "Windows restored",
            function(ok, data) {
                if (data) _applyPayload(data, ok ? "Windows restored" : "");
            }
        );
    }

    function captureCurrentLayout(presetName, cb) {
        _runScript(
            ["capture", "--name", String(presetName || "Captured Layout")],
            null,
            "",
            function(ok, data) {
                if (cb) cb(ok, data);
            }
        );
    }

    function syncBinds(clearOnly) {
        const args = ["sync-binds", "--script-path", scriptPath, "--shell-dir", api.shellDir];
        if (clearOnly) args.push("--clear");
        _runScript(args, null, clearOnly ? "Keybinds cleared" : "Keybinds synced", function(ok) {
            if (ok) {
                statusMessage = clearOnly ? "Keybinds cleared" : "Keybinds synced";
                statusTone = "ok";
            }
        });
    }

    Component.onCompleted: {
        if (api) {
            api.on("automation:sync", moduleId, function() {
                root.refresh();
            });
        }
        refresh();
    }

    Component.onDestruction: {
        _destroyed = true;
        const list = _activeProcs.slice();
        _activeProcs = [];
        for (let i = 0; i < list.length; ++i) {
            const p = list[i];
            if (p) {
                try { p.running = false; p.destroy(); } catch (e) {}
            }
        }
        if (api) {
            api.cleanupModule(moduleId);
        }
    }

    Component {
        id: procComp
        Process {
            id: p
            property var _cmd: []
            property string _stdin: ""
            property string _okMsg: ""
            property var _cb: null
            property string _out: ""
            property string _err: ""
            property bool _outDone: false
            property bool _errDone: false
            property bool _exited: false
            property int _code: -1

            command: _cmd
            stdinEnabled: _stdin !== ""

            function _finish() {
                if (!_outDone || !_errDone || !_exited) return;
                _exited = false;
                root._activeProcs = root._activeProcs.filter(function(item) { return item !== p; });
                root.busy = root._activeProcs.length > 0;
                let parsed = null;
                const trimmed = _out.trim();
                if (trimmed !== "") {
                    try { parsed = JSON.parse(trimmed); } catch (e) {}
                }
                const ok = (_code === 0);
                if (!ok && (!parsed || !parsed.error)) {
                    root.statusMessage = _err.trim() || ("Command failed (" + _code + ")");
                    root.statusTone = "warn";
                }
                if (_cb) _cb(ok, parsed);
                p.destroy();
            }

            stdout: StdioCollector {
                onStreamFinished: {
                    p._out = text || "";
                    p._outDone = true;
                    p._finish();
                }
            }
            stderr: StdioCollector {
                onStreamFinished: {
                    p._err = text || "";
                    p._errDone = true;
                    p._finish();
                }
            }
            onExited: function(exitCode) {
                p._code = exitCode;
                p._exited = true;
                p._finish();
            }
        }
    }
}
