import QtQuick
import QtQuick.Effects
import "../.."

Rectangle {
    id: root

    default property alias contentData: contentItem.data
    readonly property alias contentItem: contentItem

    clip: true

    Item {
        id: maskItem
        anchors.fill: contentItem
        visible: false
        layer.enabled: !Theme.reduceMotion && root.radius > 0 && root.visible

        Rectangle {
            anchors.fill: parent
            radius: Math.max(0, root.radius - root.border.width)
            color: "#ffffff"
        }
    }

    Item {
        id: contentItem
        anchors.fill: parent
        anchors.margins: root.border.width
        clip: true
        layer.enabled: !Theme.reduceMotion && root.radius > 0 && root.visible
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: maskItem
            maskThresholdMin: 0.5
            maskSpreadAtMin: 0.5
        }
    }
}
