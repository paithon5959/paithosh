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

    function _ensureRpcWorker() {
        if (!root._bootReady || !BackendService.ready || !BackendService.available) return;
        if (!BackendService.isWorkerRunning("discord-rpc")) {
            const args = root.themeName !== "" ? ["--theme", root.themeName] : [];
            BackendService.startWorker("discord-rpc", args, root._handleRpcLine, root._handleRpcExit);
        }
    }

    function _handleRpcLine(line) {
        const trimmed = (line || "").trim();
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

    function _handleRpcExit() {
        root.connected = false;
        root.yielding = false;
    }

    function pushConfig() {
        if (root._hydrating) return;
        if (!BackendService.isWorkerRunning("discord-rpc")) {
            _ensureRpcWorker();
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
        BackendService.sendWorker("discord-rpc", JSON.stringify(payload));
    }

    Connections {
        target: MediaService
        function onTrackTitleChanged() { if (root.preset === "music") root.pushConfig(); }
        function onTrackArtistChanged() { if (root.preset === "music") root.pushConfig(); }
        function onIsPlayingChanged() { if (root.preset === "music") root.pushConfig(); }
    }

    function reroll() {
        if (!BackendService.isWorkerRunning("discord-rpc") || !root.enabled) return;
        BackendService.sendWorker("discord-rpc", JSON.stringify({ cmd: "reroll" }));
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
            root._ensureRpcWorker();
        }
    }

    Connections {
        target: BackendService
        function onReadyChanged() {
            root._ensureRpcWorker();
        }
    }
}
