import QtQuick
import QtQuick.Layouts
import qs
import qs.components
import qs.components.common
import qs.components.ui as UI
import "PailabsSchema.js" as Schema

Rectangle {
    id: root

    required property var service
    required property var menuHost

    Layout.preferredWidth: 304
    Layout.fillHeight: true
    color: Theme.pillBg
    clip: true

    readonly property var node: {
        if (service) void service.treeRevision;
        return service ? service.selectedNode : null;
    }
    readonly property var activePage: {
        if (service) {
            void service.treeRevision;
            void service.propRevision;
        }
        return service ? service.activePage : null;
    }
    readonly property string nodeId: node ? String(node.id || "") : ""
    readonly property bool isPageRoot: Boolean(service && service.activePage && service.activePage.root && nodeId === service.activePage.root.id)
    readonly property bool isRoot: Boolean(service && nodeId && service.isRootNodeId(nodeId))
    readonly property var parentNode: {
        if (service) void service.treeRevision;
        if (!service || !nodeId) return null;
        const r = service.rootForNode(nodeId);
        const info = r ? Schema.findParent(r, nodeId) : null;
        return info ? info.parent : null;
    }
    readonly property string parentLabel: parentNode ? String(parentNode.name || parentNode.type || "Parent") : "Parent"
    readonly property bool isFrame: Boolean(node && node.kind === "frame")
    readonly property bool isCustom: Boolean(node && node.kind === "custom")
    readonly property string ntype: node ? String(node.type || "") : ""
    readonly property var props: {
        if (service) {
            void service.propRevision;
            void service.treeRevision;
        }
        if (service && nodeId) {
            const live = service.getNode(nodeId);
            if (live && live.props) return live.props;
        }
        return (node && node.props) ? node.props : ({});
    }
    readonly property var layoutCfg: {
        if (service) {
            void service.propRevision;
            void service.treeRevision;
        }
        if (service && nodeId) {
            const live = service.getNode(nodeId);
            if (live && live.layout) return live.layout;
        }
        return (node && node.layout) ? node.layout : ({});
    }
    readonly property var bindings: (node && node.bindings) ? node.bindings : ({})
    readonly property var events: {
        if (service) {
            void service.propRevision;
            void service.treeRevision;
        }
        if (service && nodeId) {
            const live = service.getNode(nodeId);
            if (live && live.events) return live.events;
        }
        return (node && node.events) ? node.events : ({});
    }
    readonly property var eventNames: Schema.eventsForNode(node)

    readonly property var stateOptions: {
        if (service) void service.treeRevision;
        const list = [{ value: "", label: "(None)" }];
        const st = (service && service.activeProject && Array.isArray(service.activeProject.state))
            ? service.activeProject.state : [];
        for (let i = 0; i < st.length; ++i) {
            if (st[i] && st[i].key) list.push({ value: st[i].key, label: st[i].key + " (" + (st[i].type || "str") + ")" });
        }
        return list;
    }

    readonly property var pageOptions: {
        if (service) void service.treeRevision;
        const list = [];
        const ps = (service && service.activeProject && Array.isArray(service.activeProject.pages))
            ? service.activeProject.pages : [];
        for (let i = 0; i < ps.length; ++i) {
            if (ps[i]) list.push({ value: ps[i].id, label: (ps[i].title || ps[i].id) + " [" + (ps[i].kind || "screen") + "]" });
        }
        return list;
    }

    readonly property var customMeta: {
        if (!isCustom || !service || !service.activeProject) return null;
        const list = service.activeProject.customComponents || [];
        const cname = String(props.componentName || ntype || "");
        for (let i = 0; i < list.length; ++i) {
            if (list[i] && list[i].name === cname) return list[i];
        }
        return null;
    }

    readonly property var iconOptions: [{ value: "", label: "(None)" }].concat(
        Schema.ICON_CHOICES.map(function(n) { return { value: n, label: n, iconName: n }; })
    )

    function patchNode(fn, recordUndo) {
        if (!service || !nodeId) return;
        const targetId = nodeId;
        service.mutateActiveProject(function(proj) {
            const pg = proj.pages.find(function(p) { return p.id === service.selectedPageId; });
            if (!pg || !pg.root) return;
            const n = Schema.findNode(pg.root, targetId);
            if (n) fn(n);
        }, recordUndo !== false);
    }

    function setProp(key, val) {
        if (!service || !nodeId) return;
        service.updateNodeField(nodeId, "prop", key, val);
    }

    function setLayout(key, val) {
        if (!service || !nodeId) return;
        service.updateNodeField(nodeId, "layout", key, val);
    }

    function setBinding(propKey, stateKey) {
        patchNode(function(n) {
            if (!n.bindings) n.bindings = {};
            if (!stateKey) delete n.bindings[propKey];
            else n.bindings[propKey] = stateKey;
        }, true);
    }

    function setVisibleWhen(field, val) {
        patchNode(function(n) {
            if (field === "stateKey") {
                const k = String(val || "").trim();
                if (!k) {
                    delete n.visibleWhen;
                } else {
                    const prev = (n.visibleWhen && typeof n.visibleWhen === "object") ? n.visibleWhen : {};
                    n.visibleWhen = {
                        stateKey: k,
                        op: prev.op || "eq",
                        value: prev.value !== undefined ? prev.value : ""
                    };
                }
                return;
            }
            if (!n.visibleWhen || !n.visibleWhen.stateKey) return;
            const next = Object.assign({}, n.visibleWhen);
            next[field] = val;
            n.visibleWhen = next;
        }, true);
    }

    function setContextHover(field, val) {
        patchNode(function(n) {
            const prev = (n.contextHover && typeof n.contextHover === "object") ? n.contextHover : {};
            const next = {
                enabled: prev.enabled !== undefined ? Boolean(prev.enabled) : false,
                title: prev.title !== undefined ? String(prev.title) : "",
                description: prev.description !== undefined ? String(prev.description) : "",
                mediaSource: prev.mediaSource !== undefined ? String(prev.mediaSource) : "",
                mediaType: prev.mediaType !== undefined ? String(prev.mediaType) : "auto",
                placement: prev.placement !== undefined ? String(prev.placement) : "auto",
                followCursor: prev.followCursor !== undefined ? Boolean(prev.followCursor) : false,
                delayMs: prev.delayMs !== undefined ? Number(prev.delayMs) : 500,
                details: Array.isArray(prev.details) ? prev.details.slice() : []
            };
            next[field] = val;
            if (field === "enabled" && !val && root.service && root.node && root.service.previewHoverNodeId === root.node.id) {
                root.service.previewHoverNodeId = "";
            }
            n.contextHover = next;
        }, true);
    }

    function addContextHoverDetail() {
        patchNode(function(n) {
            if (!n.contextHover || typeof n.contextHover !== "object") n.contextHover = { enabled: true };
            const next = Object.assign({}, n.contextHover);
            const arr = Array.isArray(next.details) ? next.details.slice() : [];
            arr.push({ label: "Metric", value: "0 ms" });
            next.details = arr;
            n.contextHover = next;
        }, true);
    }

    function updateContextHoverDetail(idx, field, val) {
        patchNode(function(n) {
            if (!n.contextHover || !Array.isArray(n.contextHover.details) || idx < 0 || idx >= n.contextHover.details.length) return;
            const next = Object.assign({}, n.contextHover);
            const arr = next.details.slice();
            const row = Object.assign({}, arr[idx]);
            row[field] = val;
            arr[idx] = row;
            next.details = arr;
            n.contextHover = next;
        }, true);
    }

    function removeContextHoverDetail(idx) {
        patchNode(function(n) {
            if (!n.contextHover || !Array.isArray(n.contextHover.details)) return;
            const next = Object.assign({}, n.contextHover);
            const arr = next.details.slice();
            arr.splice(idx, 1);
            next.details = arr;
            n.contextHover = next;
        }, true);
    }

    function addAction(evName) {
        patchNode(function(n) {
            if (!n.events) n.events = {};
            if (!Array.isArray(n.events[evName])) n.events[evName] = [];
            n.events[evName].push({
                type: "run_cli",
                command: "echo",
                argsText: "{{backendDir}}",
                parseMode: "text",
                targetState: ""
            });
        }, true);
    }

    function removeAction(evName, idx) {
        patchNode(function(n) {
            if (!n.events || !Array.isArray(n.events[evName])) return;
            n.events[evName].splice(idx, 1);
        }, true);
    }

    function updateAction(evName, idx, key, val) {
        if (!service || !nodeId) return;
        service.updateNodeField(nodeId, "action", { evName: evName, idx: idx, field: key }, val);
    }

    function bindPropKeyForNode() {
        if (ntype === "toggle" || ntype === "checkbox") return "checked";
        if (ntype === "slider" || ntype === "progressBar") return "value";
        if (ntype === "dropdown" || ntype === "segmentTab") return "currentValue";
        if (ntype === "tabView") return "activeTab";
        if (ntype === "multiSelect") return "selectedValues";
        if (ntype === "advancedSection") return "expanded";
        if (ntype === "heading" || ntype === "text" || ntype === "sectionLabel" || ntype === "button" || ntype === "inputField") return "text";
        if (ntype === "largeButton" || ntype === "hubCard" || ntype === "settingRow") return "title";
        return "";
    }

    // Left divider
    Rectangle {
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        width: 1
        color: Theme.borderSubtle
    }

    // Reusable field that doesn't stomp user typing
    component PropInput: ColumnLayout {
        id: pf
        property string label: ""
        property string value: ""
        property string resetKey: root.nodeId
        property bool mono: false
        property string placeholder: ""
        signal edited(string val)

        Layout.fillWidth: true
        spacing: 4

        Text {
            visible: pf.label !== ""
            text: pf.label
            color: Theme.textMuted
            font.family: Theme.fontSans
            font.pixelSize: 10
        }

        UI.InputField {
            id: pfInput
            Layout.fillWidth: true
            fieldHeight: 28
            fontSize: 11
            fontFamily: pf.mono ? Theme.fontMono : Theme.fontSans
            placeholder: pf.placeholder
            Component.onCompleted: text = pf.value
            Connections {
                target: pf
                function onResetKeyChanged() {
                    if (pfInput.text !== pf.value) pfInput.text = pf.value;
                }
                function onValueChanged() {
                    if (!pfInput.inputFocused && pfInput.text !== pf.value) {
                        pfInput.text = pf.value;
                    }
                }
            }
            onTextChanged: {
                if (inputFocused) pf.edited(text);
            }
        }
    }

    // Empty state
    Text {
        visible: !root.node
        anchors.centerIn: parent
        text: "Select a node to inspect"
        color: Theme.textMuted
        font.family: Theme.fontSans
        font.pixelSize: 12
    }

    Flickable {
        visible: Boolean(root.node)
        anchors.fill: parent
        anchors.margins: 12
        anchors.leftMargin: 13
        clip: true
        contentWidth: width
        contentHeight: inspCol.implicitHeight + 24
        boundsBehavior: Flickable.StopAtBounds

        ColumnLayout {
            id: inspCol
            width: parent.width
            spacing: 12

            // Identity Card
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: idCol.implicitHeight + 18
                radius: Theme.radiusCard
                color: Theme.cardBg
                border.width: 1
                border.color: Theme.borderSubtle

                ColumnLayout {
                    id: idCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 9
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: (root.node ? root.node.kind : "") + " • " + root.ntype
                            color: Theme.textMuted
                            font.family: Theme.fontMono
                            font.pixelSize: 10
                            elide: Text.ElideRight
                        }
                        Text {
                            text: "#" + root.nodeId.slice(-6)
                            color: Theme.textMuted
                            font.family: Theme.fontMono
                            font.pixelSize: 10
                        }
                    }

                    PropInput {
                        label: "Layer name"
                        value: root.node ? String(root.node.name || "") : ""
                        onEdited: (v) => { if (root.service && root.nodeId) root.service.updateNodeField(root.nodeId, "name", "", v); }
                    }

                    RowLayout {
                        visible: !root.isRoot
                        Layout.fillWidth: true
                        spacing: 4
                        UI.Button {
                            variant: "subtle"; iconName: "arrow-up"; fixedWidth: 28; fixedHeight: 26; horizontalPadding: 0
                            onClicked: root.service.moveSelectedSibling(-1)
                        }
                        UI.Button {
                            variant: "subtle"; iconName: "arrow-down"; fixedWidth: 28; fixedHeight: 26; horizontalPadding: 0
                            onClicked: root.service.moveSelectedSibling(1)
                        }
                        UI.Button {
                            variant: "subtle"; iconName: "copy"; fixedWidth: 28; fixedHeight: 26; horizontalPadding: 0
                            onClicked: root.service.duplicateSelectedNode(root.nodeId)
                        }
                        UI.Button {
                            variant: "subtle"; iconName: (root.node && root.node.hidden) ? "eye-off" : "eye"; fixedWidth: 28; fixedHeight: 26; horizontalPadding: 0
                            onClicked: root.patchNode(function(n) { n.hidden = !n.hidden; }, true)
                        }
                        Item { Layout.fillWidth: true }
                        UI.Button {
                            variant: "danger"; iconName: "trash"; fixedWidth: 28; fixedHeight: 26; horizontalPadding: 0
                            onClicked: root.service.deleteSelectedNode(root.nodeId)
                        }
                    }
                }
            }

            // Page & Modal Overlay Settings (shown when page root is selected)
            UI.SectionLabel {
                visible: root.isPageRoot && Boolean(root.activePage)
                text: (root.activePage && root.activePage.kind === "modal") ? "Modal Overlay" : "Page"
            }
            ColumnLayout {
                visible: root.isPageRoot && Boolean(root.activePage)
                Layout.fillWidth: true
                spacing: 8

                PropInput {
                    label: "Page title"
                    value: root.activePage ? String(root.activePage.title || "") : ""
                    resetKey: root.activePage ? String(root.activePage.id || "") : ""
                    onEdited: (v) => { if (root.service && root.activePage) root.service.updatePageField(root.activePage.id, "title", v); }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Text { text: "Page type"; color: Theme.textMuted; font.family: Theme.fontSans; font.pixelSize: 10 }
                    UI.Dropdown {
                        Layout.fillWidth: true
                        options: [
                            { value: "screen", label: "Screen Page", iconName: "layout" },
                            { value: "modal", label: "Modal Overlay", iconName: "square-rounded" }
                        ]
                        currentValue: (root.activePage && root.activePage.kind === "modal") ? "modal" : "screen"
                        menuHost: root.menuHost
                        onSelected: (v) => { if (root.service && root.activePage) root.service.updatePageField(root.activePage.id, "kind", String(v)); }
                    }
                }

                ColumnLayout {
                    visible: Boolean(root.activePage && root.activePage.kind === "modal")
                    Layout.fillWidth: true
                    spacing: 8

                    PropInput {
                        label: "Subtitle"
                        placeholder: "Optional dialog subtitle"
                        value: root.activePage ? String(root.activePage.modalSubtitle || "") : ""
                        resetKey: root.activePage ? String(root.activePage.id || "") : ""
                        onEdited: (v) => { if (root.service && root.activePage) root.service.updatePageField(root.activePage.id, "modalSubtitle", v); }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Text { text: "Width"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 12 }
                        UI.Slider {
                            Layout.fillWidth: true
                            from: 280
                            to: 760
                            stepSize: 10
                            value: root.activePage ? Number(root.activePage.modalWidth || 420) : 420
                            onMoved: (v) => { if (root.service && root.activePage) root.service.updatePageField(root.activePage.id, "modalWidth", Math.round(v)); }
                        }
                        Text {
                            text: (root.activePage ? Math.round(Number(root.activePage.modalWidth || 420)) : 420) + "px"
                            color: Theme.textMuted
                            font.family: Theme.fontMono
                            font.pixelSize: 11
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        PropInput {
                            label: "Cancel button"
                            placeholder: "Close"
                            value: root.activePage ? String(root.activePage.modalCancelText !== undefined ? root.activePage.modalCancelText : "Close") : "Close"
                            resetKey: root.activePage ? String(root.activePage.id || "") : ""
                            onEdited: (v) => { if (root.service && root.activePage) root.service.updatePageField(root.activePage.id, "modalCancelText", v); }
                        }
                        PropInput {
                            label: "Confirm button"
                            placeholder: "Hidden"
                            value: root.activePage ? String(root.activePage.modalConfirmText || "") : ""
                            resetKey: root.activePage ? String(root.activePage.id || "") : ""
                            onEdited: (v) => { if (root.service && root.activePage) root.service.updatePageField(root.activePage.id, "modalConfirmText", v); }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        Text { Layout.fillWidth: true; text: "Danger confirm"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 12 }
                        UI.Toggle {
                            checked: Boolean(root.activePage && root.activePage.modalConfirmDanger)
                            onToggled: (v) => { if (root.service && root.activePage) root.service.updatePageField(root.activePage.id, "modalConfirmDanger", v); }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        Text { Layout.fillWidth: true; text: "Dismiss on backdrop"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 12 }
                        UI.Toggle {
                            checked: Boolean(!root.activePage || root.activePage.modalDismissOnBackdrop !== false)
                            onToggled: (v) => { if (root.service && root.activePage) root.service.updatePageField(root.activePage.id, "modalDismissOnBackdrop", v); }
                        }
                    }
                }
            }

            // Layout Section
            UI.SectionLabel { text: "Layout" }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    Text { Layout.fillWidth: true; text: "Fill width"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 12 }
                    UI.Toggle {
                        checked: Boolean(root.layoutCfg.fillWidth !== undefined ? root.layoutCfg.fillWidth : root.isFrame)
                        onToggled: (v) => root.setLayout("fillWidth", v)
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    Text { Layout.fillWidth: true; text: "Fill height"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 12 }
                    UI.Toggle {
                        checked: Boolean(root.layoutCfg.fillHeight)
                        onToggled: (v) => root.setLayout("fillHeight", v)
                    }
                }

                // Parent-relative Alignment Controls
                ColumnLayout {
                    visible: !root.isRoot
                    Layout.fillWidth: true
                    spacing: 4
                    Text {
                        text: "Align in " + root.parentLabel + " (Horizontal)"
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: 10
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        Repeater {
                            model: [
                                { id: "left", label: "Left" },
                                { id: "center", label: "Center" },
                                { id: "right", label: "Right" }
                            ]
                            delegate: UI.Button {
                                required property var modelData
                                readonly property bool active: String(root.layoutCfg.alignH || "left") === modelData.id
                                Layout.fillWidth: true
                                fixedHeight: 26
                                fontSize: 10
                                variant: active ? "primary" : "secondary"
                                text: modelData.label
                                onClicked: root.setLayout("alignH", modelData.id)
                            }
                        }
                    }
                }

                ColumnLayout {
                    visible: !root.isRoot
                    Layout.fillWidth: true
                    spacing: 4
                    Text {
                        text: "Align in " + root.parentLabel + " (Vertical)"
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: 10
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        Repeater {
                            model: [
                                { id: "top", label: "Top" },
                                { id: "center", label: "Middle" },
                                { id: "bottom", label: "Bottom" }
                            ]
                            delegate: UI.Button {
                                required property var modelData
                                readonly property bool active: String(root.layoutCfg.alignV || "top") === modelData.id
                                Layout.fillWidth: true
                                fixedHeight: 26
                                fontSize: 10
                                variant: active ? "primary" : "secondary"
                                text: modelData.label
                                onClicked: root.setLayout("alignV", modelData.id)
                            }
                        }
                    }
                }

                ColumnLayout {
                    visible: root.isFrame && ["column", "row", "grid", "card", "split", "tabView"].indexOf(root.ntype) !== -1
                    Layout.fillWidth: true
                    spacing: 4
                    Text { text: "Spacing (4px grid)"; color: Theme.textMuted; font.family: Theme.fontSans; font.pixelSize: 10 }
                    UI.Slider {
                        fillSlider: true
                        from: 0; to: 32; stepSize: 4; unit: "px"
                        value: Number(root.layoutCfg.spacing !== undefined ? root.layoutCfg.spacing : 10)
                        onMoved: (v) => root.setLayout("spacing", v)
                    }
                }

                ColumnLayout {
                    visible: root.isFrame && ["column", "row", "card", "scroll", "tabView"].indexOf(root.ntype) !== -1
                    Layout.fillWidth: true
                    spacing: 4
                    Text { text: "Padding (4px grid)"; color: Theme.textMuted; font.family: Theme.fontSans; font.pixelSize: 10 }
                    UI.Slider {
                        fillSlider: true
                        from: 0; to: 32; stepSize: 4; unit: "px"
                        value: Number(root.layoutCfg.padding || 0)
                        onMoved: (v) => root.setLayout("padding", v)
                    }
                }

                ColumnLayout {
                    visible: root.ntype === "grid"
                    Layout.fillWidth: true
                    spacing: 4
                    Text { text: "Columns"; color: Theme.textMuted; font.family: Theme.fontSans; font.pixelSize: 10 }
                    UI.Slider {
                        fillSlider: true
                        from: 1; to: 4; stepSize: 1; unit: " col"
                        value: Number(root.props.columns || 2)
                        onMoved: (v) => root.setProp("columns", v)
                    }
                }
            }

            // Properties Section
            UI.SectionLabel { text: "Properties" }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 8

                PropInput {
                    visible: ["heading", "text", "sectionLabel", "button", "inputField"].indexOf(root.ntype) !== -1
                    label: "Text"
                    value: String(root.props.text || "")
                    onEdited: (v) => root.setProp("text", v)
                }

                PropInput {
                    visible: ["largeButton", "hubCard", "settingRow", "advancedSection"].indexOf(root.ntype) !== -1
                    label: "Title"
                    value: String(root.props.title || "")
                    onEdited: (v) => root.setProp("title", v)
                }

                PropInput {
                    visible: ["largeButton", "hubCard", "settingRow", "advancedSection"].indexOf(root.ntype) !== -1
                    label: "Subtitle"
                    value: String(root.props.subtitle || "")
                    onEdited: (v) => root.setProp("subtitle", v)
                }

                PropInput {
                    visible: root.ntype === "inputField" || root.ntype === "dropdown"
                    label: "Placeholder"
                    value: String(root.props.placeholder || "")
                    onEdited: (v) => root.setProp("placeholder", v)
                }

                PropInput {
                    visible: root.ntype === "progressBar"
                    label: "Label"
                    value: String(root.props.label || "")
                    onEdited: (v) => root.setProp("label", v)
                }

                PropInput {
                    visible: root.ntype === "largeButton"
                    label: "Badge"
                    value: String(root.props.badge || "")
                    onEdited: (v) => root.setProp("badge", v)
                }

                PropInput {
                    visible: root.ntype === "hubCard"
                    label: "Pill text"
                    value: String(root.props.pillText || "")
                    onEdited: (v) => root.setProp("pillText", v)
                }

                ColumnLayout {
                    visible: ["button", "largeButton", "hubCard", "icon", "settingRow", "inputField"].indexOf(root.ntype) !== -1
                    Layout.fillWidth: true
                    spacing: 4
                    Text { text: "Icon"; color: Theme.textMuted; font.family: Theme.fontSans; font.pixelSize: 10 }
                    UI.Dropdown {
                        Layout.fillWidth: true
                        options: root.iconOptions
                        currentValue: String(root.props.iconName || "")
                        menuHost: root.menuHost
                        onSelected: (v) => root.setProp("iconName", String(v))
                    }
                }

                ColumnLayout {
                    visible: root.ntype === "button"
                    Layout.fillWidth: true
                    spacing: 4
                    Text { text: "Variant"; color: Theme.textMuted; font.family: Theme.fontSans; font.pixelSize: 10 }
                    UI.Dropdown {
                        Layout.fillWidth: true
                        options: ["primary", "secondary", "subtle", "danger"]
                        currentValue: String(root.props.variant || "secondary")
                        menuHost: root.menuHost
                        onSelected: (v) => root.setProp("variant", String(v))
                    }
                }

                ColumnLayout {
                    visible: root.ntype === "text" || root.ntype === "progressBar"
                    Layout.fillWidth: true
                    spacing: 4
                    Text { text: "Tone"; color: Theme.textMuted; font.family: Theme.fontSans; font.pixelSize: 10 }
                    UI.Dropdown {
                        Layout.fillWidth: true
                        options: root.ntype === "text" ? Schema.TEXT_TONE_CHOICES : Schema.TONE_CHOICES
                        currentValue: String(root.props.tone || (root.ntype === "text" ? "sub" : "accent"))
                        menuHost: root.menuHost
                        onSelected: (v) => root.setProp("tone", String(v))
                    }
                }

                RowLayout {
                    visible: root.ntype === "text"
                    Layout.fillWidth: true
                    Text { Layout.fillWidth: true; text: "Monospace font"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 12 }
                    UI.Toggle {
                        checked: Boolean(root.props.mono)
                        onToggled: (v) => root.setProp("mono", v)
                    }
                }

                RowLayout {
                    visible: root.ntype === "toggle" || root.ntype === "checkbox"
                    Layout.fillWidth: true
                    Text { Layout.fillWidth: true; text: "Default checked"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 12 }
                    UI.Toggle {
                        checked: Boolean(root.props.checked)
                        onToggled: (v) => root.setProp("checked", v)
                    }
                }

                RowLayout {
                    visible: root.ntype === "settingRow"
                    Layout.fillWidth: true
                    Text { Layout.fillWidth: true; text: "Show top divider"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 12 }
                    UI.Toggle {
                        checked: Boolean(root.props.showDivider !== false)
                        onToggled: (v) => root.setProp("showDivider", v)
                    }
                }

                RowLayout {
                    visible: root.ntype === "largeButton"
                    Layout.fillWidth: true
                    Text { Layout.fillWidth: true; text: "Active state"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 12 }
                    UI.Toggle {
                        checked: Boolean(root.props.active)
                        onToggled: (v) => root.setProp("active", v)
                    }
                }

                RowLayout {
                    visible: root.ntype === "advancedSection"
                    Layout.fillWidth: true
                    Text { Layout.fillWidth: true; text: "Expanded by default"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 12 }
                    UI.Toggle {
                        checked: Boolean(root.props.expanded)
                        onToggled: (v) => root.setProp("expanded", v)
                    }
                }

                // Rich Segment/Tab Editor (Label + Icon + optional Tag) matching Settings UI.SegmentTab
                ColumnLayout {
                    visible: root.ntype === "segmentTab" || root.ntype === "tabView"
                    Layout.fillWidth: true
                    spacing: 6
                    readonly property string optKey: root.ntype === "tabView" ? "tabs" : "options"
                    readonly property var rawList: {
                        const r = root.props[optKey];
                        return (Array.isArray(r) && r.length > 0) ? r : ["Tab 1", "Tab 2", "Tab 3"];
                    }

                    function normalizeList(src) {
                        const out = [];
                        for (let i = 0; i < src.length; ++i) {
                            const it = src[i];
                            if (it !== null && typeof it === "object") {
                                const lbl = String(it.label !== undefined ? it.label : (it.value !== undefined ? it.value : ""));
                                const val = String(it.value !== undefined ? it.value : lbl);
                                const o = { value: val, label: lbl };
                                if (it.iconName) o.iconName = String(it.iconName);
                                if (it.tag) o.tag = String(it.tag);
                                out.push(o);
                            } else {
                                const s = String(it || "");
                                out.push({ value: s, label: s });
                            }
                        }
                        return out;
                    }

                    function commitList(nextList) {
                        if (root.ntype === "tabView") {
                            root.patchNode(function(n) { Schema.syncTabViewChildren(n, nextList); }, true);
                        } else {
                            root.setProp("options", nextList);
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            Layout.fillWidth: true
                            text: root.ntype === "tabView" ? "Tabs (label • icon • tag)" : "Options (label • icon • tag)"
                            color: Theme.textMuted
                            font.family: Theme.fontSans
                            font.pixelSize: 10
                        }
                        UI.Button {
                            variant: "secondary"
                            text: "Add"
                            iconName: "plus"
                            fixedHeight: 22
                            fontSize: 10
                            onClicked: {
                                const list = parent.parent.normalizeList(parent.parent.rawList);
                                const n = list.length + 1;
                                list.push({ value: "Tab " + n, label: "Tab " + n });
                                parent.parent.commitList(list);
                            }
                        }
                    }

                    Repeater {
                        model: parent.rawList.length
                        delegate: Rectangle {
                            id: tabRowCard
                            required property int index
                            readonly property var ed: parent
                            readonly property var rawItem: ed.rawList[index]
                            readonly property bool isObj: rawItem !== null && typeof rawItem === "object"
                            readonly property string itemLabel: isObj ? String(rawItem.label !== undefined ? rawItem.label : (rawItem.value || "")) : String(rawItem || "")
                            readonly property string itemIcon: isObj ? String(rawItem.iconName || "") : ""
                            readonly property string itemTag: isObj ? String(rawItem.tag || "") : ""
                            Layout.fillWidth: true
                            implicitHeight: tabRowCol.implicitHeight + 12
                            radius: Theme.radiusControl
                            color: Theme.cardBg
                            border.width: 1
                            border.color: Theme.borderSubtle

                            ColumnLayout {
                                id: tabRowCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 6
                                spacing: 4

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 4
                                    PropInput {
                                        placeholder: "Tab label"
                                        resetKey: root.nodeId + ":" + tabRowCard.index
                                        value: tabRowCard.itemLabel
                                        onEdited: (v) => {
                                            const list = tabRowCard.ed.normalizeList(tabRowCard.ed.rawList);
                                            if (!list[tabRowCard.index]) return;
                                            const lbl = String(v || "").trim() || ("Tab " + (tabRowCard.index + 1));
                                            list[tabRowCard.index].label = lbl;
                                            list[tabRowCard.index].value = lbl;
                                            tabRowCard.ed.commitList(list);
                                        }
                                    }
                                    UI.Button {
                                        variant: "subtle"
                                        iconName: "close"
                                        fixedWidth: 24
                                        fixedHeight: 24
                                        horizontalPadding: 0
                                        enabled: tabRowCard.ed.rawList.length > 1
                                        onClicked: {
                                            const list = tabRowCard.ed.normalizeList(tabRowCard.ed.rawList);
                                            if (list.length <= 1) return;
                                            list.splice(tabRowCard.index, 1);
                                            tabRowCard.ed.commitList(list);
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 4
                                    UI.Dropdown {
                                        Layout.fillWidth: true
                                        options: root.iconOptions
                                        currentValue: tabRowCard.itemIcon
                                        placeholder: "Icon"
                                        menuHost: root.menuHost
                                        onSelected: (v) => {
                                            const list = tabRowCard.ed.normalizeList(tabRowCard.ed.rawList);
                                            if (!list[tabRowCard.index]) return;
                                            const ic = String(v || "");
                                            if (ic) list[tabRowCard.index].iconName = ic;
                                            else delete list[tabRowCard.index].iconName;
                                            tabRowCard.ed.commitList(list);
                                        }
                                    }
                                    PropInput {
                                        Layout.preferredWidth: 72
                                        Layout.fillWidth: false
                                        mono: true
                                        placeholder: "Tag"
                                        resetKey: root.nodeId + ":tag:" + tabRowCard.index
                                        value: tabRowCard.itemTag
                                        onEdited: (v) => {
                                            const list = tabRowCard.ed.normalizeList(tabRowCard.ed.rawList);
                                            if (!list[tabRowCard.index]) return;
                                            const tg = String(v || "").trim();
                                            if (tg) list[tabRowCard.index].tag = tg;
                                            else delete list[tabRowCard.index].tag;
                                            tabRowCard.ed.commitList(list);
                                        }
                                    }
                                }
                            }
                        }
                    }

                    UI.Button {
                        visible: root.ntype === "segmentTab"
                        Layout.fillWidth: true
                        variant: "secondary"
                        iconName: "layers"
                        text: "Use as Tab Panels"
                        onClicked: {
                            root.patchNode(function(n) {
                                Schema.convertSegmentTabToTabView(n);
                            }, true);
                        }
                    }
                }

                PropInput {
                    visible: root.ntype === "dropdown" || root.ntype === "multiSelect"
                    label: "Options (comma-separated)"
                    mono: true
                    value: Array.isArray(root.props.options) ? root.props.options.join(", ") : String(root.props.options || "")
                    onEdited: (v) => {
                        const arr = v.split(",").map(function(s) { return s.trim(); }).filter(function(s) { return s.length > 0; });
                        root.setProp("options", arr);
                    }
                }

                RowLayout {
                    visible: root.ntype === "segmentTab" || root.ntype === "tabView"
                    Layout.fillWidth: true
                    Text { Layout.fillWidth: true; text: "Accent thumb border"; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 12 }
                    UI.Toggle {
                        checked: Boolean(root.props.accentThumb)
                        onToggled: (v) => root.setProp("accentThumb", v)
                    }
                }

                ColumnLayout {
                    visible: root.ntype === "multiSelect"
                    Layout.fillWidth: true
                    spacing: 4
                    Text { text: "Mode"; color: Theme.textMuted; font.family: Theme.fontSans; font.pixelSize: 10 }
                    UI.Dropdown {
                        Layout.fillWidth: true
                        options: ["chips", "dropdown"]
                        currentValue: String(root.props.mode || "chips")
                        menuHost: root.menuHost
                        onSelected: (v) => root.setProp("mode", String(v))
                    }
                }

                ColumnLayout {
                    visible: root.ntype === "slider"
                    Layout.fillWidth: true
                    spacing: 6
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        PropInput {
                            label: "Min"; mono: true; value: String(root.props.from !== undefined ? root.props.from : 0)
                            onEdited: (v) => { const n = Number(v); if (isFinite(n)) root.setProp("from", n); }
                        }
                        PropInput {
                            label: "Max"; mono: true; value: String(root.props.to !== undefined ? root.props.to : 100)
                            onEdited: (v) => { const n = Number(v); if (isFinite(n)) root.setProp("to", n); }
                        }
                    }
                    PropInput {
                        label: "Unit"; mono: true; value: String(root.props.unit || "%")
                        onEdited: (v) => root.setProp("unit", v)
                    }
                }

                ColumnLayout {
                    visible: root.ntype === "heading" || root.ntype === "text"
                    Layout.fillWidth: true
                    spacing: 4
                    Text { text: "Font size"; color: Theme.textMuted; font.family: Theme.fontSans; font.pixelSize: 10 }
                    UI.Slider {
                        fillSlider: true
                        from: 10; to: 28; stepSize: 1; unit: "px"
                        value: Number(root.props.fontSize || (root.ntype === "heading" ? 20 : 12))
                        onMoved: (v) => root.setProp("fontSize", v)
                    }
                }

                // Auto-parsed Custom QML properties
                Repeater {
                    model: (root.isCustom && root.customMeta && Array.isArray(root.customMeta.props)) ? root.customMeta.props : []
                    delegate: ColumnLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 4
                        RowLayout {
                            visible: modelData.type === "bool"
                            Layout.fillWidth: true
                            Text { Layout.fillWidth: true; text: modelData.name; color: Theme.textSub; font.family: Theme.fontMono; font.pixelSize: 11 }
                            UI.Toggle {
                                checked: Boolean(root.props[modelData.name] !== undefined ? root.props[modelData.name] : modelData.defaultValue)
                                onToggled: (v) => root.setProp(modelData.name, v)
                            }
                        }
                        PropInput {
                            visible: modelData.type !== "bool"
                            label: modelData.name + " (" + modelData.type + ")"
                            mono: true
                            value: String(root.props[modelData.name] !== undefined ? root.props[modelData.name] : (modelData.defaultValue || ""))
                            onEdited: (v) => {
                                if (modelData.type === "int") root.setProp(modelData.name, parseInt(v, 10) || 0);
                                else if (modelData.type === "real") root.setProp(modelData.name, parseFloat(v) || 0);
                                else root.setProp(modelData.name, v);
                            }
                        }
                    }
                }
            }

            // Conditional Visibility Section
            ColumnLayout {
                visible: !root.isRoot
                Layout.fillWidth: true
                spacing: 6
                readonly property var vw: (root.node && root.node.visibleWhen) ? root.node.visibleWhen : null
                readonly property string vwKey: vw ? String(vw.stateKey || "") : ""
                readonly property string vwOp: vw ? String(vw.op || "eq") : "eq"

                Rectangle { Layout.fillWidth: true; height: 1; color: Theme.borderSubtle }
                UI.SectionLabel { text: "Visibility" }
                Text {
                    text: "Show when App State:"
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: 10
                }
                UI.Dropdown {
                    Layout.fillWidth: true
                    options: [{ value: "", label: "(Always visible)" }].concat(root.stateOptions.slice(1))
                    currentValue: parent.vwKey
                    menuHost: root.menuHost
                    onSelected: (v) => root.setVisibleWhen("stateKey", String(v))
                }
                RowLayout {
                    visible: parent.vwKey !== ""
                    Layout.fillWidth: true
                    spacing: 6
                    UI.Dropdown {
                        Layout.preferredWidth: 104
                        options: [
                            { value: "eq", label: "Equals" },
                            { value: "neq", label: "Not equals" },
                            { value: "truthy", label: "Is true" },
                            { value: "falsy", label: "Is false" }
                        ]
                        currentValue: parent.parent.vwOp
                        menuHost: root.menuHost
                        onSelected: (v) => root.setVisibleWhen("op", String(v))
                    }
                    PropInput {
                        visible: parent.parent.vwOp === "eq" || parent.parent.vwOp === "neq"
                        mono: true
                        placeholder: "Tab A"
                        value: parent.parent.vw && parent.parent.vw.value !== undefined ? String(parent.parent.vw.value) : ""
                        onEdited: (v) => root.setVisibleWhen("value", v)
                    }
                }
            }

            // Context Hover Section
            ColumnLayout {
                visible: !root.isRoot
                Layout.fillWidth: true
                spacing: 6
                readonly property var ch: (root.node && root.node.contextHover) ? root.node.contextHover : null
                readonly property bool chEnabled: Boolean(ch && ch.enabled)
                readonly property bool isPreviewing: Boolean(root.service && root.node && root.service.previewHoverNodeId === root.node.id)

                Rectangle { Layout.fillWidth: true; height: 1; color: Theme.borderSubtle }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    UI.SectionLabel { text: "Context Hover"; Layout.fillWidth: true }
                    UI.Button {
                        visible: parent.parent.chEnabled
                        variant: parent.parent.isPreviewing ? "primary" : "subtle"
                        text: parent.parent.isPreviewing ? "Hide" : "Preview"
                        onClicked: {
                            if (!root.service || !root.node) return;
                            root.service.previewHoverNodeId = parent.parent.isPreviewing ? "" : root.node.id;
                        }
                    }
                    UI.Toggle {
                        checked: parent.parent.chEnabled
                        onToggled: (v) => root.setContextHover("enabled", v)
                    }
                }

                ColumnLayout {
                    visible: parent.chEnabled
                    Layout.fillWidth: true
                    spacing: 6

                    PropInput {
                        label: "Title"
                        placeholder: "Optional heading"
                        value: parent.parent.ch && parent.parent.ch.title ? String(parent.parent.ch.title) : ""
                        onEdited: (v) => root.setContextHover("title", v)
                    }
                    PropInput {
                        label: "Description"
                        placeholder: "Explains what this control does..."
                        value: parent.parent.ch && parent.parent.ch.description ? String(parent.parent.ch.description) : ""
                        onEdited: (v) => root.setContextHover("description", v)
                    }
                    PropInput {
                        label: "Media"
                        mono: true
                        placeholder: "file:///path/to/image.png or video.mp4"
                        value: parent.parent.ch && parent.parent.ch.mediaSource ? String(parent.parent.ch.mediaSource) : ""
                        onEdited: (v) => root.setContextHover("mediaSource", v)
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        UI.Dropdown {
                            Layout.fillWidth: true
                            options: [
                                { value: "auto", label: "Media: Auto" },
                                { value: "image", label: "Media: Image" },
                                { value: "gif", label: "Media: GIF" },
                                { value: "video", label: "Media: Video" }
                            ]
                            currentValue: parent.parent.parent.ch && parent.parent.parent.ch.mediaType ? String(parent.parent.parent.ch.mediaType) : "auto"
                            menuHost: root.menuHost
                            onSelected: (v) => root.setContextHover("mediaType", String(v))
                        }
                        UI.Dropdown {
                            Layout.fillWidth: true
                            options: [
                                { value: "auto", label: "Place: Auto" },
                                { value: "top", label: "Place: Top" },
                                { value: "bottom", label: "Place: Bottom" },
                                { value: "left", label: "Place: Left" },
                                { value: "right", label: "Place: Right" }
                            ]
                            currentValue: parent.parent.parent.ch && parent.parent.parent.ch.placement ? String(parent.parent.parent.ch.placement) : "auto"
                            menuHost: root.menuHost
                            onSelected: (v) => root.setContextHover("placement", String(v))
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Text {
                            text: "Follow cursor"
                            color: Theme.textSub
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            elide: Text.ElideRight
                        }
                        UI.Toggle {
                            checked: Boolean(parent.parent.parent.ch && parent.parent.parent.ch.followCursor)
                            onToggled: (v) => root.setContextHover("followCursor", v)
                        }
                    }
                    PropInput {
                        label: "Delay ms"
                        mono: true
                        placeholder: "500"
                        value: parent.parent.ch && parent.parent.ch.delayMs !== undefined ? String(parent.parent.ch.delayMs) : "500"
                        onEdited: (v) => {
                            const n = parseInt(v, 10);
                            root.setContextHover("delayMs", isNaN(n) ? 500 : Math.max(0, n));
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Text {
                            text: "Key-Value Details"
                            color: Theme.textMuted
                            font.family: Theme.fontSans
                            font.pixelSize: 10
                            Layout.fillWidth: true
                        }
                        UI.Button {
                            variant: "subtle"
                            iconName: "plus"
                            text: "Add"
                            onClicked: root.addContextHoverDetail()
                        }
                    }

                    Repeater {
                        model: (parent.parent.ch && Array.isArray(parent.parent.ch.details)) ? parent.parent.ch.details : []
                        delegate: RowLayout {
                            required property var modelData
                            required property int index
                            Layout.fillWidth: true
                            spacing: 4

                            PropInput {
                                placeholder: "Label"
                                value: modelData && modelData.label !== undefined ? String(modelData.label) : ""
                                onEdited: (v) => root.updateContextHoverDetail(index, "label", v)
                            }
                            PropInput {
                                mono: true
                                placeholder: "Value"
                                value: modelData && modelData.value !== undefined ? String(modelData.value) : ""
                                onEdited: (v) => root.updateContextHoverDetail(index, "value", v)
                            }
                            UI.Button {
                                variant: "subtle"
                                iconName: "trash"
                                onClicked: root.removeContextHoverDetail(index)
                            }
                        }
                    }
                }
            }

            // State Binding Section
            ColumnLayout {
                visible: root.bindPropKeyForNode() !== ""
                Layout.fillWidth: true
                spacing: 6

                Rectangle { Layout.fillWidth: true; height: 1; color: Theme.borderSubtle }
                UI.SectionLabel { text: "State Binding" }
                Text {
                    text: "Bind '" + root.bindPropKeyForNode() + "' to App State:"
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: 10
                }
                UI.Dropdown {
                    Layout.fillWidth: true
                    options: root.stateOptions
                    currentValue: String(root.bindings[root.bindPropKeyForNode()] || "")
                    menuHost: root.menuHost
                    onSelected: (v) => root.setBinding(root.bindPropKeyForNode(), String(v))
                }
                Text {
                    visible: root.ntype === "largeButton"
                    text: "Bind 'active' to App State:"
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: 10
                }
                UI.Dropdown {
                    visible: root.ntype === "largeButton"
                    Layout.fillWidth: true
                    options: root.stateOptions
                    currentValue: String(root.bindings.active || "")
                    menuHost: root.menuHost
                    onSelected: (v) => root.setBinding("active", String(v))
                }
            }

            // Events & Actions Section
            ColumnLayout {
                visible: root.eventNames.length > 0
                Layout.fillWidth: true
                spacing: 8

                Rectangle { Layout.fillWidth: true; height: 1; color: Theme.borderSubtle }
                UI.SectionLabel { text: "Events & Actions" }

                Repeater {
                    model: root.eventNames

                    delegate: ColumnLayout {
                        id: evBlock
                        required property var modelData
                        readonly property string evName: String(modelData)
                        readonly property var actionList: (root.events && Array.isArray(root.events[evName])) ? root.events[evName] : []

                        Layout.fillWidth: true
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                Layout.fillWidth: true
                                text: evBlock.evName
                                color: Theme.text
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                            }
                            UI.Button {
                                variant: "secondary"
                                text: "Add"
                                iconName: "plus"
                                fixedHeight: 24
                                fontSize: 10
                                onClicked: root.addAction(evBlock.evName)
                            }
                        }

                        Repeater {
                            model: evBlock.actionList.length

                            delegate: Rectangle {
                                id: actCard
                                required property int index
                                readonly property var actionData: (evBlock.actionList && evBlock.actionList[index]) ? evBlock.actionList[index] : ({})
                                Layout.fillWidth: true
                                implicitHeight: actCol.implicitHeight + 16
                                radius: Theme.radiusControl
                                color: Theme.cardBg
                                border.width: 1
                                border.color: Theme.borderSubtle

                                ColumnLayout {
                                    id: actCol
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 8
                                    spacing: 6

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        UI.Dropdown {
                                            Layout.fillWidth: true
                                            options: Schema.ACTION_TYPES
                                            currentValue: String(actCard.actionData.type || "run_cli")
                                            menuHost: root.menuHost
                                            onSelected: (v) => root.updateAction(evBlock.evName, actCard.index, "type", String(v))
                                        }
                                        UI.Button {
                                            variant: "subtle"
                                            iconName: "close"
                                            fixedWidth: 24
                                            fixedHeight: 24
                                            horizontalPadding: 0
                                            onClicked: root.removeAction(evBlock.evName, actCard.index)
                                        }
                                    }

                                    // Run CLI fields
                                    ColumnLayout {
                                        visible: actCard.actionData.type === "run_cli"
                                        Layout.fillWidth: true
                                        spacing: 6
                                        PropInput {
                                            label: "Command"
                                            mono: true
                                            placeholder: "{{backendDir}}/tool"
                                            value: String(actCard.actionData.command || "")
                                            onEdited: (v) => root.updateAction(evBlock.evName, actCard.index, "command", v)
                                        }
                                        PropInput {
                                            label: "Args (space-separated)"
                                            mono: true
                                            placeholder: "{{state.query}}"
                                            value: Array.isArray(actCard.actionData.args)
                                                ? actCard.actionData.args.join(" ")
                                                : String(actCard.actionData.argsText || "")
                                            onEdited: (v) => {
                                                const arr = v.trim() === "" ? [] : v.trim().split(/\s+/);
                                                root.updateAction(evBlock.evName, actCard.index, "args", arr);
                                                root.updateAction(evBlock.evName, actCard.index, "argsText", v);
                                            }
                                        }
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            UI.Dropdown {
                                                Layout.preferredWidth: 92
                                                options: ["text", "json", "none"]
                                                currentValue: String(actCard.actionData.parseMode || "text")
                                                menuHost: root.menuHost
                                                onSelected: (v) => root.updateAction(evBlock.evName, actCard.index, "parseMode", String(v))
                                            }
                                            UI.Dropdown {
                                                Layout.fillWidth: true
                                                options: root.stateOptions
                                                currentValue: String(actCard.actionData.targetState || "")
                                                menuHost: root.menuHost
                                                onSelected: (v) => root.updateAction(evBlock.evName, actCard.index, "targetState", String(v))
                                            }
                                        }
                                    }

                                    // Navigate / Open Modal
                                    UI.Dropdown {
                                        visible: actCard.actionData.type === "navigate" || actCard.actionData.type === "open_modal"
                                        Layout.fillWidth: true
                                        options: root.pageOptions
                                        currentValue: String(actCard.actionData.pageId || "")
                                        menuHost: root.menuHost
                                        onSelected: (v) => root.updateAction(evBlock.evName, actCard.index, "pageId", String(v))
                                    }

                                    // Set State
                                    ColumnLayout {
                                        visible: actCard.actionData.type === "set_state"
                                        Layout.fillWidth: true
                                        spacing: 6
                                        UI.Dropdown {
                                            Layout.fillWidth: true
                                            options: root.stateOptions
                                            currentValue: String(actCard.actionData.key || "")
                                            menuHost: root.menuHost
                                            onSelected: (v) => root.updateAction(evBlock.evName, actCard.index, "key", String(v))
                                        }
                                        PropInput {
                                            label: "Value"
                                            mono: true
                                            value: String(actCard.actionData.value !== undefined ? actCard.actionData.value : "")
                                            onEdited: (v) => root.updateAction(evBlock.evName, actCard.index, "value", v)
                                        }
                                    }

                                    // Status / Notify / Clipboard / Paths
                                    PropInput {
                                        visible: actCard.actionData.type === "api_status" || actCard.actionData.type === "api_clipboard" || actCard.actionData.type === "api_notify"
                                        label: actCard.actionData.type === "api_notify" ? "Title" : "Text"
                                        value: String(actCard.actionData.type === "api_notify" ? (actCard.actionData.title || "") : (actCard.actionData.text || ""))
                                        onEdited: (v) => root.updateAction(evBlock.evName, actCard.index, actCard.actionData.type === "api_notify" ? "title" : "text", v)
                                    }
                                    UI.Dropdown {
                                        visible: actCard.actionData.type === "api_sound"
                                        Layout.fillWidth: true
                                        options: Schema.SOUND_CHOICES
                                        currentValue: String(actCard.actionData.sound || "pop")
                                        menuHost: root.menuHost
                                        onSelected: (v) => root.updateAction(evBlock.evName, actCard.index, "sound", String(v))
                                    }
                                    PropInput {
                                        visible: actCard.actionData.type === "api_open_settings" || actCard.actionData.type === "api_open_files"
                                        label: actCard.actionData.type === "api_open_settings" ? "Settings page key" : "Folder path"
                                        mono: true
                                        value: String(actCard.actionData.type === "api_open_settings" ? (actCard.actionData.page || "home") : (actCard.actionData.path || ""))
                                        onEdited: (v) => root.updateAction(evBlock.evName, actCard.index, actCard.actionData.type === "api_open_settings" ? "page" : "path", v)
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
