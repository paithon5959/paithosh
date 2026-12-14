.pragma library

var SUITE = {
    id: "08_theme_bg",
    title: "08. Theme OKLab & Background",
    scenes: [
        {
            id: "theme.oklab-all-presets",
            title: "OKLab Crossfade (All 5 Presets)",
            source: "shell/Theme.qml",
            description: "Smoothly interpolates Theme tokens in OKLab color space across all 5 built-in presets.",
            steps: [
                { type: "setup", label: "Open Dashboard for surface contrast", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "setDashboardTab", args: ["mission"] }], afterMs: 420 },
                { type: "action", label: "Preset: OLED Pure", cmds: [{ target: "visualtest", fn: "setPreset", args: ["OLED Pure"] }], afterMs: 480 },
                { type: "action", label: "Preset: Nord Frost", cmds: [{ target: "visualtest", fn: "setPreset", args: ["Nord Frost"] }], afterMs: 480 },
                { type: "action", label: "Preset: Mica Monochrome", cmds: [{ target: "visualtest", fn: "setPreset", args: ["Mica Monochrome"] }], afterMs: 480 },
                { type: "action", label: "Preset: Mica Dark", cmds: [{ target: "visualtest", fn: "setPreset", args: ["Mica Dark"] }], afterMs: 480 },
                { type: "action", label: "Preset: Adaptive", cmds: [{ target: "visualtest", fn: "setPreset", args: ["Adaptive"] }], afterMs: 480 },
                { type: "reset", label: "Restore OLED Pure & close", cmds: [{ target: "visualtest", fn: "setPreset", args: ["OLED Pure"] }, { target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "theme.gradients-and-angle",
            title: "Shell/Surface/Accent Gradients & Angle",
            source: "shell/components/common/ThemeGradientFill.qml",
            description: "Tests multi-stop ThemeGradientFill shader across Nord Frost with live angle scrubbing.",
            steps: [
                { type: "setup", label: "Apply Nord Frost + open Settings", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "setPreset", args: ["Nord Frost"] }, { target: "visualtest", fn: "openSettingsPage", args: ["personalization", ""] }], afterMs: 480 },
                { type: "slider", label: "Gradient Angle (0°–360°)", min: 0, max: 360, step: 15, value: 135, cmds: [{ target: "visualtest", fn: "setGradients", args: ["true", "true", "true", "{val}"] }] },
                { type: "action", label: "Angle 45°", cmds: [{ target: "visualtest", fn: "setGradients", args: ["true", "true", "true", "45"] }], afterMs: 420 },
                { type: "action", label: "Angle 225°", cmds: [{ target: "visualtest", fn: "setGradients", args: ["true", "true", "true", "225"] }], afterMs: 420 },
                { type: "reset", label: "Restore OLED Pure", cmds: [{ target: "visualtest", fn: "setPreset", args: ["OLED Pure"] }, { target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "theme.adaptive-icon-tint",
            title: "Adaptive Icon Tinting (Mono ↔ Chromatic)",
            source: "shell/components/FilesView.qml",
            description: "Verifies FilesView iconColorFor switches cleanly between monochrome opacity steps and pastel hues.",
            steps: [
                { type: "setup", label: "Open FilesView", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "openIslandApp", args: ["files"] }], afterMs: 480 },
                { type: "action", label: "OLED Pure (Monochrome icons)", cmds: [{ target: "visualtest", fn: "setPreset", args: ["OLED Pure"] }], afterMs: 480 },
                { type: "action", label: "Nord Frost (Chromatic pastel icons)", cmds: [{ target: "visualtest", fn: "setPreset", args: ["Nord Frost"] }], afterMs: 480 },
                { type: "reset", label: "Restore OLED Pure & close", cmds: [{ target: "visualtest", fn: "setPreset", args: ["OLED Pure"] }, { target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "bg.transition-modes",
            title: "BackgroundLayer Wallpaper Transitions",
            source: "shell/components/BackgroundLayer.qml",
            description: "Cycles seeded sandbox wallpapers using crossfade-scale, crossfade, and instant modes.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Mode: crossfade-scale → Next Wallpaper", cmds: [{ target: "visualtest", fn: "setWallpaperTransition", args: ["crossfade-scale"] }, { target: "visualtest", fn: "nextWallpaper" }], afterMs: 750 },
                { type: "action", label: "Mode: crossfade → Next Wallpaper", cmds: [{ target: "visualtest", fn: "setWallpaperTransition", args: ["crossfade"] }, { target: "visualtest", fn: "nextWallpaper" }], afterMs: 750 },
                { type: "action", label: "Mode: instant → Next Wallpaper", cmds: [{ target: "visualtest", fn: "setWallpaperTransition", args: ["instant"] }, { target: "visualtest", fn: "nextWallpaper" }], afterMs: 360 },
                { type: "reset", label: "Restore crossfade-scale", cmds: [{ target: "visualtest", fn: "setWallpaperTransition", args: ["crossfade-scale"] }] }
            ]
        },
        {
            id: "bg.disabled-canvas",
            title: "Wallpapers Disabled (Theme Canvas)",
            source: "shell/components/BackgroundLayer.qml",
            description: "Renders manual theme surface/gradient directly onto desktop background layer.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Disable Wallpapers (OLED Pure)", cmds: [{ target: "visualtest", fn: "setWallpapersDisabled", args: ["true"] }], afterMs: 480 },
                { type: "action", label: "Switch → Nord Frost Gradient Canvas", cmds: [{ target: "visualtest", fn: "setPreset", args: ["Nord Frost"] }], afterMs: 520 },
                { type: "reset", label: "Re-enable Wallpapers & OLED Pure", cmds: [{ target: "visualtest", fn: "setWallpapersDisabled", args: ["false"] }, { target: "visualtest", fn: "setPreset", args: ["OLED Pure"] }] }
            ]
        },
        {
            id: "bg.wallpaper-adaptive-color",
            title: "Wallpaper-Adaptive Palette (Solid & Tonal Gradient)",
            source: "shell/Theme.qml",
            description: "Extracts high-contrast dark-glass palette from sandbox wallpapers and blends Theme in Solid & tonal Gradient modes.",
            steps: [
                { type: "setup", label: "Reset & open Settings Appearance", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "openSettingsPage", args: ["appearance", ""] }], afterMs: 420 },
                { type: "action", label: "Enable Adaptive Solid + Next Wallpaper", cmds: [{ target: "visualtest", fn: "setWallpaperColor", args: ["true", "Solid"] }, { target: "visualtest", fn: "nextWallpaper" }], afterMs: 850 },
                { type: "action", label: "Switch → Tonal Gradient + Next Wallpaper", cmds: [{ target: "visualtest", fn: "setWallpaperColor", args: ["true", "Gradient"] }, { target: "visualtest", fn: "nextWallpaper" }], afterMs: 850 },
                { type: "reset", label: "Disable Adaptive & restore OLED", cmds: [{ target: "visualtest", fn: "setWallpaperColor", args: ["false", "Solid"] }, { target: "visualtest", fn: "setPreset", args: ["OLED Pure"] }, { target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "bg.adaptive-window-border",
            title: "Adaptive Window Border (Per-Window Region Match)",
            source: "backend/src/wallpaper_border.rs",
            description: "Verifies the single Adaptive Window Border toggle inside Adjust Colors tints per-window Hyprland borders from the wallpaper behind each window.",
            steps: [
                { type: "setup", label: "Reset & open Settings Appearance", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "openSettingsPage", args: ["appearance", ""] }], afterMs: 420 },
                { type: "action", label: "Enable Adjust Colors (Gradient)", cmds: [{ target: "visualtest", fn: "setWallpaperColor", args: ["true", "Gradient"] }], afterMs: 650 },
                { type: "toggle", label: "Adaptive Window Border", value: false, onCmds: [{ target: "visualtest", fn: "setAdaptiveWindowBorder", args: ["true"] }], offCmds: [{ target: "visualtest", fn: "setAdaptiveWindowBorder", args: ["false"] }] },
                { type: "action", label: "Enable Adaptive Window Border", cmds: [{ target: "visualtest", fn: "setAdaptiveWindowBorder", args: ["true"] }], afterMs: 480 },
                { type: "assert", label: "Verify toggle enabled", prop: "adaptiveWindowBorder", expect: true, cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Cycle wallpaper & re-tint borders", cmds: [{ target: "visualtest", fn: "nextWallpaper" }], afterMs: 850 },
                { type: "action", label: "Switch → Solid mode", cmds: [{ target: "visualtest", fn: "setWallpaperColor", args: ["true", "Solid"] }], afterMs: 520 },
                { type: "reset", label: "Disable Adaptive Border & restore OLED", cmds: [{ target: "visualtest", fn: "setAdaptiveWindowBorder", args: ["false"] }, { target: "visualtest", fn: "setWallpaperColor", args: ["false", "Solid"] }, { target: "visualtest", fn: "setPreset", args: ["OLED Pure"] }, { target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "bg.live-wallpaper-preview",
            title: "Live Wallpaper First-Frame Preview",
            source: "shell/components/BackgroundLayer.qml",
            description: "Verifies static first-frame thumbnail extraction for live video wallpapers across Wallpaper Gallery, Desktop Preview, Display, and Recording Preview.",
            steps: [
                { type: "setup", label: "Open Settings Wallpaper page", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "openSettingsPage", args: ["wallpaper", ""] }], afterMs: 480 },
                { type: "action", label: "Inspect Personalization Desktop Preview", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["personalization", ""] }], afterMs: 480 },
                { type: "action", label: "Inspect Display Preview", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["display", ""] }], afterMs: 480 },
                { type: "action", label: "Inspect Recording Preview", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["accessibility", ""] }], afterMs: 480 },
                { type: "reset", label: "Close Settings", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        }
    ]
};
