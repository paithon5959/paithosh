import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Widgets
import qs
import qs.components
import qs.components.common
import qs.components.ui as UI

FocusScope {
    id: root
    required property var shellState
    required property var api
    required property var moduleService
    property string moduleDir: ""
    readonly property var mixcloud: root.moduleService

    implicitWidth: 880
    implicitHeight: 540

    // Local view state
    property bool libraryOpen: true
    property bool genresOpen: true
    property bool isListView: false
    property bool hintCopied: false
    property bool linkCopied: false
    property string prevSectionBeforeCreator: "discover"
    property string prevSectionBeforeSettings: "discover"
    property bool _settingsLoaded: root.mixcloud.activeSection === "settings"

    // Smart Search Suggestions Popover state (root-hoisted)
    property bool suggestOpen: false
    property int suggestIndex: -1

    readonly property var smartSuggestEntries: {
        const q = searchField ? searchField.composedText.trim() : "";
        const entries = [];
        const seenQ = ({});

        if (q.length >= 2) {
            const locals = root.mixcloud.findLocalMatches(q, 3);
            for (let i = 0; i < locals.length; ++i) {
                entries.push({ kind: "local", track: locals[i], label: locals[i].name, sub: locals[i].artist });
            }
            const suggs = root.mixcloud.searchSuggestions || [];
            for (let j = 0; j < suggs.length && entries.length < 9; ++j) {
                const s = String(suggs[j] || "").trim();
                if (s && !seenQ[s.toLowerCase()]) {
                    seenQ[s.toLowerCase()] = true;
                    entries.push({ kind: "suggest", query: s, label: s, sub: "" });
                }
            }
        }

        const hist = root.mixcloud.searchHistory || [];
        const qLow = q.toLowerCase();
        for (let k = 0; k < hist.length && entries.length < 9; ++k) {
            const h = String(hist[k] || "").trim();
            if (!h || seenQ[h.toLowerCase()]) continue;
            if (qLow === "" || h.toLowerCase().indexOf(qLow) !== -1) {
                seenQ[h.toLowerCase()] = true;
                entries.push({ kind: "history", query: h, label: h, sub: "" });
            }
        }
        return entries;
    }

    readonly property bool showSuggestPopover: suggestOpen && searchField.activeFocus && smartSuggestEntries.length > 0 && !anyModalOpen && !ctxMenu.isOpen
    property real suggestAnchorY: 126

    onShowSuggestPopoverChanged: {
        if (showSuggestPopover && searchBoxRect) {
            const pt = searchBoxRect.mapToItem(root, 0, searchBoxRect.height + 6);
            root.suggestAnchorY = pt.y;
        }
    }

    Timer {
        id: suggestDebounce
        interval: 220
        repeat: false
        onTriggered: {
            if (searchField && searchField.activeFocus) {
                root.mixcloud.requestSuggestions(searchField.composedText);
            }
        }
    }

    function executeSuggestEntry(entry) {
        if (!entry) return;
        root.suggestOpen = false;
        root.suggestIndex = -1;
        if (entry.kind === "local" && entry.track) {
            searchField.text = "";
            root.forceActiveFocus();
            root.mixcloud.playTrack(entry.track, null);
        } else if (entry.query) {
            searchField.text = entry.query;
            root.forceActiveFocus();
            root.mixcloud.searchShows(entry.query, false);
        }
    }

    // Paste Mixcloud URL modal state (root-hoisted)
    property bool urlModalOpen: false
    property bool urlModalBusy: false
    property string urlModalError: ""

    // Mix Details modal state (root-hoisted)
    property bool detailModalOpen: false
    property var detailTrack: null
    property string detailDescription: ""
    property bool detailLoading: false
    property bool detailLinkCopied: false

    readonly property bool anyModalOpen: urlModalOpen || detailModalOpen

    readonly property var activeListItems: {
        const sec = root.mixcloud.activeSection;
        if (sec === "queue") return root.mixcloud.queue || [];
        if (sec === "favorites") return root.mixcloud.favorites || [];
        if (sec === "recent") return root.mixcloud.recent || [];
        return root.mixcloud.feedItems || [];
    }

    readonly property bool isFeedSection: {
        const s = root.mixcloud.activeSection;
        return s === "discover" || s === "search" || s === "creator";
    }

    readonly property string sectionTitle: {
        const s = root.mixcloud.activeSection;
        if (s === "settings") return "Music Settings";
        if (s === "queue") return "Up Next Queue";
        if (s === "favorites") return "Favorites";
        if (s === "recent") return "Recently Played";
        if (s === "search") return "Search • \"" + root.mixcloud.searchQuery + "\"";
        if (s === "creator") return root.mixcloud.creatorName || root.mixcloud.creatorUsername || "Creator";
        return root.mixcloud.genreLabel(root.mixcloud.activeGenre);
    }

    Connections {
        target: root.mixcloud
        function onActiveSectionChanged() {
            if (root.mixcloud.activeSection === "settings") {
                root._settingsLoaded = true;
            }
        }
    }

    function openSettingsSection(tab) {
        if (root.mixcloud.activeSection !== "settings") {
            root.prevSectionBeforeSettings = root.mixcloud.activeSection || "discover";
        }
        if (tab && tab !== "") {
            root.mixcloud.settingsTab = tab;
        }
        root._settingsLoaded = true;
        root.mixcloud.activeSection = "settings";
    }

    readonly property string activeBannerText: {
        if (root.mixcloud.errorMessage !== "") return root.mixcloud.errorMessage;
        if (root.mixcloud.feedError !== "") return root.mixcloud.feedError;
        return "";
    }

    readonly property bool showDepsBanner: root.mixcloud.depsChecked && !root.mixcloud.depsReady
    readonly property bool showErrorBanner: activeBannerText !== ""

    Component.onCompleted: {
        isListView = root.mixcloud.prefListView;
        root.mixcloud.ensureBackend();
        if (root.mixcloud.feedItems.length === 0 && !root.mixcloud.feedLoading && root.mixcloud.activeSection !== "settings") {
            root.mixcloud.loadDiscover(root.mixcloud.activeGenre, root.mixcloud.sortMode, false);
        }
    }

    Timer {
        id: copyResetTimer
        interval: 1500
        repeat: false
        onTriggered: {
            root.hintCopied = false;
            root.linkCopied = false;
            root.detailLinkCopied = false;
        }
    }

    function openUrlModal() {
        urlModalError = "";
        urlModalBusy = false;
        urlInput.text = "";
        urlModalOpen = true;
        Qt.callLater(() => { if (urlInput) urlInput.forceFocus(); });
    }

    function closeUrlModal() {
        urlModalOpen = false;
        urlModalBusy = false;
        urlModalError = "";
        root.forceActiveFocus();
    }

    readonly property bool showSourceBadges: {
        const s = root.mixcloud.activeSection;
        return root.mixcloud.sourceMode === "both"
            || (root.mixcloud.sourceMode === "youtube" && root.mixcloud.ytMode === "all")
            || s === "queue" || s === "favorites" || s === "recent";
    }

    function sourceShortLabel(track) {
        const src = root.mixcloud.trackSource(track);
        if (src === "youtube_video") return "YTV";
        if (src === "youtube") return "YTM";
        return "MC";
    }

    function sourceFullLabel(track) {
        const src = root.mixcloud.trackSource(track);
        if (src === "youtube_video") return "YouTube";
        if (src === "youtube") return "YouTube Music";
        return "Mixcloud";
    }

    function triggerUrlShake(msg) {
        urlModalError = msg || "Invalid music URL";
        urlModal.shake();
    }

    function submitUrlModal(playNow) {
        if (urlModalBusy) return;
        const raw = urlInput.text.trim();
        if (raw === "") {
            triggerUrlShake("Paste a Mixcloud or YouTube Music URL first");
            return;
        }
        urlModalBusy = true;
        urlModalError = "";
        root.mixcloud.resolveAndFetchUrl(raw, (ok, item, err) => {
            urlModalBusy = false;
            if (!ok || !item) {
                triggerUrlShake(err || "Could not load track metadata");
                return;
            }
            closeUrlModal();
            if (playNow) {
                root.mixcloud.playTrack(item, null);
            } else {
                root.mixcloud.enqueueTrack(item);
            }
        });
    }

    function openDetailModal(track) {
        if (!track) return;
        detailTrack = track;
        detailDescription = "";
        detailLinkCopied = false;
        detailLoading = true;
        detailModalOpen = true;
        detailOverlay.forceActiveFocus();
        const targetKey = track.key;
        root.mixcloud.fetchShowDetail(targetKey, (ok, raw) => {
            if (!root.detailTrack || root.detailTrack.key !== targetKey) return;
            root.detailLoading = false;
            if (ok && raw && typeof raw.description === "string") {
                root.detailDescription = raw.description.trim();
            }
        });
    }

    function closeDetailModal() {
        detailModalOpen = false;
        root.forceActiveFocus();
    }

    function openCreatorSection(username, displayName, source) {
        if (!username && !displayName) return;
        if (root.mixcloud.activeSection !== "creator") {
            prevSectionBeforeCreator = root.mixcloud.activeSection;
        }
        root.mixcloud.loadCreator(username, displayName, false, source || "");
    }

    function submitSidebarSearch() {
        root.suggestOpen = false;
        root.suggestIndex = -1;
        const q = searchField.composedText.trim();
        if (q === "") {
            root.mixcloud.loadDiscover(root.mixcloud.activeGenre, root.mixcloud.sortMode, false);
            return;
        }
        if (root.mixcloud.isSupportedMusicUrl(q)) {
            root.mixcloud.resolveAndFetchUrl(q, (ok, item, err) => {
                if (ok && item) {
                    searchField.text = "";
                    root.mixcloud.playTrack(item, null);
                } else {
                    root.mixcloud.feedError = err || "Invalid music URL";
                }
            });
            return;
        }
        root.forceActiveFocus();
        root.mixcloud.searchShows(q, false);
    }

    function openTrackContextMenu(srcItem, mouse, track, indexInList) {
        if (!track) return;
        const pt = srcItem.mapToItem(root, mouse.x, mouse.y);
        const isFav = root.mixcloud.isFavorite(track.key);
        const inQueueSec = root.mixcloud.activeSection === "queue";
        const items = [
            {
                text: "Play Now",
                iconName: "play",
                action: () => inQueueSec
                    ? root.mixcloud.playQueueAt(indexInList)
                    : root.mixcloud.playTrack(track, null)
            },
            {
                text: "Play Next",
                iconName: "next",
                action: () => root.mixcloud.playNextInQueue(track)
            },
            {
                text: inQueueSec ? "Remove from Queue" : "Add to Queue",
                iconName: inQueueSec ? "minus" : "plus",
                danger: inQueueSec,
                action: () => inQueueSec
                    ? root.mixcloud.removeQueueAt(indexInList)
                    : root.mixcloud.enqueueTrack(track)
            },
            { separator: true },
            {
                text: "Browse " + (track.artist || "Artist"),
                iconName: "globe",
                enabled: (track.username || "") !== "" || root.mixcloud.isYoutubeTrack(track),
                action: () => root.openCreatorSection(track.username, track.artist, root.mixcloud.trackSource(track))
            },
            {
                text: isFav ? "Remove Favorite" : "Add to Favorites",
                iconName: "star",
                action: () => root.mixcloud.toggleFavorite(track)
            },
            {
                text: "Track Details",
                iconName: "info",
                action: () => root.openDetailModal(track)
            },
            { separator: true },
            {
                text: "Copy Link",
                iconName: "link",
                action: () => root.api.copyToClipboard(track.url)
            },
            {
                text: "Open in Browser",
                iconName: "external-link",
                action: () => Quickshell.execDetached(["xdg-open", track.url])
            }
        ];
        ctxMenu.menuWidth = 228;
        ctxMenu.openAt(pt.x, pt.y, items);
    }

    Keys.onPressed: (event) => {
        const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;

        if (event.key === Qt.Key_Escape) {
            if (ctxMenu.isOpen) {
                ctxMenu.close();
                event.accepted = true;
                return;
            }
            if (urlModalOpen) {
                closeUrlModal();
                event.accepted = true;
                return;
            }
            if (detailModalOpen) {
                closeDetailModal();
                event.accepted = true;
                return;
            }
            if (searchField.activeFocus || searchField.text !== "") {
                searchField.text = "";
                root.forceActiveFocus();
                if (root.mixcloud.activeSection === "search") {
                    root.mixcloud.loadDiscover(root.mixcloud.activeGenre, root.mixcloud.sortMode, false);
                }
                event.accepted = true;
                return;
            }
            if (root.mixcloud.activeSection === "settings") {
                const back = prevSectionBeforeSettings || "discover";
                if (back === "discover") {
                    root.mixcloud.loadDiscover(root.mixcloud.activeGenre, root.mixcloud.sortMode, false);
                } else {
                    root.mixcloud.activeSection = back;
                }
                event.accepted = true;
                return;
            }
            if (root.mixcloud.activeSection === "creator") {
                const back = prevSectionBeforeCreator || "discover";
                if (back === "discover") {
                    root.mixcloud.loadDiscover(root.mixcloud.activeGenre, root.mixcloud.sortMode, false);
                } else {
                    root.mixcloud.activeSection = back;
                }
                event.accepted = true;
                return;
            }
            event.accepted = false;
            return;
        }

        if (anyModalOpen || ctxMenu.isOpen) return;

        if (ctrl && event.key === Qt.Key_F) {
            searchField.forceActiveFocus();
            searchField.selectAll();
            event.accepted = true;
            return;
        }
        if (ctrl && event.key === Qt.Key_L) {
            openUrlModal();
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_F5 || (ctrl && event.key === Qt.Key_R)) {
            if (isFeedSection) root.mixcloud.refreshFeed();
            event.accepted = true;
            return;
        }

        if (searchField.activeFocus || (settingsLoader.item && settingsLoader.item.inputFocused)) return;

        if (event.key === Qt.Key_Space) {
            root.mixcloud.togglePlay();
            event.accepted = true;
        } else if (event.key === Qt.Key_Left) {
            root.mixcloud.seekTo(root.mixcloud.position - 15);
            event.accepted = true;
        } else if (event.key === Qt.Key_Right) {
            root.mixcloud.seekTo(root.mixcloud.position + 15);
            event.accepted = true;
        } else if (event.key === Qt.Key_Up) {
            root.mixcloud.setVolume(root.mixcloud.volume + 5);
            event.accepted = true;
        } else if (event.key === Qt.Key_Down) {
            root.mixcloud.setVolume(root.mixcloud.volume - 5);
            event.accepted = true;
        } else if (event.key === Qt.Key_M) {
            root.mixcloud.toggleMute();
            event.accepted = true;
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        // ============================================================
        // Left Navigation Sidebar (224px, Theme.pillBg)
        // ============================================================
        Rectangle {
            Layout.preferredWidth: 224
            Layout.fillHeight: true
            color: Theme.pillBg
            clip: true
            bottomLeftRadius: (root.shellState && root.shellState.isDetached("music")) ? 13 : ((root.shellState && root.shellState.islandApp === "music" && root.shellState.barPosition !== "bottom") ? 17 : 0)
            topLeftRadius: (root.shellState && root.shellState.islandApp === "music" && root.shellState.barPosition === "bottom") ? 17 : 0

            ThemeGradientFill {
                anchors.fill: parent
                enabled: Theme.shellGradientEnabled
                color1: Theme.pillBg
                colorMid: Theme.pillBgMid
                color2: Theme.pillBg2
                cornerRadius: 0
            }

            // 1px Right Divider
            Rectangle {
                anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
                width: 1
                color: Theme.borderSubtle
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8

                // App Identity Header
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
                            sourceName: "music"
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
                            text: "Music"
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: {
                                if (root.mixcloud.sourceMode === "mixcloud") return "Mixcloud • Stream";
                                if (root.mixcloud.sourceMode === "youtube") {
                                    if (root.mixcloud.ytMode === "music") return "YT Music • Songs";
                                    if (root.mixcloud.ytMode === "video") return "YouTube • Videos";
                                    return "YouTube • Songs & Videos";
                                }
                                return "Mixcloud + YouTube";
                            }
                            color: Theme.textSub
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                    }
                }

                // Concentric 3-Way Source Switcher (Mixcloud / YT Music / Both)
                Rectangle {
                    id: sourceSegTrack
                    Layout.fillWidth: true
                    height: 28
                    radius: 9
                    color: Theme.cardBg
                    border.width: 1
                    border.color: Theme.borderSubtle
                    clip: true

                    readonly property int activeIdx: root.mixcloud.sourceMode === "mixcloud" ? 0 : (root.mixcloud.sourceMode === "youtube" ? 1 : 2)
                    readonly property real segW: Math.max(0, (width - 4) / 3)

                    Rectangle {
                        x: 2 + sourceSegTrack.activeIdx * sourceSegTrack.segW
                        y: 2
                        width: sourceSegTrack.segW
                        height: parent.height - 4
                        radius: 7
                        color: Theme.surfaceRaised
                        border.width: 1
                        border.color: Theme.borderSubtle

                        Behavior on x { NumberAnimation { duration: 190; easing.type: Easing.OutBack; easing.overshoot: 0.9 } }
                    }

                    Row {
                        anchors.fill: parent
                        anchors.margins: 2

                        Repeater {
                            model: [
                                { key: "mixcloud", label: "Mixcloud" },
                                { key: "youtube", label: "YouTube" },
                                { key: "both", label: "Both" }
                            ]
                            delegate: Item {
                                required property var modelData
                                readonly property bool isSel: root.mixcloud.sourceMode === modelData.key
                                width: sourceSegTrack.segW
                                height: parent.height
                                clip: true
                                scale: srcSegMouse.pressed ? 0.95 : 1.0
                                Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                Text {
                                    anchors.fill: parent
                                    anchors.leftMargin: 4
                                    anchors.rightMargin: 4
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    text: modelData.label
                                    color: isSel ? Theme.text : (srcSegMouse.containsMouse ? Theme.text : Theme.textSub)
                                    font.family: Theme.fontSans
                                    font.pixelSize: 10
                                    font.weight: isSel ? Font.DemiBold : Font.Normal
                                    elide: Text.ElideRight
                                    Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                }

                                MouseArea {
                                    id: srcSegMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.ArrowCursor
                                    onClicked: root.mixcloud.setSourceMode(modelData.key)
                                }
                            }
                        }
                    }
                }

                // Sidebar Search Box (AnimatedTextInput)
                Rectangle {
                    id: searchBoxRect
                    Layout.fillWidth: true
                    height: 32
                    radius: 9
                    clip: true
                    color: searchField.activeFocus ? Theme.surfaceRaised : Theme.cardBg
                    border.width: 1
                    border.color: searchField.activeFocus ? Theme.accent : Theme.borderSubtle

                    Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                    Behavior on border.color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 9
                        anchors.rightMargin: 7
                        spacing: 6

                        SvgIcon {
                            sourceName: "search"
                            iconSize: 13
                            color: searchField.activeFocus ? Theme.accent : Theme.textMuted
                        }

                        AnimatedTextInput {
                            id: searchField
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            textColor: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            clip: true
                            selectByMouse: true
                            onActiveFocusChanged: {
                                if (activeFocus) {
                                    root.suggestOpen = true;
                                    root.suggestIndex = -1;
                                    if (composedText.trim().length >= 2) suggestDebounce.restart();
                                }
                            }
                            onLiveTextChanged: {
                                root.suggestIndex = -1;
                                if (activeFocus) {
                                    root.suggestOpen = true;
                                    if (liveText.trim().length < 2) {
                                        root.mixcloud.searchSuggestions = [];
                                        suggestDebounce.stop();
                                    } else {
                                        suggestDebounce.restart();
                                    }
                                }
                            }
                            Keys.onDownPressed: (event) => {
                                if (root.showSuggestPopover && root.smartSuggestEntries.length > 0) {
                                    root.suggestIndex = (root.suggestIndex + 1) % root.smartSuggestEntries.length;
                                    event.accepted = true;
                                }
                            }
                            Keys.onUpPressed: (event) => {
                                if (root.showSuggestPopover && root.smartSuggestEntries.length > 0) {
                                    root.suggestIndex = root.suggestIndex <= 0
                                        ? (root.smartSuggestEntries.length - 1)
                                        : (root.suggestIndex - 1);
                                    event.accepted = true;
                                }
                            }
                            Keys.onReturnPressed: {
                                if (root.showSuggestPopover && root.suggestIndex >= 0 && root.suggestIndex < root.smartSuggestEntries.length) {
                                    root.executeSuggestEntry(root.smartSuggestEntries[root.suggestIndex]);
                                } else {
                                    root.submitSidebarSearch();
                                }
                            }
                            Keys.onEscapePressed: (event) => {
                                if (root.showSuggestPopover) {
                                    root.suggestOpen = false;
                                    root.suggestIndex = -1;
                                    event.accepted = true;
                                    return;
                                }
                                if (composedText !== "") {
                                    clearWithIme();
                                }
                                root.forceActiveFocus();
                                event.accepted = true;
                            }

                            Text {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                text: "Search music or URL..."
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                                visible: searchField.composedText === ""
                                elide: Text.ElideRight
                            }
                        }

                        Rectangle {
                            visible: searchField.composedText !== ""
                            width: 18
                            height: 18
                            radius: 6
                            color: clrMouse.containsMouse ? Theme.cardHover : "transparent"
                            scale: clrMouse.pressed ? 0.90 : 1.0

                            Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
                            Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                            SvgIcon {
                                anchors.centerIn: parent
                                sourceName: "close"
                                iconSize: 10
                                color: Theme.textSub
                            }

                            MouseArea {
                                id: clrMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.ArrowCursor
                                onClicked: {
                                    searchField.text = "";
                                    root.forceActiveFocus();
                                    if (root.mixcloud.activeSection === "search") {
                                        root.mixcloud.loadDiscover(root.mixcloud.activeGenre, root.mixcloud.sortMode, false);
                                    }
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: 1
                    color: Theme.borderSubtle
                }

                // Collapsible Tree Navigation
                Flickable {
                    id: sidebarFlick
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    contentWidth: width
                    contentHeight: treeCol.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true

                    ScrollBar.vertical: StyledScrollBar {
                        policy: sidebarFlick.contentHeight > sidebarFlick.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
                        baseOpacity: 0.22
                    }

                    ColumnLayout {
                        id: treeCol
                        width: parent.width
                        spacing: 2

                        // Library Header
                        Rectangle {
                            Layout.fillWidth: true
                            height: 28
                            radius: 8
                            color: libHeadMouse.containsMouse ? Theme.cardBg : "transparent"
                            scale: libHeadMouse.pressed ? 0.98 : 1.0

                            Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
                            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 8
                                spacing: 8

                                SvgIcon { sourceName: "music"; iconSize: 14; color: Theme.textSub }
                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: "Library"
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }
                                SvgIcon {
                                    sourceName: "chevron-right"
                                    iconSize: 13
                                    color: Theme.textMuted
                                    rotation: root.libraryOpen ? 90 : 0
                                    Behavior on rotation { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                }
                            }

                            MouseArea {
                                id: libHeadMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.ArrowCursor
                                onClicked: root.libraryOpen = !root.libraryOpen
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: root.libraryOpen ? libSubCol.implicitHeight : 0
                            opacity: root.libraryOpen ? 1.0 : 0.0
                            clip: true

                            Behavior on Layout.preferredHeight { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
                            Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                            Rectangle {
                                width: 1
                                x: 16
                                y: 2
                                height: Math.max(0, parent.height - 4)
                                color: Theme.borderSubtle
                            }

                            ColumnLayout {
                                id: libSubCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.leftMargin: 22
                                spacing: 2

                                Repeater {
                                    model: [
                                        { key: "discover", label: "Discover", icon: "sparkles", count: 0 },
                                        { key: "queue", label: "Queue", icon: "list", count: root.mixcloud.queue.length },
                                        { key: "favorites", label: "Favorites", icon: "star", count: root.mixcloud.favorites.length },
                                        { key: "recent", label: "Recent", icon: "clock", count: root.mixcloud.recent.length }
                                    ]
                                    delegate: Rectangle {
                                        required property var modelData
                                        readonly property bool isActive: root.mixcloud.activeSection === modelData.key
                                        Layout.fillWidth: true
                                        height: 26
                                        radius: 7
                                        clip: true
                                        color: isActive ? Theme.cardHover : (libRowMouse.containsMouse ? Theme.cardBg : "transparent")
                                        scale: libRowMouse.pressed ? 0.98 : 1.0

                                        Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                        Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                        Rectangle {
                                            width: 3
                                            height: isActive ? 15 : 6
                                            radius: 2
                                            anchors.left: parent.left
                                            anchors.leftMargin: 3
                                            anchors.verticalCenter: parent.verticalCenter
                                            color: Theme.accent
                                            opacity: isActive ? 1.0 : 0.0
                                            Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                            Behavior on height { NumberAnimation { duration: 170; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }
                                        }

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 11
                                            anchors.rightMargin: 8
                                            spacing: 7

                                            SvgIcon {
                                                sourceName: modelData.icon
                                                iconSize: 13
                                                color: isActive ? Theme.accent : Theme.textMuted
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                text: modelData.label
                                                color: isActive ? Theme.text : Theme.textSub
                                                font.family: Theme.fontSans
                                                font.pixelSize: 12
                                                font.weight: isActive ? Font.DemiBold : Font.Normal
                                                elide: Text.ElideRight
                                            }
                                            Text {
                                                visible: modelData.count > 0
                                                text: String(modelData.count)
                                                color: isActive ? Theme.text : Theme.textMuted
                                                font.family: Theme.fontMono
                                                font.pixelSize: 10
                                                font.weight: Font.DemiBold
                                            }
                                        }

                                        MouseArea {
                                            id: libRowMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.ArrowCursor
                                            onClicked: {
                                                if (modelData.key === "discover") {
                                                    root.mixcloud.loadDiscover(root.mixcloud.activeGenre, root.mixcloud.sortMode, false);
                                                } else {
                                                    root.mixcloud.activeSection = modelData.key;
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Genres Header
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.topMargin: 6
                            height: 28
                            radius: 8
                            color: genHeadMouse.containsMouse ? Theme.cardBg : "transparent"
                            scale: genHeadMouse.pressed ? 0.98 : 1.0

                            Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
                            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 8
                                spacing: 8

                                SvgIcon { sourceName: "globe"; iconSize: 14; color: Theme.textSub }
                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: "Genres"
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }
                                SvgIcon {
                                    sourceName: "chevron-right"
                                    iconSize: 13
                                    color: Theme.textMuted
                                    rotation: root.genresOpen ? 90 : 0
                                    Behavior on rotation { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                }
                            }

                            MouseArea {
                                id: genHeadMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.ArrowCursor
                                onClicked: root.genresOpen = !root.genresOpen
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: root.genresOpen ? genSubCol.implicitHeight : 0
                            opacity: root.genresOpen ? 1.0 : 0.0
                            clip: true

                            Behavior on Layout.preferredHeight { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
                            Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                            Rectangle {
                                width: 1
                                x: 16
                                y: 2
                                height: Math.max(0, parent.height - 4)
                                color: Theme.borderSubtle
                            }

                            ColumnLayout {
                                id: genSubCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.leftMargin: 22
                                spacing: 2

                                Repeater {
                                    model: root.mixcloud.genres
                                    delegate: Rectangle {
                                        required property var modelData
                                        readonly property bool isActive: root.mixcloud.activeSection === "discover" && root.mixcloud.activeGenre === modelData.slug
                                        Layout.fillWidth: true
                                        height: 26
                                        radius: 7
                                        clip: true
                                        color: isActive ? Theme.cardHover : (gRowMouse.containsMouse ? Theme.cardBg : "transparent")
                                        scale: gRowMouse.pressed ? 0.98 : 1.0

                                        Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                        Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                        Rectangle {
                                            width: 3
                                            height: isActive ? 15 : 6
                                            radius: 2
                                            anchors.left: parent.left
                                            anchors.leftMargin: 3
                                            anchors.verticalCenter: parent.verticalCenter
                                            color: Theme.accent
                                            opacity: isActive ? 1.0 : 0.0
                                            Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                            Behavior on height { NumberAnimation { duration: 170; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }
                                        }

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 11
                                            anchors.rightMargin: 8
                                            spacing: 7

                                            Rectangle {
                                                width: 5
                                                height: 5
                                                radius: 2.5
                                                color: isActive ? Theme.accent : Theme.textMuted
                                                Behavior on color { ColorAnimation { duration: 150 } }
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                text: modelData.label
                                                color: isActive ? Theme.text : Theme.textSub
                                                font.family: Theme.fontSans
                                                font.pixelSize: 12
                                                font.weight: isActive ? Font.DemiBold : Font.Normal
                                                elide: Text.ElideRight
                                            }
                                        }

                                        MouseArea {
                                            id: gRowMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.ArrowCursor
                                            onClicked: root.mixcloud.loadDiscover(modelData.slug, root.mixcloud.sortMode, false)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Pinned Sidebar Settings Navigation Row
                Rectangle {
                    Layout.fillWidth: true
                    height: 1
                    color: Theme.borderSubtle
                }

                Rectangle {
                    id: settingsNavRow
                    readonly property bool isActive: root.mixcloud.activeSection === "settings"
                    Layout.fillWidth: true
                    height: 30
                    radius: 8
                    clip: true
                    color: isActive ? Theme.cardHover : (settingsNavMouse.containsMouse ? Theme.cardBg : "transparent")
                    scale: settingsNavMouse.pressed ? 0.98 : 1.0

                    Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                    Rectangle {
                        width: 3
                        height: settingsNavRow.isActive ? 15 : 6
                        radius: 2
                        anchors.left: parent.left
                        anchors.leftMargin: 3
                        anchors.verticalCenter: parent.verticalCenter
                        color: Theme.accent
                        opacity: settingsNavRow.isActive ? 1.0 : 0.0
                        Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                        Behavior on height { NumberAnimation { duration: 170; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 11
                        anchors.rightMargin: 9
                        spacing: 8

                        SvgIcon {
                            sourceName: "settings"
                            iconSize: 14
                            color: settingsNavRow.isActive ? Theme.accent : Theme.textSub
                            Behavior on color { ColorAnimation { duration: 140 } }
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: "Settings"
                            color: settingsNavRow.isActive ? Theme.text : Theme.textSub
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            font.weight: settingsNavRow.isActive ? Font.DemiBold : Font.Medium
                            elide: Text.ElideRight
                        }

                        Rectangle {
                            visible: root.mixcloud.isMixing
                            width: 6
                            height: 6
                            radius: 3
                            color: Theme.accent
                        }
                    }

                        MouseArea {
                            id: settingsNavMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.ArrowCursor
                            onClicked: root.openSettingsSection(root.mixcloud.settingsTab || "audio")
                        }
                    }

                // Compact Monochrome Footer (readiness copy + Paste URL / Quit row)
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        SvgIcon {
                            sourceName: !root.mixcloud.depsChecked
                                ? "activity"
                                : (root.mixcloud.depsReady ? "check" : "alert-triangle")
                            iconSize: 12
                            color: !root.mixcloud.depsChecked
                                ? Theme.textMuted
                                : (root.mixcloud.depsReady ? Theme.textSub : Theme.warn)
                            Behavior on color { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: !root.mixcloud.depsChecked
                                ? "Checking audio engine..."
                                : (root.mixcloud.depsReady ? "Audio engine ready" : "Audio tools unavailable")
                            color: (!root.mixcloud.depsChecked || root.mixcloud.depsReady) ? Theme.textSub : Theme.warn
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            elide: Text.ElideRight
                            Behavior on color { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        UI.Button {
                            text: "Paste URL"
                            iconName: "link"
                            iconSize: 12
                            fontSize: 11
                            fillWidth: true
                            fixedHeight: 30
                            radius: 8
                            onClicked: root.openUrlModal()
                        }

                        UI.Button {
                            iconName: "power"
                            iconSize: 13
                            danger: true
                            subtle: true
                            fixedWidth: 30
                            fixedHeight: 30
                            radius: 8
                            onClicked: {
                                root.mixcloud.quitApp();
                                if (root.shellState) {
                                    if (root.shellState.isDetached("music")) {
                                        root.shellState.closeDetachedApp("music");
                                    }
                                    if (root.shellState.islandApp === "music") {
                                        root.shellState.islandApp = "";
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ============================================================
        // Right Workspace (inherits Theme.surfaceBg)
        // ============================================================
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            // Top Toolbar (46px — hidden in Settings so MusicSettingsPage owns a single clean header)
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: root.mixcloud.activeSection === "settings" ? 0 : 46
                opacity: root.mixcloud.activeSection === "settings" ? 0.0 : 1.0
                visible: Layout.preferredHeight > 1
                clip: true
                color: "transparent"

                Behavior on Layout.preferredHeight { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                Rectangle {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: 1
                    color: Theme.borderSubtle
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    spacing: 8

                    UI.Button {
                        visible: root.mixcloud.activeSection === "creator" || root.mixcloud.activeSection === "settings"
                        iconName: "arrow-left"
                        iconSize: 13
                        fixedWidth: 30
                        fixedHeight: 30
                        radius: 8
                        onClicked: {
                            const back = (root.mixcloud.activeSection === "settings" ? root.prevSectionBeforeSettings : root.prevSectionBeforeCreator) || "discover";
                            if (back === "discover") {
                                root.mixcloud.loadDiscover(root.mixcloud.activeGenre, root.mixcloud.sortMode, false);
                            } else {
                                root.mixcloud.activeSection = back;
                            }
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: root.sectionTitle
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: 14
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }

                    Rectangle {
                        visible: root.mixcloud.activeSection !== "settings"
                        height: 22
                        width: countLbl.implicitWidth + 14
                        radius: 11
                        color: Theme.surfaceRaised
                        border.width: 1
                        border.color: Theme.borderSubtle
                        clip: true

                        Text {
                            id: countLbl
                            anchors.centerIn: parent
                            text: String(root.activeListItems.length) + " tracks"
                            color: Theme.textSub
                            font.family: Theme.fontMono
                            font.pixelSize: 10
                            font.weight: Font.DemiBold
                        }
                    }

                    // Concentric YouTube Content Filter (Songs / Videos / All)
                    Rectangle {
                        id: ytModeTrack
                        visible: (root.mixcloud.activeSection === "discover" || root.mixcloud.activeSection === "search")
                            && root.mixcloud.sourceMode !== "mixcloud"
                        width: 156
                        height: 30
                        radius: 9
                        color: Theme.cardBg
                        border.width: 1
                        border.color: Theme.borderSubtle
                        clip: true

                        readonly property int activeIdx: root.mixcloud.ytMode === "music" ? 0 : (root.mixcloud.ytMode === "video" ? 1 : 2)
                        readonly property real segW: Math.max(0, (width - 4) / 3)

                        Rectangle {
                            x: 2 + ytModeTrack.activeIdx * ytModeTrack.segW
                            y: 2
                            width: ytModeTrack.segW
                            height: parent.height - 4
                            radius: 7
                            color: Theme.surfaceRaised
                            border.width: 1
                            border.color: Theme.borderSubtle

                            Behavior on x { NumberAnimation { duration: 190; easing.type: Easing.OutBack; easing.overshoot: 0.9 } }
                        }

                        Row {
                            anchors.fill: parent
                            anchors.margins: 2

                            Repeater {
                                model: [
                                    { key: "music", label: "Songs" },
                                    { key: "video", label: "Videos" },
                                    { key: "all", label: "All" }
                                ]
                                delegate: Item {
                                    required property var modelData
                                    readonly property bool isSel: root.mixcloud.ytMode === modelData.key
                                    width: ytModeTrack.segW
                                    height: parent.height
                                    clip: true
                                    scale: ytSegMouse.pressed ? 0.95 : 1.0
                                    Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                    Text {
                                        anchors.fill: parent
                                        anchors.leftMargin: 3
                                        anchors.rightMargin: 3
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                        text: modelData.label
                                        color: isSel ? Theme.text : (ytSegMouse.containsMouse ? Theme.text : Theme.textSub)
                                        font.family: Theme.fontSans
                                        font.pixelSize: 11
                                        font.weight: isSel ? Font.DemiBold : Font.Normal
                                        elide: Text.ElideRight
                                        Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                    }

                                    MouseArea {
                                        id: ytSegMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.ArrowCursor
                                        onClicked: root.mixcloud.setYtMode(modelData.key)
                                    }
                                }
                            }
                        }
                    }

                    // Concentric Popular / Latest Segmented Control (r=9 track, 2px pad, r=7 thumb)
                    Rectangle {
                        visible: root.mixcloud.activeSection === "discover"
                        width: 136
                        height: 30
                        radius: 9
                        color: Theme.cardBg
                        border.width: 1
                        border.color: Theme.borderSubtle
                        clip: true

                        Rectangle {
                            x: root.mixcloud.sortMode === "latest" ? (parent.width / 2 + 1) : 2
                            y: 2
                            width: parent.width / 2 - 3
                            height: parent.height - 4
                            radius: 7
                            color: Theme.surfaceRaised
                            border.width: 1
                            border.color: Theme.borderSubtle

                            Behavior on x { NumberAnimation { duration: 190; easing.type: Easing.OutBack; easing.overshoot: 0.9 } }
                        }

                        Row {
                            anchors.fill: parent
                            anchors.margins: 2

                            Repeater {
                                model: [
                                    { key: "popular", label: "Popular" },
                                    { key: "latest", label: "Latest" }
                                ]
                                delegate: Item {
                                    required property var modelData
                                    readonly property bool isSel: root.mixcloud.sortMode === modelData.key
                                    width: (parent.width) / 2
                                    height: parent.height
                                    scale: segMouse.pressed ? 0.95 : 1.0
                                    Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                    Text {
                                        anchors.centerIn: parent
                                        text: modelData.label
                                        color: isSel ? Theme.text : Theme.textSub
                                        font.family: Theme.fontSans
                                        font.pixelSize: 11
                                        font.weight: isSel ? Font.DemiBold : Font.Normal
                                        Behavior on color { ColorAnimation { duration: 140 } }
                                    }

                                    MouseArea {
                                        id: segMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.ArrowCursor
                                        onClicked: {
                                            if (root.mixcloud.sortMode !== modelData.key) {
                                                root.mixcloud.loadDiscover(root.mixcloud.activeGenre, modelData.key, false);
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // View Toggle (Grid / List)
                    UI.Button {
                        visible: root.mixcloud.activeSection !== "settings"
                        iconName: root.isListView ? "grid" : "list"
                        iconSize: 14
                        fixedWidth: 30
                        fixedHeight: 30
                        radius: 8
                        onClicked: {
                            root.isListView = !root.isListView;
                            root.mixcloud.setPrefListView(root.isListView);
                        }
                    }

                    // Refresh Feed
                    Item {
                        visible: root.isFeedSection
                        width: 30
                        height: 30

                        UI.Button {
                            id: refreshBtn
                            anchors.fill: parent
                            iconName: ""
                            fixedWidth: 30
                            fixedHeight: 30
                            radius: 8
                            onClicked: root.mixcloud.refreshFeed()
                        }

                        SvgIcon {
                            id: refreshIcon
                            anchors.centerIn: parent
                            sourceName: "refresh"
                            iconSize: 14
                            color: Theme.text
                            scale: refreshBtn.scale

                            RotationAnimation on rotation {
                                from: 0
                                to: 360
                                duration: 760
                                loops: Animation.Infinite
                                running: root.mixcloud.feedLoading && !Theme.reduceMotion
                                onRunningChanged: if (!running) refreshIcon.rotation = 0
                            }
                        }
                    }

                    // Explicit Play All (replaces queue with visible list only when clicked)
                    UI.Button {
                        visible: root.mixcloud.activeSection !== "settings"
                            && root.mixcloud.activeSection !== "queue"
                            && root.activeListItems.length > 0
                        text: "Play All"
                        iconName: "play"
                        iconSize: 12
                        fontSize: 11
                        fixedHeight: 30
                        horizontalPadding: 10
                        radius: 8
                        onClicked: root.mixcloud.playTrack(root.activeListItems[0], root.activeListItems)
                    }

                    // Auto-DJ live status indicator in Queue header
                    Rectangle {
                        visible: root.mixcloud.activeSection === "queue"
                            && (root.mixcloud.autoDjStatus === "searching" || root.mixcloud.autoDjStatus === "probing")
                        Layout.preferredHeight: 28
                        Layout.preferredWidth: adStatusRow.implicitWidth + 16
                        radius: 8
                        color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
                        border.width: 1
                        border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.35)
                        clip: true

                        RowLayout {
                            id: adStatusRow
                            anchors.centerIn: parent
                            spacing: 6
                            SvgIcon { sourceName: "sparkles"; iconSize: 12; color: Theme.accent }
                            Text {
                                text: root.mixcloud.autoDjNote || "Auto-DJ..."
                                color: Theme.accent
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                                font.weight: Font.Medium
                            }
                        }
                    }

                    // Clear Queue
                    UI.Button {
                        visible: root.mixcloud.activeSection === "queue" && root.mixcloud.queue.length > 0
                        text: "Clear"
                        iconName: "trash"
                        iconSize: 12
                        danger: true
                        fixedHeight: 30
                        horizontalPadding: 10
                        radius: 8
                        onClicked: root.mixcloud.clearQueue()
                    }
                }
            }

            // Semantic Missing Dependency Banner (Animated height + opacity)
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: root.showDepsBanner ? (depsCard.implicitHeight + 12) : 0
                opacity: root.showDepsBanner ? 1.0 : 0.0
                clip: true
                visible: Layout.preferredHeight > 1 || opacity > 0.01

                Behavior on Layout.preferredHeight { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                Rectangle {
                    id: depsCard
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14; topMargin: 10; bottomMargin: 2 }
                    implicitHeight: depsRow.implicitHeight + 16
                    radius: 11
                    color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.12)
                    border.width: 1
                    border.color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.42)
                    clip: true

                    RowLayout {
                        id: depsRow
                        anchors.fill: parent
                        anchors.margins: 8
                        anchors.leftMargin: 12
                        anchors.rightMargin: 10
                        spacing: 10

                        SvgIcon { sourceName: "alert-triangle"; iconSize: 16; color: Theme.warn }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 2

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: {
                                    const missing = [];
                                    if (!root.mixcloud.hasMpv) missing.push("mpv");
                                    if (!root.mixcloud.hasYtDlp) missing.push("yt-dlp");
                                    return "Missing " + missing.join(" & ") + " for Mixcloud audio playback";
                                }
                                color: Theme.warn
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: root.mixcloud.installHint
                                color: Theme.textSub
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                                elide: Text.ElideRight
                            }
                        }

                        UI.Button {
                            text: root.hintCopied ? "Copied!" : "Copy"
                            iconName: root.hintCopied ? "check" : "copy"
                            iconSize: 12
                            fontSize: 11
                            fixedHeight: 28
                            radius: 8
                            onClicked: {
                                root.api.copyToClipboard(root.mixcloud.installHint);
                                root.hintCopied = true;
                                copyResetTimer.restart();
                            }
                        }

                        UI.Button {
                            text: "Recheck"
                            iconName: "refresh"
                            iconSize: 12
                            fontSize: 11
                            fixedHeight: 28
                            radius: 8
                            onClicked: root.mixcloud.recheckDeps()
                        }
                    }
                }
            }

            // Semantic Error Banner (Animated height + opacity)
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: root.showErrorBanner ? (errCard.implicitHeight + 10) : 0
                opacity: root.showErrorBanner ? 1.0 : 0.0
                clip: true
                visible: Layout.preferredHeight > 1 || opacity > 0.01

                Behavior on Layout.preferredHeight { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                Rectangle {
                    id: errCard
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14; topMargin: 8; bottomMargin: 2 }
                    implicitHeight: errRow.implicitHeight + 14
                    radius: 11
                    color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.12)
                    border.width: 1
                    border.color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.40)
                    clip: true

                    RowLayout {
                        id: errRow
                        anchors.fill: parent
                        anchors.margins: 7
                        anchors.leftMargin: 12
                        anchors.rightMargin: 10
                        spacing: 8

                        SvgIcon { sourceName: "alert-triangle"; iconSize: 15; color: Theme.dangerText }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: root.activeBannerText
                            color: Theme.dangerText
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            elide: Text.ElideRight
                        }

                        UI.Button {
                            visible: {
                                const msg = String(root.activeBannerText || "").toLowerCase();
                                return msg.indexOf("cookies-from-browser") >= 0
                                    || msg.indexOf("sign in to confirm") >= 0;
                            }
                            text: "Set Cookies"
                            iconName: "settings"
                            iconSize: 12
                            fontSize: 11
                            fixedHeight: 26
                            radius: 7
                            onClicked: {
                                root.mixcloud.activeSection = "settings";
                            }
                        }

                        UI.Button {
                            text: "Retry"
                            iconName: "refresh"
                            iconSize: 12
                            fontSize: 11
                            fixedHeight: 26
                            radius: 7
                            onClicked: {
                                if (root.mixcloud.errorMessage !== "" && root.mixcloud.currentTrack) {
                                    root.mixcloud.playTrack(root.mixcloud.currentTrack, null);
                                } else {
                                    root.mixcloud.refreshFeed();
                                }
                            }
                        }

                        UI.Button {
                            iconName: "close"
                            iconSize: 11
                            fixedWidth: 26
                            fixedHeight: 26
                            radius: 7
                            onClicked: {
                                root.mixcloud.errorMessage = "";
                                root.mixcloud.feedError = "";
                            }
                        }
                    }
                }
            }

            // Main Content Viewport
            Item {
                id: viewport
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true

                // Loading Overlay (animated)
                Item {
                    anchors.fill: parent
                    opacity: (root.mixcloud.activeSection !== "settings" && root.isFeedSection && root.mixcloud.feedLoading && root.activeListItems.length === 0) ? 1.0 : 0.0
                    visible: opacity > 0.01
                    z: 2
                    Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 10

                        SvgIcon {
                            id: loadSpin
                            Layout.alignment: Qt.AlignHCenter
                            sourceName: "refresh"
                            iconSize: 22
                            color: Theme.accent
                            RotationAnimation on rotation {
                                from: 0
                                to: 360
                                duration: 800
                                loops: Animation.Infinite
                                running: root.mixcloud.feedLoading && !Theme.reduceMotion
                            }
                        }

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: root.mixcloud.sourceMode === "youtube"
                                ? "Loading YouTube Music..."
                                : (root.mixcloud.sourceMode === "mixcloud" ? "Loading Mixcloud shows..." : "Loading Mixcloud & YouTube Music...")
                            color: Theme.textSub
                            font.family: Theme.fontSans
                            font.pixelSize: 13
                        }
                    }
                }

                // Empty State (animated)
                Item {
                    anchors.fill: parent
                    opacity: (root.mixcloud.activeSection !== "settings" && root.activeListItems.length === 0 && !(root.isFeedSection && root.mixcloud.feedLoading)) ? 1.0 : 0.0
                    visible: opacity > 0.01
                    z: 2
                    Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

                    ColumnLayout {
                        anchors.centerIn: parent
                        width: Math.min(340, parent.width - 48)
                        spacing: 10

                        Rectangle {
                            Layout.alignment: Qt.AlignHCenter
                            width: 48
                            height: 48
                            radius: 14
                            color: Theme.surfaceRaised
                            border.width: 1
                            border.color: Theme.borderSubtle

                            SvgIcon {
                                anchors.centerIn: parent
                                sourceName: root.mixcloud.activeSection === "favorites" ? "star" : (root.mixcloud.activeSection === "recent" ? "clock" : "music")
                                iconSize: 20
                                color: Theme.textSub
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            horizontalAlignment: Text.AlignHCenter
                            text: {
                                const s = root.mixcloud.activeSection;
                                if (s === "queue") return "Queue is empty";
                                if (s === "favorites") return "No favorites yet";
                                if (s === "recent") return "No recently played tracks";
                                if (s === "search") return "No matching tracks found";
                                return "No tracks loaded";
                            }
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            text: {
                                const s = root.mixcloud.activeSection;
                                if (s === "queue") return "Play a track from Discover or paste a Mixcloud / YouTube Music URL to build your queue.";
                                if (s === "favorites") return "Star any track or DJ set to keep it ready here.";
                                if (s === "recent") return "Tracks you play will appear here automatically.";
                                return "Try another genre, source, search term, or paste a direct Mixcloud / YouTube Music link.";
                            }
                            color: Theme.textSub
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                        }

                        RowLayout {
                            Layout.alignment: Qt.AlignHCenter
                            spacing: 8

                            UI.Button {
                                visible: root.mixcloud.activeSection === "search"
                                    && (root.mixcloud.sourceMode === "mixcloud" || root.mixcloud.ytMode === "music")
                                text: "Search YouTube Videos"
                                iconName: "search"
                                variant: "primary"
                                onClicked: {
                                    if (root.mixcloud.sourceMode === "mixcloud") root.mixcloud.sourceMode = "both";
                                    root.mixcloud.ytMode = "video";
                                    root.mixcloud.scheduleSave();
                                    root.mixcloud.searchShows(root.mixcloud.searchQuery, false);
                                }
                            }

                            UI.Button {
                                visible: root.mixcloud.activeSection !== "discover"
                                text: "Browse Discover"
                                iconName: "sparkles"
                                active: root.mixcloud.activeSection !== "search"
                                    || (root.mixcloud.sourceMode !== "mixcloud" && root.mixcloud.ytMode !== "music")
                                onClicked: root.mixcloud.loadDiscover(root.mixcloud.activeGenre, root.mixcloud.sortMode, false)
                            }

                            UI.Button {
                                text: "Paste URL"
                                iconName: "link"
                                onClicked: root.openUrlModal()
                            }
                        }
                    }
                }

                // Grid View (reuseItems: true)
                GridView {
                    id: mixGrid
                    anchors.fill: parent
                    anchors.margins: 12
                    anchors.bottomMargin: 8
                    visible: root.mixcloud.activeSection !== "settings" && !root.isListView && root.activeListItems.length > 0
                    clip: true
                    reuseItems: true
                    boundsBehavior: Flickable.StopAtBounds
                    readonly property int cols: Math.max(2, Math.floor(width / 290))
                    cellWidth: Math.floor(width / cols)
                    cellHeight: 232
                    model: root.activeListItems

                    ScrollBar.vertical: StyledScrollBar {
                        policy: mixGrid.contentHeight > mixGrid.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
                    }

                    footer: Item {
                        width: mixGrid.width
                        height: (root.isFeedSection && root.mixcloud.hasMoreFeed) ? 48 : 4

                        UI.Button {
                            anchors.centerIn: parent
                            visible: root.isFeedSection && root.mixcloud.hasMoreFeed
                            text: root.mixcloud.feedLoadingMore ? "Loading..." : "Load More"
                            iconName: "refresh"
                            enabled: !root.mixcloud.feedLoadingMore
                            onClicked: root.mixcloud.loadMore()
                        }
                    }

                    delegate: Item {
                        id: gridCell
                        required property var modelData
                        required property int index
                        width: mixGrid.cellWidth
                        height: mixGrid.cellHeight

                        readonly property bool isCurrent: root.mixcloud.currentTrack !== null && root.mixcloud.currentTrack.key === modelData.key
                        readonly property bool isPlayingHere: isCurrent && root.mixcloud.isPlaying

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 5
                            radius: 12
                            clip: true
                            color: isCurrent
                                ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
                                : (gCardMouse.containsMouse ? Theme.cardHover : Theme.cardBg)
                            border.width: isCurrent ? 1.5 : 1
                            border.color: isCurrent
                                ? Theme.accent
                                : (gCardMouse.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.40) : Theme.borderSubtle)
                            scale: gCardMouse.pressed ? 0.96 : 1.0

                            Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                            Behavior on border.color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                            Behavior on scale { NumberAnimation { duration: 170; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                            MouseArea {
                                id: gCardMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                cursorShape: Qt.ArrowCursor
                                onClicked: (mouse) => {
                                    if (mouse.button === Qt.RightButton) {
                                        root.openTrackContextMenu(gridCell, mouse, modelData, index);
                                    } else if (isCurrent) {
                                        root.mixcloud.togglePlay();
                                    } else if (root.mixcloud.activeSection === "queue") {
                                        root.mixcloud.playQueueAt(index);
                                    } else {
                                        root.mixcloud.playTrack(modelData, null);
                                    }
                                }
                            }

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 9
                                spacing: 7

                                // Cover Artwork (r=8)
                                AdaptiveClipRect {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    radius: 8
                                    color: Theme.surfaceRaised
                                    border.width: 1
                                    border.color: Theme.borderSubtle

                                    Image {
                                        anchors.fill: parent
                                        source: modelData.artLarge || modelData.artSmall || ""
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                    }

                                    SvgIcon {
                                        anchors.centerIn: parent
                                        sourceName: "music"
                                        iconSize: 26
                                        color: Theme.textMuted
                                        visible: !(modelData.artLarge || modelData.artSmall)
                                    }

                                    // Hover / Playing Quick Actions (+ Queue / Remove + Play)
                                    Row {
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        anchors.margins: 8
                                        spacing: 6
                                        opacity: (gCardMouse.containsMouse || isCurrent) ? 1.0 : 0.0
                                        scale: (gCardMouse.containsMouse || isCurrent) ? 1.0 : 0.84

                                        Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                        Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                        Rectangle {
                                            width: 30
                                            height: 30
                                            radius: 8
                                            color: Qt.rgba(Theme.pillBg.r, Theme.pillBg.g, Theme.pillBg.b, 0.84)
                                            border.width: 1
                                            border.color: gAddMouse.containsMouse
                                                ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.55)
                                                : Theme.borderSubtle
                                            scale: gAddMouse.pressed ? 0.90 : 1.0

                                            Behavior on border.color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                            Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                            SvgIcon {
                                                anchors.centerIn: parent
                                                sourceName: root.mixcloud.activeSection === "queue" ? "minus" : "plus"
                                                iconSize: 13
                                                color: root.mixcloud.activeSection === "queue" ? Theme.dangerText : Theme.text
                                            }

                                            MouseArea {
                                                id: gAddMouse
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.ArrowCursor
                                                onClicked: {
                                                    if (root.mixcloud.activeSection === "queue") {
                                                        root.mixcloud.removeQueueAt(index);
                                                    } else {
                                                        root.mixcloud.enqueueTrack(modelData);
                                                    }
                                                }
                                            }
                                        }

                                        Rectangle {
                                            width: 32
                                            height: 32
                                            radius: 16
                                            color: Theme.accent
                                            scale: gPlayMouse.pressed ? 0.90 : 1.0

                                            Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                            SvgIcon {
                                                anchors.centerIn: parent
                                                sourceName: isPlayingHere ? "media-pause" : "media-play"
                                                iconSize: 15
                                                color: Theme.accentFg
                                            }

                                            MouseArea {
                                                id: gPlayMouse
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.ArrowCursor
                                                onClicked: {
                                                    if (isCurrent) {
                                                        root.mixcloud.togglePlay();
                                                    } else if (root.mixcloud.activeSection === "queue") {
                                                        root.mixcloud.playQueueAt(index);
                                                    } else {
                                                        root.mixcloud.playTrack(modelData, null);
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // Monochrome Source Chip (top-left in Both / Library views)
                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.top: parent.top
                                        anchors.margins: 7
                                        height: 18
                                        width: srcChipLbl.implicitWidth + 10
                                        radius: 5
                                        clip: true
                                        color: Qt.rgba(Theme.pillBg.r, Theme.pillBg.g, Theme.pillBg.b, 0.84)
                                        border.width: 1
                                        border.color: Theme.borderSubtle
                                        visible: root.showSourceBadges

                                        Text {
                                            id: srcChipLbl
                                            anchors.centerIn: parent
                                            text: root.sourceShortLabel(modelData)
                                            color: Theme.textSub
                                            font.family: Theme.fontMono
                                            font.pixelSize: 9
                                            font.weight: Font.Bold
                                        }
                                    }

                                    // Duration Mono Chip
                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.bottom: parent.bottom
                                        anchors.margins: 7
                                        height: 20
                                        width: durBadgeLbl.implicitWidth + 10
                                        radius: 6
                                        color: Qt.rgba(Theme.pillBg.r, Theme.pillBg.g, Theme.pillBg.b, 0.84)
                                        border.width: 1
                                        border.color: Theme.borderSubtle
                                        visible: modelData.duration > 0

                                        Text {
                                            id: durBadgeLbl
                                            anchors.centerIn: parent
                                            text: root.mixcloud.formatDuration(modelData.duration)
                                            color: Theme.text
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
                                            font.weight: Font.DemiBold
                                        }
                                    }
                                }

                                // Title
                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: modelData.name || "Untitled"
                                    color: isCurrent ? Theme.accent : Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                    Behavior on color { ColorAnimation { duration: 140 } }
                                }

                                // Creator + Plays
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: modelData.artist || "Unknown"
                                        color: djLinkMouse.containsMouse ? Theme.accent : Theme.textSub
                                        font.family: Theme.fontSans
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                        Behavior on color { ColorAnimation { duration: 120 } }

                                        MouseArea {
                                            id: djLinkMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.ArrowCursor
                                            onClicked: root.openCreatorSection(modelData.username, modelData.artist, root.mixcloud.trackSource(modelData))
                                        }
                                    }

                                    Text {
                                        visible: modelData.plays > 0
                                        text: root.mixcloud.formatCount(modelData.plays)
                                        color: Theme.textMuted
                                        font.family: Theme.fontMono
                                        font.pixelSize: 10
                                    }
                                }
                            }
                        }
                    }
                }

                // List View (reuseItems: true)
                ListView {
                    id: mixList
                    anchors.fill: parent
                    anchors.margins: 12
                    anchors.bottomMargin: 8
                    visible: root.mixcloud.activeSection !== "settings" && root.isListView && root.activeListItems.length > 0
                    clip: true
                    reuseItems: true
                    spacing: 6
                    boundsBehavior: Flickable.StopAtBounds
                    model: root.activeListItems

                    ScrollBar.vertical: StyledScrollBar {
                        policy: mixList.contentHeight > mixList.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
                    }

                    footer: Item {
                        width: mixList.width
                        height: (root.isFeedSection && root.mixcloud.hasMoreFeed) ? 48 : 4

                        UI.Button {
                            anchors.centerIn: parent
                            visible: root.isFeedSection && root.mixcloud.hasMoreFeed
                            text: root.mixcloud.feedLoadingMore ? "Loading..." : "Load More"
                            iconName: "refresh"
                            enabled: !root.mixcloud.feedLoadingMore
                            onClicked: root.mixcloud.loadMore()
                        }
                    }

                    delegate: Rectangle {
                        id: listRow
                        required property var modelData
                        required property int index
                        readonly property bool isCurrent: root.mixcloud.currentTrack !== null && root.mixcloud.currentTrack.key === modelData.key
                        readonly property bool isPlayingHere: isCurrent && root.mixcloud.isPlaying
                        readonly property bool isFav: root.mixcloud.isFavorite(modelData.key)

                        width: mixList.width - 6
                        height: 54
                        radius: 8
                        clip: true
                        color: isCurrent
                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
                            : (rowMouse.containsMouse ? Theme.cardHover : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.035))
                        border.width: 1
                        border.color: isCurrent
                            ? Theme.accent
                            : (rowMouse.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.35) : Theme.borderSubtle)
                        scale: rowMouse.pressed ? 0.98 : 1.0

                        Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        Behavior on border.color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                        MouseArea {
                            id: rowMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            cursorShape: Qt.ArrowCursor
                            onClicked: (mouse) => {
                                if (mouse.button === Qt.RightButton) {
                                    root.openTrackContextMenu(listRow, mouse, modelData, index);
                                } else if (isCurrent) {
                                    root.mixcloud.togglePlay();
                                } else if (root.mixcloud.activeSection === "queue") {
                                    root.mixcloud.playQueueAt(index);
                                } else {
                                    root.mixcloud.playTrack(modelData, null);
                                }
                            }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 10

                            AdaptiveClipRect {
                                width: 38
                                height: 38
                                radius: 7
                                color: Theme.surfaceRaised
                                border.width: 1
                                border.color: Theme.borderSubtle

                                Image {
                                    anchors.fill: parent
                                    source: modelData.artSmall || modelData.artLarge || ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                }

                                SvgIcon {
                                    anchors.centerIn: parent
                                    sourceName: isPlayingHere ? "media-pause" : (rowMouse.containsMouse || isCurrent ? "media-play" : "music")
                                    iconSize: 14
                                    color: isCurrent ? Theme.accent : Theme.text
                                    visible: !(modelData.artSmall || modelData.artLarge) || rowMouse.containsMouse || isCurrent
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: 2

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Rectangle {
                                        visible: root.showSourceBadges
                                        Layout.preferredHeight: 16
                                        Layout.preferredWidth: listSrcLbl.implicitWidth + 8
                                        Layout.alignment: Qt.AlignVCenter
                                        radius: 5
                                        clip: true
                                        color: Theme.surfaceRaised
                                        border.width: 1
                                        border.color: Theme.borderSubtle

                                        Text {
                                            id: listSrcLbl
                                            anchors.centerIn: parent
                                            text: root.sourceShortLabel(modelData)
                                            color: Theme.textSub
                                            font.family: Theme.fontMono
                                            font.pixelSize: 9
                                            font.weight: Font.Bold
                                        }
                                    }

                                    Rectangle {
                                        visible: Boolean(modelData.autoDj)
                                        Layout.preferredHeight: 16
                                        Layout.preferredWidth: autoDjBadgeLbl.implicitWidth + 10
                                        Layout.alignment: Qt.AlignVCenter
                                        radius: 5
                                        clip: true
                                        color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
                                        border.width: 1
                                        border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.35)

                                        Text {
                                            id: autoDjBadgeLbl
                                            anchors.centerIn: parent
                                            text: {
                                                let parts = ["Auto-DJ"];
                                                if (modelData.autoDjBpm && modelData.autoDjBpm > 0) parts.push(Math.round(modelData.autoDjBpm) + " BPM");
                                                if (modelData.autoDjKey && modelData.autoDjKey !== "") parts.push(modelData.autoDjKey);
                                                return parts.join(" · ");
                                            }
                                            color: Theme.accent
                                            font.family: Theme.fontMono
                                            font.pixelSize: 9
                                            font.weight: Font.Bold
                                        }
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: modelData.name || "Untitled"
                                        color: isCurrent ? Theme.accent : Theme.text
                                        font.family: Theme.fontSans
                                        font.pixelSize: 13
                                        font.weight: Font.Medium
                                        elide: Text.ElideRight
                                        Behavior on color { ColorAnimation { duration: 130 } }
                                    }
                                }

                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: {
                                        const tagsStr = (modelData.tags && modelData.tags.length > 0) ? (" • " + modelData.tags.slice(0, 2).join(", ")) : "";
                                        return (modelData.artist || "Unknown") + tagsStr;
                                    }
                                    color: Theme.textSub
                                    font.family: Theme.fontSans
                                    font.pixelSize: 11
                                    elide: Text.ElideRight
                                }
                            }

                            Text {
                                visible: modelData.plays > 0
                                text: root.mixcloud.formatCount(modelData.plays) + " plays"
                                color: Theme.textMuted
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                            }

                            Text {
                                text: root.mixcloud.formatDuration(modelData.duration)
                                color: Theme.textSub
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                            }

                            UI.Button {
                                iconName: isFav ? "media-heart-filled" : "media-heart"
                                iconSize: 13
                                subtle: !isFav
                                active: isFav
                                fixedWidth: 28
                                fixedHeight: 28
                                radius: 7
                                onClicked: root.mixcloud.toggleFavorite(modelData)
                            }

                            UI.Button {
                                iconName: root.mixcloud.activeSection === "queue" ? "minus" : "plus"
                                iconSize: 13
                                subtle: true
                                danger: root.mixcloud.activeSection === "queue"
                                fixedWidth: 28
                                fixedHeight: 28
                                radius: 7
                                onClicked: {
                                    if (root.mixcloud.activeSection === "queue") {
                                        root.mixcloud.removeQueueAt(index);
                                    } else {
                                        root.mixcloud.enqueueTrack(modelData);
                                    }
                                }
                            }
                        }
                    }
                }

                // Lazy-loaded Music Settings Page (Audio & EQ, Mix, Ducking, Playback, Data)
                Loader {
                    id: settingsLoader
                    anchors.fill: parent
                    active: root.mixcloud.activeSection === "settings" || root._settingsLoaded
                    opacity: root.mixcloud.activeSection === "settings" ? 1.0 : 0.0
                    visible: opacity > 0.01
                    z: 3
                    clip: true
                    Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    sourceComponent: Component {
                        MusicSettingsPage {
                            shellState: root.shellState
                            api: root.api
                            mixcloud: root.mixcloud
                            menuHost: root
                            selectMenu: ctxMenu
                        }
                    }
                }
            }

            // ============================================================
            // Docked Now-Playing Transport Bar (h: 68, Theme.surfaceRaised)
            // ============================================================
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 68
                color: Theme.surfaceRaised
                clip: true

                Rectangle {
                    anchors { left: parent.left; right: parent.right; top: parent.top }
                    height: 1
                    color: Theme.borderSubtle
                }

                // Edge-integrated Scrub Timeline (top of player bar)
                Item {
                    id: scrubWrap
                    anchors { left: parent.left; right: parent.right; top: parent.top }
                    height: 10
                    z: 4

                    property bool dragging: false
                    property real dragRatio: 0.0
                    readonly property real shownRatio: dragging ? dragRatio : root.mixcloud.progress
                    readonly property bool interactive: root.mixcloud.hasTrack && root.mixcloud.effectiveDuration > 0
                    readonly property bool expanded: interactive && (scrubMouse.containsMouse || dragging)

                    Rectangle {
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        height: scrubWrap.expanded ? 5 : 3
                        color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.12)
                        clip: true

                        Behavior on height { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                        Rectangle {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            color: Theme.accent
                            width: Math.max(0, Math.min(parent.width, parent.width * scrubWrap.shownRatio))
                        }
                    }

                    Rectangle {
                        id: scrubHandle
                        width: 10
                        height: 10
                        radius: 5
                        anchors.top: parent.top
                        anchors.topMargin: -2
                        x: Math.max(0, Math.min(parent.width - width, parent.width * scrubWrap.shownRatio - width / 2))
                        color: Theme.accent
                        border.width: 2
                        border.color: Theme.surfaceRaised
                        scale: scrubWrap.expanded ? (scrubMouse.pressed ? 1.18 : 1.0) : 0.01
                        opacity: scrubWrap.expanded ? 1.0 : 0.0

                        Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }
                        Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    }

                    MouseArea {
                        id: scrubMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: scrubWrap.interactive
                        cursorShape: Qt.ArrowCursor
                        onPressed: (mouse) => {
                            scrubWrap.dragging = true;
                            scrubWrap.dragRatio = Math.max(0, Math.min(1, mouse.x / Math.max(1, width)));
                        }
                        onPositionChanged: (mouse) => {
                            if (!pressed) return;
                            scrubWrap.dragRatio = Math.max(0, Math.min(1, mouse.x / Math.max(1, width)));
                        }
                        onReleased: {
                            if (scrubWrap.dragging) {
                                const target = scrubWrap.dragRatio;
                                scrubWrap.dragging = false;
                                root.mixcloud.seekFraction(target);
                            }
                        }
                        onCanceled: scrubWrap.dragging = false
                    }
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    anchors.topMargin: 6
                    anchors.bottomMargin: 4
                    spacing: 0

                    // Balanced 3-Zone Transport Controls Row
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 14

                        // Left: Artwork + Track Info + Live Ducking Indicator
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Layout.preferredWidth: 240
                            spacing: 10

                            AdaptiveClipRect {
                                width: 42
                                height: 42
                                radius: 9
                                color: Theme.cardBg
                                border.width: 1
                                border.color: root.mixcloud.isDucking
                                    ? Qt.rgba(Theme.info.r, Theme.info.g, Theme.info.b, 0.55)
                                    : Theme.borderSubtle
                                Behavior on border.color { ColorAnimation { duration: 220; easing.type: Easing.OutCubic } }

                                Image {
                                    anchors.fill: parent
                                    source: root.mixcloud.currentTrack ? (root.mixcloud.currentTrack.artSmall || root.mixcloud.currentTrack.artLarge) : ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    visible: root.mixcloud.currentTrack !== null && (root.mixcloud.currentTrack.artSmall || root.mixcloud.currentTrack.artLarge) !== ""
                                }

                                SvgIcon {
                                    anchors.centerIn: parent
                                    sourceName: "music"
                                    iconSize: 17
                                    color: Theme.textSub
                                    visible: !root.mixcloud.currentTrack || ((root.mixcloud.currentTrack.artSmall || root.mixcloud.currentTrack.artLarge) === "")
                                }
                            }

                            Item {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                height: nowCol.implicitHeight
                                scale: nowMouse.pressed ? 0.98 : 1.0
                                Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                ColumnLayout {
                                    id: nowCol
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    spacing: 2

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: root.mixcloud.currentTrack ? root.mixcloud.currentTrack.name : "Nothing Playing"
                                        color: Theme.text
                                        font.family: Theme.fontSans
                                        font.pixelSize: 13
                                        font.weight: Font.DemiBold
                                        elide: Text.ElideRight
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        Rectangle {
                                            visible: root.mixcloud.isDucking
                                            Layout.preferredHeight: 16
                                            Layout.preferredWidth: duckBadgeLbl.implicitWidth + 10
                                            Layout.alignment: Qt.AlignVCenter
                                            radius: 5
                                            color: Qt.rgba(Theme.info.r, Theme.info.g, Theme.info.b, 0.16)
                                            border.width: 1
                                            border.color: Qt.rgba(Theme.info.r, Theme.info.g, Theme.info.b, 0.42)
                                            clip: true

                                            Text {
                                                id: duckBadgeLbl
                                                anchors.centerIn: parent
                                                text: "Ducking"
                                                color: Theme.info
                                                font.family: Theme.fontMono
                                                font.pixelSize: 9
                                                font.weight: Font.Bold
                                            }
                                        }

                                        Rectangle {
                                            visible: root.mixcloud.isMixing
                                            Layout.preferredHeight: 16
                                            Layout.preferredWidth: mixBadgeLbl.implicitWidth + 10
                                            Layout.alignment: Qt.AlignVCenter
                                            radius: 5
                                            color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.16)
                                            border.width: 1
                                            border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45)
                                            clip: true
                                            scale: mixBadgeMouse.pressed ? 0.94 : 1.0
                                            Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                            Text {
                                                id: mixBadgeLbl
                                                anchors.centerIn: parent
                                                text: root.mixcloud.mixStage === "blending"
                                                    ? ("Mix " + Math.round(root.mixcloud.mixProgress * 100) + "%")
                                                    : (root.mixcloud.mixStage === "analyzing"
                                                        ? "Analyzing"
                                                        : (root.mixcloud.mixStage === "syncing"
                                                            ? "Syncing"
                                                            : (root.mixcloud.mixStage === "swapping" ? "Swapping" : "Cueing")))
                                                color: Theme.accent
                                                font.family: Theme.fontMono
                                                font.pixelSize: 9
                                                font.weight: Font.Bold
                                            }

                                            MouseArea {
                                                id: mixBadgeMouse
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.ArrowCursor
                                                onClicked: root.openSettingsSection("mix")
                                            }
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            text: {
                                                if (!root.mixcloud.currentTrack) return "Choose a track to start";
                                                if (root.mixcloud.playbackState === "resolving") return "Resolving stream...";
                                                if (root.mixcloud.playbackState === "buffering") return "Buffering audio...";
                                                if (root.mixcloud.playbackState === "error") return "Playback error • Retry";
                                                const srcLbl = root.sourceFullLabel(root.mixcloud.currentTrack);
                                                if (root.mixcloud.isDucking && root.mixcloud.duckSource !== "") {
                                                    return root.mixcloud.duckSource + " • " + (root.mixcloud.currentTrack.artist || srcLbl);
                                                }
                                                return root.mixcloud.currentTrack.artist || srcLbl;
                                            }
                                            color: root.mixcloud.playbackState === "error"
                                                ? Theme.dangerText
                                                : (root.mixcloud.isBusy ? Theme.accent : Theme.textSub)
                                            font.family: Theme.fontSans
                                            font.pixelSize: 11
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            visible: root.mixcloud.hasTrack && root.mixcloud.effectiveDuration > 0
                                            text: {
                                                const shownPos = scrubWrap.dragging
                                                    ? (scrubWrap.dragRatio * root.mixcloud.effectiveDuration)
                                                    : root.mixcloud.position;
                                                return root.mixcloud.formatDuration(shownPos) + " / " + root.mixcloud.formatDuration(root.mixcloud.effectiveDuration);
                                            }
                                            color: scrubWrap.dragging ? Theme.accent : Theme.textMuted
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
                                            Behavior on color { ColorAnimation { duration: 120 } }
                                        }
                                    }
                                }

                                MouseArea {
                                    id: nowMouse
                                    anchors.fill: parent
                                    enabled: root.mixcloud.hasTrack
                                    hoverEnabled: true
                                    cursorShape: Qt.ArrowCursor
                                    onClicked: root.openDetailModal(root.mixcloud.currentTrack)
                                }
                            }
                        }

                        // Center: Crisp Transport Cluster (Custom Media SVGs)
                        RowLayout {
                            Layout.alignment: Qt.AlignCenter
                            spacing: 6

                            UI.Button {
                                iconName: "media-shuffle"
                                iconSize: 14
                                subtle: !root.mixcloud.shuffle
                                active: root.mixcloud.shuffle
                                fixedWidth: 28
                                fixedHeight: 28
                                radius: 8
                                onClicked: root.mixcloud.toggleShuffle()
                            }

                            UI.Button {
                                iconName: "media-prev"
                                iconSize: 15
                                variant: "subtle"
                                fixedWidth: 30
                                fixedHeight: 30
                                radius: 9
                                enabled: root.mixcloud.hasTrack
                                onClicked: root.mixcloud.previous()
                            }

                            Item {
                                width: 36
                                height: 36

                                UI.Button {
                                    id: playBtn
                                    anchors.fill: parent
                                    iconName: root.mixcloud.isBusy ? "" : (root.mixcloud.isPlaying ? "media-pause" : "media-play")
                                    iconSize: 16
                                    variant: "primary"
                                    fixedWidth: 36
                                    fixedHeight: 36
                                    radius: 18
                                    onClicked: root.mixcloud.togglePlay()
                                }

                                SvgIcon {
                                    anchors.centerIn: parent
                                    visible: root.mixcloud.isBusy
                                    sourceName: "refresh"
                                    iconSize: 15
                                    color: Theme.accentFg
                                    scale: playBtn.scale
                                    RotationAnimation on rotation {
                                        from: 0
                                        to: 360
                                        duration: 720
                                        loops: Animation.Infinite
                                        running: root.mixcloud.isBusy && !Theme.reduceMotion
                                    }
                                }
                            }

                            UI.Button {
                                iconName: "media-next"
                                iconSize: 15
                                variant: "subtle"
                                fixedWidth: 30
                                fixedHeight: 30
                                radius: 9
                                enabled: root.mixcloud.queue.length > 0
                                onClicked: root.mixcloud.next()
                            }

                            UI.Button {
                                iconName: root.mixcloud.repeatMode === "one" ? "media-repeat-one" : "media-repeat"
                                iconSize: 14
                                subtle: root.mixcloud.repeatMode === "off"
                                active: root.mixcloud.repeatMode !== "off"
                                fixedWidth: 28
                                fixedHeight: 28
                                radius: 8
                                onClicked: root.mixcloud.cycleRepeat()
                            }

                            UI.Button {
                                iconName: "sparkles"
                                iconSize: 14
                                subtle: !root.mixcloud.autoDjEnabled
                                active: root.mixcloud.autoDjEnabled
                                fixedWidth: 28
                                fixedHeight: 28
                                radius: 8
                                onClicked: root.mixcloud.toggleAutoDj()
                            }
                        }

                        // Right: Favorite + Auto-Duck + Volume Cluster
                        RowLayout {
                            Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                            spacing: 6

                            UI.Button {
                                readonly property bool curFav: root.mixcloud.currentTrack !== null && root.mixcloud.isFavorite(root.mixcloud.currentTrack.key)
                                iconName: curFav ? "media-heart-filled" : "media-heart"
                                iconSize: 14
                                subtle: !curFav
                                active: curFav
                                enabled: root.mixcloud.hasTrack
                                fixedWidth: 28
                                fixedHeight: 28
                                radius: 8
                                onClicked: if (root.mixcloud.currentTrack) root.mixcloud.toggleFavorite(root.mixcloud.currentTrack)
                            }

                            // Compact Mix Now Trigger / Cancel Button
                            Rectangle {
                                id: mixBtn
                                readonly property bool canMix: root.mixcloud.isMixing || (root.mixcloud.hasTrack && root.mixcloud.peekNextQueueEntry() !== null)
                                width: 28
                                height: 28
                                radius: 8
                                clip: true
                                opacity: canMix ? 1.0 : 0.38
                                color: root.mixcloud.isMixing
                                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.20)
                                    : ((canMix && mixBtnMouse.containsMouse) ? Theme.cardHover : Theme.cardBg)
                                border.width: (root.mixcloud.isMixing || (canMix && mixBtnMouse.containsMouse)) ? 1 : 0
                                border.color: root.mixcloud.isMixing
                                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.55)
                                    : Theme.borderSubtle
                                scale: (canMix && mixBtnMouse.pressed) ? 0.93 : 1.0

                                Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                Behavior on color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                Behavior on border.color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                SvgIcon {
                                    anchors.centerIn: parent
                                    sourceName: "layers"
                                    iconSize: 14
                                    color: root.mixcloud.isMixing
                                        ? Theme.accent
                                        : ((mixBtn.canMix && mixBtnMouse.containsMouse) ? Theme.text : Theme.textSub)
                                    Behavior on color { ColorAnimation { duration: 160 } }
                                }

                                MouseArea {
                                    id: mixBtnMouse
                                    anchors.fill: parent
                                    enabled: mixBtn.canMix
                                    hoverEnabled: mixBtn.canMix
                                    cursorShape: Qt.ArrowCursor
                                    onClicked: {
                                        if (root.mixcloud.isMixing) root.mixcloud.cancelMix();
                                        else root.mixcloud.mixNow();
                                    }
                                }
                            }

                            // Auto-Ducking Toggle (highlights in Theme.info while actively ducking)
                            Rectangle {
                                id: duckBtn
                                width: 28
                                height: 28
                                radius: 8
                                clip: true
                                color: root.mixcloud.isDucking
                                    ? Qt.rgba(Theme.info.r, Theme.info.g, Theme.info.b, 0.20)
                                    : (root.mixcloud.autoDuckEnabled
                                        ? (duckBtnMouse.containsMouse ? Theme.cardHover : Theme.cardBg)
                                        : (duckBtnMouse.containsMouse ? Theme.cardBg : "transparent"))
                                border.width: (root.mixcloud.isDucking || root.mixcloud.autoDuckEnabled || duckBtnMouse.containsMouse) ? 1 : 0
                                border.color: root.mixcloud.isDucking
                                    ? Qt.rgba(Theme.info.r, Theme.info.g, Theme.info.b, 0.55)
                                    : (root.mixcloud.autoDuckEnabled ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.35) : Theme.borderSubtle)
                                scale: duckBtnMouse.pressed ? 0.93 : 1.0

                                Behavior on color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                Behavior on border.color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                SvgIcon {
                                    anchors.centerIn: parent
                                    sourceName: "media-duck"
                                    iconSize: 14
                                    color: root.mixcloud.isDucking
                                        ? Theme.info
                                        : (root.mixcloud.autoDuckEnabled ? Theme.accent : Theme.textMuted)
                                    Behavior on color { ColorAnimation { duration: 160 } }
                                }

                                MouseArea {
                                    id: duckBtnMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.ArrowCursor
                                    onClicked: root.mixcloud.toggleAutoDuck()
                                }
                            }

                            Rectangle {
                                width: 1
                                height: 16
                                color: Theme.borderSubtle
                            }

                            UI.Button {
                                iconName: (root.mixcloud.muted || root.mixcloud.volume === 0)
                                    ? "media-vol-mute"
                                    : (root.mixcloud.volume < 50 ? "media-vol-low" : "media-vol-high")
                                iconSize: 14
                                variant: "subtle"
                                fixedWidth: 28
                                fixedHeight: 28
                                radius: 8
                                onClicked: root.mixcloud.toggleMute()
                            }

                            // Slim Volume Slider (64px, h: 4 -> 6 on hover, handle 12x12)
                            Item {
                                id: volSlider
                                width: 64
                                height: 18

                                readonly property real volRatio: root.mixcloud.muted ? 0 : (root.mixcloud.volume / 100.0)
                                readonly property bool hovered: volMouse.containsMouse || volMouse.pressed

                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    height: volSlider.hovered ? 6 : 4
                                    radius: height / 2
                                    color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.14)
                                    clip: true

                                    Behavior on height { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.top: parent.top
                                        anchors.bottom: parent.bottom
                                        radius: parent.radius
                                        color: root.mixcloud.muted
                                            ? Theme.textMuted
                                            : (root.mixcloud.isDucking ? Theme.info : Theme.accent)
                                        width: volSlider.volRatio <= 0 ? 0 : Math.min(parent.width, volHandle.x + volHandle.width / 2)
                                        Behavior on color { ColorAnimation { duration: 220; easing.type: Easing.OutCubic } }
                                    }
                                }

                                Rectangle {
                                    id: volHandle
                                    width: 12
                                    height: 12
                                    radius: 6
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: Math.max(0, Math.min(parent.width - width, (parent.width - width) * volSlider.volRatio))
                                    color: root.mixcloud.isDucking ? Theme.info : Theme.accent
                                    border.width: 2
                                    border.color: Theme.surfaceRaised
                                    scale: volMouse.pressed ? 1.18 : (volMouse.containsMouse ? 1.0 : 0.78)
                                    Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }
                                    Behavior on color { ColorAnimation { duration: 220; easing.type: Easing.OutCubic } }
                                }

                                MouseArea {
                                    id: volMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.ArrowCursor
                                    function applyX(mx) {
                                        const pct = Math.round(Math.max(0, Math.min(1, mx / Math.max(1, width))) * 100);
                                        root.mixcloud.setVolume(pct);
                                    }
                                    onPressed: (m) => applyX(m.x)
                                    onPositionChanged: (m) => { if (pressed) applyX(m.x); }
                                }
                            }

                            Text {
                                Layout.preferredWidth: 30
                                horizontalAlignment: Text.AlignRight
                                text: root.mixcloud.muted ? "Mute" : (root.mixcloud.volume + "%")
                                color: root.mixcloud.isDucking ? Theme.info : Theme.textSub
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                                Behavior on color { ColorAnimation { duration: 220 } }
                            }
                        }
                    }
                }
            }
        }
    }

    // ============================================================
    // Root-Hoisted Modal 1: Paste Mixcloud URL (UI.Modal, z: 82)
    // ============================================================
    UI.Modal {
        id: urlModal
        z: 82
        open: root.urlModalOpen
        cardWidth: 440
        title: "Open Music URL"
        subtitle: "Paste a Mixcloud or YouTube Music link to stream or queue"
        errorText: root.urlModalError
        showFooter: false
        onClosed: root.closeUrlModal()

        UI.InputField {
            id: urlInput
            clearable: false
            surface: "pill"
            fieldHeight: 38
            radius: 10
            iconName: "link"
            fontFamily: Theme.fontMono
            fontSize: 12
            placeholder: "https://music.youtube.com/watch?v=... or mixcloud.com/..."
            onTextChanged: if (root.urlModalError !== "") root.urlModalError = ""
            onAccepted: root.submitUrlModal(true)
            onEscapePressed: root.closeUrlModal()
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Item { Layout.fillWidth: true }

            UI.Button {
                text: "Cancel"
                variant: "subtle"
                onClicked: root.closeUrlModal()
            }

            UI.Button {
                text: "Add to Queue"
                iconName: "plus"
                enabled: !root.urlModalBusy
                onClicked: root.submitUrlModal(false)
            }

            UI.Button {
                text: root.urlModalBusy ? "Resolving..." : "Play Now"
                iconName: "play"
                variant: "primary"
                enabled: !root.urlModalBusy
                onClicked: root.submitUrlModal(true)
            }
        }
    }

    // ============================================================
    // Root-Hoisted Modal 2: Mix Details (z: 82, r: 14)
    // ============================================================
    FocusScope {
        id: detailOverlay
        anchors.fill: parent
        z: 82
        visible: detailBackdrop.opacity > 0.01

        Keys.onEscapePressed: root.closeDetailModal()

        Rectangle {
            id: detailBackdrop
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.58)
            opacity: root.detailModalOpen ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

            MouseArea {
                anchors.fill: parent
                enabled: root.detailModalOpen
                hoverEnabled: true
                onClicked: root.closeDetailModal()
            }

            Rectangle {
                anchors.centerIn: parent
                width: Math.min(500, parent.width - 32)
                height: Math.min(440, parent.height - 32)
                radius: 14
                clip: true
                color: Theme.surfaceBg
                border.width: 1
                border.color: Theme.borderSubtle
                scale: root.detailModalOpen ? 1.0 : 0.94
                Behavior on scale { NumberAnimation { duration: 190; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                MouseArea {
                    anchors.fill: parent
                    onClicked: (m) => m.accepted = true
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 18
                    spacing: 12

                    // Header
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        AdaptiveClipRect {
                            width: 68
                            height: 68
                            radius: 10
                            color: Theme.surfaceRaised
                            border.width: 1
                            border.color: Theme.borderSubtle

                            Image {
                                anchors.fill: parent
                                source: root.detailTrack ? (root.detailTrack.artLarge || root.detailTrack.artSmall) : ""
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 4

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: root.detailTrack ? root.detailTrack.name : ""
                                color: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: 15
                                font.weight: Font.Bold
                                maximumLineCount: 2
                                wrapMode: Text.WordWrap
                                elide: Text.ElideRight
                            }

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: root.detailTrack ? ("by " + root.detailTrack.artist) : ""
                                color: detailDjMouse.containsMouse ? Theme.accent : Theme.textSub
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                elide: Text.ElideRight
                                Behavior on color { ColorAnimation { duration: 120 } }

                                MouseArea {
                                    id: detailDjMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.ArrowCursor
                                    onClicked: {
                                        const tr = root.detailTrack;
                                        root.closeDetailModal();
                                        if (tr && (tr.username || root.mixcloud.isYoutubeTrack(tr))) {
                                            root.openCreatorSection(tr.username, tr.artist, root.mixcloud.trackSource(tr));
                                        }
                                    }
                                }
                            }

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: {
                                    if (!root.detailTrack) return "";
                                    const parts = [
                                        root.sourceFullLabel(root.detailTrack),
                                        root.mixcloud.formatDuration(root.detailTrack.duration)
                                    ];
                                    if (root.detailTrack.plays > 0) {
                                        parts.push(root.mixcloud.formatCount(root.detailTrack.plays) + " plays");
                                    }
                                    if (root.detailTrack.favorites > 0) {
                                        parts.push(root.mixcloud.formatCount(root.detailTrack.favorites) + " favs");
                                    }
                                    return parts.join(" • ");
                                }
                                color: Theme.textMuted
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                                elide: Text.ElideRight
                            }
                        }

                        UI.Button {
                            Layout.alignment: Qt.AlignTop
                            iconName: "close"
                            iconSize: 12
                            variant: "subtle"
                            fixedWidth: 28
                            fixedHeight: 28
                            radius: 8
                            onClicked: root.closeDetailModal()
                        }
                    }

                    // Tags Flow
                    Flow {
                        Layout.fillWidth: true
                        spacing: 6
                        visible: root.detailTrack && root.detailTrack.tags && root.detailTrack.tags.length > 0

                        Repeater {
                            model: root.detailTrack ? (root.detailTrack.tags || []) : []
                            delegate: Rectangle {
                                required property string modelData
                                height: 22
                                width: tagLbl.implicitWidth + 14
                                radius: 11
                                color: Theme.surfaceRaised
                                border.width: 1
                                border.color: Theme.borderSubtle

                                Text {
                                    id: tagLbl
                                    anchors.centerIn: parent
                                    text: modelData
                                    color: Theme.textSub
                                    font.family: Theme.fontSans
                                    font.pixelSize: 10
                                }
                            }
                        }
                    }

                    // Description Body
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: 10
                        color: Theme.pillBg
                        border.width: 1
                        border.color: Theme.borderSubtle
                        clip: true

                        Flickable {
                            id: descFlick
                            anchors.fill: parent
                            anchors.margins: 12
                            contentWidth: width
                            contentHeight: descTxt.implicitHeight
                            boundsBehavior: Flickable.StopAtBounds
                            clip: true

                            ScrollBar.vertical: StyledScrollBar {
                                policy: descFlick.contentHeight > descFlick.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
                            }

                            Text {
                                id: descTxt
                                width: descFlick.width
                                wrapMode: Text.WordWrap
                                text: root.detailLoading
                                    ? "Loading show notes..."
                                    : (root.detailDescription !== "" ? root.detailDescription : "No show description provided by creator.")
                                color: root.detailDescription !== "" ? Theme.textSub : Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                            }
                        }
                    }

                    // Footer Actions
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        UI.Button {
                            text: root.detailLinkCopied ? "Copied!" : "Copy URL"
                            iconName: root.detailLinkCopied ? "check" : "link"
                            onClicked: {
                                if (root.detailTrack) {
                                    root.api.copyToClipboard(root.detailTrack.url);
                                    root.detailLinkCopied = true;
                                    copyResetTimer.restart();
                                }
                            }
                        }

                        UI.Button {
                            text: "Browser"
                            iconName: "external-link"
                            onClicked: if (root.detailTrack) Quickshell.execDetached(["xdg-open", root.detailTrack.url])
                        }

                        Item { Layout.fillWidth: true }

                        UI.Button {
                            text: "Queue"
                            iconName: "plus"
                            onClicked: {
                                if (root.detailTrack) root.mixcloud.enqueueTrack(root.detailTrack);
                            }
                        }

                        UI.Button {
                            text: "Play"
                            iconName: "play"
                            variant: "primary"
                            onClicked: {
                                const tr = root.detailTrack;
                                root.closeDetailModal();
                                if (tr) root.mixcloud.playTrack(tr, null);
                            }
                        }
                    }
                }
            }
        }
    }

    // ============================================================
    // Root-Hoisted Smart Search Suggestions Popover (z: 80, r: 12)
    // ============================================================
    MouseArea {
        anchors.fill: parent
        z: 79
        visible: root.showSuggestPopover
        onClicked: {
            root.suggestOpen = false;
            root.suggestIndex = -1;
            root.forceActiveFocus();
        }
    }

    Rectangle {
        id: suggestPopover
        z: 80
        x: 12
        y: root.suggestAnchorY
        width: Math.max(240, searchBoxRect.width + 40)
        height: Math.min(280, suggestCol.implicitHeight + 12)
        radius: 12
        clip: true
        color: Theme.surfaceBg
        border.width: 1
        border.color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.16)
        opacity: root.showSuggestPopover ? 1.0 : 0.0
        scale: root.showSuggestPopover ? 1.0 : 0.96
        transformOrigin: Item.TopLeft
        visible: opacity > 0.01

        Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }
        Behavior on height { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

        Flickable {
            anchors.fill: parent
            anchors.margins: 6
            contentWidth: width
            contentHeight: suggestCol.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            ColumnLayout {
                id: suggestCol
                width: parent.width
                spacing: 2

                Repeater {
                    model: root.smartSuggestEntries
                    delegate: Rectangle {
                        required property var modelData
                        required property int index
                        readonly property bool isHl: root.suggestIndex === index || sItemMouse.containsMouse
                        Layout.fillWidth: true
                        height: modelData.kind === "local" ? 38 : 30
                        radius: 8
                        clip: true
                        color: isHl ? Theme.cardHover : "transparent"
                        scale: sItemMouse.pressed ? 0.98 : 1.0

                        Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
                        Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                        MouseArea {
                            id: sItemMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.ArrowCursor
                            onClicked: root.executeSuggestEntry(modelData)
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 9
                            anchors.rightMargin: 7
                            spacing: 8

                            SvgIcon {
                                sourceName: modelData.kind === "local" ? "play" : (modelData.kind === "history" ? "clock" : "search")
                                iconSize: 12
                                color: modelData.kind === "local" ? Theme.accent : Theme.textMuted
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: 0

                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: modelData.label || ""
                                    color: isHl ? Theme.text : Theme.textSub
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    font.weight: modelData.kind === "local" ? Font.DemiBold : Font.Normal
                                    elide: Text.ElideRight
                                }

                                Text {
                                    visible: modelData.kind === "local" && (modelData.sub || "") !== ""
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: (modelData.sub || "") + " • Library"
                                    color: Theme.textMuted
                                    font.family: Theme.fontSans
                                    font.pixelSize: 10
                                    elide: Text.ElideRight
                                }
                            }

                            Rectangle {
                                visible: modelData.kind === "history"
                                width: 20
                                height: 20
                                radius: 6
                                color: delHistMouse.containsMouse ? Theme.surfaceRaised : "transparent"
                                scale: delHistMouse.pressed ? 0.90 : 1.0
                                Behavior on color { ColorAnimation { duration: 120 } }
                                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }

                                SvgIcon {
                                    anchors.centerIn: parent
                                    sourceName: "close"
                                    iconSize: 10
                                    color: Theme.textMuted
                                }

                                MouseArea {
                                    id: delHistMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.ArrowCursor
                                    onClicked: (m) => {
                                        m.accepted = true;
                                        root.mixcloud.removeSearchHistory(modelData.query);
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Root-Hoisted ContextMenu (z: 90)
    ContextMenu {
        id: ctxMenu
        onClosed: root.forceActiveFocus()
    }
}
