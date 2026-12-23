import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import ".."
import "../services"
import "common"
import "ui" as UI

Scope {
    id: lockRoot

    required property var shellState
    property string wallpaperPath: ""

    readonly property string resolvedWallpaperUrl: lockRoot.wallpaperPath !== ""
        ? (lockRoot.wallpaperPath.startsWith("file://") ? lockRoot.wallpaperPath : ("file://" + lockRoot.wallpaperPath))
        : ""

    // Smooth pre-lock / post-unlock transition overlay (eliminates 0ms snap when apps are open)
    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: transWin
            property var modelData
            screen: modelData

            visible: LockService.transitionVisible
            color: "transparent"
            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }
            WlrLayershell.exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "paithosh-lock-transition"
            WlrLayershell.keyboardFocus: (LockService.transitionVisible && !LockService.sessionLocked) ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

            readonly property bool isBottom: lockRoot.shellState.barPosition === "bottom"
            property real animProgress: LockService.transitionProgress
            Behavior on animProgress {
                NumberAnimation { duration: 240; easing.type: Easing.OutCubic }
            }

            // Theme-colored backdrop (always matches desktop when wallpapers are disabled)
            Rectangle {
                anchors.fill: parent
                color: Theme.surfaceBg
                opacity: transWin.animProgress

                ThemeGradientFill {
                    anchors.fill: parent
                    enabled: Theme.surfaceGradientEnabled
                    color1: Theme.surfaceBg
                    colorMid: Theme.surfaceBgMid
                    color2: Theme.surfaceBg2
                    angle: Theme.gradientAngle
                }
            }

            // Wallpaper fading over active windows
            Image {
                anchors.fill: parent
                source: (LockService.transitionVisible && !Theme.wallpapersDisabled) ? lockRoot.resolvedWallpaperUrl : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: false
                cache: true
                smooth: true
                visible: !Theme.wallpapersDisabled
                opacity: transWin.animProgress
            }

            // Dim scrim matching LockScreen idle state
            Rectangle {
                anchors.fill: parent
                color: Theme.pillBg
                opacity: transWin.animProgress * (LockService.dimOpacity / 100.0)
            }

            // Matching statusbar pill so transition between DynamicIsland <-> LockScreen is pixel-seamless
            AdaptiveClipRect {
                id: transPill
                readonly property real edgeOffset: Theme.topOffsetRest

                height: Theme.islandHeight
                width: Math.max(260, Math.ceil(transWeather.implicitWidth + 36 + transClock.implicitWidth + 84))
                radius: Theme.islandRadius
                color: Theme.pillBg
                border.width: 1
                border.color: LockService.unlockSuccess
                    ? Qt.rgba(Theme.ok.r, Theme.ok.g, Theme.ok.b, 0.55)
                    : Theme.borderSubtle
                opacity: transWin.animProgress

                x: Math.round((transWin.width - width) / 2)
                y: transWin.isBottom
                    ? Math.round(transWin.height - height - edgeOffset)
                    : Math.round(edgeOffset)

                Text {
                    id: transWeather
                    anchors.left: parent.left
                    anchors.leftMargin: 24
                    anchors.verticalCenter: parent.verticalCenter
                    text: WeatherService.tempText
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: 22
                    font.weight: Font.Bold
                }

                SvgIcon {
                    anchors.centerIn: parent
                    sourceName: LockService.unlockSuccess ? "unlock" : "lock"
                    iconSize: 22
                    color: LockService.unlockSuccess ? Theme.ok : Theme.textSub
                }

                Text {
                    id: transClock
                    anchors.right: parent.right
                    anchors.rightMargin: 24
                    anchors.verticalCenter: parent.verticalCenter
                    text: lockRoot.shellState.clockText
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: 22
                    font.weight: Font.Bold
                }
            }
        }
    }

    // Secure Wayland Session Lock (ext_session_lock_v1)
    WlSessionLock {
        id: sessionLock
        locked: LockService.sessionLocked

        WlSessionLockSurface {
            id: surface
            color: Theme.pillBg

            readonly property bool isBottom: lockRoot.shellState.barPosition === "bottom"
            readonly property string screenName: surface.screen ? surface.screen.name : ""
            readonly property bool isActiveScreen: LockService.activeScreenName === "" || LockService.activeScreenName === screenName

            property bool inputOpen: false
            property bool notifTrayOpen: false
            property bool pillHovered: false
            property real wellShakeX: 0
            property real shownOsdVal: lockRoot.shellState ? lockRoot.shellState.osdValue : 0

            Behavior on shownOsdVal {
                NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
            }

            readonly property bool hasLockOsd: lockRoot.shellState && lockRoot.shellState.osdOpen && !LockService.exiting && !(surface.isActiveScreen && surface.inputOpen)
            readonly property bool hasLockNotifBadge: LockService.showNotifications && NotificationService.hasUnreadBadge && !surface.inputOpen && !LockService.exiting
            readonly property bool hasLockMedia: LockService.showMedia && MediaService.active && !LockService.exiting
            readonly property string lockAlertKind: {
                if (!LockService.showSystemAlerts || LockService.exiting) return "";
                if (TelemetryService.overheatAlert || (lockRoot.shellState && lockRoot.shellState.previewAlertMode === 1)) return "overheat";
                if (PowerService.lowBatteryAlert || (lockRoot.shellState && lockRoot.shellState.previewAlertMode === 2)) return "lowbat";
                if (lockRoot.shellState && lockRoot.shellState.chargeSlotOpen) return "charger";
                return "";
            }
            readonly property bool hasLockAlert: lockAlertKind !== ""

            onInputOpenChanged: {
                if (inputOpen) {
                    notifTrayOpen = false;
                } else {
                    passwordInput.focus = false;
                    keyCatcher.forceActiveFocus();
                }
            }

            Connections {
                target: LockService
                function onExitingChanged() {
                    if (LockService.exiting) surface.notifTrayOpen = false;
                }
            }

            Connections {
                target: NotificationService
                function onHistoryListChanged() {
                    if (NotificationService.historyList.length === 0) surface.notifTrayOpen = false;
                }
            }

            Component.onCompleted: {
                Qt.callLater(function() {
                    keyCatcher.forceActiveFocus();
                });
            }

            Timer {
                id: idleCollapseTimer
                interval: 6000
                repeat: false
                onTriggered: {
                    if (surface.inputOpen && passwordInput.text.length === 0 && !LockService.authenticating && !LockService.isError && !LockService.unlockSuccess) {
                        surface.inputOpen = false;
                        keyCatcher.forceActiveFocus();
                    }
                }
            }

            Connections {
                target: LockService
                function onAuthFailed() {
                    if (!surface.isActiveScreen) return;
                    passwordInput.text = "";
                    surface.inputOpen = true;
                    shakeAnim.restart();
                    Qt.callLater(function() {
                        passwordInput.forceActiveFocus();
                    });
                }
                function onUnlockSuccessChanged() {
                    if (LockService.unlockSuccess) {
                        passwordInput.text = "";
                    }
                }
            }

            SequentialAnimation {
                id: shakeAnim
                NumberAnimation { target: surface; property: "wellShakeX"; to: -8; duration: 45; easing.type: Easing.OutCubic }
                NumberAnimation { target: surface; property: "wellShakeX"; to: 8; duration: 45; easing.type: Easing.OutCubic }
                NumberAnimation { target: surface; property: "wellShakeX"; to: -6; duration: 45; easing.type: Easing.OutCubic }
                NumberAnimation { target: surface; property: "wellShakeX"; to: 0; duration: 45; easing.type: Easing.OutCubic }
            }

            FocusScope {
                id: keyCatcher
                anchors.fill: parent
                focus: true

                Keys.onPressed: function(event) {
                    if (event.key === Qt.Key_Shift || event.key === Qt.Key_Control ||
                        event.key === Qt.Key_Alt || event.key === Qt.Key_Meta ||
                        event.key === Qt.Key_CapsLock || event.key === Qt.Key_Super_L ||
                        event.key === Qt.Key_Super_R) {
                        return;
                    }
                    if (LockService.unlockSuccess || LockService.exiting) {
                        event.accepted = true;
                        return;
                    }

                    LockService.activeScreenName = surface.screenName;

                    if (!surface.inputOpen) {
                        if (event.key === Qt.Key_Escape) {
                            if (surface.notifTrayOpen) {
                                surface.notifTrayOpen = false;
                                event.accepted = true;
                                return;
                            }
                            if (NotificationService.activeToast) {
                                NotificationService.dismissToast();
                                event.accepted = true;
                                return;
                            }
                        }
                        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                            surface.inputOpen = true;
                            idleCollapseTimer.restart();
                            Qt.callLater(function() {
                                passwordInput.forceActiveFocus();
                            });
                            event.accepted = true;
                            return;
                        }
                        if (event.text.length > 0 &&
                            !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) &&
                            event.key !== Qt.Key_Escape &&
                            event.key !== Qt.Key_Backspace &&
                            event.key !== Qt.Key_Tab) {
                            LockService.clearError();
                            surface.inputOpen = true;
                            passwordInput.forceActiveFocus();
                            passwordInput.text = event.text;
                            passwordInput.cursorPosition = passwordInput.text.length;
                            if (!LockService.silentMode && LockService.sfxEnabled) {
                                SoundService.playKey();
                            }
                            idleCollapseTimer.stop();
                            event.accepted = true;
                        }
                    }
                }

                // Theme-colored backdrop (live surface color + gradient when wallpapers are disabled)
                Rectangle {
                    anchors.fill: parent
                    color: Theme.surfaceBg

                    ThemeGradientFill {
                        anchors.fill: parent
                        enabled: Theme.surfaceGradientEnabled
                        color1: Theme.surfaceBg
                        colorMid: Theme.surfaceBgMid
                        color2: Theme.surfaceBg2
                        angle: Theme.gradientAngle
                    }
                }

                // Current desktop wallpaper (already faded in by transitionOverlay)
                Image {
                    anchors.fill: parent
                    source: !Theme.wallpapersDisabled ? lockRoot.resolvedWallpaperUrl : ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: false
                    cache: true
                    smooth: true
                    opacity: Theme.wallpapersDisabled ? 0.0 : 1.0
                    visible: opacity > 0.002

                    Behavior on opacity {
                        NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
                    }
                }

                // Subtle dim scrim (custom base dim, +0.12 while typing)
                Rectangle {
                    anchors.fill: parent
                    color: Theme.pillBg
                    readonly property real baseDim: LockService.dimOpacity / 100.0
                    opacity: (surface.isActiveScreen && surface.inputOpen && !LockService.exiting) ? Math.min(0.82, baseDim + 0.12) : baseDim

                    Behavior on opacity {
                        NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
                    }
                }

                // Ambient Visual Effect (Snowfall / Rain / Wind Breeze)
                LockAmbientEffect {
                    anchors.fill: parent
                    effect: LockService.effectPreset
                    intensity: LockService.effectIntensity
                    active: LockService.sessionLocked && !LockService.exiting
                }

                // Multi-monitor pointer tracking & empty-input collapse
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    onEntered: {
                        if (!LockService.authenticating && !LockService.unlockSuccess && passwordInput.text.length === 0) {
                            LockService.activeScreenName = surface.screenName;
                        }
                    }
                    onClicked: {
                        LockService.activeScreenName = surface.screenName;
                        if (surface.notifTrayOpen) {
                            surface.notifTrayOpen = false;
                            if (!surface.inputOpen) keyCatcher.forceActiveFocus();
                            return;
                        }
                        if (surface.inputOpen && passwordInput.text.length === 0 && !LockService.authenticating) {
                            surface.inputOpen = false;
                            idleCollapseTimer.stop();
                            keyCatcher.forceActiveFocus();
                        } else if (surface.inputOpen) {
                            passwordInput.forceActiveFocus();
                        }
                    }
                }

                // Statusbar Lock Stage (1:1 geometry, hover offset & gooey.frag parity with DynamicIsland.qml)
                Item {
                    id: lockStageContainer
                    anchors.horizontalCenter: parent.horizontalCenter
                    property real animatedEdgeOffset: (surface.pillHovered || surface.inputOpen || surface.notifTrayOpen) ? Theme.topOffsetHover : Theme.topOffsetRest
                    Behavior on animatedEdgeOffset {
                        NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
                    }
                    width: lockPillRow.width + Theme.shaderPad * 2
                    height: mainPill.height + Theme.shaderPad * 2
                    y: surface.isBottom
                        ? Math.round(surface.height - height + Theme.shaderPad - animatedEdgeOffset)
                        : Math.round(animatedEdgeOffset - Theme.shaderPad)

                    // Liquid Gooey Background Layer (1:1 geometry sync with foreground pills)
                    Item {
                        id: gooSource
                        anchors.fill: parent
                        layer.enabled: Theme.effectiveGooey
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
                            property color borderColor: mainPill.border.color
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
                        }

                        Rectangle {
                            id: mediaBg
                            x: Theme.shaderPad + mediaSlotWrap.x + mediaSlotWrap.bgX
                            y: Theme.shaderPad + (Theme.islandHeight - height) / 2
                            width: mediaSlotWrap.bgWidth
                            height: Theme.islandHeight
                            radius: Theme.islandRadius
                            color: Theme.pillBg
                            opacity: mediaSlotWrap.bgOpacity
                            visible: mediaSlotWrap.bgVisible && width > 1 && opacity > 0.01
                        }

                        Rectangle {
                            id: alertBg
                            x: Theme.shaderPad + alertSlotWrap.x + alertSlotWrap.bgX
                            y: Theme.shaderPad + (Theme.islandHeight - height) / 2
                            width: alertSlotWrap.bgWidth
                            height: Theme.islandHeight
                            radius: Theme.islandRadius
                            color: Theme.pillBg
                            opacity: alertSlotWrap.bgOpacity
                            visible: alertSlotWrap.bgVisible && width > 1 && opacity > 0.01
                        }
                    }

                // Foreground Pill Row (auto-balanced: secondary pills place right first, then left around mainPill)
                Item {
                    id: lockPillRow
                    x: Theme.shaderPad
                    y: Theme.shaderPad
                    property string mediaSide: "right"
                    property string alertSide: "right"
                    readonly property real leftWidth: (mediaSlotWrap.side === "left" ? mediaSlotWrap.width : 0) + (alertSlotWrap.side === "left" ? alertSlotWrap.width : 0)
                    readonly property real rightWidth: (mediaSlotWrap.side === "right" ? mediaSlotWrap.width : 0) + (alertSlotWrap.side === "right" ? alertSlotWrap.width : 0)
                    width: leftWidth + mainPill.width + rightWidth
                    height: Theme.islandHeight

                    Connections {
                        target: surface
                        function onHasLockMediaChanged() {
                            if (surface.hasLockMedia) {
                                lockPillRow.mediaSide = (alertSlotWrap.bgVisible && lockPillRow.alertSide === "right") ? "left" : "right";
                            }
                        }
                        function onHasLockAlertChanged() {
                            if (surface.hasLockAlert) {
                                lockPillRow.alertSide = (mediaSlotWrap.bgVisible && lockPillRow.mediaSide === "right") ? "left" : "right";
                            }
                        }
                    }

                AdaptiveClipRect {
                    id: mainPill
                    x: lockPillRow.leftWidth
                    z: 2

                    readonly property real slotsTargetWidth: slotLockedIcon.targetWidth + slotPassword.targetWidth + slotOsd.targetWidth + slotNotif.targetWidth

                    height: Theme.islandHeight
                    width: Math.max(260, Math.min(surface.width - 48, Math.ceil(weatherLabel.implicitWidth + slotsTargetWidth + clockLabel.implicitWidth + 84)))
                    radius: Theme.islandRadius
                    color: Theme.effectiveGooey ? "transparent" : Theme.pillBg
                    border.width: gooSource.layer.enabled ? 0 : 1
                    border.color: {
                        if (LockService.unlockSuccess) return Qt.rgba(Theme.ok.r, Theme.ok.g, Theme.ok.b, 0.55);
                        if (surface.isActiveScreen && LockService.isError) return Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.55);
                        if (surface.isActiveScreen && surface.inputOpen) return Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45);
                        return Theme.borderSubtle;
                    }

                    Behavior on width {
                        NumberAnimation {
                            duration: Theme.reduceMotion ? 90 : Math.round(Theme.springMs * 0.65)
                            easing.type: Theme.motionEasing
                            easing.overshoot: Theme.reduceMotion ? 0.0 : 1.0
                        }
                    }

                    Behavior on border.color {
                        ColorAnimation { duration: 160; easing.type: Easing.OutCubic }
                    }

                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        propagateComposedEvents: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: surface.pillHovered = true
                        onExited: surface.pillHovered = false
                        onClicked: function(mouse) {
                            LockService.activeScreenName = surface.screenName;
                            if (!surface.inputOpen && !LockService.unlockSuccess && !LockService.exiting) {
                                surface.inputOpen = true;
                                idleCollapseTimer.restart();
                                Qt.callLater(function() {
                                    passwordInput.forceActiveFocus();
                                });
                                mouse.accepted = true;
                            } else {
                                passwordInput.forceActiveFocus();
                                mouse.accepted = false;
                            }
                        }
                    }

                    Item {
                        anchors.fill: parent

                        // Left Edge: Outdoor Temperature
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

                        // Center Expanding Slots
                        Row {
                            id: centerSlotsRow
                            x: Math.round(weatherLabel.x + weatherLabel.implicitWidth + Math.max(12, (clockLabel.x - (weatherLabel.x + weatherLabel.implicitWidth) - width) / 2))
                            y: Math.round((parent.height - height) / 2)
                            width: Math.min(implicitWidth, Math.max(0, clockLabel.x - (weatherLabel.x + weatherLabel.implicitWidth) - 24))
                            height: Theme.islandHeight
                            spacing: 0
                            clip: true

                            // 1. Locked Idle Indicator Slot
                            IslandSlot {
                                id: slotLockedIcon
                                open: (!(surface.isActiveScreen && (surface.inputOpen || LockService.unlockSuccess)) && !surface.hasLockOsd) || LockService.exiting
                                maxSlotWidth: 52

                                Item {
                                    width: 38
                                    height: Theme.islandHeight
                                    SvgIcon {
                                        anchors.centerIn: parent
                                        sourceName: LockService.unlockSuccess ? "unlock" : "lock"
                                        iconSize: 22
                                        color: LockService.unlockSuccess ? Theme.ok : Theme.textSub
                                    }
                                }
                            }

                            // 2. Inline Password Input Slot
                            IslandSlot {
                                id: slotPassword
                                open: surface.isActiveScreen && surface.inputOpen && !LockService.exiting
                                maxSlotWidth: 260

                                Item { width: 10; height: 1 }

                                // Concentric Password Well (pill r=27, padY=10 -> well H=34, r=17)
                                Rectangle {
                                    id: passwordWell
                                    anchors.verticalCenter: parent.verticalCenter
                                    height: 34
                                    width: 220
                                    radius: 17
                                    clip: true
                                    color: passwordInput.activeFocus ? Theme.cardHover : Theme.cardBg
                                    border.width: 1
                                    border.color: {
                                        if (LockService.unlockSuccess) return Qt.rgba(Theme.ok.r, Theme.ok.g, Theme.ok.b, 0.55);
                                        if (LockService.isError) return Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.55);
                                        if (passwordInput.activeFocus) return Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42);
                                        return Theme.borderSubtle;
                                    }
                                    transform: Translate { x: Theme.reduceMotion ? 0 : surface.wellShakeX }

                                    Behavior on color {
                                        enabled: !Theme.reduceMotion
                                        ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic }
                                    }
                                    Behavior on border.color {
                                        enabled: !Theme.reduceMotion
                                        ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic }
                                    }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 12
                                        anchors.rightMargin: 5
                                        spacing: 7

                                        SvgIcon {
                                            id: lockStateIcon
                                            Layout.alignment: Qt.AlignVCenter
                                            sourceName: LockService.unlockSuccess ? "unlock" : "lock"
                                            iconSize: 15
                                            color: LockService.unlockSuccess
                                                ? Theme.ok
                                                : (LockService.isError
                                                    ? Theme.dangerText
                                                    : (passwordInput.activeFocus ? Theme.textSub : Theme.textMuted))

                                            Behavior on color {
                                                enabled: !Theme.reduceMotion
                                                ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic }
                                            }
                                        }

                                        AnimatedTextInput {
                                            id: passwordInput
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            Layout.fillHeight: true
                                            verticalAlignment: TextInput.AlignVCenter
                                            echoMode: TextInput.Password
                                            enabled: surface.inputOpen && !LockService.exiting
                                            textColor: Theme.text
                                            cursorColor: Theme.accent
                                            soundEnabled: !LockService.silentMode && LockService.sfxEnabled
                                            font.family: Theme.fontSans
                                            font.pixelSize: 13
                                            readOnly: LockService.authenticating || LockService.unlockSuccess || LockService.exiting
                                            clip: true

                                            onTextChanged: {
                                                if (text.length > 0) {
                                                    if (!surface.inputOpen && !LockService.exiting) {
                                                        surface.inputOpen = true;
                                                    }
                                                    LockService.clearError();
                                                    idleCollapseTimer.stop();
                                                } else if (surface.inputOpen && !LockService.authenticating && !LockService.isError && !LockService.unlockSuccess) {
                                                    idleCollapseTimer.restart();
                                                }
                                            }

                                            onAccepted: {
                                                if (text.length > 0) {
                                                    LockService.submitPassword(text);
                                                }
                                            }

                                            Keys.onEscapePressed: {
                                                if (!LockService.authenticating && !LockService.unlockSuccess) {
                                                    text = "";
                                                    LockService.clearError();
                                                    surface.inputOpen = false;
                                                    idleCollapseTimer.stop();
                                                    keyCatcher.forceActiveFocus();
                                                }
                                            }

                                            Text {
                                                anchors.fill: parent
                                                verticalAlignment: Text.AlignVCenter
                                                elide: Text.ElideRight
                                                opacity: passwordInput.text.length === 0 ? 1.0 : 0.0
                                                visible: opacity > 0.01
                                                text: {
                                                    if (LockService.unlockSuccess) return "Unlocked";
                                                    if (LockService.authenticating) return "Checking";
                                                    if (LockService.isError) return "Wrong password";
                                                    return "Password";
                                                }
                                                color: {
                                                    if (LockService.unlockSuccess) return Theme.ok;
                                                    if (LockService.isError) return Theme.dangerText;
                                                    if (LockService.authenticating) return Theme.textSub;
                                                    return Theme.textMuted;
                                                }
                                                font.family: Theme.fontSans
                                                font.pixelSize: 13
                                                font.weight: (LockService.unlockSuccess || LockService.isError) ? Font.DemiBold : Font.Normal

                                                Behavior on opacity {
                                                    enabled: !Theme.reduceMotion
                                                    NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
                                                }
                                                Behavior on color {
                                                    enabled: !Theme.reduceMotion
                                                    ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic }
                                                }
                                            }
                                        }

                                        // Concentric Submit Button (well r=17, pad=5 -> button 24x24, r=12)
                                        Rectangle {
                                            readonly property bool canSubmit: passwordInput.text.length > 0 && !LockService.authenticating && !LockService.unlockSuccess && !LockService.exiting
                                            Layout.preferredWidth: canSubmit ? 24 : 0
                                            Layout.preferredHeight: 24
                                            radius: 12
                                            clip: true
                                            opacity: canSubmit ? 1.0 : 0.0
                                            visible: opacity > 0.01 || canSubmit
                                            scale: submitMouse.pressed ? 0.90 : (canSubmit ? 1.0 : 0.75)
                                            color: submitMouse.containsMouse
                                                ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.86)
                                                : Theme.accent

                                            Behavior on Layout.preferredWidth {
                                                enabled: !Theme.reduceMotion
                                                NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
                                            }
                                            Behavior on opacity {
                                                enabled: !Theme.reduceMotion
                                                NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                                            }
                                            Behavior on scale {
                                                enabled: !Theme.reduceMotion
                                                NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot }
                                            }
                                            Behavior on color {
                                                enabled: !Theme.reduceMotion
                                                ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic }
                                            }

                                            SvgIcon {
                                                anchors.centerIn: parent
                                                sourceName: "arrow-right"
                                                iconSize: 12
                                                color: Theme.accentFg
                                            }

                                            MouseArea {
                                                id: submitMouse
                                                anchors.fill: parent
                                                enabled: parent.canSubmit
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: LockService.submitPassword(passwordInput.text)
                                            }
                                        }
                                    }
                                }

                                Item { width: 10; height: 1 }
                            }

                            // 3. Inline Volume / Brightness OSD Slot (shared with DynamicIsland)
                            IslandOsdSlot {
                                id: slotOsd
                                open: surface.hasLockOsd
                                kind: lockRoot.shellState ? lockRoot.shellState.osdKind : "vol"
                                value: lockRoot.shellState ? lockRoot.shellState.osdValue : 0
                                shownValue: surface.shownOsdVal
                            }

                            // 4. Inline Notification Bell Slot (1:1 parity with DynamicIsland)
                            IslandSlot {
                                id: slotNotif
                                open: surface.hasLockNotifBadge && !surface.hasLockOsd
                                maxSlotWidth: 64

                                Item {
                                    id: notifSlotBox
                                    width: 44
                                    height: Theme.islandHeight
                                    scale: notifSlotMouse.pressed ? 0.92 : 1.0

                                    Behavior on scale {
                                        NumberAnimation {
                                            duration: Theme.reduceMotion ? 90 : 140
                                            easing.type: Theme.reduceMotion ? Easing.OutCubic : Easing.OutBack
                                            easing.overshoot: Theme.reduceMotion ? 0.0 : Theme.springOvershoot
                                        }
                                    }

                                    SvgIcon {
                                        id: lockNotifBellIcon
                                        anchors.centerIn: parent
                                        sourceName: "bell"
                                        iconSize: 22
                                        color: surface.notifTrayOpen ? Theme.accent : Theme.text
                                    }

                                    Rectangle {
                                        width: 9
                                        height: 9
                                        radius: 4.5
                                        color: Theme.accent
                                        border.width: 2
                                        border.color: Theme.pillBg
                                        anchors.right: lockNotifBellIcon.right
                                        anchors.top: lockNotifBellIcon.top
                                        anchors.rightMargin: -1
                                        anchors.topMargin: -1
                                    }

                                    MouseArea {
                                        id: notifSlotMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: function(mouse) {
                                            LockService.activeScreenName = surface.screenName;
                                            if (NotificationService.historyList.length > 0) {
                                                surface.notifTrayOpen = !surface.notifTrayOpen;
                                            } else if (NotificationService.activeToast) {
                                                NotificationService.dismissToast();
                                            }
                                            if (!surface.inputOpen) keyCatcher.forceActiveFocus();
                                            mouse.accepted = true;
                                        }
                                    }
                                }
                            }
                        }

                        // Right Edge: Clock
                        Text {
                            id: clockLabel
                            anchors.right: parent.right
                            anchors.rightMargin: 24
                            anchors.verticalCenter: parent.verticalCenter
                            text: lockRoot.shellState.clockText
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 22
                            font.weight: Font.Bold
                        }
                    }
                }

                // Liquid Split Pill 1: Media Player (shared with DynamicIsland)
                IslandMediaPill {
                    id: mediaSlotWrap
                    z: 1
                    side: lockPillRow.mediaSide
                    x: side === "left" ? (lockPillRow.leftWidth - width) : (mainPill.x + mainPill.width)
                    open: surface.hasLockMedia
                    gooeyActive: gooSource.layer.enabled
                    animActive: LockService.sessionLocked && !LockService.exiting
                    lockMode: true
                    onHoveredChangedTo: function(isHovered) { surface.pillHovered = isHovered; }
                }

                // Liquid Split Pill 2: System Alerts (shared with DynamicIsland)
                IslandAlertPill {
                    id: alertSlotWrap
                    z: 0
                    side: lockPillRow.alertSide
                    x: side === "left"
                        ? (lockPillRow.leftWidth - width - (mediaSlotWrap.side === "left" ? mediaSlotWrap.width : 0))
                        : (mainPill.x + mainPill.width + (mediaSlotWrap.side === "right" ? mediaSlotWrap.width : 0))
                    open: surface.hasLockAlert
                    gooeyActive: gooSource.layer.enabled
                    alertMode: surface.lockAlertKind === "overheat" ? 1 : (surface.lockAlertKind === "charger" ? 3 : 2)
                    customText: lockRoot.shellState ? lockRoot.shellState.chargeText : "Charging"
                    customPositive: Boolean(lockRoot.shellState && lockRoot.shellState.chargeIsCharging)
                    interactive: false
                    onHoveredChangedTo: function(isHovered) { surface.pillHovered = isHovered; }
                }
                }
                }

                // Concentric Lock Notification Center (displayMode + cachedToast/cachedHistory + Translate slide)
                Rectangle {
                    id: lockNotifCard

                    readonly property bool liveListMode: surface.notifTrayOpen && NotificationService.historyList.length > 0
                    readonly property bool liveToastMode: !liveListMode && NotificationService.activeToast !== null
                    readonly property bool showNotifCard: LockService.showNotifications
                        && !LockService.exiting
                        && !surface.inputOpen
                        && (liveListMode || liveToastMode)

                    property string displayMode: "list" // frozen while fading out so content never snaps blank
                    property var cachedToast: null
                    property var cachedHistory: []
                    readonly property var shownToast: NotificationService.activeToast || cachedToast
                    readonly property var shownHistory: liveListMode ? NotificationService.historyList : cachedHistory

                    onLiveListModeChanged: {
                        if (liveListMode) {
                            displayMode = "list";
                            cachedHistory = NotificationService.historyList;
                        }
                    }
                    onLiveToastModeChanged: {
                        if (liveToastMode) {
                            displayMode = "toast";
                            cachedToast = NotificationService.activeToast;
                        }
                    }
                    Connections {
                        target: NotificationService
                        function onActiveToastChanged() {
                            if (NotificationService.activeToast) {
                                lockNotifCard.cachedToast = NotificationService.activeToast;
                            }
                        }
                        function onHistoryListChanged() {
                            if (NotificationService.historyList.length > 0) {
                                lockNotifCard.cachedHistory = NotificationService.historyList;
                            }
                        }
                    }
                    onOpacityChanged: {
                        if (opacity <= 0.01 && !showNotifCard) {
                            if (!liveToastMode && !NotificationService.activeToast) cachedToast = null;
                            if (!liveListMode && NotificationService.historyList.length === 0) cachedHistory = [];
                        }
                    }

                    readonly property real listTargetHeight: Math.min(340, Math.max(0, notifListView.contentHeight))
                    readonly property real modeTargetHeight: displayMode === "toast"
                        ? toastModeBox.implicitHeight
                        : (listHeaderRow.implicitHeight + 1 + listTargetHeight)

                    width: Math.min(372, surface.width - 48)
                    height: Math.max(48, modeTargetHeight)
                    radius: 22
                    color: Theme.pillBg
                    border.width: 1
                    border.color: Theme.borderSubtle
                    clip: true

                    readonly property color hairlineColor: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.08)

                    x: Math.round((surface.width - width) / 2)
                    readonly property real pillTopY: lockStageContainer.y + Theme.shaderPad
                    // Geometry anchor is decoupled from slideOffset so Top & Bottom bars never fight height vs y
                    y: surface.isBottom
                        ? Math.round(pillTopY - height - 10)
                        : Math.round(pillTopY + Theme.islandHeight + 10)

                    property real slideOffset: showNotifCard ? 0 : (surface.isBottom ? 12 : -12)
                    transform: Translate { y: Theme.reduceMotion ? 0 : lockNotifCard.slideOffset }
                    opacity: showNotifCard ? 1.0 : 0.0
                    scale: showNotifCard ? 1.0 : 0.96
                    transformOrigin: surface.isBottom ? Item.Bottom : Item.Top
                    visible: opacity > 0.01

                    Behavior on height {
                        enabled: !Theme.reduceMotion && lockNotifCard.visible
                        NumberAnimation { duration: Math.round(Theme.smoothMs * 0.85); easing.type: Easing.OutCubic }
                    }
                    Behavior on slideOffset {
                        enabled: !Theme.reduceMotion
                        NumberAnimation {
                            duration: lockNotifCard.showNotifCard ? Math.round(Theme.springMs * 0.8) : Math.round(Theme.smoothMs * 0.75)
                            easing.type: lockNotifCard.showNotifCard ? Easing.OutBack : Easing.OutCubic
                            easing.overshoot: 0.75
                        }
                    }
                    Behavior on opacity {
                        NumberAnimation { duration: Theme.reduceMotion ? 90 : 180; easing.type: Easing.OutCubic }
                    }
                    Behavior on scale {
                        enabled: !Theme.reduceMotion
                        NumberAnimation {
                            duration: lockNotifCard.showNotifCard ? Math.round(Theme.springMs * 0.8) : Math.round(Theme.smoothMs * 0.75)
                            easing.type: lockNotifCard.showNotifCard ? Easing.OutBack : Easing.OutCubic
                            easing.overshoot: 0.75
                        }
                    }

                    HoverHandler {
                        onHoveredChanged: {
                            if (lockNotifCard.liveToastMode) {
                                if (hovered) NotificationService.pauseToastTimer();
                                else NotificationService.resumeToastTimer();
                            }
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        onClicked: function(mouse) { mouse.accepted = true; }
                    }

                    // ── MODE A: GROUPED SHEET (flat panel + 1px hairlines, zero box-in-box) ──
                    ColumnLayout {
                        id: listModeBox
                        anchors.fill: parent
                        spacing: 0
                        opacity: lockNotifCard.displayMode === "list" ? 1.0 : 0.0
                        visible: opacity > 0.01

                        Behavior on opacity {
                            NumberAnimation { duration: Theme.reduceMotion ? 80 : 160; easing.type: Easing.OutCubic }
                        }

                        RowLayout {
                            id: listHeaderRow
                            Layout.fillWidth: true
                            Layout.preferredHeight: 42
                            Layout.leftMargin: 14
                            Layout.rightMargin: 10
                            spacing: 6

                            Text {
                                text: "Notifications"
                                color: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                            }

                            Text {
                                text: String(lockNotifCard.shownHistory.length)
                                color: Theme.textMuted
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                                font.weight: Font.Medium
                            }

                            SvgIcon {
                                visible: LockService.hideNotifContent
                                sourceName: "eye-off"
                                iconSize: 12
                                color: Theme.textMuted
                                Layout.leftMargin: 2
                            }

                            Item { Layout.fillWidth: true }

                            UI.Button {
                                visible: lockNotifCard.shownHistory.length > 0
                                text: "Clear all"
                                fontSize: 11
                                horizontalPadding: 9
                                verticalPadding: 3
                                fixedHeight: 26
                                radius: 7
                                variant: "subtle"
                                onClicked: {
                                    NotificationService.clearAll();
                                    surface.notifTrayOpen = false;
                                    if (!surface.inputOpen) keyCatcher.forceActiveFocus();
                                }
                            }

                            UI.Button {
                                iconName: "close"
                                iconSize: 13
                                fixedWidth: 26
                                fixedHeight: 26
                                radius: 7
                                variant: "subtle"
                                onClicked: {
                                    surface.notifTrayOpen = false;
                                    if (!surface.inputOpen) keyCatcher.forceActiveFocus();
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 1
                            color: lockNotifCard.hairlineColor
                        }

                        ListView {
                            id: notifListView
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            spacing: 0
                            boundsBehavior: Flickable.StopAtBounds
                            model: lockNotifCard.shownHistory

                            add: Transition {
                                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Theme.reduceMotion ? 80 : 180; easing.type: Easing.OutCubic }
                                NumberAnimation { property: "scale"; from: 0.97; to: 1.0; duration: Theme.reduceMotion ? 80 : 200; easing.type: Easing.OutCubic }
                            }
                            displaced: Transition {
                                NumberAnimation { properties: "y"; duration: Theme.reduceMotion ? 80 : 220; easing.type: Easing.OutCubic }
                            }

                            delegate: Item {
                                id: notifRowWrap
                                required property var modelData
                                required property int index
                                property bool removing: false

                                readonly property bool hasAppIcon: !LockService.hideNotifContent && Boolean(modelData && modelData.appIcon)

                                width: notifListView.width
                                height: itemRow.implicitHeight + 20
                                clip: true

                                Timer {
                                    id: dismissDelayTimer
                                    interval: Theme.reduceMotion ? 40 : 180
                                    repeat: false
                                    onTriggered: {
                                        if (notifRowWrap.modelData) {
                                            NotificationService.dismissById(notifRowWrap.modelData.id);
                                        }
                                        if (!surface.inputOpen) keyCatcher.forceActiveFocus();
                                    }
                                }

                                Rectangle {
                                    id: notifItemCard
                                    width: parent.width
                                    height: parent.height
                                    color: itemHover.hovered ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.045) : "transparent"
                                    opacity: notifRowWrap.removing ? 0.0 : 1.0
                                    x: notifRowWrap.removing ? 18 : 0
                                    scale: itemTap.pressed ? 0.99 : 1.0

                                    Behavior on x {
                                        enabled: !Theme.reduceMotion
                                        NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                                    }
                                    Behavior on opacity {
                                        NumberAnimation { duration: Theme.reduceMotion ? 60 : 160; easing.type: Easing.OutCubic }
                                    }
                                    Behavior on color {
                                        enabled: !Theme.reduceMotion
                                        ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic }
                                    }
                                    Behavior on scale {
                                        enabled: !Theme.reduceMotion
                                        NumberAnimation { duration: 140; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot }
                                    }

                                    // 1px hairline separator between rows
                                    Rectangle {
                                        visible: notifRowWrap.index > 0
                                        anchors.top: parent.top
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        height: 1
                                        color: lockNotifCard.hairlineColor
                                    }

                                    HoverHandler { id: itemHover }
                                    TapHandler { id: itemTap }

                                    RowLayout {
                                        id: itemRow
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.leftMargin: 14
                                        anchors.rightMargin: 10
                                        spacing: 12

                                        // Borderless 32x32 icon well
                                        Rectangle {
                                            Layout.preferredWidth: 32
                                            Layout.preferredHeight: 32
                                            Layout.alignment: Qt.AlignTop
                                            Layout.topMargin: 2
                                            radius: 9
                                            clip: true
                                            color: Theme.surfaceRaised

                                            IconImage {
                                                anchors.centerIn: parent
                                                width: 18
                                                height: 18
                                                implicitSize: 18
                                                mipmap: true
                                                source: notifRowWrap.hasAppIcon ? notifRowWrap.modelData.appIcon : ""
                                                visible: notifRowWrap.hasAppIcon
                                            }

                                            SvgIcon {
                                                anchors.centerIn: parent
                                                sourceName: LockService.hideNotifContent ? "lock" : "bell"
                                                iconSize: 14
                                                color: LockService.hideNotifContent ? Theme.textMuted : Theme.textSub
                                                visible: !notifRowWrap.hasAppIcon
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            spacing: 2

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                spacing: 8

                                                Text {
                                                    Layout.fillWidth: true
                                                    Layout.minimumWidth: 0
                                                    text: LockService.hideNotifContent
                                                        ? "New notification"
                                                        : (notifRowWrap.modelData ? (notifRowWrap.modelData.summary || "Notification") : "")
                                                    color: Theme.text
                                                    font.family: Theme.fontSans
                                                    font.pixelSize: 13
                                                    font.weight: Font.DemiBold
                                                    elide: Text.ElideRight
                                                }

                                                Text {
                                                    text: notifRowWrap.modelData ? (notifRowWrap.modelData.timeText || "now") : "now"
                                                    color: Theme.textMuted
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 11
                                                }
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                visible: LockService.hideNotifContent || Boolean(notifRowWrap.modelData && notifRowWrap.modelData.body !== "")
                                                text: LockService.hideNotifContent
                                                    ? "Content hidden on lock screen"
                                                    : (notifRowWrap.modelData ? notifRowWrap.modelData.body : "")
                                                color: LockService.hideNotifContent ? Theme.textMuted : Theme.textSub
                                                font.family: Theme.fontSans
                                                font.pixelSize: 12
                                                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                                                maximumLineCount: 2
                                                elide: Text.ElideRight
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                text: notifRowWrap.modelData ? (notifRowWrap.modelData.appName || "System") : ""
                                                color: Theme.textMuted
                                                font.family: Theme.fontSans
                                                font.pixelSize: 11
                                                elide: Text.ElideRight
                                            }
                                        }

                                        UI.Button {
                                            Layout.alignment: Qt.AlignTop
                                            iconName: "close"
                                            iconSize: 12
                                            fixedWidth: 24
                                            fixedHeight: 24
                                            radius: 6
                                            variant: "subtle"
                                            opacity: (itemHover.hovered || notifRowWrap.removing) ? 1.0 : 0.45
                                            Behavior on opacity {
                                                enabled: !Theme.reduceMotion
                                                NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
                                            }
                                            onClicked: {
                                                if (!notifRowWrap.removing) {
                                                    notifRowWrap.removing = true;
                                                    dismissDelayTimer.restart();
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ── MODE B: ACTIVE TOAST (matching flat Grouped Sheet language) ──
                    ColumnLayout {
                        id: toastModeBox
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        spacing: 0
                        opacity: lockNotifCard.displayMode === "toast" ? 1.0 : 0.0
                        visible: opacity > 0.01

                        readonly property bool hasToastIcon: !LockService.hideNotifContent && Boolean(lockNotifCard.shownToast && lockNotifCard.shownToast.appIcon)

                        Behavior on opacity {
                            NumberAnimation { duration: Theme.reduceMotion ? 80 : 160; easing.type: Easing.OutCubic }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: 14
                            Layout.rightMargin: 14
                            Layout.topMargin: 12
                            Layout.bottomMargin: 12
                            spacing: 12

                            Rectangle {
                                Layout.preferredWidth: 34
                                Layout.preferredHeight: 34
                                Layout.alignment: Qt.AlignTop
                                Layout.topMargin: 2
                                radius: 9
                                clip: true
                                color: Theme.surfaceRaised

                                IconImage {
                                    anchors.centerIn: parent
                                    width: 20
                                    height: 20
                                    implicitSize: 20
                                    mipmap: true
                                    source: toastModeBox.hasToastIcon ? lockNotifCard.shownToast.appIcon : ""
                                    visible: toastModeBox.hasToastIcon
                                }

                                SvgIcon {
                                    anchors.centerIn: parent
                                    sourceName: LockService.hideNotifContent ? "lock" : "bell"
                                    iconSize: 15
                                    color: LockService.hideNotifContent ? Theme.textMuted : Theme.textSub
                                    visible: !toastModeBox.hasToastIcon
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: 2

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    spacing: 8

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: LockService.hideNotifContent
                                            ? "New notification"
                                            : (lockNotifCard.shownToast ? (lockNotifCard.shownToast.summary || "Notification") : "")
                                        color: Theme.text
                                        font.family: Theme.fontSans
                                        font.pixelSize: 13
                                        font.weight: Font.DemiBold
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        text: lockNotifCard.shownToast ? (lockNotifCard.shownToast.timeText || "now") : "now"
                                        color: Theme.textMuted
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                    }
                                }

                                Text {
                                    visible: LockService.hideNotifContent || Boolean(lockNotifCard.shownToast && lockNotifCard.shownToast.body !== "")
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: LockService.hideNotifContent
                                        ? "Content hidden on lock screen"
                                        : (lockNotifCard.shownToast ? lockNotifCard.shownToast.body : "")
                                    color: LockService.hideNotifContent ? Theme.textMuted : Theme.textSub
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                                    maximumLineCount: 3
                                    elide: Text.ElideRight
                                }

                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: lockNotifCard.shownToast ? (lockNotifCard.shownToast.appName || "System") : ""
                                    color: Theme.textMuted
                                    font.family: Theme.fontSans
                                    font.pixelSize: 11
                                    elide: Text.ElideRight
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 1
                            color: lockNotifCard.hairlineColor
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: 8
                            Layout.rightMargin: 8
                            Layout.topMargin: 6
                            Layout.bottomMargin: 6
                            spacing: 6

                            UI.Button {
                                visible: NotificationService.historyList.length > 1
                                fillWidth: true
                                fixedHeight: 28
                                radius: 7
                                variant: "subtle"
                                iconName: "bell"
                                iconSize: 13
                                text: "View all  " + NotificationService.historyList.length
                                onClicked: {
                                    NotificationService.dismissToast();
                                    surface.notifTrayOpen = true;
                                    if (!surface.inputOpen) keyCatcher.forceActiveFocus();
                                }
                            }

                            UI.Button {
                                fillWidth: true
                                fixedHeight: 28
                                radius: 7
                                variant: "subtle"
                                iconName: "close"
                                iconSize: 13
                                text: "Dismiss"
                                onClicked: {
                                    NotificationService.dismissToast();
                                    if (!surface.inputOpen) keyCatcher.forceActiveFocus();
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
