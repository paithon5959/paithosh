pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking

Singleton {
    id: root

    // Opt-in preview overrides for VisualTestBridge (zero impact in production)
    property bool previewActive: false
    property bool previewWifiEnabled: true
    property string previewDevice: "wlp2s0"
    property var previewNetworks: []

    property bool _nmcliRadioKnown: false
    property bool _nmcliWifiEnabled: false
    property bool _deviceDetected: false
    property bool _pendingRefresh: false
    property bool _pendingRescan: false

    readonly property bool wifiEnabled: previewActive
        ? previewWifiEnabled
        : (Networking.wifiEnabled || (_nmcliRadioKnown && _nmcliWifiEnabled))
    property string _detectedWifiDevice: "wlan0"
    readonly property string wifiDevice: previewActive ? previewDevice : _detectedWifiDevice
    property var _liveNetworks: []
    readonly property var networks: previewActive ? previewNetworks : _liveNetworks
    property bool scanning: false
    property bool connecting: false
    property string connectingSsid: ""
    property string lastError: ""

    readonly property string activeSsid: {
        if (!wifiEnabled) return "Off";
        if (previewActive) {
            for (let p = 0; p < previewNetworks.length; ++p) {
                if (previewNetworks[p].inUse) return previewNetworks[p].ssid;
            }
            return "Disconnected";
        }
        const devs = Networking.devices ? Networking.devices.values : [];
        if (devs) {
            for (let i = 0; i < devs.length; ++i) {
                const dev = devs[i];
                if (dev && dev.type === DeviceType.Wifi && dev.networks && dev.networks.values) {
                    const nets = dev.networks.values;
                    for (let j = 0; j < nets.length; ++j) {
                        if (nets[j] && nets[j].connected) {
                            return nets[j].name || "Connected";
                        }
                    }
                }
            }
        }
        for (let k = 0; k < _liveNetworks.length; ++k) {
            if (_liveNetworks[k].inUse) return _liveNetworks[k].ssid;
        }
        return "Disconnected";
    }

    Component.onCompleted: {
        if (!deviceProc.running) deviceProc.running = true;
        if (!radioStateProc.running) radioStateProc.running = true;
    }

    Connections {
        target: Networking
        function onWifiEnabledChanged() {
            root._nmcliWifiEnabled = Networking.wifiEnabled;
            root._nmcliRadioKnown = true;
            if (Networking.wifiEnabled && (root._pendingRefresh || root._liveNetworks.length === 0)) {
                const rescan = root._pendingRescan;
                root._pendingRefresh = false;
                root._pendingRescan = false;
                root.refreshNetworks(rescan);
            } else if (!Networking.wifiEnabled) {
                root._liveNetworks = [];
            }
        }
    }

    function splitNmcliLine(line) {
        const parts = [];
        let cur = "";
        for (let i = 0; i < line.length; ++i) {
            if (line[i] === "\\" && i + 1 < line.length && line[i + 1] === ":") {
                cur += ":";
                ++i;
            } else if (line[i] === ":") {
                parts.push(cur);
                cur = "";
            } else {
                cur += line[i];
            }
        }
        parts.push(cur);
        return parts;
    }

    function parseBand(freqStr) {
        const mhz = parseInt(freqStr, 10);
        if (isNaN(mhz)) return "";
        return mhz >= 4900 ? "5 GHz" : "2.4 GHz";
    }

    Process {
        id: deviceProc
        command: ["nmcli", "-t", "-f", "DEVICE,TYPE", "device", "status"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                for (let i = 0; i < lines.length; ++i) {
                    const cols = root.splitNmcliLine(lines[i]);
                    if (cols.length >= 2 && cols[1] === "wifi" && cols[0] !== "") {
                        root._detectedWifiDevice = cols[0];
                        root._deviceDetected = true;
                        break;
                    }
                }
            }
        }
    }

    Process {
        id: radioStateProc
        command: ["nmcli", "radio", "wifi"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                const val = text.trim().toLowerCase();
                if (val === "enabled" || val === "disabled") {
                    root._nmcliWifiEnabled = (val === "enabled");
                    root._nmcliRadioKnown = true;
                    if (root.wifiEnabled && (root._pendingRefresh || root._liveNetworks.length === 0)) {
                        const rescan = root._pendingRescan;
                        root._pendingRefresh = false;
                        root._pendingRescan = false;
                        root.refreshNetworks(rescan);
                    }
                }
            }
        }
    }

    Process {
        id: scanProc
        property bool rescan: false
        command: ["nmcli", "-t", "-f", "IN-USE,SSID,SIGNAL,SECURITY,FREQ", "device", "wifi", "list", "--rescan", rescan ? "yes" : "no"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                const bySsid = {};
                for (let i = 0; i < lines.length; ++i) {
                    const raw = lines[i];
                    if (!raw) continue;
                    const cols = root.splitNmcliLine(raw);
                    if (cols.length < 5) continue;
                    const inUse = cols[0].trim() === "*";
                    const ssid = cols[1];
                    if (!ssid) continue;
                    const signal = parseInt(cols[2], 10) || 0;
                    const security = cols[3].trim();
                    const band = root.parseBand(cols[4]);

                    const existing = bySsid[ssid];
                    if (!existing || inUse || (!existing.inUse && signal > existing.signal)) {
                        bySsid[ssid] = {
                            ssid: ssid,
                            signal: signal,
                            security: security,
                            band: band,
                            inUse: inUse
                        };
                    }
                }
                const list = Object.keys(bySsid).map((k) => bySsid[k]);
                list.sort((a, b) => {
                    if (a.inUse !== b.inUse) return a.inUse ? -1 : 1;
                    return b.signal - a.signal;
                });
                root._liveNetworks = list;
            }
        }
        onExited: {
            root.scanning = false;
        }
    }

    Process {
        id: radioProc
        property bool targetEnabled: true
        command: ["nmcli", "radio", "wifi", targetEnabled ? "on" : "off"]
        onExited: {
            if (!radioStateProc.running) radioStateProc.running = true;
            if (radioProc.targetEnabled) {
                root.checkEthernetBeforeWifi();
            } else {
                root._liveNetworks = [];
                root.checkDisconnectedWifi();
            }
        }
    }

    Process {
        id: connectProc
        property string targetSsid: ""
        property string errOut: ""
        stderr: StdioCollector {
            onStreamFinished: connectProc.errOut = text.trim()
        }
        onExited: (exitCode) => {
            root.connecting = false;
            root.connectingSsid = "";
            if (exitCode !== 0) {
                root.lastError = connectProc.errOut || ("Failed to connect to " + connectProc.targetSsid);
                SoundService.playActionError();
            } else {
                root.lastError = "";
                SoundService.playNetworkConnect();
            }
            root.refreshNetworks(false);
        }
    }

    Process {
        id: disconnectProc
        command: ["nmcli", "device", "disconnect", root.wifiDevice]
        onExited: {
            root.lastError = "";
            SoundService.playNetworkDisconnect();
            root.refreshNetworks(false);
            root.checkDisconnectedWifi();
        }
    }

    Process {
        id: checkWifiEthProc
        property string mode: "disconnect"
        command: ["nmcli", "-t", "-f", "DEVICE,TYPE,STATE", "device", "status"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                let wifiDisconnected = false;
                const connectedEth = [];
                const disconnectedEth = [];
                for (let i = 0; i < lines.length; ++i) {
                    const cols = root.splitNmcliLine(lines[i]);
                    if (cols.length < 3) continue;
                    const dev = cols[0];
                    const type = cols[1];
                    const state = cols[2];
                    const isWifi = (type === "wifi" || dev.indexOf("wlp") === 0);
                    const isEth = (type === "ethernet" || dev.indexOf("enp") === 0);
                    if (isWifi && state !== "connected" && state.indexOf("connecting") !== 0) {
                        wifiDisconnected = true;
                    } else if (isEth) {
                        if (state.indexOf("connected") === 0) {
                            connectedEth.push(dev);
                        } else if (state === "disconnected") {
                            disconnectedEth.push(dev);
                        }
                    }
                }
                if (checkWifiEthProc.mode === "connect") {
                    if (disconnectedEth.length > 0 && !ethActionProc.running) {
                        ethActionProc.command = ["nmcli", "device", "connect"].concat(disconnectedEth);
                        ethActionProc.running = true;
                    } else {
                        root.refreshNetworks(true);
                    }
                } else if (wifiDisconnected && connectedEth.length > 0 && !ethActionProc.running) {
                    ethActionProc.command = ["nmcli", "device", "disconnect"].concat(connectedEth);
                    ethActionProc.running = true;
                }
            }
        }
    }

    Process {
        id: ethActionProc
        running: false
        onExited: {
            root.refreshNetworks(false);
        }
    }

    onActiveSsidChanged: {
        if (!previewActive && (activeSsid === "Disconnected" || activeSsid === "Off")) {
            checkDisconnectedWifi();
        }
    }

    function toggleWifi() {
        setWifiEnabled(!wifiEnabled);
    }

    function setWifiEnabled(enabled) {
        if (previewActive) {
            previewWifiEnabled = enabled;
            return;
        }
        _nmcliWifiEnabled = enabled;
        _nmcliRadioKnown = true;
        if (Networking.wifiEnabled !== enabled) {
            Networking.wifiEnabled = enabled;
        }
        radioProc.targetEnabled = enabled;
        radioProc.running = false;
        radioProc.running = true;
    }

    function refreshNetworks(rescan) {
        if (previewActive) return;
        if (!_deviceDetected && !deviceProc.running) deviceProc.running = true;
        if (!wifiEnabled) {
            _liveNetworks = [];
            if (!_nmcliRadioKnown) {
                _pendingRefresh = true;
                _pendingRescan = !!rescan;
                if (!radioStateProc.running) radioStateProc.running = true;
            }
            return;
        }
        scanning = true;
        scanProc.rescan = !!rescan;
        scanProc.running = false;
        scanProc.running = true;
    }

    function connectToNetwork(ssid, password, isHidden) {
        if (!ssid || connecting) return;
        lastError = "";
        connecting = true;
        connectingSsid = ssid;
        connectProc.targetSsid = ssid;
        connectProc.errOut = "";

        const args = ["nmcli", "device", "wifi", "connect", ssid];
        if (password && password.length > 0) {
            args.push("password");
            args.push(password);
        }
        if (isHidden) {
            args.push("hidden");
            args.push("yes");
        }
        connectProc.command = args;
        connectProc.running = false;
        connectProc.running = true;
    }

    function disconnectActive() {
        if (disconnectProc.running) return;
        disconnectProc.running = true;
    }

    function checkDisconnectedWifi() {
        if (previewActive || checkWifiEthProc.running) return;
        checkWifiEthProc.mode = "disconnect";
        checkWifiEthProc.running = true;
    }

    function checkEthernetBeforeWifi() {
        if (previewActive || checkWifiEthProc.running) return;
        checkWifiEthProc.mode = "connect";
        checkWifiEthProc.running = true;
    }
}
