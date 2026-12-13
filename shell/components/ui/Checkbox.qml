import QtQuick
import "../.."
import "../common"

Rectangle {
    id: root

    property bool checked: false
    signal toggled(bool nextVal)

    width: 18
    height: 18
    implicitWidth: 18
    implicitHeight: 18
    radius: Theme.radiusCheckbox
    opacity: enabled ? 1.0 : 0.38
    color: checked ? Theme.accent : ((enabled && tbMouse.containsMouse) ? Theme.cardHover : "transparent")
    border.width: 1
    border.color: checked
        ? Theme.accent
        : ((enabled && tbMouse.containsMouse) ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.5) : Theme.textMuted)
    scale: (enabled && tbMouse.pressed) ? 0.92 : 1.0

    Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: 130 } }
    Behavior on border.color { enabled: !Theme.reduceMotion; ColorAnimation { duration: 130 } }
    Behavior on scale { enabled: !Theme.reduceMotion; NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

    SvgIcon {
        anchors.centerIn: parent
        visible: root.checked
        sourceName: "check"
        iconSize: 11
        color: Theme.accentFg
    }

    MouseArea {
        id: tbMouse
        anchors.fill: parent
        enabled: root.enabled
        hoverEnabled: root.enabled
        cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: root.toggled(!root.checked)
    }
}
