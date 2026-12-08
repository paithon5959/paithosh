.pragma library

var SUITE = {
    id: "06_island_apps",
    title: "06. Attached & Detached Apps",
    scenes: [
        {
            id: "app.files-navigation-views",
            title: "FilesView (Sidebar & File Grid)",
            source: "shell/components/FilesView.qml",
            description: "Opens FilesView in sandbox HOME with seeded Documents, Pictures, and Downloads.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open FilesView", cmds: [{ target: "visualtest", fn: "openIslandApp", args: ["files"] }], afterMs: 540 },
                { type: "assert", label: "Verify islandApp === files", prop: "islandApp", expect: "files", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "reset", label: "Collapse FilesView", cmds: [{ target: "visualtest", fn: "openIslandApp", args: [""] }] }
            ]
        },
        {
            id: "app.files-modals-and-shake",
            title: "FilesView (Detach & Resize)",
            source: "shell/components/FilesView.qml",
            description: "Detaches FilesView into Tier-4 FloatingWindow and verifies clean re-attach.",
            steps: [
                { type: "setup", label: "Open FilesView", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "openIslandApp", args: ["files"] }], afterMs: 480 },
                { type: "action", label: "Detach Files → FloatingWindow", cmds: [{ target: "visualtest", fn: "detachApp", args: ["files"] }], afterMs: 560 },
                { type: "action", label: "Re-attach Files → Island", cmds: [{ target: "visualtest", fn: "reattachApp", args: ["files"] }], afterMs: 520 },
                { type: "reset", label: "Collapse", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "app.files-media-viewer",
            title: "SoftwareView (Catalog & Filters)",
            source: "shell/components/SoftwareView.qml",
            description: "Opens Software Manager showing all 5 repo modules and filter tabs.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Software Manager", cmds: [{ target: "visualtest", fn: "openIslandApp", args: ["software"] }], afterMs: 560 },
                { type: "assert", label: "Verify islandApp === software", prop: "islandApp", expect: "software", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "reset", label: "Collapse Software", cmds: [{ target: "visualtest", fn: "openIslandApp", args: [""] }] }
            ]
        },
        {
            id: "app.software-manager",
            title: "SoftwareView (Module Focus)",
            source: "shell/components/SoftwareView.qml",
            description: "Opens Software Manager focused on a specific module via ModuleApi.openSoftware.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Software → focus 'music'", cmds: [{ target: "paithosh", fn: "openSoftware", args: ["music"] }], afterMs: 560 },
                { type: "action", label: "Open Software → focus 'chess'", cmds: [{ target: "paithosh", fn: "openSoftware", args: ["chess"] }], afterMs: 480 },
                { type: "reset", label: "Collapse", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "software.make-executable",
            title: "SoftwareView (Make App Executable)",
            source: "shell/components/SoftwareView.qml",
            description: "Opens Software Manager directly to the Make App Executable drop zone and registered local apps list.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Make App Executable", cmds: [{ target: "paithosh", fn: "openSoftware", args: ["__section:executable"] }], afterMs: 560 },
                { type: "assert", label: "Verify islandApp === software", prop: "islandApp", expect: "software", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "reset", label: "Collapse", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "app.picker-modes",
            title: "PickerView (Upload / Download / Folder)",
            source: "shell/components/PickerView.qml",
            description: "Cycles all 3 File Picker modes inside Dynamic Island.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Mode: Upload File", cmds: [{ target: "visualtest", fn: "openPicker", args: ["upload"] }], afterMs: 480 },
                { type: "action", label: "Mode: Save / Download", cmds: [{ target: "visualtest", fn: "openPicker", args: ["download"] }], afterMs: 480 },
                { type: "action", label: "Mode: Select Folder", cmds: [{ target: "visualtest", fn: "openPicker", args: ["folder"] }], afterMs: 480 },
                { type: "reset", label: "Collapse Picker", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "app.portal-screen-share",
            title: "PortalView (Screen Share Tabs)",
            source: "shell/components/PortalView.qml",
            description: "Opens XDPH Screen Share portal inside Island across Display / Window / Region.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Portal (Display tab)", cmds: [{ target: "visualtest", fn: "openPortal", args: ["display"] }], afterMs: 520 },
                { type: "action", label: "Switch → Window tab", cmds: [{ target: "visualtest", fn: "openPortal", args: ["window"] }], afterMs: 420 },
                { type: "reset", label: "Collapse Portal", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "app.appchooser-states",
            title: "AppChooserView (Multi & No-Match)",
            source: "shell/components/AppChooserView.qml",
            description: "Tests both multi-app candidate grid and empty no-match fallback.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Preview: Multi Match", cmds: [{ target: "visualtest", fn: "openAppChooser", args: ["multi"] }], afterMs: 520 },
                { type: "action", label: "Preview: No Match", cmds: [{ target: "visualtest", fn: "openAppChooser", args: ["nomatch"] }], afterMs: 520 },
                { type: "reset", label: "Collapse AppChooser", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "app.weather-forecast",
            title: "WeatherForecastView",
            source: "shell/components/WeatherForecastView.qml",
            description: "Expands DynamicIsland weather anchor into the multi-day forecast view.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Weather Forecast", cmds: [{ target: "visualtest", fn: "openWeather" }], afterMs: 520 },
                { type: "assert", label: "Verify islandApp === weather", prop: "islandApp", expect: "weather", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "reset", label: "Collapse Weather", cmds: [{ target: "visualtest", fn: "openIslandApp", args: [""] }] }
            ]
        },
        {
            id: "app.detached-window-lifecycle",
            title: "DetachedAppWindow (Top & Bottom Attach)",
            source: "shell/components/DetachedAppWindow.qml",
            description: "Full Tier-3 → Tier-4 detach, drag-near-island glow cue, and Attach ↑/↓ re-dock.",
            steps: [
                { type: "setup", label: "Open Settings", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "openSettingsPage", args: ["appearance", ""] }], afterMs: 480 },
                { type: "action", label: "Detach → FloatingWindow", cmds: [{ target: "visualtest", fn: "detachApp", args: ["settings"] }], afterMs: 520 },
                { type: "assert", label: "Verify detachedApp === settings", prop: "detachedApp", expect: "settings", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Simulate Drag Near Island", cmds: [{ target: "visualtest", fn: "setDetachedDragNear", args: ["true"] }], afterMs: 480 },
                { type: "action", label: "Flip Bar → Bottom (Attach ↓)", cmds: [{ target: "visualtest", fn: "setBarPosition", args: ["bottom"] }], afterMs: 480 },
                { type: "action", label: "Re-attach into Island", cmds: [{ target: "visualtest", fn: "setDetachedDragNear", args: ["false"] }, { target: "visualtest", fn: "reattachApp", args: ["settings"] }], afterMs: 520 },
                { type: "reset", label: "Restore Top bar & reset", cmds: [{ target: "visualtest", fn: "setBarPosition", args: ["top"] }, { target: "visualtest", fn: "resetAll" }] }
            ]
        }
    ]
};
