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
    property var _bg: null
    property var appearanceHost: null
    property bool spotlightActive: false
    property bool pageMatchesQuery: false
    property var matchesSpotlightFn: null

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

    component HueSlider: Slider {
        id: hsl
        from: 0
        to: 1
        implicitHeight: 22
        padding: 0

        HoverHandler {
            cursorShape: Qt.ArrowCursor
        }

        background: Rectangle {
            x: hsl.leftPadding
            y: hsl.topPadding + hsl.availableHeight / 2 - height / 2
            implicitWidth: 180
            implicitHeight: 12
            width: hsl.availableWidth
            height: 12
            radius: 6
            clip: true
            border.width: 1
            border.color: Theme.borderSubtle
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.00; color: "#ff0000" }
                GradientStop { position: 0.17; color: "#ffff00" }
                GradientStop { position: 0.33; color: "#00ff00" }
                GradientStop { position: 0.50; color: "#00ffff" }
                GradientStop { position: 0.67; color: "#0000ff" }
                GradientStop { position: 0.83; color: "#ff00ff" }
                GradientStop { position: 1.00; color: "#ff0000" }
            }
        }

        handle: Rectangle {
            x: hsl.leftPadding + hsl.visualPosition * (hsl.availableWidth - width)
            y: hsl.topPadding + hsl.availableHeight / 2 - height / 2
            implicitWidth: 16
            implicitHeight: 16
            width: 16
            height: 16
            radius: 8
            color: "#ffffff"
            border.width: 2
            border.color: "#000000"
            scale: hsl.pressed ? 1.18 : (hsl.hovered ? 1.08 : 1.0)
            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }
        }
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

    // ---------- Top Segmented Sub-Tab Bar (Colors | Wallpaper | Effects | Cursor) ----------
    UI.SegmentTab {
        id: appTabTrack
        Layout.fillWidth: true
        currentValue: root.appearanceHost.appearanceTab
        options: [
            { value: "colors", label: "Colors", iconName: "palette" },
            { value: "wallpaper", label: "Wallpaper", iconName: "image" },
            { value: "effects", label: "Effects", iconName: "layers" },
            { value: "cursor", label: "Cursor", iconName: "pointer" }
        ]
        onSelected: (val) => { root.appearanceHost.selectAppearanceTab(String(val)); }
    }

    Item {
        id: appTabHost
        Layout.fillWidth: true
        Layout.preferredHeight: root.appearanceHost.appearanceTab === "wallpaper" ? appWallpaperTab.implicitHeight
            : (root.appearanceHost.appearanceTab === "effects" ? appEffectsTab.implicitHeight
            : (root.appearanceHost.appearanceTab === "cursor" ? (cursorTabLoader.item ? cursorTabLoader.item.implicitHeight : 0) : appColorsTab.implicitHeight))
        clip: true
        Behavior on Layout.preferredHeight { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }

        // ==================== TAB 1: COLORS ====================
        ColumnLayout {
            id: appColorsTab
            anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
            spacing: Theme.sectionSpacing
            opacity: root.appearanceHost.appearanceTab === "colors" ? 1.0 : 0.0
            visible: opacity > 0.01
            Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }

            // Tier 1: All 6 Preconfigured Color Theme Presets (3x2 grid)
            GridLayout {
                Layout.fillWidth: true
                columns: 3
                columnSpacing: 8
                rowSpacing: 8
                enabled: !Theme.wallpaperColorEnabled
                opacity: Theme.wallpaperColorEnabled ? 0.45 : 1.0
                Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                Repeater {
                    model: Theme.presetCatalog
                    delegate: UI.LargeButton {
                        required property var modelData
                        title: modelData.name
                        subtitle: modelData.subtitle
                        iconName: "palette"
                        active: !Theme.wallpaperColorEnabled && root.appearanceHost.isPresetActive(modelData.name)
                        onClicked: root.appearanceHost.selectThemePreset(modelData.name)
                    }
                }
            }

            // Tier 2: Live Surface & Palette Preview Card
            UI.SettingGroup {
                Item {
                    Layout.fillWidth: true
                    implicitHeight: colorPreviewCol.implicitHeight + 24

                    ColumnLayout {
                        id: colorPreviewCol
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            SvgIcon { sourceName: "palette"; iconSize: 14; color: Theme.textSub }
                            ColumnLayout {
                                Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 1
                                Text {
                                    Layout.fillWidth: true; Layout.minimumWidth: 0
                                    text: "Surface & Palette Preview"
                                    color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }
                                Text {
                                    Layout.fillWidth: true; Layout.minimumWidth: 0
                                    text: (Theme.wallpaperColorEnabled
                                        ? ("ADAPTIVE • " + (Theme.reduceMotion ? "SOLID" : Theme.wallpaperColorMode.toUpperCase()) + " • " + (Theme.wallpaperColorMode === "Gradient" && !Theme.reduceMotion ? Theme.wallpaperRefinedPalette.length : Theme.wallpaperExtractedColors.length) + " TONES")
                                        : ("PRESET " + Theme.activePreset.toUpperCase() + " • " + Theme.surfaceTheme.toUpperCase())) + " • " + Math.round(Theme.gradientAngle) + "°"
                                    color: Theme.textSub; font.family: Theme.fontMono; font.pixelSize: 10
                                    elide: Text.ElideRight
                                }
                            }
                            Rectangle {
                                height: 22; radius: 11; clip: true
                                width: colorStateLbl.implicitWidth + 16
                                color: Theme.wallpaperColorEnabled ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.16) : Theme.surfaceRaised
                                border.width: 1
                                border.color: Theme.wallpaperColorEnabled ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45) : Theme.borderSubtle
                                Text {
                                    id: colorStateLbl
                                    anchors.centerIn: parent
                                    text: Theme.wallpaperColorEnabled ? "ADAPTIVE" : "MANUAL"
                                    color: Theme.wallpaperColorEnabled ? Theme.accent : Theme.textSub
                                    font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.DemiBold
                                }
                            }
                        }

                        Rectangle {
                            id: colorPreviewStage
                            Layout.fillWidth: true
                            height: 156
                            radius: 10
                            clip: true
                            color: Theme.surfaceBg
                            border.width: 1
                            border.color: Theme.borderSubtle

                            Canvas {
                                anchors.fill: parent
                                onPaint: {
                                    const ctx = getContext("2d");
                                    ctx.clearRect(0, 0, width, height);
                                    ctx.strokeStyle = Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.04);
                                    ctx.lineWidth = 1;
                                    for (let x = 24; x < width; x += 24) {
                                        ctx.beginPath(); ctx.moveTo(x, 0); ctx.lineTo(x, height); ctx.stroke();
                                    }
                                    for (let y = 24; y < height; y += 24) {
                                        ctx.beginPath(); ctx.moveTo(0, y); ctx.lineTo(width, y); ctx.stroke();
                                    }
                                }
                            }

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 12
                                spacing: 8

                                // Mini Dynamic Island preview
                                Rectangle {
                                    Layout.alignment: Qt.AlignHCenter
                                    height: 24; width: 148; radius: 12; clip: true
                                    color: Theme.pillBg
                                    border.width: 1; border.color: Theme.borderSubtle
                                    RowLayout {
                                        anchors.centerIn: parent; spacing: 8
                                        Text { text: "16:56"; color: Theme.text; font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.Medium }
                                        Rectangle { width: 6; height: 6; radius: 3; color: Theme.accent }
                                        Text { text: "Appearance"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 10 }
                                    }
                                }

                                // Mini themed window showing surface ladder
                                Rectangle {
                                    Layout.alignment: Qt.AlignHCenter
                                    Layout.preferredWidth: Math.min(340, parent.width - 16)
                                    Layout.fillHeight: true
                                    radius: 10; clip: true
                                    color: Theme.pillBg
                                    border.width: 1.5
                                    border.color: Theme.wallpaperColorEnabled ? Theme.accent : Theme.borderSubtle
                                    ColumnLayout {
                                        anchors.fill: parent; anchors.margins: 10; spacing: 6
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { Layout.fillWidth: true; Layout.minimumWidth: 0; text: Theme.wallpaperColorEnabled ? "Wallpaper Matched" : Theme.activePreset; color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 11; font.weight: Font.DemiBold; elide: Text.ElideRight }
                                            Text { text: "Surface • Raised • Accent"; color: Theme.textMuted; font.family: Theme.fontMono; font.pixelSize: 9 }
                                        }
                                        RowLayout {
                                            Layout.fillWidth: true; Layout.fillHeight: true; spacing: 6
                                            Rectangle { Layout.fillWidth: true; Layout.fillHeight: true; radius: 6; color: Theme.surfaceBg; border.width: 1; border.color: Theme.borderSubtle }
                                            Rectangle { Layout.fillWidth: true; Layout.fillHeight: true; radius: 6; color: Theme.surfaceRaised; border.width: 1; border.color: Theme.borderSubtle }
                                            Rectangle { Layout.fillWidth: true; Layout.fillHeight: true; radius: 6; color: Theme.accent; border.width: 1; border.color: Theme.borderSubtle }
                                        }
                                    }
                                }

                                // Status footer bar with swatches + Reset
                                Rectangle {
                                    Layout.fillWidth: true; height: 28; radius: 7; clip: true
                                    color: Theme.pillBg
                                    border.width: 1; border.color: Theme.borderSubtle
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 6
                                        Row {
                                            spacing: 4
                                            Repeater {
                                                model: ["pillBg", "surfaceBg", "surfaceRaised", "accent", "text", "borderColor"]
                                                delegate: Rectangle {
                                                    required property string modelData
                                                    width: 14; height: 14; radius: 4
                                                    color: Theme.getSlotHex(modelData)
                                                    border.width: 1; border.color: Theme.borderSubtle
                                                }
                                            }
                                        }
                                        Item { Layout.fillWidth: true }
                                        Text {
                                            text: "Reset"
                                            color: Theme.wallpaperColorEnabled ? Theme.textMuted : Theme.text
                                            font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.Medium
                                            MouseArea {
                                                anchors.fill: parent
                                                enabled: !Theme.wallpaperColorEnabled
                                                cursorShape: Qt.ArrowCursor
                                                onClicked: root.appearanceHost.selectThemePreset(Theme.activePreset)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            WallpaperColorCard {}

            WallpaperLockBanner {
                message: "Manual color, surface, gradient, and studio controls below are disabled while \"Adjust colors based on what you see\" is enabled — Paithosh is automatically matching interface colors to your active wallpaper. Turn it off above to resume manual tuning (your previous setup is preserved)."
            }

            SectionLabel { text: "Surface & Gradients" }
            SettingGroup {
                enabled: !Theme.wallpaperColorEnabled
                opacity: Theme.wallpaperColorEnabled ? 0.45 : 1.0
                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                SettingRow {
                    showDivider: false; iconName: "contrast"; title: "Global Surface Theme"; subtitle: "Contrast & backdrop style synced across apps"
                    searchKeywords: "surface theme oled mica adaptive contrast"
                    CtrlSelect {
                        options: ["OLED Pure", "Mica Dark", "Adaptive"]
                        currentText: Theme.surfaceTheme
                        onSelected: (v) => {
                            root.appearanceHost.globalSurfaceTheme = v;
                            if (root.shellState) root.shellState.applyGlobalSurfaceTheme(v);
                            else Theme.applySurfaceTheme(v);
                        }
                    }
                }
                SettingRow {
                    iconName: "layers"; title: "Shell Gradient"
                    subtitle: Theme.reduceMotion ? "Disabled by Reduce motion~" : "Directional gradient on Island, Popover, Menu & Sidebars"
                    searchKeywords: "shell gradient pillbg island popover sidebar"
                    enabled: !Theme.reduceMotion
                    opacity: Theme.reduceMotion ? 0.45 : 1.0
                    CtrlSwitch {
                        checked: !Theme.reduceMotion && (Theme.wallpaperColorEnabled ? Theme.manualShellGradientEnabled : Theme.shellGradientEnabled)
                        enabled: !Theme.reduceMotion
                        onToggled: (v) => {
                            if (root.shellState) root.shellState.setThemeGradients(v, Theme.manualSurfaceGradientEnabled, Theme.manualAccentMode === "Gradient");
                            else Theme.setGradientFlags(v, Theme.manualSurfaceGradientEnabled, Theme.manualAccentMode === "Gradient");
                            root.appearanceHost.loadStudioSlot(root.appearanceHost.colorStudioSlot);
                        }
                    }
                }
                SettingRow {
                    iconName: "layers"; title: "Surface Gradient"
                    subtitle: Theme.reduceMotion ? "Disabled by Reduce motion~" : "Directional gradient on Workspace canvas, Detached windows & Modals"
                    searchKeywords: "surface gradient background workspace modal"
                    enabled: !Theme.reduceMotion
                    opacity: Theme.reduceMotion ? 0.45 : 1.0
                    CtrlSwitch {
                        checked: !Theme.reduceMotion && (Theme.wallpaperColorEnabled ? Theme.manualSurfaceGradientEnabled : Theme.surfaceGradientEnabled)
                        enabled: !Theme.reduceMotion
                        onToggled: (v) => {
                            if (root.shellState) root.shellState.setThemeGradients(Theme.manualShellGradientEnabled, v, Theme.manualAccentMode === "Gradient");
                            else Theme.setGradientFlags(Theme.manualShellGradientEnabled, v, Theme.manualAccentMode === "Gradient");
                            root.appearanceHost.loadStudioSlot(root.appearanceHost.colorStudioSlot);
                        }
                    }
                }
                SettingRow {
                    iconName: "sparkles"; title: "Accent Gradient"
                    subtitle: Theme.reduceMotion ? "Disabled by Reduce motion~" : "Directional gradient on active buttons, switches, sliders & Hyprland border"
                    searchKeywords: "accent gradient border active control"
                    enabled: !Theme.reduceMotion
                    opacity: Theme.reduceMotion ? 0.45 : 1.0
                    CtrlSwitch {
                        checked: !Theme.reduceMotion && (Theme.wallpaperColorEnabled ? (Theme.manualAccentMode === "Gradient") : Theme.accentGradientEnabled)
                        enabled: !Theme.reduceMotion
                        onToggled: (v) => {
                            if (root.shellState) root.shellState.setThemeGradients(Theme.manualShellGradientEnabled, Theme.manualSurfaceGradientEnabled, v);
                            else Theme.setGradientFlags(Theme.manualShellGradientEnabled, Theme.manualSurfaceGradientEnabled, v);
                            root.appearanceHost.loadStudioSlot(root.appearanceHost.colorStudioSlot);
                        }
                    }
                }
                Item {
                    readonly property bool anyGrad: !Theme.reduceMotion && (Theme.wallpaperColorEnabled
                        ? (Theme.manualShellGradientEnabled || Theme.manualSurfaceGradientEnabled || Theme.manualAccentMode === "Gradient")
                        : (Theme.shellGradientEnabled || Theme.surfaceGradientEnabled || Theme.accentGradientEnabled))
                    Layout.fillWidth: true
                    implicitHeight: anyGrad ? angleRow.implicitHeight : 0
                    clip: true
                    visible: implicitHeight > 0.5
                    opacity: anyGrad ? 1.0 : 0.0
                    Behavior on implicitHeight { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                    SettingRow {
                        id: angleRow
                        width: parent.width
                        iconName: "sliders"; title: "Gradient Angle"; subtitle: "Shared light direction across shell, workspace & borders"
                        searchKeywords: "gradient angle degree direction"
                        CtrlSlider {
                            from: 0; to: 360; unit: "°"
                            value: Theme.wallpaperColorEnabled ? Theme.manualGradientAngle : Theme.gradientAngle
                            onMoved: (v) => {
                                root.appearanceHost.gradientAngle = v;
                                if (root.shellState) root.shellState.setThemeGradientAngle(v);
                                else Theme.setGradientAngle(v);
                            }
                        }
                    }
                }
                SettingRow {
                    iconName: "palette"; title: "Theme Palette"; subtitle: "Click any swatch to customize in Studio"
                    searchKeywords: "palette colors shell surface accent raised text border hex"
                    RowLayout {
                        spacing: 6
                        Repeater {
                            model: [
                                { slot: "pillBg", label: "Shell" },
                                { slot: "surfaceBg", label: "Surface" },
                                { slot: "accent", label: "Accent" },
                                { slot: "surfaceRaised", label: "Raised" },
                                { slot: "text", label: "Text" },
                                { slot: "borderColor", label: "Border" }
                            ]
                            delegate: Rectangle {
                                id: quickSwatch
                                required property var modelData
                                readonly property bool isTarget: !Theme.wallpaperColorEnabled && root.appearanceHost.studioExpanded && root.appearanceHost.colorStudioSlot === modelData.slot
                                width: 24; height: 24; radius: 7; clip: true
                                color: Theme.getSlotHex(modelData.slot)
                                border.width: isTarget ? 2 : 1
                                border.color: isTarget
                                    ? Theme.accent
                                    : ((!Theme.wallpaperColorEnabled && swHover.containsMouse) ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.55) : Theme.borderSubtle)
                                scale: (!Theme.wallpaperColorEnabled && swHover.pressed) ? 0.92 : ((!Theme.wallpaperColorEnabled && swHover.containsMouse) ? 1.06 : 1.0)
                                Behavior on border.color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }
                                MouseArea {
                                    id: swHover
                                    anchors.fill: parent
                                    enabled: !Theme.wallpaperColorEnabled
                                    hoverEnabled: !Theme.wallpaperColorEnabled
                                    cursorShape: Qt.ArrowCursor
                                    onClicked: {
                                        root.appearanceHost.loadStudioSlot(quickSwatch.modelData.slot);
                                        root.appearanceHost.studioExpanded = true;
                                    }
                                }
                            }
                        }
                        CtrlBtn {
                            text: "Reset"
                            ghost: true
                            enabled: !Theme.wallpaperColorEnabled
                            onClicked: root.appearanceHost.selectThemePreset(Theme.activePreset)
                        }
                    }
                }
            }

            AdvancedSection {
                id: themeStudioAdv
                title: "Theme Color & Gradient Studio"
                subtitle: "Shell, Surface, Accent, Raised, Text, Border & Gradient Stops"
                enabled: !Theme.wallpaperColorEnabled
                opacity: Theme.wallpaperColorEnabled ? 0.45 : 1.0
                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                onExpandedChanged: {
                    if (root.appearanceHost.studioExpanded !== expanded) root.appearanceHost.studioExpanded = expanded;
                }
                Connections {
                    target: root
                    function onStudioExpandedChanged() {
                        if (themeStudioAdv.expanded !== root.appearanceHost.studioExpanded) {
                            themeStudioAdv.expanded = root.appearanceHost.studioExpanded;
                        }
                    }
                }
                Item {
                    Layout.fillWidth: true
                    implicitHeight: hsvStudioCol.implicitHeight + 24
                    ColumnLayout {
                        id: hsvStudioCol
                        readonly property var curGroup: root.appearanceHost.studioGroupForSlot(root.appearanceHost.colorStudioSlot)
                        readonly property bool hasStop2: curGroup.slot2 !== ""
                        readonly property bool isStop2: hasStop2 && root.appearanceHost.colorStudioSlot === curGroup.slot2
                        anchors.fill: parent; anchors.margins: 12; spacing: 10

                        // 1. Multi-option Layer Selector + Base/End Gradient Stop Segmented Switcher
                        RowLayout {
                            Layout.fillWidth: true; spacing: 8
                            CtrlSelect {
                                id: studioLayerSelect
                                implicitWidth: 168
                                options: [
                                    "Shell Chrome",
                                    "Surface Canvas",
                                    "Accent & Focus",
                                    "Raised Chrome",
                                    "Primary Text",
                                    "Border Tint"
                                ]
                                currentText: hsvStudioCol.curGroup.label
                                onSelected: (label) => {
                                    for (let i = 0; i < root.appearanceHost.studioGroups.length; ++i) {
                                        if (root.appearanceHost.studioGroups[i].label === label) {
                                            root.appearanceHost.loadStudioSlot(root.appearanceHost.studioGroups[i].slot1);
                                            return;
                                        }
                                    }
                                }
                            }

                            // Segmented Stop Selector (Base vs Gradient End) for Shell / Surface / Accent
                            Rectangle {
                                id: stopSegmentTrack
                                Layout.preferredWidth: hsvStudioCol.hasStop2 ? 156 : 0
                                height: 30
                                radius: 9
                                clip: true
                                visible: Layout.preferredWidth > 1
                                opacity: hsvStudioCol.hasStop2 ? 1.0 : 0.0
                                color: Theme.pillBg
                                border.width: 1
                                border.color: Theme.borderSubtle
                                Behavior on Layout.preferredWidth { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

                                Rectangle {
                                    id: stopThumb
                                    y: 2
                                    x: hsvStudioCol.isStop2 ? (stopSegmentTrack.width / 2) : 2
                                    width: Math.max(0, stopSegmentTrack.width / 2 - 2)
                                    height: stopSegmentTrack.height - 4
                                    radius: 7
                                    color: Theme.surfaceRaised
                                    border.width: 1
                                    border.color: Theme.borderSubtle
                                    Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                }

                                Row {
                                    anchors.fill: parent
                                    Item {
                                        width: stopSegmentTrack.width / 2
                                        height: stopSegmentTrack.height
                                        scale: stop1Mouse.pressed ? 0.94 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }
                                        RowLayout {
                                            anchors.centerIn: parent; spacing: 5
                                            Rectangle {
                                                width: 9; height: 9; radius: 4.5
                                                color: Theme.getSlotHex(hsvStudioCol.curGroup.slot1)
                                                border.width: 1; border.color: Theme.borderSubtle
                                            }
                                            Text {
                                                text: "Base"
                                                color: !hsvStudioCol.isStop2 ? Theme.text : Theme.textSub
                                                font.family: Theme.fontSans; font.pixelSize: 11
                                                font.weight: !hsvStudioCol.isStop2 ? Font.DemiBold : Font.Medium
                                            }
                                        }
                                        MouseArea {
                                            id: stop1Mouse
                                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.ArrowCursor
                                            onClicked: root.appearanceHost.loadStudioSlot(hsvStudioCol.curGroup.slot1)
                                        }
                                    }
                                    Item {
                                        width: stopSegmentTrack.width / 2
                                        height: stopSegmentTrack.height
                                        scale: stop2Mouse.pressed ? 0.94 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }
                                        RowLayout {
                                            anchors.centerIn: parent; spacing: 5
                                            Rectangle {
                                                width: 9; height: 9; radius: 4.5
                                                color: hsvStudioCol.hasStop2 ? Theme.getSlotHex(hsvStudioCol.curGroup.slot2) : "transparent"
                                                border.width: 1; border.color: Theme.borderSubtle
                                            }
                                            Text {
                                                text: "End"
                                                color: hsvStudioCol.isStop2 ? Theme.text : Theme.textSub
                                                font.family: Theme.fontSans; font.pixelSize: 11
                                                font.weight: hsvStudioCol.isStop2 ? Font.DemiBold : Font.Medium
                                            }
                                        }
                                        MouseArea {
                                            id: stop2Mouse
                                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.ArrowCursor
                                            onClicked: if (hsvStudioCol.hasStop2) root.appearanceHost.loadStudioSlot(hsvStudioCol.curGroup.slot2)
                                        }
                                    }
                                }
                            }

                            Item { Layout.fillWidth: true }

                            CtrlBtn {
                                text: "Auto"
                                ghost: true
                                enabled: root.appearanceHost.isSlotCustomized(root.appearanceHost.colorStudioSlot)
                                onClicked: {
                                    if (root.shellState) root.shellState.clearThemeColorOverride(root.appearanceHost.colorStudioSlot);
                                    else Theme.clearPaletteOverride(root.appearanceHost.colorStudioSlot);
                                    root.appearanceHost.loadStudioSlot(root.appearanceHost.colorStudioSlot);
                                }
                            }
                            CtrlBtn {
                                text: "Reset"
                                ghost: true
                                onClicked: root.appearanceHost.selectThemePreset(Theme.activePreset)
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: hsvStudioCol.curGroup.desc + (hsvStudioCol.isStop2 ? " • Gradient End Stop" : (hsvStudioCol.hasStop2 ? " • Base Stop" : ""))
                            color: Theme.textSub
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }

                        // 2. HSV Canvas + Hue Slider + Hex Input + Quick Swatches + Gradient Pair Strip
                        RowLayout {
                            Layout.fillWidth: true; spacing: 14
                            Rectangle {
                                id: svBox
                                Layout.preferredWidth: 152
                                Layout.preferredHeight: 152
                                Layout.alignment: Qt.AlignTop
                                radius: 10; clip: true
                                color: Qt.hsva(root.appearanceHost.studioHue, 1.0, 1.0, 1.0)
                                border.width: 1; border.color: Theme.borderSubtle
                                Rectangle {
                                    anchors.fill: parent; radius: 10
                                    gradient: Gradient {
                                        orientation: Gradient.Horizontal
                                        GradientStop { position: 0.0; color: "#ffffff" }
                                        GradientStop { position: 1.0; color: "transparent" }
                                    }
                                }
                                Rectangle {
                                    anchors.fill: parent; radius: 10
                                    gradient: Gradient {
                                        orientation: Gradient.Vertical
                                        GradientStop { position: 0.0; color: "transparent" }
                                        GradientStop { position: 1.0; color: "#000000" }
                                    }
                                }
                                Rectangle {
                                    width: 12; height: 12; radius: 6
                                    x: Math.max(0, Math.min(svBox.width - width, root.appearanceHost.studioSat * (svBox.width - width)))
                                    y: Math.max(0, Math.min(svBox.height - height, (1.0 - root.appearanceHost.studioVal) * (svBox.height - height)))
                                    color: "transparent"
                                    border.width: 2; border.color: "#ffffff"
                                    scale: svMouse.pressed ? 1.22 : 1.0
                                    Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }
                                    Rectangle {
                                        anchors.fill: parent; anchors.margins: 2; radius: 4
                                        color: "transparent"
                                        border.width: 1; border.color: Qt.rgba(0, 0, 0, 0.55)
                                    }
                                }
                                MouseArea {
                                    id: svMouse
                                    anchors.fill: parent
                                    preventStealing: true
                                    cursorShape: Qt.CrossCursor
                                    onPressed: (m) => { root.appearanceHost.applyStudioHsv(root.appearanceHost.studioHue, m.x / width, 1.0 - m.y / height); }
                                    onPositionChanged: (m) => { if (pressed) root.appearanceHost.applyStudioHsv(root.appearanceHost.studioHue, m.x / width, 1.0 - m.y / height); }
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 8
                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { text: "Hue"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 11; Layout.fillWidth: true }
                                    Text {
                                        text: Math.round(root.appearanceHost.studioHue * 360) + "°"
                                        color: Theme.textMuted; font.family: Theme.fontMono; font.pixelSize: 10
                                    }
                                }
                                HueSlider {
                                    Layout.fillWidth: true
                                    value: root.appearanceHost.studioHue
                                    onMoved: root.appearanceHost.applyStudioHsv(value, root.appearanceHost.studioSat, root.appearanceHost.studioVal)
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { text: "Hex Code"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 11; Layout.fillWidth: true }
                                    Text {
                                        text: "S " + Math.round(root.appearanceHost.studioSat * 100) + "% • V " + Math.round(root.appearanceHost.studioVal * 100) + "%"
                                        color: Theme.textMuted; font.family: Theme.fontMono; font.pixelSize: 10
                                    }
                                }
                                RowLayout {
                                    Layout.fillWidth: true; spacing: 8
                                    Rectangle {
                                        id: studioHexBox
                                        Layout.fillWidth: true; Layout.minimumWidth: 0; height: 32; radius: 8; clip: true
                                        color: Theme.pillBg
                                        border.width: 1
                                        border.color: root.appearanceHost.studioHexError !== "" ? Theme.danger : (studioHexField.activeFocus ? Theme.accent : Theme.borderSubtle)
                                        Behavior on border.color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }

                                        transform: Translate { id: hexShakeTrans; x: 0 }
                                        SequentialAnimation {
                                            id: hexShake
                                            NumberAnimation { target: hexShakeTrans; property: "x"; to: -8; duration: 45 }
                                            NumberAnimation { target: hexShakeTrans; property: "x"; to: 8; duration: 45 }
                                            NumberAnimation { target: hexShakeTrans; property: "x"; to: -6; duration: 45 }
                                            NumberAnimation { target: hexShakeTrans; property: "x"; to: 0; duration: 45 }
                                        }

                                        RowLayout {
                                            anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 8
                                            Rectangle {
                                                width: 16; height: 16; radius: 5
                                                color: Theme.getSlotHex(root.appearanceHost.colorStudioSlot)
                                                border.width: 1; border.color: Theme.borderSubtle
                                            }
                                            AnimatedTextInput {
                                                id: studioHexField
                                                Layout.fillWidth: true; Layout.minimumWidth: 0
                                                verticalAlignment: TextInput.AlignVCenter
                                                textColor: Theme.text
                                                font.family: Theme.fontMono; font.pixelSize: 12
                                                maximumLength: 7; clip: true
                                                Component.onCompleted: text = root.appearanceHost.studioHexInput
                                                Connections {
                                                    target: root
                                                    function onStudioHexInputChanged() {
                                                        if (studioHexField.text !== root.appearanceHost.studioHexInput) {
                                                            studioHexField.text = root.appearanceHost.studioHexInput;
                                                        }
                                                    }
                                                }
                                                onTextChanged: {
                                                    if (root.appearanceHost.studioHexError !== "") root.appearanceHost.studioHexError = "";
                                                    root.appearanceHost.studioHexInput = text;
                                                }
                                                Keys.onEscapePressed: (event) => {
                                                    focus = false;
                                                    root.focusRootRequested();
                                                    event.accepted = true;
                                                }
                                                onAccepted: root.appearanceHost.applyStudioHex(text, hexShake)
                                                Text {
                                                    anchors.fill: parent; verticalAlignment: Text.AlignVCenter
                                                    text: "#rrggbb"
                                                    color: Theme.textMuted; font: parent.font
                                                    visible: parent.text === ""
                                                }
                                            }
                                        }
                                    }
                                    CtrlBtn {
                                        text: "Apply"
                                        onClicked: root.appearanceHost.applyStudioHex(studioHexField.text, hexShake)
                                    }
                                }
                                Text {
                                    visible: root.appearanceHost.studioHexError !== ""
                                    Layout.fillWidth: true; Layout.minimumWidth: 0
                                    text: root.appearanceHost.studioHexError
                                    color: Theme.dangerText
                                    font.family: Theme.fontSans; font.pixelSize: 11
                                    elide: Text.ElideRight
                                }

                                // Curated Quick Swatches (context-aware: dark surfaces vs bright accents)
                                RowLayout {
                                    Layout.fillWidth: true; spacing: 6
                                    Text {
                                        text: "Swatches"
                                        color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 11
                                    }
                                    Item { Layout.fillWidth: true }
                                    Repeater {
                                        model: (hsvStudioCol.curGroup.id === "shell" || hsvStudioCol.curGroup.id === "surface" || hsvStudioCol.curGroup.id === "raised")
                                            ? ["#000000", "#0b0b0c", "#141416", "#1a1f29", "#1e1e2e", "#0d1216", "#182436", "#232136"]
                                            : ["#ffffff", "#eceff4", "#88c0d0", "#a8c7fa", "#cba6f7", "#80cbc4", "#f5c2e7", "#f9e2af"]
                                        delegate: Rectangle {
                                            id: pickSwatch
                                            required property string modelData
                                            readonly property bool matched: Theme.getSlotHex(root.appearanceHost.colorStudioSlot) === modelData
                                            width: 20; height: 20; radius: 6; clip: true
                                            color: modelData
                                            border.width: matched ? 2 : 1
                                            border.color: matched
                                                ? Theme.accent
                                                : (psMouse.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.55) : Theme.borderSubtle)
                                            scale: psMouse.pressed ? 0.88 : (psMouse.containsMouse ? 1.08 : 1.0)
                                            Behavior on border.color { ColorAnimation { duration: 130; easing.type: Easing.OutCubic } }
                                            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }
                                            MouseArea {
                                                id: psMouse
                                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.ArrowCursor
                                                onClicked: root.appearanceHost.applyStudioHex(pickSwatch.modelData, null)
                                            }
                                        }
                                    }
                                }

                                // Live Gradient Pair Strip (only for gradient-capable layers)
                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: hsvStudioCol.hasStop2 ? 24 : 0
                                    radius: 7; clip: true
                                    visible: Layout.preferredHeight > 1
                                    opacity: hsvStudioCol.hasStop2 ? 1.0 : 0.0
                                    color: Theme.getSlotHex(hsvStudioCol.curGroup.slot1)
                                    border.width: 1; border.color: Theme.borderSubtle
                                    Behavior on Layout.preferredHeight { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                    Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

                                    ThemeGradientFill {
                                        anchors.fill: parent; anchors.margins: 1
                                        enabled: hsvStudioCol.hasStop2
                                        color1: Theme.getSlotHex(hsvStudioCol.curGroup.slot1)
                                        color2: hsvStudioCol.hasStop2 ? Theme.getSlotHex(hsvStudioCol.curGroup.slot2) : color1
                                        angle: 90
                                        cornerRadius: 6
                                    }
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8
                                        Text {
                                            text: "Base " + Theme.getSlotHex(hsvStudioCol.curGroup.slot1)
                                            color: Theme.contrastFg(Theme.getSlotHex(hsvStudioCol.curGroup.slot1))
                                            font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.Medium
                                        }
                                        Item { Layout.fillWidth: true }
                                        Text {
                                            text: "End " + (hsvStudioCol.hasStop2 ? Theme.getSlotHex(hsvStudioCol.curGroup.slot2) : "")
                                            color: hsvStudioCol.hasStop2 ? Theme.contrastFg(Theme.getSlotHex(hsvStudioCol.curGroup.slot2)) : Theme.textSub
                                            font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.Medium
                                        }
                                    }
                                }
                            }
                        }

                        // 3. Dedicated Live Preview (clearly separated from Hex input)
                        Rectangle { Layout.fillWidth: true; height: 1; color: Theme.borderSubtle }

                        RowLayout {
                            Layout.fillWidth: true; spacing: 8
                            Text {
                                text: "LIVE PREVIEW"
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                font.letterSpacing: 0.6
                            }
                            Item { Layout.fillWidth: true }
                            Text {
                                text: (Theme.shellGradientEnabled || Theme.surfaceGradientEnabled || Theme.accentGradientEnabled)
                                    ? ("Gradient • " + Theme.gradientAngle + "°")
                                    : "Solid Palette"
                                color: Theme.textMuted
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true; height: 54; radius: 10; clip: true
                            color: Theme.surfaceBg
                            border.width: 1; border.color: Theme.borderSubtle
                            ThemeGradientFill {
                                anchors.fill: parent; anchors.margins: 1
                                enabled: Theme.surfaceGradientEnabled
                                color1: Theme.surfaceBg; colorMid: Theme.surfaceBgMid; color2: Theme.surfaceBg2
                                cornerRadius: 9
                            }
                            RowLayout {
                                anchors.fill: parent; anchors.margins: 10; spacing: 10
                                Rectangle {
                                    height: 32; radius: 16; clip: true
                                    Layout.fillWidth: true; Layout.minimumWidth: 0
                                    color: Theme.pillBg
                                    border.width: 1; border.color: Theme.borderSubtle
                                    ThemeGradientFill {
                                        anchors.fill: parent; anchors.margins: 1
                                        enabled: Theme.shellGradientEnabled
                                        color1: Theme.pillBg; colorMid: Theme.pillBgMid; color2: Theme.pillBg2
                                        cornerRadius: 15
                                    }
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 8
                                        Text {
                                            text: "24°C"
                                            color: Theme.text
                                            font.family: Theme.fontSans; font.pixelSize: 11; font.weight: Font.Bold
                                        }
                                        Item { Layout.fillWidth: true }
                                        Rectangle {
                                            implicitWidth: badgePreviewTxt.implicitWidth + 16; height: 20; radius: 10; clip: true
                                            color: Theme.accent
                                            ThemeGradientFill {
                                                anchors.fill: parent
                                                enabled: Theme.accentGradientEnabled
                                                color1: Theme.accent; colorMid: Theme.accentMid; color2: Theme.accent2
                                                cornerRadius: 10
                                            }
                                            Text {
                                                id: badgePreviewTxt
                                                anchors.centerIn: parent
                                                text: "Accent"
                                                color: Theme.accentFg
                                                font.family: Theme.fontSans; font.pixelSize: 10; font.weight: Font.DemiBold
                                            }
                                        }
                                        Item { Layout.fillWidth: true }
                                        Text {
                                            text: "09:41"
                                            color: Theme.textSub
                                            font.family: Theme.fontMono; font.pixelSize: 11; font.weight: Font.Medium
                                        }
                                    }
                                }
                                Rectangle {
                                    width: 64; height: 32; radius: 8
                                    color: Theme.surfaceRaised
                                    border.width: 1; border.color: Theme.borderSubtle
                                    Text {
                                        anchors.centerIn: parent
                                        text: "Raised"
                                        color: Theme.textSub
                                        font.family: Theme.fontSans; font.pixelSize: 11; font.weight: Font.Medium
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ==================== TAB 2: WALLPAPER ====================
        ColumnLayout {
            id: appWallpaperTab
            anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
            spacing: Theme.sectionSpacing
            opacity: root.appearanceHost.appearanceTab === "wallpaper" ? 1.0 : 0.0
            visible: opacity > 0.01
            Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }

            // Tier 1: 3 Wallpaper Mode Presets
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                UI.LargeButton {
                    title: "Static"
                    subtitle: "PNG • JPG • WEBP"
                    iconName: "image"
                    active: !Theme.wallpapersDisabled && !(root._bg && root._bg.liveWallpaperEnabled)
                    onClicked: {
                        if (root.shellState) root.shellState.setWallpapersDisabled(false);
                        else Theme.setWallpapersDisabled(false);
                        if (root._bg) root._bg.liveWallpaperEnabled = false;
                    }
                }
                UI.LargeButton {
                    title: "Live Video"
                    subtitle: Theme.reduceMotion ? "Paused (Reduce motion)" : "MP4 • WEBM • GIF"
                    iconName: "video"
                    enabled: !Theme.reduceMotion
                    active: !Theme.wallpapersDisabled && !Theme.reduceMotion && Boolean(root._bg && root._bg.liveWallpaperEnabled)
                    onClicked: {
                        if (root.shellState) root.shellState.setWallpapersDisabled(false);
                        else Theme.setWallpapersDisabled(false);
                        if (root._bg) root._bg.liveWallpaperEnabled = true;
                    }
                }
                UI.LargeButton {
                    title: "Disabled"
                    subtitle: "Solid theme surface"
                    iconName: "eye-off"
                    active: Theme.wallpapersDisabled
                    onClicked: {
                        if (root.shellState) root.shellState.setWallpapersDisabled(true);
                        else Theme.setWallpapersDisabled(true);
                    }
                }
            }

            SectionLabel { text: "Wallpaper & Transitions" }
            SettingGroup {
                SettingRow {
                    showDivider: true
                    iconName: Theme.wallpapersDisabled ? "eye-off" : "image"
                    title: "Wallpapers"
                    subtitle: Theme.wallpapersDisabled
                        ? "Off • Background follows your manual theme surface color" + (Theme.surfaceGradientEnabled ? " & gradient" : "") + " (adaptive colors off)"
                        : "Display desktop wallpaper image (turn off to use your theme's surface color & manual colors)"
                    searchKeywords: "wallpapers disable wallpapers solid background theme color no wallpaper off"

                    CtrlSwitch {
                        checked: !Theme.wallpapersDisabled
                        onToggled: (v) => {
                            if (root.shellState) root.shellState.setWallpapersDisabled(!v);
                            else Theme.setWallpapersDisabled(!v);
                        }
                    }
                }
                SettingRow {
                    showDivider: false
                    enabled: !Theme.wallpapersDisabled && !Theme.reduceMotion
                    opacity: (!Theme.wallpapersDisabled && !Theme.reduceMotion) ? 1.0 : 0.45
                    iconName: "video"
                    title: "Live Wallpapers"
                    subtitle: Theme.reduceMotion
                        ? "Paused while Reduce motion~ is active"
                        : ((root._bg && root._bg.liveWallpaperEnabled)
                            ? "On • Supports looping video (.mp4, .webm, .mkv, .mov) & animated GIF wallpapers"
                            : "Enable animated video and GIF desktop wallpapers")
                    searchKeywords: "live wallpaper animated video gif mp4 webm motion background performance"

                    CtrlSwitch {
                        checked: Boolean(root._bg && root._bg.liveWallpaperEnabled)
                        enabled: !Theme.wallpapersDisabled && !Theme.reduceMotion
                        onToggled: (v) => {
                            if (root.shellState) root.shellState.setLiveWallpaperEnabled(v);
                            else if (root._bg) root._bg.liveWallpaperEnabled = v;
                        }
                    }
                }
            }
            WallpaperLockBanner {
                active: Boolean(root._bg && root._bg.liveWallpaperEnabled) && !Theme.wallpapersDisabled && !Theme.reduceMotion
                tone: Theme.warn
                iconName: "alert-triangle"
                message: "Live wallpapers continuously decode video/animation on the GPU, which increases power draw and may slightly reduce battery life or graphics performance during heavy workloads. Pauses automatically on lock screen or when Reduce motion~ is enabled."
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 12
                enabled: !Theme.wallpapersDisabled
                opacity: Theme.wallpapersDisabled ? 0.45 : 1.0
                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                WallpaperLockBanner {
                    active: Theme.reduceMotion && !Theme.wallpapersDisabled
                    message: "Wallpaper transitions are locked to fast crossfade while Reduce motion~ is active."
                }

                GridLayout {
                    Layout.fillWidth: true; columns: 3; columnSpacing: 8; rowSpacing: 8
                    enabled: !Theme.reduceMotion
                    opacity: Theme.reduceMotion ? 0.45 : 1.0
                    Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    PresetCard {
                        title: "Crossfade + Scale"
                        subtitle: "Smooth zoom & fade"
                        active: !Theme.reduceMotion && Boolean(root._bg && root._bg.transitionMode === "crossfade-scale")
                        onTriggered: { if (root._bg) root._bg.transitionMode = "crossfade-scale"; }
                    }
                    PresetCard {
                        title: "Crossfade"
                        subtitle: "Clean opacity blend"
                        active: Theme.reduceMotion || Boolean(root._bg && root._bg.transitionMode === "crossfade")
                        onTriggered: { if (root._bg) root._bg.transitionMode = "crossfade"; }
                    }
                    PresetCard {
                        title: "Instant"
                        subtitle: "Zero transition delay"
                        active: !Theme.reduceMotion && Boolean(root._bg && root._bg.transitionMode === "instant")
                        onTriggered: { if (root._bg) root._bg.transitionMode = "instant"; }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    SvgIcon {
                        sourceName: "image"
                        iconSize: 15
                        color: Theme.textSub
                    }
                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: (root._bg ? (root._bg.wallpapers.length + " / " + root._bg.maxWallpapers) : "0 / 0") + " • ~/.config/paithosh/wallpapers"
                        color: Theme.textMuted
                        font.family: Theme.fontMono
                        font.pixelSize: 11
                        elide: Text.ElideMiddle
                    }
                    CtrlBtn {
                        text: "Open Folder"
                        ghost: true
                        onClicked: {
                            if (root.shellState && root._bg) root.shellState.openFilesAt(root._bg.wallpaperDir, "");
                        }
                    }
                    CtrlBtn {
                        text: (root._bg && root._bg.importing) ? "Adding..." : "Add Wallpaper"
                        enabled: !(root._bg && root._bg.importing)
                        onClicked: {
                            if (root.shellState) root.shellState.openWallpaperPicker();
                        }
                    }
                }
                Rectangle {
                    visible: !root._bg || root._bg.wallpapers.length === 0
                    Layout.fillWidth: true
                    implicitHeight: 112
                    radius: 12
                    clip: true
                    color: Theme.cardBg
                    border.width: 1
                    border.color: Theme.borderSubtle

                    ColumnLayout {
                        anchors.centerIn: parent
                        width: Math.min(parent.width - 32, 360)
                        spacing: 8

                        RowLayout {
                            Layout.alignment: Qt.AlignHCenter
                            spacing: 8
                            SvgIcon {
                                sourceName: "image"
                                iconSize: 18
                                color: Theme.textSub
                            }
                            Text {
                                text: "No wallpapers in Paithosh yet"
                                color: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                            }
                        }
                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            horizontalAlignment: Text.AlignHCenter
                            text: "Add an image to copy it into ~/.config/paithosh/wallpapers and apply it immediately."
                            color: Theme.textSub
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            wrapMode: Text.WordWrap
                        }
                    }
                }
                GridLayout {
                    visible: Boolean(root._bg && root._bg.wallpapers.length > 0)
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: 10
                    rowSpacing: 10
                    Repeater {
                        model: root._bg ? root._bg.wallpapers : []
                        delegate: Rectangle {
                            id: wpCard
                            required property string modelData
                            required property int index
                            readonly property bool isActive: Boolean(root._bg && root._bg.currentIndex === index)
                            readonly property bool isVideo: Boolean(root._bg && root._bg.isVideoPath(modelData))
                            readonly property bool isGif: Boolean(root._bg && root._bg.isAnimatedImagePath(modelData))
                            readonly property string previewUrl: root._bg ? root._bg.previewUrlFor(modelData) : ""

                            Layout.fillWidth: true
                            implicitHeight: 168
                            radius: 12
                            clip: true
                            color: isActive ? Theme.cardHover : (wpMouse.containsMouse ? Theme.cardHover : Theme.cardBg)
                            border.width: isActive ? 2 : 1
                            border.color: isActive
                                ? Theme.accent
                                : (wpMouse.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45) : Theme.borderSubtle)
                            scale: wpMouse.pressed ? 0.96 : 1.0

                            Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            Behavior on border.color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 8
                                spacing: 8

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    radius: 8
                                    clip: true
                                    color: Theme.surfaceRaised

                                    Image {
                                        id: wpPreviewImg
                                        anchors.fill: parent
                                        source: wpCard.previewUrl
                                        visible: wpCard.previewUrl !== ""
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                        cache: true
                                        sourceSize.width: Theme.reduceMotion ? 240 : 480
                                        sourceSize.height: Theme.reduceMotion ? 135 : 270
                                        scale: wpMouse.containsMouse ? 1.04 : 1.0
                                        opacity: status === Image.Ready ? 1.0 : 0.0
                                        Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                                        Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                    }

                                    SvgIcon {
                                        anchors.centerIn: parent
                                        opacity: (wpCard.isVideo && wpPreviewImg.status !== Image.Ready) ? 1.0 : 0.0
                                        visible: opacity > 0.01
                                        sourceName: "video"
                                        iconSize: 28
                                        color: Theme.textSub
                                        Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                    }

                                    Rectangle {
                                        visible: wpCard.isVideo || wpCard.isGif
                                        anchors.top: parent.top
                                        anchors.left: parent.left
                                        anchors.margins: 6
                                        height: 20
                                        implicitWidth: wpKindLbl.implicitWidth + 12
                                        radius: 10
                                        clip: true
                                        color: Qt.rgba(Theme.pillBg.r, Theme.pillBg.g, Theme.pillBg.b, 0.78)
                                        border.width: 1
                                        border.color: Theme.borderSubtle

                                        Text {
                                            id: wpKindLbl
                                            anchors.centerIn: parent
                                            text: wpCard.isVideo ? "LIVE" : "GIF"
                                            color: Theme.text
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
                                            font.weight: Font.DemiBold
                                        }
                                    }

                                    Rectangle {
                                        anchors.top: parent.top
                                        anchors.right: parent.right
                                        anchors.margins: 6
                                        height: 20
                                        implicitWidth: wpBadgeLbl.implicitWidth + 14
                                        radius: 10
                                        clip: true
                                        color: wpCard.isActive ? Theme.accent : Qt.rgba(Theme.pillBg.r, Theme.pillBg.g, Theme.pillBg.b, 0.78)
                                        border.width: wpCard.isActive ? 0 : 1
                                        border.color: wpMouse.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.55) : Theme.borderSubtle
                                        opacity: wpCard.isActive ? 1.0 : (wpMouse.containsMouse ? 1.0 : 0.82)

                                        Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                        Behavior on border.color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                        Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                                        Text {
                                            id: wpBadgeLbl
                                            anchors.centerIn: parent
                                            text: wpCard.isActive ? "Active" : "Apply"
                                            color: wpCard.isActive ? Theme.accentFg : Theme.text
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
                                            font.weight: Font.DemiBold
                                        }
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    spacing: 2
                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: wpCard.modelData.split("/").pop()
                                        color: Theme.text
                                        font.family: Theme.fontSans
                                        font.pixelSize: 12
                                        font.weight: Font.DemiBold
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: wpCard.modelData.replace("file://", "")
                                        color: Theme.textSub
                                        font.family: Theme.fontMono
                                        font.pixelSize: 10
                                        elide: Text.ElideMiddle
                                    }
                                }
                            }

                            MouseArea {
                                id: wpMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.ArrowCursor
                                onClicked: {
                                    if (root._bg) root._bg.selectWallpaper(wpCard.modelData);
                                }
                            }
                        }
                    }
                }
            }
        }

        // ==================== TAB 3: EFFECTS ====================
        ColumnLayout {
            id: appEffectsTab
            anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
            spacing: Theme.sectionSpacing
            opacity: root.appearanceHost.appearanceTab === "effects" ? 1.0 : 0.0
            visible: opacity > 0.01
            Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }

            // Tier 2: Live Window Decoration Preview
            UI.SettingGroup {
                Item {
                    Layout.fillWidth: true
                    implicitHeight: effPreviewCol.implicitHeight + 24

                    ColumnLayout {
                        id: effPreviewCol
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            SvgIcon { sourceName: "layers"; iconSize: 14; color: Theme.textSub }
                            ColumnLayout {
                                Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 1
                                Text {
                                    Layout.fillWidth: true; Layout.minimumWidth: 0
                                    text: "Window Decoration Preview"
                                    color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }
                                Text {
                                    Layout.fillWidth: true; Layout.minimumWidth: 0
                                    text: "ROUNDING " + CompositorService.cornerRounding + "px • SHADOW " + (!Theme.reduceMotion && CompositorService.shadowEnabled ? "ON" : "OFF") + " • BLUR " + (!Theme.reduceMotion && CompositorService.blurEnabled ? (CompositorService.blurSize + "px") : "OFF") + " • STIFF " + CompositorService.springStiffness
                                    color: Theme.textSub; font.family: Theme.fontMono; font.pixelSize: 10
                                    elide: Text.ElideRight
                                }
                            }
                            Rectangle {
                                height: 22; radius: 11; clip: true
                                width: effStateLbl.implicitWidth + 16
                                color: !Theme.reduceMotion ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.16) : Theme.surfaceRaised
                                border.width: 1
                                border.color: !Theme.reduceMotion ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45) : Theme.borderSubtle
                                Text {
                                    id: effStateLbl
                                    anchors.centerIn: parent
                                    text: Theme.reduceMotion ? "REDUCED" : "ACTIVE"
                                    color: !Theme.reduceMotion ? Theme.accent : Theme.textMuted
                                    font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.DemiBold
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            height: 156
                            radius: 10
                            clip: true
                            color: Theme.surfaceBg
                            border.width: 1
                            border.color: Theme.borderSubtle

                            Canvas {
                                anchors.fill: parent
                                onPaint: {
                                    const ctx = getContext("2d");
                                    ctx.clearRect(0, 0, width, height);
                                    ctx.strokeStyle = Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.04);
                                    ctx.lineWidth = 1;
                                    for (let x = 24; x < width; x += 24) {
                                        ctx.beginPath(); ctx.moveTo(x, 0); ctx.lineTo(x, height); ctx.stroke();
                                    }
                                    for (let y = 24; y < height; y += 24) {
                                        ctx.beginPath(); ctx.moveTo(0, y); ctx.lineTo(width, y); ctx.stroke();
                                    }
                                }
                            }

                            Rectangle {
                                anchors.centerIn: parent
                                width: 280; height: 108
                                radius: Math.max(0, Math.min(24, Theme.reduceMotion ? 10 : CompositorService.cornerRounding))
                                clip: true
                                color: Theme.pillBg
                                opacity: Theme.reduceMotion ? 1.0 : CompositorService.inactiveOpacity
                                border.width: 1.5
                                border.color: Theme.borderSubtle
                                Behavior on radius { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                                ColumnLayout {
                                    anchors.fill: parent; anchors.margins: 12; spacing: 6
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text { Layout.fillWidth: true; Layout.minimumWidth: 0; text: "Sample Window"; color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 11; font.weight: Font.DemiBold; elide: Text.ElideRight }
                                        Text { text: "r: " + (Theme.reduceMotion ? 10 : CompositorService.cornerRounding) + "px"; color: Theme.textMuted; font.family: Theme.fontMono; font.pixelSize: 10 }
                                    }
                                    Item { Layout.fillHeight: true }
                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: (!Theme.reduceMotion && CompositorService.blurEnabled) ? ("Kawase Blur " + CompositorService.blurSize + "px • " + CompositorService.blurPasses + "p") : "Blur Off"
                                        color: Theme.textSub; font.family: Theme.fontMono; font.pixelSize: 10
                                    }
                                    Item { Layout.fillHeight: true }
                                }
                            }
                        }
                    }
                }
            }

            WallpaperLockBanner {
                active: Theme.reduceMotion
                message: "Window decoration, shadows, Kawase blur, and spring physics are locked while Reduce motion~ is active (blur & shadows off, fast slide/fade curves)."
            }

            SectionLabel { text: "Window Decoration" }
            GridLayout {
                Layout.fillWidth: true; columns: 3; columnSpacing: 8; rowSpacing: 8
                enabled: !Theme.reduceMotion
                opacity: Theme.reduceMotion ? 0.45 : 1.0
                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                PresetCard {
                    title: "Soft Glass"
                    subtitle: "18px • Shadows On"
                    active: CompositorService.cornerRounding === 18 && CompositorService.shadowEnabled
                    onTriggered: { CompositorService.setDecoration(18, true, 0.96); root.appearanceChanged(); }
                }
                PresetCard {
                    title: "Crisp Modern"
                    subtitle: "10px • Shadows On"
                    active: CompositorService.cornerRounding === 10 && CompositorService.shadowEnabled
                    onTriggered: { CompositorService.setDecoration(10, true, 0.98); root.appearanceChanged(); }
                }
                PresetCard {
                    title: "Sharp Minimal"
                    subtitle: "0px • No Shadows"
                    active: CompositorService.cornerRounding === 0 && !CompositorService.shadowEnabled
                    onTriggered: { CompositorService.setDecoration(0, false, 1.0); root.appearanceChanged(); }
                }
            }

            SectionLabel { text: "Motion & Blur" }
            GridLayout {
                Layout.fillWidth: true; columns: 3; columnSpacing: 8; rowSpacing: 8
                enabled: !Theme.reduceMotion
                opacity: Theme.reduceMotion ? 0.45 : 1.0
                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                PresetCard {
                    title: "Paithosh Spring"
                    subtitle: "Stiffness 260 • Blur 6px"
                    active: CompositorService.animationsEnabled && CompositorService.springStiffness === 260 && CompositorService.blurEnabled
                    onTriggered: { CompositorService.setAnimationsEnabled(true); CompositorService.setSpringCurve(260, 23); CompositorService.setBlurConfig(true, 6, 2, 0.12); root.appearanceChanged(); }
                }
                PresetCard {
                    title: "Snappy & Crisp"
                    subtitle: "Stiffness 420 • Blur 4px"
                    active: CompositorService.animationsEnabled && CompositorService.springStiffness === 420
                    onTriggered: { CompositorService.setAnimationsEnabled(true); CompositorService.setSpringCurve(420, 30); CompositorService.setBlurConfig(true, 4, 1, 0.08); root.appearanceChanged(); }
                }
                PresetCard {
                    title: "Zero Motion"
                    subtitle: "Animations Off • No Blur"
                    active: !CompositorService.animationsEnabled && !CompositorService.blurEnabled
                    onTriggered: { CompositorService.setAnimationsEnabled(false); CompositorService.setBlurConfig(false, 4, 1, 0.0); root.appearanceChanged(); }
                }
            }

            SettingGroup {
                enabled: !Theme.reduceMotion
                opacity: Theme.reduceMotion ? 0.45 : 1.0
                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                SettingRow {
                    showDivider: false; iconName: "palette"; title: "Drop Shadows"
                    subtitle: Theme.reduceMotion ? "Disabled by Reduce motion~" : "Render soft ambient window shadows"
                    unsupportedReason: CompositorService.caps.visualGapsBorders ? "" : "Not supported on current compositor"
                    CtrlSwitch { checked: !Theme.reduceMotion && CompositorService.shadowEnabled; onToggled: (v) => { CompositorService.setDecoration(CompositorService.cornerRounding, v, CompositorService.inactiveOpacity); root.appearanceChanged(); } }
                }
                SettingRow {
                    iconName: "palette"; title: "Dim inactive windows"
                    subtitle: Theme.reduceMotion ? "Disabled by Reduce motion~" : "Subtle translucency on unfocused windows"
                    unsupportedReason: CompositorService.caps.visualGapsBorders ? "" : "Not supported on current compositor"
                    CtrlSwitch { checked: !Theme.reduceMotion && CompositorService.inactiveOpacity < 0.99; onToggled: (v) => { CompositorService.setDecoration(CompositorService.cornerRounding, CompositorService.shadowEnabled, v ? 0.94 : 1.0); root.appearanceChanged(); } }
                }
                SettingRow {
                    iconName: "palette"; title: CompositorService.compositorLabel + " Animations"
                    subtitle: Theme.reduceMotion ? "Managed by Reduce motion~ (fast slide/fade)" : (CompositorService.animationsEnabled ? "Enabled • Spring & bezier motion active" : "Disabled • Instant window transitions")
                    unsupportedReason: CompositorService.caps.visualAnimations ? "" : "Not supported on current compositor"
                    CtrlSwitch { checked: Theme.reduceMotion || CompositorService.animationsEnabled; onToggled: (v) => { CompositorService.setAnimationsEnabled(v); root.appearanceChanged(); } }
                }
                SettingRow {
                    iconName: "palette"; title: "Kawase Blur"
                    subtitle: Theme.reduceMotion ? "Disabled by Reduce motion~" : (CompositorService.blurEnabled ? ("Enabled • " + CompositorService.blurSize + "px • " + CompositorService.blurPasses + " passes") : "Disabled")
                    unsupportedReason: CompositorService.caps.visualBlur ? "" : "Not supported on current compositor"
                    CtrlSwitch { checked: !Theme.reduceMotion && CompositorService.blurEnabled; onToggled: (v) => { CompositorService.setBlurConfig(v, CompositorService.blurSize, CompositorService.blurPasses, CompositorService.blurVibrancy); root.appearanceChanged(); } }
                }
            }

            AdvancedSection {
                enabled: !Theme.reduceMotion
                opacity: Theme.reduceMotion ? 0.45 : 1.0
                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                subtitle: Theme.reduceMotion ? "Locked while Reduce motion~ is active" : "Corner rounding, shadow spread, spring physics & Kawase blur"
                SettingRow {
                    showDivider: false; iconName: "palette"; title: "Corner rounding"; subtitle: "Window border radius"
                    CtrlSlider { from: 0; to: 28; value: CompositorService.cornerRounding; unit: "px"; onMoved: (v) => { CompositorService.setDecoration(v, CompositorService.shadowEnabled, CompositorService.inactiveOpacity); root.appearanceChanged(); } }
                }
                SettingRow {
                    iconName: "palette"; title: "Inactive opacity"; subtitle: "Opacity of unfocused windows"
                    CtrlSlider { from: 60; to: 100; value: Math.round(CompositorService.inactiveOpacity * 100); unit: "%"; onMoved: (v) => { CompositorService.setDecoration(CompositorService.cornerRounding, CompositorService.shadowEnabled, v / 100.0); root.appearanceChanged(); } }
                }
                SettingRow {
                    iconName: "palette"; title: "Shadow range"; subtitle: "Drop shadow spread radius"
                    CtrlSlider { from: 0; to: 48; value: root.appearanceHost.shadowRange; unit: "px"; onMoved: (v) => { root.appearanceHost.shadowRange = v; Theme.shadowRange = v; root.appearanceChanged(); } }
                }
                SettingRow {
                    iconName: "palette"; title: "Spring Stiffness"; subtitle: "Motion responsiveness (" + CompositorService.springStiffness + ")"
                    unsupportedReason: CompositorService.caps.visualSpringCurve ? "" : "Hyprland only"
                    CtrlSlider { from: 80; to: 600; value: CompositorService.springStiffness; unit: ""; enabled: CompositorService.animationsEnabled; onMoved: (v) => { CompositorService.setSpringCurve(v, CompositorService.springDamping); root.appearanceChanged(); } }
                }
                SettingRow {
                    iconName: "palette"; title: "Spring Damping"; subtitle: "Settle resistance (" + CompositorService.springDamping + ")"
                    unsupportedReason: CompositorService.caps.visualSpringCurve ? "" : "Hyprland only"
                    CtrlSlider { from: 5; to: 60; value: CompositorService.springDamping; unit: ""; enabled: CompositorService.animationsEnabled; onMoved: (v) => { CompositorService.setSpringCurve(CompositorService.springStiffness, v); root.appearanceChanged(); } }
                }
                SettingRow {
                    iconName: "palette"; title: "Blur Size"; subtitle: "Kawase blur radius in pixels"
                    CtrlSlider { from: 1; to: 24; value: CompositorService.blurSize; unit: "px"; enabled: CompositorService.blurEnabled; onMoved: (v) => { CompositorService.setBlurConfig(CompositorService.blurEnabled, v, CompositorService.blurPasses, CompositorService.blurVibrancy); root.appearanceChanged(); } }
                }
                SettingRow {
                    iconName: "palette"; title: "Blur Passes"; subtitle: "Dual-pass iterations (1–6)"
                    CtrlSlider { from: 1; to: 6; value: CompositorService.blurPasses; unit: ""; enabled: CompositorService.blurEnabled; onMoved: (v) => { CompositorService.setBlurConfig(CompositorService.blurEnabled, CompositorService.blurSize, v, CompositorService.blurVibrancy); root.appearanceChanged(); } }
                }
                SettingRow {
                    iconName: "palette"; title: "Blur Vibrancy"; subtitle: "Color boost (" + Math.round(CompositorService.blurVibrancy * 100) + "%)"
                    CtrlSlider { from: 0; to: 100; value: Math.round(CompositorService.blurVibrancy * 100); unit: "%"; enabled: CompositorService.blurEnabled; onMoved: (v) => { CompositorService.setBlurConfig(CompositorService.blurEnabled, CompositorService.blurSize, CompositorService.blurPasses, v / 100.0); root.appearanceChanged(); } }
                }
            }
        }

        // ==================== TAB 4: CURSOR (Lazy) ====================
        Loader {
            id: cursorTabLoader
            anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
            active: root.appearanceHost ? root.appearanceHost.appearanceTab === "cursor" : false
            visible: active
            opacity: status === Loader.Ready && active ? 1.0 : 0.0
            Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
            sourceComponent: CursorSettingsPage {
                spotlightActive: root.spotlightActive
                pageMatchesQuery: root.pageMatchesQuery
                matchesSpotlightFn: root.matchesSpotlightFn
                onAppearanceChanged: root.appearanceChanged()
            }
        }
    }
}
