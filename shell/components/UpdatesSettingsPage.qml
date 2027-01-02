import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import ".."
import "../services"
import "common"
import "ui" as UI

ColumnLayout {
    id: root
    Layout.fillWidth: true
    spacing: 10

    property var shellState: null
    property var selectMenu: null
    property var menuRoot: null
    property bool spotlightActive: false
    property bool pageMatchesQuery: false
    property var matchesSpotlightFn: null

    signal openPageRequested(string page)
    signal forceUpdateRequested()
    signal hyprSyncRequested(string mode)

    function isSpotlightActive() {
        return root.spotlightActive;
    }

    function matchesSpotlight(title, subtitle, extraKeywords) {
        return root.matchesSpotlightFn ? root.matchesSpotlightFn(title, subtitle, extraKeywords) : true;
    }

    component SectionLabel: UI.SectionLabel {
        spotlightDimmed: root.spotlightActive && !root.pageMatchesQuery
    }

    component SettingGroup: UI.SettingGroup {}

    component SettingRow: UI.SettingRow {
        spotlightActive: root.spotlightActive
        spotlightMatched: !spotlightActive || root.matchesSpotlight(title, subtitle, searchKeywords)
    }

    component CtrlSwitch: UI.Toggle {}

    component CtrlTickBox: UI.Checkbox {}

    component CtrlSelect: UI.Dropdown {
        menuRef: root.selectMenu
        menuHost: root.menuRoot
    }

    component CtrlBtn: UI.Button {
        property bool ghost: false
        variant: danger ? "danger" : (ghost ? "secondary" : "primary")
        active: !ghost
    }

    SettingGroup {
        SettingRow {
            iconName: "download"
            title: "Software & Modules"
            subtitle: "Install or remove Paithosh modules, Flatpak apps, and system packages"
            searchKeywords: "software modules flatpak install remove music apps"
            CtrlBtn {
                text: "Open"
                ghost: true
                onClicked: root.shellState.openIslandApp("software", null)
            }
        }
    }
    SettingGroup {
        SettingRow {
            showDivider: true
            iconName: "paithosh"
            title: {
                if (PackageService.shellUpdateStream === "release" && PackageService.shellCurrentTag !== "") {
                    return "Paithosh  •  " + PackageService.shellCurrentTag;
                }
                if (PackageService.shellBranch !== "") {
                    return "Paithosh  •  " + PackageService.shellBranch + (PackageService.shellCommit !== "" ? "@" + PackageService.shellCommit : "");
                }
                return "Paithosh";
            }
            subtitle: {
                const isRelease = PackageService.shellUpdateStream === "release";
                if (PackageService.shellChecking) {
                    return isRelease ? "Checking GitHub releases for shell updates..." : "Checking main branch for shell updates...";
                }
                if (PackageService.shellUpdating) {
                    if (PackageService.shellUpdateStage !== "") return PackageService.shellUpdateStage;
                    return isRelease ? "Switching to latest release and reloading shell..." : "Pulling latest changes from main and reloading shell...";
                }
                if (PackageService.buildingCoreBackends) return "Updating paithosh core backend...";
                if (PackageService.shellUpdateError !== "") return PackageService.shellUpdateError;
                 if (PackageService.shellUpdateBehind > 0) {
                    if (isRelease && PackageService.shellTargetVersion !== "") {
                        return "Release " + PackageService.shellTargetVersion + " available (" + PackageService.shellUpdateBehind + (PackageService.shellUpdateBehind === 1 ? " commit)" : " commits)")
                            + (PackageService.shellLatestSummary !== "" ? " — " + PackageService.shellLatestSummary : "");
                    }
                    return PackageService.shellUpdateBehind + (PackageService.shellUpdateBehind === 1 ? " new commit available" : " new commits available")
                        + (PackageService.shellLatestSummary !== "" ? " — " + PackageService.shellLatestSummary : "");
                }
                if (!BackendService.available) return "Core backend missing — click Sync";
                if (BackendService.needsRebuild) return "Core backend outdated (" + (BackendService.staleReason || "outdated") + ") — click Sync";
                if (BackendService.paishoNeedsRebuild) return "Session supervisor outdated (" + (BackendService.paishoStaleReason || "outdated") + ") — click Sync";
                if (isRelease && PackageService.shellUpdateAhead > 0 && PackageService.shellTargetVersion !== "") {
                    return "Ahead of latest stable release " + PackageService.shellTargetVersion + " (" + PackageService.shellUpdateAhead + (PackageService.shellUpdateAhead === 1 ? " commit)" : " commits)");
                }
                if (PackageService.shellCheckedOnce) {
                    if (isRelease) return "Shell is up to date with release " + (PackageService.shellTargetVersion || PackageService.shellCurrentTag || "stable");
                    return "Shell is up to date with " + (PackageService.shellTargetVersion || "main");
                }
                return isRelease
                    ? "Update Paithosh from tagged GitHub releases (Stable)"
                    : "Update Paithosh directly from GitHub main branch";
            }
            searchKeywords: "paithosh shell git repo pull self update reload release stable main github"
            RowLayout {
                spacing: 8
                Item {
                    readonly property bool shown: PackageService.shellUpdateFailed && !PackageService.shellUpdating && !PackageService.buildingCoreBackends
                    implicitWidth: shown ? forceUpdateBtn.implicitWidth : 0
                    implicitHeight: forceUpdateBtn.implicitHeight
                    opacity: shown ? 1.0 : 0.0
                    visible: implicitWidth > 0.5 || opacity > 0.01
                    clip: true
                    Behavior on implicitWidth { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                    Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                    CtrlBtn {
                        id: forceUpdateBtn
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Force Update"
                        danger: true
                        enabled: parent.shown && !PackageService.shellChecking && !PackageService.installingDeps
                        onClicked: root.forceUpdateRequested()
                    }
                }
                CtrlBtn {
                    visible: PackageService.shellUpdateError !== "" && PackageService.shellUpdateBehind === 0 && !PackageService.shellUpdating && !PackageService.buildingCoreBackends
                    text: "Reload"
                    ghost: true
                    enabled: !PackageService.shellChecking && !PackageService.installingDeps
                    onClicked: PackageService.reloadUpdatedShell()
                }
                CtrlBtn {
                    text: PackageService.shellChecking ? "Checking..." : "Check"
                    ghost: true
                    enabled: !PackageService.shellChecking && !PackageService.shellUpdating && !PackageService.buildingCoreBackends && !PackageService.installingDeps
                    onClicked: PackageService.checkShellUpdate()
                }
                CtrlBtn {
                    readonly property bool canSwitchToRelease: PackageService.canSwitchToRelease
                    readonly property bool needsBackendBuild: !BackendService.available || BackendService.needsRebuild || BackendService.paishoNeedsRebuild
                    text: {
                        if (PackageService.shellUpdating) return "Updating...";
                        if (PackageService.buildingCoreBackends) return "Syncing...";
                        if (PackageService.shellUpdateBehind > 0) {
                            return PackageService.shellUpdateStream === "release" && PackageService.shellTargetVersion !== ""
                                ? ("Update (" + PackageService.shellTargetVersion + ")")
                                : ("Update (" + PackageService.shellUpdateBehind + ")");
                        }
                        if (canSwitchToRelease) return "Switch (" + PackageService.shellTargetVersion + ")";
                        if (needsBackendBuild) return "Sync";
                        return "Update";
                    }
                    enabled: !PackageService.shellChecking && !PackageService.shellUpdating && !PackageService.buildingCoreBackends && !PackageService.installingDeps && (PackageService.shellUpdateBehind > 0 || canSwitchToRelease || needsBackendBuild)
                    onClicked: PackageService.updateShell()
                }
            }
        }
        Item {
            readonly property bool showProgress: PackageService.shellUpdating || PackageService.buildingCoreBackends
            Layout.fillWidth: true
            Layout.leftMargin: 14
            Layout.rightMargin: 14
            implicitHeight: showProgress ? 32 : 0
            opacity: showProgress ? 1.0 : 0.0
            visible: implicitHeight > 0.5 || opacity > 0.01
            clip: true
            Behavior on implicitHeight { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

            UI.ProgressBar {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                label: PackageService.shellUpdateStage !== "" ? PackageService.shellUpdateStage : "Updating Paithosh..."
                showPercent: true
                value: PackageService.shellUpdateProgress
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 14
            Layout.rightMargin: 14
            Layout.topMargin: 8
            Layout.bottomMargin: 10
            spacing: 5
            visible: PackageService.shellUpdateStream !== "release"
                && PackageService.shellUpdateBehind > 0
                && PackageService.shellCommits.length > 0
            Repeater {
                model: PackageService.shellCommits
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Text {
                        text: modelData.hash
                        color: Theme.accent
                        font.family: Theme.fontMono
                        font.pixelSize: 11
                    }
                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: modelData.subject
                        color: Theme.textSub
                        font.family: Theme.fontSans
                        font.pixelSize: 12
                        elide: Text.ElideRight
                    }
                }
            }
            Text {
                visible: PackageService.shellUpdateBehind > PackageService.shellCommits.length
                text: "+" + (PackageService.shellUpdateBehind - PackageService.shellCommits.length) + " more commits"
                color: Theme.textMuted
                font.family: Theme.fontMono
                font.pixelSize: 11
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 14
            Layout.rightMargin: 14
            Layout.topMargin: 8
            Layout.bottomMargin: 10
            spacing: 4
            visible: PackageService.shellUpdateStream === "release"
                && (PackageService.shellUpdateBehind > 0 || PackageService.shellUpdateAhead > 0)
                && PackageService.shellReleaseChangelog !== ""
            Text {
                text: "CHANGELOG"
                color: Theme.textMuted
                font.family: Theme.fontMono
                font.pixelSize: 10
                font.weight: Font.DemiBold
                font.letterSpacing: 0.6
            }
            Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: PackageService.shellReleaseChangelog
                textFormat: Text.MarkdownText
                color: Theme.textSub
                font.family: Theme.fontSans
                font.pixelSize: 12
                wrapMode: Text.Wrap
            }
        }
        SettingRow {
            showDivider: !(PackageService.shellUpdateStream === "release" && PackageService.shellUpdateBehind === 0 && PackageService.shellUpdateAhead > 0 && PackageService.shellTargetVersion !== "")
            iconName: "download"
            title: "Update Stream"
            subtitle: PackageService.shellUpdateStream === "release"
                ? "Release (Stable) — update from tagged GitHub releases"
                : "Main (GitHub) — pull latest commits directly from main branch"
            searchKeywords: "update stream channel release stable main github branch"
            CtrlSelect {
                options: ["Main (GitHub)", "Release (Stable)"]
                currentText: PackageService.shellUpdateStream === "release" ? "Release (Stable)" : "Main (GitHub)"
                enabled: !PackageService.shellChecking && !PackageService.shellUpdating
                onSelected: (v) => PackageService.setShellUpdateStream(v.indexOf("Release") === 0 ? "release" : "main")
            }
        }
        Rectangle {
            Layout.fillWidth: true
            Layout.leftMargin: 14
            Layout.rightMargin: 14
            Layout.bottomMargin: 10
            implicitHeight: releaseReminderRow.implicitHeight + 16
            radius: 8
            color: Qt.rgba(Theme.info.r, Theme.info.g, Theme.info.b, 0.10)
            border.width: 1
            border.color: Qt.rgba(Theme.info.r, Theme.info.g, Theme.info.b, 0.30)
            visible: PackageService.shellUpdateStream === "release"
                && PackageService.shellUpdateBehind === 0
                && PackageService.shellUpdateAhead > 0
                && PackageService.shellTargetVersion !== ""
            RowLayout {
                id: releaseReminderRow
                anchors.fill: parent
                anchors.margins: 8
                spacing: 8
                SvgIcon {
                    sourceName: "info"
                    iconSize: 14
                    color: Theme.info
                    Layout.alignment: Qt.AlignTop
                    Layout.topMargin: 1
                }
                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    wrapMode: Text.WordWrap
                    text: "Reminder: Switching from main to " + PackageService.shellTargetVersion
                        + " rolls back " + PackageService.shellUpdateAhead
                        + (PackageService.shellUpdateAhead === 1 ? " commit" : " commits")
                        + ". Consider backing up first — some newer features may be unavailable and Hyprland config will need to be synced."
                    color: Theme.textSub
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                }
            }
        }
        SettingRow {
            showDivider: true
            iconName: "code"
            title: CompositorService.compositorLabel + " Default Config"
            subtitle: {
                if (PackageService.hyprSyncing) return "Syncing defaults to compositor config...";
                if (PackageService.hyprSyncError !== "") return PackageService.hyprSyncError;
                if (PackageService.hyprSyncMessage !== "") return PackageService.hyprSyncMessage;
                if (CompositorService.isMango) return "Back up ~/.config/mango and sync Paithosh MangoWM defaults";
                return "Back up ~/.config/hypr and sync Paithosh's modular Lua configuration";
            }
            searchKeywords: "hyprland config lua defaults sync backup"
            RowLayout {
                spacing: 8
                CtrlBtn {
                    visible: PackageService.hyprSyncState === "outdated"
                    text: PackageService.hyprSyncing ? "Updating..." : "Update"
                    enabled: !PackageService.hyprSyncing && !PackageService.shellUpdating
                    onClicked: root.hyprSyncRequested("update")
                }
                CtrlBtn {
                    visible: PackageService.hyprSyncState === "outdated"
                    text: "Reset All"
                    ghost: true
                    enabled: !PackageService.hyprSyncing && !PackageService.shellUpdating
                    onClicked: root.hyprSyncRequested("replace")
                }
                CtrlBtn {
                    visible: PackageService.hyprSyncState !== "outdated"
                    text: PackageService.hyprSyncing ? "Syncing..." : "Sync Defaults"
                    ghost: PackageService.hyprSyncState === "synced"
                    enabled: !PackageService.hyprSyncing && !PackageService.shellUpdating
                    onClicked: root.hyprSyncRequested("replace")
                }
            }
        }
        ColumnLayout {
            visible: PackageService.hyprModifiedFiles.length > 0
            Layout.fillWidth: true
            Layout.leftMargin: 16
            Layout.rightMargin: 16
            Layout.bottomMargin: 12
            spacing: 6

            Text {
                text: "Modified vs. defaults"
                color: Theme.textSub
                font.family: Theme.fontSans
                font.pixelSize: 11
                font.weight: Font.Medium
            }

            Repeater {
                model: PackageService.hyprModifiedFiles
                delegate: ColumnLayout {
                    required property string modelData
                    readonly property bool isSelected: PackageService.hyprDiffFile === modelData
                    Layout.fillWidth: true
                    spacing: 4

                    Rectangle {
                        id: modFileRow
                        Layout.fillWidth: true
                        height: 30
                        radius: 8
                        clip: true
                        color: modFileMouse.containsMouse
                            ? Theme.cardHover
                            : (isSelected
                                ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.12)
                                : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.035))
                        border.width: 1
                        border.color: isSelected
                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45)
                            : Theme.borderSubtle
                        scale: modFileMouse.pressed ? 0.99 : 1.0
                        Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        Behavior on border.color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 8

                            SvgIcon {
                                sourceName: "code"
                                iconSize: 13
                                color: isSelected ? Theme.accent : Theme.textSub
                            }

                            Text {
                                text: modelData
                                color: Theme.text
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                                elide: Text.ElideMiddle
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                            }

                            Text {
                                text: isSelected ? "Hide diff" : "Diff"
                                color: isSelected ? Theme.accent : Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: 10
                                font.weight: Font.Medium
                            }

                            SvgIcon {
                                sourceName: "chevron-right"
                                iconSize: 12
                                color: isSelected ? Theme.accent : Theme.textMuted
                                rotation: isSelected ? 90 : 0
                                Behavior on rotation { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                            }
                        }

                        MouseArea {
                            id: modFileMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.ArrowCursor
                            onClicked: PackageService.loadHyprFileDiff(modelData)
                        }
                    }

                    Rectangle {
                        visible: isSelected
                        Layout.fillWidth: true
                        implicitHeight: diffPanelCol.implicitHeight
                        radius: 8
                        clip: true
                        color: Theme.surfaceRaised
                        border.width: 1
                        border.color: Theme.borderSubtle

                        ColumnLayout {
                            id: diffPanelCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            spacing: 0

                            Rectangle {
                                Layout.fillWidth: true
                                height: 28
                                color: Theme.pillBg

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    spacing: 6

                                    Text {
                                        text: "Manual edits vs. defaults"
                                        color: Theme.textMuted
                                        font.family: Theme.fontSans
                                        font.pixelSize: 10
                                        font.weight: Font.Medium
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                    }

                                    Rectangle {
                                        visible: !PackageService.hyprDiffLoading && PackageService.hyprDiffAdded > 0
                                        height: 18
                                        implicitWidth: addBadgeTxt.implicitWidth + 10
                                        radius: 5
                                        color: Qt.rgba(Theme.ok.r, Theme.ok.g, Theme.ok.b, 0.12)
                                        border.width: 1
                                        border.color: Qt.rgba(Theme.ok.r, Theme.ok.g, Theme.ok.b, 0.35)

                                        Text {
                                            id: addBadgeTxt
                                            anchors.centerIn: parent
                                            text: "+" + PackageService.hyprDiffAdded
                                            color: Theme.ok
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
                                            font.weight: Font.DemiBold
                                        }
                                    }

                                    Rectangle {
                                        visible: !PackageService.hyprDiffLoading && PackageService.hyprDiffDeleted > 0
                                        height: 18
                                        implicitWidth: delBadgeTxt.implicitWidth + 10
                                        radius: 5
                                        color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.12)
                                        border.width: 1
                                        border.color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.35)

                                        Text {
                                            id: delBadgeTxt
                                            anchors.centerIn: parent
                                            text: "-" + PackageService.hyprDiffDeleted
                                            color: Theme.dangerText
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
                                            font.weight: Font.DemiBold
                                        }
                                    }
                                }

                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    height: 1
                                    color: Theme.borderSubtle
                                }
                            }

                            Item {
                                id: diffContentBox
                                Layout.fillWidth: true
                                Layout.margins: 6
                                implicitHeight: PackageService.hyprDiffLoading || PackageService.hyprDiffError !== ""
                                    ? 24
                                    : Math.min(220, diffLinesCol.implicitHeight)

                                Text {
                                    visible: PackageService.hyprDiffLoading
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.left: parent.left
                                    anchors.leftMargin: 4
                                    text: "Loading diff..."
                                    color: Theme.textMuted
                                    font.family: Theme.fontMono
                                    font.pixelSize: 11
                                }

                                Text {
                                    visible: !PackageService.hyprDiffLoading && PackageService.hyprDiffError !== ""
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.leftMargin: 4
                                    anchors.rightMargin: 4
                                    text: PackageService.hyprDiffError
                                    color: Theme.textSub
                                    font.family: Theme.fontMono
                                    font.pixelSize: 11
                                    elide: Text.ElideRight
                                }

                                Flickable {
                                    visible: !PackageService.hyprDiffLoading && PackageService.hyprDiffError === ""
                                    anchors.fill: parent
                                    contentWidth: width
                                    contentHeight: diffLinesCol.implicitHeight
                                    clip: true
                                    boundsBehavior: Flickable.StopAtBounds

                                    Column {
                                        id: diffLinesCol
                                        width: parent.width
                                        spacing: 1

                                        Repeater {
                                            model: isSelected ? PackageService.hyprDiffLines : []
                                            delegate: Rectangle {
                                                required property var modelData
                                                width: diffLinesCol.width
                                                height: diffRowLayout.implicitHeight + 4
                                                radius: 4
                                                clip: true
                                                color: modelData.type === "add"
                                                    ? Qt.rgba(Theme.ok.r, Theme.ok.g, Theme.ok.b, 0.10)
                                                    : (modelData.type === "del"
                                                        ? Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.10)
                                                        : (modelData.type === "hunk"
                                                            ? Qt.rgba(Theme.info.r, Theme.info.g, Theme.info.b, 0.08)
                                                            : "transparent"))

                                                RowLayout {
                                                    id: diffRowLayout
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    anchors.leftMargin: 6
                                                    anchors.rightMargin: 6
                                                    spacing: 8

                                                    Text {
                                                        visible: modelData.type !== "hunk"
                                                        Layout.preferredWidth: 28
                                                        horizontalAlignment: Text.AlignRight
                                                        text: modelData.line > 0 ? String(modelData.line) : ""
                                                        color: Theme.textMuted
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: 10
                                                    }

                                                    Text {
                                                        Layout.fillWidth: true
                                                        Layout.minimumWidth: 0
                                                        text: modelData.text
                                                        color: modelData.type === "add"
                                                            ? Theme.ok
                                                            : (modelData.type === "del"
                                                                ? Theme.dangerText
                                                                : (modelData.type === "hunk" ? Theme.accent : Theme.textSub))
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: 11
                                                        wrapMode: Text.WrapAnywhere
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            Text {
                                visible: !PackageService.hyprDiffLoading && PackageService.hyprDiffTruncated
                                Layout.fillWidth: true
                                Layout.leftMargin: 10
                                Layout.rightMargin: 10
                                Layout.bottomMargin: 6
                                text: "Showing first 200 diff lines"
                                color: Theme.textMuted
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }
        }
        SettingRow {
            visible: PackageService.missingCoreDeps.length > 0
            showDivider: true
            iconName: "alert-triangle"
            title: "Required Shell Packages Missing"
            subtitle: PackageService.installingDeps
                ? ("Installing: " + PackageService.missingCorePkgs)
                : (PackageService.depsError !== ""
                    ? PackageService.depsError
                    : ("Mandatory dependencies missing (" + PackageService.missingCorePkgs + ")"))
            searchKeywords: "cargo rust paithosh hyprcursor required dependencies cursor packages install"
            CtrlBtn {
                text: PackageService.installingDeps ? "Installing..." : "Install Required"
                enabled: !PackageService.installingDeps && !PackageService.buildingCoreBackends && !PackageService.shellUpdating
                onClicked: PackageService.installMissingCoreDeps()
            }
        }
    }
    SettingGroup {
        SettingRow {
            showDivider: false
            iconName: "package-update"
            title: "System Updates"
            subtitle: {
                if (PackageService.checking) return "Checking for available package updates...";
                if (PackageService.backingUpBeforeUpdate) return "Creating pre-update system backup...";
                if (PackageService.updating) return "Installing " + PackageService.selectedCount + (PackageService.selectedCount === 1 ? " package..." : " packages...");
                if (PackageService.lastError !== "") return PackageService.lastError;
                if (PackageService.updateCount > 0) {
                    return PackageService.updateCount + (PackageService.updateCount === 1 ? " package available to upgrade" : " packages available to upgrade")
                        + (PackageService.lastCheckedText !== "" ? " • Checked " + PackageService.lastCheckedText : "");
                }
                return "All packages are up to date" + (PackageService.lastCheckedText !== "" ? " • Checked " + PackageService.lastCheckedText : "");
            }
            RowLayout {
                spacing: 8
                CtrlBtn {
                    text: PackageService.checking ? "Checking..." : "Check"
                    ghost: true
                    enabled: !PackageService.checking && !PackageService.updating && !PackageService.backingUpBeforeUpdate
                    onClicked: PackageService.checkUpdates(true)
                }
                CtrlBtn {
                    text: PackageService.backingUpBeforeUpdate
                        ? "Backing up..."
                        : (PackageService.updating
                            ? "Updating..."
                            : ((PackageService.backupBeforeUpdate ? "Backup & Update (" : "Update (") + PackageService.selectedCount + ")"))
                    enabled: !PackageService.checking && !PackageService.updating && !PackageService.backingUpBeforeUpdate && PackageService.selectedCount > 0
                    onClicked: PackageService.installSelected()
                }
            }
        }
        SettingRow {
            iconName: "shield"
            title: PackageService.isMajorUpdate ? "Pre-Update System Backup  •  Major Update" : "Pre-Update System Backup"
            subtitle: {
                if (PackageService.backingUpBeforeUpdate) return "Creating system state archive before package upgrade...";
                if (PackageService.isMajorUpdate) return "Auto-enabled — " + PackageService.majorUpdateSummary;
                if (BackupService.lastSystemBackupTime !== "") {
                    return "Last system backup at " + BackupService.lastSystemBackupTime + " • Toggle to snapshot before update";
                }
                return "Create a system snapshot & package manifest before installing updates";
            }
            searchKeywords: "backup snapshot btrfs major update pre-update"
            RowLayout {
                spacing: 8
                CtrlBtn {
                    text: "Manage"
                    ghost: true
                    onClicked: root.openPageRequested("backup")
                }
                CtrlSwitch {
                    checked: PackageService.backupBeforeUpdate
                    enabled: !PackageService.updating && !PackageService.backingUpBeforeUpdate
                    onToggled: (v) => PackageService.setBackupBeforeUpdate(v)
                }
            }
        }
        SettingRow {
            iconName: "package-update"
            title: "Automatic Updates"
            subtitle: "Schedule automatic package updates (Daily, Weekly, or Monthly)"
            searchKeywords: "auto update schedule daily weekly monthly timer"
            CtrlSelect {
                options: ["Off", "Daily", "Weekly", "Monthly"]
                currentText: {
                    if (PackageService.autoUpdateSchedule === "daily") return "Daily";
                    if (PackageService.autoUpdateSchedule === "weekly") return "Weekly";
                    if (PackageService.autoUpdateSchedule === "monthly") return "Monthly";
                    return "Off";
                }
                onSelected: (v) => PackageService.setAutoUpdateSchedule(v.toLowerCase())
            }
        }
        SettingRow {
            visible: PackageService.isFedora
            iconName: "package-update"
            title: "Beta Updates"
            subtitle: "Include Fedora testing repository (updates-testing) packages"
            searchKeywords: "beta testing updates-testing fedora"
            CtrlSwitch {
                checked: PackageService.betaUpdatesEnabled
                enabled: !PackageService.checking && !PackageService.updating && !PackageService.backingUpBeforeUpdate
                onToggled: (v) => PackageService.setBetaUpdatesEnabled(v)
            }
        }
        SettingRow {
            iconName: "trash"
            title: PackageService.cacheSizeText !== "" ? ("Package Cache  •  " + PackageService.cacheSizeText) : "Package Cache"
            subtitle: {
                if (PackageService.cleaningCache) return "Cleaning package manager cache... " + PackageService.cleanCacheProgress + "%";
                if (PackageService.isArch) return "Remove old & uninstalled packages from pacman cache (pacman -Sc)";
                if (PackageService.isFedora) return "Remove cached repository metadata and packages (dnf clean all)";
                if (PackageService.isDebian) return "Remove downloaded .deb archives from apt cache (apt-get clean)";
                return "Remove cached package manager files and metadata";
            }
            searchKeywords: "cache clean clear pacman dnf dnf5"
            CtrlBtn {
                text: PackageService.cleaningCache ? ("Cleaning... " + PackageService.cleanCacheProgress + "%") : "Clean Cache"
                ghost: true
                enabled: !PackageService.checking && !PackageService.updating && !PackageService.backingUpBeforeUpdate && !PackageService.cleaningCache
                onClicked: PackageService.cleanCache()
            }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        visible: PackageService.updateCount > 0
        SectionLabel {
            Layout.fillWidth: true
            text: "Pending packages"
        }
        CtrlBtn {
            text: PackageService.selectedCount === PackageService.updateCount ? "Deselect all" : "Select all"
            ghost: true
            enabled: !PackageService.updating && !PackageService.backingUpBeforeUpdate
            onClicked: PackageService.setAllSelected(PackageService.selectedCount !== PackageService.updateCount)
        }
    }
    SettingGroup {
        visible: PackageService.updateCount > 0
        ListView {
            id: pkgListView
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(360, count * 56)
            clip: true
            reuseItems: true
            model: PackageService.packages
            delegate: SettingRow {
                required property var modelData
                required property int index
                width: pkgListView.width
                showDivider: index > 0
                title: modelData.name
                subtitle: (modelData.oldVersion !== "" ? modelData.oldVersion + " → " : "") + modelData.newVersion
                CtrlTickBox {
                    checked: modelData.selected
                    enabled: !PackageService.updating && !PackageService.backingUpBeforeUpdate
                    onToggled: PackageService.togglePackage(index)
                }
            }
        }
    }
    SettingGroup {
        visible: PackageService.updateCount === 0 && !PackageService.checking
        SettingRow {
            showDivider: false
            iconName: "check"
            title: "No pending updates"
            subtitle: "Your system packages are on the latest available versions."
        }
    }
    SectionLabel {
        text: "Optional Add-ons"
    }
    SettingGroup {
        SettingRow {
            showDivider: false
            iconName: "tablet"
            title: "OpenTabletDriver (Only for osu! players)"
            subtitle: {
                if (PackageService.otdBusy) return PackageService.otdInstalled ? "Updating tablet driver..." : "Installing optional tablet driver...";
                if (PackageService.otdChecking) return "Checking tablet driver availability...";
                if (PackageService.otdError !== "") return PackageService.otdError;
                if (PackageService.otdUnsupportedNote !== "" && !PackageService.otdInstalled) return PackageService.otdUnsupportedNote;
                if (!PackageService.otdInstalled) return "Optional tablet driver for osu! players • Not installed";
                if (PackageService.otdUpdateAvailable) return "Version " + PackageService.otdCurrentVersion + " → " + PackageService.otdLatestVersion + " available";
                return PackageService.otdCurrentVersion !== ""
                    ? ("Installed • Version " + PackageService.otdCurrentVersion + (PackageService.otdLatestVersion !== "" ? " (Up to date)" : ""))
                    : "Installed";
            }
            searchKeywords: "opentabletdriver tablet osu optional addon driver"
            RowLayout {
                spacing: 8
                CtrlBtn {
                    text: PackageService.otdChecking ? "Checking..." : "Check"
                    ghost: true
                    enabled: !PackageService.otdChecking && !PackageService.otdBusy
                    onClicked: PackageService.checkOtdAddon(true)
                }
                CtrlBtn {
                    visible: !PackageService.otdInstalled || PackageService.otdUpdateAvailable
                    text: PackageService.otdBusy
                        ? (PackageService.otdInstalled ? "Updating..." : "Installing...")
                        : (PackageService.otdInstalled ? "Update" : "Install")
                    ghost: !PackageService.otdInstalled
                    enabled: !PackageService.otdChecking && !PackageService.otdBusy && PackageService.otdUnsupportedNote === ""
                    onClicked: PackageService.installOrUpdateOtd()
                }
            }
        }
    }
}
