import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import ".."
import "../services"

Scope {
    id: bridge

    required property var shellState
    required property var bgLayerRef

    Component.onCompleted: {
        SoundService.enabled = false;
        CompositorService.previewTitle = "";
        bridge.shellState._vtestActive = true;
    }

    property real _sweepPhase: 0.0
    property real _lastSweepX: -1.0
    property real _lastSweepY: -1.0
    property real _penPhase: 0.0
    property bool _dsAppOpen: false
    property string _dsInitialSection: "controls"
    property bool _lastApiConfigOk: false

    Loader {
        id: dsWindowLoader
        active: bridge._dsAppOpen
        sourceComponent: FloatingWindow {
            id: dsWin
            title: "Paithosh Design System & API Test"
            visible: bridge._dsAppOpen
            implicitWidth: 880
            implicitHeight: 560
            minimumSize: Qt.size(720, 460)
            color: Theme.surfaceBg
            onVisibleChanged: if (!visible && bridge._dsAppOpen) bridge._dsAppOpen = false

            Rectangle {
                anchors.fill: parent
                color: Theme.surfaceBg

                Loader {
                    id: dsAppLoader
                    anchors.fill: parent
                    onStatusChanged: {
                        if (status === Loader.Error) {
                            console.warn("[VisualTestBridge] Failed loading DesignSystemTestApp.qml");
                        }
                    }
                    Component.onCompleted: {
                        setSource("file://" + BackendService.repoRoot + "/tests/visual/sandbox/DesignSystemTestApp.qml", {
                            shellState: bridge.shellState,
                            api: ModuleApi
                        });
                    }
                    onLoaded: {
                        if (item && bridge._dsInitialSection !== "") {
                            item.currentSection = bridge._dsInitialSection;
                        }
                    }
                }
            }
            readonly property var appItem: dsAppLoader.item
        }
    }

    Timer {
        id: cursorSweepTimer
        interval: 16
        repeat: true
        onTriggered: {
            const step = 0.075 * Math.max(0.25, Theme.speedMultiplier);
            bridge._sweepPhase += step;
            const scr = Quickshell.screens.length > 0 ? Quickshell.screens[0] : null;
            const sw = scr ? scr.width : 1360;
            const sh = scr ? scr.height : 820;
            const cx = sw * 0.5 + Math.sin(bridge._sweepPhase) * (sw * 0.28);
            const cy = sh * 0.5 + Math.sin(bridge._sweepPhase * 2.0) * (sh * 0.18);
            // Match cursor_daemon.rs px/frame velocity units along the true figure-8 tangent
            const vx = bridge._lastSweepX >= 0 ? (cx - bridge._lastSweepX) : (Math.cos(bridge._sweepPhase) * (sw * 0.28) * step);
            const vy = bridge._lastSweepY >= 0 ? (cy - bridge._lastSweepY) : (Math.cos(bridge._sweepPhase * 2.0) * (sh * 0.18) * 2.0 * step);
            bridge._lastSweepX = cx;
            bridge._lastSweepY = cy;
            CursorService.cursorRefreshHz = 60.0;
            CursorService.cursorPrevVx = CursorService.cursorVx;
            CursorService.cursorPrevVy = CursorService.cursorVy;
            CursorService.cursorX = cx;
            CursorService.cursorY = cy;
            CursorService.cursorVx = vx;
            CursorService.cursorVy = vy;
            CursorService.cursorMoving = true;
            CursorService.cursorSampleSeq += 1;
        }
    }

    Timer {
        id: penPulseTimer
        interval: 24
        repeat: true
        onTriggered: {
            bridge._penPhase += 0.10;
            const scr = Quickshell.screens.length > 0 ? Quickshell.screens[0] : null;
            const sw = scr ? scr.width : 1360;
            const sh = scr ? scr.height : 820;
            CursorService.cursorX = sw * 0.5 + Math.cos(bridge._penPhase * 0.5) * 140.0;
            CursorService.cursorY = sh * 0.5 + Math.sin(bridge._penPhase * 0.5) * 90.0;
            CursorService.penPressure = 0.5 + 0.5 * Math.sin(bridge._penPhase * 1.4);
            CursorService.cursorMoving = true;
            CursorService.cursorSampleSeq += 1;
        }
    }

    Timer {
        id: recTickTimer
        interval: 1000
        repeat: true
        onTriggered: {
            if (ScreenRecordService.phase === "recording") {
                ScreenRecordService.elapsedSeconds += 1;
            }
        }
    }

    function _stopSyntheticTimers() {
        cursorSweepTimer.stop();
        penPulseTimer.stop();
        recTickTimer.stop();
    }

    function _clearPreviewMediaAndNotifs() {
        NotificationService.dismissToast();
        NotificationService.previewNotifActive = false;
        MediaService.previewMediaActive = false;
        MediaService.previewPlaying = true;
        MediaService.previewMixing = false;
        MediaService.previewNextTrackTitle = "";
        MediaService.previewNextTrackArtist = "";
    }

    IpcHandler {
        target: "visualtest"

        // --- Playback & Global Matrix ---
        function setSpeed(rate: real): void {
            Theme.speedMultiplier = Math.max(0.1, Math.min(2.5, rate));
        }

        function setPreset(name: string): void {
            bridge.shellState.selectPreset(name);
        }

        function setBarPosition(pos: string): void {
            bridge.shellState.barPosition = (pos === "bottom") ? "bottom" : "top";
        }

        function setGooey(enabled: bool): void {
            Theme.gooeyEnabled = enabled;
        }

        function setReduceMotion(enabled: bool): void {
            bridge.shellState.setReduceMotion(enabled);
        }

        function setSoundEnabled(enabled: bool): void {
            SoundService.enabled = enabled;
        }

        function setGradients(shellOn: bool, surfaceOn: bool, accentOn: bool, angle: int): void {
            bridge.shellState.setThemeGradients(shellOn, surfaceOn, accentOn);
            bridge.shellState.setThemeGradientAngle(angle);
        }

        function setWallpaperTransition(mode: string): void {
            if (bridge.bgLayerRef) bridge.bgLayerRef.transitionMode = mode;
        }

        function setWallpapersDisabled(disabled: bool): void {
            bridge.shellState.setWallpapersDisabled(disabled);
        }

        function nextWallpaper(): void {
            if (bridge.bgLayerRef) bridge.bgLayerRef.nextWallpaper();
        }

        function setWallpaperColor(enabled: bool, mode: string): void {
            if (mode === "Solid" || mode === "Gradient") {
                bridge.shellState.setWallpaperColorMode(mode);
            }
            bridge.shellState.setWallpaperColorEnabled(enabled);
        }

        function setAdaptiveWindowBorder(enabled: bool): void {
            bridge.shellState.setAdaptiveWindowBorder(enabled);
        }

        function setLayout(name: string): void {
            CompositorService.setLayout(name);
        }

        // --- Master Reset ---
        function resetAll(): void {
            bridge._stopSyntheticTimers();
            const st = bridge.shellState;
            st.closePopovers();
            st.collapseIslandApp();
            st.closeDetachedApp();
            st.closeModal();
            bridge._clearPreviewMediaAndNotifs();

            CompositorService.previewTitle = "";
            CompositorService.layoutName = "tiling";
            st.previewAlertMode = 0;
            st.osdOpen = false;
            st.wsSlotOpen = false;
            st.chargeSlotOpen = false;
            st.kdeSlotOpen = false;
            st.inputSlotOpen = false;
            st.manualHideBar = false;
            st.superPeekBar = false;
            st.superHeld = false;
            st.detachedDragNearIsland = false;
            st.detachedWindowDragging = false;
            st.detachedDraggingApp = "";
            st.searchQuery = "";
            st.settingsSpotlight = "";
            st.reloadPhase = "idle";
            st.sessionPhase = "idle";
            st.gcLastSummary = "";
            st.gcLastFreedMb = 0;

            PackageService.dismissStatusEvent();
            PackageService.triggerPreviewUpdates(0);
            VpnProxyService.setTailscalePreview("off");
            AudioService.setNormalizePreview(true, false, -10, "");

            BackupService.backingUpSystem = false;
            BackupService.backingUpData = false;
            BackupService.backupProgress = 0;
            BackupService.statusText = "";

            ScreenRecordService.phase = "idle";
            ScreenRecordService.elapsedSeconds = 0;

            ClipboardService.macroPhase = "idle";
            ClipboardService.macroCount = 0;

            VpnProxyService.activeTunnel = "";

            NetworkService.previewActive = false;
            NetworkService.previewWifiEnabled = true;
            NetworkService.previewDevice = "wlp2s0";
            NetworkService.previewNetworks = [];

            ModuleApi.clearAllStatuses();
            ModuleApi.clearAllProgress();
            ModuleApi.cancelConfirm();
            bridge._dsAppOpen = false;
            ModuleApi.clearSplitPill("vtest");
            ModuleApi.clearSplitPill("tasks");
            ModuleApi.clearSplitPill("automation");

            CursorService.penCursorActive = false;
            CursorService.cursorMoving = false;
            CursorService.motionBlur = false;

            if (LockService.locked || LockService.transitionVisible) {
                LockService.triggerPreviewUnlock();
            }

            const visSvc = ModuleService.getService("visualizer");
            if (visSvc && typeof visSvc.previewActive !== "undefined") {
                visSvc.previewActive = false;
            }

            const trSvc = ModuleService.getService("translator");
            if (trSvc && typeof trSvc.setPreviewState === "function") {
                trSvc.setPreviewState(false, "oneshot");
            }
        }

        // --- Dynamic Island Geometry, Visibility & Slots ---
        function setIslandCornerRadius(label: string): void {
            bridge.shellState.islandCornerRadius = label;
        }

        function setTopEdgeOffset(enabled: bool): void {
            bridge.shellState.topEdgeOffset = enabled;
        }

        function setReserveSpace(enabled: bool): void {
            bridge.shellState.reserveIslandSpace = enabled;
        }

        function setDodgeCursor(enabled: bool): void {
            bridge.shellState.dodgeCursor = enabled;
        }

        function setAutoHideOnOverlap(enabled: bool): void {
            bridge.shellState.autoHideOnOverlap = enabled;
        }

        function setHideBarFullscreen(enabled: bool): void {
            bridge.shellState.hideBarFullscreen = enabled;
        }

        function setManualHideBar(hidden: bool): void {
            bridge.shellState.manualHideBar = hidden;
        }

        function setSuperPeek(held: bool, peek: bool): void {
            bridge.shellState.superHeld = held;
            bridge.shellState.superPeekBar = peek;
        }

        function setFocusTitle(title: string): void {
            CompositorService.previewTitle = title;
        }

        function setMediaPreview(active: bool, playing: bool): void {
            MediaService.previewMediaActive = active;
            MediaService.previewPlaying = playing;
        }

        function setMediaMixPreview(mixing: bool, nextTitle: string, nextArtist: string): void {
            MediaService.previewMixing = mixing;
            MediaService.previewNextTrackTitle = nextTitle;
            MediaService.previewNextTrackArtist = nextArtist;
        }

        function setNotifBadge(active: bool): void {
            NotificationService.previewNotifActive = active;
        }

        function pushToast(app: string, title: string, body: string): void {
            NotificationService.pushPreviewNotification(app, title, body);
        }

        function clearToast(): void {
            NotificationService.dismissToast();
        }

        function showOsd(kind: string, value: int): void {
            bridge.shellState.showOsd(kind, value);
        }

        function showInputIndicator(kind: string, label: string, badge: string, active: bool): void {
            bridge.shellState.showInputIndicator(kind, label, badge, active);
        }

        function showWorkspace(id: int): void {
            bridge.shellState.showWorkspace(id);
        }

        function switchWorkspace(id: int): void {
            CompositorService.switchWorkspace(id);
            bridge.shellState.showWorkspace(id);
        }

        function toggleActiveFullscreen(): void {
            let tl = ToplevelManager.activeToplevel;
            if (!tl && ToplevelManager.toplevels && ToplevelManager.toplevels.values && ToplevelManager.toplevels.values.length > 0) {
                tl = ToplevelManager.toplevels.values[0];
            }
            if (tl && typeof tl.fullscreen === "boolean") {
                tl.fullscreen = !tl.fullscreen;
            }
        }

        function getCompositorState(): string {
            return JSON.stringify({
                compositorId: CompositorService.compositorId,
                compositorLabel: CompositorService.compositorLabel,
                isHyprland: CompositorService.isHyprland,
                isWlroots: CompositorService.isWlroots,
                caps: CompositorService.caps,
                activeWorkspaceId: CompositorService.workspaceIdFor(CompositorService.focusedScreen()),
                windowCount: CompositorService.toplevelsList().length
            });
        }

        function triggerCharger(): void {
            PowerService.triggerPreviewCharger();
        }

        function triggerKdeDrop(fileName: string): void {
            KdeConnectService.sendFile(fileName);
        }

        function triggerKdeIncoming(filePath: string): void {
            const p = (filePath && filePath !== "") ? filePath : ((Quickshell.env("HOME") || "/tmp") + "/Downloads/demo.png");
            NotificationService.kdeIncomingFile("File received", p, true, p, null);
        }

        function setKdeProgress(state: string, pct: int, msg: string): void {
            KdeConnectService.applyExternalTransferProgress(state, pct, msg);
        }

        function setKdeStatus(active: bool, tone: string, msg: string): void {
            bridge.shellState.kdeSlotTone = tone || "ok";
            bridge.shellState.kdeText = msg;
            bridge.shellState.kdeSlotOpen = active;
        }

        function showReloadResult(ok: bool, msg: string): void {
            bridge.shellState.showReloadResult(ok, msg);
        }

        function notifyStatus(msg: string): void {
            bridge.shellState.notifyStatus(msg);
        }

        function setBackupPreview(active: bool, kind: string, pct: int, msg: string): void {
            BackupService.backingUpSystem = active && (kind === "system");
            BackupService.backingUpData = active && (kind !== "system");
            BackupService.backupProgress = pct;
            BackupService.statusText = msg || "";
        }

        function setPackageUpdates(count: int): void {
            PackageService.triggerPreviewUpdates(count);
        }

        function setPackageStatusEvent(msg: string, kind: string, open: bool): void {
            if (open) PackageService.triggerStatusEvent(msg, kind || "info", false);
            else PackageService.dismissStatusEvent();
        }

        function setScreenRecordPreview(phase: string, seconds: int): void {
            ScreenRecordService.phase = phase || "idle";
            ScreenRecordService.elapsedSeconds = seconds;
            if (phase === "recording") recTickTimer.restart();
            else recTickTimer.stop();
        }

        function setVpnPreview(tunnelName: string): void {
            VpnProxyService.activeTunnel = tunnelName || "";
        }

        function setModuleStatus(id: string, text: string, tone: string, progress: real): void {
            if (!text || text === "") {
                ModuleApi.clearStatus(id);
            } else {
                ModuleApi.setStatus(id, {
                    icon: "layers",
                    text: text,
                    tone: tone || "info",
                    progress: progress,
                    autoHideMs: 0
                });
            }
        }

        function setMacroPreview(phase: string, count: int): void {
            ClipboardService.macroPhase = phase || "idle";
            ClipboardService.macroCount = count;
        }

        function setAlertMode(mode: int): void {
            bridge.shellState.previewAlertMode = mode;
        }

        function setModSplitPreview(id: string, icon: string, text: string, tone: string, actionIcon: string): void {
            if (!text || text === "") {
                ModuleApi.clearSplitPill(id);
            } else {
                ModuleApi.setSplitPill(id, {
                    icon: icon || "layers",
                    text: text,
                    tone: tone || "accent",
                    actionIcon: actionIcon || ""
                });
            }
        }

        // --- Popovers, Apps, Settings & Files ---
        function openPopover(kind: string): void {
            Qt.callLater(function() {
                if (!kind || kind === "") {
                    bridge.shellState.closePopovers();
                    return;
                }
                if (bridge.shellState.openPopover !== kind) {
                    bridge.shellState.togglePopover(kind, null);
                }
            });
        }

        function setSearchQuery(q: string): void {
            bridge.shellState.searchQuery = q || "";
        }

        function setDashboardTab(tab: string): void {
            Qt.callLater(function() {
                bridge.shellState.dashboardTab = tab || "mission";
                if (bridge.shellState.openPopover !== "dashboard") {
                    bridge.shellState.togglePopover("dashboard", null);
                }
            });
        }

        function seedClipboardDemo(): void {
            ClipboardService.entries = [
                { id: "101", raw: "101\thttps://github.com/paithon5959/paithosh", preview: "https://github.com/paithon5959/paithosh", kind: "link", isImage: false, pinned: true },
                { id: "102", raw: "102\tqs ipc --pid $PVT_SHELL_PID call visualtest resetAll", preview: "qs ipc --pid $PVT_SHELL_PID call visualtest resetAll", kind: "text", isImage: false, pinned: false },
                { id: "103", raw: "103\t{\"themePreset\":\"Nord Frost\",\"gooeyEnabled\":true}", preview: "{\"themePreset\":\"Nord Frost\",\"gooeyEnabled\":true}", kind: "text", isImage: false, pinned: false },
                { id: "104", raw: "104\t~/Pictures/01-midnight-nord.png", preview: "~/Pictures/01-midnight-nord.png", kind: "file", isImage: false, pinned: false },
                { id: "105", raw: "105\tMonochrome Liquid Island & Concentric Restraint — strict text containment test string", preview: "Monochrome Liquid Island & Concentric Restraint — strict text containment test string", kind: "text", isImage: false, pinned: false }
            ];
            ClipboardService.rebuildSorted();
        }

        function openSettingsPage(page: string, spotlight: string): void {
            Qt.callLater(function() {
                bridge.shellState.settingsPage = (page && page !== "") ? page : "home";
                bridge.shellState.settingsSpotlight = spotlight || "";
                bridge.shellState.showIslandApp("settings", null);
            });
        }

        function openIslandApp(kind: string): void {
            Qt.callLater(function() {
                if (!kind || kind === "") bridge.shellState.collapseIslandApp();
                else bridge.shellState.showIslandApp(kind, null);
            });
        }

        function openWeather(): void {
            Qt.callLater(function() { bridge.shellState.showIslandApp("weather", null); });
        }

        function openPortal(tab: string): void {
            Qt.callLater(function() {
                bridge.shellState.portalInitialTab = (tab && tab !== "") ? tab : "display";
                bridge.shellState.openPortalPicker("", "");
            });
        }

        function openPicker(mode: string): void {
            Qt.callLater(function() {
                bridge.shellState.cancelPendingPortalPicker();
                bridge.shellState.resetFilePickerState();
                if (mode === "directory" || mode === "folder") {
                    bridge.shellState.pickerMode = "upload";
                    bridge.shellState.pickerDirectory = true;
                    bridge.shellState.pickerTitle = "Select Folder";
                    bridge.shellState.pickerAcceptLabel = "Select Folder";
                } else {
                    bridge.shellState.pickerMode = (mode === "download") ? "download" : "upload";
                }
                bridge.shellState.pickerRequestId += 1;
                bridge.shellState.showIslandApp("picker", null);
            });
        }

        function openAppChooser(mode: string): void {
            Qt.callLater(function() { bridge.shellState.openAppChooserPreview(mode || "multi"); });
        }

        function detachApp(kind: string): void {
            Qt.callLater(function() { bridge.shellState.detachIslandApp((kind && kind !== "") ? kind : bridge.shellState.islandApp); });
        }

        function setDetachedDragNear(near: bool): void {
            bridge.shellState.detachedDragNearIsland = near;
        }

        function reattachApp(kind: string): void {
            Qt.callLater(function() { bridge.shellState.reattachIslandApp((kind && kind !== "") ? kind : bridge.shellState.detachedApp); });
        }

        function openModal(kind: string): void {
            Qt.callLater(function() {
                if (!kind || kind === "") bridge.shellState.closeModal();
                else bridge.shellState.openModal(kind);
            });
        }

        function openNewDisplayModal(outputName: string, isVirtual: bool): void {
            Qt.callLater(function() {
                const name = (outputName && outputName !== "") ? outputName : (isVirtual ? "PAITHOSH-VIRTUAL" : "HDMI-A-1");
                bridge.shellState.openNewDisplayModal({
                    name: name,
                    description: isVirtual ? "Remote Desktop Virtual Output" : "Dell U2723QE",
                    make: isVirtual ? "" : "Dell",
                    model: isVirtual ? "" : "U2723QE",
                    serial: isVirtual ? "" : "VT-001",
                    profileKey: isVirtual ? name : "Dell:U2723QE:VT-001",
                    isVirtual: Boolean(isVirtual),
                    width: isVirtual ? 1920 : 2560,
                    height: isVirtual ? 1080 : 1440,
                    refreshRate: isVirtual ? 60 : 144,
                    availableModes: isVirtual ? [] : [
                        "3840x2160@60.00Hz",
                        "2560x1440@144.00Hz",
                        "2560x1440@120.00Hz",
                        "2560x1440@60.00Hz",
                        "1920x1080@144.00Hz",
                        "1920x1080@60.00Hz"
                    ]
                });
            });
        }

        // --- LockScreen, SessionTransition, Cursor & Modules ---
        function lockPreview(preset: string, intensity: int, dim: int): void {
            LockService.silentMode = true;
            LockService.effectPreset = preset || "none";
            LockService.effectIntensity = Math.max(50, Math.min(150, intensity || 100));
            LockService.dimOpacity = Math.max(15, Math.min(75, dim || 36));
            LockService.lock("");
        }

        function lockSetEffect(preset: string, intensity: int, dim: int): void {
            LockService.effectPreset = preset || "none";
            LockService.effectIntensity = Math.max(50, Math.min(150, intensity || 100));
            LockService.dimOpacity = Math.max(15, Math.min(75, dim || 36));
        }

        function lockSetWidgets(notifs: bool, hideContent: bool, media: bool, alerts: bool): void {
            LockService.showNotifications = notifs;
            LockService.hideNotifContent = hideContent;
            LockService.showMedia = media;
            LockService.showSystemAlerts = alerts;
        }

        function lockTriggerError(): void {
            LockService.triggerPreviewError();
        }

        function lockForceUnlock(): void {
            LockService.triggerPreviewUnlock();
        }

        function sessionTransitionPreview(kind: string, phase: string): void {
            if (kind === "power") {
                bridge.shellState.sessionPhase = phase || "idle";
                bridge.shellState.reloadPhase = "idle";
            } else {
                bridge.shellState.reloadPhase = phase || "idle";
                bridge.shellState.sessionPhase = "idle";
            }
        }

        function cursorPreview(mode: string, strength: real, threshold: int): void {
            cursorSweepTimer.stop();
            penPulseTimer.stop();
            if (mode === "motion-blur") {
                bridge._sweepPhase = 0.0;
                bridge._lastSweepX = -1.0;
                bridge._lastSweepY = -1.0;
                CursorService.penCursorActive = false;
                CursorService.motionBlur = true;
                CursorService.motionBlurStrength = Math.max(0.3, Math.min(1.0, strength || 0.75));
                CursorService.motionBlurThreshold = Math.max(0, Math.min(2400, threshold || 100));
                cursorSweepTimer.start();
            } else if (mode === "pen") {
                CursorService.motionBlur = false;
                CursorService.penCursorActive = true;
                penPulseTimer.start();
            } else {
                CursorService.penCursorActive = false;
                CursorService.cursorMoving = false;
                CursorService.motionBlur = false;
            }
        }

        function openModule(id: string, paramsJson: string): void {
            Qt.callLater(function() {
                let params = null;
                if (paramsJson && paramsJson !== "") {
                    try {
                        params = JSON.parse(paramsJson);
                    } catch (e) {
                        params = null;
                    }
                }
                ModuleApi.openModule(id, params);
            });
        }

        function visualizerPreview(active: bool, preset: string, barCount: int, logoScale: real, opacity: real, visibleMode: string): void {
            const vis = ModuleService.getService("visualizer");
            if (!vis) return;
            if (preset && preset !== "") vis.preset = preset;
            if (barCount > 0) vis.barCount = barCount;
            if (logoScale > 0) vis.logoScale = logoScale;
            if (opacity >= 0) vis.backdropOpacity = opacity;
            if (visibleMode && visibleMode !== "") vis.visibleMode = visibleMode;
            vis.previewActive = active;
        }

        function tasksAlarmPreview(active: bool): void {
            if (active) {
                ModuleApi.setSplitPill("tasks", {
                    icon: "bell",
                    text: "Review animations • 09:30",
                    tone: "warn",
                    actionIcon: "check"
                });
            } else {
                ModuleApi.clearSplitPill("tasks");
            }
        }

        function downloadsPreview(active: bool): void {
            ModuleApi.emit("module:downloads:preview", { active: Boolean(active) });
        }

        function filesAction(action: string, arg: string): void {
            Qt.callLater(function() {
                const fv = bridge.shellState._vtestFilesView;
                if (fv) fv.vtestAction(action, arg);
            });
        }

        function setWifiPreview(active: bool, enabled: bool, device: string): void {
            NetworkService.previewActive = active;
            NetworkService.previewWifiEnabled = enabled;
            if (device && device !== "") NetworkService.previewDevice = device;
            NetworkService.previewNetworks = (active && enabled) ? [
                { ssid: "Paithosh-5G", signal: 92, security: "WPA2", band: "5 GHz", inUse: true },
                { ssid: "Studio-Guest", signal: 68, security: "WPA2", band: "2.4 GHz", inUse: false },
                { ssid: "Coffee-Open", signal: 44, security: "", band: "2.4 GHz", inUse: false }
            ] : [];
            NetworkService.previewSavedNetworks = active ? [
                { name: "Paithosh-5G", uuid: "prev-1", autoconnect: true },
                { name: "Studio-Guest", uuid: "prev-2", autoconnect: true },
                { name: "Home-Mesh", uuid: "prev-3", autoconnect: false }
            ] : [];
        }

        function openDesignSystemTest(section: string): void {
            bridge._dsInitialSection = section || "controls";
            bridge._dsAppOpen = true;
            Qt.callLater(function() {
                if (dsWindowLoader.item && dsWindowLoader.item.appItem && section) {
                    dsWindowLoader.item.appItem.currentSection = section;
                }
            });
        }

        function closeDesignSystemTest(): void {
            bridge._dsAppOpen = false;
        }

        function dsappAction(action: string, arg: string): void {
            Qt.callLater(function() {
                if (dsWindowLoader.item && dsWindowLoader.item.appItem) {
                    dsWindowLoader.item.appItem.vtestAction(action, arg);
                }
            });
        }

        function setModuleProgress(id: string, text: string, pct: real, tone: string): void {
            ModuleApi.setProgress(id || "vtest", {
                text: text || "Syncing...",
                icon: "package-update",
                progress: pct,
                tone: tone || "accent"
            });
        }

        function clearModuleProgress(id: string): void {
            if (id && id !== "") ModuleApi.clearProgress(id);
            else ModuleApi.clearAllProgress();
        }

        function triggerModuleConfirm(title: string, body: string, danger: bool): void {
            ModuleApi.confirm({
                title: title || "Confirm Action",
                body: body || "Testing non-destructive confirm overlay.",
                confirmText: "Proceed",
                cancelText: "Cancel",
                danger: Boolean(danger)
            });
        }

        function acceptModuleConfirm(): void {
            ModuleApi.acceptConfirm();
        }

        function cancelModuleConfirm(): void {
            ModuleApi.cancelConfirm();
        }

        function testModuleConfig(id: string, payloadJson: string): void {
            bridge._lastApiConfigOk = false;
            let obj = { vtest: true };
            try {
                if (payloadJson && payloadJson !== "") obj = JSON.parse(payloadJson);
            } catch (e) {}
            ModuleApi.writeConfig(id || "vtest-bridge", obj, function(wOk) {
                if (!wOk) return;
                ModuleApi.readConfig(id || "vtest-bridge", {}, function(loaded, rOk) {
                    bridge._lastApiConfigOk = Boolean(rOk && loaded && loaded.vtest === obj.vtest);
                });
            });
        }

        function setTailscalePreview(mode: string): void {
            VpnProxyService.setTailscalePreview(mode);
        }

        function setNormalizePreview(available: bool, enabled: bool, limitDb: int, errorMsg: string): void {
            AudioService.setNormalizePreview(available, enabled, limitDb, errorMsg || "");
        }

        function triggerShellGc(): void {
            Qt.callLater(function() {
                bridge.shellState.requestShellGc();
            });
        }

        function setTailscaleConnectionMode(mode: string): void {
            VpnProxyService.tailscaleSetConnectionMode(mode);
        }

        function softwarePreviewRemoveModal(moduleId: string, open: bool, showDetails: bool): void {
            Qt.callLater(function() {
                const sv = bridge.shellState._vtestSoftwareView;
                if (sv) sv.vtestPreviewRemoveModal(moduleId, open, showDetails);
            });
        }

        function translatorPreview(enabled: bool, mode: string): void {
            const trSvc = ModuleService.getService("translator");
            if (trSvc && typeof trSvc.setPreviewState === "function") {
                trSvc.setPreviewState(enabled, mode || "oneshot");
            }
        }

        function getState(): string {
            const st = bridge.shellState;
            const fv = st._vtestFilesView ? st._vtestFilesView.vtestState() : null;
            const dsApp = (dsWindowLoader.item && dsWindowLoader.item.appItem) ? dsWindowLoader.item.appItem : null;
            return JSON.stringify({
                islandApp: st.islandApp,
                detachedApp: st.detachedApp,
                detachedApps: st.detachedApps,
                openPopover: st.openPopover,
                modalKind: st.modalKind,
                barPosition: st.barPosition,
                preset: Theme.activePreset,
                speed: Theme.speedMultiplier,
                gooey: Theme.gooeyEnabled,
                reduceMotion: Theme.reduceMotion,
                adaptiveWindowBorder: Theme.adaptiveWindowBorder,
                locked: LockService.locked,
                focusTitle: CompositorService.previewTitle,
                layoutName: CompositorService.layoutName,
                mediaActive: MediaService.active,
                notifBadge: NotificationService.hasUnreadBadge,
                alertMode: st.previewAlertMode,
                wifiEnabled: NetworkService.wifiEnabled,
                wifiDevice: NetworkService.wifiDevice,
                wifiNetworkCount: NetworkService.networks ? NetworkService.networks.length : 0,
                wifiSavedCount: NetworkService.savedNetworks ? NetworkService.savedNetworks.length : 0,
                tsConnected: VpnProxyService.tsConnected,
                tsShieldsUp: VpnProxyService.tsShieldsUp,
                tsSelfIp: VpnProxyService.tsSelfIp,
                tsConnectionMode: VpnProxyService.tsConnectionMode,
                normalizeEnabled: AudioService.normalizeEnabled,
                normalizeLimitDb: AudioService.normalizeLimitDb,
                normalizeAvailable: AudioService.normalizeAvailable,
                normalizeError: AudioService.normalizeError,
                gcRunning: st.gcRunning,
                gcLastSummary: st.gcLastSummary,
                hasModuleProgress: ModuleApi.hasProgress,
                moduleProgressPct: ModuleApi.activeProgress ? ModuleApi.activeProgress.progress : -1,
                moduleProgressTone: ModuleApi.activeProgress ? ModuleApi.activeProgress.tone : "",
                moduleConfirmOpen: ModuleApi.confirmOpen,
                chessServiceMounted: ModuleService.getService("chess") !== null,
                dsAppOpen: bridge._dsAppOpen,
                dsAppConfigOk: dsApp ? dsApp.lastConfigRoundtripOk : bridge._lastApiConfigOk,
                dsAppConfirmResult: dsApp ? dsApp.confirmResult : "",
                filesPath: fv ? fv.filesPath : "",
                filesVirtualMode: fv ? fv.filesVirtualMode : "",
                filesPinnedCount: fv ? fv.filesPinnedCount : 0,
                filesSearch: fv ? fv.filesSearch : "",
                filesSearchFocused: fv ? fv.filesSearchFocused : false,
                filesSelectedCount: fv ? fv.filesSelectedCount : 0,
                filesSelectedIdx: fv ? fv.filesSelectedIdx : -1,
                filesListView: fv ? fv.filesListView : false,
                filesTabCount: fv ? fv.filesTabCount : 0,
                filesCompressOpen: fv ? fv.filesCompressOpen : false,
                filesCompressFormat: fv ? fv.filesCompressFormat : ""
            });
        }
    }
}
