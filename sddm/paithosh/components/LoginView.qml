import QtQuick
import QtQuick.Layouts
import ".."

Item {
    id: root

    property var sessionsModel: null
    property var usersModel: null
    property string backgroundSource: ""
    property string barPosition: "top"
    property int dimOpacity: 36

    property bool authenticating: false
    property bool isError: false
    property bool loginSuccess: false
    property bool inputOpen: false
    property bool sessionPopoverOpen: false
    property bool powerPopoverOpen: false
    property bool userPopoverOpen: false
    property bool pillHovered: false

    property int selectedSessionIndex: 0
    property string selectedUser: ""
    property real shakeX: 0
    property string clockText: Qt.formatTime(new Date(), "hh:mm")

    readonly property bool isBottom: root.barPosition === "bottom"
    readonly property bool anyPopoverOpen: sessionPopoverOpen || powerPopoverOpen || userPopoverOpen

    signal loginRequested(string user, string password, int sessionIndex)
    signal suspendRequested()
    signal rebootRequested()
    signal powerOffRequested()

    function sessionIconFor(name, file) {
        const s = (String(name || "") + " " + String(file || "")).toLowerCase();
        if (s.indexOf("paithosh") !== -1 || s.indexOf("paisho") !== -1) return "paithosh";
        if (s.indexOf("hypr") !== -1) return "layers";
        if (s.indexOf("plasma") !== -1 || s.indexOf("kde") !== -1) return "monitor";
        return "terminal";
    }

    function sessionProtocolFor(file) {
        const f = String(file || "").toLowerCase();
        if (f.indexOf("xsession") !== -1 || f.indexOf("x11") !== -1) return "X11";
        return "Wayland";
    }

    function activeSessionName() {
        const item = sessionListRepeater.itemAt(selectedSessionIndex);
        if (item && item.sessionName) return item.sessionName;
        if (sessionListRepeater.count > 0) {
            const first = sessionListRepeater.itemAt(0);
            if (first && first.sessionName) return first.sessionName;
        }
        return "Session";
    }

    function activeSessionIcon() {
        const item = sessionListRepeater.itemAt(selectedSessionIndex);
        if (item) return sessionIconFor(item.sessionName, item.sessionFile);
        return "terminal";
    }

    function activeUserName() {
        if (selectedUser !== "") return selectedUser;
        if (usersModel && usersModel.lastUser && String(usersModel.lastUser) !== "") {
            return String(usersModel.lastUser);
        }
        const first = userListRepeater.itemAt(0);
        if (first && first.userName) return first.userName;
        return "User";
    }

    function setInputOpen(open) {
        if (loginSuccess) return;
        inputOpen = open;
        if (open) {
            sessionPopoverOpen = false;
            powerPopoverOpen = false;
            userPopoverOpen = false;
            idleCollapseTimer.restart();
            Qt.callLater(function() {
                passwordInput.forceActiveFocus();
            });
        } else {
            passwordInput.focus = false;
            idleCollapseTimer.stop();
            keyCatcher.forceActiveFocus();
        }
    }

    function toggleSessionPopover() {
        if (loginSuccess) return;
        const next = !sessionPopoverOpen;
        sessionPopoverOpen = next;
        if (next) {
            powerPopoverOpen = false;
            userPopoverOpen = false;
        }
        if (!inputOpen) keyCatcher.forceActiveFocus();
    }

    function togglePowerPopover() {
        if (loginSuccess) return;
        const next = !powerPopoverOpen;
        powerPopoverOpen = next;
        if (next) {
            sessionPopoverOpen = false;
            userPopoverOpen = false;
        }
        if (!inputOpen) keyCatcher.forceActiveFocus();
    }

    function toggleUserPopover() {
        if (loginSuccess || userListRepeater.count <= 1) return;
        const next = !userPopoverOpen;
        userPopoverOpen = next;
        if (next) {
            sessionPopoverOpen = false;
            powerPopoverOpen = false;
        }
        if (!inputOpen) keyCatcher.forceActiveFocus();
    }

    function selectSession(idx) {
        if (idx >= 0 && idx < sessionListRepeater.count) {
            selectedSessionIndex = idx;
        }
        sessionPopoverOpen = false;
        if (inputOpen) {
            Qt.callLater(function() { passwordInput.forceActiveFocus(); });
        } else {
            keyCatcher.forceActiveFocus();
        }
    }

    function selectUser(name) {
        selectedUser = name;
        userPopoverOpen = false;
        if (inputOpen) {
            Qt.callLater(function() { passwordInput.forceActiveFocus(); });
        } else {
            keyCatcher.forceActiveFocus();
        }
    }

    function submitCurrentPassword() {
        if (passwordInput.text.length === 0 || authenticating || loginSuccess) return;
        authenticating = true;
        isError = false;
        errorResetTimer.stop();
        authWatchdogTimer.restart();
        loginRequested(activeUserName(), passwordInput.text, Math.max(0, selectedSessionIndex));
    }

    function triggerAuthError() {
        authWatchdogTimer.stop();
        authenticating = false;
        loginSuccess = false;
        isError = true;
        passwordInput.text = "";
        inputOpen = true;
        sessionPopoverOpen = false;
        powerPopoverOpen = false;
        userPopoverOpen = false;
        shakeAnim.restart();
        errorResetTimer.restart();
        Qt.callLater(function() {
            passwordInput.forceActiveFocus();
        });
    }

    function triggerAuthSuccess() {
        authWatchdogTimer.stop();
        authenticating = false;
        isError = false;
        errorResetTimer.stop();
        loginSuccess = true;
        passwordInput.text = "";
        sessionPopoverOpen = false;
        powerPopoverOpen = false;
        userPopoverOpen = false;
    }

    function clearError() {
        if (isError) {
            isError = false;
            errorResetTimer.stop();
        }
    }

    function setPasswordText(txt) {
        if (!inputOpen) setInputOpen(true);
        passwordInput.text = txt;
        passwordInput.cursorPosition = passwordInput.text.length;
    }

    function defaultSessionIndex() {
        for (let i = 0; i < sessionListRepeater.count; i++) {
            const item = sessionListRepeater.itemAt(i);
            if (!item) continue;
            const s = (String(item.sessionName || "") + " " + String(item.sessionFile || "")).toLowerCase();
            if (s.indexOf("paithosh") !== -1 || s.indexOf("paisho") !== -1) return i;
        }
        return (sessionsModel && sessionsModel.lastIndex >= 0) ? sessionsModel.lastIndex : 0;
    }

    function resetState() {
        authWatchdogTimer.stop();
        authenticating = false;
        isError = false;
        loginSuccess = false;
        errorResetTimer.stop();
        idleCollapseTimer.stop();
        passwordInput.text = "";
        inputOpen = false;
        sessionPopoverOpen = false;
        powerPopoverOpen = false;
        userPopoverOpen = false;
        selectedSessionIndex = defaultSessionIndex();
        selectedUser = "";
        keyCatcher.forceActiveFocus();
    }

    Component.onCompleted: {
        selectedSessionIndex = defaultSessionIndex();
        Qt.callLater(function() {
            keyCatcher.forceActiveFocus();
        });
    }

    Timer {
        interval: 5000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.clockText = Qt.formatTime(new Date(), "hh:mm")
    }

    Timer {
        id: idleCollapseTimer
        interval: 6000
        repeat: false
        onTriggered: {
            if (root.inputOpen && passwordInput.text.length === 0 && !root.authenticating && !root.isError && !root.loginSuccess) {
                root.setInputOpen(false);
            }
        }
    }

    Timer {
        id: errorResetTimer
        interval: 2200
        repeat: false
        onTriggered: root.isError = false
    }

    Timer {
        id: authWatchdogTimer
        interval: 10000
        repeat: false
        onTriggered: {
            if (root.authenticating) {
                root.triggerAuthError();
            }
        }
    }

    SequentialAnimation {
        id: shakeAnim
        NumberAnimation { target: root; property: "shakeX"; to: -10; duration: 45; easing.type: Easing.OutCubic }
        NumberAnimation { target: root; property: "shakeX"; to: 10; duration: 55; easing.type: Easing.OutCubic }
        NumberAnimation { target: root; property: "shakeX"; to: -7; duration: 50; easing.type: Easing.OutCubic }
        NumberAnimation { target: root; property: "shakeX"; to: 7; duration: 50; easing.type: Easing.OutCubic }
        NumberAnimation { target: root; property: "shakeX"; to: -3; duration: 45; easing.type: Easing.OutCubic }
        NumberAnimation { target: root; property: "shakeX"; to: 0; duration: 55; easing.type: Easing.OutCubic }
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
            if (root.loginSuccess) {
                event.accepted = true;
                return;
            }

            if (event.key === Qt.Key_F2 || (event.key === Qt.Key_S && (event.modifiers & Qt.AltModifier))) {
                root.toggleSessionPopover();
                event.accepted = true;
                return;
            }

            if (event.key === Qt.Key_Escape) {
                if (root.anyPopoverOpen) {
                    root.sessionPopoverOpen = false;
                    root.powerPopoverOpen = false;
                    root.userPopoverOpen = false;
                    event.accepted = true;
                    return;
                }
                if (root.inputOpen && !root.authenticating) {
                    passwordInput.text = "";
                    root.clearError();
                    root.setInputOpen(false);
                    event.accepted = true;
                    return;
                }
            }

            if (root.sessionPopoverOpen) {
                if (event.key === Qt.Key_Down) {
                    if (sessionListRepeater.count > 0) {
                        root.selectedSessionIndex = (root.selectedSessionIndex + 1) % sessionListRepeater.count;
                    }
                    event.accepted = true;
                    return;
                }
                if (event.key === Qt.Key_Up) {
                    if (sessionListRepeater.count > 0) {
                        root.selectedSessionIndex = (root.selectedSessionIndex - 1 + sessionListRepeater.count) % sessionListRepeater.count;
                    }
                    event.accepted = true;
                    return;
                }
                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    root.sessionPopoverOpen = false;
                    event.accepted = true;
                    return;
                }
            }

            if (!root.inputOpen) {
                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                    root.setInputOpen(true);
                    event.accepted = true;
                    return;
                }
                if (event.text.length > 0 &&
                    !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) &&
                    event.key !== Qt.Key_Escape &&
                    event.key !== Qt.Key_Backspace &&
                    event.key !== Qt.Key_Tab) {
                    root.clearError();
                    root.setPasswordText(event.text);
                    idleCollapseTimer.stop();
                    event.accepted = true;
                }
            }
        }

        // 1. Base Theme Surface Backdrop
        Rectangle {
            anchors.fill: parent
            color: SddmTheme.surfaceBg

            Behavior on color {
                ColorAnimation { duration: SddmTheme.smoothMs; easing.type: Easing.OutCubic }
            }
        }

        // 2. Optional Wallpaper Layer
        Image {
            anchors.fill: parent
            source: root.backgroundSource
            fillMode: Image.PreserveAspectCrop
            asynchronous: false
            cache: true
            smooth: true
            visible: root.backgroundSource !== ""
        }

        // 3. Subtle Dim Scrim (+0.12 while typing / popover open)
        Rectangle {
            anchors.fill: parent
            color: SddmTheme.pillBg
            readonly property real baseDim: root.dimOpacity / 100.0
            opacity: ((root.inputOpen || root.anyPopoverOpen) && !root.loginSuccess)
                ? Math.min(0.82, baseDim + 0.12)
                : baseDim

            Behavior on opacity {
                NumberAnimation { duration: SddmTheme.smoothMs; easing.type: Easing.OutCubic }
            }
            Behavior on color {
                ColorAnimation { duration: SddmTheme.smoothMs; easing.type: Easing.OutCubic }
            }
        }

        // 4. Backdrop Click Dismissal
        MouseArea {
            anchors.fill: parent
            onClicked: {
                if (root.anyPopoverOpen) {
                    root.sessionPopoverOpen = false;
                    root.powerPopoverOpen = false;
                    root.userPopoverOpen = false;
                    if (!root.inputOpen) keyCatcher.forceActiveFocus();
                    return;
                }
                if (root.inputOpen && passwordInput.text.length === 0 && !root.authenticating) {
                    root.setInputOpen(false);
                } else if (root.inputOpen) {
                    passwordInput.forceActiveFocus();
                }
            }
        }

        // 5. Statusbar Login Stage (mainPill + sessionPill + powerPill)
        Item {
            id: stageContainer

            property real animatedEdgeOffset: (root.pillHovered || root.inputOpen || root.anyPopoverOpen)
                ? SddmTheme.topOffsetHover
                : SddmTheme.topOffsetRest

            Behavior on animatedEdgeOffset {
                NumberAnimation { duration: SddmTheme.smoothMs; easing.type: Easing.OutCubic }
            }

            anchors.horizontalCenter: parent.horizontalCenter
            width: pillRow.width
            height: SddmTheme.islandHeight
            y: root.isBottom
                ? Math.round(root.height - height - animatedEdgeOffset)
                : Math.round(animatedEdgeOffset)

            transform: Translate { x: root.shakeX }

            Row {
                id: pillRow
                spacing: SddmTheme.splitGap
                height: SddmTheme.islandHeight

                // ── MAIN ISLAND PILL (User + Lock/Password + Clock) ──
                AdaptiveClipRect {
                    id: mainPill

                    readonly property real slotsTargetWidth: slotLockedIcon.targetWidth + slotPassword.targetWidth
                    readonly property real maxAllowedWidth: Math.max(280, root.width - sessionPill.width - powerPill.width - SddmTheme.splitGap * 2 - 48)

                    height: SddmTheme.islandHeight
                    width: Math.max(280, Math.min(maxAllowedWidth, Math.ceil(userAnchor.implicitWidth + slotsTargetWidth + clockLabel.implicitWidth + 80)))
                    radius: SddmTheme.islandRadius
                    color: SddmTheme.pillBg
                    border.width: 1
                    border.color: {
                        if (root.loginSuccess) return Qt.rgba(SddmTheme.ok.r, SddmTheme.ok.g, SddmTheme.ok.b, 0.55);
                        if (root.isError) return Qt.rgba(SddmTheme.danger.r, SddmTheme.danger.g, SddmTheme.danger.b, 0.55);
                        if (root.inputOpen) return Qt.rgba(SddmTheme.accent.r, SddmTheme.accent.g, SddmTheme.accent.b, 0.45);
                        return SddmTheme.borderSubtle;
                    }

                    Behavior on width {
                        NumberAnimation {
                            duration: Math.round(SddmTheme.springMs * 0.65)
                            easing.type: SddmTheme.motionEasing
                            easing.overshoot: SddmTheme.reduceMotion ? 0.0 : 1.25
                        }
                    }
                    Behavior on border.color {
                        ColorAnimation { duration: 160; easing.type: Easing.OutCubic }
                    }
                    Behavior on color {
                        ColorAnimation { duration: SddmTheme.smoothMs; easing.type: Easing.OutCubic }
                    }

                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        propagateComposedEvents: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: root.pillHovered = true
                        onExited: root.pillHovered = false
                        onClicked: function(mouse) {
                            if (!root.inputOpen && !root.loginSuccess) {
                                root.setInputOpen(true);
                                mouse.accepted = true;
                            } else {
                                passwordInput.forceActiveFocus();
                                mouse.accepted = false;
                            }
                        }
                    }

                    Item {
                        anchors.fill: parent

                        // Left Anchor: User Identity (clickable if multiple users)
                        Rectangle {
                            id: userAnchor
                            anchors.left: parent.left
                            anchors.leftMargin: 16
                            anchors.verticalCenter: parent.verticalCenter
                            height: 32
                            radius: 16
                            clip: true
                            implicitWidth: Math.min(148, userRow.implicitWidth + 16)
                            width: implicitWidth
                            color: (userListRepeater.count > 1 && userMouse.containsMouse)
                                ? SddmTheme.cardHover
                                : (root.userPopoverOpen ? SddmTheme.cardBg : "transparent")
                            scale: (userListRepeater.count > 1 && userMouse.pressed) ? 0.94 : 1.0

                            Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                            Behavior on scale { NumberAnimation { duration: 160; easing.type: SddmTheme.motionEasing; easing.overshoot: SddmTheme.springOvershoot } }

                            Row {
                                id: userRow
                                anchors.centerIn: parent
                                spacing: 6

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: root.activeUserName()
                                    color: SddmTheme.text
                                    font.family: SddmTheme.fontSans
                                    font.pixelSize: 15
                                    font.weight: Font.Bold
                                    elide: Text.ElideRight
                                    width: Math.min(implicitWidth, 106)
                                }

                                SvgIcon {
                                    visible: userListRepeater.count > 1
                                    anchors.verticalCenter: parent.verticalCenter
                                    sourceName: "chevron-right"
                                    iconSize: 12
                                    color: SddmTheme.textSub
                                    rotation: root.userPopoverOpen ? 90 : 0
                                    Behavior on rotation {
                                        NumberAnimation { duration: SddmTheme.smoothMs; easing.type: Easing.OutCubic }
                                    }
                                }
                            }

                            MouseArea {
                                id: userMouse
                                anchors.fill: parent
                                enabled: userListRepeater.count > 1 && !root.loginSuccess
                                hoverEnabled: true
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: function(mouse) {
                                    root.toggleUserPopover();
                                    mouse.accepted = true;
                                }
                            }
                        }

                        // Center Expanding Slots
                        Row {
                            id: centerSlotsRow
                            x: Math.round(userAnchor.x + userAnchor.width + Math.max(10, (clockLabel.x - (userAnchor.x + userAnchor.width) - width) / 2))
                            y: Math.round((parent.height - height) / 2)
                            width: Math.min(implicitWidth, Math.max(0, clockLabel.x - (userAnchor.x + userAnchor.width) - 20))
                            height: SddmTheme.islandHeight
                            spacing: 0
                            clip: true

                            // Slot 1: Idle Lock Icon
                            IslandSlot {
                                id: slotLockedIcon
                                open: !root.inputOpen && !root.loginSuccess
                                maxSlotWidth: 52

                                Item {
                                    width: 36
                                    height: SddmTheme.islandHeight
                                    SvgIcon {
                                        anchors.centerIn: parent
                                        sourceName: "lock"
                                        iconSize: 16
                                        color: SddmTheme.textSub
                                    }
                                }
                            }

                            // Slot 2: Inline Concentric Password Input
                            IslandSlot {
                                id: slotPassword
                                open: root.inputOpen || root.loginSuccess
                                maxSlotWidth: 330

                                Item { width: 10; height: 1 }

                                SvgIcon {
                                    id: lockStateIcon
                                    anchors.verticalCenter: parent.verticalCenter
                                    sourceName: root.loginSuccess ? "unlock" : "lock"
                                    iconSize: 15
                                    color: root.loginSuccess
                                        ? SddmTheme.ok
                                        : (root.isError ? SddmTheme.dangerText : SddmTheme.text)

                                    Behavior on color {
                                        ColorAnimation { duration: 160; easing.type: Easing.OutCubic }
                                    }

                                    SequentialAnimation on opacity {
                                        running: root.authenticating && !SddmTheme.reduceMotion
                                        loops: Animation.Infinite
                                        onRunningChanged: {
                                            if (!running) lockStateIcon.opacity = 1.0;
                                        }
                                        NumberAnimation { to: 0.35; duration: 550; easing.type: Easing.InOutSine }
                                        NumberAnimation { to: 1.0; duration: 550; easing.type: Easing.InOutSine }
                                    }
                                }

                                Item { width: 8; height: 1 }

                                // Concentric Password Well (pill r=26, padY=10 -> well H=34, r=17)
                                Rectangle {
                                    id: passwordWell
                                    anchors.verticalCenter: parent.verticalCenter
                                    height: 34
                                    width: Math.min(248, Math.max(188, 188 + passwordInput.text.length * 4))
                                    radius: 17
                                    clip: true
                                    color: Qt.rgba(SddmTheme.text.r, SddmTheme.text.g, SddmTheme.text.b, passwordInput.activeFocus ? 0.11 : 0.07)
                                    border.width: 1
                                    border.color: {
                                        if (root.loginSuccess) return Qt.rgba(SddmTheme.ok.r, SddmTheme.ok.g, SddmTheme.ok.b, 0.55);
                                        if (root.isError) return Qt.rgba(SddmTheme.danger.r, SddmTheme.danger.g, SddmTheme.danger.b, 0.55);
                                        if (passwordInput.activeFocus) return Qt.rgba(SddmTheme.accent.r, SddmTheme.accent.g, SddmTheme.accent.b, 0.40);
                                        return SddmTheme.borderSubtle;
                                    }

                                    Behavior on width {
                                        NumberAnimation {
                                            duration: SddmTheme.reduceMotion ? 0 : 240
                                            easing.type: SddmTheme.motionEasing
                                            easing.overshoot: SddmTheme.reduceMotion ? 0.0 : 1.0
                                        }
                                    }
                                    Behavior on color {
                                        ColorAnimation { duration: 160; easing.type: Easing.OutCubic }
                                    }
                                    Behavior on border.color {
                                        ColorAnimation { duration: 160; easing.type: Easing.OutCubic }
                                    }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 12
                                        anchors.rightMargin: 5
                                        spacing: 6

                                        AnimatedTextInput {
                                            id: passwordInput
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            Layout.fillHeight: true
                                            verticalAlignment: TextInput.AlignVCenter
                                            echoMode: TextInput.Password
                                            enabled: root.inputOpen && !root.loginSuccess
                                            textColor: SddmTheme.text
                                            font.family: SddmTheme.fontMono
                                            font.pixelSize: 15
                                            readOnly: root.authenticating || root.loginSuccess
                                            clip: true

                                            onTextChanged: {
                                                if (text.length > 0) {
                                                    if (!root.inputOpen && !root.loginSuccess) {
                                                        root.inputOpen = true;
                                                    }
                                                    root.clearError();
                                                    idleCollapseTimer.stop();
                                                } else if (root.inputOpen && !root.authenticating && !root.isError && !root.loginSuccess) {
                                                    idleCollapseTimer.restart();
                                                }
                                            }

                                            onAccepted: root.submitCurrentPassword()

                                            Keys.onEscapePressed: {
                                                if (root.anyPopoverOpen) {
                                                    root.sessionPopoverOpen = false;
                                                    root.powerPopoverOpen = false;
                                                    root.userPopoverOpen = false;
                                                    return;
                                                }
                                                if (!root.authenticating && !root.loginSuccess) {
                                                    text = "";
                                                    root.clearError();
                                                    root.setInputOpen(false);
                                                }
                                            }

                                            Text {
                                                anchors.fill: parent
                                                verticalAlignment: Text.AlignVCenter
                                                elide: Text.ElideRight
                                                visible: passwordInput.text.length === 0
                                                text: {
                                                    if (root.loginSuccess) return "Unlocked";
                                                    if (root.authenticating) return "Checking...";
                                                    if (root.isError) return "Wrong password";
                                                    return "Password";
                                                }
                                                color: {
                                                    if (root.loginSuccess) return SddmTheme.ok;
                                                    if (root.isError) return SddmTheme.dangerText;
                                                    if (root.authenticating) return SddmTheme.textSub;
                                                    return SddmTheme.textMuted;
                                                }
                                                font.family: SddmTheme.fontSans
                                                font.pixelSize: 13
                                                font.weight: (root.loginSuccess || root.isError) ? Font.DemiBold : Font.Normal

                                                Behavior on color {
                                                    ColorAnimation { duration: 160; easing.type: Easing.OutCubic }
                                                }
                                            }
                                        }

                                        // Concentric Submit Button (well r=17, pad=5 -> button 24x24, r=12)
                                        Rectangle {
                                            readonly property bool canSubmit: passwordInput.text.length > 0 && !root.authenticating && !root.loginSuccess
                                            Layout.preferredWidth: canSubmit ? 24 : 0
                                            Layout.preferredHeight: 24
                                            radius: 12
                                            clip: true
                                            opacity: canSubmit ? 1.0 : 0.0
                                            scale: submitMouse.pressed ? 0.90 : (canSubmit ? 1.0 : 0.75)
                                            color: submitMouse.containsMouse
                                                ? Qt.rgba(SddmTheme.accent.r, SddmTheme.accent.g, SddmTheme.accent.b, 0.86)
                                                : SddmTheme.accent

                                            Behavior on Layout.preferredWidth {
                                                NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                                            }
                                            Behavior on opacity {
                                                NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                                            }
                                            Behavior on scale {
                                                NumberAnimation { duration: 160; easing.type: SddmTheme.motionEasing; easing.overshoot: SddmTheme.springOvershoot }
                                            }
                                            Behavior on color {
                                                ColorAnimation { duration: 140; easing.type: Easing.OutCubic }
                                            }

                                            SvgIcon {
                                                anchors.centerIn: parent
                                                sourceName: "arrow-right"
                                                iconSize: 12
                                                color: SddmTheme.accentFg
                                            }

                                            MouseArea {
                                                id: submitMouse
                                                anchors.fill: parent
                                                enabled: parent.canSubmit
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: root.submitCurrentPassword()
                                            }
                                        }
                                    }
                                }

                                Item { width: 10; height: 1 }
                            }
                        }

                        // Right Anchor: Clock
                        Text {
                            id: clockLabel
                            anchors.right: parent.right
                            anchors.rightMargin: 24
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.clockText
                            color: SddmTheme.text
                            font.family: SddmTheme.fontSans
                            font.pixelSize: 22
                            font.weight: Font.Bold
                        }
                    }
                }

                // ── SPLIT PILL 1: SESSION SELECTOR ──
                AdaptiveClipRect {
                    id: sessionPill

                    height: SddmTheme.islandHeight
                    width: Math.min(220, Math.max(118, Math.ceil(sessionPillRow.implicitWidth) + 28))
                    radius: SddmTheme.islandRadius
                    color: SddmTheme.pillBg
                    border.width: 1
                    border.color: root.sessionPopoverOpen
                        ? Qt.rgba(SddmTheme.accent.r, SddmTheme.accent.g, SddmTheme.accent.b, 0.55)
                        : (sessionPillMouse.containsMouse
                            ? Qt.rgba(SddmTheme.accent.r, SddmTheme.accent.g, SddmTheme.accent.b, 0.40)
                            : SddmTheme.borderSubtle)
                    scale: sessionPillMouse.pressed ? 0.94 : 1.0

                    Behavior on width {
                        NumberAnimation {
                            duration: Math.round(SddmTheme.springMs * 0.65)
                            easing.type: SddmTheme.motionEasing
                            easing.overshoot: SddmTheme.reduceMotion ? 0.0 : 1.1
                        }
                    }
                    Behavior on border.color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
                    Behavior on color { ColorAnimation { duration: SddmTheme.smoothMs; easing.type: Easing.OutCubic } }
                    Behavior on scale {
                        NumberAnimation {
                            duration: 180
                            easing.type: SddmTheme.motionEasing
                            easing.overshoot: SddmTheme.springOvershoot
                        }
                    }

                    Row {
                        id: sessionPillRow
                        anchors.centerIn: parent
                        spacing: 8

                        SvgIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            sourceName: root.activeSessionIcon()
                            iconSize: 15
                            color: root.sessionPopoverOpen ? SddmTheme.accent : SddmTheme.text
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.activeSessionName()
                            color: SddmTheme.text
                            font.family: SddmTheme.fontSans
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                            width: Math.min(implicitWidth, 134)
                        }

                        SvgIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            sourceName: "chevron-right"
                            iconSize: 12
                            color: SddmTheme.textSub
                            rotation: root.sessionPopoverOpen ? 90 : 0
                            Behavior on rotation {
                                NumberAnimation { duration: SddmTheme.smoothMs; easing.type: Easing.OutCubic }
                            }
                        }
                    }

                    MouseArea {
                        id: sessionPillMouse
                        anchors.fill: parent
                        enabled: !root.loginSuccess
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: root.pillHovered = true
                        onExited: root.pillHovered = false
                        onClicked: root.toggleSessionPopover()
                    }
                }

                // ── SPLIT PILL 2: POWER ACTIONS ──
                AdaptiveClipRect {
                    id: powerPill

                    width: SddmTheme.islandHeight
                    height: SddmTheme.islandHeight
                    radius: SddmTheme.islandRadius
                    color: SddmTheme.pillBg
                    border.width: 1
                    border.color: root.powerPopoverOpen
                        ? Qt.rgba(SddmTheme.accent.r, SddmTheme.accent.g, SddmTheme.accent.b, 0.55)
                        : (powerPillMouse.containsMouse
                            ? Qt.rgba(SddmTheme.accent.r, SddmTheme.accent.g, SddmTheme.accent.b, 0.40)
                            : SddmTheme.borderSubtle)
                    scale: powerPillMouse.pressed ? 0.92 : 1.0

                    Behavior on border.color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
                    Behavior on color { ColorAnimation { duration: SddmTheme.smoothMs; easing.type: Easing.OutCubic } }
                    Behavior on scale {
                        NumberAnimation {
                            duration: 180
                            easing.type: SddmTheme.motionEasing
                            easing.overshoot: SddmTheme.springOvershoot
                        }
                    }

                    SvgIcon {
                        anchors.centerIn: parent
                        sourceName: "power"
                        iconSize: 16
                        color: root.powerPopoverOpen ? SddmTheme.accent : SddmTheme.text
                    }

                    MouseArea {
                        id: powerPillMouse
                        anchors.fill: parent
                        enabled: !root.loginSuccess
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: root.pillHovered = true
                        onExited: root.pillHovered = false
                        onClicked: root.togglePowerPopover()
                    }
                }
            }
        }

        // ── TIER 2 POPOVER: SESSION SELECTOR ──
        Rectangle {
            id: sessionPopover

            readonly property real anchorCenterX: stageContainer.x + sessionPill.x + sessionPill.width / 2
            readonly property real openY: root.isBottom
                ? Math.round(stageContainer.y - height - 10)
                : Math.round(stageContainer.y + SddmTheme.islandHeight + 10)

            width: Math.min(308, root.width - 32)
            height: sessionPopoverCol.implicitHeight + 32
            radius: 26
            clip: true
            color: SddmTheme.pillBg
            border.width: 1
            border.color: SddmTheme.borderSubtle

            x: Math.max(16, Math.min(root.width - width - 16, Math.round(anchorCenterX - width / 2)))
            y: openY + (root.sessionPopoverOpen ? 0 : (root.isBottom ? 10 : -10))
            opacity: root.sessionPopoverOpen ? 1.0 : 0.0
            scale: root.sessionPopoverOpen ? 1.0 : 0.94
            transformOrigin: root.isBottom ? Item.Bottom : Item.Top
            visible: opacity > 0.01

            Behavior on height { NumberAnimation { duration: SddmTheme.smoothMs; easing.type: Easing.OutCubic } }
            Behavior on y {
                NumberAnimation {
                    duration: root.sessionPopoverOpen ? SddmTheme.springMs : SddmTheme.smoothMs
                    easing.type: root.sessionPopoverOpen ? SddmTheme.motionEasing : Easing.OutCubic
                    easing.overshoot: SddmTheme.reduceMotion ? 0.0 : 0.75
                }
            }
            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            Behavior on scale {
                NumberAnimation {
                    duration: root.sessionPopoverOpen ? SddmTheme.springMs : SddmTheme.smoothMs
                    easing.type: root.sessionPopoverOpen ? SddmTheme.motionEasing : Easing.OutCubic
                    easing.overshoot: SddmTheme.reduceMotion ? 0.0 : 0.85
                }
            }

            MouseArea {
                anchors.fill: parent
                onClicked: function(mouse) { mouse.accepted = true; }
            }

            ColumnLayout {
                id: sessionPopoverCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 16
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: "SESSION"
                        color: SddmTheme.textMuted
                        font.family: SddmTheme.fontSans
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        font.letterSpacing: 0.6
                        elide: Text.ElideRight
                    }

                    Text {
                        text: String(sessionListRepeater.count)
                        color: SddmTheme.textMuted
                        font.family: SddmTheme.fontMono
                        font.pixelSize: 11
                    }
                }

                Flickable {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(264, sessionListCol.implicitHeight)
                    contentHeight: sessionListCol.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    ColumnLayout {
                        id: sessionListCol
                        width: parent.width
                        spacing: 6

                        Repeater {
                            id: sessionListRepeater
                            model: root.sessionsModel

                            delegate: Rectangle {
                                id: sessionRow
                                required property int index
                                required property string name
                                required property string file

                                readonly property string sessionName: name !== "" ? name : "Session"
                                readonly property string sessionFile: file
                                readonly property bool isSelected: index === root.selectedSessionIndex

                                Layout.fillWidth: true
                                height: 44
                                radius: 14
                                clip: true
                                color: isSelected
                                    ? Qt.rgba(SddmTheme.accent.r, SddmTheme.accent.g, SddmTheme.accent.b, 0.14)
                                    : (sessionRowMouse.containsMouse ? SddmTheme.cardHover : SddmTheme.cardBg)
                                border.width: isSelected ? 1.5 : 1
                                border.color: isSelected
                                    ? SddmTheme.accent
                                    : (sessionRowMouse.containsMouse
                                        ? Qt.rgba(SddmTheme.accent.r, SddmTheme.accent.g, SddmTheme.accent.b, 0.40)
                                        : SddmTheme.borderSubtle)
                                scale: sessionRowMouse.pressed ? 0.97 : 1.0

                                Behavior on color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                Behavior on border.color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                Behavior on scale {
                                    NumberAnimation {
                                        duration: 180
                                        easing.type: SddmTheme.motionEasing
                                        easing.overshoot: SddmTheme.springOvershoot
                                    }
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 12
                                    spacing: 10

                                    Rectangle {
                                        Layout.preferredWidth: 28
                                        Layout.preferredHeight: 28
                                        radius: 8
                                        clip: true
                                        color: SddmTheme.surfaceRaised
                                        border.width: 1
                                        border.color: SddmTheme.borderSubtle

                                        SvgIcon {
                                            anchors.centerIn: parent
                                            sourceName: root.sessionIconFor(sessionRow.sessionName, sessionRow.sessionFile)
                                            iconSize: 14
                                            color: sessionRow.isSelected ? SddmTheme.accent : SddmTheme.textSub
                                        }
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: sessionRow.sessionName
                                        color: SddmTheme.text
                                        font.family: SddmTheme.fontSans
                                        font.pixelSize: 13
                                        font.weight: sessionRow.isSelected ? Font.Bold : Font.DemiBold
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        text: root.sessionProtocolFor(sessionRow.sessionFile)
                                        color: SddmTheme.textMuted
                                        font.family: SddmTheme.fontMono
                                        font.pixelSize: 10
                                    }

                                    SvgIcon {
                                        visible: sessionRow.isSelected
                                        sourceName: "check"
                                        iconSize: 14
                                        color: SddmTheme.accent
                                    }
                                }

                                MouseArea {
                                    id: sessionRowMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.selectSession(sessionRow.index)
                                }
                            }
                        }
                    }
                }
            }
        }

        // ── TIER 2 POPOVER: POWER ACTIONS ──
        Rectangle {
            id: powerPopover

            readonly property real anchorCenterX: stageContainer.x + powerPill.x + powerPill.width / 2
            readonly property real openY: root.isBottom
                ? Math.round(stageContainer.y - height - 10)
                : Math.round(stageContainer.y + SddmTheme.islandHeight + 10)

            width: 212
            height: powerPopoverCol.implicitHeight + 32
            radius: 26
            clip: true
            color: SddmTheme.pillBg
            border.width: 1
            border.color: SddmTheme.borderSubtle

            x: Math.max(16, Math.min(root.width - width - 16, Math.round(anchorCenterX - width / 2)))
            y: openY + (root.powerPopoverOpen ? 0 : (root.isBottom ? 10 : -10))
            opacity: root.powerPopoverOpen ? 1.0 : 0.0
            scale: root.powerPopoverOpen ? 1.0 : 0.94
            transformOrigin: root.isBottom ? Item.Bottom : Item.Top
            visible: opacity > 0.01

            Behavior on y {
                NumberAnimation {
                    duration: root.powerPopoverOpen ? SddmTheme.springMs : SddmTheme.smoothMs
                    easing.type: root.powerPopoverOpen ? SddmTheme.motionEasing : Easing.OutCubic
                    easing.overshoot: SddmTheme.reduceMotion ? 0.0 : 0.75
                }
            }
            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            Behavior on scale {
                NumberAnimation {
                    duration: root.powerPopoverOpen ? SddmTheme.springMs : SddmTheme.smoothMs
                    easing.type: root.powerPopoverOpen ? SddmTheme.motionEasing : Easing.OutCubic
                    easing.overshoot: SddmTheme.reduceMotion ? 0.0 : 0.85
                }
            }

            MouseArea {
                anchors.fill: parent
                onClicked: function(mouse) { mouse.accepted = true; }
            }

            ColumnLayout {
                id: powerPopoverCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 16
                spacing: 8

                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: "POWER"
                    color: SddmTheme.textMuted
                    font.family: SddmTheme.fontSans
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    font.letterSpacing: 0.6
                    elide: Text.ElideRight
                }

                PillButton {
                    fillWidth: true
                    fixedHeight: 36
                    radius: 10
                    alignLeft: true
                    iconName: "moon"
                    iconSize: 14
                    text: "Suspend"
                    onClicked: {
                        root.powerPopoverOpen = false;
                        root.suspendRequested();
                    }
                }

                PillButton {
                    fillWidth: true
                    fixedHeight: 36
                    radius: 10
                    alignLeft: true
                    iconName: "refresh"
                    iconSize: 14
                    text: "Reboot"
                    onClicked: {
                        root.powerPopoverOpen = false;
                        root.rebootRequested();
                    }
                }

                PillButton {
                    fillWidth: true
                    fixedHeight: 36
                    radius: 10
                    alignLeft: true
                    danger: true
                    iconName: "power"
                    iconSize: 14
                    text: "Shut Down"
                    onClicked: {
                        root.powerPopoverOpen = false;
                        root.powerOffRequested();
                    }
                }
            }
        }

        // ── TIER 2 POPOVER: USER SWITCHER (when > 1 user) ──
        Rectangle {
            id: userPopover

            readonly property real anchorCenterX: stageContainer.x + mainPill.x + userAnchor.x + userAnchor.width / 2
            readonly property real openY: root.isBottom
                ? Math.round(stageContainer.y - height - 10)
                : Math.round(stageContainer.y + SddmTheme.islandHeight + 10)

            width: 240
            height: userPopoverCol.implicitHeight + 32
            radius: 26
            clip: true
            color: SddmTheme.pillBg
            border.width: 1
            border.color: SddmTheme.borderSubtle

            x: Math.max(16, Math.min(root.width - width - 16, Math.round(anchorCenterX - width / 2)))
            y: openY + (root.userPopoverOpen ? 0 : (root.isBottom ? 10 : -10))
            opacity: root.userPopoverOpen ? 1.0 : 0.0
            scale: root.userPopoverOpen ? 1.0 : 0.94
            transformOrigin: root.isBottom ? Item.Bottom : Item.Top
            visible: opacity > 0.01

            Behavior on y {
                NumberAnimation {
                    duration: root.userPopoverOpen ? SddmTheme.springMs : SddmTheme.smoothMs
                    easing.type: root.userPopoverOpen ? SddmTheme.motionEasing : Easing.OutCubic
                    easing.overshoot: SddmTheme.reduceMotion ? 0.0 : 0.75
                }
            }
            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            Behavior on scale {
                NumberAnimation {
                    duration: root.userPopoverOpen ? SddmTheme.springMs : SddmTheme.smoothMs
                    easing.type: root.userPopoverOpen ? SddmTheme.motionEasing : Easing.OutCubic
                    easing.overshoot: SddmTheme.reduceMotion ? 0.0 : 0.85
                }
            }

            MouseArea {
                anchors.fill: parent
                onClicked: function(mouse) { mouse.accepted = true; }
            }

            ColumnLayout {
                id: userPopoverCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 16
                spacing: 8

                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: "USER"
                    color: SddmTheme.textMuted
                    font.family: SddmTheme.fontSans
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    font.letterSpacing: 0.6
                    elide: Text.ElideRight
                }

                Repeater {
                    id: userListRepeater
                    model: root.usersModel

                    delegate: Rectangle {
                        id: userRow
                        required property int index
                        required property string name

                        readonly property string userName: name !== "" ? name : "User"
                        readonly property bool isSelected: userName === root.activeUserName()

                        Layout.fillWidth: true
                        height: 40
                        radius: 14
                        clip: true
                        color: isSelected
                            ? Qt.rgba(SddmTheme.accent.r, SddmTheme.accent.g, SddmTheme.accent.b, 0.14)
                            : (userRowMouse.containsMouse ? SddmTheme.cardHover : SddmTheme.cardBg)
                        border.width: isSelected ? 1.5 : 1
                        border.color: isSelected ? SddmTheme.accent : SddmTheme.borderSubtle
                        scale: userRowMouse.pressed ? 0.97 : 1.0

                        Behavior on color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
                        Behavior on scale {
                            NumberAnimation {
                                duration: 180
                                easing.type: SddmTheme.motionEasing
                                easing.overshoot: SddmTheme.springOvershoot
                            }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 8

                            SvgIcon {
                                sourceName: "circle-dot"
                                iconSize: 13
                                color: userRow.isSelected ? SddmTheme.accent : SddmTheme.textSub
                            }

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: userRow.userName
                                color: SddmTheme.text
                                font.family: SddmTheme.fontSans
                                font.pixelSize: 13
                                font.weight: userRow.isSelected ? Font.Bold : Font.DemiBold
                                elide: Text.ElideRight
                            }

                            SvgIcon {
                                visible: userRow.isSelected
                                sourceName: "check"
                                iconSize: 14
                                color: SddmTheme.accent
                            }
                        }

                        MouseArea {
                            id: userRowMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.selectUser(userRow.userName)
                        }
                    }
                }
            }
        }
    }
}
