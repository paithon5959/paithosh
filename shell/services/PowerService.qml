pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Services.UPower

Singleton {
    id: root

    readonly property var bat: UPower.displayDevice
    readonly property bool hasBattery: bat !== null && bat.isPresent
    property int fallbackPct: 84
    property bool fallbackCharging: false
    property bool initialized: false
    property bool lastCharging: false
    property bool lastLowBatteryAlert: false
    property double _lastLowBatSfxMs: 0

    readonly property int batteryPct: hasBattery ? Math.round(bat.percentage * 100) : fallbackPct
    readonly property bool charging: hasBattery ? !UPower.onBattery : fallbackCharging
    readonly property int chargeWatts: (hasBattery && typeof bat.energyRate === "number") ? Math.round(Math.abs(bat.energyRate)) : 0
    readonly property int healthPct: (hasBattery && bat.healthSupported) ? Math.round(bat.healthPercentage) : 96
    readonly property bool lowBatteryAlert: hasBattery && !charging && batteryPct <= 15

    readonly property string timeRemaining: {
        if (!hasBattery) return "3h 42m remaining";
        const secs = charging ? bat.timeToFull : bat.timeToEmpty;
        if (!secs || secs <= 0) return charging ? "Charging (AC)" : "On Battery";
        const h = Math.floor(secs / 3600);
        const m = Math.floor((secs % 3600) / 60);
        return h + "h " + m + "m " + (charging ? "to full" : "remaining");
    }

    readonly property bool powerProfilesAvailable: typeof PowerProfiles !== "undefined" && PowerProfiles !== null
    readonly property bool hasPerformanceProfile: powerProfilesAvailable && Boolean(PowerProfiles.hasPerformanceProfile)

    readonly property string powerProfileKey: {
        if (powerProfilesAvailable) {
            if (PowerProfiles.profile === PowerProfile.PowerSaver) return "power-saver";
            if (PowerProfiles.profile === PowerProfile.Performance) return "performance";
        }
        return "balanced";
    }

    readonly property string powerProfile: {
        if (powerProfileKey === "power-saver") return "Power save";
        if (powerProfileKey === "performance") return "Performance";
        return "Balanced";
    }

    readonly property var powerProfileInfo: {
        if (powerProfileKey === "power-saver") {
            return {
                summary: "Caps peak CPU boost and prioritizes battery longevity and quiet thermals.",
                metrics: [
                    { label: "Battery life", ratio: 0.92, tag: "High" },
                    { label: "CPU boost", ratio: 0.30, tag: "Capped" },
                    { label: "Thermal & fan", ratio: 0.22, tag: "Quiet" }
                ]
            };
        }
        if (powerProfileKey === "performance") {
            return {
                summary: "Unlocks sustained peak clocks and thermal headroom for heavy workloads.",
                metrics: [
                    { label: "Battery life", ratio: 0.28, tag: "Lower" },
                    { label: "CPU boost", ratio: 0.96, tag: "Max" },
                    { label: "Thermal & fan", ratio: 0.88, tag: "Active" }
                ]
            };
        }
        return {
            summary: "Scales CPU frequency on demand to balance responsiveness and power draw.",
            metrics: [
                { label: "Battery life", ratio: 0.62, tag: "Adaptive" },
                { label: "CPU boost", ratio: 0.65, tag: "On-demand" },
                { label: "Thermal & fan", ratio: 0.50, tag: "Moderate" }
            ]
        };
    }

    signal chargerChanged(bool charging, int pct, int watts)
    signal sessionActionRequested(string action)

    onChargingChanged: {
        if (!initialized) {
            lastCharging = charging;
            initialized = true;
            return;
        }
        if (charging !== lastCharging) {
            lastCharging = charging;
            if (charging) SoundService.playPowerPlug();
            else SoundService.playPowerUnplug();
            chargerChanged(charging, batteryPct, chargeWatts);
        }
    }

    onLowBatteryAlertChanged: {
        if (!initialized) {
            lastLowBatteryAlert = lowBatteryAlert;
            return;
        }
        if (lowBatteryAlert && !lastLowBatteryAlert) {
            const now = Date.now();
            if (now - _lastLowBatSfxMs > 60000) {
                _lastLowBatSfxMs = now;
                SoundService.playBatteryLow();
            }
        }
        lastLowBatteryAlert = lowBatteryAlert;
    }

    Timer {
        interval: 800
        running: true
        repeat: false
        onTriggered: {
            root.lastCharging = root.charging;
            root.lastLowBatteryAlert = root.lowBatteryAlert;
            root.initialized = true;
        }
    }

    function triggerPreviewCharger() {
        fallbackCharging = !fallbackCharging;
        if (fallbackCharging) SoundService.playPowerPlug();
        else SoundService.playPowerUnplug();
        chargerChanged(fallbackCharging, batteryPct, chargeWatts);
    }

    function setPowerProfile(mode) {
        if (!powerProfilesAvailable) return;
        const norm = String(mode || "").trim().toLowerCase();
        if (norm === "power-saver" || norm === "power save" || norm === "power saver") {
            PowerProfiles.profile = PowerProfile.PowerSaver;
        } else if (norm === "performance" && hasPerformanceProfile) {
            PowerProfiles.profile = PowerProfile.Performance;
        } else {
            PowerProfiles.profile = PowerProfile.Balanced;
        }
    }

    function cyclePowerProfile() {
        if (!powerProfilesAvailable) return;
        if (powerProfileKey === "power-saver") setPowerProfile("balanced");
        else if (powerProfileKey === "balanced" && hasPerformanceProfile) setPowerProfile("performance");
        else setPowerProfile("power-saver");
    }

    function executeAction(action) {
        if (action === "Lock") {
            LockService.lock();
        } else if (action === "Logout" || action === "Reboot" || action === "Shutdown") {
            sessionActionRequested(action);
        }
    }

    function closeOpenWindows() {
        Quickshell.execDetached([
            "sh", "-c",
            "if [ -n \"$HYPRLAND_INSTANCE_SIGNATURE\" ] && command -v hyprctl >/dev/null; then "
                + "batch=$(hyprctl clients 2>/dev/null | awk '/^Window / {printf \"dispatch closewindow address:0x%s;\", $2}'); "
                + "if [ -n \"$batch\" ]; then hyprctl --batch \"$batch\" >/dev/null 2>&1; fi; "
                + "fi"
        ]);
    }

    function runSessionCommand(action) {
        const key = String(action || "").toLowerCase();
        if (key === "logout") {
            Quickshell.execDetached(["sh", "-c", "command -v hyprctl >/dev/null && hyprctl dispatch exit || loginctl terminate-user \"$USER\""]);
        } else if (key === "reboot" || key === "restart") {
            Quickshell.execDetached(["systemctl", "reboot"]);
        } else if (key === "shutdown" || key === "poweroff") {
            Quickshell.execDetached(["systemctl", "poweroff"]);
        }
    }
}
