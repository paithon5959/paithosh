pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland

Singleton {
    id: root

    readonly property bool isHyprland: (Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") || "") !== ""
    readonly property string _hyprCfgScript: Quickshell.shellDir + "/scripts/paithosh-hypr-cfg.py"

    // Preview/fallback properties used when running on KDE Wayland before Hyprland switch
    property int previewWs: 1
    property string previewTitle: ""
    property string previewMonitorMode: "extend-right"
    property var monitorDetails: []

    // Hyprland Visual, Layout, Animations & Blur config state (synced with ~/.config/hypr/config/)
    property bool animationsEnabled: true
    property int springStiffness: 260
    property int springDamping: 23
    property bool blurEnabled: true
    property int blurSize: 6
    property int blurPasses: 2
    property real blurVibrancy: 0.12
    property int gapsIn: 6
    property int gapsOut: 12
    property int borderSize: 1
    property int cornerRounding: 18
    property bool shadowEnabled: true
    property real inactiveOpacity: 0.96
    property string layoutName: "dwindle"
    property bool reduceMotionActive: false

    Process {
        id: hyprMonitorsProc
        command: ["hyprctl", "monitors", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(this.text);
                    if (Array.isArray(parsed)) root.monitorDetails = parsed;
                } catch (e) {}
            }
        }
    }

    Timer {
        id: refreshDelayTimer
        interval: 400
        repeat: false
        onTriggered: root.refreshMonitorDetails()
    }

    function refreshMonitorDetails() {
        if (!isHyprland) return;
        hyprMonitorsProc.running = true;
    }

    function refreshOverviewData() {
        if (!isHyprland) return;
        if (Hyprland.refreshToplevels) Hyprland.refreshToplevels();
        if (Hyprland.refreshWorkspaces) Hyprland.refreshWorkspaces();
        if (Hyprland.refreshMonitors) Hyprland.refreshMonitors();
    }

    Component.onCompleted: {
        if (isHyprland) {
            hyprVisualCfgReadProc.running = true;
            refreshMonitorDetails();
            refreshOverviewData();
        }
    }

    function focusedScreen() {
        if (isHyprland && Hyprland.focusedMonitor) {
            const monName = Hyprland.focusedMonitor.name;
            for (let i = 0; i < Quickshell.screens.length; ++i) {
                if (Quickshell.screens[i].name === monName) return Quickshell.screens[i];
            }
        }
        return Quickshell.screens.length > 0 ? Quickshell.screens[0] : null;
    }

    function workspaceIdFor(screen) {
        if (isHyprland && screen) {
            const mon = Hyprland.monitorFor(screen);
            if (mon && mon.activeWorkspace) return mon.activeWorkspace.id;
        }
        return previewWs;
    }

    function workspaceIdsFor(screen) {
        const cur = workspaceIdFor(screen);
        if (isHyprland && Hyprland.workspaces && Hyprland.workspaces.values) {
            const mon = screen ? Hyprland.monitorFor(screen) : null;
            const seen = {};
            const ids = [];
            const wss = Hyprland.workspaces.values;
            for (let i = 0; i < wss.length; ++i) {
                const ws = wss[i];
                if (!ws || ws.id < 1) continue;
                if (mon && ws.monitor && ws.monitor.name !== mon.name) continue;
                if (!seen[ws.id]) {
                    seen[ws.id] = true;
                    ids.push(ws.id);
                }
            }
            if (cur >= 1 && !seen[cur]) ids.push(cur);
            if (ids.length > 0) {
                ids.sort(function(a, b) { return a - b; });
                return ids;
            }
        }
        const n = Math.max(1, cur);
        const fallback = [];
        for (let i = 1; i <= n; ++i) fallback.push(i);
        return fallback;
    }

    function isFullscreenFor(screen) {
        if (isHyprland && screen) {
            const mon = Hyprland.monitorFor(screen);
            if (mon && mon.activeWorkspace && mon.activeWorkspace.hasFullscreen) return true;
        }
        const tl = ToplevelManager.activeToplevel;
        if (tl && tl.fullscreen) {
            if (!screen || !tl.screens) return true;
            for (let i = 0; i < tl.screens.length; ++i) {
                if (tl.screens[i] === screen) return true;
            }
        }
        return false;
    }

    property var _islandDragSuppressors: ({})
    property bool _islandDragSuppressed: false

    function setIslandDragSuppressedFor(screenKey, suppressed) {
        if (!isHyprland) return;
        const key = String(screenKey || "default");
        const next = Object.assign({}, _islandDragSuppressors);
        if (suppressed) {
            next[key] = true;
        } else {
            delete next[key];
        }
        _islandDragSuppressors = next;
        const shouldSuppress = Object.keys(next).length > 0;
        if (shouldSuppress === _islandDragSuppressed) return;
        _islandDragSuppressed = shouldSuppress;
        if (shouldSuppress) {
            Quickshell.execDetached(["hyprctl", "eval", "hl.unbind(\"SUPER + mouse:272\"); hl.unbind(\"SUPER + mouse:273\")"]);
        } else {
            Quickshell.execDetached(["hyprctl", "eval", "hl.bind(\"SUPER + mouse:272\", hl.dsp.window.drag(), { mouse = true }); hl.bind(\"SUPER + mouse:273\", hl.dsp.window.resize(), { mouse = true })"]);
        }
    }

    Component.onDestruction: {
        if (_islandDragSuppressed && isHyprland) {
            _islandDragSuppressed = false;
            _islandDragSuppressors = ({});
            Quickshell.execDetached(["hyprctl", "eval", "hl.bind(\"SUPER + mouse:272\", hl.dsp.window.drag(), { mouse = true }); hl.bind(\"SUPER + mouse:273\", hl.dsp.window.resize(), { mouse = true })"]);
        }
    }

    function monitorBoundsFor(screen) {
        if (isHyprland && screen) {
            const mon = Hyprland.monitorFor(screen);
            if (mon) {
                return {
                    x: mon.x || 0,
                    y: mon.y || 0,
                    width: mon.width || screen.width || 1920,
                    height: mon.height || screen.height || 1080
                };
            }
        }
        return {
            x: 0,
            y: 0,
            width: screen ? (screen.width || 1920) : 1920,
            height: screen ? (screen.height || 1080) : 1080
        };
    }

    function isOverlappedFor(screen, barPosition) {
        if (isHyprland && screen) {
            const mon = Hyprland.monitorFor(screen);
            if (!mon || !mon.activeWorkspace) return false;
            const wsId = mon.activeWorkspace.id;
            const isBottom = barPosition === "bottom";
            if (Hyprland.toplevels && Hyprland.toplevels.values) {
                const vals = Hyprland.toplevels.values;
                const monY = mon.y || 0;
                const monH = mon.height || screen.height || 1080;
                for (let i = 0; i < vals.length; ++i) {
                    const tl = vals[i];
                    if (!tl || !tl.workspace || tl.workspace.id !== wsId) continue;
                    const ipc = tl.lastIpcObject;
                    if (ipc && ipc.at && ipc.size) {
                        const relY = ipc.at[1] - monY;
                        if (ipc.size[1] > 0) {
                            if (isBottom) {
                                if (relY + ipc.size[1] > monH - 56) return true;
                            } else {
                                if (relY < 56) return true;
                            }
                        }
                    } else {
                        return true;
                    }
                }
            }
        }
        return false;
    }

    function formatWindowName(rawName, fallbackTitle) {
        let name = String(rawName || "").trim();
        if (name === "") return String(fallbackTitle || "");
        if (name.indexOf(".") !== -1) {
            const parts = name.split(".");
            name = parts[parts.length - 1] || name;
        }
        if (name.length > 0 && name === name.toLowerCase()) {
            name = name.charAt(0).toUpperCase() + name.slice(1);
        }
        return name;
    }

    function activeTitleFor(screen) {
        if (previewTitle !== "") return previewTitle;
        if (isHyprland) {
            const ht = Hyprland.activeToplevel;
            const mon = screen ? Hyprland.monitorFor(screen) : Hyprland.focusedMonitor;
            // Blank when focused window isn't on this monitor's visible workspace (e.g. empty workspace)
            if (ht && ht.title && mon && mon.activeWorkspace && ht.workspace
                && ht.workspace.id === mon.activeWorkspace.id
                && (!screen || !Hyprland.focusedMonitor || Hyprland.focusedMonitor.name === screen.name)) {
                const rawClass = (ht.lastIpcObject && ht.lastIpcObject.class)
                    || (ht.wayland && ht.wayland.appId)
                    || "";
                return formatWindowName(rawClass, ht.title);
            }
            return "";
        }
        const tl = ToplevelManager.activeToplevel;
        if (tl && (tl.appId || tl.title)) return formatWindowName(tl.appId, tl.title);
        return "";
    }

    function monitorsList() {
        if (isHyprland && Hyprland.monitors && Hyprland.monitors.values && Hyprland.monitors.values.length > 0) {
            const out = [];
            const vals = Hyprland.monitors.values;
            for (let i = 0; i < vals.length; ++i) {
                const m = vals[i];
                out.push({
                    name: m.name || ("Monitor " + (i + 1)),
                    width: m.width || 1920,
                    height: m.height || 1080,
                    refreshRate: Math.round(m.refreshRate || 60),
                    primary: i === 0
                });
            }
            return out;
        }
        return [
            { name: "eDP-1", width: 2560, height: 1600, refreshRate: 165, primary: true },
            { name: "HDMI-A-1", width: 1920, height: 1080, refreshRate: 144, primary: false }
        ];
    }

    function switchWorkspace(id) {
        const ws = Math.max(1, Math.min(10, id));
        previewWs = ws;
        if (isHyprland) {
            Hyprland.dispatch("hl.dsp.focus({ workspace = " + ws + " })");
        }
    }

    function _normAddr(address) {
        const safe = String(address || "").replace(/[^0-9a-fA-Fx]/g, "");
        if (safe === "") return "";
        return safe.indexOf("0x") === 0 ? safe : ("0x" + safe);
    }

    function resolveCaptureSource(item) {
        if (!item) return null;
        if (item.kind === "screen") {
            const targetScreen = String(item.screenName || item.id || "");
            if (targetScreen === "") return null;
            const screens = Quickshell.screens || [];
            for (let i = 0; i < screens.length; ++i) {
                if (screens[i].name === targetScreen) return screens[i];
            }
            return null;
        }
        if (item.kind === "window") {
            const targetAddr = _normAddr(item.address || item.windowAddress || item.id || "").toLowerCase();
            const targetCls = String(item.cls || item.windowClass || "").toLowerCase();
            const targetTitle = String(item.title || item.windowTitle || "");

            if (isHyprland && Hyprland.toplevels && Hyprland.toplevels.values) {
                const tls = Hyprland.toplevels.values;
                if (targetAddr !== "") {
                    for (let i = 0; i < tls.length; ++i) {
                        const tl = tls[i];
                        if (!tl || !tl.wayland) continue;
                        const ipc = tl.lastIpcObject || {};
                        const a1 = _normAddr(tl.address).toLowerCase();
                        const a2 = _normAddr(ipc.address).toLowerCase();
                        if (a1 === targetAddr || a2 === targetAddr) return tl.wayland;
                    }
                }
                if (targetTitle !== "") {
                    for (let i = 0; i < tls.length; ++i) {
                        const tl = tls[i];
                        if (!tl || !tl.wayland) continue;
                        const ipc = tl.lastIpcObject || {};
                        const c = String(ipc.class || tl.wayland.appId || "").toLowerCase();
                        if (tl.title === targetTitle && (targetCls === "" || c === targetCls)) {
                            return tl.wayland;
                        }
                    }
                    for (let i = 0; i < tls.length; ++i) {
                        const tl = tls[i];
                        if (tl && tl.wayland && tl.title === targetTitle) return tl.wayland;
                    }
                }
                if (targetCls !== "") {
                    for (let i = 0; i < tls.length; ++i) {
                        const tl = tls[i];
                        if (!tl || !tl.wayland) continue;
                        const ipc = tl.lastIpcObject || {};
                        const c = String(ipc.class || tl.wayland.appId || "").toLowerCase();
                        if (c === targetCls) return tl.wayland;
                    }
                }
            }

            if (ToplevelManager.toplevels && ToplevelManager.toplevels.values) {
                const tvals = ToplevelManager.toplevels.values;
                for (let i = 0; i < tvals.length; ++i) {
                    const tl = tvals[i];
                    if (!tl) continue;
                    const appId = String(tl.appId || "").toLowerCase();
                    if (targetTitle !== "" && tl.title === targetTitle && (targetCls === "" || appId === targetCls)) {
                        return tl;
                    }
                }
                for (let i = 0; i < tvals.length; ++i) {
                    const tl = tvals[i];
                    if (!tl) continue;
                    if (targetTitle !== "" && tl.title === targetTitle) return tl;
                    if (targetCls !== "" && String(tl.appId || "").toLowerCase() === targetCls) return tl;
                }
            }
        }
        return null;
    }

    function focusWindow(address) {
        if (!isHyprland) return;
        const normAddr = _normAddr(address);
        if (normAddr !== "") Hyprland.dispatch("hl.dsp.focus({ window = 'address:" + normAddr + "' })");
    }

    function focusWindowByApp(appName, desktopEntry, summary) {
        if (!isHyprland || !Hyprland.toplevels || !Hyprland.toplevels.values) return false;
        const appLower = String(appName || "").trim().toLowerCase();
        const deskLower = String(desktopEntry || "").trim().toLowerCase();
        const sumLower = String(summary || "").trim().toLowerCase();
        if (appLower === "" && deskLower === "") return false;

        const tls = Hyprland.toplevels.values;
        let bestAddr = "";
        let bestScore = 0;

        for (let i = 0; i < tls.length; ++i) {
            const tl = tls[i];
            if (!tl) continue;
            const ipc = tl.lastIpcObject || {};
            const addr = tl.address ? String(tl.address) : (ipc.address ? String(ipc.address) : "");
            if (addr === "") continue;

            const rawClass = String(ipc.class || (tl.wayland && tl.wayland.appId) || "").toLowerCase();
            const fmtName = formatWindowName(rawClass, tl.title || "").toLowerCase();
            const title = String(tl.title || "").toLowerCase();

            let score = 0;
            if (deskLower !== "" && (rawClass === deskLower || fmtName === deskLower)) {
                score = 100;
            } else if (appLower !== "" && (rawClass === appLower || fmtName === appLower)) {
                score = 90;
            } else if (deskLower !== "" && (rawClass.indexOf(deskLower) !== -1 || deskLower.indexOf(rawClass) !== -1)) {
                score = 70;
            } else if (appLower !== "" && rawClass !== "" && (rawClass.indexOf(appLower) !== -1 || appLower.indexOf(rawClass) !== -1)) {
                score = 60;
            } else if (appLower !== "" && title.indexOf(appLower) !== -1) {
                score = 40;
            } else if (sumLower !== "" && title.indexOf(sumLower) !== -1) {
                score = 20;
            }

            if (score > bestScore) {
                bestScore = score;
                bestAddr = addr;
            }
        }

        if (bestAddr !== "") {
            focusWindow(bestAddr);
            return true;
        }
        return false;
    }

    function closeWindow(address) {
        if (!isHyprland) return;
        const normAddr = _normAddr(address);
        if (normAddr !== "") Hyprland.dispatch("hl.dsp.window.close({ window = 'address:" + normAddr + "' })");
    }

    function moveWindowToWorkspace(address, wsId, silent) {
        if (!wsId || wsId < 1) return;
        if (!isHyprland) {
            previewWs = wsId;
            return;
        }
        const normAddr = _normAddr(address);
        if (normAddr === "") return;
        const isSilent = (silent === undefined) ? true : Boolean(silent);
        Hyprland.dispatch("hl.dsp.window.move({ workspace = " + wsId + ", window = 'address:" + normAddr + "', silent = " + (isSilent ? "true" : "false") + " })");
    }

    function workspaceOverviewModel() {
        const count = 10;
        const slots = [];
        for (let i = 1; i <= count; ++i) {
            slots.push({
                id: i,
                name: String(i),
                isFocused: false,
                hasFullscreen: false,
                monitorName: "",
                windows: []
            });
        }

        if (!isHyprland) {
            // Deterministic preview fallback when running outside Hyprland
            slots[0].isFocused = (previewWs === 1);
            slots[0].windows = [
                { address: "0x1", title: "kitty — ~/Projects/paithosh", appClass: "kitty", focused: true, floating: false, relX: 0.02, relY: 0.04, relW: 0.47, relH: 0.92 },
                { address: "0x2", title: "Chromium", appClass: "chromium", focused: false, floating: false, relX: 0.51, relY: 0.04, relW: 0.47, relH: 0.92 }
            ];
            slots[1].isFocused = (previewWs === 2);
            slots[1].windows = [
                { address: "0x3", title: "Code — shell.qml", appClass: "code", focused: false, floating: false, relX: 0.02, relY: 0.04, relW: 0.96, relH: 0.92 }
            ];
            slots[2].isFocused = (previewWs === 3);
            slots[2].windows = [
                { address: "0x4", title: "Spotify", appClass: "spotify", focused: false, floating: false, relX: 0.02, relY: 0.04, relW: 0.96, relH: 0.56 },
                { address: "0x5", title: "btop", appClass: "kitty", focused: false, floating: false, relX: 0.02, relY: 0.62, relW: 0.96, relH: 0.34 }
            ];
            return slots;
        }

        const monByName = {};
        if (Hyprland.monitors && Hyprland.monitors.values) {
            const mons = Hyprland.monitors.values;
            for (let i = 0; i < mons.length; ++i) {
                const m = mons[i];
                if (!m) continue;
                const sc = (m.scale && m.scale > 0) ? m.scale : 1.0;
                monByName[m.name] = {
                    x: m.x || 0,
                    y: m.y || 0,
                    w: Math.max(1, (m.width || 1920) / sc),
                    h: Math.max(1, (m.height || 1080) / sc)
                };
            }
        }

        const focusedWsId = Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : -1;
        const activeAddr = (Hyprland.activeToplevel && Hyprland.activeToplevel.address)
            ? String(Hyprland.activeToplevel.address)
            : "";

        if (Hyprland.workspaces && Hyprland.workspaces.values) {
            const wss = Hyprland.workspaces.values;
            for (let i = 0; i < wss.length; ++i) {
                const ws = wss[i];
                if (!ws || ws.id < 1 || ws.id > count) continue;
                const slot = slots[ws.id - 1];
                slot.name = ws.name ? String(ws.name) : String(ws.id);
                slot.isFocused = (ws.id === focusedWsId) || Boolean(ws.focused);
                slot.hasFullscreen = Boolean(ws.hasFullscreen);
                slot.monitorName = ws.monitor ? String(ws.monitor.name || "") : "";
            }
        }
        if (focusedWsId >= 1 && focusedWsId <= count) {
            slots[focusedWsId - 1].isFocused = true;
        }

        if (Hyprland.toplevels && Hyprland.toplevels.values) {
            const tls = Hyprland.toplevels.values;
            for (let i = 0; i < tls.length; ++i) {
                const tl = tls[i];
                if (!tl || !tl.workspace) continue;
                const wsId = tl.workspace.id;
                if (wsId < 1 || wsId > count) continue;

                const ipc = tl.lastIpcObject || {};
                const rawClass = ipc.class || (tl.wayland && tl.wayland.appId) || "";
                const appName = formatWindowName(rawClass, tl.title || "Window");
                const addr = tl.address ? String(tl.address) : (ipc.address ? String(ipc.address) : "");
                const monName = (tl.monitor && tl.monitor.name) ? tl.monitor.name : slots[wsId - 1].monitorName;
                const monRect = monByName[monName] || { x: 0, y: 0, w: 1920, h: 1080 };

                let relX = 0.02;
                let relY = 0.04;
                let relW = 0.96;
                let relH = 0.92;
                let hasGeom = false;
                if (ipc.at && ipc.size && ipc.size[0] > 0 && ipc.size[1] > 0) {
                    relX = Math.max(0.01, Math.min(0.92, (ipc.at[0] - monRect.x) / monRect.w));
                    relY = Math.max(0.02, Math.min(0.88, (ipc.at[1] - monRect.y) / monRect.h));
                    relW = Math.max(0.14, Math.min(1.0 - relX - 0.01, ipc.size[0] / monRect.w));
                    relH = Math.max(0.18, Math.min(1.0 - relY - 0.02, ipc.size[1] / monRect.h));
                    hasGeom = true;
                }

                slots[wsId - 1].windows.push({
                    address: addr,
                    title: tl.title ? String(tl.title) : appName,
                    appClass: appName,
                    focused: (activeAddr !== "" && addr === activeAddr) || Boolean(tl.activated),
                    floating: Boolean(ipc.floating),
                    wayland: tl.wayland || null,
                    hasGeom: hasGeom,
                    relX: relX,
                    relY: relY,
                    relW: relW,
                    relH: relH
                });
            }
        }

        // Auto-tile any windows missing IPC geometry so they never stack on top of each other
        for (let i = 0; i < slots.length; ++i) {
            const wins = slots[i].windows;
            const noGeom = [];
            for (let j = 0; j < wins.length; ++j) {
                if (!wins[j].hasGeom) noGeom.push(wins[j]);
            }
            if (noGeom.length > 1) {
                const gap = 0.02;
                const cellW = (1.0 - gap * (noGeom.length + 1)) / noGeom.length;
                for (let k = 0; k < noGeom.length; ++k) {
                    noGeom[k].relX = gap + k * (cellW + gap);
                    noGeom[k].relW = Math.max(0.14, cellW);
                }
            }
        }

        return slots;
    }

    function applyMonitorLayout(mode, primaryOverride, extOverride) {
        previewMonitorMode = mode;
        if (!isHyprland) return;
        const mons = monitorsList();
        const physical = [];
        for (let i = 0; i < mons.length; ++i) {
            if (mons[i].name !== "PAITHOSH-VIRTUAL") physical.push(mons[i]);
        }
        const primary = primaryOverride || (physical.length > 0 ? physical[0].name : (mons.length > 0 ? mons[0].name : ""));
        const ext = extOverride || (physical.length > 1 ? physical[1].name : (mons.length > 1 ? mons[1].name : ""));
        if (!primary || !ext || primary === ext) return;
        const rules = {
            "extend-right": [primary + ",preferred,0x0,1", ext + ",preferred,auto-right,1"],
            "extend-left": [primary + ",preferred,0x0,1", ext + ",preferred,auto-left,1"],
            "extend-up": [primary + ",preferred,0x0,1", ext + ",preferred,auto-up,1"],
            "extend-down": [primary + ",preferred,0x0,1", ext + ",preferred,auto-down,1"],
            "mirror": [ext + ",preferred,auto,1,mirror," + primary],
            "ext-only": [primary + ",disable", ext + ",preferred,0x0,1"]
        };
        const list = rules[mode];
        if (list) {
            Quickshell.execDetached(["hyprctl", "--batch", list.map(r => "keyword monitor " + r).join(" ; ")]);
            refreshDelayTimer.restart();
        }
    }

    function applyDisplaySettings(output, mode, scale, transform, posOverride, persist) {
        if (!isHyprland || !output) return;
        const shouldPersist = (persist === undefined) ? true : Boolean(persist);
        let pos = posOverride ? String(posOverride) : "auto";
        if (!posOverride) {
            for (let i = 0; i < monitorDetails.length; ++i) {
                if (monitorDetails[i].name === output) {
                    const m = monitorDetails[i];
                    if (typeof m.x === "number" && typeof m.y === "number") {
                        pos = m.x + "x" + m.y;
                    }
                    break;
                }
            }
        }
        const monitorRule = output + "," + mode + "," + pos + "," + scale + ",transform," + transform;
        Quickshell.execDetached(["hyprctl", "keyword", "monitor", monitorRule]);
        if (shouldPersist && output !== "PAITHOSH-VIRTUAL") {
            Quickshell.execDetached(["python3", root._hyprCfgScript, "apply-display", output, mode, pos, String(scale), String(transform)]);
        }
        refreshDelayTimer.restart();
    }

    Process {
        id: hyprVisualCfgReadProc
        command: ["python3", root._hyprCfgScript, "read-visual"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const cfg = JSON.parse(this.text);
                    if (typeof cfg.animationsEnabled === "boolean") root.animationsEnabled = cfg.animationsEnabled;
                    if (typeof cfg.springStiffness === "number") root.springStiffness = cfg.springStiffness;
                    if (typeof cfg.springDamping === "number") root.springDamping = cfg.springDamping;
                    if (typeof cfg.blurEnabled === "boolean") root.blurEnabled = cfg.blurEnabled;
                    if (typeof cfg.blurSize === "number") root.blurSize = cfg.blurSize;
                    if (typeof cfg.blurPasses === "number") root.blurPasses = cfg.blurPasses;
                    if (typeof cfg.blurVibrancy === "number") root.blurVibrancy = cfg.blurVibrancy;
                    if (typeof cfg.gapsIn === "number") root.gapsIn = cfg.gapsIn;
                    if (typeof cfg.gapsOut === "number") root.gapsOut = cfg.gapsOut;
                    if (typeof cfg.borderSize === "number") root.borderSize = cfg.borderSize;
                    if (typeof cfg.cornerRounding === "number") root.cornerRounding = cfg.cornerRounding;
                    if (typeof cfg.shadowEnabled === "boolean") root.shadowEnabled = cfg.shadowEnabled;
                    if (typeof cfg.inactiveOpacity === "number") root.inactiveOpacity = cfg.inactiveOpacity;
                    if (typeof cfg.layoutName === "string") root.layoutName = cfg.layoutName;
                } catch (e) {}
            }
        }
    }

    property bool _dirtyAppearance: false
    property bool _dirtyAnimations: false
    property bool _dirtyColors: false
    property bool _flushAgain: false
    property var _pendingThemeColors: null

    Timer {
        id: hyprColorEvalTimer
        interval: 50
        repeat: false
        onTriggered: {
            const c = root._pendingThemeColors;
            if (!c) return;
            root._hyprEval(
                'hl.config({ general = { col = { active_border = { colors = { "' + c.border_active_a + '", "' + c.border_active_b + '" }, angle = ' + c.activeBorderAngle + ' }, inactive_border = "' + c.border_inactive + '" } }, misc = { background_color = "' + c.pill_bg + '" } })'
            );
        }
    }

    Timer {
        id: hyprConfigFlushTimer
        interval: 180
        repeat: false
        onTriggered: root._flushHyprConfig()
    }

    Process {
        id: hyprConfigWriter
        onExited: (code) => {
            if (code === 0 && root.isHyprland && root.reduceMotionActive) {
                reduceMotionReapplyTimer.restart();
            }
            if (root._flushAgain) {
                root._flushAgain = false;
                hyprConfigFlushTimer.restart();
            }
        }
    }

    Timer {
        id: reduceMotionReapplyTimer
        interval: 220
        repeat: false
        onTriggered: if (root.reduceMotionActive) root._applyReduceMotionLive()
    }

    function _scheduleHyprWrite(appearanceDirty, animationsDirty) {
        if (appearanceDirty) _dirtyAppearance = true;
        if (animationsDirty) _dirtyAnimations = true;
        hyprConfigFlushTimer.restart();
    }

    function _flushHyprConfig() {
        if (!_dirtyAppearance && !_dirtyAnimations && !_dirtyColors) return;
        if (hyprConfigWriter.running) {
            _flushAgain = true;
            return;
        }
        const payloadJson = JSON.stringify({
            appearance: _dirtyAppearance,
            animations: _dirtyAnimations,
            colors: _dirtyColors,
            themeColors: _pendingThemeColors,
            gapsIn: gapsIn,
            gapsOut: gapsOut,
            borderSize: borderSize,
            layoutName: layoutName,
            cornerRounding: cornerRounding,
            shadowEnabled: shadowEnabled,
            inactiveOpacity: inactiveOpacity,
            blurEnabled: blurEnabled,
            blurSize: blurSize,
            blurPasses: blurPasses,
            blurVibrancy: blurVibrancy,
            animationsEnabled: animationsEnabled,
            springStiffness: springStiffness,
            springDamping: springDamping
        });
        _dirtyAppearance = false;
        _dirtyAnimations = false;
        _dirtyColors = false;
        hyprConfigWriter.command = ["python3", root._hyprCfgScript, "write-visual", payloadJson];
        hyprConfigWriter.running = true;
    }

    function _stripHex(hex) {
        const m = String(hex || "").trim().match(/^#?([0-9a-fA-F]{6})$/);
        return m ? m[1].toLowerCase() : "000000";
    }

    function _byteHex(val) {
        const clamped = Math.max(0, Math.min(255, Math.round(val)));
        const s = clamped.toString(16);
        return s.length < 2 ? "0" + s : s;
    }

    function syncThemeColors(cfg) {
        if (!cfg) return;
        const pill = _stripHex(cfg.pillBg);
        const surf = _stripHex(cfg.surfaceBg);
        const raised = _stripHex(cfg.surfaceRaised);
        const txt = _stripHex(cfg.text);
        const acc = _stripHex(cfg.accent);
        const acc2 = _stripHex(cfg.accent2);
        const bdr = _stripHex(cfg.borderColor || cfg.text);
        const bAlpha = Math.max(0.08, Math.min(0.60, Number(cfg.borderAlpha) || 0.14));
        const bAlphaHex = _byteHex(bAlpha * 255);
        const activeHi = cfg.activeBorderHighlight !== false;
        const gradAcc = Boolean(cfg.accentGradientEnabled) && !root.reduceMotionActive;
        const angle = Math.max(0, Math.min(360, Math.round(Number(cfg.gradientAngle) || 45)));

        _pendingThemeColors = {
            pill_bg: "rgb(" + pill + ")",
            surface_bg: "rgb(" + surf + ")",
            surface_raised: "rgb(" + raised + ")",
            text: "rgb(" + txt + ")",
            text_sub: "rgba(" + txt + "99)",
            text_muted: "rgba(" + txt + "73)",
            border_inactive: "rgba(" + bdr + bAlphaHex + ")",
            border_active_a: activeHi ? ("rgba(" + acc + "ee)") : ("rgba(" + bdr + "44)"),
            border_active_b: activeHi ? (gradAcc ? ("rgba(" + acc2 + "cc)") : ("rgba(" + acc + "55)")) : ("rgba(" + bdr + "24)"),
            activeBorderAngle: angle
        };
        hyprColorEvalTimer.restart();
        _dirtyColors = true;
        _scheduleHyprWrite(true, false);
    }

    property var _evalQueue: []
    function _hyprEval(luaCode) {
        if (!isHyprland) return;
        _evalQueue.push(luaCode);
        Qt.callLater(_flushHyprEval);
    }

    function _flushHyprEval() {
        if (_evalQueue.length === 0) return;
        const batch = _evalQueue.join("; ");
        _evalQueue = [];
        Quickshell.execDetached(["hyprctl", "eval", batch]);
    }

    function _applyReduceMotionLive() {
        if (!isHyprland) return;
        _hyprEval(
            'hl.config({ ' +
                'decoration = { rounding = 10, inactive_opacity = 1.0, shadow = { enabled = false }, blur = { enabled = false } }, ' +
                'animations = { enabled = true } ' +
            '}); ' +
            'hl.animation({ leaf = "border", enabled = false }); ' +
            'hl.animation({ leaf = "shadowangle", enabled = false }); ' +
            'hl.animation({ leaf = "windows", enabled = true, speed = 2.0, bezier = "easeOutQuint", style = "slide" }); ' +
            'hl.animation({ leaf = "windowsIn", enabled = true, speed = 2.0, bezier = "easeOutQuint", style = "slide" }); ' +
            'hl.animation({ leaf = "windowsOut", enabled = true, speed = 1.6, bezier = "quick", style = "slide" }); ' +
            'hl.animation({ leaf = "workspaces", enabled = true, speed = 2.0, bezier = "easeOutQuint", style = "slide" }); ' +
            'hl.animation({ leaf = "workspacesIn", enabled = true, speed = 2.0, bezier = "easeOutQuint", style = "slide" }); ' +
            'hl.animation({ leaf = "workspacesOut", enabled = true, speed = 1.8, bezier = "easeOutQuint", style = "slide" }); ' +
            'hl.animation({ leaf = "layers", enabled = true, speed = 2.0, bezier = "quick", style = "fade" }); ' +
            'hl.animation({ leaf = "layersIn", enabled = true, speed = 2.0, bezier = "quick", style = "fade" }); ' +
            'hl.animation({ leaf = "layersOut", enabled = true, speed = 1.6, bezier = "quick", style = "fade" }); ' +
            'hl.animation({ leaf = "fade", enabled = true, speed = 2.0, bezier = "quick" }); ' +
            'hl.animation({ leaf = "fadeIn", enabled = true, speed = 1.8, bezier = "quick" }); ' +
            'hl.animation({ leaf = "fadeOut", enabled = true, speed = 1.5, bezier = "quick" })'
        );
    }

    function applyReduceMotion(enabled) {
        const next = Boolean(enabled);
        const prev = reduceMotionActive;
        reduceMotionActive = next;
        if (!isHyprland) return;
        if (next) {
            _applyReduceMotionLive();
        } else if (prev) {
            reduceMotionReapplyTimer.stop();
            Quickshell.execDetached(["hyprctl", "reload", "config-only"]);
        }
    }

    function setAnimationsEnabled(enabled) {
        animationsEnabled = Boolean(enabled);
        if (!reduceMotionActive) {
            _hyprEval("hl.config({ animations = { enabled = " + (animationsEnabled ? "true" : "false") + " } })");
        }
        _scheduleHyprWrite(false, true);
    }

    function setSpringCurve(stiffness, damping) {
        springStiffness = Math.max(80, Math.min(600, Math.round(stiffness)));
        springDamping = Math.max(5, Math.min(60, Math.round(damping)));
        if (!reduceMotionActive) {
            _hyprEval('hl.curve("paithoshSpring", { type = "spring", mass = 1, stiffness = ' + springStiffness + ', damping = ' + springDamping + ' })');
        }
        _scheduleHyprWrite(false, true);
    }

    function setBlurConfig(enabled, size, passes, vibrancy) {
        blurEnabled = Boolean(enabled);
        blurSize = Math.max(1, Math.min(24, Math.round(size)));
        blurPasses = Math.max(1, Math.min(6, Math.round(passes)));
        blurVibrancy = Math.max(0.0, Math.min(1.0, Math.round(vibrancy * 100) / 100));

        if (!reduceMotionActive) {
            _hyprEval("hl.config({ decoration = { blur = { enabled = " + (blurEnabled ? "true" : "false") + ", size = " + blurSize + ", passes = " + blurPasses + ", vibrancy = " + blurVibrancy.toFixed(2) + " } } })");
        }
        _scheduleHyprWrite(true, false);
    }

    function setGapsAndBorder(gIn, gOut, bSize) {
        gapsIn = Math.max(0, Math.min(32, Math.round(gIn)));
        gapsOut = Math.max(0, Math.min(48, Math.round(gOut)));
        borderSize = Math.max(0, Math.min(6, Math.round(bSize)));
        _hyprEval("hl.config({ general = { gaps_in = " + gapsIn + ", gaps_out = " + gapsOut + ", border_size = " + borderSize + " } })");
        _scheduleHyprWrite(true, false);
    }

    function setDecoration(rounding, shadows, inactOp) {
        cornerRounding = Math.max(0, Math.min(32, Math.round(rounding)));
        shadowEnabled = Boolean(shadows);
        inactiveOpacity = Math.max(0.5, Math.min(1.0, Math.round(inactOp * 100) / 100));
        if (!reduceMotionActive) {
            _hyprEval("hl.config({ decoration = { rounding = " + cornerRounding + ", inactive_opacity = " + inactiveOpacity.toFixed(2) + ", shadow = { enabled = " + (shadowEnabled ? "true" : "false") + " } } })");
        }
        _scheduleHyprWrite(true, false);
    }

    function setLayout(name) {
        layoutName = (name === "master") ? "master" : "dwindle";
        _hyprEval('hl.config({ general = { layout = "' + layoutName + '" } })');
        _scheduleHyprWrite(true, false);
    }

    readonly property var _themePresets: ({
        oled:     { gaps: [6, 12, 1], deco: [18, true, 0.96], blur: [true, 6, 2, 0.12],  spring: [260, 23] },
        mica:     { gaps: [8, 16, 1], deco: [14, true, 0.92], blur: [true, 12, 3, 0.22], spring: [240, 24] },
        minimal:  { gaps: [4, 8, 1],  deco: [6, false, 1.0],  blur: [false, 4, 1, 0.0],  spring: [420, 30] },
        ocean:    { gaps: [6, 12, 2], deco: [16, true, 0.94], blur: [true, 9, 2, 0.18],  spring: [280, 22] },
        adaptive: { gaps: [6, 12, 1], deco: [16, true, 0.95], blur: [true, 8, 2, 0.16],  spring: [270, 23] }
    })

    function applyThemePreset(key) {
        const p = _themePresets[key];
        if (!p) return;
        setGapsAndBorder(p.gaps[0], p.gaps[1], p.gaps[2]);
        setDecoration(p.deco[0], p.deco[1], p.deco[2]);
        setBlurConfig(p.blur[0], p.blur[1], p.blur[2], p.blur[3]);
        setAnimationsEnabled(true);
        setSpringCurve(p.spring[0], p.spring[1]);
    }
}
