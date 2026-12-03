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
    property string incidentTitle: "Hangman"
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

    function waylandClientEnv() {
        return "unset DISPLAY HYPRLAND_INSTANCE_SIGNATURE; " +
            "export MOZ_ENABLE_WAYLAND=1 OZONE_PLATFORM=wayland ELECTRON_OZONE_PLATFORM_HINT=auto QT_QPA_PLATFORM=wayland GDK_BACKEND=wayland; ";
    }

    function openTerminal() {
        Quickshell.execDetached([
            "sh", "-c",
            waylandClientEnv() +
            "for t in \"${TERMINAL:-}\" kitty konsole foot alacritty ghostty wezterm xterm; do " +
            "  [ -n \"$t\" ] && command -v \"$t\" >/dev/null 2>&1 && exec \"$t\"; " +
            "done"
        ]);
    }

    function openBrowser() {
        Quickshell.execDetached([
            "sh", "-c",
            waylandClientEnv() +
            "for b in firefox zen-browser brave brave-browser chromium google-chrome; do " +
            "  if command -v \"$b\" >/dev/null 2>&1; then " +
            "    case \"$b\" in " +
            "      brave*|chromium|google-chrome) exec \"$b\" --ozone-platform=wayland ;; " +
            "      *) exec \"$b\" ;; " +
            "    esac; " +
            "  fi; " +
            "done; " +
            "if command -v flatpak >/dev/null 2>&1; then " +
            "  for id in com.brave.Browser org.mozilla.firefox app.zen_browser.zen org.chromium.Chromium com.google.Chrome io.gitlab.librewolf-community; do " +
            "    if flatpak info \"$id\" >/dev/null 2>&1; then " +
            "      case \"$id\" in " +
            "        com.brave.Browser|org.chromium.Chromium|com.google.Chrome) exec flatpak run --socket=wayland \"$id\" --ozone-platform=wayland ;; " +
            "        *) exec flatpak run --socket=wayland \"$id\" ;; " +
            "      esac; " +
            "    fi; " +
            "  done; " +
            "fi; " +
            "command -v xdg-open >/dev/null 2>&1 && exec xdg-open https://"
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

            // Faint Black Space whispers in the void
            Repeater {
                model: [
                    { tx: 0.10, ty: 0.22, msg: "you are not supposed to be here" },
                    { tx: 0.72, ty: 0.18, msg: "something is behind you" },
                    { tx: 0.12, ty: 0.78, msg: "do not look back" },
                    { tx: 0.68, ty: 0.82, msg: "waiting for something to happen?" }
                ]
                delegate: Text {
                    required property var modelData
                    required property int index
                    x: Math.max(24, Math.min(parent.width - width - 24, parent.width * modelData.tx))
                    y: Math.max(84, Math.min(parent.height - height - 24, parent.height * modelData.ty))
                    text: modelData.msg
                    font.family: BlackspaceTheme.fontMono
                    font.pixelSize: 11
                    color: BlackspaceTheme.text
                    opacity: 0.10

                    SequentialAnimation on opacity {
                        loops: Animation.Infinite
                        PauseAnimation { duration: 1400 + index * 900 }
                        NumberAnimation { to: 0.24; duration: 2400; easing.type: Easing.InOutSine }
                        NumberAnimation { to: 0.06; duration: 2800; easing.type: Easing.InOutSine }
                    }
                }
            }

            // Hangman sketch revealed behind the dialog
            Item {
                anchors.centerIn: parent
                anchors.verticalCenterOffset: 24
                width: 260
                height: 300
                opacity: root.dialogOpen ? 0.18 : 0.72

                Behavior on opacity {
                    NumberAnimation { duration: BlackspaceTheme.smoothMs; easing.type: Easing.OutCubic }
                }

                Canvas {
                    id: hangmanCanvas
                    anchors {
                        top: parent.top
                        horizontalCenter: parent.horizontalCenter
                    }
                    width: 220
                    height: 240
                    onPaint: {
                        const ctx = getContext("2d");
                        ctx.reset();
                        ctx.strokeStyle = "#ffffff";
                        ctx.lineCap = "round";
                        ctx.lineJoin = "round";

                        function scratchLine(x1, y1, x2, y2, w) {
                            const j = [
                                [0, 0, 0, 0, 0.85, w],
                                [-1.1, 0.8, 1.2, -0.7, 0.42, w * 0.72],
                                [1.0, -0.9, -0.8, 1.1, 0.30, w * 0.55]
                            ];
                            for (let i = 0; i < j.length; ++i) {
                                ctx.globalAlpha = j[i][4];
                                ctx.lineWidth = j[i][5];
                                ctx.beginPath();
                                ctx.moveTo(x1 + j[i][0], y1 + j[i][1]);
                                ctx.lineTo(x2 + j[i][2], y2 + j[i][3]);
                                ctx.stroke();
                            }
                        }

                        // Gallows (slightly uneven, scratched)
                        scratchLine(28, 226, 146, 223, 2.3);
                        scratchLine(68, 225, 66, 22, 2.4);
                        scratchLine(65, 23, 158, 25, 2.2);
                        scratchLine(67, 58, 102, 23, 1.8);

                        // Rope & noose knot
                        scratchLine(156, 25, 156, 56, 1.7);
                        ctx.globalAlpha = 0.75;
                        ctx.lineWidth = 1.6;
                        ctx.beginPath();
                        ctx.ellipse(156, 58, 5, 3, 0, 0, Math.PI * 2);
                        ctx.stroke();

                        // Faceless tilted head (no eyes)
                        for (let i = 0; i < 2; ++i) {
                            ctx.globalAlpha = i === 0 ? 0.85 : 0.38;
                            ctx.lineWidth = i === 0 ? 2.0 : 1.3;
                            ctx.beginPath();
                            ctx.arc(154 + i * 1.2, 78 - i * 0.8, 19 + i * 0.6, 0, Math.PI * 2);
                            ctx.stroke();
                        }

                        // Limp body & hanging limbs
                        scratchLine(155, 97, 157, 156, 2.0);
                        scratchLine(156, 109, 139, 146, 1.8);
                        scratchLine(156, 109, 171, 148, 1.8);
                        scratchLine(157, 156, 144, 202, 1.9);
                        scratchLine(157, 156, 169, 204, 1.9);
                    }
                    Component.onCompleted: requestPaint()
                }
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
                titleText: "Hangman"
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
