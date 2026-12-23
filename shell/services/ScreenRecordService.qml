pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property string phase: "idle"           // "idle" | "recording" | "stopping" | "finishing"
    readonly property bool recording: phase === "recording"
    property int elapsedSeconds: 0
    property string currentTempPath: ""
    property bool recordAudio: true
    property bool recordMic: false
    property bool duckAudio: true
    property string preset: "standard"      // "standard" | "low" | "high" | "custom"
    property string resolution: "native"    // "native" | "1080p" | "720p" | "480p"
    property int fps: 30
    property string codec: "auto"           // "auto" | "h264_vaapi" | "hevc_vaapi" | "h264_nvenc" | "hevc_nvenc" | "libx264" | "libx265"
    property var availableCodecs: ["auto"]
    property bool codecsLoaded: false
    property string saveDir: ""

    property int _sessionSeq: 0
    property string _lastError: ""
    property bool _stopRequested: false

    readonly property string formattedTime: {
        const mins = Math.floor(elapsedSeconds / 60);
        const secs = elapsedSeconds % 60;
        const mm = mins < 10 ? "0" + mins : String(mins);
        const ss = secs < 10 ? "0" + secs : String(secs);
        return mm + ":" + ss;
    }

    signal finished(string action, string path, string sizeText)
    signal failed(string reason)

    readonly property string _scriptPath: decodeURIComponent(Qt.resolvedUrl("../scripts/screen-record.sh").toString().replace(/^file:\/\//, ""))

    function refreshCodecs() {
        if (codecProbeProc.running) return;
        codecProbeProc._out = "";
        codecProbeProc._outDone = false;
        codecProbeProc._exited = false;
        codecProbeProc.command = [_scriptPath, "codecs"];
        codecProbeProc.running = true;
    }

    function toggle() {
        if (phase === "recording") {
            stop();
        } else if (phase === "idle" && !recordProc.running && !finishProc.running) {
            start();
        }
    }

    function start() {
        if (phase !== "idle" || recordProc.running || finishProc.running) return;
        _sessionSeq += 1;
        const stamp = Qt.formatDateTime(new Date(), "yyyyMMdd-HHmmss-zzz");
        const recDir = Quickshell.env("XDG_RUNTIME_DIR") || "/tmp";
        currentTempPath = recDir + "/paithosh-rec-" + stamp + "-" + _sessionSeq + ".mp4";
        elapsedSeconds = 0;
        _lastError = "";
        _stopRequested = false;
        phase = "recording";
        recordProc.command = [
            _scriptPath, "start", currentTempPath,
            recordAudio ? "1" : "0",
            recordMic ? "1" : "0",
            String(fps),
            resolution,
            preset,
            codec,
            duckAudio ? "1" : "0"
        ];
        SoundService.playRecordStart();
        startDelayTimer.restart();
    }

    function stop() {
        if (phase !== "recording") return;
        _stopRequested = true;
        startDelayTimer.stop();
        elapsedTimer.stop();
        if (ClipboardService.macroPhase !== "recording") {
            SoundService.playRecordStop();
        }
        if (!recordProc.running) {
            phase = "idle";
            currentTempPath = "";
            _stopRequested = false;
            return;
        }
        phase = "stopping";
        stopWatchdog.restart();
        if (currentTempPath !== "") {
            Quickshell.execDetached([_scriptPath, "stop", currentTempPath]);
        } else if (recordProc.running) {
            recordProc.running = false;
        }
    }

    Timer {
        id: startDelayTimer
        interval: 650
        repeat: false
        onTriggered: {
            if (root.phase === "recording" && !root._stopRequested && !recordProc.running) {
                elapsedTimer.restart();
                recordProc.running = true;
            }
        }
    }

    Timer {
        id: elapsedTimer
        interval: 1000
        repeat: true
        onTriggered: {
            if (root.recording) {
                root.elapsedSeconds += 1;
            }
        }
    }

    Timer {
        id: stopWatchdog
        interval: 5500
        repeat: false
        onTriggered: {
            if (root.phase !== "stopping") return;
            if (recordProc.running) {
                recordProc.running = false;
            }
            if (!recordProc.running && root.phase === "stopping") {
                root.phase = "idle";
                root.currentTempPath = "";
                root._stopRequested = false;
                root.failed("Recording stop timed out");
            }
        }
    }

    Process {
        id: recordProc
        stdout: SplitParser {
            onRead: data => {
                const line = data.trim();
                if (line.indexOf("ERROR|") === 0) {
                    root._lastError = line.slice(6).trim();
                }
            }
        }
        onExited: (code, status) => {
            stopWatchdog.stop();
            elapsedTimer.stop();

            const finishedPath = root.currentTempPath;
            const wasStopped = root._stopRequested;
            const errText = root._lastError;

            root.currentTempPath = "";
            root._stopRequested = false;
            root._lastError = "";

            if (!wasStopped && (code !== 0 || errText !== "")) {
                root.phase = "idle";
                root.failed(errText !== "" ? errText : "Recording failed");
                return;
            }

            if (finishedPath !== "") {
                root.phase = "finishing";
                finishProc._out = "";
                finishProc._outDone = false;
                finishProc._exited = false;
                finishProc.command = [root._scriptPath, "finish", finishedPath, root.saveDir];
                finishWatchdog.restart();
                finishProc.running = true;
            } else {
                root.phase = "idle";
            }
        }
    }

    Timer {
        id: finishWatchdog
        interval: 15000
        repeat: false
        onTriggered: {
            if (root.phase !== "finishing") return;
            if (finishProc.running) {
                finishProc.running = false;
            }
            root.phase = "idle";
            root.failed("Recording finalize timed out");
        }
    }

    Process {
        id: finishProc
        property string _out: ""
        property bool _outDone: false
        property bool _exited: false

        function _finalize() {
            if (!_outDone || !_exited) return;
            _exited = false;
            finishWatchdog.stop();
            root.phase = "idle";
            const line = finishProc._out;
            if (!line) {
                root.failed("Recording failed");
                return;
            }
            const parts = line.split("|");
            const action = parts[0] || "";
            const path = parts[1] || "";
            const sizeText = parts[2] || "";
            if (action === "SAVED" || action === "COPIED") {
                root.finished(action, path, sizeText);
            } else {
                root.failed("Recording empty");
            }
        }

        stdout: StdioCollector {
            onStreamFinished: {
                finishProc._out = (text || "").trim();
                finishProc._outDone = true;
                finishProc._finalize();
            }
        }
        onExited: (code, status) => {
            finishProc._exited = true;
            finishProc._finalize();
        }
    }

    Process {
        id: codecProbeProc
        property string _out: ""
        property bool _outDone: false
        property bool _exited: false

        function _finalize() {
            if (!_outDone || !_exited) return;
            _exited = false;
            const raw = codecProbeProc._out;
            const found = [];
            if (raw !== "") {
                const lines = raw.split(/\r?\n/);
                for (let i = 0; i < lines.length; ++i) {
                    const c = lines[i].trim();
                    if (c !== "" && found.indexOf(c) === -1) found.push(c);
                }
            }
            if (found.indexOf("auto") === -1) found.unshift("auto");
            root.availableCodecs = found;
            root.codecsLoaded = true;
            if (found.indexOf(root.codec) === -1) {
                root.codec = "auto";
            }
        }

        stdout: StdioCollector {
            onStreamFinished: {
                codecProbeProc._out = (text || "").trim();
                codecProbeProc._outDone = true;
                codecProbeProc._finalize();
            }
        }
        onExited: (code, status) => {
            codecProbeProc._exited = true;
            codecProbeProc._finalize();
        }
    }
}
