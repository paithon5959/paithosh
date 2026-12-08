.pragma library

var SUITE = {
    id: "01_island_core",
    title: "01. Dynamic Island Core",
    scenes: [
        {
            id: "island.open-settings-morph",
            title: "Open / Close Morph (Settings)",
            source: "shell/components/DynamicIsland.qml",
            description: "Pill morphs from 54px capsule (r:26) to expanded Tier-3 container (r:18) with gooey auto-off.",
            steps: [
                { type: "setup", label: "Reset to normal pill", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Expand Island → Settings (Home)", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["home", ""] }], afterMs: 520 },
                { type: "assert", label: "Verify islandApp === settings", prop: "islandApp", expect: "settings", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Switch inner page → Appearance", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["appearance", ""] }], afterMs: 420 },
                { type: "action", label: "Collapse back to nucleus pill", cmds: [{ target: "visualtest", fn: "openIslandApp", args: [""] }], afterMs: 480 },
                { type: "assert", label: "Verify islandApp === ''", prop: "islandApp", expect: "", cmds: [{ target: "visualtest", fn: "getState" }] }
            ]
        },
        {
            id: "island.open-files-morph",
            title: "Open / Close Morph (Files)",
            source: "shell/components/DynamicIsland.qml",
            description: "Morph-expanded FilesView with filesCardMask and two-pane sidebar transition.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Expand Island → Files", cmds: [{ target: "visualtest", fn: "openIslandApp", args: ["files"] }], afterMs: 520 },
                { type: "assert", label: "Verify islandApp === files", prop: "islandApp", expect: "files", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Collapse Files → Pill", cmds: [{ target: "visualtest", fn: "openIslandApp", args: [""] }], afterMs: 480 }
            ]
        },
        {
            id: "island.corner-radius-variants",
            title: "Corner Radius Presets (26 / 20 / 14)",
            source: "shell/components/DynamicIsland.qml",
            description: "Live islandRadius interpolation across Default (26px), Rounded (20px), and Compact (14px).",
            steps: [
                { type: "setup", label: "Reset & show focus pill", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "setFocusTitle", args: ["Corner Radius Test"] }] },
                { type: "action", label: "Radius: 26px (Default)", cmds: [{ target: "visualtest", fn: "setIslandCornerRadius", args: ["26px (Default)"] }], afterMs: 420 },
                { type: "action", label: "Radius: 20px (Rounded)", cmds: [{ target: "visualtest", fn: "setIslandCornerRadius", args: ["20px (Rounded)"] }], afterMs: 420 },
                { type: "action", label: "Radius: 14px (Compact)", cmds: [{ target: "visualtest", fn: "setIslandCornerRadius", args: ["14px (Compact)"] }], afterMs: 420 },
                { type: "reset", label: "Restore 26px (Default)", cmds: [{ target: "visualtest", fn: "setIslandCornerRadius", args: ["26px (Default)"] }, { target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "island.hover-and-peek",
            title: "Edge Offset & Super-Peek Reveal",
            source: "shell/components/DynamicIsland.qml",
            description: "Tests topEdgeOffset (12px vs 4px) and Super-Peek reveal when the bar is manually hidden.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "toggle", label: "Top Edge Offset (12px ↔ 4px)", onCmds: [{ target: "visualtest", fn: "setTopEdgeOffset", args: ["false"] }], offCmds: [{ target: "visualtest", fn: "setTopEdgeOffset", args: ["true"] }] },
                { type: "action", label: "Hide bar manually", cmds: [{ target: "visualtest", fn: "setManualHideBar", args: ["true"] }], afterMs: 450 },
                { type: "action", label: "Trigger Super-Peek reveal", cmds: [{ target: "visualtest", fn: "setSuperPeek", args: ["true", "true"] }], afterMs: 480 },
                { type: "action", label: "Release Super-Peek", cmds: [{ target: "visualtest", fn: "setSuperPeek", args: ["false", "false"] }], afterMs: 450 },
                { type: "reset", label: "Restore visible bar", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "island.bar-position-top-bottom",
            title: "Top ↔ Bottom Symmetry",
            source: "shell/components/DynamicIsland.qml",
            description: "Flips DynamicIsland edge, transformOrigin, and expanded header/strip stack order.",
            steps: [
                { type: "setup", label: "Reset & open Settings", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "openSettingsPage", args: ["layout", ""] }], afterMs: 480 },
                { type: "action", label: "Move bar → Bottom", cmds: [{ target: "visualtest", fn: "setBarPosition", args: ["bottom"] }], afterMs: 520 },
                { type: "assert", label: "Verify barPosition === bottom", prop: "barPosition", expect: "bottom", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Collapse to bottom pill", cmds: [{ target: "visualtest", fn: "openIslandApp", args: [""] }], afterMs: 450 },
                { type: "action", label: "Move bar → Top", cmds: [{ target: "visualtest", fn: "setBarPosition", args: ["top"] }], afterMs: 480 }
            ]
        },
        {
            id: "island.visibility-modes",
            title: "Visibility Modes (Manual / Reserve / Dodge)",
            source: "shell/components/DynamicIsland.qml",
            description: "Exercises manualHideBar, reserveIslandSpace exclusive zone, and dodgeCursor flags.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "toggle", label: "Manual Hide Bar", onCmds: [{ target: "visualtest", fn: "setManualHideBar", args: ["true"] }], offCmds: [{ target: "visualtest", fn: "setManualHideBar", args: ["false"] }] },
                { type: "toggle", label: "Reserve Exclusive Space", onCmds: [{ target: "visualtest", fn: "setReserveSpace", args: ["true"] }], offCmds: [{ target: "visualtest", fn: "setReserveSpace", args: ["false"] }] },
                { type: "toggle", label: "Dodge Cursor Mode", onCmds: [{ target: "visualtest", fn: "setDodgeCursor", args: ["true"] }], offCmds: [{ target: "visualtest", fn: "setDodgeCursor", args: ["false"] }] },
                { type: "reset", label: "Reset visibility flags", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "island.8-state-full-matrix",
            title: "All 8 Bar States Matrix",
            source: "shell/components/DynamicIsland.qml",
            description: "Cycles all 8 combinations of Focus, Media, and Notification Badge.",
            steps: [
                { type: "setup", label: "1. Normal (idle)", cmds: [{ target: "visualtest", fn: "resetAll" }], afterMs: 360 },
                { type: "action", label: "2. Focus only", cmds: [{ target: "paithosh", fn: "applyState", args: ["focus"] }], afterMs: 380 },
                { type: "action", label: "3. Media only", cmds: [{ target: "paithosh", fn: "applyState", args: ["media"] }], afterMs: 420 },
                { type: "action", label: "4. Notif badge only", cmds: [{ target: "paithosh", fn: "applyState", args: ["notif"] }], afterMs: 380 },
                { type: "action", label: "5. Focus + Notif", cmds: [{ target: "paithosh", fn: "applyState", args: ["focus-notif"] }], afterMs: 420 },
                { type: "action", label: "6. Focus + Media", cmds: [{ target: "paithosh", fn: "applyState", args: ["focus-media"] }], afterMs: 420 },
                { type: "action", label: "7. Media + Notif", cmds: [{ target: "paithosh", fn: "applyState", args: ["media-notif"] }], afterMs: 420 },
                { type: "action", label: "8. All (Focus + Media + Notif)", cmds: [{ target: "paithosh", fn: "applyState", args: ["all"] }], afterMs: 460 },
                { type: "reset", label: "Return to Normal", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "island.pairwise-3way-swaps",
            title: "Pairwise & 3-Way → 1-Way Swaps",
            source: "shell/components/DynamicIsland.qml",
            description: "Tests rapid 3-way to 1-way and 2-way to 2-way swaps for zero text poke-out or phase lag.",
            steps: [
                { type: "setup", label: "Start in All (3-way)", cmds: [{ target: "paithosh", fn: "applyState", args: ["all"] }], afterMs: 450 },
                { type: "action", label: "Swap 3-way → Focus only", cmds: [{ target: "paithosh", fn: "applyState", args: ["focus"] }], afterMs: 420 },
                { type: "action", label: "Swap Focus → Media + Notif", cmds: [{ target: "paithosh", fn: "applyState", args: ["media-notif"] }], afterMs: 420 },
                { type: "action", label: "Swap Media+Notif → Focus+Media", cmds: [{ target: "paithosh", fn: "applyState", args: ["focus-media"] }], afterMs: 420 },
                { type: "action", label: "Swap Focus+Media → Normal", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "island.text-containment-stress",
            title: "Long-Text Containment Stress",
            source: "shell/components/DynamicIsland.qml",
            description: "Feeds extreme window titles alongside Media + Notif to verify strict elision & clipping.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Long title (solo)", cmds: [{ target: "visualtest", fn: "setFocusTitle", args: ["Very Long Chromium Window Title — Testing Strict Text Containment Inside Dynamic Island Pill 2026"] }], afterMs: 440 },
                { type: "action", label: "Add Media + Notif under stress", cmds: [{ target: "visualtest", fn: "setMediaPreview", args: ["true", "true"] }, { target: "visualtest", fn: "setNotifBadge", args: ["true"] }], afterMs: 460 },
                { type: "action", label: "Ultra-wide unbroken token", cmds: [{ target: "visualtest", fn: "setFocusTitle", args: ["super_long_unbroken_identifier_without_spaces_0123456789_abcdef_containment_check"] }], afterMs: 440 },
                { type: "reset", label: "Clear stress state", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        }
    ]
};
