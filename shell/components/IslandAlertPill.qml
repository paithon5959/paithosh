import QtQuick
import ".."
import "../services"
import "common"

LiquidSplitSlot {
    id: alertSlot

    // 1 = overheat, 2 = low battery, 3 = charger (lockscreen)
    property int alertMode: 0
    property string customText: ""
    property bool customPositive: false
    property bool interactive: true
    signal hoveredChangedTo(bool isHovered)
    signal clicked()

    targetWidth: Math.min(240, Math.max(140, Math.ceil(alertRow.implicitWidth) + 38))
    fallbackBorderColor: Qt.rgba(alertPill.alertTint.r, alertPill.alertTint.g, alertPill.alertTint.b, 0.45)

    Item {
        id: alertPill
        anchors.fill: parent
        clip: true

        readonly property color alertTint: {
            if (alertSlot.alertMode === 1) return Theme.dangerText;
            if (alertSlot.alertMode === 3) return alertSlot.customPositive ? Theme.ok : Theme.warn;
            return Theme.warn;
        }
        readonly property string alertIcon: {
            if (alertSlot.alertMode === 1) return "thermometer";
            if (alertSlot.alertMode === 3) return "bolt";
            return "battery-low";
        }
        readonly property string alertMsg: {
            if (alertSlot.alertMode === 1) {
                return TelemetryService.overheatAlert ? (TelemetryService.cpuTempC + "℃ Overheat") : "92℃ Overheat";
            }
            if (alertSlot.alertMode === 3) {
                return alertSlot.customText !== "" ? alertSlot.customText : "Charging";
            }
            return PowerService.lowBatteryAlert ? (PowerService.batteryPct + "% Low Battery") : "7% Low Battery";
        }

        Row {
            id: alertRow
            anchors.centerIn: parent
            spacing: 9

            SvgIcon {
                anchors.verticalCenter: parent.verticalCenter
                sourceName: alertPill.alertIcon
                iconSize: 18
                color: alertPill.alertTint
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: alertPill.alertMsg
                color: alertPill.alertTint
                font.family: Theme.fontSans
                font.pixelSize: 16
                font.weight: Font.DemiBold
                elide: Text.ElideRight
                width: Math.min(implicitWidth, 165)
            }
        }

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            enabled: alertSlot.interactive
            cursorShape: alertSlot.interactive ? Qt.PointingHandCursor : Qt.ArrowCursor
            onEntered: alertSlot.hoveredChangedTo(true)
            onExited: alertSlot.hoveredChangedTo(false)
            onClicked: alertSlot.clicked()
        }
    }
}
