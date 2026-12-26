import QtQuick
import QtQuick.Layouts
import "../.."
import "../common"

Rectangle {
    id: root

    property bool expanded: false
    property string title: "Advanced Settings"
    property string subtitle: "Fine-tune raw parameters & custom overrides"
    property string iconName: "settings"
    property bool monoSubtitle: false
    default property alias content: advCol.data

    Layout.fillWidth: true
    implicitHeight: advHeader.height + advBody.height
    radius: Theme.radiusCard
    color: root.expanded ? Theme.cardBg : "transparent"
    border.width: 1
    border.color: (root.enabled && advMouse.containsMouse)
        ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.40)
        : Theme.borderSubtle
    clip: true

    Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
    Behavior on border.color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }

    Rectangle {
        id: advHeader
        width: parent.width
        height: 48
        radius: Theme.radiusCard
        color: (root.enabled && advMouse.containsMouse) ? Theme.cardHover : "transparent"
        scale: (root.enabled && advMouse.pressed) ? 0.99 : 1.0

        Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
        Behavior on scale { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.hoverMs; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            spacing: 10

            SvgIcon {
                sourceName: root.iconName
                iconSize: 15
                color: (root.enabled && (advMouse.containsMouse || root.expanded)) ? Theme.text : Theme.textMuted
                Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 1

                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: root.title
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: 13
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                }

                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    visible: root.subtitle !== ""
                    text: root.subtitle
                    color: Theme.textSub
                    font.family: root.monoSubtitle ? Theme.fontMono : Theme.fontSans
                    font.pixelSize: 11
                    elide: root.monoSubtitle ? Text.ElideMiddle : Text.ElideRight
                }
            }

            SvgIcon {
                sourceName: "chevron-right"
                iconSize: 14
                color: (root.enabled && (advMouse.containsMouse || root.expanded)) ? Theme.text : Theme.textSub
                rotation: root.expanded ? 90 : 0
                Behavior on rotation { enabled: !Theme.reduceMotion; NumberAnimation { duration: Math.max(80, Math.round(Theme.smoothMs * 0.8)); easing.type: Easing.OutCubic } }
                Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
            }
        }

        MouseArea {
            id: advMouse
            anchors.fill: parent
            enabled: root.enabled
            hoverEnabled: root.enabled
            cursorShape: Qt.ArrowCursor
            onClicked: root.expanded = !root.expanded
        }
    }

    Item {
        id: advBody
        y: advHeader.height
        width: parent.width
        height: root.expanded ? advCol.implicitHeight : 0
        opacity: root.expanded ? 1.0 : 0.0
        visible: root.expanded || height > 1 || opacity > 0.01
        clip: true

        Behavior on height { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
        Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: Math.max(60, Math.round(Theme.smoothMs * 0.8)); easing.type: Easing.OutCubic } }

        ColumnLayout {
            id: advCol
            readonly property Item _contextHoverHost: root
            width: parent.width
            spacing: 0
        }
    }
}
