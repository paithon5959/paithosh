import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import ".."
import "common"
import "../services"

FocusScope {
    id: root
    required property var shellState

    implicitWidth: 900
    implicitHeight: 580

    // "modules" | "discover" | "installed"
    property string activeSection: "modules"
    property string sourceFilter: "all" // "all" | "modules" | "flatpak" | "system"
    property string searchQuery: ""

    // Root-hoisted confirmation modal state (z: 82, r: 14)
    property bool modalOpen: false
    property string modalKind: "" // "deps" | "remove"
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

    readonly property string sectionTitle: {
        if (activeSection === "discover") return "Discover Software";
        if (activeSection === "installed") return "Installed Software";
        return "Paithosh Modules";
    }

    readonly property string sectionSubtitle: {
        if (activeSection === "discover") {
            return SoftwareService.searching
                ? "Searching across sources..."
                : (searchQuery.trim() === "" ? "Search Paithosh, Flatpak, and system packages" : (SoftwareService.searchResults.length + " results"));
        }
        if (activeSection === "installed") {
            return filteredInstalled.length + (filteredInstalled.length === 1 ? " item" : " items");
        }
        return installedModuleCount + " of " + totalModuleCount + " installed";
    }

    function sourceDisplayName(src) {
        if (src === "modules") return "Paithosh";
        if (src === "flatpak") return "Flatpak";
        return "System";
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
            SoftwareService.installItem("modules", item.id, {}, null);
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
        SoftwareService.refreshInstalled("all");
        if (activeSection === "discover" && searchQuery.trim() !== "") {
            SoftwareService.search(searchQuery, sourceFilter, 32);
        }
    }

    Component.onCompleted: {
        SoftwareService.refreshInfo();
        ModuleService.refresh(null);
        SoftwareService.refreshInstalled("all");
        if (root.shellState && root.shellState.softwareFocusModule !== "") {
            activeSection = "modules";
        }
    }

    Connections {
        target: root.shellState
        function onSoftwareFocusModuleChanged() {
            if (root.shellState.softwareFocusModule !== "") {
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
        if (activeSection === "discover") {
            const q = searchQuery.trim();
            if (q !== "" && SoftwareService.lastQuery !== q) {
                SoftwareService.search(q, sourceFilter, 32);
            }
        } else if (activeSection === "installed" && SoftwareService.installedItems.length === 0 && !SoftwareService.loadingInstalled) {
            SoftwareService.refreshInstalled("all");
        }
    }

    onSourceFilterChanged: {
        SoftwareService.activeSourceFilter = sourceFilter;
        if (activeSection === "discover" && searchQuery.trim() !== "") {
            SoftwareService.search(searchQuery, sourceFilter, 32);
        }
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

    RowLayout {
        anchors.fill: parent
        spacing: 0

        // ============================================================
        // Left Sidebar (224px, Theme.pillBg)
        // ============================================================
        Rectangle {
            Layout.preferredWidth: 224
            Layout.fillHeight: true
            color: Theme.pillBg
            clip: true

            Rectangle {
                anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
                width: 1
                color: Theme.borderSubtle
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 6

                Text {
                    Layout.leftMargin: 8
                    Layout.topMargin: 2
                    Layout.bottomMargin: 4
                    text: "SOFTWARE"
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    font.letterSpacing: 0.6
                }

                Repeater {
                    model: [
                        { key: "modules", label: "Paithosh Modules", icon: "layers", count: root.installedModuleCount + "/" + root.totalModuleCount },
                        { key: "discover", label: "Discover", icon: "search", count: "" },
                        { key: "installed", label: "Installed", icon: "grid", count: SoftwareService.installedItems.length > 0 ? String(SoftwareService.installedItems.length) : "" }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool isActive: root.activeSection === modelData.key
                        Layout.fillWidth: true
                        height: 38
                        radius: 9
                        clip: true
                        color: isActive
                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
                            : (navMouse.containsMouse ? Theme.cardBg : "transparent")
                        scale: navMouse.pressed ? 0.97 : 1.0

                        Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                        Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                        Rectangle {
                            anchors.left: parent.left
                            anchors.leftMargin: 3
                            anchors.verticalCenter: parent.verticalCenter
                            width: 3
                            height: isActive ? 15 : 0
                            radius: 2
                            color: Theme.accent
                            opacity: isActive ? 1.0 : 0.0
                            Behavior on height { NumberAnimation { duration: 180; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }
                            Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 10
                            spacing: 9

                            SvgIcon {
                                sourceName: modelData.icon
                                iconSize: 15
                                color: isActive ? Theme.accent : Theme.textSub
                            }

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: modelData.label
                                color: isActive ? Theme.text : Theme.textSub
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: isActive ? Font.DemiBold : Font.Medium
                                elide: Text.ElideRight
                            }

                            Text {
                                visible: modelData.count !== ""
                                text: modelData.count
                                color: isActive ? Theme.accent : Theme.textMuted
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                            }
                        }

                        MouseArea {
                            id: navMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.activeSection = modelData.key
                        }
                    }
                }

                // Source Filter Section (active on Discover & Installed)
                Item {
                    Layout.fillWidth: true
                    Layout.topMargin: 8
                    implicitHeight: (root.activeSection === "discover" || root.activeSection === "installed") ? filterCol.implicitHeight : 0
                    opacity: (root.activeSection === "discover" || root.activeSection === "installed") ? 1.0 : 0.0
                    visible: implicitHeight > 0.5 || opacity > 0.01
                    clip: true

                    Behavior on implicitHeight { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                    Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                    ColumnLayout {
                        id: filterCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        spacing: 4

                        Text {
                            Layout.leftMargin: 8
                            Layout.bottomMargin: 2
                            text: "SOURCES"
                            color: Theme.textMuted
                            font.family: Theme.fontSans
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            font.letterSpacing: 0.6
                        }

                        Repeater {
                            model: [
                                { key: "all", label: "All Sources" },
                                { key: "modules", label: "Paithosh" },
                                { key: "flatpak", label: "Flatpak" },
                                { key: "system", label: "System Apps" }
                            ]
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool selected: root.sourceFilter === modelData.key
                                Layout.fillWidth: true
                                height: 32
                                radius: 8
                                clip: true
                                color: selected
                                    ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.10)
                                    : (srcMouse.containsMouse ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.04) : "transparent")
                                border.width: selected ? 1 : 0
                                border.color: Theme.borderSubtle
                                scale: srcMouse.pressed ? 0.97 : 1.0

                                Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                Text {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 10
                                    verticalAlignment: Text.AlignVCenter
                                    text: modelData.label
                                    color: selected ? Theme.text : Theme.textSub
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    font.weight: selected ? Font.DemiBold : Font.Normal
                                    elide: Text.ElideRight
                                }

                                MouseArea {
                                    id: srcMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.sourceFilter = modelData.key
                                }
                            }
                        }
                    }
                }

                Item { Layout.fillHeight: true }

                // Monochrome Footer Summary + Link to System Updates
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: footerCol.implicitHeight + 20
                    radius: 11
                    clip: true
                    color: Theme.cardBg
                    border.width: 1
                    border.color: Theme.borderSubtle

                    ColumnLayout {
                        id: footerCol
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            SvgIcon {
                                sourceName: "download"
                                iconSize: 15
                                color: Theme.textSub
                            }

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: SoftwareService.infoLoaded
                                    ? (SoftwareService.info.hasFlatpak ? "System & Flatpak ready" : "System apps ready")
                                    : "Checking sources..."
                                color: Theme.textSub
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                                font.weight: Font.Medium
                                elide: Text.ElideRight
                            }
                        }

                        PillButton {
                            text: "System Updates"
                            iconName: "package-update"
                            iconSize: 13
                            fillWidth: true
                            fontSize: 11
                            verticalPadding: 5
                            radius: 8
                            onClicked: if (root.shellState) root.shellState.openSettingsPage("updates")
                        }
                    }
                }
            }
        }

        // ============================================================
        // Right Workspace (Theme.surfaceBg)
        // ============================================================
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 12

                // Top Toolbar
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    ColumnLayout {
                        Layout.minimumWidth: 0
                        spacing: 1

                        Text {
                            Layout.minimumWidth: 0
                            text: root.sectionTitle
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 20
                            font.weight: Font.Bold
                            elide: Text.ElideRight
                        }

                        Text {
                            Layout.minimumWidth: 0
                            text: root.sectionSubtitle
                            color: Theme.textMuted
                            font.family: Theme.fontMono
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                    }

                    Item { Layout.fillWidth: true }

                    Rectangle {
                        Layout.preferredWidth: 250
                        height: 34
                        radius: 10
                        clip: true
                        color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, searchInput.activeFocus ? 0.11 : 0.07)
                        border.width: 1
                        border.color: searchInput.activeFocus ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.5) : Theme.borderSubtle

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
                                    text: root.activeSection === "discover" ? "Search apps & packages..." : "Filter..."
                                    color: Theme.textMuted
                                    font: searchInput.font
                                    visible: searchInput.text.length === 0 && searchInput.preeditText.length === 0
                                    elide: Text.ElideRight
                                }
                            }

                            Rectangle {
                                width: searchInput.text !== "" ? 20 : 0
                                height: 20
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

                    PillButton {
                        iconName: "refresh"
                        text: "Refresh"
                        subtle: true
                        radius: 9
                        enabled: !SoftwareService.isBusy && !ModuleService.loading
                        onClicked: root.refreshCurrent()
                    }
                }

                // Active Operation / Error / Result Banner (smooth height expand)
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
                        radius: 10
                        clip: true
                        color: Qt.rgba(opBanner.bannerColor.r, opBanner.bannerColor.g, opBanner.bannerColor.b, 0.12)
                        border.width: 1
                        border.color: Qt.rgba(opBanner.bannerColor.r, opBanner.bannerColor.g, opBanner.bannerColor.b, 0.38)

                        ColumnLayout {
                            id: bannerInner
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 10 }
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
                                    text: SoftwareService.busyProgress + "%"
                                    color: Theme.info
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
                                    color: Theme.info
                                    width: parent.width * Math.max(0.05, Math.min(1.0, SoftwareService.busyProgress / 100.0))
                                    Behavior on width { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                                }
                            }
                        }
                    }
                }

                // Scrollable Content Area
                Flickable {
                    id: contentFlick
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    contentWidth: width
                    contentHeight: contentCol.implicitHeight + 12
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
                        spacing: 8

                        // ====================================================
                        // SECTION 1: Paithosh Modules
                        // ====================================================
                        Repeater {
                            model: root.activeSection === "modules" ? root.filteredModules : []
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool isFocusedModule: root.shellState && root.shellState.softwareFocusModule === modelData.id
                                readonly property bool isModBusy: SoftwareService.isBusy && SoftwareService.busySource === "modules" && SoftwareService.busyId === modelData.id
                                readonly property string depsNotice: root.formatMissingDepsText(modelData)

                                Layout.fillWidth: true
                                implicitHeight: modCardCol.implicitHeight + 24
                                radius: 12
                                clip: true
                                color: modMouse.containsMouse ? Theme.cardHover : Theme.cardBg
                                border.width: isFocusedModule ? 1.5 : 1
                                border.color: isFocusedModule
                                    ? Theme.accent
                                    : (modMouse.containsMouse ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.22) : Theme.borderSubtle)
                                scale: modMouse.pressed ? 0.985 : 1.0

                                Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                Behavior on border.color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                MouseArea {
                                    id: modMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    acceptedButtons: Qt.NoButton
                                }

                                ColumnLayout {
                                    id: modCardCol
                                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 12 }
                                    spacing: 8

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 12

                                        Rectangle {
                                            width: 40
                                            height: 40
                                            radius: 10
                                            color: modelData.installed
                                                ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.16)
                                                : Theme.surfaceRaised
                                            border.width: 1
                                            border.color: modelData.installed
                                                ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.35)
                                                : Theme.borderSubtle

                                            SvgIcon {
                                                anchors.centerIn: parent
                                                sourceName: modelData.icon || "layers"
                                                iconSize: 18
                                                color: modelData.installed ? Theme.accent : Theme.textSub
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            spacing: 3

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 7

                                                Text {
                                                    Layout.minimumWidth: 0
                                                    text: modelData.name || modelData.id
                                                    color: Theme.text
                                                    font.family: Theme.fontSans
                                                    font.pixelSize: 14
                                                    font.weight: Font.DemiBold
                                                    elide: Text.ElideRight
                                                }

                                                Rectangle {
                                                    implicitWidth: verLbl.implicitWidth + 10
                                                    implicitHeight: 18
                                                    radius: 5
                                                    color: Theme.surfaceRaised
                                                    border.width: 1
                                                    border.color: Theme.borderSubtle
                                                    Text {
                                                        id: verLbl
                                                        anchors.centerIn: parent
                                                        text: "v" + (modelData.version || "1.0.0")
                                                        color: Theme.textSub
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: 10
                                                    }
                                                }

                                                Rectangle {
                                                    visible: modelData.installed
                                                    implicitWidth: instBadge.implicitWidth + 10
                                                    implicitHeight: 18
                                                    radius: 5
                                                    color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.16)
                                                    Text {
                                                        id: instBadge
                                                        anchors.centerIn: parent
                                                        text: modelData.updateAvailable ? "Update Ready" : "Installed"
                                                        color: Theme.accent
                                                        font.family: Theme.fontSans
                                                        font.pixelSize: 10
                                                        font.weight: Font.DemiBold
                                                    }
                                                }

                                                Item { Layout.fillWidth: true }
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                text: modelData.description || "Paithosh desktop module"
                                                color: Theme.textSub
                                                font.family: Theme.fontSans
                                                font.pixelSize: 12
                                                maximumLineCount: 2
                                                wrapMode: Text.WordWrap
                                                elide: Text.ElideRight
                                            }

                                            RowLayout {
                                                visible: depsNotice !== "" && !modelData.installed
                                                Layout.fillWidth: true
                                                spacing: 5

                                                SvgIcon {
                                                    sourceName: "info"
                                                    iconSize: 12
                                                    color: Theme.warn
                                                }

                                                Text {
                                                    Layout.fillWidth: true
                                                    Layout.minimumWidth: 0
                                                    text: depsNotice + " (installed automatically)"
                                                    color: Theme.textMuted
                                                    font.family: Theme.fontSans
                                                    font.pixelSize: 11
                                                    elide: Text.ElideRight
                                                }
                                            }
                                        }

                                        RowLayout {
                                            spacing: 6

                                            PillButton {
                                                visible: modelData.installed
                                                text: "Open"
                                                active: true
                                                radius: 8
                                                enabled: !SoftwareService.isBusy
                                                onClicked: ModuleApi.openModule(modelData.id, null)
                                            }

                                            PillButton {
                                                visible: modelData.installed && modelData.updateAvailable
                                                text: isModBusy ? "Updating..." : "Update"
                                                radius: 8
                                                enabled: !SoftwareService.isBusy
                                                onClicked: root.requestInstallModule(modelData)
                                            }

                                            PillButton {
                                                visible: modelData.installed
                                                text: "Remove"
                                                danger: true
                                                radius: 8
                                                enabled: !SoftwareService.isBusy
                                                onClicked: root.requestRemoveItem("modules", modelData)
                                            }

                                            PillButton {
                                                visible: !modelData.installed
                                                text: isModBusy ? "Installing..." : "Install"
                                                iconName: isModBusy ? "" : "download"
                                                active: true
                                                radius: 8
                                                enabled: !SoftwareService.isBusy
                                                onClicked: root.requestInstallModule(modelData)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Empty state for Modules
                        Item {
                            visible: root.activeSection === "modules" && root.filteredModules.length === 0
                            Layout.fillWidth: true
                            implicitHeight: 160

                            ColumnLayout {
                                anchors.centerIn: parent
                                spacing: 8
                                SvgIcon { Layout.alignment: Qt.AlignHCenter; sourceName: "layers"; iconSize: 28; color: Theme.textMuted }
                                Text {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: ModuleService.loading ? "Scanning modules..." : "No matching Paithosh modules"
                                    color: Theme.textSub
                                    font.family: Theme.fontSans
                                    font.pixelSize: 13
                                }
                            }
                        }

                        // ====================================================
                        // SECTION 2: Discover (Unified Search)
                        // ====================================================
                        Rectangle {
                            visible: root.activeSection === "discover" && root.searchQuery.trim() === ""
                            Layout.fillWidth: true
                            implicitHeight: discoverHintCol.implicitHeight + 36
                            radius: 12
                            clip: true
                            color: Theme.cardBg
                            border.width: 1
                            border.color: Theme.borderSubtle

                            ColumnLayout {
                                id: discoverHintCol
                                anchors.centerIn: parent
                                width: Math.min(480, parent.width - 32)
                                spacing: 10

                                SvgIcon {
                                    Layout.alignment: Qt.AlignHCenter
                                    sourceName: "search"
                                    iconSize: 26
                                    color: Theme.textSub
                                }

                                Text {
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    text: "Search Paithosh modules, Flatpak apps, and system packages"
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    wrapMode: Text.WordWrap
                                }

                                Flow {
                                    Layout.alignment: Qt.AlignHCenter
                                    spacing: 6
                                    Repeater {
                                        model: ["music", "vlc", "obs", "firefox", "kitty"]
                                        delegate: PillButton {
                                            required property string modelData
                                            text: modelData
                                            subtle: false
                                            radius: 8
                                            fontSize: 11
                                            verticalPadding: 4
                                            horizontalPadding: 10
                                            onClicked: {
                                                searchInput.text = modelData;
                                                root.searchQuery = modelData;
                                                searchDebounce.stop();
                                                SoftwareService.search(modelData, root.sourceFilter, 32);
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Repeater {
                            model: root.activeSection === "discover" && root.searchQuery.trim() !== "" ? SoftwareService.searchResults : []
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool isRowBusy: SoftwareService.isBusy && SoftwareService.busySource === modelData.source && SoftwareService.busyId === modelData.id

                                Layout.fillWidth: true
                                height: 64
                                radius: 12
                                clip: true
                                color: discMouse.containsMouse ? Theme.cardHover : Theme.cardBg
                                border.width: 1
                                border.color: discMouse.containsMouse ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.22) : Theme.borderSubtle
                                scale: discMouse.pressed ? 0.985 : 1.0

                                Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                Behavior on border.color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                MouseArea {
                                    id: discMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    acceptedButtons: Qt.NoButton
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    spacing: 12

                                    Rectangle {
                                        width: 36
                                        height: 36
                                        radius: 10
                                        color: Theme.surfaceRaised
                                        border.width: 1
                                        border.color: Theme.borderSubtle
                                        SvgIcon {
                                            anchors.centerIn: parent
                                            sourceName: root.iconForItem(modelData)
                                            iconSize: 16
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
                                                font.weight: Font.DemiBold
                                                elide: Text.ElideRight
                                            }

                                            Rectangle {
                                                implicitWidth: srcTag.implicitWidth + 10
                                                implicitHeight: 17
                                                radius: 5
                                                color: modelData.source === "modules"
                                                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.16)
                                                    : Theme.surfaceRaised
                                                border.width: 1
                                                border.color: Theme.borderSubtle
                                                Text {
                                                    id: srcTag
                                                    anchors.centerIn: parent
                                                    text: root.sourceDisplayName(modelData.source)
                                                    color: modelData.source === "modules" ? Theme.accent : Theme.textSub
                                                    font.family: Theme.fontSans
                                                    font.pixelSize: 10
                                                    font.weight: Font.DemiBold
                                                }
                                            }

                                            Text {
                                                visible: (modelData.version || "") !== ""
                                                text: modelData.version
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

                                        PillButton {
                                            visible: modelData.installed && modelData.source === "modules"
                                            text: "Open"
                                            active: true
                                            radius: 8
                                            onClicked: ModuleApi.openModule(modelData.id, null)
                                        }

                                        PillButton {
                                            visible: modelData.installed
                                            text: "Remove"
                                            danger: true
                                            radius: 8
                                            enabled: !SoftwareService.isBusy
                                            onClicked: root.requestRemoveItem(modelData.source, modelData)
                                        }

                                        PillButton {
                                            visible: !modelData.installed
                                            text: isRowBusy ? "Installing..." : "Install"
                                            active: true
                                            radius: 8
                                            enabled: !SoftwareService.isBusy
                                            onClicked: root.requestInstallGeneric(modelData)
                                        }
                                    }
                                }
                            }
                        }

                        Item {
                            visible: root.activeSection === "discover" && root.searchQuery.trim() !== "" && !SoftwareService.searching && SoftwareService.searchResults.length === 0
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

                        // ====================================================
                        // SECTION 3: Installed
                        // ====================================================
                        Repeater {
                            model: root.activeSection === "installed" ? root.filteredInstalled : []
                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true
                                height: 60
                                radius: 12
                                clip: true
                                color: instMouse.containsMouse ? Theme.cardHover : Theme.cardBg
                                border.width: 1
                                border.color: instMouse.containsMouse ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.22) : Theme.borderSubtle
                                scale: instMouse.pressed ? 0.985 : 1.0

                                Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                Behavior on border.color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                MouseArea {
                                    id: instMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    acceptedButtons: Qt.NoButton
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    spacing: 12

                                    Rectangle {
                                        width: 34
                                        height: 34
                                        radius: 9
                                        color: Theme.surfaceRaised
                                        border.width: 1
                                        border.color: Theme.borderSubtle
                                        SvgIcon {
                                            anchors.centerIn: parent
                                            sourceName: root.iconForItem(modelData)
                                            iconSize: 15
                                            color: modelData.source === "modules" ? Theme.accent : Theme.textSub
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
                                                font.weight: Font.DemiBold
                                                elide: Text.ElideRight
                                            }

                                            Rectangle {
                                                implicitWidth: instSrcLbl.implicitWidth + 10
                                                implicitHeight: 17
                                                radius: 5
                                                color: Theme.surfaceRaised
                                                border.width: 1
                                                border.color: Theme.borderSubtle
                                                Text {
                                                    id: instSrcLbl
                                                    anchors.centerIn: parent
                                                    text: root.sourceDisplayName(modelData.source)
                                                    color: Theme.textSub
                                                    font.family: Theme.fontSans
                                                    font.pixelSize: 10
                                                    font.weight: Font.DemiBold
                                                }
                                            }

                                            Text {
                                                visible: (modelData.version || "") !== ""
                                                text: modelData.version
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

                                        PillButton {
                                            visible: modelData.source === "modules"
                                            text: "Open"
                                            active: true
                                            radius: 8
                                            onClicked: ModuleApi.openModule(modelData.id, null)
                                        }

                                        PillButton {
                                            text: "Remove"
                                            danger: true
                                            radius: 8
                                            enabled: !SoftwareService.isBusy
                                            onClicked: root.requestRemoveItem(modelData.source, modelData)
                                        }
                                    }
                                }
                            }
                        }

                        Item {
                            visible: root.activeSection === "installed" && root.filteredInstalled.length === 0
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
            }
        }
    }

    // ============================================================
    // Root-Hoisted Confirmation Modal (z: 82, r: 14)
    // ============================================================
    Rectangle {
        id: modalOverlay
        anchors.fill: parent
        z: 82
        color: Qt.rgba(0, 0, 0, 0.58)
        opacity: root.modalOpen ? 1.0 : 0.0
        visible: opacity > 0.01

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
                            text: root.modalKind === "deps"
                                ? ("Install " + (root.modalItem ? root.modalItem.name : "Module"))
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
                            text: root.modalKind === "deps"
                                ? "Additional system components are needed"
                                : root.sourceDisplayName(root.modalItem ? root.modalItem.source : "modules")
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

                // Required dependency summary for deps modal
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

                    PillButton {
                        text: "Cancel"
                        radius: 9
                        onClicked: root.closeModal()
                    }

                    PillButton {
                        text: root.modalKind === "deps" ? "Install & Continue" : "Remove"
                        active: true
                        danger: root.modalKind === "remove"
                        radius: 9
                        onClicked: root.confirmModal()
                    }
                }
            }
        }
    }
}
