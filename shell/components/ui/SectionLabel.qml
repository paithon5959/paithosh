import QtQuick
import QtQuick.Layouts
import "../.."

Text {
    id: root

    property bool spotlightDimmed: false

    Layout.fillWidth: true
    Layout.minimumWidth: 0
    Layout.topMargin: 4
    font.family: Theme.fontSans
    font.pixelSize: 11
    font.weight: Font.DemiBold
    color: Theme.textMuted
    elide: Text.ElideRight
    opacity: spotlightDimmed ? 0.55 : 1.0

    Behavior on opacity {
        NumberAnimation { duration: Theme.animMs(180, 90); easing.type: Easing.OutCubic }
    }
}
