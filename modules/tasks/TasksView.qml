import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import qs
import qs.components
import qs.components.common

FocusScope {
    id: root

    required property var shellState
    required property var api
    required property var moduleService
    required property string moduleDir

    implicitWidth: 920
    implicitHeight: 626

    // "today" | "upcoming" | "all" | "completed" | "timed" | "reminders"
    property string activeSection: "today"
    property string searchQuery: ""
    property bool scheduleExpanded: true

    // Quick-add state
    property bool addForTomorrow: false
    property bool addRemind: false

    readonly property var allTasks: (moduleService && moduleService.tasks) ? moduleService.tasks : []
    readonly property string todayIso: moduleService ? moduleService.todayIso : ""
    readonly property string tomorrowIso: moduleService ? moduleService.tomorrowIso : ""

    function _countFor(section) {
        if (moduleService) void moduleService.revision;
        let c = 0;
        for (let i = 0; i < allTasks.length; ++i) {
            const t = allTasks[i];
            if (!t) continue;
            if (section === "today" && !t.done && t.date === todayIso) c++;
            else if (section === "upcoming" && !t.done && t.date > todayIso) c++;
            else if (section === "all" && !t.done) c++;
            else if (section === "completed" && t.done) c++;
            else if (section === "timed" && !t.done && t.time && t.time !== "") c++;
            else if (section === "reminders" && !t.done && t.remind) c++;
        }
        return c;
    }

    readonly property var filteredTasks: {
        if (moduleService) void moduleService.revision;
        const q = searchQuery.trim().toLowerCase();
        const sec = activeSection;
        return allTasks.filter(function(t) {
            if (!t) return false;
            if (sec === "today" && (t.done || t.date !== todayIso)) return false;
            if (sec === "upcoming" && (t.done || t.date <= todayIso)) return false;
            if (sec === "all" && t.done) return false;
            if (sec === "completed" && !t.done) return false;
            if (sec === "timed" && (t.done || !t.time || t.time === "")) return false;
            if (sec === "reminders" && (t.done || !t.remind)) return false;
            if (q !== "") {
                const hay = (String(t.title || "") + " " + String(t.time || "") + " " + String(t.date || "")).toLowerCase();
                if (hay.indexOf(q) === -1) return false;
            }
            return true;
        });
    }

    readonly property string sectionTitle: {
        if (activeSection === "today") return "Today";
        if (activeSection === "upcoming") return "Upcoming";
        if (activeSection === "completed") return "Completed";
        if (activeSection === "timed") return "Scheduled";
        if (activeSection === "reminders") return "Reminders";
        return "All Tasks";
    }

    readonly property int completedCount: _countFor("completed")

    function formatDateLabel(dateIso) {
        if (!dateIso) return "";
        if (dateIso === todayIso) return "Today";
        if (dateIso === tomorrowIso) return "Tomorrow";
        return dateIso;
    }

    function submitQuickAdd() {
        if (!moduleService) return;
        const targetDate = addForTomorrow ? tomorrowIso : todayIso;
        const ok = moduleService.addTask(titleInput.text, targetDate, timeInput.text, addRemind);
        if (ok) {
            titleInput.text = "";
            timeInput.text = "";
            addRemind = false;
            titleInput.forceActiveFocus();
        }
    }

    component SidebarNavItem: Rectangle {
        id: navItem
        property string label: ""
        property string countText: ""
        property bool active: false
        property bool indented: false
        signal clicked()

        Layout.fillWidth: true
        height: indented ? 30 : 34
        radius: 8
        clip: true
        color: active
            ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.08)
            : (navMouse.containsMouse ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.05) : "transparent")
        scale: navMouse.pressed ? 0.97 : 1.0

        Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

        Rectangle {
            width: 3
            height: 15
            radius: 2
            anchors.left: parent.left
            anchors.leftMargin: indented ? 10 : 4
            anchors.verticalCenter: parent.verticalCenter
            color: Theme.accent
            opacity: navItem.active ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: indented ? 20 : 14
            anchors.rightMargin: 10
            spacing: 8

            Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: navItem.label
                color: navItem.active ? Theme.text : Theme.textSub
                font.family: Theme.fontSans
                font.pixelSize: indented ? 12 : 13
                font.weight: navItem.active ? Font.DemiBold : Font.Normal
                elide: Text.ElideRight
                Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
            }

            Text {
                visible: navItem.countText !== ""
                text: navItem.countText
                color: navItem.active ? Theme.text : Theme.textMuted
                font.family: Theme.fontMono
                font.pixelSize: 11
            }
        }

        MouseArea {
            id: navMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: navItem.clicked()
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        // --------------------------------------------------------------
        // Left Sidebar (224px, Theme.pillBg)
        // --------------------------------------------------------------
        Rectangle {
            Layout.preferredWidth: 224
            Layout.fillHeight: true
            color: Theme.pillBg
            clip: true

            ThemeGradientFill {
                anchors.fill: parent
                enabled: Theme.effectiveShellGradient
                color1: Theme.pillBg
                colorMid: Theme.pillBgMid
                color2: Theme.pillBg2
                cornerRadius: 0
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 10

                // Header
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Rectangle {
                        width: 34
                        height: 34
                        radius: 17
                        color: Theme.accent
                        SvgIcon {
                            anchors.centerIn: parent
                            sourceName: "list"
                            iconSize: 17
                            color: Theme.accentFg
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 1

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: "Tasks"
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 14
                            font.weight: Font.Bold
                            elide: Text.ElideRight
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: "Work List • Schedule"
                            color: Theme.textMuted
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                    }
                }

                // Filter input
                Rectangle {
                    Layout.fillWidth: true
                    height: 34
                    radius: 9
                    clip: true
                    color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, filterInput.activeFocus ? 0.10 : 0.06)
                    border.width: 1
                    border.color: filterInput.activeFocus ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.50) : Theme.borderSubtle
                    Behavior on border.color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 8

                        SvgIcon {
                            sourceName: "search"
                            iconSize: 14
                            color: Theme.textMuted
                        }

                        AnimatedTextInput {
                            id: filterInput
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            textColor: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            clip: true
                            onTextChanged: root.searchQuery = text
                            Text {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                text: "Filter..."
                                color: Theme.textMuted
                                font: filterInput.font
                                visible: filterInput.text.length === 0
                                elide: Text.ElideRight
                            }
                        }
                    }
                }

                // Primary navigation
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 3

                    SidebarNavItem {
                        label: "Today"
                        countText: String(root._countFor("today"))
                        active: root.activeSection === "today"
                        onClicked: root.activeSection = "today"
                    }
                    SidebarNavItem {
                        label: "Upcoming"
                        countText: String(root._countFor("upcoming"))
                        active: root.activeSection === "upcoming"
                        onClicked: root.activeSection = "upcoming"
                    }
                    SidebarNavItem {
                        label: "All Tasks"
                        countText: String(root._countFor("all"))
                        active: root.activeSection === "all"
                        onClicked: root.activeSection = "all"
                    }
                    SidebarNavItem {
                        label: "Completed"
                        countText: String(root.completedCount)
                        active: root.activeSection === "completed"
                        onClicked: root.activeSection = "completed"
                    }
                }

                // Collapsible Schedule group
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Rectangle {
                        Layout.fillWidth: true
                        height: 30
                        radius: 8
                        color: schedHdrMouse.containsMouse ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.05) : "transparent"
                        scale: schedHdrMouse.pressed ? 0.97 : 1.0
                        Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 10
                            spacing: 6

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: "Schedule"
                                color: Theme.textSub
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                elide: Text.ElideRight
                            }

                            SvgIcon {
                                sourceName: "chevron-right"
                                iconSize: 13
                                color: Theme.textMuted
                                rotation: root.scheduleExpanded ? 90 : 0
                                Behavior on rotation { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                            }
                        }

                        MouseArea {
                            id: schedHdrMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.scheduleExpanded = !root.scheduleExpanded
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.scheduleExpanded ? schedSubCol.implicitHeight : 0
                        clip: true
                        opacity: root.scheduleExpanded ? 1.0 : 0.0
                        Behavior on Layout.preferredHeight { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                        Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                        ColumnLayout {
                            id: schedSubCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            spacing: 2

                            SidebarNavItem {
                                label: "With Time"
                                countText: String(root._countFor("timed"))
                                active: root.activeSection === "timed"
                                indented: true
                                onClicked: root.activeSection = "timed"
                            }
                            SidebarNavItem {
                                label: "Reminders"
                                countText: String(root._countFor("reminders"))
                                active: root.activeSection === "reminders"
                                indented: true
                                onClicked: root.activeSection = "reminders"
                            }
                        }
                    }
                }

                Item { Layout.fillHeight: true }

                // Bottom action: Clear Completed
                Rectangle {
                    Layout.fillWidth: true
                    height: 34
                    radius: 8
                    clip: true
                    opacity: root.completedCount > 0 ? 1.0 : 0.45
                    color: clearMouse.containsMouse && root.completedCount > 0
                        ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.07)
                        : "transparent"
                    scale: clearMouse.pressed && root.completedCount > 0 ? 0.97 : 1.0
                    Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 8

                        SvgIcon {
                            sourceName: "trash"
                            iconSize: 14
                            color: Theme.textSub
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: "Clear Completed"
                            color: Theme.textSub
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            elide: Text.ElideRight
                        }

                        Text {
                            text: String(root.completedCount)
                            color: Theme.textMuted
                            font.family: Theme.fontMono
                            font.pixelSize: 11
                        }
                    }

                    MouseArea {
                        id: clearMouse
                        anchors.fill: parent
                        enabled: root.completedCount > 0
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (root.moduleService) root.moduleService.clearCompleted();
                        }
                    }
                }
            }
        }

        // 1px vertical divider
        Rectangle {
            Layout.preferredWidth: 1
            Layout.fillHeight: true
            color: Theme.borderSubtle
        }

        // --------------------------------------------------------------
        // Right Workspace (Theme.surfaceBg)
        // --------------------------------------------------------------
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: Theme.surfaceBg
            clip: true

            ThemeGradientFill {
                anchors.fill: parent
                enabled: Theme.effectiveSurfaceGradient
                color1: Theme.surfaceBg
                colorMid: Theme.surfaceBgMid
                color2: Theme.surfaceBg2
                cornerRadius: 0
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 18
                spacing: 12

                // Page header
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 2

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: root.sectionTitle
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 20
                            font.weight: Font.Bold
                            elide: Text.ElideRight
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: root.filteredTasks.length + (root.filteredTasks.length === 1 ? " task" : " tasks")
                            color: Theme.textMuted
                            font.family: Theme.fontMono
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                    }
                }

                // Transient status banner
                Rectangle {
                    id: bannerRect
                    readonly property bool shown: Boolean(root.moduleService && root.moduleService.statusBanner !== "")
                    readonly property color toneColor: (root.moduleService && root.moduleService.statusTone === "warn") ? Theme.warn : Theme.ok

                    Layout.fillWidth: true
                    Layout.preferredHeight: shown ? 36 : 0
                    visible: Layout.preferredHeight > 1
                    opacity: shown ? 1.0 : 0.0
                    radius: 10
                    clip: true
                    color: Qt.rgba(toneColor.r, toneColor.g, toneColor.b, 0.12)
                    border.width: 1
                    border.color: Qt.rgba(toneColor.r, toneColor.g, toneColor.b, 0.38)

                    Behavior on Layout.preferredHeight { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                    Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 10
                        spacing: 8

                        SvgIcon {
                            sourceName: (root.moduleService && root.moduleService.statusTone === "warn") ? "alert-triangle" : "check"
                            iconSize: 14
                            color: bannerRect.toneColor
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: root.moduleService ? root.moduleService.statusBanner : ""
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            elide: Text.ElideRight
                        }

                        Rectangle {
                            width: 24
                            height: 24
                            radius: 6
                            color: closeBannerMouse.containsMouse ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.10) : "transparent"
                            SvgIcon {
                                anchors.centerIn: parent
                                sourceName: "close"
                                iconSize: 12
                                color: Theme.textSub
                            }
                            MouseArea {
                                id: closeBannerMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: if (root.moduleService) root.moduleService.clearBanner()
                            }
                        }
                    }
                }

                // Quick-Add Bar
                Rectangle {
                    Layout.fillWidth: true
                    height: 46
                    radius: 12
                    clip: true
                    color: Theme.cardBg
                    border.width: 1
                    border.color: (titleInput.activeFocus || timeInput.activeFocus)
                        ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45)
                        : Theme.borderSubtle
                    Behavior on border.color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 8
                        spacing: 8

                        SvgIcon {
                            sourceName: "plus"
                            iconSize: 15
                            color: Theme.accent
                        }

                        AnimatedTextInput {
                            id: titleInput
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            textColor: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 13
                            clip: true
                            Keys.onReturnPressed: root.submitQuickAdd()
                            Keys.onEnterPressed: root.submitQuickAdd()
                            Text {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                text: "Add a task and press Enter..."
                                color: Theme.textMuted
                                font: titleInput.font
                                visible: titleInput.text.length === 0
                                elide: Text.ElideRight
                            }
                        }

                        // Time input (HH:MM)
                        Rectangle {
                            Layout.preferredWidth: 74
                            height: 30
                            radius: 8
                            clip: true
                            color: Theme.surfaceRaised
                            border.width: 1
                            border.color: timeInput.activeFocus
                                ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.50)
                                : Theme.borderSubtle

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 7
                                anchors.rightMargin: 7
                                spacing: 5

                                SvgIcon {
                                    sourceName: "clock"
                                    iconSize: 12
                                    color: Theme.textMuted
                                }

                                AnimatedTextInput {
                                    id: timeInput
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    textColor: Theme.text
                                    font.family: Theme.fontMono
                                    font.pixelSize: 11
                                    clip: true
                                    Keys.onReturnPressed: root.submitQuickAdd()
                                    Keys.onEnterPressed: root.submitQuickAdd()
                                    Text {
                                        anchors.fill: parent
                                        verticalAlignment: Text.AlignVCenter
                                        text: "HH:MM"
                                        color: Theme.textMuted
                                        font: timeInput.font
                                        visible: timeInput.text.length === 0
                                    }
                                }
                            }
                        }

                        // Day toggle (Today / Tomorrow)
                        PillButton {
                            text: root.addForTomorrow ? "Tomorrow" : "Today"
                            onClicked: root.addForTomorrow = !root.addForTomorrow
                        }

                        // Reminder bell toggle
                        Rectangle {
                            width: 30
                            height: 30
                            radius: 8
                            clip: true
                            color: root.addRemind
                                ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.18)
                                : (addBellMouse.containsMouse ? Theme.cardHover : Theme.surfaceRaised)
                            border.width: 1
                            border.color: root.addRemind
                                ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.55)
                                : Theme.borderSubtle
                            scale: addBellMouse.pressed ? 0.92 : 1.0
                            Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                            Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                            SvgIcon {
                                anchors.centerIn: parent
                                sourceName: root.addRemind ? "bell" : "bell-off"
                                iconSize: 14
                                color: root.addRemind ? Theme.accent : Theme.textSub
                            }

                            MouseArea {
                                id: addBellMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.addRemind = !root.addRemind
                            }
                        }

                        PillButton {
                            text: "Add"
                            active: true
                            onClicked: root.submitQuickAdd()
                        }
                    }
                }

                // Task list
                ListView {
                    id: taskList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 8
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    model: root.filteredTasks

                    ScrollBar.vertical: ScrollBar {
                        policy: ScrollBar.AsNeeded
                        width: 4
                    }

                    delegate: Rectangle {
                        id: taskCard
                        required property var modelData
                        readonly property bool overdue: root.moduleService ? root.moduleService.isOverdue(modelData) : false

                        width: taskList.width
                        height: 60
                        radius: 12
                        clip: true
                        color: cardMouse.containsMouse ? Theme.cardHover : Theme.cardBg
                        border.width: 1
                        border.color: overdue
                            ? Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.45)
                            : Theme.borderSubtle
                        scale: cardMouse.pressed ? 0.985 : 1.0

                        Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                        Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                        MouseArea {
                            id: cardMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.NoButton
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 12

                            // Checkbox
                            Rectangle {
                                width: 24
                                height: 24
                                radius: 7
                                clip: true
                                color: modelData.done
                                    ? Theme.accent
                                    : (chkMouse.containsMouse ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.10) : Theme.surfaceRaised)
                                border.width: 1
                                border.color: modelData.done ? Theme.accent : Theme.borderSubtle
                                scale: chkMouse.pressed ? 0.90 : 1.0
                                Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                SvgIcon {
                                    anchors.centerIn: parent
                                    sourceName: "check"
                                    iconSize: 13
                                    color: Theme.accentFg
                                    opacity: modelData.done ? 1.0 : 0.0
                                    Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                }

                                MouseArea {
                                    id: chkMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: if (root.moduleService) root.moduleService.toggleDone(modelData.id)
                                }
                            }

                            // Title + schedule metadata
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: 2

                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: modelData.title || ""
                                    color: modelData.done ? Theme.textMuted : Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    font.strikeout: Boolean(modelData.done)
                                    elide: Text.ElideRight
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Text {
                                        text: {
                                            const parts = [];
                                            if (modelData.time && modelData.time !== "") parts.push(modelData.time);
                                            const dl = root.formatDateLabel(modelData.date);
                                            if (dl !== "") parts.push(dl);
                                            if (modelData.remind && !modelData.done) {
                                                parts.push(modelData.reminded ? "Reminded" : "Reminder on");
                                            }
                                            return parts.join(" • ");
                                        }
                                        color: taskCard.overdue ? Theme.warn : Theme.textMuted
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                    }
                                }
                            }

                            // Reminder toggle button
                            Rectangle {
                                visible: !modelData.done && modelData.time && modelData.time !== ""
                                width: 30
                                height: 30
                                radius: 8
                                clip: true
                                color: modelData.remind
                                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.16)
                                    : (bellMouse.containsMouse ? Theme.cardHover : Theme.surfaceRaised)
                                border.width: 1
                                border.color: modelData.remind
                                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45)
                                    : Theme.borderSubtle
                                scale: bellMouse.pressed ? 0.92 : 1.0
                                Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                SvgIcon {
                                    anchors.centerIn: parent
                                    sourceName: modelData.remind ? "bell" : "bell-off"
                                    iconSize: 14
                                    color: modelData.remind ? Theme.accent : Theme.textSub
                                }

                                MouseArea {
                                    id: bellMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: if (root.moduleService) root.moduleService.toggleRemind(modelData.id)
                                }
                            }

                            // Delete button
                            PillButton {
                                text: "Remove"
                                danger: true
                                onClicked: if (root.moduleService) root.moduleService.deleteTask(modelData.id)
                            }
                        }
                    }

                    // Empty state
                    ColumnLayout {
                        anchors.centerIn: parent
                        visible: taskList.count === 0
                        spacing: 8

                        SvgIcon {
                            Layout.alignment: Qt.AlignHCenter
                            sourceName: "list"
                            iconSize: 28
                            color: Theme.textMuted
                        }

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: root.searchQuery.trim() !== "" ? "No matching tasks" : "No tasks here yet"
                            color: Theme.textSub
                            font.family: Theme.fontSans
                            font.pixelSize: 13
                            font.weight: Font.Medium
                        }

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: "Type a task above and press Enter to add it."
                            color: Theme.textMuted
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                        }
                    }
                }
            }
        }
    }
}
