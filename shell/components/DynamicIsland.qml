import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import ".."
import "../services"
import "common"
import "ui" as UI

PanelWindow {
    id: root

    required property var shellState
    property var modelData

    screen: modelData
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    color: "transparent"

    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: (!shellState.hideBarFullscreen && CompositorService.isFullscreenFor(modelData)) ? WlrLayer.Overlay : WlrLayer.Top
    WlrLayershell.namespace: "paithosh-island"
    WlrLayershell.keyboardFocus: (isSearchOnThisScreen || emptyWsPrefixReady) ? WlrKeyboardFocus.Exclusive : (isAppExpandedOnScreen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None)

    // Reserves Wayland layer-shell exclusive zone on the island edge so tiled windows never overlap
    PanelWindow {
        visible: root.shellState.reserveIslandSpace && !root.shellState.dodgeCursor && !root.shellState.autoHideOnOverlap
        screen: root.modelData
        anchors {
            top: !root.isBottom
            bottom: root.isBottom
            left: true
            right: true
        }
        implicitHeight: Theme.topOffsetRest + Theme.islandHeight
        color: "transparent"
        mask: Region {}
        WlrLayershell.layer: WlrLayer.Bottom
        exclusionMode: ExclusionMode.Auto
        WlrLayershell.namespace: "paithosh-island-reserve"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    }

    readonly property bool isBottom: shellState.barPosition === "bottom"
    readonly property bool isPrimaryScreen: shellState.primaryScreen === modelData || (!shellState.primaryScreen && Quickshell.screens.length > 0 && modelData === Quickshell.screens[0])
    readonly property bool isActiveScreen: shellState.activeScreen === modelData
    readonly property bool isPopoverTargetScreen: isActiveScreen || (!shellState.activeScreen && isPrimaryScreen)
    readonly property bool isPopoverOpenOnThisScreen: isActiveScreen && shellState.openPopover !== ""
    readonly property bool isSearchOnThisScreen: isActiveScreen && shellState.openPopover === "search"
    readonly property bool isAppExpandedOnScreen: isActiveScreen && shellState.islandApp !== ""
    property bool emptyWorkspace: false
    readonly property bool emptyWsPrefixReady: isPopoverTargetScreen
        && emptyWorkspace
        && shellState.openPopover === ""
        && !isAppExpandedOnScreen
        && !LockService.locked
        && !shellState.blackspacePreviewOpen

    function refreshEmptyWorkspace() {
        emptyWorkspace = CompositorService.activeWorkspaceWindowCount() === 0;
    }

    Connections {
        target: CompositorService
        function onWindowEvent() { root.refreshEmptyWorkspace(); }
        function onWorkspaceEvent() { root.refreshEmptyWorkspace(); }
        function onOverviewChanged() { root.refreshEmptyWorkspace(); }
    }

    Item {
        id: emptyWsKeyCatcher
        focus: root.emptyWsPrefixReady
        Keys.onPressed: (event) => {
            if (!root.emptyWsPrefixReady) return;
            if (event.modifiers !== Qt.NoModifier) return;
            if (event.key !== Qt.Key_Period && event.key !== Qt.Key_Slash) return;
            const prefix = event.key === Qt.Key_Period ? "." : "/";
            event.accepted = true;
            root.shellState.togglePopover("search", root.modelData);
            root.shellState.searchQuery = prefix;
            searchInput.text = prefix;
            searchFocusTimer.restart();
        }
    }
    readonly property bool hasActivity: anyTransientSlot || isPopoverOpenOnThisScreen || isAppExpandedOnScreen || hasAlert || ScreenRecordService.recording || ClipboardService.macroActive
    property bool isDodged: false
    property bool dodgeUnlocked: false
    readonly property bool dodgeEligible: CompositorService.caps.dodgeCursor && shellState.dodgeCursor && !isPopoverOpenOnThisScreen && !isAppExpandedOnThisScreen && !shellState.superHeld && !dodgeUnlocked && !root.dropHovered
    readonly property bool pointerOverIsland: topEdgeHover.hovered
    readonly property bool suppressSuperDrag: !root.isHidden && root.pointerOverIsland && root.shellState.superHeld
    readonly property bool _attachDropTarget: shellState.detachedDragNearIsland && isActiveScreen
    readonly property bool isHidden: (root.isDodged && !_attachDropTarget) || shellState.blackspacePreviewOpen || ((shellState.manualHideBar || (shellState.hideBarFullscreen && CompositorService.isFullscreenFor(modelData)) || (shellState.autoHideOnOverlap && CompositorService.isOverlappedFor(modelData, shellState.barPosition))) && !root.hovered && !topEdgeHover.hovered && !root.dropHovered && !_attachDropTarget && !hasActivity && !(shellState.superPeekBar && isActiveScreen))
    readonly property bool _animActive: !root.isHidden && stageContainer.opacity > 0.002

    function syncIslandLayoutToState() {
        if (!isPopoverTargetScreen) return;
        shellState.activeIslandHidden = root.isHidden;
        shellState.activeIslandEdgeOffset = stageContainer.animatedEdgeOffset;
    }

    onIsPopoverTargetScreenChanged: syncIslandLayoutToState()
    onIsHiddenChanged: syncIslandLayoutToState()
    Component.onCompleted: {
        syncIslandLayoutToState();
        refreshEmptyWorkspace();
        if (isSearchOnThisScreen) {
            searchInput.text = shellState.searchQuery;
            searchFocusTimer.restart();
        }
    }

    onSuppressSuperDragChanged: {
        if (suppressSuperDrag) {
            dodgeUnlocked = true;
            shellState.superUsedWithIsland = true;
        }
        CompositorService.setIslandDragSuppressedFor(modelData ? modelData.name : "default", suppressSuperDrag);
    }

    Component.onDestruction: {
        CompositorService.setIslandDragSuppressedFor(modelData ? modelData.name : "default", false);
    }

    function _tryWlrootsDragAttach() {
        const target = shellState.detachedDraggingApp || shellState.detachedApp;
        if (!CompositorService.isHyprland && CompositorService.caps.detachedDragReattach
            && shellState.detachedWindowDragging && target !== "") {
            shellState.reattachIslandApp(target);
            return true;
        }
        return false;
    }

    onHoveredChanged: {
        if (hovered) _tryWlrootsDragAttach();
    }

    onPointerOverIslandChanged: {
        if (pointerOverIsland) {
            if (_tryWlrootsDragAttach()) return;
            if (dodgeEligible) {
                isDodged = true;
            } else if (shellState.superHeld) {
                dodgeUnlocked = true;
                shellState.superUsedWithIsland = true;
            }
        } else {
            dodgeUnlocked = false;
            root.hovered = false;
        }
    }

    onDodgeEligibleChanged: {
        if (!dodgeEligible) {
            isDodged = false;
        } else if (pointerOverIsland) {
            isDodged = true;
        }
    }

    readonly property var _activeExpandedModule: {
        void ModuleService.revision;
        return ModuleService.getModule(shellState.islandApp);
    }
    readonly property string attachedTitle: {
        if (shellState.islandApp === "settings") return "Settings (Island)";
        if (shellState.islandApp === "files") return "Files (Island)";
        if (shellState.islandApp === "software") return "Software (Island)";
        if (shellState.islandApp === "picker") {
            if (shellState.pickerDirectory) return "Select Folder (Island)";
            return shellState.pickerMode === "download" ? "Save Location (Island)" : "Upload Location (Island)";
        }
        if (shellState.islandApp === "portal") return "Screen Share (Island)";
        if (shellState.islandApp === "appchooser") return "Choose Application (Island)";
        if (shellState.islandApp === "weather") return "Weather Forecast";
        if (shellState.islandApp === "calendar") return "Calendar";
        if (_activeExpandedModule) return (_activeExpandedModule.name || _activeExpandedModule.id) + " (Island)";
        return "";
    }
    readonly property string activeTitle: isAppExpandedOnScreen ? attachedTitle : CompositorService.activeTitleFor(modelData)
    readonly property bool hasFocus: activeTitle !== ""
    readonly property bool hasNotifBadge: NotificationService.hasUnreadBadge
    readonly property bool hasMedia: MediaService.active && !isAppExpandedOnScreen
    readonly property int currentWs: CompositorService.workspaceIdFor(modelData)
    property var wsIds: [1]
    readonly property var _rawWsIds: CompositorService.workspaceIdsFor(modelData)
    on_RawWsIdsChanged: {
        const next = _rawWsIds;
        if (!wsIds || wsIds.length !== next.length) {
            wsIds = next;
            return;
        }
        for (let i = 0; i < next.length; ++i) {
            if (wsIds[i] !== next[i]) {
                wsIds = next;
                return;
            }
        }
    }

    readonly property int alertMode: {
        if (shellState.previewAlertMode > 0) return shellState.previewAlertMode;
        if (TelemetryService.overheatAlert) return 1;
        if (PowerService.lowBatteryAlert) return 2;
        return 0;
    }
    readonly property bool hasAlert: alertMode > 0 && !isAppExpandedOnScreen
    readonly property bool hasMacro: ClipboardService.macroActive && !isAppExpandedOnScreen
    readonly property bool hasModSplit: ModuleApi.hasSplitPill && !isAppExpandedOnScreen

    // Balanced auto-placement around mainPill: prefer right side first; balance left & right counts
    property string mediaSide: "right"
    property string alertSide: "right"
    property string macroSide: "right"
    property string modSplitSide: "right"

    function _pickBalancedSide(excludeSlot) {
        let leftCount = 0;
        let rightCount = 0;
        if (excludeSlot !== "media" && mediaSlotWrap.bgVisible) {
            if (mediaSide === "left") leftCount++; else rightCount++;
        }
        if (excludeSlot !== "alert" && alertSlotWrap.bgVisible) {
            if (alertSide === "left") leftCount++; else rightCount++;
        }
        if (excludeSlot !== "macro" && macroSlotWrap.bgVisible) {
            if (macroSide === "left") leftCount++; else rightCount++;
        }
        if (excludeSlot !== "modSplit" && modSplitSlotWrap.bgVisible) {
            if (modSplitSide === "left") leftCount++; else rightCount++;
        }
        return (rightCount > leftCount) ? "left" : "right";
    }

    onHasMediaChanged: {
        if (hasMedia) mediaSide = _pickBalancedSide("media");
    }
    onHasAlertChanged: {
        if (hasAlert) alertSide = _pickBalancedSide("alert");
    }
    onHasMacroChanged: {
        if (hasMacro) macroSide = _pickBalancedSide("macro");
    }
    onHasModSplitChanged: {
        if (hasModSplit) modSplitSide = _pickBalancedSide("modSplit");
    }

    readonly property bool anyTransientSlot: isSearchOnThisScreen || shellState.osdOpen || shellState.inputSlotOpen || shellState.wsSlotOpen || shellState.kdeSlotOpen || root.dropHovered || shellState.chargeSlotOpen || shellState.reloadSlotOpen || PackageService.statusEventOpen || PackageService.activeOpText !== "" || BackupService.busy || ModuleApi.hasStatus || ModuleApi.hasProgress

    property bool bootEntered: false
    readonly property bool isReloadExiting: shellState.reloadPhase === "exiting" || shellState.reloadPhase === "committing" || shellState.reloadPhase === "revealing"
    readonly property bool isSessionExiting: shellState.sessionPhase === "fading" || shellState.sessionPhase === "executing"
    readonly property bool isLifecycleExiting: isReloadExiting || isSessionExiting
    readonly property bool isTucked: !bootEntered || isLifecycleExiting
    property bool hovered: false
    property bool _dropHoverIsland: false
    property bool _dropHoverHeader: false
    readonly property bool dropHovered: _dropHoverIsland || _dropHoverHeader

    function extractDropTargets(drop) {
        if (!drop) return [];
        const items = [];
        if (drop.hasUrls && drop.urls && drop.urls.length > 0) {
            for (let i = 0; i < drop.urls.length; ++i) {
                const u = String(drop.urls[i] || "").trim();
                if (u !== "") items.push(u);
            }
        } else if (drop.hasText && drop.text && drop.text.trim() !== "") {
            items.push(String(drop.text));
        }
        return items;
    }
    readonly property bool updateRingActive: PackageService.backingUpBeforeUpdate || PackageService.updating || PackageService._verifyCheckPending || PackageService.shellUpdating || PackageService.buildingCoreBackends || SoftwareService.isBusy
    readonly property bool coreRingActive: KdeConnectService.transferActive || root.updateRingActive
    readonly property bool moduleRingActive: !coreRingActive && ModuleApi.hasProgress
    property real shownOsdVal: shellState.osdValue
    property real shownKdePct: KdeConnectService.transferActive
        ? KdeConnectService.transferProgress
        : (SoftwareService.isBusy
            ? SoftwareService.busyProgress
            : ((PackageService.shellUpdating || PackageService.buildingCoreBackends)
                ? PackageService.shellUpdateProgress
                : (updateRingActive
                    ? PackageService.updateProgress
                    : (ModuleApi.hasProgress ? ModuleApi.activeProgress.progress : 0))))

    Behavior on shownOsdVal {
        NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
    }
    Behavior on shownKdePct {
        NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
    }

    onIsSearchOnThisScreenChanged: {
        if (isSearchOnThisScreen) {
            searchInput.text = shellState.searchQuery;
            searchFocusTimer.restart();
        } else {
            searchInput.focus = false;
        }
    }

    Connections {
        target: root.shellState
        function onSearchQueryChanged() {
            if (root.isSearchOnThisScreen && searchInput.liveText !== root.shellState.searchQuery) {
                if (searchInput.preeditText.length > 0 && typeof Qt !== "undefined" && Qt.inputMethod) {
                    Qt.inputMethod.reset();
                }
                searchInput.text = root.shellState.searchQuery;
                searchInput.cursorPosition = searchInput.text.length;
            }
        }
    }

    Timer {
        id: bootEntranceTimer
        interval: 35
        running: true
        repeat: false
        onTriggered: root.bootEntered = true
    }

    Timer {
        id: searchFocusTimer
        interval: 60
        repeat: false
        onTriggered: {
            searchInput.forceActiveFocus();
            searchInput.cursorPosition = searchInput.text.length;
        }
    }

    property bool _cachedSettings: false
    property bool _cachedFiles: false
    property bool _cachedSoftware: false
    property bool _cachedPicker: false
    property bool _cachedWeather: false
    property bool _cachedCalendar: false
    property string _lastIslandApp: ""
    readonly property string _renderedIslandApp: root.shellState.islandApp !== "" ? root.shellState.islandApp : (appBody.visible ? root._lastIslandApp : "")

    function _markAppCached(appName) {
        if (!Theme.reduceMotion) return;
        if (appName === "settings") _cachedSettings = true;
        else if (appName === "files") _cachedFiles = true;
        else if (appName === "software") _cachedSoftware = true;
        else if (appName === "picker") _cachedPicker = true;
        else if (appName === "weather") _cachedWeather = true;
        else if (appName === "calendar") _cachedCalendar = true;
    }

    Connections {
        target: Theme
        function onReduceMotionChanged() {
            if (!Theme.reduceMotion) {
                root._cachedSettings = false;
                root._cachedFiles = false;
                root._cachedSoftware = false;
                root._cachedPicker = false;
                root._cachedWeather = false;
                root._cachedCalendar = false;
            } else if (root.isAppExpandedOnScreen) {
                root._markAppCached(root.shellState.islandApp);
            }
        }
    }

    Connections {
        target: root.shellState
        function onGcRequested() {
            if (root._renderedIslandApp !== "settings") root._cachedSettings = false;
            if (root._renderedIslandApp !== "files") root._cachedFiles = false;
            if (root._renderedIslandApp !== "software") root._cachedSoftware = false;
            if (root._renderedIslandApp !== "picker") root._cachedPicker = false;
            if (root._renderedIslandApp !== "weather") root._cachedWeather = false;
            if (root._renderedIslandApp !== "calendar") root._cachedCalendar = false;
        }
    }

    function _syncExpandedIslandFocus() {
        const app = root.shellState.islandApp;
        if (app === "settings" && settingsLoader.item) {
            settingsLoader.item.openPage(root.shellState.settingsPage || "home");
            Qt.callLater(() => { if (settingsLoader.item) settingsLoader.item.forceActiveFocus(); });
        } else if (app === "picker" && pickerLoader.item) {
            pickerLoader.item.initFromState();
            Qt.callLater(() => { if (pickerLoader.item) pickerLoader.item.forceActiveFocus(); });
        } else if (app === "appchooser" && appChooserLoader.item) {
            appChooserLoader.item.initFromState();
            Qt.callLater(() => { if (appChooserLoader.item) appChooserLoader.item.forceActiveFocus(); });
        } else if (app === "files" && filesLoader.item) {
            Qt.callLater(() => { if (filesLoader.item) filesLoader.item.forceActiveFocus(); });
        } else if (app === "software" && softwareLoader.item) {
            Qt.callLater(() => { if (softwareLoader.item) softwareLoader.item.forceActiveFocus(); });
        } else if (root._activeExpandedModule && moduleAppLoader.item) {
            Qt.callLater(() => { if (moduleAppLoader.item) moduleAppLoader.item.forceActiveFocus(); });
        } else {
            expandedFocusItem.forceActiveFocus();
        }
    }

    onIsAppExpandedOnScreenChanged: {
        if (isAppExpandedOnScreen) {
            root._dropHoverIsland = false;
            if (shellState.islandApp !== "") _lastIslandApp = shellState.islandApp;
            _markAppCached(shellState.islandApp);
            _syncExpandedIslandFocus();
        } else {
            root._dropHoverHeader = false;
        }
    }

    Connections {
        target: root.shellState
        function onIslandAppChanged() {
            if (root.shellState.islandApp !== "files") root._dropHoverHeader = false;
            if (root.shellState.islandApp !== "") root._lastIslandApp = root.shellState.islandApp;
            if (root.isAppExpandedOnScreen) {
                root._markAppCached(root.shellState.islandApp);
                root._syncExpandedIslandFocus();
            }
        }
    }

    // Transient VPN status slot (shown briefly on connect/disconnect or while busy)
    property bool vpnTransientOpen: false
    property bool _vpnInitialized: false

    function formatVpnLabel(tunnelName) {
        if (!tunnelName) return "VPN Off";
        const parts = tunnelName.split(/[-_]/).filter(p => p.length > 0);
        const prefixes = ["wg", "vpn", "ovpn", "proton"];
        let loc = parts[0] || tunnelName;
        if (parts.length > 1 && prefixes.indexOf(parts[0].toLowerCase()) !== -1) {
            loc = parts[1];
        }
        if (/^[a-zA-Z]{2}$/.test(loc)) {
            loc = loc.toUpperCase();
        }
        return "VPN (" + loc + ")";
    }

    Timer {
        id: vpnStartupGraceTimer
        interval: 1500
        running: true
        repeat: false
        onTriggered: root._vpnInitialized = true
    }

    Timer {
        id: vpnTransientTimer
        interval: 3000
        repeat: false
        onTriggered: root.vpnTransientOpen = false
    }

    Connections {
        target: VpnProxyService
        function onActiveTunnelChanged() {
            if (!root._vpnInitialized) return;
            root.vpnTransientOpen = true;
            vpnTransientTimer.restart();
        }
        function onImportCompleted() {
            if (root.shellState) root.shellState.openSettingsPage("vpn");
            if (settingsLoader.item) {
                settingsLoader.item.openPage("vpn");
            }
            expandedFocusItem.forceActiveFocus();
        }
    }

    Item {
        id: hoverTrigger
        z: 50
        y: root.isBottom ? (parent.height - height) : 0
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.max(contentRow.width + 16, 260)
        height: Math.max(Theme.topOffsetHover, Theme.topOffsetRest) + Theme.islandHeight + 10

        HoverHandler {
            id: topEdgeHover
        }

        DropArea {
            anchors.fill: parent
            enabled: KdeConnectService.dropEnabled && !root.isAppExpandedOnScreen
            onEntered: function(drag) {
                if (!(drag.hasUrls || drag.hasText)) {
                    drag.accepted = false;
                    return;
                }
                root._dropHoverIsland = true;
                drag.accepted = true;
                KdeConnectService.refreshAvailable(null);
            }
            onExited: root._dropHoverIsland = false
            onDropped: function(drop) {
                root._dropHoverIsland = false;
                const items = root.extractDropTargets(drop);
                if (items.length > 0) {
                    drop.accept(Qt.CopyAction);
                    KdeConnectService.handleIslandDrop(items);
                }
            }
        }
    }

    Item {
        id: fullScreenMask
        anchors.fill: parent
    }

    Item {
        id: filesCardMask
        x: Math.round((parent.width - 960) / 2)
        y: root.isBottom ? Math.max(0, parent.height - height) : 0
        width: 960
        height: Math.min(710, parent.height)
    }

    Item {
        id: emptyMask
        width: 0
        height: 0
    }

    Timer {
        id: dodgeCursorPollTimer
        interval: 100
        repeat: true
        running: root.isDodged && CompositorService.caps.dodgeCursor
        onTriggered: {
            if (!dodgeCursorProc.running) dodgeCursorProc.running = true;
        }
    }

    Process {
        id: dodgeCursorProc
        command: ["hyprctl", "cursorpos"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.isDodged) return;
                const raw = (text || "").trim();
                const parts = raw.split(",");
                if (parts.length < 2) return;
                const cx = parseFloat(parts[0].trim());
                const cy = parseFloat(parts[1].trim());
                if (isNaN(cx) || isNaN(cy)) return;
                const mon = CompositorService.monitorBoundsFor(root.modelData);
                const x0 = mon.x + hoverTrigger.x;
                const x1 = x0 + hoverTrigger.width;
                const y0 = root.isBottom ? (mon.y + mon.height - hoverTrigger.height) : mon.y;
                const y1 = y0 + hoverTrigger.height;
                if (cx < x0 || cx > x1 || cy < y0 || cy > y1) {
                    root.isDodged = false;
                }
            }
        }
    }

    mask: Region {
        item: root.isDodged ? emptyMask : (root.isHidden ? hoverTrigger : (root.isAppExpandedOnScreen ? (root.shellState.islandApp === "files" ? filesCardMask : fullScreenMask) : hitbox))
    }

    Item {
        id: expandedFocusItem
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: {
            if (root.isAppExpandedOnScreen) root.shellState.collapseIslandApp();
        }
    }

    Rectangle {
        anchors.fill: parent
        color: (root.isAppExpandedOnScreen && (root.shellState.islandApp === "portal" || root.shellState.islandApp === "appchooser"))
            ? Qt.rgba(0, 0, 0, 0.72)
            : "transparent"

        Behavior on color {
            ColorAnimation { duration: 200; easing.type: Easing.OutCubic }
        }

        MouseArea {
            anchors.fill: parent
            enabled: root.isAppExpandedOnScreen
            onClicked: root.shellState.collapseIslandApp()
        }
    }

    Item {
        id: hitbox
        x: stageContainer.x + Theme.shaderPad - 8
        y: root.isBottom ? Math.min(parent.height - 6, stageContainer.y + Theme.shaderPad - 10) : 0
        width: contentRow.width + 16
        height: root.isBottom
            ? Math.max(6, parent.height - y)
            : Math.max(6, stageContainer.y + Theme.shaderPad + Theme.islandHeight + 10)
    }

    Item {
        id: stageContainer
        anchors.horizontalCenter: parent.horizontalCenter
        Keys.onEscapePressed: (event) => {
            if (root.isAppExpandedOnScreen) {
                root.shellState.collapseIslandApp();
                event.accepted = true;
            }
        }
        property real animatedEdgeOffset: (root.hovered || root.isPopoverOpenOnThisScreen || root.isAppExpandedOnScreen) ? Theme.topOffsetHover : Theme.topOffsetRest
        onAnimatedEdgeOffsetChanged: root.syncIslandLayoutToState()
        property real animatedHideOffset: root.isTucked ? 32 : (root.isHidden ? 26 : 0)
        property real bottomProgress: root.isBottom ? 1.0 : 0.0
        Behavior on animatedEdgeOffset {
            NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
        }
        Behavior on animatedHideOffset {
            NumberAnimation {
                duration: root.isLifecycleExiting ? Math.max(100, Math.round(170 / Math.max(0.5, Theme.speedMultiplier))) : Theme.springMs
                easing.type: root.isLifecycleExiting ? Easing.InCubic : Theme.motionEasing
                easing.overshoot: Theme.reduceMotion ? 0.0 : 1.0
            }
        }
        Behavior on bottomProgress {
            NumberAnimation {
                duration: Math.round(Theme.springMs * 1.1)
                easing.type: Theme.motionEasing
                easing.overshoot: Theme.reduceMotion ? 0.0 : 0.6
            }
        }
        readonly property real topY: animatedEdgeOffset - Theme.shaderPad - animatedHideOffset
        readonly property real bottomY: root.height - height + Theme.shaderPad - animatedEdgeOffset + animatedHideOffset
        y: topY + (bottomY - topY) * bottomProgress
        width: contentRow.width + Theme.shaderPad * 2
        height: mainPill.height + Theme.shaderPad * 2
        opacity: (root.isHidden || root.isTucked) ? 0.0 : 1.0
        scale: Theme.reduceMotion ? 1.0 : (root.isTucked ? 0.76 : (root.isHidden ? 0.65 : 1.0))
        transformOrigin: root.isBottom ? Item.Bottom : Item.Top

        Behavior on opacity {
            NumberAnimation {
                duration: root.isLifecycleExiting ? Math.max(90, Math.round(160 / Math.max(0.5, Theme.speedMultiplier))) : (Theme.reduceMotion ? Theme.smoothMs : 240)
                easing.type: root.isLifecycleExiting ? Easing.InCubic : Easing.OutCubic
            }
        }
        Behavior on scale {
            NumberAnimation {
                duration: root.isLifecycleExiting ? Math.max(100, Math.round(170 / Math.max(0.5, Theme.speedMultiplier))) : Theme.springMs
                easing.type: root.isLifecycleExiting ? Easing.InCubic : Theme.motionEasing
                easing.overshoot: Theme.reduceMotion ? 0.0 : 1.05
            }
        }

        // Liquid Gooey Background Layer (1:1 geometry sync with foreground pills; auto-disabled when app expanded)
        Item {
            id: gooSource
            anchors.fill: parent
            layer.enabled: Theme.effectiveGooey && !root.isAppExpandedOnScreen && root.isPrimaryScreen && !RemoteDesktopService.virtualActive && root._animActive
            layer.effect: ShaderEffect {
                fragmentShader: Qt.resolvedUrl("../assets/shaders/gooey.frag.qsb")
                property size texelSize: Qt.size(1.0 / Math.max(1, gooSource.width), 1.0 / Math.max(1, gooSource.height))
                property real threshold: 0.44
                property real softness: 0.055
                property color pillColor: Theme.pillBg
                property color pillColorMid: Theme.pillBgMid
                property color pillColor2: Theme.pillBg2
                property real angleRad: Theme.gradientAngle * Math.PI / 180.0
                property real gradEnabled: Theme.effectiveShellGradient ? 1.0 : 0.0
                property color borderColor: Theme.borderSubtle
                property real borderWidth: 1.0
            }

            Rectangle {
                id: mainBg
                x: Theme.shaderPad + mainPill.x
                y: Theme.shaderPad
                width: mainPill.width
                height: mainPill.height
                radius: mainPill.radius
                color: Theme.pillBg
                ThemeGradientFill {
                    anchors.fill: parent
                    enabled: Theme.shellGradientEnabled && !gooSource.layer.enabled
                    color1: Theme.pillBg
                    colorMid: Theme.pillBgMid
                    color2: Theme.pillBg2
                    cornerRadius: mainBg.radius
                }
            }

            Rectangle {
                id: mediaBg
                x: Theme.shaderPad + mediaSlotWrap.x + mediaSlotWrap.bgX
                y: Theme.shaderPad + mediaSlotWrap.y + (Theme.islandHeight - height) / 2
                width: mediaSlotWrap.bgWidth
                height: Theme.islandHeight
                radius: Theme.islandRadius
                color: Theme.pillBg
                opacity: mediaSlotWrap.bgOpacity
                visible: mediaSlotWrap.bgVisible && width > 1 && opacity > 0.01
                ThemeGradientFill {
                    anchors.fill: parent
                    enabled: Theme.shellGradientEnabled && !gooSource.layer.enabled
                    color1: Theme.pillBg
                    colorMid: Theme.pillBgMid
                    color2: Theme.pillBg2
                    cornerRadius: mediaBg.radius
                }
            }

            Rectangle {
                id: alertBg
                x: Theme.shaderPad + alertSlotWrap.x + alertSlotWrap.bgX
                y: Theme.shaderPad + alertSlotWrap.y + (Theme.islandHeight - height) / 2
                width: alertSlotWrap.bgWidth
                height: Theme.islandHeight
                radius: Theme.islandRadius
                color: Theme.pillBg
                opacity: alertSlotWrap.bgOpacity
                visible: alertSlotWrap.bgVisible && width > 1 && opacity > 0.01
                ThemeGradientFill {
                    anchors.fill: parent
                    enabled: Theme.shellGradientEnabled && !gooSource.layer.enabled
                    color1: Theme.pillBg
                    colorMid: Theme.pillBgMid
                    color2: Theme.pillBg2
                    cornerRadius: alertBg.radius
                }
            }

            Rectangle {
                id: macroBg
                x: Theme.shaderPad + macroSlotWrap.x + macroSlotWrap.bgX
                y: Theme.shaderPad + macroSlotWrap.y + (Theme.islandHeight - height) / 2
                width: macroSlotWrap.bgWidth
                height: Theme.islandHeight
                radius: Theme.islandRadius
                color: Theme.pillBg
                opacity: macroSlotWrap.bgOpacity
                visible: macroSlotWrap.bgVisible && width > 1 && opacity > 0.01
                ThemeGradientFill {
                    anchors.fill: parent
                    enabled: Theme.shellGradientEnabled && !gooSource.layer.enabled
                    color1: Theme.pillBg
                    colorMid: Theme.pillBgMid
                    color2: Theme.pillBg2
                    cornerRadius: macroBg.radius
                }
            }

            Rectangle {
                id: modSplitBg
                x: Theme.shaderPad + modSplitSlotWrap.x + modSplitSlotWrap.bgX
                y: Theme.shaderPad + modSplitSlotWrap.y + (Theme.islandHeight - height) / 2
                width: modSplitSlotWrap.bgWidth
                height: Theme.islandHeight
                radius: Theme.islandRadius
                color: Theme.pillBg
                opacity: modSplitSlotWrap.bgOpacity
                visible: modSplitSlotWrap.bgVisible && width > 1 && opacity > 0.01
                ThemeGradientFill {
                    anchors.fill: parent
                    enabled: Theme.shellGradientEnabled && !gooSource.layer.enabled
                    color1: Theme.pillBg
                    colorMid: Theme.pillBgMid
                    color2: Theme.pillBg2
                    cornerRadius: modSplitBg.radius
                }
            }
        }

        // Perimeter Progress Ring (unified UI.ProgressIsland for core transfers/updates & ModuleApi.setProgress)
        UI.ProgressIsland {
            id: kdePerimeterProgress
            x: Theme.shaderPad + mainPill.x - pad
            y: Theme.shaderPad + mainPill.y - pad
            width: mainPill.width + pad * 2
            height: mainPill.height + pad * 2
            z: 50
            cornerRadius: mainPill.radius
            active: root.coreRingActive || root.moduleRingActive
            progress: root.shownKdePct
            indeterminate: root.moduleRingActive && Boolean(ModuleApi.activeProgress && ModuleApi.activeProgress.indeterminate)
            tone: {
                if (KdeConnectService.transferActive) return KdeConnectService.sending ? "accent" : "ok";
                if (SoftwareService.isBusy) return "accent";
                if (root.updateRingActive) return "info";
                if (ModuleApi.activeProgress && ModuleApi.activeProgress.tone) return ModuleApi.activeProgress.tone;
                return "accent";
            }
        }

        // Crisp Foreground Content Layer (balanced: secondary pills auto-place right first, then left around mainPill)
        Item {
            id: contentRow
            x: Theme.shaderPad
            y: Theme.shaderPad
            readonly property real leftWidth: (mediaSlotWrap.side === "left" ? mediaSlotWrap.width : 0)
                + (alertSlotWrap.side === "left" ? alertSlotWrap.width : 0)
                + (macroSlotWrap.side === "left" ? macroSlotWrap.width : 0)
                + (modSplitSlotWrap.side === "left" ? modSplitSlotWrap.width : 0)
            readonly property real rightWidth: (mediaSlotWrap.side === "right" ? mediaSlotWrap.width : 0)
                + (alertSlotWrap.side === "right" ? alertSlotWrap.width : 0)
                + (macroSlotWrap.side === "right" ? macroSlotWrap.width : 0)
                + (modSplitSlotWrap.side === "right" ? modSplitSlotWrap.width : 0)
            width: leftWidth + mainPill.width + rightWidth
            height: mainPill.height

            // Main Status Pill (expands smoothly to host Settings / Files / Picker)
            AdaptiveClipRect {
                id: mainPill
                x: contentRow.leftWidth
                z: 2
                // Uses slots' *target* widths so the frame leads the content instead of chasing it
                readonly property real slotsTargetWidth: {
                    let w = 0;
                    const kids = centerSlotsRow.children;
                    for (let i = 0; i < kids.length; ++i) if (kids[i].targetWidth !== undefined) w += kids[i].targetWidth;
                    return w;
                }
                readonly property int compactWidth: Math.max(260, Math.ceil(weatherLabel.implicitWidth + slotsTargetWidth + clockLabel.implicitWidth + 84))
                readonly property int targetAppWidth: {
                    if (root.shellState.islandApp === "weather") return 720;
                    if (root.shellState.islandApp === "calendar") return 480;
                    if (root._activeExpandedModule && root._activeExpandedModule.island && root._activeExpandedModule.island.preferredWidth > 0) {
                        return root._activeExpandedModule.island.preferredWidth;
                    }
                    return 920;
                }
                readonly property int targetAppHeight: {
                    if (root.shellState.islandApp === "weather") return 344;
                    if (root.shellState.islandApp === "calendar") return 420;
                    if (root._activeExpandedModule && root._activeExpandedModule.island && root._activeExpandedModule.island.preferredHeight > 0) {
                        return root._activeExpandedModule.island.preferredHeight;
                    }
                    return 626;
                }
                height: root.isAppExpandedOnScreen ? Math.min(targetAppHeight, root.height - 96) : Theme.islandHeight
                width: root.isAppExpandedOnScreen ? Math.min(targetAppWidth, root.width - 48) : compactWidth
                radius: root.isAppExpandedOnScreen ? 18 : Theme.islandRadius
                color: "transparent"
                border.width: (root.dropHovered || root._attachDropTarget) ? 2 : (gooSource.layer.enabled ? 0 : 1)
                border.color: root.dropHovered
                    ? (KdeConnectService.hasAnyOnline ? Theme.accent : Theme.warn)
                    : (root._attachDropTarget ? Theme.accent : Theme.borderSubtle)
                Behavior on border.color { ColorAnimation { duration: Theme.smoothMs } }

                Behavior on width {
                    enabled: !Theme.reduceMotion || !root.isAppExpandedOnScreen
                    NumberAnimation {
                        duration: root.isAppExpandedOnScreen ? Theme.springMs : Math.round(Theme.springMs * 0.6)
                        easing.type: Theme.motionEasing
                        easing.overshoot: Theme.reduceMotion ? 0.0 : (root.isAppExpandedOnScreen ? 0.85 : 1.5)
                    }
                }
                Behavior on height {
                    enabled: !Theme.reduceMotion
                    NumberAnimation {
                        duration: root.isAppExpandedOnScreen ? Theme.springMs : 110
                        easing.type: root.isAppExpandedOnScreen ? Theme.motionEasing : Easing.OutCubic
                        easing.overshoot: Theme.reduceMotion ? 0.0 : 0.75
                    }
                }
                Behavior on radius {
                    enabled: !Theme.reduceMotion
                    NumberAnimation {
                        duration: Theme.smoothMs
                        easing.type: Easing.OutCubic
                    }
                }

                // Prevent clicks inside expanded island app from hitting outside-click MouseArea
                MouseArea {
                    anchors.fill: parent
                    enabled: root.isAppExpandedOnScreen
                    onClicked: function(mouse) { mouse.accepted = true; }
                }

                Item {
                    id: pillHeader
                    x: 0
                    y: root.isBottom ? (parent.height - height) : 0
                    width: parent.width
                    height: Theme.islandHeight

                    // Left Edge: Outdoor Weather Temperature
                    Text {
                        id: weatherLabel
                        anchors.left: parent.left
                        anchors.leftMargin: 24
                        anchors.verticalCenter: parent.verticalCenter
                        text: WeatherService.tempText
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: 22
                        font.weight: Font.Bold
                    }

                    // Center Expanding Slots (centered in remaining gap between weatherLabel and clockLabel, never overlapping)
                    Row {
                        id: centerSlotsRow
                        x: Math.round(weatherLabel.x + weatherLabel.implicitWidth + Math.max(12, (clockLabel.x - (weatherLabel.x + weatherLabel.implicitWidth) - width) / 2))
                        y: Math.round((parent.height - height) / 2)
                        width: Math.min(implicitWidth, Math.max(0, clockLabel.x - (weatherLabel.x + weatherLabel.implicitWidth) - 24))
                        height: Theme.islandHeight
                        spacing: 0
                        clip: true

                    // 1. Focused Window Title Slot
                    IslandSlot {
                        id: slotWindow
                        open: root.hasFocus && !root.anyTransientSlot
                        maxSlotWidth: 340
                        spacing: 12

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 1
                            height: 18
                            radius: 0.5
                            color: Theme.borderSubtle
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.activeTitle
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 18
                            font.weight: Font.Medium
                            elide: Text.ElideRight
                            width: Math.min(implicitWidth, 270)

                            Behavior on color {
                                ColorAnimation { duration: 160; easing.type: Easing.OutCubic }
                            }
                        }

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 1
                            height: 18
                            radius: 0.5
                            color: Theme.borderSubtle
                        }
                    }

                    // 1b. VPN Status Slot (transient on connect/disconnect or while busy)
                    IslandSlot {
                        id: slotVpn
                        open: (root.vpnTransientOpen || VpnProxyService.busy) && !root.isSearchOnThisScreen
                        maxSlotWidth: 190

                        Item {
                            anchors.verticalCenter: parent.verticalCenter
                            width: vpnInlineRow.implicitWidth + 16
                            height: 30
                            scale: vpnInlineMouse.pressed ? 0.94 : 1.0
                            Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                            Row {
                                id: vpnInlineRow
                                anchors.centerIn: parent
                                spacing: 6

                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 7
                                    height: 7
                                    radius: 3.5
                                    color: VpnProxyService.busy
                                           ? Theme.warn
                                           : (VpnProxyService.activeTunnel !== "" ? Theme.ok : Theme.textMuted)
                                    Behavior on color { ColorAnimation { duration: 200 } }
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: VpnProxyService.busy
                                          ? (VpnProxyService.busyTunnel !== "" ? root.formatVpnLabel(VpnProxyService.busyTunnel) + "…" : "VPN…")
                                          : root.formatVpnLabel(VpnProxyService.activeTunnel)
                                    color: VpnProxyService.activeTunnel !== ""
                                           ? Theme.text
                                           : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.78)
                                    font.family: Theme.fontSans
                                    font.pixelSize: 14
                                    font.weight: Font.Medium
                                    elide: Text.ElideRight
                                    width: Math.min(implicitWidth, 140)
                                }
                            }

                            MouseArea {
                                id: vpnInlineMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onEntered: root.hovered = true
                                onExited: root.hovered = false
                                onClicked: {
                                    if (VpnProxyService.activeTunnel !== "") {
                                        VpnProxyService.toggleTunnel(VpnProxyService.activeTunnel);
                                    } else if (root.shellState) {
                                        root.shellState.openSettingsPage("vpn");
                                    }
                                }
                            }
                        }
                    }

                    // 2. Inline Global Search Slot
                    IslandSlot {
                        id: slotSearch
                        open: root.isSearchOnThisScreen
                        maxSlotWidth: 380

                        Item { width: 10; height: 1 }

                        Rectangle {
                            id: searchPill
                            anchors.verticalCenter: parent.verticalCenter
                            height: 36
                            width: Math.min(340, Math.max(256, 256 + searchInput.composedText.length * 5))
                            radius: 17
                            color: searchInput.activeFocus
                                ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.08)
                                : Theme.surfaceRaised
                            border.width: 1
                            border.color: searchInput.activeFocus
                                ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.50)
                                : Theme.borderSubtle
                            clip: true

                            readonly property int fastMs: Math.max(40, Math.round((Theme.reduceMotion ? 70 : 150) / Math.max(0.1, Theme.speedMultiplier)))

                            Behavior on color { ColorAnimation { duration: searchPill.fastMs; easing.type: Easing.OutCubic } }
                            Behavior on border.color { ColorAnimation { duration: searchPill.fastMs; easing.type: Easing.OutCubic } }
                            Behavior on width {
                                NumberAnimation {
                                    duration: Theme.reduceMotion ? 90 : Theme.smoothMs
                                    easing.type: Theme.reduceMotion ? Easing.OutCubic : Theme.motionEasing
                                    easing.overshoot: Theme.reduceMotion ? 0.0 : Theme.springOvershoot
                                }
                            }

                            SvgIcon {
                                id: searchLeadIcon
                                anchors.left: parent.left
                                anchors.leftMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                sourceName: {
                                    const t = searchInput.composedText.trim();
                                    if (t.startsWith(".")) return "terminal";
                                    if (t.startsWith("/")) return "folder";
                                    return "search";
                                }
                                iconSize: 14
                                color: searchInput.activeFocus ? Theme.accent : Theme.textMuted

                                Behavior on color { ColorAnimation { duration: searchPill.fastMs; easing.type: Easing.OutCubic } }
                            }

                            AnimatedTextInput {
                                id: searchInput
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                anchors.left: searchLeadIcon.right
                                anchors.leftMargin: 8
                                anchors.right: parent.right
                                anchors.rightMargin: 14
                                verticalAlignment: TextInput.AlignVCenter
                                textColor: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: 13
                                clip: true
                                selectByMouse: true

                                readonly property string ghostSuffix: {
                                    const raw = searchInput.composedText;
                                    if (raw === "" || searchInput.cursorPosition !== searchInput.text.length) return "";
                                    if (raw.startsWith(".")) return CommandPaletteService.ghostCompletion(raw);
                                    if (raw.startsWith("/")) return "";
                                    const hits = AppService.islandAppHits;
                                    if (hits && hits.length > 0 && hits[0].name) {
                                        const name = hits[0].name;
                                        if (name.toLowerCase().startsWith(raw.toLowerCase()) && name.length > raw.length) {
                                            return name.slice(raw.length);
                                        }
                                    }
                                    return "";
                                }

                                TextMetrics {
                                    id: typedMetrics
                                    font: searchInput.font
                                    text: searchInput.composedText
                                }

                                Text {
                                    id: ghostText
                                    x: typedMetrics.advanceWidth
                                    width: Math.max(0, searchInput.width - x)
                                    anchors.top: parent.top
                                    anchors.bottom: parent.bottom
                                    verticalAlignment: Text.AlignVCenter
                                    text: searchInput.ghostSuffix
                                    color: Theme.textMuted
                                    font: searchInput.font
                                    elide: Text.ElideRight
                                    opacity: searchInput.ghostSuffix !== "" ? 0.55 : 0.0
                                    visible: opacity > 0.01

                                    Behavior on opacity {
                                        NumberAnimation { duration: searchPill.fastMs; easing.type: Easing.OutCubic }
                                    }
                                }

                                onLiveTextChanged: {
                                    shellState.searchQuery = liveText;
                                    shellState.searchSel = 0;
                                    AppService.updateIslandSearch(liveText);
                                    SettingsSearchService.updateIslandSearch(liveText);
                                }
                                Keys.onTabPressed: event => {
                                    if (searchInput.ghostSuffix !== "") {
                                        const completed = searchInput.composedText + searchInput.ghostSuffix;
                                        if (searchInput.preeditText.length > 0 && typeof Qt !== "undefined" && Qt.inputMethod) {
                                            Qt.inputMethod.reset();
                                        }
                                        searchInput.text = completed;
                                        searchInput.cursorPosition = searchInput.text.length;
                                        SoundService.play("volume-down.wav", 0.28, false);
                                    }
                                    event.accepted = true;
                                }
                                Keys.onEscapePressed: shellState.closePopovers()
                                Keys.onDownPressed: {
                                    const q = composedText.trim();
                                    if (q.startsWith("/")) return;
                                    if (q.startsWith(".")) {
                                        const hits = CommandPaletteService.match(q.slice(1).trim());
                                        if (hits.length > 0) {
                                            shellState.searchSel = (shellState.searchSel + 1) % hits.length;
                                            SoundService.play("volume-down.wav", 0.34, false);
                                        }
                                        return;
                                    }
                                    const appsLen = q === "" ? AppService.allApps("All", false).slice(0, 4).length : AppService.islandAppHits.length;
                                    const setLen = q !== "" ? SettingsSearchService.islandSettingsHits.length : 0;
                                    const n = appsLen + setLen + 2 + (q !== "" ? 1 : 0);
                                    if (n > 0) {
                                        shellState.searchSel = (shellState.searchSel + 1) % n;
                                        SoundService.play("volume-down.wav", 0.34, false);
                                    }
                                }
                                Keys.onUpPressed: {
                                    const q = composedText.trim();
                                    if (q.startsWith("/")) return;
                                    if (q.startsWith(".")) {
                                        const hits = CommandPaletteService.match(q.slice(1).trim());
                                        if (hits.length > 0) {
                                            shellState.searchSel = (shellState.searchSel - 1 + hits.length) % hits.length;
                                            SoundService.play("volume-down.wav", 0.34, false);
                                        }
                                        return;
                                    }
                                    const appsLen = q === "" ? AppService.allApps("All", false).slice(0, 4).length : AppService.islandAppHits.length;
                                    const setLen = q !== "" ? SettingsSearchService.islandSettingsHits.length : 0;
                                    const n = appsLen + setLen + 2 + (q !== "" ? 1 : 0);
                                    if (n > 0) {
                                        shellState.searchSel = (shellState.searchSel - 1 + n) % n;
                                        SoundService.play("volume-down.wav", 0.34, false);
                                    }
                                }
                                Keys.onReturnPressed: {
                                    const q = composedText.trim();
                                    if (q.startsWith("/")) {
                                        SoundService.play("volume-up.wav", 0.56, false);
                                        AppService.openPath(q, shellState);
                                        return;
                                    }
                                    if (q.startsWith(".")) {
                                        const hits = CommandPaletteService.match(q.slice(1).trim());
                                        if (hits.length === 0) return;
                                        const idx = Math.max(0, Math.min(shellState.searchSel, hits.length - 1));
                                        CommandPaletteService.execute(hits[idx], shellState);
                                        return;
                                    }
                                    const apps = q === "" ? AppService.allApps("All", false).slice(0, 4) : AppService.islandAppHits;
                                    const settings = q !== "" ? SettingsSearchService.islandSettingsHits : [];
                                    const idx = shellState.searchSel;
                                    if (idx < apps.length) {
                                        SoundService.play("volume-up.wav", 0.56, false);
                                        AppService.openApp(apps[idx], shellState);
                                    } else if (idx < apps.length + settings.length) {
                                        SoundService.play("volume-up.wav", 0.56, false);
                                        const hit = settings[idx - apps.length];
                                        shellState.settingsSpotlight = q;
                                        shellState.settingsPage = hit.page;
                                        shellState.openIslandApp("settings", null);
                                    } else if (idx < apps.length + settings.length + 2) {
                                        SoundService.play("volume-up.wav", 0.56, false);
                                        const qIdx = idx - apps.length - settings.length;
                                        shellState.closePopovers();
                                        if (qIdx === 0) AppService.openExternalFiles();
                                        else AppService.openExternalSettings();
                                    } else if (q !== "") {
                                        SoundService.playBubblePop();
                                        AppService.searchWeb(q);
                                        shellState.closePopovers();
                                    }
                                }

                                Text {
                                    anchors.fill: parent
                                    verticalAlignment: Text.AlignVCenter
                                    text: "Search files, apps, web..."
                                    color: Theme.textMuted
                                    font.family: Theme.fontSans
                                    font.pixelSize: 13
                                    opacity: searchInput.composedText === "" ? 1.0 : 0.0
                                    visible: opacity > 0.01
                                    elide: Text.ElideRight

                                    Behavior on opacity {
                                        NumberAnimation { duration: searchPill.fastMs; easing.type: Easing.OutCubic }
                                    }
                                }
                            }
                        }

                        Item { width: 10; height: 1 }
                    }

                    // 3. Inline Volume / Brightness OSD Slot
                    IslandSlot {
                        id: slotOsd
                        open: shellState.osdOpen && !root.isSearchOnThisScreen
                        maxSlotWidth: 290

                        Item { width: 16; height: 1 }

                        SvgIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            sourceName: shellState.osdKind === "bri" ? "sun" : "volume"
                            iconSize: 20
                            color: shellState.osdKind === "mute" ? Theme.danger : Theme.text
                        }

                        Item { width: 10; height: 1 }

                        Rectangle {
                            visible: shellState.osdKind !== "mute"
                            anchors.verticalCenter: parent.verticalCenter
                            width: 170
                            height: 8
                            radius: 4
                            color: Qt.rgba(1, 1, 1, 0.18)
                            clip: true

                            Rectangle {
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                radius: 4
                                color: Theme.text
                                width: Math.max(0, Math.min(parent.width, parent.width * (shellState.osdValue / 100.0)))

                                Behavior on width {
                                    NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
                                }
                            }
                        }

                        Text {
                            visible: shellState.osdKind === "mute"
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Audio Muted"
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                        }

                        Item { visible: shellState.osdKind !== "mute"; width: 10; height: 1 }

                        Text {
                            visible: shellState.osdKind !== "mute"
                            anchors.verticalCenter: parent.verticalCenter
                            width: 44
                            horizontalAlignment: Text.AlignRight
                            text: Math.round(root.shownOsdVal) + "%"
                            color: Theme.text
                            font.family: Theme.fontMono
                            font.pixelSize: 15
                            font.weight: Font.DemiBold
                        }

                        Item { width: 14; height: 1 }
                    }

                    // 3b. Inline Input Indicator Slot (Caps Lock & Fcitx5 IM)
                    IslandSlot {
                        id: slotInputIndicator
                        open: shellState.inputSlotOpen && !root.isSearchOnThisScreen
                        maxSlotWidth: 250

                        Item { width: 16; height: 1 }

                        SvgIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            sourceName: shellState.inputSlotKind === "fcitx" ? "globe" : "keyboard"
                            iconSize: 18
                            color: (shellState.inputSlotKind === "fcitx" || shellState.inputSlotActive) ? Theme.text : Theme.textSub
                            Behavior on color { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
                        }

                        Item { width: 10; height: 1 }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: shellState.inputSlotLabel
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                            maximumLineCount: 1
                            width: Math.min(implicitWidth, 124)
                        }

                        Item { width: 8; height: 1 }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "•"
                            color: Theme.textMuted
                            font.family: Theme.fontSans
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                        }

                        Item { width: 8; height: 1 }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: shellState.inputSlotBadge
                            color: (shellState.inputSlotKind === "fcitx" || shellState.inputSlotActive) ? Theme.text : Theme.textSub
                            font.family: Theme.fontSans
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                            Behavior on color { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
                        }

                        Item { width: 16; height: 1 }
                    }

                    // 4. Inline Workspace Switcher Slot
                    IslandSlot {
                        id: slotWs
                        open: shellState.wsSlotOpen && !root.isSearchOnThisScreen
                        maxSlotWidth: 460

                        Item { width: 14; height: 1 }

                        SvgIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            sourceName: "layers"
                            iconSize: 16
                            color: Theme.text
                        }

                        Item { width: 8; height: 1 }

                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 5

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Workspace"
                                color: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: String(root.currentWs)
                                color: Theme.text
                                font.family: Theme.fontMono
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                            }
                        }

                        Item { width: 10; height: 1 }

                        Rectangle {
                            id: wsTrack
                            anchors.verticalCenter: parent.verticalCenter
                            readonly property int segW: 28
                            readonly property int segH: 24
                            readonly property int segGap: 2
                            readonly property int trackPad: 4
                            readonly property int activeIndex: root.wsIds ? root.wsIds.indexOf(root.currentWs) : -1

                            width: trackPad * 2 + root.wsIds.length * segW + Math.max(0, root.wsIds.length - 1) * segGap
                            height: segH + trackPad * 2
                            radius: height / 2
                            clip: true
                            color: Theme.cardBg
                            border.width: 1
                            border.color: Theme.borderSubtle

                            Behavior on width {
                                NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
                            }

                            Rectangle {
                                id: wsActivePill
                                y: wsTrack.trackPad
                                x: wsTrack.trackPad + Math.max(0, wsTrack.activeIndex) * (wsTrack.segW + wsTrack.segGap)
                                width: wsTrack.segW
                                height: wsTrack.segH
                                radius: 12
                                color: Theme.accent
                                opacity: wsTrack.activeIndex >= 0 ? 1.0 : 0.0

                                Behavior on x {
                                    NumberAnimation {
                                        duration: Theme.smoothMs
                                        easing.type: Theme.motionEasing
                                        easing.overshoot: Theme.reduceMotion ? 0.0 : 0.65
                                    }
                                }
                                Behavior on opacity {
                                    NumberAnimation {
                                        duration: Theme.reduceMotion ? 90 : Math.max(60, Math.round(160 / Math.max(0.1, Theme.speedMultiplier)))
                                        easing.type: Easing.OutCubic
                                    }
                                }
                                Behavior on color {
                                    ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic }
                                }
                            }

                            Row {
                                x: wsTrack.trackPad
                                y: wsTrack.trackPad
                                spacing: wsTrack.segGap
                                Repeater {
                                    model: root.wsIds
                                    delegate: Item {
                                        required property int modelData
                                        readonly property bool isCurrent: root.currentWs === modelData
                                        width: wsTrack.segW
                                        height: wsTrack.segH

                                        Text {
                                            anchors.centerIn: parent
                                            text: String(modelData)
                                            color: isCurrent ? Theme.accentFg : Theme.textSub
                                            font.family: Theme.fontMono
                                            font.pixelSize: 12
                                            font.weight: isCurrent ? Font.DemiBold : Font.Medium

                                            Behavior on color {
                                                ColorAnimation {
                                                    duration: Theme.reduceMotion ? 90 : Math.max(60, Math.round(180 / Math.max(0.1, Theme.speedMultiplier)))
                                                    easing.type: Easing.OutCubic
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Item { width: 14; height: 1 }
                    }

                    // 5. Inline KDE Connect Drag-Drop & Status Slot
                    IslandSlot {
                        id: slotKde
                        open: (shellState.kdeSlotOpen || root.dropHovered) && !root.isSearchOnThisScreen
                        readonly property bool showTransferBar: KdeConnectService.transferActive && !root.dropHovered && (effectiveTone === "info" || effectiveTone === "ok")
                        readonly property bool showOpenChip: shellState.kdeCanOpen && !root.dropHovered && !showTransferBar
                        maxSlotWidth: (showTransferBar || showOpenChip) ? 380 : 340

                        readonly property string effectiveTone: root.dropHovered
                            ? (KdeConnectService.hasAnyOnline ? "info" : "warn")
                            : (shellState.kdeSlotTone || "ok")
                        readonly property color slotTint: {
                            if (effectiveTone === "info") return Theme.accent;
                            if (effectiveTone === "warn") return Theme.warn;
                            if (effectiveTone === "error") return Theme.dangerText;
                            return Theme.ok;
                        }
                        readonly property string slotMessage: root.dropHovered
                            ? (KdeConnectService.hasAnyOnline ? ("Drop to send → " + KdeConnectService.dropTargetName) : "No phone connected")
                            : shellState.kdeText

                        Item { width: 14; height: 1 }

                        SvgIcon {
                            id: kdeSlotIcon
                            anchors.verticalCenter: parent.verticalCenter
                            sourceName: slotKde.effectiveTone === "info"
                                ? (root.dropHovered ? "smartphone" : "refresh")
                                : ((slotKde.effectiveTone === "warn" || slotKde.effectiveTone === "error")
                                    ? "alert-triangle"
                                    : (slotKde.showOpenChip ? "download" : "smartphone"))
                            iconSize: 16
                            color: slotKde.slotTint

                            Behavior on color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }

                            RotationAnimation on rotation {
                                from: 0
                                to: 360
                                duration: 760
                                loops: Animation.Infinite
                                running: slotKde.open && !root.dropHovered && slotKde.effectiveTone === "info" && !Theme.reduceMotion && root._animActive
                                onRunningChanged: if (!running) kdeSlotIcon.rotation = 0
                            }
                        }

                        Item { width: 8; height: 1 }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: slotKde.slotMessage
                            color: (slotKde.effectiveTone === "info" && !root.dropHovered) ? Theme.text : slotKde.slotTint
                            font.family: Theme.fontSans
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                            width: Math.min(implicitWidth, (slotKde.showTransferBar || slotKde.showOpenChip) ? 210 : 280)

                            Behavior on color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }

                            MouseArea {
                                id: kdeTextMouse
                                anchors.fill: parent
                                enabled: slotKde.showOpenChip
                                hoverEnabled: true
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onContainsMouseChanged: shellState.kdeSlotHovered = containsMouse || kdeOpenChipMouse.containsMouse
                                onClicked: shellState.openKdeIncomingFile()
                            }
                        }

                        Item { visible: slotKde.showTransferBar; width: 8; height: 1 }

                        Text {
                            visible: slotKde.showTransferBar
                            anchors.verticalCenter: parent.verticalCenter
                            text: KdeConnectService.transferSpeedText !== ""
                                ? (KdeConnectService.transferSpeedText + " • " + Math.round(root.shownKdePct) + "%")
                                : (Math.round(root.shownKdePct) + "%")
                            color: KdeConnectService.sending ? Theme.accent : Theme.ok
                            font.family: Theme.fontMono
                            font.pixelSize: 12
                            font.weight: Font.DemiBold

                            Behavior on color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
                        }

                        Item { visible: slotKde.showOpenChip; width: 8; height: 1 }

                        Rectangle {
                            id: kdeOpenChip
                            visible: slotKde.showOpenChip
                            anchors.verticalCenter: parent.verticalCenter
                            width: kdeOpenChipRow.implicitWidth + 16
                            height: 24
                            radius: 10
                            clip: true
                            color: Qt.rgba(Theme.ok.r, Theme.ok.g, Theme.ok.b, kdeOpenChipMouse.containsMouse ? 0.24 : 0.14)
                            border.width: 1
                            border.color: Qt.rgba(Theme.ok.r, Theme.ok.g, Theme.ok.b, kdeOpenChipMouse.containsMouse ? 0.55 : 0.38)
                            scale: kdeOpenChipMouse.pressed ? 0.94 : 1.0

                            Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            Behavior on border.color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                            Row {
                                id: kdeOpenChipRow
                                anchors.centerIn: parent
                                spacing: 4

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "View"
                                    color: Theme.ok
                                    font.family: Theme.fontSans
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                }

                                SvgIcon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    sourceName: "external-link"
                                    iconSize: 11
                                    color: Theme.ok
                                }
                            }

                            MouseArea {
                                id: kdeOpenChipMouse
                                anchors.fill: parent
                                enabled: slotKde.showOpenChip
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onContainsMouseChanged: shellState.kdeSlotHovered = containsMouse || kdeTextMouse.containsMouse
                                onClicked: shellState.openKdeIncomingFile()
                            }
                        }

                        Item { width: 14; height: 1 }
                    }

                    // 5.5. Inline Shell / Config Reload Status Slot (replaces Quickshell corner popup)
                    IslandSlot {
                        id: slotReload
                        open: shellState.reloadSlotOpen && !root.isSearchOnThisScreen
                        maxSlotWidth: 280

                        readonly property color reloadTint: shellState.reloadSlotState === "loading"
                            ? Theme.accent
                            : (shellState.reloadSlotState === "error" ? Theme.dangerText : Theme.ok)

                        Item { width: 14; height: 1 }

                        SvgIcon {
                            id: reloadSlotIcon
                            anchors.verticalCenter: parent.verticalCenter
                            sourceName: shellState.reloadSlotState === "loading"
                                ? "refresh"
                                : (shellState.reloadSlotState === "error" ? "alert-triangle" : "check")
                            iconSize: 16
                            color: slotReload.reloadTint

                            RotationAnimation on rotation {
                                from: 0
                                to: 360
                                duration: 760
                                loops: Animation.Infinite
                                running: shellState.reloadSlotOpen && shellState.reloadSlotState === "loading" && !Theme.reduceMotion && root._animActive
                                onRunningChanged: if (!running) reloadSlotIcon.rotation = 0
                            }
                        }

                        Item { width: 8; height: 1 }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: shellState.reloadSlotText
                            color: shellState.reloadSlotState === "loading" ? Theme.text : slotReload.reloadTint
                            font.family: Theme.fontSans
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                            width: Math.min(implicitWidth, 215)
                        }

                        Item { width: 14; height: 1 }
                    }

                    // 6. Inline Charger Connected Slot
                    IslandSlot {
                        id: slotCharge
                        open: shellState.chargeSlotOpen && !root.isSearchOnThisScreen
                        maxSlotWidth: 260

                        Item { width: 14; height: 1 }

                        SvgIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            sourceName: "bolt"
                            iconSize: 16
                            color: shellState.chargeIsCharging ? Theme.ok : Theme.text
                        }

                        Item { width: 8; height: 1 }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: shellState.chargeText
                            color: shellState.chargeIsCharging ? Theme.ok : Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 15
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                            width: Math.min(implicitWidth, 210)
                        }

                        Item { width: 14; height: 1 }
                    }

                    // 6.5. Dedicated Active Backup / Snapshot / Restore Progress Slot (never overwritten by transient events)
                    IslandSlot {
                        id: slotBackup
                        open: BackupService.busy && !root.isSearchOnThisScreen
                        maxSlotWidth: 320

                        Item { width: 12; height: 1 }

                        SvgIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            sourceName: "archive"
                            iconSize: 16
                            color: Theme.info
                        }

                        Item { width: 6; height: 1 }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: BackupService.activeStatusText
                            color: Theme.info
                            font.family: Theme.fontSans
                            font.pixelSize: 15
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                            width: Math.min(implicitWidth, 265)
                        }

                        Item { width: 12; height: 1 }
                    }

                    // 7. Inline Package Update Status Slot (concise status bar event, never notification popup)
                    IslandSlot {
                        id: slotPkgUpdate
                        readonly property bool hasActiveOp: PackageService.activeOpText !== ""
                        readonly property int badgeCount: PackageService.updateCount + (PackageService.shellUpdateBehind > 0 ? 1 : 0)
                        readonly property real opProgress: PackageService.activeOpProgress
                        readonly property bool showProgress: hasActiveOp && (opProgress >= 0 || opProgress === -2) && (!PackageService.statusEventOpen || PackageService.statusEventKind === "info")
                        open: ((PackageService.statusEventOpen || hasActiveOp) && !root.isSearchOnThisScreen) || (badgeCount > 0 && !root.anyTransientSlot && !root.isAppExpandedOnScreen)
                        maxSlotWidth: (PackageService.statusEventOpen || hasActiveOp) ? 340 : 76

                        readonly property color pkgTint: {
                            if (PackageService.statusEventOpen) {
                                if (PackageService.statusEventKind === "ok") return Theme.ok;
                                if (PackageService.statusEventKind === "warn") return Theme.warn;
                                if (PackageService.statusEventKind === "danger") return Theme.dangerText;
                            }
                            return Theme.info;
                        }

                        Item { width: (PackageService.statusEventOpen || slotPkgUpdate.hasActiveOp) ? 14 : 10; height: 1 }

                        Column {
                            id: pkgStatusCol
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: slotPkgUpdate.showProgress ? 3 : 0

                            Row {
                                id: pkgStatusRow
                                anchors.horizontalCenter: parent.horizontalCenter
                                spacing: 6

                                SvgIcon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    sourceName: StorageService.activeOpText !== "" ? "hard-drive" : "package-update"
                                    iconSize: 16
                                    color: slotPkgUpdate.pkgTint
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: PackageService.statusEventOpen ? PackageService.statusEventText : (slotPkgUpdate.hasActiveOp ? PackageService.activeOpText : String(slotPkgUpdate.badgeCount))
                                    color: slotPkgUpdate.pkgTint
                                    font.family: Theme.fontSans
                                    font.pixelSize: (PackageService.statusEventOpen || slotPkgUpdate.hasActiveOp) ? 14 : 14
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                    width: Math.min(implicitWidth, 275)
                                }
                            }

                            Rectangle {
                                id: pkgProgressTrack
                                visible: slotPkgUpdate.showProgress
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: Math.min(260, Math.max(110, pkgStatusRow.implicitWidth))
                                height: 3
                                radius: 1.5
                                color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.14)
                                clip: true

                                Rectangle {
                                    id: pkgProgressFill
                                    height: parent.height
                                    radius: 1.5
                                    color: slotPkgUpdate.pkgTint
                                    readonly property bool indeterminate: slotPkgUpdate.opProgress === -2
                                    width: indeterminate
                                        ? Math.max(28, parent.width * 0.36)
                                        : parent.width * Math.max(0.05, Math.min(1.0, slotPkgUpdate.opProgress))
                                    x: indeterminate ? (Theme.reduceMotion ? 0 : _sweepX) : 0
                                    property real _sweepX: 0

                                    Behavior on width {
                                        enabled: !pkgProgressFill.indeterminate
                                        NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                                    }

                                    SequentialAnimation on _sweepX {
                                        running: slotPkgUpdate.open && slotPkgUpdate.showProgress && pkgProgressFill.indeterminate && !Theme.reduceMotion && root._animActive
                                        loops: Animation.Infinite
                                        NumberAnimation {
                                            from: -pkgProgressFill.width
                                            to: pkgProgressTrack.width
                                            duration: 1250
                                            easing.type: Easing.InOutQuad
                                        }
                                    }
                                }
                            }
                        }

                        Item { width: (PackageService.statusEventOpen || slotPkgUpdate.hasActiveOp) ? 14 : 10; height: 1 }
                    }

                    // 7.5. Inline Screen Recording Status Slot (red dot + blinking approach circle + elapsed time)
                    IslandSlot {
                        id: slotScreenRecord
                        open: ScreenRecordService.recording && !root.isSearchOnThisScreen
                        maxSlotWidth: 160

                        Item {
                            id: recBadgeWrap
                            width: recRow.implicitWidth + 20
                            height: Theme.islandHeight
                            scale: recMouse.pressed ? 0.94 : 1.0

                            Behavior on scale {
                                NumberAnimation { duration: 140; easing.type: Easing.OutBack; easing.overshoot: 1.2 }
                            }

                            Row {
                                id: recRow
                                anchors.centerIn: parent
                                spacing: 8

                                Item {
                                    width: 20
                                    height: 20
                                    anchors.verticalCenter: parent.verticalCenter

                                    // Blinking / pulsing approach circle
                                    Rectangle {
                                        id: recApproachCircle
                                        anchors.centerIn: parent
                                        width: 18
                                        height: 18
                                        radius: 9
                                        color: "transparent"
                                        border.width: 1.8
                                        border.color: Theme.danger
                                        scale: 0.75
                                        opacity: 0.9

                                        ParallelAnimation {
                                            running: ScreenRecordService.recording && !Theme.reduceMotion && root._animActive
                                            loops: Animation.Infinite

                                            SequentialAnimation {
                                                NumberAnimation {
                                                    target: recApproachCircle
                                                    property: "scale"
                                                    from: 0.65
                                                    to: 1.35
                                                    duration: 1100
                                                    easing.type: Easing.OutCubic
                                                }
                                            }
                                            SequentialAnimation {
                                                NumberAnimation {
                                                    target: recApproachCircle
                                                    property: "opacity"
                                                    from: 0.95
                                                    to: 0.0
                                                    duration: 1100
                                                    easing.type: Easing.OutCubic
                                                }
                                            }
                                        }
                                    }

                                    // Solid red recording dot
                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: 10
                                        height: 10
                                        radius: 5
                                        color: Theme.danger
                                    }
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: ScreenRecordService.formattedTime
                                    color: Theme.dangerText
                                    font.family: Theme.fontSans
                                    font.pixelSize: 16
                                    font.weight: Font.Medium
                                }
                            }

                            MouseArea {
                                id: recMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onEntered: root.hovered = true
                                onExited: root.hovered = false
                                onClicked: ScreenRecordService.stop()
                            }
                        }
                    }

                    // 7.6. Internal Module Progress Slot (populated via ModuleApi.setProgress)
                    IslandSlot {
                        id: slotModuleProgress
                        readonly property var pr: ModuleApi.activeProgress
                        open: root.moduleRingActive && !ModuleApi.hasStatus && !root.isSearchOnThisScreen && Boolean(pr && pr.text !== "")
                        maxSlotWidth: 310

                        readonly property color modTint: {
                            if (!pr) return Theme.accent;
                            if (pr.tone === "ok") return Theme.ok;
                            if (pr.tone === "warn") return Theme.warn;
                            if (pr.tone === "danger") return Theme.dangerText;
                            if (pr.tone === "info") return Theme.info;
                            return Theme.accent;
                        }

                        Item {
                            width: Math.min(310, modProgRow.implicitWidth + 24)
                            height: Theme.islandHeight
                            clip: true

                            Row {
                                id: modProgRow
                                anchors.centerIn: parent
                                spacing: 7

                                SvgIcon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    sourceName: (slotModuleProgress.pr && slotModuleProgress.pr.icon) ? slotModuleProgress.pr.icon : "activity"
                                    iconSize: 15
                                    color: slotModuleProgress.modTint
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: slotModuleProgress.pr ? (slotModuleProgress.pr.text || "") : ""
                                    color: slotModuleProgress.modTint
                                    font.family: Theme.fontSans
                                    font.pixelSize: 14
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                    width: Math.min(implicitWidth, 196)
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: slotModuleProgress.pr && !slotModuleProgress.pr.indeterminate
                                    text: slotModuleProgress.pr ? (Math.round(slotModuleProgress.pr.progress * 100) + "%") : ""
                                    color: slotModuleProgress.modTint
                                    font.family: Theme.fontMono
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                }
                            }
                        }
                    }

                    // 7.7. Internal Module Inline Status Slot (populated via ModuleApi.setStatus)
                    IslandSlot {
                        id: slotModuleStatus
                        readonly property var st: ModuleApi.activeStatus
                        open: ModuleApi.hasStatus && !root.isSearchOnThisScreen
                        maxSlotWidth: 280

                        readonly property color modTint: {
                            if (!st) return Theme.info;
                            if (st.tone === "ok") return Theme.ok;
                            if (st.tone === "warn") return Theme.warn;
                            if (st.tone === "danger") return Theme.dangerText;
                            return Theme.info;
                        }

                        Item {
                            id: modStatusWrap
                            width: Math.min(280, modStatusCol.implicitWidth + 24)
                            height: Theme.islandHeight
                            clip: true
                            scale: (modStatusHover.hovered && pillHeaderMouse.pressed) ? 0.94 : 1.0
                            Behavior on scale {
                                NumberAnimation { duration: 140; easing.type: Easing.OutBack; easing.overshoot: 1.2 }
                            }

                            HoverHandler {
                                id: modStatusHover
                            }

                            Column {
                                id: modStatusCol
                                anchors.centerIn: parent
                                spacing: 2

                                Row {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    spacing: 6

                                    SvgIcon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        sourceName: (slotModuleStatus.st && slotModuleStatus.st.icon) ? slotModuleStatus.st.icon : "layers"
                                        iconSize: 15
                                        color: slotModuleStatus.modTint
                                    }

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: slotModuleStatus.st ? (slotModuleStatus.st.text || "") : ""
                                        color: slotModuleStatus.modTint
                                        font.family: Theme.fontSans
                                        font.pixelSize: 14
                                        font.weight: Font.DemiBold
                                        elide: Text.ElideRight
                                        width: Math.min(implicitWidth, 214)
                                    }
                                }

                                Rectangle {
                                    readonly property real pct: (slotModuleStatus.st && typeof slotModuleStatus.st.progress === "number") ? slotModuleStatus.st.progress : -1
                                    visible: pct >= 0
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: Math.min(210, Math.max(88, modStatusCol.implicitWidth - 4))
                                    height: 3
                                    radius: 1.5
                                    color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.14)
                                    clip: true

                                    Rectangle {
                                        height: parent.height
                                        radius: 1.5
                                        color: slotModuleStatus.modTint
                                        width: parent.width * Math.max(0.05, Math.min(1.0, parent.pct))
                                        Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                    }
                                }
                            }
                        }
                    }

                    // 8. Inline Notification Bell Slot
                    IslandSlot {
                        id: slotNotif
                        open: root.hasNotifBadge && !root.anyTransientSlot
                        maxSlotWidth: 64

                        Item {
                            width: 44
                            height: Theme.islandHeight

                            SvgIcon {
                                id: notifBellIcon
                                anchors.centerIn: parent
                                sourceName: "bell"
                                iconSize: 22
                                color: Theme.text
                            }

                            Rectangle {
                                width: 9
                                height: 9
                                radius: 4.5
                                color: Theme.accent
                                border.width: 2
                                border.color: Theme.pillBg
                                anchors.right: notifBellIcon.right
                                anchors.top: notifBellIcon.top
                                anchors.rightMargin: -1
                                anchors.topMargin: -1
                            }
                        }
                    }

                        // 8. Normal Mode Spacer
                        Item {
                            id: slotTimeSep
                            height: 1
                            width: 0
                        }
                    }

                    // Right Edge: Clock
                    Text {
                        id: clockLabel
                        anchors.right: parent.right
                        anchors.rightMargin: 24
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.shellState.clockText
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: 22
                        font.weight: Font.Bold

                        Behavior on anchors.rightMargin {
                            NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
                        }
                    }

                    MouseArea {
                        id: pillHeaderMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        propagateComposedEvents: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: root.hovered = true
                        onExited: root.hovered = false
                        onClicked: function(mouse) {
                            if (root.isAppExpandedOnScreen) {
                                shellState.collapseIslandApp();
                                return;
                            }
                            if (root.isSearchOnThisScreen) {
                                const pt = mapToItem(slotSearch, mouse.x, mouse.y);
                                if (pt.x >= 0 && pt.x <= slotSearch.width) {
                                    mouse.accepted = false;
                                    return;
                                }
                            }
                            if (slotModuleProgress.open && !root.isSearchOnThisScreen && mouse.button === Qt.LeftButton) {
                                const ptProg = mapToItem(slotModuleProgress, mouse.x, mouse.y);
                                if (ptProg.x >= 0 && ptProg.x <= slotModuleProgress.width) {
                                    ModuleApi.triggerActiveProgressClick();
                                    return;
                                }
                            }
                            if (slotModuleStatus.open && !root.isSearchOnThisScreen && mouse.button === Qt.LeftButton) {
                                const ptMod = mapToItem(slotModuleStatus, mouse.x, mouse.y);
                                if (ptMod.x >= 0 && ptMod.x <= slotModuleStatus.width) {
                                    ModuleApi.triggerActiveStatusClick();
                                    return;
                                }
                            }
                            if (slotPkgUpdate.open && !root.isSearchOnThisScreen && mouse.button === Qt.LeftButton) {
                                const ptUpd = mapToItem(slotPkgUpdate, mouse.x, mouse.y);
                                if (ptUpd.x >= 0 && ptUpd.x <= slotPkgUpdate.width) {
                                    shellState.settingsPage = "updates";
                                    shellState.openIslandApp("settings", root.modelData);
                                    return;
                                }
                            }
                            if (mouse.button === Qt.RightButton) {
                                shellState.togglePopover("dashboard", root.modelData);
                            } else {
                                shellState.togglePopover("launcher", root.modelData);
                            }
                        }
                    }

                    DropArea {
                        anchors.fill: parent
                        enabled: KdeConnectService.dropEnabled && root.isAppExpandedOnScreen && root.shellState.islandApp === "files"
                        onEntered: function(drag) {
                            if (!(drag.hasUrls || drag.hasText)) {
                                drag.accepted = false;
                                return;
                            }
                            root._dropHoverHeader = true;
                            drag.accepted = true;
                            KdeConnectService.refreshAvailable(null);
                        }
                        onExited: root._dropHoverHeader = false
                        onDropped: function(drop) {
                            root._dropHoverHeader = false;
                            const items = root.extractDropTargets(drop);
                            if (items.length > 0) {
                                drop.accept(Qt.CopyAction);
                                KdeConnectService.handleIslandDrop(items);
                            }
                        }
                    }
                }

                // Hairline Divider + Attached Strip + Embedded App Body
                Rectangle {
                    id: appHeaderSep
                    x: 0
                    y: root.isBottom ? (pillHeader.y - height) : (pillHeader.y + pillHeader.height)
                    width: parent.width
                    height: 1
                    color: Qt.rgba(1, 1, 1, 0.08)
                    visible: root.isAppExpandedOnScreen
                }

                Rectangle {
                    id: appStrip
                    x: 0
                    y: root.isBottom ? (appHeaderSep.y - height) : (appHeaderSep.y + appHeaderSep.height)
                    width: parent.width
                    readonly property bool _isDetachable: {
                        if (root.shellState.islandApp === "weather" || root.shellState.islandApp === "calendar" || root.shellState.islandApp === "portal" || root.shellState.islandApp === "appchooser") return false;
                        if (root._activeExpandedModule && root._activeExpandedModule.island && root._activeExpandedModule.island.detachable === false) return false;
                        return true;
                    }
                    height: (root.isAppExpandedOnScreen && _isDetachable) ? 26 : 0
                    color: Qt.rgba(1, 1, 1, 0.04)
                    clip: true
                    visible: height > 0

                    Text {
                        anchors.centerIn: parent
                        text: root.isBottom ? "─── Drag up / out to detach into independent window" : "─── Drag down / out to detach into independent window"
                        color: Theme.textSub
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                    }

                    MouseArea {
                        id: detachMouse
                        anchors.fill: parent
                        cursorShape: Qt.OpenHandCursor
                        property real startX: 0
                        property real startY: 0
                        property bool triggered: false
                        onPressed: function(mouse) {
                            startX = mouse.x;
                            startY = mouse.y;
                            triggered = false;
                        }
                        onPositionChanged: function(mouse) {
                            if (!pressed || triggered) return;
                            const dist = Math.hypot(mouse.x - startX, mouse.y - startY);
                            if (dist > 32) {
                                triggered = true;
                                shellState.detachIslandApp(shellState.islandApp);
                            }
                        }
                        onClicked: {
                            if (!triggered) shellState.collapseIslandApp();
                        }
                    }
                }

                Rectangle {
                    id: appBody
                    x: 0
                    y: root.isBottom ? 0 : (appStrip.y + appStrip.height)
                    width: parent.width
                    height: Math.max(0, parent.height - Theme.islandHeight - appHeaderSep.height - appStrip.height)
                    color: Theme.surfaceBg
                    bottomLeftRadius: root.isBottom ? 0 : 17
                    bottomRightRadius: root.isBottom ? 0 : 17
                    topLeftRadius: root.isBottom ? 17 : 0
                    topRightRadius: root.isBottom ? 17 : 0
                    clip: true
                    opacity: root.isAppExpandedOnScreen ? 1.0 : 0.0
                    visible: opacity > 0.01
                    onVisibleChanged: {
                        if (!visible && root.shellState.islandApp === "") root._lastIslandApp = "";
                    }

                    ThemeGradientFill {
                        anchors.fill: parent
                        enabled: Theme.effectiveSurfaceGradient
                        color1: Theme.surfaceBg
                        colorMid: Theme.surfaceBgMid
                        color2: Theme.surfaceBg2
                        cornerRadius: 0
                    }

                    Behavior on opacity {
                        NumberAnimation {
                            duration: Theme.reduceMotion ? 110 : (root.isAppExpandedOnScreen ? 200 : 120)
                            easing.type: Easing.OutCubic
                        }
                    }

                    Loader {
                        id: settingsLoader
                        anchors.fill: parent
                        active: (Theme.reduceMotion && root._cachedSettings) || ((root.isAppExpandedOnScreen || appBody.visible) && root._renderedIslandApp === "settings")
                        visible: root._renderedIslandApp === "settings"
                        function ensureSource() {
                            if (active && source.toString() === "") setSource("SettingsView.qml", { shellState: root.shellState });
                        }
                        Component.onCompleted: ensureSource()
                        onActiveChanged: ensureSource()
                        onLoaded: if (item) {
                            item.openPage(root.shellState.settingsPage || "home");
                            if (root.isAppExpandedOnScreen) Qt.callLater(() => { if (item) item.forceActiveFocus(); });
                        }
                    }

                    Loader {
                        id: filesLoader
                        anchors.fill: parent
                        active: (Theme.reduceMotion && root._cachedFiles) || ((root.isAppExpandedOnScreen || appBody.visible) && root._renderedIslandApp === "files")
                        visible: root._renderedIslandApp === "files"
                        function ensureSource() {
                            if (active && source.toString() === "") setSource("FilesView.qml", { shellState: root.shellState });
                        }
                        Component.onCompleted: ensureSource()
                        onActiveChanged: ensureSource()
                        onLoaded: if (item && root.isAppExpandedOnScreen) Qt.callLater(() => { if (item) item.forceActiveFocus(); })
                    }

                    Loader {
                        id: softwareLoader
                        anchors.fill: parent
                        active: (Theme.reduceMotion && root._cachedSoftware) || ((root.isAppExpandedOnScreen || appBody.visible) && root._renderedIslandApp === "software")
                        visible: root._renderedIslandApp === "software"
                        function ensureSource() {
                            if (active && source.toString() === "") setSource("SoftwareView.qml", { shellState: root.shellState });
                        }
                        Component.onCompleted: ensureSource()
                        onActiveChanged: ensureSource()
                        onLoaded: if (item && root.isAppExpandedOnScreen) Qt.callLater(() => { if (item) item.forceActiveFocus(); })
                    }

                    Loader {
                        id: moduleAppLoader
                        anchors.fill: parent
                        readonly property var _mod: {
                            void ModuleService.revision;
                            return ModuleService.getModule(root._renderedIslandApp);
                        }
                        readonly property string _svcRev: String(ModuleService.serviceRevision)
                        readonly property var _svcObj: (_mod && _mod.id) ? ModuleService.getService(_mod.id) : null
                        readonly property bool _readyToLoad: _mod !== null && (!_mod.entryService || _mod.entryService === "" || _svcObj !== null)
                        readonly property string _targetUrl: _readyToLoad ? ModuleService.resolveViewUrl(_mod.id) : ""

                        active: (root.isAppExpandedOnScreen || appBody.visible) && _mod !== null && _readyToLoad
                        visible: _mod !== null

                        function syncSource() {
                            void _svcRev;
                            if (!active) {
                                if (!_mod && source.toString() !== "") {
                                    Qt.callLater(function() { if (!active && source.toString() !== "") source = ""; });
                                }
                                return;
                            }
                            if (_targetUrl === "") return;
                            if (source.toString() !== _targetUrl) {
                                if (source.toString() !== "") source = "";
                                setSource(_targetUrl, {
                                    shellState: root.shellState,
                                    api: ModuleApi,
                                    moduleService: _svcObj,
                                    moduleDir: _mod.installDir || ""
                                });
                            }
                        }

                        Component.onCompleted: syncSource()
                        onActiveChanged: syncSource()
                        on_TargetUrlChanged: syncSource()
                        on_SvcObjChanged: syncSource()
                        onLoaded: if (item && root.isAppExpandedOnScreen) Qt.callLater(() => { if (item) item.forceActiveFocus(); })
                    }

                    Loader {
                        id: pickerLoader
                        anchors.fill: parent
                        active: (Theme.reduceMotion && root._cachedPicker) || ((root.isAppExpandedOnScreen || appBody.visible) && root._renderedIslandApp === "picker")
                        visible: root._renderedIslandApp === "picker"
                        function ensureSource() {
                            if (active && source.toString() === "") setSource("PickerView.qml", { shellState: root.shellState });
                        }
                        Component.onCompleted: ensureSource()
                        onActiveChanged: ensureSource()
                        onLoaded: if (item) {
                            item.initFromState();
                            if (root.isAppExpandedOnScreen) Qt.callLater(() => { if (item) item.forceActiveFocus(); });
                        }
                    }

                    Loader {
                        id: portalLoader
                        anchors.fill: parent
                        active: (root.isAppExpandedOnScreen || appBody.visible) && root._renderedIslandApp === "portal"
                        visible: root._renderedIslandApp === "portal"
                        function ensureSource() {
                            if (active && source.toString() === "") setSource("PortalView.qml", { shellState: root.shellState });
                        }
                        Component.onCompleted: ensureSource()
                        onActiveChanged: ensureSource()
                        onLoaded: if (item) item.refreshSources()
                    }

                    Loader {
                        id: appChooserLoader
                        anchors.fill: parent
                        active: (root.isAppExpandedOnScreen || appBody.visible) && root._renderedIslandApp === "appchooser"
                        visible: root._renderedIslandApp === "appchooser"
                        function ensureSource() {
                            if (active && source.toString() === "") setSource("AppChooserView.qml", { shellState: root.shellState });
                        }
                        Component.onCompleted: ensureSource()
                        onActiveChanged: ensureSource()
                        onLoaded: if (item) {
                            item.initFromState();
                            if (root.isAppExpandedOnScreen) Qt.callLater(() => { if (item) item.forceActiveFocus(); });
                        }
                    }

                    Loader {
                        id: weatherLoader
                        anchors.fill: parent
                        active: (Theme.reduceMotion && root._cachedWeather) || ((root.isAppExpandedOnScreen || appBody.visible) && root._renderedIslandApp === "weather")
                        visible: root._renderedIslandApp === "weather"
                        function ensureSource() {
                            if (active && source.toString() === "") setSource("WeatherForecastView.qml", { shellState: root.shellState });
                        }
                        Component.onCompleted: ensureSource()
                        onActiveChanged: ensureSource()
                    }

                    Loader {
                        id: calendarLoader
                        anchors.fill: parent
                        active: (Theme.reduceMotion && root._cachedCalendar) || ((root.isAppExpandedOnScreen || appBody.visible) && root._renderedIslandApp === "calendar")
                        visible: root._renderedIslandApp === "calendar"
                        function ensureSource() {
                            if (active && source.toString() === "") setSource("CalendarView.qml", { shellState: root.shellState });
                        }
                        Component.onCompleted: ensureSource()
                        onActiveChanged: ensureSource()
                        onLoaded: if (item && root.isAppExpandedOnScreen) Qt.callLater(() => { if (item) item.forceActiveFocus(); })
                    }
                }
            }

            // Liquid Split Pill 1: Media Player (auto-balanced left/right around mainPill)
            LiquidSplitSlot {
                id: mediaSlotWrap
                z: 1
                side: root.mediaSide
                x: side === "left" ? (contentRow.leftWidth - width) : (mainPill.x + mainPill.width)
                y: root.isBottom ? (contentRow.height - height) : 0
                open: root.hasMedia
                gooeyActive: gooSource.layer.enabled
                targetWidth: Math.min(248, Math.max(176, Math.ceil(mediaTextCol.implicitWidth) + 104))

                Item {
                    id: mediaPill
                    anchors.fill: parent
                    clip: true
                    scale: mediaMouse.pressed ? 0.96 : 1.0
                    Behavior on scale {
                        NumberAnimation {
                            duration: Theme.reduceMotion ? 90 : Math.max(80, Math.round(180 / Math.max(0.1, Theme.speedMultiplier)))
                            easing.type: Theme.reduceMotion ? Easing.OutCubic : Easing.OutBack
                            easing.overshoot: Theme.reduceMotion ? 0.0 : Theme.springOvershoot
                        }
                    }

                    // Subtle hover wash inside clipped pill bounds
                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.islandRadius
                        color: Theme.cardHover
                        opacity: mediaMouse.containsMouse ? 0.55 : 0.0
                        Behavior on opacity {
                            NumberAnimation {
                                duration: Math.max(60, Math.round(160 / Math.max(0.1, Theme.speedMultiplier)))
                                easing.type: Easing.OutCubic
                            }
                        }
                    }

                    RowLayout {
                        id: mediaRow
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 14
                        spacing: 10

                        // 36x36 live progress ring wrapping 28x28 circular cover art
                        Item {
                            id: artRingWrap
                            Layout.preferredWidth: 36
                            Layout.preferredHeight: 36
                            Layout.alignment: Qt.AlignVCenter

                            Canvas {
                                id: progressRing
                                anchors.fill: parent
                                property real pct: Math.max(0, Math.min(1, Number(MediaService.progress || 0)))
                                property color ringColor: MediaService.isPlaying ? Theme.accent : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.45)
                                property color trackColor: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.14)
                                onPctChanged: requestPaint()
                                onRingColorChanged: requestPaint()
                                onTrackColorChanged: requestPaint()
                                onWidthChanged: requestPaint()
                                SequentialAnimation {
                                    id: mixRingPulse
                                    running: MediaService.isMixing && root.hasMedia && !Theme.reduceMotion && (root.isPrimaryScreen || root.isActiveScreen) && root._animActive
                                    loops: Animation.Infinite
                                    onStopped: progressRing.opacity = 1.0
                                    NumberAnimation {
                                        target: progressRing
                                        property: "opacity"
                                        to: 0.25
                                        duration: Math.max(80, Math.round(450 / Math.max(0.1, Theme.speedMultiplier)))
                                        easing.type: Easing.InOutSine
                                    }
                                    NumberAnimation {
                                        target: progressRing
                                        property: "opacity"
                                        to: 1.0
                                        duration: Math.max(80, Math.round(450 / Math.max(0.1, Theme.speedMultiplier)))
                                        easing.type: Easing.InOutSine
                                    }
                                }
                                onPaint: {
                                    const ctx = getContext("2d");
                                    ctx.reset();
                                    const cx = width / 2;
                                    const cy = height / 2;
                                    const r = Math.min(cx, cy) - 1.5;

                                    ctx.lineWidth = 2;
                                    ctx.lineCap = "round";

                                    ctx.beginPath();
                                    ctx.strokeStyle = trackColor;
                                    ctx.arc(cx, cy, r, 0, Math.PI * 2);
                                    ctx.stroke();

                                    if (pct > 0.005) {
                                        ctx.beginPath();
                                        ctx.strokeStyle = ringColor;
                                        ctx.arc(cx, cy, r, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * pct);
                                        ctx.stroke();
                                    }
                                }
                            }

                            Rectangle {
                                id: artCircle
                                width: 28
                                height: 28
                                radius: 14
                                anchors.centerIn: parent
                                color: Theme.surfaceRaised
                                border.width: 1
                                border.color: Theme.borderSubtle
                                clip: true

                                Image {
                                    id: artImg
                                    anchors.fill: parent
                                    source: MediaService.trackArtUrl
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    smooth: true
                                    visible: false
                                    layer.enabled: true
                                }

                                Rectangle {
                                    id: artMask
                                    anchors.fill: parent
                                    radius: width / 2
                                    color: "white"
                                    visible: false
                                    layer.enabled: true
                                }

                                MultiEffect {
                                    anchors.fill: parent
                                    source: artImg
                                    maskEnabled: true
                                    maskSource: artMask
                                    maskThresholdMin: 0.5
                                    maskSpreadAtMin: 1.0
                                    visible: artImg.status === Image.Ready
                                }

                                SvgIcon {
                                    anchors.centerIn: parent
                                    sourceName: "music"
                                    iconSize: 13
                                    color: Theme.textSub
                                    visible: artImg.status !== Image.Ready
                                }
                            }
                        }

                        // Dual-line track info with strict containment & animated mix sequence
                        // _displayMixPhase: 0 = current track, 1 = "Next to track..", 2 = next title & artist
                        ColumnLayout {
                            id: mediaTextCol
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Layout.alignment: Qt.AlignVCenter
                            spacing: 0
                            clip: true

                            readonly property bool mixActive: MediaService.isMixing && MediaService.nextTrackTitle !== ""
                            property int _displayMixPhase: 0
                            property int _targetMixPhase: 0

                            transform: Translate { id: mediaTextSlide; y: 0 }

                            function transitionToPhase(nextPhase) {
                                if (nextPhase === _displayMixPhase && !_mixSwapAnim.running) return;
                                _targetMixPhase = nextPhase;
                                _mixSwapAnim.stop();
                                _mixSwapAnim.restart();
                            }

                            onMixActiveChanged: {
                                _mixRevealTimer.stop();
                                if (mixActive) {
                                    transitionToPhase(1);
                                    _mixRevealTimer.restart();
                                } else {
                                    transitionToPhase(0);
                                }
                            }

                            Timer {
                                id: _mixRevealTimer
                                repeat: false
                                interval: Theme.reduceMotion ? 1000 : Math.max(250, Math.round(1350 / Math.max(0.1, Theme.speedMultiplier)))
                                onTriggered: {
                                    if (mediaTextCol.mixActive) {
                                        mediaTextCol.transitionToPhase(2);
                                    }
                                }
                            }

                            SequentialAnimation {
                                id: _mixSwapAnim
                                ParallelAnimation {
                                    NumberAnimation {
                                        target: mediaTextCol
                                        property: "opacity"
                                        to: 0.0
                                        duration: Theme.reduceMotion ? 90 : Math.max(60, Math.round(140 / Math.max(0.1, Theme.speedMultiplier)))
                                        easing.type: Easing.OutCubic
                                    }
                                    NumberAnimation {
                                        target: mediaTextSlide
                                        property: "y"
                                        to: Theme.reduceMotion ? 0 : -5
                                        duration: Theme.reduceMotion ? 90 : Math.max(60, Math.round(140 / Math.max(0.1, Theme.speedMultiplier)))
                                        easing.type: Easing.OutCubic
                                    }
                                }
                                ScriptAction {
                                    script: {
                                        mediaTextCol._displayMixPhase = mediaTextCol._targetMixPhase;
                                        mediaTextSlide.y = Theme.reduceMotion ? 0 : 5;
                                    }
                                }
                                ParallelAnimation {
                                    NumberAnimation {
                                        target: mediaTextCol
                                        property: "opacity"
                                        to: 1.0
                                        duration: Theme.reduceMotion ? 90 : Math.max(80, Math.round(220 / Math.max(0.1, Theme.speedMultiplier)))
                                        easing.type: Easing.OutCubic
                                    }
                                    NumberAnimation {
                                        target: mediaTextSlide
                                        property: "y"
                                        to: 0
                                        duration: Theme.reduceMotion ? 90 : Math.max(80, Math.round(220 / Math.max(0.1, Theme.speedMultiplier)))
                                        easing.type: Easing.OutCubic
                                    }
                                }
                            }

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: mediaTextCol._displayMixPhase === 1
                                    ? "Next to track..."
                                    : (mediaTextCol._displayMixPhase === 2 && MediaService.nextTrackTitle !== ""
                                        ? MediaService.nextTrackTitle
                                        : MediaService.trackTitle)
                                color: mediaTextCol._displayMixPhase > 0
                                    ? Theme.accent
                                    : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.94)
                                font.family: Theme.fontSans
                                font.pixelSize: 13
                                font.weight: Font.Medium
                                elide: Text.ElideRight
                                maximumLineCount: 1
                                Behavior on color {
                                    ColorAnimation {
                                        duration: Math.max(60, Math.round(200 / Math.max(0.1, Theme.speedMultiplier)))
                                        easing.type: Easing.OutCubic
                                    }
                                }
                            }

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: mediaTextCol._displayMixPhase === 1
                                    ? ""
                                    : (mediaTextCol._displayMixPhase === 2
                                        ? MediaService.nextTrackArtist
                                        : MediaService.trackArtist)
                                visible: text !== ""
                                color: Theme.textSub
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                                font.weight: Font.Normal
                                elide: Text.ElideRight
                                maximumLineCount: 1
                            }
                        }

                        // Compact 3-bar equalizer glyph on the right
                        Row {
                            id: eq
                            Layout.alignment: Qt.AlignVCenter
                            spacing: 2.5
                            height: 16
                            readonly property var maxH: [10, 16, 12]
                            readonly property var durs: [420, 340, 480]
                            Repeater {
                                model: 3
                                delegate: Rectangle {
                                    required property int index
                                    width: 2.5
                                    radius: 1.25
                                    id: bar
                                    height: eq.maxH[index]
                                    y: Math.round((eq.height - height) / 2)
                                    color: MediaService.isPlaying ? Theme.accent : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.40)
                                    Behavior on color {
                                        ColorAnimation {
                                            duration: Math.max(60, Math.round(200 / Math.max(0.1, Theme.speedMultiplier)))
                                            easing.type: Easing.OutCubic
                                        }
                                    }
                                    transform: Scale { id: sc; origin.y: bar.height / 2; yScale: 0.3 }

                                    SequentialAnimation {
                                        running: MediaService.isPlaying && root.hasMedia && !Theme.reduceMotion && (root.isPrimaryScreen || root.isActiveScreen) && root._animActive
                                        loops: Animation.Infinite
                                        onStopped: sc.yScale = 0.3
                                        NumberAnimation { target: sc; property: "yScale"; to: 1.0; duration: eq.durs[index]; easing.type: Easing.InOutSine }
                                        NumberAnimation { target: sc; property: "yScale"; to: 0.3; duration: eq.durs[index]; easing.type: Easing.InOutSine }
                                    }
                                }
                            }
                        }
                    }

                    MouseArea {
                        id: mediaMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onEntered: root.hovered = true
                        onExited: root.hovered = false
                        onClicked: function(mouse) {
                            if (mouse.button === Qt.RightButton) {
                                if (MediaService.activeAppId !== "") {
                                    root.shellState.openIslandApp(MediaService.activeAppId, root.modelData);
                                } else {
                                    root.shellState.togglePopover("dashboard", root.modelData);
                                }
                            } else {
                                MediaService.togglePlay();
                            }
                        }
                    }
                }
            }

            // Liquid Split Pill 2: Hardware / Thermal / Battery Alert (auto-balanced left/right around mainPill)
            LiquidSplitSlot {
                id: alertSlotWrap
                z: 0
                side: root.alertSide
                x: side === "left"
                    ? (contentRow.leftWidth - width - (mediaSlotWrap.side === "left" ? mediaSlotWrap.width : 0))
                    : (mainPill.x + mainPill.width + (mediaSlotWrap.side === "right" ? mediaSlotWrap.width : 0))
                y: root.isBottom ? (contentRow.height - height) : 0
                open: root.hasAlert
                gooeyActive: gooSource.layer.enabled
                targetWidth: Math.min(240, Math.max(140, Math.ceil(alertRow.implicitWidth) + 38))
                fallbackBorderColor: Qt.rgba(alertPill.alertTint.r, alertPill.alertTint.g, alertPill.alertTint.b, 0.45)

                Item {
                    id: alertPill
                    anchors.fill: parent

                    readonly property color alertTint: root.alertMode === 1 ? Theme.dangerText : Theme.warn
                    readonly property string alertMsg: root.alertMode === 1
                        ? (TelemetryService.overheatAlert ? TelemetryService.cpuTempC + "℃ Overheat" : "92℃ Overheat")
                        : (PowerService.lowBatteryAlert ? PowerService.batteryPct + "% Low Battery" : "7% Low Battery")

                    Row {
                        id: alertRow
                        anchors.centerIn: parent
                        spacing: 9

                        SvgIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            sourceName: root.alertMode === 1 ? "thermometer" : "battery-low"
                            iconSize: 18
                            color: alertPill.alertTint
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: alertPill.alertMsg
                            color: alertPill.alertTint
                            font.family: Theme.fontSans
                            font.pixelSize: 16
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                            width: Math.min(implicitWidth, 165)
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: root.hovered = true
                        onExited: root.hovered = false
                        onClicked: shellState.cycleAlert()
                    }
                }
            }

            // Liquid Split Pill 3: Macro Clipboard Status (recording / ready / pasting, auto-balanced left/right)
            LiquidSplitSlot {
                id: macroSlotWrap
                z: 0
                side: root.macroSide
                x: side === "left"
                    ? (contentRow.leftWidth - width - (mediaSlotWrap.side === "left" ? mediaSlotWrap.width : 0) - (alertSlotWrap.side === "left" ? alertSlotWrap.width : 0))
                    : (mainPill.x + mainPill.width + (mediaSlotWrap.side === "right" ? mediaSlotWrap.width : 0) + (alertSlotWrap.side === "right" ? alertSlotWrap.width : 0))
                y: root.isBottom ? (contentRow.height - height) : 0
                open: root.hasMacro
                gooeyActive: gooSource.layer.enabled
                targetWidth: Math.min(200, Math.max(124, Math.ceil(macroRow.implicitWidth) + 34))
                fallbackBorderColor: ClipboardService.macroPhase === "recording"
                    ? Qt.rgba(Theme.info.r, Theme.info.g, Theme.info.b, 0.45)
                    : Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45)

                Item {
                    id: macroBadgeWrap
                    anchors.fill: parent
                    scale: macroMouse.pressed ? 0.94 : 1.0

                    Behavior on scale {
                        NumberAnimation { duration: 140; easing.type: Easing.OutBack; easing.overshoot: 1.2 }
                    }

                    Row {
                        id: macroRow
                        anchors.centerIn: parent
                        spacing: 7

                        Item {
                            width: 22
                            height: 22
                            anchors.verticalCenter: parent.verticalCenter

                            // Subtle pulsing ring only while actively capturing
                            Rectangle {
                                id: macroPulseRing
                                anchors.centerIn: parent
                                width: 20
                                height: 20
                                radius: 10
                                visible: ClipboardService.macroPhase === "recording"
                                color: "transparent"
                                border.width: 1.5
                                border.color: Theme.info
                                scale: 0.8
                                opacity: 0.85

                                ParallelAnimation {
                                    running: ClipboardService.macroPhase === "recording" && !Theme.reduceMotion && root._animActive
                                    loops: Animation.Infinite

                                    NumberAnimation {
                                        target: macroPulseRing
                                        property: "scale"
                                        from: 0.78
                                        to: 1.28
                                        duration: 1100
                                        easing.type: Easing.OutCubic
                                    }
                                    NumberAnimation {
                                        target: macroPulseRing
                                        property: "opacity"
                                        from: 0.85
                                        to: 0.0
                                        duration: 1100
                                        easing.type: Easing.OutCubic
                                    }
                                }
                            }

                            SvgIcon {
                                anchors.centerIn: parent
                                sourceName: "layers"
                                iconSize: 15
                                color: ClipboardService.macroPhase === "recording" ? Theme.info : Theme.accent
                            }
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, 134)
                            text: ClipboardService.macroPhase === "recording"
                                ? ("Macro • " + ClipboardService.macroCount)
                                : (ClipboardService.macroPhase === "ready"
                                    ? ("Paste " + ClipboardService.macroCount)
                                    : "Pasting...")
                            color: ClipboardService.macroPhase === "recording" ? Theme.text : Theme.accent
                            font.family: Theme.fontMono
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight

                            Behavior on color {
                                ColorAnimation { duration: 180; easing.type: Easing.OutCubic }
                            }
                        }
                    }

                    MouseArea {
                        id: macroMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: root.hovered = true
                        onExited: root.hovered = false
                        onClicked: {
                            if (ClipboardService.macroPhase === "recording") {
                                ClipboardService.toggleMacro();
                            } else if (ClipboardService.macroPhase === "ready") {
                                ClipboardService.cancelMacro(false);
                            }
                        }
                    }
                }
            }

            // Liquid Split Pill 4: Generic Internal Module Split Pill (populated via ModuleApi.setSplitPill)
            LiquidSplitSlot {
                id: modSplitSlotWrap
                z: 0
                readonly property var st: ModuleApi.activeSplitPill
                readonly property string stTone: st ? String(st.tone || "accent") : "accent"
                readonly property color stTint: stTone === "warn" ? Theme.warn : (stTone === "danger" ? Theme.dangerText : (stTone === "ok" ? Theme.ok : Theme.accent))
                side: root.modSplitSide
                x: side === "left"
                    ? (contentRow.leftWidth - width - (mediaSlotWrap.side === "left" ? mediaSlotWrap.width : 0) - (alertSlotWrap.side === "left" ? alertSlotWrap.width : 0) - (macroSlotWrap.side === "left" ? macroSlotWrap.width : 0))
                    : (mainPill.x + mainPill.width + (mediaSlotWrap.side === "right" ? mediaSlotWrap.width : 0) + (alertSlotWrap.side === "right" ? alertSlotWrap.width : 0) + (macroSlotWrap.side === "right" ? macroSlotWrap.width : 0))
                y: root.isBottom ? (contentRow.height - height) : 0
                open: root.hasModSplit
                gooeyActive: gooSource.layer.enabled
                targetWidth: Math.min(230, Math.max(108, Math.ceil(modSplitRow.implicitWidth) + 28))
                fallbackBorderColor: Qt.rgba(stTint.r, stTint.g, stTint.b, 0.42)

                Item {
                    id: modSplitWrap
                    anchors.fill: parent
                    clip: true

                    Row {
                        id: modSplitRow
                        anchors.centerIn: parent
                        spacing: 6

                        Item {
                            id: modSplitLabelBtn
                            width: modSplitLabelRow.implicitWidth + 8
                            height: 30
                            anchors.verticalCenter: parent.verticalCenter
                            scale: modSplitLabelMouse.pressed ? 0.94 : 1.0

                            Behavior on scale {
                                NumberAnimation { duration: 140; easing.type: Easing.OutBack; easing.overshoot: 1.2 }
                            }

                            Rectangle {
                                anchors.fill: parent
                                radius: 15
                                color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, modSplitLabelMouse.containsMouse ? 0.08 : 0.0)
                                Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            }

                            Row {
                                id: modSplitLabelRow
                                anchors.centerIn: parent
                                spacing: 6

                                SvgIcon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    sourceName: (modSplitSlotWrap.st && modSplitSlotWrap.st.icon) ? modSplitSlotWrap.st.icon : "layers"
                                    iconSize: 15
                                    color: modSplitSlotWrap.stTint
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.min(implicitWidth, 128)
                                    text: modSplitSlotWrap.st ? (modSplitSlotWrap.st.text || "") : ""
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }
                            }

                            MouseArea {
                                id: modSplitLabelMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onEntered: root.hovered = true
                                onExited: root.hovered = false
                                onClicked: ModuleApi.triggerActiveSplitPillClick()
                            }
                        }

                        Rectangle {
                            id: modSplitActionBtn
                            visible: modSplitSlotWrap.st !== null && String(modSplitSlotWrap.st.actionIcon || "") !== ""
                            width: 26
                            height: 26
                            radius: 13
                            anchors.verticalCenter: parent.verticalCenter
                            color: modSplitActionMouse.containsMouse
                                ? Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.22)
                                : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.08)
                            scale: modSplitActionMouse.pressed ? 0.90 : 1.0

                            Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack; easing.overshoot: 1.2 } }

                            SvgIcon {
                                anchors.centerIn: parent
                                sourceName: (modSplitSlotWrap.st && modSplitSlotWrap.st.actionIcon) ? modSplitSlotWrap.st.actionIcon : "close"
                                iconSize: 12
                                color: modSplitActionMouse.containsMouse ? Theme.dangerText : Theme.textSub
                            }

                            MouseArea {
                                id: modSplitActionMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onEntered: root.hovered = true
                                onExited: root.hovered = false
                                onClicked: ModuleApi.triggerActiveSplitPillAction()
                            }
                        }
                    }
                }
            }
        }
    }
}
