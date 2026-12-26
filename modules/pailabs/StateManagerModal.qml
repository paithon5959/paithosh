import QtQuick
import QtQuick.Layouts
import qs
import qs.components
import qs.components.common
import qs.components.ui as UI
import "PailabsSchema.js" as Schema

UI.Modal {
    id: root

    required property var service
    required property var api

    property string activeTab: "vars" // "vars" | "usage" | "flow"
    property string newStateType: "string"
    property bool newStateBoolDefault: false
    property bool newStatePersist: false
    property string formError: ""
    property string editingKey: ""
    property string editDraftValue: ""
    property string usageFilterKey: ""

    readonly property var stateList: {
        if (service) {
            void service.treeRevision;
            void service.propRevision;
        }
        return (service && service.activeProject && Array.isArray(service.activeProject.state))
            ? service.activeProject.state : [];
    }

    readonly property var analysis: {
        if (service) {
            void service.treeRevision;
            void service.propRevision;
        }
        return Schema.analyzeStateUsage(service ? service.activeProject : null);
    }

    readonly property var usageRows: {
        const byKey = (analysis && analysis.byKey) ? analysis.byKey : {};
        const order = [];
        const decl = (analysis && Array.isArray(analysis.declaredOrder)) ? analysis.declaredOrder : [];
        const miss = (analysis && Array.isArray(analysis.missingKeys)) ? analysis.missingKeys : [];
        for (let i = 0; i < decl.length; ++i) order.push(decl[i]);
        for (let i = 0; i < miss.length; ++i) order.push(miss[i]);
        const out = [];
        for (let i = 0; i < order.length; ++i) {
            const k = order[i];
            if (usageFilterKey !== "" && k !== usageFilterKey) continue;
            const bucket = byKey[k];
            if (bucket) out.push(bucket);
        }
        return out;
    }

    readonly property var flowList: (analysis && Array.isArray(analysis.flows)) ? analysis.flows : []

    readonly property var standaloneReaders: {
        const out = [];
        const byKey = (analysis && analysis.byKey) ? analysis.byKey : {};
        const keys = Object.keys(byKey);
        for (let i = 0; i < keys.length; ++i) {
            const b = byKey[keys[i]];
            if (b && b.reads > 0 && b.writes === 0) out.push(b);
        }
        return out;
    }

    title: "App State"
    subtitle: "Create shared values, see where each one is used, and trace how they exchange data."
    cardWidth: 660
    cancelText: "Done"
    confirmText: ""

    function resetForm() {
        newStateType = "string";
        newStateBoolDefault = false;
        newStatePersist = false;
        formError = "";
        editingKey = "";
        editDraftValue = "";
        usageFilterKey = "";
        if (keyInput) keyInput.clear();
        if (defaultInput) defaultInput.clear();
    }

    function openManager() {
        activeTab = "vars";
        resetForm();
        Qt.callLater(function() {
            if (varsFlick) {
                varsFlick.contentY = Math.max(0, varsFlick.contentHeight - varsFlick.height);
            }
            if (keyInput) keyInput.forceFocus();
        });
    }

    function _formatValue(val) {
        if (val === undefined || val === null) return "";
        if (typeof val === "boolean") return val ? "true" : "false";
        return String(val);
    }

    function _typeLabel(t) {
        if (t === "int") return "Int";
        if (t === "real") return "Decimal";
        if (t === "bool") return "Bool";
        return "Text";
    }

    function _modeLabel(mode) {
        if (mode === "two-way") return "Two-way";
        if (mode === "write") return "Writes";
        return "Reads";
    }

    function _modeColor(mode) {
        if (mode === "two-way") return Theme.accent;
        if (mode === "write") return Theme.warn;
        return Theme.textSub;
    }

    function _inputValue(field) {
        if (!field) return "";
        if (field.composedText !== undefined) return String(field.composedText).trim();
        return String(field.text || "").trim();
    }

    function addStateVar() {
        if (!service) return;
        const rawKey = _inputValue(keyInput);
        if (!rawKey) {
            formError = "Please enter a name for the state variable.";
            if (keyInput) keyInput.shake();
            return;
        }
        if (!/^[a-zA-Z_][a-zA-Z0-9_]*$/.test(rawKey)) {
            formError = "Use letters, numbers, and underscores only (start with a letter or _).";
            if (keyInput) keyInput.shake();
            return;
        }

        const rawDef = _inputValue(defaultInput);
        let defVal = rawDef;
        if (newStateType === "bool") {
            defVal = newStateBoolDefault;
        } else if (newStateType === "int") {
            if (rawDef === "") {
                defVal = 0;
            } else {
                const parsedInt = Number(rawDef);
                if (!isFinite(parsedInt) || Math.floor(parsedInt) !== parsedInt) {
                    formError = "Default value for Int must be a whole number (e.g. 0, 10).";
                    if (defaultInput) defaultInput.shake();
                    return;
                }
                defVal = parsedInt;
            }
        } else if (newStateType === "real") {
            if (rawDef === "") {
                defVal = 0;
            } else {
                const parsedReal = Number(rawDef);
                if (!isFinite(parsedReal)) {
                    formError = "Default value for Decimal must be a valid number (e.g. 0.5).";
                    if (defaultInput) defaultInput.shake();
                    return;
                }
                defVal = parsedReal;
            }
        }

        let replaced = false;
        const targetType = newStateType;
        const targetPersist = newStatePersist;
        service.mutateActiveProject(function(p) {
            if (!Array.isArray(p.state)) p.state = [];
            const next = [];
            for (let i = 0; i < p.state.length; ++i) {
                const it = p.state[i];
                if (!it) continue;
                if (it.key === rawKey) {
                    replaced = true;
                    continue;
                }
                next.push(it);
            }
            next.push({
                key: rawKey,
                type: targetType,
                defaultValue: defVal,
                persist: targetPersist
            });
            p.state = next;
        }, true);

        formError = "";
        newStateBoolDefault = false;
        if (keyInput) keyInput.clear();
        if (defaultInput) defaultInput.clear();
        if (api && typeof api.notifyStatus === "function") {
            api.notifyStatus(replaced ? ("Updated state: " + rawKey) : ("Added state: " + rawKey));
        }
        service.playLabsSfx("page-create", 0.62);
        Qt.callLater(function() {
            if (varsFlick) {
                varsFlick.contentY = Math.max(0, varsFlick.contentHeight - varsFlick.height);
            }
            if (keyInput) keyInput.forceFocus();
        });
    }

    function createMissingState(keyName) {
        const k = String(keyName || "").trim();
        if (!k || !service) return;
        service.mutateActiveProject(function(p) {
            if (!Array.isArray(p.state)) p.state = [];
            const exists = p.state.some(function(it) { return it && it.key === k; });
            if (!exists) {
                p.state.push({ key: k, type: "string", defaultValue: "", persist: false });
            }
        }, true);
        if (api && typeof api.notifyStatus === "function") {
            api.notifyStatus("Created state: " + k);
        }
        service.playLabsSfx("page-create", 0.62);
    }

    function deleteStateVar(keyName) {
        if (!service || !keyName) return;
        if (editingKey === keyName) editingKey = "";
        service.mutateActiveProject(function(p) {
            p.state = (p.state || []).filter(function(it) { return it && it.key !== keyName; });
        }, true);
        service.playLabsSfx("drop-trash", 0.62);
    }

    function togglePersist(keyName) {
        if (!service || !keyName) return;
        let nowPersist = false;
        service.mutateActiveProject(function(p) {
            if (!Array.isArray(p.state)) return;
            for (let i = 0; i < p.state.length; ++i) {
                if (p.state[i] && p.state[i].key === keyName) {
                    p.state[i].persist = !Boolean(p.state[i].persist);
                    nowPersist = Boolean(p.state[i].persist);
                    break;
                }
            }
        }, true);
        service.playLabsSfx(nowPersist ? "ui-toggle-on" : "ui-toggle-off", 0.48);
    }

    function startEdit(item) {
        if (!item) return;
        if (editingKey === item.key) {
            editingKey = "";
            return;
        }
        editDraftValue = _formatValue(item.defaultValue);
        editingKey = String(item.key || "");
    }

    function saveEdit(item, rawOverride) {
        if (!service || !item) return;
        const k = String(item.key || "");
        const t = String(item.type || "string");
        let val = "";
        if (t === "bool") {
            val = !Boolean(item.defaultValue);
        } else {
            const raw = String(rawOverride !== undefined ? rawOverride : editDraftValue).trim();
            if (t === "int") {
                const n = Number(raw === "" ? "0" : raw);
                val = isFinite(n) ? Math.round(n) : 0;
            } else if (t === "real") {
                const n = Number(raw === "" ? "0" : raw);
                val = isFinite(n) ? n : 0;
            } else {
                val = raw;
            }
        }
        service.mutateActiveProject(function(p) {
            if (!Array.isArray(p.state)) return;
            for (let i = 0; i < p.state.length; ++i) {
                if (p.state[i] && p.state[i].key === k) {
                    p.state[i].defaultValue = val;
                    break;
                }
            }
        }, true);
        if (t !== "bool") editingKey = "";
    }

    function jumpToNode(pageId, nodeId) {
        if (!service) return;
        if (pageId) service.selectPage(pageId);
        if (nodeId) service.selectNode(nodeId);
        closed();
    }

    // ======================================================================
    // Segment Tab Navigation
    // ======================================================================
    UI.SegmentTab {
        Layout.fillWidth: true
        accentThumb: true
        currentValue: root.activeTab
        options: [
            { value: "vars", label: "Variables", iconName: "layers", tag: String(root.stateList.length) },
            { value: "usage", label: "Usage", iconName: "link", tag: String(root.analysis ? root.analysis.totalRefs : 0) },
            { value: "flow", label: "Flow", iconName: "activity", tag: String(root.flowList.length) }
        ]
        onSelected: (v) => {
            root.activeTab = String(v);
            if (v !== "usage") root.usageFilterKey = "";
        }
    }

    // ======================================================================
    // Content Area (fixed max height with smooth scrolling)
    // ======================================================================
    Item {
        Layout.fillWidth: true
        Layout.preferredHeight: 372
        clip: true

        // ------------------------------------------------------------------
        // TAB 1: VARIABLES (List + Add New State Form)
        // ------------------------------------------------------------------
        ColumnLayout {
            anchors.fill: parent
            opacity: root.activeTab === "vars" ? 1.0 : 0.0
            visible: opacity > 0.01
            spacing: 10
            Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

            // Add State Card
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: addCol.implicitHeight + 20
                radius: Theme.radiusCard
                color: Theme.pillBg
                border.width: 1
                border.color: root.formError !== "" ? Theme.danger : Theme.borderSubtle

                Behavior on border.color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }

                ColumnLayout {
                    id: addCol
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        SvgIcon { sourceName: "plus"; iconSize: 13; color: Theme.textSub }
                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: "New State Variable"
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        Text {
                            text: "Press Enter to add"
                            color: Theme.textMuted
                            font.family: Theme.fontSans
                            font.pixelSize: 10
                        }
                    }

                    // Key Name + Type SegmentTab
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        UI.InputField {
                            id: keyInput
                            Layout.fillWidth: true
                            surface: "card"
                            fontFamily: Theme.fontMono
                            placeholder: "e.g. searchQuery, count, isEnabled"
                            errorText: root.formError
                            onAccepted: root.addStateVar()
                            onTextChanged: if (root.formError !== "") root.formError = ""
                        }

                        UI.SegmentTab {
                            Layout.fillWidth: false
                            Layout.preferredWidth: 236
                            tabHeight: Theme.inputHeight
                            fontSize: 11
                            hideIconsWhenNarrow: true
                            currentValue: root.newStateType
                            options: [
                                { value: "string", label: "Text" },
                                { value: "int", label: "Int" },
                                { value: "real", label: "Dec" },
                                { value: "bool", label: "Bool" }
                            ]
                            onSelected: (v) => {
                                root.newStateType = String(v);
                                root.formError = "";
                            }
                        }
                    }

                    // Default Value + Persist + Add Button
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        UI.InputField {
                            id: defaultInput
                            visible: root.newStateType !== "bool"
                            Layout.fillWidth: false
                            Layout.preferredWidth: 210
                            surface: "card"
                            fontFamily: Theme.fontMono
                            placeholder: root.newStateType === "int" ? "Default (e.g. 0)"
                                : (root.newStateType === "real" ? "Default (e.g. 0.5)" : "Default text (optional)")
                            onAccepted: root.addStateVar()
                        }

                        Rectangle {
                            visible: root.newStateType === "bool"
                            Layout.preferredWidth: 210
                            Layout.preferredHeight: Theme.inputHeight
                            radius: Theme.radiusInput
                            color: Theme.cardBg
                            border.width: 1
                            border.color: Theme.borderSubtle

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 8
                                spacing: 8
                                Text {
                                    Layout.fillWidth: true
                                    text: "Default: " + (root.newStateBoolDefault ? "true" : "false")
                                    color: Theme.textSub
                                    font.family: Theme.fontMono
                                    font.pixelSize: 11
                                }
                                UI.Toggle {
                                    checked: root.newStateBoolDefault
                                    onToggled: (v) => root.newStateBoolDefault = v
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            UI.Checkbox {
                                checked: root.newStatePersist
                                onToggled: (v) => root.newStatePersist = v
                            }
                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: "Remember after restart"
                                color: Theme.textSub
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                                elide: Text.ElideRight
                            }
                        }

                        UI.Button {
                            variant: "primary"
                            text: "Add State"
                            iconName: "plus"
                            fixedHeight: Theme.inputHeight
                            onClicked: root.addStateVar()
                        }
                    }
                }
            }

            // Variable List
            Flickable {
                id: varsFlick
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: width
                contentHeight: varsCol.implicitHeight + 4
                boundsBehavior: Flickable.StopAtBounds

                ColumnLayout {
                    id: varsCol
                    width: parent.width
                    spacing: 6

                    // Empty state
                    Rectangle {
                        visible: root.stateList.length === 0
                        Layout.fillWidth: true
                        Layout.preferredHeight: 88
                        radius: Theme.radiusCard
                        color: Theme.cardBg
                        border.width: 1
                        border.color: Theme.borderSubtle

                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 4
                            SvgIcon {
                                Layout.alignment: Qt.AlignHCenter
                                sourceName: "layers"
                                iconSize: 18
                                color: Theme.textMuted
                            }
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: "No state variables yet"
                                color: Theme.textSub
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                            }
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: "Add one above to share values between controls and commands."
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                            }
                        }
                    }

                    Repeater {
                        model: root.stateList
                        delegate: Rectangle {
                            id: varRow
                            required property var modelData
                            readonly property string k: String((modelData && modelData.key) || "")
                            readonly property string t: String((modelData && modelData.type) || "string")
                            readonly property bool isEditing: root.editingKey === k
                            readonly property var bucket: (root.analysis && root.analysis.byKey) ? root.analysis.byKey[k] : null
                            readonly property int useCount: (bucket && Array.isArray(bucket.uses)) ? bucket.uses.length : 0

                            Layout.fillWidth: true
                            Layout.preferredHeight: isEditing ? 88 : 46
                            radius: Theme.radiusControl
                            color: varHover.hovered ? Theme.cardHover : Theme.cardBg
                            border.width: 1
                            border.color: isEditing
                                ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45)
                                : Theme.borderSubtle
                            clip: true

                            Behavior on Layout.preferredHeight { enabled: !Theme.reduceMotion; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                            Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }

                            HoverHandler { id: varHover }

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 8
                                anchors.topMargin: 6
                                anchors.bottomMargin: 6
                                spacing: 6

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 34
                                    spacing: 8

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        spacing: 1

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            Text {
                                                text: varRow.k
                                                color: Theme.text
                                                font.family: Theme.fontMono
                                                font.pixelSize: 12
                                                font.weight: Font.DemiBold
                                                elide: Text.ElideRight
                                            }
                                            Rectangle {
                                                radius: 5
                                                implicitWidth: typeLbl.implicitWidth + 8
                                                implicitHeight: 16
                                                color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.08)
                                                Text {
                                                    id: typeLbl
                                                    anchors.centerIn: parent
                                                    text: root._typeLabel(varRow.t)
                                                    color: Theme.textSub
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 9
                                                }
                                            }
                                            Rectangle {
                                                visible: Boolean(varRow.modelData && varRow.modelData.persist)
                                                radius: 5
                                                implicitWidth: savedLbl.implicitWidth + 8
                                                implicitHeight: 16
                                                color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
                                                Text {
                                                    id: savedLbl
                                                    anchors.centerIn: parent
                                                    text: "Saved"
                                                    color: Theme.accent
                                                    font.family: Theme.fontSans
                                                    font.pixelSize: 9
                                                    font.weight: Font.DemiBold
                                                }
                                            }
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            text: "Default: " + (root._formatValue(varRow.modelData.defaultValue) !== "" ? root._formatValue(varRow.modelData.defaultValue) : "(empty)")
                                            color: Theme.textMuted
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
                                            elide: Text.ElideRight
                                        }
                                    }

                                    // Usage chip (click jumps to Usage tab filtered to this state)
                                    Rectangle {
                                        radius: 6
                                        implicitWidth: useRow.implicitWidth + 12
                                        implicitHeight: 24
                                        color: useChipMouse.containsMouse
                                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.16)
                                            : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.06)
                                        border.width: 1
                                        border.color: useChipMouse.containsMouse
                                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.40)
                                            : Theme.borderSubtle
                                        scale: useChipMouse.pressed ? Theme.pressScaleBtn : 1.0

                                        Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                                        Behavior on scale { enabled: !Theme.reduceMotion; NumberAnimation { duration: 140; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                        RowLayout {
                                            id: useRow
                                            anchors.centerIn: parent
                                            spacing: 4
                                            SvgIcon {
                                                sourceName: "link"
                                                iconSize: 10
                                                color: varRow.useCount > 0 ? Theme.textSub : Theme.textMuted
                                            }
                                            Text {
                                                text: varRow.useCount > 0 ? (varRow.useCount + (varRow.useCount === 1 ? " use" : " uses")) : "Unused"
                                                color: varRow.useCount > 0 ? Theme.text : Theme.textMuted
                                                font.family: Theme.fontMono
                                                font.pixelSize: 10
                                            }
                                        }
                                        MouseArea {
                                            id: useChipMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            onClicked: {
                                                root.usageFilterKey = varRow.k;
                                                root.activeTab = "usage";
                                            }
                                        }
                                    }

                                    UI.Button {
                                        visible: varRow.t === "bool"
                                        variant: "secondary"
                                        text: Boolean(varRow.modelData.defaultValue) ? "true" : "false"
                                        fixedHeight: 24
                                        fontSize: 10
                                        fontFamily: Theme.fontMono
                                        onClicked: root.saveEdit(varRow.modelData)
                                    }

                                    UI.Button {
                                        visible: varRow.t !== "bool"
                                        variant: "subtle"
                                        iconName: "edit"
                                        fixedWidth: 26
                                        fixedHeight: 26
                                        horizontalPadding: 0
                                        onClicked: root.startEdit(varRow.modelData)
                                    }

                                    UI.Button {
                                        variant: "subtle"
                                        iconName: "trash"
                                        fixedWidth: 26
                                        fixedHeight: 26
                                        horizontalPadding: 0
                                        onClicked: root.deleteStateVar(varRow.k)
                                    }
                                }

                                // Inline editor row for non-bool values
                                RowLayout {
                                    visible: varRow.isEditing && varRow.t !== "bool"
                                    Layout.fillWidth: true
                                    spacing: 8

                                    UI.InputField {
                                        id: editField
                                        Layout.fillWidth: true
                                        surface: "pill"
                                        fieldHeight: 28
                                        fontFamily: Theme.fontMono
                                        placeholder: "Default value"
                                        onAccepted: root.saveEdit(varRow.modelData, composedText)
                                        onTextChanged: if (inputFocused) root.editDraftValue = composedText
                                        Connections {
                                            target: root
                                            function onEditingKeyChanged() {
                                                if (varRow.isEditing) {
                                                    editField.text = root.editDraftValue;
                                                    Qt.callLater(function() { editField.forceFocus(); editField.selectAll(); });
                                                }
                                            }
                                        }
                                    }

                                    UI.Button {
                                        variant: "secondary"
                                        text: Boolean(varRow.modelData.persist) ? "Saved" : "Temp"
                                        fixedHeight: 28
                                        fontSize: 11
                                        onClicked: root.togglePersist(varRow.k)
                                    }

                                    UI.Button {
                                        variant: "primary"
                                        text: "Save"
                                        fixedHeight: 28
                                        fontSize: 11
                                        onClicked: root.saveEdit(varRow.modelData, editField.composedText)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ------------------------------------------------------------------
        // TAB 2: USAGE (Who is using each state?)
        // ------------------------------------------------------------------
        ColumnLayout {
            anchors.fill: parent
            opacity: root.activeTab === "usage" ? 1.0 : 0.0
            visible: opacity > 0.01
            spacing: 8
            Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

            // Optional filter banner when jumped from Variables tab
            Rectangle {
                visible: root.usageFilterKey !== ""
                Layout.fillWidth: true
                Layout.preferredHeight: 32
                radius: Theme.radiusControl
                color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.12)
                border.width: 1
                border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.35)

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 6
                    spacing: 8
                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: "Showing usages for \"" + root.usageFilterKey + "\""
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        elide: Text.ElideRight
                    }
                    UI.Button {
                        variant: "subtle"
                        text: "Show All"
                        fixedHeight: 22
                        fontSize: 10
                        onClicked: root.usageFilterKey = ""
                    }
                }
            }

            Flickable {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: width
                contentHeight: usageCol.implicitHeight + 4
                boundsBehavior: Flickable.StopAtBounds

                ColumnLayout {
                    id: usageCol
                    width: parent.width
                    spacing: 8

                    Rectangle {
                        visible: root.usageRows.length === 0
                        Layout.fillWidth: true
                        Layout.preferredHeight: 110
                        radius: Theme.radiusCard
                        color: Theme.cardBg
                        border.width: 1
                        border.color: Theme.borderSubtle

                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 4
                            SvgIcon { Layout.alignment: Qt.AlignHCenter; sourceName: "link"; iconSize: 18; color: Theme.textMuted }
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: "No state references found"
                                color: Theme.textSub
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                            }
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: "Select a control in the Inspector and bind it to a state variable."
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                            }
                        }
                    }

                    Repeater {
                        model: root.usageRows
                        delegate: Rectangle {
                            id: usageGroup
                            required property var modelData
                            readonly property string k: String((modelData && modelData.key) || "")
                            readonly property bool isMissing: Boolean(modelData && !modelData.declared)
                            readonly property var uses: (modelData && Array.isArray(modelData.uses)) ? modelData.uses : []

                            Layout.fillWidth: true
                            Layout.preferredHeight: ugCol.implicitHeight + 18
                            radius: Theme.radiusCard
                            color: Theme.cardBg
                            border.width: 1
                            border.color: isMissing
                                ? Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.45)
                                : Theme.borderSubtle

                            ColumnLayout {
                                id: ugCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 9
                                spacing: 6

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    Text {
                                        text: usageGroup.k
                                        color: Theme.text
                                        font.family: Theme.fontMono
                                        font.pixelSize: 12
                                        font.weight: Font.DemiBold
                                    }
                                    Rectangle {
                                        visible: usageGroup.isMissing
                                        radius: 5
                                        implicitWidth: missLbl.implicitWidth + 8
                                        implicitHeight: 16
                                        color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.16)
                                        Text {
                                            id: missLbl
                                            anchors.centerIn: parent
                                            text: "Not defined"
                                            color: Theme.warn
                                            font.family: Theme.fontSans
                                            font.pixelSize: 9
                                            font.weight: Font.DemiBold
                                        }
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: usageGroup.uses.length === 0
                                            ? "Not used by any control yet"
                                            : (usageGroup.modelData.reads + " read • " + usageGroup.modelData.writes + " write")
                                        color: Theme.textMuted
                                        font.family: Theme.fontMono
                                        font.pixelSize: 10
                                        elide: Text.ElideRight
                                    }
                                    UI.Button {
                                        visible: usageGroup.isMissing
                                        variant: "secondary"
                                        text: "Create"
                                        iconName: "plus"
                                        fixedHeight: 24
                                        fontSize: 10
                                        onClicked: root.createMissingState(usageGroup.k)
                                    }
                                }

                                Repeater {
                                    model: usageGroup.uses
                                    delegate: Rectangle {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 38
                                        radius: Math.max(6, Theme.radiusControl - 1)
                                        color: Theme.pillBg
                                        border.width: 1
                                        border.color: Theme.borderSubtle

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 10
                                            anchors.rightMargin: 6
                                            spacing: 8

                                            Rectangle {
                                                radius: 5
                                                implicitWidth: modeTxt.implicitWidth + 10
                                                implicitHeight: 18
                                                color: Qt.rgba(root._modeColor(modelData.mode).r, root._modeColor(modelData.mode).g, root._modeColor(modelData.mode).b, 0.14)
                                                Text {
                                                    id: modeTxt
                                                    anchors.centerIn: parent
                                                    text: root._modeLabel(modelData.mode)
                                                    color: root._modeColor(modelData.mode)
                                                    font.family: Theme.fontSans
                                                    font.pixelSize: 9
                                                    font.weight: Font.DemiBold
                                                }
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                spacing: 0
                                                Text {
                                                    Layout.fillWidth: true
                                                    Layout.minimumWidth: 0
                                                    text: modelData.pageTitle + " • " + modelData.nodeName
                                                    color: Theme.text
                                                    font.family: Theme.fontSans
                                                    font.pixelSize: 11
                                                    font.weight: Font.Medium
                                                    elide: Text.ElideRight
                                                }
                                                Text {
                                                    Layout.fillWidth: true
                                                    Layout.minimumWidth: 0
                                                    text: modelData.detail
                                                    color: Theme.textMuted
                                                    font.family: Theme.fontSans
                                                    font.pixelSize: 10
                                                    elide: Text.ElideRight
                                                }
                                            }

                                            UI.Button {
                                                variant: "subtle"
                                                text: "Select"
                                                fixedHeight: 24
                                                fontSize: 10
                                                onClicked: root.jumpToNode(modelData.pageId, modelData.nodeId)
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

        // ------------------------------------------------------------------
        // TAB 3: FLOW (How states exchange data with each other)
        // ------------------------------------------------------------------
        ColumnLayout {
            anchors.fill: parent
            opacity: root.activeTab === "flow" ? 1.0 : 0.0
            visible: opacity > 0.01
            spacing: 8
            Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

            Flickable {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: width
                contentHeight: flowCol.implicitHeight + 4
                boundsBehavior: Flickable.StopAtBounds

                ColumnLayout {
                    id: flowCol
                    width: parent.width
                    spacing: 8

                    // Empty explanation card
                    Rectangle {
                        visible: root.flowList.length === 0
                        Layout.fillWidth: true
                        Layout.preferredHeight: 116
                        radius: Theme.radiusCard
                        color: Theme.cardBg
                        border.width: 1
                        border.color: Theme.borderSubtle

                        ColumnLayout {
                            anchors.centerIn: parent
                            width: Math.min(460, parent.width - 32)
                            spacing: 4
                            SvgIcon { Layout.alignment: Qt.AlignHCenter; sourceName: "activity"; iconSize: 18; color: Theme.textMuted }
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: "No state exchanges wired yet"
                                color: Theme.textSub
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                            }
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.WordWrap
                                text: "When a button or control runs a CLI command or Set State action using {{state.name}}, the connection between states will appear here."
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                            }
                        }
                    }

                    // Flow cards: [Source] -> (Node • Action) -> [Target]
                    Repeater {
                        model: root.flowList
                        delegate: Rectangle {
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.preferredHeight: fcCol.implicitHeight + 18
                            radius: Theme.radiusCard
                            color: Theme.cardBg
                            border.width: 1
                            border.color: Theme.borderSubtle

                            ColumnLayout {
                                id: fcCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 9
                                spacing: 7

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    // Source chip
                                    Rectangle {
                                        radius: 6
                                        implicitWidth: Math.min(140, srcTxt.implicitWidth + 14)
                                        implicitHeight: 24
                                        color: modelData.from !== ""
                                            ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.08)
                                            : Theme.pillBg
                                        border.width: 1
                                        border.color: Theme.borderSubtle
                                        Text {
                                            id: srcTxt
                                            anchors.centerIn: parent
                                            width: Math.min(implicitWidth, 126)
                                            text: modelData.from !== "" ? modelData.from : "User event"
                                            color: modelData.from !== "" ? Theme.text : Theme.textMuted
                                            font.family: modelData.from !== "" ? Theme.fontMono : Theme.fontSans
                                            font.pixelSize: 11
                                            elide: Text.ElideRight
                                        }
                                    }

                                    SvgIcon { sourceName: "arrow-right"; iconSize: 12; color: Theme.textMuted }

                                    // Action step
                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        implicitHeight: 24
                                        radius: 6
                                        color: Theme.pillBg
                                        border.width: 1
                                        border.color: Theme.borderSubtle
                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 8
                                            anchors.rightMargin: 8
                                            spacing: 5
                                            Text {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                text: modelData.nodeName + " • " + modelData.via
                                                color: Theme.textSub
                                                font.family: Theme.fontSans
                                                font.pixelSize: 10
                                                elide: Text.ElideRight
                                            }
                                        }
                                    }

                                    SvgIcon { sourceName: "arrow-right"; iconSize: 12; color: Theme.accent }

                                    // Target state chip
                                    Rectangle {
                                        radius: 6
                                        implicitWidth: Math.min(140, tgtTxt.implicitWidth + 14)
                                        implicitHeight: 24
                                        color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
                                        border.width: 1
                                        border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.35)
                                        Text {
                                            id: tgtTxt
                                            anchors.centerIn: parent
                                            width: Math.min(implicitWidth, 126)
                                            text: modelData.to
                                            color: Theme.accent
                                            font.family: Theme.fontMono
                                            font.pixelSize: 11
                                            font.weight: Font.DemiBold
                                            elide: Text.ElideRight
                                        }
                                    }

                                    UI.Button {
                                        variant: "subtle"
                                        text: "Open"
                                        fixedHeight: 24
                                        fontSize: 10
                                        onClicked: root.jumpToNode(modelData.pageId, modelData.nodeId)
                                    }
                                }

                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: modelData.summary
                                    color: Theme.textMuted
                                    font.family: Theme.fontSans
                                    font.pixelSize: 11
                                    wrapMode: Text.WordWrap
                                }
                            }
                        }
                    }

                    // Read-only display states section for completeness
                    UI.SectionLabel {
                        visible: root.standaloneReaders.length > 0
                        text: "Display Only (Read by UI)"
                    }
                    Flow {
                        visible: root.standaloneReaders.length > 0
                        Layout.fillWidth: true
                        spacing: 6
                        Repeater {
                            model: root.standaloneReaders
                            delegate: Rectangle {
                                required property var modelData
                                radius: 6
                                implicitWidth: roRow.implicitWidth + 14
                                implicitHeight: 24
                                color: Theme.cardBg
                                border.width: 1
                                border.color: Theme.borderSubtle
                                RowLayout {
                                    id: roRow
                                    anchors.centerIn: parent
                                    spacing: 5
                                    SvgIcon { sourceName: "eye"; iconSize: 11; color: Theme.textMuted }
                                    Text {
                                        text: modelData.key + " (" + modelData.reads + ")"
                                        color: Theme.textSub
                                        font.family: Theme.fontMono
                                        font.pixelSize: 10
                                    }
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: {
                                        root.usageFilterKey = modelData.key;
                                        root.activeTab = "usage";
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
