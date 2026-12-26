import QtQuick
import QtQuick.Layouts
import "../.."

Rectangle {
    id: root

    default property alias rows: groupCol.data
    property bool animateHeight: true

    Layout.fillWidth: true
    implicitHeight: groupCol.implicitHeight
    radius: Theme.radiusCard
    color: Theme.cardBg
    border.width: 1
    border.color: Theme.borderSubtle
    clip: true

    Behavior on implicitHeight {
        enabled: root.animateHeight
        NumberAnimation { duration: Theme.animMs(180, 90); easing.type: Easing.OutCubic }
    }

    ColumnLayout {
        id: groupCol
        readonly property Item _contextHoverHost: root
        width: parent.width
        spacing: 0
    }
}
