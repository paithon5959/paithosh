pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string shellDir: Quickshell.shellDir
    readonly property string repoRoot: shellDir.replace(/\/shell\/?$/, "")
    readonly property string homeDir: Quickshell.env("HOME") || "/tmp"
    readonly property string _envBin: (Quickshell.env("PAITHOSH_BIN") || "").trim()

    property string binPath: ""
    property bool ready: false
    readonly property bool available: binPath !== ""
    readonly property bool usingRust: available

    Component.onCompleted: refresh()

    function refresh() {
        if (_envBin !== "") {
            binPath = _envBin;
            ready = true;
            return;
        }
        probeProc.outBuf = "";
        probeProc.running = false;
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
        command: [
            "sh", "-c",
            "for p in \"$1/backend/target/release/paithosh\" \"$2/.local/bin/paithosh\" \"/usr/local/bin/paithosh\"; do " +
            "  if [ -x \"$p\" ]; then printf '%s' \"$p\"; exit 0; fi; " +
            "done; " +
            "command -v paithosh 2>/dev/null || true",
            "sh", root.repoRoot, root.homeDir
        ]
        stdout: StdioCollector {
            onStreamFinished: probeProc.outBuf = text || ""
        }
        onExited: {
            root.binPath = (probeProc.outBuf || "").trim();
            root.ready = true;
        }
    }
}
