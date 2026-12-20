import QtQuick
import QtQuick.Layouts
import Quickshell
import ".."
import "common"
import "ui" as UI

Item {
    id: root

    required property var shellState

    focus: true

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    readonly property var todayDate: clock.date || new Date()
    readonly property int todayYear: todayDate.getFullYear()
    readonly property int todayMonth: todayDate.getMonth()
    readonly property int todayDay: todayDate.getDate()

    property int displayYear: todayYear
    property int displayMonth: todayMonth

    readonly property bool isCurrentMonth: displayYear === todayYear && displayMonth === todayMonth
    readonly property int _pressMs: Theme.reduceMotion ? 90 : Math.max(80, Math.round(180 / Math.max(0.1, Theme.speedMultiplier)))

    readonly property var monthNames: [
        "January", "February", "March", "April", "May", "June",
        "July", "August", "September", "October", "November", "December"
    ]
    readonly property var weekdayNames: ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

    readonly property var calendarCells: {
        const y = root.displayYear;
        const m = root.displayMonth;
        const firstDay = new Date(y, m, 1);
        // Monday-first offset: Sun(0)->6, Mon(1)->0 ... Sat(6)->5
        const startOffset = (firstDay.getDay() + 6) % 7;
        const daysInMonth = new Date(y, m + 1, 0).getDate();
        const daysInPrev = new Date(y, m, 0).getDate();

        const cells = [];
        for (let i = 0; i < 42; i++) {
            const idx = i - startOffset + 1;
            if (idx < 1) {
                const pm = m === 0 ? 11 : m - 1;
                const py = m === 0 ? y - 1 : y;
                cells.push({ day: daysInPrev + idx, month: pm, year: py, inMonth: false });
            } else if (idx > daysInMonth) {
                const nm = m === 11 ? 0 : m + 1;
                const ny = m === 11 ? y + 1 : y;
                cells.push({ day: idx - daysInMonth, month: nm, year: ny, inMonth: false });
            } else {
                cells.push({ day: idx, month: m, year: y, inMonth: true });
            }
        }
        return cells;
    }

    function stepMonth(delta) {
        let m = displayMonth + delta;
        let y = displayYear;
        if (m < 0) { m = 11; y -= 1; }
        else if (m > 11) { m = 0; y += 1; }
        displayYear = y;
        displayMonth = m;
    }

    function goToday() {
        displayYear = todayYear;
        displayMonth = todayMonth;
    }

    Keys.onLeftPressed: stepMonth(-1)
    Keys.onRightPressed: stepMonth(1)
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Home || event.key === Qt.Key_T) {
            goToday();
            event.accepted = true;
        } else if (event.key === Qt.Key_Escape) {
            root.shellState.closeIslandApp();
            event.accepted = true;
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 20
        spacing: 12

        // Header: Month Year + Today + Prev/Next
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            RowLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 6

                Text {
                    text: root.monthNames[root.displayMonth]
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: 16
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    Layout.minimumWidth: 0
                }

                Text {
                    text: String(root.displayYear)
                    color: Theme.textSub
                    font.family: Theme.fontMono
                    font.pixelSize: 15
                    font.weight: Font.Medium
                }

                Item { Layout.fillWidth: true }
            }

            UI.Button {
                variant: "subtle"
                text: "Today"
                fontSize: 11
                horizontalPadding: 9
                fixedHeight: 28
                radius: 8
                opacity: root.isCurrentMonth ? 0.0 : 1.0
                visible: opacity > 0.01
                enabled: !root.isCurrentMonth
                Behavior on opacity { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                onClicked: root.goToday()
            }

            UI.Button {
                variant: "subtle"
                iconName: "arrow-left"
                iconSize: 13
                fixedWidth: 28
                fixedHeight: 28
                horizontalPadding: 0
                radius: 8
                onClicked: root.stepMonth(-1)
            }

            UI.Button {
                variant: "subtle"
                iconName: "arrow-right"
                iconSize: 13
                fixedWidth: 28
                fixedHeight: 28
                horizontalPadding: 0
                radius: 8
                onClicked: root.stepMonth(1)
            }
        }

        // Weekday Labels (Mon - Sun)
        GridLayout {
            Layout.fillWidth: true
            columns: 7
            columnSpacing: 4

            Repeater {
                model: root.weekdayNames
                delegate: Text {
                    required property string modelData
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    horizontalAlignment: Text.AlignHCenter
                    text: modelData
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: 10
                    font.weight: Font.DemiBold
                    font.letterSpacing: 0.5
                    elide: Text.ElideRight
                }
            }
        }

        // 6x7 Day Grid
        GridLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            columns: 7
            rows: 6
            columnSpacing: 4
            rowSpacing: 4

            Repeater {
                model: root.calendarCells
                delegate: Rectangle {
                    required property var modelData
                    readonly property bool isToday: modelData.year === root.todayYear
                        && modelData.month === root.todayMonth
                        && modelData.day === root.todayDay

                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: 9
                    clip: true
                    color: {
                        if (isToday) return Theme.accent;
                        if (cellMouse.containsMouse) return Theme.cardHover;
                        return "transparent";
                    }
                    scale: cellMouse.pressed ? Theme.pressScaleBtn : 1.0

                    Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                    Behavior on scale { enabled: !Theme.reduceMotion; NumberAnimation { duration: root._pressMs; easing.type: Theme.motionEasing; easing.overshoot: Theme.springOvershoot } }

                    Text {
                        anchors.centerIn: parent
                        text: String(modelData.day)
                        color: isToday ? Theme.accentFg : (modelData.inMonth ? Theme.text : Theme.textMuted)
                        opacity: isToday || modelData.inMonth ? 1.0 : 0.45
                        font.family: Theme.fontMono
                        font.pixelSize: 13
                        font.weight: isToday ? Font.Bold : Font.Medium
                    }

                    MouseArea {
                        id: cellMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: modelData.inMonth ? Qt.ArrowCursor : Qt.PointingHandCursor
                        onClicked: {
                            if (!modelData.inMonth) {
                                root.displayYear = modelData.year;
                                root.displayMonth = modelData.month;
                            }
                        }
                    }
                }
            }
        }
    }
}
