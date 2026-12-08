.pragma library

var SUITE = {
    id: "10_micro_widgets",
    title: "10. Micro-Widget Sandbox",
    scenes: [
        {
            id: "widget.animated-text-input",
            title: "AnimatedTextInput (Char Fade & Caret)",
            source: "shell/components/AnimatedTextInput.qml",
            description: "Tests 180ms character fade-in, 85ms sliding caret, vertical centering, and overflow clipping inside SandboxApp.",
            steps: [
                { type: "setup", label: "Open Sandbox → AnimatedTextInput", cmds: [{ target: "ctl", fn: "sandbox-open", args: ["animated-text-input"] }], afterMs: 550 },
                { type: "action", label: "Type short phrase", cmds: [{ target: "sandbox", fn: "triggerAction", args: ["type", "Paithosh Liquid Island"] }], afterMs: 1600 },
                { type: "action", label: "Type long overflow string", cmds: [{ target: "sandbox", fn: "triggerAction", args: ["type", "Strict Text Containment — Long String Overflow Verification Inside Fixed Box 2026"] }], afterMs: 2800 },
                { type: "reset", label: "Clear & close sandbox", cmds: [{ target: "sandbox", fn: "triggerAction", args: ["clear-input", ""] }, { target: "ctl", fn: "sandbox-close" }] }
            ]
        },
        {
            id: "widget.type-to-search",
            title: "AnimatedTextInput (Type-to-Search Auto-Focus)",
            source: "shell/components/AnimatedTextInput.qml",
            description: "Verifies unfocused printable key auto-focuses AnimatedTextInput and inserts character when typeToSearch is true.",
            steps: [
                { type: "setup", label: "Open Sandbox → AnimatedTextInput", cmds: [{ target: "ctl", fn: "sandbox-open", args: ["animated-text-input"] }], afterMs: 550 },
                { type: "action", label: "Unfocus & send 's' via handleTypeToSearch", cmds: [{ target: "sandbox", fn: "triggerAction", args: ["type-to-search", "s"] }], afterMs: 450 },
                { type: "reset", label: "Clear & close sandbox", cmds: [{ target: "sandbox", fn: "triggerAction", args: ["clear-input", ""] }, { target: "ctl", fn: "sandbox-close" }] }
            ]
        },
        {
            id: "widget.pill-button",
            title: "PillButton (All Variants & Press Spring)",
            source: "shell/components/common/PillButton.qml",
            description: "Displays all PillButton variants and triggers synthetic 0.94 spring press scale.",
            steps: [
                { type: "setup", label: "Open Sandbox → PillButton", cmds: [{ target: "ctl", fn: "sandbox-open", args: ["pill-button"] }], afterMs: 500 },
                { type: "action", label: "Synthetic Press (scale 0.94)", cmds: [{ target: "sandbox", fn: "triggerAction", args: ["press-buttons", "true"] }], afterMs: 320 },
                { type: "action", label: "Release Spring (scale 1.0)", cmds: [{ target: "sandbox", fn: "triggerAction", args: ["press-buttons", "false"] }], afterMs: 380 },
                { type: "reset", label: "Close sandbox", cmds: [{ target: "ctl", fn: "sandbox-close" }] }
            ]
        },
        {
            id: "widget.context-menu-4corners",
            title: "ContextMenu (4-Corner Smart Flip)",
            source: "shell/components/common/ContextMenu.qml",
            description: "Opens ContextMenu near all 4 viewport corners to verify edge clamping & transformOrigin flip.",
            steps: [
                { type: "setup", label: "Open Sandbox → ContextMenu", cmds: [{ target: "ctl", fn: "sandbox-open", args: ["context-menu"] }], afterMs: 500 },
                { type: "action", label: "Corner: Top-Left", cmds: [{ target: "sandbox", fn: "triggerAction", args: ["context-corner", "top-left"] }], afterMs: 450 },
                { type: "action", label: "Corner: Top-Right (flipX)", cmds: [{ target: "sandbox", fn: "triggerAction", args: ["context-corner", "top-right"] }], afterMs: 450 },
                { type: "action", label: "Corner: Bottom-Left (flipY)", cmds: [{ target: "sandbox", fn: "triggerAction", args: ["context-corner", "bottom-left"] }], afterMs: 450 },
                { type: "action", label: "Corner: Bottom-Right (flipX+Y)", cmds: [{ target: "sandbox", fn: "triggerAction", args: ["context-corner", "bottom-right"] }], afterMs: 450 },
                { type: "reset", label: "Close menu & sandbox", cmds: [{ target: "sandbox", fn: "triggerAction", args: ["context-close", ""] }, { target: "ctl", fn: "sandbox-close" }] }
            ]
        },
        {
            id: "widget.sparkline-sweep",
            title: "Sparkline (650ms Draw Sweep)",
            source: "shell/components/common/Sparkline.qml",
            description: "Replays Sparkline 650ms OutCubic area-chart draw animation across 4 telemetry shapes.",
            steps: [
                { type: "setup", label: "Open Sandbox → Sparkline", cmds: [{ target: "ctl", fn: "sandbox-open", args: ["sparkline"] }], afterMs: 500 },
                { type: "action", label: "Dataset: Spike", cmds: [{ target: "sandbox", fn: "triggerAction", args: ["spark-preset", "spike"] }], afterMs: 750 },
                { type: "action", label: "Dataset: Wave", cmds: [{ target: "sandbox", fn: "triggerAction", args: ["spark-preset", "wave"] }], afterMs: 750 },
                { type: "action", label: "Dataset: Idle", cmds: [{ target: "sandbox", fn: "triggerAction", args: ["spark-preset", "idle"] }], afterMs: 750 },
                { type: "reset", label: "Close sandbox", cmds: [{ target: "ctl", fn: "sandbox-close" }] }
            ]
        },
        {
            id: "widget.island-slots-isolated",
            title: "IslandSlot & LiquidSplitSlot Isolated",
            source: "shell/components/IslandSlot.qml",
            description: "Tests frame-leading width animation and split-pill budding in isolation.",
            steps: [
                { type: "setup", label: "Open Sandbox → IslandSlots", cmds: [{ target: "ctl", fn: "sandbox-open", args: ["island-slots"] }], afterMs: 500 },
                { type: "action", label: "Open IslandSlot", cmds: [{ target: "sandbox", fn: "triggerAction", args: ["slot-open", "true"] }], afterMs: 450 },
                { type: "action", label: "Widen Slot Content", cmds: [{ target: "sandbox", fn: "triggerAction", args: ["slot-wide", "true"] }], afterMs: 450 },
                { type: "action", label: "Bud out LiquidSplitSlot", cmds: [{ target: "sandbox", fn: "triggerAction", args: ["split-open", "true"] }], afterMs: 480 },
                { type: "action", label: "Collapse both", cmds: [{ target: "sandbox", fn: "triggerAction", args: ["slot-open", "false"] }, { target: "sandbox", fn: "triggerAction", args: ["split-open", "false"] }], afterMs: 450 },
                { type: "reset", label: "Close sandbox", cmds: [{ target: "ctl", fn: "sandbox-close" }] }
            ]
        },
        {
            id: "widget.adaptive-clip-gradient",
            title: "AdaptiveClipRect & ThemeGradientFill",
            source: "shell/components/common/AdaptiveClipRect.qml",
            description: "Morphs concentric corner radius (26→8) while scrubbing ThemeGradientFill shader angle.",
            steps: [
                { type: "setup", label: "Open Sandbox → Clip & Gradient", cmds: [{ target: "ctl", fn: "sandbox-open", args: ["clip-gradient"] }], afterMs: 500 },
                { type: "slider", label: "Gradient Angle (0°–360°)", min: 0, max: 360, step: 15, value: 135, cmds: [{ target: "sandbox", fn: "triggerAction", args: ["grad-angle", "{val}"] }] },
                { type: "action", label: "Radius 26px → 18px", cmds: [{ target: "sandbox", fn: "triggerAction", args: ["clip-radius", "18"] }], afterMs: 400 },
                { type: "action", label: "Radius 18px → 8px", cmds: [{ target: "sandbox", fn: "triggerAction", args: ["clip-radius", "8"] }], afterMs: 400 },
                { type: "reset", label: "Close sandbox", cmds: [{ target: "ctl", fn: "sandbox-close" }] }
            ]
        },
        {
            id: "widget.modal-shake-controls",
            title: "Hoisted Modal Shake + Switch/Slider/PresetCard",
            source: "tests/visual/sandbox/SandboxApp.qml",
            description: "Tests PresetCard selection, CtrlSwitch spring, slider track, hoisted modal, and 4-beat error shake.",
            steps: [
                { type: "setup", label: "Open Sandbox → Controls & Shake", cmds: [{ target: "ctl", fn: "sandbox-open", args: ["modal-shake-controls"] }], afterMs: 500 },
                { type: "action", label: "Select PresetCard #2", cmds: [{ target: "sandbox", fn: "triggerAction", args: ["preset-select", "1"] }], afterMs: 320 },
                { type: "toggle", label: "Switch ON ↔ OFF", onCmds: [{ target: "sandbox", fn: "triggerAction", args: ["switch-toggle", "true"] }], offCmds: [{ target: "sandbox", fn: "triggerAction", args: ["switch-toggle", "false"] }] },
                { type: "action", label: "Open Hoisted Modal", cmds: [{ target: "sandbox", fn: "triggerAction", args: ["modal-open", "true"] }], afterMs: 380 },
                { type: "action", label: "Trigger 4-Beat Validation Shake", cmds: [{ target: "sandbox", fn: "triggerAction", args: ["modal-shake", ""] }], afterMs: 480 },
                { type: "reset", label: "Close modal & sandbox", cmds: [{ target: "sandbox", fn: "triggerAction", args: ["modal-open", "false"] }, { target: "ctl", fn: "sandbox-close" }] }
            ]
        }
    ]
};
