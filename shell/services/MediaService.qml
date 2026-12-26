pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Services.Mpris

Singleton {
    id: root

    property bool previewMediaActive: false
    property bool previewPlaying: true
    property bool previewMixing: false
    property string previewNextTrackTitle: ""
    property string previewNextTrackArtist: ""

    readonly property var mprisPlayer: {
        const list = Mpris.players ? Mpris.players.values : [];
        if (!list || list.length === 0) return null;
        for (let i = 0; i < list.length; ++i) {
            if (list[i] && list[i].isPlaying) return list[i];
        }
        return list[0] || null;
    }

    readonly property var moduleProvider: {
        void ModuleApi.mediaRevision;
        return ModuleApi.activeMediaProvider;
    }

    readonly property bool useModuleProvider: moduleProvider !== null
        && Boolean(moduleProvider.hasActiveSession)
        && !(mprisPlayer && mprisPlayer.isPlaying && !moduleProvider.isPlaying)

    readonly property string activeSourceName: useModuleProvider
        ? String(moduleProvider.sourceName || "Module")
        : "MPRIS"
    readonly property string activeAppId: useModuleProvider
        ? String(moduleProvider.appId || "")
        : ""

    readonly property bool active: previewMediaActive || useModuleProvider || (mprisPlayer !== null && ((mprisPlayer.trackTitle || "") !== "" || mprisPlayer.isPlaying))
    readonly property bool isPlaying: useModuleProvider
        ? Boolean(moduleProvider.isPlaying)
        : (mprisPlayer ? mprisPlayer.isPlaying : (previewMediaActive ? previewPlaying : false))
    readonly property string trackTitle: useModuleProvider
        ? String(moduleProvider.trackTitle || "")
        : ((mprisPlayer && mprisPlayer.trackTitle) ? mprisPlayer.trackTitle : (previewMediaActive ? "Lofi Beats" : ""))
    readonly property string trackArtist: useModuleProvider
        ? String(moduleProvider.trackArtist || "")
        : ((mprisPlayer && mprisPlayer.trackArtist) ? mprisPlayer.trackArtist : (previewMediaActive ? "Chillhop Music" : ""))
    readonly property string trackAlbum: useModuleProvider
        ? String(moduleProvider.trackAlbum || "Module")
        : ((mprisPlayer && mprisPlayer.trackAlbum) ? mprisPlayer.trackAlbum : (previewMediaActive ? "Cozy Vinyl" : ""))
    property string _cachedArtKey: ""
    property url _cachedArtUrl: ""
    readonly property string _rawTrackKey: active ? (activeSourceName + "|" + trackTitle + "|" + trackArtist) : ""
    readonly property url _rawTrackArtUrl: useModuleProvider
        ? (moduleProvider.trackArtUrl || "")
        : ((mprisPlayer && mprisPlayer.trackArtUrl) ? mprisPlayer.trackArtUrl : "")
    readonly property url trackArtUrl: {
        if (!active) return "";
        if (String(_rawTrackArtUrl || "") !== "") return _rawTrackArtUrl;
        return (_rawTrackKey !== "" && _rawTrackKey === _cachedArtKey) ? _cachedArtUrl : "";
    }

    function _syncCachedArt() {
        if (!active || _rawTrackKey === "") {
            _cachedArtKey = "";
            _cachedArtUrl = "";
            return;
        }
        if (String(_rawTrackArtUrl || "") !== "") {
            _cachedArtKey = _rawTrackKey;
            _cachedArtUrl = _rawTrackArtUrl;
        } else if (_rawTrackKey !== _cachedArtKey) {
            _cachedArtKey = _rawTrackKey;
            _cachedArtUrl = "";
        }
    }

    on_RawTrackKeyChanged: _syncCachedArt()
    on_RawTrackArtUrlChanged: _syncCachedArt()
    onActiveChanged: _syncCachedArt()
    readonly property bool isMixing: useModuleProvider
        ? Boolean(moduleProvider.isMixing)
        : (previewMediaActive && previewMixing)
    readonly property string nextTrackTitle: useModuleProvider
        ? String(moduleProvider.nextTrackTitle || "")
        : ((previewMediaActive && previewMixing) ? previewNextTrackTitle : "")
    readonly property string nextTrackArtist: useModuleProvider
        ? String(moduleProvider.nextTrackArtist || "")
        : ((previewMediaActive && previewMixing) ? previewNextTrackArtist : "")

    readonly property real progress: {
        if (useModuleProvider) return Number(moduleProvider.progress || 0);
        if (mprisPlayer && mprisPlayer.length > 0) {
            return Math.max(0, Math.min(1, mprisPlayer.position / mprisPlayer.length));
        }
        return 0.54;
    }

    function formatTime(secs) {
        if (!secs || isNaN(secs) || secs < 0) return "0:00";
        const total = Math.floor(secs);
        const h = Math.floor(total / 3600);
        const m = Math.floor((total % 3600) / 60);
        const r = total % 60;
        const ss = r < 10 ? ("0" + r) : String(r);
        if (h > 0) {
            const mm = m < 10 ? ("0" + m) : String(m);
            return h + ":" + mm + ":" + ss;
        }
        return m + ":" + ss;
    }

    readonly property string positionText: useModuleProvider
        ? formatTime(moduleProvider.position)
        : (mprisPlayer ? formatTime(mprisPlayer.position) : "1:42")
    readonly property string lengthText: useModuleProvider
        ? formatTime(moduleProvider.effectiveDuration)
        : (mprisPlayer ? formatTime(mprisPlayer.length) : "3:18")

    Timer {
        interval: 1000
        running: !root.useModuleProvider && root.mprisPlayer !== null && root.mprisPlayer.isPlaying
        repeat: true
        onTriggered: {
            if (root.mprisPlayer && root.mprisPlayer.positionSupported) {
                root.mprisPlayer.positionChanged();
            }
        }
    }

    function togglePlay() {
        if (useModuleProvider && typeof moduleProvider.togglePlay === "function") {
            moduleProvider.togglePlay();
        } else if (mprisPlayer) {
            mprisPlayer.togglePlaying();
        } else {
            previewPlaying = !previewPlaying;
        }
    }

    function next() {
        if (useModuleProvider && typeof moduleProvider.next === "function") {
            moduleProvider.next();
        } else if (mprisPlayer && mprisPlayer.canGoNext) {
            mprisPlayer.next();
        }
    }

    function previous() {
        if (useModuleProvider && typeof moduleProvider.previous === "function") {
            moduleProvider.previous();
        } else if (mprisPlayer && mprisPlayer.canGoPrevious) {
            mprisPlayer.previous();
        }
    }

    function togglePreviewMedia() {
        previewMediaActive = !previewMediaActive;
    }

    function pauseAll() {
        if (moduleProvider && Boolean(moduleProvider.isPlaying) && typeof moduleProvider.pause === "function") {
            moduleProvider.pause();
        }
        const list = Mpris.players ? Mpris.players.values : [];
        for (let i = 0; i < list.length; ++i) {
            const p = list[i];
            if (p && p.isPlaying && p.canPause) {
                p.pause();
            }
        }
    }
}
