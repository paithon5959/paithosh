import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.components
import qs.components.common
import qs.components.ui as UI
import "PailabsSchema.js" as Schema

Item {
    id: root

    required property var service
    required property var api
    required property var menuHost

    anchors.fill: parent
    z: 200

    property bool settingsOpen: false
    property bool stateOpen: false
    property bool pageOpen: false
    property bool deletePageOpen: false
    property bool customOpen: false
    property bool importOpen: false
    property bool exportOpen: false
    property bool unsavedCloseOpen: false

    readonly property bool anyOpen: settingsOpen || stateOpen || pageOpen || deletePageOpen || customOpen || importOpen || exportOpen || unsavedCloseOpen

    function closeAll() {
        settingsOpen = false;
        stateOpen = false;
        pageOpen = false;
        deletePageOpen = false;
        customOpen = false;
        importOpen = false;
        exportOpen = false;
        unsavedCloseOpen = false;
    }

    // --- App Settings state ---
    property string cfgName: ""
    property string cfgVersion: "1.0.0"
    property string cfgDesc: ""
    property string cfgCategory: "Utilities"
    property string cfgIcon: "layers"
    property string cfgBackendDir: ""
    property bool cfgSharedSidebar: false
    property bool cfgSidebarCompact: true
    property bool cfgSidebarShowHeader: true
    property string cfgSidebarTitle: ""
    property string cfgSidebarSubtitle: ""
    property string cfgSidebarIcon: "layers"
    property bool cfgSidebarSearchable: false
    property string cfgSidebarSearchPlaceholder: "Search"
    property var cfgPagePositions: []
    property bool cfgAttachable: true
    property bool cfgDetachable: true
    property int cfgPrefW: 920
    property int cfgPrefH: 626

    function openSettings() {
        if (!service || !service.activeProject) return;
        const p = service.activeProject;
        cfgName = String(p.meta.name || "");
        cfgVersion = String(p.meta.version || "1.0.0");
        cfgDesc = String(p.meta.description || "");
        cfgCategory = String(p.meta.category || "Utilities");
        cfgIcon = String(p.meta.icon || "layers");
        cfgBackendDir = String((p.backend && p.backend.sourceDir) || "");
        cfgSharedSidebar = Boolean(p.layout && p.layout.sharedSidebar);
        cfgSidebarCompact = !(p.layout && p.layout.sidebarCompact === false);
        cfgSidebarShowHeader = !(p.layout && p.layout.sidebarShowHeader === false);
        cfgSidebarTitle = String((p.layout && p.layout.sidebarTitle) || p.meta.name || "");
        cfgSidebarSubtitle = String((p.layout && p.layout.sidebarSubtitle) || "");
        cfgSidebarIcon = String((p.layout && p.layout.sidebarIcon) || p.meta.icon || "layers");
        cfgSidebarSearchable = Boolean(p.layout && p.layout.sidebarSearchable);
        cfgSidebarSearchPlaceholder = String((p.layout && p.layout.sidebarSearchPlaceholder) || "Search");
        const pages = Array.isArray(p.pages) ? p.pages : [];
        cfgPagePositions = pages.filter(function(pg) { return pg && (pg.kind || "screen") === "screen"; }).map(function(pg) {
            return {
                id: String(pg.id || ""),
                title: String(pg.title || pg.id || "Page"),
                icon: String(pg.icon || ""),
                position: (pg.sidebarPosition === "bottom") ? "bottom" : "top"
            };
        });
        cfgAttachable = Boolean(!p.island || p.island.attachable !== false);
        cfgDetachable = Boolean(!p.island || p.island.detachable !== false);
        cfgPrefW = Number((p.island && p.island.preferredWidth) || 920);
        cfgPrefH = Number((p.island && p.island.preferredHeight) || 626);
        settingsOpen = true;
        service.playLabsSfx("modal-open", 0.52);
    }

    function saveSettings() {
        if (!service) return;
        service.mutateActiveProject(function(p) {
            p.meta.name = root.cfgName.trim() || p.meta.id;
            p.meta.version = root.cfgVersion.trim() || "1.0.0";
            p.meta.description = root.cfgDesc.trim();
            p.meta.category = root.cfgCategory;
            p.meta.icon = root.cfgIcon;
            if (!p.backend) p.backend = {};
            p.backend.sourceDir = root.cfgBackendDir.trim();
            if (!p.layout) p.layout = {};
            p.layout.sharedSidebar = root.cfgSharedSidebar;
            p.layout.sidebarCompact = root.cfgSidebarCompact;
            p.layout.sidebarShowHeader = root.cfgSidebarShowHeader;
            p.layout.sidebarTitle = root.cfgSidebarTitle.trim() || p.meta.name;
            p.layout.sidebarSubtitle = root.cfgSidebarSubtitle.trim();
            p.layout.sidebarIcon = root.cfgSidebarIcon || p.meta.icon;
            p.layout.sidebarSearchable = root.cfgSidebarSearchable;
            p.layout.sidebarSearchPlaceholder = root.cfgSidebarSearchPlaceholder.trim() || "Search";
            if (Array.isArray(p.pages) && Array.isArray(root.cfgPagePositions)) {
                const posMap = {};
                for (let i = 0; i < root.cfgPagePositions.length; ++i) {
                    const entry = root.cfgPagePositions[i];
                    if (entry && entry.id) posMap[entry.id] = entry.position === "bottom" ? "bottom" : "top";
                }
                for (let j = 0; j < p.pages.length; ++j) {
                    const pg = p.pages[j];
                    if (pg && pg.id && posMap[pg.id]) {
                        pg.sidebarPosition = posMap[pg.id];
                    }
                }
            }
            if (!p.island) p.island = {};
            p.island.attachable = root.cfgAttachable;
            p.island.detachable = root.cfgDetachable;
            p.island.preferredWidth = root.cfgPrefW;
            p.island.preferredHeight = root.cfgPrefH;
        }, true);
        settingsOpen = false;
        service.playLabsSfx("save-ok", 0.68);
    }

    // --- State Editor ---
    function openState() {
        stateModal.openManager();
        stateOpen = true;
        if (service) service.playLabsSfx("modal-open", 0.52);
    }

    // --- Page Manager ---
    property string newPageTitle: ""
    property string newPageKind: "screen"
    property string newPageIcon: "layout"
    property string newPageSidebarPos: "top"

    function openNewPage() {
        newPageTitle = "";
        newPageKind = "screen";
        newPageIcon = "layout";
        newPageSidebarPos = "top";
        pageOpen = true;
        if (service) service.playLabsSfx("modal-open", 0.52);
    }

    function addPage() {
        const t = newPageTitle.trim();
        if (!t || !service) return;
        const pid = Schema.slugifyId(t) || ("page_" + Date.now().toString(36).slice(-4));
        service.mutateActiveProject(function(p) {
            if (!Array.isArray(p.pages)) p.pages = [];
            p.pages.push({
                id: pid,
                title: t,
                icon: root.newPageIcon,
                kind: root.newPageKind,
                sidebarPosition: root.newPageKind === "screen" ? root.newPageSidebarPos : "top",
                modalSubtitle: "",
                modalWidth: 420,
                modalCancelText: "Close",
                modalConfirmText: "",
                modalConfirmDanger: false,
                modalDismissOnBackdrop: true,
                root: Schema.createNode("column", { name: t + " Root" })
            });
        }, true);
        service.selectPage(pid, true);
        service.playLabsSfx("page-create", 0.80);
        pageOpen = false;
    }

    property string deletePageTargetId: ""
    property string deletePageTargetTitle: ""

    function openDeletePage(page) {
        if (!page || !service || !service.activeProject || !Array.isArray(service.activeProject.pages)) return;
        if (service.activeProject.pages.length <= 1) {
            if (api) api.notifyStatus("Cannot delete the last page");
            service.playLabsSfx("drop-invalid", 0.65);
            return;
        }
        deletePageTargetId = String(page.id || "");
        deletePageTargetTitle = String(page.title || page.id || "this page");
        deletePageOpen = true;
        service.playLabsSfx("modal-open", 0.52);
    }

    function confirmDeletePage() {
        if (service && deletePageTargetId) {
            service.deletePage(deletePageTargetId);
        }
        deletePageOpen = false;
    }

    // --- Custom QML Editor ---
    property string customName: ""
    property string customSource: ""
    property var customWarnings: []
    property string customError: ""
    property bool customIsExisting: false

    function openCustomEditor(name) {
        customError = "";
        customWarnings = [];
        if (name && service) {
            customIsExisting = true;
            customName = name;
            service.readCustomQml(name, function(res) {
                if (res && res.ok) {
                    root.customSource = res.source || "";
                    root.customWarnings = res.warnings || [];
                } else {
                    root.customError = (res && res.error) ? res.error : "Failed reading component";
                }
                root.customOpen = true;
            });
        } else {
            customIsExisting = false;
            customName = "CustomBadge";
            customSource =
                "import QtQuick\n" +
                "import QtQuick.Layouts\n" +
                "import qs\n" +
                "import qs.components.common\n\n" +
                "Rectangle {\n" +
                "    property string label: \"Status\"\n" +
                "    property string valueText: \"OK\"\n\n" +
                "    Layout.fillWidth: true\n" +
                "    implicitHeight: 40\n" +
                "    radius: Theme.radiusControl\n" +
                "    color: Theme.cardBg\n" +
                "    border.width: 1\n" +
                "    border.color: Theme.borderSubtle\n\n" +
                "    RowLayout {\n" +
                "        anchors.fill: parent\n" +
                "        anchors.margins: 10\n" +
                "        Text {\n" +
                "            Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideRight\n" +
                "            text: parent.parent.label; color: Theme.textSub\n" +
                "            font.family: Theme.fontSans; font.pixelSize: 12\n" +
                "        }\n" +
                "        Text {\n" +
                "            text: parent.parent.valueText; color: Theme.text\n" +
                "            font.family: Theme.fontMono; font.pixelSize: 11\n" +
                "        }\n" +
                "    }\n" +
                "}\n";
            customOpen = true;
        }
    }

    function saveCustom() {
        if (!service) return;
        customError = "";
        service.saveCustomQml(customName, customCodeEdit.text, function(ok, res) {
            if (ok) {
                root.customWarnings = (res && res.warnings) ? res.warnings : [];
                if (root.api) root.api.notifyStatus("Saved " + root.customName + ".qml");
                if (root.service) root.service.playLabsSfx("save-ok", 0.68);
                root.customOpen = false;
            } else {
                root.customError = (res && res.error) ? res.error : "Could not save component";
                if (root.service) root.service.playLabsSfx("drop-invalid", 0.68);
                customModal.shake();
            }
        });
    }

    // --- Import Custom QML ---
    function openImport() {
        if (!service) return;
        service.pickFile("Import Custom QML", Quickshell.env("HOME") || "/tmp", "*.qml", function(res) {
            if (!res || !res.ok) {
                if (root.api) root.api.notifyStatus((res && res.error) ? res.error : "File picker unavailable");
                return;
            }
            if (!res.cancelled && res.path) {
                root.service.importCustomQml(res.path, function(ok, impRes) {
                    if (root.api) {
                        root.api.notifyStatus(ok
                            ? ("Imported " + impRes.name)
                            : ((impRes && impRes.error) ? impRes.error : "Import failed"));
                    }
                });
            }
        });
    }

    // --- Export Folder ---
    property string exportDest: ""
    property string exportResultDir: ""

    function openExport() {
        exportResultDir = "";
        if (!service) return;
        const defaultDir = (service.labsSettings && service.labsSettings.defaultExportDir)
            ? service.labsSettings.defaultExportDir
            : ((Quickshell.env("HOME") || "/tmp") + "/Desktop");
        service.pickFolder("Export Module Folder", exportDest || defaultDir, function(res) {
            if (!res || !res.ok) {
                if (root.api) root.api.notifyStatus((res && res.error) ? res.error : "Folder picker unavailable");
                return;
            }
            if (!res.cancelled && res.path) {
                root.exportDest = res.path;
                root.exportOpen = true;
                root.submitExport();
            }
        });
    }

    function submitExport() {
        if (!service || !exportDest.trim()) return;
        service.exportProject(exportDest.trim(), function(ok, res) {
            if (ok && res && res.targetDir) {
                root.exportResultDir = res.targetDir;
            }
        });
    }

    // --- Unsaved Close Confirmation ---
    function openUnsavedClose() {
        unsavedCloseOpen = true;
        if (service) service.playLabsSfx("modal-open", 0.52);
    }

    function discardAndClose() {
        unsavedCloseOpen = false;
        if (service) service.closeRoom();
    }

    function saveAndClose() {
        if (!service) return;
        service.saveProject(function(ok) {
            if (ok) {
                root.unsavedCloseOpen = false;
                root.service.closeRoom();
            } else {
                unsavedCloseModal.shake();
            }
        });
    }

    // 1. App Settings Modal
    UI.Modal {
        open: root.settingsOpen
        title: "App Settings"
        subtitle: "Manifest metadata, Island behavior, and optional CLI backend folder."
        cardWidth: 460
        cancelText: "Cancel"
        confirmText: "Apply Settings"
        onClosed: root.settingsOpen = false
        onConfirmed: root.saveSettings()

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            UI.InputField { Layout.fillWidth: true; surface: "pill"; placeholder: "App name"; text: root.cfgName; onTextChanged: root.cfgName = text }
            UI.InputField { Layout.preferredWidth: 92; surface: "pill"; fontFamily: Theme.fontMono; placeholder: "1.0.0"; text: root.cfgVersion; onTextChanged: root.cfgVersion = text }
        }
        UI.InputField { Layout.fillWidth: true; surface: "pill"; placeholder: "Short description"; text: root.cfgDesc; onTextChanged: root.cfgDesc = text }
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            UI.Dropdown {
                Layout.fillWidth: true
                options: Schema.CATEGORIES
                currentValue: root.cfgCategory
                menuHost: root.menuHost
                onSelected: (v) => { root.cfgCategory = String(v); }
            }
            UI.Dropdown {
                Layout.fillWidth: true
                options: Schema.ICON_CHOICES.map(function(n) { return { value: n, label: n, iconName: n }; })
                currentValue: root.cfgIcon
                menuHost: root.menuHost
                onSelected: (v) => { root.cfgIcon = String(v); }
            }
        }
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 36
            radius: Theme.radiusControl
            color: Theme.pillBg
            border.width: 1
            border.color: Theme.borderSubtle

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 4
                spacing: 6

                SvgIcon {
                    sourceName: "folder"
                    iconSize: 14
                    color: Theme.textMuted
                }
                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    elide: Text.ElideMiddle
                    text: root.cfgBackendDir !== "" ? root.cfgBackendDir : "No backend folder selected"
                    color: root.cfgBackendDir !== "" ? Theme.text : Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: 12
                }
                UI.Button {
                    visible: root.cfgBackendDir !== ""
                    variant: "subtle"
                    iconName: "close"
                    fixedWidth: 26
                    fixedHeight: 26
                    horizontalPadding: 0
                    onClicked: root.cfgBackendDir = ""
                }
                UI.Button {
                    variant: "secondary"
                    text: "Browse"
                    fixedHeight: 28
                    onClicked: {
                        if (!root.service) return;
                        root.service.pickFolder("Select Backend Folder", root.cfgBackendDir, function(res) {
                            if (res && res.ok && !res.cancelled && res.path) {
                                root.cfgBackendDir = res.path;
                            } else if ((!res || !res.ok) && root.api) {
                                root.api.notifyStatus((res && res.error) ? res.error : "Folder picker unavailable");
                            }
                        });
                    }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Text { Layout.fillWidth: true; text: "Shared Sidebar layout"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 12 }
            UI.Toggle { checked: root.cfgSharedSidebar; onToggled: (v) => root.cfgSharedSidebar = v }
        }
        ColumnLayout {
            visible: root.cfgSharedSidebar
            Layout.fillWidth: true
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Text { Layout.fillWidth: true; text: "Sidebar width"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 12 }
                UI.SegmentTab {
                    options: [
                        { value: "compact", label: "Compact (224)" },
                        { value: "standard", label: "Standard (248)" }
                    ]
                    currentValue: root.cfgSidebarCompact ? "compact" : "standard"
                    onSelected: (v) => { root.cfgSidebarCompact = (String(v) === "compact"); }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Text { Layout.fillWidth: true; text: "Show sidebar header"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 12 }
                UI.Toggle { checked: root.cfgSidebarShowHeader; onToggled: (v) => root.cfgSidebarShowHeader = v }
            }

            RowLayout {
                visible: root.cfgSidebarShowHeader
                Layout.fillWidth: true
                spacing: 8
                UI.InputField { Layout.fillWidth: true; surface: "pill"; placeholder: "Sidebar title"; text: root.cfgSidebarTitle; onTextChanged: root.cfgSidebarTitle = text }
                UI.Dropdown {
                    Layout.preferredWidth: 140
                    options: Schema.ICON_CHOICES.map(function(n) { return { value: n, label: n, iconName: n }; })
                    currentValue: root.cfgSidebarIcon
                    menuHost: root.menuHost
                    onSelected: (v) => { root.cfgSidebarIcon = String(v); }
                }
            }

            UI.InputField {
                visible: root.cfgSidebarShowHeader
                Layout.fillWidth: true
                surface: "pill"
                placeholder: "Sidebar subtitle (optional)"
                text: root.cfgSidebarSubtitle
                onTextChanged: root.cfgSidebarSubtitle = text
            }

            RowLayout {
                Layout.fillWidth: true
                Text { Layout.fillWidth: true; text: "Search bar"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 12 }
                UI.Toggle { checked: root.cfgSidebarSearchable; onToggled: (v) => root.cfgSidebarSearchable = v }
            }

            UI.InputField {
                visible: root.cfgSidebarSearchable
                Layout.fillWidth: true
                surface: "pill"
                placeholder: "Search placeholder"
                text: root.cfgSidebarSearchPlaceholder
                onTextChanged: root.cfgSidebarSearchPlaceholder = text
            }

            ColumnLayout {
                visible: Array.isArray(root.cfgPagePositions) && root.cfgPagePositions.length > 0
                Layout.fillWidth: true
                spacing: 6

                Text {
                    text: "Sidebar Page Placement"
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                }

                Repeater {
                    model: root.cfgPagePositions || []
                    delegate: RowLayout {
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true
                        spacing: 8

                        SvgIcon {
                            visible: (modelData.icon || "") !== ""
                            sourceName: modelData.icon || ""
                            iconSize: 13
                            color: Theme.textSub
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: modelData.title || modelData.id
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            elide: Text.ElideRight
                        }

                        UI.SegmentTab {
                            options: [
                                { value: "top", label: "Top" },
                                { value: "bottom", label: "Bottom" }
                            ]
                            currentValue: modelData.position === "bottom" ? "bottom" : "top"
                            onSelected: (v) => {
                                const next = root.cfgPagePositions.slice();
                                next[index] = Object.assign({}, next[index], { position: String(v) === "bottom" ? "bottom" : "top" });
                                root.cfgPagePositions = next;
                            }
                        }
                    }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Text { Layout.fillWidth: true; text: "Attachable to Dynamic Island"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 12 }
            UI.Toggle { checked: root.cfgAttachable; onToggled: (v) => root.cfgAttachable = v }
        }
        RowLayout {
            Layout.fillWidth: true
            Text { Layout.fillWidth: true; text: "Detachable window"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 12 }
            UI.Toggle { checked: root.cfgDetachable; onToggled: (v) => root.cfgDetachable = v }
        }
    }

    // 2. App State Modal (Tabbed: Variables / Usage / Flow)
    StateManagerModal {
        id: stateModal
        service: root.service
        api: root.api
        open: root.stateOpen
        onClosed: root.stateOpen = false
    }

    // 3. New Page Modal
    UI.Modal {
        open: root.pageOpen
        title: "Add UI Page"
        subtitle: "Create a Screen page or a root-hoisted Modal dialog."
        cardWidth: 400
        cancelText: "Cancel"
        confirmText: "Add Page"
        onClosed: root.pageOpen = false
        onConfirmed: root.addPage()

        UI.InputField { Layout.fillWidth: true; surface: "pill"; placeholder: "Page title"; text: root.newPageTitle; onTextChanged: root.newPageTitle = text }
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            UI.Dropdown {
                Layout.fillWidth: true
                options: [
                    { value: "screen", label: "Screen Page" },
                    { value: "modal", label: "Modal Page" }
                ]
                currentValue: root.newPageKind
                menuHost: root.menuHost
                onSelected: (v) => { root.newPageKind = String(v); }
            }
            UI.Dropdown {
                Layout.fillWidth: true
                options: Schema.ICON_CHOICES.map(function(n) { return { value: n, label: n, iconName: n }; })
                currentValue: root.newPageIcon
                menuHost: root.menuHost
                onSelected: (v) => { root.newPageIcon = String(v); }
            }
        }
        RowLayout {
            visible: root.newPageKind === "screen"
            Layout.fillWidth: true
            spacing: 8
            Text { Layout.fillWidth: true; text: "Sidebar position"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 12 }
            UI.SegmentTab {
                options: [
                    { value: "top", label: "Top" },
                    { value: "bottom", label: "Bottom" }
                ]
                currentValue: root.newPageSidebarPos
                onSelected: (v) => { root.newPageSidebarPos = String(v); }
            }
        }
    }

    // 3b. Delete Page Confirmation Modal
    UI.Modal {
        open: root.deletePageOpen
        title: "Delete Page"
        subtitle: "Remove \"" + root.deletePageTargetTitle + "\" and all its layers? You can undo this with Ctrl+Z."
        cardWidth: 380
        cancelText: "Cancel"
        confirmText: "Delete Page"
        confirmDanger: true
        onClosed: root.deletePageOpen = false
        onConfirmed: root.confirmDeletePage()
    }

    // 4. Custom QML Editor Modal
    UI.Modal {
        id: customModal
        open: root.customOpen
        title: root.customIsExisting ? ("Edit " + root.customName + ".qml") : "New Custom QML Component"
        subtitle: "Top-level properties appear automatically in the Inspector."
        cardWidth: 620
        cancelText: "Cancel"
        confirmText: "Save & Parse"
        errorText: root.customError
        onClosed: root.customOpen = false
        onConfirmed: root.saveCustom()

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            UI.InputField {
                Layout.fillWidth: true
                surface: "pill"
                fontFamily: Theme.fontMono
                placeholder: "PascalCaseName"
                readOnly: root.customIsExisting
                text: root.customName
                onTextChanged: root.customName = text
            }
            UI.Button {
                visible: root.customIsExisting
                variant: "secondary"
                text: "External Editor"
                iconName: "external-link"
                onClicked: if (root.service) root.service.openCustomExternal(root.customName + ".qml")
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 280
            radius: Theme.radiusControl
            color: Theme.pillBg
            border.width: 1
            border.color: Theme.borderSubtle
            clip: true

            Flickable {
                anchors.fill: parent
                anchors.margins: 10
                contentWidth: width
                contentHeight: Math.max(height, customCodeEdit.implicitHeight + 12)
                boundsBehavior: Flickable.StopAtBounds

                TextEdit {
                    id: customCodeEdit
                    width: parent.width
                    color: Theme.text
                    selectionColor: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.35)
                    selectedTextColor: Theme.text
                    font.family: Theme.fontMono
                    font.pixelSize: 12
                    wrapMode: TextEdit.NoWrap
                    text: root.customSource
                }
            }
        }

        Text {
            visible: root.customWarnings.length > 0
            Layout.fillWidth: true
            text: root.customWarnings.join("\n")
            color: Theme.warn
            font.family: Theme.fontMono
            font.pixelSize: 10
            wrapMode: Text.Wrap
        }
    }

    // 5. Export Folder Status Modal (picker always invoked via portal)
    UI.Modal {
        open: root.exportOpen
        title: "Export Module Folder"
        subtitle: "Writes a clean standalone module folder (no Pailabs markers)."
        cardWidth: 440
        cancelText: "Close"
        confirmText: "Choose Folder"
        onClosed: root.exportOpen = false
        onConfirmed: root.openExport()

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 36
            radius: Theme.radiusControl
            color: Theme.pillBg
            border.width: 1
            border.color: Theme.borderSubtle

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                spacing: 6

                SvgIcon { sourceName: "folder"; iconSize: 14; color: Theme.textMuted }
                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    elide: Text.ElideMiddle
                    text: root.exportDest !== "" ? root.exportDest : "No folder selected"
                    color: root.exportDest !== "" ? Theme.text : Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: 12
                }
            }
        }

        RowLayout {
            visible: root.exportResultDir !== ""
            Layout.fillWidth: true
            spacing: 8
            Text {
                Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideMiddle
                text: "Exported: " + root.exportResultDir
                color: Theme.ok
                font.family: Theme.fontSans
                font.pixelSize: 11
            }
            UI.Button {
                variant: "secondary"
                text: "Open"
                iconName: "external-link"
                fixedHeight: 28
                onClicked: if (root.api) root.api.openFiles(root.exportResultDir)
            }
        }
    }

    // 6. Unsaved Changes Exit Confirmation Modal
    UI.Modal {
        id: unsavedCloseModal
        open: root.unsavedCloseOpen
        title: "Unsaved Changes"
        subtitle: "You have unsaved changes in \"" + ((root.service && root.service.activeProject && root.service.activeProject.meta && root.service.activeProject.meta.name) ? root.service.activeProject.meta.name : "this project") + "\". Save before closing the Room?"
        cardWidth: 420
        onClosed: root.unsavedCloseOpen = false

        footer: RowLayout {
            width: parent.width
            spacing: Theme.controlSpacing

            UI.Button {
                variant: "danger"
                text: "Discard"
                enabled: Boolean(!root.service || !root.service.busy)
                onClicked: root.discardAndClose()
            }

            Item { Layout.fillWidth: true }

            UI.Button {
                variant: "secondary"
                text: "Cancel"
                enabled: Boolean(!root.service || !root.service.busy)
                onClicked: root.unsavedCloseOpen = false
            }

            UI.Button {
                variant: "primary"
                text: (root.service && root.service.busy) ? "Saving..." : "Save & Exit"
                active: true
                enabled: Boolean(!root.service || !root.service.busy)
                onClicked: root.saveAndClose()
            }
        }
    }
}
