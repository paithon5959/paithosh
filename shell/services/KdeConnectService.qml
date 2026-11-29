// ponytail: battery % omitted to keep backend pure kdeconnect-cli; add busctl D-Bus battery query only if requested
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    // Service & activity state
    property bool cliChecked: false
    property bool cliAvailable: true
    property bool daemonReady: true
    property bool scanning: false
    property bool sending: false
    property bool busy: false
    property bool transferActive: false
    property bool _externalJobActive: false
    property real transferProgress: 0.0
    property string transferSpeedText: ""
    readonly property int transferPct: Math.max(0, Math.min(100, Math.round(transferProgress)))
    property string localDeviceId: ""
    property string lastActionText: ""
    property string lastError: ""

    // Device & backend inventory
    property var devices: []         // [{ id, name, paired, reachable, online }]
    property var onlineDevices: []   // filtered paired && reachable
    property var backends: []        // [{ label, id, enabled }]
    property string preferredDeviceId: ""

    readonly property var activeDevice: {
        const list = devices || [];
        if (preferredDeviceId !== "") {
            for (let i = 0; i < list.length; ++i) {
                if (list[i].id === preferredDeviceId) return list[i];
            }
        }
        const avail = onlineDevices || [];
        if (avail.length > 0) return avail[0];
        for (let i = 0; i < list.length; ++i) {
            if (list[i].paired) return list[i];
        }
        return list.length > 0 ? list[0] : null;
    }

    readonly property bool online: activeDevice ? Boolean(activeDevice.online) : false
    readonly property bool hasAnyOnline: (onlineDevices || []).length > 0
    readonly property string deviceId: activeDevice ? activeDevice.id : ""
    readonly property string deviceName: activeDevice ? activeDevice.name : "No paired device"

    readonly property var dropTargetDevice: {
        const avail = onlineDevices || [];
        if (avail.length === 0) return null;
        if (preferredDeviceId !== "") {
            for (let i = 0; i < avail.length; ++i) {
                if (avail[i].id === preferredDeviceId) return avail[i];
            }
        }
        return avail[0];
    }
    readonly property string dropTargetName: dropTargetDevice ? dropTargetDevice.name : ""

    readonly property string statusSummary: {
        if (!cliChecked) return "Checking phone link...";
        if (!cliAvailable || !daemonReady) return "KDE Connect service unavailable";
        if (online) return "Connected to " + deviceName;
        const avail = onlineDevices || [];
        if (avail.length > 0 && avail[0]) return "Connected to " + avail[0].name;
        if ((devices || []).length > 0) return "No connected phone nearby";
        return "No paired devices";
    }

    // Persisted preferences
    property bool _hydrating: false
    property string preset: "quick_drop" // "quick_drop" | "manual" | "low_power"
    property bool dropEnabled: true
    property bool dropOpenOnOffline: false
    property bool dropSoundEnabled: true
    property int pollIntervalSec: 15

    // Tier-3 on-demand inspection state
    property string encryptionInfo: ""
    property var notifications: []
    property var remoteCommands: []

    // Internal queue & tracking state
    property bool _listBusy: false
    property bool _backendBusy: false
    property bool _preflightBusy: false
    property var _shareQueue: []
    property var _shareTarget: null
    property int _shareTotal: 0
    property int _shareSent: 0
    property int _shareFailed: 0
    property string _shareLastBase: "file"
    property string _shareLastErr: ""
    property var _actionQueue: []
    property bool _actionBusy: false
    property bool _watchActive: false
    property bool _ssBusy: false
    property bool _sockSeen: false
    property bool _cliDone: false
    property int _sockGone: 0
    property double _cliDoneAt: 0
    property double _lastTs: 0
    property double _lastBytes: 0
    property double _lastSum: 0
    property double _speedEma: 0
    property double _watchTotal: 0
    property var _sockMax: ({})

    signal dropStatusChanged(bool active, string message, string tone)
    signal transferStarted()
    signal incomingFileReceived(string filePath, string deviceId)
    signal openKdeTabRequested()
    signal mountPathReady(string mountPath, string deviceId)
    signal settingsChanged()

    function _emitSettingsChanged() {
        if (!_hydrating) settingsChanged();
    }

    onPreferredDeviceIdChanged: _emitSettingsChanged()
    onPresetChanged: _emitSettingsChanged()
    onDropEnabledChanged: _emitSettingsChanged()
    onDropOpenOnOfflineChanged: _emitSettingsChanged()
    onDropSoundEnabledChanged: _emitSettingsChanged()
    onPollIntervalSecChanged: _emitSettingsChanged()

    Component {
        id: cliProcComp
        Process {
            id: proc
            property var cb: null
            property string outBuf: ""
            property string errBuf: ""
            property bool _stdoutDone: false
            property bool _stderrDone: false
            property bool _exited: false
            property int _exitCode: -1
            property bool _finished: false

            function tryFinish() {
                if (_finished || !_stdoutDone || !_stderrDone || !_exited) return;
                _finished = true;
                const fn = cb;
                const ok = _exitCode === 0;
                const out = outBuf;
                const err = errBuf;
                const code = _exitCode;
                if (fn) fn(ok, out, err, code);
                destroy();
            }

            stdout: StdioCollector {
                onStreamFinished: {
                    proc.outBuf = text || "";
                    proc._stdoutDone = true;
                    proc.tryFinish();
                }
            }
            stderr: StdioCollector {
                onStreamFinished: {
                    proc.errBuf = text || "";
                    proc._stderrDone = true;
                    proc.tryFinish();
                }
            }
            onExited: function(exitCode) {
                proc._exitCode = exitCode;
                proc._exited = true;
                proc.tryFinish();
            }
        }
    }

    function _runCmd(argv, cb) {
        cliProcComp.createObject(root, {
            command: argv,
            cb: cb || null,
            running: true
        });
    }

    function _runCli(cliArgs, cb) {
        root._runCmd(["env", "LC_ALL=C.UTF-8", "kdeconnect-cli"].concat(cliArgs || []), cb);
    }

    // ---- Real transfer tracking ----
    // Measured: `kdeconnect-cli --share` exits in <100ms and kdeconnectd never reports upload progress to
    // kuiserver/JobView (0 D-Bus calls during a 100 MB send). The only real signal is kdeconnectd's payload
    // TCP socket (ports 1739-1764): `bytes_acked` grows with the data actually delivered to the phone.
    // ponytail: send direction only (total = stat size of shared files); receive % needs the packet's payloadSize.
    function _fmtSpeed(bps) {
        if (bps >= 1048576) return (bps / 1048576).toFixed(1) + " MB/s";
        if (bps >= 1024) return Math.round(bps / 1024) + " KB/s";
        return bps > 0 ? (Math.round(bps) + " B/s") : "";
    }

    function _parseSockets(out) {
        const lines = String(out || "").split(/\r?\n/);
        const res = [];
        let key = "";
        for (let i = 0; i < lines.length; ++i) {
            const line = lines[i];
            if (line.trim() === "") continue;
            if (/^\s/.test(line)) {
                if (key === "") continue;
                const m = line.match(/bytes_acked:(\d+)/);
                res.push({ key: key, acked: m ? parseInt(m[1], 10) : 0 });
                key = "";
            } else {
                const t = line.trim().split(/\s+/);
                key = t.length >= 5 ? t[4] : "";
            }
        }
        return res;
    }

    function _startWatch(totalBytes) {
        root._watchTotal = Math.max(0, totalBytes);
        root._sockMax = ({});
        root._sockSeen = false;
        root._sockGone = 0;
        root._cliDone = false;
        root._cliDoneAt = 0;
        root._lastBytes = 0;
        root._lastTs = 0;
        root._speedEma = 0;
        root.transferSpeedText = "";
        root.transferProgress = 1.0;
        root._watchActive = true;
    }

    function _stopWatch() {
        root._watchActive = false;
    }

    function _pollSockets() {
        if (!root._watchActive || root._ssBusy) return;
        root._ssBusy = true;
        root._runCmd(["ss", "-tinH", "( sport >= :1739 and sport <= :1764 )"], function(ok, out) {
            root._ssBusy = false;
            if (!root._watchActive) return;
            root._onSockPoll(ok ? root._parseSockets(out) : []);
        });
    }

    function _onSockPoll(socks) {
        const now = Date.now();
        if (socks.length > 0) {
            root._sockSeen = true;
            root._sockGone = 0;
            let sum = 0;
            for (let i = 0; i < socks.length; ++i) {
                if (socks[i].acked > (root._sockMax[socks[i].key] || 0)) root._sockMax[socks[i].key] = socks[i].acked;
            }
            for (const k in root._sockMax) sum += root._sockMax[k];
            root._lastSum = sum;

            if (root._lastTs > 0) {
                const dt = (now - root._lastTs) / 1000;
                if (dt > 0.05) {
                    const inst = Math.max(0, (sum - root._lastBytes) / dt);
                    root._speedEma = root._speedEma > 0 ? (root._speedEma * 0.6 + inst * 0.4) : inst;
                    root._lastTs = now;
                    root._lastBytes = sum;
                }
            } else {
                root._lastTs = now;
                root._lastBytes = sum;
            }

            if (root._externalJobActive) return;
            if (root._watchTotal > 0) {
                const pct = Math.min(99.0, (sum / root._watchTotal) * 100.0);
                if (pct > root.transferProgress) root.transferProgress = pct;
            }
            root.transferSpeedText = root._fmtSpeed(root._speedEma);
        } else if (root._sockSeen) {
            root._sockGone += 1;
            if (root._sockGone >= 2 && root._cliDone) root._finishWatch();
        } else if (root._cliDone && (now - root._cliDoneAt) > 3000) {
            root._finishWatch();   // text/URL or tiny file: finished between polls
        }
    }

    function _finishWatch() {
        const interrupted = root._sockSeen && root._watchTotal > 0 && root._lastSum < root._watchTotal * 0.9;
        root._stopWatch();
        if (interrupted) {
            root.sending = false;
            root.transferSpeedText = "";
            root.transferActive = false;
            root.transferProgress = 0.0;
            root.lastError = "Transfer interrupted";
            root.dropStatusChanged(true, "Transfer interrupted", "error");
            dropHideTimer.restart();
            return;
        }
        root._finishShareFallback();
    }

    function _detectServiceFault(ok, outText, errText, exitCode) {
        const err = String(errText || "").trim();
        const combined = (err + "\n" + String(outText || "")).toLowerCase();
        if (exitCode === 127 || combined.indexOf("no such file or directory") !== -1 || combined.indexOf("not found") !== -1 && combined.indexOf("kdeconnect-cli") !== -1) {
            root.cliAvailable = false;
            root.daemonReady = false;
            return "KDE Connect CLI tool is not installed";
        }
        root.cliAvailable = true;
        if (!ok && (
            combined.indexOf("could not connect") !== -1 ||
            combined.indexOf("cannot connect") !== -1 ||
            combined.indexOf("org.freedesktop.dbus.error") !== -1 ||
            combined.indexOf("serviceunknown") !== -1 ||
            combined.indexOf("not running") !== -1 ||
            combined.indexOf("no reply") !== -1
        )) {
            root.daemonReady = false;
            return "KDE Connect background service is not running";
        }
        if (ok) root.daemonReady = true;
        return ok ? "" : (err !== "" ? err.split("\n")[0] : ("Command failed (exit " + exitCode + ")"));
    }

    function parseDeviceList(rawText) {
        const lines = String(rawText || "").split(/\r?\n/);
        const out = [];
        for (let i = 0; i < lines.length; ++i) {
            const line = lines[i].trim();
            if (!line || /^\d+\s+devices?\s+found$/i.test(line)) continue;
            const sm = line.match(/\s+\(([^)]*)\)\s*$/);
            if (!sm) continue;
            const status = sm[1].toLowerCase();
            const head = line.slice(0, sm.index).replace(/\s+on\s+\S+(?:\s+via\s+\S+)?\s*$/i, "").trim();
            const dm = head.match(/^-\s+(.+):\s+(\S+)$/);
            if (!dm) continue;
            const name = dm[1].trim();
            const id = dm[2].trim();
            const paired = /\bpaired\b/.test(status);
            const reachable = /\breachable\b/.test(status);
            out.push({
                id: id,
                name: name,
                paired: paired,
                reachable: reachable,
                online: paired && reachable
            });
        }
        return out;
    }

    function parseAvailableList(rawText) {
        const lines = String(rawText || "").split(/\r?\n/);
        const out = [];
        for (let i = 0; i < lines.length; ++i) {
            const line = lines[i].trim();
            if (!line || /^\d+\s+devices?\s+found$/i.test(line)) continue;
            const sp = line.search(/\s+/);
            if (sp <= 0) continue;
            const id = line.slice(0, sp).trim();
            const name = line.slice(sp).trim() || id;
            if (!id) continue;
            out.push({
                id: id,
                name: name,
                paired: true,
                reachable: true,
                online: true
            });
        }
        return out;
    }

    function parseBackendList(rawText) {
        const lines = String(rawText || "").split(/\r?\n/);
        const out = [];
        for (let i = 0; i < lines.length; ++i) {
            const line = lines[i].trim();
            if (!line) continue;
            const parts = line.split("|");
            if (parts.length < 3) continue;
            const label = parts[0].trim();
            const id = parts[1].trim();
            const enabled = parts[2].trim().toLowerCase() === "enabled";
            if (id) out.push({ label: label || id, id: id, enabled: enabled });
        }
        return out;
    }

    function normalizeDropTargets(rawItems) {
        const rawList = Array.isArray(rawItems) ? rawItems : [rawItems];
        const out = [];
        for (let i = 0; i < rawList.length; ++i) {
            const chunk = String(rawList[i] === undefined || rawList[i] === null ? "" : rawList[i]);
            const lines = chunk.split(/\r?\n/);
            for (let j = 0; j < lines.length; ++j) {
                const s = lines[j].trim();
                if (!s || s.startsWith("#")) continue;
                if (/^file:\/\//i.test(s)) {
                    let path = s.replace(/^file:\/\/(?:localhost)?/i, "");
                    try {
                        path = decodeURIComponent(path);
                    } catch (e) {}
                    if (path.startsWith("/")) {
                        const base = path.split("/").filter(Boolean).pop() || path;
                        out.push({ kind: "file", value: path, baseName: base });
                    }
                } else if (/^https?:\/\//i.test(s)) {
                    out.push({ kind: "url", value: s, baseName: s.replace(/^https?:\/\//i, "").slice(0, 32) });
                } else if (s.startsWith("/")) {
                    const base = s.split("/").filter(Boolean).pop() || s;
                    out.push({ kind: "file", value: s, baseName: base });
                } else {
                    out.push({ kind: "text", value: s, baseName: s.slice(0, 28) });
                }
            }
        }
        return out;
    }

    function _syncDevices(parsedDevices) {
        root.devices = parsedDevices;
        const avail = [];
        for (let i = 0; i < parsedDevices.length; ++i) {
            if (parsedDevices[i].online) avail.push(parsedDevices[i]);
        }
        root.onlineDevices = avail;
    }

    function _syncOnlineFromAvailable(availList) {
        root.onlineDevices = availList;
        if ((root.devices || []).length === 0) {
            root.devices = availList;
            return;
        }
        const availById = {};
        for (let i = 0; i < availList.length; ++i) availById[availList[i].id] = availList[i];
        const updated = [];
        const seen = {};
        for (let i = 0; i < root.devices.length; ++i) {
            const d = root.devices[i];
            seen[d.id] = true;
            const live = availById[d.id];
            updated.push({
                id: d.id,
                name: live ? live.name : d.name,
                paired: live ? true : d.paired,
                reachable: live ? true : (d.online ? false : d.reachable),
                online: Boolean(live)
            });
        }
        for (let i = 0; i < availList.length; ++i) {
            if (!seen[availList[i].id]) updated.push(availList[i]);
        }
        root.devices = updated;
    }

    function _refreshListAndBackends() {
        if (!root._listBusy) {
            root._listBusy = true;
            root._runCli(["-l"], function(ok, out, err, code) {
                root._listBusy = false;
                root.cliChecked = true;
                const fault = root._detectServiceFault(ok, out, err, code);
                if (ok) {
                    root._syncDevices(root.parseDeviceList(out));
                } else if (fault !== "") {
                    root.lastError = fault;
                    root._syncDevices([]);
                }
            });
        }
        if (!root._backendBusy) {
            root._backendBusy = true;
            root._runCli(["-b"], function(ok, out, _err, _code) {
                root._backendBusy = false;
                if (ok) root.backends = root.parseBackendList(out);
            });
        }
        if (root.localDeviceId === "" && root.cliAvailable) {
            root._runCli(["--my-id"], function(ok, out, _err, _code) {
                if (ok) {
                    const idStr = String(out || "").trim().split(/\r?\n/)[0] || "";
                    if (idStr) root.localDeviceId = idStr;
                }
            });
        }
    }

    function refresh(networkScan) {
        if (networkScan) {
            if (root.scanning) return;
            root.scanning = true;
            root.lastError = "";
            root._runCli(["--refresh"], function(ok, out, err, code) {
                const fault = root._detectServiceFault(ok, out, err, code);
                if (!ok && fault !== "") root.lastError = fault;
                scanFollowupTimer.restart();
            });
        } else {
            root._refreshListAndBackends();
        }
    }

    function refreshAvailable(callback) {
        if (root._preflightBusy) {
            if (callback) callback(false, root.onlineDevices, "Check already in progress");
            return;
        }
        root._preflightBusy = true;
        root._runCli(["--list-available", "--id-name-only"], function(ok, out, err, code) {
            root._preflightBusy = false;
            root.cliChecked = true;
            const fault = root._detectServiceFault(ok, out, err, code);
            if (!ok) {
                if (callback) callback(false, [], fault);
                return;
            }
            const avail = root.parseAvailableList(out);
            root._syncOnlineFromAvailable(avail);
            if (callback) callback(true, avail, "");
        });
    }

    function handleIslandDrop(rawItems) {
        if (!root.dropEnabled) return;
        const targets = root.normalizeDropTargets(rawItems);
        if (targets.length === 0) return;

        dropHideTimer.stop();
        root.lastError = "";
        root.transferActive = true;
        root.transferProgress = 8.0;
        root.dropStatusChanged(true, "Checking phone connection...", "info");

        // Fresh live pre-flight connection check before ever invoking --share
        root._runCli(["--list-available", "--id-name-only"], function(ok, out, err, code) {
            root.cliChecked = true;
            const fault = root._detectServiceFault(ok, out, err, code);
            if (!ok) {
                root.sending = false;
                root.transferActive = false;
                root.transferProgress = 0.0;
                root.lastError = fault || "KDE Connect service unavailable";
                root.dropStatusChanged(true, "No phone connected", "warn");
                dropHideTimer.restart();
                if (root.dropOpenOnOffline) root.openKdeTabRequested();
                return;
            }

            const avail = root.parseAvailableList(out);
            root._syncOnlineFromAvailable(avail);

            let target = null;
            if (root.preferredDeviceId !== "") {
                for (let i = 0; i < avail.length; ++i) {
                    if (avail[i].id === root.preferredDeviceId) {
                        target = avail[i];
                        break;
                    }
                }
            }
            if (!target && avail.length > 0) target = avail[0];

            if (!target) {
                root.sending = false;
                root.transferActive = false;
                root.transferProgress = 0.0;
                root.lastError = "No connected phone found";
                root.dropStatusChanged(true, "No phone connected", "warn");
                dropHideTimer.restart();
                if (root.dropOpenOnOffline) root.openKdeTabRequested();
                return;
            }

            if (root.sending) {
                root._shareTarget = target;
                root._shareQueue = root._shareQueue.concat(targets);
                root._shareTotal += targets.length;
                root._fileBytes(targets, function(n) { root._watchTotal += n; });
                return;
            }
            root._shareTarget = target;
            root._shareQueue = targets;
            root._shareTotal = targets.length;
            root._shareSent = 0;
            root._shareFailed = 0;
            root._shareLastBase = targets[0].baseName;
            root._shareLastErr = "";
            root.transferActive = true;
            root.transferProgress = 1.0;
            root.sending = true;
            root._fileBytes(targets, function(n) {
                root._startWatch(n);
                root.transferStarted();
                root._runNextShare();
            });
        });
    }

    function _fileBytes(targets, cb) {
        const paths = [];
        for (let i = 0; i < targets.length; ++i) {
            if (targets[i].kind === "file") paths.push(targets[i].value);
        }
        if (paths.length === 0) { cb(0); return; }
        root._runCmd(["stat", "-L", "-c", "%s", "--"].concat(paths), function(ok, out) {
            let sum = 0;
            const lines = String(out || "").split(/\r?\n/);
            for (let i = 0; i < lines.length; ++i) {
                const n = parseInt(lines[i], 10);
                if (n > 0) sum += n;
            }
            cb(sum);
        });
    }

    function applyExternalTransferProgress(state, percent, message) {
        const st = String(state || "").toLowerCase();
        const pct = Math.max(0, Math.min(100, Number(percent) || 0));
        const rawMsg = String(message || "").trim();
        const pipeIdx = rawMsg.lastIndexOf("|");
        const info = pipeIdx !== -1 ? rawMsg.slice(0, pipeIdx).trim() : rawMsg;
        const speedTxt = pipeIdx !== -1 ? rawMsg.slice(pipeIdx + 1).trim() : "";
        const tName = root._shareTarget ? root._shareTarget.name : root.deviceName;
        const base = info !== "" ? info : root._shareLastBase;

        dropHideTimer.stop();

        if (st === "progress") {
            root._externalJobActive = true;
            if (!root.sending) {
                root.sending = true;
                root.transferStarted();
            }
            root.transferActive = true;
            root.transferProgress = pct;
            if (speedTxt !== "") root.transferSpeedText = speedTxt;
            const lbl = base !== "" ? ("Transferring " + base) : ("Transferring → " + tName);
            root.dropStatusChanged(true, lbl, "info");
        } else if (st === "done") {
            root._stopWatch();
            root._externalJobActive = false;
            root.sending = false;
            root.transferActive = true;
            root.transferProgress = 100.0;
            root.transferSpeedText = "";
            const msg = base !== "" ? ("Sent " + base + " → " + tName) : ("Transfer complete → " + tName);
            root.lastActionText = msg;
            root.lastError = "";
            root.dropStatusChanged(true, msg, "ok");
            dropHideTimer.restart();
        } else if (st === "error") {
            root._stopWatch();
            root._externalJobActive = false;
            root.sending = false;
            root.transferActive = false;
            root.transferProgress = 0.0;
            root.transferSpeedText = "";
            const msg = info !== "" ? info : ("Failed to send " + base);
            root.lastError = msg;
            root.dropStatusChanged(true, msg, "error");
            dropHideTimer.restart();
        }
    }

    function _finishShareFallback() {
        if (root._externalJobActive) return;
        root.sending = false;
        const tName = root._shareTarget ? root._shareTarget.name : "phone";
        let msg = "";
        let tone = "ok";
        if (root._shareFailed === 0) {
            msg = root._shareTotal === 1
                ? ("Sent " + root._shareLastBase + " → " + tName)
                : ("Sent " + root._shareSent + " files → " + tName);
            root.lastActionText = msg;
            root.lastError = "";
            root.transferProgress = 100.0;
            tone = "ok";
        } else if (root._shareSent > 0) {
            msg = "Sent " + root._shareSent + "/" + root._shareTotal + " (" + root._shareFailed + " failed)";
            root.lastError = root._shareLastErr || msg;
            root.transferProgress = Math.round((root._shareSent / Math.max(1, root._shareTotal)) * 100);
            tone = "warn";
        } else {
            msg = "Failed to send " + root._shareLastBase;
            root.lastError = root._shareLastErr || msg;
            root.transferActive = false;
            root.transferProgress = 0.0;
            tone = "error";
        }
        root.dropStatusChanged(true, msg, tone);
        dropHideTimer.restart();
    }

    function _runNextShare() {
        if (root._shareQueue.length === 0) {
            root._cliDone = true;
            root._cliDoneAt = Date.now();
            if (root._shareFailed === root._shareTotal) {
                root._stopWatch();
                root._finishShareFallback();
            }
            return;
        }

        const item = root._shareQueue.shift();
        const doneCount = root._shareTotal - root._shareQueue.length;
        const target = root._shareTarget;
        root._shareLastBase = item.baseName;

        const progMsg = root._shareTotal > 1
            ? ("Sending " + doneCount + "/" + root._shareTotal + " → " + target.name + "...")
            : ("Sending " + item.baseName + " → " + target.name + "...");
        root.dropStatusChanged(true, progMsg, "info");

        const flag = item.kind === "text" ? "--share-text" : "--share";
        root._runCli(["-d", target.id, flag, item.value], function(ok, out, err, _code) {
            const errTrim = String(err || "").trim();
            const failed = !ok || /^error:/i.test(errTrim) || errTrim.indexOf("Couldn't find") !== -1;
            if (failed) {
                root._shareFailed += 1;
                root._shareLastErr = errTrim !== "" ? errTrim.split("\n")[0] : ("Unable to share " + item.baseName);
            } else {
                root._shareSent += 1;
            }
            root._runNextShare();
        });
    }

    function sendFile(pathOrName) {
        handleIslandDrop([pathOrName]);
    }

    function _resolveTargetId(explicitId) {
        if (explicitId && explicitId !== "") return explicitId;
        return root.deviceId;
    }

    function _enqueueAction(cliArgs, okMsg, onDone) {
        root._actionQueue.push({ args: cliArgs, okMsg: okMsg || "", onDone: onDone || null });
        if (!root._actionBusy) _pumpActionQueue();
    }

    function _pumpActionQueue() {
        if (root._actionQueue.length === 0) {
            root._actionBusy = false;
            root.busy = false;
            return;
        }
        root._actionBusy = true;
        root.busy = true;
        const job = root._actionQueue.shift();
        root._runCli(job.args, function(ok, out, err, code) {
            const errTrim = String(err || "").trim();
            const hasErrLine = /^error:/i.test(errTrim) || errTrim.indexOf("Couldn't find") !== -1;
            const success = ok && !hasErrLine;
            if (!success) {
                const fault = root._detectServiceFault(false, out, err, code);
                root.lastError = fault || "Action failed";
            } else {
                root.daemonReady = true;
                root.lastError = "";
                if (job.okMsg !== "") root.lastActionText = job.okMsg;
            }
            if (job.onDone) job.onDone(success, out, errTrim);
            root._pumpActionQueue();
        });
    }

    function ping(targetId, customMsg) {
        const id = _resolveTargetId(targetId);
        if (!id) { root.lastError = "No connected device selected"; return; }
        const msg = String(customMsg || "").trim();
        const args = msg !== "" ? ["-d", id, "--ping-msg", msg] : ["-d", id, "--ping"];
        _enqueueAction(args, msg !== "" ? ("Pinged " + root.deviceName + ": " + msg) : ("Pinged " + root.deviceName));
    }

    function ring(targetId) {
        const id = _resolveTargetId(targetId);
        if (!id) { root.lastError = "No connected device selected"; return; }
        _enqueueAction(["-d", id, "--ring"], "Ringing " + root.deviceName + "...");
    }

    function sendClipboard(targetId) {
        const id = _resolveTargetId(targetId);
        if (!id) { root.lastError = "No connected device selected"; return; }
        _enqueueAction(["-d", id, "--send-clipboard"], "Sent clipboard to " + root.deviceName);
    }

    function shareText(text, targetId) {
        const id = _resolveTargetId(targetId);
        const body = String(text || "").trim();
        if (!id || !body) return;
        _enqueueAction(["-d", id, "--share-text", body], "Shared text to " + root.deviceName);
    }

    function lockDevice(targetId) {
        const id = _resolveTargetId(targetId);
        if (!id) { root.lastError = "No connected device selected"; return; }
        _enqueueAction(["-d", id, "--lock"], "Locked " + root.deviceName);
    }

    function unlockDevice(targetId) {
        const id = _resolveTargetId(targetId);
        if (!id) { root.lastError = "No connected device selected"; return; }
        _enqueueAction(["-d", id, "--unlock"], "Unlocked " + root.deviceName);
    }

    function pairDevice(targetId) {
        const id = _resolveTargetId(targetId);
        if (!id) return;
        _enqueueAction(["-d", id, "--pair"], "Pairing request sent", function() {
            root.refresh(false);
        });
    }

    function unpairDevice(targetId) {
        const id = _resolveTargetId(targetId);
        if (!id) return;
        _enqueueAction(["-d", id, "--unpair"], "Device unpaired", function(ok) {
            if (ok && root.preferredDeviceId === id) root.preferredDeviceId = "";
            root.refresh(false);
        });
    }

    function setBackendEnabled(backendId, enabled) {
        if (!backendId) return;
        const flag = enabled ? "--enable-backend" : "--disable-backend";
        _enqueueAction([flag, backendId], (enabled ? "Enabled " : "Disabled ") + backendId + " transport", function() {
            root.refresh(false);
        });
    }

    function browseFiles(targetId) {
        const id = _resolveTargetId(targetId);
        if (!id) { root.lastError = "No connected device selected"; return; }
        _enqueueAction(["-d", id, "--mount"], "", function(mounted, _out, err) {
            if (!mounted) {
                const e = String(err || "").toLowerCase();
                if (e.indexOf("/sftp") !== -1 || e.indexOf("no such object path") !== -1) {
                    root.lastError = "SFTP not available on " + root.deviceName + " (enable Filesystem expose on phone; unsupported on iOS)";
                }
                return;
            }
            _enqueueAction(["-d", id, "--get-mount-point"], "", function(ok, out) {
                const lines = String(out || "").split(/\r?\n/);
                let mountPath = "";
                for (let i = 0; i < lines.length; ++i) {
                    const s = lines[i].trim();
                    if (!s) continue;
                    const idx = s.indexOf("/");
                    if (idx !== -1) {
                        mountPath = s.slice(idx).trim();
                        break;
                    }
                }
                if (ok && mountPath.startsWith("/")) {
                    root.lastActionText = "Mounted " + root.deviceName;
                    root.mountPathReady(mountPath, id);
                } else {
                    root.lastError = "Could not resolve mount point for " + root.deviceName;
                }
            });
        });
    }

    function loadNotifications(targetId) {
        const id = _resolveTargetId(targetId);
        if (!id) return;
        _enqueueAction(["-d", id, "--list-notifications"], "", function(ok, out) {
            if (!ok) { root.notifications = []; return; }
            const lines = String(out || "").split(/\r?\n/).map(s => s.trim()).filter(Boolean);
            root.notifications = lines;
            root.lastActionText = lines.length > 0 ? ("Loaded " + lines.length + " notification(s)") : "No active notifications on phone";
        });
    }

    function loadRemoteCommands(targetId) {
        const id = _resolveTargetId(targetId);
        if (!id) return;
        _enqueueAction(["-d", id, "--list-commands"], "", function(ok, out) {
            if (!ok) { root.remoteCommands = []; return; }
            const lines = String(out || "").split(/\r?\n/);
            const cmds = [];
            for (let i = 0; i < lines.length; ++i) {
                const s = lines[i].trim().replace(/^-\s+/, "");
                if (!s) continue;
                const col = s.indexOf(":");
                if (col > 0) {
                    const cid = s.slice(0, col).trim();
                    const lbl = s.slice(col + 1).trim() || cid;
                    cmds.push({ id: cid, label: lbl });
                } else {
                    cmds.push({ id: s, label: s });
                }
            }
            root.remoteCommands = cmds;
            root.lastActionText = cmds.length > 0 ? ("Loaded " + cmds.length + " remote command(s)") : "No remote commands configured";
        });
    }

    function executeRemoteCommand(cmdId, targetId) {
        const id = _resolveTargetId(targetId);
        if (!id || !cmdId) return;
        _enqueueAction(["-d", id, "--execute-command", cmdId], "Executed remote command");
    }

    function loadEncryptionInfo(targetId) {
        const id = _resolveTargetId(targetId);
        if (!id) return;
        _enqueueAction(["-d", id, "--encryption-info"], "", function(ok, out) {
            if (ok) {
                root.encryptionInfo = String(out || "").trim();
                root.lastActionText = "Updated device certificate details";
            }
        });
    }

    function startDaemon() {
        root.lastError = "";
        Quickshell.execDetached(["kdeconnectd"]);
        daemonStartRefreshTimer.restart();
    }

    function clearStatus() {
        root.lastError = "";
        root.lastActionText = "";
    }

    function setPreferredDeviceId(devId) {
        root.preferredDeviceId = String(devId || "");
    }

    function cyclePreferredDevice() {
        const list = root.devices || [];
        if (list.length <= 1) return;
        const curId = root.deviceId;
        let idx = -1;
        for (let i = 0; i < list.length; ++i) {
            if (list[i].id === curId) { idx = i; break; }
        }
        const next = list[(idx + 1) % list.length];
        if (next) root.preferredDeviceId = next.id;
    }

    function setPollIntervalSec(val) {
        root.pollIntervalSec = Math.max(5, Math.min(60, Math.round(Number(val) || 15)));
    }

    function applyPreset(presetKey) {
        const key = String(presetKey || "quick_drop");
        root.preset = key;
        if (key === "manual") {
            root.dropEnabled = false;
            root.pollIntervalSec = 30;
        } else if (key === "low_power") {
            root.dropEnabled = true;
            root.dropSoundEnabled = true;
            root.pollIntervalSec = 30;
        } else {
            root.preset = "quick_drop";
            root.dropEnabled = true;
            root.dropSoundEnabled = true;
            root.pollIntervalSec = 15;
        }
    }

    Timer {
        id: scanFollowupTimer
        interval: 600
        repeat: false
        onTriggered: {
            root.scanning = false;
            root._refreshListAndBackends();
        }
    }

    Timer {
        id: daemonStartRefreshTimer
        interval: 1200
        repeat: false
        onTriggered: root.refresh(false)
    }

    Timer {
        id: socketPollTimer
        interval: 400
        running: root._watchActive
        repeat: true
        onTriggered: root._pollSockets()
    }

    Timer {
        id: dropHideTimer
        interval: 2600
        repeat: false
        onTriggered: {
            root._externalJobActive = false;
            root.transferActive = false;
            root.transferProgress = 0.0;
            root.transferSpeedText = "";
            root.dropStatusChanged(false, "", "ok");
        }
    }

    Timer {
        id: pollTimer
        interval: Math.max(5, Math.min(60, root.pollIntervalSec)) * 1000
        running: root.cliAvailable
        repeat: true
        onTriggered: {
            if (!root._listBusy && !root.scanning) root.refresh(false);
        }
    }

    Timer {
        interval: 2200
        running: true
        repeat: false
        onTriggered: root.refresh(false)
    }

    // Listen to KDE Connect's D-Bus shareReceived(url) signal directly (kdeconnectd does not emit org.freedesktop.Notifications for incoming files)
    Process {
        id: shareMonitorProc
        property bool expectShareUrl: false
        property string pendingDeviceId: ""
        command: ["stdbuf", "-oL", "dbus-monitor", "--session", "type='signal',interface='org.kde.kdeconnect.device.share',member='shareReceived'"]
        running: true
        stdout: SplitParser {
            onRead: function(line) {
                const s = String(line || "");
                if (s.indexOf("interface=org.kde.kdeconnect.device.share") !== -1 && s.indexOf("member=shareReceived") !== -1) {
                    shareMonitorProc.expectShareUrl = true;
                    const mDev = s.match(/path=\/modules\/kdeconnect\/devices\/([^/\s;]+)\/share/);
                    shareMonitorProc.pendingDeviceId = mDev ? mDev[1] : "";
                    return;
                }
                if (s.startsWith("signal ") || s.startsWith("method ")) {
                    shareMonitorProc.expectShareUrl = false;
                    return;
                }
                if (!shareMonitorProc.expectShareUrl) return;
                const mStr = s.match(/^\s*string\s+"(.*)"\s*$/);
                if (!mStr) return;
                shareMonitorProc.expectShareUrl = false;
                let raw = mStr[1].replace(/\\"/g, "\"").replace(/\\\\/g, "\\").trim();
                if (!raw) return;
                if (raw.toLowerCase().startsWith("file://")) {
                    raw = raw.slice(7);
                    try { raw = decodeURIComponent(raw); } catch (e) {}
                }
                root.incomingFileReceived(raw, shareMonitorProc.pendingDeviceId);
            }
        }
        onExited: function() {
            shareMonitorRestartTimer.restart();
        }
    }

    Timer {
        id: shareMonitorRestartTimer
        interval: 5000
        repeat: false
        onTriggered: {
            if (!shareMonitorProc.running) shareMonitorProc.running = true;
        }
    }
}
