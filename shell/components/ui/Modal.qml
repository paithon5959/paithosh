import QtQuick
import QtQuick.Layouts
import "../.."
import "../common"

FocusScope {
    id: root

    property bool open: false
    property string title: ""
    property string subtitle: ""
    property int cardWidth: 396
    property string cancelText: "Cancel"
    property string confirmText: ""
    property bool confirmDanger: false
    property bool confirmEnabled: true
    property bool showFooter: true
    property bool dismissOnBackdrop: true
    property string errorText: ""
    default property alias content: bodyCol.data
    property alias footer: customFooterSlot.data

    signal closed()
    signal confirmed()

    function shake() {
        if (!Theme.reduceMotion) shakeAnim.restart();
    }

    onOpenChanged: {
        if (root.open) {
            Qt.callLater(function() {
                if (root.open && !root.activeFocus) root.forceActiveFocus();
            });
        }
    }

    anchors.fill: parent
    z: 200
    visible: open || opacity > 0.01
    opacity: open ? 1.0 : 0.0
    focus: open

    Behavior on opacity {
        NumberAnimation { duration: Theme.animMs(150, 90); easing.type: Easing.OutCubic }
    }

    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.56)
    }

    Keys.onEscapePressed: (event) => {
        if (root.open) {
            root.closed();
            event.accepted = true;
        }
    }

    MouseArea {
        anchors.fill: parent
        enabled: root.open
        hoverEnabled: true
        onClicked: if (root.dismissOnBackdrop) root.closed()
    }

    SequentialAnimation {
        id: shakeAnim
        NumberAnimation { target: card; property: "anchors.horizontalCenterOffset"; to: -8; duration: 45; easing.type: Easing.OutCubic }
        NumberAnimation { target: card; property: "anchors.horizontalCenterOffset"; to: 8; duration: 45; easing.type: Easing.OutCubic }
        NumberAnimation { target: card; property: "anchors.horizontalCenterOffset"; to: -6; duration: 45; easing.type: Easing.OutCubic }
        NumberAnimation { target: card; property: "anchors.horizontalCenterOffset"; to: 0; duration: 45; easing.type: Easing.OutCubic }
    }

    Rectangle {
        id: card
        anchors.centerIn: parent
        width: Math.min(Math.max(260, parent.width - 48), root.cardWidth)
        implicitHeight: cardCol.implicitHeight + Theme.modalPadding * 2
        radius: Theme.radiusModal
        clip: true
        color: Theme.surfaceRaised
        border.width: 1
        border.color: Theme.borderSubtle
        scale: Theme.reduceMotion ? 1.0 : (root.open ? 1.0 : 0.94)

        Behavior on scale {
            NumberAnimation {
                duration: Theme.animMs(190, 90)
                easing.type: Theme.reduceMotion ? Easing.OutCubic : Easing.OutBack
                easing.overshoot: Theme.springOvershoot
            }
        }

        ThemeGradientFill {
            anchors.fill: parent
            anchors.margins: 1
            enabled: Theme.effectiveSurfaceGradient
            color1: Theme.surfaceRaised
            colorMid: Theme.surfaceBgMid
            color2: Theme.surfaceBg2
            cornerRadius: Math.max(2, Theme.radiusModal - 1)
        }

        MouseArea {
            anchors.fill: parent
            onClicked: (mouse) => { mouse.accepted = true; }
        }

        ColumnLayout {
            id: cardCol
            anchors.fill: parent
            anchors.margins: Theme.modalPadding
            spacing: 12

            Text {
                visible: root.title !== ""
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: root.title
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: 15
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
                font.pixelSize: 12
                wrapMode: Text.WordWrap
            }

            ColumnLayout {
                id: bodyCol
                readonly property Item _contextHoverHost: root
                visible: children.length > 0
                Layout.fillWidth: true
                spacing: 10
            }

            Text {
                visible: root.errorText !== ""
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: root.errorText
                color: Theme.dangerText
                font.family: Theme.fontSans
                font.pixelSize: 11
                wrapMode: Text.WordWrap
            }

            Item {
                id: customFooterSlot
                visible: root.showFooter && children.length > 0
                Layout.fillWidth: true
                implicitHeight: childrenRect.height
            }

            RowLayout {
                visible: root.showFooter && customFooterSlot.children.length === 0
                Layout.fillWidth: true
                spacing: Theme.controlSpacing

                Item { Layout.fillWidth: true }

                Button {
                    visible: root.cancelText !== ""
                    text: root.cancelText
                    variant: "secondary"
                    onClicked: root.closed()
                }

                Button {
                    visible: root.confirmText !== ""
                    text: root.confirmText
                    variant: root.confirmDanger ? "danger" : "primary"
                    active: true
                    enabled: root.confirmEnabled
                    onClicked: root.confirmed()
                }
            }
        }
    }
}
