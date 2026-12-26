import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../../../shell"
import "../../../shell/components"
import "../../../shell/components/common"
import "../../../shell/components/ui" as UI

FloatingWindow {
    id: root

    title: "Paithosh Micro-Widget Sandbox"
    implicitWidth: 760
    implicitHeight: 540
    minimumSize: Qt.size(620, 440)
    color: Theme.surfaceBg

    property string activeWidget: "animated-text-input"

    // 1. AnimatedTextInput demo state
    property string demoTypingTarget: ""
    property int demoTypingPos: 0
    Timer {
        id: typingTimer
        interval: 65
        repeat: true
        onTriggered: {
            if (root.demoTypingPos < root.demoTypingTarget.length) {
                sandboxInput.text += root.demoTypingTarget.charAt(root.demoTypingPos);
                root.demoTypingPos += 1;
            } else {
                stop();
            }
        }
    }

    // 2. Button synthetic press state
    property bool synthPressBtn: false

    // 4. Sparkline datasets
    property var sparkSets: ({
        idle: [18, 22, 20, 25, 24, 21, 26, 23, 25, 22, 24, 20],
        spike: [12, 16, 14, 78, 92, 65, 38, 84, 96, 44, 28, 22],
        wave: [20, 42, 68, 88, 72, 46, 22, 38, 66, 90, 74, 48],
        flat: [48, 50, 49, 51, 50, 49, 50, 51, 50, 49, 50, 50]
    })
    property string activeSparkKey: "spike"

    // 5. IslandSlot & LiquidSplitSlot state
    property bool demoSlotOpen: false
    property bool demoSplitOpen: false
    property bool demoSlotWide: false

    // 6. AdaptiveClipRect & ThemeGradientFill state
    property int demoRadius: 26
    property real demoAngle: 135

    // 7. Hoisted Modal + 4-beat Validation Shake + Controls
    property bool demoModalOpen: false
    property bool demoHoverOpen: false
    property string demoModalError: ""
    property bool demoSwitchOn: false
    property real demoSliderVal: 0.62
    property int demoSelectedPreset: 0

    SequentialAnimation {
        id: shakeAnim
        NumberAnimation { target: modalCard; property: "anchors.horizontalCenterOffset"; to: -8; duration: 45; easing.type: Easing.OutCubic }
        NumberAnimation { target: modalCard; property: "anchors.horizontalCenterOffset"; to: 8; duration: 45; easing.type: Easing.OutCubic }
        NumberAnimation { target: modalCard; property: "anchors.horizontalCenterOffset"; to: -6; duration: 45; easing.type: Easing.OutCubic }
        NumberAnimation { target: modalCard; property: "anchors.horizontalCenterOffset"; to: 0; duration: 45; easing.type: Easing.OutCubic }
    }

    function _openCornerMenu(corner) {
        const items = [
            { text: "Inspect Animation", iconName: "eye", shortcut: "Ctrl+I", action: function() {} },
            { text: "Copy Geometry", iconName: "copy", shortcut: "Ctrl+C", checked: true, action: function() {} },
            { separator: true },
            { text: "Reset Component", iconName: "refresh", action: function() {} },
            { text: "Force Fault State", iconName: "alert-triangle", danger: true, action: function() {} }
        ];
        if (corner === "top-left") sandboxCtxMenu.openAt(24, 68, items, {});
        else if (corner === "top-right") sandboxCtxMenu.openAt(stageArea.width - 24, 68, items, {});
        else if (corner === "bottom-left") sandboxCtxMenu.openAt(24, stageArea.height - 24, items, {});
        else sandboxCtxMenu.openAt(stageArea.width - 24, stageArea.height - 24, items, {});
    }

    IpcHandler {
        target: "sandbox"

        function selectWidget(id: string): void {
            typingTimer.stop();
            sandboxCtxMenu.close();
            root.demoModalOpen = false;
            root.demoHoverOpen = false;
            root.activeWidget = id || "animated-text-input";
        }

        function triggerAction(action: string, arg: string): void {
            if (action === "type") {
                typingTimer.stop();
                sandboxInput.text = "";
                root.demoTypingTarget = arg || "Paithosh Liquid Island";
                root.demoTypingPos = 0;
                typingTimer.start();
            } else if (action === "clear-input") {
                typingTimer.stop();
                sandboxInput.text = "";
            } else if (action === "type-to-search") {
                typingTimer.stop();
                sandboxInput.text = "";
                stageArea.forceActiveFocus();
                sandboxInput.handleTypeToSearch({ accepted: false, modifiers: 0, text: arg || "s" });
            } else if (action === "press-buttons") {
                root.synthPressBtn = (arg === "true");
            } else if (action === "context-corner") {
                root._openCornerMenu(arg || "top-left");
            } else if (action === "context-close") {
                sandboxCtxMenu.close();
            } else if (action === "spark-preset") {
                root.activeSparkKey = arg || "spike";
                sparkWidget.points = root.sparkSets[root.activeSparkKey] || root.sparkSets.spike;
                sparkWidget.animateDraw();
            } else if (action === "slot-open") {
                root.demoSlotOpen = (arg === "true");
            } else if (action === "slot-wide") {
                root.demoSlotWide = (arg === "true");
            } else if (action === "split-open") {
                root.demoSplitOpen = (arg === "true");
            } else if (action === "clip-radius") {
                root.demoRadius = Math.max(4, parseInt(arg, 10) || 26);
            } else if (action === "grad-angle") {
                root.demoAngle = parseFloat(arg) || 0;
            } else if (action === "modal-open") {
                root.demoModalError = "";
                root.demoModalOpen = (arg === "true");
            } else if (action === "modal-shake") {
                root.demoModalError = "Validation failed: invalid sandbox token";
                sandboxModal.shake();
            } else if (action === "switch-toggle") {
                root.demoSwitchOn = (arg === "true");
            } else if (action === "slider-set") {
                root.demoSliderVal = Math.max(0.0, Math.min(1.0, parseFloat(arg) || 0.5));
            } else if (action === "preset-select") {
                root.demoSelectedPreset = parseInt(arg, 10) || 0;
            } else if (action === "hover-open") {
                root.demoHoverOpen = (arg === "true");
            }
        }
    }

    Item {
        id: stageArea
        anchors.fill: parent

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 18
            spacing: 14

            // Header bar
            Rectangle {
                Layout.fillWidth: true
                height: 44
                radius: 12
                color: Theme.pillBg
                border.width: 1
                border.color: Theme.borderSubtle

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    spacing: 10

                    SvgIcon { sourceName: "flask"; iconSize: 16; color: Theme.text }
                    Text {
                        text: "Micro-Widget Sandbox"
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                    }
                    Text {
                        text: "• " + root.activeWidget
                        color: Theme.textMuted
                        font.family: Theme.fontMono
                        font.pixelSize: 11
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        elide: Text.ElideRight
                    }
                }
            }

            // Active Stage Canvas
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 16
                color: Theme.surfaceRaised
                border.width: 1
                border.color: Theme.borderSubtle
                clip: true

                // 1. AnimatedTextInput
                ColumnLayout {
                    anchors.centerIn: parent
                    width: 440
                    spacing: 12
                    visible: root.activeWidget === "animated-text-input"

                    Text {
                        text: "AnimatedTextInput (180ms char fade • 85ms caret • AlignVCenter)"
                        color: Theme.textSub
                        font.family: Theme.fontMono
                        font.pixelSize: 11
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        height: 44
                        radius: 12
                        color: Theme.pillBg
                        border.width: 1
                        border.color: sandboxInput.activeFocus ? Theme.accent : Theme.borderSubtle

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 8

                            SvgIcon { sourceName: "search"; iconSize: 15; color: Theme.textSub }

                            AnimatedTextInput {
                                id: sandboxInput
                                typeToSearch: true
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.minimumWidth: 0
                                textColor: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: 13
                                clip: true

                                Text {
                                    anchors.fill: parent
                                    verticalAlignment: Text.AlignVCenter
                                    text: "Type or trigger synthetic burst..."
                                    color: Theme.textMuted
                                    font: sandboxInput.font
                                    visible: sandboxInput.text.length === 0
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                }

                // 2. UI.Button
                GridLayout {
                    anchors.centerIn: parent
                    columns: 3
                    columnSpacing: 12
                    rowSpacing: 12
                    visible: root.activeWidget === "pill-button"

                    UI.Button { text: "Default Pill"; iconName: "layers"; scale: root.synthPressBtn ? 0.94 : 1.0 }
                    UI.Button { text: "Subtle Pill"; variant: "subtle"; iconName: "eye"; scale: root.synthPressBtn ? 0.94 : 1.0 }
                    UI.Button { text: "Active Accent"; variant: "primary"; iconName: "check"; scale: root.synthPressBtn ? 0.94 : 1.0 }
                    UI.Button { text: "Danger Ghost"; danger: true; iconName: "alert-triangle"; scale: root.synthPressBtn ? 0.94 : 1.0 }
                    UI.Button { text: "Danger Solid"; danger: true; active: true; iconName: "close"; scale: root.synthPressBtn ? 0.94 : 1.0 }
                    UI.Button { text: "Disabled"; enabled: false; iconName: "lock" }
                }

                // 2b. UI.ContextHover showcase
                ColumnLayout {
                    anchors.centerIn: parent
                    width: Math.min(parent.width - 48, 460)
                    spacing: 14
                    visible: root.activeWidget === "context-hover"

                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: 14

                        UI.Button {
                            text: "Approach Rate 9.1"
                            iconName: "info"
                            UI.ContextHover {
                                forceOpen: root.demoHoverOpen
                                title: "Approach Rate"
                                description: "Affects how early objects appear on screen relative to their hit time."
                                placement: "bottom"
                                details: [
                                    { label: "Approach time", value: "584 ms" }
                                ]
                            }
                        }

                        UI.Button {
                            text: "Hover Image Card"
                            variant: "subtle"
                            iconName: "eye"
                            UI.ContextHover {
                                title: "Preview Media"
                                description: "Supports static images, animated GIFs, and muted looping videos."
                                placement: "top"
                                details: [
                                    { label: "Mode", value: "Lazy-loaded" }
                                ]
                            }
                        }
                    }

                    UI.SettingGroup {
                        Layout.fillWidth: true
                        UI.SettingRow {
                            iconName: "sliders"
                            title: "Setting Row Hover Target"
                            subtitle: "Hover anywhere on this row — not just the Action button."
                            showDivider: false
                            UI.Button { text: "Action" }
                            UI.ContextHover {
                                title: "Full SettingRow Target"
                                description: "Auto-reparents out of ctrlSlot to cover the entire SettingRow."
                                placement: "bottom"
                            }
                        }
                    }
                }

                // 3. ContextMenu 4-corner showcase
                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 10
                    visible: root.activeWidget === "context-menu"

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "ContextMenu Smart Edge Clamping & Flip (4 Corners)"
                        color: Theme.textSub
                        font.family: Theme.fontSans
                        font.pixelSize: 13
                    }

                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: 8
                        UI.Button { text: "Top-Left"; onClicked: root._openCornerMenu("top-left") }
                        UI.Button { text: "Top-Right"; onClicked: root._openCornerMenu("top-right") }
                        UI.Button { text: "Bottom-Left"; onClicked: root._openCornerMenu("bottom-left") }
                        UI.Button { text: "Bottom-Right"; onClicked: root._openCornerMenu("bottom-right") }
                    }
                }

                // 4. Sparkline
                ColumnLayout {
                    anchors.centerIn: parent
                    width: 480
                    spacing: 12
                    visible: root.activeWidget === "sparkline"

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            text: "Sparkline Draw Sweep (650ms OutCubic) • " + root.activeSparkKey
                            color: Theme.textSub
                            font.family: Theme.fontMono
                            font.pixelSize: 11
                            Layout.fillWidth: true
                        }
                        UI.Button { text: "Replay"; iconName: "refresh"; onClicked: sparkWidget.animateDraw() }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        height: 110
                        radius: 14
                        color: Theme.pillBg
                        border.width: 1
                        border.color: Theme.borderSubtle

                        Sparkline {
                            id: sparkWidget
                            anchors.fill: parent
                            anchors.margins: 14
                            points: root.sparkSets.spike
                            secondaryPoints: root.sparkSets.wave
                            lineColor: Theme.ok
                            secondaryLineColor: Theme.info
                        }
                    }
                }

                // 5. IslandSlot & LiquidSplitSlot isolated
                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 18
                    visible: root.activeWidget === "island-slots"

                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: 0

                        Rectangle {
                            height: Theme.islandHeight
                            width: Math.max(220, Math.ceil(slotWrap.implicitWidth + 44))
                            radius: Theme.islandRadius
                            color: Theme.pillBg
                            border.width: 1
                            border.color: Theme.borderSubtle

                            Behavior on width {
                                NumberAnimation { duration: Theme.springMs; easing.type: Theme.motionEasing; easing.overshoot: 0.9 }
                            }

                            Row {
                                anchors.centerIn: parent
                                spacing: 10
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "Nucleus"
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 14
                                    font.weight: Font.Bold
                                }
                                IslandSlot {
                                    id: slotWrap
                                    open: root.demoSlotOpen
                                    Row {
                                        spacing: 6
                                        SvgIcon { anchors.verticalCenter: parent.verticalCenter; sourceName: "bolt"; iconSize: 15; color: Theme.ok }
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: root.demoSlotWide ? "Extended Slot Content • 65W PD" : "Slot Ready"
                                            color: Theme.text
                                            font.family: Theme.fontMono
                                            font.pixelSize: 12
                                        }
                                    }
                                }
                            }
                        }

                        LiquidSplitSlot {
                            open: root.demoSplitOpen
                            side: "right"
                            targetWidth: 164
                            Row {
                                anchors.centerIn: parent
                                spacing: 6
                                SvgIcon { anchors.verticalCenter: parent.verticalCenter; sourceName: "music"; iconSize: 15; color: Theme.accent }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "Split Pill"
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                }
                            }
                        }
                    }
                }

                // 6. AdaptiveClipRect & ThemeGradientFill
                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 12
                    visible: root.activeWidget === "clip-gradient"

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "AdaptiveClipRect (r=" + root.demoRadius + ") • ThemeGradientFill (" + Math.round(root.demoAngle) + "°)"
                        color: Theme.textSub
                        font.family: Theme.fontMono
                        font.pixelSize: 11
                    }

                    AdaptiveClipRect {
                        Layout.alignment: Qt.AlignHCenter
                        width: 340
                        height: 170
                        radius: root.demoRadius
                        color: Theme.pillBg
                        border.width: 1
                        border.color: Theme.borderSubtle

                        Behavior on radius {
                            NumberAnimation { duration: Theme.springMs; easing.type: Theme.motionEasing }
                        }

                        ThemeGradientFill {
                            anchors.fill: parent
                            enabled: true
                            color1: Theme.pillBg
                            color2: Theme.accent
                            angle: root.demoAngle
                            cornerRadius: root.demoRadius
                        }

                        Text {
                            anchors.centerIn: parent
                            text: "Concentric Shader Clip"
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 15
                            font.weight: Font.Bold
                        }
                    }
                }

                // 7. Hoisted Modal + Shake + Controls
                ColumnLayout {
                    anchors.centerIn: parent
                    width: 460
                    spacing: 14
                    visible: root.activeWidget === "modal-shake-controls"

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        Repeater {
                            model: ["Compact", "Balanced", "Spacious"]
                            delegate: Rectangle {
                                required property int index
                                required property string modelData
                                Layout.fillWidth: true
                                height: 64
                                radius: 11
                                color: root.demoSelectedPreset === index ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.15) : Theme.cardBg
                                border.width: root.demoSelectedPreset === index ? 2 : 1
                                border.color: root.demoSelectedPreset === index ? Theme.accent : Theme.borderSubtle
                                Behavior on color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                Text {
                                    anchors.centerIn: parent
                                    text: modelData
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 14

                        UI.Toggle {
                            checked: root.demoSwitchOn
                            onToggled: (nextVal) => root.demoSwitchOn = nextVal
                        }

                        UI.Slider {
                            Layout.fillWidth: true
                            fillSlider: true
                            from: 0
                            to: 100
                            value: Math.round(root.demoSliderVal * 100)
                            unit: "%"
                            onMoved: (newVal) => root.demoSliderVal = newVal / 100.0
                        }
                    }
                }
            }
        }

        // Hoisted In-App Modal + 4-Beat Validation Shake (UI.Modal, z: 85)
        UI.Modal {
            id: sandboxModal
            z: 85
            open: root.demoModalOpen
            cardWidth: 380
            title: "Validation Shake Modal"
            subtitle: root.demoModalError === "" ? "Ready for validation test." : ""
            errorText: root.demoModalError
            cancelText: "Close"
            confirmText: "Trigger Error"
            confirmDanger: true
            onClosed: root.demoModalOpen = false
            onConfirmed: {
                root.demoModalError = "Invalid input";
                sandboxModal.shake();
            }
        }

        // Hoisted ContextMenu (z: 90)
        ContextMenu {
            id: sandboxCtxMenu
        }
    }
}
