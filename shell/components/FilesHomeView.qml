import QtQuick
import QtQuick.Layouts
import ".."
import "common"
import "../services"

Item {
    id: homeRoot

    required property bool active
    property var storageVolumes: []
    property bool addDrawerOpen: false
    property string addError: ""

    signal navigateRequested(string path)
    signal openInNewTabRequested(string path)

    readonly property var mostVisited: {
        const _v = FileService.folderVisits;
        const _p = FileService.resolvedPlaces;
        return FileService.getMostVisitedFolders(3);
    }

    readonly property var pinnedFolders: {
        const _p = FileService.resolvedPlaces;
        const raw = FileService.effectiveQuickActionFolders();
        const out = [];
        for (let i = 0; i < raw.length; ++i) {
            out.push(FileService.folderMetaFor(raw[i]));
        }
        return out;
    }

    readonly property var addableSuggestions: {
        const _q = FileService.quickActionFolders;
        const _p = FileService.resolvedPlaces;
        const candidates = [{ label: "Home (~)", icon: "home", path: FileService.homeDir }];
        const places = FileService.resolvedPlaces || [];
        for (let i = 0; i < places.length; ++i) {
            const p = places[i];
            if (p.path && p.path !== FileService.homeDir && p.path !== FileService.trashDir) {
                candidates.push({ label: p.label, icon: p.icon || "folder", path: p.path });
            }
        }
        const out = [];
        for (let i = 0; i < candidates.length; ++i) {
            if (!FileService.isQuickAction(candidates[i].path)) out.push(candidates[i]);
        }
        return out;
    }

    function shortPath(p) {
        if (!p) return "";
        if (p === FileService.homeDir) return "~";
        if (p.startsWith(FileService.homeDir + "/")) return "~/" + p.slice(FileService.homeDir.length + 1);
        return p;
    }

    function refreshStorage() {
        FileService.getStorageVolumes((vols) => {
            storageVolumes = vols || [];
        });
    }

    function submitCustomPin() {
        const raw = (customPathInput.text || "").trim();
        if (!raw) {
            addError = "Enter a folder path (e.g. ~/Projects)";
            return;
        }
        let expanded = raw;
        if (expanded === "~") expanded = FileService.homeDir;
        else if (expanded.startsWith("~/")) expanded = FileService.homeDir + expanded.slice(1);
        if (expanded.length > 1 && expanded.endsWith("/")) expanded = expanded.slice(0, -1);

        if (FileService.effectiveQuickActionFolders().length >= 6) {
            addError = "Maximum 6 pinned folders reached";
            return;
        }
        if (FileService.isQuickAction(expanded)) {
            addError = "Folder is already pinned";
            return;
        }
        FileService.addQuickAction(expanded);
        customPathInput.text = "";
        addError = "";
        if (FileService.effectiveQuickActionFolders().length >= 6) addDrawerOpen = false;
    }

    onActiveChanged: {
        if (active) {
            refreshStorage();
        } else {
            addDrawerOpen = false;
            addError = "";
        }
    }

    Connections {
        target: FileService
        function onDrivesChanged() {
            if (homeRoot.active) homeRoot.refreshStorage();
        }
    }

    opacity: active ? 1.0 : 0.0
    visible: opacity > 0.01
    Behavior on opacity { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }

    Flickable {
        id: homeFlick
        anchors.fill: parent
        contentWidth: width
        contentHeight: mainCol.implicitHeight + 20
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        ColumnLayout {
            id: mainCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 16
            anchors.rightMargin: 16
            anchors.topMargin: 12
            spacing: 10

            // =================================================================
            // 1A. QUICK ACTIONS — MOST VISITED (3 items, PresetCard style)
            // =================================================================
            Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: "Most visited"
                font.family: Theme.fontSans
                font.pixelSize: 11
                font.weight: Font.DemiBold
                color: Theme.textMuted
                elide: Text.ElideRight
            }

            GridLayout {
                Layout.fillWidth: true
                columns: homeRoot.width >= 520 ? 3 : 2
                columnSpacing: 10
                rowSpacing: 8

                Repeater {
                    model: homeRoot.mostVisited
                    delegate: Rectangle {
                        id: visitCard
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: 68
                        radius: 11
                        clip: true
                        color: visitMouse.containsMouse ? Theme.cardHover : Theme.cardBg
                        border.width: 1
                        border.color: visitMouse.containsMouse
                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45)
                            : Theme.borderSubtle
                        scale: visitMouse.pressed ? 0.97 : 1.0
                        Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        Behavior on border.color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 11
                            anchors.rightMargin: 11
                            anchors.topMargin: 8
                            anchors.bottomMargin: 8
                            spacing: 3

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 7

                                SvgIcon {
                                    sourceName: visitCard.modelData.icon || "folder"
                                    iconSize: 15
                                    color: visitMouse.containsMouse ? Theme.accent : Theme.textSub
                                    Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                }

                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: visitCard.modelData.label
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }

                                Text {
                                    visible: visitCard.modelData.count > 0
                                    text: visitCard.modelData.count + "×"
                                    color: Theme.textMuted
                                    font.family: Theme.fontMono
                                    font.pixelSize: 10
                                }
                            }

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: homeRoot.shortPath(visitCard.modelData.path)
                                color: Theme.textSub
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                                elide: Text.ElideMiddle
                            }
                        }

                        MouseArea {
                            id: visitMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                            onClicked: (mouse) => {
                                if (mouse.button === Qt.MiddleButton) homeRoot.openInNewTabRequested(visitCard.modelData.path);
                                else homeRoot.navigateRequested(visitCard.modelData.path);
                            }
                        }
                    }
                }
            }

            // =================================================================
            // 1B. QUICK ACTIONS — PINNED FOLDERS (3-6 user-chosen, PresetCard style)
            // =================================================================
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 2
                spacing: 8

                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: "Pinned folders"
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    color: Theme.textMuted
                    elide: Text.ElideRight
                }

                Text {
                    text: homeRoot.pinnedFolders.length + " / 6"
                    color: Theme.textMuted
                    font.family: Theme.fontMono
                    font.pixelSize: 11
                }

                PillButton {
                    visible: homeRoot.pinnedFolders.length < 6 || homeRoot.addDrawerOpen
                    text: homeRoot.addDrawerOpen ? "Done" : "Add"
                    iconName: homeRoot.addDrawerOpen ? "check" : "folder-plus"
                    subtle: !homeRoot.addDrawerOpen
                    fixedHeight: 26
                    radius: 8
                    horizontalPadding: 10
                    fontSize: 11
                    iconSize: 12
                    onClicked: {
                        homeRoot.addDrawerOpen = !homeRoot.addDrawerOpen;
                        homeRoot.addError = "";
                    }
                }
            }

            // Inline Add Pinned Folder Drawer (Zero Dead Animations)
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: homeRoot.addDrawerOpen ? addDrawerBox.implicitHeight : 0
                opacity: homeRoot.addDrawerOpen ? 1.0 : 0.0
                visible: Layout.preferredHeight > 1 || opacity > 0.01
                clip: true
                Behavior on Layout.preferredHeight { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }

                Rectangle {
                    id: addDrawerBox
                    anchors.left: parent.left
                    anchors.right: parent.right
                    implicitHeight: addDrawerCol.implicitHeight + 20
                    radius: 12
                    color: Theme.cardBg
                    border.width: 1
                    border.color: Theme.borderSubtle
                    clip: true

                    ColumnLayout {
                        id: addDrawerCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 10
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Rectangle {
                                Layout.fillWidth: true
                                height: 32
                                radius: 8
                                clip: true
                                color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, customPathInput.activeFocus ? 0.10 : 0.05)
                                border.width: 1
                                border.color: homeRoot.addError !== ""
                                    ? Theme.danger
                                    : (customPathInput.activeFocus ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45) : Theme.borderSubtle)
                                Behavior on border.color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }

                                AnimatedTextInput {
                                    id: customPathInput
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    textColor: Theme.text
                                    font.family: Theme.fontMono
                                    font.pixelSize: 12
                                    verticalAlignment: TextInput.AlignVCenter
                                    clip: true
                                    onAccepted: homeRoot.submitCustomPin()
                                    onTextChanged: if (homeRoot.addError !== "") homeRoot.addError = ""

                                    Text {
                                        anchors.fill: parent
                                        verticalAlignment: Text.AlignVCenter
                                        text: "Path to pin (e.g. ~/Projects)"
                                        color: Theme.textMuted
                                        font: customPathInput.font
                                        visible: customPathInput.text.length === 0
                                        elide: Text.ElideRight
                                    }
                                }
                            }

                            PillButton {
                                text: "Pin"
                                active: true
                                fixedHeight: 32
                                radius: 8
                                horizontalPadding: 14
                                onClicked: homeRoot.submitCustomPin()
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            visible: homeRoot.addError !== ""
                            text: homeRoot.addError
                            color: Theme.dangerText
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }

                        Flow {
                            Layout.fillWidth: true
                            spacing: 6
                            visible: homeRoot.addableSuggestions.length > 0

                            Repeater {
                                model: homeRoot.addableSuggestions
                                delegate: PillButton {
                                    required property var modelData
                                    text: modelData.label
                                    iconName: modelData.icon || "folder"
                                    fixedHeight: 28
                                    radius: 8
                                    horizontalPadding: 10
                                    fontSize: 11
                                    iconSize: 12
                                    onClicked: {
                                        if (FileService.addQuickAction(modelData.path)) {
                                            homeRoot.addError = "";
                                            if (FileService.effectiveQuickActionFolders().length >= 6) {
                                                homeRoot.addDrawerOpen = false;
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            GridLayout {
                Layout.fillWidth: true
                columns: homeRoot.width >= 520 ? 3 : 2
                columnSpacing: 10
                rowSpacing: 8

                Repeater {
                    model: homeRoot.pinnedFolders
                    delegate: Rectangle {
                        id: pinCard
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: 68
                        radius: 11
                        clip: true
                        color: pinMouse.containsMouse || unpinMouse.containsMouse ? Theme.cardHover : Theme.cardBg
                        border.width: 1
                        border.color: pinMouse.containsMouse || unpinMouse.containsMouse
                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45)
                            : Theme.borderSubtle
                        scale: pinMouse.pressed ? 0.97 : 1.0
                        Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        Behavior on border.color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                        MouseArea {
                            id: pinMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                            onClicked: (mouse) => {
                                if (mouse.button === Qt.MiddleButton) homeRoot.openInNewTabRequested(pinCard.modelData.path);
                                else homeRoot.navigateRequested(pinCard.modelData.path);
                            }
                        }

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 11
                            anchors.rightMargin: 11
                            anchors.topMargin: 8
                            anchors.bottomMargin: 8
                            spacing: 3

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 7

                                SvgIcon {
                                    sourceName: pinCard.modelData.icon || "folder"
                                    iconSize: 15
                                    color: pinMouse.containsMouse ? Theme.accent : Theme.textSub
                                    Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                }

                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: pinCard.modelData.label
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }

                                Rectangle {
                                    width: 20; height: 20; radius: 6
                                    color: unpinMouse.containsMouse ? Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.16) : "transparent"
                                    opacity: (pinMouse.containsMouse || unpinMouse.containsMouse || homeRoot.addDrawerOpen) ? 1.0 : 0.0
                                    visible: opacity > 0.01
                                    scale: unpinMouse.pressed ? 0.90 : 1.0
                                    Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                    Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                    Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                                    SvgIcon {
                                        anchors.centerIn: parent
                                        sourceName: "close"
                                        iconSize: 11
                                        color: unpinMouse.containsMouse ? Theme.dangerText : Theme.textMuted
                                    }

                                    MouseArea {
                                        id: unpinMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: FileService.removeQuickAction(pinCard.modelData.path)
                                    }
                                }
                            }

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: homeRoot.shortPath(pinCard.modelData.path)
                                color: Theme.textSub
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                                elide: Text.ElideMiddle
                            }
                        }
                    }
                }
            }

            // =================================================================
            // 2. STORAGE (SettingGroup + SettingRow style from Settings Home)
            // =================================================================
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 2
                spacing: 8

                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: "Storage"
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    color: Theme.textMuted
                    elide: Text.ElideRight
                }

                Text {
                    text: homeRoot.storageVolumes.length + (homeRoot.storageVolumes.length === 1 ? " volume" : " volumes")
                    color: Theme.textMuted
                    font.family: Theme.fontMono
                    font.pixelSize: 11
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: storageCol.implicitHeight
                radius: 12
                color: Theme.cardBg
                border.width: 1
                border.color: Theme.borderSubtle
                clip: true

                ColumnLayout {
                    id: storageCol
                    width: parent.width
                    spacing: 0

                    Repeater {
                        model: homeRoot.storageVolumes
                        delegate: Rectangle {
                            id: volRow
                            required property var modelData
                            required property int index
                            readonly property color barColor: modelData.pcent >= 95
                                ? Theme.danger
                                : (modelData.pcent >= 90 ? Theme.warn : Theme.accent)

                            Layout.fillWidth: true
                            implicitHeight: 66
                            color: volMouse.containsMouse ? Theme.cardHover : "transparent"
                            clip: true
                            Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }

                            // Internal hairline divider (matching SettingRow)
                            Rectangle {
                                visible: volRow.index > 0
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                height: 1
                                color: Theme.borderSubtle
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 14
                                spacing: 12

                                // 32x32 icon well (matching SettingRow)
                                Rectangle {
                                    width: 32; height: 32; radius: 8
                                    color: Theme.surfaceRaised
                                    border.width: 1
                                    border.color: Theme.borderSubtle
                                    SvgIcon {
                                        anchors.centerIn: parent
                                        sourceName: volRow.modelData.icon || "hard-drive"
                                        iconSize: 16
                                        color: volMouse.containsMouse ? Theme.accent : Theme.textSub
                                        Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                    }
                                }

                                // Label + capacity details
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    spacing: 2

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        Text {
                                            text: volRow.modelData.label
                                            color: Theme.text
                                            font.family: Theme.fontSans
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            text: (volRow.modelData.fstype || "fs") + " • " + volRow.modelData.mountpoint
                                            color: Theme.textMuted
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
                                            elide: Text.ElideMiddle
                                        }
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: FileService.formatSize(volRow.modelData.used) + " / " + FileService.formatSize(volRow.modelData.size) + " • " + FileService.formatSize(volRow.modelData.avail) + " free"
                                        color: Theme.textSub
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                        elide: Text.ElideRight
                                    }
                                }

                                // Right-aligned sleek progress bar + % (matching CtrlSlider in Settings Home)
                                RowLayout {
                                    spacing: 10

                                    Rectangle {
                                        id: barTrack
                                        Layout.preferredWidth: homeRoot.width >= 560 ? 150 : 90
                                        height: 6
                                        radius: 3
                                        color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.12)
                                        clip: true

                                        Rectangle {
                                            height: parent.height
                                            width: Math.max(4, Math.round(barTrack.width * (volRow.modelData.pcent / 100.0)))
                                            radius: 3
                                            color: volRow.barColor
                                            Behavior on width { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                                            Behavior on color { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                        }
                                    }

                                    Text {
                                        Layout.preferredWidth: 34
                                        horizontalAlignment: Text.AlignRight
                                        text: volRow.modelData.pcent + "%"
                                        color: volRow.modelData.pcent >= 95
                                            ? Theme.dangerText
                                            : (volRow.modelData.pcent >= 90 ? Theme.warn : Theme.textSub)
                                        font.family: Theme.fontMono
                                        font.pixelSize: 12
                                    }
                                }
                            }

                            MouseArea {
                                id: volMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                                onClicked: (mouse) => {
                                    if (mouse.button === Qt.MiddleButton) homeRoot.openInNewTabRequested(volRow.modelData.mountpoint);
                                    else homeRoot.navigateRequested(volRow.modelData.mountpoint);
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
