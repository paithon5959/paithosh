.pragma library

var SUITE = {
    id: "11_hypr_compositor",
    title: "11. Hyprland Compositor",
    compositors: ["hyprland"],
    scenes: [
        {
            id: "hypr.window-popin-open-close",
            title: "windowsIn (paithoshSpring popin 87%) & windowsOut",
            source: "defaults/hypr/config/animations.lua",
            description: "Spawns and closes real Wayland windows inside nested Hyprland to inspect popin 87% spring curves.",
            steps: [
                { type: "setup", label: "Reset & clear dummy windows", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "ctl", fn: "dummy-close-all" }] },
                { type: "action", label: "Spawn Window #1 (Master)", cmds: [{ target: "ctl", fn: "dummy-spawn", args: ["Master Window", "1", ""] }], afterMs: 520 },
                { type: "action", label: "Spawn Window #2 (Dwindle Split)", cmds: [{ target: "ctl", fn: "dummy-spawn", args: ["Split Window", "1", ""] }], afterMs: 520 },
                { type: "action", label: "Close both (windowsOut)", cmds: [{ target: "ctl", fn: "dummy-close-all" }], afterMs: 480 }
            ]
        },
        {
            id: "hypr.window-float-and-move",
            title: "Floating Toggle & Border Spring",
            source: "defaults/hypr/config/animations.lua",
            description: "Spawns a tiled window, toggles floating, and centers it with real Hyprland border/window springs.",
            steps: [
                { type: "setup", label: "Spawn Window", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "ctl", fn: "dummy-spawn", args: ["Float Target", "1", ""] }], afterMs: 500 },
                { type: "action", label: "Toggle Floating", cmds: [{ target: "hypr", fn: "togglefloating", args: [""] }], afterMs: 450 },
                { type: "action", label: "Center Window", cmds: [{ target: "hypr", fn: "centerwindow", args: [""] }], afterMs: 450 },
                { type: "reset", label: "Close window", cmds: [{ target: "ctl", fn: "dummy-close-all" }] }
            ]
        },
        {
            id: "hypr.workspace-slidefade",
            title: "workspacesIn/Out (slidefade 15%) + slotWs",
            source: "defaults/hypr/config/animations.lua",
            description: "Switches real Hyprland workspaces 1 ↔ 2 ↔ 3 while DynamicIsland slotWs tracks live.",
            steps: [
                { type: "setup", label: "Spawn windows on WS 1 & 2", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "ctl", fn: "dummy-spawn", args: ["WS 1 App", "1", ""] }, { target: "ctl", fn: "dummy-spawn", args: ["WS 2 App", "2", ""] }], afterMs: 550 },
                { type: "action", label: "Switch → Workspace 1", cmds: [{ target: "hypr", fn: "workspace", args: ["1"] }], afterMs: 480 },
                { type: "action", label: "Switch → Workspace 2", cmds: [{ target: "hypr", fn: "workspace", args: ["2"] }], afterMs: 480 },
                { type: "action", label: "Switch → Workspace 3", cmds: [{ target: "hypr", fn: "workspace", args: ["3"] }], afterMs: 480 },
                { type: "reset", label: "Back to WS 1 & cleanup", cmds: [{ target: "hypr", fn: "workspace", args: ["1"] }, { target: "ctl", fn: "dummy-close-all" }] }
            ]
        },
        {
            id: "hypr.fullscreen-island-hide",
            title: "Real Fullscreen → Dynamic Island Auto-Hide",
            source: "shell/components/DynamicIsland.qml",
            description: "Fullscreens a real Wayland window on nested Hyprland and verifies Island auto-hides & returns.",
            steps: [
                { type: "setup", label: "Ensure hideBarFullscreen ON & spawn window", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "setHideBarFullscreen", args: ["true"] }, { target: "ctl", fn: "dummy-spawn", args: ["Fullscreen Test", "1", ""] }], afterMs: 520 },
                { type: "action", label: "Enter Fullscreen (Island hides)", cmds: [{ target: "hypr", fn: "fullscreen", args: ["0"] }], afterMs: 560 },
                { type: "action", label: "Exit Fullscreen (Island returns)", cmds: [{ target: "hypr", fn: "fullscreen", args: ["0"] }], afterMs: 560 },
                { type: "reset", label: "Close window", cmds: [{ target: "ctl", fn: "dummy-close-all" }] }
            ]
        },
        {
            id: "hypr.overlap-island-hide",
            title: "Edge Overlap → Dynamic Island Auto-Hide",
            source: "shell/components/DynamicIsland.qml",
            description: "Moves a floating window into the top bar zone to verify autoHideOnOverlap.",
            steps: [
                { type: "setup", label: "Enable autoHideOnOverlap & spawn float", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "setAutoHideOnOverlap", args: ["true"] }, { target: "ctl", fn: "dummy-spawn", args: ["Overlap Probe", "1", "floating"] }], afterMs: 520 },
                { type: "action", label: "Move Window to Top Edge (overlap)", cmds: [{ target: "ctl", fn: "dummy-move-edge", args: ["top"] }], afterMs: 580 },
                { type: "action", label: "Move Window to Center (reveal)", cmds: [{ target: "ctl", fn: "dummy-move-edge", args: ["center"] }], afterMs: 580 },
                { type: "reset", label: "Close window", cmds: [{ target: "ctl", fn: "dummy-close-all" }] }
            ]
        }
    ]
};
