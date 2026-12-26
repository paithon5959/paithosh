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
    spacing: 10

    property var shellState: null
    property var selectMenu: null
    property var menuRoot: null
    property var _bg: null
    property var displayHost: null
    property bool spotlightActive: false
    property bool pageMatchesQuery: false
    property var matchesSpotlightFn: null

    signal openPageRequested(string page)

    function isSpotlightActive() {
        return root.spotlightActive;
    }

    function matchesSpotlight(title, subtitle, extraKeywords) {
        return root.matchesSpotlightFn ? root.matchesSpotlightFn(title, subtitle, extraKeywords) : true;
    }

    component SettingGroup: UI.SettingGroup {}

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

    readonly property var physicalMonitors: {
        const list = [];
        const details = CompositorService.monitorDetails || [];
        for (let i = 0; i < details.length; ++i) {
            if (details[i].name !== "PAITHOSH-VIRTUAL") list.push(details[i]);
        }
        if (list.length === 0) {
            list.push({ name: root.displayHost.activeMonitorName || "eDP-1", width: 1920, height: 1080, refreshRate: 60 });
        }
        return list;
    }
    readonly property var physicalMonitorNames: {
        const names = [];
        for (let i = 0; i < physicalMonitors.length; ++i) {
            if (physicalMonitors[i].name) names.push(physicalMonitors[i].name);
        }
        return names.length > 0 ? names : ["eDP-1"];
    }
    readonly property bool hasExternalPhysical: physicalMonitors.length > 1
    readonly property bool showSecondaryDisplay: hasExternalPhysical || RemoteDesktopService.virtualActive
    readonly property bool isVirtualSelected: RemoteDesktopService.virtualActive && root.displayHost.selectedDisplayKey === "__virtual__"
    readonly property bool showPendingActions: !isVirtualSelected && root.displayHost.hasPendingDisplayChanges
    readonly property string primaryName: {
        const pref = CompositorService.primaryScreenName;
        if (pref !== "" && physicalMonitorNames.indexOf(pref) !== -1) return pref;
        return physicalMonitorNames[0] || "eDP-1";
    }
    readonly property var secondaryPhysical: {
        for (let i = 0; i < physicalMonitors.length; ++i) {
            if (physicalMonitors[i].name !== primaryName) return physicalMonitors[i];
        }
        return null;
    }
    readonly property string secondaryLabel: hasExternalPhysical
        ? ((secondaryPhysical && secondaryPhysical.name) ? secondaryPhysical.name : "External")
        : "Virtual"
    readonly property string activeArrangementMode: (!hasExternalPhysical || isVirtualSelected)
        ? RemoteDesktopService.vdLayoutMode
        : CompositorService.previewMonitorMode
    readonly property string summaryText: isVirtualSelected
        ? ("Virtual • " + (RemoteDesktopService.vdResolutionMode === "auto" ? "Match Client" : (RemoteDesktopService.vdResolution.replace("x", " × ") + " • " + RemoteDesktopService.vdRefreshRate + " Hz")) + " • " + virtualScaleLabel(RemoteDesktopService.vdScale))
        : (root.displayHost.activeMonitorName + " • " + root.displayHost.draftDisplayRes + " • " + root.displayHost.draftDisplayRefreshRate + " • " + root.displayHost.draftDisplayScale.replace(" (Recommended)", ""))

    Connections {
        target: RemoteDesktopService
        function onVirtualActiveChanged() {
            if (!RemoteDesktopService.virtualActive && root.displayHost.selectedDisplayKey === "__virtual__") {
                root.displayHost.selectDisplay(root.primaryName);
            }
        }
    }

    function arrangementLabel(mode) {
        switch (mode) {
            case "extend-left": return "Extend Left";
            case "extend-up": return "Extend Above";
            case "extend-down": return "Extend Below";
            case "mirror": return "Mirror";
            case "ext-only": return "External Only";
            default: return "Extend Right";
        }
    }
    function arrangementKeyFromLabel(lbl) {
        switch (lbl) {
            case "Extend Left": return "extend-left";
            case "Extend Above": return "extend-up";
            case "Extend Below": return "extend-down";
            case "Mirror": return "mirror";
            case "External Only": return "ext-only";
            default: return "extend-right";
        }
    }
    function virtualScaleLabel(sc) {
        if (Math.abs(sc - 1.25) < 0.05) return "125%";
        if (Math.abs(sc - 1.5) < 0.05) return "150%";
        if (Math.abs(sc - 2.0) < 0.05) return "200%";
        return "100%";
    }

    // Inline spec readout & draft action bar (no layout jump on pending changes)
    RowLayout {
        Layout.fillWidth: true
        Layout.preferredHeight: 30
        spacing: 8

        Text {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            text: root.showPendingActions ? (root.summaryText + " • Draft") : root.summaryText
            color: root.showPendingActions ? Theme.accent : Theme.textSub
            font.family: Theme.fontMono
            font.pixelSize: 11
            font.weight: Font.Medium
            elide: Text.ElideRight
            Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
        }

        RowLayout {
            spacing: 6
            opacity: root.showPendingActions ? 1.0 : 0.0
            visible: opacity > 0.01
            scale: root.showPendingActions ? 1.0 : 0.96
            Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

            CtrlBtn {
                text: "Reset"
                ghost: true
                enabled: root.displayHost.hasPendingDisplayChanges
                onClicked: root.displayHost.resetDisplayDraft()
            }

            CtrlBtn {
                text: "Apply"
                iconName: "check"
                enabled: root.displayHost.hasPendingDisplayChanges
                onClicked: root.displayHost.applyDisplayChange()
            }
        }
    }

    // 1. Compact Live Monitor Stage
    SettingGroup {
        Item {
            Layout.fillWidth: true
            implicitHeight: 168
            clip: true

            Item {
                id: monitorStage
                anchors.fill: parent
                anchors.margins: 12

                readonly property bool dualMode: root.showSecondaryDisplay
                readonly property string mode: root.activeArrangementMode
                readonly property bool isVert: dualMode && (mode === "extend-up" || mode === "extend-down")
                readonly property bool isMirror: dualMode && (mode === "mirror")
                readonly property real pW: !dualMode
                    ? (root.displayHost.draftDisplayOrient === "Portrait" ? 80 : Math.min(width - 24, 224))
                    : ((!root.isVirtualSelected && root.displayHost.draftDisplayOrient === "Portrait") ? 66 : (isVert ? 138 : 156))
                readonly property real pH: !dualMode
                    ? (root.displayHost.draftDisplayOrient === "Portrait" ? Math.min(height - 4, 138) : Math.min(height - 8, 126))
                    : ((!root.isVirtualSelected && root.displayHost.draftDisplayOrient === "Portrait") ? 108 : (isVert ? 64 : 94))
                readonly property real sW: (root.isVirtualSelected && RemoteDesktopService.vdOrientation === "portrait") ? 58 : (isVert ? 126 : 130)
                readonly property real sH: (root.isVirtualSelected && RemoteDesktopService.vdOrientation === "portrait") ? 96 : (isVert ? 58 : 78)
                readonly property real gap: 10
                readonly property real totalW: !dualMode ? pW : (isMirror ? Math.max(pW, sW) + 14 : (isVert ? Math.max(pW, sW) : (pW + gap + sW)))
                readonly property real totalH: !dualMode ? pH : (isMirror ? Math.max(pH, sH) + 12 : (isVert ? (pH + gap + sH) : Math.max(pH, sH)))
                readonly property real baseX: Math.round((width - totalW) / 2)
                readonly property real baseY: Math.round((height - totalH) / 2)

                // Primary Monitor Card
                Rectangle {
                    id: displayMonitorFrame
                    readonly property bool selected: !root.isVirtualSelected && (root.displayHost.activeMonitorName === root.primaryName || !root.hasExternalPhysical)
                    x: !monitorStage.dualMode
                        ? Math.round((monitorStage.width - width) / 2)
                        : (monitorStage.mode === "extend-left"
                            ? (monitorStage.baseX + monitorStage.sW + monitorStage.gap)
                            : (monitorStage.isVert ? Math.round((monitorStage.width - width) / 2) : monitorStage.baseX))
                    y: !monitorStage.dualMode
                        ? Math.round((monitorStage.height - height) / 2)
                        : (monitorStage.mode === "extend-up"
                            ? (monitorStage.baseY + monitorStage.sH + monitorStage.gap)
                            : (monitorStage.isVert ? monitorStage.baseY : Math.round((monitorStage.height - height) / 2)))
                    width: monitorStage.pW
                    height: monitorStage.pH
                    radius: Math.max(6, Math.min(12, CompositorService.cornerRounding * 0.45))
                    color: Theme.cardBg
                    border.width: selected ? 2 : 1
                    border.color: selected ? Theme.accent : Theme.borderSubtle
                    clip: true
                    scale: priMouse.pressed ? 0.97 : 1.0
                    z: selected ? 2 : 1

                    Behavior on x { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                    Behavior on y { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                    Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                    Behavior on height { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                    ThemeGradientFill {
                        anchors.fill: parent
                        cornerRadius: parent.radius
                        enabled: Theme.surfaceGradientEnabled
                        color1: Theme.surfaceBg
                        colorMid: Theme.surfaceBgMid
                        color2: Theme.surfaceBg2
                        angle: Theme.gradientAngle
                    }

                    Image {
                        anchors.fill: parent
                        source: root._bg ? root._bg.currentWallpaperPreviewUrl : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true; smooth: true
                        sourceSize.width: 480; sourceSize.height: 270
                        opacity: (!Theme.wallpapersDisabled && status === Image.Ready) ? 0.85 : 0.0
                        visible: opacity > 0.002
                    }

                    Rectangle {
                        id: displayPreviewIsland
                        readonly property bool isBottomPreview: (root.shellState ? root.shellState.barPosition : root.displayHost.barPosition) === "bottom"
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: isBottomPreview ? (parent.height - height - 5) : 5
                        width: Math.min(parent.width - 16, 62)
                        height: 9; radius: 4.5
                        color: Theme.pillBg
                        border.width: 1; border.color: Theme.borderSubtle
                    }

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 3
                        Rectangle {
                            Layout.alignment: Qt.AlignHCenter
                            height: 20; radius: 6; width: priLbl.implicitWidth + 14; clip: true
                            color: Qt.rgba(Theme.pillBg.r, Theme.pillBg.g, Theme.pillBg.b, 0.84)
                            border.width: 1; border.color: Theme.borderSubtle
                            Text {
                                id: priLbl
                                anchors.centerIn: parent
                                text: "1 • " + root.primaryName
                                color: Theme.text
                                font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.DemiBold
                            }
                        }
                        Rectangle {
                            Layout.alignment: Qt.AlignHCenter
                            height: 15; radius: 4; width: priTag.implicitWidth + 10; clip: true
                            color: Qt.rgba(Theme.pillBg.r, Theme.pillBg.g, Theme.pillBg.b, 0.68)
                            Text {
                                id: priTag
                                anchors.centerIn: parent
                                text: "Primary"
                                color: Theme.textSub
                                font.family: Theme.fontSans; font.pixelSize: 9; font.weight: Font.Medium
                            }
                        }
                    }

                    MouseArea {
                        id: priMouse
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.displayHost.selectDisplay(root.primaryName)
                    }
                }

                // Secondary Display Card (external physical monitor OR active Moonlight virtual display)
                Rectangle {
                    id: secondaryMonitorFrame
                    visible: opacity > 0.01
                    opacity: monitorStage.dualMode ? 1.0 : 0.0
                    readonly property bool selected: root.hasExternalPhysical
                        ? (!root.isVirtualSelected && root.secondaryPhysical && root.displayHost.activeMonitorName === root.secondaryPhysical.name)
                        : root.isVirtualSelected
                    x: monitorStage.mode === "extend-left"
                        ? monitorStage.baseX
                        : (monitorStage.isMirror
                            ? (displayMonitorFrame.x + 14)
                            : (monitorStage.isVert
                                ? Math.round((monitorStage.width - width) / 2)
                                : (monitorStage.baseX + monitorStage.pW + monitorStage.gap)))
                    y: monitorStage.mode === "extend-up"
                        ? monitorStage.baseY
                        : (monitorStage.mode === "extend-down"
                            ? (monitorStage.baseY + monitorStage.pH + monitorStage.gap)
                            : (monitorStage.isMirror
                                ? (displayMonitorFrame.y + 12)
                                : Math.round((monitorStage.height - height) / 2)))
                    width: monitorStage.sW
                    height: monitorStage.sH
                    radius: Math.max(6, Math.min(12, CompositorService.cornerRounding * 0.45))
                    color: selected ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.12) : Theme.surfaceRaised
                    border.width: selected ? 2 : 1
                    border.color: selected ? Theme.accent : Theme.borderSubtle
                    clip: true
                    scale: secMouse.pressed ? 0.97 : 1.0
                    z: selected ? 2 : 1

                    Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    Behavior on x { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                    Behavior on y { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                    Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                    Behavior on height { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 2
                        width: parent.width - 12
                        SvgIcon {
                            Layout.alignment: Qt.AlignHCenter
                            sourceName: root.hasExternalPhysical ? "monitor" : "tablet"
                            iconSize: 14
                            color: secondaryMonitorFrame.selected ? Theme.accent : Theme.textSub
                        }
                        Text {
                            Layout.fillWidth: true; Layout.minimumWidth: 0
                            horizontalAlignment: Text.AlignHCenter
                            text: "2 • " + root.secondaryLabel
                            color: Theme.text
                            font.family: Theme.fontMono; font.pixelSize: 9; font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        Text {
                            Layout.fillWidth: true; Layout.minimumWidth: 0
                            horizontalAlignment: Text.AlignHCenter
                            visible: !root.hasExternalPhysical
                            text: RemoteDesktopService.virtualActive ? "Moonlight" : "Standby"
                            color: RemoteDesktopService.virtualActive ? Theme.accent : Theme.textMuted
                            font.family: Theme.fontSans; font.pixelSize: 9
                            elide: Text.ElideRight
                        }
                    }

                    MouseArea {
                        id: secMouse
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (root.hasExternalPhysical && root.secondaryPhysical) {
                                root.displayHost.selectDisplay(root.secondaryPhysical.name);
                            } else {
                                root.displayHost.selectDisplay("__virtual__");
                            }
                        }
                    }
                }
            }
        }

        // Dual / Virtual inline arrangement footer inside the stage card
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: root.showSecondaryDisplay ? 44 : 0
            opacity: root.showSecondaryDisplay ? 1.0 : 0.0
            visible: Layout.preferredHeight > 0.5
            color: Qt.rgba(Theme.pillBg.r, Theme.pillBg.g, Theme.pillBg.b, 0.38)
            clip: true
            Behavior on Layout.preferredHeight { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

            Rectangle {
                anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                height: 1; color: Theme.borderSubtle
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 14; anchors.rightMargin: 12
                spacing: 10

                Text {
                    Layout.fillWidth: true; Layout.minimumWidth: 0
                    text: "Click a display above to configure it"
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    elide: Text.ElideRight
                }

                Text {
                    text: "Arrangement"
                    color: Theme.textSub
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                }

                CtrlSelect {
                    Layout.preferredWidth: 144
                    options: root.isVirtualSelected
                        ? ["Extend Right", "Extend Left", "Extend Above", "Extend Below", "Mirror"]
                        : ["Extend Right", "Extend Left", "Extend Above", "Extend Below", "Mirror", "External Only"]
                    currentText: root.arrangementLabel(root.activeArrangementMode)
                    onSelected: (v) => {
                        if (root.isVirtualSelected) {
                            RemoteDesktopService.vdLayoutMode = root.arrangementKeyFromLabel(v);
                            RemoteDesktopService.applyConfig(false);
                        } else {
                            CompositorService.applyMonitorLayout(root.arrangementKeyFromLabel(v));
                        }
                    }
                }
            }
        }
    }

    // 2. Compact Brightness Strip (built-in panel only)
    SettingGroup {
        visible: !root.isVirtualSelected && root.displayHost.activeMonitorName.indexOf("eDP") === 0
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 14
            Layout.rightMargin: 14
            Layout.topMargin: 10
            Layout.bottomMargin: 10
            spacing: 12

            SvgIcon {
                sourceName: "sun"
                iconSize: 16
                color: Theme.textSub
            }

            Text {
                text: "Brightness"
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: 12
                font.weight: Font.Medium
            }

            CtrlSlider {
                Layout.fillWidth: true
                fillSlider: true
                from: 10; to: 100
                value: BrightnessService.brightnessPct
                unit: "%"
                onMoved: (v) => BrightnessService.setBrightness(v, false)
            }
        }
    }

    // 3. Scale & Layout (Option B: clean inline rows with dropdowns + Hyprland-valid scaling)
    SettingGroup {
        visible: !root.isVirtualSelected

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0

            // Scale
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 14; Layout.rightMargin: 14
                Layout.topMargin: 10; Layout.bottomMargin: 10
                spacing: 12

                Text {
                    Layout.fillWidth: true; Layout.minimumWidth: 0
                    text: "Scale"
                    color: Theme.text
                    font.family: Theme.fontSans; font.pixelSize: 12; font.weight: Font.Medium
                    elide: Text.ElideRight
                }

                CtrlSelect {
                    Layout.preferredWidth: 196
                    options: root.displayHost.displayScaleOptions
                    currentText: root.displayHost.draftDisplayScale
                    onSelected: (v) => { root.displayHost.draftDisplayScale = v; }
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: Theme.borderSubtle }

            // Resolution
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 14; Layout.rightMargin: 14
                Layout.topMargin: 10; Layout.bottomMargin: 10
                spacing: 12

                Text {
                    Layout.fillWidth: true; Layout.minimumWidth: 0
                    text: "Resolution"
                    color: Theme.text
                    font.family: Theme.fontSans; font.pixelSize: 12; font.weight: Font.Medium
                    elide: Text.ElideRight
                }

                CtrlSelect {
                    Layout.preferredWidth: 196
                    options: root.displayHost.displayResOptions
                    currentText: root.displayHost.draftDisplayRes
                    onSelected: (v) => {
                        root.displayHost.draftDisplayRes = v;
                        root.displayHost.updateRefreshOptionsForRes(v, 0, true);
                        root.displayHost.updateScaleOptionsForRes(v, true);
                    }
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: Theme.borderSubtle }

            // Refresh rate
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 14; Layout.rightMargin: 14
                Layout.topMargin: 10; Layout.bottomMargin: 10
                spacing: 12

                Text {
                    Layout.fillWidth: true; Layout.minimumWidth: 0
                    text: "Refresh rate"
                    color: Theme.text
                    font.family: Theme.fontSans; font.pixelSize: 12; font.weight: Font.Medium
                    elide: Text.ElideRight
                }

                CtrlSelect {
                    Layout.preferredWidth: 196
                    options: root.displayHost.displayRefreshOptions
                    currentText: root.displayHost.draftDisplayRefreshRate
                    onSelected: (v) => { root.displayHost.draftDisplayRefreshRate = v; }
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: Theme.borderSubtle }

            // Orientation
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 14; Layout.rightMargin: 14
                Layout.topMargin: 10; Layout.bottomMargin: 10
                spacing: 12

                Text {
                    Layout.fillWidth: true; Layout.minimumWidth: 0
                    text: "Orientation"
                    color: Theme.text
                    font.family: Theme.fontSans; font.pixelSize: 12; font.weight: Font.Medium
                    elide: Text.ElideRight
                }

                CtrlSelect {
                    Layout.preferredWidth: 196
                    options: ["Landscape", "Portrait"]
                    currentText: root.displayHost.draftDisplayOrient
                    onSelected: (v) => { root.displayHost.draftDisplayOrient = v; }
                }
            }

            // Primary screen selector (only shown when 2+ physical monitors are connected)
            Rectangle {
                Layout.fillWidth: true
                height: 1
                color: Theme.borderSubtle
                visible: root.hasExternalPhysical
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 14; Layout.rightMargin: 14
                Layout.topMargin: 10; Layout.bottomMargin: 10
                spacing: 12
                visible: root.hasExternalPhysical

                Text {
                    Layout.fillWidth: true; Layout.minimumWidth: 0
                    text: "Primary display"
                    color: Theme.text
                    font.family: Theme.fontSans; font.pixelSize: 12; font.weight: Font.Medium
                    elide: Text.ElideRight
                }

                CtrlSelect {
                    Layout.preferredWidth: 196
                    options: root.physicalMonitorNames
                    currentText: root.primaryName
                    onSelected: (v) => CompositorService.setPrimaryScreen(v)
                }
            }
        }
    }

    // 4. Virtual Display (Remote Desktop 2nd Screen) Settings
    SettingGroup {
        visible: root.isVirtualSelected

        ColumnLayout {
            Layout.fillWidth: true
            Layout.margins: 14
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                ColumnLayout {
                    Layout.fillWidth: true; Layout.minimumWidth: 0
                    spacing: 2
                    Text {
                        Layout.fillWidth: true; Layout.minimumWidth: 0
                        text: "Virtual display"
                        color: Theme.text
                        font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    Text {
                        Layout.fillWidth: true; Layout.minimumWidth: 0
                        text: RemoteDesktopService.virtualActive
                            ? ("Active • " + (RemoteDesktopService.virtualMode || "Connected"))
                            : "Standby — created automatically when Moonlight connects"
                        color: Theme.textSub
                        font.family: Theme.fontSans; font.pixelSize: 11
                        elide: Text.ElideRight
                    }
                }
                CtrlBtn {
                    text: "Remote Settings"
                    ghost: true
                    onClicked: root.openPageRequested("accessibility")
                }
            }

            GridLayout {
                Layout.fillWidth: true
                columns: 2
                columnSpacing: 12
                rowSpacing: 10

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 5
                    Text {
                        text: "Resolution mode"
                        color: Theme.textSub
                        font.family: Theme.fontSans; font.pixelSize: 11
                    }
                    CtrlSelect {
                        Layout.fillWidth: true
                        options: ["Match client (Auto)", "Fixed resolution"]
                        currentText: RemoteDesktopService.vdResolutionMode === "fixed" ? "Fixed resolution" : "Match client (Auto)"
                        onSelected: (v) => {
                            RemoteDesktopService.vdResolutionMode = (v === "Fixed resolution") ? "fixed" : "auto";
                            RemoteDesktopService.applyConfig(false);
                        }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 5
                    Text {
                        text: "Scale"
                        color: Theme.textSub
                        font.family: Theme.fontSans; font.pixelSize: 11
                    }
                    CtrlSelect {
                        Layout.fillWidth: true
                        options: ["100%", "125%", "150%", "200%"]
                        currentText: root.virtualScaleLabel(RemoteDesktopService.vdScale)
                        onSelected: (v) => {
                            const n = parseFloat(v);
                            RemoteDesktopService.vdScale = isNaN(n) ? 1.0 : (n / 100.0);
                            RemoteDesktopService.applyConfig(false);
                        }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 5
                    Text {
                        text: "Orientation"
                        color: Theme.textSub
                        font.family: Theme.fontSans; font.pixelSize: 11
                    }
                    CtrlSelect {
                        Layout.fillWidth: true
                        options: ["Landscape", "Portrait"]
                        currentText: RemoteDesktopService.vdOrientation === "portrait" ? "Portrait" : "Landscape"
                        onSelected: (v) => {
                            RemoteDesktopService.vdOrientation = (v === "Portrait") ? "portrait" : "landscape";
                            RemoteDesktopService.applyConfig(false);
                        }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 5
                    visible: RemoteDesktopService.vdResolutionMode === "fixed"
                    Text {
                        text: "Virtual resolution"
                        color: Theme.textSub
                        font.family: Theme.fontSans; font.pixelSize: 11
                    }
                    CtrlSelect {
                        Layout.fillWidth: true
                        options: ["2560 × 1440", "1920 × 1200", "1920 × 1080", "1600 × 900", "1280 × 720"]
                        currentText: RemoteDesktopService.vdResolution.replace("x", " × ")
                        onSelected: (v) => {
                            RemoteDesktopService.vdResolution = v.replace(" × ", "x");
                            RemoteDesktopService.applyConfig(false);
                        }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 5
                    visible: RemoteDesktopService.vdResolutionMode === "fixed"
                    Text {
                        text: "Virtual refresh rate"
                        color: Theme.textSub
                        font.family: Theme.fontSans; font.pixelSize: 11
                    }
                    CtrlSelect {
                        Layout.fillWidth: true
                        options: ["30 Hz", "60 Hz", "90 Hz", "120 Hz"]
                        currentText: RemoteDesktopService.vdRefreshRate + " Hz"
                        onSelected: (v) => {
                            RemoteDesktopService.vdRefreshRate = parseInt(v, 10) || 60;
                            RemoteDesktopService.applyConfig(false);
                        }
                    }
                }
            }
        }
    }
}
