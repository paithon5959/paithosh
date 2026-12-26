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
    activeFocusOnTab: root.enabled
    opacity: enabled ? 1.0 : 0.38
    color: checked ? Theme.accent : ((enabled && tbMouse.containsMouse) ? Theme.cardHover : "transparent")
    border.width: 1
    border.color: checked
        ? Theme.accent
        : ((enabled && tbMouse.containsMouse) ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.5) : Theme.textMuted)
    scale: (enabled && tbMouse.pressed) ? 0.92 : 1.0

    Keys.onSpacePressed: (event) => {
        if (root.enabled) {
            root.toggled(!root.checked);
            event.accepted = true;
        }
    }
    Keys.onReturnPressed: (event) => {
        if (root.enabled) {
            root.toggled(!root.checked);
            event.accepted = true;
        }
    }
    Keys.onEnterPressed: (event) => {
        if (root.enabled) {
            root.toggled(!root.checked);
            event.accepted = true;
        }
    }

    Behavior on color { ColorAnimation { duration: Theme.animMs(130, 90); easing.type: Easing.OutCubic } }
    Behavior on border.color { ColorAnimation { duration: Theme.animMs(130, 90); easing.type: Easing.OutCubic } }
    Behavior on scale { NumberAnimation { duration: Theme.animMs(120, 90); easing.type: Easing.OutCubic } }

    SvgIcon {
        anchors.centerIn: parent
        opacity: root.checked ? 1.0 : 0.0
        visible: opacity > 0.01
        sourceName: "check"
        iconSize: 11
        color: Theme.accentFg
        Behavior on opacity { NumberAnimation { duration: Theme.animMs(120, 90); easing.type: Easing.OutCubic } }
    }

    Rectangle {
        anchors.fill: parent
        radius: root.radius
        color: "transparent"
        border.width: 1.5
        border.color: Theme.accent
        opacity: (root.activeFocus && root.focusReason !== Qt.MouseFocusReason) ? 0.85 : 0.0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: Theme.animMs(120, 90); easing.type: Easing.OutCubic } }
    }

    MouseArea {
        id: tbMouse
        anchors.fill: parent
        enabled: root.enabled
        hoverEnabled: root.enabled
        cursorShape: Qt.ArrowCursor
        onClicked: root.toggled(!root.checked)
    }
}
