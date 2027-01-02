import QtQuick
import QtQuick.Layouts
import "../.."
import ".."
import "../../services"
import "../common"
import "../ui" as UI

Item {
    id: root

    property string procFilter: ""
    property string activeSection: "apps" // "apps" | "procs"
    property string sortBy: "cpu" // "cpu" | "ram"
    property bool shellOnly: false
    property var pendingKillTarget: null

    function sortItems(src) {
        const byRam = root.sortBy === "ram";
        return src.slice().sort((a, b) => byRam
            ? ((b.rssKb || 0) - (a.rssKb || 0)) || ((b.cpuVal || 0) - (a.cpuVal || 0))
            : ((b.cpuVal || 0) - (a.cpuVal || 0)) || ((b.rssKb || 0) - (a.rssKb || 0)));
    }

    readonly property var filteredApps: {
        const q = procFilter.trim().toLowerCase();
        const src = TelemetryService.appList || [];
        if (q === "") return sortItems(src);
        const out = [];
        for (let i = 0; i < src.length; ++i) {
            const nameMatch = (src[i].name || "").toLowerCase().indexOf(q) !== -1;
            const titleMatch = (src[i].title || "").toLowerCase().indexOf(q) !== -1;
            if (nameMatch || titleMatch) out.push(src[i]);
        }
        return sortItems(out);
    }

    readonly property var filteredProcs: {
        const q = procFilter.trim().toLowerCase();
        const src = TelemetryService.processList || [];
        const shMap = TelemetryService.shellPidsMap || ({});
        const out = [];
        for (let i = 0; i < src.length; ++i) {
            const p = src[i];
            if (root.shellOnly && !shMap[p.pid]) continue;
            if (q !== "" && p.name.toLowerCase().indexOf(q) === -1) continue;
            out.push(p);
        }
        return sortItems(out);
    }

    implicitWidth: 720
    implicitHeight: mainRow.implicitHeight

    function animateSparklines() {
        cpuRow.animate();
        ramRow.animate();
        gpuRow.animate();
        netSpark.animateDraw();
    }

    onActiveSectionChanged: {
        if (activeSection !== "procs" && shellOnly) shellOnly = false;
        listSwitchAnim.restart();
    }
    onSortByChanged: listSwitchAnim.restart()
    onShellOnlyChanged: listSwitchAnim.restart()

    SequentialAnimation {
        id: listSwitchAnim
        ParallelAnimation {
            NumberAnimation {
                target: listContainer
                property: "opacity"
                from: Theme.reduceMotion ? 1.0 : 0.45
                to: 1.0
                duration: Theme.hoverMs
                easing.type: Easing.OutCubic
            }
            NumberAnimation {
                target: listContainer
                property: "y"
                from: Theme.reduceMotion ? 0 : 4
                to: 0
                duration: Theme.hoverMs
                easing.type: Easing.OutCubic
            }
        }
    }

    component TelemetryRow: Item {
        id: rowItem
        property string iconName: ""
        property string label: ""
        property string detailText: ""
        property int pct: 0
        property var points: []

        readonly property bool isHigh: pct >= 85
        readonly property bool isCrit: pct >= 95
        readonly property color metricColor: isCrit ? Theme.danger : (isHigh ? Theme.warn : Theme.accent)

        function animate() { spark.animateDraw(); }

        Layout.fillWidth: true
        Layout.preferredHeight: 74
        clip: true

        ColumnLayout {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            anchors.topMargin: 9
            anchors.bottomMargin: 9
            spacing: 5

            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                SvgIcon {
                    sourceName: rowItem.iconName
                    iconSize: 13
                    color: Theme.textSub
                    Layout.alignment: Qt.AlignVCenter
                }
                Text {
                    text: rowItem.label
                    color: Theme.textSub
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                }
                Text {
                    text: rowItem.detailText
                    visible: text.length > 0
                    color: Theme.textMuted
                    font.family: Theme.fontMono
                    font.pixelSize: 10
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    elide: Text.ElideRight
                }
                Item {
                    Layout.fillWidth: true
                    visible: rowItem.detailText.length === 0
                }
                Text {
                    text: rowItem.pct + "%"
                    color: rowItem.isCrit ? Theme.dangerText : (rowItem.isHigh ? Theme.warn : Theme.text)
                    font.family: Theme.fontMono
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                    Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                }
            }

            Sparkline {
                id: spark
                Layout.fillWidth: true
                Layout.fillHeight: true
                points: rowItem.points
                lineColor: rowItem.metricColor
            }
        }
    }

    RowLayout {
        id: mainRow
        width: parent.width
        spacing: 12

        // LEFT COLUMN: Unified Telemetry Stack (CPU, RAM, GPU, NET + Meta Footer)
        Rectangle {
            id: telemetryCard
            readonly property bool tempCrit: TelemetryService.cpuTempC >= 90

            Layout.preferredWidth: 276
            Layout.fillHeight: true
            implicitHeight: telemetryCol.implicitHeight
            radius: 14
            color: Theme.cardBg
            border.width: 1
            border.color: tempCrit
                ? Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.40)
                : Theme.borderSubtle
            clip: true

            Behavior on border.color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }

            ColumnLayout {
                id: telemetryCol
                width: parent.width
                spacing: 0

                TelemetryRow {
                    id: cpuRow
                    iconName: "cpu"
                    label: "CPU"
                    pct: TelemetryService.cpuPct
                    points: TelemetryService.cpuHistory
                }

                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: Theme.borderSubtle }

                TelemetryRow {
                    id: ramRow
                    iconName: "activity"
                    label: "RAM"
                    pct: TelemetryService.ramPct
                    points: TelemetryService.ramHistory
                }

                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: Theme.borderSubtle }

                TelemetryRow {
                    id: gpuRow
                    iconName: "monitor"
                    label: "GPU"
                    detailText: TelemetryService.gpuDetail
                    pct: TelemetryService.gpuPct
                    points: TelemetryService.gpuHistory
                }

                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: Theme.borderSubtle }

                // NET Dual-Line Row
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 74
                    clip: true

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        anchors.topMargin: 9
                        anchors.bottomMargin: 9
                        spacing: 5

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            SvgIcon {
                                sourceName: "globe"
                                iconSize: 13
                                color: Theme.textSub
                                Layout.alignment: Qt.AlignVCenter
                            }
                            Text {
                                text: "NET"
                                color: Theme.textSub
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                            }
                            Item { Layout.fillWidth: true }
                            Text {
                                text: "↓" + TelemetryService.netDownText
                                color: Theme.text
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                                Layout.minimumWidth: 0
                                elide: Text.ElideRight
                            }
                            Text {
                                text: "↑" + TelemetryService.netUpText
                                color: Theme.textSub
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                                Layout.minimumWidth: 0
                                elide: Text.ElideRight
                            }
                        }

                        Sparkline {
                            id: netSpark
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            points: TelemetryService.netDownHistory
                            lineColor: Theme.accent
                            secondaryPoints: TelemetryService.netUpHistory
                            secondaryLineColor: Theme.textSub
                        }
                    }
                }

                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: Theme.borderSubtle }

                // Shell Footprint Row (qs + daemons; click to filter Processes)
                Rectangle {
                    id: shellRow
                    readonly property bool isSelected: root.activeSection === "procs" && root.shellOnly
                    Layout.fillWidth: true
                    Layout.preferredHeight: 50
                    color: isSelected
                        ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.12)
                        : (shellRowMouse.containsMouse ? Theme.cardHover : "transparent")
                    clip: true

                    Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        anchors.topMargin: 8
                        anchors.bottomMargin: 8
                        spacing: 2

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            SvgIcon {
                                sourceName: "layers"
                                iconSize: 13
                                color: shellRow.isSelected ? Theme.accent : Theme.textSub
                                Layout.alignment: Qt.AlignVCenter
                            }
                            Text {
                                text: "Shell"
                                color: shellRow.isSelected ? Theme.accent : Theme.textSub
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                            }
                            Item { Layout.fillWidth: true }
                            Text {
                                text: TelemetryService.shellCpu + "% • " + TelemetryService.shellMemText
                                color: shellRow.isSelected ? Theme.accent : Theme.text
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                                Layout.minimumWidth: 0
                                elide: Text.ElideRight
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: TelemetryService.shellDetailText
                            visible: text.length > 0
                            color: Theme.textMuted
                            font.family: Theme.fontMono
                            font.pixelSize: 10
                            elide: Text.ElideRight
                        }
                    }

                    MouseArea {
                        id: shellRowMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.ArrowCursor
                        onClicked: {
                            if (shellRow.isSelected) {
                                root.shellOnly = false;
                            } else {
                                root.shellOnly = true;
                                root.activeSection = "procs";
                            }
                        }
                    }
                }

                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: Theme.borderSubtle }

                // Compact 2-Row Meta Footer (Temp + Up / Mem + Swap)
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 54

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        anchors.topMargin: 8
                        anchors.bottomMargin: 8
                        spacing: 4

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            RowLayout {
                                spacing: 4
                                Layout.minimumWidth: 0

                                SvgIcon {
                                    sourceName: "thermometer"
                                    iconSize: 12
                                    color: TelemetryService.cpuTempC >= 90
                                        ? Theme.dangerText
                                        : (TelemetryService.cpuTempC >= 75 ? Theme.warn : Theme.textSub)
                                    Layout.alignment: Qt.AlignVCenter
                                }
                                Text {
                                    text: TelemetryService.cpuTempC > 0 ? (TelemetryService.cpuTempC + "°C") : "--°C"
                                    color: TelemetryService.cpuTempC >= 90
                                        ? Theme.dangerText
                                        : (TelemetryService.cpuTempC >= 75 ? Theme.warn : Theme.textSub)
                                    font.family: Theme.fontMono
                                    font.pixelSize: 11
                                    elide: Text.ElideRight
                                }
                            }

                            Item { Layout.fillWidth: true }

                            Text {
                                text: TelemetryService.uptimeText
                                color: Theme.textSub
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                                Layout.minimumWidth: 0
                                elide: Text.ElideRight
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Text {
                                text: TelemetryService.memSummary
                                color: Theme.textSub
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                                Layout.minimumWidth: 0
                                elide: Text.ElideRight
                            }

                            Item { Layout.fillWidth: true }

                            Text {
                                text: TelemetryService.swapSummary
                                color: Theme.textMuted
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                                Layout.minimumWidth: 0
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }
        }

        // RIGHT COLUMN: Compact Controls + Tall Hairline Process List
        ColumnLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: telemetryCard.implicitHeight
            spacing: 8

            // Row 1: Applications / Processes (left) + CPU / RAM Sort (right)
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Rectangle {
                    Layout.fillWidth: true
                    height: 32
                    radius: 10
                    color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.035)
                    border.width: 1
                    border.color: Theme.borderSubtle
                    clip: true

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 3
                        spacing: 3

                        Repeater {
                            model: [
                                { key: "apps", label: "Applications", count: TelemetryService.appList ? TelemetryService.appList.length : 0 },
                                { key: "procs", label: "Processes", count: TelemetryService.processList ? TelemetryService.processList.length : 0 }
                            ]

                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool selected: root.activeSection === modelData.key

                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.minimumWidth: 0
                                radius: 7
                                clip: true
                                color: selected
                                    ? Theme.surfaceRaised
                                    : (secMouse.containsMouse ? Theme.cardBg : "transparent")
                                scale: secMouse.pressed ? Theme.pressScaleBtn : 1.0

                                Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                                Behavior on scale { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.hoverMs; easing.type: Theme.motionEasing; easing.overshoot: Theme.springOvershoot } }

                                RowLayout {
                                    anchors.centerIn: parent
                                    width: Math.min(implicitWidth, Math.max(0, parent.width - 10))
                                    spacing: 5

                                    Text {
                                        text: modelData.label
                                        color: parent.parent.selected ? Theme.text : (secMouse.containsMouse ? Theme.text : Theme.textSub)
                                        font.family: Theme.fontSans
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                        elide: Text.ElideRight
                                        Layout.minimumWidth: 0
                                        Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                                    }

                                    Text {
                                        text: String(modelData.count)
                                        color: parent.parent.selected ? Theme.textSub : Theme.textMuted
                                        font.family: Theme.fontMono
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                    }
                                }

                                MouseArea {
                                    id: secMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.ArrowCursor
                                    onClicked: {
                                        root.shellOnly = false;
                                        root.activeSection = modelData.key;
                                    }
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    height: 32
                    width: sortRow.implicitWidth + 6
                    radius: 10
                    color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.035)
                    border.width: 1
                    border.color: Theme.borderSubtle
                    clip: true

                    Row {
                        id: sortRow
                        anchors.centerIn: parent
                        spacing: 2

                        Repeater {
                            model: [
                                { key: "cpu", label: "CPU" },
                                { key: "ram", label: "RAM" }
                            ]

                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool selected: root.sortBy === modelData.key

                                width: 40
                                height: 26
                                radius: 7
                                clip: true
                                color: selected
                                    ? Theme.surfaceRaised
                                    : (sortMouse.containsMouse ? Theme.cardBg : "transparent")
                                scale: sortMouse.pressed ? Theme.pressScaleBtn : 1.0

                                Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                                Behavior on scale { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.hoverMs; easing.type: Theme.motionEasing; easing.overshoot: Theme.springOvershoot } }

                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.label
                                    color: parent.selected ? Theme.text : (sortMouse.containsMouse ? Theme.text : Theme.textMuted)
                                    font.family: Theme.fontSans
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                    Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                                }

                                MouseArea {
                                    id: sortMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.ArrowCursor
                                    onClicked: root.sortBy = modelData.key
                                }
                            }
                        }
                    }
                }
            }

            // Row 2: Full-width Search Input
            UI.InputField {
                id: procInput
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                fieldHeight: 34
                radius: 10
                surface: "pill"
                iconName: "search"
                placeholder: root.activeSection === "apps"
                    ? "Filter applications..."
                    : (root.shellOnly ? "Filter shell processes..." : "Filter processes...")
                onLiveTextChanged: root.procFilter = liveText
                onEscapePressed: {
                    if (composedText.length > 0) {
                        clear();
                    } else {
                        inputItem.focus = false;
                    }
                }
                onCleared: root.procFilter = ""
            }

            // Row 3: Tall Flat Hairline-Separated List
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 14
                color: Theme.cardBg
                border.width: 1
                border.color: Theme.borderSubtle
                clip: true

                readonly property var activeModel: root.activeSection === "apps" ? root.filteredApps : root.filteredProcs

                Item {
                    id: listContainer
                    anchors.fill: parent
                    y: 0

                    Text {
                        anchors.centerIn: parent
                        visible: parent.parent.activeModel.length === 0
                        text: root.activeSection === "apps" ? "No matching applications" : "No matching processes"
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: 12
                    }

                    ListView {
                        id: procListView
                        anchors.fill: parent
                        visible: parent.parent.activeModel.length > 0
                        clip: true
                        reuseItems: true
                        spacing: 0
                        boundsBehavior: Flickable.StopAtBounds
                        model: parent.parent.activeModel

                        delegate: Item {
                            id: procWrap
                            required property var modelData
                            required property int index
                            property bool removing: false
                            property string pendingAction: ""
                            property string _pendingPruneAddress: ""
                            property int _pendingPrunePid: 0
                            property bool _pendingPruneKillTree: false

                            function flushPendingPrune() {
                                if (killDelay.running && _pendingPrunePid > 0) {
                                    killDelay.stop();
                                    const addr = _pendingPruneAddress;
                                    const pid = _pendingPrunePid;
                                    const tree = _pendingPruneKillTree;
                                    _pendingPruneAddress = "";
                                    _pendingPrunePid = 0;
                                    _pendingPruneKillTree = false;
                                    removing = false;
                                    pendingAction = "";
                                    TelemetryService.pruneItem(addr, pid, tree);
                                }
                            }

                            function resetDelegateState() {
                                flushPendingPrune();
                                removing = false;
                                pendingAction = "";
                            }

                            Component.onDestruction: flushPendingPrune()
                            onModelDataChanged: resetDelegateState()
                            ListView.onPooled: resetDelegateState()
                            ListView.onReused: resetDelegateState()

                            width: procListView.width
                            height: removing ? 0 : 46
                            opacity: removing ? 0.0 : 1.0
                            clip: true

                            Behavior on height { enabled: !Theme.reduceMotion; NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                            Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

                            Timer {
                                id: killDelay
                                interval: Theme.reduceMotion ? 10 : 220
                                repeat: false
                                onTriggered: {
                                    const addr = procWrap._pendingPruneAddress;
                                    const pid = procWrap._pendingPrunePid;
                                    const tree = procWrap._pendingPruneKillTree;
                                    procWrap._pendingPruneAddress = "";
                                    procWrap._pendingPrunePid = 0;
                                    procWrap._pendingPruneKillTree = false;
                                    if (pid > 0) TelemetryService.pruneItem(addr, pid, tree);
                                }
                            }

                            Rectangle {
                                width: parent.width
                                height: 46
                                x: procWrap.removing ? 18 : 0
                                color: pMouse.containsMouse ? Theme.cardHover : "transparent"
                                scale: (root.activeSection === "apps" && pMouse.pressed) ? 0.99 : 1.0

                                Behavior on x { enabled: !Theme.reduceMotion; NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                                Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                                Behavior on scale { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.hoverMs; easing.type: Theme.motionEasing; easing.overshoot: Theme.springOvershoot } }

                                Rectangle {
                                    anchors.top: parent.top
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    height: 1
                                    color: Theme.borderSubtle
                                    visible: procWrap.index > 0
                                }

                                MouseArea {
                                    id: pMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.ArrowCursor
                                    onClicked: {
                                        if (root.activeSection === "apps") {
                                            TelemetryService.focusApp(procWrap.modelData.address, procWrap.modelData.trayItem);
                                        }
                                    }
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 8
                                    spacing: 6

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        spacing: 1

                                        Text {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            text: procWrap.modelData.name
                                            color: Theme.text
                                            font.family: Theme.fontSans
                                            font.pixelSize: 13
                                            font.weight: Font.Medium
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            visible: root.activeSection === "apps" && (procWrap.modelData.title || "") !== ""
                                            text: procWrap.modelData.title || ""
                                            color: Theme.textMuted
                                            font.family: Theme.fontSans
                                            font.pixelSize: 10
                                            elide: Text.ElideRight
                                        }
                                    }

                                    Text {
                                        text: procWrap.modelData.cpu + "% • " + procWrap.modelData.memText
                                        color: Theme.textSub
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                        Layout.alignment: Qt.AlignVCenter
                                    }

                                    UI.Button {
                                        visible: root.activeSection === "apps"
                                        text: "Close"
                                        variant: "subtle"
                                        textColorOverride: Theme.textSub
                                        fontSize: 11
                                        horizontalPadding: 7
                                        verticalPadding: 4
                                        fixedHeight: 26
                                        radius: 7
                                        Layout.alignment: Qt.AlignVCenter
                                        onClicked: {
                                            if (!procWrap.removing && procWrap.modelData) {
                                                procWrap.pendingAction = "close";
                                                procWrap._pendingPruneAddress = procWrap.modelData.address || "";
                                                procWrap._pendingPrunePid = procWrap.modelData.pid || 0;
                                                procWrap._pendingPruneKillTree = true;
                                                procWrap.removing = true;
                                                TelemetryService.closeApp(procWrap.modelData.address, procWrap.modelData.pid, true);
                                                killDelay.restart();
                                            }
                                        }
                                    }

                                    // Quiet Kill button: monochrome at rest, danger tint only on hover
                                    Rectangle {
                                        id: killBtn
                                        width: killText.implicitWidth + 14
                                        height: 26
                                        radius: 7
                                        clip: true
                                        color: killMouse.containsMouse
                                            ? Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.16)
                                            : "transparent"
                                        border.width: killMouse.containsMouse ? 1 : 0
                                        border.color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.35)
                                        scale: killMouse.pressed ? Theme.pressScaleBtn : 1.0
                                        Layout.alignment: Qt.AlignVCenter

                                        Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                                        Behavior on scale { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.hoverMs; easing.type: Theme.motionEasing; easing.overshoot: Theme.springOvershoot } }

                                        Text {
                                            id: killText
                                            anchors.centerIn: parent
                                            text: "Kill"
                                            color: killMouse.containsMouse ? Theme.dangerText : Theme.textMuted
                                            font.family: Theme.fontSans
                                            font.pixelSize: 11
                                            font.weight: Font.DemiBold
                                            Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                                        }

                                        MouseArea {
                                            id: killMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.ArrowCursor
                                            onClicked: {
                                                if (!procWrap.removing && procWrap.modelData && procWrap.modelData.pid > 0) {
                                                    root.pendingKillTarget = {
                                                        pid: procWrap.modelData.pid,
                                                        name: procWrap.modelData.name || "Process",
                                                        killTree: root.activeSection === "apps",
                                                        address: procWrap.modelData.address || ""
                                                    };
                                                    killConfirmModal.open = true;
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    UI.Modal {
        id: killConfirmModal
        z: 200
        cardWidth: 380
        title: root.pendingKillTarget
            ? ("Kill " + root.pendingKillTarget.name + "?")
            : "Kill process?"
        subtitle: root.pendingKillTarget && root.pendingKillTarget.killTree
            ? "Force-terminates this app and its child processes. Unsaved work may be lost."
            : "Force-terminates this process immediately. Unsaved work may be lost."
        cancelText: "Cancel"
        confirmText: "Kill"
        confirmDanger: true
        onClosed: {
            killConfirmModal.open = false;
            root.pendingKillTarget = null;
        }
        onConfirmed: {
            const t = root.pendingKillTarget;
            killConfirmModal.open = false;
            root.pendingKillTarget = null;
            if (t && t.pid > 0) {
                TelemetryService.killProcess(t.pid, t.killTree, false);
            }
        }

        Text {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            visible: Boolean(root.pendingKillTarget)
            text: root.pendingKillTarget ? ("PID " + root.pendingKillTarget.pid) : ""
            color: Theme.textMuted
            font.family: Theme.fontMono
            font.pixelSize: 11
            elide: Text.ElideRight
        }
    }
}
