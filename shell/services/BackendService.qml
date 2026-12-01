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
    readonly property bool usingRust: available

    property bool needsRebuild: false
    property string staleReason: ""
    property bool paishoNeedsRebuild: false
    property string paishoStaleReason: ""
    property bool sysBinOutdated: false
    property bool usingFallback: false
    property bool cargoAvailable: true
    property bool msrvOk: true
    property bool linkerOk: true
    property string rustcVersion: ""
    property int generation: 0

    signal backendUpdated()

    Component.onCompleted: refresh()

    function refresh(onDone, forceNotify) {
        const cb = typeof onDone === "function" ? onDone : null;
        if (_envBin !== "") {
            const wasReady = root.ready;
            const changed = root.binPath !== _envBin || Boolean(forceNotify);
            binPath = _envBin;
            needsRebuild = false;
            staleReason = "";
            paishoNeedsRebuild = false;
            paishoStaleReason = "";
            sysBinOutdated = false;
            usingFallback = false;
            ready = true;
            if (wasReady && changed) {
                generation += 1;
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

    function cmd(subcmd, args) {
        const extra = Array.isArray(args) ? args : [];
        return [binPath !== "" ? binPath : "paithosh", subcmd].concat(extra);
    }

    function cursorDaemonCmd(args) {
        return cmd("cursor-daemon", args);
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
            "  if [ -x \"$p\" ] && \"$p\" --version >/dev/null 2>&1; then chosen=\"$p\"; break; fi; " +
            "done; " +
            "if [ -z \"$chosen\" ]; then " +
            "  w=\"$(command -v paithosh 2>/dev/null || true)\"; " +
            "  if [ -n \"$w\" ] && [ -x \"$w\" ] && \"$w\" --version >/dev/null 2>&1; then chosen=\"$w\"; fi; " +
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
                    root.usingFallback = Boolean(d.usingFallback);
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
                root.binPath = raw;
                root.usingFallback = false;
                root.needsRebuild = (raw === "");
                root.staleReason = (raw === "") ? "missing" : "";
                root.paishoNeedsRebuild = false;
                root.paishoStaleReason = "";
                root.sysBinOutdated = false;
                root.cargoAvailable = true;
                root.msrvOk = true;
                root.linkerOk = true;
                root.rustcVersion = "";
            }

            root.ready = true;
            if (wasReady && root.binPath !== "" && (force || root.binPath !== prevBin || root.needsRebuild !== prevNeedsRebuild)) {
                root.generation += 1;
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
}
