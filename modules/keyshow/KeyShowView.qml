import QtQuick
import QtQuick.Layouts
import qs
import qs.components
import qs.components.common
import qs.components.ui as UI

FocusScope {
    id: root

    required property var shellState
    required property var api
    required property var moduleService
    required property string moduleDir

    implicitWidth: 720
    implicitHeight: 500

    readonly property bool isEnabled: moduleService ? moduleService.enabled : false
    readonly property bool permissionDenied: moduleService ? moduleService.permissionDenied : false
    readonly property bool grantingAccess: moduleService ? moduleService.grantingAccess : false
    readonly property bool previewActive: moduleService ? moduleService.previewActive : false
    readonly property string activePreset: moduleService ? moduleService.preset : "compact"
    readonly property string anchorEdge: moduleService ? moduleService.anchor : "bottom"
    readonly property int marginVal: moduleService ? moduleService.margin : 28
    readonly property int timeoutVal: moduleService ? moduleService.timeoutMs : 1500
    readonly property int maxWidthVal: moduleService ? moduleService.maxWidth : 560
    readonly property int fontSizeVal: moduleService ? moduleService.fontSize : 18
    readonly property bool showModifiers: moduleService ? moduleService.showModifiers : true
    readonly property var liveKeyItems: moduleService ? moduleService.keyItems : []
    readonly property bool isChromatic: Theme.accent.hslSaturation >= 0.08
    readonly property string wallpaperSource: {
        if (Theme.wallpapersDisabled || !root.shellState) return "";
        const raw = String(root.shellState.wallpaperPreviewUrl || "").trim();
        if (raw === "") return "";
        if (raw.indexOf("://") !== -1) return raw;
        return "file://" + raw;
    }
    readonly property var previewSampleItems: {
        if (root.liveKeyItems && root.liveKeyItems.length > 0) return root.liveKeyItems;
        const base = [
            { label: "Super", special: true, isMod: true },
            { label: "Shift", special: true, isMod: true },
            { label: "K", special: false, isMod: false },
            { label: "h", special: false, isMod: false },
            { label: "i", special: false, isMod: false },
            { label: "Enter", special: true, isMod: false }
        ];
        return root.showModifiers ? base : base.filter(function(it) { return !it.isMod; });
    }

    readonly property string statusCopy: {
        if (root.permissionDenied) return "Input access required";
        if (root.previewActive) return "Showing live preview";
        if (root.isEnabled) return "Listening for keystrokes";
        return "Paused";
    }

    Keys.onEscapePressed: function(event) {
        if (root.previewActive && root.moduleService) {
            root.moduleService.stopPreview();
            event.accepted = true;
        }
    }

    component PresetCard: Rectangle {
        id: pc
        property string presetId: ""
        property string title: ""
        property string meta: ""
        property bool active: root.activePreset === presetId

        Layout.fillWidth: true
        implicitHeight: 68
        radius: 11
        clip: true
        color: pc.active
            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.15)
            : (pcMouse.containsMouse ? Theme.cardHover : Theme.cardBg)
        border.width: pc.active ? 1.5 : 1
        border.color: pc.active
            ? Theme.accent
            : (pcMouse.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42) : Theme.borderSubtle)
        scale: pcMouse.pressed ? 0.96 : 1.0

        Behavior on color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
        Behavior on border.color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 12
            spacing: 4

            Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: pc.title
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: 13
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }

            Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: pc.meta
                color: pc.active ? Theme.textSub : Theme.textMuted
                font.family: Theme.fontMono
                font.pixelSize: 11
                elide: Text.ElideRight
            }
        }

        MouseArea {
            id: pcMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                if (root.moduleService) root.moduleService.applyPreset(pc.presetId);
            }
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.surfaceBg
        clip: true

        Flickable {
            anchors.fill: parent
            contentWidth: width
            contentHeight: contentCol.implicitHeight + 32
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            ColumnLayout {
                id: contentCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 16
                spacing: 12

                // Header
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
                            sourceName: "keyboard"
                            iconSize: 18
                            color: root.permissionDenied ? Theme.warn : Theme.textSub
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 2

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: "KeyShow"
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 17
                            font.weight: Font.Bold
                            elide: Text.ElideRight
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: root.statusCopy
                            color: root.permissionDenied ? Theme.warn : Theme.textMuted
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                    }

                    UI.Button {
                        variant: "secondary"
                        text: root.previewActive ? "Stop Preview" : "Preview"
                        onClicked: {
                            if (!root.moduleService) return;
                            if (root.previewActive) root.moduleService.stopPreview();
                            else root.moduleService.triggerPreview();
                        }
                    }

                    UI.Toggle {
                        checked: root.isEnabled
                        onToggled: function(val) {
                            if (root.moduleService) root.moduleService.enabled = val;
                        }
                    }
                }

                // Conditional permission recovery banner
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: permRow.implicitHeight + 20
                    radius: 12
                    clip: true
                    color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.12)
                    border.width: 1
                    border.color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.40)
                    opacity: root.permissionDenied ? 1.0 : 0.0
                    visible: opacity > 0.01

                    Behavior on opacity {
                        NumberAnimation {
                            duration: Theme.smoothMs
                            easing.type: Easing.OutCubic
                        }
                    }

                    RowLayout {
                        id: permRow
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 10

                        SvgIcon {
                            sourceName: "shield"
                            iconSize: 18
                            color: Theme.warn
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 2

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: "Input permission needed"
                                color: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: "Grant read access to keyboard events so KeyShow can display keystrokes."
                                color: Theme.textSub
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                                wrapMode: Text.WordWrap
                            }
                        }

                        UI.Button {
                            variant: "primary"
                            text: root.grantingAccess ? "Granting..." : "Grant Input Access"
                            enabled: !root.grantingAccess
                            onClicked: {
                                authModal.errorText = "";
                                passInput.clear();
                                authModal.open = true;
                                Qt.callLater(function() { passInput.forceFocus(); });
                            }
                        }
                    }
                }

                // Embedded Live Preview stage (with user's desktop wallpaper)
                AdaptiveClipRect {
                    id: previewStage
                    Layout.fillWidth: true
                    implicitHeight: 156
                    radius: 12
                    color: Theme.cardBg
                    border.width: 1
                    border.color: Theme.borderSubtle

                    readonly property bool isLeft: root.anchorEdge === "left" || root.anchorEdge === "top-left" || root.anchorEdge === "bottom-left"
                    readonly property bool isRight: root.anchorEdge === "right" || root.anchorEdge === "top-right" || root.anchorEdge === "bottom-right"
                    readonly property bool isTop: root.anchorEdge === "top" || root.anchorEdge === "top-left" || root.anchorEdge === "top-right"
                    readonly property bool isBottom: root.anchorEdge === "bottom" || root.anchorEdge === "bottom-left" || root.anchorEdge === "bottom-right"
                    readonly property real stagePad: Math.max(10, Math.min(26, Math.round(root.marginVal * 0.35)))
                    readonly property real previewFont: Math.max(11, Math.min(22, Math.round(root.fontSizeVal * 0.82)))
                    readonly property bool hasWallpaper: previewBgImg.status === Image.Ready

                    Image {
                        id: previewBgImg
                        anchors.fill: parent
                        source: root.wallpaperSource
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        smooth: true
                        mipmap: true
                        opacity: status === Image.Ready ? 1.0 : 0.0
                        Behavior on opacity {
                            enabled: !Theme.reduceMotion
                            NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
                        }
                    }

                    // Subtle contrast scrim over wallpaper
                    Rectangle {
                        anchors.fill: parent
                        color: Qt.rgba(Theme.pillBg.r, Theme.pillBg.g, Theme.pillBg.b, previewStage.hasWallpaper ? 0.24 : 0.0)
                        Behavior on color {
                            enabled: !Theme.reduceMotion
                            ColorAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
                        }
                    }

                    // Subtle corner label
                    Rectangle {
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.margins: 10
                        visible: !(previewStage.isTop && previewStage.isLeft)
                        implicitWidth: previewTag.implicitWidth + (previewStage.hasWallpaper ? 12 : 0)
                        implicitHeight: previewTag.implicitHeight + (previewStage.hasWallpaper ? 6 : 0)
                        radius: 6
                        color: previewStage.hasWallpaper ? Qt.rgba(Theme.pillBg.r, Theme.pillBg.g, Theme.pillBg.b, 0.72) : "transparent"

                        Text {
                            id: previewTag
                            anchors.centerIn: parent
                            text: (root.liveKeyItems && root.liveKeyItems.length > 0) ? "LIVE PREVIEW" : "PREVIEW"
                            color: previewStage.hasWallpaper ? Theme.textSub : Theme.textMuted
                            font.family: Theme.fontMono
                            font.pixelSize: 9
                            font.weight: Font.DemiBold
                            font.letterSpacing: 0.6
                        }
                    }

                    Rectangle {
                        id: miniPill
                        readonly property real padX: Math.max(10, Math.round(previewStage.previewFont * 0.65))
                        readonly property real padY: Math.max(6, Math.round(previewStage.previewFont * 0.38))
                        readonly property real maxPreviewW: Math.max(140, Math.min(previewStage.width - previewStage.stagePad * 2, Math.round(root.maxWidthVal * 0.72)))

                        width: Math.min(maxPreviewW, Math.max(48, miniRow.implicitWidth + padX * 2))
                        height: Math.max(32, miniRow.implicitHeight + padY * 2)
                        radius: 12
                        clip: true
                        color: Theme.pillBg
                        border.width: 1
                        border.color: Theme.borderSubtle

                        x: {
                            if (previewStage.isLeft) return previewStage.stagePad;
                            if (previewStage.isRight) return Math.max(previewStage.stagePad, previewStage.width - width - previewStage.stagePad);
                            return Math.round((previewStage.width - width) / 2);
                        }
                        y: {
                            if (previewStage.isTop) return previewStage.stagePad;
                            if (previewStage.isBottom) return Math.max(previewStage.stagePad, previewStage.height - height - previewStage.stagePad);
                            return Math.round((previewStage.height - height) / 2);
                        }

                        Behavior on x { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                        Behavior on y { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                        Behavior on width { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                        Behavior on height { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }

                        Item {
                            id: miniClip
                            anchors.fill: parent
                            anchors.leftMargin: miniPill.padX
                            anchors.rightMargin: miniPill.padX
                            clip: true

                            RowLayout {
                                id: miniRow
                                anchors.verticalCenter: parent.verticalCenter
                                x: implicitWidth > miniClip.width ? (miniClip.width - implicitWidth) : Math.round((miniClip.width - implicitWidth) / 2)
                                spacing: 0

                                Repeater {
                                    model: root.previewSampleItems

                                    delegate: Rectangle {
                                        required property var modelData
                                        readonly property bool isSpecial: !!modelData.special

                                        Layout.preferredWidth: miniLbl.implicitWidth + (isSpecial ? Math.max(10, Math.round(previewStage.previewFont * 0.55)) : 0)
                                        Layout.preferredHeight: miniLbl.implicitHeight + (isSpecial ? 4 : 2)
                                        Layout.leftMargin: isSpecial ? 3 : 0
                                        Layout.rightMargin: isSpecial ? 3 : 0
                                        Layout.alignment: Qt.AlignVCenter
                                        radius: isSpecial ? 6 : 0
                                        color: isSpecial ? Theme.surfaceRaised : "transparent"
                                        border.width: isSpecial ? 1 : 0
                                        border.color: isSpecial
                                            ? (root.isChromatic ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.35) : Theme.borderSubtle)
                                            : "transparent"

                                        Text {
                                            id: miniLbl
                                            anchors.centerIn: parent
                                            text: modelData.label || ""
                                            color: isSpecial ? (root.isChromatic ? Theme.accent : Theme.text) : Theme.text
                                            font.family: Theme.fontMono
                                            font.pixelSize: isSpecial ? Math.max(10, previewStage.previewFont - 2) : previewStage.previewFont
                                            font.weight: isSpecial ? Font.DemiBold : Font.Medium
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Presets
                UI.SectionLabel {
                    text: "PRESETS"
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    PresetCard {
                        presetId: "compact"
                        title: "Compact"
                        meta: "18px • 1.5s • 560px"
                    }

                    PresetCard {
                        presetId: "streamer"
                        title: "Streamer"
                        meta: "24px • 2.2s • 760px"
                    }

                    PresetCard {
                        presetId: "minimal"
                        title: "Minimal"
                        meta: "14px • 1.0s • 420px"
                    }
                }

                // Core settings
                UI.SectionLabel {
                    text: "DISPLAY"
                }

                UI.SettingGroup {
                    UI.SettingRow {
                        title: "Screen Position"
                        subtitle: "Edge or corner where the keystroke pill appears"

                        UI.Dropdown {
                            width: 156
                            options: [
                                { value: "bottom", label: "Bottom" },
                                { value: "top", label: "Top" },
                                { value: "left", label: "Left" },
                                { value: "right", label: "Right" },
                                { value: "bottom-left", label: "Bottom Left" },
                                { value: "bottom-right", label: "Bottom Right" },
                                { value: "top-left", label: "Top Left" },
                                { value: "top-right", label: "Top Right" }
                            ]
                            currentValue: root.anchorEdge
                            onSelected: function(val) {
                                if (!root.moduleService) return;
                                root.moduleService.anchor = val;
                                root.moduleService.saveConfig();
                            }
                        }
                    }

                    UI.SettingRow {
                        title: "Show Modifier Keys"
                        subtitle: "Display Ctrl, Shift, Alt, and Super presses"

                        UI.Toggle {
                            checked: root.showModifiers
                            onToggled: function(val) {
                                if (root.moduleService) root.moduleService.showModifiers = val;
                            }
                        }
                    }
                }

                // Advanced tuning (collapsed by default)
                UI.AdvancedSection {
                    title: "Fine-Tune Overlay"
                    expanded: false

                    UI.SettingRow {
                        title: "Clear Timeout"
                        subtitle: root.timeoutVal + " ms"
                        monoSubtitle: true
                        showDivider: false

                        UI.Slider {
                            showValue: false
                            sliderWidth: 160
                            from: 400
                            to: 5000
                            stepSize: 100
                            value: root.timeoutVal
                            onMoved: function(val) {
                                if (!root.moduleService) return;
                                root.moduleService.timeoutMs = Math.round(val);
                                root.moduleService.saveConfig();
                            }
                        }
                    }

                    UI.SettingRow {
                        title: "Edge Margin"
                        subtitle: root.marginVal + " px"
                        monoSubtitle: true

                        UI.Slider {
                            showValue: false
                            sliderWidth: 160
                            from: 8
                            to: 120
                            stepSize: 2
                            value: root.marginVal
                            onMoved: function(val) {
                                if (!root.moduleService) return;
                                root.moduleService.margin = Math.round(val);
                                root.moduleService.saveConfig();
                            }
                        }
                    }

                    UI.SettingRow {
                        title: "Max Bar Width"
                        subtitle: root.maxWidthVal + " px"
                        monoSubtitle: true

                        UI.Slider {
                            showValue: false
                            sliderWidth: 160
                            from: 240
                            to: 960
                            stepSize: 20
                            value: root.maxWidthVal
                            onMoved: function(val) {
                                if (!root.moduleService) return;
                                root.moduleService.maxWidth = Math.round(val);
                                root.moduleService.saveConfig();
                            }
                        }
                    }

                    UI.SettingRow {
                        title: "Font Size"
                        subtitle: root.fontSizeVal + " px"
                        monoSubtitle: true

                        UI.Slider {
                            showValue: false
                            sliderWidth: 160
                            from: 12
                            to: 32
                            stepSize: 1
                            value: root.fontSizeVal
                            onMoved: function(val) {
                                if (!root.moduleService) return;
                                root.moduleService.fontSize = Math.round(val);
                                root.moduleService.saveConfig();
                            }
                        }
                    }
                }
            }
        }
    }

    Connections {
        target: root.moduleService
        function onGrantFinished(ok, err) {
            if (ok) {
                passInput.clear();
                authModal.errorText = "";
                authModal.open = false;
            } else {
                authModal.errorText = err || "Authentication failed";
                authModal.shake();
                passInput.clear();
                Qt.callLater(function() { passInput.forceFocus(); });
            }
        }
    }

    UI.Modal {
        id: authModal
        title: "Grant Input Access"
        subtitle: "Enter your sudo password to allow KeyShow to read keyboard events."
        confirmText: root.grantingAccess ? "Authorizing..." : "Authorize"
        confirmEnabled: !root.grantingAccess && passInput.text.length > 0
        onClosed: {
            if (!root.grantingAccess) {
                passInput.clear();
                authModal.errorText = "";
                authModal.open = false;
            }
        }
        onConfirmed: {
            if (root.moduleService && !root.grantingAccess) {
                root.moduleService.grantInputAccess(passInput.text);
            }
        }

        UI.InputField {
            id: passInput
            Layout.fillWidth: true
            iconName: "lock"
            placeholder: "Sudo password"
            password: true
            surface: "pill"
            onAccepted: {
                if (root.moduleService && !root.grantingAccess && text.length > 0) {
                    root.moduleService.grantInputAccess(text);
                }
            }
            onEscapePressed: authModal.closed()
        }
    }
}
