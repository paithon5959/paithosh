import Quickshell
import Quickshell.Io
import QtQuick
import QtQml.Models
import "services"
import "components"

ShellRoot {
    id: root

    Component.onCompleted: {
        SoundService.recoverOrphanedDuck();
        ModuleApi.shellStateRef = stateObj;
    }

    PersistentProperties {
        id: reloadState
        reloadableId: "paithoshReloadState"
        property bool pendingEntrance: false
        property bool pendingBgReveal: false
        property bool pendingOverlayReveal: false
        property bool pendingReloginDialog: false
        property string reloadReason: ""
        property string lastWallpaperPath: ""
        property bool lastWallpapersDisabled: false
        property bool lastLiveWallpaperEnabled: false
        property bool lastReduceMotion: false
        property bool lastWallpaperColorEnabled: false
        property string lastWallpaperColorMode: "Solid"
        property bool lastAdaptiveWindowBorder: false
        property string lastWallpaperPaletteJson: ""
        property string lastWallpaperPalettePath: ""
        property string lastWallpaperPaletteMode: ""

        onReloaded: {
            Theme.wallpapersDisabled = lastWallpapersDisabled;
            bgLayer.liveWallpaperEnabled = lastLiveWallpaperEnabled;
            Theme.reduceMotion = lastReduceMotion;
            Theme.wallpaperColorMode = (lastWallpaperColorMode === "Gradient") ? "Gradient" : "Solid";
            Theme.wallpaperColorEnabled = !lastWallpapersDisabled && lastWallpaperColorEnabled;
            Theme.adaptiveWindowBorder = lastAdaptiveWindowBorder;
            if (Theme.wallpaperColorEnabled && lastWallpaperPaletteJson !== "") {
                try {
                    const cachedPal = JSON.parse(lastWallpaperPaletteJson);
                    if (cachedPal && cachedPal.ok) {
                        stateObj.cacheWallpaperColors(lastWallpaperPalettePath, lastWallpaperPaletteMode, cachedPal);
                        Theme.applyWallpaperPalette(cachedPal, lastWallpaperPalettePath, false);
                    }
                } catch (e) {}
            }
            if (lastReduceMotion) {
                Qt.callLater(() => CompositorService.applyReduceMotion(true));
            }
            stateObj._handledReloadEntrance = true;
            const msg = pendingEntrance
                ? (reloadReason !== "" ? reloadReason : "Config Reloaded")
                : "Config Reloaded";
            const showOverlayReveal = pendingOverlayReveal;
            const showReloginDialog = pendingReloginDialog;
            pendingEntrance = false;
            pendingOverlayReveal = false;
            pendingReloginDialog = false;
            reloadReason = "";
            if (showOverlayReveal) {
                stateObj.reloadInstantOpaque = true;
                stateObj.reloadPhase = "revealing";
                reloadRevealHoldTimer.restart();
            }
            reloadPostShowTimer.pendingMessage = msg;
            reloadPostShowTimer.pendingRelogin = showReloginDialog;
            reloadPostShowTimer.interval = showOverlayReveal ? 820 : 120;
            reloadPostShowTimer.restart();
        }
    }

    Connections {
        target: Quickshell
        function onReloadCompleted() {
            Quickshell.inhibitReloadPopup();
            if (!stateObj._handledReloadEntrance) {
                stateObj._handledReloadEntrance = true;
                reloadPostShowTimer.pendingMessage = "Config Reloaded";
                reloadPostShowTimer.restart();
            }
        }
        function onReloadFailed(errorString) {
            Quickshell.inhibitReloadPopup();
            reloadCollapseTimer.stop();
            reloadCommitTimer.stop();
            reloadExecuteTimer.stop();
            reloadSafetyTimer.stop();
            reloadState.pendingEntrance = false;
            reloadState.pendingBgReveal = false;
            reloadState.pendingOverlayReveal = false;
            reloadState.reloadReason = "";
            stateObj.reloadPhase = "idle";
            stateObj.showReloadResult(false, "Reload Failed");
            console.warn("[paithosh] Shell reload failed:", errorString);
        }
    }

    BackgroundLayer {
        id: bgLayer
        visible: !stateObj.blatantUiSuspended
        liveWallpaperPaused: LockService.locked || stateObj.blatantUiSuspended
        initialWallpaperPath: reloadState.lastWallpaperPath
        initialVeilOpacity: reloadState.pendingBgReveal ? 1.0 : 0.0
        targetVeilOpacity: (stateObj.sessionPhase === "fading" || stateObj.sessionPhase === "executing")
            ? 1.0
            : ((stateObj.reloadPhase === "exiting" || stateObj.reloadPhase === "committing" || stateObj.reloadPhase === "revealing") ? 1.0 : 0.0)
        targetStageScale: (stateObj.sessionPhase === "fading" || stateObj.sessionPhase === "executing")
            ? 0.98
            : ((stateObj.reloadPhase === "exiting" || stateObj.reloadPhase === "committing" || stateObj.reloadPhase === "revealing") ? 1.02 : 1.0)
    }

    Binding {
        target: DiscordRpcService
        property: "themeName"
        value: Theme.wallpaperColorEnabled ? ("Wallpaper (" + Theme.wallpaperColorMode + ")") : Theme.activePreset
    }

    property string profileDir: (Quickshell.env("HOME") || "/tmp") + "/.config/paithosh"
    property string paishDir: profileDir + "/paish"
    property string settingsPath: profileDir + "/settings.json"

    FileView {
        id: settingsFile
        path: root.settingsPath
        preload: true
        onLoaded: {
            let hasSettings = false;
            stateObj._applyingExternalState = true;
            try {
                const raw = text();
                if (raw && raw.trim() !== "") {
                    hasSettings = true;
                    const obj = JSON.parse(raw);
                    if (typeof obj.hideBarFullscreen === "boolean") stateObj.hideBarFullscreen = obj.hideBarFullscreen;
                    if (typeof obj.autoHideOnOverlap === "boolean") stateObj.autoHideOnOverlap = obj.autoHideOnOverlap;
                    if (typeof obj.dodgeCursor === "boolean") stateObj.dodgeCursor = obj.dodgeCursor;
                    if (typeof obj.reserveIslandSpace === "boolean") stateObj.reserveIslandSpace = obj.reserveIslandSpace;
                    if (typeof obj.recordAudio === "boolean") {
                        stateObj.recordAudio = obj.recordAudio;
                        ScreenRecordService.recordAudio = obj.recordAudio;
                    }
                    if (typeof obj.recordMic === "boolean") {
                        stateObj.recordMic = obj.recordMic;
                        ScreenRecordService.recordMic = obj.recordMic;
                    }
                    if (typeof obj.recordDuckAudio === "boolean") {
                        stateObj.recordDuckAudio = obj.recordDuckAudio;
                        ScreenRecordService.duckAudio = obj.recordDuckAudio;
                    }
                    if (typeof obj.recordPreset === "string") {
                        stateObj.recordPreset = obj.recordPreset;
                        ScreenRecordService.preset = obj.recordPreset;
                    }
                    if (typeof obj.recordResolution === "string") {
                        stateObj.recordResolution = obj.recordResolution;
                        ScreenRecordService.resolution = obj.recordResolution;
                    }
                    if (typeof obj.recordFps === "number") {
                        stateObj.recordFps = obj.recordFps;
                        ScreenRecordService.fps = obj.recordFps;
                    }
                    if (typeof obj.recordCodec === "string") {
                        stateObj.recordCodec = obj.recordCodec;
                        ScreenRecordService.codec = obj.recordCodec;
                    }
                    if (typeof obj.inputIndicatorEnabled === "boolean") {
                        stateObj.inputIndicatorEnabled = obj.inputIndicatorEnabled;
                        InputIndicatorService.enabled = obj.inputIndicatorEnabled;
                    }
                    if (typeof obj.capsLockIndicatorEnabled === "boolean") {
                        stateObj.capsLockIndicatorEnabled = obj.capsLockIndicatorEnabled;
                        InputIndicatorService.capsLockEnabled = obj.capsLockIndicatorEnabled;
                    }
                    if (typeof obj.fcitxIndicatorEnabled === "boolean") {
                        stateObj.fcitxIndicatorEnabled = obj.fcitxIndicatorEnabled;
                        InputIndicatorService.fcitxEnabled = obj.fcitxIndicatorEnabled;
                    }
                    if (typeof obj.macroClipboardEnabled === "boolean") {
                        stateObj.macroClipboardEnabled = obj.macroClipboardEnabled;
                        ClipboardService.macroEnabled = obj.macroClipboardEnabled;
                    }
                    if (obj.mouseEmu && typeof obj.mouseEmu === "object") {
                        MouseEmuService.importConfig(obj.mouseEmu);
                    }
                    if (obj.dragWindow && typeof obj.dragWindow === "object") {
                        DragWindowService.importConfig(obj.dragWindow);
                    }
                    if (obj.remoteDesktop && typeof obj.remoteDesktop === "object") {
                        RemoteDesktopService.importConfig(obj.remoteDesktop);
                    }
                    if (typeof obj.primaryScreen === "string") {
                        CompositorService.primaryScreenName = obj.primaryScreen;
                    }
                    if (obj.savedDisplayProfiles && typeof obj.savedDisplayProfiles === "object") {
                        stateObj.savedDisplayProfiles = obj.savedDisplayProfiles;
                    }
                    if (typeof obj.recordSaveDir === "string") {
                        stateObj.recordSaveDir = obj.recordSaveDir;
                        ScreenRecordService.saveDir = obj.recordSaveDir;
                    }
                    if (typeof obj.islandCornerRadius === "string") stateObj.islandCornerRadius = obj.islandCornerRadius;
                    if (typeof obj.barPosition === "string") stateObj.barPosition = obj.barPosition === "bottom" ? "bottom" : "top";
                    if (typeof obj.topEdgeOffset === "boolean") stateObj.topEdgeOffset = obj.topEdgeOffset;
                    if (typeof obj.activeBorderHighlight === "boolean") stateObj.activeBorderHighlight = obj.activeBorderHighlight;
                    if (typeof obj.globalSurfaceTheme === "string") stateObj.globalSurfaceTheme = obj.globalSurfaceTheme;
                    if (typeof obj.activeProfile === "string") stateObj.activeProfile = obj.activeProfile;
                    const wpDisabled = Boolean(obj.wallpapersDisabled);
                    const wpColorOn = !wpDisabled && Boolean(obj.wallpaperColorEnabled);
                    reloadState.lastWallpapersDisabled = wpDisabled;
                    Theme.wallpapersDisabled = wpDisabled;
                    if (typeof obj.themePreset === "string") Theme.applyPreset(obj.themePreset, wpColorOn);
                    if (!wpColorOn) Theme.applySurfaceTheme(stateObj.globalSurfaceTheme);
                    else Theme.surfaceTheme = stateObj.globalSurfaceTheme;
                    Theme.applyPaletteState(obj, wpColorOn);
                    if (typeof obj.masterRatio === "number") Theme.masterRatio = obj.masterRatio;
                    if (typeof obj.preserveSplit === "boolean") Theme.preserveSplit = obj.preserveSplit;
                    if (typeof obj.shadowRange === "number") Theme.shadowRange = obj.shadowRange;
                    if (typeof obj.gooeyEnabled === "boolean") Theme.gooeyEnabled = obj.gooeyEnabled;
                    if (typeof obj.reduceMotion === "boolean") Theme.reduceMotion = obj.reduceMotion;
                    if (typeof obj.blatantOptimization === "boolean") stateObj.blatantOptimization = obj.blatantOptimization;
                    if (typeof obj.blatantOptKeepServices === "boolean") stateObj.blatantOptKeepServices = obj.blatantOptKeepServices;
                    reloadState.lastReduceMotion = Theme.reduceMotion;
                    if (typeof obj.speedMultiplier === "number" && obj.speedMultiplier >= 0.5 && obj.speedMultiplier <= 2.5) Theme.speedMultiplier = obj.speedMultiplier;
                    if (typeof obj.transitionMode === "string") bgLayer.transitionMode = obj.transitionMode;
                    if (typeof obj.liveWallpaperEnabled === "boolean") {
                        bgLayer.liveWallpaperEnabled = obj.liveWallpaperEnabled;
                        reloadState.lastLiveWallpaperEnabled = obj.liveWallpaperEnabled;
                    }
                    if (typeof obj.wallpaperPath === "string" && obj.wallpaperPath.length > 0) {
                        bgLayer.applyWallpaperPath(obj.wallpaperPath);
                    } else if (typeof obj.wallpaperIndex === "number") {
                        bgLayer.applyWallpaperIndex(obj.wallpaperIndex);
                    }
                    if (typeof obj.lockEffectPreset === "string" && ["none", "snow", "rain", "wind"].indexOf(obj.lockEffectPreset) !== -1) {
                        LockService.effectPreset = obj.lockEffectPreset;
                    }
                    if (typeof obj.lockAmbientSound === "string" && ["none", "wind", "rain", "snow"].indexOf(obj.lockAmbientSound) !== -1) {
                        LockService.ambientSound = obj.lockAmbientSound;
                    }
                    if (typeof obj.lockSilentMode === "boolean") LockService.silentMode = obj.lockSilentMode;
                    if (typeof obj.lockSfxEnabled === "boolean") LockService.sfxEnabled = obj.lockSfxEnabled;
                    if (typeof obj.lockShowNotifications === "boolean") LockService.showNotifications = obj.lockShowNotifications;
                    if (typeof obj.lockHideNotifContent === "boolean") LockService.hideNotifContent = obj.lockHideNotifContent;
                    if (typeof obj.lockShowMedia === "boolean") LockService.showMedia = obj.lockShowMedia;
                    if (typeof obj.lockShowSystemAlerts === "boolean") LockService.showSystemAlerts = obj.lockShowSystemAlerts;
                    if (typeof obj.lockEffectIntensity === "number") LockService.effectIntensity = Math.max(50, Math.min(150, Math.round(obj.lockEffectIntensity)));
                    if (typeof obj.lockAmbientVolume === "number") LockService.ambientVolume = Math.max(5, Math.min(100, Math.round(obj.lockAmbientVolume)));
                    if (typeof obj.lockDimOpacity === "number") LockService.dimOpacity = Math.max(15, Math.min(75, Math.round(obj.lockDimOpacity)));
                    if (typeof obj.systemSoundEnabled === "boolean") SoundService.enabled = obj.systemSoundEnabled;
                    if (typeof obj.systemSoundVolume === "number") SoundService.setVolumePct(obj.systemSoundVolume);
                    if (typeof obj.cursorStyle === "string") CursorService.style = CursorService.normalizeStyle(obj.cursorStyle);
                    if (typeof obj.cursorSize === "number") CursorService.size = Math.max(16, Math.min(64, Math.round(obj.cursorSize)));
                    if (typeof obj.cursorColorMode === "string") CursorService.colorMode = CursorService.normalizeColorMode(obj.cursorColorMode);
                    if (typeof obj.cursorFixedColor === "string") CursorService.fixedColor = CursorService.normalizeHex(obj.cursorFixedColor);
                    if (typeof obj.cursorMotionBlur === "boolean") CursorService.motionBlur = obj.cursorMotionBlur;
                    if (typeof obj.cursorMotionBlurStrength === "number") CursorService.motionBlurStrength = Math.max(0.3, Math.min(1.0, obj.cursorMotionBlurStrength));
                    if (typeof obj.cursorMotionBlurThreshold === "number") CursorService.motionBlurThreshold = Math.max(0, Math.min(2400, Math.round(obj.cursorMotionBlurThreshold)));
                    KdeConnectService._hydrating = true;
                    if (typeof obj.kdePreferredDeviceId === "string") KdeConnectService.preferredDeviceId = obj.kdePreferredDeviceId;
                    if (typeof obj.kdePreset === "string" && ["quick_drop", "manual", "low_power"].indexOf(obj.kdePreset) !== -1) KdeConnectService.preset = obj.kdePreset;
                    if (typeof obj.kdeDropEnabled === "boolean") KdeConnectService.dropEnabled = obj.kdeDropEnabled;
                    if (typeof obj.kdeDropOpenOnOffline === "boolean") KdeConnectService.dropOpenOnOffline = obj.kdeDropOpenOnOffline;
                    if (typeof obj.kdeDropSoundEnabled === "boolean") KdeConnectService.dropSoundEnabled = obj.kdeDropSoundEnabled;
                    if (typeof obj.kdePollIntervalSec === "number") KdeConnectService.setPollIntervalSec(obj.kdePollIntervalSec);
                    KdeConnectService._hydrating = false;
                }
            } catch (e) {
                KdeConnectService._hydrating = false;
            }
            stateObj._applyingExternalState = false;
            stateObj.applyIslandMetrics();
            stateObj.settingsLoaded = true;
            stateObj.themeImportSeq += 1;
            Qt.callLater(function() {
                CompositorService.applyReduceMotion(Theme.reduceMotion);
                stateObj.syncHyprThemeColors();
                stateObj.refreshProfiles();
                if (!hasSettings) stateObj.loadProfile("default", true);
                if (Theme.wallpaperColorEnabled && !Theme.wallpapersDisabled && bgLayer.currentWallpaperPath !== "") {
                    stateObj.syncWallpaperColors(false, false);
                }
                cursorBootApplyTimer.restart();
                stateObj.syncBlatantOptWatcher();
                stateObj.syncAdaptiveWindowBorder();
            });
        }
        onLoadFailed: {
            stateObj.applyIslandMetrics();
            stateObj.settingsLoaded = true;
            stateObj.themeImportSeq += 1;
            Qt.callLater(function() {
                CompositorService.applyReduceMotion(Theme.reduceMotion);
                stateObj.syncHyprThemeColors();
                stateObj.refreshProfiles();
                stateObj.loadProfile("default", true);
                cursorBootApplyTimer.restart();
                stateObj.syncBlatantOptWatcher();
                stateObj.syncAdaptiveWindowBorder();
            });
        }
    }

    Process {
        id: blatantOptStopProc
        property bool restartAfterStop: false
        running: false
        onExited: {
            if (restartAfterStop) {
                restartAfterStop = false;
                if (stateObj.blatantOptimization) stateObj.syncBlatantOptWatcher();
            }
        }
    }

    Connections {
        target: BackendService
        function onReadyChanged() {
            if (BackendService.ready && stateObj.settingsLoaded) {
                stateObj.syncBlatantOptWatcher();
                stateObj.syncAdaptiveWindowBorder();
            }
        }
        function onBackendUpdated() {
            if (!BackendService.available || !stateObj.settingsLoaded) return;
            if (stateObj.blatantOptimization) {
                if (blatantOptStopProc.running) blatantOptStopProc.running = false;
                blatantOptStopProc.restartAfterStop = true;
                blatantOptStopProc.command = BackendService.internalCmd("blatant-opt", ["stop"]);
                blatantOptStopProc.running = true;
            } else {
                stateObj.syncBlatantOptWatcher();
            }
        }
    }

    Timer {
        id: cursorBootApplyTimer
        interval: 1600
        repeat: false
        onTriggered: CursorService.applyNow(false)
    }

    // Background QML bytecode pre-warmer (compiles lazy views off-thread after boot; zero object instantiation)
    property var _prewarmCache: []
    property int _prewarmIdx: 0
    readonly property var _prewarmUrls: [
        "components/LauncherView.qml",
        "components/DashboardView.qml",
        "components/FilesView.qml",
        "components/SoftwareView.qml",
        "components/SettingsView.qml",
        "components/ClipboardView.qml",
        "components/SearchResultsView.qml",
        "components/WorkspaceOverview.qml",
        "components/PickerView.qml",
        "components/PortalView.qml",
        "components/AppChooserView.qml",
        "components/ModalOverlay.qml",
        "components/DetachedAppWindow.qml",
        "components/LockScreen.qml"
    ]

    function _prewarmNext() {
        if (_prewarmIdx >= _prewarmUrls.length) return;
        const url = _prewarmUrls[_prewarmIdx++];
        const comp = Qt.createComponent(url, Component.Asynchronous);
        _prewarmCache.push(comp);
        if (comp.status === Component.Loading) {
            comp.statusChanged.connect(function() {
                if (comp.status !== Component.Loading) prewarmStepTimer.restart();
            });
        } else {
            prewarmStepTimer.restart();
        }
    }

    Timer {
        id: prewarmStartTimer
        interval: 1800
        running: true
        repeat: false
        onTriggered: root._prewarmNext()
    }

    Timer {
        id: prewarmStepTimer
        interval: Theme.reduceMotion ? 220 : 80
        repeat: false
        onTriggered: root._prewarmNext()
    }

    // In-process Shell GC RSS sampler & multi-pass timers
    Process {
        id: gcRssProc
        property bool _handled: false
        command: ["sh", "-c", "awk '/VmRSS:/ {print $2; exit}' /proc/$PPID/status 2>/dev/null || echo 0"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (gcRssProc._handled) return;
                gcRssProc._handled = true;
                const kb = parseInt((text || "").trim(), 10) || 0;
                stateObj._onGcRssSampled(kb);
            }
        }
        onExited: {
            if (!gcRssProc._handled) {
                gcRssProc._handled = true;
                stateObj._onGcRssSampled(0);
            }
        }
    }

    Timer {
        id: gcPass2Timer
        interval: 180
        repeat: false
        onTriggered: {
            try { gc(); } catch (e) {}
            gcFinishTimer.restart();
        }
    }

    Timer {
        id: gcFinishTimer
        interval: 120
        repeat: false
        onTriggered: {
            stateObj._gcPhase = "after";
            gcRssProc._handled = false;
            gcRssProc.running = false;
            gcRssProc.running = true;
        }
    }

    Timer {
        id: gcSafetyTimer
        interval: 3000
        repeat: false
        onTriggered: {
            if (stateObj.gcRunning) {
                stateObj._gcPhase = "idle";
                stateObj.gcRunning = false;
            }
        }
    }

    Process {
        id: settingsWriter
        property string payload: ""
        command: ["sh", "-c", "mkdir -p \"$(dirname \"$1\")\" && printf '%s' \"$2\" > \"$1\"", "sh", root.settingsPath, payload]
        onExited: (code) => {
            if (code === 0) {
                sddmSyncProc.running = false;
                sddmSyncProc.running = true;
            }
        }
    }

    Process {
        id: sddmSyncProc
        command: BackendService.internalCmd("sync-sddm", [])
    }

    Process {
        id: paishEncoder
        property string jsonPayload: "{}"
        property bool copyOnFinish: false
        command: BackendService.internalCmd("paish", ["encode", "--json", jsonPayload])
        stdout: StdioCollector {
            onStreamFinished: {
                const code = (this.text || "").trim();
                if (code.indexOf("paish:") === 0) {
                    stateObj.currentShareCode = code;
                    if (paishEncoder.copyOnFinish) {
                        paishEncoder.copyOnFinish = false;
                        FileService.copyToClipboard(code);
                        stateObj.shareCodeCopied(code);
                    }
                } else {
                    paishEncoder.copyOnFinish = false;
                }
            }
        }
    }

    Process {
        id: paishWriter
        property string targetPath: ""
        property string profileName: "default"
        property string jsonPayload: "{}"
        command: BackendService.internalCmd("paish", ["encode", "--json", jsonPayload, "--out", targetPath])
        stdout: StdioCollector {
            onStreamFinished: {
                const code = (this.text || "").trim();
                if (code.indexOf("paish:") === 0) {
                    stateObj.currentShareCode = code;
                    stateObj.lastProfileStatus = "Saved " + paishWriter.profileName + ".paish (" + code.length + "B)";
                    stateObj.lastProfileOk = true;
                } else {
                    stateObj.lastProfileStatus = "Failed to save " + paishWriter.profileName + ".paish";
                    stateObj.lastProfileOk = false;
                }
            }
        }
        onExited: stateObj.refreshProfiles()
    }

    Process {
        id: paishReader
        property string targetPath: ""
        property bool silentOnMissing: false
        property string profileName: "default"
        command: BackendService.internalCmd("paish", ["decode-file", targetPath])
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = (this.text || "").trim();
                if (raw === "") {
                    if (!paishReader.silentOnMissing) {
                        stateObj.lastProfileStatus = "Invalid or missing " + paishReader.profileName + ".paish";
                        stateObj.lastProfileOk = false;
                    }
                    return;
                }
                let decoded = null;
                try {
                    decoded = JSON.parse(raw);
                } catch (e) {
                    decoded = null;
                }
                if (!decoded || decoded.version < 2 || decoded.version > 5) {
                    if (!paishReader.silentOnMissing) {
                        stateObj.lastProfileStatus = "Invalid .paish format in " + paishReader.profileName + ".paish";
                        stateObj.lastProfileOk = false;
                    }
                    return;
                }
                stateObj.applyDecodedTheme(decoded, paishReader.profileName);
                if (!paishReader.silentOnMissing) {
                    stateObj.lastProfileStatus = "Loaded " + paishReader.profileName + ".paish";
                    stateObj.lastProfileOk = true;
                }
            }
        }
    }

    Process {
        id: paishDeleter
        property string targetPath: ""
        property string profileName: "default"
        command: ["rm", "-f", targetPath]
        onExited: (exitCode) => {
            if (exitCode === 0) {
                stateObj.lastProfileStatus = "Deleted " + paishDeleter.profileName + ".paish";
                stateObj.lastProfileOk = true;
                if (stateObj.activeProfile === paishDeleter.profileName) {
                    stateObj.activeProfile = "default";
                }
            } else {
                stateObj.lastProfileStatus = "Failed to delete " + paishDeleter.profileName + ".paish";
                stateObj.lastProfileOk = false;
            }
            stateObj.refreshProfiles();
        }
    }

    Process {
        id: paishImporter
        property string codeInput: ""
        command: BackendService.internalCmd("paish", ["decode", codeInput])
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = (this.text || "").trim();
                let decoded = null;
                try {
                    if (raw !== "") decoded = JSON.parse(raw);
                } catch (e) {
                    decoded = null;
                }
                if (!decoded || decoded.version < 2 || decoded.version > 5) {
                    stateObj.themeCodeImported(false, "Invalid paish: code or format");
                    return;
                }
                const targetName = stateObj.sanitizeProfileName(decoded.profileName || decoded.presetName || "imported");
                stateObj.applyDecodedTheme(decoded, targetName);
                stateObj.saveProfile(targetName);
                stateObj.themeCodeImported(true, "Applied paish: code & synced!");
            }
        }
    }

    Timer {
        id: shareCodeTimer
        interval: 380
        repeat: false
        onTriggered: {
            const payload = Theme.buildPaishState(stateObj, CompositorService, stateObj.activeProfile, CursorService, LockService);
            paishEncoder.copyOnFinish = false;
            paishEncoder.jsonPayload = JSON.stringify(payload);
            paishEncoder.running = false;
            paishEncoder.running = true;
        }
    }

    Process {
        id: paishListProc
        command: ["sh", "-c", "mkdir -p \"$2\" && mv -n \"$1\"/*.paish \"$2\"/ 2>/dev/null || true; ls -1 \"$2\"/*.paish 2>/dev/null | xargs -r -n1 basename | sed 's/\\.paish$//' || true", "sh", root.profileDir, root.paishDir]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = (this.text || "").split("\n").map(s => s.trim()).filter(s => s.length > 0);
                stateObj.availableProfiles = lines;
                if (stateObj.activeProfile !== "" && lines.indexOf(stateObj.activeProfile) === -1) {
                    stateObj.activeProfile = "";
                    stateObj.saveSettings();
                }
            }
        }
    }

    Process {
        id: wallpaperColorProc
        property string requestedPath: ""
        property string analysisPath: ""
        property string requestedMode: "Solid"
        property int requestSeq: 0
        property bool animateOnApply: true
        property string errBuf: ""
        command: BackendService.internalCmd("wallpaper-color", [analysisPath || requestedPath, "--mode", requestedMode.toLowerCase()])
        stdout: StdioCollector {
            onStreamFinished: {
                const seq = wallpaperColorProc.requestSeq;
                const reqPath = wallpaperColorProc.requestedPath;
                const reqMode = wallpaperColorProc.requestedMode;
                const anim = wallpaperColorProc.animateOnApply;
                if (seq !== stateObj._wpColorSeq || !Theme.wallpaperColorEnabled || Theme.wallpapersDisabled) {
                    if (seq === stateObj._wpColorSeq) Theme.wallpaperColorBusy = false;
                    return;
                }
                const raw = (this.text || "").trim();
                let parsed = null;
                try {
                    if (raw !== "") parsed = JSON.parse(raw);
                } catch (e) {
                    parsed = null;
                }
                if (!parsed || !parsed.ok) {
                    Theme.wallpaperColorBusy = false;
                    if (raw !== "" || wallpaperColorProc.errBuf !== "") {
                        console.warn("[paithosh] Wallpaper color analysis failed:", raw || wallpaperColorProc.errBuf);
                    }
                    return;
                }
                stateObj.cacheWallpaperColors(reqPath, reqMode, parsed);
                const effectiveWpMode = (Theme.wallpaperColorMode === "Gradient" && !Theme.reduceMotion) ? "Gradient" : "Solid";
                if (reqPath === bgLayer.currentWallpaperPath && reqMode === effectiveWpMode) {
                    Theme.applyWallpaperPalette(parsed, reqPath, anim);
                } else {
                    Theme.wallpaperColorBusy = false;
                }
            }
        }
        stderr: StdioCollector {
            onStreamFinished: wallpaperColorProc.errBuf = (this.text || "").trim()
        }
        onExited: function(code) {
            if (code !== 0 && !wallpaperColorProc.running && wallpaperColorProc.requestSeq === stateObj._wpColorSeq) {
                Theme.wallpaperColorBusy = false;
            }
        }
    }

    QtObject {
        id: adaptiveBorderState
        property string activePath: ""
        property string activeMode: ""
    }

    Timer {
        id: saveSettingsTimer
        interval: 320
        repeat: false
        onTriggered: stateObj.writeSettingsNow()
    }

    Timer {
        id: toolkitThemeSyncTimer
        interval: 180
        repeat: false
        onTriggered: {
            const payload = toolkitThemeSyncProc._pendingJson;
            if (!payload || payload === toolkitThemeSyncProc._lastAppliedJson) return;
            if (toolkitThemeSyncProc.running) {
                toolkitThemeSyncProc._queuedJson = payload;
                return;
            }
            toolkitThemeSyncProc._inFlightJson = payload;
            toolkitThemeSyncProc.errBuf = "";
            toolkitThemeSyncProc.command = BackendService.internalCmd("theme-sync", ["--json", payload]);
            toolkitThemeSyncProc.running = true;
        }
    }

    Process {
        id: toolkitThemeSyncProc
        property string _lastAppliedJson: ""
        property string _pendingJson: ""
        property string _inFlightJson: ""
        property string _queuedJson: ""
        property string errBuf: ""
        stderr: StdioCollector {
            onStreamFinished: toolkitThemeSyncProc.errBuf = (this.text || "").trim()
        }
        onExited: (code) => {
            if (code === 0) {
                toolkitThemeSyncProc._lastAppliedJson = toolkitThemeSyncProc._inFlightJson;
            } else if (toolkitThemeSyncProc.errBuf !== "") {
                console.warn("[paithosh] Toolkit theme sync failed:", toolkitThemeSyncProc.errBuf);
            }
            if (toolkitThemeSyncProc._queuedJson !== "") {
                const nxt = toolkitThemeSyncProc._queuedJson;
                toolkitThemeSyncProc._queuedJson = "";
                toolkitThemeSyncProc._pendingJson = nxt;
                Qt.callLater(() => toolkitThemeSyncTimer.restart());
            }
        }
    }

    Process {
        id: blackspacePreviewProc
        readonly property string repoRoot: Quickshell.shellDir.replace(/\/shell\/?$/, "")
        command: [
            "sh", "-c",
            "repo=\"$1\"; " +
            "if [ -x \"$repo/paisho/target/release/paisho\" ]; then " +
            "  exec \"$repo/paisho/target/release/paisho\" blackspace --preview --repo \"$repo\"; " +
            "elif command -v paisho >/dev/null 2>&1; then " +
            "  exec paisho blackspace --preview --repo \"$repo\"; " +
            "elif command -v qs >/dev/null 2>&1; then " +
            "  exec env PAISHO_MODE=preview QS_NO_RELOAD_POPUP=1 QS_DISABLE_FILE_WATCHER=1 qs -p \"$repo/paisho/blackspace\"; " +
            "else " +
            "  exec env PAISHO_MODE=preview QS_NO_RELOAD_POPUP=1 QS_DISABLE_FILE_WATCHER=1 quickshell -p \"$repo/paisho/blackspace\"; " +
            "fi",
            "sh", repoRoot
        ]
        onStarted: stateObj.blackspacePreviewOpen = true
        onExited: stateObj.blackspacePreviewOpen = false
    }

    Timer {
        id: autoForkSaveTimer
        interval: 120
        repeat: false
        onTriggered: {
            if (stateObj._autoForkTarget !== "" && stateObj.activeProfile === stateObj._autoForkTarget) {
                stateObj.saveProfile(stateObj._autoForkTarget);
            }
            stateObj._autoForkTarget = "";
        }
    }

    Connections {
        target: Theme
        function onActivePresetChanged() {
            if (!stateObj._applyingExternalState) stateObj.saveSettings();
        }
        function onPresetApplied(name) {
            if (!stateObj._applyingExternalState && stateObj.settingsLoaded) {
                stateObj.activeProfile = "";
                stateObj.lastProfileStatus = "";
                CompositorService.applyThemePreset(stateObj.compositorKeyForPreset(name));
                stateObj.themeImportSeq += 1;
                stateObj.saveSettings();
                stateObj.syncHyprThemeColors();
            }
        }
        function onThemeColorsChanged() {
            if (!stateObj._applyingExternalState && stateObj.settingsLoaded) {
                stateObj.saveSettings();
                stateObj.syncHyprThemeColors();
            }
        }
        function onMasterRatioChanged() { if (!stateObj._applyingExternalState) stateObj.saveSettings(); }
        function onPreserveSplitChanged() { if (!stateObj._applyingExternalState) stateObj.saveSettings(); }
        function onShadowRangeChanged() { if (!stateObj._applyingExternalState) stateObj.saveSettings(); }
        function onGooeyEnabledChanged() { if (!stateObj._applyingExternalState) stateObj.saveSettings(); }
        function onSpeedMultiplierChanged() { if (!stateObj._applyingExternalState) stateObj.saveSettings(); }
    }

    Connections {
        target: bgLayer
        function onCurrentIndexChanged() { if (!stateObj._applyingExternalState) stateObj.saveSettings(); }
        function onCurrentWallpaperPathChanged() {
            if (bgLayer.currentWallpaperPath !== "") {
                reloadState.lastWallpaperPath = bgLayer.currentWallpaperPath;
            }
            if (!stateObj._applyingExternalState) stateObj.saveSettings();
            if (stateObj.settingsLoaded && Theme.wallpaperColorEnabled && !Theme.wallpapersDisabled && bgLayer.currentWallpaperPath !== "") {
                stateObj.syncWallpaperColors(true, false);
            }
            if (stateObj.settingsLoaded) stateObj.syncAdaptiveWindowBorder();
        }
        function onCurrentWallpaperPreviewUrlChanged() {
            if (stateObj.settingsLoaded && Theme.wallpaperColorEnabled && !Theme.wallpapersDisabled && bgLayer.isCurrentVideo && bgLayer.currentWallpaperPreviewUrl !== "") {
                stateObj.syncWallpaperColors(true, false);
            }
            if (stateObj.settingsLoaded) stateObj.syncAdaptiveWindowBorder();
        }
        function onTransitionModeChanged() { if (!stateObj._applyingExternalState) stateObj.saveSettings(); }
    }

    QtObject {
        id: stateObj
        function compositorKeyForPreset(presetName) {
            const meta = Theme.presetMeta(presetName);
            return meta ? meta.compositorKey : "oled";
        }

        property var _wpColorCache: ({})
        property var _wpColorCacheOrder: []
        property int _wpColorSeq: 0
        property bool _vtestActive: false
        property var _vtestFilesView: null
        property var _vtestSoftwareView: null

        function cacheWallpaperColors(path, mode, parsed) {
            const key = String(path || "") + "|" + String(mode || "Solid");
            const next = Object.assign({}, _wpColorCache);
            if (next[key] === undefined) {
                const order = _wpColorCacheOrder.slice();
                order.push(key);
                if (order.length > 32) {
                    const drop = order.shift();
                    delete next[drop];
                }
                _wpColorCacheOrder = order;
            }
            next[key] = parsed;
            _wpColorCache = next;
        }

        function syncWallpaperColors(animate, force) {
            if (!Theme.wallpaperColorEnabled || Theme.wallpapersDisabled) return;
            const path = bgLayer.currentWallpaperPath;
            if (!path || path === "") return;
            let analysisPath = path;
            if (bgLayer.isVideoPath(path)) {
                const thumbLocal = bgLayer._toLocalPath(bgLayer.currentWallpaperPreviewUrl);
                if (!thumbLocal) {
                    bgLayer.ensureVideoThumbs();
                    Theme.wallpaperColorBusy = false;
                    return;
                }
                analysisPath = thumbLocal;
            }
            const mode = (Theme.wallpaperColorMode === "Gradient" && !Theme.reduceMotion) ? "Gradient" : "Solid";
            const key = path + "|" + mode;
            const anim = (animate !== false);

            if (!force && _wpColorCache[key] !== undefined) {
                _wpColorSeq += 1;
                Theme.applyWallpaperPalette(_wpColorCache[key], path, anim);
                return;
            }

            const nextSeq = ++_wpColorSeq;
            Theme.wallpaperColorBusy = true;
            wallpaperColorProc.running = false;
            wallpaperColorProc.errBuf = "";
            wallpaperColorProc.requestedPath = path;
            wallpaperColorProc.analysisPath = analysisPath;
            wallpaperColorProc.requestedMode = mode;
            wallpaperColorProc.animateOnApply = anim;
            wallpaperColorProc.requestSeq = nextSeq;
            wallpaperColorProc.running = true;
        }

        function syncAdaptiveWindowBorder() {
            const shouldRun = BackendService.ready
                && Theme.wallpaperColorEnabled
                && Theme.adaptiveWindowBorder
                && !Theme.wallpapersDisabled
                && CompositorService.isHyprland;
            if (!shouldRun) {
                if (adaptiveBorderState.activePath !== "" || BackendService.isWorkerRunning("wallpaper-border")) {
                    BackendService.stopWorker("wallpaper-border");
                    adaptiveBorderState.activePath = "";
                    adaptiveBorderState.activeMode = "";
                    syncHyprThemeColors();
                }
                return;
            }
            const path = bgLayer.currentWallpaperPath;
            if (!path || path === "") return;
            let analysisPath = path;
            if (bgLayer.isVideoPath(path)) {
                const thumbLocal = bgLayer._toLocalPath(bgLayer.currentWallpaperPreviewUrl);
                if (!thumbLocal) return;
                analysisPath = thumbLocal;
            }
            const mode = (Theme.wallpaperColorMode === "Gradient" && !Theme.reduceMotion) ? "Gradient" : "Solid";
            if (BackendService.isWorkerRunning("wallpaper-border") && adaptiveBorderState.activePath === analysisPath && adaptiveBorderState.activeMode === mode) {
                return;
            }
            adaptiveBorderState.activePath = analysisPath;
            adaptiveBorderState.activeMode = mode;
            BackendService.startWorker("wallpaper-border", [analysisPath, "--mode", mode.toLowerCase()]);
        }

        function setAdaptiveWindowBorder(enabled) {
            const next = Boolean(enabled);
            if (Theme.adaptiveWindowBorder === next) return;
            Theme.setAdaptiveWindowBorder(next);
            reloadState.lastAdaptiveWindowBorder = next;
            syncAdaptiveWindowBorder();
            saveSettings();
        }

        function setWallpapersDisabled(disabled) {
            const next = Boolean(disabled);
            if (Theme.wallpapersDisabled === next) return;
            reloadState.lastWallpapersDisabled = next;
            if (next) {
                _wpColorSeq += 1;
                wallpaperColorProc.running = false;
                Theme.wallpaperColorBusy = false;
            }
            Theme.setWallpapersDisabled(next);
            syncAdaptiveWindowBorder();
            syncHyprThemeColors();
            if (!_applyingExternalState) markAppearanceCustomized();
            saveSettings();
        }

        function setLiveWallpaperEnabled(enabled) {
            const next = Boolean(enabled);
            if (bgLayer.liveWallpaperEnabled === next) return;
            bgLayer.liveWallpaperEnabled = next;
            reloadState.lastLiveWallpaperEnabled = next;
            saveSettings();
        }

        function setReduceMotion(enabled) {
            const next = Boolean(enabled);
            if (Theme.reduceMotion === next) return;
            Theme.reduceMotion = next;
            reloadState.lastReduceMotion = next;
            CompositorService.applyReduceMotion(next);
            if (Theme.wallpaperColorEnabled && !Theme.wallpapersDisabled && Theme.wallpaperColorMode === "Gradient") {
                syncWallpaperColors(false, false);
            } else {
                syncHyprThemeColors();
            }
            syncAdaptiveWindowBorder();
            saveSettings();
        }

        function setWallpaperColorEnabled(enabled) {
            const next = Boolean(enabled) && !Theme.wallpapersDisabled;
            if (Theme.wallpaperColorEnabled === next) return;
            if (!next) {
                _wpColorSeq += 1;
                wallpaperColorProc.running = false;
                Theme.wallpaperColorBusy = false;
            }
            const hasWp = Boolean(bgLayer.currentWallpaperPath && bgLayer.currentWallpaperPath !== "");
            Theme.setWallpaperColorEnabled(next, next && hasWp);
            if (Theme.wallpaperColorEnabled && !Theme.wallpapersDisabled) {
                syncWallpaperColors(true, false);
            } else {
                syncHyprThemeColors();
            }
            syncAdaptiveWindowBorder();
            if (!_applyingExternalState) markAppearanceCustomized();
            saveSettings();
        }

        function setWallpaperColorMode(mode) {
            if (Theme.reduceMotion && String(mode || "").trim().toLowerCase() === "gradient") return;
            const next = (String(mode || "").trim().toLowerCase() === "gradient") ? "Gradient" : "Solid";
            if (Theme.wallpaperColorMode === next) return;
            Theme.setWallpaperColorMode(next);
            if (Theme.wallpaperColorEnabled && !Theme.wallpapersDisabled) {
                syncWallpaperColors(true, false);
            }
            syncAdaptiveWindowBorder();
            if (!_applyingExternalState) markAppearanceCustomized();
            saveSettings();
        }

        function selectPreset(name) {
            if (Theme.wallpaperColorEnabled) return false;
            const meta = Theme.presetMeta(name);
            if (!meta) return false;
            autoForkSaveTimer.stop();
            _autoForkTarget = "";
            _applyingExternalState = true;
            Theme.applyPreset(name);
            globalSurfaceTheme = meta.surfaceTheme;
            activeProfile = "";
            lastProfileStatus = "";
            CompositorService.applyThemePreset(meta.compositorKey);
            _applyingExternalState = false;
            themeImportSeq += 1;
            saveSettings();
            syncHyprThemeColors();
            return true;
        }

        function syncHyprThemeColors() {
            const t = Theme.exportTargetRenderColors();
            CompositorService.syncThemeColors({
                pillBg: t.pillBg,
                surfaceBg: t.surfaceBg,
                surfaceRaised: t.surfaceRaised,
                text: t.text,
                accent: t.accent,
                accent2: t.accent2,
                borderColor: t.borderColor,
                borderAlpha: t.borderAlpha,
                accentGradientEnabled: Theme.effectiveAccentGradient,
                gradientAngle: t.gradientAngle,
                activeBorderHighlight: activeBorderHighlight
            });
            const tgt = Theme._targetPalette;
            const toolkitJson = JSON.stringify({
                pillBg: t.pillBg,
                surfaceBg: t.surfaceBg,
                surfaceRaised: t.surfaceRaised,
                text: t.text,
                borderColor: t.borderColor,
                borderAlpha: t.borderAlpha,
                cardAlpha: tgt ? tgt.cardAlpha : Theme._liveCardAlpha,
                hoverAlpha: tgt ? tgt.hoverAlpha : Theme._liveHoverAlpha,
                accent: t.accent,
                accent2: t.accent2,
                accentFg: t.accentFg,
                ok: Theme.colorToHex(Theme.ok),
                info: Theme.colorToHex(Theme.info),
                warn: Theme.colorToHex(Theme.warn),
                danger: Theme.colorToHex(Theme.danger),
                dangerText: Theme.colorToHex(Theme.dangerText)
            });
            if (toolkitJson !== toolkitThemeSyncProc._lastAppliedJson || toolkitThemeSyncProc.running) {
                toolkitThemeSyncProc._pendingJson = toolkitJson;
                toolkitThemeSyncTimer.restart();
            }
        }

        function setThemeColor(slot, hex) {
            if (Theme.wallpaperColorEnabled) return false;
            if (!Theme.setPaletteColor(slot, hex)) return false;
            if (!_applyingExternalState) markAppearanceCustomized();
            return true;
        }

        function clearThemeColorOverride(slot) {
            if (Theme.wallpaperColorEnabled) return false;
            if (!Theme.clearPaletteOverride(slot)) return false;
            if (!_applyingExternalState) markAppearanceCustomized();
            return true;
        }

        function setThemeGradients(shellOn, surfaceOn, accentOn) {
            if (Theme.wallpaperColorEnabled) return;
            Theme.setGradientFlags(shellOn, surfaceOn, accentOn);
            if (!_applyingExternalState) markAppearanceCustomized();
        }

        function setThemeGradientAngle(deg) {
            if (Theme.wallpaperColorEnabled) return;
            Theme.setGradientAngle(deg);
            if (!_applyingExternalState) markAppearanceCustomized();
        }

        function applyGlobalSurfaceTheme(mode) {
            if (Theme.wallpaperColorEnabled) return;
            Theme.applySurfaceTheme(mode);
            globalSurfaceTheme = Theme.surfaceTheme;
            if (!_applyingExternalState) markAppearanceCustomized();
        }

        function nextLocalThemeName(basePreset) {
            const slug = String(basePreset || "theme").toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "") || "theme";
            const base = slug + "-custom";
            const list = availableProfiles || [];
            if (list.indexOf(base) === -1) return base;
            let idx = 2;
            while (list.indexOf(base + "-" + idx) !== -1) idx++;
            return base + "-" + idx;
        }

        function notifyStatus(message) {
            kdeCanOpen = false;
            kdeIncomingPath = "";
            kdeIncomingName = "";
            kdeIncomingNotif = null;
            kdeSlotTone = "ok";
            kdeText = message;
            kdeSlotOpen = true;
            statusHideTimer.interval = 2500;
            statusHideTimer.restart();
            const lower = (message || "").toLowerCase();
            if (lower.indexOf("screenshot") !== -1 || lower.indexOf("region") !== -1 || lower.indexOf("window") !== -1) {
                if (ClipboardService.macroPhase === "recording") {
                    SoundService.playBubblePop();
                } else {
                    SoundService.playShutter();
                }
            } else {
                SoundService.playNotify();
            }
        }

        function markAppearanceCustomized() {
            if (!settingsLoaded || _applyingExternalState) return;
            if (activeProfile === "") {
                const prof = nextLocalThemeName(Theme.activePreset);
                activeProfile = prof;
                _autoForkTarget = prof;
                lastProfileStatus = "Auto-created " + prof + ".paish";
                lastProfileOk = true;
                autoForkSaveTimer.restart();
                notifyStatus("Local theme: " + prof + ".paish");
            } else if (_autoForkTarget === activeProfile && autoForkSaveTimer.running) {
                autoForkSaveTimer.restart();
            }
            shareCodeTimer.restart();
        }

        function applyCustomAccent(h, s, v) {
            if (Theme.wallpaperColorEnabled) return;
            Theme.applyAccentHsv(h, s, v);
            if (!_applyingExternalState) {
                markAppearanceCustomized();
            }
            saveSettings();
        }

        readonly property var primaryScreen: {
            void CompositorService.primaryScreenName;
            void Quickshell.screens.length;
            return CompositorService.primaryScreen();
        }
        property var activeScreen: primaryScreen
        property string clockText: Qt.formatTime(new Date(), "hh:mm")
        property string openPopover: "" // "" | "launcher" | "dashboard" | "search" | "overview"
        property string islandApp: "" // "" | "settings" | "files" | "software" | "picker" | "portal" | "appchooser" | <moduleId>
        property var detachedApps: [] // ["settings", "files", "software", "picker", <moduleId>, ...]
        readonly property string detachedApp: detachedApps.length > 0 ? detachedApps[detachedApps.length - 1] : ""
        function isDetached(appKind) {
            const k = String(appKind || "");
            return k !== "" && detachedApps.indexOf(k) !== -1;
        }
        function _addDetachedApp(appKind) {
            const k = String(appKind || "");
            if (k === "" || detachedApps.indexOf(k) !== -1) return;
            detachedAppsModel.append({ appKind: k });
            detachedApps = detachedApps.concat([k]);
        }
        function _removeDetachedApp(appKind) {
            const k = String(appKind || "");
            if (detachedApps.indexOf(k) === -1) return;
            for (let i = detachedAppsModel.count - 1; i >= 0; --i) {
                if (detachedAppsModel.get(i).appKind === k) {
                    detachedAppsModel.remove(i);
                    break;
                }
            }
            detachedApps = detachedApps.filter(function(a) { return a !== k; });
        }
        function closeAllDetachedApps() {
            detachedDragNearIsland = false;
            detachedWindowDragging = false;
            detachedDraggingApp = "";
            if (detachedAppsModel.count > 0) detachedAppsModel.clear();
            if (detachedApps.length > 0) detachedApps = [];
        }
        onIslandAppChanged: ModuleService.setOpenApps(islandApp, detachedApps)
        onDetachedAppsChanged: ModuleService.setOpenApps(islandApp, detachedApps)
        property bool detachedDragNearIsland: false
        property bool detachedWindowDragging: false
        property string detachedDraggingApp: ""
        property string dashboardTab: "mission" // "mission" | "tasks" | "power"
        property string settingsPage: "home"
        property string settingsSpotlight: ""
        property string softwareFocusModule: ""
        property var softwareFocusRequest: null
        property int _softwareFocusToken: 0
        function requestSoftwareFocus(moduleId, intent) {
            const id = String(moduleId || "").trim();
            if (id === "") return;
            _softwareFocusToken += 1;
            softwareFocusRequest = {
                id: id,
                intent: String(intent || "browse"),
                token: _softwareFocusToken
            };
            softwareFocusModule = id;
            showIslandApp("software", null);
        }
        property string pickerMode: "upload"
        property string pickerResultPath: ""
        property var onPickerSelected: null
        property string pickerTitle: ""
        property string pickerAcceptLabel: ""
        property bool pickerMultiple: false
        property bool pickerDirectory: false
        property string pickerInitialFolder: ""
        property string pickerInitialName: ""
        property string pickerAppId: ""
        property var pickerFilters: []
        property int pickerRequestId: 0
        property string pickerReturnSettingsPage: ""
        property string pickerReturnApp: ""
        property string pickerReturnSoftwareFocus: ""
        property bool pickerReturnDetached: false
        property string appChooserResultPath: ""
        property string appChooserUri: ""
        property string appChooserScheme: ""
        property string appChooserContentType: ""
        property string appChooserFilename: ""
        property string appChooserCallerApp: ""
        property bool appChooserNoMatch: false
        property string appChooserLastChoice: ""
        property var appChooserApps: []
        property int appChooserRequestId: 0
        property bool manualHideBar: false
        property bool blackspacePreviewOpen: false
        property bool hideBarFullscreen: true
        property bool autoHideOnOverlap: true
        property bool dodgeCursor: false
        property bool reserveIslandSpace: false
        property bool recordAudio: true
        property bool recordMic: false
        property bool recordDuckAudio: true
        property string recordPreset: "standard"
        property string recordResolution: "native"
        property int recordFps: 30
        property string recordCodec: "auto"
        property string recordSaveDir: ""
        property bool inputIndicatorEnabled: true
        property bool capsLockIndicatorEnabled: true
        property bool fcitxIndicatorEnabled: true
        property bool macroClipboardEnabled: true
        property bool blatantOptimization: false
        property bool blatantOptKeepServices: false
        property bool blatantUiSuspended: false
        readonly property bool blatantOptSupervisorReady: (Quickshell.env("PAISHO_MANAGED") || "") !== "1" || (Quickshell.env("PAISHO_SUSPEND_PROTOCOL") || "") === "1"
        onBlatantOptimizationChanged: {
            if (!blatantOptimization && blatantUiSuspended) setBlatantUiSuspended(false);
            if (!stateObj._applyingExternalState) saveSettings();
            syncBlatantOptWatcher();
        }
        onBlatantOptKeepServicesChanged: {
            if (!stateObj._applyingExternalState) saveSettings();
        }
        function setBlatantUiSuspended(suspended) {
            const v = Boolean(suspended);
            if (blatantUiSuspended === v) return;
            blatantUiSuspended = v;
            TelemetryService.suspended = v;
            KdeConnectService.suspended = v;
            if (v) {
                closePopovers();
                collapseIslandApp();
                closeModal();
                closeAllDetachedApps();
                modalOverlayLoader.active = false;
                lockScreenLoader.active = false;
            }
        }
        function syncBlatantOptWatcher() {
            if (!BackendService.ready) return;
            if (blatantOptimization) {
                if (blatantOptStopProc.running) {
                    blatantOptStopProc.restartAfterStop = true;
                    return;
                }
                const args = blatantOptKeepServices
                    ? ["watch", "--shell-dir", Quickshell.shellDir, "--keep-services"]
                    : ["watch", "--shell-dir", Quickshell.shellDir];
                Quickshell.execDetached(["setsid", "-f"].concat(BackendService.internalCmd("blatant-opt", args)));
            } else {
                blatantOptStopProc.restartAfterStop = false;
                if (blatantOptStopProc.running) blatantOptStopProc.running = false;
                blatantOptStopProc.command = BackendService.internalCmd("blatant-opt", ["stop"]);
                blatantOptStopProc.running = true;
            }
        }
        onMacroClipboardEnabledChanged: {
            ClipboardService.macroEnabled = macroClipboardEnabled;
            if (!stateObj._applyingExternalState) saveSettings();
        }
        onInputIndicatorEnabledChanged: {
            InputIndicatorService.enabled = inputIndicatorEnabled;
            if (!inputIndicatorEnabled) inputSlotOpen = false;
            if (!stateObj._applyingExternalState) saveSettings();
        }
        onCapsLockIndicatorEnabledChanged: {
            InputIndicatorService.capsLockEnabled = capsLockIndicatorEnabled;
            if (!stateObj._applyingExternalState) saveSettings();
        }
        onFcitxIndicatorEnabledChanged: {
            InputIndicatorService.fcitxEnabled = fcitxIndicatorEnabled;
            if (!stateObj._applyingExternalState) saveSettings();
        }
        onRecordAudioChanged: {
            ScreenRecordService.recordAudio = recordAudio;
            if (!stateObj._applyingExternalState) saveSettings();
        }
        onRecordMicChanged: {
            ScreenRecordService.recordMic = recordMic;
            if (!stateObj._applyingExternalState) saveSettings();
        }
        onRecordDuckAudioChanged: {
            ScreenRecordService.duckAudio = recordDuckAudio;
            if (!stateObj._applyingExternalState) saveSettings();
        }
        onRecordPresetChanged: {
            ScreenRecordService.preset = recordPreset;
            if (!stateObj._applyingExternalState) saveSettings();
        }
        onRecordResolutionChanged: {
            ScreenRecordService.resolution = recordResolution;
            if (!stateObj._applyingExternalState) saveSettings();
        }
        onRecordFpsChanged: {
            ScreenRecordService.fps = recordFps;
            if (!stateObj._applyingExternalState) saveSettings();
        }
        onRecordCodecChanged: {
            ScreenRecordService.codec = recordCodec;
            if (!stateObj._applyingExternalState) saveSettings();
        }
        onRecordSaveDirChanged: {
            ScreenRecordService.saveDir = recordSaveDir;
            if (!stateObj._applyingExternalState) saveSettings();
        }
        property string islandCornerRadius: "27px (Default)"
        property string barPosition: "top" // "top" | "bottom"
        property bool activeIslandHidden: false
        property real activeIslandEdgeOffset: Theme.topOffsetRest
        property bool topEdgeOffset: true
        property bool activeBorderHighlight: true
        property string globalSurfaceTheme: "OLED Pure"
        property bool superPeekBar: false
        property bool superPeekWasHidden: false
        property bool superHeld: false
        property bool superUsedWithIsland: false
        property double lastSuperComboMs: 0
        property bool settingsLoaded: false
        property bool _applyingExternalState: false
        property string activeProfile: ""
        property string _autoForkTarget: ""
        property var availableProfiles: []
        property string lastProfileStatus: ""
        property bool lastProfileOk: true
        property int themeImportSeq: 0
        property string currentShareCode: ""
        property string reloadPhase: "idle" // "idle" | "collapsing" | "exiting" | "committing" | "revealing" | "clearing"
        property bool reloadInstantOpaque: false
        readonly property bool reloadOverlayActive: reloadPhase === "exiting" || reloadPhase === "committing" || reloadPhase === "revealing" || reloadPhase === "clearing"
        property bool reloadSlotOpen: false
        property string reloadSlotText: ""
        property string reloadSlotState: "ok" // "loading" | "ok" | "error"
        property bool _handledReloadEntrance: false
        property bool _pendingReloadHyprland: false
        property bool _pendingReloadHard: false
        property bool _pendingReloadRestart: false
        property string _pendingReloadReason: "Config Reloaded"

        property string sessionAction: "" // "" | "logout" | "reboot" | "shutdown"
        property string sessionPhase: "idle" // "idle" | "fading" | "executing" | "cancelling"
        property bool sessionDryRun: false
        property int sessionGraceMs: 650
        readonly property bool sessionTransitionActive: sessionPhase !== "idle"

        function requestSessionAction(action, dryRun) {
            if (sessionPhase !== "idle" || reloadPhase !== "idle") return;
            const raw = String(action || "").trim().toLowerCase();
            let norm = "";
            if (raw === "logout" || raw === "exit") norm = "logout";
            else if (raw === "reboot" || raw === "restart") norm = "reboot";
            else if (raw === "shutdown" || raw === "poweroff") norm = "shutdown";
            if (norm === "") return;

            closePopovers();
            closeModal();
            if (islandApp !== "") collapseIslandApp();
            closeAllDetachedApps();
            SoundService.stopLockAmbient();
            if (norm === "logout") SoundService.playSessionLogout();
            else if (norm === "reboot") SoundService.playSessionRestart();
            else if (norm === "shutdown") SoundService.playSessionShutdown();

            const speed = Math.max(0.1, Theme.speedMultiplier || 1.0);
            sessionGraceMs = Math.max(380, Math.round((norm === "shutdown" ? 720 : 620) / speed));
            sessionAction = norm;
            sessionDryRun = Boolean(dryRun);
            sessionPhase = "fading";
            SoundService.fadeOutSessionAudio(Math.max(220, Math.round(sessionGraceMs * 0.65)));
            sessionCleanupTimer.stop();
            sessionCommitTimer.stop();
            sessionExitTimer.stop();
            sessionSafetyTimer.stop();
            sessionExecuteTimer.interval = sessionGraceMs;
            sessionExecuteTimer.restart();
        }

        function cancelSessionAction() {
            if (sessionPhase !== "fading") return;
            sessionExecuteTimer.stop();
            sessionCommitTimer.stop();
            sessionExitTimer.stop();
            sessionSafetyTimer.stop();
            const speed = Math.max(0.1, Theme.speedMultiplier || 1.0);
            SoundService.restoreSessionAudio(Math.max(180, Math.round(320 / speed)));
            sessionPhase = "cancelling";
            sessionCleanupTimer.interval = Math.max(160, Math.round(300 / speed));
            sessionCleanupTimer.restart();
            showReloadResult(true, "Action Cancelled");
        }

        function showReloadResult(ok, message) {
            reloadSlotState = ok ? "ok" : "error";
            reloadSlotText = message || (ok ? "Config Reloaded" : "Reload Failed");
            reloadSlotOpen = true;
            reloadHideTimer.interval = ok ? 1900 : 3200;
            reloadHideTimer.restart();
            SoundService.playNotify();
        }

        function openBlackspacePreview() {
            if (blackspacePreviewProc.running) return;
            closePopovers();
            closeModal();
            if (islandApp !== "") collapseIslandApp();
            closeAllDetachedApps();
            blackspacePreviewProc.running = true;
        }

        function requestShellReload(opts) {
            if (reloadPhase !== "idle") return;
            const cfg = opts || ({});
            const hadExpandedSurface = (islandApp !== "" || openPopover !== "" || modalKind !== "" || detachedApps.length > 0);

            _pendingReloadHyprland = cfg.reloadHyprland !== false;
            _pendingReloadHard = Boolean(cfg.hard);
            _pendingReloadRestart = Boolean(cfg.restartProcess);
            _pendingReloadReason = (typeof cfg.reason === "string" && cfg.reason !== "")
                ? cfg.reason
                : (_pendingReloadHyprland ? "Shell Reloaded" : "Config Reloaded");

            closePopovers();
            closeModal();
            if (islandApp !== "") collapseIslandApp();
            closeAllDetachedApps();

            reloadState.lastWallpaperPath = bgLayer.currentWallpaperPath || reloadState.lastWallpaperPath;
            reloadState.lastWallpaperColorEnabled = Theme.wallpaperColorEnabled;
            reloadState.lastWallpaperColorMode = Theme.wallpaperColorMode;
            reloadState.lastAdaptiveWindowBorder = Theme.adaptiveWindowBorder;
            const _reloadWpPath = bgLayer.currentWallpaperPath || reloadState.lastWallpaperPath;
            const _reloadWpMode = (Theme.wallpaperColorMode === "Gradient" && !Theme.reduceMotion) ? "Gradient" : "Solid";
            const _reloadWpKey = _reloadWpPath + "|" + _reloadWpMode;
            if (Theme.wallpaperColorEnabled && !Theme.wallpapersDisabled && _wpColorCache[_reloadWpKey] !== undefined) {
                try {
                    reloadState.lastWallpaperPaletteJson = JSON.stringify(_wpColorCache[_reloadWpKey]);
                    reloadState.lastWallpaperPalettePath = _reloadWpPath;
                    reloadState.lastWallpaperPaletteMode = _reloadWpMode;
                } catch (e) {
                    reloadState.lastWallpaperPaletteJson = "";
                }
            } else {
                reloadState.lastWallpaperPaletteJson = "";
            }
            reloadState.pendingEntrance = true;
            reloadState.pendingBgReveal = true;
            reloadState.pendingOverlayReveal = true;
            reloadState.pendingReloginDialog = Boolean(cfg.reloginRequired);
            reloadState.reloadReason = _pendingReloadReason;

            reloadHideTimer.stop();
            reloadSlotState = "loading";
            reloadSlotText = "Reloading…";
            reloadSlotOpen = true;
            reloadPhase = "collapsing";

            const speed = Math.max(0.1, Theme.speedMultiplier || 1.0);
            reloadCollapseTimer.interval = Math.max(90, Math.round((hadExpandedSurface ? 200 : 130) / speed));
            reloadCollapseTimer.restart();
            reloadSafetyTimer.restart();
        }

        function _executeShellReloadNow() {
            const shellDir = Quickshell.shellDir;
            if (_pendingReloadRestart || typeof Quickshell.reload !== "function") {
                Quickshell.execDetached([
                    "setsid", "-f", "sh", "-c",
                    "shell_dir=\"$1\"; " +
                    "pkill -x qs 2>/dev/null || true; " +
                    "pkill -x quickshell 2>/dev/null || true; " +
                    "i=0; while [ $i -lt 30 ] && (pgrep -x qs >/dev/null 2>&1 || pgrep -x quickshell >/dev/null 2>&1); do " +
                    "  sleep 0.1; i=$((i + 1)); " +
                    "done; " +
                    "pkill -9 -x qs 2>/dev/null || true; " +
                    "pkill -9 -x quickshell 2>/dev/null || true; " +
                    "if command -v qs >/dev/null 2>&1; then " +
                    "  exec env QS_NO_RELOAD_POPUP=1 qs -d -p \"$shell_dir\" </dev/null >/dev/null 2>&1; " +
                    "else " +
                    "  exec env QS_NO_RELOAD_POPUP=1 quickshell -d -p \"$shell_dir\" </dev/null >/dev/null 2>&1; " +
                    "fi",
                    "_",
                    shellDir
                ]);
                return;
            }
            Quickshell.reload(_pendingReloadHard);
        }

        signal shareCodeCopied(string code)
        signal themeCodeImported(bool ok, string message)
        signal gcRequested()

        property bool gcRunning: false
        property string gcLastSummary: ""
        property real gcLastFreedMb: 0
        property int _gcBeforeKb: 0
        property string _gcPhase: "idle"

        function requestShellGc() {
            if (gcRunning) return;
            gcRunning = true;
            _gcBeforeKb = 0;
            _gcPhase = "before";
            gcSafetyTimer.restart();
            gcRssProc._handled = false;
            gcRssProc.running = false;
            gcRssProc.running = true;
        }

        function _onGcRssSampled(kb) {
            if (_gcPhase === "before") {
                _gcBeforeKb = kb;
                _gcPhase = "running";

                // 1. Release prewarmed QML components & halt further prewarming
                prewarmStartTimer.stop();
                prewarmStepTimer.stop();
                root._prewarmIdx = root._prewarmUrls.length;
                for (let i = 0; i < root._prewarmCache.length; ++i) {
                    const comp = root._prewarmCache[i];
                    if (comp && typeof comp.destroy === "function") comp.destroy();
                }
                root._prewarmCache = [];

                // 2. Release ephemeral in-memory caches
                _wpColorCache = ({});
                SettingsSearchService._reqCache = null;
                SettingsSearchService._byIdCache = null;

                // 3. Unload inactive warm/cached views in PopoverHost & DynamicIsland
                gcRequested();

                // 4. Multi-pass V4 GC (immediate + deferred after deleteLater teardown)
                try { gc(); } catch (e) {}
                gcPass2Timer.restart();
            } else if (_gcPhase === "after") {
                _gcPhase = "idle";
                const beforeMb = _gcBeforeKb / 1024.0;
                const afterMb = kb / 1024.0;
                const freedMb = (_gcBeforeKb > 0 && kb > 0) ? Math.max(0, beforeMb - afterMb) : 0;
                if (_gcBeforeKb > 0 && kb > 0) {
                    gcLastSummary = freedMb >= 0.1
                        ? (beforeMb.toFixed(1) + " \u2192 " + afterMb.toFixed(1) + " MB (\u2212" + freedMb.toFixed(1) + " MB)")
                        : (afterMb.toFixed(1) + " MB (clean)");
                } else {
                    gcLastSummary = "Purged";
                }
                gcLastFreedMb = freedMb;
                gcRunning = false;
                gcSafetyTimer.stop();
                SoundService.playActionSuccess();
            }
        }

        function sanitizeProfileName(name) {
            const clean = String(name || "default").trim().toLowerCase().replace(/[^a-z0-9._-]/g, "_").replace(/^_+|_+$/g, "");
            return clean !== "" ? clean.slice(0, 31) : "default";
        }

        function refreshShareCode() {
            shareCodeTimer.restart();
        }

        function copyShareCode() {
            const payload = Theme.buildPaishState(stateObj, CompositorService, activeProfile, CursorService, LockService);
            paishEncoder.copyOnFinish = true;
            paishEncoder.jsonPayload = JSON.stringify(payload);
            paishEncoder.running = false;
            paishEncoder.running = true;
        }

        function applyDecodedTheme(d, profileName) {
            if (!d) return false;
            autoForkSaveTimer.stop();
            _autoForkTarget = "";
            const prevWpEnabled = Theme.wallpaperColorEnabled;
            const wpDisabled = Boolean(d.wallpapersDisabled);
            const wpOn = !wpDisabled && Boolean(d.wallpaperColorEnabled);
            _applyingExternalState = true;
            activeProfile = profileName ? sanitizeProfileName(profileName) : "";
            reloadState.lastWallpapersDisabled = wpDisabled;
            Theme.wallpapersDisabled = wpDisabled;
            Theme.applyPreset(d.presetName, wpOn);
            globalSurfaceTheme = d.globalSurfaceTheme || "OLED Pure";
            if (!wpOn) Theme.applySurfaceTheme(globalSurfaceTheme);
            else Theme.surfaceTheme = globalSurfaceTheme;
            Theme.applyPaletteState(d, wpOn);
            if (!wpOn && prevWpEnabled) {
                Theme.rebuildPalette(false, true);
            }
            Theme.masterRatio = d.masterRatio;
            Theme.preserveSplit = d.preserveSplit;
            Theme.shadowRange = d.shadowRange;
            if (typeof d.gooeyEnabled === "boolean") Theme.gooeyEnabled = d.gooeyEnabled;
            if (typeof d.speedMultiplier === "number") Theme.speedMultiplier = d.speedMultiplier;

            islandCornerRadius = d.islandCornerRadius;
            topEdgeOffset = d.topEdgeOffset;
            hideBarFullscreen = d.hideBarFullscreen;
            autoHideOnOverlap = d.autoHideOnOverlap;
            if (typeof d.dodgeCursor === "boolean") dodgeCursor = d.dodgeCursor;
            if (typeof d.reserveIslandSpace === "boolean") reserveIslandSpace = d.reserveIslandSpace;
            activeBorderHighlight = d.activeBorderHighlight;

            CompositorService.setGapsAndBorder(d.gapsIn, d.gapsOut, d.borderSize);
            CompositorService.setLayout(d.layoutName);
            CompositorService.setDecoration(d.cornerRounding, d.shadowEnabled, d.inactiveOpacity);
            CompositorService.setAnimationsEnabled(d.animationsEnabled);
            CompositorService.setSpringCurve(d.springStiffness, d.springDamping);
            CompositorService.setBlurConfig(d.blurEnabled, d.blurSize, d.blurPasses, d.blurVibrancy);

            if (d.barPosition !== null && d.barPosition !== undefined) barPosition = d.barPosition;

            if (d.cursorStyle !== null) CursorService.style = CursorService.normalizeStyle(d.cursorStyle);
            if (d.cursorSize !== null) CursorService.size = Math.max(16, Math.min(64, Math.round(d.cursorSize)));
            if (d.cursorColorMode !== null) CursorService.colorMode = CursorService.normalizeColorMode(d.cursorColorMode);
            if (d.cursorFixedColor !== null) CursorService.fixedColor = CursorService.normalizeHex(d.cursorFixedColor);
            if (d.cursorMotionBlur !== null) CursorService.motionBlur = Boolean(d.cursorMotionBlur);

            if (d.lockEffectPreset !== null && d.lockEffectPreset !== undefined) LockService.effectPreset = d.lockEffectPreset;
            if (d.lockAmbientSound !== null && d.lockAmbientSound !== undefined) LockService.ambientSound = d.lockAmbientSound;
            if (d.lockSilentMode !== null && d.lockSilentMode !== undefined) LockService.silentMode = Boolean(d.lockSilentMode);
            if (d.lockSfxEnabled !== null && d.lockSfxEnabled !== undefined) LockService.sfxEnabled = Boolean(d.lockSfxEnabled);
            if (d.lockShowNotifications !== null && d.lockShowNotifications !== undefined) LockService.showNotifications = Boolean(d.lockShowNotifications);
            if (d.lockHideNotifContent !== null && d.lockHideNotifContent !== undefined) LockService.hideNotifContent = Boolean(d.lockHideNotifContent);
            if (d.lockShowMedia !== null && d.lockShowMedia !== undefined) LockService.showMedia = Boolean(d.lockShowMedia);
            if (d.lockShowSystemAlerts !== null && d.lockShowSystemAlerts !== undefined) LockService.showSystemAlerts = Boolean(d.lockShowSystemAlerts);
            if (d.lockEffectIntensity !== null && d.lockEffectIntensity !== undefined) LockService.effectIntensity = d.lockEffectIntensity;
            if (d.lockAmbientVolume !== null && d.lockAmbientVolume !== undefined) LockService.ambientVolume = d.lockAmbientVolume;
            if (d.lockDimOpacity !== null && d.lockDimOpacity !== undefined) LockService.dimOpacity = d.lockDimOpacity;

            _applyingExternalState = false;
            themeImportSeq += 1;
            if (Theme.wallpaperColorEnabled && !Theme.wallpapersDisabled) {
                syncWallpaperColors(true, false);
            }
            syncAdaptiveWindowBorder();
            saveSettings();
            syncHyprThemeColors();
            CursorService.applyNow(true);
            return true;
        }

        function importThemeCode(input) {
            const trimmed = String(input || "").trim();
            if (trimmed.indexOf("paish:") !== 0) {
                themeCodeImported(false, "Invalid paish: code or format");
                return false;
            }
            paishImporter.codeInput = trimmed;
            paishImporter.running = false;
            paishImporter.running = true;
            return true;
        }

        function saveProfile(name) {
            const prof = sanitizeProfileName(name);
            activeProfile = prof;
            const payload = Theme.buildPaishState(stateObj, CompositorService, prof, CursorService, LockService);
            paishWriter.profileName = prof;
            paishWriter.targetPath = root.paishDir + "/" + prof + ".paish";
            paishWriter.jsonPayload = JSON.stringify(payload);
            paishWriter.running = false;
            paishWriter.running = true;
            return true;
        }

        function loadProfile(name, silent) {
            autoForkSaveTimer.stop();
            _autoForkTarget = "";
            const prof = sanitizeProfileName(name);
            paishReader.profileName = prof;
            paishReader.silentOnMissing = !!silent;
            paishReader.targetPath = root.paishDir + "/" + prof + ".paish";
            paishReader.running = false;
            paishReader.running = true;
        }

        function deleteProfile(name) {
            const prof = sanitizeProfileName(name);
            paishDeleter.profileName = prof;
            paishDeleter.targetPath = root.paishDir + "/" + prof + ".paish";
            paishDeleter.running = false;
            paishDeleter.running = true;
        }

        function refreshProfiles() {
            paishListProc.running = false;
            paishListProc.running = true;
        }

        function applyIslandMetrics() {
            Theme.islandRadius = islandCornerRadius.indexOf("12") !== -1 ? 12 : (islandCornerRadius.indexOf("18") !== -1 ? 18 : 27);
            Theme.topOffsetRest = topEdgeOffset ? 12 : 4;
            Theme.topOffsetHover = topEdgeOffset ? 16 : 8;
        }

        function saveSettings() {
            if (!settingsLoaded) return;
            saveSettingsTimer.restart();
            shareCodeTimer.restart();
        }

        function writeSettingsNow() {
            if (!settingsLoaded) return;
            const pal = Theme.exportPaletteState();
            const data = {
                hideBarFullscreen: hideBarFullscreen,
                autoHideOnOverlap: autoHideOnOverlap,
                dodgeCursor: dodgeCursor,
                reserveIslandSpace: reserveIslandSpace,
                recordAudio: recordAudio,
                recordMic: recordMic,
                recordDuckAudio: recordDuckAudio,
                recordPreset: recordPreset,
                recordResolution: recordResolution,
                recordFps: recordFps,
                recordCodec: recordCodec,
                recordSaveDir: recordSaveDir,
                inputIndicatorEnabled: inputIndicatorEnabled,
                capsLockIndicatorEnabled: capsLockIndicatorEnabled,
                fcitxIndicatorEnabled: fcitxIndicatorEnabled,
                macroClipboardEnabled: macroClipboardEnabled,
                mouseEmu: MouseEmuService.exportConfig(),
                dragWindow: DragWindowService.exportConfig(),
                remoteDesktop: RemoteDesktopService.exportConfig(),
                primaryScreen: CompositorService.primaryScreenName,
                savedDisplayProfiles: savedDisplayProfiles,
                islandCornerRadius: islandCornerRadius,
                barPosition: barPosition,
                topEdgeOffset: topEdgeOffset,
                activeBorderHighlight: activeBorderHighlight,
                globalSurfaceTheme: globalSurfaceTheme,
                themePreset: Theme.activePreset,
                activeProfile: activeProfile,
                masterRatio: Theme.masterRatio,
                preserveSplit: Theme.preserveSplit,
                shadowRange: Theme.shadowRange,
                gooeyEnabled: Theme.gooeyEnabled,
                reduceMotion: Theme.reduceMotion,
                blatantOptimization: blatantOptimization,
                blatantOptKeepServices: blatantOptKeepServices,
                speedMultiplier: Theme.speedMultiplier,
                transitionMode: bgLayer.transitionMode,
                liveWallpaperEnabled: bgLayer.liveWallpaperEnabled,
                wallpaperIndex: bgLayer.currentIndex,
                wallpaperPath: bgLayer.currentWallpaperPath,
                lockEffectPreset: LockService.effectPreset,
                lockAmbientSound: LockService.ambientSound,
                lockSilentMode: LockService.silentMode,
                lockSfxEnabled: LockService.sfxEnabled,
                lockShowNotifications: LockService.showNotifications,
                lockHideNotifContent: LockService.hideNotifContent,
                lockShowMedia: LockService.showMedia,
                lockShowSystemAlerts: LockService.showSystemAlerts,
                lockEffectIntensity: LockService.effectIntensity,
                lockAmbientVolume: LockService.ambientVolume,
                lockDimOpacity: LockService.dimOpacity,
                systemSoundEnabled: SoundService.enabled,
                systemSoundVolume: SoundService.volumePct,
                cursorStyle: CursorService.style,
                cursorSize: CursorService.size,
                cursorColorMode: CursorService.colorMode,
                cursorFixedColor: CursorService.fixedColor,
                cursorMotionBlur: CursorService.motionBlur,
                cursorMotionBlurStrength: CursorService.motionBlurStrength,
                cursorMotionBlurThreshold: CursorService.motionBlurThreshold,
                kdePreferredDeviceId: KdeConnectService.preferredDeviceId,
                kdePreset: KdeConnectService.preset,
                kdeDropEnabled: KdeConnectService.dropEnabled,
                kdeDropOpenOnOffline: KdeConnectService.dropOpenOnOffline,
                kdeDropSoundEnabled: KdeConnectService.dropSoundEnabled,
                kdePollIntervalSec: KdeConnectService.pollIntervalSec
            };
            for (const k in pal) data[k] = pal[k];
            settingsWriter.payload = JSON.stringify(data, null, 2);
            settingsWriter.running = false;
            settingsWriter.running = true;
        }

        onActiveProfileChanged: saveSettings()

        onHideBarFullscreenChanged: saveSettings()
        onAutoHideOnOverlapChanged: saveSettings()
        onDodgeCursorChanged: saveSettings()
        onIslandCornerRadiusChanged: { applyIslandMetrics(); saveSettings(); }
        onBarPositionChanged: saveSettings()
        onTopEdgeOffsetChanged: { applyIslandMetrics(); saveSettings(); }
        onActiveBorderHighlightChanged: {
            saveSettings();
            if (!stateObj._applyingExternalState && stateObj.settingsLoaded) syncHyprThemeColors();
        }
        onGlobalSurfaceThemeChanged: saveSettings()

        property bool osdOpen: false
        property string osdKind: "vol"
        property int osdValue: 72

        property bool wsSlotOpen: false
        property bool chargeSlotOpen: false
        property bool chargeIsCharging: true
        property string chargeText: "Charging • 84% (65W PD)"

        property bool kdeSlotOpen: false
        property string kdeSlotTone: "ok"
        property string kdeText: ""
        property bool kdeCanOpen: false
        property bool kdeSlotHovered: false
        property string kdeIncomingPath: ""
        property string kdeIncomingName: ""
        property var kdeIncomingNotif: null
        property string _lastKdeIncomingKey: ""
        property double _lastKdeIncomingTs: 0

        function showKdeIncomingFile(filePath, fallbackTitle, finished, notifObj) {
            const cleanPath = String(filePath || "").replace(/^file:\/\//i, "").trim();
            const rawLabel = cleanPath !== "" ? cleanPath : String(fallbackTitle || "file").replace(/^file:\/\//i, "").trim();
            const shortName = rawLabel.indexOf("/") !== -1 ? (rawLabel.split("/").filter(Boolean).pop() || rawLabel) : rawLabel;
            const nowMs = Date.now();
            const key = (finished ? "1:" : "0:") + (cleanPath || shortName);
            if (key === _lastKdeIncomingKey && (nowMs - _lastKdeIncomingTs) < 1500) return;
            _lastKdeIncomingKey = key;
            _lastKdeIncomingTs = nowMs;

            kdeSlotTone = finished ? "ok" : "info";
            kdeText = (finished ? "Received " : "Receiving ") + shortName;
            kdeIncomingPath = cleanPath;
            kdeIncomingName = shortName;
            kdeIncomingNotif = notifObj || null;
            kdeCanOpen = finished;
            kdeSlotOpen = true;
            statusHideTimer.interval = finished ? 6500 : 4000;
            statusHideTimer.restart();
            if (KdeConnectService.dropSoundEnabled) {
                if (finished) SoundService.playTransferDone();
                else SoundService.playTransferStart();
            }
        }

        function openKdeIncomingFile() {
            if (!kdeCanOpen) return;
            const path = (kdeIncomingPath || "").trim();
            const name = (kdeIncomingName || "").trim();
            const notif = kdeIncomingNotif;
            kdeCanOpen = false;
            kdeSlotHovered = false;
            kdeIncomingPath = "";
            kdeIncomingName = "";
            kdeIncomingNotif = null;
            kdeSlotOpen = false;
            statusHideTimer.stop();
            SoundService.playIconPop();

            if (path !== "") {
                Quickshell.execDetached(["sh", "-c", "p=\"$1\"; if [ -e \"$p\" ]; then xdg-open \"$p\"; else xdg-open \"$HOME/Downloads\"; fi", "--", path]);
                return;
            }
            if (notif && notif.actions && notif.actions.length > 0) {
                try {
                    notif.actions[0].invoke();
                    return;
                } catch (e) {}
            }
            if (name !== "") {
                Quickshell.execDetached(["sh", "-c", "n=\"$1\"; if [ -e \"$HOME/Downloads/$n\" ]; then xdg-open \"$HOME/Downloads/$n\"; else xdg-open \"$HOME/Downloads\"; fi", "--", name]);
                return;
            }
            Quickshell.execDetached(["xdg-open", (Quickshell.env("HOME") || "") + "/Downloads"]);
        }

        property bool inputSlotOpen: false
        property string inputSlotKind: "capslock" // "capslock" | "fcitx"
        property string inputSlotLabel: "Caps Lock"
        property string inputSlotBadge: "ON"
        property bool inputSlotActive: false

        property string searchQuery: ""
        property int searchSel: 0
        onSearchQueryChanged: searchSel = 0
        property int previewAlertMode: 0 // 0=auto/off, 1=overheat, 2=low-battery

        property string modalKind: "" // "" | "confirm" | "multi" | "monitor" | "new-display" | "progress"
        property var pendingNewDisplay: null
        property double _suppressVirtualModalUntil: 0
        property var savedDisplayProfiles: ({})
        readonly property string wallpaperPreviewUrl: bgLayer.currentWallpaperPreviewUrl || bgLayer.currentWallpaperPath

        function ensureScreen(scr) {
            if (scr) {
                activeScreen = scr;
            } else if (!activeScreen || Quickshell.screens.indexOf(activeScreen) === -1) {
                activeScreen = CompositorService.focusedScreen() || primaryScreen || (Quickshell.screens.length > 0 ? Quickshell.screens[0] : null);
            }
        }

        function cancelPendingPortalPicker() {
            const resPath = pickerResultPath;
            if (!resPath || resPath === "") return;
            pickerResultPath = "";
            Quickshell.execDetached(["sh", "-c", "printf '%s\\n' '{\"status\":\"cancel\"}' > \"$1\"", "_", resPath]);
        }

        function cancelPendingAppChooser() {
            const resPath = appChooserResultPath;
            if (!resPath || resPath === "") return;
            appChooserResultPath = "";
            Quickshell.execDetached(["sh", "-c", "printf '%s\\n' '{\"status\":\"cancel\"}' > \"$1\"", "_", resPath]);
        }

        function _cleanupAppChooserOnLeave(nextApp) {
            if (islandApp === "appchooser" && nextApp !== "appchooser") {
                cancelPendingAppChooser();
                resetAppChooserState();
            }
        }

        function closePopovers() {
            if (islandApp === "picker" && !isDetached("picker")) {
                cancelPendingPortalPicker();
                resetFilePickerState();
            }
            _cleanupAppChooserOnLeave("");
            openPopover = "";
            searchQuery = "";
            islandApp = "";
        }

        function togglePopover(kind, scr) {
            if (LockService.locked) return;
            if (blatantUiSuspended) setBlatantUiSuspended(false);
            clearSuperPeek();
            ensureScreen(scr);
            if (islandApp === "picker" && !isDetached("picker")) {
                cancelPendingPortalPicker();
                resetFilePickerState();
            }
            _cleanupAppChooserOnLeave("");
            islandApp = "";
            if (openPopover === kind && (!scr || activeScreen === scr)) {
                closePopovers();
            } else {
                openPopover = kind;
                if (kind === "search") searchQuery = "";
            }
        }

        function _openPicker(opts) {
            const o = opts || {};
            const fromSettings = (islandApp === "settings" || isDetached("settings"));
            const fromSoftware = (islandApp === "software" || isDetached("software"));
            const retPage = o.returnSettingsPage !== undefined
                ? String(o.returnSettingsPage)
                : (fromSettings ? (settingsPage !== "" ? settingsPage : "home") : "");
            const retApp = o.returnApp !== undefined
                ? String(o.returnApp)
                : (fromSoftware ? "software" : "");
            const retSoftwareFocus = o.returnSoftwareFocus !== undefined
                ? String(o.returnSoftwareFocus)
                : (fromSoftware ? softwareFocusModule : "");
            const wasDetached = (isDetached("settings") && islandApp !== "settings")
                || (isDetached("software") && islandApp !== "software");

            cancelPendingPortalPicker();
            resetFilePickerState();
            onPickerSelected = typeof o.onSelected === "function" ? o.onSelected : null;
            pickerMode = o.mode === "download" ? "download" : "upload";
            pickerDirectory = Boolean(o.directory);
            pickerMultiple = Boolean(o.multiple);
            pickerTitle = o.title || (pickerDirectory ? "Select Folder" : "Select File");
            pickerAcceptLabel = o.acceptLabel || (pickerDirectory ? "Select Folder" : "Select File");
            pickerInitialFolder = o.initialFolder || "";
            pickerInitialName = o.initialName || "";
            pickerAppId = o.sourceLabel || "";
            pickerFilters = Array.isArray(o.filters) ? o.filters : [];
            pickerResultPath = "";
            pickerReturnSettingsPage = retPage;
            pickerReturnApp = retApp;
            pickerReturnSoftwareFocus = retSoftwareFocus;
            pickerReturnDetached = wasDetached;
            pickerRequestId += 1;
            showIslandApp("picker", null);
        }

        function openFolderPicker(opts) {
            const o = Object.assign({}, opts || {}, { directory: true });
            _openPicker(o);
        }

        function openFilePicker(opts) {
            const o = Object.assign({}, opts || {}, { directory: false });
            _openPicker(o);
        }

        function openBackupRestorePak(pakPath) {
            if (!pakPath) return;
            settingsPage = "backup";
            showIslandApp("settings", null);
            BackupService.inspectPak(pakPath);
        }

        function openFilesAt(dirPath, selectPath) {
            const target = (dirPath && dirPath !== "") ? dirPath : FileService.homeDir;
            FileService.pendingSelectPath = (selectPath && selectPath !== "") ? selectPath : "";
            FileService.runCmd(["mkdir", "-p", target], () => {
                FileService.lastPath = target;
                FileService.pendingOpenPath = target;
                showIslandApp("files", null);
            });
        }

        function openWallpaperPicker() {
            openFilePicker({
                title: "Add Wallpaper",
                acceptLabel: "Add & Apply",
                sourceLabel: "Appearance",
                initialFolder: FileService.homeDir + "/Pictures",
                returnSettingsPage: "appearance",
                filters: bgLayer.liveWallpaperEnabled ? [{
                    label: "Wallpapers & Live (*.png, *.jpg, *.jpeg, *.webp, *.gif, *.mp4, *.webm, *.mkv, *.mov)",
                    patterns: [
                        { kind: 0, pattern: "*.png" },
                        { kind: 0, pattern: "*.jpg" },
                        { kind: 0, pattern: "*.jpeg" },
                        { kind: 0, pattern: "*.webp" },
                        { kind: 0, pattern: "*.gif" },
                        { kind: 0, pattern: "*.mp4" },
                        { kind: 0, pattern: "*.webm" },
                        { kind: 0, pattern: "*.mkv" },
                        { kind: 0, pattern: "*.mov" }
                    ]
                }] : [{
                    label: "Images (*.png, *.jpg, *.jpeg, *.webp)",
                    patterns: [
                        { kind: 0, pattern: "*.png" },
                        { kind: 0, pattern: "*.jpg" },
                        { kind: 0, pattern: "*.jpeg" },
                        { kind: 0, pattern: "*.webp" }
                    ]
                }],
                onSelected: function(path) {
                    if (path && path !== "") {
                        bgLayer.addAndApplyWallpaper(path);
                    }
                }
            });
        }

        function openScreenRecordDirPicker() {
            openFolderPicker({
                title: "Select Save Location",
                acceptLabel: "Select Folder",
                sourceLabel: "Screen Recording",
                initialFolder: (recordSaveDir && recordSaveDir !== "") ? recordSaveDir : (FileService.homeDir + "/Videos"),
                returnSettingsPage: "accessibility",
                onSelected: function(path) {
                    if (path && path !== "") {
                        recordSaveDir = path;
                    }
                }
            });
        }

        function showIslandApp(appKind, scr) {
            if (blatantUiSuspended) setBlatantUiSuspended(false);
            clearSuperPeek();
            ensureScreen(scr);
            openPopover = "";
            searchQuery = "";
            if (islandApp === "picker" && appKind !== "picker" && !isDetached("picker")) {
                cancelPendingPortalPicker();
                resetFilePickerState();
            }
            _cleanupAppChooserOnLeave(appKind);
            if (isDetached(appKind)) _removeDetachedApp(appKind);
            islandApp = appKind;
        }

        function openSettingsPage(pageKey) {
            if (LockService.locked) return;
            settingsPage = (pageKey && pageKey !== "") ? pageKey : "home";
            showIslandApp("settings", null);
        }

        function openIslandApp(appKind, scr) {
            if (LockService.locked) return;
            if (blatantUiSuspended) setBlatantUiSuspended(false);
            clearSuperPeek();
            ensureScreen(scr);
            openPopover = "";
            searchQuery = "";
            if (islandApp === appKind && (!scr || activeScreen === scr)) {
                collapseIslandApp();
            } else {
                if (islandApp === "picker" && appKind !== "picker" && !isDetached("picker")) {
                    cancelPendingPortalPicker();
                    resetFilePickerState();
                }
                _cleanupAppChooserOnLeave(appKind);
                if (isDetached(appKind)) _removeDetachedApp(appKind);
                islandApp = appKind;
            }
        }

        function isBarHiddenOn(scr) {
            if (!scr) return false;
            if (openPopover !== "" || islandApp !== "") return false;
            return manualHideBar
                || (hideBarFullscreen && CompositorService.isFullscreenFor(scr))
                || (autoHideOnOverlap && CompositorService.isOverlappedFor(scr, barPosition));
        }

        function superPressed() {
            const scr = CompositorService.focusedScreen();
            ensureScreen(scr);
            superHeld = true;
            superUsedWithIsland = false;
            if (Date.now() - lastSuperComboMs < 350) {
                superPeekBar = false;
                superPeekWasHidden = false;
                superPeekSafetyTimer.stop();
                return;
            }
            const hidden = isBarHiddenOn(scr);
            superPeekWasHidden = hidden;
            if (hidden) {
                superPeekBar = true;
                superPeekSafetyTimer.restart();
            }
        }

        function superReleased() {
            const scr = CompositorService.focusedScreen();
            superPeekSafetyTimer.stop();
            const usedWithIsland = superUsedWithIsland;
            superHeld = false;
            superUsedWithIsland = false;
            if (superPeekWasHidden) {
                superPeekBar = false;
                superPeekWasHidden = false;
            } else if (!usedWithIsland) {
                togglePopover("launcher", scr);
            }
        }

        function clearSuperPeek() {
            superPeekSafetyTimer.stop();
            superPeekBar = false;
            superPeekWasHidden = false;
            superHeld = false;
            superUsedWithIsland = false;
        }

        function collapseIslandApp() {
            if (islandApp === "picker" && !isDetached("picker")) {
                cancelPendingPortalPicker();
                const retPage = pickerReturnSettingsPage;
                const retApp = pickerReturnApp;
                const retSwFocus = pickerReturnSoftwareFocus;
                const retDetached = pickerReturnDetached;
                resetFilePickerState();
                if (retPage !== "") {
                    settingsPage = retPage;
                    if (retDetached) {
                        islandApp = "";
                        _addDetachedApp("settings");
                    } else {
                        islandApp = "settings";
                    }
                    return;
                }
                if (retApp !== "") {
                    if (retApp === "software") softwareFocusModule = retSwFocus;
                    if (retDetached) {
                        islandApp = "";
                        _addDetachedApp(retApp);
                    } else {
                        islandApp = retApp;
                    }
                    return;
                }
            }
            _cleanupAppChooserOnLeave("");
            islandApp = "";
        }

        function detachIslandApp(appKind) {
            if (!appKind || appKind === "") return;
            detachedDragNearIsland = false;
            detachedWindowDragging = false;
            detachedDraggingApp = "";
            _addDetachedApp(appKind);
            if (islandApp === appKind) islandApp = "";
        }

        function reattachIslandApp(appKind) {
            const target = (appKind && appKind !== "") ? String(appKind) : detachedApp;
            detachedDragNearIsland = false;
            detachedWindowDragging = false;
            detachedDraggingApp = "";
            if (target !== "") {
                _removeDetachedApp(target);
                openPopover = "";
                islandApp = target;
            }
        }

        function closeDetachedApp(appKind) {
            const target = (appKind && appKind !== "") ? String(appKind) : "";
            if (target === "") {
                closeAllDetachedApps();
                return;
            }
            if (detachedDraggingApp === target) {
                detachedDragNearIsland = false;
                detachedWindowDragging = false;
                detachedDraggingApp = "";
            }
            if (target === "picker" && isDetached("picker") && islandApp !== "picker") {
                cancelPendingPortalPicker();
                const retPage = pickerReturnSettingsPage;
                const retApp = pickerReturnApp;
                const retSwFocus = pickerReturnSoftwareFocus;
                const retDetached = pickerReturnDetached;
                resetFilePickerState();
                _removeDetachedApp("picker");
                if (retPage !== "") {
                    settingsPage = retPage;
                    if (retDetached) {
                        _addDetachedApp("settings");
                    } else {
                        openPopover = "";
                        islandApp = "settings";
                    }
                } else if (retApp !== "") {
                    if (retApp === "software") softwareFocusModule = retSwFocus;
                    if (retDetached) {
                        _addDetachedApp(retApp);
                    } else {
                        openPopover = "";
                        islandApp = retApp;
                    }
                }
                return;
            }
            _removeDetachedApp(target);
        }

        function showOsd(kind, val) {
            if (openPopover === "search") closePopovers();
            osdKind = kind;
            osdValue = val;
            osdOpen = true;
            osdHideTimer.restart();
        }

        function showInputIndicator(kind, label, badge, active) {
            if (!inputIndicatorEnabled || LockService.locked) return;
            if (openPopover === "search") closePopovers();
            inputSlotKind = kind;
            inputSlotLabel = label;
            inputSlotBadge = badge;
            inputSlotActive = active;
            inputSlotOpen = true;
            inputIndicatorHideTimer.restart();
        }

        function showWorkspace(id) {
            if (openPopover === "search") closePopovers();
            CompositorService.switchWorkspace(id);
            wsSlotOpen = true;
            wsHideTimer.restart();
        }

        function cycleAlert() {
            previewAlertMode = (previewAlertMode + 1) % 3;
        }

        property string portalResultPath: ""
        property string portalWindowsPath: ""
        property string portalInitialTab: "display"

        function openModal(kind) {
            if (LockService.locked) return;
            closePopovers();
            portalInitialTab = "display";
            modalKind = kind;
        }

        function openNewDisplayModal(displayInfo) {
            if (!displayInfo || LockService.locked) return;
            const key = String(displayInfo.profileKey || displayInfo.name || "");
            const saved = (key !== "" && savedDisplayProfiles && savedDisplayProfiles[key])
                ? savedDisplayProfiles[key]
                : null;
            pendingNewDisplay = Object.assign({}, displayInfo, { savedProfile: saved });
            openModal("new-display");
        }

        function saveDisplayProfile(profileKey, cfg) {
            const key = String(profileKey || "").trim();
            if (key === "" || !cfg) return;
            const next = Object.assign({}, savedDisplayProfiles || {});
            next[key] = {
                layout: String(cfg.layout || "extend-right"),
                width: Math.max(640, Math.round(Number(cfg.width) || 1920)),
                height: Math.max(480, Math.round(Number(cfg.height) || 1080)),
                refreshRate: Math.max(24, Math.round(Number(cfg.refreshRate) || 60))
            };
            savedDisplayProfiles = next;
            saveSettings();
        }

        function removeDisplayProfile(profileKey) {
            const key = String(profileKey || "").trim();
            if (key === "" || !savedDisplayProfiles || !savedDisplayProfiles[key]) return;
            const next = Object.assign({}, savedDisplayProfiles);
            delete next[key];
            savedDisplayProfiles = next;
            saveSettings();
        }

        function openPortalPicker(resultPath, windowsPath) {
            portalResultPath = resultPath || "";
            portalWindowsPath = windowsPath || "";
            openIslandApp("portal", null);
        }

        function openFilePickerFromPortal(requestPath) {
            if (!requestPath) return;
            FileService.runCmd(["cat", requestPath], (ok, out) => {
                if (!ok || !out) return;
                try {
                    const req = JSON.parse(out);
                    cancelPendingPortalPicker();
                    pickerMode = req.mode === "download" ? "download" : "upload";
                    pickerTitle = req.title || "";
                    pickerAcceptLabel = req.acceptLabel || "";
                    pickerMultiple = Boolean(req.multiple);
                    pickerDirectory = Boolean(req.directory);
                    pickerInitialFolder = req.currentFolder || "";
                    pickerInitialName = req.currentName || "";
                    pickerAppId = req.appId || "";
                    pickerFilters = Array.isArray(req.filters) ? req.filters : [];
                    pickerResultPath = req.resultPath || "";
                    pickerRequestId += 1;
                    showIslandApp("picker", null);
                } catch (e) {
                    console.warn("Failed to parse file picker request:", e);
                }
            });
        }

        function resetFilePickerState() {
            pickerResultPath = "";
            onPickerSelected = null;
            pickerTitle = "";
            pickerAcceptLabel = "";
            pickerMultiple = false;
            pickerDirectory = false;
            pickerInitialFolder = "";
            pickerInitialName = "";
            pickerAppId = "";
            pickerFilters = [];
            pickerReturnSettingsPage = "";
            pickerReturnApp = "";
            pickerReturnSoftwareFocus = "";
            pickerReturnDetached = false;
        }

        function resetAppChooserState() {
            appChooserResultPath = "";
            appChooserUri = "";
            appChooserScheme = "";
            appChooserContentType = "";
            appChooserFilename = "";
            appChooserCallerApp = "";
            appChooserNoMatch = false;
            appChooserLastChoice = "";
            appChooserApps = [];
        }

        function openAppChooserFromPortal(requestPath) {
            if (!requestPath) return;
            FileService.runCmd(["cat", requestPath], (ok, out) => {
                if (!ok || !out) return;
                try {
                    const req = JSON.parse(out);
                    cancelPendingAppChooser();
                    appChooserUri = String(req.uri || "");
                    appChooserScheme = String(req.scheme || "");
                    appChooserContentType = String(req.contentType || "");
                    appChooserFilename = String(req.filename || "");
                    appChooserCallerApp = String(req.callerApp || "Application");
                    appChooserNoMatch = Boolean(req.noMatch);
                    appChooserLastChoice = String(req.lastChoice || "");
                    appChooserApps = Array.isArray(req.apps) ? req.apps : [];
                    appChooserResultPath = String(req.resultPath || "");
                    appChooserRequestId += 1;
                    showIslandApp("appchooser", null);
                } catch (e) {
                    console.warn("Failed to parse app chooser request:", e);
                }
            });
        }

        function updateAppChooserFromPortal(payloadPath) {
            if (!payloadPath || islandApp !== "appchooser") return;
            FileService.runCmd(["cat", payloadPath], (ok, out) => {
                if (!ok || !out || islandApp !== "appchooser") return;
                try {
                    const req = JSON.parse(out);
                    if (typeof req.noMatch === "boolean") appChooserNoMatch = req.noMatch;
                    if (Array.isArray(req.apps)) appChooserApps = req.apps;
                } catch (e) {
                    console.warn("Failed to parse updated app chooser payload:", e);
                }
            });
        }

        function openAppChooserPreview(mode) {
            cancelPendingAppChooser();
            const isNoMatch = (String(mode || "").toLowerCase() !== "multi");
            const sysApps = AppService.searchApps("", "All");
            const tls = CompositorService.toplevelsList();
            const items = [];
            for (let i = 0; i < sysApps.length; ++i) {
                const a = sysApps[i];
                const aid = String(a.id || "").replace(/\.desktop$/i, "");
                const aidLower = aid.toLowerCase();
                const tail = aidLower.indexOf(".") !== -1 ? aidLower.split(".").pop() : aidLower;
                let winAddr = "";
                let winCls = "";
                let winTitle = "";
                let winWs = 0;
                for (let j = 0; j < tls.length; ++j) {
                    const tl = tls[j];
                    if (!tl) continue;
                    const cls = String(tl.appId || "").toLowerCase();
                    if (cls && (cls === aidLower || cls === tail || aidLower.indexOf(cls) !== -1)) {
                        winAddr = String(tl.address || "");
                        winCls = cls;
                        winTitle = String(tl.title || "");
                        winWs = tl.workspaceId || 1;
                        break;
                    }
                }
                items.push({
                    id: aid,
                    name: a.name || aid,
                    genericName: (a.entry && a.entry.genericName) ? String(a.entry.genericName) : "",
                    comment: (a.entry && a.entry.comment) ? String(a.entry.comment) : "",
                    icon: a.iconName || "",
                    category: a.category || "System",
                    fallbackSvg: a.fallbackSvg || "external-link",
                    recommended: !isNoMatch && i < 2,
                    running: winAddr !== "",
                    windowAddress: winAddr,
                    windowClass: winCls,
                    windowTitle: winTitle,
                    windowWorkspace: winWs
                });
            }
            items.sort((x, y) => {
                if (x.recommended !== y.recommended) return x.recommended ? -1 : 1;
                if (x.running !== y.running) return x.running ? -1 : 1;
                return String(x.name || "").localeCompare(String(y.name || ""));
            });
            appChooserResultPath = "";
            appChooserCallerApp = "Brave";
            appChooserUri = isNoMatch
                ? "acme-studio://oauth/callback?code=eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9_paithosh_preview_token_2026&state=verify"
                : "myapp://oauth/callback?code=paithosh_session_token&workspace=default";
            appChooserScheme = isNoMatch ? "acme-studio" : "myapp";
            appChooserContentType = isNoMatch ? "x-scheme-handler/acme-studio" : "x-scheme-handler/myapp";
            appChooserFilename = "";
            appChooserNoMatch = isNoMatch;
            appChooserLastChoice = "";
            appChooserApps = items;
            appChooserRequestId += 1;
            showIslandApp("appchooser", null);
        }

        function closeModal() {
            modalKind = "";
        }
    }

    Connections {
        target: CompositorService
        function onDisplayConnected(info) {
            if (info && info.isVirtual && Date.now() < stateObj._suppressVirtualModalUntil) return;
            stateObj.openNewDisplayModal(info);
        }
    }

    Timer {
        id: osdHideTimer
        interval: 1600
        repeat: false
        onTriggered: stateObj.osdOpen = false
    }

    Timer {
        id: inputIndicatorHideTimer
        interval: 1500
        repeat: false
        onTriggered: stateObj.inputSlotOpen = false
    }

    Connections {
        target: InputIndicatorService
        function onIndicatorTriggered(kind, label, badge, active) {
            stateObj.showInputIndicator(kind, label, badge, active);
        }
    }

    // Show the workspace slot when workspace is changed natively in compositor (keybinds etc.)
    Connections {
        target: CompositorService
        function onWindowEvent(_kind) {
            stateObj.lastSuperComboMs = Date.now();
            if (stateObj.superPeekBar) {
                stateObj.clearSuperPeek();
            } else if (stateObj.superHeld) {
                CompositorService.pollSuperKeyDown();
            }
        }
        function onWorkspaceEvent(_data) {
            if (stateObj.openPopover === "search") stateObj.closePopovers();
            stateObj.wsSlotOpen = true;
            wsHideTimer.restart();
        }
        function onSuperHeldChanged(held) {
            if (!held) {
                stateObj.superHeld = false;
                stateObj.superUsedWithIsland = false;
            }
        }
        function onGlobalShortcutTriggered(name) {
            const scr = CompositorService.focusedScreen();
            if (name === "search") stateObj.togglePopover("search", scr);
            else if (name === "launcher") stateObj.togglePopover("launcher", scr);
            else if (name === "dashboard") stateObj.togglePopover("dashboard", scr);
            else if (name === "overview") stateObj.togglePopover("overview", scr);
        }
    }

    Timer {
        id: superHeldSyncTimer
        interval: 250
        repeat: true
        running: stateObj.superHeld && CompositorService.caps.superKeyPoll
        onTriggered: CompositorService.pollSuperKeyDown()
    }

    Timer {
        id: superPeekSafetyTimer
        interval: 2500
        repeat: false
        onTriggered: stateObj.clearSuperPeek()
    }

    Timer {
        id: wsHideTimer
        interval: 1400
        repeat: false
        onTriggered: stateObj.wsSlotOpen = false
    }

    Timer {
        id: chargeHideTimer
        interval: 2400
        repeat: false
        onTriggered: stateObj.chargeSlotOpen = false
    }

    Connections {
        target: AudioService
        function onOsdTriggered(kind, value) {
            stateObj.showOsd(kind, value);
        }
    }

    Connections {
        target: BrightnessService
        function onOsdTriggered(kind, value) {
            stateObj.showOsd(kind, value);
        }
    }

    Connections {
        target: PowerService
        function onChargerChanged(charging, pct, watts) {
            stateObj.chargeIsCharging = charging;
            const wattSuffix = (charging && watts > 0) ? (" (" + watts + "W)") : "";
            stateObj.chargeText = charging ? ("Charging • " + pct + "%" + wattSuffix) : ("Unplugged • " + pct + "%");
            stateObj.chargeSlotOpen = true;
            chargeHideTimer.restart();
        }
        function onSessionActionRequested(action) {
            stateObj.requestSessionAction(action, false);
        }
    }

    Timer {
        id: statusHideTimer
        interval: 2500
        onTriggered: {
            if (stateObj.kdeSlotHovered && stateObj.kdeCanOpen) {
                statusHideTimer.interval = 1800;
                statusHideTimer.restart();
                return;
            }
            stateObj.kdeSlotOpen = false;
            stateObj.kdeCanOpen = false;
            stateObj.kdeIncomingPath = "";
            stateObj.kdeIncomingName = "";
            stateObj.kdeIncomingNotif = null;
        }
    }

    Timer {
        id: reloadCollapseTimer
        interval: 180
        repeat: false
        onTriggered: {
            stateObj.reloadPhase = "exiting";
            // Let the OLED curtain + "Reloading Shell..." dialog fade in and sweep smoothly
            const speed = Math.max(0.1, Theme.speedMultiplier || 1.0);
            reloadCommitTimer.interval = bgLayer.exitFadeMs + Math.max(120, Math.round(180 / speed));
            reloadCommitTimer.restart();
        }
    }

    Timer {
        id: reloadCommitTimer
        interval: 460
        repeat: false
        onTriggered: {
            if (stateObj.reloadPhase !== "exiting") return;
            // Fade the moving dialog capsule out into pure still OLED black BEFORE calling Quickshell.reload()
            // so zero spinners or progress bars freeze during QML recompilation
            stateObj.reloadPhase = "committing";
            const speed = Math.max(0.1, Theme.speedMultiplier || 1.0);
            reloadExecuteTimer.interval = Math.max(150, Math.round(220 / speed));
            reloadExecuteTimer.restart();
        }
    }

    Timer {
        id: reloadExecuteTimer
        interval: 220
        repeat: false
        onTriggered: {
            if (stateObj._pendingReloadHyprland) {
                CompositorService.reloadCompositor();
            }
            stateObj._executeShellReloadNow();
        }
    }

    Timer {
        id: reloadRevealHoldTimer
        interval: 720
        repeat: false
        onTriggered: {
            if (stateObj.reloadPhase !== "revealing") return;
            // Re-enable smooth opacity Behavior right before fading curtain 1.0 -> 0.0
            stateObj.reloadInstantOpaque = false;
            stateObj.reloadPhase = "clearing";
            const speed = Math.max(0.1, Theme.speedMultiplier || 1.0);
            reloadClearTimer.interval = Math.max(260, Math.round(520 / speed));
            reloadClearTimer.restart();
        }
    }

    Timer {
        id: reloadClearTimer
        interval: 520
        repeat: false
        onTriggered: {
            if (stateObj.reloadPhase === "clearing") {
                stateObj.reloadInstantOpaque = false;
                stateObj.reloadPhase = "idle";
            }
        }
    }

    Timer {
        id: reloadPostShowTimer
        property string pendingMessage: "Config Reloaded"
        property bool pendingRelogin: false
        interval: 120
        repeat: false
        onTriggered: {
            reloadState.pendingBgReveal = false;
            stateObj.showReloadResult(true, pendingMessage);
            if (pendingRelogin) {
                pendingRelogin = false;
                stateObj.openModal("relogin");
            }
        }
    }

    Timer {
        id: sessionExecuteTimer
        interval: 650
        repeat: false
        onTriggered: {
            if (stateObj.sessionPhase !== "fading") return;
            stateObj.sessionPhase = "executing";
            const speed = Math.max(0.1, Theme.speedMultiplier || 1.0);
            if (!stateObj.sessionDryRun) {
                MediaService.pauseAll();
                PowerService.closeOpenWindows();
                sessionCommitTimer.interval = Math.max(260, Math.round(360 / speed));
            } else {
                sessionCommitTimer.interval = Math.max(120, Math.round(320 / speed));
            }
            sessionCommitTimer.restart();
        }
    }

    Timer {
        id: sessionCommitTimer
        interval: 200
        repeat: false
        onTriggered: {
            if (stateObj.sessionPhase !== "executing") return;
            if (stateObj.sessionDryRun) {
                SoundService.restoreSessionAudio(320);
                stateObj.sessionPhase = "cancelling";
                sessionCleanupTimer.interval = 300;
                sessionCleanupTimer.restart();
                return;
            }
            SoundService.restoreSessionStreamsImmediate();
            sessionExitTimer.checks = 0;
            sessionExitTimer.restart();
        }
    }

    Timer {
        id: sessionExitTimer
        property int checks: 0
        interval: 30
        repeat: true
        onTriggered: {
            if (stateObj.sessionPhase !== "executing" || stateObj.sessionDryRun) {
                stop();
                return;
            }
            checks += 1;
            if (!SoundService.areSessionStreamsRestored() && checks < 9) return;
            stop();
            SoundService.clearSessionAudioState();
            sessionSafetyTimer.restart();
            PowerService.runSessionCommand(stateObj.sessionAction);
        }
    }

    Timer {
        id: sessionSafetyTimer
        interval: 4500
        repeat: false
        onTriggered: {
            if (stateObj.sessionPhase !== "executing") return;
            SoundService.restoreSessionAudio(320);
            stateObj.sessionPhase = "cancelling";
            sessionCleanupTimer.interval = 300;
            sessionCleanupTimer.restart();
            stateObj.showReloadResult(false, "Session Action Failed");
        }
    }

    Timer {
        id: sessionCleanupTimer
        interval: 300
        repeat: false
        onTriggered: {
            stateObj.sessionPhase = "idle";
            stateObj.sessionAction = "";
            stateObj.sessionDryRun = false;
        }
    }

    Timer {
        id: reloadHideTimer
        interval: 1900
        repeat: false
        onTriggered: stateObj.reloadSlotOpen = false
    }

    Timer {
        id: reloadSafetyTimer
        interval: 3000
        repeat: false
        onTriggered: {
            if (stateObj.reloadPhase !== "idle") {
                stateObj.reloadPhase = "idle";
                stateObj.reloadSlotOpen = false;
            }
        }
    }

    Connections {
        target: PackageService
        function onShellReloadRequested(hard, reason, reloginRequired) {
            stateObj.requestShellReload({
                reloadHyprland: false,
                hard: hard,
                reason: reason || "Shell Updated",
                reloginRequired: Boolean(reloginRequired)
            });
        }
        function onReloginPromptRequested() {
            stateObj.openModal("relogin");
        }
    }

    Timer {
        id: kdeTransferSfxTimer
        interval: 850
        running: KdeConnectService.sending && KdeConnectService.dropSoundEnabled
        repeat: true
        onTriggered: SoundService.playTransferTick()
    }

    Connections {
        target: KdeConnectService
        function onTransferStarted() {
            if (KdeConnectService.dropSoundEnabled) {
                SoundService.playTransferStart();
            }
        }
        function onIncomingFileReceived(filePath, deviceId) {
            stateObj.showKdeIncomingFile(filePath, filePath, true, null);
        }
        function onDropStatusChanged(active, message, tone) {
            if (active) {
                statusHideTimer.stop();
                stateObj.kdeCanOpen = false;
                stateObj.kdeIncomingPath = "";
                stateObj.kdeIncomingName = "";
                stateObj.kdeIncomingNotif = null;
            }
            stateObj.kdeSlotTone = tone || "ok";
            stateObj.kdeSlotOpen = active;
            stateObj.kdeText = message;
            if (active && tone === "ok" && KdeConnectService.dropSoundEnabled) {
                SoundService.playTransferDone();
            }
        }
        function onMountPathReady(mountPath, _deviceId) {
            if (mountPath && mountPath !== "") {
                FileService.pendingSelectPath = "";
                FileService.lastPath = mountPath;
                stateObj.showIslandApp("files", null);
            }
        }
        function onSettingsChanged() {
            if (!stateObj._applyingExternalState && stateObj.settingsLoaded) {
                stateObj.saveSettings();
            }
        }
    }

    Connections {
        target: NotificationService
        function onKdeIncomingFile(title, detail, finished, filePath, notifObj) {
            const fallback = (detail && detail.trim() !== "") ? detail.trim() : (title || "file");
            stateObj.showKdeIncomingFile(filePath, fallback, finished, notifObj);
        }
    }

    Connections {
        target: ScreenRecordService
        function onFinished(action, path, sizeText) {
            stateObj.kdeSlotTone = "ok";
            if (action === "SAVED") {
                stateObj.kdeText = "Saved ~/Videos (" + sizeText + ")";
            } else {
                stateObj.kdeText = "Recording copied (" + sizeText + ")";
            }
            stateObj.kdeSlotOpen = true;
            statusHideTimer.restart();
        }
        function onFailed(reason) {
            stateObj.kdeSlotTone = "error";
            stateObj.kdeText = reason || "Recording failed";
            stateObj.kdeSlotOpen = true;
            statusHideTimer.restart();
        }
    }

    Connections {
        target: ClipboardService
        function onMacroStatus(message, tone) {
            if (!message) return;
            stateObj.kdeSlotTone = tone === "ok" ? "ok" : (tone === "warn" ? "error" : "info");
            stateObj.kdeText = message;
            stateObj.kdeSlotOpen = true;
            statusHideTimer.restart();
        }
    }

    Connections {
        target: MouseEmuService
        function onConfigChanged() {
            if (!stateObj._applyingExternalState) stateObj.saveSettings();
        }
    }

    Connections {
        target: DragWindowService
        function onConfigChanged() {
            if (!stateObj._applyingExternalState) stateObj.saveSettings();
        }
    }

    Connections {
        target: CompositorService
        function onPrimaryScreenNameChanged() {
            if (!stateObj._applyingExternalState) {
                stateObj.activeScreen = stateObj.primaryScreen;
                stateObj.saveSettings();
            }
        }
    }

    Connections {
        target: RemoteDesktopService
        function onConfigChanged() {
            if (!stateObj._applyingExternalState) stateObj.saveSettings();
        }
    }

    // Compositor GlobalShortcuts are hosted inside HyprlandBackend when running on Hyprland.

    // Multi-Monitor Dynamic Island Instances
    Timer {
        interval: 15000
        running: !stateObj.blatantUiSuspended
        repeat: true
        triggeredOnStart: true
        onTriggered: stateObj.clockText = Qt.formatTime(new Date(), "hh:mm")
    }

    Variants {
        model: stateObj.blatantUiSuspended ? [] : Quickshell.screens
        DynamicIsland {
            shellState: stateObj
        }
    }

    // Anchored Popover Host (Launcher / Dashboard / Search Results / Notification Toast)
    Loader {
        id: popoverHostLoader
        active: !stateObj.blatantUiSuspended
        sourceComponent: PopoverHost {
            shellState: stateObj
        }
    }

    // Reusable Monochrome Modal Overlay (lazy-loaded on first use)
    Loader {
        id: modalOverlayLoader
        active: false
        function open() {
            if (stateObj.blatantUiSuspended) return;
            active = true;
            if (source.toString() === "") setSource("components/ModalOverlay.qml", { shellState: stateObj });
        }
        Component.onCompleted: {
            if (stateObj.modalKind !== "" || ModuleApi.confirmOpen || BackupService.authPromptOpen || StorageService.authPromptOpen || SoftwareService.authPromptOpen) {
                open();
            }
        }
    }

    Connections {
        target: ModuleApi
        function onConfirmOpenChanged() {
            if (ModuleApi.confirmOpen) modalOverlayLoader.open();
        }
    }

    Connections {
        target: BackupService
        function onAuthPromptOpenChanged() {
            if (BackupService.authPromptOpen && stateObj.islandApp !== "settings") modalOverlayLoader.open();
        }
    }

    Connections {
        target: StorageService
        function onAuthPromptOpenChanged() {
            if (StorageService.authPromptOpen && stateObj.islandApp !== "settings") modalOverlayLoader.open();
        }
    }

    Connections {
        target: SoftwareService
        function onAuthPromptOpenChanged() {
            if (SoftwareService.authPromptOpen && stateObj.islandApp !== "software") modalOverlayLoader.open();
        }
    }

    // Independent Floating Windows for Detached Apps (instantiated per detached appKind)
    ListModel {
        id: detachedAppsModel
    }

    Instantiator {
        id: detachedAppsInstantiator
        active: !stateObj.blatantUiSuspended
        model: detachedAppsModel
        delegate: DetachedAppWindow {
            shellState: stateObj
        }
    }

    Connections {
        target: stateObj
        function onModalKindChanged() { if (stateObj.modalKind !== "") modalOverlayLoader.open(); }
    }

    Connections {
        target: LockService
        function onLockedChanged() {
            if (LockService.locked) {
                lockScreenLoader.open();
                stateObj.closePopovers();
                stateObj.collapseIslandApp();
                stateObj.closeModal();
            }
        }
        function onTransitionVisibleChanged() {
            if (LockService.transitionVisible) lockScreenLoader.open();
        }
        function onEffectPresetChanged() { if (!stateObj._applyingExternalState) stateObj.saveSettings(); }
        function onAmbientSoundChanged() { if (!stateObj._applyingExternalState) stateObj.saveSettings(); }
        function onSilentModeChanged() { if (!stateObj._applyingExternalState) stateObj.saveSettings(); }
        function onSfxEnabledChanged() { if (!stateObj._applyingExternalState) stateObj.saveSettings(); }
        function onShowNotificationsChanged() { if (!stateObj._applyingExternalState) stateObj.saveSettings(); }
        function onHideNotifContentChanged() { if (!stateObj._applyingExternalState) stateObj.saveSettings(); }
        function onShowMediaChanged() { if (!stateObj._applyingExternalState) stateObj.saveSettings(); }
        function onShowSystemAlertsChanged() { if (!stateObj._applyingExternalState) stateObj.saveSettings(); }
        function onEffectIntensityChanged() { if (!stateObj._applyingExternalState) stateObj.saveSettings(); }
        function onAmbientVolumeChanged() { if (!stateObj._applyingExternalState) stateObj.saveSettings(); }
        function onDimOpacityChanged() { if (!stateObj._applyingExternalState) stateObj.saveSettings(); }
    }

    Connections {
        target: CursorService
        function onStyleChanged() { if (!stateObj._applyingExternalState) stateObj.saveSettings(); }
        function onSizeChanged() { if (!stateObj._applyingExternalState) stateObj.saveSettings(); }
        function onColorModeChanged() { if (!stateObj._applyingExternalState) stateObj.saveSettings(); }
        function onFixedColorChanged() { if (!stateObj._applyingExternalState) stateObj.saveSettings(); }
        function onMotionBlurChanged() { if (!stateObj._applyingExternalState) stateObj.saveSettings(); }
        function onMotionBlurStrengthChanged() { if (!stateObj._applyingExternalState) stateObj.saveSettings(); }
        function onMotionBlurThresholdChanged() { if (!stateObj._applyingExternalState) stateObj.saveSettings(); }
    }

    Connections {
        target: SoundService
        function onEnabledChanged() { if (!stateObj._applyingExternalState) stateObj.saveSettings(); }
        function onVolumeChanged() { if (!stateObj._applyingExternalState) stateObj.saveSettings(); }
    }

    // Cursor Overlay: Motion Blur + Auto-Detected Osu Tablet Pen Cursor (lazy-loaded & click-through)
    Timer {
        id: penOverlayReleaseTimer
        interval: 260
        repeat: false
        onTriggered: cursorOverlayLoader.penOverlayKeepAlive = false
    }
    Connections {
        target: CursorService
        function onPenCursorActiveChanged() {
            if (CursorService.penCursorActive) {
                penOverlayReleaseTimer.stop();
                cursorOverlayLoader.penOverlayKeepAlive = true;
            } else if (cursorOverlayLoader.penOverlayKeepAlive) {
                penOverlayReleaseTimer.restart();
            }
        }
    }
    Loader {
        id: cursorOverlayLoader
        property bool penOverlayKeepAlive: CursorService.penCursorActive
        active: ((CursorService.motionBlur && !Theme.reduceMotion) || CursorService.penCursorActive || penOverlayKeepAlive) && CompositorService.caps.cursorMotionBlur && !LockService.locked && !stateObj.blatantUiSuspended
        source: "components/CursorMotionOverlay.qml"
    }

    // Native Wayland Session Lock (lazy-loaded on first lock)
    Loader {
        id: lockScreenLoader
        active: false
        function open() {
            active = true;
            if (source.toString() === "") {
                setSource("components/LockScreen.qml", {
                    shellState: stateObj,
                    wallpaperPath: bgLayer.currentWallpaperPreviewUrl || bgLayer.currentWallpaperPath
                });
            }
        }
        Component.onCompleted: if (LockService.locked || LockService.transitionVisible) open()
    }
    Binding {
        target: lockScreenLoader.item
        property: "wallpaperPath"
        value: bgLayer.currentWallpaperPreviewUrl || bgLayer.currentWallpaperPath
        when: lockScreenLoader.status === Loader.Ready
    }

    // Persistent Reloadable Fullscreen Transition Curtain (Reload / Logout / Restart / Shutdown)
    // Kept always-mapped with 0x0 click-through mask when idle so Wayland surface survives soft reload with zero blink
    Variants {
        reloadableId: "paithoshTransitionVariants"
        model: Quickshell.screens
        SessionTransitionOverlay {
            shellState: stateObj
        }
    }

    // Dynamic Module Service Host (hot-load/hot-unload installed Paithosh module daemons)
    Instantiator {
        id: moduleServiceHost
        model: ModuleService.serviceModel
        delegate: Loader {
            readonly property string modId: model ? model.moduleId : ""
            readonly property string modDir: model ? model.installDir : ""
            readonly property string modUrl: model ? model.serviceUrl : ""
            active: modUrl !== ""
            function syncService() {
                if (active && modUrl !== "" && source.toString() !== modUrl) {
                    setSource(modUrl, {
                        api: ModuleApi,
                        moduleId: modId,
                        moduleDir: modDir
                    });
                }
            }
            Component.onCompleted: syncService()
            onModUrlChanged: syncService()
            onLoaded: {
                if (item && modId !== "") {
                    ModuleService.registerServiceInstance(modId, item);
                }
            }
            onStatusChanged: {
                if (modId === "") return;
                if (status === Loader.Error) {
                    ModuleService.setServiceError(modId, "Module service failed to load");
                } else if (status === Loader.Ready) {
                    ModuleService.setServiceError(modId, "");
                }
            }
            Component.onDestruction: {
                if (modId !== "") ModuleService.unregisterServiceInstance(modId);
                if (source.toString() !== "") source = "";
            }
        }
    }

    // IPC API for Hyprland keybindings & KDE preview verification
    IpcHandler {
        target: "paithosh"

        function lock(): void {
            LockService.lock();
        }

        function openVirtualDisplayModal(width: int, height: int, refreshRate: int): void {
            const outName = RemoteDesktopService.virtualOutput || "PAITHOSH-VIRTUAL";
            stateObj.openNewDisplayModal({
                name: outName,
                description: "Virtual Display (Mirror)",
                make: "",
                model: "",
                serial: "",
                profileKey: outName,
                isVirtual: true,
                width: width > 0 ? width : 1920,
                height: height > 0 ? height : 1080,
                refreshRate: refreshRate > 0 ? refreshRate : 60,
                availableModes: []
            });
        }

        function listWindows(): string {
            return JSON.stringify(CompositorService.toplevelsList());
        }

        function focusWindow(id: string): void {
            CompositorService.focusWindow(id);
        }

        function setBlatantUiSuspended(suspended: bool): void {
            stateObj.setBlatantUiSuspended(suspended);
        }

        function toggleLauncher(): void {
            stateObj.togglePopover("launcher", CompositorService.focusedScreen());
        }

        function toggleClipboard(): void {
            stateObj.togglePopover("clipboard", CompositorService.focusedScreen());
        }

        function superPressed(): void {
            stateObj.superPressed();
        }

        function superReleased(): void {
            stateObj.superReleased();
        }

        function toggleDashboard(tab: string): void {
            if (tab !== "") stateObj.dashboardTab = tab;
            stateObj.togglePopover("dashboard", CompositorService.focusedScreen());
        }

        function toggleSearch(): void {
            stateObj.togglePopover("search", CompositorService.focusedScreen());
        }

        function toggleCommandPalette(): void {
            if (stateObj.openPopover === "search" && stateObj.searchQuery.startsWith(".")) {
                stateObj.closePopovers();
                return;
            }
            if (stateObj.openPopover !== "search") {
                stateObj.togglePopover("search", CompositorService.focusedScreen());
            }
            stateObj.searchQuery = ".";
        }

        function toggleOverview(): void {
            stateObj.togglePopover("overview", CompositorService.focusedScreen());
        }

        function openSettings(page: string): void {
            stateObj.settingsPage = page !== "" ? page : "home";
            stateObj.openIslandApp("settings", null);
        }

        function openFiles(): void {
            stateObj.openIslandApp("files", null);
        }

        function openFilesAt(dirPath: string, selectPath: string): void {
            const target = String(dirPath || "").trim();
            const sel = String(selectPath || "").trim();
            FileService.pendingSelectPath = sel;
            if (target !== "") {
                FileService.lastPath = target;
                FileService.pendingOpenPath = target;
            }
            stateObj.showIslandApp("files", null);
        }

        function openSoftware(focusId: string): void {
            if (LockService.locked) return;
            ModuleApi.openSoftware(focusId);
        }

        function requestModuleInstall(moduleId: string): void {
            if (LockService.locked) return;
            const id = String(moduleId || "").trim();
            if (id === "") return;
            stateObj.requestSoftwareFocus(id, "install");
        }

        function openModule(id: string): void {
            ModuleApi.openModule(id, null);
        }

        function installModule(id: string): void {
            SoftwareService.installItem("modules", String(id || "").trim(), {}, null);
        }

        function removeModule(id: string): void {
            SoftwareService.removeItem("modules", String(id || "").trim(), {}, null);
        }

        function listModules(): string {
            return JSON.stringify(ModuleService.catalog || []);
        }

        function isModuleReady(id: string): bool {
            const mod = ModuleService.getModule(id);
            if (!mod) return false;
            return !mod.entryService || mod.entryService === "" || ModuleService.getService(mod.id) !== null;
        }

        function setModuleStatus(id: string, text: string, tone: string): void {
            ModuleApi.setStatus(id, {
                text: text,
                tone: tone !== "" ? tone : "info",
                icon: "layers"
            });
        }

        function clearModuleStatus(id: string): void {
            if (id !== "") ModuleApi.clearStatus(id);
            else ModuleApi.clearAllStatuses();
        }

        function openMusic(): void {
            ModuleApi.openModule("music", null);
        }

        function openMusicSettings(tab: string): void {
            if (LockService.locked) return;
            ModuleApi.openModule("music", { section: "settings", settingsTab: tab });
        }

        function openPicker(mode: string): void {
            stateObj.cancelPendingPortalPicker();
            stateObj.resetFilePickerState();
            if (mode === "directory" || mode === "folder") {
                stateObj.pickerMode = "upload";
                stateObj.pickerDirectory = true;
                stateObj.pickerTitle = "Select Folder";
                stateObj.pickerAcceptLabel = "Select Folder";
            } else {
                stateObj.pickerMode = mode === "download" ? "download" : "upload";
            }
            stateObj.pickerRequestId += 1;
            stateObj.showIslandApp("picker", null);
        }

        function nextWallpaper(): void {
            bgLayer.nextWallpaper();
        }

        function setWallpaper(path: string): void {
            bgLayer.setWallpaper(path);
        }

        function setWallpaperColor(enabled: bool, mode: string): void {
            if (mode === "Solid" || mode === "Gradient") stateObj.setWallpaperColorMode(mode);
            stateObj.setWallpaperColorEnabled(enabled);
        }

        function setWallpapersDisabled(disabled: bool): void {
            stateObj.setWallpapersDisabled(disabled);
        }

        function setLiveWallpaperEnabled(enabled: bool): void {
            stateObj.setLiveWallpaperEnabled(enabled);
        }

        function setReduceMotion(enabled: bool): void {
            stateObj.setReduceMotion(enabled);
        }

        function detachApp(appKind: string): void {
            stateObj.detachIslandApp(appKind !== "" ? appKind : stateObj.islandApp);
        }

        function reattachApp(appKind: string): void {
            stateObj.reattachIslandApp(appKind !== "" ? appKind : stateObj.detachedApp);
        }

        function toggleHideBar(): void {
            stateObj.manualHideBar = !stateObj.manualHideBar;
            if (stateObj.manualHideBar) stateObj.closePopovers();
        }

        function openBlackspacePreview(): void {
            stateObj.openBlackspacePreview();
        }

        function setBarPosition(pos: string): void {
            stateObj.barPosition = (pos === "bottom") ? "bottom" : "top";
        }

        function toggleBarPosition(): void {
            stateObj.barPosition = (stateObj.barPosition === "bottom") ? "top" : "bottom";
        }

        function adjustVolume(delta: int): void {
            AudioService.adjustVolume(delta);
        }

        function toggleMute(): void {
            AudioService.toggleMute();
        }

        function adjustBrightness(delta: int): void {
            BrightnessService.adjustBrightness(delta);
        }

        function switchWorkspace(id: int): void {
            stateObj.showWorkspace(id);
        }

        function cycleAlert(): void {
            stateObj.cycleAlert();
        }

        function triggerCharger(): void {
            PowerService.triggerPreviewCharger();
        }

        function triggerKdeDrop(fileName: string): void {
            KdeConnectService.sendFile(fileName);
        }

        function triggerKdeIncoming(filePath: string): void {
            const p = (filePath && filePath.trim() !== "") ? filePath.trim() : ((Quickshell.env("HOME") || "") + "/Downloads");
            NotificationService.kdeIncomingFile("File received", p, true, p, null);
        }

        function notifyRemoteInput(state: string, message: string): void {
            const isStopped = (state === "stopped" || state === "idle");
            stateObj.kdeSlotTone = isStopped ? "ok" : "info";
            stateObj.kdeText = (message && message !== "") ? message : (isStopped ? "Remote Input ended" : "Remote Input active");
            stateObj.kdeSlotOpen = true;
            statusHideTimer.restart();
            if (!isStopped && KdeConnectService.dropSoundEnabled) {
                SoundService.playIconPop();
            }
        }

        function setKdeTransferProgress(state: string, percent: string, message: string): void {
            KdeConnectService.applyExternalTransferProgress(state, parseInt(percent, 10) || 0, message);
        }

        function triggerPackageUpdate(count: int): void {
            PackageService.triggerPreviewUpdates(count);
        }

        function checkPackageUpdates(): void {
            PackageService.checkUpdates(true);
        }

        function triggerSystemBackup(reason: string): void {
            BackupService.createSystemBackup(reason !== "" ? reason : "Pre-update snapshot", !BackupService.useBtrfsSnapshot, null);
        }

        function triggerQuickDataBackup(folderName: string): void {
            if (folderName !== "") BackupService.selectOnlyFolder(folderName);
            BackupService.createDataBackup();
        }

        function triggerNotif(app: string, title: string, body: string): void {
            NotificationService.pushPreviewNotification(app, title, body);
        }

        function notifyStatus(message: string): void {
            stateObj.notifyStatus(message);
        }

        function toggleScreenRecord(): void {
            ScreenRecordService.toggle();
        }

        function toggleMacroClipboard(): void {
            ClipboardService.toggleMacro();
        }

        function toggleMouseEmu(): void {
            MouseEmuService.enabled = !MouseEmuService.enabled;
            const mod = (MouseEmuService.modifier || "ALT").toUpperCase();
            const keys = (MouseEmuService.keyLeft + MouseEmuService.keyDown + MouseEmuService.keyUp + MouseEmuService.keyRight).toUpperCase();
            stateObj.notifyStatus(
                MouseEmuService.enabled ? ("Mouse Emulation ON (" + mod + "+" + keys + ")") : "Mouse Emulation OFF"
            );
        }

        function pasteMacroClipboard(): void {
            ClipboardService.pasteMacro();
        }

        function cancelMacroClipboard(): void {
            ClipboardService.cancelMacro(false);
        }

        function setPreviewFocus(title: string): void {
            CompositorService.previewTitle = title;
        }

        function applyState(stateName: string): void {
            stateObj.closePopovers();
            stateObj.osdOpen = false;
            stateObj.wsSlotOpen = false;
            stateObj.chargeSlotOpen = false;
            stateObj.kdeSlotOpen = false;
            PackageService.dismissStatusEvent();
            ModuleApi.clearAllStatuses();

            const hasFocus = stateName.indexOf("focus") !== -1 || stateName === "all";
            const hasMedia = stateName.indexOf("media") !== -1 || stateName === "all";
            const hasNotif = stateName.indexOf("notif") !== -1 || stateName === "all";

            CompositorService.previewTitle = hasFocus ? "kitty — ~/Projects/paithosh" : "";
            MediaService.previewMediaActive = hasMedia;
            NotificationService.previewNotifActive = hasNotif;
        }

        function openModal(kind: string): void {
            stateObj.openModal(kind);
        }

        function closeModal(): void {
            stateObj.closeModal();
        }

        function reloadShell(mode: string): void {
            const m = (mode || "").toLowerCase();
            stateObj.requestShellReload({
                reloadHyprland: m !== "qml-only",
                hard: m === "hard",
                restartProcess: m === "restart",
                reason: m === "qml-only" ? "Config Reloaded" : "Shell Reloaded"
            });
        }

        function gcShell(): void {
            stateObj.requestShellGc();
        }

        function sessionAction(action: string): void {
            stateObj.requestSessionAction(action, false);
        }

        function moduleEmit(eventName: string, payload: string): void {
            ModuleApi.emit(eventName, payload);
        }

        function runCommand(name: string, argStr: string): string {
            return CommandPaletteService.executeFromCli(name, argStr, stateObj);
        }
    }

    IpcHandler {
        target: "portal"

        function open(resultPath: string, windowsPath: string): void {
            stateObj.openPortalPicker(resultPath, windowsPath);
        }
    }

    IpcHandler {
        target: "picker"

        function openFromPortal(requestPath: string): void {
            stateObj.openFilePickerFromPortal(requestPath);
        }

        function closeFromPortal(): void {
            if (stateObj.islandApp === "picker") {
                stateObj.pickerResultPath = "";
                stateObj.collapseIslandApp();
            }
        }
    }

    IpcHandler {
        target: "appchooser"

        function openFromPortal(requestPath: string): void {
            stateObj.openAppChooserFromPortal(requestPath);
        }

        function updateChoices(payloadPath: string): void {
            stateObj.updateAppChooserFromPortal(payloadPath);
        }

        function closeFromPortal(): void {
            if (stateObj.islandApp === "appchooser") {
                stateObj.appChooserResultPath = "";
                stateObj.collapseIslandApp();
            }
        }

        function focusAndNotify(address: string, message: string): void {
            if (address !== "") CompositorService.focusWindow(address);
            if (message !== "") stateObj.notifyStatus(message);
        }

        function preview(mode: string): void {
            stateObj.openAppChooserPreview(mode);
        }
    }

    // Fast Unix socket IPC for high-frequency repeating keys (volume/brightness)
    SocketServer {
        active: (Quickshell.env("PAITHOSH_VISUAL_TEST") || "") !== "1"
        path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/paithosh-fast-ipc.sock"
        handler: Socket {
            parser: SplitParser {
                onRead: (line) => {
                    const parts = line.trim().split(/\s+/);
                    const cmd = parts[0];
                    const arg = parts.length > 1 ? parseInt(parts[1], 10) : 0;
                    if (cmd === "adjustVolume" && !isNaN(arg)) AudioService.adjustVolume(arg);
                    else if (cmd === "adjustBrightness" && !isNaN(arg)) BrightnessService.adjustBrightness(arg);
                    else if (cmd === "toggleMute") AudioService.toggleMute();
                }
            }
        }
    }

    // Opt-in Visual Test Bridge (0 overhead in production; active only when PAITHOSH_VISUAL_TEST=1)
    Loader {
        id: visualTestBridgeLoader
        active: (Quickshell.env("PAITHOSH_VISUAL_TEST") || "") === "1"
        Component.onCompleted: {
            if (active) {
                setSource("components/VisualTestBridge.qml", {
                    shellState: stateObj,
                    bgLayerRef: bgLayer
                });
            }
        }
    }
}
