pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property var binds: []
    property int totalComboCount: 0
    property var categoryCounts: ({ all: 0, island: 0, screenshot: 0, apps: 0, window: 0, command: 0 })
    property string mainMod: "SUPER"
    property string statusText: ""
    property bool statusOk: true
    property bool busy: false

    property var _undoSnapshot: null
    readonly property bool canUndo: _undoSnapshot !== null

    property string _queuedPayload: ""
    property string _queuedStatus: ""
    property bool _hasQueuedWrite: false
    property bool _queuedReset: false

    readonly property var categoryOrder: ["island", "screenshot", "apps", "window", "command"]
    readonly property var categoryMeta: ({
        island:     { label: "Dynamic Island",     shortLabel: "Island",  iconName: "bolt",     desc: "Paithosh shell, launcher, search & OSD" },
        screenshot: { label: "Capture & Record",   shortLabel: "Capture", iconName: "image",    desc: "Screenshots & screen recording" },
        apps:       { label: "Applications",       shortLabel: "Apps",    iconName: "grid",     desc: "Launch apps & default programs" },
        window:     { label: "Window & Workspace", shortLabel: "Window",  iconName: "list",     desc: "Focus, tiling, close & workspaces" },
        command:    { label: "Commands & Media",   shortLabel: "Custom",  iconName: "terminal", desc: "Custom shell commands & media keys" }
    })

    readonly property string shellDir: Quickshell.shellDir
    readonly property string projectRoot: Quickshell.shellDir.replace(/\/shell\/?$/, "")
    readonly property string _scriptPath: shellDir + "/scripts/paithosh-keybinds.py"
    property bool _loadedOnce: false
    property bool _reading: false
    property bool _writing: false
    property bool _resetting: false
    property bool _reloading: false

    readonly property var islandActions: {
        const all = [
            { id: "toggleLauncher",    label: "Toggle Launcher",            desc: "Open or close Paithosh app launcher",     lua: 'hl.dsp.exec_cmd(qsIpc .. "toggleLauncher")',          opts: "" },
            { id: "toggleSearch",      label: "Toggle Search",              desc: "Open universal search in Dynamic Island", lua: 'hl.dsp.exec_cmd(qsIpc .. "toggleSearch")',            opts: "" },
            { id: "toggleCommandPalette", label: "Command Palette (.)",      desc: "Open Quick Search in . command mode",     lua: 'hl.dsp.exec_cmd(qsIpc .. "toggleCommandPalette")',    opts: "" },
            { id: "toggleOverview",    label: "Workspace Overview",         desc: "Show all workspaces & window overview",   lua: 'hl.dsp.exec_cmd(qsIpc .. "toggleOverview")',          opts: "" },
            { id: "toggleClipboard",   label: "Clipboard History",          desc: "Open clipboard history manager",          lua: 'hl.dsp.exec_cmd(qsIpc .. "toggleClipboard")',         opts: "" },
            { id: "macroClipboard",    label: "Macro Clipboard",            desc: "Toggle multi copy-paste capture",         lua: 'hl.dsp.exec_cmd(qsIpc .. "toggleMacroClipboard")',    opts: "" },
            { id: "toggleMouseEmu",    label: "Toggle Mouse Emulation",     desc: "Enable or disable keyboard mouse control", lua: 'hl.dsp.exec_cmd(qsIpc .. "toggleMouseEmu")',          opts: "", hyprOnly: true },
            { id: "openFiles",         label: "Open Files Drawer",          desc: "Open quick file browser in Island",       lua: 'hl.dsp.exec_cmd(qsIpc .. "openFiles")',               opts: "" },
            { id: "openSettings",      label: "Open Settings",              desc: "Open Paithosh Settings panel",            lua: 'hl.dsp.exec_cmd(qsIpc .. "openSettings home")',       opts: "" },
            { id: "dashMission",       label: "Dashboard: Mission Control", desc: "Open Mission Control tab in Island",      lua: 'hl.dsp.exec_cmd(qsIpc .. "toggleDashboard mission")', opts: "" },
            { id: "dashTasks",         label: "Dashboard: Task Manager",    desc: "Open Task Manager tab in Island",         lua: 'hl.dsp.exec_cmd(qsIpc .. "toggleDashboard tasks")',   opts: "" },
            { id: "dashKde",           label: "Dashboard: KDE Connect",     desc: "Open KDE Connect tab in Island",          lua: 'hl.dsp.exec_cmd(qsIpc .. "toggleDashboard kde")',     opts: "" },
            { id: "dashPower",         label: "Dashboard: Power Station",   desc: "Open Power Station tab in Island",        lua: 'hl.dsp.exec_cmd(qsIpc .. "toggleDashboard power")',   opts: "" },
            { id: "lockScreen",        label: "Lock Screen",                desc: "Lock session with Paithosh Statusbar Lock", lua: 'hl.dsp.exec_cmd(qsIpc .. "lock")',                    opts: "" },
            { id: "toggleHideBar",     label: "Toggle Hide Bar",            desc: "Show or hide the Dynamic Island bar",     lua: 'hl.dsp.exec_cmd(qsIpc .. "toggleHideBar")',           opts: "" },
            { id: "toggleBarPosition", label: "Swap Bar Position",          desc: "Toggle Dynamic Island top / bottom",      lua: 'hl.dsp.exec_cmd(qsIpc .. "toggleBarPosition")',       opts: "" },
            { id: "nextWallpaper",     label: "Next Wallpaper",             desc: "Cycle to the next desktop wallpaper",     lua: 'hl.dsp.exec_cmd(qsIpc .. "nextWallpaper")',           opts: "" },
            { id: "volUp",             label: "Volume Up (+5%)",            desc: "Increase volume with Dynamic Island OSD", lua: 'hl.dsp.exec_cmd(qsIpc .. "adjustVolume 5")',          opts: "{ locked = true, repeating = true }" },
            { id: "volDown",           label: "Volume Down (-5%)",          desc: "Decrease volume with Dynamic Island OSD", lua: 'hl.dsp.exec_cmd(qsIpc .. "adjustVolume -5")',         opts: "{ locked = true, repeating = true }" },
            { id: "volMute",           label: "Toggle Mute",                desc: "Mute or unmute audio with Island OSD",    lua: 'hl.dsp.exec_cmd(qsIpc .. "toggleMute")',              opts: "{ locked = true }" },
            { id: "brightUp",          label: "Brightness Up (+5%)",        desc: "Increase screen brightness with OSD",     lua: 'hl.dsp.exec_cmd(qsIpc .. "adjustBrightness 5")',      opts: "{ locked = true, repeating = true }" },
            { id: "brightDown",        label: "Brightness Down (-5%)",      desc: "Decrease screen brightness with OSD",     lua: 'hl.dsp.exec_cmd(qsIpc .. "adjustBrightness -5")',     opts: "{ locked = true, repeating = true }" },
            { id: "cycleAlert",        label: "Cycle Island Alert",         desc: "Cycle active Dynamic Island alert pill",  lua: 'hl.dsp.exec_cmd(qsIpc .. "cycleAlert")',              opts: "" }
        ];
        if (CompositorService.isHyprland) return all;
        const out = [];
        for (let i = 0; i < all.length; ++i) {
            if (!all[i].hyprOnly) out.push(all[i]);
        }
        return out;
    }

    readonly property var screenshotActions: {
        const all = [
            { id: "shotFullClip",   label: "Fullscreen → Clipboard",    desc: "grim",               lua: 'hl.dsp.exec_cmd("grim - | wl-copy && " .. qsIpc .. "notifyStatus \\"Screenshot copied\\"")', opts: "" },
            { id: "shotRegionClip", label: "Region Select → Clipboard", desc: "grim + slurp",       lua: 'hl.dsp.exec_cmd("g=\\"$(slurp)\\" && [ -n \\"$g\\" ] && grim -g \\"$g\\" - | wl-copy && " .. qsIpc .. "notifyStatus \\"Region copied\\"")', opts: "" },
            { id: "screenRecord",   label: "Screen Recording",          desc: "wf-recorder toggle", lua: 'hl.dsp.exec_cmd(qsIpc .. "toggleScreenRecord")', opts: "" },
            { id: "shotFullSave",   label: "Fullscreen → Save PNG",     desc: "~/Pictures/Screenshots", lua: 'hl.dsp.exec_cmd("mkdir -p ~/Pictures/Screenshots && grim ~/Pictures/Screenshots/shot_$(date +%Y%m%d_%H%M%S).png && " .. qsIpc .. "notifyStatus \\"Screenshot saved\\"")', opts: "" },
            { id: "shotRegionSave",   label: "Region Select → Save PNG",   desc: "~/Pictures/Screenshots", lua: 'hl.dsp.exec_cmd("g=\\"$(slurp)\\" && [ -n \\"$g\\" ] && mkdir -p ~/Pictures/Screenshots && grim -g \\"$g\\" ~/Pictures/Screenshots/region_$(date +%Y%m%d_%H%M%S).png && " .. qsIpc .. "notifyStatus \\"Region saved\\"")', opts: "" },
            { id: "shotWindowClip",   label: "Active Window → Clipboard",  desc: "grim + hyprctl",         lua: 'hl.dsp.exec_cmd("hyprctl activewindow -j | python3 -c \'import sys,json;w=json.load(sys.stdin);a,s=w[\\"at\\"],w[\\"size\\"];print(f\\"{a[0]},{a[1]} {s[0]}x{s[1]}\\")\' | xargs -I{} grim -g \\"{}\\" - | wl-copy && " .. qsIpc .. "notifyStatus \\"Window copied\\"")', opts: "", hyprOnly: true },
            { id: "translateRegion",  label: "Translate Region (Overlay)", desc: "Screen Translator",      lua: 'hl.dsp.exec_cmd(qsIpc .. "moduleEmit translator:action region")',  opts: "" },
            { id: "translateScreen",  label: "Translate Screen (Overlay)", desc: "Screen Translator",      lua: 'hl.dsp.exec_cmd(qsIpc .. "moduleEmit translator:action screen")',  opts: "" },
            { id: "translateExtract", label: "Extract Text → Clipboard",   desc: "Screen Translator OCR",  lua: 'hl.dsp.exec_cmd(qsIpc .. "moduleEmit translator:action extract")', opts: "" },
            { id: "translateDismiss", label: "Dismiss Translator Overlay", desc: "Screen Translator",      lua: 'hl.dsp.exec_cmd(qsIpc .. "moduleEmit translator:action dismiss")', opts: "" }
        ];
        if (CompositorService.isHyprland) return all;
        const out = [];
        for (let i = 0; i < all.length; ++i) {
            if (!all[i].hyprOnly) out.push(all[i]);
        }
        return out;
    }

    readonly property var defaultAppActions: [
        { id: "defaultTerminal",    label: "Default Terminal",     desc: "programs.terminal",    lua: "hl.dsp.exec_cmd(programs.terminal)",    opts: "" },
        { id: "defaultFileManager", label: "Default File Manager", desc: "programs.fileManager", lua: "hl.dsp.exec_cmd(programs.fileManager)", opts: "" },
        { id: "defaultMenu",        label: "Default App Menu",     desc: "programs.menu",        lua: "hl.dsp.exec_cmd(programs.menu)",        opts: "" }
    ]

    readonly property var windowActions: {
        const all = [
            { id: "winClose",      label: "Close Active Window", desc: "", lua: "hl.dsp.window.close()" },
            { id: "winKill",       label: "Force Kill Window",   desc: "", lua: "hl.dsp.window.kill()" },
            { id: "winFullscreen", label: "Toggle Fullscreen",   desc: "", lua: "hl.dsp.window.fullscreen()" },
            { id: "winFloat",      label: "Toggle Floating",     desc: "", lua: 'hl.dsp.window.float({ action = "toggle" })', tilingOnly: true },
            { id: "winPseudo",     label: "Toggle Pseudo-Tile",  desc: "", lua: "hl.dsp.window.pseudo()", hyprOnly: true },
            { id: "winSplit",      label: "Toggle Split",        desc: "", lua: 'hl.dsp.layout("togglesplit")', hyprOnly: true },
            { id: "focusLeft",     label: "Focus Left",          desc: "", lua: 'hl.dsp.focus({ direction = "left" })', tilingOnly: true },
            { id: "focusRight",    label: "Focus Right",         desc: "", lua: 'hl.dsp.focus({ direction = "right" })', tilingOnly: true },
            { id: "focusUp",       label: "Focus Up",            desc: "", lua: 'hl.dsp.focus({ direction = "up" })', tilingOnly: true },
            { id: "focusDown",     label: "Focus Down",          desc: "", lua: 'hl.dsp.focus({ direction = "down" })', tilingOnly: true },
            { id: "moveLeft",      label: "Move Window Left",    desc: "", lua: 'hl.dsp.window.move({ direction = "left" })', tilingOnly: true },
            { id: "moveRight",     label: "Move Window Right",   desc: "", lua: 'hl.dsp.window.move({ direction = "right" })', tilingOnly: true },
            { id: "moveUp",        label: "Move Window Up",      desc: "", lua: 'hl.dsp.window.move({ direction = "up" })', tilingOnly: true },
            { id: "moveDown",      label: "Move Window Down",    desc: "", lua: 'hl.dsp.window.move({ direction = "down" })', tilingOnly: true },
            { id: "wsNext",        label: "Next Workspace",       desc: "", lua: 'hl.dsp.focus({ workspace = "r+1" })', opts: "" },
            { id: "wsPrev",        label: "Previous Workspace",   desc: "", lua: 'hl.dsp.focus({ workspace = "r-1" })', opts: "" },
            { id: "winDragMouse",  label: "Drag Window (Mouse)",  desc: "Hold & drag mouse to move",   lua: "hl.dsp.window.drag()",   opts: "{ mouse = true }", hyprOnly: true },
            { id: "winResizeMouse",label: "Resize Window (Mouse)",desc: "Hold & drag mouse to resize", lua: "hl.dsp.window.resize()", opts: "{ mouse = true }", hyprOnly: true },
            { id: "exitHypr",      label: CompositorService.isHyprland ? "Exit Hyprland" : "Exit Session", desc: CompositorService.isHyprland ? "hyprshutdown / exit" : "Log out of compositor", lua: 'hl.dsp.exec_cmd("command -v hyprshutdown >/dev/null 2>&1 && hyprshutdown || hyprctl dispatch exit")', opts: "" }
        ];
        if (CompositorService.isHyprland) return all;
        const out = [];
        for (let i = 0; i < all.length; ++i) {
            if (all[i].hyprOnly) continue;
            if (all[i].tilingOnly && !CompositorService.caps.tilingLayout) continue;
            out.push(all[i]);
        }
        return out;
    }

    function ensureLoaded() {
        if (_loadedOnce || _reading) return;
        refresh();
    }

    function escapeLuaString(s) {
        return String(s || "")
            .replace(/\\/g, "\\\\")
            .replace(/"/g, '\\"')
            .replace(/\r/g, "\\r")
            .replace(/\n/g, "\\n");
    }

    function buildExecCmdLua(cmd) {
        return 'hl.dsp.exec_cmd("' + escapeLuaString(cmd) + '")';
    }

    function shellQuoteArg(s) {
        const str = String(s || "");
        if (/^[A-Za-z0-9._@+\-]+$/.test(str)) return str;
        return "'" + str.replace(/'/g, "'\\''") + "'";
    }

    function buildGtkLaunchLua(appId) {
        const cmd = "gtk-launch " + shellQuoteArg(appId);
        return { cmd: cmd, lua: buildExecCmdLua(cmd) };
    }

    function buildOptsLua(existingOpts, locked, repeating, isMouse) {
        const raw = String(existingOpts || "").trim();
        const extra = [];
        let hasMouse = false;
        if (raw.startsWith("{") && raw.endsWith("}")) {
            const inner = raw.slice(1, -1).split(",");
            for (let i = 0; i < inner.length; ++i) {
                const tok = inner[i].trim();
                if (!tok) continue;
                if (/^(locked|repeating)\s*=/.test(tok)) continue;
                if (/^mouse\s*=/.test(tok)) {
                    hasMouse = true;
                    if (isMouse === false) continue;
                }
                extra.push(tok);
            }
        }
        if (isMouse === true && !hasMouse) extra.push("mouse = true");
        if (locked) extra.unshift("locked = true");
        if (repeating) {
            const insertAt = locked ? 1 : 0;
            extra.splice(insertAt, 0, "repeating = true");
        }
        return extra.length > 0 ? ("{ " + extra.join(", ") + " }") : "";
    }

    function normalizeComboKey(combo) {
        if (!combo) return "";
        const parts = String(combo).split("+").map(s => s.trim()).filter(s => s !== "");
        const mods = [];
        let key = "";
        for (let i = 0; i < parts.length; ++i) {
            let up = parts[i].toUpperCase();
            if (up === "CONTROL") up = "CTRL";
            if (up === "SUPER" || up === "CTRL" || up === "ALT" || up === "SHIFT") {
                if (mods.indexOf(up) === -1) mods.push(up);
            } else {
                key = parts[i].toLowerCase();
            }
        }
        const order = ["SUPER", "CTRL", "ALT", "SHIFT"];
        mods.sort((a, b) => order.indexOf(a) - order.indexOf(b));
        return mods.concat(key ? [key] : []).join("+");
    }

    function splitComboParts(combo) {
        if (!combo) return [];
        return String(combo).split("+").map(s => s.trim()).filter(s => s !== "");
    }

    function isModPart(part) {
        const up = String(part || "").toUpperCase();
        return up === "SUPER" || up === "CTRL" || up === "CONTROL" || up === "ALT" || up === "SHIFT";
    }

    readonly property var _prettyKeyMap: ({
        super: "SUPER", ctrl: "CTRL", control: "CTRL", alt: "ALT", shift: "SHIFT",
        space: "SPACE", return: "ENTER", escape: "ESC", backspace: "BKSP",
        delete: "DEL", insert: "INS", prior: "PGUP", next: "PGDN", print: "PRTSC",
        grave: "`", minus: "-", equal: "=", bracketleft: "[", bracketright: "]",
        backslash: "\\", semicolon: ";", apostrophe: "'", comma: ",", period: ".", slash: "/",
        left: "LEFT", right: "RIGHT", up: "UP", down: "DOWN",
        "mouse:272": "LMB", "mouse:273": "RMB", "mouse:274": "MMB"
    })
    readonly property var _xf86KeyMap: ({
        XF86AudioRaiseVolume: "VOL +", XF86AudioLowerVolume: "VOL -",
        XF86AudioMute: "MUTE", XF86AudioMicMute: "MIC MUTE",
        XF86MonBrightnessUp: "BRI +", XF86MonBrightnessDown: "BRI -",
        XF86AudioNext: "NEXT", XF86AudioPrev: "PREV",
        XF86AudioPlay: "PLAY", XF86AudioPause: "PAUSE", XF86AudioStop: "STOP",
        Super_L: "SUPER (Tap)"
    })

    function prettyKeyLabel(part) {
        const p = String(part || "").trim();
        if (_xf86KeyMap[p] !== undefined) return _xf86KeyMap[p];
        const low = p.toLowerCase();
        return _prettyKeyMap[low] !== undefined ? _prettyKeyMap[low] : p.toUpperCase();
    }

    function findConflict(comboStr, ignoreBindId, ignoreComboIdx, isRelease) {
        const norm = normalizeComboKey(comboStr);
        if (!norm) return null;
        const targetRel = Boolean(isRelease);

        for (let i = 0; i < binds.length; ++i) {
            const b = binds[i];
            if (!b) continue;
            if (b.id === "builtin_ws_loop") {
                if (!targetRel) {
                    const mod = (root.mainMod || "SUPER").toUpperCase();
                    for (let d = 0; d <= 9; ++d) {
                        const k1 = normalizeComboKey(mod + " + " + d);
                        const k2 = normalizeComboKey(mod + " + SHIFT + " + d);
                        if (norm === k1 || norm === k2) {
                            return { bindId: b.id, title: b.title, category: b.category };
                        }
                    }
                }
                continue;
            }
            if (b.id === "builtin_super_tap") {
                if (!targetRel && norm === "super_l") {
                    return { bindId: b.id, title: b.title, category: b.category };
                }
                continue;
            }
            if (b.readOnly) continue;

            const combos = b.combos || [];
            for (let j = 0; j < combos.length; ++j) {
                if (b.id === ignoreBindId && (ignoreComboIdx < 0 || j === ignoreComboIdx)) continue;
                if (Boolean(combos[j].release) !== targetRel) continue;
                if (normalizeComboKey(combos[j].combo) === norm) {
                    return { bindId: b.id, title: b.title, category: b.category };
                }
            }
        }
        return null;
    }

    function recomputeCounts(list) {
        const counts = { all: 0, island: 0, screenshot: 0, apps: 0, window: 0, command: 0 };
        let totalCombos = 0;
        for (let i = 0; i < list.length; ++i) {
            const b = list[i];
            const c = b.category || "command";
            counts.all += 1;
            if (counts[c] !== undefined) counts[c] += 1;
            totalCombos += (b.combos ? b.combos.length : 0);
        }
        root.categoryCounts = counts;
        root.totalComboCount = totalCombos;
    }

    function setTransientStatus(msg, ok) {
        root.statusText = msg;
        root.statusOk = ok;
        if (msg !== "") statusClearTimer.restart();
    }

    Timer {
        id: statusClearTimer
        interval: 4200
        onTriggered: root.statusText = ""
    }

    function _runCmd(cmd, onDone) {
        const proc = procComp.createObject(root, { command: cmd, _cb: onDone || null });
        proc.running = true;
        return proc;
    }

    function refresh() {
        if (_reading) return;
        _reading = true;
        root.busy = true;
        _runCmd(["python3", _scriptPath, "read", root.shellDir, "--wm", CompositorService.compositorId], (code, out) => {
            _reading = false;
            root.busy = false;
            _loadedOnce = true;
            if (code !== 0) {
                root.setTransientStatus("Failed to read binds.lua", false);
                return;
            }
            try {
                const parsed = JSON.parse(out);
                if (Array.isArray(parsed)) {
                    root.binds = parsed;
                    root.recomputeCounts(parsed);
                    if (parsed.length > 0 && parsed[0].mainMod) {
                        root.mainMod = parsed[0].mainMod;
                    }
                }
            } catch (e) {
                root.setTransientStatus("Failed to parse binds.lua", false);
            }
        });
    }

    function reloadCompositor() {
        if (_reloading) return;
        if (!CompositorService.isHyprland) {
            CompositorService.reloadCompositor();
            if (root.statusText === "") root.setTransientStatus(CompositorService.compositorLabel + " Reloaded ✓", true);
            return;
        }
        _reloading = true;
        _runCmd(["hyprctl", "reload"], (code, out, err) => {
            _reloading = false;
            const msg = (out + " " + err).trim();
            if (code !== 0 || msg.toLowerCase().indexOf("err") !== -1) {
                root.setTransientStatus("Reload error: " + (msg || "hyprctl failed"), false);
            } else if (root.statusText === "") {
                root.setTransientStatus("Hyprland Reloaded ✓", true);
            }
        });
    }

    function reloadHyprland() {
        reloadCompositor();
    }

    function _dispatchWrite(payloadJson, statusMsg) {
        _writing = true;
        const pendingStatus = statusMsg || "Saved";
        _runCmd(["python3", _scriptPath, "write", payloadJson, root.shellDir, "--wm", CompositorService.compositorId], (code, out, err) => {
            _writing = false;
            if (root._queuedReset) {
                root._queuedReset = false;
                root._hasQueuedWrite = false;
                root.resetToDefaults();
                return;
            }
            if (root._hasQueuedWrite) {
                const nextPayload = root._queuedPayload;
                const nextStatus = root._queuedStatus;
                root._hasQueuedWrite = false;
                root._dispatchWrite(nextPayload, nextStatus);
                return;
            }
            if (code === 0 && out.trim() === "ok") {
                root.reloadHyprland();
                if (pendingStatus) root.setTransientStatus(pendingStatus + " ✓", true);
            } else {
                const errLine = (err || out || "").trim().split("\n")[0] || "Lua validation error";
                root.setTransientStatus("Save failed: " + errLine, false);
                root.refresh();
            }
        });
    }

    function saveBinds(newList, statusMsg, recordUndo) {
        if (recordUndo !== false && root.binds && root.binds.length > 0) {
            root._undoSnapshot = JSON.parse(JSON.stringify(root.binds));
        }
        root.binds = newList;
        recomputeCounts(newList);
        const payload = JSON.stringify(newList);
        if (_writing || _resetting) {
            root._queuedPayload = payload;
            root._queuedStatus = statusMsg || "Saved";
            root._hasQueuedWrite = true;
            return;
        }
        _dispatchWrite(payload, statusMsg);
    }

    function undoLastChange() {
        if (!root._undoSnapshot) return;
        const snap = root._undoSnapshot;
        root._undoSnapshot = null;
        saveBinds(snap, "Restored previous shortcut", false);
    }

    function resetToDefaults() {
        if (root.binds && root.binds.length > 0) {
            root._undoSnapshot = JSON.parse(JSON.stringify(root.binds));
        }
        if (_writing) {
            root._queuedReset = true;
            return;
        }
        if (_resetting) return;
        _resetting = true;
        _runCmd(["python3", _scriptPath, "reset", root.projectRoot, "--wm", CompositorService.compositorId], (code, out, err) => {
            _resetting = false;
            if (code === 0 && out.trim() === "ok") {
                root.refresh();
                root.reloadHyprland();
                root.setTransientStatus("Reset to Defaults ✓", true);
            } else {
                const errLine = (err || out || "").trim().split("\n")[0] || "Failed to reset";
                root.setTransientStatus("Reset failed: " + errLine, false);
            }
            if (root._hasQueuedWrite) {
                const nextPayload = root._queuedPayload;
                const nextStatus = root._queuedStatus;
                root._hasQueuedWrite = false;
                root._dispatchWrite(nextPayload, nextStatus);
            }
        });
    }

    function _computeTier(category, combosList) {
        if (!combosList || combosList.length === 0) return "core";
        for (let i = 0; i < combosList.length; ++i) {
            const parts = splitComboParts(combosList[i].combo);
            const last = parts.length > 0 ? parts[parts.length - 1].toUpperCase() : "";
            if (last.indexOf("XF86") !== 0) return "core";
        }
        return "system";
    }

    function addOrMergeBind(category, title, subtitle, actionLua, command, appId, combosList) {
        if (!combosList || combosList.length === 0) return;
        const copy = binds.slice();
        let existingIdx = -1;
        for (let i = 0; i < copy.length; ++i) {
            if (!copy[i].readOnly && copy[i].actionLua === actionLua) {
                existingIdx = i;
                break;
            }
        }
        if (existingIdx !== -1) {
            const item = Object.assign({}, copy[existingIdx]);
            const curCombos = (item.combos || []).slice();
            for (let k = 0; k < combosList.length; ++k) {
                const normNew = normalizeComboKey(combosList[k].combo);
                const relNew = Boolean(combosList[k].release);
                const dup = curCombos.some(c => normalizeComboKey(c.combo) === normNew && Boolean(c.release) === relNew);
                if (!dup) curCombos.push(combosList[k]);
            }
            item.combos = curCombos;
            item.groupTier = _computeTier(item.category, curCombos);
            copy[existingIdx] = item;
        } else {
            copy.push({
                id: "bind_" + Date.now() + "_" + Math.floor(Math.random() * 1000),
                category: category,
                title: title,
                subtitle: subtitle,
                actionType: category,
                actionLua: actionLua,
                command: command || "",
                appId: appId || "",
                groupTier: _computeTier(category, combosList),
                combos: combosList,
                readOnly: false,
                mainMod: root.mainMod
            });
        }
        saveBinds(copy, "Shortcut added", true);
    }

    function updateBind(bindId, category, title, subtitle, actionLua, command, appId, combosList) {
        const copy = [];
        for (let i = 0; i < binds.length; ++i) {
            if (binds[i].id === bindId) {
                if (!combosList || combosList.length === 0) continue;
                copy.push({
                    id: bindId,
                    category: category,
                    title: title,
                    subtitle: subtitle,
                    actionType: category,
                    actionLua: actionLua,
                    command: command || "",
                    appId: appId || "",
                    groupTier: _computeTier(category, combosList),
                    combos: combosList,
                    readOnly: false,
                    mainMod: root.mainMod
                });
            } else {
                copy.push(binds[i]);
            }
        }
        saveBinds(copy, "Shortcut updated", true);
    }

    function deleteBind(bindId) {
        const copy = binds.filter(b => b.id !== bindId);
        saveBinds(copy, "Shortcut deleted", true);
    }

    Component {
        id: procComp
        Process {
            id: p
            property var _cb: null
            property string _out: ""
            property string _err: ""
            property bool _outDone: false
            property bool _errDone: false
            property bool _exited: false
            property int _code: -1

            function _tryDone() {
                if (!_outDone || !_errDone || !_exited) return;
                _exited = false;
                if (_cb) _cb(_code, _out, _err);
                p.destroy();
            }

            stdout: StdioCollector {
                onStreamFinished: {
                    p._out = text || "";
                    p._outDone = true;
                    p._tryDone();
                }
            }
            stderr: StdioCollector {
                onStreamFinished: {
                    p._err = text || "";
                    p._errDone = true;
                    p._tryDone();
                }
            }
            onExited: function(exitCode) {
                p._code = exitCode;
                p._exited = true;
                p._tryDone();
            }
        }
    }
}
