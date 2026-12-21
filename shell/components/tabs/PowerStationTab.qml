import QtQuick
import QtQuick.Layouts
import "../.."
import "../../services"
import "../common"
import "../ui" as UI

Item {
    id: root

    implicitWidth: 408
    implicitHeight: col.implicitHeight

    readonly property var powerModes: [
        { key: "power-saver", label: "Power save", icon: "moon" },
        { key: "balanced", label: "Balanced", icon: "gauge" },
        { key: "performance", label: "Performance", icon: "bolt" }
    ]

    readonly property int activeModeIndex: {
        for (let i = 0; i < powerModes.length; ++i) {
            if (powerModes[i].key === PowerService.powerProfileKey) return i;
        }
        return 1;
    }

    readonly property string batteryStateLabel: {
        if (PowerService.charging) return "Charging";
        if (PowerService.lowBatteryAlert) return "Low battery";
        return "On battery";
    }

    readonly property string batteryMetaText: {
        const raw = PowerService.timeRemaining;
        const hasTime = raw !== "Charging (AC)" && raw !== "On Battery";
        const parts = [];
        if (hasTime) parts.push(raw);
        if (PowerService.chargeWatts > 0) parts.push(PowerService.chargeWatts + " W");
        return parts.join(" • ");
    }

    readonly property string batteryIconName: {
        if (PowerService.charging) return "plug";
        if (PowerService.lowBatteryAlert) return "battery-low";
        return "bolt";
    }

    readonly property color batteryStateColor: {
        if (PowerService.charging) return Theme.ok;
        if (PowerService.lowBatteryAlert) return Theme.dangerText;
        return Theme.textSub;
    }

    onActiveModeIndexChanged: {
        summaryFade.stop();
        summaryFade.restart();
    }

    ColumnLayout {
        id: col
        width: parent.width
        spacing: 12

        // 1. Battery Hero Card
        Rectangle {
            id: batteryCard
            Layout.fillWidth: true
            implicitHeight: batteryCol.implicitHeight + 24
            radius: 14
            clip: true
            color: Theme.cardBg
            border.width: 1
            border.color: {
                if (PowerService.lowBatteryAlert) return Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.42);
                if (PowerService.charging) return Qt.rgba(Theme.ok.r, Theme.ok.g, Theme.ok.b, 0.34);
                return Theme.borderSubtle;
            }

            Behavior on border.color {
                enabled: !Theme.reduceMotion
                ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic }
            }

            ColumnLayout {
                id: batteryCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 14
                anchors.topMargin: 12
                anchors.bottomMargin: 12
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    ColumnLayout {
                        spacing: 0
                        Layout.alignment: Qt.AlignVCenter

                        Text {
                            text: "Battery"
                            color: Theme.textMuted
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            font.weight: Font.Medium
                        }

                        RowLayout {
                            spacing: 3

                            Text {
                                text: PowerService.batteryPct
                                color: Theme.text
                                font.family: Theme.fontMono
                                font.pixelSize: 26
                                font.weight: Font.DemiBold
                            }

                            Text {
                                text: "%"
                                color: Theme.textSub
                                font.family: Theme.fontMono
                                font.pixelSize: 13
                                font.weight: Font.Medium
                                Layout.alignment: Qt.AlignBottom
                                Layout.bottomMargin: 4
                            }
                        }
                    }

                    Item { Layout.fillWidth: true }

                    ColumnLayout {
                        Layout.alignment: Qt.AlignVCenter | Qt.AlignRight
                        Layout.minimumWidth: 0
                        spacing: 2

                        RowLayout {
                            Layout.alignment: Qt.AlignRight
                            spacing: 5

                            SvgIcon {
                                sourceName: root.batteryIconName
                                iconSize: 13
                                color: root.batteryStateColor
                                Layout.alignment: Qt.AlignVCenter
                            }

                            Text {
                                text: root.batteryStateLabel
                                color: root.batteryStateColor
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight

                                Behavior on color {
                                    enabled: !Theme.reduceMotion
                                    ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic }
                                }
                            }
                        }

                        Text {
                            visible: root.batteryMetaText !== ""
                            Layout.alignment: Qt.AlignRight
                            Layout.maximumWidth: 230
                            text: root.batteryMetaText
                            color: Theme.textSub
                            font.family: Theme.fontMono
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                    }
                }

                UI.ProgressBar {
                    value: PowerService.batteryPct
                    barHeight: 6
                    trackColor: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.10)
                    tone: PowerService.lowBatteryAlert ? "danger" : (PowerService.charging ? "ok" : "accent")
                }
            }
        }

        // 2. Power Mode Segmented Control
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                UI.SectionLabel {
                    Layout.topMargin: 0
                    text: "Power mode"
                }

                Text {
                    visible: !PowerService.powerProfilesAvailable
                    text: "Unavailable"
                    color: Theme.textMuted
                    font.family: Theme.fontMono
                    font.pixelSize: 11
                }
            }

            Rectangle {
                id: modeTrack
                Layout.fillWidth: true
                height: 38
                radius: 12
                clip: true
                color: Theme.cardBg
                border.width: 1
                border.color: Theme.borderSubtle
                opacity: PowerService.powerProfilesAvailable ? 1.0 : 0.45

                readonly property real segmentWidth: Math.max(0, (width - 6 - 6) / 3)

                // Sliding active thumb (synced 1:1 with segment grid)
                Rectangle {
                    id: modeThumb
                    y: 3
                    height: modeTrack.height - 6
                    width: modeTrack.segmentWidth
                    x: 3 + root.activeModeIndex * (modeTrack.segmentWidth + 3)
                    radius: 9
                    color: Theme.surfaceRaised
                    border.width: 1
                    border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42)

                    Behavior on x {
                        enabled: !Theme.reduceMotion
                        NumberAnimation {
                            duration: Theme.springMs
                            easing.type: Theme.motionEasing
                            easing.overshoot: Theme.springOvershoot
                        }
                    }
                    Behavior on border.color {
                        enabled: !Theme.reduceMotion
                        ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic }
                    }
                }

                RowLayout {
                    id: modeRow
                    anchors.fill: parent
                    anchors.margins: 3
                    spacing: 3

                    Repeater {
                        model: root.powerModes
                        delegate: Item {
                            id: modeSeg
                            required property var modelData
                            required property int index

                            readonly property bool isActive: root.activeModeIndex === index
                            readonly property bool canSelect: PowerService.powerProfilesAvailable
                                && (modelData.key !== "performance" || PowerService.hasPerformanceProfile)

                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.minimumWidth: 0
                            opacity: canSelect ? 1.0 : 0.38
                            scale: (canSelect && modeMouse.pressed) ? Theme.pressScaleBtn : 1.0

                            Behavior on scale {
                                enabled: !Theme.reduceMotion
                                NumberAnimation {
                                    duration: Theme.hoverMs
                                    easing.type: Theme.motionEasing
                                    easing.overshoot: Theme.springOvershoot
                                }
                            }

                            Rectangle {
                                anchors.fill: parent
                                radius: 9
                                color: (!modeSeg.isActive && modeSeg.canSelect && modeMouse.containsMouse)
                                    ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.06)
                                    : "transparent"

                                Behavior on color {
                                    enabled: !Theme.reduceMotion
                                    ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic }
                                }
                            }

                            RowLayout {
                                anchors.centerIn: parent
                                width: Math.min(implicitWidth, Math.max(0, parent.width - 10))
                                spacing: 5

                                SvgIcon {
                                    sourceName: modeSeg.modelData.icon
                                    iconSize: 13
                                    color: modeSeg.isActive
                                        ? Theme.accent
                                        : (modeMouse.containsMouse ? Theme.text : Theme.textSub)
                                    Layout.alignment: Qt.AlignVCenter
                                }

                                Text {
                                    Layout.fillWidth: false
                                    Layout.minimumWidth: 0
                                    text: modeSeg.modelData.label
                                    color: modeSeg.isActive
                                        ? Theme.text
                                        : (modeMouse.containsMouse ? Theme.text : Theme.textSub)
                                    font.family: Theme.fontSans
                                    font.pixelSize: 11
                                    font.weight: modeSeg.isActive ? Font.DemiBold : Font.Medium
                                    elide: Text.ElideRight

                                    Behavior on color {
                                        enabled: !Theme.reduceMotion
                                        ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic }
                                    }
                                }
                            }

                            MouseArea {
                                id: modeMouse
                                anchors.fill: parent
                                enabled: modeSeg.canSelect
                                hoverEnabled: true
                                cursorShape: modeSeg.canSelect ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: PowerService.setPowerProfile(modeSeg.modelData.key)
                            }
                        }
                    }
                }
            }

            Text {
                id: modeSummary
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: PowerService.powerProfileInfo.summary
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: 11
                wrapMode: Text.WordWrap
                lineHeight: 1.25

                NumberAnimation {
                    id: summaryFade
                    target: modeSummary
                    property: "opacity"
                    from: Theme.reduceMotion ? 1.0 : 0.45
                    to: 1.0
                    duration: Theme.hoverMs
                    easing.type: Easing.OutCubic
                }
            }
        }

        // 3. Session & System Power Actions (primary Lock/Suspend row + guarded overflow menu)
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6

            UI.SectionLabel {
                Layout.topMargin: 0
                text: "Session"
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                component PowerActionButton: UI.Button {
                    id: pwrBtn
                    required property var modelData
                    property bool flashed: false

                    text: flashed ? modelData.flash : modelData.label
                    iconName: modelData.icon
                    iconSize: 14
                    variant: "secondary"
                    fillWidth: true
                    Layout.preferredWidth: 0
                    Layout.minimumWidth: 0
                    fixedHeight: 38
                    radius: 10
                    onClicked: {
                        flashed = true;
                        flashReset.restart();
                        PowerService.executeAction(modelData.label);
                    }

                    Timer {
                        id: flashReset
                        interval: 1200
                        repeat: false
                        onTriggered: pwrBtn.flashed = false
                    }
                }

                Repeater {
                    model: [
                        { label: "Lock", flash: "Locked", icon: "lock" },
                        { label: "Suspend", flash: "Suspending", icon: "moon" }
                    ]
                    delegate: PowerActionButton {}
                }

                UI.Button {
                    id: sessionMenuBtn
                    iconName: "power"
                    iconSize: 14
                    variant: "secondary"
                    Layout.preferredWidth: 38
                    Layout.minimumWidth: 38
                    fixedHeight: 38
                    radius: 10
                    onClicked: {
                        const menu = root._ensureSessionMenu();
                        if (!menu) return;
                        const host = menu.parent || root;
                        menu.menuWidth = 176;
                        const pt = sessionMenuBtn.mapToItem(host, sessionMenuBtn.width - menu.menuWidth, sessionMenuBtn.height + 6);
                        menu.openAt(pt.x, pt.y, [
                            {
                                text: "Logout",
                                iconName: "log-out",
                                action: () => PowerService.executeAction("Logout")
                            },
                            {
                                text: "Reboot",
                                iconName: "refresh",
                                action: () => PowerService.executeAction("Reboot")
                            },
                            { separator: true },
                            {
                                text: "Shutdown",
                                iconName: "power",
                                danger: true,
                                action: () => PowerService.executeAction("Shutdown")
                            }
                        ], {
                            alignRight: true,
                            anchorHeight: sessionMenuBtn.height,
                            gap: 6
                        });
                    }
                }
            }
        }
    }

    property var _sessionMenu: null

    function _resolveMenuHost() {
        let p = root.parent;
        let top = root;
        while (p) {
            if (p.width > 0 && p.height > 0) top = p;
            p = p.parent;
        }
        return top;
    }

    function _ensureSessionMenu() {
        const host = _resolveMenuHost();
        if (_sessionMenu && _sessionMenu.parent === host) return _sessionMenu;
        if (_sessionMenu) {
            _sessionMenu.destroy();
            _sessionMenu = null;
        }
        const comp = Qt.createComponent("../common/ContextMenu.qml");
        if (comp.status === Component.Ready) {
            _sessionMenu = comp.createObject(host, { z: 250 });
        }
        return _sessionMenu;
    }

    Component.onDestruction: {
        if (_sessionMenu) {
            _sessionMenu.destroy();
            _sessionMenu = null;
        }
    }
}
