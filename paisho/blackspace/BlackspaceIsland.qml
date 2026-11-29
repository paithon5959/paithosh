import QtQuick
import QtQuick.Layouts
import "."

Item {
    id: root

    property string mode: "fallback" // "fallback" | "preview" | "notice"
    property bool dialogOpen: true
    property string clockText: Qt.formatTime(new Date(), "hh:mm")
    property bool bootEntered: false

    signal toggleDialogRequested()
    signal openTerminalRequested()
    signal openBrowserRequested()

    readonly property bool isPreview: mode === "preview"

    implicitWidth: Math.max(280, contentRow.implicitWidth + 28)
    implicitHeight: BlackspaceTheme.islandHeight
    width: implicitWidth
    height: implicitHeight

    transformOrigin: Item.Top
    opacity: bootEntered ? 1.0 : 0.0
    scale: bootEntered ? 1.0 : 0.88

    Behavior on implicitWidth {
        NumberAnimation {
            duration: BlackspaceTheme.springMs
            easing.type: Easing.OutBack
            easing.overshoot: 0.85
        }
    }
    Behavior on opacity {
        NumberAnimation { duration: BlackspaceTheme.smoothMs; easing.type: Easing.OutCubic }
    }
    Behavior on scale {
        NumberAnimation {
            duration: BlackspaceTheme.springMs
            easing.type: Easing.OutBack
            easing.overshoot: BlackspaceTheme.springOvershoot
        }
    }

    Timer {
        interval: 30
        running: true
        repeat: false
        onTriggered: root.bootEntered = true
    }

    Timer {
        interval: 15000
        running: true
        repeat: true
        onTriggered: root.clockText = Qt.formatTime(new Date(), "hh:mm")
    }

    component IslandActionBtn: Item {
        id: btnRoot
        property string iconName: ""
        property bool active: false
        signal triggered()

        implicitWidth: 32
        implicitHeight: 32
        width: 32
        height: 32
        scale: btnMouse.pressed ? 0.94 : 1.0

        Behavior on scale {
            NumberAnimation {
                duration: 180
                easing.type: Easing.OutBack
                easing.overshoot: BlackspaceTheme.springOvershoot
            }
        }

        Rectangle {
            anchors.fill: parent
            radius: 10
            clip: true
            color: {
                if (btnRoot.active) return BlackspaceTheme.accent;
                if (btnMouse.containsMouse) return BlackspaceTheme.cardHover;
                return BlackspaceTheme.cardBg;
            }
            border.width: 1
            border.color: btnRoot.active ? BlackspaceTheme.accent : BlackspaceTheme.borderSubtle

            Behavior on color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
            Behavior on border.color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }

            BlackspaceIcon {
                anchors.centerIn: parent
                sourceName: btnRoot.iconName
                iconSize: 14
                color: btnRoot.active ? BlackspaceTheme.accentFg : BlackspaceTheme.text
            }
        }

        MouseArea {
            id: btnMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: btnRoot.triggered()
        }
    }

    Rectangle {
        id: pillBg
        anchors.fill: parent
        radius: BlackspaceTheme.islandRadius
        clip: true
        color: BlackspaceTheme.pillBg
        border.width: 1
        border.color: (islandHover.containsMouse || root.dialogOpen)
            ? Qt.rgba(BlackspaceTheme.text.r, BlackspaceTheme.text.g, BlackspaceTheme.text.b, 0.24)
            : BlackspaceTheme.borderSubtle

        Behavior on border.color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }

        MouseArea {
            id: islandHover
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton
            cursorShape: Qt.PointingHandCursor
            onClicked: root.toggleDialogRequested()
        }

        RowLayout {
            id: contentRow
            anchors.centerIn: parent
            width: Math.min(implicitWidth, Math.max(0, parent.width - 28))
            spacing: 10

            BlackspaceIcon {
                sourceName: root.isPreview ? "eye" : "alert-triangle"
                iconSize: 16
                color: root.isPreview ? BlackspaceTheme.text : BlackspaceTheme.danger
                Layout.alignment: Qt.AlignVCenter
            }

            Text {
                text: "You're in Blackspace"
                font.family: BlackspaceTheme.fontSans
                font.pixelSize: 13
                font.weight: Font.DemiBold
                color: BlackspaceTheme.text
                elide: Text.ElideRight
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.alignment: Qt.AlignVCenter
            }

            Rectangle {
                width: 1
                height: 16
                color: BlackspaceTheme.borderSubtle
                Layout.alignment: Qt.AlignVCenter
            }

            Text {
                text: root.clockText
                font.family: BlackspaceTheme.fontMono
                font.pixelSize: 12
                font.weight: Font.Medium
                color: BlackspaceTheme.textSub
                Layout.alignment: Qt.AlignVCenter
            }

            RowLayout {
                spacing: 6
                Layout.alignment: Qt.AlignVCenter

                IslandActionBtn {
                    iconName: "terminal"
                    onTriggered: root.openTerminalRequested()
                }
                IslandActionBtn {
                    iconName: "globe"
                    onTriggered: root.openBrowserRequested()
                }
                IslandActionBtn {
                    iconName: root.isPreview ? "eye" : "alert-triangle"
                    active: root.dialogOpen
                    onTriggered: root.toggleDialogRequested()
                }
            }
        }
    }
}
