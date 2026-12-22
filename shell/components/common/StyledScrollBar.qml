import QtQuick
import QtQuick.Controls
import "../.."

ScrollBar {
    id: root
    property real baseOpacity: 0.25

    readonly property bool expanded: hovered || pressed
    readonly property int animMs: Math.max(40, Math.round((Theme.reduceMotion ? 90 : 140) / Math.max(0.1, Theme.speedMultiplier)))

    hoverEnabled: true
    width: 12
    padding: 2

    contentItem: Item {
        implicitWidth: 8

        Rectangle {
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: root.expanded ? 8 : 4
            radius: width / 2
            color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b,
                root.pressed ? 0.62 : (root.hovered ? 0.46 : root.baseOpacity))

            Behavior on width { NumberAnimation { duration: root.animMs; easing.type: Easing.OutCubic } }
            Behavior on radius { NumberAnimation { duration: root.animMs; easing.type: Easing.OutCubic } }
            Behavior on color { ColorAnimation { duration: root.animMs; easing.type: Easing.OutCubic } }
        }
    }
}
