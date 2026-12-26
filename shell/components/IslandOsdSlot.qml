import QtQuick
import ".."
import "common"

IslandSlot {
    id: osdSlot

    property string kind: "vol"
    property real value: 0
    property real shownValue: 0

    maxSlotWidth: 290

    Item { width: 16; height: 1 }

    SvgIcon {
        anchors.verticalCenter: parent.verticalCenter
        sourceName: osdSlot.kind === "bri" ? "sun" : (osdSlot.kind === "mute" ? "volume-x" : "volume")
        iconSize: 20
        color: osdSlot.kind === "mute" ? Theme.dangerText : Theme.text
    }

    Item { width: 10; height: 1 }

    Rectangle {
        visible: osdSlot.kind !== "mute"
        anchors.verticalCenter: parent.verticalCenter
        width: 170
        height: 8
        radius: 4
        color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.18)
        clip: true

        Rectangle {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            radius: 4
            color: Theme.text
            width: Math.max(0, Math.min(parent.width, parent.width * (osdSlot.value / 100.0)))
            clip: true

            Behavior on width {
                NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
            }
        }
    }

    Text {
        visible: osdSlot.kind === "mute"
        anchors.verticalCenter: parent.verticalCenter
        text: "Audio Muted"
        color: Theme.dangerText
        font.family: Theme.fontSans
        font.pixelSize: 13
        font.weight: Font.DemiBold
    }

    Item { visible: osdSlot.kind !== "mute"; width: 10; height: 1 }

    Text {
        visible: osdSlot.kind !== "mute"
        anchors.verticalCenter: parent.verticalCenter
        width: 44
        horizontalAlignment: Text.AlignRight
        text: Math.round(osdSlot.shownValue) + "%"
        color: Theme.text
        font.family: Theme.fontMono
        font.pixelSize: 15
        font.weight: Font.DemiBold
    }

    Item { width: 14; height: 1 }
}
