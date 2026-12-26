import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

Scope {
    id: backend

    required property var service

    property var _subAdapter: null
    readonly property string _runtimeStatePath: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/paithosh-toplevel-state.json"

    Component.onCompleted: {
        if (service.compositorId === "mangowm") {
            const adapterFile = "MangoAdapter.qml";
            const comp = Qt.createComponent(adapterFile);
            if (comp.status === Component.Ready) {
                _subAdapter = comp.createObject(backend, { service: backend.service });
            } else {
                console.warn("[paithosh] Failed to load wlroots sub-adapter:", adapterFile, comp.errorString());
            }
        }
        refreshMonitorDetails();
        stateWriteTimer.restart();
    }

    Connections {
        target: ToplevelManager
        function onActiveToplevelChanged() {
            service.overviewChanged();
            stateWriteTimer.restart();
        }
    }

    Connections {
        target: ToplevelManager.toplevels ? ToplevelManager.toplevels : null
        function onValuesChanged() {
            service.overviewChanged();
            stateWriteTimer.restart();
        }
    }

    Timer {
        id: stateWriteTimer
        interval: 100
        repeat: false
        onTriggered: backend._writeRuntimeToplevelState()
    }

    Process {
        id: stateWriterProc
    }

    function _writeRuntimeToplevelState() {
        const active = ToplevelManager.activeToplevel;
        const activeAppId = active ? String(active.appId || "") : "";
        const activeTitle = active ? String(active.title || "") : "";
        let anyFs = Boolean(active && active.fullscreen);
        const fsApps = [];
        const tls = (ToplevelManager.toplevels && ToplevelManager.toplevels.values) ? ToplevelManager.toplevels.values : [];
        for (let i = 0; i < tls.length; ++i) {
            const tl = tls[i];
            if (!tl) continue;
            if (tl.fullscreen) {
                anyFs = true;
                if (tl.appId) fsApps.push(String(tl.appId));
            }
        }
        const payload = JSON.stringify({
            compositor: service.compositorId,
            activeAppId: activeAppId,
            activeTitle: activeTitle,
            anyFullscreen: anyFs,
            fullscreenApps: fsApps
        });
        stateWriterProc.command = [
            "sh", "-c",
            'tmp="$1.tmp.$$" && printf "%s" "$2" > "$tmp" && mv -f "$tmp" "$1"',
            "_", _runtimeStatePath, payload
        ];
        stateWriterProc.running = false;
        stateWriterProc.running = true;
    }

    function _wlrTransformToIdx(tr) {
        const s = String(tr || "normal").toLowerCase();
        if (s === "90") return 1;
        if (s === "180") return 2;
        if (s === "270") return 3;
        if (s === "flipped") return 4;
        if (s === "flipped-90") return 5;
        if (s === "flipped-180") return 6;
        if (s === "flipped-270") return 7;
        return 0;
    }

    function _idxToWlrTransform(idx) {
        const map = ["normal", "90", "180", "270", "flipped", "flipped-90", "flipped-180", "flipped-270"];
        const i = Math.max(0, Math.min(7, parseInt(idx, 10) || 0));
        return map[i];
    }

    Process {
        id: wlrMonitorsProc
        command: ["wlr-randr", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(this.text);
                    if (!Array.isArray(parsed)) return;
                    const out = [];
                    for (let i = 0; i < parsed.length; ++i) {
                        const o = parsed[i];
                        if (!o) continue;
                        let curW = 1920, curH = 1080, curHz = 60.0;
                        const modes = [];
                        if (Array.isArray(o.modes)) {
                            for (let j = 0; j < o.modes.length; ++j) {
                                const m = o.modes[j];
                                if (!m) continue;
                                const hz = typeof m.refresh === "number" ? m.refresh : 60.0;
                                modes.push(m.width + "x" + m.height + "@" + hz.toFixed(2) + "Hz");
                                if (m.current) {
                                    curW = m.width;
                                    curH = m.height;
                                    curHz = hz;
                                }
                            }
                        }
                        const pos = o.position || { x: 0, y: 0 };
                        out.push({
                            name: o.name || ("Output-" + (i + 1)),
                            make: String(o.make || ""),
                            model: String(o.model || ""),
                            serial: String(o.serial || ""),
                            description: String(o.description || ""),
                            width: curW,
                            height: curH,
                            refreshRate: Math.round(curHz),
                            x: pos.x || 0,
                            y: pos.y || 0,
                            scale: o.scale || 1.0,
                            transform: backend._wlrTransformToIdx(o.transform),
                            focused: i === 0,
                            availableModes: modes
                        });
                    }
                    service.monitorDetails = out;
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
        wlrMonitorsProc.running = true;
    }

    function refreshOverviewData() {
        refreshMonitorDetails();
        service.overviewChanged();
    }

    function focusedScreen() {
        const active = ToplevelManager.activeToplevel;
        if (active && active.screens && active.screens.length > 0) {
            return active.screens[0];
        }
        return Quickshell.screens.length > 0 ? Quickshell.screens[0] : null;
    }

    function workspaceIdFor(screen) {
        return (_subAdapter && _subAdapter.workspaceIdFor) ? _subAdapter.workspaceIdFor(screen) : service.previewWs;
    }

    function workspaceIdsFor(screen) {
        return (_subAdapter && _subAdapter.workspaceIdsFor) ? _subAdapter.workspaceIdsFor(screen) : [1, 2, 3, 4];
    }

    function isFullscreenFor(screen) {
        const tl = ToplevelManager.activeToplevel;
        if (tl && tl.fullscreen) {
            if (!screen || !tl.screens) return true;
            for (let i = 0; i < tl.screens.length; ++i) {
                if (tl.screens[i] === screen) return true;
            }
        }
        return false;
    }

    function setIslandDragSuppressedFor() {}
    function isOverlappedFor() { return false; }

    function monitorBoundsFor(screen) {
        if (screen) {
            for (let i = 0; i < service.monitorDetails.length; ++i) {
                const m = service.monitorDetails[i];
                if (m.name === screen.name) {
                    return { x: m.x || 0, y: m.y || 0, width: m.width || screen.width || 1920, height: m.height || screen.height || 1080 };
                }
            }
        }
        return {
            x: 0, y: 0,
            width: screen ? (screen.width || 1920) : 1920,
            height: screen ? (screen.height || 1080) : 1080
        };
    }

    function activeTitleFor(_screen) {
        const tl = ToplevelManager.activeToplevel;
        if (tl && (tl.appId || tl.title)) return service.formatWindowName(tl.appId, tl.title);
        return "";
    }

    function monitorsList() {
        const priName = service.resolvedPrimaryName();
        if (service.monitorDetails && service.monitorDetails.length > 0) {
            const out = [];
            for (let i = 0; i < service.monitorDetails.length; ++i) {
                const m = service.monitorDetails[i];
                out.push({
                    name: m.name,
                    width: m.width || 1920,
                    height: m.height || 1080,
                    refreshRate: Math.round(m.refreshRate || 60),
                    primary: priName !== "" ? (m.name === priName) : (i === 0)
                });
            }
            return out;
        }
        if (Quickshell.screens && Quickshell.screens.length > 0) {
            const out = [];
            for (let i = 0; i < Quickshell.screens.length; ++i) {
                const s = Quickshell.screens[i];
                const name = s.name || ("Output-" + (i + 1));
                out.push({
                    name: name,
                    width: s.width || 1920,
                    height: s.height || 1080,
                    refreshRate: 60,
                    primary: priName !== "" ? (name === priName) : (i === 0)
                });
            }
            return out;
        }
        return null;
    }

    function switchWorkspace(id) {
        if (_subAdapter && _subAdapter.switchWorkspace) _subAdapter.switchWorkspace(id);
    }

    function _findToplevel(idOrAddr) {
        const key = String(idOrAddr || "");
        const tls = (ToplevelManager.toplevels && ToplevelManager.toplevels.values) ? ToplevelManager.toplevels.values : [];
        if (key.indexOf("wlr:") === 0) {
            const idx = parseInt(key.slice(4), 10);
            if (!isNaN(idx) && idx >= 0 && idx < tls.length) return tls[idx];
        }
        for (let i = 0; i < tls.length; ++i) {
            const tl = tls[i];
            if (!tl) continue;
            if (String(tl.title || "") === key || String(tl.appId || "") === key) return tl;
        }
        return null;
    }

    function resolveCaptureSource(item) {
        if (!item || item.kind !== "window") return null;
        if (item.wayland) return item.wayland;
        const byId = _findToplevel(item.address || item.windowAddress || item.id || "");
        if (byId) return byId;
        const targetCls = String(item.cls || item.windowClass || "").toLowerCase();
        const targetTitle = String(item.title || item.windowTitle || "");
        const tls = (ToplevelManager.toplevels && ToplevelManager.toplevels.values) ? ToplevelManager.toplevels.values : [];
        for (let i = 0; i < tls.length; ++i) {
            const tl = tls[i];
            if (!tl) continue;
            if (targetTitle !== "" && tl.title === targetTitle) return tl;
            if (targetCls !== "" && String(tl.appId || "").toLowerCase() === targetCls) return tl;
        }
        return null;
    }

    function toplevelsList() {
        const out = [];
        const tls = (ToplevelManager.toplevels && ToplevelManager.toplevels.values) ? ToplevelManager.toplevels.values : [];
        const active = ToplevelManager.activeToplevel;
        for (let i = 0; i < tls.length; ++i) {
            const tl = tls[i];
            if (!tl) continue;
            const appId = String(tl.appId || "");
            out.push({
                address: "wlr:" + i,
                appId: appId,
                appClass: service.formatWindowName(appId, tl.title || "App"),
                title: tl.title ? String(tl.title) : appId,
                pid: 0,
                workspaceId: workspaceIdFor(null),
                activated: tl === active || Boolean(tl.activated),
                fullscreen: Boolean(tl.fullscreen),
                wayland: tl
            });
        }
        return out;
    }

    function hasWindowTitle(needle) {
        if (!needle) return false;
        const tls = (ToplevelManager.toplevels && ToplevelManager.toplevels.values) ? ToplevelManager.toplevels.values : [];
        for (let i = 0; i < tls.length; ++i) {
            if (tls[i] && String(tls[i].title || "").toLowerCase().indexOf(needle) !== -1) return true;
        }
        return false;
    }

    function focusWindow(id) {
        const tl = _findToplevel(id);
        if (tl && tl.activate) tl.activate();
    }

    function focusWindowByApp(appName, desktopEntry, summary) {
        const appLower = String(appName || "").trim().toLowerCase();
        const deskLower = String(desktopEntry || "").trim().toLowerCase();
        const sumLower = String(summary || "").trim().toLowerCase();
        if (appLower === "" && deskLower === "") return false;

        const tls = (ToplevelManager.toplevels && ToplevelManager.toplevels.values) ? ToplevelManager.toplevels.values : [];
        let best = null;
        let bestScore = 0;
        for (let i = 0; i < tls.length; ++i) {
            const tl = tls[i];
            if (!tl) continue;
            const rawClass = String(tl.appId || "").toLowerCase();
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
                best = tl;
            }
        }
        if (best && best.activate) {
            best.activate();
            return true;
        }
        return false;
    }

    function closeWindow(id) {
        const tl = _findToplevel(id);
        if (tl && tl.close) tl.close();
    }

    function closeAllWindows() {
        const tls = (ToplevelManager.toplevels && ToplevelManager.toplevels.values) ? ToplevelManager.toplevels.values : [];
        for (let i = 0; i < tls.length; ++i) {
            if (tls[i] && tls[i].close) tls[i].close();
        }
    }

    property int _pendingMoveWs: 0

    Timer {
        id: moveTagTimer
        interval: 40
        repeat: false
        onTriggered: {
            const ws = backend._pendingMoveWs;
            backend._pendingMoveWs = 0;
            if (ws >= 1 && _subAdapter && _subAdapter.moveWindowToWorkspace) {
                _subAdapter.moveWindowToWorkspace(ws);
            }
        }
    }

    function closeActiveWindow() {
        const tl = ToplevelManager.activeToplevel;
        if (tl && tl.close) tl.close();
        else if (_subAdapter && _subAdapter.closeActiveWindow) _subAdapter.closeActiveWindow();
    }

    function toggleFloating() {
        if (_subAdapter && _subAdapter.toggleFloating) _subAdapter.toggleFloating();
    }

    function togglePin() {
        if (_subAdapter && _subAdapter.togglePin) _subAdapter.togglePin();
    }

    function moveWindowToWorkspace(id, wsId, _silent) {
        if (!service.caps.overviewMoveWindow) return;
        focusWindow(id);
        _pendingMoveWs = wsId;
        moveTagTimer.restart();
    }

    function activeWorkspaceWindowCount() {
        const tls = (ToplevelManager.toplevels && ToplevelManager.toplevels.values) ? ToplevelManager.toplevels.values : [];
        return tls.length;
    }

    function workspaceOverviewModel(slots) {
        if (_subAdapter && _subAdapter.workspacesMeta) {
            const meta = _subAdapter.workspacesMeta();
            for (let i = 0; i < meta.length; ++i) {
                const m = meta[i];
                if (m.id >= 1 && m.id <= slots.length) {
                    slots[m.id - 1].name = m.name;
                    slots[m.id - 1].isFocused = m.isFocused;
                    slots[m.id - 1].monitorName = m.monitorName;
                }
            }
        }
        const curWs = Math.max(1, Math.min(slots.length, workspaceIdFor(null)));
        slots[curWs - 1].isFocused = true;

        const tls = (ToplevelManager.toplevels && ToplevelManager.toplevels.values) ? ToplevelManager.toplevels.values : [];
        const active = ToplevelManager.activeToplevel;
        for (let i = 0; i < tls.length; ++i) {
            const tl = tls[i];
            if (!tl) continue;
            const rawClass = String(tl.appId || "");
            const appName = service.formatWindowName(rawClass, tl.title || "Window");
            slots[curWs - 1].windows.push({
                address: "wlr:" + i,
                title: tl.title ? String(tl.title) : appName,
                appClass: appName,
                focused: tl === active || Boolean(tl.activated),
                floating: false,
                wayland: tl,
                hasGeom: false,
                relX: 0.02, relY: 0.04, relW: 0.96, relH: 0.92
            });
            if (tl.fullscreen) slots[curWs - 1].hasFullscreen = true;
        }
        return slots;
    }

    function applyMonitorLayout(mode, primaryOverride, extOverride) {
        const mons = service.monitorsList();
        const resolvedPri = service.resolvedPrimaryName();
        let primary = primaryOverride || "";
        if (!primary && resolvedPri !== "" && mons.some(m => m.name === resolvedPri)) primary = resolvedPri;
        if (!primary && mons.length > 0) primary = mons[0].name;
        let ext = extOverride || "";
        if (!ext) {
            for (let i = 0; i < mons.length; ++i) {
                if (mons[i].name !== primary) { ext = mons[i].name; break; }
            }
        }
        if (!primary || !ext || primary === ext) return;
        const pDet = service.monitorDetails.find(m => m.name === primary);
        const eDet = service.monitorDetails.find(m => m.name === ext);
        const pw = pDet ? (pDet.width || 1920) : 1920;
        const ph = pDet ? (pDet.height || 1080) : 1080;
        const ew = eDet ? (eDet.width || 1920) : 1920;
        const eh = eDet ? (eDet.height || 1080) : 1080;
        let args = ["wlr-randr"];
        if (mode === "extend-right") args = args.concat(["--output", primary, "--on", "--pos", "0,0", "--output", ext, "--on", "--pos", pw + ",0"]);
        else if (mode === "extend-left") args = args.concat(["--output", ext, "--on", "--pos", "0,0", "--output", primary, "--on", "--pos", ew + ",0"]);
        else if (mode === "extend-down") args = args.concat(["--output", primary, "--on", "--pos", "0,0", "--output", ext, "--on", "--pos", "0," + ph]);
        else if (mode === "extend-up") args = args.concat(["--output", ext, "--on", "--pos", "0,0", "--output", primary, "--on", "--pos", "0," + eh]);
        else if (mode === "mirror") args = args.concat(["--output", primary, "--on", "--pos", "0,0", "--output", ext, "--on", "--pos", "0,0"]);
        else if (mode === "ext-only") args = args.concat(["--output", primary, "--off", "--output", ext, "--on", "--pos", "0,0"]);
        else return;
        Quickshell.execDetached(args);
        refreshDelayTimer.restart();
    }

    function applyNewDisplayConfig(output, layoutMode, modeStr, persist) {
        if (!output) return;
        const primary = service.resolvedPrimaryName();
        const isVirtual = service._isVirtualOutput(output);
        const pDet = service.monitorDetails.find(m => m.name === primary);
        const eDet = service.monitorDetails.find(m => m.name === output);
        const pw = pDet ? (pDet.width || 1920) : 1920;
        const ph = pDet ? (pDet.height || 1080) : 1080;
        const modeMatch = String(modeStr || "").match(/^(\d+)x(\d+)/);
        const ew = modeMatch ? parseInt(modeMatch[1], 10) : (eDet ? (eDet.width || 1920) : 1920);
        const eh = modeMatch ? parseInt(modeMatch[2], 10) : (eDet ? (eDet.height || 1080) : 1080);

        const args = ["wlr-randr"];
        let posForPersist = "auto";
        const useExtArgs = function(pos) {
            args.push("--output", output, "--on");
            if (modeStr && modeStr !== "preferred") args.push("--mode", modeStr);
            args.push("--scale", "1", "--transform", "normal", "--pos", pos);
        };
        if (!primary || primary === output) {
            posForPersist = "0,0";
            useExtArgs("0,0");
        } else if (layoutMode === "extend-left") {
            posForPersist = "0,0";
            useExtArgs("0,0");
            args.push("--output", primary, "--on", "--pos", ew + ",0");
        } else if (layoutMode === "extend-up") {
            posForPersist = "0,0";
            useExtArgs("0,0");
            args.push("--output", primary, "--on", "--pos", "0," + eh);
        } else if (layoutMode === "extend-down") {
            posForPersist = "0," + ph;
            args.push("--output", primary, "--on", "--pos", "0,0");
            useExtArgs("0," + ph);
        } else if (layoutMode === "mirror") {
            posForPersist = "0,0";
            args.push("--output", primary, "--on", "--pos", "0,0");
            useExtArgs("0,0");
        } else if (layoutMode === "ext-only" && !isVirtual) {
            posForPersist = "0,0";
            args.push("--output", primary, "--off");
            useExtArgs("0,0");
        } else {
            posForPersist = pw + ",0";
            args.push("--output", primary, "--on", "--pos", "0,0");
            useExtArgs(pw + ",0");
        }
        Quickshell.execDetached(args);
        if (persist && !isVirtual && layoutMode !== "mirror" && _subAdapter && _subAdapter.persistDisplay) {
            _subAdapter.persistDisplay(output, modeStr, posForPersist, 1, 0);
        }
        refreshDelayTimer.restart();
    }

    function applyDisplaySettings(output, mode, scale, transform, posOverride, persist) {
        if (!output) return;
        const args = ["wlr-randr", "--output", output, "--on"];
        if (mode && mode !== "preferred") args.push("--mode", mode);
        if (scale) args.push("--scale", String(scale));
        args.push("--transform", _idxToWlrTransform(transform));
        if (posOverride && posOverride !== "auto") {
            args.push("--pos", String(posOverride).replace("x", ","));
        }
        Quickshell.execDetached(args);
        if ((persist === undefined || persist) && _subAdapter && _subAdapter.persistDisplay) {
            _subAdapter.persistDisplay(output, mode, posOverride || "auto", scale, transform);
        }
        refreshDelayTimer.restart();
    }

    function syncThemeColors(c) { if (_subAdapter && _subAdapter.syncThemeColors) _subAdapter.syncThemeColors(c); }
    function applyReduceMotion(reduce) { if (_subAdapter && _subAdapter.applyReduceMotion) _subAdapter.applyReduceMotion(reduce); }
    function setAnimationsEnabled() { if (_subAdapter && _subAdapter.setAnimationsEnabled) _subAdapter.setAnimationsEnabled(); }
    function setSpringCurve() {}
    function setBlurConfig() { if (_subAdapter && _subAdapter.setBlurConfig) _subAdapter.setBlurConfig(); }
    function setGapsAndBorder() { if (_subAdapter && _subAdapter.setGapsAndBorder) _subAdapter.setGapsAndBorder(); }
    function setDecoration() { if (_subAdapter && _subAdapter.setDecoration) _subAdapter.setDecoration(); }
    function setLayout() { if (_subAdapter && _subAdapter.setLayout) _subAdapter.setLayout(); }

    function reloadCompositor() {
        if (_subAdapter && _subAdapter.reloadCompositor) _subAdapter.reloadCompositor();
    }

    function exitCompositor() {
        if (_subAdapter && _subAdapter.exitCompositor) _subAdapter.exitCompositor();
        else Quickshell.execDetached(["loginctl", "terminate-user", Quickshell.env("USER") || ""]);
    }
}
