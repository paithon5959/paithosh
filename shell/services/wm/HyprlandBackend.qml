import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

Scope {
    id: backend

    required property var service

    readonly property string _hyprCfgScript: Quickshell.shellDir + "/scripts/paithosh-hypr-cfg.py"

    property bool _dirtyAppearance: false
    property bool _dirtyAnimations: false
    property bool _dirtyColors: false
    property bool _dirtyRules: false
    property bool _reloadAfterWrite: false
    property bool _flushAgain: false
    property var _pendingThemeColors: null
    property var _islandDragSuppressors: ({})
    property bool _islandDragSuppressed: false
    property var _evalQueue: []

    Component.onCompleted: {
        hyprVisualCfgReadProc.running = true;
        hyprVersionProc.running = true;
        refreshMonitorDetails();
        refreshOverviewData();
    }

    Component.onDestruction: {
        if (_islandDragSuppressed) {
            _islandDragSuppressed = false;
            _islandDragSuppressors = ({});
            Quickshell.execDetached(["hyprctl", "eval", "hl.bind(\"SUPER + mouse:272\", hl.dsp.window.drag(), { mouse = true }); hl.bind(\"SUPER + mouse:273\", hl.dsp.window.resize(), { mouse = true })"]);
        }
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (!event) return;
            const n = event.name;
            if (n === "workspacev2" || n === "openwindow" || n === "closewindow" || n === "activewindow"
                || n === "fullscreen" || n === "movewindow" || n === "changefloatingmode"
                || n === "togglegroup" || n === "moveintogroup" || n === "moveoutofgroup" || n === "activespecial") {
                service.windowEvent(n);
                service.overviewChanged();
            }
            if (n === "workspacev2") {
                service.workspaceEvent(event.data || "");
            }
            if (n === "monitoradded" || n === "monitoraddedv2" || n === "monitorremoved") {
                refreshDelayTimer.restart();
            }
        }
    }

    Connections {
        target: Hyprland.toplevels ? Hyprland.toplevels : null
        function onValuesChanged() {
            service.overviewChanged();
        }
    }

    GlobalShortcut {
        name: "paithosh-search"
        description: "Toggle Paithosh Global Search"
        onPressed: service.globalShortcutTriggered("search")
    }
    GlobalShortcut {
        name: "paithosh-launcher"
        description: "Toggle Paithosh App Launcher"
        onPressed: service.globalShortcutTriggered("launcher")
    }
    GlobalShortcut {
        name: "paithosh-dashboard"
        description: "Toggle Paithosh Control Center"
        onPressed: service.globalShortcutTriggered("dashboard")
    }
    GlobalShortcut {
        name: "paithosh-overview"
        description: "Toggle Paithosh Workspace Overview"
        onPressed: service.globalShortcutTriggered("overview")
    }

    Process {
        id: hyprVersionProc
        command: ["sh", "-c", "hyprctl version 2>/dev/null | head -n1 | sed 's/Hyprland \\([^, ]*\\).*/Hyprland \\1/'"]
        stdout: StdioCollector {
            onStreamFinished: {
                const v = (this.text || "").trim();
                if (v !== "") service.compositorVersion = v + " (Wayland)";
            }
        }
    }

    Process {
        id: hyprMonitorsProc
        command: ["hyprctl", "monitors", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(this.text);
                    if (Array.isArray(parsed)) service.monitorDetails = parsed;
                } catch (e) {}
            }
        }
    }

    Timer {
        id: refreshDelayTimer
        interval: 400
        repeat: false
        onTriggered: backend.refreshMonitorDetails()
    }

    function refreshMonitorDetails() {
        hyprMonitorsProc.running = true;
    }

    function refreshOverviewData() {
        if (Hyprland.refreshToplevels) Hyprland.refreshToplevels();
        if (Hyprland.refreshWorkspaces) Hyprland.refreshWorkspaces();
        if (Hyprland.refreshMonitors) Hyprland.refreshMonitors();
    }

    function pollSuperKeyDown(cb) {
        if (superHeldSyncProc.running) return;
        superHeldSyncProc._cb = cb || null;
        superHeldSyncProc.running = true;
    }

    Process {
        id: superHeldSyncProc
        property var _cb: null
        command: ["hyprctl", "repl", "return tostring(hl.is_key_down(\"Super_L\") or hl.is_key_down(\"Super_R\"))"]
        stdout: StdioCollector {
            onStreamFinished: {
                const isDown = (this.text || "").trim() !== "false";
                if (typeof superHeldSyncProc._cb === "function") {
                    superHeldSyncProc._cb(isDown);
                }
                if (!isDown) service.superHeldChanged(false);
            }
        }
    }

    function focusedScreen() {
        if (Hyprland.focusedMonitor) {
            const monName = Hyprland.focusedMonitor.name;
            for (let i = 0; i < Quickshell.screens.length; ++i) {
                if (Quickshell.screens[i].name === monName) return Quickshell.screens[i];
            }
        }
        return service.primaryScreen();
    }

    function workspaceIdFor(screen) {
        if (screen) {
            const mon = Hyprland.monitorFor(screen);
            if (mon && mon.activeWorkspace) return mon.activeWorkspace.id;
        }
        return service.previewWs;
    }

    function workspaceIdsFor(screen) {
        const cur = workspaceIdFor(screen);
        if (Hyprland.workspaces && Hyprland.workspaces.values) {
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
        if (screen) {
            const mon = Hyprland.monitorFor(screen);
            if (mon && mon.activeWorkspace && mon.activeWorkspace.hasFullscreen) return true;
        }
        return false;
    }

    function setIslandDragSuppressedFor(screenKey, suppressed) {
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

    function monitorBoundsFor(screen) {
        if (screen) {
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
        if (!screen) return false;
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
        return false;
    }

    function activeTitleFor(screen) {
        const ht = Hyprland.activeToplevel;
        const mon = screen ? Hyprland.monitorFor(screen) : Hyprland.focusedMonitor;
        if (ht && ht.title && mon && mon.activeWorkspace && ht.workspace
            && ht.workspace.id === mon.activeWorkspace.id
            && (!screen || !Hyprland.focusedMonitor || Hyprland.focusedMonitor.name === screen.name)) {
            const rawClass = (ht.lastIpcObject && ht.lastIpcObject.class)
                || (ht.wayland && ht.wayland.appId)
                || "";
            return service.formatWindowName(rawClass, ht.title);
        }
        return "";
    }

    function monitorsList() {
        if (Hyprland.monitors && Hyprland.monitors.values && Hyprland.monitors.values.length > 0) {
            const out = [];
            const vals = Hyprland.monitors.values;
            const priName = service.resolvedPrimaryName();
            for (let i = 0; i < vals.length; ++i) {
                const m = vals[i];
                const name = m.name || ("Monitor " + (i + 1));
                out.push({
                    name: name,
                    width: m.width || 1920,
                    height: m.height || 1080,
                    refreshRate: Math.round(m.refreshRate || 60),
                    primary: priName !== "" ? (name === priName) : (i === 0)
                });
            }
            return out;
        }
        return null;
    }

    function switchWorkspace(id) {
        const ws = Math.max(1, Math.min(10, id));
        service.previewWs = ws;
        Hyprland.dispatch("hl.dsp.focus({ workspace = " + ws + " })");
    }

    function _normAddr(address) {
        const safe = String(address || "").replace(/[^0-9a-fA-Fx]/g, "");
        if (safe === "") return "";
        return safe.indexOf("0x") === 0 ? safe : ("0x" + safe);
    }

    function resolveCaptureSource(item) {
        if (!item || item.kind !== "window") return null;
        const targetAddr = _normAddr(item.address || item.windowAddress || item.id || "").toLowerCase();
        const targetCls = String(item.cls || item.windowClass || "").toLowerCase();
        const targetTitle = String(item.title || item.windowTitle || "");

        if (Hyprland.toplevels && Hyprland.toplevels.values) {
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
                    if (tl.title === targetTitle && (targetCls === "" || c === targetCls)) return tl.wayland;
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
        return null;
    }

    function toplevelsList() {
        const out = [];
        if (!Hyprland.toplevels || !Hyprland.toplevels.values) return out;
        const tls = Hyprland.toplevels.values;
        for (let i = 0; i < tls.length; ++i) {
            const tl = tls[i];
            if (!tl) continue;
            const ipc = tl.lastIpcObject || {};
            const addr = tl.address ? String(tl.address) : (ipc.address ? String(ipc.address) : "");
            const rawClass = String(ipc.class || ipc.initialClass || (tl.wayland && tl.wayland.appId) || "");
            out.push({
                address: addr,
                appId: rawClass,
                appClass: service.formatWindowName(rawClass, tl.title || "App"),
                title: tl.title ? String(tl.title) : rawClass,
                pid: ipc.pid || 0,
                workspaceId: tl.workspace ? tl.workspace.id : 0,
                activated: Boolean(tl.activated),
                fullscreen: Boolean(ipc.fullscreen) || Boolean(tl.wayland && tl.wayland.fullscreen),
                wayland: tl.wayland || null
            });
        }
        return out;
    }

    function hasWindowTitle(needle) {
        if (!needle || !Hyprland.toplevels || !Hyprland.toplevels.values) return false;
        const tls = Hyprland.toplevels.values;
        for (let i = 0; i < tls.length; ++i) {
            const tl = tls[i];
            if (!tl) continue;
            if (String(tl.title || "").toLowerCase().indexOf(needle) !== -1) return true;
        }
        return false;
    }

    function focusWindow(address) {
        const normAddr = _normAddr(address);
        if (normAddr !== "") Hyprland.dispatch("hl.dsp.focus({ window = 'address:" + normAddr + "' })");
    }

    function focusWindowByApp(appName, desktopEntry, summary) {
        if (!Hyprland.toplevels || !Hyprland.toplevels.values) return false;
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
            const fmtName = service.formatWindowName(rawClass, tl.title || "").toLowerCase();
            const title = String(tl.title || "").toLowerCase();

            let score = 0;
            if (deskLower !== "" && (rawClass === deskLower || fmtName === deskLower)) score = 100;
            else if (appLower !== "" && (rawClass === appLower || fmtName === appLower)) score = 90;
            else if (deskLower !== "" && (rawClass.indexOf(deskLower) !== -1 || deskLower.indexOf(rawClass) !== -1)) score = 70;
            else if (appLower !== "" && rawClass !== "" && (rawClass.indexOf(appLower) !== -1 || appLower.indexOf(rawClass) !== -1)) score = 60;
            else if (appLower !== "" && title.indexOf(appLower) !== -1) score = 40;
            else if (sumLower !== "" && title.indexOf(sumLower) !== -1) score = 20;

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
        const normAddr = _normAddr(address);
        if (normAddr !== "") Hyprland.dispatch("hl.dsp.window.close({ window = 'address:" + normAddr + "' })");
    }

    function closeAllWindows() {
        Quickshell.execDetached([
            "sh", "-c",
            "batch=$(hyprctl clients 2>/dev/null | awk '/^Window / {printf \"dispatch closewindow address:0x%s;\", $2}'); "
                + "if [ -n \"$batch\" ]; then hyprctl --batch \"$batch\" >/dev/null 2>&1; fi"
        ]);
    }

    function moveWindowToWorkspace(address, wsId, silent) {
        if (!wsId || wsId < 1) return;
        const normAddr = _normAddr(address);
        if (normAddr === "") return;
        const isSilent = (silent === undefined) ? true : Boolean(silent);
        Hyprland.dispatch("hl.dsp.window.move({ workspace = " + wsId + ", window = 'address:" + normAddr + "', silent = " + (isSilent ? "true" : "false") + " })");
    }

    function activeWorkspaceWindowCount() {
        const mon = Hyprland.focusedMonitor;
        if (!mon || !mon.activeWorkspace || !Hyprland.toplevels || !Hyprland.toplevels.values) return 0;
        const wsId = mon.activeWorkspace.id;
        let cnt = 0;
        const tls = Hyprland.toplevels.values;
        for (let i = 0; i < tls.length; ++i) {
            if (tls[i] && tls[i].workspace && tls[i].workspace.id === wsId) cnt++;
        }
        return cnt;
    }

    function workspaceOverviewModel(slots) {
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
                if (!ws || ws.id < 1 || ws.id > slots.length) continue;
                const slot = slots[ws.id - 1];
                slot.name = ws.name ? String(ws.name) : String(ws.id);
                slot.isFocused = (ws.id === focusedWsId) || Boolean(ws.focused);
                slot.hasFullscreen = Boolean(ws.hasFullscreen);
                slot.monitorName = ws.monitor ? String(ws.monitor.name || "") : "";
            }
        }
        if (focusedWsId >= 1 && focusedWsId <= slots.length) {
            slots[focusedWsId - 1].isFocused = true;
        }

        if (Hyprland.toplevels && Hyprland.toplevels.values) {
            const tls = Hyprland.toplevels.values;
            for (let i = 0; i < tls.length; ++i) {
                const tl = tls[i];
                if (!tl || !tl.workspace) continue;
                const wsId = tl.workspace.id;
                if (wsId < 1 || wsId > slots.length) continue;

                const ipc = tl.lastIpcObject || {};
                const rawClass = ipc.class || (tl.wayland && tl.wayland.appId) || "";
                const appName = service.formatWindowName(rawClass, tl.title || "Window");
                const addr = tl.address ? String(tl.address) : (ipc.address ? String(ipc.address) : "");
                const monName = (tl.monitor && tl.monitor.name) ? tl.monitor.name : slots[wsId - 1].monitorName;
                const monRect = monByName[monName] || { x: 0, y: 0, w: 1920, h: 1080 };

                let relX = 0.02, relY = 0.04, relW = 0.96, relH = 0.92, hasGeom = false;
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
                    relX: relX, relY: relY, relW: relW, relH: relH
                });
            }
        }
        return slots;
    }

    function _luaMonitor(spec) {
        const fields = ["output = " + JSON.stringify(String(spec.output || ""))];
        if (spec.disabled) {
            fields.push("disabled = true");
        } else {
            fields.push("disabled = false");
            if (spec.mode) fields.push("mode = " + JSON.stringify(String(spec.mode)));
            if (spec.position) fields.push("position = " + JSON.stringify(String(spec.position)));
            if (spec.scale !== undefined) fields.push("scale = " + Number(spec.scale));
            if (spec.transform !== undefined) fields.push("transform = " + Math.round(Number(spec.transform)));
            fields.push("mirror = " + JSON.stringify(spec.mirror ? String(spec.mirror) : ""));
        }
        return "hl.monitor({ " + fields.join(", ") + " })";
    }

    function applyMonitorLayout(mode, primaryOverride, extOverride) {
        const mons = service.monitorsList();
        const physical = [];
        for (let i = 0; i < mons.length; ++i) {
            if (mons[i].name !== "PAITHOSH-VIRTUAL") physical.push(mons[i]);
        }
        const pool = physical.length > 0 ? physical : mons;
        const resolvedPri = service.resolvedPrimaryName();
        let primary = primaryOverride || "";
        if (!primary && resolvedPri !== "" && pool.some(m => m.name === resolvedPri)) primary = resolvedPri;
        if (!primary && pool.length > 0) primary = pool[0].name;
        let ext = extOverride || "";
        if (!ext) {
            for (let i = 0; i < pool.length; ++i) {
                if (pool[i].name !== primary) { ext = pool[i].name; break; }
            }
        }
        if (!primary || !ext || primary === ext) return;
        const rules = {
            "extend-right": [
                _luaMonitor({ output: primary, mode: "preferred", position: "0x0", scale: 1 }),
                _luaMonitor({ output: ext, mode: "preferred", position: "auto-right", scale: 1 })
            ],
            "extend-left": [
                _luaMonitor({ output: primary, mode: "preferred", position: "0x0", scale: 1 }),
                _luaMonitor({ output: ext, mode: "preferred", position: "auto-left", scale: 1 })
            ],
            "extend-up": [
                _luaMonitor({ output: primary, mode: "preferred", position: "0x0", scale: 1 }),
                _luaMonitor({ output: ext, mode: "preferred", position: "auto-up", scale: 1 })
            ],
            "extend-down": [
                _luaMonitor({ output: primary, mode: "preferred", position: "0x0", scale: 1 }),
                _luaMonitor({ output: ext, mode: "preferred", position: "auto-down", scale: 1 })
            ],
            "mirror": [
                _luaMonitor({ output: ext, mode: "preferred", position: "auto", scale: 1, mirror: primary })
            ],
            "ext-only": [
                _luaMonitor({ output: primary, disabled: true }),
                _luaMonitor({ output: ext, mode: "preferred", position: "0x0", scale: 1 })
            ]
        };
        const list = rules[mode];
        if (list) {
            _hyprEval(list.join("; "));
            refreshDelayTimer.restart();
        }
    }

    function applyDisplaySettings(output, mode, scale, transform, posOverride, persist) {
        if (!output) return;
        const shouldPersist = (persist === undefined) ? true : Boolean(persist);
        let pos = posOverride ? String(posOverride) : "auto";
        if (!posOverride) {
            for (let i = 0; i < service.monitorDetails.length; ++i) {
                if (service.monitorDetails[i].name === output) {
                    const m = service.monitorDetails[i];
                    if (typeof m.x === "number" && typeof m.y === "number") pos = m.x + "x" + m.y;
                    break;
                }
            }
        }
        _hyprEval(_luaMonitor({ output: output, mode: mode, position: pos, scale: scale, transform: transform }));
        if (shouldPersist && output !== "PAITHOSH-VIRTUAL") {
            Quickshell.execDetached(["python3", _hyprCfgScript, "apply-display", output, mode, pos, String(scale), String(transform)]);
        }
        refreshDelayTimer.restart();
    }

    function applyNewDisplayConfig(output, layoutMode, modeStr, persist) {
        if (!output) return;
        const primary = service.resolvedPrimaryName();
        const isVirtual = service._isVirtualOutput(output);
        let rules = [];
        let posForPersist = "auto";
        if (layoutMode === "mirror" && primary !== "" && primary !== output) {
            rules = [_luaMonitor({ output: output, mode: modeStr, position: "auto", scale: 1, mirror: primary })];
        } else if (layoutMode === "extend-left") {
            posForPersist = "auto-left";
            rules = [_luaMonitor({ output: output, mode: modeStr, position: "auto-left", scale: 1 })];
        } else if (layoutMode === "ext-only" && !isVirtual && primary !== "" && primary !== output) {
            posForPersist = "0x0";
            rules = [
                _luaMonitor({ output: primary, disabled: true }),
                _luaMonitor({ output: output, mode: modeStr, position: "0x0", scale: 1 })
            ];
        } else {
            posForPersist = "auto-right";
            rules = [_luaMonitor({ output: output, mode: modeStr, position: "auto-right", scale: 1 })];
        }
        _hyprEval(rules.join("; "));
        if (persist && !isVirtual && layoutMode !== "mirror") {
            Quickshell.execDetached(["python3", _hyprCfgScript, "apply-display", output, modeStr, posForPersist, "1", "0"]);
        }
        refreshDelayTimer.restart();
    }

    Process {
        id: hyprVisualCfgReadProc
        command: ["python3", backend._hyprCfgScript, "read-visual"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const cfg = JSON.parse(this.text);
                    if (typeof cfg.animationsEnabled === "boolean") service.animationsEnabled = cfg.animationsEnabled;
                    if (typeof cfg.springStiffness === "number") service.springStiffness = cfg.springStiffness;
                    if (typeof cfg.springDamping === "number") service.springDamping = cfg.springDamping;
                    if (typeof cfg.blurEnabled === "boolean") service.blurEnabled = cfg.blurEnabled;
                    if (typeof cfg.blurSize === "number") service.blurSize = cfg.blurSize;
                    if (typeof cfg.blurPasses === "number") service.blurPasses = cfg.blurPasses;
                    if (typeof cfg.blurVibrancy === "number") service.blurVibrancy = cfg.blurVibrancy;
                    if (typeof cfg.gapsIn === "number") service.gapsIn = cfg.gapsIn;
                    if (typeof cfg.gapsOut === "number") service.gapsOut = cfg.gapsOut;
                    if (typeof cfg.borderSize === "number") service.borderSize = cfg.borderSize;
                    if (typeof cfg.cornerRounding === "number") service.cornerRounding = cfg.cornerRounding;
                    if (typeof cfg.shadowEnabled === "boolean") service.shadowEnabled = cfg.shadowEnabled;
                    if (typeof cfg.inactiveOpacity === "number") service.inactiveOpacity = cfg.inactiveOpacity;
                    if (typeof cfg.layoutName === "string") service.layoutName = (cfg.layoutName === "floating") ? "floating" : "tiling";
                } catch (e) {}
            }
        }
    }

    Timer {
        id: hyprColorEvalTimer
        interval: 50
        repeat: false
        onTriggered: {
            const c = backend._pendingThemeColors;
            if (!c) return;
            backend._hyprEval(
                'hl.config({ general = { col = { active_border = { colors = { "' + c.border_active_a + '", "' + c.border_active_b + '" }, angle = ' + c.activeBorderAngle + ' }, inactive_border = "' + c.border_inactive + '" } }, misc = { background_color = "' + c.pill_bg + '" } })'
            );
        }
    }

    Timer {
        id: hyprConfigFlushTimer
        interval: 180
        repeat: false
        onTriggered: backend._flushHyprConfig()
    }

    Process {
        id: hyprConfigWriter
        onExited: (code) => {
            const shouldReload = backend._reloadAfterWrite;
            backend._reloadAfterWrite = false;
            if (code === 0 && shouldReload) {
                Quickshell.execDetached(["hyprctl", "reload", "config-only"]);
            }
            if (code === 0 && service.reduceMotionActive) {
                reduceMotionReapplyTimer.restart();
            }
            if (backend._flushAgain) {
                backend._flushAgain = false;
                hyprConfigFlushTimer.restart();
            }
        }
    }

    Timer {
        id: reduceMotionReapplyTimer
        interval: 220
        repeat: false
        onTriggered: if (service.reduceMotionActive) backend._applyReduceMotionLive()
    }

    function _scheduleHyprWrite(appearanceDirty, animationsDirty) {
        if (appearanceDirty) _dirtyAppearance = true;
        if (animationsDirty) _dirtyAnimations = true;
        hyprConfigFlushTimer.restart();
    }

    function _flushHyprConfig() {
        if (!_dirtyAppearance && !_dirtyAnimations && !_dirtyColors && !_dirtyRules) return;
        if (hyprConfigWriter.running) {
            _flushAgain = true;
            return;
        }
        const payloadJson = JSON.stringify({
            appearance: _dirtyAppearance,
            animations: _dirtyAnimations,
            colors: _dirtyColors,
            rules: _dirtyRules,
            themeColors: _pendingThemeColors,
            gapsIn: service.gapsIn,
            gapsOut: service.gapsOut,
            borderSize: service.borderSize,
            layoutName: service.layoutName,
            cornerRounding: service.cornerRounding,
            shadowEnabled: service.shadowEnabled,
            inactiveOpacity: service.inactiveOpacity,
            blurEnabled: service.blurEnabled,
            blurSize: service.blurSize,
            blurPasses: service.blurPasses,
            blurVibrancy: service.blurVibrancy,
            animationsEnabled: service.animationsEnabled,
            springStiffness: service.springStiffness,
            springDamping: service.springDamping
        });
        _dirtyAppearance = false;
        _dirtyAnimations = false;
        _dirtyColors = false;
        _dirtyRules = false;
        hyprConfigWriter.command = ["python3", _hyprCfgScript, "write-visual", payloadJson];
        hyprConfigWriter.running = true;
    }

    function syncThemeColors(c) {
        _pendingThemeColors = c;
        hyprColorEvalTimer.restart();
        _dirtyColors = true;
        _scheduleHyprWrite(true, false);
    }

    function _hyprEval(luaCode) {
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

    function applyReduceMotion(next, prev) {
        if (next) {
            _applyReduceMotionLive();
        } else if (prev) {
            reduceMotionReapplyTimer.stop();
            Quickshell.execDetached(["hyprctl", "reload", "config-only"]);
        }
    }

    function setAnimationsEnabled(enabled) {
        if (!service.reduceMotionActive) {
            _hyprEval("hl.config({ animations = { enabled = " + (enabled ? "true" : "false") + " } })");
        }
        _scheduleHyprWrite(false, true);
    }

    function setSpringCurve(stiffness, damping) {
        if (!service.reduceMotionActive) {
            _hyprEval('hl.curve("paithoshSpring", { type = "spring", mass = 1, stiffness = ' + stiffness + ', damping = ' + damping + ' })');
        }
        _scheduleHyprWrite(false, true);
    }

    function setBlurConfig(enabled, size, passes, vibrancy) {
        if (!service.reduceMotionActive) {
            _hyprEval("hl.config({ decoration = { blur = { enabled = " + (enabled ? "true" : "false") + ", size = " + size + ", passes = " + passes + ", vibrancy = " + vibrancy.toFixed(2) + " } } })");
        }
        _scheduleHyprWrite(true, false);
    }

    function setGapsAndBorder(gIn, gOut, bSize) {
        _hyprEval("hl.config({ general = { gaps_in = " + gIn + ", gaps_out = " + gOut + ", border_size = " + bSize + " } })");
        _scheduleHyprWrite(true, false);
    }

    function setDecoration(rounding, shadows, inactOp) {
        if (!service.reduceMotionActive) {
            _hyprEval("hl.config({ decoration = { rounding = " + rounding + ", inactive_opacity = " + inactOp.toFixed(2) + ", shadow = { enabled = " + (shadows ? "true" : "false") + " } } })");
        }
        _scheduleHyprWrite(true, false);
    }

    function setLayout(name) {
        // Keep Hyprland's tiling engine on dwindle; spawn mode is controlled via rules.lua
        _dirtyRules = true;
        _reloadAfterWrite = true;
        _scheduleHyprWrite(true, false);
    }

    function reloadCompositor() {
        Quickshell.execDetached(["hyprctl", "reload"]);
    }

    function exitCompositor() {
        Quickshell.execDetached(["sh", "-c", "command -v hyprshutdown >/dev/null 2>&1 && hyprshutdown || hyprctl dispatch exit || loginctl terminate-user \"$USER\""]);
    }
}
