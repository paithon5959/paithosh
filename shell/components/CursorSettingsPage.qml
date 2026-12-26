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

    property bool spotlightActive: false
    property bool pageMatchesQuery: false
    property var matchesSpotlightFn: null

    signal appearanceChanged()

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

    function hueToHex(h) {
        const c = Qt.hsva(Math.max(0, Math.min(1, h)), 0.78, 0.96, 1.0);
        const ch = (v) => {
            const hx = Math.max(0, Math.min(255, Math.round(v * 255))).toString(16);
            return hx.length === 1 ? ("0" + hx) : hx;
        };
        return "#" + ch(c.r) + ch(c.g) + ch(c.b);
    }

    function hexHue(hex) {
        const c = Qt.color(CursorService.normalizeHex(hex));
        return c.hslHue >= 0 ? c.hslHue : 0.0;
    }

    // Missing mandatory dependency banner
    Rectangle {
        visible: !CursorService.depsReady || CursorService.lastError !== ""
        Layout.fillWidth: true
        implicitHeight: depWarnRow.implicitHeight + 20
        radius: 12
        clip: true
        color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.14)
        border.width: 1
        border.color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.42)

        RowLayout {
            id: depWarnRow
            anchors.fill: parent
            anchors.margins: 12
            spacing: 10
            SvgIcon { sourceName: "alert-triangle"; iconSize: 16; color: Theme.warn }
            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 2
                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: !CursorService.depsReady ? "Required cursor packages missing" : "Cursor sync warning"
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: !CursorService.depsReady
                        ? "Install hyprcursor and Cairo/Rsvg renderer to build custom cursors."
                        : CursorService.lastError
                    color: Theme.textSub
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    elide: Text.ElideRight
                }
            }
            CtrlBtn {
                visible: !CursorService.depsReady
                text: PackageService.installingDeps ? "Installing..." : "Install Required"
                enabled: !PackageService.installingDeps
                onClicked: PackageService.installMissingCoreDeps(() => { CursorService.checkDeps(() => CursorService.applyNow(true)); })
            }
        }
    }

    // Tier 1: 3 Closed Custom Cursor Showcase Cards
    SectionLabel { text: "Cursor Style (Paithosh Collection)" }
    GridLayout {
        Layout.fillWidth: true
        columns: 3
        columnSpacing: 10
        rowSpacing: 10

        Repeater {
            model: CursorService.styleCatalog
            delegate: Rectangle {
                id: curCard
                required property var modelData
                readonly property bool isSelected: CursorService.style === modelData.id
                readonly property bool spotActive: root.isSpotlightActive()
                readonly property bool spotMatched: !spotActive || root.matchesSpotlight(modelData.name, modelData.subtitle, "cursor style sharp soft wedge")

                Layout.fillWidth: true
                implicitHeight: 172
                radius: 12
                clip: true
                opacity: spotMatched ? 1.0 : 0.28
                color: isSelected
                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
                    : (curMouse.containsMouse ? Theme.cardHover : Theme.cardBg)
                border.width: isSelected ? 1.5 : 1
                border.color: isSelected
                    ? Theme.accent
                    : (curMouse.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45) : Theme.borderSubtle)
                scale: curMouse.pressed ? 0.96 : 1.0

                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                Behavior on border.color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 8

                    // Split Dark/Light Preview Stage (concentric radius 8)
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: 8
                        clip: true
                        color: Theme.pillBg
                        border.width: 1
                        border.color: Theme.borderSubtle

                        // Right light contrast surface
                        Rectangle {
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            anchors.right: parent.right
                            width: Math.round(parent.width / 2)
                            color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.88)
                        }

                        // Live generated cursor vector preview
                        Image {
                            anchors.centerIn: parent
                            width: 48
                            height: 48
                            sourceSize: Qt.size(96, 96)
                            source: CursorService.previewTag !== ""
                                ? ("file://" + CursorService.previewDir + "/preview-" + curCard.modelData.id + "-" + CursorService.previewTag + ".svg")
                                : ""
                            smooth: true
                            asynchronous: true
                            cache: false
                            scale: curMouse.containsMouse ? 1.10 : (curCard.isSelected ? 1.04 : 1.0)
                            Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }
                        }

                        // Earned Active badge
                        Rectangle {
                            anchors.top: parent.top
                            anchors.right: parent.right
                            anchors.margins: 6
                            height: 18
                            implicitWidth: curActiveLbl.implicitWidth + 12
                            radius: 9
                            clip: true
                            color: Theme.accent
                            opacity: curCard.isSelected ? 1.0 : 0.0
                            scale: curCard.isSelected ? 1.0 : 0.88
                            visible: opacity > 0.01
                            Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                            Behavior on scale { NumberAnimation { duration: 170; easing.type: Easing.OutBack } }

                            Text {
                                id: curActiveLbl
                                anchors.centerIn: parent
                                text: "Active"
                                color: Theme.accentFg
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
                            text: curCard.modelData.name
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: curCard.modelData.subtitle
                            color: Theme.textSub
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                    }
                }

                MouseArea {
                    id: curMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.ArrowCursor
                    onClicked: {
                        CursorService.setStyle(curCard.modelData.id);
                        root.appearanceChanged();
                    }
                }
            }
        }
    }

    // Tier 2: Core Options
    SectionLabel { text: "Scale, Color & Motion" }
    SettingGroup {
        SettingRow {
            showDivider: false
            iconName: "maximize"
            title: "Cursor Size"
            subtitle: "Quick scale presets • Synced across Hyprland, GTK & Qt"
            searchKeywords: "cursor size scale px 20 24 32 40"

            RowLayout {
                spacing: 6
                Repeater {
                    model: [20, 24, 32, 40]
                    delegate: Rectangle {
                        id: szChip
                        required property int modelData
                        readonly property bool active: CursorService.size === modelData
                        implicitWidth: szLbl.implicitWidth + 16
                        height: 28
                        radius: 8
                        clip: true
                        color: active
                            ? Theme.accent
                            : (szMouse.containsMouse ? Theme.cardHover : Theme.surfaceRaised)
                        border.width: 1
                        border.color: active
                            ? Theme.accent
                            : (szMouse.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42) : Theme.borderSubtle)
                        scale: szMouse.pressed ? 0.94 : 1.0
                        Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        Behavior on border.color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }

                        Text {
                            id: szLbl
                            anchors.centerIn: parent
                            text: szChip.modelData + "px"
                            color: szChip.active ? Theme.accentFg : Theme.text
                            font.family: Theme.fontMono
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                        }

                        MouseArea {
                            id: szMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.ArrowCursor
                            onClicked: {
                                CursorService.setSize(szChip.modelData);
                                root.appearanceChanged();
                            }
                        }
                    }
                }
            }
        }

        SettingRow {
            iconName: "contrast"
            title: "Color Mode"
            subtitle: "Auto screen contrast, active theme accent, or fixed color"
            searchKeywords: "cursor color auto contrast theme fixed"

            RowLayout {
                spacing: 6
                Repeater {
                    model: [
                        { id: "auto", label: "Auto Contrast" },
                        { id: "theme", label: "Theme" },
                        { id: "fixed", label: "Fixed" }
                    ]
                    delegate: Rectangle {
                        id: cmChip
                        required property var modelData
                        readonly property bool chipDisabled: modelData.id === "auto" && !CompositorService.caps.cursorAutoContrast
                        readonly property bool active: CursorService.colorMode === modelData.id
                        implicitWidth: cmLbl.implicitWidth + 18
                        height: 28
                        radius: 8
                        clip: true
                        enabled: !chipDisabled
                        opacity: chipDisabled ? 0.45 : 1.0
                        color: active
                            ? Theme.accent
                            : (cmMouse.containsMouse ? Theme.cardHover : Theme.surfaceRaised)
                        border.width: 1
                        border.color: active
                            ? Theme.accent
                            : (cmMouse.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42) : Theme.borderSubtle)
                        scale: cmMouse.pressed ? 0.94 : 1.0
                        Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        Behavior on border.color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }

                        Text {
                            id: cmLbl
                            anchors.centerIn: parent
                            text: cmChip.modelData.label
                            color: cmChip.active ? Theme.accentFg : Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                        }

                        MouseArea {
                            id: cmMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.ArrowCursor
                            onClicked: {
                                CursorService.setColorMode(cmChip.modelData.id);
                                root.appearanceChanged();
                            }
                        }
                    }
                }
            }
        }

        // Animated Color Mode Detail Drawer (zero 0ms snap, strict clip)
        Item {
            id: colorDrawer
            Layout.fillWidth: true
            implicitHeight: {
                if (CursorService.colorMode === "fixed") return fixedDetailCol.implicitHeight + 24;
                if (CursorService.colorMode === "theme") return themeDetailRow.implicitHeight + 20;
                return autoDetailRow.implicitHeight + 20;
            }
            clip: true
            Behavior on implicitHeight { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }

            Rectangle {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: 1
                color: Theme.borderSubtle
            }

            // Auto Contrast Detail
            RowLayout {
                id: autoDetailRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 14
                anchors.topMargin: 10
                spacing: 10
                opacity: CursorService.colorMode === "auto" ? 1.0 : 0.0
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: "Samples luminance under the cursor to flip dark/light ink smoothly."
                    color: Theme.textSub
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    elide: Text.ElideRight
                }
                Rectangle {
                    height: 24
                    implicitWidth: autoToneLbl.implicitWidth + 16
                    radius: 8
                    clip: true
                    color: Theme.surfaceRaised
                    border.width: 1
                    border.color: Theme.borderSubtle
                    Text {
                        id: autoToneLbl
                        anchors.centerIn: parent
                        text: CursorService.activeContrastTone === "dark" ? "Screen Light → Dark Ink" : "Screen Dark → Light Ink"
                        color: Theme.text
                        font.family: Theme.fontMono
                        font.pixelSize: 10
                    }
                }
            }

            // Follow Theme Detail
            RowLayout {
                id: themeDetailRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 14
                anchors.topMargin: 10
                spacing: 10
                opacity: CursorService.colorMode === "theme" ? 1.0 : 0.0
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                Rectangle {
                    width: 22
                    height: 22
                    radius: 11
                    color: Theme.accent
                    border.width: 2
                    border.color: Theme.accentFg
                }
                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: "Synced to " + Theme.activePreset + " accent • Contrasting outline computed automatically"
                    color: Theme.textSub
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    elide: Text.ElideRight
                }
                Text {
                    text: String(Theme.accent).toLowerCase()
                    color: Theme.text
                    font.family: Theme.fontMono
                    font.pixelSize: 11
                }
            }

            // Fixed Color Detail
            ColumnLayout {
                id: fixedDetailCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 14
                anchors.topMargin: 12
                spacing: 10
                opacity: CursorService.colorMode === "fixed" ? 1.0 : 0.0
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Repeater {
                        model: CursorService.fixedSwatches
                        delegate: Rectangle {
                            id: swDot
                            required property string modelData
                            readonly property bool active: CursorService.fixedColor.toLowerCase() === modelData.toLowerCase()
                            width: 24
                            height: 24
                            radius: 12
                            color: modelData
                            border.width: active ? 2 : 1
                            border.color: active ? Theme.accent : Theme.borderSubtle
                            scale: swDotMouse.pressed ? 0.90 : (swDotMouse.containsMouse ? 1.08 : 1.0)
                            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }

                            MouseArea {
                                id: swDotMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.ArrowCursor
                                onClicked: {
                                    CursorService.setFixedColor(swDot.modelData);
                                    root.appearanceChanged();
                                }
                            }
                        }
                    }

                    HueSlider {
                        Layout.fillWidth: true
                        value: root.hexHue(CursorService.fixedColor)
                        onMoved: {
                            CursorService.setFixedColor(root.hueToHex(value));
                            root.appearanceChanged();
                        }
                    }

                    Rectangle {
                        height: 24
                        implicitWidth: hexLbl.implicitWidth + 14
                        radius: 6
                        color: Theme.surfaceRaised
                        border.width: 1
                        border.color: Theme.borderSubtle
                        Text {
                            id: hexLbl
                            anchors.centerIn: parent
                            text: CursorService.fixedColor
                            color: Theme.text
                            font.family: Theme.fontMono
                            font.pixelSize: 10
                        }
                    }
                }
            }
        }

        SettingRow {
            iconName: "sparkles"
            title: "Motion Blur Cursor"
            unsupportedReason: CompositorService.caps.cursorMotionBlur ? "" : "Hyprland only"
            subtitle: Theme.reduceMotion
                ? "Disabled by Reduce motion~"
                : (CursorService.motionBlur
                    ? ("32-tap GPU shutter blur • Synced to " + Math.round(CursorService.cursorRefreshHz) + " Hz display")
                    : "Continuous directional GPU blur synced to display refresh rate")
            searchKeywords: "cursor motion blur experimental trail refresh rate hz"
            enabled: !Theme.reduceMotion
            opacity: Theme.reduceMotion ? 0.45 : 1.0

            RowLayout {
                spacing: 10
                Rectangle {
                    height: 20
                    implicitWidth: expLbl.implicitWidth + 12
                    radius: 6
                    clip: true
                    color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.14)
                    border.width: 1
                    border.color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.42)
                    Text {
                        id: expLbl
                        anchors.centerIn: parent
                        text: "Experimental"
                        color: Theme.warn
                        font.family: Theme.fontMono
                        font.pixelSize: 10
                        font.weight: Font.DemiBold
                    }
                }
                CtrlSwitch {
                    checked: !Theme.reduceMotion && CursorService.motionBlur
                    enabled: !Theme.reduceMotion
                    onToggled: (v) => {
                        CursorService.setMotionBlur(v);
                        root.appearanceChanged();
                    }
                }
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: (!Theme.reduceMotion && CursorService.motionBlur) ? blurThreshRow.implicitHeight : 0
            clip: true
            visible: Layout.preferredHeight > 0.5
            Behavior on Layout.preferredHeight { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

            SettingRow {
                id: blurThreshRow
                width: parent.width
                iconName: "bolt"
                title: "Activation Speed"
                subtitle: CursorService.motionBlurThreshold <= 0
                    ? "Always active • Blurs even during slow pointer movement"
                    : ("No shadow on slow moves • Triggers above " + CursorService.motionBlurThreshold + " px/s")
                searchKeywords: "cursor motion blur activation speed threshold acceleration trigger"
                opacity: (!Theme.reduceMotion && CursorService.motionBlur) ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

                CtrlSlider {
                    from: 0; to: 2400; stepSize: 100; value: CursorService.motionBlurThreshold; unit: "px/s"
                    enabled: !Theme.reduceMotion && CursorService.motionBlur
                    onMoved: (v) => {
                        CursorService.setMotionBlurThreshold(v);
                    }
                }
            }
        }

        SettingRow {
            iconName: "layers"
            title: "Hyprcursor, GTK & Qt Sync"
            subtitle: CursorService.applying
                ? "Building dual-format Hyprcursor & XCursor assets..."
                : (CursorService.activeThemeId !== ""
                    ? ("Active: " + CursorService.activeThemeId + " • GTK3/4 + Qt5/6")
                    : "Syncs Hyprcursor, XCursor, system desktop & KDE/Qt")
            searchKeywords: "cursor sync gtk qt hyprcursor xcursor"

            CtrlBtn {
                text: CursorService.applying ? "Syncing..." : "Re-sync"
                ghost: true
                enabled: !CursorService.applying && CursorService.depsReady
                onClicked: CursorService.applyNow(true)
            }
        }
    }

    // Tier 3: Collapsed Advanced Section
    AdvancedSection {
        expanded: false
        subtitle: "Fine cursor size (16–64px), motion blur strength & reset"
        SettingRow {
            showDivider: false
            iconName: "maximize"
            title: "Fine Cursor Size"
            subtitle: "Exact logical pixel height across all toolkits"
            searchKeywords: "cursor size slider fine px"
            CtrlSlider {
                from: 16; to: 64; stepSize: 1; value: CursorService.size; unit: "px"
                onMoved: (v) => {
                    CursorService.setSize(v);
                    root.appearanceChanged();
                }
            }
        }
        SettingRow {
            iconName: "sparkles"
            title: "Motion Blur Intensity"
            subtitle: Theme.reduceMotion ? "Disabled by Reduce motion~" : "Trail opacity & velocity stretch"
            searchKeywords: "cursor motion blur intensity strength"
            enabled: !Theme.reduceMotion
            opacity: Theme.reduceMotion ? 0.45 : 1.0
            CtrlSlider {
                from: 30; to: 100; stepSize: 5; value: Math.round(CursorService.motionBlurStrength * 100); unit: "%"
                enabled: !Theme.reduceMotion && CursorService.motionBlur
                onMoved: (v) => {
                    CursorService.setMotionBlurStrength(v / 100.0);
                }
            }
        }
        SettingRow {
            iconName: "refresh"
            title: "Reset Cursor Defaults"
            subtitle: "Classic Sharp • 24px • Auto Contrast • Motion Blur Off"
            searchKeywords: "cursor reset default"
            CtrlBtn {
                text: "Reset"
                ghost: true
                onClicked: {
                    CursorService.resetDefaults();
                    root.appearanceChanged();
                }
            }
        }
    }
}
