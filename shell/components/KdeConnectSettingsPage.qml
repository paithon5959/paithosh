import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import ".."
import "../services"
import "common"
import "ui" as UI

ColumnLayout {
    id: root
    Layout.fillWidth: true
    spacing: 12

    property var shellState: null
    property var selectMenu: null
    property var menuRoot: null
    property bool spotlightActive: false
    property bool pageMatchesQuery: false
    property var matchesSpotlightFn: null

    signal focusRootRequested()

    function isSpotlightActive() {
        return root.spotlightActive;
    }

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

    component CtrlSelect: UI.Dropdown {
        menuRef: root.selectMenu
        menuHost: root.menuRoot
    }

    component CtrlBtn: UI.Button {
        property bool ghost: false
        variant: danger ? "danger" : (ghost ? "secondary" : "primary")
        active: !ghost
    }

    property string confirmUnpairId: ""
    property string inlineFlashKey: ""

    Timer {
        id: unpairResetTimer
        interval: 3200
        repeat: false
        onTriggered: root.confirmUnpairId = ""
    }

    Timer {
        id: kdeFlashResetTimer
        interval: 1400
        repeat: false
        onTriggered: root.inlineFlashKey = ""
    }

    function flashAction(key) {
        root.inlineFlashKey = key;
        kdeFlashResetTimer.restart();
    }

    function pairedDevices() {
        const list = KdeConnectService.devices || [];
        const out = [];
        for (let i = 0; i < list.length; ++i) {
            if (list[i].paired) out.push(list[i]);
        }
        return out;
    }

    function targetDeviceOptions() {
        const opts = ["Auto (First Online)"];
        const list = pairedDevices();
        const counts = {};
        for (let i = 0; i < list.length; ++i) {
            counts[list[i].name] = (counts[list[i].name] || 0) + 1;
        }
        for (let i = 0; i < list.length; ++i) {
            const d = list[i];
            opts.push(counts[d.name] > 1 ? (d.name + " (" + d.id.slice(0, 6) + ")") : d.name);
        }
        return opts;
    }

    function currentTargetOption() {
        const pref = KdeConnectService.preferredDeviceId;
        if (!pref) return "Auto (First Online)";
        const list = pairedDevices();
        const counts = {};
        for (let i = 0; i < list.length; ++i) {
            counts[list[i].name] = (counts[list[i].name] || 0) + 1;
        }
        for (let i = 0; i < list.length; ++i) {
            const d = list[i];
            if (d.id === pref) {
                return counts[d.name] > 1 ? (d.name + " (" + d.id.slice(0, 6) + ")") : d.name;
            }
        }
        return "Auto (First Online)";
    }

    function selectTargetOption(label) {
        if (label === "Auto (First Online)") {
            KdeConnectService.setPreferredDeviceId("");
            return;
        }
        const list = pairedDevices();
        const counts = {};
        for (let i = 0; i < list.length; ++i) {
            counts[list[i].name] = (counts[list[i].name] || 0) + 1;
        }
        for (let i = 0; i < list.length; ++i) {
            const d = list[i];
            const opt = counts[d.name] > 1 ? (d.name + " (" + d.id.slice(0, 6) + ")") : d.name;
            if (opt === label) {
                KdeConnectService.setPreferredDeviceId(d.id);
                return;
            }
        }
    }

    // Hero Status Summary Card
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: kdeHeroRow.implicitHeight + 28
        radius: 12
        clip: true
        color: Theme.cardBg
        border.width: 1
        border.color: KdeConnectService.online
            ? Qt.rgba(Theme.ok.r, Theme.ok.g, Theme.ok.b, 0.38)
            : ((!KdeConnectService.cliAvailable || !KdeConnectService.daemonReady)
                ? Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.42)
                : Theme.borderSubtle)
        Behavior on border.color { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }

        RowLayout {
            id: kdeHeroRow
            anchors.fill: parent
            anchors.margins: 14
            spacing: 10

            Rectangle {
                Layout.alignment: Qt.AlignVCenter
                width: 34; height: 34; radius: 10; clip: true
                color: Theme.surfaceRaised
                border.width: 1
                border.color: Theme.borderSubtle

                SvgIcon {
                    anchors.centerIn: parent
                    sourceName: (!KdeConnectService.cliAvailable || !KdeConnectService.daemonReady) ? "alert-triangle" : "smartphone"
                    iconSize: 16
                    color: (!KdeConnectService.cliAvailable || !KdeConnectService.daemonReady)
                        ? Theme.warn
                        : (KdeConnectService.online ? Theme.ok : Theme.textSub)
                    Behavior on color { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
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
                    text: KdeConnectService.online ? KdeConnectService.deviceName : "KDE Connect"
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }

                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: KdeConnectService.statusSummary
                    color: (!KdeConnectService.cliAvailable || !KdeConnectService.daemonReady) ? Theme.warn : Theme.textSub
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    elide: Text.ElideRight
                }
            }

            CtrlBtn {
                visible: !KdeConnectService.daemonReady && KdeConnectService.cliAvailable
                text: "Start Service"
                iconName: "power"
                onClicked: KdeConnectService.startDaemon()
            }

            CtrlBtn {
                text: KdeConnectService.scanning ? "Scanning..." : "Scan"
                iconName: "refresh"
                ghost: true
                enabled: KdeConnectService.cliAvailable && !KdeConnectService.scanning
                onClicked: KdeConnectService.refresh(true)
            }
        }
    }

    // Smooth Inline Feedback / Error Banner
    Item {
        id: kdeFeedbackWrap
        Layout.fillWidth: true
        readonly property bool shown: KdeConnectService.lastError !== "" || KdeConnectService.lastActionText !== ""
        readonly property bool isErr: KdeConnectService.lastError !== ""
        Layout.preferredHeight: shown ? (kdeFeedbackRow.implicitHeight + 16) : 0
        opacity: shown ? 1.0 : 0.0
        visible: opacity > 0.01
        clip: true
        Behavior on Layout.preferredHeight { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

        Rectangle {
            anchors.fill: parent
            radius: 10
            clip: true
            color: kdeFeedbackWrap.isErr
                ? Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.12)
                : Theme.cardBg
            border.width: 1
            border.color: kdeFeedbackWrap.isErr
                ? Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.42)
                : Theme.borderSubtle

            RowLayout {
                id: kdeFeedbackRow
                anchors.fill: parent
                anchors.margins: 8
                spacing: 8

                SvgIcon {
                    sourceName: kdeFeedbackWrap.isErr ? "alert-triangle" : "check"
                    iconSize: 14
                    color: kdeFeedbackWrap.isErr ? Theme.dangerText : Theme.textSub
                }
                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: kdeFeedbackWrap.isErr ? KdeConnectService.lastError : KdeConnectService.lastActionText
                    color: kdeFeedbackWrap.isErr ? Theme.dangerText : Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: 12
                    elide: Text.ElideRight
                }
                CtrlBtn {
                    iconName: "close"
                    ghost: true
                    onClicked: KdeConnectService.clearStatus()
                }
            }
        }
    }

    // Tier 1: Presets-First
    SectionLabel { text: "Quick Profiles" }
    GridLayout {
        Layout.fillWidth: true
        columns: 3
        columnSpacing: 10
        rowSpacing: 10

        PresetCard {
            iconName: "smartphone"
            title: "Quick Drop"
            subtitle: "Auto-send dropped files"
            badge: "Default"
            searchKeywords: "kde connect quick drop preset automatic"
            active: KdeConnectService.preset === "quick_drop"
            onTriggered: KdeConnectService.applyPreset("quick_drop")
        }
        PresetCard {
            iconName: "bell-off"
            title: "Manual Only"
            subtitle: "Disable Island file drop"
            badge: "Quiet"
            searchKeywords: "kde connect manual quiet disable drop"
            active: KdeConnectService.preset === "manual"
            onTriggered: KdeConnectService.applyPreset("manual")
        }
        PresetCard {
            iconName: "bolt"
            title: "Low Power"
            subtitle: "30s sync • drop ready"
            badge: "30s"
            searchKeywords: "kde connect low power battery polling interval"
            active: KdeConnectService.preset === "low_power"
            onTriggered: KdeConnectService.applyPreset("low_power")
        }
    }

    // Tier 2A: Devices
    SectionLabel { text: "Devices" }
    SettingGroup {
        SettingRow {
            visible: (KdeConnectService.devices || []).length === 0
            showDivider: false
            iconName: "smartphone"
            title: "No devices found"
            subtitle: "Open KDE Connect on your phone on the same Wi-Fi, then click Scan"
            searchKeywords: "kde connect devices empty scan"
        }

        Repeater {
            model: KdeConnectService.devices || []
            delegate: SettingRow {
                required property var modelData
                required property int index
                showDivider: index > 0
                iconName: "smartphone"
                iconColor: modelData.online ? Theme.ok : Theme.textSub
                title: modelData.name
                subtitle: modelData.online
                    ? "Connected"
                    : (modelData.paired
                        ? "Paired • Offline"
                        : (modelData.reachable ? "Nearby • Ready to pair" : "Offline"))
                searchKeywords: "kde connect device pair unpair default " + modelData.name

                RowLayout {
                    spacing: 6

                    CtrlBtn {
                        visible: modelData.paired
                        text: KdeConnectService.preferredDeviceId === modelData.id ? "Default" : "Set Default"
                        ghost: KdeConnectService.preferredDeviceId !== modelData.id
                        onClicked: {
                            KdeConnectService.setPreferredDeviceId(
                                KdeConnectService.preferredDeviceId === modelData.id ? "" : modelData.id
                            );
                        }
                    }

                    CtrlBtn {
                        visible: !modelData.paired && modelData.reachable
                        text: "Pair"
                        onClicked: KdeConnectService.pairDevice(modelData.id)
                    }

                    CtrlBtn {
                        visible: modelData.paired
                        text: root.confirmUnpairId === modelData.id ? "Confirm Unpair" : "Unpair"
                        danger: true
                        ghost: root.confirmUnpairId !== modelData.id
                        onClicked: {
                            if (root.confirmUnpairId === modelData.id) {
                                root.confirmUnpairId = "";
                                unpairResetTimer.stop();
                                KdeConnectService.unpairDevice(modelData.id);
                            } else {
                                root.confirmUnpairId = modelData.id;
                                unpairResetTimer.restart();
                            }
                        }
                    }
                }
            }
        }
    }

    // Tier 2B: Quick Actions & Sharing
    SectionLabel { text: "Quick Actions & Sharing" }
    SettingGroup {
        SettingRow {
            showDivider: false
            iconName: "bell"
            title: "Ping Phone"
            subtitle: "Send an instant test alert with an optional message"
            searchKeywords: "kde connect ping message alert phone"

            RowLayout {
                spacing: 8
                UI.InputField {
                    id: kdePingInput
                    Layout.fillWidth: false
                    Layout.preferredWidth: 170
                    fieldHeight: 30
                    radius: Theme.radiusControl
                    clearable: false
                    placeholder: "Optional message..."
                    onEscapePressed: root.focusRootRequested()
                    onAccepted: {
                        if (KdeConnectService.online) {
                            KdeConnectService.ping("", text);
                            root.flashAction("ping");
                        }
                    }
                }
                CtrlBtn {
                    text: root.inlineFlashKey === "ping" ? "Pinged!" : "Ping"
                    ghost: true
                    enabled: KdeConnectService.online
                    onClicked: {
                        KdeConnectService.ping("", kdePingInput.text);
                        root.flashAction("ping");
                    }
                }
            }
        }

        SettingRow {
            iconName: "message-square"
            title: "Share Text or Link"
            subtitle: "Send a note or URL directly to " + KdeConnectService.deviceName
            searchKeywords: "kde connect share text url link"

            RowLayout {
                spacing: 8
                UI.InputField {
                    id: kdeShareInput
                    Layout.fillWidth: false
                    Layout.preferredWidth: 170
                    fieldHeight: 30
                    radius: Theme.radiusControl
                    clearable: false
                    placeholder: "Paste link or note..."
                    onEscapePressed: root.focusRootRequested()
                    onAccepted: {
                        if (KdeConnectService.online && text.trim().length > 0) {
                            KdeConnectService.shareText(text, "");
                            text = "";
                            root.flashAction("text");
                        }
                    }
                }
                CtrlBtn {
                    text: root.inlineFlashKey === "text" ? "Shared!" : "Share"
                    ghost: true
                    enabled: KdeConnectService.online && kdeShareInput.text.trim().length > 0
                    onClicked: {
                        KdeConnectService.shareText(kdeShareInput.text, "");
                        kdeShareInput.text = "";
                        root.flashAction("text");
                    }
                }
            }
        }

        SettingRow {
            iconName: "file"
            title: "Send File"
            subtitle: "Choose a local file to transfer to " + KdeConnectService.deviceName
            searchKeywords: "kde connect send file transfer picker"
            CtrlBtn {
                text: "Choose File..."
                iconName: "folder"
                ghost: true
                enabled: KdeConnectService.online
                onClicked: {
                    if (!root.shellState) return;
                    root.shellState.openFilePicker({
                        title: "Send File to " + KdeConnectService.deviceName,
                        acceptLabel: "Send",
                        sourceLabel: "KDE Connect",
                        returnSettingsPage: "kde_connect",
                        onSelected: function(path) {
                            if (path && path !== "") KdeConnectService.handleIslandDrop([path]);
                        }
                    });
                }
            }
        }

        SettingRow {
            iconName: "smartphone"
            title: "Quick Actions"
            subtitle: "Send clipboard, ring to locate phone, or browse storage"
            searchKeywords: "kde connect clipboard ring find phone browse files mount"
            RowLayout {
                spacing: 6
                CtrlBtn {
                    text: root.inlineFlashKey === "clip" ? "Sent!" : "Clipboard"
                    ghost: true
                    enabled: KdeConnectService.online
                    onClicked: {
                        KdeConnectService.sendClipboard("");
                        root.flashAction("clip");
                    }
                }
                CtrlBtn {
                    text: root.inlineFlashKey === "ring" ? "Ringing..." : "Ring"
                    ghost: true
                    enabled: KdeConnectService.online
                    onClicked: {
                        KdeConnectService.ring("");
                        root.flashAction("ring");
                    }
                }
                CtrlBtn {
                    text: "Browse Files"
                    ghost: true
                    enabled: KdeConnectService.online
                    onClicked: KdeConnectService.browseFiles("")
                }
            }
        }

        SettingRow {
            iconName: "lock"
            title: "Screen Lock"
            subtitle: "Remotely lock or unlock your connected phone"
            searchKeywords: "kde connect lock unlock screen phone"
            RowLayout {
                spacing: 6
                CtrlBtn {
                    text: "Lock"
                    iconName: "lock"
                    ghost: true
                    enabled: KdeConnectService.online
                    onClicked: KdeConnectService.lockDevice("")
                }
                CtrlBtn {
                    text: "Unlock"
                    iconName: "unlock"
                    ghost: true
                    enabled: KdeConnectService.online
                    onClicked: KdeConnectService.unlockDevice("")
                }
            }
        }
    }

    // Tier 2C: Dynamic Island Drop-to-Send
    SectionLabel { text: "Dynamic Island Drop-to-Send" }
    SettingGroup {
        SettingRow {
            showDivider: false
            iconName: "arrow-up"
            title: "Drop Files onto Dynamic Island"
            subtitle: "Check phone connection before sending dragged files"
            searchKeywords: "kde connect dynamic island drag drop file manager"
            CtrlSwitch {
                checked: KdeConnectService.dropEnabled
                onToggled: (v) => KdeConnectService.dropEnabled = v
            }
        }

        SettingRow {
            iconName: "smartphone"
            title: "Target Device"
            subtitle: "Preferred phone used for Dynamic Island drops"
            searchKeywords: "kde connect target default device drop"
            CtrlSelect {
                options: root.targetDeviceOptions()
                currentText: root.currentTargetOption()
                onSelected: (v) => root.selectTargetOption(v)
            }
        }

        SettingRow {
            iconName: "external-link"
            title: "Open Dashboard When Offline"
            subtitle: "Open the KDE Connect tab if a drop occurs while disconnected"
            searchKeywords: "kde connect drop offline dashboard"
            CtrlSwitch {
                checked: KdeConnectService.dropOpenOnOffline
                onToggled: (v) => KdeConnectService.dropOpenOnOffline = v
            }
        }

        SettingRow {
            iconName: "volume"
            title: "Delivery Sound Cue"
            subtitle: "Play a subtle sound when file sharing completes"
            searchKeywords: "kde connect sound audio notification cue"
            CtrlSwitch {
                checked: KdeConnectService.dropSoundEnabled
                onToggled: (v) => KdeConnectService.dropSoundEnabled = v
            }
        }
    }

    // Tier 2D: Connection Backends
    SectionLabel { text: "Connection Backends" }
    SettingGroup {
        SettingRow {
            visible: (KdeConnectService.backends || []).length === 0
            showDivider: false
            iconName: "wifi"
            title: "Transport backends unavailable"
            subtitle: "Waiting for background service to report available transports"
        }

        Repeater {
            model: KdeConnectService.backends || []
            delegate: SettingRow {
                required property var modelData
                required property int index
                showDivider: index > 0
                iconName: modelData.id === "lan" ? "wifi" : "link"
                title: modelData.label
                subtitle: modelData.id === "lan"
                    ? "Discover and sync paired phones over local Wi-Fi"
                    : "Discover and sync devices over Bluetooth"
                searchKeywords: "kde connect backend transport " + modelData.label + " " + modelData.id
                CtrlSwitch {
                    checked: modelData.enabled
                    onToggled: (v) => KdeConnectService.setBackendEnabled(modelData.id, v)
                }
            }
        }
    }

    // Tier 3: Collapsed Advanced & Diagnostics
    AdvancedSection {
        expanded: false
        title: "Advanced & Diagnostics"
        subtitle: "Refresh cadence, notifications, remote commands & service checks"

        SettingRow {
            showDivider: false
            iconName: "clock"
            title: "Background Refresh Interval"
            subtitle: "How often Paithosh checks connected device status"
            searchKeywords: "kde connect polling refresh interval seconds"
            CtrlSlider {
                from: 5; to: 60; stepSize: 5
                unit: "s"
                value: KdeConnectService.pollIntervalSec
                onMoved: (v) => KdeConnectService.setPollIntervalSec(v)
            }
        }

        SettingRow {
            iconName: "bell"
            title: "Phone Notifications"
            subtitle: (KdeConnectService.notifications || []).length > 0
                ? (KdeConnectService.notifications.length + " active notification(s) loaded")
                : "Fetch active notifications from your connected phone"
            searchKeywords: "kde connect notifications list"
            CtrlBtn {
                text: "Fetch"
                ghost: true
                enabled: KdeConnectService.online
                onClicked: KdeConnectService.loadNotifications("")
            }
        }

        Item {
            Layout.fillWidth: true
            readonly property bool shown: (KdeConnectService.notifications || []).length > 0
            Layout.preferredHeight: shown ? (notifListCol.implicitHeight + 16) : 0
            opacity: shown ? 1.0 : 0.0
            visible: opacity > 0.01
            clip: true
            Behavior on Layout.preferredHeight { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

            ColumnLayout {
                id: notifListCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: 56
                anchors.rightMargin: 14
                anchors.topMargin: 4
                spacing: 4

                Repeater {
                    model: KdeConnectService.notifications || []
                    delegate: Text {
                        required property string modelData
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: "• " + modelData
                        color: Theme.textSub
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        elide: Text.ElideRight
                    }
                }
            }
        }

        SettingRow {
            iconName: "terminal"
            title: "Remote Commands"
            subtitle: (KdeConnectService.remoteCommands || []).length > 0
                ? (KdeConnectService.remoteCommands.length + " command(s) available")
                : "Load configured remote commands from your phone"
            searchKeywords: "kde connect remote commands execute"
            CtrlBtn {
                text: "Load"
                ghost: true
                enabled: KdeConnectService.online
                onClicked: KdeConnectService.loadRemoteCommands("")
            }
        }

        Item {
            Layout.fillWidth: true
            readonly property bool shown: (KdeConnectService.remoteCommands || []).length > 0
            Layout.preferredHeight: shown ? (cmdListCol.implicitHeight + 12) : 0
            opacity: shown ? 1.0 : 0.0
            visible: opacity > 0.01
            clip: true
            Behavior on Layout.preferredHeight { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

            ColumnLayout {
                id: cmdListCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: 56
                anchors.rightMargin: 14
                anchors.topMargin: 4
                spacing: 6

                Repeater {
                    model: KdeConnectService.remoteCommands || []
                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 8
                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: modelData.label
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            elide: Text.ElideRight
                        }
                        CtrlBtn {
                            text: "Run"
                            ghost: true
                            enabled: KdeConnectService.online
                            onClicked: KdeConnectService.executeRemoteCommand(modelData.id, "")
                        }
                    }
                }
            }
        }

        SettingRow {
            iconName: "shield"
            title: "Device Identity & Certificate"
            subtitle: KdeConnectService.localDeviceId !== ""
                ? ("Host ID: " + KdeConnectService.localDeviceId)
                : "Local device identifier unavailable"
            searchKeywords: "kde connect encryption certificate fingerprint id"
            CtrlBtn {
                text: "Fingerprint"
                ghost: true
                enabled: KdeConnectService.deviceId !== ""
                onClicked: KdeConnectService.loadEncryptionInfo("")
            }
        }

        Item {
            Layout.fillWidth: true
            readonly property bool shown: KdeConnectService.encryptionInfo !== ""
            Layout.preferredHeight: shown ? (encInfoLbl.implicitHeight + 14) : 0
            opacity: shown ? 1.0 : 0.0
            visible: opacity > 0.01
            clip: true
            Behavior on Layout.preferredHeight { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

            Text {
                id: encInfoLbl
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: 56
                anchors.rightMargin: 14
                anchors.topMargin: 4
                text: KdeConnectService.encryptionInfo
                color: Theme.textSub
                font.family: Theme.fontMono
                font.pixelSize: 10
                wrapMode: Text.WrapAnywhere
            }
        }

        SettingRow {
            iconName: "info"
            iconColor: (!KdeConnectService.cliAvailable || !KdeConnectService.daemonReady) ? Theme.warn : Theme.textSub
            title: "Service Diagnostics"
            subtitle: "CLI: " + (KdeConnectService.cliAvailable ? "Ready" : "Missing") + " • Daemon: " + (KdeConnectService.daemonReady ? "Running" : "Stopped")
            searchKeywords: "kde connect daemon kdeconnectd kdeconnect-cli diagnostics"
            CtrlBtn {
                text: "Start Daemon"
                ghost: true
                enabled: KdeConnectService.cliAvailable
                onClicked: KdeConnectService.startDaemon()
            }
        }
    }
}
