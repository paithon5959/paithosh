import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Widgets
import ".."
import "common"
import "ui" as UI
import "../services"

FocusScope {
    id: root
    required property var shellState

    implicitWidth: 900
    implicitHeight: 580

    // "modules" | "discover" | "installed" | "executable"
    property string activeSection: "modules"
    property string sourceFilter: "all" // "all" | "modules" | "flatpak" | "system" | "local"
    property string discoverCategory: "all" // "all" | "Utilities" | "Media" | "Productivity" | "Network" | "Modules"
    property int spotlightIndex: 0
    property string searchQuery: ""
    property bool inspectorOpen: false
    property var inspectorItem: null

    readonly property var spotlightItems: {
        const list = SoftwareService.featuredItems || [];
        return list.filter(function(item) {
            return item && item.source !== "modules";
        }).slice(0, 3);
    }

    readonly property var activeSpotlight: {
        if (spotlightItems.length === 0) return null;
        const idx = ((spotlightIndex % spotlightItems.length) + spotlightItems.length) % spotlightItems.length;
        return spotlightItems[idx];
    }

    readonly property var filteredFeatured: {
        const list = SoftwareService.featuredItems || [];
        const cat = discoverCategory;
        if (cat === "all") return list;
        if (cat === "Modules") {
            return list.filter(function(item) { return item && item.source === "modules"; });
        }
        const low = cat.toLowerCase();
        return list.filter(function(item) {
            if (!item) return false;
            const c = String(item.category || "").toLowerCase();
            return c.indexOf(low) !== -1;
        });
    }

    function openInspector(item) {
        if (!item) return;
        inspectorItem = item;
        inspectorOpen = true;
        SoftwareService.fetchDetails(item);
    }

    function closeInspector() {
        inspectorOpen = false;
        SoftwareService.clearDetails();
    }

    function countInstalledBySource(src) {
        const list = SoftwareService.installedItems || [];
        if (src === "all") return list.length;
        let n = 0;
        for (let i = 0; i < list.length; ++i) {
            if (list[i] && list[i].source === src) n++;
        }
        return n;
    }

    // Root-hoisted confirmation modal state (z: 82, r: 14)
    property bool modalOpen: false
    property string modalKind: "" // "install" | "deps" | "remove"
    property var modalItem: null
    property bool modalDetailsOpen: false
    property bool modalPurgeData: false

    readonly property int installedModuleCount: ModuleService.installedModules ? ModuleService.installedModules.length : 0
    readonly property int totalModuleCount: ModuleService.catalog ? ModuleService.catalog.length : 0

    readonly property var filteredModules: {
        void ModuleService.revision;
        const list = ModuleService.catalog || [];
        const q = searchQuery.trim().toLowerCase();
        if (q === "") return list;
        return list.filter(function(m) {
            if (!m) return false;
            const hay = (m.id + " " + m.name + " " + (m.description || "") + " " + (m.keywords || "")).toLowerCase();
            return hay.indexOf(q) !== -1;
        });
    }

    readonly property var filteredInstalled: {
        const list = SoftwareService.installedItems || [];
        const src = sourceFilter;
        const q = searchQuery.trim().toLowerCase();
        return list.filter(function(item) {
            if (!item) return false;
            if (src !== "all" && item.source !== src) return false;
            if (q === "") return true;
            const hay = (item.id + " " + item.name + " " + (item.summary || "") + " " + (item.origin || "")).toLowerCase();
            return hay.indexOf(q) !== -1;
        });
    }

    readonly property var filteredLocalApps: {
        const list = SoftwareService.localApps || [];
        const q = searchQuery.trim().toLowerCase();
        if (q === "") return list;
        return list.filter(function(item) {
            if (!item) return false;
            const hay = (item.id + " " + item.name + " " + (item.fileName || "") + " " + (item.summary || "")).toLowerCase();
            return hay.indexOf(q) !== -1;
        });
    }

    readonly property string sectionTitle: {
        if (activeSection === "discover") return "Discover";
        if (activeSection === "installed") return "Installed";
        if (activeSection === "executable") return "Make App Executable";
        return "Paithosh Modules";
    }

    readonly property string sectionSubtitle: {
        if (activeSection === "discover") {
            if (SoftwareService.searching) return "Searching across sources...";
            if (searchQuery.trim() !== "") return SoftwareService.searchResults.length + " results";
            if (SoftwareService.loadingFeatured) return "Loading featured apps...";
            return "Popular apps across " + (sourceFilter === "all" ? "all sources" : sourceDisplayName(sourceFilter));
        }
        if (activeSection === "installed") {
            if (SoftwareService.loadingInstalled && SoftwareService.installedItems.length === 0) return "Loading installed apps...";
            return filteredInstalled.length + (filteredInstalled.length === 1 ? " installed item" : " installed items");
        }
        if (activeSection === "executable") {
            const count = SoftwareService.localApps ? SoftwareService.localApps.length : 0;
            return count + (count === 1 ? " local app registered" : " local apps registered");
        }
        return installedModuleCount + " of " + totalModuleCount + " installed";
    }

    function sourceDisplayName(src) {
        if (src === "modules") return "Paithosh";
        if (src === "flatpak") return "Flatpak";
        if (src === "local") return "Local App";
        return "System";
    }

    function formatBytes(bytes) {
        const b = Number(bytes || 0);
        if (b <= 0) return "";
        if (b < 1024) return b + " B";
        if (b < 1024 * 1024) return (b / 1024).toFixed(1) + " KB";
        return (b / (1024 * 1024)).toFixed(1) + " MB";
    }

    function iconForItem(item) {
        if (!item) return "layers";
        if (item.source === "modules") return item.icon || "layers";
        if (item.source === "flatpak") return "grid";
        return "settings";
    }

    function formatMissingDepsText(mod) {
        if (!mod || !Array.isArray(mod.deps)) return "";
        const labels = [];
        for (let i = 0; i < mod.deps.length; ++i) {
            const d = mod.deps[i];
            if (d && d.required && !d.satisfied) labels.push(d.label || d.id);
        }
        if (labels.length === 0) return "";
        return "Needs " + labels.join(" • ");
    }

    function requestInstallModule(mod) {
        _cancelPendingFocusModal();
        if (!mod || SoftwareService.isBusy) return;
        if (Array.isArray(mod.missingPackages) && mod.missingPackages.length > 0) {
            modalItem = mod;
            modalKind = "deps";
            modalDetailsOpen = false;
            modalPurgeData = false;
            modalOpen = true;
            return;
        }
        SoftwareService.installItem("modules", mod.id, {}, null);
    }

    function requestInstallGeneric(item) {
        if (!item || SoftwareService.isBusy) return;
        if (item.source === "modules") {
            const mod = ModuleService.getCatalogModule(item.id) || item;
            requestInstallModule(mod);
            return;
        }
        SoftwareService.installItem(item.source, item.id, { origin: item.origin || "" }, null);
    }

    function requestInstallCard(item) {
        if (!item || SoftwareService.isBusy) return;
        if (item.installed) {
            if (item.source === "modules") ModuleApi.openModule(item.id, null);
            else requestRemoveItem(item.source, item);
            return;
        }
        if (item.source === "modules") {
            const mod = ModuleService.getCatalogModule(item.id) || item;
            requestInstallModule(mod);
            return;
        }
        modalItem = item;
        modalKind = "install";
        modalDetailsOpen = false;
        modalPurgeData = false;
        modalOpen = true;
    }

    readonly property var modalModuleEntry: (modalItem && modalItem.source === "modules")
        ? (ModuleService.getModule(modalItem.id) || ModuleService.getCatalogModule(modalItem.id) || modalItem)
        : null
    readonly property var modalRemovablePackages: (modalModuleEntry && Array.isArray(modalModuleEntry.removablePackages))
        ? modalModuleEntry.removablePackages
        : []
    readonly property var modalRemovableDeps: {
        if (!modalModuleEntry || !Array.isArray(modalModuleEntry.deps) || modalRemovablePackages.length === 0) return [];
        const pkgSet = {};
        for (let i = 0; i < modalRemovablePackages.length; ++i) pkgSet[modalRemovablePackages[i]] = true;
        const out = [];
        for (let i = 0; i < modalModuleEntry.deps.length; ++i) {
            const d = modalModuleEntry.deps[i];
            if (!d || !d.required || !d.satisfied) continue;
            const toks = String(d.resolvedPkg || "").trim().split(/\s+/);
            if (toks.some(function(t) { return Boolean(pkgSet[t]); })) out.push(d);
        }
        return out;
    }
    readonly property bool modalHasRemovableDeps: modalKind === "remove" && modalItem !== null && modalItem.source === "modules" && modalRemovablePackages.length > 0

    function requestRemoveItem(source, item) {
        _cancelPendingFocusModal();
        if (!item || SoftwareService.isBusy) return;
        modalItem = Object.assign({ source: source }, item);
        modalKind = "remove";
        modalDetailsOpen = false;
        modalPurgeData = false;
        modalOpen = true;
    }

    function confirmRemoveModule(removeDeps) {
        if (!modalItem || SoftwareService.isBusy) return;
        const item = modalItem;
        const purge = modalPurgeData;
        modalOpen = false;
        SoftwareService.removeItem("modules", item.id, { purgeData: purge, removeDeps: Boolean(removeDeps) }, null);
    }

    property string highlightedModuleId: ""
    property int _lastHandledFocusToken: 0
    property var _pendingFocusReq: null
    property bool _pendingRevealToModal: false
    property string _pendingModalModuleId: ""
    property int _pendingModalToken: 0
    property bool _clearingFilterForFocus: false

    function _cancelPendingFocusModal() {
        revealModalTimer.stop();
        _pendingRevealToModal = false;
        _pendingModalModuleId = "";
        _pendingModalToken = 0;
    }

    function _scrollToModule(moduleId) {
        if (!modulesPageLoader.item || typeof modulesPageLoader.item.itemYForModule !== "function") return;
        const relY = modulesPageLoader.item.itemYForModule(moduleId);
        if (relY < 0) return;
        const loaderTop = modulesPageLoader.y;
        const maxScroll = Math.max(0, contentFlick.contentHeight - contentFlick.height);
        const targetY = Math.max(0, Math.min(maxScroll, loaderTop + relY - 24));
        focusScrollAnim.stop();
        if (Theme.reduceMotion) {
            contentFlick.contentY = targetY;
        } else {
            focusScrollAnim.from = contentFlick.contentY;
            focusScrollAnim.to = targetY;
            focusScrollAnim.restart();
        }
    }

    function _applyFocusRequest(req) {
        if (!req) return;
        const id = String(req.id || "").trim();
        const intent = String(req.intent || "browse");
        const token = Number(req.token || 0);
        if (id === "") return;

        const mod = ModuleService.getCatalogModule(id);
        if (!mod) {
            highlightedModuleId = "";
            SoftwareService.lastMessage = "";
            SoftwareService.lastError = "Module '" + id + "' is unavailable.";
            return;
        }

        if (searchQuery.trim() !== "") {
            const visible = filteredModules.some(function(m) { return m && m.id === id; });
            if (!visible) {
                _clearingFilterForFocus = true;
                searchInput.text = "";
                searchQuery = "";
                _clearingFilterForFocus = false;
            }
        }

        highlightedModuleId = id;
        Qt.callLater(function() { root._scrollToModule(id); });

        if (intent !== "install") return;
        if (mod.installed || ModuleService.isInstalled(id)) return;

        if (modalOpen || SoftwareService.isBusy || SoftwareService.authPromptOpen) {
            SoftwareService.lastError = "";
            SoftwareService.lastMessage = SoftwareService.isBusy
                ? "Installer is busy. Finish the current task first."
                : ("Close the open dialog before installing " + (mod.name || id) + ".");
            return;
        }

        _pendingRevealToModal = true;
        _pendingModalModuleId = id;
        _pendingModalToken = token;
        revealModalTimer.interval = Theme.reduceMotion ? 16 : Math.min(260, Theme.smoothMs);
        revealModalTimer.restart();
    }

    function handleFocusRequest(req) {
        if (!req) return;
        const token = Number(req.token || 0);
        const id = String(req.id || "").trim();
        if (id === "" || (token > 0 && token <= _lastHandledFocusToken)) return;
        if (token > 0) _lastHandledFocusToken = token;
        _cancelPendingFocusModal();
        _pendingFocusReq = null;

        if (id === "__section:executable") {
            highlightedModuleId = "";
            activeSection = "executable";
            return;
        }
        activeSection = "modules";
        if (ModuleService.loading) {
            _pendingFocusReq = { id: id, intent: String(req.intent || "browse"), token: token };
            return;
        }
        _applyFocusRequest({ id: id, intent: String(req.intent || "browse"), token: token });
    }

    function confirmModal() {
        if (!modalItem || SoftwareService.isBusy) return;
        const item = modalItem;
        const kind = modalKind;
        const purge = modalPurgeData;
        modalOpen = false;
        if (kind === "deps") {
            SoftwareService.installItem("modules", item.id, { needsPriv: true }, null);
        } else if (kind === "install") {
            if (item.source === "modules") {
                SoftwareService.installItem("modules", item.id, {}, null);
            } else {
                SoftwareService.installItem(item.source || "flatpak", item.id, { origin: item.origin || "" }, null);
            }
        } else if (kind === "remove") {
            SoftwareService.removeItem(item.source || "modules", item.id, { purgeData: purge }, null);
        }
    }

    function closeModal() {
        modalOpen = false;
    }

    function refreshCurrent() {
        SoftwareService.refreshInfo();
        ModuleService.refresh(null);
        if (activeSection === "installed") {
            SoftwareService.refreshInstalled("all");
        } else if (activeSection === "executable") {
            SoftwareService.refreshLocalApps();
        } else if (activeSection === "discover") {
            if (searchQuery.trim() !== "") {
                SoftwareService.search(searchQuery, sourceFilter, 32);
            } else {
                SoftwareService.refreshFeatured(sourceFilter, SoftwareService.discoverSort, 18);
            }
        }
    }

    function vtestPreviewRemoveModal(moduleId, open, showDetails) {
        if (!open) {
            closeModal();
            return;
        }
        const targetId = String(moduleId || "chess");
        const mod = ModuleService.getModule(targetId) || ModuleService.getCatalogModule(targetId) || {
            id: targetId,
            name: "Chess",
            version: "1.2.1",
            deps: [{ id: "stockfish", label: "Stockfish Chess Engine", required: true, satisfied: true, resolvedPkg: "stockfish" }],
            removablePackages: ["stockfish"]
        };
        const previewMod = Object.assign({ source: "modules" }, mod);
        if (!Array.isArray(previewMod.removablePackages) || previewMod.removablePackages.length === 0) {
            previewMod.deps = [{ id: "stockfish", label: "Stockfish Chess Engine", required: true, satisfied: true, resolvedPkg: "stockfish" }];
            previewMod.removablePackages = ["stockfish"];
        }
        modalItem = previewMod;
        modalKind = "remove";
        modalDetailsOpen = Boolean(showDetails);
        modalPurgeData = false;
        modalOpen = true;
    }

    Component.onCompleted: {
        if (root.shellState && root.shellState._vtestActive) root.shellState._vtestSoftwareView = root;
        SoftwareService.refreshInfo();
        SoftwareService.refreshLocalApps();
        ModuleService.refresh(null);
        if (root.shellState && root.shellState.softwareFocusRequest) {
            handleFocusRequest(root.shellState.softwareFocusRequest);
        } else if (root.shellState && root.shellState.softwareFocusModule !== "") {
            handleFocusRequest({ id: root.shellState.softwareFocusModule, intent: "browse", token: 0 });
        }
    }

    Component.onDestruction: {
        if (root.shellState && root.shellState._vtestSoftwareView === root) root.shellState._vtestSoftwareView = null;
        searchDebounce.stop();
        focusScrollAnim.stop();
        _cancelPendingFocusModal();
        _pendingFocusReq = null;
        highlightedModuleId = "";
        modalOpen = false;
        modalItem = null;
        SoftwareService.releaseViewCaches();
    }

    Connections {
        target: root.shellState
        function onSoftwareFocusRequestChanged() {
            if (root.shellState && root.shellState.softwareFocusRequest) {
                root.handleFocusRequest(root.shellState.softwareFocusRequest);
            }
        }
        function onSoftwareFocusModuleChanged() {
            const req = root.shellState ? root.shellState.softwareFocusRequest : null;
            const fid = root.shellState ? String(root.shellState.softwareFocusModule || "").trim() : "";
            if (fid === "") return;
            if (req && req.id === fid && Number(req.token || 0) === root._lastHandledFocusToken) return;
            root.handleFocusRequest({ id: fid, intent: "browse", token: 0 });
        }
    }

    Connections {
        target: ModuleService
        function onLoadingChanged() {
            if (!ModuleService.loading && root._pendingFocusReq !== null) {
                const req = root._pendingFocusReq;
                root._pendingFocusReq = null;
                root._applyFocusRequest(req);
            }
        }
    }

    Timer {
        id: revealModalTimer
        interval: 220
        repeat: false
        onTriggered: {
            if (!root._pendingRevealToModal) return;
            if (root._pendingModalToken > 0 && root._pendingModalToken !== root._lastHandledFocusToken) {
                root._cancelPendingFocusModal();
                return;
            }
            if (root.activeSection !== "modules" || root.modalOpen || SoftwareService.isBusy || SoftwareService.authPromptOpen) {
                root._cancelPendingFocusModal();
                return;
            }
            const id = root._pendingModalModuleId;
            root._pendingRevealToModal = false;
            const mod = ModuleService.getCatalogModule(id);
            if (!mod || mod.installed || ModuleService.isInstalled(id)) return;
            const hasMissing = Array.isArray(mod.missingPackages) && mod.missingPackages.length > 0;
            root.modalItem = Object.assign({ source: "modules" }, mod);
            root.modalKind = hasMissing ? "deps" : "install";
            root.modalDetailsOpen = false;
            root.modalPurgeData = false;
            root.modalOpen = true;
        }
    }

    NumberAnimation {
        id: focusScrollAnim
        target: contentFlick
        property: "contentY"
        duration: Theme.smoothMs
        easing.type: Easing.OutCubic
    }

    Timer {
        id: searchDebounce
        interval: 260
        repeat: false
        onTriggered: {
            if (root.activeSection === "discover") {
                const q = root.searchQuery.trim();
                if (q === "") SoftwareService.clearSearch();
                else SoftwareService.search(q, root.sourceFilter, 32);
            }
        }
    }

    onActiveSectionChanged: {
        contentFlick.contentY = 0;
        if (activeSection !== "modules") {
            _cancelPendingFocusModal();
            _pendingFocusReq = null;
            highlightedModuleId = "";
        }
        if (activeSection === "discover") {
            const q = searchQuery.trim();
            if (q !== "" && SoftwareService.lastQuery !== q) {
                SoftwareService.search(q, sourceFilter, 32);
            } else if (q === "" && SoftwareService.featuredItems.length === 0 && !SoftwareService.loadingFeatured) {
                SoftwareService.refreshFeatured(sourceFilter, SoftwareService.discoverSort, 18);
            }
        } else if (activeSection === "installed" && SoftwareService.installedItems.length === 0 && !SoftwareService.loadingInstalled) {
            SoftwareService.refreshInstalled("all");
        } else if (activeSection === "executable" && !SoftwareService.loadingLocalApps) {
            SoftwareService.refreshLocalApps();
        }
    }

    onSourceFilterChanged: {
        SoftwareService.activeSourceFilter = sourceFilter;
        if (activeSection === "discover") {
            if (searchQuery.trim() !== "") {
                SoftwareService.search(searchQuery, sourceFilter, 32);
            } else {
                SoftwareService.refreshFeatured(sourceFilter, SoftwareService.discoverSort, 18);
            }
        }
    }

    Keys.onPressed: (event) => {
        if (!modalOpen) searchInput.inputItem.handleTypeToSearch(event);
    }

    Keys.onEscapePressed: function(event) {
        if (modalOpen) {
            closeModal();
            event.accepted = true;
            return;
        }
        if (searchQuery !== "") {
            searchInput.text = "";
            searchQuery = "";
            SoftwareService.clearSearch();
            event.accepted = true;
            return;
        }
        if (root.shellState) {
            root.shellState.collapseIslandApp();
            event.accepted = true;
        }
    }

    // Settings-matched compact button
    component SoftBtn: UI.Button {
        property bool ghost: false
        subtle: ghost
        bgOverride: (!active && !ghost && !danger) ? Theme.surfaceRaised : "transparent"
        fixedHeight: 30
        radius: 8
        iconSize: 13
    }

    component SoftAppIcon: Item {
        id: sai
        property var itemData: null
        property bool accentTint: false
        implicitWidth: 22
        implicitHeight: 22
        width: 22
        height: 22

        readonly property bool isModule: Boolean(itemData && itemData.source === "modules")
        readonly property string rawIcon: (itemData && itemData.icon) ? String(itemData.icon) : ""
        readonly property bool isFilePath: rawIcon.startsWith("/") || rawIcon.startsWith("file://")
        readonly property string resolvedPath: (!isModule && rawIcon !== "" && !isFilePath) ? Quickshell.iconPath(rawIcon, true) : ""

        Image {
            anchors.fill: parent
            source: sai.isFilePath ? (sai.rawIcon.startsWith("file://") ? sai.rawIcon : ("file://" + sai.rawIcon)) : ""
            fillMode: Image.PreserveAspectFit
            mipmap: true
            smooth: true
            visible: sai.isFilePath && status === Image.Ready
        }

        IconImage {
            anchors.fill: parent
            implicitSize: 22
            mipmap: true
            source: sai.resolvedPath
            visible: !sai.isFilePath && sai.resolvedPath !== ""
        }

        SvgIcon {
            anchors.centerIn: parent
            sourceName: sai.isModule
                ? (sai.rawIcon !== "" ? sai.rawIcon : "layers")
                : (sai.itemData && sai.itemData.source === "flatpak" ? "grid"
                    : (sai.itemData && sai.itemData.source === "local" ? "terminal" : "settings"))
            iconSize: 16
            color: sai.accentTint ? Theme.accent : Theme.textSub
            visible: sai.resolvedPath === "" && !sai.isFilePath
        }
    }

    // Settings Home PresetCard-matched featured software card (2-column airy grid)
    component FeaturedAppCard: Rectangle {
        id: fac
        required property var itemData
        signal triggered()

        readonly property bool isItemBusy: SoftwareService.isBusy
            && SoftwareService.busySource === itemData.source
            && SoftwareService.busyId === itemData.id
        readonly property bool isSelected: root.inspectorOpen && root.inspectorItem
            && root.inspectorItem.source === itemData.source
            && root.inspectorItem.id === itemData.id

        Layout.fillWidth: true
        implicitHeight: 96
        radius: 12
        clip: true
        color: facMouse.containsMouse || isSelected ? Theme.cardHover : Theme.cardBg
        border.width: isSelected ? 1.5 : 1
        border.color: isSelected
            ? Theme.accent
            : (facMouse.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42) : Theme.borderSubtle)
        scale: (enabled && facMouse.pressed) ? 0.98 : 1.0

        Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
        Behavior on border.color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 12
            spacing: 7

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Rectangle {
                    width: 32
                    height: 32
                    radius: 8
                    color: Theme.surfaceRaised
                    border.width: 1
                    border.color: Theme.borderSubtle
                    SoftAppIcon {
                        anchors.centerIn: parent
                        itemData: fac.itemData
                        accentTint: false
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 1

                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: (fac.itemData && (fac.itemData.name || fac.itemData.id)) || ""
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }

                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: root.sourceDisplayName(fac.itemData ? fac.itemData.source : "")
                            + ((fac.itemData && fac.itemData.version) ? (" • " + fac.itemData.version) : "")
                        color: Theme.textMuted
                        font.family: Theme.fontMono
                        font.pixelSize: 10
                        elide: Text.ElideRight
                    }
                }

                Rectangle {
                    implicitWidth: facBadge.implicitWidth + 14
                    height: 22
                    radius: 6
                    clip: true
                    color: fac.isItemBusy
                        ? Qt.rgba(Theme.info.r, Theme.info.g, Theme.info.b, 0.16)
                        : (fac.itemData && fac.itemData.installed ? Theme.pillBg : Theme.accent)
                    border.width: (fac.itemData && fac.itemData.installed && !fac.isItemBusy) ? 1 : 0
                    border.color: Theme.borderSubtle

                    Text {
                        id: facBadge
                        anchors.centerIn: parent
                        text: fac.isItemBusy ? "..." : (fac.itemData && fac.itemData.installed ? "Installed" : "Install")
                        color: fac.isItemBusy
                            ? Theme.info
                            : (fac.itemData && fac.itemData.installed ? Theme.textSub : Theme.accentFg)
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        font.weight: (fac.itemData && fac.itemData.installed) ? Font.Medium : Font.DemiBold
                    }
                }
            }

            Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: (fac.itemData && (fac.itemData.summary || fac.itemData.id)) || ""
                color: Theme.textSub
                font.family: Theme.fontSans
                font.pixelSize: 11
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
                lineHeight: 1.25
            }
        }

        MouseArea {
            id: facMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.ArrowCursor
            onClicked: fac.triggered()
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        // ============================================================
        // Left Sidebar (248px, Theme.pillBg — matching SettingsView)
        // ============================================================
        Rectangle {
            Layout.preferredWidth: 248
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

            Rectangle {
                anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
                width: 1
                color: Theme.borderSubtle
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 10

                // Header block (matches SettingsView avatar/title header)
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
                            sourceName: "packages"
                            iconSize: 17
                            color: Theme.accentFg
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 0

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: "Software"
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: SoftwareService.infoLoaded
                                ? (SoftwareService.info.hasFlatpak ? "Modules • Flatpak • System" : "Modules • System")
                                : "Checking sources..."
                            color: Theme.textMuted
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                    }
                }

                // Sidebar Search Box (matches "Find a setting" in SettingsView)
                UI.InputField {
                    id: searchInput
                    typeToSearch: true
                    iconName: "search"
                    placeholder: root.activeSection === "discover" ? "Find software..." : "Filter..."
                    surface: "pill"
                    fieldHeight: 34
                    radius: 9
                    onLiveTextChanged: {
                        root.searchQuery = liveText;
                        if (!root._clearingFilterForFocus && root.activeSection === "modules") {
                            root._cancelPendingFocusModal();
                            root.highlightedModuleId = "";
                        }
                        if (root.activeSection === "discover") {
                            searchDebounce.restart();
                        }
                    }
                    onAccepted: {
                        if (root.activeSection === "discover") {
                            searchDebounce.stop();
                            SoftwareService.search(root.searchQuery, root.sourceFilter, 32);
                        }
                    }
                    onCleared: {
                        root.searchQuery = "";
                        SoftwareService.clearSearch();
                    }
                }

                // Navigation List (unified ListView matching SettingsView)
                ListView {
                    id: navList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 0
                    boundsBehavior: Flickable.StopAtBounds
                    model: [
                        { key: "modules", label: "Paithosh Modules" },
                        { key: "discover", label: "Discover" },
                        { key: "installed", label: "Installed" },
                        { key: "executable", label: "Make app executable" }
                    ]

                    delegate: Item {
                        id: navDelegate
                        required property var modelData
                        readonly property bool isActive: root.activeSection === modelData.key
                        readonly property string badgeText: {
                            if (modelData.key === "modules") {
                                return root.installedModuleCount + "/" + root.totalModuleCount;
                            }
                            if (modelData.key === "installed" && SoftwareService.installedItems.length > 0) {
                                return String(SoftwareService.installedItems.length);
                            }
                            if (modelData.key === "executable" && SoftwareService.localApps.length > 0) {
                                return String(SoftwareService.localApps.length);
                            }
                            return "";
                        }

                        width: navList.width
                        height: 36
                        clip: true

                        Rectangle {
                            anchors.fill: parent
                            anchors.topMargin: 1
                            anchors.bottomMargin: 1
                            radius: 8
                            clip: true
                            color: navDelegate.isActive ? Theme.cardHover : (navMouse.containsMouse ? Theme.cardBg : "transparent")
                            scale: navMouse.pressed ? 0.96 : 1.0
                            Behavior on color { ColorAnimation { duration: 140 } }
                            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

                            Rectangle {
                                width: 3
                                height: 18
                                radius: 2
                                anchors.left: parent.left
                                anchors.leftMargin: 3
                                anchors.verticalCenter: parent.verticalCenter
                                color: Theme.accent
                                opacity: navDelegate.isActive ? 1.0 : 0.0
                                Behavior on opacity { NumberAnimation { duration: 160 } }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 8
                                spacing: 6

                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: navDelegate.modelData.label
                                    font.family: Theme.fontSans
                                    font.pixelSize: 13
                                    font.weight: navDelegate.isActive ? Font.DemiBold : Font.Normal
                                    color: navDelegate.isActive ? Theme.text : Theme.textSub
                                    elide: Text.ElideRight
                                }

                                Text {
                                    visible: navDelegate.badgeText !== ""
                                    text: navDelegate.badgeText
                                    color: Theme.textMuted
                                    font.family: Theme.fontMono
                                    font.pixelSize: 11
                                }
                            }

                            MouseArea {
                                id: navMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.ArrowCursor
                                onClicked: {
                                    root.closeInspector();
                                    root.activeSection = navDelegate.modelData.key;
                                }
                            }
                        }
                    }
                }

                // Clean single nav-like footer action (matches SettingsView "About")
                Rectangle {
                    Layout.fillWidth: true
                    height: 36
                    radius: 9
                    color: updNavMouse.containsMouse ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.04) : "transparent"
                    scale: updNavMouse.pressed ? 0.98 : 1.0
                    Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 13
                        anchors.rightMargin: 10
                        spacing: 9

                        SvgIcon { sourceName: "package-update"; iconSize: 15; color: Theme.textSub }
                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: "System Updates"
                            color: Theme.textSub
                            font.family: Theme.fontSans
                            font.pixelSize: 13
                            elide: Text.ElideRight
                        }
                        SvgIcon { sourceName: "chevron-right"; iconSize: 13; color: Theme.textMuted }
                    }

                    MouseArea {
                        id: updNavMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.ArrowCursor
                        onClicked: if (root.shellState) root.shellState.openSettingsPage("updates")
                    }
                }
            }
        }

        // ============================================================
        // Right Workspace (Theme.surfaceBg — matching SettingsView)
        // ============================================================
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true

            Flickable {
                id: contentFlick
                anchors.fill: parent
                anchors.margins: 20
                contentWidth: width
                contentHeight: contentCol.implicitHeight + 16
                boundsBehavior: Flickable.StopAtBounds
                clip: true
                opacity: root.inspectorOpen ? 0.0 : 1.0
                enabled: !root.inspectorOpen
                Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                ScrollBar.vertical: StyledScrollBar {
                    policy: ScrollBar.AsNeeded
                }

                ColumnLayout {
                    id: contentCol
                    width: contentFlick.width
                    spacing: 12

                    // Page Header (clean Title + Subtitle + subtle Refresh link)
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
                                text: root.sectionSubtitle
                                color: Theme.textSub
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                elide: Text.ElideRight
                            }
                        }

                        SoftBtn {
                            iconName: "refresh"
                            text: "Refresh"
                            ghost: true
                            enabled: !SoftwareService.isBusy && !ModuleService.loading
                            onClicked: root.refreshCurrent()
                        }
                    }

                    // Active Operation / Error / Result Banner
                    Item {
                        id: opBanner
                        readonly property bool bannerVisible: SoftwareService.isBusy || SoftwareService.lastError !== "" || SoftwareService.lastMessage !== ""
                        readonly property string bannerKind: SoftwareService.isBusy ? "info" : (SoftwareService.lastError !== "" ? "danger" : "ok")
                        readonly property color bannerColor: bannerKind === "danger" ? Theme.danger : (bannerKind === "ok" ? Theme.ok : Theme.info)
                        readonly property color bannerTextColor: bannerKind === "danger" ? Theme.dangerText : (bannerKind === "ok" ? Theme.ok : Theme.info)

                        Layout.fillWidth: true
                        implicitHeight: bannerVisible ? (bannerInner.implicitHeight + 16) : 0
                        opacity: bannerVisible ? 1.0 : 0.0
                        visible: implicitHeight > 0.5 || opacity > 0.01
                        clip: true

                        Behavior on implicitHeight { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                        Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                        Rectangle {
                            anchors.fill: parent
                            radius: 12
                            clip: true
                            color: Qt.rgba(opBanner.bannerColor.r, opBanner.bannerColor.g, opBanner.bannerColor.b, 0.12)
                            border.width: 1
                            border.color: Qt.rgba(opBanner.bannerColor.r, opBanner.bannerColor.g, opBanner.bannerColor.b, 0.38)

                            ColumnLayout {
                                id: bannerInner
                                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 12 }
                                spacing: 6

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    SvgIcon {
                                        sourceName: SoftwareService.isBusy ? "download" : (SoftwareService.lastError !== "" ? "alert-triangle" : "check")
                                        iconSize: 15
                                        color: opBanner.bannerTextColor
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: SoftwareService.isBusy
                                            ? SoftwareService.busyStage
                                            : (SoftwareService.lastError !== "" ? SoftwareService.lastError : SoftwareService.lastMessage)
                                        color: Theme.text
                                        font.family: Theme.fontSans
                                        font.pixelSize: 12
                                        font.weight: Font.Medium
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        visible: SoftwareService.isBusy
                                        text: SoftwareService.busySpeed !== ""
                                            ? (SoftwareService.busySpeed + " • " + SoftwareService.busyProgress + "%")
                                            : (SoftwareService.busyProgress + "%")
                                        color: Theme.accent
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                    }

                                    UI.Button {
                                        visible: !SoftwareService.isBusy
                                        iconName: "close"
                                        iconSize: 10
                                        variant: "subtle"
                                        fixedWidth: 22
                                        fixedHeight: 22
                                        radius: 6
                                        onClicked: {
                                            SoftwareService.lastError = "";
                                            SoftwareService.lastMessage = "";
                                        }
                                    }
                                }

                                UI.ProgressBar {
                                    visible: SoftwareService.isBusy
                                    value: Math.max(0.05, Math.min(1.0, SoftwareService.busyProgress / 100.0))
                                    barHeight: 4
                                }
                            }
                        }
                    }

                    // ====================================================
                    // Per-Page Lazy Loaders (only active page is instantiated;
                    // switching away unloads inactive page delegates)
                    // ====================================================
                    Loader {
                        id: modulesPageLoader
                        Layout.fillWidth: true
                        active: root.activeSection === "modules"
                        visible: active
                        sourceComponent: modulesPageComp
                    }

                    Loader {
                        id: discoverPageLoader
                        Layout.fillWidth: true
                        active: root.activeSection === "discover"
                        visible: active
                        sourceComponent: discoverPageComp
                    }

                    Loader {
                        id: installedPageLoader
                        Layout.fillWidth: true
                        active: root.activeSection === "installed"
                        visible: active
                        sourceComponent: installedPageComp
                    }

                    Loader {
                        id: executablePageLoader
                        Layout.fillWidth: true
                        active: root.activeSection === "executable"
                        visible: active
                        sourceComponent: executablePageComp
                    }
                }
            }

            // ============================================================
            // Full-Width Package & App Detail Page (replaces narrow side drawer)
            // ============================================================
            Item {
                id: inspectorPage
                readonly property var detail: SoftwareService.selectedDetails || root.inspectorItem
                readonly property bool isOpen: root.inspectorOpen && root.inspectorItem !== null
                readonly property bool isInstalled: Boolean(detail && detail.installed)

                anchors.fill: parent
                opacity: isOpen ? 1.0 : 0.0
                visible: opacity > 0.01
                clip: true

                Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

                Rectangle {
                    anchors.fill: parent
                    color: Theme.surfaceBg
                }

                Flickable {
                    anchors.fill: parent
                    anchors.margins: 20
                    contentWidth: width
                    contentHeight: inspPageCol.implicitHeight + 20
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true

                    ScrollBar.vertical: StyledScrollBar { policy: ScrollBar.AsNeeded }

                    ColumnLayout {
                        id: inspPageCol
                        width: parent.width
                        spacing: 16
                        transform: Translate {
                            y: inspectorPage.isOpen ? 0 : 10
                            Behavior on y { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                        }

                        // Top Back Bar
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            UI.Button {
                                iconName: "arrow-left"
                                iconSize: 13
                                text: "Back"
                                variant: "subtle"
                                fixedHeight: 28
                                onClicked: root.closeInspector()
                            }

                            Item { Layout.fillWidth: true }

                            Text {
                                visible: SoftwareService.loadingDetails
                                text: "Loading package details..."
                                color: Theme.textMuted
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                            }

                            Rectangle {
                                visible: Boolean(inspectorPage.detail && inspectorPage.detail.source)
                                implicitWidth: srcChipTxt.implicitWidth + 14
                                height: 22
                                radius: 6
                                color: Theme.cardBg
                                border.width: 1
                                border.color: Theme.borderSubtle

                                Text {
                                    id: srcChipTxt
                                    anchors.centerIn: parent
                                    text: root.sourceDisplayName((inspectorPage.detail && inspectorPage.detail.source) || "")
                                    color: Theme.textSub
                                    font.family: Theme.fontMono
                                    font.pixelSize: 10
                                }
                            }
                        }

                        // Hero Header
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: heroRow.implicitHeight + 28
                            radius: 14
                            clip: true
                            color: Theme.cardBg
                            border.width: 1
                            border.color: Theme.borderSubtle

                            RowLayout {
                                id: heroRow
                                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 16; rightMargin: 16 }
                                spacing: 14

                                Rectangle {
                                    width: 56
                                    height: 56
                                    radius: 14
                                    color: Theme.surfaceRaised
                                    border.width: 1
                                    border.color: Theme.borderSubtle
                                    SoftAppIcon {
                                        anchors.centerIn: parent
                                        itemData: root.inspectorItem
                                        accentTint: false
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    spacing: 3

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: (inspectorPage.detail && (inspectorPage.detail.name || inspectorPage.detail.id)) || ""
                                        color: Theme.text
                                        font.family: Theme.fontSans
                                        font.pixelSize: 20
                                        font.weight: Font.Bold
                                        elide: Text.ElideRight
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8

                                        Text {
                                            Layout.minimumWidth: 0
                                            text: (inspectorPage.detail && inspectorPage.detail.id) || ""
                                            color: Theme.textMuted
                                            font.family: Theme.fontMono
                                            font.pixelSize: 11
                                            elide: Text.ElideMiddle
                                        }

                                        Text {
                                            visible: Boolean(inspectorPage.detail && inspectorPage.detail.version)
                                            text: "• v" + ((inspectorPage.detail && inspectorPage.detail.version) || "")
                                            color: Theme.textSub
                                            font.family: Theme.fontMono
                                            font.pixelSize: 11
                                        }

                                        Item { Layout.fillWidth: true }
                                    }
                                }

                                RowLayout {
                                    spacing: 8

                                    UI.Button {
                                        visible: inspectorPage.isInstalled
                                        variant: "danger"
                                        text: "Remove"
                                        fixedHeight: 32
                                        enabled: !SoftwareService.isBusy
                                        onClicked: {
                                            const it = root.inspectorItem;
                                            if (!it) return;
                                            root.requestRemoveItem(it.source, it);
                                        }
                                    }

                                    UI.Button {
                                        variant: "primary"
                                        text: inspectorPage.isInstalled
                                            ? ((inspectorPage.detail && inspectorPage.detail.source === "modules") ? "Open" : "Launch")
                                            : "Install"
                                        fixedHeight: 32
                                        enabled: !SoftwareService.isBusy
                                        onClicked: {
                                            const it = root.inspectorItem;
                                            if (!it) return;
                                            if (inspectorPage.isInstalled) {
                                                SoftwareService.launchItem(it, SoftwareService.selectedDetails);
                                            } else {
                                                root.requestInstallGeneric(it);
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // About / Description
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Text {
                                text: "About"
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                                font.weight: Font.Medium
                            }

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: (inspectorPage.detail && (inspectorPage.detail.description || inspectorPage.detail.summary)) || "No description available."
                                color: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: 13
                                wrapMode: Text.WordWrap
                                lineHeight: 1.45
                            }
                        }

                        // 3-Column Metadata Tiles
                        GridLayout {
                            Layout.fillWidth: true
                            columns: 3
                            rowSpacing: 8
                            columnSpacing: 8

                            Repeater {
                                model: {
                                    const d = inspectorPage.detail;
                                    if (!d) return [];
                                    return [
                                        { k: "Source", v: root.sourceDisplayName(d.source || ""), mono: false },
                                        { k: "Version", v: String(d.version || "—"), mono: true },
                                        { k: "Installed Size", v: String(d.size || (SoftwareService.loadingDetails ? "..." : "—")), mono: true },
                                        { k: "License", v: String(d.license || "—"), mono: true },
                                        { k: "Origin", v: String(d.origin || "—"), mono: true },
                                        { k: "Status", v: d.installed ? "Installed" : "Available", mono: false }
                                    ];
                                }
                                delegate: Rectangle {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    implicitHeight: 54
                                    radius: 10
                                    color: Theme.cardBg
                                    border.width: 1
                                    border.color: Theme.borderSubtle

                                    ColumnLayout {
                                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 12 }
                                        spacing: 2

                                        Text {
                                            text: modelData.k
                                            color: Theme.textMuted
                                            font.family: Theme.fontSans
                                            font.pixelSize: 11
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            text: modelData.v
                                            color: Theme.text
                                            font.family: modelData.mono ? Theme.fontMono : Theme.fontSans
                                            font.pixelSize: 12
                                            font.weight: Font.Medium
                                            elide: Text.ElideRight
                                        }
                                    }
                                }
                            }
                        }

                        // Location / Exec + Copy
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: locBoxCol.implicitHeight + 20
                            radius: 12
                            color: Theme.cardBg
                            border.width: 1
                            border.color: Theme.borderSubtle

                            ColumnLayout {
                                id: locBoxCol
                                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 14; rightMargin: 14 }
                                spacing: 6

                                RowLayout {
                                    Layout.fillWidth: true

                                    Text {
                                        Layout.fillWidth: true
                                        text: "Location / Exec"
                                        color: Theme.textMuted
                                        font.family: Theme.fontSans
                                        font.pixelSize: 11
                                    }

                                    UI.Button {
                                        text: "Copy"
                                        variant: "subtle"
                                        fixedHeight: 24
                                        radius: 6
                                        onClicked: {
                                            const loc = (inspectorPage.detail && (inspectorPage.detail.exec || inspectorPage.detail.location)) || "";
                                            if (loc !== "") ModuleApi.copyToClipboard(loc, "Copied path");
                                        }
                                    }
                                }

                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: (inspectorPage.detail && (inspectorPage.detail.exec || inspectorPage.detail.location)) || "—"
                                    color: Theme.textSub
                                    font.family: Theme.fontMono
                                    font.pixelSize: 11
                                    wrapMode: Text.WrapAnywhere
                                }
                            }
                        }

                        // Homepage link (if available)
                        RowLayout {
                            visible: Boolean(inspectorPage.detail && inspectorPage.detail.homepage)
                            Layout.fillWidth: true
                            spacing: 8

                            Text {
                                text: "Homepage"
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                            }

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: (inspectorPage.detail && inspectorPage.detail.homepage) || ""
                                color: Theme.accent
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                                elide: Text.ElideMiddle
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.ArrowCursor
                                    onClicked: {
                                        const url = (inspectorPage.detail && inspectorPage.detail.homepage) || "";
                                        if (url !== "") Quickshell.execDetached(["xdg-open", url]);
                                    }
                                }
                            }
                        }

                        // Dependencies
                        ColumnLayout {
                            visible: Boolean(inspectorPage.detail && Array.isArray(inspectorPage.detail.dependencies) && inspectorPage.detail.dependencies.length > 0)
                            Layout.fillWidth: true
                            spacing: 8

                            Text {
                                text: "Dependencies & runtime"
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                                font.weight: Font.Medium
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 6

                                Repeater {
                                    model: (inspectorPage.detail && Array.isArray(inspectorPage.detail.dependencies))
                                        ? inspectorPage.detail.dependencies
                                        : []
                                    delegate: Rectangle {
                                        required property var modelData
                                        implicitWidth: depChipLbl.implicitWidth + 14
                                        height: 24
                                        radius: 6
                                        color: Theme.cardBg
                                        border.width: 1
                                        border.color: Theme.borderSubtle

                                        Text {
                                            id: depChipLbl
                                            anchors.centerIn: parent
                                            text: String(modelData)
                                            color: Theme.textSub
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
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

    // ============================================================
    // LAZY PAGE 1: Paithosh Modules
    // ============================================================
    Component {
        id: modulesPageComp

        ColumnLayout {
            width: parent ? parent.width : 0
            spacing: 12

            function itemYForModule(moduleId) {
                const target = String(moduleId || "");
                for (let i = 0; i < modGroupCol.children.length; ++i) {
                    const child = modGroupCol.children[i];
                    if (child && child.modelData && child.modelData.id === target) {
                        return child.y;
                    }
                }
                return -1;
            }

            Rectangle {
                visible: root.filteredModules.length > 0
                Layout.fillWidth: true
                implicitHeight: modGroupCol.implicitHeight
                radius: 12
                clip: true
                color: Theme.cardBg
                border.width: 1
                border.color: Theme.borderSubtle

                ColumnLayout {
                    id: modGroupCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    spacing: 0

                    Repeater {
                        model: root.filteredModules
                        delegate: Item {
                            required property var modelData
                            required property int index
                            readonly property bool isModBusy: SoftwareService.isBusy && SoftwareService.busySource === "modules" && SoftwareService.busyId === modelData.id
                            readonly property bool isHighlighted: root.highlightedModuleId !== "" && root.highlightedModuleId === modelData.id
                            readonly property string depsNotice: root.formatMissingDepsText(modelData)

                            Layout.fillWidth: true
                            implicitHeight: Math.max(58, modRowInner.implicitHeight + 20)

                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: 3
                                radius: 9
                                color: isHighlighted ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14) : "transparent"
                                border.width: isHighlighted ? 1.5 : 0
                                border.color: isHighlighted ? Theme.accent : "transparent"
                                Behavior on color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                Behavior on border.color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
                            }

                            Rectangle {
                                visible: index > 0
                                anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 14; rightMargin: 14 }
                                height: 1
                                color: Theme.borderSubtle
                            }

                            RowLayout {
                                id: modRowInner
                                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 14; rightMargin: 14 }
                                spacing: 12

                                Rectangle {
                                    width: 32
                                    height: 32
                                    radius: 8
                                    color: Theme.surfaceRaised
                                    border.width: 1
                                    border.color: modelData.installed
                                        ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45)
                                        : Theme.borderSubtle

                                    SvgIcon {
                                        anchors.centerIn: parent
                                        sourceName: modelData.icon || "layers"
                                        iconSize: 15
                                        color: modelData.installed ? Theme.accent : Theme.textSub
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    spacing: 2

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        Text {
                                            Layout.minimumWidth: 0
                                            text: modelData.name || modelData.id
                                            color: Theme.text
                                            font.family: Theme.fontSans
                                            font.pixelSize: 13
                                            font.weight: Font.Medium
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            text: "v" + (modelData.version || "1.0.0")
                                            color: Theme.textMuted
                                            font.family: Theme.fontMono
                                            font.pixelSize: 11
                                        }

                                        Text {
                                            visible: modelData.installed
                                            text: modelData.updateAvailable ? "• Update ready" : "• Installed"
                                            color: Theme.accent
                                            font.family: Theme.fontSans
                                            font.pixelSize: 11
                                            font.weight: Font.DemiBold
                                        }

                                        Item { Layout.fillWidth: true }
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: modelData.description || "Paithosh desktop module"
                                        color: Theme.textSub
                                        font.family: Theme.fontSans
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        visible: depsNotice !== "" && !modelData.installed
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: depsNotice + " (installed automatically)"
                                        color: Theme.warn
                                        font.family: Theme.fontSans
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                    }
                                }

                                RowLayout {
                                    spacing: 6

                                    SoftBtn {
                                        visible: modelData.installed
                                        text: "Open"
                                        enabled: !SoftwareService.isBusy
                                        onClicked: ModuleApi.openModule(modelData.id, null)
                                    }

                                    SoftBtn {
                                        visible: modelData.installed && modelData.updateAvailable
                                        text: isModBusy ? "Updating..." : "Update"
                                        active: true
                                        enabled: !SoftwareService.isBusy
                                        onClicked: root.requestInstallModule(modelData)
                                    }

                                    SoftBtn {
                                        visible: modelData.installed
                                        text: "Remove"
                                        danger: true
                                        enabled: !SoftwareService.isBusy
                                        onClicked: root.requestRemoveItem("modules", modelData)
                                    }

                                    SoftBtn {
                                        visible: !modelData.installed
                                        text: isModBusy ? "Installing..." : "Install"
                                        active: true
                                        enabled: !SoftwareService.isBusy
                                        onClicked: root.requestInstallModule(modelData)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Item {
                visible: root.filteredModules.length === 0
                Layout.fillWidth: true
                implicitHeight: 160
                Text {
                    anchors.centerIn: parent
                    text: ModuleService.loading ? "Scanning modules..." : "No matching Paithosh modules"
                    color: Theme.textSub
                    font.family: Theme.fontSans
                    font.pixelSize: 13
                }
            }
        }
    }

    // ============================================================
    // LAZY PAGE 2: Discover (Underline Categories + Trending Spotlight + 2-Col Grid)
    // ============================================================
    Component {
        id: discoverPageComp

        ColumnLayout {
            width: parent ? parent.width : 0
            spacing: 12

            // Clean Underline Category Tab Strip + Sort Control
            RowLayout {
                visible: root.searchQuery.trim() === ""
                Layout.fillWidth: true
                spacing: 12

                Item {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    implicitHeight: 28

                    Row {
                        id: catStrip
                        anchors.left: parent.left
                        anchors.top: parent.top
                        spacing: 14

                        Repeater {
                            model: [
                                { key: "all", label: "All" },
                                { key: "Utilities", label: "Utilities" },
                                { key: "Media", label: "Media" },
                                { key: "Productivity", label: "Productivity" },
                                { key: "Network", label: "Network" },
                                { key: "Modules", label: "Modules" }
                            ]
                            delegate: Item {
                                id: catTab
                                required property var modelData
                                readonly property bool isSel: root.discoverCategory === modelData.key
                                implicitWidth: catLbl.implicitWidth
                                height: 28

                                Text {
                                    id: catLbl
                                    anchors.top: parent.top
                                    anchors.topMargin: 2
                                    text: catTab.modelData.label
                                    color: catTab.isSel ? Theme.text : (catMouse.containsMouse ? Theme.textSub : Theme.textMuted)
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    font.weight: catTab.isSel ? Font.DemiBold : Font.Normal
                                    Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                }

                                Rectangle {
                                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                    height: 2
                                    radius: 1
                                    color: Theme.accent
                                    opacity: catTab.isSel ? 1.0 : 0.0
                                    Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                }

                                MouseArea {
                                    id: catMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.ArrowCursor
                                    onClicked: root.discoverCategory = catTab.modelData.key
                                }
                            }
                        }
                    }

                    Rectangle {
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                        height: 1
                        color: Theme.borderSubtle
                        z: -1
                    }
                }

                Rectangle {
                    implicitWidth: sortRow.implicitWidth + 6
                    height: 28
                    radius: 8
                    color: Theme.cardBg
                    border.width: 1
                    border.color: Theme.borderSubtle
                    clip: true

                    RowLayout {
                        id: sortRow
                        anchors.centerIn: parent
                        spacing: 2

                        Repeater {
                            model: [
                                { key: "popular", label: "Popular" },
                                { key: "updated", label: "Updated" },
                                { key: "name", label: "A–Z" }
                            ]
                            delegate: Rectangle {
                                id: sortPill
                                required property var modelData
                                readonly property bool isSel: SoftwareService.discoverSort === modelData.key

                                implicitWidth: sortLbl.implicitWidth + 14
                                height: 22
                                radius: 6
                                clip: true
                                color: isSel ? Theme.accent : (sortMouse.containsMouse ? Theme.cardHover : "transparent")
                                scale: sortMouse.pressed ? 0.94 : 1.0
                                Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                Text {
                                    id: sortLbl
                                    anchors.centerIn: parent
                                    text: sortPill.modelData.label
                                    color: sortPill.isSel ? Theme.accentFg : Theme.textSub
                                    font.family: Theme.fontSans
                                    font.pixelSize: 11
                                    font.weight: sortPill.isSel ? Font.DemiBold : Font.Medium
                                }

                                MouseArea {
                                    id: sortMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.ArrowCursor
                                    onClicked: {
                                        if (SoftwareService.discoverSort !== sortPill.modelData.key) {
                                            root.spotlightIndex = 0;
                                            SoftwareService.refreshFeatured(root.sourceFilter, sortPill.modelData.key, 18);
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Trending Package Spotlight (strictly non-module packages)
            Rectangle {
                id: spotlightCard
                visible: root.searchQuery.trim() === "" && root.activeSpotlight !== null && root.discoverCategory !== "Modules"
                Layout.fillWidth: true
                implicitHeight: spotLayout.implicitHeight + 24
                radius: 12
                clip: true
                color: spotMouse.containsMouse ? Theme.cardHover : Theme.cardBg
                border.width: 1
                border.color: spotMouse.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45) : Theme.borderSubtle
                Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                Behavior on border.color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }

                MouseArea {
                    id: spotMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.ArrowCursor
                    onClicked: {
                        if (root.activeSpotlight) root.openInspector(root.activeSpotlight);
                    }
                }

                RowLayout {
                    id: spotLayout
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 14; rightMargin: 14 }
                    spacing: 14

                    Rectangle {
                        width: 44
                        height: 44
                        radius: 11
                        color: Theme.surfaceRaised
                        border.width: 1
                        border.color: Theme.borderSubtle
                        SoftAppIcon {
                            anchors.centerIn: parent
                            itemData: root.activeSpotlight
                            accentTint: false
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 2

                        RowLayout {
                            spacing: 6
                            Text {
                                text: "Trending"
                                color: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                            }
                            Text {
                                text: "• " + (root.activeSpotlight ? root.sourceDisplayName(root.activeSpotlight.source) : "")
                                    + ((root.activeSpotlight && root.activeSpotlight.origin) ? (" • " + root.activeSpotlight.origin) : "")
                                    + ((root.activeSpotlight && root.activeSpotlight.version) ? (" • v" + root.activeSpotlight.version) : "")
                                color: Theme.textMuted
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: (root.activeSpotlight && (root.activeSpotlight.name || root.activeSpotlight.id)) || ""
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 15
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: (root.activeSpotlight && (root.activeSpotlight.summary || root.activeSpotlight.id)) || ""
                            color: Theme.textSub
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            wrapMode: Text.WordWrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }
                    }

                    ColumnLayout {
                        spacing: 6
                        Layout.alignment: Qt.AlignVCenter

                        RowLayout {
                            spacing: 6

                            UI.Button {
                                variant: "secondary"
                                text: "Details"
                                fixedHeight: 28
                                onClicked: {
                                    if (root.activeSpotlight) root.openInspector(root.activeSpotlight);
                                }
                            }

                            UI.Button {
                                variant: "primary"
                                text: (root.activeSpotlight && root.activeSpotlight.installed) ? "Launch" : "Install"
                                fixedHeight: 28
                                enabled: !SoftwareService.isBusy
                                onClicked: {
                                    const s = root.activeSpotlight;
                                    if (!s) return;
                                    if (s.installed) SoftwareService.launchItem(s, null);
                                    else root.requestInstallGeneric(s);
                                }
                            }
                        }

                        RowLayout {
                            visible: root.spotlightItems.length > 1
                            Layout.alignment: Qt.AlignRight
                            spacing: 4

                            UI.Button {
                                text: "‹"
                                variant: "subtle"
                                fixedWidth: 22
                                fixedHeight: 20
                                radius: 5
                                onClicked: root.spotlightIndex = (root.spotlightIndex - 1 + root.spotlightItems.length) % root.spotlightItems.length
                            }

                            Text {
                                text: (root.spotlightIndex + 1) + " / " + root.spotlightItems.length
                                color: Theme.textMuted
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                            }

                            UI.Button {
                                text: "›"
                                variant: "subtle"
                                fixedWidth: 22
                                fixedHeight: 20
                                radius: 5
                                onClicked: root.spotlightIndex = (root.spotlightIndex + 1) % root.spotlightItems.length
                            }
                        }
                    }
                }
            }

            // Section label + count
            RowLayout {
                visible: root.searchQuery.trim() === "" && root.filteredFeatured.length > 0
                Layout.fillWidth: true
                spacing: 8

                Text {
                    Layout.fillWidth: true
                    text: "Available & popular"
                    color: Theme.textSub
                    font.family: Theme.fontSans
                    font.pixelSize: 12
                    font.weight: Font.Medium
                }

                Text {
                    text: root.filteredFeatured.length + " items"
                    color: Theme.textMuted
                    font.family: Theme.fontMono
                    font.pixelSize: 11
                }
            }

            // 2-Column Airy Featured App Cards
            GridLayout {
                visible: root.searchQuery.trim() === "" && root.filteredFeatured.length > 0
                Layout.fillWidth: true
                columns: 2
                rowSpacing: 8
                columnSpacing: 8

                Repeater {
                    model: root.searchQuery.trim() === "" ? root.filteredFeatured : []
                    delegate: FeaturedAppCard {
                        required property var modelData
                        itemData: modelData
                        onTriggered: root.openInspector(modelData)
                    }
                }
            }

            Item {
                visible: root.searchQuery.trim() === "" && root.filteredFeatured.length === 0
                Layout.fillWidth: true
                implicitHeight: 160
                Text {
                    anchors.centerIn: parent
                    text: SoftwareService.loadingFeatured ? "Loading featured apps..." : "No featured apps match this category"
                    color: Theme.textSub
                    font.family: Theme.fontSans
                    font.pixelSize: 13
                }
            }

            // Search Results (when search query is non-empty)
            Rectangle {
                visible: root.searchQuery.trim() !== "" && SoftwareService.searchResults.length > 0
                Layout.fillWidth: true
                implicitHeight: discGroupCol.implicitHeight
                radius: 12
                clip: true
                color: Theme.cardBg
                border.width: 1
                border.color: Theme.borderSubtle

                ColumnLayout {
                    id: discGroupCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    spacing: 0

                    Repeater {
                        model: root.searchQuery.trim() !== "" ? SoftwareService.searchResults : []
                        delegate: Item {
                            required property var modelData
                            required property int index
                            readonly property bool isRowBusy: SoftwareService.isBusy && SoftwareService.busySource === modelData.source && SoftwareService.busyId === modelData.id

                            Layout.fillWidth: true
                            height: 58

                            Rectangle {
                                visible: index > 0
                                anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 14; rightMargin: 14 }
                                height: 1
                                color: Theme.borderSubtle
                            }

                            RowLayout {
                                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 14; rightMargin: 14 }
                                spacing: 12

                                Rectangle {
                                    width: 32
                                    height: 32
                                    radius: 8
                                    color: Theme.surfaceRaised
                                    border.width: 1
                                    border.color: Theme.borderSubtle
                                    SoftAppIcon {
                                        anchors.centerIn: parent
                                        itemData: modelData
                                        accentTint: modelData.installed
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    spacing: 1

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        Text {
                                            Layout.minimumWidth: 0
                                            text: modelData.name || modelData.id
                                            color: Theme.text
                                            font.family: Theme.fontSans
                                            font.pixelSize: 13
                                            font.weight: Font.Medium
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            text: root.sourceDisplayName(modelData.source) + (modelData.version ? (" • " + modelData.version) : "")
                                            color: Theme.textMuted
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
                                        }

                                        Item { Layout.fillWidth: true }
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: (modelData.summary || modelData.id) + (modelData.origin ? (" • " + modelData.origin) : "")
                                        color: Theme.textSub
                                        font.family: Theme.fontSans
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                    }
                                }

                                RowLayout {
                                    spacing: 6

                                    SoftBtn {
                                        visible: modelData.installed && modelData.source === "modules"
                                        text: "Open"
                                        onClicked: ModuleApi.openModule(modelData.id, null)
                                    }

                                    SoftBtn {
                                        visible: modelData.installed
                                        text: "Remove"
                                        danger: true
                                        enabled: !SoftwareService.isBusy
                                        onClicked: root.requestRemoveItem(modelData.source, modelData)
                                    }

                                    SoftBtn {
                                        visible: !modelData.installed
                                        text: isRowBusy ? "Installing..." : "Install"
                                        active: true
                                        enabled: !SoftwareService.isBusy
                                        onClicked: root.requestInstallGeneric(modelData)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Item {
                visible: root.searchQuery.trim() !== "" && !SoftwareService.searching && SoftwareService.searchResults.length === 0
                Layout.fillWidth: true
                implicitHeight: 140
                Text {
                    anchors.centerIn: parent
                    text: "No packages matched \"" + root.searchQuery.trim() + "\""
                    color: Theme.textSub
                    font.family: Theme.fontSans
                    font.pixelSize: 13
                }
            }
        }
    }

    // ============================================================
    // LAZY PAGE 3: Installed (Summary Strip + Underline Source Tabs + Clean Rows)
    // ============================================================
    Component {
        id: installedPageComp

        ColumnLayout {
            width: parent ? parent.width : 0
            spacing: 12

            // Compact Summary Strip
            GridLayout {
                Layout.fillWidth: true
                columns: 3
                columnSpacing: 8

                Repeater {
                    model: [
                        { label: "Total", val: String(root.countInstalledBySource("all")) },
                        { label: "Modules", val: String(root.countInstalledBySource("modules")) },
                        { label: "System & Flatpak", val: String(root.countInstalledBySource("system") + root.countInstalledBySource("flatpak")) }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: 54
                        radius: 10
                        color: Theme.cardBg
                        border.width: 1
                        border.color: Theme.borderSubtle

                        ColumnLayout {
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 12 }
                            spacing: 1

                            Text {
                                text: modelData.label
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                            }

                            Text {
                                text: modelData.val
                                color: Theme.text
                                font.family: Theme.fontMono
                                font.pixelSize: 15
                                font.weight: Font.DemiBold
                            }
                        }
                    }
                }
            }

            // Underline Source Tab Strip
            Item {
                Layout.fillWidth: true
                implicitHeight: 28

                Row {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    spacing: 16

                    Repeater {
                        model: [
                            { key: "all", label: "All" },
                            { key: "system", label: "System" },
                            { key: "modules", label: "Modules" },
                            { key: "flatpak", label: "Flatpak" },
                            { key: "local", label: "Local" }
                        ]
                        delegate: Item {
                            id: srcTab
                            required property var modelData
                            readonly property bool isSel: root.sourceFilter === modelData.key
                            readonly property int cnt: root.countInstalledBySource(modelData.key)
                            implicitWidth: srcTabRow.implicitWidth
                            height: 28

                            Row {
                                id: srcTabRow
                                anchors.top: parent.top
                                anchors.topMargin: 2
                                spacing: 5

                                Text {
                                    text: srcTab.modelData.label
                                    color: srcTab.isSel ? Theme.text : (srcTabMouse.containsMouse ? Theme.textSub : Theme.textMuted)
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    font.weight: srcTab.isSel ? Font.DemiBold : Font.Normal
                                    Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: String(srcTab.cnt)
                                    color: srcTab.isSel ? Theme.textSub : Theme.textMuted
                                    font.family: Theme.fontMono
                                    font.pixelSize: 10
                                }
                            }

                            Rectangle {
                                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                height: 2
                                radius: 1
                                color: Theme.accent
                                opacity: srcTab.isSel ? 1.0 : 0.0
                                Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                            }

                            MouseArea {
                                id: srcTabMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.ArrowCursor
                                onClicked: root.sourceFilter = srcTab.modelData.key
                            }
                        }
                    }
                }

                Rectangle {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: 1
                    color: Theme.borderSubtle
                    z: -1
                }
            }

            Rectangle {
                visible: root.filteredInstalled.length > 0
                Layout.fillWidth: true
                implicitHeight: instGroupCol.implicitHeight
                radius: 12
                clip: true
                color: Theme.cardBg
                border.width: 1
                border.color: Theme.borderSubtle

                ColumnLayout {
                    id: instGroupCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    spacing: 0

                    ListView {
                        id: instListView
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.min(480, count * 56)
                        clip: true
                        reuseItems: true
                        model: root.filteredInstalled
                        delegate: Item {
                            id: instRow
                            required property var modelData
                            required property int index
                            readonly property bool isSel: root.inspectorOpen && root.inspectorItem
                                && root.inspectorItem.source === modelData.source
                                && root.inspectorItem.id === modelData.id

                            width: instListView.width
                            height: 56

                            Rectangle {
                                anchors.fill: parent
                                color: instRow.isSel ? Theme.cardHover : (instMouse.containsMouse ? Theme.surfaceRaised : "transparent")
                                Behavior on color { ColorAnimation { duration: 130; easing.type: Easing.OutCubic } }
                            }

                            Rectangle {
                                visible: index > 0
                                anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 14; rightMargin: 14 }
                                height: 1
                                color: Theme.borderSubtle
                            }

                            MouseArea {
                                id: instMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.ArrowCursor
                                onClicked: root.openInspector(instRow.modelData)
                            }

                            RowLayout {
                                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 14; rightMargin: 14 }
                                spacing: 12

                                Rectangle {
                                    width: 32
                                    height: 32
                                    radius: 8
                                    color: Theme.surfaceRaised
                                    border.width: 1
                                    border.color: Theme.borderSubtle
                                    SoftAppIcon {
                                        anchors.centerIn: parent
                                        itemData: instRow.modelData
                                        accentTint: instRow.modelData.source === "modules"
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    spacing: 1

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        Text {
                                            Layout.minimumWidth: 0
                                            text: instRow.modelData.name || instRow.modelData.id
                                            color: Theme.text
                                            font.family: Theme.fontSans
                                            font.pixelSize: 13
                                            font.weight: Font.Medium
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            text: root.sourceDisplayName(instRow.modelData.source) + (instRow.modelData.version ? (" • " + instRow.modelData.version) : "")
                                            color: Theme.textMuted
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
                                        }

                                        Item { Layout.fillWidth: true }
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: (instRow.modelData.summary || instRow.modelData.id) + (instRow.modelData.origin ? (" • " + instRow.modelData.origin) : "")
                                        color: Theme.textSub
                                        font.family: Theme.fontSans
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                    }
                                }

                                UI.Button {
                                    variant: "secondary"
                                    text: instRow.modelData.source === "modules" ? "Open" : "Info"
                                    fixedHeight: 28
                                    onClicked: {
                                        if (instRow.modelData.source === "modules") ModuleApi.openModule(instRow.modelData.id, null);
                                        else root.openInspector(instRow.modelData);
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Item {
                visible: root.filteredInstalled.length === 0
                Layout.fillWidth: true
                implicitHeight: 140
                Text {
                    anchors.centerIn: parent
                    text: SoftwareService.loadingInstalled ? "Loading installed software..." : "No installed items match the current filter"
                    color: Theme.textSub
                    font.family: Theme.fontSans
                    font.pixelSize: 13
                }
            }
        }
    }

    // ============================================================
    // LAZY PAGE 4: Make App Executable (AppImage / Local Executables)
    // ============================================================
    Component {
        id: executablePageComp

        ColumnLayout {
            id: execPage
            width: parent ? parent.width : 0
            spacing: 12

            function openAppPicker() {
                if (!root.shellState || typeof root.shellState.openFilePicker !== "function") return;
                root.shellState.openFilePicker({
                    mode: "upload",
                    multiple: true,
                    title: "Select AppImage or Executable",
                    acceptLabel: "Make Executable",
                    sourceLabel: "Software",
                    returnApp: "software",
                    returnSoftwareFocus: "__section:executable",
                    filters: [
                        { label: "AppImages (*.AppImage)", patterns: ["*.AppImage", "*.appimage"] },
                        { label: "All Files (*)", patterns: ["*"] }
                    ],
                    onSelected: function(firstPath, allPaths) {
                        const list = (allPaths && allPaths.length > 0) ? allPaths : (firstPath ? [firstPath] : []);
                        for (let i = 0; i < list.length; ++i) {
                            SoftwareService.addLocalApp(String(list[i]), null);
                        }
                    }
                });
            }

            // Drop Zone Card
            Rectangle {
                id: dropZone
                Layout.fillWidth: true
                implicitHeight: dropCol.implicitHeight + 32
                radius: 12
                clip: true
                color: dropArea.containsDrag
                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
                    : (dropMouse.containsMouse ? Theme.cardHover : Theme.cardBg)
                border.width: dropArea.containsDrag ? 1.5 : 1
                border.color: dropArea.containsDrag
                    ? Theme.accent
                    : (dropMouse.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.40) : Theme.borderSubtle)
                scale: dropMouse.pressed ? 0.985 : 1.0

                Behavior on color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
                Behavior on border.color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                MouseArea {
                    id: dropMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.ArrowCursor
                    enabled: !SoftwareService.addingLocalApp
                    onClicked: execPage.openAppPicker()
                }

                DropArea {
                    id: dropArea
                    anchors.fill: parent
                    onEntered: function(drag) {
                        if (drag.hasUrls) drag.accept(Qt.CopyAction);
                        else drag.accepted = false;
                    }
                    onDropped: function(drop) {
                        if (!drop.hasUrls) return;
                        const urls = drop.urls;
                        for (let i = 0; i < urls.length; ++i) {
                            SoftwareService.addLocalApp(String(urls[i]), null);
                        }
                        drop.accept(Qt.CopyAction);
                    }
                }

                ColumnLayout {
                    id: dropCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: 20
                    anchors.rightMargin: 20
                    spacing: 8

                    Rectangle {
                        Layout.alignment: Qt.AlignHCenter
                        width: 44
                        height: 44
                        radius: 12
                        clip: true
                        color: dropArea.containsDrag
                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.22)
                            : Theme.surfaceRaised
                        border.width: 1
                        border.color: dropArea.containsDrag
                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.55)
                            : Theme.borderSubtle

                        Behavior on color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
                        Behavior on border.color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }

                        SvgIcon {
                            anchors.centerIn: parent
                            sourceName: "upload"
                            iconSize: 20
                            color: dropArea.containsDrag ? Theme.accent : Theme.textSub
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        horizontalAlignment: Text.AlignHCenter
                        text: SoftwareService.addingLocalApp
                            ? "Copying and creating launcher entry..."
                            : (dropArea.containsDrag ? "Release to add to launcher" : "Drop an AppImage or executable here")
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
                        text: "~/.config/paithosh/apps/<app>/<file>"
                        color: Theme.textMuted
                        font.family: Theme.fontMono
                        font.pixelSize: 11
                        elide: Text.ElideMiddle
                    }

                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.topMargin: 4
                        spacing: 8

                        SoftBtn {
                            iconName: "folder"
                            text: SoftwareService.addingLocalApp ? "Adding..." : "Browse..."
                            active: true
                            enabled: !SoftwareService.addingLocalApp
                            onClicked: execPage.openAppPicker()
                        }
                    }
                }
            }

            // Inline Local App Feedback Banner (Zero Dead Animations)
            Item {
                id: localFeedback
                readonly property bool shown: SoftwareService.localAppError !== "" || SoftwareService.localAppSuccess !== ""
                readonly property bool isErr: SoftwareService.localAppError !== ""
                readonly property color tint: isErr ? Theme.danger : Theme.ok
                readonly property color textTint: isErr ? Theme.dangerText : Theme.ok

                Layout.fillWidth: true
                implicitHeight: shown ? (localFeedbackRow.implicitHeight + 16) : 0
                opacity: shown ? 1.0 : 0.0
                visible: implicitHeight > 0.5 || opacity > 0.01
                clip: true

                Behavior on implicitHeight { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                Rectangle {
                    anchors.fill: parent
                    radius: 10
                    clip: true
                    color: Qt.rgba(localFeedback.tint.r, localFeedback.tint.g, localFeedback.tint.b, 0.12)
                    border.width: 1
                    border.color: Qt.rgba(localFeedback.tint.r, localFeedback.tint.g, localFeedback.tint.b, 0.38)

                    RowLayout {
                        id: localFeedbackRow
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 8

                        SvgIcon {
                            sourceName: localFeedback.isErr ? "alert-triangle" : "check"
                            iconSize: 14
                            color: localFeedback.textTint
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: localFeedback.isErr ? SoftwareService.localAppError : SoftwareService.localAppSuccess
                            color: localFeedback.textTint
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            elide: Text.ElideRight
                        }

                        SoftBtn {
                            iconName: "close"
                            ghost: true
                            onClicked: {
                                SoftwareService.localAppError = "";
                                SoftwareService.localAppSuccess = "";
                            }
                        }
                    }
                }
            }

            // Registered Local Apps List
            Rectangle {
                visible: root.filteredLocalApps.length > 0
                Layout.fillWidth: true
                implicitHeight: localListCol.implicitHeight + 2
                radius: 12
                clip: true
                color: Theme.cardBg
                border.width: 1
                border.color: Theme.borderSubtle

                ColumnLayout {
                    id: localListCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 1
                    spacing: 0

                    Repeater {
                        model: root.filteredLocalApps

                        Rectangle {
                            id: localRow
                            required property var modelData
                            required property int index

                            Layout.fillWidth: true
                            implicitHeight: 58
                            clip: true
                            color: localRowMouse.containsMouse ? Theme.cardHover : "transparent"

                            Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }

                            Rectangle {
                                visible: localRow.index > 0
                                anchors.top: parent.top
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.leftMargin: 14
                                anchors.rightMargin: 14
                                height: 1
                                color: Theme.borderSubtle
                            }

                            MouseArea {
                                id: localRowMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.NoButton
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 14
                                anchors.rightMargin: 14
                                spacing: 10

                                Rectangle {
                                    width: 34
                                    height: 34
                                    radius: 9
                                    clip: true
                                    color: Theme.surfaceRaised
                                    border.width: 1
                                    border.color: Theme.borderSubtle

                                    SoftAppIcon {
                                        anchors.centerIn: parent
                                        itemData: localRow.modelData
                                        accentTint: true
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    spacing: 1

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: localRow.modelData.name || localRow.modelData.id
                                        color: Theme.text
                                        font.family: Theme.fontSans
                                        font.pixelSize: 13
                                        font.weight: Font.Medium
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: (localRow.modelData.fileName || localRow.modelData.id)
                                            + (localRow.modelData.sizeBytes > 0 ? (" • " + root.formatBytes(localRow.modelData.sizeBytes)) : "")
                                        color: Theme.textMuted
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                        elide: Text.ElideMiddle
                                    }
                                }

                                RowLayout {
                                    spacing: 6

                                    SoftBtn {
                                        iconName: "play"
                                        text: "Launch"
                                        onClicked: SoftwareService.launchLocalApp(localRow.modelData)
                                    }

                                    SoftBtn {
                                        iconName: "trash"
                                        text: "Remove"
                                        danger: true
                                        enabled: !SoftwareService.isBusy
                                        onClicked: root.requestRemoveItem("local", localRow.modelData)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Item {
                visible: root.filteredLocalApps.length === 0
                Layout.fillWidth: true
                implicitHeight: 96
                Text {
                    anchors.centerIn: parent
                    text: SoftwareService.loadingLocalApps
                        ? "Loading registered apps..."
                        : (root.searchQuery.trim() !== "" ? "No local apps match the current filter" : "No local apps added yet")
                    color: Theme.textSub
                    font.family: Theme.fontSans
                    font.pixelSize: 12
                }
            }
        }
    }

    // ============================================================
    // Root-Hoisted Confirmation Modal (UI.Modal, z: 82)
    // ============================================================
    UI.Modal {
        id: confirmModal
        z: 82
        open: root.modalOpen
        cardWidth: root.modalHasRemovableDeps ? 500 : 440
        title: (root.modalKind === "deps" || root.modalKind === "install")
            ? ("Install " + (root.modalItem ? (root.modalItem.name || root.modalItem.id) : "Application"))
            : ("Remove " + (root.modalItem ? (root.modalItem.name || root.modalItem.id) : "Item"))
        subtitle: {
            if (root.modalKind === "deps") return "Additional system components are needed";
            const src = root.sourceDisplayName(root.modalItem ? root.modalItem.source : "modules");
            const ver = (root.modalItem && root.modalItem.version) ? (" • v" + root.modalItem.version) : "";
            return src + ver;
        }
        onClosed: root.closeModal()

        Text {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            text: {
                if (root.modalKind === "deps") {
                    return "Paithosh will install the required components below before activating this module.";
                }
                if (root.modalKind === "install") {
                    if (root.modalItem && root.modalItem.source === "modules") {
                        return root.modalItem.description || "Install this Paithosh module into your desktop.";
                    }
                    return (root.modalItem && root.modalItem.summary)
                        ? root.modalItem.summary
                        : "Install this application from the selected software source.";
                }
                if (root.modalHasRemovableDeps) {
                    return "Choose whether to remove only this module or also uninstall its unused system components.";
                }
                if (root.modalItem && root.modalItem.source === "modules") {
                    return "This removes the module from Paithosh while keeping your saved preferences and system packages intact.";
                }
                return "This removes the application using your system software manager.";
            }
            color: Theme.textSub
            font.family: Theme.fontSans
            font.pixelSize: 12
            wrapMode: Text.WordWrap
        }

        Rectangle {
            visible: (root.modalKind === "deps" && root.modalItem !== null) || root.modalHasRemovableDeps
            Layout.fillWidth: true
            implicitHeight: depsListCol.implicitHeight + 16
            radius: Theme.radiusControl + 2
            clip: true
            color: Theme.cardBg
            border.width: 1
            border.color: Theme.borderSubtle

            ColumnLayout {
                id: depsListCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 8 }
                spacing: 6

                Repeater {
                    model: root.modalHasRemovableDeps
                        ? root.modalRemovableDeps
                        : ((root.modalItem && Array.isArray(root.modalItem.deps)) ? root.modalItem.deps : [])
                    delegate: RowLayout {
                        required property var modelData
                        visible: root.modalHasRemovableDeps ? true : (!modelData.satisfied && modelData.required)
                        Layout.fillWidth: true
                        spacing: 8
                        SvgIcon {
                            sourceName: root.modalHasRemovableDeps ? "trash" : "download"
                            iconSize: 13
                            color: root.modalHasRemovableDeps ? Theme.dangerText : Theme.accent
                        }
                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: modelData.label || modelData.id
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            elide: Text.ElideRight
                        }
                        Text {
                            visible: root.modalHasRemovableDeps && String(modelData.resolvedPkg || "") !== ""
                            Layout.maximumWidth: 160
                            text: String(modelData.resolvedPkg || "")
                            color: Theme.textMuted
                            font.family: Theme.fontMono
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                    }
                }

                RowLayout {
                    visible: root.modalKind === "deps"
                    Layout.fillWidth: true
                    UI.Button {
                        text: root.modalDetailsOpen ? "Hide package details" : "Package details"
                        variant: "subtle"
                        fontSize: 11
                        verticalPadding: 3
                        horizontalPadding: 8
                        radius: 7
                        onClicked: root.modalDetailsOpen = !root.modalDetailsOpen
                    }
                }

                Text {
                    visible: root.modalKind === "deps" && root.modalDetailsOpen && root.modalItem && Array.isArray(root.modalItem.missingPackages)
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: (root.modalItem && Array.isArray(root.modalItem.missingPackages)) ? root.modalItem.missingPackages.join("  ") : ""
                    color: Theme.textMuted
                    font.family: Theme.fontMono
                    font.pixelSize: 11
                    wrapMode: Text.WordWrap
                }
            }
        }

        footer: RowLayout {
            width: parent.width
            spacing: Theme.controlSpacing

            Item { Layout.fillWidth: true }

            UI.Button {
                text: "Cancel"
                variant: "secondary"
                onClicked: root.closeModal()
            }

            UI.Button {
                visible: root.modalHasRemovableDeps
                text: "Remove Module Only"
                variant: "secondary"
                onClicked: root.confirmRemoveModule(false)
            }

            UI.Button {
                text: root.modalHasRemovableDeps
                    ? "Remove & Uninstall Packages"
                    : (root.modalKind === "deps" ? "Install & Continue" : (root.modalKind === "install" ? "Install" : "Remove"))
                variant: root.modalKind === "remove" ? "danger" : "primary"
                active: true
                onClicked: root.modalHasRemovableDeps ? root.confirmRemoveModule(true) : root.confirmModal()
            }
        }
    }

    // Root-hoisted Sudo Password Dialog (UI.Modal, z: 95)
    UI.Modal {
        id: authModal
        z: 95
        open: SoftwareService.authPromptOpen
        cardWidth: 400
        title: SoftwareService.authPromptTitle
        subtitle: SoftwareService.authPromptDesc
        cancelText: "Cancel"
        confirmText: SoftwareService.authPromptActionLabel
        errorText: SoftwareService.authPromptError
        onClosed: SoftwareService.cancelAuthPrompt()
        onConfirmed: SoftwareService.submitAuthPassword(sudoPwdInput.text)

        Connections {
            target: SoftwareService
            function onAuthPromptOpenChanged() {
                sudoPwdInput.text = "";
                if (SoftwareService.authPromptOpen) {
                    sudoPwdInput.forceFocus();
                }
            }
        }

        UI.InputField {
            id: sudoPwdInput
            password: true
            clearable: false
            surface: "pill"
            fieldHeight: 38
            radius: 9
            fontSize: 13
            iconName: "lock"
            placeholder: "Enter sudo password..."
            onAccepted: SoftwareService.submitAuthPassword(sudoPwdInput.text)
            onEscapePressed: SoftwareService.cancelAuthPrompt()
        }
    }
}
