pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property bool enabled: true
    property bool capsLockEnabled: true
    property bool fcitxEnabled: true

    readonly property bool shouldWatch: enabled && (capsLockEnabled || fcitxEnabled)
    readonly property bool suppressFcitxPopup: enabled && fcitxEnabled

    signal indicatorTriggered(string kind, string label, string badge, bool active)


    onShouldWatchChanged: syncWatcher()
    onCapsLockEnabledChanged: if (shouldWatch) restartWatcher()
    onFcitxEnabledChanged: if (shouldWatch) restartWatcher()
    onSuppressFcitxPopupChanged: fcitxPopupSyncTimer.restart()

    Component.onCompleted: {
        if (BackendService.ready) {
            syncWatcher();
            fcitxPopupSyncTimer.restart();
        }
    }

    Component.onDestruction: {
        BackendService.stopWorker("input-indicator");
    }

    Connections {
        target: BackendService
        function onReadyChanged() {
            if (BackendService.ready) {
                root.syncWatcher();
                fcitxPopupSyncTimer.restart();
            }
        }
        function onBackendUpdated() {
            if (!BackendService.available) return;
            if (root.shouldWatch) root.restartWatcher();
            fcitxPopupSyncTimer.restart();
        }
    }

    function _handleLine(line) {
        const s = (line || "").trim();
        if (!s) return;
        try {
            const ev = JSON.parse(s);
            if (ev && ev.kind) {
                root.indicatorTriggered(
                    String(ev.kind),
                    String(ev.label || ""),
                    String(ev.badge || ""),
                    Boolean(ev.active)
                );
            }
        } catch (e) {
            // ignore malformed line
        }
    }

    function syncWatcher() {
        if (shouldWatch && BackendService.ready && BackendService.available) {
            if (!BackendService.isWorkerRunning("input-indicator")) {
                BackendService.startWorker(
                    "input-indicator",
                    [
                        "watch",
                        "--caps", capsLockEnabled ? "1" : "0",
                        "--fcitx", fcitxEnabled ? "1" : "0"
                    ],
                    root._handleLine
                );
            }
        } else {
            BackendService.stopWorker("input-indicator");
        }
    }

    function restartWatcher() {
        BackendService.stopWorker("input-indicator");
        restartTimer.restart();
    }

    Timer {
        id: restartTimer
        interval: 80
        repeat: false
        onTriggered: root.syncWatcher()
    }

    Timer {
        id: fcitxPopupSyncTimer
        interval: 250
        repeat: false
        onTriggered: {
            if (!BackendService.ready || !BackendService.available) return;
            Quickshell.execDetached(BackendService.internalCmd(
                "input-indicator",
                ["set-fcitx-popup", root.suppressFcitxPopup ? "false" : "true"]
            ));
        }
    }
}
