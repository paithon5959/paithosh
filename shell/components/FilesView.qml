import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell.Io
import ".."
import "common"
import "ui" as UI
import "../services"

FocusScope {
    id: root
    required property var shellState

    implicitWidth: 880
    implicitHeight: 540

    // Picker mode configuration
    property bool isPicker: false
    property string pickerActionMode: "upload" // "upload" | "download"
    property bool pickerMultiple: false
    property bool pickerDirectory: false
    property string pickerTitle: "File Chooser"
    property string pickerSubtitle: "xdg-desktop-portal"
    property string pickerBadgeText: "Upload (Open File)"
    property string pickerAcceptLabel: ""
    property var pickerFilters: []
    property string filterType: "all" // "all" | "image" | "document" | "code" | "archive" | "media" | "portal"
    property int activePortalFilterIdx: -1
    property var selectedPaths: []
    property var _selectedSet: ({})
    property bool previewDismissed: false
    property int _previewSeq: 0
    property var _previewDisplayItem: null
    property string _previewDisplayLabel: ""
    property string _previewDisplayMode: ""
    property string _previewMediaSource: ""
    property string _previewText: ""
    property bool filterMenuOpen: false

    // Extendable preview handler registry: add a FileService.classifyType() key
    // with { label, mode, load(item, done) } to support more file types later.
    readonly property var previewHandlers: ({
        image: {
            label: "Image",
            mode: "image",
            load: (item, done) => done({ source: FileService.fileUrl(item.path) })
        },
        video: {
            label: "Video",
            mode: "video",
            load: (item, done) => FileService.requestVideoThumb(item.path, (url) => done({ source: url }))
        },
        music: {
            label: "Audio",
            mode: "audio",
            load: (item, done) => done({ source: FileService.fileUrl(item.path) })
        }
    })

    function previewHandlerFor(item) {
        return (item && item.type && previewHandlers[item.type]) ? previewHandlers[item.type] : null;
    }

    readonly property var previewItem: selectedPaths.length === 1 ? getPrimarySelectedItem() : null
    readonly property var activePreviewHandler: previewHandlerFor(previewItem)
    readonly property bool showPreviewPanel: !archiverActive && activePreviewHandler !== null && !previewDismissed

    onSelectedPathsChanged: {
        const m = {};
        for (let i = 0; i < selectedPaths.length; ++i) m[selectedPaths[i]] = true;
        _selectedSet = m;
        previewDismissed = false;
    }

    onPreviewItemChanged: {
        const item = previewItem;
        const handler = previewHandlerFor(item);
        const seq = ++_previewSeq;
        if (!handler) return;
        _previewDisplayItem = item;
        _previewDisplayLabel = handler.label || item.type;
        _previewDisplayMode = handler.mode || "image";
        _previewMediaSource = "";
        _previewText = "";
        handler.load(item, (res) => {
            if (!root || seq !== root._previewSeq) return;
            if (res && res.source !== undefined) root._previewMediaSource = String(res.source || "");
            if (res && res.text !== undefined) root._previewText = String(res.text || "");
        });
    }

    onShowPreviewPanelChanged: {
        if (showPreviewPanel && !isListView && lastSelectedIdx >= 0) {
            Qt.callLater(() => {
                if (root && root.showPreviewPanel && !root.isListView && root.lastSelectedIdx >= 0 && root.lastSelectedIdx < viewModel.count) {
                    filesGrid.forceLayout();
                    filesGrid.positionViewAtIndex(root.lastSelectedIdx, GridView.Contain);
                }
            });
        }
    }

    signal pickerSubmitted(var paths)
    signal pickerCancelled()

    // Filesystem & view state
    property string currentPath: FileService.homeDir
    property string virtualMode: "" // "" | "recent" | "starred"
    property var currentItems: []
    property var history: [FileService.homeDir]
    property int historyIdx: 0
    property bool isListView: false
    property bool showHidden: false
    property string sortBy: "name" // "name" | "mtime" | "size" | "type"
    property bool sortAsc: true
    property string revealFlashPath: ""
    property real revealFlashStrength: 0.0

    SequentialAnimation {
        id: revealFlashAnim
        alwaysRunToEnd: false
        NumberAnimation {
            target: root
            property: "revealFlashStrength"
            from: 0.0
            to: 1.0
            duration: Math.max(80, Math.round((Theme.reduceMotion ? 90 : 180) / Math.max(0.1, Theme.speedMultiplier)))
            easing.type: Easing.OutCubic
        }
        PauseAnimation {
            duration: Math.max(80, Math.round((Theme.reduceMotion ? 320 : 260) / Math.max(0.1, Theme.speedMultiplier)))
        }
        NumberAnimation {
            target: root
            property: "revealFlashStrength"
            to: Theme.reduceMotion ? 0.55 : 0.42
            duration: Math.max(80, Math.round((Theme.reduceMotion ? 100 : 200) / Math.max(0.1, Theme.speedMultiplier)))
            easing.type: Easing.OutCubic
        }
        NumberAnimation {
            target: root
            property: "revealFlashStrength"
            to: Theme.reduceMotion ? 0.55 : 1.0
            duration: Math.max(80, Math.round((Theme.reduceMotion ? 10 : 190) / Math.max(0.1, Theme.speedMultiplier)))
            easing.type: Easing.OutCubic
        }
        PauseAnimation {
            duration: Math.max(120, Math.round((Theme.reduceMotion ? 260 : 520) / Math.max(0.1, Theme.speedMultiplier)))
        }
        NumberAnimation {
            target: root
            property: "revealFlashStrength"
            to: 0.0
            duration: Math.max(120, Math.round((Theme.reduceMotion ? 180 : 520) / Math.max(0.1, Theme.speedMultiplier)))
            easing.type: Easing.OutCubic
        }
        onStopped: {
            if (root.revealFlashStrength <= 0.01) root.revealFlashPath = "";
        }
    }

    function revealAndHighlightPath(want) {
        if (!want || want === "") return;
        const list = root.visibleItems || [];
        let foundIdx = -1;
        for (let i = 0; i < list.length; ++i) {
            if (list[i].path === want) {
                foundIdx = i;
                break;
            }
        }
        if (foundIdx < 0) return;
        root.selectedPaths = [want];
        root.lastSelectedIdx = foundIdx;
        root.revealFlashPath = want;
        revealFlashAnim.stop();
        root.revealFlashStrength = 0.0;
        revealFlashAnim.restart();
        Qt.callLater(() => {
            if (!root || root.revealFlashPath !== want) return;
            if (root.isListView && filesList && foundIdx < viewModel.count) {
                filesList.forceLayout();
                filesList.positionViewAtIndex(foundIdx, ListView.Center);
            } else if (!root.isListView && filesGrid && foundIdx < viewModel.count) {
                filesGrid.forceLayout();
                filesGrid.positionViewAtIndex(foundIdx, GridView.Center);
            }
        });
    }
    property string searchQuery: ""
    property bool isDeepSearch: false
    property var _rankedLocalItems: null
    property var _rankedArchiveItems: null
    property bool _searchSortOverridden: false
    property int _localSearchSeq: 0
    property int lastSelectedIdx: -1
    property string statusMessage: ""
    property var undoStack: []
    property bool _undoBusy: false
    property string loadError: ""
    property string diskInfo: ""
    property bool isLoading: true
    property bool _hasLoadedOnce: false
    property int _navSeq: 0

    readonly property bool _isDetachedWindow: Boolean(root.shellState && (root.shellState.isDetached("files") || root.shellState.isDetached("picker")))
    readonly property int _appBottomRadius: _isDetachedWindow ? 13 : ((!root.shellState || root.shellState.barPosition !== "bottom") ? 17 : 0)
    readonly property int _appTopRadius: (!_isDetachedWindow && root.shellState && root.shellState.barPosition === "bottom") ? 17 : 0

    // Collapsible sidebar groups
    property bool placesOpen: true
    property bool devicesOpen: true
    property bool libraryOpen: true

    // Real transfer progress state
    property bool transferActive: false
    property string transferLabel: ""
    property string transferSub: ""
    property int transferPct: 0
    property string transferDestDir: ""
    property double transferBaselineBytes: 0
    property double transferTotalBytes: 0

    // Inline path editing
    property bool pathEditing: false

    // Archiver & Password modal state
    property bool archiverActive: false
    property bool archiverLoading: false
    property string archiverArchivePath: ""
    property string archiverArchiveName: ""
    property var archiverEntries: []
    property string archiverError: ""
    property int _archiveSeq: 0

    readonly property var filteredArchiveEntries: {
        const list = archiverEntries || [];
        const q = searchQuery.trim();
        if (q === "") return list;
        return _rankedArchiveItems || [];
    }

    property bool passwordOpen: false
    property string passwordAction: "extract" // "extract" | "inspect"
    property string passwordTargetPath: ""
    property string passwordTargetName: ""
    property string passwordError: ""
    property string _archivePassword: ""

    // Input modal state ("mkdir" | "mkfile" | "rename")
    property bool inputModalOpen: false
    property string inputModalMode: ""
    property string inputModalTitle: ""
    property string inputModalValue: ""
    property string inputModalTargetPath: ""
    property string inputModalError: ""

    // Confirm modal state ("trash" | "permanent" | "empty_trash" | "overwrite")
    property bool confirmOpen: false
    property string confirmMode: "trash"
    property var confirmPaths: []
    property string confirmTitle: ""
    property string confirmLabel: ""
    property string confirmSub: ""

    // Compress modal state
    property bool compressOpen: false
    property var compressItemsList: []
    property string compressFormat: "zip"
    property string compressLevel: "normal"
    property string compressError: ""
    property bool compressPwdExpanded: false
    readonly property bool compressSupportsPassword: compressFormat === "zip" || compressFormat === "7z"
    readonly property bool compressSupportsLevel: compressFormat !== "tar"

    // Properties modal state
    property bool propsOpen: false
    property string propsName: ""
    property string propsPath: ""
    property var propsData: null

    // Built-in media viewer state (image & video)
    property bool viewerOpen: false
    property var viewerItems: []
    property int viewerIndex: -1
    property int viewerStepDir: 0
    readonly property var viewerItem: (viewerIndex >= 0 && viewerIndex < viewerItems.length) ? viewerItems[viewerIndex] : null

    readonly property bool isInTrash: virtualMode === "" && (currentPath === FileService.trashDir || currentPath.startsWith(FileService.trashDir + "/"))
    readonly property bool anyModalOpen: passwordOpen || inputModalOpen || confirmOpen || compressOpen || propsOpen || viewerOpen

    readonly property var libraryItems: [
        { key: "recent", label: "Recent", icon: "clock" },
        { key: "starred", label: "Starred", icon: "star" }
    ]

    readonly property var breadcrumbSegments: {
        let segs = [];
        if (virtualMode === "home") {
            segs = [{ label: "Overview", path: "", clickable: false }];
        } else if (virtualMode === "recent") {
            segs = [{ label: "Recent Files", path: "", clickable: false }];
        } else if (virtualMode === "starred") {
            segs = [{ label: "Starred Items", path: "", clickable: false }];
        } else if (currentPath === FileService.trashDir) {
            segs = [{ label: "Trash", path: FileService.trashDir, clickable: true }];
        } else {
            let rel = "";
            if (currentPath === FileService.homeDir || currentPath.startsWith(FileService.homeDir + "/")) {
                segs.push({ label: "~", path: FileService.homeDir, clickable: true });
                rel = currentPath.slice(FileService.homeDir.length);
            } else {
                segs.push({ label: "/", path: "/", clickable: true });
                rel = currentPath === "/" ? "" : currentPath;
            }
            const parts = rel.split("/").filter(Boolean);
            let acc = segs[0].path;
            for (let i = 0; i < parts.length; ++i) {
                acc = (acc === "/" ? "" : acc) + "/" + parts[i];
                segs.push({ label: parts[i], path: acc, clickable: true });
            }
        }
        if (archiverActive && archiverArchiveName !== "") {
            segs.push({ label: archiverArchiveName, path: "", clickable: false, isArchive: true });
        }
        if (segs.length > 4) {
            return [
                segs[0],
                { label: "…", path: "", clickable: false },
                segs[segs.length - 2],
                segs[segs.length - 1]
            ];
        }
        return segs;
    }

    readonly property string activeFilterLabel: {
        if (filterType === "portal" && pickerFilters && activePortalFilterIdx >= 0 && activePortalFilterIdx < pickerFilters.length) {
            return pickerFilters[activePortalFilterIdx].label;
        }
        if (filterType === "image") return "Images (*.png, *.jpg, *.webp)";
        if (filterType === "document") return "Documents (*.pdf, *.txt, *.md)";
        if (filterType === "code") return "Config & Code (*.qml, *.py, *.json)";
        if (filterType === "archive") return "Archives (*.pak, *.zip, *.tar, *.7z)";
        if (filterType === "media") return "Audio & Video";
        return "All Files (*.*)";
    }

    function _runLocalSearch() {
        const q = searchQuery.trim();
        _localSearchSeq += 1;
        const seq = _localSearchSeq;

        if (q === "") {
            SearchService.cancel("files-local");
            SearchService.cancel("files-archive");
            _rankedLocalItems = null;
            _rankedArchiveItems = null;
            return;
        }

        if (archiverActive) {
            const list = archiverEntries || [];
            const byId = {};
            const reqItems = [];
            for (let i = 0; i < list.length; ++i) {
                const id = String(i);
                byId[id] = list[i];
                reqItems.push({ id: id, primary: String(list[i].name || ""), secondary: "", keywords: "" });
            }
            SearchService.rank("files-archive", q, reqItems, 0, function(hits) {
                if (seq !== root._localSearchSeq) return;
                const out = [];
                for (let i = 0; i < hits.length; ++i) {
                    const base = byId[hits[i].id];
                    if (base) out.push(base);
                }
                root._rankedArchiveItems = out;
            });
            return;
        }

        if (isDeepSearch) {
            SearchService.cancel("files-local");
            _rankedLocalItems = null;
            return;
        }

        const list = currentItems || [];
        if (list.length === 0) {
            _rankedLocalItems = [];
            return;
        }
        const byId = {};
        const reqItems = [];
        for (let i = 0; i < list.length; ++i) {
            const it = list[i];
            const id = String(i);
            byId[id] = it;
            reqItems.push({
                id: id,
                primary: String(it.name || ""),
                secondary: String(it.relPath || ""),
                keywords: String(it.type || "")
            });
        }
        SearchService.rank("files-local", q, reqItems, 0, function(hits) {
            if (seq !== root._localSearchSeq) return;
            const out = [];
            for (let i = 0; i < hits.length; ++i) {
                const h = hits[i];
                const base = byId[h.id];
                if (!base) continue;
                const copy = Object.assign({}, base);
                copy.searchScore = h.score;
                copy.highlightRanges = h.ranges || [];
                out.push(copy);
            }
            root._rankedLocalItems = out;
        });
    }

    onSearchQueryChanged: {
        _searchSortOverridden = false;
        _runLocalSearch();
    }
    onCurrentItemsChanged: _runLocalSearch()
    onIsDeepSearchChanged: {
        _searchSortOverridden = false;
        _runLocalSearch();
    }
    onArchiverActiveChanged: _runLocalSearch()
    onArchiverEntriesChanged: _runLocalSearch()
    onSortByChanged: {
        if (searchQuery.trim() !== "" || isDeepSearch) _searchSortOverridden = true;
    }
    onSortAscChanged: {
        if (searchQuery.trim() !== "" || isDeepSearch) _searchSortOverridden = true;
    }

    readonly property var visibleItems: {
        const q = searchQuery.trim();
        const isSearching = isDeepSearch || q !== "";
        const source = (!isDeepSearch && q !== "") ? (_rankedLocalItems || []) : (currentItems || []);
        const applyTypeFilter = isPicker && filterType !== "all";
        const out = [];
        for (let i = 0; i < source.length; ++i) {
            const it = source[i];
            if (applyTypeFilter && it.type !== "folder" && !matchesActiveFilter(it)) continue;
            out.push(it);
        }
        if (isSearching && !_searchSortOverridden) {
            return out;
        }
        return FileService.sortItems(out, sortBy, sortAsc);
    }

    ListModel {
        id: viewModel
    }

    ListModel {
        id: emptyModel
    }

    // Tab state (Manager mode only, synced with FileService for Island <-> Detached persistence)
    ListModel {
        id: tabsModel
    }
    property int activeTabIndex: 0
    property bool _switchingTab: false

    function tabMetaFor(path, vMode) {
        if (vMode === "home") return { label: "Overview", icon: "layout" };
        if (vMode === "recent") return { label: "Recent", icon: "clock" };
        if (vMode === "starred") return { label: "Starred", icon: "star" };
        const p = path || FileService.homeDir;
        if (p === FileService.homeDir) return { label: "Home", icon: "home" };
        if (p === FileService.trashDir) return { label: "Trash", icon: "trash" };
        if (p === "/") return { label: "/", icon: "hard-drive" };
        const places = FileService.resolvedPlaces || [];
        for (let i = 0; i < places.length; ++i) {
            if (places[i].path === p) return { label: places[i].label, icon: places[i].icon || "folder" };
        }
        const drv = FileService.driveForPath(p);
        if (drv && drv.mountpoint === p) return { label: drv.label, icon: drv.icon || "usb" };
        const parts = p.split("/").filter(Boolean);
        return { label: parts.length > 0 ? parts[parts.length - 1] : "/", icon: "folder" };
    }

    function _makeTabObj(targetPath, vMode) {
        const p = expandUserPath(targetPath || FileService.homeDir);
        const vm = vMode || "";
        return {
            id: FileService._nextTabId++,
            path: p,
            virtualMode: vm,
            history: [p],
            historyIdx: 0,
            searchQuery: "",
            isDeepSearch: false
        };
    }

    function _toTabRow(t) {
        const m = tabMetaFor(t.path, t.virtualMode);
        return {
            tabId: Number(t.id),
            label: String(m.label),
            icon: String(m.icon),
            path: String(t.path || ""),
            virtualMode: String(t.virtualMode || "")
        };
    }

    function syncActiveTab() {
        if (isPicker || _switchingTab) return;
        const list = FileService.tabs || [];
        if (activeTabIndex < 0 || activeTabIndex >= list.length) return;
        const cur = list[activeTabIndex];
        cur.path = currentPath;
        cur.virtualMode = virtualMode;
        cur.history = (history || [currentPath]).slice();
        cur.historyIdx = historyIdx;
        cur.searchQuery = searchQuery;
        cur.isDeepSearch = isDeepSearch;
        if (activeTabIndex < tabsModel.count) {
            const m = tabMetaFor(cur.path, cur.virtualMode);
            if (tabsModel.get(activeTabIndex).label !== m.label) tabsModel.setProperty(activeTabIndex, "label", m.label);
            if (tabsModel.get(activeTabIndex).icon !== m.icon) tabsModel.setProperty(activeTabIndex, "icon", m.icon);
            if (tabsModel.get(activeTabIndex).path !== cur.path) tabsModel.setProperty(activeTabIndex, "path", cur.path);
            if (tabsModel.get(activeTabIndex).virtualMode !== cur.virtualMode) tabsModel.setProperty(activeTabIndex, "virtualMode", cur.virtualMode);
        }
    }

    function initTabs() {
        if (isPicker) return;
        let list = (FileService.tabs || []).slice();
        const start = FileService.lastPath || FileService.homeDir;
        if (list.length === 0) {
            list = [_makeTabObj(start, "home")];
            FileService.tabs = list;
            FileService.activeTabIndex = 0;
        }
        const idx = Math.max(0, Math.min(FileService.activeTabIndex || 0, list.length - 1));
        FileService.activeTabIndex = idx;
        tabsModel.clear();
        for (let i = 0; i < list.length; ++i) {
            tabsModel.append(_toTabRow(list[i]));
        }
        activeTabIndex = idx;
        if (FileService.pendingSelectPath !== "") {
            const t = list[idx];
            t.path = start;
            t.virtualMode = "";
            if (t.history[t.historyIdx] !== start) {
                t.history = t.history.slice(0, t.historyIdx + 1);
                t.history.push(start);
                t.historyIdx = t.history.length - 1;
            }
            const m = tabMetaFor(start, "");
            tabsModel.setProperty(idx, "label", m.label);
            tabsModel.setProperty(idx, "icon", m.icon);
            tabsModel.setProperty(idx, "path", start);
            tabsModel.setProperty(idx, "virtualMode", "");
        }
        _applyTabAt(idx);
    }

    function _applyTabAt(idx) {
        const list = FileService.tabs || [];
        if (idx < 0 || idx >= list.length) return;
        const t = list[idx];
        _switchingTab = true;
        activeTabIndex = idx;
        FileService.activeTabIndex = idx;
        archiverActive = false;
        pathEditing = false;
        loadError = "";
        selectedPaths = [];
        lastSelectedIdx = -1;
        currentPath = t.path || FileService.homeDir;
        virtualMode = t.virtualMode || "";
        history = (t.history && t.history.length > 0) ? t.history.slice() : [currentPath];
        historyIdx = Math.max(0, Math.min(t.historyIdx || 0, history.length - 1));
        searchQuery = t.searchQuery || "";
        isDeepSearch = Boolean(t.isDeepSearch);
        if (searchField && searchField.liveText !== searchQuery) {
            if (searchField.preeditText.length > 0 && typeof Qt !== "undefined" && Qt.inputMethod) {
                Qt.inputMethod.reset();
            }
            searchField.text = searchQuery;
        }
        _switchingTab = false;
        if (virtualMode === "") FileService.lastPath = currentPath;
        if (isDeepSearch && searchQuery.trim() !== "" && virtualMode === "") {
            runDeepSearch();
        } else {
            refreshCurrent();
        }
        if (tabList) Qt.callLater(() => { if (tabList && idx < tabsModel.count) tabList.positionViewAtIndex(idx, ListView.Contain); });
    }

    function switchTab(idx) {
        if (isPicker) return;
        const list = FileService.tabs || [];
        if (idx < 0 || idx >= list.length || idx === activeTabIndex) return;
        syncActiveTab();
        _applyTabAt(idx);
    }

    function openTab(targetPath, vMode, activate) {
        if (isPicker) return;
        syncActiveTab();
        const t = _makeTabObj(targetPath || currentPath || FileService.homeDir, vMode || "");
        const list = (FileService.tabs || []).slice();
        list.push(t);
        FileService.tabs = list;
        tabsModel.append(_toTabRow(t));
        const newIdx = list.length - 1;
        if (activate !== false) {
            _applyTabAt(newIdx);
        } else if (tabList) {
            Qt.callLater(() => { if (tabList && newIdx < tabsModel.count) tabList.positionViewAtIndex(newIdx, ListView.Contain); });
        }
    }

    function closeTab(idx) {
        if (isPicker) return;
        const list = (FileService.tabs || []).slice();
        if (list.length <= 1 || idx < 0 || idx >= list.length) return;
        if (idx === activeTabIndex) syncActiveTab();
        list.splice(idx, 1);
        FileService.tabs = list;
        tabsModel.remove(idx, 1);
        if (idx === activeTabIndex) {
            _applyTabAt(Math.min(idx, list.length - 1));
        } else if (idx < activeTabIndex) {
            activeTabIndex = activeTabIndex - 1;
            FileService.activeTabIndex = activeTabIndex;
        }
    }

    function closeOtherTabs(keepIdx) {
        if (isPicker) return;
        const list = (FileService.tabs || []).slice();
        if (list.length <= 1 || keepIdx < 0 || keepIdx >= list.length) return;
        syncActiveTab();
        const kept = list[keepIdx];
        for (let i = tabsModel.count - 1; i >= 0; --i) {
            if (i !== keepIdx) tabsModel.remove(i, 1);
        }
        FileService.tabs = [kept];
        if (activeTabIndex !== keepIdx) {
            _applyTabAt(0);
        } else {
            activeTabIndex = 0;
            FileService.activeTabIndex = 0;
        }
    }

    function nextTab() {
        if (isPicker || tabsModel.count <= 1) return;
        switchTab((activeTabIndex + 1) % tabsModel.count);
    }

    function prevTab() {
        if (isPicker || tabsModel.count <= 1) return;
        switchTab((activeTabIndex - 1 + tabsModel.count) % tabsModel.count);
    }

    function openTabContextMenu(srcItem, mouse, tabIdx) {
        if (isPicker) return;
        const list = FileService.tabs || [];
        if (tabIdx < 0 || tabIdx >= list.length) return;
        const pt = srcItem.mapToItem(root, mouse.x, mouse.y);
        const t = list[tabIdx];
        ctxMenu.menuWidth = 200;
        ctxMenu.openAt(pt.x, pt.y, [
            { text: "Duplicate Tab", iconName: "copy", action: () => openTab(t.path, t.virtualMode, true) },
            { separator: true },
            { text: "Close Tab", iconName: "close", shortcut: "Ctrl+W", enabled: list.length > 1, action: () => closeTab(tabIdx) },
            { text: "Close Other Tabs", iconName: "close", enabled: list.length > 1, action: () => closeOtherTabs(tabIdx) }
        ]);
    }

    property string _lastModelContext: ""
    property bool _transitionsEnabled: false

    Timer {
        id: animEnableTimer
        interval: 60
        repeat: false
        onTriggered: if (root) root._transitionsEnabled = true
    }

    function _toRowObj(it) {
        const rawName = String(it.name || "");
        const ranges = Array.isArray(it.highlightRanges) ? it.highlightRanges : [];
        return {
            name: rawName,
            displayHtml: ranges.length > 0 ? SearchService.highlightHtml(rawName, ranges, Theme.accent) : "",
            path: String(it.path || ""),
            parentDir: String(it.parentDir || ""),
            relPath: String(it.relPath || ""),
            type: String(it.type || "file"),
            size: Number(it.size || 0),
            mtime: Number(it.mtime || 0),
            modifiedText: String(it.modifiedText || ""),
            meta: String(it.meta || "")
        };
    }

    function syncViewModel() {
        const nextList = visibleItems || [];
        const sortTag = (isDeepSearch || searchQuery.trim() !== "") && !_searchSortOverridden ? "rel" : (sortBy + ":" + (sortAsc ? "a" : "d"));
        const ctx = virtualMode + "::" + currentPath + "::" + (isDeepSearch ? "deep" : "dir") + "::" + (isListView ? "list" : "grid") + "::" + sortTag;
        if (_lastModelContext !== ctx || (viewModel.count === 0 && nextList.length > 0)) {
            const contextChanged = _lastModelContext !== ctx;
            _lastModelContext = ctx;
            _transitionsEnabled = false;
            viewModel.clear();
            for (let i = 0; i < nextList.length; ++i) {
                viewModel.append(_toRowObj(nextList[i]));
            }
            if (contextChanged) {
                if (filesGrid) filesGrid.contentY = 0;
                if (filesList) filesList.contentY = 0;
            }
            animEnableTimer.interval = 60;
            animEnableTimer.restart();
            return;
        }

        // Build lookup set of target paths
        const nextSet = {};
        for (let i = 0; i < nextList.length; ++i) {
            nextSet[nextList[i].path] = true;
        }

        // 1. Remove items no longer in nextList (triggers remove + displaced slide-up)
        for (let i = viewModel.count - 1; i >= 0; --i) {
            const p = viewModel.get(i).path;
            if (!nextSet[p]) {
                viewModel.remove(i, 1);
            }
        }

        // 2. Insert new items & reorder existing items (O(N) fast-path + index map)
        const idxByPath = {};
        for (let k = 0; k < viewModel.count; ++k) idxByPath[viewModel.get(k).path] = k;
        for (let i = 0; i < nextList.length; ++i) {
            const target = nextList[i];
            let foundIdx = -1;
            if (i < viewModel.count && viewModel.get(i).path === target.path) {
                foundIdx = i;
            } else {
                const candidate = idxByPath[target.path];
                if (candidate !== undefined && candidate >= i) {
                    foundIdx = candidate;
                } else {
                    for (let j = i; j < viewModel.count; ++j) {
                        if (viewModel.get(j).path === target.path) { foundIdx = j; break; }
                    }
                }
            }
            if (foundIdx === -1) {
                viewModel.insert(i, _toRowObj(target));
            } else {
                if (foundIdx !== i) {
                    viewModel.move(foundIdx, i, 1);
                }
                const cur = viewModel.get(i);
                const nextHtml = (Array.isArray(target.highlightRanges) && target.highlightRanges.length > 0)
                    ? SearchService.highlightHtml(String(target.name || ""), target.highlightRanges, Theme.accent)
                    : "";
                if (cur.name !== target.name) viewModel.setProperty(i, "name", String(target.name || ""));
                if (cur.displayHtml !== nextHtml) viewModel.setProperty(i, "displayHtml", nextHtml);
                if (cur.size !== Number(target.size || 0)) viewModel.setProperty(i, "size", Number(target.size || 0));
                if (cur.mtime !== Number(target.mtime || 0)) viewModel.setProperty(i, "mtime", Number(target.mtime || 0));
                if (cur.modifiedText !== String(target.modifiedText || "")) viewModel.setProperty(i, "modifiedText", String(target.modifiedText || ""));
                if (cur.meta !== String(target.meta || "")) viewModel.setProperty(i, "meta", String(target.meta || ""));
            }
        }
    }

    onVisibleItemsChanged: syncViewModel()
    onIsListViewChanged: syncViewModel()

    readonly property bool canPickerSubmit: {
        if (!isPicker) return false;
        if (pickerDirectory) return true;
        if (pickerMultiple && selectedPaths.length > 0) return true;
        return nameField.text.trim() !== "";
    }

    function matchesPortalPatterns(item, patterns) {
        if (!patterns || patterns.length === 0) return true;
        const name = (item.name || "").toLowerCase();
        for (let i = 0; i < patterns.length; ++i) {
            const p = patterns[i];
            if (!p) continue;
            const pat = String(p.pattern || "").trim().toLowerCase();
            if (!pat || pat === "*" || pat === "*.*" || pat === "*/*") return true;
            if (p.kind === 1) {
                if (pat.startsWith("image/") && item.type === "image") return true;
                if (pat.startsWith("video/") && item.type === "video") return true;
                if (pat.startsWith("audio/") && item.type === "music") return true;
                if (pat.startsWith("text/") && (item.type === "code" || item.type === "document")) return true;
                if (pat === "application/pdf" && name.endsWith(".pdf")) return true;
                if ((pat === "application/zip" || pat.indexOf("compressed") !== -1 || pat.indexOf("archive") !== -1) && item.type === "archive") return true;
            } else {
                const regexStr = "^" + pat.replace(/[.+^${}()|[\]\\]/g, "\\$&").replace(/\*/g, ".*").replace(/\?/g, ".") + "$";
                try {
                    if (new RegExp(regexStr, "i").test(name)) return true;
                } catch (e) {}
            }
        }
        return false;
    }

    function matchesActiveFilter(item) {
        if (filterType === "all") return true;
        if (filterType === "portal" && pickerFilters && activePortalFilterIdx >= 0 && activePortalFilterIdx < pickerFilters.length) {
            return matchesPortalPatterns(item, pickerFilters[activePortalFilterIdx].patterns);
        }
        if (filterType === "media") return item.type === "music" || item.type === "video";
        return item.type === filterType;
    }

    function isPathSelected(path) {
        return Boolean(_selectedSet[path]);
    }

    function getSelectedItems() {
        const list = visibleItems || [];
        const out = [];
        for (let i = 0; i < list.length; ++i) {
            if (_selectedSet[list[i].path]) out.push(list[i]);
        }
        return out;
    }

    function getPrimarySelectedItem() {
        const list = visibleItems || [];
        for (let i = 0; i < list.length; ++i) {
            if (_selectedSet[list[i].path]) return list[i];
        }
        return null;
    }

    function selectedTotalBytes() {
        const sel = getSelectedItems();
        let sum = 0;
        let hasFiles = false;
        for (let i = 0; i < sel.length; ++i) {
            if (sel[i].type !== "folder" && sel[i].size > 0) {
                sum += sel[i].size;
                hasFiles = true;
            }
        }
        return hasFiles ? FileService.formatSize(sum) : "";
    }

    function displayPath(p) {
        if (!p) return "~";
        if (p === FileService.homeDir) return "~";
        if (p.startsWith(FileService.homeDir + "/")) return "~" + p.slice(FileService.homeDir.length);
        return p;
    }

    function expandUserPath(raw) {
        const s = String(raw || "").trim();
        if (!s || s === "~") return FileService.homeDir;
        if (s.startsWith("~/")) return FileService.homeDir + s.slice(1);
        return s;
    }

    function iconFor(type) {
        return FileService.iconForType(type);
    }

    function iconColorFor(type) {
        const a = Theme.accent;
        const t = Theme.text;
        const mono = a.hslSaturation < 0.08;
        if (mono) {
            if (type === "folder") return t;
            if (type === "code" || type === "image" || type === "video" || type === "music") return Qt.rgba(t.r, t.g, t.b, 0.88);
            if (type === "archive" || type === "document") return Qt.rgba(t.r, t.g, t.b, 0.78);
            return Theme.textSub;
        }
        const s = Math.min(0.45, Math.max(0.24, a.hslSaturation * 0.88));
        if (type === "folder") return a;
        if (type === "code") return Qt.hsla((a.hslHue + 0.05) % 1.0, s, 0.76, 1.0);
        if (type === "image") return Qt.hsla((a.hslHue + 0.90) % 1.0, s, 0.76, 1.0);
        if (type === "video") return Qt.hsla((a.hslHue + 0.14) % 1.0, s, 0.75, 1.0);
        if (type === "music") return Qt.hsla((a.hslHue + 0.80) % 1.0, s, 0.75, 1.0);
        if (type === "archive") return Qt.hsla(0.10, s, 0.74, 1.0);
        if (type === "document") return Qt.rgba(t.r * 0.74 + a.r * 0.26, t.g * 0.74 + a.g * 0.26, t.b * 0.74 + a.b * 0.26, 0.95);
        return Qt.rgba(t.r, t.g, t.b, 0.74);
    }

    function refreshCurrent() {
        if (archiverActive && archiverArchivePath !== "") {
            openArchiveInspector({ path: archiverArchivePath, name: archiverArchiveName }, _archivePassword);
            return;
        }
        if (virtualMode === "home") {
            loadHome();
            return;
        }
        if (virtualMode === "recent") {
            loadRecent();
            return;
        }
        if (virtualMode === "starred") {
            loadStarred();
            return;
        }
        const seq = ++_navSeq;
        isLoading = true;
        isDeepSearch = false;
        loadError = "";
        const target = currentPath;
        FileService.listDir(target, showHidden, (ok, items, err) => {
            if (!root || seq !== root._navSeq) return;
            root.isLoading = false;
            root._hasLoadedOnce = true;
            if (!ok) {
                root.currentItems = [];
                root.loadError = err || "Cannot open directory";
                root.statusMessage = root.loadError;
                return;
            }
            root.loadError = "";
            root.currentItems = items;
            root.statusMessage = items.length + (items.length === 1 ? " item" : " items");
            if (!root.isPicker && FileService.pendingSelectPath !== "") {
                const want = FileService.pendingSelectPath;
                FileService.pendingSelectPath = "";
                root.revealAndHighlightPath(want);
            }
            if (!root.isPicker) {
                FileService.getDiskUsage(target, (info) => {
                    if (root && seq === root._navSeq) root.diskInfo = info;
                });
            }
        });
    }

    // Live directory watcher (inotify via `paithosh dir-watch`) — active only while viewing a real directory
    readonly property bool _shouldWatchDir: root.visible
        && BackendService.ready
        && BackendService.available
        && virtualMode === ""
        && !archiverActive
        && !isDeepSearch
        && currentPath !== ""
    property string _watchedDirPath: ""

    function syncDirWatcher() {
        if (!_shouldWatchDir) {
            dirWatchStartTimer.stop();
            dirWatchRefreshTimer.stop();
            if (dirWatchProc.running) dirWatchProc.running = false;
            _watchedDirPath = "";
            return;
        }
        if (_watchedDirPath === currentPath && dirWatchProc.running) return;
        _watchedDirPath = currentPath;
        if (dirWatchProc.running) dirWatchProc.running = false;
        dirWatchStartTimer.restart();
    }

    on_ShouldWatchDirChanged: syncDirWatcher()
    onCurrentPathChanged: syncDirWatcher()

    Component.onDestruction: {
        dirWatchStartTimer.stop();
        dirWatchRefreshTimer.stop();
        if (dirWatchProc.running) dirWatchProc.running = false;
        if (shellState && shellState._vtestFilesView === root) shellState._vtestFilesView = null;
    }

    Timer {
        id: dirWatchStartTimer
        interval: 15
        repeat: false
        onTriggered: {
            if (!root._shouldWatchDir || root._watchedDirPath !== root.currentPath) return;
            dirWatchProc.command = BackendService.internalCmd("dir-watch", [root._watchedDirPath]);
            dirWatchProc.running = true;
        }
    }

    Timer {
        id: dirWatchRefreshTimer
        interval: 120
        repeat: false
        onTriggered: root.silentRefreshCurrent()
    }

    Process {
        id: dirWatchProc
        running: false
        stdout: SplitParser {
            onRead: (line) => {
                const msg = (line || "").trim();
                if (msg === "changed" || msg === "deleted") {
                    dirWatchRefreshTimer.restart();
                }
            }
        }
    }

    function silentRefreshCurrent() {
        if (!root.visible || virtualMode !== "" || archiverActive || isDeepSearch || isLoading || currentPath === "") return;
        const seq = _navSeq;
        const target = currentPath;
        FileService.listDir(target, showHidden, (ok, items, err) => {
            if (!root || seq !== root._navSeq || target !== root.currentPath || root.virtualMode !== "" || root.archiverActive || root.isDeepSearch) return;
            if (!ok) {
                root.currentItems = [];
                root.loadError = err || "Cannot open directory";
                root.statusMessage = root.loadError;
                return;
            }
            root.loadError = "";
            root.currentItems = items;
            if (root.selectedPaths.length > 0) {
                const validSet = {};
                for (let i = 0; i < items.length; ++i) validSet[items[i].path] = true;
                const kept = root.selectedPaths.filter(p => Boolean(validSet[p]));
                if (kept.length !== root.selectedPaths.length) {
                    root.selectedPaths = kept;
                    if (kept.length === 0) root.lastSelectedIdx = -1;
                }
            }
            if (!root.statusMessage || /^\d+ items?$/.test(root.statusMessage)) {
                root.statusMessage = items.length + (items.length === 1 ? " item" : " items");
            }
        });
    }

    function loadHome() {
        ++_navSeq;
        virtualMode = "home";
        archiverActive = false;
        isDeepSearch = false;
        loadError = "";
        isLoading = false;
        _hasLoadedOnce = true;
        selectedPaths = [];
        lastSelectedIdx = -1;
        currentItems = [];
        searchQuery = "";
        if (searchField && searchField.text !== "") searchField.text = "";
        syncActiveTab();
        if (homePageView) homePageView.refreshStorage();
        statusMessage = "Overview";
    }

    function loadRecent() {
        const seq = ++_navSeq;
        virtualMode = "recent";
        archiverActive = false;
        isDeepSearch = false;
        loadError = "";
        isLoading = true;
        selectedPaths = [];
        lastSelectedIdx = -1;
        currentItems = [];
        syncActiveTab();
        if (isPicker && pickerDirectory) nameField.text = "";
        FileService.listRecent((ok, items) => {
            if (!root || seq !== root._navSeq) return;
            isLoading = false;
            _hasLoadedOnce = true;
            currentItems = items || [];
            statusMessage = currentItems.length + " recent files";
        });
    }

    function loadStarred() {
        ++_navSeq;
        virtualMode = "starred";
        archiverActive = false;
        isDeepSearch = false;
        loadError = "";
        isLoading = false;
        _hasLoadedOnce = true;
        selectedPaths = [];
        lastSelectedIdx = -1;
        if (isPicker && pickerDirectory) nameField.text = "";
        const out = [];
        const stars = FileService.starredPaths || [];
        for (let i = 0; i < stars.length; ++i) {
            const p = stars[i];
            const slash = p.lastIndexOf("/");
            const name = slash >= 0 ? p.slice(slash + 1) : p;
            const parent = slash > 0 ? p.slice(0, slash) : "/";
            out.push({
                name: name,
                path: p,
                parentDir: parent,
                type: FileService.classifyType(name, "f"),
                size: 0,
                mtime: 0,
                modifiedText: "",
                isHidden: name.startsWith("."),
                meta: displayPath(parent)
            });
        }
        currentItems = out;
        syncActiveTab();
        statusMessage = out.length + " starred items";
    }

    function runDeepSearch() {
        const q = searchField.text.trim();
        if (virtualMode !== "" || q === "") return;
        const seq = ++_navSeq;
        isLoading = true;
        loadError = "";
        isDeepSearch = true;
        syncActiveTab();
        FileService.searchFiles(currentPath, q, showHidden, (ok, items, err) => {
            if (!root || seq !== root._navSeq) return;
            isLoading = false;
            _hasLoadedOnce = true;
            if (!ok) {
                loadError = err || "Search failed";
                currentItems = [];
                statusMessage = loadError;
                return;
            }
            currentItems = items;
            statusMessage = "Deep search: " + items.length + (items.length === 1 ? " match" : " matches");
        });
    }

    function navigateTo(rawPath) {
        const target = expandUserPath(rawPath);
        virtualMode = "";
        archiverActive = false;
        isDeepSearch = false;
        loadError = "";
        selectedPaths = [];
        lastSelectedIdx = -1;
        searchQuery = "";
        if (searchField && searchField.text !== "") searchField.text = "";
        if (isPicker && pickerDirectory) nameField.text = "";
        if (history[historyIdx] !== target) {
            const next = history.slice(0, historyIdx + 1);
            next.push(target);
            history = next;
            historyIdx = next.length - 1;
        }
        currentPath = target;
        currentItems = [];
        if (!isPicker) {
            FileService.lastPath = target;
            FileService.recordFolderVisit(target);
        }
        syncActiveTab();
        refreshCurrent();
    }

    function resetNavigation(startPath, initialName) {
        const target = expandUserPath(startPath || FileService.homeDir);
        virtualMode = "";
        archiverActive = false;
        isDeepSearch = false;
        loadError = "";
        selectedPaths = [];
        lastSelectedIdx = -1;
        if (isPicker && pickerDirectory) nameField.text = "";
        searchQuery = "";
        searchField.text = "";
        nameField.text = initialName || "";
        history = [target];
        historyIdx = 0;
        currentPath = target;
        currentItems = [];
        refreshCurrent();
    }

    function setSort(by, asc) {
        sortBy = by;
        sortAsc = asc;
        FileService.setSortPref(by, asc);
    }

    function toggleSortColumn(by) {
        if (sortBy === by) {
            setSort(by, !sortAsc);
        } else {
            setSort(by, by === "name" || by === "type");
        }
    }

    function handleItemClick(item, index, mouse) {
        if (!item) return;
        root.forceActiveFocus();
        const allowMulti = !isPicker || pickerMultiple;
        const mod = mouse ? mouse.modifiers : 0;
        const isCtrl = (mod & Qt.ControlModifier) !== 0;
        const isShift = (mod & Qt.ShiftModifier) !== 0;

        if (allowMulti && isShift && lastSelectedIdx >= 0 && lastSelectedIdx < visibleItems.length) {
            const lo = Math.min(lastSelectedIdx, index);
            const hi = Math.max(lastSelectedIdx, index);
            const next = isCtrl ? selectedPaths.slice() : [];
            for (let i = lo; i <= hi; ++i) {
                const p = visibleItems[i].path;
                if (next.indexOf(p) === -1) next.push(p);
            }
            selectedPaths = next;
        } else if (allowMulti && isCtrl) {
            const next = selectedPaths.slice();
            const idx = next.indexOf(item.path);
            if (idx === -1) next.push(item.path);
            else next.splice(idx, 1);
            lastSelectedIdx = index;
            selectedPaths = next;
        } else {
            lastSelectedIdx = index;
            selectedPaths = [item.path];
        }

        if (isPicker) {
            const selItems = getSelectedItems();
            if (pickerDirectory) {
                nameField.text = (item.type === "folder") ? item.name : "";
            } else if (selItems.length > 1) {
                const fileCount = selItems.filter(it => it.type !== "folder").length;
                nameField.text = fileCount > 1 ? (fileCount + " files selected") : (selItems[0].type !== "folder" ? selItems[0].name : "");
            } else if (item.type !== "folder") {
                nameField.text = item.name;
            }
        }
    }

    function handleItemRightClick(srcItem, mouse, item, index) {
        if (!item) return;
        if (!isPathSelected(item.path)) {
            lastSelectedIdx = index;
            selectedPaths = [item.path];
            if (isPicker && (pickerDirectory || item.type !== "folder")) {
                nameField.text = item.name;
            }
        }
        openContextMenu(srcItem, mouse, item);
    }

    function handleItemDoubleClick(item) {
        if (!item) return;
        if (item.type === "folder") {
            navigateTo(item.path);
            return;
        }
        if (isPicker) {
            selectedPaths = [item.path];
            nameField.text = item.name;
            submitPicker();
        } else {
            openItem(item);
        }
    }

    function submitPicker() {
        let paths = [];
        if (pickerDirectory) {
            const sel = getSelectedItems().filter(it => it.type === "folder");
            if (sel.length > 0) paths = sel.map(it => it.path);
            else paths = [currentPath];
        } else if (pickerMultiple && selectedPaths.length > 0) {
            const selFiles = getSelectedItems().filter(it => it.type !== "folder");
            if (selFiles.length > 0) paths = selFiles.map(it => it.path);
            else {
                const primary = getPrimarySelectedItem();
                if (primary && primary.type === "folder") {
                    navigateTo(primary.path);
                    return;
                }
            }
        }

        if (paths.length === 0) {
            const f = nameField.text.trim();
            if (f === "") return;
            const full = f.startsWith("/")
                ? f
                : ((currentPath === "/" ? "" : currentPath) + "/" + f);
            paths = [full];
        }

        if (pickerActionMode === "download" && paths.length === 1) {
            const targetName = paths[0].split("/").pop();
            const exists = (currentItems || []).some(it => it.name === targetName && it.type !== "folder");
            if (exists && !confirmOpen) {
                confirmMode = "overwrite";
                confirmPaths = paths;
                confirmTitle = "Replace Existing File?";
                confirmLabel = "\"" + targetName + "\" already exists in " + displayPath(currentPath) + ".";
                confirmSub = "Saving will overwrite its current contents.";
                confirmOpen = true;
                if (confirmLoader.item) confirmLoader.item.forceActiveFocus();
                return;
            }
        }
        pickerSubmitted(paths);
    }

    function goBack() {
        if (historyIdx > 0) {
            historyIdx--;
            virtualMode = "";
            archiverActive = false;
            isDeepSearch = false;
            selectedPaths = [];
            lastSelectedIdx = -1;
            searchQuery = "";
            if (searchField && searchField.text !== "") searchField.text = "";
            currentPath = history[historyIdx];
            currentItems = [];
            if (!isPicker) FileService.lastPath = currentPath;
            syncActiveTab();
            refreshCurrent();
        }
    }

    function goForward() {
        if (historyIdx < history.length - 1) {
            historyIdx++;
            virtualMode = "";
            archiverActive = false;
            isDeepSearch = false;
            selectedPaths = [];
            lastSelectedIdx = -1;
            searchQuery = "";
            if (searchField && searchField.text !== "") searchField.text = "";
            currentPath = history[historyIdx];
            currentItems = [];
            if (!isPicker) FileService.lastPath = currentPath;
            syncActiveTab();
            refreshCurrent();
        }
    }

    function goUp() {
        if (archiverActive) {
            archiverActive = false;
            return;
        }
        if (virtualMode !== "") {
            navigateTo(currentPath);
            return;
        }
        if (currentPath === "/" || !currentPath) return;
        const idx = currentPath.lastIndexOf("/");
        const parent = idx <= 0 ? "/" : currentPath.slice(0, idx);
        navigateTo(parent);
    }

    function startTransfer(label, sub, destDir, totalBytes) {
        transferLabel = label;
        transferSub = sub;
        transferDestDir = destDir || "";
        transferTotalBytes = totalBytes > 0 ? totalBytes : 0;
        transferPct = 12;
        transferActive = true;
        if (destDir && totalBytes > 0) {
            FileService.dirSize(destDir, (baseBytes) => {
                if (!root) return;
                transferBaselineBytes = baseBytes;
                transferPollTimer.restart();
            });
        } else {
            transferPollTimer.restart();
        }
    }

    function finishTransfer(finalSub) {
        transferPollTimer.stop();
        transferPct = 100;
        if (finalSub) transferSub = finalSub;
        transferHideTimer.restart();
    }

    Timer {
        id: transferPollTimer
        interval: 250
        repeat: true
        onTriggered: {
            if (root.transferTotalBytes > 0 && root.transferDestDir !== "") {
                FileService.dirSize(root.transferDestDir, (cur) => {
                    if (!root) return;
                    const delta = Math.max(0, cur - root.transferBaselineBytes);
                    const pct = Math.min(96, Math.max(15, Math.round((delta / root.transferTotalBytes) * 100)));
                    root.transferPct = pct;
                });
            } else {
                root.transferPct = Math.min(92, root.transferPct + 12);
            }
        }
    }

    Timer {
        id: transferHideTimer
        interval: 1500
        onTriggered: root.transferActive = false
    }

    function openItem(item) {
        if (!item) return;
        if (item.type === "folder") {
            navigateTo(item.path);
        } else if (item.type === "archive") {
            openArchiveInspector(item);
        } else if (item.type === "image" || item.type === "video" || item.type === "music") {
            openMediaViewer(item);
        } else {
            FileService.openFile(item.path);
        }
    }

    function openMediaViewer(item) {
        if (!item || (item.type !== "image" && item.type !== "video" && item.type !== "music")) return;
        const siblings = (visibleItems || []).filter(it => it && (it.type === "image" || it.type === "video" || it.type === "music"));
        let idx = siblings.findIndex(it => it.path === item.path);
        if (idx < 0) {
            viewerItems = [item];
            idx = 0;
        } else {
            viewerItems = siblings;
        }
        viewerStepDir = 0;
        viewerIndex = idx;
        viewerOpen = true;
    }

    function closeMediaViewer() {
        viewerOpen = false;
        root.forceActiveFocus();
    }

    function stepMediaViewer(delta) {
        const len = viewerItems ? viewerItems.length : 0;
        if (len <= 1) return;
        viewerStepDir = delta > 0 ? 1 : -1;
        viewerIndex = ((viewerIndex + delta) % len + len) % len;
        const cur = viewerItems[viewerIndex];
        if (cur && cur.path) selectedPaths = [cur.path];
    }

    function openArchiveInspector(item, password) {
        const seq = ++_archiveSeq;
        const pwd = password || "";
        archiverArchivePath = item.path;
        archiverArchiveName = item.name;
        archiverError = "";
        archiverEntries = [];
        archiverLoading = true;
        archiverActive = true;
        if (pwd === "") _archivePassword = "";
        selectedPaths = [];
        lastSelectedIdx = -1;
        FileService.inspectArchive(item.path, pwd, (ok, entries, err, needsPwd) => {
            if (!root || seq !== root._archiveSeq) return;
            archiverLoading = false;
            if (!ok && needsPwd) {
                archiverError = "Password required to inspect this archive";
                passwordAction = "inspect";
                passwordTargetPath = item.path;
                passwordTargetName = item.name;
                passwordError = pwd.length > 0 ? "Incorrect password" : "";
                passwordField.text = "";
                passwordOpen = true;
                passwordField.forceFocus();
                if (pwd.length > 0) pwdModal.shake();
                return;
            }
            if (!ok) {
                archiverError = err || "Unable to list archive (may be encrypted)";
                return;
            }
            _archivePassword = pwd;
            passwordOpen = false;
            archiverEntries = entries;
        });
    }

    function beginExtract(archivePath, archiveName, password) {
        startTransfer("Extracting " + archiveName, "To " + displayPath(currentPath), "", 0);
        FileService.extractArchive(archivePath, currentPath, password || "", (ok, outDir, errText, needsPwd) => {
            if (!root) return;
            if (!ok && needsPwd) {
                transferPollTimer.stop();
                transferActive = false;
                passwordAction = "extract";
                passwordTargetPath = archivePath;
                passwordTargetName = archiveName;
                passwordError = (password && password.length > 0) ? "Incorrect password" : "";
                passwordField.text = "";
                passwordOpen = true;
                passwordField.forceFocus();
                if (password && password.length > 0) pwdModal.shake();
                return;
            }
            if (!ok) {
                finishTransfer("Failed: " + (errText || "extract error"));
                statusMessage = errText || "Extract failed";
                return;
            }
            passwordOpen = false;
            archiverActive = false;
            _archivePassword = "";
            finishTransfer("Extracted to " + outDir.split("/").pop());
            refreshCurrent();
        });
    }

    function submitPassword() {
        const pwd = passwordField.text;
        if (pwd.length === 0) {
            passwordError = "Password cannot be empty";
            pwdModal.shake();
            return;
        }
        if (passwordAction === "inspect") {
            openArchiveInspector({ path: passwordTargetPath, name: passwordTargetName }, pwd);
        } else {
            beginExtract(passwordTargetPath, passwordTargetName, pwd);
        }
    }

    function performPaste(destOverride) {
        const paths = (FileService.clipboardPaths || []).slice();
        if (paths.length === 0 || (virtualMode !== "" && !destOverride)) return;
        const isCut = FileService.clipboardMode === "cut";
        const dest = destOverride || currentPath;
        FileService.measureSize(paths, (totalBytes) => {
            if (!root) return;
            startTransfer((isCut ? "Moving " : "Copying ") + paths.length + " item(s)", "To " + displayPath(dest), dest, totalBytes);
            const doneCb = (ok, err) => {
                if (!root) return;
                if (!ok) {
                    finishTransfer("Error: " + (err || "operation failed"));
                    statusMessage = err || "Paste failed";
                } else {
                    if (isCut) {
                        _recordMoveUndo(paths, dest);
                        FileService.clearClipboard();
                    }
                    finishTransfer("Completed in " + displayPath(dest));
                    refreshCurrent();
                }
            };
            if (isCut) FileService.moveItems(paths, dest, doneCb);
            else FileService.copyItems(paths, dest, doneCb);
        });
    }

    function openInputModal(mode, title, initialValue, targetPath) {
        inputModalMode = mode;
        inputModalTitle = title;
        inputModalValue = initialValue || "";
        inputModalTargetPath = targetPath || "";
        inputModalError = "";
        inputModalOpen = true;
        modalTextField.text = inputModalValue;
        Qt.callLater(() => {
            if (!modalTextField) return;
            modalTextField.forceFocus();
            if (mode === "rename" && inputModalValue.indexOf(".") > 0) {
                const dotIdx = inputModalValue.lastIndexOf(".");
                modalTextField.inputItem.select(0, dotIdx);
            } else {
                modalTextField.selectAll();
            }
        });
    }

    function submitInputModal() {
        const val = modalTextField.text.trim();
        if (!val || val === "." || val === ".." || val.indexOf("/") !== -1) {
            inputModalError = val.indexOf("/") !== -1 ? "Name cannot contain '/'" : "Please enter a valid name";
            inputModal.shake();
            return;
        }
        inputModalError = "";
        if (inputModalMode === "mkdir") {
            FileService.createFolder(currentPath, val, (ok, err) => {
                if (!root) return;
                if (!ok) {
                    inputModalError = err || "Failed to create folder";
                    inputModal.shake();
                    return;
                }
                inputModalOpen = false;
                root.forceActiveFocus();
                refreshCurrent();
            });
        } else if (inputModalMode === "mkfile") {
            FileService.createFile(currentPath, val, (ok, err) => {
                if (!root) return;
                if (!ok) {
                    inputModalError = err || "Failed to create file";
                    inputModal.shake();
                    return;
                }
                inputModalOpen = false;
                root.forceActiveFocus();
                refreshCurrent();
            });
        } else if (inputModalMode === "rename") {
            const oldPath = inputModalTargetPath;
            const slash = oldPath.lastIndexOf("/");
            const parent = slash > 0 ? oldPath.slice(0, slash) : "/";
            const oldName = slash >= 0 ? oldPath.slice(slash + 1) : oldPath;
            const newPath = (parent === "/" ? "" : parent) + "/" + val;
            FileService.renameItem(oldPath, val, (ok, err) => {
                if (!root) return;
                if (!ok) {
                    inputModalError = err || "Rename failed";
                    inputModal.shake();
                    return;
                }
                if (val !== oldName) {
                    pushUndo({
                        op: "rename",
                        oldPath: oldPath,
                        newPath: newPath,
                        label: "rename \"" + oldName + "\""
                    });
                }
                inputModalOpen = false;
                root.forceActiveFocus();
                refreshCurrent();
            });
        }
    }

    function requestDelete(paths, permanent) {
        const list = (paths || []).filter(Boolean);
        if (list.length === 0) return;
        confirmPaths = list;
        confirmMode = permanent ? "permanent" : "trash";
        confirmTitle = permanent ? "Delete Permanently" : "Move to Trash";
        if (list.length === 1) {
            const name = list[0].split("/").pop();
            confirmLabel = (permanent ? "Permanently delete \"" : "Move \"") + name + (permanent ? "\"?" : "\" to Trash?");
        } else {
            confirmLabel = (permanent ? "Permanently delete " : "Move ") + list.length + " selected items" + (permanent ? "?" : " to Trash?");
        }
        confirmSub = permanent ? "This action cannot be undone." : "You can restore items later from Trash.";
        confirmOpen = true;
        if (confirmLoader.item) confirmLoader.item.forceActiveFocus();
    }

    function requestEmptyTrash() {
        confirmPaths = [];
        confirmMode = "empty_trash";
        confirmTitle = "Empty Trash";
        confirmLabel = "Permanently delete all items in Trash?";
        confirmSub = "This action cannot be undone.";
        confirmOpen = true;
        if (confirmLoader.item) confirmLoader.item.forceActiveFocus();
    }

    function executeConfirm() {
        const mode = confirmMode;
        const paths = confirmPaths.slice();
        confirmOpen = false;
        root.forceActiveFocus();

        if (mode === "overwrite") {
            pickerSubmitted(paths);
            return;
        }
        if (mode === "empty_trash") {
            FileService.emptyTrash((ok, err) => {
                if (!root) return;
                if (!ok) statusMessage = err || "Failed to empty Trash";
                else statusMessage = "Trash emptied";
                refreshCurrent();
            });
            return;
        }
        const permanent = (mode === "permanent");
        FileService.deleteItems(paths, permanent, (ok, err) => {
            if (!root) return;
            if (!ok) statusMessage = err || "Delete failed";
            else if (!permanent) {
                pushUndo({
                    op: "trash",
                    paths: paths,
                    label: "trash " + paths.length + (paths.length === 1 ? " item" : " items")
                });
            }
            selectedPaths = [];
            lastSelectedIdx = -1;
            refreshCurrent();
        });
    }

    function restoreItems(paths) {
        const list = (paths || []).filter(Boolean);
        if (list.length === 0) return;
        FileService.restoreFromTrash(list, (ok, err) => {
            if (!root) return;
            if (!ok) statusMessage = err || "Restore failed";
            else statusMessage = "Restored " + list.length + (list.length === 1 ? " item" : " items");
            selectedPaths = [];
            lastSelectedIdx = -1;
            refreshCurrent();
        });
    }

    function pushUndo(entry) {
        if (!entry || !entry.op) return;
        const next = (undoStack || []).slice(-19);
        next.push(entry);
        undoStack = next;
    }

    function _recordMoveUndo(paths, destDir) {
        const items = [];
        for (let i = 0; i < paths.length; ++i) {
            const p = paths[i];
            if (!p) continue;
            const srcDir = parentPathOf(p);
            if (!srcDir || srcDir === destDir) continue;
            const base = p.split("/").pop();
            if (!base) continue;
            items.push({ from: p, to: (destDir === "/" ? "" : destDir) + "/" + base, srcDir: srcDir });
        }
        if (items.length > 0) {
            pushUndo({
                op: "move",
                srcDir: items[0].srcDir,
                destDir: destDir,
                items: items,
                label: "move " + items.length + (items.length === 1 ? " item" : " items")
            });
        }
    }

    function _undoMoveGroups(groups, idx, doneCb) {
        if (idx >= groups.length) {
            doneCb(true, "");
            return;
        }
        const g = groups[idx];
        FileService.moveItems(g.tos, g.srcDir, (ok, err) => {
            if (!ok) {
                doneCb(false, err);
                return;
            }
            _undoMoveGroups(groups, idx + 1, doneCb);
        });
    }

    function performUndo() {
        if (_undoBusy || !undoStack || undoStack.length === 0) return;
        const next = undoStack.slice();
        const entry = next.pop();
        undoStack = next;
        _undoBusy = true;

        const finish = (ok, okMsg, errMsg) => {
            if (!root) return;
            root._undoBusy = false;
            root.statusMessage = ok ? okMsg : (errMsg || "Undo failed");
            root.selectedPaths = [];
            root.lastSelectedIdx = -1;
            if (root.virtualMode === "" && !root.archiverActive && !root.isDeepSearch && !root.isLoading) {
                root.silentRefreshCurrent();
            } else {
                root.refreshCurrent();
            }
        };

        if (entry.op === "rename") {
            const slash = entry.oldPath.lastIndexOf("/");
            const oldName = slash >= 0 ? entry.oldPath.slice(slash + 1) : entry.oldPath;
            FileService.renameItem(entry.newPath, oldName, (ok, err) => {
                finish(ok, "Undid rename to \"" + oldName + "\"", "Undo rename failed: " + (err || "item unavailable"));
            });
        } else if (entry.op === "move") {
            const items = entry.items || [];
            const byDir = {};
            const groups = [];
            for (let i = 0; i < items.length; ++i) {
                const it = items[i];
                const dir = it.srcDir || entry.srcDir;
                if (!dir || !it.to) continue;
                if (!byDir[dir]) {
                    byDir[dir] = [];
                    groups.push({ srcDir: dir, tos: byDir[dir] });
                }
                byDir[dir].push(it.to);
            }
            if (groups.length === 0) {
                finish(false, "", "Undo move failed: no items recorded");
                return;
            }
            const count = items.length;
            _undoMoveGroups(groups, 0, (ok, err) => {
                finish(ok, "Undid move of " + count + (count === 1 ? " item" : " items"), "Undo move failed: " + (err || "item unavailable"));
            });
        } else if (entry.op === "trash") {
            const paths = entry.paths || [];
            if (paths.length === 0) {
                finish(false, "", "Undo trash failed: no items recorded");
                return;
            }
            FileService.restoreOriginalPaths(paths, (ok, err) => {
                finish(ok, "Restored " + paths.length + (paths.length === 1 ? " item" : " items") + " from Trash", "Undo trash failed: " + (err || "item unavailable"));
            });
        } else {
            _undoBusy = false;
        }
    }

    function compressItems(items) {
        const list = (items || []).filter(it => it && it.path);
        if (list.length === 0) return;
        compressItemsList = list;
        compressFormat = "zip";
        compressLevel = "normal";
        compressError = "";
        compressPwdExpanded = false;
        const baseName = list.length === 1 ? String(list[0].name || "Archive") : "Archive";
        compressNameField.text = baseName;
        compressPasswordField.text = "";
        compressOpen = true;
        Qt.callLater(() => {
            if (!root || !root.compressOpen) return;
            compressNameField.forceFocus();
            compressNameField.selectAll();
        });
    }

    function _resolvedCompressFilename(rawName, fmt) {
        const ext = "." + fmt;
        let name = String(rawName || "").trim();
        const lower = name.toLowerCase();
        if (lower.endsWith(ext)) name = name.slice(0, -ext.length);
        return name + ext;
    }

    function submitCompressModal() {
        const list = (compressItemsList || []).filter(it => it && it.path);
        if (list.length === 0) {
            compressOpen = false;
            root.forceActiveFocus();
            return;
        }
        const rawName = String(compressNameField.liveText || compressNameField.text || "").trim();
        if (!rawName || rawName === "." || rawName === ".." || rawName.indexOf("/") !== -1) {
            compressError = rawName.indexOf("/") !== -1 ? "Name cannot contain '/'" : "Please enter a valid archive name";
            compressModal.shake();
            compressNameField.forceFocus();
            return;
        }
        const fmt = compressFormat || "zip";
        const lvl = compressSupportsLevel ? (compressLevel || "normal") : "store";
        const pwd = compressSupportsPassword ? String(compressPasswordField.liveText || compressPasswordField.text || "") : "";
        const archiveName = _resolvedCompressFilename(rawName, fmt);
        const paths = list.map(it => it.path);

        compressError = "";
        compressOpen = false;
        root.forceActiveFocus();
        startTransfer("Compressing " + list.length + (list.length === 1 ? " item" : " items"), "Creating " + archiveName, "", 0);
        FileService.createArchive(paths, currentPath, archiveName, fmt, lvl, pwd, (ok, err) => {
            if (!root) return;
            if (!ok) {
                finishTransfer("Failed: " + (err || "archive error"));
                statusMessage = err || "Compress failed";
            } else {
                finishTransfer("Created " + archiveName);
                refreshCurrent();
            }
        });
    }

    function openProperties(item) {
        if (!item || !item.path) return;
        propsName = item.name || displayPath(item.path);
        propsPath = item.path;
        propsData = null;
        propsOpen = true;
        if (propsLoader.item) propsLoader.item.forceActiveFocus();
        FileService.getProperties(item.path, (ok, data) => {
            if (root && ok) propsData = data;
        });
    }

    function openSortMenu(btnItem) {
        const pt = btnItem.mapToItem(root, 0, btnItem.height + 4);
        ctxMenu.menuWidth = 186;
        ctxMenu.openAt(pt.x, pt.y, [
            { text: "Sort by Name", checked: sortBy === "name", action: () => setSort("name", sortAsc) },
            { text: "Sort by Modified", checked: sortBy === "mtime", action: () => setSort("mtime", sortAsc) },
            { text: "Sort by Size", checked: sortBy === "size", action: () => setSort("size", sortAsc) },
            { text: "Sort by Type", checked: sortBy === "type", action: () => setSort("type", sortAsc) },
            { separator: true },
            { text: "Ascending", checked: sortAsc === true, action: () => setSort(sortBy, true) },
            { text: "Descending", checked: sortAsc === false, action: () => setSort(sortBy, false) }
        ]);
    }

    function openFilterMenu(btnItem) {
        const pt = btnItem.mapToItem(root, 0, btnItem.height + 4);
        const opts = [];
        if (pickerFilters && pickerFilters.length > 0) {
            for (let i = 0; i < pickerFilters.length; ++i) {
                const idx = i;
                opts.push({
                    text: pickerFilters[i].label,
                    checked: filterType === "portal" && activePortalFilterIdx === idx,
                    action: () => {
                        activePortalFilterIdx = idx;
                        filterType = "portal";
                    }
                });
            }
            opts.push({ separator: true });
        }
        const presets = [
            { key: "all", label: "All Files (*.*)" },
            { key: "image", label: "Images (*.png, *.jpg, *.webp)" },
            { key: "document", label: "Documents (*.pdf, *.txt, *.md)" },
            { key: "code", label: "Config & Code (*.qml, *.py, *.json)" },
            { key: "archive", label: "Archives (*.pak, *.zip, *.tar, *.7z)" },
            { key: "media", label: "Audio & Video" }
        ];
        for (let i = 0; i < presets.length; ++i) {
            const p = presets[i];
            opts.push({
                text: p.label,
                checked: filterType === p.key,
                action: () => {
                    activePortalFilterIdx = -1;
                    filterType = p.key;
                }
            });
        }
        ctxMenu.menuWidth = Math.max(220, btnItem.width);
        root.filterMenuOpen = true;
        ctxMenu.openAt(pt.x, pt.y, opts);
    }

    function openContextMenu(srcItem, mouse, clickedItem) {
        const pt = srcItem.mapToItem(root, mouse.x, mouse.y);
        const selItems = getSelectedItems();
        const sel = clickedItem || (selItems.length > 0 ? selItems[0] : null);
        const selCount = selItems.length;
        const clipCount = (FileService.clipboardPaths || []).length;

        ctxMenu.menuWidth = 252;

        // 1. Picker Context Menu (Safe subset)
        if (isPicker) {
            if (sel) {
                const isDir = sel.type === "folder";
                ctxMenu.openAt(pt.x, pt.y, [
                    { text: isDir ? "Open Folder" : "Select File", iconName: isDir ? "external-link" : "check", action: () => isDir ? navigateTo(sel.path) : handleItemDoubleClick(sel) },
                    { text: "Copy Path", iconName: "link", action: () => { FileService.copyToClipboard(sel.path); statusMessage = "Path copied"; } },
                    { separator: true },
                    { text: FileService.isStarred(sel.path) ? "Unstar" : "Star", iconName: "star", action: () => { FileService.toggleStar(sel.path); if (virtualMode === "starred") loadStarred(); } },
                    { text: "Properties", iconName: "info", action: () => openProperties(sel) }
                ]);
            } else {
                const menu = [];
                if (virtualMode === "") {
                    menu.push({ text: "New Folder", iconName: "folder-plus", shortcut: "Ctrl+Shift+N", action: () => openInputModal("mkdir", "New Folder", "New Folder", "") });
                    menu.push({ separator: true });
                }
                menu.push({ text: showHidden ? "Hide Hidden Files" : "Show Hidden Files", iconName: showHidden ? "eye-off" : "eye", checked: showHidden, action: () => { showHidden = !showHidden; FileService.setHiddenPref(showHidden); refreshCurrent(); } });
                menu.push({ text: "Refresh", iconName: "refresh", shortcut: "F5", action: () => refreshCurrent() });
                if (virtualMode === "") {
                    menu.push({ separator: true });
                    menu.push({ text: "Open in Terminal", iconName: "terminal", action: () => FileService.openTerminal(currentPath) });
                    menu.push({ text: "Folder Properties", iconName: "info", action: () => openProperties({ name: displayPath(currentPath), path: currentPath }) });
                }
                ctxMenu.openAt(pt.x, pt.y, menu);
            }
            return;
        }

        // 2. Trash Context Menu
        if (isInTrash) {
            if (sel) {
                const targetPaths = selCount > 1 ? selItems.map(it => it.path) : [sel.path];
                ctxMenu.openAt(pt.x, pt.y, [
                    { text: targetPaths.length > 1 ? ("Restore (" + targetPaths.length + ")") : "Restore", iconName: "restore", action: () => restoreItems(targetPaths) },
                    { text: "Delete Permanently", iconName: "close", danger: true, shortcut: "Shift+Del", action: () => requestDelete(targetPaths, true) },
                    { separator: true },
                    { text: "Properties", iconName: "info", enabled: selCount <= 1, action: () => openProperties(sel) }
                ]);
            } else {
                ctxMenu.openAt(pt.x, pt.y, [
                    { text: "Empty Trash", iconName: "trash", danger: true, enabled: (currentItems || []).length > 0, action: () => requestEmptyTrash() },
                    { text: "Refresh", iconName: "refresh", shortcut: "F5", action: () => refreshCurrent() }
                ]);
            }
            return;
        }

        // 3. Manager Mode — Item(s) Selected
        if (sel) {
            const targetItems = selCount > 1 ? selItems : [sel];
            const targetPaths = targetItems.map(it => it.path);
            const single = targetItems.length === 1;
            const menu = [];

            if (single) {
                const isMedia = (sel.type === "image" || sel.type === "video" || sel.type === "music");
                menu.push({
                    text: sel.type === "archive" ? "Inspect Archive" : (sel.type === "music" ? "Listen" : (isMedia ? "View" : "Open")),
                    iconName: sel.type === "music" ? "media-play" : (isMedia ? "eye" : "external-link"),
                    shortcut: "Enter",
                    action: () => openItem(sel)
                });
                if (isMedia) {
                    menu.push({ text: "Open Externally", iconName: "external-link", action: () => FileService.openFile(sel.path) });
                }
                if (sel.type === "folder") {
                    menu.push({ text: "Open in New Tab", iconName: "plus", action: () => openTab(sel.path, "", true) });
                    menu.push({ text: "Open in Terminal", iconName: "terminal", action: () => FileService.openTerminal(sel.path) });
                }
                menu.push({ separator: true });
            }

            menu.push({ text: single ? "Copy" : ("Copy (" + targetPaths.length + ")"), iconName: "copy", shortcut: "Ctrl+C", action: () => { FileService.setClipboard(targetPaths, "copy"); statusMessage = "Copied " + targetPaths.length + (targetPaths.length === 1 ? " item" : " items"); } });
            menu.push({ text: single ? "Cut" : ("Cut (" + targetPaths.length + ")"), iconName: "scissors", shortcut: "Ctrl+X", action: () => { FileService.setClipboard(targetPaths, "cut"); statusMessage = "Cut " + targetPaths.length + (targetPaths.length === 1 ? " item" : " items"); } });
            if (single && sel.type === "folder" && clipCount > 0) {
                menu.push({ text: "Paste into Folder (" + clipCount + ")", iconName: "clipboard", action: () => performPaste(sel.path) });
            }
            if (single) {
                menu.push({ text: "Copy Path", iconName: "link", action: () => { FileService.copyToClipboard(sel.path); statusMessage = "Path copied to clipboard"; } });
            }
            menu.push({ separator: true });

            if (single && virtualMode === "") {
                menu.push({ text: "Rename", iconName: "edit", shortcut: "F2", action: () => openInputModal("rename", "Rename Item", sel.name, sel.path) });
            }
            if (single) {
                menu.push({ text: FileService.isStarred(sel.path) ? "Unstar" : "Star", iconName: "star", action: () => { FileService.toggleStar(sel.path); if (virtualMode === "starred") loadStarred(); } });
                if (sel.type === "folder" && !isPicker) {
                    const isPinned = FileService.isQuickAction(sel.path);
                    menu.push({ text: isPinned ? "Unpin from Quick Actions" : "Pin to Quick Actions", iconName: "home", action: () => { FileService.toggleQuickAction(sel.path); } });
                }
            }
            if (virtualMode === "") {
                menu.push({ text: "Compress", iconName: "archive", action: () => compressItems(targetItems) });
                if (single && sel.type === "archive") {
                    menu.push({ text: "Extract Here", iconName: "extract", action: () => beginExtract(sel.path, sel.name, "") });
                    if (sel.name.toLowerCase().endsWith(".pak")) {
                        menu.push({ text: "Restore Backup (.pak)...", iconName: "restore", action: () => { if (root.shellState) root.shellState.openBackupRestorePak(sel.path); } });
                    }
                }
            }
            menu.push({ separator: true });
            menu.push({ text: "Move to Trash", iconName: "trash", shortcut: "Del", action: () => requestDelete(targetPaths, false) });
            menu.push({ text: "Delete Permanently", iconName: "close", danger: true, shortcut: "Shift+Del", action: () => requestDelete(targetPaths, true) });
            if (single) {
                menu.push({ separator: true });
                menu.push({ text: "Properties", iconName: "info", action: () => openProperties(sel) });
            }
            ctxMenu.openAt(pt.x, pt.y, menu);
            return;
        }

        // 4. Manager Mode — Empty Space
        const emptyMenu = [];
        if (virtualMode === "") {
            emptyMenu.push({ text: "New Folder", iconName: "folder-plus", shortcut: "Ctrl+Shift+N", action: () => openInputModal("mkdir", "New Folder", "New Folder", "") });
            emptyMenu.push({ text: "New File", iconName: "file-plus", shortcut: "Ctrl+N", action: () => openInputModal("mkfile", "New File", "untitled.txt", "") });
            emptyMenu.push({ text: "Paste (" + clipCount + ")", iconName: "clipboard", shortcut: "Ctrl+V", enabled: clipCount > 0, action: () => performPaste() });
            emptyMenu.push({ separator: true });
        }
        emptyMenu.push({ text: showHidden ? "Hide Hidden Files" : "Show Hidden Files", iconName: showHidden ? "eye-off" : "eye", shortcut: "Ctrl+H", checked: showHidden, action: () => { showHidden = !showHidden; FileService.setHiddenPref(showHidden); refreshCurrent(); } });
        emptyMenu.push({ text: "Refresh", iconName: "refresh", shortcut: "F5", action: () => refreshCurrent() });
        if (virtualMode === "") {
            emptyMenu.push({ separator: true });
            emptyMenu.push({ text: "Open in Terminal", iconName: "terminal", action: () => FileService.openTerminal(currentPath) });
            emptyMenu.push({ text: "Folder Properties", iconName: "info", action: () => openProperties({ name: displayPath(currentPath), path: currentPath }) });
        }
        ctxMenu.openAt(pt.x, pt.y, emptyMenu);
    }

    function applyServicePrefs(refetchIfHiddenChanged) {
        const prevHidden = showHidden;
        isListView = FileService.prefListView;
        showHidden = FileService.prefShowHidden;
        sortBy = FileService.prefSortBy;
        sortAsc = FileService.prefSortAsc;
        if (refetchIfHiddenChanged && prevHidden !== showHidden) {
            refreshCurrent();
        }
    }

    function handleDriveUnmounted(mp) {
        if (!mp) return;
        const prefix = mp + "/";
        if (!isPicker) {
            const list = FileService.tabs || [];
            const meta = tabMetaFor(FileService.homeDir, "");
            for (let i = 0; i < list.length; ++i) {
                const tp = String(list[i].path || "");
                if (tp === mp || tp.startsWith(prefix)) {
                    list[i].path = FileService.homeDir;
                    list[i].virtualMode = "";
                    list[i].history = [FileService.homeDir];
                    list[i].historyIdx = 0;
                    if (i < tabsModel.count) {
                        tabsModel.setProperty(i, "path", FileService.homeDir);
                        tabsModel.setProperty(i, "virtualMode", "");
                        tabsModel.setProperty(i, "label", meta.label);
                        tabsModel.setProperty(i, "icon", meta.icon);
                    }
                }
            }
        }
        if (virtualMode === "" && (currentPath === mp || currentPath.startsWith(prefix))) {
            navigateTo(FileService.homeDir);
        }
    }

    function openDrive(drive, inNewTab) {
        if (!drive) return;
        if (drive.mounted && drive.mountpoint) {
            if (!isPicker && inNewTab) openTab(drive.mountpoint, "", true);
            else navigateTo(drive.mountpoint);
            return;
        }
        statusMessage = "Mounting " + drive.label + "…";
        FileService.mountDrive(drive, (ok, mp, err) => {
            if (!ok || !mp) {
                statusMessage = err || ("Failed to mount " + drive.label);
                NotificationService.pushSystemNotification("Files", "Cannot Mount " + drive.label, statusMessage, "alert-triangle", "");
                return;
            }
            statusMessage = "Mounted " + drive.label;
            if (!isPicker && inNewTab) openTab(mp, "", true);
            else navigateTo(mp);
        });
    }

    function ejectDrive(drive) {
        if (!drive) return;
        if (drive.mountpoint) handleDriveUnmounted(drive.mountpoint);
        statusMessage = "Safely removing " + drive.label + "…";
        FileService.ejectDrive(drive, (ok, poweredOff, err) => {
            if (!ok) {
                statusMessage = err || ("Cannot eject " + drive.label);
                NotificationService.pushSystemNotification("Files", "Cannot Eject " + drive.label, statusMessage, "alert-triangle", "");
                return;
            }
            statusMessage = poweredOff
                ? ("Safely removed " + drive.label + " — safe to unplug")
                : ("Unmounted " + drive.label);
            NotificationService.pushSystemNotification(
                "Files",
                poweredOff ? "Safe to Remove" : "Drive Unmounted",
                drive.label + (poweredOff ? " can now be safely unplugged" : " was safely unmounted"),
                drive.icon || "usb",
                "usb-unplug"
            );
        });
    }

    Connections {
        target: FileService
        function onStateLoaded() {
            root.applyServicePrefs(!root.isPicker || root.virtualMode === "");
            if (root.virtualMode === "starred") root.loadStarred();
        }
        function onDriveUnmounted(mp) {
            root.handleDriveUnmounted(mp);
        }
    }

    Connections {
        target: FileService
        function onPendingOpenPathChanged() {
            if (!root.isPicker && FileService.pendingOpenPath !== "") {
                const p = FileService.pendingOpenPath;
                FileService.pendingOpenPath = "";
                root.navigateTo(p);
            }
        }
    }

    Component.onCompleted: {
        libraryOpen = !isPicker;
        applyServicePrefs(false);
        FileService.ensurePlacesLoaded();
        FileService.refreshDrives();
        if (!isPicker) {
            initTabs();
            if (FileService.pendingOpenPath !== "") {
                const p = FileService.pendingOpenPath;
                FileService.pendingOpenPath = "";
                navigateTo(p);
            }
            if (shellState && shellState._vtestActive) shellState._vtestFilesView = root;
        }
    }

    function vtestAction(action, arg) {
        if (action === "navigate") {
            navigateTo(arg || FileService.homeDir);
        } else if (action === "back") {
            goBack();
        } else if (action === "forward") {
            goForward();
        } else if (action === "up") {
            goUp();
        } else if (action === "view-mode") {
            isListView = (arg === "list");
            FileService.setViewPref(isListView ? "list" : "grid");
        } else if (action === "sort") {
            setSort(arg || "name", true);
        } else if (action === "type-to-search") {
            searchField.focus = false;
            root.forceActiveFocus();
            const txt = String(arg || "d");
            for (let i = 0; i < txt.length; ++i) {
                if (i === 0) searchField.handleTypeToSearch({ accepted: false, modifiers: 0, text: txt.charAt(i) });
                else searchField.insert(searchField.cursorPosition, txt.charAt(i));
            }
        } else if (action === "search-enter") {
            searchField.exitToFileView();
        } else if (action === "search-escape") {
            searchField.text = "";
            searchQuery = "";
            searchField.focus = false;
            root.forceActiveFocus();
        } else if (action === "arrow") {
            if (!archiverActive && viewModel.count > 0) {
                const count = viewModel.count;
                const step = arg === "right" ? 1
                    : arg === "left" ? -1
                    : arg === "down" ? (isListView ? 1 : filesGrid.cols)
                    : arg === "up" ? (isListView ? -1 : -filesGrid.cols)
                    : arg === "home" ? -count : count;
                const nextIdx = (lastSelectedIdx < 0 || lastSelectedIdx >= count)
                    ? (step < 0 ? count - 1 : 0)
                    : Math.max(0, Math.min(count - 1, lastSelectedIdx + step));
                selectedPaths = [viewModel.get(nextIdx).path];
                lastSelectedIdx = nextIdx;
                if (isListView) filesList.positionViewAtIndex(nextIdx, ListView.Contain);
                else filesGrid.positionViewAtIndex(nextIdx, GridView.Contain);
            }
        } else if (action === "enter-selected") {
            const p = getPrimarySelectedItem();
            if (p) handleItemDoubleClick(p);
        } else if (action === "preview-toggle") {
            previewDismissed = (arg === "off");
        } else if (action === "new-tab") {
            openTab(arg || currentPath, "", true);
        } else if (action === "close-tab") {
            if (tabsModel.count > 1) closeTab(activeTabIndex);
        } else if (action === "home") {
            loadHome();
        } else if (action === "pin-quick") {
            FileService.addQuickAction(expandUserPath(arg || FileService.homeDir));
        } else if (action === "unpin-quick") {
            FileService.removeQuickAction(expandUserPath(arg || FileService.homeDir));
        } else if (action === "compress-open") {
            const sel = getSelectedItems();
            if (sel.length > 0) compressItems(sel);
            else if (viewModel.count > 0) compressItems([viewModel.get(0)]);
        } else if (action === "compress-close") {
            compressOpen = false;
            compressPasswordField.text = "";
            root.forceActiveFocus();
        } else if (action === "compress-format") {
            compressFormat = String(arg || "zip");
            if (!compressSupportsLevel) compressLevel = "store";
            else if (compressLevel === "store" && compressFormat !== "zip" && compressFormat !== "7z") compressLevel = "normal";
            if (!compressSupportsPassword) compressPasswordField.text = "";
        } else if (action === "compress-password-toggle") {
            compressPwdExpanded = (arg === "on" || arg === "true");
        } else if (action === "compress-shake") {
            compressNameField.text = "";
            submitCompressModal();
        }
    }

    function vtestState() {
        return {
            filesPath: currentPath,
            filesVirtualMode: virtualMode,
            filesPinnedCount: FileService.effectiveQuickActionFolders().length,
            filesSearch: searchQuery,
            filesSearchFocused: searchField ? searchField.activeFocus : false,
            filesSelectedCount: selectedPaths.length,
            filesSelectedIdx: lastSelectedIdx,
            filesListView: isListView,
            filesTabCount: tabsModel.count,
            filesCompressOpen: compressOpen,
            filesCompressFormat: compressFormat
        };
    }

    function buildDragMime(itemPath) {
        const paths = root.isPathSelected(itemPath) && root.selectedPaths.length > 0
            ? root.selectedPaths
            : [itemPath];
        const uris = [];
        for (let i = 0; i < paths.length; ++i) {
            const p = String(paths[i] || "");
            if (!p) continue;
            const encoded = p.split("/").map(seg => encodeURIComponent(seg)).join("/");
            uris.push("file://" + encoded);
        }
        return uris.length > 0 ? { "text/uri-list": uris.join("\r\n") + "\r\n" } : ({});
    }

    function parentPathOf(p) {
        if (!p || p === "/") return "";
        const idx = p.lastIndexOf("/");
        return idx <= 0 ? "/" : p.slice(0, idx);
    }

    function extractDropPaths(drop) {
        const out = [];
        const urls = (drop && drop.urls) ? drop.urls : [];
        for (let i = 0; i < urls.length; ++i) {
            const s = String(urls[i] || "");
            if (!s.startsWith("file://")) continue;
            let p = s.slice(7);
            try { p = decodeURIComponent(p); } catch (e) {}
            if (p.length > 1 && p.endsWith("/")) p = p.slice(0, -1);
            if (p) out.push(p);
        }
        return out;
    }

    function canDropToDir(drop, destDir) {
        if (!destDir || root.isPicker || root.anyModalOpen || root.archiverActive) return false;
        if (!drop || !drop.hasUrls) return false;
        const paths = extractDropPaths(drop);
        if (paths.length === 0) return false;
        let hasMovable = false;
        for (let i = 0; i < paths.length; ++i) {
            const p = paths[i];
            if (p === destDir || destDir.startsWith(p + "/")) return false;
            if (parentPathOf(p) !== destDir) hasMovable = true;
        }
        return hasMovable;
    }

    function handleDropToDir(drop, destDir) {
        if (!canDropToDir(drop, destDir)) {
            drop.accepted = false;
            return;
        }
        const paths = extractDropPaths(drop);
        drop.accept(Qt.MoveAction);
        const isTrash = destDir === FileService.trashDir;
        FileService.measureSize(paths, (totalBytes) => {
            if (!root) return;
            startTransfer((isTrash ? "Moving to Trash " : "Moving ") + paths.length + " item(s)", "To " + displayPath(destDir), destDir, totalBytes);
            const doneCb = (ok, err) => {
                if (!root) return;
                if (!ok) {
                    finishTransfer("Error: " + (err || "move failed"));
                    statusMessage = err || "Move failed";
                } else {
                    if (isTrash) {
                        pushUndo({
                            op: "trash",
                            paths: paths,
                            label: "trash " + paths.length + (paths.length === 1 ? " item" : " items")
                        });
                    } else {
                        _recordMoveUndo(paths, destDir);
                    }
                    root.selectedPaths = [];
                    finishTransfer("Moved to " + displayPath(destDir));
                    refreshCurrent();
                }
            };
            if (isTrash) FileService.deleteItems(paths, false, doneCb);
            else FileService.moveItems(paths, destDir, doneCb);
        });
    }

    // Layered Keyboard Shortcuts
    Keys.onPressed: (event) => {
        if (ctxMenu.isOpen) {
            if (event.key === Qt.Key_Escape) {
                ctxMenu.close();
                event.accepted = true;
            }
            return;
        }
        if (anyModalOpen) {
            if (event.key === Qt.Key_Escape) {
                passwordOpen = false;
                inputModalOpen = false;
                confirmOpen = false;
                compressOpen = false;
                propsOpen = false;
                viewerOpen = false;
                root.forceActiveFocus();
                event.accepted = true;
            }
            return;
        }

        const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
        const shift = (event.modifiers & Qt.ShiftModifier) !== 0;
        const alt = (event.modifiers & Qt.AltModifier) !== 0;

        if (event.key === Qt.Key_Escape) {
            if (pathEditing) {
                pathEditing = false;
                event.accepted = true;
                return;
            }
            if (searchField.text !== "" || isDeepSearch) {
                searchField.text = "";
                searchQuery = "";
                if (isDeepSearch) refreshCurrent();
                event.accepted = true;
                return;
            }
            if (archiverActive) {
                archiverActive = false;
                event.accepted = true;
                return;
            }
            if (selectedPaths.length > 0) {
                selectedPaths = [];
                lastSelectedIdx = -1;
                event.accepted = true;
                return;
            }
            // Let outer shell handle final Escape (collapse Island or cancel detached)
            event.accepted = false;
            return;
        }

        if (searchField.activeFocus || pathField.activeFocus || nameField.activeFocus) {
            return;
        }

        if (!isPicker && ctrl && event.key === Qt.Key_T) {
            openTab(currentPath, "", true);
            event.accepted = true;
            return;
        } else if (!isPicker && ctrl && event.key === Qt.Key_W) {
            if (tabsModel.count > 1) closeTab(activeTabIndex);
            event.accepted = true;
            return;
        } else if (!isPicker && ctrl && (event.key === Qt.Key_Tab || event.key === Qt.Key_PageDown) && !shift) {
            nextTab();
            event.accepted = true;
            return;
        } else if (!isPicker && ctrl && (event.key === Qt.Key_Backtab || event.key === Qt.Key_PageUp || (shift && event.key === Qt.Key_Tab))) {
            prevTab();
            event.accepted = true;
            return;
        } else if (!isPicker && (ctrl || alt) && event.key >= Qt.Key_1 && event.key <= Qt.Key_9) {
            const targetIdx = (event.key === Qt.Key_9) ? (tabsModel.count - 1) : (event.key - Qt.Key_1);
            if (targetIdx >= 0 && targetIdx < tabsModel.count) switchTab(targetIdx);
            event.accepted = true;
            return;
        }

        if (alt && event.key === Qt.Key_Left) {
            goBack();
            event.accepted = true;
        } else if (alt && event.key === Qt.Key_Right) {
            goForward();
            event.accepted = true;
        } else if ((alt && event.key === Qt.Key_Up) || event.key === Qt.Key_Backspace) {
            goUp();
            event.accepted = true;
        } else if (event.key === Qt.Key_F5 || (ctrl && event.key === Qt.Key_R)) {
            refreshCurrent();
            event.accepted = true;
        } else if (ctrl && event.key === Qt.Key_L && virtualMode === "" && !archiverActive) {
            pathField.text = currentPath;
            pathEditing = true;
            pathField.forceActiveFocus();
            pathField.selectAll();
            event.accepted = true;
        } else if (ctrl && event.key === Qt.Key_F) {
            searchField.forceActiveFocus();
            searchField.selectAll();
            event.accepted = true;
        } else if (ctrl && event.key === Qt.Key_H && !archiverActive) {
            showHidden = !showHidden;
            FileService.setHiddenPref(showHidden);
            refreshCurrent();
            event.accepted = true;
        } else if (ctrl && shift && event.key === Qt.Key_N && virtualMode === "" && !isInTrash && !archiverActive) {
            openInputModal("mkdir", "New Folder", "New Folder", "");
            event.accepted = true;
        } else if (ctrl && event.key === Qt.Key_N && !isPicker && virtualMode === "" && !isInTrash && !archiverActive) {
            openInputModal("mkfile", "New File", "untitled.txt", "");
            event.accepted = true;
        } else if (ctrl && event.key === Qt.Key_A && !archiverActive && (!isPicker || pickerMultiple)) {
            const all = (visibleItems || []).map(it => it.path);
            selectedPaths = all;
            lastSelectedIdx = all.length - 1;
            event.accepted = true;
        } else if (!isPicker && !isInTrash && ctrl && event.key === Qt.Key_C && selectedPaths.length > 0) {
            FileService.setClipboard(selectedPaths, "copy");
            statusMessage = "Copied " + selectedPaths.length + (selectedPaths.length === 1 ? " item" : " items");
            event.accepted = true;
        } else if (!isPicker && !isInTrash && ctrl && event.key === Qt.Key_X && selectedPaths.length > 0) {
            FileService.setClipboard(selectedPaths, "cut");
            statusMessage = "Cut " + selectedPaths.length + (selectedPaths.length === 1 ? " item" : " items");
            event.accepted = true;
        } else if (!isPicker && !isInTrash && ctrl && event.key === Qt.Key_V && FileService.clipboardPaths.length > 0 && virtualMode === "") {
            performPaste();
            event.accepted = true;
        } else if (!isPicker && !archiverActive && ctrl && !shift && !alt && event.key === Qt.Key_Z && undoStack.length > 0) {
            performUndo();
            event.accepted = true;
        } else if (!isPicker && !isInTrash && event.key === Qt.Key_F2 && selectedPaths.length === 1 && virtualMode === "") {
            const p = getPrimarySelectedItem();
            if (p) openInputModal("rename", "Rename Item", p.name, p.path);
            event.accepted = true;
        } else if (!isPicker && event.key === Qt.Key_Delete && selectedPaths.length > 0) {
            requestDelete(selectedPaths, shift || isInTrash);
            event.accepted = true;
        } else if (!alt && !ctrl && (event.key === Qt.Key_Left || event.key === Qt.Key_Right || event.key === Qt.Key_Up || event.key === Qt.Key_Down || event.key === Qt.Key_Home || event.key === Qt.Key_End)) {
            if (!archiverActive && viewModel.count > 0) {
                const count = viewModel.count;
                const step = event.key === Qt.Key_Right ? 1
                    : event.key === Qt.Key_Left ? -1
                    : event.key === Qt.Key_Down ? (isListView ? 1 : filesGrid.cols)
                    : event.key === Qt.Key_Up ? (isListView ? -1 : -filesGrid.cols)
                    : event.key === Qt.Key_Home ? -count : count;
                const nextIdx = (lastSelectedIdx < 0 || lastSelectedIdx >= count)
                    ? (step < 0 ? count - 1 : 0)
                    : Math.max(0, Math.min(count - 1, lastSelectedIdx + step));
                const nextPath = viewModel.get(nextIdx).path;
                if (shift && (!isPicker || pickerMultiple)) {
                    selectedPaths = selectedPaths.indexOf(nextPath) >= 0 ? selectedPaths : selectedPaths.concat([nextPath]);
                } else {
                    selectedPaths = [nextPath];
                }
                lastSelectedIdx = nextIdx;
                if (isListView) filesList.positionViewAtIndex(nextIdx, ListView.Contain);
                else filesGrid.positionViewAtIndex(nextIdx, GridView.Contain);
                event.accepted = true;
            }
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            const p = getPrimarySelectedItem();
            if (p) {
                handleItemDoubleClick(p);
                event.accepted = true;
            } else if (isPicker && canPickerSubmit) {
                submitPicker();
                event.accepted = true;
            }
        } else {
            searchField.handleTypeToSearch(event);
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        // Sidebar (224px)
        Rectangle {
            Layout.preferredWidth: 224
            Layout.fillHeight: true
            color: Theme.pillBg
            bottomLeftRadius: root._appBottomRadius
            topLeftRadius: root._appTopRadius

            ThemeGradientFill {
                anchors.fill: parent
                enabled: Theme.effectiveShellGradient
                color1: Theme.pillBg
                colorMid: Theme.pillBgMid
                color2: Theme.pillBg2
                cornerRadius: 0
            }

            Rectangle {
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: 1
                color: Theme.borderSubtle
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8

                // App Header
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    Rectangle {
                        width: 34; height: 34; radius: 17
                        color: Theme.accent
                        SvgIcon {
                            anchors.centerIn: parent
                            sourceName: root.isPicker ? "download" : "folder"
                            iconSize: 17
                            color: Theme.accentFg
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        Text { Layout.fillWidth: true; Layout.minimumWidth: 0; text: root.isPicker ? root.pickerTitle : "Files"; color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.DemiBold; elide: Text.ElideRight }
                        Text { Layout.fillWidth: true; Layout.minimumWidth: 0; text: root.isPicker ? root.pickerSubtitle : "File Manager"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 11; elide: Text.ElideRight }
                    }
                }

                // Search Input
                Rectangle {
                    Layout.fillWidth: true
                    height: 32; radius: 9
                    color: searchField.activeFocus ? Theme.surfaceRaised : Theme.cardBg
                    border.width: 1
                    border.color: searchField.activeFocus ? Theme.accent : Theme.borderSubtle
                    Behavior on border.color { ColorAnimation { duration: 150 } }
                    Behavior on color { ColorAnimation { duration: 150 } }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 9; anchors.rightMargin: 7; spacing: 6

                        SvgIcon {
                            sourceName: "search"
                            iconSize: 13
                            color: searchField.activeFocus ? Theme.accent : Theme.textMuted
                            Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                        }

                        AnimatedTextInput {
                            id: searchField
                            typeToSearch: true
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            textColor: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            clip: true
                            onLiveTextChanged: {
                                if (root._switchingTab) return;
                                root.searchQuery = liveText;
                                root.syncActiveTab();
                                if (liveText.trim() === "" && root.isDeepSearch) {
                                    root.refreshCurrent();
                                }
                            }
                            function exitToFileView() {
                                focus = false;
                                root.forceActiveFocus();
                                if (!root.archiverActive && viewModel.count > 0) {
                                    const cur = root.getPrimarySelectedItem();
                                    let idx = -1;
                                    if (cur) {
                                        for (let i = 0; i < viewModel.count; ++i) {
                                            if (viewModel.get(i).path === cur.path) { idx = i; break; }
                                        }
                                    }
                                    if (idx < 0) {
                                        idx = 0;
                                        root.selectedPaths = [viewModel.get(0).path];
                                    }
                                    root.lastSelectedIdx = idx;
                                    if (root.isListView) filesList.positionViewAtIndex(idx, ListView.Contain);
                                    else filesGrid.positionViewAtIndex(idx, GridView.Contain);
                                }
                            }
                            onAccepted: exitToFileView()
                            Keys.onDownPressed: (event) => {
                                exitToFileView();
                                event.accepted = true;
                            }
                            Keys.onEscapePressed: (event) => {
                                if (composedText !== "" || root.isDeepSearch) {
                                    clearWithIme();
                                    root.searchQuery = "";
                                    if (root.isDeepSearch) root.refreshCurrent();
                                }
                                focus = false;
                                root.forceActiveFocus();
                                event.accepted = true;
                            }
                            Text {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                text: "Search"
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                                opacity: (searchField.text === "" && searchField.preeditText === "") ? 1.0 : 0.0
                                visible: opacity > 0.01
                                elide: Text.ElideRight
                                Behavior on opacity { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                            }
                        }

                        Rectangle {
                            opacity: root.isDeepSearch ? 1.0 : 0.0
                            visible: opacity > 0.01
                            width: root.isDeepSearch ? (deepLbl.implicitWidth + 8) : 0
                            height: 17; radius: 5
                            color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.18)
                            clip: true
                            Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            Text {
                                id: deepLbl
                                anchors.centerIn: parent
                                text: "Deep"
                                color: Theme.accent
                                font.family: Theme.fontSans
                                font.pixelSize: 9
                                font.weight: Font.Bold
                            }
                        }

                        Rectangle {
                            opacity: searchField.composedText !== "" ? 1.0 : 0.0
                            visible: opacity > 0.01
                            width: searchField.composedText !== "" ? 18 : 0
                            height: 18; radius: 6
                            color: clrSearchMouse.containsMouse ? Theme.cardHover : "transparent"
                            scale: clrSearchMouse.pressed ? 0.9 : 1.0
                            Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
                            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                            SvgIcon { anchors.centerIn: parent; sourceName: "close"; iconSize: 10; color: Theme.textSub }
                            MouseArea {
                                id: clrSearchMouse
                                anchors.fill: parent
                                enabled: searchField.composedText !== ""
                                hoverEnabled: true
                                cursorShape: Qt.ArrowCursor
                                onClicked: {
                                    searchField.clearWithIme();
                                    root.searchQuery = "";
                                    if (root.isDeepSearch) root.refreshCurrent();
                                    root.forceActiveFocus();
                                }
                            }
                        }
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: Theme.borderSubtle }

                // Tree Navigation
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

                        // Overview (Home Page: Quick Actions + Storage)
                        Rectangle {
                            id: overviewNav
                            readonly property bool isActive: root.virtualMode === "home"
                            visible: !root.isPicker
                            Layout.fillWidth: true; height: 28; radius: 8
                            color: overviewNav.isActive ? Theme.cardHover : (overviewMouse.containsMouse ? Theme.cardBg : "transparent")
                            scale: overviewMouse.pressed ? 0.98 : 1.0
                            Behavior on color { ColorAnimation { duration: 120 } }
                            Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack } }

                            Rectangle {
                                width: 3; height: overviewNav.isActive ? 15 : 6; radius: 2
                                clip: true
                                anchors.left: parent.left; anchors.leftMargin: 3; anchors.verticalCenter: parent.verticalCenter
                                color: Theme.accent
                                opacity: overviewNav.isActive ? 1.0 : 0.0
                                Behavior on opacity { NumberAnimation { duration: 150 } }
                                Behavior on height { NumberAnimation { duration: 170; easing.type: Easing.OutBack } }
                            }

                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 11; anchors.rightMargin: 8; spacing: 8
                                SvgIcon {
                                    sourceName: "layout"
                                    iconSize: 14
                                    color: overviewNav.isActive ? Theme.accent : Theme.textSub
                                    Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                }
                                Text {
                                    Layout.fillWidth: true; Layout.minimumWidth: 0
                                    text: "Overview"
                                    color: overviewNav.isActive ? Theme.text : Theme.textSub
                                    font.family: Theme.fontSans; font.pixelSize: 13
                                    font.weight: overviewNav.isActive ? Font.DemiBold : Font.Normal
                                    elide: Text.ElideRight
                                    Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                }
                            }

                            MouseArea {
                                id: overviewMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.ArrowCursor
                                acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                                onClicked: (mouse) => {
                                    if (mouse.button === Qt.MiddleButton) root.openTab(FileService.homeDir, "home", true);
                                    else root.loadHome();
                                }
                            }
                        }

                        // Places Tree Group
                        Rectangle {
                            Layout.fillWidth: true; height: 28; radius: 8
                            color: placesHeadMouse.containsMouse ? Theme.cardBg : "transparent"
                            scale: placesHeadMouse.pressed ? 0.98 : 1.0
                            Behavior on color { ColorAnimation { duration: 120 } }
                            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }

                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 8; spacing: 8
                                SvgIcon { sourceName: "folder"; iconSize: 14; color: Theme.textSub }
                                Text { Layout.fillWidth: true; Layout.minimumWidth: 0; text: "Places"; color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.DemiBold; elide: Text.ElideRight }
                                SvgIcon {
                                    sourceName: "chevron-right"
                                    iconSize: 13
                                    color: Theme.textMuted
                                    rotation: root.placesOpen ? 90 : 0
                                    Behavior on rotation { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                }
                            }
                            MouseArea {
                                id: placesHeadMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.ArrowCursor
                                onClicked: root.placesOpen = !root.placesOpen
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: root.placesOpen ? placesSubCol.implicitHeight : 0
                            opacity: root.placesOpen ? 1.0 : 0.0
                            visible: Layout.preferredHeight > 1 || opacity > 0.01
                            clip: true
                            Behavior on Layout.preferredHeight { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
                            Behavior on opacity { NumberAnimation { duration: 160 } }

                            Rectangle {
                                width: 1; x: 16; y: 2; height: Math.max(0, parent.height - 4)
                                color: Theme.borderSubtle
                            }

                            ColumnLayout {
                                id: placesSubCol
                                anchors.left: parent.left; anchors.right: parent.right
                                anchors.leftMargin: 22; spacing: 2

                                Repeater {
                                    model: FileService.resolvedPlaces
                                    delegate: Rectangle {
                                        required property var modelData
                                        readonly property bool isActive: root.virtualMode === "" && root.currentPath === modelData.path
                                        visible: !root.isPicker || modelData.key !== "Trash"
                                        Layout.fillWidth: true; height: 26; radius: 7
                                        color: placeDrop.containsDrag
                                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.22)
                                            : (isActive ? Theme.cardHover : (pMouse.containsMouse ? Theme.cardBg : "transparent"))
                                        border.width: placeDrop.containsDrag ? 1 : 0
                                        border.color: Theme.accent
                                        scale: pMouse.pressed ? 0.98 : 1.0
                                        Behavior on color { ColorAnimation { duration: 120 } }
                                        Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack } }

                                        Rectangle {
                                            width: 3; height: isActive ? 15 : 6; radius: 2
                                            clip: true
                                            anchors.left: parent.left; anchors.leftMargin: 3; anchors.verticalCenter: parent.verticalCenter
                                            color: Theme.accent
                                            opacity: isActive ? 1.0 : 0.0
                                            Behavior on opacity { NumberAnimation { duration: 150 } }
                                            Behavior on height { NumberAnimation { duration: 170; easing.type: Easing.OutBack } }
                                        }

                                        RowLayout {
                                            anchors.fill: parent; anchors.leftMargin: 11; anchors.rightMargin: 8; spacing: 7
                                            SvgIcon {
                                                sourceName: modelData.icon || "folder"
                                                iconSize: 13
                                                color: isActive ? Theme.accent : Theme.textMuted
                                                Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                text: modelData.label
                                                color: isActive ? Theme.text : Theme.textSub
                                                font.family: Theme.fontSans; font.pixelSize: 12
                                                font.weight: isActive ? Font.DemiBold : Font.Normal
                                                elide: Text.ElideRight
                                                Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                            }
                                        }

                                        MouseArea {
                                            id: pMouse
                                            anchors.fill: parent; enabled: root.placesOpen; hoverEnabled: true; cursorShape: Qt.ArrowCursor
                                            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                                            onClicked: (mouse) => {
                                                if (!root.isPicker && mouse.button === Qt.MiddleButton) root.openTab(modelData.path, "", true);
                                                else root.navigateTo(modelData.path);
                                            }
                                        }

                                        DropArea {
                                            id: placeDrop
                                            anchors.fill: parent
                                            enabled: root.placesOpen && !root.isPicker
                                            onEntered: (drag) => { drag.accepted = root.canDropToDir(drag, modelData.path); }
                                            onDropped: (drop) => root.handleDropToDir(drop, modelData.path)
                                        }
                                    }
                                }
                            }
                        }

                        // Devices (USB / External & Extra Disks) Tree Group
                        Item {
                            id: devicesSection
                            readonly property bool hasDrives: FileService.drives && FileService.drives.length > 0
                            Layout.fillWidth: true
                            Layout.preferredHeight: hasDrives ? devicesInnerCol.implicitHeight : 0
                            opacity: hasDrives ? 1.0 : 0.0
                            visible: Layout.preferredHeight > 1 || opacity > 0.01
                            clip: true
                            Behavior on Layout.preferredHeight { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                            ColumnLayout {
                                id: devicesInnerCol
                                anchors.left: parent.left; anchors.right: parent.right
                                spacing: 2

                                Rectangle {
                                    Layout.fillWidth: true; height: 28; radius: 8; clip: true
                                    color: devHeadMouse.containsMouse ? Theme.cardBg : "transparent"
                                    scale: devHeadMouse.pressed ? 0.98 : 1.0
                                    Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                    Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }

                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 8; spacing: 8
                                        SvgIcon { sourceName: "usb"; iconSize: 14; color: Theme.textSub }
                                        Text {
                                            Layout.fillWidth: true; Layout.minimumWidth: 0
                                            text: "Devices"; color: Theme.text
                                            font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.DemiBold
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            text: String(FileService.drives ? FileService.drives.length : 0)
                                            color: Theme.textMuted
                                            font.family: Theme.fontMono; font.pixelSize: 10
                                        }
                                        SvgIcon {
                                            sourceName: "chevron-right"
                                            iconSize: 13
                                            color: Theme.textMuted
                                            rotation: root.devicesOpen ? 90 : 0
                                            Behavior on rotation { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                        }
                                    }
                                    MouseArea {
                                        id: devHeadMouse
                                        anchors.fill: parent; enabled: devicesSection.hasDrives; hoverEnabled: true; cursorShape: Qt.ArrowCursor
                                        onClicked: root.devicesOpen = !root.devicesOpen
                                    }
                                }

                                Item {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: root.devicesOpen ? devicesSubCol.implicitHeight : 0
                                    opacity: root.devicesOpen ? 1.0 : 0.0
                                    visible: Layout.preferredHeight > 1 || opacity > 0.01
                                    clip: true
                                    Behavior on Layout.preferredHeight { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
                                    Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                                    Rectangle {
                                        width: 1; x: 16; y: 2; height: Math.max(0, parent.height - 4)
                                        color: Theme.borderSubtle
                                    }

                                    ColumnLayout {
                                        id: devicesSubCol
                                        anchors.left: parent.left; anchors.right: parent.right
                                        anchors.leftMargin: 22; spacing: 2

                                        Repeater {
                                            model: FileService.drives
                                            delegate: Rectangle {
                                                id: driveRow
                                                required property var modelData
                                                readonly property bool isActive: root.virtualMode === "" && modelData.mountpoint !== "" && (root.currentPath === modelData.mountpoint || root.currentPath.startsWith(modelData.mountpoint + "/"))
                                                readonly property bool isBusy: Boolean(FileService.busyDrives && FileService.busyDrives[modelData.device])
                                                readonly property string busyLabel: isBusy ? FileService.driveBusyText(modelData.device) : ""
                                                readonly property bool canEject: Boolean(modelData.mounted || modelData.removable)

                                                Layout.fillWidth: true; height: 36; radius: 7; clip: true
                                                color: isActive ? Theme.cardHover : (dMouse.containsMouse ? Theme.cardBg : "transparent")
                                                scale: dMouse.pressed ? 0.98 : 1.0
                                                Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                                Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack } }

                                                MouseArea {
                                                    id: dMouse
                                                    anchors.fill: parent
                                                    enabled: root.devicesOpen && !driveRow.isBusy
                                                    hoverEnabled: true
                                                    cursorShape: Qt.ArrowCursor
                                                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                                                    onClicked: (mouse) => root.openDrive(modelData, mouse.button === Qt.MiddleButton)
                                                }

                                                Rectangle {
                                                    width: 3; height: driveRow.isActive ? 16 : 6; radius: 2
                                                    clip: true
                                                    anchors.left: parent.left; anchors.leftMargin: 3; anchors.verticalCenter: parent.verticalCenter
                                                    color: Theme.accent
                                                    opacity: driveRow.isActive ? 1.0 : 0.0
                                                    Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                                    Behavior on height { NumberAnimation { duration: 170; easing.type: Easing.OutBack } }
                                                }

                                                RowLayout {
                                                    anchors.fill: parent; anchors.leftMargin: 11; anchors.rightMargin: 6; spacing: 7
                                                    SvgIcon {
                                                        sourceName: modelData.icon || "usb"
                                                        iconSize: 13
                                                        color: driveRow.isActive ? Theme.accent : Theme.textMuted
                                                        Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                                    }
                                                    ColumnLayout {
                                                        Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 0
                                                        Text {
                                                            Layout.fillWidth: true; Layout.minimumWidth: 0
                                                            text: modelData.label || modelData.name
                                                            color: driveRow.isActive ? Theme.text : Theme.textSub
                                                            font.family: Theme.fontSans; font.pixelSize: 12
                                                            font.weight: driveRow.isActive ? Font.DemiBold : Font.Normal
                                                            elide: Text.ElideRight
                                                            Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                                        }
                                                        Text {
                                                            Layout.fillWidth: true; Layout.minimumWidth: 0
                                                            text: driveRow.busyLabel !== ""
                                                                ? driveRow.busyLabel
                                                                : (FileService.formatSize(modelData.size) + (modelData.mounted ? "" : " • Unmounted"))
                                                            color: Theme.textMuted
                                                            font.family: Theme.fontMono; font.pixelSize: 10
                                                            elide: Text.ElideRight
                                                        }
                                                    }
                                                    Rectangle {
                                                        id: ejectBtn
                                                        visible: driveRow.canEject
                                                        Layout.preferredWidth: 22; Layout.preferredHeight: 22
                                                        radius: 6; clip: true
                                                        color: ejectMouse.containsMouse
                                                            ? Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.18)
                                                            : "transparent"
                                                        opacity: driveRow.isBusy ? 0.35 : 1.0
                                                        scale: ejectMouse.pressed ? 0.88 : 1.0
                                                        Behavior on color { ColorAnimation { duration: 130; easing.type: Easing.OutCubic } }
                                                        Behavior on opacity { NumberAnimation { duration: 140 } }
                                                        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }

                                                        SvgIcon {
                                                            anchors.centerIn: parent
                                                            sourceName: "eject"
                                                            iconSize: 12
                                                            color: ejectMouse.containsMouse ? Theme.dangerText : Theme.textMuted
                                                            Behavior on color { ColorAnimation { duration: 130; easing.type: Easing.OutCubic } }
                                                        }
                                                        MouseArea {
                                                            id: ejectMouse
                                                            anchors.fill: parent
                                                            enabled: root.devicesOpen && driveRow.canEject && !driveRow.isBusy
                                                            hoverEnabled: true
                                                            cursorShape: Qt.ArrowCursor
                                                            onClicked: root.ejectDrive(modelData)
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Library Tree Group (Available in both Files & Picker)
                        Rectangle {
                            Layout.fillWidth: true; height: 28; radius: 8
                            color: libHeadMouse.containsMouse ? Theme.cardBg : "transparent"
                            scale: libHeadMouse.pressed ? 0.98 : 1.0
                            Behavior on color { ColorAnimation { duration: 120 } }
                            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }

                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 8; spacing: 8
                                SvgIcon { sourceName: "clock"; iconSize: 14; color: Theme.textSub }
                                Text { Layout.fillWidth: true; Layout.minimumWidth: 0; text: "Library"; color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.DemiBold; elide: Text.ElideRight }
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
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.ArrowCursor
                                onClicked: root.libraryOpen = !root.libraryOpen
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: root.libraryOpen ? libSubCol.implicitHeight : 0
                            opacity: root.libraryOpen ? 1.0 : 0.0
                            visible: Layout.preferredHeight > 1 || opacity > 0.01
                            clip: true
                            Behavior on Layout.preferredHeight { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
                            Behavior on opacity { NumberAnimation { duration: 160 } }

                            Rectangle {
                                width: 1; x: 16; y: 2; height: Math.max(0, parent.height - 4)
                                color: Theme.borderSubtle
                            }

                            ColumnLayout {
                                id: libSubCol
                                anchors.left: parent.left; anchors.right: parent.right
                                anchors.leftMargin: 22; spacing: 2

                                Repeater {
                                    model: root.libraryItems
                                    delegate: Rectangle {
                                        required property var modelData
                                        readonly property bool isActive: root.virtualMode === modelData.key
                                        Layout.fillWidth: true; height: 26; radius: 7
                                        color: isActive ? Theme.cardHover : (lMouse.containsMouse ? Theme.cardBg : "transparent")
                                        scale: lMouse.pressed ? 0.98 : 1.0
                                        Behavior on color { ColorAnimation { duration: 120 } }
                                        Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack } }

                                        Rectangle {
                                            width: 3; height: isActive ? 15 : 6; radius: 2
                                            clip: true
                                            anchors.left: parent.left; anchors.leftMargin: 3; anchors.verticalCenter: parent.verticalCenter
                                            color: Theme.accent
                                            opacity: isActive ? 1.0 : 0.0
                                            Behavior on opacity { NumberAnimation { duration: 150 } }
                                            Behavior on height { NumberAnimation { duration: 170; easing.type: Easing.OutBack } }
                                        }

                                        RowLayout {
                                            anchors.fill: parent; anchors.leftMargin: 11; anchors.rightMargin: 8; spacing: 7
                                            SvgIcon {
                                                sourceName: modelData.icon
                                                iconSize: 13
                                                color: isActive ? Theme.accent : Theme.textMuted
                                                Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                text: modelData.label
                                                color: isActive ? Theme.text : Theme.textSub
                                                font.family: Theme.fontSans; font.pixelSize: 12
                                                font.weight: isActive ? Font.DemiBold : Font.Normal
                                                elide: Text.ElideRight
                                                Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                            }
                                            Text {
                                                visible: modelData.key === "starred" && FileService.starredPaths.length > 0
                                                text: String(FileService.starredPaths.length)
                                                color: Theme.textMuted
                                                font.family: Theme.fontMono
                                                font.pixelSize: 10
                                            }
                                        }

                                        MouseArea {
                                            id: lMouse
                                            anchors.fill: parent; enabled: root.libraryOpen; hoverEnabled: true; cursorShape: Qt.ArrowCursor
                                            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                                            onClicked: (mouse) => {
                                                if (!root.isPicker && mouse.button === Qt.MiddleButton) {
                                                    root.openTab(root.currentPath, modelData.key, true);
                                                } else if (modelData.key === "recent") {
                                                    root.loadRecent();
                                                } else {
                                                    root.loadStarred();
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // / (Root)
                        Rectangle {
                            id: rootNavItem
                            readonly property bool isActive: root.virtualMode === "" && root.currentPath === "/"
                            Layout.fillWidth: true; height: 28; radius: 8
                            color: rootNavItem.isActive ? Theme.cardHover : (rootMouse.containsMouse ? Theme.cardBg : "transparent")
                            scale: rootMouse.pressed ? 0.98 : 1.0
                            Behavior on color { ColorAnimation { duration: 120 } }
                            Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack } }

                            Rectangle {
                                width: 3; height: rootNavItem.isActive ? 15 : 6; radius: 2
                                clip: true
                                anchors.left: parent.left; anchors.leftMargin: 3; anchors.verticalCenter: parent.verticalCenter
                                color: Theme.accent
                                opacity: rootNavItem.isActive ? 1.0 : 0.0
                                Behavior on opacity { NumberAnimation { duration: 150 } }
                                Behavior on height { NumberAnimation { duration: 170; easing.type: Easing.OutBack } }
                            }

                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 11; anchors.rightMargin: 8; spacing: 8
                                SvgIcon {
                                    sourceName: "hard-drive"; iconSize: 14
                                    color: rootNavItem.isActive ? Theme.accent : Theme.textSub
                                    Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                }
                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: "/ (Root)"
                                    color: rootNavItem.isActive ? Theme.text : Theme.textSub
                                    font.family: Theme.fontSans; font.pixelSize: 13
                                    font.weight: rootNavItem.isActive ? Font.DemiBold : Font.Normal
                                    elide: Text.ElideRight
                                    Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                }
                            }
                            MouseArea {
                                id: rootMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.ArrowCursor
                                acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                                onClicked: (mouse) => {
                                    if (!root.isPicker && mouse.button === Qt.MiddleButton) root.openTab("/", "", true);
                                    else root.navigateTo("/");
                                }
                            }
                        }
                    }
                }

                // Transfer Progress Card
                Rectangle {
                    id: transferBox
                    visible: !root.isPicker && (Layout.preferredHeight > 1 || opacity > 0.01)
                    Layout.fillWidth: true
                    Layout.preferredHeight: root.transferActive ? 74 : 0
                    opacity: root.transferActive ? 1.0 : 0.0
                    radius: 10
                    color: Theme.surfaceRaised
                    border.width: root.transferActive ? 1 : 0
                    border.color: Theme.borderSubtle
                    clip: true

                    Behavior on Layout.preferredHeight { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                    Behavior on opacity { NumberAnimation { duration: 180 } }

                    ColumnLayout {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 10
                        height: 54
                        spacing: 5

                        RowLayout {
                            Layout.fillWidth: true
                            Text { Layout.fillWidth: true; Layout.minimumWidth: 0; text: root.transferLabel; color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 11; font.weight: Font.DemiBold; elide: Text.ElideRight }
                            Text { text: root.transferPct >= 100 ? "Done" : (root.transferPct + "%"); color: Theme.accent; font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.DemiBold }
                        }

                        Rectangle {
                            Layout.fillWidth: true; height: 4; radius: 2
                            clip: true
                            color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.12)
                            Rectangle {
                                height: parent.height; radius: 2
                                color: Theme.accent
                                width: parent.width * (root.transferPct / 100.0)
                                Behavior on width { NumberAnimation { duration: 160 } }
                            }
                        }

                        Text { Layout.fillWidth: true; Layout.minimumWidth: 0; text: root.transferSub; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 10; elide: Text.ElideRight }
                    }
                }

                // Portal Mode Badge Card (Picker Mode)
                Rectangle {
                    visible: root.isPicker
                    Layout.fillWidth: true
                    height: 52
                    radius: 10
                    color: Theme.surfaceRaised
                    border.width: 1
                    border.color: Theme.borderSubtle
                    clip: true

                    ColumnLayout {
                        anchors.fill: parent; anchors.margins: 9; spacing: 2
                        RowLayout {
                            Layout.fillWidth: true; spacing: 6
                            SvgIcon { sourceName: "external-link"; iconSize: 12; color: Theme.textSub }
                            Text { text: "PORTAL MODE"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 10; font.weight: Font.Bold; font.letterSpacing: 0.5 }
                        }
                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: root.pickerBadgeText
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }

        // Main Content Pane
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 10

                // Top Toolbar
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 5

                    // Navigation Cluster
                    UI.Button {
                        iconName: "arrow-left"; iconSize: 14
                        fixedWidth: 30; fixedHeight: 30; radius: 8; variant: "subtle"
                        enabled: root.historyIdx > 0
                        onClicked: root.goBack()
                    }
                    UI.Button {
                        iconName: "arrow-right"; iconSize: 14
                        fixedWidth: 30; fixedHeight: 30; radius: 8; variant: "subtle"
                        enabled: root.historyIdx < root.history.length - 1
                        onClicked: root.goForward()
                    }
                    UI.Button {
                        iconName: "arrow-up"; iconSize: 14
                        fixedWidth: 30; fixedHeight: 30; radius: 8; subtle: !upDrop.containsDrag
                        active: upDrop.containsDrag
                        enabled: root.archiverActive || root.virtualMode !== "" || root.currentPath !== "/"
                        onClicked: root.goUp()

                        DropArea {
                            id: upDrop
                            anchors.fill: parent
                            enabled: !root.isPicker && !root.archiverActive && root.virtualMode === "" && root.currentPath !== "/"
                            onEntered: (drag) => { drag.accepted = root.canDropToDir(drag, root.parentPathOf(root.currentPath)); }
                            onDropped: (drop) => root.handleDropToDir(drop, root.parentPathOf(root.currentPath))
                        }
                    }
                    UI.Button {
                        iconName: "refresh"; iconSize: 14
                        fixedWidth: 30; fixedHeight: 30; radius: 8; variant: "subtle"
                        onClicked: root.refreshCurrent()
                    }

                    // Interactive Breadcrumb / Path Input Bar
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 48
                        height: 30; radius: 9
                        color: root.pathEditing ? Theme.surfaceRaised : Theme.cardBg
                        border.width: 1
                        border.color: root.pathEditing ? Theme.accent : Theme.borderSubtle
                        clip: true
                        Behavior on border.color { ColorAnimation { duration: 140 } }
                        Behavior on color { ColorAnimation { duration: 140 } }

                        MouseArea {
                            anchors.fill: parent
                            visible: !root.pathEditing && root.virtualMode === "" && !root.archiverActive
                            cursorShape: Qt.IBeamCursor
                            onClicked: {
                                pathField.text = root.currentPath;
                                root.pathEditing = true;
                                pathField.forceActiveFocus();
                                pathField.selectAll();
                            }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 6
                            anchors.rightMargin: 6
                            spacing: 2
                            opacity: root.pathEditing ? 0.0 : 1.0
                            visible: opacity > 0.01
                            Behavior on opacity { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

                            Repeater {
                                model: root.breadcrumbSegments
                                delegate: RowLayout {
                                    required property var modelData
                                    required property int index
                                    spacing: 2
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: index === root.breadcrumbSegments.length - 1 ? 42 : 24
                                    Layout.preferredWidth: (index > 0 ? 12 : 0) + Math.ceil(segText.implicitWidth) + 20
                                    Layout.maximumWidth: (index > 0 ? 12 : 0) + Math.min(180, Math.ceil(segText.implicitWidth) + 20)

                                    Text {
                                        visible: index > 0
                                        text: "›"
                                        color: Theme.textMuted
                                        font.family: Theme.fontSans
                                        font.pixelSize: 12
                                    }

                                    Rectangle {
                                        height: 22
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: index === root.breadcrumbSegments.length - 1 ? 36 : 20
                                        Layout.preferredWidth: Math.ceil(segText.implicitWidth) + (modelData.isArchive ? 32 : 18)
                                        Layout.maximumWidth: Math.min(200, Math.ceil(segText.implicitWidth) + (modelData.isArchive ? 32 : 18))
                                        radius: 6
                                        color: segDrop.containsDrag
                                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.22)
                                            : (modelData.isArchive
                                                ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
                                                : ((modelData.clickable && segMouse.containsMouse) ? Theme.cardHover : "transparent"))
                                        border.width: segDrop.containsDrag ? 1 : 0
                                        border.color: Theme.accent
                                        scale: (modelData.clickable && segMouse.pressed) ? 0.95 : 1.0
                                        clip: true
                                        Behavior on color { ColorAnimation { duration: 110 } }
                                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 6
                                            anchors.rightMargin: 6
                                            spacing: 4

                                            SvgIcon {
                                                visible: Boolean(modelData.isArchive)
                                                sourceName: "archive"
                                                iconSize: 12
                                                color: Theme.accent
                                            }

                                            Text {
                                                id: segText
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                verticalAlignment: Text.AlignVCenter
                                                horizontalAlignment: modelData.isArchive ? Text.AlignLeft : Text.AlignHCenter
                                                text: modelData.label
                                                color: modelData.isArchive
                                                    ? Theme.accent
                                                    : (index === root.breadcrumbSegments.length - 1 ? Theme.text : Theme.textSub)
                                                font.family: Theme.fontSans
                                                font.pixelSize: 12
                                                font.weight: (modelData.isArchive || index === root.breadcrumbSegments.length - 1) ? Font.DemiBold : Font.Normal
                                                elide: Text.ElideMiddle
                                            }
                                        }

                                        MouseArea {
                                            id: segMouse
                                            anchors.fill: parent
                                            enabled: modelData.clickable
                                            hoverEnabled: true
                                            cursorShape: Qt.ArrowCursor
                                            onClicked: {
                                                if (modelData.path && modelData.path !== root.currentPath) {
                                                    root.navigateTo(modelData.path);
                                                } else if (root.archiverActive) {
                                                    root.archiverActive = false;
                                                } else if (root.virtualMode === "") {
                                                    pathField.text = root.currentPath;
                                                    root.pathEditing = true;
                                                    pathField.forceActiveFocus();
                                                    pathField.selectAll();
                                                }
                                            }
                                        }

                                        DropArea {
                                            id: segDrop
                                            anchors.fill: parent
                                            enabled: !root.isPicker && Boolean(modelData.clickable) && Boolean(modelData.path) && modelData.path !== root.currentPath
                                            onEntered: (drag) => { drag.accepted = root.canDropToDir(drag, modelData.path); }
                                            onDropped: (drop) => root.handleDropToDir(drop, modelData.path)
                                        }
                                    }
                                }
                            }

                            Item {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                            }
                        }

                        AnimatedTextInput {
                            id: pathField
                            opacity: root.pathEditing ? 1.0 : 0.0
                            visible: root.pathEditing || opacity > 0.01
                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                            verticalAlignment: TextInput.AlignVCenter
                            textColor: Theme.text
                            font.family: Theme.fontMono
                            font.pixelSize: 12
                            clip: true
                            Behavior on opacity { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                            Keys.onReturnPressed: {
                                root.pathEditing = false;
                                root.navigateTo(text);
                                root.forceActiveFocus();
                            }
                            Keys.onEscapePressed: (event) => {
                                root.pathEditing = false;
                                root.forceActiveFocus();
                                event.accepted = true;
                            }
                            onActiveFocusChanged: { if (!activeFocus) root.pathEditing = false; }
                        }
                    }

                    // Right Action Cluster
                    UI.Button {
                        id: undoBtn
                        visible: !root.isPicker && !root.archiverActive && root.undoStack.length > 0
                        iconName: "undo"; iconSize: 13
                        text: "Undo"
                        fontSize: 11; horizontalPadding: 8; fixedHeight: 30; radius: 8
                        variant: "subtle"
                        enabled: !root._undoBusy
                        onClicked: root.performUndo()
                    }

                    UI.Button {
                        id: sortBtn
                        visible: !root.archiverActive
                        iconName: "sort"; iconSize: 14
                        fixedWidth: 30; fixedHeight: 30; radius: 8; variant: "subtle"
                        onClicked: root.openSortMenu(sortBtn)
                    }

                    UI.Button {
                        visible: !root.archiverActive
                        iconName: root.showHidden ? "eye" : "eye-off"; iconSize: 14
                        fixedWidth: 30; fixedHeight: 30; radius: 8
                        active: root.showHidden
                        subtle: !root.showHidden
                        onClicked: {
                            root.showHidden = !root.showHidden;
                            FileService.setHiddenPref(root.showHidden);
                            root.refreshCurrent();
                        }
                    }

                    UI.Button {
                        visible: !root.archiverActive && root.isInTrash && !root.isPicker
                        iconName: "trash"; iconSize: 13
                        text: "Empty"
                        fontSize: 11; horizontalPadding: 9; verticalPadding: 5; radius: 8
                        variant: "danger"
                        enabled: (root.currentItems || []).length > 0
                        onClicked: root.requestEmptyTrash()
                    }

                    UI.Button {
                        visible: !root.archiverActive && root.virtualMode === "" && !root.isInTrash
                        iconName: "folder-plus"; iconSize: 14
                        fixedWidth: 30; fixedHeight: 30; radius: 8; variant: "subtle"
                        onClicked: root.openInputModal("mkdir", "New Folder", "New Folder", "")
                    }

                    UI.Button {
                        visible: !root.archiverActive && !root.isPicker && root.virtualMode === "" && !root.isInTrash
                        iconName: "file-plus"; iconSize: 14
                        fixedWidth: 30; fixedHeight: 30; radius: 8; variant: "subtle"
                        onClicked: root.openInputModal("mkfile", "New File", "untitled.txt", "")
                    }

                    UI.Button {
                        visible: !root.archiverActive && !root.isPicker && tabsModel.count <= 1
                        iconName: "plus"; iconSize: 14
                        fixedWidth: 30; fixedHeight: 30; radius: 8; variant: "subtle"
                        onClicked: root.openTab(root.currentPath, "", true)
                    }

                    // Segmented View Mode Control (Grid | List)
                    Rectangle {
                        visible: !root.archiverActive
                        width: 64; height: 30; radius: 9
                        color: Theme.cardBg
                        border.width: 1; border.color: Theme.borderSubtle

                        Rectangle {
                            x: root.isListView ? 32 : 2
                            y: 2
                            width: 30; height: 26; radius: 7
                            color: Theme.surfaceRaised
                            border.width: 1
                            border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.35)
                            Behavior on x { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                        }

                        Row {
                            anchors.fill: parent
                            anchors.margins: 2
                            spacing: 0

                            Item {
                                width: 30; height: 26
                                scale: gridSegMouse.pressed ? 0.90 : 1.0
                                Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }
                                SvgIcon {
                                    anchors.centerIn: parent
                                    sourceName: "grid"; iconSize: 14
                                    color: !root.isListView ? Theme.accent : (gridSegMouse.containsMouse ? Theme.text : Theme.textMuted)
                                    Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                }
                                MouseArea {
                                    id: gridSegMouse
                                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.ArrowCursor
                                    onClicked: {
                                        root.isListView = false;
                                        FileService.setViewPref(false);
                                    }
                                }
                            }

                            Item {
                                width: 30; height: 26
                                scale: listSegMouse.pressed ? 0.90 : 1.0
                                Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }
                                SvgIcon {
                                    anchors.centerIn: parent
                                    sourceName: "list"; iconSize: 14
                                    color: root.isListView ? Theme.accent : (listSegMouse.containsMouse ? Theme.text : Theme.textMuted)
                                    Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                }
                                MouseArea {
                                    id: listSegMouse
                                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.ArrowCursor
                                    onClicked: {
                                        root.isListView = true;
                                        FileService.setViewPref(true);
                                    }
                                }
                            }
                        }
                    }
                }

                // Animated Clipboard Banner (Copy / Cut Ready)
                Rectangle {
                    readonly property bool showClip: !root.isPicker && !root.archiverActive && FileService.clipboardPaths.length > 0 && root.virtualMode === "" && !root.isInTrash
                    visible: Layout.preferredHeight > 1 || opacity > 0.01
                    Layout.fillWidth: true
                    Layout.preferredHeight: showClip ? 36 : 0
                    opacity: showClip ? 1.0 : 0.0
                    radius: 10
                    color: Theme.surfaceRaised
                    border.width: showClip ? 1 : 0
                    border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.28)
                    clip: true

                    Behavior on Layout.preferredHeight { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    Behavior on opacity { NumberAnimation { duration: 150 } }

                    RowLayout {
                        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                        anchors.leftMargin: 12; anchors.rightMargin: 8; height: 36; spacing: 8
                        SvgIcon {
                            sourceName: FileService.clipboardMode === "cut" ? "scissors" : "copy"
                            iconSize: 14; color: Theme.accent
                        }
                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: FileService.clipboardPaths.length + (FileService.clipboardPaths.length === 1 ? " item" : " items") + (FileService.clipboardMode === "cut" ? " ready to move" : " ready to copy")
                            color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 12; elide: Text.ElideRight
                        }
                        UI.Button {
                            text: "Paste Here"
                            iconName: "clipboard"; iconSize: 12
                            fontSize: 11; horizontalPadding: 10; verticalPadding: 4; radius: 7
                            variant: "primary"
                            onClicked: root.performPaste()
                        }
                        UI.Button {
                            iconName: "close"; iconSize: 11
                            fixedWidth: 24; fixedHeight: 24; radius: 6; variant: "subtle"
                            onClicked: FileService.clearClipboard()
                        }
                    }
                }

                // Animated Archive Context Banner (indicates active archive; contents render full-height in filesViewport)
                Rectangle {
                    visible: Layout.preferredHeight > 1 || opacity > 0.01
                    Layout.fillWidth: true
                    Layout.preferredHeight: root.archiverActive ? 40 : 0
                    opacity: root.archiverActive ? 1.0 : 0.0
                    radius: 10
                    color: Theme.surfaceRaised
                    border.width: root.archiverActive ? 1 : 0
                    border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.35)
                    clip: true

                    Behavior on Layout.preferredHeight { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                    Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                    RowLayout {
                        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                        anchors.leftMargin: 8; anchors.rightMargin: 8; height: 40; spacing: 8

                        UI.Button {
                            iconName: "arrow-left"; iconSize: 13
                            fixedWidth: 26; fixedHeight: 26; radius: 7; variant: "subtle"
                            onClicked: root.archiverActive = false
                        }

                        Rectangle {
                            height: 20; radius: 5
                            implicitWidth: archBadgeRow.implicitWidth + 10
                            color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
                            RowLayout {
                                id: archBadgeRow
                                anchors.centerIn: parent; spacing: 4
                                SvgIcon { sourceName: "archive"; iconSize: 11; color: Theme.accent }
                                Text {
                                    text: "ARCHIVE"
                                    color: Theme.accent
                                    font.family: Theme.fontSans; font.pixelSize: 9; font.weight: Font.Bold; font.letterSpacing: 0.5
                                }
                            }
                        }

                        Text {
                            Layout.fillWidth: true; Layout.minimumWidth: 0
                            text: root.archiverArchiveName
                            color: Theme.text
                            font.family: Theme.fontSans; font.pixelSize: 12; font.weight: Font.DemiBold
                            elide: Text.ElideMiddle
                        }

                        Text {
                            text: {
                                if (root.archiverLoading) return "Reading...";
                                if (root.archiverError !== "") return "Protected";
                                const total = (root.archiverEntries || []).length;
                                const shown = (root.filteredArchiveEntries || []).length;
                                return (shown !== total ? (shown + "/" + total) : total) + (total === 1 ? " entry" : " entries");
                            }
                            color: root.archiverError !== "" ? Theme.dangerText : Theme.textSub
                            font.family: Theme.fontMono; font.pixelSize: 11
                        }

                        UI.Button {
                            text: "Extract Here"
                            iconName: "extract"; iconSize: 12
                            fontSize: 11; horizontalPadding: 10; verticalPadding: 4; radius: 7
                            variant: "primary"
                            onClicked: root.beginExtract(root.archiverArchivePath, root.archiverArchiveName, root._archivePassword)
                        }

                        UI.Button {
                            iconName: "close"; iconSize: 11
                            fixedWidth: 26; fixedHeight: 26; radius: 7; variant: "subtle"
                            onClicked: root.archiverActive = false
                        }
                    }
                }

                // Virtualized Grid / List File Viewport + Right Preview Sidebar
                RowLayout {
                    id: filesViewportRow
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 0

                Item {
                    id: filesViewport
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.fillHeight: true
                    clip: true

                    property real _selStartX: 0
                    property real _selStartY: 0
                    property bool _selMoved: false
                    property var _selBasePaths: []

                    function beginMarquee(vx, vy, modifiers) {
                        _selStartX = vx;
                        _selStartY = vy;
                        _selMoved = false;
                        const additive = (modifiers & (Qt.ControlModifier | Qt.ShiftModifier)) !== 0;
                        _selBasePaths = additive ? root.selectedPaths.slice() : [];
                        marqueeRect.x = vx;
                        marqueeRect.y = vy;
                        marqueeRect.width = 0;
                        marqueeRect.height = 0;
                    }

                    function moveMarquee(vx, vy) {
                        const dist = Math.hypot(vx - _selStartX, vy - _selStartY);
                        if (dist > 6) {
                            _selMoved = true;
                            marqueeRect.visible = true;
                            const rx = Math.min(_selStartX, vx);
                            const ry = Math.min(_selStartY, vy);
                            const rw = Math.abs(vx - _selStartX);
                            const rh = Math.abs(vy - _selStartY);
                            marqueeRect.x = rx;
                            marqueeRect.y = ry;
                            marqueeRect.width = rw;
                            marqueeRect.height = rh;
                            updateMarqueeSelection(rx, ry, rw, rh);
                        }
                    }

                    function endMarquee() {
                        marqueeRect.visible = false;
                    }

                    function updateMarqueeSelection(rx, ry, rw, rh) {
                        const next = _selBasePaths.slice();
                        const count = viewModel.count;
                        if (!root.isListView) {
                            const cols = filesGrid.cols;
                            const cw = filesGrid.cellWidth;
                            const ch = filesGrid.cellHeight;
                            const cy = filesGrid.contentY;
                            for (let i = 0; i < count; ++i) {
                                const col = i % cols;
                                const row = Math.floor(i / cols);
                                const ix = col * cw + 4;
                                const iy = row * ch - cy + 2;
                                const iw = cw - 10;
                                const ih = ch - 10;
                                if (!(ix + iw < rx || ix > rx + rw || iy + ih < ry || iy > ry + rh)) {
                                    const p = viewModel.get(i).path;
                                    if (next.indexOf(p) === -1) next.push(p);
                                }
                            }
                        } else {
                            const cy = filesList.contentY;
                            const rowStep = 39; // 36 + 3 spacing
                            const headerOffset = 28; // 24 + 4 spacing
                            const iw = Math.max(0, filesList.width - 10);
                            for (let i = 0; i < count; ++i) {
                                const iy = headerOffset + i * rowStep - cy;
                                const ih = 36;
                                if (!(iw < rx || 0 > rx + rw || iy + ih < ry || iy > ry + rh)) {
                                    const p = viewModel.get(i).path;
                                    if (next.indexOf(p) === -1) next.push(p);
                                }
                            }
                        }
                        root.selectedPaths = next;
                    }

                    MouseArea {
                        anchors.fill: parent
                        enabled: !root.archiverActive
                        acceptedButtons: Qt.RightButton | Qt.LeftButton
                        onPressed: (mouse) => {
                            root.forceActiveFocus();
                            if (mouse.button === Qt.LeftButton && (!root.isPicker || root.pickerMultiple)) {
                                filesViewport.beginMarquee(mouse.x, mouse.y, mouse.modifiers);
                            }
                        }
                        onPositionChanged: (mouse) => {
                            if (!pressed || (mouse.buttons & Qt.LeftButton) === 0) return;
                            if (root.isPicker && !root.pickerMultiple) return;
                            filesViewport.moveMarquee(mouse.x, mouse.y);
                        }
                        onReleased: (mouse) => {
                            filesViewport.endMarquee();
                            if (mouse.button === Qt.LeftButton && !filesViewport._selMoved) {
                                root.selectedPaths = [];
                                root.lastSelectedIdx = -1;
                            }
                        }
                        onClicked: (mouse) => {
                            if (mouse.button === Qt.RightButton) {
                                root.selectedPaths = [];
                                root.lastSelectedIdx = -1;
                                openContextMenu(this, mouse, null);
                            }
                        }
                    }

                    // Full-Viewport Archive Browser (lazy-loaded)
                    Loader {
                        id: archiveLoader
                        anchors.fill: parent
                        z: 4
                        active: root.archiverActive || Boolean(item && item.opacity > 0.01)
                        sourceComponent: Item {
                            id: archiveViewport
                            anchors.fill: parent
                            clip: true
                            opacity: 0.0
                            visible: opacity > 0.01
                            Component.onCompleted: opacity = Qt.binding(() => root.archiverActive ? 1.0 : 0.0)
                            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                        transform: Translate {
                            y: root.archiverActive ? 0 : 8
                            Behavior on y { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                        }

                        // Loading / Error / Empty Archive State
                        ColumnLayout {
                            anchors.centerIn: parent
                            width: Math.min(340, parent.width - 40)
                            spacing: 10
                            opacity: (root.archiverLoading || root.archiverError !== "" || root.filteredArchiveEntries.length === 0) ? 1.0 : 0.0
                            visible: opacity > 0.01
                            z: 2
                            Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                            Rectangle {
                                Layout.alignment: Qt.AlignHCenter
                                width: 56; height: 56; radius: 16
                                color: Theme.cardBg
                                border.width: 1; border.color: Theme.borderSubtle
                                SvgIcon {
                                    anchors.centerIn: parent
                                    sourceName: root.archiverError !== "" ? "info" : (root.searchQuery.trim() !== "" ? "search" : "archive")
                                    iconSize: 24
                                    color: root.archiverError !== "" ? Theme.dangerText : (root.archiverLoading ? Theme.accent : Theme.textMuted)
                                }
                            }

                            Text {
                                Layout.fillWidth: true; Layout.minimumWidth: 0
                                horizontalAlignment: Text.AlignHCenter
                                text: root.archiverLoading
                                    ? "Reading archive..."
                                    : (root.archiverError !== ""
                                        ? "Unable to inspect archive"
                                        : (root.searchQuery.trim() !== "" ? "No matching entries" : "Archive is empty"))
                                color: Theme.text
                                font.family: Theme.fontSans; font.pixelSize: 14; font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }

                            Text {
                                Layout.fillWidth: true; Layout.minimumWidth: 0
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.WordWrap
                                text: root.archiverLoading
                                    ? root.archiverArchiveName
                                    : (root.archiverError !== ""
                                        ? root.archiverError
                                        : (root.searchQuery.trim() !== ""
                                            ? "Try a different keyword to filter entries inside this archive."
                                            : "No files or folders were found inside this archive."))
                                color: Theme.textSub
                                font.family: Theme.fontSans; font.pixelSize: 11
                            }

                            RowLayout {
                                Layout.alignment: Qt.AlignHCenter
                                spacing: 8
                                UI.Button {
                                    visible: !root.archiverLoading && root.archiverError !== ""
                                    text: "Extract Here"
                                    iconName: "extract"; iconSize: 12
                                    variant: "primary"
                                    onClicked: root.beginExtract(root.archiverArchivePath, root.archiverArchiveName, root._archivePassword)
                                }
                                UI.Button {
                                    visible: !root.archiverLoading && root.archiverError === "" && root.searchQuery.trim() !== ""
                                    text: "Clear Search"
                                    iconName: "close"; iconSize: 12
                                    onClicked: {
                                        searchField.text = "";
                                        root.searchQuery = "";
                                    }
                                }
                            }
                        }

                        ListView {
                            id: archiverList
                            anchors.fill: parent
                            clip: true
                            spacing: 4
                            boundsBehavior: Flickable.StopAtBounds
                            reuseItems: true
                            cacheBuffer: 240
                            model: root.archiverActive ? root.filteredArchiveEntries : []

                            ScrollBar.vertical: StyledScrollBar {
                                policy: archiverList.contentHeight > archiverList.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
                                baseOpacity: 0.28
                            }

                            delegate: Rectangle {
                                id: archRow
                                required property var modelData
                                readonly property string cleanPath: String(modelData.name || "").replace(/\/+$/, "")
                                readonly property int slashIdx: cleanPath.lastIndexOf("/")
                                readonly property string entryName: slashIdx >= 0 ? cleanPath.slice(slashIdx + 1) : cleanPath
                                readonly property string entryDir: slashIdx >= 0 ? cleanPath.slice(0, slashIdx) : ""

                                width: Math.max(0, ListView.view.width - (archiverList.contentHeight > archiverList.height ? 10 : 0))
                                height: entryDir !== "" ? 42 : 36
                                radius: 8
                                clip: true
                                color: archRowMouse.containsMouse
                                    ? Theme.cardHover
                                    : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.035)
                                border.width: 1
                                border.color: archRowMouse.containsMouse
                                    ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.16)
                                    : "transparent"
                                scale: archRowMouse.pressed ? 0.99 : 1.0

                                Behavior on color { ColorAnimation { duration: 130; easing.type: Easing.OutCubic } }
                                Behavior on border.color { ColorAnimation { duration: 130; easing.type: Easing.OutCubic } }
                                Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                MouseArea {
                                    id: archRowMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10; anchors.rightMargin: 12
                                    spacing: 10

                                    Rectangle {
                                        width: 26; height: 26; radius: 7
                                        color: Theme.cardBg
                                        SvgIcon {
                                            anchors.centerIn: parent
                                            sourceName: root.iconFor(archRow.modelData.type)
                                            iconSize: 14
                                            color: root.iconColorFor(archRow.modelData.type)
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        spacing: 1

                                        Text {
                                            Layout.fillWidth: true; Layout.minimumWidth: 0
                                            text: archRow.entryName
                                            color: Theme.text
                                            font.family: Theme.fontSans; font.pixelSize: 12; font.weight: Font.Medium
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            visible: archRow.entryDir !== ""
                                            Layout.fillWidth: true; Layout.minimumWidth: 0
                                            text: archRow.entryDir
                                            color: Theme.textMuted
                                            font.family: Theme.fontMono; font.pixelSize: 10
                                            elide: Text.ElideMiddle
                                        }
                                    }

                                    Text {
                                        text: archRow.modelData.type === "folder" ? "Folder" : String(archRow.modelData.meta || "Compressed")
                                        color: Theme.textMuted
                                        font.family: Theme.fontMono; font.pixelSize: 10
                                    }
                                }
                            }
                        }
                    }
                    }

                    // Rubber-band Marquee Selection Box
                    Rectangle {
                        id: marqueeRect
                        visible: false
                        z: 10
                        radius: 4
                        color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
                        border.width: 1
                        border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.65)
                    }

                    // Empty / Error State Overlay
                    ColumnLayout {
                        id: emptyStateOverlay
                        readonly property bool isNormalEmpty: root.loadError === "" && root.searchQuery.trim() === "" && root.virtualMode === "" && !root.isInTrash
                        readonly property int clipCount: (FileService.clipboardPaths || []).length
                        anchors.centerIn: parent
                        width: Math.min(440, parent.width - 40)
                        spacing: 10
                        opacity: (!root.archiverActive && root.virtualMode !== "home" && !root.isLoading && root._hasLoadedOnce && root.visibleItems.length === 0) ? 1.0 : 0.0
                        visible: opacity > 0.01
                        z: 2
                        Behavior on opacity { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: emptyCardRow.implicitHeight + 28
                            radius: 14
                            clip: true
                            color: Theme.cardBg
                            border.width: 1
                            border.color: root.loadError !== "" ? Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.35) : Theme.borderSubtle

                            RowLayout {
                                id: emptyCardRow
                                anchors.fill: parent
                                anchors.margins: 14
                                spacing: 12

                                Rectangle {
                                    Layout.alignment: Qt.AlignVCenter
                                    width: 40; height: 40; radius: 10
                                    color: Theme.surfaceRaised
                                    border.width: 1; border.color: Theme.borderSubtle
                                    SvgIcon {
                                        anchors.centerIn: parent
                                        sourceName: root.loadError !== "" ? "info" : (root.searchQuery !== "" ? "search" : (root.virtualMode === "starred" ? "star" : (root.isInTrash ? "trash" : "folder")))
                                        iconSize: 18
                                        color: root.loadError !== "" ? Theme.dangerText : Theme.textMuted
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    Layout.alignment: Qt.AlignVCenter
                                    spacing: 2

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: root.loadError !== ""
                                            ? root.loadError
                                            : (root.searchQuery.trim() !== ""
                                                ? "No matching items"
                                                : (root.virtualMode === "starred"
                                                    ? "No starred items yet"
                                                    : (root.isInTrash ? "Trash is empty" : "Empty folder")))
                                        color: Theme.text
                                        font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.DemiBold
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        wrapMode: emptyStateOverlay.isNormalEmpty ? Text.NoWrap : Text.WordWrap
                                        elide: emptyStateOverlay.isNormalEmpty ? Text.ElideMiddle : Text.ElideRight
                                        text: root.loadError !== ""
                                            ? "Check that the directory exists and you have read permissions"
                                            : (root.searchQuery.trim() !== ""
                                                ? "Try another keyword or press Enter for a deep scan"
                                                : (root.virtualMode === "starred"
                                                    ? "Right-click any item and choose Star for quick access"
                                                    : (root.isInTrash
                                                        ? "Items moved to Trash will appear here"
                                                        : (root.displayPath(root.currentPath) + " • " + (root.showHidden ? "hidden on" : "hidden off")))))
                                        color: Theme.textMuted
                                        font.family: emptyStateOverlay.isNormalEmpty ? Theme.fontMono : Theme.fontSans
                                        font.pixelSize: 11
                                    }
                                }

                                RowLayout {
                                    Layout.alignment: Qt.AlignVCenter
                                    spacing: 6

                                    UI.Button {
                                        visible: root.loadError !== ""
                                        text: "Go Home"
                                        iconName: "home"; iconSize: 13
                                        variant: "primary"
                                        fixedHeight: 30
                                        onClicked: root.navigateTo(FileService.homeDir)
                                    }
                                    UI.Button {
                                        visible: root.loadError === "" && (root.searchQuery.trim() !== "" || root.isDeepSearch)
                                        text: "Clear"
                                        iconName: "close"; iconSize: 12
                                        fixedHeight: 30
                                        onClicked: {
                                            searchField.text = "";
                                            root.searchQuery = "";
                                            if (root.isDeepSearch) root.refreshCurrent();
                                        }
                                    }
                                    UI.Button {
                                        visible: emptyStateOverlay.isNormalEmpty && !root.isPicker && emptyStateOverlay.clipCount > 0
                                        iconName: "clipboard"; iconSize: 13
                                        fixedWidth: 30
                                        fixedHeight: 30
                                        horizontalPadding: 0
                                        onClicked: root.performPaste()
                                    }
                                    UI.Button {
                                        visible: emptyStateOverlay.isNormalEmpty
                                        text: "New Folder"
                                        variant: "primary"
                                        fixedHeight: 30
                                        onClicked: root.openInputModal("mkdir", "New Folder", "New Folder", "")
                                    }
                                }
                            }
                        }

                        // Quiet clickable shortcut hints for normal empty folders
                        Row {
                            Layout.alignment: Qt.AlignHCenter
                            visible: emptyStateOverlay.isNormalEmpty
                            spacing: 14

                            Repeater {
                                model: {
                                    const hints = [
                                        { key: "^⇧N", label: "Folder", id: "mkdir" },
                                        { key: "^N", label: "File", id: "mkfile" }
                                    ];
                                    if (!root.showHidden) {
                                        hints.push({ key: "^H", label: "Hidden", id: "hidden" });
                                    }
                                    if (!root.isPicker && emptyStateOverlay.clipCount > 0) {
                                        hints.push({ key: "^V", label: "Paste " + emptyStateOverlay.clipCount, id: "paste" });
                                    }
                                    return hints;
                                }

                                Item {
                                    id: hintItem
                                    required property var modelData
                                    implicitWidth: hintRow.implicitWidth
                                    implicitHeight: hintRow.implicitHeight
                                    scale: hintMouse.pressed ? 0.94 : 1.0
                                    Behavior on scale {
                                        enabled: !Theme.reduceMotion
                                        NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot }
                                    }

                                    Row {
                                        id: hintRow
                                        spacing: 4
                                        Text {
                                            text: hintItem.modelData.key
                                            color: hintMouse.containsMouse ? Theme.text : Theme.textSub
                                            font.family: Theme.fontMono; font.pixelSize: 10
                                            Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                        }
                                        Text {
                                            text: hintItem.modelData.label
                                            color: hintMouse.containsMouse ? Theme.textSub : Theme.textMuted
                                            font.family: Theme.fontSans; font.pixelSize: 10
                                            Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                        }
                                    }

                                    MouseArea {
                                        id: hintMouse
                                        anchors.fill: parent
                                        anchors.margins: -4
                                        hoverEnabled: true
                                        cursorShape: Qt.ArrowCursor
                                        onClicked: {
                                            const id = hintItem.modelData.id;
                                            if (id === "mkdir") root.openInputModal("mkdir", "New Folder", "New Folder", "");
                                            else if (id === "mkfile") root.openInputModal("mkfile", "New File", "untitled.txt", "");
                                            else if (id === "hidden") { root.showHidden = true; FileService.setHiddenPref(true); root.refreshCurrent(); }
                                            else if (id === "paste") root.performPaste();
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Home Page (Quick Actions + Storage Overview)
                    FilesHomeView {
                        id: homePageView
                        anchors.fill: parent
                        active: !root.archiverActive && root.virtualMode === "home"
                        onNavigateRequested: (path) => root.navigateTo(path)
                        onOpenInNewTabRequested: (path) => root.openTab(path, "", true)
                    }

                    // Virtualized Grid View (Balanced col math from target width + ScrollBar gutter)
                    GridView {
                        id: filesGrid
                        opacity: (!root.archiverActive && root.virtualMode !== "home" && !root.isListView) ? 1.0 : 0.0
                        visible: opacity > 0.01
                        anchors.fill: parent
                        clip: true
                        interactive: false
                        boundsBehavior: Flickable.StopAtBounds
                        reuseItems: true
                        cacheBuffer: 240
                        readonly property real targetViewportWidth: Math.max(200, filesViewportRow.width - (root.showPreviewPanel ? previewPanelHost.targetWidth : 0))
                        readonly property int cols: Math.max(2, Math.floor((targetViewportWidth - 10) / 160))
                        cellWidth: Math.floor((width - 10) / cols)
                        cellHeight: 138
                        model: !root.isListView ? viewModel : emptyModel
                        Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                        onColsChanged: {
                            root._transitionsEnabled = false;
                            animEnableTimer.interval = 60;
                            animEnableTimer.restart();
                        }

                        WheelHandler {
                            enabled: !root.anyModalOpen && !root.archiverActive
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                            onWheel: (event) => {
                                const maxY = Math.max(0, filesGrid.contentHeight - filesGrid.height);
                                const delta = event.pixelDelta.y !== 0 ? (event.pixelDelta.y * 2.0) : (event.angleDelta.y * 1.5);
                                filesGrid.contentY = Math.max(0, Math.min(maxY, filesGrid.contentY - delta));
                            }
                        }

                        Transition {
                            id: gridAddTrans
                            ParallelAnimation {
                                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 190; easing.type: Easing.OutCubic }
                                NumberAnimation { property: "scale"; from: 0.88; to: 1.0; duration: 230; easing.type: Easing.OutBack; easing.overshoot: 0.85 }
                            }
                        }
                        Transition {
                            id: gridRemoveTrans
                            ParallelAnimation {
                                NumberAnimation { property: "opacity"; to: 0.0; duration: 150; easing.type: Easing.OutCubic }
                                NumberAnimation { property: "scale"; to: 0.85; duration: 150; easing.type: Easing.OutCubic }
                            }
                        }
                        Transition {
                            id: gridMoveTrans
                            NumberAnimation { properties: "x,y"; duration: 250; easing.type: Easing.OutCubic }
                        }

                        add: (root._transitionsEnabled && !Theme.reduceMotion) ? gridAddTrans : null
                        remove: (root._transitionsEnabled && !Theme.reduceMotion) ? gridRemoveTrans : null
                        displaced: (root._transitionsEnabled && !Theme.reduceMotion) ? gridMoveTrans : null
                        move: (root._transitionsEnabled && !Theme.reduceMotion) ? gridMoveTrans : null

                        ScrollBar.vertical: StyledScrollBar {
                            policy: filesGrid.contentHeight > filesGrid.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
                            baseOpacity: 0.28
                        }

                        delegate: Item {
                            id: gridDelegate
                            required property int index
                            required property string name
                            required property string displayHtml
                            required property string path
                            required property string parentDir
                            required property string relPath
                            required property string type
                            required property double size
                            required property double mtime
                            required property string modifiedText
                            required property string meta

                            width: filesGrid.cellWidth
                            height: filesGrid.cellHeight

                            readonly property var itemObj: ({
                                name: name, path: path, parentDir: parentDir, relPath: relPath,
                                type: type, size: size, mtime: mtime, modifiedText: modifiedText, meta: meta
                            })
                            readonly property bool isSel: root.isPathSelected(path)
                            readonly property bool isRevealFlash: root.revealFlashPath === path && root.revealFlashStrength > 0.01
                            readonly property bool isCut: FileService.clipboardMode === "cut" && FileService.clipboardPaths.indexOf(path) !== -1
                            readonly property bool isStar: FileService.isStarred(path)
                            readonly property color itemColor: root.iconColorFor(type)

                            onPathChanged: gridThumbBox.loadThumb()
                            onTypeChanged: gridThumbBox.loadThumb()
                            GridView.onPooled: {
                                gridThumbBox.videoThumbUrl = "";
                                gridDelegate.opacity = 1.0;
                                gridDelegate.scale = 1.0;
                            }
                            GridView.onReused: {
                                gridDelegate.opacity = 1.0;
                                gridDelegate.scale = 1.0;
                                gridThumbBox.loadThumb();
                            }

                            Rectangle {
                                id: gridCard
                                anchors.fill: parent
                                anchors.topMargin: 2
                                anchors.leftMargin: 4
                                anchors.rightMargin: 6
                                anchors.bottomMargin: 8
                                radius: 12
                                clip: true
                                opacity: isCut ? 0.46 : 1.0
                                color: gridFolderDrop.containsDrag
                                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.22)
                                    : (isRevealFlash
                                        ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14 + 0.16 * root.revealFlashStrength)
                                        : (isSel
                                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
                                            : (gMouse.containsMouse ? Theme.cardHover : Theme.cardBg)))
                                border.width: gridFolderDrop.containsDrag ? 2 : (isSel || isRevealFlash ? 1.5 : 1)
                                border.color: gridFolderDrop.containsDrag
                                    ? Theme.accent
                                    : (isRevealFlash
                                        ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.62 + 0.36 * root.revealFlashStrength)
                                        : (isSel
                                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.62)
                                            : (gMouse.containsMouse ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.26) : Theme.borderSubtle)))
                                scale: gMouse.pressed ? 0.96 : 1.0

                                Drag.active: gridDragHandler.active
                                Drag.dragType: Drag.Automatic
                                Drag.supportedActions: Qt.MoveAction | Qt.CopyAction
                                Drag.hotSpot: Qt.point(16, 16)
                                Drag.imageSource: Qt.resolvedUrl("../assets/icons/" + root.iconFor(gridDelegate.type) + ".svg")
                                Drag.mimeData: root.buildDragMime(gridDelegate.path)

                                DropArea {
                                    id: gridFolderDrop
                                    anchors.fill: parent
                                    enabled: !root.isPicker && gridDelegate.type === "folder" && !root.archiverActive
                                    onEntered: (drag) => { drag.accepted = root.canDropToDir(drag, gridDelegate.path); }
                                    onDropped: (drop) => root.handleDropToDir(drop, gridDelegate.path)
                                }

                                DragHandler {
                                    id: gridDragHandler
                                    enabled: !root.anyModalOpen && !root.archiverActive
                                    target: null
                                    acceptedButtons: Qt.LeftButton
                                    onActiveChanged: {
                                        if (active && !root.isPathSelected(gridDelegate.path)) {
                                            root.selectedPaths = [gridDelegate.path];
                                            root.lastSelectedIdx = index;
                                        }
                                    }
                                }

                                Behavior on opacity { NumberAnimation { duration: Math.max(70, Math.round(140 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutCubic } }
                                Behavior on color { enabled: !gridDelegate.isRevealFlash; ColorAnimation { duration: Math.max(70, Math.round(130 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutCubic } }
                                Behavior on border.color { enabled: !gridDelegate.isRevealFlash; ColorAnimation { duration: Math.max(70, Math.round(130 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutCubic } }
                                Behavior on scale { NumberAnimation { duration: Math.max(80, Math.round(160 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.topMargin: 4
                                    anchors.leftMargin: 4
                                    anchors.rightMargin: 4
                                    anchors.bottomMargin: 8
                                    spacing: 8

                                    Rectangle {
                                        id: gridThumbBox
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        radius: 8
                                        clip: true
                                        color: Qt.rgba(itemColor.r, itemColor.g, itemColor.b, 0.06)
                                        border.width: gridPreviewImg.status === Image.Ready ? 0 : 1
                                        border.color: Theme.borderSubtle
                                        property string videoThumbUrl: ""
                                        readonly property string thumbUrl: gridDelegate.type === "image"
                                            ? FileService.fileUrl(gridDelegate.path)
                                            : (gridDelegate.type === "video" ? videoThumbUrl : "")
                                        function loadThumb() {
                                            videoThumbUrl = "";
                                            if (gridDelegate.type === "video") {
                                                const reqPath = gridDelegate.path;
                                                FileService.requestVideoThumb(reqPath, (url) => {
                                                    if (gridDelegate && gridDelegate.path === reqPath) gridThumbBox.videoThumbUrl = url;
                                                });
                                            }
                                        }
                                        Component.onCompleted: loadThumb()
                                        AdaptiveClipRect {
                                            anchors.fill: parent
                                            radius: gridPreviewImg.opacity > 0.01 ? 8 : 0
                                            color: "transparent"
                                            visible: gridPreviewImg.opacity > 0.01
                                            Image {
                                                id: gridPreviewImg
                                                anchors.fill: parent
                                                source: gridThumbBox.thumbUrl
                                                fillMode: Image.PreserveAspectCrop
                                                asynchronous: true
                                                sourceSize: Qt.size(320, 200)
                                                opacity: status === Image.Ready ? 1 : 0
                                                visible: opacity > 0.01
                                                Behavior on opacity { NumberAnimation { duration: Math.max(80, Math.round(160 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutCubic } }
                                            }
                                        }
                                        SvgIcon {
                                            anchors.centerIn: parent
                                            sourceName: root.iconFor(gridDelegate.type)
                                            iconSize: gridDelegate.type === "folder" ? 50 : 42
                                            color: itemColor
                                            opacity: gridPreviewImg.status === Image.Ready ? 0.0 : 1.0
                                            visible: opacity > 0.01
                                            Behavior on opacity { NumberAnimation { duration: Math.max(80, Math.round(160 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutCubic } }
                                        }
                                        Rectangle {
                                            z: 2
                                            visible: isStar
                                            anchors.top: parent.top; anchors.right: parent.right
                                            anchors.topMargin: 6; anchors.rightMargin: 6
                                            width: 18; height: 18; radius: 5
                                            color: gridPreviewImg.status === Image.Ready ? Qt.rgba(Theme.pillBg.r, Theme.pillBg.g, Theme.pillBg.b, 0.72) : "transparent"
                                            SvgIcon {
                                                anchors.centerIn: parent
                                                sourceName: "star"; iconSize: 11; color: Theme.accent
                                            }
                                        }
                                        Rectangle {
                                            z: 2
                                            visible: gridDelegate.type === "video" && gridPreviewImg.status === Image.Ready
                                            anchors.bottom: parent.bottom; anchors.right: parent.right
                                            anchors.bottomMargin: 6; anchors.rightMargin: 6
                                            width: 20; height: 16; radius: 4
                                            color: Qt.rgba(Theme.pillBg.r, Theme.pillBg.g, Theme.pillBg.b, 0.76)
                                            SvgIcon {
                                                anchors.centerIn: parent
                                                sourceName: "play"; iconSize: 9; color: Theme.text
                                            }
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.leftMargin: 4
                                        Layout.rightMargin: 4
                                        spacing: 6

                                        Text {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            textFormat: gridDelegate.displayHtml !== "" ? Text.RichText : Text.PlainText
                                            text: gridDelegate.displayHtml !== "" ? gridDelegate.displayHtml : gridDelegate.name
                                            color: Theme.text
                                            font.family: Theme.fontSans; font.pixelSize: 12; font.weight: Font.Medium
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            readonly property string displayMeta: (gridDelegate.type === "folder" && gridDelegate.meta === "Folder") ? "" : gridDelegate.meta
                                            visible: displayMeta !== ""
                                            text: displayMeta
                                            color: Theme.textSub
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
                                            horizontalAlignment: Text.AlignRight
                                        }
                                    }
                                }

                                MouseArea {
                                    id: gMouse
                                    anchors.fill: parent; hoverEnabled: true
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                                    onClicked: (mouse) => {
                                        if (mouse.button === Qt.MiddleButton) {
                                            if (!root.isPicker && gridDelegate.type === "folder") root.openTab(gridDelegate.path, "", true);
                                        } else if (mouse.button === Qt.RightButton) {
                                            root.handleItemRightClick(this, mouse, gridDelegate.itemObj, index);
                                        } else {
                                            root.handleItemClick(gridDelegate.itemObj, index, mouse);
                                        }
                                    }
                                    onDoubleClicked: (mouse) => {
                                        if (mouse.button === Qt.LeftButton) {
                                            root.handleItemDoubleClick(gridDelegate.itemObj);
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Virtualized List View with Sortable Column Header (A2: Ghost Icon Hairline Table)
                    Rectangle {
                        opacity: (!root.archiverActive && root.virtualMode !== "home" && root.isListView) ? 1.0 : 0.0
                        visible: opacity > 0.01
                        anchors.fill: parent
                        clip: true
                        color: "transparent"
                        Behavior on opacity { NumberAnimation { duration: Math.max(70, Math.round(150 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutCubic } }

                        ColumnLayout {
                            anchors.fill: parent
                            spacing: 0

                        // Column Header
                        Rectangle {
                            visible: root.visibleItems.length > 0
                            Layout.fillWidth: true
                            height: 28
                            color: "transparent"

                            Rectangle {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                height: 1
                                color: Theme.borderSubtle
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 14
                                anchors.rightMargin: 14 + (filesList.contentHeight > filesList.height ? 10 : 0)
                                spacing: 12

                                MouseArea {
                                    id: hdrNameMouse
                                    Layout.fillWidth: true; Layout.fillHeight: true
                                    hoverEnabled: true
                                    cursorShape: Qt.ArrowCursor
                                    onClicked: root.toggleSortColumn("name")
                                    Row {
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 4
                                        scale: hdrNameMouse.pressed ? 0.96 : 1.0
                                        Behavior on scale { NumberAnimation { duration: Math.max(70, Math.round(130 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }
                                        Text {
                                            text: "Name"
                                            color: root.sortBy === "name" ? Theme.text : (hdrNameMouse.containsMouse ? Theme.textSub : Theme.textMuted)
                                            font.family: Theme.fontSans; font.pixelSize: 11; font.weight: Font.DemiBold
                                            Behavior on color { ColorAnimation { duration: Math.max(60, Math.round(120 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutCubic } }
                                        }
                                        SvgIcon {
                                            anchors.verticalCenter: parent.verticalCenter
                                            visible: root.sortBy === "name"
                                            sourceName: "arrow-up"; iconSize: 11; color: Theme.accent
                                            rotation: root.sortAsc ? 0 : 180
                                            Behavior on rotation { NumberAnimation { duration: Math.max(70, Math.round(160 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutCubic } }
                                        }
                                    }
                                }

                                MouseArea {
                                    id: hdrModMouse
                                    Layout.preferredWidth: 96; Layout.fillHeight: true
                                    hoverEnabled: true
                                    cursorShape: Qt.ArrowCursor
                                    onClicked: root.toggleSortColumn("mtime")
                                    Row {
                                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                        spacing: 3
                                        scale: hdrModMouse.pressed ? 0.96 : 1.0
                                        Behavior on scale { NumberAnimation { duration: Math.max(70, Math.round(130 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }
                                        SvgIcon {
                                            anchors.verticalCenter: parent.verticalCenter
                                            visible: root.sortBy === "mtime"
                                            sourceName: "arrow-up"; iconSize: 11; color: Theme.accent
                                            rotation: root.sortAsc ? 0 : 180
                                            Behavior on rotation { NumberAnimation { duration: Math.max(70, Math.round(160 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutCubic } }
                                        }
                                        Text {
                                            text: "Modified"
                                            color: root.sortBy === "mtime" ? Theme.text : (hdrModMouse.containsMouse ? Theme.textSub : Theme.textMuted)
                                            font.family: Theme.fontSans; font.pixelSize: 11; font.weight: Font.DemiBold
                                            Behavior on color { ColorAnimation { duration: Math.max(60, Math.round(120 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutCubic } }
                                        }
                                    }
                                }

                                MouseArea {
                                    id: hdrSizeMouse
                                    Layout.preferredWidth: 72; Layout.fillHeight: true
                                    hoverEnabled: true
                                    cursorShape: Qt.ArrowCursor
                                    onClicked: root.toggleSortColumn("size")
                                    Row {
                                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                        spacing: 3
                                        scale: hdrSizeMouse.pressed ? 0.96 : 1.0
                                        Behavior on scale { NumberAnimation { duration: Math.max(70, Math.round(130 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }
                                        SvgIcon {
                                            anchors.verticalCenter: parent.verticalCenter
                                            visible: root.sortBy === "size"
                                            sourceName: "arrow-up"; iconSize: 11; color: Theme.accent
                                            rotation: root.sortAsc ? 0 : 180
                                            Behavior on rotation { NumberAnimation { duration: Math.max(70, Math.round(160 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutCubic } }
                                        }
                                        Text {
                                            text: "Size"
                                            color: root.sortBy === "size" ? Theme.text : (hdrSizeMouse.containsMouse ? Theme.textSub : Theme.textMuted)
                                            font.family: Theme.fontSans; font.pixelSize: 11; font.weight: Font.DemiBold
                                            Behavior on color { ColorAnimation { duration: Math.max(60, Math.round(120 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutCubic } }
                                        }
                                    }
                                }
                            }
                        }

                        ListView {
                            id: filesList
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            interactive: false
                            boundsBehavior: Flickable.StopAtBounds
                            reuseItems: true
                            cacheBuffer: 240
                            spacing: 0
                            model: root.isListView ? viewModel : emptyModel

                            WheelHandler {
                                enabled: !root.anyModalOpen && !root.archiverActive
                                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                                onWheel: (event) => {
                                    const maxY = Math.max(0, filesList.contentHeight - filesList.height);
                                    const delta = event.pixelDelta.y !== 0 ? (event.pixelDelta.y * 2.0) : (event.angleDelta.y * 1.5);
                                    filesList.contentY = Math.max(0, Math.min(maxY, filesList.contentY - delta));
                                }
                            }

                            Transition {
                                id: listAddTrans
                                ParallelAnimation {
                                    NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Math.max(80, Math.round(190 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutCubic }
                                    NumberAnimation { property: "scale"; from: 0.96; to: 1.0; duration: Math.max(80, Math.round(210 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutCubic }
                                }
                            }
                            Transition {
                                id: listRemoveTrans
                                ParallelAnimation {
                                    NumberAnimation { property: "opacity"; to: 0.0; duration: Math.max(70, Math.round(160 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutCubic }
                                    NumberAnimation { property: "scale"; to: 0.94; duration: Math.max(70, Math.round(160 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutCubic }
                                }
                            }
                            Transition {
                                id: listMoveTrans
                                NumberAnimation { properties: "x,y"; duration: Math.max(90, Math.round(240 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutCubic }
                            }

                            add: (root._transitionsEnabled && !Theme.reduceMotion) ? listAddTrans : null
                            remove: (root._transitionsEnabled && !Theme.reduceMotion) ? listRemoveTrans : null
                            displaced: (root._transitionsEnabled && !Theme.reduceMotion) ? listMoveTrans : null
                            move: (root._transitionsEnabled && !Theme.reduceMotion) ? listMoveTrans : null

                            ScrollBar.vertical: StyledScrollBar {
                                policy: filesList.contentHeight > filesList.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
                                baseOpacity: 0.28
                            }

                            delegate: Item {
                                id: listDelegate
                                required property int index
                                required property string name
                                required property string displayHtml
                                required property string path
                                required property string parentDir
                                required property string relPath
                                required property string type
                                required property double size
                                required property double mtime
                                required property string modifiedText
                                required property string meta

                                readonly property var itemObj: ({
                                    name: name, path: path, parentDir: parentDir, relPath: relPath,
                                    type: type, size: size, mtime: mtime, modifiedText: modifiedText, meta: meta
                                })
                                readonly property bool isSel: root.isPathSelected(path)
                                readonly property bool isRevealFlash: root.revealFlashPath === path && root.revealFlashStrength > 0.01
                                readonly property bool isCut: FileService.clipboardMode === "cut" && FileService.clipboardPaths.indexOf(path) !== -1
                                readonly property bool isStar: FileService.isStarred(path)
                                readonly property color itemColor: root.iconColorFor(type)

                                width: Math.max(0, filesList.width - (filesList.contentHeight > filesList.height ? 10 : 0))
                                height: 36

                                onPathChanged: listThumbBox.loadThumb()
                                onTypeChanged: listThumbBox.loadThumb()
                                ListView.onPooled: {
                                    listThumbBox.videoThumbUrl = "";
                                    rowMouse._marqueeActive = false;
                                    listDelegate.opacity = 1.0;
                                    listDelegate.scale = 1.0;
                                }
                                ListView.onReused: {
                                    rowMouse._marqueeActive = false;
                                    listDelegate.opacity = 1.0;
                                    listDelegate.scale = 1.0;
                                    listThumbBox.loadThumb();
                                }

                                Rectangle {
                                    id: listCard
                                    anchors.fill: parent
                                    radius: 8
                                    clip: true
                                    opacity: isCut ? 0.46 : 1.0
                                    color: listFolderDrop.containsDrag
                                        ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.22)
                                        : (isRevealFlash
                                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14 + 0.18 * root.revealFlashStrength)
                                            : (isSel
                                                ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
                                                : (rowMouse.containsMouse ? Theme.cardHover : "transparent")))
                                    border.width: listFolderDrop.containsDrag ? 2 : (isRevealFlash ? 1.5 : 0)
                                    border.color: listFolderDrop.containsDrag
                                        ? Theme.accent
                                        : (isRevealFlash
                                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.85 * root.revealFlashStrength)
                                            : "transparent")
                                    scale: rowMouse.pressed ? 0.992 : 1.0

                                    // Left accent selection pill
                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 3
                                        height: 18
                                        radius: 2
                                        color: Theme.accent
                                        opacity: listDelegate.isSel ? 1.0 : 0.0
                                        visible: opacity > 0.01
                                        Behavior on opacity { NumberAnimation { duration: Math.max(60, Math.round(130 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutCubic } }
                                    }

                                    // Full-width bottom hairline separator
                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        height: 1
                                        color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.09)
                                        opacity: (listDelegate.index < viewModel.count - 1 && !listDelegate.isSel && !rowMouse.containsMouse && !listFolderDrop.containsDrag) ? 1.0 : 0.0
                                        visible: opacity > 0.01
                                        Behavior on opacity { NumberAnimation { duration: Math.max(60, Math.round(120 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutCubic } }
                                    }

                                    Drag.active: listDragHandler.active
                                    Drag.dragType: Drag.Automatic
                                    Drag.supportedActions: Qt.MoveAction | Qt.CopyAction
                                    Drag.hotSpot: Qt.point(16, 16)
                                    Drag.imageSource: Qt.resolvedUrl("../assets/icons/" + root.iconFor(listDelegate.type) + ".svg")
                                    Drag.mimeData: root.buildDragMime(listDelegate.path)

                                    DropArea {
                                        id: listFolderDrop
                                        anchors.fill: parent
                                        enabled: !root.isPicker && listDelegate.type === "folder" && !root.archiverActive
                                        onEntered: (drag) => { drag.accepted = root.canDropToDir(drag, listDelegate.path); }
                                        onDropped: (drop) => root.handleDropToDir(drop, listDelegate.path)
                                    }

                                    Item {
                                        id: listDragArea
                                        x: 0; y: 0; height: parent.height
                                        width: listDelegate.isSel ? parent.width : Math.min(parent.width - 196, 48 + listNameText.implicitWidth + 16)
                                        DragHandler {
                                            id: listDragHandler
                                            enabled: !root.anyModalOpen && !root.archiverActive
                                            target: null
                                            acceptedButtons: Qt.LeftButton
                                            onActiveChanged: {
                                                if (active && !root.isPathSelected(listDelegate.path)) {
                                                    root.selectedPaths = [listDelegate.path];
                                                    root.lastSelectedIdx = index;
                                                }
                                            }
                                        }
                                    }

                                    Behavior on opacity { NumberAnimation { duration: Math.max(60, Math.round(140 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutCubic } }
                                    Behavior on color { ColorAnimation { duration: Math.max(60, Math.round(120 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutCubic } }
                                    Behavior on border.color { ColorAnimation { duration: Math.max(60, Math.round(120 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutCubic } }
                                    Behavior on scale { NumberAnimation { duration: Math.max(70, Math.round(140 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 14; spacing: 12

                                        Item {
                                            id: listThumbBox
                                            Layout.preferredWidth: 20
                                            Layout.preferredHeight: 20
                                            property string videoThumbUrl: ""
                                            readonly property string thumbUrl: listDelegate.type === "image"
                                                ? FileService.fileUrl(listDelegate.path)
                                                : (listDelegate.type === "video" ? videoThumbUrl : "")
                                            function loadThumb() {
                                                videoThumbUrl = "";
                                                if (listDelegate.type === "video") {
                                                    const reqPath = listDelegate.path;
                                                    FileService.requestVideoThumb(reqPath, (url) => {
                                                        if (listDelegate && listDelegate.path === reqPath) listThumbBox.videoThumbUrl = url;
                                                    });
                                                }
                                            }
                                            Component.onCompleted: loadThumb()
                                            AdaptiveClipRect {
                                                anchors.fill: parent
                                                radius: listPreviewImg.opacity > 0.01 ? 5 : 0
                                                color: "transparent"
                                                visible: listPreviewImg.opacity > 0.01
                                                Image {
                                                    id: listPreviewImg
                                                    anchors.fill: parent
                                                    source: listThumbBox.thumbUrl
                                                    fillMode: Image.PreserveAspectCrop
                                                    asynchronous: true
                                                    sourceSize: Qt.size(40, 40)
                                                    opacity: status === Image.Ready ? 1 : 0
                                                    visible: opacity > 0.01
                                                    Behavior on opacity { NumberAnimation { duration: Math.max(70, Math.round(160 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutCubic } }
                                                }
                                            }
                                            // Quiet hairline border only for image/video thumbnails
                                            Rectangle {
                                                anchors.fill: parent
                                                radius: 5
                                                color: "transparent"
                                                border.width: 1
                                                border.color: Theme.borderSubtle
                                                opacity: listPreviewImg.status === Image.Ready ? 1.0 : 0.0
                                                visible: opacity > 0.01
                                                Behavior on opacity { NumberAnimation { duration: Math.max(70, Math.round(160 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutCubic } }
                                            }
                                            SvgIcon {
                                                anchors.centerIn: parent
                                                sourceName: root.iconFor(listDelegate.type)
                                                iconSize: 16
                                                color: itemColor
                                                opacity: listPreviewImg.status === Image.Ready ? 0.0 : 1.0
                                                visible: opacity > 0.01
                                                Behavior on opacity { NumberAnimation { duration: Math.max(70, Math.round(160 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutCubic } }
                                            }
                                        }

                                        Text {
                                            id: listNameText
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            textFormat: listDelegate.displayHtml !== "" ? Text.RichText : Text.PlainText
                                            text: listDelegate.displayHtml !== "" ? listDelegate.displayHtml : listDelegate.name
                                            color: Theme.text
                                            font.family: Theme.fontSans; font.pixelSize: 12; font.weight: Font.DemiBold
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            visible: Boolean(listDelegate.relPath)
                                            text: listDelegate.relPath || ""
                                            color: Theme.textMuted
                                            font.family: Theme.fontSans; font.pixelSize: 11
                                            elide: Text.ElideMiddle
                                            Layout.maximumWidth: 140
                                        }

                                        SvgIcon {
                                            visible: isStar
                                            sourceName: "star"; iconSize: 11; color: Theme.accent
                                        }

                                        Text {
                                            Layout.preferredWidth: 96
                                            horizontalAlignment: Text.AlignRight
                                            text: listDelegate.modifiedText || ""
                                            color: Theme.textSub
                                            font.family: Theme.fontMono; font.pixelSize: 11
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            Layout.preferredWidth: 72
                                            horizontalAlignment: Text.AlignRight
                                            text: listDelegate.type === "folder" ? "—" : FileService.formatSize(listDelegate.size)
                                            color: listDelegate.type === "folder" ? Theme.textSub : Theme.text
                                            opacity: listDelegate.type === "folder" ? 0.6 : 0.85
                                            font.family: Theme.fontMono; font.pixelSize: 11
                                            elide: Text.ElideRight
                                        }
                                    }

                                    MouseArea {
                                        id: rowMouse
                                        anchors.fill: parent; hoverEnabled: true
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                                        property bool _marqueeActive: false
                                        onPressed: (mouse) => {
                                            _marqueeActive = false;
                                            filesViewport._selMoved = false;
                                            if (mouse.button === Qt.LeftButton && (!root.isPicker || root.pickerMultiple)) {
                                                if (mouse.x > listDragArea.width && !listDelegate.isSel) {
                                                    _marqueeActive = true;
                                                    const pt = rowMouse.mapToItem(filesViewport, mouse.x, mouse.y);
                                                    filesViewport.beginMarquee(pt.x, pt.y, mouse.modifiers);
                                                }
                                            }
                                        }
                                        onPositionChanged: (mouse) => {
                                            if (!_marqueeActive || !pressed || (mouse.buttons & Qt.LeftButton) === 0) return;
                                            const pt = rowMouse.mapToItem(filesViewport, mouse.x, mouse.y);
                                            filesViewport.moveMarquee(pt.x, pt.y);
                                        }
                                        onReleased: (mouse) => {
                                            if (_marqueeActive) {
                                                _marqueeActive = false;
                                                filesViewport.endMarquee();
                                            }
                                        }
                                        onCanceled: {
                                            if (_marqueeActive) {
                                                _marqueeActive = false;
                                                filesViewport.endMarquee();
                                            }
                                        }
                                        onClicked: (mouse) => {
                                            if (mouse.button === Qt.LeftButton && filesViewport._selMoved) {
                                                filesViewport._selMoved = false;
                                                return;
                                            }
                                            if (mouse.button === Qt.MiddleButton) {
                                                if (!root.isPicker && listDelegate.type === "folder") root.openTab(listDelegate.path, "", true);
                                            } else if (mouse.button === Qt.RightButton) {
                                                root.handleItemRightClick(this, mouse, listDelegate.itemObj, index);
                                            } else {
                                                root.handleItemClick(listDelegate.itemObj, index, mouse);
                                            }
                                        }
                                        onDoubleClicked: (mouse) => {
                                            if (mouse.button === Qt.LeftButton) {
                                                root.handleItemDoubleClick(listDelegate.itemObj);
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        }
                    }
                }

                // Right Preview Sidebar (beside viewport, opens only for registered previewable types)
                Item {
                    id: previewPanelHost
                    readonly property int targetWidth: Math.min(244, Math.max(180, Math.floor(filesViewportRow.width * 0.36)))
                    Layout.preferredWidth: root.showPreviewPanel ? targetWidth : 0
                    Layout.fillHeight: true
                    clip: true
                    visible: width > 1 || root.showPreviewPanel

                    Behavior on Layout.preferredWidth { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                    onWidthChanged: {
                        if (!root.showPreviewPanel && width <= 1) {
                            root._previewDisplayItem = null;
                            root._previewDisplayLabel = "";
                            root._previewDisplayMode = "";
                            root._previewMediaSource = "";
                            root._previewText = "";
                        }
                    }

                    Rectangle {
                        id: previewPanel
                        anchors.left: parent.left
                        anchors.leftMargin: 10
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: Math.max(0, previewPanelHost.targetWidth - 10)
                        radius: 12
                        color: Theme.pillBg
                        border.width: 1
                        border.color: Theme.borderSubtle
                        clip: true

                        ThemeGradientFill {
                            anchors.fill: parent
                            anchors.margins: 1
                            enabled: Theme.effectiveShellGradient
                            color1: Theme.pillBg
                            colorMid: Theme.pillBgMid
                            color2: Theme.pillBg2
                            cornerRadius: 11
                        }

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 10
                            opacity: root.showPreviewPanel ? 1.0 : 0.0
                            transform: Translate {
                                x: root.showPreviewPanel ? 0 : 10
                                Behavior on x { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                            }
                            Behavior on opacity { NumberAnimation { duration: root.showPreviewPanel ? 150 : 90; easing.type: Easing.OutCubic } }

                            // Header
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: "Preview"
                                    color: Theme.textSub
                                    font.family: Theme.fontSans; font.pixelSize: 11; font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }
                                UI.Button {
                                    iconName: "close"; iconSize: 12
                                    fixedWidth: 24; fixedHeight: 24; radius: 7; variant: "subtle"
                                    onClicked: root.previewDismissed = true
                                }
                            }

                            // Preview Canvas
                            Rectangle {
                                id: previewCanvas
                                Layout.fillWidth: true
                                Layout.fillHeight: root._previewDisplayMode === "text" && root._previewText !== ""
                                Layout.preferredHeight: 176
                                radius: 12
                                color: Theme.surfaceRaised
                                border.width: 1
                                border.color: (previewCanvasMouse.enabled && previewCanvasMouse.containsMouse)
                                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45)
                                    : Theme.borderSubtle
                                clip: true
                                scale: (previewCanvasMouse.enabled && previewCanvasMouse.pressed) ? 0.985 : 1.0
                                Behavior on border.color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                AdaptiveClipRect {
                                    readonly property real maxW: Math.max(1, previewCanvas.width - 8)
                                    readonly property real maxH: Math.max(1, previewCanvas.height - 8)
                                    readonly property bool hasImg: (root._previewDisplayMode === "image" || root._previewDisplayMode === "video")
                                        && panelPreviewImg.status === Image.Ready
                                        && panelPreviewImg.implicitWidth > 0 && panelPreviewImg.implicitHeight > 0
                                    readonly property real fitScale: hasImg ? Math.min(maxW / panelPreviewImg.implicitWidth, maxH / panelPreviewImg.implicitHeight) : 1
                                    anchors.centerIn: parent
                                    width: hasImg ? Math.max(1, Math.round(panelPreviewImg.implicitWidth * fitScale)) : maxW
                                    height: hasImg ? Math.max(1, Math.round(panelPreviewImg.implicitHeight * fitScale)) : maxH
                                    radius: panelPreviewImg.opacity > 0.01 ? 8 : 0
                                    color: "transparent"
                                    visible: panelPreviewImg.opacity > 0.01

                                    Image {
                                        id: panelPreviewImg
                                        anchors.fill: parent
                                        source: (root._previewDisplayMode === "image" || root._previewDisplayMode === "video") ? root._previewMediaSource : ""
                                        fillMode: Image.PreserveAspectFit
                                        asynchronous: true
                                        sourceSize: Qt.size(512, 512)
                                        opacity: status === Image.Ready ? 1 : 0
                                        visible: opacity > 0.01
                                        Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                    }
                                }

                                Flickable {
                                    id: panelTextFlick
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    visible: root._previewDisplayMode === "text" && root._previewText !== ""
                                    contentWidth: width
                                    contentHeight: panelPreviewText.implicitHeight
                                    boundsBehavior: Flickable.StopAtBounds
                                    clip: true

                                    Text {
                                        id: panelPreviewText
                                        width: panelTextFlick.width
                                        text: root._previewText
                                        color: Theme.text
                                        font.family: Theme.fontMono; font.pixelSize: 11
                                        wrapMode: Text.WrapAnywhere
                                    }
                                }

                                SvgIcon {
                                    anchors.centerIn: parent
                                    opacity: (panelPreviewImg.status === Image.Ready || (root._previewDisplayMode === "text" && root._previewText !== "")) ? 0.0 : 1.0
                                    visible: opacity > 0.01
                                    sourceName: root._previewDisplayItem ? root.iconFor(root._previewDisplayItem.type) : "file"
                                    iconSize: 44
                                    color: root._previewDisplayItem ? root.iconColorFor(root._previewDisplayItem.type) : Theme.textSub
                                    Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                }

                                MouseArea {
                                    id: previewCanvasMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    enabled: !root.isPicker && root._previewDisplayItem !== null
                                        && (root._previewDisplayItem.type === "image"
                                            || root._previewDisplayItem.type === "video"
                                            || root._previewDisplayItem.type === "music")
                                    cursorShape: Qt.ArrowCursor
                                    onClicked: root.openMediaViewer(root._previewDisplayItem)
                                }
                            }

                            // File Name & Meta
                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: root._previewDisplayItem ? root._previewDisplayItem.name : ""
                                color: Theme.text
                                font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.DemiBold
                                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                                maximumLineCount: 2
                                elide: Text.ElideRight
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 4

                                RowLayout {
                                    Layout.fillWidth: true; spacing: 8
                                    Text { text: "Type"; color: Theme.textMuted; font.family: Theme.fontSans; font.pixelSize: 11 }
                                    Text {
                                        Layout.fillWidth: true; Layout.minimumWidth: 0; horizontalAlignment: Text.AlignRight
                                        text: root._previewDisplayLabel
                                        color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 11; elide: Text.ElideRight
                                    }
                                }
                                RowLayout {
                                    Layout.fillWidth: true; spacing: 8
                                    Text { text: "Size"; color: Theme.textMuted; font.family: Theme.fontSans; font.pixelSize: 11 }
                                    Text {
                                        Layout.fillWidth: true; Layout.minimumWidth: 0; horizontalAlignment: Text.AlignRight
                                        text: root._previewDisplayItem ? FileService.formatSize(root._previewDisplayItem.size) : ""
                                        color: Theme.textSub; font.family: Theme.fontMono; font.pixelSize: 11; elide: Text.ElideRight
                                    }
                                }
                                RowLayout {
                                    Layout.fillWidth: true; spacing: 8
                                    Text { text: "Modified"; color: Theme.textMuted; font.family: Theme.fontSans; font.pixelSize: 11 }
                                    Text {
                                        Layout.fillWidth: true; Layout.minimumWidth: 0; horizontalAlignment: Text.AlignRight
                                        text: root._previewDisplayItem ? FileService.formatDate(root._previewDisplayItem.mtime) : ""
                                        color: Theme.textSub; font.family: Theme.fontMono; font.pixelSize: 11; elide: Text.ElideRight
                                    }
                                }
                            }

                            Item { Layout.fillHeight: !(root._previewDisplayMode === "text" && root._previewText !== "") }
                        }
                    }
                }
                }

                // Bottom Tab Bar (auto-hides when <= 1 tab)
                Item {
                    readonly property bool showTabs: !root.isPicker && tabsModel.count > 1
                    Layout.fillWidth: true
                    Layout.preferredHeight: showTabs ? 30 : 0
                    opacity: showTabs ? 1.0 : 0.0
                    visible: Layout.preferredHeight > 1 || opacity > 0.01
                    clip: true

                    Behavior on Layout.preferredHeight { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                    Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                    RowLayout {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        height: 30
                        spacing: 5

                        ListView {
                            id: tabList
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Layout.preferredHeight: 30
                            orientation: ListView.Horizontal
                            spacing: 4
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            reuseItems: true
                            model: tabsModel

                            add: Transition {
                                ParallelAnimation {
                                    NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 180; easing.type: Easing.OutCubic }
                                    NumberAnimation { property: "scale"; from: 0.92; to: 1.0; duration: 220; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot }
                                }
                            }
                            remove: Transition {
                                ParallelAnimation {
                                    NumberAnimation { property: "opacity"; to: 0.0; duration: 150; easing.type: Easing.OutCubic }
                                    NumberAnimation { property: "scale"; to: 0.90; duration: 150; easing.type: Easing.OutCubic }
                                }
                            }
                            displaced: Transition {
                                NumberAnimation { properties: "x"; duration: 200; easing.type: Easing.OutCubic }
                            }

                            WheelHandler {
                                enabled: !root.anyModalOpen && tabList.contentWidth > tabList.width
                                onWheel: (event) => {
                                    const delta = event.angleDelta.x !== 0 ? event.angleDelta.x : event.angleDelta.y;
                                    const maxX = Math.max(0, tabList.contentWidth - tabList.width);
                                    tabList.contentX = Math.max(0, Math.min(maxX, tabList.contentX - delta * 0.5));
                                }
                            }

                            delegate: Rectangle {
                                id: tabPill
                                required property int index
                                required property int tabId
                                required property string label
                                required property string icon

                                readonly property bool isActive: index === root.activeTabIndex
                                readonly property bool showClose: tabsModel.count > 1 && (isActive || tabMouse.containsMouse || closeTabMouse.containsMouse)

                                height: 30
                                width: Math.max(104, Math.floor((tabList.width - Math.max(0, tabsModel.count - 1) * tabList.spacing) / Math.max(1, tabsModel.count)))
                                radius: 8
                                clip: true
                                color: isActive ? Theme.surfaceRaised : (tabMouse.containsMouse ? Theme.cardBg : "transparent")
                                border.width: 1
                                border.color: isActive
                                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42)
                                    : (tabMouse.containsMouse ? Theme.borderSubtle : "transparent")
                                scale: tabMouse.pressed ? 0.96 : 1.0

                                Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                Behavior on border.color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                MouseArea {
                                    id: tabMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.ArrowCursor
                                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                                    onClicked: (mouse) => {
                                        if (mouse.button === Qt.MiddleButton) {
                                            if (tabsModel.count > 1) root.closeTab(tabPill.index);
                                        } else if (mouse.button === Qt.RightButton) {
                                            root.openTabContextMenu(tabPill, mouse, tabPill.index);
                                        } else {
                                            root.switchTab(tabPill.index);
                                        }
                                    }
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 9
                                    anchors.rightMargin: 6
                                    spacing: 6

                                    SvgIcon {
                                        sourceName: tabPill.icon || "folder"
                                        iconSize: 12
                                        color: tabPill.isActive ? Theme.accent : Theme.textMuted
                                        Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: tabPill.label
                                        color: tabPill.isActive ? Theme.text : Theme.textSub
                                        font.family: Theme.fontSans
                                        font.pixelSize: 11
                                        font.weight: tabPill.isActive ? Font.DemiBold : Font.Normal
                                        elide: Text.ElideRight
                                        Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                    }

                                    Rectangle {
                                        Layout.preferredWidth: 18
                                        Layout.preferredHeight: 18
                                        radius: 5
                                        clip: true
                                        opacity: tabPill.showClose ? 1.0 : 0.0
                                        color: closeTabMouse.containsMouse ? Theme.cardHover : "transparent"
                                        scale: closeTabMouse.pressed ? 0.88 : 1.0

                                        Behavior on opacity { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
                                        Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                        Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack } }

                                        SvgIcon {
                                            anchors.centerIn: parent
                                            sourceName: "close"
                                            iconSize: 10
                                            color: closeTabMouse.containsMouse ? Theme.text : Theme.textMuted
                                            Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                        }

                                        MouseArea {
                                            id: closeTabMouse
                                            anchors.fill: parent
                                            enabled: tabsModel.count > 1
                                            hoverEnabled: true
                                            cursorShape: Qt.ArrowCursor
                                            onClicked: root.closeTab(tabPill.index)
                                        }
                                    }
                                }
                            }
                        }

                        UI.Button {
                            iconName: "plus"; iconSize: 13
                            fixedWidth: 30; fixedHeight: 30; radius: 8; variant: "subtle"
                            onClicked: root.openTab(root.currentPath, "", true)
                        }
                    }
                }

                // Footer Divider
                Rectangle { Layout.fillWidth: true; height: 1; color: Theme.borderSubtle }

                // Bottom Status Bar (Manager Mode)
                RowLayout {
                    visible: !root.isPicker
                    Layout.fillWidth: true
                    spacing: 10

                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: {
                            if (root.archiverActive) {
                                if (root.archiverLoading) return "Reading " + root.archiverArchiveName + "...";
                                if (root.archiverError !== "") return root.archiverError;
                                const total = (root.archiverEntries || []).length;
                                const shown = (root.filteredArchiveEntries || []).length;
                                return (shown !== total ? (shown + " of " + total) : total) + (total === 1 ? " entry" : " entries") + " inside " + root.archiverArchiveName;
                            }
                            if (root.isLoading) return "Loading...";
                            if (root.selectedPaths.length > 0) {
                                const bytesStr = root.selectedTotalBytes();
                                return root.selectedPaths.length + (root.selectedPaths.length === 1 ? " item selected" : " items selected") + (bytesStr !== "" ? (" (" + bytesStr + ")") : "");
                            }
                            return root.statusMessage || (root.visibleItems.length + " items");
                        }
                        color: root.selectedPaths.length > 0 ? Theme.text : Theme.textSub
                        font.family: Theme.fontSans; font.pixelSize: 11
                        elide: Text.ElideRight
                    }

                    Text {
                        text: root.diskInfo
                        color: Theme.textSub
                        font.family: Theme.fontMono; font.pixelSize: 11
                    }
                }

                // Bottom Picker Footer (Picker Mode)
                ColumnLayout {
                    visible: root.isPicker
                    Layout.fillWidth: true
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        Text { Layout.preferredWidth: 64; horizontalAlignment: Text.AlignRight; text: root.pickerDirectory ? "Folder:" : "Name:"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 12 }
                        Rectangle {
                            Layout.fillWidth: true; height: 32; radius: 8
                            color: nameField.activeFocus ? Theme.surfaceRaised : Theme.cardBg
                            border.width: 1
                            border.color: nameField.activeFocus ? Theme.accent : Theme.borderSubtle
                            Behavior on border.color { ColorAnimation { duration: 140 } }
                            Behavior on color { ColorAnimation { duration: 140 } }

                            AnimatedTextInput {
                                id: nameField
                                anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                                verticalAlignment: TextInput.AlignVCenter
                                textColor: Theme.text; font.family: Theme.fontSans; font.pixelSize: 12; clip: true
                                Keys.onReturnPressed: if (root.canPickerSubmit) root.submitPicker()
                                Keys.onEscapePressed: (event) => {
                                    root.forceActiveFocus();
                                    event.accepted = true;
                                }
                                Text {
                                    anchors.fill: parent; verticalAlignment: Text.AlignVCenter
                                    text: root.pickerDirectory ? ("Current: " + root.displayPath(root.currentPath)) : "Select a file or type filename..."
                                    color: Theme.textMuted; font.family: root.pickerDirectory ? Theme.fontMono : Theme.fontSans; font.pixelSize: 11
                                    opacity: (nameField.text === "" && nameField.preeditText === "") ? 1.0 : 0.0
                                    visible: opacity > 0.01
                                    elide: Text.ElideRight
                                    Behavior on opacity { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        visible: !root.pickerDirectory
                        Text { Layout.preferredWidth: 64; horizontalAlignment: Text.AlignRight; text: "File type:"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 12 }

                        // Sleek Filter Dropdown (matches SettingsView CtrlSelect)
                        Rectangle {
                            id: filterSelectBtn
                            Layout.fillWidth: true
                            height: 30; radius: 8
                            color: filterSelMouse.containsMouse ? Theme.cardHover : Theme.cardBg
                            border.width: 1
                            border.color: filterSelMouse.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.4) : Theme.borderSubtle
                            scale: filterSelMouse.pressed ? 0.99 : 1.0
                            Behavior on color { ColorAnimation { duration: 130 } }
                            Behavior on border.color { ColorAnimation { duration: 130 } }
                            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }

                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 8
                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: root.activeFilterLabel
                                    color: Theme.text
                                    font.family: Theme.fontSans; font.pixelSize: 11
                                    elide: Text.ElideRight
                                }
                                SvgIcon {
                                    sourceName: "chevron-right"
                                    iconSize: 12; color: Theme.textSub
                                    rotation: root.filterMenuOpen ? 270 : 90
                                    Behavior on rotation { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                }
                            }

                            MouseArea {
                                id: filterSelMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.ArrowCursor
                                onClicked: root.openFilterMenu(filterSelectBtn)
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: {
                                const prefix = root.isLoading ? "Loading..." : (root.visibleItems.length + (root.visibleItems.length === 1 ? " item" : " items"));
                                const selTxt = root.selectedPaths.length > 1 ? (" • " + root.selectedPaths.length + " selected") : "";
                                return prefix + selTxt + " • " + root.displayPath(root.currentPath);
                            }
                            color: Theme.textSub
                            font.family: Theme.fontSans; font.pixelSize: 11
                            elide: Text.ElideMiddle
                        }
                        UI.Button {
                            text: "Cancel"
                            iconName: "close"; iconSize: 12
                            onClicked: root.pickerCancelled()
                        }
                        UI.Button {
                            text: root.pickerAcceptLabel !== ""
                                ? root.pickerAcceptLabel
                                : (root.pickerDirectory ? "Select Folder" : (root.pickerActionMode === "download" ? "Save" : "Open"))
                            iconName: "check"; iconSize: 13
                            active: root.canPickerSubmit
                            enabled: root.canPickerSubmit
                            onClicked: root.submitPicker()
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // Hoisted Animated Modals (z: 80 — covers BOTH Sidebar & Main Content Pane)
    // =========================================================================

    // 1. Password Modal for Encrypted Archives
    UI.Modal {
        id: pwdModal
        z: 80
        open: root.passwordOpen
        cardWidth: 350
        title: "Encrypted Archive"
        subtitle: "Enter password for " + root.passwordTargetName
        cancelText: "Cancel"
        confirmText: root.passwordAction === "inspect" ? "Unlock" : "Extract"
        errorText: root.passwordError
        onClosed: { root.passwordOpen = false; root.forceActiveFocus(); }
        onConfirmed: root.submitPassword()

        UI.InputField {
            id: passwordField
            password: true
            clearable: false
            surface: "pill"
            fieldHeight: 34
            placeholder: "Archive password..."
            onAccepted: root.submitPassword()
            onEscapePressed: { root.passwordOpen = false; root.forceActiveFocus(); }
        }
    }

    // 2. Input Modal (New Folder / New File / Rename)
    UI.Modal {
        id: inputModal
        z: 81
        open: root.inputModalOpen
        cardWidth: 350
        title: root.inputModalTitle
        cancelText: "Cancel"
        confirmText: "Confirm"
        errorText: root.inputModalError
        onClosed: { root.inputModalOpen = false; root.forceActiveFocus(); }
        onConfirmed: root.submitInputModal()

        UI.InputField {
            id: modalTextField
            clearable: false
            surface: "pill"
            fieldHeight: 34
            onTextChanged: if (root.inputModalError !== "") root.inputModalError = ""
            onAccepted: root.submitInputModal()
            onEscapePressed: { root.inputModalOpen = false; root.forceActiveFocus(); }
        }
    }

    // 3. Confirm Delete / Empty Trash / Overwrite Modal
    UI.Modal {
        id: confirmModal
        z: 82
        open: root.confirmOpen
        cardWidth: 368
        title: root.confirmTitle
        confirmDanger: root.confirmMode === "permanent" || root.confirmMode === "empty_trash" || root.confirmMode === "overwrite"
        cancelText: "Cancel"
        confirmText: root.confirmMode === "empty_trash" ? "Empty Trash" : (root.confirmMode === "permanent" ? "Delete" : (root.confirmMode === "overwrite" ? "Replace" : "Move to Trash"))
        onClosed: { root.confirmOpen = false; root.forceActiveFocus(); }
        onConfirmed: root.executeConfirm()
        Keys.onReturnPressed: if (root.confirmOpen) root.executeConfirm()
        Keys.onEnterPressed: if (root.confirmOpen) root.executeConfirm()

        Text {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            text: root.confirmLabel
            color: Theme.text
            font.family: Theme.fontSans
            font.pixelSize: 12
            wrapMode: Text.WordWrap
            maximumLineCount: 2
            elide: Text.ElideRight
        }

        Text {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            text: root.confirmSub
            color: (root.confirmMode === "permanent" || root.confirmMode === "empty_trash") ? Theme.dangerText : Theme.textSub
            font.family: Theme.fontSans
            font.pixelSize: 11
            elide: Text.ElideRight
        }
    }

    // 3b. Compress Archive Modal
    UI.Modal {
        id: compressModal
        z: 84
        open: root.compressOpen
        cardWidth: 384
        title: "Compress " + (root.compressItemsList.length === 1 ? "Item" : (root.compressItemsList.length + " Items"))
        subtitle: root.compressItemsList.length === 1
            ? String(root.compressItemsList[0].name || "")
            : (root.compressItemsList.length + " selected items in " + root.displayPath(root.currentPath))
        cancelText: "Cancel"
        confirmText: "Compress"
        errorText: root.compressError
        onClosed: {
            root.compressOpen = false;
            compressPasswordField.text = "";
            root.forceActiveFocus();
        }
        onConfirmed: root.submitCompressModal()

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6

            Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: "File name"
                color: Theme.textSub
                font.family: Theme.fontSans
                font.pixelSize: 11
                font.weight: Font.Medium
                elide: Text.ElideRight
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                UI.InputField {
                    id: compressNameField
                    Layout.fillWidth: true
                    clearable: false
                    fieldHeight: 34
                    fontFamily: Theme.fontMono
                    placeholder: "Archive"
                    onTextChanged: if (root.compressError !== "") root.compressError = ""
                    onAccepted: root.submitCompressModal()
                    onEscapePressed: {
                        root.compressOpen = false;
                        compressPasswordField.text = "";
                        root.forceActiveFocus();
                    }
                }

                Rectangle {
                    Layout.preferredHeight: 34
                    Layout.preferredWidth: Math.max(54, extLabel.implicitWidth + 18)
                    radius: Theme.radiusInput
                    color: Theme.cardBg
                    border.width: 1
                    border.color: Theme.borderSubtle
                    clip: true

                    Text {
                        id: extLabel
                        anchors.centerIn: parent
                        text: "." + root.compressFormat
                        color: Theme.textSub
                        font.family: Theme.fontMono
                        font.pixelSize: 12
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            ColumnLayout {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                spacing: 6

                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: "Format"
                    color: Theme.textSub
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                }

                UI.Dropdown {
                    Layout.fillWidth: true
                    menuHost: root
                    minMenuWidth: 156
                    currentValue: root.compressFormat
                    options: [
                        { value: "zip", label: "ZIP (.zip)" },
                        { value: "7z", label: "7-Zip (.7z)" },
                        { value: "tar.gz", label: "TAR.GZ (.tar.gz)" },
                        { value: "tar.xz", label: "TAR.XZ (.tar.xz)" },
                        { value: "tar", label: "TAR (.tar)" }
                    ]
                    onSelected: (val) => {
                        root.compressFormat = String(val);
                        if (!root.compressSupportsLevel) root.compressLevel = "store";
                        else if (root.compressLevel === "store" && val !== "zip" && val !== "7z") root.compressLevel = "normal";
                        if (!root.compressSupportsPassword) compressPasswordField.text = "";
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                spacing: 6

                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: "Compression"
                    color: Theme.textSub
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                }

                UI.Dropdown {
                    Layout.fillWidth: true
                    menuHost: root
                    minMenuWidth: 156
                    enabled: root.compressSupportsLevel
                    currentValue: root.compressSupportsLevel ? root.compressLevel : "store"
                    options: (root.compressFormat === "zip" || root.compressFormat === "7z" || root.compressFormat === "tar")
                        ? [
                            { value: "store", label: "Store" },
                            { value: "fast", label: "Fast" },
                            { value: "normal", label: "Normal" },
                            { value: "max", label: "Maximum" }
                        ]
                        : [
                            { value: "fast", label: "Fast" },
                            { value: "normal", label: "Normal" },
                            { value: "max", label: "Maximum" }
                        ]
                    onSelected: (val) => {
                        root.compressLevel = String(val);
                    }
                }
            }
        }

        UI.AdvancedSection {
            id: compressPwdSection
            expanded: root.compressPwdExpanded
            title: "Password"
            iconName: "lock"
            subtitle: !root.compressSupportsPassword
                ? "Available for .zip and .7z only"
                : (compressPasswordField.text.length > 0 ? "Encryption enabled" : "Optional archive encryption")

            onExpandedChanged: root.compressPwdExpanded = expanded

            ColumnLayout {
                width: parent.width
                spacing: 8

                Item { Layout.preferredHeight: 2 }

                UI.InputField {
                    id: compressPasswordField
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    password: true
                    enabled: root.compressSupportsPassword
                    fieldHeight: 34
                    placeholder: root.compressSupportsPassword ? "Leave blank for no password" : "Not supported for ." + root.compressFormat
                    onAccepted: root.submitCompressModal()
                    onEscapePressed: {
                        root.compressOpen = false;
                        compressPasswordField.text = "";
                        root.forceActiveFocus();
                    }
                }

                Item { Layout.preferredHeight: 10 }
            }
        }
    }

    // 4. Properties Modal (lazy-loaded)
    Loader {
        id: propsLoader
        anchors.fill: parent
        z: 83
        active: root.propsOpen || Boolean(item && item.opacity > 0.01)
        onLoaded: if (root.propsOpen && item) item.forceActiveFocus()
        sourceComponent: Rectangle {
            id: propsOverlay
            visible: opacity > 0.01
            anchors.fill: parent
            bottomLeftRadius: root._appBottomRadius
            bottomRightRadius: root._appBottomRadius
            topLeftRadius: root._appTopRadius
            topRightRadius: root._appTopRadius
            color: Qt.rgba(0, 0, 0, 0.58)
            opacity: 0.0
            Component.onCompleted: opacity = Qt.binding(() => root.propsOpen ? 1.0 : 0.0)
            Behavior on opacity {
                enabled: !Theme.reduceMotion
                NumberAnimation { duration: Math.max(60, Math.round(Theme.smoothMs * 0.6)); easing.type: Easing.OutCubic }
            }

        property bool pathCopied: false
        property bool permBusy: false
        property bool dirSizeLoading: false
        property string dirSizeText: ""
        property string dirSizePath: ""
        property int dirSizeReqId: 0

        Connections {
            target: root
            function onPropsPathChanged() {
                propsOverlay.dirSizeReqId++;
                propsOverlay.dirSizeLoading = false;
                propsOverlay.dirSizeText = "";
                propsOverlay.dirSizePath = "";
            }
        }

        function calcDirSize() {
            if (propsOverlay.dirSizeLoading || !root.propsPath || !root.propsData || !root.propsData.isDir) return;
            const targetPath = root.propsPath;
            const reqId = ++propsOverlay.dirSizeReqId;
            propsOverlay.dirSizeLoading = true;
            propsOverlay.dirSizePath = targetPath;
            FileService.dirSize(targetPath, (bytes) => {
                if (!propsOverlay || reqId !== propsOverlay.dirSizeReqId || targetPath !== root.propsPath) return;
                propsOverlay.dirSizeLoading = false;
                propsOverlay.dirSizeText = FileService.formatSize(bytes);
            });
        }

        Timer {
            id: propsCopyResetTimer
            interval: 1500
            onTriggered: propsOverlay.pathCopied = false
        }

        function refreshProps() {
            FileService.getProperties(root.propsPath, (ok, data) => {
                propsOverlay.permBusy = false;
                if (root && ok) root.propsData = data;
            });
        }

        function applyPermMode(modeSpec) {
            if (propsOverlay.permBusy || !root.propsPath) return;
            propsOverlay.permBusy = true;
            FileService.setPermissionMode(root.propsPath, modeSpec, (ok, err) => {
                if (!ok && err) root.statusMessage = err;
                propsOverlay.refreshProps();
            });
        }

        function typeOwnerText() {
            if (!root.propsData) return "Loading...";
            const kind = root.propsData.kindLabel || "Item";
            const u = root.propsData.ownerUser || (root.propsData.owner || "").split(":")[0] || "";
            return u ? (kind + " • Owned by " + u) : kind;
        }

        function ownerGroupText() {
            if (!root.propsData) return "...";
            const u = root.propsData.ownerUser || "";
            const g = root.propsData.ownerGroup || "";
            if (!u) return root.propsData.owner || "Unknown";
            return g ? (u + ":" + g) : u;
        }

        function modeDisplayText() {
            if (!root.propsData || !root.propsData.permissions) return "...";
            const p = root.propsData.permissions;
            if (p.length < 10) return p;
            const digit = (i) => ((p[i] === "r" ? 4 : 0) + (p[i + 1] === "w" ? 2 : 0) + ((p[i + 2] === "x" || p[i + 2] === "s" || p[i + 2] === "t") ? 1 : 0));
            return p + " (0" + digit(1) + digit(4) + digit(7) + ")";
        }

        function accessSummaryText() {
            if (!root.propsData) return "Loading...";
            const parts = [];
            if (root.propsData.ownerRead) parts.push("Read");
            if (root.propsData.ownerWrite) parts.push("Write");
            if (!root.propsData.isDir && root.propsData.executable) parts.push("Run");
            if (parts.length === 0) return "No access";
            if (parts.length === 1) return parts[0] + " only";
            if (parts.length === 2) return parts[0] + " & " + parts[1];
            return parts[0] + ", " + parts[1] + " & " + parts[2];
        }

        function othersShared() {
            return Boolean(root.propsData && (root.propsData.othersRead || root.propsData.othersWrite));
        }

        function othersSummaryText() {
            if (!root.propsData) return "Checking access...";
            if (root.propsData.othersWrite) return "Other users can read and edit";
            if (root.propsData.othersRead) return "Visible to other local accounts";
            return "Private — only you can access";
        }

        function copyPath() {
            FileService.copyToClipboard(root.propsPath);
            root.statusMessage = "Path copied to clipboard";
            propsOverlay.pathCopied = true;
            propsCopyResetTimer.restart();
        }

        Keys.onPressed: (event) => {
            if (!root.propsOpen) return;
            if (event.key === Qt.Key_Escape) {
                root.propsOpen = false;
                root.forceActiveFocus();
                event.accepted = true;
            }
        }

        MouseArea {
            anchors.fill: parent
            enabled: root.propsOpen
            hoverEnabled: true
            onClicked: {
                root.propsOpen = false;
                root.forceActiveFocus();
            }
        }

        Rectangle {
            id: propsCard
            width: Math.min(432, parent.width - 32)
            height: Math.min(propsCol.implicitHeight + 32, parent.height - 32)
            radius: 16
            anchors.centerIn: parent
            color: Theme.surfaceBg
            border.width: 1; border.color: Theme.borderSubtle
            clip: true
            scale: root.propsOpen ? 1.0 : 0.94
            Behavior on scale {
                enabled: !Theme.reduceMotion
                NumberAnimation {
                    duration: Math.max(80, Math.round(Theme.springMs * 0.52))
                    easing.type: Easing.OutBack
                    easing.overshoot: Theme.springOvershoot
                }
            }
            Behavior on height {
                enabled: !Theme.reduceMotion
                NumberAnimation { duration: Math.max(80, Math.round(Theme.smoothMs * 0.65)); easing.type: Easing.OutCubic }
            }

            ThemeGradientFill {
                anchors.fill: parent
                anchors.margins: 1
                enabled: Theme.effectiveSurfaceGradient
                color1: Theme.surfaceBg
                colorMid: Theme.surfaceBgMid
                color2: Theme.surfaceBg2
                cornerRadius: 15
            }

            MouseArea { anchors.fill: parent; onClicked: (m) => { m.accepted = true; } }

            Flickable {
                anchors.fill: parent
                anchors.margins: 16
                contentWidth: width
                contentHeight: propsCol.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                clip: true

                ColumnLayout {
                    id: propsCol
                    width: parent.width
                    spacing: 12

                    // Header: 48x48 accent icon well + Name + Type • Owner + quiet close
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        Rectangle {
                            width: 48; height: 48; radius: 12
                            color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
                            border.width: 1
                            border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.40)
                            clip: true
                            SvgIcon {
                                anchors.centerIn: parent
                                sourceName: {
                                    if (!root.propsData) return "file";
                                    if (root.propsData.isDir) return "folder";
                                    if (root.propsData.isSymlink) return "link";
                                    return "file";
                                }
                                iconSize: 22
                                color: Theme.accent
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 2

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: root.propsName
                                color: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: 17
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: propsOverlay.typeOwnerText()
                                color: Theme.textSub
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                elide: Text.ElideRight
                            }
                        }

                        Rectangle {
                            width: 28; height: 28; radius: 8
                            Layout.alignment: Qt.AlignTop
                            color: closeMouse.containsMouse ? Theme.cardHover : Theme.cardBg
                            border.width: 1
                            border.color: closeMouse.containsMouse
                                ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.40)
                                : Theme.borderSubtle
                            scale: closeMouse.pressed ? Theme.pressScaleBtn : 1.0
                            Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                            Behavior on border.color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                            Behavior on scale { enabled: !Theme.reduceMotion; NumberAnimation { duration: 180; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                            SvgIcon {
                                anchors.centerIn: parent
                                sourceName: "close"
                                iconSize: 14
                                color: closeMouse.containsMouse ? Theme.text : Theme.textSub
                            }

                            MouseArea {
                                id: closeMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.ArrowCursor
                                onClicked: { root.propsOpen = false; root.forceActiveFocus(); }
                            }
                        }
                    }

                    // Full-width inset Path Copy Bar
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 36
                        radius: 10
                        color: Theme.pillBg
                        border.width: 1
                        border.color: (propsOverlay.pathCopied || pathBarMouse.containsMouse)
                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42)
                            : Theme.borderSubtle
                        scale: pathBarMouse.pressed ? 0.985 : 1.0
                        clip: true
                        Behavior on border.color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                        Behavior on scale { enabled: !Theme.reduceMotion; NumberAnimation { duration: 180; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 6
                            spacing: 8

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: propsOverlay.pathCopied ? "Copied to clipboard" : root.displayPath(root.propsPath)
                                color: propsOverlay.pathCopied ? Theme.accent : Theme.textSub
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                                elide: Text.ElideMiddle
                                verticalAlignment: Text.AlignVCenter
                            }

                            Rectangle {
                                implicitWidth: copyPillRow.implicitWidth + 12
                                implicitHeight: 24
                                radius: 6
                                color: propsOverlay.pathCopied ? Theme.accent : Theme.surfaceRaised
                                border.width: propsOverlay.pathCopied ? 0 : 1
                                border.color: Theme.borderSubtle
                                Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }

                                RowLayout {
                                    id: copyPillRow
                                    anchors.centerIn: parent
                                    spacing: 4

                                    SvgIcon {
                                        sourceName: propsOverlay.pathCopied ? "check" : "copy"
                                        iconSize: 11
                                        color: propsOverlay.pathCopied ? Theme.accentFg : Theme.text
                                    }

                                    Text {
                                        text: propsOverlay.pathCopied ? "Done" : "Copy"
                                        color: propsOverlay.pathCopied ? Theme.accentFg : Theme.text
                                        font.family: Theme.fontSans
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                    }
                                }
                            }
                        }

                        MouseArea {
                            id: pathBarMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.ArrowCursor
                            onClicked: propsOverlay.copyPath()
                        }
                    }

                    // Details Group (Size + Modified — zero duplication)
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: detailsCol.implicitHeight
                        radius: Theme.radiusCard
                        color: Theme.cardBg
                        border.width: 1
                        border.color: Theme.borderSubtle
                        clip: true

                        ColumnLayout {
                            id: detailsCol
                            width: parent.width
                            spacing: 0

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.leftMargin: 14
                                Layout.rightMargin: 14
                                Layout.topMargin: 10
                                Layout.bottomMargin: 10
                                spacing: 10

                                Text {
                                    text: "Size"
                                    color: Theme.textSub
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                }

                                Item { Layout.fillWidth: true }

                                Text {
                                    Layout.maximumWidth: 220
                                    text: {
                                        if (!root.propsData) return "...";
                                        if (propsOverlay.dirSizeLoading) return "Calculating...";
                                        if (root.propsData.isDir && propsOverlay.dirSizePath === root.propsPath && propsOverlay.dirSizeText !== "")
                                            return propsOverlay.dirSizeText + " • " + root.propsData.size;
                                        return root.propsData.size;
                                    }
                                    color: Theme.text
                                    font.family: Theme.fontMono
                                    font.pixelSize: 12
                                    elide: Text.ElideRight
                                }

                                UI.Button {
                                    visible: root.propsData !== null && root.propsData.isDir
                                    iconName: "refresh"
                                    iconSize: 11
                                    text: propsOverlay.dirSizeLoading ? "..." : (propsOverlay.dirSizeText !== "" && propsOverlay.dirSizePath === root.propsPath ? "Recalc" : "Calc")
                                    fontSize: 11
                                    horizontalPadding: 8
                                    verticalPadding: 2
                                    fixedHeight: 24
                                    radius: 6
                                    enabled: !propsOverlay.dirSizeLoading
                                    onClicked: propsOverlay.calcDirSize()
                                }
                            }

                            Rectangle { Layout.fillWidth: true; height: 1; color: Theme.borderSubtle }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.leftMargin: 14
                                Layout.rightMargin: 14
                                Layout.topMargin: 10
                                Layout.bottomMargin: 10
                                spacing: 10

                                Text {
                                    text: "Modified"
                                    color: Theme.textSub
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                }

                                Item { Layout.fillWidth: true }

                                Text {
                                    Layout.maximumWidth: 240
                                    text: root.propsData ? root.propsData.modified : "..."
                                    color: Theme.text
                                    font.family: Theme.fontMono
                                    font.pixelSize: 12
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }

                    // Access & Permissions Group (no repeated owner name)
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: permsCol.implicitHeight
                        radius: Theme.radiusCard
                        color: Theme.cardBg
                        border.width: 1
                        border.color: Theme.borderSubtle
                        clip: true

                        ColumnLayout {
                            id: permsCol
                            width: parent.width
                            spacing: 0

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.leftMargin: 14
                                Layout.rightMargin: 14
                                Layout.topMargin: 10
                                Layout.bottomMargin: 10
                                spacing: 10

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    spacing: 1

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: "Your access"
                                        color: Theme.text
                                        font.family: Theme.fontSans
                                        font.pixelSize: 12
                                        font.weight: Font.Medium
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: "Full local control"
                                        color: Theme.textMuted
                                        font.family: Theme.fontSans
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                    }
                                }

                                Rectangle {
                                    implicitWidth: accessBadgeText.implicitWidth + 14
                                    implicitHeight: 24
                                    radius: 6
                                    color: Theme.surfaceRaised
                                    border.width: 1
                                    border.color: Theme.borderSubtle

                                    Text {
                                        id: accessBadgeText
                                        anchors.centerIn: parent
                                        text: propsOverlay.accessSummaryText()
                                        color: Theme.text
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                    }
                                }
                            }

                            Rectangle {
                                visible: root.propsData !== null && !root.propsData.isDir
                                Layout.fillWidth: true
                                height: 1
                                color: Theme.borderSubtle
                            }

                            RowLayout {
                                visible: root.propsData !== null && !root.propsData.isDir
                                Layout.fillWidth: true
                                Layout.leftMargin: 14
                                Layout.rightMargin: 14
                                Layout.topMargin: 10
                                Layout.bottomMargin: 10
                                spacing: 10

                                SvgIcon {
                                    sourceName: "play"
                                    iconSize: 14
                                    color: Theme.textSub
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    spacing: 1

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: "Run as program"
                                        color: Theme.text
                                        font.family: Theme.fontSans
                                        font.pixelSize: 12
                                        font.weight: Font.Medium
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: "Allow executing this file"
                                        color: Theme.textMuted
                                        font.family: Theme.fontSans
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                    }
                                }

                                UI.Toggle {
                                    checked: root.propsData !== null && root.propsData.executable
                                    enabled: root.propsData !== null && !propsOverlay.permBusy
                                    onToggled: (nextVal) => {
                                        if (propsOverlay.permBusy) return;
                                        propsOverlay.permBusy = true;
                                        FileService.setExecutable(root.propsPath, nextVal, (ok, err) => {
                                            if (!ok && err) root.statusMessage = err;
                                            propsOverlay.refreshProps();
                                        });
                                    }
                                }
                            }

                            Rectangle { Layout.fillWidth: true; height: 1; color: Theme.borderSubtle }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.leftMargin: 14
                                Layout.rightMargin: 14
                                Layout.topMargin: 10
                                Layout.bottomMargin: 10
                                spacing: 10

                                SvgIcon {
                                    sourceName: propsOverlay.othersShared() ? "unlock" : "lock"
                                    iconSize: 14
                                    color: Theme.textSub
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    spacing: 1

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: "Other users can read"
                                        color: Theme.text
                                        font.family: Theme.fontSans
                                        font.pixelSize: 12
                                        font.weight: Font.Medium
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: propsOverlay.othersSummaryText()
                                        color: Theme.textMuted
                                        font.family: Theme.fontSans
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                    }
                                }

                                UI.Toggle {
                                    checked: propsOverlay.othersShared()
                                    enabled: root.propsData !== null && !propsOverlay.permBusy
                                    onToggled: (nextVal) => {
                                        propsOverlay.applyPermMode(nextVal ? (root.propsData.isDir ? "go+rx" : "go+r") : "go-rwx");
                                    }
                                }
                            }
                        }
                    }

                    // Collapsed Advanced Details (POSIX mode & owner:group)
                    UI.AdvancedSection {
                        Layout.fillWidth: true
                        title: "Advanced details"
                        subtitle: root.propsData ? root.propsData.permissions : "..."
                        monoSubtitle: true
                        iconName: "info"

                        Rectangle { Layout.fillWidth: true; height: 1; color: Theme.borderSubtle }

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: 14
                            Layout.rightMargin: 14
                            Layout.topMargin: 9
                            Layout.bottomMargin: 6
                            spacing: 10

                            Text {
                                text: "Mode"
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                            }

                            Item { Layout.fillWidth: true }

                            Text {
                                text: propsOverlay.modeDisplayText()
                                color: Theme.text
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: 14
                            Layout.rightMargin: 14
                            Layout.topMargin: 2
                            Layout.bottomMargin: 10
                            spacing: 10

                            Text {
                                text: "Owner : Group"
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                            }

                            Item { Layout.fillWidth: true }

                            Text {
                                Layout.maximumWidth: 220
                                text: propsOverlay.ownerGroupText()
                                color: Theme.text
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }
        }
        }
    }

    // Built-in Image Viewer & Video Watcher (z: 85 — root-hoisted, lazy-loaded)
    Loader {
        id: mediaViewerLoader
        anchors.fill: parent
        z: 85
        active: root.viewerOpen || (item !== null && item.opacity > 0.01)
        source: "MediaViewerOverlay.qml"
        onLoaded: {
            if (item) {
                item.open = Qt.binding(() => root.viewerOpen);
                item.item = Qt.binding(() => root.viewerItem);
                item.currentIndex = Qt.binding(() => root.viewerIndex);
                item.totalCount = Qt.binding(() => root.viewerItems ? root.viewerItems.length : 0);
                item.stepDir = Qt.binding(() => root.viewerStepDir);
                item.topRadius = Qt.binding(() => root._appTopRadius);
                item.bottomRadius = Qt.binding(() => root._appBottomRadius);
                item.closeRequested.connect(() => root.closeMediaViewer());
                item.stepRequested.connect((delta) => root.stepMediaViewer(delta));
                item.openExternalRequested.connect((path) => FileService.openFile(path));
                if (root.viewerOpen) item.forceActiveFocus();
            }
        }
    }

    ContextMenu {
        id: ctxMenu
        onClosed: {
            root.filterMenuOpen = false;
            root.forceActiveFocus();
        }
    }
}
