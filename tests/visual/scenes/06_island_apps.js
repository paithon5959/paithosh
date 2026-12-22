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
            id: "files.open-folder-ipc",
            title: "FilesView (External openFilesAt IPC & Reveal Highlight)",
            source: "shell/shell.qml",
            description: "Verifies `paithosh openFilesAt` opens FilesView directly at the requested directory and selects/scrolls/highlights a target file.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open ~/Downloads via IPC", cmds: [{ target: "paithosh", fn: "openFilesAt", args: ["~/Downloads", ""] }], afterMs: 540 },
                { type: "assert", label: "Verify islandApp === files", prop: "islandApp", expect: "files", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Reveal & highlight seeded file", cmds: [{ target: "paithosh", fn: "openFilesAt", args: ["~/Documents", "~/Documents/notes.txt"] }], afterMs: 700 },
                { type: "reset", label: "Collapse FilesView", cmds: [{ target: "visualtest", fn: "openIslandApp", args: [""] }] }
            ]
        },
        {
            id: "files.home-page-overview",
            title: "FilesView (Home Page: Quick Actions & Storage)",
            source: "shell/components/FilesHomeView.qml",
            description: "Verifies Home page Quick Actions (Most Visited + Pinned 3-6 folders), Storage volume cards, pinning/unpinning, and navigation.",
            steps: [
                { type: "setup", label: "Open FilesView", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "openIslandApp", args: ["files"] }], afterMs: 560 },
                { type: "action", label: "Open Home Page", cmds: [{ target: "visualtest", fn: "filesAction", args: ["home", ""] }], afterMs: 360 },
                { type: "assert", label: "Verify virtualMode === home", prop: "filesVirtualMode", expect: "home", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Pin ~ to Quick Actions", cmds: [{ target: "visualtest", fn: "filesAction", args: ["pin-quick", "~"] }], afterMs: 300 },
                { type: "action", label: "Navigate to ~/Documents", cmds: [{ target: "visualtest", fn: "filesAction", args: ["navigate", "~/Documents"] }], afterMs: 360 },
                { type: "action", label: "Return to Home Page", cmds: [{ target: "visualtest", fn: "filesAction", args: ["home", ""] }], afterMs: 360 },
                { type: "assert", label: "Verify back on Home", prop: "filesVirtualMode", expect: "home", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Unpin ~ from Quick Actions", cmds: [{ target: "visualtest", fn: "filesAction", args: ["unpin-quick", "~"] }], afterMs: 260 },
                { type: "reset", label: "Collapse FilesView", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "files.type-to-search-and-enter",
            title: "FilesView (Type-to-Search → Enter → Folder Clear)",
            source: "shell/components/FilesView.qml",
            description: "Verifies type-to-search auto-focus, Enter returning focus with first-item highlight, and entering a folder clearing the search filter.",
            steps: [
                { type: "setup", label: "Open FilesView in HOME", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "openIslandApp", args: ["files"] }], afterMs: 560 },
                { type: "action", label: "Navigate to ~", cmds: [{ target: "visualtest", fn: "filesAction", args: ["navigate", "~"] }], afterMs: 360 },
                { type: "action", label: "Type 'doc' (typeToSearch)", cmds: [{ target: "visualtest", fn: "filesAction", args: ["type-to-search", "doc"] }], afterMs: 360 },
                { type: "assert", label: "Verify searchQuery === 'doc'", prop: "filesSearch", expect: "doc", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "assert", label: "Verify searchField focused", prop: "filesSearchFocused", expect: true, cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Press Enter → return to file view", cmds: [{ target: "visualtest", fn: "filesAction", args: ["search-enter", ""] }], afterMs: 320 },
                { type: "assert", label: "Verify searchField unfocused", prop: "filesSearchFocused", expect: false, cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "assert", label: "Verify first item highlighted", prop: "filesSelectedIdx", expect: 0, cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Press Enter → open matched folder", cmds: [{ target: "visualtest", fn: "filesAction", args: ["enter-selected", ""] }], afterMs: 420 },
                { type: "assert", label: "Verify search cleared on folder entry", prop: "filesSearch", expect: "", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "reset", label: "Collapse FilesView", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "files.arrow-navigation-grid-list",
            title: "FilesView (Arrow Navigation: Grid & List)",
            source: "shell/components/FilesView.qml",
            description: "Tests Left/Right/Up/Down/Home/End keyboard selection and auto-scroll in both Grid and List views.",
            steps: [
                { type: "setup", label: "Open FilesView in ~", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "openIslandApp", args: ["files"] }], afterMs: 560 },
                { type: "action", label: "Grid view & navigate ~", cmds: [{ target: "visualtest", fn: "filesAction", args: ["view-mode", "grid"] }, { target: "visualtest", fn: "filesAction", args: ["navigate", "~"] }], afterMs: 380 },
                { type: "action", label: "Arrow Right (select 0)", cmds: [{ target: "visualtest", fn: "filesAction", args: ["arrow", "right"] }], afterMs: 240 },
                { type: "assert", label: "Verify selected idx === 0", prop: "filesSelectedIdx", expect: 0, cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Arrow Right (select 1)", cmds: [{ target: "visualtest", fn: "filesAction", args: ["arrow", "right"] }], afterMs: 240 },
                { type: "assert", label: "Verify selected idx === 1", prop: "filesSelectedIdx", expect: 1, cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Arrow Left (back to 0)", cmds: [{ target: "visualtest", fn: "filesAction", args: ["arrow", "left"] }], afterMs: 240 },
                { type: "assert", label: "Verify selected idx === 0", prop: "filesSelectedIdx", expect: 0, cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Switch to List view", cmds: [{ target: "visualtest", fn: "filesAction", args: ["view-mode", "list"] }], afterMs: 340 },
                { type: "assert", label: "Verify List view active", prop: "filesListView", expect: true, cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "List Arrow Down (idx 1)", cmds: [{ target: "visualtest", fn: "filesAction", args: ["arrow", "down"] }], afterMs: 240 },
                { type: "assert", label: "Verify selected idx === 1", prop: "filesSelectedIdx", expect: 1, cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "List Arrow Up (idx 0)", cmds: [{ target: "visualtest", fn: "filesAction", args: ["arrow", "up"] }], afterMs: 240 },
                { type: "assert", label: "Verify selected idx === 0", prop: "filesSelectedIdx", expect: 0, cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "reset", label: "Restore Grid & collapse", cmds: [{ target: "visualtest", fn: "filesAction", args: ["view-mode", "grid"] }, { target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "files.folder-nav-history-and-tabs",
            title: "FilesView (Folder History & Multi-Tab)",
            source: "shell/components/FilesView.qml",
            description: "Verifies folder navigation, Back/Forward/Up history, and tab creation/closing transitions.",
            steps: [
                { type: "setup", label: "Open FilesView", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "openIslandApp", args: ["files"] }], afterMs: 560 },
                { type: "action", label: "Navigate → ~/Documents", cmds: [{ target: "visualtest", fn: "filesAction", args: ["navigate", "~/Documents"] }], afterMs: 360 },
                { type: "action", label: "Navigate → ~/Pictures", cmds: [{ target: "visualtest", fn: "filesAction", args: ["navigate", "~/Pictures"] }], afterMs: 360 },
                { type: "action", label: "Go Back (Documents)", cmds: [{ target: "visualtest", fn: "filesAction", args: ["back", ""] }], afterMs: 340 },
                { type: "action", label: "Go Forward (Pictures)", cmds: [{ target: "visualtest", fn: "filesAction", args: ["forward", ""] }], afterMs: 340 },
                { type: "action", label: "Go Up (HOME)", cmds: [{ target: "visualtest", fn: "filesAction", args: ["up", ""] }], afterMs: 340 },
                { type: "action", label: "Open 2nd Tab (Downloads)", cmds: [{ target: "visualtest", fn: "filesAction", args: ["new-tab", "~/Downloads"] }], afterMs: 380 },
                { type: "assert", label: "Verify tabCount === 2", prop: "filesTabCount", expect: 2, cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Close active tab", cmds: [{ target: "visualtest", fn: "filesAction", args: ["close-tab", ""] }], afterMs: 340 },
                { type: "assert", label: "Verify tabCount === 1", prop: "filesTabCount", expect: 1, cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "reset", label: "Collapse FilesView", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "files.sort-and-preview-panel",
            title: "FilesView (Sort Modes & Preview Panel)",
            source: "shell/components/FilesView.qml",
            description: "Cycles sort orders (name/size/mtime) and toggles the side preview panel on seeded Documents files.",
            steps: [
                { type: "setup", label: "Open FilesView in ~/Documents", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "openIslandApp", args: ["files"] }], afterMs: 560 },
                { type: "action", label: "Navigate → ~/Documents", cmds: [{ target: "visualtest", fn: "filesAction", args: ["navigate", "~/Documents"] }], afterMs: 380 },
                { type: "action", label: "Select first file", cmds: [{ target: "visualtest", fn: "filesAction", args: ["arrow", "right"] }], afterMs: 280 },
                { type: "action", label: "Sort by Size", cmds: [{ target: "visualtest", fn: "filesAction", args: ["sort", "size"] }], afterMs: 300 },
                { type: "action", label: "Sort by Modified", cmds: [{ target: "visualtest", fn: "filesAction", args: ["sort", "mtime"] }], afterMs: 300 },
                { type: "action", label: "Sort by Name", cmds: [{ target: "visualtest", fn: "filesAction", args: ["sort", "name"] }], afterMs: 300 },
                { type: "toggle", label: "Preview Panel", onCmds: [{ target: "visualtest", fn: "filesAction", args: ["preview-toggle", "on"] }], offCmds: [{ target: "visualtest", fn: "filesAction", args: ["preview-toggle", "off"] }] },
                { type: "reset", label: "Collapse FilesView", cmds: [{ target: "visualtest", fn: "resetAll" }] }
            ]
        },
        {
            id: "files.compress-modal",
            title: "FilesView (Compress Archive Modal)",
            source: "shell/components/FilesView.qml",
            description: "Opens the Compress modal, switches formats (.zip/.7z/.tar.gz/.tar), expands optional password section, triggers validation shake, and closes cleanly.",
            steps: [
                { type: "setup", label: "Open FilesView in ~/Documents", cmds: [{ target: "visualtest", fn: "resetAll" }, { target: "visualtest", fn: "openIslandApp", args: ["files"] }], afterMs: 560 },
                { type: "action", label: "Navigate → ~/Documents", cmds: [{ target: "visualtest", fn: "filesAction", args: ["navigate", "~/Documents"] }], afterMs: 380 },
                { type: "action", label: "Select first item", cmds: [{ target: "visualtest", fn: "filesAction", args: ["arrow", "right"] }], afterMs: 260 },
                { type: "action", label: "Open Compress Modal", cmds: [{ target: "visualtest", fn: "filesAction", args: ["compress-open", ""] }], afterMs: 360 },
                { type: "assert", label: "Verify modal open", prop: "filesCompressOpen", expect: true, cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "toggle", label: "Password Section", onCmds: [{ target: "visualtest", fn: "filesAction", args: ["compress-password-toggle", "on"] }], offCmds: [{ target: "visualtest", fn: "filesAction", args: ["compress-password-toggle", "off"] }] },
                { type: "action", label: "Format → .7z", cmds: [{ target: "visualtest", fn: "filesAction", args: ["compress-format", "7z"] }], afterMs: 240 },
                { type: "assert", label: "Verify format === 7z", prop: "filesCompressFormat", expect: "7z", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "action", label: "Format → .tar.gz (pwd disabled)", cmds: [{ target: "visualtest", fn: "filesAction", args: ["compress-format", "tar.gz"] }], afterMs: 240 },
                { type: "action", label: "Format → .tar (level disabled)", cmds: [{ target: "visualtest", fn: "filesAction", args: ["compress-format", "tar"] }], afterMs: 240 },
                { type: "action", label: "Format → .zip", cmds: [{ target: "visualtest", fn: "filesAction", args: ["compress-format", "zip"] }], afterMs: 240 },
                { type: "action", label: "Trigger empty name shake", cmds: [{ target: "visualtest", fn: "filesAction", args: ["compress-shake", ""] }], afterMs: 320 },
                { type: "action", label: "Close Compress Modal", cmds: [{ target: "visualtest", fn: "filesAction", args: ["compress-close", ""] }], afterMs: 300 },
                { type: "assert", label: "Verify modal closed", prop: "filesCompressOpen", expect: false, cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "reset", label: "Collapse FilesView", cmds: [{ target: "visualtest", fn: "resetAll" }] }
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
            id: "software.remove-module-modal",
            title: "SoftwareView (Remove Module + Packages Modal)",
            source: "shell/components/SoftwareView.qml",
            description: "Opens the 2-choice Remove Module modal (Remove Module Only vs Remove & Uninstall Packages) and toggles package details.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Software Manager", cmds: [{ target: "visualtest", fn: "openIslandApp", args: ["software"] }], afterMs: 560 },
                { type: "action", label: "Open Remove Modal (chess)", cmds: [{ target: "visualtest", fn: "softwarePreviewRemoveModal", args: ["chess", "true", "false"] }], afterMs: 320 },
                { type: "action", label: "Expand Package Details", cmds: [{ target: "visualtest", fn: "softwarePreviewRemoveModal", args: ["chess", "true", "true"] }], afterMs: 260 },
                { type: "action", label: "Close Modal", cmds: [{ target: "visualtest", fn: "softwarePreviewRemoveModal", args: ["chess", "false", "false"] }], afterMs: 260 },
                { type: "reset", label: "Collapse Software", cmds: [{ target: "visualtest", fn: "resetAll" }] }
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
            id: "app.calendar",
            title: "CalendarView (Mission Control Date Card → Island)",
            source: "shell/components/CalendarView.qml",
            description: "Opens Mission Control showing the Date Card, then expands CalendarView in DynamicIsland.",
            steps: [
                { type: "setup", label: "Reset stage", cmds: [{ target: "visualtest", fn: "resetAll" }] },
                { type: "action", label: "Open Dashboard (Mission Control)", cmds: [{ target: "visualtest", fn: "togglePopover", args: ["dashboard"] }], afterMs: 420 },
                { type: "action", label: "Open Calendar in DynamicIsland", cmds: [{ target: "visualtest", fn: "openIslandApp", args: ["calendar"] }], afterMs: 520 },
                { type: "assert", label: "Verify islandApp === calendar", prop: "islandApp", expect: "calendar", cmds: [{ target: "visualtest", fn: "getState" }] },
                { type: "reset", label: "Collapse Calendar", cmds: [{ target: "visualtest", fn: "resetAll" }] }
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
