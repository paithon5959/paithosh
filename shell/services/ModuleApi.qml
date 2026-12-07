pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland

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
        const keys = Object.keys(_statuses);
        for (let i = 0; i < keys.length; ++i) {
            const st = _statuses[keys[i]];
            if (st && st.expiresAt > 0) {
                const rem = st.expiresAt - now;
                if (soonest < 0 || rem < soonest) soonest = rem;
            }
        }
        if (soonest >= 0) {
            statusExpiryTimer.interval = Math.max(40, soonest);
            statusExpiryTimer.restart();
        }
    }

    function _pruneExpiredStatuses() {
        const now = Date.now();
        const next = {};
        let changed = false;
        const keys = Object.keys(_statuses);
        for (let i = 0; i < keys.length; ++i) {
            const k = keys[i];
            const st = _statuses[k];
            if (!st) continue;
            if (st.expiresAt > 0 && st.expiresAt <= now) {
                changed = true;
            } else {
                next[k] = st;
            }
        }
        if (changed) {
            _statuses = next;
            statusRevision += 1;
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
        statusExpiryTimer.stop();
        _statuses = ({});
        statusRevision += 1;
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
        if (shellStateRef.detachedApp === id) shellStateRef.closeDetachedApp();
    }

    function openSoftware(focusModuleId) {
        if (!shellStateRef || LockService.locked) return;
        shellStateRef.softwareFocusModule = String(focusModuleId || "").trim();
        shellStateRef.showIslandApp("software", null);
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

    function copyToClipboard(text) {
        FileService.copyToClipboard(String(text || ""));
    }

    function playSound(kind) {
        const k = String(kind || "notify").toLowerCase();
        if (k === "done" || k === "success") {
            SoundService.playTransferDone();
        } else if (k === "bell" || k === "alarm" || k === "reminder") {
            SoundService.playTaskBell();
        } else {
            SoundService.playNotify();
        }
    }

    function hasWindowTitle(substr) {
        const needle = String(substr || "").toLowerCase();
        if (needle === "" || !CompositorService.isHyprland || !Hyprland.toplevels || !Hyprland.toplevels.values) return false;
        const tls = Hyprland.toplevels.values;
        for (let i = 0; i < tls.length; ++i) {
            const tl = tls[i];
            if (tl && String(tl.title || "").toLowerCase().indexOf(needle) >= 0) return true;
        }
        return false;
    }

    readonly property string shellDir: Quickshell.shellDir

    function listDesktopApps() {
        return AppService.allApps("All", false);
    }

    function cleanupModule(moduleId) {
        const id = String(moduleId || "").trim();
        if (id === "") return;
        clearStatus(id);
        clearSplitPill(id);
        unregisterMediaProvider(id);
        offAll(id);
    }
}
