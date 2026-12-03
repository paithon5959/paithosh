import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import QtWayland.Compositor
import QtWayland.Compositor.XdgShell
import Quickshell
import Quickshell.Io
import "."

// Minimal fallback Wayland compositor for Paithosh Blackspace.
// ponytail: single-output, XdgShell-only (no XWayland/workspaces/layer-shell);
// upgrade only if recovery ever needs X11-only apps or multi-head split.
ShellRoot {
    id: root

    readonly property string socketName: {
        const s = (Quickshell.env("PAISHO_BS_SOCKET") || "").trim();
        return s !== "" ? s : "paisho-blackspace";
    }
    readonly property bool isEglfs: (Quickshell.env("PAISHO_BS_EGLFS") || "").trim() === "1"
    readonly property string cacheDir: {
        const c = (Quickshell.env("PAISHO_CACHE_DIR") || "").trim();
        if (c !== "") return c;
        const xdg = (Quickshell.env("XDG_CACHE_HOME") || "").trim();
        if (xdg !== "") return xdg + "/paisho";
        return (Quickshell.env("HOME") || "/tmp") + "/.cache/paisho";
    }
    readonly property string incidentPath: {
        const p = (Quickshell.env("PAISHO_INCIDENT_FILE") || "").trim();
        return p !== "" ? p : (cacheDir + "/last-incident.json");
    }

    property bool dialogOpen: true
    property string incidentKind: ""
    property string incidentTitle: "Hangman"
    property string incidentSummary: ""
    property string failedRef: ""
    property string rollbackRef: ""
    property string compositorName: "Blackspace Compositor (QtWayland)"
    property string timestampText: ""
    property string logText: ""

    property int nextWindowId: 1
    property int topZ: 10
    property int focusedWindowId: -1

    ListModel { id: windowModel }
    ListModel { id: popupModel }

    FileView {
        id: incidentFile
        path: root.incidentPath
        preload: true
        onLoaded: {
            try {
                const raw = text();
                if (!raw || raw.trim() === "") return;
                const obj = JSON.parse(raw);
                if (typeof obj.kind === "string") root.incidentKind = obj.kind;
                if (typeof obj.title === "string" && obj.title !== "") root.incidentTitle = obj.title;
                if (typeof obj.summary === "string") root.incidentSummary = obj.summary;
                if (typeof obj.failedRef === "string") root.failedRef = obj.failedRef;
                if (typeof obj.rollbackRef === "string") root.rollbackRef = obj.rollbackRef;
                if (typeof obj.compositor === "string" && obj.compositor !== "") root.compositorName = obj.compositor;
                if (typeof obj.timestamp === "string") root.timestampText = obj.timestamp;
                if (typeof obj.log === "string") root.logText = obj.log;
            } catch (e) {
                if (root.logText === "") {
                    root.logText = "Could not parse incident report at " + root.incidentPath;
                }
            }
        }
    }

    function clientEnvSetup() {
        return "unset DISPLAY HYPRLAND_INSTANCE_SIGNATURE; "
            + "export WAYLAND_DISPLAY=\"$1\" "
            + "MOZ_ENABLE_WAYLAND=1 "
            + "OZONE_PLATFORM=wayland "
            + "ELECTRON_OZONE_PLATFORM_HINT=auto "
            + "QT_QPA_PLATFORM=wayland "
            + "GDK_BACKEND=wayland; ";
    }

    function openTerminal() {
        root.dialogOpen = false;
        Quickshell.execDetached([
            "sh", "-c",
            clientEnvSetup()
            + "for t in \"${TERMINAL:-}\" kitty konsole foot alacritty ghostty wezterm xterm; do "
            + "  [ -n \"$t\" ] && command -v \"$t\" >/dev/null 2>&1 && exec \"$t\"; "
            + "done",
            "sh", comp.socketName
        ]);
    }

    function openBrowser() {
        root.dialogOpen = false;
        Quickshell.execDetached([
            "sh", "-c",
            clientEnvSetup()
            + "for b in firefox zen-browser brave brave-browser chromium google-chrome; do "
            + "  if command -v \"$b\" >/dev/null 2>&1; then "
            + "    case \"$b\" in "
            + "      brave*|chromium|google-chrome) exec \"$b\" --ozone-platform=wayland ;; "
            + "      *) exec \"$b\" ;; "
            + "    esac; "
            + "  fi; "
            + "done; "
            + "command -v xdg-open >/dev/null 2>&1 && exec xdg-open https://",
            "sh", comp.socketName
        ]);
    }

    function copyLog() {
        const text = [
            root.incidentTitle,
            root.incidentSummary,
            root.logText
        ].filter(s => s && s !== "").join("\n\n");
        Quickshell.execDetached([
            "sh", "-c",
            "export WAYLAND_DISPLAY=\"$1\"; "
            + "if command -v wl-copy >/dev/null 2>&1; then printf '%s' \"$2\" | wl-copy; fi",
            "sh", comp.socketName, text
        ]);
    }

    function requestRetry() {
        retryProc.running = false;
        retryProc.running = true;
    }

    function focusWindow(wId) {
        root.topZ += 1;
        root.focusedWindowId = wId;
        for (let i = 0; i < windowModel.count; ++i) {
            if (windowModel.get(i).wId === wId) {
                windowModel.setProperty(i, "zOrder", root.topZ);
                break;
            }
        }
    }

    function closeFocusedWindow() {
        for (let i = 0; i < windowModel.count; ++i) {
            const item = windowModel.get(i);
            if (item.wId === root.focusedWindowId && item.toplevel) {
                item.toplevel.sendClose();
                return;
            }
        }
    }

    function removeWindowById(wId) {
        for (let i = 0; i < windowModel.count; ++i) {
            if (windowModel.get(i).wId === wId) {
                windowModel.remove(i);
                break;
            }
        }
        if (root.focusedWindowId === wId) {
            root.focusedWindowId = windowModel.count > 0
                ? windowModel.get(windowModel.count - 1).wId
                : -1;
        }
    }

    function findWindowOrigin(surface) {
        for (let i = 0; i < windowModel.count; ++i) {
            const w = windowModel.get(i);
            if (w.xdgSurface && w.xdgSurface.surface === surface) {
                return { x: w.winX, y: w.winY + 34 };
            }
        }
        return { x: 0, y: 0 };
    }

    Process {
        id: retryProc
        command: [
            "sh", "-c",
            "mkdir -p \"$1\" && : > \"$1/retry-requested\"",
            "sh", root.cacheDir
        ]
        onExited: Qt.quit()
    }

    WaylandCompositor {
        id: comp
        socketName: root.socketName

        WaylandOutput {
            id: primaryOutput
            compositor: comp
            sizeFollowsWindow: true

            XdgOutputV1 {
                name: "Blackspace-1"
                logicalPosition: Qt.point(0, 0)
                logicalSize: Qt.size(outputWin.width, outputWin.height)
            }

            window: Window {
                id: outputWin
                visible: true
                width: 1280
                height: 800
                visibility: root.isEglfs ? Window.FullScreen : Window.Windowed
                color: BlackspaceTheme.pillBg
                title: "Paithosh — Blackspace Compositor"
                onClosing: Qt.quit()

                // Global recovery shortcuts
                Shortcut { sequence: "Meta+T"; onActivated: root.openTerminal() }
                Shortcut { sequence: "Meta+B"; onActivated: root.openBrowser() }
                Shortcut { sequence: "Meta+H"; onActivated: root.dialogOpen = !root.dialogOpen }
                Shortcut { sequence: "Meta+Q"; onActivated: root.closeFocusedWindow() }
                Shortcut { sequence: "Meta+Shift+M"; onActivated: Qt.quit() }

                WaylandMouseTracker {
                    id: mouseTracker
                    anchors.fill: parent
                    windowSystemCursorEnabled: !root.isEglfs

                    // Subtle monochrome shortcut hint on the OLED void
                    Text {
                        z: 1
                        anchors {
                            bottom: parent.bottom
                            bottomMargin: 16
                            horizontalCenter: parent.horizontalCenter
                        }
                        width: Math.min(implicitWidth, Math.max(0, parent.width - 48))
                        text: "Super+T Terminal • Super+B Browser • Super+H Hangman • Super+Q Close"
                        font.family: BlackspaceTheme.fontMono
                        font.pixelSize: 11
                        color: BlackspaceTheme.textMuted
                        elide: Text.ElideRight
                        horizontalAlignment: Text.AlignHCenter
                    }

                    // ==================== CLIENT WINDOWS (Terminal & Browser) ====================
                    Repeater {
                        id: windowRepeater
                        model: windowModel

                        delegate: Rectangle {
                            id: winFrame
                            required property int index
                            required property int wId
                            required property var toplevel
                            required property var xdgSurface
                            required property real winX
                            required property real winY
                            required property real winW
                            required property real winH
                            required property int zOrder
                            required property bool maximized
                            required property bool closing

                            readonly property bool isFocused: root.focusedWindowId === wId
                            readonly property int barH: 34

                            x: maximized ? 0 : winX
                            y: maximized ? (BlackspaceTheme.islandHeight + BlackspaceTheme.topOffsetRest + 10) : winY
                            width: maximized ? outputWin.width : winW
                            height: maximized ? Math.max(280, outputWin.height - y) : winH
                            z: zOrder

                            radius: maximized ? 0 : 14
                            clip: true
                            color: BlackspaceTheme.surfaceBg
                            border.width: maximized ? 0 : 1
                            border.color: isFocused
                                ? Qt.rgba(BlackspaceTheme.text.r, BlackspaceTheme.text.g, BlackspaceTheme.text.b, 0.28)
                                : BlackspaceTheme.borderSubtle

                            property bool entered: false
                            opacity: (entered && !closing) ? 1.0 : 0.0
                            scale: (entered && !closing) ? 1.0 : 0.94

                            Behavior on opacity {
                                NumberAnimation { duration: closing ? 180 : BlackspaceTheme.smoothMs; easing.type: Easing.OutCubic }
                            }
                            Behavior on scale {
                                NumberAnimation {
                                    duration: closing ? 180 : BlackspaceTheme.springMs
                                    easing.type: Easing.OutBack
                                    easing.overshoot: BlackspaceTheme.springOvershoot
                                }
                            }
                            Behavior on border.color {
                                ColorAnimation { duration: 160; easing.type: Easing.OutCubic }
                            }

                            function sendCurrentSize() {
                                if (!toplevel) return;
                                const states = [XdgToplevel.ActivatedState];
                                if (maximized) states.push(XdgToplevel.MaximizedState);
                                toplevel.sendConfigure(Qt.size(Math.max(320, width), Math.max(200, height - barH)), states);
                            }

                            Component.onCompleted: {
                                enterTimer.start();
                                sendCurrentSize();
                                shellItem.takeFocus();
                            }

                            onWidthChanged: sendCurrentSize()
                            onHeightChanged: sendCurrentSize()
                            onMaximizedChanged: sendCurrentSize()

                            Timer {
                                id: enterTimer
                                interval: 16
                                repeat: false
                                onTriggered: winFrame.entered = true
                            }

                            Timer {
                                id: destroyTimer
                                interval: 190
                                repeat: false
                                onTriggered: root.removeWindowById(winFrame.wId)
                            }

                            // 34px monochrome titlebar (drag, maximize, close)
                            Rectangle {
                                id: titleBar
                                anchors {
                                    top: parent.top
                                    left: parent.left
                                    right: parent.right
                                }
                                height: winFrame.barH
                                color: BlackspaceTheme.surfaceRaised

                                Rectangle {
                                    anchors {
                                        left: parent.left
                                        right: parent.right
                                        bottom: parent.bottom
                                    }
                                    height: 1
                                    color: BlackspaceTheme.borderSubtle
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    property point dragStart
                                    onPressed: function(mouse) {
                                        root.focusWindow(winFrame.wId);
                                        shellItem.takeFocus();
                                        dragStart = Qt.point(mouse.x, mouse.y);
                                    }
                                    onPositionChanged: function(mouse) {
                                        if (!pressed || winFrame.maximized) return;
                                        const nx = Math.max(0, Math.min(outputWin.width - 120, winFrame.winX + (mouse.x - dragStart.x)));
                                        const ny = Math.max(BlackspaceTheme.islandHeight + BlackspaceTheme.topOffsetRest + 6,
                                            Math.min(outputWin.height - 80, winFrame.winY + (mouse.y - dragStart.y)));
                                        windowModel.setProperty(winFrame.index, "winX", nx);
                                        windowModel.setProperty(winFrame.index, "winY", ny);
                                    }
                                    onDoubleClicked: {
                                        windowModel.setProperty(winFrame.index, "maximized", !winFrame.maximized);
                                    }
                                }

                                RowLayout {
                                    anchors {
                                        fill: parent
                                        leftMargin: 12
                                        rightMargin: 8
                                    }
                                    spacing: 6

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: (winFrame.toplevel && winFrame.toplevel.title !== "")
                                            ? winFrame.toplevel.title
                                            : ((winFrame.toplevel && winFrame.toplevel.appId !== "") ? winFrame.toplevel.appId : "Window")
                                        font.family: BlackspaceTheme.fontSans
                                        font.pixelSize: 12
                                        font.weight: Font.DemiBold
                                        color: winFrame.isFocused ? BlackspaceTheme.text : BlackspaceTheme.textSub
                                        elide: Text.ElideRight
                                    }

                                    // Maximize / Restore button
                                    Rectangle {
                                        width: 24
                                        height: 24
                                        radius: 8
                                        clip: true
                                        color: maxMouse.containsMouse ? BlackspaceTheme.cardHover : "transparent"
                                        scale: maxMouse.pressed ? 0.92 : 1.0
                                        Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                        Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: BlackspaceTheme.springOvershoot } }

                                        BlackspaceIcon {
                                            anchors.centerIn: parent
                                            sourceName: "maximize"
                                            iconSize: 12
                                            color: BlackspaceTheme.textSub
                                        }

                                        MouseArea {
                                            id: maxMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: windowModel.setProperty(winFrame.index, "maximized", !winFrame.maximized)
                                        }
                                    }

                                    // Close button
                                    Rectangle {
                                        width: 24
                                        height: 24
                                        radius: 8
                                        clip: true
                                        color: closeMouse.containsMouse
                                            ? Qt.rgba(BlackspaceTheme.danger.r, BlackspaceTheme.danger.g, BlackspaceTheme.danger.b, 0.22)
                                            : "transparent"
                                        scale: closeMouse.pressed ? 0.92 : 1.0
                                        Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                        Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: BlackspaceTheme.springOvershoot } }

                                        BlackspaceIcon {
                                            anchors.centerIn: parent
                                            sourceName: "close"
                                            iconSize: 12
                                            color: closeMouse.containsMouse ? BlackspaceTheme.dangerText : BlackspaceTheme.textSub
                                        }

                                        MouseArea {
                                            id: closeMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (winFrame.toplevel) winFrame.toplevel.sendClose();
                                            }
                                        }
                                    }
                                }
                            }

                            // Wayland client surface
                            ShellSurfaceItem {
                                id: shellItem
                                anchors {
                                    top: titleBar.bottom
                                    left: parent.left
                                    right: parent.right
                                    bottom: parent.bottom
                                }
                                shellSurface: winFrame.xdgSurface
                                inputEventsEnabled: true
                                touchEventsEnabled: true
                                onSurfaceDestroyed: {
                                    windowModel.setProperty(winFrame.index, "closing", true);
                                    destroyTimer.start();
                                }
                            }

                            // Click-to-focus overlay (passes events through after raising)
                            MouseArea {
                                anchors.fill: shellItem
                                visible: !winFrame.isFocused
                                onPressed: function(mouse) {
                                    root.focusWindow(winFrame.wId);
                                    shellItem.takeFocus();
                                    mouse.accepted = false;
                                }
                            }

                            // Bottom-right resize grip
                            MouseArea {
                                anchors {
                                    right: parent.right
                                    bottom: parent.bottom
                                }
                                width: 14
                                height: 14
                                visible: !winFrame.maximized
                                cursorShape: Qt.SizeFDiagCursor
                                property point startPt
                                property real startW: 0
                                property real startH: 0
                                onPressed: function(mouse) {
                                    root.focusWindow(winFrame.wId);
                                    startPt = mapToItem(outputWin.contentItem, mouse.x, mouse.y);
                                    startW = winFrame.winW;
                                    startH = winFrame.winH;
                                }
                                onPositionChanged: function(mouse) {
                                    if (!pressed) return;
                                    const cur = mapToItem(outputWin.contentItem, mouse.x, mouse.y);
                                    const nw = Math.max(420, Math.min(outputWin.width - winFrame.winX, startW + (cur.x - startPt.x)));
                                    const nh = Math.max(280, Math.min(outputWin.height - winFrame.winY, startH + (cur.y - startPt.y)));
                                    windowModel.setProperty(winFrame.index, "winW", nw);
                                    windowModel.setProperty(winFrame.index, "winH", nh);
                                }
                            }
                        }
                    }

                    // ==================== XDG POPUPS (Browser menus/dropdowns) ====================
                    Repeater {
                        model: popupModel
                        delegate: ShellSurfaceItem {
                            id: popupItem
                            required property int index
                            required property var popup
                            required property var xdgSurface
                            readonly property var parentOrigin: root.findWindowOrigin(popup && popup.parentXdgSurface ? popup.parentXdgSurface.surface : null)
                            z: 150
                            x: parentOrigin.x + (popup ? popup.configuredGeometry.x : 0)
                            y: parentOrigin.y + (popup ? popup.configuredGeometry.y : 0)
                            shellSurface: xdgSurface
                            inputEventsEnabled: true
                            onSurfaceDestroyed: {
                                if (index >= 0 && index < popupModel.count) popupModel.remove(index);
                            }
                        }
                    }

                    // ==================== HANGMAN RECOVERY BOARD ====================
                    ErrorDialog {
                        id: hangmanDialog
                        z: 200
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: 24
                        width: Math.min(660, Math.max(360, parent.width - 48))
                        height: Math.min(480, Math.max(320, parent.height - 130))
                        mode: "fallback"
                        incidentKind: root.incidentKind
                        titleText: root.incidentTitle
                        summaryText: root.incidentSummary
                        failedRef: root.failedRef
                        rollbackRef: root.rollbackRef
                        compositorName: root.compositorName
                        timestampText: root.timestampText
                        logText: root.logText
                        opacity: root.dialogOpen ? 1.0 : 0.0
                        scale: root.dialogOpen ? 1.0 : 0.94
                        visible: opacity > 0.01

                        Behavior on opacity {
                            NumberAnimation { duration: BlackspaceTheme.smoothMs; easing.type: Easing.OutCubic }
                        }
                        Behavior on scale {
                            NumberAnimation {
                                duration: BlackspaceTheme.springMs
                                easing.type: Easing.OutBack
                                easing.overshoot: BlackspaceTheme.springOvershoot
                            }
                        }

                        onOpenTerminalRequested: root.openTerminal()
                        onOpenBrowserRequested: root.openBrowser()
                        onCopyLogRequested: root.copyLog()
                        onRetryShellRequested: root.requestRetry()
                        onCloseRequested: root.dialogOpen = false
                    }

                    // ==================== BLACKSPACE ISLAND ====================
                    BlackspaceIsland {
                        id: island
                        z: 300
                        anchors {
                            top: parent.top
                            topMargin: BlackspaceTheme.topOffsetRest
                            horizontalCenter: parent.horizontalCenter
                        }
                        mode: "fallback"
                        dialogOpen: root.dialogOpen
                        onToggleDialogRequested: root.dialogOpen = !root.dialogOpen
                        onOpenTerminalRequested: root.openTerminal()
                        onOpenBrowserRequested: root.openBrowser()
                    }

                    // Minimal monochrome pointer cursor for bare-TTY eglfs mode
                    Canvas {
                        visible: root.isEglfs
                        z: 999
                        x: mouseTracker.mouseX
                        y: mouseTracker.mouseY
                        width: 18
                        height: 22
                        onPaint: {
                            const ctx = getContext("2d");
                            ctx.reset();
                            ctx.beginPath();
                            ctx.moveTo(1, 1);
                            ctx.lineTo(1, 18);
                            ctx.lineTo(5.5, 13.5);
                            ctx.lineTo(9.5, 20);
                            ctx.lineTo(12, 18.8);
                            ctx.lineTo(8, 12.2);
                            ctx.lineTo(14.5, 12.2);
                            ctx.closePath();
                            ctx.fillStyle = "#ffffff";
                            ctx.fill();
                            ctx.lineWidth = 1.2;
                            ctx.strokeStyle = "#000000";
                            ctx.stroke();
                        }
                        Component.onCompleted: requestPaint()
                    }
                }
            }
        }

        XdgShell {
            onToplevelCreated: function(toplevel, xdgSurface) {
                const wId = root.nextWindowId++;
                root.topZ += 1;
                const cascade = ((windowModel.count) % 5) * 28;
                const w = Math.min(1040, Math.max(560, outputWin.width - 96));
                const h = Math.min(680, Math.max(400, outputWin.height - 136));
                const x = Math.max(24, Math.round((outputWin.width - w) / 2) + cascade);
                const y = Math.max(
                    BlackspaceTheme.islandHeight + BlackspaceTheme.topOffsetRest + 14,
                    Math.round((outputWin.height - h) / 2) + 18 + cascade
                );
                windowModel.append({
                    wId: wId,
                    toplevel: toplevel,
                    xdgSurface: xdgSurface,
                    winX: x,
                    winY: y,
                    winW: w,
                    winH: h,
                    zOrder: root.topZ,
                    maximized: false,
                    closing: false
                });
                root.focusedWindowId = wId;
            }

            onPopupCreated: function(popup, xdgSurface) {
                popupModel.append({
                    popup: popup,
                    xdgSurface: xdgSurface
                });
            }
        }

        XdgDecorationManagerV1 {
            preferredMode: XdgToplevel.ServerSideDecoration
        }

        XdgOutputManagerV1 {}
    }
}
