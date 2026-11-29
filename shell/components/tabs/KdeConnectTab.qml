import QtQuick
import QtQuick.Layouts
import "../.."
import "../../services"
import "../common"

Item {
    id: root

    property var shellState: null

    implicitWidth: 408
    implicitHeight: col.implicitHeight

    readonly property bool serviceHealthy: KdeConnectService.cliAvailable && KdeConnectService.daemonReady
    readonly property int totalDevices: (KdeConnectService.devices || []).length

    function _actionDefs() {
        return [
            {
                label: "Ping Device",
                flash: "Pinged!",
                icon: "bell",
                requiresOnline: true,
                act: function() { KdeConnectService.ping("", ""); }
            },
            {
                label: "Send Clipboard",
                flash: "Sent!",
                icon: "clipboard",
                requiresOnline: true,
                act: function() { KdeConnectService.sendClipboard(""); }
            },
            {
                label: "Find My Phone",
                flash: "Ringing...",
                icon: "smartphone",
                requiresOnline: true,
                act: function() { KdeConnectService.ring(""); }
            },
            {
                label: "Browse Files",
                flash: "Opening...",
                icon: "folder",
                requiresOnline: true,
                act: function() {
                    if (root.shellState) root.shellState.closePopovers();
                    KdeConnectService.browseFiles("");
                }
            },
            {
                label: "Lock Phone",
                flash: "Locked!",
                icon: "lock",
                requiresOnline: true,
                act: function() { KdeConnectService.lockDevice(""); }
            },
            {
                label: "Settings",
                flash: "Settings",
                icon: "settings",
                requiresOnline: false,
                act: function() {
                    if (root.shellState) {
                        root.shellState.closePopovers();
                        root.shellState.openSettingsPage("kde_connect");
                    }
                }
            }
        ];
    }

    ColumnLayout {
        id: col
        width: parent.width
        spacing: 10

        Rectangle {
            id: deviceCard
            Layout.fillWidth: true
            height: 58
            radius: 14
            clip: true
            color: (root.totalDevices > 1 && devCardMouse.containsMouse) ? Theme.cardHover : Theme.cardBg
            border.width: 1
            border.color: KdeConnectService.online
                ? Qt.rgba(Theme.ok.r, Theme.ok.g, Theme.ok.b, 0.40)
                : (!root.serviceHealthy
                    ? Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.40)
                    : Theme.borderSubtle)
            scale: (root.totalDevices > 1 && devCardMouse.pressed) ? 0.98 : 1.0

            Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
            Behavior on border.color { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

            MouseArea {
                id: devCardMouse
                anchors.fill: parent
                enabled: root.totalDevices > 1
                hoverEnabled: true
                cursorShape: root.totalDevices > 1 ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: KdeConnectService.cyclePreferredDevice()
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                spacing: 10

                Rectangle {
                    Layout.alignment: Qt.AlignVCenter
                    width: 34; height: 34; radius: 10; clip: true
                    color: Theme.surfaceRaised
                    border.width: 1
                    border.color: Theme.borderSubtle

                    SvgIcon {
                        anchors.centerIn: parent
                        sourceName: !root.serviceHealthy ? "alert-triangle" : "smartphone"
                        iconSize: 16
                        color: !root.serviceHealthy
                            ? Theme.warn
                            : (KdeConnectService.online ? Theme.ok : Theme.textSub)
                        Behavior on color { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 2

                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: KdeConnectService.deviceName
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: {
                            const base = !root.serviceHealthy
                                ? "Service unavailable"
                                : (KdeConnectService.online
                                    ? "Connected • Ready for drop"
                                    : (root.totalDevices > 0 ? "Paired • Offline" : "No paired device"));
                            return root.totalDevices > 1 ? (base + " • Tap to switch") : base;
                        }
                        color: !root.serviceHealthy ? Theme.warn : Theme.textSub
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        elide: Text.ElideRight
                    }
                }

                PillButton {
                    iconName: "refresh"
                    iconSize: 13
                    subtle: true
                    fixedWidth: 28
                    fixedHeight: 28
                    radius: 8
                    enabled: KdeConnectService.cliAvailable && !KdeConnectService.scanning
                    onClicked: KdeConnectService.refresh(true)
                }

                Rectangle {
                    height: 22
                    width: kdeStatusText.implicitWidth + 14
                    radius: 8
                    clip: true
                    color: KdeConnectService.online
                        ? Qt.rgba(Theme.ok.r, Theme.ok.g, Theme.ok.b, 0.14)
                        : (!root.serviceHealthy
                            ? Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.14)
                            : Theme.surfaceRaised)
                    border.width: 1
                    border.color: KdeConnectService.online
                        ? Qt.rgba(Theme.ok.r, Theme.ok.g, Theme.ok.b, 0.38)
                        : (!root.serviceHealthy
                            ? Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.38)
                            : Theme.borderSubtle)

                    Behavior on color { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    Behavior on border.color { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }

                    Text {
                        id: kdeStatusText
                        anchors.centerIn: parent
                        text: KdeConnectService.online ? "Online" : (!root.serviceHealthy ? "Fault" : "Offline")
                        color: KdeConnectService.online ? Theme.ok : (!root.serviceHealthy ? Theme.warn : Theme.textMuted)
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                        Behavior on color { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    }
                }
            }
        }

        GridLayout {
            Layout.fillWidth: true
            columns: 2
            columnSpacing: 8
            rowSpacing: 8

            Repeater {
                model: root._actionDefs()
                delegate: PillButton {
                    id: kdeBtn
                    required property var modelData
                    property bool flashed: false
                    text: flashed ? modelData.flash : modelData.label
                    iconName: modelData.icon
                    iconSize: 13
                    fillWidth: true
                    horizontalPadding: 10
                    verticalPadding: 8
                    enabled: !modelData.requiresOnline || KdeConnectService.online
                    onClicked: {
                        modelData.act();
                        if (modelData.requiresOnline) {
                            flashed = true;
                            flashTimer.restart();
                        }
                    }

                    Timer {
                        id: flashTimer
                        interval: 1200
                        repeat: false
                        onTriggered: kdeBtn.flashed = false
                    }
                }
            }
        }

        // Smooth Footer Status / Drop Tip
        Item {
            id: footerWrap
            Layout.fillWidth: true
            readonly property string msg: KdeConnectService.lastError !== ""
                ? KdeConnectService.lastError
                : (KdeConnectService.lastActionText !== ""
                    ? KdeConnectService.lastActionText
                    : (KdeConnectService.dropEnabled ? "Drag files onto Dynamic Island to send" : ""))
            readonly property bool shown: msg !== ""
            Layout.preferredHeight: shown ? (footerRow.implicitHeight + 2) : 0
            opacity: shown ? 1.0 : 0.0
            visible: opacity > 0.01
            clip: true

            Behavior on Layout.preferredHeight { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

            RowLayout {
                id: footerRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                spacing: 6

                SvgIcon {
                    sourceName: KdeConnectService.lastError !== "" ? "alert-triangle" : "info"
                    iconSize: 12
                    color: KdeConnectService.lastError !== "" ? Theme.dangerText : Theme.textMuted
                }

                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: footerWrap.msg
                    color: KdeConnectService.lastError !== "" ? Theme.dangerText : Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    elide: Text.ElideRight
                }
            }
        }
    }
}
