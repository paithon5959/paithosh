import QtQuick
import QtQuick.Layouts
import Quickshell
import ".."
import "../services"
import "common"
import "ui" as UI

Item {
    id: root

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
            ? 96
            : Math.min(340, filteredEntries.length * 56 + Math.max(0, filteredEntries.length - 1) * 6);
        const macroBarH = hasMacroSelection ? 50 : 0;
        return 42 + 10 + 30 + 10 + listH + macroBarH;
    }

    Behavior on implicitHeight {
        NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
    }

    function refreshList() {
        filteredEntries = ClipboardService.search(query, selectedFilter);
        if (sel >= filteredEntries.length) sel = Math.max(0, filteredEntries.length - 1);
    }

    function resetAndFocus() {
        query = "";
        searchBox.text = "";
        selectedFilter = "All";
        sel = 0;
        macroSelectedIds = [];
        ClipboardService.refresh();
        refreshList();
        focusTimer.restart();
    }

    function macroOrderOf(id) {
        const idx = macroSelectedIds.indexOf(id);
        return idx === -1 ? 0 : (idx + 1);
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
        const item = filteredEntries[sel];
        ClipboardService.copyEntry(item.id);
        shellState.closePopovers();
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
        onTriggered: searchBox.forceActiveFocus()
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        // Search & Clear All row
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 42
            spacing: 8

            Rectangle {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.preferredHeight: 42
                radius: 14
                color: Theme.cardBg
                border.color: searchBox.activeFocus ? Qt.rgba(1, 1, 1, 0.32) : Theme.borderSubtle
                border.width: 1
                clip: true

                Behavior on border.color {
                    ColorAnimation { duration: Theme.smoothMs }
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    spacing: 8

                    SvgIcon {
                        sourceName: "search"
                        iconSize: 16
                        color: Theme.textSub
                    }

                    AnimatedTextInput {
                        id: searchBox
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        textColor: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: 13

                        Text {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            text: "Search clipboard history..."
                            color: Theme.textMuted
                            font: searchBox.font
                            visible: searchBox.text.length === 0
                        }
                        onTextChanged: {
                            root.query = text;
                            root.sel = 0;
                            root.refreshList();
                        }
                        Keys.onUpPressed: root.moveSel(-1)
                        Keys.onDownPressed: root.moveSel(1)
                        Keys.onReturnPressed: root.activateSelected()
                        Keys.onEnterPressed: root.activateSelected()
                        Keys.onEscapePressed: {
                            if (root.hasMacroSelection) root.macroSelectedIds = [];
                            else root.shellState.closePopovers();
                        }
                        Keys.onPressed: event => {
                            if (event.key === Qt.Key_P && (event.modifiers & Qt.ControlModifier)) {
                                if (root.sel >= 0 && root.sel < root.filteredEntries.length) {
                                    ClipboardService.togglePin(root.filteredEntries[root.sel].id);
                                }
                                event.accepted = true;
                            }
                        }
                    }

                    Text {
                        visible: root.filteredEntries.length > 0
                        text: root.filteredEntries.length + " items"
                        color: Theme.textMuted
                        font.family: Theme.fontMono
                        font.pixelSize: 11
                    }
                }
            }

            // Clear All button
            Rectangle {
                id: clearBtn
                Layout.preferredWidth: 76
                Layout.preferredHeight: 42
                radius: 14
                clip: true
                color: clearMouse.containsMouse ? Theme.cardHover : Theme.cardBg
                border.color: clearMouse.containsMouse ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.28) : Theme.borderSubtle
                border.width: 1
                scale: clearMouse.pressed ? 0.93 : 1.0

                Behavior on color { ColorAnimation { duration: Theme.smoothMs } }
                Behavior on border.color { ColorAnimation { duration: Theme.smoothMs } }
                Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack } }

                Text {
                    anchors.centerIn: parent
                    text: "Clear"
                    color: clearMouse.containsMouse ? Theme.text : Theme.textSub
                    font.family: Theme.fontSans
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    Behavior on color { ColorAnimation { duration: Theme.smoothMs } }
                }

                MouseArea {
                    id: clearMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: ClipboardService.clearAll()
                }
            }
        }

        // Filter tabs
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 30
            spacing: 6

            Repeater {
                model: root.filterTabs
                delegate: Rectangle {
                    required property string modelData
                    readonly property bool active: root.selectedFilter === modelData

                    Layout.preferredHeight: 28
                    Layout.preferredWidth: tabLabel.implicitWidth + 24
                    radius: 14
                    clip: true
                    color: active ? Theme.accent : (tabMouse.containsMouse ? Theme.cardHover : Theme.cardBg)
                    border.color: active ? Theme.accent : Theme.borderSubtle
                    border.width: 1
                    scale: tabMouse.pressed ? 0.93 : 1.0

                    Behavior on color { ColorAnimation { duration: Theme.smoothMs } }
                    Behavior on border.color { ColorAnimation { duration: Theme.smoothMs } }
                    Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack } }

                    Text {
                        id: tabLabel
                        anchors.centerIn: parent
                        text: modelData
                        color: active ? Theme.accentFg : Theme.textSub
                        font.family: Theme.fontSans
                        font.pixelSize: 12
                        font.weight: active ? Font.DemiBold : Font.Medium
                        Behavior on color { ColorAnimation { duration: Theme.smoothMs } }
                    }

                    MouseArea {
                        id: tabMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.selectedFilter = modelData;
                            root.sel = 0;
                            root.refreshList();
                        }
                    }
                }
            }

            Item { Layout.fillWidth: true }

            Text {
                text: ClipboardService.macroEnabled ? "Enter copy • Ctrl+Click multi • Ctrl+P pin" : "Enter copy • Ctrl+P pin"
                color: Theme.textMuted
                font.family: Theme.fontMono
                font.pixelSize: 10
            }
        }

        // Clipboard entries list
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true

            ListView {
                id: listView
                anchors.fill: parent
                spacing: 6
                clip: true
                model: root.filteredEntries
                boundsBehavior: Flickable.StopAtBounds

                delegate: Item {
                    id: rowWrapper
                    required property var modelData
                    required property int index

                    property bool removing: false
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

                    Component.onCompleted: loadThumb()
                    onModelDataChanged: loadThumb()

                    width: listView.width
                    height: removing ? 0 : 56
                    opacity: removing ? 0 : 1
                    scale: removing ? 0.92 : (rowMouse.pressed ? 0.97 : 1.0)
                    clip: true

                    Behavior on height { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack } }

                    Timer {
                        id: removeTimer
                        interval: 185
                        onTriggered: ClipboardService.deleteEntry(rowWrapper.modelData.rawLine, rowWrapper.modelData.id)
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: 14
                        clip: true
                        color: rowWrapper.macroPicked
                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
                            : (rowWrapper.selected
                                ? Theme.cardHover
                                : (rowMouse.containsMouse ? Theme.cardHover : Theme.cardBg))
                        border.color: rowWrapper.macroPicked
                            ? Theme.accent
                            : (rowWrapper.selected
                                ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.30)
                                : (rowWrapper.pinned ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.22) : Theme.borderSubtle))
                        border.width: rowWrapper.macroPicked ? 1.5 : 1

                        Behavior on color { ColorAnimation { duration: Theme.smoothMs } }
                        Behavior on border.color { ColorAnimation { duration: Theme.smoothMs } }

                        MouseArea {
                            id: rowMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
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
                            anchors.leftMargin: 12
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

                                Behavior on Layout.preferredWidth { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack } }

                                Text {
                                    anchors.centerIn: parent
                                    text: rowWrapper.macroOrder > 0 ? String(rowWrapper.macroOrder) : ""
                                    color: Theme.accentFg
                                    font.family: Theme.fontMono
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                }
                            }

                            // Media thumbnail (image / video first frame) or kind badge / color swatch
                            Rectangle {
                                Layout.preferredWidth: rowWrapper.isMedia ? 64 : 36
                                Layout.preferredHeight: rowWrapper.isMedia ? 40 : 24
                                radius: rowWrapper.isMedia ? 9 : 8
                                clip: true
                                color: rowWrapper.modelData.kind === "color"
                                    ? rowWrapper.modelData.preview.trim()
                                    : (rowWrapper.isMedia ? Theme.surfaceRaised : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.08))
                                border.color: Theme.borderSubtle
                                border.width: 1

                                Text {
                                    visible: rowWrapper.modelData.kind !== "color" && (!rowWrapper.isMedia || thumbImg.status !== Image.Ready)
                                    anchors.centerIn: parent
                                    text: {
                                        const k = rowWrapper.modelData.kind;
                                        if (k === "image") return "IMG";
                                        if (k === "video") return "VID";
                                        if (k === "url") return "URL";
                                        if (k === "code") return "CODE";
                                        return "TXT";
                                    }
                                    color: Theme.textSub
                                    font.family: Theme.fontMono
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                }

                                Image {
                                    id: thumbImg
                                    visible: rowWrapper.isMedia && rowWrapper.thumbUrl !== ""
                                    anchors.fill: parent
                                    source: rowWrapper.isMedia ? rowWrapper.thumbUrl : ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    smooth: true
                                    sourceSize.width: 128
                                    sourceSize.height: 80
                                    opacity: status === Image.Ready ? 1 : 0

                                    Behavior on opacity {
                                        NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                                    }
                                }

                                // Subtle play indicator on video thumbnails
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

                            // Preview text (strictly contained)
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
                                    font.pixelSize: 12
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

                            // Pin button
                            Rectangle {
                                Layout.preferredWidth: 28
                                Layout.preferredHeight: 28
                                radius: 9
                                clip: true
                                color: rowWrapper.pinned
                                    ? Theme.accent
                                    : (pinMouse.containsMouse ? Theme.cardHover : Qt.rgba(1, 1, 1, 0.05))
                                scale: pinMouse.pressed ? 0.90 : 1.0

                                Behavior on color { ColorAnimation { duration: Theme.smoothMs } }
                                Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack } }

                                SvgIcon {
                                    anchors.centerIn: parent
                                    sourceName: "bolt"
                                    iconSize: 13
                                    color: rowWrapper.pinned ? Theme.accentFg : Theme.textSub
                                }

                                MouseArea {
                                    id: pinMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: ClipboardService.togglePin(rowWrapper.modelData.id)
                                }
                            }

                            // Delete button
                            Rectangle {
                                Layout.preferredWidth: 28
                                Layout.preferredHeight: 28
                                radius: 9
                                clip: true
                                color: delMouse.containsMouse
                                    ? Theme.cardHover
                                    : Qt.rgba(1, 1, 1, 0.05)
                                scale: delMouse.pressed ? 0.90 : 1.0

                                Behavior on color { ColorAnimation { duration: Theme.smoothMs } }
                                Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack } }

                                SvgIcon {
                                    anchors.centerIn: parent
                                    sourceName: "close"
                                    iconSize: 13
                                    color: delMouse.containsMouse ? Theme.text : Theme.textSub
                                }

                                MouseArea {
                                    id: delMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        rowWrapper.removing = true;
                                        removeTimer.start();
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Empty state
            Text {
                visible: root.filteredEntries.length === 0
                anchors.centerIn: parent
                text: root.query !== "" ? "No matching clipboard items" : "Clipboard history is empty"
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: 13
            }
        }

        // Animated Macro Multi-Paste action bar (appears when 1+ entries are Ctrl+Clicked)
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: root.hasMacroSelection ? 40 : 0
            visible: Layout.preferredHeight > 0.5
            opacity: root.hasMacroSelection ? 1.0 : 0.0
            clip: true

            Behavior on Layout.preferredHeight { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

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
}
