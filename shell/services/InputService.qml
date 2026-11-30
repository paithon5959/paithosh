pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property bool loaded: false
    property bool busy: false
    property bool fcitxRunning: false

    // Keyboard state
    property string kbLayout: "us"
    property string kbVariant: ""
    property string kbOptions: ""
    property int repeatDelay: 600
    property int repeatRate: 25

    // Mouse & Touchpad state
    property real mouseSensitivity: 0.0
    property string accelProfile: "adaptive" // "adaptive" | "flat"
    property var touchpads: [] // [{ name, sensitivity }]
    property bool touchpadNaturalScroll: false
    property bool touchpadTapToClick: true
    property bool touchpadDisableWhileTyping: true
    property real touchpadScrollFactor: 1.0

    // XKB metadata & visual keymap
    property var availableLayouts: []
    property var switchOptions: [
        { id: "", label: "None" },
        { id: "grp:alt_shift_toggle", label: "Alt + Shift" },
        { id: "grp:win_space_toggle", label: "Super + Space" },
        { id: "grp:ctrl_shift_toggle", label: "Ctrl + Shift" },
        { id: "grp:caps_toggle", label: "Caps Lock" }
    ]
    property var keymapRows: []
    property string _loadedKeymapKey: ""
    property string activeTab: "keyboard" // "keyboard" | "mouse" | "tablet"

    readonly property string primaryLayout: (kbLayout.split(",")[0] || "us").trim() || "us"
    readonly property string secondaryLayout: (kbLayout.split(",")[1] || "").trim()
    readonly property string primaryVariant: (kbVariant.split(",")[0] || "").trim()

    readonly property string activeKeyboardPreset: {
        if (repeatDelay === 220 && repeatRate === 40) return "snappy";
        if (repeatDelay === 600 && repeatRate === 25) return "balanced";
        if (repeatDelay === 750 && repeatRate === 20) return "relaxed";
        return "custom";
    }

    readonly property string activeMousePreset: {
        if (Math.abs(mouseSensitivity) < 0.025 && accelProfile === "flat") return "raw";
        if (Math.abs(mouseSensitivity) < 0.025 && accelProfile === "adaptive") return "balanced";
        if (Math.abs(mouseSensitivity + 0.35) < 0.025 && accelProfile === "flat") return "precision";
        return "custom";
    }

    readonly property string _scriptPath: decodeURIComponent(
        Qt.resolvedUrl("../scripts/paithosh-input.py").toString().replace(/^file:\/\//, "")
    )

    function ensureLoaded() {
        if (loaded) {
            refreshState();
            return;
        }
        loaded = true;
        refreshState();
        if (keymapRows.length === 0) {
            loadKeymap(primaryLayout, primaryVariant);
        }
        if (availableLayouts.length === 0) {
            layoutsProc.running = true;
        }
    }

    function refreshState() {
        readProc.running = false;
        readProc.running = true;
    }

    function loadKeymap(layout, variant) {
        const lay = String(layout || primaryLayout || "us");
        const v = String(variant !== undefined ? variant : primaryVariant);
        _loadedKeymapKey = lay + ":" + v;
        keymapProc.command = ["python3", _scriptPath, "xkb-keymap", lay, v];
        keymapProc.running = false;
        keymapProc.running = true;
    }

    function variantsForLayout(layoutCode) {
        const code = String(layoutCode || "us");
        for (let i = 0; i < availableLayouts.length; ++i) {
            if (availableLayouts[i].code === code) {
                return availableLayouts[i].variants || [{ code: "", description: "Default" }];
            }
        }
        return [{ code: "", description: "Default" }];
    }

    function layoutLabelFor(layoutCode) {
        const code = String(layoutCode || "us");
        for (let i = 0; i < availableLayouts.length; ++i) {
            if (availableLayouts[i].code === code) return availableLayouts[i].description;
        }
        return code.toUpperCase();
    }

    function applyKeyboardPreset(presetId) {
        if (presetId === "snappy") {
            repeatDelay = 220;
            repeatRate = 40;
        } else if (presetId === "balanced") {
            repeatDelay = 600;
            repeatRate = 25;
        } else if (presetId === "relaxed") {
            repeatDelay = 750;
            repeatRate = 20;
        } else {
            return;
        }
        applyAll();
    }

    function applyMousePreset(presetId) {
        if (presetId === "raw") {
            mouseSensitivity = 0.0;
            accelProfile = "flat";
        } else if (presetId === "balanced") {
            mouseSensitivity = 0.0;
            accelProfile = "adaptive";
        } else if (presetId === "precision") {
            mouseSensitivity = -0.35;
            accelProfile = "flat";
        } else {
            return;
        }
        applyAll();
    }

    function setPrimaryLayout(layoutCode) {
        const sec = secondaryLayout;
        kbLayout = sec ? (layoutCode + "," + sec) : layoutCode;
        const secVar = (kbVariant.split(",")[1] || "").trim();
        kbVariant = sec ? ("" + "," + secVar) : "";
        loadKeymap(layoutCode, "");
        applyAll();
    }

    function setSecondaryLayout(layoutCode) {
        const pri = primaryLayout;
        const priVar = primaryVariant;
        const clean = String(layoutCode || "").trim();
        if (clean === "" || clean === pri) {
            kbLayout = pri;
            kbVariant = priVar;
        } else {
            kbLayout = pri + "," + clean;
            kbVariant = priVar ? (priVar + ",") : "";
        }
        applyAll();
    }

    function setPrimaryVariant(variantCode) {
        const secVar = (kbVariant.split(",")[1] || "").trim();
        const clean = String(variantCode || "").trim();
        kbVariant = secondaryLayout ? (clean + "," + secVar) : clean;
        loadKeymap(primaryLayout, clean);
        applyAll();
    }

    function setKbOptions(opts) {
        kbOptions = String(opts || "").trim();
        applyAll();
    }

    function setRepeatDelay(val) {
        repeatDelay = Math.max(150, Math.min(1000, Math.round(Number(val) || 600)));
        applyAll();
    }

    function setRepeatRate(val) {
        repeatRate = Math.max(10, Math.min(60, Math.round(Number(val) || 25)));
        applyAll();
    }

    function setMouseSensitivity(val) {
        mouseSensitivity = Math.max(-1.0, Math.min(1.0, Math.round(Number(val) * 20) / 20));
        applyAll();
    }

    function setAccelProfile(profile) {
        accelProfile = (profile === "flat") ? "flat" : "adaptive";
        applyAll();
    }

    function setTouchpadSensitivity(index, val) {
        if (index < 0 || index >= touchpads.length) return;
        const next = touchpads.slice();
        const item = Object.assign({}, next[index]);
        item.sensitivity = Math.max(-1.0, Math.min(1.0, Math.round(Number(val) * 20) / 20));
        next[index] = item;
        touchpads = next;
        applyAll();
    }

    function setTouchpadNaturalScroll(v) {
        touchpadNaturalScroll = Boolean(v);
        applyAll();
    }

    function setTouchpadTapToClick(v) {
        touchpadTapToClick = Boolean(v);
        applyAll();
    }

    function setTouchpadDisableWhileTyping(v) {
        touchpadDisableWhileTyping = Boolean(v);
        applyAll();
    }

    function setTouchpadScrollFactor(v) {
        touchpadScrollFactor = Math.max(0.2, Math.min(2.0, Math.round(Number(v) * 10) / 10));
        applyAll();
    }

    function _luaEsc(s) {
        return String(s || "").replace(/\\/g, "\\\\").replace(/"/g, '\\"');
    }

    function applyAll() {
        const prof = accelProfile === "flat" ? "flat" : "adaptive";
        if (CompositorService.isHyprland) {
            let batch =
                'hl.config({ input = { ' +
                    'kb_layout = "' + _luaEsc(kbLayout) + '", ' +
                    'kb_variant = "' + _luaEsc(kbVariant) + '", ' +
                    'kb_options = "' + _luaEsc(kbOptions) + '", ' +
                    'repeat_delay = ' + repeatDelay + ', ' +
                    'repeat_rate = ' + repeatRate + ', ' +
                    'sensitivity = ' + mouseSensitivity.toFixed(2) + ', ' +
                    'accel_profile = "' + prof + '", ' +
                    'touchpad = { ' +
                        'natural_scroll = ' + (touchpadNaturalScroll ? "true" : "false") + ', ' +
                        'tap_to_click = ' + (touchpadTapToClick ? "true" : "false") + ', ' +
                        'disable_while_typing = ' + (touchpadDisableWhileTyping ? "true" : "false") + ', ' +
                        'scroll_factor = ' + touchpadScrollFactor.toFixed(2) + ' ' +
                    '} ' +
                '} })';
            for (let i = 0; i < touchpads.length; ++i) {
                const tp = touchpads[i];
                if (tp && tp.name) {
                    batch += '; hl.device({ name = "' + _luaEsc(tp.name) + '", sensitivity = ' + Number(tp.sensitivity || 0).toFixed(2) + ' })';
                }
            }
            Quickshell.execDetached(["hyprctl", "eval", batch]);
        }
        persistTimer.restart();
    }

    Timer {
        id: persistTimer
        interval: 180
        repeat: false
        onTriggered: {
            const payload = JSON.stringify({
                kbLayout: root.kbLayout,
                kbVariant: root.kbVariant,
                kbOptions: root.kbOptions,
                repeatDelay: root.repeatDelay,
                repeatRate: root.repeatRate,
                mouseSensitivity: root.mouseSensitivity,
                accelProfile: root.accelProfile === "flat" ? "flat" : "adaptive",
                touchpads: root.touchpads,
                touchpadNaturalScroll: root.touchpadNaturalScroll,
                touchpadTapToClick: root.touchpadTapToClick,
                touchpadDisableWhileTyping: root.touchpadDisableWhileTyping,
                touchpadScrollFactor: root.touchpadScrollFactor
            });
            writeProc.command = ["python3", root._scriptPath, "write-hypr-input", payload];
            writeProc.running = false;
            writeProc.running = true;
        }
    }

    Process {
        id: readProc
        command: ["python3", root._scriptPath, "read-hypr-input"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse((text || "").trim());
                    root.kbLayout = String(d.kbLayout || "us");
                    root.kbVariant = String(d.kbVariant || "");
                    root.kbOptions = String(d.kbOptions || "");
                    root.repeatDelay = Number(d.repeatDelay || 600);
                    root.repeatRate = Number(d.repeatRate || 25);
                    root.mouseSensitivity = Number(d.mouseSensitivity || 0.0);
                    root.accelProfile = (d.accelProfile === "flat") ? "flat" : "adaptive";
                    root.touchpads = Array.isArray(d.touchpads) ? d.touchpads : [];
                    root.touchpadNaturalScroll = Boolean(d.touchpadNaturalScroll);
                    root.touchpadTapToClick = d.touchpadTapToClick !== false;
                    root.touchpadDisableWhileTyping = d.touchpadDisableWhileTyping !== false;
                    root.touchpadScrollFactor = Number(d.touchpadScrollFactor || 1.0);
                    root.fcitxRunning = Boolean(d.fcitxRunning);
                    const targetKey = root.primaryLayout + ":" + root.primaryVariant;
                    if (root._loadedKeymapKey !== targetKey || (!keymapProc.running && root.keymapRows.length === 0)) {
                        root.loadKeymap(root.primaryLayout, root.primaryVariant);
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: layoutsProc
        command: ["python3", root._scriptPath, "xkb-layouts"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse((text || "").trim());
                    if (Array.isArray(d.layouts)) root.availableLayouts = d.layouts;
                    if (Array.isArray(d.switchOptions)) root.switchOptions = d.switchOptions;
                } catch (e) {}
            }
        }
    }

    Process {
        id: keymapProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse((text || "").trim());
                    if (Array.isArray(d.rows)) root.keymapRows = d.rows;
                } catch (e) {}
            }
        }
    }

    Process {
        id: writeProc
    }
}
