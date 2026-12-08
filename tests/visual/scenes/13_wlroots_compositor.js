.pragma library

var SUITE = {
    id: "13_wlroots_compositor",
    title: "13. wlroots Compositor (Labwc / MangoWM)",
    compositors: ["labwc", "mangowm", "wlroots"],
    scenes: [
        {
            id: "wlr.toplevel-lifecycle",
            title: "Toplevel Lifecycle & Compositor State",
            source: "shell/services/wm/WlrootsBackend.qml",
            description: "Spawns real Wayland dummy windows on a wlroots stage and queries CompositorService runtime state.",
            steps: [
                { type: "setup", label: "Reset & clear dummy windows", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "ctl", fn: "dummy-close-all" }] },
                { type: "action", label: "Spawn Window #1", cmds: [{ target: "ctl", fn: "dummy-spawn", args: ["Labwc Window 1", "1", ""] }], afterMs: 520 },
                { type: "action", label: "Spawn Window #2", cmds: [{ target: "ctl", fn: "dummy-spawn", args: ["Labwc Window 2", "1", ""] }], afterMs: 520 },
                { type: "assert", label: "Verify isWlroots = true", cmds: [{ target: "visualtest", fn: "getCompositorState" }], prop: "isWlroots", expect: true },
                { type: "reset", label: "Close dummy windows", cmds: [{ target: "ctl", fn: "dummy-close-all" }] }
            ]
        },
        {
            id: "wlr.workspace-switch",
            title: "Workspace Switch + Dynamic Island slotWs",
            source: "shell/services/wm/WlrootsBackend.qml",
            description: "Switches workspaces 1 <-> 2 <-> 3 via wm-dispatch and verifies DynamicIsland slotWs updates.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }], afterMs: 360 },
                { type: "action", label: "Switch -> Workspace 1", cmds: [{ target: "wm", fn: "workspace", args: ["1"] }], afterMs: 480 },
                { type: "action", label: "Switch -> Workspace 2", cmds: [{ target: "wm", fn: "workspace", args: ["2"] }], afterMs: 480 },
                { type: "action", label: "Switch -> Workspace 3", cmds: [{ target: "wm", fn: "workspace", args: ["3"] }], afterMs: 480 },
                { type: "reset", label: "Back to WS 1", cmds: [{ target: "wm", fn: "workspace", args: ["1"] }] }
            ]
        },
        {
            id: "wlr.fullscreen-island-hide",
            title: "Fullscreen Toplevel -> Dynamic Island Auto-Hide",
            source: "shell/components/DynamicIsland.qml",
            description: "Toggles fullscreen on a real Wayland window on wlroots and verifies Island auto-hides and returns.",
            steps: [
                { type: "setup", label: "Enable hideBarFullscreen & spawn window", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "setHideBarFullscreen", args: ["true"] }, { target: "ctl", fn: "dummy-spawn", args: ["Wlr Fullscreen", "1", ""] }], afterMs: 520 },
                { type: "action", label: "Enter Fullscreen (Island hides)", cmds: [{ target: "wm", fn: "fullscreen", args: ["0"] }], afterMs: 560 },
                { type: "action", label: "Exit Fullscreen (Island returns)", cmds: [{ target: "wm", fn: "fullscreen", args: ["0"] }], afterMs: 560 },
                { type: "reset", label: "Close dummy windows", cmds: [{ target: "ctl", fn: "dummy-close-all" }] }
            ]
        },
        {
            id: "wlr.settings-hyprland-only-badges",
            title: "Settings: Session Compositor & Hyprland-only Badges",
            source: "shell/components/SettingsView.qml",
            description: "Inspects System, Appearance, Input, and Island settings pages to verify Session Compositor cards and dimmed Hyprland-only badges.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Settings -> System", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["system", ""] }], afterMs: 520 },
                { type: "action", label: "Open Settings -> Appearance", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["appearance", ""] }], afterMs: 520 },
                { type: "action", label: "Open Settings -> Input", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["input", ""] }], afterMs: 520 },
                { type: "action", label: "Open Settings -> Island", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["island", ""] }], afterMs: 520 },
                { type: "reset", label: "Close Settings", cmds: [{ target: "visualtest", fn: "openIslandApp", args: [""] }] }
            ]
        },
        {
            id: "wlr.overview-and-display",
            title: "Workspace Overview & Display Portal",
            source: "shell/components/WorkspaceOverview.qml",
            description: "Opens Workspace Overview and Display Share Portal on wlroots using wlr-randr + ToplevelManager.",
            steps: [
                { type: "setup", label: "Spawn dummy window", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "ctl", fn: "dummy-spawn", args: ["Overview Probe", "1", ""] }], afterMs: 520 },
                { type: "action", label: "Open Workspace Overview", cmds: [{ target: "visualtest", fn: "openPopover", args: ["overview"] }], afterMs: 560 },
                { type: "action", label: "Close Overview", cmds: [{ target: "visualtest", fn: "openPopover", args: [""] }], afterMs: 360 },
                { type: "action", label: "Open Display Portal", cmds: [{ target: "visualtest", fn: "openPortal", args: ["display"] }], afterMs: 520 },
                { type: "reset", label: "Reset & close dummy windows", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "ctl", fn: "dummy-close-all" }] }
            ]
        }
    ]
};
