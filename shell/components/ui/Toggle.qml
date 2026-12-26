import QtQuick
import "../.."
import "../common"

Rectangle {
    id: root

    property bool checked: false
    signal toggled(bool nextVal)

    width: Theme.toggleWidth
    height: Theme.toggleHeight
    implicitWidth: Theme.toggleWidth
    implicitHeight: Theme.toggleHeight
    radius: Math.round(height / 2)
    clip: true
    activeFocusOnTab: root.enabled
    opacity: enabled ? 1.0 : 0.38
    color: checked
        ? Theme.accent
        : ((root.enabled && swMouse.containsMouse)
            ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.22)
            : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.14))
    border.width: 1
    border.color: checked
        ? Theme.accent
        : ((root.enabled && swMouse.containsMouse)
            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45)
            : Theme.borderSubtle)
    scale: (root.enabled && swMouse.pressed) ? Theme.pressScaleBtn : 1.0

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

    Behavior on color { ColorAnimation { duration: Theme.animMs(150, 90); easing.type: Easing.OutCubic } }
    Behavior on border.color { ColorAnimation { duration: Theme.animMs(150, 90); easing.type: Easing.OutCubic } }
    Behavior on scale { NumberAnimation { duration: Theme.animMs(120, 90); easing.type: Easing.OutCubic } }

    ThemeGradientFill {
        anchors.fill: parent
        anchors.margins: 1
        enabled: root.checked && Theme.effectiveAccentGradient
        color1: Theme.accent
        colorMid: Theme.accentMid
        color2: Theme.accent2
        cornerRadius: Math.max(2, root.radius - 1)
    }

    Rectangle {
        readonly property int thumbSize: Math.max(10, root.height - 6)
        width: thumbSize
        height: thumbSize
        radius: thumbSize / 2
        y: Math.round((root.height - thumbSize) / 2)
        x: root.checked ? (root.width - thumbSize - 3) : 3
        color: root.checked ? Theme.accentFg : Theme.text
        Behavior on x { NumberAnimation { duration: Theme.animMs(150, 90); easing.type: Easing.OutCubic } }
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
        id: swMouse
        anchors.fill: parent
        enabled: root.enabled
        hoverEnabled: root.enabled
        cursorShape: Qt.ArrowCursor
        onClicked: root.toggled(!root.checked)
    }
}
