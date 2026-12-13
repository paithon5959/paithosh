import QtQuick
import QtQuick.Layouts
import "../.."
import "../common"

Rectangle {
    id: root

    property bool expanded: false
    property string title: "Advanced Settings"
    property string subtitle: "Fine-tune raw parameters & custom overrides"
    default property alias content: advCol.data

    Layout.fillWidth: true
    implicitHeight: advHeader.height + (expanded ? advBody.implicitHeight : 0)
    radius: Theme.radiusCard
    color: Theme.cardBg
    border.width: 1
    border.color: (root.enabled && advMouse.containsMouse)
        ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.40)
        : Theme.borderSubtle
    scale: (root.enabled && advMouse.pressed) ? 0.99 : 1.0
    clip: true

    Behavior on implicitHeight { enabled: !Theme.reduceMotion; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
    Behavior on border.color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
    Behavior on scale { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }

    Rectangle {
        id: advHeader
        width: parent.width
        height: 50
        color: (root.enabled && advMouse.containsMouse) ? Theme.cardHover : "transparent"
        Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Theme.cardPadding
            anchors.rightMargin: Theme.cardPadding
            spacing: 10

            SvgIcon {
                sourceName: "settings"
                iconSize: 15
                color: (root.enabled && advMouse.containsMouse) ? Theme.text : Theme.textMuted
                Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs } }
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
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }

                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: root.subtitle
                    color: Theme.textSub
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    elide: Text.ElideRight
                }
            }

            Rectangle {
                implicitWidth: advToggleLbl.implicitWidth + 16
                height: 24
                radius: 12
                color: (root.enabled && advMouse.containsMouse) ? Theme.surfaceRaised : Theme.pillBg
                border.width: 1
                border.color: (root.enabled && advMouse.containsMouse)
                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.35)
                    : Theme.borderSubtle

                Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs } }
                Behavior on border.color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs } }

                Text {
                    id: advToggleLbl
                    anchors.centerIn: parent
                    text: root.expanded ? "Hide ▴" : "Show ▾"
                    color: (root.enabled && advMouse.containsMouse) ? Theme.text : Theme.textSub
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    font.weight: Font.Medium
                    Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs } }
                }
            }
        }

        MouseArea {
            id: advMouse
            anchors.fill: parent
            enabled: root.enabled
            hoverEnabled: root.enabled
            cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: root.expanded = !root.expanded
        }
    }

    Item {
        id: advBody
        y: advHeader.height
        width: parent.width
        implicitHeight: advCol.implicitHeight
        visible: root.expanded

        Rectangle {
            width: parent.width
            height: 1
            color: Theme.borderSubtle
        }

        ColumnLayout {
            id: advCol
            width: parent.width
            spacing: 0
        }
    }
}
