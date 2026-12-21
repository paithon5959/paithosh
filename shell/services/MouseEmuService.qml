pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property bool enabled: false
    property string preset: "balanced"

    // Physics & curves
    property string accelCurve: "s_curve"      // linear | ease_in | s_curve | exponential
    property string curveMode: "arc"           // crisp | arc | fluid
    property real baseSpeed: 260
    property real maxSpeed: 1100
    property real accelTimeMs: 420
    property real smoothness: 0.45
    property real curveStrength: 0.55
    property real scrollSpeed: 14
    property real slowMultiplier: 0.30
    property real fastMultiplier: 2.0

    // Hold modifier & keybinds
    property string modifier: "ALT"
    property string slowMod: "SHIFT"
    property string fastMod: "CTRL"
    property string keyLeft: "h"
    property string keyDown: "j"
    property string keyUp: "k"
    property string keyRight: "l"
    property string keyLeftClick: "u"
    property string keyRightClick: "o"
    property string keyMiddleClick: "i"
    property string keyScrollUp: "n"
    property string keyScrollDown: "m"

    property bool _suppressSync: false
    signal configChanged()

    function applyPreset(key) {
        _suppressSync = true;
        preset = key;
        if (key === "precise") {
            accelCurve = "ease_in";
            curveMode = "crisp";
            baseSpeed = 180;
            maxSpeed = 650;
            accelTimeMs = 520;
            smoothness = 0.25;
            curveStrength = 0.25;
            scrollSpeed = 10;
        } else if (key === "balanced") {
            accelCurve = "s_curve";
            curveMode = "arc";
            baseSpeed = 260;
            maxSpeed = 1100;
            accelTimeMs = 420;
            smoothness = 0.45;
            curveStrength = 0.55;
            scrollSpeed = 14;
        } else if (key === "fast") {
            accelCurve = "exponential";
            curveMode = "fluid";
            baseSpeed = 360;
            maxSpeed = 1700;
            accelTimeMs = 340;
            smoothness = 0.62;
            curveStrength = 0.72;
            scrollSpeed = 20;
        }
        _suppressSync = false;
        notifyConfigChanged();
    }

    function resetKeybinds() {
        _suppressSync = true;
        modifier = "ALT";
        slowMod = "SHIFT";
        fastMod = "CTRL";
        keyLeft = "h";
        keyDown = "j";
        keyUp = "k";
        keyRight = "l";
        keyLeftClick = "u";
        keyRightClick = "o";
        keyMiddleClick = "i";
        keyScrollUp = "n";
        keyScrollDown = "m";
        _suppressSync = false;
        notifyConfigChanged();
    }

    function exportConfig() {
        return {
            enabled: enabled,
            preset: preset,
            accelCurve: accelCurve,
            curveMode: curveMode,
            baseSpeed: Math.round(baseSpeed),
            maxSpeed: Math.round(maxSpeed),
            accelTimeMs: Math.round(accelTimeMs),
            smoothness: Number(smoothness.toFixed(2)),
            curveStrength: Number(curveStrength.toFixed(2)),
            scrollSpeed: Math.round(scrollSpeed),
            slowMultiplier: Number(slowMultiplier.toFixed(2)),
            fastMultiplier: Number(fastMultiplier.toFixed(2)),
            modifier: modifier,
            slowMod: slowMod,
            fastMod: fastMod,
            keyLeft: keyLeft,
            keyDown: keyDown,
            keyUp: keyUp,
            keyRight: keyRight,
            keyLeftClick: keyLeftClick,
            keyRightClick: keyRightClick,
            keyMiddleClick: keyMiddleClick,
            keyScrollUp: keyScrollUp,
            keyScrollDown: keyScrollDown
        };
    }

    function _daemonPayload() {
        return JSON.stringify({
            modifier: modifier,
            slow_mod: slowMod,
            fast_mod: fastMod,
            key_left: keyLeft,
            key_down: keyDown,
            key_up: keyUp,
            key_right: keyRight,
            key_left_click: keyLeftClick,
            key_right_click: keyRightClick,
            key_middle_click: keyMiddleClick,
            key_scroll_up: keyScrollUp,
            key_scroll_down: keyScrollDown,
            accel_curve: accelCurve,
            curve_mode: curveMode,
            base_speed: baseSpeed,
            max_speed: maxSpeed,
            accel_time_ms: accelTimeMs,
            smoothness: smoothness,
            curve_strength: curveStrength,
            scroll_speed: scrollSpeed,
            slow_multiplier: slowMultiplier,
            fast_multiplier: fastMultiplier
        });
    }

    function importConfig(obj) {
        if (!obj || typeof obj !== "object") return;
        _suppressSync = true;
        if (typeof obj.enabled === "boolean") enabled = obj.enabled;
        if (typeof obj.preset === "string") preset = obj.preset;
        if (typeof obj.accelCurve === "string") accelCurve = obj.accelCurve;
        if (typeof obj.curveMode === "string") curveMode = obj.curveMode;
        if (typeof obj.baseSpeed === "number") baseSpeed = obj.baseSpeed;
        if (typeof obj.maxSpeed === "number") maxSpeed = obj.maxSpeed;
        if (typeof obj.accelTimeMs === "number") accelTimeMs = obj.accelTimeMs;
        if (typeof obj.smoothness === "number") smoothness = obj.smoothness;
        if (typeof obj.curveStrength === "number") curveStrength = obj.curveStrength;
        if (typeof obj.scrollSpeed === "number") scrollSpeed = obj.scrollSpeed;
        if (typeof obj.slowMultiplier === "number") slowMultiplier = obj.slowMultiplier;
        if (typeof obj.fastMultiplier === "number") fastMultiplier = obj.fastMultiplier;
        if (typeof obj.modifier === "string") modifier = obj.modifier;
        if (typeof obj.slowMod === "string") slowMod = obj.slowMod;
        if (typeof obj.fastMod === "string") fastMod = obj.fastMod;
        if (typeof obj.keyLeft === "string") keyLeft = obj.keyLeft;
        if (typeof obj.keyDown === "string") keyDown = obj.keyDown;
        if (typeof obj.keyUp === "string") keyUp = obj.keyUp;
        if (typeof obj.keyRight === "string") keyRight = obj.keyRight;
        if (typeof obj.keyLeftClick === "string") keyLeftClick = obj.keyLeftClick;
        if (typeof obj.keyRightClick === "string") keyRightClick = obj.keyRightClick;
        if (typeof obj.keyMiddleClick === "string") keyMiddleClick = obj.keyMiddleClick;
        if (typeof obj.keyScrollUp === "string") keyScrollUp = obj.keyScrollUp;
        if (typeof obj.keyScrollDown === "string") keyScrollDown = obj.keyScrollDown;
        _suppressSync = false;
        syncDaemon();
        pushConfigTimer.restart();
    }

    function notifyConfigChanged() {
        if (_suppressSync) return;
        configChanged();
        pushConfigTimer.restart();
    }

    function syncDaemon() {
        if (enabled && BackendService.ready) {
            if (!daemonProc.running) {
                daemonProc.command = BackendService.internalCmd("mouse-emu", ["daemon"]);
                daemonProc.running = true;
                pushConfigTimer.restart();
            }
        } else {
            if (daemonProc.running) daemonProc.running = false;
        }
    }

    onEnabledChanged: {
        syncDaemon();
        if (!_suppressSync) configChanged();
    }

    Component.onCompleted: {
        if (BackendService.ready) syncDaemon();
    }

    Connections {
        target: BackendService
        function onReadyChanged() {
            if (BackendService.ready) root.syncDaemon();
        }
        function onBackendUpdated() {
            if (!BackendService.available) return;
            if (root.enabled) {
                daemonProc.running = false;
                restartTimer.restart();
            }
        }
    }

    Timer {
        id: restartTimer
        interval: 100
        repeat: false
        onTriggered: root.syncDaemon()
    }

    Timer {
        id: pushConfigTimer
        interval: 60
        repeat: false
        onTriggered: {
            if (daemonProc.running) {
                daemonProc.write(root._daemonPayload() + "\n");
            }
        }
    }

    Process {
        id: daemonProc
        running: false
        stdinEnabled: true
        onStarted: pushConfigTimer.restart()
    }
}
