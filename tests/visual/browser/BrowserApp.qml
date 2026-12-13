import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../../../shell"
import "../../../shell/components"
import "../../../shell/components/common"
import "../../../shell/components/ui" as UI
import "../scenes/Catalog.js" as Catalog

FloatingWindow {
    id: root

    title: "Paithosh Visual Test Browser"
    implicitWidth: 926
    implicitHeight: 536
    minimumSize: Qt.size(440, 500)
    color: Theme.surfaceBg
    onVisibleChanged: if (!visible) Qt.quit()

    // Global Quick Matrix State
    property bool sidebarVisible: true
    property string barPosition: "top"
    property string activePreset: "OLED Pure"
    property bool reduceMotion: false
    property bool gooeyEnabled: true
    property bool soundEnabled: false
    property bool recording: false
    property string captureBanner: ""

    // Browser Navigation & Filtering State
    property string searchQuery: ""
    property string selectedSceneId: Quickshell.env("PVT_INITIAL_SCENE") || ""
    property var expandedSuites: ({})
    property var inlineToggleState: ({})
    property var inlineSliderValues: ({})
    property bool showAllPlatformSuites: false
    readonly property string compositorLabel: runner.compositor === "labwc" ? "Labwc" : (runner.compositor === "mangowm" ? "MangoWM" : "Hyprland")

    // Live QML Log Drawer State
    property bool logDrawerOpen: false
    property bool logErrorsOnly: false
    property int logErrorCount: 0
    ListModel { id: logModel }

    readonly property var activeScene: {
        if (selectedSceneId !== "") {
            const found = Catalog.findScene(selectedSceneId);
            if (found) return found;
        }
        return Catalog.ALL_SCENES.length > 0 ? Catalog.ALL_SCENES[0] : null;
    }

    readonly property var filteredSuites: {
        const q = searchQuery.trim().toLowerCase();
        const out = [];
        for (let i = 0; i < Catalog.SUITES.length; ++i) {
            const suite = Catalog.SUITES[i];
            const matchesPlatform = Catalog.matchesCompositor(suite, runner.compositor);
            if (!root.showAllPlatformSuites && !matchesPlatform) continue;
            const matchedScenes = [];
            for (let j = 0; j < suite.scenes.length; ++j) {
                const sc = suite.scenes[j];
                if (q === "") {
                    matchedScenes.push(sc);
                    continue;
                }
                let hit = (suite.title.toLowerCase().indexOf(q) !== -1)
                       || (sc.title.toLowerCase().indexOf(q) !== -1)
                       || (sc.id.toLowerCase().indexOf(q) !== -1)
                       || ((sc.source || "").toLowerCase().indexOf(q) !== -1)
                       || ((sc.description || "").toLowerCase().indexOf(q) !== -1);
                if (!hit && sc.steps) {
                    for (let k = 0; k < sc.steps.length; ++k) {
                        if ((sc.steps[k].label || "").toLowerCase().indexOf(q) !== -1) {
                            hit = true;
                            break;
                        }
                    }
                }
                if (hit) matchedScenes.push(sc);
            }
            if (matchedScenes.length > 0) {
                let tag = "";
                if (!matchesPlatform && suite.compositors && suite.compositors.length > 0) {
                    tag = (String(suite.compositors[0]) === "hyprland") ? "Hypr" : "wlr";
                }
                out.push({ id: suite.id, title: suite.title, scenes: matchedScenes, matchesPlatform: matchesPlatform, platformTag: tag });
            }
        }
        return out;
    }

    function selectScene(sceneObj) {
        if (!sceneObj) return;
        selectedSceneId = sceneObj.id;
        inlineToggleState = ({});
        inlineSliderValues = ({});
        runner.loadScene(sceneObj);
    }

    function isSuiteExpanded(suiteId) {
        if (searchQuery.trim() !== "") return true;
        if (expandedSuites[suiteId] !== undefined) return Boolean(expandedSuites[suiteId]);
        return activeScene ? (activeScene.suiteId === suiteId) : (suiteId === "01_island_core");
    }

    function toggleSuite(suiteId) {
        const next = Object.assign({}, expandedSuites);
        next[suiteId] = !isSuiteExpanded(suiteId);
        expandedSuites = next;
    }

    function _restartLogStream() {
        logProc.running = false;
        if (runner.shellPid !== "") {
            logProc.command = ["qs", "log", "--pid", runner.shellPid, "-f", "--no-color"];
            logProc.running = true;
        }
    }

    Component.onCompleted: {
        const nextExp = {};
        if (activeScene) {
            nextExp[activeScene.suiteId] = true;
            runner.loadScene(activeScene);
        } else if (Catalog.SUITES.length > 0) {
            nextExp[Catalog.SUITES[0].id] = true;
        }
        expandedSuites = nextExp;
        _restartLogStream();
    }

    TestRunner {
        id: runner
        onShellReloaded: root._restartLogStream()
    }

    Process {
        id: logProc
        stdout: SplitParser {
            onRead: line => {
                const isErr = /TypeError|ReferenceError|SyntaxError|Cannot assign|Unable to assign|binding loop|failed to create|ERROR/i.test(line);
                if (isErr) root.logErrorCount += 1;
                logModel.append({ text: line, isError: isErr });
                if (logModel.count > 500) logModel.remove(0);
            }
        }
    }

    Timer {
        id: captureClearTimer
        interval: 3200
        repeat: false
        onTriggered: root.captureBanner = ""
    }

    Item {
        id: keyHandler
        anchors.fill: parent
        focus: true
        Keys.onPressed: (ev) => {
            if (ev.key === Qt.Key_Space && !searchInput.activeFocus) {
                runner.stepNext();
                ev.accepted = true;
            } else if (ev.key === Qt.Key_R && (ev.modifiers & Qt.ControlModifier)) {
                runner.runAll();
                ev.accepted = true;
            } else if (ev.key === Qt.Key_F && (ev.modifiers & Qt.ControlModifier)) {
                searchInput.forceActiveFocus();
                ev.accepted = true;
            } else if (ev.key === Qt.Key_Escape) {
                if (runner.runningAll) runner.stop();
                else if (searchInput.activeFocus) keyHandler.forceActiveFocus();
                ev.accepted = true;
            }
        }

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            // ==========================================================
            // TOP CONTROL TOOLBAR (osu! Transport + Rate + Quick Matrix)
            // ==========================================================
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: toolbarCol.implicitHeight + 16
                color: Theme.surfaceRaised

                ColumnLayout {
                    id: toolbarCol
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 6

                    // Row 1: Transport Controls (wraps cleanly on narrow host pane)
                    Flow {
                        Layout.fillWidth: true
                        spacing: 5

                        UI.Button {
                            text: root.sidebarVisible ? "Tree" : "Tree +"
                            iconName: "list"
                            active: root.sidebarVisible
                            subtle: !root.sidebarVisible
                            fixedHeight: 28
                            radius: 8
                            onClicked: root.sidebarVisible = !root.sidebarVisible
                        }
                        UI.Button {
                            text: runner.runningAll ? "Stop" : "Run All"
                            iconName: runner.runningAll ? "close" : "media-play"
                            active: true
                            danger: runner.runningAll
                            fixedHeight: 28
                            radius: 8
                            onClicked: runner.runningAll ? runner.stop() : runner.runAll()
                        }
                        UI.Button {
                            text: "Step"
                            iconName: "media-next"
                            subtle: true
                            fixedHeight: 28
                            radius: 8
                            onClicked: runner.stepNext()
                        }
                        UI.Button {
                            text: "Reset"
                            iconName: "refresh"
                            subtle: true
                            fixedHeight: 28
                            radius: 8
                            onClicked: runner.resetScene()
                        }
                        UI.Button {
                            text: "Loop"
                            iconName: "media-repeat"
                            active: runner.loopEnabled
                            subtle: !runner.loopEnabled
                            fixedHeight: 28
                            radius: 8
                            onClicked: runner.loopEnabled = !runner.loopEnabled
                        }
                        UI.Button {
                            text: "Reload"
                            iconName: "refresh"
                            subtle: true
                            fixedHeight: 28
                            radius: 8
                            onClicked: runner.hotReload()
                        }
                        UI.Button {
                            text: "Shot"
                            iconName: "image"
                            subtle: true
                            fixedHeight: 28
                            radius: 8
                            onClicked: {
                                runner.runCtl("screenshot", [], function(ok, out) {
                                    root.captureBanner = ok ? ("Saved " + out.trim().split("/").pop()) : "Shot failed";
                                    captureClearTimer.restart();
                                });
                            }
                        }
                        UI.Button {
                            text: root.recording ? "Stop Rec" : "Rec"
                            iconName: "video"
                            danger: root.recording
                            active: root.recording
                            subtle: !root.recording
                            fixedHeight: 28
                            radius: 8
                            onClicked: {
                                runner.runCtl("record-toggle", [], function(ok, out) {
                                    const s = (out || "").trim();
                                    root.recording = s.startsWith("recording:");
                                    root.captureBanner = s.replace(/^(recording|stopped):/, "");
                                    captureClearTimer.restart();
                                });
                            }
                        }
                        UI.Button {
                            text: root.logErrorCount > 0 ? ("Logs (" + root.logErrorCount + ")") : "Logs"
                            iconName: root.logErrorCount > 0 ? "alert-triangle" : "code"
                            danger: root.logErrorCount > 0
                            active: root.logDrawerOpen
                            subtle: !root.logDrawerOpen && root.logErrorCount === 0
                            fixedHeight: 28
                            radius: 8
                            onClicked: root.logDrawerOpen = !root.logDrawerOpen
                        }
                        UI.Button {
                            text: root.showAllPlatformSuites ? (root.compositorLabel + " · All") : root.compositorLabel
                            iconName: "layers"
                            active: root.showAllPlatformSuites
                            subtle: !root.showAllPlatformSuites
                            fixedHeight: 28
                            radius: 8
                            onClicked: root.showAllPlatformSuites = !root.showAllPlatformSuites
                        }
                    }

                    // Row 2: Rate Slider + Quick Matrix (wraps cleanly)
                    Flow {
                        Layout.fillWidth: true
                        spacing: 5

                        Row {
                            height: 26
                            spacing: 6
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Rate"
                                color: Theme.textSub
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                            }
                            Item {
                                id: rateTrackWrap
                                anchors.verticalCenter: parent.verticalCenter
                                width: 96
                                height: 22

                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width
                                    height: 6
                                    radius: 3
                                    color: Theme.cardBg
                                    Rectangle {
                                        width: Math.max(0, Math.min(parent.width, ((runner.rate - 0.1) / 1.9) * parent.width))
                                        height: parent.height
                                        radius: 3
                                        color: Theme.accent
                                    }
                                }
                                Rectangle {
                                    x: Math.max(0, Math.min(parent.width - 14, ((runner.rate - 0.1) / 1.9) * (parent.width - 14)))
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 14
                                    height: 14
                                    radius: 7
                                    color: Theme.text
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    onPressed: (m) => _setFromX(m.x)
                                    onPositionChanged: (m) => { if (pressed) _setFromX(m.x); }
                                    function _setFromX(px) {
                                        const t = Math.max(0, Math.min(1, px / width));
                                        const r = Math.round((0.1 + t * 1.9) * 20) / 20;
                                        runner.applyRate(r);
                                    }
                                }
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: Math.round(runner.rate * 100) + "%"
                                color: Theme.text
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                                width: 34
                            }
                        }

                        Repeater {
                            model: [0.1, 0.25, 0.5, 1.0, 2.0]
                            delegate: UI.Button {
                                required property real modelData
                                text: Math.round(modelData * 100) + "%"
                                active: Math.abs(runner.rate - modelData) < 0.03
                                subtle: Math.abs(runner.rate - modelData) >= 0.03
                                fixedHeight: 24
                                radius: 7
                                onClicked: runner.applyRate(modelData)
                            }
                        }

                        UI.Button {
                            text: "Bar: " + (root.barPosition === "top" ? "Top" : "Bottom")
                            iconName: "layout"
                            subtle: true
                            fixedHeight: 24
                            radius: 7
                            onClicked: {
                                root.barPosition = (root.barPosition === "top") ? "bottom" : "top";
                                runner.sendBridge("setBarPosition", [root.barPosition]);
                            }
                        }

                        Repeater {
                            model: ["OLED Pure", "Nord Frost", "Mica Monochrome"]
                            delegate: UI.Button {
                                required property string modelData
                                text: modelData.split(" ")[0]
                                active: root.activePreset === modelData
                                subtle: root.activePreset !== modelData
                                fixedHeight: 24
                                radius: 7
                                onClicked: {
                                    root.activePreset = modelData;
                                    runner.sendBridge("setPreset", [modelData]);
                                }
                            }
                        }

                        UI.Button {
                            text: "Reduce"
                            active: root.reduceMotion
                            subtle: !root.reduceMotion
                            fixedHeight: 24
                            radius: 7
                            onClicked: {
                                root.reduceMotion = !root.reduceMotion;
                                runner.sendBridge("setReduceMotion", [root.reduceMotion]);
                            }
                        }
                        UI.Button {
                            text: "Gooey"
                            active: root.gooeyEnabled
                            subtle: !root.gooeyEnabled
                            fixedHeight: 24
                            radius: 7
                            onClicked: {
                                root.gooeyEnabled = !root.gooeyEnabled;
                                runner.sendBridge("setGooey", [root.gooeyEnabled]);
                            }
                        }
                        UI.Button {
                            text: root.soundEnabled ? "Sound" : "Muted"
                            iconName: root.soundEnabled ? "media-vol-high" : "media-vol-mute"
                            active: root.soundEnabled
                            subtle: !root.soundEnabled
                            fixedHeight: 24
                            radius: 7
                            onClicked: {
                                root.soundEnabled = !root.soundEnabled;
                                runner.sendBridge("setSoundEnabled", [root.soundEnabled]);
                            }
                        }
                    }

                    // Compact Status Strip
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Text {
                            text: runner.lastStatus
                            color: Theme.textMuted
                            font.family: Theme.fontMono
                            font.pixelSize: 10
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                        }
                        Text {
                            visible: root.captureBanner !== ""
                            text: root.captureBanner
                            color: Theme.ok
                            font.family: Theme.fontMono
                            font.pixelSize: 10
                            elide: Text.ElideMiddle
                            Layout.maximumWidth: 200
                        }
                    }
                }

                Rectangle {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: 1
                    color: Theme.borderSubtle
                }
            }

            // ==========================================================
            // MAIN TWO-PANE BODY (Left Sidebar + Right Step Runner)
            // ==========================================================
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 0

                // LEFT SIDEBAR (216px collapsible, Theme.pillBg)
                Rectangle {
                    Layout.preferredWidth: root.sidebarVisible ? 216 : 0
                    Layout.fillHeight: true
                    visible: Layout.preferredWidth > 1
                    clip: true
                    color: Theme.pillBg
                    Behavior on Layout.preferredWidth { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 8

                        // Identity Header
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            Rectangle {
                                width: 32
                                height: 32
                                radius: 10
                                color: Theme.surfaceRaised
                                border.width: 1
                                border.color: Theme.borderSubtle

                                SvgIcon {
                                    anchors.centerIn: parent
                                    sourceName: "flask"
                                    iconSize: 16
                                    color: Theme.text
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                Text {
                                    text: "Visual Test Browser"
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                }
                                Text {
                                    text: Catalog.TOTAL_SCENES + " scenes • " + Catalog.TOTAL_STEPS + " steps"
                                    color: Theme.textMuted
                                    font.family: Theme.fontMono
                                    font.pixelSize: 10
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                }
                            }
                        }

                        // Search Box
                        Rectangle {
                            Layout.fillWidth: true
                            height: 34
                            radius: 9
                            color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, searchInput.activeFocus ? 0.10 : 0.06)
                            border.width: 1
                            border.color: searchInput.activeFocus ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.50) : Theme.borderSubtle
                            clip: true
                            Behavior on border.color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 8

                                SvgIcon { sourceName: "search"; iconSize: 14; color: Theme.textSub }

                                AnimatedTextInput {
                                    id: searchInput
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    Layout.minimumWidth: 0
                                    textColor: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    clip: true
                                    onTextChanged: root.searchQuery = text

                                    Text {
                                        anchors.fill: parent
                                        verticalAlignment: Text.AlignVCenter
                                        text: "Search scenes & steps..."
                                        color: Theme.textMuted
                                        font: searchInput.font
                                        visible: searchInput.text.length === 0
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                        }

                        Rectangle { Layout.fillWidth: true; height: 1; color: Theme.borderSubtle }

                        // Scrollable Suite & Scene Tree
                        Flickable {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            contentHeight: treeCol.implicitHeight
                            boundsBehavior: Flickable.StopAtBounds
                            clip: true

                            ColumnLayout {
                                id: treeCol
                                width: parent.width
                                spacing: 4

                                Repeater {
                                    model: root.filteredSuites
                                    delegate: ColumnLayout {
                                        id: suiteDelegate
                                        required property var modelData
                                        readonly property bool expanded: root.isSuiteExpanded(modelData.id)
                                        Layout.fillWidth: true
                                        spacing: 2

                                        Rectangle {
                                            Layout.fillWidth: true
                                            height: 28
                                            radius: 8
                                            color: suiteMouse.containsMouse ? Theme.cardHover : "transparent"
                                            scale: suiteMouse.pressed ? 0.98 : 1.0
                                            clip: true
                                            Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }

                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.leftMargin: 6
                                                anchors.rightMargin: 8
                                                spacing: 6

                                                SvgIcon {
                                                    sourceName: "chevron-right"
                                                    iconSize: 12
                                                    color: Theme.textSub
                                                    rotation: suiteDelegate.expanded ? 90 : 0
                                                    Behavior on rotation { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                                }
                                                Text {
                                                    text: suiteDelegate.modelData.title
                                                    color: Theme.text
                                                    opacity: suiteDelegate.modelData.matchesPlatform === false ? 0.56 : 1.0
                                                    font.family: Theme.fontSans
                                                    font.pixelSize: 12
                                                    font.weight: Font.DemiBold
                                                    Layout.fillWidth: true
                                                    Layout.minimumWidth: 0
                                                    elide: Text.ElideRight
                                                }
                                                Rectangle {
                                                    visible: (suiteDelegate.modelData.platformTag || "") !== ""
                                                    height: 16
                                                    implicitWidth: platTagTxt.implicitWidth + 8
                                                    radius: 5
                                                    color: Theme.cardBg
                                                    border.width: 1
                                                    border.color: Theme.borderSubtle
                                                    Text {
                                                        id: platTagTxt
                                                        anchors.centerIn: parent
                                                        text: suiteDelegate.modelData.platformTag || ""
                                                        color: Theme.textMuted
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: 9
                                                    }
                                                }
                                                Text {
                                                    text: String(suiteDelegate.modelData.scenes.length)
                                                    color: Theme.textMuted
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 10
                                                }
                                            }
                                            MouseArea {
                                                id: suiteMouse
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                onClicked: root.toggleSuite(suiteDelegate.modelData.id)
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            visible: suiteDelegate.expanded
                                            spacing: 2

                                            Repeater {
                                                model: suiteDelegate.modelData.scenes
                                                delegate: Rectangle {
                                                    id: sceneRow
                                                    required property var modelData
                                                    readonly property bool isSel: root.activeScene && root.activeScene.id === modelData.id
                                                    Layout.fillWidth: true
                                                    height: 28
                                                    radius: 7
                                                    color: isSel ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14) : (scMouse.containsMouse ? Theme.cardHover : "transparent")
                                                    scale: scMouse.pressed ? 0.98 : 1.0
                                                    clip: true
                                                    Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                                    Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }

                                                    // Active indicator pill
                                                    Rectangle {
                                                        visible: sceneRow.isSel
                                                        anchors { left: parent.left; leftMargin: 4; verticalCenter: parent.verticalCenter }
                                                        width: 3
                                                        height: 15
                                                        radius: 2
                                                        color: Theme.accent
                                                    }

                                                    RowLayout {
                                                        anchors.fill: parent
                                                        anchors.leftMargin: 16
                                                        anchors.rightMargin: 8
                                                        spacing: 6

                                                        Text {
                                                            text: sceneRow.modelData.title
                                                            color: sceneRow.isSel ? Theme.text : Theme.textSub
                                                            font.family: Theme.fontSans
                                                            font.pixelSize: 12
                                                            font.weight: sceneRow.isSel ? Font.DemiBold : Font.Normal
                                                            Layout.fillWidth: true
                                                            Layout.minimumWidth: 0
                                                            elide: Text.ElideRight
                                                        }
                                                        Text {
                                                            text: String(sceneRow.modelData.steps ? sceneRow.modelData.steps.length : 0)
                                                            color: Theme.textMuted
                                                            font.family: Theme.fontMono
                                                            font.pixelSize: 10
                                                        }
                                                    }

                                                    MouseArea {
                                                        id: scMouse
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        onClicked: root.selectScene(sceneRow.modelData)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Rectangle {
                        anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
                        width: 1
                        color: Theme.borderSubtle
                    }
                }

                // RIGHT WORKSPACE (osu!-style Step Runner)
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 18
                        spacing: 12

                        // Scene Header Card
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: headerCol.implicitHeight + 20
                            radius: 14
                            color: Theme.cardBg
                            border.width: 1
                            border.color: Theme.borderSubtle
                            clip: true

                            ColumnLayout {
                                id: headerCol
                                anchors.fill: parent
                                anchors.margins: 12
                                spacing: 4

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Text {
                                        text: root.activeScene ? root.activeScene.title : "No Scene Selected"
                                        color: Theme.text
                                        font.family: Theme.fontSans
                                        font.pixelSize: 17
                                        font.weight: Font.Bold
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        text: root.activeScene ? root.activeScene.id : ""
                                        color: Theme.textMuted
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                    }
                                }

                                Text {
                                    text: root.activeScene ? (root.activeScene.description || "") : ""
                                    color: Theme.textSub
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    wrapMode: Text.WordWrap
                                    Layout.fillWidth: true
                                }

                                Text {
                                    visible: root.activeScene && (root.activeScene.source || "") !== ""
                                    text: "Source: " + (root.activeScene ? root.activeScene.source : "")
                                    color: Theme.textMuted
                                    font.family: Theme.fontMono
                                    font.pixelSize: 10
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                            }
                        }

                        // Step Column (ListView)
                        ListView {
                            id: stepListView
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 6
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            model: root.activeScene ? root.activeScene.steps : []

                            delegate: Rectangle {
                                id: stepCard
                                required property int index
                                required property var modelData
                                readonly property string st: runner.stepStates[index] || "idle"
                                readonly property string msg: runner.stepMessages[index] || ""
                                readonly property bool isCur: runner.currentStepIndex === index
                                readonly property string stype: modelData.type || "action"

                                width: stepListView.width
                                height: 48
                                radius: 11
                                clip: true
                                color: isCur
                                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
                                    : (stepMouse.containsMouse ? Theme.cardHover : Theme.cardBg)
                                border.width: 1
                                border.color: st === "failed"
                                    ? Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.50)
                                    : (isCur ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45) : Theme.borderSubtle)
                                scale: stepMouse.pressed ? 0.985 : 1.0

                                Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutBack } }

                                // Left type accent bar
                                Rectangle {
                                    anchors { left: parent.left; leftMargin: 6; verticalCenter: parent.verticalCenter }
                                    width: 3
                                    height: 22
                                    radius: 2
                                    color: {
                                        if (stepCard.st === "failed") return Theme.danger;
                                        if (stepCard.st === "passed") return Theme.ok;
                                        if (stepCard.stype === "wait") return Theme.info;
                                        if (stepCard.stype === "setup" || stepCard.stype === "reset") return Theme.textMuted;
                                        return Theme.accent;
                                    }
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 16
                                    anchors.rightMargin: 12
                                    spacing: 10

                                    Text {
                                        text: (stepCard.index + 1 < 10 ? "0" : "") + (stepCard.index + 1)
                                        color: Theme.textMuted
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                        Layout.preferredWidth: 22
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        spacing: 1

                                        Text {
                                            text: stepCard.modelData.label || ""
                                            color: Theme.text
                                            font.family: Theme.fontSans
                                            font.pixelSize: 12
                                            font.weight: Font.Medium
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                        }
                                        Text {
                                            visible: stepCard.msg !== "" || stepCard.stype === "wait"
                                            text: stepCard.msg !== ""
                                                ? stepCard.msg
                                                : ("Wait " + Math.round((stepCard.modelData.ms || 420) / Math.max(0.1, runner.rate)) + " ms @ " + Math.round(runner.rate * 100) + "%")
                                            color: stepCard.st === "failed" ? Theme.dangerText : Theme.textMuted
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                        }
                                    }

                                    // Inline Toggle Switch (for type === "toggle")
                                    Rectangle {
                                        visible: stepCard.stype === "toggle"
                                        readonly property bool onVal: Boolean(root.inlineToggleState[stepCard.index])
                                        width: 38
                                        height: 22
                                        radius: 11
                                        color: onVal ? Theme.accent : Theme.surfaceRaised
                                        border.width: 1
                                        border.color: Theme.borderSubtle
                                        Behavior on color { ColorAnimation { duration: 160 } }

                                        Rectangle {
                                            x: parent.onVal ? 19 : 3
                                            y: 3
                                            width: 16
                                            height: 16
                                            radius: 8
                                            color: parent.onVal ? Theme.accentFg : Theme.text
                                            Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: 1.2 } }
                                        }
                                    }

                                    // Inline Slider (for type === "slider")
                                    RowLayout {
                                        visible: stepCard.stype === "slider"
                                        spacing: 8
                                        readonly property real minV: Number(stepCard.modelData.min !== undefined ? stepCard.modelData.min : 0)
                                        readonly property real maxV: Number(stepCard.modelData.max !== undefined ? stepCard.modelData.max : 100)
                                        readonly property real curV: root.inlineSliderValues[stepCard.index] !== undefined
                                            ? Number(root.inlineSliderValues[stepCard.index])
                                            : Number(stepCard.modelData.value !== undefined ? stepCard.modelData.value : minV)

                                        Item {
                                            id: inlineSliderTrack
                                            width: 140
                                            height: 24
                                            Rectangle {
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: parent.width; height: 6; radius: 3; color: Theme.surfaceRaised
                                                Rectangle {
                                                    readonly property real frac: (parent.parent.parent.curV - parent.parent.parent.minV) / Math.max(0.001, parent.parent.parent.maxV - parent.parent.parent.minV)
                                                    width: Math.max(0, Math.min(parent.width, frac * parent.width))
                                                    height: parent.height; radius: 3; color: Theme.accent
                                                }
                                            }
                                            Rectangle {
                                                readonly property real frac: (parent.parent.curV - parent.parent.minV) / Math.max(0.001, parent.parent.maxV - parent.parent.minV)
                                                x: Math.max(0, Math.min(parent.width - 14, frac * (parent.width - 14)))
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: 14; height: 14; radius: 7; color: Theme.text
                                            }
                                            MouseArea {
                                                anchors.fill: parent
                                                onPressed: (m) => _applySlide(m.x)
                                                onPositionChanged: (m) => { if (pressed) _applySlide(m.x); }
                                                function _applySlide(px) {
                                                    const t = Math.max(0, Math.min(1, px / width));
                                                    const stepSz = Number(stepCard.modelData.step || 1);
                                                    const raw = parent.parent.minV + t * (parent.parent.maxV - parent.parent.minV);
                                                    const snapped = Math.round(raw / stepSz) * stepSz;
                                                    const nextM = Object.assign({}, root.inlineSliderValues);
                                                    nextM[stepCard.index] = Number(snapped.toFixed(2));
                                                    root.inlineSliderValues = nextM;
                                                    runner.triggerSlider(stepCard.index, nextM[stepCard.index]);
                                                }
                                            }
                                        }
                                        Text {
                                            text: String(parent.curV)
                                            color: Theme.text
                                            font.family: Theme.fontMono
                                            font.pixelSize: 11
                                            Layout.preferredWidth: 38
                                        }
                                    }

                                    // Type pill
                                    Text {
                                        text: stepCard.stype.toUpperCase()
                                        color: Theme.textMuted
                                        font.family: Theme.fontMono
                                        font.pixelSize: 9
                                    }

                                    // Status Icon
                                    SvgIcon {
                                        visible: stepCard.st === "passed" || stepCard.st === "failed"
                                        sourceName: stepCard.st === "failed" ? "alert-triangle" : "check"
                                        iconSize: 14
                                        color: stepCard.st === "failed" ? Theme.dangerText : Theme.ok
                                    }
                                }

                                MouseArea {
                                    id: stepMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    enabled: stepCard.stype !== "slider"
                                    onClicked: {
                                        if (stepCard.stype === "toggle") {
                                            const nextT = Object.assign({}, root.inlineToggleState);
                                            nextT[stepCard.index] = !Boolean(nextT[stepCard.index]);
                                            root.inlineToggleState = nextT;
                                            runner.triggerToggle(stepCard.index, nextT[stepCard.index]);
                                        } else {
                                            runner.runSingleStep(stepCard.index);
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ==========================================================
            // COLLAPSIBLE LIVE QML LOG DRAWER
            // ==========================================================
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: root.logDrawerOpen ? 180 : 0
                visible: Layout.preferredHeight > 1
                color: Theme.pillBg
                clip: true
                Behavior on Layout.preferredHeight { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }

                Rectangle {
                    anchors { left: parent.left; right: parent.right; top: parent.top }
                    height: 1
                    color: Theme.borderSubtle
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Text {
                            text: "Nested Quickshell Live Log"
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                        }
                        Text {
                            text: logModel.count + " lines • " + root.logErrorCount + " errors"
                            color: root.logErrorCount > 0 ? Theme.dangerText : Theme.textMuted
                            font.family: Theme.fontMono
                            font.pixelSize: 10
                        }
                        Item { Layout.fillWidth: true }
                        UI.Button {
                            text: root.logErrorsOnly ? "Errors Only" : "All Logs"
                            active: root.logErrorsOnly
                            subtle: !root.logErrorsOnly
                            fixedHeight: 24
                            radius: 7
                            onClicked: root.logErrorsOnly = !root.logErrorsOnly
                        }
                        UI.Button {
                            text: "Clear"
                            subtle: true
                            fixedHeight: 24
                            radius: 7
                            onClicked: { logModel.clear(); root.logErrorCount = 0; }
                        }
                    }

                    ListView {
                        id: logView
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        model: logModel
                        onCountChanged: Qt.callLater(() => positionViewAtEnd())
                        delegate: Item {
                            id: logRow
                            required property string text
                            required property bool isError
                            visible: !root.logErrorsOnly || isError
                            width: logView.width
                            height: visible ? logText.implicitHeight + 2 : 0

                            Text {
                                id: logText
                                width: parent.width
                                text: logRow.text
                                color: logRow.isError ? Theme.dangerText : Theme.textSub
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                                wrapMode: Text.WrapAnywhere
                            }
                        }
                    }
                }
            }
        }
    }
}
