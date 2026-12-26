import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import ".."
import "../services"
import "common"
import "ui" as UI

FloatingWindow {
    id: root

    required property var shellState
    required property string appKind

    readonly property bool isOpen: appKind !== ""
    readonly property var activeModule: {
        void ModuleService.revision;
        return ModuleService.getModule(appKind);
    }

    readonly property string displayTitle: {
        if (appKind === "settings") return "Settings";
        if (appKind === "files") return "Files";
        if (appKind === "software") return "Software";
        if (appKind === "picker") {
            if (shellState.pickerDirectory) return "Select Folder";
            return shellState.pickerMode === "download" ? "Save Location" : "Upload Location";
        }
        if (activeModule) return activeModule.name || activeModule.id;
        return "Paithosh";
    }

    title: displayTitle === "Paithosh" ? displayTitle : (displayTitle + " (Detached)")

    visible: isOpen
    implicitWidth: (activeModule && activeModule.island && activeModule.island.preferredWidth > 0)
        ? Math.min(960, Math.max(640, activeModule.island.preferredWidth))
        : 900
    implicitHeight: (activeModule && activeModule.island && activeModule.island.preferredHeight > 0)
        ? Math.min(720, Math.max(420, activeModule.island.preferredHeight))
        : 580
    minimumSize: Qt.size(640, 420)
    color: Theme.surfaceBg

    property bool _draggingWindow: false
    property real _lastWinX: NaN
    property real _lastWinY: NaN
    property double _lastMoveMs: 0

    function _resetDragState() {
        const wasDragging = _draggingWindow;
        _draggingWindow = false;
        _lastWinX = NaN;
        _lastWinY = NaN;
        _lastMoveMs = 0;
        wlrootsDragTimeout.stop();
        if (shellState && (wasDragging || shellState.detachedDraggingApp === root.appKind)) {
            if (shellState.detachedDragNearIsland) shellState.detachedDragNearIsland = false;
            if (shellState.detachedWindowDragging) shellState.detachedWindowDragging = false;
            if (shellState.detachedDraggingApp === root.appKind) shellState.detachedDraggingApp = "";
        }
    }

    Component.onDestruction: _resetDragState()

    onVisibleChanged: {
        _resetDragState();
        if (visible) {
            if (appKind === "settings" && settingsLoader.item) {
                settingsLoader.item.openPage(shellState.settingsPage || "home");
            } else if (appKind === "picker" && pickerLoader.item) {
                pickerLoader.item.initFromState();
                pickerLoader.item.forceActiveFocus();
            } else if (appKind === "files" && filesLoader.item) {
                filesLoader.item.forceActiveFocus();
            } else if (appKind === "software" && softwareLoader.item) {
                softwareLoader.item.forceActiveFocus();
            } else if (activeModule && moduleAppLoader.item) {
                moduleAppLoader.item.forceActiveFocus();
            }
        } else if (isOpen && shellState && shellState.isDetached(root.appKind)) {
            shellState.closeDetachedApp(root.appKind);
        }
    }

    Timer {
        id: dragAttachPollTimer
        interval: root._draggingWindow ? 70 : 350
        repeat: true
        running: root.visible && CompositorService.isHyprland && CompositorService.caps.detachedDragReattach
        onTriggered: {
            if (!dragAttachProc.running) dragAttachProc.running = true;
        }
    }

    // ponytail: wlroots has no global window-position IPC; clear drag state if user cancels or drops elsewhere
    Timer {
        id: wlrootsDragTimeout
        interval: 8000
        repeat: false
        onTriggered: root._resetDragState()
    }

    Process {
        id: dragAttachProc
        command: ["hyprctl", "--batch", "j/activewindow ; cursorpos"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.visible || root.appKind === "") return;
                const raw = (text || "").trim();
                const splitIdx = raw.lastIndexOf("}");
                if (splitIdx < 0) return;

                let win = null;
                try {
                    win = JSON.parse(raw.slice(0, splitIdx + 1));
                } catch (e) {
                    return;
                }
                if (!win || win.title !== root.title || !Array.isArray(win.at) || win.at.length < 2) {
                    root._resetDragState();
                    return;
                }

                const cursorParts = raw.slice(splitIdx + 1).trim().split(",");
                if (cursorParts.length < 2) return;
                const cx = parseFloat(cursorParts[0].trim());
                const cy = parseFloat(cursorParts[1].trim());
                if (isNaN(cx) || isNaN(cy)) return;

                const now = Date.now();
                const wx = Number(win.at[0]);
                const wy = Number(win.at[1]);
                if (!isNaN(root._lastWinX) && (Math.abs(wx - root._lastWinX) > 1 || Math.abs(wy - root._lastWinY) > 1)) {
                    root._draggingWindow = true;
                    root._lastMoveMs = now;
                    root.shellState.detachedDraggingApp = root.appKind;
                }
                root._lastWinX = wx;
                root._lastWinY = wy;

                if (root._draggingWindow && (now - root._lastMoveMs) > 400) {
                    root._draggingWindow = false;
                }
                if (!root._draggingWindow) {
                    if (root.shellState.detachedDraggingApp === root.appKind) {
                        if (root.shellState.detachedDragNearIsland) root.shellState.detachedDragNearIsland = false;
                        root.shellState.detachedDraggingApp = "";
                    }
                    return;
                }

                const mon = CompositorService.monitorBoundsFor(CompositorService.focusedScreen());
                const isBottom = root.shellState.barPosition === "bottom";
                const centerX = mon.x + mon.width * 0.5;
                const halfBand = Math.max(240, Math.min(420, mon.width * 0.24));
                const inHoriz = Math.abs(cx - centerX) <= halfBand;
                const distFromEdge = isBottom ? ((mon.y + mon.height) - cy) : (cy - mon.y);
                const attachThreshold = Theme.islandHeight + 28;
                const nearThreshold = 148;

                if (inHoriz && distFromEdge <= attachThreshold && distFromEdge >= -10) {
                    root._resetDragState();
                    root.shellState.reattachIslandApp(root.appKind);
                } else if (inHoriz && distFromEdge <= nearThreshold && distFromEdge >= -10) {
                    if (!root.shellState.detachedDragNearIsland) root.shellState.detachedDragNearIsland = true;
                } else {
                    if (root.shellState.detachedDragNearIsland) root.shellState.detachedDragNearIsland = false;
                }
            }
        }
    }

    AdaptiveClipRect {
        anchors.fill: parent
        radius: 14
        color: Theme.surfaceBg
        border.width: 1
        border.color: Theme.borderSubtle

        HoverHandler {
            enabled: !CompositorService.isHyprland && CompositorService.caps.detachedDragReattach && root.shellState.detachedWindowDragging && root.shellState.detachedDraggingApp === root.appKind
            onHoveredChanged: {
                if (hovered && (Date.now() - root._lastMoveMs) > 120) root._resetDragState();
            }
        }

        ThemeGradientFill {
            anchors.fill: parent
            anchors.margins: 1
            enabled: Theme.effectiveSurfaceGradient
            color1: Theme.surfaceBg
            colorMid: Theme.surfaceBgMid
            color2: Theme.surfaceBg2
            cornerRadius: 13
        }

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            // Top Drag Strip (Native Wayland Move + Re-Attach to Dynamic Island)
            Rectangle {
                id: dragStrip
                Layout.fillWidth: true
                Layout.preferredHeight: 40
                color: root._draggingWindow
                    ? Qt.tint(Theme.surfaceRaised, Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.04))
                    : Theme.surfaceRaised
                topLeftRadius: 13
                topRightRadius: 13
                clip: true

                Behavior on color {
                    enabled: !Theme.reduceMotion
                    ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic }
                }

                Rectangle {
                    anchors.bottom: parent.bottom
                    anchors.left: parent.left
                    anchors.right: parent.right
                    height: 1
                    color: Theme.borderSubtle
                }

                MouseArea {
                    id: dragMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.SizeAllCursor
                    onPressed: {
                        root._draggingWindow = true;
                        root._lastMoveMs = Date.now();
                        root.shellState.detachedDraggingApp = root.appKind;
                        if (!CompositorService.isHyprland && CompositorService.caps.detachedDragReattach) {
                            root.shellState.detachedWindowDragging = true;
                            root.shellState.detachedDragNearIsland = true;
                            wlrootsDragTimeout.restart();
                        }
                        root.startSystemMove();
                    }
                    onDoubleClicked: {
                        root._resetDragState();
                        root.shellState.reattachIslandApp(root.appKind);
                    }
                }

                Item {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 8
                    clip: true

                    Text {
                        anchors.left: parent.left
                        anchors.right: grabPill.left
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.displayTitle
                        color: (dragMouse.containsMouse || root._draggingWindow) ? Theme.text : Theme.textSub
                        font.family: Theme.fontSans
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight

                        Behavior on color {
                            enabled: !Theme.reduceMotion
                            ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic }
                        }
                    }

                    Rectangle {
                        id: grabPill
                        anchors.centerIn: parent
                        width: 44
                        height: 4
                        radius: 2
                        color: root._draggingWindow
                            ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.72)
                            : (dragMouse.containsMouse
                                ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.48)
                                : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.24))

                        Behavior on color {
                            enabled: !Theme.reduceMotion
                            ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic }
                        }
                    }

                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4

                        UI.Button {
                            text: "Attach"
                            iconName: root.shellState.barPosition === "bottom" ? "arrow-down" : "arrow-up"
                            iconSize: 13
                            variant: "subtle"
                            radius: 8
                            fixedHeight: 28
                            horizontalPadding: 10
                            fontSize: 11
                            onClicked: {
                                root._resetDragState();
                                root.shellState.reattachIslandApp(root.appKind);
                            }
                        }

                        UI.Button {
                            iconName: "close"
                            iconSize: 13
                            variant: "subtle"
                            radius: 8
                            fixedWidth: 28
                            fixedHeight: 28
                            horizontalPadding: 0
                            onClicked: root.shellState.closeDetachedApp(root.appKind)
                        }
                    }
                }
            }

            // Detached App Content (Lazy-loaded to avoid idle RAM & background scans)
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true

                Loader {
                    id: settingsLoader
                    anchors.fill: parent
                    active: root.visible && root.appKind === "settings"
                    function ensureSource() {
                        if (active && source.toString() === "") setSource("SettingsView.qml", { shellState: root.shellState });
                    }
                    Component.onCompleted: ensureSource()
                    onActiveChanged: ensureSource()
                    onLoaded: if (item) item.openPage(root.shellState.settingsPage || "home")
                }

                Loader {
                    id: filesLoader
                    anchors.fill: parent
                    active: root.visible && root.appKind === "files"
                    function ensureSource() {
                        if (active && source.toString() === "") setSource("FilesView.qml", { shellState: root.shellState });
                    }
                    Component.onCompleted: ensureSource()
                    onActiveChanged: ensureSource()
                    onLoaded: if (item) Qt.callLater(() => { if (item) item.forceActiveFocus(); })
                }

                Loader {
                    id: softwareLoader
                    anchors.fill: parent
                    active: root.visible && root.appKind === "software"
                    function ensureSource() {
                        if (active && source.toString() === "") setSource("SoftwareView.qml", { shellState: root.shellState });
                    }
                    Component.onCompleted: ensureSource()
                    onActiveChanged: ensureSource()
                    onLoaded: if (item) Qt.callLater(() => { if (item) item.forceActiveFocus(); })
                }

                Loader {
                    id: moduleAppLoader
                    anchors.fill: parent
                    readonly property var _mod: root.activeModule
                    readonly property string _svcRev: String(ModuleService.serviceRevision)
                    readonly property var _svcObj: (_mod && _mod.id) ? ModuleService.getService(_mod.id) : null
                    readonly property string _svcError: (_mod && _mod.id) ? ModuleService.getServiceError(_mod.id) : ""
                    readonly property bool _hasLoadError: _mod !== null && (_svcError !== "" || status === Loader.Error)
                    readonly property bool _readyToLoad: _mod !== null && (!_mod.entryService || _mod.entryService === "" || _svcObj !== null)
                    readonly property string _targetUrl: _readyToLoad ? ModuleService.resolveViewUrl(_mod.id) : ""

                    active: root.visible && _mod !== null && _readyToLoad
                    visible: _mod !== null && !_hasLoadError

                    function syncSource() {
                        void _svcRev;
                        if (!active) {
                            if (!_mod && source.toString() !== "") {
                                Qt.callLater(function() { if (!active && source.toString() !== "") source = ""; });
                            }
                            return;
                        }
                        if (_targetUrl === "") return;
                        if (source.toString() !== _targetUrl) {
                            if (source.toString() !== "") source = "";
                            setSource(_targetUrl, {
                                shellState: root.shellState,
                                api: ModuleApi,
                                moduleService: _svcObj,
                                moduleDir: _mod.installDir || ""
                            });
                        }
                    }

                    Component.onCompleted: syncSource()
                    onActiveChanged: syncSource()
                    on_TargetUrlChanged: syncSource()
                    on_SvcObjChanged: syncSource()
                    onLoaded: if (item && root.visible) Qt.callLater(() => { if (item) item.forceActiveFocus(); })
                }

                Item {
                    id: moduleErrorPane
                    anchors.fill: parent
                    clip: true
                    opacity: moduleAppLoader._hasLoadError ? 1.0 : 0.0
                    visible: opacity > 0.01
                    Behavior on opacity { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }

                    Rectangle {
                        anchors.fill: parent
                        color: Theme.surfaceBg
                    }

                    ColumnLayout {
                        anchors.centerIn: parent
                        width: Math.min(parent.width - 48, 380)
                        spacing: 12

                        Rectangle {
                            Layout.alignment: Qt.AlignHCenter
                            width: 42
                            height: 42
                            radius: 12
                            color: Theme.surfaceRaised
                            border.width: 1
                            border.color: Theme.borderSubtle
                            SvgIcon {
                                anchors.centerIn: parent
                                sourceName: "alert-triangle"
                                iconSize: 20
                                color: Theme.dangerText
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            horizontalAlignment: Text.AlignHCenter
                            text: (moduleAppLoader._mod && (moduleAppLoader._mod.name || moduleAppLoader._mod.id)) || "Module"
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
                            text: moduleAppLoader._svcError !== "" ? moduleAppLoader._svcError : "Module view failed to load"
                            color: Theme.textSub
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            wrapMode: Text.WordWrap
                        }

                        RowLayout {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.topMargin: 4
                            spacing: 8

                            UI.Button {
                                text: "Reload"
                                variant: "primary"
                                iconName: "refresh"
                                onClicked: if (moduleAppLoader._mod) ModuleApi.reloadModule(moduleAppLoader._mod.id, true, null)
                            }

                            UI.Button {
                                text: "Open Software"
                                variant: "secondary"
                                iconName: "packages"
                                onClicked: if (moduleAppLoader._mod) ModuleApi.openSoftware(moduleAppLoader._mod.id)
                            }
                        }
                    }
                }

                Loader {
                    id: pickerLoader
                    anchors.fill: parent
                    active: root.visible && root.appKind === "picker"
                    function ensureSource() {
                        if (active && source.toString() === "") setSource("PickerView.qml", { shellState: root.shellState, isDetached: true });
                    }
                    Component.onCompleted: ensureSource()
                    onActiveChanged: ensureSource()
                    onLoaded: if (item) {
                        item.initFromState();
                        Qt.callLater(() => { if (item) item.forceActiveFocus(); });
                    }
                }
            }
        }
    }
}
