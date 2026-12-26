import QtQuick
import QtQuick.Layouts
import ".."
import "../services"
import "common"
import "ui" as UI

ColumnLayout {
    id: root
    Layout.fillWidth: true
    spacing: 12

    property bool pageActive: true
    property bool spotlightActive: false
    property bool pageMatchesQuery: false
    property var matchesSpotlightFn: null

    property bool tooltipPinned: false
    property int previewElapsedSecs: 0

    function matchesSpotlight(title, subtitle, extraKeywords) {
        return root.matchesSpotlightFn ? root.matchesSpotlightFn(title, subtitle, extraKeywords) : true;
    }

    component SectionLabel: UI.SectionLabel {
        spotlightDimmed: root.spotlightActive && !root.pageMatchesQuery
    }

    component SettingGroup: UI.SettingGroup {}

    component PresetCard: UI.LargeButton {
        property string searchKeywords: ""
        spotlightActive: root.spotlightActive
        spotlightMatched: !spotlightActive || root.matchesSpotlight(title, subtitle, searchKeywords)
    }

    component AdvancedSection: UI.AdvancedSection {}

    component SettingRow: UI.SettingRow {
        spotlightActive: root.spotlightActive
        spotlightMatched: !spotlightActive || root.matchesSpotlight(title, subtitle, searchKeywords)
    }

    component CtrlSwitch: UI.Toggle {}

    component CtrlSlider: UI.Slider {}

    component CtrlBtn: UI.Button {
        property bool ghost: false
        variant: danger ? "danger" : (ghost ? "secondary" : "primary")
        active: !ghost
    }

    readonly property string previewDetailsText: {
        if (DiscordRpcService.connected && DiscordRpcService.currentDetails !== "") {
            return DiscordRpcService.currentDetails;
        }
        switch (DiscordRpcService.preset) {
        case "custom":
            return DiscordRpcService.customDetails.trim() !== "" ? DiscordRpcService.customDetails.trim() : "Running Paithosh";
        case "larper":
            return "Compiling kernel with -O3 -funroll-loops";
        case "satire":
            return "Entirely vibecoded shell";
        case "minimal":
            return "Paithosh";
        case "music":
            return MediaService.trackTitle !== ""
                ? ((MediaService.isPlaying ? "Listening to " : "Paused: ") + MediaService.trackTitle)
                : "Paithosh Music";
        case "dj":
            return "Crate digging on Mixcloud";
        default:
            return "Afternoon flow";
        }
    }

    readonly property string previewStateText: {
        if (DiscordRpcService.connected && DiscordRpcService.currentState !== "") {
            return DiscordRpcService.currentState;
        }
        let base = "";
        switch (DiscordRpcService.preset) {
        case "custom":
            base = DiscordRpcService.customState.trim() !== "" ? DiscordRpcService.customState.trim() : "Wayland • Hyprland";
            break;
        case "larper":
            base = "0.2ms bar latency verified";
            break;
        case "satire":
            base = "Built purely to mess around";
            break;
        case "minimal":
            base = "Wayland • Hyprland";
            break;
        case "music":
            base = MediaService.trackArtist !== "" ? ("by " + MediaService.trackArtist) : "Idle • Ready to spin";
            break;
        case "dj":
            base = "Sidechain RMS ducking active";
            break;
        default:
            base = "Wayland • Quickshell";
            break;
        }
        if (DiscordRpcService.showTheme && Theme.activePreset !== "" && base.indexOf(Theme.activePreset) === -1) {
            return base + " • " + Theme.activePreset;
        }
        return base;
    }

    readonly property string previewTooltipText: (DiscordRpcService.showVersion && DiscordRpcService.appVersion !== "")
        ? ("Paithosh " + DiscordRpcService.appVersion)
        : "paithosh"

    readonly property string formattedElapsed: {
        const s = Math.max(0, root.previewElapsedSecs);
        const h = Math.floor(s / 3600);
        const m = Math.floor((s % 3600) / 60);
        const sec = s % 60;
        const mm = (m < 10 ? "0" : "") + m;
        const ss = (sec < 10 ? "0" : "") + sec;
        return h > 0 ? (h + ":" + mm + ":" + ss) : (mm + ":" + ss);
    }

    Timer {
        interval: 1000
        running: root.pageActive && DiscordRpcService.showElapsed
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (DiscordRpcService.startTs > 0) {
                root.previewElapsedSecs = Math.max(0, Math.floor(Date.now() / 1000 - DiscordRpcService.startTs));
            } else {
                root.previewElapsedSecs += 1;
            }
        }
    }

    // Card 1: Status + Master Toggle (separate ColumnLayout)
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: rpcStatusCol.implicitHeight + 28
        radius: 12
        clip: true
        color: Theme.cardBg
        border.width: 1
        border.color: Theme.borderSubtle

        ColumnLayout {
            id: rpcStatusCol
            anchors.fill: parent
            anchors.margins: 14
            spacing: 0

            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 3

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 7

                        SvgIcon {
                            Layout.alignment: Qt.AlignVCenter
                            sourceName: DiscordRpcService.connected
                                ? "check"
                                : (DiscordRpcService.yielding ? "clock" : "info")
                            iconSize: 15
                            color: DiscordRpcService.connected
                                ? Theme.ok
                                : (DiscordRpcService.yielding
                                    ? Theme.warn
                                    : Theme.textMuted)
                            Behavior on color { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: !DiscordRpcService.enabled
                                ? "Presence paused"
                                : (DiscordRpcService.connected
                                    ? "Broadcasting"
                                    : (DiscordRpcService.yielding ? "Yielding" : "Waiting for Discord"))
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: !DiscordRpcService.enabled
                            ? "Toggle on to broadcast your Paithosh status to Discord."
                            : (DiscordRpcService.connected
                                ? "Live activity updates automatically when your preset or track changes."
                                : (DiscordRpcService.yielding
                                    ? "Another RPC app is active. Resumes automatically when it closes."
                                    : "Connects automatically once Discord opens on this session."))
                        color: Theme.textSub
                        font.family: Theme.fontSans
                        font.pixelSize: 12
                        elide: Text.ElideRight
                    }
                }

                CtrlSwitch {
                    Layout.alignment: Qt.AlignVCenter
                    checked: DiscordRpcService.enabled
                    onToggled: (v) => DiscordRpcService.enabled = v
                }
            }
        }
    }

    // Card 2: Live Discord RPC Preview (separate ColumnLayout)
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: rpcPreviewCol.implicitHeight + 28
        radius: 12
        color: Theme.cardBg
        border.width: 1
        border.color: Theme.borderSubtle

        ColumnLayout {
            id: rpcPreviewCol
            anchors.fill: parent
            anchors.margins: 14
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: "Discord preview"
                    color: Theme.textSub
                    font.family: Theme.fontSans
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                }

                Item {
                    Layout.alignment: Qt.AlignVCenter
                    implicitWidth: pinLbl.implicitWidth + 4
                    implicitHeight: 24

                    Text {
                        id: pinLbl
                        anchors.centerIn: parent
                        text: root.tooltipPinned ? "Unpin tooltip" : "Pin tooltip"
                        color: pinMouse.containsMouse ? Theme.text : Theme.textSub
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        font.underline: true
                        Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    }

                    MouseArea {
                        id: pinMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.ArrowCursor
                        onClicked: root.tooltipPinned = !root.tooltipPinned
                    }
                }

                CtrlBtn {
                    Layout.alignment: Qt.AlignVCenter
                    text: "Reroll"
                    enabled: DiscordRpcService.enabled && DiscordRpcService.connected && DiscordRpcService.preset !== "custom"
                    opacity: enabled ? 1.0 : 0.45
                    Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                    onClicked: DiscordRpcService.reroll()
                }
            }

            // Miniature Discord Rich Presence Card (true Discord profile proportions)
            Item {
                Layout.fillWidth: true
                implicitHeight: discordCard.implicitHeight + 16
                z: 20

                Rectangle {
                    id: discordCard
                    anchors.centerIn: parent
                    width: Math.min(parent.width, 320)
                    implicitHeight: discordCardCol.implicitHeight + 28
                    radius: 12
                    color: Theme.surfaceBg
                    border.width: 1
                    border.color: Theme.borderSubtle
                    opacity: (!DiscordRpcService.enabled) ? 0.55 : (DiscordRpcService.connected ? 1.0 : 0.78)
                    Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                    ColumnLayout {
                        id: discordCardCol
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            z: 1
                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: "Playing"
                                color: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            Text {
                                text: "•••"
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12
                            z: 50

                            // Large icon with hover tooltip (z-lifted above card header)
                            Item {
                                id: iconWrap
                                Layout.alignment: Qt.AlignVCenter
                                width: 60
                                height: 60
                                z: 60

                                Rectangle {
                                    anchors.fill: parent
                                    radius: 10
                                    color: Theme.cardBg
                                    border.width: 1
                                    border.color: iconMouse.containsMouse ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.28) : Theme.borderSubtle
                                    Behavior on border.color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }

                                    Image {
                                        anchors.centerIn: parent
                                        width: 44
                                        height: 44
                                        source: Qt.resolvedUrl("../assets/icons/paithosh.svg")
                                        sourceSize.width: 96
                                        sourceSize.height: 96
                                        smooth: true
                                    }
                                }

                                MouseArea {
                                    id: iconMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.ArrowCursor
                                }

                                Rectangle {
                                    id: rpcVersionTooltip
                                    readonly property bool shown: iconMouse.containsMouse || root.tooltipPinned
                                    anchors.left: parent.left
                                    anchors.bottom: parent.top
                                    anchors.bottomMargin: shown ? 8 : 4
                                    width: tooltipLbl.implicitWidth + 16
                                    height: tooltipLbl.implicitHeight + 10
                                    radius: 7
                                    color: Theme.text
                                    border.width: 1
                                    border.color: Qt.rgba(0, 0, 0, 0.2)
                                    opacity: shown ? 1.0 : 0.0
                                    visible: opacity > 0.01
                                    z: 100
                                    Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                    Behavior on anchors.bottomMargin { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                                    Text {
                                        id: tooltipLbl
                                        anchors.centerIn: parent
                                        text: root.previewTooltipText
                                        color: Theme.surfaceBg
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                    }
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                Layout.alignment: Qt.AlignVCenter
                                spacing: 2

                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: "paithosh"
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 14
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }

                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: root.previewDetailsText
                                    color: Theme.text
                                    opacity: 0.88
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    elide: Text.ElideRight
                                }

                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: root.previewStateText
                                    color: Theme.textSub
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    elide: Text.ElideRight
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.topMargin: 2
                                    spacing: 5
                                    opacity: DiscordRpcService.showElapsed ? 1.0 : 0.0
                                    visible: opacity > 0.01
                                    Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                                    SvgIcon {
                                        sourceName: "clock"
                                        iconSize: 12
                                        color: Theme.ok
                                    }

                                    Text {
                                        text: root.formattedElapsed
                                        color: Theme.ok
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: "Hover the icon above to preview the version tooltip shown on Discord."
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: 11
                elide: Text.ElideRight
            }
        }
    }

    // Presets-First Progressive Disclosure
    SectionLabel { text: "Persona Presets" }
    GridLayout {
        Layout.fillWidth: true
        columns: 2
        columnSpacing: 10
        rowSpacing: 10

        PresetCard {
            title: "Time-of-Day Vibe"
            subtitle: "Rotates status lines from morning coffee to 3AM debugging"
            badge: "Auto"
            searchKeywords: "discord rpc auto time morning night"
            active: DiscordRpcService.preset === "auto"
            onTriggered: DiscordRpcService.preset = "auto"
        }
        PresetCard {
            title: "Elite Linux Larper"
            subtitle: "Kernel flags, 0.2ms bar latency, and peak Wayland ego"
            badge: "Flex"
            searchKeywords: "discord rpc larper linux rice hyprland kernel"
            active: DiscordRpcService.preset === "larper"
            onTriggered: DiscordRpcService.preset = "larper"
        }
        PresetCard {
            title: "Honest Paithosh"
            subtitle: "Vibecoded satire — daily-driving KDE on Fedora"
            badge: "README"
            searchKeywords: "discord rpc satire honest readme kde fedora vibecoded"
            active: DiscordRpcService.preset === "satire"
            onTriggered: DiscordRpcService.preset = "satire"
        }
        PresetCard {
            title: "Stealth Minimal"
            subtitle: "Quiet, understated Paithosh • Wayland status"
            badge: "Clean"
            searchKeywords: "discord rpc minimal clean stealth"
            active: DiscordRpcService.preset === "minimal"
            onTriggered: DiscordRpcService.preset = "minimal"
        }
        PresetCard {
            title: "Now Playing"
            subtitle: "Live track and artist from Mixcloud or MPRIS player"
            badge: "Music"
            searchKeywords: "discord rpc music now playing mixcloud mpris track"
            active: DiscordRpcService.preset === "music"
            onTriggered: DiscordRpcService.preset = "music"
        }
        PresetCard {
            title: "Mixcloud & DJ Vibe"
            subtitle: "Curated DJ set and sidechain RMS ducking lines"
            badge: "DJ"
            searchKeywords: "discord rpc dj mixcloud music sidechain ducking"
            active: DiscordRpcService.preset === "dj"
            onTriggered: DiscordRpcService.preset = "dj"
        }
        PresetCard {
            Layout.columnSpan: 2
            title: "Custom Flex"
            subtitle: "Write your own two-line status with live {window}, {uptime}, {theme} tokens"
            badge: "Custom"
            searchKeywords: "discord rpc custom text details state"
            active: DiscordRpcService.preset === "custom"
            onTriggered: DiscordRpcService.preset = "custom"
        }
    }

    // Smoothly animated Custom Flex inputs (zero dead snap)
    Item {
        id: customFlexWrap
        Layout.fillWidth: true
        readonly property bool shown: DiscordRpcService.preset === "custom"
        Layout.preferredHeight: shown ? customFlexGroup.implicitHeight : 0
        opacity: shown ? 1.0 : 0.0
        clip: true
        Behavior on Layout.preferredHeight { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

        SettingGroup {
            id: customFlexGroup
            width: parent.width

            SettingRow {
                showDivider: false
                title: "Details (Line 1)"
                subtitle: "Primary activity line shown under app name"
                searchKeywords: "discord rpc custom details line 1"
                UI.InputField {
                    id: customDetailsInput
                    Layout.fillWidth: false
                    Layout.preferredWidth: 240
                    fieldHeight: 32
                    radius: 8
                    clearable: false
                    placeholder: "Compiling kernel with -O3..."
                    text: DiscordRpcService.customDetails
                    Connections {
                        target: customDetailsInput.inputItem
                        function onTextEdited() {
                            DiscordRpcService.customDetails = customDetailsInput.text;
                        }
                    }
                }
            }

            SettingRow {
                title: "State (Line 2)"
                subtitle: "Secondary line shown below details"
                searchKeywords: "discord rpc custom state line 2"
                UI.InputField {
                    id: customStateInput
                    Layout.fillWidth: false
                    Layout.preferredWidth: 240
                    fieldHeight: 32
                    radius: 8
                    clearable: false
                    placeholder: "I use Fedora btw..."
                    text: DiscordRpcService.customState
                    Connections {
                        target: customStateInput.inputItem
                        function onTextEdited() {
                            DiscordRpcService.customState = customStateInput.text;
                        }
                    }
                }
            }

            SettingRow {
                title: "Dynamic Flex Tokens"
                subtitle: "Click to insert live desktop values into your custom text"
                searchKeywords: "discord rpc custom token window uptime theme time"
                RowLayout {
                    spacing: 6
                    Repeater {
                        model: ["{window}", "{uptime}", "{theme}", "{time}"]
                        CtrlBtn {
                            required property string modelData
                            text: "+ " + modelData
                            onClicked: {
                                const tok = modelData;
                                if (customDetailsInput.inputFocused) {
                                    const cur = DiscordRpcService.customDetails.trim();
                                    DiscordRpcService.customDetails = cur !== "" ? (cur + " • " + tok) : tok;
                                } else {
                                    const cur = DiscordRpcService.customState.trim();
                                    DiscordRpcService.customState = cur !== "" ? (cur + " • " + tok) : tok;
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Core Presence Settings
    SectionLabel { text: "Presence Behavior" }
    SettingGroup {
        SettingRow {
            showDivider: false
            title: "Yield to Other RPC Apps"
            subtitle: "Disconnect shell presence automatically when another app uses Discord RPC"
            searchKeywords: "discord rpc yield pause game other app auto disconnect"
            CtrlSwitch {
                checked: DiscordRpcService.yieldToOtherRpc
                onToggled: (v) => DiscordRpcService.yieldToOtherRpc = v
            }
        }
        SettingRow {
            title: "Show Active Theme Preset"
            subtitle: "Append current Paithosh theme (" + Theme.activePreset + ") to status line"
            searchKeywords: "discord rpc theme preset show"
            CtrlSwitch {
                checked: DiscordRpcService.showTheme
                onToggled: (v) => DiscordRpcService.showTheme = v
            }
        }
        SettingRow {
            title: "Show Session Elapsed Timer"
            subtitle: "Display live uptime counter on your Discord profile"
            searchKeywords: "discord rpc elapsed timer uptime"
            CtrlSwitch {
                checked: DiscordRpcService.showElapsed
                onToggled: (v) => DiscordRpcService.showElapsed = v
            }
        }
        SettingRow {
            title: "Show Version on Icon Hover"
            subtitle: "Show Paithosh CalVer and commit hash when others hover the icon"
            searchKeywords: "discord rpc version calver commit hash tooltip large_text hover"
            CtrlSwitch {
                checked: DiscordRpcService.showVersion
                onToggled: (v) => DiscordRpcService.showVersion = v
            }
        }
    }

    // Advanced tuning collapsed by default
    AdvancedSection {
        expanded: false
        title: "Advanced RPC Settings"
        subtitle: "Rotation cadence, large icon asset key, and Discord Application ID"

        SettingRow {
            showDivider: false
            title: "Rotation Interval"
            subtitle: "How often preset lines cycle while connected"
            searchKeywords: "discord rpc interval rotation seconds"
            CtrlSlider {
                from: 15; to: 300; stepSize: 15
                unit: "s"
                value: DiscordRpcService.updateInterval
                onMoved: (v) => DiscordRpcService.updateInterval = Math.round(v)
            }
        }

        SettingRow {
            title: "Large Icon Asset Key or URL"
            subtitle: "Required by Discord to display the version hover tooltip"
            searchKeywords: "discord rpc large image asset key url icon"
            UI.InputField {
                id: largeImageInput
                Layout.fillWidth: false
                Layout.preferredWidth: 190
                fieldHeight: 30
                radius: 8
                clearable: false
                fontFamily: Theme.fontMono
                fontSize: 11
                placeholder: DiscordRpcService.defaultLargeImage
                text: DiscordRpcService.largeImage
                Connections {
                    target: largeImageInput.inputItem
                    function onEditingFinished() {
                        DiscordRpcService.largeImage = largeImageInput.text.trim();
                    }
                }
            }
        }

        SettingRow {
            title: "Discord Application ID"
            subtitle: "Custom Developer Portal client ID (reconnects automatically)"
            searchKeywords: "discord rpc client id application developer"
            RowLayout {
                spacing: 8
                UI.InputField {
                    id: clientIdInput
                    Layout.fillWidth: false
                    Layout.preferredWidth: 190
                    fieldHeight: 30
                    radius: 8
                    clearable: false
                    fontFamily: Theme.fontMono
                    fontSize: 11
                    placeholder: DiscordRpcService.defaultClientId
                    text: DiscordRpcService.clientId
                    Connections {
                        target: clientIdInput.inputItem
                        function onEditingFinished() {
                            DiscordRpcService.clientId = clientIdInput.text.trim();
                        }
                    }
                }
                CtrlBtn {
                    text: "Reset"
                    onClicked: {
                        DiscordRpcService.resetClientId();
                        clientIdInput.text = DiscordRpcService.defaultClientId;
                    }
                }
            }
        }
    }
}
