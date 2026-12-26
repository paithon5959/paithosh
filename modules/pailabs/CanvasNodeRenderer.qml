import QtQuick
import QtQuick.Layouts
import qs
import qs.components
import qs.components.common
import qs.components.ui as UI
import "PailabsSchema.js" as Schema

Item {
    id: root

    property var node: null
    property var service: null
    property var menuHost: null
    property bool previewMode: false
    property bool inSettingRow: false
    property string parentType: ""
    property int childIndex: -1
    property real parentSplitRatio: 0.5

    readonly property bool isFrame: Boolean(node && node.kind === "frame")
    readonly property bool isCustom: Boolean(node && node.kind === "custom")
    readonly property bool isRootNode: Boolean(service && service.activePage && service.activePage.root && node && node.id === service.activePage.root.id)
    readonly property bool isBeingDragged: Boolean(service && node && service.dragging && service.dragKind === "tree" && service.dragNodeId === node.id)
    readonly property bool isHorizontalParent: parentType === "row" || parentType === "split" || parentType === "settingRow"
    readonly property var parentNodeInfo: {
        if (service) void service.treeRevision;
        if (!service || !service.activePage || !service.activePage.root || !node || isRootNode) return null;
        return Schema.findParent(service.activePage.root, node.id);
    }
    readonly property bool canSelectParent: Boolean(parentNodeInfo && parentNodeInfo.parent && service && service.activePage && service.activePage.root && parentNodeInfo.parent.id !== service.activePage.root.id)
    readonly property string ntype: node ? String(node.type || "") : ""
    readonly property var props: {
        if (service) {
            void service.propRevision;
            void service.treeRevision;
        }
        if (service && node) {
            const live = service.getNode(node.id);
            if (live && live.props) return live.props;
        }
        return (node && node.props) ? node.props : ({});
    }
    readonly property var layoutCfg: {
        if (service) {
            void service.propRevision;
            void service.treeRevision;
        }
        if (service && node) {
            const live = service.getNode(node.id);
            if (live && live.layout) return live.layout;
        }
        return (node && node.layout) ? node.layout : ({});
    }
    readonly property var bindings: (node && node.bindings) ? node.bindings : ({})
    readonly property var events: (node && node.events) ? node.events : ({})
    readonly property var kids: (node && node.children && typeof node.children.length === "number") ? node.children : []
    readonly property var visibleWhen: {
        if (service) {
            void service.propRevision;
            void service.treeRevision;
        }
        if (service && node) {
            const live = service.getNode(node.id);
            if (live && live.visibleWhen) return live.visibleWhen;
        }
        return (node && node.visibleWhen) ? node.visibleWhen : null;
    }
    readonly property bool hasVisibleWhen: Boolean(visibleWhen && visibleWhen.stateKey && String(visibleWhen.stateKey).trim() !== "")
    readonly property var contextHover: {
        if (service) {
            void service.propRevision;
            void service.treeRevision;
        }
        if (service && node) {
            const live = service.getNode(node.id);
            if (live && live.contextHover) return live.contextHover;
        }
        return (node && node.contextHover) ? node.contextHover : null;
    }
    readonly property bool hasContextHover: Boolean(contextHover && contextHover.enabled)
    readonly property Item _contextHoverExclude: (bodyLoader.item && bodyLoader.item._contextHoverExclude) ? bodyLoader.item._contextHoverExclude : null
    readonly property bool previewConditionMet: {
        if (!previewMode || !hasVisibleWhen || !service) return true;
        void service.previewStateRev;
        const key = String(visibleWhen.stateKey).trim();
        const op = String(visibleWhen.op || "eq");
        const val = service.getPreviewState(key, undefined);
        if (op === "truthy") return Boolean(val);
        if (op === "falsy") return !Boolean(val);
        const target = String(visibleWhen.value !== undefined ? visibleWhen.value : "");
        const actual = (val === undefined || val === null) ? "" : String(val);
        if (op === "neq") return actual !== target;
        return actual === target;
    }

    readonly property bool isSelected: Boolean(service && node && service.selectedNodeId === node.id && !previewMode)
    readonly property bool isEnteredScope: Boolean(isFrame && service && node && !previewMode && service.isNodeInOpenScope(node.id))
    readonly property bool isDropTarget: Boolean(service && node && service.dragging && service.dropSurface === "canvas" && service.dropTargetId === node.id && !previewMode)
    readonly property string dropPos: isDropTarget ? service.dropPosition : ""

    readonly property bool isFixedSizeWidget: !isFrame && !isCustom && ["toggle", "checkbox", "icon"].indexOf(ntype) !== -1
    readonly property bool isIntrinsicDefault: !isFrame && !isCustom && ["toggle", "checkbox", "icon", "button", "slider", "dropdown", "multiSelect"].indexOf(ntype) !== -1
    readonly property bool fillW: {
        if (ntype === "spacer") return true;
        if (isFixedSizeWidget || inSettingRow) return false;
        if (parentType === "split" && (childIndex === 0 || childIndex === 1)) return true;
        if (layoutCfg.fillWidth !== undefined) return Boolean(layoutCfg.fillWidth);
        return isFrame || !isIntrinsicDefault;
    }
    readonly property int settingRowDefaultWidth: {
        if (!inSettingRow) return -1;
        if (ntype === "slider") return 188;
        if (ntype === "dropdown") return 156;
        if (ntype === "inputField") return 184;
        if (ntype === "progressBar") return 160;
        return -1;
    }
    readonly property int splitWeightWidth: {
        if (parentType !== "split" || (childIndex !== 0 && childIndex !== 1)) return -1;
        const ratio = Math.max(0.2, Math.min(0.8, Number(parentSplitRatio || 0.5)));
        const weight = childIndex === 0 ? ratio : (1.0 - ratio);
        return Math.max(100, Math.round(1000 * weight));
    }
    readonly property bool fillH: Boolean(layoutCfg.fillHeight !== undefined ? layoutCfg.fillHeight : (ntype === "scroll"))
    readonly property int prefW: Number(layoutCfg.width || 0)
    readonly property int prefH: Number(layoutCfg.height || 0)
    readonly property string alignH: String(layoutCfg.alignH || "")
    readonly property string alignV: String(layoutCfg.alignV || "")
    readonly property int qtAlignment: {
        let a = 0;
        if (alignH === "left") a |= Qt.AlignLeft;
        else if (alignH === "center") a |= Qt.AlignHCenter;
        else if (alignH === "right") a |= Qt.AlignRight;
        if (alignV === "top") a |= Qt.AlignTop;
        else if (alignV === "center") a |= Qt.AlignVCenter;
        else if (alignV === "bottom") a |= Qt.AlignBottom;
        return a;
    }

    readonly property int textHAlign: {
        if (alignH === "center") return Text.AlignHCenter;
        if (alignH === "right") return Text.AlignRight;
        return Text.AlignLeft;
    }

    Layout.fillWidth: fillW
    Layout.fillHeight: fillH
    Layout.preferredWidth: {
        if (prefW > 0) return prefW;
        if (settingRowDefaultWidth > 0) return settingRowDefaultWidth;
        if (splitWeightWidth > 0) return splitWeightWidth;
        if (isFrame && fillW && parentType === "row") return 1;
        if (isFixedSizeWidget) return implicitWidth;
        return -1;
    }
    Layout.preferredHeight: prefH > 0 ? prefH : -1
    Layout.alignment: qtAlignment !== 0 ? qtAlignment : (inSettingRow ? (Qt.AlignRight | Qt.AlignVCenter) : (Qt.AlignLeft | Qt.AlignVCenter))
    Layout.minimumWidth: 0
    opacity: isBeingDragged ? 0.35 : 1.0
    Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
    visible: node ? (!Boolean(node.hidden) && previewConditionMet) : false
    implicitWidth: {
        if (settingRowDefaultWidth > 0) return settingRowDefaultWidth;
        if (ntype === "inputField") return Math.max(180, contentHolder.implicitWidth);
        if (ntype === "progressBar") return Math.max(160, contentHolder.implicitWidth);
        if (ntype === "spacer") return 16;
        return contentHolder.implicitWidth;
    }
    implicitHeight: Math.max(isFrame ? 44 : 20, contentHolder.implicitHeight)

    HoverHandler {
        id: nodeHover
        enabled: !root.previewMode
    }

    function resolveBoundString(propKey, fallback) {
        const bkey = bindings[propKey];
        if (previewMode && service && bkey) {
            return String(service.getPreviewState(bkey, props[propKey] !== undefined ? props[propKey] : fallback));
        }
        return String(props[propKey] !== undefined ? props[propKey] : fallback);
    }

    function resolveBoundBool(propKey, fallback) {
        const bkey = bindings[propKey];
        if (previewMode && service && bkey) {
            return Boolean(service.getPreviewState(bkey, props[propKey] !== undefined ? props[propKey] : fallback));
        }
        return Boolean(props[propKey] !== undefined ? props[propKey] : fallback);
    }

    function resolveBoundNum(propKey, fallback) {
        const bkey = bindings[propKey];
        if (previewMode && service && bkey) {
            return Number(service.getPreviewState(bkey, props[propKey] !== undefined ? props[propKey] : fallback));
        }
        const v = Number(props[propKey] !== undefined ? props[propKey] : fallback);
        return isFinite(v) ? v : fallback;
    }

    function customUrl() {
        if (!isCustom || !service || !service.activeProjectDir) return "";
        const cname = String(props.componentName || ntype || "");
        if (!cname) return "";
        return "file://" + service.activeProjectDir + "/custom/" + cname + ".qml?rev=" + service.treeRevision;
    }

    function syncDropRegistration() {
        if (!service || !node) return;
        if (!previewMode && !node.hidden) {
            service.registerDropTarget("canvas", node.id, root, isFrame);
        } else {
            service.unregisterDropTarget("canvas", node.id);
        }
    }

    onNodeChanged: syncDropRegistration()
    onServiceChanged: syncDropRegistration()
    onPreviewModeChanged: syncDropRegistration()
    Component.onCompleted: syncDropRegistration()
    Component.onDestruction: {
        if (service && node) service.unregisterDropTarget("canvas", node.id);
    }

    // Main content container
    Item {
        id: contentHolder
        anchors.fill: parent
        z: 1
        enabled: root.previewMode || root.isFrame
        implicitWidth: bodyLoader.item ? bodyLoader.item.implicitWidth : 0
        implicitHeight: bodyLoader.item ? bodyLoader.item.implicitHeight : (root.isFrame ? 44 : 24)

        Loader {
            id: bodyLoader
            readonly property bool stretchBody: root.isFrame || root.isCustom || (root.fillW && !root.isFixedSizeWidget) || root.settingRowDefaultWidth > 0
            width: stretchBody ? parent.width : Math.min(parent.width, item ? Math.max(1, item.implicitWidth) : parent.width)
            x: {
                if (stretchBody || width >= parent.width) return 0;
                if (root.alignH === "center") return Math.round((parent.width - width) / 2);
                if (root.alignH === "right") return Math.round(parent.width - width);
                return 0;
            }
            y: {
                const bh = item ? item.implicitHeight : height;
                if (bh >= parent.height) return 0;
                if (root.alignV === "center") return Math.round((parent.height - bh) / 2);
                if (root.alignV === "bottom") return Math.round(parent.height - bh);
                return 0;
            }
            sourceComponent: {
                if (!root.node) return null;
                if (root.isCustom) return compCustom;
                if (root.isFrame) {
                    if (root.ntype === "row") return compRow;
                    if (root.ntype === "grid") return compGrid;
                    if (root.ntype === "scroll") return compScroll;
                    if (root.ntype === "card") return compCard;
                    if (root.ntype === "settingGroup") return compSettingGroup;
                    if (root.ntype === "settingRow") return compSettingRow;
                    if (root.ntype === "advancedSection") return compAdvancedSection;
                    if (root.ntype === "split") return compSplit;
                    if (root.ntype === "tabView") return compTabView;
                    return compColumn;
                }
                if (root.ntype === "heading") return compHeading;
                if (root.ntype === "text") return compText;
                if (root.ntype === "sectionLabel") return compSectionLabel;
                if (root.ntype === "icon") return compIcon;
                if (root.ntype === "progressBar") return compProgressBar;
                if (root.ntype === "divider") return compDivider;
                if (root.ntype === "spacer") return compSpacer;
                if (root.ntype === "button") return compButton;
                if (root.ntype === "largeButton") return compLargeButton;
                if (root.ntype === "hubCard") return compHubCard;
                if (root.ntype === "toggle") return compToggle;
                if (root.ntype === "checkbox") return compCheckbox;
                if (root.ntype === "slider") return compSlider;
                if (root.ntype === "dropdown") return compDropdown;
                if (root.ntype === "multiSelect") return compMultiSelect;
                if (root.ntype === "segmentTab") return compSegmentTab;
                if (root.ntype === "inputField") return compInputField;
                return compText;
            }
        }
    }

    // Shared recursive child delegate via Loader (avoids direct QML self-recursion)
    Component {
        id: childSlotComp
        Loader {
            required property var modelData
            required property int index
            property var targetNode: modelData
            readonly property bool _isFrame: Boolean(targetNode && targetNode.kind === "frame")
            readonly property bool _isCustom: Boolean(targetNode && targetNode.kind === "custom")
            readonly property string _t: targetNode ? String(targetNode.type || "") : ""
            readonly property bool _fixedWidget: !_isFrame && !_isCustom && ["toggle", "checkbox", "icon"].indexOf(_t) !== -1
            readonly property bool _intrinsicDef: !_isFrame && !_isCustom && ["toggle", "checkbox", "icon", "button", "slider", "dropdown"].indexOf(_t) !== -1
            readonly property real _splitRatio: root.ntype === "split" ? Math.max(0.2, Math.min(0.8, Number(root.props.splitRatio || 0.5))) : 0.5
            source: "CanvasNodeRenderer.qml"
            Layout.fillWidth: item ? item.Layout.fillWidth : (_t === "spacer" ? true : (_fixedWidget ? false : Boolean(targetNode && (targetNode.layout && targetNode.layout.fillWidth !== undefined ? targetNode.layout.fillWidth : (_isFrame || !_intrinsicDef)))))
            Layout.fillHeight: item ? item.Layout.fillHeight : Boolean(targetNode && targetNode.layout && targetNode.layout.fillHeight)
            Layout.alignment: item ? item.Layout.alignment : (Qt.AlignLeft | Qt.AlignVCenter)
            Layout.minimumWidth: 0
            Layout.preferredWidth: item ? item.Layout.preferredWidth : -1
            Layout.preferredHeight: item ? item.Layout.preferredHeight : -1
            onLoaded: {
                if (item) {
                    item.node = targetNode;
                    item.service = root.service;
                    item.menuHost = root.menuHost;
                    item.previewMode = root.previewMode;
                    item.inSettingRow = (root.ntype === "settingRow");
                    item.parentType = root.ntype;
                    item.childIndex = index;
                    item.parentSplitRatio = _splitRatio;
                }
            }
            onTargetNodeChanged: if (item) item.node = targetNode
            onIndexChanged: if (item) item.childIndex = index
            on_SplitRatioChanged: if (item) item.parentSplitRatio = _splitRatio
            Connections {
                target: root
                function onServiceChanged() { if (item) item.service = root.service; }
                function onPreviewModeChanged() { if (item) item.previewMode = root.previewMode; }
                function onMenuHostChanged() { if (item) item.menuHost = root.menuHost; }
                function onNtypeChanged() {
                    if (item) {
                        item.inSettingRow = (root.ntype === "settingRow");
                        item.parentType = root.ntype;
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------------
    // FRAMES
    // ------------------------------------------------------------------
    Component {
        id: compColumn
        Item {
            implicitHeight: Math.max(root.kids.length === 0 && !root.previewMode ? 56 : 44, innerCol.implicitHeight + Number(root.layoutCfg.padding || 0) * 2)
            ColumnLayout {
                id: innerCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: Number(root.layoutCfg.padding || 0)
                spacing: Number(root.layoutCfg.spacing !== undefined ? root.layoutCfg.spacing : 10)
                Repeater { model: root.kids; delegate: childSlotComp }
                Text {
                    visible: root.kids.length === 0 && !root.previewMode
                    Layout.fillWidth: true
                    text: "Drop frames or components here"
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    horizontalAlignment: Text.AlignHCenter
                }
            }
        }
    }

    Component {
        id: compRow
        Item {
            implicitHeight: Math.max(root.kids.length === 0 && !root.previewMode ? 56 : 40, innerRow.implicitHeight + Number(root.layoutCfg.padding || 0) * 2)
            RowLayout {
                id: innerRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: Number(root.layoutCfg.padding || 0)
                spacing: Number(root.layoutCfg.spacing !== undefined ? root.layoutCfg.spacing : 8)
                Repeater { model: root.kids; delegate: childSlotComp }
                Text {
                    visible: root.kids.length === 0 && !root.previewMode
                    Layout.fillWidth: true
                    text: "Empty row"
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    horizontalAlignment: Text.AlignHCenter
                }
            }
        }
    }

    Component {
        id: compGrid
        Item {
            implicitHeight: Math.max(root.kids.length === 0 && !root.previewMode ? 56 : 48, gridLayout.implicitHeight)
            GridLayout {
                id: gridLayout
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                columns: Math.max(1, Number(root.props.columns || 2))
                columnSpacing: Number(root.layoutCfg.spacing !== undefined ? root.layoutCfg.spacing : 10)
                rowSpacing: Number(root.layoutCfg.spacing !== undefined ? root.layoutCfg.spacing : 10)
                Repeater { model: root.kids; delegate: childSlotComp }
            }
            Text {
                visible: root.kids.length === 0 && !root.previewMode
                anchors.centerIn: parent
                text: "Empty grid"
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: 11
            }
        }
    }

    Component {
        id: compScroll
        Rectangle {
            implicitHeight: root.prefH > 0 ? root.prefH : Math.max(120, Math.min(220, scrollCol.implicitHeight + Number(root.layoutCfg.padding || 8) * 2))
            radius: Theme.radiusControl
            color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.025)
            border.width: 1
            border.color: Theme.borderSubtle
            clip: true

            Flickable {
                anchors.fill: parent
                anchors.margins: Number(root.layoutCfg.padding || 8)
                clip: true
                contentWidth: width
                contentHeight: scrollCol.implicitHeight
                boundsBehavior: Flickable.StopAtBounds

                ColumnLayout {
                    id: scrollCol
                    width: parent.width
                    spacing: Number(root.layoutCfg.spacing !== undefined ? root.layoutCfg.spacing : 8)
                    Repeater { model: root.kids; delegate: childSlotComp }
                    Text {
                        visible: root.kids.length === 0 && !root.previewMode
                        Layout.fillWidth: true
                        text: "Empty scroll pane"
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        horizontalAlignment: Text.AlignHCenter
                    }
                }
            }
        }
    }

    Component {
        id: compSplit
        RowLayout {
            implicitHeight: root.kids.length === 0 && !root.previewMode ? 56 : -1
            spacing: Number(root.layoutCfg.spacing !== undefined ? root.layoutCfg.spacing : 10)
            Repeater { model: root.kids; delegate: childSlotComp }
            Item {
                visible: root.kids.length === 0 && !root.previewMode
                Layout.fillWidth: true
                implicitHeight: 56
                Text {
                    anchors.centerIn: parent
                    text: "Split pane — drop 2 frames"
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                }
            }
        }
    }

    Component {
        id: compCard
        Rectangle {
            implicitHeight: Math.max(root.kids.length === 0 && !root.previewMode ? 60 : 52, cardCol.implicitHeight + (Number(root.layoutCfg.padding || 14)) * 2)
            radius: Theme.radiusCard
            color: Theme.cardBg
            border.width: 1
            border.color: Theme.borderSubtle
            clip: true
            ColumnLayout {
                id: cardCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: Number(root.layoutCfg.padding || 14)
                spacing: Number(root.layoutCfg.spacing !== undefined ? root.layoutCfg.spacing : 8)
                Repeater { model: root.kids; delegate: childSlotComp }
                Text {
                    visible: root.kids.length === 0 && !root.previewMode
                    Layout.fillWidth: true
                    text: "Empty card"
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    horizontalAlignment: Text.AlignHCenter
                }
            }
        }
    }

    Component {
        id: compSettingGroup
        UI.SettingGroup {
            animateHeight: root.previewMode
            Repeater { model: root.kids; delegate: childSlotComp }
            Item {
                visible: root.kids.length === 0 && !root.previewMode
                Layout.fillWidth: true
                implicitHeight: 56
                Text {
                    anchors.centerIn: parent
                    text: "Drop controls or Setting Rows"
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                }
            }
        }
    }

    Component {
        id: compSettingRow
        UI.SettingRow {
            title: root.resolveBoundString("title", "Setting")
            subtitle: root.resolveBoundString("subtitle", "")
            iconName: String(root.props.iconName || "")
            showDivider: Boolean(root.props.showDivider !== undefined ? root.props.showDivider : true)
            monoSubtitle: Boolean(root.props.monoSubtitle)
            Repeater { model: root.kids; delegate: childSlotComp }
        }
    }

    Component {
        id: compAdvancedSection
        UI.AdvancedSection {
            title: root.resolveBoundString("title", "Advanced Settings")
            subtitle: root.resolveBoundString("subtitle", "Fine-tune raw options")
            expanded: root.previewMode ? root.resolveBoundBool("expanded", false) : true
            Repeater { model: root.kids; delegate: childSlotComp }
        }
    }

    Component {
        id: compTabView
        Item {
            id: tvWrap
            property string localPreviewTab: ""
            readonly property var tabList: (root.props.tabs && typeof root.props.tabs.length === "number" && root.props.tabs.length > 0)
                ? root.props.tabs : ["Tab 1", "Tab 2", "Tab 3"]
            readonly property var tabValues: {
                const out = [];
                for (let i = 0; i < tabList.length; ++i) out.push(Schema.tabOptionValue(tabList[i]));
                return out;
            }
            readonly property string currentTab: {
                const fallbackVal = String(tabValues[0] || "Tab 1");
                if (root.previewMode) {
                    if (root.bindings.activeTab && root.service) {
                        return root.resolveBoundString("activeTab", fallbackVal);
                    }
                    if (localPreviewTab !== "" && tabValues.indexOf(localPreviewTab) !== -1) return localPreviewTab;
                }
                const cur = String(root.props.activeTab || "");
                return tabValues.indexOf(cur) !== -1 ? cur : fallbackVal;
            }
            readonly property int activeTabIdx: Math.max(0, Math.min(Math.max(0, root.kids.length - 1), tabValues.indexOf(currentTab)))
            implicitHeight: Math.max(64, tvCol.implicitHeight + Number(root.layoutCfg.padding || 0) * 2)

            ColumnLayout {
                id: tvCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: Number(root.layoutCfg.padding || 0)
                spacing: Number(root.layoutCfg.spacing !== undefined ? root.layoutCfg.spacing : 12)

                UI.SegmentTab {
                    Layout.fillWidth: true
                    options: tvWrap.tabList
                    currentValue: tvWrap.currentTab
                    accentThumb: Boolean(root.props.accentThumb)
                    onSelected: (v) => {
                        const val = String(v);
                        if (root.previewMode) {
                            if (root.bindings.activeTab && root.service) {
                                root.service.setPreviewState(root.bindings.activeTab, val);
                            } else {
                                tvWrap.localPreviewTab = val;
                            }
                            if (root.service) root.service.previewExecuteActions(root.events.onSelected, val);
                        } else if (root.service && root.node) {
                            root.service.updateNodeField(root.node.id, "prop", "activeTab", val);
                            root.service.selectNode(root.node.id);
                        }
                    }
                }

                Item {
                    id: tabPanelHost
                    Layout.fillWidth: true
                    clip: true
                    readonly property real targetPanelH: {
                        for (let i = 0; i < panelRepeater.count; ++i) {
                            const it = panelRepeater.itemAt(i);
                            if (it && it.isCurrent) return Math.max(44, it.panelH);
                        }
                        return 44;
                    }
                    implicitHeight: targetPanelH
                    Behavior on implicitHeight {
                        enabled: root.previewMode && !Theme.reduceMotion
                        NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
                    }

                    Repeater {
                        id: panelRepeater
                        model: root.kids
                        delegate: Item {
                            required property var modelData
                            required property int index
                            readonly property bool isCurrent: index === tvWrap.activeTabIdx
                            readonly property real panelH: paneLoader.item ? paneLoader.item.implicitHeight : 44
                            onModelDataChanged: if (paneLoader.item) paneLoader.item.node = modelData
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            implicitHeight: panelH
                            opacity: isCurrent ? 1.0 : 0.0
                            visible: opacity > 0.01
                            enabled: isCurrent
                            Behavior on opacity {
                                enabled: root.previewMode && !Theme.reduceMotion
                                NumberAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic }
                            }

                            Loader {
                                id: paneLoader
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                active: parent.isCurrent || parent.opacity > 0.01
                                source: "CanvasNodeRenderer.qml"
                                onLoaded: {
                                    if (item) {
                                        item.node = modelData;
                                        item.service = root.service;
                                        item.menuHost = root.menuHost;
                                        item.previewMode = root.previewMode;
                                        item.parentType = "tabView";
                                        item.childIndex = index;
                                    }
                                }
                                Connections {
                                    target: root
                                    function onServiceChanged() { if (paneLoader.item) paneLoader.item.service = root.service; }
                                    function onPreviewModeChanged() { if (paneLoader.item) paneLoader.item.previewMode = root.previewMode; }
                                    function onMenuHostChanged() { if (paneLoader.item) paneLoader.item.menuHost = root.menuHost; }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------------
    // COMPONENTS
    // ------------------------------------------------------------------
    Component {
        id: compHeading
        Text {
            text: root.resolveBoundString("text", "Heading")
            color: Theme.text
            font.family: Theme.fontSans
            font.pixelSize: Number(root.props.fontSize || 20)
            font.weight: Font.Bold
            horizontalAlignment: root.textHAlign
            elide: Text.ElideRight
        }
    }

    Component {
        id: compText
        Text {
            text: root.resolveBoundString("text", "Text")
            color: {
                const t = String(root.props.tone || "sub");
                if (t === "primary") return Theme.text;
                if (t === "muted") return Theme.textMuted;
                if (t === "accent") return Theme.accent;
                if (t === "ok") return Theme.ok;
                if (t === "warn") return Theme.warn;
                if (t === "danger") return Theme.dangerText;
                return Theme.textSub;
            }
            font.family: root.props.mono ? Theme.fontMono : Theme.fontSans
            font.pixelSize: Number(root.props.fontSize || 12)
            wrapMode: root.props.wrap !== false ? Text.Wrap : Text.NoWrap
            horizontalAlignment: root.textHAlign
            elide: Text.ElideRight
        }
    }

    Component {
        id: compSectionLabel
        UI.SectionLabel {
            text: root.resolveBoundString("text", "Section")
        }
    }

    Component {
        id: compIcon
        SvgIcon {
            sourceName: String(root.props.iconName || "layers")
            iconSize: Number(root.props.iconSize || 18)
            color: Theme.textSub
        }
    }

    Component {
        id: compProgressBar
        UI.ProgressBar {
            value: root.resolveBoundNum("value", 0.65)
            tone: String(root.props.tone || "accent")
            label: root.resolveBoundString("label", "")
            showPercent: Boolean(root.props.showPercent !== false)
            indeterminate: Boolean(root.props.indeterminate)
        }
    }

    Component {
        id: compDivider
        Rectangle {
            height: 1
            implicitHeight: 1
            color: Theme.borderSubtle
        }
    }

    Component {
        id: compSpacer
        Item {
            implicitHeight: root.isHorizontalParent ? 22 : 20
            implicitWidth: 16
            Rectangle {
                visible: !root.previewMode
                anchors.fill: parent
                radius: 4
                color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.03)
                border.width: 1
                border.color: Theme.borderSubtle
                Text {
                    anchors.centerIn: parent
                    text: "spacer"
                    color: Theme.textMuted
                    font.family: Theme.fontMono
                    font.pixelSize: 9
                }
            }
        }
    }

    Component {
        id: compButton
        UI.Button {
            text: root.resolveBoundString("text", "Button")
            iconName: String(root.props.iconName || "")
            variant: String(root.props.variant || "secondary")
            onClicked: {
                if (root.previewMode && root.service) {
                    root.service.previewExecuteActions(root.events.onClicked, null);
                }
            }
        }
    }

    Component {
        id: compLargeButton
        UI.LargeButton {
            title: root.resolveBoundString("title", "Preset")
            subtitle: root.resolveBoundString("subtitle", "")
            badge: root.resolveBoundString("badge", "")
            iconName: String(root.props.iconName || "layers")
            cardHeight: Number(root.props.cardHeight || 74)
            active: root.resolveBoundBool("active", false)
            onClicked: {
                if (root.previewMode && root.service) {
                    root.service.previewExecuteActions(root.events.onClicked, null);
                }
            }
        }
    }

    Component {
        id: compHubCard
        UI.HubCard {
            title: root.resolveBoundString("title", "Hub")
            subtitle: root.resolveBoundString("subtitle", "")
            pillText: root.resolveBoundString("pillText", "")
            iconName: String(root.props.iconName || "layers")
            onClicked: {
                if (root.previewMode && root.service) {
                    root.service.previewExecuteActions(root.events.onClicked, null);
                }
            }
        }
    }

    Component {
        id: compToggle
        UI.Toggle {
            checked: root.resolveBoundBool("checked", false)
            onToggled: (v) => {
                if (root.previewMode && root.service) {
                    if (root.bindings.checked) root.service.setPreviewState(root.bindings.checked, v);
                    root.service.previewExecuteActions(root.events.onToggled, v);
                }
            }
        }
    }

    Component {
        id: compCheckbox
        UI.Checkbox {
            checked: root.resolveBoundBool("checked", false)
            onToggled: (v) => {
                if (root.previewMode && root.service) {
                    if (root.bindings.checked) root.service.setPreviewState(root.bindings.checked, v);
                    root.service.previewExecuteActions(root.events.onToggled, v);
                }
            }
        }
    }

    Component {
        id: compSlider
        UI.Slider {
            fillSlider: root.fillW
            from: Number(root.props.from || 0)
            to: Number(root.props.to || 100)
            stepSize: Number(root.props.stepSize || 1)
            unit: String(root.props.unit || "%")
            value: root.resolveBoundNum("value", 50)
            onMoved: (v) => {
                if (root.previewMode && root.service) {
                    if (root.bindings.value) root.service.setPreviewState(root.bindings.value, v);
                    root.service.previewExecuteActions(root.events.onMoved, v);
                }
            }
        }
    }

    Component {
        id: compDropdown
        UI.Dropdown {
            options: (root.props.options && typeof root.props.options.length === "number") ? root.props.options : ["Option A", "Option B"]
            currentValue: root.resolveBoundString("currentValue", "Option A")
            placeholder: String(root.props.placeholder || "Select...")
            menuHost: root.menuHost
            onSelected: (v) => {
                if (root.previewMode && root.service) {
                    if (root.bindings.currentValue) root.service.setPreviewState(root.bindings.currentValue, v);
                    root.service.previewExecuteActions(root.events.onSelected, v);
                }
            }
        }
    }

    Component {
        id: compMultiSelect
        UI.MultiSelect {
            mode: String(root.props.mode || "chips")
            options: (root.props.options && typeof root.props.options.length === "number") ? root.props.options : ["Tag 1", "Tag 2"]
            selectedValues: {
                if (root.previewMode && root.service && root.bindings.selectedValues) {
                    const v = root.service.getPreviewState(root.bindings.selectedValues, root.props.selectedValues || []);
                    return (v && typeof v.length === "number") ? v : [];
                }
                return (root.props.selectedValues && typeof root.props.selectedValues.length === "number") ? root.props.selectedValues : [];
            }
            menuHost: root.menuHost
            onSelectionChanged: (vals) => {
                if (root.previewMode && root.service) {
                    if (root.bindings.selectedValues) root.service.setPreviewState(root.bindings.selectedValues, vals);
                    root.service.previewExecuteActions(root.events.onSelectionChanged, vals);
                }
            }
        }
    }

    Component {
        id: compSegmentTab
        UI.SegmentTab {
            options: (root.props.options && typeof root.props.options.length === "number") ? root.props.options : ["Tab 1", "Tab 2", "Tab 3"]
            currentValue: root.resolveBoundString("currentValue", "Tab 1")
            accentThumb: Boolean(root.props.accentThumb)
            onSelected: (v) => {
                if (root.previewMode && root.service) {
                    if (root.bindings.currentValue) root.service.setPreviewState(root.bindings.currentValue, v);
                    root.service.previewExecuteActions(root.events.onSelected, v);
                }
            }
        }
    }

    Component {
        id: compInputField
        UI.InputField {
            placeholder: String(root.props.placeholder || "Type here...")
            iconName: String(root.props.iconName || "")
            text: root.resolveBoundString("text", "")
            onTextChanged: {
                if (root.previewMode && root.service && root.bindings.text) {
                    root.service.setPreviewState(root.bindings.text, text);
                }
            }
            onAccepted: {
                if (root.previewMode && root.service) {
                    root.service.previewExecuteActions(root.events.onAccepted, text);
                }
            }
        }
    }

    // ------------------------------------------------------------------
    // CUSTOM QML COMPONENT (Safe Loader with Error Fallback)
    // ------------------------------------------------------------------
    Component {
        id: compCustom
        Item {
            implicitHeight: customLoader.status === Loader.Ready && customLoader.item
                ? Math.max(28, customLoader.item.implicitHeight)
                : 52

            Loader {
                id: customLoader
                anchors.left: parent.left
                anchors.right: parent.right
                source: root.customUrl()
                onLoaded: {
                    if (!item) return;
                    const keys = Object.keys(root.props || {});
                    for (let i = 0; i < keys.length; ++i) {
                        const k = keys[i];
                        if (k === "componentName") continue;
                        if (item.hasOwnProperty(k)) {
                            try { item[k] = root.props[k]; } catch (e) {}
                        }
                    }
                }
            }

            Rectangle {
                visible: customLoader.status === Loader.Error
                anchors.fill: parent
                radius: Theme.radiusControl
                color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.10)
                border.width: 1
                border.color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.42)
                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 8
                    SvgIcon { sourceName: "alert-triangle"; iconSize: 15; color: Theme.dangerText }
                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: "Custom QML error: " + (root.props.componentName || root.ntype)
                        color: Theme.dangerText
                        font.family: Theme.fontMono
                        font.pixelSize: 11
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }

    // Background hit-area for frames (sits behind contentHolder so single-clicking any child selects the child directly!)
    MouseArea {
        id: frameBgMouse
        visible: root.isFrame && !root.previewMode
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        hoverEnabled: true
        preventStealing: didDrag
        z: 0
        property real startX: 0
        property real startY: 0
        property bool didDrag: false
        onPressed: (mouse) => {
            if (mouse.button === Qt.RightButton && didDrag && root.service) {
                didDrag = false;
                root.service.cancelDrag();
                return;
            }
            if (mouse.button !== Qt.LeftButton) return;
            startX = mouse.x;
            startY = mouse.y;
            didDrag = false;
            if (root.menuHost && typeof root.menuHost.forceActiveFocus === "function") root.menuHost.forceActiveFocus();
            if (root.service && root.node) root.service.selectNode(root.node.id);
        }
        onPositionChanged: (mouse) => {
            if (!pressed || (mouse.buttons & Qt.LeftButton) === 0 || !root.service || !root.node || !root.menuHost) return;
            const dist = Math.hypot(mouse.x - startX, mouse.y - startY);
            const pt = frameBgMouse.mapToItem(root.menuHost, mouse.x, mouse.y);
            if (!didDrag && dist > 8) {
                didDrag = true;
                root.service.startTreeDrag(root.node.id, root.node.name || root.node.type, "layout", pt.x, pt.y);
            }
            if (didDrag) root.service.updateDragPointer(root.menuHost, pt.x, pt.y);
        }
        onReleased: (mouse) => {
            if (mouse.button !== Qt.LeftButton) return;
            if (didDrag && root.service) root.service.commitDrag();
            didDrag = false;
        }
        onClicked: (mouse) => {
            if (!root.service || !root.node || didDrag) return;
            if (mouse.button === Qt.RightButton) {
                const host = root.menuHost || root;
                const pt = frameBgMouse.mapToItem(host, mouse.x, mouse.y);
                root.service.requestNodeContextMenu(root.node.id, pt.x, pt.y);
            } else {
                if (root.menuHost && typeof root.menuHost.forceActiveFocus === "function") root.menuHost.forceActiveFocus();
                root.service.selectNode(root.node.id);
            }
        }
        onDoubleClicked: (mouse) => {
            if (mouse.button !== Qt.LeftButton) return;
            if (root.service && root.node) {
                root.service.drillIntoFrame(root.node.id, root, mouse.x, mouse.y);
            }
        }
    }

    // ------------------------------------------------------------------
    // DESIGN MODE SELECTION / HOVER / DRAG-TIME GUIDES / FLOATING HANDLE
    // ------------------------------------------------------------------
    Rectangle {
        id: designFrameBox
        visible: !root.previewMode
        anchors.fill: parent
        radius: 6
        readonly property bool dragActive: Boolean(root.service && root.service.dragging)
        readonly property bool showEmptyGuide: !dragActive && root.isFrame && !root.isRootNode && root.kids.length === 0
        readonly property bool showDragGuide: dragActive && root.isFrame && !root.isRootNode
        color: (root.isDropTarget && root.dropPos === "inside")
            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.08)
            : "transparent"
        border.width: root.isSelected ? 1.5 : ((nodeHover.hovered && !dragActive && !root.isRootNode) || showDragGuide || showEmptyGuide ? 1 : 0)
        border.color: root.isSelected
            ? Theme.accent
            : ((nodeHover.hovered && !dragActive && !root.isRootNode)
                ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42)
                : (showDragGuide
                    ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.16)
                    : (showEmptyGuide ? Theme.borderSubtle : "transparent")))
        z: 10

        Behavior on border.color { enabled: !Theme.reduceMotion; ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
        Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }

        // Floating Drag Handle Pill (allows grabbing filled Frames directly on Canvas)
        Rectangle {
            id: dragHandlePill
            readonly property bool showHandle: !root.previewMode
                && !root.isRootNode
                && !(root.service && root.service.dragging)
                && (root.isSelected || nodeHover.hovered || handleMouse.containsMouse || parentBtnMouse.containsMouse)
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: 2
            anchors.rightMargin: 4
            z: 25
            height: 19
            implicitWidth: Math.min(180, handleRow.implicitWidth + 10)
            radius: 5
            color: root.isSelected ? Theme.accent : Theme.surfaceRaised
            border.width: root.isSelected ? 0 : 1
            border.color: Theme.borderSubtle
            opacity: showHandle ? 1.0 : 0.0
            visible: opacity > 0.01
            clip: true

            Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

            RowLayout {
                id: handleRow
                anchors.fill: parent
                anchors.leftMargin: 5
                anchors.rightMargin: 4
                spacing: 4

                SvgIcon {
                    sourceName: "grip-vertical"
                    iconSize: 11
                    color: root.isSelected ? Theme.accentFg : Theme.textSub
                }

                Text {
                    Layout.maximumWidth: 118
                    Layout.minimumWidth: 0
                    text: (root.hasVisibleWhen ? "if • " : "") + (root.node ? (root.node.name || root.node.type) : "")
                    color: root.isSelected ? Theme.accentFg : Theme.text
                    font.family: Theme.fontMono
                    font.pixelSize: 9
                    font.weight: Font.DemiBold
                    maximumLineCount: 1
                    elide: Text.ElideRight
                }

                Rectangle {
                    id: selectParentBtn
                    visible: root.isSelected && root.canSelectParent
                    width: 14
                    height: 14
                    radius: 3
                    color: parentBtnMouse.containsMouse ? Qt.rgba(Theme.accentFg.r, Theme.accentFg.g, Theme.accentFg.b, 0.22) : "transparent"

                    SvgIcon {
                        anchors.centerIn: parent
                        sourceName: "arrow-up"
                        iconSize: 9
                        color: Theme.accentFg
                    }

                    MouseArea {
                        id: parentBtnMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: {
                            if (root.parentNodeInfo && root.parentNodeInfo.parent && root.service) {
                                root.service.selectNode(root.parentNodeInfo.parent.id);
                            }
                        }
                    }
                }
            }

            MouseArea {
                id: handleMouse
                anchors.fill: parent
                anchors.rightMargin: selectParentBtn.visible ? 18 : 0
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                hoverEnabled: true
                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                preventStealing: didDrag
                property real startX: 0
                property real startY: 0
                property bool didDrag: false
                onPressed: (mouse) => {
                    if (mouse.button === Qt.RightButton && didDrag && root.service) {
                        didDrag = false;
                        root.service.cancelDrag();
                        return;
                    }
                    if (mouse.button !== Qt.LeftButton) return;
                    startX = mouse.x;
                    startY = mouse.y;
                    didDrag = false;
                    if (root.menuHost && typeof root.menuHost.forceActiveFocus === "function") root.menuHost.forceActiveFocus();
                }
                onPositionChanged: (mouse) => {
                    if (!pressed || (mouse.buttons & Qt.LeftButton) === 0 || !root.service || !root.node || !root.menuHost) return;
                    const dist = Math.hypot(mouse.x - startX, mouse.y - startY);
                    const pt = handleMouse.mapToItem(root.menuHost, mouse.x, mouse.y);
                    if (!didDrag && dist > 6) {
                        didDrag = true;
                        root.service.startTreeDrag(root.node.id, root.node.name || root.node.type, root.isFrame ? "layout" : (root.isCustom ? "code" : "square-rounded"), pt.x, pt.y);
                    }
                    if (didDrag) root.service.updateDragPointer(root.menuHost, pt.x, pt.y);
                }
                onReleased: (mouse) => {
                    if (mouse.button !== Qt.LeftButton) return;
                    if (didDrag && root.service) root.service.commitDrag();
                    didDrag = false;
                }
                onClicked: (mouse) => {
                    if (!root.service || !root.node || didDrag) return;
                    if (mouse.button === Qt.RightButton && root.menuHost) {
                        const pt = handleMouse.mapToItem(root.menuHost, mouse.x, mouse.y);
                        root.service.requestNodeContextMenu(root.node.id, pt.x, pt.y);
                    } else {
                        root.service.selectNode(root.node.id);
                    }
                }
            }
        }

        // Foreground hit-area ONLY for leaf/custom nodes (frames use frameBgMouse behind children)
        MouseArea {
            id: designMouse
            anchors.fill: parent
            enabled: !root.previewMode && !root.isFrame
            visible: !root.previewMode && !root.isFrame
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            hoverEnabled: true
            preventStealing: didDrag
            propagateComposedEvents: false
            property real startX: 0
            property real startY: 0
            property bool didDrag: false
            onPressed: (mouse) => {
                if (mouse.button === Qt.RightButton && didDrag && root.service) {
                    didDrag = false;
                    root.service.cancelDrag();
                    return;
                }
                if (mouse.button !== Qt.LeftButton) return;
                startX = mouse.x;
                startY = mouse.y;
                didDrag = false;
            }
            onPositionChanged: (mouse) => {
                if (!pressed || (mouse.buttons & Qt.LeftButton) === 0 || !root.service || !root.node || !root.menuHost) return;
                const dist = Math.hypot(mouse.x - startX, mouse.y - startY);
                const pt = designMouse.mapToItem(root.menuHost, mouse.x, mouse.y);
                if (!didDrag && dist > 6) {
                    didDrag = true;
                    root.service.startTreeDrag(root.node.id, root.node.name || root.node.type, root.isCustom ? "code" : "square-rounded", pt.x, pt.y);
                }
                if (didDrag) root.service.updateDragPointer(root.menuHost, pt.x, pt.y);
            }
            onReleased: (mouse) => {
                if (mouse.button !== Qt.LeftButton) return;
                if (didDrag && root.service) root.service.commitDrag();
                didDrag = false;
            }
            onClicked: (mouse) => {
                if (!root.service || !root.node || didDrag) return;
                if (mouse.button === Qt.RightButton) {
                    const host = root.menuHost || root;
                    const pt = designMouse.mapToItem(host, mouse.x, mouse.y);
                    root.service.requestNodeContextMenu(root.node.id, pt.x, pt.y);
                } else {
                    if (root.menuHost && typeof root.menuHost.forceActiveFocus === "function") root.menuHost.forceActiveFocus();
                    root.service.selectNode(root.node.id);
                }
            }
        }
    }

    UI.ContextHover {
        target: root
        enabled: root.previewMode && root.hasContextHover
        forceOpen: !root.previewMode && root.hasContextHover && Boolean(root.service && root.node && root.service.previewHoverNodeId === root.node.id)
        title: root.contextHover && root.contextHover.title ? String(root.contextHover.title) : ""
        description: root.contextHover && root.contextHover.description ? String(root.contextHover.description) : ""
        mediaSource: root.contextHover && root.contextHover.mediaSource ? String(root.contextHover.mediaSource) : ""
        mediaType: root.contextHover && root.contextHover.mediaType ? String(root.contextHover.mediaType) : "auto"
        mediaHeight: root.contextHover && root.contextHover.mediaHeight > 0 ? Number(root.contextHover.mediaHeight) : 140
        placement: root.contextHover && root.contextHover.placement ? String(root.contextHover.placement) : "auto"
        followCursor: Boolean(root.contextHover && root.contextHover.followCursor)
        delayMs: root.contextHover && root.contextHover.delayMs !== undefined ? Number(root.contextHover.delayMs) : 500
        details: (root.contextHover && Array.isArray(root.contextHover.details)) ? root.contextHover.details : []
    }
}
