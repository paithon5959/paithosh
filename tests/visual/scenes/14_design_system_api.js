.pragma library

var SUITE = {
    id: "14_design_system_api",
    title: "14. Unified Design System & Internal API",
    scenes: [
        {
            id: "design.kitchen-sink-controls",
            title: "Design System Kitchen Sink (Controls, Grids & Modals)",
            source: "tests/visual/sandbox/DesignSystemTestApp.qml",
            description: "Opens the live DesignSystemTestApp and exercises UI.Button (incl. danger at rest), Checkbox, HubCard (with embedded Toggle click isolation), Toggle, Slider (incl. decimals: 2, stepSize: 0), Dropdown, MultiSelect, InputField + shake, ProgressBar (incl. value: 1, maxValue: 100), LargeButton grids, and UI.Modal.",
            steps: [
                { type: "setup", label: "Reset stage & open DesignSystemTestApp", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "openDesignSystemTest", args: ["controls"] }], afterMs: 600 },
                { type: "assert", label: "Verify DesignSystemTestApp open", prop: "dsAppOpen", expect: true, cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Toggle Checkbox, fractional Slider & HubCard Toggle", cmds: [{ target: "visualtest", fn: "dsappAction", args: ["checkbox", "false"] }, { target: "visualtest", fn: "dsappAction", args: ["fine-slider", "2.75"] }, { target: "visualtest", fn: "dsappAction", args: ["hub-toggle", "true"] }], afterMs: 420 },
                { type: "action", label: "Type & shake InputField", cmds: [{ target: "visualtest", fn: "dsappAction", args: ["input", "Paithosh UI Kit"] }, { target: "visualtest", fn: "dsappAction", args: ["input-shake", ""] }], afterMs: 450 },
                { type: "action", label: "Switch → Preset Grids (3×2 & Dwindle)", cmds: [{ target: "visualtest", fn: "dsappAction", args: ["section", "presets"] }], afterMs: 420 },
                { type: "action", label: "Switch → Modals & open UI.Modal", cmds: [{ target: "visualtest", fn: "dsappAction", args: ["section", "modals"] }, { target: "visualtest", fn: "dsappAction", args: ["modal-open", "true"] }], afterMs: 450 },
                { type: "action", label: "Trigger Modal validation shake", cmds: [{ target: "visualtest", fn: "dsappAction", args: ["modal-shake", ""] }], afterMs: 400 },
                { type: "reset", label: "Close DesignSystemTestApp", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "design.progress-island-api",
            title: "ProgressIsland Perimeter Ring (ModuleApi.setProgress)",
            source: "shell/components/ui/ProgressIsland.qml",
            description: "Drives DynamicIsland's UI.ProgressIsland clockwise ring & inline slot via ModuleApi.setProgress across tones and 0%→100%.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Start ProgressIsland (35% accent)", cmds: [{ target: "visualtest", fn: "setModuleProgress", args: ["vtest-prog", "Syncing Assets", "0.35", "accent"] }], afterMs: 500 },
                { type: "assert", label: "Verify hasModuleProgress === true", prop: "hasModuleProgress", expect: true, cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Advance to 75% info", cmds: [{ target: "visualtest", fn: "setModuleProgress", args: ["vtest-prog", "Verifying Bundle", "0.75", "info"] }], afterMs: 480 },
                { type: "action", label: "Complete 100% ok", cmds: [{ target: "visualtest", fn: "setModuleProgress", args: ["vtest-prog", "Transfer complete", "1.0", "ok"] }], afterMs: 520 },
                { type: "assert", label: "Verify tone === ok", prop: "moduleProgressTone", expect: "ok", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "reset", label: "Clear ProgressIsland", cmds: [{ target: "visualtest", fn: "clearModuleProgress", args: ["vtest-prog"] }] }
            ]
        },
        {
            id: "design.internal-api-confirm-config",
            title: "Internal API (Non-Destructive Confirm & Config Storage)",
            source: "shell/services/ModuleApi.qml",
            description: "Verifies ModuleApi.confirm keeps islandApp open, and ModuleApi.writeConfig/readConfig round-trips atomically via paithosh module-config.",
            steps: [
                { type: "setup", label: "Reset & open Settings in Island", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "openIslandApp", args: ["settings"] }], afterMs: 580 },
                { type: "action", label: "Trigger ModuleApi.confirm", cmds: [{ target: "visualtest", fn: "triggerModuleConfirm", args: ["Verify Confirm", "Island app must remain open underneath.", "false"] }], afterMs: 420 },
                { type: "assert", label: "Verify confirm open", prop: "moduleConfirmOpen", expect: true, cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "assert", label: "Verify islandApp stays settings", prop: "islandApp", expect: "settings", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Accept confirm & run Config round-trip", cmds: [{ target: "visualtest", fn: "acceptModuleConfirm" }, { target: "visualtest", fn: "openDesignSystemTest", args: ["api"] }, { target: "visualtest", fn: "dsappAction", args: ["config-roundtrip", ""] }], afterMs: 650 },
                { type: "assert", label: "Verify Config Storage roundtrip OK", prop: "dsAppConfigOk", expect: true, cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "reset", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "ui.context-hover",
            title: "UI.ContextHover (Spring Enter / Details / Exit)",
            source: "shell/components/ui/ContextHover.qml",
            description: "Opens SandboxApp on the ContextHover widget and verifies smooth OutBack entrance, mono key-value details, and clean fade-out.",
            steps: [
                { type: "setup", label: "Open Sandbox → ContextHover", cmds: [{ target: "ctl", fn: "sandbox-open", args: ["context-hover"] }], afterMs: 550 },
                { type: "action", label: "Open ContextHover card", cmds: [{ target: "sandbox", fn: "triggerAction", args: ["hover-open", "true"] }], afterMs: 420 },
                { type: "wait", label: "Observe tooltip card & mono details", afterMs: 400 },
                { type: "action", label: "Close ContextHover card", cmds: [{ target: "sandbox", fn: "triggerAction", args: ["hover-open", "false"] }], afterMs: 360 },
                { type: "reset", label: "Close sandbox", cmds: [{ target: "ctl", fn: "sandbox-close" }] }
            ]
        }
    ]
};
