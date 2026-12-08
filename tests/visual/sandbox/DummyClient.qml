import QtQuick
import QtQuick.Layouts
import Quickshell
import "../../../shell"
import "../../../shell/components/common"

FloatingWindow {
    id: root

    title: Quickshell.env("PVT_DUMMY_TITLE") || "Paithosh Test Window"
    implicitWidth: 460
    implicitHeight: 300
    minimumSize: Qt.size(280, 180)
    color: Theme.surfaceBg

    Rectangle {
        anchors.fill: parent
        color: Theme.surfaceBg
        border.width: 1
        border.color: Theme.borderSubtle

        ColumnLayout {
            anchors.centerIn: parent
            width: Math.min(parent.width - 48, 360)
            spacing: 10

            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: 8

                Rectangle {
                    width: 34
                    height: 34
                    radius: 10
                    color: Theme.surfaceRaised
                    border.width: 1
                    border.color: Theme.borderSubtle

                    SvgIcon {
                        anchors.centerIn: parent
                        sourceName: "layers"
                        iconSize: 16
                        color: Theme.text
                    }
                }

                Text {
                    text: root.title
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: 15
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    Layout.maximumWidth: 280
                }
            }

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: Math.round(root.width) + "x" + Math.round(root.height) + " • Real Wayland Client"
                color: Theme.textSub
                font.family: Theme.fontMono
                font.pixelSize: 11
            }
        }
    }
}
