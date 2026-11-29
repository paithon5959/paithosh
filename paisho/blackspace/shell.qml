import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "."

ShellRoot {
    id: root

    readonly property string mode: {
        const m = (Quickshell.env("PAISHO_MODE") || "fallback").trim().toLowerCase();
        if (m === "preview" || m === "notice") return m;
        return "fallback";
    }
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
    property string incidentTitle: mode === "preview" ? "Blackspace Preview" : "Blackspace Recovery"
    property string incidentSummary: ""
    property string failedRef: ""
    property string rollbackRef: ""
    property string compositorName: ""
    property string timestampText: ""
    property string logText: ""

    FileView {
        id: incidentFile
        path: root.incidentPath
        preload: root.mode !== "preview"
        onLoaded: {
            if (root.mode === "preview") return;
            try {
                const raw = text();
                if (!raw || raw.trim() === "") return;
                const obj = JSON.parse(raw);
                if (typeof obj.kind === "string") root.incidentKind = obj.kind;
                if (typeof obj.title === "string" && obj.title !== "") root.incidentTitle = obj.title;
                if (typeof obj.summary === "string") root.incidentSummary = obj.summary;
                if (typeof obj.failedRef === "string") root.failedRef = obj.failedRef;
                if (typeof obj.rollbackRef === "string") root.rollbackRef = obj.rollbackRef;
                if (typeof obj.compositor === "string") root.compositorName = obj.compositor;
                if (typeof obj.timestamp === "string") root.timestampText = obj.timestamp;
                if (typeof obj.log === "string") root.logText = obj.log;
            } catch (e) {
                if (root.logText === "") {
                    root.logText = "Could not parse incident report at " + root.incidentPath;
                }
            }
        }
    }

    function openTerminal() {
        Quickshell.execDetached([
            "sh", "-c",
            "for t in \"${TERMINAL:-}\" kitty konsole foot alacritty ghostty wezterm xterm; do " +
            "  [ -n \"$t\" ] && command -v \"$t\" >/dev/null 2>&1 && exec \"$t\"; " +
            "done"
        ]);
    }

    function openBrowser() {
        Quickshell.execDetached([
            "sh", "-c",
            "if command -v xdg-open >/dev/null 2>&1; then exec xdg-open https://; fi; " +
            "for b in brave brave-browser firefox zen-browser chromium google-chrome; do " +
            "  command -v \"$b\" >/dev/null 2>&1 && exec \"$b\"; " +
            "done"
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
            "if command -v wl-copy >/dev/null 2>&1; then printf '%s' \"$1\" | wl-copy; fi",
            "sh",
            text
        ]);
    }

    function requestRetry() {
        retryProc.running = false;
        retryProc.running = true;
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

    // ==================== 1. FALLBACK MODE ====================
    Variants {
        model: root.mode === "fallback" ? Quickshell.screens : []

        PanelWindow {
            required property var modelData
            screen: modelData
            anchors { top: true; bottom: true; left: true; right: true }
            color: BlackspaceTheme.pillBg
            WlrLayershell.layer: WlrLayer.Background
            WlrLayershell.exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "paisho-blackspace-void"
        }
    }

    Variants {
        model: root.mode === "fallback" ? Quickshell.screens : []

        PanelWindow {
            id: islandWin
            required property var modelData
            screen: modelData
            anchors { top: true; bottom: true; left: true; right: true }
            color: "transparent"
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "paisho-blackspace-island"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

            mask: Region {
                item: fallbackIsland
            }

            BlackspaceIsland {
                id: fallbackIsland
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
        }
    }

    FloatingWindow {
        id: fallbackDialogWin
        visible: root.mode === "fallback" && root.dialogOpen
        implicitWidth: 660
        implicitHeight: 480
        minimumSize: Qt.size(520, 360)
        title: "Blackspace — Recovery"
        color: "transparent"
        onClosed: root.dialogOpen = false

        ErrorDialog {
            anchors.fill: parent
            mode: "fallback"
            incidentKind: root.incidentKind
            titleText: root.incidentTitle
            summaryText: root.incidentSummary
            failedRef: root.failedRef
            rollbackRef: root.rollbackRef
            compositorName: root.compositorName
            timestampText: root.timestampText
            logText: root.logText
            onOpenTerminalRequested: root.openTerminal()
            onOpenBrowserRequested: root.openBrowser()
            onCopyLogRequested: root.copyLog()
            onRetryShellRequested: root.requestRetry()
            onCloseRequested: root.dialogOpen = false
        }
    }

    // ==================== 2. PREVIEW MODE ("Can i see inside?") ====================
    FloatingWindow {
        id: previewWin
        visible: root.mode === "preview"
        fullscreen: true
        title: "Blackspace"
        color: BlackspaceTheme.pillBg
        onClosed: Qt.quit()

        Item {
            anchors.fill: parent
            focus: true
            Keys.onEscapePressed: {
                if (root.dialogOpen) root.dialogOpen = false;
                else Qt.quit();
            }

            BlackspaceIsland {
                id: previewIsland
                anchors {
                    top: parent.top
                    topMargin: BlackspaceTheme.topOffsetRest
                    horizontalCenter: parent.horizontalCenter
                }
                mode: "preview"
                dialogOpen: root.dialogOpen
                onToggleDialogRequested: root.dialogOpen = !root.dialogOpen
                onOpenTerminalRequested: root.openTerminal()
                onOpenBrowserRequested: root.openBrowser()
            }

            ErrorDialog {
                anchors.centerIn: parent
                anchors.verticalCenterOffset: 24
                width: Math.min(640, parent.width - 48)
                height: Math.min(440, parent.height - 140)
                mode: "preview"
                titleText: "Blackspace Preview"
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
                onCloseRequested: root.dialogOpen = false
            }
        }
    }

    // ==================== 3. ROLLBACK NOTICE MODE ====================
    FloatingWindow {
        id: noticeWin
        visible: root.mode === "notice"
        implicitWidth: 640
        implicitHeight: 460
        minimumSize: Qt.size(500, 340)
        title: "Paithosh — Shell Rolled Back"
        color: "transparent"
        onClosed: Qt.quit()

        ErrorDialog {
            anchors.fill: parent
            mode: "notice"
            incidentKind: root.incidentKind
            titleText: root.incidentTitle
            summaryText: root.summaryTextFallback
            failedRef: root.failedRef
            rollbackRef: root.rollbackRef
            compositorName: root.compositorName
            timestampText: root.timestampText
            logText: root.logText
            onOpenTerminalRequested: root.openTerminal()
            onOpenBrowserRequested: root.openBrowser()
            onCopyLogRequested: root.copyLog()
            onCloseRequested: Qt.quit()
        }
    }

    readonly property string summaryTextFallback: root.incidentSummary !== ""
        ? root.incidentSummary
        : "Paithosh rolled back to an earlier working commit after an error."
}
