import QtQuick
import QtQuick.Layouts
import Quickshell
import ".."
import "../services"
import "ui" as UI

ColumnLayout {
    id: root
    Layout.fillWidth: true
    spacing: 12

    property bool spotlightActive: false
    property bool pageMatchesQuery: false
    property var matchesSpotlightFn: null

    signal openPageRequested(string page)

    property bool showNewConfig: false
    property string copiedTag: ""

    function matchesSpotlight(title, subtitle, extraKeywords) {
        return root.matchesSpotlightFn ? root.matchesSpotlightFn(title, subtitle, extraKeywords) : true;
    }

    component SectionLabel: UI.SectionLabel {
        spotlightDimmed: root.spotlightActive && !root.pageMatchesQuery
    }

    component SettingGroup: UI.SettingGroup {}

    component SettingRow: UI.SettingRow {
        spotlightActive: root.spotlightActive
        spotlightMatched: !spotlightActive || root.matchesSpotlight(title, subtitle, searchKeywords)
    }

    component CtrlSwitch: UI.Toggle {}

    component CtrlBtn: UI.Button {
        property bool ghost: false
        variant: danger ? "danger" : (ghost ? "secondary" : "primary")
        active: !ghost
    }

    Component.onCompleted: VpnProxyService.tsPageOpen = true
    Component.onDestruction: VpnProxyService.tsPageOpen = false

    Timer {
        id: tsCopyResetTimer
        interval: 1600
        onTriggered: root.copiedTag = ""
    }

    function copyTsValue(tag, val) {
        if (!val) return;
        Quickshell.execDetached(["wl-copy", val]);
        copiedTag = tag;
        tsCopyResetTimer.restart();
    }

    SectionLabel { text: "WIREGUARD (WG-QUICK)" }

    SettingGroup {
        SettingRow {
            showDivider: false
            iconName: "shield"
            title: VpnProxyService.vpnActive ? ("Active: " + VpnProxyService.activeTunnel) : "No active tunnel"
            subtitle: VpnProxyService.vpnActive
                ? ("Endpoint: " + VpnProxyService.vpnEndpoint + " • DNS: " + VpnProxyService.vpnDns)
                : "Import or paste a wg-quick .conf file to connect"
            RowLayout {
                spacing: 6
                CtrlBtn {
                    text: "Import .conf"
                    onClicked: VpnProxyService.importConfigFile()
                }
                CtrlBtn {
                    text: root.showNewConfig ? "Cancel" : "Paste Config"
                    onClicked: root.showNewConfig = !root.showNewConfig
                }
                CtrlBtn {
                    iconName: "refresh"
                    ghost: true
                    onClicked: VpnProxyService.refresh()
                }
            }
        }
    }

    // Error banner
    Rectangle {
        Layout.fillWidth: true
        visible: VpnProxyService.lastError !== ""
        implicitHeight: vpnErrText.implicitHeight + 16
        radius: 10
        color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.14)
        border.width: 1
        border.color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.45)
        Text {
            id: vpnErrText
            anchors.fill: parent; anchors.margins: 8
            text: VpnProxyService.lastError
            color: Theme.dangerText
            font.family: Theme.fontSans; font.pixelSize: 11
            wrapMode: Text.Wrap
        }
    }

    // Paste / New wg-quick config form
    Rectangle {
        Layout.fillWidth: true
        Layout.topMargin: root.showNewConfig ? 0 : -12
        opacity: root.showNewConfig ? 1.0 : 0.0
        visible: opacity > 0.01
        implicitHeight: root.showNewConfig ? (newCfgCol.implicitHeight + 20) : 0
        radius: 12
        clip: true
        color: Theme.cardBg
        border.width: 1; border.color: Theme.borderSubtle

        Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Behavior on implicitHeight { enabled: !Theme.reduceMotion; NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
        Behavior on Layout.topMargin { enabled: !Theme.reduceMotion; NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

        ColumnLayout {
            id: newCfgCol
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: 10
            spacing: 8

            RowLayout {
                Layout.fillWidth: true; spacing: 8
                Text { text: "Tunnel name:"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 11 }
                Rectangle {
                    Layout.fillWidth: true; height: 28; radius: 7
                    color: Theme.pillBg; border.width: 1; border.color: Theme.borderSubtle
                    TextInput {
                        id: newTunnelName
                        anchors.fill: parent; anchors.margins: 6
                        color: Theme.text; font.family: Theme.fontMono; font.pixelSize: 11
                        text: "wg0"
                        clip: true
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true; height: 110; radius: 8
                color: Theme.pillBg; border.width: 1; border.color: Theme.borderSubtle
                Flickable {
                    anchors.fill: parent; anchors.margins: 6
                    contentWidth: width; contentHeight: newTunnelBody.implicitHeight
                    clip: true
                    TextEdit {
                        id: newTunnelBody
                        width: parent.width
                        color: Theme.text; font.family: Theme.fontMono; font.pixelSize: 10
                        wrapMode: TextEdit.Wrap
                        text: "[Interface]\nPrivateKey = \nAddress = 10.0.0.2/32\nDNS = 1.1.1.1\n\n[Peer]\nPublicKey = \nEndpoint = \nAllowedIPs = 0.0.0.0/0"
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Item { Layout.fillWidth: true }
                CtrlBtn {
                    text: "Save .conf"
                    onClicked: {
                        if (VpnProxyService.saveConfigText(newTunnelName.text, newTunnelBody.text)) {
                            root.showNewConfig = false;
                        }
                    }
                }
            }
        }
    }

    // Tunnel list
    SettingGroup {
        visible: VpnProxyService.tunnels.length > 0
        Repeater {
            model: VpnProxyService.tunnels
            SettingRow {
                required property var modelData
                required property int index
                showDivider: index > 0
                iconName: modelData.active ? "circle-dot" : "circle"
                title: modelData.name + (modelData.active ? " (Connected)" : "")
                subtitle: "Endpoint: " + modelData.endpoint + " • DNS: " + modelData.dns
                RowLayout {
                    spacing: 8
                    CtrlBtn {
                        visible: modelData.userOwned && !modelData.active
                        text: "Delete"
                        onClicked: VpnProxyService.deleteConfig(modelData.name)
                    }
                    CtrlSwitch {
                        checked: modelData.active
                        opacity: (VpnProxyService.busy && VpnProxyService.busyTunnel === modelData.name) ? 0.5 : 1.0
                        onToggled: () => VpnProxyService.toggleTunnel(modelData.name)
                    }
                }
            }
        }
    }

    UI.SectionLabel { text: "TAILSCALE (REMOTE ACCESS)" }

    UI.SettingGroup {
        UI.SettingRow {
            showDivider: false
            iconName: VpnProxyService.tsConnected ? (VpnProxyService.tsShieldsUp ? "lock" : "shield") : "globe"
            iconColor: VpnProxyService.tsConnected ? (VpnProxyService.tsShieldsUp ? Theme.warn : Theme.ok) : Theme.textSub
            title: !VpnProxyService.tsInstalled
                ? "Remote Access VPN Unavailable"
                : ((!VpnProxyService.tsDaemonRunning || !VpnProxyService.tsOperatorReady)
                    ? "Step 1: Enable Remote Access Service"
                    : (!VpnProxyService.tsLoggedIn
                        ? "Step 2: Sign in to Tailscale"
                        : (VpnProxyService.tsConnected
                            ? (VpnProxyService.tsShieldsUp ? "Connected (Incoming Blocked)" : "Remote Access Connected")
                            : "Signed In • Disconnected")))
            subtitle: !VpnProxyService.tsInstalled
                ? "Required VPN package is not installed on this system"
                : ((!VpnProxyService.tsDaemonRunning || !VpnProxyService.tsOperatorReady)
                    ? "One-time setup to start the VPN service for your account"
                    : (!VpnProxyService.tsLoggedIn
                        ? (VpnProxyService.tsWaitingLogin
                            ? "Waiting for browser sign-in to complete..."
                            : "Sign in with Google, GitHub, or Passkey to link this PC")
                        : ((VpnProxyService.tsAccountName !== "" ? VpnProxyService.tsAccountName : "Tailnet")
                            + (VpnProxyService.tsSelfIp !== "" ? (" • " + VpnProxyService.tsSelfIp) : ""))))

            RowLayout {
                spacing: 8
                UI.Button {
                    visible: VpnProxyService.tsInstalled && (!VpnProxyService.tsDaemonRunning || !VpnProxyService.tsOperatorReady)
                    text: VpnProxyService.tsBusy ? "Enabling..." : "Enable Service"
                    variant: "primary"
                    enabled: !VpnProxyService.tsBusy
                    onClicked: VpnProxyService.setupTailscale()
                }
                UI.Button {
                    visible: VpnProxyService.tsInstalled && VpnProxyService.tsDaemonRunning && VpnProxyService.tsOperatorReady && !VpnProxyService.tsLoggedIn && !VpnProxyService.tsWaitingLogin
                    text: VpnProxyService.tsBusy ? "Starting..." : "Sign In"
                    variant: "primary"
                    enabled: !VpnProxyService.tsBusy
                    onClicked: VpnProxyService.tailscaleSignIn("")
                }
                UI.Button {
                    visible: VpnProxyService.tsWaitingLogin && VpnProxyService.tsAuthUrl !== ""
                    text: "Open Login"
                    variant: "primary"
                    onClicked: VpnProxyService.openTailscaleLoginUrl()
                }
                UI.Button {
                    visible: VpnProxyService.tsWaitingLogin
                    text: "Cancel"
                    variant: "subtle"
                    onClicked: VpnProxyService.tailscaleCancelLogin()
                }
                UI.Toggle {
                    visible: VpnProxyService.tsInstalled && VpnProxyService.tsDaemonRunning && VpnProxyService.tsOperatorReady && VpnProxyService.tsLoggedIn
                    checked: VpnProxyService.tsConnected
                    enabled: !VpnProxyService.tsBusy
                    onToggled: (v) => VpnProxyService.tailscaleSetConnected(v)
                }
            }
        }

        // Security toggle: Shields Up (block incoming while staying connected)
        Item {
            Layout.fillWidth: true
            readonly property bool showShieldsRow: VpnProxyService.tsInstalled && VpnProxyService.tsDaemonRunning && VpnProxyService.tsOperatorReady && VpnProxyService.tsConnected
            Layout.preferredHeight: showShieldsRow ? shieldsRowInner.implicitHeight : 0
            opacity: showShieldsRow ? 1.0 : 0.0
            visible: Layout.preferredHeight > 0.5
            clip: true
            Behavior on Layout.preferredHeight { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: Math.max(80, Math.round(Theme.smoothMs * 0.8)); easing.type: Easing.OutCubic } }

            UI.SettingRow {
                id: shieldsRowInner
                anchors.left: parent.left
                anchors.right: parent.right
                showDivider: true
                iconName: "lock"
                iconColor: VpnProxyService.tsShieldsUp ? Theme.warn : Theme.textSub
                title: "Block Incoming Connections"
                subtitle: "Lock remote access from your phone while staying connected"
                UI.Toggle {
                    checked: VpnProxyService.tsShieldsUp
                    enabled: !VpnProxyService.tsBusy
                    onToggled: (v) => VpnProxyService.tailscaleSetShieldsUp(v)
                }
            }
        }

        // P2P & Connection Method single-select dropdown (Direct P2P recommended for lowest latency)
        Item {
            Layout.fillWidth: true
            readonly property bool showMethodsRow: VpnProxyService.tsInstalled && VpnProxyService.tsDaemonRunning && VpnProxyService.tsOperatorReady
            Layout.preferredHeight: showMethodsRow ? methodsRowInner.implicitHeight : 0
            opacity: showMethodsRow ? 1.0 : 0.0
            visible: Layout.preferredHeight > 0.5
            clip: true
            Behavior on Layout.preferredHeight { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: Math.max(80, Math.round(Theme.smoothMs * 0.8)); easing.type: Easing.OutCubic } }

            UI.SettingRow {
                id: methodsRowInner
                anchors.left: parent.left
                anchors.right: parent.right
                showDivider: true
                iconName: "activity"
                title: "Connection Method"
                subtitle: "Direct P2P (UDP) gives the lowest latency"
                searchKeywords: "tailscale p2p direct udp peer relay subnet routes lan connection latency"
                UI.Dropdown {
                    minMenuWidth: 230
                    enabled: !VpnProxyService.tsBusy && !VpnProxyService.tsMethodsBusy
                    options: [
                        { value: "p2p", label: "Direct P2P (Recommended)" },
                        { value: "peer_relay", label: "Peer Relay (UDP)" },
                        { value: "subnet_routes", label: "Subnet Routes" },
                        { value: "lan_access", label: "Local LAN Access" }
                    ]
                    currentValue: VpnProxyService.tsConnectionMode
                    onSelected: (v) => VpnProxyService.tailscaleSetConnectionMode(String(v))
                }
            }
        }
    }

    // Tailscale error banner
    Rectangle {
        Layout.fillWidth: true
        readonly property bool showTsErr: VpnProxyService.tsError !== ""
        Layout.preferredHeight: showTsErr ? (tsErrText.implicitHeight + 16) : 0
        opacity: showTsErr ? 1.0 : 0.0
        visible: Layout.preferredHeight > 0.5
        clip: true
        radius: 10
        color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.14)
        border.width: 1
        border.color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.45)
        Behavior on Layout.preferredHeight { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: Math.max(80, Math.round(Theme.smoothMs * 0.8)); easing.type: Easing.OutCubic } }
        Text {
            id: tsErrText
            anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 8
            text: VpnProxyService.tsError
            color: Theme.dangerText
            font.family: Theme.fontSans; font.pixelSize: 11
            wrapMode: Text.Wrap
        }
    }

    // Phone Remote Access Guide (KDE Connect + Moonlight)
    Item {
        Layout.fillWidth: true
        readonly property bool showGuide: VpnProxyService.tsConnected && VpnProxyService.tsSelfIp !== ""
        Layout.preferredHeight: showGuide ? tsGuideGroup.implicitHeight : 0
        opacity: showGuide ? 1.0 : 0.0
        visible: Layout.preferredHeight > 0.5
        clip: true
        Behavior on Layout.preferredHeight { NumberAnimation { duration: Theme.springMs; easing.type: Theme.motionEasing; easing.overshoot: Theme.springOvershoot } }
        Behavior on opacity { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }

        UI.SettingGroup {
            id: tsGuideGroup
            anchors.left: parent.left
            anchors.right: parent.right

            UI.SettingRow {
                showDivider: false
                iconName: "globe"
                title: "This PC's Tailscale Address"
                subtitle: VpnProxyService.tsSelfIp + (VpnProxyService.tsSelfDns !== "" ? (" • " + VpnProxyService.tsSelfDns) : "")
                monoSubtitle: true
                RowLayout {
                    spacing: 6
                    UI.Button {
                        text: root.copiedTag === "ip" ? "Copied" : "Copy IP"
                        iconName: "copy"
                        variant: "subtle"
                        onClicked: root.copyTsValue("ip", VpnProxyService.tsSelfIp)
                    }
                    UI.Button {
                        visible: VpnProxyService.tsSelfDns !== ""
                        text: root.copiedTag === "dns" ? "Copied" : "Copy DNS"
                        variant: "subtle"
                        onClicked: root.copyTsValue("dns", VpnProxyService.tsSelfDns)
                    }
                }
            }

            UI.SettingRow {
                iconName: "smartphone"
                title: "KDE Connect (Phone)"
                subtitle: "On your phone: Add devices by IP and enter the Tailscale IP above"
                UI.Button {
                    text: "KDE Connect"
                    iconName: "external-link"
                    variant: "secondary"
                    onClicked: root.openPageRequested("kde_connect")
                }
            }

            UI.SettingRow {
                iconName: "monitor"
                title: "Remote Desktop (Moonlight)"
                subtitle: "On your phone: Moonlight → Add PC and enter the Tailscale IP above"
                UI.Button {
                    text: "Remote Desktop"
                    iconName: "external-link"
                    variant: "secondary"
                    onClicked: root.openPageRequested("accessibility")
                }
            }
        }
    }

    // Tailnet Devices list
    Item {
        Layout.fillWidth: true
        readonly property bool showPeers: VpnProxyService.tsConnected && (VpnProxyService.tsPeers || []).length > 0
        Layout.preferredHeight: showPeers ? tsPeersGroup.implicitHeight : 0
        opacity: showPeers ? 1.0 : 0.0
        visible: Layout.preferredHeight > 0.5
        clip: true
        Behavior on Layout.preferredHeight { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: Math.max(80, Math.round(Theme.smoothMs * 0.8)); easing.type: Easing.OutCubic } }

        UI.SettingGroup {
            id: tsPeersGroup
            anchors.left: parent.left
            anchors.right: parent.right
            Repeater {
                model: VpnProxyService.tsPeers || []
                UI.SettingRow {
                    required property var modelData
                    required property int index
                    showDivider: index > 0
                    iconName: (modelData.os === "android" || modelData.os === "iOS") ? "smartphone" : "monitor"
                    iconColor: modelData.online ? Theme.text : Theme.textMuted
                    title: modelData.name || "Device"
                    subtitle: (modelData.ip || "—") + " • " + (modelData.online ? "Online" : "Offline")
                    monoSubtitle: true
                    UI.Button {
                        visible: Boolean(modelData.ip)
                        text: root.copiedTag === ("peer-" + index) ? "Copied" : "Copy"
                        variant: "subtle"
                        onClicked: root.copyTsValue("peer-" + index, modelData.ip)
                    }
                }
            }
        }
    }

    // Advanced Tailscale options (Auth Key + Sign Out)
    Item {
        Layout.fillWidth: true
        readonly property bool showAdv: VpnProxyService.tsInstalled && VpnProxyService.tsDaemonRunning && VpnProxyService.tsOperatorReady
        Layout.preferredHeight: showAdv ? tsAdvSection.implicitHeight : 0
        opacity: showAdv ? 1.0 : 0.0
        visible: Layout.preferredHeight > 0.5
        clip: true
        Behavior on Layout.preferredHeight { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: Math.max(80, Math.round(Theme.smoothMs * 0.8)); easing.type: Easing.OutCubic } }

        UI.AdvancedSection {
            id: tsAdvSection
            anchors.left: parent.left
            anchors.right: parent.right
            expanded: false
            title: "Tailscale Advanced & Session"
            subtitle: "Sign in with an auth key or revoke this device's session"

            UI.SettingRow {
                showDivider: false
                iconName: "lock"
                title: "Sign In with Auth Key"
                subtitle: "Connect headlessly using a pre-generated Tailscale key"
                RowLayout {
                    spacing: 8
                    UI.InputField {
                        id: tsAuthKeyInput
                        Layout.preferredWidth: 210
                        placeholder: "tskey-auth-..."
                        password: true
                        surface: "pill"
                        fontFamily: Theme.fontMono
                        fontSize: 11
                    }
                    UI.Button {
                        text: "Connect"
                        variant: "secondary"
                        enabled: !VpnProxyService.tsBusy && tsAuthKeyInput.text.trim() !== ""
                        onClicked: {
                            VpnProxyService.tailscaleSignIn(tsAuthKeyInput.text);
                            tsAuthKeyInput.text = "";
                        }
                    }
                }
            }

            UI.SettingRow {
                visible: VpnProxyService.tsLoggedIn
                iconName: "power"
                iconColor: Theme.dangerText
                title: "Sign Out Device"
                subtitle: "Deauthorize this PC from your Tailscale account"
                UI.Button {
                    text: "Sign Out"
                    variant: "danger"
                    enabled: !VpnProxyService.tsBusy
                    onClicked: VpnProxyService.tailscaleSignOut()
                }
            }

            UI.SettingRow {
                visible: VpnProxyService.tsInstalled && VpnProxyService.tsDaemonRunning
                iconName: "power"
                iconColor: Theme.dangerText
                title: "Disable Background Service"
                subtitle: "Stop Tailscale completely and prevent auto-start on boot"
                UI.Button {
                    text: "Disable Service"
                    variant: "danger"
                    enabled: !VpnProxyService.tsBusy
                    onClicked: VpnProxyService.disableTailscale()
                }
            }
        }
    }

    SectionLabel { text: "SYSTEM PROXY" }

    SettingGroup {
        SettingRow {
            showDivider: false
            iconName: "repeat"
            title: "Enable System Proxy"
            subtitle: "Apply system & shell proxy settings"
            CtrlSwitch {
                checked: VpnProxyService.proxyEnabled
                onToggled: (v) => VpnProxyService.applyProxySettings(
                    v, httpHostInput.text, httpPortInput.text,
                    socksHostInput.text, socksPortInput.text, VpnProxyService.noProxy
                )
            }
        }
        SettingRow {
            title: "HTTP / HTTPS Proxy"
            subtitle: "Host and port for HTTP/HTTPS traffic"
            RowLayout {
                spacing: 6
                Rectangle {
                    width: 120; height: 26; radius: 6
                    color: Theme.pillBg; border.width: 1; border.color: Theme.borderSubtle
                    TextInput {
                        id: httpHostInput
                        anchors.fill: parent; anchors.margins: 5
                        color: Theme.text; font.family: Theme.fontMono; font.pixelSize: 11
                        text: VpnProxyService.proxyHost
                        clip: true
                    }
                }
                Rectangle {
                    width: 64; height: 26; radius: 6
                    color: Theme.pillBg; border.width: 1; border.color: Theme.borderSubtle
                    TextInput {
                        id: httpPortInput
                        anchors.fill: parent; anchors.margins: 5
                        color: Theme.text; font.family: Theme.fontMono; font.pixelSize: 11
                        text: String(VpnProxyService.proxyPort)
                        clip: true
                    }
                }
            }
        }
        SettingRow {
            title: "SOCKS5 Proxy"
            subtitle: "Host and port for SOCKS5 traffic"
            RowLayout {
                spacing: 6
                Rectangle {
                    width: 120; height: 26; radius: 6
                    color: Theme.pillBg; border.width: 1; border.color: Theme.borderSubtle
                    TextInput {
                        id: socksHostInput
                        anchors.fill: parent; anchors.margins: 5
                        color: Theme.text; font.family: Theme.fontMono; font.pixelSize: 11
                        text: VpnProxyService.socksHost
                        clip: true
                    }
                }
                Rectangle {
                    width: 64; height: 26; radius: 6
                    color: Theme.pillBg; border.width: 1; border.color: Theme.borderSubtle
                    TextInput {
                        id: socksPortInput
                        anchors.fill: parent; anchors.margins: 5
                        color: Theme.text; font.family: Theme.fontMono; font.pixelSize: 11
                        text: String(VpnProxyService.socksPort)
                        clip: true
                    }
                }
                CtrlBtn {
                    text: VpnProxyService.proxyBusy ? "Saving..." : "Apply"
                    onClicked: VpnProxyService.applyProxySettings(
                        VpnProxyService.proxyEnabled, httpHostInput.text, httpPortInput.text,
                        socksHostInput.text, socksPortInput.text, VpnProxyService.noProxy
                    )
                }
            }
        }
    }
}
