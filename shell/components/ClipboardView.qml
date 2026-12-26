import QtQuick
import QtQuick.Layouts
import Quickshell
import ".."
import "../services"
import "common"
import "ui" as UI

Item {
    id: root
    clip: true

    required property var shellState

    property string selectedFilter: "All"
    property string query: ""
    property var filteredEntries: []
    property int sel: 0
    property var macroSelectedIds: []
    readonly property bool hasMacroSelection: ClipboardService.macroEnabled && macroSelectedIds.length > 0

    readonly property var filterTabs: ["All", "Pinned", "Text", "Links", "Media"]

    implicitWidth: 580
    implicitHeight: {
        const listH = filteredEntries.length === 0
            ? 124
            : Math.min(296, filteredEntries.length * 56 + Math.max(0, filteredEntries.length - 1) * 6);
        const macroBarH = hasMacroSelection ? 50 : 0;
        return 40 + 10 + 30 + 10 + listH + macroBarH;
    }

    Behavior on implicitHeight {
        enabled: !Theme.reduceMotion
        NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
    }

    function refreshList() {
        filteredEntries = ClipboardService.search(query, selectedFilter);
        if (sel >= filteredEntries.length) sel = Math.max(0, filteredEntries.length - 1);
    }

    function resetAndFocus() {
        query = "";
        searchField.clear();
        selectedFilter = "All";
        sel = 0;
        macroSelectedIds = [];
        ClipboardService.refresh();
        refreshList();
        focusTimer.restart();
    }

    function toggleMacroSelection(id) {
        if (!ClipboardService.macroEnabled || !id) return;
        const next = macroSelectedIds.slice();
        const idx = next.indexOf(id);
        if (idx !== -1) next.splice(idx, 1);
        else next.push(id);
        macroSelectedIds = next;
    }

    function armMacroSelection() {
        if (!hasMacroSelection) return;
        const ids = macroSelectedIds.slice();
        macroSelectedIds = [];
        ClipboardService.armMacroFromIds(ids);
        shellState.closePopovers();
    }

    function moveSel(delta) {
        const n = filteredEntries.length;
        if (n === 0) return;
        sel = Math.max(0, Math.min(n - 1, sel + delta));
        listView.positionViewAtIndex(sel, ListView.Contain);
    }

    function activateSelected() {
        if (hasMacroSelection) {
            armMacroSelection();
            return;
        }
        if (sel < 0 || sel >= filteredEntries.length) return;
        ClipboardService.copyEntry(filteredEntries[sel].id);
        shellState.closePopovers();
    }

    function kindIcon(kind) {
        if (kind === "image") return "image";
        if (kind === "video") return "video";
        if (kind === "url") return "link";
        if (kind === "code") return "code";
        return "document";
    }

    Connections {
        target: ClipboardService
        function onEntriesChanged() {
            root.refreshList();
        }
        function onMacroEnabledChanged() {
            if (!ClipboardService.macroEnabled) root.macroSelectedIds = [];
        }
    }

    Timer {
        id: focusTimer
        interval: 40
        onTriggered: searchField.forceFocus()
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        // Search & Clear All row
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 40
            spacing: 8

            UI.InputField {
                id: searchField
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                iconName: "search"
                placeholder: "Search clipboard history..."
                surface: "card"
                fieldHeight: 40
                radius: 14
                fontSize: 13
                clearable: true

                onLiveTextChanged: {
                    root.query = liveText;
                    root.sel = 0;
                    root.refreshList();
                }
                onAccepted: root.activateSelected()
                onEscapePressed: {
                    if (clearConfirmModal.open) clearConfirmModal.open = false;
                    else if (root.hasMacroSelection) root.macroSelectedIds = [];
                    else root.shellState.closePopovers();
                }

                Keys.onUpPressed: root.moveSel(-1)
                Keys.onDownPressed: root.moveSel(1)
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_P && (event.modifiers & Qt.ControlModifier)) {
                        if (root.sel >= 0 && root.sel < root.filteredEntries.length) {
                            ClipboardService.togglePin(root.filteredEntries[root.sel].id);
                        }
                        event.accepted = true;
                    }
                }
            }

            UI.Button {
                text: "Clear"
                iconName: "trash"
                iconSize: 13
                variant: "danger"
                fixedHeight: 40
                radius: 14
                horizontalPadding: 12
                enabled: ClipboardService.entries.length > 0
                onClicked: clearConfirmModal.open = true
            }
        }

        // Filter tabs & keyboard hints
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 30
            spacing: 4

            Repeater {
                model: root.filterTabs
                delegate: UI.Button {
                    required property string modelData
                    text: modelData
                    variant: "subtle"
                    active: root.selectedFilter === modelData
                    fixedHeight: 28
                    radius: 10
                    horizontalPadding: 10
                    fontSize: 12
                    onClicked: {
                        root.selectedFilter = modelData;
                        root.sel = 0;
                        root.refreshList();
                    }
                }
            }

            Item { Layout.fillWidth: true }

            Text {
                Layout.minimumWidth: 0
                Layout.maximumWidth: 260
                text: (root.filteredEntries.length > 0 ? (root.filteredEntries.length + " • ") : "")
                    + (ClipboardService.macroEnabled ? "Enter copy • Ctrl+Click multi • Ctrl+P pin" : "Enter copy • Ctrl+P pin")
                color: Theme.textMuted
                font.family: Theme.fontMono
                font.pixelSize: 10
                elide: Text.ElideRight
            }
        }

        // Clipboard entries list & empty state
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true

            ListView {
                id: listView
                anchors.fill: parent
                spacing: 6
                clip: true
                reuseItems: true
                model: root.filteredEntries
                boundsBehavior: Flickable.StopAtBounds

                delegate: Item {
                    id: rowWrapper
                    required property var modelData
                    required property int index

                    property bool removing: false
                    property string _pendingRemoveRaw: ""
                    property string _pendingRemoveId: ""
                    property string thumbUrl: ""
                    readonly property bool selected: index === root.sel
                    readonly property bool pinned: ClipboardService.isPinned(modelData.id)
                    readonly property bool isMedia: modelData.kind === "image" || modelData.kind === "video"
                    readonly property int macroOrder: ClipboardService.macroEnabled ? (root.macroSelectedIds.indexOf(modelData.id) + 1) : 0
                    readonly property bool macroPicked: macroOrder > 0

                    function loadThumb() {
                        thumbUrl = "";
                        if (!isMedia || !modelData) return;
                        const targetId = modelData.id;
                        ClipboardService.requestThumbnail(modelData, function(url) {
                            if (rowWrapper && rowWrapper.modelData && rowWrapper.modelData.id === targetId) {
                                rowWrapper.thumbUrl = url;
                            }
                        });
                    }

                    function flushPendingRemove() {
                        if (removeTimer.running && _pendingRemoveId !== "") {
                            removeTimer.stop();
                            const raw = _pendingRemoveRaw;
                            const id = _pendingRemoveId;
                            _pendingRemoveRaw = "";
                            _pendingRemoveId = "";
                            removing = false;
                            ClipboardService.deleteEntry(raw, id);
                        }
                    }

                    Component.onCompleted: loadThumb()
                    Component.onDestruction: flushPendingRemove()
                    onModelDataChanged: {
                        flushPendingRemove();
                        removing = false;
                        loadThumb();
                    }
                    ListView.onPooled: {
                        flushPendingRemove();
                        removing = false;
                    }
                    ListView.onReused: {
                        flushPendingRemove();
                        removing = false;
                    }

                    width: listView.width
                    height: removing ? 0 : 56
                    opacity: removing ? 0 : 1
                    scale: removing ? 0.94 : (rowMouse.pressed ? Theme.pressScaleCard : 1.0)
                    clip: true

                    Behavior on height {
                        enabled: !Theme.reduceMotion
                        NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                    }
                    Behavior on opacity {
                        enabled: !Theme.reduceMotion
                        NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
                    }
                    Behavior on scale {
                        enabled: !Theme.reduceMotion
                        NumberAnimation {
                            duration: 180
                            easing.type: Easing.OutBack
                            easing.overshoot: Theme.springOvershoot
                        }
                    }

                    Timer {
                        id: removeTimer
                        interval: Theme.reduceMotion ? 10 : 185
                        onTriggered: {
                            const raw = rowWrapper._pendingRemoveRaw;
                            const id = rowWrapper._pendingRemoveId;
                            rowWrapper._pendingRemoveRaw = "";
                            rowWrapper._pendingRemoveId = "";
                            if (id !== "") ClipboardService.deleteEntry(raw, id);
                        }
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: 14
                        clip: true
                        color: rowWrapper.macroPicked
                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
                            : ((rowWrapper.selected || rowMouse.containsMouse) ? Theme.cardHover : Theme.cardBg)
                        border.color: rowWrapper.macroPicked
                            ? Theme.accent
                            : ((rowWrapper.selected || rowMouse.containsMouse)
                                ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42)
                                : (rowWrapper.pinned ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.22) : Theme.borderSubtle))
                        border.width: rowWrapper.macroPicked ? 1.5 : 1

                        Behavior on color {
                            enabled: !Theme.reduceMotion
                            ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic }
                        }
                        Behavior on border.color {
                            enabled: !Theme.reduceMotion
                            ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic }
                        }

                        MouseArea {
                            id: rowMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.ArrowCursor
                            onEntered: root.sel = rowWrapper.index
                            onClicked: mouse => {
                                if (ClipboardService.macroEnabled && (mouse.modifiers & Qt.ControlModifier)) {
                                    root.toggleMacroSelection(rowWrapper.modelData.id);
                                    return;
                                }
                                ClipboardService.copyEntry(rowWrapper.modelData.id);
                                root.shellState.closePopovers();
                            }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 11
                            anchors.rightMargin: 10
                            spacing: 10

                            // Ordered multi-select badge (visible only when picked via Ctrl+Click)
                            Rectangle {
                                visible: width > 0.5
                                Layout.preferredWidth: rowWrapper.macroPicked ? 22 : 0
                                Layout.preferredHeight: 22
                                radius: 7
                                clip: true
                                color: Theme.accent
                                opacity: rowWrapper.macroPicked ? 1.0 : 0.0
                                scale: rowWrapper.macroPicked ? 1.0 : 0.7

                                Behavior on Layout.preferredWidth {
                                    enabled: !Theme.reduceMotion
                                    NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                                }
                                Behavior on opacity {
                                    enabled: !Theme.reduceMotion
                                    NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                                }
                                Behavior on scale {
                                    enabled: !Theme.reduceMotion
                                    NumberAnimation {
                                        duration: 180
                                        easing.type: Easing.OutBack
                                        easing.overshoot: Theme.springOvershoot
                                    }
                                }

                                Text {
                                    anchors.centerIn: parent
                                    text: rowWrapper.macroOrder > 0 ? String(rowWrapper.macroOrder) : ""
                                    color: Theme.accentFg
                                    font.family: Theme.fontMono
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                }
                            }

                            // Media thumbnail, color swatch, or monochrome kind icon well
                            Rectangle {
                                Layout.preferredWidth: rowWrapper.isMedia ? 60 : 34
                                Layout.preferredHeight: rowWrapper.isMedia ? 38 : 34
                                radius: 10
                                clip: true
                                color: {
                                    if (rowWrapper.modelData.kind !== "color") return Theme.surfaceRaised;
                                    const trimmed = String(rowWrapper.modelData.preview || "").trim();
                                    return /^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/.test(trimmed)
                                        ? trimmed
                                        : Theme.surfaceRaised;
                                }
                                border.color: Theme.borderSubtle
                                border.width: 1

                                SvgIcon {
                                    visible: rowWrapper.modelData.kind !== "color" && (!rowWrapper.isMedia || thumbImg.status !== Image.Ready)
                                    anchors.centerIn: parent
                                    sourceName: root.kindIcon(rowWrapper.modelData.kind)
                                    iconSize: 15
                                    color: rowWrapper.pinned ? Theme.accent : Theme.textSub
                                }

                                Image {
                                    id: thumbImg
                                    visible: rowWrapper.isMedia && rowWrapper.thumbUrl !== ""
                                    anchors.fill: parent
                                    source: rowWrapper.isMedia ? rowWrapper.thumbUrl : ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    smooth: true
                                    sourceSize.width: 120
                                    sourceSize.height: 76
                                    opacity: status === Image.Ready ? 1 : 0

                                    Behavior on opacity {
                                        enabled: !Theme.reduceMotion
                                        NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                                    }
                                }

                                Rectangle {
                                    visible: rowWrapper.modelData.kind === "video" && thumbImg.status === Image.Ready
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    anchors.margins: 3
                                    width: 16
                                    height: 16
                                    radius: 5
                                    color: Theme.pillBg
                                    opacity: 0.88
                                    border.color: Theme.borderSubtle
                                    border.width: 1

                                    SvgIcon {
                                        anchors.centerIn: parent
                                        sourceName: "play"
                                        iconSize: 8
                                        color: Theme.text
                                    }
                                }
                            }

                            // Preview text & metadata (strictly contained)
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: 2

                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: rowWrapper.modelData.displayTitle
                                        ? rowWrapper.modelData.displayTitle
                                        : rowWrapper.modelData.preview.replace(/\s+/g, " ").trim()
                                    color: Theme.text
                                    font.family: rowWrapper.modelData.kind === "code" ? Theme.fontMono : Theme.fontSans
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
                                }

                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: (rowWrapper.pinned ? "Pinned • " : "")
                                        + "#" + rowWrapper.modelData.id
                                        + (rowWrapper.modelData.displayLocation ? (" • " + rowWrapper.modelData.displayLocation) : "")
                                    color: Theme.textMuted
                                    font.family: Theme.fontMono
                                    font.pixelSize: 10
                                    elide: Text.ElideMiddle
                                }
                            }

                            // Pin & Delete actions
                            UI.Button {
                                iconName: "star"
                                iconSize: 13
                                variant: "subtle"
                                active: rowWrapper.pinned
                                fixedWidth: 28
                                fixedHeight: 28
                                radius: 9
                                onClicked: ClipboardService.togglePin(rowWrapper.modelData.id)
                            }

                            UI.Button {
                                iconName: "close"
                                iconSize: 12
                                variant: "subtle"
                                fixedWidth: 28
                                fixedHeight: 28
                                radius: 9
                                onClicked: {
                                    if (rowWrapper.removing || !rowWrapper.modelData) return;
                                    rowWrapper._pendingRemoveRaw = rowWrapper.modelData.rawLine;
                                    rowWrapper._pendingRemoveId = rowWrapper.modelData.id;
                                    rowWrapper.removing = true;
                                    removeTimer.restart();
                                }
                            }
                        }
                    }
                }
            }

            // Empty state
            ColumnLayout {
                anchors.centerIn: parent
                spacing: 6
                opacity: root.filteredEntries.length === 0 ? 1.0 : 0.0
                visible: opacity > 0.01

                Behavior on opacity {
                    enabled: !Theme.reduceMotion
                    NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
                }

                Rectangle {
                    Layout.alignment: Qt.AlignHCenter
                    width: 36
                    height: 36
                    radius: 10
                    color: Theme.surfaceRaised
                    border.color: Theme.borderSubtle
                    border.width: 1

                    SvgIcon {
                        anchors.centerIn: parent
                        sourceName: root.query !== "" ? "search" : "clipboard"
                        iconSize: 16
                        color: Theme.textSub
                    }
                }

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: root.query !== "" ? "No matching clipboard items" : "Clipboard history is empty"
                    color: Theme.textSub
                    font.family: Theme.fontSans
                    font.pixelSize: 13
                    font.weight: Font.Medium
                }

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: root.query !== ""
                        ? "Try a different search term or filter"
                        : "Copy text, links, or images to see them here"
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                }
            }
        }

        // Animated Macro Multi-Paste action bar (appears when 1+ entries are Ctrl+Clicked)
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: root.hasMacroSelection ? 40 : 0
            visible: Layout.preferredHeight > 0.5
            opacity: root.hasMacroSelection ? 1.0 : 0.0
            clip: true

            Behavior on Layout.preferredHeight {
                enabled: !Theme.reduceMotion
                NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
            }
            Behavior on opacity {
                enabled: !Theme.reduceMotion
                NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
            }

            Rectangle {
                anchors.fill: parent
                radius: 14
                clip: true
                color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.10)
                border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.38)
                border.width: 1

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 6
                    spacing: 8

                    SvgIcon {
                        sourceName: "layers"
                        iconSize: 15
                        color: Theme.accent
                    }

                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: root.macroSelectedIds.length + (root.macroSelectedIds.length === 1 ? " item selected" : " items selected") + " • Ctrl+V to paste all"
                        color: Theme.text
                        font.family: Theme.fontMono
                        font.pixelSize: 11
                        elide: Text.ElideRight
                    }

                    UI.Button {
                        text: "Clear"
                        variant: "subtle"
                        fixedHeight: 28
                        radius: 10
                        onClicked: root.macroSelectedIds = []
                    }

                    UI.Button {
                        text: "Multi-Paste (" + root.macroSelectedIds.length + ")"
                        variant: "primary"
                        fixedHeight: 28
                        radius: 10
                        onClicked: root.armMacroSelection()
                    }
                }
            }
        }
    }

    UI.Modal {
        id: clearConfirmModal
        z: 200
        cardWidth: 360
        title: "Clear clipboard history?"
        subtitle: "This permanently removes all clipboard entries, including pinned items."
        cancelText: "Cancel"
        confirmText: "Clear All"
        confirmDanger: true
        onClosed: {
            clearConfirmModal.open = false;
            searchField.forceFocus();
        }
        onConfirmed: {
            clearConfirmModal.open = false;
            ClipboardService.clearAll();
            searchField.forceFocus();
        }
    }
}
