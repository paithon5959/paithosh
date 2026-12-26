pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

Singleton {
    id: root

    readonly property string compositorId: {
        if ((Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") || "") !== "") return "hyprland";
        const forced = (Quickshell.env("PAISHO_COMPOSITOR") || "").trim().toLowerCase();
        if (forced === "hyprland" || forced === "mangowm") return forced;
        const desk = (Quickshell.env("XDG_CURRENT_DESKTOP") || "").toLowerCase();
        if (desk.indexOf("mango") !== -1) return "mangowm";
        if ((Quickshell.env("WAYLAND_DISPLAY") || "") !== "") return "wlroots";
        return "unknown";
    }
    readonly property bool isHyprland: compositorId === "hyprland"
    readonly property bool isMango: compositorId === "mangowm"
    readonly property bool isWlroots: isMango || compositorId === "wlroots"
    readonly property string compositorLabel: isHyprland ? "Hyprland" : (isMango ? "MangoWM" : (isWlroots ? "wlroots" : "Preview"))
    property string compositorVersion: compositorLabel + " (Wayland)"

    readonly property var caps: ({
        workspaces: true,
        windowList: true,
        focusClose: true,
        fullscreen: true,
        displayConfig: true,
        inputConfig: true,
        keybindEditor: true,
        cursorStaticTheme: true,
        portalsFileAndApp: true,
        screenSharePortal: true,
        blatantOptimization: true,
        macroClipboard: true,
        wmReload: true,
        wmConfigSync: true,
        overviewMoveWindow: isHyprland || isMango,
        visualGapsBorders: isHyprland || isMango,
        visualBlur: isHyprland || isMango,
        visualAnimations: isHyprland || isMango,
        tilingLayout: isHyprland || isMango,
        overviewExactGeometry: isHyprland,
        visualSpringCurve: isHyprland,
        cursorMotionBlur: isHyprland,
        cursorAutoContrast: isHyprland,
        penCursorHide: isHyprland,
        dodgeCursor: isHyprland,
        autoHideOnOverlap: isHyprland,
        detachedDragReattach: isHyprland,
        virtualHeadlessMonitor: isHyprland,
        mouseEmulation: isHyprland,
        automationModule: isHyprland,
        hyprDiffSemantic: isHyprland,
        islandDragSuppress: isHyprland,
        superKeyPoll: isHyprland
    })

    signal overviewChanged()
    signal workspaceEvent(string data)
    signal windowEvent(string kind)
    signal superHeldChanged(bool held)
    signal globalShortcutTriggered(string name)
    signal displayConnected(var displayInfo)
    signal displayDisconnected(string outputName)

    readonly property string sessionConfigPath: (Quickshell.env("XDG_CONFIG_HOME") || ((Quickshell.env("HOME") || "/tmp") + "/.config")) + "/paithosh/session.json"
    property string configuredCompositor: isHyprland ? "hyprland" : (isMango ? "mangowm" : "hyprland")
    property var installedCompositors: ({ hyprland: false, mangowm: false })

    // Preview/fallback properties used when running outside a supported compositor
    property int previewWs: 1
    property string previewTitle: ""
    property string previewMonitorMode: "extend-right"
    property var monitorDetails: []
    property string primaryScreenName: ""

    // Visual, Layout, Animations & Blur config state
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
    property string layoutName: "tiling"
    property bool reduceMotionActive: false

    property var _backend: null
    property var _knownScreenNames: ({})
    property bool _screenWatchReady: false
    property var _pendingAddedScreens: []

    Timer {
        id: screenWatchBootTimer
        interval: 1500
        repeat: false
        onTriggered: {
            const screens = Quickshell.screens || [];
            const map = {};
            for (let i = 0; i < screens.length; ++i) {
                if (screens[i] && screens[i].name) map[screens[i].name] = true;
            }
            root._knownScreenNames = map;
            root._screenWatchReady = true;
        }
    }

    Timer {
        id: newDisplayEmitTimer
        interval: 320
        repeat: false
        onTriggered: {
            const pending = root._pendingAddedScreens || [];
            root._pendingAddedScreens = [];
            if (pending.length === 0) return;
            const outName = pending[pending.length - 1];
            const info = root._buildDisplayInfo(outName);
            if (info) root.displayConnected(info);
        }
    }

    Connections {
        target: Quickshell
        function onScreensChanged() {
            root._syncKnownScreens();
        }
    }

    function _syncKnownScreens() {
        const screens = Quickshell.screens || [];
        const current = {};
        const added = [];
        for (let i = 0; i < screens.length; ++i) {
            const s = screens[i];
            if (!s || !s.name) continue;
            current[s.name] = true;
            if (_screenWatchReady && !_knownScreenNames[s.name]) {
                added.push(s.name);
            }
        }
        if (_screenWatchReady) {
            for (const oldName in _knownScreenNames) {
                if (!current[oldName]) displayDisconnected(oldName);
            }
        }
        _knownScreenNames = current;
        if (added.length > 0) {
            _pendingAddedScreens = added;
            refreshMonitorDetails();
            newDisplayEmitTimer.restart();
        }
    }

    function _isVirtualOutput(name) {
        const n = String(name || "").toUpperCase();
        return n === "PAITHOSH-VIRTUAL" || n.indexOf("HEADLESS") === 0 || n.indexOf("VIRTUAL") !== -1;
    }

    function _buildDisplayInfo(outputName) {
        const name = String(outputName || "").trim();
        if (name === "") return null;
        let detail = null;
        const details = monitorDetails || [];
        for (let i = 0; i < details.length; ++i) {
            if (details[i] && details[i].name === name) {
                detail = details[i];
                break;
            }
        }
        let scr = null;
        const screens = Quickshell.screens || [];
        for (let i = 0; i < screens.length; ++i) {
            if (screens[i] && screens[i].name === name) {
                scr = screens[i];
                break;
            }
        }
        const width = (detail && detail.width) || (scr && scr.width) || 1920;
        const height = (detail && detail.height) || (scr && scr.height) || 1080;
        const refreshRate = Math.round((detail && detail.refreshRate) || 60);
        const make = (detail && detail.make) ? String(detail.make).trim() : "";
        const model = (detail && detail.model) ? String(detail.model).trim() : "";
        const serial = (detail && detail.serial) ? String(detail.serial).trim() : "";
        const description = (detail && detail.description) ? String(detail.description).trim() : "";
        const isVirtual = _isVirtualOutput(name);
        const idParts = [make, model, serial].filter(function(p) { return p !== ""; });
        const profileKey = isVirtual ? name : (idParts.length > 0 ? idParts.join(":") : name);
        const modes = (detail && Array.isArray(detail.availableModes)) ? detail.availableModes : [];
        return {
            name: name,
            description: description,
            make: make,
            model: model,
            serial: serial,
            profileKey: profileKey,
            isVirtual: isVirtual,
            width: width,
            height: height,
            refreshRate: refreshRate,
            availableModes: modes
        };
    }

    FileView {
        id: sessionFile
        path: root.sessionConfigPath
        preload: true
        onLoaded: {
            try {
                const raw = text();
                if (raw && raw.trim() !== "") {
                    const obj = JSON.parse(raw);
                    const c = String(obj.compositor || "").trim().toLowerCase();
                    if (c === "hyprland" || c === "mangowm") {
                        root.configuredCompositor = c;
                    }
                }
            } catch (e) {}
        }
    }

    Process {
        id: sessionWriteProc
    }

    function setConfiguredCompositor(id) {
        const clean = String(id || "").trim().toLowerCase();
        if (clean !== "hyprland" && clean !== "mangowm") return;
        configuredCompositor = clean;
        const payload = JSON.stringify({ compositor: clean, version: 1 }, null, 2) + "\n";
        sessionWriteProc.command = [
            "sh", "-c",
            'd=$(dirname "$1"); mkdir -p "$d" && tmp="$1.tmp.$$" && printf "%s" "$2" > "$tmp" && mv -f "$tmp" "$1"',
            "_", sessionConfigPath, payload
        ];
        sessionWriteProc.running = false;
        sessionWriteProc.running = true;
    }

    Process {
        id: probeCompositorsProc
        command: [
            "sh", "-c",
            'h=0; m=0; command -v Hyprland >/dev/null 2>&1 && h=1; command -v mango >/dev/null 2>&1 && m=1; printf "%s,%s\\n" "$h" "$m"'
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = (this.text || "").trim().split(",");
                if (parts.length >= 2) {
                    root.installedCompositors = {
                        hyprland: parts[0] === "1",
                        mangowm: parts[1] === "1"
                    };
                }
            }
        }
    }

    function refreshInstalledCompositors() {
        probeCompositorsProc.running = false;
        probeCompositorsProc.running = true;
    }

    Component.onCompleted: {
        refreshInstalledCompositors();
        screenWatchBootTimer.restart();
        if (compositorId === "unknown") return;
        const backendFile = isHyprland ? "wm/HyprlandBackend.qml" : "wm/WlrootsBackend.qml";
        const comp = Qt.createComponent(backendFile);
        if (comp.status === Component.Ready) {
            _backend = comp.createObject(root, { service: root });
        } else {
            console.warn("[paithosh] Failed to load compositor backend:", backendFile, comp.errorString());
        }
    }

    function refreshMonitorDetails() {
        if (_backend && _backend.refreshMonitorDetails) _backend.refreshMonitorDetails();
    }

    function refreshOverviewData() {
        if (_backend && _backend.refreshOverviewData) _backend.refreshOverviewData();
    }

    function pollSuperKeyDown(cb) {
        if (_backend && _backend.pollSuperKeyDown) _backend.pollSuperKeyDown(cb);
    }

    function primaryScreen() {
        const screens = Quickshell.screens || [];
        if (screens.length === 0) return null;
        if (primaryScreenName !== "") {
            for (let i = 0; i < screens.length; ++i) {
                if (screens[i].name === primaryScreenName) return screens[i];
            }
        }
        for (let i = 0; i < screens.length; ++i) {
            if (screens[i].name !== "PAITHOSH-VIRTUAL") return screens[i];
        }
        return screens[0];
    }

    function resolvedPrimaryName() {
        const scr = primaryScreen();
        if (scr && scr.name) return scr.name;
        const details = monitorDetails || [];
        if (primaryScreenName !== "") {
            for (let i = 0; i < details.length; ++i) {
                if (details[i].name === primaryScreenName) return primaryScreenName;
            }
        }
        for (let i = 0; i < details.length; ++i) {
            if (details[i].name && details[i].name !== "PAITHOSH-VIRTUAL") return details[i].name;
        }
        return details.length > 0 ? (details[0].name || "eDP-1") : "eDP-1";
    }

    function setPrimaryScreen(name) {
        const clean = String(name || "").trim();
        if (clean === primaryScreenName) return;
        primaryScreenName = clean;
        if (clean !== "") {
            Quickshell.execDetached([
                "sh", "-c",
                "command -v xrandr >/dev/null 2>&1 && xrandr --output \"$1\" --primary >/dev/null 2>&1 || true",
                "_", clean
            ]);
        }
        refreshMonitorDetails();
    }

    function focusedScreen() {
        if (_backend && _backend.focusedScreen) return _backend.focusedScreen();
        return primaryScreen();
    }

    function workspaceIdFor(screen) {
        if (_backend && _backend.workspaceIdFor) return _backend.workspaceIdFor(screen);
        return previewWs;
    }

    function workspaceIdsFor(screen) {
        if (_backend && _backend.workspaceIdsFor) return _backend.workspaceIdsFor(screen);
        const n = Math.max(1, previewWs);
        const fallback = [];
        for (let i = 1; i <= n; ++i) fallback.push(i);
        return fallback;
    }

    function isFullscreenFor(screen) {
        if (_backend && _backend.isFullscreenFor && _backend.isFullscreenFor(screen)) return true;
        const tl = ToplevelManager.activeToplevel;
        if (tl && tl.fullscreen) {
            if (!screen || !tl.screens) return true;
            for (let i = 0; i < tl.screens.length; ++i) {
                if (tl.screens[i] === screen) return true;
            }
        }
        return false;
    }

    function setIslandDragSuppressedFor(screenKey, suppressed) {
        if (_backend && _backend.setIslandDragSuppressedFor) _backend.setIslandDragSuppressedFor(screenKey, suppressed);
    }

    function monitorBoundsFor(screen) {
        if (_backend && _backend.monitorBoundsFor) return _backend.monitorBoundsFor(screen);
        return {
            x: 0,
            y: 0,
            width: screen ? (screen.width || 1920) : 1920,
            height: screen ? (screen.height || 1080) : 1080
        };
    }

    function isOverlappedFor(screen, barPosition) {
        if (_backend && _backend.isOverlappedFor) return _backend.isOverlappedFor(screen, barPosition);
        return false;
    }

    function formatWindowName(rawName, fallbackTitle) {
        let name = String(rawName || "").trim();
        if (name === "") return String(fallbackTitle || "");
        if (name.indexOf(".") !== -1) {
            const parts = name.split(".");
            name = parts[parts.length - 1] || name;
        }
        if (name.toLowerCase() === "quickshell") {
            const cleanTitle = String(fallbackTitle || "").replace(/\s*\(Detached\)\s*$/, "").trim();
            if (cleanTitle !== "") return cleanTitle;
        }
        if (name.length > 0 && name === name.toLowerCase()) {
            name = name.charAt(0).toUpperCase() + name.slice(1);
        }
        return name;
    }

    function activeTitleFor(screen) {
        if (previewTitle !== "") return previewTitle;
        if (_backend && _backend.activeTitleFor) return _backend.activeTitleFor(screen);
        const tl = ToplevelManager.activeToplevel;
        if (tl && (tl.appId || tl.title)) return formatWindowName(tl.appId, tl.title);
        return "";
    }

    function monitorsList() {
        if (_backend && _backend.monitorsList) {
            const list = _backend.monitorsList();
            if (list && list.length > 0) return list;
        }
        return [
            { name: "eDP-1", width: 2560, height: 1600, refreshRate: 165, primary: true },
            { name: "HDMI-A-1", width: 1920, height: 1080, refreshRate: 144, primary: false }
        ];
    }

    function switchWorkspace(id) {
        const ws = Math.max(1, Math.min(10, id));
        previewWs = ws;
        if (_backend && _backend.switchWorkspace) _backend.switchWorkspace(ws);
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
            if (_backend && _backend.resolveCaptureSource) {
                const res = _backend.resolveCaptureSource(item);
                if (res) return res;
            }
            if (ToplevelManager.toplevels && ToplevelManager.toplevels.values) {
                const targetCls = String(item.cls || item.windowClass || "").toLowerCase();
                const targetTitle = String(item.title || item.windowTitle || "");
                const tvals = ToplevelManager.toplevels.values;
                for (let i = 0; i < tvals.length; ++i) {
                    const tl = tvals[i];
                    if (!tl) continue;
                    const appId = String(tl.appId || "").toLowerCase();
                    if (targetTitle !== "" && tl.title === targetTitle && (targetCls === "" || appId === targetCls)) return tl;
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

    function toplevelsList() {
        if (_backend && _backend.toplevelsList) return _backend.toplevelsList();
        return [];
    }

    function hasWindowTitle(needle) {
        const n = String(needle || "").trim().toLowerCase();
        if (n === "") return false;
        if (_backend && _backend.hasWindowTitle) return _backend.hasWindowTitle(n);
        return false;
    }

    function focusWindow(address) {
        if (_backend && _backend.focusWindow) _backend.focusWindow(address);
    }

    function focusWindowByApp(appName, desktopEntry, summary) {
        if (_backend && _backend.focusWindowByApp) return _backend.focusWindowByApp(appName, desktopEntry, summary);
        return false;
    }

    function closeWindow(address) {
        if (_backend && _backend.closeWindow) _backend.closeWindow(address);
    }

    function closeAllWindows() {
        if (_backend && _backend.closeAllWindows) _backend.closeAllWindows();
    }

    function closeActiveWindow() {
        if (_backend && _backend.closeActiveWindow) _backend.closeActiveWindow();
        else if (isHyprland) Quickshell.execDetached(["hyprctl", "dispatch", "killactive"]);
        else if (ToplevelManager.activeToplevel && ToplevelManager.activeToplevel.close) ToplevelManager.activeToplevel.close();
    }

    function toggleFloating() {
        if (_backend && _backend.toggleFloating) _backend.toggleFloating();
        else if (isHyprland) Quickshell.execDetached(["hyprctl", "dispatch", "togglefloating"]);
    }

    function togglePin() {
        if (_backend && _backend.togglePin) _backend.togglePin();
        else if (isHyprland) Quickshell.execDetached(["hyprctl", "dispatch", "pin"]);
    }

    function moveWindowToWorkspace(address, wsId, silent) {
        if (!wsId || wsId < 1) return;
        if (_backend && _backend.moveWindowToWorkspace) {
            _backend.moveWindowToWorkspace(address, wsId, silent);
        } else {
            previewWs = wsId;
        }
    }

    function activeWorkspaceWindowCount() {
        if (_backend && _backend.activeWorkspaceWindowCount) return _backend.activeWorkspaceWindowCount();
        return 0;
    }

    function workspaceOverviewModel() {
        const count = isMango ? 9 : 10;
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

        if (!_backend || !_backend.workspaceOverviewModel) {
            slots[0].isFocused = (previewWs === 1);
            slots[0].windows = [
                { address: "0x1", title: "kitty — ~/Projects/paithosh", appClass: "kitty", focused: true, floating: false, relX: 0.02, relY: 0.04, relW: 0.47, relH: 0.92 },
                { address: "0x2", title: "Chromium", appClass: "chromium", focused: false, floating: false, relX: 0.51, relY: 0.04, relW: 0.47, relH: 0.92 }
            ];
            if (slots.length > 1) {
                slots[1].isFocused = (previewWs === 2);
                slots[1].windows = [
                    { address: "0x3", title: "Code — shell.qml", appClass: "code", focused: false, floating: false, relX: 0.02, relY: 0.04, relW: 0.96, relH: 0.92 }
                ];
            }
            return slots;
        }

        _backend.workspaceOverviewModel(slots);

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
        if (_backend && _backend.applyMonitorLayout) _backend.applyMonitorLayout(mode, primaryOverride, extOverride);
    }

    function applyDisplaySettings(output, mode, scale, transform, posOverride, persist) {
        if (_backend && _backend.applyDisplaySettings) _backend.applyDisplaySettings(output, mode, scale, transform, posOverride, persist);
    }

    function applyNewDisplayConfig(output, layoutMode, width, height, refreshRate, persist) {
        const out = String(output || "").trim();
        if (out === "") return;
        const layout = String(layoutMode || "extend-right");
        previewMonitorMode = layout;
        const w = Math.max(640, Math.round(Number(width) || 1920));
        const h = Math.max(480, Math.round(Number(height) || 1080));
        const hz = Math.max(24, Math.round(Number(refreshRate) || 60));
        const modeStr = w + "x" + h + "@" + hz;
        if (_backend && _backend.applyNewDisplayConfig) {
            _backend.applyNewDisplayConfig(out, layout, modeStr, Boolean(persist));
        } else {
            applyDisplaySettings(out, modeStr, 1.0, 0, "", Boolean(persist));
            applyMonitorLayout(layout, "", out);
        }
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

        const pending = {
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
        if (_backend && _backend.syncThemeColors) _backend.syncThemeColors(pending);
    }

    function applyReduceMotion(enabled) {
        const next = Boolean(enabled);
        const prev = reduceMotionActive;
        reduceMotionActive = next;
        if (_backend && _backend.applyReduceMotion) _backend.applyReduceMotion(next, prev);
    }

    function setAnimationsEnabled(enabled) {
        animationsEnabled = Boolean(enabled);
        if (_backend && _backend.setAnimationsEnabled) _backend.setAnimationsEnabled(animationsEnabled);
    }

    function setSpringCurve(stiffness, damping) {
        springStiffness = Math.max(80, Math.min(600, Math.round(stiffness)));
        springDamping = Math.max(5, Math.min(60, Math.round(damping)));
        if (_backend && _backend.setSpringCurve) _backend.setSpringCurve(springStiffness, springDamping);
    }

    function setBlurConfig(enabled, size, passes, vibrancy) {
        blurEnabled = Boolean(enabled);
        blurSize = Math.max(1, Math.min(24, Math.round(size)));
        blurPasses = Math.max(1, Math.min(6, Math.round(passes)));
        blurVibrancy = Math.max(0.0, Math.min(1.0, Math.round(vibrancy * 100) / 100));
        if (_backend && _backend.setBlurConfig) _backend.setBlurConfig(blurEnabled, blurSize, blurPasses, blurVibrancy);
    }

    function setGapsAndBorder(gIn, gOut, bSize) {
        gapsIn = Math.max(0, Math.min(32, Math.round(gIn)));
        gapsOut = Math.max(0, Math.min(48, Math.round(gOut)));
        borderSize = Math.max(0, Math.min(6, Math.round(bSize)));
        if (_backend && _backend.setGapsAndBorder) _backend.setGapsAndBorder(gapsIn, gapsOut, borderSize);
    }

    function setDecoration(rounding, shadows, inactOp) {
        cornerRounding = Math.max(0, Math.min(32, Math.round(rounding)));
        shadowEnabled = Boolean(shadows);
        inactiveOpacity = Math.max(0.5, Math.min(1.0, Math.round(inactOp * 100) / 100));
        if (_backend && _backend.setDecoration) _backend.setDecoration(cornerRounding, shadowEnabled, inactiveOpacity);
    }

    function setLayout(name) {
        layoutName = (name === "floating") ? "floating" : "tiling";
        if (_backend && _backend.setLayout) _backend.setLayout(layoutName);
    }

    readonly property var _themePresets: ({
        oled:        { gaps: [6, 12, 1], deco: [18, true, 0.96], blur: [true, 6, 2, 0.12],  spring: [260, 23] },
        nord:        { gaps: [6, 12, 2], deco: [16, true, 0.94], blur: [true, 9, 2, 0.18],  spring: [280, 22] },
        mica:        { gaps: [8, 16, 1], deco: [14, true, 0.92], blur: [true, 12, 3, 0.22], spring: [240, 24] },
        catppuccin:  { gaps: [6, 12, 2], deco: [16, true, 0.94], blur: [true, 10, 2, 0.18], spring: [280, 22] },
        "mica-dark": { gaps: [4, 8, 1],  deco: [6, false, 1.0],  blur: [false, 4, 1, 0.0],  spring: [420, 30] },
        adaptive:    { gaps: [6, 12, 1], deco: [16, true, 0.95], blur: [true, 8, 2, 0.16],  spring: [270, 23] }
    })

    function applyThemePreset(key) {
        // Map legacy compositorKey aliases still emitted by Theme.qml
        const resolved = key === "ocean" ? "nord" : (key === "minimal" ? "mica-dark" : key);
        const p = _themePresets[resolved];
        if (!p) return;
        setGapsAndBorder(p.gaps[0], p.gaps[1], p.gaps[2]);
        setDecoration(p.deco[0], p.deco[1], p.deco[2]);
        setBlurConfig(p.blur[0], p.blur[1], p.blur[2], p.blur[3]);
        setAnimationsEnabled(true);
        setSpringCurve(p.spring[0], p.spring[1]);
    }

    function reloadCompositor() {
        if (_backend && _backend.reloadCompositor) _backend.reloadCompositor();
    }

    function exitCompositor() {
        if (_backend && _backend.exitCompositor) _backend.exitCompositor();
        else Quickshell.execDetached(["loginctl", "terminate-user", Quickshell.env("USER") || ""]);
    }
}
