pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications

Singleton {
    id: root

    property bool dnd: false
    property bool deviceNotifications: true
    property bool previewNotifActive: false
    property int nextPreviewId: 1000
    property var historyList: []
    property var activeToast: null
    property var _lastDeviceEventMs: ({})
    property var _usbCache: ({})

    readonly property int unreadCount: historyList.length
    readonly property bool hasUnreadBadge: previewNotifActive || (!dnd && unreadCount > 0)

    signal kdeIncomingFile(string title, string detail, bool finished, string filePath, var notifObj)

    NotificationServer {
        id: server
        keepOnReload: true
        bodySupported: true
        actionsSupported: true
        onNotification: function(notif) {
            notif.tracked = true;
            const entry = {
                id: "n-" + notif.id + "-" + Date.now(),
                appName: notif.appName || "System",
                desktopEntry: notif.desktopEntry || "",
                appIcon: root.resolveAppIcon(notif.appIcon, notif.desktopEntry, notif.appName),
                summary: notif.summary || "Notification",
                body: notif.body || "",
                timeText: "now",
                notifObj: notif
            };
            root.historyList = [entry].concat(root.historyList).slice(0, 30);
            const appLower = (entry.appName + " " + entry.desktopEntry).toLowerCase();
            if (!notif.lastGeneration && appLower.indexOf("kde") !== -1 && appLower.indexOf("connect") !== -1) {
                const combined = (entry.summary + " " + entry.body).toLowerCase();
                if (/receiv|transfer|incoming|saved|shared|file:\/\//.test(combined)) {
                    const isFinished = !/receiving|in progress|transferring/.test(combined);
                    let parsedPath = "";
                    const rawText = (entry.body || "") + " " + (entry.summary || "");
                    const uriMatch = rawText.match(/file:\/\/[^\s"'<>]+/i);
                    if (uriMatch) {
                        let p = uriMatch[0].replace(/^file:\/\//i, "");
                        try { p = decodeURIComponent(p); } catch (e) {}
                        parsedPath = p;
                    } else {
                        const absMatch = rawText.match(/\/(?:home|tmp|run|media|mnt)\/[^\s"'<>]+/);
                        if (absMatch) parsedPath = absMatch[0];
                    }
                    root.kdeIncomingFile(entry.summary, entry.body, isFinished, parsedPath, notif);
                }
            }
            if (!root.dnd && !notif.lastGeneration) {
                root.activeToast = entry;
                toastExpireTimer.interval = 4500;
                toastExpireTimer.restart();
                if (!(LockService.locked && LockService.silentMode)) {
                    SoundService.playNotify();
                }
            }
        }
    }

    Timer {
        id: toastExpireTimer
        interval: 4500
        repeat: false
        onTriggered: root.activeToast = null
    }

    function dismissToast() {
        toastExpireTimer.stop();
        activeToast = null;
    }

    function pauseToastTimer() {
        if (activeToast && toastExpireTimer.running) {
            toastExpireTimer.stop();
        }
    }

    function resumeToastTimer() {
        if (activeToast) {
            toastExpireTimer.interval = 2500;
            toastExpireTimer.restart();
        }
    }

    function activateToast() {
        if (activeToast) {
            activateNotification(activeToast);
        }
    }

    function activateNotification(entry) {
        if (!entry) return;
        if (entry.notifObj && entry.notifObj.actions) {
            const actions = entry.notifObj.actions;
            for (let i = 0; i < actions.length; ++i) {
                if (actions[i] && actions[i].identifier === "default") {
                    try { actions[i].invoke(); } catch (e) {}
                    break;
                }
            }
        }
        CompositorService.focusWindowByApp(entry.appName, entry.desktopEntry, entry.summary);
        dismissToast();
    }

    function dismissById(id) {
        const next = [];
        for (let i = 0; i < historyList.length; ++i) {
            const item = historyList[i];
            if (item.id === id) {
                if (item.notifObj) {
                    try { item.notifObj.dismiss(); } catch (e) {}
                }
                continue;
            }
            next.push(item);
        }
        historyList = next;
        if (activeToast && activeToast.id === id) dismissToast();
    }

    function clearAll() {
        for (let i = 0; i < historyList.length; ++i) {
            const item = historyList[i];
            if (item.notifObj) {
                try { item.notifObj.dismiss(); } catch (e) {}
            }
        }
        historyList = [];
        dismissToast();
        previewNotifActive = false;
    }

    function resolveAppIcon(appIcon, desktopEntry, appName) {
        const tryPath = (name) => {
            if (!name) return "";
            const p = Quickshell.iconPath(name, true);
            if (p !== "") return p;
            if (name.indexOf("/") === 0 || name.indexOf("file://") === 0) return name;
            return "";
        };

        let resolved = tryPath(String(appIcon || "").trim());
        if (resolved !== "") return resolved;

        const desk = String(desktopEntry || "").trim().toLowerCase().replace(/\.desktop$/, "");
        const app = String(appName || "").trim().toLowerCase();
        const entries = DesktopEntries.applications ? DesktopEntries.applications.values : [];
        if (entries) {
            for (let i = 0; i < entries.length; ++i) {
                const e = entries[i];
                if (!e || !e.icon) continue;
                const eid = String(e.id || "").toLowerCase().replace(/\.desktop$/, "");
                const ename = String(e.name || "").toLowerCase();
                if ((desk !== "" && eid === desk) || (app !== "" && (ename === app || eid === app))) {
                    resolved = tryPath(e.icon);
                    if (resolved !== "") return resolved;
                }
            }
        }

        if (desk !== "") {
            resolved = tryPath(desk);
            if (resolved !== "") return resolved;
        }
        return app !== "" ? tryPath(app) : "";
    }

    function pushSystemNotification(appName, summary, body, svgIcon, sfxKind) {
        nextPreviewId += 1;
        const entry = {
            id: "sys-" + nextPreviewId + "-" + Date.now(),
            appName: appName || "System",
            desktopEntry: "",
            appIcon: "",
            svgIcon: svgIcon || "bell",
            hideOpen: true,
            summary: summary || "Notification",
            body: body || "",
            timeText: "now",
            notifObj: null
        };
        historyList = [entry].concat(historyList).slice(0, 30);
        if (!dnd) {
            activeToast = entry;
            toastExpireTimer.interval = 4500;
            toastExpireTimer.restart();
            if (!(LockService.locked && LockService.silentMode)) {
                if (sfxKind === "usb-plug") SoundService.playUsbPlug();
                else if (sfxKind === "usb-unplug") SoundService.playUsbUnplug();
                else SoundService.playNotify();
            }
        }
    }

    function _cleanUdevName(raw) {
        const s = String(raw || "").replace(/_/g, " ").replace(/\s+/g, " ").trim();
        if (!s || /^[0-9a-fA-F]{4}$/.test(s)) return "";
        return s;
    }

    function _classifyUsbDevice(props, displayName) {
        const ifaces = String(props.ID_USB_INTERFACES || "");
        const lower = displayName.toLowerCase();
        if (props.ID_INPUT_TABLET === "1" || /tablet|wacom|huion|xp-?pen|ugtablet|gaomon|veikk|ipad/.test(lower)) {
            return { category: "Tablet", icon: "tablet" };
        }
        if (props.ID_MTP_DEVICE === "1" || /phone|android|iphone|pixel|xiaomi|samsung/.test(lower)) {
            return { category: "Mobile Device", icon: "smartphone" };
        }
        if (ifaces.indexOf(":08") !== -1 || /flash|storage|mass|ssd|card reader|thumb/.test(lower)) {
            return { category: "USB Storage", icon: "hard-drive" };
        }
        if (ifaces.indexOf(":01") !== -1 || /audio|headset|headphone|mic|dac|speaker/.test(lower)) {
            return { category: "Audio Device", icon: "headphones" };
        }
        if (ifaces.indexOf(":030101:") !== -1 || /keyboard/.test(lower)) {
            return { category: "Keyboard", icon: "keyboard" };
        }
        if (ifaces.indexOf(":030102:") !== -1 || /mouse|deathadder|viper|trackball/.test(lower)) {
            return { category: "Mouse", icon: "pointer" };
        }
        return { category: "USB Device", icon: "usb" };
    }

    function _parseUdevBlock(block) {
        const lines = String(block || "").split("\n");
        const props = ({});
        for (let i = 0; i < lines.length; ++i) {
            const s = lines[i].trim();
            const eq = s.indexOf("=");
            if (eq > 0) props[s.slice(0, eq)] = s.slice(eq + 1);
        }
        return props;
    }

    function _buildUsbInfo(props) {
        const vendor = _cleanUdevName(props.ID_VENDOR_FROM_DATABASE || props.ID_VENDOR);
        const model = _cleanUdevName(props.ID_MODEL_FROM_DATABASE || props.ID_MODEL);
        let displayName = model;
        if (vendor && model) {
            displayName = model.toLowerCase().indexOf(vendor.toLowerCase()) === 0 ? model : (vendor + " " + model);
        } else if (vendor) {
            displayName = vendor;
        }
        const cls = _classifyUsbDevice(props, displayName);
        return { name: displayName, icon: cls.icon };
    }

    function _handleUdevEvent(props) {
        if (!deviceNotifications || !props) return;
        const action = props.ACTION || "";
        if (props.DEVTYPE !== "usb_device" || (action !== "add" && action !== "remove")) return;

        // Skip pure USB hubs (interface class 09)
        const ifaces = String(props.ID_USB_INTERFACES || "");
        if (ifaces !== "" && /^(:09[0-9a-fA-F]{4})+:$/.test(ifaces)) return;

        const devKey = props.DEVPATH || props.DEVNAME || props.PRODUCT || "";
        const dedupKey = devKey + ":" + action;
        const now = Date.now();
        if (_lastDeviceEventMs[dedupKey] && (now - _lastDeviceEventMs[dedupKey]) < 1500) return;
        _lastDeviceEventMs[dedupKey] = now;

        let info = _buildUsbInfo(props);
        if (action === "add") {
            if (devKey && info.name) _usbCache[devKey] = info;
        } else if (action === "remove") {
            const cached = devKey ? _usbCache[devKey] : null;
            if (cached) {
                if (!info.name) info = cached;
                delete _usbCache[devKey];
            }
        }

        const displayName = info.name || "USB Device";
        const summary = action === "add" ? "Device connected" : "Device disconnected";
        pushSystemNotification("Devices", summary, displayName, info.icon, action === "add" ? "usb-plug" : "usb-unplug");
    }

    Process {
        id: usbSeedProc
        command: ["sh", "-c", "for d in /sys/bus/usb/devices/[0-9]*-[0-9]*; do [ -f \"$d/idProduct\" ] && udevadm info -q property -p \"$d\" && printf '\\n'; done"]
        running: root.deviceNotifications
        stdout: SplitParser {
            splitMarker: "\n\n"
            onRead: function(block) {
                const props = root._parseUdevBlock(block);
                if (props.DEVTYPE !== "usb_device" || !props.DEVPATH) return;
                const info = root._buildUsbInfo(props);
                if (info.name) root._usbCache[props.DEVPATH] = info;
            }
        }
    }

    Process {
        id: usbMonitorProc
        command: ["udevadm", "monitor", "--udev", "--property", "--subsystem-match=usb"]
        running: root.deviceNotifications
        stdout: SplitParser {
            splitMarker: "\n\n"
            onRead: function(block) {
                const props = root._parseUdevBlock(block);
                if (Object.keys(props).length > 0) {
                    root._handleUdevEvent(props);
                }
            }
        }
        onExited: function() {
            if (root.deviceNotifications) usbRestartTimer.restart();
        }
    }

    Timer {
        id: usbRestartTimer
        interval: 2000
        repeat: false
        onTriggered: {
            if (root.deviceNotifications && !usbMonitorProc.running) {
                usbMonitorProc.running = true;
            }
        }
    }

    function pushPreviewNotification(appName, summary, body) {
        nextPreviewId += 1;
        const entry = {
            id: "preview-" + nextPreviewId,
            appName: appName || "Hyprland",
            appIcon: root.resolveAppIcon("", "", appName),
            summary: summary || "Screenshot saved",
            body: body || "~/Pictures/Screenshots/2026-11-18.png",
            timeText: "now",
            notifObj: null
        };
        historyList = [entry].concat(historyList).slice(0, 30);
        if (!dnd) {
            activeToast = entry;
            toastExpireTimer.interval = 4500;
            toastExpireTimer.restart();
        }
    }

    function togglePreviewNotif() {
        previewNotifActive = !previewNotifActive;
    }
}
