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
    property bool customOpen: false
    property bool importOpen: false
    property bool exportOpen: false

    readonly property bool anyOpen: settingsOpen || stateOpen || pageOpen || customOpen || importOpen || exportOpen

    function closeAll() {
        settingsOpen = false;
        stateOpen = false;
        pageOpen = false;
        customOpen = false;
        importOpen = false;
        exportOpen = false;
    }

    // --- App Settings state ---
    property string cfgName: ""
    property string cfgVersion: "1.0.0"
    property string cfgDesc: ""
    property string cfgCategory: "Utilities"
    property string cfgIcon: "layers"
    property string cfgBackendDir: ""
    property bool cfgSharedSidebar: false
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
        cfgAttachable = Boolean(!p.island || p.island.attachable !== false);
        cfgDetachable = Boolean(!p.island || p.island.detachable !== false);
        cfgPrefW = Number((p.island && p.island.preferredWidth) || 920);
        cfgPrefH = Number((p.island && p.island.preferredHeight) || 626);
        settingsOpen = true;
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
            p.layout.sidebarTitle = p.meta.name;
            if (!p.island) p.island = {};
            p.island.attachable = root.cfgAttachable;
            p.island.detachable = root.cfgDetachable;
            p.island.preferredWidth = root.cfgPrefW;
            p.island.preferredHeight = root.cfgPrefH;
        }, true);
        settingsOpen = false;
    }

    // --- State Editor ---
    property string newStateKey: ""
    property string newStateType: "string"
    property string newStateDefault: ""
    property bool newStatePersist: false

    function openState() {
        newStateKey = "";
        newStateType = "string";
        newStateDefault = "";
        newStatePersist = false;
        stateOpen = true;
    }

    function addStateVar() {
        const k = newStateKey.trim();
        if (!k || !service) return;
        let defVal = newStateDefault;
        if (newStateType === "bool") defVal = newStateDefault.toLowerCase() === "true";
        else if (newStateType === "int") defVal = parseInt(newStateDefault, 10) || 0;
        else if (newStateType === "real") defVal = parseFloat(newStateDefault) || 0;
        service.mutateActiveProject(function(p) {
            if (!Array.isArray(p.state)) p.state = [];
            p.state = p.state.filter(function(it) { return it.key !== k; });
            p.state.push({ key: k, type: root.newStateType, defaultValue: defVal, persist: root.newStatePersist });
        }, true);
        newStateKey = "";
        newStateDefault = "";
    }

    // --- Page Manager ---
    property string newPageTitle: ""
    property string newPageKind: "screen"
    property string newPageIcon: "layout"

    function openNewPage() {
        newPageTitle = "";
        newPageKind = "screen";
        newPageIcon = "layout";
        pageOpen = true;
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
                modalWidth: 420,
                modalCancelText: "Close",
                modalConfirmText: "",
                root: Schema.createNode("column", { name: t + " Root" })
            });
        }, true);
        service.selectPage(pid);
        pageOpen = false;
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
                root.customOpen = false;
            } else {
                root.customError = (res && res.error) ? res.error : "Could not save component";
                customModal.shake();
            }
        });
    }

    // --- Import Custom QML ---
    property string importPath: ""
    property string importError: ""

    function openImport() {
        importPath = "";
        importError = "";
        importOpen = true;
    }

    function submitImport() {
        if (!service || !importPath.trim()) {
            importError = "Enter a valid .qml file path";
            importModal.shake();
            return;
        }
        service.importCustomQml(importPath.trim(), function(ok, res) {
            if (ok) {
                if (root.api) root.api.notifyStatus("Imported " + res.name);
                root.importOpen = false;
            } else {
                root.importError = (res && res.error) ? res.error : "Import failed";
                importModal.shake();
            }
        });
    }

    // --- Export Folder ---
    property string exportDest: (Quickshell.env("HOME") || "/tmp") + "/Desktop"
    property string exportResultDir: ""

    function openExport() {
        exportResultDir = "";
        exportOpen = true;
    }

    function submitExport() {
        if (!service || !exportDest.trim()) return;
        service.exportProject(exportDest.trim(), function(ok, res) {
            if (ok && res && res.targetDir) {
                root.exportResultDir = res.targetDir;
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
        UI.InputField {
            Layout.fillWidth: true
            surface: "pill"
            iconName: "folder"
            fontFamily: Theme.fontMono
            placeholder: "Backend source folder (copied verbatim to backend/)"
            text: root.cfgBackendDir
            onTextChanged: root.cfgBackendDir = text
        }
        RowLayout {
            Layout.fillWidth: true
            Text { Layout.fillWidth: true; text: "Shared Sidebar layout"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 12 }
            UI.Toggle { checked: root.cfgSharedSidebar; onToggled: (v) => root.cfgSharedSidebar = v }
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

    // 2. App State Modal
    UI.Modal {
        open: root.stateOpen
        title: "App State"
        subtitle: "Shared key-value state bound to UI controls and CLI actions."
        cardWidth: 480
        cancelText: "Done"
        confirmText: ""
        onClosed: root.stateOpen = false

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6

            Repeater {
                model: (root.service && root.service.activeProject && Array.isArray(root.service.activeProject.state))
                    ? root.service.activeProject.state : []
                delegate: Rectangle {
                    required property var modelData
                    Layout.fillWidth: true
                    height: 36
                    radius: Theme.radiusControl
                    color: Theme.pillBg
                    border.width: 1
                    border.color: Theme.borderSubtle

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 6
                        spacing: 8
                        Text {
                            Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideRight
                            text: modelData.key + " : " + (modelData.type || "string") + " = " + String(modelData.defaultValue)
                            color: Theme.text
                            font.family: Theme.fontMono
                            font.pixelSize: 11
                        }
                        Text {
                            visible: Boolean(modelData.persist)
                            text: "saved"
                            color: Theme.textMuted
                            font.family: Theme.fontMono
                            font.pixelSize: 10
                        }
                        UI.Button {
                            variant: "subtle"; iconName: "trash"; fixedWidth: 26; fixedHeight: 26; horizontalPadding: 0
                            onClicked: {
                                root.service.mutateActiveProject(function(p) {
                                    p.state = (p.state || []).filter(function(it) { return it.key !== modelData.key; });
                                }, true);
                            }
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                UI.InputField { Layout.fillWidth: true; surface: "pill"; fontFamily: Theme.fontMono; placeholder: "keyName"; text: root.newStateKey; onTextChanged: root.newStateKey = text }
                UI.Dropdown {
                    Layout.preferredWidth: 96
                    options: ["string", "int", "real", "bool"]
                    currentValue: root.newStateType
                    menuHost: root.menuHost
                    onSelected: (v) => { root.newStateType = String(v); }
                }
                UI.InputField { Layout.preferredWidth: 104; surface: "pill"; fontFamily: Theme.fontMono; placeholder: "default"; text: root.newStateDefault; onTextChanged: root.newStateDefault = text }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                UI.Checkbox { checked: root.newStatePersist; onToggled: (v) => root.newStatePersist = v }
                Text { Layout.fillWidth: true; text: "Persist via ModuleApi config"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 11 }
                UI.Button { variant: "primary"; text: "Add Key"; iconName: "plus"; fixedHeight: 28; onClicked: root.addStateVar() }
            }
        }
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

    // 5. Import Custom QML Modal
    UI.Modal {
        id: importModal
        open: root.importOpen
        title: "Import Custom QML"
        subtitle: "Copies a .qml file into this project's custom components folder."
        cardWidth: 440
        cancelText: "Cancel"
        confirmText: "Import"
        errorText: root.importError
        onClosed: root.importOpen = false
        onConfirmed: root.submitImport()

        UI.InputField {
            Layout.fillWidth: true
            surface: "pill"
            iconName: "file-plus"
            fontFamily: Theme.fontMono
            placeholder: "/path/to/MyComponent.qml"
            text: root.importPath
            onTextChanged: root.importPath = text
            onAccepted: root.submitImport()
        }
    }

    // 6. Export Folder Modal
    UI.Modal {
        open: root.exportOpen
        title: "Export Module Folder"
        subtitle: "Writes a clean standalone module folder (no Pailabs markers)."
        cardWidth: 440
        cancelText: "Close"
        confirmText: "Export"
        onClosed: root.exportOpen = false
        onConfirmed: root.submitExport()

        UI.InputField {
            Layout.fillWidth: true
            surface: "pill"
            iconName: "folder"
            fontFamily: Theme.fontMono
            placeholder: "/path/to/output-parent-dir"
            text: root.exportDest
            onTextChanged: root.exportDest = text
        }

        RowLayout {
            visible: root.exportResultDir !== ""
            Layout.fillWidth: true
            spacing: 8
            Text {
                Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideMiddle
                text: "Exported: " + root.exportResultDir
                color: Theme.ok
                font.family: Theme.fontMono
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
}
