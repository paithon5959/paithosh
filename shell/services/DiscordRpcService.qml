pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string defaultClientId: "920711890211053579"
    readonly property string defaultLargeImage: "paithosh"

    property bool enabled: true
    property bool yieldToOtherRpc: true
    property string preset: "auto" // "auto" | "larper" | "satire" | "minimal" | "music" | "dj" | "custom"
    property string customDetails: "Compiling kernel with -O3"
    property string customState: "I use Fedora btw"
    property bool showTheme: true
    property bool showElapsed: true
    property bool showVersion: true
    property string largeImage: defaultLargeImage
    property int updateInterval: 60
    property string clientId: defaultClientId
    property string themeName: ""

    property bool connected: false
    property bool yielding: false
    property string currentDetails: ""
    property string currentState: ""
    property string appVersion: ""
    property double startTs: 0

    property bool _hydrating: false
    property bool _bootReady: false

    function pushConfig() {
        if (root._hydrating) return;
        if (!rpcProc.running) {
            if (root._bootReady && BackendService.ready && BackendService.available) rpcProc.running = true;
            return;
        }
        const payload = {
            cmd: "config",
            config: {
                enabled: root.enabled,
                yieldToOtherRpc: root.yieldToOtherRpc,
                preset: root.preset,
                customDetails: root.customDetails,
                customState: root.customState,
                showTheme: root.showTheme,
                showElapsed: root.showElapsed,
                showVersion: root.showVersion,
                largeImage: root.largeImage.trim(),
                updateInterval: root.updateInterval,
                clientId: root.clientId.trim() !== "" ? root.clientId.trim() : root.defaultClientId,
                theme: root.themeName,
                musicTitle: MediaService.trackTitle,
                musicArtist: MediaService.trackArtist,
                musicPlaying: MediaService.isPlaying,
                musicSource: MediaService.activeSourceName
            }
        };
        rpcProc.write(JSON.stringify(payload) + "\n");
    }

    Connections {
        target: MediaService
        function onTrackTitleChanged() { if (root.preset === "music") root.pushConfig(); }
        function onTrackArtistChanged() { if (root.preset === "music") root.pushConfig(); }
        function onIsPlayingChanged() { if (root.preset === "music") root.pushConfig(); }
    }

    function reroll() {
        if (!rpcProc.running || !root.enabled) return;
        rpcProc.write(JSON.stringify({ cmd: "reroll" }) + "\n");
    }

    function resetClientId() {
        root.clientId = root.defaultClientId;
        root.pushConfig();
    }

    onEnabledChanged: pushConfig()
    onYieldToOtherRpcChanged: pushConfig()
    onPresetChanged: pushConfig()
    onCustomDetailsChanged: pushConfig()
    onCustomStateChanged: pushConfig()
    onShowThemeChanged: pushConfig()
    onShowElapsedChanged: pushConfig()
    onShowVersionChanged: pushConfig()
    onLargeImageChanged: pushConfig()
    onUpdateIntervalChanged: pushConfig()
    onClientIdChanged: pushConfig()
    onThemeNameChanged: pushConfig()

    Timer {
        interval: 3000
        running: true
        repeat: false
        onTriggered: {
            root._bootReady = true;
            if (BackendService.ready && BackendService.available) rpcProc.running = true;
        }
    }

    Connections {
        target: BackendService
        function onReadyChanged() {
            if (BackendService.ready && BackendService.available && root._bootReady && !rpcProc.running) {
                rpcProc.running = true;
            }
        }
        function onBackendUpdated() {
            if (!BackendService.available || !root._bootReady) return;
            restartTimer.stop();
            if (rpcProc.running) rpcProc.running = false;
            Qt.callLater(function() {
                if (BackendService.available && root._bootReady && !rpcProc.running) {
                    rpcProc.running = true;
                }
            });
        }
    }

    Process {
        id: rpcProc
        running: false
        stdinEnabled: true
        command: BackendService.internalCmd(
            "discord-rpc",
            root.themeName !== "" ? ["--theme", root.themeName] : []
        )
        stdout: SplitParser {
            onRead: function(line) {
                const trimmed = line.trim();
                if (!trimmed) return;
                try {
                    const data = JSON.parse(trimmed);
                    if (data.type === "config" && data.config) {
                        root._hydrating = true;
                        const c = data.config;
                        if (typeof c.enabled === "boolean") root.enabled = c.enabled;
                        if (typeof c.yieldToOtherRpc === "boolean") root.yieldToOtherRpc = c.yieldToOtherRpc;
                        if (typeof c.preset === "string") root.preset = c.preset;
                        if (typeof c.customDetails === "string") root.customDetails = c.customDetails;
                        if (typeof c.customState === "string") root.customState = c.customState;
                        if (typeof c.showTheme === "boolean") root.showTheme = c.showTheme;
                        if (typeof c.showElapsed === "boolean") root.showElapsed = c.showElapsed;
                        if (typeof c.showVersion === "boolean") root.showVersion = c.showVersion;
                        if (typeof c.largeImage === "string") root.largeImage = c.largeImage;
                        if (typeof c.updateInterval === "number") root.updateInterval = Math.max(15, Math.min(300, Math.round(c.updateInterval)));
                        if (typeof c.clientId === "string" && c.clientId.trim() !== "") root.clientId = c.clientId.trim();
                        if (typeof data.version === "string" && data.version.trim() !== "") root.appVersion = data.version.trim();
                        if (typeof data.start_ts === "number" && data.start_ts > 0) root.startTs = data.start_ts;
                        root._hydrating = false;
                    } else {
                        root.connected = !!data.connected;
                        root.yielding = !!data.yielding;
                        root.currentDetails = data.details || "";
                        root.currentState = data.state || "";
                        if (typeof data.version === "string" && data.version.trim() !== "") root.appVersion = data.version.trim();
                        if (typeof data.start_ts === "number" && data.start_ts > 0) root.startTs = data.start_ts;
                    }
                } catch (e) {
                    // Ignore non-JSON lines
                }
            }
        }
        onExited: function(_code, _status) {
            root.connected = false;
            root.yielding = false;
            if (BackendService.ready && BackendService.available) restartTimer.restart();
        }
    }

    Timer {
        id: restartTimer
        interval: 5000
        repeat: false
        onTriggered: {
            if (BackendService.ready && BackendService.available && !rpcProc.running) {
                rpcProc.running = true;
            }
        }
    }
}
