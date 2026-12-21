.pragma library

var SUITE = {
    id: "03_liquid_splits",
    title: "03. Liquid Split Pills & Gooey",
    scenes: [
        {
            id: "split.media-pill",
            title: "Media Liquid Split Pill",
            source: "shell/components/LiquidSplitSlot.qml",
            description: "Gooey bud-out of mediaSlotWrap, play/pause state switch, and smooth collapse.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Bud out Media Split (Playing)", cmds: [{ target: "visualtest", fn: "setMediaPreview", args: ["true", "true"] }], afterMs: 520 },
                { type: "action", label: "Pause Media", cmds: [{ target: "visualtest", fn: "setMediaPreview", args: ["true", "false"] }], afterMs: 420 },
                { type: "action", label: "Resume Media", cmds: [{ target: "visualtest", fn: "setMediaPreview", args: ["true", "true"] }], afterMs: 420 },
                { type: "action", label: "Collapse Media Split", cmds: [{ target: "visualtest", fn: "setMediaPreview", args: ["false", "true"] }] }
            ]
        },
        {
            id: "split.media-pill-mix",
            title: "Media Split Pill (Mix Ring Pulse & Next Track)",
            source: "shell/components/DynamicIsland.qml",
            description: "Verifies album ring pulse, 'Next to track..' intro animation, then next track title + artist reveal with strict elide containment.",
            steps: [
                { type: "setup", label: "Reset stage & open Media", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "setMediaPreview", args: ["true", "true"] }], afterMs: 480 },
                { type: "action", label: "Start mix (Next to track.. → title & artist)", cmds: [{ target: "visualtest", fn: "setMediaMixPreview", args: ["true", "Midnight Echo", "Nujabes"] }], afterMs: 2400 },
                { type: "action", label: "Mix long title & artist containment", cmds: [{ target: "visualtest", fn: "setMediaMixPreview", args: ["true", "A Very Long Next Track Title That Must Elide Cleanly", "A Very Long Artist Name For Containment"] }], afterMs: 900 },
                { type: "action", label: "Finish mix (restore current track)", cmds: [{ target: "visualtest", fn: "setMediaMixPreview", args: ["false", "", ""] }], afterMs: 650 },
                { type: "reset", label: "Collapse Media Split", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "split.alert-overheat-battery",
            title: "Alert Liquid Split (Overheat & Low Battery)",
            source: "shell/components/DynamicIsland.qml",
            description: "alertSlotWrap semantic warn/danger split pill transitions.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Alert Mode 1: Overheat", cmds: [{ target: "visualtest", fn: "setAlertMode", args: ["1"] }], afterMs: 520 },
                { type: "action", label: "Alert Mode 2: Low Battery", cmds: [{ target: "visualtest", fn: "setAlertMode", args: ["2"] }], afterMs: 520 },
                { type: "action", label: "Clear Alert", cmds: [{ target: "visualtest", fn: "setAlertMode", args: ["0"] }] }
            ]
        },
        {
            id: "split.macro-clipboard",
            title: "Macro Clipboard Split Pill",
            source: "shell/components/DynamicIsland.qml",
            description: "macroSlotWrap transitions across recording, ready, and pasting phases.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Phase: Recording (3 items)", cmds: [{ target: "visualtest", fn: "setMacroPreview", args: ["recording", "3"] }], afterMs: 480 },
                { type: "action", label: "Phase: Ready (5 items)", cmds: [{ target: "visualtest", fn: "setMacroPreview", args: ["ready", "5"] }], afterMs: 480 },
                { type: "action", label: "Phase: Pasting", cmds: [{ target: "visualtest", fn: "setMacroPreview", args: ["pasting", "5"] }], afterMs: 480 },
                { type: "reset", label: "Clear Macro Split", cmds: [{ target: "visualtest", fn: "setMacroPreview", args: ["idle", "0"] }] }
            ]
        },
        {
            id: "split.module-split",
            title: "ModuleApi Split Pill",
            source: "shell/components/DynamicIsland.qml",
            description: "Generic modSplitSlotWrap driven by ModuleApi.setSplitPill.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Show Accent Split", cmds: [{ target: "visualtest", fn: "setModSplitPreview", args: ["vtest", "bolt", "Preset Active", "accent", "close"] }], afterMs: 500 },
                { type: "action", label: "Switch Tone → ok", cmds: [{ target: "visualtest", fn: "setModSplitPreview", args: ["vtest", "check", "Sync Complete", "ok", ""] }], afterMs: 500 },
                { type: "reset", label: "Clear Module Split", cmds: [{ target: "visualtest", fn: "setModSplitPreview", args: ["vtest", "", "", "", ""] }] }
            ]
        },
        {
            id: "split.balanced-multi-4way",
            title: "Left/Right Balanced 4-Way Splits",
            source: "shell/components/DynamicIsland.qml",
            description: "Opens Media, Alert, Macro, and Module splits sequentially to verify balanced left/right auto-placement.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "1st Split: Media", cmds: [{ target: "visualtest", fn: "setMediaPreview", args: ["true", "true"] }], afterMs: 450 },
                { type: "action", label: "2nd Split: Alert", cmds: [{ target: "visualtest", fn: "setAlertMode", args: ["1"] }], afterMs: 450 },
                { type: "action", label: "3rd Split: Macro", cmds: [{ target: "visualtest", fn: "setMacroPreview", args: ["recording", "4"] }], afterMs: 450 },
                { type: "action", label: "4th Split: Module Split", cmds: [{ target: "visualtest", fn: "setModSplitPreview", args: ["vtest", "layers", "4-Way", "info", ""] }], afterMs: 520 },
                { type: "reset", label: "Collapse all 4 splits", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "split.gooey-shader-compare",
            title: "gooey.frag Shader ON ↔ OFF",
            source: "shell/assets/shaders/gooey.frag.qsb",
            description: "Compares liquid metaball bridging (gooey ON) against crisp fallback borders (gooey OFF).",
            steps: [
                { type: "setup", label: "Open Media + Alert splits", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "setMediaPreview", args: ["true", "true"] }, { target: "visualtest", fn: "setAlertMode", args: ["2"] }], afterMs: 480 },
                { type: "toggle", label: "Gooey Liquid Shader", onCmds: [{ target: "visualtest", fn: "setGooey", args: ["false"] }], offCmds: [{ target: "visualtest", fn: "setGooey", args: ["true"] }] },
                { type: "action", label: "Cycle Media with Gooey OFF", cmds: [{ target: "visualtest", fn: "setMediaPreview", args: ["false", "true"] }], afterMs: 420 },
                { type: "action", label: "Re-enable Gooey + Media", cmds: [{ target: "visualtest", fn: "setGooey", args: ["true"] }, { target: "visualtest", fn: "setMediaPreview", args: ["true", "true"] }], afterMs: 460 },
                { type: "reset", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        }
    ]
};
