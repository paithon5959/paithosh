import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import ".."
import "../services"
import "common"
import "ui" as UI

ColumnLayout {
    id: wifiPage
    Layout.fillWidth: true
    spacing: Theme.sectionSpacing

    property bool wifiShowPrompt: false
    property bool wifiPromptHidden: false
    property bool wifiPromptShowPassword: false
    property string wifiPromptSsid: ""
    property string wifiPromptPassword: ""
    property string wifiPromptError: ""

    signal promptOpenChanged(bool open)

    onWifiShowPromptChanged: wifiPage.promptOpenChanged(wifiPage.wifiShowPrompt)
    Component.onDestruction: wifiPage.promptOpenChanged(false)

    function openPrompt(ssid, isHidden) {
        wifiPage.wifiPromptHidden = !!isHidden;
        wifiPage.wifiPromptSsid = ssid || "";
        wifiPage.wifiPromptPassword = "";
        wifiPage.wifiPromptShowPassword = false;
        wifiPage.wifiPromptError = "";
        wifiPage.wifiShowPrompt = true;
        Qt.callLater(() => {
            if (wifiPage.wifiPromptHidden) wifiSsidField.forceFocus();
            else wifiPasswordField.forceFocus();
        });
    }

    function closePrompt() {
        wifiPage.wifiShowPrompt = false;
        wifiPage.wifiPromptPassword = "";
        wifiPage.wifiPromptError = "";
        wifiPage.wifiPromptShowPassword = false;
    }

    function submitPrompt() {
        const ssid = wifiPage.wifiPromptSsid.trim();
        if (ssid === "") {
            wifiPage.wifiPromptError = "Enter a network name";
            wifiSsidField.shake();
            wifiSsidField.forceFocus();
            return;
        }
        if (!wifiPage.wifiPromptHidden && wifiPage.wifiPromptPassword.length === 0) {
            wifiPage.wifiPromptError = "Enter the network password";
            wifiPasswordField.shake();
            wifiPasswordField.forceFocus();
            return;
        }
        wifiPage.wifiPromptError = "";
        NetworkService.connectToNetwork(ssid, wifiPage.wifiPromptPassword, wifiPage.wifiPromptHidden);
        closePrompt();
    }

    Connections {
        target: NetworkService
        function onPasswordPromptNeededSsidChanged() {
            const needed = NetworkService.passwordPromptNeededSsid;
            if (needed !== "" && NetworkService.wifiEnabled) {
                wifiPage.openPrompt(needed, false);
                wifiPage.wifiPromptError = "Password required or changed";
            }
        }
    }

    // 1. Radio & active connection status
    UI.SettingGroup {
        UI.SettingRow {
            showDivider: false
            iconName: "wifi"
            iconColor: NetworkService.wifiEnabled && NetworkService.activeSsid !== "Disconnected" && NetworkService.activeSsid !== "Off"
                ? Theme.ok
                : (NetworkService.wifiEnabled ? Theme.text : Theme.textMuted)
            title: "Wi-Fi"
            subtitle: !NetworkService.wifiEnabled
                ? "Turned off"
                : (NetworkService.activeSsid !== "Disconnected" && NetworkService.activeSsid !== "Off"
                    ? ("Connected to " + NetworkService.activeSsid)
                    : (NetworkService.scanning ? "Scanning nearby networks" : "Not connected"))
            UI.Toggle {
                checked: NetworkService.wifiEnabled
                onToggled: (v) => {
                    if (!v) wifiPage.closePrompt();
                    NetworkService.setWifiEnabled(v);
                }
            }
        }
    }

    // 2. Error banner (animated fade + collapse)
    Rectangle {
        id: wifiErrorBanner
        readonly property bool shown: NetworkService.lastError !== ""
        Layout.fillWidth: true
        Layout.preferredHeight: shown ? (wifiErrRow.implicitHeight + 20) : 0
        opacity: shown ? 1.0 : 0.0
        visible: opacity > 0.01 || Layout.preferredHeight > 1
        radius: Theme.radiusCard
        clip: true
        color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.12)
        border.width: 1
        border.color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.38)
        Behavior on Layout.preferredHeight { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }

        RowLayout {
            id: wifiErrRow
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 8 }
            spacing: 10
            SvgIcon { sourceName: "alert-triangle"; iconSize: 15; color: Theme.dangerText }
            Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: NetworkService.lastError
                color: Theme.dangerText
                font.family: Theme.fontSans
                font.pixelSize: 12
                wrapMode: Text.WordWrap
            }
            UI.Button {
                text: "Dismiss"
                variant: "subtle"
                fixedHeight: 26
                onClicked: NetworkService.clearError()
            }
        }
    }

    // 3. Inline expandable connect / hidden network card
    Rectangle {
        id: wifiPromptCard
        readonly property bool shown: wifiPage.wifiShowPrompt && NetworkService.wifiEnabled
        Layout.fillWidth: true
        Layout.preferredHeight: shown ? (promptCol.implicitHeight + 28) : 0
        opacity: shown ? 1.0 : 0.0
        visible: opacity > 0.01 || Layout.preferredHeight > 1
        radius: Theme.radiusCard
        clip: true
        color: Theme.cardBg
        border.width: 1
        border.color: Theme.borderSubtle
        Behavior on Layout.preferredHeight { NumberAnimation { duration: Theme.springMs; easing.type: Theme.motionEasing; easing.overshoot: 0.75 } }
        Behavior on opacity { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }

        ColumnLayout {
            id: promptCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                SvgIcon { sourceName: wifiPage.wifiPromptHidden ? "plus" : "lock"; iconSize: 15; color: Theme.textSub }
                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    elide: Text.ElideRight
                    text: wifiPage.wifiPromptHidden ? "Join hidden network" : ("Connect to " + wifiPage.wifiPromptSsid)
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }
            }

            UI.InputField {
                id: wifiSsidField
                visible: wifiPage.wifiPromptHidden
                Layout.fillWidth: true
                surface: "pill"
                placeholder: "Network name (SSID)"
                text: wifiPage.wifiPromptSsid
                errorText: wifiPage.wifiPromptHidden && wifiPage.wifiPromptError !== "" && wifiPage.wifiPromptSsid.trim() === "" ? wifiPage.wifiPromptError : ""
                onTextChanged: {
                    if (wifiPage.wifiPromptSsid !== text) wifiPage.wifiPromptSsid = text;
                    if (wifiPage.wifiPromptError !== "") wifiPage.wifiPromptError = "";
                }
                onAccepted: wifiPasswordField.forceFocus()
                onEscapePressed: wifiPage.closePrompt()
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                UI.InputField {
                    id: wifiPasswordField
                    Layout.fillWidth: true
                    surface: "pill"
                    placeholder: wifiPage.wifiPromptHidden ? "Password (optional)" : "Password"
                    password: !wifiPage.wifiPromptShowPassword
                    clearable: false
                    text: wifiPage.wifiPromptPassword
                    errorText: (!wifiPage.wifiPromptHidden || wifiPage.wifiPromptSsid.trim() !== "") ? wifiPage.wifiPromptError : ""
                    onTextChanged: {
                        if (wifiPage.wifiPromptPassword !== text) wifiPage.wifiPromptPassword = text;
                        if (wifiPage.wifiPromptError !== "") wifiPage.wifiPromptError = "";
                    }
                    onAccepted: wifiPage.submitPrompt()
                    onEscapePressed: wifiPage.closePrompt()
                }
                UI.Button {
                    iconName: wifiPage.wifiPromptShowPassword ? "eye-off" : "eye"
                    variant: "secondary"
                    fixedWidth: 32
                    fixedHeight: Theme.inputHeight
                    onClicked: wifiPage.wifiPromptShowPassword = !wifiPage.wifiPromptShowPassword
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Item { Layout.fillWidth: true }
                UI.Button {
                    text: "Cancel"
                    variant: "secondary"
                    onClicked: wifiPage.closePrompt()
                }
                UI.Button {
                    text: "Connect"
                    variant: "primary"
                    onClicked: wifiPage.submitPrompt()
                }
            }
        }
    }

    // 4. Available networks header
    RowLayout {
        Layout.fillWidth: true
        visible: NetworkService.wifiEnabled
        spacing: 8
        UI.SectionLabel {
            Layout.fillWidth: false
            Layout.topMargin: 0
            text: "Available networks"
        }
        Text {
            text: String(NetworkService.networks.length)
            color: Theme.textMuted
            font.family: Theme.fontMono
            font.pixelSize: 11
        }
        Item { Layout.fillWidth: true }
        UI.Button {
            iconName: "refresh"
            text: NetworkService.scanning ? "Scanning" : "Scan"
            variant: "secondary"
            enabled: !NetworkService.scanning
            onClicked: NetworkService.refreshNetworks(true)
        }
    }

    // 5. Available networks list
    UI.SettingGroup {
        visible: NetworkService.wifiEnabled
        Repeater {
            model: NetworkService.networks
            delegate: UI.SettingRow {
                required property var modelData
                required property int index
                readonly property bool isConnectingThis: NetworkService.connecting && NetworkService.connectingSsid === modelData.ssid
                showDivider: index > 0
                iconName: {
                    const s = Number(modelData.signal || 0);
                    if (s >= 75) return "wifi-4";
                    if (s >= 50) return "wifi-3";
                    if (s >= 25) return "wifi-2";
                    return "wifi-1";
                }
                iconColor: modelData.inUse ? Theme.ok : Theme.textSub
                title: modelData.ssid
                subtitle: {
                    const parts = [];
                    if (modelData.inUse) parts.push("Connected");
                    else if (modelData.saved) parts.push("Saved");
                    else parts.push(modelData.security ? "Secured" : "Open");
                    if (modelData.band) parts.push(modelData.band);
                    if (modelData.security) parts.push(modelData.security);
                    parts.push(modelData.signal + "%");
                    return parts.join(" • ");
                }
                UI.Button {
                    text: modelData.inUse
                        ? "Disconnect"
                        : (isConnectingThis ? "Connecting" : "Connect")
                    variant: modelData.inUse ? "danger" : "secondary"
                    enabled: !NetworkService.connecting || modelData.inUse
                    onClicked: {
                        if (modelData.inUse) {
                            NetworkService.disconnectActive();
                        } else if (modelData.saved || !modelData.security) {
                            wifiPage.closePrompt();
                            NetworkService.connectToNetwork(modelData.ssid, "", false);
                        } else {
                            wifiPage.openPrompt(modelData.ssid, false);
                        }
                    }
                }
            }
        }

        UI.SettingRow {
            visible: NetworkService.networks.length === 0
            showDivider: false
            iconName: "wifi"
            iconColor: Theme.textMuted
            title: NetworkService.scanning ? "Scanning for networks" : "No networks found"
            subtitle: NetworkService.scanning ? "Looking for nearby access points" : "Try scanning again or join a hidden network"
        }

        UI.SettingRow {
            showDivider: true
            iconName: "plus"
            title: "Hidden network"
            subtitle: "Enter a network name manually"
            UI.Button {
                text: "Join"
                variant: "secondary"
                onClicked: wifiPage.openPrompt("", true)
            }
        }
    }

    // 6. Saved networks & auto-connect (collapsible dropdown)
    UI.AdvancedSection {
        visible: NetworkService.savedNetworks.length > 0
        title: "Saved networks (" + NetworkService.savedNetworks.length + ")"
        subtitle: NetworkService.wifiDevice + " • Manage auto-connect & forget profiles"
        expanded: false

        Repeater {
            model: NetworkService.savedNetworks
            delegate: UI.SettingRow {
                required property var modelData
                required property int index
                showDivider: index > 0
                iconName: modelData.autoconnect ? "lock" : "wifi"
                iconColor: modelData.autoconnect ? Theme.text : Theme.textSub
                title: modelData.name
                subtitle: modelData.autoconnect ? "Auto-connect" : "Manual only"
                RowLayout {
                    spacing: Theme.controlSpacing
                    UI.Toggle {
                        checked: !!modelData.autoconnect
                        onToggled: (v) => NetworkService.setAutoconnect(modelData.uuid, v)
                    }
                    UI.Button {
                        text: "Forget"
                        variant: "danger"
                        onClicked: NetworkService.forgetNetwork(modelData.uuid)
                    }
                }
            }
        }
    }
}
