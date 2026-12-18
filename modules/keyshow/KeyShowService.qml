import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root

    required property var api
    required property string moduleId
    required property string moduleDir

    // Persistent settings
    property bool enabled: false
    property string preset: "compact" // "compact" | "streamer" | "minimal"
    property string anchor: "bottom"  // "bottom" | "top" | "left" | "right"
    property int margin: 28
    property int timeoutMs: 1500
    property int maxWidth: 560
    property int fontSize: 18
    property bool showModifiers: true

    // Runtime state
    property bool permissionDenied: false
    property bool grantingAccess: false
    property string grantError: ""
    property int deviceCount: 0
    property bool previewActive: false
    property var keyItems: [] // [{ id, label, special }]
    property int _nextKeyId: 1
    property bool _configLoaded: false

    signal grantFinished(bool ok, string errorText)

    readonly property bool overlayVisible: root.keyItems.length > 0
    property bool overlayMounted: false

    onOverlayVisibleChanged: {
        if (overlayVisible) {
            unmountTimer.stop();
            overlayMounted = true;
        } else {
            unmountTimer.restart();
        }
    }

    onEnabledChanged: {
        if (!root._configLoaded) return;
        root.saveConfig();
        if (root.enabled) {
            root.startMonitor();
        } else {
            root.stopMonitor();
            root.clearKeys();
        }
    }

    onShowModifiersChanged: {
        if (!root._configLoaded) return;
        root.saveConfig();
        if (root.enabled && !root.permissionDenied) {
            root.restartMonitor();
        }
    }

    function applyPreset(name) {
        root.preset = name;
        if (name === "compact") {
            root.fontSize = 18;
            root.timeoutMs = 1500;
            root.maxWidth = 560;
            root.margin = 28;
        } else if (name === "streamer") {
            root.fontSize = 24;
            root.timeoutMs = 2200;
            root.maxWidth = 760;
            root.margin = 44;
        } else if (name === "minimal") {
            root.fontSize = 14;
            root.timeoutMs = 1000;
            root.maxWidth = 420;
            root.margin = 18;
        }
        root.saveConfig();
    }

    function pushKey(label, special) {
        if (!label || label.length === 0) return;
        const next = root.keyItems.slice();
        next.push({
            id: root._nextKeyId++,
            label: String(label),
            special: !!special
        });
        // Keep a sane upper bound matching maxWidth (~16..40 tokens)
        const maxTokens = Math.max(8, Math.floor(root.maxWidth / Math.max(18, root.fontSize * 1.4)));
        while (next.length > maxTokens) {
            next.shift();
        }
        root.keyItems = next;
        clearTimer.restart();
    }

    function clearKeys() {
        clearTimer.stop();
        if (root.keyItems.length > 0) {
            root.keyItems = [];
        }
    }

    function triggerPreview() {
        root.previewActive = true;
        root.clearKeys();
        previewSeqIndex = 0;
        previewTimer.restart();
    }

    function stopPreview() {
        root.previewActive = false;
        previewTimer.stop();
        root.clearKeys();
    }

    property int previewSeqIndex: 0
    readonly property var previewSequence: [
        { label: "Super", special: true },
        { label: "Shift", special: true },
        { label: "K", special: false },
        { label: "Space", special: true },
        { label: "h", special: false },
        { label: "i", special: false },
        { label: "Enter", special: true }
    ]

    Timer {
        id: previewTimer
        interval: 220
        repeat: true
        onTriggered: {
            if (root.previewSeqIndex >= root.previewSequence.length) {
                previewTimer.stop();
                root.previewActive = false;
                return;
            }
            const item = root.previewSequence[root.previewSeqIndex++];
            root.pushKey(item.label, item.special);
        }
    }

    Timer {
        id: clearTimer
        interval: Math.max(300, root.timeoutMs)
        repeat: false
        onTriggered: root.clearKeys()
    }

    Timer {
        id: unmountTimer
        interval: 460
        repeat: false
        onTriggered: {
            if (!root.overlayVisible) {
                root.overlayMounted = false;
            }
        }
    }

    function _monitorCommand() {
        const dir = String(root.moduleDir || "").replace(/^file:\/\//, "");
        const script = dir + "/scripts/paithosh-keyshow.py";
        const cmd = ["python3", script];
        if (!root.showModifiers) cmd.push("--no-modifiers");
        return cmd;
    }

    function startMonitor() {
        if (monitorProc.running) return;
        root.permissionDenied = false;
        monitorProc.command = root._monitorCommand();
        monitorProc.running = true;
    }

    function stopMonitor() {
        if (monitorProc.running) {
            monitorProc.running = false;
        }
    }

    function restartMonitor() {
        stopMonitor();
        if (root.enabled) {
            restartTimer.restart();
        }
    }

    Timer {
        id: restartTimer
        interval: 80
        repeat: false
        onTriggered: {
            if (root.enabled) root.startMonitor();
        }
    }

    function grantInputAccess(password) {
        if (root.grantingAccess) return;
        const user = Quickshell.env("USER") || "";
        if (!user) return;
        if (!password || String(password).length === 0) {
            root.grantError = "Password cannot be empty";
            root.grantFinished(false, root.grantError);
            return;
        }
        root.grantError = "";
        root.grantingAccess = true;
        grantProc.command = [
            "sudo", "-S", "-k", "-p", "", "sh", "-c",
            "usermod -aG input \"$1\" && (command -v setfacl >/dev/null 2>&1 && setfacl -m \"u:$1:r\" /dev/input/event* || true)",
            "sh", user
        ];
        grantProc.stdinEnabled = true;
        grantProc.running = true;
        grantProc.write(String(password) + "\n");
        grantProc.stdinEnabled = false;
    }

    Process {
        id: grantProc
        onExited: function(code) {
            root.grantingAccess = false;
            if (code === 0) {
                root.permissionDenied = false;
                root.grantError = "";
                root.grantFinished(true, "");
                if (root.enabled) root.restartMonitor();
            } else {
                root.grantError = "Authentication failed. Check your password and try again.";
                root.grantFinished(false, root.grantError);
            }
        }
    }

    Process {
        id: monitorProc
        stdout: SplitParser {
            onRead: function(line) {
                const raw = (line || "").trim();
                if (!raw) return;
                try {
                    const msg = JSON.parse(raw);
                    if (msg.type === "key") {
                        root.pushKey(msg.label, msg.special);
                    } else if (msg.type === "ready") {
                        root.permissionDenied = false;
                        root.deviceCount = msg.devices || 0;
                    } else if (msg.type === "error" && msg.code === "permission_denied") {
                        root.permissionDenied = true;
                    }
                } catch (e) {}
            }
        }
    }

    function loadConfig() {
        if (!root.api || !root.api.readConfig) {
            root._configLoaded = true;
            return;
        }
        const defaults = {
            enabled: false,
            preset: "compact",
            anchor: "bottom",
            margin: 28,
            timeoutMs: 1500,
            maxWidth: 560,
            fontSize: 18,
            showModifiers: true
        };
        root.api.readConfig(root.moduleId, defaults, function(data, ok) {
            if (ok && data) {
                if (data.enabled !== undefined) root.enabled = !!data.enabled;
                if (data.preset) root.preset = String(data.preset);
                if (data.anchor) root.anchor = String(data.anchor);
                if (data.margin !== undefined) root.margin = Number(data.margin);
                if (data.timeoutMs !== undefined) root.timeoutMs = Number(data.timeoutMs);
                if (data.maxWidth !== undefined) root.maxWidth = Number(data.maxWidth);
                if (data.fontSize !== undefined) root.fontSize = Number(data.fontSize);
                if (data.showModifiers !== undefined) root.showModifiers = !!data.showModifiers;
            }
            root._configLoaded = true;
            if (root.enabled) {
                root.startMonitor();
            }
        });
    }

    function saveConfig() {
        if (!root._configLoaded || !root.api || !root.api.writeConfig) return;
        root.api.writeConfig(root.moduleId, {
            enabled: root.enabled,
            preset: root.preset,
            anchor: root.anchor,
            margin: root.margin,
            timeoutMs: root.timeoutMs,
            maxWidth: root.maxWidth,
            fontSize: root.fontSize,
            showModifiers: root.showModifiers
        });
    }

    Variants {
        model: root.overlayMounted ? Quickshell.screens : []

        KeyShowOverlay {
            required property var modelData
            screen: modelData
            service: root
        }
    }

    Component.onCompleted: {
        root.loadConfig();
    }

    Component.onDestruction: {
        previewTimer.stop();
        clearTimer.stop();
        unmountTimer.stop();
        restartTimer.stop();
        stopMonitor();
        if (grantProc.running) grantProc.running = false;
        if (root.api && root.api.offAll) root.api.offAll(root.moduleId);
    }
}
