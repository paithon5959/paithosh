.pragma library

var SUITE = {
    id: "05_settings",
    title: "05. SettingsView & Pages",
    scenes: [
        {
            id: "settings.home-and-sidebar",
            title: "Settings Home & Sidebar Nav",
            source: "shell/components/SettingsView.qml",
            description: "Opens Settings Home HubCards, sidebar 3x15px active pill, and collapsible group chevrons.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Settings Home", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["home", ""] }], afterMs: 480 },
                { type: "action", label: "About Page", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["about", ""] }], afterMs: 420 },
                { type: "action", label: "Accessibility Page", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["accessibility", ""] }], afterMs: 420 },
                { type: "reset", label: "Collapse Settings", cmds: [{ target: "visualtest", fn: "openIslandApp", args: [""] }] }
            ]
        },
        {
            id: "settings.spotlight-search",
            title: "Settings Spotlight Search Dimming",
            source: "shell/components/SettingsView.qml",
            description: "Verifies spotlight query highlighting (accent fill) and unmatched row dimming (opacity 0.28).",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Spotlight 'blur' on Appearance", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["appearance", "blur"] }], afterMs: 520 },
                { type: "action", label: "Spotlight 'gooey' on Layout", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["layout", "gooey"] }], afterMs: 520 },
                { type: "reset", label: "Clear spotlight & close", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "settings.appearance-personalization",
            title: "Appearance & Personalization Pages",
            source: "shell/components/SettingsView.qml",
            description: "PresetCard grid, custom palette slots, and Wallpaper-Adaptive controls.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Appearance", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["appearance", ""] }], afterMs: 480 },
                { type: "action", label: "Open Personalization", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["personalization", ""] }], afterMs: 480 },
                { type: "action", label: "Open Lockscreen Settings", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["lockscreen", ""] }], afterMs: 480 },
                { type: "reset", label: "Collapse Settings", cmds: [{ target: "visualtest", fn: "openIslandApp", args: [""] }] }
            ]
        },
        {
            id: "settings.layout-display",
            title: "Layout, Display & Performance",
            source: "shell/components/SettingsView.qml",
            description: "Cycles Layout, Display, and Performance pages with PresetCards.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Layout", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["layout", ""] }], afterMs: 420 },
                { type: "action", label: "Open Display", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["display", ""] }], afterMs: 420 },
                { type: "action", label: "Open Performance", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["performance", ""] }], afterMs: 420 },
                { type: "reset", label: "Collapse Settings", cmds: [{ target: "visualtest", fn: "openIslandApp", args: [""] }] }
            ]
        },
        {
            id: "settings.layout-spawn-mode",
            title: "Layout Spawn Mode (Tiling / Floating)",
            source: "shell/components/SettingsView.qml",
            description: "Verifies Tiling/Floating spawn mode cards, floating diagram, explanatory note containment, and live switching.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Layout page", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["layout", ""] }], afterMs: 480 },
                { type: "assert", label: "Verify default Tiling", prop: "layoutName", expect: "tiling", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Switch to Floating", cmds: [{ target: "visualtest", fn: "setLayout", args: ["floating"] }], afterMs: 360 },
                { type: "assert", label: "Verify Floating active", prop: "layoutName", expect: "floating", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "toggle", label: "Floating Spawn Mode", initial: true, onCmds: [{ target: "visualtest", fn: "setLayout", args: ["floating"] }], offCmds: [{ target: "visualtest", fn: "setLayout", args: ["tiling"] }] },
                { type: "action", label: "Switch back to Tiling", cmds: [{ target: "visualtest", fn: "setLayout", args: ["tiling"] }], afterMs: 360 },
                { type: "assert", label: "Verify Tiling restored", prop: "layoutName", expect: "tiling", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "reset", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "settings.input-and-tablet",
            title: "Input & Tablet Pane",
            source: "shell/components/InputSettingsPage.qml",
            description: "Mouse, Cursor, Touchpad, and OpenTabletDriver pane animations.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Input & Tablet", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["input", ""] }], afterMs: 520 },
                { type: "action", label: "Open Cursor Settings", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["cursor", ""] }], afterMs: 480 },
                { type: "reset", label: "Collapse Settings", cmds: [{ target: "visualtest", fn: "openIslandApp", args: [""] }] }
            ]
        },
        {
            id: "settings.keybind-and-editor",
            title: "Keybind Settings Page",
            source: "shell/components/KeybindSettingsPage.qml",
            description: "Keybind list, category filter chips, and shortcut keycap badges.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Keybinds", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["keybind", ""] }], afterMs: 520 },
                { type: "reset", label: "Collapse Settings", cmds: [{ target: "visualtest", fn: "openIslandApp", args: [""] }] }
            ]
        },
        {
            id: "settings.wifi-states",
            title: "Wi-Fi Radio, Device & Network List",
            source: "shell/services/NetworkService.qml",
            description: "Verifies Wi-Fi ON/OFF states, detected adapter name (wlp2s0), connected SSID, and available networks list.",
            steps: [
                { type: "setup", label: "Reset & seed Wi-Fi ON (wlp2s0)", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "setWifiPreview", args: ["true", "true", "wlp2s0"] }] },
                { type: "action", label: "Open Network & Internet", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["network", ""] }], afterMs: 420 },
                { type: "action", label: "Open Wi-Fi page", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["wifi", ""] }], afterMs: 420 },
                { type: "assert", label: "Verify Wi-Fi enabled", prop: "wifiEnabled", expect: true, cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "assert", label: "Verify adapter wlp2s0", prop: "wifiDevice", expect: "wlp2s0", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "assert", label: "Verify 3 networks listed", prop: "wifiNetworkCount", expect: 3, cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "assert", label: "Verify 3 saved networks", prop: "wifiSavedCount", expect: 3, cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "toggle", label: "Wi-Fi Radio Preview", initial: true, onCmds: [{ target: "visualtest", fn: "setWifiPreview", args: ["true", "true", "wlp2s0"] }], offCmds: [{ target: "visualtest", fn: "setWifiPreview", args: ["true", "false", "wlp2s0"] }] },
                { type: "action", label: "Switch Wi-Fi OFF", cmds: [{ target: "visualtest", fn: "setWifiPreview", args: ["true", "false", "wlp2s0"] }], afterMs: 360 },
                { type: "assert", label: "Verify Wi-Fi disabled", prop: "wifiEnabled", expect: false, cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "reset", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "settings.connectivity-audio",
            title: "Network, Wi-Fi, VPN, Sound & KDE",
            source: "shell/components/SettingsView.qml",
            description: "Cycles connectivity & audio pages inside Settings.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Network", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["network", ""] }], afterMs: 380 },
                { type: "action", label: "Wi-Fi", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["wifi", ""] }], afterMs: 380 },
                { type: "action", label: "VPN", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["vpn", ""] }], afterMs: 380 },
                { type: "action", label: "Sound", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["sound", ""] }], afterMs: 380 },
                { type: "action", label: "KDE Connect", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["kde_connect", ""] }], afterMs: 420 },
                { type: "action", label: "Discord RPC", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["discord_rpc", ""] }], afterMs: 380 },
                { type: "reset", label: "Collapse Settings", cmds: [{ target: "visualtest", fn: "openIslandApp", args: [""] }] }
            ]
        },
        {
            id: "settings.vpn-tailscale",
            title: "VPN & Proxy: Tailscale Remote Access",
            source: "shell/components/SettingsView.qml",
            description: "Verifies Tailscale setup, browser sign-in, connected phone guide, Shields Up lock, and Remote Desktop Tailscale IP row.",
            steps: [
                { type: "setup", label: "Reset & seed needs_setup", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "setTailscalePreview", args: ["needs_setup"] }] },
                { type: "action", label: "Open VPN & Proxy", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["vpn", ""] }], afterMs: 450 },
                { type: "action", label: "State: Needs Sign In", cmds: [{ target: "visualtest", fn: "setTailscalePreview", args: ["needs_login"] }], afterMs: 380 },
                { type: "action", label: "State: Connected", cmds: [{ target: "visualtest", fn: "setTailscalePreview", args: ["connected"] }], afterMs: 480 },
                { type: "assert", label: "Verify Tailscale connected", prop: "tsConnected", expect: true, cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "assert", label: "Verify Tailscale IP", prop: "tsSelfIp", expect: "100.64.0.10", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "assert", label: "Verify default Direct P2P", prop: "tsConnectionMode", expect: "p2p", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Select Peer Relay (UDP)", cmds: [{ target: "visualtest", fn: "setTailscaleConnectionMode", args: ["peer_relay"] }], afterMs: 260 },
                { type: "assert", label: "Verify connection mode updated", prop: "tsConnectionMode", expect: "peer_relay", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "State: Shields Up (Locked)", cmds: [{ target: "visualtest", fn: "setTailscalePreview", args: ["shields_up"] }], afterMs: 380 },
                { type: "assert", label: "Verify Shields Up active", prop: "tsShieldsUp", expect: true, cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Open Remote Desktop page", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["remote_desktop", ""] }], afterMs: 420 },
                { type: "reset", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "settings.system-storage-updates",
            title: "System, Storage, Backup & Updates",
            source: "shell/components/StorageSettingsPage.qml",
            description: "Cycles System, Storage, Backup, and Updates pages (with preview updates).",
            steps: [
                { type: "setup", label: "Reset & seed 6 updates", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "setPackageUpdates", args: ["6"] }] },
                { type: "action", label: "System", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["system", ""] }], afterMs: 400 },
                { type: "action", label: "Storage", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["storage", ""] }], afterMs: 450 },
                { type: "action", label: "Backup", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["backup", ""] }], afterMs: 420 },
                { type: "action", label: "Updates", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["updates", ""] }], afterMs: 450 },
                { type: "reset", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "settings.sound-normalization",
            title: "Sound & Audio: Loudness Normalization",
            source: "shell/components/SettingsView.qml",
            description: "Verifies Sound & Audio normalization toggle, ceiling slider, error/unavailable states, and spotlight containment without touching host PipeWire.",
            steps: [
                { type: "setup", label: "Reset & seed normalization OFF", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "setNormalizePreview", args: ["true", "false", "-10", ""] }] },
                { type: "action", label: "Open Sound & Audio", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["sound", ""] }], afterMs: 480 },
                { type: "assert", label: "Verify normalization OFF", prop: "normalizeEnabled", expect: false, cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "toggle", label: "Loudness Normalization", initial: false, onCmds: [{ target: "visualtest", fn: "setNormalizePreview", args: ["true", "true", "-10", ""] }], offCmds: [{ target: "visualtest", fn: "setNormalizePreview", args: ["true", "false", "-10", ""] }] },
                { type: "action", label: "Enable normalization", cmds: [{ target: "visualtest", fn: "setNormalizePreview", args: ["true", "true", "-10", ""] }], afterMs: 260 },
                { type: "assert", label: "Verify normalization ON", prop: "normalizeEnabled", expect: true, cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "slider", label: "Normalization ceiling", min: -20, max: -3, step: 1, value: -10, cmds: [{ target: "visualtest", fn: "setNormalizePreview", args: ["true", "true", "{val}", ""] }] },
                { type: "action", label: "Set ceiling -16 dB", cmds: [{ target: "visualtest", fn: "setNormalizePreview", args: ["true", "true", "-16", ""] }], afterMs: 220 },
                { type: "assert", label: "Verify ceiling -16 dB", prop: "normalizeLimitDb", expect: -16, cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Preview error state", cmds: [{ target: "visualtest", fn: "setNormalizePreview", args: ["true", "false", "-10", "Audio limiter could not start"] }], afterMs: 240 },
                { type: "assert", label: "Verify error message", prop: "normalizeError", expect: "Audio limiter could not start", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Preview unavailable state", cmds: [{ target: "visualtest", fn: "setNormalizePreview", args: ["false", "false", "-10", ""] }], afterMs: 240 },
                { type: "assert", label: "Verify unavailable", prop: "normalizeAvailable", expect: false, cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Spotlight 'normalization'", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["sound", "normalization"] }], afterMs: 420 },
                { type: "reset", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "settings.system-shell-gc",
            title: "System: Shell GC (Oh my god, this shell too bloated)",
            source: "shell/components/SettingsView.qml",
            description: "Verifies the in-process Shell GC row, Subarashiki Hibi subtitle, Purge button feedback, RSS delta readout, and spotlight containment.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Settings -> System", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["system", ""] }], afterMs: 480 },
                { type: "assert", label: "Verify GC idle initially", prop: "gcRunning", expect: false, cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Trigger Shell GC", cmds: [{ target: "visualtest", fn: "triggerShellGc" }], afterMs: 650 },
                { type: "assert", label: "Verify GC finished", prop: "gcRunning", expect: false, cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Spotlight 'bloated'", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["system", "bloated"] }], afterMs: 420 },
                { type: "reset", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "settings.discord-rpc",
            title: "Network: Discord RPC Redesign & Preview",
            source: "shell/components/SettingsView.qml",
            description: "Verifies the separate status + master toggle card, full-width Discord preview card with icon version tooltip, persona presets, and advanced asset settings.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Discord RPC", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["discord_rpc", ""] }], afterMs: 450 },
                { type: "action", label: "Spotlight 'large icon'", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["discord_rpc", "large icon"] }], afterMs: 420 },
                { type: "action", label: "Spotlight 'version'", cmds: [{ target: "visualtest", fn: "openSettingsPage", args: ["discord_rpc", "version"] }], afterMs: 420 },
                { type: "reset", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        }
    ]
};
