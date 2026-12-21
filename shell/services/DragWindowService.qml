pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property bool enabled: false
    property string preset: "balanced" // snappy | balanced | relaxed | custom

    // Geometry & behavior (px)
    property int topZoneHeight: 36
    property int rightExcludeWidth: 96
    property int cornerSize: 20
    property int dragThreshold: 8
    property bool resizeEnabled: true

    property bool _suppressSync: false
    signal configChanged()

    function applyPreset(key) {
        _suppressSync = true;
        preset = key;
        if (key === "snappy") {
            topZoneHeight = 44;
            rightExcludeWidth = 80;
            cornerSize = 24;
            dragThreshold = 5;
        } else if (key === "balanced") {
            topZoneHeight = 36;
            rightExcludeWidth = 96;
            cornerSize = 20;
            dragThreshold = 8;
        } else if (key === "relaxed") {
            topZoneHeight = 28;
            rightExcludeWidth = 112;
            cornerSize = 16;
            dragThreshold = 12;
        }
        _suppressSync = false;
        notifyConfigChanged();
    }

    function exportConfig() {
        return {
            enabled: enabled,
            preset: preset,
            topZoneHeight: topZoneHeight,
            rightExcludeWidth: rightExcludeWidth,
            cornerSize: cornerSize,
            dragThreshold: dragThreshold,
            resizeEnabled: resizeEnabled
        };
    }

    function _daemonPayload() {
        return JSON.stringify({
            top_zone_height: topZoneHeight,
            right_exclude_width: rightExcludeWidth,
            corner_size: cornerSize,
            drag_threshold: dragThreshold,
            resize_enabled: resizeEnabled,
            min_width: 240,
            min_height: 160
        });
    }

    function importConfig(obj) {
        if (!obj || typeof obj !== "object") return;
        _suppressSync = true;
        if (typeof obj.enabled === "boolean") enabled = obj.enabled;
        if (typeof obj.preset === "string") preset = obj.preset;
        if (typeof obj.topZoneHeight === "number") topZoneHeight = Math.round(obj.topZoneHeight);
        if (typeof obj.rightExcludeWidth === "number") rightExcludeWidth = Math.round(obj.rightExcludeWidth);
        if (typeof obj.cornerSize === "number") cornerSize = Math.round(obj.cornerSize);
        if (typeof obj.dragThreshold === "number") dragThreshold = Math.round(obj.dragThreshold);
        if (typeof obj.resizeEnabled === "boolean") resizeEnabled = obj.resizeEnabled;
        _suppressSync = false;
        pushConfigTimer.restart();
        syncDaemon();
    }

    function notifyConfigChanged() {
        if (_suppressSync) return;
        configChanged();
        pushConfigTimer.restart();
    }

    function syncDaemon() {
        if (enabled && BackendService.ready) {
            if (!daemonProc.running) {
                daemonProc.command = BackendService.internalCmd("drag-window", ["daemon"]);
                daemonProc.running = true;
            }
        } else {
            if (daemonProc.running) daemonProc.running = false;
        }
    }

    onEnabledChanged: {
        if (enabled) pushConfigTimer.restart();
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
            const payload = root._daemonPayload();
            writeCfgProc.command = [
                "sh", "-c",
                "mkdir -p \"${XDG_CONFIG_HOME:-$HOME/.config}/paithosh\" && printf '%s' \"$1\" > \"${XDG_CONFIG_HOME:-$HOME/.config}/paithosh/drag-window.json\"",
                "sh", payload
            ];
            writeCfgProc.running = true;
        }
    }

    Process {
        id: writeCfgProc
        running: false
    }

    Process {
        id: daemonProc
        running: false
        onExited: function() {
            if (root.enabled && BackendService.ready) {
                restartTimer.interval = 1000;
                restartTimer.restart();
            }
        }
    }
}
