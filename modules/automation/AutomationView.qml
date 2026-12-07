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

    // "home" | "preset" | "settings"
    property string activePage: "home"
    property string selectedPresetId: ""
    property string sidebarSearch: ""
    property bool presetsGroupExpanded: true
    property bool advancedExpanded: false

    // Root-hoisted Add App Modal (z: 85)
    property bool addModalOpen: false
    property string addModalTab: "installed" // "installed" | "custom"
    property string appSearchQuery: ""
    property var desktopAppsCache: []
    property int pendingWorkspace: 1
    property string customName: ""
    property string customExec: ""
    property string customClass: ""

    readonly property var presetIcons: [
        "bolt", "code", "globe", "terminal", "music",
        "layers", "layout", "monitor", "sparkles", "grid"
    ]
    readonly property var modifierOptions: ["SUPER + ALT", "SUPER + SHIFT", "CTRL + ALT"]
    readonly property var closeKeyOptions: ["X", "0", "Backspace", "Q"]

    readonly property var presetsList: (moduleService && Array.isArray(moduleService.presets)) ? moduleService.presets : []
    readonly property var settingsObj: (moduleService && moduleService.settings) ? moduleService.settings : ({
        keybindsEnabled: true,
        modifier: "SUPER + ALT",
        closeKey: "X",
        stashWorkspace: "special:paithosh_auto_stash",
        focusFirstWorkspace: true
    })
    readonly property var activeSession: (moduleService && moduleService.session) ? moduleService.session : null

    readonly property var filteredPresets: {
        const q = sidebarSearch.trim().toLowerCase();
        if (q === "") return presetsList;
        return presetsList.filter(function(p) {
            const hay = ((p.name || "") + " slot " + (p.slot || "")).toLowerCase();
            return hay.indexOf(q) >= 0;
        });
    }

    readonly property var currentPreset: {
        void (moduleService ? moduleService.revision : 0);
        for (let i = 0; i < presetsList.length; ++i) {
            if (presetsList[i].id === selectedPresetId) return presetsList[i];
        }
        return presetsList.length > 0 ? presetsList[0] : null;
    }

    readonly property var filteredDesktopApps: {
        const q = appSearchQuery.trim().toLowerCase();
        const src = desktopAppsCache || [];
        if (q === "") return src.slice(0, 40);
        const out = [];
        for (let i = 0; i < src.length; ++i) {
            const a = src[i];
            const hay = ((a.name || "") + " " + (a.id || "") + " " + (a.genericName || "")).toLowerCase();
            if (hay.indexOf(q) >= 0) {
                out.push(a);
                if (out.length >= 40) break;
            }
        }
        return out;
    }

    // ------------------------------------------------------------------
    // Canonical Paithosh Settings Primitives (1:1 visual parity)
    // ------------------------------------------------------------------
    component SettingGroup: Rectangle {
        default property alias rows: groupCol.data
        Layout.fillWidth: true
        implicitHeight: groupCol.implicitHeight
        radius: 12
        color: Theme.cardBg
        border.width: 1
        border.color: Theme.borderSubtle
        clip: true
        Behavior on implicitHeight { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

        ColumnLayout {
            id: groupCol
            width: parent.width
            spacing: 0
        }
    }

    component SettingRow: Item {
        id: sRow
        property string iconName: ""
        property color iconColor: Theme.textSub
        property string title: ""
        property string subtitle: ""
        property bool showDivider: true
        default property alias control: ctrlSlot.data

        Layout.fillWidth: true
        implicitHeight: Math.max(54, rowLayout.implicitHeight + 20)
        clip: true

        Rectangle {
            visible: sRow.showDivider
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: 1
            color: Theme.borderSubtle
        }

        RowLayout {
            id: rowLayout
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            anchors.topMargin: 10
            anchors.bottomMargin: 10
            spacing: 12

            Rectangle {
                visible: sRow.iconName !== ""
                width: 30; height: 30; radius: 8
                color: Theme.surfaceRaised
                border.width: 1; border.color: Theme.borderSubtle
                SvgIcon {
                    anchors.centerIn: parent
                    sourceName: sRow.iconName
                    iconSize: 15
                    color: sRow.iconColor
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 2
                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: sRow.title
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: 13
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                }
                Text {
                    visible: sRow.subtitle !== ""
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: sRow.subtitle
                    color: Theme.textSub
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    elide: Text.ElideRight
                }
            }

            RowLayout {
                id: ctrlSlot
                spacing: 6
            }
        }
    }

    component CtrlSwitch: Rectangle {
        id: sw
        property bool checked: false
        signal toggled()

        width: 38
        height: 22
        radius: 11
        color: checked ? Theme.accent : Theme.surfaceRaised
        border.width: 1
        border.color: checked ? Theme.accent : Theme.borderSubtle
        scale: swMouse.pressed ? 0.94 : 1.0

        Behavior on color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
        Behavior on border.color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack; easing.overshoot: 1.2 } }

        ThemeGradientFill {
            anchors.fill: parent
            enabled: sw.checked && Theme.accentGradientEnabled
            color1: Theme.accent
            colorMid: Theme.accentMid
            color2: Theme.accent2
            cornerRadius: sw.radius
        }

        Rectangle {
            width: 16
            height: 16
            radius: 8
            y: 2
            x: sw.checked ? 19 : 3
            color: sw.checked ? Theme.accentFg : Theme.textSub
            Behavior on x { NumberAnimation { duration: 180; easing.type: Easing.OutBack; easing.overshoot: 1.1 } }
        }

        MouseArea {
            id: swMouse
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: sw.toggled()
        }
    }

    component CtrlBtn: PillButton {
        fixedHeight: 30
        radius: 8
        horizontalPadding: 12
        fontSize: 12
    }

    component QuickTile: Rectangle {
        id: qTile
        property string iconName: ""
        property string title: ""
        property string subtitle: ""
        property bool highlighted: false
        default property alias trailing: tileTrailing.data

        Layout.fillWidth: true
        implicitHeight: 66
        radius: 12
        clip: true
        color: highlighted ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.10) : Theme.cardBg
        border.width: 1
        border.color: highlighted ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45) : Theme.borderSubtle

        Behavior on color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
        Behavior on border.color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            spacing: 12

            Rectangle {
                width: 34; height: 34; radius: 9
                color: qTile.highlighted ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.18) : Theme.surfaceRaised
                border.width: 1; border.color: qTile.highlighted ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.35) : Theme.borderSubtle
                SvgIcon {
                    anchors.centerIn: parent
                    sourceName: qTile.iconName
                    iconSize: 16
                    color: qTile.highlighted ? Theme.accent : Theme.textSub
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 2
                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: qTile.title
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: qTile.subtitle
                    color: Theme.textSub
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    elide: Text.ElideRight
                }
            }

            RowLayout {
                id: tileTrailing
                spacing: 6
            }
        }
    }

    component PresetHomeCard: Rectangle {
        id: pCard
        property string title: ""
        property string subtitle: ""
        property string badge: ""
        property string iconName: "bolt"
        property bool running: false
        signal triggered()

        Layout.fillWidth: true
        implicitHeight: 78
        radius: 12
        clip: true
        color: running
            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
            : (pCardMouse.containsMouse ? Theme.cardHover : Theme.cardBg)
        border.width: running ? 1.5 : 1
        border.color: running
            ? Theme.accent
            : (pCardMouse.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45) : Theme.borderSubtle)
        scale: pCardMouse.pressed ? 0.97 : 1.0

        Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
        Behavior on border.color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack; easing.overshoot: 1.2 } }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 12
            spacing: 6

            RowLayout {
                Layout.fillWidth: true
                spacing: 7

                SvgIcon {
                    sourceName: pCard.iconName
                    iconSize: 15
                    color: pCard.running ? Theme.accent : Theme.textSub
                }

                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: pCard.title
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }

                Rectangle {
                    visible: pCard.badge !== ""
                    height: 18
                    width: badgeLbl.implicitWidth + 10
                    radius: 5
                    color: pCard.running ? Theme.accent : Theme.surfaceRaised
                    border.width: 1
                    border.color: pCard.running ? Theme.accent : Theme.borderSubtle

                    Text {
                        id: badgeLbl
                        anchors.centerIn: parent
                        text: pCard.badge
                        color: pCard.running ? Theme.accentFg : Theme.textSub
                        font.family: Theme.fontMono
                        font.pixelSize: 10
                        font.weight: Font.DemiBold
                    }
                }
            }

            Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: pCard.subtitle
                color: Theme.textSub
                font.family: Theme.fontSans
                font.pixelSize: 11
                elide: Text.ElideRight
            }
        }

        MouseArea {
            id: pCardMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: pCard.triggered()
        }
    }

    // ------------------------------------------------------------------
    // State Helpers
    // ------------------------------------------------------------------
    function _syncSelection() {
        if (presetsList.length === 0) {
            selectedPresetId = "";
            if (activePage === "preset") activePage = "home";
            return;
        }
        for (let i = 0; i < presetsList.length; ++i) {
            if (presetsList[i].id === selectedPresetId) return;
        }
        selectedPresetId = presetsList[0].id;
    }

    function _clonePresets() { return JSON.parse(JSON.stringify(presetsList)); }
    function _cloneSettings() { return JSON.parse(JSON.stringify(settingsObj)); }

    function _nextFreeSlot() {
        const used = {};
        for (let i = 0; i < presetsList.length; ++i) {
            const s = Number(presetsList[i].slot || 0);
            if (s > 0) used[s] = true;
        }
        for (let n = 1; n <= 9; ++n) {
            if (!used[n]) return n;
        }
        return 0;
    }

    function _presetSummary(p) {
        if (!p) return "";
        const apps = p.apps || [];
        const wsSet = {};
        const wsList = [];
        for (let i = 0; i < apps.length; ++i) {
            const w = Number(apps[i].workspace || 1);
            if (!wsSet[w]) { wsSet[w] = true; wsList.push(w); }
        }
        wsList.sort(function(a, b) { return a - b; });
        const appStr = apps.length === 1 ? "1 app" : (apps.length + " apps");
        return wsList.length > 0 ? (appStr + " • WS " + wsList.join(", ")) : (appStr + " • WS " + (p.focusWorkspace || 1));
    }

    function createEmptyPreset() {
        const list = _clonePresets();
        const idx = list.length + 1;
        const pid = "preset-" + Date.now();
        list.push({
            id: pid,
            name: "Preset " + idx,
            icon: "bolt",
            slot: _nextFreeSlot(),
            focusWorkspace: 1,
            apps: []
        });
        selectedPresetId = pid;
        activePage = "preset";
        moduleService.saveAll(list, settingsObj, "Preset created");
    }

    function captureCurrentPreset() {
        if (!moduleService) return;
        moduleService.captureCurrentLayout("Captured " + (presetsList.length + 1), function(ok, captured) {
            if (!ok || !captured) return;
            const list = _clonePresets();
            captured.slot = _nextFreeSlot();
            list.push(captured);
            selectedPresetId = captured.id;
            activePage = "preset";
            moduleService.saveAll(list, settingsObj, "Layout captured");
        });
    }

    function updateCurrentPreset(mutator, msg) {
        if (!currentPreset || !moduleService) return;
        nameCommitTimer.stop();
        const pendingName = (activePage === "preset" && presetNameBox) ? presetNameBox.text.trim() : "";
        const list = _clonePresets();
        for (let i = 0; i < list.length; ++i) {
            if (list[i].id === currentPreset.id) {
                if (pendingName !== "" && pendingName !== list[i].name) {
                    list[i].name = pendingName;
                }
                mutator(list[i], list);
                break;
            }
        }
        moduleService.saveAll(list, settingsObj, msg || "Saved");
    }

    function _syncNameInput() {
        if (!presetNameBox || presetNameBox.activeFocus) return;
        const target = currentPreset ? String(currentPreset.name || "") : "";
        if (presetNameBox.text !== target) presetNameBox.text = target;
    }

    Timer {
        id: nameCommitTimer
        interval: 350
        repeat: false
        onTriggered: {
            if (!root.currentPreset || !presetNameBox) return;
            const val = presetNameBox.text.trim();
            if (val !== "" && val !== root.currentPreset.name) {
                root.updateCurrentPreset(function(p) { p.name = val; }, "Renamed");
            }
        }
    }

    function deleteCurrentPreset() {
        if (!currentPreset || !moduleService) return;
        const targetId = currentPreset.id;
        const list = _clonePresets().filter(function(p) { return p.id !== targetId; });
        selectedPresetId = list.length > 0 ? list[0].id : "";
        if (list.length === 0) activePage = "home";
        moduleService.saveAll(list, settingsObj, "Preset deleted");
    }

    function updateSettings(mutator, msg) {
        if (!moduleService) return;
        const s = _cloneSettings();
        mutator(s);
        moduleService.saveAll(presetsList, s, msg || "Settings saved");
    }

    function openAddAppModal() {
        if (api && api.listDesktopApps) {
            desktopAppsCache = api.listDesktopApps() || [];
        }
        appSearchQuery = "";
        customName = "";
        customExec = "";
        customClass = "";
        pendingWorkspace = currentPreset ? Number(currentPreset.focusWorkspace || 1) : 1;
        addModalTab = "installed";
        addModalOpen = true;
    }

    function addDesktopApp(appItem) {
        if (!appItem) return;
        const e = appItem.entry;
        let execCmd = "";
        let wmClass = "";
        if (e) {
            if (e.execString) {
                execCmd = String(e.execString).replace(/\s+%[fFuUdDnNickvm]/g, "").trim();
            } else if (e.command && e.command.length > 0) {
                execCmd = e.command.join(" ");
            }
            wmClass = String(e.startupClass || e.id || appItem.name || "").replace(/\.desktop$/i, "").trim();
        }
        if (execCmd === "") execCmd = String(appItem.name || "").toLowerCase();
        if (wmClass === "") wmClass = execCmd.split(/\s+/)[0];

        updateCurrentPreset(function(p) {
            p.apps.push({
                name: String(appItem.name || wmClass),
                exec: execCmd,
                wmClass: wmClass,
                workspace: pendingWorkspace,
                icon: String(appItem.fallbackSvg || "bolt")
            });
        }, "App added");
        addModalOpen = false;
    }

    function addCustomApp() {
        const execVal = customExec.trim();
        const clsVal = customClass.trim();
        if (execVal === "" && clsVal === "") return;
        const nameVal = customName.trim() || clsVal || execVal.split(/\s+/)[0];
        updateCurrentPreset(function(p) {
            p.apps.push({
                name: nameVal,
                exec: execVal || clsVal,
                wmClass: clsVal || execVal.split(/\s+/)[0],
                workspace: pendingWorkspace,
                icon: "terminal"
            });
        }, "App added");
        addModalOpen = false;
    }

    Component.onCompleted: {
        _syncSelection();
        _syncNameInput();
    }

    onSelectedPresetIdChanged: {
        nameCommitTimer.stop();
        if (presetNameBox) {
            const target = currentPreset ? String(currentPreset.name || "") : "";
            presetNameBox.text = target;
        }
    }

    onActivePageChanged: _syncNameInput()

    Connections {
        target: moduleService
        function onRevisionChanged() {
            root._syncSelection();
            root._syncNameInput();
        }
    }

    Keys.onEscapePressed: function(event) {
        if (root.addModalOpen) {
            root.addModalOpen = false;
            event.accepted = true;
        }
    }

    // ------------------------------------------------------------------
    // Two-Pane Layout (248px Settings-parity Sidebar + Theme.surfaceBg)
    // ------------------------------------------------------------------
    RowLayout {
        anchors.fill: parent
        spacing: 0

        // LEFT SIDEBAR (248px, Theme.pillBg)
        Rectangle {
            Layout.fillHeight: true
            Layout.preferredWidth: 248
            Layout.minimumWidth: 248
            color: Theme.pillBg
            clip: true

            ThemeGradientFill {
                anchors.fill: parent
                enabled: Theme.effectiveShellGradient
                color1: Theme.pillBg
                colorMid: Theme.pillBgMid
                color2: Theme.pillBg2
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 12

                // Identity Header (matches Settings avatar/user header)
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Rectangle {
                        width: 34; height: 34; radius: 17
                        color: Theme.accent
                        ThemeGradientFill {
                            anchors.fill: parent
                            enabled: Theme.accentGradientEnabled
                            color1: Theme.accent
                            colorMid: Theme.accentMid
                            color2: Theme.accent2
                            cornerRadius: 17
                        }
                        SvgIcon {
                            anchors.centerIn: parent
                            sourceName: "bolt"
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
                            text: "Automation"
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 14
                            font.weight: Font.Bold
                            elide: Text.ElideRight
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: root.presetsList.length + (root.presetsList.length === 1 ? " preset" : " presets") + (root.activeSession ? " • Active" : "")
                            color: Theme.textMuted
                            font.family: Theme.fontMono
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                    }
                }

                // Sidebar Search Box (matches Settings "Find a setting")
                Rectangle {
                    Layout.fillWidth: true
                    height: 36
                    radius: 10
                    clip: true
                    color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, sideSearchInput.activeFocus ? 0.11 : 0.06)
                    border.width: 1
                    border.color: sideSearchInput.activeFocus ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.55) : Theme.borderSubtle
                    Behavior on border.color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }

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
                            id: sideSearchInput
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            textColor: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            text: root.sidebarSearch
                            onTextChanged: root.sidebarSearch = text

                            Text {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                text: "Find a preset"
                                color: Theme.textMuted
                                font: sideSearchInput.font
                                visible: sideSearchInput.text.length === 0
                                elide: Text.ElideRight
                            }
                        }
                    }
                }

                // Navigation List
                Flickable {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    contentHeight: navCol.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds

                    ColumnLayout {
                        id: navCol
                        width: parent.width
                        spacing: 4

                        // Home Nav Row
                        Rectangle {
                            id: homeNav
                            readonly property bool active: root.activePage === "home"
                            Layout.fillWidth: true
                            height: 38
                            radius: 10
                            clip: true
                            color: active ? Theme.cardHover : (homeNavMouse.containsMouse ? Theme.cardBg : "transparent")
                            scale: homeNavMouse.pressed ? 0.97 : 1.0
                            Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack; easing.overshoot: 1.2 } }

                            Rectangle {
                                x: 6
                                anchors.verticalCenter: parent.verticalCenter
                                width: 3
                                height: homeNav.active ? 16 : 0
                                radius: 2
                                color: Theme.accent
                                Behavior on height { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                ThemeGradientFill {
                                    anchors.fill: parent
                                    enabled: homeNav.active && Theme.accentGradientEnabled
                                    color1: Theme.accent
                                    colorMid: Theme.accentMid
                                    color2: Theme.accent2
                                    cornerRadius: 2
                                }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 18
                                anchors.rightMargin: 10
                                spacing: 8

                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: "Home"
                                    color: homeNav.active ? Theme.text : Theme.textSub
                                    font.family: Theme.fontSans
                                    font.pixelSize: 13
                                    font.weight: homeNav.active ? Font.DemiBold : Font.Medium
                                    elide: Text.ElideRight
                                }
                            }

                            MouseArea {
                                id: homeNavMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.activePage = "home"
                            }
                        }

                        // Presets Collapsible Group Header (aligned 1:1 with Home & Shortcuts)
                        Rectangle {
                            id: presetsGrpHeader
                            Layout.fillWidth: true
                            height: 38
                            radius: 10
                            clip: true
                            color: grpHeaderMouse.containsMouse ? Theme.cardBg : "transparent"
                            Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 18
                                anchors.rightMargin: 10
                                spacing: 8

                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: "Presets"
                                    color: Theme.textSub
                                    font.family: Theme.fontSans
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                    elide: Text.ElideRight
                                }

                                SvgIcon {
                                    sourceName: "chevron-right"
                                    iconSize: 13
                                    color: Theme.textMuted
                                    rotation: root.presetsGroupExpanded ? 90 : 0
                                    Behavior on rotation { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                }
                            }

                            MouseArea {
                                id: grpHeaderMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.presetsGroupExpanded = !root.presetsGroupExpanded
                            }
                        }

                        // Indented Preset Sub-items with vertical guide rail
                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: root.presetsGroupExpanded ? subNavCol.implicitHeight : 0
                            visible: Layout.preferredHeight > 0.5
                            opacity: root.presetsGroupExpanded ? 1.0 : 0.0
                            clip: true
                            Behavior on Layout.preferredHeight { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                            Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                            Rectangle {
                                x: 20
                                y: 4
                                width: 1
                                height: Math.max(0, subNavCol.implicitHeight - 8)
                                color: Theme.borderSubtle
                            }

                            ColumnLayout {
                                id: subNavCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.leftMargin: 28
                                spacing: 2

                                Repeater {
                                    model: root.filteredPresets
                                    delegate: Rectangle {
                                        id: pNav
                                        required property var modelData
                                        readonly property bool active: root.activePage === "preset" && root.selectedPresetId === modelData.id
                                        readonly property bool running: root.activeSession !== null && root.activeSession.activePresetId === modelData.id

                                        Layout.fillWidth: true
                                        height: 34
                                        radius: 9
                                        clip: true
                                        color: active ? Theme.cardHover : (pNavMouse.containsMouse ? Theme.cardBg : "transparent")
                                        scale: pNavMouse.pressed ? 0.97 : 1.0
                                        Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack; easing.overshoot: 1.2 } }

                                        Rectangle {
                                            x: 4
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: 3
                                            height: pNav.active ? 14 : 0
                                            radius: 2
                                            color: Theme.accent
                                            Behavior on height { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                        }

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 12
                                            anchors.rightMargin: 8
                                            spacing: 8

                                            Text {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                text: String(pNav.modelData.name || "Preset")
                                                color: pNav.active ? Theme.text : (pNav.running ? Theme.accent : Theme.textSub)
                                                font.family: Theme.fontSans
                                                font.pixelSize: 12
                                                font.weight: (pNav.active || pNav.running) ? Font.DemiBold : Font.Normal
                                                elide: Text.ElideRight
                                            }

                                            Rectangle {
                                                visible: Number(pNav.modelData.slot || 0) > 0
                                                width: 19; height: 17; radius: 5
                                                color: pNav.running ? Theme.accent : Theme.surfaceRaised
                                                border.width: 1
                                                border.color: pNav.running ? Theme.accent : Theme.borderSubtle
                                                Text {
                                                    anchors.centerIn: parent
                                                    text: String(pNav.modelData.slot || "")
                                                    color: pNav.running ? Theme.accentFg : Theme.textMuted
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 10
                                                    font.weight: Font.DemiBold
                                                }
                                            }
                                        }

                                        MouseArea {
                                            id: pNavMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                root.selectedPresetId = pNav.modelData.id;
                                                root.activePage = "preset";
                                            }
                                        }
                                    }
                                }

                                // Subtle "+ New Preset" row aligned cleanly with preset labels
                                Rectangle {
                                    Layout.fillWidth: true
                                    height: 32
                                    radius: 9
                                    clip: true
                                    color: newNavMouse.containsMouse ? Theme.cardBg : "transparent"
                                    scale: newNavMouse.pressed ? 0.97 : 1.0
                                    Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                    Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack; easing.overshoot: 1.2 } }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 12
                                        anchors.rightMargin: 8
                                        spacing: 6

                                        SvgIcon {
                                            sourceName: "plus"
                                            iconSize: 12
                                            color: Theme.textMuted
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            text: "New Preset"
                                            color: Theme.textMuted
                                            font.family: Theme.fontSans
                                            font.pixelSize: 12
                                            elide: Text.ElideRight
                                        }
                                    }

                                    MouseArea {
                                        id: newNavMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.createEmptyPreset()
                                    }
                                }
                            }
                        }

                        // Settings Nav Row (aligned 1:1 with Home & Presets)
                        Rectangle {
                            id: settingsNav
                            readonly property bool active: root.activePage === "settings"
                            Layout.fillWidth: true
                            height: 38
                            radius: 10
                            clip: true
                            color: active ? Theme.cardHover : (settingsNavMouse.containsMouse ? Theme.cardBg : "transparent")
                            scale: settingsNavMouse.pressed ? 0.97 : 1.0
                            Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack; easing.overshoot: 1.2 } }

                            Rectangle {
                                x: 6
                                anchors.verticalCenter: parent.verticalCenter
                                width: 3
                                height: settingsNav.active ? 16 : 0
                                radius: 2
                                color: Theme.accent
                                Behavior on height { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                ThemeGradientFill {
                                    anchors.fill: parent
                                    enabled: settingsNav.active && Theme.accentGradientEnabled
                                    color1: Theme.accent
                                    colorMid: Theme.accentMid
                                    color2: Theme.accent2
                                    cornerRadius: 2
                                }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 18
                                anchors.rightMargin: 10
                                spacing: 8

                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: "Shortcuts & Settings"
                                    color: settingsNav.active ? Theme.text : Theme.textSub
                                    font.family: Theme.fontSans
                                    font.pixelSize: 13
                                    font.weight: settingsNav.active ? Font.DemiBold : Font.Medium
                                    elide: Text.ElideRight
                                }
                            }

                            MouseArea {
                                id: settingsNavMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.activePage = "settings"
                            }
                        }
                    }
                }
            }
        }

        // Vertical Divider
        Rectangle {
            Layout.fillHeight: true
            Layout.preferredWidth: 1
            color: Theme.borderSubtle
        }

        // ============================================================
        // RIGHT WORKSPACE (Theme.surfaceBg)
        // ============================================================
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
            }

            // ---------------- PAGE 1: HOME (Settings Home 1:1 layout) ----------------
            Flickable {
                anchors.fill: parent
                anchors.leftMargin: 24
                anchors.rightMargin: 24
                anchors.topMargin: 20
                anchors.bottomMargin: 16
                visible: root.activePage === "home"
                contentHeight: homeCol.implicitHeight + 12
                boundsBehavior: Flickable.StopAtBounds
                clip: true

                ColumnLayout {
                    id: homeCol
                    width: parent.width
                    spacing: 14

                    // Page Title
                    Text {
                        text: "Home"
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: 20
                        font.weight: Font.Bold
                    }

                    // Active Session Banner (when running, smooth reveal)
                    QuickTile {
                        visible: root.activeSession !== null
                        highlighted: true
                        iconName: root.activeSession ? String(root.activeSession.activePresetIcon || "bolt") : "bolt"
                        title: root.activeSession ? ("Active: " + String(root.activeSession.activePresetName || "Preset")) : ""
                        subtitle: {
                            if (!root.activeSession) return "";
                            const r = (root.activeSession.reusedAddresses || []).length;
                            const l = (root.activeSession.launchedAddresses || []).length;
                            const s = (root.activeSession.stashedAddresses || []).length;
                            return r + " reused • " + l + " launched • " + s + " stashed";
                        }

                        CtrlBtn {
                            text: "Close & Restore"
                            iconName: "close"
                            danger: true
                            onClicked: if (root.moduleService) root.moduleService.closeActivePreset()
                        }
                    }

                    // Section Subtitle: Presets Grid
                    Text {
                        text: "Workspace presets"
                        color: Theme.textSub
                        font.family: Theme.fontSans
                        font.pixelSize: 12
                        font.weight: Font.Medium
                    }

                    // 3-Column Presets Grid (matches Settings Home 3-col cards)
                    GridLayout {
                        Layout.fillWidth: true
                        columns: 3
                        columnSpacing: 10
                        rowSpacing: 10

                        Repeater {
                            model: root.presetsList
                            delegate: PresetHomeCard {
                                required property var modelData
                                title: String(modelData.name || "Preset")
                                subtitle: root._presetSummary(modelData)
                                badge: Number(modelData.slot || 0) > 0 ? String(modelData.slot) : ""
                                iconName: String(modelData.icon || "bolt")
                                running: root.activeSession !== null && root.activeSession.activePresetId === modelData.id
                                onTriggered: {
                                    root.selectedPresetId = modelData.id;
                                    root.activePage = "preset";
                                }
                            }
                        }

                        PresetHomeCard {
                            title: "New Preset"
                            subtitle: "Create empty workspace preset"
                            iconName: "plus"
                            onTriggered: root.createEmptyPreset()
                        }

                        PresetHomeCard {
                            title: "Capture Layout"
                            subtitle: "Save currently open windows"
                            iconName: "layout"
                            onTriggered: root.captureCurrentPreset()
                        }
                    }

                    // Grouped Action Rows (matches Settings Home central SettingGroup)
                    SettingGroup {
                        SettingRow {
                            showDivider: false
                            iconName: "keyboard"
                            title: "Shortcut Trigger"
                            subtitle: root.settingsObj.modifier + " + 1..9  •  Close: " + root.settingsObj.modifier + " + " + root.settingsObj.closeKey

                            CtrlBtn {
                                text: "Configure"
                                onClicked: root.activePage = "settings"
                            }
                        }

                        SettingRow {
                            iconName: "layers"
                            title: "Window Isolation"
                            subtitle: "Stashes non-preset windows into " + String(root.settingsObj.stashWorkspace || "special:paithosh_auto_stash")

                            CtrlBtn {
                                text: "Sync Binds"
                                onClicked: if (root.moduleService) root.moduleService.syncBinds(false)
                            }
                        }
                    }

                    // 2-Column Quick Toggle Tiles (matches Settings Home Wi-Fi / DND / Power tiles)
                    GridLayout {
                        Layout.fillWidth: true
                        columns: 2
                        columnSpacing: 10
                        rowSpacing: 10

                        QuickTile {
                            highlighted: Boolean(root.settingsObj.keybindsEnabled)
                            iconName: "bolt"
                            title: "Global Shortcuts"
                            subtitle: Boolean(root.settingsObj.keybindsEnabled) ? (root.settingsObj.modifier + " active") : "Shortcuts paused"

                            CtrlSwitch {
                                checked: Boolean(root.settingsObj.keybindsEnabled)
                                onToggled: root.updateSettings(function(s) { s.keybindsEnabled = !s.keybindsEnabled; }, "Shortcuts updated")
                            }
                        }

                        QuickTile {
                            highlighted: Boolean(root.settingsObj.focusFirstWorkspace)
                            iconName: "monitor"
                            title: "Focus Workspace"
                            subtitle: Boolean(root.settingsObj.focusFirstWorkspace) ? "Jump to preset workspace" : "Stay on current workspace"

                            CtrlSwitch {
                                checked: Boolean(root.settingsObj.focusFirstWorkspace)
                                onToggled: root.updateSettings(function(s) { s.focusFirstWorkspace = !s.focusFirstWorkspace; }, "Focus updated")
                            }
                        }
                    }
                }
            }

            // ---------------- PAGE 2: PRESET DETAIL EDITOR ----------------
            Flickable {
                anchors.fill: parent
                anchors.leftMargin: 24
                anchors.rightMargin: 24
                anchors.topMargin: 20
                anchors.bottomMargin: 16
                visible: root.activePage === "preset" && root.currentPreset !== null
                contentHeight: presetCol.implicitHeight + 12
                boundsBehavior: Flickable.StopAtBounds
                clip: true

                ColumnLayout {
                    id: presetCol
                    width: parent.width
                    spacing: 14

                    // Page Header Row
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
                                text: root.currentPreset ? String(root.currentPreset.name || "Preset") : ""
                                color: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: 20
                                font.weight: Font.Bold
                                elide: Text.ElideRight
                            }

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: {
                                    if (!root.currentPreset) return "";
                                    const s = Number(root.currentPreset.slot || 0);
                                    const slotTxt = s > 0 ? (root.settingsObj.modifier + " + " + s) : "No shortcut assigned";
                                    return slotTxt + " • " + root._presetSummary(root.currentPreset);
                                }
                                color: Theme.textSub
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                                elide: Text.ElideRight
                            }
                        }

                        CtrlBtn {
                            readonly property bool isThisRunning: root.activeSession !== null && root.currentPreset !== null && root.activeSession.activePresetId === root.currentPreset.id
                            text: isThisRunning ? "Close" : "Run"
                            iconName: isThisRunning ? "close" : "play"
                            active: !isThisRunning
                            danger: isThisRunning
                            onClicked: {
                                if (!root.moduleService || !root.currentPreset) return;
                                if (isThisRunning) root.moduleService.closeActivePreset();
                                else root.moduleService.activatePreset(root.currentPreset.id);
                            }
                        }

                        CtrlBtn {
                            text: "Delete"
                            iconName: "trash"
                            danger: true
                            onClicked: root.deleteCurrentPreset()
                        }
                    }

                    // Preset General Settings Group
                    SettingGroup {
                        SettingRow {
                            showDivider: false
                            iconName: "edit"
                            title: "Preset Name"
                            subtitle: "Shown in sidebar and Dynamic Island split pill"

                            Rectangle {
                                width: 200; height: 32; radius: 8; clip: true
                                color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, presetNameBox.activeFocus ? 0.11 : 0.06)
                                border.width: 1
                                border.color: presetNameBox.activeFocus ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.55) : Theme.borderSubtle

                                AnimatedTextInput {
                                    id: presetNameBox
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    textColor: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    onTextEdited: nameCommitTimer.restart()
                                    onEditingFinished: {
                                        nameCommitTimer.stop();
                                        const val = text.trim();
                                        if (root.currentPreset && val !== "" && val !== root.currentPreset.name) {
                                            root.updateCurrentPreset(function(p) { p.name = val; }, "Renamed");
                                        }
                                    }
                                }
                            }
                        }

                        SettingRow {
                            iconName: root.currentPreset ? String(root.currentPreset.icon || "bolt") : "bolt"
                            title: "Icon"
                            subtitle: "Monochrome emblem for this preset"

                            Row {
                                spacing: 4
                                Repeater {
                                    model: root.presetIcons
                                    delegate: Rectangle {
                                        id: icBtn
                                        required property string modelData
                                        readonly property bool on: root.currentPreset && root.currentPreset.icon === modelData
                                        width: 26; height: 26; radius: 7
                                        color: on ? Theme.accent : (icMouse.containsMouse ? Theme.cardHover : Theme.surfaceRaised)
                                        border.width: 1
                                        border.color: on ? Theme.accent : Theme.borderSubtle
                                        scale: icMouse.pressed ? 0.90 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack; easing.overshoot: 1.2 } }

                                        SvgIcon {
                                            anchors.centerIn: parent
                                            sourceName: icBtn.modelData
                                            iconSize: 13
                                            color: icBtn.on ? Theme.accentFg : Theme.textSub
                                        }
                                        MouseArea {
                                            id: icMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.updateCurrentPreset(function(p) { p.icon = icBtn.modelData; }, "Icon updated")
                                        }
                                    }
                                }
                            }
                        }

                        SettingRow {
                            iconName: "keyboard"
                            title: "Shortcut Slot"
                            subtitle: "Press " + root.settingsObj.modifier + " + slot to activate"

                            Row {
                                spacing: 4
                                Repeater {
                                    model: [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]
                                    delegate: Rectangle {
                                        id: slBtn
                                        required property int modelData
                                        readonly property bool on: root.currentPreset && Number(root.currentPreset.slot || 0) === modelData
                                        width: modelData === 0 ? 40 : 24
                                        height: 26
                                        radius: 7
                                        color: on ? Theme.accent : (slMouse.containsMouse ? Theme.cardHover : Theme.surfaceRaised)
                                        border.width: 1
                                        border.color: on ? Theme.accent : Theme.borderSubtle
                                        scale: slMouse.pressed ? 0.90 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack; easing.overshoot: 1.2 } }

                                        Text {
                                            anchors.centerIn: parent
                                            text: slBtn.modelData === 0 ? "Off" : String(slBtn.modelData)
                                            color: slBtn.on ? Theme.accentFg : Theme.textSub
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
                                            font.weight: Font.DemiBold
                                        }
                                        MouseArea {
                                            id: slMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.updateCurrentPreset(function(p, all) {
                                                if (slBtn.modelData > 0) {
                                                    for (let j = 0; j < all.length; ++j) {
                                                        if (all[j].id !== p.id && Number(all[j].slot || 0) === slBtn.modelData) {
                                                            all[j].slot = 0;
                                                        }
                                                    }
                                                }
                                                p.slot = slBtn.modelData;
                                            }, "Slot updated")
                                        }
                                    }
                                }
                            }
                        }

                        SettingRow {
                            iconName: "monitor"
                            title: "Focus Workspace"
                            subtitle: "Workspace to focus after launching apps"

                            Row {
                                spacing: 4
                                Repeater {
                                    model: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]
                                    delegate: Rectangle {
                                        id: fwBtn
                                        required property int modelData
                                        readonly property bool on: root.currentPreset && Number(root.currentPreset.focusWorkspace || 1) === modelData
                                        width: 24; height: 26; radius: 7
                                        color: on ? Theme.accent : (fwMouse.containsMouse ? Theme.cardHover : Theme.surfaceRaised)
                                        border.width: 1
                                        border.color: on ? Theme.accent : Theme.borderSubtle
                                        scale: fwMouse.pressed ? 0.90 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack; easing.overshoot: 1.2 } }

                                        Text {
                                            anchors.centerIn: parent
                                            text: String(fwBtn.modelData)
                                            color: fwBtn.on ? Theme.accentFg : Theme.textSub
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
                                            font.weight: Font.DemiBold
                                        }
                                        MouseArea {
                                            id: fwMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.updateCurrentPreset(function(p) { p.focusWorkspace = fwBtn.modelData; }, "Focus workspace updated")
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Applications Section Header
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Text {
                            Layout.fillWidth: true
                            text: "Applications (" + (root.currentPreset ? (root.currentPreset.apps || []).length : 0) + ")"
                            color: Theme.textSub
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            font.weight: Font.Medium
                        }

                        CtrlBtn {
                            text: "Add App"
                            iconName: "plus"
                            active: true
                            onClicked: root.openAddAppModal()
                        }
                    }

                    // Applications SettingGroup
                    SettingGroup {
                        Item {
                            visible: !root.currentPreset || (root.currentPreset.apps || []).length === 0
                            Layout.fillWidth: true
                            implicitHeight: 64
                            Text {
                                anchors.centerIn: parent
                                text: "No applications assigned yet — click Add App to place windows on workspaces."
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                            }
                        }

                        Repeater {
                            model: root.currentPreset ? (root.currentPreset.apps || []) : []
                            delegate: SettingRow {
                                id: appSRow
                                required property var modelData
                                required property int index
                                showDivider: index > 0
                                iconName: String(modelData.icon || "bolt")
                                title: String(modelData.name || "App")
                                subtitle: String(modelData.wmClass || modelData.exec || "")

                                Row {
                                    spacing: 4
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "WS"
                                        color: Theme.textMuted
                                        font.family: Theme.fontMono
                                        font.pixelSize: 10
                                    }
                                    Repeater {
                                        model: [1, 2, 3, 4, 5, 6]
                                        delegate: Rectangle {
                                            id: wsP
                                            required property int modelData
                                            readonly property bool on: Number(appSRow.modelData.workspace || 1) === modelData
                                            width: 24; height: 26; radius: 7
                                            color: on ? Theme.accent : (wsPMouse.containsMouse ? Theme.cardHover : Theme.surfaceRaised)
                                            border.width: 1
                                            border.color: on ? Theme.accent : Theme.borderSubtle
                                            scale: wsPMouse.pressed ? 0.90 : 1.0
                                            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack; easing.overshoot: 1.2 } }

                                            Text {
                                                anchors.centerIn: parent
                                                text: String(wsP.modelData)
                                                color: wsP.on ? Theme.accentFg : Theme.textSub
                                                font.family: Theme.fontMono
                                                font.pixelSize: 10
                                                font.weight: Font.DemiBold
                                            }
                                            MouseArea {
                                                id: wsPMouse
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: root.updateCurrentPreset(function(p) {
                                                    if (p.apps[appSRow.index]) p.apps[appSRow.index].workspace = wsP.modelData;
                                                }, "Workspace updated")
                                            }
                                        }
                                    }
                                    Rectangle {
                                        readonly property int curWs: Number(appSRow.modelData.workspace || 1)
                                        readonly property bool hi: curWs > 6
                                        width: 26; height: 26; radius: 7
                                        color: hi ? Theme.accent : (hiMouse.containsMouse ? Theme.cardHover : Theme.surfaceRaised)
                                        border.width: 1
                                        border.color: hi ? Theme.accent : Theme.borderSubtle
                                        Text {
                                            anchors.centerIn: parent
                                            text: parent.hi ? String(parent.curWs) : "7+"
                                            color: parent.hi ? Theme.accentFg : Theme.textSub
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
                                            font.weight: Font.DemiBold
                                        }
                                        MouseArea {
                                            id: hiMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.updateCurrentPreset(function(p) {
                                                if (!p.apps[appSRow.index]) return;
                                                const c = Number(p.apps[appSRow.index].workspace || 1);
                                                p.apps[appSRow.index].workspace = c >= 10 ? 7 : Math.max(7, c + 1);
                                            }, "Workspace updated")
                                        }
                                    }
                                }

                                CtrlBtn {
                                    text: ""
                                    iconName: "trash"
                                    danger: true
                                    horizontalPadding: 8
                                    onClicked: root.updateCurrentPreset(function(p) {
                                        p.apps.splice(appSRow.index, 1);
                                    }, "App removed")
                                }
                            }
                        }
                    }
                }
            }

            // ---------------- PAGE 3: SHORTCUTS & SETTINGS ----------------
            Flickable {
                anchors.fill: parent
                anchors.leftMargin: 24
                anchors.rightMargin: 24
                anchors.topMargin: 20
                anchors.bottomMargin: 16
                visible: root.activePage === "settings"
                contentHeight: setCol.implicitHeight + 12
                boundsBehavior: Flickable.StopAtBounds
                clip: true

                ColumnLayout {
                    id: setCol
                    width: parent.width
                    spacing: 14

                    Text {
                        text: "Shortcuts & Settings"
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: 20
                        font.weight: Font.Bold
                    }

                    Text {
                        text: "Keybindings & window restoration"
                        color: Theme.textSub
                        font.family: Theme.fontSans
                        font.pixelSize: 12
                        font.weight: Font.Medium
                    }

                    SettingGroup {
                        SettingRow {
                            showDivider: false
                            iconName: "bolt"
                            title: "Global Preset Shortcuts"
                            subtitle: "Activate slots 1–9 and close active preset from anywhere"

                            CtrlSwitch {
                                checked: Boolean(root.settingsObj.keybindsEnabled)
                                onToggled: root.updateSettings(function(s) { s.keybindsEnabled = !s.keybindsEnabled; }, "Keybinds updated")
                            }
                        }

                        SettingRow {
                            iconName: "keyboard"
                            title: "Shortcut Modifier"
                            subtitle: "Prefix combined with slot number (1–9) or close key"

                            Row {
                                spacing: 6
                                Repeater {
                                    model: root.modifierOptions
                                    delegate: CtrlBtn {
                                        required property string modelData
                                        text: modelData
                                        fontFamily: Theme.fontMono
                                        fontSize: 11
                                        active: String(root.settingsObj.modifier || "") === modelData
                                        onClicked: root.updateSettings(function(s) { s.modifier = modelData; }, "Modifier updated")
                                    }
                                }
                            }
                        }

                        SettingRow {
                            iconName: "close"
                            title: "Close Preset Key"
                            subtitle: (String(root.settingsObj.modifier || "") === "SUPER + ALT" && String(root.settingsObj.closeKey || "") === "Q")
                                ? "Warning: SUPER + ALT + Q conflicts with default Force Kill Window"
                                : "Closes preset apps and restores original windows"

                            Row {
                                spacing: 6
                                Repeater {
                                    model: root.closeKeyOptions
                                    delegate: CtrlBtn {
                                        required property string modelData
                                        text: modelData
                                        fontFamily: Theme.fontMono
                                        fontSize: 11
                                        active: String(root.settingsObj.closeKey || "") === modelData
                                        onClicked: root.updateSettings(function(s) { s.closeKey = modelData; }, "Close key updated")
                                    }
                                }
                            }
                        }

                        SettingRow {
                            iconName: "monitor"
                            title: "Focus Preset Workspace"
                            subtitle: "Switch directly to the preset's focus workspace when activated"

                            CtrlSwitch {
                                checked: Boolean(root.settingsObj.focusFirstWorkspace)
                                onToggled: root.updateSettings(function(s) { s.focusFirstWorkspace = !s.focusFirstWorkspace; }, "Focus updated")
                            }
                        }

                        SettingRow {
                            iconName: "refresh"
                            title: "Hyprland Keybind Sync"
                            subtitle: (root.moduleService && root.moduleService.statusMessage) ? root.moduleService.statusMessage : "Apply bindings live without restarting Hyprland"

                            CtrlBtn {
                                text: "Sync Now"
                                active: true
                                onClicked: if (root.moduleService) root.moduleService.syncBinds(false)
                            }
                        }
                    }

                    // Collapsed Advanced Section
                    SettingGroup {
                        Item {
                            Layout.fillWidth: true
                            implicitHeight: 46

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 14
                                anchors.rightMargin: 14
                                spacing: 10

                                SvgIcon {
                                    sourceName: "chevron-right"
                                    iconSize: 14
                                    color: Theme.textSub
                                    rotation: root.advancedExpanded ? 90 : 0
                                    Behavior on rotation { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                }

                                Text {
                                    Layout.fillWidth: true
                                    text: "Advanced"
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.advancedExpanded = !root.advancedExpanded
                            }
                        }

                        SettingRow {
                            visible: root.advancedExpanded
                            iconName: "layers"
                            title: "Stash Special Workspace"
                            subtitle: "Temporary Hyprland special workspace for non-preset windows"

                            Rectangle {
                                width: 220; height: 32; radius: 8; clip: true
                                color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, stashBox.activeFocus ? 0.11 : 0.06)
                                border.width: 1
                                border.color: stashBox.activeFocus ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.55) : Theme.borderSubtle

                                AnimatedTextInput {
                                    id: stashBox
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    textColor: Theme.text
                                    font.family: Theme.fontMono
                                    font.pixelSize: 11
                                    text: String(root.settingsObj.stashWorkspace || "special:paithosh_auto_stash")
                                    onEditingFinished: {
                                        const v = text.trim();
                                        if (v !== "") root.updateSettings(function(s) { s.stashWorkspace = v; }, "Stash workspace updated");
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ============================================================
    // Root-Hoisted Add App Modal (z: 85)
    // ============================================================
    Rectangle {
        id: addModalBackdrop
        anchors.fill: parent
        z: 85
        visible: opacity > 0.01
        opacity: root.addModalOpen ? 1.0 : 0.0
        color: Qt.rgba(0, 0, 0, 0.55)
        Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

        MouseArea {
            anchors.fill: parent
            onClicked: root.addModalOpen = false
        }

        Rectangle {
            anchors.centerIn: parent
            width: Math.min(540, parent.width - 40)
            height: Math.min(480, parent.height - 40)
            radius: 14
            clip: true
            color: Theme.surfaceBg
            border.width: 1
            border.color: Theme.borderSubtle
            scale: root.addModalOpen ? 1.0 : 0.94
            Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 1.1 } }

            ThemeGradientFill {
                anchors.fill: parent
                enabled: Theme.effectiveSurfaceGradient
                color1: Theme.surfaceBg
                colorMid: Theme.surfaceBgMid
                color2: Theme.surfaceBg2
                cornerRadius: 14
            }

            MouseArea { anchors.fill: parent; onClicked: {} }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Text {
                        Layout.fillWidth: true
                        text: "Add Application"
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: 16
                        font.weight: Font.Bold
                    }

                    CtrlBtn {
                        text: "Installed"
                        active: root.addModalTab === "installed"
                        onClicked: root.addModalTab = "installed"
                    }

                    CtrlBtn {
                        text: "Custom"
                        active: root.addModalTab === "custom"
                        onClicked: root.addModalTab = "custom"
                    }

                    CtrlBtn {
                        text: ""
                        iconName: "close"
                        horizontalPadding: 8
                        onClicked: root.addModalOpen = false
                    }
                }

                // Target Workspace selector
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    Text {
                        text: "Workspace:"
                        color: Theme.textSub
                        font.family: Theme.fontMono
                        font.pixelSize: 11
                    }
                    Repeater {
                        model: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]
                        delegate: Rectangle {
                            required property int modelData
                            readonly property bool on: root.pendingWorkspace === modelData
                            width: 26; height: 26; radius: 7
                            color: on ? Theme.accent : Theme.surfaceRaised
                            border.width: 1
                            border.color: on ? Theme.accent : Theme.borderSubtle
                            Text {
                                anchors.centerIn: parent
                                text: String(modelData)
                                color: parent.on ? Theme.accentFg : Theme.textSub
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.pendingWorkspace = modelData
                            }
                        }
                    }
                }

                // Installed Apps Tab
                ColumnLayout {
                    visible: root.addModalTab === "installed"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 8

                    Rectangle {
                        Layout.fillWidth: true; height: 36; radius: 10; clip: true
                        color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, appSearchBox.activeFocus ? 0.11 : 0.06)
                        border.width: 1
                        border.color: appSearchBox.activeFocus ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.55) : Theme.borderSubtle

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 8
                            SvgIcon { sourceName: "search"; iconSize: 14; color: Theme.textMuted }
                            AnimatedTextInput {
                                id: appSearchBox
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                textColor: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                text: root.appSearchQuery
                                onTextChanged: root.appSearchQuery = text
                                Text {
                                    anchors.fill: parent
                                    verticalAlignment: Text.AlignVCenter
                                    text: "Search installed apps..."
                                    color: Theme.textMuted
                                    font: appSearchBox.font
                                    visible: appSearchBox.text.length === 0
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }

                    Flickable {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        contentHeight: instCol.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds

                        ColumnLayout {
                            id: instCol
                            width: parent.width
                            spacing: 4

                            Repeater {
                                model: root.filteredDesktopApps
                                delegate: Rectangle {
                                    id: instRow
                                    required property var modelData
                                    Layout.fillWidth: true
                                    height: 42
                                    radius: 9
                                    clip: true
                                    color: instMouse.containsMouse ? Theme.cardHover : Theme.cardBg
                                    border.width: 1
                                    border.color: Theme.borderSubtle
                                    scale: instMouse.pressed ? 0.98 : 1.0
                                    Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack; easing.overshoot: 1.2 } }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 10
                                        anchors.rightMargin: 10
                                        spacing: 10

                                        Rectangle {
                                            width: 26; height: 26; radius: 7
                                            color: Theme.surfaceRaised
                                            SvgIcon {
                                                anchors.centerIn: parent
                                                sourceName: String(instRow.modelData.fallbackSvg || "bolt")
                                                iconSize: 14
                                                color: Theme.textSub
                                            }
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            text: String(instRow.modelData.name || "")
                                            color: Theme.text
                                            font.family: Theme.fontSans
                                            font.pixelSize: 12
                                            font.weight: Font.Medium
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            text: String(instRow.modelData.category || "")
                                            color: Theme.textMuted
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
                                        }
                                    }

                                    MouseArea {
                                        id: instMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.addDesktopApp(instRow.modelData)
                                    }
                                }
                            }
                        }
                    }
                }

                // Custom Command Tab
                ColumnLayout {
                    visible: root.addModalTab === "custom"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 10

                    Text { text: "Display Name"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 11 }
                    Rectangle {
                        Layout.fillWidth: true; height: 34; radius: 8; clip: true
                        color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.06)
                        border.width: 1; border.color: Theme.borderSubtle
                        AnimatedTextInput {
                            id: cNameBox
                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                            textColor: Theme.text; font.family: Theme.fontSans; font.pixelSize: 12
                            onTextChanged: root.customName = text
                            Text { anchors.fill: parent; verticalAlignment: Text.AlignVCenter; text: "e.g. Browser"; color: Theme.textMuted; font: cNameBox.font; visible: cNameBox.text.length === 0 }
                        }
                    }

                    Text { text: "Launch Command"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 11 }
                    Rectangle {
                        Layout.fillWidth: true; height: 34; radius: 8; clip: true
                        color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.06)
                        border.width: 1; border.color: Theme.borderSubtle
                        AnimatedTextInput {
                            id: cExecBox
                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                            textColor: Theme.text; font.family: Theme.fontMono; font.pixelSize: 12
                            onTextChanged: root.customExec = text
                            Text { anchors.fill: parent; verticalAlignment: Text.AlignVCenter; text: "e.g. firefox"; color: Theme.textMuted; font: cExecBox.font; visible: cExecBox.text.length === 0 }
                        }
                    }

                    Text { text: "Window Class (to reuse open window)"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 11 }
                    Rectangle {
                        Layout.fillWidth: true; height: 34; radius: 8; clip: true
                        color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.06)
                        border.width: 1; border.color: Theme.borderSubtle
                        AnimatedTextInput {
                            id: cClassBox
                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                            textColor: Theme.text; font.family: Theme.fontMono; font.pixelSize: 12
                            onTextChanged: root.customClass = text
                            Text { anchors.fill: parent; verticalAlignment: Text.AlignVCenter; text: "e.g. firefox"; color: Theme.textMuted; font: cClassBox.font; visible: cClassBox.text.length === 0 }
                        }
                    }

                    Item { Layout.fillHeight: true }

                    CtrlBtn {
                        Layout.alignment: Qt.AlignRight
                        text: "Add Custom App"
                        iconName: "plus"
                        active: true
                        onClicked: root.addCustomApp()
                    }
                }
            }
        }
    }
}
