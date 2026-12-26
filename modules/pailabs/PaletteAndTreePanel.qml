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
    required property var dragRoot

    signal openCustomEditor(string componentName)
    signal openImportCustom()

    Layout.preferredWidth: 264
    Layout.fillHeight: true
    color: Theme.pillBg
    clip: true

    property string paletteTab: "frames" // "frames" | "components" | "presets" | "custom"
    property string filterText: ""

    readonly property var customList: {
        if (service) void service.treeRevision;
        return (service && service.activeProject && Array.isArray(service.activeProject.customComponents))
            ? service.activeProject.customComponents
            : [];
    }

    readonly property var paletteItems: {
        const q = filterText.trim().toLowerCase();
        let src = [];
        if (paletteTab === "frames") {
            src = Schema.FRAMES.map(function(f) { return { kind: "frame", id: f.type, label: f.label, icon: f.icon, desc: f.desc, meta: null }; });
        } else if (paletteTab === "components") {
            src = Schema.COMPONENTS.map(function(c) { return { kind: "component", id: c.type, label: c.label, icon: c.icon, desc: c.desc, meta: null }; });
        } else if (paletteTab === "presets") {
            src = Schema.PRESETS.map(function(p) { return { kind: "preset", id: p.id, label: p.label, icon: p.icon, desc: p.desc, meta: null }; });
        } else {
            src = customList.map(function(cm) {
                return { kind: "custom", id: cm.name, label: cm.name, icon: "code", desc: (cm.props ? cm.props.length : 0) + " props", meta: cm };
            });
        }
        return src.filter(function(it) {
            if (q === "") return true;
            return (it.label + " " + it.id + " " + it.desc).toLowerCase().indexOf(q) !== -1;
        });
    }

    readonly property var treeRows: {
        if (service) void service.treeRevision;
        if (!service || !service.activePage || !service.activePage.root) return [];
        let rows = Schema.flattenTree(service.activePage.root, service.collapsedNodes);
        if (service.sidebarHeaderRoot) {
            rows = rows.concat(Schema.flattenTree(service.sidebarHeaderRoot, service.collapsedNodes));
        }
        if (service.sidebarBodyRoot) {
            rows = rows.concat(Schema.flattenTree(service.sidebarBodyRoot, service.collapsedNodes));
        }
        if (service.sidebarFooterRoot) {
            rows = rows.concat(Schema.flattenTree(service.sidebarFooterRoot, service.collapsedNodes));
        }
        return rows;
    }

    // Right divider
    Rectangle {
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: parent.right
        width: 1
        color: Theme.borderSubtle
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 10
        anchors.rightMargin: 11
        spacing: 8

        // Segmented Palette Tabs
        Rectangle {
            Layout.fillWidth: true
            height: 30
            radius: Theme.radiusControl
            color: Theme.cardBg
            border.width: 1
            border.color: Theme.borderSubtle

            RowLayout {
                anchors.fill: parent
                anchors.margins: 2
                spacing: 2

                Repeater {
                    model: [
                        { key: "frames", label: "Frm" },
                        { key: "components", label: "Cmp" },
                        { key: "presets", label: "Pre" },
                        { key: "custom", label: "Cst" }
                    ]
                    delegate: Rectangle {
                        id: tabBtn
                        required property var modelData
                        readonly property bool active: root.paletteTab === modelData.key
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: Math.max(4, Theme.radiusControl - 2)
                        color: active ? Theme.surfaceRaised : (tabMouse.containsMouse ? Theme.cardHover : "transparent")
                        Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }

                        Text {
                            anchors.centerIn: parent
                            text: tabBtn.modelData.label
                            color: tabBtn.active ? Theme.text : Theme.textSub
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            font.weight: tabBtn.active ? Font.DemiBold : Font.Normal
                        }

                        MouseArea {
                            id: tabMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: {
                                root.paletteTab = tabBtn.modelData.key;
                                if (root.service) root.service.playLabsSfx("ui-click", 0.48);
                            }
                        }
                    }
                }
            }
        }

        UI.InputField {
            Layout.fillWidth: true
            iconName: "search"
            fieldHeight: 28
            placeholder: "Filter " + root.paletteTab
            text: root.filterText
            onTextChanged: root.filterText = text
        }

        // Custom tab actions
        RowLayout {
            visible: root.paletteTab === "custom"
            Layout.fillWidth: true
            spacing: 6

            UI.Button {
                fillWidth: true
                fixedHeight: 28
                fontSize: 11
                text: "New"
                iconName: "plus"
                variant: "secondary"
                onClicked: root.openCustomEditor("")
            }
            UI.Button {
                fillWidth: true
                fixedHeight: 28
                fontSize: 11
                text: "Import"
                iconName: "file-plus"
                variant: "secondary"
                onClicked: root.openImportCustom()
            }
        }

        // Palette List (also acts as Trash Drop Zone when dragging existing nodes from Canvas/Tree)
        Item {
            id: paletteDropArea
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredHeight: 260

            Component.onCompleted: if (root.service) root.service.registerTrashZone(paletteDropArea)
            Component.onDestruction: if (root.service) root.service.registerTrashZone(null)

            Flickable {
                anchors.fill: parent
                clip: true
                contentWidth: width
                contentHeight: palCol.implicitHeight + 4
                boundsBehavior: Flickable.StopAtBounds

                ColumnLayout {
                    id: palCol
                    width: parent.width
                    spacing: 4

                Repeater {
                    model: root.paletteItems

                    delegate: Rectangle {
                        id: palRow
                        required property var modelData
                        Layout.fillWidth: true
                        height: 36
                        radius: Theme.radiusControl
                        color: palMouse.containsMouse ? Theme.cardHover : Theme.cardBg
                        border.width: 1
                        border.color: palMouse.containsMouse
                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.40)
                            : Theme.borderSubtle
                        scale: palMouse.pressed ? 0.98 : 1.0
                        clip: true

                        Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                        Behavior on scale { enabled: !Theme.reduceMotion; NumberAnimation { duration: 140; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 6
                            spacing: 8

                            SvgIcon {
                                sourceName: palRow.modelData.icon || "layers"
                                iconSize: 14
                                color: Theme.textSub
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: 0

                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: palRow.modelData.label
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    elide: Text.ElideRight
                                }
                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: palRow.modelData.desc
                                    color: Theme.textMuted
                                    font.family: Theme.fontSans
                                    font.pixelSize: 10
                                    elide: Text.ElideRight
                                }
                            }

                            UI.Button {
                                visible: palRow.modelData.kind === "custom"
                                variant: "subtle"
                                iconName: "edit"
                                fixedWidth: 24
                                fixedHeight: 24
                                horizontalPadding: 0
                                onClicked: root.openCustomEditor(palRow.modelData.id)
                            }
                        }

                        MouseArea {
                            id: palMouse
                            anchors.fill: parent
                            anchors.rightMargin: palRow.modelData.kind === "custom" ? 28 : 0
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            hoverEnabled: true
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
                            }
                            onPositionChanged: (mouse) => {
                                if (!pressed || !root.dragRoot) return;
                                const dist = Math.hypot(mouse.x - startX, mouse.y - startY);
                                const pt = palMouse.mapToItem(root.dragRoot, mouse.x, mouse.y);
                                if (!didDrag && dist > 6) {
                                    didDrag = true;
                                    root.service.startPaletteDrag(
                                        palRow.modelData.kind,
                                        palRow.modelData.id,
                                        palRow.modelData.label,
                                        palRow.modelData.icon,
                                        palRow.modelData.meta,
                                        pt.x, pt.y
                                    );
                                }
                                if (didDrag) {
                                    root.service.updateDragPointer(root.dragRoot, pt.x, pt.y);
                                }
                            }
                            onReleased: {
                                if (didDrag) root.service.commitDrag();
                            }
                            onDoubleClicked: {
                                root.service.insertFromPalette(
                                    palRow.modelData.kind,
                                    palRow.modelData.id,
                                    palRow.modelData.meta,
                                    root.service.selectedNodeId,
                                    "inside"
                                );
                            }
                        }
                    }
                }

                Text {
                    visible: root.paletteItems.length === 0
                    Layout.fillWidth: true
                    text: root.paletteTab === "custom" ? "No custom QML components yet" : "No matching items"
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    horizontalAlignment: Text.AlignHCenter
                }
            }
            }

            // Drag-to-delete overlay when dragging an existing frame/component
            Rectangle {
                readonly property bool activeDrag: Boolean(root.service && root.service.dragging && root.service.dragKind === "tree")
                readonly property bool hoveredTrash: Boolean(activeDrag && root.service.dropSurface === "trash")
                visible: activeDrag
                anchors.fill: parent
                radius: Theme.radiusCard
                color: hoveredTrash
                    ? Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.24)
                    : Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.10)
                border.width: hoveredTrash ? 2 : 1
                border.color: hoveredTrash
                    ? Theme.danger
                    : Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.55)
                z: 20

                Behavior on color { enabled: !Theme.reduceMotion; ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 6
                    SvgIcon {
                        Layout.alignment: Qt.AlignHCenter
                        sourceName: "trash"
                        iconSize: 22
                        color: Theme.dangerText
                    }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: parent.parent.hoveredTrash ? "Release to delete" : "Drop here to delete"
                        color: Theme.dangerText
                        font.family: Theme.fontSans
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                    }
                }
            }
        }

        // Divider between Palette & Layer Tree
        Rectangle {
            Layout.fillWidth: true
            height: 1
            color: Theme.borderSubtle
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            UI.SectionLabel {
                Layout.fillWidth: true
                text: "Layer Tree"
            }
            Text {
                text: String(root.treeRows.length)
                color: Theme.textMuted
                font.family: Theme.fontMono
                font.pixelSize: 10
            }
        }

        // Layer Tree
        Flickable {
            id: treeFlick
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredHeight: 240
            clip: true
            contentWidth: width
            contentHeight: treeCol.implicitHeight + 6
            boundsBehavior: Flickable.StopAtBounds

            Component.onCompleted: if (root.service) root.service.registerTreeFlickable(treeFlick)
            Component.onDestruction: if (root.service) root.service.registerTreeFlickable(null)

            ColumnLayout {
                id: treeCol
                width: parent.width
                spacing: 2

                Repeater {
                    model: root.treeRows

                    delegate: Rectangle {
                        id: treeRow
                        required property var modelData
                        readonly property var node: modelData.node
                        readonly property bool isSel: Boolean(root.service && root.service.selectedNodeId === node.id)
                        readonly property bool isDrop: Boolean(root.service && root.service.dragging && (root.service.dropSurface === "tree" || root.service.dropSurface === "canvas") && root.service.dropTargetId === node.id)
                        readonly property bool isDropReceiver: Boolean(root.service && root.service.dragging && root.service.dropValid && root.service.dropReceiverId === node.id)
                        readonly property bool isDropInvalid: Boolean(isDrop && root.service && !root.service.dropValid)
                        readonly property string dropPos: isDrop ? root.service.dropPosition : ""

                        Layout.fillWidth: true
                        height: 28
                        radius: 6
                        color: isSel
                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.16)
                            : ((isDrop && dropPos === "inside") || isDropReceiver
                                ? (isDropInvalid ? Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.14) : Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.13))
                                : (treeMouse.containsMouse ? Theme.cardBg : "transparent"))
                        border.width: ((isDrop && (dropPos === "inside" || isDropInvalid)) || isDropReceiver) ? 1 : 0
                        border.color: isDropInvalid ? Theme.danger : Theme.accent
                        opacity: node.hidden ? 0.45 : 1.0
                        clip: true

                        Component.onCompleted: {
                            if (root.service) root.service.registerDropTarget("tree", node.id, treeRow, modelData.isFrame);
                        }
                        Component.onDestruction: {
                            if (root.service) root.service.unregisterDropTarget("tree", node.id);
                        }

                        // Drop hairlines
                        Rectangle {
                            visible: treeRow.isDrop && !treeRow.isDropInvalid && (treeRow.dropPos === "before" || treeRow.dropPos === "top" || treeRow.dropPos === "left")
                            anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                            height: 2; color: Theme.accent
                        }
                        Rectangle {
                            visible: treeRow.isDrop && !treeRow.isDropInvalid && (treeRow.dropPos === "after" || treeRow.dropPos === "bottom" || treeRow.dropPos === "right")
                            anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                            height: 2; color: Theme.accent
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 6 + Math.min(4, treeRow.modelData.depth) * 12
                            anchors.rightMargin: 4
                            spacing: 4

                            SvgIcon {
                                visible: treeRow.modelData.isFrame
                                sourceName: "chevron-right"
                                iconSize: 11
                                color: Theme.textMuted
                                rotation: treeRow.modelData.collapsed ? 0 : 90
                                Behavior on rotation { enabled: !Theme.reduceMotion; NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                MouseArea {
                                    anchors.fill: parent
                                    anchors.margins: -4
                                    onClicked: root.service.toggleNodeCollapsed(treeRow.node.id)
                                }
                            }
                            Item { visible: !treeRow.modelData.isFrame; width: 11; height: 11 }

                            SvgIcon {
                                sourceName: treeRow.modelData.isFrame ? "layout" : (treeRow.node.kind === "custom" ? "code" : "square-rounded")
                                iconSize: 12
                                color: treeRow.isSel ? Theme.accent : Theme.textSub
                            }

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: {
                                    if (root.service) void root.service.propRevision;
                                    return treeRow.node.name || treeRow.node.type;
                                }
                                color: treeRow.isSel ? Theme.text : Theme.textSub
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                                font.weight: treeRow.isSel ? Font.DemiBold : Font.Normal
                                elide: Text.ElideRight
                            }

                            Text {
                                visible: treeRow.isDropReceiver && !treeRow.isDropInvalid
                                text: "drop"
                                color: Theme.accent
                                font.family: Theme.fontMono
                                font.pixelSize: 9
                                font.weight: Font.DemiBold
                            }

                            Text {
                                visible: Boolean(treeRow.node.autoWrapped) && !treeRow.isDropReceiver
                                text: "auto"
                                color: Theme.textMuted
                                font.family: Theme.fontMono
                                font.pixelSize: 9
                            }

                            SvgIcon {
                                visible: Boolean(treeRow.node.contextHover && treeRow.node.contextHover.enabled)
                                sourceName: "info"
                                iconSize: 10
                                color: Theme.textMuted
                            }

                            SvgIcon {
                                sourceName: treeRow.node.hidden ? "eye-off" : "eye"
                                iconSize: 11
                                color: Theme.textMuted
                                opacity: treeMouse.containsMouse || treeRow.node.hidden ? 1.0 : 0.0
                                MouseArea {
                                    anchors.fill: parent
                                    anchors.margins: -4
                                    onClicked: {
                                        root.service.mutateActiveProject(function(proj) {
                                            const pg = proj.pages.find(function(p) { return p.id === root.service.selectedPageId; });
                                            const n = pg ? Schema.findNode(pg.root, treeRow.node.id) : null;
                                            if (n) n.hidden = !n.hidden;
                                        }, true);
                                    }
                                }
                            }
                        }

                        MouseArea {
                            id: treeMouse
                            anchors.fill: parent
                            anchors.leftMargin: 18
                            anchors.rightMargin: 20
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            hoverEnabled: true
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
                                if (mouse.button === Qt.RightButton) return;
                                startX = mouse.x;
                                startY = mouse.y;
                                didDrag = false;
                            }
                            onPositionChanged: (mouse) => {
                                if (!pressed || (mouse.buttons & Qt.LeftButton) === 0 || !root.dragRoot) return;
                                const dist = Math.hypot(mouse.x - startX, mouse.y - startY);
                                const pt = treeMouse.mapToItem(root.dragRoot, mouse.x, mouse.y);
                                if (!didDrag && dist > 6) {
                                    didDrag = true;
                                    root.service.startTreeDrag(
                                        treeRow.node.id,
                                        treeRow.node.name || treeRow.node.type,
                                        treeRow.modelData.isFrame ? "layout" : "square-rounded",
                                        pt.x, pt.y
                                    );
                                }
                                if (didDrag) {
                                    root.service.updateDragPointer(root.dragRoot, pt.x, pt.y);
                                }
                            }
                            onReleased: (mouse) => {
                                if (mouse.button === Qt.RightButton) return;
                                if (didDrag) root.service.commitDrag();
                            }
                            onClicked: (mouse) => {
                                if (mouse.button === Qt.RightButton && root.dragRoot) {
                                    const pt = treeMouse.mapToItem(root.dragRoot, mouse.x, mouse.y);
                                    root.service.requestNodeContextMenu(treeRow.node.id, pt.x, pt.y);
                                } else {
                                    root.service.selectNode(treeRow.node.id);
                                    root.service.playLabsSfx("ui-click", 0.36);
                                }
                            }
                            onDoubleClicked: (mouse) => {
                                if (mouse.button !== Qt.LeftButton) return;
                                if (treeRow.modelData.isFrame) {
                                    root.service.drillIntoFrame(treeRow.node.id, null, 0, 0);
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
