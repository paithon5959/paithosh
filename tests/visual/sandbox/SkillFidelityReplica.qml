import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../../../shell"
import "../../../shell/components/common"
import "../../../shell/components/ui" as UI

FloatingWindow {
    id: root

    title: "Skill Fidelity Replica"
    implicitWidth: 920
    implicitHeight: 590
    minimumSize: Qt.size(640, 420)
    color: Theme.surfaceBg

    property string currentPage: "home"
    property bool modalOpen: false
    property string modalError: ""

    property var openGroupsState: ({ system: true })

    // Home & Sound interactive state
    property bool muted: false
    property real masterVolume: 75
    property real brightness: 83
    property bool wifiEnabled: true
    property bool dndEnabled: false
    property string powerProfile: "Balanced"

    property bool outputEnabled: true
    property real outputVolume: 75
    property bool systemSoundEnabled: true
    property real systemSoundVolume: 60
    property bool soundTested: false

    // Layout interactive state
    property string layoutMode: "dwindle"
    property string spacingPreset: "balanced"
    property real gapsIn: 6
    property real gapsOut: 12
    property real borderSize: 1
    property real splitRatio: 50

    function pageTitleFor(page) {
        switch (page) {
        case "home": return "Home"
        case "display": return "Display"
        case "sound": return "Sound & Audio"
        case "input": return "Input"
        case "performance": return "Performance"
        case "updates": return "Updates"
        case "backup": return "Backup & Restore"
        case "storage": return "Storage"
        case "accessibility": return "Accessibility"
        case "network": return "Network & internet"
        case "personalization": return "Personalization"
        case "layout": return "Layout"
        case "about": return "About"
        default: return page.length > 0 ? page.charAt(0).toUpperCase() + page.slice(1) : ""
        }
    }

    onCurrentPageChanged: {
        if (pageFlickable) pageFlickable.contentY = 0
    }

    Timer {
        id: testSoundResetTimer
        interval: 1500
        onTriggered: root.soundTested = false
    }

    IpcHandler {
        target: "replica"
        function setPage(page: string): void {
            root.currentPage = page
        }
        function setModal(open: bool): void {
            root.modalOpen = open
        }
    }

    FocusScope {
        id: viewRoot
        anchors.fill: parent
        focus: true

        Keys.onEscapePressed: function(event) {
            if (root.modalOpen) {
                root.modalOpen = false
                root.modalError = ""
                event.accepted = true
            }
        }

        RowLayout {
            anchors.fill: parent
            spacing: 0

            UI.Sidebar {
                id: sidebar
                compact: false
                currentKey: root.currentPage
                searchable: true
                searchPlaceholder: "Find a setting"
                openGroups: root.openGroupsState

                header: RowLayout {
                    width: parent ? parent.width : 224
                    spacing: 10

                    Rectangle {
                        Layout.preferredWidth: 34
                        Layout.preferredHeight: 34
                        radius: 17
                        color: Theme.surfaceRaised
                        border.width: 1
                        border.color: Theme.borderSubtle

                        SvgIcon {
                            anchors.centerIn: parent
                            sourceName: "paithosh"
                            iconSize: 18
                            color: Theme.text
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 1

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: "paithon"
                            font.family: Theme.fontSans
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            color: Theme.text
                            elide: Text.ElideRight
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: "paithon@archlinux"
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            color: Theme.textSub
                            elide: Text.ElideRight
                        }
                    }
                }

                navItems: [
                    { key: "home", label: "Home" },
                    { key: "system", label: "System", group: "system", hasChildren: true },
                    { key: "display", label: "Display", sub: true, group: "system" },
                    { key: "sound", label: "Sound & Audio", sub: true, group: "system" },
                    { key: "input", label: "Input", sub: true, group: "system" },
                    { key: "performance", label: "Performance", sub: true, group: "system" },
                    { key: "updates", label: "Updates", sub: true, group: "system" },
                    { key: "backup", label: "Backup & Restore", sub: true, group: "system" },
                    { key: "storage", label: "Storage", sub: true, group: "system" },
                    { key: "accessibility", label: "Accessibility", sub: true, group: "system" },
                    { key: "network", label: "Network & internet" },
                    { key: "personalization", label: "Personalization" },
                    { key: "about", label: "About" }
                ]

                onGroupToggled: function(groupKey) {
                    var next = Object.assign({}, root.openGroupsState)
                    next[groupKey] = !next[groupKey]
                    root.openGroupsState = next
                }

                onItemClicked: function(it) {
                    if (it.hasChildren && it.group) {
                        var next = Object.assign({}, root.openGroupsState)
                        next[it.group] = !next[it.group]
                        root.openGroupsState = next
                    } else if (it.key) {
                        root.currentPage = it.key
                    }
                }
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true

                Flickable {
                    id: pageFlickable
                    anchors.fill: parent
                    anchors.leftMargin: 22
                    anchors.rightMargin: 16
                    anchors.topMargin: 14
                    anchors.bottomMargin: 14
                    contentWidth: width
                    contentHeight: pageCol.implicitHeight + 20
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true

                    ColumnLayout {
                        id: pageCol
                        width: pageFlickable.width
                        spacing: Theme.sectionSpacing

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: root.pageTitleFor(root.currentPage)
                            font.family: Theme.fontSans
                            font.pixelSize: 20
                            font.weight: Font.Bold
                            color: Theme.text
                            elide: Text.ElideRight
                        }

                        Loader {
                            Layout.fillWidth: true
                            active: root.currentPage === "home"
                            visible: active
                            sourceComponent: homePageComponent
                        }

                        Loader {
                            Layout.fillWidth: true
                            active: root.currentPage === "sound"
                            visible: active
                            sourceComponent: soundPageComponent
                        }

                        Loader {
                            Layout.fillWidth: true
                            active: root.currentPage === "layout"
                            visible: active
                            sourceComponent: layoutPageComponent
                        }

                        Loader {
                            Layout.fillWidth: true
                            active: root.currentPage !== "home"
                                 && root.currentPage !== "sound"
                                 && root.currentPage !== "layout"
                            visible: active
                            sourceComponent: fallbackPageComponent
                        }
                    }
                }
            }
        }

        // ── PAGE: HOME ──────────────────────────────────────────────
        Component {
            id: homePageComponent

            ColumnLayout {
                spacing: Theme.sectionSpacing

                UI.SectionLabel { text: "Most used pages" }

                GridLayout {
                    Layout.fillWidth: true
                    columns: 3
                    rowSpacing: 8
                    columnSpacing: 8

                    UI.LargeButton {
                        Layout.fillWidth: true
                        iconName: "monitor"
                        title: "Display"
                        subtitle: "1920 × 1080 • 144 Hz"
                        onClicked: root.currentPage = "display"
                    }

                    UI.LargeButton {
                        Layout.fillWidth: true
                        iconName: "volume"
                        title: "Sound & Audio"
                        subtitle: Math.round(root.masterVolume) + "% volume"
                        onClicked: root.currentPage = "sound"
                    }

                    UI.LargeButton {
                        Layout.fillWidth: true
                        iconName: "palette"
                        title: "Appearance"
                        subtitle: Theme.activePreset
                        onClicked: root.currentPage = "personalization"
                    }

                    UI.LargeButton {
                        Layout.fillWidth: true
                        iconName: "keyboard"
                        title: "Binding"
                        subtitle: "Shortcuts & binds"
                        onClicked: root.currentPage = "input"
                    }

                    UI.LargeButton {
                        Layout.fillWidth: true
                        iconName: "layout"
                        title: "Layout"
                        subtitle: (root.layoutMode === "dwindle" ? "Dwindle" : "Master") + " • " + Math.round(root.gapsIn) + "px gaps"
                        onClicked: root.currentPage = "layout"
                    }

                    UI.LargeButton {
                        Layout.fillWidth: true
                        iconName: "gauge"
                        title: "Performance"
                        subtitle: root.powerProfile + " profile"
                        onClicked: root.currentPage = "performance"
                    }
                }

                UI.SettingGroup {
                    UI.SettingRow {
                        showDivider: false
                        iconName: root.muted ? "volume-x" : "volume"
                        title: "Master Volume"
                        subtitle: root.muted ? "Output muted" : "Default audio output"

                        UI.Button {
                            text: root.muted ? "Unmute" : "Mute"
                            variant: "secondary"
                            onClicked: root.muted = !root.muted
                        }

                        UI.Slider {
                            from: 0
                            to: 100
                            value: root.masterVolume
                            unit: "%"
                            onMoved: function(newVal) {
                                root.masterVolume = newVal
                                if (newVal > 0 && root.muted) root.muted = false
                            }
                        }
                    }

                    UI.SettingRow {
                        iconName: "sun"
                        title: "Display Brightness"
                        subtitle: "Built-in panel backlight"

                        UI.Slider {
                            from: 0
                            to: 100
                            value: root.brightness
                            unit: "%"
                            onMoved: function(newVal) {
                                root.brightness = newVal
                            }
                        }
                    }
                }

                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    rowSpacing: Theme.gridGap
                    columnSpacing: Theme.gridGap

                    UI.HubCard {
                        Layout.fillWidth: true
                        iconName: "wifi"
                        title: "Wi-Fi"
                        subtitle: root.wifiEnabled ? "Connected • Home Network" : "Disconnected"
                        activeHighlight: root.wifiEnabled
                        onClicked: root.wifiEnabled = !root.wifiEnabled

                        UI.Toggle {
                            checked: root.wifiEnabled
                            onToggled: function(nextVal) { root.wifiEnabled = nextVal }
                        }
                    }

                    UI.HubCard {
                        Layout.fillWidth: true
                        iconName: root.dndEnabled ? "bell-off" : "bell"
                        title: "Do Not Disturb"
                        subtitle: root.dndEnabled ? "Notifications silenced" : "Alerts active"
                        activeHighlight: root.dndEnabled
                        onClicked: root.dndEnabled = !root.dndEnabled

                        UI.Toggle {
                            checked: root.dndEnabled
                            onToggled: function(nextVal) { root.dndEnabled = nextVal }
                        }
                    }

                    UI.HubCard {
                        Layout.fillWidth: true
                        iconName: "bolt"
                        title: "Power Profile"
                        subtitle: root.powerProfile
                        activeHighlight: root.powerProfile === "Performance"
                        onClicked: {
                            if (root.powerProfile === "Balanced") root.powerProfile = "Performance"
                            else if (root.powerProfile === "Performance") root.powerProfile = "Power Saver"
                            else root.powerProfile = "Balanced"
                        }

                        UI.Button {
                            text: "Cycle"
                            variant: "secondary"
                            onClicked: {
                                if (root.powerProfile === "Balanced") root.powerProfile = "Performance"
                                else if (root.powerProfile === "Performance") root.powerProfile = "Power Saver"
                                else root.powerProfile = "Balanced"
                            }
                        }
                    }

                    UI.HubCard {
                        Layout.fillWidth: true
                        iconName: "package-update"
                        title: "System Updates"
                        subtitle: "2 packages ready"
                        onClicked: root.modalOpen = true

                        UI.Button {
                            text: "Update"
                            variant: "primary"
                            onClicked: root.modalOpen = true
                        }
                    }
                }
            }
        }

        // ── PAGE: SOUND & AUDIO ─────────────────────────────────────
        Component {
            id: soundPageComponent

            ColumnLayout {
                spacing: Theme.sectionSpacing

                UI.SectionLabel { text: "Output & System Sounds" }

                UI.SettingGroup {
                    UI.SettingRow {
                        showDivider: false
                        iconName: "volume"
                        title: "Output"
                        subtitle: "Enable primary audio output"

                        UI.Toggle {
                            checked: root.outputEnabled
                            onToggled: function(nextVal) { root.outputEnabled = nextVal }
                        }
                    }

                    UI.SettingRow {
                        iconName: "media-vol-high"
                        title: "Output volume"
                        subtitle: "Master playback level"

                        UI.Slider {
                            from: 0
                            to: 100
                            value: root.outputVolume
                            unit: "%"
                            onMoved: function(newVal) { root.outputVolume = newVal }
                        }
                    }

                    UI.SettingRow {
                        iconName: "bell"
                        title: "System Sound"
                        subtitle: "UI interactions and alert cues"

                        UI.Toggle {
                            checked: root.systemSoundEnabled
                            onToggled: function(nextVal) { root.systemSoundEnabled = nextVal }
                        }
                    }

                    UI.SettingRow {
                        iconName: "sliders"
                        title: "System sound volume"
                        subtitle: "Feedback sound level"

                        UI.Button {
                            text: root.soundTested ? "Played" : "Test"
                            variant: "secondary"
                            onClicked: {
                                root.soundTested = true
                                testSoundResetTimer.restart()
                            }
                        }

                        UI.Slider {
                            from: 0
                            to: 100
                            value: root.systemSoundVolume
                            unit: "%"
                            onMoved: function(newVal) { root.systemSoundVolume = newVal }
                        }
                    }
                }
            }
        }

        // ── PAGE: LAYOUT ────────────────────────────────────────────
        Component {
            id: layoutPageComponent

            ColumnLayout {
                spacing: Theme.sectionSpacing

                UI.SectionLabel { text: "Window Tiling Mode" }

                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    rowSpacing: Theme.gridGap
                    columnSpacing: Theme.gridGap

                    UI.LargeButton {
                        Layout.fillWidth: true
                        orientation: "horizontal"
                        cardHeight: 98
                        wrapSubtitle: true
                        title: "Dwindle"
                        subtitle: "Dynamic binary space partitioning"
                        active: root.layoutMode === "dwindle"
                        onClicked: root.layoutMode = "dwindle"

                        // Custom 64x44 leading Dwindle diagram
                        Item {
                            width: 64
                            height: 44

                            Rectangle {
                                x: 0; y: 0; width: 30; height: 44; radius: 5
                                color: root.layoutMode === "dwindle"
                                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.22)
                                    : Theme.surfaceRaised
                                border.width: 1
                                border.color: root.layoutMode === "dwindle" ? Theme.accent : Theme.borderSubtle
                            }
                            Rectangle {
                                x: 34; y: 0; width: 30; height: 20; radius: 5
                                color: Theme.surfaceRaised
                                border.width: 1
                                border.color: Theme.borderSubtle
                            }
                            Rectangle {
                                x: 34; y: 24; width: 13; height: 20; radius: 4
                                color: Theme.surfaceRaised
                                border.width: 1
                                border.color: Theme.borderSubtle
                            }
                            Rectangle {
                                x: 51; y: 24; width: 13; height: 20; radius: 4
                                color: Theme.surfaceRaised
                                border.width: 1
                                border.color: Theme.borderSubtle
                            }
                        }
                    }

                    UI.LargeButton {
                        Layout.fillWidth: true
                        orientation: "horizontal"
                        cardHeight: 98
                        wrapSubtitle: true
                        title: "Master"
                        subtitle: "Primary pane with stacked side stack"
                        active: root.layoutMode === "master"
                        onClicked: root.layoutMode = "master"

                        // Custom 64x44 leading Master diagram
                        Item {
                            width: 64
                            height: 44

                            Rectangle {
                                x: 0; y: 0; width: 38; height: 44; radius: 5
                                color: root.layoutMode === "master"
                                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.22)
                                    : Theme.surfaceRaised
                                border.width: 1
                                border.color: root.layoutMode === "master" ? Theme.accent : Theme.borderSubtle
                            }
                            Rectangle {
                                x: 42; y: 0; width: 22; height: 12; radius: 4
                                color: Theme.surfaceRaised
                                border.width: 1
                                border.color: Theme.borderSubtle
                            }
                            Rectangle {
                                x: 42; y: 16; width: 22; height: 12; radius: 4
                                color: Theme.surfaceRaised
                                border.width: 1
                                border.color: Theme.borderSubtle
                            }
                            Rectangle {
                                x: 42; y: 32; width: 22; height: 12; radius: 4
                                color: Theme.surfaceRaised
                                border.width: 1
                                border.color: Theme.borderSubtle
                            }
                        }
                    }
                }

                UI.SectionLabel { text: "Spacing Presets" }

                GridLayout {
                    Layout.fillWidth: true
                    columns: 3
                    rowSpacing: 8
                    columnSpacing: 8

                    UI.LargeButton {
                        Layout.fillWidth: true
                        iconName: "grid"
                        title: "Compact"
                        subtitle: "4px inner • 8px outer"
                        active: root.spacingPreset === "compact"
                        onClicked: {
                            root.spacingPreset = "compact"
                            root.gapsIn = 4
                            root.gapsOut = 8
                            root.borderSize = 1
                        }
                    }

                    UI.LargeButton {
                        Layout.fillWidth: true
                        iconName: "grid-gap"
                        title: "Balanced"
                        subtitle: "6px inner • 12px outer"
                        active: root.spacingPreset === "balanced"
                        onClicked: {
                            root.spacingPreset = "balanced"
                            root.gapsIn = 6
                            root.gapsOut = 12
                            root.borderSize = 1
                        }
                    }

                    UI.LargeButton {
                        Layout.fillWidth: true
                        iconName: "maximize"
                        title: "Spacious"
                        subtitle: "10px inner • 20px outer"
                        active: root.spacingPreset === "spacious"
                        onClicked: {
                            root.spacingPreset = "spacious"
                            root.gapsIn = 10
                            root.gapsOut = 20
                            root.borderSize = 2
                        }
                    }
                }

                UI.AdvancedSection {
                    id: layoutAdvanced
                    expanded: false
                    subtitle: "Fine-grained gaps, border width, and split ratio"

                    UI.SettingRow {
                        showDivider: false
                        iconName: "grid-gap"
                        title: "Inner Gaps"
                        subtitle: "Spacing between tiled windows"

                        UI.Slider {
                            from: 0
                            to: 24
                            stepSize: 1
                            value: root.gapsIn
                            unit: "px"
                            onMoved: function(newVal) { root.gapsIn = newVal }
                        }
                    }

                    UI.SettingRow {
                        iconName: "maximize"
                        title: "Outer Gaps"
                        subtitle: "Margin from screen edges"

                        UI.Slider {
                            from: 0
                            to: 40
                            stepSize: 1
                            value: root.gapsOut
                            unit: "px"
                            onMoved: function(newVal) { root.gapsOut = newVal }
                        }
                    }

                    UI.SettingRow {
                        iconName: "square-rounded"
                        title: "Border Width"
                        subtitle: "Active window outline thickness"

                        UI.Slider {
                            from: 0
                            to: 4
                            stepSize: 1
                            value: root.borderSize
                            unit: "px"
                            onMoved: function(newVal) { root.borderSize = newVal }
                        }
                    }

                    UI.SettingRow {
                        iconName: "layout"
                        title: "Master Split Factor"
                        subtitle: "Default primary pane proportion"

                        UI.Slider {
                            from: 30
                            to: 75
                            stepSize: 1
                            value: root.splitRatio
                            unit: "%"
                            onMoved: function(newVal) { root.splitRatio = newVal }
                        }
                    }
                }
            }
        }

        // ── FALLBACK PAGE FOR OTHER NAV KEYS ────────────────────────
        Component {
            id: fallbackPageComponent

            ColumnLayout {
                spacing: Theme.sectionSpacing

                UI.SettingGroup {
                    UI.SettingRow {
                        showDivider: false
                        iconName: "info"
                        title: "Replica Scope"
                        subtitle: "This replica implements Home, Sound & Audio, and Layout pages."

                        UI.Button {
                            text: "Back to Home"
                            variant: "secondary"
                            onClicked: root.currentPage = "home"
                        }
                    }
                }
            }
        }

        // Root-hoisted modal — NEVER inside Flickable or right pane
        UI.Modal {
            id: updateModal
            anchors.fill: parent
            z: 200
            open: root.modalOpen
            title: "Pre-Update Snapshot & Upgrade"
            subtitle: "Enter your password to create a verified snapshot before upgrading."
            cancelText: "Cancel"
            confirmText: "Backup & Update"
            errorText: root.modalError

            onClosed: {
                root.modalOpen = false
                root.modalError = ""
                modalPassword.clear()
            }

            onConfirmed: {
                if (modalPassword.text.length === 0) {
                    root.modalError = "Password is required"
                    updateModal.shake()
                    modalPassword.shake()
                } else {
                    root.modalError = ""
                    root.modalOpen = false
                    modalPassword.clear()
                }
            }

            UI.InputField {
                id: modalPassword
                Layout.fillWidth: true
                surface: "pill"
                password: true
                iconName: "lock"
                placeholder: "Password"
                errorText: root.modalError
                onAccepted: updateModal.confirmed()
                onEscapePressed: updateModal.closed()
            }
        }
    }
}
