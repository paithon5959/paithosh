import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.components
import qs.components.common
import qs.components.ui as UI
import "PailabsSchema.js" as Schema

// Non-attachable standalone FloatingWindow for designing Pailabs apps.
// Intentionally has NO Attach button and NO dragAttachPollTimer.
FloatingWindow {
    id: win

    required property var service
    required property var api
    required property string moduleDir

    readonly property var project: {
        if (service) void service.treeRevision;
        return service ? service.activeProject : null;
    }
    readonly property string projectName: (project && project.meta && project.meta.name) ? project.meta.name : "Pailabs"
    readonly property bool isPreview: Boolean(service && service.canvasMode === "preview")
    readonly property var vpSpec: Schema.VIEWPORTS[service ? service.viewportPreset : "island"] || Schema.VIEWPORTS.island

    readonly property var pageOptions: {
        if (service) void service.treeRevision;
        const ps = (project && Array.isArray(project.pages)) ? project.pages : [];
        return ps.map(function(p) {
            return { value: p.id, label: p.title || p.id, iconName: p.kind === "modal" ? "square-rounded" : (p.icon || "layout") };
        });
    }

    readonly property var displayedPage: {
        if (service) void service.treeRevision;
        if (!project || !Array.isArray(project.pages)) return null;
        const wantId = isPreview ? service.previewPageId : service.selectedPageId;
        for (let i = 0; i < project.pages.length; ++i) {
            if (project.pages[i] && project.pages[i].id === wantId) return project.pages[i];
        }
        return project.pages.length > 0 ? project.pages[0] : null;
    }

    readonly property bool isDesigningModal: {
        if (service) void service.propRevision;
        return Boolean(!isPreview && displayedPage && displayedPage.kind === "modal");
    }

    readonly property var previewModalPage: {
        if (!isPreview || !service || !service.previewModalId || !project || !Array.isArray(project.pages)) return null;
        for (let i = 0; i < project.pages.length; ++i) {
            if (project.pages[i] && project.pages[i].id === service.previewModalId) return project.pages[i];
        }
        return null;
    }

    title: "Pailabs Room — " + projectName
    visible: Boolean(service && service.roomOpen)
    implicitWidth: 1360
    implicitHeight: 840
    minimumSize: Qt.size(1024, 640)
    color: "transparent"

    property bool disclaimerOpen: true
    property string _lastDisclaimerProjId: ""

    function requestCloseRoom() {
        if (!service) return;
        if (service.dirty) modals.openUnsavedClose();
        else service.closeRoom();
    }

    function syncActiveCanvasFlickable() {
        if (!service) return;
        service.registerCanvasFlickable(isDesigningModal ? modalCanvasFlick : canvasFlick);
    }

    onIsDesigningModalChanged: syncActiveCanvasFlickable()
    Component.onCompleted: syncActiveCanvasFlickable()

    onVisibleChanged: {
        if (!visible && service && service.roomOpen) {
            service.closeRoom();
        } else if (visible) {
            const showDisc = !service || !service.labsSettings || service.labsSettings.showRoomDisclaimer !== false;
            disclaimerOpen = showDisc;
            _lastDisclaimerProjId = service ? service.activeProjectId : "";
            syncActiveCanvasFlickable();
        }
    }

    Connections {
        target: win.service
        function onActiveProjectIdChanged() {
            const pid = win.service ? win.service.activeProjectId : "";
            if (pid && pid !== win._lastDisclaimerProjId) {
                win._lastDisclaimerProjId = pid;
                const showDisc = !win.service || !win.service.labsSettings || win.service.labsSettings.showRoomDisclaimer !== false;
                win.disclaimerOpen = showDisc;
            }
        }
    }

    AdaptiveClipRect {
        id: roomContentRoot
        anchors.fill: parent
        radius: 14
        color: Theme.surfaceBg
        border.width: 1
        border.color: Theme.borderSubtle

        ThemeGradientFill {
            anchors.fill: parent
            anchors.margins: 1
            enabled: Theme.effectiveSurfaceGradient
            color1: Theme.surfaceBg
            colorMid: Theme.surfaceBgMid
            color2: Theme.surfaceBg2
            cornerRadius: 13
        }

        FocusScope {
            id: keyScope
            anchors.fill: parent
            focus: true

            Keys.onPressed: (event) => {
                const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
                const shift = (event.modifiers & Qt.ShiftModifier) !== 0;
                const alt = (event.modifiers & Qt.AltModifier) !== 0;
                const focusItem = win.activeFocusItem;
                const typingInInput = Boolean(focusItem && (
                    focusItem.hasOwnProperty("cursorPosition") ||
                    focusItem.hasOwnProperty("inputMethodComposing")
                ));

                if (event.key === Qt.Key_Alt && win.service && win.service.dragging) {
                    win.service.setDragAltParent(true);
                }

                if (event.key === Qt.Key_Escape) {
                    if (win.disclaimerOpen) { event.accepted = true; return; }
                    if (nodeContextMenu.isOpen) { nodeContextMenu.close(); event.accepted = true; return; }
                    if (modals.anyOpen) { modals.closeAll(); event.accepted = true; return; }
                    if (win.service && win.service.dragging) { win.service.cancelDrag(); event.accepted = true; return; }
                    if (win.isPreview && win.service && win.service.previewModalId) { win.service.previewModalId = ""; event.accepted = true; return; }
                    if (!win.isPreview && win.service && win.service.drillScopeId) { win.service.exitDrillScope(); event.accepted = true; return; }
                    if (typingInInput) { keyScope.forceActiveFocus(); event.accepted = true; return; }
                }
                if (modals.anyOpen) return;

                // Always-on global editor shortcuts
                if (ctrl && event.key === Qt.Key_S) {
                    win.service.saveProject();
                    event.accepted = true;
                    return;
                }
                if (ctrl && event.key === Qt.Key_B) {
                    win.service.buildAndRun();
                    event.accepted = true;
                    return;
                }
                if (ctrl && (event.key === Qt.Key_Equal || event.key === Qt.Key_Plus)) {
                    if (win.service) win.service.zoomIn();
                    event.accepted = true;
                    return;
                }
                if (ctrl && event.key === Qt.Key_Minus) {
                    if (win.service) win.service.zoomOut();
                    event.accepted = true;
                    return;
                }
                if (ctrl && event.key === Qt.Key_0) {
                    if (win.service) win.service.resetZoom();
                    event.accepted = true;
                    return;
                }
                if (typingInInput) return;

                if (ctrl && event.key === Qt.Key_Z) {
                    if (shift) win.service.redo();
                    else win.service.undo();
                    event.accepted = true;
                } else if (ctrl && event.key === Qt.Key_Y) {
                    win.service.redo();
                    event.accepted = true;
                } else if (ctrl && event.key === Qt.Key_P) {
                    win.service.setCanvasMode(win.isPreview ? "design" : "preview");
                    event.accepted = true;
                } else if (!win.isPreview && ctrl && event.key === Qt.Key_D) {
                    win.service.duplicateSelectedNode();
                    event.accepted = true;
                } else if (!win.isPreview && ctrl && event.key === Qt.Key_C) {
                    win.service.copyNode();
                    event.accepted = true;
                } else if (!win.isPreview && ctrl && event.key === Qt.Key_X) {
                    win.service.cutNode();
                    event.accepted = true;
                } else if (!win.isPreview && ctrl && event.key === Qt.Key_V) {
                    win.service.pasteNode();
                    event.accepted = true;
                } else if (!win.isPreview && ctrl && shift && event.key === Qt.Key_H) {
                    win.service.toggleNodeHidden();
                    event.accepted = true;
                } else if (!win.isPreview && alt && event.key === Qt.Key_Up) {
                    win.service.moveSelectedSibling(-1);
                    event.accepted = true;
                } else if (!win.isPreview && alt && event.key === Qt.Key_Down) {
                    win.service.moveSelectedSibling(1);
                    event.accepted = true;
                } else if (!win.isPreview && (event.key === Qt.Key_Delete || event.key === Qt.Key_Backspace)) {
                    win.service.deleteSelectedNode();
                    event.accepted = true;
                }
            }

            Keys.onReleased: (event) => {
                if (event.key === Qt.Key_Alt && win.service) {
                    win.service.setDragAltParent(false);
                }
            }

            ColumnLayout {
                anchors.fill: parent
                spacing: 0

                // ----------------------------------------------------------
                // TOP TOOLBAR (48px, native move on empty space, NO Attach)
                // ----------------------------------------------------------
                Rectangle {
                    id: topToolbar
                    Layout.fillWidth: true
                    Layout.preferredHeight: 48
                    color: Theme.surfaceRaised
                    topLeftRadius: 13
                    topRightRadius: 13
                    clip: true

                    MouseArea {
                        anchors.fill: parent
                        onPressed: win.startSystemMove()
                    }

                    Rectangle {
                        anchors.bottom: parent.bottom
                        anchors.left: parent.left
                        anchors.right: parent.right
                        height: 1
                        color: Theme.borderSubtle
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 10
                        spacing: 8

                        // Left: Brand + Project + Page Selector
                        SvgIcon {
                            sourceName: "flask"
                            iconSize: 16
                            color: Theme.text
                        }

                        Text {
                            Layout.maximumWidth: 180
                            Layout.minimumWidth: 0
                            text: win.projectName + (win.service && win.service.dirty ? " *" : "")
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }

                        Rectangle { width: 1; height: 20; color: Theme.borderSubtle }

                        UI.Dropdown {
                            Layout.preferredWidth: 150
                            options: win.pageOptions
                            currentValue: win.service ? win.service.selectedPageId : ""
                            menuHost: keyScope
                            onSelected: (v) => { if (win.service) win.service.selectPage(String(v)); }
                        }

                        UI.Button {
                            variant: "subtle"
                            iconName: "plus"
                            fixedWidth: 28
                            fixedHeight: 28
                            horizontalPadding: 0
                            onClicked: modals.openNewPage()
                        }

                        UI.Button {
                            variant: "subtle"
                            iconName: "trash"
                            fixedWidth: 28
                            fixedHeight: 28
                            horizontalPadding: 0
                            enabled: win.pageOptions.length > 1
                            onClicked: modals.openDeletePage(win.displayedPage)
                        }

                        UI.Button {
                            readonly property bool isBottom: Boolean(win.displayedPage && win.displayedPage.sidebarPosition === "bottom")
                            visible: Boolean(win.project && win.project.layout && win.project.layout.sharedSidebar && win.displayedPage && (win.displayedPage.kind || "screen") === "screen")
                            variant: isBottom ? "secondary" : "subtle"
                            iconName: isBottom ? "arrow-up" : "arrow-down"
                            fixedWidth: 28
                            fixedHeight: 28
                            horizontalPadding: 0
                            onClicked: {
                                if (!win.service || !win.displayedPage) return;
                                const pid = win.displayedPage.id;
                                const nextPos = isBottom ? "top" : "bottom";
                                win.service.mutateActiveProject(function(p) {
                                    if (!Array.isArray(p.pages)) return;
                                    for (let i = 0; i < p.pages.length; ++i) {
                                        if (p.pages[i] && p.pages[i].id === pid) {
                                            p.pages[i].sidebarPosition = nextPos;
                                            break;
                                        }
                                    }
                                }, true);
                                win.service.playLabsSfx("ui-click", 0.52);
                            }
                        }

                        Item { Layout.fillWidth: true }

                        // Center: Viewport Presets + Design/Preview + Undo/Redo
                        Rectangle {
                            height: 30
                            radius: Theme.radiusControl
                            color: Theme.cardBg
                            border.width: 1
                            border.color: Theme.borderSubtle
                            implicitWidth: vpRow.implicitWidth + 4

                            RowLayout {
                                id: vpRow
                                anchors.fill: parent
                                anchors.margins: 2
                                spacing: 2

                                Repeater {
                                    model: [
                                        { id: "island", label: "Island" },
                                        { id: "detached", label: "Detached" },
                                        { id: "compact", label: "Compact" }
                                    ]
                                    delegate: Rectangle {
                                        required property var modelData
                                        readonly property bool active: Boolean(win.service && win.service.viewportPreset === modelData.id)
                                        implicitWidth: vpLbl.implicitWidth + 14
                                        Layout.fillHeight: true
                                        radius: Math.max(4, Theme.radiusControl - 2)
                                        color: active ? Theme.surfaceRaised : "transparent"
                                        Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                                        Text {
                                            id: vpLbl
                                            anchors.centerIn: parent
                                            text: modelData.label
                                            color: active ? Theme.text : Theme.textSub
                                            font.family: Theme.fontSans
                                            font.pixelSize: 11
                                        }
                                        MouseArea {
                                            anchors.fill: parent
                                            onClicked: {
                                                if (!win.service) return;
                                                win.service.viewportPreset = modelData.id;
                                                win.service.playLabsSfx("ui-click", 0.52);
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        UI.Button {
                            readonly property bool sbOn: Boolean(win.project && win.project.layout && win.project.layout.sharedSidebar)
                            variant: sbOn ? "secondary" : "subtle"
                            text: sbOn ? "Sidebar" : "No Sidebar"
                            iconName: "layout"
                            fixedHeight: 30
                            onClicked: {
                                if (!win.service) return;
                                const nextVal = !sbOn;
                                win.service.mutateActiveProject(function(p) {
                                    if (!p.layout) p.layout = {};
                                    p.layout.sharedSidebar = nextVal;
                                    if (!p.layout.sidebarTitle) p.layout.sidebarTitle = (p.meta && p.meta.name) || "App";
                                }, true);
                                win.service.playLabsSfx(nextVal ? "ui-toggle-on" : "ui-toggle-off", 0.58);
                            }
                        }

                        UI.Button {
                            variant: win.isPreview ? "primary" : "secondary"
                            text: win.isPreview ? "Preview" : "Design"
                            iconName: win.isPreview ? "eye" : "edit"
                            fixedHeight: 30
                            onClicked: {
                                if (!win.service) return;
                                const nextMode = win.isPreview ? "design" : "preview";
                                const curPage = win.displayedPage;
                                win.service.canvasMode = nextMode;
                                win.service.playLabsSfx(nextMode === "preview" ? "ui-toggle-on" : "ui-toggle-off", 0.62);
                                if (nextMode === "preview") {
                                    win.service.resetPreviewState();
                                    if (curPage && curPage.kind === "modal") {
                                        win.service.previewModalId = curPage.id;
                                    }
                                }
                            }
                        }

                        UI.Button {
                            variant: "subtle"
                            iconName: "undo"
                            fixedWidth: 28
                            fixedHeight: 28
                            horizontalPadding: 0
                            enabled: Boolean(win.service && win.service.canUndo)
                            onClicked: if (win.service) win.service.undo()
                        }

                        UI.Button {
                            variant: "subtle"
                            iconName: "refresh"
                            fixedWidth: 28
                            fixedHeight: 28
                            horizontalPadding: 0
                            enabled: Boolean(win.service && win.service.canRedo)
                            onClicked: if (win.service) win.service.redo()
                        }

                        Item { Layout.fillWidth: true }

                        // Right: State, Settings, Export, Run & Debug, Close
                        UI.Button {
                            variant: "secondary"
                            text: "State"
                            fixedHeight: 30
                            onClicked: modals.openState()
                        }
                        UI.Button {
                            variant: "secondary"
                            iconName: "settings"
                            fixedWidth: 30
                            fixedHeight: 30
                            horizontalPadding: 0
                            onClicked: modals.openSettings()
                        }
                        UI.Button {
                            variant: "secondary"
                            text: "Export"
                            iconName: "packages"
                            fixedHeight: 30
                            onClicked: {
                                if (!win.service) return;
                                win.service.playLabsSfx("ui-click", 0.55);
                                const startDir = (win.service.labsSettings && win.service.labsSettings.defaultExportDir)
                                    ? win.service.labsSettings.defaultExportDir
                                    : ((Quickshell.env("HOME") || "/tmp") + "/Desktop");
                                win.service.pickFolder("Export Module Folder", startDir, function(res) {
                                    if (!res || !res.ok) {
                                        if (win.api) win.api.notifyStatus((res && res.error) ? res.error : "Folder picker unavailable");
                                        return;
                                    }
                                    if (!res.cancelled && res.path) {
                                        win.service.exportProject(res.path, function(ok, expRes) {
                                            const autoOpen = !win.service || !win.service.labsSettings || win.service.labsSettings.autoOpenExportDir !== false;
                                            if (autoOpen && ok && expRes && expRes.targetDir && win.api) {
                                                win.api.openFiles(expRes.targetDir);
                                            }
                                        });
                                    }
                                });
                            }
                        }
                        UI.Button {
                            variant: "primary"
                            text: (win.service && win.service.busy) ? "Building..." : "Run & Debug"
                            iconName: "play"
                            fixedHeight: 30
                            enabled: Boolean(win.service && !win.service.busy)
                            onClicked: if (win.service) win.service.buildAndRun()
                        }
                        UI.Button {
                            variant: "subtle"
                            iconName: "close"
                            fixedWidth: 28
                            fixedHeight: 28
                            horizontalPadding: 0
                            onClicked: {
                                if (win.service) win.service.playLabsSfx("ui-click", 0.50);
                                win.requestCloseRoom();
                            }
                        }
                    }
                }

                // ----------------------------------------------------------
                // MAIN 3-PANE WORKSPACE
                // ----------------------------------------------------------
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 0

                    PaletteAndTreePanel {
                        service: win.service
                        dragRoot: roomContentRoot
                        onOpenCustomEditor: (cname) => modals.openCustomEditor(cname)
                        onOpenImportCustom: () => {
                            if (!win.service) return;
                            win.service.pickFile("Import Custom QML", Quickshell.env("HOME") || "/tmp", "*.qml", function(res) {
                                if (!res || !res.ok) {
                                    if (win.api) win.api.notifyStatus((res && res.error) ? res.error : "File picker unavailable");
                                    return;
                                }
                                if (!res.cancelled && res.path) {
                                    win.service.importCustomQml(res.path, function(ok, impRes) {
                                        if (win.api) {
                                            win.api.notifyStatus(ok
                                                ? ("Imported " + impRes.name)
                                                : ((impRes && impRes.error) ? impRes.error : "Import failed"));
                                        }
                                    });
                                }
                            });
                        }
                    }

                    // CENTER: Live Canvas Stage + Collapsible Build/Debug Drawer
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 0

                        Item {
                            id: canvasStage
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true

                            readonly property real availW: Math.max(320, width - 48)
                            readonly property real availH: Math.max(240, height - 48)
                            readonly property real fitScale: Math.min(1.0, Math.min(availW / win.vpSpec.width, availH / win.vpSpec.height))
                            readonly property real userZoom: win.service ? win.service.canvasZoom : 1.0
                            readonly property real effectiveScale: fitScale * userZoom

                            WheelHandler {
                                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                                acceptedModifiers: Qt.ControlModifier
                                onWheel: (event) => {
                                    if (!win.service) return;
                                    const oldZoom = win.service.canvasZoom;
                                    if (event.angleDelta.y > 0) win.service.zoomIn();
                                    else if (event.angleDelta.y < 0) win.service.zoomOut();
                                    else return;
                                    const newZoom = win.service.canvasZoom;
                                    if (newZoom !== oldZoom && oldZoom > 0) {
                                        const ratio = newZoom / oldZoom;
                                        const cx = canvasStage.width / 2 + win.service.canvasPanX;
                                        const cy = canvasStage.height / 2 + win.service.canvasPanY;
                                        const dx = event.x - cx;
                                        const dy = event.y - cy;
                                        win.service.canvasPanX = Math.round(win.service.canvasPanX + dx * (1 - ratio));
                                        win.service.canvasPanY = Math.round(win.service.canvasPanY + dy * (1 - ratio));
                                    }
                                    event.accepted = true;
                                }
                            }

                            DragHandler {
                                id: canvasPanHandler
                                target: null
                                acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                                acceptedModifiers: Qt.ControlModifier
                                grabPermissions: PointerHandler.CanTakeOverFromAnything
                                cursorShape: active ? Qt.ClosedHandCursor : Qt.ArrowCursor
                                property real startPanX: 0
                                property real startPanY: 0
                                onActiveChanged: {
                                    if (active && win.service) {
                                        startPanX = win.service.canvasPanX;
                                        startPanY = win.service.canvasPanY;
                                    }
                                }
                                onTranslationChanged: {
                                    if (active && win.service) {
                                        win.service.canvasPanX = Math.round(startPanX + translation.x);
                                        win.service.canvasPanY = Math.round(startPanY + translation.y);
                                    }
                                }
                            }

                            // Dimension & zoom readout controls
                            RowLayout {
                                anchors.top: parent.top
                                anchors.right: parent.right
                                anchors.margins: 10
                                spacing: 4
                                z: 5

                                Text {
                                    text: win.vpSpec.width + " × " + win.vpSpec.height
                                    color: Theme.textMuted
                                    font.family: Theme.fontMono
                                    font.pixelSize: 10
                                    Layout.rightMargin: 4
                                }
                                UI.Button {
                                    variant: "subtle"
                                    text: "-"
                                    fontSize: 11
                                    fixedWidth: 22
                                    fixedHeight: 22
                                    horizontalPadding: 0
                                    onClicked: if (win.service) win.service.zoomOut()
                                }
                                UI.Button {
                                    variant: "subtle"
                                    text: Math.round(canvasStage.effectiveScale * 100) + "%"
                                    fontSize: 10
                                    fixedHeight: 22
                                    horizontalPadding: 6
                                    onClicked: if (win.service) win.service.resetZoom()
                                }
                                UI.Button {
                                    variant: "subtle"
                                    text: "+"
                                    fontSize: 11
                                    fixedWidth: 22
                                    fixedHeight: 22
                                    horizontalPadding: 0
                                    onClicked: if (win.service) win.service.zoomIn()
                                }
                            }

                            // Simulated Paithosh App Frame
                            Rectangle {
                                id: appFrame
                                x: (canvasStage.width - width) / 2 + (win.service ? win.service.canvasPanX : 0)
                                y: (canvasStage.height - height) / 2 + (win.service ? win.service.canvasPanY : 0)
                                width: win.vpSpec.width
                                height: win.vpSpec.height
                                scale: canvasStage.effectiveScale
                                radius: 18
                                color: Theme.surfaceBg
                                border.width: 1
                                border.color: Theme.borderSubtle
                                clip: true

                                ColumnLayout {
                                    anchors.fill: parent
                                    spacing: 0

                                    // Simulated Chrome Header Strip
                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 34
                                        color: Theme.pillBg
                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 14
                                            anchors.rightMargin: 14
                                            spacing: 8
                                            SvgIcon {
                                                sourceName: (win.project && win.project.meta && win.project.meta.icon) ? win.project.meta.icon : "layers"
                                                iconSize: 13
                                                color: Theme.textSub
                                            }
                                            Text {
                                                Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideRight
                                                text: win.projectName
                                                color: Theme.textSub
                                                font.family: Theme.fontSans
                                                font.pixelSize: 11
                                            }
                                            Text {
                                                text: win.isPreview ? "Preview" : (win.isDesigningModal ? "Modal Overlay" : "Design")
                                                color: Theme.textMuted
                                                font.family: Theme.fontMono
                                                font.pixelSize: 10
                                            }
                                        }
                                        Rectangle {
                                            anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                                            height: 1; color: Theme.borderSubtle
                                        }
                                    }

                                    // App Body (Optional Shared Sidebar + Page Content)
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        spacing: 0

                                        UI.Sidebar {
                                            id: canvasSidebar
                                            readonly property var sbLayout: (win.project && win.project.layout) ? win.project.layout : ({})
                                            readonly property bool sbShowHeader: sbLayout.sidebarShowHeader !== false
                                            readonly property string sbTitle: String(sbLayout.sidebarTitle || (win.project && win.project.meta && win.project.meta.name) || "App")
                                            readonly property string sbSubtitle: String(sbLayout.sidebarSubtitle || "").trim()
                                            readonly property string sbIcon: String(sbLayout.sidebarIcon || (win.project && win.project.meta && win.project.meta.icon) || "layers")
                                            readonly property bool sbCustomBody: Boolean(sbLayout.sidebarCustomBody)

                                            Component.onCompleted: {
                                                if (win.service) win.service.registerSidebarDropClip(canvasSidebar);
                                            }
                                            Component.onDestruction: {
                                                if (win.service) win.service.registerSidebarDropClip(null);
                                            }

                                            visible: Boolean(sbLayout.sharedSidebar)
                                            compact: sbLayout.sidebarCompact !== false
                                            customBodyEnabled: sbCustomBody
                                            searchable: Boolean(sbLayout.sidebarSearchable)
                                            searchPlaceholder: String(sbLayout.sidebarSearchPlaceholder || "Search")
                                            currentKey: win.displayedPage ? win.displayedPage.id : ""
                                            navItems: {
                                                const ps = (win.project && Array.isArray(win.project.pages)) ? win.project.pages : [];
                                                return ps.filter(function(p) {
                                                    return (p.kind || "screen") === "screen" && (p.sidebarPosition || "top") !== "bottom";
                                                }).map(function(p) {
                                                    return { key: p.id, label: p.title || p.id, iconName: p.icon || "" };
                                                });
                                            }
                                            footerNavItems: {
                                                const ps = (win.project && Array.isArray(win.project.pages)) ? win.project.pages : [];
                                                return ps.filter(function(p) {
                                                    return (p.kind || "screen") === "screen" && (p.sidebarPosition || "top") === "bottom";
                                                }).map(function(p) {
                                                    return { key: p.id, label: p.title || p.id, iconName: p.icon || "" };
                                                });
                                            }
                                            onItemClicked: (it) => {
                                                if (!win.service || !it || !it.key) return;
                                                if (win.isPreview) win.service.previewPageId = it.key;
                                                else win.service.selectPage(it.key);
                                            }

                                            header: ColumnLayout {
                                                readonly property var hdrRoot: win.service ? win.service.sidebarHeaderRoot : null
                                                readonly property bool hasHdrKids: Boolean(hdrRoot && Array.isArray(hdrRoot.children) && hdrRoot.children.length > 0)
                                                readonly property bool showTitleRow: Boolean(win.project && win.project.layout && win.project.layout.sidebarShowHeader !== false)
                                                visible: showTitleRow || !win.isPreview || hasHdrKids
                                                Layout.fillWidth: true
                                                spacing: 8

                                                RowLayout {
                                                    visible: parent.showTitleRow
                                                    Layout.fillWidth: true
                                                    spacing: 8

                                                    Rectangle {
                                                        width: 30
                                                        height: 30
                                                        radius: Theme.radiusControl
                                                        color: Theme.surfaceRaised
                                                        border.width: 1
                                                        border.color: Theme.borderSubtle
                                                        SvgIcon {
                                                            anchors.centerIn: parent
                                                            sourceName: String((win.project && win.project.layout && win.project.layout.sidebarIcon) || (win.project && win.project.meta && win.project.meta.icon) || "layers")
                                                            iconSize: 15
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
                                                            text: String((win.project && win.project.layout && win.project.layout.sidebarTitle) || (win.project && win.project.meta && win.project.meta.name) || "App")
                                                            color: Theme.text
                                                            font.family: Theme.fontSans
                                                            font.pixelSize: 14
                                                            font.weight: Font.DemiBold
                                                            elide: Text.ElideRight
                                                        }

                                                        Text {
                                                            readonly property string sub: String((win.project && win.project.layout && win.project.layout.sidebarSubtitle) || "").trim()
                                                            visible: sub !== ""
                                                            Layout.fillWidth: true
                                                            Layout.minimumWidth: 0
                                                            text: sub
                                                            color: Theme.textMuted
                                                            font.family: Theme.fontSans
                                                            font.pixelSize: 11
                                                            elide: Text.ElideRight
                                                        }
                                                    }
                                                }

                                                Loader {
                                                    id: sidebarHeaderLoader
                                                    active: Boolean(canvasSidebar.visible && win.service && win.service.sidebarHeaderRoot)
                                                    visible: active && (!win.isPreview || parent.hasHdrKids)
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: item ? Math.max(win.isPreview ? 0 : 28, item.implicitHeight) : (win.isPreview ? 0 : 28)
                                                    source: "CanvasNodeRenderer.qml"
                                                    onLoaded: {
                                                        if (item) {
                                                            item.node = win.service ? win.service.sidebarHeaderRoot : null;
                                                            item.service = win.service;
                                                            item.menuHost = keyScope;
                                                            item.previewMode = win.isPreview;
                                                        }
                                                    }
                                                    Connections {
                                                        target: win.service
                                                        function onSidebarHeaderRootChanged() {
                                                            if (sidebarHeaderLoader.item) sidebarHeaderLoader.item.node = win.service ? win.service.sidebarHeaderRoot : null;
                                                        }
                                                    }
                                                    Connections {
                                                        target: win
                                                        function onIsPreviewChanged() {
                                                            if (sidebarHeaderLoader.item) sidebarHeaderLoader.item.previewMode = win.isPreview;
                                                        }
                                                    }
                                                }
                                            }

                                            body: Flickable {
                                                id: sidebarBodyFlick
                                                Layout.fillWidth: true
                                                Layout.fillHeight: true
                                                clip: true
                                                contentWidth: width
                                                contentHeight: sidebarBodyLoader.item ? Math.max(height, sidebarBodyLoader.item.implicitHeight + 8) : height
                                                boundsBehavior: Flickable.StopAtBounds

                                                Loader {
                                                    id: sidebarBodyLoader
                                                    active: Boolean(canvasSidebar.visible && canvasSidebar.sbCustomBody && win.service && win.service.sidebarBodyRoot)
                                                    width: parent.width
                                                    height: Math.max(sidebarBodyFlick.height, item ? item.implicitHeight : 0)
                                                    source: "CanvasNodeRenderer.qml"
                                                    onLoaded: {
                                                        if (item) {
                                                            item.node = win.service ? win.service.sidebarBodyRoot : null;
                                                            item.service = win.service;
                                                            item.menuHost = keyScope;
                                                            item.previewMode = win.isPreview;
                                                        }
                                                    }
                                                    Connections {
                                                        target: win.service
                                                        function onSidebarBodyRootChanged() {
                                                            if (sidebarBodyLoader.item) sidebarBodyLoader.item.node = win.service ? win.service.sidebarBodyRoot : null;
                                                        }
                                                    }
                                                    Connections {
                                                        target: win
                                                        function onIsPreviewChanged() {
                                                            if (sidebarBodyLoader.item) sidebarBodyLoader.item.previewMode = win.isPreview;
                                                        }
                                                    }
                                                }
                                            }

                                            footer: Loader {
                                                id: sidebarFooterLoader
                                                readonly property var ftrRoot: win.service ? win.service.sidebarFooterRoot : null
                                                readonly property bool hasFtrKids: Boolean(ftrRoot && Array.isArray(ftrRoot.children) && ftrRoot.children.length > 0)
                                                active: Boolean(canvasSidebar.visible && win.service && win.service.sidebarFooterRoot)
                                                visible: active && (!win.isPreview || hasFtrKids)
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: item ? Math.max(win.isPreview ? 0 : 32, item.implicitHeight) : (win.isPreview ? 0 : 32)
                                                source: "CanvasNodeRenderer.qml"
                                                onLoaded: {
                                                    if (item) {
                                                        item.node = win.service ? win.service.sidebarFooterRoot : null;
                                                        item.service = win.service;
                                                        item.menuHost = keyScope;
                                                        item.previewMode = win.isPreview;
                                                    }
                                                }
                                                Connections {
                                                    target: win.service
                                                    function onSidebarFooterRootChanged() {
                                                        if (sidebarFooterLoader.item) sidebarFooterLoader.item.node = win.service ? win.service.sidebarFooterRoot : null;
                                                    }
                                                }
                                                Connections {
                                                    target: win
                                                    function onIsPreviewChanged() {
                                                        if (sidebarFooterLoader.item) sidebarFooterLoader.item.previewMode = win.isPreview;
                                                    }
                                                }
                                            }
                                        }

                                        Flickable {
                                            id: canvasFlick
                                            visible: !win.isDesigningModal
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true
                                            Layout.margins: 18
                                            clip: true
                                            contentWidth: width
                                            contentHeight: rootCanvasLoader.item ? Math.max(height, rootCanvasLoader.item.implicitHeight + 24) : height
                                            boundsBehavior: Flickable.StopAtBounds

                                            Loader {
                                                id: rootCanvasLoader
                                                active: !win.isDesigningModal
                                                width: parent.width
                                                height: Math.max(canvasFlick.height, item ? item.implicitHeight : 0)
                                                source: "CanvasNodeRenderer.qml"
                                                onLoaded: {
                                                    if (item) {
                                                        item.node = win.displayedPage ? win.displayedPage.root : null;
                                                        item.service = win.service;
                                                        item.menuHost = keyScope;
                                                        item.previewMode = win.isPreview;
                                                    }
                                                }
                                                Connections {
                                                    target: win
                                                    function onDisplayedPageChanged() {
                                                        if (rootCanvasLoader.item) {
                                                            rootCanvasLoader.item.node = win.displayedPage ? win.displayedPage.root : null;
                                                        }
                                                    }
                                                    function onIsPreviewChanged() {
                                                        if (rootCanvasLoader.item) rootCanvasLoader.item.previewMode = win.isPreview;
                                                    }
                                                }
                                            }
                                        }

                                        // Modal Overlay Design Stage (mirrors UI.Modal styling with live editable canvas)
                                        Rectangle {
                                            id: modalDesignStage
                                            visible: win.isDesigningModal
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true
                                            color: Qt.rgba(0, 0, 0, 0.56)
                                            clip: true

                                            readonly property int liveModalWidth: {
                                                if (win.service) void win.service.propRevision;
                                                return win.displayedPage ? Math.max(280, Number(win.displayedPage.modalWidth || 420)) : 420;
                                            }
                                            readonly property string liveTitle: {
                                                if (win.service) void win.service.propRevision;
                                                return win.displayedPage ? String(win.displayedPage.title || "Dialog") : "Dialog";
                                            }
                                            readonly property string liveSubtitle: {
                                                if (win.service) void win.service.propRevision;
                                                return win.displayedPage ? String(win.displayedPage.modalSubtitle || "") : "";
                                            }
                                            readonly property string liveCancelText: {
                                                if (win.service) void win.service.propRevision;
                                                return win.displayedPage ? String(win.displayedPage.modalCancelText !== undefined ? win.displayedPage.modalCancelText : "Close") : "Close";
                                            }
                                            readonly property string liveConfirmText: {
                                                if (win.service) void win.service.propRevision;
                                                return win.displayedPage ? String(win.displayedPage.modalConfirmText || "") : "";
                                            }
                                            readonly property bool liveConfirmDanger: {
                                                if (win.service) void win.service.propRevision;
                                                return Boolean(win.displayedPage && win.displayedPage.modalConfirmDanger);
                                            }

                                            // Click dimmed backdrop to select page root
                                            MouseArea {
                                                anchors.fill: parent
                                                onClicked: {
                                                    if (win.service && win.displayedPage && win.displayedPage.root) {
                                                        win.service.selectNode(win.displayedPage.root.id);
                                                    }
                                                }
                                            }

                                            Rectangle {
                                                id: modalDesignCard
                                                anchors.centerIn: parent
                                                width: Math.min(Math.max(260, parent.width - 48), modalDesignStage.liveModalWidth)
                                                height: Math.min(Math.max(140, parent.height - 48), modalCardCol.implicitHeight + Theme.modalPadding * 2)
                                                radius: Theme.radiusModal
                                                clip: true
                                                color: Theme.surfaceRaised
                                                border.width: 1
                                                border.color: Theme.borderSubtle

                                                ThemeGradientFill {
                                                    anchors.fill: parent
                                                    anchors.margins: 1
                                                    enabled: Theme.effectiveSurfaceGradient
                                                    color1: Theme.surfaceRaised
                                                    colorMid: Theme.surfaceBgMid
                                                    color2: Theme.surfaceBg2
                                                    cornerRadius: Math.max(2, Theme.radiusModal - 1)
                                                }

                                                MouseArea {
                                                    anchors.fill: parent
                                                    onClicked: {
                                                        if (win.service && win.displayedPage && win.displayedPage.root) {
                                                            win.service.selectNode(win.displayedPage.root.id);
                                                        }
                                                    }
                                                }

                                                ColumnLayout {
                                                    id: modalCardCol
                                                    anchors.fill: parent
                                                    anchors.margins: Theme.modalPadding
                                                    spacing: 12

                                                    Text {
                                                        visible: modalDesignStage.liveTitle !== ""
                                                        Layout.fillWidth: true
                                                        Layout.minimumWidth: 0
                                                        text: modalDesignStage.liveTitle
                                                        color: Theme.text
                                                        font.family: Theme.fontSans
                                                        font.pixelSize: 15
                                                        font.weight: Font.DemiBold
                                                        elide: Text.ElideRight
                                                    }

                                                    Text {
                                                        visible: modalDesignStage.liveSubtitle !== ""
                                                        Layout.fillWidth: true
                                                        Layout.minimumWidth: 0
                                                        text: modalDesignStage.liveSubtitle
                                                        color: Theme.textSub
                                                        font.family: Theme.fontSans
                                                        font.pixelSize: 12
                                                        wrapMode: Text.WordWrap
                                                    }

                                                    Flickable {
                                                        id: modalCanvasFlick
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: modalCanvasLoader.item ? Math.max(48, modalCanvasLoader.item.implicitHeight) : 48
                                                        Layout.maximumHeight: Math.max(120, modalDesignStage.height - 220)
                                                        clip: true
                                                        contentWidth: width
                                                        contentHeight: modalCanvasLoader.item ? Math.max(height, modalCanvasLoader.item.implicitHeight) : height
                                                        boundsBehavior: Flickable.StopAtBounds

                                                        Loader {
                                                            id: modalCanvasLoader
                                                            active: win.isDesigningModal
                                                            width: parent.width
                                                            height: item ? Math.max(48, item.implicitHeight) : 48
                                                            source: "CanvasNodeRenderer.qml"
                                                            onLoaded: {
                                                                if (item) {
                                                                    item.node = win.displayedPage ? win.displayedPage.root : null;
                                                                    item.service = win.service;
                                                                    item.menuHost = keyScope;
                                                                    item.previewMode = false;
                                                                }
                                                            }
                                                            Connections {
                                                                target: win
                                                                function onDisplayedPageChanged() {
                                                                    if (modalCanvasLoader.item) {
                                                                        modalCanvasLoader.item.node = win.displayedPage ? win.displayedPage.root : null;
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }

                                                    RowLayout {
                                                        visible: modalDesignStage.liveCancelText !== "" || modalDesignStage.liveConfirmText !== ""
                                                        Layout.fillWidth: true
                                                        spacing: Theme.controlSpacing

                                                        Item { Layout.fillWidth: true }

                                                        UI.Button {
                                                            visible: modalDesignStage.liveCancelText !== ""
                                                            variant: "secondary"
                                                            text: modalDesignStage.liveCancelText
                                                            enabled: false
                                                        }

                                                        UI.Button {
                                                            visible: modalDesignStage.liveConfirmText !== ""
                                                            variant: modalDesignStage.liveConfirmDanger ? "danger" : "primary"
                                                            text: modalDesignStage.liveConfirmText
                                                            active: true
                                                            enabled: false
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Live Preview Modal overlay (when Preview mode triggers open_modal)
                                UI.Modal {
                                    open: Boolean(win.previewModalPage)
                                    title: win.previewModalPage ? (win.previewModalPage.title || "Dialog") : ""
                                    subtitle: win.previewModalPage ? String(win.previewModalPage.modalSubtitle || "") : ""
                                    cardWidth: win.previewModalPage ? Number(win.previewModalPage.modalWidth || 420) : 420
                                    cancelText: win.previewModalPage ? (win.previewModalPage.modalCancelText !== undefined ? String(win.previewModalPage.modalCancelText) : "Close") : "Close"
                                    confirmText: win.previewModalPage ? String(win.previewModalPage.modalConfirmText || "") : ""
                                    confirmDanger: Boolean(win.previewModalPage && win.previewModalPage.modalConfirmDanger)
                                    dismissOnBackdrop: Boolean(!win.previewModalPage || win.previewModalPage.modalDismissOnBackdrop !== false)
                                    onClosed: if (win.service) win.service.previewModalId = ""
                                    onConfirmed: if (win.service) win.service.previewModalId = ""

                                    Loader {
                                        Layout.fillWidth: true
                                        source: win.previewModalPage ? "CanvasNodeRenderer.qml" : ""
                                        onLoaded: {
                                            if (item && win.previewModalPage) {
                                                item.node = win.previewModalPage.root;
                                                item.service = win.service;
                                                item.menuHost = keyScope;
                                                item.previewMode = true;
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Collapsible Build & Debug Drawer
                        Rectangle {
                            id: debugBar
                            Layout.fillWidth: true
                            Layout.preferredHeight: 30
                            color: Theme.pillBg
                            clip: true

                            Rectangle {
                                anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                                height: 1; color: Theme.borderSubtle
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 8
                                spacing: 8

                                SvgIcon {
                                    sourceName: (win.service && win.service.buildLog && !win.service.buildLog.ok) ? "alert-triangle" : "terminal"
                                    iconSize: 13
                                    color: (win.service && win.service.buildLog && !win.service.buildLog.ok) ? Theme.dangerText : Theme.textSub
                                }
                                Text {
                                    Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideRight
                                    text: (win.service && win.service.buildLog) ? win.service.buildLog.summary : "Build output"
                                    color: (win.service && win.service.buildLog && !win.service.buildLog.ok) ? Theme.dangerText : Theme.textSub
                                    font.family: Theme.fontMono
                                    font.pixelSize: 11
                                }
                                Text {
                                    visible: Boolean(win.service && win.service.buildLog && win.service.buildLog.timestamp)
                                    text: win.service && win.service.buildLog ? win.service.buildLog.timestamp : ""
                                    color: Theme.textMuted
                                    font.family: Theme.fontMono
                                    font.pixelSize: 10
                                }
                                SvgIcon {
                                    sourceName: "chevron-right"
                                    iconSize: 12
                                    color: Theme.textMuted
                                    rotation: (win.service && win.service.debugDrawerOpen) ? -90 : 90
                                    Behavior on rotation { enabled: !Theme.reduceMotion; NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                onClicked: {
                                    if (!win.service) return;
                                    win.service.debugDrawerOpen = !win.service.debugDrawerOpen;
                                    win.service.playLabsSfx(win.service.debugDrawerOpen ? "ui-toggle-on" : "ui-toggle-off", 0.50);
                                }
                            }
                        }

                        Rectangle {
                            id: debugDrawer
                            readonly property bool expanded: Boolean(win.service && win.service.debugDrawerOpen)
                            Layout.fillWidth: true
                            Layout.preferredHeight: expanded ? 140 : 0
                            opacity: expanded ? 1.0 : 0.0
                            visible: opacity > 0.01
                            color: Theme.pillBg
                            clip: true

                            Behavior on Layout.preferredHeight { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                            Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                            Flickable {
                                anchors.fill: parent
                                anchors.margins: 10
                                clip: true
                                contentWidth: width
                                contentHeight: logCol.implicitHeight + 8
                                boundsBehavior: Flickable.StopAtBounds

                                ColumnLayout {
                                    id: logCol
                                    width: parent.width
                                    spacing: 4

                                    Text {
                                        visible: Boolean(win.service && win.service.buildLog && win.service.buildLog.error)
                                        Layout.fillWidth: true; Layout.minimumWidth: 0
                                        text: "Error: " + (win.service && win.service.buildLog ? win.service.buildLog.error : "")
                                        color: Theme.dangerText
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                        wrapMode: Text.Wrap
                                    }

                                    Text {
                                        visible: Boolean(win.service && win.service.buildLog && win.service.buildLog.targetDir)
                                        Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideMiddle
                                        text: "Target: " + (win.service && win.service.buildLog ? win.service.buildLog.targetDir : "")
                                        color: Theme.textSub
                                        font.family: Theme.fontMono
                                        font.pixelSize: 10
                                    }

                                    Repeater {
                                        model: (win.service && win.service.buildLog && Array.isArray(win.service.buildLog.warnings))
                                            ? win.service.buildLog.warnings : []
                                        delegate: Text {
                                            required property var modelData
                                            Layout.fillWidth: true; Layout.minimumWidth: 0
                                            text: "warn: " + String(modelData)
                                            color: Theme.warn
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
                                            wrapMode: Text.Wrap
                                        }
                                    }

                                    Text {
                                        visible: Boolean(win.service && win.service.buildLog && Array.isArray(win.service.buildLog.files) && win.service.buildLog.files.length > 0)
                                        Layout.fillWidth: true; Layout.minimumWidth: 0
                                        text: "Files: " + (win.service && win.service.buildLog && Array.isArray(win.service.buildLog.files) ? win.service.buildLog.files.join(", ") : "")
                                        color: Theme.textMuted
                                        font.family: Theme.fontMono
                                        font.pixelSize: 10
                                        wrapMode: Text.Wrap
                                    }

                                    RowLayout {
                                        visible: Boolean(win.service && win.service.buildLog && win.service.buildLog.appId)
                                        spacing: 6
                                        UI.Button {
                                            variant: "secondary"; text: "Rebuild"; iconName: "refresh"; fixedHeight: 26; fontSize: 11
                                            onClicked: if (win.service) win.service.buildAndRun()
                                        }
                                        UI.Button {
                                            variant: "secondary"; text: "Open App"; iconName: "play"; fixedHeight: 26; fontSize: 11
                                            onClicked: if (win.api && win.service && win.service.buildLog.appId) win.api.openModule(win.service.buildLog.appId)
                                        }
                                        UI.Button {
                                            variant: "danger"; text: "Remove Test Build"; iconName: "trash"; fixedHeight: 26; fontSize: 11
                                            onClicked: if (win.service && win.service.buildLog.appId) win.service.uninstallTestBuild(win.service.buildLog.appId)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    InspectorPanel {
                        service: win.service
                        menuHost: keyScope
                    }
                }
            }

            // Unclipped Canvas Drop Overlay (receiver frame + container tag + split preview + 4-dir insertion beam)
            Item {
                id: canvasDropOverlay
                readonly property bool activeDrop: Boolean(win.service && win.service.dragging && win.service.dropSurface === "canvas" && win.service.dropRect)
                readonly property var tRect: activeDrop ? win.service.dropRect : null
                readonly property var rRect: activeDrop ? win.service.dropReceiverRect : null
                readonly property string rLabel: activeDrop ? String(win.service.dropReceiverLabel || "") : ""
                readonly property string pMode: activeDrop ? win.service.dropPreviewMode : ""
                readonly property string dSide: activeDrop ? win.service.dropPosition : ""
                readonly property bool isValid: activeDrop ? win.service.dropValid : true
                anchors.fill: parent
                z: 165
                visible: activeDrop

                // Receiving container highlight (clearly shows which container will receive the dropped item)
                Rectangle {
                    id: receiverBox
                    visible: Boolean(canvasDropOverlay.rRect)
                    x: canvasDropOverlay.rRect ? canvasDropOverlay.rRect.x : 0
                    y: canvasDropOverlay.rRect ? canvasDropOverlay.rRect.y : 0
                    width: canvasDropOverlay.rRect ? canvasDropOverlay.rRect.w : 0
                    height: canvasDropOverlay.rRect ? canvasDropOverlay.rRect.h : 0
                    radius: 8
                    color: canvasDropOverlay.isValid
                        ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, canvasDropOverlay.pMode === "inside" ? 0.11 : 0.045)
                        : Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.12)
                    border.width: 2
                    border.color: canvasDropOverlay.isValid
                        ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.88)
                        : Theme.danger

                    Behavior on x { enabled: !Theme.reduceMotion; NumberAnimation { duration: 75; easing.type: Easing.OutCubic } }
                    Behavior on y { enabled: !Theme.reduceMotion; NumberAnimation { duration: 75; easing.type: Easing.OutCubic } }
                    Behavior on width { enabled: !Theme.reduceMotion; NumberAnimation { duration: 75; easing.type: Easing.OutCubic } }
                    Behavior on height { enabled: !Theme.reduceMotion; NumberAnimation { duration: 75; easing.type: Easing.OutCubic } }
                }

                // Receiver container tag pill anchored to top-left of the receiving container
                Rectangle {
                    id: receiverPill
                    readonly property bool showPill: Boolean(canvasDropOverlay.rRect && canvasDropOverlay.rLabel !== "")
                    visible: showPill
                    x: canvasDropOverlay.rRect ? Math.max(8, Math.min(canvasDropOverlay.width - width - 8, canvasDropOverlay.rRect.x + 6)) : 0
                    y: canvasDropOverlay.rRect ? Math.max(8, canvasDropOverlay.rRect.y - height - 3) : 0
                    width: receiverPillRow.implicitWidth + 14
                    height: 20
                    radius: 5
                    color: canvasDropOverlay.isValid ? Theme.accent : Theme.danger

                    Behavior on x { enabled: !Theme.reduceMotion; NumberAnimation { duration: 75; easing.type: Easing.OutCubic } }
                    Behavior on y { enabled: !Theme.reduceMotion; NumberAnimation { duration: 75; easing.type: Easing.OutCubic } }

                    RowLayout {
                        id: receiverPillRow
                        anchors.centerIn: parent
                        spacing: 4
                        Text {
                            text: canvasDropOverlay.isValid ? "↳" : "!"
                            color: Theme.surfaceBg
                            font.family: Theme.fontMono
                            font.pixelSize: 10
                            font.weight: Font.Bold
                        }
                        Text {
                            text: canvasDropOverlay.isValid
                                ? ("Inside " + canvasDropOverlay.rLabel)
                                : "Cannot drop here"
                            color: Theme.surfaceBg
                            font.family: Theme.fontSans
                            font.pixelSize: 10
                            font.weight: Font.DemiBold
                        }
                    }
                }

                // Auto-Wrap split preview band
                Rectangle {
                    readonly property bool showBand: canvasDropOverlay.isValid && Boolean(canvasDropOverlay.tRect)
                        && (canvasDropOverlay.pMode === "wrap-left" || canvasDropOverlay.pMode === "wrap-right"
                            || canvasDropOverlay.pMode === "wrap-top" || canvasDropOverlay.pMode === "wrap-bottom")
                    readonly property var tr: canvasDropOverlay.tRect
                    readonly property real bandW: tr ? Math.min(160, Math.max(26, tr.w * 0.42)) : 0
                    readonly property real bandH: tr ? Math.min(60, Math.max(18, tr.h * 0.45)) : 0
                    visible: showBand
                    x: !tr ? 0 : (canvasDropOverlay.pMode === "wrap-right" ? tr.x + tr.w - bandW : tr.x)
                    y: !tr ? 0 : (canvasDropOverlay.pMode === "wrap-bottom" ? tr.y + tr.h - bandH : tr.y)
                    width: !tr ? 0 : ((canvasDropOverlay.pMode === "wrap-left" || canvasDropOverlay.pMode === "wrap-right") ? bandW : tr.w)
                    height: !tr ? 0 : ((canvasDropOverlay.pMode === "wrap-top" || canvasDropOverlay.pMode === "wrap-bottom") ? bandH : tr.h)
                    radius: 6
                    color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.16)
                    border.width: 1.5
                    border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.65)

                    Behavior on x { enabled: !Theme.reduceMotion; NumberAnimation { duration: 75; easing.type: Easing.OutCubic } }
                    Behavior on y { enabled: !Theme.reduceMotion; NumberAnimation { duration: 75; easing.type: Easing.OutCubic } }
                    Behavior on width { enabled: !Theme.reduceMotion; NumberAnimation { duration: 75; easing.type: Easing.OutCubic } }
                    Behavior on height { enabled: !Theme.reduceMotion; NumberAnimation { duration: 75; easing.type: Easing.OutCubic } }

                    Text {
                        anchors.centerIn: parent
                        text: (canvasDropOverlay.pMode === "wrap-left" || canvasDropOverlay.pMode === "wrap-right") ? "+ Row" : "+ Column"
                        color: Theme.text
                        font.family: Theme.fontMono
                        font.pixelSize: 10
                        font.weight: Font.DemiBold
                    }
                }

                // 4-Directional Insertion Beam + circular end-caps (inset slightly inside receiver for clarity)
                Item {
                    id: beamGroup
                    readonly property bool showBeam: canvasDropOverlay.isValid && Boolean(canvasDropOverlay.tRect) && canvasDropOverlay.pMode !== "inside"
                    readonly property bool isVert: canvasDropOverlay.dSide === "left" || canvasDropOverlay.dSide === "right"
                    readonly property var tr: canvasDropOverlay.tRect
                    readonly property real inset: (!isVert && tr && tr.w > 24) ? 5 : 0
                    visible: showBeam
                    x: !tr ? 0 : (isVert ? (canvasDropOverlay.dSide === "left" ? tr.x - 1.5 : tr.x + tr.w - 1.5) : tr.x + inset)
                    y: !tr ? 0 : (isVert ? tr.y : (canvasDropOverlay.dSide === "top" ? tr.y - 1.5 : tr.y + tr.h - 1.5))
                    width: !tr ? 0 : (isVert ? 3 : Math.max(8, tr.w - inset * 2))
                    height: !tr ? 0 : (isVert ? tr.h : 3)

                    Behavior on x { enabled: !Theme.reduceMotion; NumberAnimation { duration: 75; easing.type: Easing.OutCubic } }
                    Behavior on y { enabled: !Theme.reduceMotion; NumberAnimation { duration: 75; easing.type: Easing.OutCubic } }
                    Behavior on width { enabled: !Theme.reduceMotion; NumberAnimation { duration: 75; easing.type: Easing.OutCubic } }
                    Behavior on height { enabled: !Theme.reduceMotion; NumberAnimation { duration: 75; easing.type: Easing.OutCubic } }

                    Rectangle {
                        anchors.fill: parent
                        radius: 2
                        color: Theme.accent
                    }
                    Rectangle {
                        width: 7; height: 7; radius: 3.5
                        x: beamGroup.isVert ? -2 : -3.5
                        y: beamGroup.isVert ? -3.5 : -2
                        color: Theme.accent
                        border.width: 1
                        border.color: Theme.surfaceBg
                    }
                    Rectangle {
                        width: 7; height: 7; radius: 3.5
                        x: beamGroup.isVert ? -2 : beamGroup.width - 3.5
                        y: beamGroup.isVert ? beamGroup.height - 3.5 : -2
                        color: Theme.accent
                        border.width: 1
                        border.color: Theme.surfaceBg
                    }
                }
            }

            // Floating Drag Ghost (clamped within window, shows live action badge)
            Rectangle {
                id: dragGhost
                readonly property bool isTrashHover: Boolean(win.service && win.service.dropSurface === "trash")
                readonly property bool isInvalidDrop: Boolean(win.service && win.service.dragging && !isTrashHover && !win.service.dropValid)
                readonly property bool isAlert: isTrashHover || isInvalidDrop
                readonly property string actionHint: win.service ? String(win.service.dropActionText || "") : ""
                visible: Boolean(win.service && win.service.dragging)
                x: Math.max(8, Math.min(roomContentRoot.width - width - 8, (win.service ? win.service.dragX : 0) + 14))
                y: Math.max(8, Math.min(roomContentRoot.height - height - 8, (win.service ? win.service.dragY : 0) + 10))
                z: 185
                implicitHeight: ghostCol.implicitHeight + 12
                implicitWidth: Math.min(260, Math.max(120, ghostCol.implicitWidth + 18))
                radius: 8
                color: isAlert ? Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.22) : Theme.surfaceRaised
                border.width: 1
                border.color: isAlert ? Theme.danger : Theme.accent
                clip: true

                ColumnLayout {
                    id: ghostCol
                    anchors.fill: parent
                    anchors.leftMargin: 9
                    anchors.rightMargin: 9
                    anchors.topMargin: 6
                    anchors.bottomMargin: 6
                    spacing: 2

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        SvgIcon {
                            sourceName: dragGhost.isTrashHover ? "trash" : (dragGhost.isInvalidDrop ? "alert-triangle" : ((win.service && win.service.dragIcon) ? win.service.dragIcon : "layers"))
                            iconSize: 13
                            color: dragGhost.isAlert ? Theme.dangerText : Theme.accent
                        }
                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: dragGhost.isTrashHover ? ("Delete " + (win.service ? win.service.dragLabel : "")) : (win.service ? win.service.dragLabel : "")
                            color: dragGhost.isAlert ? Theme.dangerText : Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                    }

                    Text {
                        visible: dragGhost.actionHint !== ""
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: dragGhost.actionHint
                        color: dragGhost.isAlert ? Theme.dangerText : Theme.textSub
                        font.family: Theme.fontMono
                        font.pixelSize: 10
                        elide: Text.ElideRight
                    }
                }
            }

            // Root-hoisted Context Menu for Canvas & Layer Tree
            ContextMenu {
                id: nodeContextMenu
                z: 300
                menuWidth: 210
            }

            Connections {
                target: win.service
                function onNodeContextMenuRequested(nodeId, hostX, hostY) {
                    if (!win.service || !win.service.activePage || !win.service.activePage.root) return;
                    const pgRoot = win.service.activePage.root;
                    const n = Schema.findNode(pgRoot, nodeId);
                    if (!n) return;
                    const isRootNode = (n.id === pgRoot.id);
                    const isFrameNode = Schema.isFrameNode(n);
                    const hasKids = isFrameNode && n.children && typeof n.children.length === "number" && n.children.length > 0;
                    const items = [];
                    if (hasKids) {
                        items.push({
                            text: "Enter frame",
                            iconName: "chevron-right",
                            action: function() { win.service.drillIntoFrame(nodeId, null, 0, 0); }
                        });
                        items.push({ separator: true });
                    }
                    if (!isRootNode) {
                        items.push({
                            text: "Wrap in Row",
                            iconName: "grid-gap",
                            action: function() { win.service.wrapSelectedNode("row", nodeId); }
                        });
                        items.push({
                            text: "Wrap in Column",
                            iconName: "layout",
                            action: function() { win.service.wrapSelectedNode("column", nodeId); }
                        });
                        items.push({
                            text: "Wrap in Card",
                            iconName: "square-rounded",
                            action: function() { win.service.wrapSelectedNode("card", nodeId); }
                        });
                        if (hasKids) {
                            items.push({
                                text: "Unwrap frame",
                                iconName: "layers",
                                action: function() { win.service.unwrapSelectedFrame(nodeId); }
                            });
                        }
                        items.push({ separator: true });
                    }
                    items.push({
                        text: "Duplicate",
                        iconName: "copy",
                        shortcut: "Ctrl+D",
                        enabled: !isRootNode,
                        action: function() { win.service.duplicateSelectedNode(nodeId); }
                    });
                    items.push({
                        text: "Cut",
                        iconName: "minus",
                        shortcut: "Ctrl+X",
                        enabled: !isRootNode,
                        action: function() { win.service.cutNode(nodeId); }
                    });
                    items.push({
                        text: "Copy",
                        iconName: "copy",
                        shortcut: "Ctrl+C",
                        action: function() { win.service.copyNode(nodeId); }
                    });
                    items.push({
                        text: isFrameNode ? "Paste inside" : "Paste after",
                        iconName: "plus",
                        shortcut: "Ctrl+V",
                        enabled: win.service.hasClipboard,
                        action: function() { win.service.pasteNode(nodeId); }
                    });
                    items.push({ separator: true });
                    items.push({
                        text: "Move up",
                        iconName: "arrow-up",
                        shortcut: "Alt+↑",
                        enabled: !isRootNode,
                        action: function() { win.service.moveSelectedSibling(-1); }
                    });
                    items.push({
                        text: "Move down",
                        iconName: "arrow-down",
                        shortcut: "Alt+↓",
                        enabled: !isRootNode,
                        action: function() { win.service.moveSelectedSibling(1); }
                    });
                    items.push({
                        text: n.hidden ? "Show" : "Hide",
                        iconName: n.hidden ? "eye" : "eye-off",
                        shortcut: "Ctrl+Shift+H",
                        enabled: !isRootNode,
                        action: function() { win.service.toggleNodeHidden(nodeId); }
                    });
                    items.push({ separator: true });
                    items.push({
                        text: "Delete",
                        iconName: "trash",
                        shortcut: "Del",
                        danger: true,
                        enabled: !isRootNode,
                        action: function() { win.service.deleteSelectedNode(nodeId); }
                    });
                    nodeContextMenu.openAt(hostX, hostY, items);
                }
            }

            // Root-hoisted Modals
            RoomModals {
                id: modals
                service: win.service
                api: win.api
                menuHost: keyScope
            }

            // Large Experimental Disclaimer Modal (shown when entering a project)
            UI.Modal {
                id: disclaimerModal
                open: win.disclaimerOpen
                title: "Experimental Disclaimer — Pailabs v0.1"
                cardWidth: 560
                confirmText: "I Understand & Continue"
                cancelText: "Back to Central"
                onConfirmed: {
                    win.disclaimerOpen = false;
                    keyScope.forceActiveFocus();
                }
                onClosed: {
                    if (win.disclaimerOpen) {
                        win.disclaimerOpen = false;
                        win.requestCloseRoom();
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 14

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: warnHeaderRow.implicitHeight + 24
                        radius: Theme.radiusCard
                        color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.12)
                        border.width: 1
                        border.color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.45)

                        RowLayout {
                            id: warnHeaderRow
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 12

                            SvgIcon {
                                sourceName: "alert-triangle"
                                iconSize: 28
                                color: Theme.warn
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: 4

                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: "Experimental Build (v0.1)"
                                    color: Theme.warn
                                    font.family: Theme.fontSans
                                    font.pixelSize: 13
                                    font.weight: Font.Bold
                                }
                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    wrapMode: Text.Wrap
                                    text: "Pailabs is highly experimental and intended strictly for testing UI layouts and module prototypes within the Paithosh ecosystem."
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                }
                            }
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        wrapMode: Text.Wrap
                        text: "• Rendering bugs, drag-and-drop glitches, or incompatibilities may occur between updates.\n• The project.json schema and generated QML code may change without prior notice.\n• Save frequently (Ctrl+S), export backups, and avoid using this build for critical work."
                        color: Theme.textSub
                        font.family: Theme.fontSans
                        font.pixelSize: 12
                        lineHeight: 1.45
                    }
                }
            }
        }
    }
}
