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
    property string activeTab: "drag" // drag | mouse | recording | assist

    signal openPageRequested(string page)

    // Recording helpers
    readonly property string activeRecPreset: root.shellState ? root.shellState.recordPreset : ScreenRecordService.preset
    readonly property string activeRecRes: root.shellState ? root.shellState.recordResolution : ScreenRecordService.resolution
    readonly property int activeRecFps: root.shellState ? root.shellState.recordFps : ScreenRecordService.fps
    readonly property string activeRecCodec: {
        const raw = root.shellState ? root.shellState.recordCodec : ScreenRecordService.codec;
        const avail = ScreenRecordService.availableCodecs || ["auto"];
        if (ScreenRecordService.codecsLoaded && avail.indexOf(raw) === -1) return "auto";
        return raw;
    }
    readonly property bool isSoftwareCodec: activeRecCodec === "libx264" || activeRecCodec === "libx265"
    readonly property string codecLabel: codecLabelForKey(activeRecCodec)
    readonly property var codecOptions: {
        const avail = ScreenRecordService.availableCodecs || ["auto"];
        const out = [];
        for (let i = 0; i < avail.length; ++i) {
            const lbl = codecLabelForKey(avail[i]);
            if (out.indexOf(lbl) === -1) out.push(lbl);
        }
        return out.length > 0 ? out : ["Auto (GPU → CPU)"];
    }
    readonly property string codecShortLabel: {
        switch (activeRecCodec) {
            case "h264_vaapi": return "H.264 VAAPI";
            case "hevc_vaapi": return "HEVC VAAPI";
            case "h264_nvenc": return "H.264 NVENC";
            case "hevc_nvenc": return "HEVC NVENC";
            case "libx264": return "H.264 CPU";
            case "libx265": return "HEVC CPU";
            default: return "Auto (H.264)";
        }
    }
    readonly property string codecQualityLabel: {
        if (activeRecCodec === "h264_vaapi" || activeRecCodec === "hevc_vaapi") {
            return activeRecPreset === "low" ? "QP 30" : (activeRecPreset === "high" ? "QP 20" : "QP 24");
        }
        if (activeRecCodec === "h264_nvenc" || activeRecCodec === "hevc_nvenc") {
            return activeRecPreset === "low" ? "CQ 30" : (activeRecPreset === "high" ? "CQ 19" : "CQ 24");
        }
        if (activeRecCodec === "libx265") {
            return activeRecPreset === "low" ? "CRF 32" : (activeRecPreset === "high" ? "CRF 22" : "CRF 28");
        }
        return activeRecPreset === "low" ? "CRF 32" : (activeRecPreset === "high" ? "CRF 20" : "CRF 26");
    }
    readonly property string presetLabel: activeRecPreset === "low" ? "Low Storage" : (activeRecPreset === "high" ? "High Quality" : (activeRecPreset === "custom" ? "Custom" : "Standard"))
    readonly property string estSizePerMin: {
        if (activeRecPreset === "low" || (activeRecRes === "480p") || (activeRecRes === "720p" && activeRecFps <= 20)) return "~1.8 MB/min";
        if (activeRecPreset === "high" || activeRecFps >= 60) return "~12 MB/min";
        return "~4.5 MB/min";
    }

    function codecLabelForKey(k) {
        switch (k) {
            case "h264_vaapi": return "H.264 (VAAPI)";
            case "hevc_vaapi": return "HEVC (VAAPI)";
            case "h264_nvenc": return "H.264 (NVENC)";
            case "hevc_nvenc": return "HEVC (NVENC)";
            case "libx264": return "H.264 (Software)";
            case "libx265": return "HEVC (Software)";
            default: return "Auto (GPU → CPU)";
        }
    }

    function codecKeyFromLabel(lbl) {
        switch (lbl) {
            case "H.264 (VAAPI)": return "h264_vaapi";
            case "HEVC (VAAPI)": return "hevc_vaapi";
            case "H.264 (NVENC)": return "h264_nvenc";
            case "HEVC (NVENC)": return "hevc_nvenc";
            case "H.264 (Software)": return "libx264";
            case "HEVC (Software)": return "libx265";
            default: return "auto";
        }
    }

    Component.onCompleted: {
        if (!ScreenRecordService.codecsLoaded) ScreenRecordService.refreshCodecs();
    }

    // ---------- Top Segmented Sub-Tab Bar (Drag Window | Mouse Emu | Recording | Assist) ----------
    UI.SegmentTab {
        id: tabTrack
        Layout.fillWidth: true
        currentValue: root.activeTab
        options: [
            { value: "drag", label: "Drag Window", iconName: "maximize" },
            { value: "mouse", label: "Mouse Emu", iconName: "pointer" },
            { value: "recording", label: "Recording", iconName: "video" },
            { value: "assist", label: "Assist", iconName: "sliders" }
        ]
        onSelected: (val) => { root.activeTab = String(val); }
    }

    Item {
        id: tabHost
        Layout.fillWidth: true
        Layout.preferredHeight: root.activeTab === "mouse" ? (mouseTabLoader.item ? mouseTabLoader.item.implicitHeight : 0)
            : (root.activeTab === "recording" ? (recTabLoader.item ? recTabLoader.item.implicitHeight : 0)
            : (root.activeTab === "assist" ? (assistTabLoader.item ? assistTabLoader.item.implicitHeight : 0)
            : (dragTabLoader.item ? dragTabLoader.item.implicitHeight : 0)))
        clip: true
        Behavior on Layout.preferredHeight { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }

    // ==================== TAB 1: DRAG WINDOW ====================
    Loader {
        id: dragTabLoader
        anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
        active: root.activeTab === "drag"
        visible: active
        opacity: status === Loader.Ready && active ? 1.0 : 0.0
        Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
        sourceComponent: ColumnLayout {
            spacing: Theme.sectionSpacing


            // Tier 1: Horizontal 4-Card Presets
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Repeater {
                    model: [
                        { key: "snappy",   title: "Snappy",   meta: "44px • 24px • 5px",  icon: "bolt" },
                        { key: "balanced", title: "Balanced", meta: "36px • 20px • 8px",  icon: "sliders" },
                        { key: "relaxed",  title: "Relaxed",  meta: "28px • 16px • 12px", icon: "moon" },
                        { key: "custom",   title: "Custom",   meta: DragWindowService.topZoneHeight + "px • " + DragWindowService.cornerSize + "px • " + DragWindowService.dragThreshold + "px", icon: "edit" }
                    ]
                    delegate: UI.LargeButton {
                        required property var modelData
                        title: modelData.title
                        subtitle: modelData.meta
                        iconName: modelData.icon
                        active: DragWindowService.preset === modelData.key
                        onClicked: {
                            if (modelData.key === "custom") {
                                DragWindowService.preset = "custom";
                                DragWindowService.notifyConfigChanged();
                                dragAdvancedCard.expanded = true;
                            } else {
                                DragWindowService.applyPreset(modelData.key);
                            }
                        }
                    }
                }
            }

            // Tier 2: Interactive Floating Window Zone Preview
            UI.SettingGroup {
                Item {
                    Layout.fillWidth: true
                    implicitHeight: dragPreviewCol.implicitHeight + 24

                    ColumnLayout {
                        id: dragPreviewCol
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            SvgIcon { sourceName: "maximize"; iconSize: 14; color: Theme.textSub }
                            ColumnLayout {
                                Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 1
                                Text {
                                    text: "Floating Window Zone Preview"
                                    color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.DemiBold
                                    elide: Text.ElideRight; Layout.fillWidth: true
                                }
                                Text {
                                    text: "TOP " + DragWindowService.topZoneHeight + "px • EXCLUDE " + DragWindowService.rightExcludeWidth + "px • CORNER " + DragWindowService.cornerSize + "px • THRESH " + DragWindowService.dragThreshold + "px"
                                    color: Theme.textSub; font.family: Theme.fontMono; font.pixelSize: 10
                                    elide: Text.ElideRight; Layout.fillWidth: true
                                }
                            }
                            Rectangle {
                                height: 22; radius: 11; clip: true
                                width: dragStateLbl.implicitWidth + 16
                                color: DragWindowService.enabled ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.16) : Theme.surfaceRaised
                                border.width: 1
                                border.color: DragWindowService.enabled ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45) : Theme.borderSubtle
                                Text {
                                    id: dragStateLbl
                                    anchors.centerIn: parent
                                    text: DragWindowService.enabled ? "ACTIVE" : "OFF"
                                    color: DragWindowService.enabled ? Theme.accent : Theme.textMuted
                                    font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.DemiBold
                                }
                            }
                        }

                        Rectangle {
                            id: dragStage
                            Layout.fillWidth: true
                            height: 210
                            radius: 10
                            clip: true
                            color: Theme.surfaceBg
                            border.width: 1
                            border.color: Theme.borderSubtle

                            property string feedbackMsg: "Drag top bar or any corner to test"

                            Timer {
                                id: feedbackResetTimer
                                interval: 1500
                                onTriggered: dragStage.feedbackMsg = "Drag top bar or any corner to test"
                            }

                            // Subtle grid lines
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

                            // Mock Floating Window
                            Rectangle {
                                id: mockWin
                                x: Math.round((dragStage.width - width) / 2)
                                y: 20
                                width: 320
                                height: 152
                                radius: 10
                                clip: true
                                color: Theme.pillBg
                                border.width: 1.5
                                border.color: mockWinMouse.activeZone !== "" ? Theme.accent : Theme.borderSubtle
                                Behavior on border.color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }

                                readonly property real scaledTop: Math.min(height * 0.45, Math.max(14, DragWindowService.topZoneHeight * 0.85))
                                readonly property real scaledExcl: Math.min(width * 0.45, Math.max(0, DragWindowService.rightExcludeWidth * 0.85))
                                readonly property real scaledCorner: Math.min(width / 3, height / 3, Math.max(10, DragWindowService.cornerSize * 0.85))

                                // Top Drag Zone highlight
                                Rectangle {
                                    x: 0; y: 0
                                    width: mockWin.width
                                    height: mockWin.scaledTop
                                    color: (mockWinMouse.hoverZone === "move" || mockWinMouse.activeZone === "move")
                                        ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.22)
                                        : Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.10)
                                    Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }

                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 8; spacing: 6
                                        SvgIcon { sourceName: "maximize"; iconSize: 12; color: Theme.accent }
                                        Text {
                                            Layout.fillWidth: true; Layout.minimumWidth: 0
                                            text: "Drag Zone"
                                            color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 11; font.weight: Font.Medium
                                            elide: Text.ElideRight
                                        }
                                    }
                                }

                                // Divider below header
                                Rectangle {
                                    x: 0; y: mockWin.scaledTop
                                    width: mockWin.width; height: 1
                                    color: Theme.borderSubtle
                                }

                                // Center body label
                                Column {
                                    anchors.centerIn: parent
                                    anchors.verticalCenterOffset: mockWin.scaledTop * 0.35
                                    spacing: 2
                                    Text {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: "Floating Window"
                                        color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 12; font.weight: Font.DemiBold
                                    }
                                    Text {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: Math.round(mockWin.width) + " × " + Math.round(mockWin.height)
                                        color: Theme.textMuted; font.family: Theme.fontMono; font.pixelSize: 10
                                    }
                                }

                                // 4 Corner Resize Visual Indicators
                                Repeater {
                                    model: DragWindowService.resizeEnabled ? ["tl", "tr", "bl", "br"] : []
                                    delegate: Rectangle {
                                        required property string modelData
                                        width: mockWin.scaledCorner
                                        height: mockWin.scaledCorner
                                        x: (modelData === "tr" || modelData === "br") ? (mockWin.width - width) : 0
                                        y: (modelData === "bl" || modelData === "br") ? (mockWin.height - height) : 0
                                        radius: 4
                                        readonly property bool isHot: mockWinMouse.hoverZone === modelData || mockWinMouse.activeZone === modelData
                                        color: isHot ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.32)
                                            : Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
                                        border.width: isHot ? 1.5 : 1
                                        border.color: isHot ? Theme.accent : Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45)
                                    }
                                }

                                MouseArea {
                                    id: mockWinMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    property string hoverZone: ""
                                    property string activeZone: ""
                                    property real startGX: 0
                                    property real startGY: 0
                                    property real initX: 0
                                    property real initY: 0
                                    property real initW: 0
                                    property real initH: 0
                                    property bool thresholdMet: false

                                    function detectZone(mx, my) {
                                        if (DragWindowService.resizeEnabled) {
                                            const cs = mockWin.scaledCorner;
                                            const inL = mx < cs;
                                            const inR = mx >= mockWin.width - cs;
                                            const inT = my < cs;
                                            const inB = my >= mockWin.height - cs;
                                            if (inT && inL) return "tl";
                                            if (inT && inR) return "tr";
                                            if (inB && inL) return "bl";
                                            if (inB && inR) return "br";
                                        }
                                        if (my < mockWin.scaledTop && mx < (mockWin.width - mockWin.scaledExcl)) {
                                            return "move";
                                        }
                                        return "";
                                    }

                                    cursorShape: {
                                        const z = activeZone !== "" ? activeZone : hoverZone;
                                        if (z === "tl" || z === "br") return Qt.SizeFDiagCursor;
                                        if (z === "tr" || z === "bl") return Qt.SizeBDiagCursor;
                                        if (z === "move") return activeZone !== "" ? Qt.ClosedHandCursor : Qt.OpenHandCursor;
                                        return Qt.ArrowCursor;
                                    }

                                    onPositionChanged: (mouse) => {
                                        if (!pressed) {
                                            hoverZone = detectZone(mouse.x, mouse.y);
                                            return;
                                        }
                                        if (activeZone === "") return;
                                        const pt = mapToItem(dragStage, mouse.x, mouse.y);
                                        const dx = pt.x - startGX;
                                        const dy = pt.y - startGY;
                                        if (!thresholdMet) {
                                            if (dx * dx + dy * dy < DragWindowService.dragThreshold * DragWindowService.dragThreshold) return;
                                            thresholdMet = true;
                                        }
                                        const minW = 160;
                                        const minH = 96;
                                        if (activeZone === "move") {
                                            mockWin.x = Math.max(4, Math.min(dragStage.width - mockWin.width - 4, initX + dx));
                                            mockWin.y = Math.max(4, Math.min(dragStage.height - mockWin.height - 28, initY + dy));
                                            dragStage.feedbackMsg = "Moving floating window";
                                        } else if (activeZone === "br") {
                                            mockWin.width = Math.max(minW, Math.min(dragStage.width - initX - 4, initW + dx));
                                            mockWin.height = Math.max(minH, Math.min(dragStage.height - initY - 28, initH + dy));
                                            dragStage.feedbackMsg = "Resizing bottom-right corner";
                                        } else if (activeZone === "bl") {
                                            const nw = Math.max(minW, initW - dx);
                                            const nx = Math.max(4, initX + (initW - nw));
                                            mockWin.width = initX + initW - nx;
                                            mockWin.x = nx;
                                            mockWin.height = Math.max(minH, Math.min(dragStage.height - initY - 28, initH + dy));
                                            dragStage.feedbackMsg = "Resizing bottom-left corner";
                                        } else if (activeZone === "tr") {
                                            const nh = Math.max(minH, initH - dy);
                                            const ny = Math.max(4, initY + (initH - nh));
                                            mockWin.height = initY + initH - ny;
                                            mockWin.y = ny;
                                            mockWin.width = Math.max(minW, Math.min(dragStage.width - initX - 4, initW + dx));
                                            dragStage.feedbackMsg = "Resizing top-right corner";
                                        } else if (activeZone === "tl") {
                                            const nw = Math.max(minW, initW - dx);
                                            const nh = Math.max(minH, initH - dy);
                                            const nx = Math.max(4, initX + (initW - nw));
                                            const ny = Math.max(4, initY + (initH - nh));
                                            mockWin.width = initX + initW - nx;
                                            mockWin.height = initY + initH - ny;
                                            mockWin.x = nx;
                                            mockWin.y = ny;
                                            dragStage.feedbackMsg = "Resizing top-left corner";
                                        }
                                        feedbackResetTimer.restart();
                                    }

                                    onPressed: (mouse) => {
                                        const z = detectZone(mouse.x, mouse.y);
                                        if (z === "") {
                                            if (mouse.y < mockWin.scaledTop && mouse.x >= (mockWin.width - mockWin.scaledExcl)) {
                                                dragStage.feedbackMsg = "Excluded button area — click passed through";
                                                feedbackResetTimer.restart();
                                            }
                                            activeZone = "";
                                            return;
                                        }
                                        const pt = mapToItem(dragStage, mouse.x, mouse.y);
                                        activeZone = z;
                                        startGX = pt.x;
                                        startGY = pt.y;
                                        initX = mockWin.x;
                                        initY = mockWin.y;
                                        initW = mockWin.width;
                                        initH = mockWin.height;
                                        thresholdMet = false;
                                    }

                                    onReleased: {
                                        if (activeZone !== "" && !thresholdMet) {
                                            dragStage.feedbackMsg = "Click below " + DragWindowService.dragThreshold + "px threshold — passed through";
                                            feedbackResetTimer.restart();
                                        }
                                        activeZone = "";
                                        thresholdMet = false;
                                    }

                                    onExited: hoverZone = ""
                                }
                            }

                            // Bottom live feedback & reset bar
                            Rectangle {
                                anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                                anchors.margins: 8; height: 22; radius: 6; clip: true
                                color: Qt.rgba(Theme.pillBg.r, Theme.pillBg.g, Theme.pillBg.b, 0.82)
                                border.width: 1; border.color: Theme.borderSubtle
                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 8; spacing: 8
                                    Text {
                                        Layout.fillWidth: true; Layout.minimumWidth: 0
                                        text: dragStage.feedbackMsg
                                        color: Theme.textSub; font.family: Theme.fontMono; font.pixelSize: 10
                                        elide: Text.ElideRight
                                    }
                                    UI.Button {
                                        text: "Reset"
                                        variant: "subtle"
                                        fixedHeight: 18
                                        fontSize: 10
                                        onClicked: {
                                            mockWin.width = 320;
                                            mockWin.height = 152;
                                            mockWin.x = Math.round((dragStage.width - 320) / 2);
                                            mockWin.y = 20;
                                            dragStage.feedbackMsg = "Preview window reset";
                                            feedbackResetTimer.restart();
                                        }
                                    }
                                }
                            }
                        }

                        // Helpful info note
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: dragNoteRow.implicitHeight + 16
                            radius: 9
                            color: Theme.surfaceRaised
                            border.width: 1; border.color: Theme.borderSubtle
                            RowLayout {
                                id: dragNoteRow
                                anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; anchors.topMargin: 8; anchors.bottomMargin: 8; spacing: 10
                                SvgIcon { sourceName: "info"; iconSize: 14; color: Theme.textSub }
                                Text {
                                    Layout.fillWidth: true; Layout.minimumWidth: 0
                                    text: "Applies to Floating windows only. Normal clicks in the top area still work until you drag past the threshold."
                                    color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 11
                                    wrapMode: Text.WordWrap
                                }
                            }
                        }
                    }
                }
            }

            // Tier 3: Core Drag Window Settings
            UI.SectionLabel { text: "Drag Window Configuration" }
            UI.SettingGroup {
                UI.SettingRow {
                    showDivider: false
                    iconName: "maximize"
                    title: "Enable Drag Window"
                    subtitle: CompositorService.caps.mouseEmulation
                        ? "Drag floating windows from the top area without holding Super"
                        : "Hyprland only"
                    UI.Toggle {
                        enabled: CompositorService.caps.mouseEmulation
                        checked: DragWindowService.enabled
                        onToggled: (v) => { DragWindowService.enabled = v; }
                    }
                }
                UI.SettingRow {
                    iconName: "grid"
                    title: "Corner Resize"
                    subtitle: "Resize floating windows by dragging any of the 4 corners"
                    UI.Toggle {
                        checked: DragWindowService.resizeEnabled
                        onToggled: (v) => {
                            DragWindowService.resizeEnabled = v;
                            DragWindowService.notifyConfigChanged();
                        }
                    }
                }
            }

            // Tier 4: Advanced Tuning (collapsed by default)
            UI.AdvancedSection {
                id: dragAdvancedCard
                title: "Zone & Threshold Tuning"
                subtitle: "Top zone, exclusion, corner size & drag threshold"
                iconName: "sliders"

                UI.SettingRow {
                    showDivider: false
                    iconName: "sliders"
                    title: "Top Drag Zone"
                    subtitle: "Height of the draggable area at the top of floating windows"
                    UI.Slider {
                        from: 16; to: 80; stepSize: 2
                        value: DragWindowService.topZoneHeight
                        unit: " px"
                        onMoved: (v) => {
                            DragWindowService.topZoneHeight = Math.round(v);
                            DragWindowService.preset = "custom";
                            DragWindowService.notifyConfigChanged();
                        }
                    }
                }
                UI.SettingRow {
                    iconName: "close"
                    title: "Right Button Exclusion"
                    subtitle: "Reserve top-right width so close/minimize buttons remain clickable"
                    UI.Slider {
                        from: 0; to: 200; stepSize: 4
                        value: DragWindowService.rightExcludeWidth
                        unit: " px"
                        onMoved: (v) => {
                            DragWindowService.rightExcludeWidth = Math.round(v);
                            DragWindowService.preset = "custom";
                            DragWindowService.notifyConfigChanged();
                        }
                    }
                }
                UI.SettingRow {
                    iconName: "maximize"
                    title: "Corner Resize Size"
                    subtitle: "Hit area size at all 4 corners for resizing"
                    UI.Slider {
                        from: 10; to: 48; stepSize: 2
                        value: DragWindowService.cornerSize
                        unit: " px"
                        onMoved: (v) => {
                            DragWindowService.cornerSize = Math.round(v);
                            DragWindowService.preset = "custom";
                            DragWindowService.notifyConfigChanged();
                        }
                    }
                }
                UI.SettingRow {
                    iconName: "activity"
                    title: "Drag Threshold"
                    subtitle: "Minimum pointer movement before starting drag or resize"
                    UI.Slider {
                        from: 2; to: 24; stepSize: 1
                        value: DragWindowService.dragThreshold
                        unit: " px"
                        onMoved: (v) => {
                            DragWindowService.dragThreshold = Math.round(v);
                            DragWindowService.preset = "custom";
                            DragWindowService.notifyConfigChanged();
                        }
                    }
                }
            }
        }
    }

    // ==================== TAB 2: MOUSE EMU ====================
    Loader {
        id: mouseTabLoader
        anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
        active: root.activeTab === "mouse"
        visible: active
        opacity: status === Loader.Ready && active ? 1.0 : 0.0
        Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
        sourceComponent: ColumnLayout {
            spacing: Theme.sectionSpacing


            // Tier 1: Horizontal Presets
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Repeater {
                    model: [
                        { key: "precise",  title: "Precise",    meta: "180–650 px/s",   icon: "sliders" },
                        { key: "balanced", title: "Balanced",   meta: "260–1100 px/s",  icon: "pointer" },
                        { key: "fast",     title: "Fast Glide", meta: "360–1700 px/s",  icon: "bolt" },
                        { key: "custom",   title: "Custom",     meta: Math.round(MouseEmuService.baseSpeed) + "–" + Math.round(MouseEmuService.maxSpeed) + " px/s", icon: "edit" }
                    ]
                    delegate: UI.LargeButton {
                        required property var modelData
                        title: modelData.title
                        subtitle: modelData.meta
                        iconName: modelData.icon
                        active: MouseEmuService.preset === modelData.key
                        onClicked: {
                            MouseEmuService.applyPreset(modelData.key);
                            if (modelData.key === "custom") mouseEmuAdvancedCard.expanded = true;
                        }
                    }
                }
            }

            // Tier 2: Curve & Trajectory Preview
            UI.SettingGroup {
                Item {
                    Layout.fillWidth: true
                    implicitHeight: mousePreviewCol.implicitHeight + 24

                    ColumnLayout {
                        id: mousePreviewCol
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            ColumnLayout {
                                Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 2
                                Text {
                                    text: "Curve & Trajectory Preview"
                                    color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.DemiBold
                                    elide: Text.ElideRight; Layout.fillWidth: true
                                }
                                Text {
                                    text: (MouseEmuService.modifier || "ALT") + " + " + (MouseEmuService.keyLeft + MouseEmuService.keyDown + MouseEmuService.keyUp + MouseEmuService.keyRight).toUpperCase()
                                        + " • " + Math.round(MouseEmuService.baseSpeed) + "–" + Math.round(MouseEmuService.maxSpeed) + " px/s"
                                    color: Theme.textSub; font.family: Theme.fontMono; font.pixelSize: 11
                                    elide: Text.ElideRight; Layout.fillWidth: true
                                }
                            }
                            Rectangle {
                                height: 22; radius: 11; clip: true
                                width: emuStateLbl.implicitWidth + 16
                                color: MouseEmuService.enabled ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.16) : Theme.surfaceRaised
                                border.width: 1
                                border.color: MouseEmuService.enabled ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45) : Theme.borderSubtle
                                Text {
                                    id: emuStateLbl
                                    anchors.centerIn: parent
                                    text: MouseEmuService.enabled ? "ACTIVE" : "OFF"
                                    color: MouseEmuService.enabled ? Theme.accent : Theme.textMuted
                                    font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.DemiBold
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            height: 132
                            radius: 10
                            clip: true
                            color: Theme.surfaceBg
                            border.width: 1
                            border.color: Theme.borderSubtle

                            property real animPhase: 0
                            Timer {
                                interval: 33
                                running: root.visible && root.activeTab === "mouse"
                                repeat: true
                                onTriggered: {
                                    parent.animPhase = (parent.animPhase + 0.018) % 1.0;
                                    accelCanvas.requestPaint();
                                    trajCanvas.requestPaint();
                                }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.margins: 10
                                anchors.bottomMargin: 32
                                spacing: 10

                                Canvas {
                                    id: accelCanvas
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    function evalCurve(u) {
                                        const c = MouseEmuService.accelCurve;
                                        if (c === "linear") return u;
                                        if (c === "ease_in") return u * u;
                                        if (c === "exponential") return (Math.exp(3 * u) - 1) / (Math.exp(3) - 1);
                                        return u * u * (3 - 2 * u);
                                    }
                                    onPaint: {
                                        const ctx = getContext("2d");
                                        ctx.clearRect(0, 0, width, height);
                                        const pad = 8;
                                        const w = Math.max(10, width - pad * 2);
                                        const h = Math.max(10, height - pad * 2);
                                        ctx.strokeStyle = Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.14);
                                        ctx.lineWidth = 1;
                                        ctx.beginPath();
                                        ctx.moveTo(pad, pad + h); ctx.lineTo(pad + w, pad + h);
                                        ctx.moveTo(pad, pad); ctx.lineTo(pad, pad + h);
                                        ctx.stroke();

                                        ctx.strokeStyle = Theme.accent;
                                        ctx.lineWidth = 2;
                                        ctx.beginPath();
                                        for (let i = 0; i <= 32; ++i) {
                                            const u = i / 32;
                                            const x = pad + u * w;
                                            const y = pad + h - evalCurve(u) * h;
                                            if (i === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y);
                                        }
                                        ctx.stroke();

                                        const p = accelCanvas.parent.parent.animPhase;
                                        const dx = pad + p * w;
                                        const dy = pad + h - evalCurve(p) * h;
                                        ctx.fillStyle = Theme.accent;
                                        ctx.beginPath();
                                        ctx.arc(dx, dy, 3.5, 0, Math.PI * 2);
                                        ctx.fill();
                                    }
                                }

                                Rectangle { width: 1; Layout.fillHeight: true; color: Theme.borderSubtle }

                                Canvas {
                                    id: trajCanvas
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    onPaint: {
                                        const ctx = getContext("2d");
                                        ctx.clearRect(0, 0, width, height);
                                        const pad = 12;
                                        const w = Math.max(10, width - pad * 2);
                                        const h = Math.max(10, height - pad * 2);
                                        const mode = MouseEmuService.curveMode;
                                        const str = Math.max(0.05, Math.min(1.0, MouseEmuService.curveStrength));
                                        const r = mode === "crisp" ? 2 : (mode === "fluid" ? Math.min(w, h) * 0.42 * str : Math.min(w, h) * 0.30 * str);

                                        const x0 = pad, y0 = pad + h;
                                        const x1 = pad + w, y1 = pad + h;
                                        const x2 = pad + w, y2 = pad;
                                        const x3 = pad + w * 0.22, y3 = pad;

                                        ctx.strokeStyle = Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.14);
                                        ctx.lineWidth = 1;
                                        ctx.beginPath();
                                        ctx.moveTo(x0, y0); ctx.lineTo(x1, y1); ctx.lineTo(x2, y2); ctx.lineTo(x3, y3);
                                        ctx.stroke();

                                        const pts = [];
                                        const segs = 40;
                                        for (let i = 0; i <= segs; ++i) {
                                            const t = i / segs;
                                            let px = x0, py = y0;
                                            if (t < 0.4) {
                                                const u = t / 0.4;
                                                px = x0 + (x1 - r - x0) * u;
                                                py = y0;
                                            } else if (t < 0.6) {
                                                const u = (t - 0.4) / 0.2;
                                                const om = 1 - u;
                                                px = om * om * (x1 - r) + 2 * om * u * x1 + u * u * x1;
                                                py = om * om * y1 + 2 * om * u * y1 + u * u * (y1 - r);
                                            } else if (t < 0.8) {
                                                const u = (t - 0.6) / 0.2;
                                                const om = 1 - u;
                                                px = om * om * x2 + 2 * om * u * x2 + u * u * (x2 - r);
                                                py = om * om * (y1 - r) + 2 * om * u * y2 + u * u * y2;
                                            } else {
                                                const u = (t - 0.8) / 0.2;
                                                px = (x2 - r) + (x3 - (x2 - r)) * u;
                                                py = y3;
                                            }
                                            pts.push({ x: px, y: py });
                                        }

                                        ctx.strokeStyle = Theme.accent;
                                        ctx.lineWidth = 2;
                                        ctx.beginPath();
                                        for (let j = 0; j < pts.length; ++j) {
                                            if (j === 0) ctx.moveTo(pts[j].x, pts[j].y);
                                            else ctx.lineTo(pts[j].x, pts[j].y);
                                        }
                                        ctx.stroke();

                                        const idx = Math.min(pts.length - 1, Math.floor(trajCanvas.parent.parent.animPhase * pts.length));
                                        ctx.fillStyle = Theme.accent;
                                        ctx.beginPath();
                                        ctx.arc(pts[idx].x, pts[idx].y, 3.5, 0, Math.PI * 2);
                                        ctx.fill();
                                    }
                                }
                            }

                            Rectangle {
                                anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                                anchors.margins: 8; height: 22; radius: 6; clip: true
                                color: Qt.rgba(Theme.pillBg.r, Theme.pillBg.g, Theme.pillBg.b, 0.78)
                                border.width: 1; border.color: Theme.borderSubtle
                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                                    Text {
                                        Layout.fillWidth: true; Layout.minimumWidth: 0
                                        text: MouseEmuService.accelCurve.replace("_", "-").toUpperCase()
                                            + " • " + (MouseEmuService.curveMode === "arc" ? "SMOOTH ARC" : (MouseEmuService.curveMode === "fluid" ? "FLUID SPRING" : "CRISP"))
                                            + " • SMOOTH " + Math.round(MouseEmuService.smoothness * 100) + "% • 120 HZ"
                                        color: Theme.textSub; font.family: Theme.fontMono; font.pixelSize: 10
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Tier 3: Mouse Emulation Configuration
            UI.SectionLabel { text: "Mouse Emulation Configuration" }
            UI.SettingGroup {
                UI.SettingRow {
                    showDivider: false
                    iconName: "pointer"
                    title: "Enable Mouse Emulation"
                    subtitle: CompositorService.caps.mouseEmulation
                        ? "Hold modifier + keys to move cursor, click, and scroll at 120 Hz"
                        : "Hyprland only"
                    UI.Toggle {
                        enabled: CompositorService.caps.mouseEmulation
                        checked: MouseEmuService.enabled
                        onToggled: (v) => { MouseEmuService.enabled = v; }
                    }
                }
                UI.SettingRow {
                    iconName: "activity"
                    title: "Acceleration Curve"
                    subtitle: "How cursor speed ramps up while holding direction keys"
                    UI.Dropdown {
                        menuRef: root.selectMenu
                        menuHost: root.menuRoot
                        minMenuWidth: 190
                        maxMenuHeight: 220
                        options: [
                            { value: "linear", label: "Linear" },
                            { value: "ease_in", label: "Ease-In" },
                            { value: "s_curve", label: "S-Curve" },
                            { value: "exponential", label: "Exponential" }
                        ]
                        currentValue: MouseEmuService.accelCurve
                        onSelected: (val) => {
                            MouseEmuService.accelCurve = val;
                            MouseEmuService.preset = "custom";
                            MouseEmuService.notifyConfigChanged();
                        }
                    }
                }
                UI.SettingRow {
                    iconName: "sliders"
                    title: "Curved Movement Style"
                    subtitle: "Arc or spring steering when changing cursor direction"
                    UI.Dropdown {
                        menuRef: root.selectMenu
                        menuHost: root.menuRoot
                        minMenuWidth: 190
                        maxMenuHeight: 200
                        options: [
                            { value: "crisp", label: "Crisp (Off)" },
                            { value: "arc", label: "Smooth Arc" },
                            { value: "fluid", label: "Fluid Spring" }
                        ]
                        currentValue: MouseEmuService.curveMode
                        onSelected: (val) => {
                            MouseEmuService.curveMode = val;
                            MouseEmuService.preset = "custom";
                            MouseEmuService.notifyConfigChanged();
                        }
                    }
                }
                UI.SettingRow {
                    iconName: "keyboard"
                    title: "Mouse Emulation Keybinds"
                    subtitle: "Customize hold modifier, direction, click, scroll & toggle shortcuts"
                    UI.Button {
                        text: "Open Binding"
                        variant: "secondary"
                        onClicked: root.openPageRequested("keybind")
                    }
                }
            }

            // Tier 4: Advanced Tuning
            UI.AdvancedSection {
                id: mouseEmuAdvancedCard
                title: "Mouse Emulation Tuning"
                subtitle: "Base/max speed, acceleration time, smoothness & scroll"
                iconName: "sliders"

                UI.SettingRow {
                    showDivider: false
                    iconName: "gauge"
                    title: "Base Speed"
                    subtitle: "Initial cursor speed on tap"
                    UI.Slider {
                        from: 80; to: 600
                        value: Math.round(MouseEmuService.baseSpeed)
                        unit: " px/s"
                        onMoved: (v) => {
                            MouseEmuService.baseSpeed = v;
                            if (MouseEmuService.maxSpeed < v) MouseEmuService.maxSpeed = v;
                            MouseEmuService.preset = "custom";
                            MouseEmuService.notifyConfigChanged();
                        }
                    }
                }
                UI.SettingRow {
                    iconName: "gauge"
                    title: "Max Speed"
                    subtitle: "Peak cursor speed at full acceleration"
                    UI.Slider {
                        from: 400; to: 2600
                        value: Math.round(MouseEmuService.maxSpeed)
                        unit: " px/s"
                        onMoved: (v) => {
                            MouseEmuService.maxSpeed = Math.max(MouseEmuService.baseSpeed, v);
                            MouseEmuService.preset = "custom";
                            MouseEmuService.notifyConfigChanged();
                        }
                    }
                }
                UI.SettingRow {
                    iconName: "activity"
                    title: "Acceleration Time"
                    subtitle: "Hold duration to reach peak speed"
                    UI.Slider {
                        from: 120; to: 1000
                        value: Math.round(MouseEmuService.accelTimeMs)
                        unit: " ms"
                        onMoved: (v) => {
                            MouseEmuService.accelTimeMs = v;
                            MouseEmuService.preset = "custom";
                            MouseEmuService.notifyConfigChanged();
                        }
                    }
                }
                UI.SettingRow {
                    iconName: "sliders"
                    title: "Smoothness"
                    subtitle: "Velocity damping and gentle glide stop"
                    UI.Slider {
                        from: 0; to: 100
                        value: Math.round(MouseEmuService.smoothness * 100)
                        unit: "%"
                        onMoved: (v) => {
                            MouseEmuService.smoothness = v / 100.0;
                            MouseEmuService.preset = "custom";
                            MouseEmuService.notifyConfigChanged();
                        }
                    }
                }
                UI.SettingRow {
                    iconName: "sliders"
                    title: "Curve Strength"
                    subtitle: "Arc radius and steering fluidity on direction changes"
                    UI.Slider {
                        from: 0; to: 100
                        value: Math.round(MouseEmuService.curveStrength * 100)
                        unit: "%"
                        onMoved: (v) => {
                            MouseEmuService.curveStrength = v / 100.0;
                            MouseEmuService.preset = "custom";
                            MouseEmuService.notifyConfigChanged();
                        }
                    }
                }
                UI.SettingRow {
                    iconName: "move-vertical"
                    title: "Scroll Speed"
                    subtitle: "Wheel speed when holding scroll keys"
                    UI.Slider {
                        from: 4; to: 40
                        value: Math.round(MouseEmuService.scrollSpeed)
                        unit: " /s"
                        onMoved: (v) => {
                            MouseEmuService.scrollSpeed = v;
                            MouseEmuService.preset = "custom";
                            MouseEmuService.notifyConfigChanged();
                        }
                    }
                }
            }
        }
    }

    // ==================== TAB 3: RECORDING ====================
    Loader {
        id: recTabLoader
        anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
        active: root.activeTab === "recording"
        visible: active
        opacity: status === Loader.Ready && active ? 1.0 : 0.0
        Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
        sourceComponent: ColumnLayout {
            spacing: Theme.sectionSpacing


            // Tier 1: Horizontal 4-Card Presets
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Repeater {
                    model: [
                        { key: "standard", title: "Standard",     meta: "Native • 30 FPS",  res: "native", fps: 30, icon: "video" },
                        { key: "low",      title: "Low Storage",  meta: "720p • 20 FPS",    res: "720p",   fps: 20, icon: "archive" },
                        { key: "high",     title: "High Quality", meta: "Native • 60 FPS",  res: "native", fps: 60, icon: "sparkles" },
                        { key: "custom",   title: "Custom",       meta: (root.activeRecRes === "native" ? "Native" : root.activeRecRes) + " • " + root.activeRecFps + " FPS", res: "", fps: 0, icon: "edit" }
                    ]
                    delegate: UI.LargeButton {
                        required property var modelData
                        title: modelData.title
                        subtitle: modelData.meta
                        iconName: modelData.icon
                        active: root.activeRecPreset === modelData.key
                        onClicked: {
                            ScreenRecordService.preset = modelData.key;
                            if (modelData.res !== "") ScreenRecordService.resolution = modelData.res;
                            if (modelData.fps > 0) ScreenRecordService.fps = modelData.fps;
                            if (root.shellState) {
                                root.shellState.recordPreset = modelData.key;
                                if (modelData.res !== "") root.shellState.recordResolution = modelData.res;
                                if (modelData.fps > 0) root.shellState.recordFps = modelData.fps;
                            }
                            if (modelData.key === "custom") recAdvancedCard.expanded = true;
                        }
                    }
                }
            }

            // Tier 2: Live Recording Preview
            UI.SettingGroup {
                Item {
                    Layout.fillWidth: true
                    implicitHeight: recPreviewCol.implicitHeight + 24

                    ColumnLayout {
                        id: recPreviewCol
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            ColumnLayout {
                                Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 2
                                Text {
                                    Layout.fillWidth: true; Layout.minimumWidth: 0
                                    text: "Recording Preview"; color: Theme.text
                                    font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }
                                Text {
                                    text: root.presetLabel + " • " + (root.activeRecRes === "native" ? "Native" : root.activeRecRes) + " • " + root.activeRecFps + " FPS • " + root.estSizePerMin
                                    color: Theme.textSub; font.family: Theme.fontMono; font.pixelSize: 10
                                    elide: Text.ElideRight; Layout.fillWidth: true
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            height: 170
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

                            Image {
                                anchors.fill: parent
                                source: (typeof bgLayer !== "undefined") ? bgLayer.currentWallpaperPreviewUrl : ""
                                fillMode: Image.PreserveAspectCrop
                                smooth: root.activeRecRes !== "480p"
                                sourceSize.width: root.activeRecRes === "480p" ? 160 : (root.activeRecRes === "720p" ? 360 : 960)
                                opacity: (!Theme.wallpapersDisabled && status === Image.Ready) ? 0.55 : 0.0
                                visible: opacity > 0.002
                                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                            }

                            Rectangle {
                                anchors.top: parent.top; anchors.topMargin: 10
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: 156; height: 24; radius: 12
                                color: Theme.pillBg
                                border.width: 1; border.color: Theme.borderSubtle

                                Row {
                                    anchors.centerIn: parent; spacing: 6
                                    Rectangle {
                                        width: 7; height: 7; radius: 3.5; color: Theme.danger
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                    Text {
                                        text: "00:12 • REC"
                                        color: Theme.dangerText
                                        font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.DemiBold
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                }
                            }

                            Rectangle {
                                id: fpsDemoPill
                                y: 58; x: 16
                                width: 112; height: 42; radius: 8
                                color: Qt.rgba(Theme.pillBg.r, Theme.pillBg.g, Theme.pillBg.b, 0.82)
                                border.width: 1; border.color: Theme.accent
                                property real phase: 0

                                Timer {
                                    interval: Math.round(1000 / Math.max(1, root.activeRecFps))
                                    running: root.visible && root.activeTab === "recording"
                                    repeat: true
                                    onTriggered: {
                                        fpsDemoPill.phase = (fpsDemoPill.phase + (0.045 * (30 / Math.max(1, root.activeRecFps)))) % (Math.PI * 2);
                                        const span = Math.max(10, fpsDemoPill.parent.width - fpsDemoPill.width - 32);
                                        fpsDemoPill.x = 16 + (Math.sin(fpsDemoPill.phase) * 0.5 + 0.5) * span;
                                    }
                                }

                                Column {
                                    anchors.centerIn: parent; spacing: 2
                                    Text {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: root.activeRecFps + " FPS Motion"
                                        color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 11; font.weight: Font.DemiBold
                                    }
                                    Text {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: (root.activeRecRes === "native" ? "Native Res" : root.activeRecRes)
                                        color: Theme.textSub; font.family: Theme.fontMono; font.pixelSize: 9
                                    }
                                }
                            }

                            Rectangle {
                                anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                                anchors.margins: 10; height: 24; radius: 6; clip: true
                                color: Qt.rgba(Theme.pillBg.r, Theme.pillBg.g, Theme.pillBg.b, 0.78)
                                border.width: 1; border.color: Theme.borderSubtle
                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 8
                                    Text {
                                        Layout.fillWidth: true; Layout.minimumWidth: 0
                                        text: root.codecShortLabel + " • " + root.codecQualityLabel
                                            + " • Audio: " + ((ScreenRecordService.recordAudio && ScreenRecordService.recordMic) ? "Output + Mic" : (ScreenRecordService.recordAudio ? "Output" : (ScreenRecordService.recordMic ? "Mic" : "Off")))
                                        color: Theme.textSub; font.family: Theme.fontMono; font.pixelSize: 10
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Tier 3: Audio & Storage
            UI.SectionLabel { text: "General" }
            UI.SettingGroup {
                UI.SettingRow {
                    showDivider: false
                    iconName: "volume"
                    title: "Record with Audio"
                    subtitle: "Include audio when recording screen"
                    UI.Toggle {
                        checked: root.shellState ? (root.shellState.recordAudio || root.shellState.recordMic) : (ScreenRecordService.recordAudio || ScreenRecordService.recordMic)
                        onToggled: (v) => {
                            ScreenRecordService.recordAudio = v;
                            if (!v) ScreenRecordService.recordMic = false;
                            if (root.shellState) {
                                root.shellState.recordAudio = v;
                                if (!v) root.shellState.recordMic = false;
                            }
                        }
                    }
                }
                UI.SettingRow {
                    iconName: "folder"
                    title: "Save Location (>20MB)"
                    monoSubtitle: true
                    subtitle: (root.shellState && root.shellState.recordSaveDir !== "") ? root.shellState.recordSaveDir : (ScreenRecordService.saveDir !== "" ? ScreenRecordService.saveDir : "~/Videos (default)")
                    UI.Button {
                        text: "Browse..."
                        variant: "secondary"
                        onClicked: if (root.shellState) root.shellState.openScreenRecordDirPicker()
                    }
                }
            }

            // Tier 4: Advanced Recording Settings
            UI.AdvancedSection {
                id: recAdvancedCard
                title: "Advanced Recording Settings"
                subtitle: "Resolution, frame rate, encoder & audio tracks"
                iconName: "video"

                UI.SettingRow {
                    showDivider: false
                    iconName: "monitor"
                    title: "Resolution"
                    subtitle: "Output video scale (Native = monitor resolution)"
                    UI.Dropdown {
                        menuRef: root.selectMenu
                        menuHost: root.menuRoot
                        minMenuWidth: 160
                        maxMenuHeight: 200
                        options: [
                            { value: "native", label: "Native" },
                            { value: "1080p", label: "1080p" },
                            { value: "720p", label: "720p" },
                            { value: "480p", label: "480p" }
                        ]
                        currentValue: root.activeRecRes
                        onSelected: (val) => {
                            ScreenRecordService.resolution = val;
                            ScreenRecordService.preset = "custom";
                            if (root.shellState) {
                                root.shellState.recordResolution = val;
                                root.shellState.recordPreset = "custom";
                            }
                        }
                    }
                }
                UI.SettingRow {
                    iconName: "gauge"
                    title: "Frame Rate (FPS)"
                    subtitle: "Lower FPS reduces CPU usage and file size"
                    UI.Dropdown {
                        menuRef: root.selectMenu
                        menuHost: root.menuRoot
                        minMenuWidth: 160
                        maxMenuHeight: 180
                        options: [
                            { value: 20, label: "20 FPS" },
                            { value: 30, label: "30 FPS" },
                            { value: 60, label: "60 FPS" }
                        ]
                        currentValue: root.activeRecFps
                        onSelected: (val) => {
                            ScreenRecordService.fps = val;
                            ScreenRecordService.preset = "custom";
                            if (root.shellState) {
                                root.shellState.recordFps = val;
                                root.shellState.recordPreset = "custom";
                            }
                        }
                    }
                }
                UI.SettingRow {
                    iconName: "video"
                    title: "Video Codec"
                    subtitle: "Detected encoders on this device (GPU or CPU)"
                    UI.Dropdown {
                        menuRef: root.selectMenu
                        menuHost: root.menuRoot
                        minMenuWidth: 210
                        maxMenuHeight: 260
                        options: root.codecOptions
                        currentText: root.codecLabel
                        onSelected: (_val, lbl) => {
                            const c = root.codecKeyFromLabel(lbl);
                            ScreenRecordService.codec = c;
                            if (root.shellState) root.shellState.recordCodec = c;
                        }
                    }
                }
                Item {
                    readonly property bool active: root.isSoftwareCodec
                    Layout.fillWidth: true
                    implicitHeight: active ? (swCodecWarnBox.implicitHeight + 12) : 0
                    opacity: active ? 1.0 : 0.0
                    visible: implicitHeight > 0.5 || opacity > 0.01
                    clip: true
                    Behavior on implicitHeight { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                    Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }

                    Rectangle {
                        id: swCodecWarnBox
                        anchors.left: parent.left; anchors.right: parent.right
                        anchors.leftMargin: 14; anchors.rightMargin: 14; anchors.top: parent.top; anchors.topMargin: 2
                        implicitHeight: swCodecWarnRow.implicitHeight + 16
                        radius: Theme.radiusControl; clip: true
                        color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.12)
                        border.width: 1; border.color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.40)

                        RowLayout {
                            id: swCodecWarnRow
                            anchors.left: parent.left; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 10
                            SvgIcon { sourceName: "alert-triangle"; iconSize: 15; color: Theme.warn; Layout.alignment: Qt.AlignTop; Layout.topMargin: 2 }
                            ColumnLayout {
                                Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 2
                                Text {
                                    Layout.fillWidth: true; Layout.minimumWidth: 0
                                    text: "Software encoding (CPU)"; color: Theme.warn
                                    font.family: Theme.fontSans; font.pixelSize: 12; font.weight: Font.DemiBold; elide: Text.ElideRight
                                }
                                Text {
                                    Layout.fillWidth: true; Layout.minimumWidth: 0
                                    text: "Encoding on CPU increases processor load and may drop frames at high resolution or 60 FPS. Prefer Auto or a GPU codec when available."
                                    color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 11; wrapMode: Text.WordWrap
                                }
                            }
                        }
                    }
                }
                UI.SettingRow {
                    iconName: "volume"
                    title: "Output Audio (System)"
                    subtitle: "Capture desktop sound from default speaker monitor"
                    UI.Toggle {
                        checked: root.shellState ? root.shellState.recordAudio : ScreenRecordService.recordAudio
                        onToggled: (v) => {
                            ScreenRecordService.recordAudio = v;
                            if (root.shellState) root.shellState.recordAudio = v;
                        }
                    }
                }
                UI.SettingRow {
                    iconName: "mic"
                    title: "Input Audio (Microphone)"
                    subtitle: "Capture default microphone (mixed if Output is also on)"
                    UI.Toggle {
                        checked: root.shellState ? root.shellState.recordMic : ScreenRecordService.recordMic
                        onToggled: (v) => {
                            ScreenRecordService.recordMic = v;
                            if (root.shellState) root.shellState.recordMic = v;
                        }
                    }
                }
                UI.SettingRow {
                    iconName: "volume"
                    title: "Auto-Duck Output for Mic"
                    subtitle: "Smoothly lower system audio inside the video while you speak (live output untouched)"
                    opacity: ((root.shellState ? root.shellState.recordAudio : ScreenRecordService.recordAudio) && (root.shellState ? root.shellState.recordMic : ScreenRecordService.recordMic)) ? 1.0 : 0.45
                    enabled: (root.shellState ? root.shellState.recordAudio : ScreenRecordService.recordAudio) && (root.shellState ? root.shellState.recordMic : ScreenRecordService.recordMic)
                    UI.Toggle {
                        checked: root.shellState ? root.shellState.recordDuckAudio : ScreenRecordService.duckAudio
                        onToggled: (v) => {
                            ScreenRecordService.duckAudio = v;
                            if (root.shellState) root.shellState.recordDuckAudio = v;
                        }
                    }
                }
            }
        }
    }

    // ==================== TAB 4: ASSIST ====================
    Loader {
        id: assistTabLoader
        anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
        active: root.activeTab === "assist"
        visible: active
        opacity: status === Loader.Ready && active ? 1.0 : 0.0
        Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
        sourceComponent: ColumnLayout {
            spacing: Theme.sectionSpacing


            // 1. Dynamic Island Input Indicators
            UI.SectionLabel { text: "Dynamic Island Input Indicators" }
            UI.SettingGroup {
                UI.SettingRow {
                    showDivider: false
                    iconName: "keyboard"
                    title: "Input Indicators on Dynamic Island"
                    subtitle: "Show Caps Lock and input method switches on the Dynamic Island"
                    UI.Toggle {
                        checked: root.shellState ? root.shellState.inputIndicatorEnabled : InputIndicatorService.enabled
                        onToggled: (v) => {
                            InputIndicatorService.enabled = v;
                            if (root.shellState) root.shellState.inputIndicatorEnabled = v;
                        }
                    }
                }
                UI.SettingRow {
                    iconName: "keyboard"
                    title: "Caps Lock Indicator"
                    subtitle: "Display ON/OFF status pill when toggling Caps Lock"
                    opacity: (root.shellState ? root.shellState.inputIndicatorEnabled : InputIndicatorService.enabled) ? 1.0 : 0.45
                    Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    UI.Toggle {
                        enabled: root.shellState ? root.shellState.inputIndicatorEnabled : InputIndicatorService.enabled
                        checked: root.shellState ? root.shellState.capsLockIndicatorEnabled : InputIndicatorService.capsLockEnabled
                        onToggled: (v) => {
                            InputIndicatorService.capsLockEnabled = v;
                            if (root.shellState) root.shellState.capsLockIndicatorEnabled = v;
                        }
                    }
                }
                UI.SettingRow {
                    iconName: "globe"
                    title: "Fcitx5 Input Method Indicator"
                    subtitle: "Show EN / Unikey switches on Dynamic Island and hide the default Fcitx5 popup"
                    opacity: (root.shellState ? root.shellState.inputIndicatorEnabled : InputIndicatorService.enabled) ? 1.0 : 0.45
                    Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    UI.Toggle {
                        enabled: root.shellState ? root.shellState.inputIndicatorEnabled : InputIndicatorService.enabled
                        checked: root.shellState ? root.shellState.fcitxIndicatorEnabled : InputIndicatorService.fcitxEnabled
                        onToggled: (v) => {
                            InputIndicatorService.fcitxEnabled = v;
                            if (root.shellState) root.shellState.fcitxIndicatorEnabled = v;
                        }
                    }
                }
            }

            // 2. Macro Clipboard
            UI.SectionLabel { text: "Macro Clipboard" }
            UI.SettingGroup {
                UI.SettingRow {
                    showDivider: false
                    iconName: "layers"
                    title: "Macro Clipboard (Multi Copy-Paste)"
                    subtitle: "Collect multiple screenshots, text, or files and paste them together with Ctrl+V"
                    UI.Toggle {
                        checked: root.shellState ? root.shellState.macroClipboardEnabled : ClipboardService.macroEnabled
                        onToggled: (v) => {
                            ClipboardService.macroEnabled = v;
                            if (root.shellState) root.shellState.macroClipboardEnabled = v;
                        }
                    }
                }
            }

            // 3. Remote Desktop
            UI.SectionLabel { text: "Remote Desktop" }
            UI.SettingGroup {
                UI.SettingRow {
                    showDivider: false
                    iconName: "monitor"
                    title: "Remote Desktop"
                    subtitle: !RemoteDesktopService.available
                        ? "Remote streaming engine is not installed"
                        : (RemoteDesktopService.running
                            ? (RemoteDesktopService.virtualActive
                                ? "Streaming active • 2nd virtual screen connected"
                                : "Ready for Moonlight connections")
                            : "Stopped — enable to stream a 2nd virtual display")
                    UI.Toggle {
                        enabled: RemoteDesktopService.available && !RemoteDesktopService.busy
                        checked: RemoteDesktopService.running
                        onToggled: (v) => RemoteDesktopService.setRunning(v)
                    }
                }
                UI.SettingRow {
                    iconName: "power"
                    title: "Start on login"
                    subtitle: "Launch remote desktop automatically with your session"
                    UI.Toggle {
                        enabled: RemoteDesktopService.available
                        checked: RemoteDesktopService.autoStart
                        onToggled: (v) => {
                            RemoteDesktopService.autoStart = v;
                            RemoteDesktopService.applyConfig(false);
                        }
                    }
                }
                UI.SettingRow {
                    visible: RemoteDesktopService.running
                    iconName: "globe"
                    title: "Connection Address"
                    monoSubtitle: true
                    subtitle: RemoteDesktopService.hostIp + ":" + RemoteDesktopService.port
                    UI.Button {
                        text: "Copy"
                        iconName: "copy"
                        variant: "subtle"
                        onClicked: ModuleApi.copyToClipboard(RemoteDesktopService.hostIp, "Copied connection address")
                    }
                }
                UI.SettingRow {
                    visible: RemoteDesktopService.running && VpnProxyService.tsConnected && VpnProxyService.tsSelfIp !== ""
                    iconName: "shield"
                    title: "Remote Access (Tailscale)"
                    monoSubtitle: true
                    subtitle: VpnProxyService.tsSelfIp + ":" + RemoteDesktopService.port
                    UI.Button {
                        text: "Copy"
                        iconName: "copy"
                        variant: "subtle"
                        onClicked: ModuleApi.copyToClipboard(VpnProxyService.tsSelfIp, "Copied Tailscale address")
                    }
                }
            }

            // Streaming presets
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Repeater {
                    model: [
                        { key: "low_latency",  title: "Low Latency",  meta: "25 Mbps cap",     icon: "bolt" },
                        { key: "balanced",     title: "Balanced",     meta: "Auto bitrate",    icon: "sliders" },
                        { key: "high_quality", title: "High Quality", meta: "80 Mbps • Dual",  icon: "sparkles" }
                    ]
                    delegate: UI.LargeButton {
                        required property var modelData
                        title: modelData.title
                        subtitle: modelData.meta
                        iconName: modelData.icon
                        active: RemoteDesktopService.preset === modelData.key
                        onClicked: RemoteDesktopService.applyPreset(modelData.key)
                    }
                }
            }

            // Paired devices
            UI.SectionLabel { text: "Paired devices" }
            UI.SettingGroup {
                Item {
                    Layout.fillWidth: true
                    implicitHeight: rdPairCol.implicitHeight + 24

                    ColumnLayout {
                        id: rdPairCol
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            readonly property bool hasPending: RemoteDesktopService.pendingPairings && RemoteDesktopService.pendingPairings.length > 0
                            readonly property var latestPending: hasPending ? RemoteDesktopService.pendingPairings[RemoteDesktopService.pendingPairings.length - 1] : null

                            SvgIcon {
                                sourceName: parent.hasPending ? "link" : "info"
                                iconSize: 14
                                color: parent.hasPending ? Theme.accent : Theme.textSub
                            }
                            Text {
                                Layout.fillWidth: true; Layout.minimumWidth: 0
                                text: !RemoteDesktopService.running
                                    ? "Turn on Remote Desktop above to pair a Moonlight device."
                                    : (parent.hasPending
                                        ? ("Pairing request from " + (parent.latestPending.address || parent.latestPending.name || "Moonlight") + " — enter the 4-digit PIN shown on your device")
                                        : "1. Open Moonlight and tap this PC to show a 4-digit PIN  •  2. Enter the PIN below")
                                color: parent.hasPending ? Theme.accent : Theme.textSub
                                font.family: Theme.fontSans; font.pixelSize: 11
                                font.weight: parent.hasPending ? Font.DemiBold : Font.Normal
                                elide: Text.ElideRight
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            UI.InputField {
                                id: rdPinInput
                                Layout.preferredWidth: 132
                                fieldHeight: 34
                                radius: Theme.radiusInput
                                placeholder: "4-digit PIN"
                                Component.onCompleted: inputItem.maximumLength = 4
                                enabled: RemoteDesktopService.running && !RemoteDesktopService.pairBusy
                                onAccepted: {
                                    if (text.trim().length >= 4) {
                                        RemoteDesktopService.pairDevice(text.trim());
                                        text = "";
                                    }
                                }
                            }
                            UI.Button {
                                text: RemoteDesktopService.pairBusy ? "Pairing..." : "Pair Device"
                                variant: "primary"
                                enabled: RemoteDesktopService.running && !RemoteDesktopService.pairBusy && rdPinInput.text.trim().length >= 4
                                onClicked: {
                                    RemoteDesktopService.pairDevice(rdPinInput.text.trim());
                                    rdPinInput.text = "";
                                }
                            }
                            Item { Layout.fillWidth: true }
                        }

                        Text {
                            visible: RemoteDesktopService.pairError !== "" || RemoteDesktopService.pairMessage !== ""
                            Layout.fillWidth: true; Layout.minimumWidth: 0
                            text: RemoteDesktopService.pairError !== "" ? RemoteDesktopService.pairError : RemoteDesktopService.pairMessage
                            color: RemoteDesktopService.pairError !== "" ? Theme.dangerText : Theme.ok
                            font.family: Theme.fontSans; font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                    }
                }

                Repeater {
                    model: RemoteDesktopService.pairedClients
                    delegate: UI.SettingRow {
                        required property var modelData
                        iconName: "smartphone"
                        title: modelData.name || "Moonlight Client"
                        monoSubtitle: true
                        subtitle: modelData.uuid || ""
                        UI.Button {
                            text: "Unpair"
                            variant: "subtle"
                            enabled: !RemoteDesktopService.busy
                            onClicked: RemoteDesktopService.unpairClient(modelData.uuid)
                        }
                    }
                }

                UI.SettingRow {
                    visible: RemoteDesktopService.pairedClients.length > 1
                    iconName: "trash"
                    title: "Revoke all paired devices"
                    subtitle: "Disconnect and require re-pairing for every client"
                    UI.Button {
                        text: "Revoke All"
                        variant: "danger"
                        enabled: !RemoteDesktopService.busy
                        onClicked: RemoteDesktopService.unpairAll()
                    }
                }
            }

            // Security & Virtual Display
            UI.SectionLabel { text: "Security & Virtual Display" }
            UI.SettingGroup {
                UI.SettingRow {
                    showDivider: false
                    iconName: "shield"
                    title: "Require LAN encryption"
                    subtitle: "Encrypt video and input streams on local network"
                    UI.Toggle {
                        checked: RemoteDesktopService.requireLanEncryption
                        onToggled: (v) => {
                            RemoteDesktopService.requireLanEncryption = v;
                            RemoteDesktopService.applyConfig(true);
                        }
                    }
                }
                UI.SettingRow {
                    iconName: "lock"
                    title: "Restrict Web UI to this PC"
                    subtitle: "Block remote browsers from accessing the local management port"
                    UI.Toggle {
                        checked: RemoteDesktopService.webUiLocalOnly
                        onToggled: (v) => {
                            RemoteDesktopService.webUiLocalOnly = v;
                            RemoteDesktopService.applyConfig(true);
                        }
                    }
                }
                UI.SettingRow {
                    iconName: "globe"
                    title: "UPnP port forwarding"
                    subtitle: "Automatically open router ports for internet streaming"
                    UI.Toggle {
                        checked: RemoteDesktopService.upnpEnabled
                        onToggled: (v) => {
                            RemoteDesktopService.upnpEnabled = v;
                            RemoteDesktopService.applyConfig(true);
                        }
                    }
                }
                UI.SettingRow {
                    iconName: "lock"
                    title: "Lock screen on disconnect"
                    subtitle: "Lock this desktop automatically when a remote session ends"
                    UI.Toggle {
                        checked: RemoteDesktopService.lockOnDisconnect
                        onToggled: (v) => {
                            RemoteDesktopService.lockOnDisconnect = v;
                            RemoteDesktopService.applyConfig(false);
                        }
                    }
                }
                UI.SettingRow {
                    iconName: "monitor"
                    title: "Virtual Display layout"
                    subtitle: "Configure 2nd screen position, resolution, scale & orientation"
                    UI.Button {
                        text: "Open Display"
                        variant: "secondary"
                        onClicked: root.openPageRequested("display")
                    }
                }
            }

            // Advanced streaming options
            UI.AdvancedSection {
                title: "Advanced streaming options"
                subtitle: "Encoder, capture backend, bitrate & Web UI"
                iconName: "settings"

                UI.SettingRow {
                    showDivider: false
                    iconName: "cpu"
                    title: "Video encoder"
                    subtitle: "Hardware acceleration reduces CPU load during dual-screen streaming"
                    UI.Dropdown {
                        menuRef: root.selectMenu
                        menuHost: root.menuRoot
                        minMenuWidth: 190
                        maxMenuHeight: 180
                        options: [
                            { value: "auto", label: "Auto" },
                            { value: "vaapi", label: "VAAPI (Hardware)" },
                            { value: "software", label: "Software (CPU)" }
                        ]
                        currentValue: RemoteDesktopService.encoder
                        onSelected: (val) => {
                            RemoteDesktopService.encoder = val;
                            RemoteDesktopService.preset = "custom";
                            RemoteDesktopService.applyConfig(true);
                        }
                    }
                }
                UI.SettingRow {
                    iconName: "video"
                    title: "Capture method"
                    subtitle: "Wayland screen capture backend for virtual outputs"
                    UI.Dropdown {
                        menuRef: root.selectMenu
                        menuHost: root.menuRoot
                        minMenuWidth: 180
                        maxMenuHeight: 180
                        options: [
                            { value: "wlr", label: "Wayland (wlr)" },
                            { value: "auto", label: "Auto" },
                            { value: "kms", label: "KMS" }
                        ]
                        currentValue: RemoteDesktopService.capture
                        onSelected: (val) => {
                            RemoteDesktopService.capture = val;
                            RemoteDesktopService.applyConfig(true);
                        }
                    }
                }
                UI.SettingRow {
                    iconName: "gauge"
                    title: "Max bitrate"
                    subtitle: "Upper bandwidth limit per stream"
                    UI.Dropdown {
                        menuRef: root.selectMenu
                        menuHost: root.menuRoot
                        minMenuWidth: 180
                        maxMenuHeight: 220
                        options: [
                            { value: 0, label: "Auto (Client)" },
                            { value: 20, label: "20 Mbps" },
                            { value: 40, label: "40 Mbps" },
                            { value: 80, label: "80 Mbps" },
                            { value: 120, label: "120 Mbps" }
                        ]
                        currentValue: RemoteDesktopService.maxBitrateMbps
                        onSelected: (val) => {
                            RemoteDesktopService.maxBitrateMbps = val;
                            RemoteDesktopService.preset = "custom";
                            RemoteDesktopService.applyConfig(true);
                        }
                    }
                }
                UI.SettingRow {
                    iconName: "refresh"
                    title: "Local API credentials"
                    subtitle: "Rotate the auto-generated password used to pair devices"
                    UI.Button {
                        text: "Reset Credentials"
                        variant: "subtle"
                        enabled: !RemoteDesktopService.busy
                        onClicked: RemoteDesktopService.resetCredentials()
                    }
                }
                UI.SettingRow {
                    iconName: "external-link"
                    title: "Sunshine Web UI"
                    subtitle: "Open advanced web dashboard in your browser"
                    UI.Button {
                        text: "Open Web UI"
                        variant: "subtle"
                        enabled: RemoteDesktopService.running
                        onClicked: RemoteDesktopService.openWebUi()
                    }
                }
            }
        }
    }
    }
}
