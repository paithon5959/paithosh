import QtQuick
import QtQuick.Layouts
import qs
import qs.components
import qs.components.common
import qs.components.ui as UI

FocusScope {
    id: root

    required property var shellState
    required property var api
    required property var moduleService
    required property string moduleDir

    implicitWidth: 920
    implicitHeight: 626

    // "active" | "completed" | "tracked" | "history" | "settings"
    property string currentPage: "active"
    property bool addModalOpen: false
    property string addModalError: ""
    property int addModalConnections: 8
    property string downloadDirDraft: ""
    property string socks5ProxyDraft: ""

    readonly property bool addModalIsTorrent: Boolean(moduleService && moduleService.isTorrentInput(urlInput.text))

    readonly property var vpnInterfaceOptions: {
        const opts = [{ value: "", label: "Disabled (Any Interface)" }];
        const list = (moduleService && moduleService.availableInterfaces) ? moduleService.availableInterfaces : [];
        for (let i = 0; i < list.length; ++i) {
            opts.push({ value: String(list[i]), label: String(list[i]) });
        }
        return opts;
    }

    function _torrentSecuritySummary() {
        if (!moduleService) return "Outbound-only";
        const parts = [];
        if (moduleService.torrentOutboundOnly) parts.push("Outbound-only");
        if (moduleService.torrentVpnInterface !== "") parts.push("VPN: " + moduleService.torrentVpnInterface);
        if (moduleService.torrentSocks5Proxy !== "") parts.push("SOCKS5");
        if (moduleService.torrentStopSeeding) parts.push("Auto-stop seeding");
        return parts.join(" • ");
    }

    readonly property var allItems: {
        if (moduleService) void moduleService.revision;
        return (moduleService && moduleService.items) ? moduleService.items : [];
    }

    readonly property var itemsById: {
        const list = allItems;
        const map = {};
        for (let i = 0; i < list.length; ++i) {
            const it = list[i];
            if (it && it.id !== undefined) map[String(it.id)] = it;
        }
        return map;
    }

    readonly property int activeSectionCount: {
        const list = allItems;
        let c = 0;
        for (let i = 0; i < list.length; ++i) {
            const it = list[i];
            if (it && (it.status === "downloading" || it.status === "queued" || it.status === "paused")) c++;
        }
        return c;
    }
    readonly property int completedSectionCount: {
        const list = allItems;
        let c = 0;
        for (let i = 0; i < list.length; ++i) {
            const it = list[i];
            if (it && it.status === "completed") c++;
        }
        return c;
    }
    readonly property int trackedSectionCount: {
        const list = allItems;
        let c = 0;
        for (let i = 0; i < list.length; ++i) {
            const it = list[i];
            if (it && it.source === "external") c++;
        }
        return c;
    }
    readonly property int historySectionCount: allItems.length

    function _countSection(sec) {
        if (sec === "active") return activeSectionCount;
        if (sec === "completed") return completedSectionCount;
        if (sec === "tracked") return trackedSectionCount;
        if (sec === "history") return historySectionCount;
        return 0;
    }

    readonly property var filteredItems: {
        const list = allItems;
        const sec = root.currentPage;
        const q = String(sidebar.searchQuery || "").trim().toLowerCase();
        return list.filter(function(it) {
            if (!it) return false;
            if (sec === "active" && !(it.status === "downloading" || it.status === "queued" || it.status === "paused")) return false;
            if (sec === "completed" && it.status !== "completed") return false;
            if (sec === "tracked" && it.source !== "external") return false;
            if (q !== "") {
                const hay = (String(it.filename || "") + " " + String(it.url || "") + " " + String(it.sourceHint || "")).toLowerCase();
                if (hay.indexOf(q) === -1) return false;
            }
            return true;
        });
    }

    // Persistent keyed ID model so progress ticks update delegates in-place without destroying/recreating cards
    ListModel {
        id: visibleIdsModel
    }

    function _syncVisibleIds() {
        const list = root.filteredItems || [];
        const n = list.length;
        let same = (visibleIdsModel.count === n);
        if (same) {
            for (let i = 0; i < n; ++i) {
                if (visibleIdsModel.get(i).itemId !== String(list[i].id)) {
                    same = false;
                    break;
                }
            }
        }
        if (same) return;

        // Diff in-place to preserve surviving delegates & running progress animations
        const want = [];
        for (let i = 0; i < n; ++i) want.push(String(list[i].id));

        // Remove items no longer in filtered list
        const wantSet = {};
        for (let i = 0; i < want.length; ++i) wantSet[want[i]] = true;
        for (let i = visibleIdsModel.count - 1; i >= 0; --i) {
            if (!wantSet[visibleIdsModel.get(i).itemId]) {
                visibleIdsModel.remove(i, 1);
            }
        }

        // Insert/move into target order
        for (let i = 0; i < want.length; ++i) {
            const id = want[i];
            if (i < visibleIdsModel.count && visibleIdsModel.get(i).itemId === id) {
                continue;
            }
            let found = -1;
            for (let j = i + 1; j < visibleIdsModel.count; ++j) {
                if (visibleIdsModel.get(j).itemId === id) {
                    found = j;
                    break;
                }
            }
            if (found >= 0) {
                visibleIdsModel.move(found, i, 1);
            } else {
                visibleIdsModel.insert(i, { itemId: id });
            }
        }
    }

    onFilteredItemsChanged: _syncVisibleIds()

    readonly property string pageTitle: {
        if (currentPage === "active") return "Active Downloads";
        if (currentPage === "completed") return "Completed";
        if (currentPage === "tracked") return "Tracked External";
        if (currentPage === "history") return "All History";
        return "Settings";
    }

    function _parentDir(filePath) {
        const p = String(filePath || "");
        const idx = p.lastIndexOf("/");
        return idx > 0 ? p.slice(0, idx) : (moduleService ? moduleService.downloadDir : "");
    }

    function _formatTime(ms) {
        if (!ms) return "";
        const d = new Date(Number(ms));
        if (isNaN(d.getTime())) return "";
        const hh = d.getHours() < 10 ? ("0" + d.getHours()) : String(d.getHours());
        const mm = d.getMinutes() < 10 ? ("0" + d.getMinutes()) : String(d.getMinutes());
        return hh + ":" + mm;
    }

    function _itemIcon(it) {
        if (!it) return "file";
        if (it.status === "failed") return "alert-triangle";
        if (it.status === "completed") return it.source === "external" ? "globe" : "check";
        if (it.source === "external") return "globe";
        return "download";
    }

    function _itemMeta(it) {
        if (!it || !moduleService) return "";
        const parts = [];
        const dl = moduleService.formatBytes(it.downloadedBytes || 0);
        if (it.totalBytes && Number(it.totalBytes) > 0) {
            if (it.status === "completed") {
                parts.push(moduleService.formatBytes(it.totalBytes));
            } else {
                parts.push(dl + " / " + moduleService.formatBytes(it.totalBytes));
            }
        } else {
            parts.push(dl);
        }

        if (it.status === "downloading") {
            if (it.speedBps > 0) parts.push(moduleService.formatSpeed(it.speedBps));
            else if (it.source === "external") parts.push("Downloading");
            if (it.etaSeconds !== null && it.etaSeconds !== undefined) parts.push(moduleService.formatEta(it.etaSeconds) + " left");
            if (it.kind === "torrent") {
                parts.push((it.peersConnected || 0) + " peers");
                if (it.uploadBps > 0) parts.push("↑ " + moduleService.formatSpeed(it.uploadBps));
            } else if (it.supportsRange && it.maxConnections > 1) {
                parts.push((it.activeConnections || 0) + "/" + it.maxConnections + " sec");
            }
        } else if (it.status === "paused") {
            parts.push("Paused");
        } else if (it.status === "queued") {
            parts.push("Queued");
        } else if (it.status === "failed") {
            parts.push(it.error ? String(it.error) : "Failed");
        } else if (it.status === "cancelled") {
            parts.push("Cancelled");
        }

        if (it.source === "external") {
            if (it.status === "downloading") {
                if (it.sourceHint) parts.push(it.sourceHint);
            } else {
                parts.push(it.sourceHint ? ("Browser • " + it.sourceHint) : "Browser");
                if (it.status === "completed" && it.completedAt) parts.push(_formatTime(it.completedAt));
            }
        } else if (it.status === "completed" && it.completedAt) {
            parts.push(_formatTime(it.completedAt));
        }

        return parts.join(" • ");
    }

    function openAddModal(prefillUrl) {
        addModalError = "";
        addModalConnections = moduleService ? moduleService.maxConnections : 8;
        urlInput.text = prefillUrl ? String(prefillUrl) : "";
        nameInput.text = "";
        addModalOpen = true;
        Qt.callLater(function() { urlInput.forceFocus(); });
    }

    function submitAddModal() {
        const rawUrl = String(urlInput.text || "").trim();
        const isHttp = /^https?:\/\/\S+$/i.test(rawUrl);
        const isBt = Boolean(moduleService && moduleService.isTorrentInput(rawUrl));
        if (!isHttp && !isBt) {
            addModalError = "Enter a valid HTTP/HTTPS URL, magnet link, or .torrent path.";
            addModal.shake();
            return;
        }
        if (moduleService) {
            moduleService.addDownload(rawUrl, String(nameInput.text || "").trim(), addModalConnections);
        }
        addModalOpen = false;
        currentPage = "active";
    }

    onCurrentPageChanged: {
        contentFlick.contentY = 0;
        if (currentPage === "settings" && moduleService) {
            downloadDirDraft = moduleService.downloadDir;
            socks5ProxyDraft = moduleService.torrentSocks5Proxy;
        }
    }

    Keys.onEscapePressed: function(event) {
        if (addModalOpen) {
            addModalOpen = false;
            event.accepted = true;
        } else {
            event.accepted = false;
        }
    }

    Component.onCompleted: {
        _syncVisibleIds();
        if (moduleService) {
            downloadDirDraft = moduleService.downloadDir;
        }
        if (api) {
            api.on("module:downloads:open", "downloads-view", function(params) {
                if (!params || typeof params !== "object") return;
                if (params.section) root.currentPage = String(params.section);
                if (params.openAddModal) root.openAddModal(params.url || "");
            });
        }
    }

    Component.onDestruction: {
        if (api) {
            api.off("module:downloads:open", "downloads-view");
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        UI.Sidebar {
            id: sidebar
            compact: true
            currentKey: root.currentPage
            searchable: true
            searchPlaceholder: "Search downloads"
            navItems: [
                { key: "active", label: "Active", badge: String(root.activeSectionCount) },
                { key: "completed", label: "Completed", badge: String(root.completedSectionCount) },
                { key: "tracked", label: "Tracked", badge: String(root.trackedSectionCount) },
                { key: "history", label: "All History", badge: String(root.historySectionCount) },
                { key: "settings", label: "Settings" }
            ]
            onItemClicked: function(it) {
                root.currentPage = it.key;
            }
            header: [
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
                            sourceName: "download"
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
                            text: "Downloads"
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: "Queue • Tracked"
                            color: Theme.textSub
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                    }
                }
            ]
            footer: ColumnLayout {
                Layout.fillWidth: true
                spacing: 8

                UI.Button {
                    Layout.fillWidth: true
                    fillWidth: true
                    variant: "primary"
                    iconName: "plus"
                    text: "New Download"
                    onClicked: root.openAddModal("")
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    SvgIcon {
                        sourceName: (moduleService && moduleService.buildingBackend) ? "refresh" : "download"
                        iconSize: 13
                        color: Theme.textMuted
                    }
                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        elide: Text.ElideRight
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        color: Theme.textMuted
                        text: {
                            if (!moduleService) return "Unavailable";
                            if (moduleService.buildingBackend) return "Preparing engine...";
                            if (moduleService.activeCount > 0) {
                                const spd = moduleService.formatSpeed(moduleService.globalSpeedBps);
                                return moduleService.globalEtaSeconds >= 0
                                    ? (spd + " • " + moduleService.formatEta(moduleService.globalEtaSeconds))
                                    : spd;
                            }
                            return moduleService.daemonReady ? "Engine ready" : "Starting engine...";
                        }
                    }
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: Theme.surfaceBg
            clip: true

            ColumnLayout {
                anchors.fill: parent
                anchors.leftMargin: 20
                anchors.rightMargin: 16
                anchors.topMargin: 14
                anchors.bottomMargin: 14
                spacing: Theme.sectionSpacing

                // Top Page Heading + Contextual Actions
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.controlSpacing

                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        elide: Text.ElideRight
                        text: root.pageTitle
                        font.family: Theme.fontSans
                        font.pixelSize: 20
                        font.weight: Font.Bold
                        color: Theme.text
                    }

                    Text {
                        visible: Boolean(moduleService && moduleService.activeCount > 0 && root.currentPage !== "settings")
                        text: {
                            if (!moduleService) return "";
                            let s = moduleService.activeCount + " active • " + moduleService.formatSpeed(moduleService.globalSpeedBps);
                            if (moduleService.globalEtaSeconds >= 0) {
                                s += " • ~" + moduleService.formatEta(moduleService.globalEtaSeconds) + " left";
                            }
                            return s;
                        }
                        font.family: Theme.fontMono
                        font.pixelSize: 11
                        color: Theme.textSub
                    }

                    UI.Button {
                        visible: root.currentPage === "active" && root._countSection("active") > 0
                        variant: "secondary"
                        iconName: "pause"
                        text: "Pause All"
                        onClicked: if (moduleService) moduleService.pauseAll()
                    }

                    UI.Button {
                        visible: root.currentPage === "active" && root._countSection("active") > 0
                        variant: "secondary"
                        iconName: "play"
                        text: "Resume All"
                        onClicked: if (moduleService) moduleService.resumeAll()
                    }

                    UI.Button {
                        visible: (root.currentPage === "completed" || root.currentPage === "history") && root._countSection("completed") > 0
                        variant: "subtle"
                        iconName: "trash"
                        text: "Clear History"
                        onClicked: {
                            if (!api || !moduleService) return;
                            api.confirm({
                                title: "Clear Download History",
                                body: "Removes finished entries from history. Downloaded files on disk are kept.",
                                confirmText: "Clear History",
                                danger: false,
                                onConfirm: function() { moduleService.clearHistory(); }
                            });
                        }
                    }
                }

                // Animated Clipboard Quick-Capture Banner (Zero Dead Animations)
                Rectangle {
                    id: clipBanner
                    readonly property bool hasCandidate: Boolean(moduleService && moduleService.clipboardCandidateUrl !== "" && root.currentPage !== "settings")
                    Layout.fillWidth: true
                    Layout.preferredHeight: hasCandidate ? 52 : 0
                    opacity: hasCandidate ? 1.0 : 0.0
                    visible: opacity > 0.01
                    clip: true
                    radius: Theme.radiusCard
                    color: Theme.cardBg
                    border.width: 1
                    border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.38)

                    Behavior on Layout.preferredHeight {
                        NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
                    }
                    Behavior on opacity {
                        NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 10

                        Rectangle {
                            width: 30; height: 30; radius: Theme.radiusControl
                            color: Theme.surfaceRaised
                            SvgIcon { anchors.centerIn: parent; sourceName: "clipboard"; iconSize: 15; color: Theme.accent }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 1

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                elide: Text.ElideRight
                                text: "Download link detected in clipboard"
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                color: Theme.text
                            }
                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                elide: Text.ElideMiddle
                                text: moduleService ? moduleService.clipboardCandidateUrl : ""
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                                color: Theme.textSub
                            }
                        }

                        UI.Button {
                            variant: "primary"
                            iconName: "download"
                            text: "Accelerate"
                            onClicked: if (moduleService) moduleService.acceptClipboardCandidate()
                        }

                        UI.Button {
                            variant: "subtle"
                            text: "Dismiss"
                            onClicked: if (moduleService) moduleService.dismissClipboardCandidate()
                        }
                    }
                }

                // Error Banner (animated, zero dead snap)
                Rectangle {
                    readonly property bool hasErr: Boolean(moduleService && moduleService.lastError !== "")
                    Layout.fillWidth: true
                    Layout.preferredHeight: hasErr ? 40 : 0
                    opacity: hasErr ? 1.0 : 0.0
                    visible: opacity > 0.01
                    clip: true
                    radius: Theme.radiusControl
                    color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.12)
                    border.width: 1
                    border.color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.38)

                    Behavior on Layout.preferredHeight {
                        NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
                    }
                    Behavior on opacity {
                        NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 10
                        spacing: 8

                        SvgIcon { sourceName: "alert-triangle"; iconSize: 14; color: Theme.dangerText }
                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            elide: Text.ElideRight
                            text: moduleService ? moduleService.lastError : ""
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            color: Theme.dangerText
                        }
                        UI.Button {
                            variant: "subtle"
                            text: "Dismiss"
                            onClicked: if (moduleService) moduleService.lastError = ""
                        }
                    }
                }

                // Main Scrollable Workspace
                Flickable {
                    id: contentFlick
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    contentWidth: width
                    contentHeight: root.currentPage === "settings" ? (settingsCol.implicitHeight + 20) : (listCol.implicitHeight + 20)
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true

                    // List View (Active / Completed / Tracked / All History)
                    ColumnLayout {
                        id: listCol
                        width: parent.width
                        spacing: 8
                        visible: root.currentPage !== "settings"

                        // Empty State
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 170
                            visible: root.filteredItems.length === 0
                            radius: Theme.radiusCard
                            color: Theme.cardBg
                            border.width: 1
                            border.color: Theme.borderSubtle
                            clip: true

                            ColumnLayout {
                                anchors.centerIn: parent
                                spacing: 10

                                Rectangle {
                                    Layout.alignment: Qt.AlignHCenter
                                    width: 40; height: 40; radius: 10
                                    color: Theme.surfaceRaised
                                    SvgIcon {
                                        anchors.centerIn: parent
                                        sourceName: root.currentPage === "tracked" ? "globe" : "download"
                                        iconSize: 18
                                        color: Theme.textSub
                                    }
                                }

                                Text {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: root.currentPage === "active"
                                        ? "No active downloads"
                                        : (root.currentPage === "tracked" ? "No tracked browser downloads yet" : "No downloads in this view")
                                    font.family: Theme.fontSans
                                    font.pixelSize: 14
                                    font.weight: Font.DemiBold
                                    color: Theme.text
                                }

                                Text {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: root.currentPage === "tracked"
                                        ? "Files downloaded by browsers into your Downloads folder appear here automatically."
                                        : "Add a URL to accelerate with multi-section dynamic work-stealing."
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    color: Theme.textSub
                                }

                                UI.Button {
                                    Layout.alignment: Qt.AlignHCenter
                                    visible: root.currentPage !== "tracked"
                                    variant: "secondary"
                                    iconName: "plus"
                                    text: "Add Download URL"
                                    onClicked: root.openAddModal("")
                                }
                            }
                        }

                        // Download Cards (keyed ListModel prevents delegate teardown/flicker on progress ticks)
                        Repeater {
                            model: visibleIdsModel

                            delegate: Rectangle {
                                id: dlCard
                                required property string itemId
                                readonly property var item: root.itemsById[itemId] || null
                                readonly property bool isActive: Boolean(item && (item.status === "downloading" || item.status === "paused" || item.status === "queued"))
                                readonly property bool hasSections: Boolean(item && item.sections && item.sections.length > 0 && item.totalBytes > 0)
                                readonly property real pct: (item && item.totalBytes > 0)
                                    ? Math.max(0, Math.min(1, Number(item.downloadedBytes || 0) / Number(item.totalBytes)))
                                    : 0

                                Layout.fillWidth: true
                                Layout.preferredHeight: cardInner.implicitHeight + 22
                                radius: Theme.radiusCard
                                color: cardMouse.containsMouse ? Theme.cardHover : Theme.cardBg
                                border.width: 1
                                border.color: (item && item.status === "failed")
                                    ? Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.42)
                                    : (cardMouse.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.36) : Theme.borderSubtle)
                                scale: cardMouse.pressed ? 0.985 : 1.0
                                clip: true

                                Behavior on color { ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                                Behavior on border.color { ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                                Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                MouseArea {
                                    id: cardMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onDoubleClicked: {
                                        if (api && dlCard.item && dlCard.item.path) {
                                            api.openFiles(root._parentDir(dlCard.item.path), dlCard.item.path);
                                        }
                                    }
                                }

                                ColumnLayout {
                                    id: cardInner
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.margins: 12
                                    spacing: 8

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 10

                                        Rectangle {
                                            width: 34; height: 34; radius: Theme.radiusControl
                                            color: Theme.surfaceRaised
                                            SvgIcon {
                                                anchors.centerIn: parent
                                                sourceName: root._itemIcon(dlCard.item)
                                                iconSize: 16
                                                color: (dlCard.item && dlCard.item.status === "failed")
                                                    ? Theme.dangerText
                                                    : (dlCard.item && dlCard.item.status === "downloading" ? Theme.accent : Theme.textSub)
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            spacing: 2

                                            Text {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                elide: Text.ElideMiddle
                                                text: dlCard.item ? String(dlCard.item.filename || "download") : ""
                                                font.family: Theme.fontSans
                                                font.pixelSize: 13
                                                font.weight: Font.DemiBold
                                                color: Theme.text
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                elide: Text.ElideRight
                                                text: root._itemMeta(dlCard.item)
                                                font.family: Theme.fontMono
                                                font.pixelSize: 11
                                                color: (dlCard.item && dlCard.item.status === "failed") ? Theme.dangerText : Theme.textSub
                                            }
                                        }

                                        // Percentage + ETA readout for active downloads
                                        ColumnLayout {
                                            visible: dlCard.isActive && dlCard.item && Number(dlCard.item.totalBytes || 0) > 0
                                            spacing: 1

                                            Text {
                                                Layout.alignment: Qt.AlignRight
                                                text: Math.round(dlCard.pct * 100) + "%"
                                                font.family: Theme.fontMono
                                                font.pixelSize: 12
                                                font.weight: Font.DemiBold
                                                color: Theme.text
                                            }

                                            Text {
                                                readonly property bool hasEta: Boolean(
                                                    dlCard.item
                                                    && dlCard.item.status === "downloading"
                                                    && dlCard.item.etaSeconds !== null
                                                    && dlCard.item.etaSeconds !== undefined
                                                )
                                                visible: hasEta
                                                Layout.alignment: Qt.AlignRight
                                                text: hasEta && moduleService ? (moduleService.formatEta(dlCard.item.etaSeconds) + " left") : ""
                                                font.family: Theme.fontMono
                                                font.pixelSize: 10
                                                color: Theme.textMuted
                                            }
                                        }

                                        // Row Action Controls
                                        RowLayout {
                                            spacing: 4

                                            UI.Button {
                                                visible: Boolean(dlCard.item && dlCard.item.source === "managed" && (dlCard.item.status === "downloading" || dlCard.item.status === "queued"))
                                                variant: "secondary"
                                                iconName: "pause"
                                                text: "Pause"
                                                onClicked: if (moduleService) moduleService.pauseDownload(dlCard.item.id)
                                            }

                                            UI.Button {
                                                visible: Boolean(dlCard.item && dlCard.item.source === "managed" && (dlCard.item.status === "paused" || dlCard.item.status === "failed"))
                                                variant: "primary"
                                                iconName: dlCard.item && dlCard.item.status === "failed" ? "refresh" : "play"
                                                text: dlCard.item && dlCard.item.status === "failed" ? "Retry" : "Resume"
                                                onClicked: if (moduleService) moduleService.resumeDownload(dlCard.item.id)
                                            }

                                            UI.Button {
                                                visible: Boolean(dlCard.item && dlCard.item.status === "completed")
                                                variant: "secondary"
                                                iconName: "folder"
                                                text: "Files"
                                                onClicked: {
                                                    if (api && dlCard.item && dlCard.item.path) {
                                                        api.openFiles(root._parentDir(dlCard.item.path), dlCard.item.path);
                                                    }
                                                }
                                            }

                                            UI.Button {
                                                visible: Boolean(dlCard.item && dlCard.item.url && dlCard.item.url !== "")
                                                variant: "subtle"
                                                iconName: "link"
                                                onClicked: {
                                                    if (api && dlCard.item) {
                                                        api.copyToClipboard(dlCard.item.url, "Download URL copied");
                                                    }
                                                }
                                            }

                                            UI.Button {
                                                variant: "subtle"
                                                iconName: "trash"
                                                onClicked: {
                                                    if (!api || !moduleService || !dlCard.item) return;
                                                    const id = dlCard.item.id;
                                                    const fname = dlCard.item.filename;
                                                    if (dlCard.item.status === "completed") {
                                                        api.confirm({
                                                            title: "Remove Download",
                                                            body: "Remove \"" + fname + "\" from history? File on disk will be preserved.",
                                                            confirmText: "Remove",
                                                            danger: false,
                                                            onConfirm: function() { moduleService.removeDownload(id, false); }
                                                        });
                                                    } else {
                                                        moduleService.removeDownload(id, true);
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // Multi-Section Live Chunk Bar (visualizes dynamic work-stealing ranges)
                                    Rectangle {
                                        visible: dlCard.isActive && dlCard.hasSections
                                        Layout.fillWidth: true
                                        height: 6
                                        radius: 3
                                        color: Theme.surfaceRaised
                                        clip: true

                                        Canvas {
                                            id: chunkCanvas
                                            anchors.fill: parent
                                            property var sectionsData: dlCard.item ? dlCard.item.sections : []
                                            property real totalData: dlCard.item ? Number(dlCard.item.totalBytes || 0) : 0
                                            property bool pausedState: Boolean(dlCard.item && dlCard.item.status === "paused")
                                            property color fillColor: pausedState ? Theme.textMuted : Theme.accent

                                            onSectionsDataChanged: if (dlCard.isActive && dlCard.hasSections) requestPaint()
                                            onTotalDataChanged: if (dlCard.isActive && dlCard.hasSections) requestPaint()
                                            onFillColorChanged: if (dlCard.isActive && dlCard.hasSections) requestPaint()
                                            onWidthChanged: if (dlCard.isActive && dlCard.hasSections) requestPaint()

                                            onPaint: {
                                                const ctx = getContext("2d");
                                                ctx.clearRect(0, 0, width, height);
                                                if (!sectionsData || totalData <= 0 || width <= 0) return;
                                                ctx.fillStyle = fillColor;
                                                for (let i = 0; i < sectionsData.length; ++i) {
                                                    const s = sectionsData[i];
                                                    if (!s) continue;
                                                    const st = Number(s.start || 0);
                                                    const cur = Number(s.current || st);
                                                    if (cur <= st) continue;
                                                    const x = (st / totalData) * width;
                                                    const w = Math.max(1.5, ((cur - st) / totalData) * width);
                                                    ctx.fillRect(x, 0, Math.min(w, width - x), height);
                                                }
                                            }
                                        }
                                    }

                                    // Standard UI.ProgressBar fallback for single-stream / external / torrent downloads
                                    UI.ProgressBar {
                                        visible: dlCard.isActive && !dlCard.hasSections
                                        Layout.fillWidth: true
                                        value: dlCard.pct
                                        indeterminate: !dlCard.item || !dlCard.item.totalBytes || Number(dlCard.item.totalBytes) <= 0
                                        tone: (dlCard.item && dlCard.item.status === "paused") ? "info" : "accent"
                                        trackColor: Theme.surfaceRaised
                                    }

                                    // Torrent security notice (executable warning or VPN kill-switch)
                                    Rectangle {
                                        readonly property bool hasWarn: Boolean(dlCard.item && dlCard.item.securityWarning && dlCard.item.securityWarning !== "")
                                        visible: hasWarn
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: hasWarn ? 28 : 0
                                        radius: 6
                                        color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.12)
                                        border.width: 1
                                        border.color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.36)
                                        clip: true

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 8
                                            anchors.rightMargin: 8
                                            spacing: 6

                                            SvgIcon { sourceName: "alert-triangle"; iconSize: 12; color: Theme.warn }
                                            Text {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                elide: Text.ElideRight
                                                text: dlCard.item ? String(dlCard.item.securityWarning || "") : ""
                                                font.family: Theme.fontSans
                                                font.pixelSize: 11
                                                color: Theme.warn
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Settings View (Presets-First + SettingGroup + Collapsed AdvancedSection)
                    ColumnLayout {
                        id: settingsCol
                        width: parent.width
                        spacing: Theme.sectionSpacing
                        visible: root.currentPage === "settings"

                        UI.SectionLabel { text: "Download Profile" }

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 3
                            rowSpacing: 8
                            columnSpacing: 8

                            UI.LargeButton {
                                Layout.fillWidth: true
                                iconName: "sliders"
                                title: "Balanced"
                                subtitle: "8 sections • 3 concurrent"
                                active: Boolean(moduleService && moduleService.preset === "balanced")
                                onClicked: if (moduleService) moduleService.applyPreset("balanced")
                            }

                            UI.LargeButton {
                                Layout.fillWidth: true
                                iconName: "download"
                                title: "Turbo"
                                subtitle: "16 sections • 5 concurrent"
                                active: Boolean(moduleService && moduleService.preset === "turbo")
                                onClicked: if (moduleService) moduleService.applyPreset("turbo")
                            }

                            UI.LargeButton {
                                Layout.fillWidth: true
                                iconName: "clock"
                                title: "Eco"
                                subtitle: "4 sections • 5 MB/s cap"
                                active: Boolean(moduleService && moduleService.preset === "eco")
                                onClicked: if (moduleService) moduleService.applyPreset("eco")
                            }
                        }

                        UI.SectionLabel { text: "Tracking & Storage" }

                        UI.SettingGroup {
                            UI.SettingRow {
                                showDivider: false
                                iconName: "folder"
                                title: "Download Folder"
                                subtitle: "Destination for accelerated downloads and browser tracking"

                                UI.InputField {
                                    Layout.preferredWidth: 230
                                    text: root.downloadDirDraft
                                    placeholder: "~/Downloads"
                                    onTextChanged: root.downloadDirDraft = text
                                    onAccepted: {
                                        if (moduleService) moduleService.updateConfig({ downloadDir: root.downloadDirDraft });
                                    }
                                }
                                UI.Button {
                                    variant: "secondary"
                                    text: "Save"
                                    onClicked: {
                                        if (moduleService) moduleService.updateConfig({ downloadDir: root.downloadDirDraft });
                                    }
                                }
                            }

                            UI.SettingRow {
                                iconName: "globe"
                                title: "Track Browser Downloads"
                                subtitle: "Watch Downloads folder for browser and external file transfers"
                                UI.Toggle {
                                    checked: Boolean(moduleService && moduleService.trackExternal)
                                    onToggled: function(val) {
                                        if (moduleService) moduleService.updateConfig({ trackExternal: val });
                                    }
                                }
                            }

                            UI.SettingRow {
                                iconName: "clipboard"
                                title: "Clipboard Link Detection"
                                subtitle: "Offer 1-click acceleration when copying direct download links"
                                UI.Toggle {
                                    checked: Boolean(moduleService && moduleService.clipboardMonitor)
                                    onToggled: function(val) {
                                        if (moduleService) moduleService.updateConfig({ clipboardMonitor: val });
                                    }
                                }
                            }

                            UI.SettingRow {
                                iconName: "check"
                                title: "Completion Alerts"
                                subtitle: "Play tactile chime and notification when downloads finish"
                                UI.Toggle {
                                    checked: Boolean(moduleService && moduleService.notifyOnComplete)
                                    onToggled: function(val) {
                                        if (moduleService) moduleService.updateConfig({ notifyOnComplete: val });
                                    }
                                }
                            }
                        }

                        UI.SectionLabel { text: "Torrent Security" }

                        UI.SettingGroup {
                            UI.SettingRow {
                                showDivider: false
                                iconName: "globe"
                                title: "VPN Interface Kill-Switch"
                                subtitle: "Bind torrent sockets to a VPN interface and pause immediately if it drops"
                                UI.Dropdown {
                                    options: root.vpnInterfaceOptions
                                    currentValue: moduleService ? moduleService.torrentVpnInterface : ""
                                    onSelected: function(val) {
                                        if (moduleService) moduleService.updateConfig({ torrentVpnInterface: String(val || "") });
                                    }
                                }
                            }

                            UI.SettingRow {
                                iconName: "sliders"
                                title: "Outbound-Only Hardening"
                                subtitle: "Disable incoming listening ports, UPnP, and LAN peer discovery"
                                UI.Toggle {
                                    checked: Boolean(moduleService && moduleService.torrentOutboundOnly)
                                    onToggled: function(val) {
                                        if (moduleService) moduleService.updateConfig({ torrentOutboundOnly: val });
                                    }
                                }
                            }

                            UI.SettingRow {
                                iconName: "check"
                                title: "Stop Seeding on Complete"
                                subtitle: "Immediately halt upload and disconnect swarm when 100% verified"
                                UI.Toggle {
                                    checked: Boolean(moduleService && moduleService.torrentStopSeeding)
                                    onToggled: function(val) {
                                        if (moduleService) moduleService.updateConfig({ torrentStopSeeding: val });
                                    }
                                }
                            }
                        }

                        UI.AdvancedSection {
                            subtitle: "Connections, concurrency, chunk split, SOCKS5 proxy & upload cap"

                            UI.SettingRow {
                                showDivider: false
                                iconName: "sliders"
                                title: "Max Connections per Download"
                                subtitle: "Parallel sections with automatic work-stealing"
                                UI.Slider {
                                    from: 1; to: 16; stepSize: 1; unit: " sec"
                                    value: moduleService ? moduleService.maxConnections : 8
                                    onMoved: function(v) {
                                        if (moduleService) moduleService.updateConfig({ preset: "custom", maxConnections: Math.round(v) });
                                    }
                                }
                            }

                            UI.SettingRow {
                                iconName: "download"
                                title: "Max Concurrent Downloads"
                                subtitle: "Simultaneous active downloads in queue"
                                UI.Slider {
                                    from: 1; to: 8; stepSize: 1; unit: ""
                                    value: moduleService ? moduleService.maxConcurrent : 3
                                    onMoved: function(v) {
                                        if (moduleService) moduleService.updateConfig({ preset: "custom", maxConcurrent: Math.round(v) });
                                    }
                                }
                            }

                            UI.SettingRow {
                                iconName: "file"
                                title: "Minimum Split Size"
                                subtitle: "Smallest chunk eligible for dynamic work-stealing"
                                UI.Slider {
                                    from: 512; to: 8192; stepSize: 512; unit: " KB"
                                    value: moduleService ? Math.round(moduleService.minSplitBytes / 1024) : 1024
                                    onMoved: function(v) {
                                        if (moduleService) moduleService.updateConfig({ preset: "custom", minSplitBytes: Math.round(v) * 1024 });
                                    }
                                }
                            }

                            UI.SettingRow {
                                iconName: "clock"
                                title: "Global Speed Limit"
                                subtitle: "0 MB/s disables throttling"
                                UI.Slider {
                                    from: 0; to: 100; stepSize: 1; unit: " MB/s"
                                    value: moduleService ? Math.round(moduleService.speedLimitKbps / 1024) : 0
                                    onMoved: function(v) {
                                        if (moduleService) moduleService.updateConfig({ preset: "custom", speedLimitKbps: Math.round(v) * 1024 });
                                    }
                                }
                            }

                            UI.SettingRow {
                                iconName: "globe"
                                title: "Torrent SOCKS5 Proxy"
                                subtitle: "Optional socks5h://127.0.0.1:9050 for Tor or VPN proxy routing"
                                UI.InputField {
                                    Layout.preferredWidth: 210
                                    text: root.socks5ProxyDraft
                                    placeholder: "socks5h://127.0.0.1:9050"
                                    onTextChanged: root.socks5ProxyDraft = text
                                    onAccepted: {
                                        if (moduleService) moduleService.updateConfig({ torrentSocks5Proxy: root.socks5ProxyDraft });
                                    }
                                }
                                UI.Button {
                                    variant: "secondary"
                                    text: "Save"
                                    onClicked: {
                                        if (moduleService) moduleService.updateConfig({ torrentSocks5Proxy: root.socks5ProxyDraft });
                                    }
                                }
                            }

                            UI.SettingRow {
                                iconName: "sliders"
                                title: "Torrent Upload Cap"
                                subtitle: "Maximum upload bandwidth while downloading (0 = unlimited)"
                                UI.Slider {
                                    from: 0; to: 2048; stepSize: 64; unit: " KB/s"
                                    value: moduleService ? moduleService.torrentUploadLimitKbps : 128
                                    onMoved: function(v) {
                                        if (moduleService) moduleService.updateConfig({ torrentUploadLimitKbps: Math.round(v) });
                                    }
                                }
                            }

                            UI.SettingRow {
                                iconName: "link"
                                title: "Enable DHT"
                                subtitle: "Required for trackerless magnet links"
                                UI.Toggle {
                                    checked: Boolean(moduleService && moduleService.torrentEnableDht)
                                    onToggled: function(val) {
                                        if (moduleService) moduleService.updateConfig({ torrentEnableDht: val });
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Root-Hoisted Add Download Modal (NEVER inside Flickable or right pane)
    UI.Modal {
        id: addModal
        open: root.addModalOpen
        title: "New Download"
        subtitle: root.addModalIsTorrent
            ? ("Secure BitTorrent • " + root._torrentSecuritySummary())
            : "Accelerate HTTP/HTTPS URLs, magnet links, or .torrent files."
        confirmText: "Start Download"
        errorText: root.addModalError
        onClosed: {
            root.addModalOpen = false;
            root.addModalError = "";
        }
        onConfirmed: root.submitAddModal()

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 10

            UI.InputField {
                id: urlInput
                Layout.fillWidth: true
                surface: "pill"
                iconName: "link"
                placeholder: "https://..., magnet:?xt=urn:btih:..., or /path/file.torrent"
                onAccepted: root.submitAddModal()
                onEscapePressed: root.addModalOpen = false
                onTextChanged: if (root.addModalError !== "") root.addModalError = ""
            }

            UI.InputField {
                id: nameInput
                Layout.fillWidth: true
                surface: "pill"
                iconName: "file"
                placeholder: "Custom filename (optional)"
                onAccepted: root.submitAddModal()
                onEscapePressed: root.addModalOpen = false
            }

            RowLayout {
                visible: !root.addModalIsTorrent
                Layout.fillWidth: true
                spacing: 8

                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    elide: Text.ElideRight
                    text: "Sections"
                    font.family: Theme.fontSans
                    font.pixelSize: 12
                    color: Theme.textSub
                }

                UI.Slider {
                    from: 1; to: 16; stepSize: 1; unit: " sec"
                    value: root.addModalConnections
                    onMoved: function(v) { root.addModalConnections = Math.round(v); }
                }
            }
        }
    }
}
