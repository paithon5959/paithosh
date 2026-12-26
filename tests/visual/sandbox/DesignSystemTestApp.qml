import QtQuick
import QtQuick.Layouts
import qs
import qs.components.common
import qs.components.ui as UI

FocusScope {
    id: root

    required property var shellState
    required property var api

    property string currentSection: "controls" // "controls" | "presets" | "modals" | "api"
    property bool modalOpen: false
    property string modalError: ""
    property bool toggleVal: true
    property bool checkboxVal: true
    property real sliderVal: 72
    property real fineSliderVal: 1.25
    property bool hubToggleVal: false
    property int hubCardClicks: 0
    property string dropdownVal: "balanced"
    property var multiDropVals: ["notifications", "sounds"]
    property var multiChipVals: ["bluetooth", "wifi"]
    property string segmentTabVal: "colors"
    property real barValue: 0.64
    property bool barIndet: false
    property string barTone: "accent"
    property int selectedPresetIdx: 1
    property string selectedLayoutId: "dwindle"
    property bool advExpanded: false

    // Live API test state
    property real islandProgPct: 0.45
    property string islandProgTone: "accent"
    property bool islandProgActive: false
    property string configStatus: "Idle"
    property bool lastConfigRoundtripOk: false
    property string backendStatus: "Idle"
    property string confirmResult: "None"

    function vtestAction(action, arg) {
        if (action === "section") {
            currentSection = String(arg || "controls");
        } else if (action === "toggle") {
            toggleVal = (arg === "true" || arg === true);
        } else if (action === "checkbox") {
            checkboxVal = (arg === "true" || arg === true);
        } else if (action === "hub-toggle") {
            hubToggleVal = (arg === "true" || arg === true);
        } else if (action === "slider") {
            sliderVal = Number(arg || 0);
        } else if (action === "fine-slider") {
            fineSliderVal = Number(arg || 0);
        } else if (action === "dropdown") {
            dropdownVal = String(arg || "balanced");
        } else if (action === "input") {
            demoInput.text = String(arg || "");
        } else if (action === "input-shake") {
            demoInput.errorText = "Invalid characters in identifier";
            demoInput.shake();
        } else if (action === "input-clear-error") {
            demoInput.errorText = "";
        } else if (action === "modal-open") {
            modalError = "";
            modalOpen = (arg === "true" || arg === true);
        } else if (action === "modal-shake") {
            modalError = "Passphrase required to create snapshot";
            demoModal.shake();
        } else if (action === "progress-set") {
            islandProgPct = Math.max(0, Math.min(1, Number(arg || 0)));
            islandProgActive = true;
            if (api) {
                api.setProgress("dsapp-test", {
                    text: "Syncing Design Bundle",
                    icon: "package-update",
                    progress: islandProgPct,
                    tone: islandProgTone
                });
            }
        } else if (action === "progress-tone") {
            islandProgTone = String(arg || "accent");
            if (islandProgActive && api) {
                api.setProgress("dsapp-test", {
                    text: "Syncing Design Bundle",
                    icon: "package-update",
                    progress: islandProgPct,
                    tone: islandProgTone
                });
            }
        } else if (action === "progress-clear") {
            islandProgActive = false;
            if (api) api.clearProgress("dsapp-test");
        } else if (action === "config-roundtrip") {
            runConfigRoundtrip();
        } else if (action === "confirm-open") {
            triggerApiConfirm();
        } else if (action === "clipboard-test") {
            if (api) api.copyToClipboard("paithosh-design-system-v1", "Copied token ID");
        } else if (action === "sound-test") {
            if (api) api.playSound(String(arg || "done"));
        } else if (action === "backend-test") {
            runBackendTest();
        }
    }

    function runConfigRoundtrip() {
        if (!api || !api.writeConfig || !api.readConfig) return;
        configStatus = "Writing...";
        lastConfigRoundtripOk = false;
        const sample = {
            preset: dropdownVal,
            volume: Math.round(sliderVal),
            enabled: toggleVal,
            tags: multiChipVals
        };
        api.writeConfig("vtest-dsapp", sample, function(writeOk) {
            if (!writeOk) {
                configStatus = "Write failed";
                return;
            }
            api.readConfig("vtest-dsapp", { volume: 0 }, function(loaded, readOk) {
                const match = Boolean(readOk)
                    && loaded.preset === sample.preset
                    && Number(loaded.volume) === sample.volume
                    && Boolean(loaded.enabled) === sample.enabled
                    && Array.isArray(loaded.tags)
                    && loaded.tags.length === sample.tags.length;
                lastConfigRoundtripOk = match;
                configStatus = match ? ("Roundtrip OK (" + loaded.preset + " • " + loaded.volume + "%)") : "Mismatch";
            });
        });
    }

    function triggerApiConfirm() {
        if (!api || !api.confirm) return;
        confirmResult = "Pending...";
        api.confirm({
            title: "Non-Destructive Module Confirm",
            body: "This confirm dialog runs in ModalOverlay without closing the active Island app.",
            confirmText: "Proceed",
            cancelText: "Dismiss",
            danger: false,
            onConfirm: function() { root.confirmResult = "Confirmed"; },
            onCancel: function() { root.confirmResult = "Cancelled"; }
        });
    }

    function runBackendTest() {
        if (!api || !api.runBackend) return;
        backendStatus = "Running drives...";
        api.runBackend("drives", ["--self-test"], function(res) {
            backendStatus = res.ok ? "Backend OK (exit 0)" : ("Exit " + res.exitCode);
        });
    }

    implicitWidth: 880
    implicitHeight: 560

    RowLayout {
        anchors.fill: parent
        spacing: 0

        UI.Sidebar {
            id: sidebar
            compact: true
            currentKey: root.currentSection
            navItems: [
                { key: "controls", label: "Controls & Inputs", iconName: "sliders" },
                { key: "presets", label: "Preset Grids", iconName: "grid" },
                { key: "modals", label: "Modals & Confirm", iconName: "layers" },
                { key: "api", label: "Internal API Lab", iconName: "flask" }
            ]
            onItemClicked: (it) => { root.currentSection = it.key; }

            header: [
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    Rectangle {
                        width: 34; height: 34; radius: Theme.radiusControl
                        color: Theme.surfaceRaised
                        border.width: 1; border.color: Theme.borderSubtle
                        SvgIcon { anchors.centerIn: parent; sourceName: "flask"; iconSize: 16; color: Theme.accent }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 1
                        Text { Layout.fillWidth: true; text: "UI Kit & API"; color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.DemiBold; elide: Text.ElideRight }
                        Text { Layout.fillWidth: true; text: "Design System 4.2"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 11; elide: Text.ElideRight }
                    }
                }
            ]

            footer: [
                Rectangle {
                    Layout.fillWidth: true
                    height: 36
                    radius: Theme.radiusControl
                    color: Theme.surfaceRaised
                    border.width: 1
                    border.color: Theme.borderSubtle
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 6
                        SvgIcon { sourceName: "check"; iconSize: 13; color: Theme.textSub }
                        Text { Layout.fillWidth: true; Layout.minimumWidth: 0; text: "Design system active"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 11; elide: Text.ElideRight }
                    }
                }
            ]
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true

            Flickable {
                anchors.fill: parent
                anchors.leftMargin: 22
                anchors.rightMargin: 16
                anchors.topMargin: 14
                anchors.bottomMargin: 14
                contentWidth: width
                contentHeight: contentCol.implicitHeight + 20
                boundsBehavior: Flickable.StopAtBounds
                clip: true

                ColumnLayout {
                    id: contentCol
                    width: parent.width
                    spacing: Theme.sectionSpacing

                    Text {
                        text: {
                            if (root.currentSection === "presets") return "Preset Grids (LargeButton)";
                            if (root.currentSection === "modals") return "Modals & Confirm";
                            if (root.currentSection === "api") return "Internal API Lab";
                            return "Controls & Inputs";
                        }
                        font.family: Theme.fontSans
                        font.pixelSize: 20
                        font.weight: Font.Bold
                        color: Theme.text
                    }

                    // SECTION 1: Controls & Inputs
                    ColumnLayout {
                        visible: root.currentSection === "controls"
                        Layout.fillWidth: true
                        spacing: Theme.sectionSpacing

                        UI.SectionLabel { text: "Buttons & Progress" }
                        UI.SettingGroup {
                            UI.SettingRow {
                                showDivider: false
                                iconName: "sliders"
                                title: "Action Buttons"
                                subtitle: "Primary, Secondary, Subtle, Danger & Disabled"
                                UI.Button { text: "Primary"; variant: "primary" }
                                UI.Button { text: "Secondary"; variant: "secondary" }
                                UI.Button { text: "Subtle"; variant: "subtle" }
                                UI.Button { text: "Danger"; variant: "danger" }
                                UI.Button { text: "Disabled"; enabled: false }
                            }
                            UI.SettingRow {
                                iconName: "activity"
                                title: "Standard Progress Bar"
                                subtitle: "Determinate & indeterminate states"
                                ColumnLayout {
                                    Layout.preferredWidth: 230
                                    spacing: 6
                                    UI.ProgressBar {
                                        label: root.barIndet ? "Scanning..." : "Syncing"
                                        showPercent: true
                                        value: root.barValue
                                        tone: root.barTone
                                        indeterminate: root.barIndet
                                    }
                                    RowLayout {
                                        spacing: 6
                                        UI.Button { text: root.barIndet ? "Fixed" : "Pulse"; fixedHeight: 24; fontSize: 11; onClicked: root.barIndet = !root.barIndet }
                                        UI.Button { text: "OK"; fixedHeight: 24; fontSize: 11; onClicked: root.barTone = "ok" }
                                        UI.Button { text: "Accent"; fixedHeight: 24; fontSize: 11; onClicked: root.barTone = "accent" }
                                    }
                                }
                            }
                            UI.SettingRow {
                                iconName: "activity"
                                title: "Explicit Scale Progress"
                                subtitle: "UI.ProgressBar with value: 1, maxValue: 100"
                                UI.ProgressBar {
                                    Layout.preferredWidth: 230
                                    label: "Step 1 of 100"
                                    showPercent: true
                                    value: 1
                                    maxValue: 100
                                }
                            }
                        }

                        UI.SectionLabel { text: "Interactive Inputs" }
                        UI.SettingGroup {
                            UI.SettingRow {
                                showDivider: false
                                iconName: "bell"
                                title: "Toggle Switch"
                                subtitle: "Tactile pill switch"
                                UI.Toggle {
                                    checked: root.toggleVal
                                    onToggled: (v) => root.toggleVal = v
                                }
                            }
                            UI.SettingRow {
                                iconName: "check"
                                title: "Checkbox Control"
                                subtitle: "Standalone UI.Checkbox (" + (root.checkboxVal ? "checked" : "unchecked") + ")"
                                UI.Checkbox {
                                    checked: root.checkboxVal
                                    onToggled: (v) => root.checkboxVal = v
                                }
                            }
                            UI.SettingRow {
                                iconName: "volume"
                                title: "Slider Control"
                                subtitle: "Smooth track + mono value"
                                UI.Slider {
                                    from: 0; to: 100
                                    value: root.sliderVal
                                    unit: "%"
                                    onMoved: (v) => root.sliderVal = v
                                }
                            }
                            UI.SettingRow {
                                iconName: "sliders"
                                title: "Fractional Slider"
                                subtitle: "UI.Slider with decimals: 2, stepSize: 0"
                                UI.Slider {
                                    from: 0; to: 5
                                    value: root.fineSliderVal
                                    decimals: 2
                                    stepSize: 0
                                    unit: "x"
                                    onMoved: (v) => root.fineSliderVal = v
                                }
                            }
                            UI.SettingRow {
                                iconName: "monitor"
                                title: "Dropdown Select"
                                subtitle: "Auto-hosted ContextMenu"
                                UI.Dropdown {
                                    options: [
                                        { value: "compact", label: "Compact" },
                                        { value: "balanced", label: "Balanced" },
                                        { value: "spacious", label: "Spacious" }
                                    ]
                                    currentValue: root.dropdownVal
                                    onSelected: (v) => root.dropdownVal = String(v)
                                }
                            }
                            UI.SettingRow {
                                iconName: "layers"
                                title: "MultiSelect (Dropdown Mode)"
                                subtitle: "Tick multiple items without closing menu"
                                UI.MultiSelect {
                                    mode: "dropdown"
                                    options: [
                                        { value: "notifications", label: "Notifications" },
                                        { value: "sounds", label: "System Sounds" },
                                        { value: "haptics", label: "Spring Motion" },
                                        { value: "blur", label: "Kawase Blur" }
                                    ]
                                    selectedValues: root.multiDropVals
                                    onSelectionChanged: (vals) => root.multiDropVals = vals
                                }
                            }
                            UI.SettingRow {
                                iconName: "wifi"
                                title: "MultiSelect (Chips Mode)"
                                subtitle: "Inline toggleable filter pills"
                                UI.MultiSelect {
                                    Layout.preferredWidth: 250
                                    mode: "chips"
                                    options: [
                                        { value: "wifi", label: "Wi-Fi" },
                                        { value: "bluetooth", label: "Bluetooth" },
                                        { value: "vpn", label: "VPN" }
                                    ]
                                    selectedValues: root.multiChipVals
                                    onSelectionChanged: (vals) => root.multiChipVals = vals
                                }
                            }
                            UI.SettingRow {
                                iconName: "layout"
                                title: "SegmentTab"
                                subtitle: "Sliding segmented sub-tab bar with icons & tag"
                                UI.SegmentTab {
                                    Layout.preferredWidth: 320
                                    currentValue: root.segmentTabVal
                                    options: [
                                        { value: "colors", label: "Colors", iconName: "palette" },
                                        { value: "effects", label: "Effects", iconName: "layers" },
                                        { value: "tablet", label: "Tablet", iconName: "tablet", tag: "osu!" }
                                    ]
                                    onSelected: (val) => root.segmentTabVal = String(val)
                                }
                            }
                            UI.SettingRow {
                                iconName: "search"
                                title: "InputField (Sound + Validation)"
                                subtitle: "Preserves typing SFX & error shake"
                                RowLayout {
                                    Layout.preferredWidth: 280
                                    spacing: 6
                                    UI.InputField {
                                        id: demoInput
                                        Layout.fillWidth: true
                                        iconName: "search"
                                        placeholder: "Type with key SFX..."
                                        onTextChanged: if (errorText !== "") errorText = ""
                                    }
                                    UI.Button {
                                        text: "Shake"
                                        variant: "danger"
                                        onClicked: {
                                            demoInput.errorText = "Invalid characters";
                                            demoInput.shake();
                                        }
                                    }
                                }
                            }
                        }

                        UI.SectionLabel { text: "Hub Cards" }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Theme.controlSpacing
                            UI.HubCard {
                                iconName: "sliders"
                                title: "Interactive HubCard"
                                subtitle: "Click anywhere on the card body"
                                pillText: root.hubCardClicks + " clicks"
                                onClicked: root.hubCardClicks += 1
                            }
                            UI.HubCard {
                                iconName: "shield"
                                title: "HubCard with Embedded Toggle"
                                subtitle: "Card clicks: " + root.hubCardClicks + " • Toggle must not trigger card click"
                                onClicked: root.hubCardClicks += 1
                                UI.Toggle {
                                    checked: root.hubToggleVal
                                    onToggled: (v) => root.hubToggleVal = v
                                }
                            }
                        }
                    }

                    // SECTION 2: Preset Grids (LargeButton)
                    ColumnLayout {
                        visible: root.currentSection === "presets"
                        Layout.fillWidth: true
                        spacing: Theme.sectionSpacing

                        UI.SectionLabel { text: "3×2 Preset Grid" }
                        GridLayout {
                            Layout.fillWidth: true
                            columns: 3
                            columnSpacing: 8
                            rowSpacing: 8
                            Repeater {
                                model: [
                                    { icon: "monitor", title: "Display", sub: "1920 × 1080" },
                                    { icon: "volume", title: "Sound & Audio", sub: "75% volume" },
                                    { icon: "palette", title: "Appearance", sub: Theme.activePreset },
                                    { icon: "keyboard", title: "Binding", sub: "Shortcuts & triggers" },
                                    { icon: "layout", title: "Layout", sub: "Tiling & window gaps" },
                                    { icon: "gauge", title: "Performance", sub: "Full motion" }
                                ]
                                delegate: UI.LargeButton {
                                    required property var modelData
                                    required property int index
                                    iconName: modelData.icon
                                    title: modelData.title
                                    subtitle: modelData.sub
                                    active: root.selectedPresetIdx === index
                                    onClicked: root.selectedPresetIdx = index
                                }
                            }
                        }

                        UI.SectionLabel { text: "2×1 Horizontal Cards with Leading Visual" }
                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            columnSpacing: Theme.gridGap
                            rowSpacing: Theme.gridGap

                            UI.LargeButton {
                                title: "Dwindle"
                                subtitle: "Binary space partitioning that splits each new window cleanly."
                                cardHeight: 98
                                wrapSubtitle: true
                                active: root.selectedLayoutId === "dwindle"
                                onClicked: root.selectedLayoutId = "dwindle"
                                Rectangle {
                                    width: 64; height: 44; radius: 6; color: Theme.surfaceRaised
                                    border.width: 1; border.color: Theme.borderSubtle
                                    Rectangle { x: 4; y: 4; width: 26; height: 36; radius: 3; color: Theme.accent }
                                    Rectangle { x: 33; y: 4; width: 27; height: 17; radius: 3; color: Theme.textSub; opacity: 0.65 }
                                    Rectangle { x: 33; y: 24; width: 27; height: 16; radius: 3; color: Theme.textSub; opacity: 0.40 }
                                }
                            }
                            UI.LargeButton {
                                title: "Master"
                                subtitle: "Large primary workspace on the left with stacked auxiliaries."
                                cardHeight: 98
                                wrapSubtitle: true
                                active: root.selectedLayoutId === "master"
                                onClicked: root.selectedLayoutId = "master"
                                Rectangle {
                                    width: 64; height: 44; radius: 6; color: Theme.surfaceRaised
                                    border.width: 1; border.color: Theme.borderSubtle
                                    Rectangle { x: 4; y: 4; width: 32; height: 36; radius: 3; color: Theme.accent }
                                    Rectangle { x: 39; y: 4; width: 21; height: 10; radius: 2; color: Theme.textSub; opacity: 0.65 }
                                    Rectangle { x: 39; y: 17; width: 21; height: 10; radius: 2; color: Theme.textSub; opacity: 0.45 }
                                    Rectangle { x: 39; y: 30; width: 21; height: 10; radius: 2; color: Theme.textSub; opacity: 0.30 }
                                }
                            }
                        }

                        UI.AdvancedSection {
                            expanded: root.advExpanded
                            subtitle: "Corner rounding, shadow spread, spring physics & Kawase blur"
                            UI.SettingRow {
                                showDivider: false
                                iconName: "sliders"
                                title: "Advanced Parameter"
                                subtitle: "Inside collapsible AdvancedSection"
                                UI.Slider { from: 0; to: 48; value: 16; unit: "px" }
                            }
                        }
                    }

                    // SECTION 3: Modals & Confirm
                    ColumnLayout {
                        visible: root.currentSection === "modals"
                        Layout.fillWidth: true
                        spacing: Theme.sectionSpacing

                        UI.SettingGroup {
                            UI.SettingRow {
                                showDivider: false
                                iconName: "layers"
                                title: "In-App Hoisted Modal (UI.Modal)"
                                subtitle: "Container-in-container dialog with pill input & shake"
                                UI.Button {
                                    text: "Open Modal"
                                    variant: "primary"
                                    onClicked: {
                                        root.modalError = "";
                                        root.modalOpen = true;
                                    }
                                }
                            }
                            UI.SettingRow {
                                iconName: "shield"
                                title: "Shell Confirm Overlay (ModuleApi.confirm)"
                                subtitle: "Result: " + root.confirmResult
                                UI.Button {
                                    text: "Trigger Confirm"
                                    onClicked: root.triggerApiConfirm()
                                }
                            }
                        }
                    }

                    // SECTION 4: Internal API Lab
                    ColumnLayout {
                        visible: root.currentSection === "api"
                        Layout.fillWidth: true
                        spacing: Theme.sectionSpacing

                        UI.SectionLabel { text: "Dynamic Island Perimeter Progress" }
                        UI.SettingGroup {
                            UI.SettingRow {
                                showDivider: false
                                iconName: "package-update"
                                title: "ProgressIsland (ModuleApi.setProgress)"
                                subtitle: root.islandProgActive ? ("Active • " + Math.round(root.islandProgPct * 100) + "% (" + root.islandProgTone + ")") : "Idle"
                                UI.Button { text: "45%"; onClicked: root.vtestAction("progress-set", "0.45") }
                                UI.Button { text: "100% OK"; variant: "primary"; onClicked: { root.islandProgTone = "ok"; root.vtestAction("progress-set", "1.0"); } }
                                UI.Button { text: "Clear"; variant: "subtle"; onClicked: root.vtestAction("progress-clear", "") }
                            }
                        }

                        UI.SectionLabel { text: "Config Storage, Feedback & Bridge" }
                        UI.SettingGroup {
                            UI.SettingRow {
                                showDivider: false
                                iconName: "hard-drive"
                                title: "Atomic Config Storage"
                                subtitle: root.configStatus
                                UI.Button { text: "Run Roundtrip"; variant: "primary"; onClicked: root.runConfigRoundtrip() }
                            }
                            UI.SettingRow {
                                iconName: "copy"
                                title: "Clipboard + Status Feedback"
                                subtitle: "Copies token with Island feedback"
                                UI.Button { text: "Copy"; onClicked: root.vtestAction("clipboard-test", "") }
                                UI.Button { text: "Play Done"; onClicked: root.vtestAction("sound-test", "done") }
                            }
                            UI.SettingRow {
                                iconName: "terminal"
                                title: "Safe Backend Bridge"
                                subtitle: root.backendStatus
                                UI.Button { text: "Run drives --self-test"; onClicked: root.runBackendTest() }
                            }
                        }
                    }
                }
            }
        }
    }

    UI.Modal {
        id: demoModal
        open: root.modalOpen
        title: "Pre-Update Snapshot & Upgrade"
        subtitle: "Creates a verified Btrfs snapshot before applying changes. Enter passphrase to proceed."
        confirmText: "Backup & Update"
        errorText: root.modalError
        onClosed: root.modalOpen = false
        onConfirmed: {
            if (modalPwd.text.trim().length === 0) {
                root.modalError = "Passphrase cannot be empty";
                demoModal.shake();
            } else {
                root.modalError = "";
                root.modalOpen = false;
            }
        }

        UI.InputField {
            id: modalPwd
            surface: "pill"
            password: true
            placeholder: "Enter passphrase"
        }
    }
}
