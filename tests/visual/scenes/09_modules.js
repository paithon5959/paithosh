.pragma library

var SUITE = {
    id: "09_modules",
    title: "09. Internal Modules (All 10)",
    scenes: [
        {
            id: "mod.music-views",
            title: "Music Module (Discover / Library / Detach)",
            source: "modules/music/MusicView.qml",
            description: "Hot-loaded Music module opening inside Island and detaching to FloatingWindow.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Music (Discover)", cmds: [{ target: "visualtest", fn: "openModule", args: ["music", "{\"section\":\"discover\"}"] }], afterMs: 650 },
                { type: "action", label: "Switch → Library", cmds: [{ target: "visualtest", fn: "openModule", args: ["music", "{\"section\":\"library\"}"] }], afterMs: 480 },
                { type: "action", label: "Detach Music → FloatingWindow", cmds: [{ target: "visualtest", fn: "detachApp", args: ["music"] }], afterMs: 520 },
                { type: "reset", label: "Close Music", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "mod.music-settings-tabs",
            title: "Music Module (All 5 Settings Tabs)",
            source: "modules/music/MusicSettingsPage.qml",
            description: "Cycles audio, mix, ducking, playback, and data tabs inside MusicSettingsPage.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Tab: audio", cmds: [{ target: "paithosh", fn: "openMusicSettings", args: ["audio"] }], afterMs: 420 },
                { type: "action", label: "Tab: mix", cmds: [{ target: "paithosh", fn: "openMusicSettings", args: ["mix"] }], afterMs: 420 },
                { type: "action", label: "Tab: ducking", cmds: [{ target: "paithosh", fn: "openMusicSettings", args: ["ducking"] }], afterMs: 420 },
                { type: "action", label: "Tab: playback", cmds: [{ target: "paithosh", fn: "openMusicSettings", args: ["playback"] }], afterMs: 420 },
                { type: "action", label: "Tab: data", cmds: [{ target: "paithosh", fn: "openMusicSettings", args: ["data"] }], afterMs: 420 },
                { type: "reset", label: "Collapse Music", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "mod.chess-board-sections",
            title: "Chess Module (Board & Sections)",
            source: "modules/chess/ChessView.qml",
            description: "Opens Chess simulator board, piece animations, and analysis sidebar.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Chess Module", cmds: [{ target: "visualtest", fn: "openModule", args: ["chess", ""] }], afterMs: 650 },
                { type: "assert", label: "Verify islandApp === chess", prop: "islandApp", expect: "chess", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "reset", label: "Collapse Chess", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "mod.chess-lifecycle-containment",
            title: "Chess Module (Zero-Background Lifecycle)",
            source: "shell/services/ModuleService.qml",
            description: "Verifies ChessService is unmounted at rest, mounts on open, stays alive on detach, and unloads cleanly after close.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "wait", label: "Wait for unload grace", afterMs: 450 },
                { type: "assert", label: "Verify ChessService unmounted at rest", prop: "chessServiceMounted", expect: false, cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Open Chess Module", cmds: [{ target: "visualtest", fn: "openModule", args: ["chess", ""] }], afterMs: 650 },
                { type: "assert", label: "Verify ChessService mounted", prop: "chessServiceMounted", expect: true, cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Detach Chess → FloatingWindow", cmds: [{ target: "visualtest", fn: "detachApp", args: ["chess"] }], afterMs: 520 },
                { type: "assert", label: "Verify ChessService stays mounted", prop: "chessServiceMounted", expect: true, cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Close Detached Chess", cmds: [{ target: "visualtest", fn: "resetAll" }], afterMs: 520 },
                { type: "assert", label: "Verify ChessService unloaded on close", prop: "chessServiceMounted", expect: false, cmds: [{ target: "visualtest", fn: "getState" }] }
            ]
        },
        {
            id: "mod.tasks-sections",
            title: "Tasks Module (Schedule & Sections)",
            source: "modules/tasks/TasksView.qml",
            description: "Opens Tasks & Daily Schedule module inside Dynamic Island.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Tasks Module", cmds: [{ target: "visualtest", fn: "openModule", args: ["tasks", ""] }], afterMs: 560 },
                { type: "assert", label: "Verify islandApp === tasks", prop: "islandApp", expect: "tasks", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "reset", label: "Collapse Tasks", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "mod.calculator-view",
            title: "Calculator Module (Compact Keyboard)",
            source: "modules/calculator/CalculatorView.qml",
            description: "Opens compact Calculator module inside Dynamic Island and detaches it.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Calculator Module", cmds: [{ target: "visualtest", fn: "openModule", args: ["calculator", ""] }], afterMs: 480 },
                { type: "assert", label: "Verify islandApp === calculator", prop: "islandApp", expect: "calculator", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Detach Calculator -> FloatingWindow", cmds: [{ target: "visualtest", fn: "detachApp", args: ["calculator"] }], afterMs: 480 },
                { type: "reset", label: "Collapse Calculator", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "mod.tasks-alarm-split",
            title: "Tasks Timed Reminder Split Pill",
            source: "modules/tasks/TasksService.qml",
            description: "Triggers a Tasks timed reminder split pill on DynamicIsland.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Trigger Reminder Split Pill", cmds: [{ target: "visualtest", fn: "tasksAlarmPreview", args: ["true"] }], afterMs: 600 },
                { type: "reset", label: "Dismiss Reminder Split", cmds: [{ target: "visualtest", fn: "tasksAlarmPreview", args: ["false"] }] }
            ]
        },
        {
            id: "mod.visualizer-presets",
            title: "Visualizer Overlay (Radial Classic / Minimal / Ambient)",
            source: "modules/visualizer/VisualizerOverlay.qml",
            description: "Triggers fullscreen radial AFK audio visualizer overlay across all 3 presets.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Preview Preset: Radial Classic", cmds: [{ target: "visualtest", fn: "visualizerPreview", args: ["true", "classic", "64", "1.0", "0.55", "always"] }], afterMs: 900 },
                { type: "action", label: "Preview Preset: Minimal", cmds: [{ target: "visualtest", fn: "visualizerPreview", args: ["true", "minimal", "48", "0.85", "0.45", "always"] }], afterMs: 900 },
                { type: "action", label: "Preview Preset: Ambient", cmds: [{ target: "visualtest", fn: "visualizerPreview", args: ["true", "ambient", "32", "1.1", "0.60", "always"] }], afterMs: 900 },
                { type: "reset", label: "Stop Visualizer Preview", cmds: [{ target: "visualtest", fn: "visualizerPreview", args: ["false", "classic", "64", "1.0", "0.55", "always"] }] }
            ]
        },
        {
            id: "mod.visualizer-tuning",
            title: "Visualizer Module Settings View",
            source: "modules/visualizer/VisualizerView.qml",
            description: "Opens VisualizerView inside Island with PresetCards and AdvancedSection sliders.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Visualizer Settings", cmds: [{ target: "visualtest", fn: "openModule", args: ["visualizer", ""] }], afterMs: 560 },
                { type: "reset", label: "Collapse Visualizer", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "mod.automation-presets-modal",
            title: "Automation Module (Presets & Split Pill)",
            source: "modules/automation/AutomationView.qml",
            description: "Opens AutomationView and demonstrates active preset split pill.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Automation Module", cmds: [{ target: "visualtest", fn: "openModule", args: ["automation", ""] }], afterMs: 560 },
                { type: "action", label: "Collapse & show active preset split", cmds: [{ target: "visualtest", fn: "openIslandApp", args: [""] }, { target: "visualtest", fn: "setModSplitPreview", args: ["automation", "bolt", "Coding Preset", "accent", "close"] }], afterMs: 550 },
                { type: "reset", label: "Clear Automation split", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "mod.agent-helper-views",
            title: "Agent Helper Module (Tabs & Detach)",
            source: "modules/agent-helper/AgentHelperView.qml",
            description: "Opens Agent Helper inside Dynamic Island, switches sections, and detaches to FloatingWindow.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Agent Helper (Questions)", cmds: [{ target: "visualtest", fn: "openModule", args: ["agent-helper", "{\"section\":\"questions\"}"] }], afterMs: 560 },
                { type: "assert", label: "Verify islandApp === agent-helper", prop: "islandApp", expect: "agent-helper", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Switch → Plans", cmds: [{ target: "visualtest", fn: "openModule", args: ["agent-helper", "{\"section\":\"plans\"}"] }], afterMs: 420 },
                { type: "action", label: "Switch → Sessions", cmds: [{ target: "visualtest", fn: "openModule", args: ["agent-helper", "{\"section\":\"sessions\"}"] }], afterMs: 420 },
                { type: "action", label: "Switch → Settings", cmds: [{ target: "visualtest", fn: "openModule", args: ["agent-helper", "{\"section\":\"settings\"}"] }], afterMs: 420 },
                { type: "action", label: "Detach Agent Helper → FloatingWindow", cmds: [{ target: "visualtest", fn: "detachApp", args: ["agent-helper"] }], afterMs: 520 },
                { type: "reset", label: "Close Agent Helper", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "mod.translator-view",
            title: "Translator Module (View & Detach)",
            source: "modules/translator/TranslatorView.qml",
            description: "Opens Screen Translator module inside Dynamic Island and detaches to FloatingWindow.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Translator Module", cmds: [{ target: "visualtest", fn: "openModule", args: ["translator", ""] }], afterMs: 560 },
                { type: "assert", label: "Verify islandApp === translator", prop: "islandApp", expect: "translator", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Detach Translator → FloatingWindow", cmds: [{ target: "visualtest", fn: "detachApp", args: ["translator"] }], afterMs: 520 },
                { type: "reset", label: "Close Translator", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "mod.translator-overlay",
            title: "Translator Overlay (One-Shot & Pinned Live)",
            source: "modules/translator/TranslatorOverlay.qml",
            description: "Previews translated text blocks overlaid on screen in both One-Shot and Pinned Live modes.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Preview One-Shot Overlay", cmds: [{ target: "visualtest", fn: "translatorPreview", args: ["true", "oneshot"] }], afterMs: 700 },
                { type: "action", label: "Switch → Pinned Live Overlay", cmds: [{ target: "visualtest", fn: "translatorPreview", args: ["true", "pinned"] }], afterMs: 700 },
                { type: "reset", label: "Dismiss Translator Overlay", cmds: [{ target: "visualtest", fn: "translatorPreview", args: ["false", "oneshot"] }] }
            ]
        },
        {
            id: "mod.keyshow-view",
            title: "KeyShow Module (View & Detach)",
            source: "modules/keyshow/KeyShowView.qml",
            description: "Opens KeyShow inside Dynamic Island with presets and detaches to FloatingWindow.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open KeyShow Module", cmds: [{ target: "visualtest", fn: "openModule", args: ["keyshow", ""] }], afterMs: 560 },
                { type: "assert", label: "Verify islandApp === keyshow", prop: "islandApp", expect: "keyshow", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Detach KeyShow → FloatingWindow", cmds: [{ target: "visualtest", fn: "detachApp", args: ["keyshow"] }], afterMs: 520 },
                { type: "reset", label: "Close KeyShow", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "mod.macro-view",
            title: "Macro Module (View & Detach)",
            source: "modules/macro/MacroView.qml",
            description: "Opens Macro inside Dynamic Island, verifies layout, detaches to FloatingWindow, and resets cleanly.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Macro Module", cmds: [{ target: "visualtest", fn: "openModule", args: ["macro", ""] }], afterMs: 560 },
                { type: "assert", label: "Verify islandApp === macro", prop: "islandApp", expect: "macro", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Detach Macro → FloatingWindow", cmds: [{ target: "visualtest", fn: "detachApp", args: ["macro"] }], afterMs: 520 },
                { type: "reset", label: "Close Macro", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "mod.downloads-views",
            title: "Downloads Module (Queue / Chunks / History / Settings / Detach)",
            source: "modules/downloads/DownloadsView.qml",
            description: "Verifies multi-section chunk bar, ProgressIsland ring, clipboard banner, Tracked/History/Settings views, Add modal, and Detach.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Downloads (Active)", cmds: [{ target: "visualtest", fn: "openModule", args: ["downloads", "{\"section\":\"active\"}"] }], afterMs: 600 },
                { type: "assert", label: "Verify islandApp === downloads", prop: "islandApp", expect: "downloads", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Seed Multi-Section Preview + ProgressIsland", cmds: [{ target: "visualtest", fn: "downloadsPreview", args: ["true"] }], afterMs: 520 },
                { type: "action", label: "Switch → Completed", cmds: [{ target: "visualtest", fn: "openModule", args: ["downloads", "{\"section\":\"completed\"}"] }], afterMs: 420 },
                { type: "action", label: "Switch → Tracked External", cmds: [{ target: "visualtest", fn: "openModule", args: ["downloads", "{\"section\":\"tracked\"}"] }], afterMs: 420 },
                { type: "action", label: "Switch → Settings & Presets", cmds: [{ target: "visualtest", fn: "openModule", args: ["downloads", "{\"section\":\"settings\"}"] }], afterMs: 420 },
                { type: "action", label: "Open New Download Modal", cmds: [{ target: "visualtest", fn: "openModule", args: ["downloads", "{\"section\":\"active\",\"openAddModal\":true}"] }], afterMs: 480 },
                { type: "action", label: "Detach Downloads → FloatingWindow", cmds: [{ target: "visualtest", fn: "detachApp", args: ["downloads"] }], afterMs: 520 },
                { type: "reset", label: "Clear Preview & Reset", cmds: [{ target: "visualtest", fn: "downloadsPreview", args: ["false"] }, { target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "mod.pailabs-central-room",
            title: "Pailabs Module (Central / Templates / Builds / Room)",
            source: "modules/pailabs/PailabsView.qml",
            description: "Opens Pailabs Central inside Dynamic Island, switches sections, detaches Central, opens non-attachable RoomWindow with a demo project, and resets cleanly.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Pailabs Central", cmds: [{ target: "visualtest", fn: "openModule", args: ["pailabs", ""] }], afterMs: 600 },
                { type: "assert", label: "Verify islandApp === pailabs", prop: "islandApp", expect: "pailabs", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Switch → Templates", cmds: [{ target: "visualtest", fn: "openModule", args: ["pailabs", "{\"section\":\"templates\"}"] }], afterMs: 420 },
                { type: "action", label: "Switch → Test Builds", cmds: [{ target: "visualtest", fn: "openModule", args: ["pailabs", "{\"section\":\"builds\"}"] }], afterMs: 420 },
                { type: "action", label: "Switch → Projects", cmds: [{ target: "visualtest", fn: "openModule", args: ["pailabs", "{\"section\":\"projects\"}"] }], afterMs: 420 },
                { type: "action", label: "Detach Central → FloatingWindow", cmds: [{ target: "visualtest", fn: "detachApp", args: ["pailabs"] }], afterMs: 520 },
                { type: "action", label: "Open Demo Room", cmds: [{ target: "visualtest", fn: "openModule", args: ["pailabs", "{\"openDemoRoom\":true}"] }], afterMs: 850 },
                { type: "reset", label: "Close Room & Reset", cmds: [{ target: "visualtest", fn: "openModule", args: ["pailabs", "{\"closeRoom\":true}"] }, { target: "visualtest", fn: "resetAll" }] }
            ]
        }
    ]
};
