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
    property int normalizeLimitDb: -10
    property bool normalizeAvailable: true
    property string _preferredHardwareSinkName: ""
    readonly property string hardwareSinkName: {
        if (sink && sink.name && sink.name !== _normalizeNodeName) return sink.name;
        if (_preferredHardwareSinkName !== "") {
            for (let i = 0; i < outputDevices.length; i++) {
                if (outputDevices[i] && outputDevices[i].name === _preferredHardwareSinkName) return _preferredHardwareSinkName;
            }
        }
        for (let i = 0; i < outputDevices.length; i++) {
            const d = outputDevices[i];
            if (d && d.name && !d.name.startsWith("raop_sink.")) return d.name;
        }
        return (outputDevices.length > 0 && outputDevices[0] && outputDevices[0].name) ? outputDevices[0].name : "";
    }
    readonly property string _normalizeNodeName: "paithosh_normalized_sink"
    readonly property string _normalizePlaybackName: "paithosh_normalized_playback"
    readonly property string _configDir: (Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/paithosh"
    readonly property string _normalizeConfPath: _configDir + "/paithosh-normalize.conf"
    readonly property string _configPath: _configDir + "/audio.json"
    property bool _configLoaded: false
    property bool _ladspaProbed: false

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
        if (node.name && node.name !== root._normalizeNodeName) {
            root._preferredHardwareSinkName = node.name;
        }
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

    function _findHardwareSink() {
        const target = root.hardwareSinkName;
        if (target !== "") {
            for (let i = 0; i < outputDevices.length; i++) {
                if (outputDevices[i] && outputDevices[i].name === target) return outputDevices[i];
            }
        }
        return outputDevices.length > 0 ? outputDevices[0] : null;
    }

    function _activateNormalizedSink() {
        const normNode = _findNormalizedSink();
        if (!normNode) return false;
        if (!sink || sink.id !== normNode.id) {
            Pipewire.preferredDefaultAudioSink = normNode;
            Quickshell.execDetached(["wpctl", "set-default", String(normNode.id)]);
        }
        _applyLiveNormalizeParams();
        return true;
    }

    function _applyLiveNormalizeParams() {
        const normNode = _findNormalizedSink();
        if (!normNode) return false;
        const limitDb = root.normalizeLimitDb.toFixed(1);
        const threshDb = Math.max(-30, root.normalizeLimitDb - 6).toFixed(1);
        const pod = '{ params = [ "compressor:Threshold level (dB)" ' + threshDb + ' "limiter:Limit (dB)" ' + limitDb + ' ] }';
        Quickshell.execDetached(["pw-cli", "set-param", String(normNode.id), "Props", pod]);
        return true;
    }

    function _ensureNormalizeRunning() {
        const conf = _buildNormalizeConf();
        const lockPath = (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/paithosh-normalize.lock";
        Quickshell.execDetached([
            "sh", "-c",
            'mkdir -p "$(dirname "$1")" && tmp="$1.tmp.$$" && printf "%s" "$2" > "$tmp" && mv -f "$tmp" "$1" && flock -n "$3" sh -c \'pgrep -f "[p]ipewire -c $1" >/dev/null 2>&1 || setsid -f pipewire -c "$1" >/dev/null 2>&1\' _ "$1"',
            "_", root._normalizeConfPath, conf, lockPath
        ]);
    }

    function _stopNormalizeProcess() {
        const hw = _findHardwareSink();
        const hwId = hw ? String(hw.id) : "";
        const hwName = hw && hw.name ? hw.name : "";
        if (hw) Pipewire.preferredDefaultAudioSink = hw;
        Quickshell.execDetached([
            "sh", "-c",
            'if [ -n "$2" ]; then wpctl set-default "$2" >/dev/null 2>&1 || true; fi; ' +
            'if [ -n "$3" ]; then ' +
            '  pactl set-default-sink "$3" >/dev/null 2>&1 || true; ' +
            '  for id in $(pactl list short sink-inputs 2>/dev/null | awk \'{print $1}\'); do ' +
            '    pactl move-sink-input "$id" "$3" >/dev/null 2>&1 || true; ' +
            '  done; ' +
            '  sleep 0.08; ' +
            'fi; ' +
            'pkill -f "[p]ipewire -c $1" >/dev/null 2>&1 || true',
            "_", root._normalizeConfPath, hwId, hwName
        ]);
    }

    function setNormalizeEnabled(enabled) {
        const next = Boolean(enabled) && root.normalizeAvailable;
        if (root.normalizeEnabled === next) return;
        if (next && root.sink && root.sink.name && root.sink.name !== root._normalizeNodeName) {
            root._preferredHardwareSinkName = root.sink.name;
        }
        root.normalizeEnabled = next;
        _saveConfig();
        if (next) {
            _ensureNormalizeRunning();
            normActivateTimer.restart();
        } else {
            normActivateTimer.stop();
            _stopNormalizeProcess();
        }
    }

    function setNormalizeLimitDb(db) {
        const clamped = Math.max(-20, Math.min(-3, Math.round(db)));
        if (root.normalizeLimitDb === clamped) return;
        root.normalizeLimitDb = clamped;
        if (root.normalizeEnabled && root.normalizeAvailable) {
            _applyLiveNormalizeParams();
        }
        normConfigSaveTimer.restart();
    }

    function _buildNormalizeConf() {
        const limitDb = root.normalizeLimitDb.toFixed(1);
        const threshDb = Math.max(-30, root.normalizeLimitDb - 6).toFixed(1);
        return [
            "# Generated by Paithosh AudioService",
            "context.properties = { log.level = 1 }",
            "context.spa-libs = { audio.convert.* = audioconvert/libspa-audioconvert, support.* = support/libspa-support }",
            "context.modules = [",
            "    { name = libpipewire-module-rt args = { nice.level = -11 } flags = [ ifexists nofail ] }",
            "    { name = libpipewire-module-protocol-native }",
            "    { name = libpipewire-module-client-node }",
            "    { name = libpipewire-module-adapter }",
            "    { name = libpipewire-module-filter-chain",
            "        args = {",
            "            node.description = \"Normalized Output\"",
            "            media.name = \"Normalized Output\"",
            "            filter.graph = {",
            "                nodes = [",
            "                    { type = ladspa name = compressor plugin = sc4_1882 label = sc4 control = { \"RMS/peak\" = 0.5 \"Attack time (ms)\" = 5.0 \"Release time (ms)\" = 150.0 \"Threshold level (dB)\" = " + threshDb + " \"Ratio (1:n)\" = 4.0 \"Knee radius (dB)\" = 6.0 \"Makeup gain (dB)\" = 0.0 } }",
            "                    { type = ladspa name = limiter plugin = fast_lookahead_limiter_1913 label = fastLookaheadLimiter control = { \"Input gain (dB)\" = 0.0 \"Limit (dB)\" = " + limitDb + " \"Release time (s)\" = 0.15 } }",
            "                ]",
            "                links = [ { output = \"compressor:Left output\" input = \"limiter:Input 1\" } { output = \"compressor:Right output\" input = \"limiter:Input 2\" } ]",
            "                inputs = [ \"compressor:Left input\" \"compressor:Right input\" ]",
            "                outputs = [ \"limiter:Output 1\" \"limiter:Output 2\" ]",
            "            }",
            "            capture.props = { node.name = \"paithosh_normalized_sink\" media.class = Audio/Sink audio.channels = 2 audio.position = [ FL FR ] priority.session = 1500 }",
            "            playback.props = { node.name = \"paithosh_normalized_playback\" node.passive = true audio.channels = 2 audio.position = [ FL FR ] }",
            "        }",
            "    }",
            "]"
        ].join("\n") + "\n";
    }

    function _syncNormalizeConf() {
        const conf = _buildNormalizeConf();
        Quickshell.execDetached([
            "sh", "-c",
            'mkdir -p "$(dirname "$1")" && tmp="$1.tmp.$$" && printf "%s" "$2" > "$tmp" && mv -f "$tmp" "$1"',
            "_", root._normalizeConfPath, conf
        ]);
    }

    function _reconcileNormalize() {
        if (!root._configLoaded || !root._ladspaProbed) return;
        if (!root.normalizeAvailable) {
            if (root.normalizeEnabled) root.normalizeEnabled = false;
            normActivateTimer.stop();
            if (_findNormalizedSink()) _stopNormalizeProcess();
            return;
        }
        if (root.normalizeEnabled) {
            _ensureNormalizeRunning();
            if (!_activateNormalizedSink()) normActivateTimer.restart();
        } else {
            normActivateTimer.stop();
            if (_findNormalizedSink()) _stopNormalizeProcess();
        }
    }

    function _saveConfig() {
        const payload = JSON.stringify({
            normalizeEnabled: root.normalizeEnabled,
            normalizeLimitDb: root.normalizeLimitDb
        }, null, 2) + "\n";
        Quickshell.execDetached([
            "sh", "-c",
            'mkdir -p "$(dirname "$1")" && tmp="$1.tmp.$$" && printf "%s" "$2" > "$tmp" && mv -f "$tmp" "$1"',
            "_", root._configPath, payload
        ]);
    }

    FileView {
        id: audioConfigFile
        path: root._configPath
        preload: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            let nextEnabled = root.normalizeEnabled;
            let nextLimitDb = root.normalizeLimitDb;
            try {
                const raw = text();
                if (raw && raw.trim() !== "") {
                    const parsed = JSON.parse(raw);
                    if (parsed && typeof parsed.normalizeEnabled === "boolean") {
                        nextEnabled = parsed.normalizeEnabled;
                    }
                    if (parsed && typeof parsed.normalizeLimitDb === "number") {
                        nextLimitDb = Math.max(-20, Math.min(-3, Math.round(parsed.normalizeLimitDb)));
                    }
                }
            } catch (e) {}
            const wasLoaded = root._configLoaded;
            const changed = (nextEnabled !== root.normalizeEnabled) || (nextLimitDb !== root.normalizeLimitDb);
            root.normalizeEnabled = nextEnabled;
            root.normalizeLimitDb = nextLimitDb;
            root._configLoaded = true;
            if (!wasLoaded || changed) root._reconcileNormalize();
        }
        onLoadFailed: {
            root._configLoaded = true;
            root._reconcileNormalize();
        }
    }

    Process {
        id: ladspaProbeProc
        command: ["sh", "-c", "test -f /usr/lib64/ladspa/sc4_1882.so -o -f /usr/lib/ladspa/sc4_1882.so"]
        running: true
        onExited: (exitCode) => {
            root.normalizeAvailable = (exitCode === 0);
            root._ladspaProbed = true;
            root._reconcileNormalize();
        }
    }

    Timer {
        id: normConfigSaveTimer
        interval: 150
        repeat: false
        onTriggered: {
            root._saveConfig();
            root._syncNormalizeConf();
        }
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
        normConfigSaveTimer.stop();
    }
}
