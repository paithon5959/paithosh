import QtQuick
import QtQuick.Effects
import ".."

Item {
    id: root

    property string sourceName: ""
    property int iconSize: 16
    property color color: SddmTheme.text
    property bool preserveColor: false

    implicitWidth: iconSize
    implicitHeight: iconSize
    width: iconSize
    height: iconSize

    Image {
        id: img
        anchors.fill: parent
        source: root.sourceName ? Qt.resolvedUrl("../assets/icons/" + root.sourceName + ".svg") : ""
        sourceSize.width: SddmTheme.reduceMotion ? root.iconSize : root.iconSize * 2
        sourceSize.height: SddmTheme.reduceMotion ? root.iconSize : root.iconSize * 2
        fillMode: Image.PreserveAspectFit
        smooth: true
        visible: root.preserveColor && root.sourceName !== ""
    }

    Loader {
        anchors.fill: img
        active: !root.preserveColor && root.sourceName !== ""
        sourceComponent: MultiEffect {
            source: img
            colorization: 1.0
            colorizationColor: root.color
        }
    }
}
