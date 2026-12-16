import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

Scope {
    id: root

    required property var api
    required property string moduleId
    required property string moduleDir

    readonly property string dataPath: (Quickshell.env("HOME") || "") + "/.config/paithosh/appconfig/visualizer/visualizer.json"
    readonly property string cavaConfigPath: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/paithosh-visualizer-cava.conf"

    // Persistent settings
    property bool enabled: true
    property int idleSeconds: 15
    property string preset: "classic" // "classic" | "minimal" | "ambient"
    property int barCount: 64
    property real sensitivity: 1.0
    property real backdropOpacity: 0.55
    property real logoScale: 1.0
    property int rounds: 4
    property bool pauseOnFullscreen: true
    property string visibleMode: "always" // "always" | "background"

    // Live runtime state
    property bool idleArmed: false
    property bool previewActive: false
    property bool isIdle: idleMonitor.isIdle
    property bool fullscreenBlocked: false
    property bool activeWorkspaceEmpty: true
    property bool audioActive: false
    property real bassLevel: 0.0
    property real beatPunch: 0.0
    property real _bassAvg: 0.0
    property var bars: []
    property int frameTick: 0

    readonly property bool visibilityBlocked: (root.visibleMode === "background") && !root.activeWorkspaceEmpty

    // Overlay should be visible if previewing, OR if enabled + AFK + not blocked + audio is playing
    readonly property bool overlayVisible: root.previewActive || (root.enabled && root.isIdle && !root.fullscreenBlocked && !root.visibilityBlocked && root.audioActive)
    // Capture audio only when idle (and not blocked) or during live preview
    readonly property bool captureWanted: root.previewActive || (root.enabled && root.isIdle && !root.fullscreenBlocked && !root.visibilityBlocked)

    // Keep overlay instantiated briefly during fade-out
    property bool overlayMounted: false

    onOverlayVisibleChanged: {
        if (overlayVisible) {
            unmountTimer.stop();
            overlayMounted = true;
        } else {
            unmountTimer.restart();
        }
    }

    onIsIdleChanged: {
        if (isIdle && root.enabled) {
            workspaceCheckProc.running = true;
        } else {
            root.fullscreenBlocked = false;
            root.activeWorkspaceEmpty = true;
            root.audioActive = false;
            silenceHoldTimer.stop();
            root._resetSpectrum();
        }
    }

    onCaptureWantedChanged: {
        if (captureWanted) {
            root._startCava();
        } else {
            root._stopCava();
        }
    }

    function _resetSpectrum() {
        root.bassLevel = 0.0;
        root.beatPunch = 0.0;
        root._bassAvg = 0.0;
        const empty = [];
        for (let i = 0; i < root.barCount; ++i) empty.push(0.0);
        root.bars = empty;
        root.frameTick += 1;
    }

    function applyPreset(name) {
        const normalized = (name === "osu") ? "classic" : name;
        root.preset = normalized;
        if (normalized === "classic") {
            root.barCount = 64;
            root.sensitivity = 1.0;
            root.backdropOpacity = 0.55;
            root.logoScale = 1.0;
            root.rounds = 4;
        } else if (normalized === "minimal") {
            root.barCount = 48;
            root.sensitivity = 0.85;
            root.backdropOpacity = 0.30;
            root.logoScale = 0.90;
            root.rounds = 3;
        } else if (normalized === "ambient") {
            root.barCount = 80;
            root.sensitivity = 1.2;
            root.backdropOpacity = 0.72;
            root.logoScale = 1.1;
            root.rounds = 5;
        }
        saveDebounced();
        if (root.captureWanted) {
            cavaRestartTimer.restart();
        }
    }

    function resetDefaults() {
        root.enabled = true;
        root.idleSeconds = 15;
        root.pauseOnFullscreen = true;
        root.visibleMode = "always";
        applyPreset("classic");
    }

    function setSetting(key, value) {
        if (key === "enabled") root.enabled = Boolean(value);
        else if (key === "idleSeconds") {
            root.idleSeconds = Math.max(3, Math.min(600, Math.round(Number(value) || 15)));
            root._rearmIdleMonitor();
        }
        else if (key === "pauseOnFullscreen") root.pauseOnFullscreen = Boolean(value);
        else if (key === "visibleMode") root.visibleMode = (value === "background") ? "background" : "always";
        else if (key === "barCount") {
            root.barCount = Math.max(24, Math.min(96, Math.round(Number(value) || 64)));
            root.preset = "custom";
            if (root.captureWanted) cavaRestartTimer.restart();
        } else if (key === "sensitivity") {
            root.sensitivity = Math.max(0.4, Math.min(2.0, Math.round(Number(value) * 20) / 20));
            root.preset = "custom";
            if (root.captureWanted) cavaRestartTimer.restart();
        } else if (key === "backdropOpacity") {
            root.backdropOpacity = Math.max(0.0, Math.min(0.85, Math.round(Number(value) * 100) / 100));
            root.preset = "custom";
        } else if (key === "logoScale") {
            root.logoScale = Math.max(0.7, Math.min(1.3, Math.round(Number(value) * 20) / 20));
            root.preset = "custom";
        } else if (key === "rounds") {
            root.rounds = Math.max(1, Math.min(8, Math.round(Number(value) || 4)));
            root.preset = "custom";
        }
        saveDebounced();
    }

    function togglePreview() {
        root.previewActive = !root.previewActive;
    }

    function stopPreview() {
        root.previewActive = false;
    }

    function saveDebounced() {
        saveTimer.restart();
    }

    function _saveNow() {
        const payload = JSON.stringify({
            enabled: root.enabled,
            idleSeconds: root.idleSeconds,
            preset: root.preset,
            barCount: root.barCount,
            sensitivity: root.sensitivity,
            backdropOpacity: root.backdropOpacity,
            logoScale: root.logoScale,
            rounds: root.rounds,
            pauseOnFullscreen: root.pauseOnFullscreen,
            visibleMode: root.visibleMode
        }, null, 2);
        storeFile.setText(payload);
    }

    function _rearmIdleMonitor() {
        root.idleArmed = false;
        Qt.callLater(function() {
            root.idleArmed = true;
        });
    }

    function _buildCavaConfig() {
        const sens = Math.max(25, Math.min(220, Math.round(root.sensitivity * 78)));
        return [
            "[general]",
            "framerate = 60",
            "bars = " + root.barCount,
            "sensitivity = " + sens,
            "autosens = 1",
            "lower_cutoff_freq = 40",
            "higher_cutoff_freq = 14000",
            "sleep_timer = 0",
            "",
            "[smoothing]",
            "monstercat = 0",
            "waves = 0",
            "noise_reduction = 22",
            "",
            "[output]",
            "method = raw",
            "raw_target = /dev/stdout",
            "data_format = ascii",
            "ascii_max_range = 1000",
            "bar_delimiter = 59"
        ].join("\n") + "\n";
    }

    function _startCava() {
        cavaRestartTimer.stop();
        cavaConfigFile.setText(_buildCavaConfig());
        if (cavaProc.running) {
            cavaProc.running = false;
        }
        cavaLaunchTimer.restart();
    }

    function _stopCava() {
        cavaRestartTimer.stop();
        cavaLaunchTimer.stop();
        if (cavaProc.running) {
            cavaProc.running = false;
        }
        root.audioActive = false;
        silenceHoldTimer.stop();
        root._resetSpectrum();
    }

    function _parseCavaLine(line) {
        const trimmed = String(line || "").trim();
        if (trimmed === "") return;
        const parts = trimmed.split(";");
        const count = root.barCount;
        const next = new Array(count);
        let peak = 0.0;
        let bassWeighted = 0.0;
        let bassWeightTotal = 0.0;
        const bassBins = Math.max(3, Math.min(6, Math.floor(count * 0.08)));

        for (let i = 0; i < count; ++i) {
            const raw = i < parts.length ? parseInt(parts[i], 10) : 0;
            const norm = isNaN(raw) ? 0.0 : Math.max(0.0, Math.min(1.0, raw / 1000.0));
            next[i] = norm;
            if (norm > peak) peak = norm;
            if (i < bassBins) {
                const w = (bassBins - i);
                bassWeighted += norm * w;
                bassWeightTotal += w;
            }
        }

        const rawBass = bassWeightTotal > 0 ? (bassWeighted / bassWeightTotal) : 0.0;
        // Asymmetric envelope: snappy kick attack, smooth natural release
        if (rawBass > root.bassLevel) {
            root.bassLevel = root.bassLevel * 0.25 + rawBass * 0.75;
        } else {
            root.bassLevel = root.bassLevel * 0.84 + rawBass * 0.16;
        }
        const punch = Math.max(0.0, rawBass - root._bassAvg);
        root._bassAvg = root._bassAvg * 0.86 + rawBass * 0.14;
        root.beatPunch = Math.max(root.beatPunch * 0.72, Math.min(1.0, punch * 2.2));
        root.bars = next;
        root.frameTick += 1;

        if (peak > 0.018) {
            if (!root.audioActive) root.audioActive = true;
            silenceHoldTimer.restart();
        }
    }

    // Native Wayland idle monitor (zero polling).
    // IdleMonitor inherits PostReloadHook, so when hot-loaded via Instantiator/Loader
    // we must arm enabled false -> true after construction via idleArmed.
    IdleMonitor {
        id: idleMonitor
        enabled: root.idleArmed && root.enabled
        timeout: root.idleSeconds
        respectInhibitors: false
    }

    Component.onCompleted: root._rearmIdleMonitor()

    // Check active workspace window count & fullscreen state via ModuleApi when idle starts
    Process {
        id: workspaceCheckProc
        command: ["true"]
        onExited: {
            if (root.api && root.api.activeWorkspaceWindowCount) {
                const winCount = Number(root.api.activeWorkspaceWindowCount() || 0);
                root.activeWorkspaceEmpty = (winCount === 0);
                root.fullscreenBlocked = root.pauseOnFullscreen && Boolean(root.api.isFullscreenActive && root.api.isFullscreenActive());
            } else {
                root.activeWorkspaceEmpty = true;
                root.fullscreenBlocked = false;
            }
        }
    }

    FileView {
        id: cavaConfigFile
        path: root.cavaConfigPath
        blockLoading: false
    }

    Process {
        id: cavaProc
        command: ["stdbuf", "-oL", "cava", "-p", root.cavaConfigPath]
        stdout: SplitParser {
            onRead: function(data) {
                root._parseCavaLine(data);
            }
        }
    }

    Timer {
        id: cavaLaunchTimer
        interval: 40
        repeat: false
        onTriggered: {
            if (root.captureWanted) {
                cavaProc.running = true;
            }
        }
    }

    Timer {
        id: cavaRestartTimer
        interval: 220
        repeat: false
        onTriggered: {
            if (root.captureWanted) {
                root._startCava();
            }
        }
    }

    Timer {
        id: silenceHoldTimer
        interval: 1600
        repeat: false
        onTriggered: {
            root.audioActive = false;
        }
    }

    Timer {
        id: unmountTimer
        interval: 420
        repeat: false
        onTriggered: {
            if (!root.overlayVisible) {
                root.overlayMounted = false;
            }
        }
    }

    Timer {
        id: saveTimer
        interval: 250
        repeat: false
        onTriggered: root._saveNow()
    }

    FileView {
        id: storeFile
        path: root.dataPath
        blockLoading: false
        onLoaded: {
            try {
                const parsed = JSON.parse(storeFile.text() || "{}");
                if (parsed.enabled !== undefined) root.enabled = Boolean(parsed.enabled);
                if (parsed.idleSeconds !== undefined) root.idleSeconds = Math.max(3, Math.min(600, Math.round(Number(parsed.idleSeconds) || 15)));
                if (parsed.preset !== undefined) {
                    const p = String(parsed.preset || "classic");
                    root.preset = (p === "osu") ? "classic" : p;
                }
                if (parsed.barCount !== undefined) root.barCount = Math.max(24, Math.min(96, Math.round(Number(parsed.barCount) || 64)));
                if (parsed.sensitivity !== undefined) root.sensitivity = Math.max(0.4, Math.min(2.0, Number(parsed.sensitivity) || 1.0));
                if (parsed.backdropOpacity !== undefined) root.backdropOpacity = Math.max(0.0, Math.min(0.85, Number(parsed.backdropOpacity)));
                if (parsed.logoScale !== undefined) root.logoScale = Math.max(0.7, Math.min(1.3, Number(parsed.logoScale) || 1.0));
                if (parsed.rounds !== undefined) root.rounds = Math.max(1, Math.min(8, Math.round(Number(parsed.rounds) || 4)));
                if (parsed.pauseOnFullscreen !== undefined) root.pauseOnFullscreen = Boolean(parsed.pauseOnFullscreen);
                if (parsed.visibleMode !== undefined) root.visibleMode = (parsed.visibleMode === "background") ? "background" : "always";
            } catch (e) {
                // Keep defaults
            }
            root._resetSpectrum();
            root._rearmIdleMonitor();
        }
        onLoadFailed: {
            root._resetSpectrum();
        }
    }

    // Fullscreen overlay across all monitors (lazy-mounted only when visible or fading out)
    Variants {
        model: root.overlayMounted ? Quickshell.screens : []

        VisualizerOverlay {
            required property var modelData
            screen: modelData
            service: root
        }
    }

    Component.onDestruction: {
        cavaRestartTimer.stop();
        cavaLaunchTimer.stop();
        silenceHoldTimer.stop();
        unmountTimer.stop();
        saveTimer.stop();
        if (cavaProc.running) cavaProc.running = false;
        if (workspaceCheckProc.running) workspaceCheckProc.running = false;
        if (root.api) {
            if (typeof root.api.offAll === "function") root.api.offAll(root.moduleId);
            if (typeof root.api.clearStatus === "function") root.api.clearStatus(root.moduleId);
        }
    }
}
