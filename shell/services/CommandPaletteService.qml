pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import ".."

Singleton {
    id: root

    // Theme preset aliases for `.theme <name>` / `.t <name>` and Tab autocomplete
    readonly property var themePresets: [
        { key: "oled", name: "OLED Pure" },
        { key: "nord", name: "Nord Frost" },
        { key: "mica", name: "Mica Monochrome" },
        { key: "catppuccin", name: "Catppuccin Mocha" },
        { key: "mica-dark", name: "Mica Dark" },
        { key: "adaptive", name: "Adaptive" }
    ]

    // Fallback metadata used only if shell/commands.json fails to load
    readonly property var _fallbackCommands: [
        { name: "reload",   alias: "r",   argHint: "[qml-only|hard|restart]", desc: "Reload Paithosh shell",              icon: "refresh",    category: "System",  argCompletions: ["qml-only", "hard", "restart"] },
        { name: "hypr",     alias: "h",   argHint: "",                        desc: "Reload compositor config",           icon: "layers",     category: "System",  argCompletions: [] },
        { name: "vpn",      alias: "v",   argHint: "[on|off|<tunnel>]",       desc: "Toggle or select VPN tunnel",        icon: "shield",     category: "System",  argCompletions: ["on", "off"] },
        { name: "dnd",      alias: "d",   argHint: "[on|off]",                desc: "Toggle or set Do Not Disturb",       icon: "bell-off",   category: "System",  argCompletions: ["on", "off"] },
        { name: "lock",     alias: "l",   argHint: "",                        desc: "Lock screen now",                    icon: "lock",       category: "System",  argCompletions: [] },
        { name: "rec",      alias: "rec", argHint: "[on|off]",                desc: "Toggle or set screen recording",     icon: "video",      category: "System",  argCompletions: ["on", "off"] },
        { name: "remote",   alias: "rem", argHint: "[on|off]",                desc: "Toggle or set Remote Desktop",       icon: "monitor",    category: "System",  argCompletions: ["on", "off"] },
        { name: "mute",     alias: "m",   argHint: "[on|off]",                desc: "Toggle or set audio mute",           icon: "volume-x",   category: "Audio",   argCompletions: ["on", "off"] },
        { name: "vol",      alias: "vol", argHint: "<0-100|+N|-N|mute>",      desc: "Set or adjust output volume",        icon: "volume",     category: "Audio",   argCompletions: ["mute", "unmute", "toggle"] },
        { name: "bri",      alias: "b",   argHint: "<10-100|+N|-N>",          desc: "Set or adjust screen brightness",    icon: "sun",        category: "Display", argCompletions: [] },
        { name: "night",    alias: "n",   argHint: "[on|off]",                desc: "Toggle or set night brightness mode",icon: "moon",       category: "Display", argCompletions: ["on", "off"] },
        { name: "theme",    alias: "t",   argHint: "[preset]",                desc: "Switch or cycle theme preset",       icon: "palette",    category: "Display", argCompletions: ["oled", "nord", "mica", "catppuccin", "mica-dark", "adaptive"] },
        { name: "ws",       alias: "w",   argHint: "<1-10>",                  desc: "Switch to workspace",                icon: "layers",     category: "Window",  argCompletions: ["1", "2", "3", "4", "5", "6", "7", "8", "9", "10"] },
        { name: "kill",     alias: "k",   argHint: "",                        desc: "Close active focused window",        icon: "close",      category: "Window",  argCompletions: [] },
        { name: "float",    alias: "f",   argHint: "",                        desc: "Toggle floating on active window",   icon: "maximize",   category: "Window",  argCompletions: [] },
        { name: "pin",      alias: "p",   argHint: "",                        desc: "Toggle pin on active window",        icon: "circle-dot", category: "Window",  argCompletions: [] },
        { name: "layout",   alias: "lay", argHint: "[tiling|floating|toggle]",desc: "Switch new-window spawn mode (tiling / floating)", icon: "layout", category: "Window", argCompletions: ["tiling", "floating", "toggle"] },
        { name: "file",     alias: "fm",  argHint: "[--detach] [path]",       desc: "Open folder or file in Paithosh Files", icon: "folder",  category: "Tools",   argCompletions: ["--detach"] },
        { name: "settings", alias: "set", argHint: "[page]",                  desc: "Open Paithosh Settings",             icon: "settings",   category: "Tools",   argCompletions: ["home", "system", "network", "personalization", "display", "sound", "input", "performance", "updates", "backup", "storage", "accessibility", "wifi", "vpn", "discord_rpc", "kde_connect", "appearance", "keybind", "layout", "lockscreen", "about"] },
        { name: "software", alias: "sw",  argHint: "[app]",                   desc: "Open Paithosh Software Manager",     icon: "packages",   category: "Tools",   argCompletions: [] },
        { name: "shot",     alias: "s",   argHint: "",                        desc: "Capture area screenshot to clipboard", icon: "scissors", category: "Tools",   argCompletions: [] },
        { name: "clean",    alias: "c",   argHint: "",                        desc: "Clear clipboard & notifications",    icon: "trash",      category: "Tools",   argCompletions: [] },
        { name: "backup",   alias: "bak", argHint: "",                        desc: "Open Paithosh Backup settings",      icon: "hard-drive", category: "Tools",   argCompletions: [] },
        { name: "cmd",      alias: "?",   argHint: "",                        desc: "Open Command Palette cheatsheet",    icon: "terminal",   category: "Help",    argCompletions: [] }
    ]

    // Single Source of Truth loaded from shell/commands.json
    property var commands: _fallbackCommands

    property int _prevBrightness: 70
    property bool _nightActive: false
    property bool _pendingVpnToggle: false
    property string _pendingVpnTarget: ""
    property int _pendingWs: 0

    Timer {
        id: wsSwitchTimer
        interval: 40
        repeat: false
        onTriggered: {
            const ws = root._pendingWs;
            root._pendingWs = 0;
            if (ws >= 1 && ws <= 10) {
                CompositorService.switchWorkspace(ws);
            }
        }
    }

    FileView {
        id: commandsFile
        path: Quickshell.shellDir + "/commands.json"
        blockLoading: true
        printErrors: false
        onLoaded: root._loadCommandsFromFile()
    }

    function _loadCommandsFromFile() {
        try {
            const raw = commandsFile.text();
            if (!raw || raw.trim() === "") return;
            const parsed = JSON.parse(raw);
            if (Array.isArray(parsed) && parsed.length > 0) {
                root.commands = parsed;
            }
        } catch (e) {
            // Keep fallback registry if JSON is momentarily malformed during edit
        }
    }

    Component.onCompleted: _loadCommandsFromFile()

    Connections {
        target: VpnProxyService
        function onTunnelsChanged() {
            if (!root._pendingVpnToggle || VpnProxyService.tunnels.length === 0) return;
            root._pendingVpnToggle = false;
            const target = root._pendingVpnTarget;
            root._pendingVpnTarget = "";
            if (target !== "") {
                const hit = root._findTunnel(target);
                if (hit) VpnProxyService.toggleTunnel(hit.name);
            } else {
                VpnProxyService.toggleTunnel(VpnProxyService.tunnels[0].name);
            }
        }
    }

    Process {
        id: shotProc
        running: false
    }

    function _findCommand(token) {
        const low = String(token || "").trim().toLowerCase();
        for (let i = 0; i < commands.length; ++i) {
            const c = commands[i];
            if (c.name === low || (c.alias && c.alias.toLowerCase() === low)) return c;
        }
        return null;
    }

    function _findThemePreset(arg) {
        const low = String(arg || "").trim().toLowerCase();
        if (low === "") return null;
        for (let i = 0; i < themePresets.length; ++i) {
            if (themePresets[i].key.startsWith(low) || themePresets[i].name.toLowerCase().startsWith(low)) {
                return themePresets[i];
            }
        }
        return null;
    }

    function _findTunnel(arg) {
        const low = String(arg || "").trim().toLowerCase();
        if (low === "" || !VpnProxyService.tunnels) return null;
        for (let i = 0; i < VpnProxyService.tunnels.length; ++i) {
            const t = VpnProxyService.tunnels[i];
            if (t.name && t.name.toLowerCase() === low) return t;
        }
        for (let i = 0; i < VpnProxyService.tunnels.length; ++i) {
            const t = VpnProxyService.tunnels[i];
            if (t.name && t.name.toLowerCase().startsWith(low)) return t;
        }
        return null;
    }

    function _parseToggleArg(arg) {
        const low = String(arg || "").trim().toLowerCase();
        if (low === "" || low === "toggle") return "toggle";
        if (low === "on" || low === "true" || low === "1" || low === "enable") return "on";
        if (low === "off" || low === "false" || low === "0" || low === "disable") return "off";
        return "invalid";
    }

    function _parseNumericArg(arg) {
        const trimmed = String(arg || "").trim();
        const m = /^([+-]?)(\d+)$/.exec(trimmed);
        if (!m) return null;
        const sign = m[1];
        const value = parseInt(m[2], 10);
        if (isNaN(value)) return null;
        if (sign === "+") return { relative: true, delta: value };
        if (sign === "-") return { relative: true, delta: -value };
        return { relative: false, value: value };
    }

    function _parseFileArg(arg) {
        const trimmed = String(arg || "").trim();
        let detach = false;
        let pathPart = "";
        if (trimmed !== "") {
            const toks = trimmed.split(/\s+/);
            const rest = [];
            for (let i = 0; i < toks.length; ++i) {
                if (rest.length === 0 && (toks[i] === "--detach" || toks[i] === "-d")) {
                    detach = true;
                } else {
                    rest.push(toks[i]);
                }
            }
            pathPart = rest.join(" ").trim();
        }
        return { detach: detach, rawPath: pathPart };
    }

    function _expandHome(rawPath) {
        const p = String(rawPath || "").trim();
        const home = Quickshell.env("HOME") || "/tmp";
        if (p === "" || p === "~") return home;
        if (p.startsWith("~/")) return home + p.slice(1);
        if (p.startsWith("file://")) return p.slice(7);
        return p;
    }

    function _previewCommand(c, argStr) {
        const name = c.name;
        const arg = String(argStr || "").trim();
        if (arg === "") return { desc: c.desc, invalid: false };

        if (name === "vol") {
            const low = arg.toLowerCase();
            if (low === "mute") return { desc: "Mute audio output", invalid: false };
            if (low === "unmute") return { desc: "Unmute audio output", invalid: false };
            if (low === "toggle") return { desc: "Toggle audio mute", invalid: false };
            const n = _parseNumericArg(arg);
            if (!n) return { desc: "Expected 0-100, +N, -N, or mute", invalid: true };
            if (n.relative) return { desc: (n.delta >= 0 ? "Increase" : "Decrease") + " output volume by " + Math.abs(n.delta) + "%", invalid: false };
            const clamped = Math.max(0, Math.min(100, n.value));
            return { desc: "Set output volume to " + clamped + "%", invalid: false };
        }
        if (name === "bri") {
            const n = _parseNumericArg(arg);
            if (!n) return { desc: "Expected 10-100, +N, or -N", invalid: true };
            if (n.relative) return { desc: (n.delta >= 0 ? "Increase" : "Decrease") + " screen brightness by " + Math.abs(n.delta) + "%", invalid: false };
            const clamped = Math.max(10, Math.min(100, n.value));
            return { desc: "Set screen brightness to " + clamped + "%", invalid: false };
        }
        if (name === "dnd" || name === "rec" || name === "remote" || name === "night" || name === "mute") {
            const mode = _parseToggleArg(arg);
            if (mode === "invalid") return { desc: "Expected on, off, or toggle", invalid: true };
            const labels = { dnd: "Do Not Disturb", rec: "screen recording", remote: "Remote Desktop", night: "night mode", mute: "audio mute" };
            if (mode === "toggle") return { desc: "Toggle " + labels[name], invalid: false };
            return { desc: "Turn " + labels[name] + " " + mode, invalid: false };
        }
        if (name === "vpn") {
            const mode = _parseToggleArg(arg);
            if (mode === "on") return { desc: "Connect primary VPN tunnel", invalid: false };
            if (mode === "off") return { desc: "Disconnect active VPN tunnel", invalid: false };
            if (mode === "toggle") return { desc: "Toggle primary VPN tunnel", invalid: false };
            const t = _findTunnel(arg);
            if (t) return { desc: (t.active ? "Disconnect" : "Connect") + " tunnel " + t.name, invalid: false };
            return { desc: "Toggle VPN tunnel “" + arg + "”", invalid: false };
        }
        if (name === "theme") {
            const preset = _findThemePreset(arg);
            if (!preset) return { desc: "Unknown preset (oled, nord, mica, catppuccin, mica-dark, adaptive)", invalid: true };
            return { desc: "Switch theme to " + preset.name, invalid: false };
        }
        if (name === "ws") {
            const ws = parseInt(arg, 10);
            if (!/^\d+$/.test(arg) || isNaN(ws) || ws < 1 || ws > 10) return { desc: "Expected workspace 1-10", invalid: true };
            return { desc: "Switch to workspace " + ws, invalid: false };
        }
        if (name === "layout") {
            const low = arg.toLowerCase();
            if (low === "" || low === "toggle") {
                const next = CompositorService.layoutName === "floating" ? "Tiling" : "Floating";
                return { desc: "Switch new-window spawn mode to " + next, invalid: false };
            }
            if (low === "tiling" || low === "floating") {
                return { desc: "Switch new-window spawn mode to " + (low === "floating" ? "Floating" : "Tiling"), invalid: false };
            }
            return { desc: "Expected tiling, floating, or toggle", invalid: true };
        }
        if (name === "reload") {
            const low = arg.toLowerCase();
            if (low === "qml-only" || low === "hard" || low === "restart") {
                return { desc: "Reload Paithosh shell (" + low + ")", invalid: false };
            }
            return { desc: "Expected qml-only, hard, or restart", invalid: true };
        }
        if (name === "file") {
            const f = _parseFileArg(arg);
            const target = f.rawPath !== "" ? f.rawPath : "~";
            return { desc: "Open " + target + (f.detach ? " in detached Files window" : " in Paithosh Files"), invalid: false };
        }
        if (name === "settings") {
            return { desc: "Open Settings › " + arg, invalid: false };
        }
        if (name === "software") {
            return { desc: "Open Software Manager › " + arg, invalid: false };
        }
        return { desc: c.desc, invalid: false };
    }

    function liveTag(cmdName) {
        if (cmdName === "dnd") return NotificationService.dnd ? "ON" : "OFF";
        if (cmdName === "vpn") return VpnProxyService.vpnActive ? "ON" : "OFF";
        if (cmdName === "rec") return ScreenRecordService.recording ? "REC" : "OFF";
        if (cmdName === "remote") return RemoteDesktopService.running ? "ON" : "OFF";
        if (cmdName === "mute") return AudioService.muted ? "MUTED" : String(AudioService.volumePct) + "%";
        if (cmdName === "night") return root._nightActive ? "ON" : "OFF";
        if (cmdName === "theme") return Theme.activePreset;
        if (cmdName === "layout") return CompositorService.layoutName === "floating" ? "FLOATING" : "TILING";
        return "";
    }

    function _makeHit(c, argStr) {
        const live = liveTag(c.name);
        const preview = _previewCommand(c, argStr);
        return {
            name: c.name,
            alias: c.alias || "",
            argHint: c.argHint || "",
            desc: c.desc || "",
            previewDesc: preview.desc,
            argInvalid: preview.invalid,
            icon: c.icon || "terminal",
            category: c.category || "Tools",
            tag: live !== "" ? live : (c.alias && c.alias !== c.name ? ("." + c.alias) : c.category),
            argStr: argStr,
            isPort: false
        };
    }

    function match(rawCmdText) {
        const trimmed = (rawCmdText || "").trim();
        if (/^\d{2,5}$/.test(trimmed)) {
            return [{
                name: trimmed,
                alias: "",
                argHint: "",
                desc: "Open http://localhost:" + trimmed + " in browser",
                previewDesc: "Open http://localhost:" + trimmed + " in browser",
                argInvalid: false,
                icon: "globe",
                category: "Dev",
                tag: "Localhost",
                isPort: true
            }];
        }

        const spaceIdx = trimmed.indexOf(" ");
        const token = (spaceIdx === -1 ? trimmed : trimmed.slice(0, spaceIdx)).toLowerCase();
        const argStr = spaceIdx === -1 ? "" : trimmed.slice(spaceIdx + 1).trim();

        const exactHits = [];
        const prefixHits = [];
        const subHits = [];
        for (let i = 0; i < commands.length; ++i) {
            const c = commands[i];
            if (token === "") {
                prefixHits.push(_makeHit(c, argStr));
            } else if (c.alias === token || c.name === token) {
                exactHits.push(_makeHit(c, argStr));
            } else if (c.name.startsWith(token) || (c.alias && c.alias.startsWith(token))) {
                prefixHits.push(_makeHit(c, argStr));
            } else if (c.name.indexOf(token) !== -1 || c.desc.toLowerCase().indexOf(token) !== -1) {
                subHits.push(_makeHit(c, argStr));
            }
        }
        return exactHits.concat(prefixHits, subHits).slice(0, 6);
    }

    // Returns only the dimmed suffix to append after rawInput (never mutates rawInput).
    function ghostCompletion(rawInput) {
        if (!rawInput || !rawInput.startsWith(".")) return "";
        const body = rawInput.slice(1);
        if (body === "" || /^\d+$/.test(body.trim())) return "";

        const spaceIdx = body.indexOf(" ");
        if (spaceIdx === -1) {
            const lower = body.toLowerCase();
            // Non-prefix exact aliases (like .?, .fm, or .bak) need no ghost suffix
            for (let i = 0; i < commands.length; ++i) {
                const c = commands[i];
                if (c.alias === lower && !c.name.startsWith(lower)) return "";
            }
            for (let i = 0; i < commands.length; ++i) {
                const c = commands[i];
                if (c.name.startsWith(lower) && c.name.length > lower.length) {
                    const tail = c.name.slice(lower.length);
                    return c.argHint !== "" ? (tail + " ") : tail;
                }
            }
            return "";
        }

        const cmdTok = body.slice(0, spaceIdx).toLowerCase();
        const argPart = body.slice(spaceIdx + 1);
        if (argPart === "" || argPart.indexOf(" ") !== -1) return "";

        const cmd = _findCommand(cmdTok);
        if (!cmd) return "";
        const lowArg = argPart.toLowerCase();

        const candidates = Array.isArray(cmd.argCompletions) ? cmd.argCompletions.slice() : [];
        if (cmd.name === "vpn" && Array.isArray(VpnProxyService.tunnels)) {
            for (let i = 0; i < VpnProxyService.tunnels.length; ++i) {
                if (VpnProxyService.tunnels[i].name) candidates.push(String(VpnProxyService.tunnels[i].name));
            }
        }
        for (let i = 0; i < candidates.length; ++i) {
            const cand = String(candidates[i]);
            if (cand.toLowerCase().startsWith(lowArg) && cand.length > lowArg.length) {
                return cand.slice(lowArg.length);
            }
        }
        return "";
    }

    function execute(hit, shellState, opts) {
        if (!hit) return { ok: false, message: "No command selected" };
        const fromCli = Boolean(opts && opts.fromCli);
        const finish = function(ok, msg) {
            if (!fromCli && shellState) shellState.closePopovers();
            return { ok: ok, message: msg || "" };
        };

        if (hit.isPort) {
            if (!fromCli) SoundService.playBubblePop();
            AppService.openUrl("http://localhost:" + hit.name);
            return finish(true, "Opened http://localhost:" + hit.name);
        }

        const name = hit.name;
        const arg = String(hit.argStr || "").trim();

        if (name === "cmd") {
            if (!fromCli) SoundService.playBubblePop();
            if (shellState) shellState.togglePopover("cheatsheet", CompositorService.focusedScreen());
            return { ok: true, message: "Opened Command Palette cheatsheet" };
        }

        if (!fromCli) SoundService.play("volume-up.wav", 0.56, false);

        if (name === "dnd") {
            const mode = _parseToggleArg(arg);
            if (mode === "invalid") return { ok: false, message: "Expected on, off, or toggle" };
            NotificationService.dnd = (mode === "toggle") ? !NotificationService.dnd : (mode === "on");
            return finish(true, "Do Not Disturb " + (NotificationService.dnd ? "ON" : "OFF"));
        } else if (name === "vpn") {
            const mode = _parseToggleArg(arg);
            if (mode === "on") {
                if (VpnProxyService.vpnActive) return finish(true, "VPN already ON");
                if (VpnProxyService.tunnels.length > 0) VpnProxyService.toggleTunnel(VpnProxyService.tunnels[0].name);
                else { root._pendingVpnToggle = true; root._pendingVpnTarget = ""; VpnProxyService.refresh(); }
                return finish(true, "Connecting VPN");
            } else if (mode === "off") {
                if (!VpnProxyService.vpnActive) return finish(true, "VPN already OFF");
                VpnProxyService.toggleTunnel(VpnProxyService.activeTunnel);
                return finish(true, "Disconnecting VPN");
            } else if (mode === "toggle") {
                if (VpnProxyService.vpnActive) VpnProxyService.toggleTunnel(VpnProxyService.activeTunnel);
                else if (VpnProxyService.tunnels.length > 0) VpnProxyService.toggleTunnel(VpnProxyService.tunnels[0].name);
                else { root._pendingVpnToggle = true; root._pendingVpnTarget = ""; VpnProxyService.refresh(); }
                return finish(true, VpnProxyService.vpnActive ? "Disconnecting VPN" : "Connecting VPN");
            } else {
                const t = _findTunnel(arg);
                if (t) {
                    VpnProxyService.toggleTunnel(t.name);
                    return finish(true, (t.active ? "Disconnecting " : "Connecting ") + t.name);
                }
                if (VpnProxyService.tunnels.length === 0) {
                    root._pendingVpnToggle = true;
                    root._pendingVpnTarget = arg;
                    VpnProxyService.refresh();
                    return finish(true, "Refreshing VPN tunnels for " + arg);
                }
                return { ok: false, message: "VPN tunnel not found: " + arg };
            }
        } else if (name === "rec") {
            const mode = _parseToggleArg(arg);
            if (mode === "invalid") return { ok: false, message: "Expected on, off, or toggle" };
            if (mode === "on") ScreenRecordService.start();
            else if (mode === "off") ScreenRecordService.stop();
            else ScreenRecordService.toggle();
            return finish(true, "Screen recording " + (mode === "toggle" ? "toggled" : mode.toUpperCase()));
        } else if (name === "remote") {
            const mode = _parseToggleArg(arg);
            if (mode === "invalid") return { ok: false, message: "Expected on, off, or toggle" };
            const target = (mode === "toggle") ? !RemoteDesktopService.running : (mode === "on");
            RemoteDesktopService.setRunning(target);
            return finish(true, "Remote Desktop " + (target ? "ON" : "OFF"));
        } else if (name === "lock") {
            LockService.lock("");
            return finish(true, "Locked screen");
        } else if (name === "reload") {
            const mode = arg.toLowerCase();
            if (mode !== "" && mode !== "qml-only" && mode !== "hard" && mode !== "restart") {
                return { ok: false, message: "Expected qml-only, hard, or restart" };
            }
            if (shellState && typeof shellState.requestShellReload === "function") {
                if (!fromCli) shellState.closePopovers();
                shellState.requestShellReload({
                    reloadHyprland: mode !== "qml-only",
                    hard: mode === "hard",
                    restartProcess: mode === "restart",
                    reason: mode === "qml-only" ? "Config Reloaded" : "Shell Reloaded"
                });
                return { ok: true, message: mode === "" ? "Reloaded shell" : ("Reloaded shell (" + mode + ")") };
            }
            if (typeof Quickshell.reload === "function") Quickshell.reload(true);
            return { ok: true, message: "Reloaded shell" };
        } else if (name === "hypr") {
            CompositorService.reloadCompositor();
            return finish(true, "Reloaded compositor config");
        } else if (name === "mute") {
            const mode = _parseToggleArg(arg);
            if (mode === "invalid") return { ok: false, message: "Expected on, off, or toggle" };
            if (mode === "toggle") AudioService.toggleMute();
            else AudioService.setMuted(mode === "on");
            return finish(true, mode === "toggle" ? "Toggled audio mute" : ("Audio mute " + mode.toUpperCase()));
        } else if (name === "vol") {
            if (arg === "") {
                AudioService.toggleMute();
                return finish(true, "Toggled audio mute");
            }
            const low = arg.toLowerCase();
            if (low === "mute") { AudioService.setMuted(true); return finish(true, "Audio muted"); }
            if (low === "unmute") { AudioService.setMuted(false); return finish(true, "Audio unmuted"); }
            if (low === "toggle") { AudioService.toggleMute(); return finish(true, "Toggled audio mute"); }
            const n = _parseNumericArg(arg);
            if (!n) return { ok: false, message: "Expected 0-100, +N, -N, or mute" };
            if (n.relative) {
                AudioService.adjustVolume(n.delta);
                return finish(true, "Adjusted volume by " + (n.delta >= 0 ? "+" : "") + n.delta + "%");
            }
            const v = Math.max(0, Math.min(100, n.value));
            AudioService.setVolume(v, true);
            return finish(true, "Volume set to " + v + "%");
        } else if (name === "bri") {
            const n = _parseNumericArg(arg);
            if (!n) return { ok: false, message: "Expected 10-100, +N, or -N" };
            if (n.relative) {
                BrightnessService.adjustBrightness(n.delta);
                return finish(true, "Adjusted brightness by " + (n.delta >= 0 ? "+" : "") + n.delta + "%");
            }
            const b = Math.max(10, Math.min(100, n.value));
            BrightnessService.setBrightness(b, true);
            return finish(true, "Brightness set to " + b + "%");
        } else if (name === "night") {
            const mode = _parseToggleArg(arg);
            if (mode === "invalid") return { ok: false, message: "Expected on, off, or toggle" };
            const turnOn = (mode === "toggle") ? !root._nightActive : (mode === "on");
            if (turnOn && !root._nightActive) {
                root._prevBrightness = Math.max(15, Math.round(BrightnessService.brightnessPct || 70));
                BrightnessService.setBrightness(20, true);
                root._nightActive = true;
            } else if (!turnOn && root._nightActive) {
                BrightnessService.setBrightness(root._prevBrightness, true);
                root._nightActive = false;
            }
            return finish(true, "Night mode " + (root._nightActive ? "ON" : "OFF"));
        } else if (name === "theme") {
            if (arg !== "") {
                const preset = _findThemePreset(arg);
                if (!preset) return { ok: false, message: "Unknown theme preset: " + arg + " (oled, nord, mica, catppuccin, mica-dark, adaptive)" };
                Theme.applyPreset(preset.name);
                return finish(true, "Theme switched to " + preset.name);
            }
            let idx = 0;
            for (let i = 0; i < themePresets.length; ++i) {
                if (themePresets[i].name === Theme.activePreset) {
                    idx = (i + 1) % themePresets.length;
                    break;
                }
            }
            Theme.applyPreset(themePresets[idx].name);
            return finish(true, "Theme switched to " + themePresets[idx].name);
        } else if (name === "ws") {
            const ws = parseInt(arg, 10);
            if (!/^\d+$/.test(arg) || isNaN(ws) || ws < 1 || ws > 10) {
                return { ok: false, message: "Expected workspace 1-10" };
            }
            if (fromCli) {
                CompositorService.switchWorkspace(ws);
                return { ok: true, message: "Switched to workspace " + ws };
            }
            // Close the search popover first so releasing WlrKeyboardFocus.Exclusive
            // commits before the compositor processes the workspace focus switch.
            if (shellState) shellState.closePopovers();
            root._pendingWs = ws;
            wsSwitchTimer.restart();
            return { ok: true, message: "Switched to workspace " + ws };
        } else if (name === "kill") {
            if (LockService.locked) return { ok: false, message: "Screen is locked" };
            CompositorService.closeActiveWindow();
            return finish(true, "Closed active window");
        } else if (name === "float") {
            CompositorService.toggleFloating();
            return finish(true, "Toggled floating");
        } else if (name === "pin") {
            CompositorService.togglePin();
            return finish(true, "Toggled pin");
        } else if (name === "layout") {
            const low = arg.toLowerCase();
            let target = "";
            if (low === "" || low === "toggle") {
                target = CompositorService.layoutName === "floating" ? "tiling" : "floating";
            } else if (low === "tiling" || low === "floating") {
                target = low;
            } else {
                return { ok: false, message: "Expected tiling, floating, or toggle" };
            }
            CompositorService.setLayout(target);
            return finish(true, "New windows will spawn " + (target === "floating" ? "Floating" : "Tiling"));
        } else if (name === "file") {
            if (LockService.locked) return { ok: false, message: "Screen is locked" };
            const f = _parseFileArg(arg);
            if (shellState) {
                const expanded = _expandHome(f.rawPath);
                if (f.rawPath !== "") {
                    FileService.lastPath = expanded;
                    FileService.pendingOpenPath = expanded;
                }
                shellState.showIslandApp("files", null);
                if (f.detach) {
                    Qt.callLater(function() { shellState.detachIslandApp("files"); });
                }
                return { ok: true, message: "Opened " + (f.rawPath !== "" ? f.rawPath : "Files") };
            }
            return { ok: false, message: "Shell state unavailable" };
        } else if (name === "settings") {
            if (LockService.locked) return { ok: false, message: "Screen is locked" };
            if (shellState) {
                const page = arg !== "" ? arg : "home";
                shellState.settingsPage = page;
                shellState.openIslandApp("settings", null);
                return { ok: true, message: "Opened Settings (" + page + ")" };
            }
            return { ok: false, message: "Shell state unavailable" };
        } else if (name === "software") {
            if (LockService.locked) return { ok: false, message: "Screen is locked" };
            ModuleApi.openSoftware(arg);
            return { ok: true, message: arg !== "" ? ("Opened Software (" + arg + ")") : "Opened Software Manager" };
        } else if (name === "shot") {
            if (LockService.locked) return { ok: false, message: "Screen is locked" };
            shotProc.running = false;
            shotProc.command = ["bash", Quickshell.shellDir + "/scripts/screenshot.sh", "region-clip", Quickshell.shellDir];
            shotProc.running = true;
            return finish(true, "Started area screenshot");
        } else if (name === "clean") {
            ClipboardService.clearAll();
            NotificationService.clearAll();
            return finish(true, "Cleared clipboard and notifications");
        } else if (name === "backup") {
            if (LockService.locked) return { ok: false, message: "Screen is locked" };
            if (shellState) {
                shellState.settingsPage = "backup";
                shellState.openIslandApp("settings", null);
                return { ok: true, message: "Opened Backup settings" };
            }
            return { ok: false, message: "Shell state unavailable" };
        }

        return { ok: false, message: "Unknown command: " + name };
    }

    function executeFromCli(nameOrAlias, rawArgStr, shellState) {
        const cmd = _findCommand(nameOrAlias);
        if (!cmd) {
            return JSON.stringify({ ok: false, message: "Unknown command: " + String(nameOrAlias || "") });
        }
        const res = execute({
            name: cmd.name,
            argStr: String(rawArgStr || "").trim(),
            isPort: false
        }, shellState, { fromCli: true });
        return JSON.stringify(res || { ok: false, message: "Command failed" });
    }
}
