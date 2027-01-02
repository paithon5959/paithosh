import QtQuick
import QtQuick.Layouts
import qs
import qs.components
import qs.components.common
import qs.components.ui as UI

FocusScope {
    id: root

    required property var shellState
    required property var api
    required property var moduleService
    required property string moduleDir

    implicitWidth: 820
    implicitHeight: 560

    property string searchQuery: ""
    property bool nameModalOpen: false
    property string nameModalMode: "record" // "record" | "rename"
    property string nameModalTargetId: ""
    property string nameModalError: ""
    property bool grantModalOpen: false

    readonly property string phase: moduleService ? moduleService.phase : "idle"
    readonly property bool isBusy: phase !== "idle"
    readonly property bool permissionDenied: moduleService ? moduleService.permissionDenied : false
    readonly property var profiles: moduleService ? moduleService.profiles : []
    readonly property var selectedProfile: moduleService ? moduleService.selectedProfile : null
    readonly property var selectedSteps: moduleService ? moduleService.selectedSteps : []
    readonly property string stopKey: moduleService ? moduleService.stopKey : "F12"
    readonly property bool bindingStopKey: moduleService ? moduleService.bindingStopKey : false

    readonly property var filteredProfiles: {
        const q = String(searchQuery || "").trim().toLowerCase();
        if (!q) return profiles;
        const out = [];
        for (let i = 0; i < profiles.length; i++) {
            const p = profiles[i];
            if (String(p.name || "").toLowerCase().indexOf(q) !== -1) {
                out.push(p);
            }
        }
        return out;
    }

    function openRecordModal() {
        if (!moduleService || isBusy) return;
        nameModalMode = "record";
        nameModalTargetId = "";
        nameModalError = "";
        profileNameInput.text = "Profile " + (profiles.length + 1);
        nameModalOpen = true;
    }

    function openRenameModal() {
        if (!selectedProfile) return;
        nameModalMode = "rename";
        nameModalTargetId = selectedProfile.id;
        nameModalError = "";
        profileNameInput.text = selectedProfile.name;
        nameModalOpen = true;
    }

    function submitNameModal() {
        const val = String(profileNameInput.text || "").trim();
        if (!val) {
            nameModalError = "Profile name cannot be empty";
            nameModal.shake();
            return;
        }
        nameModalOpen = false;
        if (!moduleService) return;
        if (nameModalMode === "rename") {
            moduleService.renameProfile(nameModalTargetId, val);
        } else {
            moduleService.startRecording(val, "");
        }
    }

    Connections {
        target: root.moduleService
        function onGrantFinished(ok, err) {
            if (ok) {
                root.grantModalOpen = false;
                grantPasswordInput.clear();
            } else {
                grantModal.shake();
            }
        }
    }

    Keys.onEscapePressed: function(event) {
        if (nameModalOpen) {
            nameModalOpen = false;
            event.accepted = true;
        } else if (grantModalOpen) {
            grantModalOpen = false;
            event.accepted = true;
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.surfaceBg
        clip: true

        RowLayout {
            anchors.fill: parent
            spacing: 0

            // Left Sidebar
            UI.Sidebar {
                id: sidebar
                compact: true

                header: ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    // Canonical Paithosh App Header
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        Rectangle {
                            width: 34
                            height: 34
                            radius: 17
                            color: Theme.accent

                            SvgIcon {
                                anchors.centerIn: parent
                                sourceName: "circle-dot"
                                iconSize: 17
                                color: Theme.accentFg
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 1

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: "Macro"
                                font.family: Theme.fontSans
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                color: Theme.text
                                elide: Text.ElideRight
                            }

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: root.profiles.length + (root.profiles.length === 1 ? " profile" : " profiles") + " • " + root.stopKey + " stop"
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                                color: Theme.textSub
                                elide: Text.ElideRight
                            }
                        }
                    }

                    UI.Button {
                        Layout.fillWidth: true
                        fillWidth: true
                        variant: root.isBusy ? "danger" : "primary"
                        active: root.isBusy
                        iconName: root.isBusy ? "square-rounded" : "circle-dot"
                        text: root.isBusy ? ("Stop (" + root.stopKey + ")") : "Record New"
                        onClicked: {
                            if (!root.moduleService) return;
                            if (root.isBusy) {
                                root.moduleService.stopActive();
                            } else if (root.permissionDenied) {
                                root.grantModalOpen = true;
                            } else {
                                root.openRecordModal();
                            }
                        }
                    }

                    UI.InputField {
                        Layout.fillWidth: true
                        iconName: "search"
                        placeholder: "Filter profiles..."
                        surface: "card"
                        text: root.searchQuery
                        onTextChanged: root.searchQuery = text
                    }
                }

                body: Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true

                    ListView {
                        id: profileList
                        anchors.fill: parent
                        spacing: 4
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        model: root.filteredProfiles

                        delegate: Rectangle {
                            id: profRow
                            required property var modelData
                            readonly property bool isSelected: root.moduleService && root.moduleService.selectedProfileId === modelData.id
                            readonly property bool isRunning: root.isBusy && root.moduleService && root.moduleService.activeProfileId === modelData.id

                            width: profileList.width
                            height: 48
                            radius: Theme.radiusControl
                            clip: true
                            color: isSelected
                                ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
                                : (rowMouse.containsMouse ? Theme.cardHover : "transparent")
                            border.width: isSelected ? 1 : 0
                            border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.36)
                            scale: rowMouse.pressed ? 0.97 : 1.0

                            Behavior on color { ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                            Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                            // Left active indicator pill
                            Rectangle {
                                anchors.left: parent.left
                                anchors.leftMargin: 3
                                anchors.verticalCenter: parent.verticalCenter
                                width: 3
                                height: profRow.isSelected ? 18 : 0
                                radius: 2
                                color: Theme.accent
                                opacity: profRow.isSelected ? 1 : 0
                                Behavior on height { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                                Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            }

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 10
                                anchors.topMargin: 6
                                anchors.bottomMargin: 6
                                spacing: 2

                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: String(profRow.modelData.name || "Untitled")
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    font.weight: profRow.isSelected ? Font.DemiBold : Font.Medium
                                    color: Theme.text
                                    elide: Text.ElideRight
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: (root.moduleService ? root.moduleService.formatDuration(profRow.modelData.durationMs) : "0 ms")
                                            + " • " + (profRow.modelData.stepCount || 0) + " actions"
                                        font.family: Theme.fontMono
                                        font.pixelSize: 10
                                        color: profRow.isRunning ? Theme.accent : Theme.textMuted
                                        elide: Text.ElideRight
                                    }
                                }
                            }

                            MouseArea {
                                id: rowMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.ArrowCursor
                                onClicked: {
                                    if (root.moduleService) root.moduleService.selectProfile(profRow.modelData.id);
                                }
                            }
                        }
                    }

                    Text {
                        anchors.centerIn: parent
                        width: parent.width - 16
                        visible: root.filteredProfiles.length === 0
                        text: root.profiles.length === 0 ? "No saved profiles yet" : "No matching profiles"
                        horizontalAlignment: Text.AlignHCenter
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        color: Theme.textMuted
                        wrapMode: Text.WordWrap
                    }
                }

                footer: ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    // Global Stop Key Bind row (always accessible)
                    Rectangle {
                        Layout.fillWidth: true
                        height: 36
                        radius: Theme.radiusControl
                        color: root.bindingStopKey
                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
                            : Theme.cardBg
                        border.width: 1
                        border.color: root.bindingStopKey ? Theme.accent : Theme.borderSubtle
                        clip: true

                        Behavior on color { ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                        Behavior on border.color { ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 6
                            spacing: 6

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: root.bindingStopKey ? "Press any key..." : "Stop key"
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                                color: root.bindingStopKey ? Theme.accent : Theme.textSub
                                elide: Text.ElideRight
                            }

                            Rectangle {
                                visible: !root.bindingStopKey
                                implicitWidth: Math.max(30, stopBadgeTxt.implicitWidth + 10)
                                height: 22
                                radius: 5
                                color: Theme.surfaceRaised
                                border.width: 1
                                border.color: Theme.borderSubtle

                                Text {
                                    id: stopBadgeTxt
                                    anchors.centerIn: parent
                                    text: root.stopKey
                                    font.family: Theme.fontMono
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                    color: Theme.text
                                }
                            }

                            UI.Button {
                                fixedHeight: 24
                                fontSize: 11
                                variant: root.bindingStopKey ? "primary" : "secondary"
                                text: root.bindingStopKey ? "Cancel" : "Bind"
                                enabled: !root.isBusy && !root.permissionDenied
                                onClicked: {
                                    if (root.moduleService) root.moduleService.startBindStopKey();
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        SvgIcon {
                            sourceName: root.permissionDenied ? "alert-triangle" : "shield"
                            iconSize: 14
                            color: root.permissionDenied ? Theme.warn : Theme.textMuted
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: root.permissionDenied ? "Input access required" : "Input capture ready"
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            color: root.permissionDenied ? Theme.warn : Theme.textSub
                            elide: Text.ElideRight
                        }
                    }

                    UI.Button {
                        Layout.fillWidth: true
                        fillWidth: true
                        visible: root.permissionDenied
                        variant: "secondary"
                        iconName: "lock"
                        text: "Grant Access"
                        onClicked: root.grantModalOpen = true
                    }
                }
            }

            // Right Workspace
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true

                Flickable {
                    id: mainFlick
                    anchors.fill: parent
                    anchors.leftMargin: 20
                    anchors.rightMargin: 16
                    anchors.topMargin: 14
                    anchors.bottomMargin: 14
                    contentWidth: width
                    contentHeight: workspaceCol.implicitHeight + 24
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true

                    ColumnLayout {
                        id: workspaceCol
                        width: parent.width
                        spacing: Theme.sectionSpacing

                        // Live Active Session Banner (animated reveal, zero instant snap)
                        Rectangle {
                            id: activeBanner
                            readonly property bool active: root.isBusy
                            Layout.fillWidth: true
                            Layout.preferredHeight: active ? bannerInner.implicitHeight + 24 : 0
                            opacity: active ? 1.0 : 0.0
                            visible: opacity > 0.01
                            radius: Theme.radiusCard
                            clip: true
                            color: root.phase === "recording"
                                ? Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.12)
                                : (root.phase === "countdown"
                                    ? Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.12)
                                    : Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.12))
                            border.width: 1
                            border.color: root.phase === "recording"
                                ? Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.42)
                                : (root.phase === "countdown"
                                    ? Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.42)
                                    : Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42))

                            Behavior on Layout.preferredHeight { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                            ColumnLayout {
                                id: bannerInner
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 12
                                spacing: 8

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10

                                    SvgIcon {
                                        sourceName: root.phase === "recording" ? "circle-dot" : (root.phase === "countdown" ? "clock" : "play")
                                        iconSize: 16
                                        color: root.phase === "recording" ? Theme.dangerText : (root.phase === "countdown" ? Theme.warn : Theme.accent)
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        spacing: 2

                                        Text {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            text: {
                                                if (!root.moduleService) return "";
                                                if (root.phase === "countdown") {
                                                    return (root.moduleService.pendingAction === "record" ? "Recording starts in " : "Playback starts in ")
                                                        + root.moduleService.countdownRemaining + "s — switch to target window";
                                                }
                                                if (root.phase === "recording") {
                                                    return "Recording \"" + root.moduleService.activeProfileName + "\"";
                                                }
                                                return "Playing \"" + root.moduleService.activeProfileName + "\"";
                                            }
                                            font.family: Theme.fontSans
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                            color: Theme.text
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            text: {
                                                if (!root.moduleService) return "";
                                                if (root.phase === "recording") {
                                                    return root.moduleService.formatDuration(root.moduleService.elapsedMs)
                                                        + " • " + root.moduleService.liveKeyCount + " keys"
                                                        + " • " + root.moduleService.liveMouseClickCount + " clicks"
                                                        + " • Press " + root.stopKey + " to finish";
                                                }
                                                if (root.phase === "playing") {
                                                    const lp = root.moduleService.totalLoops === 0
                                                        ? ("Loop " + root.moduleService.currentLoop + " (infinite)")
                                                        : ("Loop " + root.moduleService.currentLoop + "/" + root.moduleService.totalLoops);
                                                    return lp + " • " + root.moduleService.playbackSpeed.toFixed(2) + "x • Press " + root.stopKey + " to stop";
                                                }
                                                return "Press " + root.stopKey + " anytime to cancel";
                                            }
                                            font.family: Theme.fontMono
                                            font.pixelSize: 11
                                            color: Theme.textSub
                                            elide: Text.ElideRight
                                        }
                                    }

                                    UI.Button {
                                        variant: "danger"
                                        iconName: "square-rounded"
                                        text: "Stop"
                                        onClicked: if (root.moduleService) root.moduleService.stopActive()
                                    }
                                }

                                UI.ProgressBar {
                                    Layout.fillWidth: true
                                    visible: root.phase === "playing"
                                    value: root.moduleService ? root.moduleService.playProgress : 0
                                    indeterminate: root.moduleService ? (root.moduleService.totalLoops === 0) : false
                                    tone: "accent"
                                    showPercent: root.moduleService ? (root.moduleService.totalLoops !== 0) : false
                                }
                            }
                        }

                        // Empty State (when no profile selected)
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 240
                            visible: !root.selectedProfile
                            radius: Theme.radiusCard
                            color: Theme.cardBg
                            border.width: 1
                            border.color: Theme.borderSubtle
                            clip: true

                            ColumnLayout {
                                anchors.centerIn: parent
                                width: Math.min(parent.width - 40, 380)
                                spacing: 10

                                Rectangle {
                                    Layout.alignment: Qt.AlignHCenter
                                    width: 44
                                    height: 44
                                    radius: 12
                                    color: Theme.surfaceRaised

                                    SvgIcon {
                                        anchors.centerIn: parent
                                        sourceName: "circle-dot"
                                        iconSize: 20
                                        color: Theme.textSub
                                    }
                                }

                                Text {
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    text: "Record your first macro profile"
                                    font.family: Theme.fontSans
                                    font.pixelSize: 15
                                    font.weight: Font.DemiBold
                                    color: Theme.text
                                }

                                Text {
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    text: "Captures key presses, hold durations, mouse clicks, and relative mouse movement. Press " + root.stopKey + " anytime to stop."
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    color: Theme.textSub
                                    wrapMode: Text.WordWrap
                                }

                                UI.Button {
                                    Layout.alignment: Qt.AlignHCenter
                                    variant: "primary"
                                    iconName: "circle-dot"
                                    text: "Record New Profile"
                                    onClicked: {
                                        if (root.permissionDenied) root.grantModalOpen = true;
                                        else root.openRecordModal();
                                    }
                                }
                            }
                        }

                        // Selected Profile Workspace
                        ColumnLayout {
                            Layout.fillWidth: true
                            visible: !!root.selectedProfile
                            spacing: Theme.sectionSpacing

                            // Profile Header + Actions
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    spacing: 2

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: root.selectedProfile ? String(root.selectedProfile.name || "Untitled") : ""
                                        font.family: Theme.fontSans
                                        font.pixelSize: 20
                                        font.weight: Font.Bold
                                        color: Theme.text
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: {
                                            if (!root.selectedProfile || !root.moduleService) return "";
                                            const p = root.selectedProfile;
                                            return root.moduleService.formatDuration(p.durationMs)
                                                + " • " + (p.keyCount || 0) + " keys"
                                                + " • " + (p.mouseClickCount || 0) + " clicks"
                                                + " • " + (p.mouseMoveCount || 0) + " moves";
                                        }
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                        color: Theme.textSub
                                        elide: Text.ElideRight
                                    }
                                }

                                UI.Button {
                                    variant: "primary"
                                    iconName: "play"
                                    text: "Play"
                                    enabled: !root.isBusy && !root.permissionDenied
                                    onClicked: {
                                        if (root.moduleService && root.selectedProfile) {
                                            root.moduleService.playProfile(root.selectedProfile.id);
                                        }
                                    }
                                }

                                UI.Button {
                                    variant: "secondary"
                                    iconName: "refresh"
                                    text: "Re-record"
                                    enabled: !root.isBusy && !root.permissionDenied
                                    onClicked: {
                                        if (root.moduleService && root.selectedProfile) {
                                            root.moduleService.startRecording(root.selectedProfile.name, root.selectedProfile.id);
                                        }
                                    }
                                }

                                UI.Button {
                                    variant: "subtle"
                                    iconName: "edit"
                                    enabled: !root.isBusy
                                    onClicked: root.openRenameModal()
                                }

                                UI.Button {
                                    variant: "danger"
                                    iconName: "trash"
                                    enabled: !root.isBusy
                                    onClicked: {
                                        if (!root.api || !root.selectedProfile) return;
                                        const target = root.selectedProfile;
                                        root.api.confirm({
                                            title: "Delete Profile",
                                            body: "Remove \"" + target.name + "\" permanently?",
                                            confirmText: "Delete",
                                            cancelText: "Cancel",
                                            danger: true,
                                            onConfirm: function() {
                                                if (root.moduleService) root.moduleService.deleteProfile(target.id);
                                            }
                                        });
                                    }
                                }
                            }

                            // Playback Options Group
                            UI.SectionLabel { text: "Playback & Recording Options" }

                            UI.SettingGroup {
                                UI.SettingRow {
                                    showDivider: false
                                    iconName: "repeat"
                                    title: "Repeat Mode"
                                    subtitle: "Run once, a fixed number of times, or until " + root.stopKey + " is pressed"

                                    UI.SegmentTab {
                                        Layout.preferredWidth: 230
                                        tabHeight: 30
                                        currentValue: root.moduleService ? root.moduleService.loopMode : "once"
                                        options: [
                                            { value: "once", label: "Once" },
                                            { value: "count", label: "Repeat" },
                                            { value: "infinite", label: "Loop" }
                                        ]
                                        onSelected: function(val) {
                                            if (root.moduleService) root.moduleService.setLoopMode(val);
                                        }
                                    }
                                }

                                UI.SettingRow {
                                    visible: root.moduleService ? (root.moduleService.loopMode === "count") : false
                                    iconName: "layers"
                                    title: "Repeat Count"
                                    subtitle: "Number of consecutive replays"

                                    UI.Slider {
                                        from: 2
                                        to: 50
                                        stepSize: 1
                                        value: root.moduleService ? root.moduleService.loopCount : 3
                                        unit: "x"
                                        onMoved: function(v) {
                                            if (root.moduleService) root.moduleService.setLoopCount(v);
                                        }
                                    }
                                }

                                UI.SettingRow {
                                    iconName: "clock"
                                    title: "Start Countdown"
                                    subtitle: "Delay before capturing or replaying so you can focus the target window"

                                    UI.SegmentTab {
                                        Layout.preferredWidth: 180
                                        tabHeight: 30
                                        currentValue: root.moduleService ? String(root.moduleService.countdownSec) : "3"
                                        options: [
                                            { value: "0", label: "0s" },
                                            { value: "3", label: "3s" },
                                            { value: "5", label: "5s" }
                                        ]
                                        onSelected: function(val) {
                                            if (root.moduleService) root.moduleService.setCountdownSec(Number(val));
                                        }
                                    }
                                }

                                UI.SettingRow {
                                    iconName: "gauge"
                                    title: "Playback Speed"
                                    subtitle: "Scales hold durations and intervals proportionally"

                                    UI.Slider {
                                        from: 0.5
                                        to: 2.0
                                        stepSize: 0.05
                                        decimals: 2
                                        value: root.moduleService ? root.moduleService.playbackSpeed : 1.0
                                        unit: "x"
                                        onMoved: function(v) {
                                            if (root.moduleService) root.moduleService.setPlaybackSpeed(v);
                                        }
                                    }
                                }
                            }

                            // Recorded Actions Summary
                            UI.SectionLabel {
                                text: "Recorded Actions" + (root.selectedSteps.length > 0 ? (" (" + root.selectedSteps.length + ")") : "")
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: Math.min(240, Math.max(72, stepsCol.implicitHeight + 16))
                                radius: Theme.radiusCard
                                color: Theme.cardBg
                                border.width: 1
                                border.color: Theme.borderSubtle
                                clip: true

                                Flickable {
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    contentWidth: width
                                    contentHeight: stepsCol.implicitHeight
                                    boundsBehavior: Flickable.StopAtBounds
                                    clip: true

                                    ColumnLayout {
                                        id: stepsCol
                                        width: parent.width
                                        spacing: 4

                                        Text {
                                            Layout.fillWidth: true
                                            Layout.topMargin: 18
                                            visible: root.selectedSteps.length === 0
                                            horizontalAlignment: Text.AlignHCenter
                                            text: (root.selectedProfile && (root.selectedProfile.mouseMoveCount || 0) > 0)
                                                ? "Mouse movement only (" + root.selectedProfile.mouseMoveCount + " relative deltas)"
                                                : "No discrete key or click actions recorded"
                                            font.family: Theme.fontSans
                                            font.pixelSize: 12
                                            color: Theme.textMuted
                                        }

                                        Repeater {
                                            model: root.selectedSteps

                                            delegate: Rectangle {
                                                required property var modelData
                                                required property int index

                                                Layout.fillWidth: true
                                                height: 32
                                                radius: Theme.radiusControl
                                                color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.035)
                                                clip: true

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 10
                                                    anchors.rightMargin: 10
                                                    spacing: 8

                                                    Text {
                                                        text: "#" + (index + 1)
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: 10
                                                        color: Theme.textMuted
                                                        Layout.preferredWidth: 28
                                                    }

                                                    SvgIcon {
                                                        sourceName: modelData.kind === "mouse" ? "pointer" : "keyboard"
                                                        iconSize: 13
                                                        color: Theme.textSub
                                                    }

                                                    Rectangle {
                                                        implicitWidth: Math.max(36, keyTxt.implicitWidth + 12)
                                                        height: 20
                                                        radius: 5
                                                        color: Theme.surfaceRaised
                                                        border.width: 1
                                                        border.color: Theme.borderSubtle

                                                        Text {
                                                            id: keyTxt
                                                            anchors.centerIn: parent
                                                            text: String(modelData.label || "Key")
                                                            font.family: Theme.fontMono
                                                            font.pixelSize: 10
                                                            font.weight: Font.DemiBold
                                                            color: Theme.text
                                                        }
                                                    }

                                                    Text {
                                                        Layout.fillWidth: true
                                                        Layout.minimumWidth: 0
                                                        text: Number(modelData.holdMs) > 0
                                                            ? ("Hold " + modelData.holdMs + " ms")
                                                            : "Instant"
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: 11
                                                        color: Theme.textSub
                                                        elide: Text.ElideRight
                                                    }

                                                    Text {
                                                        text: "@ " + (Number(modelData.startMs || 0) / 1000.0).toFixed(2) + "s"
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: 10
                                                        color: Theme.textMuted
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Advanced Section (Stop Hotkey)
                            UI.AdvancedSection {
                                title: "Emergency Stop & Input"
                                subtitle: "Global stop hotkey (" + root.stopKey + ") and detected devices"

                                UI.SettingRow {
                                    showDivider: false
                                    iconName: "keyboard"
                                    title: "Emergency Stop Key"
                                    subtitle: "Stops recording or playback immediately from any window"

                                    UI.Button {
                                        variant: root.bindingStopKey ? "primary" : "secondary"
                                        iconName: "keyboard"
                                        text: root.bindingStopKey ? "Press key..." : "Bind Key"
                                        enabled: !root.isBusy && !root.permissionDenied
                                        onClicked: {
                                            if (root.moduleService) root.moduleService.startBindStopKey();
                                        }
                                    }

                                    UI.Dropdown {
                                        options: ["F12", "F11", "F10", "F9", "Pause", "ScrollLock", "Escape"]
                                        currentValue: root.stopKey
                                        onSelected: function(val) {
                                            if (root.moduleService) root.moduleService.setStopKey(val);
                                        }
                                    }
                                }

                                UI.SettingRow {
                                    iconName: "activity"
                                    title: "Detected Input Hardware"
                                    subtitle: root.moduleService
                                        ? (root.moduleService.keyboardCount + " keyboard(s) • " + root.moduleService.mouseCount + " pointer(s)")
                                        : "Checking..."

                                    UI.Button {
                                        variant: "secondary"
                                        iconName: "refresh"
                                        text: "Rescan"
                                        onClicked: if (root.moduleService) root.moduleService.probeDevices()
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Root-hoisted Profile Name / Record Modal
    UI.Modal {
        id: nameModal
        open: root.nameModalOpen
        title: root.nameModalMode === "rename" ? "Rename Profile" : "New Macro Profile"
        subtitle: root.nameModalMode === "rename"
            ? "Choose a new name for this saved macro."
            : "Recording captures keyboard, mouse clicks, hold durations, and relative mouse movement. Press " + root.stopKey + " to stop."
        confirmText: root.nameModalMode === "rename" ? "Save Name" : "Start Recording"
        onOpenChanged: {
            if (open) Qt.callLater(function() { profileNameInput.forceFocus(); profileNameInput.selectAll(); });
        }
        onClosed: root.nameModalOpen = false
        onConfirmed: root.submitNameModal()

        UI.InputField {
            id: profileNameInput
            Layout.fillWidth: true
            surface: "pill"
            placeholder: "e.g. Sprint Combo"
            errorText: root.nameModalError
            onTextChanged: if (root.nameModalError) root.nameModalError = ""
            onAccepted: root.submitNameModal()
        }
    }

    // Root-hoisted Permission Grant Modal
    UI.Modal {
        id: grantModal
        open: root.grantModalOpen
        title: "Grant Input Access"
        subtitle: "Macro needs read access to input devices and write access to virtual input to record and replay actions."
        confirmText: root.moduleService && root.moduleService.grantingAccess ? "Granting..." : "Authorize"
        confirmEnabled: !(root.moduleService && root.moduleService.grantingAccess)
        onOpenChanged: {
            if (open) Qt.callLater(function() { grantPasswordInput.forceFocus(); });
        }
        onClosed: root.grantModalOpen = false
        onConfirmed: {
            if (root.moduleService) root.moduleService.grantInputAccess(grantPasswordInput.text);
        }

        UI.InputField {
            id: grantPasswordInput
            Layout.fillWidth: true
            surface: "pill"
            password: true
            placeholder: "System password"
            errorText: root.moduleService ? root.moduleService.grantError : ""
            onAccepted: {
                if (root.moduleService) root.moduleService.grantInputAccess(grantPasswordInput.text);
            }
        }
    }
}
