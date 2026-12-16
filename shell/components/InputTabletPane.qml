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
    property bool paneVisible: false
    property bool _holdingPenWatch: false
    property bool _holdingHotplugWatch: false

    // Plugins & Filters collapsible dropdown state
    property bool pluginsDropdownOpen: false
    property string pluginsSubTab: "filters" // "filters" | "manager"
    property string selectedFilterPath: ""
    property string pluginSearchQuery: ""

    // Pen key capture & Profile UI state
    property string capturingBindingSlot: "" // "" | "TipButton" | "EraserButton" | "PenButton0" | "PenButton1"
    property string profileNameInput: "osu-default"
    property bool pasteImportOpen: false
    property string pasteImportText: ""
    property bool showOsuPlayfield: false
    property bool analyzePanelOpen: TabletService.analyzeRecording || TabletService.analyzeSampleCount > 0

    readonly property var draftProfile: TabletService.activeProfile()
    readonly property var draftTabletInfo: TabletService.activeTablet()
    readonly property var absCfg: (draftProfile && draftProfile.AbsoluteModeSettings) ? draftProfile.AbsoluteModeSettings : ({})
    readonly property var dispArea: absCfg.Display || ({ Width: 1920, Height: 1080, X: 960, Y: 540, Rotation: 0 })
    readonly property var tabArea: absCfg.Tablet || ({ Width: 80, Height: 45, X: 60, Y: 38, Rotation: 0 })
    readonly property var relCfg: (draftProfile && draftProfile.RelativeModeSettings) ? draftProfile.RelativeModeSettings : ({ XSensitivity: 10, YSensitivity: 10, RelativeRotation: 0, RelativeResetDelay: "00:00:00.1000000" })
    readonly property var bindingsCfg: (draftProfile && draftProfile.Bindings) ? draftProfile.Bindings : ({})
    readonly property string outputModePath: (draftProfile && draftProfile.OutputMode && draftProfile.OutputMode.Path) ? draftProfile.OutputMode.Path : "OpenTabletDriver.Desktop.Output.AbsoluteMode"
    readonly property bool isRelativeMode: outputModePath.indexOf("RelativeMode") !== -1

    readonly property real tabletPhysW: (draftTabletInfo && draftTabletInfo.widthMm > 0) ? draftTabletInfo.widthMm : Math.max(120, Number(tabArea.Width || 80) * 1.5)
    readonly property real tabletPhysH: (draftTabletInfo && draftTabletInfo.heightMm > 0) ? draftTabletInfo.heightMm : Math.max(75, Number(tabArea.Height || 45) * 1.5)
    readonly property real activeMonW: (CompositorService.monitorDetails && CompositorService.monitorDetails.length > 0 && Number(CompositorService.monitorDetails[0].width) > 0)
        ? Number(CompositorService.monitorDetails[0].width)
        : Number(dispArea.Width || 1920)
    readonly property real activeMonH: (CompositorService.monitorDetails && CompositorService.monitorDetails.length > 0 && Number(CompositorService.monitorDetails[0].height) > 0)
        ? Number(CompositorService.monitorDetails[0].height)
        : Number(dispArea.Height || 1080)
    readonly property real displayAspect: activeMonW / Math.max(1, activeMonH)
    readonly property bool tabletConnected: TabletService.otdInstalled && TabletService.daemonRunning && TabletService.tablets.length > 0
    readonly property bool lockUsableTablet: TabletService.draftSettings ? Boolean(TabletService.draftSettings.LockUsableAreaTablet) : true
    readonly property bool lockAspectRatio: absCfg.LockAspectRatio !== false
    readonly property bool clampOutside: absCfg.EnableClipping !== false
    readonly property bool ignoreOutside: Boolean(absCfg.EnableAreaLimiting)

    // Combined filter list from profile + discovered plugin schemas
    readonly property var availableFilters: {
        const list = [];
        const seen = {};
        const profFilters = (draftProfile && Array.isArray(draftProfile.Filters)) ? draftProfile.Filters : [];
        for (let i = 0; i < profFilters.length; ++i) {
            const f = profFilters[i];
            if (!f || !f.Path) continue;
            seen[f.Path] = true;
            const sch = TabletService.filterSchemas[f.Path];
            list.push({
                path: f.Path,
                name: sch ? sch.pluginName : f.Path.split(".").pop(),
                enabled: Boolean(f.Enable),
                settings: f.Settings || []
            });
        }
        const schMap = TabletService.filterSchemas || ({});
        const keys = Object.keys(schMap);
        for (let j = 0; j < keys.length; ++j) {
            const k = keys[j];
            if (seen[k]) continue;
            const sch = schMap[k];
            const defSettings = [];
            const props = (sch && Array.isArray(sch.properties)) ? sch.properties : [];
            for (let p = 0; p < props.length; ++p) {
                if (props[p].defaultValue !== null && props[p].defaultValue !== undefined) {
                    defSettings.push({ Property: props[p].property, Value: props[p].defaultValue });
                }
            }
            list.push({
                path: k,
                name: sch ? sch.pluginName : k.split(".").pop(),
                enabled: false,
                settings: defSettings
            });
        }
        return list;
    }

    function _syncPenWatch() {
        const want = Boolean(root.paneVisible && TabletService.daemonRunning && TabletService.tablets.length > 0);
        if (want === root._holdingPenWatch) return;
        root._holdingPenWatch = want;
        if (want) TabletService.acquirePenWatch();
        else TabletService.releasePenWatch();
    }

    function _syncHotplugWatch() {
        const want = Boolean(root.paneVisible && TabletService.otdInstalled && TabletService.daemonRunning);
        if (want === root._holdingHotplugWatch) return;
        root._holdingHotplugWatch = want;
        if (want) TabletService.acquireHotplugWatch();
        else TabletService.releaseHotplugWatch();
    }

    Component.onCompleted: {
        TabletService.refreshStatus();
        _syncPenWatch();
        _syncHotplugWatch();
    }
    Component.onDestruction: {
        if (root._holdingPenWatch) {
            root._holdingPenWatch = false;
            TabletService.releasePenWatch();
        }
        if (root._holdingHotplugWatch) {
            root._holdingHotplugWatch = false;
            TabletService.releaseHotplugWatch();
        }
    }
    onPaneVisibleChanged: {
        if (paneVisible) TabletService.refreshStatus();
        _syncPenWatch();
        _syncHotplugWatch();
    }

    Connections {
        target: TabletService
        function onDaemonRunningChanged() { root._syncPenWatch(); root._syncHotplugWatch(); }
        function onOtdInstalledChanged() { root._syncHotplugWatch(); }
        function onTabletsChanged() { root._syncPenWatch(); }
    }

    onAvailableFiltersChanged: {
        if (selectedFilterPath === "" && availableFilters.length > 0) {
            selectedFilterPath = availableFilters[0].path;
        }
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

    function _fmtExact(val, maxDec) {
        const n = Number(val);
        if (isNaN(n)) return "0";
        const lim = maxDec !== undefined ? maxDec : 6;
        return String(Number(n.toFixed(lim)));
    }

    function _setTabletArea(w, h, x, y, rot, recordUndo) {
        TabletService.mutateActiveProfile((prof, rootSettings) => {
            if (!prof.AbsoluteModeSettings) prof.AbsoluteModeSettings = {};
            const a = prof.AbsoluteModeSettings;
            const lockUse = Boolean(rootSettings.LockUsableAreaTablet);
            let nw = Math.max(2.0, Number(w) || 2.0);
            let nh = Math.max(2.0, Number(h) || 2.0);
            if (lockUse) {
                nw = Math.min(nw, root.tabletPhysW);
                nh = Math.min(nh, root.tabletPhysH);
            }
            let nx = Number(x);
            let ny = Number(y);
            if (lockUse) {
                nx = Math.max(nw / 2, Math.min(root.tabletPhysW - nw / 2, nx));
                ny = Math.max(nh / 2, Math.min(root.tabletPhysH - nh / 2, ny));
            }
            a.Display = {
                Width: Math.round(root.activeMonW),
                Height: Math.round(root.activeMonH),
                X: Math.round(root.activeMonW / 2),
                Y: Math.round(root.activeMonH / 2),
                Rotation: 0
            };
            a.Tablet = {
                Width: Math.round(nw * 1000000) / 1000000,
                Height: Math.round(nh * 1000000) / 1000000,
                X: Math.round(nx * 1000000) / 1000000,
                Y: Math.round(ny * 1000000) / 1000000,
                Rotation: Math.round((Number(rot) || 0) * 10000) / 10000
            };
        }, recordUndo);
    }

    function _matchDisplayRatio() {
        let nw = Math.max(5.0, Number(root.tabArea.Width || 45));
        let nh = nw / root.displayAspect;
        if (root.lockUsableTablet) {
            if (nw > root.tabletPhysW) { nw = root.tabletPhysW; nh = nw / root.displayAspect; }
            if (nh > root.tabletPhysH) { nh = root.tabletPhysH; nw = nh * root.displayAspect; }
        }
        root._setTabletArea(nw, nh, root.tabArea.X, root.tabArea.Y, root.tabArea.Rotation, true);
    }

    function _outputModeLabel(path) {
        if (!path) return "Absolute Mode";
        if (path.indexOf("RelativeMode") !== -1) return "Relative Mode";
        if (path.indexOf("LinuxArtistMode") !== -1) return "Artist Mode";
        return "Absolute Mode";
    }

    function _bindingLabel(b) {
        if (!b) return "Disabled";
        const path = String(b.Path || "");
        const st = Array.isArray(b.Settings) ? b.Settings : [];
        let val = "";
        for (let i = 0; i < st.length; ++i) {
            if (st[i] && st[i].Property === "Binding") { val = String(st[i].Value || ""); break; }
            if (st[i] && st[i].Property === "Key") { val = String(st[i].Value || ""); break; }
            if (st[i] && st[i].Property === "Button") { val = String(st[i].Value || ""); break; }
            if (st[i] && st[i].Property === "Direction") { val = String(st[i].Value || ""); break; }
        }
        if (path.indexOf("AdaptiveBinding") !== -1) return "Adaptive: " + (val || "Tip");
        if (path.indexOf("MouseScrollBinding") !== -1) return "Scroll: " + (val || "Up");
        if (path.indexOf("MouseBinding") !== -1) return "Mouse: " + (val || "Left");
        if (path.indexOf("KeyBinding") !== -1 && path.indexOf("Multi") === -1) return "Key: " + (val || "None");
        if (path.indexOf("LinuxArtistMode") !== -1) return "Artist Mode" + (val ? (": " + val) : "");
        const shortName = path.split(".").pop() || "Custom";
        return val ? (shortName + ": " + val) : shortName;
    }

    function _isKeyBinding(b) {
        return Boolean(b && String(b.Path || "").endsWith(".KeyBinding"));
    }

    function _applyBindingPreset(slot, kind, argVal) {
        let obj = null;
        if (kind === "disabled") obj = null;
        else if (kind === "adaptive") obj = { Path: "OpenTabletDriver.Desktop.Binding.AdaptiveBinding", Settings: [{ Property: "Binding", Value: argVal }], Enable: true };
        else if (kind === "mouse") obj = { Path: "OpenTabletDriver.Desktop.Binding.MouseBinding", Settings: [{ Property: "Button", Value: argVal }], Enable: true };
        else if (kind === "scroll") obj = { Path: "OpenTabletDriver.Desktop.Binding.MouseScrollBinding", Settings: [{ Property: "Direction", Value: argVal }], Enable: true };
        else if (kind === "artist") obj = { Path: "OpenTabletDriver.Desktop.Binding.LinuxArtistMode.LinuxArtistModeButtonBinding", Settings: [{ Property: "Button", Value: argVal }], Enable: true };
        else if (kind === "key") obj = { Path: "OpenTabletDriver.Desktop.Binding.KeyBinding", Settings: [{ Property: "Key", Value: argVal || "Z" }], Enable: true };

        TabletService.mutateActiveProfile((prof) => {
            if (!prof.Bindings) prof.Bindings = {};
            if (slot === "TipButton") prof.Bindings.TipButton = obj;
            else if (slot === "EraserButton") prof.Bindings.EraserButton = obj;
            else if (slot === "PenButton0" || slot === "PenButton1") {
                if (!Array.isArray(prof.Bindings.PenButtons)) prof.Bindings.PenButtons = [null, null];
                const idx = slot === "PenButton0" ? 0 : 1;
                while (prof.Bindings.PenButtons.length <= idx) prof.Bindings.PenButtons.push(null);
                prof.Bindings.PenButtons[idx] = obj;
            }
        }, true);
    }

    function _qtKeyToOtdKey(ev) {
        const k = ev.key;
        if (k >= Qt.Key_A && k <= Qt.Key_Z) return String.fromCharCode(65 + (k - Qt.Key_A));
        if (k >= Qt.Key_0 && k <= Qt.Key_9) return "D" + String.fromCharCode(48 + (k - Qt.Key_0));
        if (k >= Qt.Key_F1 && k <= Qt.Key_F12) return "F" + (1 + (k - Qt.Key_F1));
        const map = {};
        map[Qt.Key_Space] = "Space";
        map[Qt.Key_Return] = "Enter";
        map[Qt.Key_Enter] = "Enter";
        map[Qt.Key_Tab] = "Tab";
        map[Qt.Key_Backspace] = "Back";
        map[Qt.Key_Shift] = "LeftShift";
        map[Qt.Key_Control] = "LeftControl";
        map[Qt.Key_Alt] = "LeftAlt";
        map[Qt.Key_Comma] = "OemComma";
        map[Qt.Key_Period] = "OemPeriod";
        map[Qt.Key_Slash] = "OemQuestion";
        map[Qt.Key_Semicolon] = "OemSemicolon";
        map[Qt.Key_Minus] = "OemMinus";
        map[Qt.Key_Equal] = "OemPlus";
        return map[k] || (ev.text ? ev.text.toUpperCase() : "Z");
    }

    function _openBindingMenu(anchorItem, slot, currentBinding) {
        const defaultAdap = slot === "TipButton" ? "Tip" : (slot === "EraserButton" ? "Eraser" : (slot === "PenButton0" ? "Button 1" : "Button 2"));
        const items = [
            { text: "Disabled", checked: !currentBinding, action: () => root._applyBindingPreset(slot, "disabled", "") },
            { text: "Adaptive: " + defaultAdap, action: () => root._applyBindingPreset(slot, "adaptive", defaultAdap) },
            { separator: true },
            { text: "Mouse Left", action: () => root._applyBindingPreset(slot, "mouse", "Left") },
            { text: "Mouse Right", action: () => root._applyBindingPreset(slot, "mouse", "Right") },
            { text: "Mouse Middle", action: () => root._applyBindingPreset(slot, "mouse", "Middle") },
            { text: "Mouse Back", action: () => root._applyBindingPreset(slot, "mouse", "Backward") },
            { text: "Mouse Forward", action: () => root._applyBindingPreset(slot, "mouse", "Forward") },
            { text: "Mouse Scroll Up", action: () => root._applyBindingPreset(slot, "scroll", "Up") },
            { text: "Mouse Scroll Down", action: () => root._applyBindingPreset(slot, "scroll", "Down") },
            { separator: true },
            { text: "Artist Mode", action: () => root._applyBindingPreset(slot, "artist", slot === "TipButton" ? "Pen Tip" : "Stylus Button 1") },
            {
                text: "Key Binding (Single Key)...",
                action: () => {
                    root._applyBindingPreset(slot, "key", "Z");
                    root.capturingBindingSlot = slot;
                    keyCaptureScope.forceActiveFocus();
                }
            }
        ];
        root._openSelectMenu(anchorItem, items, 220, 340);
    }

    function _getFilterEntry(path) {
        const prof = root.draftProfile;
        if (!prof || !Array.isArray(prof.Filters)) return null;
        for (let i = 0; i < prof.Filters.length; ++i) {
            if (prof.Filters[i] && prof.Filters[i].Path === path) return prof.Filters[i];
        }
        return null;
    }

    function _getFilterPropVal(path, propName, fallbackVal) {
        const entry = _getFilterEntry(path);
        if (entry && Array.isArray(entry.Settings)) {
            for (let i = 0; i < entry.Settings.length; ++i) {
                if (entry.Settings[i] && entry.Settings[i].Property === propName) {
                    return entry.Settings[i].Value;
                }
            }
        }
        return fallbackVal !== undefined && fallbackVal !== null ? fallbackVal : "";
    }

    function _setFilterEnabled(path, enabled) {
        TabletService.mutateActiveProfile((prof) => {
            if (!Array.isArray(prof.Filters)) prof.Filters = [];
            let found = null;
            for (let i = 0; i < prof.Filters.length; ++i) {
                if (prof.Filters[i] && prof.Filters[i].Path === path) { found = prof.Filters[i]; break; }
            }
            if (!found) {
                const sch = TabletService.filterSchemas[path];
                const defs = [];
                if (sch && Array.isArray(sch.properties)) {
                    for (let p = 0; p < sch.properties.length; ++p) {
                        if (sch.properties[p].defaultValue !== null && sch.properties[p].defaultValue !== undefined) {
                            defs.push({ Property: sch.properties[p].property, Value: sch.properties[p].defaultValue });
                        }
                    }
                }
                found = { Path: path, Settings: defs, Enable: Boolean(enabled) };
                prof.Filters.push(found);
            } else {
                found.Enable = Boolean(enabled);
            }
        }, true);
    }

    function _setFilterPropVal(path, propName, val) {
        TabletService.mutateActiveProfile((prof) => {
            if (!Array.isArray(prof.Filters)) prof.Filters = [];
            let found = null;
            for (let i = 0; i < prof.Filters.length; ++i) {
                if (prof.Filters[i] && prof.Filters[i].Path === path) { found = prof.Filters[i]; break; }
            }
            if (!found) {
                found = { Path: path, Settings: [], Enable: false };
                prof.Filters.push(found);
            }
            if (!Array.isArray(found.Settings)) found.Settings = [];
            let updated = false;
            for (let j = 0; j < found.Settings.length; ++j) {
                if (found.Settings[j] && found.Settings[j].Property === propName) {
                    found.Settings[j].Value = val;
                    updated = true;
                    break;
                }
            }
            if (!updated) found.Settings.push({ Property: propName, Value: val });
        }, true);
    }

    FocusScope {
        id: keyCaptureScope
        width: 0; height: 0
        focus: root.capturingBindingSlot !== ""
        Keys.onPressed: (ev) => {
            if (root.capturingBindingSlot === "") return;
            if (ev.key === Qt.Key_Escape) {
                root.capturingBindingSlot = "";
                ev.accepted = true;
                return;
            }
            const otdKey = root._qtKeyToOtdKey(ev);
            root._applyBindingPreset(root.capturingBindingSlot, "key", otdKey);
            root.capturingBindingSlot = "";
            ev.accepted = true;
        }
    }

    // ---------- Local Shared Primitives ----------
    component TabCard: Rectangle {
        id: tc
        default property alias content: tcCol.data
        Layout.fillWidth: true
        implicitHeight: tcCol.implicitHeight
        radius: 12; color: Theme.cardBg
        border.width: 1; border.color: Theme.borderSubtle
        clip: true
        ColumnLayout { id: tcCol; width: parent.width; spacing: 0 }
    }

    component MiniTickBox: Item {
        id: mtb
        property bool checked: false
        property string label: ""
        signal toggled(bool nextVal)
        implicitWidth: mtbRow.implicitWidth
        implicitHeight: 24

        RowLayout {
            id: mtbRow
            anchors.verticalCenter: parent.verticalCenter
            spacing: 7
            Rectangle {
                width: 18; height: 18; radius: 5
                color: mtb.checked ? Theme.accent : (mtbMouse.containsMouse ? Theme.cardHover : "transparent")
                border.width: 1
                border.color: mtb.checked ? Theme.accent : (mtbMouse.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.5) : Theme.textMuted)
                scale: mtbMouse.pressed ? 0.92 : 1.0
                Behavior on color { ColorAnimation { duration: 130; easing.type: Easing.OutCubic } }
                Behavior on border.color { ColorAnimation { duration: 130; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

                SvgIcon {
                    anchors.centerIn: parent
                    visible: mtb.checked
                    sourceName: "check"
                    iconSize: 11
                    color: Theme.accentFg
                }
            }
            Text {
                text: mtb.label
                color: mtb.checked ? Theme.text : Theme.textSub
                font.family: Theme.fontSans; font.pixelSize: 12; font.weight: Font.Medium
                Behavior on color { ColorAnimation { duration: 130; easing.type: Easing.OutCubic } }
            }
        }
        MouseArea {
            id: mtbMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: mtb.toggled(!mtb.checked)
        }
    }

    component MiniNumBox: Rectangle {
        id: mnb
        property string label: ""
        property string suffix: ""
        property string valueText: ""
        property int inputWidth: 74
        signal committed(string raw)
        implicitWidth: mnbRow.implicitWidth + 16
        implicitHeight: 30
        height: 30; radius: 8; clip: true
        color: Theme.surfaceRaised
        border.width: 1
        border.color: mnbIn.activeFocus
            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.55)
            : (mnbHover.hovered ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.24) : Theme.borderSubtle)
        Behavior on border.color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }

        HoverHandler { id: mnbHover }

        RowLayout {
            id: mnbRow
            anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 5
            Text {
                visible: mnb.label !== ""
                text: mnb.label; color: Theme.textMuted
                font.family: Theme.fontSans; font.pixelSize: 10
            }
            AnimatedTextInput {
                id: mnbIn
                Layout.preferredWidth: mnb.inputWidth; Layout.fillHeight: true
                verticalAlignment: TextInput.AlignVCenter
                textColor: Theme.text
                font.family: Theme.fontMono; font.pixelSize: 11; clip: true
                Component.onCompleted: text = mnb.valueText
                onEditingFinished: { if (text !== mnb.valueText) mnb.committed(text); }
                onAccepted: { focus = false; mnb.committed(text); }
                Keys.onEscapePressed: (ev) => { text = mnb.valueText; focus = false; ev.accepted = true; }
                Connections {
                    target: mnb
                    function onValueTextChanged() {
                        if (!mnbIn.activeFocus) mnbIn.text = mnb.valueText;
                    }
                }
            }
            Text {
                visible: mnb.suffix !== ""
                text: mnb.suffix; color: Theme.textMuted
                font.family: Theme.fontMono; font.pixelSize: 10
            }
        }
    }

    component TabSelectChip: Rectangle {
        id: tsc
        property string currentText: ""
        signal clicked()
        implicitHeight: 30
        height: 30; radius: 8; clip: true
        implicitWidth: Math.max(120, tscRow.implicitWidth + 18)
        color: Theme.surfaceRaised
        border.width: 1; border.color: tscM.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42) : Theme.borderSubtle
        scale: tscM.pressed ? 0.96 : 1.0
        Behavior on border.color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack } }

        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: Theme.cardHover
            opacity: tscM.containsMouse ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
        }

        RowLayout {
            id: tscRow; anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 8; spacing: 6
            Text { Layout.fillWidth: true; Layout.minimumWidth: 0; text: tsc.currentText; color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 12; elide: Text.ElideRight }
            SvgIcon { sourceName: "chevron-right"; iconSize: 12; color: Theme.textMuted; rotation: 90 }
        }
        MouseArea { id: tscM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: tsc.clicked() }
    }

    component TabSwitch: Rectangle {
        id: tsw
        property bool checked: false
        signal toggled(bool v)
        implicitWidth: 38; implicitHeight: 22
        width: 38; height: 22; radius: 11; clip: true
        color: checked ? Theme.accent : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, tswM.containsMouse ? 0.24 : 0.16)
        border.width: 1; border.color: checked ? Theme.accent : (tswM.containsMouse ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.28) : Theme.borderSubtle)
        scale: tswM.pressed ? 0.93 : 1.0
        Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
        Behavior on border.color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
        Rectangle {
            width: 16; height: 16; radius: 8; y: 2
            x: tsw.checked ? (parent.width - width - 3) : 3
            color: tsw.checked ? Theme.accentFg : Theme.text
            Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: 1.1 } }
        }
        MouseArea { id: tswM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: tsw.toggled(!tsw.checked) }
    }

    // ---------- Monochrome Header Banner ("Only for osu! players") ----------
    RowLayout {
        Layout.fillWidth: true
        spacing: 8
        SvgIcon { sourceName: "tablet"; iconSize: 14; color: Theme.textSub }
        Text {
            Layout.fillWidth: true; Layout.minimumWidth: 0
            text: "OpenTabletDriver • Only for osu! players"
            color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 11
            elide: Text.ElideRight
        }
        Rectangle {
            visible: TabletService.otdInstalled && TabletService.otdVersion !== ""
            radius: 5; implicitWidth: verBadge.implicitWidth + 10; implicitHeight: 20
            color: Theme.surfaceRaised; border.width: 1; border.color: Theme.borderSubtle
            Text {
                id: verBadge; anchors.centerIn: parent
                text: "v" + TabletService.otdVersion
                color: Theme.textMuted; font.family: Theme.fontMono; font.pixelSize: 10
            }
        }
    }

    // ---------- Unavailable / Daemon Stopped / Unplugged Empty State ----------
    TabCard {
        visible: !TabletService.checked || !TabletService.otdInstalled || !TabletService.daemonRunning || TabletService.tablets.length === 0
        ColumnLayout {
            Layout.fillWidth: true; Layout.margins: 16; spacing: 10
            RowLayout {
                Layout.fillWidth: true; spacing: 10
                Rectangle {
                    width: 34; height: 34; radius: 9; color: Theme.surfaceRaised; border.width: 1; border.color: Theme.borderSubtle
                    SvgIcon { anchors.centerIn: parent; sourceName: "tablet"; iconSize: 16; color: Theme.textSub }
                }
                ColumnLayout {
                    Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 2
                    Text {
                        Layout.fillWidth: true
                        text: !TabletService.checked
                            ? "Checking tablet driver..."
                            : (!TabletService.otdInstalled
                                ? "OpenTabletDriver Not Installed"
                                : (!TabletService.daemonRunning ? "Tablet Service Stopped" : "No Tablet Connected"))
                        color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    Text {
                        Layout.fillWidth: true
                        text: !TabletService.checked
                            ? "Looking for OpenTabletDriver configuration and connected tablets"
                            : (!TabletService.otdInstalled
                                ? "Optional low-latency tablet driver (only for osu! players). Install it here or via System Updates."
                                : (!TabletService.daemonRunning
                                    ? "Start the tablet background service to configure area, filters, and pen bindings."
                                    : "Plug in your graphics tablet to show area, filters, and pen settings automatically."))
                        color: Theme.textMuted; font.family: Theme.fontSans; font.pixelSize: 11
                        wrapMode: Text.WordWrap
                    }
                }
                UI.Button {
                    visible: TabletService.checked && !TabletService.otdInstalled
                    text: PackageService.otdBusy ? "Installing..." : "Install Optional"
                    iconName: "download"
                    active: true
                    enabled: !PackageService.otdBusy
                    onClicked: PackageService.installOrUpdateOtd((ok) => { if (ok) TabletService.refreshStatus(); })
                }
                UI.Button {
                    visible: TabletService.checked && TabletService.otdInstalled && !TabletService.daemonRunning
                    text: TabletService.startingDaemon ? "Starting..." : "Start Service"
                    iconName: "play"
                    active: true
                    enabled: !TabletService.startingDaemon
                    onClicked: TabletService.startDaemon()
                }
                UI.Button {
                    visible: TabletService.checked && TabletService.otdInstalled && TabletService.daemonRunning && TabletService.tablets.length === 0
                    text: "Redetect"
                    iconName: "refresh"
                    subtle: true
                    onClicked: TabletService.detectTablets()
                }
            }
            Text {
                visible: TabletService.lastError !== "" || PackageService.otdError !== ""
                Layout.fillWidth: true
                text: TabletService.lastError !== "" ? TabletService.lastError : PackageService.otdError
                color: Theme.dangerText; font.family: Theme.fontSans; font.pixelSize: 11; wrapMode: Text.WordWrap
            }
        }
    }

    // ==================== MAIN ACTIVE TABLET WORKSPACE ====================
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 12
        visible: root.tabletConnected
        opacity: visible ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

        // Draft / Undo / Apply Strip
        Item {
            readonly property bool showBar: TabletService.hasDraftChanges || TabletService.canUndoLastApply || TabletService.lastError !== ""
            Layout.fillWidth: true
            Layout.topMargin: showBar ? 0 : -12
            implicitHeight: showBar ? draftBarCard.implicitHeight : 0
            opacity: showBar ? 1.0 : 0.0
            clip: true
            Behavior on Layout.topMargin { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            Behavior on implicitHeight { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

            Rectangle {
                id: draftBarCard
                width: parent.width
                implicitHeight: draftRow.implicitHeight + 16
                radius: 11; clip: true
                color: TabletService.hasDraftChanges
                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.10)
                    : Theme.surfaceRaised
                border.width: 1
                border.color: TabletService.hasDraftChanges
                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42)
                    : Theme.borderSubtle

                RowLayout {
                    id: draftRow
                    anchors.fill: parent; anchors.margins: 8; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 8
                    SvgIcon {
                        sourceName: TabletService.lastError !== "" ? "alert-triangle" : "info"
                        iconSize: 14
                        color: TabletService.lastError !== "" ? Theme.dangerText : (TabletService.hasDraftChanges ? Theme.accent : Theme.textSub)
                    }
                    Text {
                        Layout.fillWidth: true; Layout.minimumWidth: 0
                        text: TabletService.lastError !== ""
                            ? TabletService.lastError
                            : (TabletService.hasDraftChanges ? "Unsaved tablet changes — test live on Apply" : "Previous applied state available to undo")
                        color: TabletService.lastError !== "" ? Theme.dangerText : Theme.text
                        font.family: Theme.fontSans; font.pixelSize: 12; elide: Text.ElideRight
                    }
                    UI.Button {
                        text: TabletService.canUndoDraft ? "Undo" : "Undo Last Apply"
                        iconName: "undo"
                        subtle: true; fixedHeight: 28; radius: 8
                        visible: TabletService.canUndoDraft || TabletService.canUndoLastApply
                        onClicked: TabletService.undoDraft()
                    }
                    UI.Button {
                        text: "Discard"
                        subtle: true; fixedHeight: 28; radius: 8
                        visible: TabletService.hasDraftChanges
                        onClicked: TabletService.discardDraft()
                    }
                    UI.Button {
                        text: "Apply"
                        active: true; fixedHeight: 28; radius: 8
                        visible: TabletService.hasDraftChanges
                        onClicked: TabletService.applyDraft()
                    }
                }
            }
        }

        // Tablet & Output Mode Selector
        TabCard {
            Item {
                Layout.fillWidth: true; implicitHeight: 52
                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 8
                    TabSelectChip {
                        id: tabletPickChip
                        Layout.fillWidth: true
                        currentText: root.draftTabletInfo ? root.draftTabletInfo.name : (root.draftProfile ? root.draftProfile.Tablet : "No tablet detected")
                        onClicked: {
                            const items = [];
                            const tabs = TabletService.tablets || [];
                            for (let i = 0; i < tabs.length; ++i) {
                                const idx = i;
                                items.push({
                                    text: tabs[i].name,
                                    checked: idx === TabletService.selectedTabletIndex,
                                    action: () => { TabletService.selectedTabletIndex = idx; }
                                });
                            }
                            if (items.length === 0) items.push({ text: "No tablet connected", enabled: false });
                            root._openSelectMenu(tabletPickChip, items, 240, 200);
                        }
                    }
                    UI.Button {
                        text: "Redetect"
                        iconName: "refresh"
                        subtle: true; fixedHeight: 30; radius: 8
                        onClicked: TabletService.detectTablets()
                    }
                    TabSelectChip {
                        id: modeChip
                        currentText: root._outputModeLabel(root.outputModePath)
                        onClicked: {
                            const modes = [
                                { label: "Absolute Mode", path: "OpenTabletDriver.Desktop.Output.AbsoluteMode" },
                                { label: "Relative Mode", path: "OpenTabletDriver.Desktop.Output.RelativeMode" },
                                { label: "Artist Mode", path: "OpenTabletDriver.Desktop.Output.LinuxArtistMode" }
                            ];
                            const items = modes.map((m) => ({
                                text: m.label,
                                checked: root.outputModePath === m.path,
                                action: () => TabletService.mutateActiveProfile((p) => { p.OutputMode = { Path: m.path, Settings: [], Enable: true }; }, true)
                            }));
                            root._openSelectMenu(modeChip, items, 190, 160);
                        }
                    }
                }
            }
        }

        // Tablet Specs (compact live rate, latency & hardware overview)
        TabCard {
            ColumnLayout {
                Layout.fillWidth: true
                Layout.margins: 12
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    SvgIcon {
                        sourceName: "gauge"
                        iconSize: 14
                        color: TabletService.penActive ? Theme.accent : Theme.textSub
                        Behavior on color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
                    }
                    Text {
                        text: "Tablet Specs"
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                    }
                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        horizontalAlignment: Text.AlignRight
                        text: TabletService.penActive && TabletService.penRateHz > 0
                            ? "Live"
                            : (TabletService.penRateHz > 0 ? "Last measured" : "Touch pen to measure rate")
                        color: TabletService.penActive && TabletService.penRateHz > 0 ? Theme.accent : Theme.textMuted
                        font.family: TabletService.penActive && TabletService.penRateHz > 0 ? Theme.fontMono : Theme.fontSans
                        font.pixelSize: 10
                        elide: Text.ElideRight
                        Behavior on color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Repeater {
                        model: [
                            {
                                label: "Input Rate",
                                value: TabletService.penRateHz > 0 ? (TabletService.penRateHz + " Hz") : "—",
                                active: TabletService.penActive && TabletService.penRateHz > 0
                            },
                            {
                                label: "Latency",
                                value: TabletService.penLatencyMs > 0 ? (TabletService.penLatencyMs.toFixed(1) + " ms") : "—",
                                active: TabletService.penActive && TabletService.penLatencyMs > 0
                            },
                            {
                                label: "Active Area",
                                value: root.draftTabletInfo && root.draftTabletInfo.widthMm > 0
                                    ? (root.draftTabletInfo.widthMm.toFixed(1) + "×" + root.draftTabletInfo.heightMm.toFixed(1) + " mm")
                                    : "—",
                                active: false
                            },
                            {
                                label: "Pressure",
                                value: root.draftTabletInfo && root.draftTabletInfo.maxPressure > 0
                                    ? (Math.round(root.draftTabletInfo.maxPressure) + " lv")
                                    : "—",
                                active: false
                            }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            Layout.fillWidth: true
                            implicitHeight: 44
                            radius: 8
                            color: Theme.surfaceRaised
                            border.width: 1
                            border.color: modelData.active
                                ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.40)
                                : Theme.borderSubtle
                            clip: true
                            Behavior on border.color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                anchors.topMargin: 6
                                anchors.bottomMargin: 6
                                spacing: 1
                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: modelData.label
                                    color: Theme.textMuted
                                    font.family: Theme.fontSans
                                    font.pixelSize: 10
                                    elide: Text.ElideRight
                                }
                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: modelData.value
                                    color: modelData.active ? Theme.accent : Theme.text
                                    font.family: Theme.fontMono
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                    Behavior on color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ==================== INTERACTIVE TABLET AREA PREVIEW (AUTO-ADAPTS TO DISPLAY RATIO) ====================
        TabCard {
            visible: !root.isRelativeMode
            ColumnLayout {
                Layout.fillWidth: true; Layout.margins: 14; spacing: 10

                // Tablet Area Header (shows physical tablet size + auto-adapted display aspect)
                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    Text { text: "Tablet Area"; color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 12; font.weight: Font.DemiBold }
                    Text {
                        visible: TabletService.penActive
                        text: "• Pen live (" + Math.round(TabletService.penPressure * 100) + "%)"
                        color: Theme.accent; font.family: Theme.fontMono; font.pixelSize: 10
                    }
                    Text {
                        Layout.fillWidth: true; Layout.minimumWidth: 0
                        horizontalAlignment: Text.AlignRight
                        text: "Display " + Math.round(root.activeMonW) + "×" + Math.round(root.activeMonH) + " • Right-click"
                        color: Theme.textMuted; font.family: Theme.fontMono; font.pixelSize: 10
                        elide: Text.ElideRight
                    }
                }

                // Interactive Tablet Surface Canvas (Rounded Hardware Bezel + Concentric Active Surface)
                Rectangle {
                    id: tabletCanvasOuter
                    Layout.fillWidth: true
                    implicitHeight: 236
                    height: 236
                    radius: 8; clip: true
                    color: Theme.pillBg
                    border.width: 1; border.color: Theme.borderSubtle

                    // Rounded Physical Tablet Hardware Bezel
                    Rectangle {
                        id: tabletBezel
                        readonly property real scaleFactor: Math.min((parent.width - 52) / Math.max(1, root.tabletPhysW), (parent.height - 38) / Math.max(1, root.tabletPhysH))
                        readonly property real surfW: Math.max(96, root.tabletPhysW * scaleFactor)
                        readonly property real surfH: Math.max(60, root.tabletPhysH * scaleFactor)
                        width: surfW + 24
                        height: surfH + 16
                        anchors.centerIn: parent
                        radius: 16
                        color: Theme.cardBg
                        border.width: 1.5
                        border.color: TabletService.penActive
                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45)
                            : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.16)
                        Behavior on border.color { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }

                        // Subtle Tablet Side Status LED
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left; anchors.leftMargin: 4
                            width: 4; height: 18; radius: 2
                            color: TabletService.penActive ? Theme.accent : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.16)
                            Behavior on color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
                        }

                        // Aspect-fitted physical tablet active digitizer surface (concentric radius: 8 = 16 - 8)
                        Item {
                            id: tabletSurface
                            readonly property real scaleFactor: tabletBezel.scaleFactor
                            width: tabletBezel.surfW
                            height: tabletBezel.surfH
                            anchors.centerIn: parent
                            clip: false

                            // Clipped rounded surface fill + subtle reference micro-grid
                            Rectangle {
                                anchors.fill: parent
                                radius: 8
                                color: Theme.surfaceRaised
                                border.width: 1
                                border.color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.20)
                                clip: true

                                Repeater {
                                    model: 3
                                    delegate: Rectangle {
                                        required property int index
                                        x: Math.round(tabletSurface.width * (index + 1) / 4)
                                        y: 0; width: 1; height: tabletSurface.height
                                        color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.045)
                                    }
                                }
                                Rectangle {
                                    x: 0; y: Math.round(tabletSurface.height / 2)
                                    width: tabletSurface.width; height: 1
                                    color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.045)
                                }
                            }

                        // Right-click menu on entire tablet surface
                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.RightButton
                            onClicked: (ev) => {
                                if (!root.selectMenu || !root.menuRoot) return;
                                const pt = mapToItem(root.menuRoot, ev.x, ev.y);
                                root.selectMenu.menuWidth = 228;
                                root.selectMenu.openAt(pt.x, pt.y, [
                                    {
                                        text: "Match Display Ratio",
                                        action: () => root._matchDisplayRatio()
                                    },
                                    {
                                        text: "Center Area",
                                        action: () => root._setTabletArea(root.tabArea.Width, root.tabArea.Height, root.tabletPhysW / 2, root.tabletPhysH / 2, root.tabArea.Rotation, true)
                                    },
                                    {
                                        text: "Full Area",
                                        action: () => root._setTabletArea(root.tabletPhysW, root.tabletPhysH, root.tabletPhysW / 2, root.tabletPhysH / 2, 0, true)
                                    },
                                    {
                                        text: "Flip Horizontal",
                                        action: () => root._setTabletArea(root.tabArea.Width, root.tabArea.Height, root.tabletPhysW - Number(root.tabArea.X || 0), root.tabArea.Y, root.tabArea.Rotation, true)
                                    },
                                    {
                                        text: "Flip Vertical",
                                        action: () => root._setTabletArea(root.tabArea.Width, root.tabArea.Height, root.tabArea.X, root.tabletPhysH - Number(root.tabArea.Y || 0), root.tabArea.Rotation, true)
                                    },
                                    { separator: true },
                                    {
                                        text: "Lock to usable area",
                                        checked: root.lockUsableTablet,
                                        action: () => TabletService.mutateDraft((s) => { s.LockUsableAreaTablet = !Boolean(s.LockUsableAreaTablet); }, true)
                                    },
                                    {
                                        text: "Lock aspect ratio",
                                        checked: root.lockAspectRatio,
                                        action: () => TabletService.mutateActiveProfile((p) => {
                                            if (!p.AbsoluteModeSettings) p.AbsoluteModeSettings = {};
                                            p.AbsoluteModeSettings.LockAspectRatio = !(p.AbsoluteModeSettings.LockAspectRatio !== false);
                                        }, true)
                                    },
                                    {
                                        text: "Clamp input outside area",
                                        checked: root.clampOutside,
                                        action: () => TabletService.mutateActiveProfile((p) => {
                                            if (!p.AbsoluteModeSettings) p.AbsoluteModeSettings = {};
                                            p.AbsoluteModeSettings.EnableClipping = !(p.AbsoluteModeSettings.EnableClipping !== false);
                                        }, true)
                                    },
                                    {
                                        text: "Ignore input outside area",
                                        checked: root.ignoreOutside,
                                        action: () => TabletService.mutateActiveProfile((p) => {
                                            if (!p.AbsoluteModeSettings) p.AbsoluteModeSettings = {};
                                            p.AbsoluteModeSettings.EnableAreaLimiting = !Boolean(p.AbsoluteModeSettings.EnableAreaLimiting);
                                        }, true)
                                    }
                                ], { maxHeight: 340 });
                            }
                        }

                        // Active Selection Rectangle (drag + corner resize)
                        Rectangle {
                            id: areaBox
                            readonly property real aw: Number(root.tabArea.Width || 45) * tabletSurface.scaleFactor
                            readonly property real ah: Number(root.tabArea.Height || 25) * tabletSurface.scaleFactor
                            readonly property real ax: Number(root.tabArea.X || (root.tabletPhysW / 2)) * tabletSurface.scaleFactor
                            readonly property real ay: Number(root.tabArea.Y || (root.tabletPhysH / 2)) * tabletSurface.scaleFactor
                            width: Math.max(16, aw)
                            height: Math.max(12, ah)
                            x: ax - width / 2
                            y: ay - height / 2
                            rotation: Number(root.tabArea.Rotation || 0)
                            radius: Math.max(4, Math.min(8, width * 0.16, height * 0.16))
                            readonly property real cornerInset: radius * (1 - Math.SQRT1_2)
                            color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, dragAreaMouse.containsMouse || dragAreaMouse.pressed ? 0.26 : 0.17)
                            border.width: 1.5
                            border.color: Theme.accent
                            Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }

                            // Optional osu! Playfield Guide (4:3 aspect at 80% height, centered in areaBox)
                            Rectangle {
                                id: osuPlayfieldGuide
                                readonly property real playH: Math.min(areaBox.height * 0.8, areaBox.width * 0.8 * 0.75)
                                readonly property real playW: playH * (4.0 / 3.0)
                                anchors.centerIn: parent
                                width: Math.max(8, playW)
                                height: Math.max(6, playH)
                                radius: Math.max(4, Math.min(areaBox.radius - 2, width * 0.14, height * 0.14))
                                clip: true
                                color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.055)
                                border.width: 1
                                border.color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.50)
                                opacity: root.showOsuPlayfield ? 1.0 : 0.0
                                scale: root.showOsuPlayfield ? 1.0 : 0.94
                                visible: opacity > 0.01
                                Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                                Text {
                                    anchors.top: parent.top; anchors.left: parent.left
                                    anchors.topMargin: 3; anchors.leftMargin: 5
                                    visible: parent.width > 34 && parent.height > 20
                                    text: "osu!"
                                    color: Theme.textSub
                                    font.family: Theme.fontMono; font.pixelSize: 8; font.weight: Font.Medium
                                }
                            }

                            // Center crosshair & metrics
                            Column {
                                anchors.centerIn: parent
                                width: Math.max(0, areaBox.width - 12)
                                spacing: 1
                                Text {
                                    width: parent.width
                                    horizontalAlignment: Text.AlignHCenter
                                    elide: Text.ElideRight
                                    visible: areaBox.width > 54 && areaBox.height > 26
                                    text: root._fmtExact(root.tabArea.Width, 4) + " × " + root._fmtExact(root.tabArea.Height, 4) + " mm"
                                    color: Theme.text; font.family: Theme.fontMono; font.pixelSize: 9; font.weight: Font.DemiBold
                                }
                                Text {
                                    width: parent.width
                                    horizontalAlignment: Text.AlignHCenter
                                    elide: Text.ElideRight
                                    visible: areaBox.width > 54 && areaBox.height > 38
                                    text: (Number(root.tabArea.Width || 1) / Math.max(0.1, Number(root.tabArea.Height || 1))).toFixed(4)
                                    color: Theme.textSub; font.family: Theme.fontMono; font.pixelSize: 8
                                }
                            }

                            // Drag-to-move MouseArea
                            MouseArea {
                                id: dragAreaMouse
                                anchors.fill: parent
                                anchors.margins: 6
                                hoverEnabled: true
                                preventStealing: true
                                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                                property real startX: 0
                                property real startY: 0
                                property real origXMm: 0
                                property real origYMm: 0
                                onPressed: (ev) => {
                                    TabletService.pushUndoSnapshot();
                                    const p = mapToItem(tabletSurface, ev.x, ev.y);
                                    startX = p.x; startY = p.y;
                                    origXMm = Number(root.tabArea.X || 0);
                                    origYMm = Number(root.tabArea.Y || 0);
                                }
                                onPositionChanged: (ev) => {
                                    if (!pressed) return;
                                    const p = mapToItem(tabletSurface, ev.x, ev.y);
                                    const dxMm = (p.x - startX) / Math.max(0.01, tabletSurface.scaleFactor);
                                    const dyMm = (p.y - startY) / Math.max(0.01, tabletSurface.scaleFactor);
                                    root._setTabletArea(root.tabArea.Width, root.tabArea.Height, origXMm + dxMm, origYMm + dyMm, root.tabArea.Rotation, false);
                                }
                            }

                            // 4 Invisible Corner Resize Hitboxes
                            Repeater {
                                model: [
                                    { sx: -1, sy: -1, ax: 0, ay: 0, cur: Qt.SizeFDiagCursor },
                                    { sx:  1, sy: -1, ax: 1, ay: 0, cur: Qt.SizeBDiagCursor },
                                    { sx: -1, sy:  1, ax: 0, ay: 1, cur: Qt.SizeBDiagCursor },
                                    { sx:  1, sy:  1, ax: 1, ay: 1, cur: Qt.SizeFDiagCursor }
                                ]
                                delegate: Item {
                                    required property var modelData
                                    width: 14; height: 14
                                    x: modelData.ax * areaBox.width - modelData.sx * areaBox.cornerInset - width / 2
                                    y: modelData.ay * areaBox.height - modelData.sy * areaBox.cornerInset - height / 2

                                    MouseArea {
                                        id: hMouse
                                        anchors.fill: parent
                                        hoverEnabled: true; cursorShape: modelData.cur
                                        preventStealing: true
                                        property real startPxX: 0
                                        property real startPxY: 0
                                        property real origW: 0
                                        property real origH: 0
                                        property real ratio: 1.7778
                                        onPressed: (ev) => {
                                            TabletService.pushUndoSnapshot();
                                            const p = mapToItem(tabletSurface, ev.x, ev.y);
                                            startPxX = p.x; startPxY = p.y;
                                            origW = Math.max(4, Number(root.tabArea.Width || 45));
                                            origH = Math.max(4, Number(root.tabArea.Height || 25));
                                            ratio = root.lockAspectRatio ? root.displayAspect : (origW / origH);
                                        }
                                        onPositionChanged: (ev) => {
                                            if (!pressed) return;
                                            const p = mapToItem(tabletSurface, ev.x, ev.y);
                                            const dw = ((p.x - startPxX) / Math.max(0.01, tabletSurface.scaleFactor)) * 2.0 * modelData.sx;
                                            const dh = ((p.y - startPxY) / Math.max(0.01, tabletSurface.scaleFactor)) * 2.0 * modelData.sy;
                                            let nw = Math.max(5.0, origW + dw);
                                            let nh = root.lockAspectRatio ? (nw / ratio) : Math.max(5.0, origH + dh);
                                            if (root.lockUsableTablet && root.lockAspectRatio) {
                                                if (nw > root.tabletPhysW) { nw = root.tabletPhysW; nh = nw / ratio; }
                                                if (nh > root.tabletPhysH) { nh = root.tabletPhysH; nw = nh * ratio; }
                                            }
                                            root._setTabletArea(nw, nh, root.tabArea.X, root.tabArea.Y, root.tabArea.Rotation, false);
                                        }
                                    }
                                }
                            }
                        }

                        // Analyze Area Overlay (Heatmap + Pen Trail + P5–P95 Natural Reach)
                        Canvas {
                            id: analyzeCanvas
                            anchors.fill: parent
                            z: 12
                            opacity: root.analyzePanelOpen ? 1.0 : 0.0
                            visible: opacity > 0.01
                            Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                            Timer {
                                id: analyzeRepaintTimer
                                interval: 33
                                repeat: false
                                onTriggered: if (root.paneVisible && root.analyzePanelOpen) analyzeCanvas.requestPaint()
                            }

                            Connections {
                                target: TabletService
                                function onAnalyzeRevisionChanged() {
                                    if (root.paneVisible && root.analyzePanelOpen && !analyzeRepaintTimer.running) {
                                        analyzeRepaintTimer.start();
                                    }
                                }
                            }

                            Connections {
                                target: root
                                function onAnalyzePanelOpenChanged() {
                                    if (root.analyzePanelOpen && root.paneVisible) analyzeCanvas.requestPaint();
                                }
                                function onPaneVisibleChanged() {
                                    if (root.paneVisible && root.analyzePanelOpen) analyzeCanvas.requestPaint();
                                }
                            }

                            Connections {
                                target: Theme
                                function onAccentChanged() {
                                    if (root.paneVisible && root.analyzePanelOpen) analyzeCanvas.requestPaint();
                                }
                            }

                            onWidthChanged: if (root.paneVisible && root.analyzePanelOpen) requestPaint()
                            onHeightChanged: if (root.paneVisible && root.analyzePanelOpen) requestPaint()

                            onPaint: {
                                const ctx = getContext("2d");
                                const w = width;
                                const h = height;
                                ctx.clearRect(0, 0, w, h);
                                if (w <= 2 || h <= 2 || TabletService.analyzeSampleCount <= 0) return;

                                // Clip strictly to tabletSurface rounded corners (r = 8)
                                const r = 8;
                                ctx.save();
                                ctx.beginPath();
                                ctx.moveTo(r, 0);
                                ctx.lineTo(w - r, 0);
                                ctx.quadraticCurveTo(w, 0, w, r);
                                ctx.lineTo(w, h - r);
                                ctx.quadraticCurveTo(w, h, w - r, h);
                                ctx.lineTo(r, h);
                                ctx.quadraticCurveTo(0, h, 0, h - r);
                                ctx.lineTo(0, r);
                                ctx.quadraticCurveTo(0, 0, r, 0);
                                ctx.closePath();
                                ctx.clip();

                                // 1. Density Heatmap
                                const grid = TabletService.analyzeGrid;
                                const cols = TabletService.analyzeGridCols;
                                const rows = TabletService.analyzeGridRows;
                                const maxBin = Math.max(1, TabletService.analyzeMaxBin);
                                if (grid && grid.length === cols * rows) {
                                    const cw = w / cols;
                                    const ch = h / rows;
                                    const rad = Math.max(cw, ch) * 0.95;
                                    const ar = Math.round(Theme.accent.r * 255);
                                    const ag = Math.round(Theme.accent.g * 255);
                                    const ab = Math.round(Theme.accent.b * 255);
                                    for (let row = 0; row < rows; ++row) {
                                        const off = row * cols;
                                        const py = (row + 0.5) * ch;
                                        for (let col = 0; col < cols; ++col) {
                                            const v = grid[off + col];
                                            if (v > 0) {
                                                const alpha = 0.08 + 0.50 * Math.sqrt(v / maxBin);
                                                ctx.fillStyle = "rgba(" + ar + "," + ag + "," + ab + "," + alpha.toFixed(3) + ")";
                                                ctx.beginPath();
                                                ctx.arc((col + 0.5) * cw, py, rad, 0, Math.PI * 2);
                                                ctx.fill();
                                            }
                                        }
                                    }
                                }

                                // 2. Pen Movement Trail
                                const trail = TabletService.analyzeTrail;
                                if (trail && trail.length > 1) {
                                    const tr = Math.round(Theme.text.r * 255);
                                    const tg = Math.round(Theme.text.g * 255);
                                    const tb = Math.round(Theme.text.b * 255);
                                    ctx.strokeStyle = "rgba(" + tr + "," + tg + "," + tb + ",0.42)";
                                    ctx.lineWidth = 1.25;
                                    ctx.lineCap = "round";
                                    ctx.lineJoin = "round";
                                    ctx.beginPath();
                                    for (let i = 0; i < trail.length; ++i) {
                                        const pt = trail[i];
                                        const px = pt.x * w;
                                        const py = pt.y * h;
                                        if (i === 0 || pt.brk) ctx.moveTo(px, py);
                                        else ctx.lineTo(px, py);
                                    }
                                    ctx.stroke();
                                }

                                // 3. Natural Reach Outline (P5–P95 read-only visual guide)
                                const b = TabletService.analyzeBounds;
                                if (b) {
                                    const bx = b.minX * w;
                                    const by = b.minY * h;
                                    const bw = Math.max(6, (b.maxX - b.minX) * w);
                                    const bh = Math.max(6, (b.maxY - b.minY) * h);
                                    const tr = Math.round(Theme.text.r * 255);
                                    const tg = Math.round(Theme.text.g * 255);
                                    const tb = Math.round(Theme.text.b * 255);
                                    ctx.strokeStyle = "rgba(" + tr + "," + tg + "," + tb + ",0.80)";
                                    ctx.lineWidth = 1.25;
                                    if (ctx.setLineDash) ctx.setLineDash([4, 3]);
                                    ctx.strokeRect(bx, by, bw, bh);
                                    if (ctx.setLineDash) ctx.setLineDash([]);
                                }

                                ctx.restore();
                            }
                        }

                        // Live 60Hz Pen Position Pointer + Pressure Ring
                        Item {
                            id: livePenDot
                            visible: TabletService.penActive || opacity > 0.02
                            opacity: TabletService.penActive ? 1.0 : 0.0
                            x: Math.max(0, Math.min(tabletSurface.width, TabletService.penNormX * tabletSurface.width))
                            y: Math.max(0, Math.min(tabletSurface.height, TabletService.penNormY * tabletSurface.height))
                            z: 20
                            Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                            Rectangle {
                                anchors.centerIn: parent
                                width: 14 + TabletService.penPressure * 12
                                height: width; radius: width / 2
                                color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.18 + TabletService.penPressure * 0.24)
                                border.width: 1; border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.65)
                            }
                            Rectangle {
                                anchors.centerIn: parent
                                width: 7; height: 7; radius: 3.5
                                color: Theme.accent
                                border.width: 1; border.color: Theme.text
                            }
                        }
                        }
                    }
                }

                // Canvas Overlay Options (osu! Playfield + Analyze Area)
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 16
                    MiniTickBox {
                        label: "osu! Playfield (4:3)"
                        checked: root.showOsuPlayfield
                        onToggled: (v) => root.showOsuPlayfield = v
                    }
                    MiniTickBox {
                        label: "Analyze Area"
                        checked: root.analyzePanelOpen
                        onToggled: (v) => root.analyzePanelOpen = v
                    }
                    Item { Layout.fillWidth: true }
                    RowLayout {
                        visible: TabletService.analyzeRecording
                        spacing: 5
                        SvgIcon { sourceName: "activity"; iconSize: 12; color: Theme.accent }
                        Text {
                            text: "Recording"
                            color: Theme.accent
                            font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.Medium
                        }
                    }
                }

                // Collapsible Analyze Area Control Bar (Read-Only Visualization — User Decides)
                Item {
                    id: analyzeBarWrap
                    Layout.fillWidth: true
                    implicitHeight: root.analyzePanelOpen ? analyzeBarRect.implicitHeight : 0
                    opacity: root.analyzePanelOpen ? 1.0 : 0.0
                    visible: implicitHeight > 0.5 || opacity > 0.01
                    clip: true
                    Behavior on implicitHeight { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                    Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                    Rectangle {
                        id: analyzeBarRect
                        width: parent.width
                        implicitHeight: analyzeBarRow.implicitHeight + 14
                        radius: 8
                        color: Theme.surfaceRaised
                        border.width: 1
                        border.color: TabletService.analyzeRecording
                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.40)
                            : Theme.borderSubtle
                        Behavior on border.color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }

                        RowLayout {
                            id: analyzeBarRow
                            anchors.left: parent.left; anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 10; anchors.rightMargin: 10
                            spacing: 8

                            UI.Button {
                                text: TabletService.analyzeRecording ? "Stop" : "Record"
                                iconName: TabletService.analyzeRecording ? "square-rounded" : "play"
                                active: TabletService.analyzeRecording
                                enabled: root.tabletConnected || TabletService.analyzeRecording
                                onClicked: {
                                    if (TabletService.analyzeRecording) TabletService.stopAnalyze();
                                    else TabletService.startAnalyze();
                                }
                            }

                            UI.Button {
                                text: "Clear"
                                iconName: "trash"
                                enabled: TabletService.analyzeSampleCount > 0
                                onClicked: TabletService.clearAnalyze()
                            }

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                elide: Text.ElideRight
                                horizontalAlignment: Text.AlignRight
                                font.family: TabletService.analyzeSampleCount > 0 ? Theme.fontMono : Theme.fontSans
                                font.pixelSize: TabletService.analyzeSampleCount > 0 ? 10 : 11
                                color: TabletService.analyzeBounds ? Theme.textSub : Theme.textMuted
                                text: {
                                    const b = TabletService.analyzeBounds;
                                    if (b) {
                                        const rw = (b.maxX - b.minX) * root.tabletPhysW;
                                        const rh = (b.maxY - b.minY) * root.tabletPhysH;
                                        const cx = ((b.minX + b.maxX) * 0.5) * root.tabletPhysW;
                                        const cy = ((b.minY + b.maxY) * 0.5) * root.tabletPhysH;
                                        return TabletService.analyzeSampleCount + " pts • Reach "
                                            + rw.toFixed(1) + " × " + rh.toFixed(1) + " mm • Center ("
                                            + cx.toFixed(1) + ", " + cy.toFixed(1) + ")";
                                    }
                                    if (TabletService.analyzeSampleCount > 0) {
                                        return TabletService.analyzeSampleCount + " pts • Keep moving pen for natural reach...";
                                    }
                                    return "Record pen movement to map path & comfortable reach";
                                }
                            }
                        }
                    }
                }

                // Numeric Tablet Area Fields (Exact Decimals: W, H, X, Y, Rotation)
                Flow {
                    Layout.fillWidth: true; spacing: 8
                    MiniNumBox {
                        label: "Width"; suffix: "mm"; inputWidth: 76
                        valueText: root._fmtExact(root.tabArea.Width, 6)
                        onCommitted: (r) => {
                            const nw = parseFloat(r);
                            if (isNaN(nw) || nw <= 0) return;
                            const oldH = Math.max(1, Number(root.tabArea.Height || 25.3125));
                            const nh = root.lockAspectRatio ? (nw / root.displayAspect) : oldH;
                            root._setTabletArea(nw, nh, root.tabArea.X, root.tabArea.Y, root.tabArea.Rotation, true);
                        }
                    }
                    MiniNumBox {
                        label: "Height"; suffix: "mm"; inputWidth: 76
                        valueText: root._fmtExact(root.tabArea.Height, 6)
                        onCommitted: (r) => {
                            const nh = parseFloat(r);
                            if (isNaN(nh) || nh <= 0) return;
                            const oldW = Math.max(1, Number(root.tabArea.Width || 45));
                            const nw = root.lockAspectRatio ? (nh * root.displayAspect) : oldW;
                            root._setTabletArea(nw, nh, root.tabArea.X, root.tabArea.Y, root.tabArea.Rotation, true);
                        }
                    }
                    MiniNumBox {
                        label: "X"; suffix: "mm"; inputWidth: 78
                        valueText: root._fmtExact(root.tabArea.X, 6)
                        onCommitted: (r) => { const v = parseFloat(r); if (!isNaN(v)) root._setTabletArea(root.tabArea.Width, root.tabArea.Height, v, root.tabArea.Y, root.tabArea.Rotation, true); }
                    }
                    MiniNumBox {
                        label: "Y"; suffix: "mm"; inputWidth: 78
                        valueText: root._fmtExact(root.tabArea.Y, 6)
                        onCommitted: (r) => { const v = parseFloat(r); if (!isNaN(v)) root._setTabletArea(root.tabArea.Width, root.tabArea.Height, root.tabArea.X, v, root.tabArea.Rotation, true); }
                    }
                    MiniNumBox {
                        label: "Rot"; suffix: "°"; inputWidth: 52
                        valueText: root._fmtExact(root.tabArea.Rotation, 4)
                        onCommitted: (r) => { const v = parseFloat(r); if (!isNaN(v)) root._setTabletArea(root.tabArea.Width, root.tabArea.Height, root.tabArea.X, root.tabArea.Y, v, true); }
                    }
                }
            }
        }

        // Relative Mode Settings Card (shown instead of Area when Relative Mode selected)
        TabCard {
            visible: root.isRelativeMode
            ColumnLayout {
                Layout.fillWidth: true; Layout.margins: 14; spacing: 8
                Text { text: "Relative Mode Sensitivity"; color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 12; font.weight: Font.DemiBold }
                Flow {
                    Layout.fillWidth: true; spacing: 8
                    MiniNumBox {
                        label: "X Sens"; suffix: "px/mm"; inputWidth: 68
                        valueText: root._fmtExact(root.relCfg.XSensitivity !== undefined ? root.relCfg.XSensitivity : 10, 4)
                        onCommitted: (r) => { const v = parseFloat(r); if (!isNaN(v)) TabletService.mutateActiveProfile((p) => { p.RelativeModeSettings.XSensitivity = v; }, true); }
                    }
                    MiniNumBox {
                        label: "Y Sens"; suffix: "px/mm"; inputWidth: 68
                        valueText: root._fmtExact(root.relCfg.YSensitivity !== undefined ? root.relCfg.YSensitivity : 10, 4)
                        onCommitted: (r) => { const v = parseFloat(r); if (!isNaN(v)) TabletService.mutateActiveProfile((p) => { p.RelativeModeSettings.YSensitivity = v; }, true); }
                    }
                    MiniNumBox {
                        label: "Rot"; suffix: "°"; inputWidth: 52
                        valueText: root._fmtExact(root.relCfg.RelativeRotation || 0, 4)
                        onCommitted: (r) => { const v = parseFloat(r); if (!isNaN(v)) TabletService.mutateActiveProfile((p) => { p.RelativeModeSettings.RelativeRotation = v; }, true); }
                    }
                }
            }
        }

        // ==================== PLUGINS & FILTERS (DEDICATED DROPDOWN) ====================
        Rectangle {
            id: pluginsCard
            Layout.fillWidth: true
            implicitHeight: pluginsHdr.height + (root.pluginsDropdownOpen ? pluginsBodyWrap.implicitHeight : 0)
            radius: 12; color: Theme.cardBg
            border.width: 1; border.color: Theme.borderSubtle
            clip: true
            Behavior on implicitHeight { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }

            Item {
                id: pluginsHdr
                width: parent.width; height: 48
                Rectangle {
                    anchors.fill: parent
                    color: Theme.cardHover
                    opacity: pHdrMouse.containsMouse ? 1.0 : 0.0
                    Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                }
                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 14; spacing: 10
                    SvgIcon {
                        sourceName: "chevron-right"; iconSize: 13; color: Theme.textSub
                        rotation: root.pluginsDropdownOpen ? 90 : 0
                        Behavior on rotation { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                    }
                    SvgIcon { sourceName: "plug"; iconSize: 15; color: Theme.textSub }
                    Text {
                        Layout.fillWidth: true; Layout.minimumWidth: 0
                        text: "Plugins & Filters"
                        color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    Text {
                        text: TabletService.installedPlugins.length + " installed • " + root.availableFilters.length + " filters"
                        color: Theme.textMuted; font.family: Theme.fontMono; font.pixelSize: 10
                    }
                }
                MouseArea {
                    id: pHdrMouse
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.pluginsDropdownOpen = !root.pluginsDropdownOpen;
                        if (root.pluginsDropdownOpen && root.pluginsSubTab === "manager" && TabletService.repoPlugins.length === 0) {
                            TabletService.loadRepoPlugins(false);
                        }
                    }
                }
            }

            Item {
                id: pluginsBodyWrap
                anchors.top: pluginsHdr.bottom; anchors.left: parent.left; anchors.right: parent.right
                implicitHeight: pluginsBodyCol.implicitHeight
                opacity: root.pluginsDropdownOpen ? 1.0 : 0.0
                clip: true
                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                ColumnLayout {
                    id: pluginsBodyCol
                    width: parent.width; spacing: 10
                    Rectangle { Layout.fillWidth: true; height: 1; color: Theme.borderSubtle }

                    // Sub-tabs: Filter Settings | Plugin Manager
                    RowLayout {
                        Layout.fillWidth: true; Layout.leftMargin: 14; Layout.rightMargin: 14; spacing: 6
                        UI.Button {
                            text: "Filter Settings"
                            iconName: "sliders"
                            active: root.pluginsSubTab === "filters"
                            subtle: root.pluginsSubTab !== "filters"
                            fixedHeight: 28; radius: 8
                            onClicked: root.pluginsSubTab = "filters"
                        }
                        UI.Button {
                            text: "Plugin Manager"
                            iconName: "download"
                            active: root.pluginsSubTab === "manager"
                            subtle: root.pluginsSubTab !== "manager"
                            fixedHeight: 28; radius: 8
                            onClicked: {
                                root.pluginsSubTab = "manager";
                                if (TabletService.repoPlugins.length === 0) TabletService.loadRepoPlugins(false);
                            }
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            visible: TabletService.pluginStatus !== ""
                            text: TabletService.pluginStatus
                            color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                    }

                    // --- Sub-view A: Filter Settings ---
                    ColumnLayout {
                        visible: root.pluginsSubTab === "filters"
                        Layout.fillWidth: true; Layout.leftMargin: 14; Layout.rightMargin: 14; Layout.bottomMargin: 14; spacing: 10

                        Flow {
                            Layout.fillWidth: true; spacing: 6
                            Repeater {
                                model: root.availableFilters
                                delegate: UI.Button {
                                    required property var modelData
                                    readonly property bool isSel: root.selectedFilterPath === modelData.path
                                    text: modelData.name + (modelData.enabled ? " • On" : "")
                                    active: isSel
                                    subtle: !isSel
                                    fixedHeight: 28; radius: 8
                                    onClicked: root.selectedFilterPath = modelData.path
                                }
                            }
                        }

                        Text {
                            visible: root.availableFilters.length === 0
                            Layout.fillWidth: true
                            text: "No filter plugins installed yet. Switch to Plugin Manager to install filters."
                            color: Theme.textMuted; font.family: Theme.fontSans; font.pixelSize: 11; wrapMode: Text.WordWrap
                        }

                        // Selected Filter Controls
                        Rectangle {
                            id: filterDetailBox
                            visible: root.selectedFilterPath !== "" && root.availableFilters.length > 0
                            Layout.fillWidth: true
                            implicitHeight: fltFormCol.implicitHeight + 20
                            radius: 10; clip: true
                            color: Theme.surfaceRaised; border.width: 1; border.color: Theme.borderSubtle

                            readonly property var curSchema: TabletService.filterSchemas[root.selectedFilterPath] || ({ pluginName: root.selectedFilterPath.split(".").pop(), properties: [] })
                            readonly property var curEntry: root._getFilterEntry(root.selectedFilterPath)
                            readonly property bool curEnabled: curEntry ? Boolean(curEntry.Enable) : false

                            ColumnLayout {
                                id: fltFormCol
                                anchors.fill: parent; anchors.margins: 10; spacing: 8

                                RowLayout {
                                    Layout.fillWidth: true; spacing: 8
                                    Text {
                                        Layout.fillWidth: true; Layout.minimumWidth: 0
                                        text: "Enable " + (filterDetailBox.curSchema.pluginName || "")
                                        color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 12; font.weight: Font.DemiBold
                                        elide: Text.ElideRight
                                    }
                                    TabSwitch {
                                        checked: filterDetailBox.curEnabled
                                        onToggled: (v) => root._setFilterEnabled(root.selectedFilterPath, v)
                                    }
                                }

                                Repeater {
                                    model: filterDetailBox.curSchema.properties || []
                                    delegate: RowLayout {
                                        required property var modelData
                                        Layout.fillWidth: true; spacing: 8
                                        ColumnLayout {
                                            Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 1
                                            Text {
                                                Layout.fillWidth: true
                                                text: modelData.label || modelData.property
                                                color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 12; elide: Text.ElideRight
                                            }
                                            Text {
                                                visible: Boolean(modelData.tooltip)
                                                Layout.fillWidth: true
                                                text: String(modelData.tooltip || "").split("\n")[0]
                                                color: Theme.textMuted; font.family: Theme.fontSans; font.pixelSize: 10; elide: Text.ElideRight
                                            }
                                        }
                                        TabSwitch {
                                            visible: modelData.type === "bool"
                                            checked: Boolean(root._getFilterPropVal(root.selectedFilterPath, modelData.property, modelData.defaultValue))
                                            onToggled: (v) => root._setFilterPropVal(root.selectedFilterPath, modelData.property, v)
                                        }
                                        MiniNumBox {
                                            visible: modelData.type !== "bool"
                                            suffix: modelData.unit || ""
                                            valueText: String(root._getFilterPropVal(root.selectedFilterPath, modelData.property, modelData.defaultValue))
                                            onCommitted: (raw) => {
                                                let parsed = raw;
                                                if (modelData.type === "int") { const n = parseInt(raw, 10); if (!isNaN(n)) parsed = n; else return; }
                                                else if (modelData.type === "float" || modelData.type === "double") { const f = parseFloat(raw); if (!isNaN(f)) parsed = f; else return; }
                                                root._setFilterPropVal(root.selectedFilterPath, modelData.property, parsed);
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // --- Sub-view B: Plugin Manager (OTD Plugin-Repository + Local .zip) ---
                    ColumnLayout {
                        visible: root.pluginsSubTab === "manager"
                        Layout.fillWidth: true; Layout.leftMargin: 14; Layout.rightMargin: 14; Layout.bottomMargin: 14; spacing: 8

                        RowLayout {
                            Layout.fillWidth: true; spacing: 6
                            Rectangle {
                                Layout.fillWidth: true; implicitHeight: 32; height: 32; radius: 8; clip: true
                                color: Theme.surfaceRaised; border.width: 1; border.color: Theme.borderSubtle
                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 6
                                    SvgIcon { sourceName: "search"; iconSize: 13; color: Theme.textMuted }
                                    AnimatedTextInput {
                                        id: pluginSearchIn
                                        Layout.fillWidth: true; Layout.minimumWidth: 0; Layout.fillHeight: true
                                        verticalAlignment: TextInput.AlignVCenter
                                        textColor: Theme.text
                                        font.family: Theme.fontSans; font.pixelSize: 12; clip: true
                                        onLiveTextChanged: root.pluginSearchQuery = liveText
                                        Keys.onEscapePressed: (ev) => { focus = false; ev.accepted = true; }
                                        Text {
                                            anchors.fill: parent; verticalAlignment: Text.AlignVCenter
                                            text: "Search OpenTabletDriver plugins..."; color: Theme.textMuted; font: pluginSearchIn.font
                                            visible: pluginSearchIn.composedText.length === 0; elide: Text.ElideRight
                                        }
                                    }
                                }
                            }
                            UI.Button {
                                text: TabletService.repoLoading ? "Loading..." : "Refresh"
                                iconName: "refresh"; subtle: true; fixedHeight: 32; radius: 8
                                enabled: !TabletService.repoLoading
                                onClicked: TabletService.loadRepoPlugins(true)
                            }
                            UI.Button {
                                text: "Install .zip"
                                iconName: "upload"; subtle: true; fixedHeight: 32; radius: 8
                                enabled: !TabletService.pluginBusy
                                onClicked: TabletService.installLocalPluginZip()
                            }
                        }

                        ListView {
                            id: repoListView
                            Layout.fillWidth: true
                            Layout.preferredHeight: 230
                            clip: true
                            spacing: 6
                            boundsBehavior: Flickable.StopAtBounds
                            reuseItems: true
                            model: {
                                const q = root.pluginSearchQuery.trim().toLowerCase();
                                const src = TabletService.repoPlugins || [];
                                if (q === "") return src;
                                return src.filter((p) => (p.name + " " + p.owner + " " + p.description).toLowerCase().indexOf(q) !== -1);
                            }
                            delegate: Rectangle {
                                required property var modelData
                                width: repoListView.width; height: 54; radius: 9; clip: true
                                color: Theme.surfaceRaised; border.width: 1; border.color: Theme.borderSubtle
                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 8
                                    ColumnLayout {
                                        Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 1
                                        RowLayout {
                                            Layout.fillWidth: true; spacing: 6
                                            Text {
                                                Layout.minimumWidth: 0
                                                text: modelData.name
                                                color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 12; font.weight: Font.DemiBold
                                                elide: Text.ElideRight
                                            }
                                            Text {
                                                Layout.fillWidth: true; Layout.minimumWidth: 0
                                                text: "v" + modelData.version + (modelData.owner ? (" • " + modelData.owner) : "")
                                                color: Theme.textMuted; font.family: Theme.fontMono; font.pixelSize: 10
                                                elide: Text.ElideRight
                                            }
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            text: modelData.description || "OpenTabletDriver plugin"
                                            color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 10
                                            elide: Text.ElideRight
                                        }
                                    }
                                    UI.Button {
                                        text: modelData.installed ? "Remove" : "Install"
                                        danger: modelData.installed
                                        active: !modelData.installed
                                        fixedHeight: 28; radius: 7
                                        enabled: !TabletService.pluginBusy
                                        onClicked: {
                                            if (modelData.installed) TabletService.uninstallPlugin(modelData.installedFolder || modelData.name);
                                            else TabletService.installPlugin(modelData.name);
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ==================== PEN SETTINGS ====================
        TabCard {
            ColumnLayout {
                Layout.fillWidth: true; Layout.margins: 14; spacing: 10
                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    SvgIcon { sourceName: "pen"; iconSize: 15; color: Theme.textSub }
                    Text { Layout.fillWidth: true; text: "Pen Settings"; color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.DemiBold }
                    Text {
                        visible: root.capturingBindingSlot !== ""
                        text: "Press any key to bind (Esc to cancel)..."
                        color: Theme.accent; font.family: Theme.fontMono; font.pixelSize: 10
                    }
                }

                // Tip Binding + Tip Threshold
                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    Text { Layout.preferredWidth: 112; text: "Tip Binding"; color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 12 }
                    TabSelectChip {
                        id: tipBindChip; Layout.fillWidth: true
                        currentText: root._bindingLabel(root.bindingsCfg.TipButton)
                        onClicked: root._openBindingMenu(tipBindChip, "TipButton", root.bindingsCfg.TipButton)
                    }
                    UI.Button {
                        visible: root._isKeyBinding(root.bindingsCfg.TipButton)
                        text: root.capturingBindingSlot === "TipButton" ? "Listening..." : "Set Key"
                        active: root.capturingBindingSlot === "TipButton"
                        subtle: root.capturingBindingSlot !== "TipButton"
                        fixedHeight: 28; radius: 7
                        onClicked: { root.capturingBindingSlot = "TipButton"; keyCaptureScope.forceActiveFocus(); }
                    }
                    MiniNumBox {
                        label: "Thresh"; suffix: "%"; inputWidth: 44
                        valueText: root._fmtExact(root.bindingsCfg.TipActivationThreshold !== undefined ? root.bindingsCfg.TipActivationThreshold : 1, 2)
                        onCommitted: (r) => {
                            const v = Math.max(0, Math.min(100, parseFloat(r) || 1));
                            TabletService.mutateActiveProfile((p) => { if (!p.Bindings) p.Bindings = {}; p.Bindings.TipActivationThreshold = v; }, true);
                        }
                    }
                }

                // Eraser Binding + Eraser Threshold
                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    Text { Layout.preferredWidth: 112; text: "Eraser Binding"; color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 12 }
                    TabSelectChip {
                        id: eraserBindChip; Layout.fillWidth: true
                        currentText: root._bindingLabel(root.bindingsCfg.EraserButton)
                        onClicked: root._openBindingMenu(eraserBindChip, "EraserButton", root.bindingsCfg.EraserButton)
                    }
                    UI.Button {
                        visible: root._isKeyBinding(root.bindingsCfg.EraserButton)
                        text: root.capturingBindingSlot === "EraserButton" ? "Listening..." : "Set Key"
                        active: root.capturingBindingSlot === "EraserButton"
                        subtle: root.capturingBindingSlot !== "EraserButton"
                        fixedHeight: 28; radius: 7
                        onClicked: { root.capturingBindingSlot = "EraserButton"; keyCaptureScope.forceActiveFocus(); }
                    }
                    MiniNumBox {
                        label: "Thresh"; suffix: "%"; inputWidth: 44
                        valueText: root._fmtExact(root.bindingsCfg.EraserActivationThreshold !== undefined ? root.bindingsCfg.EraserActivationThreshold : 1, 2)
                        onCommitted: (r) => {
                            const v = Math.max(0, Math.min(100, parseFloat(r) || 1));
                            TabletService.mutateActiveProfile((p) => { if (!p.Bindings) p.Bindings = {}; p.Bindings.EraserActivationThreshold = v; }, true);
                        }
                    }
                }

                // Pen Button 1 & 2
                Repeater {
                    model: [0, 1]
                    delegate: RowLayout {
                        required property int modelData
                        readonly property var btnArr: Array.isArray(root.bindingsCfg.PenButtons) ? root.bindingsCfg.PenButtons : []
                        readonly property var curBtn: modelData < btnArr.length ? btnArr[modelData] : null
                        readonly property string slotId: "PenButton" + modelData
                        Layout.fillWidth: true; spacing: 8
                        Text { Layout.preferredWidth: 112; text: "Pen Button " + (modelData + 1); color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 12 }
                        TabSelectChip {
                            id: penBtnChip; Layout.fillWidth: true
                            currentText: root._bindingLabel(curBtn)
                            onClicked: root._openBindingMenu(penBtnChip, slotId, curBtn)
                        }
                        UI.Button {
                            visible: root._isKeyBinding(curBtn)
                            text: root.capturingBindingSlot === slotId ? "Listening..." : "Set Key"
                            active: root.capturingBindingSlot === slotId
                            subtle: root.capturingBindingSlot !== slotId
                            fixedHeight: 28; radius: 7
                            onClicked: { root.capturingBindingSlot = slotId; keyCaptureScope.forceActiveFocus(); }
                        }
                    }
                }

                // Miscellaneous flags
                Flow {
                    Layout.fillWidth: true; spacing: 14
                    RowLayout {
                        spacing: 6
                        TabSwitch {
                            checked: Boolean(root.bindingsCfg.DisablePressure)
                            onToggled: (v) => TabletService.mutateActiveProfile((p) => { if (!p.Bindings) p.Bindings = {}; p.Bindings.DisablePressure = v; }, true)
                        }
                        Text { text: "Disable Pressure"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 11 }
                    }
                    RowLayout {
                        spacing: 6
                        TabSwitch {
                            checked: Boolean(root.bindingsCfg.DisableTilt)
                            onToggled: (v) => TabletService.mutateActiveProfile((p) => { if (!p.Bindings) p.Bindings = {}; p.Bindings.DisableTilt = v; }, true)
                        }
                        Text { text: "Disable Tilt"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 11 }
                    }
                    RowLayout {
                        spacing: 6
                        TabSwitch {
                            checked: Boolean(root.bindingsCfg.EnableDragBindings)
                            onToggled: (v) => TabletService.mutateActiveProfile((p) => { if (!p.Bindings) p.Bindings = {}; p.Bindings.EnableDragBindings = v; }, true)
                        }
                        Text { text: "Drag Bindings"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 11 }
                    }
                }
            }
        }

        // ==================== PAITHOSH CONFIGS (~/.config/paithosh/tablet-profiles) ====================
        TabCard {
            ColumnLayout {
                Layout.fillWidth: true; Layout.margins: 14; spacing: 10
                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    SvgIcon { sourceName: "folder"; iconSize: 15; color: Theme.textSub }
                    Text {
                        Layout.fillWidth: true; Layout.minimumWidth: 0
                        text: "Paithosh Tablet Configs"
                        color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    Text {
                        visible: TabletService.profileStatus !== ""
                        Layout.maximumWidth: 240
                        text: TabletService.profileStatus
                        color: Theme.accent; font.family: Theme.fontSans; font.pixelSize: 11
                        elide: Text.ElideRight
                    }
                }

                RowLayout {
                    Layout.fillWidth: true; spacing: 6
                    TabSelectChip {
                        id: profPickChip
                        Layout.preferredWidth: 165
                        currentText: TabletService.profiles.length > 0 ? (TabletService.activeProfileName || TabletService.profiles[0].name) : "No saved profiles"
                        onClicked: {
                            const items = (TabletService.profiles || []).map((p) => ({
                                text: p.name,
                                shortcut: p.filterCount + "f",
                                checked: p.name === TabletService.activeProfileName,
                                action: () => {
                                    root.profileNameInput = p.name;
                                    TabletService.loadProfile(p.name);
                                }
                            }));
                            if (items.length === 0) items.push({ text: "No saved profiles", enabled: false });
                            root._openSelectMenu(profPickChip, items, 210, 220);
                        }
                    }
                    Rectangle {
                        Layout.fillWidth: true; implicitHeight: 30; height: 30; radius: 8; clip: true
                        color: Theme.surfaceRaised; border.width: 1; border.color: Theme.borderSubtle
                        AnimatedTextInput {
                            id: profNameBox
                            anchors.fill: parent; anchors.leftMargin: 9; anchors.rightMargin: 9
                            verticalAlignment: TextInput.AlignVCenter
                            textColor: Theme.text; font.family: Theme.fontMono; font.pixelSize: 11; clip: true
                            Component.onCompleted: text = root.profileNameInput
                            onTextChanged: root.profileNameInput = text
                            Keys.onEscapePressed: (ev) => { focus = false; ev.accepted = true; }
                            Connections {
                                target: root
                                function onProfileNameInputChanged() {
                                    if (!profNameBox.activeFocus && profNameBox.text !== root.profileNameInput) {
                                        profNameBox.text = root.profileNameInput;
                                    }
                                }
                            }
                            Text {
                                anchors.fill: parent; verticalAlignment: Text.AlignVCenter
                                text: "Profile name..."; color: Theme.textMuted; font: profNameBox.font
                                visible: profNameBox.text.length === 0; elide: Text.ElideRight
                            }
                        }
                    }
                    UI.Button {
                        text: "Save"
                        active: true; fixedHeight: 30; radius: 8
                        onClicked: TabletService.saveProfile(root.profileNameInput)
                    }
                    UI.Button {
                        visible: TabletService.profiles.length > 0 && root.profileNameInput !== ""
                        iconName: "trash"; danger: true; fixedHeight: 30; fixedWidth: 30; radius: 8
                        onClicked: TabletService.deleteProfile(root.profileNameInput)
                    }
                }

                Flow {
                    Layout.fillWidth: true; spacing: 6
                    UI.Button {
                        text: "Import File"
                        iconName: "download"; subtle: true; fixedHeight: 28; radius: 8
                        onClicked: TabletService.importProfileFromFile()
                    }
                    UI.Button {
                        text: "Export File"
                        iconName: "upload"; subtle: true; fixedHeight: 28; radius: 8
                        onClicked: TabletService.exportProfileToFile(root.profileNameInput)
                    }
                    UI.Button {
                        text: "Copy JSON"
                        iconName: "copy"; subtle: true; fixedHeight: 28; radius: 8
                        onClicked: TabletService.copyProfileJson(root.profileNameInput)
                    }
                    UI.Button {
                        text: root.pasteImportOpen ? "Hide Paste" : "Paste JSON"
                        iconName: "clipboard"; subtle: true; fixedHeight: 28; radius: 8
                        onClicked: root.pasteImportOpen = !root.pasteImportOpen
                    }
                }

                // Inline quick JSON paste import box
                ColumnLayout {
                    visible: root.pasteImportOpen
                    Layout.fillWidth: true; spacing: 6
                    Rectangle {
                        Layout.fillWidth: true; height: 74; radius: 8; clip: true
                        color: Theme.surfaceRaised; border.width: 1; border.color: Theme.borderSubtle
                        Flickable {
                            anchors.fill: parent; anchors.margins: 8; clip: true
                            contentHeight: pasteEdit.paintedHeight
                            boundsBehavior: Flickable.StopAtBounds
                            TextEdit {
                                id: pasteEdit
                                width: parent.width
                                color: Theme.text; font.family: Theme.fontMono; font.pixelSize: 10
                                wrapMode: TextEdit.WrapAnywhere
                                text: root.pasteImportText
                                onTextChanged: root.pasteImportText = text
                            }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Item { Layout.fillWidth: true }
                        UI.Button {
                            text: "Adapt & Load"
                            active: true; fixedHeight: 28; radius: 8
                            enabled: root.pasteImportText.trim().length > 0
                            onClicked: {
                                TabletService.importProfileJson(root.pasteImportText);
                                root.pasteImportOpen = false;
                                root.pasteImportText = "";
                            }
                        }
                    }
                }

                // Missing Plugins Banner after Import
                Rectangle {
                    visible: TabletService.missingImportPlugins.length > 0
                    Layout.fillWidth: true; implicitHeight: missCol.implicitHeight + 14
                    radius: 9; clip: true
                    color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.12)
                    border.width: 1; border.color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.42)
                    RowLayout {
                        id: missCol; anchors.fill: parent; anchors.margins: 7; spacing: 8
                        SvgIcon { sourceName: "alert-triangle"; iconSize: 14; color: Theme.warn }
                        Text {
                            Layout.fillWidth: true; Layout.minimumWidth: 0
                            text: "Missing plugin(s): " + TabletService.missingImportPlugins.map((m) => m.name).join(", ")
                            color: Theme.warn; font.family: Theme.fontSans; font.pixelSize: 11; wrapMode: Text.WordWrap
                        }
                        UI.Button {
                            text: TabletService.pluginBusy ? "Installing..." : "Install Missing"
                            active: true; fixedHeight: 26; radius: 7
                            enabled: !TabletService.pluginBusy
                            onClicked: TabletService.installMissingImportPlugins()
                        }
                    }
                }
            }
        }
    }
}
