import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import ".."
import "../services"
import "common"
import "ui" as UI

Item {
    id: root

    required property var shellState

    property string selectedCategory: "All"
    property string query: ""
    property var filteredApps: []
    property var _appHits: []
    property var _settingHits: []
    property int _searchSeq: 0
    property int sel: 0
    function moveSel(d) {
        const n = filteredApps.length;
        if (n === 0) return;
        sel = Math.max(0, Math.min(n - 1, sel + d));
        grid.positionViewAtIndex(sel, GridView.Contain);
    }

    implicitWidth: 580
    implicitHeight: {
        const gridH = filteredApps.length === 0 ? 84 : Math.min(3, Math.max(1, Math.ceil(filteredApps.length / 4))) * 88;
        return 42 + 12 + 28 + 12 + gridH;
    }

    function _rebuildCombined() {
        const q = query.trim();
        const combined = [];
        for (let i = 0; i < _appHits.length; ++i) {
            const a = _appHits[i];
            if (a.islandApp) {
                combined.push({
                    id: a.id,
                    name: a.name,
                    category: a.category,
                    iconName: "",
                    fallbackSvg: a.fallbackSvg,
                    score: a.score || 0,
                    highlightRanges: a.highlightRanges || [],
                    action: (function(appKey) {
                        return function() {
                            if (appKey === "settings") {
                                root.shellState.settingsSpotlight = "";
                                root.shellState.settingsPage = "home";
                            }
                            root.shellState.openIslandApp(appKey, null);
                        };
                    })(a.islandApp)
                });
            } else {
                combined.push(a);
            }
        }
        if (q !== "" && (selectedCategory === "All" || selectedCategory === "System")) {
            for (let k = 0; k < _settingHits.length; ++k) {
                const hit = _settingHits[k];
                combined.push({
                    id: "paithosh-setting-" + hit.id,
                    name: hit.title,
                    category: "Settings • " + hit.pageLabel,
                    iconName: "",
                    fallbackSvg: hit.icon || "settings",
                    score: (hit.score || 0) - 5,
                    highlightRanges: hit.highlightRanges || [],
                    action: (function(targetHit, targetQuery) {
                        return function() {
                            root.shellState.settingsSpotlight = targetQuery;
                            root.shellState.settingsPage = targetHit.page;
                            root.shellState.openIslandApp("settings", null);
                        };
                    })(hit, q)
                });
            }
            combined.sort(function(a, b) { return (b.score || 0) - (a.score || 0); });
        }
        filteredApps = combined;
        if (sel >= filteredApps.length) sel = Math.max(0, filteredApps.length - 1);
    }

    function refreshApps() {
        const q = query.trim();
        _searchSeq += 1;
        const seq = _searchSeq;

        if (q === "") {
            SearchService.cancel("launcher-apps");
            SearchService.cancel("launcher-settings");
            _appHits = AppService.allApps(selectedCategory, true).slice(0, 24);
            _settingHits = [];
            _rebuildCombined();
            return;
        }

        AppService.rankApps("launcher-apps", q, selectedCategory, true, 24, function(hits) {
            if (seq !== root._searchSeq) return;
            root._appHits = hits;
            root._rebuildCombined();
        });

        if (selectedCategory === "All" || selectedCategory === "System") {
            SettingsSearchService.rankAsync("launcher-settings", q, 4, function(hits) {
                if (seq !== root._searchSeq) return;
                root._settingHits = hits;
                root._rebuildCombined();
            });
        } else {
            SearchService.cancel("launcher-settings");
            _settingHits = [];
            _rebuildCombined();
        }
    }

    function resetAndFocus() {
        query = "";
        searchBox.clearWithIme();
        selectedCategory = "All";
        refreshApps();
        focusTimer.restart();
    }

    Timer {
        id: focusTimer
        interval: 60
        repeat: false
        onTriggered: searchBox.forceActiveFocus()
    }

    onSelectedCategoryChanged: { sel = 0; refreshApps(); }
    onQueryChanged: { sel = 0; refreshApps(); }
    Component.onCompleted: refreshApps()

    Timer {
        id: appsChangedTimer
        interval: 50
        repeat: false
        onTriggered: root.refreshApps()
    }

    Connections {
        target: DesktopEntries.applications
        function onValuesChanged() {
            appsChangedTimer.restart();
        }
    }

    Connections {
        target: ModuleService
        function onRevisionChanged() {
            appsChangedTimer.restart();
        }
    }

    ColumnLayout {
        id: mainCol
        width: parent.width
        spacing: 12

        Rectangle {
            Layout.fillWidth: true
            height: 42
            radius: 14
            color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, searchBox.activeFocus ? 0.11 : 0.07)
            border.width: 1
            border.color: searchBox.activeFocus ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.55) : Theme.borderSubtle
            clip: true

            Behavior on color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
            Behavior on border.color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 10
                spacing: 8

                SvgIcon {
                    sourceName: "search"
                    iconSize: 15
                    color: searchBox.activeFocus ? Theme.accent : Theme.textMuted
                    Behavior on color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
                }

                AnimatedTextInput {
                    id: searchBox
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.fillHeight: true
                    verticalAlignment: TextInput.AlignVCenter
                    textColor: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: 14
                    clip: true
                    selectByMouse: true
                    onLiveTextChanged: root.query = liveText
                    Keys.onEscapePressed: root.shellState.closePopovers()
                    Keys.onLeftPressed: (e) => { if ((cursorPosition === 0 && preeditText.length === 0) || root.sel > 0) root.moveSel(-1); else e.accepted = false; }
                    Keys.onRightPressed: (e) => { if ((cursorPosition === text.length && preeditText.length === 0) || root.sel > 0) root.moveSel(1); else e.accepted = false; }
                    Keys.onUpPressed: root.moveSel(-4)
                    Keys.onDownPressed: root.moveSel(4)
                    Keys.onReturnPressed: {
                        if (root.filteredApps.length > 0) {
                            const first = root.filteredApps[Math.min(root.sel, root.filteredApps.length - 1)];
                            root.shellState.closePopovers();
                            if (first.action) first.action();
                            else AppService.launchApp(first);
                        }
                    }

                    Text {
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        text: "Search apps, games, settings (vsc, wifi, osu...)"
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: 14
                        opacity: (searchBox.text === "" && searchBox.preeditText === "") ? 1.0 : 0.0
                        visible: opacity > 0.01
                        elide: Text.ElideRight
                        Behavior on opacity { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                    }
                }

                Rectangle {
                    opacity: searchBox.composedText !== "" ? 1.0 : 0.0
                    visible: opacity > 0.01
                    width: searchBox.composedText !== "" ? 22 : 0
                    height: 22
                    radius: 8
                    clip: true
                    color: clearLauncherMouse.containsMouse ? Theme.cardHover : "transparent"
                    scale: clearLauncherMouse.pressed ? 0.90 : 1.0
                    Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    Behavior on width { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }
                    SvgIcon { anchors.centerIn: parent; sourceName: "close"; iconSize: 11; color: Theme.textSub }
                    MouseArea {
                        id: clearLauncherMouse
                        anchors.fill: parent
                        enabled: searchBox.composedText !== ""
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            searchBox.clearWithIme();
                            root.query = "";
                            searchBox.forceActiveFocus();
                        }
                    }
                }
            }
        }

        Row {
            Layout.fillWidth: true
            spacing: 8

            Repeater {
                model: ["All", "System", "Games", "Dev", "Media"]
                delegate: UI.Button {
                    required property string modelData
                    text: modelData
                    active: root.selectedCategory === modelData
                    horizontalPadding: 13
                    verticalPadding: 5
                    radius: 999
                    fontSize: 12
                    onClicked: root.selectedCategory = modelData
                }
            }
        }

        Item {
            Layout.fillWidth: true
            implicitHeight: root.filteredApps.length === 0 ? 84 : Math.min(3, Math.max(1, Math.ceil(root.filteredApps.length / 4))) * 88
            height: implicitHeight
            clip: true

            Behavior on implicitHeight {
                enabled: !Theme.reduceMotion
                NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
            }

            Text {
                anchors.centerIn: parent
                visible: root.filteredApps.length === 0
                text: "No matching applications"
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: 14
            }

            GridView {
                id: grid
                anchors.fill: parent
                visible: root.filteredApps.length > 0
                clip: true
                cellWidth: Math.floor(width / 4)
                cellHeight: 88
                model: root.filteredApps
                boundsBehavior: Flickable.StopAtBounds

                delegate: Item {
                    id: tileWrap
                    required property int index
                    required property var modelData
                    width: grid.cellWidth
                    height: grid.cellHeight

                    Component.onCompleted: if (!Theme.reduceMotion) hitInAnim.restart()

                    ParallelAnimation {
                        id: hitInAnim
                        NumberAnimation { target: tile; property: "opacity"; from: 0.0; to: 1.0; duration: 200; easing.type: Easing.OutCubic }
                        NumberAnimation { target: tile; property: "scale"; from: 0.98; to: 1.0; duration: 220; easing.type: Easing.OutBack; easing.overshoot: 1.1 }
                    }

                    Rectangle {
                        id: tile
                        anchors.fill: parent
                        anchors.margins: 5
                        radius: 14
                        clip: true
                        color: tileWrap.index === root.sel
                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.15)
                            : (tileMouse.containsMouse ? Theme.cardHover : Theme.cardBg)
                        border.width: tileWrap.index === root.sel ? 1.5 : 1
                        border.color: tileWrap.index === root.sel
                            ? Theme.accent
                            : (tileMouse.containsMouse ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.24) : Theme.borderSubtle)
                        y: (!Theme.reduceMotion && tileMouse.containsMouse && !tileMouse.pressed) ? -2 : 0
                        scale: tileMouse.pressed ? 0.94 : 1.0

                        Behavior on color { ColorAnimation { duration: Theme.reduceMotion ? 90 : 160; easing.type: Easing.OutCubic } }
                        Behavior on border.color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
                        Behavior on y { enabled: !Theme.reduceMotion; NumberAnimation { duration: 220; easing.type: Easing.OutBack } }
                        Behavior on scale { NumberAnimation { duration: Theme.reduceMotion ? 100 : 220; easing.type: Theme.motionEasing; easing.overshoot: Theme.reduceMotion ? 0.0 : Theme.springOvershoot } }

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.topMargin: 12
                            anchors.bottomMargin: 10
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            spacing: 8

                            Item {
                                Layout.alignment: Qt.AlignHCenter
                                width: 26
                                height: 26

                                readonly property string resolvedIcon: modelData.iconName ? Quickshell.iconPath(modelData.iconName, true) : ""

                                IconImage {
                                    anchors.fill: parent
                                    implicitSize: 26
                                    mipmap: true
                                    source: parent.resolvedIcon
                                    visible: parent.resolvedIcon !== ""
                                }

                                SvgIcon {
                                    anchors.centerIn: parent
                                    sourceName: modelData.fallbackSvg || "settings"
                                    iconSize: 26
                                    color: Theme.accent
                                    visible: parent.resolvedIcon === ""
                                }
                            }

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                horizontalAlignment: Text.AlignHCenter
                                textFormat: (modelData.highlightRanges && modelData.highlightRanges.length > 0) ? Text.RichText : Text.PlainText
                                text: (modelData.highlightRanges && modelData.highlightRanges.length > 0)
                                    ? SearchService.highlightHtml(modelData.name || "", modelData.highlightRanges, Theme.accent)
                                    : (modelData.name || "")
                                color: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                        }

                        MouseArea {
                            id: tileMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                const act = modelData.action;
                                const appData = modelData;
                                if (act) {
                                    act();
                                } else {
                                    root.shellState.closePopovers();
                                    AppService.launchApp(appData);
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
