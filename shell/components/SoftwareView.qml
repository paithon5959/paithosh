import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Widgets
import ".."
import "common"
import "../services"

FocusScope {
    id: root
    required property var shellState

    implicitWidth: 900
    implicitHeight: 580

    // "modules" | "discover" | "installed" | "executable"
    property string activeSection: "modules"
    property string sourceFilter: "all" // "all" | "modules" | "flatpak" | "system" | "local"
    property string searchQuery: ""
    property bool sourcesExpanded: true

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

    function requestRemoveItem(source, item) {
        if (!item || SoftwareService.isBusy) return;
        modalItem = Object.assign({ source: source }, item);
        modalKind = "remove";
        modalDetailsOpen = false;
        modalPurgeData = false;
        modalOpen = true;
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
            SoftwareService.installItem(item.source || "flatpak", item.id, { origin: item.origin || "" }, null);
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

    Component.onCompleted: {
        SoftwareService.refreshInfo();
        SoftwareService.refreshLocalApps();
        ModuleService.refresh(null);
        if (root.shellState && root.shellState.softwareFocusModule !== "") {
            if (root.shellState.softwareFocusModule === "__section:executable") {
                activeSection = "executable";
            } else {
                activeSection = "modules";
            }
        }
    }

    Component.onDestruction: {
        searchDebounce.stop();
        modalOpen = false;
        modalItem = null;
        SoftwareService.releaseViewCaches();
    }

    Connections {
        target: root.shellState
        function onSoftwareFocusModuleChanged() {
            if (root.shellState.softwareFocusModule === "__section:executable") {
                root.activeSection = "executable";
            } else if (root.shellState.softwareFocusModule !== "") {
                root.activeSection = "modules";
            }
        }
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
        if (!modalOpen) searchInput.handleTypeToSearch(event);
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
    component SoftBtn: PillButton {
        property bool ghost: false
        property bool busy: false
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

    // Settings Home PresetCard-matched featured software card (3-column grid)
    component FeaturedAppCard: Rectangle {
        id: fac
        required property var itemData
        signal triggered()

        readonly property bool isItemBusy: SoftwareService.isBusy
            && SoftwareService.busySource === itemData.source
            && SoftwareService.busyId === itemData.id

        Layout.fillWidth: true
        implicitHeight: 78
        radius: 11
        clip: true
        color: facMouse.containsMouse ? Theme.cardHover : Theme.cardBg
        border.width: itemData.installed ? 1.5 : 1
        border.color: facMouse.containsMouse
            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.50)
            : (itemData.installed ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.35) : Theme.borderSubtle)
        scale: (enabled && facMouse.pressed) ? 0.98 : 1.0

        Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
        Behavior on border.color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 11
            spacing: 5

            RowLayout {
                Layout.fillWidth: true
                spacing: 7

                SoftAppIcon {
                    itemData: fac.itemData
                    accentTint: Boolean(fac.itemData && fac.itemData.installed)
                }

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

                Rectangle {
                    visible: Boolean(fac.itemData && (fac.itemData.installed || fac.itemData.source === "modules" || fac.isItemBusy))
                    implicitWidth: facBadge.implicitWidth + 10
                    height: 18
                    radius: 9
                    clip: true
                    color: fac.isItemBusy
                        ? Qt.rgba(Theme.info.r, Theme.info.g, Theme.info.b, 0.18)
                        : (fac.itemData && fac.itemData.installed
                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.18)
                            : Theme.pillBg)

                    Text {
                        id: facBadge
                        anchors.centerIn: parent
                        text: fac.isItemBusy ? "..." : (fac.itemData && fac.itemData.installed ? "Installed" : "Module")
                        color: fac.isItemBusy ? Theme.info : (fac.itemData && fac.itemData.installed ? Theme.accent : Theme.textMuted)
                        font.family: Theme.fontSans
                        font.pixelSize: 10
                        font.weight: Font.DemiBold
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
                elide: Text.ElideRight
            }
        }

        MouseArea {
            id: facMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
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
                            sourceName: "download"
                            iconSize: 16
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
                Rectangle {
                    Layout.fillWidth: true
                    height: 34
                    radius: 9
                    clip: true
                    color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, searchInput.activeFocus ? 0.10 : 0.06)
                    border.width: 1
                    border.color: searchInput.activeFocus ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.55) : Theme.borderSubtle

                    Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                    Behavior on border.color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 8
                        spacing: 7

                        SvgIcon {
                            sourceName: "search"
                            iconSize: 14
                            color: searchInput.activeFocus ? Theme.accent : Theme.textMuted
                        }

                        AnimatedTextInput {
                            id: searchInput
                            typeToSearch: true
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Layout.fillHeight: true
                            verticalAlignment: TextInput.AlignVCenter
                            textColor: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            clip: true
                            selectByMouse: true
                            onTextChanged: {
                                root.searchQuery = text;
                                if (root.activeSection === "discover") {
                                    searchDebounce.restart();
                                }
                            }
                            Keys.onReturnPressed: {
                                if (root.activeSection === "discover") {
                                    searchDebounce.stop();
                                    SoftwareService.search(root.searchQuery, root.sourceFilter, 32);
                                }
                            }

                            Text {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                text: root.activeSection === "discover" ? "Find software..." : "Filter..."
                                color: Theme.textMuted
                                font: searchInput.font
                                visible: searchInput.text.length === 0 && searchInput.preeditText.length === 0
                                elide: Text.ElideRight
                            }
                        }

                        Rectangle {
                            width: searchInput.text !== "" ? 18 : 0
                            height: 18
                            radius: 6
                            clip: true
                            opacity: searchInput.text !== "" ? 1.0 : 0.0
                            visible: width > 0.5 || opacity > 0.01
                            color: clearMouse.containsMouse ? Theme.cardHover : "transparent"
                            scale: clearMouse.pressed ? 0.90 : 1.0
                            Behavior on width { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                            SvgIcon { anchors.centerIn: parent; sourceName: "close"; iconSize: 10; color: Theme.textSub }

                            MouseArea {
                                id: clearMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    searchInput.text = "";
                                    root.searchQuery = "";
                                    SoftwareService.clearSearch();
                                }
                            }
                        }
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
                        { key: "modules", label: "Paithosh Modules", kind: "section", sub: false, hasChildren: false },
                        { key: "discover", label: "Discover", kind: "section", sub: false, hasChildren: false },
                        { key: "installed", label: "Installed", kind: "section", sub: false, hasChildren: false },
                        { key: "executable", label: "Make app executable", kind: "section", sub: false, hasChildren: false },
                        { key: "sources", label: "Sources", kind: "group", sub: false, hasChildren: true },
                        { key: "all", label: "All Sources", kind: "source", sub: true, hasChildren: false },
                        { key: "modules", label: "Paithosh", kind: "source", sub: true, hasChildren: false },
                        { key: "flatpak", label: "Flatpak", kind: "source", sub: true, hasChildren: false },
                        { key: "local", label: "Local Apps", kind: "source", sub: true, hasChildren: false },
                        { key: "system", label: "System Apps", kind: "source", sub: true, hasChildren: false }
                    ]

                    delegate: Item {
                        id: navDelegate
                        required property var modelData
                        readonly property bool isSourceSub: modelData.kind === "source"
                        readonly property bool isGroupRow: modelData.kind === "group"
                        readonly property bool isVisible: isSourceSub ? root.sourcesExpanded : true
                        readonly property bool isActive: {
                            if (modelData.kind === "section") return root.activeSection === modelData.key;
                            if (isSourceSub) return (root.activeSection === "discover" || root.activeSection === "installed") && root.sourceFilter === modelData.key;
                            return false;
                        }
                        readonly property string badgeText: {
                            if (modelData.key === "modules" && modelData.kind === "section") {
                                return root.installedModuleCount + "/" + root.totalModuleCount;
                            }
                            if (modelData.key === "installed" && modelData.kind === "section" && SoftwareService.installedItems.length > 0) {
                                return String(SoftwareService.installedItems.length);
                            }
                            if (modelData.key === "executable" && modelData.kind === "section" && SoftwareService.localApps.length > 0) {
                                return String(SoftwareService.localApps.length);
                            }
                            return "";
                        }

                        width: navList.width
                        height: isVisible ? (modelData.sub ? 32 : 36) : 0
                        visible: height > 0
                        clip: true

                        Behavior on height { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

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
                                height: navDelegate.modelData.sub ? 16 : 18
                                radius: 2
                                anchors.left: parent.left
                                anchors.leftMargin: navDelegate.modelData.sub ? 14 : 3
                                anchors.verticalCenter: parent.verticalCenter
                                color: Theme.accent
                                opacity: navDelegate.isActive ? 1.0 : 0.0
                                Behavior on opacity { NumberAnimation { duration: 160 } }
                            }

                            Rectangle {
                                visible: navDelegate.modelData.sub
                                width: 1
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                anchors.left: parent.left
                                anchors.leftMargin: 15
                                color: Theme.borderSubtle
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: navDelegate.modelData.sub ? 26 : 12
                                anchors.rightMargin: 8
                                spacing: 6

                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: navDelegate.modelData.label
                                    font.family: Theme.fontSans
                                    font.pixelSize: navDelegate.modelData.sub ? 12 : 13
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

                                SvgIcon {
                                    visible: navDelegate.modelData.hasChildren === true
                                    sourceName: "chevron-right"
                                    iconSize: 13
                                    color: Theme.textMuted
                                    rotation: root.sourcesExpanded ? 90 : 0
                                    Behavior on rotation { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                }
                            }

                            MouseArea {
                                id: navMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (navDelegate.isGroupRow) {
                                        root.sourcesExpanded = !root.sourcesExpanded;
                                    } else if (navDelegate.isSourceSub) {
                                        root.sourceFilter = navDelegate.modelData.key;
                                        if (root.activeSection === "modules") {
                                            root.activeSection = "discover";
                                        }
                                    } else {
                                        root.activeSection = navDelegate.modelData.key;
                                    }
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
                        cursorShape: Qt.PointingHandCursor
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

                ScrollBar.vertical: ScrollBar {
                    policy: ScrollBar.AsNeeded
                    width: 4
                    contentItem: Rectangle {
                        implicitWidth: 4
                        radius: 2
                        color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.25)
                    }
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

                                    PillButton {
                                        visible: !SoftwareService.isBusy
                                        iconName: "close"
                                        iconSize: 10
                                        subtle: true
                                        fixedWidth: 22
                                        fixedHeight: 22
                                        radius: 6
                                        onClicked: {
                                            SoftwareService.lastError = "";
                                            SoftwareService.lastMessage = "";
                                        }
                                    }
                                }

                                Rectangle {
                                    visible: SoftwareService.isBusy
                                    Layout.fillWidth: true
                                    height: 4
                                    radius: 2
                                    color: Theme.cardBg
                                    clip: true

                                    Rectangle {
                                        height: parent.height
                                        radius: 2
                                        color: Theme.accent
                                        width: parent.width * Math.max(0.05, Math.min(1.0, SoftwareService.busyProgress / 100.0))
                                        Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                    }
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
                            readonly property bool isFocusedModule: root.shellState && root.shellState.softwareFocusModule === modelData.id
                            readonly property bool isModBusy: SoftwareService.isBusy && SoftwareService.busySource === "modules" && SoftwareService.busyId === modelData.id
                            readonly property string depsNotice: root.formatMissingDepsText(modelData)

                            Layout.fillWidth: true
                            implicitHeight: Math.max(58, modRowInner.implicitHeight + 20)

                            Rectangle {
                                anchors.fill: parent
                                visible: isFocusedModule
                                color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.08)
                                border.width: 1.5
                                border.color: Theme.accent
                                radius: 12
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
    // LAZY PAGE 2: Discover (Featured 3-Column Cards + Sort + Search)
    // ============================================================
    Component {
        id: discoverPageComp

        ColumnLayout {
            width: parent ? parent.width : 0
            spacing: 10

            // Featured & Popular header + compact sort pills (when search is empty)
            RowLayout {
                visible: root.searchQuery.trim() === ""
                Layout.fillWidth: true
                spacing: 8

                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: "Featured & popular"
                    color: Theme.textSub
                    font.family: Theme.fontSans
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    elide: Text.ElideRight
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

                                implicitWidth: sortLbl.implicitWidth + 16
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
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (SoftwareService.discoverSort !== sortPill.modelData.key) {
                                            SoftwareService.refreshFeatured(root.sourceFilter, sortPill.modelData.key, 18);
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // 3-Column Featured App Cards (matching Settings Home PresetCard grid)
            GridLayout {
                visible: root.searchQuery.trim() === "" && SoftwareService.featuredItems.length > 0
                Layout.fillWidth: true
                columns: 3
                rowSpacing: 8
                columnSpacing: 8

                Repeater {
                    model: root.searchQuery.trim() === "" ? SoftwareService.featuredItems : []
                    delegate: FeaturedAppCard {
                        required property var modelData
                        itemData: modelData
                        onTriggered: root.requestInstallCard(modelData)
                    }
                }
            }

            Item {
                visible: root.searchQuery.trim() === "" && SoftwareService.featuredItems.length === 0
                Layout.fillWidth: true
                implicitHeight: 160
                Text {
                    anchors.centerIn: parent
                    text: SoftwareService.loadingFeatured ? "Loading featured apps..." : "No featured apps available for this source"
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
    // LAZY PAGE 3: Installed
    // ============================================================
    Component {
        id: installedPageComp

        ColumnLayout {
            width: parent ? parent.width : 0
            spacing: 12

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
                        Layout.preferredHeight: Math.min(448, count * 56)
                        clip: true
                        reuseItems: true
                        model: root.filteredInstalled
                        delegate: Item {
                            required property var modelData
                            required property int index

                            width: instListView.width
                            height: 56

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
                                        accentTint: modelData.source === "modules"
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
                                        visible: modelData.source === "modules"
                                        text: "Open"
                                        onClicked: ModuleApi.openModule(modelData.id, null)
                                    }

                                    SoftBtn {
                                        text: "Remove"
                                        danger: true
                                        enabled: !SoftwareService.isBusy
                                        onClicked: root.requestRemoveItem(modelData.source, modelData)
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
                    cursorShape: Qt.PointingHandCursor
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
    // Root-Hoisted Confirmation Modal (lazy-loaded, z: 82, r: 14)
    // ============================================================
    Loader {
        id: modalOverlayLoader
        anchors.fill: parent
        z: 82
        active: root.modalOpen || Boolean(item && item.opacity > 0.01)
        sourceComponent: Rectangle {
            id: modalOverlay
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.58)
            opacity: 0.0
            visible: opacity > 0.01
            Component.onCompleted: opacity = Qt.binding(() => root.modalOpen ? 1.0 : 0.0)

            Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

        MouseArea {
            anchors.fill: parent
            enabled: root.modalOpen
            hoverEnabled: true
            onClicked: root.closeModal()
        }

        Rectangle {
            anchors.centerIn: parent
            width: Math.min(440, parent.width - 32)
            implicitHeight: modalCol.implicitHeight + 36
            radius: 14
            clip: true
            color: Theme.surfaceBg
            border.width: 1
            border.color: Theme.borderSubtle
            scale: root.modalOpen ? 1.0 : 0.94

            ThemeGradientFill {
                anchors.fill: parent
                enabled: Theme.effectiveSurfaceGradient
                color1: Theme.surfaceBg
                colorMid: Theme.surfaceBgMid
                color2: Theme.surfaceBg2
                cornerRadius: 14
            }

            Behavior on scale { NumberAnimation { duration: 190; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

            MouseArea {
                anchors.fill: parent
                onClicked: function(m) { m.accepted = true; }
            }

            ColumnLayout {
                id: modalCol
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 18 }
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Rectangle {
                        width: 34
                        height: 34
                        radius: 10
                        color: root.modalKind === "remove"
                            ? Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.16)
                            : Theme.surfaceRaised
                        border.width: 1
                        border.color: root.modalKind === "remove"
                            ? Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.35)
                            : Theme.borderSubtle

                        SvgIcon {
                            anchors.centerIn: parent
                            sourceName: root.modalKind === "remove" ? "trash" : "download"
                            iconSize: 16
                            color: root.modalKind === "remove" ? Theme.dangerText : Theme.accent
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 1

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: (root.modalKind === "deps" || root.modalKind === "install")
                                ? ("Install " + (root.modalItem ? (root.modalItem.name || root.modalItem.id) : "Application"))
                                : ("Remove " + (root.modalItem ? (root.modalItem.name || root.modalItem.id) : "Item"))
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 15
                            font.weight: Font.Bold
                            elide: Text.ElideRight
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: {
                                if (root.modalKind === "deps") return "Additional system components are needed";
                                const src = root.sourceDisplayName(root.modalItem ? root.modalItem.source : "modules");
                                const ver = (root.modalItem && root.modalItem.version) ? (" • v" + root.modalItem.version) : "";
                                return src + ver;
                            }
                            color: Theme.textSub
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                    }

                    PillButton {
                        iconName: "close"
                        iconSize: 12
                        subtle: true
                        fixedWidth: 28
                        fixedHeight: 28
                        radius: 8
                        onClicked: root.closeModal()
                    }
                }

                Text {
                    Layout.fillWidth: true
                    text: {
                        if (root.modalKind === "deps") {
                            return "Paithosh will install the required components below before activating this module.";
                        }
                        if (root.modalKind === "install") {
                            return (root.modalItem && root.modalItem.summary)
                                ? root.modalItem.summary
                                : "Install this application from the selected software source.";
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
                    visible: root.modalKind === "deps" && root.modalItem !== null
                    Layout.fillWidth: true
                    implicitHeight: depsListCol.implicitHeight + 16
                    radius: 10
                    clip: true
                    color: Theme.cardBg
                    border.width: 1
                    border.color: Theme.borderSubtle

                    ColumnLayout {
                        id: depsListCol
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 8 }
                        spacing: 6

                        Repeater {
                            model: (root.modalItem && Array.isArray(root.modalItem.deps)) ? root.modalItem.deps : []
                            delegate: RowLayout {
                                required property var modelData
                                visible: !modelData.satisfied && modelData.required
                                Layout.fillWidth: true
                                spacing: 8
                                SvgIcon { sourceName: "download"; iconSize: 13; color: Theme.accent }
                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: modelData.label || modelData.id
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    elide: Text.ElideRight
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            PillButton {
                                text: root.modalDetailsOpen ? "Hide package details" : "Package details"
                                subtle: true
                                fontSize: 11
                                verticalPadding: 3
                                horizontalPadding: 8
                                radius: 7
                                onClicked: root.modalDetailsOpen = !root.modalDetailsOpen
                            }
                        }

                        Text {
                            visible: root.modalDetailsOpen && root.modalItem && Array.isArray(root.modalItem.missingPackages)
                            Layout.fillWidth: true
                            text: (root.modalItem && Array.isArray(root.modalItem.missingPackages)) ? root.modalItem.missingPackages.join("  ") : ""
                            color: Theme.textMuted
                            font.family: Theme.fontMono
                            font.pixelSize: 11
                            wrapMode: Text.WordWrap
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Item { Layout.fillWidth: true }

                    SoftBtn {
                        text: "Cancel"
                        onClicked: root.closeModal()
                    }

                    SoftBtn {
                        text: root.modalKind === "deps"
                            ? "Install & Continue"
                            : (root.modalKind === "install" ? "Install" : "Remove")
                        active: true
                        danger: root.modalKind === "remove"
                        onClicked: root.confirmModal()
                    }
                }
            }
        }
        }
    }

    // Root-hoisted Sudo Password Dialog (lazy-loaded, z: 95)
    Loader {
        id: authModalLoader
        anchors.fill: parent
        z: 95
        active: SoftwareService.authPromptOpen || Boolean(item && item.opacity > 0.01)
        sourceComponent: Item {
            id: authModalOverlay
            anchors.fill: parent
            opacity: 0.0
            visible: opacity > 0.01
            Component.onCompleted: opacity = Qt.binding(() => SoftwareService.authPromptOpen ? 1.0 : 0.0)

            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

        Connections {
            target: SoftwareService
            function onAuthPromptOpenChanged() {
                if (SoftwareService.authPromptOpen) {
                    sudoPwdInput.text = "";
                    sudoPwdInput.forceActiveFocus();
                } else {
                    sudoPwdInput.text = "";
                }
            }
        }

        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.55)
            MouseArea {
                anchors.fill: parent
                onClicked: SoftwareService.cancelAuthPrompt()
            }
        }

        Rectangle {
            anchors.centerIn: parent
            width: Math.min(400, parent.width - 40)
            implicitHeight: authModalCol.implicitHeight + 36
            radius: 14
            clip: true
            color: Theme.surfaceBg
            border.width: 1
            border.color: Theme.borderSubtle
            scale: SoftwareService.authPromptOpen ? 1.0 : 0.94

            Behavior on scale {
                NumberAnimation { duration: Theme.springMs; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot }
            }

            MouseArea { anchors.fill: parent }

            ColumnLayout {
                id: authModalCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 18 }
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Rectangle {
                        width: 34; height: 34; radius: 10
                        color: Theme.surfaceRaised
                        border.width: 1; border.color: Theme.borderSubtle
                        SvgIcon {
                            anchors.centerIn: parent
                            sourceName: "lock"
                            iconSize: 16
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
                            text: SoftwareService.authPromptTitle
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 15
                            font.weight: Font.Bold
                            elide: Text.ElideRight
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: SoftwareService.authPromptDesc
                            color: Theme.textSub
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            wrapMode: Text.WordWrap
                        }
                    }

                    PillButton {
                        iconName: "close"
                        iconSize: 12
                        subtle: true
                        fixedWidth: 28
                        fixedHeight: 28
                        radius: 8
                        onClicked: SoftwareService.cancelAuthPrompt()
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: 38
                    radius: 9
                    clip: true
                    color: Theme.pillBg
                    border.width: 1
                    border.color: sudoPwdInput.activeFocus
                        ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.55)
                        : Theme.borderSubtle

                    Behavior on border.color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 8

                        AnimatedTextInput {
                            id: sudoPwdInput
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            textColor: Theme.text
                            echoMode: TextInput.Password
                            font.family: Theme.fontSans
                            font.pixelSize: 13
                            clip: true
                            Keys.onReturnPressed: SoftwareService.submitAuthPassword(sudoPwdInput.text)
                            Keys.onEnterPressed: SoftwareService.submitAuthPassword(sudoPwdInput.text)
                            Keys.onEscapePressed: SoftwareService.cancelAuthPrompt()

                            Text {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                text: "Enter sudo password..."
                                color: Theme.textMuted
                                font: sudoPwdInput.font
                                visible: sudoPwdInput.text.length === 0
                                elide: Text.ElideRight
                            }
                        }
                    }
                }

                Text {
                    visible: SoftwareService.authPromptError !== ""
                    Layout.fillWidth: true
                    text: SoftwareService.authPromptError
                    color: Theme.dangerText
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    wrapMode: Text.WordWrap
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Item { Layout.fillWidth: true }

                    SoftBtn {
                        text: "Cancel"
                        onClicked: SoftwareService.cancelAuthPrompt()
                    }

                    SoftBtn {
                        text: SoftwareService.authPromptActionLabel
                        active: true
                        onClicked: SoftwareService.submitAuthPassword(sudoPwdInput.text)
                    }
                }
            }
        }
        }
    }
}
