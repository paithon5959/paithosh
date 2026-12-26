import QtQuick
import QtQuick.Layouts
import "../.."
import "../common"

Item {
    id: root

    property string iconName: ""
    property color iconColor: Theme.textSub
    property string title: ""
    property string subtitle: ""
    property bool monoSubtitle: false
    property string searchKeywords: ""
    property bool showDivider: true
    property string unsupportedReason: ""
    property bool spotlightActive: false
    property bool spotlightMatched: true
    default property alias control: ctrlSlot.data

    readonly property bool isUnsupported: unsupportedReason !== ""
    readonly property Item _contextHoverExclude: ctrlSlot

    Layout.fillWidth: true
    implicitHeight: Math.max(Theme.rowMinHeight, rowLayout.implicitHeight + 20)
    clip: true
    opacity: spotlightMatched ? (isUnsupported ? 0.52 : 1.0) : 0.28

    Behavior on opacity {
        enabled: !Theme.reduceMotion
        NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
    }

    Rectangle {
        anchors.fill: parent
        anchors.margins: 2
        radius: Math.max(4, Theme.radiusCard - 2)
        color: (root.spotlightActive && root.spotlightMatched)
            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
            : "transparent"
        border.width: (root.spotlightActive && root.spotlightMatched) ? 1 : 0
        border.color: (root.spotlightActive && root.spotlightMatched)
            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.55)
            : "transparent"

        Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
        Behavior on border.color { enabled: !Theme.reduceMotion; ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
    }

    Rectangle {
        visible: root.showDivider
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: 1
        color: Theme.borderSubtle
    }

    RowLayout {
        id: rowLayout
        anchors.fill: parent
        anchors.leftMargin: Theme.cardPadding
        anchors.rightMargin: Theme.cardPadding
        anchors.topMargin: 10
        anchors.bottomMargin: 10
        spacing: 12

        Rectangle {
            visible: root.iconName !== ""
            width: 30
            height: 30
            radius: Theme.radiusControl
            color: Theme.surfaceRaised
            border.width: 1
            border.color: Theme.borderSubtle

            SvgIcon {
                anchors.centerIn: parent
                sourceName: root.iconName
                iconSize: 15
                color: root.iconColor
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            spacing: 2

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
                visible: root.subtitle !== ""
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: root.subtitle
                color: Theme.textSub
                font.family: root.monoSubtitle ? Theme.fontMono : Theme.fontSans
                font.pixelSize: 11
                elide: Text.ElideRight
            }
        }

        Rectangle {
            visible: root.isUnsupported
            height: 20
            implicitWidth: unsupLbl.implicitWidth + 14
            radius: 6
            clip: true
            color: Theme.surfaceRaised
            border.width: 1
            border.color: Theme.borderSubtle

            Text {
                id: unsupLbl
                anchors.centerIn: parent
                text: root.unsupportedReason
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: 10
                font.weight: Font.DemiBold
            }
        }

        RowLayout {
            id: ctrlSlot
            readonly property Item _contextHoverHost: root
            spacing: Theme.controlSpacing
            enabled: !root.isUnsupported
        }
    }
}
