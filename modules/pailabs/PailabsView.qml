import QtQuick
import QtQuick.Layouts
import qs
import qs.components
import qs.components.common
import qs.components.ui as UI
import "PailabsSchema.js" as Schema

FocusScope {
    id: root

    required property var shellState
    required property var api
    required property var moduleService
    required property string moduleDir

    implicitWidth: 920
    implicitHeight: 626

    readonly property string section: moduleService ? moduleService.centralSection : "projects"
    property string searchQuery: ""

    // New Project Modal state
    property bool newModalOpen: false
    property string newName: ""
    property string newId: ""
    property bool newIdTouched: false
    property string newTemplate: "cli-tool"
    property string newIcon: "terminal"
    property string newBackendDir: ""
    property string newError: ""

    readonly property var allProjects: {
        if (moduleService) void moduleService.revision;
        return (moduleService && Array.isArray(moduleService.projects)) ? moduleService.projects : [];
    }

    readonly property var filteredProjects: {
        const q = searchQuery.trim().toLowerCase();
        return allProjects.filter(function(p) {
            if (!p) return false;
            if (q === "") return true;
            const hay = (String(p.name || "") + " " + String(p.id || "") + " " + String(p.category || "")).toLowerCase();
            return hay.indexOf(q) !== -1;
        });
    }

    readonly property var testBuilds: {
        if (moduleService) void moduleService.revision;
        return (moduleService && Array.isArray(moduleService.testBuilds)) ? moduleService.testBuilds : [];
    }

    readonly property var iconOptions: Schema.ICON_CHOICES.map(function(n) {
        return { value: n, label: n, iconName: n };
    })

    function openNewProjectModal(templateId) {
        newName = "";
        newId = "";
        newIdTouched = false;
        newTemplate = templateId || "cli-tool";
        newIcon = templateId === "settings" ? "settings" : (templateId === "blank" ? "layers" : "terminal");
        newBackendDir = "";
        newError = "";
        newModalOpen = true;
        Qt.callLater(function() { nameField.forceFocus(); });
    }

    function submitNewProject() {
        const cleanName = newName.trim();
        const cleanId = Schema.slugifyId(newId || cleanName);
        if (!cleanName) {
            newError = "Project name is required";
            newProjectModal.shake();
            return;
        }
        if (!cleanId) {
            newError = "Use lowercase letters, digits, '-' or '_'";
            newProjectModal.shake();
            return;
        }
        if (!moduleService) return;
        newError = "";
        moduleService.createProject(cleanId, cleanName, newTemplate, newIcon, newBackendDir, true, function(ok, res) {
            if (ok) {
                root.newModalOpen = false;
            } else {
                root.newError = (res && res.error) ? String(res.error) : "Could not create project";
                newProjectModal.shake();
            }
        });
    }

    function requestDeleteProject(proj) {
        if (!moduleService || !api || !proj) return;
        api.confirm({
            title: "Delete Project",
            body: "Remove '" + (proj.name || proj.id) + "' and its draft files from Pailabs?",
            confirmText: "Delete",
            cancelText: "Cancel",
            danger: true,
            onConfirm: function() {
                moduleService.deleteProject(proj.id);
            }
        });
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        UI.Sidebar {
            compact: true
            currentKey: root.section
            navItems: [
                { key: "projects", label: "All Projects", badge: String(root.allProjects.length) },
                { key: "templates", label: "Templates" },
                { key: "builds", label: "Test Builds", badge: root.testBuilds.length > 0 ? String(root.testBuilds.length) : "" },
                { key: "settings", label: "Settings" }
            ]
            onItemClicked: (it) => {
                if (root.moduleService && it && it.key) {
                    root.moduleService.centralSection = it.key;
                    contentScroll.contentY = 0;
                }
            }

            header: RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Rectangle {
                    width: 32
                    height: 32
                    radius: Theme.radiusControl
                    color: Theme.surfaceRaised
                    border.width: 1
                    border.color: Theme.borderSubtle
                    SvgIcon {
                        anchors.centerIn: parent
                        sourceName: "flask"
                        iconSize: 16
                        color: Theme.text
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 1

                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: "Pailabs"
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: 14
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: "Module Studio • v0.1"
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        elide: Text.ElideRight
                    }
                }
            }

            footer: UI.Button {
                fillWidth: true
                variant: "primary"
                text: "New Project"
                iconName: "plus"
                onClicked: root.openNewProjectModal("cli-tool")
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: Theme.surfaceBg
            clip: true

            Flickable {
                id: contentScroll
                anchors.fill: parent
                anchors.leftMargin: 22
                anchors.rightMargin: 20
                anchors.topMargin: 16
                anchors.bottomMargin: 16
                contentWidth: width
                contentHeight: pageCol.implicitHeight + 24
                boundsBehavior: Flickable.StopAtBounds

                ColumnLayout {
                    id: pageCol
                    width: parent.width
                    spacing: Theme.sectionSpacing

                    // Header row
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 2

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: root.section === "templates" ? "Templates"
                                    : (root.section === "builds" ? "Test Builds"
                                    : (root.section === "settings" ? "Settings" : "Projects"))
                                color: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: 20
                                font.weight: Font.Bold
                                elide: Text.ElideRight
                            }

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: root.section === "templates"
                                    ? "Start from a Paithosh-native layout skeleton"
                                    : (root.section === "builds"
                                        ? "Modules deployed locally by Pailabs for debugging"
                                        : (root.section === "settings"
                                            ? "Configure Pailabs workspace defaults and editor behavior"
                                            : "Design pure QML frontends and pair them with CLI backends"))
                                color: Theme.textSub
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                elide: Text.ElideRight
                            }
                        }

                        UI.Button {
                            variant: "subtle"
                            iconName: "refresh"
                            fixedWidth: 32
                            fixedHeight: 30
                            horizontalPadding: 0
                            onClicked: if (root.moduleService) root.moduleService.refreshProjects()
                        }

                        UI.Button {
                            visible: root.section === "projects"
                            variant: "primary"
                            text: "New Project"
                            iconName: "plus"
                            onClicked: root.openNewProjectModal("cli-tool")
                        }
                    }

                    // Compact experimental notice
                    Rectangle {
                        visible: root.section !== "settings" && (!root.moduleService || !root.moduleService.labsSettings || root.moduleService.labsSettings.showExperimentalBanner !== false)
                        Layout.fillWidth: true
                        implicitHeight: expRow.implicitHeight + 14
                        radius: Theme.radiusControl
                        color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.10)
                        border.width: 1
                        border.color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.35)

                        RowLayout {
                            id: expRow
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 8

                            SvgIcon {
                                sourceName: "alert-triangle"
                                iconSize: 14
                                color: Theme.warn
                            }

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: "Pailabs v0.1 (Experimental) — Under active development for testing purposes. Expect bugs or breaking changes."
                                color: Theme.textSub
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                                elide: Text.ElideRight
                            }
                        }
                    }

                    // --------------------------------------------------
                    // SECTION: ALL PROJECTS
                    // --------------------------------------------------
                    ColumnLayout {
                        visible: root.section === "projects"
                        Layout.fillWidth: true
                        spacing: Theme.sectionSpacing

                        UI.InputField {
                            Layout.fillWidth: true
                            iconName: "search"
                            placeholder: "Search projects"
                            text: root.searchQuery
                            onTextChanged: root.searchQuery = text
                        }

                        // Empty state
                        ColumnLayout {
                            visible: root.filteredProjects.length === 0
                            Layout.fillWidth: true
                            spacing: 12

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: emptyCol.implicitHeight + 36
                                radius: Theme.radiusCard
                                color: Theme.cardBg
                                border.width: 1
                                border.color: Theme.borderSubtle

                                ColumnLayout {
                                    id: emptyCol
                                    anchors.centerIn: parent
                                    width: Math.min(parent.width - 40, 420)
                                    spacing: 10

                                    SvgIcon {
                                        Layout.alignment: Qt.AlignHCenter
                                        sourceName: "flask"
                                        iconSize: 28
                                        color: Theme.textMuted
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        horizontalAlignment: Text.AlignHCenter
                                        text: root.searchQuery.trim() !== "" ? "No matching projects" : "No projects yet"
                                        color: Theme.text
                                        font.family: Theme.fontSans
                                        font.pixelSize: 15
                                        font.weight: Font.DemiBold
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        horizontalAlignment: Text.AlignHCenter
                                        text: root.searchQuery.trim() !== ""
                                            ? "Try a different search term."
                                            : "Create a project to open the Room builder and ship a Paithosh module."
                                        color: Theme.textSub
                                        font.family: Theme.fontSans
                                        font.pixelSize: 12
                                        wrapMode: Text.Wrap
                                    }
                                    RowLayout {
                                        visible: root.searchQuery.trim() === ""
                                        Layout.alignment: Qt.AlignHCenter
                                        spacing: 8
                                        UI.Button {
                                            variant: "primary"
                                            text: "Create CLI Tool"
                                            iconName: "terminal"
                                            onClicked: root.openNewProjectModal("cli-tool")
                                        }
                                        UI.Button {
                                            variant: "secondary"
                                            text: "Blank Canvas"
                                            onClicked: root.openNewProjectModal("blank")
                                        }
                                    }
                                }
                            }
                        }

                        // Project cards grid
                        GridLayout {
                            visible: root.filteredProjects.length > 0
                            Layout.fillWidth: true
                            columns: 2
                            columnSpacing: Theme.gridGap
                            rowSpacing: Theme.gridGap

                            Repeater {
                                model: root.filteredProjects

                                delegate: Rectangle {
                                    id: projCard
                                    required property var modelData
                                    Layout.fillWidth: true
                                    implicitHeight: cardInner.implicitHeight + 24
                                    radius: Theme.radiusCard
                                    color: cardHover.containsMouse ? Theme.cardHover : Theme.cardBg
                                    border.width: 1
                                    border.color: cardHover.containsMouse
                                        ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42)
                                        : Theme.borderSubtle
                                    clip: true

                                    Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                                    Behavior on border.color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }

                                    HoverHandler { id: cardHover }

                                    ColumnLayout {
                                        id: cardInner
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.margins: 12
                                        spacing: 10

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 10

                                            Rectangle {
                                                width: 34
                                                height: 34
                                                radius: Theme.radiusControl
                                                color: Theme.surfaceRaised
                                                border.width: 1
                                                border.color: Theme.borderSubtle
                                                SvgIcon {
                                                    anchors.centerIn: parent
                                                    sourceName: projCard.modelData.icon || "layers"
                                                    iconSize: 16
                                                    color: Theme.text
                                                }
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                spacing: 2

                                                Text {
                                                    Layout.fillWidth: true
                                                    Layout.minimumWidth: 0
                                                    text: projCard.modelData.name || projCard.modelData.id
                                                    color: Theme.text
                                                    font.family: Theme.fontSans
                                                    font.pixelSize: 13
                                                    font.weight: Font.DemiBold
                                                    elide: Text.ElideRight
                                                }
                                                Text {
                                                    Layout.fillWidth: true
                                                    Layout.minimumWidth: 0
                                                    text: (projCard.modelData.id || "") + " • v" + (projCard.modelData.version || "1.0.0") + " • " + (projCard.modelData.pageCount || 1) + "p"
                                                    color: Theme.textMuted
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 10
                                                    elide: Text.ElideRight
                                                }
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 6

                                            UI.Button {
                                                variant: "primary"
                                                text: "Open Room"
                                                iconName: "layout"
                                                fixedHeight: 28
                                                fontSize: 11
                                                onClicked: if (root.moduleService) root.moduleService.openProjectInRoom(projCard.modelData.id)
                                            }

                                            UI.Button {
                                                visible: Boolean(projCard.modelData.hasTestBuild)
                                                variant: "secondary"
                                                text: "Launch"
                                                iconName: "play"
                                                fixedHeight: 28
                                                fontSize: 11
                                                onClicked: if (root.api) root.api.openModule(projCard.modelData.id)
                                            }

                                            Item { Layout.fillWidth: true }

                                            UI.Button {
                                                variant: "subtle"
                                                iconName: "copy"
                                                fixedWidth: 28
                                                fixedHeight: 28
                                                horizontalPadding: 0
                                                onClicked: {
                                                    if (!root.moduleService) return;
                                                    const newId = Schema.slugifyId(projCard.modelData.id + "-copy-" + Math.floor(Math.random() * 90 + 10));
                                                    root.moduleService.duplicateProject(projCard.modelData.id, newId, (projCard.modelData.name || projCard.modelData.id) + " Copy");
                                                }
                                            }

                                            UI.Button {
                                                variant: "subtle"
                                                iconName: "trash"
                                                fixedWidth: 28
                                                fixedHeight: 28
                                                horizontalPadding: 0
                                                onClicked: root.requestDeleteProject(projCard.modelData)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // --------------------------------------------------
                    // SECTION: TEMPLATES
                    // --------------------------------------------------
                    ColumnLayout {
                        visible: root.section === "templates"
                        Layout.fillWidth: true
                        spacing: Theme.sectionSpacing

                        UI.SectionLabel { text: "Starter skeletons" }

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 3
                            columnSpacing: Theme.gridGap
                            rowSpacing: Theme.gridGap

                            UI.LargeButton {
                                iconName: "layers"
                                title: "Blank Canvas"
                                subtitle: "Minimal single screen"
                                cardHeight: 86
                                onClicked: root.openNewProjectModal("blank")
                            }

                            UI.LargeButton {
                                iconName: "settings"
                                title: "Settings App"
                                subtitle: "Sidebar + SettingGroup"
                                cardHeight: 86
                                onClicked: root.openNewProjectModal("settings")
                            }

                            UI.LargeButton {
                                iconName: "terminal"
                                title: "CLI Tool"
                                subtitle: "Input + Run + Output"
                                cardHeight: 86
                                onClicked: root.openNewProjectModal("cli-tool")
                            }
                        }
                    }

                    // --------------------------------------------------
                    // SECTION: TEST BUILDS
                    // --------------------------------------------------
                    ColumnLayout {
                        visible: root.section === "builds"
                        Layout.fillWidth: true
                        spacing: Theme.sectionSpacing

                        Rectangle {
                            visible: root.testBuilds.length === 0
                            Layout.fillWidth: true
                            implicitHeight: 96
                            radius: Theme.radiusCard
                            color: Theme.cardBg
                            border.width: 1
                            border.color: Theme.borderSubtle

                            Text {
                                anchors.centerIn: parent
                                text: "No Pailabs test builds installed"
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                            }
                        }

                        UI.SettingGroup {
                            visible: root.testBuilds.length > 0

                            Repeater {
                                model: root.testBuilds

                                delegate: UI.SettingRow {
                                    required property var modelData
                                    required property int index
                                    showDivider: index > 0
                                    iconName: modelData.icon || "packages"
                                    title: modelData.name || modelData.appId
                                    subtitle: (modelData.appId || "") + " • v" + (modelData.version || "1.0.0")
                                    monoSubtitle: true

                                    UI.Button {
                                        variant: "secondary"
                                        text: "Launch"
                                        iconName: "play"
                                        fixedHeight: 28
                                        onClicked: if (root.api) root.api.openModule(modelData.appId)
                                    }

                                    UI.Button {
                                        variant: "danger"
                                        text: "Remove"
                                        iconName: "trash"
                                        fixedHeight: 28
                                        onClicked: if (root.moduleService) root.moduleService.uninstallTestBuild(modelData.appId)
                                    }
                                }
                            }
                        }
                    }

                    // --------------------------------------------------
                    // SECTION: SETTINGS
                    // --------------------------------------------------
                    ColumnLayout {
                        visible: root.section === "settings"
                        Layout.fillWidth: true
                        spacing: Theme.sectionSpacing

                        Text {
                            text: "Editor"
                            color: Theme.textSub
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                        }

                        UI.SettingGroup {

                            UI.SettingRow {
                                iconName: "layers"
                                title: "Default Viewport"
                                subtitle: "Initial simulated frame size when opening Room"

                                UI.Dropdown {
                                    Layout.preferredWidth: 140
                                    options: [
                                        { value: "island", label: "Island" },
                                        { value: "detached", label: "Detached" },
                                        { value: "compact", label: "Compact" }
                                    ]
                                    currentValue: (root.moduleService && root.moduleService.labsSettings) ? root.moduleService.labsSettings.defaultViewport : "island"
                                    onSelected: (v) => { if (root.moduleService) root.moduleService.updateLabsSetting("defaultViewport", String(v)); }
                                }
                            }

                            UI.SettingRow {
                                showDivider: true
                                iconName: "search"
                                title: "Zoom Step"
                                subtitle: "Step size for Ctrl + scroll wheel and zoom shortcuts"

                                UI.Dropdown {
                                    Layout.preferredWidth: 110
                                    options: [
                                        { value: 0.05, label: "5%" },
                                        { value: 0.1, label: "10%" },
                                        { value: 0.15, label: "15%" },
                                        { value: 0.2, label: "20%" }
                                    ]
                                    currentValue: (root.moduleService && root.moduleService.labsSettings) ? Number(root.moduleService.labsSettings.zoomStep || 0.1) : 0.1
                                    onSelected: (v) => { if (root.moduleService) root.moduleService.updateLabsSetting("zoomStep", Number(v)); }
                                }
                            }

                            UI.SettingRow {
                                showDivider: true
                                iconName: "alert-triangle"
                                title: "Show Room Disclaimer"
                                subtitle: "Display experimental warning modal when entering a project"

                                UI.Toggle {
                                    checked: !root.moduleService || !root.moduleService.labsSettings || root.moduleService.labsSettings.showRoomDisclaimer !== false
                                    onToggled: (v) => { if (root.moduleService) root.moduleService.updateLabsSetting("showRoomDisclaimer", v); }
                                }
                            }

                            UI.SettingRow {
                                showDivider: true
                                iconName: "info"
                                title: "Show Central Notice"
                                subtitle: "Display compact experimental banner on Central pages"

                                UI.Toggle {
                                    checked: !root.moduleService || !root.moduleService.labsSettings || root.moduleService.labsSettings.showExperimentalBanner !== false
                                    onToggled: (v) => { if (root.moduleService) root.moduleService.updateLabsSetting("showExperimentalBanner", v); }
                                }
                            }

                            UI.SettingRow {
                                showDivider: true
                                iconName: "media-vol-high"
                                title: "Editor Sound Effects"
                                subtitle: "Play tactile SFX when dragging, dropping, and assembling frames"

                                UI.Toggle {
                                    checked: !root.moduleService || !root.moduleService.labsSettings || root.moduleService.labsSettings.sfxEnabled !== false
                                    onToggled: (v) => {
                                        if (!root.moduleService) return;
                                        root.moduleService.updateLabsSetting("sfxEnabled", v);
                                        if (v) root.moduleService.playLabsSfx("ui-toggle-on", 0.56);
                                    }
                                }
                            }
                        }

                        Text {
                            text: "Export"
                            color: Theme.textSub
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                        }

                        UI.SettingGroup {

                            UI.SettingRow {
                                iconName: "folder"
                                title: "Default Export Folder"
                                subtitle: (root.moduleService && root.moduleService.labsSettings && root.moduleService.labsSettings.defaultExportDir)
                                    ? root.moduleService.labsSettings.defaultExportDir
                                    : "Not set"
                                monoSubtitle: true

                                UI.Button {
                                    variant: "secondary"
                                    text: "Browse"
                                    fixedHeight: 28
                                    onClicked: {
                                        if (!root.moduleService) return;
                                        const cur = (root.moduleService.labsSettings && root.moduleService.labsSettings.defaultExportDir) || "";
                                        root.moduleService.pickFolder("Default Export Folder", cur, function(res) {
                                            if (res && res.ok && !res.cancelled && res.path) {
                                                root.moduleService.updateLabsSetting("defaultExportDir", res.path);
                                            } else if ((!res || !res.ok) && root.api) {
                                                root.api.notifyStatus((res && res.error) ? res.error : "Folder picker unavailable");
                                            }
                                        });
                                    }
                                }
                            }

                            UI.SettingRow {
                                showDivider: true
                                iconName: "external-link"
                                title: "Open Folder After Export"
                                subtitle: "Launch file manager when module export succeeds"

                                UI.Toggle {
                                    checked: !root.moduleService || !root.moduleService.labsSettings || root.moduleService.labsSettings.autoOpenExportDir !== false
                                    onToggled: (v) => { if (root.moduleService) root.moduleService.updateLabsSetting("autoOpenExportDir", v); }
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Item { Layout.fillWidth: true }
                            UI.Button {
                                variant: "secondary"
                                text: "Reset Defaults"
                                iconName: "refresh"
                                fixedHeight: 30
                                onClicked: if (root.moduleService) root.moduleService.resetLabsSettings()
                            }
                        }
                    }
                }
            }
        }
    }

    // Root-hoisted New Project Modal
    UI.Modal {
        id: newProjectModal
        open: root.newModalOpen
        title: "New Project"
        subtitle: "Draft saves under appconfig/pailabs before you build."
        cardWidth: 420
        cancelText: "Cancel"
        confirmText: "Create & Open Room"
        errorText: root.newError
        onClosed: root.newModalOpen = false
        onConfirmed: root.submitNewProject()

        UI.InputField {
            id: nameField
            Layout.fillWidth: true
            surface: "pill"
            placeholder: "Project name"
            text: root.newName
            onTextChanged: {
                root.newName = text;
                if (!root.newIdTouched) root.newId = Schema.slugifyId(text);
            }
            onAccepted: root.submitNewProject()
        }

        UI.InputField {
            Layout.fillWidth: true
            surface: "pill"
            placeholder: "module-id"
            fontFamily: Theme.fontMono
            text: root.newId
            onTextChanged: {
                if (inputFocused) root.newIdTouched = true;
                root.newId = text;
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            UI.Dropdown {
                Layout.fillWidth: true
                options: [
                    { value: "cli-tool", label: "CLI Tool", iconName: "terminal" },
                    { value: "settings", label: "Settings App", iconName: "settings" },
                    { value: "blank", label: "Blank Canvas", iconName: "layers" }
                ]
                currentValue: root.newTemplate
                onSelected: (val) => { root.newTemplate = String(val); }
            }

            UI.Dropdown {
                Layout.preferredWidth: 138
                options: root.iconOptions
                currentValue: root.newIcon
                onSelected: (val) => { root.newIcon = String(val); }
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
                    text: root.newBackendDir !== "" ? root.newBackendDir : "No backend folder (optional)"
                    color: root.newBackendDir !== "" ? Theme.text : Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: 12
                }
                UI.Button {
                    visible: root.newBackendDir !== ""
                    variant: "subtle"
                    iconName: "close"
                    fixedWidth: 26
                    fixedHeight: 26
                    horizontalPadding: 0
                    onClicked: root.newBackendDir = ""
                }
                UI.Button {
                    variant: "secondary"
                    text: "Browse"
                    fixedHeight: 28
                    onClicked: {
                        if (!root.moduleService) return;
                        root.moduleService.pickFolder("Select Backend Folder", root.newBackendDir, function(res) {
                            if (res && res.ok && !res.cancelled && res.path) {
                                root.newBackendDir = res.path;
                            } else if ((!res || !res.ok) && root.api) {
                                root.api.notifyStatus((res && res.error) ? res.error : "Folder picker unavailable");
                            }
                        });
                    }
                }
            }
        }
    }
}
