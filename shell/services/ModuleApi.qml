pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property var shellStateRef: null

    // ------------------------------------------------------------------
    // Channel 1: Dynamic Island Inline Status Pill
    // ------------------------------------------------------------------
    property var _statuses: ({})
    property int statusRevision: 0

    readonly property var activeStatus: {
        void statusRevision;
        const keys = Object.keys(_statuses);
        let best = null;
        for (let i = 0; i < keys.length; ++i) {
            const st = _statuses[keys[i]];
            if (!st || !st.text) continue;
            if (!best || (st.updatedAt || 0) >= (best.updatedAt || 0)) {
                best = st;
            }
        }
        return best;
    }
    readonly property bool hasStatus: activeStatus !== null

    Timer {
        id: statusExpiryTimer
        repeat: false
        onTriggered: root._pruneExpiredStatuses()
    }

    function _rescheduleExpiry() {
        statusExpiryTimer.stop();
        const now = Date.now();
        let soonest = -1;
        const maps = [_statuses, _progresses];
        for (let m = 0; m < maps.length; ++m) {
            const map = maps[m];
            const keys = Object.keys(map);
            for (let i = 0; i < keys.length; ++i) {
                const st = map[keys[i]];
                if (st && st.expiresAt > 0) {
                    const rem = st.expiresAt - now;
                    if (soonest < 0 || rem < soonest) soonest = rem;
                }
            }
        }
        if (soonest >= 0) {
            statusExpiryTimer.interval = Math.max(40, soonest);
            statusExpiryTimer.restart();
        }
    }

    function _pruneExpiredStatuses() {
        const now = Date.now();
        const nextSt = {};
        let stChanged = false;
        const stKeys = Object.keys(_statuses);
        for (let i = 0; i < stKeys.length; ++i) {
            const k = stKeys[i];
            const st = _statuses[k];
            if (!st) continue;
            if (st.expiresAt > 0 && st.expiresAt <= now) {
                stChanged = true;
            } else {
                nextSt[k] = st;
            }
        }
        if (stChanged) {
            _statuses = nextSt;
            statusRevision += 1;
        }

        const nextProg = {};
        let progChanged = false;
        const progKeys = Object.keys(_progresses);
        for (let i = 0; i < progKeys.length; ++i) {
            const k = progKeys[i];
            const pr = _progresses[k];
            if (!pr) continue;
            if (pr.expiresAt > 0 && pr.expiresAt <= now) {
                progChanged = true;
            } else {
                nextProg[k] = pr;
            }
        }
        if (progChanged) {
            _progresses = nextProg;
            progressRevision += 1;
        }
        _rescheduleExpiry();
    }

    function setStatus(moduleId, opts) {
        const id = String(moduleId || "").trim();
        if (id === "") return;
        const cfg = (opts && typeof opts === "object") ? opts : {};
        const text = String(cfg.text || "").trim();
        if (text === "") {
            clearStatus(id);
            return;
        }
        const autoHideMs = typeof cfg.autoHideMs === "number" && cfg.autoHideMs > 0 ? Math.round(cfg.autoHideMs) : 0;
        const next = Object.assign({}, _statuses);
        next[id] = {
            moduleId: id,
            icon: String(cfg.icon || "layers"),
            text: text,
            tone: String(cfg.tone || "info"),
            progress: typeof cfg.progress === "number" ? Math.max(-1, Math.min(1, cfg.progress)) : -1,
            onClick: typeof cfg.onClick === "function" ? cfg.onClick : null,
            expiresAt: autoHideMs > 0 ? (Date.now() + autoHideMs) : 0,
            updatedAt: Date.now()
        };
        _statuses = next;
        statusRevision += 1;
        _rescheduleExpiry();
    }

    function clearStatus(moduleId) {
        const id = String(moduleId || "").trim();
        if (id === "" || !_statuses[id]) return;
        const next = Object.assign({}, _statuses);
        delete next[id];
        _statuses = next;
        statusRevision += 1;
        _rescheduleExpiry();
    }

    function clearAllStatuses() {
        if (Object.keys(_statuses).length === 0) return;
        _statuses = ({});
        statusRevision += 1;
        _rescheduleExpiry();
    }

    function triggerActiveStatusClick() {
        const st = activeStatus;
        if (st && typeof st.onClick === "function") {
            try {
                st.onClick();
            } catch (e) {
                console.warn("[ModuleApi] status onClick error:", e);
            }
        }
    }

    // ------------------------------------------------------------------
    // Channel 1b: Dynamic Island Horizontal Split Pill
    // ------------------------------------------------------------------
    property var _splitPills: ({})
    property int splitPillRevision: 0

    readonly property var activeSplitPill: {
        void splitPillRevision;
        const keys = Object.keys(_splitPills);
        let best = null;
        for (let i = 0; i < keys.length; ++i) {
            const st = _splitPills[keys[i]];
            if (!st || !st.text) continue;
            if (!best || (st.updatedAt || 0) >= (best.updatedAt || 0)) {
                best = st;
            }
        }
        return best;
    }
    readonly property bool hasSplitPill: activeSplitPill !== null

    function setSplitPill(moduleId, opts) {
        const id = String(moduleId || "").trim();
        if (id === "") return;
        const cfg = (opts && typeof opts === "object") ? opts : {};
        const text = String(cfg.text || "").trim();
        if (text === "") {
            clearSplitPill(id);
            return;
        }
        const next = Object.assign({}, _splitPills);
        next[id] = {
            moduleId: id,
            icon: String(cfg.icon || "layers"),
            text: text,
            tone: String(cfg.tone || "accent"),
            actionIcon: String(cfg.actionIcon || ""),
            onClick: typeof cfg.onClick === "function" ? cfg.onClick : null,
            onActionClick: typeof cfg.onActionClick === "function" ? cfg.onActionClick : null,
            updatedAt: Date.now()
        };
        _splitPills = next;
        splitPillRevision += 1;
    }

    function clearSplitPill(moduleId) {
        const id = String(moduleId || "").trim();
        if (id === "" || !_splitPills[id]) return;
        const next = Object.assign({}, _splitPills);
        delete next[id];
        _splitPills = next;
        splitPillRevision += 1;
    }

    function triggerActiveSplitPillClick() {
        const st = activeSplitPill;
        if (st && typeof st.onClick === "function") {
            try {
                st.onClick();
            } catch (e) {
                console.warn("[ModuleApi] splitPill onClick error:", e);
            }
        }
    }

    function triggerActiveSplitPillAction() {
        const st = activeSplitPill;
        if (st && typeof st.onActionClick === "function") {
            try {
                st.onActionClick();
            } catch (e) {
                console.warn("[ModuleApi] splitPill onActionClick error:", e);
            }
        }
    }

    // ------------------------------------------------------------------
    // Channel 1c: Dynamic Island Perimeter Progress (ProgressIsland)
    // ------------------------------------------------------------------
    property var _progresses: ({})
    property int progressRevision: 0

    readonly property var activeProgress: {
        void progressRevision;
        const keys = Object.keys(_progresses);
        let best = null;
        for (let i = 0; i < keys.length; ++i) {
            const pr = _progresses[keys[i]];
            if (!pr) continue;
            if (!best) {
                best = pr;
            } else if ((pr.priority || 0) > (best.priority || 0)) {
                best = pr;
            } else if ((pr.priority || 0) === (best.priority || 0) && (pr.updatedAt || 0) >= (best.updatedAt || 0)) {
                best = pr;
            }
        }
        return best;
    }
    readonly property bool hasProgress: activeProgress !== null

    function setProgress(sourceId, opts) {
        const id = String(sourceId || "").trim();
        if (id === "") return;
        const cfg = (opts && typeof opts === "object") ? opts : {};
        const indet = Boolean(cfg.indeterminate);
        let norm = 0;
        if (!indet) {
            const raw = Number(cfg.progress !== undefined ? cfg.progress : 0);
            if (!isFinite(raw) || raw < 0) {
                clearProgress(id);
                return;
            }
            norm = raw > 1.0 ? Math.max(0, Math.min(1, raw / 100.0)) : Math.max(0, Math.min(1, raw));
        }
        const autoHideMs = typeof cfg.autoHideMs === "number" && cfg.autoHideMs > 0 ? Math.round(cfg.autoHideMs) : 0;
        const next = Object.assign({}, _progresses);
        next[id] = {
            sourceId: id,
            text: String(cfg.text || "").trim(),
            icon: String(cfg.icon || "activity"),
            progress: norm,
            indeterminate: indet,
            tone: String(cfg.tone || "accent"),
            priority: typeof cfg.priority === "number" ? cfg.priority : 0,
            onClick: typeof cfg.onClick === "function" ? cfg.onClick : null,
            expiresAt: autoHideMs > 0 ? (Date.now() + autoHideMs) : 0,
            updatedAt: Date.now()
        };
        _progresses = next;
        progressRevision += 1;
        _rescheduleExpiry();
    }

    function clearProgress(sourceId) {
        const id = String(sourceId || "").trim();
        if (id === "" || !_progresses[id]) return;
        const next = Object.assign({}, _progresses);
        delete next[id];
        _progresses = next;
        progressRevision += 1;
        _rescheduleExpiry();
    }

    function clearAllProgress() {
        if (Object.keys(_progresses).length === 0) return;
        _progresses = ({});
        progressRevision += 1;
        _rescheduleExpiry();
    }

    function triggerActiveProgressClick() {
        const pr = activeProgress;
        if (pr && typeof pr.onClick === "function") {
            try {
                pr.onClick();
            } catch (e) {
                console.warn("[ModuleApi] progress onClick error:", e);
            }
        }
    }

    // ------------------------------------------------------------------
    // Channel 2: Generic Media Provider Hook
    // ------------------------------------------------------------------
    property var _mediaProviders: ({})
    property int mediaRevision: 0

    readonly property var activeMediaProvider: {
        void mediaRevision;
        const keys = Object.keys(_mediaProviders);
        let fallback = null;
        for (let i = 0; i < keys.length; ++i) {
            const p = _mediaProviders[keys[i]];
            if (!p) continue;
            if (Boolean(p.isPlaying)) return p;
            if (!fallback && Boolean(p.hasActiveSession)) fallback = p;
        }
        return fallback;
    }

    function registerMediaProvider(moduleId, provider) {
        const id = String(moduleId || "").trim();
        if (id === "" || !provider) return;
        const next = Object.assign({}, _mediaProviders);
        next[id] = provider;
        _mediaProviders = next;
        mediaRevision += 1;
    }

    function unregisterMediaProvider(moduleId) {
        const id = String(moduleId || "").trim();
        if (id === "" || !_mediaProviders[id]) return;
        const next = Object.assign({}, _mediaProviders);
        delete next[id];
        _mediaProviders = next;
        mediaRevision += 1;
    }

    function notifyMediaChanged() {
        mediaRevision += 1;
    }

    // ------------------------------------------------------------------
    // Channel 3: Mini Event Bus (Pub/Sub)
    // ------------------------------------------------------------------
    property var _listeners: ({})

    function on(eventName, listenerId, callback) {
        const ev = String(eventName || "").trim();
        const lid = String(listenerId || "").trim();
        if (ev === "" || lid === "" || typeof callback !== "function") return;
        const cur = Array.isArray(_listeners[ev]) ? _listeners[ev].slice() : [];
        const filtered = cur.filter(function(item) { return item.id !== lid; });
        filtered.push({ id: lid, cb: callback });
        _listeners[ev] = filtered;
    }

    function off(eventName, listenerId) {
        const ev = String(eventName || "").trim();
        const lid = String(listenerId || "").trim();
        if (!Array.isArray(_listeners[ev])) return;
        _listeners[ev] = _listeners[ev].filter(function(item) { return item.id !== lid; });
        if (_listeners[ev].length === 0) delete _listeners[ev];
    }

    function offAll(listenerId) {
        const lid = String(listenerId || "").trim();
        if (lid === "") return;
        const keys = Object.keys(_listeners);
        for (let i = 0; i < keys.length; ++i) {
            off(keys[i], lid);
        }
    }

    function emit(eventName, payload) {
        const ev = String(eventName || "").trim();
        const list = _listeners[ev];
        if (!Array.isArray(list) || list.length === 0) return;
        const snapshot = list.slice();
        for (let i = 0; i < snapshot.length; ++i) {
            try {
                snapshot[i].cb(payload);
            } catch (e) {
                console.warn("[ModuleApi] event listener error:", ev, snapshot[i].id, e);
            }
        }
    }

    // ------------------------------------------------------------------
    // Channel 4: Safe Shell Helpers
    // ------------------------------------------------------------------
    function openModule(moduleId, params) {
        const id = String(moduleId || "").trim();
        if (id === "" || !shellStateRef || LockService.locked) return;
        if (ModuleService.isInstalled(id)) {
            if (params !== undefined && params !== null) {
                emit("module:" + id + ":open", params);
                shellStateRef.showIslandApp(id, null);
            } else {
                shellStateRef.openIslandApp(id, null);
            }
        } else {
            openSoftware(id);
        }
    }

    function closeModule(moduleId) {
        const id = String(moduleId || "").trim();
        if (id === "" || !shellStateRef) return;
        if (shellStateRef.islandApp === id) shellStateRef.collapseIslandApp();
        if (shellStateRef.isDetached(id)) shellStateRef.closeDetachedApp(id);
    }

    function openSoftware(focusModuleId) {
        if (!shellStateRef || LockService.locked) return;
        shellStateRef.softwareFocusModule = String(focusModuleId || "").trim();
        shellStateRef.showIslandApp("software", null);
    }

    function refreshModules(callback) {
        ModuleService.refresh(callback);
    }

    function reloadModule(moduleId, openAfter, callback) {
        const id = String(moduleId || "").trim();
        if (id === "") {
            if (typeof callback === "function") callback(false);
            return;
        }
        ModuleService.reloadModule(id, function(ok) {
            if (ok && openAfter) openModule(id);
            if (typeof callback === "function") callback(Boolean(ok));
        });
    }

    function notify(appName, title, body) {
        NotificationService.pushPreviewNotification(
            String(appName || "Paithosh"),
            String(title || ""),
            String(body || "")
        );
    }

    function notifyStatus(message) {
        if (shellStateRef && String(message || "") !== "") {
            shellStateRef.notifyStatus(String(message));
        }
    }

    function copyToClipboard(text, feedbackMsg) {
        FileService.copyToClipboard(String(text || ""));
        if (feedbackMsg !== undefined && String(feedbackMsg || "").trim() !== "") {
            notifyStatus(String(feedbackMsg));
        }
    }

    function playSound(kind, volScale) {
        const raw = String(kind || "notify");
        const cleanPath = raw.replace(/^file:\/\//, "");
        if (cleanPath.startsWith("/") && /\.(wav|ogg|flac|mp3)$/i.test(cleanPath)) {
            SoundService.playFile(raw, volScale, false);
            return;
        }
        const k = raw.toLowerCase();
        if (k === "click" || k === "button-click") {
            SoundService.playButtonClick();
        } else if (k === "slider-tick" || k === "slider-up") {
            SoundService.playSliderTick(true);
        } else if (k === "slider-down") {
            SoundService.playSliderTick(false);
        } else if (k === "toggle-on") {
            SoundService.playToggle(true);
        } else if (k === "toggle-off") {
            SoundService.playToggle(false);
        } else if (k === "key") {
            SoundService.playKey();
        } else if (k === "done") {
            SoundService.playTransferDone();
        } else if (k === "success" || k === "action-success") {
            SoundService.playActionSuccess();
        } else if (k === "bell" || k === "alarm" || k === "reminder") {
            SoundService.playTaskBell();
        } else if (k === "error" || k === "action-error") {
            SoundService.playActionError();
        } else if (k === "vpn-on") {
            SoundService.playVpnOn();
        } else if (k === "vpn-off") {
            SoundService.playVpnOff();
        } else if (k === "network-connect") {
            SoundService.playNetworkConnect();
        } else if (k === "network-disconnect") {
            SoundService.playNetworkDisconnect();
        } else if (k === "device-pair") {
            SoundService.playDevicePair();
        } else if (k === "trash-empty") {
            SoundService.playTrashEmpty();
        } else if (k === "bubble-pop" || k === "bubble") {
            SoundService.playBubblePop();
        } else if (k === "pop") {
            SoundService.playIconPop();
        } else {
            SoundService.playNotify();
        }
    }

    // ------------------------------------------------------------------
    // Channel 4a: Non-Destructive Confirm Dialog
    // ------------------------------------------------------------------
    property var confirmState: null
    readonly property bool confirmOpen: confirmState !== null

    function confirm(opts) {
        const cfg = (opts && typeof opts === "object") ? opts : {};
        confirmState = {
            title: String(cfg.title || "Confirm Action"),
            body: String(cfg.body || ""),
            confirmText: String(cfg.confirmText || "Confirm"),
            cancelText: String(cfg.cancelText || "Cancel"),
            danger: Boolean(cfg.danger),
            _onConfirm: typeof cfg.onConfirm === "function" ? cfg.onConfirm : null,
            _onCancel: typeof cfg.onCancel === "function" ? cfg.onCancel : null
        };
    }

    function acceptConfirm() {
        const st = confirmState;
        if (!st) return;
        confirmState = null;
        if (st._onConfirm) {
            try {
                st._onConfirm();
            } catch (e) {
                console.warn("[ModuleApi] confirm onConfirm error:", e);
            }
        }
    }

    function cancelConfirm() {
        const st = confirmState;
        if (!st) return;
        confirmState = null;
        if (st._onCancel) {
            try {
                st._onCancel();
            } catch (e) {
                console.warn("[ModuleApi] confirm onCancel error:", e);
            }
        }
    }

    // ------------------------------------------------------------------
    // Channel 4b: Atomic Module Config Storage (~/.config/paithosh/appconfig/<id>/<id>.json)
    // ------------------------------------------------------------------
    readonly property var _validIdRe: /^[a-z0-9][a-z0-9_-]{0,47}$/
    readonly property var _backendAllowlist: [
        "drives", "storage", "search", "software", "wallpaper-color", "paish", "module-config"
    ]

    function _runProcess(cmd, stdinPayload, cb) {
        const useStdin = (stdinPayload !== undefined && stdinPayload !== null);
        const proc = Qt.createQmlObject(
            'import QtQuick; import Quickshell.Io; Process { id: p; ' +
            (useStdin ? 'stdinEnabled: true; ' : '') +
            'property bool _exited: false; property int _code: -1; ' +
            'property bool _outDone: false; property bool _errDone: false; ' +
            'property string _outText: ""; property string _errText: ""; ' +
            'stdout: StdioCollector { onStreamFinished: { p._outText = text; p._outDone = true; } } ' +
            'stderr: StdioCollector { onStreamFinished: { p._errText = text; p._errDone = true; } } ' +
            '}',
            root,
            "ModuleApiProc"
        );
        if (!proc) {
            if (typeof cb === "function") cb({ ok: false, exitCode: -1, stdout: "", stderr: "Failed to spawn Process" });
            return;
        }
        proc.command = cmd;
        let finished = false;
        const flushTimer = Qt.createQmlObject('import QtQuick; Timer { interval: 150; repeat: false }', proc, "ModuleApiFlush");

        function tryFinish(force) {
            if (finished || !proc._exited) return;
            if (!force && (!proc._outDone || !proc._errDone)) return;
            finished = true;
            if (flushTimer) flushTimer.stop();
            const outText = proc._outText || (proc.stdout ? String(proc.stdout.text || "") : "");
            const errText = proc._errText || (proc.stderr ? String(proc.stderr.text || "") : "");
            try {
                if (typeof cb === "function") {
                    cb({ ok: proc._code === 0, exitCode: proc._code, stdout: outText, stderr: errText });
                }
            } catch (e) {
                console.warn("[ModuleApi] process callback error:", e);
            }
            proc.destroy();
        }

        proc.stdout.streamFinished.connect(function() { tryFinish(false); });
        proc.stderr.streamFinished.connect(function() { tryFinish(false); });
        if (flushTimer) {
            flushTimer.triggered.connect(function() { tryFinish(true); });
        }
        proc.exited.connect(function(exitCode) {
            proc._exited = true;
            proc._code = exitCode;
            if (proc._outDone && proc._errDone) {
                tryFinish(false);
            } else if (flushTimer) {
                flushTimer.restart();
            } else {
                tryFinish(true);
            }
        });
        if (useStdin) {
            let stdinSent = false;
            proc.started.connect(function() {
                if (stdinSent) return;
                stdinSent = true;
                proc.write(String(stdinPayload));
                proc.stdinEnabled = false;
            });
        }
        proc.running = true;
    }

    function readConfig(moduleId, defaults, callback) {
        const id = String(moduleId || "").trim();
        const base = (defaults && typeof defaults === "object") ? Object.assign({}, defaults) : {};
        if (!_validIdRe.test(id)) {
            if (typeof callback === "function") callback(base, false);
            return;
        }
        _runProcess(BackendService.internalCmd("module-config", ["get", id]), null, function(res) {
            let merged = Object.assign({}, base);
            let ok = res.ok;
            if (res.ok) {
                try {
                    const parsed = JSON.parse(String(res.stdout || "{}").trim() || "{}");
                    if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
                        merged = Object.assign(merged, parsed);
                    }
                } catch (e) {
                    ok = false;
                }
            }
            if (typeof callback === "function") callback(merged, ok);
        });
    }

    function writeConfig(moduleId, data, callback) {
        const id = String(moduleId || "").trim();
        if (!_validIdRe.test(id) || !data || typeof data !== "object" || Array.isArray(data)) {
            if (typeof callback === "function") callback(false);
            return;
        }
        let jsonStr = "{}";
        try {
            jsonStr = JSON.stringify(data);
        } catch (e) {
            if (typeof callback === "function") callback(false);
            return;
        }
        _runProcess(BackendService.internalCmd("module-config", ["set", id, "-"]), jsonStr, function(res) {
            if (typeof callback === "function") callback(Boolean(res.ok));
        });
    }

    // ------------------------------------------------------------------
    // Channel 4c: Navigation & Safe Backend Bridge
    // ------------------------------------------------------------------
    function openSettings(pageKey, spotlightQuery) {
        if (!shellStateRef || LockService.locked) return;
        const page = String(pageKey || "home").trim() || "home";
        if (spotlightQuery !== undefined && spotlightQuery !== null) {
            shellStateRef.settingsSpotlight = String(spotlightQuery);
        }
        shellStateRef.openSettingsPage(page);
    }

    function openFiles(dirPath, selectPath) {
        if (!shellStateRef || LockService.locked) return;
        shellStateRef.openFilesAt(String(dirPath || ""), String(selectPath || ""));
    }

    function runBackend(subcmd, args, callback) {
        const sub = String(subcmd || "").trim();
        if (_backendAllowlist.indexOf(sub) < 0) {
            if (typeof callback === "function") {
                callback({ ok: false, exitCode: 2, stdout: "", stderr: "Subcommand not allowlisted: " + sub });
            }
            return;
        }
        const argList = Array.isArray(args) ? args.map(function(a) { return String(a); }) : [];
        _runProcess(BackendService.internalCmd(sub, argList), null, callback);
    }

    function hasWindowTitle(substr) {
        return CompositorService.hasWindowTitle(substr);
    }

    function isFullscreenActive() {
        return CompositorService.isFullscreenFor(null);
    }

    function activeWorkspaceWindowCount() {
        return CompositorService.activeWorkspaceWindowCount();
    }

    readonly property string shellDir: Quickshell.shellDir

    function listDesktopApps() {
        return AppService.allApps("All", false);
    }

    function cleanupModule(moduleId) {
        const id = String(moduleId || "").trim();
        if (id === "") return;
        clearStatus(id);
        clearProgress(id);
        clearSplitPill(id);
        unregisterMediaProvider(id);
        offAll(id);
    }
}
