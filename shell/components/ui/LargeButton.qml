import QtQuick
import QtQuick.Layouts
import "../.."
import "../common"

Rectangle {
    id: root

    property string title: ""
    property string subtitle: ""
    property string badge: ""
    property string iconName: ""
    property int iconSize: 15
    property bool active: false
    property string orientation: "vertical" // "vertical" | "horizontal"
    property int cardHeight: 74
    property bool wrapSubtitle: false
    property bool spotlightActive: false
    property bool spotlightMatched: true
    default property alias leading: leadingSlot.data

    readonly property bool hasLeading: leadingSlot.children.length > 0

    signal clicked()
    signal triggered()

    Layout.fillWidth: true
    implicitHeight: cardHeight
    height: cardHeight
    radius: Theme.radiusLargeCard
    clip: true
    activeFocusOnTab: root.enabled
    opacity: spotlightMatched ? (enabled ? 1.0 : 0.42) : 0.28
    color: (spotlightActive && spotlightMatched)
        ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
        : (active ? Theme.cardHover : ((root.enabled && cardMouse.containsMouse) ? Theme.cardHover : Theme.cardBg))
    border.width: (active || (spotlightActive && spotlightMatched)) ? 2 : 1
    border.color: (active || (spotlightActive && spotlightMatched))
        ? Theme.accent
        : ((root.enabled && cardMouse.containsMouse) ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45) : Theme.borderSubtle)
    scale: (root.enabled && cardMouse.pressed) ? Theme.pressScaleCard : 1.0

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
        anchors.fill: parent
        anchors.margins: 11
        spacing: root.hasLeading ? 12 : 0

        Item {
            id: leadingSlot
            readonly property Item _contextHoverHost: root
            visible: root.hasLeading
            Layout.preferredWidth: childrenRect.width
            Layout.preferredHeight: childrenRect.height
            Layout.alignment: Qt.AlignVCenter
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumWidth: 0
            spacing: 4

            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                SvgIcon {
                    visible: root.iconName !== "" && !root.hasLeading
                    sourceName: root.iconName
                    iconSize: root.iconSize
                    color: root.active ? Theme.accent : Theme.textSub
                }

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

                Rectangle {
                    visible: root.active || root.badge !== ""
                    implicitWidth: badgeLbl.implicitWidth + 10
                    height: 18
                    radius: 9
                    clip: true
                    color: root.active ? Theme.accent : Theme.pillBg

                    ThemeGradientFill {
                        anchors.fill: parent
                        enabled: root.active && Theme.effectiveAccentGradient
                        color1: Theme.accent
                        colorMid: Theme.accentMid
                        color2: Theme.accent2
                        cornerRadius: 9
                    }

                    Text {
                        id: badgeLbl
                        anchors.centerIn: parent
                        text: root.active ? "Active" : root.badge
                        color: root.active ? Theme.accentFg : Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: 10
                        font.weight: Font.DemiBold
                    }
                }
            }

            Text {
                visible: root.subtitle !== ""
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: root.subtitle
                color: Theme.textSub
                font.family: Theme.fontSans
                font.pixelSize: 11
                wrapMode: root.wrapSubtitle ? Text.WordWrap : Text.NoWrap
                elide: root.wrapSubtitle ? Text.ElideNone : Text.ElideRight
                maximumLineCount: root.wrapSubtitle ? 2 : 1
            }
        }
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
        id: cardMouse
        anchors.fill: parent
        enabled: root.enabled
        hoverEnabled: root.enabled
        cursorShape: Qt.ArrowCursor
        onClicked: {
            root.clicked();
            root.triggered();
        }
    }
}
