pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string shellDir: Quickshell.shellDir
    readonly property string repoRoot: (Quickshell.env("PAISHO_REPO_ROOT") || "").trim() || shellDir.replace(/\/shell\/?$/, "")
    readonly property string homeDir: Quickshell.env("HOME") || "/tmp"
    readonly property string _envBin: (Quickshell.env("PAITHOSH_BIN") || "").trim()

    property string binPath: ""
    property bool ready: false
    readonly property bool available: binPath !== ""

    property bool needsRebuild: false
    property string staleReason: ""
    property bool paishoNeedsRebuild: false
    property string paishoStaleReason: ""
    property bool sysBinOutdated: false
    property bool cargoAvailable: true
    property bool msrvOk: true
    property bool linkerOk: true
    property string rustcVersion: ""

    signal backendUpdated()
    signal daemonStarted()

    property var _daemonWorkers: ({})
    readonly property bool daemonRunning: daemonProc.running

    Component.onCompleted: refresh()

    function _ensureDaemonProc() {
        if (!ready || !available) return;
        if (Object.keys(_daemonWorkers).length === 0) return;
        if (!daemonProc.running) {
            daemonProc.command = internalCmd("daemon", []);
            daemonProc.running = true;
        }
    }

    function _replayDaemonWorkers() {
        if (!daemonProc.running) return;
        const ids = Object.keys(_daemonWorkers);
        for (let i = 0; i < ids.length; ++i) {
            const id = ids[i];
            const spec = _daemonWorkers[id];
            if (!spec) continue;
            daemonProc.write(JSON.stringify({ op: "start", id: id, args: spec.args || [] }) + "\n");
        }
        daemonStarted();
    }

    function startWorker(id, args, onLine, onExit) {
        const key = String(id || "");
        if (key === "") return;
        const specArgs = Array.isArray(args) ? args : [];
        _daemonWorkers[key] = {
            args: specArgs,
            onLine: typeof onLine === "function" ? onLine : null,
            onExit: typeof onExit === "function" ? onExit : null
        };
        if (daemonProc.running) {
            daemonProc.write(JSON.stringify({ op: "start", id: key, args: specArgs }) + "\n");
        } else {
            _ensureDaemonProc();
        }
    }

    function stopWorker(id) {
        const key = String(id || "");
        if (key === "" || !_daemonWorkers[key]) return;
        delete _daemonWorkers[key];
        if (daemonProc.running) {
            daemonProc.write(JSON.stringify({ op: "stop", id: key }) + "\n");
        }
    }

    function sendWorker(id, line) {
        const key = String(id || "");
        if (key === "" || !daemonProc.running || !_daemonWorkers[key]) return false;
        daemonProc.write(JSON.stringify({ op: "send", id: key, line: String(line) }) + "\n");
        return true;
    }

    function isWorkerRunning(id) {
        return Boolean(_daemonWorkers[String(id || "")]) && daemonProc.running;
    }

    onReadyChanged: {
        if (ready && available) _ensureDaemonProc();
    }

    onBackendUpdated: {
        if (!available) return;
        daemonRestartTimer.stop();
        if (daemonProc.running) {
            daemonProc.running = false;
        }
        if (Object.keys(_daemonWorkers).length > 0) {
            daemonRestartTimer.restart();
        }
    }

    function _resetStatus(bin, missing) {
        binPath = bin;
        needsRebuild = missing;
        staleReason = missing ? "missing" : "";
        paishoNeedsRebuild = false;
        paishoStaleReason = "";
        sysBinOutdated = false;
        cargoAvailable = true;
        msrvOk = true;
        linkerOk = true;
        rustcVersion = "";
    }

    function refresh(onDone, forceNotify) {
        const cb = typeof onDone === "function" ? onDone : null;
        if (_envBin !== "") {
            const wasReady = root.ready;
            const changed = root.binPath !== _envBin || Boolean(forceNotify);
            _resetStatus(_envBin, false);
            ready = true;
            if (wasReady && changed) {
                backendUpdated();
            }
            if (cb) cb(true);
            return;
        }
        if (cb) probeProc._callbacks.push(cb);
        if (forceNotify) probeProc._forceNotify = true;
        if (probeProc.running) return;
        probeProc.outBuf = "";
        probeProc._stdoutDone = false;
        probeProc._exited = false;
        probeProc.running = true;
    }

    function internalCmd(subcmd, args) {
        const extra = Array.isArray(args) ? args : [];
        return [binPath !== "" ? binPath : "paithosh", "__internal", subcmd].concat(extra);
    }

    function cmd(subcmd, args) {
        return internalCmd(subcmd, args);
    }

    function cursorDaemonCmd(args) {
        return internalCmd("cursor-daemon", args);
    }

    Process {
        id: probeProc
        property string outBuf: ""
        property bool _stdoutDone: false
        property bool _exited: false
        property bool _forceNotify: false
        property var _callbacks: []

        command: [
            "sh", "-c",
            "if [ -f \"$1/installer/lib/build-native.sh\" ]; then " +
            "  exec bash \"$1/installer/lib/build-native.sh\" --repo-root \"$1\" --status-json; " +
            "fi; " +
            "chosen=''; " +
            "for p in \"$1/backend/target/release/paithosh\" \"$2/.local/bin/paithosh\" \"/usr/local/bin/paithosh\"; do " +
            "  if [ -x \"$p\" ] && \"$p\" --help >/dev/null 2>&1; then chosen=\"$p\"; break; fi; " +
            "done; " +
            "if [ -z \"$chosen\" ]; then " +
            "  w=\"$(command -v paithosh 2>/dev/null || true)\"; " +
            "  if [ -n \"$w\" ] && [ -x \"$w\" ] && \"$w\" --help >/dev/null 2>&1; then chosen=\"$w\"; fi; " +
            "fi; " +
            "printf '%s' \"$chosen\"",
            "sh", root.repoRoot, root.homeDir
        ]

        function tryFinish() {
            if (!_stdoutDone || !_exited) return;
            _exited = false;
            const raw = (outBuf || "").trim();
            const prevBin = root.binPath;
            const wasReady = root.ready;
            const prevNeedsRebuild = root.needsRebuild;
            const force = probeProc._forceNotify;
            probeProc._forceNotify = false;

            if (raw.startsWith("{")) {
                try {
                    const d = JSON.parse(raw);
                    root.binPath = String(d.binPath || "");
                    root.needsRebuild = Boolean(d.paithoshNeedsRebuild);
                    root.staleReason = String(d.paithoshStaleReason || "");
                    root.paishoNeedsRebuild = Boolean(d.paishoNeedsRebuild);
                    root.paishoStaleReason = String(d.paishoStaleReason || "");
                    root.sysBinOutdated = Boolean(d.sysPaithoshStale || d.sysPaishoStale);
                    root.cargoAvailable = (d.cargoOk === undefined) ? true : Boolean(d.cargoOk);
                    root.msrvOk = (d.msrvOk === undefined) ? true : Boolean(d.msrvOk);
                    root.linkerOk = (d.linkerOk === undefined) ? true : Boolean(d.linkerOk);
                    root.rustcVersion = String(d.rustcVersion || "");
                } catch (e) {
                    root.binPath = "";
                }
            } else {
                _resetStatus(raw, raw === "");
            }

            root.ready = true;
            if (wasReady && root.binPath !== "" && (force || root.binPath !== prevBin || root.needsRebuild !== prevNeedsRebuild)) {
                root.backendUpdated();
            }

            const cbs = probeProc._callbacks.slice();
            probeProc._callbacks = [];
            for (let i = 0; i < cbs.length; ++i) {
                try {
                    cbs[i](root.available);
                } catch (e) {}
            }
        }

        stdout: StdioCollector {
            onStreamFinished: {
                probeProc.outBuf = text || "";
                probeProc._stdoutDone = true;
                probeProc.tryFinish();
            }
        }
        onExited: {
            probeProc._exited = true;
            probeProc.tryFinish();
        }
    }

    Timer {
        id: daemonRestartTimer
        interval: 250
        repeat: false
        onTriggered: root._ensureDaemonProc()
    }

    Process {
        id: daemonProc
        running: false
        stdinEnabled: true
        onStarted: root._replayDaemonWorkers()
        stdout: SplitParser {
            onRead: function(line) {
                const raw = String(line || "");
                const tab = raw.indexOf("\t");
                if (tab <= 0) return;
                const id = raw.slice(0, tab);
                const payload = raw.slice(tab + 1);
                const spec = root._daemonWorkers[id];
                if (!spec) return;
                if (payload === "__PANIC__") {
                    if (spec.onExit) spec.onExit();
                    return;
                }
                if (payload.startsWith("__EXIT__\t")) {
                    const code = parseInt(payload.slice(9), 10);
                    delete root._daemonWorkers[id];
                    if (spec.onExit) spec.onExit(isNaN(code) ? -1 : code);
                    return;
                }
                if (spec.onLine) spec.onLine(payload);
            }
        }
        onExited: {
            const ids = Object.keys(root._daemonWorkers);
            for (let i = 0; i < ids.length; ++i) {
                const spec = root._daemonWorkers[ids[i]];
                if (spec && spec.onExit) spec.onExit();
            }
            if (root.ready && root.available && ids.length > 0) {
                daemonRestartTimer.restart();
            }
        }
    }
}
