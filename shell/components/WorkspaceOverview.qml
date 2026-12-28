import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import ".."
import "../services"
import "common"

Item {
    id: root

    required property var shellState

    property var workspaces: []
    property int nextEmptyWsId: -1
    property int selectedIdx: 0
    property string _lastFingerprint: ""

    readonly property bool isOpen: shellState.openPopover === "overview"
    property bool captureReady: false
    property int captureEpoch: 0

    // Drag-and-drop state
    property bool isDragging: false
    property string dragAddr: ""
    property string dragTitle: ""
    property string dragAppClass: ""
    property int dragFromWsId: -1
    property real dragX: 0
    property real dragY: 0
    property int dropTargetWsId: -1

    readonly property int totalWindows: {
        let total = 0;
        for (let i = 0; i < workspaces.length; ++i) {
            total += workspaces[i].windows ? workspaces[i].windows.length : 0;
        }
        return total;
    }

    readonly property bool showNewWsDrop: isDragging && nextEmptyWsId > 0
    readonly property int cardCount: workspaces.length + (showNewWsDrop ? 1 : 0)
    readonly property int gridCols: Math.max(1, Math.min(5, cardCount))

    readonly property bool multiMonitor: Quickshell.screens.length > 1

    readonly property var keyHints: [
        { key: "1–0", label: "Jump" },
        { key: "Drag", label: "Move" },
        { key: "Esc", label: "Close" }
    ]

    implicitWidth: workspaces.length === 0
        ? 640
        : Math.max(640, Math.min(1060, gridCols * 248 + (gridCols - 1) * 10))
    implicitHeight: headerRow.implicitHeight + 12
        + (workspaces.length > 0 ? grid.implicitHeight : emptyState.implicitHeight)

    onIsOpenChanged: {
        if (isOpen) {
            captureReady = false;
            captureGateTimer.restart();
        } else {
            captureGateTimer.stop();
            captureReady = false;
            cancelDrag();
        }
    }

    function _fingerprint(list) {
        let out = "";
        for (let i = 0; i < list.length; ++i) {
            const ws = list[i];
            out += ws.id + ":" + (ws.isFocused ? 1 : 0) + ":" + (ws.monitorName || "") + "[";
            const wins = ws.windows || [];
            for (let j = 0; j < wins.length; ++j) {
                const w = wins[j];
                out += (w.address || "") + "," + (w.focused ? 1 : 0) + "," + (w.wayland ? 1 : 0) + ","
                    + Math.round((w.relX || 0) * 100) + "," + Math.round((w.relY || 0) * 100) + ","
                    + Math.round((w.relW || 0) * 100) + "," + Math.round((w.relH || 0) * 100) + ","
                    + (w.title || "") + ";";
            }
            out += "]|";
        }
        return out;
    }

    function refresh(force) {
        const all = CompositorService.workspaceOverviewModel();
        const active = [];
        const usedIds = {};
        for (let i = 0; i < all.length; ++i) {
            const ws = all[i];
            if (ws.windows && ws.windows.length > 0) {
                active.push(ws);
                usedIds[ws.id] = true;
            }
        }

        let firstEmpty = -1;
        for (let id = 1; id <= 10; ++id) {
            if (!usedIds[id]) {
                firstEmpty = id;
                break;
            }
        }
        nextEmptyWsId = firstEmpty;

        const fp = _fingerprint(active);
        if (!force && fp === _lastFingerprint) return;
        _lastFingerprint = fp;
        workspaces = active;

        if (workspaces.length === 0) {
            selectedIdx = 0;
        } else if (selectedIdx >= workspaces.length) {
            selectedIdx = workspaces.length - 1;
        }
    }

    function resetAndFocus() {
        CompositorService.refreshOverviewData();
        refresh(false);
        refreshDebounce.restart();
        let focusedIdx = 0;
        for (let i = 0; i < workspaces.length; ++i) {
            if (workspaces[i].isFocused) {
                focusedIdx = i;
                break;
            }
        }
        selectedIdx = focusedIdx;
        if (isOpen) {
            captureReady = false;
            captureGateTimer.restart();
        }
        focusTimer.restart();
    }

    function activateWorkspace(wsId) {
        CompositorService.switchWorkspace(wsId);
        shellState.closePopovers();
    }

    function activateWindow(addr) {
        if (addr && addr !== "") {
            CompositorService.focusWindow(addr);
        }
        shellState.closePopovers();
    }

    function moveSelection(delta) {
        if (workspaces.length === 0) return;
        const next = selectedIdx + delta;
        if (next >= 0 && next < workspaces.length) {
            selectedIdx = next;
        }
    }

    function primaryAppLabel(winList) {
        if (!winList || winList.length === 0) return "Empty";
        for (let i = 0; i < winList.length; ++i) {
            if (winList[i].focused) return winList[i].appClass || winList[i].title || "Window";
        }
        return winList[0].appClass || winList[0].title || "Window";
    }

    function updateDropTarget(rx, ry) {
        let hitWsId = -1;
        for (let i = 0; i < wsRepeater.count; ++i) {
            const card = wsRepeater.itemAt(i);
            if (!card || !card.visible) continue;
            const pt = card.mapFromItem(root, rx, ry);
            if (pt.x >= 0 && pt.y >= 0 && pt.x <= card.width && pt.y <= card.height) {
                hitWsId = card.modelData.id;
                break;
            }
        }
        if (hitWsId < 0 && newWsDropCard.visible) {
            const npt = newWsDropCard.mapFromItem(root, rx, ry);
            if (npt.x >= 0 && npt.y >= 0 && npt.x <= newWsDropCard.width && npt.y <= newWsDropCard.height) {
                hitWsId = root.nextEmptyWsId;
            }
        }
        dropTargetWsId = hitWsId;
    }

    function scheduleDynamicSync(rearmThumbs) {
        CompositorService.refreshOverviewData();
        refreshDebounce.restart();
        if (rearmThumbs) {
            settleSyncTimer.restart();
        }
    }

    function finishDrag() {
        const addr = dragAddr;
        const targetWs = dropTargetWsId;
        const fromWs = dragFromWsId;
        cancelDrag();
        if (addr !== "" && targetWs > 0 && targetWs !== fromWs) {
            CompositorService.moveWindowToWorkspace(addr, targetWs, true);
            scheduleDynamicSync(true);
        }
    }

    function cancelDrag() {
        isDragging = false;
        dragAddr = "";
        dragTitle = "";
        dragAppClass = "";
        dragFromWsId = -1;
        dropTargetWsId = -1;
    }

    Timer {
        id: focusTimer
        interval: 50
        repeat: false
        onTriggered: root.forceActiveFocus()
    }

    Timer {
        id: captureGateTimer
        interval: Theme.reduceMotion ? 30 : 140
        repeat: false
        onTriggered: {
            if (root.isOpen) root.captureReady = true;
        }
    }

    Timer {
        id: refreshDebounce
        interval: 80
        repeat: false
        onTriggered: root.refresh(false)
    }

    Timer {
        id: settleSyncTimer
        interval: 260
        repeat: false
        onTriggered: {
            if (!root.isOpen) return;
            CompositorService.refreshOverviewData();
            refreshDebounce.restart();
            root.captureEpoch += 1;
        }
    }

    Connections {
        target: CompositorService
        enabled: root.isOpen
        function onWindowEvent(n) {
            if (n === "movewindow" || n === "movewindowv2" || n === "openwindow" || n === "closewindow" || n === "workspacev2") {
                root.scheduleDynamicSync(true);
            } else if (n === "activewindow" || n === "fullscreen") {
                root.scheduleDynamicSync(false);
            }
        }
        function onOverviewChanged() {
            refreshDebounce.restart();
        }
    }

    Component.onCompleted: refresh(true)

    Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Escape) {
            if (root.isDragging) {
                root.cancelDrag();
            } else {
                root.shellState.closePopovers();
            }
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            if (root.selectedIdx >= 0 && root.selectedIdx < root.workspaces.length) {
                root.activateWorkspace(root.workspaces[root.selectedIdx].id);
            }
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_Left) {
            root.moveSelection(-1);
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_Right) {
            root.moveSelection(1);
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_Up) {
            root.moveSelection(-grid.columns);
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_Down) {
            root.moveSelection(grid.columns);
            event.accepted = true;
            return;
        }
        if (event.key >= Qt.Key_1 && event.key <= Qt.Key_9) {
            root.activateWorkspace(event.key - Qt.Key_0);
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_0) {
            root.activateWorkspace(10);
            event.accepted = true;
            return;
        }
    }

    // Header Row
    RowLayout {
        id: headerRow
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        implicitHeight: 30
        spacing: 10

        Rectangle {
            Layout.preferredWidth: 30
            Layout.preferredHeight: 30
            radius: 8
            clip: true
            color: Theme.surfaceRaised
            border.width: 1
            border.color: Theme.borderSubtle

            SvgIcon {
                anchors.centerIn: parent
                sourceName: "layers"
                iconSize: 15
                color: Theme.textSub
            }
        }

        Text {
            text: "Workspaces"
            color: Theme.text
            font.family: Theme.fontSans
            font.pixelSize: 15
            font.weight: Font.Bold
            elide: Text.ElideRight
            Layout.minimumWidth: 0
        }

        Rectangle {
            Layout.preferredHeight: 22
            Layout.preferredWidth: countText.implicitWidth + 16
            radius: 11
            clip: true
            color: Theme.surfaceRaised
            border.width: 1
            border.color: Theme.borderSubtle

            Text {
                id: countText
                anchors.centerIn: parent
                text: root.totalWindows + (root.totalWindows === 1 ? " window" : " windows")
                color: Theme.textSub
                font.family: Theme.fontMono
                font.pixelSize: 11
                font.weight: Font.Medium
            }
        }

        Item { Layout.fillWidth: true }

        RowLayout {
            spacing: 8
            clip: true

            Repeater {
                model: root.keyHints

                delegate: RowLayout {
                    required property var modelData
                    spacing: 4

                    Rectangle {
                        Layout.preferredHeight: 20
                        Layout.preferredWidth: hintKey.implicitWidth + 10
                        radius: 5
                        clip: true
                        color: Theme.surfaceRaised
                        border.width: 1
                        border.color: Theme.borderSubtle

                        Text {
                            id: hintKey
                            anchors.centerIn: parent
                            text: modelData.key
                            color: Theme.textSub
                            font.family: Theme.fontMono
                            font.pixelSize: 10
                            font.weight: Font.Medium
                        }
                    }

                    Text {
                        text: modelData.label
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                    }
                }
            }
        }
    }

    // Empty State (when no workspaces have active windows)
    Rectangle {
        id: emptyState
        visible: root.workspaces.length === 0
        anchors.top: headerRow.bottom
        anchors.topMargin: 12
        anchors.left: parent.left
        anchors.right: parent.right
        implicitHeight: 120
        radius: 16
        clip: true
        color: Theme.surfaceRaised
        border.width: 1
        border.color: Theme.borderSubtle

        ColumnLayout {
            anchors.centerIn: parent
            spacing: 8

            SvgIcon {
                Layout.alignment: Qt.AlignHCenter
                sourceName: "layers"
                iconSize: 22
                color: Theme.textMuted
            }

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: "No active windows"
                color: Theme.textSub
                font.family: Theme.fontSans
                font.pixelSize: 13
                font.weight: Font.Medium
            }
        }
    }

    // Dynamic Active Workspace Grid
    GridLayout {
        id: grid
        visible: root.workspaces.length > 0
        anchors.top: headerRow.bottom
        anchors.topMargin: 12
        anchors.left: parent.left
        anchors.right: parent.right
        columns: root.gridCols
        columnSpacing: 10
        rowSpacing: 10

        Repeater {
            id: wsRepeater
            model: root.workspaces

            delegate: Rectangle {
                id: wsCard
                required property var modelData
                required property int index

                readonly property bool isSelected: root.selectedIdx === index
                readonly property bool isFocused: Boolean(modelData.isFocused)
                readonly property var winList: modelData.windows || []
                readonly property bool hasWindows: winList.length > 0
                readonly property bool isDropTarget: root.isDragging
                    && root.dropTargetWsId === modelData.id
                    && root.dragFromWsId !== modelData.id

                Layout.fillWidth: true
                Layout.preferredHeight: 184
                radius: 16
                clip: true

                color: {
                    if (isDropTarget) {
                        return Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.20);
                    }
                    if (isFocused) {
                        return wsMouse.containsMouse
                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.18)
                            : Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14);
                    }
                    if (wsMouse.containsMouse || isSelected) return Theme.cardHover;
                    return Theme.cardBg;
                }
                border.width: isDropTarget ? 2 : (isFocused ? 1.5 : 1)
                border.color: {
                    if (isDropTarget || isFocused) return Theme.accent;
                    if (isSelected || wsMouse.containsMouse) {
                        return Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45);
                    }
                    return Theme.borderSubtle;
                }

                scale: isDropTarget ? 1.02 : (wsMouse.pressed ? 0.96 : 1.0)

                Behavior on color {
                    ColorAnimation { duration: 150; easing.type: Easing.OutCubic }
                }
                Behavior on border.color {
                    ColorAnimation { duration: 150; easing.type: Easing.OutCubic }
                }
                Behavior on border.width {
                    NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                }
                Behavior on scale {
                    NumberAnimation {
                        duration: 180
                        easing.type: Easing.OutBack
                        easing.overshoot: Theme.springOvershoot
                    }
                }

                MouseArea {
                    id: wsMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.ArrowCursor
                    onEntered: if (!root.isDragging) root.selectedIdx = wsCard.index
                    onClicked: if (!root.isDragging) root.activateWorkspace(wsCard.modelData.id)
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 6

                    // Mini Desktop Geometry Preview (concentric: 16 - 8 = 8)
                    Rectangle {
                        id: previewArea
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: 8
                        clip: true
                        color: Theme.surfaceBg
                        border.width: wsCard.isDropTarget ? 1 : 0
                        border.color: wsCard.isDropTarget
                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45)
                            : "transparent"

                        Behavior on border.color {
                            ColorAnimation { duration: 150; easing.type: Easing.OutCubic }
                        }

                        // Miniature Window Tiles
                        Repeater {
                            model: wsCard.winList

                            delegate: AdaptiveClipRect {
                                id: winTile
                                required property var modelData

                                readonly property bool isSingle: wsCard.winList.length === 1
                                readonly property real pad: isSingle ? 0 : 3
                                readonly property real areaW: Math.max(1, previewArea.width - pad * 2)
                                readonly property real areaH: Math.max(1, previewArea.height - pad * 2)
                                readonly property bool isBeingDragged: root.isDragging && root.dragAddr === modelData.address

                                x: isSingle ? 0 : pad + modelData.relX * areaW
                                y: isSingle ? 0 : pad + modelData.relY * areaH
                                width: isSingle
                                    ? previewArea.width
                                    : Math.max(22, Math.min(areaW - (x - pad), modelData.relW * areaW))
                                height: isSingle
                                    ? previewArea.height
                                    : Math.max(18, Math.min(areaH - (y - pad), modelData.relH * areaH))
                                radius: isSingle ? 8 : 5
                                clip: true
                                opacity: isBeingDragged ? 0.35 : 1.0

                                color: {
                                    if (winMouse.containsMouse) return Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.20);
                                    if (modelData.focused) return Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.15);
                                    return Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.09);
                                }
                                border.width: isSingle && !winMouse.containsMouse ? 0 : 1
                                border.color: {
                                    if (modelData.focused && !isSingle) return Theme.accent;
                                    if (winMouse.containsMouse) return Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45);
                                    return Theme.borderSubtle;
                                }
                                scale: winMouse.pressed && !root.isDragging ? 0.94 : 1.0

                                Behavior on opacity {
                                    NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                                }
                                Behavior on color {
                                    ColorAnimation { duration: 140; easing.type: Easing.OutCubic }
                                }
                                Behavior on border.color {
                                    ColorAnimation { duration: 140; easing.type: Easing.OutCubic }
                                }
                                Behavior on scale {
                                    NumberAnimation {
                                        duration: 160
                                        easing.type: Easing.OutBack
                                        easing.overshoot: Theme.springOvershoot
                                    }
                                }

                                // Live window thumbnail via Wayland ScreencopyView (gated + auto-rearm on screencopy failure)
                                ScreencopyView {
                                    id: liveThumb
                                    anchors.fill: parent
                                    anchors.margins: 1
                                    property bool rearming: false
                                    property int retryCount: 0
                                    readonly property var resolvedSource: winTile.modelData.wayland
                                        || CompositorService.resolveCaptureSource({
                                            kind: "window",
                                            address: winTile.modelData.address,
                                            windowClass: winTile.modelData.appClass,
                                            title: winTile.modelData.title
                                        })
                                    captureSource: (root.captureReady && !rearming && resolvedSource) ? resolvedSource : null
                                    live: root.captureReady && !rearming && !Theme.reduceMotion
                                    visible: captureSource !== null && hasContent

                                    function pulseRearm() {
                                        if (!root.captureReady || !resolvedSource || hasContent) return;
                                        rearming = true;
                                        Qt.callLater(function() { liveThumb.rearming = false; });
                                    }

                                    onHasContentChanged: {
                                        if (hasContent) {
                                            retryCount = 0;
                                            rearmTimer.stop();
                                        } else if (root.captureReady && resolvedSource && retryCount < 3) {
                                            rearmTimer.restart();
                                        }
                                    }

                                    onCaptureSourceChanged: {
                                        if (captureSource !== null && !hasContent && retryCount < 3) {
                                            rearmTimer.restart();
                                        }
                                    }

                                    Connections {
                                        target: root
                                        function onCaptureEpochChanged() {
                                            if (root.captureReady && !liveThumb.hasContent) {
                                                liveThumb.retryCount = 0;
                                                liveThumb.pulseRearm();
                                            }
                                        }
                                    }

                                    Timer {
                                        id: rearmTimer
                                        interval: 300
                                        repeat: false
                                        onTriggered: {
                                            if (!root.captureReady || liveThumb.hasContent || !liveThumb.resolvedSource) return;
                                            if (liveThumb.retryCount >= 3) return;
                                            liveThumb.retryCount += 1;
                                            liveThumb.pulseRearm();
                                        }
                                    }
                                }

                                // Subtle hover scrim over live thumbnail
                                Rectangle {
                                    anchors.fill: parent
                                    visible: liveThumb.visible
                                    color: Qt.rgba(Theme.pillBg.r, Theme.pillBg.g, Theme.pillBg.b, winMouse.containsMouse ? 0.24 : 0.08)

                                    Behavior on color {
                                        ColorAnimation { duration: 140; easing.type: Easing.OutCubic }
                                    }
                                }

                                MouseArea {
                                    id: winMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                                    cursorShape: root.isDragging ? Qt.ClosedHandCursor : Qt.ArrowCursor

                                    property real pressX: 0
                                    property real pressY: 0
                                    property bool leftDown: false

                                    onEntered: if (!root.isDragging) root.selectedIdx = wsCard.index
                                    onPressed: function(mouse) {
                                        if (mouse.button === Qt.LeftButton) {
                                            pressX = mouse.x;
                                            pressY = mouse.y;
                                            leftDown = true;
                                        }
                                    }
                                    onPositionChanged: function(mouse) {
                                        if (!leftDown || !CompositorService.caps.overviewMoveWindow) return;
                                        if (!root.isDragging) {
                                            const dx = mouse.x - pressX;
                                            const dy = mouse.y - pressY;
                                            if (dx * dx + dy * dy >= 36) {
                                                root.isDragging = true;
                                                root.dragAddr = winTile.modelData.address || "";
                                                root.dragTitle = winTile.modelData.title || "";
                                                root.dragAppClass = winTile.modelData.appClass || winTile.modelData.title || "Window";
                                                root.dragFromWsId = wsCard.modelData.id;
                                            }
                                        }
                                        if (root.isDragging) {
                                            const pt = winMouse.mapToItem(root, mouse.x, mouse.y);
                                            root.dragX = pt.x;
                                            root.dragY = pt.y;
                                            root.updateDropTarget(pt.x, pt.y);
                                        }
                                    }
                                    onReleased: function(mouse) {
                                        const wasDragging = root.isDragging;
                                        leftDown = false;
                                        if (wasDragging) {
                                            root.finishDrag();
                                            return;
                                        }
                                        if (mouse.button === Qt.MiddleButton) {
                                            CompositorService.closeWindow(winTile.modelData.address);
                                            root.scheduleDynamicSync(true);
                                        } else if (mouse.button === Qt.LeftButton && containsMouse) {
                                            root.activateWindow(winTile.modelData.address);
                                        }
                                    }
                                    onCanceled: {
                                        leftDown = false;
                                        if (root.isDragging) root.cancelDrag();
                                    }
                                }

                                // Bottom compact app label pill (only when multi-window, hovered, or no live preview)
                                Rectangle {
                                    readonly property bool shouldShow: winTile.width >= 38 && winTile.height >= 24
                                        && (!winTile.isSingle || winMouse.containsMouse || !liveThumb.visible)
                                    opacity: shouldShow ? 1.0 : 0.0
                                    visible: opacity > 0.01
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    anchors.margins: 4
                                    height: 16
                                    radius: 4
                                    clip: true
                                    color: liveThumb.visible
                                        ? Qt.rgba(Theme.pillBg.r, Theme.pillBg.g, Theme.pillBg.b, 0.78)
                                        : "transparent"

                                    Behavior on opacity {
                                        NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                                    }

                                    Text {
                                        anchors.fill: parent
                                        anchors.leftMargin: 5
                                        anchors.rightMargin: 5
                                        verticalAlignment: Text.AlignVCenter
                                        text: winTile.modelData.appClass || winTile.modelData.title
                                        color: Theme.text
                                        font.family: Theme.fontSans
                                        font.pixelSize: 9
                                        font.weight: winTile.modelData.focused ? Font.DemiBold : Font.Normal
                                        elide: Text.ElideRight
                                    }
                                }

                                // Hover Close Button (top-right, animated opacity & scale)
                                Rectangle {
                                    id: closeBtn
                                    readonly property bool shouldShow: !root.isDragging
                                        && (winMouse.containsMouse || closeMouse.containsMouse)
                                        && winTile.width >= 36 && winTile.height >= 24
                                    anchors.top: parent.top
                                    anchors.right: parent.right
                                    anchors.margins: 4
                                    width: 16
                                    height: 16
                                    radius: 8
                                    clip: true
                                    opacity: shouldShow ? 1.0 : 0.0
                                    visible: opacity > 0.01
                                    color: closeMouse.containsMouse
                                        ? Theme.danger
                                        : Qt.rgba(Theme.pillBg.r, Theme.pillBg.g, Theme.pillBg.b, 0.80)
                                    scale: closeMouse.pressed ? 0.88 : (shouldShow ? 1.0 : 0.82)

                                    Behavior on opacity {
                                        NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                                    }
                                    Behavior on color {
                                        ColorAnimation { duration: 120; easing.type: Easing.OutCubic }
                                    }
                                    Behavior on scale {
                                        NumberAnimation {
                                            duration: 160
                                            easing.type: Easing.OutBack
                                            easing.overshoot: Theme.springOvershoot
                                        }
                                    }

                                    SvgIcon {
                                        anchors.centerIn: parent
                                        sourceName: "close"
                                        iconSize: 8
                                        color: Theme.text
                                    }

                                    MouseArea {
                                        id: closeMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.ArrowCursor
                                        onClicked: {
                                            CompositorService.closeWindow(winTile.modelData.address);
                                            root.scheduleDynamicSync(true);
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Card Footer
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Rectangle {
                            Layout.preferredWidth: 20
                            Layout.preferredHeight: 18
                            radius: 5
                            clip: true
                            color: (wsCard.isFocused || wsCard.isDropTarget)
                                ? Theme.accent
                                : Theme.surfaceRaised

                            Behavior on color {
                                ColorAnimation { duration: 160; easing.type: Easing.OutCubic }
                            }

                            Text {
                                anchors.centerIn: parent
                                text: wsCard.modelData.id
                                color: (wsCard.isFocused || wsCard.isDropTarget)
                                    ? Theme.accentFg
                                    : Theme.text
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                                font.weight: Font.Bold

                                Behavior on color {
                                    ColorAnimation { duration: 160; easing.type: Easing.OutCubic }
                                }
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: root.primaryAppLabel(wsCard.winList)
                            color: (wsCard.isFocused || wsCard.isDropTarget) ? Theme.text : Theme.textSub
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            font.weight: wsCard.isFocused ? Font.DemiBold : Font.Normal
                            elide: Text.ElideRight

                            Behavior on color {
                                ColorAnimation { duration: 160; easing.type: Easing.OutCubic }
                            }
                        }

                        Rectangle {
                            visible: wsCard.winList.length > 1
                            Layout.preferredHeight: 16
                            Layout.preferredWidth: winCountTxt.implicitWidth + 8
                            radius: 5
                            clip: true
                            color: Theme.surfaceRaised
                            border.width: 1
                            border.color: Theme.borderSubtle

                            Text {
                                id: winCountTxt
                                anchors.centerIn: parent
                                text: "+" + (wsCard.winList.length - 1)
                                color: Theme.textSub
                                font.family: Theme.fontMono
                                font.pixelSize: 9
                                font.weight: Font.Medium
                            }
                        }

                        Rectangle {
                            visible: root.multiMonitor && wsCard.modelData.monitorName !== ""
                            Layout.preferredHeight: 16
                            Layout.preferredWidth: Math.min(54, monTxt.implicitWidth + 8)
                            radius: 5
                            clip: true
                            color: Theme.surfaceRaised
                            border.width: 1
                            border.color: Theme.borderSubtle

                            Text {
                                id: monTxt
                                anchors.centerIn: parent
                                width: parent.width - 6
                                horizontalAlignment: Text.AlignHCenter
                                text: wsCard.modelData.monitorName
                                color: Theme.textMuted
                                font.family: Theme.fontMono
                                font.pixelSize: 9
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }
        }

        // Transient "+ Workspace N" drop card (only visible while dragging a window)
        Rectangle {
            id: newWsDropCard
            opacity: root.showNewWsDrop ? 1.0 : 0.0
            visible: opacity > 0.01
            readonly property bool isTarget: root.isDragging && root.dropTargetWsId === root.nextEmptyWsId
            Behavior on opacity {
                NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
            }

            Layout.fillWidth: true
            Layout.preferredHeight: 184
            radius: 16
            clip: true
            color: isTarget
                ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.20)
                : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.04)
            border.width: isTarget ? 2 : 1
            border.color: isTarget ? Theme.accent : Theme.borderSubtle
            scale: isTarget ? 1.02 : 1.0

            Behavior on color {
                ColorAnimation { duration: 150; easing.type: Easing.OutCubic }
            }
            Behavior on border.color {
                ColorAnimation { duration: 150; easing.type: Easing.OutCubic }
            }
            Behavior on scale {
                NumberAnimation {
                    duration: 180
                    easing.type: Easing.OutBack
                    easing.overshoot: Theme.springOvershoot
                }
            }

            ColumnLayout {
                anchors.centerIn: parent
                spacing: 6

                Rectangle {
                    Layout.alignment: Qt.AlignHCenter
                    width: 30
                    height: 30
                    radius: 8
                    clip: true
                    color: newWsDropCard.isTarget ? Theme.accent : Theme.surfaceRaised

                    Behavior on color {
                        ColorAnimation { duration: 150; easing.type: Easing.OutCubic }
                    }

                    SvgIcon {
                        anchors.centerIn: parent
                        sourceName: "plus"
                        iconSize: 16
                        color: newWsDropCard.isTarget ? Theme.accentFg : Theme.textSub
                    }
                }

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: "Workspace " + root.nextEmptyWsId
                    color: newWsDropCard.isTarget ? Theme.text : Theme.textSub
                    font.family: Theme.fontSans
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                }

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: "Drop to move"
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: 10
                }
            }
        }
    }

    // Floating Drag Ghost Pill
    Rectangle {
        id: dragGhost
        z: 100
        visible: opacity > 0.01
        width: Math.min(220, ghostRow.implicitWidth + 20)
        height: 30
        radius: 10
        clip: true
        x: Math.max(0, Math.min(root.width - width, root.dragX - width / 2))
        y: Math.max(0, Math.min(root.height - height, root.dragY - height / 2))
        color: Theme.surfaceRaised
        border.width: 1.5
        border.color: Theme.accent
        opacity: root.isDragging ? 0.96 : 0.0

        Behavior on opacity {
            NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
        }

        RowLayout {
            id: ghostRow
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            spacing: 6

            Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: root.dragAppClass
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: 11
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }

            Rectangle {
                visible: root.dropTargetWsId > 0 && root.dropTargetWsId !== root.dragFromWsId
                Layout.preferredHeight: 18
                Layout.preferredWidth: ghostWsTxt.implicitWidth + 10
                radius: 5
                clip: true
                color: Theme.accent

                Text {
                    id: ghostWsTxt
                    anchors.centerIn: parent
                    text: "WS " + root.dropTargetWsId
                    color: Theme.accentFg
                    font.family: Theme.fontMono
                    font.pixelSize: 10
                    font.weight: Font.Bold
                }
            }
        }
    }
}
