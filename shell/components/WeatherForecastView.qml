import QtQuick
import QtQuick.Layouts
import ".."
import "../services"
import "common"
import "ui" as UI

Item {
    id: root

    required property var shellState

    property int selectedIndex: 0

    focus: true
    Keys.onEscapePressed: root.shellState.collapseIslandApp()

    readonly property bool isMonochrome: Theme.accent.hslSaturation < 0.08
    readonly property color iconAccent: isMonochrome ? Theme.text : Theme.accent
    readonly property var forecastList: WeatherService.dailyForecast || []
    readonly property var selectedDay: (selectedIndex >= 0 && selectedIndex < forecastList.length)
        ? forecastList[selectedIndex]
        : null
    readonly property bool showingToday: selectedIndex === 0 || !selectedDay

    readonly property var tempBounds: {
        const list = root.forecastList;
        if (list.length === 0) return { min: 0, max: 30 };
        let lo = Infinity;
        let hi = -Infinity;
        for (let i = 0; i < list.length; i++) {
            if (list[i].tempMin < lo) lo = list[i].tempMin;
            if (list[i].tempMax > hi) hi = list[i].tempMax;
        }
        if (!isFinite(lo) || !isFinite(hi)) return { min: 0, max: 30 };
        if (hi - lo < 1) return { min: lo - 1, max: hi + 1 };
        return { min: lo, max: hi };
    }

    function normPos(temp) {
        const span = tempBounds.max - tempBounds.min;
        if (span <= 0) return 0;
        return Math.max(0, Math.min(1, (temp - tempBounds.min) / span));
    }

    RowLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 16

        // Left Pane: Current / Selected Day Summary (fixed 248px for comfortable reading)
        ColumnLayout {
            Layout.fillWidth: false
            Layout.preferredWidth: 248
            Layout.minimumWidth: 248
            Layout.maximumWidth: 248
            Layout.fillHeight: true
            spacing: 12

            // Location + Refresh
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: WeatherService.locationName
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: 17
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }

                UI.Button {
                    variant: "subtle"
                    iconName: "refresh"
                    iconSize: 14
                    fixedWidth: 30
                    fixedHeight: 30
                    horizontalPadding: 0
                    onClicked: WeatherService.refresh()
                }
            }

            Item { Layout.fillHeight: true }

            // Hero Temperature + Condition Icon
            RowLayout {
                Layout.fillWidth: true
                spacing: 14

                Rectangle {
                    Layout.preferredWidth: 48
                    Layout.preferredHeight: 48
                    radius: 12
                    color: Theme.surfaceRaised
                    border.width: 1
                    border.color: Theme.borderSubtle

                    SvgIcon {
                        anchors.centerIn: parent
                        sourceName: root.showingToday ? WeatherService.conditionIcon : root.selectedDay.icon
                        iconSize: 24
                        color: root.iconAccent
                    }
                }

                Text {
                    text: root.showingToday
                        ? (WeatherService.tempCelsius + "°")
                        : (root.selectedDay.tempMax + "°")
                    color: Theme.text
                    font.family: Theme.fontMono
                    font.pixelSize: 46
                    font.weight: Font.Medium
                }

                Text {
                    visible: !root.showingToday
                    Layout.alignment: Qt.AlignBottom
                    Layout.bottomMargin: 8
                    text: root.selectedDay ? ("/ " + root.selectedDay.tempMin + "°") : ""
                    color: Theme.textMuted
                    font.family: Theme.fontMono
                    font.pixelSize: 17
                }

                Item { Layout.fillWidth: true }
            }

            // Condition Label
            Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: root.showingToday
                    ? WeatherService.conditionText
                    : (root.selectedDay.dayLabel + " • " + root.selectedDay.condition)
                color: Theme.textSub
                font.family: Theme.fontSans
                font.pixelSize: 15
                font.weight: Font.Medium
                elide: Text.ElideRight
            }

            // Structured 2-Tile Metrics (readable at a glance, zero eye strain)
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 54
                    radius: 10
                    color: Theme.cardBg
                    border.width: 1
                    border.color: Theme.borderSubtle
                    clip: true

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        anchors.topMargin: 8
                        anchors.bottomMargin: 8
                        spacing: 2

                        Row {
                            spacing: 5
                            SvgIcon {
                                anchors.verticalCenter: parent.verticalCenter
                                sourceName: "droplet"
                                iconSize: 12
                                color: Theme.textMuted
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: root.showingToday ? "Humidity" : "Rain"
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: root.showingToday
                                ? (WeatherService.humidityPct + "%")
                                : (root.selectedDay.rainPct + "%")
                            color: Theme.text
                            font.family: Theme.fontMono
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 54
                    radius: 10
                    color: Theme.cardBg
                    border.width: 1
                    border.color: Theme.borderSubtle
                    clip: true

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        anchors.topMargin: 8
                        anchors.bottomMargin: 8
                        spacing: 2

                        Row {
                            spacing: 5
                            SvgIcon {
                                anchors.verticalCenter: parent.verticalCenter
                                sourceName: root.showingToday ? "wind" : "sun"
                                iconSize: 12
                                color: Theme.textMuted
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: root.showingToday ? "Wind" : "Range"
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: root.showingToday
                                ? (WeatherService.windKmh + " km/h")
                                : (root.selectedDay.tempMin + "°–" + root.selectedDay.tempMax + "°")
                            color: Theme.text
                            font.family: Theme.fontMono
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                    }
                }
            }

            Item { Layout.fillHeight: true }

            // Footer High/Low Range
            Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: {
                    if (root.forecastList.length === 0) return "";
                    if (root.showingToday) {
                        const t = root.forecastList[0];
                        return "High " + t.tempMax + "° • Low " + t.tempMin + "°";
                    }
                    return "Select Today for live conditions";
                }
                color: Theme.textSub
                font.family: root.showingToday ? Theme.fontMono : Theme.fontSans
                font.pixelSize: 12
                elide: Text.ElideRight
            }
        }

        // Hairline Vertical Divider
        Rectangle {
            Layout.fillHeight: true
            Layout.topMargin: 4
            Layout.bottomMargin: 4
            Layout.preferredWidth: 1
            color: Theme.borderSubtle
        }

        // Right Pane: 7-Day Forecast Table with Proportional Range Bars
        ColumnLayout {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.fillHeight: true
            spacing: 6

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: "7-day forecast"
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                }

                UI.Button {
                    variant: "subtle"
                    iconName: "close"
                    iconSize: 13
                    fixedWidth: 28
                    fixedHeight: 28
                    horizontalPadding: 0
                    onClicked: root.shellState.collapseIslandApp()
                }
            }

            // Empty State
            Text {
                visible: root.forecastList.length === 0
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.fillHeight: true
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                text: "Loading forecast"
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: 12
                elide: Text.ElideRight
            }

            // 7-Day Rows
            ColumnLayout {
                visible: root.forecastList.length > 0
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 2

                Repeater {
                    model: root.forecastList
                    delegate: Rectangle {
                        id: dayRow
                        required property var modelData
                        required property int index
                        readonly property bool isToday: index === 0
                        readonly property bool isSelected: index === root.selectedIndex
                        readonly property bool isEmphasized: isToday || isSelected

                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: 8
                        clip: true
                        color: isSelected
                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.12)
                            : (rowMouse.containsMouse ? Theme.cardHover : "transparent")
                        border.width: 1
                        border.color: isSelected
                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.30)
                            : "transparent"
                        scale: rowMouse.pressed ? 0.985 : 1.0

                        Behavior on color {
                            enabled: !Theme.reduceMotion
                            ColorAnimation { duration: 160; easing.type: Easing.OutCubic }
                        }
                        Behavior on border.color {
                            enabled: !Theme.reduceMotion
                            ColorAnimation { duration: 160; easing.type: Easing.OutCubic }
                        }
                        Behavior on scale {
                            enabled: !Theme.reduceMotion
                            NumberAnimation { duration: 180; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 10

                            Text {
                                Layout.preferredWidth: 46
                                text: dayRow.modelData.dayLabel
                                color: dayRow.isEmphasized ? Theme.text : Theme.textSub
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: dayRow.isEmphasized ? Font.DemiBold : Font.Normal
                                elide: Text.ElideRight
                            }

                            Item {
                                Layout.preferredWidth: 20
                                Layout.preferredHeight: 20
                                SvgIcon {
                                    anchors.centerIn: parent
                                    sourceName: dayRow.modelData.icon
                                    iconSize: 15
                                    color: dayRow.isEmphasized ? root.iconAccent : Theme.textSub
                                }
                            }

                            Text {
                                Layout.preferredWidth: 36
                                horizontalAlignment: Text.AlignRight
                                text: dayRow.modelData.rainPct > 0 ? (dayRow.modelData.rainPct + "%") : "–"
                                color: dayRow.modelData.rainPct >= 30 ? Theme.info : Theme.textMuted
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                            }

                            Text {
                                Layout.preferredWidth: 30
                                horizontalAlignment: Text.AlignRight
                                text: dayRow.modelData.tempMin + "°"
                                color: Theme.textMuted
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                            }

                            // Proportional Weekly Temperature Range Bar
                            Rectangle {
                                id: rangeTrack
                                Layout.fillWidth: true
                                Layout.minimumWidth: 48
                                Layout.preferredHeight: 4
                                radius: 2
                                color: Theme.cardBg
                                clip: true

                                Rectangle {
                                    readonly property real startFrac: root.normPos(dayRow.modelData.tempMin)
                                    readonly property real endFrac: root.normPos(dayRow.modelData.tempMax)

                                    x: Math.round(rangeTrack.width * startFrac)
                                    width: Math.max(6, Math.round(rangeTrack.width * (endFrac - startFrac)))
                                    height: rangeTrack.height
                                    radius: 2
                                    color: dayRow.isEmphasized ? root.iconAccent : Theme.textSub
                                    opacity: dayRow.isEmphasized ? 0.95 : 0.45
                                    clip: true

                                    Behavior on x {
                                        enabled: !Theme.reduceMotion
                                        NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
                                    }
                                    Behavior on width {
                                        enabled: !Theme.reduceMotion
                                        NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
                                    }
                                }
                            }

                            Text {
                                Layout.preferredWidth: 30
                                horizontalAlignment: Text.AlignRight
                                text: dayRow.modelData.tempMax + "°"
                                color: Theme.text
                                font.family: Theme.fontMono
                                font.pixelSize: 12
                                font.weight: dayRow.isEmphasized ? Font.DemiBold : Font.Normal
                            }
                        }

                        MouseArea {
                            id: rowMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.ArrowCursor
                            onClicked: root.selectedIndex = dayRow.index
                        }
                    }
                }
            }
        }
    }
}
