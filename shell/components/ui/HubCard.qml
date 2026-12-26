import QtQuick
import QtQuick.Layouts
import "../.."
import "../common"

Rectangle {
    id: root

    property string iconName: ""
    property string title: ""
    property string subtitle: ""
    property string pillText: ""
    property string searchKeywords: ""
    property bool activeHighlight: false
    property bool spotlightActive: false
    property bool spotlightMatched: true
    default property alias control: ctrlSlot.data
    readonly property Item _contextHoverExclude: ctrlSlot

    readonly property bool hasControl: ctrlSlot.children.length > 0

    signal clicked()
    signal triggered()

    Layout.fillWidth: true
    height: 62
    implicitHeight: 62
    radius: Theme.radiusCard
    clip: true
    activeFocusOnTab: root.enabled
    opacity: spotlightMatched ? (enabled ? 1.0 : 0.42) : 0.28
    color: (spotlightActive && spotlightMatched)
        ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
        : (activeHighlight
            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, (enabled && hMouse.containsMouse) ? 0.16 : 0.10)
            : ((enabled && hMouse.containsMouse) ? Theme.cardHover : Theme.cardBg))
    border.width: (spotlightActive && spotlightMatched) ? 1.5 : 1
    border.color: (spotlightActive && spotlightMatched)
        ? Theme.accent
        : (activeHighlight
            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.48)
            : ((enabled && hMouse.containsMouse) ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45) : Theme.borderSubtle))
    scale: (enabled && hMouse.pressed) ? 0.988 : 1.0

    Keys.onSpacePressed: (event) => {
        if (root.enabled) {
            root.clicked();
            root.triggered();
            event.accepted = true;
        }
    }
    Keys.onReturnPressed: (event) => {
        if (root.enabled) {
            root.clicked();
            root.triggered();
            event.accepted = true;
        }
    }
    Keys.onEnterPressed: (event) => {
        if (root.enabled) {
            root.clicked();
            root.triggered();
            event.accepted = true;
        }
    }

    Behavior on opacity { NumberAnimation { duration: Theme.animMs(180, 90); easing.type: Easing.OutCubic } }
    Behavior on color { ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
    Behavior on border.color { ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
    Behavior on scale { NumberAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }

    RowLayout {
        z: 2
        anchors.fill: parent
        anchors.leftMargin: Theme.cardPadding
        anchors.rightMargin: Theme.cardPadding
        spacing: 12

        Rectangle {
            width: 32
            height: 32
            radius: Theme.radiusControl
            color: root.activeHighlight
                ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.16)
                : Theme.surfaceRaised
            border.width: 1
            border.color: root.activeHighlight
                ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.35)
                : ((root.enabled && hMouse.containsMouse) ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.35) : Theme.borderSubtle)
            Behavior on color { ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
            Behavior on border.color { ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }

            SvgIcon {
                visible: root.iconName !== ""
                anchors.centerIn: parent
                sourceName: root.iconName
                iconSize: 16
                color: root.activeHighlight ? Theme.accent : (root.hasControl ? Theme.textSub : Theme.text)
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
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }

            Text {
                visible: root.subtitle !== ""
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: root.subtitle
                color: Theme.textSub
                font.family: Theme.fontSans
                font.pixelSize: 11
                elide: Text.ElideRight
            }
        }

        RowLayout {
            id: ctrlSlot
            readonly property Item _contextHoverHost: root
            visible: root.hasControl
            z: 2
            spacing: Theme.controlSpacing
        }

        Rectangle {
            visible: !root.hasControl && root.pillText !== ""
            height: 24
            implicitWidth: pillLbl.implicitWidth + 18
            radius: 12
            color: Theme.surfaceRaised
            border.width: 1
            border.color: (root.enabled && hMouse.containsMouse)
                ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.35)
                : Theme.borderSubtle
            Behavior on border.color { ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }

            Text {
                id: pillLbl
                anchors.centerIn: parent
                text: root.pillText
                color: (root.enabled && hMouse.containsMouse) ? Theme.text : Theme.textSub
                font.family: Theme.fontMono
                font.pixelSize: 10
                Behavior on color { ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
            }
        }

        SvgIcon {
            visible: !root.hasControl
            sourceName: "chevron-right"
            iconSize: 14
            color: (root.enabled && hMouse.containsMouse) ? Theme.text : Theme.textMuted
            transform: Translate {
                x: (root.enabled && hMouse.containsMouse) ? 2 : 0
                Behavior on x { NumberAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
            }
            Behavior on color { ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
        }
    }

    Rectangle {
        anchors.fill: parent
        z: 10
        radius: root.radius
        color: "transparent"
        border.width: 1.5
        border.color: Theme.accent
        opacity: (root.activeFocus && root.focusReason !== Qt.MouseFocusReason) ? 0.85 : 0.0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: Theme.animMs(120, 90); easing.type: Easing.OutCubic } }
    }

    MouseArea {
        id: hMouse
        anchors.fill: parent
        z: 1
        enabled: root.enabled
        hoverEnabled: root.enabled
        cursorShape: Qt.ArrowCursor
        onClicked: {
            root.clicked();
            root.triggered();
        }
    }
}
