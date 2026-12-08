.pragma library

var SUITE = {
    id: "02_island_slots",
    title: "02. Inline IslandSlots",
    scenes: [
        {
            id: "slot.window-focus",
            title: "slotWindow (Focused Title)",
            source: "shell/components/DynamicIsland.qml",
            description: "Smooth width-leading reveal & title crossfade when focused window changes.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Focus: kitty", cmds: [{ target: "visualtest", fn: "setFocusTitle", args: ["kitty — ~/Projects/paithosh"] }], afterMs: 420 },
                { type: "action", label: "Focus: Neovim", cmds: [{ target: "visualtest", fn: "setFocusTitle", args: ["nvim DynamicIsland.qml"] }], afterMs: 420 },
                { type: "action", label: "Clear focus", cmds: [{ target: "visualtest", fn: "setFocusTitle", args: [""] }] }
            ]
        },
        {
            id: "slot.osd-volume",
            title: "slotOsd (Volume & Mute)",
            source: "shell/components/DynamicIsland.qml",
            description: "Volume bar fill animation, percentage mono readout, and mute icon transition (non-destructive).",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "slider", label: "Scrub Volume OSD (0–100%)", min: 0, max: 100, step: 5, value: 65, cmds: [{ target: "visualtest", fn: "showOsd", args: ["vol", "{val}"] }] },
                { type: "action", label: "Volume 25%", cmds: [{ target: "visualtest", fn: "showOsd", args: ["vol", "25"] }], afterMs: 360 },
                { type: "action", label: "Volume 90%", cmds: [{ target: "visualtest", fn: "showOsd", args: ["vol", "90"] }], afterMs: 360 },
                { type: "action", label: "Muted state", cmds: [{ target: "visualtest", fn: "showOsd", args: ["mute", "0"] }], afterMs: 420 }
            ]
        },
        {
            id: "slot.osd-brightness",
            title: "slotOsd (Brightness)",
            source: "shell/components/DynamicIsland.qml",
            description: "Brightness OSD slot without altering host monitor backlight.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "slider", label: "Scrub Brightness OSD (5–100%)", min: 5, max: 100, step: 5, value: 75, cmds: [{ target: "visualtest", fn: "showOsd", args: ["bright", "{val}"] }] },
                { type: "action", label: "Low Brightness 15%", cmds: [{ target: "visualtest", fn: "showOsd", args: ["bright", "15"] }], afterMs: 360 },
                { type: "action", label: "Full Brightness 100%", cmds: [{ target: "visualtest", fn: "showOsd", args: ["bright", "100"] }], afterMs: 360 }
            ]
        },
        {
            id: "slot.workspace",
            title: "slotWs (Workspace Pill)",
            source: "shell/components/DynamicIsland.qml",
            description: "Workspace badge entry and active workspace number transition.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Workspace 2", cmds: [{ target: "visualtest", fn: "showWorkspace", args: ["2"] }], afterMs: 320 },
                { type: "action", label: "Workspace 3", cmds: [{ target: "visualtest", fn: "showWorkspace", args: ["3"] }], afterMs: 320 },
                { type: "action", label: "Workspace 4", cmds: [{ target: "visualtest", fn: "showWorkspace", args: ["4"] }], afterMs: 320 },
                { type: "action", label: "Workspace 1", cmds: [{ target: "visualtest", fn: "showWorkspace", args: ["1"] }] }
            ]
        },
        {
            id: "slot.input-capslock",
            title: "slotInputIndicator (Caps Lock)",
            source: "shell/components/DynamicIsland.qml",
            description: "Caps Lock ON/OFF pill indicator.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Caps Lock ON", cmds: [{ target: "visualtest", fn: "showInputIndicator", args: ["capslock", "Caps Lock", "ON", "true"] }], afterMs: 450 },
                { type: "action", label: "Caps Lock OFF", cmds: [{ target: "visualtest", fn: "showInputIndicator", args: ["capslock", "Caps Lock", "OFF", "false"] }], afterMs: 450 }
            ]
        },
        {
            id: "slot.input-fcitx",
            title: "slotInputIndicator (Fcitx5 IM)",
            source: "shell/components/DynamicIsland.qml",
            description: "Fcitx5 input method indicator switching VN / EN / JP.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "IM → Bamboo (VN)", cmds: [{ target: "visualtest", fn: "showInputIndicator", args: ["fcitx", "Bamboo", "VN", "true"] }], afterMs: 420 },
                { type: "action", label: "IM → US Keyboard (EN)", cmds: [{ target: "visualtest", fn: "showInputIndicator", args: ["fcitx", "Keyboard", "EN", "false"] }], afterMs: 420 },
                { type: "action", label: "IM → Mozc (JP)", cmds: [{ target: "visualtest", fn: "showInputIndicator", args: ["fcitx", "Mozc", "JP", "true"] }], afterMs: 420 }
            ]
        },
        {
            id: "slot.charger",
            title: "slotCharge (Power & Charging)",
            source: "shell/components/DynamicIsland.qml",
            description: "Charger plug/unplug pill feedback with wattage & percentage.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Trigger Charger Slot", cmds: [{ target: "visualtest", fn: "triggerCharger" }], afterMs: 650 }
            ]
        },
        {
            id: "slot.kde-drop-incoming",
            title: "slotKde (Drop & Incoming File)",
            source: "shell/components/DynamicIsland.qml",
            description: "KDE Connect Quick Drop outgoing & incoming file pill states.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Incoming File Received", cmds: [{ target: "visualtest", fn: "triggerKdeIncoming", args: ["~/Downloads/sample-photo.png"] }], afterMs: 600 },
                { type: "action", label: "Custom Status Tone: info", cmds: [{ target: "visualtest", fn: "setKdeStatus", args: ["true", "info", "Sending hyprland.conf..."] }], afterMs: 520 },
                { type: "action", label: "Custom Status Tone: error", cmds: [{ target: "visualtest", fn: "setKdeStatus", args: ["true", "error", "Device unreachable"] }], afterMs: 520 },
                { type: "reset", label: "Clear KDE slot", cmds: [{ target: "visualtest", fn: "setKdeStatus", args: ["false", "ok", ""] }] }
            ]
        },
        {
            id: "slot.kde-progress-remote",
            title: "slotKde (Transfer Progress)",
            source: "shell/components/DynamicIsland.qml",
            description: "Live transfer progress percentage animation inside slotKde.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Progress 15%", cmds: [{ target: "visualtest", fn: "setKdeProgress", args: ["sending", "15", "Sending archive.tar.zst"] }], afterMs: 400 },
                { type: "action", label: "Progress 60%", cmds: [{ target: "visualtest", fn: "setKdeProgress", args: ["sending", "60", "Sending archive.tar.zst"] }], afterMs: 400 },
                { type: "action", label: "Progress 100% Done", cmds: [{ target: "visualtest", fn: "setKdeProgress", args: ["done", "100", "Transfer complete"] }], afterMs: 520 },
                { type: "reset", label: "Clear slot", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "slot.reload-banner",
            title: "slotReload (Config Reload Status)",
            source: "shell/components/DynamicIsland.qml",
            description: "Post-reload success and failure inline status banner.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Show Reload Success", cmds: [{ target: "visualtest", fn: "showReloadResult", args: ["true", "Config Reloaded"] }], afterMs: 650 },
                { type: "action", label: "Show Reload Failed", cmds: [{ target: "visualtest", fn: "showReloadResult", args: ["false", "Reload Failed"] }], afterMs: 650 }
            ]
        },
        {
            id: "slot.backup-progress",
            title: "slotBackup (System & Data)",
            source: "shell/components/DynamicIsland.qml",
            description: "Inline backup progress indicator with animated percent bar.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "System Backup 25%", cmds: [{ target: "visualtest", fn: "setBackupPreview", args: ["true", "system", "25", "Snapshotting @root"] }], afterMs: 420 },
                { type: "action", label: "System Backup 75%", cmds: [{ target: "visualtest", fn: "setBackupPreview", args: ["true", "system", "75", "Verifying snapshot"] }], afterMs: 420 },
                { type: "action", label: "Data Backup 50%", cmds: [{ target: "visualtest", fn: "setBackupPreview", args: ["true", "data", "50", "Packing ~/.config"] }], afterMs: 420 },
                { type: "reset", label: "Stop backup preview", cmds: [{ target: "visualtest", fn: "setBackupPreview", args: ["false", "system", "0", ""] }] }
            ]
        },
        {
            id: "slot.package-update",
            title: "slotPkgUpdate (Updates & Events)",
            source: "shell/components/DynamicIsland.qml",
            description: "Available package updates badge and transient status event.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Show 12 Updates Available", cmds: [{ target: "visualtest", fn: "setPackageUpdates", args: ["12"] }], afterMs: 520 },
                { type: "action", label: "Trigger Status Event (info)", cmds: [{ target: "visualtest", fn: "setPackageStatusEvent", args: ["Updating 12 packages...", "info", "true"] }], afterMs: 520 },
                { type: "action", label: "Trigger Status Event (ok)", cmds: [{ target: "visualtest", fn: "setPackageStatusEvent", args: ["System updated", "ok", "true"] }], afterMs: 520 },
                { type: "reset", label: "Clear updates", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "slot.screen-record",
            title: "slotScreenRecord (Timer Pill)",
            source: "shell/components/DynamicIsland.qml",
            description: "Live recording dot, elapsed MM:SS mono timer, and stopping phase without running wf-recorder.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Start Recording (00:05)", cmds: [{ target: "visualtest", fn: "setScreenRecordPreview", args: ["recording", "5"] }], afterMs: 1200 },
                { type: "action", label: "Stopping phase", cmds: [{ target: "visualtest", fn: "setScreenRecordPreview", args: ["stopping", "7"] }], afterMs: 480 },
                { type: "reset", label: "Return to idle", cmds: [{ target: "visualtest", fn: "setScreenRecordPreview", args: ["idle", "0"] }] }
            ]
        },
        {
            id: "slot.vpn-module-notif",
            title: "slotVpn + slotModuleStatus + slotNotif",
            source: "shell/components/DynamicIsland.qml",
            description: "Inline VPN tunnel pill, ModuleApi inline status pill, and unread Notification badge.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Activate VPN Pill (wg-tokyo)", cmds: [{ target: "visualtest", fn: "setVpnPreview", args: ["wg-tokyo"] }], afterMs: 480 },
                { type: "action", label: "Show Module Status (info)", cmds: [{ target: "visualtest", fn: "setModuleStatus", args: ["vtest", "Indexing 64%", "info", "0.64"] }], afterMs: 480 },
                { type: "action", label: "Enable Notification Badge", cmds: [{ target: "visualtest", fn: "setNotifBadge", args: ["true"] }], afterMs: 480 },
                { type: "reset", label: "Clear all inline slots", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        }
    ]
};
