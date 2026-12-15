pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire

Singleton {
    id: root

    property int fallbackPct: 72
    property int fallbackInputPct: 50

    property bool normalizeEnabled: false
    property bool normalizeAvailable: true
    readonly property string _normalizeNodeName: "paithosh_normalized_sink"
    readonly property string _normalizePlaybackName: "paithosh_normalized_playback"
    readonly property string _normalizeConfPath: Qt.resolvedUrl("../scripts/paithosh-normalize.conf").toString().replace(/^file:\/\//, "")
    readonly property string _configPath: (Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/paithosh/audio.json"
    property bool _configLoaded: false

    readonly property var sink: Pipewire.defaultAudioSink
    readonly property bool hasLiveSink: Boolean(sink && sink.audio)

    readonly property var source: Pipewire.defaultAudioSource
    readonly property bool hasLiveSource: Boolean(source && source.audio)

    function _clampPct(v) {
        return Math.max(0, Math.min(100, Math.round(v)));
    }

    readonly property int volumePct: (hasLiveSink && !isNaN(sink.audio.volume)) ? _clampPct(sink.audio.volume * 100) : fallbackPct
    readonly property bool muted: hasLiveSink ? Boolean(sink.audio.muted) : false
    onMutedChanged: {
        if (hasLiveSink) {
            osdTriggered(muted ? "mute" : "vol", muted ? 0 : volumePct);
        }
    }

    readonly property int inputVolumePct: (hasLiveSource && !isNaN(source.audio.volume)) ? _clampPct(source.audio.volume * 100) : fallbackInputPct
    readonly property bool inputMuted: hasLiveSource ? Boolean(source.audio.muted) : false

    readonly property var allNodes: Pipewire.nodes && Pipewire.nodes.values ? Pipewire.nodes.values : []

    readonly property var outputDevices: allNodes.filter(n => n && n.audio && n.isSink && !n.isStream && n.name !== root._normalizeNodeName)
    readonly property var inputDevices: allNodes.filter(n => n && n.audio && !n.isSink && !n.isStream)
    readonly property var playbackStreams: allNodes.filter(n => n && n.audio && n.isStream && n.isSink)

    readonly property var appPlaybackStreams: playbackStreams.filter(n => {
        const appName = n.properties ? (n.properties["application.name"] || "") : "";
        return n.name !== "pw-play" && appName !== "pw-play" && appName !== "paithosh-lock-ambient" && n.name !== root._normalizePlaybackName;
    })

    signal osdTriggered(string kind, int value)

    PwObjectTracker {
        objects: {
            const objs = [];
            if (root.sink) objs.push(root.sink);
            if (root.source) objs.push(root.source);
            for (let i = 0; i < root.outputDevices.length; i++) {
                if (root.outputDevices[i] !== root.sink) objs.push(root.outputDevices[i]);
            }
            for (let i = 0; i < root.inputDevices.length; i++) {
                if (root.inputDevices[i] !== root.source) objs.push(root.inputDevices[i]);
            }
            for (let i = 0; i < root.playbackStreams.length; i++) {
                objs.push(root.playbackStreams[i]);
            }
            return objs;
        }
    }

    function deviceDisplayName(node) {
        if (!node) return "Unknown Device";
        if (node.nickname && node.nickname.length > 0) return node.nickname;
        if (node.description && node.description.length > 0) return node.description;
        if (node.name && node.name.length > 0) return node.name;
        return "Device #" + node.id;
    }

    function streamAppName(node) {
        if (!node) return "Unknown App";
        const props = node.properties;
        if (props) {
            if (props["application.name"] && props["application.name"].length > 0)
                return props["application.name"];
            if (props["node.name"] && props["node.name"].length > 0)
                return props["node.name"];
        }
        return deviceDisplayName(node);
    }

    function streamMediaName(node) {
        if (!node) return "";
        const app = streamAppName(node);
        const props = node.properties;
        if (props && props["media.name"] && props["media.name"].length > 0 && props["media.name"] !== app) {
            return props["media.name"];
        }
        if (node.description && node.description.length > 0 && node.description !== app) {
            return node.description;
        }
        return "";
    }

    function deviceVolumePct(node) {
        return (node && node.audio && !isNaN(node.audio.volume)) ? _clampPct(node.audio.volume * 100) : 0;
    }

    function isDeviceMuted(node) {
        return node && node.audio ? Boolean(node.audio.muted) : false;
    }

    function setVolume(pct, emitOsd) {
        const clamped = _clampPct(pct);
        fallbackPct = clamped;
        if (hasLiveSink) {
            sink.audio.volume = clamped / 100.0;
        } else {
            Quickshell.execDetached(["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", (clamped / 100.0).toFixed(2)]);
        }
        if (emitOsd !== false) osdTriggered("vol", clamped);
    }

    function adjustVolume(delta) {
        setVolume(volumePct + delta, true);
        if (delta > 0) SoundService.playVolumeUp();
        else if (delta < 0) SoundService.playVolumeDown();
    }

    Timer {
        id: muteDelayTimer
        interval: 420
        repeat: false
        onTriggered: {
            if (root.hasLiveSink) {
                root.sink.audio.muted = true;
            } else {
                Quickshell.execDetached(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "1"]);
            }
        }
    }

    function toggleMute() {
        if (hasLiveSink) {
            if (!sink.audio.muted) {
                osdTriggered("mute", 0);
                SoundService.playAudioMuted();
                muteDelayTimer.restart();
            } else {
                muteDelayTimer.stop();
                sink.audio.muted = false;
            }
        } else {
            Quickshell.execDetached(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"]);
            osdTriggered("mute", 0);
            SoundService.playAudioMuted();
        }
    }

    function setInputVolume(pct) {
        const clamped = _clampPct(pct);
        fallbackInputPct = clamped;
        if (hasLiveSource) {
            source.audio.volume = clamped / 100.0;
        } else {
            Quickshell.execDetached(["wpctl", "set-volume", "@DEFAULT_AUDIO_SOURCE@", (clamped / 100.0).toFixed(2)]);
        }
    }

    function toggleInputMute() {
        if (hasLiveSource) {
            source.audio.muted = !source.audio.muted;
        } else {
            Quickshell.execDetached(["wpctl", "set-mute", "@DEFAULT_AUDIO_SOURCE@", "toggle"]);
        }
    }

    function setDeviceVolume(node, pct) {
        if (!node) return;
        const clamped = _clampPct(pct);
        if (node.audio) {
            node.audio.volume = clamped / 100.0;
        } else {
            Quickshell.execDetached(["wpctl", "set-volume", String(node.id), (clamped / 100.0).toFixed(2)]);
        }
    }

    function toggleDeviceMute(node) {
        if (!node) return;
        if (node.audio) {
            node.audio.muted = !node.audio.muted;
        } else {
            Quickshell.execDetached(["wpctl", "set-mute", String(node.id), "toggle"]);
        }
    }

    function setDefaultOutput(node) {
        if (!node) return;
        if (root.normalizeEnabled) {
            // Keep normalized sink as default; route its playback stream to the chosen hardware sink.
            Quickshell.execDetached(["sh", "-c",
                "for id in $(pactl list short sink-inputs 2>/dev/null | awk '{print $1}'); do " +
                "  pactl list sink-inputs 2>/dev/null | awk -v id=\"$id\" '$0 ~ \"Sink Input #\"id {f=1} f && /node.name = \"paithosh_normalized_playback\"/ {print id; exit} f && /^Sink Input #/ && $0 !~ \"#\"id {f=0}' | grep -q . && pactl move-sink-input \"$id\" " + JSON.stringify(node.name) + " && break; " +
                "done"
            ]);
            return;
        }
        Pipewire.preferredDefaultAudioSink = node;
        Quickshell.execDetached(["wpctl", "set-default", String(node.id)]);
    }

    function setDefaultInput(node) {
        if (!node) return;
        Pipewire.preferredDefaultAudioSource = node;
        Quickshell.execDetached(["wpctl", "set-default", String(node.id)]);
    }

    function _findNormalizedSink() {
        for (let i = 0; i < allNodes.length; i++) {
            const n = allNodes[i];
            if (n && n.name === root._normalizeNodeName) return n;
        }
        return null;
    }

    function _activateNormalizedSink() {
        const normNode = _findNormalizedSink();
        if (!normNode) return false;
        if (!sink || sink.id !== normNode.id) {
            Pipewire.preferredDefaultAudioSink = normNode;
            Quickshell.execDetached(["wpctl", "set-default", String(normNode.id)]);
        }
        return true;
    }

    function setNormalizeEnabled(enabled) {
        const next = Boolean(enabled) && root.normalizeAvailable;
        if (root.normalizeEnabled === next) return;
        root.normalizeEnabled = next;
        _saveConfig();
        if (next) {
            if (!normalizeProc.running) normalizeProc.running = true;
            normActivateTimer.restart();
        } else {
            normActivateTimer.stop();
            normalizeProc.running = false;
        }
    }

    function _loadConfig() {
        try {
            audioConfigFile.reload();
            const raw = audioConfigFile.text();
            if (raw && raw.trim() !== "") {
                const parsed = JSON.parse(raw);
                if (parsed && typeof parsed.normalizeEnabled === "boolean") {
                    root.normalizeEnabled = parsed.normalizeEnabled;
                }
            }
        } catch (e) {}
        root._configLoaded = true;
        if (root.normalizeEnabled && root.normalizeAvailable) {
            normalizeProc.running = true;
            normActivateTimer.restart();
        }
    }

    function _saveConfig() {
        const payload = JSON.stringify({ normalizeEnabled: root.normalizeEnabled }, null, 2) + "\n";
        Quickshell.execDetached(["sh", "-c", "mkdir -p \"$(dirname \"$1\")\" && printf '%s' \"$2\" > \"$1\"", "_", root._configPath, payload]);
    }

    FileView {
        id: audioConfigFile
        path: root._configPath
        printErrors: false
    }

    Process {
        id: ladspaProbeProc
        command: ["sh", "-c", "test -f /usr/lib64/ladspa/sc4_1882.so -o -f /usr/lib/ladspa/sc4_1882.so"]
        running: true
        onExited: (exitCode) => {
            root.normalizeAvailable = (exitCode === 0);
            if (!root.normalizeAvailable && root.normalizeEnabled) {
                root.normalizeEnabled = false;
                normalizeProc.running = false;
            }
            if (!root._configLoaded) root._loadConfig();
        }
    }

    Process {
        id: normalizeProc
        command: ["pipewire", "-c", root._normalizeConfPath]
        running: false
    }

    Timer {
        id: normActivateTimer
        interval: 250
        repeat: true
        property int attempts: 0
        onTriggered: {
            attempts += 1;
            if (!root.normalizeEnabled || root._activateNormalizedSink() || attempts >= 16) {
                attempts = 0;
                stop();
            }
        }
        onRunningChanged: {
            if (running) attempts = 0;
        }
    }

    Component.onDestruction: {
        normActivateTimer.stop();
        normalizeProc.running = false;
    }
}
