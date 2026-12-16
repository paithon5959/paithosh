pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import ".."

Singleton {
    id: root

    // Theme preset aliases for `.theme <name>` and Tab autocomplete
    readonly property var themePresets: [
        { key: "oled", name: "OLED Pure" },
        { key: "nord", name: "Nord Frost" },
        { key: "mica", name: "Mica Monochrome" },
        { key: "adaptive", name: "Adaptive" }
    ]

    // Static in-memory command registry (zero disk I/O, <0.1ms match)
    readonly property var commands: [
        { name: "dnd",    argHint: "",         desc: "Toggle Do Not Disturb",              icon: "bell-off",   category: "System" },
        { name: "vpn",    argHint: "",         desc: "Toggle primary VPN tunnel",          icon: "shield",     category: "System" },
        { name: "rec",    argHint: "",         desc: "Toggle screen recording",            icon: "video",      category: "System" },
        { name: "lock",   argHint: "",         desc: "Lock screen now",                    icon: "lock",       category: "System" },
        { name: "reload", argHint: "",         desc: "Reload Paithosh shell",              icon: "refresh",    category: "System" },
        { name: "hypr",   argHint: "",         desc: "Reload compositor config",           icon: "layers",     category: "System" },
        { name: "mute",   argHint: "",         desc: "Toggle audio mute",                  icon: "volume-x",   category: "Audio"  },
        { name: "vol",    argHint: "<0-100>",  desc: "Set output volume percentage",       icon: "volume",     category: "Audio"  },
        { name: "bri",    argHint: "<0-100>",  desc: "Set screen brightness percentage",   icon: "sun",        category: "Display"},
        { name: "night",  argHint: "",         desc: "Toggle low-brightness night mode",   icon: "moon",       category: "Display"},
        { name: "theme",  argHint: "[preset]", desc: "Switch or cycle theme preset",       icon: "palette",    category: "Theme"  },
        { name: "ws",     argHint: "<1-9>",    desc: "Switch to workspace",                icon: "layers",     category: "Window" },
        { name: "kill",   argHint: "",         desc: "Close active focused window",        icon: "close",      category: "Window" },
        { name: "float",  argHint: "",         desc: "Toggle floating on active window",   icon: "maximize",   category: "Window" },
        { name: "pin",    argHint: "",         desc: "Toggle pin on active window",        icon: "circle-dot", category: "Window" },
        { name: "shot",   argHint: "",         desc: "Capture area screenshot to clipboard", icon: "scissors", category: "Tools"  },
        { name: "clean",  argHint: "",         desc: "Clear clipboard & notifications",    icon: "trash",      category: "Tools"  },
        { name: "backup", argHint: "",         desc: "Open Paithosh Backup settings",      icon: "hard-drive", category: "Tools"  }
    ]

    property int _prevBrightness: 70
    property bool _nightActive: false
    property bool _pendingVpnToggle: false

    Connections {
        target: VpnProxyService
        function onTunnelsChanged() {
            if (root._pendingVpnToggle && VpnProxyService.tunnels.length > 0) {
                root._pendingVpnToggle = false;
                VpnProxyService.toggleTunnel(VpnProxyService.tunnels[0].name);
            }
        }
    }

    Process {
        id: hyprProc
        running: false
    }

    Process {
        id: shotProc
        running: false
    }

    function _dispatchHypr(dispatcher, arg) {
        hyprProc.running = false;
        hyprProc.command = arg ? ["hyprctl", "dispatch", dispatcher, String(arg)] : ["hyprctl", "dispatch", dispatcher];
        hyprProc.running = true;
    }

    function liveTag(cmdName) {
        if (cmdName === "dnd") return NotificationService.dnd ? "ON" : "OFF";
        if (cmdName === "vpn") return VpnProxyService.vpnActive ? "ON" : "OFF";
        if (cmdName === "rec") return ScreenRecordService.recording ? "REC" : "OFF";
        if (cmdName === "mute") return AudioService.muted ? "MUTED" : String(Math.round(AudioService.volume)) + "%";
        if (cmdName === "night") return root._nightActive ? "ON" : "OFF";
        if (cmdName === "theme") return Theme.activePreset;
        return "";
    }

    function match(rawCmdText) {
        const trimmed = (rawCmdText || "").trim();
        if (/^\d{2,5}$/.test(trimmed)) {
            return [{
                name: trimmed,
                argHint: "",
                desc: "Open http://localhost:" + trimmed + " in browser",
                icon: "globe",
                category: "Dev",
                tag: "Localhost",
                isPort: true
            }];
        }

        const spaceIdx = trimmed.indexOf(" ");
        const token = (spaceIdx === -1 ? trimmed : trimmed.slice(0, spaceIdx)).toLowerCase();
        const argStr = spaceIdx === -1 ? "" : trimmed.slice(spaceIdx + 1).trim();

        const prefixHits = [];
        const subHits = [];
        for (let i = 0; i < commands.length; ++i) {
            const c = commands[i];
            if (token === "" || c.name.startsWith(token)) {
                prefixHits.push({
                    name: c.name,
                    argHint: c.argHint,
                    desc: c.desc,
                    icon: c.icon,
                    category: c.category,
                    tag: liveTag(c.name) || c.category,
                    argStr: argStr,
                    isPort: false
                });
            } else if (c.name.indexOf(token) !== -1 || c.desc.toLowerCase().indexOf(token) !== -1) {
                subHits.push({
                    name: c.name,
                    argHint: c.argHint,
                    desc: c.desc,
                    icon: c.icon,
                    category: c.category,
                    tag: liveTag(c.name) || c.category,
                    argStr: argStr,
                    isPort: false
                });
            }
        }
        return prefixHits.concat(subHits).slice(0, 6);
    }

    // Returns only the dimmed suffix to append after rawInput (never mutates rawInput).
    function ghostCompletion(rawInput) {
        if (!rawInput || !rawInput.startsWith(".")) return "";
        const body = rawInput.slice(1);
        if (body === "" || /^\d+$/.test(body.trim())) return "";

        const spaceIdx = body.indexOf(" ");
        if (spaceIdx === -1) {
            const lower = body.toLowerCase();
            for (let i = 0; i < commands.length; ++i) {
                const c = commands[i];
                if (c.name.startsWith(lower) && c.name.length > lower.length) {
                    const tail = c.name.slice(lower.length);
                    return c.argHint !== "" ? (tail + " ") : tail;
                }
            }
            return "";
        }

        const cmdName = body.slice(0, spaceIdx).toLowerCase();
        const argPart = body.slice(spaceIdx + 1);
        if (cmdName === "theme" && argPart.length > 0 && argPart.indexOf(" ") === -1) {
            const lowArg = argPart.toLowerCase();
            for (let i = 0; i < themePresets.length; ++i) {
                if (themePresets[i].key.startsWith(lowArg) && themePresets[i].key.length > lowArg.length) {
                    return themePresets[i].key.slice(lowArg.length);
                }
            }
        }
        return "";
    }

    function execute(hit, shellState) {
        if (!hit) return false;
        if (hit.isPort) {
            SoundService.playBubblePop();
            AppService.openUrl("http://localhost:" + hit.name);
            if (shellState) shellState.closePopovers();
            return true;
        }

        const name = hit.name;
        const arg = (hit.argStr || "").trim();
        SoundService.play("volume-up.wav", 0.56, false);

        if (name === "dnd") {
            NotificationService.dnd = !NotificationService.dnd;
        } else if (name === "vpn") {
            if (VpnProxyService.vpnActive) {
                VpnProxyService.toggleTunnel(VpnProxyService.activeTunnel);
            } else if (VpnProxyService.tunnels.length > 0) {
                VpnProxyService.toggleTunnel(VpnProxyService.tunnels[0].name);
            } else {
                root._pendingVpnToggle = true;
                VpnProxyService.refresh();
            }
        } else if (name === "rec") {
            ScreenRecordService.toggle();
        } else if (name === "lock") {
            LockService.lock("");
        } else if (name === "reload") {
            if (shellState && typeof shellState.requestShellReload === "function") {
                shellState.closePopovers();
                shellState.requestShellReload({
                    reloadHyprland: true,
                    hard: false,
                    restartProcess: false,
                    reason: "Shell Reloaded"
                });
                return true;
            }
            if (typeof Quickshell.reload === "function") Quickshell.reload(true);
        } else if (name === "hypr") {
            CompositorService.reloadCompositor();
        } else if (name === "mute") {
            AudioService.toggleMute();
        } else if (name === "vol") {
            const v = parseInt(arg, 10);
            if (!isNaN(v)) AudioService.setVolume(Math.max(0, Math.min(100, v)), true);
            else AudioService.toggleMute();
        } else if (name === "bri") {
            const b = parseInt(arg, 10);
            if (!isNaN(b)) BrightnessService.setBrightness(Math.max(5, Math.min(100, b)), true);
        } else if (name === "night") {
            if (!root._nightActive) {
                root._prevBrightness = Math.max(15, Math.round(BrightnessService.brightness || 70));
                BrightnessService.setBrightness(20, true);
                root._nightActive = true;
            } else {
                BrightnessService.setBrightness(root._prevBrightness, true);
                root._nightActive = false;
            }
        } else if (name === "theme") {
            if (arg !== "") {
                const low = arg.toLowerCase();
                for (let i = 0; i < themePresets.length; ++i) {
                    if (themePresets[i].key.startsWith(low) || themePresets[i].name.toLowerCase().startsWith(low)) {
                        Theme.applyPreset(themePresets[i].name);
                        break;
                    }
                }
            } else {
                let idx = 0;
                for (let i = 0; i < themePresets.length; ++i) {
                    if (themePresets[i].name === Theme.activePreset) {
                        idx = (i + 1) % themePresets.length;
                        break;
                    }
                }
                Theme.applyPreset(themePresets[idx].name);
            }
        } else if (name === "ws") {
            const ws = parseInt(arg, 10);
            if (!isNaN(ws) && ws >= 1) CompositorService.switchWorkspace(ws);
        } else if (name === "kill") {
            _dispatchHypr("killactive", "");
        } else if (name === "float") {
            _dispatchHypr("togglefloating", "");
        } else if (name === "pin") {
            _dispatchHypr("pin", "");
        } else if (name === "shot") {
            shotProc.running = false;
            shotProc.command = ["sh", "-c", "grim -g \"$(slurp)\" - | wl-copy"];
            shotProc.running = true;
        } else if (name === "clean") {
            ClipboardService.clearAll();
            NotificationService.clearAll();
        } else if (name === "backup") {
            if (shellState) {
                shellState.settingsPage = "backup";
                shellState.openIslandApp("settings", null);
                return true;
            }
        }

        if (shellState) shellState.closePopovers();
        return true;
    }
}
