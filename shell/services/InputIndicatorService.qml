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
        syncWatcher();
        fcitxPopupSyncTimer.restart();
    }

    Connections {
        target: BackendService
        function onReadyChanged() {
            if (BackendService.ready) root.syncWatcher();
        }
        function onBackendUpdated() {
            if (!BackendService.available) return;
            if (root.shouldWatch) root.restartWatcher();
            fcitxPopupSyncTimer.restart();
        }
    }

    function syncWatcher() {
        if (shouldWatch && BackendService.ready) {
            if (!watchProc.running) {
                watchProc.command = BackendService.cmd(
                    "input-indicator",
                    [
                        "watch",
                        "--caps", capsLockEnabled ? "1" : "0",
                        "--fcitx", fcitxEnabled ? "1" : "0"
                    ]
                );
                watchProc.running = true;
            }
        } else {
            if (watchProc.running) watchProc.running = false;
        }
    }

    function restartWatcher() {
        if (watchProc.running) watchProc.running = false;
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
            if (!BackendService.ready) {
                fcitxPopupSyncTimer.restart();
                return;
            }
            if (fcitxPopupProc.running) fcitxPopupProc.running = false;
            fcitxPopupProc.command = BackendService.cmd(
                "input-indicator",
                ["set-fcitx-popup", root.suppressFcitxPopup ? "false" : "true"]
            );
            fcitxPopupProc.running = true;
        }
    }

    Process {
        id: watchProc
        running: false
        stdout: SplitParser {
            onRead: (line) => {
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
        }
    }

    Process {
        id: fcitxPopupProc
        running: false
    }
}
