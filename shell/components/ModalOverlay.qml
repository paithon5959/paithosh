import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import ".."
import "../services"
import "common"
import "ui" as UI

PanelWindow {
    id: root

    required property var shellState

    readonly property bool isApiConfirm: shellState.modalKind === "" && ModuleApi.confirmOpen
    readonly property var activeAuthService: {
        if (shellState.modalKind !== "" || ModuleApi.confirmOpen) return null;
        if (BackupService.authPromptOpen && shellState.islandApp !== "settings") return BackupService;
        if (StorageService.authPromptOpen && shellState.islandApp !== "settings") return StorageService;
        if (SoftwareService.authPromptOpen && shellState.islandApp !== "software") return SoftwareService;
        return null;
    }
    readonly property bool isSudoAuth: activeAuthService !== null
    readonly property bool isOpen: shellState.modalKind !== "" || ModuleApi.confirmOpen || isSudoAuth
    readonly property string kind: shellState.modalKind

    property string monitorMode: CompositorService.previewMonitorMode
    property int progressVal: 0

    // New-display plug-in modal state
    property string ndLayout: "extend-right"
    property string ndResolution: "1920x1080"
    property int ndRefreshRate: 60
    property bool ndKeepSettings: false
    property var ndResOptions: []
    property var ndHzByRes: ({})
    property var ndHzOptions: []

    function _updateNdHzOptions(resKey, preferredHz) {
        const list = (ndHzByRes && ndHzByRes[resKey]) ? ndHzByRes[resKey] : [60];
        const opts = [];
        for (let i = 0; i < list.length; ++i) {
            opts.push({ value: list[i], label: list[i] + " Hz" });
        }
        ndHzOptions = opts;
        if (list.indexOf(preferredHz) !== -1) {
            ndRefreshRate = preferredHz;
        } else if (list.length > 0) {
            ndRefreshRate = list[0];
        } else {
            ndRefreshRate = 60;
        }
    }

    function _syncNewDisplayState() {
        const info = root.shellState ? root.shellState.pendingNewDisplay : null;
        if (!info) return;
        const isVirt = Boolean(info.isVirtual);
        const hzMap = {};
        const addMode = function(w, h, hz) {
            const wi = Math.round(Number(w) || 0);
            const hi = Math.round(Number(h) || 0);
            const hzi = Math.round(Number(hz) || 60);
            if (wi < 640 || hi < 480 || hzi < 24) return;
            const key = wi + "x" + hi;
            if (!hzMap[key]) hzMap[key] = [];
            if (hzMap[key].indexOf(hzi) === -1) hzMap[key].push(hzi);
        };

        const rawModes = Array.isArray(info.availableModes) ? info.availableModes : [];
        for (let i = 0; i < rawModes.length; ++i) {
            const m = String(rawModes[i] || "").match(/^(\d+)x(\d+)@([\d.]+)/);
            if (m) addMode(m[1], m[2], parseFloat(m[3]));
        }

        if (isVirt || Object.keys(hzMap).length === 0) {
            const presets = [
                [3840, 2160], [2560, 1600], [2560, 1440],
                [1920, 1200], [1920, 1080], [1600, 900], [1280, 720]
            ];
            const rates = [60, 90, 120, 144, 165];
            for (let i = 0; i < presets.length; ++i) {
                for (let j = 0; j < rates.length; ++j) {
                    addMode(presets[i][0], presets[i][1], rates[j]);
                }
            }
        }

        const curW = Math.round(Number(info.width) || 1920);
        const curH = Math.round(Number(info.height) || 1080);
        const curHz = Math.round(Number(info.refreshRate) || 60);
        addMode(curW, curH, curHz);

        const saved = info.savedProfile || null;
        if (saved && saved.width && saved.height) {
            addMode(saved.width, saved.height, saved.refreshRate || 60);
        }

        const resKeys = Object.keys(hzMap);
        resKeys.sort(function(a, b) {
            const pa = a.split("x"), pb = b.split("x");
            const areaDiff = (Number(pb[0]) * Number(pb[1])) - (Number(pa[0]) * Number(pa[1]));
            return areaDiff !== 0 ? areaDiff : (Number(pb[0]) - Number(pa[0]));
        });
        for (let i = 0; i < resKeys.length; ++i) {
            hzMap[resKeys[i]].sort(function(a, b) { return b - a; });
        }

        const resOpts = [];
        for (let i = 0; i < resKeys.length; ++i) {
            resOpts.push({ value: resKeys[i], label: resKeys[i].replace("x", " × ") });
        }
        ndHzByRes = hzMap;
        ndResOptions = resOpts;

        let targetLayout = saved && saved.layout
            ? String(saved.layout)
            : ((isVirt && info.name === RemoteDesktopService.virtualOutput && RemoteDesktopService.vdLayoutMode)
                ? String(RemoteDesktopService.vdLayoutMode)
                : "extend-right");
        if (isVirt && targetLayout === "ext-only") targetLayout = "extend-right";
        ndLayout = targetLayout;

        const targetRes = (saved && saved.width && saved.height)
            ? (Math.round(saved.width) + "x" + Math.round(saved.height))
            : (curW + "x" + curH);
        ndResolution = targetRes;
        _updateNdHzOptions(targetRes, (saved && saved.refreshRate) ? Math.round(saved.refreshRate) : curHz);
        ndKeepSettings = Boolean(saved);
    }

    function _applyNewDisplay() {
        const info = root.shellState ? root.shellState.pendingNewDisplay : null;
        if (!info) return;
        const parts = String(ndResolution || "1920x1080").split("x");
        const w = Math.max(640, parseInt(parts[0], 10) || 1920);
        const h = Math.max(480, parseInt(parts[1], 10) || 1080);
        const hz = Math.max(24, Math.round(ndRefreshRate || 60));

        const isSunshineVirtual = Boolean(info.isVirtual && info.name === RemoteDesktopService.virtualOutput);
        const switchingFromMirror = isSunshineVirtual && RemoteDesktopService.vdLayoutMode === "mirror" && ndLayout !== "mirror";
        if (isSunshineVirtual && ndLayout === "mirror") {
            // Hyprland destroys wl_output on mirrored headless displays, breaking Sunshine wlr-screencopy;
            // route Sunshine output_name directly to the primary display instead.
            RemoteDesktopService.vdLayoutMode = "mirror";
            RemoteDesktopService.applyConfig(true);
        } else if (switchingFromMirror) {
            root.shellState._suppressVirtualModalUntil = Date.now() + 3000;
            RemoteDesktopService.vdLayoutMode = ndLayout;
            RemoteDesktopService.vdResolutionMode = "fixed";
            RemoteDesktopService.vdResolution = w + "x" + h;
            RemoteDesktopService.vdRefreshRate = hz;
            RemoteDesktopService.applyConfig(true);
        } else {
            CompositorService.applyNewDisplayConfig(info.name, ndLayout, w, h, hz, ndKeepSettings);
        }

        const profileKey = String(info.profileKey || info.name || "");
        if (ndKeepSettings) {
            root.shellState.saveDisplayProfile(profileKey, {
                layout: ndLayout,
                width: w,
                height: h,
                refreshRate: hz
            });
            if (isSunshineVirtual && ndLayout !== "mirror" && !switchingFromMirror) {
                RemoteDesktopService.vdLayoutMode = ndLayout;
                RemoteDesktopService.vdResolutionMode = "fixed";
                RemoteDesktopService.vdResolution = w + "x" + h;
                RemoteDesktopService.vdRefreshRate = hz;
                RemoteDesktopService.applyConfig(false);
            }
        } else if (info.savedProfile) {
            root.shellState.removeDisplayProfile(profileKey);
        }
    }

    screen: shellState.activeScreen || shellState.primaryScreen || (Quickshell.screens.length > 0 ? Quickshell.screens[0] : null)
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    color: "transparent"
    visible: Theme.reduceMotion ? true : (isOpen || backdrop.opacity > 0.01)

    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "paithosh-modal"
    WlrLayershell.keyboardFocus: isSudoAuth ? WlrKeyboardFocus.Exclusive : (isOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None)

    Item {
        id: emptyMask
        width: 0
        height: 0
    }

    Item {
        id: fullMask
        anchors.fill: parent
    }

    mask: Region {
        item: root.isOpen ? fullMask : emptyMask
    }

    onKindChanged: {
        if (kind === "progress") {
            progressVal = 0;
            progTimer.restart();
        } else {
            progTimer.stop();
        }
        if (kind === "monitor") {
            monitorMode = CompositorService.previewMonitorMode;
        }
        if (kind === "new-display") {
            _syncNewDisplayState();
        }
        if (kind !== "" || ModuleApi.confirmOpen) {
            modalFocus.forceActiveFocus();
        }
    }

    Connections {
        target: root.shellState
        function onPendingNewDisplayChanged() {
            if (root.kind === "new-display") root._syncNewDisplayState();
        }
    }

    Connections {
        target: ModuleApi
        function onConfirmOpenChanged() {
            if (ModuleApi.confirmOpen) modalFocus.forceActiveFocus();
        }
    }

    onIsOpenChanged: {
        if (isOpen) SoundService.playBubblePop();
    }

    onIsSudoAuthChanged: {
        if (isSudoAuth) {
            sudoPwdField.text = "";
            sudoFocusTimer.restart();
        }
    }

    Component.onCompleted: {
        if (isOpen) SoundService.playBubblePop();
        if (isSudoAuth) {
            sudoPwdField.text = "";
            sudoFocusTimer.restart();
        }
    }

    Timer {
        id: sudoFocusTimer
        interval: 40
        repeat: false
        onTriggered: {
            if (root.isSudoAuth) sudoPwdField.forceFocus();
        }
    }

    Timer {
        id: progTimer
        interval: 240
        repeat: true
        onTriggered: {
            root.progressVal = Math.min(100, root.progressVal + 12);
            if (root.progressVal >= 100) progTimer.stop();
        }
    }

    Item {
        id: modalFocus
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: {
            if (root.isSudoAuth && root.activeAuthService) root.activeAuthService.cancelAuthPrompt();
            else if (root.isApiConfirm) ModuleApi.cancelConfirm();
            else root.shellState.closeModal();
        }
    }

    Rectangle {
        id: backdrop
        readonly property bool isBottom: root.shellState.barPosition === "bottom"
        anchors.fill: parent
        anchors.topMargin: (root.kind === "monitor" && !isBottom) ? (Theme.topOffsetHover + Theme.islandHeight) : 0
        anchors.bottomMargin: (root.kind === "monitor" && isBottom) ? (Theme.topOffsetHover + Theme.islandHeight) : 0
        color: Qt.rgba(0, 0, 0, 0.52)
        opacity: root.isOpen ? 1.0 : 0.0
        visible: opacity > 0.01

        Behavior on opacity {
            NumberAnimation { duration: Theme.reduceMotion ? 100 : 220; easing.type: Easing.OutCubic }
        }

        MouseArea {
            anchors.fill: parent
            enabled: root.isOpen
            hoverEnabled: true
            onClicked: {
                if (root.isSudoAuth && root.activeAuthService) root.activeAuthService.cancelAuthPrompt();
                else if (root.isApiConfirm) ModuleApi.cancelConfirm();
                else root.shellState.closeModal();
            }
        }

        Rectangle {
            id: card
            anchors.horizontalCenter: parent.horizontalCenter
            y: root.kind === "monitor"
                ? (backdrop.isBottom
                    ? (parent.height - height + (root.isOpen ? 0 : 12))
                    : (root.isOpen ? 0 : -12))
                : (parent.height - height) / 2
            transformOrigin: root.kind === "monitor" ? (backdrop.isBottom ? Item.Bottom : Item.Top) : Item.Center
            width: Math.min(parent.width - 32, root.kind === "monitor" ? 640 : (root.kind === "new-display" ? 480 : 380))
            height: cardCol.implicitHeight + 40
            radius: root.isApiConfirm ? Theme.radiusModal : 20
            color: root.isApiConfirm ? Theme.surfaceRaised : Theme.surfaceBg
            border.width: 1
            border.color: Theme.borderSubtle
            clip: true
            scale: Theme.reduceMotion ? 1.0 : (root.isOpen ? 1.0 : 0.92)
            anchors.verticalCenterOffset: Theme.reduceMotion ? 0 : (root.isOpen ? 0 : 10)

            Behavior on width { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
            Behavior on height { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
            Behavior on scale { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.springMs; easing.type: Easing.OutBack; easing.overshoot: 1.25 } }
            Behavior on anchors.verticalCenterOffset { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.springMs; easing.type: Easing.OutBack } }

            ThemeGradientFill {
                anchors.fill: parent
                anchors.margins: 1
                enabled: Theme.surfaceGradientEnabled
                color1: Theme.surfaceBg
                colorMid: Theme.surfaceBgMid
                color2: Theme.surfaceBg2
                cornerRadius: 19
            }

            MouseArea {
                anchors.fill: parent
                onClicked: function(mouse) { mouse.accepted = true; }
            }

            ColumnLayout {
                id: cardCol
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.margins: 20
                spacing: 14

                Text {
                    Layout.fillWidth: true
                    visible: root.kind !== "new-display"
                    text: {
                        if (root.isSudoAuth && root.activeAuthService) return root.activeAuthService.authPromptTitle || "Administrator Authentication";
                        if (root.isApiConfirm && ModuleApi.confirmState) return ModuleApi.confirmState.title;
                        if (root.kind === "confirm") return "Reload " + CompositorService.compositorLabel + " Config?";
                        if (root.kind === "relogin") return "Re-login Required";
                        if (root.kind === "labwc-deprecated") return "Labwc support is ending";
                        if (root.kind === "multi") return "Select Output Profile";
                        if (root.kind === "monitor") return "Display Arrangement";
                        if (root.kind === "progress") return "Updating System Packages";
                        return "";
                    }
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: root.isApiConfirm ? 15 : 16
                    font.weight: root.isApiConfirm ? Font.DemiBold : Font.Bold
                    elide: Text.ElideRight
                }

                Text {
                    Layout.fillWidth: true
                    visible: root.kind !== "new-display" && text !== ""
                    text: {
                        if (root.isSudoAuth && root.activeAuthService) return root.activeAuthService.authPromptDesc || "Enter your sudo password to continue.";
                        if (root.isApiConfirm && ModuleApi.confirmState) return ModuleApi.confirmState.body;
                        if (root.kind === "confirm") return "Unsaved decoration tweaks will be applied immediately across all windows.";
                        if (root.kind === "relogin") return "The Paisho session supervisor was updated. Log out and sign back in to apply the new session binary.";
                        if (root.kind === "labwc-deprecated") return "This is the final Paithosh release supporting Labwc. Floating window features are moving into Hyprland, and future releases will add Niri support. Updates while running Labwc are capped at 2026.12.21.1.";
                        if (root.kind === "multi") return "Choose a display & power preset for your current session:";
                        if (root.kind === "monitor") return "Configure connected monitors or pick a source to share (Discord / OBS):";
                        if (root.kind === "progress") return "Installing hyprland 0.45.2-1 (18.4 MB)...";
                        return "";
                    }
                    color: Theme.textSub
                    font.family: Theme.fontSans
                    font.pixelSize: 13
                    wrapMode: Text.WordWrap
                }

                // Sudo Password Auth Body
                ColumnLayout {
                    visible: root.isSudoAuth
                    Layout.fillWidth: true
                    spacing: 8

                    UI.InputField {
                        id: sudoPwdField
                        Layout.fillWidth: true
                        iconName: "lock"
                        placeholder: "Enter password"
                        password: true
                        clearable: false
                        errorText: root.activeAuthService ? root.activeAuthService.authPromptError : ""
                        surface: "pill"
                        onAccepted: {
                            if (!root.activeAuthService) return;
                            const pwd = sudoPwdField.text;
                            sudoPwdField.text = "";
                            root.activeAuthService.submitAuthPassword(pwd);
                        }
                        onEscapePressed: {
                            if (root.activeAuthService) root.activeAuthService.cancelAuthPrompt();
                        }
                    }
                }

                // Multi-Option Body
                ColumnLayout {
                    visible: root.kind === "multi"
                    Layout.fillWidth: true
                    spacing: 6

                    Repeater {
                        model: [
                            { title: "Presentation (Mirror)", sub: "1920×1080", mode: "mirror" },
                            { title: "Extend Workspace", sub: "2560×1600", mode: "extend-right" },
                            { title: "External Monitor Only", sub: "165Hz", mode: "ext-only" }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            Layout.fillWidth: true
                            height: 42
                            radius: 12
                            color: optMouse.containsMouse ? Theme.cardHover : Qt.rgba(1, 1, 1, 0.07)
                            border.width: 1
                            border.color: Qt.rgba(1, 1, 1, 0.08)
                            scale: optMouse.pressed ? 0.97 : 1.0

                            Behavior on color { ColorAnimation { duration: 150 } }
                            Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack } }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 14
                                anchors.rightMargin: 14
                                Text {
                                    Layout.fillWidth: true
                                    text: modelData.title
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }
                                Text {
                                    text: modelData.sub
                                    color: Theme.textMuted
                                    font.family: Theme.fontMono
                                    font.pixelSize: 11
                                }
                            }

                            MouseArea {
                                id: optMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    CompositorService.applyMonitorLayout(modelData.mode);
                                    root.shellState.closeModal();
                                }
                            }
                        }
                    }
                }

                // Monitor Body
                ColumnLayout {
                    visible: root.kind === "monitor"
                    Layout.fillWidth: true
                    spacing: 10

                    // Display Arrangement
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        Rectangle {
                            Layout.fillWidth: true
                            height: 110
                            radius: 14
                            color: "#060607"
                            border.width: 1
                            border.color: Qt.rgba(1, 1, 1, 0.12)
                            clip: true

                            readonly property var mons: CompositorService.monitorsList()
                            readonly property string nameA: mons.length > 0 ? mons[0].name : "eDP-1"
                            readonly property string resA: mons.length > 0 ? (mons[0].width + "×" + mons[0].height) : "2560×1600"
                            readonly property string nameB: mons.length > 1 ? mons[1].name : "HDMI-A-1"
                            readonly property string resB: mons.length > 1 ? (mons[1].width + "×" + mons[1].height) : "1920×1080"

                            Rectangle {
                                id: primaryMonBox
                                width: 108
                                height: 64
                                radius: 8
                                color: Qt.rgba(1, 1, 1, 0.10)
                                border.width: 1.5
                                border.color: Qt.rgba(1, 1, 1, 0.45)
                                anchors.verticalCenter: parent.verticalCenter
                                x: {
                                    if (root.monitorMode === "extend-left") return 260;
                                    if (root.monitorMode === "mirror") return 174;
                                    if (root.monitorMode === "ext-only") return 96;
                                    return 112;
                                }
                                scale: root.monitorMode === "mirror" ? 0.95 : (root.monitorMode === "ext-only" ? 0.85 : 1.0)
                                opacity: root.monitorMode === "mirror" ? 0.45 : (root.monitorMode === "ext-only" ? 0.20 : 1.0)

                                Behavior on x { NumberAnimation { duration: 380; easing.type: Easing.OutBack } }
                                Behavior on scale { NumberAnimation { duration: 380; easing.type: Easing.OutBack } }
                                Behavior on opacity { NumberAnimation { duration: 260 } }

                                Column {
                                    anchors.centerIn: parent
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: primaryMonBox.parent.nameA; color: Theme.text; font.pixelSize: 11; font.weight: Font.Bold }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: primaryMonBox.parent.resA; color: Theme.textSub; font.pixelSize: 9 }
                                }
                            }

                            Rectangle {
                                id: extMonBox
                                width: 118
                                height: 68
                                radius: 8
                                color: Qt.rgba(1, 1, 1, 0.18)
                                border.width: 1.5
                                border.color: Theme.text
                                anchors.verticalCenter: parent.verticalCenter
                                x: {
                                    if (root.monitorMode === "extend-left") return 124;
                                    if (root.monitorMode === "mirror") return 184;
                                    if (root.monitorMode === "ext-only") return 181;
                                    return 234;
                                }
                                scale: root.monitorMode === "ext-only" ? 1.06 : 1.0

                                Behavior on x { NumberAnimation { duration: 380; easing.type: Easing.OutBack } }
                                Behavior on scale { NumberAnimation { duration: 380; easing.type: Easing.OutBack } }

                                Column {
                                    anchors.centerIn: parent
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: extMonBox.parent.nameB; color: Theme.text; font.pixelSize: 11; font.weight: Font.Bold }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: extMonBox.parent.resB; color: Theme.textSub; font.pixelSize: 9 }
                                }
                            }
                        }

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            columnSpacing: 8
                            rowSpacing: 8

                            Repeater {
                                model: [
                                    { key: "extend-right", label: "Extend Right", sub: "eDP → HDMI" },
                                    { key: "extend-left", label: "Extend Left", sub: "HDMI → eDP" },
                                    { key: "mirror", label: "Mirror", sub: "1 = 2" },
                                    { key: "ext-only", label: "External Only", sub: "HDMI-A-1" }
                                ]
                                delegate: UI.Button {
                                    required property var modelData
                                    text: modelData.label + " (" + modelData.sub + ")"
                                    active: root.monitorMode === modelData.key
                                    fillWidth: true
                                    fontSize: 11
                                    radius: 12
                                    verticalPadding: 8
                                    onClicked: root.monitorMode = modelData.key
                                }
                            }
                        }
                    }
                }

                // New Display Plug-in Body
                ColumnLayout {
                    id: newDisplayBody
                    visible: root.kind === "new-display"
                    Layout.fillWidth: true
                    spacing: 14

                    readonly property var info: root.shellState ? root.shellState.pendingNewDisplay : null
                    readonly property bool isVirt: Boolean(info && info.isVirtual)

                    // Header with icon well + output metadata
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        Rectangle {
                            width: 36
                            height: 36
                            radius: 10
                            color: Theme.surfaceRaised
                            border.width: 1
                            border.color: Theme.borderSubtle

                            SvgIcon {
                                anchors.centerIn: parent
                                sourceName: "monitor"
                                iconSize: 18
                                color: Theme.text
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 2

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: newDisplayBody.isVirt ? "Virtual Display Connected" : "New Display Detected"
                                color: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: 16
                                font.weight: Font.Bold
                                elide: Text.ElideRight
                            }

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: {
                                    const d = newDisplayBody.info;
                                    if (!d) return "";
                                    const sub = d.isVirtual
                                        ? "Remote Desktop"
                                        : ([d.make, d.model].filter(function(x) { return x && x !== ""; }).join(" ") || d.description || "External Display");
                                    return d.name + " • " + sub;
                                }
                                color: Theme.textSub
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                                elide: Text.ElideRight
                            }
                        }
                    }

                    // Live Display Arrangement Preview (with current wallpaper)
                    Rectangle {
                        id: ndPreviewStage
                        Layout.fillWidth: true
                        height: 132
                        radius: 14
                        color: Theme.pillBg
                        border.width: 1
                        border.color: Theme.borderSubtle
                        clip: true

                        readonly property string wpUrl: {
                            const raw = (root.shellState && root.shellState.wallpaperPreviewUrl) ? String(root.shellState.wallpaperPreviewUrl) : "";
                            if (raw === "") return "";
                            if (raw.indexOf("file://") === 0 || raw.indexOf("qrc:") === 0) return raw;
                            return "file://" + raw;
                        }
                        readonly property var priInfo: {
                            const mons = CompositorService.monitorsList();
                            const priName = CompositorService.resolvedPrimaryName();
                            for (let i = 0; i < mons.length; ++i) {
                                if (mons[i].name === priName) return mons[i];
                            }
                            return mons.length > 0 ? mons[0] : { name: "eDP-1", width: 1920, height: 1080, refreshRate: 60 };
                        }
                        readonly property string priName: priInfo ? priInfo.name : "eDP-1"
                        readonly property string priMeta: priInfo ? (priInfo.width + "×" + priInfo.height) : "1920×1080"
                        readonly property string extName: newDisplayBody.info ? newDisplayBody.info.name : "HDMI-A-1"
                        readonly property string extMeta: root.ndResolution.replace("x", "×") + " • " + root.ndRefreshRate + "Hz"
                        readonly property real stageMidX: width / 2

                        // Subtle ambient wallpaper wash behind monitor silhouettes
                        AdaptiveClipRect {
                            anchors.fill: parent
                            anchors.margins: 1
                            radius: 13
                            color: "transparent"
                            visible: ndPreviewStage.wpUrl !== ""
                            Image {
                                anchors.fill: parent
                                source: ndPreviewStage.wpUrl
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                opacity: 0.14
                            }
                        }

                        // Primary Monitor Preview
                        Rectangle {
                            id: ndPriBox
                            width: 126
                            height: 76
                            radius: 9
                            color: Theme.surfaceRaised
                            border.width: 1.5
                            border.color: root.ndLayout === "ext-only" ? Theme.borderSubtle : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.36)
                            clip: true
                            anchors.verticalCenter: parent.verticalCenter
                            x: {
                                const mid = ndPreviewStage.stageMidX;
                                if (root.ndLayout === "extend-left") return mid + 8;
                                if (root.ndLayout === "mirror") return mid - width / 2 - 8;
                                if (root.ndLayout === "ext-only") return mid - width - 16;
                                return mid - width - 8;
                            }
                            scale: root.ndLayout === "mirror" ? 0.94 : (root.ndLayout === "ext-only" ? 0.84 : 1.0)
                            opacity: root.ndLayout === "mirror" ? 0.55 : (root.ndLayout === "ext-only" ? 0.22 : 1.0)

                            Behavior on x { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.springMs; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }
                            Behavior on scale { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.springMs; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }
                            Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }

                            AdaptiveClipRect {
                                anchors.fill: parent
                                anchors.margins: 1.5
                                radius: 7.5
                                color: "transparent"
                                Image {
                                    anchors.fill: parent
                                    source: ndPreviewStage.wpUrl
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    visible: ndPreviewStage.wpUrl !== ""
                                }
                                Rectangle {
                                    anchors.fill: parent
                                    color: Qt.rgba(0, 0, 0, ndPreviewStage.wpUrl !== "" ? 0.44 : 0.10)
                                }
                            }

                            // Mini Dynamic Island indicator
                            Rectangle {
                                anchors.top: parent.top
                                anchors.topMargin: 5
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: 26
                                height: 4
                                radius: 2
                                color: Theme.pillBg
                                border.width: 0.5
                                border.color: Theme.borderSubtle
                            }

                            Column {
                                anchors.centerIn: parent
                                anchors.verticalCenterOffset: 3
                                width: parent.width - 12
                                spacing: 2
                                Text {
                                    width: parent.width
                                    horizontalAlignment: Text.AlignHCenter
                                    text: ndPreviewStage.priName
                                    color: Theme.text
                                    font.family: Theme.fontMono
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    elide: Text.ElideRight
                                }
                                Text {
                                    width: parent.width
                                    horizontalAlignment: Text.AlignHCenter
                                    text: ndPreviewStage.priMeta
                                    color: Theme.textSub
                                    font.family: Theme.fontMono
                                    font.pixelSize: 9
                                    elide: Text.ElideRight
                                }
                            }
                        }

                        // Newly Connected Display Preview
                        Rectangle {
                            id: ndExtBox
                            width: 136
                            height: 82
                            radius: 9
                            color: Theme.surfaceRaised
                            border.width: 1.5
                            border.color: Theme.accent
                            clip: true
                            anchors.verticalCenter: parent.verticalCenter
                            x: {
                                const mid = ndPreviewStage.stageMidX;
                                if (root.ndLayout === "extend-left") return mid - width - 8;
                                if (root.ndLayout === "mirror") return mid - width / 2 + 8;
                                if (root.ndLayout === "ext-only") return mid - width / 2;
                                return mid + 8;
                            }
                            scale: root.ndLayout === "ext-only" ? 1.06 : 1.0

                            Behavior on x { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.springMs; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }
                            Behavior on scale { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.springMs; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                            AdaptiveClipRect {
                                anchors.fill: parent
                                anchors.margins: 1.5
                                radius: 7.5
                                color: "transparent"
                                Image {
                                    anchors.fill: parent
                                    source: ndPreviewStage.wpUrl
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    visible: ndPreviewStage.wpUrl !== ""
                                }
                                Rectangle {
                                    anchors.fill: parent
                                    color: Qt.rgba(0, 0, 0, ndPreviewStage.wpUrl !== "" ? 0.38 : 0.08)
                                }
                            }

                            // Mini Dynamic Island indicator
                            Rectangle {
                                anchors.top: parent.top
                                anchors.topMargin: 5
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: 26
                                height: 4
                                radius: 2
                                color: Theme.pillBg
                                border.width: 0.5
                                border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.55)
                            }

                            Column {
                                anchors.centerIn: parent
                                anchors.verticalCenterOffset: 3
                                width: parent.width - 12
                                spacing: 2
                                Text {
                                    width: parent.width
                                    horizontalAlignment: Text.AlignHCenter
                                    text: ndPreviewStage.extName
                                    color: Theme.text
                                    font.family: Theme.fontMono
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    elide: Text.ElideRight
                                }
                                Text {
                                    width: parent.width
                                    horizontalAlignment: Text.AlignHCenter
                                    text: ndPreviewStage.extMeta
                                    color: Theme.textSub
                                    font.family: Theme.fontMono
                                    font.pixelSize: 9
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }

                    // Layout Mode Cards
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        UI.SectionLabel {
                            text: "Display Mode"
                        }

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            columnSpacing: 8
                            rowSpacing: 8

                            Repeater {
                                model: {
                                    const base = [
                                        { key: "extend-right", label: "Extend Right", sub: "Primary → New" },
                                        { key: "extend-left", label: "Extend Left", sub: "New → Primary" },
                                        { key: "mirror", label: "Mirror", sub: "Duplicate" }
                                    ];
                                    if (!newDisplayBody.isVirt) {
                                        base.push({ key: "ext-only", label: "External Only", sub: "New Only" });
                                    }
                                    return base;
                                }
                                delegate: Rectangle {
                                    id: modeCard
                                    required property var modelData
                                    readonly property bool selected: root.ndLayout === modelData.key
                                    readonly property bool hovered: modeMouse.containsMouse

                                    Layout.fillWidth: true
                                    height: 54
                                    radius: 12
                                    clip: true
                                    color: selected
                                        ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, hovered ? 0.20 : 0.14)
                                        : (hovered ? Theme.cardHover : Theme.cardBg)
                                    border.width: selected ? 1.5 : 1
                                    border.color: selected
                                        ? Theme.accent
                                        : (hovered ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.26) : Theme.borderSubtle)
                                    scale: modeMouse.pressed ? 0.96 : 1.0

                                    Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                    Behavior on border.color { enabled: !Theme.reduceMotion; ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                    Behavior on scale { enabled: !Theme.reduceMotion; NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 10
                                        anchors.rightMargin: 10
                                        spacing: 10

                                        // Mini geometric layout schematic
                                        Rectangle {
                                            width: 38
                                            height: 28
                                            radius: 7
                                            color: modeCard.selected
                                                ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.16)
                                                : Theme.surfaceRaised
                                            border.width: 1
                                            border.color: modeCard.selected
                                                ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45)
                                                : Theme.borderSubtle

                                            Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                            Behavior on border.color { enabled: !Theme.reduceMotion; ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }

                                            // Primary screen glyph
                                            Rectangle {
                                                width: 12
                                                height: 10
                                                radius: 2
                                                visible: modeCard.modelData.key !== "ext-only"
                                                color: "transparent"
                                                border.width: 1.2
                                                border.color: modeCard.selected ? Theme.textSub : Theme.textMuted
                                                anchors.verticalCenter: parent.verticalCenter
                                                x: modeCard.modelData.key === "extend-left" ? 20 : (modeCard.modelData.key === "mirror" ? 10 : 5)
                                                opacity: modeCard.modelData.key === "mirror" ? 0.6 : 1.0
                                            }

                                            // New display glyph
                                            Rectangle {
                                                width: 13
                                                height: 11
                                                radius: 2
                                                color: modeCard.selected
                                                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.35)
                                                    : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.16)
                                                border.width: 1.4
                                                border.color: modeCard.selected ? Theme.accent : Theme.text
                                                anchors.verticalCenter: parent.verticalCenter
                                                x: modeCard.modelData.key === "extend-left"
                                                    ? 5
                                                    : (modeCard.modelData.key === "mirror"
                                                        ? 15
                                                        : (modeCard.modelData.key === "ext-only" ? 12.5 : 20))
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            spacing: 1

                                            Text {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                text: modeCard.modelData.label
                                                color: Theme.text
                                                font.family: Theme.fontSans
                                                font.pixelSize: 12
                                                font.weight: Font.DemiBold
                                                elide: Text.ElideRight
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                text: modeCard.modelData.sub
                                                color: modeCard.selected ? Theme.textSub : Theme.textMuted
                                                font.family: Theme.fontMono
                                                font.pixelSize: 10
                                                elide: Text.ElideRight
                                            }
                                        }
                                    }

                                    MouseArea {
                                        id: modeMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.ndLayout = modeCard.modelData.key
                                    }
                                }
                            }
                        }
                    }

                    // Resolution & Refresh Rate
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 6

                            UI.SectionLabel {
                                text: "Resolution"
                            }

                            UI.Dropdown {
                                Layout.fillWidth: true
                                menuHost: backdrop
                                options: root.ndResOptions
                                currentValue: root.ndResolution
                                minMenuWidth: 180
                                onSelected: (val) => {
                                    root.ndResolution = String(val);
                                    root._updateNdHzOptions(root.ndResolution, root.ndRefreshRate);
                                }
                            }
                        }

                        ColumnLayout {
                            Layout.preferredWidth: 140
                            spacing: 6

                            UI.SectionLabel {
                                text: "Refresh Rate"
                            }

                            UI.Dropdown {
                                Layout.fillWidth: true
                                menuHost: backdrop
                                options: root.ndHzOptions
                                currentValue: root.ndRefreshRate
                                minMenuWidth: 130
                                onSelected: (val) => {
                                    root.ndRefreshRate = Math.round(Number(val) || 60);
                                }
                            }
                        }
                    }

                    // Keep settings checkbox
                    Rectangle {
                        Layout.fillWidth: true
                        height: 40
                        radius: Theme.radiusControl
                        color: keepRowMouse.containsMouse ? Theme.cardHover : Theme.cardBg
                        border.width: 1
                        border.color: root.ndKeepSettings
                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45)
                            : (keepRowMouse.containsMouse ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.26) : Theme.borderSubtle)
                        clip: true
                        scale: keepRowMouse.pressed ? 0.985 : 1.0

                        Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                        Behavior on border.color { enabled: !Theme.reduceMotion; ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                        Behavior on scale { enabled: !Theme.reduceMotion; NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 10

                            UI.Checkbox {
                                checked: root.ndKeepSettings
                                onToggled: (nextVal) => { root.ndKeepSettings = nextVal; }
                            }

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: "Keep settings when plugging in this display"
                                color: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                elide: Text.ElideRight
                            }
                        }

                        MouseArea {
                            id: keepRowMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.ndKeepSettings = !root.ndKeepSettings
                        }
                    }
                }

                // Progress Body
                ColumnLayout {
                    visible: root.kind === "progress"
                    Layout.fillWidth: true
                    spacing: 6

                    Rectangle {
                        Layout.fillWidth: true
                        height: 6
                        radius: 3
                        color: Qt.rgba(1, 1, 1, 0.14)
                        clip: true

                        Rectangle {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            radius: 3
                            color: Theme.text
                            width: parent.width * (root.progressVal / 100.0)
                            Behavior on width { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            text: {
                                if (root.progressVal >= 100) return "Done ✓";
                                if (root.progressVal >= 60) return "Installing hyprland...";
                                if (root.progressVal >= 30) return "Verifying PGP...";
                                return "Downloading...";
                            }
                            color: Theme.textSub
                            font.pixelSize: 11
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            text: root.progressVal + "%"
                            color: Theme.textSub
                            font.family: Theme.fontMono
                            font.pixelSize: 11
                        }
                    }
                }

                // Footer Actions
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.controlSpacing

                    Item { Layout.fillWidth: true }

                    UI.Button {
                        visible: root.isSudoAuth || root.isApiConfirm || root.kind !== "progress" || root.progressVal < 100
                        text: root.isApiConfirm && ModuleApi.confirmState
                            ? ModuleApi.confirmState.cancelText
                            : ((root.kind === "relogin" || root.kind === "labwc-deprecated") ? "Later" : "Cancel")
                        variant: "secondary"
                        onClicked: {
                            if (root.isSudoAuth && root.activeAuthService) root.activeAuthService.cancelAuthPrompt();
                            else if (root.isApiConfirm) ModuleApi.cancelConfirm();
                            else root.shellState.closeModal();
                        }
                    }

                    UI.Button {
                        visible: root.isSudoAuth || root.isApiConfirm || root.kind === "confirm" || root.kind === "relogin" || root.kind === "labwc-deprecated" || root.kind === "monitor" || root.kind === "new-display" || (root.kind === "progress" && root.progressVal >= 100)
                        text: {
                            if (root.isSudoAuth && root.activeAuthService) return root.activeAuthService.authPromptActionLabel || "Authorize";
                            if (root.isApiConfirm && ModuleApi.confirmState) return ModuleApi.confirmState.confirmText;
                            if (root.kind === "relogin") return "Log Out Now";
                            if (root.kind === "labwc-deprecated") return "Switch to Hyprland";
                            if (root.kind === "monitor" || root.kind === "new-display") return "Apply";
                            if (root.kind === "progress") return "Done";
                            return "Confirm";
                        }
                        variant: (root.isApiConfirm && ModuleApi.confirmState && ModuleApi.confirmState.danger) ? "danger" : "primary"
                        active: true
                        onClicked: {
                            if (root.isSudoAuth && root.activeAuthService) {
                                const pwd = sudoPwdField.text;
                                sudoPwdField.text = "";
                                root.activeAuthService.submitAuthPassword(pwd);
                                return;
                            }
                            if (root.isApiConfirm) {
                                ModuleApi.acceptConfirm();
                                return;
                            }
                            if (root.kind === "relogin") {
                                root.shellState.closeModal();
                                root.shellState.requestSessionAction("logout", false);
                                return;
                            }
                            if (root.kind === "labwc-deprecated") {
                                CompositorService.setConfiguredCompositor("hyprland");
                                root.shellState.closeModal();
                                return;
                            }
                            if (root.kind === "confirm") {
                                CompositorService.reloadCompositor();
                            } else if (root.kind === "monitor") {
                                CompositorService.applyMonitorLayout(root.monitorMode);
                            } else if (root.kind === "new-display") {
                                root._applyNewDisplay();
                            }
                            root.shellState.closeModal();
                        }
                    }
                }
            }
        }
    }
}
