import QtQuick
import QtQuick.Layouts
import "../.."

Text {
    id: root

    property bool spotlightDimmed: false

    Layout.fillWidth: true
    Layout.topMargin: 4
    font.family: Theme.fontSans
    font.pixelSize: 11
    font.weight: Font.DemiBold
    color: Theme.textMuted
    elide: Text.ElideRight
    opacity: spotlightDimmed ? 0.55 : 1.0

    Behavior on opacity {
        enabled: !Theme.reduceMotion
        NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
    }
}
