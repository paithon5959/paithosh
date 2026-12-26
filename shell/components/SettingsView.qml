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
    readonly property var _bg: typeof bgLayer !== "undefined" ? bgLayer : null
    readonly property bool _hasActiveModal:
        sudoAuthOverlay.open ||
        storageConfirmOverlay.open ||
        inspectOverlay.open ||
        tabletConfirmOverlay.open ||
        tabletUnsavedOverlay.open ||
        wifiShowPrompt ||
        Boolean(keybindEditorLoader.active && keybindEditorLoader.item && keybindEditorLoader.item.open) ||
        forceUpdateConfirmOpen ||
        pendingHyprMode !== ""

    Keys.onPressed: (event) => {
        if (!_hasActiveModal)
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
        if (["appearance", "keybind", "layout", "lockscreen"].indexOf(resolved) !== -1) personalizationOpen = true;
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
            if (it.key === root.currentPage) {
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
                return curKey === item.key;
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
                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: {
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
                                iconName: "sliders"; title: "Accessibility"; subtitle: "Drag window, mouse emulation, recording & assist"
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
                            id: displayPageLoader
                            Layout.fillWidth: true
                            Layout.preferredHeight: item ? item.implicitHeight : 0
                            visible: root.currentPage === "display"
                            active: root.currentPage === "display"
                            function ensureSource() {
                                if (active && source.toString() === "") {
                                    setSource("DisplaySettingsPage.qml", {
                                        shellState: root.shellState,
                                        selectMenu: settingsSelectMenu,
                                        menuRoot: root,
                                        _bg: root._bg,
                                        displayHost: root,
                                        spotlightActive: Qt.binding(() => root.isSpotlightActive()),
                                        pageMatchesQuery: Qt.binding(() => root._currentPageMatchesQuery()),
                                        matchesSpotlightFn: root.matchesSpotlight
                                    });
                                }
                            }
                            Component.onCompleted: ensureSource()
                            onActiveChanged: ensureSource()
                        }
                        Connections {
                            target: displayPageLoader.item
                            function onOpenPageRequested(page) {
                                root.openPage(page);
                            }
                        }

                        // ==================== 4. SOUND ====================
                        Loader {
                            id: soundPageLoader
                            Layout.fillWidth: true
                            Layout.preferredHeight: item ? item.implicitHeight : 0
                            visible: root.currentPage === "sound"
                            active: root.currentPage === "sound"
                            function ensureSource() {
                                if (active && source.toString() === "") {
                                    setSource("SoundSettingsPage.qml", {
                                        spotlightActive: Qt.binding(() => root.isSpotlightActive()),
                                        matchesSpotlightFn: root.matchesSpotlight
                                    });
                                }
                            }
                            Component.onCompleted: ensureSource()
                            onActiveChanged: ensureSource()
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
                            id: performancePageLoader
                            Layout.fillWidth: true
                            Layout.preferredHeight: item ? item.implicitHeight : 0
                            visible: root.currentPage === "performance"
                            active: root.currentPage === "performance"
                            function ensureSource() {
                                if (active && source.toString() === "") {
                                    setSource("PerformanceSettingsPage.qml", {
                                        shellState: root.shellState,
                                        spotlightActive: Qt.binding(() => root.isSpotlightActive()),
                                        pageMatchesQuery: Qt.binding(() => root._currentPageMatchesQuery()),
                                        matchesSpotlightFn: root.matchesSpotlight
                                    });
                                }
                            }
                            Component.onCompleted: ensureSource()
                            onActiveChanged: ensureSource()
                        }

                        // ==================== 6. UPDATES ====================
                        Loader {
                            id: updatesPageLoader
                            Layout.fillWidth: true
                            Layout.preferredHeight: item ? item.implicitHeight : 0
                            visible: root.currentPage === "updates"
                            active: root.currentPage === "updates"
                            function ensureSource() {
                                if (active && source.toString() === "") {
                                    setSource("UpdatesSettingsPage.qml", {
                                        shellState: root.shellState,
                                        selectMenu: settingsSelectMenu,
                                        menuRoot: root,
                                        spotlightActive: Qt.binding(() => root.isSpotlightActive()),
                                        pageMatchesQuery: Qt.binding(() => root._currentPageMatchesQuery()),
                                        matchesSpotlightFn: root.matchesSpotlight
                                    });
                                }
                            }
                            Component.onCompleted: ensureSource()
                            onActiveChanged: ensureSource()
                        }
                        Connections {
                            target: updatesPageLoader.item
                            function onOpenPageRequested(page) {
                                root.openPage(page);
                            }
                            function onForceUpdateRequested() {
                                root.forceUpdateConfirmOpen = true;
                            }
                            function onHyprSyncRequested(mode) {
                                root.pendingHyprMode = mode;
                            }
                        }

                        // ==================== 6b. BACKUP & RESTORE ====================
                        Loader {
                            id: backupPageLoader
                            Layout.fillWidth: true
                            Layout.preferredHeight: item ? item.implicitHeight : 0
                            visible: root.currentPage === "backup"
                            active: root.currentPage === "backup"
                            function ensureSource() {
                                if (active && source.toString() === "") {
                                    setSource("BackupSettingsPage.qml", {
                                        shellState: root.shellState,
                                        spotlightActive: Qt.binding(() => root.isSpotlightActive()),
                                        pageMatchesQuery: Qt.binding(() => root._currentPageMatchesQuery()),
                                        matchesSpotlightFn: root.matchesSpotlight
                                    });
                                }
                            }
                            Component.onCompleted: ensureSource()
                            onActiveChanged: ensureSource()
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
                            id: wifiPageLoader
                            Layout.fillWidth: true
                            Layout.preferredHeight: item ? item.implicitHeight : 0
                            visible: root.currentPage === "wifi"
                            active: root.currentPage === "wifi"
                            function ensureSource() {
                                if (active && source.toString() === "") {
                                    setSource("WifiSettingsPage.qml", {});
                                }
                            }
                            Component.onCompleted: ensureSource()
                            onActiveChanged: ensureSource()
                        }
                        Connections {
                            target: wifiPageLoader.item
                            function onPromptOpenChanged(open) {
                                root.wifiShowPrompt = open;
                            }
                        }

                        // ==================== 9. VPN ====================
                        Loader {
                            id: vpnPageLoader
                            Layout.fillWidth: true
                            Layout.preferredHeight: item ? item.implicitHeight : 0
                            visible: root.currentPage === "vpn"
                            active: root.currentPage === "vpn"
                            function ensureSource() {
                                if (active && source.toString() === "") {
                                    setSource("VpnSettingsPage.qml", {
                                        spotlightActive: Qt.binding(() => root.isSpotlightActive()),
                                        pageMatchesQuery: Qt.binding(() => root._currentPageMatchesQuery()),
                                        matchesSpotlightFn: root.matchesSpotlight
                                    });
                                }
                            }
                            Component.onCompleted: ensureSource()
                            onActiveChanged: ensureSource()
                        }
                        Connections {
                            target: vpnPageLoader.item
                            function onOpenPageRequested(page) {
                                root.openPage(page);
                            }
                        }

                        // ==================== 9b. DISCORD RPC ====================
                        Loader {
                            id: discordRpcPageLoader
                            Layout.fillWidth: true
                            Layout.preferredHeight: item ? item.implicitHeight : 0
                            visible: root.currentPage === "discord_rpc"
                            active: root.currentPage === "discord_rpc"
                            function ensureSource() {
                                if (active && source.toString() === "") {
                                    setSource("DiscordRpcSettingsPage.qml", {
                                        pageActive: Qt.binding(() => root.currentPage === "discord_rpc"),
                                        spotlightActive: Qt.binding(() => root.isSpotlightActive()),
                                        pageMatchesQuery: Qt.binding(() => root._currentPageMatchesQuery()),
                                        matchesSpotlightFn: root.matchesSpotlight
                                    });
                                }
                            }
                            Component.onCompleted: ensureSource()
                            onActiveChanged: ensureSource()
                        }

                        // ==================== 9c. KDE CONNECT ====================
                        Loader {
                            id: kdeConnectPageLoader
                            Layout.fillWidth: true
                            Layout.preferredHeight: item ? item.implicitHeight : 0
                            visible: root.currentPage === "kde_connect"
                            active: root.currentPage === "kde_connect"
                            function ensureSource() {
                                if (active && source.toString() === "") {
                                    setSource("KdeConnectSettingsPage.qml", {
                                        shellState: root.shellState,
                                        selectMenu: settingsSelectMenu,
                                        menuRoot: root,
                                        spotlightActive: Qt.binding(() => root.isSpotlightActive()),
                                        pageMatchesQuery: Qt.binding(() => root._currentPageMatchesQuery()),
                                        matchesSpotlightFn: root.matchesSpotlight
                                    });
                                }
                            }
                            Component.onCompleted: ensureSource()
                            onActiveChanged: ensureSource()
                        }
                        Connections {
                            target: kdeConnectPageLoader.item
                            function onFocusRootRequested() {
                                root.forceActiveFocus();
                            }
                        }

                        // ==================== 10. PERSONALIZATION (MAINPAGE) ====================
                        Loader {
                            id: personalizationPageLoader
                            Layout.fillWidth: true
                            Layout.preferredHeight: item ? item.implicitHeight : 0
                            visible: root.currentPage === "personalization"
                            active: root.currentPage === "personalization"
                            function ensureSource() {
                                if (active && source.toString() === "") {
                                    setSource("PersonalizationSettingsPage.qml", {
                                        shellState: root.shellState,
                                        _bg: root._bg,
                                        personalizationHost: root,
                                        spotlightActive: Qt.binding(() => root.isSpotlightActive()),
                                        pageMatchesQuery: Qt.binding(() => root._currentPageMatchesQuery()),
                                        matchesSpotlightFn: root.matchesSpotlight
                                    });
                                }
                            }
                            Component.onCompleted: ensureSource()
                            onActiveChanged: ensureSource()
                        }
                        Connections {
                            target: personalizationPageLoader.item
                            function onOpenPageRequested(page) {
                                root.openPage(page);
                            }
                            function onAppearanceChanged() {
                                root.markAppearanceChanged();
                            }
                            function onFocusRootRequested() {
                                root.forceActiveFocus();
                            }
                        }

                        // ==================== 11. APPEARANCE (4-Tab Layout) ====================
                        Loader {
                            id: appearancePageLoader
                            Layout.fillWidth: true
                            Layout.preferredHeight: item ? item.implicitHeight : 0
                            visible: root.currentPage === "appearance"
                            active: root.currentPage === "appearance"
                            function ensureSource() {
                                if (active && source.toString() === "") {
                                    setSource("AppearanceSettingsPage.qml", {
                                        shellState: root.shellState,
                                        selectMenu: settingsSelectMenu,
                                        menuRoot: root,
                                        _bg: root._bg,
                                        appearanceHost: root,
                                        spotlightActive: Qt.binding(() => root.isSpotlightActive()),
                                        pageMatchesQuery: Qt.binding(() => root._currentPageMatchesQuery()),
                                        matchesSpotlightFn: root.matchesSpotlight
                                    });
                                }
                            }
                            Component.onCompleted: ensureSource()
                            onActiveChanged: ensureSource()
                        }
                        Connections {
                            target: appearancePageLoader.item
                            function onAppearanceChanged() {
                                root.markAppearanceChanged();
                            }
                            function onFocusRootRequested() {
                                root.forceActiveFocus();
                            }
                        }

                        // ==================== 12. LAYOUT ====================
                        Loader {
                            id: layoutPageLoader
                            Layout.fillWidth: true
                            Layout.preferredHeight: item ? item.implicitHeight : 0
                            visible: root.currentPage === "layout"
                            active: root.currentPage === "layout"
                            function ensureSource() {
                                if (active && source.toString() === "") {
                                    setSource("LayoutSettingsPage.qml", {
                                        shellState: root.shellState,
                                        selectMenu: settingsSelectMenu,
                                        menuRoot: root,
                                        layoutHost: root,
                                        spotlightActive: Qt.binding(() => root.isSpotlightActive()),
                                        pageMatchesQuery: Qt.binding(() => root._currentPageMatchesQuery()),
                                        matchesSpotlightFn: root.matchesSpotlight
                                    });
                                }
                            }
                            Component.onCompleted: ensureSource()
                            onActiveChanged: ensureSource()
                        }
                        Connections {
                            target: layoutPageLoader.item
                            function onAppearanceChanged() {
                                root.markAppearanceChanged();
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
                            id: lockScreenPageLoader
                            Layout.fillWidth: true
                            Layout.preferredHeight: item ? item.implicitHeight : 0
                            visible: root.currentPage === "lockscreen"
                            active: root.currentPage === "lockscreen"
                            function ensureSource() {
                                if (active && source.toString() === "") {
                                    setSource("LockScreenSettingsPage.qml", {
                                        shellState: root.shellState,
                                        barPosition: Qt.binding(() => root.barPosition),
                                        bgLayerRef: root._bg,
                                        pageActive: Qt.binding(() => root.currentPage === "lockscreen" && root.visible),
                                        spotlightActive: Qt.binding(() => root.isSpotlightActive()),
                                        pageMatchesQuery: Qt.binding(() => root._currentPageMatchesQuery()),
                                        matchesSpotlightFn: root.matchesSpotlight
                                    });
                                }
                            }
                            Component.onCompleted: ensureSource()
                            onActiveChanged: ensureSource()
                        }
                        Connections {
                            target: lockScreenPageLoader.item
                            function onAppearanceChanged() {
                                root.markAppearanceChanged();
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

    Connections {
        target: keybindEditorLoader.item
        function onVisibleChanged() {
            if (keybindEditorLoader.item && !keybindEditorLoader.item.open && !keybindEditorLoader.item.visible) {
                keybindEditorLoader.active = false;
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
