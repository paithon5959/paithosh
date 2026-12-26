pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    // Live runtime status
    property bool available: false
    property bool running: false
    property bool apiReady: false
    property bool virtualActive: false
    property string virtualOutput: "PAITHOSH-VIRTUAL"
    property string virtualMode: ""
    property string hostIp: "127.0.0.1"
    property int webUiPort: 47990
    property var pairedClients: []
    property var pendingPairings: []

    property bool busy: false
    property bool pairBusy: false
    property string pairMessage: ""
    property string pairError: ""
    property string lastError: ""

    // Persisted configuration (synced to settings.json & ~/.config/paithosh/remote-desktop.json)
    property bool autoStart: false
    property string preset: "balanced" // low_latency | balanced | high_quality | custom
    property bool requireLanEncryption: true
    property bool webUiLocalOnly: true
    property bool upnpEnabled: false
    property bool lockOnDisconnect: false

    // Advanced streaming options
    property string encoder: "vaapi"   // auto | vaapi | software
    property string capture: "wlr"     // wlr | auto | kms
    property int port: 47989
    property int maxBitrateMbps: 0     // 0 = Auto

    // Virtual Display (2nd screen on connect)
    property string vdLayoutMode: "extend-right" // extend-right | extend-left | extend-up | extend-down | mirror
    property string vdResolutionMode: "auto"     // auto | fixed
    property string vdResolution: "1920x1080"
    property int vdRefreshRate: 60
    property real vdScale: 1.0
    property string vdOrientation: "landscape"   // landscape | portrait

    property bool _suppressSync: false
    property bool _autoStartedOnce: false
    property bool _pendingRestartOnApply: false
    property bool settingsPageOpen: false
    onSettingsPageOpenChanged: {
        if (settingsPageOpen && BackendService.ready) refreshStatus();
    }

    signal configChanged()

    function exportConfig() {
        return {
            autoStart: autoStart,
            preset: preset,
            requireLanEncryption: requireLanEncryption,
            webUiLocalOnly: webUiLocalOnly,
            upnpEnabled: upnpEnabled,
            lockOnDisconnect: lockOnDisconnect,
            encoder: encoder,
            capture: capture,
            port: port,
            maxBitrateMbps: maxBitrateMbps,
            vdLayoutMode: vdLayoutMode,
            vdResolutionMode: vdResolutionMode,
            vdResolution: vdResolution,
            vdRefreshRate: vdRefreshRate,
            vdScale: vdScale,
            vdOrientation: vdOrientation
        };
    }

    function importConfig(cfg) {
        if (!cfg || typeof cfg !== "object") return;
        _suppressSync = true;
        if (typeof cfg.autoStart === "boolean") autoStart = cfg.autoStart;
        if (typeof cfg.preset === "string" && ["low_latency", "balanced", "high_quality", "custom"].indexOf(cfg.preset) !== -1) preset = cfg.preset;
        if (typeof cfg.requireLanEncryption === "boolean") requireLanEncryption = cfg.requireLanEncryption;
        if (typeof cfg.webUiLocalOnly === "boolean") webUiLocalOnly = cfg.webUiLocalOnly;
        if (typeof cfg.upnpEnabled === "boolean") upnpEnabled = cfg.upnpEnabled;
        if (typeof cfg.lockOnDisconnect === "boolean") lockOnDisconnect = cfg.lockOnDisconnect;
        if (typeof cfg.encoder === "string" && ["auto", "vaapi", "software"].indexOf(cfg.encoder) !== -1) encoder = cfg.encoder;
        if (typeof cfg.capture === "string" && ["wlr", "auto", "kms"].indexOf(cfg.capture) !== -1) capture = cfg.capture;
        if (typeof cfg.port === "number" && cfg.port >= 1024 && cfg.port <= 65000) port = Math.round(cfg.port);
        if (typeof cfg.maxBitrateMbps === "number") maxBitrateMbps = Math.max(0, Math.min(200, Math.round(cfg.maxBitrateMbps)));
        if (typeof cfg.vdLayoutMode === "string" && ["extend-right", "extend-left", "extend-up", "extend-down", "mirror"].indexOf(cfg.vdLayoutMode) !== -1) vdLayoutMode = cfg.vdLayoutMode;
        if (typeof cfg.vdResolutionMode === "string" && ["auto", "fixed"].indexOf(cfg.vdResolutionMode) !== -1) vdResolutionMode = cfg.vdResolutionMode;
        if (typeof cfg.vdResolution === "string" && /^\d+x\d+$/.test(cfg.vdResolution)) vdResolution = cfg.vdResolution;
        if (typeof cfg.vdRefreshRate === "number" && cfg.vdRefreshRate >= 24 && cfg.vdRefreshRate <= 240) vdRefreshRate = Math.round(cfg.vdRefreshRate);
        if (typeof cfg.vdScale === "number" && cfg.vdScale >= 0.5 && cfg.vdScale <= 3.0) vdScale = cfg.vdScale;
        if (typeof cfg.vdOrientation === "string" && ["landscape", "portrait"].indexOf(cfg.vdOrientation) !== -1) vdOrientation = cfg.vdOrientation;
        _suppressSync = false;
        _maybeAutoStart();
    }

    function applyPreset(key) {
        _suppressSync = true;
        preset = key;
        if (key === "low_latency") {
            encoder = "vaapi";
            maxBitrateMbps = 25;
        } else if (key === "balanced") {
            encoder = "vaapi";
            maxBitrateMbps = 0;
        } else if (key === "high_quality") {
            encoder = "vaapi";
            maxBitrateMbps = 80;
        }
        _suppressSync = false;
        applyConfig(true);
    }

    function applyConfig(restartIfRunning) {
        if (_suppressSync) return;
        configChanged();
        if (restartIfRunning) _pendingRestartOnApply = true;
        applyTimer.restart();
    }

    function refreshStatus() {
        if (!CompositorService.caps.virtualHeadlessMonitor || !BackendService.ready || statusProc.running) return;
        statusProc.command = BackendService.internalCmd("remote-desktop", settingsPageOpen ? ["status"] : ["status", "--light"]);
        statusProc.running = true;
    }

    function setRunning(enable) {
        if (enable && !CompositorService.caps.virtualHeadlessMonitor) {
            lastError = "Remote Desktop requires Hyprland";
            return;
        }
        if (!BackendService.ready || busy) return;
        busy = true;
        lastError = "";
        const action = enable ? "start" : "stop";
        actionProc.command = BackendService.internalCmd("remote-desktop", [action]);
        actionProc.running = true;
    }

    function pairDevice(pin, name) {
        if (!BackendService.ready || pairBusy) return;
        const cleanPin = String(pin || "").trim();
        if (!/^\d{4}$/.test(cleanPin)) {
            pairError = "Enter a 4-digit PIN from Moonlight";
            pairMessage = "";
            return;
        }
        pairBusy = true;
        pairError = "";
        pairMessage = "";
        const devName = String(name || "").trim();
        const args = ["pair", "--pin", cleanPin];
        if (devName !== "") {
            args.push("--name", devName);
        }
        pairProc.command = BackendService.internalCmd("remote-desktop", args);
        pairProc.running = true;
    }

    function unpairClient(uuid) {
        if (!BackendService.ready || busy || !uuid) return;
        busy = true;
        actionProc.command = BackendService.internalCmd("remote-desktop", ["unpair", "--uuid", String(uuid)]);
        actionProc.running = true;
    }

    function unpairAll() {
        if (!BackendService.ready || busy) return;
        busy = true;
        actionProc.command = BackendService.internalCmd("remote-desktop", ["unpair-all"]);
        actionProc.running = true;
    }

    function resetCredentials() {
        if (!BackendService.ready || busy) return;
        busy = true;
        actionProc.command = BackendService.internalCmd("remote-desktop", ["reset-creds"]);
        actionProc.running = true;
    }

    function openWebUi() {
        Quickshell.execDetached(["xdg-open", "https://127.0.0.1:" + webUiPort]);
    }

    function _maybeAutoStart() {
        if (_autoStartedOnce || !CompositorService.caps.virtualHeadlessMonitor || !BackendService.ready || !autoStart) return;
        _autoStartedOnce = true;
        if (!running && available) {
            setRunning(true);
        }
    }

    Component.onCompleted: {
        if (BackendService.ready) refreshStatus();
    }

    Connections {
        target: BackendService
        function onReadyChanged() {
            if (BackendService.ready) root.refreshStatus();
        }
    }

    Timer {
        id: applyTimer
        interval: 120
        repeat: false
        onTriggered: {
            if (!CompositorService.caps.virtualHeadlessMonitor || !BackendService.ready) return;
            const args = ["apply-config", JSON.stringify(root.exportConfig())];
            if (root._pendingRestartOnApply) args.push("--restart");
            root._pendingRestartOnApply = false;
            applyProc.command = BackendService.internalCmd("remote-desktop", args);
            applyProc.running = true;
        }
    }

    Timer {
        id: pollTimer
        interval: (root.settingsPageOpen && root.running) ? 2000 : 10000
        repeat: true
        running: CompositorService.caps.virtualHeadlessMonitor && BackendService.ready && (root.running || root.settingsPageOpen)
        onTriggered: root.refreshStatus()
    }

    Process {
        id: statusProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(this.text);
                    root.available = Boolean(d.available);
                    root.running = Boolean(d.running);
                    root.virtualActive = Boolean(d.virtualActive);
                    if (d.virtualOutput) root.virtualOutput = String(d.virtualOutput);
                    root.virtualMode = String(d.virtualMode || "");
                    if (d.hostIp) root.hostIp = String(d.hostIp);
                    if (typeof d.webUiPort === "number") root.webUiPort = d.webUiPort;
                    if (!d.light) {
                        root.apiReady = Boolean(d.apiReady);
                        root.pairedClients = Array.isArray(d.pairedClients) ? d.pairedClients : [];
                        root.pendingPairings = Array.isArray(d.pendingPairings) ? d.pendingPairings : [];
                    }
                    root._maybeAutoStart();
                } catch (e) {}
            }
        }
    }

    Process {
        id: applyProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(this.text);
                    if (!d.ok && d.error) root.lastError = String(d.error);
                } catch (e) {}
                root.refreshStatus();
            }
        }
    }

    Process {
        id: actionProc
        property bool _stdoutHandled: false
        onRunningChanged: if (running) _stdoutHandled = false
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = (this.text || "").trim();
                if (raw === "") return;
                actionProc._stdoutHandled = true;
                root.busy = false;
                try {
                    const d = JSON.parse(raw);
                    if (!d.ok && d.error) root.lastError = String(d.error);
                    else root.lastError = "";
                } catch (e) {}
                root.refreshStatus();
            }
        }
        onExited: function(code) {
            Qt.callLater(function() {
                if (actionProc.running || actionProc._stdoutHandled) return;
                root.busy = false;
                if (code !== 0) {
                    root.lastError = "Remote desktop command failed (exit " + code + ")";
                }
                root.refreshStatus();
            });
        }
    }

    Process {
        id: pairProc
        property bool _stdoutHandled: false
        onRunningChanged: if (running) _stdoutHandled = false
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = (this.text || "").trim();
                if (raw === "") return;
                pairProc._stdoutHandled = true;
                root.pairBusy = false;
                try {
                    const d = JSON.parse(raw);
                    if (d.ok) {
                        root.pairMessage = "Device paired successfully";
                        root.pairError = "";
                    } else {
                        root.pairError = String(d.error || "Pairing failed");
                        root.pairMessage = "";
                    }
                } catch (e) {
                    root.pairError = "Pairing request failed";
                    root.pairMessage = "";
                }
                root.refreshStatus();
            }
        }
        onExited: function(code) {
            Qt.callLater(function() {
                if (pairProc.running || pairProc._stdoutHandled) return;
                root.pairBusy = false;
                root.pairError = code !== 0 ? ("Pairing failed (exit " + code + ")") : "Pairing request returned no response";
                root.pairMessage = "";
                root.refreshStatus();
            });
        }
    }
}
