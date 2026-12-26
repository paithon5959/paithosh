import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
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

    implicitWidth: 760
    implicitHeight: 540

    property bool advancedExpanded: false

    readonly property bool isEnabled: moduleService ? moduleService.enabled : true
    readonly property int idleSeconds: moduleService ? moduleService.idleSeconds : 15
    readonly property string activePreset: moduleService ? moduleService.preset : "classic"
    readonly property int barCount: moduleService ? moduleService.barCount : 64
    readonly property real sensitivity: moduleService ? moduleService.sensitivity : 1.0
    readonly property real backdropOpacity: moduleService ? moduleService.backdropOpacity : 0.55
    readonly property real logoScale: moduleService ? moduleService.logoScale : 1.0
    readonly property int rounds: moduleService ? moduleService.rounds : 4
    readonly property bool pauseOnFullscreen: moduleService ? moduleService.pauseOnFullscreen : true
    readonly property string visibleMode: moduleService ? moduleService.visibleMode : "always"
    readonly property bool previewActive: moduleService ? moduleService.previewActive : false

    Keys.onEscapePressed: function(event) {
        if (root.previewActive && root.moduleService) {
            root.moduleService.stopPreview();
            event.accepted = true;
        }
    }

    // PresetCard following Paithosh r: 11, earned active accent border + fill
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
            cursorShape: Qt.ArrowCursor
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
            id: scroller
            anchors.fill: parent
            contentWidth: width
            contentHeight: contentCol.implicitHeight + 32
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            ScrollBar.vertical: StyledScrollBar {
                policy: ScrollBar.AsNeeded
                baseOpacity: 0.22
            }

            ColumnLayout {
                id: contentCol
                width: scroller.width - 32
                x: 16
                y: 16
                spacing: 14

                // Header Row
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Rectangle {
                        width: 34
                        height: 34
                        radius: 17
                        color: Theme.accent

                        SvgIcon {
                            anchors.centerIn: parent
                            sourceName: "activity"
                            iconSize: 17
                            color: Theme.accentFg
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 1

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: "Visualizer"
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 20
                            font.weight: Font.Bold
                            elide: Text.ElideRight
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: root.previewActive
                                ? "Live preview active • Press Esc or Preview to close"
                                : (root.isEnabled
                                    ? "Appears on AFK when audio is playing"
                                    : "Visualizer is paused")
                            color: Theme.textSub
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                    }

                    UI.Button {
                        text: root.previewActive ? "Stop Preview" : "Preview"
                        iconName: root.previewActive ? "close" : "play"
                        active: root.previewActive
                        onClicked: {
                            if (root.moduleService) root.moduleService.togglePreview();
                        }
                    }

                    UI.Toggle {
                        checked: root.isEnabled
                        onToggled: function(v) {
                            if (root.moduleService) root.moduleService.setSetting("enabled", v);
                        }
                    }
                }

                // Section 1: Presets-First
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Text {
                        text: "STYLE PRESETS"
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        font.letterSpacing: 0.6
                    }

                    GridLayout {
                        Layout.fillWidth: true
                        columns: 3
                        columnSpacing: 10
                        rowSpacing: 10

                        PresetCard {
                            presetId: "classic"
                            title: "Radial Classic"
                            meta: "64 bars • 55% dim"
                        }
                        PresetCard {
                            presetId: "minimal"
                            title: "Minimal Ring"
                            meta: "48 bars • 30% dim"
                        }
                        PresetCard {
                            presetId: "ambient"
                            title: "Deep Ambient"
                            meta: "80 bars • 72% dim"
                        }
                    }
                }

                // Section 2: Core Settings Group
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: coreCol.implicitHeight
                    radius: 12
                    color: Theme.cardBg
                    border.width: 1
                    border.color: Theme.borderSubtle
                    clip: true

                    ColumnLayout {
                        id: coreCol
                        width: parent.width
                        spacing: 0

                        // AFK Delay Row
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.margins: 14
                            spacing: 10

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    spacing: 2

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: "AFK Delay"
                                        color: Theme.text
                                        font.family: Theme.fontSans
                                        font.pixelSize: 13
                                        font.weight: Font.Medium
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: "Idle time before the visualizer fades in"
                                        color: Theme.textMuted
                                        font.family: Theme.fontSans
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                    }
                                }

                                Text {
                                    text: root.idleSeconds + "s"
                                    color: Theme.text
                                    font.family: Theme.fontMono
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                Repeater {
                                    model: [5, 15, 30, 60]
                                    delegate: UI.Button {
                                        required property int modelData
                                        text: modelData + "s"
                                        active: root.idleSeconds === modelData
                                        onClicked: {
                                            if (root.moduleService) root.moduleService.setSetting("idleSeconds", modelData);
                                        }
                                    }
                                }

                                UI.Slider {
                                    showValue: false
                                    fillSlider: true
                                    Layout.fillWidth: true
                                    from: 3
                                    to: 180
                                    stepSize: 1
                                    value: root.idleSeconds
                                    onMoved: function(v) {
                                        if (root.moduleService) root.moduleService.setSetting("idleSeconds", v);
                                    }
                                }
                            }
                        }

                        // Hairline separator
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.leftMargin: 14
                            Layout.rightMargin: 14
                            height: 1
                            color: Theme.borderSubtle
                        }

                        // Visibility Mode Row (Always vs Background / empty workspace)
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.margins: 14
                            spacing: 12

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: 2

                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: "Visibility"
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                    elide: Text.ElideRight
                                }

                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: root.visibleMode === "background"
                                        ? "Only show on an empty workspace (wallpaper only)"
                                        : "Show over any workspace when AFK"
                                    color: Theme.textMuted
                                    font.family: Theme.fontSans
                                    font.pixelSize: 11
                                    elide: Text.ElideRight
                                }
                            }

                            RowLayout {
                                spacing: 6

                                UI.Button {
                                    text: "Always"
                                    active: root.visibleMode === "always"
                                    onClicked: {
                                        if (root.moduleService) root.moduleService.setSetting("visibleMode", "always");
                                    }
                                }

                                UI.Button {
                                    text: "Background"
                                    active: root.visibleMode === "background"
                                    onClicked: {
                                        if (root.moduleService) root.moduleService.setSetting("visibleMode", "background");
                                    }
                                }
                            }
                        }

                        // Hairline separator
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.leftMargin: 14
                            Layout.rightMargin: 14
                            height: 1
                            color: Theme.borderSubtle
                        }

                        // Pause on Fullscreen Row
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.margins: 14
                            spacing: 12

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: 2

                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: "Pause on Fullscreen"
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                    elide: Text.ElideRight
                                }

                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: "Stay hidden while watching fullscreen videos or playing games"
                                    color: Theme.textMuted
                                    font.family: Theme.fontSans
                                    font.pixelSize: 11
                                    elide: Text.ElideRight
                                }
                            }

                            UI.Toggle {
                                checked: root.pauseOnFullscreen
                                onToggled: function(v) {
                                    if (root.moduleService) root.moduleService.setSetting("pauseOnFullscreen", v);
                                }
                            }
                        }
                    }
                }

                // Section 3: Collapsed Advanced Section
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: advHeader.implicitHeight + (root.advancedExpanded ? advBody.implicitHeight : 0)
                    radius: 12
                    color: Theme.cardBg
                    border.width: 1
                    border.color: Theme.borderSubtle
                    clip: true

                    Behavior on implicitHeight {
                        NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
                    }

                    ColumnLayout {
                        width: parent.width
                        spacing: 0

                        // Clickable Header
                        Item {
                            id: advHeader
                            Layout.fillWidth: true
                            implicitHeight: 46

                            Rectangle {
                                anchors.fill: parent
                                color: advHeaderMouse.containsMouse ? Theme.cardHover : "transparent"
                                Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 14
                                anchors.rightMargin: 14
                                spacing: 8

                                SvgIcon {
                                    sourceName: "chevron-right"
                                    iconSize: 14
                                    color: Theme.textSub
                                    rotation: root.advancedExpanded ? 90 : 0
                                    Behavior on rotation {
                                        NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
                                    }
                                }

                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: "Advanced Tuning"
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                    elide: Text.ElideRight
                                }

                                Text {
                                    text: root.barCount + " bars • " + Math.round(root.backdropOpacity * 100) + "% dim"
                                    color: Theme.textMuted
                                    font.family: Theme.fontMono
                                    font.pixelSize: 11
                                }
                            }

                            MouseArea {
                                id: advHeaderMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.ArrowCursor
                                onClicked: root.advancedExpanded = !root.advancedExpanded
                            }
                        }

                        // Expandable Body
                        ColumnLayout {
                            id: advBody
                            Layout.fillWidth: true
                            opacity: root.advancedExpanded ? 1.0 : 0.0
                            visible: opacity > 0.01
                            spacing: 0

                            Behavior on opacity {
                                NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.leftMargin: 14
                                Layout.rightMargin: 14
                                height: 1
                                color: Theme.borderSubtle
                            }

                            // Backdrop Dim
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.margins: 14
                                spacing: 12

                                Text {
                                    Layout.preferredWidth: 130
                                    text: "Backdrop Dim"
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    elide: Text.ElideRight
                                }

                                UI.Slider {
                                    showValue: false
                                    fillSlider: true
                                    Layout.fillWidth: true
                                    from: 0
                                    to: 85
                                    stepSize: 1
                                    value: Math.round(root.backdropOpacity * 100)
                                    onMoved: function(v) {
                                        if (root.moduleService) root.moduleService.setSetting("backdropOpacity", v / 100.0);
                                    }
                                }

                                Text {
                                    Layout.preferredWidth: 44
                                    horizontalAlignment: Text.AlignRight
                                    text: Math.round(root.backdropOpacity * 100) + "%"
                                    color: Theme.textSub
                                    font.family: Theme.fontMono
                                    font.pixelSize: 11
                                }
                            }

                            // Bar Count
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.leftMargin: 14
                                Layout.rightMargin: 14
                                Layout.bottomMargin: 14
                                spacing: 12

                                Text {
                                    Layout.preferredWidth: 130
                                    text: "Spectrum Bars"
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    elide: Text.ElideRight
                                }

                                UI.Slider {
                                    showValue: false
                                    fillSlider: true
                                    Layout.fillWidth: true
                                    from: 24
                                    to: 96
                                    stepSize: 4
                                    value: root.barCount
                                    onMoved: function(v) {
                                        if (root.moduleService) root.moduleService.setSetting("barCount", v);
                                    }
                                }

                                Text {
                                    Layout.preferredWidth: 44
                                    horizontalAlignment: Text.AlignRight
                                    text: String(root.barCount)
                                    color: Theme.textSub
                                    font.family: Theme.fontMono
                                    font.pixelSize: 11
                                }
                            }

                            // Sensitivity
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.leftMargin: 14
                                Layout.rightMargin: 14
                                Layout.bottomMargin: 14
                                spacing: 12

                                Text {
                                    Layout.preferredWidth: 130
                                    text: "Sensitivity"
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    elide: Text.ElideRight
                                }

                                UI.Slider {
                                    showValue: false
                                    fillSlider: true
                                    Layout.fillWidth: true
                                    from: 40
                                    to: 200
                                    stepSize: 5
                                    value: Math.round(root.sensitivity * 100)
                                    onMoved: function(v) {
                                        if (root.moduleService) root.moduleService.setSetting("sensitivity", v / 100.0);
                                    }
                                }

                                Text {
                                    Layout.preferredWidth: 44
                                    horizontalAlignment: Text.AlignRight
                                    text: root.sensitivity.toFixed(2) + "x"
                                    color: Theme.textSub
                                    font.family: Theme.fontMono
                                    font.pixelSize: 11
                                }
                            }

                            // Logo Size
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.leftMargin: 14
                                Layout.rightMargin: 14
                                Layout.bottomMargin: 14
                                spacing: 12

                                Text {
                                    Layout.preferredWidth: 130
                                    text: "Logo Size"
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    elide: Text.ElideRight
                                }

                                UI.Slider {
                                    showValue: false
                                    fillSlider: true
                                    Layout.fillWidth: true
                                    from: 70
                                    to: 130
                                    stepSize: 5
                                    value: Math.round(root.logoScale * 100)
                                    onMoved: function(v) {
                                        if (root.moduleService) root.moduleService.setSetting("logoScale", v / 100.0);
                                    }
                                }

                                Text {
                                    Layout.preferredWidth: 44
                                    horizontalAlignment: Text.AlignRight
                                    text: Math.round(root.logoScale * 100) + "%"
                                    color: Theme.textSub
                                    font.family: Theme.fontMono
                                    font.pixelSize: 11
                                }
                            }

                            // Peak Rounds
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.leftMargin: 14
                                Layout.rightMargin: 14
                                Layout.bottomMargin: 14
                                spacing: 12

                                Text {
                                    Layout.preferredWidth: 130
                                    text: "Peak Rounds"
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    elide: Text.ElideRight
                                }

                                UI.Slider {
                                    showValue: false
                                    fillSlider: true
                                    Layout.fillWidth: true
                                    from: 1
                                    to: 8
                                    stepSize: 1
                                    value: root.rounds
                                    onMoved: function(v) {
                                        if (root.moduleService) root.moduleService.setSetting("rounds", v);
                                    }
                                }

                                Text {
                                    Layout.preferredWidth: 44
                                    horizontalAlignment: Text.AlignRight
                                    text: String(root.rounds)
                                    color: Theme.textSub
                                    font.family: Theme.fontMono
                                    font.pixelSize: 11
                                }
                            }

                            // Reset row
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.leftMargin: 14
                                Layout.rightMargin: 14
                                Layout.bottomMargin: 14

                                Item { Layout.fillWidth: true }

                                UI.Button {
                                    text: "Reset Defaults"
                                    iconName: "refresh"
                                    onClicked: {
                                        if (root.moduleService) root.moduleService.resetDefaults();
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
