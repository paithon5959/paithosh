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
    property bool spotlightActive: false
    property bool pageMatchesQuery: false
    property var matchesSpotlightFn: null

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

    component CtrlBtn: UI.Button {
        property bool ghost: false
        variant: danger ? "danger" : (ghost ? "secondary" : "primary")
        active: !ghost
    }

    // Staged Rollback Banner (only visible after staging a rollback prior to reboot)
    Rectangle {
        visible: BackupService.stagedRollback !== null
        Layout.fillWidth: true
        implicitHeight: stagedCol.implicitHeight + 24
        radius: 12
        clip: true
        color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.12)
        border.width: 1
        border.color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.45)

        ColumnLayout {
            id: stagedCol
            anchors.fill: parent
            anchors.margins: 12
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 2
                    Text {
                        Layout.fillWidth: true
                        text: "System Rollback Staged — Reboot Required"
                        color: Theme.warn
                        font.family: Theme.fontSans
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    Text {
                        Layout.fillWidth: true
                        text: BackupService.stagedRollback
                            ? ("Target: " + (BackupService.stagedRollback.target_id || "")
                                + " • Kernel: " + (BackupService.stagedRollback.preferred_kernel || "auto")
                                + " • /home untouched • Previous root kept at " + (BackupService.stagedRollback.prev_name || ""))
                            : ""
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        wrapMode: Text.WordWrap
                    }
                }
                CtrlBtn {
                    text: "Undo Rollback"
                    ghost: true
                    enabled: !BackupService.busy
                    onClicked: BackupService.undoStagedRollback()
                }
                CtrlBtn {
                    text: "Reboot Now"
                    danger: true
                    enabled: !BackupService.busy
                    onClicked: BackupService.rebootNow()
                }
            }
        }
    }

    // Environment Transparency Card
    SectionLabel { text: "Storage & Snapshot Transparency" }
    SettingGroup {
        SettingRow {
            showDivider: false
            iconName: "hard-drive"
            title: BackupService.isBtrfsRoot
                ? ("Btrfs Root: subvol=" + (BackupService.btrfsInfo.rootSubvol || "root") + " (" + (BackupService.btrfsInfo.rootDevice || "/") + ")")
                : ("Root Filesystem: " + (BackupService.btrfsInfo.rootFstype || "unknown"))
            subtitle: (BackupService.btrfsInfo.homeSeparateSubvol ? "/home on separate subvolume (safe)" : "/home shared with /")
                + (BackupService.btrfsInfo.bootSeparate ? (" • /boot " + (BackupService.btrfsInfo.bootFstype || "") + " (" + (BackupService.btrfsInfo.kernelRunning || "") + (BackupService.btrfsInfo.vmlinuzExists ? " • OK" : " • Missing") + ")") : "")
            searchKeywords: "btrfs subvolume root home boot kernel transparency"
            CtrlBtn {
                text: "Refresh"
                ghost: true
                enabled: !BackupService.busy
                onClicked: BackupService.refreshAll()
            }
        }
        SettingRow {
            iconName: "shield"
            title: BackupService.btrfsInfo.polkitAgentActive ? "Privilege Mode: Polkit Agent" : "Privilege Mode: Secure Sudo Prompt (stdin)"
            subtitle: "Free disk space: " + BackupService.formatBytes(Number(BackupService.btrfsInfo.diskAvailBytes || 0))
                + " (" + (BackupService.btrfsInfo.diskUsedPct || 0) + "% used)"
                + ((BackupService.btrfsInfo.diskUsedPct || 0) >= 85 ? " • Low disk space" : "")
                + (BackupService.systemBackups.length > 10 ? (" • " + BackupService.systemBackups.length + " snapshots stored") : "")
            searchKeywords: "polkit sudo disk space elevation"
        }
    }

    SectionLabel { text: "System Backup (Btrfs Snapshot & Rollback)" }
    SettingGroup {
        SettingRow {
            showDivider: false
            iconName: "shield"
            title: "System Backup"
            subtitle: {
                if (BackupService.backingUpSystem || BackupService.verifying || BackupService.rollingBack) return BackupService.statusText;
                return BackupService.isBtrfsRoot
                    ? "Flat top-level @paithosh-snapshots + Package/Config archive"
                    : "Package manifest & /etc config archive (.tar.gz)";
            }
            searchKeywords: "system backup snapshot btrfs packages etc rollback"
            RowLayout {
                spacing: 8
                CtrlBtn {
                    text: "Open Folder"
                    ghost: true
                    onClicked: {
                        if (root.shellState) root.shellState.openFilesAt(BackupService.systemBackupDir);
                        else BackupService.openBackupFolder("system");
                    }
                }
                CtrlBtn {
                    text: BackupService.backingUpSystem ? "Snapshotting..." : "Backup System"
                    enabled: !BackupService.busy
                    onClicked: BackupService.createSystemBackup("Manual system backup", false, null)
                }
            }
        }
        SettingRow {
            iconName: "refresh"
            title: "Auto-backup before major updates"
            subtitle: "Automatically turn on System Backup when updating kernel, hyprland, mesa, systemd or ≥10 packages"
            searchKeywords: "auto backup major update kernel hyprland mesa systemd"
            CtrlSwitch {
                checked: PackageService.autoBackupMajorUpdates
                onToggled: (v) => PackageService.setAutoBackupMajorUpdates(v)
            }
        }
        SettingRow {
            visible: BackupService.isBtrfsRoot
            iconName: "hard-drive"
            title: "Include Btrfs root subvolume snapshot"
            subtitle: "Verified read-only snapshot of subvol=" + (BackupService.btrfsInfo.rootSubvol || "root") + " at top-level @paithosh-snapshots"
            searchKeywords: "btrfs subvolume snapshot root top-level rollback"
            CtrlSwitch {
                checked: BackupService.useBtrfsSnapshot
                onToggled: (v) => BackupService.setUseBtrfsSnapshot(v)
            }
        }
    }

    // System Error Banner (isolated from Data errors)
    Rectangle {
        visible: BackupService.systemError !== ""
        Layout.fillWidth: true
        implicitHeight: sysErrText.implicitHeight + 16
        radius: 10
        clip: true
        color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.12)
        border.width: 1
        border.color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.40)

        Text {
            id: sysErrText
            anchors.fill: parent
            anchors.margins: 8
            text: "System Backup Error: " + BackupService.systemError
            color: Theme.dangerText
            font.family: Theme.fontSans
            font.pixelSize: 11
            wrapMode: Text.WordWrap
        }
    }

    // Live Audit Steps Card
    Rectangle {
        visible: (BackupService.lastAuditSteps || []).length > 0
        Layout.fillWidth: true
        implicitHeight: auditCol.implicitHeight + 18
        radius: 10
        clip: true
        color: Theme.cardBg
        border.width: 1
        border.color: Theme.borderSubtle

        ColumnLayout {
            id: auditCol
            anchors.fill: parent
            anchors.margins: 9
            spacing: 4

            Text {
                Layout.fillWidth: true
                text: "Audit Trail"
                color: Theme.textSub
                font.family: Theme.fontSans
                font.pixelSize: 11
                font.weight: Font.DemiBold
            }
            Repeater {
                model: BackupService.lastAuditSteps
                delegate: RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 6
                    SvgIcon {
                        sourceName: modelData.status === "ok" ? "check" : (modelData.status === "warn" ? "alert-triangle" : (modelData.status === "fail" ? "close" : "circle-dot"))
                        iconSize: 12
                        color: modelData.status === "ok" ? Theme.ok : (modelData.status === "warn" ? Theme.warn : (modelData.status === "fail" ? Theme.dangerText : Theme.info))
                    }
                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: modelData.detail
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }

    SectionLabel { text: "User Data Backup (.pak Store & Restore)" }
    SettingGroup {
        SettingRow {
            showDivider: false
            iconName: "archive"
            title: "Data Backup (.pak Archive)"
            subtitle: (BackupService.backingUpData || BackupService.restoringData || BackupService.importingPak)
                ? BackupService.statusText
                : ("Standard ZIP archive saved as .pak • " + BackupService.selectedFolderCount + " folders selected")
            searchKeywords: "data backup pak zip store home folders documents projects"
            RowLayout {
                spacing: 8
                CtrlBtn {
                    text: "Open Store"
                    ghost: true
                    onClicked: {
                        if (root.shellState) root.shellState.openFilesAt(BackupService.dataBackupDir);
                        else BackupService.openBackupFolder("data");
                    }
                }
                CtrlBtn {
                    text: "Restore .pak..."
                    ghost: true
                    enabled: !BackupService.busy
                    onClicked: {
                        if (root.shellState) {
                            root.shellState.openFilePicker({
                                title: "Select .pak Backup File",
                                acceptLabel: "Inspect / Restore",
                                sourceLabel: "Backup & Restore",
                                initialFolder: BackupService.dataBackupDir,
                                returnSettingsPage: "backup",
                                filters: [{ label: "Paithosh Data Backup (*.pak)", patterns: [{ kind: 0, pattern: "*.pak" }] }],
                                onSelected: function(path) {
                                    if (path && path !== "") BackupService.inspectPak(path);
                                }
                            });
                        }
                    }
                }
                CtrlBtn {
                    text: BackupService.backingUpData ? "Packing .pak..." : ("Backup Data (" + BackupService.selectedFolderCount + ")")
                    enabled: !BackupService.busy && BackupService.selectedFolderCount > 0
                    onClicked: BackupService.createDataBackup()
                }
            }
        }
        SettingRow {
            iconName: "folder"
            title: ".pak Store Folder"
            subtitle: BackupService.dataBackupDir
            searchKeywords: "pak store folder directory path"
            CtrlBtn {
                text: "Change Folder"
                ghost: true
                enabled: !BackupService.busy
                onClicked: {
                    if (root.shellState) {
                        root.shellState.openFolderPicker({
                            title: "Select .pak Store Directory",
                            acceptLabel: "Use Store Folder",
                            sourceLabel: "Backup Store",
                            initialFolder: BackupService.dataBackupDir,
                            returnSettingsPage: "backup",
                            onSelected: function(path) {
                                if (path && path !== "") BackupService.setDataStoreDir(path);
                            }
                        });
                    }
                }
            }
        }
        SettingRow {
            iconName: "bolt"
            title: "Exclude cache & build artifacts"
            subtitle: "Skip .cache, node_modules, target, __pycache__ & venv (keeps .git intact)"
            searchKeywords: "exclude cache node_modules target venv"
            CtrlSwitch {
                checked: BackupService.excludeHeavyCache
                onToggled: (v) => BackupService.setExcludeHeavyCache(v)
            }
        }
    }

    // Data Error Banner (isolated from System errors)
    Rectangle {
        visible: BackupService.dataError !== ""
        Layout.fillWidth: true
        implicitHeight: dataErrText.implicitHeight + 16
        radius: 10
        clip: true
        color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.12)
        border.width: 1
        border.color: Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.40)

        Text {
            id: dataErrText
            anchors.fill: parent
            anchors.margins: 8
            text: "Data Backup Error: " + BackupService.dataError
            color: Theme.dangerText
            font.family: Theme.fontSans
            font.pixelSize: 11
            wrapMode: Text.WordWrap
        }
    }

    RowLayout {
        Layout.fillWidth: true
        SectionLabel {
            Layout.fillWidth: true
            text: "Important /home folders"
        }
        CtrlBtn {
            text: (BackupService.existingFolderCount > 0 && BackupService.selectedFolderCount === BackupService.existingFolderCount) ? "Deselect all" : "Select all"
            ghost: true
            enabled: !BackupService.busy && BackupService.existingFolderCount > 0
            onClicked: BackupService.setAllDataFolders(BackupService.selectedFolderCount !== BackupService.existingFolderCount)
        }
    }
    SettingGroup {
        Repeater {
            model: BackupService.dataFolders
            delegate: SettingRow {
                required property var modelData
                required property int index
                showDivider: index > 0
                title: modelData.label
                subtitle: "~/" + modelData.relPath + (modelData.exists ? (modelData.sizeText !== "" ? " • " + modelData.sizeText : " • Ready") : " • Not found")
                CtrlTickBox {
                    checked: modelData.selected
                    enabled: !BackupService.busy && modelData.exists
                    onToggled: BackupService.toggleDataFolder(index)
                }
            }
        }
    }

    SectionLabel { text: "Saved system snapshots (" + BackupService.systemBackups.length + ")" }
    SettingGroup {
        Repeater {
            model: BackupService.systemBackups
            delegate: SettingRow {
                required property var modelData
                required property int index
                showDivider: index > 0
                iconName: modelData.hasBtrfsSnap ? "shield" : "hard-drive"
                title: modelData.id
                subtitle: (modelData.dateText || "Unknown")
                    + (modelData.sizeText !== "" ? (" • " + modelData.sizeText) : "")
                    + (modelData.hasBtrfsSnap
                        ? (" • Btrfs Verified" + (modelData.kernel ? (" (" + modelData.kernel + ")") : ""))
                        : " • Archive Only (No Btrfs Snapshot)")
                    + (modelData.reason !== "" ? (" • " + modelData.reason) : "")
                RowLayout {
                    spacing: 6
                    CtrlBtn {
                        visible: modelData.hasBtrfsSnap
                        text: "Verify"
                        ghost: true
                        enabled: !BackupService.busy
                        onClicked: BackupService.verifySystemBackup(modelData.id)
                    }
                    CtrlBtn {
                        visible: modelData.hasBtrfsSnap && !modelData.isPreRollback
                        text: "Rollback"
                        ghost: true
                        danger: true
                        enabled: !BackupService.busy && BackupService.stagedRollback === null
                        onClicked: BackupService.requestRollbackSystemBackup(modelData.id)
                    }
                    CtrlBtn {
                        text: "Delete"
                        ghost: true
                        enabled: !BackupService.busy
                        onClicked: BackupService.deleteBackup("system", modelData.id, modelData.hasBtrfsSnap)
                    }
                }
            }
        }
        SettingRow {
            visible: BackupService.systemBackups.length === 0
            showDivider: false
            iconName: "shield"
            title: "No system backups yet"
            subtitle: "Run Backup System above or enable Pre-Update System Backup when updating packages."
        }
    }

    SectionLabel { text: ".pak Data Store (" + BackupService.dataBackups.length + ")" }
    SettingGroup {
        Repeater {
            model: BackupService.dataBackups
            delegate: SettingRow {
                required property var modelData
                required property int index
                showDivider: index > 0
                iconName: "archive"
                title: modelData.name
                subtitle: modelData.dateText + " • " + modelData.sizeText
                    + (modelData.corrupt ? " • Corrupt Archive" : (modelData.legacyZip ? " • Legacy .zip" : " • .pak (ZIP)"))
                    + (modelData.fileCount > 0 ? (" • " + modelData.fileCount + " files") : "")
                    + (modelData.foldersText !== "" ? (" • " + modelData.foldersText) : "")
                RowLayout {
                    spacing: 6
                    CtrlBtn {
                        text: "Inspect"
                        ghost: true
                        enabled: !BackupService.busy
                        onClicked: BackupService.inspectPak(modelData.path)
                    }
                    CtrlBtn {
                        text: (BackupService.restoringData && BackupService.activeRestorePath === modelData.path) ? "Restoring..." : "Restore"
                        ghost: true
                        enabled: !BackupService.busy && !modelData.corrupt
                        onClicked: BackupService.restoreDataBackup(modelData.path, "staged", "")
                    }
                    CtrlBtn {
                        text: "Delete"
                        ghost: true
                        enabled: !BackupService.busy
                        onClicked: BackupService.deleteBackup("data", modelData.path, false)
                    }
                }
            }
        }
        SettingRow {
            visible: BackupService.dataBackups.length === 0
            showDivider: false
            iconName: "minus"
            title: "No .pak backups in store yet"
            subtitle: "Select /home folders above and click Backup Data to save a .pak file, or import an existing .pak."
        }
    }
}
