import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import ".."
import "../services"
import "common"
import "ui" as UI

Item {
    id: root
    implicitWidth: 860
    implicitHeight: 540

    property var shellState: null
    property string currentPage: ""
    property bool _cursorPagePrimed: false
    property string pendingHyprMode: ""
    property bool forceUpdateConfirmOpen: false
    property bool _bypassTabletUnsavedGuard: false
    property string _requestedInputTab: ""
    property string searchQuery: ""
    readonly property string activeSearchQuery: searchQuery.trim()
    property bool systemOpen: true
    property bool networkOpen: false
    property bool personalizationOpen: false

    Keys.onPressed: (event) => {
        if (!forceUpdateConfirmOpen && pendingHyprMode === "")
            settingsSidebar.searchField.inputItem.handleTypeToSearch(event);
    }

    // Display (live applied state)
    property string selectedDisplayKey: ""
    property string activeMonitorName: "eDP-1"
    property string displayScale: "100%"
    property string displayRes: "1920 × 1080"
    property string displayRefreshRate: "60 Hz"
    property string displayOrient: "Landscape"

    // Display (staged draft state for preview before Apply)
    property string draftDisplayScale: "100%"
    property string draftDisplayRes: "1920 × 1080"
    property string draftDisplayRefreshRate: "60 Hz"
    property string draftDisplayOrient: "Landscape"
    readonly property bool hasPendingDisplayChanges:
        draftDisplayScale !== displayScale ||
        draftDisplayRes !== displayRes ||
        draftDisplayRefreshRate !== displayRefreshRate ||
        draftDisplayOrient !== displayOrient

    property var displayResOptions: ["1920 × 1080"]
    property var displayRefreshOptions: ["60 Hz"]
    property var displayScaleOptions: ["100%", "125% (Recommended)", "150%", "160%", "200%"]
    property var displayRatesByRes: ({})
    property var displayModeMap: ({})
    property int maxDisplayWidth: 1920
    property int maxDisplayHeight: 1080
    property string maxDisplayRes: "1920 × 1080"

    function isPresetActive(name) {
        if (Theme.wallpaperColorEnabled) return false;
        const meta = Theme.presetMeta(name);
        return Theme.activePreset === name
            && !Theme.customAccentActive
            && !Theme.customAccent2Active
            && !Theme.customPaletteActive
            && Boolean(meta && meta.shellGradient) === Theme.shellGradientEnabled
            && Boolean(meta && meta.surfaceGradient) === Theme.surfaceGradientEnabled
            && Boolean(meta && meta.accentGradient) === Theme.accentGradientEnabled
            && (!root.shellState || root.shellState.activeProfile === "");
    }

    function selectThemePreset(name) {
        if (Theme.wallpaperColorEnabled) return;
        if (root.shellState) root.shellState.selectPreset(name);
        else Theme.applyPreset(name);
    }

    function markAppearanceChanged() {
        if (root.shellState) root.shellState.markAppearanceCustomized();
    }

    function loadStudioSlot(slot) {
        const target = slot || root.colorStudioSlot || "accent";
        root.colorStudioSlot = target;
        root.studioHexError = "";
        const hex = Theme.getSlotHex(target);
        root.studioHexInput = hex;
        if (target === "accent" && Theme.customAccentActive) {
            root.studioHue = Theme.hueVal;
            root.studioSat = Theme.satVal;
            root.studioVal = Theme.valVal;
        } else {
            const c = Qt.color(hex);
            root.studioHue = c.hsvHue >= 0 ? c.hsvHue : 0;
            root.studioSat = Math.max(0, Math.min(1, c.hsvSaturation));
            root.studioVal = Math.max(0, Math.min(1, c.hsvValue));
        }
    }

    function applyStudioHsv(h, s, v) {
        const nh = Math.max(0, Math.min(1, Number(h) || 0));
        const ns = Math.max(0, Math.min(1, Number(s) || 0));
        const nv = Math.max(0, Math.min(1, Number(v) || 0));
        root.studioHue = nh;
        root.studioSat = ns;
        root.studioVal = nv;
        root.studioHexError = "";
        const hex = Theme.colorToHex(Qt.hsva(nh, ns, nv, 1.0));
        root.studioHexInput = hex;
        if (root.colorStudioSlot === "accent") {
            root.hueVal = nh;
            root.satVal = ns;
            root.valVal = nv;
            if (root.shellState) root.shellState.applyCustomAccent(nh, ns, nv);
            else Theme.applyAccentHsv(nh, ns, nv);
        } else if (root.shellState) {
            root.shellState.setThemeColor(root.colorStudioSlot, hex);
        } else {
            Theme.setPaletteColor(root.colorStudioSlot, hex);
        }
    }

    function applyStudioHex(raw, shakeAnim) {
        const norm = Theme.normalizeHex(raw, "");
        if (norm === "") {
            root.studioHexError = "Invalid hex (use #RRGGBB)";
            if (shakeAnim) shakeAnim.restart();
            return false;
        }
        root.studioHexError = "";
        root.studioHexInput = norm;
        if (root.shellState) root.shellState.setThemeColor(root.colorStudioSlot, norm);
        else Theme.setPaletteColor(root.colorStudioSlot, norm);
        root.loadStudioSlot(root.colorStudioSlot);
        return true;
    }

    function isSlotCustomized(slot) {
        if (slot === "pillBg") return Theme.hasCustomPillBg;
        if (slot === "surfaceBg") return Theme.hasCustomSurfaceBg;
        if (slot === "surfaceRaised") return Theme.hasCustomSurfaceRaised;
        if (slot === "text") return Theme.hasCustomText;
        if (slot === "borderColor") return Theme.hasCustomBorderColor;
        if (slot === "accent") return Theme.customAccentActive;
        if (slot === "accent2") return Theme.customAccent2Active;
        return slot === "pillBg2" || slot === "surfaceBg2";
    }

    function syncPersonalizationFromShellState() {
        root.accentMode = Theme.accentMode;
        root.hueVal = Theme.hueVal;
        root.satVal = Theme.satVal;
        root.valVal = Theme.valVal;
        root.gradientAngle = Theme.gradientAngle;
        root.masterRatio = Theme.masterRatio;
        root.preserveSplit = Theme.preserveSplit;
        root.shadowRange = Theme.shadowRange;
        root.globalSurfaceTheme = Theme.surfaceTheme;
        if (root.shellState) {
            root.hideBarFullscreen = root.shellState.hideBarFullscreen;
            root.islandAutoHide = root.shellState.autoHideOnOverlap || root.shellState.hideBarFullscreen;
            root.islandCornerRadius = root.shellState.islandCornerRadius;
            root.barPosition = root.shellState.barPosition;
            root.topEdgeOffset = root.shellState.topEdgeOffset;
            root.activeBorderHighlight = root.shellState.activeBorderHighlight;
            if (root.shellState.activeProfile !== "") {
                root.profileNameInput = root.shellState.activeProfile;
            } else if (root.profileNameInput === "") {
                root.profileNameInput = "default";
            }
        }
        root.loadStudioSlot(root.colorStudioSlot);
    }

    function applyExternalSearch(query) {
        const q = (query || "").trim();
        if (settingsSidebar && settingsSidebar.searchField && settingsSidebar.searchField.text !== q) {
            settingsSidebar.searchField.text = q;
        }
        root.searchQuery = q;
    }

    Connections {
        target: root.shellState
        function onSettingsPageChanged() {
            if (!root.shellState) return;
            const pg = root.shellState.settingsPage;
            if (pg && pg !== "" && pg !== root.currentPage) {
                root.openPage(pg);
            }
        }
        function onThemeImportSeqChanged() {
            root.syncPersonalizationFromShellState();
        }
        function onLastProfileStatusChanged() {
            if (!root.shellState) return;
            root.themeExportStatus = root.shellState.lastProfileStatus;
            root.themeExportOk = root.shellState.lastProfileOk;
        }
        function onSettingsSpotlightChanged() {
            if (!root.shellState) return;
            root.applyExternalSearch(root.shellState.settingsSpotlight || "");
        }
    }

    Connections {
        target: Theme
        function onWallpaperColorEnabledChanged() {
            root.loadStudioSlot(root.colorStudioSlot);
        }
    }

    Binding {
        target: RemoteDesktopService
        property: "settingsPageOpen"
        value: root.visible && (root.currentPage === "accessibility" || root.currentPage === "display")
    }

    Component.onCompleted: {
        root.syncDisplayFromCompositor();
        root.syncPersonalizationFromShellState();
        if (root.currentPage === "") {
            root.openPage(root.shellState ? (root.shellState.settingsPage || "home") : "home");
        }
        if (root.shellState && root.shellState.settingsSpotlight) {
            root.applyExternalSearch(root.shellState.settingsSpotlight);
        }
    }

    Component.onDestruction: {
        SoundService.stopPreviewAmbient();
        if (typeof bgLayer !== "undefined") bgLayer.commitWallpaperSort();
    }
    onVisibleChanged: {
        if (!visible) {
            if (typeof bgLayer !== "undefined") bgLayer.commitWallpaperSort();
            SoundService.stopPreviewAmbient();
            if (hasPendingDisplayChanges) resetDisplayDraft();
        }
    }

    Connections {
        target: CompositorService
        function onMonitorDetailsChanged() {
            root.syncDisplayFromCompositor();
        }
    }

    function selectDisplay(key) {
        selectedDisplayKey = key || "";
        if (selectedDisplayKey !== "__virtual__") {
            if (hasPendingDisplayChanges) resetDisplayDraft();
            syncDisplayFromCompositor(selectedDisplayKey);
        }
    }

    function syncDisplayFromCompositor(preferredName) {
        const details = CompositorService.monitorDetails;
        if (!details || details.length === 0) return;
        const hadPending = hasPendingDisplayChanges;
        const target = preferredName || (selectedDisplayKey !== "__virtual__" ? selectedDisplayKey : "");
        let mon = null;
        if (target !== "") {
            for (let i = 0; i < details.length; ++i) {
                if (details[i].name === target) { mon = details[i]; break; }
            }
        }
        if (!mon) {
            for (let i = 0; i < details.length; ++i) {
                if (details[i].name !== "PAITHOSH-VIRTUAL" && details[i].focused) { mon = details[i]; break; }
            }
        }
        if (!mon) {
            for (let i = 0; i < details.length; ++i) {
                if (details[i].name !== "PAITHOSH-VIRTUAL") { mon = details[i]; break; }
            }
        }
        if (!mon) mon = details[0];
        activeMonitorName = mon.name || "eDP-1";

        const opts = [];
        const modeMap = {};
        const ratesByRes = {};
        const modes = mon.availableModes || [];
        let maxW = Number(mon.width || 0);
        let maxH = Number(mon.height || 0);
        for (let i = 0; i < modes.length; ++i) {
            const raw = modes[i]; // e.g. "1920x1080@60.05Hz"
            const m = raw.match(/^(\d+)x(\d+)@([\d.]+)Hz$/);
            if (!m) continue;
            const w = parseInt(m[1], 10);
            const h = parseInt(m[2], 10);
            if (w * h > maxW * maxH) {
                maxW = w;
                maxH = h;
            }
            const label = m[1] + " × " + m[2];
            const hz = Math.round(parseFloat(m[3]));
            if (!ratesByRes[label]) ratesByRes[label] = [];
            if (ratesByRes[label].indexOf(hz) === -1) ratesByRes[label].push(hz);
            if (!modeMap[label]) {
                modeMap[label] = m[1] + "x" + m[2] + "@" + hz;
                opts.push(label);
            }
        }
        if (maxW > 0 && maxH > 0) {
            maxDisplayWidth = maxW;
            maxDisplayHeight = maxH;
            maxDisplayRes = maxW + " × " + maxH;
        }
        const standardRes = [
            "2560 × 1600",
            "2560 × 1440",
            "1920 × 1200",
            "1920 × 1080",
            "1600 × 900",
            "1366 × 768",
            "1280 × 720"
        ];
        for (let i = 0; i < standardRes.length; ++i) {
            const label = standardRes[i];
            const parts = label.split(" × ");
            const w = parseInt(parts[0], 10);
            const h = parseInt(parts[1], 10);
            if (maxW > 0 && maxH > 0 && (w > maxW || h > maxH)) continue;
            if (opts.indexOf(label) === -1) {
                opts.push(label);
                modeMap[label] = label.replace(" × ", "x") + "@60";
                ratesByRes[label] = [60];
            }
        }
        displayResOptions = opts;
        displayModeMap = modeMap;
        displayRatesByRes = ratesByRes;
        if (mon.width && mon.height) {
            const curLabel = mon.width + " × " + mon.height;
            if (opts.indexOf(curLabel) === -1) opts.unshift(curLabel);
            displayRes = curLabel;
        }
        const curHz = mon.refreshRate ? Math.round(Number(mon.refreshRate)) : 60;
        updateRefreshOptionsForRes(displayRes, curHz, false);
        const s = Number(mon.scale || 1);
        const sPct = Math.round(s * 100);
        updateScaleOptionsForRes(displayRes, false, sPct);

        const tr = Number(mon.transform || 0);
        displayOrient = (tr === 1 || tr === 3) ? "Portrait" : "Landscape";

        if (!hadPending) {
            resetDisplayDraft();
        }
    }

    function resetDisplayDraft() {
        draftDisplayRes = displayRes;
        draftDisplayOrient = displayOrient;
        updateRefreshOptionsForRes(displayRes, 0, true);
        updateScaleOptionsForRes(displayRes, true, parseInt(displayScale, 10) || 100);
        draftDisplayScale = displayScale;
        draftDisplayRefreshRate = displayRefreshRate;
    }

    function _parseDisplayRes(resLabel) {
        const parts = String(resLabel || "").split(" × ");
        const w = parseInt(parts[0], 10);
        const h = parseInt(parts[1], 10);
        if (isNaN(w) || isNaN(h) || w <= 0 || h <= 0) return { w: 1920, h: 1080 };
        return { w: w, h: h };
    }

    function _isValidHyprlandScale(w, h, scalePct) {
        const s = scalePct / 100.0;
        if (s <= 0) return false;
        const lw = w / s;
        const lh = h / s;
        return Math.abs(lw - Math.round(lw)) < 0.001 && Math.abs(lh - Math.round(lh)) < 0.001;
    }

    function _formatScaleOption(scalePct, w) {
        if (scalePct === 125 && w >= 1920) return "125% (Recommended)";
        return scalePct + "%";
    }

    function computeHyprlandScaleOptions(resLabel, currentPct) {
        const dim = _parseDisplayRes(resLabel);
        const candidates = [100, 125, 150, 160, 175, 200];
        const valid = [];
        for (let i = 0; i < candidates.length; ++i) {
            if (_isValidHyprlandScale(dim.w, dim.h, candidates[i])) {
                valid.push(candidates[i]);
            }
        }
        if (valid.indexOf(100) === -1) valid.unshift(100);
        if (currentPct > 0 && valid.indexOf(currentPct) === -1 && _isValidHyprlandScale(dim.w, dim.h, currentPct)) {
            valid.push(currentPct);
            valid.sort((a, b) => a - b);
        }
        const opts = [];
        for (let i = 0; i < valid.length; ++i) {
            opts.push(_formatScaleOption(valid[i], dim.w));
        }
        return opts;
    }

    function updateScaleOptionsForRes(resLabel, isDraft, preferredPct) {
        const dim = _parseDisplayRes(resLabel);
        const currentLabel = isDraft ? draftDisplayScale : displayScale;
        const targetPct = (preferredPct !== undefined && preferredPct > 0)
            ? preferredPct
            : (parseInt(currentLabel, 10) || 100);
        const opts = computeHyprlandScaleOptions(resLabel, targetPct);
        displayScaleOptions = opts;

        let chosen = "";
        for (let i = 0; i < opts.length; ++i) {
            if (parseInt(opts[i], 10) === targetPct) {
                chosen = opts[i];
                break;
            }
        }
        if (chosen === "") {
            let bestDiff = 9999;
            for (let i = 0; i < opts.length; ++i) {
                const p = parseInt(opts[i], 10) || 100;
                const diff = Math.abs(p - targetPct);
                if (diff < bestDiff) {
                    bestDiff = diff;
                    chosen = opts[i];
                }
            }
        }
        if (chosen === "") chosen = _formatScaleOption(100, dim.w);
        if (isDraft) draftDisplayScale = chosen;
        else displayScale = chosen;
    }

    function logicalResPreview(resLabel, scaleLabel) {
        const dim = _parseDisplayRes(resLabel);
        const s = (parseFloat(scaleLabel) || 100) / 100.0;
        if (s <= 0) return dim.w + " × " + dim.h;
        return Math.round(dim.w / s) + " × " + Math.round(dim.h / s);
    }

    function updateRefreshOptionsForRes(resLabel, preferredHz, isDraft) {
        const rawRates = displayRatesByRes[resLabel];
        const rates = rawRates && rawRates.length > 0 ? rawRates.slice() : [60];
        if (preferredHz > 0 && rates.indexOf(preferredHz) === -1) {
            rates.push(preferredHz);
        }
        rates.sort((a, b) => b - a);
        const formatted = [];
        for (let i = 0; i < rates.length; ++i) {
            formatted.push(rates[i] + " Hz");
        }
        displayRefreshOptions = formatted;
        if (isDraft) {
            if (preferredHz > 0) {
                draftDisplayRefreshRate = preferredHz + " Hz";
            } else if (formatted.indexOf(draftDisplayRefreshRate) === -1 && formatted.length > 0) {
                draftDisplayRefreshRate = formatted[0];
            }
        } else {
            if (preferredHz > 0) {
                displayRefreshRate = preferredHz + " Hz";
            } else if (formatted.indexOf(displayRefreshRate) === -1 && formatted.length > 0) {
                displayRefreshRate = formatted[0];
            }
        }
    }

    function focusedMonitorSummary() {
        const details = CompositorService.monitorDetails;
        if (!details || details.length === 0) return root.displayRes + " (Wayland DRM)";
        let mon = details[0];
        for (let i = 0; i < details.length; ++i) {
            if (details[i].focused) { mon = details[i]; break; }
        }
        const res = (mon.width && mon.height) ? (mon.width + " × " + mon.height) : root.displayRes;
        const hz = mon.refreshRate ? (" @ " + Math.round(Number(mon.refreshRate)) + "Hz") : "";
        return res + hz + " (Wayland DRM)";
    }

    function applyDisplayChange() {
        let targetRes = draftDisplayRes;
        const parts = targetRes.split(" × ");
        const reqW = parseInt(parts[0], 10);
        const reqH = parseInt(parts[1], 10);
        if (maxDisplayWidth > 0 && maxDisplayHeight > 0 && (reqW > maxDisplayWidth || reqH > maxDisplayHeight)) {
            targetRes = maxDisplayRes;
            draftDisplayRes = maxDisplayRes;
        }
        displayRes = targetRes;
        displayRefreshRate = draftDisplayRefreshRate;
        updateScaleOptionsForRes(targetRes, true, parseInt(draftDisplayScale, 10) || 100);
        displayScale = draftDisplayScale;
        displayOrient = draftDisplayOrient;

        const hzNum = parseInt(displayRefreshRate, 10) || 60;
        const mode = displayRes.replace(" × ", "x") + "@" + hzNum;
        const scaleNum = parseFloat(displayScale) / 100.0;
        const scale = isNaN(scaleNum) ? 1 : scaleNum;
        const transform = (displayOrient === "Portrait") ? 1 : 0;
        CompositorService.applyDisplaySettings(activeMonitorName, mode, scale, transform);
    }

    // Network / Wi-Fi
    property bool wifiShowPrompt: false
    property bool wifiPromptHidden: false
    property bool wifiPromptShowPassword: false
    property string wifiPromptSsid: ""
    property string wifiPromptPassword: ""
    property string wifiPromptError: ""

    // Personalization / Layout preview bindings
    property bool islandAutoHide: false
    property string globalSurfaceTheme: "OLED Pure"
    property bool activeBorderHighlight: true
    property string islandCornerRadius: "27px (Default)"
    property string barPosition: "top"
    property bool topEdgeOffset: true
    property bool hideBarFullscreen: false

    // Layout / Decoration
    property int masterRatio: 55
    property bool preserveSplit: true
    property int cornerRounding: 14
    property int borderSize: 2
    property int shadowRange: 24

    // Colors & Fonts
    property string accentMode: "Solid"
    property real hueVal: 0.0
    property real satVal: 0.0
    property real valVal: 0.92
    property int gradientAngle: 135
    property string colorStudioSlot: "accent"
    property real studioHue: 0.0
    property real studioSat: 0.0
    property real studioVal: 0.92
    property string studioHexInput: "#ffffff"
    property string studioHexError: ""
    property bool studioExpanded: false
    property string appearanceTab: "colors" // colors | wallpaper | effects | cursor
    readonly property var studioGroups: [
        { id: "shell", label: "Shell Chrome", desc: "Dynamic Island, Popover, Context Menu & Sidebars", slot1: "pillBg", slot2: "pillBg2" },
        { id: "surface", label: "Surface Canvas", desc: "Expanded App Workspace, Detached Window & Modals", slot1: "surfaceBg", slot2: "surfaceBg2" },
        { id: "accent", label: "Accent & Focus", desc: "Active buttons, switches, sliders & Hyprland border", slot1: "accent", slot2: "accent2" },
        { id: "raised", label: "Raised Chrome", desc: "Input wells, ghost buttons, drag strips & chips", slot1: "surfaceRaised", slot2: "" },
        { id: "text", label: "Primary Text", desc: "Headings, labels & derived secondary/muted ink", slot1: "text", slot2: "" },
        { id: "border", label: "Border Tint", desc: "Subtle 1px hairlines & inactive window borders", slot1: "borderColor", slot2: "" }
    ]

    function studioGroupForSlot(slot) {
        for (let i = 0; i < studioGroups.length; ++i) {
            if (studioGroups[i].slot1 === slot || studioGroups[i].slot2 === slot) {
                return studioGroups[i];
            }
        }
        return studioGroups[2];
    }

    // Themes
    property bool exportIncHypr: true
    property bool exportIncPalette: true
    property string themeExportStatus: ""
    property bool themeExportOk: true
    property string themeImportInput: ""
    property string profileNameInput: "default"

    readonly property var navItems: [
        { key: "home", label: "Home", icon: "home", group: "", sub: false },
        { key: "system", label: "System", icon: "settings", group: "system", sub: false, hasChildren: true },
        { key: "display", label: "Display", icon: "", group: "system", sub: true },
        { key: "sound", label: "Sound & Audio", icon: "", group: "system", sub: true },
        { key: "input", label: "Input", icon: "", group: "system", sub: true },
        { key: "performance", label: "Performance", icon: "", group: "system", sub: true },
        { key: "updates", label: "Updates", icon: "", group: "system", sub: true },
        { key: "backup", label: "Backup & Restore", icon: "", group: "system", sub: true },
        { key: "storage", label: "Storage", icon: "", group: "system", sub: true },
        { key: "accessibility", label: "Accessibility", icon: "", group: "system", sub: true },
        { key: "network", label: "Network & internet", icon: "wifi", group: "network", sub: false, hasChildren: true },
        { key: "wifi", label: "Wi-Fi", icon: "", group: "network", sub: true },
        { key: "vpn", label: "VPN & Proxy", icon: "", group: "network", sub: true },
        { key: "discord_rpc", label: "Discord RPC", icon: "", group: "network", sub: true },
        { key: "kde_connect", label: "KDE Connect", icon: "", group: "network", sub: true },
        { key: "personalization", label: "Personalization", icon: "palette", group: "personalization", sub: false, hasChildren: true },
        { key: "appearance", label: "Appearance", icon: "", group: "personalization", sub: true },
        { key: "keybind", label: "Binding", icon: "", group: "personalization", sub: true },
        { key: "layout", label: "Layout", icon: "", group: "personalization", sub: true },
        { key: "lockscreen", label: "Lock Screen", icon: "", group: "personalization", sub: true },
        { key: "about", label: "About", icon: "info", group: "", sub: false }
    ]

    function isGroupOpen(group) {
        if (group === "system") return systemOpen;
        if (group === "network") return networkOpen;
        if (group === "personalization") return personalizationOpen;
        return true;
    }

    function toggleGroup(group) {
        if (group === "system") systemOpen = !systemOpen;
        else if (group === "network") networkOpen = !networkOpen;
        else if (group === "personalization") personalizationOpen = !personalizationOpen;
    }

    function selectAppearanceTab(tabId) {
        const next = tabId || "colors";
        root.appearanceTab = next;
        if (next === "cursor") {
            if (!Theme.reduceMotion || !root._cursorPagePrimed) {
                root._cursorPagePrimed = true;
                CursorService.checkDeps();
                CursorService.refreshPreviews();
                PackageService.checkRequiredDeps();
            }
        }
    }

    function resolvePageKey(pageKey) {
        const legacyMap = {
            "power": "performance",
            "fonts": "appearance",
            "decoration": "appearance",
            "animations": "appearance",
            "wallpaper": "appearance",
            "themes": "appearance",
            "cursor": "appearance",
            "cursors": "appearance",
            "pointer": "appearance",
            "hyprland": "layout",
            "layouts": "layout",
            "island": "layout",
            "binding": "keybind",
            "lock": "lockscreen",
            "lock_screen": "lockscreen",
            "kde": "kde_connect",
            "kdeconnect": "kde_connect",
            "phone": "kde_connect",
            "keyboard": "input",
            "mouse": "input",
            "touchpad": "input",
            "tablet": "input",
            "opentabletdriver": "input"
        };
        return legacyMap[pageKey] || pageKey || "home";
    }

    function openPage(pageKey) {
        const resolved = resolvePageKey(pageKey);
        if (pageKey === "tablet" || pageKey === "opentabletdriver") root._requestedInputTab = "tablet";
        else if (pageKey === "mouse" || pageKey === "touchpad") root._requestedInputTab = "mouse";
        else if (pageKey === "keyboard") root._requestedInputTab = "keyboard";
        if (pageKey === "cursor" || pageKey === "cursors" || pageKey === "pointer") root.selectAppearanceTab("cursor");
        else if (pageKey === "wallpaper") root.selectAppearanceTab("wallpaper");
        else if (pageKey === "decoration" || pageKey === "animations") root.selectAppearanceTab("effects");
        else if (pageKey === "fonts" || pageKey === "themes") root.selectAppearanceTab("colors");
        if (currentPage === resolved) {
            if (resolved === "input" && root._requestedInputTab !== "" && inputPageLoader.item) {
                inputPageLoader.item.selectTab(root._requestedInputTab);
                root._requestedInputTab = "";
            }
            return;
        }
        if (currentPage === "input" && resolved !== "input" && TabletService.hasDraftChanges && !root._bypassTabletUnsavedGuard) {
            tabletUnsavedOverlay.openWith(resolved, "page");
            return;
        }
        if (resolved !== "lockscreen") SoundService.stopPreviewAmbient();
        if (resolved !== "display" && hasPendingDisplayChanges) resetDisplayDraft();
        if ((currentPage === "appearance" && resolved !== "appearance") || resolved === "appearance") {
            if (typeof bgLayer !== "undefined") bgLayer.commitWallpaperSort();
        }
        if (resolved === "updates") {
            if (!PackageService.shellCheckedOnce) PackageService.checkShellUpdate();
            PackageService.checkHyprSyncStatus();
            PackageService.checkRequiredDeps();
            PackageService.checkOtdAddon(false);
            BackupService.refreshSystemBackups();
        }
        if (resolved === "cursor") {
            if (!Theme.reduceMotion || !root._cursorPagePrimed) {
                root._cursorPagePrimed = true;
                CursorService.checkDeps();
                CursorService.refreshPreviews();
                PackageService.checkRequiredDeps();
            }
        }
        if (resolved === "backup") BackupService.refreshAll();
        if (resolved === "storage") StorageService.scanIfStale();
        if (resolved === "about") TelemetryService.refreshSpecs();
        if (resolved === "keybind") KeybindService.refresh();
        else if (keybindEditorLoader.item && keybindEditorLoader.item.open) keybindEditorLoader.item.close();
        if (resolved === "kde_connect") KdeConnectService.refresh(false);
        if (resolved === "wifi") {
            NetworkService.refreshSavedNetworks();
            NetworkService.refreshNetworks(true);
        }
        currentPage = resolved;
        if (resolved === "input" && root._requestedInputTab !== "" && inputPageLoader.item) {
            inputPageLoader.item.forceSetTab(root._requestedInputTab);
            root._requestedInputTab = "";
        }
        if (root.shellState && root.shellState.settingsPage !== resolved) root.shellState.settingsPage = resolved;
        if (["display", "sound", "input", "performance", "updates", "backup", "storage", "accessibility"].indexOf(resolved) !== -1) systemOpen = true;
        if (["wifi", "vpn", "discord_rpc", "kde_connect"].indexOf(resolved) !== -1) networkOpen = true;
        if (["appearance", "cursor", "keybind", "layout", "lockscreen"].indexOf(resolved) !== -1) personalizationOpen = true;
        pageFlick.contentY = 0;
        pageInAnim.restart();
    }

    function isSpotlightActive() {
        return root.activeSearchQuery !== "";
    }

    function _currentPageMatchesQuery() {
        const q = root.activeSearchQuery;
        if (q === "") return false;
        const _rev = SettingsSearchService.searchRevision;
        if (_rev < 0) return false;
        for (let i = 0; i < navItems.length; ++i) {
            const it = navItems[i];
            if (it.key === root.currentPage || (it.key === "appearance" && root.currentPage === "cursor")) {
                if (_labelMatches(it.label, q)) return true;
                if (SettingsSearchService.matchedTitles[String(it.label || "").toLowerCase()]) return true;
                break;
            }
        }
        return false;
    }

    function matchesSpotlight(title, subtitle, extraKeywords) {
        if (!root.isSpotlightActive()) return true;
        if (root._currentPageMatchesQuery()) return true;
        return SettingsSearchService.matchesText(root.activeSearchQuery, title, subtitle, extraKeywords);
    }

    onSearchQueryChanged: {
        const q = searchQuery.trim();
        SettingsSearchService.updateSettingsSearch(q, function(hits) {
            if (root.searchQuery.trim() !== q || q === "") return;
            if (!SettingsSearchService.pageHasMatch(root.currentPage, q)) {
                if (hits.length > 0) {
                    if (hits[0].id === "input-tablet") root._requestedInputTab = "tablet";
                    else if (hits[0].id === "input-mouse") root._requestedInputTab = "mouse";
                    else if (hits[0].id === "input-keyboard") root._requestedInputTab = "keyboard";
                    root.openPage(hits[0].page);
                }
            } else if (root.currentPage === "input" && !TabletService.hasDraftChanges && hits.length > 0 && hits[0].page === "input" && inputPageLoader.item) {
                const sub = hits[0].id === "input-tablet" ? "tablet" : (hits[0].id === "input-mouse" ? "mouse" : "keyboard");
                inputPageLoader.item.selectTab(sub);
            }
        });
    }

    function _labelMatches(label, q) {
        const ql = SettingsSearchService._foldSimple(q).replace(/[^a-z0-9]+/g, "");
        if (ql === "") return false;
        const ll = SettingsSearchService._foldSimple(label).replace(/[^a-z0-9]+/g, "");
        return ll.indexOf(ql) !== -1;
    }

    function matchesSearch(item) {
        const _rev = SettingsSearchService.searchRevision;
        const q = searchQuery.trim();
        if (q === "" || _rev < 0) return true;
        if (_labelMatches(item.label, q)) return true;
        if (SettingsSearchService.pageHasMatch(item.key, q)) return true;
        if (item.key === "appearance" && SettingsSearchService.pageHasMatch("cursor", q)) return true;
        if (item.hasChildren && item.group !== "") {
            for (let i = 0; i < navItems.length; ++i) {
                const child = navItems[i];
                if (child.sub && child.group === item.group) {
                    if (_labelMatches(child.label, q) || SettingsSearchService.pageHasMatch(child.key, q)) {
                        return true;
                    }
                    if (child.key === "appearance" && SettingsSearchService.pageHasMatch("cursor", q)) {
                        return true;
                    }
                }
            }
        }
        return false;
    }

    readonly property bool hasAnySearchNavMatch: {
        const _rev = SettingsSearchService.searchRevision;
        const q = searchQuery.trim();
        if (q === "" || _rev < 0) return true;
        for (let i = 0; i < navItems.length; ++i) {
            if (matchesSearch(navItems[i])) return true;
        }
        return false;
    }

    // Unified Design System bindings (single source in shell/components/ui/)
    component SectionLabel: UI.SectionLabel {
        spotlightDimmed: root.isSpotlightActive() && !root._currentPageMatchesQuery()
    }

    component SettingGroup: UI.SettingGroup {}

    component PresetCard: UI.LargeButton {
        property string searchKeywords: ""
        spotlightActive: root.isSpotlightActive()
        spotlightMatched: !spotlightActive || root.matchesSpotlight(title, subtitle, searchKeywords)
    }

    component AdvancedSection: UI.AdvancedSection {}

    component SettingRow: UI.SettingRow {
        spotlightActive: root.isSpotlightActive()
        spotlightMatched: !spotlightActive || root.matchesSpotlight(title, subtitle, searchKeywords)
    }

    component HubCard: UI.HubCard {
        spotlightActive: root.isSpotlightActive()
        spotlightMatched: !spotlightActive || root.matchesSpotlight(title, subtitle, searchKeywords)
    }

    component CtrlSwitch: UI.Toggle {}

    component CtrlTickBox: UI.Checkbox {}

    component CtrlSlider: UI.Slider {}

    component HueSlider: Slider {
        id: hsl
        from: 0
        to: 1
        implicitHeight: 22
        padding: 0

        HoverHandler {
            cursorShape: Qt.ArrowCursor
        }

        background: Rectangle {
            x: hsl.leftPadding
            y: hsl.topPadding + hsl.availableHeight / 2 - height / 2
            implicitWidth: 180
            implicitHeight: 12
            width: hsl.availableWidth
            height: 12
            radius: 6
            clip: true
            border.width: 1
            border.color: Theme.borderSubtle
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.00; color: "#ff0000" }
                GradientStop { position: 0.17; color: "#ffff00" }
                GradientStop { position: 0.33; color: "#00ff00" }
                GradientStop { position: 0.50; color: "#00ffff" }
                GradientStop { position: 0.67; color: "#0000ff" }
                GradientStop { position: 0.83; color: "#ff00ff" }
                GradientStop { position: 1.00; color: "#ff0000" }
            }
        }

        handle: Rectangle {
            x: hsl.leftPadding + hsl.visualPosition * (hsl.availableWidth - width)
            y: hsl.topPadding + hsl.availableHeight / 2 - height / 2
            implicitWidth: 16
            implicitHeight: 16
            width: 16
            height: 16
            radius: 8
            color: "#ffffff"
            border.width: 2
            border.color: "#000000"
            scale: hsl.pressed ? 1.18 : (hsl.hovered ? 1.08 : 1.0)
            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }
        }
    }

    component CtrlSelect: UI.Dropdown {
        menuRef: settingsSelectMenu
        menuHost: root
    }

    ContextMenu {
        id: settingsSelectMenu
        z: 250
    }

    component WallpaperLockBanner: Item {
        id: lockBanner
        property bool active: Theme.wallpaperColorEnabled
        property string message: ""
        property real collapseSpacing: 12
        property color tone: Theme.info
        property string iconName: "lock"

        Layout.fillWidth: true
        Layout.topMargin: active ? 0 : -collapseSpacing
        implicitHeight: active ? lockBox.implicitHeight : 0
        opacity: active ? 1.0 : 0.0
        clip: true

        Behavior on Layout.topMargin { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Behavior on implicitHeight { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

        Rectangle {
            id: lockBox
            width: parent.width
            implicitHeight: lockRow.implicitHeight + 20
            radius: 10
            color: Theme.cardBg
            border.width: 1
            border.color: Theme.borderSubtle
            clip: true

            RowLayout {
                id: lockRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 10
                spacing: 8

                SvgIcon {
                    sourceName: lockBanner.iconName
                    iconSize: 14
                    color: Theme.textSub
                    Layout.alignment: Qt.AlignTop
                    Layout.topMargin: 1
                }

                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: lockBanner.message
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    wrapMode: Text.WordWrap
                }
            }
        }
    }

    component WallpaperColorCard: SettingGroup {
        id: wpColorCard
        animateHeight: false
        enabled: !Theme.wallpapersDisabled
        opacity: Theme.wallpapersDisabled ? 0.45 : 1.0
        Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        readonly property string effectiveMode: (Theme.wallpaperColorMode === "Gradient" && !Theme.reduceMotion) ? "Gradient" : "Solid"
        readonly property var paletteSwatches: effectiveMode === "Gradient"
            ? Theme.wallpaperRefinedPalette
            : Theme.wallpaperExtractedColors

        SettingRow {
            showDivider: false
            iconName: "eye"
            title: "Adjust colors based on what you see"
            subtitle: Theme.wallpapersDisabled
                ? "Disabled while wallpapers are off — manual theme colors are active"
                : (Theme.wallpaperColorEnabled
                    ? (Theme.wallpaperColorBusy
                        ? "Analyzing active wallpaper palette..."
                        : (Theme.reduceMotion
                            ? "Active • Solid palette (Gradient disabled by Reduce motion~)"
                            : (Theme.wallpaperColorMode === "Gradient"
                                ? "Active • 10–12 wallpaper tones refined into smooth light/dark gradients"
                                : "Active • 3–5 prominent wallpaper colors analyzed for UI contrast")))
                    : "Match interface colors automatically to your active wallpaper")
            searchKeywords: "adjust colors based on what you see wallpaper adaptive dynamic solid gradient match palette"

            CtrlSwitch {
                checked: !Theme.wallpapersDisabled && Theme.wallpaperColorEnabled
                enabled: !Theme.wallpapersDisabled
                onToggled: (v) => {
                    if (root.shellState) root.shellState.setWallpaperColorEnabled(v);
                    else Theme.setWallpaperColorEnabled(v);
                }
            }
        }

        Item {
            Layout.fillWidth: true
            implicitHeight: (!Theme.wallpapersDisabled && Theme.wallpaperColorEnabled) ? wpExpandCol.implicitHeight : 0
            opacity: (!Theme.wallpapersDisabled && Theme.wallpaperColorEnabled) ? 1.0 : 0.0
            visible: implicitHeight > 0.5
            clip: true

            Behavior on implicitHeight { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

            ColumnLayout {
                id: wpExpandCol
                width: parent.width
                spacing: 0

                Rectangle {
                    Layout.fillWidth: true
                    height: 1
                    color: Theme.borderSubtle
                }

                Item {
                    Layout.fillWidth: true
                    implicitHeight: wpModeRow.implicitHeight + 20

                    RowLayout {
                        id: wpModeRow
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        anchors.topMargin: 10
                        anchors.bottomMargin: 10
                        spacing: 12

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 2
                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: "Color Style"
                                color: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: Theme.reduceMotion
                                    ? "Gradient disabled by Reduce motion~"
                                    : (Theme.wallpaperColorMode === "Gradient"
                                        ? "Subtle tonal depth on surfaces with crisp solid accents"
                                        : "3–5 prominent colors analyzed for solid UI roles")
                                color: Theme.textSub
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                                elide: Text.ElideRight
                            }
                        }

                        Rectangle {
                            id: wpSegTrack
                            width: 176
                            height: 30
                            radius: 9
                            clip: true
                            color: Theme.pillBg
                            border.width: 1
                            border.color: Theme.borderSubtle

                            Rectangle {
                                y: 2
                                x: wpColorCard.effectiveMode === "Gradient" ? (wpSegTrack.width / 2) : 2
                                width: wpSegTrack.width / 2 - 2
                                height: wpSegTrack.height - 4
                                radius: 7
                                color: Theme.surfaceRaised
                                border.width: 1
                                border.color: Theme.borderSubtle
                                Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                            }

                            Row {
                                anchors.fill: parent
                                Item {
                                    width: wpSegTrack.width / 2
                                    height: wpSegTrack.height
                                    clip: true
                                    scale: wpSolidMouse.pressed ? 0.94 : 1.0
                                    Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }
                                    Text {
                                        anchors.centerIn: parent
                                        text: "Solid"
                                        color: wpColorCard.effectiveMode === "Solid" ? Theme.text : (wpSolidMouse.containsMouse ? Theme.text : Theme.textSub)
                                        font.family: Theme.fontSans
                                        font.pixelSize: 11
                                        font.weight: wpColorCard.effectiveMode === "Solid" ? Font.DemiBold : Font.Medium
                                        Behavior on color { ColorAnimation { duration: 140 } }
                                    }
                                    MouseArea {
                                        id: wpSolidMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.ArrowCursor
                                        onClicked: {
                                            if (root.shellState) root.shellState.setWallpaperColorMode("Solid");
                                            else Theme.setWallpaperColorMode("Solid");
                                        }
                                    }
                                }
                                Item {
                                    width: wpSegTrack.width / 2
                                    height: wpSegTrack.height
                                    clip: true
                                    enabled: !Theme.reduceMotion
                                    opacity: Theme.reduceMotion ? 0.40 : 1.0
                                    scale: (!Theme.reduceMotion && wpGradMouse.pressed) ? 0.94 : 1.0
                                    Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }
                                    Text {
                                        anchors.centerIn: parent
                                        text: "Gradient"
                                        color: wpColorCard.effectiveMode === "Gradient" ? Theme.text : ((!Theme.reduceMotion && wpGradMouse.containsMouse) ? Theme.text : Theme.textSub)
                                        font.family: Theme.fontSans
                                        font.pixelSize: 11
                                        font.weight: wpColorCard.effectiveMode === "Gradient" ? Font.DemiBold : Font.Medium
                                        Behavior on color { ColorAnimation { duration: 140 } }
                                    }
                                    MouseArea {
                                        id: wpGradMouse
                                        anchors.fill: parent
                                        enabled: !Theme.reduceMotion
                                        hoverEnabled: !Theme.reduceMotion
                                        cursorShape: !Theme.reduceMotion ? Qt.ArrowCursor : Qt.ForbiddenCursor
                                        onClicked: {
                                            if (Theme.reduceMotion) return;
                                            if (root.shellState) root.shellState.setWallpaperColorMode("Gradient");
                                            else Theme.setWallpaperColorMode("Gradient");
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: 1
                    color: Theme.borderSubtle
                }

                Item {
                    Layout.fillWidth: true
                    implicitHeight: wpBorderRow.implicitHeight + 20

                    RowLayout {
                        id: wpBorderRow
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        anchors.topMargin: 10
                        anchors.bottomMargin: 10
                        spacing: 12

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 2
                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: "Adaptive Window Border"
                                color: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: CompositorService.isHyprland
                                    ? "Tint each window border to match the wallpaper behind it"
                                    : "Requires Hyprland compositor"
                                color: Theme.textSub
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                                elide: Text.ElideRight
                            }
                        }

                        CtrlSwitch {
                            checked: Theme.adaptiveWindowBorder && CompositorService.isHyprland
                            enabled: CompositorService.isHyprland
                            onToggled: (v) => {
                                if (root.shellState) root.shellState.setAdaptiveWindowBorder(v);
                                else Theme.setAdaptiveWindowBorder(v);
                            }
                        }
                    }
                }

                Item {
                    Layout.fillWidth: true
                    implicitHeight: wpSwatchStrip.implicitHeight + 12

                    Rectangle {
                        id: wpSwatchStrip
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        implicitHeight: 34
                        radius: 9
                        clip: true
                        color: Theme.pillBg
                        border.width: 1
                        border.color: Theme.borderSubtle

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 6

                            Row {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                clip: true
                                spacing: 3
                                Repeater {
                                    model: wpColorCard.paletteSwatches
                                    delegate: Rectangle {
                                        required property string modelData
                                        width: Theme.wallpaperColorMode === "Gradient" ? 14 : 22
                                        height: 18
                                        radius: 5
                                        clip: true
                                        color: modelData
                                        border.width: 1
                                        border.color: Theme.borderSubtle
                                        Behavior on color { ColorAnimation { duration: 220; easing.type: Easing.OutCubic } }
                                    }
                                }
                            }

                            Text {
                                Layout.minimumWidth: 0
                                text: Theme.wallpaperColorBusy
                                    ? "Analyzing..."
                                    : (wpColorCard.paletteSwatches.length + " tones" + (Theme.wallpaperColorMode === "Gradient" ? (" • " + Math.round(Theme.targetGradientAngle) + "°") : ""))
                                color: Theme.textSub
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }
        }
    }

    component CtrlBtn: UI.Button {
        property bool ghost: false
        variant: danger ? "danger" : (ghost ? "secondary" : "primary")
        active: !ghost
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        // Left Sidebar (Unified Design System)
        UI.Sidebar {
            id: settingsSidebar
            currentKey: root.currentPage
            searchable: true
            searchPlaceholder: "Find a setting"
            emptySearchText: "No matching settings"
            navItems: root.navItems
            openGroups: ({
                system: root.systemOpen,
                network: root.networkOpen,
                personalization: root.personalizationOpen
            })
            bottomLeftCorner: (root.shellState && root.shellState.isDetached("settings"))
                ? 13
                : ((root.shellState && root.shellState.islandApp === "settings" && root.shellState.barPosition !== "bottom") ? 17 : 0)
            topLeftCorner: (root.shellState && root.shellState.islandApp === "settings" && root.shellState.barPosition === "bottom") ? 17 : 0
            isItemVisibleFn: function(item, q) {
                if (String(q || "").trim() !== "") return root.matchesSearch(item);
                if (!item.sub) return true;
                return root.isGroupOpen(item.group);
            }
            isItemActiveFn: function(item, curKey) {
                return curKey === item.key || (item.key === "appearance" && curKey === "cursor");
            }
            onSearchQueryChanged: root.searchQuery = searchQuery
            onSearchEscapePressed: {
                if (searchQuery !== "") {
                    clearSearch();
                    root.searchQuery = "";
                    if (root.shellState) root.shellState.settingsSpotlight = "";
                } else {
                    root.forceActiveFocus();
                }
            }
            onGroupToggled: (groupKey) => root.toggleGroup(groupKey)
            onItemClicked: (item) => root.openPage(item.key)

            header: [
                RowLayout {
                    id: profileHeader
                    readonly property string currentUser: {
                        var u = (Quickshell.env("USER") || Quickshell.env("LOGNAME") || "").trim();
                        if (u.length === 0) {
                            var home = (Quickshell.env("HOME") || "").trim();
                            if (home.length > 0) {
                                var parts = home.split("/").filter(function(p) { return p.length > 0; });
                                if (parts.length > 0) u = parts[parts.length - 1];
                            }
                        }
                        return u.length > 0 ? u : "user";
                    }
                    readonly property string displayUser: currentUser.charAt(0).toUpperCase() + currentUser.slice(1)
                    Layout.fillWidth: true
                    spacing: 10
                    Rectangle {
                        width: 34; height: 34; radius: 17
                        color: Theme.accent
                        Text { anchors.centerIn: parent; text: profileHeader.currentUser.charAt(0).toUpperCase(); font.family: Theme.fontSans; font.pixelSize: 15; font.weight: Font.Bold; color: Theme.accentFg }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        Text { Layout.fillWidth: true; text: profileHeader.displayUser; font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text; elide: Text.ElideRight }
                        Text { Layout.fillWidth: true; text: profileHeader.currentUser + "@" + TelemetryService.hostname; font.family: Theme.fontSans; font.pixelSize: 11; color: Theme.textSub; elide: Text.ElideRight }
                    }
                }
            ]
        }

        // Right Content Area
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true

            Flickable {
                id: pageFlick
                anchors.fill: parent
                anchors.leftMargin: 22
                anchors.rightMargin: 16
                anchors.topMargin: 14
                anchors.bottomMargin: 14
                contentWidth: width
                contentHeight: pageContainer.implicitHeight + 20
                clip: true

                Item {
                    id: pageContainer
                    width: pageFlick.width
                    implicitHeight: pageCol.implicitHeight

                    ParallelAnimation {
                        id: pageInAnim
                        NumberAnimation { target: pageCol; property: "opacity"; from: 0.0; to: 1.0; duration: Theme.reduceMotion ? 90 : 180; easing.type: Easing.OutCubic }
                        NumberAnimation { target: pageCol; property: "y"; from: Theme.reduceMotion ? 0 : 10; to: 0; duration: Theme.reduceMotion ? 0 : 180; easing.type: Easing.OutCubic }
                    }

                    ColumnLayout {
                        id: pageCol
                        width: parent.width
                        spacing: 12

                        // Page Heading
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10
                            CtrlBtn {
                                visible: root.currentPage === "cursor"
                                iconName: "arrow-left"
                                text: "Appearance"
                                ghost: true
                                onClicked: root.openPage("appearance")
                            }
                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: {
                                    if (root.currentPage === "cursor") return "Cursor";
                                    for (let i = 0; i < root.navItems.length; ++i) {
                                        if (root.navItems[i].key === root.currentPage) return root.navItems[i].label;
                                    }
                                    return "Settings";
                                }
                                font.family: Theme.fontSans
                                font.pixelSize: 20
                                font.weight: Font.Bold
                                color: Theme.text
                                elide: Text.ElideRight
                            }
                        }

                        // ==================== 1. HOME ====================
                        Loader {
                            Layout.fillWidth: true
                            Layout.preferredHeight: item ? item.implicitHeight : 0
                            visible: root.currentPage === "home"
                            active: root.currentPage === "home"
                            sourceComponent: ColumnLayout {
                            spacing: 12

                            SectionLabel { text: "Most used pages" }
                            GridLayout {
                                Layout.fillWidth: true
                                columns: 3
                                rowSpacing: 8
                                columnSpacing: 8

                                PresetCard {
                                    iconName: "monitor"
                                    title: "Display"
                                    subtitle: root.displayRes
                                    onTriggered: root.openPage("display")
                                }
                                PresetCard {
                                    iconName: "volume"
                                    title: "Sound & Audio"
                                    subtitle: AudioService.muted ? "Muted" : (AudioService.volumePct + "% volume")
                                    onTriggered: root.openPage("sound")
                                }
                                PresetCard {
                                    iconName: "palette"
                                    title: "Appearance"
                                    subtitle: Theme.activePreset
                                    onTriggered: root.openPage("appearance")
                                }
                                PresetCard {
                                    iconName: "keyboard"
                                    title: "Binding"
                                    subtitle: "Shortcuts & triggers"
                                    onTriggered: root.openPage("keybind")
                                }
                                PresetCard {
                                    iconName: "layout"
                                    title: "Layout"
                                    subtitle: "Tiling & window gaps"
                                    onTriggered: root.openPage("layout")
                                }
                                PresetCard {
                                    iconName: "gauge"
                                    title: "Performance"
                                    subtitle: Theme.reduceMotion ? "Reduced motion" : "Full motion"
                                    onTriggered: root.openPage("performance")
                                }
                            }

                            SettingGroup {
                                SettingRow {
                                    showDivider: false
                                    iconName: AudioService.muted ? "volume-x" : "volume"
                                    title: "Master Volume"
                                    subtitle: AudioService.hasLiveSink
                                        ? ((AudioService.muted ? "Muted • " : "") + "PipeWire default sink")
                                        : "PipeWire audio sink"
                                    RowLayout {
                                        spacing: 8
                                        CtrlBtn {
                                            text: AudioService.muted ? "Unmute" : "Mute"
                                            ghost: !AudioService.muted
                                            onClicked: AudioService.toggleMute()
                                        }
                                        CtrlSlider {
                                            from: 0; to: 100
                                            value: AudioService.volumePct
                                            unit: "%"
                                            onMoved: (v) => AudioService.setVolume(v, false)
                                        }
                                    }
                                }
                                SettingRow {
                                    iconName: "monitor"
                                    title: "Display Brightness"
                                    subtitle: "Backlight brightness level"
                                    CtrlSlider {
                                        from: 10; to: 100
                                        value: BrightnessService.brightnessPct
                                        unit: "%"
                                        onMoved: (v) => BrightnessService.setBrightness(v, false)
                                    }
                                }
                            }

                            GridLayout {
                                Layout.fillWidth: true; columns: 2; columnSpacing: 10; rowSpacing: 10

                                UI.HubCard {
                                    iconName: "wifi"
                                    title: "Wi-Fi"
                                    subtitle: NetworkService.wifiEnabled ? (NetworkService.activeSsid !== "" ? NetworkService.activeSsid : "On • Disconnected") : "Disabled"
                                    activeHighlight: NetworkService.wifiEnabled
                                    onClicked: root.openPage("wifi")
                                    CtrlSwitch {
                                        checked: NetworkService.wifiEnabled
                                        onToggled: (v) => NetworkService.setWifiEnabled(v)
                                    }
                                }

                                UI.HubCard {
                                    iconName: NotificationService.dnd ? "bell-off" : "bell"
                                    title: "Do Not Disturb"
                                    subtitle: NotificationService.dnd ? "Popups silenced" : (NotificationService.unreadCount + " unread notifications")
                                    activeHighlight: NotificationService.dnd
                                    onClicked: NotificationService.dnd = !NotificationService.dnd
                                    CtrlSwitch {
                                        checked: NotificationService.dnd
                                        onToggled: (v) => NotificationService.dnd = v
                                    }
                                }

                                UI.HubCard {
                                    iconName: "bolt"
                                    title: "Power Profile"
                                    subtitle: PowerService.powerProfile + " • Battery " + PowerService.batteryPct + "%"
                                    onClicked: PowerService.cyclePowerProfile()
                                    CtrlBtn { text: "Cycle"; ghost: true; enabled: PowerService.powerProfilesAvailable; onClicked: PowerService.cyclePowerProfile() }
                                }

                                UI.HubCard {
                                    iconName: "package-update"
                                    title: "System Updates"
                                    subtitle: PackageService.checking
                                        ? "Checking repositories..."
                                        : (PackageService.updateCount > 0 ? PackageService.updateCount + " updates ready" : "All packages up to date")
                                    activeHighlight: PackageService.updateCount > 0
                                    onClicked: root.openPage("updates")
                                    CtrlBtn { text: "Open"; ghost: true; onClicked: root.openPage("updates") }
                                }
                            }

                            SectionLabel { text: "Quick Settings & Theme" }
                            GridLayout {
                                Layout.fillWidth: true; columns: 3; columnSpacing: 8; rowSpacing: 8
                                enabled: !Theme.wallpaperColorEnabled
                                opacity: Theme.wallpaperColorEnabled ? 0.45 : 1.0
                                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                Repeater {
                                    model: Theme.presetCatalog
                                    delegate: Rectangle {
                                        required property var modelData
                                        readonly property bool active: root.isPresetActive(modelData.name)
                                        Layout.fillWidth: true; height: 74; radius: 10
                                        color: ((!Theme.wallpaperColorEnabled && themeMouse.containsMouse) || active) ? Theme.cardHover : Theme.cardBg
                                        border.width: active ? 2 : 1
                                        border.color: active ? Theme.accent : ((!Theme.wallpaperColorEnabled && themeMouse.containsMouse) ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45) : Theme.borderSubtle)
                                        scale: (!Theme.wallpaperColorEnabled && themeMouse.pressed) ? 0.97 : 1.0
                                        clip: true
                                        Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                        Behavior on border.color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                                        ColumnLayout {
                                            anchors.fill: parent; anchors.margins: 10; spacing: 6
                                            Rectangle {
                                                Layout.fillWidth: true; height: 32; radius: 6; color: modelData.previewBg
                                                border.width: 1; border.color: Theme.borderSubtle
                                                Rectangle { width: 32; height: 6; radius: 3; anchors.top: parent.top; anchors.topMargin: 5; anchors.horizontalCenter: parent.horizontalCenter; color: modelData.previewAccent }
                                            }
                                            Text { Layout.alignment: Qt.AlignHCenter; Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; text: modelData.name; color: Theme.text; font.pixelSize: 11; font.weight: Font.DemiBold }
                                        }
                                        MouseArea {
                                            id: themeMouse
                                            anchors.fill: parent
                                            enabled: !Theme.wallpaperColorEnabled
                                            hoverEnabled: !Theme.wallpaperColorEnabled
                                            cursorShape: Qt.ArrowCursor
                                            onClicked: {
                                                root.selectThemePreset(modelData.name);
                                            }
                                        }
                                    }
                                }
                            }
                            WallpaperLockBanner {
                                message: "Theme presets are disabled while \"Adjust colors based on what you see\" is active — Paithosh is matching colors automatically to your wallpaper."
                            }
                        }
                        }

                        // ==================== 2. SYSTEM ====================
                        Loader {
                            Layout.fillWidth: true
                            Layout.preferredHeight: item ? item.implicitHeight : 0
                            visible: root.currentPage === "system"
                            active: root.currentPage === "system"
                            sourceComponent: ColumnLayout {
                            spacing: 10
                            SectionLabel { text: "System options" }
                            HubCard { iconName: "monitor"; title: "Display"; subtitle: "Resolution, scaling & orientation"; pillText: root.displayRes + " • " + root.displayScale.replace(" (Recommended)", ""); onTriggered: root.openPage("display") }
                            HubCard { iconName: "volume"; title: "Sound & Audio"; subtitle: "PipeWire sinks, input & balance"; pillText: AudioService.muted ? "Muted" : (AudioService.volumePct + "%"); onTriggered: root.openPage("sound") }
                            HubCard {
                                iconName: "keyboard"
                                title: "Input"
                                subtitle: "Keyboard layout, mouse speed & osu! tablet"
                                pillText: InputService.loaded
                                    ? (InputService.primaryLayout.toUpperCase() + " • " + (InputService.accelProfile === "flat" ? "Flat" : "Adaptive"))
                                    : "Devices"
                                onTriggered: root.openPage("input")
                            }
                            HubCard { iconName: "gauge"; title: "Performance"; subtitle: "Motion tuning & lightweight rendering"; pillText: (root.shellState && root.shellState.blatantOptimization) ? "Blatant" : (Theme.reduceMotion ? "Reduced" : "Default"); onTriggered: root.openPage("performance") }
                            HubCard {
                                iconName: "package-update"
                                title: "Updates"
                                subtitle: "System repositories & installed packages"
                                pillText: PackageService.checking
                                    ? "Checking..."
                                    : (PackageService.updating
                                        ? "Updating..."
                                        : (PackageService.updateCount > 0 ? PackageService.updateCount + " Updates Ready" : "Up to date"))
                                onTriggered: root.openPage("updates")
                            }
                            HubCard {
                                iconName: "shield"
                                title: "Backup & Restore"
                                subtitle: "Btrfs system snapshots & /home .pak data backups"
                                pillText: BackupService.busy
                                    ? "Running..."
                                    : (BackupService.stagedRollback
                                        ? "Rollback Staged"
                                        : (BackupService.totalBackupsCount > 0
                                            ? (BackupService.totalBackupsCount + " Saved")
                                            : (BackupService.isBtrfsRoot ? "Btrfs Ready" : "Ready")))
                                onTriggered: root.openPage("backup")
                            }
                            HubCard {
                                iconName: "hard-drive"
                                title: "Storage"
                                subtitle: "File sight breakdown & Shredder cleanup"
                                pillText: StorageService.scanning
                                    ? "Scanning..."
                                    : (StorageService.hasScanned
                                        ? (StorageService.formatBytes(StorageService.usedBytes) + " / " + StorageService.formatBytes(StorageService.totalBytes))
                                        : "Inspect")
                                onTriggered: root.openPage("storage")
                            }
                            HubCard {
                                iconName: "hard-drive"; title: "Accessibility"; subtitle: "Drag window, mouse emulation, recording & assist"
                                pillText: ScreenRecordService.preset === "low" ? "Low Storage" : (ScreenRecordService.preset === "high" ? "High Quality" : (ScreenRecordService.preset === "custom" ? "Custom" : "Standard"))
                                onTriggered: root.openPage("accessibility")
                            }

                            SectionLabel { text: "Session Compositor" }
                            GridLayout {
                                Layout.fillWidth: true
                                columns: 2
                                columnSpacing: 10
                                rowSpacing: 10
                                Repeater {
                                    model: [
                                        { id: "hyprland", name: "Hyprland", desc: "Dynamic tiling • Full visual effects & motion", experimental: false },
                                        { id: "mangowm",  name: "MangoWM",  desc: "Experimental • wlroots + SceneFX tiling • Tag workspaces", experimental: true }
                                    ]
                                    delegate: PresetCard {
                                        required property var modelData
                                        readonly property bool isConfigured: CompositorService.configuredCompositor === modelData.id
                                        readonly property bool isRunningNow: CompositorService.compositorId === modelData.id
                                        readonly property bool isInstalled: Boolean(CompositorService.installedCompositors && CompositorService.installedCompositors[modelData.id])
                                        Layout.fillWidth: true
                                        active: isConfigured
                                        badge: (!isConfigured && modelData.experimental) ? "Experimental" : ""
                                        iconName: "layers"
                                        title: modelData.name
                                        searchKeywords: "session compositor hyprland mangowm mangowc wlroots experimental " + modelData.id
                                        subtitle: isRunningNow
                                            ? (modelData.experimental ? "Active session • Experimental" : "Active session")
                                            : (isConfigured
                                                ? (modelData.experimental ? "Selected • Experimental • Log out to switch" : "Selected • Log out to switch")
                                                : (isInstalled ? "Installed • " + modelData.desc : "Not installed • " + modelData.desc))
                                        onTriggered: {
                                            if (isInstalled) {
                                                CompositorService.setConfiguredCompositor(modelData.id);
                                            } else {
                                                PackageService.installCompositor(modelData.id);
                                            }
                                        }
                                    }
                                }
                            }
                            SettingGroup {
                                visible: CompositorService.configuredCompositor !== CompositorService.compositorId || PackageService.installingDeps
                                SettingRow {
                                    showDivider: false
                                    iconName: "refresh"
                                    title: PackageService.installingDeps
                                        ? "Installing compositor packages..."
                                        : ("Next login will boot " + (CompositorService.configuredCompositor === "mangowm" ? "MangoWM" : "Hyprland"))
                                    subtitle: PackageService.depsError !== ""
                                        ? PackageService.depsError
                                        : "Paisho reads ~/.config/paithosh/session.json on session start."
                                    searchKeywords: "session compositor hyprland mangowm wlroots relogin switch"
                                    CtrlBtn {
                                        visible: !PackageService.installingDeps && CompositorService.configuredCompositor !== CompositorService.compositorId
                                        text: "Log Out to Switch"
                                        onClicked: root.shellState.requestSessionAction("logout", false)
                                    }
                                }
                            }
                            SectionLabel { text: "Nearby settings" }
                            SettingGroup {
                                SettingRow {
                                    showDivider: false; iconName: "volume"; title: "Master Volume"; subtitle: "Quick output level for default PipeWire sink"
                                    CtrlSlider { from: 0; to: 100; value: AudioService.volumePct; unit: "%"; onMoved: (v) => AudioService.setVolume(v, false) }
                                }
                                SettingRow {
                                    iconName: "bolt"; title: "Power mode"; subtitle: "Tune CPU governor and thermal profile"
                                    CtrlSelect { options: ["Power save", "Balanced", "Performance"]; currentText: PowerService.powerProfile; onSelected: (v) => PowerService.setPowerProfile(v) }
                                }
                                SettingRow {
                                    iconName: "bell-off"; title: "Do Not Disturb"; subtitle: "Silence popups on the Dynamic Island status bar"
                                    CtrlSwitch { checked: NotificationService.dnd; onToggled: (v) => NotificationService.dnd = v }
                                }
                                SettingRow {
                                    iconName: "refresh"; title: "Reload Shell"; subtitle: "Smoothly reload Quickshell and " + CompositorService.compositorLabel + " config"
                                    searchKeywords: "reload shell restart quickshell qs hyprctl mmsg"
                                    CtrlBtn {
                                        text: root.shellState.reloadPhase !== "idle" ? "Reloading…" : "Reload"
                                        ghost: true
                                        enabled: root.shellState.reloadPhase === "idle"
                                        onClicked: root.shellState.requestShellReload({
                                            reloadHyprland: true,
                                            hard: false,
                                            reason: "Shell Reloaded"
                                        })
                                    }
                                }
                                SettingRow {
                                    iconName: "sparkles"
                                    title: "Oh my god, this shell too bloated"
                                    subtitle: "\u201CLet go of your illusions and return to the world that is the case.\u201D"
                                    searchKeywords: "oh my god this shell too bloated gc garbage collect ram memory bloat subahibi purge clean"
                                    Text {
                                        visible: opacity > 0.01
                                        opacity: root.shellState.gcLastSummary !== "" ? 1.0 : 0.0
                                        text: root.shellState.gcLastSummary
                                        color: root.shellState.gcLastFreedMb >= 0.1 ? Theme.ok : Theme.textMuted
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                        Layout.maximumWidth: 210
                                        elide: Text.ElideRight
                                        Behavior on opacity {
                                            enabled: !Theme.reduceMotion
                                            NumberAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic }
                                        }
                                        Behavior on color {
                                            enabled: !Theme.reduceMotion
                                            ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic }
                                        }
                                    }
                                    CtrlBtn {
                                        text: root.shellState.gcRunning ? "Purging…" : "Purge"
                                        ghost: true
                                        enabled: !root.shellState.gcRunning
                                        onClicked: root.shellState.requestShellGc()
                                    }
                                }
                                SettingRow {
                                    iconName: "eye"; title: "Can i see inside?"; subtitle: "Do you want to see?"
                                    searchKeywords: "can i see inside blackspace fallback recovery paisho preview omori"
                                    CtrlBtn {
                                        text: root.shellState.blackspacePreviewOpen ? "Open…" : "Open"
                                        ghost: true
                                        enabled: !root.shellState.blackspacePreviewOpen
                                        onClicked: root.shellState.openBlackspacePreview()
                                    }
                                }
                            }
                        }
                        }

                        // ==================== 2b. ACCESSIBILITY ====================
                        Loader {
                            id: accessibilityPageLoader
                            Layout.fillWidth: true
                            Layout.preferredHeight: item ? item.implicitHeight : 0
                            visible: root.currentPage === "accessibility"
                            active: root.currentPage === "accessibility"
                            function ensureSource() {
                                if (active && source.toString() === "") {
                                    setSource("AccessibilitySettingsPage.qml", {
                                        shellState: root.shellState,
                                        selectMenu: settingsSelectMenu,
                                        menuRoot: root
                                    });
                                }
                            }
                            Component.onCompleted: ensureSource()
                            onActiveChanged: ensureSource()
                        }
                        Connections {
                            target: accessibilityPageLoader.item
                            function onOpenPageRequested(page) {
                                root.openPage(page);
                            }
                        }

                        // ==================== 3. DISPLAY ====================
                        Loader {
                            Layout.fillWidth: true
                            Layout.preferredHeight: item ? item.implicitHeight : 0
                            visible: root.currentPage === "display"
                            active: root.currentPage === "display"
                            sourceComponent: ColumnLayout {
                            id: displayPage
                            spacing: 10

                            readonly property var physicalMonitors: {
                                const list = [];
                                const details = CompositorService.monitorDetails || [];
                                for (let i = 0; i < details.length; ++i) {
                                    if (details[i].name !== "PAITHOSH-VIRTUAL") list.push(details[i]);
                                }
                                if (list.length === 0) {
                                    list.push({ name: root.activeMonitorName || "eDP-1", width: 1920, height: 1080, refreshRate: 60 });
                                }
                                return list;
                            }
                            readonly property var physicalMonitorNames: {
                                const names = [];
                                for (let i = 0; i < physicalMonitors.length; ++i) {
                                    if (physicalMonitors[i].name) names.push(physicalMonitors[i].name);
                                }
                                return names.length > 0 ? names : ["eDP-1"];
                            }
                            readonly property bool hasExternalPhysical: physicalMonitors.length > 1
                            readonly property bool showSecondaryDisplay: hasExternalPhysical || RemoteDesktopService.virtualActive
                            readonly property bool isVirtualSelected: RemoteDesktopService.virtualActive && root.selectedDisplayKey === "__virtual__"
                            readonly property bool showPendingActions: !isVirtualSelected && root.hasPendingDisplayChanges
                            readonly property string primaryName: {
                                const pref = CompositorService.primaryScreenName;
                                if (pref !== "" && physicalMonitorNames.indexOf(pref) !== -1) return pref;
                                return physicalMonitorNames[0] || "eDP-1";
                            }
                            readonly property var secondaryPhysical: {
                                for (let i = 0; i < physicalMonitors.length; ++i) {
                                    if (physicalMonitors[i].name !== primaryName) return physicalMonitors[i];
                                }
                                return null;
                            }
                            readonly property string secondaryLabel: hasExternalPhysical
                                ? ((secondaryPhysical && secondaryPhysical.name) ? secondaryPhysical.name : "External")
                                : "Virtual"
                            readonly property string activeArrangementMode: (!hasExternalPhysical || isVirtualSelected)
                                ? RemoteDesktopService.vdLayoutMode
                                : CompositorService.previewMonitorMode
                            readonly property string summaryText: isVirtualSelected
                                ? ("Virtual • " + (RemoteDesktopService.vdResolutionMode === "auto" ? "Match Client" : (RemoteDesktopService.vdResolution.replace("x", " × ") + " • " + RemoteDesktopService.vdRefreshRate + " Hz")) + " • " + virtualScaleLabel(RemoteDesktopService.vdScale))
                                : (root.activeMonitorName + " • " + root.draftDisplayRes + " • " + root.draftDisplayRefreshRate + " • " + root.draftDisplayScale.replace(" (Recommended)", ""))

                            Connections {
                                target: RemoteDesktopService
                                function onVirtualActiveChanged() {
                                    if (!RemoteDesktopService.virtualActive && root.selectedDisplayKey === "__virtual__") {
                                        root.selectDisplay(displayPage.primaryName);
                                    }
                                }
                            }

                            function arrangementLabel(mode) {
                                switch (mode) {
                                    case "extend-left": return "Extend Left";
                                    case "extend-up": return "Extend Above";
                                    case "extend-down": return "Extend Below";
                                    case "mirror": return "Mirror";
                                    case "ext-only": return "External Only";
                                    default: return "Extend Right";
                                }
                            }
                            function arrangementKeyFromLabel(lbl) {
                                switch (lbl) {
                                    case "Extend Left": return "extend-left";
                                    case "Extend Above": return "extend-up";
                                    case "Extend Below": return "extend-down";
                                    case "Mirror": return "mirror";
                                    case "External Only": return "ext-only";
                                    default: return "extend-right";
                                }
                            }
                            function virtualScaleLabel(sc) {
                                if (Math.abs(sc - 1.25) < 0.05) return "125%";
                                if (Math.abs(sc - 1.5) < 0.05) return "150%";
                                if (Math.abs(sc - 2.0) < 0.05) return "200%";
                                return "100%";
                            }

                            // Inline spec readout & draft action bar (no layout jump on pending changes)
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 30
                                spacing: 8

                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: displayPage.showPendingActions ? (displayPage.summaryText + " • Draft") : displayPage.summaryText
                                    color: displayPage.showPendingActions ? Theme.accent : Theme.textSub
                                    font.family: Theme.fontMono
                                    font.pixelSize: 11
                                    font.weight: Font.Medium
                                    elide: Text.ElideRight
                                    Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                }

                                RowLayout {
                                    spacing: 6
                                    opacity: displayPage.showPendingActions ? 1.0 : 0.0
                                    visible: opacity > 0.01
                                    scale: displayPage.showPendingActions ? 1.0 : 0.96
                                    Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                    Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                    CtrlBtn {
                                        text: "Reset"
                                        ghost: true
                                        enabled: root.hasPendingDisplayChanges
                                        onClicked: root.resetDisplayDraft()
                                    }

                                    CtrlBtn {
                                        text: "Apply"
                                        iconName: "check"
                                        enabled: root.hasPendingDisplayChanges
                                        onClicked: root.applyDisplayChange()
                                    }
                                }
                            }

                            // 1. Compact Live Monitor Stage
                            SettingGroup {
                                Item {
                                    Layout.fillWidth: true
                                    implicitHeight: 168
                                    clip: true

                                    Item {
                                        id: monitorStage
                                        anchors.fill: parent
                                        anchors.margins: 12

                                        readonly property bool dualMode: displayPage.showSecondaryDisplay
                                        readonly property string mode: displayPage.activeArrangementMode
                                        readonly property bool isVert: dualMode && (mode === "extend-up" || mode === "extend-down")
                                        readonly property bool isMirror: dualMode && (mode === "mirror")
                                        readonly property real pW: !dualMode
                                            ? (root.draftDisplayOrient === "Portrait" ? 80 : Math.min(width - 24, 224))
                                            : ((!displayPage.isVirtualSelected && root.draftDisplayOrient === "Portrait") ? 66 : (isVert ? 138 : 156))
                                        readonly property real pH: !dualMode
                                            ? (root.draftDisplayOrient === "Portrait" ? Math.min(height - 4, 138) : Math.min(height - 8, 126))
                                            : ((!displayPage.isVirtualSelected && root.draftDisplayOrient === "Portrait") ? 108 : (isVert ? 64 : 94))
                                        readonly property real sW: (displayPage.isVirtualSelected && RemoteDesktopService.vdOrientation === "portrait") ? 58 : (isVert ? 126 : 130)
                                        readonly property real sH: (displayPage.isVirtualSelected && RemoteDesktopService.vdOrientation === "portrait") ? 96 : (isVert ? 58 : 78)
                                        readonly property real gap: 10
                                        readonly property real totalW: !dualMode ? pW : (isMirror ? Math.max(pW, sW) + 14 : (isVert ? Math.max(pW, sW) : (pW + gap + sW)))
                                        readonly property real totalH: !dualMode ? pH : (isMirror ? Math.max(pH, sH) + 12 : (isVert ? (pH + gap + sH) : Math.max(pH, sH)))
                                        readonly property real baseX: Math.round((width - totalW) / 2)
                                        readonly property real baseY: Math.round((height - totalH) / 2)

                                        // Primary Monitor Card
                                        Rectangle {
                                            id: displayMonitorFrame
                                            readonly property bool selected: !displayPage.isVirtualSelected && (root.activeMonitorName === displayPage.primaryName || !displayPage.hasExternalPhysical)
                                            x: !monitorStage.dualMode
                                                ? Math.round((monitorStage.width - width) / 2)
                                                : (monitorStage.mode === "extend-left"
                                                    ? (monitorStage.baseX + monitorStage.sW + monitorStage.gap)
                                                    : (monitorStage.isVert ? Math.round((monitorStage.width - width) / 2) : monitorStage.baseX))
                                            y: !monitorStage.dualMode
                                                ? Math.round((monitorStage.height - height) / 2)
                                                : (monitorStage.mode === "extend-up"
                                                    ? (monitorStage.baseY + monitorStage.sH + monitorStage.gap)
                                                    : (monitorStage.isVert ? monitorStage.baseY : Math.round((monitorStage.height - height) / 2)))
                                            width: monitorStage.pW
                                            height: monitorStage.pH
                                            radius: Math.max(6, Math.min(12, CompositorService.cornerRounding * 0.45))
                                            color: Theme.cardBg
                                            border.width: selected ? 2 : 1
                                            border.color: selected ? Theme.accent : Theme.borderSubtle
                                            clip: true
                                            scale: priMouse.pressed ? 0.97 : 1.0
                                            z: selected ? 2 : 1

                                            Behavior on x { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                                            Behavior on y { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                                            Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                                            Behavior on height { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                                            Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                            ThemeGradientFill {
                                                anchors.fill: parent
                                                cornerRadius: parent.radius
                                                enabled: Theme.surfaceGradientEnabled
                                                color1: Theme.surfaceBg
                                                colorMid: Theme.surfaceBgMid
                                                color2: Theme.surfaceBg2
                                                angle: Theme.gradientAngle
                                            }

                                            Image {
                                                anchors.fill: parent
                                                source: (typeof bgLayer !== "undefined") ? bgLayer.currentWallpaperPreviewUrl : ""
                                                fillMode: Image.PreserveAspectCrop
                                                asynchronous: true; smooth: true
                                                sourceSize.width: 480; sourceSize.height: 270
                                                opacity: (!Theme.wallpapersDisabled && status === Image.Ready) ? 0.85 : 0.0
                                                visible: opacity > 0.002
                                            }

                                            Rectangle {
                                                id: displayPreviewIsland
                                                readonly property bool isBottomPreview: (root.shellState ? root.shellState.barPosition : root.barPosition) === "bottom"
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                y: isBottomPreview ? (parent.height - height - 5) : 5
                                                width: Math.min(parent.width - 16, 62)
                                                height: 9; radius: 4.5
                                                color: Theme.pillBg
                                                border.width: 1; border.color: Theme.borderSubtle
                                            }

                                            ColumnLayout {
                                                anchors.centerIn: parent
                                                spacing: 3
                                                Rectangle {
                                                    Layout.alignment: Qt.AlignHCenter
                                                    height: 20; radius: 6; width: priLbl.implicitWidth + 14; clip: true
                                                    color: Qt.rgba(Theme.pillBg.r, Theme.pillBg.g, Theme.pillBg.b, 0.84)
                                                    border.width: 1; border.color: Theme.borderSubtle
                                                    Text {
                                                        id: priLbl
                                                        anchors.centerIn: parent
                                                        text: "1 • " + displayPage.primaryName
                                                        color: Theme.text
                                                        font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.DemiBold
                                                    }
                                                }
                                                Rectangle {
                                                    Layout.alignment: Qt.AlignHCenter
                                                    height: 15; radius: 4; width: priTag.implicitWidth + 10; clip: true
                                                    color: Qt.rgba(Theme.pillBg.r, Theme.pillBg.g, Theme.pillBg.b, 0.68)
                                                    Text {
                                                        id: priTag
                                                        anchors.centerIn: parent
                                                        text: "Primary"
                                                        color: Theme.textSub
                                                        font.family: Theme.fontSans; font.pixelSize: 9; font.weight: Font.Medium
                                                    }
                                                }
                                            }

                                            MouseArea {
                                                id: priMouse
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: root.selectDisplay(displayPage.primaryName)
                                            }
                                        }

                                        // Secondary Display Card (external physical monitor OR active Moonlight virtual display)
                                        Rectangle {
                                            id: secondaryMonitorFrame
                                            visible: opacity > 0.01
                                            opacity: monitorStage.dualMode ? 1.0 : 0.0
                                            readonly property bool selected: displayPage.hasExternalPhysical
                                                ? (!displayPage.isVirtualSelected && displayPage.secondaryPhysical && root.activeMonitorName === displayPage.secondaryPhysical.name)
                                                : displayPage.isVirtualSelected
                                            x: monitorStage.mode === "extend-left"
                                                ? monitorStage.baseX
                                                : (monitorStage.isMirror
                                                    ? (displayMonitorFrame.x + 14)
                                                    : (monitorStage.isVert
                                                        ? Math.round((monitorStage.width - width) / 2)
                                                        : (monitorStage.baseX + monitorStage.pW + monitorStage.gap)))
                                            y: monitorStage.mode === "extend-up"
                                                ? monitorStage.baseY
                                                : (monitorStage.mode === "extend-down"
                                                    ? (monitorStage.baseY + monitorStage.pH + monitorStage.gap)
                                                    : (monitorStage.isMirror
                                                        ? (displayMonitorFrame.y + 12)
                                                        : Math.round((monitorStage.height - height) / 2)))
                                            width: monitorStage.sW
                                            height: monitorStage.sH
                                            radius: Math.max(6, Math.min(12, CompositorService.cornerRounding * 0.45))
                                            color: selected ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.12) : Theme.surfaceRaised
                                            border.width: selected ? 2 : 1
                                            border.color: selected ? Theme.accent : Theme.borderSubtle
                                            clip: true
                                            scale: secMouse.pressed ? 0.97 : 1.0
                                            z: selected ? 2 : 1

                                            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                            Behavior on x { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                                            Behavior on y { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                                            Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                                            Behavior on height { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                                            Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                            ColumnLayout {
                                                anchors.centerIn: parent
                                                spacing: 2
                                                width: parent.width - 12
                                                SvgIcon {
                                                    Layout.alignment: Qt.AlignHCenter
                                                    sourceName: displayPage.hasExternalPhysical ? "monitor" : "tablet"
                                                    iconSize: 14
                                                    color: secondaryMonitorFrame.selected ? Theme.accent : Theme.textSub
                                                }
                                                Text {
                                                    Layout.fillWidth: true; Layout.minimumWidth: 0
                                                    horizontalAlignment: Text.AlignHCenter
                                                    text: "2 • " + displayPage.secondaryLabel
                                                    color: Theme.text
                                                    font.family: Theme.fontMono; font.pixelSize: 9; font.weight: Font.DemiBold
                                                    elide: Text.ElideRight
                                                }
                                                Text {
                                                    Layout.fillWidth: true; Layout.minimumWidth: 0
                                                    horizontalAlignment: Text.AlignHCenter
                                                    visible: !displayPage.hasExternalPhysical
                                                    text: RemoteDesktopService.virtualActive ? "Moonlight" : "Standby"
                                                    color: RemoteDesktopService.virtualActive ? Theme.accent : Theme.textMuted
                                                    font.family: Theme.fontSans; font.pixelSize: 9
                                                    elide: Text.ElideRight
                                                }
                                            }

                                            MouseArea {
                                                id: secMouse
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    if (displayPage.hasExternalPhysical && displayPage.secondaryPhysical) {
                                                        root.selectDisplay(displayPage.secondaryPhysical.name);
                                                    } else {
                                                        root.selectDisplay("__virtual__");
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Dual / Virtual inline arrangement footer inside the stage card
                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: displayPage.showSecondaryDisplay ? 44 : 0
                                    opacity: displayPage.showSecondaryDisplay ? 1.0 : 0.0
                                    visible: Layout.preferredHeight > 0.5
                                    color: Qt.rgba(Theme.pillBg.r, Theme.pillBg.g, Theme.pillBg.b, 0.38)
                                    clip: true
                                    Behavior on Layout.preferredHeight { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                    Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

                                    Rectangle {
                                        anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                                        height: 1; color: Theme.borderSubtle
                                    }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 14; anchors.rightMargin: 12
                                        spacing: 10

                                        Text {
                                            Layout.fillWidth: true; Layout.minimumWidth: 0
                                            text: "Click a display above to configure it"
                                            color: Theme.textMuted
                                            font.family: Theme.fontSans
                                            font.pixelSize: 11
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            text: "Arrangement"
                                            color: Theme.textSub
                                            font.family: Theme.fontSans
                                            font.pixelSize: 11
                                        }

                                        CtrlSelect {
                                            Layout.preferredWidth: 144
                                            options: displayPage.isVirtualSelected
                                                ? ["Extend Right", "Extend Left", "Extend Above", "Extend Below", "Mirror"]
                                                : ["Extend Right", "Extend Left", "Extend Above", "Extend Below", "Mirror", "External Only"]
                                            currentText: displayPage.arrangementLabel(displayPage.activeArrangementMode)
                                            onSelected: (v) => {
                                                if (displayPage.isVirtualSelected) {
                                                    RemoteDesktopService.vdLayoutMode = displayPage.arrangementKeyFromLabel(v);
                                                    RemoteDesktopService.applyConfig(false);
                                                } else {
                                                    CompositorService.applyMonitorLayout(displayPage.arrangementKeyFromLabel(v));
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // 2. Compact Brightness Strip (built-in panel only)
                            SettingGroup {
                                visible: !displayPage.isVirtualSelected && root.activeMonitorName.indexOf("eDP") === 0
                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 14
                                    Layout.rightMargin: 14
                                    Layout.topMargin: 10
                                    Layout.bottomMargin: 10
                                    spacing: 12

                                    SvgIcon {
                                        sourceName: "sun"
                                        iconSize: 16
                                        color: Theme.textSub
                                    }

                                    Text {
                                        text: "Brightness"
                                        color: Theme.text
                                        font.family: Theme.fontSans
                                        font.pixelSize: 12
                                        font.weight: Font.Medium
                                    }

                                    CtrlSlider {
                                        Layout.fillWidth: true
                                        fillSlider: true
                                        from: 10; to: 100
                                        value: BrightnessService.brightnessPct
                                        unit: "%"
                                        onMoved: (v) => BrightnessService.setBrightness(v, false)
                                    }
                                }
                            }

                            // 3. Scale & Layout (Option B: clean inline rows with dropdowns + Hyprland-valid scaling)
                            SettingGroup {
                                visible: !displayPage.isVirtualSelected

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0

                                    // Scale
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.leftMargin: 14; Layout.rightMargin: 14
                                        Layout.topMargin: 10; Layout.bottomMargin: 10
                                        spacing: 12

                                        Text {
                                            Layout.fillWidth: true; Layout.minimumWidth: 0
                                            text: "Scale"
                                            color: Theme.text
                                            font.family: Theme.fontSans; font.pixelSize: 12; font.weight: Font.Medium
                                            elide: Text.ElideRight
                                        }

                                        CtrlSelect {
                                            Layout.preferredWidth: 196
                                            options: root.displayScaleOptions
                                            currentText: root.draftDisplayScale
                                            onSelected: (v) => { root.draftDisplayScale = v; }
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; height: 1; color: Theme.borderSubtle }

                                    // Resolution
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.leftMargin: 14; Layout.rightMargin: 14
                                        Layout.topMargin: 10; Layout.bottomMargin: 10
                                        spacing: 12

                                        Text {
                                            Layout.fillWidth: true; Layout.minimumWidth: 0
                                            text: "Resolution"
                                            color: Theme.text
                                            font.family: Theme.fontSans; font.pixelSize: 12; font.weight: Font.Medium
                                            elide: Text.ElideRight
                                        }

                                        CtrlSelect {
                                            Layout.preferredWidth: 196
                                            options: root.displayResOptions
                                            currentText: root.draftDisplayRes
                                            onSelected: (v) => {
                                                root.draftDisplayRes = v;
                                                root.updateRefreshOptionsForRes(v, 0, true);
                                                root.updateScaleOptionsForRes(v, true);
                                            }
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; height: 1; color: Theme.borderSubtle }

                                    // Refresh rate
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.leftMargin: 14; Layout.rightMargin: 14
                                        Layout.topMargin: 10; Layout.bottomMargin: 10
                                        spacing: 12

                                        Text {
                                            Layout.fillWidth: true; Layout.minimumWidth: 0
                                            text: "Refresh rate"
                                            color: Theme.text
                                            font.family: Theme.fontSans; font.pixelSize: 12; font.weight: Font.Medium
                                            elide: Text.ElideRight
                                        }

                                        CtrlSelect {
                                            Layout.preferredWidth: 196
                                            options: root.displayRefreshOptions
                                            currentText: root.draftDisplayRefreshRate
                                            onSelected: (v) => { root.draftDisplayRefreshRate = v; }
                                        }
                                    }

                                    Rectangle { Layout.fillWidth: true; height: 1; color: Theme.borderSubtle }

                                    // Orientation
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.leftMargin: 14; Layout.rightMargin: 14
                                        Layout.topMargin: 10; Layout.bottomMargin: 10
                                        spacing: 12

                                        Text {
                                            Layout.fillWidth: true; Layout.minimumWidth: 0
                                            text: "Orientation"
                                            color: Theme.text
                                            font.family: Theme.fontSans; font.pixelSize: 12; font.weight: Font.Medium
                                            elide: Text.ElideRight
                                        }

                                        CtrlSelect {
                                            Layout.preferredWidth: 196
                                            options: ["Landscape", "Portrait"]
                                            currentText: root.draftDisplayOrient
                                            onSelected: (v) => { root.draftDisplayOrient = v; }
                                        }
                                    }

                                    // Primary screen selector (only shown when 2+ physical monitors are connected)
                                    Rectangle {
                                        Layout.fillWidth: true
                                        height: 1
                                        color: Theme.borderSubtle
                                        visible: displayPage.hasExternalPhysical
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.leftMargin: 14; Layout.rightMargin: 14
                                        Layout.topMargin: 10; Layout.bottomMargin: 10
                                        spacing: 12
                                        visible: displayPage.hasExternalPhysical

                                        Text {
                                            Layout.fillWidth: true; Layout.minimumWidth: 0
                                            text: "Primary display"
                                            color: Theme.text
                                            font.family: Theme.fontSans; font.pixelSize: 12; font.weight: Font.Medium
                                            elide: Text.ElideRight
                                        }

                                        CtrlSelect {
                                            Layout.preferredWidth: 196
                                            options: displayPage.physicalMonitorNames
                                            currentText: displayPage.primaryName
                                            onSelected: (v) => CompositorService.setPrimaryScreen(v)
                                        }
                                    }
                                }
                            }

                            // 4. Virtual Display (Remote Desktop 2nd Screen) Settings
                            SettingGroup {
                                visible: displayPage.isVirtualSelected

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.margins: 14
                                    spacing: 12

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        ColumnLayout {
                                            Layout.fillWidth: true; Layout.minimumWidth: 0
                                            spacing: 2
                                            Text {
                                                Layout.fillWidth: true; Layout.minimumWidth: 0
                                                text: "Virtual display"
                                                color: Theme.text
                                                font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.DemiBold
                                                elide: Text.ElideRight
                                            }
                                            Text {
                                                Layout.fillWidth: true; Layout.minimumWidth: 0
                                                text: RemoteDesktopService.virtualActive
                                                    ? ("Active • " + (RemoteDesktopService.virtualMode || "Connected"))
                                                    : "Standby — created automatically when Moonlight connects"
                                                color: Theme.textSub
                                                font.family: Theme.fontSans; font.pixelSize: 11
                                                elide: Text.ElideRight
                                            }
                                        }
                                        CtrlBtn {
                                            text: "Remote Settings"
                                            ghost: true
                                            onClicked: root.openPage("accessibility")
                                        }
                                    }

                                    GridLayout {
                                        Layout.fillWidth: true
                                        columns: 2
                                        columnSpacing: 12
                                        rowSpacing: 10

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 5
                                            Text {
                                                text: "Resolution mode"
                                                color: Theme.textSub
                                                font.family: Theme.fontSans; font.pixelSize: 11
                                            }
                                            CtrlSelect {
                                                Layout.fillWidth: true
                                                options: ["Match client (Auto)", "Fixed resolution"]
                                                currentText: RemoteDesktopService.vdResolutionMode === "fixed" ? "Fixed resolution" : "Match client (Auto)"
                                                onSelected: (v) => {
                                                    RemoteDesktopService.vdResolutionMode = (v === "Fixed resolution") ? "fixed" : "auto";
                                                    RemoteDesktopService.applyConfig(false);
                                                }
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 5
                                            Text {
                                                text: "Scale"
                                                color: Theme.textSub
                                                font.family: Theme.fontSans; font.pixelSize: 11
                                            }
                                            CtrlSelect {
                                                Layout.fillWidth: true
                                                options: ["100%", "125%", "150%", "200%"]
                                                currentText: displayPage.virtualScaleLabel(RemoteDesktopService.vdScale)
                                                onSelected: (v) => {
                                                    const n = parseFloat(v);
                                                    RemoteDesktopService.vdScale = isNaN(n) ? 1.0 : (n / 100.0);
                                                    RemoteDesktopService.applyConfig(false);
                                                }
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 5
                                            Text {
                                                text: "Orientation"
                                                color: Theme.textSub
                                                font.family: Theme.fontSans; font.pixelSize: 11
                                            }
                                            CtrlSelect {
                                                Layout.fillWidth: true
                                                options: ["Landscape", "Portrait"]
                                                currentText: RemoteDesktopService.vdOrientation === "portrait" ? "Portrait" : "Landscape"
                                                onSelected: (v) => {
                                                    RemoteDesktopService.vdOrientation = (v === "Portrait") ? "portrait" : "landscape";
                                                    RemoteDesktopService.applyConfig(false);
                                                }
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 5
                                            visible: RemoteDesktopService.vdResolutionMode === "fixed"
                                            Text {
                                                text: "Virtual resolution"
                                                color: Theme.textSub
                                                font.family: Theme.fontSans; font.pixelSize: 11
                                            }
                                            CtrlSelect {
                                                Layout.fillWidth: true
                                                options: ["2560 × 1440", "1920 × 1200", "1920 × 1080", "1600 × 900", "1280 × 720"]
                                                currentText: RemoteDesktopService.vdResolution.replace("x", " × ")
                                                onSelected: (v) => {
                                                    RemoteDesktopService.vdResolution = v.replace(" × ", "x");
                                                    RemoteDesktopService.applyConfig(false);
                                                }
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 5
                                            visible: RemoteDesktopService.vdResolutionMode === "fixed"
                                            Text {
                                                text: "Virtual refresh rate"
                                                color: Theme.textSub
                                                font.family: Theme.fontSans; font.pixelSize: 11
                                            }
                                            CtrlSelect {
                                                Layout.fillWidth: true
                                                options: ["30 Hz", "60 Hz", "90 Hz", "120 Hz"]
                                                currentText: RemoteDesktopService.vdRefreshRate + " Hz"
                                                onSelected: (v) => {
                                                    RemoteDesktopService.vdRefreshRate = parseInt(v, 10) || 60;
                                                    RemoteDesktopService.applyConfig(false);
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        }

                        // ==================== 4. SOUND ====================
                        Loader {
                            Layout.fillWidth: true
                            Layout.preferredHeight: item ? item.implicitHeight : 0
                            visible: root.currentPage === "sound"
                            active: root.currentPage === "sound"
                            sourceComponent: ColumnLayout {
                            spacing: 12

                            // Output (Default Sink + All Output Devices)
                            SettingGroup {
                                SettingRow {
                                    showDivider: false
                                    iconName: AudioService.muted ? "volume-x" : "volume"
                                    title: "Output"
                                    subtitle: AudioService.hasLiveSink
                                        ? (AudioService.deviceDisplayName(AudioService.sink) + " • " + (AudioService.muted ? "Muted" : (AudioService.volumePct + "%")))
                                        : "No default output device"
                                    CtrlSwitch {
                                        checked: !AudioService.muted
                                        enabled: AudioService.hasLiveSink
                                        onToggled: (_) => AudioService.toggleMute()
                                    }
                                }
                                SettingRow {
                                    iconName: "volume"
                                    title: "Output volume"
                                    subtitle: "Master playback volume"
                                    CtrlSlider {
                                        from: 0; to: 100
                                        value: AudioService.volumePct
                                        unit: "%"
                                        onMoved: (v) => AudioService.setVolume(v, false)
                                    }
                                }
                                SettingRow {
                                    iconName: "sliders"
                                    title: "Loudness normalization"
                                    subtitle: !AudioService.normalizeAvailable
                                        ? "Audio limiter unavailable"
                                        : (AudioService.normalizeError !== ""
                                            ? AudioService.normalizeError
                                            : "Balances loud spikes and quiet audio across all volumes")
                                    searchKeywords: "normalization loud volume limiter compressor spike anti-startle night"
                                    CtrlSwitch {
                                        checked: AudioService.normalizeEnabled
                                        enabled: (AudioService.normalizeAvailable && AudioService.hasLiveSink) || AudioService.normalizeEnabled
                                        onToggled: (v) => AudioService.setNormalizeEnabled(v)
                                    }
                                }
                                SettingRow {
                                    iconName: "volume"
                                    title: "Normalization ceiling"
                                    subtitle: "Maximum peak ceiling • " + AudioService.normalizeLimitDb + " dB"
                                    searchKeywords: "normalization ceiling limit db threshold loud"
                                    CtrlSlider {
                                        from: -20; to: -3
                                        value: AudioService.normalizeLimitDb
                                        unit: " dB"
                                        enabled: AudioService.normalizeEnabled && AudioService.normalizeAvailable
                                        opacity: (AudioService.normalizeEnabled && AudioService.normalizeAvailable) ? 1.0 : 0.45
                                        Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                        onMoved: (v) => AudioService.setNormalizeLimitDb(v)
                                    }
                                }
                            }

                            // System Sound (Independent SFX Volume)
                            SettingGroup {
                                SettingRow {
                                    showDivider: false
                                    iconName: (!SoundService.enabled || SoundService.volumePct === 0) ? "bell-off" : "bell"
                                    title: "System Sound"
                                    subtitle: SoundService.enabled
                                        ? ("UI & alert effects • " + SoundService.volumePct + "%")
                                        : "Muted • Independent from app audio"
                                    searchKeywords: "system sound sfx effects ui notification alert volume mute"
                                    CtrlSwitch {
                                        checked: SoundService.enabled
                                        onToggled: (v) => SoundService.setEnabled(v)
                                    }
                                }
                                SettingRow {
                                    iconName: "sliders"
                                    title: "System sound volume"
                                    subtitle: "Independent SFX level for UI, alerts & feedback"
                                    searchKeywords: "system sound sfx volume slider effects ui independent"
                                    RowLayout {
                                        spacing: 8
                                        CtrlBtn {
                                            text: "Test"
                                            ghost: true
                                            enabled: SoundService.enabled && SoundService.volumePct > 0
                                            onClicked: SoundService.playSystemPreview(true)
                                        }
                                        CtrlSlider {
                                            from: 0; to: 100
                                            value: SoundService.volumePct
                                            unit: "%"
                                            enabled: SoundService.enabled
                                            opacity: SoundService.enabled ? 1.0 : 0.45
                                            Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                            onMoved: (v) => {
                                                SoundService.setVolumePct(v);
                                                SoundService.playSystemPreview(false);
                                            }
                                        }
                                    }
                                }
                            }

                            SettingGroup {
                                SettingRow {
                                    showDivider: false
                                    iconName: "headphones"
                                    title: "Output devices"
                                    subtitle: AudioService.outputDevices.length + (AudioService.outputDevices.length === 1 ? " device available" : " devices available")
                                }
                                Repeater {
                                    model: AudioService.outputDevices
                                    delegate: SettingRow {
                                        required property var modelData
                                        readonly property bool isDefault: AudioService.sink && modelData.id === AudioService.sink.id
                                        readonly property bool devMuted: AudioService.isDeviceMuted(modelData)
                                        readonly property int devVol: AudioService.deviceVolumePct(modelData)
                                        iconName: isDefault ? "circle-dot" : "circle"
                                        title: AudioService.deviceDisplayName(modelData)
                                        subtitle: (isDefault ? "Default • " : "") + (devMuted ? "Muted" : (devVol + "%"))
                                        RowLayout {
                                            spacing: 8
                                            CtrlBtn {
                                                text: isDefault ? "Default" : "Use"
                                                ghost: isDefault
                                                enabled: !isDefault
                                                onClicked: AudioService.setDefaultOutput(modelData)
                                            }
                                            CtrlBtn {
                                                text: devMuted ? "Unmute" : "Mute"
                                                ghost: !devMuted
                                                onClicked: AudioService.toggleDeviceMute(modelData)
                                            }
                                            CtrlSlider {
                                                Layout.preferredWidth: 150
                                                from: 0; to: 100
                                                value: devVol
                                                unit: "%"
                                                onMoved: (v) => AudioService.setDeviceVolume(modelData, v)
                                            }
                                        }
                                    }
                                }
                                SettingRow {
                                    visible: AudioService.outputDevices.length === 0
                                    iconName: "minus"
                                    title: "No output devices found"
                                    subtitle: "Connect speakers or headphones"
                                }
                            }

                            // Applications (Per-App Playback Streams)
                            SettingGroup {
                                SettingRow {
                                    showDivider: false
                                    iconName: "volume"
                                    title: "Applications"
                                    subtitle: AudioService.appPlaybackStreams.length === 0
                                        ? "No active audio streams"
                                        : (AudioService.appPlaybackStreams.length + (AudioService.appPlaybackStreams.length === 1 ? " app playing" : " apps playing"))
                                    searchKeywords: "application app volume mixer stream playback per-app"
                                }
                                Repeater {
                                    model: AudioService.appPlaybackStreams
                                    delegate: SettingRow {
                                        required property var modelData
                                        readonly property bool appMuted: AudioService.isDeviceMuted(modelData)
                                        readonly property int appVol: AudioService.deviceVolumePct(modelData)
                                        readonly property string appName: AudioService.streamAppName(modelData)
                                        readonly property string mediaName: AudioService.streamMediaName(modelData)
                                        iconName: "music"
                                        title: appName
                                        subtitle: (mediaName !== "" ? (mediaName + " • ") : "") + (appMuted ? "Muted" : (appVol + "%"))
                                        searchKeywords: "application app volume mixer stream " + appName + " " + mediaName
                                        RowLayout {
                                            spacing: 8
                                            CtrlBtn {
                                                text: appMuted ? "Unmute" : "Mute"
                                                ghost: !appMuted
                                                onClicked: AudioService.toggleDeviceMute(modelData)
                                            }
                                            CtrlSlider {
                                                Layout.preferredWidth: 150
                                                from: 0; to: 100
                                                value: appVol
                                                unit: "%"
                                                onMoved: (v) => AudioService.setDeviceVolume(modelData, v)
                                            }
                                        }
                                    }
                                }
                                SettingRow {
                                    visible: AudioService.appPlaybackStreams.length === 0
                                    iconName: "music"
                                    title: "No active applications"
                                    subtitle: "Apps playing audio will appear here"
                                    searchKeywords: "application app volume mixer stream"
                                }
                            }

                            // Input (Default Source + All Input Devices)
                            SettingGroup {
                                SettingRow {
                                    showDivider: false
                                    iconName: AudioService.inputMuted ? "mic-off" : "mic"
                                    title: "Input"
                                    subtitle: AudioService.hasLiveSource
                                        ? (AudioService.deviceDisplayName(AudioService.source) + " • " + (AudioService.inputMuted ? "Muted" : (AudioService.inputVolumePct + "%")))
                                        : "No default input device"
                                    CtrlSwitch {
                                        checked: !AudioService.inputMuted
                                        enabled: AudioService.hasLiveSource
                                        onToggled: (_) => AudioService.toggleInputMute()
                                    }
                                }
                                SettingRow {
                                    iconName: "sliders"
                                    title: "Input volume"
                                    subtitle: "Master microphone gain"
                                    CtrlSlider {
                                        from: 0; to: 100
                                        value: AudioService.inputVolumePct
                                        unit: "%"
                                        onMoved: (v) => AudioService.setInputVolume(v)
                                    }
                                }
                            }

                            SettingGroup {
                                SettingRow {
                                    showDivider: false
                                    iconName: "mic"
                                    title: "Input devices"
                                    subtitle: AudioService.inputDevices.length + (AudioService.inputDevices.length === 1 ? " device available" : " devices available")
                                }
                                Repeater {
                                    model: AudioService.inputDevices
                                    delegate: SettingRow {
                                        required property var modelData
                                        readonly property bool isDefault: AudioService.source && modelData.id === AudioService.source.id
                                        readonly property bool devMuted: AudioService.isDeviceMuted(modelData)
                                        readonly property int devVol: AudioService.deviceVolumePct(modelData)
                                        iconName: isDefault ? "circle-dot" : "circle"
                                        title: AudioService.deviceDisplayName(modelData)
                                        subtitle: (isDefault ? "Default • " : "") + (devMuted ? "Muted" : (devVol + "%"))
                                        RowLayout {
                                            spacing: 8
                                            CtrlBtn {
                                                text: isDefault ? "Default" : "Use"
                                                ghost: isDefault
                                                enabled: !isDefault
                                                onClicked: AudioService.setDefaultInput(modelData)
                                            }
                                            CtrlBtn {
                                                text: devMuted ? "Unmute" : "Mute"
                                                ghost: !devMuted
                                                onClicked: AudioService.toggleDeviceMute(modelData)
                                            }
                                            CtrlSlider {
                                                Layout.preferredWidth: 150
                                                from: 0; to: 100
                                                value: devVol
                                                unit: "%"
                                                onMoved: (v) => AudioService.setDeviceVolume(modelData, v)
                                            }
                                        }
                                    }
                                }
                                SettingRow {
                                    visible: AudioService.inputDevices.length === 0
                                    iconName: "minus"
                                    title: "No input devices found"
                                    subtitle: "Connect a microphone"
                                }
                            }
                        }
                        }

                        // ==================== 4b. INPUT (KEYBOARD, MOUSE & OPTIONAL TABLET) ====================
                        Loader {
                            id: inputPageLoader
                            Layout.fillWidth: true
                            Layout.preferredHeight: item ? item.implicitHeight : 0
                            visible: root.currentPage === "input"
                            active: root.currentPage === "input" || TabletService.hasDraftChanges
                            function ensureSource() {
                                if (active && source.toString() === "") {
                                    setSource("InputSettingsPage.qml", {
                                        shellState: root.shellState,
                                        selectMenu: settingsSelectMenu,
                                        menuRoot: root
                                    });
                                }
                            }
                            Component.onCompleted: ensureSource()
                            onActiveChanged: ensureSource()
                            onLoaded: {
                                if (root._requestedInputTab !== "" && item) {
                                    item.forceSetTab(root._requestedInputTab);
                                    root._requestedInputTab = "";
                                }
                            }
                        }
                        Connections {
                            target: inputPageLoader.item
                            function onUnsavedLeaveRequested(target, kind) {
                                tabletUnsavedOverlay.openWith(target, kind);
                            }
                        }

                        // ==================== 5. PERFORMANCE ====================
                        Loader {
                            Layout.fillWidth: true
                            Layout.preferredHeight: item ? item.implicitHeight : 0
                            visible: root.currentPage === "performance"
                            active: root.currentPage === "performance"
                            sourceComponent: ColumnLayout {
                            spacing: 10
                            SectionLabel { text: "Power mode" }
                            GridLayout {
                                Layout.fillWidth: true
                                columns: 3
                                columnSpacing: 8
                                rowSpacing: 8

                                Repeater {
                                    model: [
                                        { key: "power-saver", title: "Power save", subtitle: "Lower clock & power draw", icon: "shield", kw: "power mode save saver battery eco low power" },
                                        { key: "balanced", title: "Balanced", subtitle: "Adaptive speed & efficiency", icon: "gauge", kw: "power mode balanced default normal adaptive" },
                                        { key: "performance", title: "Performance", subtitle: "Maximum CPU & thermal headroom", icon: "bolt", kw: "power mode performance turbo boost high cpu" }
                                    ]
                                    delegate: PresetCard {
                                        required property var modelData
                                        title: modelData.title
                                        subtitle: modelData.subtitle
                                        iconName: modelData.icon
                                        searchKeywords: modelData.kw
                                        active: PowerService.powerProfileKey === modelData.key
                                        badge: active ? "Active" : ((modelData.key === "performance" && !PowerService.hasPerformanceProfile) ? "Unavailable" : "")
                                        enabled: PowerService.powerProfilesAvailable
                                            && (modelData.key !== "performance" || PowerService.hasPerformanceProfile)
                                        onTriggered: PowerService.setPowerProfile(modelData.key)
                                    }
                                }
                            }
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: perfProfileCol.implicitHeight + 22
                                radius: 12
                                color: Theme.cardBg
                                border.width: 1
                                border.color: Theme.borderSubtle
                                clip: true

                                ColumnLayout {
                                    id: perfProfileCol
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 12
                                    spacing: 8

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Text {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            text: PowerService.powerProfileInfo.summary
                                            color: Theme.textSub
                                            font.family: Theme.fontSans
                                            font.pixelSize: 12
                                            wrapMode: Text.WordWrap
                                        }
                                    }

                                    Repeater {
                                        model: 3
                                        delegate: RowLayout {
                                            required property int index
                                            readonly property var metric: PowerService.powerProfileInfo.metrics[index]
                                            Layout.fillWidth: true
                                            spacing: 10

                                            Text {
                                                Layout.preferredWidth: 96
                                                text: metric.label
                                                color: Theme.textMuted
                                                font.family: Theme.fontSans
                                                font.pixelSize: 11
                                                elide: Text.ElideRight
                                            }

                                            Rectangle {
                                                Layout.fillWidth: true
                                                height: 5
                                                radius: 2.5
                                                color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.10)
                                                clip: true

                                                Rectangle {
                                                    anchors.left: parent.left
                                                    anchors.top: parent.top
                                                    anchors.bottom: parent.bottom
                                                    width: Math.max(5, parent.width * metric.ratio)
                                                    radius: 2.5
                                                    color: Theme.accent
                                                    Behavior on width { NumberAnimation { duration: Theme.reduceMotion ? 80 : Theme.smoothMs; easing.type: Easing.OutCubic } }
                                                }
                                            }

                                            Text {
                                                Layout.preferredWidth: 72
                                                horizontalAlignment: Text.AlignRight
                                                text: metric.tag
                                                color: Theme.text
                                                font.family: Theme.fontMono
                                                font.pixelSize: 11
                                                elide: Text.ElideRight
                                            }
                                        }
                                    }
                                }
                            }
                            SectionLabel { text: "Shell optimization" }
                            SettingGroup {
                                SettingRow {
                                    showDivider: true
                                    iconName: "bolt"
                                    title: "Reduce motion~"
                                    subtitle: "hacky way to increase performance"
                                    searchKeywords: "reduce motion performance fps lag smooth blur shadow gooey animations potato pc"
                                    CtrlSwitch {
                                        checked: Theme.reduceMotion
                                        onToggled: (v) => root.shellState.setReduceMotion(v)
                                    }
                                }
                                SettingRow {
                                    showDivider: Boolean(root.shellState && root.shellState.blatantOptimization)
                                    iconName: "cpu"
                                    title: "Blatant optimization"
                                    subtitle: "Suspend Paithosh shell during fullscreen apps or games, then restore automatically"
                                    searchKeywords: "blatant optimization performance game gaming fullscreen exe suspend kill shell ram cpu fps"
                                    CtrlSwitch {
                                        checked: root.shellState ? root.shellState.blatantOptimization : false
                                        onToggled: (v) => {
                                            if (root.shellState) root.shellState.blatantOptimization = v;
                                        }
                                    }
                                }
                                Item {
                                    readonly property bool blatantOn: Boolean(root.shellState && root.shellState.blatantOptimization)
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: blatantOn ? keepSvcRow.implicitHeight : 0
                                    opacity: blatantOn ? 1.0 : 0.0
                                    visible: opacity > 0.01
                                    clip: true

                                    Behavior on Layout.preferredHeight {
                                        NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
                                    }
                                    Behavior on opacity {
                                        NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
                                    }

                                    SettingRow {
                                        id: keepSvcRow
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        showDivider: false
                                        iconName: "layers"
                                        title: "Keep service running"
                                        subtitle: "Hide shell interface only while keeping keybinds and background services active"
                                        searchKeywords: "keep service running keybind blatant optimization background headless shell ui"
                                        CtrlSwitch {
                                            checked: root.shellState ? root.shellState.blatantOptKeepServices : false
                                            onToggled: (v) => {
                                                if (root.shellState) root.shellState.blatantOptKeepServices = v;
                                            }
                                        }
                                    }
                                }
                            }
                            Rectangle {
                                id: blatantWarnCard
                                readonly property bool blatantOn: Boolean(root.shellState && root.shellState.blatantOptimization)
                                Layout.fillWidth: true
                                Layout.preferredHeight: blatantOn ? (blatantWarnRow.implicitHeight + 24) : 0
                                opacity: blatantOn ? 1.0 : 0.0
                                visible: opacity > 0.01
                                radius: 12
                                clip: true
                                color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.10)
                                border.width: 1
                                border.color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.35)

                                Behavior on Layout.preferredHeight {
                                    NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
                                }
                                Behavior on opacity {
                                    NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
                                }

                                RowLayout {
                                    id: blatantWarnRow
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 12
                                    spacing: 10

                                    SvgIcon {
                                        Layout.alignment: Qt.AlignTop
                                        Layout.topMargin: 2
                                        sourceName: "alert-triangle"
                                        iconSize: 14
                                        color: Theme.warn
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        wrapMode: Text.WordWrap
                                        text: (root.shellState && root.shellState.blatantOptKeepServices)
                                            ? "Shell interface will hide while a game or fullscreen app is active, keeping keybinds and background services running."
                                            : ((root.shellState && !root.shellState.blatantOptSupervisorReady)
                                                ? "Re-login is required to activate Blatant optimization with the updated session supervisor."
                                                : "Dynamic Island and shell overlays will temporarily disappear while a game or fullscreen app is active, and restore automatically once it closes.")
                                        color: Theme.textSub
                                        font.family: Theme.fontSans
                                        font.pixelSize: 11
                                        lineHeight: 1.4
                                    }
                                }
                            }
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: perfNoteRow.implicitHeight + 24
                                radius: 12
                                clip: true
                                color: Theme.cardBg
                                border.width: 1
                                border.color: Theme.borderSubtle

                                RowLayout {
                                    id: perfNoteRow
                                    anchors.fill: parent
                                    anchors.margins: 12
                                    spacing: 10

                                    SvgIcon {
                                        Layout.alignment: Qt.AlignTop
                                        Layout.topMargin: 2
                                        sourceName: "info"
                                        iconSize: 14
                                        color: Theme.textSub
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        wrapMode: Text.WordWrap
                                        readonly property string baseNote: "To perceive the world at its purest is to strip away the illusion of excess—every superfluous blur, every theatrical bounce, every restless shader is merely noise standing between your eyes and true clarity. By embracing a calmer, smoother, and far more refined stillness, the interface transcends spectacle to become effortless thought. Overall, it increases performance for your potato pc"
                                        function _corruptNote(src) {
                                            if (!Theme.reduceMotion || Math.random() > 0.5) return src;
                                            const glyphs = "▓▒░█╬╫┼¤§øæþð¿¡";
                                            const jpEchoes = [
                                                "私の言語の限界が、私の世界の限界だ。",
                                                "素晴らしい日々——あるいは、ただの空と世界。",
                                                "存在とは何か。世界はただそこにある。"
                                            ];
                                            const parts = src.split(". ");
                                            for (let i = 0; i < parts.length - 1; ++i) {
                                                const r = Math.random();
                                                if (r < 0.30) {
                                                    const bleakSwaps = {
                                                        "purest": "emptiest",
                                                        "clarity": "oblivion",
                                                        "calmer": "colder",
                                                        "smoother": "hollower",
                                                        "refined": "fading",
                                                        "stillness": "void",
                                                        "effortless": "meaningless",
                                                        "thought": "silence",
                                                        "illusion": "truth",
                                                        "noise": "echoes"
                                                    };
                                                    let bleak = parts[i];
                                                    for (const k in bleakSwaps) {
                                                        bleak = bleak.replace(new RegExp("\\b" + k + "\\b", "gi"), bleakSwaps[k]);
                                                    }
                                                    parts[i] = bleak.split("").reverse().join("");
                                                } else if (r < 0.60) {
                                                    let out = "";
                                                    for (let j = 0; j < parts[i].length; ++j) {
                                                        const ch = parts[i][j];
                                                        out += (ch !== " " && Math.random() < 0.45)
                                                            ? glyphs[Math.floor(Math.random() * glyphs.length)]
                                                            : ch;
                                                    }
                                                    parts[i] = out;
                                                } else if (r < 0.85) {
                                                    parts[i] = jpEchoes[Math.floor(Math.random() * jpEchoes.length)];
                                                }
                                            }
                                            if (Math.random() < 0.25) {
                                                const endEchoes = [
                                                    "世界の果てで、あなたのpotato pcはただ静かに動き続ける",
                                                    "You don't know, and you never will"
                                                ];
                                                parts[parts.length - 1] = endEchoes[Math.floor(Math.random() * endEchoes.length)];
                                            }
                                            return parts.join(". ");
                                        }
                                        text: _corruptNote(baseNote)
                                        color: Theme.textSub
                                        font.family: Theme.fontSans
                                        font.pixelSize: 11
                                        lineHeight: 1.4
                                    }
                                }
                            }
                        }
                        }

                        // ==================== 6. UPDATES ====================
                        Loader {
                            Layout.fillWidth: true
                            Layout.preferredHeight: item ? item.implicitHeight : 0
                            visible: root.currentPage === "updates"
                            active: root.currentPage === "updates"
                            sourceComponent: ColumnLayout {
                            spacing: 10
                            SettingGroup {
                                SettingRow {
                                    iconName: "download"
                                    title: "Software & Modules"
                                    subtitle: "Install or remove Paithosh modules, Flatpak apps, and system packages"
                                    searchKeywords: "software modules flatpak install remove music apps"
                                    CtrlBtn {
                                        text: "Open"
                                        ghost: true
                                        onClicked: root.shellState.openIslandApp("software", null)
                                    }
                                }
                            }
                            SettingGroup {
                                SettingRow {
                                    showDivider: true
                                    iconName: "paithosh"
                                    title: {
                                        if (PackageService.shellUpdateStream === "release" && PackageService.shellCurrentTag !== "") {
                                            return "Paithosh  •  " + PackageService.shellCurrentTag;
                                        }
                                        if (PackageService.shellBranch !== "") {
                                            return "Paithosh  •  " + PackageService.shellBranch + (PackageService.shellCommit !== "" ? "@" + PackageService.shellCommit : "");
                                        }
                                        return "Paithosh";
                                    }
                                    subtitle: {
                                        const isRelease = PackageService.shellUpdateStream === "release";
                                        if (PackageService.shellChecking) {
                                            return isRelease ? "Checking GitHub releases for shell updates..." : "Checking main branch for shell updates...";
                                        }
                                        if (PackageService.shellUpdating) {
                                            if (PackageService.shellUpdateStage !== "") return PackageService.shellUpdateStage;
                                            return isRelease ? "Switching to latest release and reloading shell..." : "Pulling latest changes from main and reloading shell...";
                                        }
                                        if (PackageService.buildingCoreBackends) return "Building paithosh core backend...";
                                        if (PackageService.shellUpdateError !== "") return PackageService.shellUpdateError;
                                         if (PackageService.shellUpdateBehind > 0) {
                                            if (isRelease && PackageService.shellTargetVersion !== "") {
                                                return "Release " + PackageService.shellTargetVersion + " available (" + PackageService.shellUpdateBehind + (PackageService.shellUpdateBehind === 1 ? " commit)" : " commits)")
                                                    + (PackageService.shellLatestSummary !== "" ? " — " + PackageService.shellLatestSummary : "");
                                            }
                                            return PackageService.shellUpdateBehind + (PackageService.shellUpdateBehind === 1 ? " new commit available" : " new commits available")
                                                + (PackageService.shellLatestSummary !== "" ? " — " + PackageService.shellLatestSummary : "");
                                        }
                                        if (!BackendService.available) return "Core backend not built — click Rebuild";
                                        if (BackendService.needsRebuild) return "Core backend outdated (" + (BackendService.staleReason || "outdated") + ") — click Rebuild";
                                        if (BackendService.paishoNeedsRebuild) return "Session supervisor outdated (" + (BackendService.paishoStaleReason || "outdated") + ") — click Rebuild";
                                        if (isRelease && PackageService.shellUpdateAhead > 0 && PackageService.shellTargetVersion !== "") {
                                            return "Ahead of latest stable release " + PackageService.shellTargetVersion + " (" + PackageService.shellUpdateAhead + (PackageService.shellUpdateAhead === 1 ? " commit)" : " commits)");
                                        }
                                        if (PackageService.shellCheckedOnce) {
                                            if (isRelease) return "Shell is up to date with release " + (PackageService.shellTargetVersion || PackageService.shellCurrentTag || "stable");
                                            return "Shell is up to date with " + (PackageService.shellTargetVersion || "main");
                                        }
                                        return isRelease
                                            ? "Update Paithosh from tagged GitHub releases (Stable)"
                                            : "Update Paithosh directly from GitHub main branch";
                                    }
                                    searchKeywords: "paithosh shell git repo pull self update reload release stable main github"
                                    RowLayout {
                                        spacing: 8
                                        Item {
                                            readonly property bool shown: PackageService.shellUpdateFailed && !PackageService.shellUpdating && !PackageService.buildingCoreBackends
                                            implicitWidth: shown ? forceUpdateBtn.implicitWidth : 0
                                            implicitHeight: forceUpdateBtn.implicitHeight
                                            opacity: shown ? 1.0 : 0.0
                                            visible: implicitWidth > 0.5 || opacity > 0.01
                                            clip: true
                                            Behavior on implicitWidth { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                                            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                                            CtrlBtn {
                                                id: forceUpdateBtn
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "Force Update"
                                                danger: true
                                                enabled: parent.shown && !PackageService.shellChecking && !PackageService.installingDeps
                                                onClicked: root.forceUpdateConfirmOpen = true
                                            }
                                        }
                                        CtrlBtn {
                                            visible: PackageService.shellUpdateError !== "" && PackageService.shellUpdateBehind === 0 && !PackageService.shellUpdating && !PackageService.buildingCoreBackends
                                            text: "Reload"
                                            ghost: true
                                            enabled: !PackageService.shellChecking && !PackageService.installingDeps
                                            onClicked: PackageService.reloadUpdatedShell()
                                        }
                                        CtrlBtn {
                                            text: PackageService.shellChecking ? "Checking..." : "Check"
                                            ghost: true
                                            enabled: !PackageService.shellChecking && !PackageService.shellUpdating && !PackageService.buildingCoreBackends && !PackageService.installingDeps
                                            onClicked: PackageService.checkShellUpdate()
                                        }
                                        CtrlBtn {
                                            readonly property bool canSwitchToRelease: PackageService.canSwitchToRelease
                                            readonly property bool needsBackendBuild: !BackendService.available || BackendService.needsRebuild || BackendService.paishoNeedsRebuild
                                            text: {
                                                if (PackageService.shellUpdating) return "Updating...";
                                                if (PackageService.buildingCoreBackends) return "Building...";
                                                if (PackageService.shellUpdateBehind > 0) {
                                                    return PackageService.shellUpdateStream === "release" && PackageService.shellTargetVersion !== ""
                                                        ? ("Update (" + PackageService.shellTargetVersion + ")")
                                                        : ("Update (" + PackageService.shellUpdateBehind + ")");
                                                }
                                                if (canSwitchToRelease) return "Switch (" + PackageService.shellTargetVersion + ")";
                                                if (needsBackendBuild) return "Rebuild";
                                                return "Update";
                                            }
                                            enabled: !PackageService.shellChecking && !PackageService.shellUpdating && !PackageService.buildingCoreBackends && !PackageService.installingDeps && (PackageService.shellUpdateBehind > 0 || canSwitchToRelease || needsBackendBuild)
                                            onClicked: PackageService.updateShell()
                                        }
                                    }
                                }
                                Item {
                                    readonly property bool showProgress: PackageService.shellUpdating || PackageService.buildingCoreBackends
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 14
                                    Layout.rightMargin: 14
                                    implicitHeight: showProgress ? 32 : 0
                                    opacity: showProgress ? 1.0 : 0.0
                                    visible: implicitHeight > 0.5 || opacity > 0.01
                                    clip: true
                                    Behavior on implicitHeight { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                                    Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                                    UI.ProgressBar {
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        label: PackageService.shellUpdateStage !== "" ? PackageService.shellUpdateStage : "Updating Paithosh..."
                                        showPercent: true
                                        value: PackageService.shellUpdateProgress
                                    }
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 14
                                    Layout.rightMargin: 14
                                    Layout.topMargin: 8
                                    Layout.bottomMargin: 10
                                    spacing: 5
                                    visible: PackageService.shellUpdateStream !== "release"
                                        && PackageService.shellUpdateBehind > 0
                                        && PackageService.shellCommits.length > 0
                                    Repeater {
                                        model: PackageService.shellCommits
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            Text {
                                                text: modelData.hash
                                                color: Theme.accent
                                                font.family: Theme.fontMono
                                                font.pixelSize: 11
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                text: modelData.subject
                                                color: Theme.textSub
                                                font.family: Theme.fontSans
                                                font.pixelSize: 12
                                                elide: Text.ElideRight
                                            }
                                        }
                                    }
                                    Text {
                                        visible: PackageService.shellUpdateBehind > PackageService.shellCommits.length
                                        text: "+" + (PackageService.shellUpdateBehind - PackageService.shellCommits.length) + " more commits"
                                        color: Theme.textMuted
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                    }
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 14
                                    Layout.rightMargin: 14
                                    Layout.topMargin: 8
                                    Layout.bottomMargin: 10
                                    spacing: 4
                                    visible: PackageService.shellUpdateStream === "release"
                                        && (PackageService.shellUpdateBehind > 0 || PackageService.shellUpdateAhead > 0)
                                        && PackageService.shellReleaseChangelog !== ""
                                    Text {
                                        text: "CHANGELOG"
                                        color: Theme.textMuted
                                        font.family: Theme.fontMono
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                        font.letterSpacing: 0.6
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: PackageService.shellReleaseChangelog
                                        textFormat: Text.MarkdownText
                                        color: Theme.textSub
                                        font.family: Theme.fontSans
                                        font.pixelSize: 12
                                        wrapMode: Text.Wrap
                                    }
                                }
                                SettingRow {
                                    showDivider: !(PackageService.shellUpdateStream === "release" && PackageService.shellUpdateBehind === 0 && PackageService.shellUpdateAhead > 0 && PackageService.shellTargetVersion !== "")
                                    iconName: "download"
                                    title: "Update Stream"
                                    subtitle: PackageService.shellUpdateStream === "release"
                                        ? "Release (Stable) — update from tagged GitHub releases"
                                        : "Main (GitHub) — pull latest commits directly from main branch"
                                    searchKeywords: "update stream channel release stable main github branch"
                                    CtrlSelect {
                                        options: ["Main (GitHub)", "Release (Stable)"]
                                        currentText: PackageService.shellUpdateStream === "release" ? "Release (Stable)" : "Main (GitHub)"
                                        enabled: !PackageService.shellChecking && !PackageService.shellUpdating
                                        onSelected: (v) => PackageService.setShellUpdateStream(v.indexOf("Release") === 0 ? "release" : "main")
                                    }
                                }
                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 14
                                    Layout.rightMargin: 14
                                    Layout.bottomMargin: 10
                                    implicitHeight: releaseReminderRow.implicitHeight + 16
                                    radius: 8
                                    color: Qt.rgba(Theme.info.r, Theme.info.g, Theme.info.b, 0.10)
                                    border.width: 1
                                    border.color: Qt.rgba(Theme.info.r, Theme.info.g, Theme.info.b, 0.30)
                                    visible: PackageService.shellUpdateStream === "release"
                                        && PackageService.shellUpdateBehind === 0
                                        && PackageService.shellUpdateAhead > 0
                                        && PackageService.shellTargetVersion !== ""
                                    RowLayout {
                                        id: releaseReminderRow
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        spacing: 8
                                        SvgIcon {
                                            sourceName: "info"
                                            iconSize: 14
                                            color: Theme.info
                                            Layout.alignment: Qt.AlignTop
                                            Layout.topMargin: 1
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            wrapMode: Text.WordWrap
                                            text: "Reminder: Switching from main to " + PackageService.shellTargetVersion
                                                + " rolls back " + PackageService.shellUpdateAhead
                                                + (PackageService.shellUpdateAhead === 1 ? " commit" : " commits")
                                                + ". Consider backing up first — some newer features may be unavailable and Hyprland config will need to be synced."
                                            color: Theme.textSub
                                            font.family: Theme.fontSans
                                            font.pixelSize: 11
                                        }
                                    }
                                }
                                SettingRow {
                                    showDivider: true
                                    iconName: "code"
                                    title: CompositorService.compositorLabel + " Default Config"
                                    subtitle: {
                                        if (PackageService.hyprSyncing) return "Syncing defaults to compositor config...";
                                        if (PackageService.hyprSyncError !== "") return PackageService.hyprSyncError;
                                        if (PackageService.hyprSyncMessage !== "") return PackageService.hyprSyncMessage;
                                        if (CompositorService.isMango) return "Back up ~/.config/mango and sync Paithosh MangoWM defaults";
                                        return "Back up ~/.config/hypr and sync Paithosh's modular Lua configuration";
                                    }
                                    searchKeywords: "hyprland config lua defaults sync backup"
                                    RowLayout {
                                        spacing: 8
                                        CtrlBtn {
                                            visible: PackageService.hyprSyncState === "outdated"
                                            text: PackageService.hyprSyncing ? "Updating..." : "Update"
                                            enabled: !PackageService.hyprSyncing && !PackageService.shellUpdating
                                            onClicked: root.pendingHyprMode = "update"
                                        }
                                        CtrlBtn {
                                            visible: PackageService.hyprSyncState === "outdated"
                                            text: "Reset All"
                                            ghost: true
                                            enabled: !PackageService.hyprSyncing && !PackageService.shellUpdating
                                            onClicked: root.pendingHyprMode = "replace"
                                        }
                                        CtrlBtn {
                                            visible: PackageService.hyprSyncState !== "outdated"
                                            text: PackageService.hyprSyncing ? "Syncing..." : "Sync Defaults"
                                            ghost: PackageService.hyprSyncState === "synced"
                                            enabled: !PackageService.hyprSyncing && !PackageService.shellUpdating
                                            onClicked: root.pendingHyprMode = "replace"
                                        }
                                    }
                                }
                                ColumnLayout {
                                    visible: PackageService.hyprModifiedFiles.length > 0
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 16
                                    Layout.rightMargin: 16
                                    Layout.bottomMargin: 12
                                    spacing: 6

                                    Text {
                                        text: "Modified vs. defaults"
                                        color: Theme.textSub
                                        font.family: Theme.fontSans
                                        font.pixelSize: 11
                                        font.weight: Font.Medium
                                    }

                                    Repeater {
                                        model: PackageService.hyprModifiedFiles
                                        delegate: ColumnLayout {
                                            required property string modelData
                                            readonly property bool isSelected: PackageService.hyprDiffFile === modelData
                                            Layout.fillWidth: true
                                            spacing: 4

                                            Rectangle {
                                                id: modFileRow
                                                Layout.fillWidth: true
                                                height: 30
                                                radius: 8
                                                clip: true
                                                color: modFileMouse.containsMouse
                                                    ? Theme.cardHover
                                                    : (isSelected
                                                        ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.12)
                                                        : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.035))
                                                border.width: 1
                                                border.color: isSelected
                                                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45)
                                                    : Theme.borderSubtle
                                                scale: modFileMouse.pressed ? 0.99 : 1.0
                                                Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                                Behavior on border.color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                                Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 10
                                                    anchors.rightMargin: 10
                                                    spacing: 8

                                                    SvgIcon {
                                                        sourceName: "code"
                                                        iconSize: 13
                                                        color: isSelected ? Theme.accent : Theme.textSub
                                                    }

                                                    Text {
                                                        text: modelData
                                                        color: Theme.text
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: 11
                                                        elide: Text.ElideMiddle
                                                        Layout.fillWidth: true
                                                        Layout.minimumWidth: 0
                                                    }

                                                    Text {
                                                        text: isSelected ? "Hide diff" : "Diff"
                                                        color: isSelected ? Theme.accent : Theme.textMuted
                                                        font.family: Theme.fontSans
                                                        font.pixelSize: 10
                                                        font.weight: Font.Medium
                                                    }

                                                    SvgIcon {
                                                        sourceName: "chevron-right"
                                                        iconSize: 12
                                                        color: isSelected ? Theme.accent : Theme.textMuted
                                                        rotation: isSelected ? 90 : 0
                                                        Behavior on rotation { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                                    }
                                                }

                                                MouseArea {
                                                    id: modFileMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.ArrowCursor
                                                    onClicked: PackageService.loadHyprFileDiff(modelData)
                                                }
                                            }

                                            Rectangle {
                                                visible: isSelected
                                                Layout.fillWidth: true
                                                implicitHeight: diffPanelCol.implicitHeight
                                                radius: 8
                                                clip: true
                                                color: Theme.surfaceRaised
                                                border.width: 1
                                                border.color: Theme.borderSubtle

                                                ColumnLayout {
                                                    id: diffPanelCol
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    spacing: 0

                                                    Rectangle {
                                                        Layout.fillWidth: true
                                                        height: 28
                                                        color: Theme.pillBg

                                                        RowLayout {
                                                            anchors.fill: parent
                                                            anchors.leftMargin: 10
                                                            anchors.rightMargin: 10
                                                            spacing: 6

                                                            Text {
                                                                text: "Manual edits vs. defaults"
                                                                color: Theme.textMuted
                                                                font.family: Theme.fontSans
                                                                font.pixelSize: 10
                                                                font.weight: Font.Medium
                                                                elide: Text.ElideRight
                                                                Layout.fillWidth: true
                                                                Layout.minimumWidth: 0
                                                            }

                                                            Rectangle {
                                                                visible: !PackageService.hyprDiffLoading && PackageService.hyprDiffAdded > 0
                                                                height: 18
                                                                implicitWidth: addBadgeTxt.implicitWidth + 10
                                                                radius: 5
                                                                color: Qt.rgba(Theme.ok.r, Theme.ok.g, Theme.ok.b, 0.12)
                                                                border.width: 1
                                                                border.color: Qt.rgba(Theme.ok.r, Theme.ok.g, Theme.ok.b, 0.35)

                                                                Text {
                                                                    id: addBadgeTxt
                                                                    anchors.centerIn: parent
                                                                    text: "+" + PackageService.hyprDiffAdded
                                                                    color: Theme.ok
                                                                    font.family: Theme.fontMono
                                                                    font.pixelSize: 10
                                                                    font.weight: Font.DemiBold
                                                                }
                                                            }

                                                            Rectangle {
                                                                visible: !PackageService.hyprDiffLoading && PackageService.hyprDiffDeleted > 0
                                                                height: 18
                                                                implicitWidth: delBadgeTxt.implicitWidth + 10
                                                                radius: 5
                                                                color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.12)
                                                                border.width: 1
                                                                border.color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.35)

                                                                Text {
                                                                    id: delBadgeTxt
                                                                    anchors.centerIn: parent
                                                                    text: "-" + PackageService.hyprDiffDeleted
                                                                    color: Theme.dangerText
                                                                    font.family: Theme.fontMono
                                                                    font.pixelSize: 10
                                                                    font.weight: Font.DemiBold
                                                                }
                                                            }
                                                        }

                                                        Rectangle {
                                                            anchors.left: parent.left
                                                            anchors.right: parent.right
                                                            anchors.bottom: parent.bottom
                                                            height: 1
                                                            color: Theme.borderSubtle
                                                        }
                                                    }

                                                    Item {
                                                        id: diffContentBox
                                                        Layout.fillWidth: true
                                                        Layout.margins: 6
                                                        implicitHeight: PackageService.hyprDiffLoading || PackageService.hyprDiffError !== ""
                                                            ? 24
                                                            : Math.min(220, diffLinesCol.implicitHeight)

                                                        Text {
                                                            visible: PackageService.hyprDiffLoading
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            anchors.left: parent.left
                                                            anchors.leftMargin: 4
                                                            text: "Loading diff..."
                                                            color: Theme.textMuted
                                                            font.family: Theme.fontMono
                                                            font.pixelSize: 11
                                                        }

                                                        Text {
                                                            visible: !PackageService.hyprDiffLoading && PackageService.hyprDiffError !== ""
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            anchors.left: parent.left
                                                            anchors.right: parent.right
                                                            anchors.leftMargin: 4
                                                            anchors.rightMargin: 4
                                                            text: PackageService.hyprDiffError
                                                            color: Theme.textSub
                                                            font.family: Theme.fontMono
                                                            font.pixelSize: 11
                                                            elide: Text.ElideRight
                                                        }

                                                        Flickable {
                                                            visible: !PackageService.hyprDiffLoading && PackageService.hyprDiffError === ""
                                                            anchors.fill: parent
                                                            contentWidth: width
                                                            contentHeight: diffLinesCol.implicitHeight
                                                            clip: true
                                                            boundsBehavior: Flickable.StopAtBounds

                                                            Column {
                                                                id: diffLinesCol
                                                                width: parent.width
                                                                spacing: 1

                                                                Repeater {
                                                                    model: isSelected ? PackageService.hyprDiffLines : []
                                                                    delegate: Rectangle {
                                                                        required property var modelData
                                                                        width: diffLinesCol.width
                                                                        height: diffRowLayout.implicitHeight + 4
                                                                        radius: 4
                                                                        clip: true
                                                                        color: modelData.type === "add"
                                                                            ? Qt.rgba(Theme.ok.r, Theme.ok.g, Theme.ok.b, 0.10)
                                                                            : (modelData.type === "del"
                                                                                ? Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.10)
                                                                                : (modelData.type === "hunk"
                                                                                    ? Qt.rgba(Theme.info.r, Theme.info.g, Theme.info.b, 0.08)
                                                                                    : "transparent"))

                                                                        RowLayout {
                                                                            id: diffRowLayout
                                                                            anchors.left: parent.left
                                                                            anchors.right: parent.right
                                                                            anchors.verticalCenter: parent.verticalCenter
                                                                            anchors.leftMargin: 6
                                                                            anchors.rightMargin: 6
                                                                            spacing: 8

                                                                            Text {
                                                                                visible: modelData.type !== "hunk"
                                                                                Layout.preferredWidth: 28
                                                                                horizontalAlignment: Text.AlignRight
                                                                                text: modelData.line > 0 ? String(modelData.line) : ""
                                                                                color: Theme.textMuted
                                                                                font.family: Theme.fontMono
                                                                                font.pixelSize: 10
                                                                            }

                                                                            Text {
                                                                                Layout.fillWidth: true
                                                                                Layout.minimumWidth: 0
                                                                                text: modelData.text
                                                                                color: modelData.type === "add"
                                                                                    ? Theme.ok
                                                                                    : (modelData.type === "del"
                                                                                        ? Theme.dangerText
                                                                                        : (modelData.type === "hunk" ? Theme.info : Theme.textSub))
                                                                                font.family: Theme.fontMono
                                                                                font.pixelSize: 11
                                                                                wrapMode: Text.WrapAnywhere
                                                                            }
                                                                        }
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }

                                                    Text {
                                                        visible: !PackageService.hyprDiffLoading && PackageService.hyprDiffTruncated
                                                        Layout.fillWidth: true
                                                        Layout.leftMargin: 10
                                                        Layout.rightMargin: 10
                                                        Layout.bottomMargin: 6
                                                        text: "Showing first 200 diff lines"
                                                        color: Theme.textMuted
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: 10
                                                        elide: Text.ElideRight
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                                SettingRow {
                                    visible: PackageService.missingCoreDeps.length > 0
                                    showDivider: true
                                    iconName: "alert-triangle"
                                    title: "Required Shell Packages Missing"
                                    subtitle: PackageService.installingDeps
                                        ? ("Installing: " + PackageService.missingCorePkgs)
                                        : (PackageService.depsError !== ""
                                            ? PackageService.depsError
                                            : ("Mandatory dependencies missing (" + PackageService.missingCorePkgs + ")"))
                                    searchKeywords: "cargo rust paithosh hyprcursor required dependencies cursor packages install"
                                    CtrlBtn {
                                        text: PackageService.installingDeps ? "Installing..." : "Install Required"
                                        enabled: !PackageService.installingDeps && !PackageService.buildingCoreBackends && !PackageService.shellUpdating
                                        onClicked: PackageService.installMissingCoreDeps()
                                    }
                                }
                            }
                            SettingGroup {
                                SettingRow {
                                    showDivider: false
                                    iconName: "package-update"
                                    title: "System Updates"
                                    subtitle: {
                                        if (PackageService.checking) return "Checking for available package updates...";
                                        if (PackageService.backingUpBeforeUpdate) return "Creating pre-update system backup...";
                                        if (PackageService.updating) return "Installing " + PackageService.selectedCount + (PackageService.selectedCount === 1 ? " package..." : " packages...");
                                        if (PackageService.lastError !== "") return PackageService.lastError;
                                        if (PackageService.updateCount > 0) {
                                            return PackageService.updateCount + (PackageService.updateCount === 1 ? " package available to upgrade" : " packages available to upgrade")
                                                + (PackageService.lastCheckedText !== "" ? " • Checked " + PackageService.lastCheckedText : "");
                                        }
                                        return "All packages are up to date" + (PackageService.lastCheckedText !== "" ? " • Checked " + PackageService.lastCheckedText : "");
                                    }
                                    RowLayout {
                                        spacing: 8
                                        CtrlBtn {
                                            text: PackageService.checking ? "Checking..." : "Check"
                                            ghost: true
                                            enabled: !PackageService.checking && !PackageService.updating && !PackageService.backingUpBeforeUpdate
                                            onClicked: PackageService.checkUpdates(true)
                                        }
                                        CtrlBtn {
                                            text: PackageService.backingUpBeforeUpdate
                                                ? "Backing up..."
                                                : (PackageService.updating
                                                    ? "Updating..."
                                                    : ((PackageService.backupBeforeUpdate ? "Backup & Update (" : "Update (") + PackageService.selectedCount + ")"))
                                            enabled: !PackageService.checking && !PackageService.updating && !PackageService.backingUpBeforeUpdate && PackageService.selectedCount > 0
                                            onClicked: PackageService.installSelected()
                                        }
                                    }
                                }
                                SettingRow {
                                    iconName: "shield"
                                    title: PackageService.isMajorUpdate ? "Pre-Update System Backup  •  Major Update" : "Pre-Update System Backup"
                                    subtitle: {
                                        if (PackageService.backingUpBeforeUpdate) return "Creating system state archive before package upgrade...";
                                        if (PackageService.isMajorUpdate) return "Auto-enabled — " + PackageService.majorUpdateSummary;
                                        if (BackupService.lastSystemBackupTime !== "") {
                                            return "Last system backup at " + BackupService.lastSystemBackupTime + " • Toggle to snapshot before update";
                                        }
                                        return "Create a system snapshot & package manifest before installing updates";
                                    }
                                    searchKeywords: "backup snapshot btrfs major update pre-update"
                                    RowLayout {
                                        spacing: 8
                                        CtrlBtn {
                                            text: "Manage"
                                            ghost: true
                                            onClicked: root.openPage("backup")
                                        }
                                        CtrlSwitch {
                                            checked: PackageService.backupBeforeUpdate
                                            enabled: !PackageService.updating && !PackageService.backingUpBeforeUpdate
                                            onToggled: (v) => PackageService.setBackupBeforeUpdate(v)
                                        }
                                    }
                                }
                                SettingRow {
                                    iconName: "package-update"
                                    title: "Automatic Updates"
                                    subtitle: "Schedule automatic package updates (Daily, Weekly, or Monthly)"
                                    searchKeywords: "auto update schedule daily weekly monthly timer"
                                    CtrlSelect {
                                        options: ["Off", "Daily", "Weekly", "Monthly"]
                                        currentText: {
                                            if (PackageService.autoUpdateSchedule === "daily") return "Daily";
                                            if (PackageService.autoUpdateSchedule === "weekly") return "Weekly";
                                            if (PackageService.autoUpdateSchedule === "monthly") return "Monthly";
                                            return "Off";
                                        }
                                        onSelected: (v) => PackageService.setAutoUpdateSchedule(v.toLowerCase())
                                    }
                                }
                                SettingRow {
                                    visible: PackageService.isFedora
                                    iconName: "package-update"
                                    title: "Beta Updates"
                                    subtitle: "Include Fedora testing repository (updates-testing) packages"
                                    searchKeywords: "beta testing updates-testing fedora"
                                    CtrlSwitch {
                                        checked: PackageService.betaUpdatesEnabled
                                        enabled: !PackageService.checking && !PackageService.updating && !PackageService.backingUpBeforeUpdate
                                        onToggled: (v) => PackageService.setBetaUpdatesEnabled(v)
                                    }
                                }
                                SettingRow {
                                    iconName: "trash"
                                    title: PackageService.cacheSizeText !== "" ? ("Package Cache  •  " + PackageService.cacheSizeText) : "Package Cache"
                                    subtitle: {
                                        if (PackageService.cleaningCache) return "Cleaning package manager cache... " + PackageService.cleanCacheProgress + "%";
                                        if (PackageService.isArch) return "Remove old & uninstalled packages from pacman cache (pacman -Sc)";
                                        if (PackageService.isFedora) return "Remove cached repository metadata and packages (dnf clean all)";
                                        if (PackageService.isDebian) return "Remove downloaded .deb archives from apt cache (apt-get clean)";
                                        return "Remove cached package manager files and metadata";
                                    }
                                    searchKeywords: "cache clean clear pacman dnf dnf5"
                                    CtrlBtn {
                                        text: PackageService.cleaningCache ? ("Cleaning... " + PackageService.cleanCacheProgress + "%") : "Clean Cache"
                                        ghost: true
                                        enabled: !PackageService.checking && !PackageService.updating && !PackageService.backingUpBeforeUpdate && !PackageService.cleaningCache
                                        onClicked: PackageService.cleanCache()
                                    }
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                visible: PackageService.updateCount > 0
                                SectionLabel {
                                    Layout.fillWidth: true
                                    text: "Pending packages"
                                }
                                CtrlBtn {
                                    text: PackageService.selectedCount === PackageService.updateCount ? "Deselect all" : "Select all"
                                    ghost: true
                                    enabled: !PackageService.updating && !PackageService.backingUpBeforeUpdate
                                    onClicked: PackageService.setAllSelected(PackageService.selectedCount !== PackageService.updateCount)
                                }
                            }
                            SettingGroup {
                                visible: PackageService.updateCount > 0
                                ListView {
                                    id: pkgListView
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: Math.min(360, count * 56)
                                    clip: true
                                    reuseItems: true
                                    model: PackageService.packages
                                    delegate: SettingRow {
                                        required property var modelData
                                        required property int index
                                        width: pkgListView.width
                                        showDivider: index > 0
                                        title: modelData.name
                                        subtitle: (modelData.oldVersion !== "" ? modelData.oldVersion + " → " : "") + modelData.newVersion
                                        CtrlTickBox {
                                            checked: modelData.selected
                                            enabled: !PackageService.updating && !PackageService.backingUpBeforeUpdate
                                            onToggled: PackageService.togglePackage(index)
                                        }
                                    }
                                }
                            }
                            SettingGroup {
                                visible: PackageService.updateCount === 0 && !PackageService.checking
                                SettingRow {
                                    showDivider: false
                                    iconName: "check"
                                    title: "No pending updates"
                                    subtitle: "Your system packages are on the latest available versions."
                                }
                            }
                            SectionLabel {
                                text: "Optional Add-ons"
                            }
                            SettingGroup {
                                SettingRow {
                                    showDivider: false
                                    iconName: "tablet"
                                    title: "OpenTabletDriver (Only for osu! players)"
                                    subtitle: {
                                        if (PackageService.otdBusy) return PackageService.otdInstalled ? "Updating tablet driver..." : "Installing optional tablet driver...";
                                        if (PackageService.otdChecking) return "Checking tablet driver availability...";
                                        if (PackageService.otdError !== "") return PackageService.otdError;
                                        if (PackageService.otdUnsupportedNote !== "" && !PackageService.otdInstalled) return PackageService.otdUnsupportedNote;
                                        if (!PackageService.otdInstalled) return "Optional tablet driver for osu! players • Not installed";
                                        if (PackageService.otdUpdateAvailable) return "Version " + PackageService.otdCurrentVersion + " → " + PackageService.otdLatestVersion + " available";
                                        return PackageService.otdCurrentVersion !== ""
                                            ? ("Installed • Version " + PackageService.otdCurrentVersion + (PackageService.otdLatestVersion !== "" ? " (Up to date)" : ""))
                                            : "Installed";
                                    }
                                    searchKeywords: "opentabletdriver tablet osu optional addon driver"
                                    RowLayout {
                                        spacing: 8
                                        CtrlBtn {
                                            text: PackageService.otdChecking ? "Checking..." : "Check"
                                            ghost: true
                                            enabled: !PackageService.otdChecking && !PackageService.otdBusy
                                            onClicked: PackageService.checkOtdAddon(true)
                                        }
                                        CtrlBtn {
                                            visible: !PackageService.otdInstalled || PackageService.otdUpdateAvailable
                                            text: PackageService.otdBusy
                                                ? (PackageService.otdInstalled ? "Updating..." : "Installing...")
                                                : (PackageService.otdInstalled ? "Update" : "Install")
                                            ghost: !PackageService.otdInstalled
                                            enabled: !PackageService.otdChecking && !PackageService.otdBusy && PackageService.otdUnsupportedNote === ""
                                            onClicked: PackageService.installOrUpdateOtd()
                                        }
                                    }
                                }
                            }
                        }
                        }

                        // ==================== 6b. BACKUP & RESTORE ====================
                        Loader {
                            Layout.fillWidth: true
                            Layout.preferredHeight: item ? item.implicitHeight : 0
                            visible: root.currentPage === "backup"
                            active: root.currentPage === "backup"
                            sourceComponent: ColumnLayout {
                            spacing: 10

                            // Staged Rollback Banner (only visible after staging a rollback prior to reboot)
                            Rectangle {
                                visible: BackupService.stagedRollback !== null
                                Layout.fillWidth: true
                                implicitHeight: stagedCol.implicitHeight + 24
                                radius: 12
                                clip: true
                                color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.12)
                                border.width: 1
                                border.color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.45)

                                ColumnLayout {
                                    id: stagedCol
                                    anchors.fill: parent
                                    anchors.margins: 12
                                    spacing: 8

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 10
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            spacing: 2
                                            Text {
                                                Layout.fillWidth: true
                                                text: "System Rollback Staged — Reboot Required"
                                                color: Theme.warn
                                                font.family: Theme.fontSans
                                                font.pixelSize: 13
                                                font.weight: Font.DemiBold
                                                elide: Text.ElideRight
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                text: BackupService.stagedRollback
                                                    ? ("Target: " + (BackupService.stagedRollback.target_id || "")
                                                        + " • Kernel: " + (BackupService.stagedRollback.preferred_kernel || "auto")
                                                        + " • /home untouched • Previous root kept at " + (BackupService.stagedRollback.prev_name || ""))
                                                    : ""
                                                color: Theme.text
                                                font.family: Theme.fontSans
                                                font.pixelSize: 11
                                                wrapMode: Text.WordWrap
                                            }
                                        }
                                        CtrlBtn {
                                            text: "Undo Rollback"
                                            ghost: true
                                            enabled: !BackupService.busy
                                            onClicked: BackupService.undoStagedRollback()
                                        }
                                        CtrlBtn {
                                            text: "Reboot Now"
                                            danger: true
                                            enabled: !BackupService.busy
                                            onClicked: BackupService.rebootNow()
                                        }
                                    }
                                }
                            }

                            // Environment Transparency Card
                            SectionLabel { text: "Storage & Snapshot Transparency" }
                            SettingGroup {
                                SettingRow {
                                    showDivider: false
                                    iconName: "hard-drive"
                                    title: BackupService.isBtrfsRoot
                                        ? ("Btrfs Root: subvol=" + (BackupService.btrfsInfo.rootSubvol || "root") + " (" + (BackupService.btrfsInfo.rootDevice || "/") + ")")
                                        : ("Root Filesystem: " + (BackupService.btrfsInfo.rootFstype || "unknown"))
                                    subtitle: (BackupService.btrfsInfo.homeSeparateSubvol ? "/home on separate subvolume (safe)" : "/home shared with /")
                                        + (BackupService.btrfsInfo.bootSeparate ? (" • /boot " + (BackupService.btrfsInfo.bootFstype || "") + " (" + (BackupService.btrfsInfo.kernelRunning || "") + (BackupService.btrfsInfo.vmlinuzExists ? " • OK" : " • Missing") + ")") : "")
                                    searchKeywords: "btrfs subvolume root home boot kernel transparency"
                                    CtrlBtn {
                                        text: "Refresh"
                                        ghost: true
                                        enabled: !BackupService.busy
                                        onClicked: BackupService.refreshAll()
                                    }
                                }
                                SettingRow {
                                    iconName: "shield"
                                    title: BackupService.btrfsInfo.polkitAgentActive ? "Privilege Mode: Polkit Agent" : "Privilege Mode: Secure Sudo Prompt (stdin)"
                                    subtitle: "Free disk space: " + BackupService.formatBytes(Number(BackupService.btrfsInfo.diskAvailBytes || 0))
                                        + " (" + (BackupService.btrfsInfo.diskUsedPct || 0) + "% used)"
                                        + ((BackupService.btrfsInfo.diskUsedPct || 0) >= 85 ? " • Low disk space" : "")
                                        + (BackupService.systemBackups.length > 10 ? (" • " + BackupService.systemBackups.length + " snapshots stored") : "")
                                    searchKeywords: "polkit sudo disk space elevation"
                                }
                            }

                            SectionLabel { text: "System Backup (Btrfs Snapshot & Rollback)" }
                            SettingGroup {
                                SettingRow {
                                    showDivider: false
                                    iconName: "shield"
                                    title: "System Backup"
                                    subtitle: {
                                        if (BackupService.backingUpSystem || BackupService.verifying || BackupService.rollingBack) return BackupService.statusText;
                                        return BackupService.isBtrfsRoot
                                            ? "Flat top-level @paithosh-snapshots + Package/Config archive"
                                            : "Package manifest & /etc config archive (.tar.gz)";
                                    }
                                    searchKeywords: "system backup snapshot btrfs packages etc rollback"
                                    RowLayout {
                                        spacing: 8
                                        CtrlBtn {
                                            text: "Open Folder"
                                            ghost: true
                                            onClicked: {
                                                if (root.shellState) root.shellState.openFilesAt(BackupService.systemBackupDir);
                                                else BackupService.openBackupFolder("system");
                                            }
                                        }
                                        CtrlBtn {
                                            text: BackupService.backingUpSystem ? "Snapshotting..." : "Backup System"
                                            enabled: !BackupService.busy
                                            onClicked: BackupService.createSystemBackup("Manual system backup", false, null)
                                        }
                                    }
                                }
                                SettingRow {
                                    iconName: "refresh"
                                    title: "Auto-backup before major updates"
                                    subtitle: "Automatically turn on System Backup when updating kernel, hyprland, mesa, systemd or ≥10 packages"
                                    searchKeywords: "auto backup major update kernel hyprland mesa systemd"
                                    CtrlSwitch {
                                        checked: PackageService.autoBackupMajorUpdates
                                        onToggled: (v) => PackageService.setAutoBackupMajorUpdates(v)
                                    }
                                }
                                SettingRow {
                                    visible: BackupService.isBtrfsRoot
                                    iconName: "hard-drive"
                                    title: "Include Btrfs root subvolume snapshot"
                                    subtitle: "Verified read-only snapshot of subvol=" + (BackupService.btrfsInfo.rootSubvol || "root") + " at top-level @paithosh-snapshots"
                                    searchKeywords: "btrfs subvolume snapshot root top-level rollback"
                                    CtrlSwitch {
                                        checked: BackupService.useBtrfsSnapshot
                                        onToggled: (v) => BackupService.setUseBtrfsSnapshot(v)
                                    }
                                }
                            }

                            // System Error Banner (isolated from Data errors)
                            Rectangle {
                                visible: BackupService.systemError !== ""
                                Layout.fillWidth: true
                                implicitHeight: sysErrText.implicitHeight + 16
                                radius: 10
                                clip: true
                                color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.12)
                                border.width: 1
                                border.color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.40)

                                Text {
                                    id: sysErrText
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    text: "System Backup Error: " + BackupService.systemError
                                    color: Theme.dangerText
                                    font.family: Theme.fontSans
                                    font.pixelSize: 11
                                    wrapMode: Text.WordWrap
                                }
                            }

                            // Live Audit Steps Card
                            Rectangle {
                                visible: (BackupService.lastAuditSteps || []).length > 0
                                Layout.fillWidth: true
                                implicitHeight: auditCol.implicitHeight + 18
                                radius: 10
                                clip: true
                                color: Theme.cardBg
                                border.width: 1
                                border.color: Theme.borderSubtle

                                ColumnLayout {
                                    id: auditCol
                                    anchors.fill: parent
                                    anchors.margins: 9
                                    spacing: 4

                                    Text {
                                        Layout.fillWidth: true
                                        text: "Audit Trail"
                                        color: Theme.textSub
                                        font.family: Theme.fontSans
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                    }
                                    Repeater {
                                        model: BackupService.lastAuditSteps
                                        delegate: RowLayout {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            spacing: 6
                                            SvgIcon {
                                                sourceName: modelData.status === "ok" ? "check" : (modelData.status === "warn" ? "alert-triangle" : (modelData.status === "fail" ? "close" : "circle-dot"))
                                                iconSize: 12
                                                color: modelData.status === "ok" ? Theme.ok : (modelData.status === "warn" ? Theme.warn : (modelData.status === "fail" ? Theme.dangerText : Theme.info))
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                text: modelData.detail
                                                color: Theme.text
                                                font.family: Theme.fontSans
                                                font.pixelSize: 11
                                                elide: Text.ElideRight
                                            }
                                        }
                                    }
                                }
                            }

                            SectionLabel { text: "User Data Backup (.pak Store & Restore)" }
                            SettingGroup {
                                SettingRow {
                                    showDivider: false
                                    iconName: "archive"
                                    title: "Data Backup (.pak Archive)"
                                    subtitle: (BackupService.backingUpData || BackupService.restoringData || BackupService.importingPak)
                                        ? BackupService.statusText
                                        : ("Standard ZIP archive saved as .pak • " + BackupService.selectedFolderCount + " folders selected")
                                    searchKeywords: "data backup pak zip store home folders documents projects"
                                    RowLayout {
                                        spacing: 8
                                        CtrlBtn {
                                            text: "Open Store"
                                            ghost: true
                                            onClicked: {
                                                if (root.shellState) root.shellState.openFilesAt(BackupService.dataBackupDir);
                                                else BackupService.openBackupFolder("data");
                                            }
                                        }
                                        CtrlBtn {
                                            text: "Restore .pak..."
                                            ghost: true
                                            enabled: !BackupService.busy
                                            onClicked: {
                                                if (root.shellState) {
                                                    root.shellState.openFilePicker({
                                                        title: "Select .pak Backup File",
                                                        acceptLabel: "Inspect / Restore",
                                                        sourceLabel: "Backup & Restore",
                                                        initialFolder: BackupService.dataBackupDir,
                                                        returnSettingsPage: "backup",
                                                        filters: [{ label: "Paithosh Data Backup (*.pak)", patterns: [{ kind: 0, pattern: "*.pak" }] }],
                                                        onSelected: function(path) {
                                                            if (path && path !== "") BackupService.inspectPak(path);
                                                        }
                                                    });
                                                }
                                            }
                                        }
                                        CtrlBtn {
                                            text: BackupService.backingUpData ? "Packing .pak..." : ("Backup Data (" + BackupService.selectedFolderCount + ")")
                                            enabled: !BackupService.busy && BackupService.selectedFolderCount > 0
                                            onClicked: BackupService.createDataBackup()
                                        }
                                    }
                                }
                                SettingRow {
                                    iconName: "folder"
                                    title: ".pak Store Folder"
                                    subtitle: BackupService.dataBackupDir
                                    searchKeywords: "pak store folder directory path"
                                    CtrlBtn {
                                        text: "Change Folder"
                                        ghost: true
                                        enabled: !BackupService.busy
                                        onClicked: {
                                            if (root.shellState) {
                                                root.shellState.openFolderPicker({
                                                    title: "Select .pak Store Directory",
                                                    acceptLabel: "Use Store Folder",
                                                    sourceLabel: "Backup Store",
                                                    initialFolder: BackupService.dataBackupDir,
                                                    returnSettingsPage: "backup",
                                                    onSelected: function(path) {
                                                        if (path && path !== "") BackupService.setDataStoreDir(path);
                                                    }
                                                });
                                            }
                                        }
                                    }
                                }
                                SettingRow {
                                    iconName: "bolt"
                                    title: "Exclude cache & build artifacts"
                                    subtitle: "Skip .cache, node_modules, target, __pycache__ & venv (keeps .git intact)"
                                    searchKeywords: "exclude cache node_modules target venv"
                                    CtrlSwitch {
                                        checked: BackupService.excludeHeavyCache
                                        onToggled: (v) => BackupService.setExcludeHeavyCache(v)
                                    }
                                }
                            }

                            // Data Error Banner (isolated from System errors)
                            Rectangle {
                                visible: BackupService.dataError !== ""
                                Layout.fillWidth: true
                                implicitHeight: dataErrText.implicitHeight + 16
                                radius: 10
                                clip: true
                                color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.12)
                                border.width: 1
                                border.color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.40)

                                Text {
                                    id: dataErrText
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    text: "Data Backup Error: " + BackupService.dataError
                                    color: Theme.dangerText
                                    font.family: Theme.fontSans
                                    font.pixelSize: 11
                                    wrapMode: Text.WordWrap
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                SectionLabel {
                                    Layout.fillWidth: true
                                    text: "Important /home folders"
                                }
                                CtrlBtn {
                                    text: (BackupService.existingFolderCount > 0 && BackupService.selectedFolderCount === BackupService.existingFolderCount) ? "Deselect all" : "Select all"
                                    ghost: true
                                    enabled: !BackupService.busy && BackupService.existingFolderCount > 0
                                    onClicked: BackupService.setAllDataFolders(BackupService.selectedFolderCount !== BackupService.existingFolderCount)
                                }
                            }
                            SettingGroup {
                                Repeater {
                                    model: BackupService.dataFolders
                                    delegate: SettingRow {
                                        required property var modelData
                                        required property int index
                                        showDivider: index > 0
                                        title: modelData.label
                                        subtitle: "~/" + modelData.relPath + (modelData.exists ? (modelData.sizeText !== "" ? " • " + modelData.sizeText : " • Ready") : " • Not found")
                                        CtrlTickBox {
                                            checked: modelData.selected
                                            enabled: !BackupService.busy && modelData.exists
                                            onToggled: BackupService.toggleDataFolder(index)
                                        }
                                    }
                                }
                            }

                            SectionLabel { text: "Saved system snapshots (" + BackupService.systemBackups.length + ")" }
                            SettingGroup {
                                Repeater {
                                    model: BackupService.systemBackups
                                    delegate: SettingRow {
                                        required property var modelData
                                        required property int index
                                        showDivider: index > 0
                                        iconName: modelData.hasBtrfsSnap ? "shield" : "hard-drive"
                                        title: modelData.id
                                        subtitle: (modelData.dateText || "Unknown")
                                            + (modelData.sizeText !== "" ? (" • " + modelData.sizeText) : "")
                                            + (modelData.hasBtrfsSnap
                                                ? (" • Btrfs Verified" + (modelData.kernel ? (" (" + modelData.kernel + ")") : ""))
                                                : " • Archive Only (No Btrfs Snapshot)")
                                            + (modelData.reason !== "" ? (" • " + modelData.reason) : "")
                                        RowLayout {
                                            spacing: 6
                                            CtrlBtn {
                                                visible: modelData.hasBtrfsSnap
                                                text: "Verify"
                                                ghost: true
                                                enabled: !BackupService.busy
                                                onClicked: BackupService.verifySystemBackup(modelData.id)
                                            }
                                            CtrlBtn {
                                                visible: modelData.hasBtrfsSnap && !modelData.isPreRollback
                                                text: "Rollback"
                                                ghost: true
                                                danger: true
                                                enabled: !BackupService.busy && BackupService.stagedRollback === null
                                                onClicked: BackupService.requestRollbackSystemBackup(modelData.id)
                                            }
                                            CtrlBtn {
                                                text: "Delete"
                                                ghost: true
                                                enabled: !BackupService.busy
                                                onClicked: BackupService.deleteBackup("system", modelData.id, modelData.hasBtrfsSnap)
                                            }
                                        }
                                    }
                                }
                                SettingRow {
                                    visible: BackupService.systemBackups.length === 0
                                    showDivider: false
                                    iconName: "shield"
                                    title: "No system backups yet"
                                    subtitle: "Run Backup System above or enable Pre-Update System Backup when updating packages."
                                }
                            }

                            SectionLabel { text: ".pak Data Store (" + BackupService.dataBackups.length + ")" }
                            SettingGroup {
                                Repeater {
                                    model: BackupService.dataBackups
                                    delegate: SettingRow {
                                        required property var modelData
                                        required property int index
                                        showDivider: index > 0
                                        iconName: "archive"
                                        title: modelData.name
                                        subtitle: modelData.dateText + " • " + modelData.sizeText
                                            + (modelData.corrupt ? " • Corrupt Archive" : (modelData.legacyZip ? " • Legacy .zip" : " • .pak (ZIP)"))
                                            + (modelData.fileCount > 0 ? (" • " + modelData.fileCount + " files") : "")
                                            + (modelData.foldersText !== "" ? (" • " + modelData.foldersText) : "")
                                        RowLayout {
                                            spacing: 6
                                            CtrlBtn {
                                                text: "Inspect"
                                                ghost: true
                                                enabled: !BackupService.busy
                                                onClicked: BackupService.inspectPak(modelData.path)
                                            }
                                            CtrlBtn {
                                                text: (BackupService.restoringData && BackupService.activeRestorePath === modelData.path) ? "Restoring..." : "Restore"
                                                ghost: true
                                                enabled: !BackupService.busy && !modelData.corrupt
                                                onClicked: BackupService.restoreDataBackup(modelData.path, "staged", "")
                                            }
                                            CtrlBtn {
                                                text: "Delete"
                                                ghost: true
                                                enabled: !BackupService.busy
                                                onClicked: BackupService.deleteBackup("data", modelData.path, false)
                                            }
                                        }
                                    }
                                }
                                SettingRow {
                                    visible: BackupService.dataBackups.length === 0
                                    showDivider: false
                                    iconName: "minus"
                                    title: "No .pak backups in store yet"
                                    subtitle: "Select /home folders above and click Backup Data to save a .pak file, or import an existing .pak."
                                }
                            }
                        }
                        }

                        // ==================== 7. NETWORK ====================
                        Loader {
                            Layout.fillWidth: true
                            Layout.preferredHeight: item ? item.implicitHeight : 0
                            visible: root.currentPage === "network"
                            active: root.currentPage === "network"
                            sourceComponent: ColumnLayout {
                            spacing: 10
                            SectionLabel { text: "Network options" }
                            HubCard { iconName: "wifi"; title: "Wi-Fi"; subtitle: "Wireless networks, SSID & signal"; pillText: NetworkService.wifiEnabled ? NetworkService.activeSsid : "Off"; onTriggered: { root.openPage("wifi"); NetworkService.refreshNetworks(true); } }
                            HubCard {
                                iconName: "shield"
                                title: "VPN & Proxy"
                                subtitle: "WireGuard, Tailscale & HTTP proxy"
                                pillText: VpnProxyService.tsConnected
                                    ? ("Tailscale • " + (VpnProxyService.tsShieldsUp ? "Locked" : "Connected"))
                                    : (VpnProxyService.vpnActive ? ("WireGuard • " + VpnProxyService.activeTunnel) : "Standby")
                                onTriggered: root.openPage("vpn")
                            }
                            HubCard {
                                iconName: "message-square"
                                title: "Discord RPC"
                                subtitle: "Live presence & Linux larper persona"
                                pillText: !DiscordRpcService.enabled ? "Off" : (DiscordRpcService.connected ? "Connected" : (DiscordRpcService.yielding ? "Yielding" : "Discord Offline"))
                                onTriggered: root.openPage("discord_rpc")
                            }
                            HubCard {
                                iconName: "smartphone"
                                title: "KDE Connect & Share"
                                subtitle: "Wireless phone pairing, controls & file drop"
                                pillText: KdeConnectService.online
                                    ? (KdeConnectService.deviceName + " • Connected")
                                    : (KdeConnectService.devices.length > 0 ? (KdeConnectService.devices.length + " paired • Offline") : "No device")
                                onTriggered: root.openPage("kde_connect")
                            }

                            SectionLabel { text: "Nearby settings" }
                            SettingGroup {
                                SettingRow {
                                    showDivider: false; iconName: "wifi"
                                    title: "Wi-Fi Radio (" + NetworkService.wifiDevice + ")"
                                    subtitle: NetworkService.wifiEnabled
                                        ? (NetworkService.activeSsid !== "Disconnected" ? ("Connected to " + NetworkService.activeSsid) : "Not connected")
                                        : "Wi-Fi is turned off"
                                    CtrlSwitch { checked: NetworkService.wifiEnabled; onToggled: (v) => NetworkService.setWifiEnabled(v) }
                                }
                            }
                        }
                        }

                        // ==================== 8. WIFI ====================
                        Loader {
                            Layout.fillWidth: true
                            Layout.preferredHeight: item ? item.implicitHeight : 0
                            visible: root.currentPage === "wifi"
                            active: root.currentPage === "wifi"
                            sourceComponent: ColumnLayout {
                                id: wifiPage
                                spacing: Theme.sectionSpacing

                                function openPrompt(ssid, isHidden) {
                                    root.wifiPromptHidden = !!isHidden;
                                    root.wifiPromptSsid = ssid || "";
                                    root.wifiPromptPassword = "";
                                    root.wifiPromptShowPassword = false;
                                    root.wifiPromptError = "";
                                    root.wifiShowPrompt = true;
                                    Qt.callLater(() => {
                                        if (root.wifiPromptHidden) wifiSsidField.forceFocus();
                                        else wifiPasswordField.forceFocus();
                                    });
                                }

                                function closePrompt() {
                                    root.wifiShowPrompt = false;
                                    root.wifiPromptPassword = "";
                                    root.wifiPromptError = "";
                                    root.wifiPromptShowPassword = false;
                                }

                                function submitPrompt() {
                                    const ssid = root.wifiPromptSsid.trim();
                                    if (ssid === "") {
                                        root.wifiPromptError = "Enter a network name";
                                        wifiSsidField.shake();
                                        wifiSsidField.forceFocus();
                                        return;
                                    }
                                    if (!root.wifiPromptHidden && root.wifiPromptPassword.length === 0) {
                                        root.wifiPromptError = "Enter the network password";
                                        wifiPasswordField.shake();
                                        wifiPasswordField.forceFocus();
                                        return;
                                    }
                                    root.wifiPromptError = "";
                                    NetworkService.connectToNetwork(ssid, root.wifiPromptPassword, root.wifiPromptHidden);
                                    closePrompt();
                                }

                                Connections {
                                    target: NetworkService
                                    function onPasswordPromptNeededSsidChanged() {
                                        const needed = NetworkService.passwordPromptNeededSsid;
                                        if (needed !== "" && NetworkService.wifiEnabled) {
                                            wifiPage.openPrompt(needed, false);
                                            root.wifiPromptError = "Password required or changed";
                                        }
                                    }
                                }

                                // 1. Radio & active connection status
                                UI.SettingGroup {
                                    UI.SettingRow {
                                        showDivider: false
                                        iconName: "wifi"
                                        iconColor: NetworkService.wifiEnabled && NetworkService.activeSsid !== "Disconnected" && NetworkService.activeSsid !== "Off"
                                            ? Theme.ok
                                            : (NetworkService.wifiEnabled ? Theme.text : Theme.textMuted)
                                        title: "Wi-Fi"
                                        subtitle: !NetworkService.wifiEnabled
                                            ? "Turned off"
                                            : (NetworkService.activeSsid !== "Disconnected" && NetworkService.activeSsid !== "Off"
                                                ? ("Connected to " + NetworkService.activeSsid)
                                                : (NetworkService.scanning ? "Scanning nearby networks" : "Not connected"))
                                        UI.Toggle {
                                            checked: NetworkService.wifiEnabled
                                            onToggled: (v) => {
                                                if (!v) wifiPage.closePrompt();
                                                NetworkService.setWifiEnabled(v);
                                            }
                                        }
                                    }
                                }

                                // 2. Error banner (animated fade + collapse)
                                Rectangle {
                                    id: wifiErrorBanner
                                    readonly property bool shown: NetworkService.lastError !== ""
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: shown ? (wifiErrRow.implicitHeight + 20) : 0
                                    opacity: shown ? 1.0 : 0.0
                                    visible: opacity > 0.01 || Layout.preferredHeight > 1
                                    radius: Theme.radiusCard
                                    clip: true
                                    color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.12)
                                    border.width: 1
                                    border.color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.38)
                                    Behavior on Layout.preferredHeight { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                                    Behavior on opacity { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }

                                    RowLayout {
                                        id: wifiErrRow
                                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 8 }
                                        spacing: 10
                                        SvgIcon { sourceName: "alert-triangle"; iconSize: 15; color: Theme.dangerText }
                                        Text {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            text: NetworkService.lastError
                                            color: Theme.dangerText
                                            font.family: Theme.fontSans
                                            font.pixelSize: 12
                                            wrapMode: Text.WordWrap
                                        }
                                        UI.Button {
                                            text: "Dismiss"
                                            variant: "subtle"
                                            fixedHeight: 26
                                            onClicked: NetworkService.clearError()
                                        }
                                    }
                                }

                                // 3. Inline expandable connect / hidden network card
                                Rectangle {
                                    id: wifiPromptCard
                                    readonly property bool shown: root.wifiShowPrompt && NetworkService.wifiEnabled
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: shown ? (promptCol.implicitHeight + 28) : 0
                                    opacity: shown ? 1.0 : 0.0
                                    visible: opacity > 0.01 || Layout.preferredHeight > 1
                                    radius: Theme.radiusCard
                                    clip: true
                                    color: Theme.cardBg
                                    border.width: 1
                                    border.color: Theme.borderSubtle
                                    Behavior on Layout.preferredHeight { NumberAnimation { duration: Theme.springMs; easing.type: Theme.motionEasing; easing.overshoot: 0.75 } }
                                    Behavior on opacity { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }

                                    ColumnLayout {
                                        id: promptCol
                                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
                                        spacing: 10

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            SvgIcon { sourceName: root.wifiPromptHidden ? "plus" : "lock"; iconSize: 15; color: Theme.textSub }
                                            Text {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                elide: Text.ElideRight
                                                text: root.wifiPromptHidden ? "Join hidden network" : ("Connect to " + root.wifiPromptSsid)
                                                color: Theme.text
                                                font.family: Theme.fontSans
                                                font.pixelSize: 13
                                                font.weight: Font.DemiBold
                                            }
                                        }

                                        UI.InputField {
                                            id: wifiSsidField
                                            visible: root.wifiPromptHidden
                                            Layout.fillWidth: true
                                            surface: "pill"
                                            placeholder: "Network name (SSID)"
                                            text: root.wifiPromptSsid
                                            errorText: root.wifiPromptHidden && root.wifiPromptError !== "" && root.wifiPromptSsid.trim() === "" ? root.wifiPromptError : ""
                                            onTextChanged: {
                                                if (root.wifiPromptSsid !== text) root.wifiPromptSsid = text;
                                                if (root.wifiPromptError !== "") root.wifiPromptError = "";
                                            }
                                            onAccepted: wifiPasswordField.forceFocus()
                                            onEscapePressed: wifiPage.closePrompt()
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            UI.InputField {
                                                id: wifiPasswordField
                                                Layout.fillWidth: true
                                                surface: "pill"
                                                placeholder: root.wifiPromptHidden ? "Password (optional)" : "Password"
                                                password: !root.wifiPromptShowPassword
                                                clearable: false
                                                text: root.wifiPromptPassword
                                                errorText: (!root.wifiPromptHidden || root.wifiPromptSsid.trim() !== "") ? root.wifiPromptError : ""
                                                onTextChanged: {
                                                    if (root.wifiPromptPassword !== text) root.wifiPromptPassword = text;
                                                    if (root.wifiPromptError !== "") root.wifiPromptError = "";
                                                }
                                                onAccepted: wifiPage.submitPrompt()
                                                onEscapePressed: wifiPage.closePrompt()
                                            }
                                            UI.Button {
                                                iconName: root.wifiPromptShowPassword ? "eye-off" : "eye"
                                                variant: "secondary"
                                                fixedWidth: 32
                                                fixedHeight: Theme.inputHeight
                                                onClicked: root.wifiPromptShowPassword = !root.wifiPromptShowPassword
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            Item { Layout.fillWidth: true }
                                            UI.Button {
                                                text: "Cancel"
                                                variant: "secondary"
                                                onClicked: wifiPage.closePrompt()
                                            }
                                            UI.Button {
                                                text: "Connect"
                                                variant: "primary"
                                                onClicked: wifiPage.submitPrompt()
                                            }
                                        }
                                    }
                                }

                                // 4. Available networks header
                                RowLayout {
                                    Layout.fillWidth: true
                                    visible: NetworkService.wifiEnabled
                                    spacing: 8
                                    UI.SectionLabel {
                                        Layout.fillWidth: false
                                        Layout.topMargin: 0
                                        text: "Available networks"
                                    }
                                    Text {
                                        text: String(NetworkService.networks.length)
                                        color: Theme.textMuted
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                    }
                                    Item { Layout.fillWidth: true }
                                    UI.Button {
                                        iconName: "refresh"
                                        text: NetworkService.scanning ? "Scanning" : "Scan"
                                        variant: "secondary"
                                        enabled: !NetworkService.scanning
                                        onClicked: NetworkService.refreshNetworks(true)
                                    }
                                }

                                // 5. Available networks list
                                UI.SettingGroup {
                                    visible: NetworkService.wifiEnabled
                                    Repeater {
                                        model: NetworkService.networks
                                        delegate: UI.SettingRow {
                                            required property var modelData
                                            required property int index
                                            readonly property bool isConnectingThis: NetworkService.connecting && NetworkService.connectingSsid === modelData.ssid
                                            showDivider: index > 0
                                            iconName: {
                                                const s = Number(modelData.signal || 0);
                                                if (s >= 75) return "wifi-4";
                                                if (s >= 50) return "wifi-3";
                                                if (s >= 25) return "wifi-2";
                                                return "wifi-1";
                                            }
                                            iconColor: modelData.inUse ? Theme.ok : Theme.textSub
                                            title: modelData.ssid
                                            subtitle: {
                                                const parts = [];
                                                if (modelData.inUse) parts.push("Connected");
                                                else if (modelData.saved) parts.push("Saved");
                                                else parts.push(modelData.security ? "Secured" : "Open");
                                                if (modelData.band) parts.push(modelData.band);
                                                if (modelData.security) parts.push(modelData.security);
                                                parts.push(modelData.signal + "%");
                                                return parts.join(" • ");
                                            }
                                            UI.Button {
                                                text: modelData.inUse
                                                    ? "Disconnect"
                                                    : (isConnectingThis ? "Connecting" : "Connect")
                                                variant: modelData.inUse ? "danger" : "secondary"
                                                enabled: !NetworkService.connecting || modelData.inUse
                                                onClicked: {
                                                    if (modelData.inUse) {
                                                        NetworkService.disconnectActive();
                                                    } else if (modelData.saved || !modelData.security) {
                                                        wifiPage.closePrompt();
                                                        NetworkService.connectToNetwork(modelData.ssid, "", false);
                                                    } else {
                                                        wifiPage.openPrompt(modelData.ssid, false);
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    UI.SettingRow {
                                        visible: NetworkService.networks.length === 0
                                        showDivider: false
                                        iconName: "wifi"
                                        iconColor: Theme.textMuted
                                        title: NetworkService.scanning ? "Scanning for networks" : "No networks found"
                                        subtitle: NetworkService.scanning ? "Looking for nearby access points" : "Try scanning again or join a hidden network"
                                    }

                                    UI.SettingRow {
                                        showDivider: true
                                        iconName: "plus"
                                        title: "Hidden network"
                                        subtitle: "Enter a network name manually"
                                        UI.Button {
                                            text: "Join"
                                            variant: "secondary"
                                            onClicked: wifiPage.openPrompt("", true)
                                        }
                                    }
                                }

                                // 6. Saved networks & auto-connect (collapsible dropdown)
                                UI.AdvancedSection {
                                    visible: NetworkService.savedNetworks.length > 0
                                    title: "Saved networks (" + NetworkService.savedNetworks.length + ")"
                                    subtitle: NetworkService.wifiDevice + " • Manage auto-connect & forget profiles"
                                    expanded: false

                                    Repeater {
                                        model: NetworkService.savedNetworks
                                        delegate: UI.SettingRow {
                                            required property var modelData
                                            required property int index
                                            showDivider: index > 0
                                            iconName: modelData.autoconnect ? "lock" : "wifi"
                                            iconColor: modelData.autoconnect ? Theme.text : Theme.textSub
                                            title: modelData.name
                                            subtitle: modelData.autoconnect ? "Auto-connect" : "Manual only"
                                            RowLayout {
                                                spacing: Theme.controlSpacing
                                                UI.Toggle {
                                                    checked: !!modelData.autoconnect
                                                    onToggled: (v) => NetworkService.setAutoconnect(modelData.uuid, v)
                                                }
                                                UI.Button {
                                                    text: "Forget"
                                                    variant: "danger"
                                                    onClicked: NetworkService.forgetNetwork(modelData.uuid)
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // ==================== 9. VPN ====================
                        Loader {
                            Layout.fillWidth: true
                            Layout.preferredHeight: item ? item.implicitHeight : 0
                            visible: root.currentPage === "vpn"
                            active: root.currentPage === "vpn"
                            sourceComponent: ColumnLayout {
                            id: vpnPage
                            spacing: 12
                            property bool showNewConfig: false
                            property string copiedTag: ""

                            Component.onCompleted: VpnProxyService.tsPageOpen = true
                            Component.onDestruction: VpnProxyService.tsPageOpen = false

                            Timer {
                                id: tsCopyResetTimer
                                interval: 1600
                                onTriggered: vpnPage.copiedTag = ""
                            }

                            function copyTsValue(tag, val) {
                                if (!val) return;
                                Quickshell.execDetached(["wl-copy", val]);
                                copiedTag = tag;
                                tsCopyResetTimer.restart();
                            }

                            SectionLabel { text: "WIREGUARD (WG-QUICK)" }

                            SettingGroup {
                                SettingRow {
                                    showDivider: false
                                    iconName: "shield"
                                    title: VpnProxyService.vpnActive ? ("Active: " + VpnProxyService.activeTunnel) : "No active tunnel"
                                    subtitle: VpnProxyService.vpnActive
                                        ? ("Endpoint: " + VpnProxyService.vpnEndpoint + " • DNS: " + VpnProxyService.vpnDns)
                                        : "Import or paste a wg-quick .conf file to connect"
                                    RowLayout {
                                        spacing: 6
                                        CtrlBtn {
                                            text: "Import .conf"
                                            onClicked: VpnProxyService.importConfigFile()
                                        }
                                        CtrlBtn {
                                            text: vpnPage.showNewConfig ? "Cancel" : "Paste Config"
                                            onClicked: vpnPage.showNewConfig = !vpnPage.showNewConfig
                                        }
                                        CtrlBtn {
                                            iconName: "refresh"
                                            ghost: true
                                            onClicked: VpnProxyService.refresh()
                                        }
                                    }
                                }
                            }

                            // Error banner
                            Rectangle {
                                Layout.fillWidth: true
                                visible: VpnProxyService.lastError !== ""
                                implicitHeight: vpnErrText.implicitHeight + 16
                                radius: 10
                                color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.14)
                                border.width: 1
                                border.color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.45)
                                Text {
                                    id: vpnErrText
                                    anchors.fill: parent; anchors.margins: 8
                                    text: VpnProxyService.lastError
                                    color: Theme.dangerText
                                    font.family: Theme.fontSans; font.pixelSize: 11
                                    wrapMode: Text.Wrap
                                }
                            }

                            // Paste / New wg-quick config form
                            Rectangle {
                                Layout.fillWidth: true
                                visible: vpnPage.showNewConfig
                                implicitHeight: newCfgCol.implicitHeight + 20
                                radius: 12
                                color: Theme.cardBg
                                border.width: 1; border.color: Theme.borderSubtle

                                ColumnLayout {
                                    id: newCfgCol
                                    anchors.fill: parent; anchors.margins: 10
                                    spacing: 8

                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Text { text: "Tunnel name:"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 11 }
                                        Rectangle {
                                            Layout.fillWidth: true; height: 28; radius: 7
                                            color: Theme.pillBg; border.width: 1; border.color: Theme.borderSubtle
                                            TextInput {
                                                id: newTunnelName
                                                anchors.fill: parent; anchors.margins: 6
                                                color: Theme.text; font.family: Theme.fontMono; font.pixelSize: 11
                                                text: "wg0"
                                                clip: true
                                            }
                                        }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true; height: 110; radius: 8
                                        color: Theme.pillBg; border.width: 1; border.color: Theme.borderSubtle
                                        Flickable {
                                            anchors.fill: parent; anchors.margins: 6
                                            contentWidth: width; contentHeight: newTunnelBody.implicitHeight
                                            clip: true
                                            TextEdit {
                                                id: newTunnelBody
                                                width: parent.width
                                                color: Theme.text; font.family: Theme.fontMono; font.pixelSize: 10
                                                wrapMode: TextEdit.Wrap
                                                text: "[Interface]\nPrivateKey = \nAddress = 10.0.0.2/32\nDNS = 1.1.1.1\n\n[Peer]\nPublicKey = \nEndpoint = \nAllowedIPs = 0.0.0.0/0"
                                            }
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Item { Layout.fillWidth: true }
                                        CtrlBtn {
                                            text: "Save .conf"
                                            onClicked: {
                                                if (VpnProxyService.saveConfigText(newTunnelName.text, newTunnelBody.text)) {
                                                    vpnPage.showNewConfig = false;
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Tunnel list
                            SettingGroup {
                                visible: VpnProxyService.tunnels.length > 0
                                Repeater {
                                    model: VpnProxyService.tunnels
                                    SettingRow {
                                        required property var modelData
                                        required property int index
                                        showDivider: index > 0
                                        iconName: modelData.active ? "circle-dot" : "circle"
                                        title: modelData.name + (modelData.active ? " (Connected)" : "")
                                        subtitle: "Endpoint: " + modelData.endpoint + " • DNS: " + modelData.dns
                                        RowLayout {
                                            spacing: 8
                                            CtrlBtn {
                                                visible: modelData.userOwned && !modelData.active
                                                text: "Delete"
                                                onClicked: VpnProxyService.deleteConfig(modelData.name)
                                            }
                                            CtrlSwitch {
                                                checked: modelData.active
                                                opacity: (VpnProxyService.busy && VpnProxyService.busyTunnel === modelData.name) ? 0.5 : 1.0
                                                onToggled: () => VpnProxyService.toggleTunnel(modelData.name)
                                            }
                                        }
                                    }
                                }
                            }

                            UI.SectionLabel { text: "TAILSCALE (REMOTE ACCESS)" }

                            UI.SettingGroup {
                                UI.SettingRow {
                                    showDivider: false
                                    iconName: VpnProxyService.tsConnected ? (VpnProxyService.tsShieldsUp ? "lock" : "shield") : "globe"
                                    iconColor: VpnProxyService.tsConnected ? (VpnProxyService.tsShieldsUp ? Theme.warn : Theme.ok) : Theme.textSub
                                    title: !VpnProxyService.tsInstalled
                                        ? "Remote Access VPN Unavailable"
                                        : ((!VpnProxyService.tsDaemonRunning || !VpnProxyService.tsOperatorReady)
                                            ? "Step 1: Enable Remote Access Service"
                                            : (!VpnProxyService.tsLoggedIn
                                                ? "Step 2: Sign in to Tailscale"
                                                : (VpnProxyService.tsConnected
                                                    ? (VpnProxyService.tsShieldsUp ? "Connected (Incoming Blocked)" : "Remote Access Connected")
                                                    : "Signed In • Disconnected")))
                                    subtitle: !VpnProxyService.tsInstalled
                                        ? "Required VPN package is not installed on this system"
                                        : ((!VpnProxyService.tsDaemonRunning || !VpnProxyService.tsOperatorReady)
                                            ? "One-time setup to start the VPN service for your account"
                                            : (!VpnProxyService.tsLoggedIn
                                                ? (VpnProxyService.tsWaitingLogin
                                                    ? "Waiting for browser sign-in to complete..."
                                                    : "Sign in with Google, GitHub, or Passkey to link this PC")
                                                : ((VpnProxyService.tsAccountName !== "" ? VpnProxyService.tsAccountName : "Tailnet")
                                                    + (VpnProxyService.tsSelfIp !== "" ? (" • " + VpnProxyService.tsSelfIp) : ""))))

                                    RowLayout {
                                        spacing: 8
                                        UI.Button {
                                            visible: VpnProxyService.tsInstalled && (!VpnProxyService.tsDaemonRunning || !VpnProxyService.tsOperatorReady)
                                            text: VpnProxyService.tsBusy ? "Enabling..." : "Enable Service"
                                            variant: "primary"
                                            enabled: !VpnProxyService.tsBusy
                                            onClicked: VpnProxyService.setupTailscale()
                                        }
                                        UI.Button {
                                            visible: VpnProxyService.tsInstalled && VpnProxyService.tsDaemonRunning && VpnProxyService.tsOperatorReady && !VpnProxyService.tsLoggedIn && !VpnProxyService.tsWaitingLogin
                                            text: VpnProxyService.tsBusy ? "Starting..." : "Sign In"
                                            variant: "primary"
                                            enabled: !VpnProxyService.tsBusy
                                            onClicked: VpnProxyService.tailscaleSignIn("")
                                        }
                                        UI.Button {
                                            visible: VpnProxyService.tsWaitingLogin && VpnProxyService.tsAuthUrl !== ""
                                            text: "Open Login"
                                            variant: "primary"
                                            onClicked: VpnProxyService.openTailscaleLoginUrl()
                                        }
                                        UI.Button {
                                            visible: VpnProxyService.tsWaitingLogin
                                            text: "Cancel"
                                            variant: "subtle"
                                            onClicked: VpnProxyService.tailscaleCancelLogin()
                                        }
                                        UI.Toggle {
                                            visible: VpnProxyService.tsInstalled && VpnProxyService.tsDaemonRunning && VpnProxyService.tsOperatorReady && VpnProxyService.tsLoggedIn
                                            checked: VpnProxyService.tsConnected
                                            enabled: !VpnProxyService.tsBusy
                                            onToggled: (v) => VpnProxyService.tailscaleSetConnected(v)
                                        }
                                    }
                                }

                                // Security toggle: Shields Up (block incoming while staying connected)
                                Item {
                                    Layout.fillWidth: true
                                    readonly property bool showShieldsRow: VpnProxyService.tsInstalled && VpnProxyService.tsDaemonRunning && VpnProxyService.tsOperatorReady && VpnProxyService.tsConnected
                                    Layout.preferredHeight: showShieldsRow ? shieldsRowInner.implicitHeight : 0
                                    opacity: showShieldsRow ? 1.0 : 0.0
                                    visible: Layout.preferredHeight > 0.5
                                    clip: true
                                    Behavior on Layout.preferredHeight { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                                    Behavior on opacity { NumberAnimation { duration: Math.max(80, Math.round(Theme.smoothMs * 0.8)); easing.type: Easing.OutCubic } }

                                    UI.SettingRow {
                                        id: shieldsRowInner
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        showDivider: true
                                        iconName: "lock"
                                        iconColor: VpnProxyService.tsShieldsUp ? Theme.warn : Theme.textSub
                                        title: "Block Incoming Connections"
                                        subtitle: "Lock remote access from your phone while staying connected"
                                        UI.Toggle {
                                            checked: VpnProxyService.tsShieldsUp
                                            enabled: !VpnProxyService.tsBusy
                                            onToggled: (v) => VpnProxyService.tailscaleSetShieldsUp(v)
                                        }
                                    }
                                }

                                // P2P & Connection Method single-select dropdown (Direct P2P recommended for lowest latency)
                                Item {
                                    Layout.fillWidth: true
                                    readonly property bool showMethodsRow: VpnProxyService.tsInstalled && VpnProxyService.tsDaemonRunning && VpnProxyService.tsOperatorReady
                                    Layout.preferredHeight: showMethodsRow ? methodsRowInner.implicitHeight : 0
                                    opacity: showMethodsRow ? 1.0 : 0.0
                                    visible: Layout.preferredHeight > 0.5
                                    clip: true
                                    Behavior on Layout.preferredHeight { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                                    Behavior on opacity { NumberAnimation { duration: Math.max(80, Math.round(Theme.smoothMs * 0.8)); easing.type: Easing.OutCubic } }

                                    UI.SettingRow {
                                        id: methodsRowInner
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        showDivider: true
                                        iconName: "activity"
                                        title: "Connection Method"
                                        subtitle: "Direct P2P (UDP) gives the lowest latency"
                                        searchKeywords: "tailscale p2p direct udp peer relay subnet routes lan connection latency"
                                        UI.Dropdown {
                                            minMenuWidth: 230
                                            enabled: !VpnProxyService.tsBusy && !VpnProxyService.tsMethodsBusy
                                            options: [
                                                { value: "p2p", label: "Direct P2P (Recommended)" },
                                                { value: "peer_relay", label: "Peer Relay (UDP)" },
                                                { value: "subnet_routes", label: "Subnet Routes" },
                                                { value: "lan_access", label: "Local LAN Access" }
                                            ]
                                            currentValue: VpnProxyService.tsConnectionMode
                                            onSelected: (v) => VpnProxyService.tailscaleSetConnectionMode(String(v))
                                        }
                                    }
                                }
                            }

                            // Tailscale error banner
                            Rectangle {
                                Layout.fillWidth: true
                                readonly property bool showTsErr: VpnProxyService.tsError !== ""
                                Layout.preferredHeight: showTsErr ? (tsErrText.implicitHeight + 16) : 0
                                opacity: showTsErr ? 1.0 : 0.0
                                visible: Layout.preferredHeight > 0.5
                                clip: true
                                radius: 10
                                color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.14)
                                border.width: 1
                                border.color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.45)
                                Behavior on Layout.preferredHeight { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                                Behavior on opacity { NumberAnimation { duration: Math.max(80, Math.round(Theme.smoothMs * 0.8)); easing.type: Easing.OutCubic } }
                                Text {
                                    id: tsErrText
                                    anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 8
                                    text: VpnProxyService.tsError
                                    color: Theme.dangerText
                                    font.family: Theme.fontSans; font.pixelSize: 11
                                    wrapMode: Text.Wrap
                                }
                            }

                            // Phone Remote Access Guide (KDE Connect + Moonlight)
                            Item {
                                Layout.fillWidth: true
                                readonly property bool showGuide: VpnProxyService.tsConnected && VpnProxyService.tsSelfIp !== ""
                                Layout.preferredHeight: showGuide ? tsGuideGroup.implicitHeight : 0
                                opacity: showGuide ? 1.0 : 0.0
                                visible: Layout.preferredHeight > 0.5
                                clip: true
                                Behavior on Layout.preferredHeight { NumberAnimation { duration: Theme.springMs; easing.type: Theme.motionEasing; easing.overshoot: Theme.springOvershoot } }
                                Behavior on opacity { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }

                                UI.SettingGroup {
                                    id: tsGuideGroup
                                    anchors.left: parent.left
                                    anchors.right: parent.right

                                    UI.SettingRow {
                                        showDivider: false
                                        iconName: "globe"
                                        title: "This PC's Tailscale Address"
                                        subtitle: VpnProxyService.tsSelfIp + (VpnProxyService.tsSelfDns !== "" ? (" • " + VpnProxyService.tsSelfDns) : "")
                                        monoSubtitle: true
                                        RowLayout {
                                            spacing: 6
                                            UI.Button {
                                                text: vpnPage.copiedTag === "ip" ? "Copied" : "Copy IP"
                                                iconName: "copy"
                                                variant: "subtle"
                                                onClicked: vpnPage.copyTsValue("ip", VpnProxyService.tsSelfIp)
                                            }
                                            UI.Button {
                                                visible: VpnProxyService.tsSelfDns !== ""
                                                text: vpnPage.copiedTag === "dns" ? "Copied" : "Copy DNS"
                                                variant: "subtle"
                                                onClicked: vpnPage.copyTsValue("dns", VpnProxyService.tsSelfDns)
                                            }
                                        }
                                    }

                                    UI.SettingRow {
                                        iconName: "smartphone"
                                        title: "KDE Connect (Phone)"
                                        subtitle: "On your phone: Add devices by IP and enter the Tailscale IP above"
                                        UI.Button {
                                            text: "KDE Connect"
                                            iconName: "external-link"
                                            variant: "secondary"
                                            onClicked: root.openPage("kde_connect")
                                        }
                                    }

                                    UI.SettingRow {
                                        iconName: "monitor"
                                        title: "Remote Desktop (Moonlight)"
                                        subtitle: "On your phone: Moonlight → Add PC and enter the Tailscale IP above"
                                        UI.Button {
                                            text: "Remote Desktop"
                                            iconName: "external-link"
                                            variant: "secondary"
                                            onClicked: root.openPage("accessibility")
                                        }
                                    }
                                }
                            }

                            // Tailnet Devices list
                            Item {
                                Layout.fillWidth: true
                                readonly property bool showPeers: VpnProxyService.tsConnected && (VpnProxyService.tsPeers || []).length > 0
                                Layout.preferredHeight: showPeers ? tsPeersGroup.implicitHeight : 0
                                opacity: showPeers ? 1.0 : 0.0
                                visible: Layout.preferredHeight > 0.5
                                clip: true
                                Behavior on Layout.preferredHeight { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                                Behavior on opacity { NumberAnimation { duration: Math.max(80, Math.round(Theme.smoothMs * 0.8)); easing.type: Easing.OutCubic } }

                                UI.SettingGroup {
                                    id: tsPeersGroup
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    Repeater {
                                        model: VpnProxyService.tsPeers || []
                                        UI.SettingRow {
                                            required property var modelData
                                            required property int index
                                            showDivider: index > 0
                                            iconName: (modelData.os === "android" || modelData.os === "iOS") ? "smartphone" : "monitor"
                                            iconColor: modelData.online ? Theme.text : Theme.textMuted
                                            title: modelData.name || "Device"
                                            subtitle: (modelData.ip || "—") + " • " + (modelData.online ? "Online" : "Offline")
                                            monoSubtitle: true
                                            UI.Button {
                                                visible: Boolean(modelData.ip)
                                                text: vpnPage.copiedTag === ("peer-" + index) ? "Copied" : "Copy"
                                                variant: "subtle"
                                                onClicked: vpnPage.copyTsValue("peer-" + index, modelData.ip)
                                            }
                                        }
                                    }
                                }
                            }

                            // Advanced Tailscale options (Auth Key + Sign Out)
                            Item {
                                Layout.fillWidth: true
                                readonly property bool showAdv: VpnProxyService.tsInstalled && VpnProxyService.tsDaemonRunning && VpnProxyService.tsOperatorReady
                                Layout.preferredHeight: showAdv ? tsAdvSection.implicitHeight : 0
                                opacity: showAdv ? 1.0 : 0.0
                                visible: Layout.preferredHeight > 0.5
                                clip: true
                                Behavior on Layout.preferredHeight { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                                Behavior on opacity { NumberAnimation { duration: Math.max(80, Math.round(Theme.smoothMs * 0.8)); easing.type: Easing.OutCubic } }

                                UI.AdvancedSection {
                                    id: tsAdvSection
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    expanded: false
                                    title: "Tailscale Advanced & Session"
                                    subtitle: "Sign in with an auth key or revoke this device's session"

                                    UI.SettingRow {
                                        showDivider: false
                                        iconName: "lock"
                                        title: "Sign In with Auth Key"
                                        subtitle: "Connect headlessly using a pre-generated Tailscale key"
                                        RowLayout {
                                            spacing: 8
                                            UI.InputField {
                                                id: tsAuthKeyInput
                                                Layout.preferredWidth: 210
                                                placeholder: "tskey-auth-..."
                                                password: true
                                                surface: "pill"
                                                fontFamily: Theme.fontMono
                                                fontSize: 11
                                            }
                                            UI.Button {
                                                text: "Connect"
                                                variant: "secondary"
                                                enabled: !VpnProxyService.tsBusy && tsAuthKeyInput.text.trim() !== ""
                                                onClicked: {
                                                    VpnProxyService.tailscaleSignIn(tsAuthKeyInput.text);
                                                    tsAuthKeyInput.text = "";
                                                }
                                            }
                                        }
                                    }

                                    UI.SettingRow {
                                        visible: VpnProxyService.tsLoggedIn
                                        iconName: "power"
                                        iconColor: Theme.dangerText
                                        title: "Sign Out Device"
                                        subtitle: "Deauthorize this PC from your Tailscale account"
                                        UI.Button {
                                            text: "Sign Out"
                                            variant: "danger"
                                            enabled: !VpnProxyService.tsBusy
                                            onClicked: VpnProxyService.tailscaleSignOut()
                                        }
                                    }

                                    UI.SettingRow {
                                        visible: VpnProxyService.tsInstalled && VpnProxyService.tsDaemonRunning
                                        iconName: "power"
                                        iconColor: Theme.dangerText
                                        title: "Disable Background Service"
                                        subtitle: "Stop Tailscale completely and prevent auto-start on boot"
                                        UI.Button {
                                            text: "Disable Service"
                                            variant: "danger"
                                            enabled: !VpnProxyService.tsBusy
                                            onClicked: VpnProxyService.disableTailscale()
                                        }
                                    }
                                }
                            }

                            SectionLabel { text: "SYSTEM PROXY" }

                            SettingGroup {
                                SettingRow {
                                    showDivider: false
                                    iconName: "repeat"
                                    title: "Enable System Proxy"
                                    subtitle: "Apply gsettings proxy & ~/.config/paithosh/proxy.env"
                                    CtrlSwitch {
                                        checked: VpnProxyService.proxyEnabled
                                        onToggled: (v) => VpnProxyService.applyProxySettings(
                                            v, httpHostInput.text, httpPortInput.text,
                                            socksHostInput.text, socksPortInput.text, VpnProxyService.noProxy
                                        )
                                    }
                                }
                                SettingRow {
                                    title: "HTTP / HTTPS Proxy"
                                    subtitle: "Host and port for HTTP/HTTPS traffic"
                                    RowLayout {
                                        spacing: 6
                                        Rectangle {
                                            width: 120; height: 26; radius: 6
                                            color: Theme.pillBg; border.width: 1; border.color: Theme.borderSubtle
                                            TextInput {
                                                id: httpHostInput
                                                anchors.fill: parent; anchors.margins: 5
                                                color: Theme.text; font.family: Theme.fontMono; font.pixelSize: 11
                                                text: VpnProxyService.proxyHost
                                                clip: true
                                            }
                                        }
                                        Rectangle {
                                            width: 64; height: 26; radius: 6
                                            color: Theme.pillBg; border.width: 1; border.color: Theme.borderSubtle
                                            TextInput {
                                                id: httpPortInput
                                                anchors.fill: parent; anchors.margins: 5
                                                color: Theme.text; font.family: Theme.fontMono; font.pixelSize: 11
                                                text: String(VpnProxyService.proxyPort)
                                                clip: true
                                            }
                                        }
                                    }
                                }
                                SettingRow {
                                    title: "SOCKS5 Proxy"
                                    subtitle: "Host and port for SOCKS5 traffic"
                                    RowLayout {
                                        spacing: 6
                                        Rectangle {
                                            width: 120; height: 26; radius: 6
                                            color: Theme.pillBg; border.width: 1; border.color: Theme.borderSubtle
                                            TextInput {
                                                id: socksHostInput
                                                anchors.fill: parent; anchors.margins: 5
                                                color: Theme.text; font.family: Theme.fontMono; font.pixelSize: 11
                                                text: VpnProxyService.socksHost
                                                clip: true
                                            }
                                        }
                                        Rectangle {
                                            width: 64; height: 26; radius: 6
                                            color: Theme.pillBg; border.width: 1; border.color: Theme.borderSubtle
                                            TextInput {
                                                id: socksPortInput
                                                anchors.fill: parent; anchors.margins: 5
                                                color: Theme.text; font.family: Theme.fontMono; font.pixelSize: 11
                                                text: String(VpnProxyService.socksPort)
                                                clip: true
                                            }
                                        }
                                        CtrlBtn {
                                            text: VpnProxyService.proxyBusy ? "Saving..." : "Apply"
                                            onClicked: VpnProxyService.applyProxySettings(
                                                VpnProxyService.proxyEnabled, httpHostInput.text, httpPortInput.text,
                                                socksHostInput.text, socksPortInput.text, VpnProxyService.noProxy
                                            )
                                        }
                                    }
                                }
                            }
                        }
                        }

                        // ==================== 9b. DISCORD RPC ====================
                        Loader {
                            Layout.fillWidth: true
                            Layout.preferredHeight: item ? item.implicitHeight : 0
                            visible: root.currentPage === "discord_rpc"
                            active: root.currentPage === "discord_rpc"
                            sourceComponent: ColumnLayout {
                                id: rpcPage
                                spacing: 12

                                property bool tooltipPinned: false
                                property int previewElapsedSecs: 0

                                readonly property string previewDetailsText: {
                                    if (DiscordRpcService.connected && DiscordRpcService.currentDetails !== "") {
                                        return DiscordRpcService.currentDetails;
                                    }
                                    switch (DiscordRpcService.preset) {
                                    case "custom":
                                        return DiscordRpcService.customDetails.trim() !== "" ? DiscordRpcService.customDetails.trim() : "Running Paithosh";
                                    case "larper":
                                        return "Compiling kernel with -O3 -funroll-loops";
                                    case "satire":
                                        return "Entirely vibecoded shell";
                                    case "minimal":
                                        return "Paithosh";
                                    case "music":
                                        return MediaService.trackTitle !== ""
                                            ? ((MediaService.isPlaying ? "Listening to " : "Paused: ") + MediaService.trackTitle)
                                            : "Paithosh Music";
                                    case "dj":
                                        return "Crate digging on Mixcloud";
                                    default:
                                        return "Afternoon flow";
                                    }
                                }

                                readonly property string previewStateText: {
                                    if (DiscordRpcService.connected && DiscordRpcService.currentState !== "") {
                                        return DiscordRpcService.currentState;
                                    }
                                    let base = "";
                                    switch (DiscordRpcService.preset) {
                                    case "custom":
                                        base = DiscordRpcService.customState.trim() !== "" ? DiscordRpcService.customState.trim() : "Wayland • Hyprland";
                                        break;
                                    case "larper":
                                        base = "0.2ms bar latency verified";
                                        break;
                                    case "satire":
                                        base = "Built purely to mess around";
                                        break;
                                    case "minimal":
                                        base = "Wayland • Hyprland";
                                        break;
                                    case "music":
                                        base = MediaService.trackArtist !== "" ? ("by " + MediaService.trackArtist) : "Idle • Ready to spin";
                                        break;
                                    case "dj":
                                        base = "Sidechain RMS ducking active";
                                        break;
                                    default:
                                        base = "Wayland • Quickshell";
                                        break;
                                    }
                                    if (DiscordRpcService.showTheme && Theme.activePreset !== "" && base.indexOf(Theme.activePreset) === -1) {
                                        return base + " • " + Theme.activePreset;
                                    }
                                    return base;
                                }

                                readonly property string previewTooltipText: (DiscordRpcService.showVersion && DiscordRpcService.appVersion !== "")
                                    ? ("Paithosh " + DiscordRpcService.appVersion)
                                    : "paithosh"

                                readonly property string formattedElapsed: {
                                    const s = Math.max(0, rpcPage.previewElapsedSecs);
                                    const h = Math.floor(s / 3600);
                                    const m = Math.floor((s % 3600) / 60);
                                    const sec = s % 60;
                                    const mm = (m < 10 ? "0" : "") + m;
                                    const ss = (sec < 10 ? "0" : "") + sec;
                                    return h > 0 ? (h + ":" + mm + ":" + ss) : (mm + ":" + ss);
                                }

                                Timer {
                                    interval: 1000
                                    running: root.currentPage === "discord_rpc" && DiscordRpcService.showElapsed
                                    repeat: true
                                    triggeredOnStart: true
                                    onTriggered: {
                                        if (DiscordRpcService.startTs > 0) {
                                            rpcPage.previewElapsedSecs = Math.max(0, Math.floor(Date.now() / 1000 - DiscordRpcService.startTs));
                                        } else {
                                            rpcPage.previewElapsedSecs += 1;
                                        }
                                    }
                                }

                                // Card 1: Status + Master Toggle (separate ColumnLayout)
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: rpcStatusCol.implicitHeight + 28
                                    radius: 12
                                    clip: true
                                    color: Theme.cardBg
                                    border.width: 1
                                    border.color: Theme.borderSubtle

                                    ColumnLayout {
                                        id: rpcStatusCol
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        spacing: 0

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 12

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                spacing: 3

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 7

                                                    SvgIcon {
                                                        Layout.alignment: Qt.AlignVCenter
                                                        sourceName: DiscordRpcService.connected
                                                            ? "check"
                                                            : (DiscordRpcService.yielding ? "clock" : "info")
                                                        iconSize: 15
                                                        color: DiscordRpcService.connected
                                                            ? Theme.ok
                                                            : (DiscordRpcService.yielding
                                                                ? Theme.warn
                                                                : Theme.textMuted)
                                                        Behavior on color { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                                    }

                                                    Text {
                                                        Layout.fillWidth: true
                                                        Layout.minimumWidth: 0
                                                        text: !DiscordRpcService.enabled
                                                            ? "Presence paused"
                                                            : (DiscordRpcService.connected
                                                                ? "Broadcasting"
                                                                : (DiscordRpcService.yielding ? "Yielding" : "Waiting for Discord"))
                                                        color: Theme.text
                                                        font.family: Theme.fontSans
                                                        font.pixelSize: 14
                                                        font.weight: Font.DemiBold
                                                        elide: Text.ElideRight
                                                    }
                                                }

                                                Text {
                                                    Layout.fillWidth: true
                                                    Layout.minimumWidth: 0
                                                    text: !DiscordRpcService.enabled
                                                        ? "Toggle on to broadcast your Paithosh status to Discord."
                                                        : (DiscordRpcService.connected
                                                            ? "Live activity updates automatically when your preset or track changes."
                                                            : (DiscordRpcService.yielding
                                                                ? "Another RPC app is active. Resumes automatically when it closes."
                                                                : "Connects automatically once Discord opens on this session."))
                                                    color: Theme.textSub
                                                    font.family: Theme.fontSans
                                                    font.pixelSize: 12
                                                    elide: Text.ElideRight
                                                }
                                            }

                                            CtrlSwitch {
                                                Layout.alignment: Qt.AlignVCenter
                                                checked: DiscordRpcService.enabled
                                                onToggled: (v) => DiscordRpcService.enabled = v
                                            }
                                        }
                                    }
                                }

                                // Card 2: Live Discord RPC Preview (separate ColumnLayout)
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: rpcPreviewCol.implicitHeight + 28
                                    radius: 12
                                    color: Theme.cardBg
                                    border.width: 1
                                    border.color: Theme.borderSubtle

                                    ColumnLayout {
                                        id: rpcPreviewCol
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        spacing: 10

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 10

                                            Text {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                text: "Discord preview"
                                                color: Theme.textSub
                                                font.family: Theme.fontSans
                                                font.pixelSize: 12
                                                font.weight: Font.Medium
                                                elide: Text.ElideRight
                                            }

                                            Item {
                                                Layout.alignment: Qt.AlignVCenter
                                                implicitWidth: pinLbl.implicitWidth + 4
                                                implicitHeight: 24

                                                Text {
                                                    id: pinLbl
                                                    anchors.centerIn: parent
                                                    text: rpcPage.tooltipPinned ? "Unpin tooltip" : "Pin tooltip"
                                                    color: pinMouse.containsMouse ? Theme.text : Theme.textSub
                                                    font.family: Theme.fontSans
                                                    font.pixelSize: 11
                                                    font.underline: true
                                                    Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                                }

                                                MouseArea {
                                                    id: pinMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.ArrowCursor
                                                    onClicked: rpcPage.tooltipPinned = !rpcPage.tooltipPinned
                                                }
                                            }

                                            CtrlBtn {
                                                Layout.alignment: Qt.AlignVCenter
                                                text: "Reroll"
                                                enabled: DiscordRpcService.enabled && DiscordRpcService.connected && DiscordRpcService.preset !== "custom"
                                                opacity: enabled ? 1.0 : 0.45
                                                Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                                onClicked: DiscordRpcService.reroll()
                                            }
                                        }

                                        // Miniature Discord Rich Presence Card (true Discord profile proportions)
                                        Item {
                                            Layout.fillWidth: true
                                            implicitHeight: discordCard.implicitHeight + 16
                                            z: 20

                                            Rectangle {
                                                id: discordCard
                                                anchors.centerIn: parent
                                                width: Math.min(parent.width, 320)
                                                implicitHeight: discordCardCol.implicitHeight + 28
                                                radius: 12
                                                color: Theme.surfaceBg
                                                border.width: 1
                                                border.color: Theme.borderSubtle
                                                opacity: (!DiscordRpcService.enabled) ? 0.55 : (DiscordRpcService.connected ? 1.0 : 0.78)
                                                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                                                ColumnLayout {
                                                    id: discordCardCol
                                                    anchors.fill: parent
                                                    anchors.margins: 14
                                                    spacing: 10

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        z: 1
                                                        Text {
                                                            Layout.fillWidth: true
                                                            Layout.minimumWidth: 0
                                                            text: "Playing"
                                                            color: Theme.text
                                                            font.family: Theme.fontSans
                                                            font.pixelSize: 12
                                                            font.weight: Font.DemiBold
                                                            elide: Text.ElideRight
                                                        }
                                                        Text {
                                                            text: "•••"
                                                            color: Theme.textMuted
                                                            font.family: Theme.fontSans
                                                            font.pixelSize: 11
                                                        }
                                                    }

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 12
                                                        z: 50

                                                        // Large icon with hover tooltip (z-lifted above card header)
                                                        Item {
                                                            id: iconWrap
                                                            Layout.alignment: Qt.AlignVCenter
                                                            width: 60
                                                            height: 60
                                                            z: 60

                                                            Rectangle {
                                                                anchors.fill: parent
                                                                radius: 10
                                                                color: Theme.cardBg
                                                                border.width: 1
                                                                border.color: iconMouse.containsMouse ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.28) : Theme.borderSubtle
                                                                Behavior on border.color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }

                                                                Image {
                                                                    anchors.centerIn: parent
                                                                    width: 44
                                                                    height: 44
                                                                    source: Qt.resolvedUrl("../assets/icons/paithosh.svg")
                                                                    sourceSize.width: 96
                                                                    sourceSize.height: 96
                                                                    smooth: true
                                                                }
                                                            }

                                                            MouseArea {
                                                                id: iconMouse
                                                                anchors.fill: parent
                                                                hoverEnabled: true
                                                                cursorShape: Qt.ArrowCursor
                                                            }

                                                            Rectangle {
                                                                id: rpcVersionTooltip
                                                                readonly property bool shown: iconMouse.containsMouse || rpcPage.tooltipPinned
                                                                anchors.left: parent.left
                                                                anchors.bottom: parent.top
                                                                anchors.bottomMargin: shown ? 8 : 4
                                                                width: tooltipLbl.implicitWidth + 16
                                                                height: tooltipLbl.implicitHeight + 10
                                                                radius: 7
                                                                color: Theme.text
                                                                border.width: 1
                                                                border.color: Qt.rgba(0, 0, 0, 0.2)
                                                                opacity: shown ? 1.0 : 0.0
                                                                visible: opacity > 0.01
                                                                z: 100
                                                                Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                                                Behavior on anchors.bottomMargin { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                                                                Text {
                                                                    id: tooltipLbl
                                                                    anchors.centerIn: parent
                                                                    text: rpcPage.previewTooltipText
                                                                    color: Theme.surfaceBg
                                                                    font.family: Theme.fontMono
                                                                    font.pixelSize: 11
                                                                }
                                                            }
                                                        }

                                                        ColumnLayout {
                                                            Layout.fillWidth: true
                                                            Layout.minimumWidth: 0
                                                            Layout.alignment: Qt.AlignVCenter
                                                            spacing: 2

                                                            Text {
                                                                Layout.fillWidth: true
                                                                Layout.minimumWidth: 0
                                                                text: "paithosh"
                                                                color: Theme.text
                                                                font.family: Theme.fontSans
                                                                font.pixelSize: 14
                                                                font.weight: Font.DemiBold
                                                                elide: Text.ElideRight
                                                            }

                                                            Text {
                                                                Layout.fillWidth: true
                                                                Layout.minimumWidth: 0
                                                                text: rpcPage.previewDetailsText
                                                                color: Theme.text
                                                                opacity: 0.88
                                                                font.family: Theme.fontSans
                                                                font.pixelSize: 12
                                                                elide: Text.ElideRight
                                                            }

                                                            Text {
                                                                Layout.fillWidth: true
                                                                Layout.minimumWidth: 0
                                                                text: rpcPage.previewStateText
                                                                color: Theme.textSub
                                                                font.family: Theme.fontSans
                                                                font.pixelSize: 12
                                                                elide: Text.ElideRight
                                                            }

                                                            RowLayout {
                                                                Layout.fillWidth: true
                                                                Layout.topMargin: 2
                                                                spacing: 5
                                                                opacity: DiscordRpcService.showElapsed ? 1.0 : 0.0
                                                                visible: opacity > 0.01
                                                                Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                                                                SvgIcon {
                                                                    sourceName: "clock"
                                                                    iconSize: 12
                                                                    color: Theme.ok
                                                                }

                                                                Text {
                                                                    text: rpcPage.formattedElapsed
                                                                    color: Theme.ok
                                                                    font.family: Theme.fontMono
                                                                    font.pixelSize: 11
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            text: "Hover the icon above to preview the version tooltip shown on Discord."
                                            color: Theme.textMuted
                                            font.family: Theme.fontSans
                                            font.pixelSize: 11
                                            elide: Text.ElideRight
                                        }
                                    }
                                }

                                // Presets-First Progressive Disclosure
                                SectionLabel { text: "Persona Presets" }
                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: 2
                                    columnSpacing: 10
                                    rowSpacing: 10

                                    PresetCard {
                                        title: "Time-of-Day Vibe"
                                        subtitle: "Rotates status lines from morning coffee to 3AM debugging"
                                        badge: "Auto"
                                        searchKeywords: "discord rpc auto time morning night"
                                        active: DiscordRpcService.preset === "auto"
                                        onTriggered: DiscordRpcService.preset = "auto"
                                    }
                                    PresetCard {
                                        title: "Elite Linux Larper"
                                        subtitle: "Kernel flags, 0.2ms bar latency, and peak Wayland ego"
                                        badge: "Flex"
                                        searchKeywords: "discord rpc larper linux rice hyprland kernel"
                                        active: DiscordRpcService.preset === "larper"
                                        onTriggered: DiscordRpcService.preset = "larper"
                                    }
                                    PresetCard {
                                        title: "Honest Paithosh"
                                        subtitle: "Vibecoded satire — daily-driving KDE on Fedora"
                                        badge: "README"
                                        searchKeywords: "discord rpc satire honest readme kde fedora vibecoded"
                                        active: DiscordRpcService.preset === "satire"
                                        onTriggered: DiscordRpcService.preset = "satire"
                                    }
                                    PresetCard {
                                        title: "Stealth Minimal"
                                        subtitle: "Quiet, understated Paithosh • Wayland status"
                                        badge: "Clean"
                                        searchKeywords: "discord rpc minimal clean stealth"
                                        active: DiscordRpcService.preset === "minimal"
                                        onTriggered: DiscordRpcService.preset = "minimal"
                                    }
                                    PresetCard {
                                        title: "Now Playing"
                                        subtitle: "Live track and artist from Mixcloud or MPRIS player"
                                        badge: "Music"
                                        searchKeywords: "discord rpc music now playing mixcloud mpris track"
                                        active: DiscordRpcService.preset === "music"
                                        onTriggered: DiscordRpcService.preset = "music"
                                    }
                                    PresetCard {
                                        title: "Mixcloud & DJ Vibe"
                                        subtitle: "Curated DJ set and sidechain RMS ducking lines"
                                        badge: "DJ"
                                        searchKeywords: "discord rpc dj mixcloud music sidechain ducking"
                                        active: DiscordRpcService.preset === "dj"
                                        onTriggered: DiscordRpcService.preset = "dj"
                                    }
                                    PresetCard {
                                        Layout.columnSpan: 2
                                        title: "Custom Flex"
                                        subtitle: "Write your own two-line status with live {window}, {uptime}, {theme} tokens"
                                        badge: "Custom"
                                        searchKeywords: "discord rpc custom text details state"
                                        active: DiscordRpcService.preset === "custom"
                                        onTriggered: DiscordRpcService.preset = "custom"
                                    }
                                }

                                // Smoothly animated Custom Flex inputs (zero dead snap)
                                Item {
                                    id: customFlexWrap
                                    Layout.fillWidth: true
                                    readonly property bool shown: DiscordRpcService.preset === "custom"
                                    Layout.preferredHeight: shown ? customFlexGroup.implicitHeight : 0
                                    opacity: shown ? 1.0 : 0.0
                                    clip: true
                                    Behavior on Layout.preferredHeight { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                                    Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

                                    SettingGroup {
                                        id: customFlexGroup
                                        width: parent.width

                                        SettingRow {
                                            showDivider: false
                                            title: "Details (Line 1)"
                                            subtitle: "Primary activity line shown under app name"
                                            searchKeywords: "discord rpc custom details line 1"
                                            UI.InputField {
                                                id: customDetailsInput
                                                Layout.fillWidth: false
                                                Layout.preferredWidth: 240
                                                fieldHeight: 32
                                                radius: 8
                                                clearable: false
                                                placeholder: "Compiling kernel with -O3..."
                                                text: DiscordRpcService.customDetails
                                                Connections {
                                                    target: customDetailsInput.inputItem
                                                    function onTextEdited() {
                                                        DiscordRpcService.customDetails = customDetailsInput.text;
                                                    }
                                                }
                                            }
                                        }

                                        SettingRow {
                                            title: "State (Line 2)"
                                            subtitle: "Secondary line shown below details"
                                            searchKeywords: "discord rpc custom state line 2"
                                            UI.InputField {
                                                id: customStateInput
                                                Layout.fillWidth: false
                                                Layout.preferredWidth: 240
                                                fieldHeight: 32
                                                radius: 8
                                                clearable: false
                                                placeholder: "I use Fedora btw..."
                                                text: DiscordRpcService.customState
                                                Connections {
                                                    target: customStateInput.inputItem
                                                    function onTextEdited() {
                                                        DiscordRpcService.customState = customStateInput.text;
                                                    }
                                                }
                                            }
                                        }

                                        SettingRow {
                                            title: "Dynamic Flex Tokens"
                                            subtitle: "Click to insert live desktop values into your custom text"
                                            searchKeywords: "discord rpc custom token window uptime theme time"
                                            RowLayout {
                                                spacing: 6
                                                Repeater {
                                                    model: ["{window}", "{uptime}", "{theme}", "{time}"]
                                                    CtrlBtn {
                                                        required property string modelData
                                                        text: "+ " + modelData
                                                        onClicked: {
                                                            const tok = modelData;
                                                            if (customDetailsInput.inputFocused) {
                                                                const cur = DiscordRpcService.customDetails.trim();
                                                                DiscordRpcService.customDetails = cur !== "" ? (cur + " • " + tok) : tok;
                                                            } else {
                                                                const cur = DiscordRpcService.customState.trim();
                                                                DiscordRpcService.customState = cur !== "" ? (cur + " • " + tok) : tok;
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Core Presence Settings
                                SectionLabel { text: "Presence Behavior" }
                                SettingGroup {
                                    SettingRow {
                                        showDivider: false
                                        title: "Yield to Other RPC Apps"
                                        subtitle: "Disconnect shell presence automatically when another app uses Discord RPC"
                                        searchKeywords: "discord rpc yield pause game other app auto disconnect"
                                        CtrlSwitch {
                                            checked: DiscordRpcService.yieldToOtherRpc
                                            onToggled: (v) => DiscordRpcService.yieldToOtherRpc = v
                                        }
                                    }
                                    SettingRow {
                                        title: "Show Active Theme Preset"
                                        subtitle: "Append current Paithosh theme (" + Theme.activePreset + ") to status line"
                                        searchKeywords: "discord rpc theme preset show"
                                        CtrlSwitch {
                                            checked: DiscordRpcService.showTheme
                                            onToggled: (v) => DiscordRpcService.showTheme = v
                                        }
                                    }
                                    SettingRow {
                                        title: "Show Session Elapsed Timer"
                                        subtitle: "Display live uptime counter on your Discord profile"
                                        searchKeywords: "discord rpc elapsed timer uptime"
                                        CtrlSwitch {
                                            checked: DiscordRpcService.showElapsed
                                            onToggled: (v) => DiscordRpcService.showElapsed = v
                                        }
                                    }
                                    SettingRow {
                                        title: "Show Version on Icon Hover"
                                        subtitle: "Show Paithosh CalVer and commit hash when others hover the icon"
                                        searchKeywords: "discord rpc version calver commit hash tooltip large_text hover"
                                        CtrlSwitch {
                                            checked: DiscordRpcService.showVersion
                                            onToggled: (v) => DiscordRpcService.showVersion = v
                                        }
                                    }
                                }

                                // Advanced tuning collapsed by default
                                AdvancedSection {
                                    expanded: false
                                    title: "Advanced RPC Settings"
                                    subtitle: "Rotation cadence, large icon asset key, and Discord Application ID"

                                    SettingRow {
                                        showDivider: false
                                        title: "Rotation Interval"
                                        subtitle: "How often preset lines cycle while connected"
                                        searchKeywords: "discord rpc interval rotation seconds"
                                        CtrlSlider {
                                            from: 15; to: 300; stepSize: 15
                                            unit: "s"
                                            value: DiscordRpcService.updateInterval
                                            onMoved: (v) => DiscordRpcService.updateInterval = Math.round(v)
                                        }
                                    }

                                    SettingRow {
                                        title: "Large Icon Asset Key or URL"
                                        subtitle: "Required by Discord to display the version hover tooltip"
                                        searchKeywords: "discord rpc large image asset key url icon"
                                        UI.InputField {
                                            id: largeImageInput
                                            Layout.fillWidth: false
                                            Layout.preferredWidth: 190
                                            fieldHeight: 30
                                            radius: 8
                                            clearable: false
                                            fontFamily: Theme.fontMono
                                            fontSize: 11
                                            placeholder: DiscordRpcService.defaultLargeImage
                                            text: DiscordRpcService.largeImage
                                            Connections {
                                                target: largeImageInput.inputItem
                                                function onEditingFinished() {
                                                    DiscordRpcService.largeImage = largeImageInput.text.trim();
                                                }
                                            }
                                        }
                                    }

                                    SettingRow {
                                        title: "Discord Application ID"
                                        subtitle: "Custom Developer Portal client ID (reconnects automatically)"
                                        searchKeywords: "discord rpc client id application developer"
                                        RowLayout {
                                            spacing: 8
                                            UI.InputField {
                                                id: clientIdInput
                                                Layout.fillWidth: false
                                                Layout.preferredWidth: 190
                                                fieldHeight: 30
                                                radius: 8
                                                clearable: false
                                                fontFamily: Theme.fontMono
                                                fontSize: 11
                                                placeholder: DiscordRpcService.defaultClientId
                                                text: DiscordRpcService.clientId
                                                Connections {
                                                    target: clientIdInput.inputItem
                                                    function onEditingFinished() {
                                                        DiscordRpcService.clientId = clientIdInput.text.trim();
                                                    }
                                                }
                                            }
                                            CtrlBtn {
                                                text: "Reset"
                                                onClicked: {
                                                    DiscordRpcService.resetClientId();
                                                    clientIdInput.text = DiscordRpcService.defaultClientId;
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // ==================== 9c. KDE CONNECT ====================
                        Loader {
                            Layout.fillWidth: true
                            Layout.preferredHeight: item ? item.implicitHeight : 0
                            visible: root.currentPage === "kde_connect"
                            active: root.currentPage === "kde_connect"
                            sourceComponent: ColumnLayout {
                                id: kdePage
                                spacing: 12

                                property string confirmUnpairId: ""
                                property string inlineFlashKey: ""

                                Timer {
                                    id: unpairResetTimer
                                    interval: 3200
                                    repeat: false
                                    onTriggered: kdePage.confirmUnpairId = ""
                                }

                                Timer {
                                    id: kdeFlashResetTimer
                                    interval: 1400
                                    repeat: false
                                    onTriggered: kdePage.inlineFlashKey = ""
                                }

                                function flashAction(key) {
                                    kdePage.inlineFlashKey = key;
                                    kdeFlashResetTimer.restart();
                                }

                                function pairedDevices() {
                                    const list = KdeConnectService.devices || [];
                                    const out = [];
                                    for (let i = 0; i < list.length; ++i) {
                                        if (list[i].paired) out.push(list[i]);
                                    }
                                    return out;
                                }

                                function targetDeviceOptions() {
                                    const opts = ["Auto (First Online)"];
                                    const list = pairedDevices();
                                    const counts = {};
                                    for (let i = 0; i < list.length; ++i) {
                                        counts[list[i].name] = (counts[list[i].name] || 0) + 1;
                                    }
                                    for (let i = 0; i < list.length; ++i) {
                                        const d = list[i];
                                        opts.push(counts[d.name] > 1 ? (d.name + " (" + d.id.slice(0, 6) + ")") : d.name);
                                    }
                                    return opts;
                                }

                                function currentTargetOption() {
                                    const pref = KdeConnectService.preferredDeviceId;
                                    if (!pref) return "Auto (First Online)";
                                    const list = pairedDevices();
                                    const counts = {};
                                    for (let i = 0; i < list.length; ++i) {
                                        counts[list[i].name] = (counts[list[i].name] || 0) + 1;
                                    }
                                    for (let i = 0; i < list.length; ++i) {
                                        const d = list[i];
                                        if (d.id === pref) {
                                            return counts[d.name] > 1 ? (d.name + " (" + d.id.slice(0, 6) + ")") : d.name;
                                        }
                                    }
                                    return "Auto (First Online)";
                                }

                                function selectTargetOption(label) {
                                    if (label === "Auto (First Online)") {
                                        KdeConnectService.setPreferredDeviceId("");
                                        return;
                                    }
                                    const list = pairedDevices();
                                    const counts = {};
                                    for (let i = 0; i < list.length; ++i) {
                                        counts[list[i].name] = (counts[list[i].name] || 0) + 1;
                                    }
                                    for (let i = 0; i < list.length; ++i) {
                                        const d = list[i];
                                        const opt = counts[d.name] > 1 ? (d.name + " (" + d.id.slice(0, 6) + ")") : d.name;
                                        if (opt === label) {
                                            KdeConnectService.setPreferredDeviceId(d.id);
                                            return;
                                        }
                                    }
                                }

                                // Hero Status Summary Card
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: kdeHeroRow.implicitHeight + 28
                                    radius: 12
                                    clip: true
                                    color: Theme.cardBg
                                    border.width: 1
                                    border.color: KdeConnectService.online
                                        ? Qt.rgba(Theme.ok.r, Theme.ok.g, Theme.ok.b, 0.38)
                                        : ((!KdeConnectService.cliAvailable || !KdeConnectService.daemonReady)
                                            ? Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.42)
                                            : Theme.borderSubtle)
                                    Behavior on border.color { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }

                                    RowLayout {
                                        id: kdeHeroRow
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        spacing: 10

                                        Rectangle {
                                            Layout.alignment: Qt.AlignVCenter
                                            width: 34; height: 34; radius: 10; clip: true
                                            color: Theme.surfaceRaised
                                            border.width: 1
                                            border.color: Theme.borderSubtle

                                            SvgIcon {
                                                anchors.centerIn: parent
                                                sourceName: (!KdeConnectService.cliAvailable || !KdeConnectService.daemonReady) ? "alert-triangle" : "smartphone"
                                                iconSize: 16
                                                color: (!KdeConnectService.cliAvailable || !KdeConnectService.daemonReady)
                                                    ? Theme.warn
                                                    : (KdeConnectService.online ? Theme.ok : Theme.textSub)
                                                Behavior on color { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            Layout.alignment: Qt.AlignVCenter
                                            spacing: 2

                                            Text {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                text: KdeConnectService.online ? KdeConnectService.deviceName : "KDE Connect"
                                                color: Theme.text
                                                font.family: Theme.fontSans
                                                font.pixelSize: 14
                                                font.weight: Font.DemiBold
                                                elide: Text.ElideRight
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                text: KdeConnectService.statusSummary
                                                color: (!KdeConnectService.cliAvailable || !KdeConnectService.daemonReady) ? Theme.warn : Theme.textSub
                                                font.family: Theme.fontSans
                                                font.pixelSize: 11
                                                elide: Text.ElideRight
                                            }
                                        }

                                        CtrlBtn {
                                            visible: !KdeConnectService.daemonReady && KdeConnectService.cliAvailable
                                            text: "Start Service"
                                            iconName: "power"
                                            onClicked: KdeConnectService.startDaemon()
                                        }

                                        CtrlBtn {
                                            text: KdeConnectService.scanning ? "Scanning..." : "Scan"
                                            iconName: "refresh"
                                            ghost: true
                                            enabled: KdeConnectService.cliAvailable && !KdeConnectService.scanning
                                            onClicked: KdeConnectService.refresh(true)
                                        }
                                    }
                                }

                                // Smooth Inline Feedback / Error Banner
                                Item {
                                    id: kdeFeedbackWrap
                                    Layout.fillWidth: true
                                    readonly property bool shown: KdeConnectService.lastError !== "" || KdeConnectService.lastActionText !== ""
                                    readonly property bool isErr: KdeConnectService.lastError !== ""
                                    Layout.preferredHeight: shown ? (kdeFeedbackRow.implicitHeight + 16) : 0
                                    opacity: shown ? 1.0 : 0.0
                                    visible: opacity > 0.01
                                    clip: true
                                    Behavior on Layout.preferredHeight { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                    Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: 10
                                        clip: true
                                        color: kdeFeedbackWrap.isErr
                                            ? Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.12)
                                            : Theme.cardBg
                                        border.width: 1
                                        border.color: kdeFeedbackWrap.isErr
                                            ? Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.42)
                                            : Theme.borderSubtle

                                        RowLayout {
                                            id: kdeFeedbackRow
                                            anchors.fill: parent
                                            anchors.margins: 8
                                            spacing: 8

                                            SvgIcon {
                                                sourceName: kdeFeedbackWrap.isErr ? "alert-triangle" : "check"
                                                iconSize: 14
                                                color: kdeFeedbackWrap.isErr ? Theme.dangerText : Theme.textSub
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                text: kdeFeedbackWrap.isErr ? KdeConnectService.lastError : KdeConnectService.lastActionText
                                                color: kdeFeedbackWrap.isErr ? Theme.dangerText : Theme.text
                                                font.family: Theme.fontSans
                                                font.pixelSize: 12
                                                elide: Text.ElideRight
                                            }
                                            CtrlBtn {
                                                iconName: "close"
                                                ghost: true
                                                onClicked: KdeConnectService.clearStatus()
                                            }
                                        }
                                    }
                                }

                                // Tier 1: Presets-First
                                SectionLabel { text: "Quick Profiles" }
                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: 3
                                    columnSpacing: 10
                                    rowSpacing: 10

                                    PresetCard {
                                        iconName: "smartphone"
                                        title: "Quick Drop"
                                        subtitle: "Auto-send dropped files"
                                        badge: "Default"
                                        searchKeywords: "kde connect quick drop preset automatic"
                                        active: KdeConnectService.preset === "quick_drop"
                                        onTriggered: KdeConnectService.applyPreset("quick_drop")
                                    }
                                    PresetCard {
                                        iconName: "bell-off"
                                        title: "Manual Only"
                                        subtitle: "Disable Island file drop"
                                        badge: "Quiet"
                                        searchKeywords: "kde connect manual quiet disable drop"
                                        active: KdeConnectService.preset === "manual"
                                        onTriggered: KdeConnectService.applyPreset("manual")
                                    }
                                    PresetCard {
                                        iconName: "bolt"
                                        title: "Low Power"
                                        subtitle: "30s sync • drop ready"
                                        badge: "30s"
                                        searchKeywords: "kde connect low power battery polling interval"
                                        active: KdeConnectService.preset === "low_power"
                                        onTriggered: KdeConnectService.applyPreset("low_power")
                                    }
                                }

                                // Tier 2A: Devices
                                SectionLabel { text: "Devices" }
                                SettingGroup {
                                    SettingRow {
                                        visible: (KdeConnectService.devices || []).length === 0
                                        showDivider: false
                                        iconName: "smartphone"
                                        title: "No devices found"
                                        subtitle: "Open KDE Connect on your phone on the same Wi-Fi, then click Scan"
                                        searchKeywords: "kde connect devices empty scan"
                                    }

                                    Repeater {
                                        model: KdeConnectService.devices || []
                                        delegate: SettingRow {
                                            required property var modelData
                                            required property int index
                                            showDivider: index > 0
                                            iconName: "smartphone"
                                            iconColor: modelData.online ? Theme.ok : Theme.textSub
                                            title: modelData.name
                                            subtitle: modelData.online
                                                ? "Connected"
                                                : (modelData.paired
                                                    ? "Paired • Offline"
                                                    : (modelData.reachable ? "Nearby • Ready to pair" : "Offline"))
                                            searchKeywords: "kde connect device pair unpair default " + modelData.name

                                            RowLayout {
                                                spacing: 6

                                                CtrlBtn {
                                                    visible: modelData.paired
                                                    text: KdeConnectService.preferredDeviceId === modelData.id ? "Default" : "Set Default"
                                                    ghost: KdeConnectService.preferredDeviceId !== modelData.id
                                                    onClicked: {
                                                        KdeConnectService.setPreferredDeviceId(
                                                            KdeConnectService.preferredDeviceId === modelData.id ? "" : modelData.id
                                                        );
                                                    }
                                                }

                                                CtrlBtn {
                                                    visible: !modelData.paired && modelData.reachable
                                                    text: "Pair"
                                                    onClicked: KdeConnectService.pairDevice(modelData.id)
                                                }

                                                CtrlBtn {
                                                    visible: modelData.paired
                                                    text: kdePage.confirmUnpairId === modelData.id ? "Confirm Unpair" : "Unpair"
                                                    danger: true
                                                    ghost: kdePage.confirmUnpairId !== modelData.id
                                                    onClicked: {
                                                        if (kdePage.confirmUnpairId === modelData.id) {
                                                            kdePage.confirmUnpairId = "";
                                                            unpairResetTimer.stop();
                                                            KdeConnectService.unpairDevice(modelData.id);
                                                        } else {
                                                            kdePage.confirmUnpairId = modelData.id;
                                                            unpairResetTimer.restart();
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Tier 2B: Quick Actions & Sharing
                                SectionLabel { text: "Quick Actions & Sharing" }
                                SettingGroup {
                                    SettingRow {
                                        showDivider: false
                                        iconName: "bell"
                                        title: "Ping Phone"
                                        subtitle: "Send an instant test alert with an optional message"
                                        searchKeywords: "kde connect ping message alert phone"

                                        RowLayout {
                                            spacing: 8
                                            UI.InputField {
                                                id: kdePingInput
                                                Layout.fillWidth: false
                                                Layout.preferredWidth: 170
                                                fieldHeight: 30
                                                radius: Theme.radiusControl
                                                clearable: false
                                                placeholder: "Optional message..."
                                                onEscapePressed: root.forceActiveFocus()
                                                onAccepted: {
                                                    if (KdeConnectService.online) {
                                                        KdeConnectService.ping("", text);
                                                        kdePage.flashAction("ping");
                                                    }
                                                }
                                            }
                                            CtrlBtn {
                                                text: kdePage.inlineFlashKey === "ping" ? "Pinged!" : "Ping"
                                                ghost: true
                                                enabled: KdeConnectService.online
                                                onClicked: {
                                                    KdeConnectService.ping("", kdePingInput.text);
                                                    kdePage.flashAction("ping");
                                                }
                                            }
                                        }
                                    }

                                    SettingRow {
                                        iconName: "message-square"
                                        title: "Share Text or Link"
                                        subtitle: "Send a note or URL directly to " + KdeConnectService.deviceName
                                        searchKeywords: "kde connect share text url link"

                                        RowLayout {
                                            spacing: 8
                                            UI.InputField {
                                                id: kdeShareInput
                                                Layout.fillWidth: false
                                                Layout.preferredWidth: 170
                                                fieldHeight: 30
                                                radius: Theme.radiusControl
                                                clearable: false
                                                placeholder: "Paste link or note..."
                                                onEscapePressed: root.forceActiveFocus()
                                                onAccepted: {
                                                    if (KdeConnectService.online && text.trim().length > 0) {
                                                        KdeConnectService.shareText(text, "");
                                                        text = "";
                                                        kdePage.flashAction("text");
                                                    }
                                                }
                                            }
                                            CtrlBtn {
                                                text: kdePage.inlineFlashKey === "text" ? "Shared!" : "Share"
                                                ghost: true
                                                enabled: KdeConnectService.online && kdeShareInput.text.trim().length > 0
                                                onClicked: {
                                                    KdeConnectService.shareText(kdeShareInput.text, "");
                                                    kdeShareInput.text = "";
                                                    kdePage.flashAction("text");
                                                }
                                            }
                                        }
                                    }

                                    SettingRow {
                                        iconName: "file"
                                        title: "Send File"
                                        subtitle: "Choose a local file to transfer to " + KdeConnectService.deviceName
                                        searchKeywords: "kde connect send file transfer picker"
                                        CtrlBtn {
                                            text: "Choose File..."
                                            iconName: "folder"
                                            ghost: true
                                            enabled: KdeConnectService.online
                                            onClicked: {
                                                if (!root.shellState) return;
                                                root.shellState.openFilePicker({
                                                    title: "Send File to " + KdeConnectService.deviceName,
                                                    acceptLabel: "Send",
                                                    sourceLabel: "KDE Connect",
                                                    returnSettingsPage: "kde_connect",
                                                    onSelected: function(path) {
                                                        if (path && path !== "") KdeConnectService.handleIslandDrop([path]);
                                                    }
                                                });
                                            }
                                        }
                                    }

                                    SettingRow {
                                        iconName: "smartphone"
                                        title: "Quick Actions"
                                        subtitle: "Send clipboard, ring to locate phone, or browse storage"
                                        searchKeywords: "kde connect clipboard ring find phone browse files mount"
                                        RowLayout {
                                            spacing: 6
                                            CtrlBtn {
                                                text: kdePage.inlineFlashKey === "clip" ? "Sent!" : "Clipboard"
                                                ghost: true
                                                enabled: KdeConnectService.online
                                                onClicked: {
                                                    KdeConnectService.sendClipboard("");
                                                    kdePage.flashAction("clip");
                                                }
                                            }
                                            CtrlBtn {
                                                text: kdePage.inlineFlashKey === "ring" ? "Ringing..." : "Ring"
                                                ghost: true
                                                enabled: KdeConnectService.online
                                                onClicked: {
                                                    KdeConnectService.ring("");
                                                    kdePage.flashAction("ring");
                                                }
                                            }
                                            CtrlBtn {
                                                text: "Browse Files"
                                                ghost: true
                                                enabled: KdeConnectService.online
                                                onClicked: KdeConnectService.browseFiles("")
                                            }
                                        }
                                    }

                                    SettingRow {
                                        iconName: "lock"
                                        title: "Screen Lock"
                                        subtitle: "Remotely lock or unlock your connected phone"
                                        searchKeywords: "kde connect lock unlock screen phone"
                                        RowLayout {
                                            spacing: 6
                                            CtrlBtn {
                                                text: "Lock"
                                                iconName: "lock"
                                                ghost: true
                                                enabled: KdeConnectService.online
                                                onClicked: KdeConnectService.lockDevice("")
                                            }
                                            CtrlBtn {
                                                text: "Unlock"
                                                iconName: "unlock"
                                                ghost: true
                                                enabled: KdeConnectService.online
                                                onClicked: KdeConnectService.unlockDevice("")
                                            }
                                        }
                                    }
                                }

                                // Tier 2C: Dynamic Island Drop-to-Send
                                SectionLabel { text: "Dynamic Island Drop-to-Send" }
                                SettingGroup {
                                    SettingRow {
                                        showDivider: false
                                        iconName: "arrow-up"
                                        title: "Drop Files onto Dynamic Island"
                                        subtitle: "Check phone connection before sending dragged files"
                                        searchKeywords: "kde connect dynamic island drag drop file manager"
                                        CtrlSwitch {
                                            checked: KdeConnectService.dropEnabled
                                            onToggled: (v) => KdeConnectService.dropEnabled = v
                                        }
                                    }

                                    SettingRow {
                                        iconName: "smartphone"
                                        title: "Target Device"
                                        subtitle: "Preferred phone used for Dynamic Island drops"
                                        searchKeywords: "kde connect target default device drop"
                                        CtrlSelect {
                                            options: kdePage.targetDeviceOptions()
                                            currentText: kdePage.currentTargetOption()
                                            onSelected: (v) => kdePage.selectTargetOption(v)
                                        }
                                    }

                                    SettingRow {
                                        iconName: "external-link"
                                        title: "Open Dashboard When Offline"
                                        subtitle: "Open the KDE Connect tab if a drop occurs while disconnected"
                                        searchKeywords: "kde connect drop offline dashboard"
                                        CtrlSwitch {
                                            checked: KdeConnectService.dropOpenOnOffline
                                            onToggled: (v) => KdeConnectService.dropOpenOnOffline = v
                                        }
                                    }

                                    SettingRow {
                                        iconName: "volume"
                                        title: "Delivery Sound Cue"
                                        subtitle: "Play a subtle sound when file sharing completes"
                                        searchKeywords: "kde connect sound audio notification cue"
                                        CtrlSwitch {
                                            checked: KdeConnectService.dropSoundEnabled
                                            onToggled: (v) => KdeConnectService.dropSoundEnabled = v
                                        }
                                    }
                                }

                                // Tier 2D: Connection Backends
                                SectionLabel { text: "Connection Backends" }
                                SettingGroup {
                                    SettingRow {
                                        visible: (KdeConnectService.backends || []).length === 0
                                        showDivider: false
                                        iconName: "wifi"
                                        title: "Transport backends unavailable"
                                        subtitle: "Waiting for background service to report available transports"
                                    }

                                    Repeater {
                                        model: KdeConnectService.backends || []
                                        delegate: SettingRow {
                                            required property var modelData
                                            required property int index
                                            showDivider: index > 0
                                            iconName: modelData.id === "lan" ? "wifi" : "link"
                                            title: modelData.label
                                            subtitle: modelData.id === "lan"
                                                ? "Discover and sync paired phones over local Wi-Fi"
                                                : "Discover and sync devices over Bluetooth"
                                            searchKeywords: "kde connect backend transport " + modelData.label + " " + modelData.id
                                            CtrlSwitch {
                                                checked: modelData.enabled
                                                onToggled: (v) => KdeConnectService.setBackendEnabled(modelData.id, v)
                                            }
                                        }
                                    }
                                }

                                // Tier 3: Collapsed Advanced & Diagnostics
                                AdvancedSection {
                                    expanded: false
                                    title: "Advanced & Diagnostics"
                                    subtitle: "Refresh cadence, notifications, remote commands & service checks"

                                    SettingRow {
                                        showDivider: false
                                        iconName: "clock"
                                        title: "Background Refresh Interval"
                                        subtitle: "How often Paithosh checks connected device status"
                                        searchKeywords: "kde connect polling refresh interval seconds"
                                        CtrlSlider {
                                            from: 5; to: 60; stepSize: 5
                                            unit: "s"
                                            value: KdeConnectService.pollIntervalSec
                                            onMoved: (v) => KdeConnectService.setPollIntervalSec(v)
                                        }
                                    }

                                    SettingRow {
                                        iconName: "bell"
                                        title: "Phone Notifications"
                                        subtitle: (KdeConnectService.notifications || []).length > 0
                                            ? (KdeConnectService.notifications.length + " active notification(s) loaded")
                                            : "Fetch active notifications from your connected phone"
                                        searchKeywords: "kde connect notifications list"
                                        CtrlBtn {
                                            text: "Fetch"
                                            ghost: true
                                            enabled: KdeConnectService.online
                                            onClicked: KdeConnectService.loadNotifications("")
                                        }
                                    }

                                    Item {
                                        Layout.fillWidth: true
                                        readonly property bool shown: (KdeConnectService.notifications || []).length > 0
                                        Layout.preferredHeight: shown ? (notifListCol.implicitHeight + 16) : 0
                                        opacity: shown ? 1.0 : 0.0
                                        visible: opacity > 0.01
                                        clip: true
                                        Behavior on Layout.preferredHeight { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                        Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                                        ColumnLayout {
                                            id: notifListCol
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            anchors.leftMargin: 56
                                            anchors.rightMargin: 14
                                            anchors.topMargin: 4
                                            spacing: 4

                                            Repeater {
                                                model: KdeConnectService.notifications || []
                                                delegate: Text {
                                                    required property string modelData
                                                    Layout.fillWidth: true
                                                    Layout.minimumWidth: 0
                                                    text: "• " + modelData
                                                    color: Theme.textSub
                                                    font.family: Theme.fontSans
                                                    font.pixelSize: 11
                                                    elide: Text.ElideRight
                                                }
                                            }
                                        }
                                    }

                                    SettingRow {
                                        iconName: "terminal"
                                        title: "Remote Commands"
                                        subtitle: (KdeConnectService.remoteCommands || []).length > 0
                                            ? (KdeConnectService.remoteCommands.length + " command(s) available")
                                            : "Load configured remote commands from your phone"
                                        searchKeywords: "kde connect remote commands execute"
                                        CtrlBtn {
                                            text: "Load"
                                            ghost: true
                                            enabled: KdeConnectService.online
                                            onClicked: KdeConnectService.loadRemoteCommands("")
                                        }
                                    }

                                    Item {
                                        Layout.fillWidth: true
                                        readonly property bool shown: (KdeConnectService.remoteCommands || []).length > 0
                                        Layout.preferredHeight: shown ? (cmdListCol.implicitHeight + 12) : 0
                                        opacity: shown ? 1.0 : 0.0
                                        visible: opacity > 0.01
                                        clip: true
                                        Behavior on Layout.preferredHeight { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                        Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                                        ColumnLayout {
                                            id: cmdListCol
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            anchors.leftMargin: 56
                                            anchors.rightMargin: 14
                                            anchors.topMargin: 4
                                            spacing: 6

                                            Repeater {
                                                model: KdeConnectService.remoteCommands || []
                                                delegate: RowLayout {
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    Text {
                                                        Layout.fillWidth: true
                                                        Layout.minimumWidth: 0
                                                        text: modelData.label
                                                        color: Theme.text
                                                        font.family: Theme.fontSans
                                                        font.pixelSize: 12
                                                        elide: Text.ElideRight
                                                    }
                                                    CtrlBtn {
                                                        text: "Run"
                                                        ghost: true
                                                        enabled: KdeConnectService.online
                                                        onClicked: KdeConnectService.executeRemoteCommand(modelData.id, "")
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    SettingRow {
                                        iconName: "shield"
                                        title: "Device Identity & Certificate"
                                        subtitle: KdeConnectService.localDeviceId !== ""
                                            ? ("Host ID: " + KdeConnectService.localDeviceId)
                                            : "Local device identifier unavailable"
                                        searchKeywords: "kde connect encryption certificate fingerprint id"
                                        CtrlBtn {
                                            text: "Fingerprint"
                                            ghost: true
                                            enabled: KdeConnectService.deviceId !== ""
                                            onClicked: KdeConnectService.loadEncryptionInfo("")
                                        }
                                    }

                                    Item {
                                        Layout.fillWidth: true
                                        readonly property bool shown: KdeConnectService.encryptionInfo !== ""
                                        Layout.preferredHeight: shown ? (encInfoLbl.implicitHeight + 14) : 0
                                        opacity: shown ? 1.0 : 0.0
                                        visible: opacity > 0.01
                                        clip: true
                                        Behavior on Layout.preferredHeight { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                        Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                                        Text {
                                            id: encInfoLbl
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            anchors.leftMargin: 56
                                            anchors.rightMargin: 14
                                            anchors.topMargin: 4
                                            text: KdeConnectService.encryptionInfo
                                            color: Theme.textSub
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
                                            wrapMode: Text.WrapAnywhere
                                        }
                                    }

                                    SettingRow {
                                        iconName: "info"
                                        iconColor: (!KdeConnectService.cliAvailable || !KdeConnectService.daemonReady) ? Theme.warn : Theme.textSub
                                        title: "Service Diagnostics"
                                        subtitle: "CLI: " + (KdeConnectService.cliAvailable ? "Ready" : "Missing") + " • Daemon: " + (KdeConnectService.daemonReady ? "Running" : "Stopped")
                                        searchKeywords: "kde connect daemon kdeconnectd kdeconnect-cli diagnostics"
                                        CtrlBtn {
                                            text: "Start Daemon"
                                            ghost: true
                                            enabled: KdeConnectService.cliAvailable
                                            onClicked: KdeConnectService.startDaemon()
                                        }
                                    }
                                }
                            }
                        }

                        // ==================== 10. PERSONALIZATION (MAINPAGE) ====================
                        Loader {
                            Layout.fillWidth: true
                            Layout.preferredHeight: item ? item.implicitHeight : 0
                            visible: root.currentPage === "personalization"
                            active: root.currentPage === "personalization"
                            sourceComponent: ColumnLayout {
                            spacing: 14

                            // 1. Live Desktop Theme Preview (uses real Wallpaper, Theme tokens & Dynamic Island layout)
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: previewCardCol.implicitHeight + 24
                                radius: 14
                                color: Theme.cardBg
                                border.width: 1
                                border.color: Theme.borderSubtle

                                ColumnLayout {
                                    id: previewCardCol
                                    anchors.fill: parent
                                    anchors.margins: 12
                                    spacing: 10

                                    RowLayout {
                                        Layout.fillWidth: true
                                        ColumnLayout {
                                            Layout.fillWidth: true; spacing: 2
                                            Text { text: "Desktop Preview"; color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.DemiBold }
                                            Text {
                                                text: (Theme.wallpaperColorEnabled ? ("Wallpaper Match (" + (Theme.reduceMotion ? "Solid" : Theme.wallpaperColorMode) + ")") : Theme.activePreset) + " • Rounding " + (Theme.reduceMotion ? 10 : CompositorService.cornerRounding) + "px • Gaps " + CompositorService.gapsIn + "/" + CompositorService.gapsOut + "px • " + ((!Theme.reduceMotion && CompositorService.blurEnabled) ? ("Blur " + CompositorService.blurSize + "px") : "Blur Off")
                                                color: Theme.textSub
                                                font.family: Theme.fontSans
                                                font.pixelSize: 11
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true
                                            }
                                        }
                                        CtrlBtn { text: "Appearance"; ghost: true; onClicked: root.openPage("appearance") }
                                        CtrlBtn { text: "Layout"; ghost: true; onClicked: root.openPage("layout") }
                                    }

                                    // Real Desktop Canvas (Wallpaper + Dynamic Island + Tiled Windows using Theme tokens)
                                    Rectangle {
                                        Layout.fillWidth: true
                                        height: 196
                                        radius: 10
                                        clip: true
                                        color: Theme.surfaceBg
                                        border.width: 1
                                        border.color: Theme.borderSubtle

                                        ThemeGradientFill {
                                            anchors.fill: parent
                                            cornerRadius: 10
                                            enabled: Theme.surfaceGradientEnabled
                                            color1: Theme.surfaceBg
                                            colorMid: Theme.surfaceBgMid
                                            color2: Theme.surfaceBg2
                                            angle: Theme.gradientAngle
                                        }

                                        // Real active wallpaper from bgLayer
                                        Image {
                                            anchors.fill: parent
                                            source: (typeof bgLayer !== "undefined") ? bgLayer.currentWallpaperPreviewUrl : ""
                                            fillMode: Image.PreserveAspectCrop
                                            asynchronous: true
                                            smooth: true
                                            sourceSize.width: Theme.reduceMotion ? 360 : 960
                                            sourceSize.height: Theme.reduceMotion ? 202 : 540
                                            opacity: (!Theme.wallpapersDisabled && status === Image.Ready) ? 1.0 : 0.0
                                            visible: opacity > 0.002
                                            Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                                        }

                                        // Subtle vignette for contrast
                                        Rectangle {
                                            anchors.fill: parent
                                            color: Qt.rgba(0, 0, 0, 0.22)
                                            opacity: Theme.wallpapersDisabled ? 0.0 : 1.0
                                            visible: opacity > 0.002
                                            Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                                        }

                                        // Real Paithosh Dynamic Island (scaled 1:2 representation of DynamicIsland.qml)
                                        Rectangle {
                                            id: previewIsland
                                            readonly property bool isBottomPreview: (root.shellState ? root.shellState.barPosition : root.barPosition) === "bottom"
                                            readonly property real edgeMargin: root.topEdgeOffset ? 8 : 3
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            y: isBottomPreview ? (parent.height - height - edgeMargin) : edgeMargin
                                            width: Math.min(parent.width - 40, 260)
                                            height: 28
                                            radius: {
                                                const r = root.islandCornerRadius.indexOf("12") !== -1 ? 12 : (root.islandCornerRadius.indexOf("18") !== -1 ? 18 : 27);
                                                return Math.round(r * 0.54);
                                            }
                                            color: Theme.pillBg
                                            border.width: 1
                                            border.color: Theme.borderSubtle
                                            clip: true
                                            Behavior on radius { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                            Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

                                            ThemeGradientFill {
                                                anchors.fill: parent
                                                anchors.margins: 1
                                                enabled: Theme.shellGradientEnabled
                                                color1: Theme.pillBg
                                                colorMid: Theme.pillBgMid
                                                color2: Theme.pillBg2
                                                cornerRadius: Math.max(0, previewIsland.radius - 1)
                                            }

                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.leftMargin: 12; anchors.rightMargin: 12
                                                spacing: 8
                                                Text {
                                                    text: WeatherService.tempText
                                                    color: Theme.text
                                                    font.family: Theme.fontSans
                                                    font.pixelSize: 11
                                                    font.weight: Font.Bold
                                                }
                                                Text {
                                                    Layout.fillWidth: true
                                                    horizontalAlignment: Text.AlignHCenter
                                                    text: "Paithosh"
                                                    color: Theme.textSub
                                                    font.family: Theme.fontSans
                                                    font.pixelSize: 10
                                                    elide: Text.ElideRight
                                                }
                                                Text {
                                                    text: Qt.formatTime(new Date(), "hh:mm")
                                                    color: Theme.text
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 11
                                                    font.weight: Font.Medium
                                                }
                                            }
                                        }

                                        // Simulated Windows using real Theme & CompositorService values
                                        RowLayout {
                                            readonly property bool isFloatingPreview: CompositorService.layoutName === "floating"
                                            readonly property real baseGap: Math.max(4, Math.min(18, CompositorService.gapsOut * 0.8)) + (isFloatingPreview ? 10 : 0)
                                            readonly property real islandClearance: previewIsland.edgeMargin + previewIsland.height + Math.max(6, Math.min(14, CompositorService.gapsIn + 4)) + (isFloatingPreview ? 4 : 0)
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            anchors.bottom: parent.bottom
                                            anchors.leftMargin: baseGap
                                            anchors.rightMargin: baseGap
                                            anchors.topMargin: previewIsland.isBottomPreview ? baseGap : islandClearance
                                            anchors.bottomMargin: previewIsland.isBottomPreview ? islandClearance : baseGap
                                            spacing: Math.max(3, Math.min(14, CompositorService.gapsIn * 0.8)) + (isFloatingPreview ? 6 : 0)
                                            Behavior on anchors.leftMargin { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                                            Behavior on anchors.rightMargin { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                                            Behavior on anchors.topMargin { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                                            Behavior on anchors.bottomMargin { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                                            Behavior on spacing { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }

                                            // Focused Window (Active Border Highlight)
                                            Rectangle {
                                                Layout.fillWidth: true
                                                Layout.fillHeight: true
                                                Layout.preferredWidth: 1.2
                                                radius: Math.max(0, Math.min(18, CompositorService.cornerRounding * 0.65))
                                                clip: true
                                                color: Qt.rgba(Theme.surfaceBg.r, Theme.surfaceBg.g, Theme.surfaceBg.b, CompositorService.blurEnabled ? 0.80 : 0.97)
                                                border.width: Math.max(0, Math.min(4, CompositorService.borderSize))
                                                border.color: root.activeBorderHighlight ? Theme.accent : Theme.borderSubtle
                                                Behavior on radius { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                                                ThemeGradientFill {
                                                    anchors.fill: parent
                                                    anchors.margins: parent.border.width
                                                    enabled: Theme.surfaceGradientEnabled
                                                    color1: Qt.rgba(Theme.surfaceBg.r, Theme.surfaceBg.g, Theme.surfaceBg.b, CompositorService.blurEnabled ? 0.80 : 0.97)
                                                    colorMid: Qt.rgba(Theme.surfaceBgMid.r, Theme.surfaceBgMid.g, Theme.surfaceBgMid.b, CompositorService.blurEnabled ? 0.80 : 0.97)
                                                    color2: Qt.rgba(Theme.surfaceBg2.r, Theme.surfaceBg2.g, Theme.surfaceBg2.b, CompositorService.blurEnabled ? 0.80 : 0.97)
                                                    cornerRadius: Math.max(0, parent.radius - parent.border.width)
                                                }

                                                ColumnLayout {
                                                    anchors.fill: parent; anchors.margins: 10; spacing: 6
                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Text { text: "Settings • Personalization"; color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 10; font.weight: Font.DemiBold; Layout.fillWidth: true; elide: Text.ElideRight }
                                                        Rectangle {
                                                            width: 6; height: 6; radius: 3; clip: true; color: Theme.accent
                                                            ThemeGradientFill { anchors.fill: parent; enabled: Theme.accentGradientEnabled; color1: Theme.accent; colorMid: Theme.accentMid; color2: Theme.accent2; cornerRadius: 3 }
                                                        }
                                                    }
                                                    Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 6; radius: 3; color: Theme.cardHover }
                                                    Rectangle { width: 96; height: 6; radius: 3; color: Theme.cardBg }
                                                    Item { Layout.fillHeight: true }
                                                    Text { text: CompositorService.layoutName + " • border " + CompositorService.borderSize + "px"; color: Theme.textMuted; font.family: Theme.fontMono; font.pixelSize: 9 }
                                                }
                                            }

                                            // Secondary Stack (Inactive Opacity)
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                Layout.fillHeight: true
                                                Layout.preferredWidth: 0.8
                                                spacing: Math.max(3, Math.min(14, CompositorService.gapsIn * 0.8))

                                                Rectangle {
                                                    Layout.fillWidth: true; Layout.fillHeight: true
                                                    radius: Math.max(0, Math.min(18, CompositorService.cornerRounding * 0.65))
                                                    color: Qt.rgba(Theme.surfaceRaised.r, Theme.surfaceRaised.g, Theme.surfaceRaised.b, (CompositorService.blurEnabled ? 0.74 : 0.95) * CompositorService.inactiveOpacity)
                                                    border.width: 1; border.color: Theme.borderSubtle
                                                    Text { anchors.left: parent.left; anchors.top: parent.top; anchors.margins: 8; text: "Terminal"; color: Theme.textSub; font.family: Theme.fontMono; font.pixelSize: 9 }
                                                }
                                                Rectangle {
                                                    Layout.fillWidth: true; Layout.fillHeight: true
                                                    radius: Math.max(0, Math.min(18, CompositorService.cornerRounding * 0.65))
                                                    color: Qt.rgba(Theme.surfaceRaised.r, Theme.surfaceRaised.g, Theme.surfaceRaised.b, (CompositorService.blurEnabled ? 0.74 : 0.95) * CompositorService.inactiveOpacity)
                                                    border.width: 1; border.color: Theme.borderSubtle
                                                    Text { anchors.left: parent.left; anchors.top: parent.top; anchors.margins: 8; text: "Audio • " + AudioService.volumePct + "%"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 9 }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // 2. Theme Presets (Pre-configured + Adaptive Wallpaper + Local .paish + Share Code)
                            SectionLabel { text: "Theme presets" }
                            GridLayout {
                                Layout.fillWidth: true; columns: 2; columnSpacing: 10; rowSpacing: 10
                                enabled: !Theme.wallpaperColorEnabled
                                opacity: Theme.wallpaperColorEnabled ? 0.45 : 1.0
                                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                Repeater {
                                    model: Theme.presetCatalog
                                    delegate: PresetCard {
                                        required property var modelData
                                        title: modelData.name
                                        subtitle: modelData.subtitle
                                        active: root.isPresetActive(modelData.name)
                                        onTriggered: root.selectThemePreset(modelData.name)
                                    }
                                }
                            }

                            WallpaperColorCard {}

                            WallpaperLockBanner {
                                message: "Theme presets are disabled while \"Adjust colors based on what you see\" is active so Paithosh can match colors directly to your wallpaper. Your manual preset and custom palette remain preserved."
                            }

                            SectionLabel { text: "Quick Share Code (Personalization + Advanced)" }
                            SettingGroup {
                                Item {
                                    Layout.fillWidth: true
                                    implicitHeight: shareCodeCol.implicitHeight + 24
                                    ColumnLayout {
                                        id: shareCodeCol
                                        anchors.fill: parent; anchors.margins: 12; spacing: 8
                                        property bool copiedFeedback: false

                                        Timer {
                                            id: copyFeedbackTimer
                                            interval: 1600
                                            repeat: false
                                            onTriggered: shareCodeCol.copiedFeedback = false
                                        }

                                        Component.onCompleted: {
                                            if (root.shellState) root.shellState.refreshShareCode();
                                        }

                                        Connections {
                                            target: root.shellState
                                            function onShareCodeCopied(code) {
                                                root.themeExportOk = true;
                                                root.themeExportStatus = "Copied share code (" + code.length + " chars)";
                                                shareCodeCol.copiedFeedback = true;
                                                copyFeedbackTimer.restart();
                                            }
                                            function onThemeCodeImported(ok, message) {
                                                root.themeExportOk = ok;
                                                root.themeExportStatus = message;
                                                if (ok) root.themeImportInput = "";
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true; spacing: 8
                                            ColumnLayout {
                                                Layout.fillWidth: true; spacing: 2
                                                Text { text: "Export current settings as compact code"; color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.Medium; elide: Text.ElideRight; Layout.fillWidth: true }
                                                Text {
                                                    text: (root.shellState && root.shellState.currentShareCode !== "") ? root.shellState.currentShareCode : "paish:..."
                                                    color: Theme.textSub; font.family: Theme.fontMono; font.pixelSize: 10
                                                    elide: Text.ElideMiddle; Layout.fillWidth: true
                                                }
                                            }
                                            CtrlBtn {
                                                text: shareCodeCol.copiedFeedback ? "Copied" : "Copy Code"
                                                onClicked: {
                                                    if (root.shellState) root.shellState.copyShareCode();
                                                }
                                            }
                                        }

                                        Rectangle {
                                            Layout.fillWidth: true; height: 1; color: Theme.borderSubtle
                                        }

                                        Text { text: "Paste share code (paish:...) to apply"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 11 }
                                        RowLayout {
                                            Layout.fillWidth: true; spacing: 8
                                            UI.InputField {
                                                Layout.fillWidth: true
                                                fieldHeight: 34
                                                radius: Theme.radiusInput
                                                surface: "card"
                                                clearable: false
                                                fontFamily: Theme.fontMono
                                                fontSize: 11
                                                placeholder: "paish:..."
                                                text: root.themeImportInput
                                                onTextChanged: root.themeImportInput = text
                                                onEscapePressed: root.forceActiveFocus()
                                                onAccepted: {
                                                    if (root.shellState) root.shellState.importThemeCode(root.themeImportInput);
                                                }
                                            }
                                            CtrlBtn {
                                                text: "Apply Code"
                                                onClicked: {
                                                    if (root.shellState) root.shellState.importThemeCode(root.themeImportInput);
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            AdvancedSection {
                                expanded: true
                                iconName: "file"
                                title: ".paish profile files"
                                subtitle: "Save or load plain-text local presets"
                                Item {
                                    Layout.fillWidth: true
                                    implicitHeight: paishCol.implicitHeight + 24
                                    ColumnLayout {
                                        id: paishCol
                                        anchors.fill: parent; anchors.margins: 12; spacing: 8
                                        RowLayout {
                                            Layout.fillWidth: true; spacing: 8
                                            UI.InputField {
                                                Layout.fillWidth: true
                                                Layout.preferredWidth: 0
                                                Layout.minimumWidth: 0
                                                fieldHeight: 32
                                                radius: Theme.radiusInput
                                                surface: "card"
                                                clearable: false
                                                fontFamily: Theme.fontMono
                                                fontSize: 12
                                                placeholder: "Profile name (e.g. default)"
                                                text: root.profileNameInput
                                                onTextChanged: root.profileNameInput = text
                                                onEscapePressed: root.forceActiveFocus()
                                            }
                                            CtrlBtn {
                                                text: "Save .paish"
                                                onClicked: {
                                                    if (root.shellState) root.shellState.saveProfile(root.profileNameInput);
                                                }
                                            }
                                            CtrlBtn {
                                                text: "Delete .paish"
                                                ghost: true
                                                onClicked: {
                                                    if (root.shellState) root.shellState.deleteProfile(root.profileNameInput);
                                                }
                                            }
                                        }

                                        Flow {
                                            Layout.fillWidth: true; spacing: 6
                                            visible: root.shellState && root.shellState.availableProfiles && root.shellState.availableProfiles.length > 0
                                            Repeater {
                                                model: root.shellState ? root.shellState.availableProfiles : []
                                                delegate: CtrlBtn {
                                                    required property string modelData
                                                    text: modelData + ".paish"
                                                    ghost: !root.shellState || root.shellState.activeProfile !== modelData
                                                    onClicked: {
                                                        root.profileNameInput = modelData;
                                                        if (root.shellState) root.shellState.loadProfile(modelData, false);
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            Text {
                                visible: root.themeExportStatus !== ""
                                Layout.fillWidth: true; Layout.preferredWidth: 0
                                wrapMode: Text.WrapAnywhere
                                text: root.themeExportStatus
                                color: root.themeExportOk ? Theme.ok : Theme.dangerText
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                            }

                            // 3. Quick Standard Settings
                            SectionLabel { text: "Quick standard settings" }
                            SettingGroup {
                                SettingRow {
                                    showDivider: false; iconName: "palette"; title: "Window Blur (Kawase)"; subtitle: "Frosted translucency behind panels"
                                    unsupportedReason: CompositorService.caps.visualBlur ? "" : "Not supported on current compositor"
                                    CtrlSwitch { checked: CompositorService.blurEnabled; onToggled: (v) => { CompositorService.setBlurConfig(v, CompositorService.blurSize, CompositorService.blurPasses, CompositorService.blurVibrancy); root.markAppearanceChanged(); } }
                                }
                                SettingRow {
                                    iconName: "palette"; title: CompositorService.compositorLabel + " Animations"; subtitle: "Smooth spring window transitions"
                                    unsupportedReason: CompositorService.caps.visualAnimations ? "" : "Not supported on current compositor"
                                    CtrlSwitch { checked: CompositorService.animationsEnabled; onToggled: (v) => { CompositorService.setAnimationsEnabled(v); root.markAppearanceChanged(); } }
                                }
                                SettingRow {
                                    iconName: "maximize"; title: "Dynamic Island Auto-Hide"; subtitle: "Hide status bar when fullscreen or overlapped"
                                    CtrlSwitch {
                                        checked: root.shellState ? (root.shellState.autoHideOnOverlap || root.shellState.hideBarFullscreen) : root.hideBarFullscreen
                                        onToggled: (v) => {
                                            root.hideBarFullscreen = v;
                                            root.islandAutoHide = v;
                                            if (root.shellState) {
                                                root.shellState.hideBarFullscreen = v;
                                                root.shellState.autoHideOnOverlap = v;
                                            }
                                            root.markAppearanceChanged();
                                        }
                                    }
                                }
                                SettingRow {
                                    iconName: "square-rounded"; title: "Active Border Highlight"; subtitle: "Crisp outline on focused window"
                                    CtrlSwitch {
                                        checked: root.shellState ? root.shellState.activeBorderHighlight : root.activeBorderHighlight
                                        onToggled: (v) => {
                                            root.activeBorderHighlight = v;
                                            if (root.shellState) root.shellState.activeBorderHighlight = v;
                                            root.markAppearanceChanged();
                                        }
                                    }
                                }
                            }

                            // 4. Customize by Area
                            SectionLabel { text: "Customize by area" }
                            HubCard { iconName: "palette"; title: "Appearance"; subtitle: "Themes, colors, wallpaper, decoration & blur"; pillText: (Theme.wallpaperColorEnabled ? ("Wallpaper (" + (Theme.reduceMotion ? "Solid" : Theme.wallpaperColorMode) + ")") : Theme.activePreset) + " • " + ((!Theme.reduceMotion && CompositorService.blurEnabled) ? "Blur" : "No Blur"); onTriggered: root.openPage("appearance") }
                            HubCard { iconName: "keyboard"; title: "Binding"; subtitle: "Shortcuts, apps, capture & Island IPC"; pillText: KeybindService.totalComboCount + " binds"; onTriggered: root.openPage("keybind") }
                            HubCard { iconName: "layout"; title: "Layout"; subtitle: "Window spawn mode, gaps & Dynamic Island"; pillText: CompositorService.layoutName + " • " + CompositorService.gapsIn + "/" + CompositorService.gapsOut + "px"; onTriggered: root.openPage("layout") }
                            HubCard {
                                iconName: "lock"
                                title: "Lock Screen"
                                subtitle: "Ambient effects, sound presets, notifications & alerts"
                                pillText: {
                                    const eff = LockService.effectPreset === "snow" ? "Snow" : (LockService.effectPreset === "rain" ? "Rain" : (LockService.effectPreset === "wind" ? "Wind" : "Clean"));
                                    const snd = LockService.silentMode ? "Muted" : (LockService.ambientSound === "wind" ? "Wind" : (LockService.ambientSound === "rain" ? "Rain" : (LockService.ambientSound === "snow" ? "Winter" : "Silent")));
                                    return eff + " • " + snd;
                                }
                                onTriggered: root.openPage("lockscreen")
                            }
                        }
                        }

                        // ==================== 11. APPEARANCE (4-Tab Layout) ====================
                        Loader {
                            id: appearancePageLoader
                            Layout.fillWidth: true
                            Layout.preferredHeight: item ? item.implicitHeight : 0
                            visible: root.currentPage === "appearance"
                            active: root.currentPage === "appearance"
                            sourceComponent: ColumnLayout {
                                id: appearancePageRoot
                                spacing: 12

                                // ---------- Top Segmented Sub-Tab Bar (Colors | Wallpaper | Effects | Cursor) ----------
                                Rectangle {
                                    id: appTabTrack
                                    Layout.fillWidth: true
                                    implicitHeight: 36
                                    height: 36
                                    radius: Theme.radiusControl + 1
                                    color: Theme.cardBg
                                    border.width: 1
                                    border.color: Theme.borderSubtle
                                    clip: true

                                    readonly property int activeIndex: root.appearanceTab === "wallpaper" ? 1
                                        : (root.appearanceTab === "effects" ? 2 : (root.appearanceTab === "cursor" ? 3 : 0))
                                    readonly property real cellW: (width - 4) / 4

                                    Rectangle {
                                        y: 2
                                        x: 2 + appTabTrack.activeIndex * appTabTrack.cellW
                                        width: appTabTrack.cellW
                                        height: parent.height - 4
                                        radius: Math.max(4, Theme.radiusControl - 1)
                                        color: Theme.surfaceRaised
                                        border.width: 1
                                        border.color: Theme.borderSubtle
                                        Behavior on x { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.springMs; easing.type: Easing.OutBack; easing.overshoot: 0.75 } }
                                    }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.margins: 2
                                        spacing: 0

                                        Repeater {
                                            model: [
                                                { id: "colors", label: "Colors", icon: "palette" },
                                                { id: "wallpaper", label: "Wallpaper", icon: "image" },
                                                { id: "effects", label: "Effects", icon: "layers" },
                                                { id: "cursor", label: "Cursor", icon: "pointer" }
                                            ]
                                            delegate: Item {
                                                required property var modelData
                                                readonly property bool isSel: root.appearanceTab === modelData.id
                                                Layout.fillWidth: true; Layout.fillHeight: true
                                                scale: appTabMouse.pressed ? Theme.pressScaleBtn : 1.0
                                                Behavior on scale { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.hoverMs; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                                RowLayout {
                                                    anchors.centerIn: parent
                                                    width: Math.min(implicitWidth, parent.width - 12)
                                                    spacing: 6
                                                    SvgIcon {
                                                        sourceName: modelData.icon; iconSize: 13
                                                        color: isSel ? Theme.text : (appTabMouse.containsMouse ? Theme.textSub : Theme.textMuted)
                                                        Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                                                    }
                                                    Text {
                                                        Layout.minimumWidth: 0
                                                        text: modelData.label
                                                        color: isSel || appTabMouse.containsMouse ? Theme.text : Theme.textSub
                                                        font.family: Theme.fontSans; font.pixelSize: 12; font.weight: isSel ? Font.DemiBold : Font.Normal
                                                        elide: Text.ElideRight
                                                        Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                                                    }
                                                }

                                                MouseArea {
                                                    id: appTabMouse
                                                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.ArrowCursor
                                                    onClicked: root.selectAppearanceTab(modelData.id)
                                                }
                                            }
                                        }
                                    }
                                }

                                Item {
                                    id: appTabHost
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: root.appearanceTab === "wallpaper" ? appWallpaperTab.implicitHeight
                                        : (root.appearanceTab === "effects" ? appEffectsTab.implicitHeight
                                        : (root.appearanceTab === "cursor" ? cursorPageCol.implicitHeight : appColorsTab.implicitHeight))
                                    clip: true
                                    Behavior on Layout.preferredHeight { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }

                                    // ==================== TAB 1: COLORS ====================
                                    ColumnLayout {
                                        id: appColorsTab
                                        anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                                        spacing: Theme.sectionSpacing
                                        opacity: root.appearanceTab === "colors" ? 1.0 : 0.0
                                        visible: opacity > 0.01
                                        Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }

                                        // Tier 1: All 6 Preconfigured Color Theme Presets (3x2 grid)
                                        GridLayout {
                                            Layout.fillWidth: true
                                            columns: 3
                                            columnSpacing: 8
                                            rowSpacing: 8
                                            enabled: !Theme.wallpaperColorEnabled
                                            opacity: Theme.wallpaperColorEnabled ? 0.45 : 1.0
                                            Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                                            Repeater {
                                                model: Theme.presetCatalog
                                                delegate: UI.LargeButton {
                                                    required property var modelData
                                                    title: modelData.name
                                                    subtitle: modelData.subtitle
                                                    iconName: "palette"
                                                    active: !Theme.wallpaperColorEnabled && root.isPresetActive(modelData.name)
                                                    onClicked: root.selectThemePreset(modelData.name)
                                                }
                                            }
                                        }

                                        // Tier 2: Live Surface & Palette Preview Card
                                        UI.SettingGroup {
                                            Item {
                                                Layout.fillWidth: true
                                                implicitHeight: colorPreviewCol.implicitHeight + 24

                                                ColumnLayout {
                                                    id: colorPreviewCol
                                                    anchors.fill: parent
                                                    anchors.margins: 12
                                                    spacing: 10

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 8
                                                        SvgIcon { sourceName: "palette"; iconSize: 14; color: Theme.textSub }
                                                        ColumnLayout {
                                                            Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 1
                                                            Text {
                                                                Layout.fillWidth: true; Layout.minimumWidth: 0
                                                                text: "Surface & Palette Preview"
                                                                color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.DemiBold
                                                                elide: Text.ElideRight
                                                            }
                                                            Text {
                                                                Layout.fillWidth: true; Layout.minimumWidth: 0
                                                                text: (Theme.wallpaperColorEnabled
                                                                    ? ("ADAPTIVE • " + (Theme.reduceMotion ? "SOLID" : Theme.wallpaperColorMode.toUpperCase()) + " • " + (Theme.wallpaperColorMode === "Gradient" && !Theme.reduceMotion ? Theme.wallpaperRefinedPalette.length : Theme.wallpaperExtractedColors.length) + " TONES")
                                                                    : ("PRESET " + Theme.activePreset.toUpperCase() + " • " + Theme.surfaceTheme.toUpperCase())) + " • " + Math.round(Theme.gradientAngle) + "°"
                                                                color: Theme.textSub; font.family: Theme.fontMono; font.pixelSize: 10
                                                                elide: Text.ElideRight
                                                            }
                                                        }
                                                        Rectangle {
                                                            height: 22; radius: 11; clip: true
                                                            width: colorStateLbl.implicitWidth + 16
                                                            color: Theme.wallpaperColorEnabled ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.16) : Theme.surfaceRaised
                                                            border.width: 1
                                                            border.color: Theme.wallpaperColorEnabled ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45) : Theme.borderSubtle
                                                            Text {
                                                                id: colorStateLbl
                                                                anchors.centerIn: parent
                                                                text: Theme.wallpaperColorEnabled ? "ADAPTIVE" : "MANUAL"
                                                                color: Theme.wallpaperColorEnabled ? Theme.accent : Theme.textSub
                                                                font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.DemiBold
                                                            }
                                                        }
                                                    }

                                                    Rectangle {
                                                        id: colorPreviewStage
                                                        Layout.fillWidth: true
                                                        height: 156
                                                        radius: 10
                                                        clip: true
                                                        color: Theme.surfaceBg
                                                        border.width: 1
                                                        border.color: Theme.borderSubtle

                                                        Canvas {
                                                            anchors.fill: parent
                                                            onPaint: {
                                                                const ctx = getContext("2d");
                                                                ctx.clearRect(0, 0, width, height);
                                                                ctx.strokeStyle = Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.04);
                                                                ctx.lineWidth = 1;
                                                                for (let x = 24; x < width; x += 24) {
                                                                    ctx.beginPath(); ctx.moveTo(x, 0); ctx.lineTo(x, height); ctx.stroke();
                                                                }
                                                                for (let y = 24; y < height; y += 24) {
                                                                    ctx.beginPath(); ctx.moveTo(0, y); ctx.lineTo(width, y); ctx.stroke();
                                                                }
                                                            }
                                                        }

                                                        ColumnLayout {
                                                            anchors.fill: parent
                                                            anchors.margins: 12
                                                            spacing: 8

                                                            // Mini Dynamic Island preview
                                                            Rectangle {
                                                                Layout.alignment: Qt.AlignHCenter
                                                                height: 24; width: 148; radius: 12; clip: true
                                                                color: Theme.pillBg
                                                                border.width: 1; border.color: Theme.borderSubtle
                                                                RowLayout {
                                                                    anchors.centerIn: parent; spacing: 8
                                                                    Text { text: "16:56"; color: Theme.text; font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.Medium }
                                                                    Rectangle { width: 6; height: 6; radius: 3; color: Theme.accent }
                                                                    Text { text: "Appearance"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 10 }
                                                                }
                                                            }

                                                            // Mini themed window showing surface ladder
                                                            Rectangle {
                                                                Layout.alignment: Qt.AlignHCenter
                                                                Layout.preferredWidth: Math.min(340, parent.width - 16)
                                                                Layout.fillHeight: true
                                                                radius: 10; clip: true
                                                                color: Theme.pillBg
                                                                border.width: 1.5
                                                                border.color: Theme.wallpaperColorEnabled ? Theme.accent : Theme.borderSubtle
                                                                ColumnLayout {
                                                                    anchors.fill: parent; anchors.margins: 10; spacing: 6
                                                                    RowLayout {
                                                                        Layout.fillWidth: true
                                                                        Text { Layout.fillWidth: true; Layout.minimumWidth: 0; text: Theme.wallpaperColorEnabled ? "Wallpaper Matched" : Theme.activePreset; color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 11; font.weight: Font.DemiBold; elide: Text.ElideRight }
                                                                        Text { text: "Surface • Raised • Accent"; color: Theme.textMuted; font.family: Theme.fontMono; font.pixelSize: 9 }
                                                                    }
                                                                    RowLayout {
                                                                        Layout.fillWidth: true; Layout.fillHeight: true; spacing: 6
                                                                        Rectangle { Layout.fillWidth: true; Layout.fillHeight: true; radius: 6; color: Theme.surfaceBg; border.width: 1; border.color: Theme.borderSubtle }
                                                                        Rectangle { Layout.fillWidth: true; Layout.fillHeight: true; radius: 6; color: Theme.surfaceRaised; border.width: 1; border.color: Theme.borderSubtle }
                                                                        Rectangle { Layout.fillWidth: true; Layout.fillHeight: true; radius: 6; color: Theme.accent; border.width: 1; border.color: Theme.borderSubtle }
                                                                    }
                                                                }
                                                            }

                                                            // Status footer bar with swatches + Reset
                                                            Rectangle {
                                                                Layout.fillWidth: true; height: 28; radius: 7; clip: true
                                                                color: Theme.pillBg
                                                                border.width: 1; border.color: Theme.borderSubtle
                                                                RowLayout {
                                                                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 6
                                                                    Row {
                                                                        spacing: 4
                                                                        Repeater {
                                                                            model: ["pillBg", "surfaceBg", "surfaceRaised", "accent", "text", "borderColor"]
                                                                            delegate: Rectangle {
                                                                                required property string modelData
                                                                                width: 14; height: 14; radius: 4
                                                                                color: Theme.getSlotHex(modelData)
                                                                                border.width: 1; border.color: Theme.borderSubtle
                                                                            }
                                                                        }
                                                                    }
                                                                    Item { Layout.fillWidth: true }
                                                                    Text {
                                                                        text: "Reset"
                                                                        color: Theme.wallpaperColorEnabled ? Theme.textMuted : Theme.text
                                                                        font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.Medium
                                                                        MouseArea {
                                                                            anchors.fill: parent
                                                                            enabled: !Theme.wallpaperColorEnabled
                                                                            cursorShape: Qt.ArrowCursor
                                                                            onClicked: root.selectThemePreset(Theme.activePreset)
                                                                        }
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        WallpaperColorCard {}

                                        WallpaperLockBanner {
                                            message: "Manual color, surface, gradient, and studio controls below are disabled while \"Adjust colors based on what you see\" is enabled — Paithosh is automatically matching interface colors to your active wallpaper. Turn it off above to resume manual tuning (your previous setup is preserved)."
                                        }

                                        SectionLabel { text: "Surface & Gradients" }
                                        SettingGroup {
                                            enabled: !Theme.wallpaperColorEnabled
                                            opacity: Theme.wallpaperColorEnabled ? 0.45 : 1.0
                                            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                            SettingRow {
                                                showDivider: false; iconName: "contrast"; title: "Global Surface Theme"; subtitle: "Contrast & backdrop style synced across apps"
                                                searchKeywords: "surface theme oled mica adaptive contrast"
                                                CtrlSelect {
                                                    options: ["OLED Pure", "Mica Dark", "Adaptive"]
                                                    currentText: Theme.surfaceTheme
                                                    onSelected: (v) => {
                                                        root.globalSurfaceTheme = v;
                                                        if (root.shellState) root.shellState.applyGlobalSurfaceTheme(v);
                                                        else Theme.applySurfaceTheme(v);
                                                    }
                                                }
                                            }
                                            SettingRow {
                                                iconName: "layers"; title: "Shell Gradient"
                                                subtitle: Theme.reduceMotion ? "Disabled by Reduce motion~" : "Directional gradient on Island, Popover, Menu & Sidebars"
                                                searchKeywords: "shell gradient pillbg island popover sidebar"
                                                enabled: !Theme.reduceMotion
                                                opacity: Theme.reduceMotion ? 0.45 : 1.0
                                                CtrlSwitch {
                                                    checked: !Theme.reduceMotion && (Theme.wallpaperColorEnabled ? Theme.manualShellGradientEnabled : Theme.shellGradientEnabled)
                                                    enabled: !Theme.reduceMotion
                                                    onToggled: (v) => {
                                                        if (root.shellState) root.shellState.setThemeGradients(v, Theme.manualSurfaceGradientEnabled, Theme.manualAccentMode === "Gradient");
                                                        else Theme.setGradientFlags(v, Theme.manualSurfaceGradientEnabled, Theme.manualAccentMode === "Gradient");
                                                        root.loadStudioSlot(root.colorStudioSlot);
                                                    }
                                                }
                                            }
                                            SettingRow {
                                                iconName: "layers"; title: "Surface Gradient"
                                                subtitle: Theme.reduceMotion ? "Disabled by Reduce motion~" : "Directional gradient on Workspace canvas, Detached windows & Modals"
                                                searchKeywords: "surface gradient background workspace modal"
                                                enabled: !Theme.reduceMotion
                                                opacity: Theme.reduceMotion ? 0.45 : 1.0
                                                CtrlSwitch {
                                                    checked: !Theme.reduceMotion && (Theme.wallpaperColorEnabled ? Theme.manualSurfaceGradientEnabled : Theme.surfaceGradientEnabled)
                                                    enabled: !Theme.reduceMotion
                                                    onToggled: (v) => {
                                                        if (root.shellState) root.shellState.setThemeGradients(Theme.manualShellGradientEnabled, v, Theme.manualAccentMode === "Gradient");
                                                        else Theme.setGradientFlags(Theme.manualShellGradientEnabled, v, Theme.manualAccentMode === "Gradient");
                                                        root.loadStudioSlot(root.colorStudioSlot);
                                                    }
                                                }
                                            }
                                            SettingRow {
                                                iconName: "sparkles"; title: "Accent Gradient"
                                                subtitle: Theme.reduceMotion ? "Disabled by Reduce motion~" : "Directional gradient on active buttons, switches, sliders & Hyprland border"
                                                searchKeywords: "accent gradient border active control"
                                                enabled: !Theme.reduceMotion
                                                opacity: Theme.reduceMotion ? 0.45 : 1.0
                                                CtrlSwitch {
                                                    checked: !Theme.reduceMotion && (Theme.wallpaperColorEnabled ? (Theme.manualAccentMode === "Gradient") : Theme.accentGradientEnabled)
                                                    enabled: !Theme.reduceMotion
                                                    onToggled: (v) => {
                                                        if (root.shellState) root.shellState.setThemeGradients(Theme.manualShellGradientEnabled, Theme.manualSurfaceGradientEnabled, v);
                                                        else Theme.setGradientFlags(Theme.manualShellGradientEnabled, Theme.manualSurfaceGradientEnabled, v);
                                                        root.loadStudioSlot(root.colorStudioSlot);
                                                    }
                                                }
                                            }
                                            Item {
                                                readonly property bool anyGrad: !Theme.reduceMotion && (Theme.wallpaperColorEnabled
                                                    ? (Theme.manualShellGradientEnabled || Theme.manualSurfaceGradientEnabled || Theme.manualAccentMode === "Gradient")
                                                    : (Theme.shellGradientEnabled || Theme.surfaceGradientEnabled || Theme.accentGradientEnabled))
                                                Layout.fillWidth: true
                                                implicitHeight: anyGrad ? angleRow.implicitHeight : 0
                                                clip: true
                                                visible: implicitHeight > 0.5
                                                opacity: anyGrad ? 1.0 : 0.0
                                                Behavior on implicitHeight { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                                Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                                SettingRow {
                                                    id: angleRow
                                                    width: parent.width
                                                    iconName: "sliders"; title: "Gradient Angle"; subtitle: "Shared light direction across shell, workspace & borders"
                                                    searchKeywords: "gradient angle degree direction"
                                                    CtrlSlider {
                                                        from: 0; to: 360; unit: "°"
                                                        value: Theme.wallpaperColorEnabled ? Theme.manualGradientAngle : Theme.gradientAngle
                                                        onMoved: (v) => {
                                                            root.gradientAngle = v;
                                                            if (root.shellState) root.shellState.setThemeGradientAngle(v);
                                                            else Theme.setGradientAngle(v);
                                                        }
                                                    }
                                                }
                                            }
                                            SettingRow {
                                                iconName: "palette"; title: "Theme Palette"; subtitle: "Click any swatch to customize in Studio"
                                                searchKeywords: "palette colors shell surface accent raised text border hex"
                                                RowLayout {
                                                    spacing: 6
                                                    Repeater {
                                                        model: [
                                                            { slot: "pillBg", label: "Shell" },
                                                            { slot: "surfaceBg", label: "Surface" },
                                                            { slot: "accent", label: "Accent" },
                                                            { slot: "surfaceRaised", label: "Raised" },
                                                            { slot: "text", label: "Text" },
                                                            { slot: "borderColor", label: "Border" }
                                                        ]
                                                        delegate: Rectangle {
                                                            id: quickSwatch
                                                            required property var modelData
                                                            readonly property bool isTarget: !Theme.wallpaperColorEnabled && root.studioExpanded && root.colorStudioSlot === modelData.slot
                                                            width: 24; height: 24; radius: 7; clip: true
                                                            color: Theme.getSlotHex(modelData.slot)
                                                            border.width: isTarget ? 2 : 1
                                                            border.color: isTarget
                                                                ? Theme.accent
                                                                : ((!Theme.wallpaperColorEnabled && swHover.containsMouse) ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.55) : Theme.borderSubtle)
                                                            scale: (!Theme.wallpaperColorEnabled && swHover.pressed) ? 0.92 : ((!Theme.wallpaperColorEnabled && swHover.containsMouse) ? 1.06 : 1.0)
                                                            Behavior on border.color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                                            Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }
                                                            MouseArea {
                                                                id: swHover
                                                                anchors.fill: parent
                                                                enabled: !Theme.wallpaperColorEnabled
                                                                hoverEnabled: !Theme.wallpaperColorEnabled
                                                                cursorShape: Qt.ArrowCursor
                                                                onClicked: {
                                                                    root.loadStudioSlot(quickSwatch.modelData.slot);
                                                                    root.studioExpanded = true;
                                                                }
                                                            }
                                                        }
                                                    }
                                                    CtrlBtn {
                                                        text: "Reset"
                                                        ghost: true
                                                        enabled: !Theme.wallpaperColorEnabled
                                                        onClicked: root.selectThemePreset(Theme.activePreset)
                                                    }
                                                }
                                            }
                                        }

                                        AdvancedSection {
                                            id: themeStudioAdv
                                            title: "Theme Color & Gradient Studio"
                                            subtitle: "Shell, Surface, Accent, Raised, Text, Border & Gradient Stops"
                                            enabled: !Theme.wallpaperColorEnabled
                                            opacity: Theme.wallpaperColorEnabled ? 0.45 : 1.0
                                            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                            onExpandedChanged: {
                                                if (root.studioExpanded !== expanded) root.studioExpanded = expanded;
                                            }
                                            Connections {
                                                target: root
                                                function onStudioExpandedChanged() {
                                                    if (themeStudioAdv.expanded !== root.studioExpanded) {
                                                        themeStudioAdv.expanded = root.studioExpanded;
                                                    }
                                                }
                                            }
                                            Item {
                                                Layout.fillWidth: true
                                                implicitHeight: hsvStudioCol.implicitHeight + 24
                                                ColumnLayout {
                                                    id: hsvStudioCol
                                                    readonly property var curGroup: root.studioGroupForSlot(root.colorStudioSlot)
                                                    readonly property bool hasStop2: curGroup.slot2 !== ""
                                                    readonly property bool isStop2: hasStop2 && root.colorStudioSlot === curGroup.slot2
                                                    anchors.fill: parent; anchors.margins: 12; spacing: 10

                                                    // 1. Multi-option Layer Selector + Base/End Gradient Stop Segmented Switcher
                                                    RowLayout {
                                                        Layout.fillWidth: true; spacing: 8
                                                        CtrlSelect {
                                                            id: studioLayerSelect
                                                            implicitWidth: 168
                                                            options: [
                                                                "Shell Chrome",
                                                                "Surface Canvas",
                                                                "Accent & Focus",
                                                                "Raised Chrome",
                                                                "Primary Text",
                                                                "Border Tint"
                                                            ]
                                                            currentText: hsvStudioCol.curGroup.label
                                                            onSelected: (label) => {
                                                                for (let i = 0; i < root.studioGroups.length; ++i) {
                                                                    if (root.studioGroups[i].label === label) {
                                                                        root.loadStudioSlot(root.studioGroups[i].slot1);
                                                                        return;
                                                                    }
                                                                }
                                                            }
                                                        }

                                                        // Segmented Stop Selector (Base vs Gradient End) for Shell / Surface / Accent
                                                        Rectangle {
                                                            id: stopSegmentTrack
                                                            Layout.preferredWidth: hsvStudioCol.hasStop2 ? 156 : 0
                                                            height: 30
                                                            radius: 9
                                                            clip: true
                                                            visible: Layout.preferredWidth > 1
                                                            opacity: hsvStudioCol.hasStop2 ? 1.0 : 0.0
                                                            color: Theme.pillBg
                                                            border.width: 1
                                                            border.color: Theme.borderSubtle
                                                            Behavior on Layout.preferredWidth { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                                            Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

                                                            Rectangle {
                                                                id: stopThumb
                                                                y: 2
                                                                x: hsvStudioCol.isStop2 ? (stopSegmentTrack.width / 2) : 2
                                                                width: Math.max(0, stopSegmentTrack.width / 2 - 2)
                                                                height: stopSegmentTrack.height - 4
                                                                radius: 7
                                                                color: Theme.surfaceRaised
                                                                border.width: 1
                                                                border.color: Theme.borderSubtle
                                                                Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                                            }

                                                            Row {
                                                                anchors.fill: parent
                                                                Item {
                                                                    width: stopSegmentTrack.width / 2
                                                                    height: stopSegmentTrack.height
                                                                    scale: stop1Mouse.pressed ? 0.94 : 1.0
                                                                    Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }
                                                                    RowLayout {
                                                                        anchors.centerIn: parent; spacing: 5
                                                                        Rectangle {
                                                                            width: 9; height: 9; radius: 4.5
                                                                            color: Theme.getSlotHex(hsvStudioCol.curGroup.slot1)
                                                                            border.width: 1; border.color: Theme.borderSubtle
                                                                        }
                                                                        Text {
                                                                            text: "Base"
                                                                            color: !hsvStudioCol.isStop2 ? Theme.text : Theme.textSub
                                                                            font.family: Theme.fontSans; font.pixelSize: 11
                                                                            font.weight: !hsvStudioCol.isStop2 ? Font.DemiBold : Font.Medium
                                                                        }
                                                                    }
                                                                    MouseArea {
                                                                        id: stop1Mouse
                                                                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.ArrowCursor
                                                                        onClicked: root.loadStudioSlot(hsvStudioCol.curGroup.slot1)
                                                                    }
                                                                }
                                                                Item {
                                                                    width: stopSegmentTrack.width / 2
                                                                    height: stopSegmentTrack.height
                                                                    scale: stop2Mouse.pressed ? 0.94 : 1.0
                                                                    Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }
                                                                    RowLayout {
                                                                        anchors.centerIn: parent; spacing: 5
                                                                        Rectangle {
                                                                            width: 9; height: 9; radius: 4.5
                                                                            color: hsvStudioCol.hasStop2 ? Theme.getSlotHex(hsvStudioCol.curGroup.slot2) : "transparent"
                                                                            border.width: 1; border.color: Theme.borderSubtle
                                                                        }
                                                                        Text {
                                                                            text: "End"
                                                                            color: hsvStudioCol.isStop2 ? Theme.text : Theme.textSub
                                                                            font.family: Theme.fontSans; font.pixelSize: 11
                                                                            font.weight: hsvStudioCol.isStop2 ? Font.DemiBold : Font.Medium
                                                                        }
                                                                    }
                                                                    MouseArea {
                                                                        id: stop2Mouse
                                                                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.ArrowCursor
                                                                        onClicked: if (hsvStudioCol.hasStop2) root.loadStudioSlot(hsvStudioCol.curGroup.slot2)
                                                                    }
                                                                }
                                                            }
                                                        }

                                                        Item { Layout.fillWidth: true }

                                                        CtrlBtn {
                                                            text: "Auto"
                                                            ghost: true
                                                            enabled: root.isSlotCustomized(root.colorStudioSlot)
                                                            onClicked: {
                                                                if (root.shellState) root.shellState.clearThemeColorOverride(root.colorStudioSlot);
                                                                else Theme.clearPaletteOverride(root.colorStudioSlot);
                                                                root.loadStudioSlot(root.colorStudioSlot);
                                                            }
                                                        }
                                                        CtrlBtn {
                                                            text: "Reset"
                                                            ghost: true
                                                            onClicked: root.selectThemePreset(Theme.activePreset)
                                                        }
                                                    }

                                                    Text {
                                                        Layout.fillWidth: true
                                                        Layout.minimumWidth: 0
                                                        text: hsvStudioCol.curGroup.desc + (hsvStudioCol.isStop2 ? " • Gradient End Stop" : (hsvStudioCol.hasStop2 ? " • Base Stop" : ""))
                                                        color: Theme.textSub
                                                        font.family: Theme.fontSans
                                                        font.pixelSize: 11
                                                        elide: Text.ElideRight
                                                    }

                                                    // 2. HSV Canvas + Hue Slider + Hex Input + Quick Swatches + Gradient Pair Strip
                                                    RowLayout {
                                                        Layout.fillWidth: true; spacing: 14
                                                        Rectangle {
                                                            id: svBox
                                                            Layout.preferredWidth: 152
                                                            Layout.preferredHeight: 152
                                                            Layout.alignment: Qt.AlignTop
                                                            radius: 10; clip: true
                                                            color: Qt.hsva(root.studioHue, 1.0, 1.0, 1.0)
                                                            border.width: 1; border.color: Theme.borderSubtle
                                                            Rectangle {
                                                                anchors.fill: parent; radius: 10
                                                                gradient: Gradient {
                                                                    orientation: Gradient.Horizontal
                                                                    GradientStop { position: 0.0; color: "#ffffff" }
                                                                    GradientStop { position: 1.0; color: "transparent" }
                                                                }
                                                            }
                                                            Rectangle {
                                                                anchors.fill: parent; radius: 10
                                                                gradient: Gradient {
                                                                    orientation: Gradient.Vertical
                                                                    GradientStop { position: 0.0; color: "transparent" }
                                                                    GradientStop { position: 1.0; color: "#000000" }
                                                                }
                                                            }
                                                            Rectangle {
                                                                width: 12; height: 12; radius: 6
                                                                x: Math.max(0, Math.min(svBox.width - width, root.studioSat * (svBox.width - width)))
                                                                y: Math.max(0, Math.min(svBox.height - height, (1.0 - root.studioVal) * (svBox.height - height)))
                                                                color: "transparent"
                                                                border.width: 2; border.color: "#ffffff"
                                                                scale: svMouse.pressed ? 1.22 : 1.0
                                                                Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }
                                                                Rectangle {
                                                                    anchors.fill: parent; anchors.margins: 2; radius: 4
                                                                    color: "transparent"
                                                                    border.width: 1; border.color: Qt.rgba(0, 0, 0, 0.55)
                                                                }
                                                            }
                                                            MouseArea {
                                                                id: svMouse
                                                                anchors.fill: parent
                                                                preventStealing: true
                                                                cursorShape: Qt.CrossCursor
                                                                onPressed: (m) => { root.applyStudioHsv(root.studioHue, m.x / width, 1.0 - m.y / height); }
                                                                onPositionChanged: (m) => { if (pressed) root.applyStudioHsv(root.studioHue, m.x / width, 1.0 - m.y / height); }
                                                            }
                                                        }

                                                        ColumnLayout {
                                                            Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 8
                                                            RowLayout {
                                                                Layout.fillWidth: true
                                                                Text { text: "Hue"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 11; Layout.fillWidth: true }
                                                                Text {
                                                                    text: Math.round(root.studioHue * 360) + "°"
                                                                    color: Theme.textMuted; font.family: Theme.fontMono; font.pixelSize: 10
                                                                }
                                                            }
                                                            HueSlider {
                                                                Layout.fillWidth: true
                                                                value: root.studioHue
                                                                onMoved: root.applyStudioHsv(value, root.studioSat, root.studioVal)
                                                            }

                                                            RowLayout {
                                                                Layout.fillWidth: true
                                                                Text { text: "Hex Code"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 11; Layout.fillWidth: true }
                                                                Text {
                                                                    text: "S " + Math.round(root.studioSat * 100) + "% • V " + Math.round(root.studioVal * 100) + "%"
                                                                    color: Theme.textMuted; font.family: Theme.fontMono; font.pixelSize: 10
                                                                }
                                                            }
                                                            RowLayout {
                                                                Layout.fillWidth: true; spacing: 8
                                                                Rectangle {
                                                                    id: studioHexBox
                                                                    Layout.fillWidth: true; Layout.minimumWidth: 0; height: 32; radius: 8; clip: true
                                                                    color: Theme.pillBg
                                                                    border.width: 1
                                                                    border.color: root.studioHexError !== "" ? Theme.danger : (studioHexField.activeFocus ? Theme.accent : Theme.borderSubtle)
                                                                    Behavior on border.color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }

                                                                    transform: Translate { id: hexShakeTrans; x: 0 }
                                                                    SequentialAnimation {
                                                                        id: hexShake
                                                                        NumberAnimation { target: hexShakeTrans; property: "x"; to: -8; duration: 45 }
                                                                        NumberAnimation { target: hexShakeTrans; property: "x"; to: 8; duration: 45 }
                                                                        NumberAnimation { target: hexShakeTrans; property: "x"; to: -6; duration: 45 }
                                                                        NumberAnimation { target: hexShakeTrans; property: "x"; to: 0; duration: 45 }
                                                                    }

                                                                    RowLayout {
                                                                        anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 8
                                                                        Rectangle {
                                                                            width: 16; height: 16; radius: 5
                                                                            color: Theme.getSlotHex(root.colorStudioSlot)
                                                                            border.width: 1; border.color: Theme.borderSubtle
                                                                        }
                                                                        AnimatedTextInput {
                                                                            id: studioHexField
                                                                            Layout.fillWidth: true; Layout.minimumWidth: 0
                                                                            verticalAlignment: TextInput.AlignVCenter
                                                                            textColor: Theme.text
                                                                            font.family: Theme.fontMono; font.pixelSize: 12
                                                                            maximumLength: 7; clip: true
                                                                            Component.onCompleted: text = root.studioHexInput
                                                                            Connections {
                                                                                target: root
                                                                                function onStudioHexInputChanged() {
                                                                                    if (studioHexField.text !== root.studioHexInput) {
                                                                                        studioHexField.text = root.studioHexInput;
                                                                                    }
                                                                                }
                                                                            }
                                                                            onTextChanged: {
                                                                                if (root.studioHexError !== "") root.studioHexError = "";
                                                                                root.studioHexInput = text;
                                                                            }
                                                                            Keys.onEscapePressed: (event) => {
                                                                                focus = false;
                                                                                root.forceActiveFocus();
                                                                                event.accepted = true;
                                                                            }
                                                                            onAccepted: root.applyStudioHex(text, hexShake)
                                                                            Text {
                                                                                anchors.fill: parent; verticalAlignment: Text.AlignVCenter
                                                                                text: "#rrggbb"
                                                                                color: Theme.textMuted; font: parent.font
                                                                                visible: parent.text === ""
                                                                            }
                                                                        }
                                                                    }
                                                                }
                                                                CtrlBtn {
                                                                    text: "Apply"
                                                                    onClicked: root.applyStudioHex(studioHexField.text, hexShake)
                                                                }
                                                            }
                                                            Text {
                                                                visible: root.studioHexError !== ""
                                                                Layout.fillWidth: true; Layout.minimumWidth: 0
                                                                text: root.studioHexError
                                                                color: Theme.dangerText
                                                                font.family: Theme.fontSans; font.pixelSize: 11
                                                                elide: Text.ElideRight
                                                            }

                                                            // Curated Quick Swatches (context-aware: dark surfaces vs bright accents)
                                                            RowLayout {
                                                                Layout.fillWidth: true; spacing: 6
                                                                Text {
                                                                    text: "Swatches"
                                                                    color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 11
                                                                }
                                                                Item { Layout.fillWidth: true }
                                                                Repeater {
                                                                    model: (hsvStudioCol.curGroup.id === "shell" || hsvStudioCol.curGroup.id === "surface" || hsvStudioCol.curGroup.id === "raised")
                                                                        ? ["#000000", "#0b0b0c", "#141416", "#1a1f29", "#1e1e2e", "#0d1216", "#182436", "#232136"]
                                                                        : ["#ffffff", "#eceff4", "#88c0d0", "#a8c7fa", "#cba6f7", "#80cbc4", "#f5c2e7", "#f9e2af"]
                                                                    delegate: Rectangle {
                                                                        id: pickSwatch
                                                                        required property string modelData
                                                                        readonly property bool matched: Theme.getSlotHex(root.colorStudioSlot) === modelData
                                                                        width: 20; height: 20; radius: 6; clip: true
                                                                        color: modelData
                                                                        border.width: matched ? 2 : 1
                                                                        border.color: matched
                                                                            ? Theme.accent
                                                                            : (psMouse.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.55) : Theme.borderSubtle)
                                                                        scale: psMouse.pressed ? 0.88 : (psMouse.containsMouse ? 1.08 : 1.0)
                                                                        Behavior on border.color { ColorAnimation { duration: 130; easing.type: Easing.OutCubic } }
                                                                        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }
                                                                        MouseArea {
                                                                            id: psMouse
                                                                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.ArrowCursor
                                                                            onClicked: root.applyStudioHex(pickSwatch.modelData, null)
                                                                        }
                                                                    }
                                                                }
                                                            }

                                                            // Live Gradient Pair Strip (only for gradient-capable layers)
                                                            Rectangle {
                                                                Layout.fillWidth: true
                                                                Layout.preferredHeight: hsvStudioCol.hasStop2 ? 24 : 0
                                                                radius: 7; clip: true
                                                                visible: Layout.preferredHeight > 1
                                                                opacity: hsvStudioCol.hasStop2 ? 1.0 : 0.0
                                                                color: Theme.getSlotHex(hsvStudioCol.curGroup.slot1)
                                                                border.width: 1; border.color: Theme.borderSubtle
                                                                Behavior on Layout.preferredHeight { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                                                Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

                                                                ThemeGradientFill {
                                                                    anchors.fill: parent; anchors.margins: 1
                                                                    enabled: hsvStudioCol.hasStop2
                                                                    color1: Theme.getSlotHex(hsvStudioCol.curGroup.slot1)
                                                                    color2: hsvStudioCol.hasStop2 ? Theme.getSlotHex(hsvStudioCol.curGroup.slot2) : color1
                                                                    angle: 90
                                                                    cornerRadius: 6
                                                                }
                                                                RowLayout {
                                                                    anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8
                                                                    Text {
                                                                        text: "Base " + Theme.getSlotHex(hsvStudioCol.curGroup.slot1)
                                                                        color: Theme.contrastFg(Theme.getSlotHex(hsvStudioCol.curGroup.slot1))
                                                                        font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.Medium
                                                                    }
                                                                    Item { Layout.fillWidth: true }
                                                                    Text {
                                                                        text: "End " + (hsvStudioCol.hasStop2 ? Theme.getSlotHex(hsvStudioCol.curGroup.slot2) : "")
                                                                        color: hsvStudioCol.hasStop2 ? Theme.contrastFg(Theme.getSlotHex(hsvStudioCol.curGroup.slot2)) : Theme.textSub
                                                                        font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.Medium
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }

                                                    // 3. Dedicated Live Preview (clearly separated from Hex input)
                                                    Rectangle { Layout.fillWidth: true; height: 1; color: Theme.borderSubtle }

                                                    RowLayout {
                                                        Layout.fillWidth: true; spacing: 8
                                                        Text {
                                                            text: "LIVE PREVIEW"
                                                            color: Theme.textMuted
                                                            font.family: Theme.fontSans
                                                            font.pixelSize: 10
                                                            font.weight: Font.Bold
                                                            font.letterSpacing: 0.6
                                                        }
                                                        Item { Layout.fillWidth: true }
                                                        Text {
                                                            text: (Theme.shellGradientEnabled || Theme.surfaceGradientEnabled || Theme.accentGradientEnabled)
                                                                ? ("Gradient • " + Theme.gradientAngle + "°")
                                                                : "Solid Palette"
                                                            color: Theme.textMuted
                                                            font.family: Theme.fontMono
                                                            font.pixelSize: 10
                                                        }
                                                    }

                                                    Rectangle {
                                                        Layout.fillWidth: true; height: 54; radius: 10; clip: true
                                                        color: Theme.surfaceBg
                                                        border.width: 1; border.color: Theme.borderSubtle
                                                        ThemeGradientFill {
                                                            anchors.fill: parent; anchors.margins: 1
                                                            enabled: Theme.surfaceGradientEnabled
                                                            color1: Theme.surfaceBg; colorMid: Theme.surfaceBgMid; color2: Theme.surfaceBg2
                                                            cornerRadius: 9
                                                        }
                                                        RowLayout {
                                                            anchors.fill: parent; anchors.margins: 10; spacing: 10
                                                            Rectangle {
                                                                height: 32; radius: 16; clip: true
                                                                Layout.fillWidth: true; Layout.minimumWidth: 0
                                                                color: Theme.pillBg
                                                                border.width: 1; border.color: Theme.borderSubtle
                                                                ThemeGradientFill {
                                                                    anchors.fill: parent; anchors.margins: 1
                                                                    enabled: Theme.shellGradientEnabled
                                                                    color1: Theme.pillBg; colorMid: Theme.pillBgMid; color2: Theme.pillBg2
                                                                    cornerRadius: 15
                                                                }
                                                                RowLayout {
                                                                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 8
                                                                    Text {
                                                                        text: "24°C"
                                                                        color: Theme.text
                                                                        font.family: Theme.fontSans; font.pixelSize: 11; font.weight: Font.Bold
                                                                    }
                                                                    Item { Layout.fillWidth: true }
                                                                    Rectangle {
                                                                        implicitWidth: badgePreviewTxt.implicitWidth + 16; height: 20; radius: 10; clip: true
                                                                        color: Theme.accent
                                                                        ThemeGradientFill {
                                                                            anchors.fill: parent
                                                                            enabled: Theme.accentGradientEnabled
                                                                            color1: Theme.accent; colorMid: Theme.accentMid; color2: Theme.accent2
                                                                            cornerRadius: 10
                                                                        }
                                                                        Text {
                                                                            id: badgePreviewTxt
                                                                            anchors.centerIn: parent
                                                                            text: "Accent"
                                                                            color: Theme.accentFg
                                                                            font.family: Theme.fontSans; font.pixelSize: 10; font.weight: Font.DemiBold
                                                                        }
                                                                    }
                                                                    Item { Layout.fillWidth: true }
                                                                    Text {
                                                                        text: "09:41"
                                                                        color: Theme.textSub
                                                                        font.family: Theme.fontMono; font.pixelSize: 11; font.weight: Font.Medium
                                                                    }
                                                                }
                                                            }
                                                            Rectangle {
                                                                width: 64; height: 32; radius: 8
                                                                color: Theme.surfaceRaised
                                                                border.width: 1; border.color: Theme.borderSubtle
                                                                Text {
                                                                    anchors.centerIn: parent
                                                                    text: "Raised"
                                                                    color: Theme.textSub
                                                                    font.family: Theme.fontSans; font.pixelSize: 11; font.weight: Font.Medium
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // ==================== TAB 2: WALLPAPER ====================
                                    ColumnLayout {
                                        id: appWallpaperTab
                                        anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                                        spacing: Theme.sectionSpacing
                                        opacity: root.appearanceTab === "wallpaper" ? 1.0 : 0.0
                                        visible: opacity > 0.01
                                        Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }

                                        // Tier 1: 3 Wallpaper Mode Presets
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            UI.LargeButton {
                                                title: "Static"
                                                subtitle: "PNG • JPG • WEBP"
                                                iconName: "image"
                                                active: !Theme.wallpapersDisabled && !bgLayer.liveWallpaperEnabled
                                                onClicked: {
                                                    if (root.shellState) root.shellState.setWallpapersDisabled(false);
                                                    else Theme.setWallpapersDisabled(false);
                                                    if (typeof bgLayer !== "undefined") bgLayer.liveWallpaperEnabled = false;
                                                }
                                            }
                                            UI.LargeButton {
                                                title: "Live Video"
                                                subtitle: Theme.reduceMotion ? "Paused (Reduce motion)" : "MP4 • WEBM • GIF"
                                                iconName: "video"
                                                enabled: !Theme.reduceMotion
                                                active: !Theme.wallpapersDisabled && !Theme.reduceMotion && bgLayer.liveWallpaperEnabled
                                                onClicked: {
                                                    if (root.shellState) root.shellState.setWallpapersDisabled(false);
                                                    else Theme.setWallpapersDisabled(false);
                                                    if (typeof bgLayer !== "undefined") bgLayer.liveWallpaperEnabled = true;
                                                }
                                            }
                                            UI.LargeButton {
                                                title: "Disabled"
                                                subtitle: "Solid theme surface"
                                                iconName: "eye-off"
                                                active: Theme.wallpapersDisabled
                                                onClicked: {
                                                    if (root.shellState) root.shellState.setWallpapersDisabled(true);
                                                    else Theme.setWallpapersDisabled(true);
                                                }
                                            }
                                        }

                                        SectionLabel { text: "Wallpaper & Transitions" }
                                        SettingGroup {
                                            SettingRow {
                                                showDivider: true
                                                iconName: Theme.wallpapersDisabled ? "eye-off" : "image"
                                                title: "Wallpapers"
                                                subtitle: Theme.wallpapersDisabled
                                                    ? "Off • Background follows your manual theme surface color" + (Theme.surfaceGradientEnabled ? " & gradient" : "") + " (adaptive colors off)"
                                                    : "Display desktop wallpaper image (turn off to use your theme's surface color & manual colors)"
                                                searchKeywords: "wallpapers disable wallpapers solid background theme color no wallpaper off"

                                                CtrlSwitch {
                                                    checked: !Theme.wallpapersDisabled
                                                    onToggled: (v) => {
                                                        if (root.shellState) root.shellState.setWallpapersDisabled(!v);
                                                        else Theme.setWallpapersDisabled(!v);
                                                    }
                                                }
                                            }
                                            SettingRow {
                                                showDivider: false
                                                enabled: !Theme.wallpapersDisabled && !Theme.reduceMotion
                                                opacity: (!Theme.wallpapersDisabled && !Theme.reduceMotion) ? 1.0 : 0.45
                                                iconName: "video"
                                                title: "Live Wallpapers"
                                                subtitle: Theme.reduceMotion
                                                    ? "Paused while Reduce motion~ is active"
                                                    : (bgLayer.liveWallpaperEnabled
                                                        ? "On • Supports looping video (.mp4, .webm, .mkv, .mov) & animated GIF wallpapers"
                                                        : "Enable animated video and GIF desktop wallpapers")
                                                searchKeywords: "live wallpaper animated video gif mp4 webm motion background performance"

                                                CtrlSwitch {
                                                    checked: bgLayer.liveWallpaperEnabled
                                                    enabled: !Theme.wallpapersDisabled && !Theme.reduceMotion
                                                    onToggled: (v) => {
                                                        if (root.shellState) root.shellState.setLiveWallpaperEnabled(v);
                                                        else bgLayer.liveWallpaperEnabled = v;
                                                    }
                                                }
                                            }
                                        }
                                        WallpaperLockBanner {
                                            active: bgLayer.liveWallpaperEnabled && !Theme.wallpapersDisabled && !Theme.reduceMotion
                                            tone: Theme.warn
                                            iconName: "alert-triangle"
                                            message: "Live wallpapers continuously decode video/animation on the GPU, which increases power draw and may slightly reduce battery life or graphics performance during heavy workloads. Pauses automatically on lock screen or when Reduce motion~ is enabled."
                                        }
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 12
                                            enabled: !Theme.wallpapersDisabled
                                            opacity: Theme.wallpapersDisabled ? 0.45 : 1.0
                                            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                                            WallpaperLockBanner {
                                                active: Theme.reduceMotion && !Theme.wallpapersDisabled
                                                message: "Wallpaper transitions are locked to fast crossfade while Reduce motion~ is active."
                                            }

                                            GridLayout {
                                                Layout.fillWidth: true; columns: 3; columnSpacing: 8; rowSpacing: 8
                                                enabled: !Theme.reduceMotion
                                                opacity: Theme.reduceMotion ? 0.45 : 1.0
                                                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                                PresetCard {
                                                    title: "Crossfade + Scale"
                                                    subtitle: "Smooth zoom & fade"
                                                    active: !Theme.reduceMotion && bgLayer.transitionMode === "crossfade-scale"
                                                    onTriggered: { bgLayer.transitionMode = "crossfade-scale"; }
                                                }
                                                PresetCard {
                                                    title: "Crossfade"
                                                    subtitle: "Clean opacity blend"
                                                    active: Theme.reduceMotion || bgLayer.transitionMode === "crossfade"
                                                    onTriggered: { bgLayer.transitionMode = "crossfade"; }
                                                }
                                                PresetCard {
                                                    title: "Instant"
                                                    subtitle: "Zero transition delay"
                                                    active: !Theme.reduceMotion && bgLayer.transitionMode === "instant"
                                                    onTriggered: { bgLayer.transitionMode = "instant"; }
                                                }
                                            }
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                SvgIcon {
                                                    sourceName: "image"
                                                    iconSize: 15
                                                    color: Theme.textSub
                                                }
                                                Text {
                                                    Layout.fillWidth: true
                                                    Layout.minimumWidth: 0
                                                    text: bgLayer.wallpapers.length + " / " + bgLayer.maxWallpapers + " • ~/.config/paithosh/wallpapers"
                                                    color: Theme.textMuted
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 11
                                                    elide: Text.ElideMiddle
                                                }
                                                CtrlBtn {
                                                    text: "Open Folder"
                                                    ghost: true
                                                    onClicked: {
                                                        if (root.shellState) root.shellState.openFilesAt(bgLayer.wallpaperDir, "");
                                                    }
                                                }
                                                CtrlBtn {
                                                    text: bgLayer.importing ? "Adding..." : "Add Wallpaper"
                                                    enabled: !bgLayer.importing
                                                    onClicked: {
                                                        if (root.shellState) root.shellState.openWallpaperPicker();
                                                    }
                                                }
                                            }
                                            Rectangle {
                                                visible: bgLayer.wallpapers.length === 0
                                                Layout.fillWidth: true
                                                implicitHeight: 112
                                                radius: 12
                                                clip: true
                                                color: Theme.cardBg
                                                border.width: 1
                                                border.color: Theme.borderSubtle

                                                ColumnLayout {
                                                    anchors.centerIn: parent
                                                    width: Math.min(parent.width - 32, 360)
                                                    spacing: 8

                                                    RowLayout {
                                                        Layout.alignment: Qt.AlignHCenter
                                                        spacing: 8
                                                        SvgIcon {
                                                            sourceName: "image"
                                                            iconSize: 18
                                                            color: Theme.textSub
                                                        }
                                                        Text {
                                                            text: "No wallpapers in Paithosh yet"
                                                            color: Theme.text
                                                            font.family: Theme.fontSans
                                                            font.pixelSize: 13
                                                            font.weight: Font.DemiBold
                                                        }
                                                    }
                                                    Text {
                                                        Layout.fillWidth: true
                                                        Layout.minimumWidth: 0
                                                        horizontalAlignment: Text.AlignHCenter
                                                        text: "Add an image to copy it into ~/.config/paithosh/wallpapers and apply it immediately."
                                                        color: Theme.textSub
                                                        font.family: Theme.fontSans
                                                        font.pixelSize: 11
                                                        wrapMode: Text.WordWrap
                                                    }
                                                }
                                            }
                                            GridLayout {
                                                visible: bgLayer.wallpapers.length > 0
                                                Layout.fillWidth: true
                                                columns: 2
                                                columnSpacing: 10
                                                rowSpacing: 10
                                                Repeater {
                                                    model: bgLayer.wallpapers
                                                    delegate: Rectangle {
                                                        id: wpCard
                                                        required property string modelData
                                                        required property int index
                                                        readonly property bool isActive: bgLayer.currentIndex === index
                                                        readonly property bool isVideo: bgLayer.isVideoPath(modelData)
                                                        readonly property bool isGif: bgLayer.isAnimatedImagePath(modelData)
                                                        readonly property string previewUrl: bgLayer.previewUrlFor(modelData)

                                                        Layout.fillWidth: true
                                                        implicitHeight: 168
                                                        radius: 12
                                                        clip: true
                                                        color: isActive ? Theme.cardHover : (wpMouse.containsMouse ? Theme.cardHover : Theme.cardBg)
                                                        border.width: isActive ? 2 : 1
                                                        border.color: isActive
                                                            ? Theme.accent
                                                            : (wpMouse.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45) : Theme.borderSubtle)
                                                        scale: wpMouse.pressed ? 0.96 : 1.0

                                                        Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                                        Behavior on border.color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                                        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                                                        ColumnLayout {
                                                            anchors.fill: parent
                                                            anchors.margins: 8
                                                            spacing: 8

                                                            Rectangle {
                                                                Layout.fillWidth: true
                                                                Layout.fillHeight: true
                                                                radius: 8
                                                                clip: true
                                                                color: Theme.surfaceRaised

                                                                Image {
                                                                    id: wpPreviewImg
                                                                    anchors.fill: parent
                                                                    source: wpCard.previewUrl
                                                                    visible: wpCard.previewUrl !== ""
                                                                    fillMode: Image.PreserveAspectCrop
                                                                    asynchronous: true
                                                                    cache: true
                                                                    sourceSize.width: Theme.reduceMotion ? 240 : 480
                                                                    sourceSize.height: Theme.reduceMotion ? 135 : 270
                                                                    scale: wpMouse.containsMouse ? 1.04 : 1.0
                                                                    opacity: status === Image.Ready ? 1.0 : 0.0
                                                                    Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                                                                    Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                                                }

                                                                SvgIcon {
                                                                    anchors.centerIn: parent
                                                                    opacity: (wpCard.isVideo && wpPreviewImg.status !== Image.Ready) ? 1.0 : 0.0
                                                                    visible: opacity > 0.01
                                                                    sourceName: "video"
                                                                    iconSize: 28
                                                                    color: Theme.textSub
                                                                    Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                                                }

                                                                Rectangle {
                                                                    visible: wpCard.isVideo || wpCard.isGif
                                                                    anchors.top: parent.top
                                                                    anchors.left: parent.left
                                                                    anchors.margins: 6
                                                                    height: 20
                                                                    implicitWidth: wpKindLbl.implicitWidth + 12
                                                                    radius: 10
                                                                    clip: true
                                                                    color: Qt.rgba(Theme.pillBg.r, Theme.pillBg.g, Theme.pillBg.b, 0.78)
                                                                    border.width: 1
                                                                    border.color: Theme.borderSubtle

                                                                    Text {
                                                                        id: wpKindLbl
                                                                        anchors.centerIn: parent
                                                                        text: wpCard.isVideo ? "LIVE" : "GIF"
                                                                        color: Theme.text
                                                                        font.family: Theme.fontMono
                                                                        font.pixelSize: 10
                                                                        font.weight: Font.DemiBold
                                                                    }
                                                                }

                                                                Rectangle {
                                                                    anchors.top: parent.top
                                                                    anchors.right: parent.right
                                                                    anchors.margins: 6
                                                                    height: 20
                                                                    implicitWidth: wpBadgeLbl.implicitWidth + 14
                                                                    radius: 10
                                                                    clip: true
                                                                    color: wpCard.isActive ? Theme.accent : Qt.rgba(Theme.pillBg.r, Theme.pillBg.g, Theme.pillBg.b, 0.78)
                                                                    border.width: wpCard.isActive ? 0 : 1
                                                                    border.color: wpMouse.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.55) : Theme.borderSubtle
                                                                    opacity: wpCard.isActive ? 1.0 : (wpMouse.containsMouse ? 1.0 : 0.82)

                                                                    Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                                                    Behavior on border.color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                                                    Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                                                                    Text {
                                                                        id: wpBadgeLbl
                                                                        anchors.centerIn: parent
                                                                        text: wpCard.isActive ? "Active" : "Apply"
                                                                        color: wpCard.isActive ? Theme.accentFg : Theme.text
                                                                        font.family: Theme.fontMono
                                                                        font.pixelSize: 10
                                                                        font.weight: Font.DemiBold
                                                                    }
                                                                }
                                                            }

                                                            ColumnLayout {
                                                                Layout.fillWidth: true
                                                                Layout.minimumWidth: 0
                                                                spacing: 2
                                                                Text {
                                                                    Layout.fillWidth: true
                                                                    Layout.minimumWidth: 0
                                                                    text: wpCard.modelData.split("/").pop()
                                                                    color: Theme.text
                                                                    font.family: Theme.fontSans
                                                                    font.pixelSize: 12
                                                                    font.weight: Font.DemiBold
                                                                    elide: Text.ElideRight
                                                                }
                                                                Text {
                                                                    Layout.fillWidth: true
                                                                    Layout.minimumWidth: 0
                                                                    text: wpCard.modelData.replace("file://", "")
                                                                    color: Theme.textSub
                                                                    font.family: Theme.fontMono
                                                                    font.pixelSize: 10
                                                                    elide: Text.ElideMiddle
                                                                }
                                                            }
                                                        }

                                                        MouseArea {
                                                            id: wpMouse
                                                            anchors.fill: parent
                                                            hoverEnabled: true
                                                            cursorShape: Qt.ArrowCursor
                                                            onClicked: {
                                                                bgLayer.selectWallpaper(wpCard.modelData);
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // ==================== TAB 3: EFFECTS ====================
                                    ColumnLayout {
                                        id: appEffectsTab
                                        anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                                        spacing: Theme.sectionSpacing
                                        opacity: root.appearanceTab === "effects" ? 1.0 : 0.0
                                        visible: opacity > 0.01
                                        Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }

                                        // Tier 2: Live Window Decoration Preview
                                        UI.SettingGroup {
                                            Item {
                                                Layout.fillWidth: true
                                                implicitHeight: effPreviewCol.implicitHeight + 24

                                                ColumnLayout {
                                                    id: effPreviewCol
                                                    anchors.fill: parent
                                                    anchors.margins: 12
                                                    spacing: 10

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 8
                                                        SvgIcon { sourceName: "layers"; iconSize: 14; color: Theme.textSub }
                                                        ColumnLayout {
                                                            Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 1
                                                            Text {
                                                                Layout.fillWidth: true; Layout.minimumWidth: 0
                                                                text: "Window Decoration Preview"
                                                                color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.DemiBold
                                                                elide: Text.ElideRight
                                                            }
                                                            Text {
                                                                Layout.fillWidth: true; Layout.minimumWidth: 0
                                                                text: "ROUNDING " + CompositorService.cornerRounding + "px • SHADOW " + (!Theme.reduceMotion && CompositorService.shadowEnabled ? "ON" : "OFF") + " • BLUR " + (!Theme.reduceMotion && CompositorService.blurEnabled ? (CompositorService.blurSize + "px") : "OFF") + " • STIFF " + CompositorService.springStiffness
                                                                color: Theme.textSub; font.family: Theme.fontMono; font.pixelSize: 10
                                                                elide: Text.ElideRight
                                                            }
                                                        }
                                                        Rectangle {
                                                            height: 22; radius: 11; clip: true
                                                            width: effStateLbl.implicitWidth + 16
                                                            color: !Theme.reduceMotion ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.16) : Theme.surfaceRaised
                                                            border.width: 1
                                                            border.color: !Theme.reduceMotion ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45) : Theme.borderSubtle
                                                            Text {
                                                                id: effStateLbl
                                                                anchors.centerIn: parent
                                                                text: Theme.reduceMotion ? "REDUCED" : "ACTIVE"
                                                                color: !Theme.reduceMotion ? Theme.accent : Theme.textMuted
                                                                font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.DemiBold
                                                            }
                                                        }
                                                    }

                                                    Rectangle {
                                                        Layout.fillWidth: true
                                                        height: 156
                                                        radius: 10
                                                        clip: true
                                                        color: Theme.surfaceBg
                                                        border.width: 1
                                                        border.color: Theme.borderSubtle

                                                        Canvas {
                                                            anchors.fill: parent
                                                            onPaint: {
                                                                const ctx = getContext("2d");
                                                                ctx.clearRect(0, 0, width, height);
                                                                ctx.strokeStyle = Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.04);
                                                                ctx.lineWidth = 1;
                                                                for (let x = 24; x < width; x += 24) {
                                                                    ctx.beginPath(); ctx.moveTo(x, 0); ctx.lineTo(x, height); ctx.stroke();
                                                                }
                                                                for (let y = 24; y < height; y += 24) {
                                                                    ctx.beginPath(); ctx.moveTo(0, y); ctx.lineTo(width, y); ctx.stroke();
                                                                }
                                                            }
                                                        }

                                                        Rectangle {
                                                            anchors.centerIn: parent
                                                            width: 280; height: 108
                                                            radius: Math.max(0, Math.min(24, Theme.reduceMotion ? 10 : CompositorService.cornerRounding))
                                                            clip: true
                                                            color: Theme.pillBg
                                                            opacity: Theme.reduceMotion ? 1.0 : CompositorService.inactiveOpacity
                                                            border.width: 1.5
                                                            border.color: Theme.borderSubtle
                                                            Behavior on radius { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                                                            ColumnLayout {
                                                                anchors.fill: parent; anchors.margins: 12; spacing: 6
                                                                RowLayout {
                                                                    Layout.fillWidth: true
                                                                    Text { Layout.fillWidth: true; Layout.minimumWidth: 0; text: "Sample Window"; color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 11; font.weight: Font.DemiBold; elide: Text.ElideRight }
                                                                    Text { text: "r: " + (Theme.reduceMotion ? 10 : CompositorService.cornerRounding) + "px"; color: Theme.textMuted; font.family: Theme.fontMono; font.pixelSize: 10 }
                                                                }
                                                                Item { Layout.fillHeight: true }
                                                                Text {
                                                                    Layout.alignment: Qt.AlignHCenter
                                                                    text: (!Theme.reduceMotion && CompositorService.blurEnabled) ? ("Kawase Blur " + CompositorService.blurSize + "px • " + CompositorService.blurPasses + "p") : "Blur Off"
                                                                    color: Theme.textSub; font.family: Theme.fontMono; font.pixelSize: 10
                                                                }
                                                                Item { Layout.fillHeight: true }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        WallpaperLockBanner {
                                            active: Theme.reduceMotion
                                            message: "Window decoration, shadows, Kawase blur, and spring physics are locked while Reduce motion~ is active (blur & shadows off, fast slide/fade curves)."
                                        }

                                        SectionLabel { text: "Window Decoration" }
                                        GridLayout {
                                            Layout.fillWidth: true; columns: 3; columnSpacing: 8; rowSpacing: 8
                                            enabled: !Theme.reduceMotion
                                            opacity: Theme.reduceMotion ? 0.45 : 1.0
                                            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                            PresetCard {
                                                title: "Soft Glass"
                                                subtitle: "18px • Shadows On"
                                                active: CompositorService.cornerRounding === 18 && CompositorService.shadowEnabled
                                                onTriggered: { CompositorService.setDecoration(18, true, 0.96); root.markAppearanceChanged(); }
                                            }
                                            PresetCard {
                                                title: "Crisp Modern"
                                                subtitle: "10px • Shadows On"
                                                active: CompositorService.cornerRounding === 10 && CompositorService.shadowEnabled
                                                onTriggered: { CompositorService.setDecoration(10, true, 0.98); root.markAppearanceChanged(); }
                                            }
                                            PresetCard {
                                                title: "Sharp Minimal"
                                                subtitle: "0px • No Shadows"
                                                active: CompositorService.cornerRounding === 0 && !CompositorService.shadowEnabled
                                                onTriggered: { CompositorService.setDecoration(0, false, 1.0); root.markAppearanceChanged(); }
                                            }
                                        }

                                        SectionLabel { text: "Motion & Blur" }
                                        GridLayout {
                                            Layout.fillWidth: true; columns: 3; columnSpacing: 8; rowSpacing: 8
                                            enabled: !Theme.reduceMotion
                                            opacity: Theme.reduceMotion ? 0.45 : 1.0
                                            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                            PresetCard {
                                                title: "Paithosh Spring"
                                                subtitle: "Stiffness 260 • Blur 6px"
                                                active: CompositorService.animationsEnabled && CompositorService.springStiffness === 260 && CompositorService.blurEnabled
                                                onTriggered: { CompositorService.setAnimationsEnabled(true); CompositorService.setSpringCurve(260, 23); CompositorService.setBlurConfig(true, 6, 2, 0.12); root.markAppearanceChanged(); }
                                            }
                                            PresetCard {
                                                title: "Snappy & Crisp"
                                                subtitle: "Stiffness 420 • Blur 4px"
                                                active: CompositorService.animationsEnabled && CompositorService.springStiffness === 420
                                                onTriggered: { CompositorService.setAnimationsEnabled(true); CompositorService.setSpringCurve(420, 30); CompositorService.setBlurConfig(true, 4, 1, 0.08); root.markAppearanceChanged(); }
                                            }
                                            PresetCard {
                                                title: "Zero Motion"
                                                subtitle: "Animations Off • No Blur"
                                                active: !CompositorService.animationsEnabled && !CompositorService.blurEnabled
                                                onTriggered: { CompositorService.setAnimationsEnabled(false); CompositorService.setBlurConfig(false, 4, 1, 0.0); root.markAppearanceChanged(); }
                                            }
                                        }

                                        SettingGroup {
                                            enabled: !Theme.reduceMotion
                                            opacity: Theme.reduceMotion ? 0.45 : 1.0
                                            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                            SettingRow {
                                                showDivider: false; iconName: "palette"; title: "Drop Shadows"
                                                subtitle: Theme.reduceMotion ? "Disabled by Reduce motion~" : "Render soft ambient window shadows"
                                                unsupportedReason: CompositorService.caps.visualGapsBorders ? "" : "Not supported on current compositor"
                                                CtrlSwitch { checked: !Theme.reduceMotion && CompositorService.shadowEnabled; onToggled: (v) => { CompositorService.setDecoration(CompositorService.cornerRounding, v, CompositorService.inactiveOpacity); root.markAppearanceChanged(); } }
                                            }
                                            SettingRow {
                                                iconName: "palette"; title: "Dim inactive windows"
                                                subtitle: Theme.reduceMotion ? "Disabled by Reduce motion~" : "Subtle translucency on unfocused windows"
                                                unsupportedReason: CompositorService.caps.visualGapsBorders ? "" : "Not supported on current compositor"
                                                CtrlSwitch { checked: !Theme.reduceMotion && CompositorService.inactiveOpacity < 0.99; onToggled: (v) => { CompositorService.setDecoration(CompositorService.cornerRounding, CompositorService.shadowEnabled, v ? 0.94 : 1.0); root.markAppearanceChanged(); } }
                                            }
                                            SettingRow {
                                                iconName: "palette"; title: CompositorService.compositorLabel + " Animations"
                                                subtitle: Theme.reduceMotion ? "Managed by Reduce motion~ (fast slide/fade)" : (CompositorService.animationsEnabled ? "Enabled • Spring & bezier motion active" : "Disabled • Instant window transitions")
                                                unsupportedReason: CompositorService.caps.visualAnimations ? "" : "Not supported on current compositor"
                                                CtrlSwitch { checked: Theme.reduceMotion || CompositorService.animationsEnabled; onToggled: (v) => { CompositorService.setAnimationsEnabled(v); root.markAppearanceChanged(); } }
                                            }
                                            SettingRow {
                                                iconName: "palette"; title: "Kawase Blur"
                                                subtitle: Theme.reduceMotion ? "Disabled by Reduce motion~" : (CompositorService.blurEnabled ? ("Enabled • " + CompositorService.blurSize + "px • " + CompositorService.blurPasses + " passes") : "Disabled")
                                                unsupportedReason: CompositorService.caps.visualBlur ? "" : "Not supported on current compositor"
                                                CtrlSwitch { checked: !Theme.reduceMotion && CompositorService.blurEnabled; onToggled: (v) => { CompositorService.setBlurConfig(v, CompositorService.blurSize, CompositorService.blurPasses, CompositorService.blurVibrancy); root.markAppearanceChanged(); } }
                                            }
                                        }

                                        AdvancedSection {
                                            enabled: !Theme.reduceMotion
                                            opacity: Theme.reduceMotion ? 0.45 : 1.0
                                            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                            subtitle: Theme.reduceMotion ? "Locked while Reduce motion~ is active" : "Corner rounding, shadow spread, spring physics & Kawase blur"
                                            SettingRow {
                                                showDivider: false; iconName: "palette"; title: "Corner rounding"; subtitle: "Window border radius"
                                                CtrlSlider { from: 0; to: 28; value: CompositorService.cornerRounding; unit: "px"; onMoved: (v) => { CompositorService.setDecoration(v, CompositorService.shadowEnabled, CompositorService.inactiveOpacity); root.markAppearanceChanged(); } }
                                            }
                                            SettingRow {
                                                iconName: "palette"; title: "Inactive opacity"; subtitle: "Opacity of unfocused windows"
                                                CtrlSlider { from: 60; to: 100; value: Math.round(CompositorService.inactiveOpacity * 100); unit: "%"; onMoved: (v) => { CompositorService.setDecoration(CompositorService.cornerRounding, CompositorService.shadowEnabled, v / 100.0); root.markAppearanceChanged(); } }
                                            }
                                            SettingRow {
                                                iconName: "palette"; title: "Shadow range"; subtitle: "Drop shadow spread radius"
                                                CtrlSlider { from: 0; to: 48; value: root.shadowRange; unit: "px"; onMoved: (v) => { root.shadowRange = v; Theme.shadowRange = v; root.markAppearanceChanged(); } }
                                            }
                                            SettingRow {
                                                iconName: "palette"; title: "Spring Stiffness"; subtitle: "Motion responsiveness (" + CompositorService.springStiffness + ")"
                                                unsupportedReason: CompositorService.caps.visualSpringCurve ? "" : "Hyprland only"
                                                CtrlSlider { from: 80; to: 600; value: CompositorService.springStiffness; unit: ""; enabled: CompositorService.animationsEnabled; onMoved: (v) => { CompositorService.setSpringCurve(v, CompositorService.springDamping); root.markAppearanceChanged(); } }
                                            }
                                            SettingRow {
                                                iconName: "palette"; title: "Spring Damping"; subtitle: "Settle resistance (" + CompositorService.springDamping + ")"
                                                unsupportedReason: CompositorService.caps.visualSpringCurve ? "" : "Hyprland only"
                                                CtrlSlider { from: 5; to: 60; value: CompositorService.springDamping; unit: ""; enabled: CompositorService.animationsEnabled; onMoved: (v) => { CompositorService.setSpringCurve(CompositorService.springStiffness, v); root.markAppearanceChanged(); } }
                                            }
                                            SettingRow {
                                                iconName: "palette"; title: "Blur Size"; subtitle: "Kawase blur radius in pixels"
                                                CtrlSlider { from: 1; to: 24; value: CompositorService.blurSize; unit: "px"; enabled: CompositorService.blurEnabled; onMoved: (v) => { CompositorService.setBlurConfig(CompositorService.blurEnabled, v, CompositorService.blurPasses, CompositorService.blurVibrancy); root.markAppearanceChanged(); } }
                                            }
                                            SettingRow {
                                                iconName: "palette"; title: "Blur Passes"; subtitle: "Dual-pass iterations (1–6)"
                                                CtrlSlider { from: 1; to: 6; value: CompositorService.blurPasses; unit: ""; enabled: CompositorService.blurEnabled; onMoved: (v) => { CompositorService.setBlurConfig(CompositorService.blurEnabled, CompositorService.blurSize, v, CompositorService.blurVibrancy); root.markAppearanceChanged(); } }
                                            }
                                            SettingRow {
                                                iconName: "palette"; title: "Blur Vibrancy"; subtitle: "Color boost (" + Math.round(CompositorService.blurVibrancy * 100) + "%)"
                                                CtrlSlider { from: 0; to: 100; value: Math.round(CompositorService.blurVibrancy * 100); unit: "%"; enabled: CompositorService.blurEnabled; onMoved: (v) => { CompositorService.setBlurConfig(CompositorService.blurEnabled, CompositorService.blurSize, CompositorService.blurPasses, v / 100.0); root.markAppearanceChanged(); } }
                                            }
                                        }
                                    }

                                    // ==================== TAB 4: CURSOR ====================
                                    ColumnLayout {
                                        id: cursorPageCol
                                        anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                                        spacing: 12
                                        opacity: root.appearanceTab === "cursor" ? 1.0 : 0.0
                                        visible: opacity > 0.01
                                        Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }

                                        function hueToHex(h) {
                                            const c = Qt.hsva(Math.max(0, Math.min(1, h)), 0.78, 0.96, 1.0);
                                            const ch = (v) => {
                                                const hx = Math.max(0, Math.min(255, Math.round(v * 255))).toString(16);
                                                return hx.length === 1 ? ("0" + hx) : hx;
                                            };
                                            return "#" + ch(c.r) + ch(c.g) + ch(c.b);
                                        }

                                        function hexHue(hex) {
                                            const c = Qt.color(CursorService.normalizeHex(hex));
                                            return c.hslHue >= 0 ? c.hslHue : 0.0;
                                        }

                                        // Missing mandatory dependency banner
                                        Rectangle {
                                            visible: !CursorService.depsReady || CursorService.lastError !== ""
                                            Layout.fillWidth: true
                                            implicitHeight: depWarnRow.implicitHeight + 20
                                            radius: 12
                                            clip: true
                                            color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.14)
                                            border.width: 1
                                            border.color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.42)

                                            RowLayout {
                                                id: depWarnRow
                                                anchors.fill: parent
                                                anchors.margins: 12
                                                spacing: 10
                                                SvgIcon { sourceName: "alert-triangle"; iconSize: 16; color: Theme.warn }
                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    Layout.minimumWidth: 0
                                                    spacing: 2
                                                    Text {
                                                        Layout.fillWidth: true
                                                        Layout.minimumWidth: 0
                                                        text: !CursorService.depsReady ? "Required cursor packages missing" : "Cursor sync warning"
                                                        color: Theme.text
                                                        font.family: Theme.fontSans
                                                        font.pixelSize: 13
                                                        font.weight: Font.DemiBold
                                                        elide: Text.ElideRight
                                                    }
                                                    Text {
                                                        Layout.fillWidth: true
                                                        Layout.minimumWidth: 0
                                                        text: !CursorService.depsReady
                                                            ? "Install hyprcursor and Cairo/Rsvg renderer to build custom cursors."
                                                            : CursorService.lastError
                                                        color: Theme.textSub
                                                        font.family: Theme.fontSans
                                                        font.pixelSize: 11
                                                        elide: Text.ElideRight
                                                    }
                                                }
                                                CtrlBtn {
                                                    visible: !CursorService.depsReady
                                                    text: PackageService.installingDeps ? "Installing..." : "Install Required"
                                                    enabled: !PackageService.installingDeps
                                                    onClicked: PackageService.installMissingCoreDeps(() => { CursorService.checkDeps(() => CursorService.applyNow(true)); })
                                                }
                                            }
                                        }

                                        // Tier 1: 3 Closed Custom Cursor Showcase Cards
                                        SectionLabel { text: "Cursor Style (Paithosh Collection)" }
                                        GridLayout {
                                            Layout.fillWidth: true
                                            columns: 3
                                            columnSpacing: 10
                                            rowSpacing: 10

                                            Repeater {
                                                model: CursorService.styleCatalog
                                                delegate: Rectangle {
                                                    id: curCard
                                                    required property var modelData
                                                    readonly property bool isSelected: CursorService.style === modelData.id
                                                    readonly property bool spotActive: root.isSpotlightActive()
                                                    readonly property bool spotMatched: !spotActive || root.matchesSpotlight(modelData.name, modelData.subtitle, "cursor style sharp soft wedge")

                                                    Layout.fillWidth: true
                                                    implicitHeight: 172
                                                    radius: 12
                                                    clip: true
                                                    opacity: spotMatched ? 1.0 : 0.28
                                                    color: isSelected
                                                        ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
                                                        : (curMouse.containsMouse ? Theme.cardHover : Theme.cardBg)
                                                    border.width: isSelected ? 1.5 : 1
                                                    border.color: isSelected
                                                        ? Theme.accent
                                                        : (curMouse.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45) : Theme.borderSubtle)
                                                    scale: curMouse.pressed ? 0.96 : 1.0

                                                    Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                                    Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                                    Behavior on border.color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                                    Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                                    ColumnLayout {
                                                        anchors.fill: parent
                                                        anchors.margins: 10
                                                        spacing: 8

                                                        // Split Dark/Light Preview Stage (concentric radius 8)
                                                        Rectangle {
                                                            Layout.fillWidth: true
                                                            Layout.fillHeight: true
                                                            radius: 8
                                                            clip: true
                                                            color: Theme.pillBg
                                                            border.width: 1
                                                            border.color: Theme.borderSubtle

                                                            // Right light contrast surface
                                                            Rectangle {
                                                                anchors.top: parent.top
                                                                anchors.bottom: parent.bottom
                                                                anchors.right: parent.right
                                                                width: Math.round(parent.width / 2)
                                                                color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.88)
                                                            }

                                                            // Live generated cursor vector preview
                                                            Image {
                                                                anchors.centerIn: parent
                                                                width: 48
                                                                height: 48
                                                                sourceSize: Qt.size(96, 96)
                                                                source: CursorService.previewTag !== ""
                                                                    ? ("file://" + CursorService.previewDir + "/preview-" + curCard.modelData.id + "-" + CursorService.previewTag + ".svg")
                                                                    : ""
                                                                smooth: true
                                                                asynchronous: true
                                                                cache: false
                                                                scale: curMouse.containsMouse ? 1.10 : (curCard.isSelected ? 1.04 : 1.0)
                                                                Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }
                                                            }

                                                            // Earned Active badge
                                                            Rectangle {
                                                                anchors.top: parent.top
                                                                anchors.right: parent.right
                                                                anchors.margins: 6
                                                                height: 18
                                                                implicitWidth: curActiveLbl.implicitWidth + 12
                                                                radius: 9
                                                                clip: true
                                                                color: Theme.accent
                                                                opacity: curCard.isSelected ? 1.0 : 0.0
                                                                scale: curCard.isSelected ? 1.0 : 0.88
                                                                visible: opacity > 0.01
                                                                Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                                                Behavior on scale { NumberAnimation { duration: 170; easing.type: Easing.OutBack } }

                                                                Text {
                                                                    id: curActiveLbl
                                                                    anchors.centerIn: parent
                                                                    text: "Active"
                                                                    color: Theme.accentFg
                                                                    font.family: Theme.fontMono
                                                                    font.pixelSize: 10
                                                                    font.weight: Font.DemiBold
                                                                }
                                                            }
                                                        }

                                                        ColumnLayout {
                                                            Layout.fillWidth: true
                                                            Layout.minimumWidth: 0
                                                            spacing: 2
                                                            Text {
                                                                Layout.fillWidth: true
                                                                Layout.minimumWidth: 0
                                                                text: curCard.modelData.name
                                                                color: Theme.text
                                                                font.family: Theme.fontSans
                                                                font.pixelSize: 13
                                                                font.weight: Font.DemiBold
                                                                elide: Text.ElideRight
                                                            }
                                                            Text {
                                                                Layout.fillWidth: true
                                                                Layout.minimumWidth: 0
                                                                text: curCard.modelData.subtitle
                                                                color: Theme.textSub
                                                                font.family: Theme.fontSans
                                                                font.pixelSize: 11
                                                                elide: Text.ElideRight
                                                            }
                                                        }
                                                    }

                                                    MouseArea {
                                                        id: curMouse
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.ArrowCursor
                                                        onClicked: {
                                                            CursorService.setStyle(curCard.modelData.id);
                                                            root.markAppearanceChanged();
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        // Tier 2: Core Options
                                        SectionLabel { text: "Scale, Color & Motion" }
                                        SettingGroup {
                                            SettingRow {
                                                showDivider: false
                                                iconName: "maximize"
                                                title: "Cursor Size"
                                                subtitle: "Quick scale presets • Synced across Hyprland, GTK & Qt"
                                                searchKeywords: "cursor size scale px 20 24 32 40"

                                                RowLayout {
                                                    spacing: 6
                                                    Repeater {
                                                        model: [20, 24, 32, 40]
                                                        delegate: Rectangle {
                                                            id: szChip
                                                            required property int modelData
                                                            readonly property bool active: CursorService.size === modelData
                                                            implicitWidth: szLbl.implicitWidth + 16
                                                            height: 28
                                                            radius: 8
                                                            clip: true
                                                            color: active
                                                                ? Theme.accent
                                                                : (szMouse.containsMouse ? Theme.cardHover : Theme.surfaceRaised)
                                                            border.width: 1
                                                            border.color: active
                                                                ? Theme.accent
                                                                : (szMouse.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42) : Theme.borderSubtle)
                                                            scale: szMouse.pressed ? 0.94 : 1.0
                                                            Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                                            Behavior on border.color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                                            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }

                                                            Text {
                                                                id: szLbl
                                                                anchors.centerIn: parent
                                                                text: szChip.modelData + "px"
                                                                color: szChip.active ? Theme.accentFg : Theme.text
                                                                font.family: Theme.fontMono
                                                                font.pixelSize: 11
                                                                font.weight: Font.DemiBold
                                                            }

                                                            MouseArea {
                                                                id: szMouse
                                                                anchors.fill: parent
                                                                hoverEnabled: true
                                                                cursorShape: Qt.ArrowCursor
                                                                onClicked: {
                                                                    CursorService.setSize(szChip.modelData);
                                                                    root.markAppearanceChanged();
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            SettingRow {
                                                iconName: "contrast"
                                                title: "Color Mode"
                                                subtitle: "Auto screen contrast, active theme accent, or fixed color"
                                                searchKeywords: "cursor color auto contrast theme fixed"

                                                RowLayout {
                                                    spacing: 6
                                                    Repeater {
                                                        model: [
                                                            { id: "auto", label: "Auto Contrast" },
                                                            { id: "theme", label: "Theme" },
                                                            { id: "fixed", label: "Fixed" }
                                                        ]
                                                        delegate: Rectangle {
                                                            id: cmChip
                                                            required property var modelData
                                                            readonly property bool chipDisabled: modelData.id === "auto" && !CompositorService.caps.cursorAutoContrast
                                                            readonly property bool active: CursorService.colorMode === modelData.id
                                                            implicitWidth: cmLbl.implicitWidth + 18
                                                            height: 28
                                                            radius: 8
                                                            clip: true
                                                            enabled: !chipDisabled
                                                            opacity: chipDisabled ? 0.45 : 1.0
                                                            color: active
                                                                ? Theme.accent
                                                                : (cmMouse.containsMouse ? Theme.cardHover : Theme.surfaceRaised)
                                                            border.width: 1
                                                            border.color: active
                                                                ? Theme.accent
                                                                : (cmMouse.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42) : Theme.borderSubtle)
                                                            scale: cmMouse.pressed ? 0.94 : 1.0
                                                            Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                                            Behavior on border.color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                                            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }

                                                            Text {
                                                                id: cmLbl
                                                                anchors.centerIn: parent
                                                                text: cmChip.modelData.label
                                                                color: cmChip.active ? Theme.accentFg : Theme.text
                                                                font.family: Theme.fontSans
                                                                font.pixelSize: 11
                                                                font.weight: Font.DemiBold
                                                            }

                                                            MouseArea {
                                                                id: cmMouse
                                                                anchors.fill: parent
                                                                hoverEnabled: true
                                                                cursorShape: Qt.ArrowCursor
                                                                onClicked: {
                                                                    CursorService.setColorMode(cmChip.modelData.id);
                                                                    root.markAppearanceChanged();
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            // Animated Color Mode Detail Drawer (zero 0ms snap, strict clip)
                                            Item {
                                                id: colorDrawer
                                                Layout.fillWidth: true
                                                implicitHeight: {
                                                    if (CursorService.colorMode === "fixed") return fixedDetailCol.implicitHeight + 24;
                                                    if (CursorService.colorMode === "theme") return themeDetailRow.implicitHeight + 20;
                                                    return autoDetailRow.implicitHeight + 20;
                                                }
                                                clip: true
                                                Behavior on implicitHeight { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }

                                                Rectangle {
                                                    anchors.top: parent.top
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    height: 1
                                                    color: Theme.borderSubtle
                                                }

                                                // Auto Contrast Detail
                                                RowLayout {
                                                    id: autoDetailRow
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.top: parent.top
                                                    anchors.margins: 14
                                                    anchors.topMargin: 10
                                                    spacing: 10
                                                    opacity: CursorService.colorMode === "auto" ? 1.0 : 0.0
                                                    visible: opacity > 0.01
                                                    Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                                                    Text {
                                                        Layout.fillWidth: true
                                                        Layout.minimumWidth: 0
                                                        text: "Samples luminance under the cursor to flip dark/light ink smoothly."
                                                        color: Theme.textSub
                                                        font.family: Theme.fontSans
                                                        font.pixelSize: 11
                                                        elide: Text.ElideRight
                                                    }
                                                    Rectangle {
                                                        height: 24
                                                        implicitWidth: autoToneLbl.implicitWidth + 16
                                                        radius: 8
                                                        clip: true
                                                        color: Theme.surfaceRaised
                                                        border.width: 1
                                                        border.color: Theme.borderSubtle
                                                        Text {
                                                            id: autoToneLbl
                                                            anchors.centerIn: parent
                                                            text: CursorService.activeContrastTone === "dark" ? "Screen Light → Dark Ink" : "Screen Dark → Light Ink"
                                                            color: Theme.text
                                                            font.family: Theme.fontMono
                                                            font.pixelSize: 10
                                                        }
                                                    }
                                                }

                                                // Follow Theme Detail
                                                RowLayout {
                                                    id: themeDetailRow
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.top: parent.top
                                                    anchors.margins: 14
                                                    anchors.topMargin: 10
                                                    spacing: 10
                                                    opacity: CursorService.colorMode === "theme" ? 1.0 : 0.0
                                                    visible: opacity > 0.01
                                                    Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                                                    Rectangle {
                                                        width: 22
                                                        height: 22
                                                        radius: 11
                                                        color: Theme.accent
                                                        border.width: 2
                                                        border.color: Theme.accentFg
                                                    }
                                                    Text {
                                                        Layout.fillWidth: true
                                                        Layout.minimumWidth: 0
                                                        text: "Synced to " + Theme.activePreset + " accent • Contrasting outline computed automatically"
                                                        color: Theme.textSub
                                                        font.family: Theme.fontSans
                                                        font.pixelSize: 11
                                                        elide: Text.ElideRight
                                                    }
                                                    Text {
                                                        text: String(Theme.accent).toLowerCase()
                                                        color: Theme.text
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: 11
                                                    }
                                                }

                                                // Fixed Color Detail
                                                ColumnLayout {
                                                    id: fixedDetailCol
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.top: parent.top
                                                    anchors.margins: 14
                                                    anchors.topMargin: 12
                                                    spacing: 10
                                                    opacity: CursorService.colorMode === "fixed" ? 1.0 : 0.0
                                                    visible: opacity > 0.01
                                                    Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 8

                                                        Repeater {
                                                            model: CursorService.fixedSwatches
                                                            delegate: Rectangle {
                                                                id: swDot
                                                                required property string modelData
                                                                readonly property bool active: CursorService.fixedColor.toLowerCase() === modelData.toLowerCase()
                                                                width: 24
                                                                height: 24
                                                                radius: 12
                                                                color: modelData
                                                                border.width: active ? 2 : 1
                                                                border.color: active ? Theme.accent : Theme.borderSubtle
                                                                scale: swDotMouse.pressed ? 0.90 : (swDotMouse.containsMouse ? 1.08 : 1.0)
                                                                Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }

                                                                MouseArea {
                                                                    id: swDotMouse
                                                                    anchors.fill: parent
                                                                    hoverEnabled: true
                                                                    cursorShape: Qt.ArrowCursor
                                                                    onClicked: {
                                                                        CursorService.setFixedColor(swDot.modelData);
                                                                        root.markAppearanceChanged();
                                                                    }
                                                                }
                                                            }
                                                        }

                                                        HueSlider {
                                                            Layout.fillWidth: true
                                                            value: cursorPageCol.hexHue(CursorService.fixedColor)
                                                            onMoved: {
                                                                CursorService.setFixedColor(cursorPageCol.hueToHex(value));
                                                                root.markAppearanceChanged();
                                                            }
                                                        }

                                                        Rectangle {
                                                            height: 24
                                                            implicitWidth: hexLbl.implicitWidth + 14
                                                            radius: 6
                                                            color: Theme.surfaceRaised
                                                            border.width: 1
                                                            border.color: Theme.borderSubtle
                                                            Text {
                                                                id: hexLbl
                                                                anchors.centerIn: parent
                                                                text: CursorService.fixedColor
                                                                color: Theme.text
                                                                font.family: Theme.fontMono
                                                                font.pixelSize: 10
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            SettingRow {
                                                iconName: "sparkles"
                                                title: "Motion Blur Cursor"
                                                unsupportedReason: CompositorService.caps.cursorMotionBlur ? "" : "Hyprland only"
                                                subtitle: Theme.reduceMotion
                                                    ? "Disabled by Reduce motion~"
                                                    : (CursorService.motionBlur
                                                        ? ("32-tap GPU shutter blur • Synced to " + Math.round(CursorService.cursorRefreshHz) + " Hz display")
                                                        : "Continuous directional GPU blur synced to display refresh rate")
                                                searchKeywords: "cursor motion blur experimental trail refresh rate hz"
                                                enabled: !Theme.reduceMotion
                                                opacity: Theme.reduceMotion ? 0.45 : 1.0

                                                RowLayout {
                                                    spacing: 10
                                                    Rectangle {
                                                        height: 20
                                                        implicitWidth: expLbl.implicitWidth + 12
                                                        radius: 6
                                                        clip: true
                                                        color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.14)
                                                        border.width: 1
                                                        border.color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.42)
                                                        Text {
                                                            id: expLbl
                                                            anchors.centerIn: parent
                                                            text: "Experimental"
                                                            color: Theme.warn
                                                            font.family: Theme.fontMono
                                                            font.pixelSize: 10
                                                            font.weight: Font.DemiBold
                                                        }
                                                    }
                                                    CtrlSwitch {
                                                        checked: !Theme.reduceMotion && CursorService.motionBlur
                                                        enabled: !Theme.reduceMotion
                                                        onToggled: (v) => {
                                                            CursorService.setMotionBlur(v);
                                                            root.markAppearanceChanged();
                                                        }
                                                    }
                                                }
                                            }

                                            Item {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: (!Theme.reduceMotion && CursorService.motionBlur) ? blurThreshRow.implicitHeight : 0
                                                clip: true
                                                visible: Layout.preferredHeight > 0.5
                                                Behavior on Layout.preferredHeight { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                                                SettingRow {
                                                    id: blurThreshRow
                                                    width: parent.width
                                                    iconName: "zap"
                                                    title: "Activation Speed"
                                                    subtitle: CursorService.motionBlurThreshold <= 0
                                                        ? "Always active • Blurs even during slow pointer movement"
                                                        : ("No shadow on slow moves • Triggers above " + CursorService.motionBlurThreshold + " px/s")
                                                    searchKeywords: "cursor motion blur activation speed threshold acceleration trigger"
                                                    opacity: (!Theme.reduceMotion && CursorService.motionBlur) ? 1.0 : 0.0
                                                    Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

                                                    CtrlSlider {
                                                        from: 0; to: 2400; stepSize: 100; value: CursorService.motionBlurThreshold; unit: "px/s"
                                                        enabled: !Theme.reduceMotion && CursorService.motionBlur
                                                        onMoved: (v) => {
                                                            CursorService.setMotionBlurThreshold(v);
                                                        }
                                                    }
                                                }
                                            }

                                            SettingRow {
                                                iconName: "layers"
                                                title: "Hyprcursor, GTK & Qt Sync"
                                                subtitle: CursorService.applying
                                                    ? "Building dual-format Hyprcursor & XCursor assets..."
                                                    : (CursorService.activeThemeId !== ""
                                                        ? ("Active: " + CursorService.activeThemeId + " • GTK3/4 + Qt5/6")
                                                        : "Syncs Hyprcursor, XCursor, gsettings & KDE/Qt")
                                                searchKeywords: "cursor sync gtk qt hyprcursor xcursor"

                                                CtrlBtn {
                                                    text: CursorService.applying ? "Syncing..." : "Re-sync"
                                                    ghost: true
                                                    enabled: !CursorService.applying && CursorService.depsReady
                                                    onClicked: CursorService.applyNow(true)
                                                }
                                            }
                                        }

                                        // Tier 3: Collapsed Advanced Section
                                        AdvancedSection {
                                            expanded: false
                                            subtitle: "Fine cursor size (16–64px), motion blur strength & reset"
                                            SettingRow {
                                                showDivider: false
                                                iconName: "maximize"
                                                title: "Fine Cursor Size"
                                                subtitle: "Exact logical pixel height across all toolkits"
                                                searchKeywords: "cursor size slider fine px"
                                                CtrlSlider {
                                                    from: 16; to: 64; stepSize: 1; value: CursorService.size; unit: "px"
                                                    onMoved: (v) => {
                                                        CursorService.setSize(v);
                                                        root.markAppearanceChanged();
                                                    }
                                                }
                                            }
                                            SettingRow {
                                                iconName: "sparkles"
                                                title: "Motion Blur Intensity"
                                                subtitle: Theme.reduceMotion ? "Disabled by Reduce motion~" : "Trail opacity & velocity stretch"
                                                searchKeywords: "cursor motion blur intensity strength"
                                                enabled: !Theme.reduceMotion
                                                opacity: Theme.reduceMotion ? 0.45 : 1.0
                                                CtrlSlider {
                                                    from: 30; to: 100; stepSize: 5; value: Math.round(CursorService.motionBlurStrength * 100); unit: "%"
                                                    enabled: !Theme.reduceMotion && CursorService.motionBlur
                                                    onMoved: (v) => {
                                                        CursorService.setMotionBlurStrength(v / 100.0);
                                                    }
                                                }
                                            }
                                            SettingRow {
                                                iconName: "refresh"
                                                title: "Reset Cursor Defaults"
                                                subtitle: "Classic Sharp • 24px • Auto Contrast • Motion Blur Off"
                                                searchKeywords: "cursor reset default"
                                                CtrlBtn {
                                                    text: "Reset"
                                                    ghost: true
                                                    onClicked: {
                                                        CursorService.resetDefaults();
                                                        root.markAppearanceChanged();
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // ==================== 12. LAYOUT ====================
                        Loader {
                            Layout.fillWidth: true
                            Layout.preferredHeight: item ? item.implicitHeight : 0
                            visible: root.currentPage === "layout"
                            active: root.currentPage === "layout"
                            sourceComponent: ColumnLayout {
                            spacing: 12

                            SectionLabel { text: "Window Layout" }
                            GridLayout {
                                Layout.fillWidth: true; columns: 2; columnSpacing: 10; rowSpacing: 10
                                Repeater {
                                    model: [
                                        { id: "tiling", name: "Tiling", desc: "New windows tile automatically and split available space" },
                                        { id: "floating", name: "Floating", desc: "New windows open floating and centered at their default size" }
                                    ]
                                    delegate: UI.LargeButton {
                                        required property var modelData
                                        readonly property bool selected: CompositorService.layoutName === modelData.id
                                        title: modelData.name
                                        subtitle: modelData.desc
                                        cardHeight: 98
                                        wrapSubtitle: true
                                        active: selected
                                        onClicked: CompositorService.setLayout(modelData.id)

                                        Rectangle {
                                            width: 64; height: 44; radius: 6; color: Theme.surfaceRaised; clip: true
                                            border.width: 1; border.color: selected ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.35) : Theme.borderSubtle

                                            Item {
                                                anchors.fill: parent
                                                visible: modelData.id === "tiling"
                                                Rectangle { x: 4; y: 4; width: 26; height: 36; radius: 3; color: Theme.accent; opacity: selected ? 0.95 : 0.78 }
                                                Rectangle { x: 33; y: 4; width: 27; height: 17; radius: 3; color: Theme.textSub; opacity: 0.65 }
                                                Rectangle { x: 33; y: 24; width: 12; height: 16; radius: 2; color: Theme.textSub; opacity: 0.48 }
                                                Rectangle { x: 48; y: 24; width: 12; height: 7; radius: 2; color: Theme.textSub; opacity: 0.34 }
                                                Rectangle { x: 48; y: 33; width: 12; height: 7; radius: 2; color: Theme.textSub; opacity: 0.22 }
                                            }

                                            Item {
                                                anchors.fill: parent
                                                visible: modelData.id === "floating"
                                                Rectangle { x: 6; y: 5; width: 32; height: 22; radius: 3; color: Theme.textSub; opacity: 0.36 }
                                                Rectangle {
                                                    x: 22; y: 15; width: 36; height: 24; radius: 3
                                                    color: Theme.accent; opacity: selected ? 0.95 : 0.78
                                                    border.width: 1.5; border.color: Theme.surfaceRaised
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: layoutNoteRow.implicitHeight + 20
                                radius: Theme.radiusCard
                                color: Theme.cardBg
                                border.width: 1
                                border.color: Theme.borderSubtle
                                clip: true

                                RowLayout {
                                    id: layoutNoteRow
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    spacing: 10

                                    SvgIcon {
                                        sourceName: "info"
                                        iconSize: 15
                                        color: Theme.textSub
                                        Layout.alignment: Qt.AlignTop
                                        Layout.topMargin: 2
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        wrapMode: Text.WordWrap
                                        color: Theme.textSub
                                        font.family: Theme.fontSans
                                        font.pixelSize: 12
                                        lineHeight: 1.35
                                        text: "Controls how newly opened windows appear. Existing windows keep their current tiled or floating state, so you can switch freely at any time — or toggle quickly via .layout in Command Palette."
                                    }
                                }
                            }

                            SectionLabel { text: "Gaps & Borders" }
                            GridLayout {
                                Layout.fillWidth: true; columns: 3; columnSpacing: 8; rowSpacing: 8
                                PresetCard {
                                    title: "Compact"
                                    subtitle: "In 3px • Out 6px • 1px"
                                    active: CompositorService.gapsIn === 3 && CompositorService.gapsOut === 6
                                    onTriggered: { CompositorService.setGapsAndBorder(3, 6, 1); root.markAppearanceChanged(); }
                                }
                                PresetCard {
                                    title: "Balanced"
                                    subtitle: "In 6px • Out 12px • 1px"
                                    active: CompositorService.gapsIn === 6 && CompositorService.gapsOut === 12
                                    onTriggered: { CompositorService.setGapsAndBorder(6, 12, 1); root.markAppearanceChanged(); }
                                }
                                PresetCard {
                                    title: "Spacious"
                                    subtitle: "In 12px • Out 24px • 2px"
                                    active: CompositorService.gapsIn === 12 && CompositorService.gapsOut === 24
                                    onTriggered: { CompositorService.setGapsAndBorder(12, 24, 2); root.markAppearanceChanged(); }
                                }
                            }

                            SettingGroup {
                                SettingRow {
                                    showDivider: false; iconName: "square-rounded"; title: "Active Border Highlight"; subtitle: "Show crisp outline on focused window"
                                    CtrlSwitch {
                                        checked: root.shellState ? root.shellState.activeBorderHighlight : root.activeBorderHighlight
                                        onToggled: (v) => {
                                            root.activeBorderHighlight = v;
                                            if (root.shellState) root.shellState.activeBorderHighlight = v;
                                            root.markAppearanceChanged();
                                        }
                                    }
                                }
                            }

                            AdvancedSection {
                                subtitle: "Raw inner/outer pixel gaps & border thickness"
                                SettingRow {
                                    showDivider: false; iconName: "grid-gap"; title: "Inner gaps"; subtitle: "Space between tiled windows"
                                    CtrlSlider { from: 0; to: 32; value: CompositorService.gapsIn; unit: "px"; onMoved: (v) => { CompositorService.setGapsAndBorder(v, CompositorService.gapsOut, CompositorService.borderSize); root.markAppearanceChanged(); } }
                                }
                                SettingRow {
                                    iconName: "grid-gap"; title: "Outer gaps"; subtitle: "Margin around screen edges"
                                    CtrlSlider { from: 0; to: 48; value: CompositorService.gapsOut; unit: "px"; onMoved: (v) => { CompositorService.setGapsAndBorder(CompositorService.gapsIn, v, CompositorService.borderSize); root.markAppearanceChanged(); } }
                                }
                                SettingRow {
                                    iconName: "square-rounded"; title: "Border thickness"; subtitle: "Window stroke width"
                                    CtrlSlider { from: 0; to: 6; value: CompositorService.borderSize; unit: "px"; onMoved: (v) => { CompositorService.setGapsAndBorder(CompositorService.gapsIn, CompositorService.gapsOut, v); root.markAppearanceChanged(); } }
                                }
                            }

                            SectionLabel { text: "Dynamic Island Bar" }
                            GridLayout {
                                Layout.fillWidth: true; columns: 3; columnSpacing: 8; rowSpacing: 8
                                PresetCard {
                                    title: "Floating Pill"
                                    subtitle: "27px radius • 12px offset"
                                    active: (root.shellState ? root.shellState.islandCornerRadius : root.islandCornerRadius) === "27px (Default)" && (root.shellState ? root.shellState.topEdgeOffset : root.topEdgeOffset)
                                    onTriggered: {
                                        root.islandCornerRadius = "27px (Default)";
                                        root.topEdgeOffset = true;
                                        if (root.shellState) {
                                            root.shellState.islandCornerRadius = "27px (Default)";
                                            root.shellState.topEdgeOffset = true;
                                        }
                                    }
                                }
                                PresetCard {
                                    title: "Compact Bar"
                                    subtitle: "12px radius • Flush top"
                                    active: (root.shellState ? root.shellState.islandCornerRadius : root.islandCornerRadius) === "12px" && !(root.shellState ? root.shellState.topEdgeOffset : root.topEdgeOffset)
                                    onTriggered: {
                                        root.islandCornerRadius = "12px";
                                        root.topEdgeOffset = false;
                                        if (root.shellState) {
                                            root.shellState.islandCornerRadius = "12px";
                                            root.shellState.topEdgeOffset = false;
                                        }
                                    }
                                }
                                PresetCard {
                                    title: "Stealth Auto"
                                    subtitle: "18px • Auto-hide active"
                                    active: (root.shellState ? root.shellState.islandCornerRadius : root.islandCornerRadius) === "18px" && (root.shellState ? root.shellState.autoHideOnOverlap : false)
                                    onTriggered: {
                                        root.islandCornerRadius = "18px";
                                        root.hideBarFullscreen = true;
                                        root.islandAutoHide = true;
                                        if (root.shellState) {
                                            root.shellState.islandCornerRadius = "18px";
                                            root.shellState.hideBarFullscreen = true;
                                            root.shellState.autoHideOnOverlap = true;
                                            root.shellState.dodgeCursor = false;
                                        }
                                    }
                                }
                            }

                            SettingGroup {
                                SettingRow {
                                    iconName: "move-vertical"
                                    title: "Status bar position"
                                    subtitle: "Place Dynamic Island at the top or bottom edge of the screen"
                                    CtrlSelect {
                                        options: ["Top", "Bottom"]
                                        currentText: (root.shellState ? root.shellState.barPosition : root.barPosition) === "bottom" ? "Bottom" : "Top"
                                        onSelected: (v) => {
                                            const pos = (v === "Bottom") ? "bottom" : "top";
                                            root.barPosition = pos;
                                            if (root.shellState) root.shellState.barPosition = pos;
                                            root.markAppearanceChanged();
                                        }
                                    }
                                }
                                SettingRow {
                                    showDivider: false
                                    iconName: "maximize"
                                    title: "Behavior"
                                    subtitle: "Control when Dynamic Island hides on cursor hover (hold Super to interact), fullscreen, or overlap"
                                    CtrlSelect {
                                        options: CompositorService.caps.dodgeCursor
                                            ? ["Always Show", "Dodge Cursor", "Hide in Fullscreen", "Auto-Hide (Overlap)"]
                                            : ["Always Show", "Hide in Fullscreen"]
                                        currentText: {
                                            if (root.shellState) {
                                                if (root.shellState.dodgeCursor) return "Dodge Cursor";
                                                if (root.shellState.autoHideOnOverlap) return "Auto-Hide (Overlap)";
                                                if (root.shellState.hideBarFullscreen) return "Hide in Fullscreen";
                                                return "Always Show";
                                            }
                                            return root.hideBarFullscreen ? "Hide in Fullscreen" : "Always Show";
                                        }
                                        onSelected: (v) => {
                                            if (v === "Always Show") {
                                                root.hideBarFullscreen = false;
                                                root.islandAutoHide = false;
                                                if (root.shellState) {
                                                    root.shellState.hideBarFullscreen = false;
                                                    root.shellState.autoHideOnOverlap = false;
                                                    root.shellState.dodgeCursor = false;
                                                }
                                            } else if (v === "Dodge Cursor") {
                                                root.hideBarFullscreen = false;
                                                root.islandAutoHide = false;
                                                if (root.shellState) {
                                                    root.shellState.hideBarFullscreen = false;
                                                    root.shellState.autoHideOnOverlap = false;
                                                    root.shellState.dodgeCursor = true;
                                                }
                                            } else if (v === "Hide in Fullscreen") {
                                                root.hideBarFullscreen = true;
                                                root.islandAutoHide = true;
                                                if (root.shellState) {
                                                    root.shellState.hideBarFullscreen = true;
                                                    root.shellState.autoHideOnOverlap = false;
                                                    root.shellState.dodgeCursor = false;
                                                }
                                            } else {
                                                root.hideBarFullscreen = true;
                                                root.islandAutoHide = true;
                                                if (root.shellState) {
                                                    root.shellState.hideBarFullscreen = true;
                                                    root.shellState.autoHideOnOverlap = true;
                                                    root.shellState.dodgeCursor = false;
                                                }
                                            }
                                            root.markAppearanceChanged();
                                        }
                                    }
                                }
                                Item {
                                    id: reserveSpaceWrap
                                    readonly property bool shown: root.shellState ? (!root.shellState.dodgeCursor && !root.shellState.autoHideOnOverlap) : true
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: shown ? reserveSpaceRow.implicitHeight : 0
                                    clip: true
                                    opacity: shown ? 1.0 : 0.0
                                    visible: shown || height > 0.5
                                    Behavior on Layout.preferredHeight { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                                    Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                    SettingRow {
                                        id: reserveSpaceRow
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        iconName: "layout"
                                        title: "I don't want to hide my window"
                                        subtitle: "Push tiled windows away from the screen edge so they never overlap Dynamic Island"
                                        CtrlSwitch {
                                            checked: root.shellState ? root.shellState.reserveIslandSpace : false
                                            onToggled: (v) => {
                                                if (root.shellState) root.shellState.reserveIslandSpace = v;
                                                root.markAppearanceChanged();
                                            }
                                        }
                                    }
                                }
                            }

                            AdvancedSection {
                                subtitle: "Corner radius & screen edge offset"
                                SettingRow {
                                    showDivider: false; iconName: "square-rounded"; title: "Status bar corner radius"; subtitle: "Roundness of Dynamic Island pills"
                                    CtrlSelect {
                                        options: ["12px", "18px", "27px (Default)"]
                                        currentText: root.shellState ? root.shellState.islandCornerRadius : root.islandCornerRadius
                                        onSelected: (v) => {
                                            root.islandCornerRadius = v;
                                            if (root.shellState) root.shellState.islandCornerRadius = v;
                                            root.markAppearanceChanged();
                                        }
                                    }
                                }
                                SettingRow {
                                    iconName: "move-vertical"; title: "Screen edge offset"; subtitle: "12px at rest, 16px on hover / Dashboard"
                                    CtrlSwitch {
                                        checked: root.shellState ? root.shellState.topEdgeOffset : root.topEdgeOffset
                                        onToggled: (v) => {
                                            root.topEdgeOffset = v;
                                            if (root.shellState) root.shellState.topEdgeOffset = v;
                                            root.markAppearanceChanged();
                                        }
                                    }
                                }
                            }
                        }
                        }

                        // ==================== KEYBINDS ====================
                        Loader {
                            id: keybindPageLoader
                            Layout.fillWidth: true
                            Layout.preferredHeight: item ? item.implicitHeight : 0
                            visible: root.currentPage === "keybind"
                            active: root.currentPage === "keybind"
                            function ensureSource() {
                                if (active && source.toString() === "") setSource("KeybindSettingsPage.qml");
                            }
                            Component.onCompleted: ensureSource()
                            onActiveChanged: ensureSource()
                        }
                        Connections {
                            target: keybindPageLoader.item
                            function onEditRequested(bindObj, comboIdx, defaultTab) {
                                keybindEditorLoader.openEditor(bindObj, comboIdx, defaultTab);
                            }
                        }

                        // ==================== 12b. LOCK SCREEN ====================
                        Loader {
                            Layout.fillWidth: true
                            Layout.preferredHeight: item ? item.implicitHeight : 0
                            visible: root.currentPage === "lockscreen"
                            active: root.currentPage === "lockscreen"
                            sourceComponent: ColumnLayout {
                                id: lockScreenPage
                                spacing: 14

                                readonly property string effectLabel: {
                                    if (LockService.effectPreset === "snow") return "Snowfall";
                                    if (LockService.effectPreset === "rain") return "Rain";
                                    if (LockService.effectPreset === "wind") return "Wind Breeze";
                                    return "None";
                                }
                                readonly property string soundLabel: {
                                    if (LockService.silentMode || LockService.ambientSound === "none") return "Silent";
                                    if (LockService.ambientSound === "wind") return "Gentle Wind";
                                    if (LockService.ambientSound === "rain") return "Soft Rain";
                                    if (LockService.ambientSound === "snow") return "Winter Air";
                                    return "Silent";
                                }
                                readonly property string widgetSummary: {
                                    const parts = [];
                                    if (LockService.showNotifications) parts.push("Notifs");
                                    if (LockService.showMedia) parts.push("Media");
                                    if (LockService.showSystemAlerts) parts.push("Alerts");
                                    return parts.length > 0 ? parts.join(" + ") : "Minimal";
                                }

                                // 0. Live Lock Screen Preview Card
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: lockPreviewCol.implicitHeight + 24
                                    radius: 14
                                    color: Theme.cardBg
                                    border.width: 1
                                    border.color: Theme.borderSubtle
                                    clip: true

                                    ColumnLayout {
                                        id: lockPreviewCol
                                        anchors.fill: parent
                                        anchors.margins: 12
                                        spacing: 10

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                spacing: 2
                                                Text {
                                                    Layout.fillWidth: true
                                                    Layout.minimumWidth: 0
                                                    text: "Lock Screen Preview"
                                                    color: Theme.text
                                                    font.family: Theme.fontSans
                                                    font.pixelSize: 13
                                                    font.weight: Font.DemiBold
                                                    elide: Text.ElideRight
                                                }
                                                Text {
                                                    Layout.fillWidth: true
                                                    Layout.minimumWidth: 0
                                                    text: lockScreenPage.effectLabel + " • " + (LockService.silentMode ? "Silent Lock" : lockScreenPage.soundLabel) + " • " + lockScreenPage.widgetSummary
                                                    color: Theme.textSub
                                                    font.family: Theme.fontSans
                                                    font.pixelSize: 11
                                                    elide: Text.ElideRight
                                                }
                                            }
                                            CtrlBtn {
                                                text: SoundService.previewAmbientPlaying ? "Stop Audio" : "Preview Audio"
                                                ghost: !SoundService.previewAmbientPlaying
                                                enabled: !LockService.silentMode && LockService.ambientSound !== "none" && SoundService.enabled
                                                onClicked: SoundService.togglePreviewAmbient(LockService.ambientSound)
                                            }
                                            CtrlBtn {
                                                text: "Test Lock"
                                                ghost: true
                                                onClicked: {
                                                    SoundService.stopPreviewAmbient();
                                                    LockService.lock();
                                                }
                                            }
                                        }

                                        // Preview Canvas (Real Wallpaper + Dim Scrim + Ambient Effect + Scaled Pills + Toast)
                                        Rectangle {
                                            id: lockPreviewCanvas
                                            readonly property bool isBottomPreview: (root.shellState ? root.shellState.barPosition : root.barPosition) === "bottom"
                                            Layout.fillWidth: true
                                            height: 210
                                            radius: 10
                                            clip: true
                                            color: Theme.surfaceBg
                                            border.width: 1
                                            border.color: Theme.borderSubtle

                                            ThemeGradientFill {
                                                anchors.fill: parent
                                                cornerRadius: 10
                                                enabled: Theme.surfaceGradientEnabled
                                                color1: Theme.surfaceBg
                                                colorMid: Theme.surfaceBgMid
                                                color2: Theme.surfaceBg2
                                                angle: Theme.gradientAngle
                                            }

                                            Image {
                                                anchors.fill: parent
                                                source: (typeof bgLayer !== "undefined") ? bgLayer.currentWallpaperPreviewUrl : ""
                                                fillMode: Image.PreserveAspectCrop
                                                asynchronous: true
                                                smooth: true
                                                sourceSize.width: Theme.reduceMotion ? 360 : 960
                                                sourceSize.height: Theme.reduceMotion ? 202 : 540
                                                opacity: (!Theme.wallpapersDisabled && status === Image.Ready) ? 1.0 : 0.0
                                                visible: opacity > 0.002
                                                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                            }

                                            // Backdrop Dim Scrim
                                            Rectangle {
                                                anchors.fill: parent
                                                color: Theme.pillBg
                                                opacity: LockService.dimOpacity / 100.0
                                                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                            }

                                            // Live Ambient Visual Effect
                                            LockAmbientEffect {
                                                anchors.fill: parent
                                                effect: LockService.effectPreset
                                                intensity: LockService.effectIntensity
                                                active: root.currentPage === "lockscreen" && root.visible
                                                previewMode: true
                                            }

                                            // Scaled Orbiting Lock Pill Row
                                            Row {
                                                id: previewPillRow
                                                spacing: 0
                                                height: 30
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                y: lockPreviewCanvas.isBottomPreview ? (parent.height - height - 10) : 10
                                                Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

                                                // Main Lock Pill
                                                Rectangle {
                                                    height: 30
                                                    width: previewMainRow.implicitWidth + 22
                                                    radius: 15
                                                    color: Theme.pillBg
                                                    border.width: 1
                                                    border.color: Theme.borderSubtle
                                                    clip: true

                                                    Behavior on width { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

                                                    Row {
                                                        id: previewMainRow
                                                        anchors.centerIn: parent
                                                        spacing: 8

                                                        Text {
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            text: WeatherService.tempText
                                                            color: Theme.text
                                                            font.family: Theme.fontSans
                                                            font.pixelSize: 11
                                                            font.weight: Font.Bold
                                                        }

                                                        SvgIcon {
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            sourceName: "lock"
                                                            iconSize: 11
                                                            color: Theme.textSub
                                                        }

                                                        Item {
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            height: 18
                                                            width: LockService.showNotifications ? 16 : 0
                                                            opacity: LockService.showNotifications ? 1.0 : 0.0
                                                            clip: true
                                                            Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                                            Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                                                            SvgIcon {
                                                                anchors.centerIn: parent
                                                                sourceName: "bell"
                                                                iconSize: 11
                                                                color: Theme.text
                                                            }
                                                            Rectangle {
                                                                width: 5
                                                                height: 5
                                                                radius: 2.5
                                                                color: Theme.danger
                                                                anchors.right: parent.right
                                                                anchors.top: parent.top
                                                                anchors.topMargin: 2
                                                                anchors.rightMargin: 1
                                                            }
                                                        }

                                                        Text {
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            text: Qt.formatTime(new Date(), "hh:mm")
                                                            color: Theme.text
                                                            font.family: Theme.fontMono
                                                            font.pixelSize: 11
                                                            font.weight: Font.Medium
                                                        }
                                                    }
                                                }

                                                // Scaled Media Split Pill
                                                Item {
                                                    height: 30
                                                    clip: true
                                                    width: LockService.showMedia ? (8 + previewMediaPill.width) : 0
                                                    opacity: LockService.showMedia ? 1.0 : 0.0
                                                    visible: width > 0.5 || opacity > 0.01

                                                    Behavior on width {
                                                        NumberAnimation {
                                                            duration: LockService.showMedia ? Theme.springMs : Theme.smoothMs
                                                            easing.type: LockService.showMedia ? Easing.OutBack : Easing.OutCubic
                                                            easing.overshoot: 0.75
                                                        }
                                                    }
                                                    Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                                                    Rectangle {
                                                        id: previewMediaPill
                                                        x: LockService.showMedia ? 8 : 0
                                                        height: 30
                                                        width: Math.min(138, previewMediaRow.implicitWidth + 18)
                                                        radius: 15
                                                        color: Theme.pillBg
                                                        border.width: 1
                                                        border.color: Theme.borderSubtle
                                                        scale: LockService.showMedia ? 1.0 : 0.86
                                                        Behavior on x { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                                        Behavior on scale { NumberAnimation { duration: Theme.springMs; easing.type: Easing.OutBack; easing.overshoot: 1.1 } }

                                                        Row {
                                                            id: previewMediaRow
                                                            anchors.centerIn: parent
                                                            spacing: 6

                                                            Row {
                                                                anchors.verticalCenter: parent.verticalCenter
                                                                spacing: 1.5
                                                                height: 10
                                                                Rectangle { width: 2; height: 6; y: 2; radius: 1; color: Theme.accent }
                                                                Rectangle { width: 2; height: 10; y: 0; radius: 1; color: Theme.accent }
                                                                Rectangle { width: 2; height: 7; y: 1.5; radius: 1; color: Theme.accent }
                                                            }

                                                            Text {
                                                                anchors.verticalCenter: parent.verticalCenter
                                                                text: MediaService.active ? MediaService.trackTitle : "Lofi Beats"
                                                                color: Theme.text
                                                                font.family: Theme.fontSans
                                                                font.pixelSize: 10
                                                                font.weight: Font.Medium
                                                                elide: Text.ElideRight
                                                                width: Math.min(implicitWidth, 72)
                                                            }

                                                            SvgIcon {
                                                                anchors.verticalCenter: parent.verticalCenter
                                                                sourceName: MediaService.isPlaying ? "pause" : "play"
                                                                iconSize: 9
                                                                color: Theme.textSub
                                                            }
                                                        }
                                                    }
                                                }

                                                // Scaled System Alert Split Pill
                                                Item {
                                                    height: 30
                                                    clip: true
                                                    width: LockService.showSystemAlerts ? (8 + previewAlertPill.width) : 0
                                                    opacity: LockService.showSystemAlerts ? 1.0 : 0.0
                                                    visible: width > 0.5 || opacity > 0.01

                                                    Behavior on width {
                                                        NumberAnimation {
                                                            duration: LockService.showSystemAlerts ? Theme.springMs : Theme.smoothMs
                                                            easing.type: LockService.showSystemAlerts ? Easing.OutBack : Easing.OutCubic
                                                            easing.overshoot: 0.75
                                                        }
                                                    }
                                                    Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                                                    Rectangle {
                                                        id: previewAlertPill
                                                        readonly property color alertTint: TelemetryService.overheatAlert ? Theme.dangerText : Theme.warn
                                                        x: LockService.showSystemAlerts ? 8 : 0
                                                        height: 30
                                                        width: previewAlertRow.implicitWidth + 18
                                                        radius: 15
                                                        color: Theme.pillBg
                                                        border.width: 1
                                                        border.color: Qt.rgba(alertTint.r, alertTint.g, alertTint.b, 0.45)
                                                        scale: LockService.showSystemAlerts ? 1.0 : 0.86
                                                        Behavior on x { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                                        Behavior on scale { NumberAnimation { duration: Theme.springMs; easing.type: Easing.OutBack; easing.overshoot: 1.1 } }

                                                        Rectangle {
                                                            anchors.fill: parent
                                                            radius: 15
                                                            color: Qt.rgba(previewAlertPill.alertTint.r, previewAlertPill.alertTint.g, previewAlertPill.alertTint.b, 0.10)
                                                        }

                                                        Row {
                                                            id: previewAlertRow
                                                            anchors.centerIn: parent
                                                            spacing: 5
                                                            SvgIcon {
                                                                anchors.verticalCenter: parent.verticalCenter
                                                                sourceName: TelemetryService.overheatAlert ? "thermometer" : "battery-low"
                                                                iconSize: 11
                                                                color: previewAlertPill.alertTint
                                                            }
                                                            Text {
                                                                anchors.verticalCenter: parent.verticalCenter
                                                                text: TelemetryService.overheatAlert
                                                                    ? (TelemetryService.cpuTempC + "℃")
                                                                    : (PowerService.lowBatteryAlert ? (PowerService.batteryPct + "%") : "12%")
                                                                color: previewAlertPill.alertTint
                                                                font.family: Theme.fontMono
                                                                font.pixelSize: 10
                                                                font.weight: Font.DemiBold
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            // Scaled Notification Card Preview
                                            Rectangle {
                                                id: previewNotifCard
                                                width: 224
                                                height: previewNotifCol.implicitHeight + 16
                                                radius: 12
                                                color: Theme.pillBg
                                                border.width: 1
                                                border.color: Theme.borderSubtle
                                                clip: true
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                readonly property real targetY: lockPreviewCanvas.isBottomPreview
                                                    ? (previewPillRow.y - height - 6)
                                                    : (previewPillRow.y + previewPillRow.height + 6)
                                                y: targetY + (LockService.showNotifications ? 0 : (lockPreviewCanvas.isBottomPreview ? 6 : -6))
                                                opacity: LockService.showNotifications ? 1.0 : 0.0
                                                scale: LockService.showNotifications ? 1.0 : 0.92
                                                visible: opacity > 0.01

                                                Behavior on y { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                                                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                                Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutBack; easing.overshoot: 0.85 } }

                                                ColumnLayout {
                                                    id: previewNotifCol
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.top: parent.top
                                                    anchors.margins: 8
                                                    spacing: 3

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 5
                                                        Rectangle { width: 5; height: 5; radius: 2.5; color: Theme.danger }
                                                        Text {
                                                            Layout.fillWidth: true
                                                            Layout.minimumWidth: 0
                                                            text: "Paithosh"
                                                            color: Theme.textSub
                                                            font.family: Theme.fontSans
                                                            font.pixelSize: 10
                                                            font.weight: Font.DemiBold
                                                            elide: Text.ElideRight
                                                        }
                                                        Text {
                                                            text: "now"
                                                            color: Theme.textMuted
                                                            font.family: Theme.fontMono
                                                            font.pixelSize: 9
                                                        }
                                                    }

                                                    Text {
                                                        Layout.fillWidth: true
                                                        Layout.minimumWidth: 0
                                                        text: LockService.hideNotifContent ? "New notification" : "Screenshot saved"
                                                        color: Theme.text
                                                        font.family: Theme.fontSans
                                                        font.pixelSize: 11
                                                        font.weight: Font.DemiBold
                                                        elide: Text.ElideRight
                                                    }

                                                    Text {
                                                        Layout.fillWidth: true
                                                        Layout.minimumWidth: 0
                                                        text: LockService.hideNotifContent ? "Content hidden on lock screen" : "~/Pictures/lock-preview.png"
                                                        color: LockService.hideNotifContent ? Theme.textMuted : Theme.textSub
                                                        font.family: LockService.hideNotifContent ? Theme.fontSans : Theme.fontMono
                                                        font.pixelSize: 10
                                                        elide: Text.ElideRight
                                                    }
                                                }
                                            }

                                            // Subtle Audio Status Chip
                                            Rectangle {
                                                anchors.right: parent.right
                                                anchors.rightMargin: 10
                                                y: lockPreviewCanvas.isBottomPreview ? 10 : (parent.height - height - 10)
                                                height: 20
                                                width: previewAudioChipRow.implicitWidth + 14
                                                radius: 10
                                                color: Qt.rgba(Theme.pillBg.r, Theme.pillBg.g, Theme.pillBg.b, 0.85)
                                                border.width: 1
                                                border.color: SoundService.previewAmbientPlaying
                                                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45)
                                                    : Theme.borderSubtle

                                                Behavior on y { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

                                                Row {
                                                    id: previewAudioChipRow
                                                    anchors.centerIn: parent
                                                    spacing: 5
                                                    SvgIcon {
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        sourceName: (LockService.silentMode || LockService.ambientSound === "none") ? "volume-x" : "volume"
                                                        iconSize: 10
                                                        color: SoundService.previewAmbientPlaying ? Theme.accent : Theme.textSub
                                                    }
                                                    Text {
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        text: LockService.silentMode
                                                            ? "Silent Mode"
                                                            : (SoundService.previewAmbientPlaying ? ("Playing • " + lockScreenPage.soundLabel) : lockScreenPage.soundLabel)
                                                        color: SoundService.previewAmbientPlaying ? Theme.text : Theme.textSub
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: 9
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // 1. Ambient Visual Effect Presets
                                SectionLabel { text: "Ambient visual effects" }
                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: 2
                                    columnSpacing: 10
                                    rowSpacing: 10

                                    PresetCard {
                                        title: "None"
                                        subtitle: "Clean wallpaper & floating pill only"
                                        iconName: "eye-off"
                                        searchKeywords: "none clean off lock screen effect"
                                        active: LockService.effectPreset === "none"
                                        onTriggered: { LockService.effectPreset = "none"; root.markAppearanceChanged(); }
                                    }
                                    PresetCard {
                                        title: "Snowfall"
                                        subtitle: "Soft layered snowflakes drifting gently"
                                        iconName: "snowflake"
                                        searchKeywords: "snow snowfall winter particles lock screen effect"
                                        active: LockService.effectPreset === "snow"
                                        onTriggered: { LockService.effectPreset = "snow"; root.markAppearanceChanged(); }
                                    }
                                    PresetCard {
                                        title: "Rain"
                                        subtitle: "Crisp angled rain over dimmed glass"
                                        iconName: "cloud-rain"
                                        searchKeywords: "rain rainfall weather particles lock screen effect"
                                        active: LockService.effectPreset === "rain"
                                        onTriggered: { LockService.effectPreset = "rain"; root.markAppearanceChanged(); }
                                    }
                                    PresetCard {
                                        title: "Wind Breeze"
                                        subtitle: "Subtle translucent air streams & motes"
                                        iconName: "wind"
                                        searchKeywords: "wind breeze air particles lock screen effect"
                                        active: LockService.effectPreset === "wind"
                                        onTriggered: { LockService.effectPreset = "wind"; root.markAppearanceChanged(); }
                                    }
                                }

                                // 2. Ambient Sound Presets
                                SectionLabel { text: "Ambient sound presets" }
                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: 2
                                    columnSpacing: 10
                                    rowSpacing: 10
                                    opacity: LockService.silentMode ? 0.48 : 1.0
                                    Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                                    PresetCard {
                                        title: "Silent"
                                        subtitle: "No background ambient sound"
                                        iconName: "volume-x"
                                        badge: LockService.silentMode ? "Muted" : ""
                                        searchKeywords: "silent none mute quiet lock screen audio"
                                        active: !LockService.silentMode && LockService.ambientSound === "none"
                                        onTriggered: {
                                            LockService.ambientSound = "none";
                                            SoundService.stopPreviewAmbient();
                                            root.markAppearanceChanged();
                                        }
                                    }
                                    PresetCard {
                                        title: "Gentle Wind"
                                        subtitle: "Soft, airy low-pass breeze"
                                        iconName: "wind"
                                        searchKeywords: "wind breeze ambient sound lock screen"
                                        active: !LockService.silentMode && LockService.ambientSound === "wind"
                                        onTriggered: {
                                            LockService.silentMode = false;
                                            LockService.ambientSound = "wind";
                                            SoundService.startPreviewAmbient("wind");
                                            root.markAppearanceChanged();
                                        }
                                    }
                                    PresetCard {
                                        title: "Soft Rain"
                                        subtitle: "Warm, distant rainfall ambience"
                                        iconName: "cloud-rain"
                                        searchKeywords: "rain rainfall ambient sound lock screen"
                                        active: !LockService.silentMode && LockService.ambientSound === "rain"
                                        onTriggered: {
                                            LockService.silentMode = false;
                                            LockService.ambientSound = "rain";
                                            SoundService.startPreviewAmbient("rain");
                                            root.markAppearanceChanged();
                                        }
                                    }
                                    PresetCard {
                                        title: "Winter Air"
                                        subtitle: "Quiet crystalline winter calm"
                                        iconName: "snowflake"
                                        searchKeywords: "snow winter ambient sound lock screen"
                                        active: !LockService.silentMode && LockService.ambientSound === "snow"
                                        onTriggered: {
                                            LockService.silentMode = false;
                                            LockService.ambientSound = "snow";
                                            SoundService.startPreviewAmbient("snow");
                                            root.markAppearanceChanged();
                                        }
                                    }
                                }

                                // 3. Sound & Quiet Mode
                                SectionLabel { text: "Audio & quiet mode" }
                                SettingGroup {
                                    SettingRow {
                                        showDivider: false
                                        iconName: "volume-x"
                                        title: "Silent Lock Screen"
                                        subtitle: "Mute all ambient loops, lock SFX, key clicks & notification chimes while locked"
                                        searchKeywords: "silent mute quiet lock screen audio sfx"
                                        CtrlSwitch {
                                            checked: LockService.silentMode
                                            onToggled: (v) => {
                                                LockService.silentMode = v;
                                                if (v) SoundService.stopPreviewAmbient();
                                                root.markAppearanceChanged();
                                            }
                                        }
                                    }
                                    SettingRow {
                                        iconName: "volume"
                                        title: "Lock & Unlock SFX"
                                        subtitle: "Tactile audio cues for lock, unlock, wrong password & typing"
                                        searchKeywords: "sfx sound chime click error password lock unlock"
                                        opacity: spotMatched ? (LockService.silentMode ? 0.48 : 1.0) : 0.28
                                        CtrlSwitch {
                                            checked: LockService.sfxEnabled
                                            onToggled: (v) => { LockService.sfxEnabled = v; root.markAppearanceChanged(); }
                                        }
                                    }
                                }

                                // 4. Lock Screen Widgets & Alerts
                                SectionLabel { text: "Lock screen widgets & alerts" }
                                SettingGroup {
                                    SettingRow {
                                        showDivider: false
                                        iconName: "bell"
                                        title: "Notifications"
                                        subtitle: "Show unread badge in lock pill and notification toast cards"
                                        searchKeywords: "notifications toast bell badge lock screen"
                                        CtrlSwitch {
                                            checked: LockService.showNotifications
                                            onToggled: (v) => { LockService.showNotifications = v; root.markAppearanceChanged(); }
                                        }
                                    }
                                    Item {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: LockService.showNotifications ? hideContentRow.implicitHeight : 0
                                        opacity: LockService.showNotifications ? 1.0 : 0.0
                                        visible: Layout.preferredHeight > 1
                                        clip: true

                                        Behavior on Layout.preferredHeight { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                                        Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                                        SettingRow {
                                            id: hideContentRow
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            iconName: "eye-off"
                                            title: "Hide Sensitive Content"
                                            subtitle: "Mask notification titles & message bodies until unlocked"
                                            searchKeywords: "hide sensitive content privacy notifications mask lock screen"
                                            CtrlSwitch {
                                                checked: LockService.hideNotifContent
                                                onToggled: (v) => { LockService.hideNotifContent = v; root.markAppearanceChanged(); }
                                            }
                                        }
                                    }
                                    SettingRow {
                                        iconName: "music"
                                        title: "Media Player"
                                        subtitle: "Show floating media split-pill with playback controls"
                                        searchKeywords: "media player music mpris controls lock screen"
                                        CtrlSwitch {
                                            checked: LockService.showMedia
                                            onToggled: (v) => { LockService.showMedia = v; root.markAppearanceChanged(); }
                                        }
                                    }
                                    SettingRow {
                                        iconName: "thermometer"
                                        title: "System Alerts"
                                        subtitle: "Show low battery (<= 15%), high temperature (>= 90℃) & charger status"
                                        searchKeywords: "system alerts low battery high temperature overheat thermal charger lock screen"
                                        CtrlSwitch {
                                            checked: LockService.showSystemAlerts
                                            onToggled: (v) => { LockService.showSystemAlerts = v; root.markAppearanceChanged(); }
                                        }
                                    }
                                }

                                // 5. Advanced Tuning (Collapsed by Default)
                                AdvancedSection {
                                    title: "Advanced Lock Screen Tuning"
                                    subtitle: "Particle intensity, ambient loudness & backdrop dimming"

                                    SettingRow {
                                        showDivider: false
                                        iconName: "snowflake"
                                        title: "Effect Intensity"
                                        subtitle: "Particle density and drift speed for Snow, Rain & Wind"
                                        searchKeywords: "intensity density speed snow rain wind"
                                        CtrlSlider {
                                            from: 50; to: 150; stepSize: 5; unit: "%"
                                            value: LockService.effectIntensity
                                            onMoved: (v) => { LockService.effectIntensity = Math.round(v); root.markAppearanceChanged(); }
                                        }
                                    }
                                    SettingRow {
                                        iconName: "volume"
                                        title: "Ambient Volume"
                                        subtitle: "Background ambient loudness relative to master UI sound"
                                        searchKeywords: "ambient volume loudness audio"
                                        CtrlSlider {
                                            from: 5; to: 100; stepSize: 5; unit: "%"
                                            value: LockService.ambientVolume
                                            onMoved: (v) => {
                                                LockService.ambientVolume = Math.round(v);
                                                SoundService.refreshPreviewAmbient();
                                                root.markAppearanceChanged();
                                            }
                                        }
                                    }
                                    SettingRow {
                                        iconName: "eye"
                                        title: "Backdrop Dimming"
                                        subtitle: "Scrim opacity behind the lock pill and ambient effects"
                                        searchKeywords: "dimming scrim brightness backdrop opacity"
                                        CtrlSlider {
                                            from: 15; to: 75; stepSize: 5; unit: "%"
                                            value: LockService.dimOpacity
                                            onMoved: (v) => { LockService.dimOpacity = Math.round(v); root.markAppearanceChanged(); }
                                        }
                                    }
                                }
                            }
                        }

                        // ==================== 17b. STORAGE ====================
                        Loader {
                            id: storagePageLoader
                            Layout.fillWidth: true
                            Layout.preferredHeight: item ? item.implicitHeight : 0
                            visible: root.currentPage === "storage"
                            active: root.currentPage === "storage"
                            function ensureSource() {
                                if (active && source.toString() === "") setSource("StorageSettingsPage.qml", { shellState: root.shellState });
                            }
                            Component.onCompleted: ensureSource()
                            onActiveChanged: ensureSource()
                        }
                        Connections {
                            target: storagePageLoader.item
                            function onConfirmActionRequested(payload) {
                                storageConfirmOverlay.openWith(payload);
                            }
                        }

                        // ==================== 18. ABOUT ====================
                        Loader {
                            id: aboutPageLoader
                            Layout.fillWidth: true
                            Layout.preferredHeight: item ? item.implicitHeight : 0
                            visible: root.currentPage === "about"
                            active: root.currentPage === "about"
                            function ensureSource() {
                                if (active && source.toString() === "") setSource("AboutSettingsPage.qml", { shellState: root.shellState });
                            }
                            Component.onCompleted: ensureSource()
                            onActiveChanged: ensureSource()
                        }
                    }
                }
            }
        }
    }

    // Hoisted Storage & Shredder Confirmation Modal (z: 215)
    UI.Modal {
        id: storageConfirmOverlay
        property var payload: ({})
        property bool permanentDelete: false

        function openWith(data) {
            payload = data || ({});
            permanentDelete = false;
            open = true;
        }
        function close() {
            open = false;
            root.forceActiveFocus();
        }
        function execute() {
            const p = payload || ({});
            const perm = permanentDelete;
            open = false;
            if (p.kind === "user-cache") StorageService.cleanCache("user");
            else if (p.kind === "system-cache") StorageService.cleanCache("system");
            else if (p.kind === "shred-files") StorageService.shredFiles(p.paths || [], perm);
        }

        z: 215
        cardWidth: 440
        cancelText: "Cancel"
        confirmText: payload.needsRoot
            ? "Continue (Root)"
            : (permanentDelete ? "Delete Permanently" : (payload.kind === "shred-files" ? "Move to Trash" : "Clean Cache"))
        confirmDanger: !!payload.needsRoot || permanentDelete
        onClosed: storageConfirmOverlay.close()
        onConfirmed: storageConfirmOverlay.execute()

        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            Rectangle {
                width: 32; height: 32; radius: Theme.radiusControl
                color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.14)
                SvgIcon {
                    anchors.centerIn: parent
                    sourceName: (storageConfirmOverlay.payload.needsRoot || storageConfirmOverlay.permanentDelete) ? "trash" : "info"
                    iconSize: 15
                    color: (storageConfirmOverlay.payload.needsRoot || storageConfirmOverlay.permanentDelete) ? Theme.dangerText : Theme.warn
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 2
                Text {
                    Layout.fillWidth: true
                    text: storageConfirmOverlay.payload.title || "Confirm Cleanup"
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: 15
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Text {
                    Layout.fillWidth: true
                    text: "Reclaimable: " + StorageService.formatBytes(storageConfirmOverlay.payload.bytes || 0)
                        + (storageConfirmOverlay.payload.needsRoot ? " • Root authentication required" : "")
                    color: Theme.textSub
                    font.family: Theme.fontMono
                    font.pixelSize: 11
                    elide: Text.ElideRight
                }
            }
        }

        Text {
            Layout.fillWidth: true
            text: storageConfirmOverlay.payload.desc || ""
            color: Theme.textSub
            font.family: Theme.fontSans
            font.pixelSize: 12
            wrapMode: Text.WordWrap
        }

        Rectangle {
            Layout.fillWidth: true
            visible: (storageConfirmOverlay.payload.preview || []).length > 0
            implicitHeight: previewCol.implicitHeight + 16
            radius: 9
            clip: true
            color: Theme.pillBg
            border.width: 1
            border.color: Theme.borderSubtle

            ColumnLayout {
                id: previewCol
                anchors.fill: parent
                anchors.margins: 8
                spacing: 4
                Repeater {
                    model: storageConfirmOverlay.payload.preview || []
                    delegate: Text {
                        Layout.fillWidth: true
                        text: modelData
                        color: Theme.textMuted
                        font.family: Theme.fontMono
                        font.pixelSize: 10
                        elide: Text.ElideMiddle
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            visible: !!storageConfirmOverlay.payload.allowPermanentToggle
            spacing: 8

            CtrlTickBox {
                checked: storageConfirmOverlay.permanentDelete
                onToggled: (v) => storageConfirmOverlay.permanentDelete = v
            }
            Text {
                Layout.fillWidth: true
                text: "Permanently delete (skip Trash — cannot be undone)"
                color: storageConfirmOverlay.permanentDelete ? Theme.dangerText : Theme.textSub
                font.family: Theme.fontSans
                font.pixelSize: 12
                elide: Text.ElideRight
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.ArrowCursor
                    onClicked: storageConfirmOverlay.permanentDelete = !storageConfirmOverlay.permanentDelete
                }
            }
        }
    }

    // Shared Sudo Password Dialog (Btrfs / Storage / Package Elevation)
    UI.Modal {
        id: sudoAuthOverlay
        readonly property bool isBackupAuth: BackupService.authPromptOpen

        function cancelActive() {
            if (isBackupAuth) BackupService.cancelAuthPrompt();
            else StorageService.cancelAuthPrompt();
        }
        function submitActive() {
            const pwd = sudoPasswordField.text;
            sudoPasswordField.text = "";
            if (isBackupAuth) BackupService.submitAuthPassword(pwd);
            else StorageService.submitAuthPassword(pwd);
        }

        z: 220
        open: BackupService.authPromptOpen || StorageService.authPromptOpen
        cardWidth: 396
        title: isBackupAuth ? BackupService.authPromptTitle : StorageService.authPromptTitle
        subtitle: isBackupAuth ? BackupService.authPromptDesc : StorageService.authPromptDesc
        errorText: isBackupAuth ? BackupService.authPromptError : StorageService.authPromptError
        cancelText: "Cancel"
        confirmText: isBackupAuth ? BackupService.authPromptActionLabel : StorageService.authPromptActionLabel
        onClosed: cancelActive()
        onConfirmed: submitActive()

        Connections {
            target: BackupService
            function onAuthPromptOpenChanged() {
                if (BackupService.authPromptOpen) {
                    sudoPasswordField.text = "";
                    Qt.callLater(() => sudoPasswordField.forceFocus());
                }
            }
        }

        Connections {
            target: StorageService
            function onAuthPromptOpenChanged() {
                if (StorageService.authPromptOpen) {
                    sudoPasswordField.text = "";
                    Qt.callLater(() => sudoPasswordField.forceFocus());
                }
            }
        }

        UI.InputField {
            id: sudoPasswordField
            surface: "pill"
            password: true
            clearable: false
            fieldHeight: 36
            fontSize: 13
            placeholder: "Enter password"
            onAccepted: sudoAuthOverlay.submitActive()
            onEscapePressed: sudoAuthOverlay.cancelActive()
        }
    }

    // Backup Inspect / Verify / Rollback Confirmation Overlay
    UI.Modal {
        id: inspectOverlay
        readonly property var d: BackupService.inspectData || ({})
        readonly property bool isPak: BackupService.inspectKind === "pak"
        readonly property bool isRollback: BackupService.inspectKind === "rollback"

        z: 205
        open: BackupService.inspectModalOpen
        cardWidth: 520
        dismissOnBackdrop: !BackupService.inspectBusy && !BackupService.busy
        onClosed: if (!BackupService.inspectBusy && !BackupService.busy) BackupService.closeInspectModal()

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 2
                Text {
                    Layout.fillWidth: true
                    text: inspectOverlay.isPak
                        ? (".pak Backup Inspector")
                        : (inspectOverlay.isRollback ? "Confirm Btrfs System Rollback" : "Btrfs Snapshot Verification")
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: 15
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Text {
                    Layout.fillWidth: true
                    text: inspectOverlay.isPak ? (inspectOverlay.d.name || "") : (inspectOverlay.d.id || "")
                    color: Theme.textSub
                    font.family: Theme.fontMono
                    font.pixelSize: 11
                    elide: Text.ElideMiddle
                }
            }
            Rectangle {
                visible: BackupService.inspectBusy
                radius: 6
                color: Theme.cardBg
                implicitWidth: busyBadgeLbl.implicitWidth + 14
                implicitHeight: 22
                clip: true
                Text {
                    id: busyBadgeLbl
                    anchors.centerIn: parent
                    text: "Checking..."
                    color: Theme.info
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                }
            }
        }

        Flickable {
            Layout.fillWidth: true
            Layout.maximumHeight: 280
            implicitHeight: Math.min(280, inspectBodyCol.implicitHeight)
            contentWidth: width
            contentHeight: inspectBodyCol.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            ColumnLayout {
                id: inspectBodyCol
                width: parent.width
                spacing: 8

                ColumnLayout {
                    visible: inspectOverlay.isPak
                    Layout.fillWidth: true
                    spacing: 6

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: pakMetaCol.implicitHeight + 16
                        radius: 10
                        clip: true
                        color: Theme.cardBg
                        border.width: 1
                        border.color: Theme.borderSubtle

                        ColumnLayout {
                            id: pakMetaCol
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 4

                            Text {
                                Layout.fillWidth: true
                                text: "Format: " + (inspectOverlay.d.isZip ? (inspectOverlay.d.extIsPak ? ".pak (Standard ZIP)" : "ZIP Archive") : "Not a ZIP file")
                                    + " • Store: " + (inspectOverlay.d.inStore ? "In Store" : "External File")
                                color: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                                wrapMode: Text.WordWrap
                            }
                            Text {
                                Layout.fillWidth: true
                                text: "Entries: " + (inspectOverlay.d.entryCount || 0)
                                    + " • Size: " + BackupService.formatBytes(Number(inspectOverlay.d.sizeBytes || 0))
                                    + " (Uncompressed: " + BackupService.formatBytes(Number(inspectOverlay.d.uncompressedBytes || 0)) + ")"
                                color: Theme.textSub
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                                wrapMode: Text.WordWrap
                            }
                            Text {
                                Layout.fillWidth: true
                                text: "Folders: " + ((inspectOverlay.d.folders && inspectOverlay.d.folders.length > 0) ? inspectOverlay.d.folders.join(", ") : "None detected")
                                color: Theme.textSub
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                                wrapMode: Text.WordWrap
                            }
                            Text {
                                Layout.fillWidth: true
                                text: "CRC-32: " + (inspectOverlay.d.crcOk === true ? "Verified" : (inspectOverlay.d.crcOk === false ? ("FAILED (" + (inspectOverlay.d.badMember || "") + ")") : "Not run yet (click Verify)"))
                                    + " • Zip-Slip Check: " + ((inspectOverlay.d.unsafePaths && inspectOverlay.d.unsafePaths.length > 0) ? ("BLOCKED (" + inspectOverlay.d.unsafePaths.length + ")") : "Safe")
                                color: (inspectOverlay.d.crcOk === false || (inspectOverlay.d.unsafePaths && inspectOverlay.d.unsafePaths.length > 0)) ? Theme.dangerText : (inspectOverlay.d.crcOk === true ? Theme.ok : Theme.textSub)
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                                wrapMode: Text.WordWrap
                            }
                            Text {
                                visible: Boolean(inspectOverlay.d.sha256)
                                Layout.fillWidth: true
                                text: "SHA-256: " + (inspectOverlay.d.sha256 || "")
                                color: Theme.textMuted
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                                elide: Text.ElideMiddle
                            }
                            Text {
                                visible: Number(inspectOverlay.d.skippedCount || 0) > 0
                                Layout.fillWidth: true
                                text: "Skipped special files (" + (inspectOverlay.d.skippedCount || 0) + "): " + ((inspectOverlay.d.skippedSample || []).slice(0, 4).join(", "))
                                color: Theme.warn
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                                wrapMode: Text.WordWrap
                            }
                        }
                    }
                }

                ColumnLayout {
                    visible: !inspectOverlay.isPak
                    Layout.fillWidth: true
                    spacing: 6

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: sysCheckCol.implicitHeight + 16
                        radius: 10
                        clip: true
                        color: Theme.cardBg
                        border.width: 1
                        border.color: Theme.borderSubtle

                        ColumnLayout {
                            id: sysCheckCol
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 5

                            Repeater {
                                model: inspectOverlay.d.checks || []
                                delegate: RowLayout {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    spacing: 6
                                    SvgIcon {
                                        sourceName: modelData.status === "ok" ? "check" : (modelData.status === "warn" ? "alert-triangle" : "close")
                                        iconSize: 12
                                        color: modelData.status === "ok" ? Theme.ok : (modelData.status === "warn" ? Theme.warn : Theme.dangerText)
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: modelData.name + " — " + modelData.detail
                                        color: Theme.text
                                        font.family: Theme.fontSans
                                        font.pixelSize: 11
                                        wrapMode: Text.WordWrap
                                    }
                                }
                            }

                            Text {
                                visible: Boolean(inspectOverlay.d.btrfsUuid)
                                Layout.fillWidth: true
                                text: "Btrfs UUID: " + (inspectOverlay.d.btrfsUuid || "") + " • Subvol ID: " + (inspectOverlay.d.subvolId || 0)
                                color: Theme.textMuted
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                                elide: Text.ElideMiddle
                            }
                        }
                    }

                    Rectangle {
                        visible: inspectOverlay.isRollback
                        Layout.fillWidth: true
                        implicitHeight: rbWarnLbl.implicitHeight + 14
                        radius: 10
                        clip: true
                        color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.12)
                        border.width: 1
                        border.color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.40)

                        Text {
                            id: rbWarnLbl
                            anchors.fill: parent
                            anchors.margins: 7
                            text: "Safe Rollback Plan: subvol=home stays 100% untouched. Your active root is preserved at @paithosh-snapshots/pre-rollback-... and /boot default kernel syncs via grubby. Reboot activates the rollback."
                            color: Theme.warn
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            wrapMode: Text.WordWrap
                        }
                    }
                }

                Text {
                    visible: BackupService.inspectError !== ""
                    Layout.fillWidth: true
                    text: BackupService.inspectError
                    color: Theme.dangerText
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    wrapMode: Text.WordWrap
                }
            }
        }

        footer: [
            Flow {
                width: parent ? parent.width : 480
                spacing: 8

                CtrlBtn {
                    text: "Close"
                    ghost: true
                    enabled: !BackupService.inspectBusy && !BackupService.busy
                    onClicked: BackupService.closeInspectModal()
                }
                CtrlBtn {
                    visible: inspectOverlay.isPak
                    text: "Verify CRC & SHA-256"
                    ghost: true
                    enabled: !BackupService.inspectBusy && !BackupService.busy && Boolean(inspectOverlay.d.path)
                    onClicked: BackupService.verifyPak(inspectOverlay.d.path)
                }
                CtrlBtn {
                    visible: inspectOverlay.isPak && !Boolean(inspectOverlay.d.inStore) && Boolean(inspectOverlay.d.isZip)
                    text: BackupService.importingPak ? "Importing..." : "Import to Store"
                    ghost: true
                    enabled: !BackupService.inspectBusy && !BackupService.busy
                    onClicked: BackupService.importPakToStore(inspectOverlay.d.path)
                }
                CtrlBtn {
                    visible: inspectOverlay.isPak && Boolean(inspectOverlay.d.isZip) && !(inspectOverlay.d.unsafePaths && inspectOverlay.d.unsafePaths.length > 0)
                    text: "Restore to ~/"
                    ghost: true
                    danger: true
                    enabled: !BackupService.inspectBusy && !BackupService.busy
                    onClicked: BackupService.restoreDataBackup(inspectOverlay.d.path, "direct", "")
                }
                CtrlBtn {
                    visible: inspectOverlay.isPak && Boolean(inspectOverlay.d.isZip) && !(inspectOverlay.d.unsafePaths && inspectOverlay.d.unsafePaths.length > 0)
                    text: BackupService.restoringData ? "Restoring..." : "Restore Safe Copy"
                    enabled: !BackupService.inspectBusy && !BackupService.busy
                    onClicked: BackupService.restoreDataBackup(inspectOverlay.d.path, "staged", "")
                }
                CtrlBtn {
                    visible: inspectOverlay.isRollback && Boolean(inspectOverlay.d.canRollback)
                    text: BackupService.rollingBack ? "Staging..." : "Confirm Stage Rollback"
                    danger: true
                    enabled: !BackupService.inspectBusy && !BackupService.busy
                    onClicked: BackupService.confirmRollbackSystemBackup(inspectOverlay.d.id)
                }
            }
        ]
    }

    // Hyprland Default Config Sync Confirmation Dialog
    UI.Modal {
        id: hyprConfirm
        readonly property bool isUpdate: root.pendingHyprMode === "update"

        z: 200
        open: root.pendingHyprMode !== ""
        cardWidth: 420
        title: isUpdate ? "Update Hyprland config?" : "Replace Hyprland config?"
        subtitle: isUpdate
            ? "Apply new defaults to ~/.config/hypr. Files you customized are preserved. A backup is created first."
            : "This overwrites ~/.config/hypr with Paithosh defaults, including your custom changes. A backup is created first."
        cancelText: "Cancel"
        confirmText: isUpdate ? "Update" : "Replace"
        confirmDanger: !isUpdate
        onClosed: root.pendingHyprMode = ""
        onConfirmed: {
            const m = root.pendingHyprMode;
            root.pendingHyprMode = "";
            PackageService.syncHyprConfig(m);
        }
    }

    // Hoisted Force Update Confirmation Dialog (z: 200)
    UI.Modal {
        id: forceUpdateConfirm
        z: 200
        open: root.forceUpdateConfirmOpen
        cardWidth: 420
        title: "Force update via installer?"
        subtitle: "This runs install.sh directly to reinstall Paithosh and bypass updater compatibility issues. All existing configuration data will be wiped."
        cancelText: "Cancel"
        confirmText: "Force Update"
        confirmDanger: true
        onClosed: root.forceUpdateConfirmOpen = false
        onConfirmed: {
            root.forceUpdateConfirmOpen = false;
            PackageService.forceUpdateShell();
        }
    }

    Loader {
        id: keybindEditorLoader
        anchors.fill: parent
        z: 210
        active: false
        function openEditor(bindObj, comboIdx, defaultTab) {
            active = true;
            if (source.toString() === "") {
                setSource("KeybindEditorModal.qml", { selectMenu: settingsSelectMenu, menuRoot: root });
            }
            if (item) {
                if (bindObj) item.openEdit(bindObj, comboIdx);
                else item.openNew(defaultTab);
            }
        }
    }

    // Hoisted 15-second Tablet Apply Safety Confirmation Modal (z: 218)
    UI.Modal {
        id: tabletConfirmOverlay
        z: 218
        open: TabletService.awaitingConfirm
        cardWidth: 420
        dismissOnBackdrop: false
        onClosed: TabletService.revertPendingApply()
        Keys.onReturnPressed: (ev) => {
            if (open) {
                TabletService.confirmApplied();
                ev.accepted = true;
            }
        }
        onOpenChanged: if (!open) root.forceActiveFocus()

        RowLayout {
            Layout.fillWidth: true; spacing: 10
            Rectangle {
                width: 32; height: 32; radius: Theme.radiusControl
                color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
                SvgIcon { anchors.centerIn: parent; sourceName: "tablet"; iconSize: 15; color: Theme.accent }
            }
            ColumnLayout {
                Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 2
                Text {
                    Layout.fillWidth: true; text: "Keep these tablet changes?"
                    color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 15; font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Text {
                    Layout.fillWidth: true
                    text: "Reverting automatically in " + TabletService.confirmCountdown + "s"
                    color: Theme.warn; font.family: Theme.fontMono; font.pixelSize: 11; elide: Text.ElideRight
                }
            }
        }

        Text {
            Layout.fillWidth: true
            text: "Applied live: " + TabletService.confirmSummary + ". Test your pen now — if you cannot reach this button, changes revert safely."
            color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 12; wrapMode: Text.WordWrap
        }

        footer: [
            RowLayout {
                width: parent ? parent.width : 384
                spacing: Theme.controlSpacing
                Item { Layout.fillWidth: true }
                CtrlBtn {
                    text: "Revert Now"
                    ghost: true; danger: true
                    onClicked: TabletService.revertPendingApply()
                }
                CtrlBtn {
                    text: "Keep Changes"
                    onClicked: TabletService.confirmApplied()
                }
            }
        ]
    }

    // Hoisted Unsaved Tablet Draft Guard Modal (z: 218)
    UI.Modal {
        id: tabletUnsavedOverlay
        property string pendingTarget: ""
        property string pendingKind: "" // "tab" | "page"

        function openWith(target, kind) {
            pendingTarget = target;
            pendingKind = kind;
            open = true;
        }
        function close() {
            open = false;
            pendingTarget = "";
            pendingKind = "";
            root.forceActiveFocus();
        }
        function _completeNav() {
            const tgt = pendingTarget;
            const knd = pendingKind;
            open = false;
            pendingTarget = "";
            pendingKind = "";
            if (knd === "tab" && inputPageLoader.item) {
                inputPageLoader.item.forceSetTab(tgt);
            } else if (knd === "page" && tgt !== "") {
                root._bypassTabletUnsavedGuard = true;
                root.openPage(tgt);
                root._bypassTabletUnsavedGuard = false;
            }
        }

        z: 218
        cardWidth: 420
        onClosed: tabletUnsavedOverlay.close()

        RowLayout {
            Layout.fillWidth: true; spacing: 10
            Rectangle {
                width: 32; height: 32; radius: Theme.radiusControl
                color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.14)
                SvgIcon { anchors.centerIn: parent; sourceName: "alert-triangle"; iconSize: 15; color: Theme.warn }
            }
            ColumnLayout {
                Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 2
                Text {
                    Layout.fillWidth: true; text: "Unsaved tablet changes"
                    color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 15; font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Text {
                    Layout.fillWidth: true; text: "Apply or discard changes before leaving?"
                    color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 11
                    elide: Text.ElideRight
                }
            }
        }

        footer: [
            RowLayout {
                width: parent ? parent.width : 384
                spacing: Theme.controlSpacing
                CtrlBtn {
                    text: "Discard"
                    ghost: true; danger: true
                    onClicked: {
                        TabletService.discardDraft();
                        tabletUnsavedOverlay._completeNav();
                    }
                }
                Item { Layout.fillWidth: true }
                CtrlBtn {
                    text: "Stay"
                    ghost: true
                    onClicked: tabletUnsavedOverlay.close()
                }
                CtrlBtn {
                    text: "Apply & Test"
                    onClicked: {
                        TabletService.applyDraft((ok) => {
                            if (ok) tabletUnsavedOverlay._completeNav();
                        });
                    }
                }
            }
        ]
    }
}
