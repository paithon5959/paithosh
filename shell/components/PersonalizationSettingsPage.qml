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
    spacing: 14

    property var shellState: null
    property var _bg: null
    property var personalizationHost: null
    property bool spotlightActive: false
    property bool pageMatchesQuery: false
    property var matchesSpotlightFn: null

    signal openPageRequested(string page)
    signal appearanceChanged()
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

    component HubCard: UI.HubCard {
        spotlightActive: root.spotlightActive
        spotlightMatched: !spotlightActive || root.matchesSpotlight(title, subtitle, searchKeywords)
    }

    component CtrlSwitch: UI.Toggle {}

    component CtrlBtn: UI.Button {
        property bool ghost: false
        variant: danger ? "danger" : (ghost ? "secondary" : "primary")
        active: !ghost
    }

    component WallpaperLockBanner: Item {
        id: lockBanner
        property bool active: Theme.wallpaperColorEnabled
        property string message: ""
        property real collapseSpacing: 12
        property color tone: Theme.info
        property string iconName: "lock"

        Layout.fillWidth: true
        Layout.topMargin: active ? 0 : -collapseSpacing
        implicitHeight: active ? lockBox.implicitHeight : 0
        opacity: active ? 1.0 : 0.0
        clip: true

        Behavior on Layout.topMargin { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Behavior on implicitHeight { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

        Rectangle {
            id: lockBox
            width: parent.width
            implicitHeight: lockRow.implicitHeight + 20
            radius: 10
            color: Theme.cardBg
            border.width: 1
            border.color: Theme.borderSubtle
            clip: true

            RowLayout {
                id: lockRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 10
                spacing: 8

                SvgIcon {
                    sourceName: lockBanner.iconName
                    iconSize: 14
                    color: Theme.textSub
                    Layout.alignment: Qt.AlignTop
                    Layout.topMargin: 1
                }

                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: lockBanner.message
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    wrapMode: Text.WordWrap
                }
            }
        }
    }

    component WallpaperColorCard: SettingGroup {
        id: wpColorCard
        animateHeight: false
        enabled: !Theme.wallpapersDisabled
        opacity: Theme.wallpapersDisabled ? 0.45 : 1.0
        Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        readonly property string effectiveMode: (Theme.wallpaperColorMode === "Gradient" && !Theme.reduceMotion) ? "Gradient" : "Solid"
        readonly property var paletteSwatches: effectiveMode === "Gradient"
            ? Theme.wallpaperRefinedPalette
            : Theme.wallpaperExtractedColors

        SettingRow {
            showDivider: false
            iconName: "eye"
            title: "Adjust colors based on what you see"
            subtitle: Theme.wallpapersDisabled
                ? "Disabled while wallpapers are off — manual theme colors are active"
                : (Theme.wallpaperColorEnabled
                    ? (Theme.wallpaperColorBusy
                        ? "Analyzing active wallpaper palette..."
                        : (Theme.reduceMotion
                            ? "Active • Solid palette (Gradient disabled by Reduce motion~)"
                            : (Theme.wallpaperColorMode === "Gradient"
                                ? "Active • 10–12 wallpaper tones refined into smooth light/dark gradients"
                                : "Active • 3–5 prominent wallpaper colors analyzed for UI contrast")))
                    : "Match interface colors automatically to your active wallpaper")
            searchKeywords: "adjust colors based on what you see wallpaper adaptive dynamic solid gradient match palette"

            CtrlSwitch {
                checked: !Theme.wallpapersDisabled && Theme.wallpaperColorEnabled
                enabled: !Theme.wallpapersDisabled
                onToggled: (v) => {
                    if (root.shellState) root.shellState.setWallpaperColorEnabled(v);
                    else Theme.setWallpaperColorEnabled(v);
                }
            }
        }

        Item {
            Layout.fillWidth: true
            implicitHeight: (!Theme.wallpapersDisabled && Theme.wallpaperColorEnabled) ? wpExpandCol.implicitHeight : 0
            opacity: (!Theme.wallpapersDisabled && Theme.wallpaperColorEnabled) ? 1.0 : 0.0
            visible: implicitHeight > 0.5
            clip: true

            Behavior on implicitHeight { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

            ColumnLayout {
                id: wpExpandCol
                width: parent.width
                spacing: 0

                Rectangle {
                    Layout.fillWidth: true
                    height: 1
                    color: Theme.borderSubtle
                }

                Item {
                    Layout.fillWidth: true
                    implicitHeight: wpModeRow.implicitHeight + 20

                    RowLayout {
                        id: wpModeRow
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        anchors.topMargin: 10
                        anchors.bottomMargin: 10
                        spacing: 12

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 2
                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: "Color Style"
                                color: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: Theme.reduceMotion
                                    ? "Gradient disabled by Reduce motion~"
                                    : (Theme.wallpaperColorMode === "Gradient"
                                        ? "Subtle tonal depth on surfaces with crisp solid accents"
                                        : "3–5 prominent colors analyzed for solid UI roles")
                                color: Theme.textSub
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                                elide: Text.ElideRight
                            }
                        }

                        Rectangle {
                            id: wpSegTrack
                            width: 176
                            height: 30
                            radius: 9
                            clip: true
                            color: Theme.pillBg
                            border.width: 1
                            border.color: Theme.borderSubtle

                            Rectangle {
                                y: 2
                                x: wpColorCard.effectiveMode === "Gradient" ? (wpSegTrack.width / 2) : 2
                                width: wpSegTrack.width / 2 - 2
                                height: wpSegTrack.height - 4
                                radius: 7
                                color: Theme.surfaceRaised
                                border.width: 1
                                border.color: Theme.borderSubtle
                                Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                            }

                            Row {
                                anchors.fill: parent
                                Item {
                                    width: wpSegTrack.width / 2
                                    height: wpSegTrack.height
                                    clip: true
                                    scale: wpSolidMouse.pressed ? 0.94 : 1.0
                                    Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }
                                    Text {
                                        anchors.centerIn: parent
                                        text: "Solid"
                                        color: wpColorCard.effectiveMode === "Solid" ? Theme.text : (wpSolidMouse.containsMouse ? Theme.text : Theme.textSub)
                                        font.family: Theme.fontSans
                                        font.pixelSize: 11
                                        font.weight: wpColorCard.effectiveMode === "Solid" ? Font.DemiBold : Font.Medium
                                        Behavior on color { ColorAnimation { duration: 140 } }
                                    }
                                    MouseArea {
                                        id: wpSolidMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.ArrowCursor
                                        onClicked: {
                                            if (root.shellState) root.shellState.setWallpaperColorMode("Solid");
                                            else Theme.setWallpaperColorMode("Solid");
                                        }
                                    }
                                }
                                Item {
                                    width: wpSegTrack.width / 2
                                    height: wpSegTrack.height
                                    clip: true
                                    enabled: !Theme.reduceMotion
                                    opacity: Theme.reduceMotion ? 0.40 : 1.0
                                    scale: (!Theme.reduceMotion && wpGradMouse.pressed) ? 0.94 : 1.0
                                    Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }
                                    Text {
                                        anchors.centerIn: parent
                                        text: "Gradient"
                                        color: wpColorCard.effectiveMode === "Gradient" ? Theme.text : ((!Theme.reduceMotion && wpGradMouse.containsMouse) ? Theme.text : Theme.textSub)
                                        font.family: Theme.fontSans
                                        font.pixelSize: 11
                                        font.weight: wpColorCard.effectiveMode === "Gradient" ? Font.DemiBold : Font.Medium
                                        Behavior on color { ColorAnimation { duration: 140 } }
                                    }
                                    MouseArea {
                                        id: wpGradMouse
                                        anchors.fill: parent
                                        enabled: !Theme.reduceMotion
                                        hoverEnabled: !Theme.reduceMotion
                                        cursorShape: !Theme.reduceMotion ? Qt.ArrowCursor : Qt.ForbiddenCursor
                                        onClicked: {
                                            if (Theme.reduceMotion) return;
                                            if (root.shellState) root.shellState.setWallpaperColorMode("Gradient");
                                            else Theme.setWallpaperColorMode("Gradient");
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: 1
                    color: Theme.borderSubtle
                }

                Item {
                    Layout.fillWidth: true
                    implicitHeight: wpBorderRow.implicitHeight + 20

                    RowLayout {
                        id: wpBorderRow
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        anchors.topMargin: 10
                        anchors.bottomMargin: 10
                        spacing: 12

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 2
                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: "Adaptive Window Border"
                                color: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: CompositorService.isHyprland
                                    ? "Tint each window border to match the wallpaper behind it"
                                    : "Requires Hyprland compositor"
                                color: Theme.textSub
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                                elide: Text.ElideRight
                            }
                        }

                        CtrlSwitch {
                            checked: Theme.adaptiveWindowBorder && CompositorService.isHyprland
                            enabled: CompositorService.isHyprland
                            onToggled: (v) => {
                                if (root.shellState) root.shellState.setAdaptiveWindowBorder(v);
                                else Theme.setAdaptiveWindowBorder(v);
                            }
                        }
                    }
                }

                Item {
                    Layout.fillWidth: true
                    implicitHeight: wpSwatchStrip.implicitHeight + 12

                    Rectangle {
                        id: wpSwatchStrip
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        implicitHeight: 34
                        radius: 9
                        clip: true
                        color: Theme.pillBg
                        border.width: 1
                        border.color: Theme.borderSubtle

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 6

                            Row {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                clip: true
                                spacing: 3
                                Repeater {
                                    model: wpColorCard.paletteSwatches
                                    delegate: Rectangle {
                                        required property string modelData
                                        width: Theme.wallpaperColorMode === "Gradient" ? 14 : 22
                                        height: 18
                                        radius: 5
                                        clip: true
                                        color: modelData
                                        border.width: 1
                                        border.color: Theme.borderSubtle
                                        Behavior on color { ColorAnimation { duration: 220; easing.type: Easing.OutCubic } }
                                    }
                                }
                            }

                            Text {
                                Layout.minimumWidth: 0
                                text: Theme.wallpaperColorBusy
                                    ? "Analyzing..."
                                    : (wpColorCard.paletteSwatches.length + " tones" + (Theme.wallpaperColorMode === "Gradient" ? (" • " + Math.round(Theme.targetGradientAngle) + "°") : ""))
                                color: Theme.textSub
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }
        }
    }

    // 1. Live Desktop Theme Preview (uses real Wallpaper, Theme tokens & Dynamic Island layout)
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: previewCardCol.implicitHeight + 24
        radius: 14
        color: Theme.cardBg
        border.width: 1
        border.color: Theme.borderSubtle

        ColumnLayout {
            id: previewCardCol
            anchors.fill: parent
            anchors.margins: 12
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 2
                    Text { text: "Desktop Preview"; color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.DemiBold }
                    Text {
                        text: (Theme.wallpaperColorEnabled ? ("Wallpaper Match (" + (Theme.reduceMotion ? "Solid" : Theme.wallpaperColorMode) + ")") : Theme.activePreset) + " • Rounding " + (Theme.reduceMotion ? 10 : CompositorService.cornerRounding) + "px • Gaps " + CompositorService.gapsIn + "/" + CompositorService.gapsOut + "px • " + ((!Theme.reduceMotion && CompositorService.blurEnabled) ? ("Blur " + CompositorService.blurSize + "px") : "Blur Off")
                        color: Theme.textSub
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                }
                CtrlBtn { text: "Appearance"; ghost: true; onClicked: root.openPageRequested("appearance") }
                CtrlBtn { text: "Layout"; ghost: true; onClicked: root.openPageRequested("layout") }
            }

            // Real Desktop Canvas (Wallpaper + Dynamic Island + Tiled Windows using Theme tokens)
            Rectangle {
                Layout.fillWidth: true
                height: 196
                radius: 10
                clip: true
                color: Theme.surfaceBg
                border.width: 1
                border.color: Theme.borderSubtle

                ThemeGradientFill {
                    anchors.fill: parent
                    cornerRadius: 10
                    enabled: Theme.surfaceGradientEnabled
                    color1: Theme.surfaceBg
                    colorMid: Theme.surfaceBgMid
                    color2: Theme.surfaceBg2
                    angle: Theme.gradientAngle
                }

                // Real active wallpaper from bgLayer
                Image {
                    anchors.fill: parent
                    source: root._bg ? root._bg.currentWallpaperPreviewUrl : ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    smooth: true
                    sourceSize.width: Theme.reduceMotion ? 360 : 960
                    sourceSize.height: Theme.reduceMotion ? 202 : 540
                    opacity: (!Theme.wallpapersDisabled && status === Image.Ready) ? 1.0 : 0.0
                    visible: opacity > 0.002
                    Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                }

                // Subtle vignette for contrast
                Rectangle {
                    anchors.fill: parent
                    color: Qt.rgba(0, 0, 0, 0.22)
                    opacity: Theme.wallpapersDisabled ? 0.0 : 1.0
                    visible: opacity > 0.002
                    Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                }

                // Real Paithosh Dynamic Island (scaled 1:2 representation of DynamicIsland.qml)
                Rectangle {
                    id: previewIsland
                    readonly property bool isBottomPreview: (root.shellState ? root.shellState.barPosition : (root.personalizationHost ? root.personalizationHost.barPosition : "top")) === "bottom"
                    readonly property real edgeMargin: (root.personalizationHost ? root.personalizationHost.topEdgeOffset : true) ? 8 : 3
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: isBottomPreview ? (parent.height - height - edgeMargin) : edgeMargin
                    width: Math.min(parent.width - 40, 260)
                    height: 28
                    radius: {
                        const cr = root.personalizationHost ? root.personalizationHost.islandCornerRadius : "";
                        const r = cr.indexOf("12") !== -1 ? 12 : (cr.indexOf("18") !== -1 ? 18 : 27);
                        return Math.round(r * 0.54);
                    }
                    color: Theme.pillBg
                    border.width: 1
                    border.color: Theme.borderSubtle
                    clip: true
                    Behavior on radius { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

                    ThemeGradientFill {
                        anchors.fill: parent
                        anchors.margins: 1
                        enabled: Theme.shellGradientEnabled
                        color1: Theme.pillBg
                        colorMid: Theme.pillBgMid
                        color2: Theme.pillBg2
                        cornerRadius: Math.max(0, previewIsland.radius - 1)
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12; anchors.rightMargin: 12
                        spacing: 8
                        Text {
                            text: WeatherService.tempText
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            font.weight: Font.Bold
                        }
                        Text {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            text: "Paithosh"
                            color: Theme.textSub
                            font.family: Theme.fontSans
                            font.pixelSize: 10
                            elide: Text.ElideRight
                        }
                        Text {
                            text: Qt.formatTime(new Date(), "hh:mm")
                            color: Theme.text
                            font.family: Theme.fontMono
                            font.pixelSize: 11
                            font.weight: Font.Medium
                        }
                    }
                }

                // Simulated Windows using real Theme & CompositorService values
                RowLayout {
                    readonly property bool isFloatingPreview: CompositorService.layoutName === "floating"
                    readonly property real baseGap: Math.max(4, Math.min(18, CompositorService.gapsOut * 0.8)) + (isFloatingPreview ? 10 : 0)
                    readonly property real islandClearance: previewIsland.edgeMargin + previewIsland.height + Math.max(6, Math.min(14, CompositorService.gapsIn + 4)) + (isFloatingPreview ? 4 : 0)
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.leftMargin: baseGap
                    anchors.rightMargin: baseGap
                    anchors.topMargin: previewIsland.isBottomPreview ? baseGap : islandClearance
                    anchors.bottomMargin: previewIsland.isBottomPreview ? islandClearance : baseGap
                    spacing: Math.max(3, Math.min(14, CompositorService.gapsIn * 0.8)) + (isFloatingPreview ? 6 : 0)
                    Behavior on anchors.leftMargin { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                    Behavior on anchors.rightMargin { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                    Behavior on anchors.topMargin { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                    Behavior on anchors.bottomMargin { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                    Behavior on spacing { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }

                    // Focused Window (Active Border Highlight)
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1.2
                        radius: Math.max(0, Math.min(18, CompositorService.cornerRounding * 0.65))
                        clip: true
                        color: Qt.rgba(Theme.surfaceBg.r, Theme.surfaceBg.g, Theme.surfaceBg.b, CompositorService.blurEnabled ? 0.80 : 0.97)
                        border.width: Math.max(0, Math.min(4, CompositorService.borderSize))
                        border.color: (root.personalizationHost ? root.personalizationHost.activeBorderHighlight : true) ? Theme.accent : Theme.borderSubtle
                        Behavior on radius { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                        ThemeGradientFill {
                            anchors.fill: parent
                            anchors.margins: parent.border.width
                            enabled: Theme.surfaceGradientEnabled
                            color1: Qt.rgba(Theme.surfaceBg.r, Theme.surfaceBg.g, Theme.surfaceBg.b, CompositorService.blurEnabled ? 0.80 : 0.97)
                            colorMid: Qt.rgba(Theme.surfaceBgMid.r, Theme.surfaceBgMid.g, Theme.surfaceBgMid.b, CompositorService.blurEnabled ? 0.80 : 0.97)
                            color2: Qt.rgba(Theme.surfaceBg2.r, Theme.surfaceBg2.g, Theme.surfaceBg2.b, CompositorService.blurEnabled ? 0.80 : 0.97)
                            cornerRadius: Math.max(0, parent.radius - parent.border.width)
                        }

                        ColumnLayout {
                            anchors.fill: parent; anchors.margins: 10; spacing: 6
                            RowLayout {
                                Layout.fillWidth: true
                                Text { text: "Settings • Personalization"; color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 10; font.weight: Font.DemiBold; Layout.fillWidth: true; elide: Text.ElideRight }
                                Rectangle {
                                    width: 6; height: 6; radius: 3; clip: true; color: Theme.accent
                                    ThemeGradientFill { anchors.fill: parent; enabled: Theme.accentGradientEnabled; color1: Theme.accent; colorMid: Theme.accentMid; color2: Theme.accent2; cornerRadius: 3 }
                                }
                            }
                            Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 6; radius: 3; color: Theme.cardHover }
                            Rectangle { width: 96; height: 6; radius: 3; color: Theme.cardBg }
                            Item { Layout.fillHeight: true }
                            Text { text: CompositorService.layoutName + " • border " + CompositorService.borderSize + "px"; color: Theme.textMuted; font.family: Theme.fontMono; font.pixelSize: 9 }
                        }
                    }

                    // Secondary Stack (Inactive Opacity)
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 0.8
                        spacing: Math.max(3, Math.min(14, CompositorService.gapsIn * 0.8))

                        Rectangle {
                            Layout.fillWidth: true; Layout.fillHeight: true
                            radius: Math.max(0, Math.min(18, CompositorService.cornerRounding * 0.65))
                            color: Qt.rgba(Theme.surfaceRaised.r, Theme.surfaceRaised.g, Theme.surfaceRaised.b, (CompositorService.blurEnabled ? 0.74 : 0.95) * CompositorService.inactiveOpacity)
                            border.width: 1; border.color: Theme.borderSubtle
                            Text { anchors.left: parent.left; anchors.top: parent.top; anchors.margins: 8; text: "Terminal"; color: Theme.textSub; font.family: Theme.fontMono; font.pixelSize: 9 }
                        }
                        Rectangle {
                            Layout.fillWidth: true; Layout.fillHeight: true
                            radius: Math.max(0, Math.min(18, CompositorService.cornerRounding * 0.65))
                            color: Qt.rgba(Theme.surfaceRaised.r, Theme.surfaceRaised.g, Theme.surfaceRaised.b, (CompositorService.blurEnabled ? 0.74 : 0.95) * CompositorService.inactiveOpacity)
                            border.width: 1; border.color: Theme.borderSubtle
                            Text { anchors.left: parent.left; anchors.top: parent.top; anchors.margins: 8; text: "Audio • " + AudioService.volumePct + "%"; color: Theme.textSub; font.family: Theme.fontMono; font.pixelSize: 9 }
                        }
                    }
                }
            }
        }
    }

    // 2. Theme Presets (Pre-configured + Adaptive Wallpaper + Local .paish + Share Code)
    SectionLabel { text: "Theme presets" }
    GridLayout {
        Layout.fillWidth: true; columns: 2; columnSpacing: 10; rowSpacing: 10
        enabled: !Theme.wallpaperColorEnabled
        opacity: Theme.wallpaperColorEnabled ? 0.45 : 1.0
        Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Repeater {
            model: Theme.presetCatalog
            delegate: PresetCard {
                required property var modelData
                title: modelData.name
                subtitle: modelData.subtitle
                active: root.personalizationHost ? root.personalizationHost.isPresetActive(modelData.name) : false
                onTriggered: {
                    if (root.personalizationHost) root.personalizationHost.selectThemePreset(modelData.name);
                }
            }
        }
    }

    WallpaperColorCard {}

    WallpaperLockBanner {
        message: "Theme presets are disabled while \"Adjust colors based on what you see\" is active so Paithosh can match colors directly to your wallpaper. Your manual preset and custom palette remain preserved."
    }

    SectionLabel { text: "Quick Share Code (Personalization + Advanced)" }
    SettingGroup {
        Item {
            Layout.fillWidth: true
            implicitHeight: shareCodeCol.implicitHeight + 24
            ColumnLayout {
                id: shareCodeCol
                anchors.fill: parent; anchors.margins: 12; spacing: 8
                property bool copiedFeedback: false

                Timer {
                    id: copyFeedbackTimer
                    interval: 1600
                    repeat: false
                    onTriggered: shareCodeCol.copiedFeedback = false
                }

                Component.onCompleted: {
                    if (root.shellState) root.shellState.refreshShareCode();
                }

                Connections {
                    target: root.shellState
                    function onShareCodeCopied(code) {
                        if (root.personalizationHost) {
                            root.personalizationHost.themeExportOk = true;
                            root.personalizationHost.themeExportStatus = "Copied share code (" + code.length + " chars)";
                        }
                        shareCodeCol.copiedFeedback = true;
                        copyFeedbackTimer.restart();
                    }
                    function onThemeCodeImported(ok, message) {
                        if (root.personalizationHost) {
                            root.personalizationHost.themeExportOk = ok;
                            root.personalizationHost.themeExportStatus = message;
                            if (ok) root.personalizationHost.themeImportInput = "";
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 2
                        Text { text: "Export current settings as compact code"; color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.Medium; elide: Text.ElideRight; Layout.fillWidth: true }
                        Text {
                            text: (root.shellState && root.shellState.currentShareCode !== "") ? root.shellState.currentShareCode : "paish:..."
                            color: Theme.textSub; font.family: Theme.fontMono; font.pixelSize: 10
                            elide: Text.ElideMiddle; Layout.fillWidth: true
                        }
                    }
                    CtrlBtn {
                        text: shareCodeCol.copiedFeedback ? "Copied" : "Copy Code"
                        onClicked: {
                            if (root.shellState) root.shellState.copyShareCode();
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true; height: 1; color: Theme.borderSubtle
                }

                Text { text: "Paste share code (paish:...) to apply"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 11 }
                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    UI.InputField {
                        Layout.fillWidth: true
                        fieldHeight: 34
                        radius: Theme.radiusInput
                        surface: "card"
                        clearable: false
                        fontFamily: Theme.fontMono
                        fontSize: 11
                        placeholder: "paish:..."
                        text: root.personalizationHost ? root.personalizationHost.themeImportInput : ""
                        onTextChanged: {
                            if (root.personalizationHost) root.personalizationHost.themeImportInput = text;
                        }
                        onEscapePressed: root.focusRootRequested()
                        onAccepted: {
                            if (root.shellState && root.personalizationHost) root.shellState.importThemeCode(root.personalizationHost.themeImportInput);
                        }
                    }
                    CtrlBtn {
                        text: "Apply Code"
                        onClicked: {
                            if (root.shellState && root.personalizationHost) root.shellState.importThemeCode(root.personalizationHost.themeImportInput);
                        }
                    }
                }
            }
        }
    }

    AdvancedSection {
        expanded: true
        iconName: "file"
        title: ".paish profile files"
        subtitle: "Save or load plain-text local presets"
        Item {
            Layout.fillWidth: true
            implicitHeight: paishCol.implicitHeight + 24
            ColumnLayout {
                id: paishCol
                anchors.fill: parent; anchors.margins: 12; spacing: 8
                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    UI.InputField {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 0
                        Layout.minimumWidth: 0
                        fieldHeight: 32
                        radius: Theme.radiusInput
                        surface: "card"
                        clearable: false
                        fontFamily: Theme.fontMono
                        fontSize: 12
                        placeholder: "Profile name (e.g. default)"
                        text: root.personalizationHost ? root.personalizationHost.profileNameInput : "default"
                        onTextChanged: {
                            if (root.personalizationHost) root.personalizationHost.profileNameInput = text;
                        }
                        onEscapePressed: root.focusRootRequested()
                    }
                    CtrlBtn {
                        text: "Save .paish"
                        onClicked: {
                            if (root.shellState && root.personalizationHost) root.shellState.saveProfile(root.personalizationHost.profileNameInput);
                        }
                    }
                    CtrlBtn {
                        text: "Delete .paish"
                        ghost: true
                        onClicked: {
                            if (root.shellState && root.personalizationHost) root.shellState.deleteProfile(root.personalizationHost.profileNameInput);
                        }
                    }
                }

                Flow {
                    Layout.fillWidth: true; spacing: 6
                    visible: root.shellState && root.shellState.availableProfiles && root.shellState.availableProfiles.length > 0
                    Repeater {
                        model: root.shellState ? root.shellState.availableProfiles : []
                        delegate: CtrlBtn {
                            required property string modelData
                            text: modelData + ".paish"
                            ghost: !root.shellState || root.shellState.activeProfile !== modelData
                            onClicked: {
                                if (root.personalizationHost) root.personalizationHost.profileNameInput = modelData;
                                if (root.shellState) root.shellState.loadProfile(modelData, false);
                            }
                        }
                    }
                }
            }
        }
    }
    Text {
        visible: root.personalizationHost ? root.personalizationHost.themeExportStatus !== "" : false
        Layout.fillWidth: true; Layout.preferredWidth: 0
        wrapMode: Text.WrapAnywhere
        text: root.personalizationHost ? root.personalizationHost.themeExportStatus : ""
        color: (root.personalizationHost ? root.personalizationHost.themeExportOk : true) ? Theme.ok : Theme.dangerText
        font.family: Theme.fontSans
        font.pixelSize: 11
    }

    // 3. Quick Standard Settings
    SectionLabel { text: "Quick standard settings" }
    SettingGroup {
        SettingRow {
            showDivider: false; iconName: "palette"; title: "Window Blur (Kawase)"; subtitle: "Frosted translucency behind panels"
            unsupportedReason: CompositorService.caps.visualBlur ? "" : "Not supported on current compositor"
            CtrlSwitch { checked: CompositorService.blurEnabled; onToggled: (v) => { CompositorService.setBlurConfig(v, CompositorService.blurSize, CompositorService.blurPasses, CompositorService.blurVibrancy); root.appearanceChanged(); } }
        }
        SettingRow {
            iconName: "palette"; title: CompositorService.compositorLabel + " Animations"; subtitle: "Smooth spring window transitions"
            unsupportedReason: CompositorService.caps.visualAnimations ? "" : "Not supported on current compositor"
            CtrlSwitch { checked: CompositorService.animationsEnabled; onToggled: (v) => { CompositorService.setAnimationsEnabled(v); root.appearanceChanged(); } }
        }
        SettingRow {
            iconName: "maximize"; title: "Dynamic Island Auto-Hide"; subtitle: "Hide status bar when fullscreen or overlapped"
            CtrlSwitch {
                checked: root.shellState ? (root.shellState.autoHideOnOverlap || root.shellState.hideBarFullscreen) : (root.personalizationHost ? root.personalizationHost.hideBarFullscreen : false)
                onToggled: (v) => {
                    if (root.personalizationHost) {
                        root.personalizationHost.hideBarFullscreen = v;
                        root.personalizationHost.islandAutoHide = v;
                    }
                    if (root.shellState) {
                        root.shellState.hideBarFullscreen = v;
                        root.shellState.autoHideOnOverlap = v;
                    }
                    root.appearanceChanged();
                }
            }
        }
        SettingRow {
            iconName: "square-rounded"; title: "Active Border Highlight"; subtitle: "Crisp outline on focused window"
            CtrlSwitch {
                checked: root.shellState ? root.shellState.activeBorderHighlight : (root.personalizationHost ? root.personalizationHost.activeBorderHighlight : true)
                onToggled: (v) => {
                    if (root.personalizationHost) root.personalizationHost.activeBorderHighlight = v;
                    if (root.shellState) root.shellState.activeBorderHighlight = v;
                    root.appearanceChanged();
                }
            }
        }
    }

    // 4. Customize by Area
    SectionLabel { text: "Customize by area" }
    HubCard { iconName: "palette"; title: "Appearance"; subtitle: "Themes, colors, wallpaper, decoration & blur"; pillText: (Theme.wallpaperColorEnabled ? ("Wallpaper (" + (Theme.reduceMotion ? "Solid" : Theme.wallpaperColorMode) + ")") : Theme.activePreset) + " • " + ((!Theme.reduceMotion && CompositorService.blurEnabled) ? "Blur" : "No Blur"); onTriggered: root.openPageRequested("appearance") }
    HubCard { iconName: "keyboard"; title: "Binding"; subtitle: "Shortcuts, apps, capture & Island IPC"; pillText: KeybindService.totalComboCount + " binds"; onTriggered: root.openPageRequested("keybind") }
    HubCard { iconName: "layout"; title: "Layout"; subtitle: "Window spawn mode, gaps & Dynamic Island"; pillText: CompositorService.layoutName + " • " + CompositorService.gapsIn + "/" + CompositorService.gapsOut + "px"; onTriggered: root.openPageRequested("layout") }
    HubCard {
        iconName: "lock"
        title: "Lock Screen"
        subtitle: "Ambient effects, sound presets, notifications & alerts"
        pillText: {
            const eff = LockService.effectPreset === "snow" ? "Snow" : (LockService.effectPreset === "rain" ? "Rain" : (LockService.effectPreset === "wind" ? "Wind" : "Clean"));
            const snd = LockService.silentMode ? "Muted" : (LockService.ambientSound === "wind" ? "Wind" : (LockService.ambientSound === "rain" ? "Rain" : (LockService.ambientSound === "snow" ? "Winter" : "Silent")));
            return eff + " • " + snd;
        }
        onTriggered: root.openPageRequested("lockscreen")
    }
}
