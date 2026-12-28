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

    readonly property var categories: ["All", "System", "Games", "Dev", "Media"]
    readonly property var categoryOptions: [
        { value: "All", label: "All", iconName: "grid" },
        { value: "System", label: "System", iconName: "settings" },
        { value: "Games", label: "Games", iconName: "play" },
        { value: "Dev", label: "Dev", iconName: "code" },
        { value: "Media", label: "Media", iconName: "music" }
    ]
    property string selectedCategory: "All"
    property string query: ""
    property var filteredApps: []
    property var _appHits: []
    property var _settingHits: []
    property int _searchSeq: 0
    property int sel: 0
    property bool _ready: false

    readonly property int _pressMs: Theme.reduceMotion ? 90 : Math.max(80, Math.round(180 / Math.max(0.1, Theme.speedMultiplier)))
    readonly property int _gridHeight: filteredApps.length === 0
        ? 116
        : Math.min(3, Math.max(1, Math.ceil(filteredApps.length / 4))) * 90

    implicitWidth: 580
    implicitHeight: 42 + 10 + _gridHeight + 8 + 22

    Behavior on implicitHeight {
        enabled: !Theme.reduceMotion && root._ready
        NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
    }

    function moveSel(d) {
        const n = filteredApps.length;
        if (n === 0) return;
        sel = Math.max(0, Math.min(n - 1, sel + d));
        grid.positionViewAtIndex(sel, GridView.Contain);
    }

    function cycleCategory(delta) {
        const idx = categories.indexOf(selectedCategory);
        const next = (idx + delta + categories.length) % categories.length;
        selectedCategory = categories[next];
    }

    function activateSelected() {
        if (filteredApps.length === 0) return;
        const target = filteredApps[Math.min(sel, filteredApps.length - 1)];
        if (target.action) {
            target.action();
        } else {
            shellState.closePopovers();
            AppService.launchApp(target);
        }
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
                    action: (function(appKey, appId) {
                        return function() {
                            AppService.recordLaunch(appId);
                            if (appKey === "settings") {
                                root.shellState.settingsSpotlight = "";
                                root.shellState.settingsPage = "home";
                            }
                            root.shellState.openIslandApp(appKey, null);
                        };
                    })(a.islandApp, a.id)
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
        if (q !== "") {
            sel = 0;
        } else if (sel >= filteredApps.length) {
            sel = Math.max(0, filteredApps.length - 1);
        }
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
        const alreadyDefault = (query === "" && selectedCategory === "All" && filteredApps.length > 0);
        sel = 0;
        if (!alreadyDefault) {
            query = "";
            searchField.clear();
            selectedCategory = "All";
            refreshApps();
        }
        focusTimer.restart();
    }

    Timer {
        id: focusTimer
        interval: 16
        repeat: false
        onTriggered: searchField.forceFocus()
    }

    onSelectedCategoryChanged: { sel = 0; refreshApps(); }
    onQueryChanged: { sel = 0; refreshApps(); }
    Component.onCompleted: {
        refreshApps();
        Qt.callLater(function() { root._ready = true; });
    }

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
        anchors.fill: parent
        spacing: 10

        // Compact Search + Category Dropdown row
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 42
            spacing: 8

            UI.InputField {
                id: searchField
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                iconName: "search"
                placeholder: "Search apps, games, settings (vsc, wifi, osu...)"
                surface: "card"
                fieldHeight: 42
                radius: 14
                fontSize: 14
                clearable: true

                onLiveTextChanged: root.query = liveText
                onAccepted: root.activateSelected()
                onEscapePressed: root.shellState.closePopovers()
                onCleared: root.query = ""

                Keys.onUpPressed: root.moveSel(-4)
                Keys.onDownPressed: root.moveSel(4)
                Keys.onLeftPressed: event => {
                    const inp = searchField.inputItem;
                    if ((inp.cursorPosition === 0 && inp.preeditText.length === 0) || root.sel > 0) {
                        root.moveSel(-1);
                    } else {
                        event.accepted = false;
                    }
                }
                Keys.onRightPressed: event => {
                    const inp = searchField.inputItem;
                    if ((inp.cursorPosition === inp.text.length && inp.preeditText.length === 0) || root.sel > 0) {
                        root.moveSel(1);
                    } else {
                        event.accepted = false;
                    }
                }
                Keys.onTabPressed: event => {
                    root.cycleCategory(1);
                    event.accepted = true;
                }
                Keys.onBacktabPressed: event => {
                    root.cycleCategory(-1);
                    event.accepted = true;
                }
                Keys.onPressed: event => {
                    if (event.modifiers & Qt.ControlModifier) {
                        const idx = event.key - Qt.Key_1;
                        if (idx >= 0 && idx < root.categories.length) {
                            root.selectedCategory = root.categories[idx];
                            event.accepted = true;
                        }
                    }
                }
            }

            UI.Dropdown {
                id: categoryDropdown
                Layout.preferredWidth: 112
                Layout.preferredHeight: 42
                height: 42
                radius: 14
                minMenuWidth: 156
                options: root.categoryOptions
                currentValue: root.selectedCategory
                onSelected: (value, label) => {
                    root.selectedCategory = String(value);
                    searchField.forceFocus();
                }
            }
        }

        // App Grid / Empty State container
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: root._gridHeight
            clip: true

            Behavior on Layout.preferredHeight {
                enabled: !Theme.reduceMotion && root._ready
                NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
            }

            // Empty state (smooth opacity fade, no instant mount/unmount)
            ColumnLayout {
                anchors.centerIn: parent
                spacing: 6
                opacity: root.filteredApps.length === 0 ? 1.0 : 0.0
                visible: opacity > 0.01

                Behavior on opacity {
                    enabled: !Theme.reduceMotion
                    NumberAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic }
                }

                Rectangle {
                    Layout.alignment: Qt.AlignHCenter
                    width: 36
                    height: 36
                    radius: 10
                    color: Theme.surfaceRaised
                    border.width: 1
                    border.color: Theme.borderSubtle

                    SvgIcon {
                        anchors.centerIn: parent
                        sourceName: "search"
                        iconSize: 16
                        color: Theme.textMuted
                    }
                }

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: "No matching applications"
                    color: Theme.textSub
                    font.family: Theme.fontSans
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: "Try another keyword or switch category"
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                }
            }

            GridView {
                id: grid
                anchors.fill: parent
                opacity: root.filteredApps.length > 0 ? 1.0 : 0.0
                visible: opacity > 0.01
                clip: true
                reuseItems: true
                cellWidth: Math.floor(width / 4)
                cellHeight: 90
                model: root.filteredApps
                boundsBehavior: Flickable.StopAtBounds

                Behavior on opacity {
                    enabled: !Theme.reduceMotion
                    NumberAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic }
                }

                delegate: Item {
                    id: tileWrap
                    required property int index
                    required property var modelData
                    width: grid.cellWidth
                    height: grid.cellHeight

                    readonly property bool isSelected: index === root.sel

                    Rectangle {
                        id: tile
                        anchors.fill: parent
                        anchors.margins: 4
                        radius: 14
                        clip: true
                        color: tileWrap.isSelected
                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, tileMouse.containsMouse ? 0.18 : 0.14)
                            : (tileMouse.containsMouse ? Theme.cardHover : Theme.cardBg)
                        border.width: tileWrap.isSelected ? 1.5 : 1
                        border.color: tileWrap.isSelected
                            ? Theme.accent
                            : (tileMouse.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42) : Theme.borderSubtle)
                        scale: tileMouse.pressed ? Theme.pressScaleBtn : 1.0

                        Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                        Behavior on border.color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                        Behavior on scale { enabled: !Theme.reduceMotion; NumberAnimation { duration: root._pressMs; easing.type: Theme.motionEasing; easing.overshoot: Theme.springOvershoot } }

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.topMargin: 10
                            anchors.bottomMargin: 9
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            spacing: 7

                            // Frameless larger icon (lazy-resolved so popup opens instantaneously)
                            Item {
                                id: iconBox
                                Layout.alignment: Qt.AlignHCenter
                                width: 34
                                height: 34

                                property string resolvedIcon: ""
                                readonly property string iconKey: modelData.iconName || ""

                                onIconKeyChanged: {
                                    resolvedIcon = "";
                                    if (iconKey !== "") {
                                        Qt.callLater(function() {
                                            if (iconBox && iconBox.iconKey !== "") {
                                                iconBox.resolvedIcon = Quickshell.iconPath(iconBox.iconKey, true);
                                            }
                                        });
                                    }
                                }

                                Component.onCompleted: {
                                    if (iconKey !== "") {
                                        Qt.callLater(function() {
                                            if (iconBox && iconBox.iconKey !== "") {
                                                iconBox.resolvedIcon = Quickshell.iconPath(iconBox.iconKey, true);
                                            }
                                        });
                                    }
                                }

                                IconImage {
                                    anchors.centerIn: parent
                                    width: 32
                                    height: 32
                                    implicitSize: 32
                                    mipmap: true
                                    source: iconBox.resolvedIcon
                                    visible: iconBox.resolvedIcon !== ""
                                }

                                SvgIcon {
                                    anchors.centerIn: parent
                                    sourceName: modelData.fallbackSvg || "settings"
                                    iconSize: 28
                                    color: tileWrap.isSelected ? Theme.accent : Theme.text
                                    visible: iconBox.resolvedIcon === ""
                                    Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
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
                                color: tileWrap.isSelected ? Theme.text : Theme.textSub
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: tileWrap.isSelected ? Font.DemiBold : Font.Medium
                                elide: Text.ElideRight

                                Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                            }
                        }

                        MouseArea {
                            id: tileMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.ArrowCursor
                            onEntered: root.sel = tileWrap.index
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

        // Subtle keyboard hint footer + item count
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 22
            spacing: 12

            Text {
                text: "↑↓←→ Move  •  Tab / Ctrl+1-5 Category  •  ↵ Launch"
                color: Theme.textMuted
                font.family: Theme.fontMono
                font.pixelSize: 10
                elide: Text.ElideRight
                Layout.fillWidth: true
                Layout.minimumWidth: 0
            }

            Text {
                text: root.filteredApps.length + (root.filteredApps.length === 1 ? " item" : " items") + "  •  Esc"
                color: Theme.textMuted
                font.family: Theme.fontMono
                font.pixelSize: 10
            }
        }
    }
}
