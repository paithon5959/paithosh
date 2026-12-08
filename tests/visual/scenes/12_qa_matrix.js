.pragma library

var SUITE = {
    id: "12_qa_matrix",
    title: "12. QA Matrix & Stress Passes",
    scenes: [
        {
            id: "qa.reduce-motion-audit",
            title: "Reduce Motion Accessibility Pass",
            source: "shell/Theme.qml",
            description: "Enables Theme.reduceMotion and exercises Island, Popover, Media Split, and Settings.",
            steps: [
                { type: "setup", label: "Enable Reduce Motion", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "setReduceMotion", args: ["true"] }], afterMs: 320 },
                { type: "action", label: "Open Media Split (no gooey)", cmds: [{ target: "visualtest", fn: "setMediaPreview", args: ["true", "true"] }], afterMs: 320 },
                { type: "action", label: "Open Launcher", cmds: [{ target: "visualtest", fn: "openPopover", args: ["launcher"] }], afterMs: 320 },
                { type: "action", label: "Open Settings", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["accessibility", ""] }], afterMs: 360 },
                { type: "reset", label: "Disable Reduce Motion & reset", cmds: [{ target: "visualtest", fn: "setReduceMotion", args: ["false"] }, { target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "qa.bottom-bar-full-pass",
            title: "Bottom-Bar Symmetry Full Pass",
            source: "shell/components/PopoverHost.qml",
            description: "Exercises Pill, Splits, Launcher, Dashboard, Settings, and Modal on barPosition === bottom.",
            steps: [
                { type: "setup", label: "Switch Bar → Bottom", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "setBarPosition", args: ["bottom"] }], afterMs: 400 },
                { type: "action", label: "Media + Alert Splits", cmds: [{ target: "visualtest", fn: "setMediaPreview", args: ["true", "true"] }, { target: "visualtest", fn: "setAlertMode", args: ["1"] }], afterMs: 420 },
                { type: "action", label: "Open Dashboard upward", cmds: [{ target: "visualtest", fn: "setDashboardTab", args: ["mission"] }], afterMs: 460 },
                { type: "action", label: "Open Settings (inverted stack)", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["layout", ""] }], afterMs: 460 },
                { type: "action", label: "Open Monitor Modal", cmds: [{ target: "visualtest", fn: "openModal", args: ["monitor"] }], afterMs: 460 },
                { type: "reset", label: "Restore Top bar & reset", cmds: [{ target: "visualtest", fn: "setBarPosition", args: ["top"] }, { target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "qa.chromatic-preset-full-pass",
            title: "Chromatic Preset (Nord Frost) Full Pass",
            source: "shell/Theme.qml",
            description: "Verifies ThemeGradientFill, pastel icon tinting, Popovers, and Island under Nord Frost.",
            steps: [
                { type: "setup", label: "Apply Nord Frost", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "setPreset", args: ["Nord Frost"] }], afterMs: 450 },
                { type: "action", label: "Open FilesView (pastel icons)", cmds: [{ target: "visualtest", fn: "openIslandApp", args: ["files"] }], afterMs: 480 },
                { type: "action", label: "Open Dashboard (gradient surfaces)", cmds: [{ target: "visualtest", fn: "setDashboardTab", args: ["mission"] }], afterMs: 480 },
                { type: "reset", label: "Restore OLED Pure & reset", cmds: [{ target: "visualtest", fn: "setPreset", args: ["OLED Pure"] }, { target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "qa.smoke-all-tiers",
            title: "All 5 Spatial Tiers Smoke Sweep",
            source: "shell/shell.qml",
            description: "Walks Tier 1 (Pill) → Tier 2 (Popover) → Tier 3 (Attached) → Tier 4 (Detached) → Tier 5 (Modal).",
            steps: [
                { type: "setup", label: "Tier 1: Nucleus + Media Split", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "setMediaPreview", args: ["true", "true"] }], afterMs: 420 },
                { type: "action", label: "Tier 2: Anchored Launcher", cmds: [{ target: "visualtest", fn: "openPopover", args: ["launcher"] }], afterMs: 420 },
                { type: "action", label: "Tier 3: Morph-Expanded Settings", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["home", ""] }], afterMs: 460 },
                { type: "action", label: "Tier 4: Detached FloatingWindow", cmds: [{ target: "visualtest", fn: "detachApp", args: ["settings"] }], afterMs: 480 },
                { type: "action", label: "Tier 5: System ModalOverlay", cmds: [{ target: "visualtest", fn: "openModal", args: ["confirm"] }], afterMs: 460 },
                { type: "reset", label: "Clean reset to Tier 1", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        }
    ]
};
