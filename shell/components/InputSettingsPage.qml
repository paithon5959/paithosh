import QtQuick
import QtQuick.Layouts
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
    readonly property string activeTab: InputService.activeTab
    property bool tabletTabLoaded: InputService.activeTab === "tablet"

    // Keyboard layout preview & press-delay tester state
    property bool previewShiftHeld: false
    property string pressedKeyLabel: ""
    property double keyHoldStartMs: 0
    property int measuredDelayMs: 0
    property double lastRepeatMs: 0
    property int measuredRateHz: 0
    property string layoutFilterQuery: ""

    // Mouse speed preview state (14-dot trail ring buffer)
    property var mouseTrail: []
    property real lastMouseX: -1
    property real lastMouseY: -1
    property double lastMouseTs: 0
    property int currentSpeedPx: 0
    property int peakSpeedPx: 0
    property int targetHits: 0

    signal unsavedLeaveRequested(string target, string kind)

    Component.onCompleted: {
        InputService.ensureLoaded();
    }

    onVisibleChanged: {
        if (visible) {
            InputService.ensureLoaded();
        }
    }

    onActiveTabChanged: {
        if (activeTab === "tablet" && !tabletTabLoaded) {
            tabletTabLoaded = true;
        }
    }

    function selectTab(nextTab) {
        if (nextTab === activeTab) return;
        if (activeTab === "tablet" && TabletService.hasDraftChanges) {
            unsavedLeaveRequested(nextTab, "tab");
            return;
        }
        forceSetTab(nextTab);
    }

    function forceSetTab(nextTab) {
        if (nextTab === "tablet" && !tabletTabLoaded) {
            tabletTabLoaded = true;
        }
        InputService.activeTab = nextTab;
    }

    function _openSelectMenu(anchorItem, items, minW, maxH) {
        if (!root.selectMenu || !root.menuRoot) return;
        const mw = Math.max(minW || 196, anchorItem.width);
        const pt = anchorItem.mapToItem(root.menuRoot, anchorItem.width - mw, anchorItem.height + 4);
        root.selectMenu.menuWidth = mw;
        root.selectMenu.openAt(pt.x, pt.y, items, {
            anchorHeight: anchorItem.height,
            gap: 4,
            maxHeight: maxH || 280,
            alignRight: true
        });
    }

    // ---------- Local Paithosh-Standard Primitives (matching SettingsView tokens/radii) ----------
    component SectionHdr: Text {
        color: Theme.textMuted
        font.family: Theme.fontSans
        font.pixelSize: 11
        font.weight: Font.DemiBold
        Layout.fillWidth: true
        Layout.topMargin: 2
        elide: Text.ElideRight
    }

    component GroupCard: Rectangle {
        id: grp
        default property alias content: grpCol.data
        Layout.fillWidth: true
        implicitHeight: grpCol.implicitHeight
        radius: 12
        color: Theme.cardBg
        border.width: 1
        border.color: Theme.borderSubtle
        clip: true
        ColumnLayout {
            id: grpCol
            width: parent.width
            spacing: 0
        }
    }

    component RowEntry: Item {
        id: re
        property string iconName: ""
        property string title: ""
        property string subtitle: ""
        property bool showDivider: true
        default property alias controlContent: reRight.data

        Layout.fillWidth: true
        implicitHeight: Math.max(54, reRow.implicitHeight + 18)
        clip: true

        Rectangle {
            visible: re.showDivider
            anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
            height: 1; color: Theme.borderSubtle
        }

        RowLayout {
            id: reRow
            anchors.fill: parent
            anchors.leftMargin: 14; anchors.rightMargin: 14
            anchors.topMargin: 9; anchors.bottomMargin: 9
            spacing: 12

            Rectangle {
                visible: re.iconName !== ""
                width: 30; height: 30; radius: 8
                color: Theme.surfaceRaised
                border.width: 1; border.color: Theme.borderSubtle
                SvgIcon { anchors.centerIn: parent; sourceName: re.iconName; iconSize: 15; color: Theme.textSub }
            }

            ColumnLayout {
                Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 2
                Text {
                    Layout.fillWidth: true
                    text: re.title
                    color: Theme.text
                    font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.Medium
                    elide: Text.ElideRight
                }
                Text {
                    visible: re.subtitle !== ""
                    Layout.fillWidth: true
                    text: re.subtitle
                    color: Theme.textMuted
                    font.family: Theme.fontSans; font.pixelSize: 11
                    wrapMode: Text.WordWrap
                }
            }

            RowLayout {
                id: reRight
                spacing: 8
                Layout.alignment: Qt.AlignVCenter
            }
        }
    }

    component PresetTile: Rectangle {
        id: pt
        property string title: ""
        property string meta: ""
        property string iconName: ""
        property bool active: false
        signal clicked()

        Layout.fillWidth: true
        implicitHeight: 72
        radius: 11
        clip: true
        color: active ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
            : (ptMouse.containsMouse ? Theme.cardHover : Theme.cardBg)
        border.width: active ? 1.5 : 1
        border.color: active ? Theme.accent : (ptMouse.containsMouse ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.24) : Theme.borderSubtle)
        scale: ptMouse.pressed ? 0.96 : 1.0
        Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
        Behavior on border.color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

        ColumnLayout {
            anchors.fill: parent; anchors.margins: 11; spacing: 4
            RowLayout {
                Layout.fillWidth: true; spacing: 6
                SvgIcon {
                    visible: pt.iconName !== ""
                    sourceName: pt.iconName; iconSize: 14
                    color: pt.active ? Theme.accent : Theme.textSub
                }
                Text {
                    Layout.fillWidth: true; Layout.minimumWidth: 0
                    text: pt.title
                    color: pt.active ? Theme.text : Theme.text
                    font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
            }
            Text {
                Layout.fillWidth: true; Layout.minimumWidth: 0
                text: pt.meta
                color: pt.active ? Theme.accent : Theme.textMuted
                font.family: Theme.fontMono; font.pixelSize: 10
                elide: Text.ElideRight
            }
        }

        MouseArea {
            id: ptMouse
            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: pt.clicked()
        }
    }

    component ToggleSwitch: Rectangle {
        id: ts
        property bool checked: false
        signal toggled(bool val)
        implicitWidth: 38; implicitHeight: 22
        width: 38; height: 22; radius: 11; clip: true
        color: checked ? Theme.accent : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, tsMouse.containsMouse ? 0.24 : 0.16)
        border.width: 1; border.color: checked ? Theme.accent : (tsMouse.containsMouse ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.28) : Theme.borderSubtle)
        scale: tsMouse.pressed ? 0.93 : 1.0
        Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
        Behavior on border.color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }

        Rectangle {
            width: 16; height: 16; radius: 8
            y: 2
            x: ts.checked ? (parent.width - width - 3) : 3
            color: ts.checked ? Theme.accentFg : Theme.text
            Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: 1.1 } }
        }
        MouseArea {
            id: tsMouse
            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: ts.toggled(!ts.checked)
        }
    }

    component ValueSlider: RowLayout {
        id: vs
        property real from: 0
        property real to: 100
        property real stepSize: 1
        property real value: 0
        property string unit: ""
        property int decimals: 0
        signal moved(real newVal)

        spacing: 10
        Layout.preferredWidth: 215

        Item {
            id: trackWrap
            Layout.fillWidth: true
            height: 24
            readonly property real ratio: to > from ? Math.max(0, Math.min(1, (vs.value - vs.from) / (vs.to - vs.from))) : 0

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width; height: 6; radius: 3; clip: true
                color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.14)
                Rectangle {
                    width: parent.width * trackWrap.ratio
                    height: parent.height; radius: 3
                    color: Theme.accent
                }
            }

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                x: Math.max(0, Math.min(trackWrap.width - width, trackWrap.ratio * (trackWrap.width - width)))
                width: 14; height: 14; radius: 7
                color: Theme.text
                border.width: 2; border.color: Theme.accent
                scale: vsMouse.pressed ? 1.14 : (vsMouse.containsMouse ? 1.06 : 1.0)
                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
            }

            MouseArea {
                id: vsMouse
                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                function updateFromX(mx) {
                    const pad = 7;
                    const span = Math.max(1, width - pad * 2);
                    const r = Math.max(0, Math.min(1, (mx - pad) / span));
                    const raw = vs.from + r * (vs.to - vs.from);
                    const stepped = vs.stepSize > 0 ? (Math.round(raw / vs.stepSize) * vs.stepSize) : raw;
                    const clamped = Math.max(vs.from, Math.min(vs.to, stepped));
                    vs.moved(Number(clamped.toFixed(vs.decimals)));
                }
                onPressed: (m) => updateFromX(m.x)
                onPositionChanged: (m) => { if (pressed) updateFromX(m.x); }
            }
        }

        Text {
            Layout.preferredWidth: 64
            horizontalAlignment: Text.AlignRight
            text: (vs.decimals > 0 ? vs.value.toFixed(vs.decimals) : Math.round(vs.value)) + (vs.unit ? (" " + vs.unit) : "")
            color: Theme.textSub
            font.family: Theme.fontMono; font.pixelSize: 11
            elide: Text.ElideRight
        }
    }

    component SelectChip: Rectangle {
        id: sc
        property string currentText: ""
        signal clicked()
        implicitHeight: 30
        height: 30; radius: 8; clip: true
        implicitWidth: Math.max(120, scRow.implicitWidth + 18)
        color: Theme.surfaceRaised
        border.width: 1
        border.color: scMouse.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42) : Theme.borderSubtle
        scale: scMouse.pressed ? 0.96 : 1.0
        Behavior on border.color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: Theme.cardHover
            opacity: scMouse.containsMouse ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
        }

        RowLayout {
            id: scRow
            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 8; spacing: 6
            Text {
                Layout.fillWidth: true; Layout.minimumWidth: 0
                text: sc.currentText
                color: Theme.text
                font.family: Theme.fontSans; font.pixelSize: 12
                elide: Text.ElideRight
            }
            SvgIcon { sourceName: "chevron-right"; iconSize: 12; color: Theme.textMuted; rotation: 90 }
        }
        MouseArea {
            id: scMouse
            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: sc.clicked()
        }
    }

    component AdvancedCard: Rectangle {
        id: ac
        property string title: "Advanced Settings"
        property bool expanded: false
        default property alias content: acCol.data
        Layout.fillWidth: true
        implicitHeight: acHdr.height + (expanded ? acBodyWrap.implicitHeight : 0)
        radius: 12
        color: Theme.cardBg
        border.width: 1; border.color: Theme.borderSubtle
        clip: true
        Behavior on implicitHeight { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }

        Item {
            id: acHdr
            width: parent.width; height: 46
            Rectangle {
                anchors.fill: parent
                color: Theme.cardHover
                opacity: acMouse.containsMouse ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
            }
            RowLayout {
                anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 14; spacing: 8
                SvgIcon {
                    sourceName: "chevron-right"; iconSize: 13; color: Theme.textSub
                    rotation: ac.expanded ? 90 : 0
                    Behavior on rotation { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                }
                Text {
                    Layout.fillWidth: true; Layout.minimumWidth: 0
                    text: ac.title; color: Theme.text
                    font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.Medium
                    elide: Text.ElideRight
                }
                Text {
                    text: ac.expanded ? "Hide" : "Show"
                    color: Theme.textMuted; font.family: Theme.fontSans; font.pixelSize: 11
                }
            }
            MouseArea {
                id: acMouse
                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: ac.expanded = !ac.expanded
            }
        }

        Item {
            id: acBodyWrap
            anchors.top: acHdr.bottom; anchors.left: parent.left; anchors.right: parent.right
            implicitHeight: acCol.implicitHeight
            opacity: ac.expanded ? 1.0 : 0.0
            clip: true
            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            ColumnLayout {
                id: acCol
                width: parent.width
                spacing: 0
            }
        }
    }

    // ---------- Top Segmented Sub-Tab Bar (Keyboard | Mouse | Tablet) ----------
    Rectangle {
        id: tabTrack
        Layout.fillWidth: true
        implicitHeight: 36
        height: 36
        radius: 9
        color: Theme.cardBg
        border.width: 1
        border.color: Theme.borderSubtle
        clip: true

        readonly property int activeIndex: root.activeTab === "mouse" ? 1 : (root.activeTab === "tablet" ? 2 : 0)
        readonly property real cellW: (width - 4) / 3

        Rectangle {
            y: 2
            x: 2 + tabTrack.activeIndex * tabTrack.cellW
            width: tabTrack.cellW
            height: parent.height - 4
            radius: 7
            color: Theme.surfaceRaised
            border.width: 1
            border.color: Theme.borderSubtle
            Behavior on x { NumberAnimation { duration: Theme.springMs; easing.type: Easing.OutBack; easing.overshoot: 0.75 } }
        }

        RowLayout {
            anchors.fill: parent
            anchors.margins: 2
            spacing: 0

            Repeater {
                model: [
                    { id: "keyboard", label: "Keyboard", icon: "keyboard", tag: "" },
                    { id: "mouse", label: "Mouse", icon: "pointer", tag: "" },
                    { id: "tablet", label: "Tablet", icon: "tablet", tag: "osu!" }
                ]
                delegate: Item {
                    required property var modelData
                    readonly property bool isSel: root.activeTab === modelData.id
                    Layout.fillWidth: true; Layout.fillHeight: true
                    scale: tabMouse.pressed ? 0.96 : 1.0
                    Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack } }

                    RowLayout {
                        anchors.centerIn: parent
                        spacing: 6
                        SvgIcon {
                            sourceName: modelData.icon; iconSize: 14
                            color: isSel ? Theme.text : (tabMouse.containsMouse ? Theme.textSub : Theme.textMuted)
                            Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        }
                        Text {
                            text: modelData.label
                            color: isSel || tabMouse.containsMouse ? Theme.text : Theme.textSub
                            font.family: Theme.fontSans; font.pixelSize: 12; font.weight: isSel ? Font.DemiBold : Font.Normal
                            Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        }
                        Rectangle {
                            visible: modelData.tag !== ""
                            radius: 5
                            implicitWidth: tagLbl.implicitWidth + 8; implicitHeight: 16
                            color: isSel ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.16) : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.08)
                            border.width: 1
                            border.color: isSel ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.35) : Theme.borderSubtle
                            Text {
                                id: tagLbl; anchors.centerIn: parent
                                text: modelData.tag
                                color: isSel ? Theme.accent : Theme.textMuted
                                font.family: Theme.fontMono; font.pixelSize: 9; font.weight: Font.DemiBold
                            }
                        }
                    }

                    MouseArea {
                        id: tabMouse
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: root.selectTab(modelData.id)
                    }
                }
            }
        }
    }

    // ==================== TAB 1: KEYBOARD ====================
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 12
        visible: root.activeTab === "keyboard"
        opacity: visible ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

        // Tier 1: Typing Speed Presets
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            PresetTile {
                title: "Snappy"
                meta: "220 ms • 40/s"
                iconName: "bolt"
                active: InputService.activeKeyboardPreset === "snappy"
                onClicked: InputService.applyKeyboardPreset("snappy")
            }
            PresetTile {
                title: "Balanced"
                meta: "600 ms • 25/s"
                iconName: "keyboard"
                active: InputService.activeKeyboardPreset === "balanced"
                onClicked: InputService.applyKeyboardPreset("balanced")
            }
            PresetTile {
                title: "Relaxed"
                meta: "750 ms • 20/s"
                iconName: "moon"
                active: InputService.activeKeyboardPreset === "relaxed"
                onClicked: InputService.applyKeyboardPreset("relaxed")
            }
            PresetTile {
                title: "Custom"
                meta: InputService.repeatDelay + " ms • " + InputService.repeatRate + "/s"
                iconName: "sliders"
                active: InputService.activeKeyboardPreset === "custom"
                onClicked: kbAdvSection.expanded = true
            }
        }

        // Visual Keyboard Layout Preview + Hold-Key Repeat Delay Tester
        GroupCard {
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 10
                Layout.margins: 14

                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    SvgIcon { sourceName: "keyboard"; iconSize: 15; color: Theme.textSub }
                    Text {
                        Layout.fillWidth: true; Layout.minimumWidth: 0
                        text: InputService.layoutLabelFor(InputService.primaryLayout)
                            + (InputService.primaryVariant !== "" ? (" (" + InputService.primaryVariant + ")") : "")
                        color: Theme.text
                        font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    Rectangle {
                        radius: 5; implicitWidth: codeTxt.implicitWidth + 12; implicitHeight: 22
                        color: Theme.surfaceRaised; border.width: 1; border.color: Theme.borderSubtle
                        Text {
                            id: codeTxt; anchors.centerIn: parent
                            text: InputService.kbLayout + (InputService.kbVariant !== "" ? (" • " + InputService.kbVariant) : "")
                            color: Theme.textSub; font.family: Theme.fontMono; font.pixelSize: 10
                        }
                    }
                    UI.Button {
                        text: root.previewShiftHeld ? "Shift: On" : "Shift"
                        active: root.previewShiftHeld
                        variant: root.previewShiftHeld ? "primary" : "subtle"
                        fixedHeight: 24
                        radius: 7
                        onClicked: root.previewShiftHeld = !root.previewShiftHeld
                    }
                }

                // 4-Row Keycap Visual Preview
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    Repeater {
                        model: InputService.keymapRows
                        delegate: RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: 4

                            Repeater {
                                model: modelData
                                delegate: Rectangle {
                                    required property var modelData
                                    readonly property string shownLbl: root.previewShiftHeld ? modelData.shift : modelData.base
                                    readonly property bool isKeyHit: root.pressedKeyLabel !== ""
                                        && !modelData.modifier
                                        && (root.pressedKeyLabel === modelData.base.toLowerCase() || root.pressedKeyLabel === modelData.shift.toLowerCase())

                                    Layout.fillWidth: true
                                    Layout.preferredWidth: modelData.w * 28
                                    height: 30
                                    radius: 5
                                    clip: true
                                    color: isKeyHit
                                        ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.24)
                                        : (modelData.modifier ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.05) : Theme.surfaceRaised)
                                    border.width: 1
                                    border.color: isKeyHit ? Theme.accent : Theme.borderSubtle
                                    scale: isKeyHit ? 0.93 : 1.0
                                    Behavior on color { ColorAnimation { duration: 100; easing.type: Easing.OutCubic } }
                                    Behavior on border.color { ColorAnimation { duration: 100; easing.type: Easing.OutCubic } }
                                    Behavior on scale { NumberAnimation { duration: 100; easing.type: Easing.OutBack } }

                                    Text {
                                        anchors.centerIn: parent
                                        width: parent.width - 4
                                        horizontalAlignment: Text.AlignHCenter
                                        text: shownLbl
                                        color: isKeyHit ? Theme.accent : (modelData.modifier ? Theme.textMuted : Theme.text)
                                        font.family: Theme.fontMono
                                        font.pixelSize: modelData.modifier ? 9 : 11
                                        font.weight: isKeyHit ? Font.Bold : Font.Medium
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                        }
                    }
                }

                // Live Press Delay & Key Repeat Test Box
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 38
                    height: 38
                    radius: 9
                    clip: true
                    color: Theme.surfaceRaised
                    border.width: 1
                    border.color: kbTestInput.activeFocus ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.50) : Theme.borderSubtle
                    Behavior on border.color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }

                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 8; spacing: 8
                        AnimatedTextInput {
                            id: kbTestInput
                            Layout.fillWidth: true; Layout.minimumWidth: 0; Layout.fillHeight: true
                            verticalAlignment: TextInput.AlignVCenter
                            textColor: Theme.text
                            font.family: Theme.fontMono; font.pixelSize: 12; clip: true
                            Keys.onPressed: (ev) => {
                                if (ev.key === Qt.Key_Shift) root.previewShiftHeld = true;
                                const ch = (ev.text || "").toLowerCase();
                                if (ch !== "") root.pressedKeyLabel = ch;
                                const now = Date.now();
                                if (!ev.isAutoRepeat) {
                                    root.keyHoldStartMs = now;
                                    root.lastRepeatMs = 0;
                                    root.measuredDelayMs = 0;
                                } else {
                                    if (root.measuredDelayMs === 0 && root.keyHoldStartMs > 0) {
                                        root.measuredDelayMs = Math.round(now - root.keyHoldStartMs);
                                    } else if (root.lastRepeatMs > 0 && now > root.lastRepeatMs) {
                                        root.measuredRateHz = Math.max(1, Math.min(120, Math.round(1000 / (now - root.lastRepeatMs))));
                                    }
                                    root.lastRepeatMs = now;
                                }
                            }
                            Keys.onReleased: (ev) => {
                                if (ev.key === Qt.Key_Shift) root.previewShiftHeld = false;
                                if (!ev.isAutoRepeat) {
                                    root.pressedKeyLabel = "";
                                }
                            }
                            Keys.onEscapePressed: (ev) => { focus = false; ev.accepted = true; }
                            Text {
                                anchors.fill: parent; verticalAlignment: Text.AlignVCenter
                                text: "Hold a key (e.g. k) to test press delay & repeat rate..."
                                color: Theme.textMuted; font.family: Theme.fontSans; font.pixelSize: 12
                                visible: kbTestInput.text.length === 0; elide: Text.ElideRight
                            }
                        }

                        Rectangle {
                            visible: root.measuredDelayMs > 0
                            radius: 6; implicitWidth: delayMetricLbl.implicitWidth + 12; implicitHeight: 24
                            color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
                            border.width: 1; border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.35)
                            Text {
                                id: delayMetricLbl; anchors.centerIn: parent
                                text: root.measuredDelayMs + " ms" + (root.measuredRateHz > 0 ? (" • " + root.measuredRateHz + "/s") : "")
                                color: Theme.accent; font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.DemiBold
                            }
                        }

                        UI.Button {
                            visible: kbTestInput.text.length > 0 || root.measuredDelayMs > 0
                            text: "Clear"
                            variant: "subtle"
                            fixedHeight: 24
                            radius: 7
                            onClicked: {
                                kbTestInput.text = "";
                                root.measuredDelayMs = 0;
                                root.measuredRateHz = 0;
                                root.pressedKeyLabel = "";
                            }
                        }
                    }
                }

                // Non-intrusive monochrome IME note when Fcitx5 is active
                Rectangle {
                    visible: InputService.fcitxRunning
                    Layout.fillWidth: true
                    implicitHeight: imeNoteRow.implicitHeight + 14
                    radius: 8; clip: true
                    color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.04)
                    border.width: 1; border.color: Theme.borderSubtle
                    RowLayout {
                        id: imeNoteRow
                        anchors.fill: parent; anchors.margins: 7; spacing: 8
                        SvgIcon { sourceName: "info"; iconSize: 13; color: Theme.textSub }
                        Text {
                            Layout.fillWidth: true; Layout.minimumWidth: 0
                            text: "Active input method manages typing inside apps; keyboard layout changes apply to system XKB keymaps without modifying your IME profile."
                            color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 11
                            wrapMode: Text.WordWrap
                        }
                    }
                }
            }
        }

        // Tier 2: Layout & Repeat Settings
        SectionHdr { text: "Keyboard Configuration" }
        GroupCard {
            RowEntry {
                showDivider: false
                iconName: "globe"
                title: "Keyboard Layout"
                subtitle: "Filter or choose your primary system XKB layout"
                RowLayout {
                    spacing: 6
                    Rectangle {
                        implicitWidth: 112; implicitHeight: 30
                        width: 112; height: 30; radius: 8; clip: true
                        color: Theme.surfaceRaised; border.width: 1; border.color: Theme.borderSubtle
                        AnimatedTextInput {
                            id: layoutSearchBox
                            anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8
                            verticalAlignment: TextInput.AlignVCenter
                            textColor: Theme.text
                            font.family: Theme.fontSans; font.pixelSize: 11; clip: true
                            onLiveTextChanged: root.layoutFilterQuery = liveText
                            Keys.onEscapePressed: (ev) => { focus = false; ev.accepted = true; }
                            Text {
                                anchors.fill: parent; verticalAlignment: Text.AlignVCenter
                                text: "Filter..."; color: Theme.textMuted; font: layoutSearchBox.font
                                visible: layoutSearchBox.composedText.length === 0; elide: Text.ElideRight
                            }
                        }
                    }
                    SelectChip {
                        id: kbLayoutChip
                        currentText: InputService.layoutLabelFor(InputService.primaryLayout)
                        onClicked: {
                            const q = root.layoutFilterQuery.trim().toLowerCase();
                            const items = [];
                            const all = InputService.availableLayouts || [];
                            for (let i = 0; i < all.length; ++i) {
                                const it = all[i];
                                if (q !== "" && it.description.toLowerCase().indexOf(q) === -1 && it.code.toLowerCase().indexOf(q) === -1) continue;
                                items.push({
                                    text: it.description,
                                    shortcut: it.code,
                                    checked: it.code === InputService.primaryLayout,
                                    action: () => InputService.setPrimaryLayout(it.code)
                                });
                            }
                            if (items.length === 0) items.push({ text: "No matching layouts", enabled: false });
                            root._openSelectMenu(kbLayoutChip, items, 240, 300);
                        }
                    }
                }
            }

            RowEntry {
                iconName: "layers"
                title: "Layout Variant"
                subtitle: "Regional variant for the selected keyboard layout"
                SelectChip {
                    id: kbVarChip
                    currentText: {
                        const vars = InputService.variantsForLayout(InputService.primaryLayout);
                        for (let i = 0; i < vars.length; ++i) {
                            if (vars[i].code === InputService.primaryVariant) return vars[i].description;
                        }
                        return InputService.primaryVariant || "Default";
                    }
                    onClicked: {
                        const vars = InputService.variantsForLayout(InputService.primaryLayout);
                        const items = [];
                        for (let i = 0; i < vars.length; ++i) {
                            const v = vars[i];
                            items.push({
                                text: v.description,
                                shortcut: v.code,
                                checked: v.code === InputService.primaryVariant,
                                action: () => InputService.setPrimaryVariant(v.code)
                            });
                        }
                        root._openSelectMenu(kbVarChip, items, 220, 260);
                    }
                }
            }

            RowEntry {
                iconName: "clock"
                title: "Press Delay"
                subtitle: "How long a key must be held before repeating starts"
                ValueSlider {
                    from: 150; to: 1000; stepSize: 25; decimals: 0; unit: "ms"
                    value: InputService.repeatDelay
                    onMoved: (v) => InputService.setRepeatDelay(v)
                }
            }

            RowEntry {
                iconName: "activity"
                title: "Repeat Rate"
                subtitle: "Number of characters emitted per second while held"
                ValueSlider {
                    from: 10; to: 60; stepSize: 5; decimals: 0; unit: "/s"
                    value: InputService.repeatRate
                    onMoved: (v) => InputService.setRepeatRate(v)
                }
            }
        }

        // Tier 3: Advanced XKB Options
        AdvancedCard {
            id: kbAdvSection
            title: "Multi-Layout & Switch Shortcut"
            expanded: false

            RowEntry {
                iconName: "globe"
                title: "Secondary Layout"
                subtitle: "Optional extra layout for quick XKB toggling"
                SelectChip {
                    id: secLayoutChip
                    currentText: InputService.secondaryLayout !== "" ? InputService.layoutLabelFor(InputService.secondaryLayout) : "None"
                    onClicked: {
                        const items = [{ text: "None", checked: InputService.secondaryLayout === "", action: () => InputService.setSecondaryLayout("") }];
                        const all = InputService.availableLayouts || [];
                        for (let i = 0; i < all.length; ++i) {
                            const it = all[i];
                            items.push({
                                text: it.description,
                                shortcut: it.code,
                                checked: it.code === InputService.secondaryLayout,
                                action: () => InputService.setSecondaryLayout(it.code)
                            });
                        }
                        root._openSelectMenu(secLayoutChip, items, 230, 280);
                    }
                }
            }

            RowEntry {
                iconName: "keyboard"
                title: "Layout Switch Hotkey"
                subtitle: "Shortcut to cycle between active XKB layouts"
                SelectChip {
                    id: switchOptChip
                    currentText: {
                        const opts = InputService.switchOptions || [];
                        for (let i = 0; i < opts.length; ++i) {
                            if (opts[i].id === InputService.kbOptions) return opts[i].label;
                        }
                        return InputService.kbOptions || "None";
                    }
                    onClicked: {
                        const opts = InputService.switchOptions || [];
                        const items = [];
                        for (let i = 0; i < opts.length; ++i) {
                            const o = opts[i];
                            items.push({
                                text: o.label,
                                checked: o.id === InputService.kbOptions,
                                action: () => InputService.setKbOptions(o.id)
                            });
                        }
                        root._openSelectMenu(switchOptChip, items, 200, 220);
                    }
                }
            }
        }
    }

    // ==================== TAB 2: MOUSE & TOUCHPAD ====================
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 12
        visible: root.activeTab === "mouse"
        opacity: visible ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

        // Tier 1: Mouse Feel Presets
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            PresetTile {
                title: "Raw Gaming"
                meta: "0.00 • Flat"
                iconName: "pointer"
                active: InputService.activeMousePreset === "raw"
                onClicked: InputService.applyMousePreset("raw")
            }
            PresetTile {
                title: "Balanced"
                meta: "0.00 • Adaptive"
                iconName: "gauge"
                active: InputService.activeMousePreset === "balanced"
                onClicked: InputService.applyMousePreset("balanced")
            }
            PresetTile {
                title: "Precision"
                meta: "-0.35 • Flat"
                iconName: "circle-dot"
                active: InputService.activeMousePreset === "precision"
                onClicked: InputService.applyMousePreset("precision")
            }
            PresetTile {
                title: "Custom"
                meta: InputService.mouseSensitivity.toFixed(2) + " • " + (InputService.accelProfile === "flat" ? "Flat" : "Adaptive")
                iconName: "sliders"
                active: InputService.activeMousePreset === "custom"
                onClicked: mouseAdvSection.expanded = true
            }
        }

        // Interactive Mouse Speed Preview Arena
        GroupCard {
            ColumnLayout {
                Layout.fillWidth: true
                Layout.margins: 14
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    SvgIcon { sourceName: "pointer"; iconSize: 15; color: Theme.textSub }
                    Text {
                        Layout.fillWidth: true; Layout.minimumWidth: 0
                        text: "Mouse Speed Preview"
                        color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    Rectangle {
                        radius: 5; implicitWidth: Math.min(260, speedPillLbl.implicitWidth + 12); Layout.maximumWidth: 260; implicitHeight: 22; clip: true
                        color: Theme.surfaceRaised; border.width: 1; border.color: Theme.borderSubtle
                        Text {
                            id: speedPillLbl; anchors.centerIn: parent
                            width: Math.min(implicitWidth, parent.width - 12)
                            horizontalAlignment: Text.AlignHCenter
                            text: root.currentSpeedPx + " px/s • Peak " + root.peakSpeedPx + " px/s • Hits " + root.targetHits
                            color: Theme.textSub; font.family: Theme.fontMono; font.pixelSize: 10
                            elide: Text.ElideRight
                        }
                    }
                    UI.Button {
                        text: "Reset"
                        variant: "subtle"
                        fixedHeight: 24
                        radius: 7
                        onClicked: { root.peakSpeedPx = 0; root.currentSpeedPx = 0; root.targetHits = 0; root.mouseTrail = []; }
                    }
                }

                Rectangle {
                    id: mousePreviewBox
                    Layout.fillWidth: true
                    implicitHeight: 160
                    height: 160
                    radius: 10
                    clip: true
                    color: Theme.surfaceRaised
                    border.width: 1
                    border.color: previewMouseArea.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42) : Theme.borderSubtle
                    Behavior on border.color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }

                    // Subtle reference grid lines
                    Repeater {
                        model: 3
                        delegate: Rectangle {
                            required property int index
                            x: Math.round(mousePreviewBox.width * (index + 1) / 4)
                            y: 0; width: 1; height: mousePreviewBox.height
                            color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.05)
                        }
                    }

                    Text {
                        anchors.centerIn: parent
                        width: parent.width - 24
                        horizontalAlignment: Text.AlignHCenter
                        text: previewMouseArea.containsMouse
                            ? (InputService.accelProfile === "flat" ? "Raw linear tracking (Flat)" : "Dynamic curve (Adaptive)")
                            : "Move cursor & click targets here to feel speed and acceleration"
                        color: Theme.textMuted
                        font.family: Theme.fontSans; font.pixelSize: 11
                        elide: Text.ElideRight
                        opacity: root.mouseTrail.length > 0 ? 0.35 : 0.85
                        Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                    }

                    // Motion trail ring buffer (fixed 14 pre-allocated dots)
                    Repeater {
                        model: 14
                        delegate: Rectangle {
                            required property int index
                            readonly property var pt: index < root.mouseTrail.length ? root.mouseTrail[index] : null
                            readonly property real frac: (index + 1) / Math.max(1, root.mouseTrail.length)
                            visible: pt !== null
                            x: pt ? (pt.x - width / 2) : 0
                            y: pt ? (pt.y - height / 2) : 0
                            width: 4 + frac * 6
                            height: width
                            radius: width / 2
                            color: Theme.accent
                            opacity: pt ? (frac * 0.72) : 0.0
                        }
                    }

                    // 3 Interactive Flick Target Rings
                    Repeater {
                        model: [
                            { fx: 0.18, fy: 0.35 },
                            { fx: 0.50, fy: 0.72 },
                            { fx: 0.82, fy: 0.35 }
                        ]
                        delegate: Rectangle {
                            id: tgtCircle
                            required property var modelData
                            property bool pulsed: false
                            x: mousePreviewBox.width * modelData.fx - width / 2
                            y: mousePreviewBox.height * modelData.fy - height / 2
                            width: 24; height: 24; radius: 12
                            color: pulsed ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.25) : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.08)
                            border.width: 1.5
                            border.color: pulsed ? Theme.accent : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.28)
                            scale: tgtMouse.pressed ? 0.86 : (pulsed ? 1.15 : 1.0)
                            Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutBack } }
                            Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }

                            Timer {
                                id: tgtPulseTimer; interval: 220; repeat: false
                                onTriggered: tgtCircle.pulsed = false
                            }

                            MouseArea {
                                id: tgtMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    tgtCircle.pulsed = true;
                                    tgtPulseTimer.restart();
                                    root.targetHits += 1;
                                }
                            }
                        }
                    }

                    MouseArea {
                        id: previewMouseArea
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.NoButton
                        onExited: {
                            root.lastMouseX = -1;
                            root.currentSpeedPx = 0;
                        }
                        onPositionChanged: (ev) => {
                            const now = Date.now();
                            if (root.lastMouseX >= 0 && root.lastMouseTs > 0) {
                                const dt = Math.max(0.004, (now - root.lastMouseTs) / 1000.0);
                                const dist = Math.hypot(ev.x - root.lastMouseX, ev.y - root.lastMouseY);
                                const spd = Math.round(dist / dt);
                                root.currentSpeedPx = spd;
                                if (spd > root.peakSpeedPx) root.peakSpeedPx = spd;
                            }
                            root.lastMouseX = ev.x;
                            root.lastMouseY = ev.y;
                            root.lastMouseTs = now;
                            const next = root.mouseTrail.slice();
                            next.push({ x: ev.x, y: ev.y });
                            if (next.length > 14) next.shift();
                            root.mouseTrail = next;
                        }
                    }
                }
            }
        }

        // Tier 2: Mouse & Touchpad Core Settings
        SectionHdr { text: "Pointer & Touchpad" }
        GroupCard {
            RowEntry {
                showDivider: false
                iconName: "pointer"
                title: "Mouse Sensitivity"
                subtitle: "Global pointer speed multiplier (-1.00 slow to +1.00 fast)"
                ValueSlider {
                    from: -1.0; to: 1.0; stepSize: 0.05; decimals: 2
                    value: InputService.mouseSensitivity
                    onMoved: (v) => InputService.setMouseSensitivity(v)
                }
            }

            RowEntry {
                iconName: "gauge"
                title: "Mouse Acceleration"
                subtitle: "Choose Flat for raw 1:1 gaming or Adaptive for velocity boost"
                SelectChip {
                    id: accelChip
                    currentText: InputService.accelProfile === "flat" ? "Flat (Off / Raw)" : "Adaptive (Accelerated)"
                    onClicked: {
                        root._openSelectMenu(accelChip, [
                            { text: "Flat (Off / Raw)", checked: InputService.accelProfile === "flat", action: () => InputService.setAccelProfile("flat") },
                            { text: "Adaptive (Accelerated)", checked: InputService.accelProfile === "adaptive", action: () => InputService.setAccelProfile("adaptive") }
                        ], 210, 140);
                    }
                }
            }

            Repeater {
                model: InputService.touchpads
                delegate: RowEntry {
                    required property int index
                    required property var modelData
                    iconName: "sliders"
                    title: InputService.touchpads.length > 1 ? ("Touchpad Sensitivity (" + modelData.name + ")") : "Touchpad Sensitivity"
                    subtitle: "Dedicated sensitivity override for touchpad hardware"
                    ValueSlider {
                        from: -1.0; to: 1.0; stepSize: 0.05; decimals: 2
                        value: Number(modelData.sensitivity || 0.0)
                        onMoved: (v) => InputService.setTouchpadSensitivity(index, v)
                    }
                }
            }

            RowEntry {
                iconName: "move-vertical"
                title: "Touchpad Natural Scroll"
                subtitle: "Reverse vertical scroll direction to follow finger motion"
                ToggleSwitch {
                    checked: InputService.touchpadNaturalScroll
                    onToggled: (v) => InputService.setTouchpadNaturalScroll(v)
                }
            }
        }

        // Tier 3: Advanced Touchpad & Device Details
        AdvancedCard {
            id: mouseAdvSection
            title: "Touchpad Behavior & Devices"
            expanded: false

            RowEntry {
                iconName: "check"
                title: "Tap to Click"
                subtitle: "Treat single, two, and three-finger taps as mouse clicks"
                ToggleSwitch {
                    checked: InputService.touchpadTapToClick
                    onToggled: (v) => InputService.setTouchpadTapToClick(v)
                }
            }

            RowEntry {
                iconName: "keyboard"
                title: "Disable While Typing"
                subtitle: "Prevent accidental palm movement while keyboard keys are pressed"
                ToggleSwitch {
                    checked: InputService.touchpadDisableWhileTyping
                    onToggled: (v) => InputService.setTouchpadDisableWhileTyping(v)
                }
            }

            RowEntry {
                iconName: "sliders"
                title: "Touchpad Scroll Factor"
                subtitle: "Scale two-finger scroll distance"
                ValueSlider {
                    from: 0.2; to: 2.0; stepSize: 0.1; decimals: 1; unit: "x"
                    value: InputService.touchpadScrollFactor
                    onMoved: (v) => InputService.setTouchpadScrollFactor(v)
                }
            }
        }
    }

    // ==================== TAB 3: TABLET (LAZY LOADER — ZERO IDLE RAM) ====================
    Loader {
        id: tabletPaneLoader
        Layout.fillWidth: true
        Layout.preferredHeight: item ? item.implicitHeight : 0
        visible: root.activeTab === "tablet"
        active: root.tabletTabLoaded

        function ensureSource() {
            if (active && source.toString() === "") {
                setSource("InputTabletPane.qml", {
                    shellState: root.shellState,
                    selectMenu: root.selectMenu,
                    menuRoot: root.menuRoot,
                    paneVisible: Qt.binding(() => root.visible && root.activeTab === "tablet" && (!root.shellState || root.shellState.islandApp === "settings" || root.shellState.detachedApp === "settings"))
                });
            }
        }
        Component.onCompleted: ensureSource()
        onActiveChanged: ensureSource()
    }
}
