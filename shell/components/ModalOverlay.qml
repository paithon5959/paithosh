import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import ".."
import "../services"
import "common"
import "ui" as UI

PanelWindow {
    id: root

    required property var shellState

    readonly property bool isApiConfirm: shellState.modalKind === "" && ModuleApi.confirmOpen
    readonly property var activeAuthService: {
        if (shellState.modalKind !== "" || ModuleApi.confirmOpen) return null;
        if (BackupService.authPromptOpen && shellState.islandApp !== "settings") return BackupService;
        if (StorageService.authPromptOpen && shellState.islandApp !== "settings") return StorageService;
        if (SoftwareService.authPromptOpen && shellState.islandApp !== "software") return SoftwareService;
        return null;
    }
    readonly property bool isSudoAuth: activeAuthService !== null
    readonly property bool isOpen: shellState.modalKind !== "" || ModuleApi.confirmOpen || isSudoAuth
    readonly property string kind: shellState.modalKind

    property string monitorMode: CompositorService.previewMonitorMode
    property int progressVal: 0

    screen: shellState.activeScreen || shellState.primaryScreen || (Quickshell.screens.length > 0 ? Quickshell.screens[0] : null)
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    color: "transparent"
    visible: Theme.reduceMotion ? true : (isOpen || backdrop.opacity > 0.01)

    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "paithosh-modal"
    WlrLayershell.keyboardFocus: isSudoAuth ? WlrKeyboardFocus.Exclusive : (isOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None)

    Item {
        id: emptyMask
        width: 0
        height: 0
    }

    Item {
        id: fullMask
        anchors.fill: parent
    }

    mask: Region {
        item: root.isOpen ? fullMask : emptyMask
    }

    onKindChanged: {
        if (kind === "progress") {
            progressVal = 0;
            progTimer.restart();
        } else {
            progTimer.stop();
        }
        if (kind === "monitor") {
            monitorMode = CompositorService.previewMonitorMode;
        }
        if (kind !== "" || ModuleApi.confirmOpen) {
            modalFocus.forceActiveFocus();
        }
    }

    Connections {
        target: ModuleApi
        function onConfirmOpenChanged() {
            if (ModuleApi.confirmOpen) modalFocus.forceActiveFocus();
        }
    }

    onIsOpenChanged: {
        if (isOpen) SoundService.playBubblePop();
    }

    onIsSudoAuthChanged: {
        if (isSudoAuth) {
            sudoPwdField.text = "";
            sudoFocusTimer.restart();
        }
    }

    Component.onCompleted: {
        if (isOpen) SoundService.playBubblePop();
        if (isSudoAuth) {
            sudoPwdField.text = "";
            sudoFocusTimer.restart();
        }
    }

    Timer {
        id: sudoFocusTimer
        interval: 40
        repeat: false
        onTriggered: {
            if (root.isSudoAuth) sudoPwdField.forceFocus();
        }
    }

    Timer {
        id: progTimer
        interval: 240
        repeat: true
        onTriggered: {
            root.progressVal = Math.min(100, root.progressVal + 12);
            if (root.progressVal >= 100) progTimer.stop();
        }
    }

    Item {
        id: modalFocus
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: {
            if (root.isSudoAuth && root.activeAuthService) root.activeAuthService.cancelAuthPrompt();
            else if (root.isApiConfirm) ModuleApi.cancelConfirm();
            else root.shellState.closeModal();
        }
    }

    Rectangle {
        id: backdrop
        readonly property bool isBottom: root.shellState.barPosition === "bottom"
        anchors.fill: parent
        anchors.topMargin: (root.kind === "monitor" && !isBottom) ? (Theme.topOffsetHover + Theme.islandHeight) : 0
        anchors.bottomMargin: (root.kind === "monitor" && isBottom) ? (Theme.topOffsetHover + Theme.islandHeight) : 0
        color: Qt.rgba(0, 0, 0, 0.52)
        opacity: root.isOpen ? 1.0 : 0.0
        visible: opacity > 0.01

        Behavior on opacity {
            NumberAnimation { duration: Theme.reduceMotion ? 100 : 220; easing.type: Easing.OutCubic }
        }

        MouseArea {
            anchors.fill: parent
            enabled: root.isOpen
            hoverEnabled: true
            onClicked: {
                if (root.isSudoAuth && root.activeAuthService) root.activeAuthService.cancelAuthPrompt();
                else if (root.isApiConfirm) ModuleApi.cancelConfirm();
                else root.shellState.closeModal();
            }
        }

        Rectangle {
            id: card
            anchors.horizontalCenter: parent.horizontalCenter
            y: root.kind === "monitor"
                ? (backdrop.isBottom
                    ? (parent.height - height + (root.isOpen ? 0 : 12))
                    : (root.isOpen ? 0 : -12))
                : (parent.height - height) / 2
            transformOrigin: root.kind === "monitor" ? (backdrop.isBottom ? Item.Bottom : Item.Top) : Item.Center
            width: Math.min(parent.width - 32, root.kind === "monitor" ? 640 : 380)
            height: cardCol.implicitHeight + 40
            radius: root.isApiConfirm ? Theme.radiusModal : 20
            color: root.isApiConfirm ? Theme.surfaceRaised : Theme.surfaceBg
            border.width: 1
            border.color: Theme.borderSubtle
            clip: true
            scale: Theme.reduceMotion ? 1.0 : (root.isOpen ? 1.0 : 0.92)
            anchors.verticalCenterOffset: Theme.reduceMotion ? 0 : (root.isOpen ? 0 : 10)

            Behavior on width { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
            Behavior on height { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
            Behavior on scale { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.springMs; easing.type: Easing.OutBack; easing.overshoot: 1.25 } }
            Behavior on anchors.verticalCenterOffset { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.springMs; easing.type: Easing.OutBack } }

            ThemeGradientFill {
                anchors.fill: parent
                anchors.margins: 1
                enabled: Theme.surfaceGradientEnabled
                color1: Theme.surfaceBg
                colorMid: Theme.surfaceBgMid
                color2: Theme.surfaceBg2
                cornerRadius: 19
            }

            MouseArea {
                anchors.fill: parent
                onClicked: function(mouse) { mouse.accepted = true; }
            }

            ColumnLayout {
                id: cardCol
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.margins: 20
                spacing: 14

                Text {
                    Layout.fillWidth: true
                    text: {
                        if (root.isSudoAuth && root.activeAuthService) return root.activeAuthService.authPromptTitle || "Administrator Authentication";
                        if (root.isApiConfirm && ModuleApi.confirmState) return ModuleApi.confirmState.title;
                        if (root.kind === "confirm") return "Reload " + CompositorService.compositorLabel + " Config?";
                        if (root.kind === "relogin") return "Re-login Required";
                        if (root.kind === "multi") return "Select Output Profile";
                        if (root.kind === "monitor") return "Display Arrangement";
                        if (root.kind === "progress") return "Updating System Packages";
                        return "";
                    }
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: root.isApiConfirm ? 15 : 16
                    font.weight: root.isApiConfirm ? Font.DemiBold : Font.Bold
                    elide: Text.ElideRight
                }

                Text {
                    Layout.fillWidth: true
                    visible: text !== ""
                    text: {
                        if (root.isSudoAuth && root.activeAuthService) return root.activeAuthService.authPromptDesc || "Enter your sudo password to continue.";
                        if (root.isApiConfirm && ModuleApi.confirmState) return ModuleApi.confirmState.body;
                        if (root.kind === "confirm") return "Unsaved decoration tweaks will be applied immediately across all windows.";
                        if (root.kind === "relogin") return "The Paisho session supervisor was updated. Log out and sign back in to apply the new session binary.";
                        if (root.kind === "multi") return "Choose a display & power preset for your current session:";
                        if (root.kind === "monitor") return "Configure connected monitors or pick a source to share (Discord / OBS):";
                        if (root.kind === "progress") return "Installing hyprland 0.45.2-1 (18.4 MB)...";
                        return "";
                    }
                    color: Theme.textSub
                    font.family: Theme.fontSans
                    font.pixelSize: 13
                    wrapMode: Text.WordWrap
                }

                // Sudo Password Auth Body
                ColumnLayout {
                    visible: root.isSudoAuth
                    Layout.fillWidth: true
                    spacing: 8

                    UI.InputField {
                        id: sudoPwdField
                        Layout.fillWidth: true
                        iconName: "lock"
                        placeholder: "Enter password"
                        password: true
                        clearable: false
                        errorText: root.activeAuthService ? root.activeAuthService.authPromptError : ""
                        surface: "pill"
                        onAccepted: {
                            if (!root.activeAuthService) return;
                            const pwd = sudoPwdField.text;
                            sudoPwdField.text = "";
                            root.activeAuthService.submitAuthPassword(pwd);
                        }
                        onEscapePressed: {
                            if (root.activeAuthService) root.activeAuthService.cancelAuthPrompt();
                        }
                    }
                }

                // Multi-Option Body
                ColumnLayout {
                    visible: root.kind === "multi"
                    Layout.fillWidth: true
                    spacing: 6

                    Repeater {
                        model: [
                            { title: "Presentation (Mirror)", sub: "1920×1080", mode: "mirror" },
                            { title: "Extend Workspace", sub: "2560×1600", mode: "extend-right" },
                            { title: "External Monitor Only", sub: "165Hz", mode: "ext-only" }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            Layout.fillWidth: true
                            height: 42
                            radius: 12
                            color: optMouse.containsMouse ? Theme.cardHover : Qt.rgba(1, 1, 1, 0.07)
                            border.width: 1
                            border.color: Qt.rgba(1, 1, 1, 0.08)
                            scale: optMouse.pressed ? 0.97 : 1.0

                            Behavior on color { ColorAnimation { duration: 150 } }
                            Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack } }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 14
                                anchors.rightMargin: 14
                                Text {
                                    Layout.fillWidth: true
                                    text: modelData.title
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }
                                Text {
                                    text: modelData.sub
                                    color: Theme.textMuted
                                    font.family: Theme.fontMono
                                    font.pixelSize: 11
                                }
                            }

                            MouseArea {
                                id: optMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    CompositorService.applyMonitorLayout(modelData.mode);
                                    root.shellState.closeModal();
                                }
                            }
                        }
                    }
                }

                // Monitor Body
                ColumnLayout {
                    visible: root.kind === "monitor"
                    Layout.fillWidth: true
                    spacing: 10

                    // Display Arrangement
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        Rectangle {
                            Layout.fillWidth: true
                            height: 110
                            radius: 14
                            color: "#060607"
                            border.width: 1
                            border.color: Qt.rgba(1, 1, 1, 0.12)
                            clip: true

                            readonly property var mons: CompositorService.monitorsList()
                            readonly property string nameA: mons.length > 0 ? mons[0].name : "eDP-1"
                            readonly property string resA: mons.length > 0 ? (mons[0].width + "×" + mons[0].height) : "2560×1600"
                            readonly property string nameB: mons.length > 1 ? mons[1].name : "HDMI-A-1"
                            readonly property string resB: mons.length > 1 ? (mons[1].width + "×" + mons[1].height) : "1920×1080"

                            Rectangle {
                                id: primaryMonBox
                                width: 108
                                height: 64
                                radius: 8
                                color: Qt.rgba(1, 1, 1, 0.10)
                                border.width: 1.5
                                border.color: Qt.rgba(1, 1, 1, 0.45)
                                anchors.verticalCenter: parent.verticalCenter
                                x: {
                                    if (root.monitorMode === "extend-left") return 260;
                                    if (root.monitorMode === "mirror") return 174;
                                    if (root.monitorMode === "ext-only") return 96;
                                    return 112;
                                }
                                scale: root.monitorMode === "mirror" ? 0.95 : (root.monitorMode === "ext-only" ? 0.85 : 1.0)
                                opacity: root.monitorMode === "mirror" ? 0.45 : (root.monitorMode === "ext-only" ? 0.20 : 1.0)

                                Behavior on x { NumberAnimation { duration: 380; easing.type: Easing.OutBack } }
                                Behavior on scale { NumberAnimation { duration: 380; easing.type: Easing.OutBack } }
                                Behavior on opacity { NumberAnimation { duration: 260 } }

                                Column {
                                    anchors.centerIn: parent
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: primaryMonBox.parent.nameA; color: Theme.text; font.pixelSize: 11; font.weight: Font.Bold }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: primaryMonBox.parent.resA; color: Theme.textSub; font.pixelSize: 9 }
                                }
                            }

                            Rectangle {
                                id: extMonBox
                                width: 118
                                height: 68
                                radius: 8
                                color: Qt.rgba(1, 1, 1, 0.18)
                                border.width: 1.5
                                border.color: Theme.text
                                anchors.verticalCenter: parent.verticalCenter
                                x: {
                                    if (root.monitorMode === "extend-left") return 124;
                                    if (root.monitorMode === "mirror") return 184;
                                    if (root.monitorMode === "ext-only") return 181;
                                    return 234;
                                }
                                scale: root.monitorMode === "ext-only" ? 1.06 : 1.0

                                Behavior on x { NumberAnimation { duration: 380; easing.type: Easing.OutBack } }
                                Behavior on scale { NumberAnimation { duration: 380; easing.type: Easing.OutBack } }

                                Column {
                                    anchors.centerIn: parent
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: extMonBox.parent.nameB; color: Theme.text; font.pixelSize: 11; font.weight: Font.Bold }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: extMonBox.parent.resB; color: Theme.textSub; font.pixelSize: 9 }
                                }
                            }
                        }

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            columnSpacing: 8
                            rowSpacing: 8

                            Repeater {
                                model: [
                                    { key: "extend-right", label: "Extend Right", sub: "eDP → HDMI" },
                                    { key: "extend-left", label: "Extend Left", sub: "HDMI → eDP" },
                                    { key: "mirror", label: "Mirror", sub: "1 = 2" },
                                    { key: "ext-only", label: "External Only", sub: "HDMI-A-1" }
                                ]
                                delegate: UI.Button {
                                    required property var modelData
                                    text: modelData.label + " (" + modelData.sub + ")"
                                    active: root.monitorMode === modelData.key
                                    fillWidth: true
                                    fontSize: 11
                                    radius: 12
                                    verticalPadding: 8
                                    onClicked: root.monitorMode = modelData.key
                                }
                            }
                        }
                    }
                }

                // Progress Body
                ColumnLayout {
                    visible: root.kind === "progress"
                    Layout.fillWidth: true
                    spacing: 6

                    Rectangle {
                        Layout.fillWidth: true
                        height: 6
                        radius: 3
                        color: Qt.rgba(1, 1, 1, 0.14)
                        clip: true

                        Rectangle {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            radius: 3
                            color: Theme.text
                            width: parent.width * (root.progressVal / 100.0)
                            Behavior on width { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            text: {
                                if (root.progressVal >= 100) return "Done ✓";
                                if (root.progressVal >= 60) return "Installing hyprland...";
                                if (root.progressVal >= 30) return "Verifying PGP...";
                                return "Downloading...";
                            }
                            color: Theme.textSub
                            font.pixelSize: 11
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            text: root.progressVal + "%"
                            color: Theme.textSub
                            font.family: Theme.fontMono
                            font.pixelSize: 11
                        }
                    }
                }

                // Footer Actions
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.controlSpacing

                    Item { Layout.fillWidth: true }

                    UI.Button {
                        visible: root.isSudoAuth || root.isApiConfirm || root.kind !== "progress" || root.progressVal < 100
                        text: root.isApiConfirm && ModuleApi.confirmState
                            ? ModuleApi.confirmState.cancelText
                            : (root.kind === "relogin" ? "Later" : "Cancel")
                        variant: "secondary"
                        onClicked: {
                            if (root.isSudoAuth && root.activeAuthService) root.activeAuthService.cancelAuthPrompt();
                            else if (root.isApiConfirm) ModuleApi.cancelConfirm();
                            else root.shellState.closeModal();
                        }
                    }

                    UI.Button {
                        visible: root.isSudoAuth || root.isApiConfirm || root.kind === "confirm" || root.kind === "relogin" || root.kind === "monitor" || (root.kind === "progress" && root.progressVal >= 100)
                        text: {
                            if (root.isSudoAuth && root.activeAuthService) return root.activeAuthService.authPromptActionLabel || "Authorize";
                            if (root.isApiConfirm && ModuleApi.confirmState) return ModuleApi.confirmState.confirmText;
                            if (root.kind === "relogin") return "Log Out Now";
                            if (root.kind === "monitor") return "Apply";
                            if (root.kind === "progress") return "Done";
                            return "Confirm";
                        }
                        variant: (root.isApiConfirm && ModuleApi.confirmState && ModuleApi.confirmState.danger) ? "danger" : "primary"
                        active: true
                        onClicked: {
                            if (root.isSudoAuth && root.activeAuthService) {
                                const pwd = sudoPwdField.text;
                                sudoPwdField.text = "";
                                root.activeAuthService.submitAuthPassword(pwd);
                                return;
                            }
                            if (root.isApiConfirm) {
                                ModuleApi.acceptConfirm();
                                return;
                            }
                            if (root.kind === "relogin") {
                                root.shellState.closeModal();
                                root.shellState.requestSessionAction("logout", false);
                                return;
                            }
                            if (root.kind === "confirm") {
                                CompositorService.reloadCompositor();
                            } else if (root.kind === "monitor") {
                                CompositorService.applyMonitorLayout(root.monitorMode);
                            }
                            root.shellState.closeModal();
                        }
                    }
                }
            }
        }
    }
}
