import QtQuick
import QtQuick.Layouts
import "."

Item {
    id: root

    property string mode: "fallback" // "fallback" | "preview" | "notice"
    property bool dialogOpen: true
    property bool bootEntered: false

    signal toggleDialogRequested()
    signal openTerminalRequested()
    signal openBrowserRequested()

    implicitWidth: Math.max(220, label.implicitWidth + 48)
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

    Rectangle {
        anchors.fill: parent
        radius: BlackspaceTheme.islandRadius
        clip: true
        color: BlackspaceTheme.pillBg
        border.width: 1
        border.color: (islandHover.containsMouse || root.dialogOpen)
            ? Qt.rgba(BlackspaceTheme.text.r, BlackspaceTheme.text.g, BlackspaceTheme.text.b, 0.24)
            : BlackspaceTheme.borderSubtle
        scale: islandHover.pressed ? 0.97 : 1.0

        Behavior on border.color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
        Behavior on scale {
            NumberAnimation {
                duration: 180
                easing.type: Easing.OutBack
                easing.overshoot: BlackspaceTheme.springOvershoot
            }
        }

        MouseArea {
            id: islandHover
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton
            cursorShape: Qt.PointingHandCursor
            onClicked: root.toggleDialogRequested()
        }

        Text {
            id: label
            anchors.centerIn: parent
            width: Math.min(implicitWidth, Math.max(0, parent.width - 36))
            text: "Welcome to Black Space"
            font.family: BlackspaceTheme.fontSans
            font.pixelSize: 13
            font.weight: Font.DemiBold
            color: BlackspaceTheme.text
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }
}
