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
    property var previewSavedNetworks: []

    property bool _nmcliRadioKnown: false
    property bool _nmcliWifiEnabled: false
    property bool _deviceDetected: false
    property bool _pendingRefresh: false
    property bool _pendingRescan: false
    property bool _queuedScan: false
    property bool _queuedRescan: false

    readonly property bool wifiEnabled: previewActive
        ? previewWifiEnabled
        : (Networking.wifiEnabled || (_nmcliRadioKnown && _nmcliWifiEnabled))
    property string _detectedWifiDevice: "wlan0"
    readonly property string wifiDevice: previewActive ? previewDevice : _detectedWifiDevice
    property var _liveNetworks: []
    property var _liveSavedNetworks: []
    readonly property var savedNetworks: previewActive ? previewSavedNetworks : _liveSavedNetworks
    readonly property var networks: {
        const src = previewActive ? previewNetworks : _liveNetworks;
        const savedList = savedNetworks;
        const savedMap = {};
        for (let i = 0; i < savedList.length; ++i) {
            const p = savedList[i];
            if (p && p.name && !savedMap[p.name]) savedMap[p.name] = p;
        }
        const out = [];
        for (let j = 0; j < src.length; ++j) {
            const n = src[j];
            const prof = savedMap[n.ssid] || null;
            out.push({
                ssid: n.ssid,
                signal: n.signal,
                security: n.security,
                band: n.band,
                inUse: !!n.inUse,
                saved: !!prof || !!n.saved,
                autoconnect: prof ? !!prof.autoconnect : !!n.autoconnect,
                uuid: prof ? prof.uuid : (n.uuid || "")
            });
        }
        return out;
    }
    property bool scanning: false
    property bool connecting: false
    property string connectingSsid: ""
    property string lastError: ""
    property string passwordPromptNeededSsid: ""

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
        if (!savedProc.running) savedProc.running = true;
    }

    function savedProfileFor(ssid) {
        if (!ssid) return null;
        const list = savedNetworks;
        for (let i = 0; i < list.length; ++i) {
            if (list[i] && list[i].name === ssid) return list[i];
        }
        return null;
    }

    function isSaved(ssid) {
        return savedProfileFor(ssid) !== null;
    }

    function clearError() {
        lastError = "";
        passwordPromptNeededSsid = "";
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
        id: savedProc
        command: ["nmcli", "-t", "-f", "NAME,UUID,TYPE,AUTOCONNECT", "connection", "show"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                const byName = {};
                for (let i = 0; i < lines.length; ++i) {
                    const raw = lines[i];
                    if (!raw) continue;
                    const cols = root.splitNmcliLine(raw);
                    if (cols.length < 4) continue;
                    const name = cols[0];
                    const uuid = cols[1].trim();
                    const type = cols[2].trim();
                    const autoconnect = cols[3].trim().toLowerCase() === "yes";
                    if (type !== "802-11-wireless" || !name || !uuid) continue;
                    // Prefer first entry; if duplicate exists with autoconnect enabled, keep that one
                    const existing = byName[name];
                    if (!existing || (!existing.autoconnect && autoconnect)) {
                        byName[name] = { name: name, uuid: uuid, autoconnect: autoconnect };
                    }
                }
                const list = Object.keys(byName).map((k) => byName[k]);
                list.sort((a, b) => a.name.toLowerCase().localeCompare(b.name.toLowerCase()));
                root._liveSavedNetworks = list;
            }
        }
    }

    Timer {
        id: postConnectTimer
        interval: 600
        repeat: false
        onTriggered: {
            root.refreshSavedNetworks();
            root.refreshNetworks(false);
        }
    }

    Timer {
        id: scanRetryTimer
        interval: 900
        repeat: false
        onTriggered: {
            if (root.wifiEnabled && !root.previewActive) {
                root.refreshNetworks(true);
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
        property string outBuf: ""
        property string errOut: ""
        property bool _exited: false
        property int _exitCode: -1
        property bool _outDone: false
        property bool _errDone: false
        property bool _finished: false
        running: false

        function _reset() {
            scanFlushTimer.stop();
            outBuf = "";
            errOut = "";
            _exited = false;
            _exitCode = -1;
            _outDone = false;
            _errDone = false;
            _finished = false;
        }

        function _tryFinish(force) {
            if (_finished || !_exited) return;
            if (!force && (!_outDone || !_errDone)) return;
            _finished = true;
            scanFlushTimer.stop();
            const rawOut = outBuf || (stdout ? String(stdout.text || "") : "");
            const rawErr = (errOut || (stderr ? String(stderr.text || "") : "")).trim();
            if (_outDone || rawOut !== "") {
                const lines = rawOut.trim().split("\n");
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
            if (_exitCode !== 0 && rawErr !== "") {
                // Only surface real scan errors when not superseded by a queued scan
                if (!root._queuedScan) {
                    root.lastError = rawErr;
                }
            }
            scanProc.errOut = "";
            if (root._queuedScan) {
                const nextRescan = root._queuedRescan;
                root._queuedScan = false;
                root._queuedRescan = false;
                Qt.callLater(() => root._startScan(nextRescan));
            } else {
                root.scanning = false;
            }
        }

        property Timer scanFlushTimer: Timer {
            interval: 150
            repeat: false
            onTriggered: scanProc._tryFinish(true)
        }
        stderr: StdioCollector {
            onStreamFinished: {
                scanProc.errOut = text.trim();
                scanProc._errDone = true;
                scanProc._tryFinish(false);
            }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                scanProc.outBuf = text || "";
                scanProc._outDone = true;
                scanProc._tryFinish(false);
            }
        }
        onExited: (exitCode) => {
            scanProc._exited = true;
            scanProc._exitCode = exitCode;
            if (scanProc._outDone && scanProc._errDone) scanProc._tryFinish(false);
            else scanFlushTimer.restart();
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
                scanRetryTimer.restart();
            } else {
                scanRetryTimer.stop();
                root._queuedScan = false;
                root._liveNetworks = [];
                root.checkDisconnectedWifi();
            }
        }
    }

    Process {
        id: connectProc
        property string targetSsid: ""
        property bool usedSavedProfile: false
        property string errOut: ""
        property bool _exited: false
        property int _exitCode: -1
        property bool _errDone: false
        property bool _finished: false

        function _reset() {
            connectFlushTimer.stop();
            errOut = "";
            _exited = false;
            _exitCode = -1;
            _errDone = false;
            _finished = false;
        }

        function _tryFinish(force) {
            if (_finished || !_exited) return;
            if (!force && !_errDone) return;
            _finished = true;
            connectFlushTimer.stop();
            const rawErr = (errOut || (stderr ? String(stderr.text || "") : "")).trim();
            root.connecting = false;
            root.connectingSsid = "";
            if (_exitCode !== 0) {
                const msg = rawErr || ("Failed to connect to " + connectProc.targetSsid);
                root.lastError = msg;
                if (connectProc.usedSavedProfile) {
                    const lower = msg.toLowerCase();
                    if (lower.indexOf("secret") !== -1 || lower.indexOf("password") !== -1 || lower.indexOf("key") !== -1) {
                        root.passwordPromptNeededSsid = connectProc.targetSsid;
                    }
                }
                SoundService.playActionError();
            } else {
                root.lastError = "";
                root.passwordPromptNeededSsid = "";
                SoundService.playNetworkConnect();
            }
            connectProc.usedSavedProfile = false;
            postConnectTimer.restart();
        }

        property Timer connectFlushTimer: Timer {
            interval: 150
            repeat: false
            onTriggered: connectProc._tryFinish(true)
        }
        stderr: StdioCollector {
            onStreamFinished: {
                connectProc.errOut = text.trim();
                connectProc._errDone = true;
                connectProc._tryFinish(false);
            }
        }
        onExited: (exitCode) => {
            connectProc._exited = true;
            connectProc._exitCode = exitCode;
            if (connectProc._errDone) connectProc._tryFinish(false);
            else connectFlushTimer.restart();
        }
    }

    Process {
        id: disconnectProc
        onExited: {
            root.lastError = "";
            SoundService.playNetworkDisconnect();
            postConnectTimer.restart();
            root.checkDisconnectedWifi();
        }
    }

    Process {
        id: profileActionProc
        property string errOut: ""
        property bool _exited: false
        property int _exitCode: -1
        property bool _errDone: false
        property bool _finished: false

        function _reset() {
            profileFlushTimer.stop();
            errOut = "";
            _exited = false;
            _exitCode = -1;
            _errDone = false;
            _finished = false;
        }

        function _tryFinish(force) {
            if (_finished || !_exited) return;
            if (!force && !_errDone) return;
            _finished = true;
            profileFlushTimer.stop();
            const rawErr = (errOut || (stderr ? String(stderr.text || "") : "")).trim();
            if (_exitCode !== 0 && rawErr !== "") {
                root.lastError = rawErr;
                SoundService.playActionError();
            }
            profileActionProc.errOut = "";
            root.refreshSavedNetworks();
            root.refreshNetworks(false);
        }

        property Timer profileFlushTimer: Timer {
            interval: 150
            repeat: false
            onTriggered: profileActionProc._tryFinish(true)
        }
        stderr: StdioCollector {
            onStreamFinished: {
                profileActionProc.errOut = text.trim();
                profileActionProc._errDone = true;
                profileActionProc._tryFinish(false);
            }
        }
        onExited: (exitCode) => {
            profileActionProc._exited = true;
            profileActionProc._exitCode = exitCode;
            if (profileActionProc._errDone) profileActionProc._tryFinish(false);
            else profileFlushTimer.restart();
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

    function _startScan(rescan) {
        const args = ["nmcli", "-t", "-f", "IN-USE,SSID,SIGNAL,SECURITY,FREQ", "device", "wifi", "list"];
        if (_deviceDetected && _detectedWifiDevice !== "") {
            args.push("ifname");
            args.push(_detectedWifiDevice);
        }
        args.push("--rescan");
        args.push(rescan ? "yes" : "no");
        scanProc._reset();
        scanProc.rescan = !!rescan;
        scanProc.command = args;
        scanProc.running = true;
    }

    function refreshSavedNetworks() {
        if (previewActive) return;
        if (!savedProc.running) savedProc.running = true;
    }

    function refreshNetworks(rescan) {
        if (previewActive) return;
        if (!_deviceDetected && !deviceProc.running) deviceProc.running = true;
        refreshSavedNetworks();
        if (!wifiEnabled) {
            _liveNetworks = [];
            scanning = false;
            _queuedScan = false;
            if (!_nmcliRadioKnown) {
                _pendingRefresh = true;
                _pendingRescan = !!rescan;
                if (!radioStateProc.running) radioStateProc.running = true;
            }
            return;
        }
        if (scanProc.running) {
            _queuedScan = true;
            _queuedRescan = _queuedRescan || !!rescan;
            return;
        }
        scanning = true;
        _startScan(!!rescan);
    }

    function connectToNetwork(ssid, password, isHidden) {
        if (!ssid || connecting) return;
        clearError();
        if (previewActive) {
            const out = [];
            let found = false;
            for (let i = 0; i < previewNetworks.length; ++i) {
                const n = previewNetworks[i];
                const isTarget = n.ssid === ssid;
                if (isTarget) found = true;
                out.push({
                    ssid: n.ssid,
                    signal: n.signal,
                    security: n.security,
                    band: n.band,
                    inUse: isTarget
                });
            }
            if (!found) {
                out.unshift({ ssid: ssid, signal: 80, security: password ? "WPA2" : "", band: "5 GHz", inUse: true });
            }
            previewNetworks = out;
            if (!isSaved(ssid)) {
                previewSavedNetworks = previewSavedNetworks.concat([{ name: ssid, uuid: "preview-" + ssid, autoconnect: true }]);
            }
            return;
        }

        connecting = true;
        connectingSsid = ssid;
        connectProc._reset();
        connectProc.targetSsid = ssid;

        const hasPassword = !!(password && password.length > 0);
        const saved = (!isHidden && !hasPassword) ? savedProfileFor(ssid) : null;

        if (saved && saved.uuid) {
            connectProc.usedSavedProfile = true;
            connectProc.command = ["nmcli", "connection", "up", "uuid", saved.uuid];
        } else {
            connectProc.usedSavedProfile = false;
            const args = ["nmcli", "device", "wifi", "connect", ssid];
            if (hasPassword) {
                args.push("password");
                args.push(password);
            }
            if (isHidden) {
                args.push("hidden");
                args.push("yes");
            }
            if (_deviceDetected && _detectedWifiDevice !== "") {
                args.push("ifname");
                args.push(_detectedWifiDevice);
            }
            connectProc.command = args;
        }
        connectProc.running = false;
        connectProc.running = true;
    }

    function setAutoconnect(uuid, enabled) {
        if (!uuid) return;
        if (previewActive) {
            const out = [];
            for (let i = 0; i < previewSavedNetworks.length; ++i) {
                const p = previewSavedNetworks[i];
                out.push({
                    name: p.name,
                    uuid: p.uuid,
                    autoconnect: p.uuid === uuid ? !!enabled : !!p.autoconnect
                });
            }
            previewSavedNetworks = out;
            return;
        }
        if (profileActionProc.running) return;
        profileActionProc._reset();
        profileActionProc.command = ["nmcli", "connection", "modify", "uuid", uuid, "connection.autoconnect", enabled ? "yes" : "no"];
        profileActionProc.running = true;
    }

    function forgetNetwork(uuid) {
        if (!uuid) return;
        if (previewActive) {
            previewSavedNetworks = previewSavedNetworks.filter((p) => p.uuid !== uuid);
            return;
        }
        if (profileActionProc.running) return;
        profileActionProc._reset();
        profileActionProc.command = ["nmcli", "connection", "delete", "uuid", uuid];
        profileActionProc.running = true;
    }

    function disconnectActive() {
        if (previewActive) {
            const out = [];
            for (let i = 0; i < previewNetworks.length; ++i) {
                const n = previewNetworks[i];
                out.push({ ssid: n.ssid, signal: n.signal, security: n.security, band: n.band, inUse: false });
            }
            previewNetworks = out;
            return;
        }
        if (disconnectProc.running) return;
        const dev = (_deviceDetected && _detectedWifiDevice !== "") ? _detectedWifiDevice : root.wifiDevice;
        disconnectProc.command = ["nmcli", "device", "disconnect", dev];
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
