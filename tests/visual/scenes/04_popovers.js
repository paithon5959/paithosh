.pragma library

var SUITE = {
    id: "04_popovers",
    title: "04. PopoverHost & Popovers",
    scenes: [
        {
            id: "popover.launcher-open-search",
            title: "LauncherView (Redesigned Grid, Icon Wells & Footer)",
            source: "shell/components/LauncherView.qml",
            description: "Anchored 580px popover with UI.InputField, category pills + mono count, 36x36 icon wells, and keyboard hint footer.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Launcher", cmds: [{ target: "visualtest", fn: "openPopover", args: ["launcher"] }], afterMs: 480 },
                { type: "assert", label: "Verify openPopover === launcher", prop: "openPopover", expect: "launcher", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Close Launcher", cmds: [{ target: "visualtest", fn: "openPopover", args: [""] }] }
            ]
        },
        {
            id: "popover.launcher-bottom-bar",
            title: "LauncherView (Bottom-Bar Mirror)",
            source: "shell/components/PopoverHost.qml",
            description: "Verifies Item.Bottom transformOrigin and upward slideOffset when barPosition === bottom.",
            steps: [
                { type: "setup", label: "Set Bar → Bottom", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "setBarPosition", args: ["bottom"] }], afterMs: 400 },
                { type: "action", label: "Open Launcher upward", cmds: [{ target: "visualtest", fn: "openPopover", args: ["launcher"] }], afterMs: 520 },
                { type: "action", label: "Close & restore Top bar", cmds: [{ target: "visualtest", fn: "openPopover", args: [""] }, { target: "visualtest", fn: "setBarPosition", args: ["top"] }] }
            ]
        },
        {
            id: "popover.search-inline",
            title: "SearchResultsView + slotSearch",
            source: "shell/components/SearchResultsView.qml",
            description: "Global search opens inline pill input and live results popover.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Search", cmds: [{ target: "visualtest", fn: "openPopover", args: ["search"] }], afterMs: 420 },
                { type: "action", label: "Query: 'theme'", cmds: [{ target: "visualtest", fn: "setSearchQuery", args: ["theme"] }], afterMs: 420 },
                { type: "action", label: "Query: 'settings'", cmds: [{ target: "visualtest", fn: "setSearchQuery", args: ["settings"] }], afterMs: 420 },
                { type: "reset", label: "Close Search", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "popover.clipboard-empty",
            title: "ClipboardView (Empty State)",
            source: "shell/components/ClipboardView.qml",
            description: "Verifies ClipboardView empty-state icon well, UI.InputField, and disabled danger Clear button.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Clipboard (empty)", cmds: [{ target: "visualtest", fn: "openPopover", args: ["clipboard"] }], afterMs: 480 },
                { type: "assert", label: "Verify openPopover === clipboard", prop: "openPopover", expect: "clipboard", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Close Clipboard", cmds: [{ target: "visualtest", fn: "openPopover", args: [""] }] }
            ]
        },
        {
            id: "popover.clipboard-history",
            title: "ClipboardView (Seeded History)",
            source: "shell/components/ClipboardView.qml",
            description: "Seeds realistic clipboard items in sandbox and tests ClipboardView open/close.",
            steps: [
                { type: "setup", label: "Reset & seed clipboard demo", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "seedClipboardDemo" }] },
                { type: "action", label: "Open Clipboard", cmds: [{ target: "visualtest", fn: "openPopover", args: ["clipboard"] }], afterMs: 480 },
                { type: "assert", label: "Verify openPopover === clipboard", prop: "openPopover", expect: "clipboard", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Close Clipboard", cmds: [{ target: "visualtest", fn: "openPopover", args: [""] }] }
            ]
        },
        {
            id: "popover.command-cheatsheet",
            title: "CommandCheatsheetView (.cmd / .?)",
            source: "shell/components/CommandCheatsheetView.qml",
            description: "Opens the Vim-style Command Palette cheatsheet popover below/above Dynamic Island and verifies clean dismissal.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Command Cheatsheet", cmds: [{ target: "visualtest", fn: "openPopover", args: ["cheatsheet"] }], afterMs: 480 },
                { type: "assert", label: "Verify openPopover === cheatsheet", prop: "openPopover", expect: "cheatsheet", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "reset", label: "Close Cheatsheet", cmds: [{ target: "visualtest", fn: "openPopover", args: [""] }] }
            ]
        },
        {
            id: "popover.command-palette-args",
            title: "Command Palette (Args & Live Preview)",
            source: "shell/components/SearchResultsView.qml",
            description: "Verifies shared commands.json registry, argument live preview (.vol 65, .theme nord, .file ~), invalid arg hint, and clean dismissal.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Search in Command Mode (.)", cmds: [{ target: "visualtest", fn: "openPopover", args: ["search"] }, { target: "visualtest", fn: "setSearchQuery", args: ["."] }], afterMs: 420 },
                { type: "assert", label: "Verify openPopover === search", prop: "openPopover", expect: "search", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Preview .vol 65", cmds: [{ target: "visualtest", fn: "setSearchQuery", args: [".vol 65"] }], afterMs: 280 },
                { type: "action", label: "Preview .vol abc (invalid arg)", cmds: [{ target: "visualtest", fn: "setSearchQuery", args: [".vol abc"] }], afterMs: 280 },
                { type: "action", label: "Preview .theme n (ghost + preset)", cmds: [{ target: "visualtest", fn: "setSearchQuery", args: [".theme n"] }], afterMs: 280 },
                { type: "action", label: "Preview .file ~/Downloads", cmds: [{ target: "visualtest", fn: "setSearchQuery", args: [".file ~/Downloads"] }], afterMs: 280 },
                { type: "reset", label: "Close Search", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "popover.dashboard-mission",
            title: "DashboardView (Mission Control)",
            source: "shell/components/tabs/MissionControlTab.qml",
            description: "Opens Control Center Mission tab with telemetry Sparkline and quick toggles.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Dashboard (Mission)", cmds: [{ target: "visualtest", fn: "setDashboardTab", args: ["mission"] }], afterMs: 520 },
                { type: "action", label: "Close Dashboard", cmds: [{ target: "visualtest", fn: "openPopover", args: [""] }] }
            ]
        },
        {
            id: "popover.dashboard-tabs-all",
            title: "DashboardView (All 4 Tabs)",
            source: "shell/components/DashboardView.qml",
            description: "Cycles Mission Control → Task Manager → KDE Connect → Power Station.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Tab 1: Mission", cmds: [{ target: "visualtest", fn: "setDashboardTab", args: ["mission"] }], afterMs: 420 },
                { type: "action", label: "Tab 2: Tasks", cmds: [{ target: "visualtest", fn: "setDashboardTab", args: ["tasks"] }], afterMs: 420 },
                { type: "action", label: "Tab 3: KDE Connect", cmds: [{ target: "visualtest", fn: "setDashboardTab", args: ["kde"] }], afterMs: 420 },
                { type: "action", label: "Tab 4: Power Station", cmds: [{ target: "visualtest", fn: "setDashboardTab", args: ["power"] }], afterMs: 450 },
                { type: "reset", label: "Close Dashboard", cmds: [{ target: "visualtest", fn: "openPopover", args: [""] }] }
            ]
        },
        {
            id: "popover.taskmanager-apps-procs",
            title: "TaskManagerTab (Unified Telemetry & Flat List)",
            source: "shell/components/tabs/TaskManagerTab.qml",
            description: "Spawns a dummy window and opens Task Manager to verify the Unified Telemetry Surface (2x2 hairline grid + integrated meta footer), quiet section/sort controls, and flat hairline-separated Applications/Processes rows with subtle Close/Kill actions.",
            steps: [
                { type: "setup", label: "Reset & spawn dummy app", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "ctl", fn: "dummy-spawn", args: ["Dummy App", "1", ""] }], afterMs: 500 },
                { type: "action", label: "Open Task Manager", cmds: [{ target: "visualtest", fn: "setDashboardTab", args: ["tasks"] }], afterMs: 600 },
                { type: "assert", label: "Verify dashboard popover open", prop: "activePopover", expect: "dashboard", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "reset", label: "Close & cleanup dummy", cmds: [{ target: "visualtest", fn: "openPopover", args: [""] }, { target: "ctl", fn: "dummy-close-all" }] }
            ]
        },
        {
            id: "popover.workspace-overview",
            title: "WorkspaceOverview (With Live Windows)",
            source: "shell/components/WorkspaceOverview.qml",
            description: "Spawns real dummy windows across workspaces 1 & 2 inside nested Hyprland and opens Overview.",
            steps: [
                { type: "setup", label: "Spawn windows on WS 1 & 2", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "ctl", fn: "dummy-spawn", args: ["Terminal WS1", "1", ""] }, { target: "ctl", fn: "dummy-spawn", args: ["Editor WS2", "2", ""] }], afterMs: 500 },
                { type: "action", label: "Open Workspace Overview", cmds: [{ target: "visualtest", fn: "openPopover", args: ["overview"] }], afterMs: 650 },
                { type: "reset", label: "Close Overview & dummy windows", cmds: [{ target: "visualtest", fn: "openPopover", args: [""] }, { target: "ctl", fn: "dummy-close-all" }] }
            ]
        },
        {
            id: "popover.notification-toast",
            title: "NotificationToast (Normal & Bar-Hidden)",
            source: "shell/components/NotificationToast.qml",
            description: "Tests toast entry below visible Island and anchored fallback when Island is hidden.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Push Toast (Bar Visible)", cmds: [{ target: "visualtest", fn: "pushToast", args: ["Hyprland", "Screenshot saved", "~/Pictures/2026-12-08.png"] }], afterMs: 650 },
                { type: "action", label: "Hide Bar + Push Toast", cmds: [{ target: "visualtest", fn: "setManualHideBar", args: ["true"] }, { target: "visualtest", fn: "pushToast", args: ["System", "Bar Hidden Anchor", "Toast aligns cleanly to top edge"] }], afterMs: 650 },
                { type: "reset", label: "Clear toast & restore bar", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "popover.cross-morph-resize",
            title: "Cross-Popover Live Resize Morph",
            source: "shell/components/PopoverHost.qml",
            description: "Transitions directly Launcher → Dashboard → Clipboard → Overview → Search without closing.",
            steps: [
                { type: "setup", label: "Seed clipboard & reset", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "seedClipboardDemo" }] },
                { type: "action", label: "1. Launcher (580px)", cmds: [{ target: "visualtest", fn: "openPopover", args: ["launcher"] }], afterMs: 420 },
                { type: "action", label: "2. Dashboard (420px)", cmds: [{ target: "visualtest", fn: "openPopover", args: ["dashboard"] }], afterMs: 420 },
                { type: "action", label: "3. Clipboard (580px)", cmds: [{ target: "visualtest", fn: "openPopover", args: ["clipboard"] }], afterMs: 420 },
                { type: "action", label: "4. Overview (1060px)", cmds: [{ target: "visualtest", fn: "openPopover", args: ["overview"] }], afterMs: 460 },
                { type: "action", label: "5. Search (440px)", cmds: [{ target: "visualtest", fn: "openPopover", args: ["search"] }], afterMs: 420 },
                { type: "reset", label: "Close popovers", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        }
    ]
};
