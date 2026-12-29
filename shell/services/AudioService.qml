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
    property bool normalizeActive: false
    property string normalizeError: ""
    readonly property bool _visualTestMode: (Quickshell.env("PAITHOSH_VISUAL_TEST") || "") === "1"
    readonly property string hardwareSinkName: (sink && sink.name && sink.name !== _normalizeNodeName) ? sink.name : ""
    readonly property string _normalizeNodeName: "paithosh_normalized_sink"
    readonly property string _normalizePlaybackName: "paithosh_normalized_playback"
    readonly property string _configDir: (Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/paithosh"
    readonly property string _normalizeConfPath: _configDir + "/paithosh-normalize.conf"
    readonly property string _normalizePidPath: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/paithosh-normalize.pid"
    readonly property string _configPath: _configDir + "/audio.json"
    property bool _configLoaded: false
    property bool _ladspaProbed: false
    property bool _pendingNormalizeEnabled: false
    property bool _hasPendingNormalizeEnabled: false
    property bool _normCtlDirty: false
    property bool _normCtlForce: false
    property string _normCtlAction: ""
    property int _normRecoverAttempts: 0
    property double _lastSelfWriteMs: 0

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

    readonly property var outputDevices: allNodes.filter(n => n && n.audio && n.isSink && !n.isStream && n.name !== root._normalizeNodeName && n.name !== "paithosh_rec_mix")

    onAllNodesChanged: {
        if (root._visualTestMode) return;
        const wasAlive = root.normalizeActive;
        const alive = Boolean(_findNormalizeNode(root._normalizeNodeName)) && Boolean(_findNormalizeNode(root._normalizePlaybackName));
        root.normalizeActive = alive;
        if (alive) {
            normRecoverTimer.stop();
            normVerifyTimer.stop();
            root._normRecoverAttempts = 0;
            if (root.normalizeEnabled && root.normalizeAvailable) {
                root.normalizeError = "";
                if (!wasAlive) _applyLiveNormalizeParams();
            } else if (root._configLoaded && root._ladspaProbed && !normCtlProc.running) {
                _syncNormalizeProcess(false);
            }
        } else if (root.normalizeEnabled && root.normalizeAvailable && root._configLoaded && root._ladspaProbed && !normCtlProc.running && !normRecoverTimer.running && !normVerifyTimer.running) {
            _scheduleNormalizeRecovery();
        }
    }
    readonly property var inputDevices: allNodes.filter(n => n && n.audio && !n.isSink && !n.isStream)
    readonly property var playbackStreams: allNodes.filter(n => {
        if (!n || !n.audio || !n.isStream || !n.isSink) return false;
        const appName = (n.properties && n.properties["application.name"]) || "";
        return n.name !== "pw-play" && appName !== "pw-play";
    })

    readonly property var appPlaybackStreams: playbackStreams.filter(n => {
        const props = n.properties;
        const appName = props ? (props["application.name"] || "") : "";
        const hasLinkGroup = Boolean(props && props["node.link-group"]);
        const isPassive = Boolean(props && String(props["node.passive"]) === "true");
        return !hasLinkGroup && !isPassive && n.name !== "pw-play" && appName !== "pw-play" && appName !== "paithosh-lock-ambient" && n.name !== root._normalizePlaybackName;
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
        const prev = volumePct;
        const next = _clampPct(prev + delta);
        setVolume(next, true);
        if (next === prev) return;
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

    function setMuted(muted) {
        const target = Boolean(muted);
        if (hasLiveSink) {
            muteDelayTimer.stop();
            sink.audio.muted = target;
            if (target) {
                osdTriggered("mute", 0);
                SoundService.playAudioMuted();
            }
        } else {
            Quickshell.execDetached(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", target ? "1" : "0"]);
            if (target) {
                osdTriggered("mute", 0);
                SoundService.playAudioMuted();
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
        Pipewire.preferredDefaultAudioSink = node;
        Quickshell.execDetached(["wpctl", "set-default", String(node.id)]);
    }

    function setDefaultInput(node) {
        if (!node) return;
        Pipewire.preferredDefaultAudioSource = node;
        Quickshell.execDetached(["wpctl", "set-default", String(node.id)]);
    }

    function _normalizeMakeupDb(limitDb) {
        return Math.max(0, Math.min(6, Math.round((-limitDb - 3) * 0.55)));
    }

    function _findNormalizeNode(nodeName) {
        for (let i = 0; i < allNodes.length; i++) {
            const n = allNodes[i];
            if (n && n.name === nodeName) return n;
        }
        return null;
    }

    function _applyLiveNormalizeParams() {
        if (root._visualTestMode) return true;
        const normNode = _findNormalizeNode(root._normalizeNodeName);
        if (!normNode) return false;
        const limitDb = root.normalizeLimitDb.toFixed(1);
        const threshDb = Math.max(-30, root.normalizeLimitDb - 6).toFixed(1);
        const makeupDb = _normalizeMakeupDb(root.normalizeLimitDb).toFixed(1);
        const pod = '{ params = [ "compressor:Threshold level (dB)" ' + threshDb + ' "compressor:Makeup gain (dB)" ' + makeupDb + ' "limiter:Limit (dB)" ' + limitDb + ' ] }';
        Quickshell.execDetached(["pw-cli", "set-param", String(normNode.id), "Props", pod]);
        return true;
    }

    function _scheduleNormalizeRecovery() {
        if (root._visualTestMode || !root.normalizeEnabled || !root.normalizeAvailable) return;
        if (root._normRecoverAttempts >= 3) {
            root.normalizeError = "Audio limiter could not start";
            return;
        }
        const delays = [500, 1500, 3000];
        normRecoverTimer.interval = delays[root._normRecoverAttempts];
        root._normRecoverAttempts += 1;
        normRecoverTimer.restart();
    }

    function _syncNormalizeProcess(forceRestart) {
        if (root._visualTestMode) {
            root.normalizeActive = root.normalizeEnabled && root.normalizeAvailable;
            return;
        }
        if (normCtlProc.running) {
            root._normCtlDirty = true;
            if (forceRestart) root._normCtlForce = true;
            return;
        }
        const wantOn = root.normalizeEnabled && root.normalizeAvailable;
        if (wantOn) {
            const alive = Boolean(_findNormalizeNode(root._normalizeNodeName)) && Boolean(_findNormalizeNode(root._normalizePlaybackName));
            if (!forceRestart && alive) {
                _syncNormalizeConf();
                _applyLiveNormalizeParams();
                root.normalizeActive = true;
                root.normalizeError = "";
                return;
            }
            const startScript =
                'conf="$1"; body="$2"; pidf="$3"\n' +
                'mkdir -p "$(dirname "$conf")" && tmp="$conf.tmp.$$" && printf \'%s\' "$body" > "$tmp" && mv -f "$tmp" "$conf" || exit 1\n' +
                'if [ -r "$pidf" ]; then\n' +
                '    old=$(cat "$pidf" 2>/dev/null || true)\n' +
                '    case "$old" in *[!0-9]*|"") ;; *)\n' +
                '        if [ -r "/proc/$old/cmdline" ] && tr \'\\0\' \' \' < "/proc/$old/cmdline" | grep -Fq "$conf"; then\n' +
                '            kill "$old" 2>/dev/null || true\n' +
                '        fi\n' +
                '    ;; esac\n' +
                '    rm -f "$pidf"\n' +
                'fi\n' +
                'for f in /proc/[0-9]*/cmdline; do\n' +
                '    [ -r "$f" ] || continue\n' +
                '    p=${f#/proc/}; p=${p%/cmdline}\n' +
                '    [ "$p" = "$$" ] && continue\n' +
                '    if tr \'\\0\' \' \' < "$f" 2>/dev/null | grep -Fq "pipewire -c $conf"; then\n' +
                '        kill "$p" 2>/dev/null || true\n' +
                '    fi\n' +
                'done\n' +
                'if command -v systemctl >/dev/null 2>&1 && command -v systemd-run >/dev/null 2>&1 && systemctl --user is-active --quiet pipewire.service 2>/dev/null; then\n' +
                '    systemctl --user stop paithosh-normalize.service >/dev/null 2>&1 || true\n' +
                '    systemctl --user reset-failed paithosh-normalize.service >/dev/null 2>&1 || true\n' +
                '    exec systemd-run --user --quiet --unit=paithosh-normalize \\\n' +
                '        --description="Paithosh Loudness Normalization" \\\n' +
                '        --property=PartOf=pipewire.service \\\n' +
                '        --property=CollectMode=inactive-or-failed \\\n' +
                '        --property=Restart=on-failure --property=RestartSec=1 \\\n' +
                '        pipewire -c "$conf"\n' +
                'fi\n' +
                'setsid -f sh -c \'echo $$ > "$2"; exec pipewire -c "$1"\' _ "$conf" "$pidf" >/dev/null 2>&1\n';
            root._normCtlAction = "start";
            normCtlProc.command = ["sh", "-c", startScript, "_", root._normalizeConfPath, _buildNormalizeConf(), root._normalizePidPath];
            normCtlProc.running = true;
            normVerifyTimer.restart();
        } else {
            normRecoverTimer.stop();
            normVerifyTimer.stop();
            root._normRecoverAttempts = 0;
            root.normalizeError = "";
            const stopScript =
                'conf="$1"; pidf="$2"\n' +
                'if command -v systemctl >/dev/null 2>&1; then\n' +
                '    systemctl --user stop paithosh-normalize.service >/dev/null 2>&1 || true\n' +
                '    systemctl --user reset-failed paithosh-normalize.service >/dev/null 2>&1 || true\n' +
                'fi\n' +
                'if [ -r "$pidf" ]; then\n' +
                '    old=$(cat "$pidf" 2>/dev/null || true)\n' +
                '    case "$old" in *[!0-9]*|"") ;; *)\n' +
                '        if [ -r "/proc/$old/cmdline" ] && tr \'\\0\' \' \' < "/proc/$old/cmdline" | grep -Fq "$conf"; then\n' +
                '            kill "$old" 2>/dev/null || true\n' +
                '        fi\n' +
                '    ;; esac\n' +
                '    rm -f "$pidf"\n' +
                'fi\n' +
                'for f in /proc/[0-9]*/cmdline; do\n' +
                '    [ -r "$f" ] || continue\n' +
                '    p=${f#/proc/}; p=${p%/cmdline}\n' +
                '    [ "$p" = "$$" ] && continue\n' +
                '    if tr \'\\0\' \' \' < "$f" 2>/dev/null | grep -Fq "pipewire -c $conf"; then\n' +
                '        kill "$p" 2>/dev/null || true\n' +
                '    fi\n' +
                'done\n';
            root._normCtlAction = "stop";
            normCtlProc.command = ["sh", "-c", stopScript, "_", root._normalizeConfPath, root._normalizePidPath];
            normCtlProc.running = true;
        }
    }

    function setNormalizeEnabled(enabled) {
        const next = Boolean(enabled) ? root.normalizeAvailable : false;
        if (root.normalizeEnabled === next && (!next || root.normalizeError === "")) return;
        root.normalizeEnabled = next;
        root.normalizeError = "";
        root._normRecoverAttempts = 0;
        if (root._visualTestMode) {
            root.normalizeActive = next;
            return;
        }
        _saveConfig();
        _syncNormalizeProcess(next);
    }

    function setNormalizeLimitDb(db) {
        const clamped = Math.max(-20, Math.min(-3, Math.round(db)));
        if (root.normalizeLimitDb === clamped) return;
        root.normalizeLimitDb = clamped;
        if (!root._visualTestMode) {
            if (root.normalizeEnabled && root.normalizeAvailable) {
                _applyLiveNormalizeParams();
            }
            normConfigSaveTimer.restart();
        }
    }

    function setNormalizePreview(available, enabled, limitDb, errorMsg) {
        root.normalizeAvailable = Boolean(available);
        root.normalizeEnabled = Boolean(enabled) && root.normalizeAvailable;
        root.normalizeActive = root.normalizeEnabled;
        root.normalizeLimitDb = Math.max(-20, Math.min(-3, Math.round(Number(limitDb))));
        root.normalizeError = String(errorMsg || "");
    }

    function reprobeNormalize() {
        if (root._visualTestMode) return;
        ladspaProbeProc.running = false;
        ladspaProbeProc.running = true;
    }

    function _buildNormalizeConf() {
        const limitDb = root.normalizeLimitDb.toFixed(1);
        const threshDb = Math.max(-30, root.normalizeLimitDb - 6).toFixed(1);
        const makeupDb = _normalizeMakeupDb(root.normalizeLimitDb).toFixed(1);
        // ponytail: LADSPA sc4/limiter are 2ch stereo; 5.1/7.1 downmixes while active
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
            "                    { type = ladspa name = compressor plugin = sc4_1882 label = sc4 control = { \"RMS/peak\" = 0.5 \"Attack time (ms)\" = 5.0 \"Release time (ms)\" = 180.0 \"Threshold level (dB)\" = " + threshDb + " \"Ratio (1:n)\" = 4.0 \"Knee radius (dB)\" = 6.0 \"Makeup gain (dB)\" = " + makeupDb + " } }",
            "                    { type = ladspa name = limiter plugin = fast_lookahead_limiter_1913 label = fastLookaheadLimiter control = { \"Input gain (dB)\" = 0.0 \"Limit (dB)\" = " + limitDb + " \"Release time (s)\" = 0.15 } }",
            "                ]",
            "                links = [ { output = \"compressor:Left output\" input = \"limiter:Input 1\" } { output = \"compressor:Right output\" input = \"limiter:Input 2\" } ]",
            "                inputs = [ \"compressor:Left input\" \"compressor:Right input\" ]",
            "                outputs = [ \"limiter:Output 1\" \"limiter:Output 2\" ]",
            "            }",
            "            capture.props = { node.name = \"paithosh_normalized_sink\" media.class = Audio/Sink filter.smart = true filter.smart.name = \"paithosh.normalize\" state.restore-props = false state.restore-target = false channelmix.lock-volumes = true audio.channels = 2 audio.position = [ FL FR ] }",
            "            playback.props = { node.name = \"paithosh_normalized_playback\" node.passive = true state.restore-props = false state.restore-target = false channelmix.lock-volumes = true audio.channels = 2 audio.position = [ FL FR ] }",
            "        }",
            "    }",
            "]"
        ].join("\n") + "\n";
    }

    function _syncNormalizeConf() {
        if (root._visualTestMode) return;
        const conf = _buildNormalizeConf();
        Quickshell.execDetached([
            "sh", "-c",
            'mkdir -p "$(dirname "$1")" && tmp="$1.tmp.$$" && printf "%s" "$2" > "$tmp" && mv -f "$tmp" "$1"',
            "_", root._normalizeConfPath, conf
        ]);
    }

    function _reconcileNormalize() {
        if (root._visualTestMode || !root._configLoaded || !root._ladspaProbed) return;
        if (root._hasPendingNormalizeEnabled) {
            root.normalizeEnabled = root._pendingNormalizeEnabled && root.normalizeAvailable;
            root._hasPendingNormalizeEnabled = false;
        }
        if (!root.normalizeAvailable && root.normalizeEnabled) {
            root.normalizeEnabled = false;
        }
        _syncNormalizeProcess(false);
    }

    function _saveConfig() {
        if (root._visualTestMode) return;
        root._lastSelfWriteMs = Date.now();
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
        preload: !root._visualTestMode
        watchChanges: !root._visualTestMode
        printErrors: false
        onFileChanged: {
            if (root._visualTestMode || normConfigSaveTimer.running || (Date.now() - root._lastSelfWriteMs) < 800) return;
            reload();
        }
        onLoaded: {
            if (root._visualTestMode) return;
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
            const changed = (nextLimitDb !== root.normalizeLimitDb)
                || (root._ladspaProbed ? (nextEnabled !== root.normalizeEnabled) : (!root._hasPendingNormalizeEnabled || nextEnabled !== root._pendingNormalizeEnabled));
            root.normalizeLimitDb = nextLimitDb;
            if (root._ladspaProbed) {
                root.normalizeEnabled = nextEnabled && root.normalizeAvailable;
            } else {
                root._pendingNormalizeEnabled = nextEnabled;
                root._hasPendingNormalizeEnabled = true;
            }
            root._configLoaded = true;
            if (!wasLoaded || changed) root._reconcileNormalize();
        }
        onLoadFailed: {
            if (root._visualTestMode) return;
            root._configLoaded = true;
            root._reconcileNormalize();
        }
    }

    Process {
        id: ladspaProbeProc
        command: [
            "sh", "-c",
            'has_so() { ' +
            '  for d in $(printf "%s" "${LADSPA_PATH:-}" | tr ":" " ") /usr/lib64/ladspa /usr/lib/ladspa /usr/lib/*/ladspa /usr/local/lib/ladspa; do ' +
            '    [ -f "$d/$1" ] && return 0; ' +
            '  done; return 1; ' +
            '}; ' +
            'has_so sc4_1882.so && has_so fast_lookahead_limiter_1913.so && ' +
            'command -v pipewire >/dev/null 2>&1 && command -v pw-cli >/dev/null 2>&1 && ' +
            'pw-metadata -n filters 2>/dev/null | grep -q "filters"'
        ]
        running: !root._visualTestMode
        onExited: (exitCode) => {
            root.normalizeAvailable = (exitCode === 0);
            root._ladspaProbed = true;
            root._reconcileNormalize();
        }
    }

    Process {
        id: normCtlProc
        stderr: StdioCollector {
            id: normCtlStderr
        }
        onExited: (exitCode) => {
            if (root._normCtlDirty) {
                const force = root._normCtlForce;
                root._normCtlDirty = false;
                root._normCtlForce = false;
                root._syncNormalizeProcess(force);
                return;
            }
            if (root._normCtlAction === "start" && exitCode !== 0) {
                normVerifyTimer.stop();
                root.normalizeActive = false;
                root.normalizeError = "Audio limiter could not start";
            } else if (root._normCtlAction === "stop") {
                root.normalizeActive = false;
            }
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
        id: normVerifyTimer
        interval: 1500
        repeat: false
        onTriggered: {
            if (root.normalizeEnabled && root.normalizeAvailable && !root.normalizeActive && !normCtlProc.running) {
                root._scheduleNormalizeRecovery();
            }
        }
    }

    Timer {
        id: normRecoverTimer
        interval: 500
        repeat: false
        onTriggered: {
            if (root.normalizeEnabled && root.normalizeAvailable && !root.normalizeActive) {
                root._syncNormalizeProcess(true);
            }
        }
    }

    Component.onDestruction: {
        normConfigSaveTimer.stop();
        normVerifyTimer.stop();
        normRecoverTimer.stop();
    }
}
