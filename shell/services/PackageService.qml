pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    // Internal backend detection ("dnf5" | "dnf" | "pacman" | "apt" | ""); never exposed in UI
    property string backendTool: ""
    readonly property string dnfUpgradeScript: decodeURIComponent(Qt.resolvedUrl("../scripts/paithosh-dnf-upgrade.py").toString().replace(/^file:\/\//, ""))
    readonly property bool isFedora: backendTool === "dnf5" || backendTool === "dnf"
    readonly property bool isArch: backendTool === "pacman"
    readonly property bool isDebian: backendTool === "apt"
    property bool previewMode: false
    property bool checking: false
    property bool updating: false
    property int updateProgress: 0
    property int _updateStage: 0
    property bool cleaningCache: false
    property int cleanCacheProgress: 0
    property string cacheSizeText: ""
    property bool manualCheckPending: false
    property bool _verifyCheckPending: false
    property var _pendingVerifyPkgs: []
    property var packages: []
    property string lastError: ""
    property string lastCheckedText: ""

    // Auto-update schedule ("off" | "daily" | "weekly" | "monthly") & Fedora beta updates
    property string autoUpdateSchedule: "weekly"
    property bool betaUpdatesEnabled: false
    property double lastAutoUpdateMs: 0
    readonly property string settingsPath: (Quickshell.env("XDG_CONFIG_HOME") || ((Quickshell.env("HOME") || "/tmp") + "/.config")) + "/paithosh/package-settings.json"

    // Paithosh git repo updates ("main" | "release", default "main")
    readonly property string shellProjectRoot: (Quickshell.env("PAISHO_REPO_ROOT") || "").trim() || Quickshell.shellDir.replace(/\/shell\/?$/, "")
    property string shellUpdateStream: "main"
    property bool shellChecking: false
    property bool shellUpdating: false
    property bool _shellScriptRunning: false
    property bool _pendingShellReloadAfterUpdate: false
    property bool _savedWatchFiles: true
    property int shellUpdateProgress: 0
    property string shellUpdateStage: ""
    property bool shellCheckedOnce: false
    property int shellUpdateBehind: 0
    property int shellUpdateAhead: 0
    property string shellBranch: ""
    property string shellCommit: ""
    property string shellCurrentTag: ""
    property string shellTargetVersion: ""
    property string shellLatestSummary: ""
    property string shellReleaseChangelog: ""
    property var shellCommits: []
    readonly property bool canSwitchToRelease: shellUpdateStream === "release"
        && shellUpdateBehind === 0
        && shellUpdateAhead > 0
        && shellTargetVersion !== ""
    signal shellReloadRequested(bool hard, string reason, bool reloginRequired)
    signal reloginPromptRequested()
    property bool _pendingReloginAfterUpdate: false
    property string shellUpdateError: ""
    property bool shellUpdateFailed: false

    // Default Hyprland Lua config sync state
    property string hyprSyncState: "" // "synced" | "outdated" | "unmanaged" | "missing" | ""
    property string hyprSyncMessage: ""
    property string hyprSyncError: ""
    property bool hyprSyncing: false
    property var hyprModifiedFiles: []
    property string hyprDiffFile: ""
    property var hyprDiffLines: []
    property int hyprDiffAdded: 0
    property int hyprDiffDeleted: 0
    property bool hyprDiffTruncated: false
    property bool hyprDiffLoading: false
    property string hyprDiffError: ""

    // Mandatory core dependency audit (cargo, hyprcursor, Cairo/Rsvg, etc.)
    property var missingCoreDeps: []
    property string missingCorePkgs: ""
    property bool installingDeps: false
    property bool buildingCoreBackends: false
    property string depsError: ""

    // Optional OpenTabletDriver add-on (never installed automatically)
    property bool otdInstalled: false
    property string otdCurrentVersion: ""
    property string otdLatestVersion: ""
    property bool otdUpdateAvailable: false
    property bool otdChecking: false
    property bool otdBusy: false
    property string otdError: ""
    property string otdUnsupportedNote: ""

    // Concise status bar event state (never uses notification popup)
    property bool statusEventOpen: false
    property string statusEventText: ""
    property string statusEventKind: "info" // "info" | "ok" | "danger"
    readonly property string activeOpText: {
        if (backingUpBeforeUpdate) return "Pre-update snapshot...";
        if (updating) return "Updating " + selectedCount + (selectedCount === 1 ? " pkg" : " pkgs") + (updateProgress > 0 ? (" " + updateProgress + "%") : "...");
        if (cleaningCache) return "Cleaning cache... " + cleanCacheProgress + "%";
        if (shellUpdating) return (shellUpdateStage !== "" ? shellUpdateStage : "Updating shell...") + (shellUpdateProgress > 0 ? (" " + shellUpdateProgress + "%") : "");
        if (hyprSyncing) return "Syncing " + CompositorService.compositorLabel + "...";
        if (installingDeps) return "Installing required packages...";
        if (buildingCoreBackends) return "Updating core backend...";
        if (otdBusy) return otdInstalled ? "Updating tablet driver..." : "Installing tablet driver...";
        if (StorageService.activeOpText !== "") return StorageService.activeOpText;
        return "";
    }
    // -1 = no progress bar, -2 = indeterminate animated bar, 0.0..1.0 = determinate progress
    readonly property real activeOpProgress: {
        if (updating) return updateProgress > 0 ? (updateProgress / 100.0) : -2;
        if (cleaningCache) return cleanCacheProgress > 0 ? (cleanCacheProgress / 100.0) : -2;
        if (shellUpdating) return shellUpdateProgress > 0 ? (shellUpdateProgress / 100.0) : -2;
        if (backingUpBeforeUpdate || hyprSyncing || installingDeps || buildingCoreBackends || otdBusy || StorageService.activeOpText !== "") return -2;
        return -1;
    }

    // Synchronized Pre-Update System Backup state
    property bool autoBackupMajorUpdates: true
    property bool backupBeforeUpdate: false
    property bool userOverrodeBackupToggle: false
    property bool backingUpBeforeUpdate: false

    readonly property var matchedMajorPackages: {
        const re = /^(linux|linux-lts|linux-zen|kernel|kernel-core|kernel-modules|hyprland|mangowm|wlroots|mesa|systemd|glibc|nvidia|grub2|btrfs-progs|pipewire|quickshell)(-|$)/i;
        const hits = [];
        for (let i = 0; i < packages.length; ++i) {
            const pkg = packages[i];
            if (pkg.selected && re.test(pkg.name)) {
                hits.push(pkg.name);
            }
        }
        return hits;
    }
    readonly property bool isMajorUpdate: matchedMajorPackages.length > 0 || selectedCount >= 10
    readonly property string majorUpdateSummary: {
        if (matchedMajorPackages.length > 0) {
            const head = matchedMajorPackages.slice(0, 3).join(", ");
            const tail = matchedMajorPackages.length > 3 ? (" +" + (matchedMajorPackages.length - 3)) : "";
            return "Core packages: " + head + tail;
        }
        if (selectedCount >= 10) {
            return "Large update (" + selectedCount + " packages)";
        }
        return "";
    }

    Connections {
        target: BackupService
        function onStatusEventRequested(msg, kind, autoHide) {
            root.triggerStatusEvent(msg, kind, autoHide);
        }
    }

    Connections {
        target: StorageService
        function onStatusEventRequested(msg, kind, autoHide) {
            root.triggerStatusEvent(msg, kind, autoHide);
        }
    }

    readonly property int updateCount: packages.length
    readonly property int selectedCount: {
        let c = 0;
        for (let i = 0; i < packages.length; ++i) {
            if (packages[i].selected) c++;
        }
        return c;
    }

    function triggerStatusEvent(msg, kind, autoHide) {
        statusEventText = msg;
        statusEventKind = kind || "info";
        statusEventOpen = true;
        if (autoHide) {
            statusEventTimer.restart();
        } else {
            statusEventTimer.stop();
        }
    }

    function dismissStatusEvent() {
        statusEventTimer.stop();
        statusEventOpen = false;
    }

    function syncBackupRecommendation() {
        if (!userOverrodeBackupToggle && autoBackupMajorUpdates) {
            backupBeforeUpdate = isMajorUpdate;
        }
    }

    function setBackupBeforeUpdate(val) {
        userOverrodeBackupToggle = true;
        backupBeforeUpdate = !!val;
    }

    function setAutoBackupMajorUpdates(val) {
        autoBackupMajorUpdates = !!val;
        userOverrodeBackupToggle = false;
        syncBackupRecommendation();
        saveSettings();
    }

    function scheduleIntervalMs(schedule) {
        if (schedule === "daily") return 86400000;
        if (schedule === "weekly") return 604800000;
        if (schedule === "monthly") return 2592000000;
        return 0;
    }

    function saveSettings() {
        const payload = JSON.stringify({
            autoUpdateSchedule: autoUpdateSchedule,
            betaUpdatesEnabled: betaUpdatesEnabled,
            lastAutoUpdateMs: lastAutoUpdateMs,
            autoBackupMajorUpdates: autoBackupMajorUpdates,
            shellUpdateStream: shellUpdateStream
        });
        saveSettingsProc.command = [
            "sh", "-c",
            'd=$(dirname "$1"); mkdir -p "$d" && tmp="$1.tmp.$$" && printf "%s" "$2" > "$tmp" && mv -f "$tmp" "$1"',
            "_", settingsPath, payload
        ];
        saveSettingsProc.running = false;
        saveSettingsProc.running = true;
    }

    function setShellUpdateStream(stream) {
        const next = (stream === "release") ? "release" : "main";
        if (shellUpdateStream === next) return;
        shellUpdateStream = next;
        shellUpdateBehind = 0;
        shellUpdateAhead = 0;
        shellTargetVersion = "";
        shellLatestSummary = "";
        shellReleaseChangelog = "";
        shellCommits = [];
        shellUpdateError = "";
        saveSettings();
        checkShellUpdate();
    }

    function setAutoUpdateSchedule(schedule) {
        const valid = ["off", "daily", "weekly", "monthly"];
        const next = valid.indexOf(schedule) !== -1 ? schedule : "weekly";
        if (autoUpdateSchedule === next) return;
        autoUpdateSchedule = next;
        saveSettings();
    }

    function setBetaUpdatesEnabled(val) {
        const next = !!val;
        if (betaUpdatesEnabled === next) return;
        betaUpdatesEnabled = next;
        saveSettings();
        if (isFedora) {
            checkUpdates(false);
        }
    }

    function maybeRunScheduledUpdate() {
        const interval = scheduleIntervalMs(autoUpdateSchedule);
        if (interval <= 0) return false;
        const now = Date.now();
        if (lastAutoUpdateMs > 0 && (now - lastAutoUpdateMs) < interval) return false;
        if (updating || checking || backingUpBeforeUpdate) return false;
        lastAutoUpdateMs = now;
        saveSettings();
        checkUpdates(true);
        return true;
    }

    function checkUpdates(isManual) {
        if (checking || updating || backingUpBeforeUpdate) return;
        manualCheckPending = !!isManual;
        checking = true;
        lastError = "";
        checkProc.outBuf = "";
        checkProc.errBuf = "";
        checkProc._stdoutDone = false;
        checkProc._stderrDone = false;
        checkProc._exited = false;
        checkProc._exitCode = -1;
        checkProc.running = false;
        checkProc.running = true;
    }

    function togglePackage(idx) {
        if (idx < 0 || idx >= packages.length || updating || backingUpBeforeUpdate) return;
        const next = packages.slice();
        const item = Object.assign({}, next[idx]);
        item.selected = !item.selected;
        next[idx] = item;
        packages = next;
        syncBackupRecommendation();
    }

    function setAllSelected(selected) {
        if (updating || backingUpBeforeUpdate || packages.length === 0) return;
        const next = [];
        for (let i = 0; i < packages.length; ++i) {
            const item = Object.assign({}, packages[i]);
            item.selected = !!selected;
            next.push(item);
        }
        packages = next;
        syncBackupRecommendation();
    }

    function parseUpdateProgressLine(line) {
        const s = String(line || "");
        if (!s) return;
        if (s.startsWith("STEP|pkg_upgrade|")) {
            updateProgress = Math.max(updateProgress, 20);
            return;
        }
        if (/Running transaction|Preparing|Upgrading\s*:|Installing\s*:|Unpacking/i.test(s)) {
            _updateStage = 1;
            updateProgress = Math.max(updateProgress, 55);
        }
        const m = s.match(/\[\s*(\d+)\s*\/\s*(\d+)\s*\]/);
        if (m) {
            const cur = Number(m[1]), tot = Math.max(1, Number(m[2]));
            const frac = Math.min(1, cur / tot);
            const pct = _updateStage >= 1 ? Math.round(55 + frac * 40) : Math.round(20 + frac * 35);
            updateProgress = Math.max(updateProgress, pct);
        } else if (/Complete!|Packages upgraded cleanly/i.test(s)) {
            updateProgress = Math.max(updateProgress, 96);
        }
    }

    function _finishInstall(ok, parsed, errMsg) {
        root.backingUpBeforeUpdate = false;
        root.updating = false;
        root._updateStage = 0;
        BackupService.refreshAll();
        if (ok && (!parsed || parsed.ok !== false)) {
            root.updateProgress = 100;
            root.userOverrodeBackupToggle = false;
            root.lastError = "";
            root._verifyCheckPending = true;
            root.triggerStatusEvent("Verifying updated packages...", "info", false);
            root.checkUpdates(false);
        } else {
            root.updateProgress = 0;
            root._verifyCheckPending = false;
            root._pendingVerifyPkgs = [];
            const msg = BackupService.cleanErrorMessage(parsed, errMsg, "Authentication cancelled or update failed");
            root.lastError = msg;
            root.triggerStatusEvent("Update failed", "danger", true);
        }
    }

    function installSelected() {
        if (updating || checking || backingUpBeforeUpdate || selectedCount === 0) return;
        if (backendTool === "") {
            if (!previewMode) {
                lastError = "No supported package manager detected";
                return;
            }
            if (backupBeforeUpdate) {
                backingUpBeforeUpdate = true;
                lastError = "";
                const reason = isMajorUpdate
                    ? ("Pre-update (" + majorUpdateSummary + ")")
                    : ("Pre-update (" + selectedCount + (selectedCount === 1 ? " pkg)" : " pkgs)"));
                BackupService.createSystemBackup(reason, true, function(ok) {
                    root.backingUpBeforeUpdate = false;
                    if (!ok) {
                        root.lastError = "Pre-update system backup failed";
                        root.triggerStatusEvent("Pre-update backup failed", "danger", true);
                        return;
                    }
                    root.updating = true;
                    previewInstallTimer.restart();
                });
                return;
            }
            updating = true;
            previewInstallTimer.restart();
            return;
        }

        const pkgRe = /^[a-zA-Z0-9][a-zA-Z0-9._+:~-]*$/;
        const selectedIds = [];
        const selectedObjs = [];
        const unselectedNames = [];
        for (let i = 0; i < packages.length; ++i) {
            const p = packages[i];
            if (p.selected) {
                if (pkgRe.test(String(p.id || ""))) {
                    selectedIds.push(p.id);
                    selectedObjs.push({ id: p.id, name: p.name, oldVersion: p.oldVersion, newVersion: p.newVersion });
                }
            } else if (pkgRe.test(String(p.name || ""))) {
                unselectedNames.push(p.name);
            }
        }
        if (selectedIds.length === 0) {
            lastError = "No valid package IDs selected";
            return;
        }
        const allSelected = selectedIds.length === packages.length;
        const useBeta = (betaUpdatesEnabled && isFedora) ? "1" : "0";
        const ignoreCsv = isArch ? unselectedNames.join(",") : "";
        _pendingVerifyPkgs = selectedObjs;
        _verifyCheckPending = false;
        updateProgress = backupBeforeUpdate ? 5 : 10;
        _updateStage = 0;
        lastError = "";

        if (backupBeforeUpdate) {
            const reason = (isMajorUpdate
                ? ("Pre-update (" + majorUpdateSummary + ")")
                : ("Pre-update (" + selectedCount + (selectedCount === 1 ? " pkg)" : " pkgs)")))
                .replace(/[\r\n|"]/g, " ").trim();
            const sysId = "paithosh-sys-" + Qt.formatDateTime(new Date(), "yyyy-MM-dd_HH-mm-ss");
            const withBtrfs = (BackupService.isBtrfsRoot && BackupService.useBtrfsSnapshot) ? "1" : "0";
            const stepsAcc = [];
            BackupService.lastAuditSteps = [];
            backingUpBeforeUpdate = true;

            const argv = [
                BackupService.btrfsScript, "pre-update",
                "--id", sysId,
                "--reason", reason,
                "--sys-dir", BackupService.systemBackupDir,
                "--home-dir", BackupService.homeDir,
                "--with-btrfs", withBtrfs,
                "--tool", backendTool,
                "--all", allSelected ? "1" : "0",
                "--beta", useBeta,
                "--ignore", ignoreCsv,
                "--"
            ].concat(selectedIds);

            const backupDesc = (withBtrfs === "1")
                ? ("Creates a verified Btrfs snapshot (" + sysId + ") before upgrading " + selectedCount + " package(s). Upgrade aborts if snapshot fails.")
                : ("Creates a system state archive (" + sysId + ") before upgrading " + selectedCount + " package(s).");

            BackupService.runPrivileged(
                "Pre-Update Snapshot & Upgrade",
                backupDesc,
                "Backup & Update",
                argv,
                (ok, parsed, out, err) => root._finishInstall(ok, parsed, err),
                (line) => {
                    BackupService.parseStepLine(line, stepsAcc);
                    if (line.startsWith("STEP|pkg_upgrade|")) {
                        root.backingUpBeforeUpdate = false;
                        root.updating = true;
                    }
                    root.parseUpdateProgressLine(line);
                }
            );
            return;
        }

        if (isFedora) {
            const dnfArgv = [
                "python3", dnfUpgradeScript,
                "--tool", backendTool,
                "--all", allSelected ? "1" : "0",
                "--beta", useBeta
            ].concat(allSelected ? [] : ["--"].concat(selectedIds));
            updating = true;
            BackupService.runPrivileged(
                "System Package Upgrade",
                "Authorize upgrading " + selectedCount + " selected package(s) using " + backendTool + ".",
                "Install Updates",
                dnfArgv,
                (ok, parsed, out, err) => root._finishInstall(ok, parsed, err),
                (line) => root.parseUpdateProgressLine(line)
            );
            return;
        }

        const script = [
            'TOOL="$1"; ALL="$2"; USE_BETA="$3"; IGNORE_CSV="$4"; shift 4',
            'if [ "$TOOL" = "pacman" ]; then',
            '    if [ -n "$IGNORE_CSV" ]; then exec pacman -Syu --noconfirm --ignore "$IGNORE_CSV"; else exec pacman -Syu --noconfirm; fi',
            'elif [ "$TOOL" = "apt" ]; then',
            '    export DEBIAN_FRONTEND=noninteractive',
            '    apt-get update || exit $?',
            '    if [ "$ALL" = "1" ]; then exec apt-get upgrade -y; else exec apt-get install -y --only-upgrade -- "$@"; fi',
            'fi',
            'exit 1'
        ].join("\n");
        updating = true;
        BackupService.runPrivileged(
            "System Package Upgrade",
            "Authorize upgrading " + selectedCount + " selected package(s) using " + backendTool + ".",
            "Install Updates",
            ["sh", "-c", script, "_", backendTool, allSelected ? "1" : "0", useBeta, ignoreCsv].concat(selectedIds),
            (ok, parsed, out, err) => root._finishInstall(ok, parsed, err),
            (line) => root.parseUpdateProgressLine(line)
        );
    }

    function refreshCacheSize() {
        if (backendTool === "") {
            if (previewMode && cacheSizeText === "") cacheSizeText = "1.2 GB";
            else if (!previewMode) cacheSizeText = "";
            return;
        }
        const script = [
            'TOOL="$1"',
            'if [ "$TOOL" = "pacman" ]; then',
            '    DIR="/var/cache/pacman/pkg"',
            'elif [ "$TOOL" = "dnf5" ]; then',
            '    DIR="/var/cache/libdnf5"',
            '    [ -d "$DIR" ] || DIR="/var/cache/dnf"',
            'elif [ "$TOOL" = "dnf" ]; then',
            '    DIR="/var/cache/dnf"',
            'elif [ "$TOOL" = "apt" ]; then',
            '    DIR="/var/cache/apt/archives"',
            'else',
            '    exit 0',
            'fi',
            'if [ -d "$DIR" ]; then',
            '    du -sh "$DIR" 2>/dev/null | awk \'{print $1}\'',
            'else',
            '    echo "0B"',
            'fi'
        ].join("\n");
        cacheSizeProc.command = ["sh", "-c", script, "_", backendTool];
        cacheSizeProc.running = false;
        cacheSizeProc.running = true;
    }

    function cleanCache() {
        if (checking || updating || backingUpBeforeUpdate || cleaningCache) return;
        cleanCacheProgress = 0;
        if (backendTool === "") {
            if (!previewMode) {
                lastError = "No supported package backend";
                return;
            }
            cleaningCache = true;
            cleanCacheProgressTimer.restart();
            previewCleanCacheTimer.restart();
            return;
        }
        let targetCmd = [];
        if (backendTool === "dnf5" || backendTool === "dnf") {
            targetCmd = [backendTool, "clean", "all"];
        } else if (backendTool === "pacman") {
            targetCmd = ["pacman", "-Sc", "--noconfirm"];
        } else if (backendTool === "apt") {
            targetCmd = ["apt-get", "clean"];
        } else {
            lastError = "No supported package backend";
            return;
        }
        lastError = "";
        cleaningCache = true;
        cleanCacheProgressTimer.restart();
        BackupService.runPrivileged(
            "Clean Package Cache",
            "Remove cached package manager files using " + backendTool + ".",
            "Clean Cache",
            targetCmd,
            (ok, parsed, out, err) => {
                cleanCacheProgressTimer.stop();
                root.cleaningCache = false;
                root.refreshCacheSize();
                if (ok) {
                    root.cleanCacheProgress = 100;
                    root.lastError = "";
                    root.triggerStatusEvent("Package cache cleaned (100%)", "ok", true);
                } else {
                    root.cleanCacheProgress = 0;
                    const msg = BackupService.cleanErrorMessage(parsed, err, "Authentication cancelled or cache clean failed");
                    root.lastError = msg;
                    root.triggerStatusEvent("Cache clean failed", "danger", true);
                }
            }
        );
    }

    function triggerPreviewUpdates(count) {
        previewMode = true;
        const n = (typeof count === "number") ? count : 4;
        if (n <= 0) {
            packages = [];
            userOverrodeBackupToggle = false;
            syncBackupRecommendation();
            lastError = "";
            lastCheckedText = Qt.formatTime(new Date(), "hh:mm");
            triggerStatusEvent("System up to date", "ok", true);
            return;
        }
        const sample = [
            { id: "hyprland", name: "hyprland", oldVersion: "0.45.0-1", newVersion: "0.45.2-1", selected: true },
            { id: "linux", name: "linux", oldVersion: "6.11.8-1", newVersion: "6.11.9-1", selected: true },
            { id: "mesa", name: "mesa", oldVersion: "24.2.6-1", newVersion: "24.2.7-1", selected: true },
            { id: "pipewire", name: "pipewire", oldVersion: "1.2.5-1", newVersion: "1.2.6-1", selected: true }
        ];
        packages = sample.slice(0, Math.min(n, sample.length));
        userOverrodeBackupToggle = false;
        syncBackupRecommendation();
        lastError = "";
        lastCheckedText = Qt.formatTime(new Date(), "hh:mm");
        triggerStatusEvent(packages.length + (packages.length === 1 ? " update ready" : " updates ready"), "info", true);
    }

    Timer {
        id: statusEventTimer
        interval: 5000
        repeat: false
        onTriggered: root.statusEventOpen = false
    }

    Timer {
        id: startupTimer
        interval: 3500
        running: true
        repeat: false
        onTriggered: {
            BackupService.refreshSystemBackups();
            root.checkUpdates(false);
            root.checkShellUpdate();
            if (BackendService.ready) root.checkHyprSyncStatus();
        }
    }

    Timer {
        id: periodicTimer
        interval: 1800000
        running: true
        repeat: true
        onTriggered: {
            if (!root.maybeRunScheduledUpdate()) {
                root.checkUpdates(false);
            }
            root.checkShellUpdate();
        }
    }

    FileView {
        id: settingsFile
        path: root.settingsPath
        preload: true
        onLoaded: {
            try {
                const parsed = JSON.parse(text());
                if (parsed && typeof parsed === "object") {
                    if (typeof parsed.autoUpdateSchedule === "string") {
                        const valid = ["off", "daily", "weekly", "monthly"];
                        if (valid.indexOf(parsed.autoUpdateSchedule) !== -1) {
                            root.autoUpdateSchedule = parsed.autoUpdateSchedule;
                        }
                    }
                    if (typeof parsed.betaUpdatesEnabled === "boolean") {
                        root.betaUpdatesEnabled = parsed.betaUpdatesEnabled;
                    }
                    if (typeof parsed.lastAutoUpdateMs === "number") {
                        root.lastAutoUpdateMs = parsed.lastAutoUpdateMs;
                    }
                    if (typeof parsed.autoBackupMajorUpdates === "boolean") {
                        root.autoBackupMajorUpdates = parsed.autoBackupMajorUpdates;
                        root.syncBackupRecommendation();
                    }
                    if (parsed.shellUpdateStream === "main" || parsed.shellUpdateStream === "release") {
                        root.shellUpdateStream = parsed.shellUpdateStream;
                    }
                }
            } catch (e) {}
        }
    }

    Process {
        id: saveSettingsProc
    }

    Timer {
        id: previewInstallTimer
        interval: 1200
        repeat: false
        onTriggered: {
            const remaining = [];
            for (let i = 0; i < root.packages.length; ++i) {
                if (!root.packages[i].selected) remaining.push(root.packages[i]);
            }
            root.packages = remaining;
            root.userOverrodeBackupToggle = false;
            root.syncBackupRecommendation();
            root.updating = false;
            root.lastCheckedText = Qt.formatTime(new Date(), "hh:mm");
            BackupService.refreshAll();
            root.triggerStatusEvent(remaining.length === 0 ? "Updates installed" : (remaining.length + " updates left"), "ok", true);
        }
    }

    Process {
        id: checkProc
        property string outBuf: ""
        property string errBuf: ""
        property bool _stdoutDone: false
        property bool _stderrDone: false
        property bool _exited: false
        property int _exitCode: -1

        function tryFinish() {
            if (!_stdoutDone || !_stderrDone || !_exited) return;
            _exited = false;
            const lines = (outBuf || "").trim().split("\n");
            const parsed = [];
            let errMsg = "";
            for (let i = 0; i < lines.length; ++i) {
                const line = lines[i].trim();
                if (!line) continue;
                const parts = line.split("|");
                if (parts[0] === "BACKEND" && parts.length >= 2) {
                    root.backendTool = parts[1];
                    root.previewMode = false;
                } else if (parts[0] === "PKG" && parts.length >= 5) {
                    parsed.push({
                        name: parts[1],
                        oldVersion: parts[2],
                        newVersion: parts[3],
                        id: parts[4],
                        selected: true
                    });
                } else if (parts[0] === "ERR" && parts.length >= 2) {
                    errMsg = parts.slice(1).join("|");
                }
            }
            if (_exitCode !== 0 && errMsg === "") {
                const fb = root.extractShellError(errBuf);
                errMsg = fb !== "" ? fb : ("Update check failed (exit " + _exitCode + ")");
            }

            root.checking = false;
            root.lastCheckedText = Qt.formatTime(new Date(), "hh:mm");

            const wasVerify = root._verifyCheckPending;
            const verifyReq = root._pendingVerifyPkgs.slice();
            root._verifyCheckPending = false;
            root._pendingVerifyPkgs = [];
            if (wasVerify) root.updateProgress = 0;
            if (wasVerify || root.manualCheckPending) root.refreshCacheSize();

            if (errMsg !== "") {
                root.lastError = wasVerify ? ("Post-update verification failed: " + errMsg) : errMsg;
                if (wasVerify) {
                    root.triggerStatusEvent("Verification failed", "danger", true);
                } else if (root.manualCheckPending) {
                    root.triggerStatusEvent("Update check failed", "danger", true);
                }
            } else {
                const prevCount = root.packages.length;
                root.packages = parsed;
                root.userOverrodeBackupToggle = false;
                root.syncBackupRecommendation();

                if (wasVerify) {
                    const byId = {};
                    const byName = {};
                    for (let j = 0; j < parsed.length; ++j) {
                        byId[parsed[j].id] = parsed[j];
                        byName[parsed[j].name] = parsed[j];
                    }
                    const unverified = [];
                    for (let j = 0; j < verifyReq.length; ++j) {
                        const r = verifyReq[j];
                        const still = byId[r.id] || byName[r.name];
                        if (still && (still.oldVersion === r.oldVersion || (r.oldVersion === "" && still.newVersion === r.newVersion))) {
                            unverified.push(r.name);
                        }
                    }
                    if (unverified.length > 0) {
                        const head = unverified.slice(0, 4).join(", ");
                        const tail = unverified.length > 4 ? (" +" + (unverified.length - 4)) : "";
                        root.lastError = "Verification failed: " + unverified.length + " package(s) not upgraded (" + head + tail + ")";
                        root.triggerStatusEvent("Partial update (" + unverified.length + " skipped)", "warn", true);
                    } else {
                        root.lastError = "";
                        root.triggerStatusEvent(parsed.length === 0 ? "Updates installed" : (parsed.length + (parsed.length === 1 ? " update left" : " updates left")), "ok", true);
                    }
                } else {
                    root.lastError = "";
                    if (parsed.length > 0 && (parsed.length !== prevCount || root.manualCheckPending)) {
                        root.triggerStatusEvent(parsed.length + (parsed.length === 1 ? " update ready" : " updates ready"), "info", true);
                    } else if (parsed.length === 0 && root.manualCheckPending) {
                        root.triggerStatusEvent("System up to date", "ok", true);
                    }
                }
            }
            root.manualCheckPending = false;
        }

        command: [
            "sh", "-c",
            [
                'if command -v dnf5 >/dev/null 2>&1; then',
                '    echo "BACKEND|dnf5"',
                '    python3 "$3" --check --tool dnf5 --beta "$1" --manual "$2"',
                '    exit $?',
                'elif command -v dnf >/dev/null 2>&1; then',
                '    echo "BACKEND|dnf"',
                '    python3 "$3" --check --tool dnf --beta "$1" --manual "$2"',
                '    exit $?',
                'elif command -v pacman >/dev/null 2>&1; then',
                '    echo "BACKEND|pacman"',
                '    if command -v checkupdates >/dev/null 2>&1; then',
                '        ERR_FILE=$(mktemp)',
                '        OUT=$(checkupdates 2>"$ERR_FILE"); RC=$?',
                '        ERR_TXT=$(tr "\\r\\n" "  " < "$ERR_FILE" | sed "s/[[:space:]]*$//")',
                '        rm -f "$ERR_FILE"',
                '        if [ $RC -eq 2 ]; then exit 0; fi',
                '        if [ $RC -ne 0 ]; then echo "ERR|${ERR_TXT:-Unable to check for updates}"; exit 1; fi',
                '    else',
                '        OUT=$(pacman -Qu 2>/dev/null); RC=$?',
                '        if [ $RC -ne 0 ] && [ -z "$OUT" ]; then exit 0; fi',
                '    fi',
                '    printf "%s\\n" "$OUT" | while IFS= read -r line; do',
                '        case "$line" in *"[ignored]"*) continue ;; esac',
                '        set -f; set -- $line; set +f',
                '        [ $# -lt 4 ] && continue',
                '        printf "PKG|%s|%s|%s|%s\\n" "$1" "$2" "$4" "$1"',
                '    done',
                '    exit 0',
                'elif command -v apt-get >/dev/null 2>&1 && command -v apt >/dev/null 2>&1; then',
                '    echo "BACKEND|apt"',
                '    OUT=$(LANGUAGE=C LC_ALL=C apt list --upgradable 2>/dev/null); RC=$?',
                '    if [ $RC -ne 0 ]; then echo "ERR|Unable to check for apt updates"; exit 1; fi',
                '    printf "%s\\n" "$OUT" | python3 -c \'import re, sys\nfor ln in sys.stdin:\n    m = re.match(r"^([^/\\s]+)/\\S+\\s+(\\S+)\\s+\\S+\\s+\\[upgradable from:\\s*([^\\]]+)\\]", ln.strip())\n    if m: print(f"PKG|{m.group(1)}|{m.group(3).strip()}|{m.group(2)}|{m.group(1)}")\'',
                '    exit 0',
                'else',
                '    echo "ERR|No supported package system found"',
                '    exit 1',
                'fi'
            ].join("\n"),
            "_",
            root.betaUpdatesEnabled ? "1" : "0",
            root.manualCheckPending ? "1" : "0",
            root.shellProjectRoot + "/shell/scripts/paithosh-dnf-upgrade.py"
        ]

        stdout: StdioCollector {
            onStreamFinished: {
                checkProc.outBuf = text || "";
                checkProc._stdoutDone = true;
                checkProc.tryFinish();
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                checkProc.errBuf = text || "";
                checkProc._stderrDone = true;
                checkProc.tryFinish();
            }
        }
        onExited: function(exitCode) {
            checkProc._exitCode = exitCode;
            checkProc._exited = true;
            checkProc.tryFinish();
        }
    }

    Timer {
        id: cleanCacheProgressTimer
        interval: 250
        repeat: true
        onTriggered: {
            if (!root.cleaningCache) {
                stop();
                return;
            }
            if (root.cleanCacheProgress < 99) {
                const step = root.cleanCacheProgress < 50 ? 5 : (root.cleanCacheProgress < 80 ? 2 : 1);
                root.cleanCacheProgress = Math.min(99, root.cleanCacheProgress + step);
            }
        }
    }

    Timer {
        id: previewCleanCacheTimer
        interval: 1200
        repeat: false
        onTriggered: {
            cleanCacheProgressTimer.stop();
            root.cleanCacheProgress = 100;
            root.cleaningCache = false;
            root.cacheSizeText = "0 B";
            root.lastError = "";
            root.triggerStatusEvent("Package cache cleaned (100%)", "ok", true);
        }
    }

    Process {
        id: cacheSizeProc
        stdout: StdioCollector {
            onStreamFinished: {
                const val = text.trim();
                if (val !== "") root.cacheSizeText = val;
            }
        }
    }

    function extractShellError(raw) {
        const lines = (raw || "").split("\n").map(s => s.trim()).filter(s => s.length > 0);
        if (lines.length === 0) return "";
        const filtered = lines.filter(ln => !/^From\s+/i.test(ln) && !/^hint:/i.test(ln) && !/^[0-9a-f]+\.\.[0-9a-f]+\s+/i.test(ln));
        const pool = filtered.length > 0 ? filtered : lines;
        for (let i = 0; i < pool.length; ++i) {
            if (/^(fatal:|error:|\[paithosh\])/i.test(pool[i])) {
                return pool[i];
            }
        }
        return pool[pool.length - 1];
    }

    function checkShellUpdate() {
        if (shellChecking || shellUpdating) return;
        shellChecking = true;
        shellCheckedOnce = true;
        shellUpdateError = "";
        shellCheckProc.outBuf = "";
        shellCheckProc.errBuf = "";
        shellCheckProc._stdoutDone = false;
        shellCheckProc._stderrDone = false;
        shellCheckProc._exited = false;
        shellCheckProc._exitCode = -1;
        shellCheckProc.running = false;
        shellCheckProc.running = true;
    }

    function _restoreWatchFiles() {
        Quickshell.watchFiles = root._savedWatchFiles;
    }

    function _finishShellUpdate(ok, errMsg, shouldReload, reloadDelayMs, statusMsg, statusKind) {
        root.shellUpdating = false;
        if (ok) {
            root.shellUpdateProgress = 100;
            root.shellUpdateStage = shouldReload ? "Reloading Paithosh..." : "";
            root.shellUpdateError = "";
            root.shellUpdateFailed = false;
            if (statusMsg) root.triggerStatusEvent(statusMsg, statusKind || "ok", true);
            if (shouldReload) {
                root._pendingShellReloadAfterUpdate = false;
                shellReloadTimer.interval = reloadDelayMs || 400;
                shellReloadTimer.restart();
            } else {
                root._restoreWatchFiles();
                if (root._pendingReloginAfterUpdate) {
                    root._pendingReloginAfterUpdate = false;
                    root.reloginPromptRequested();
                }
            }
        } else {
            root.shellUpdateProgress = 0;
            root.shellUpdateStage = "";
            root.shellUpdateError = errMsg || "Shell update failed";
            root.shellUpdateFailed = true;
            root._restoreWatchFiles();
            root.triggerStatusEvent(statusMsg || "Shell update failed", statusKind || "danger", true);
        }
    }

    function reloadUpdatedShell() {
        if (shellUpdating || buildingCoreBackends || installingDeps) return;
        root._pendingShellReloadAfterUpdate = false;
        shellReloadTimer.interval = 80;
        shellReloadTimer.restart();
    }

    function forceUpdateShell() {
        if (shellChecking || shellUpdating || hyprSyncing || installingDeps || buildingCoreBackends) return;
        shellUpdateFailed = false;
        shellUpdateError = "";
        triggerStatusEvent("Launching Paithosh Installer (Force Update)...", "warn", true);
        Quickshell.execDetached([
            "bash", "-c",
            "export PAITHOSH_NO_TTY_REATTACH=1 PAITHOSH_INSTALL_DIR=\"$1\"; " +
            "if tmp=\"$(mktemp /tmp/paithosh-install.XXXXXX.sh)\" && curl -fsSL https://raw.githubusercontent.com/paithon5959/paithosh/master/install.sh -o \"$tmp\"; then " +
            "  bash \"$tmp\" --gui; rc=$?; rm -f \"$tmp\"; exit $rc; " +
            "else rm -f \"${tmp:-}\"; exec bash \"$1/install.sh\" --gui; fi",
            "_", root.shellProjectRoot
        ]);
    }

    function updateShell() {
        if (shellChecking || shellUpdating || hyprSyncing || installingDeps || buildingCoreBackends) return;
        shellUpdateFailed = false;

        // If no git update or release rollback is pending, only check deps / sync native binaries
        if (shellUpdateBehind === 0 && !canSwitchToRelease) {
            shellUpdating = true;
            shellUpdateProgress = 15;
            shellUpdateStage = "Checking dependencies...";
            shellUpdateError = "";
            triggerStatusEvent("Syncing Paithosh backends...", "info", false);
            const paishoWasStale = BackendService.paishoNeedsRebuild;
            checkRequiredDeps((hasMissing) => {
                if (hasMissing) {
                    root.shellUpdateProgress = 45;
                    root.shellUpdateStage = "Installing required packages (" + root.missingCorePkgs + ")...";
                    root.installMissingCoreDeps((ok) => {
                        if (!ok) {
                            root._finishShellUpdate(false, root.depsError || "Failed to install required dependencies", false, 0, "Required packages failed", "danger");
                            return;
                        }
                        if (paishoWasStale) root._pendingReloginAfterUpdate = true;
                        const needReload = root._pendingShellReloadAfterUpdate;
                        root._finishShellUpdate(true, "", needReload, 400, needReload ? "Paithosh updated — reloading..." : "Core backends ready", "ok");
                    });
                } else {
                    root.shellUpdateProgress = 65;
                    root.shellUpdateStage = "Updating core backends...";
                    root.ensureNativeBackends((buildOk, buildErr) => {
                        if (!buildOk) {
                            root._finishShellUpdate(false, buildErr || "Failed to update core backends", false, 0, "Backend update failed", "danger");
                            return;
                        }
                        if (paishoWasStale) root._pendingReloginAfterUpdate = true;
                        const needReload = root._pendingShellReloadAfterUpdate;
                        root._finishShellUpdate(true, "", needReload, 400, needReload ? "Paithosh updated — reloading..." : "Core backends updated", "ok");
                    });
                }
            });
            return;
        }

        // Disable Quickshell live file watcher before git modifies QML files so cargo build is never killed mid-flight
        _savedWatchFiles = Quickshell.watchFiles;
        Quickshell.watchFiles = false;

        shellUpdating = true;
        _shellScriptRunning = true;
        shellUpdateProgress = 5;
        shellUpdateStage = "Checking repository...";
        shellUpdateError = "";
        shellUpdateProc.outBuf = "";
        shellUpdateProc.errBuf = "";
        shellUpdateProc._stderrDone = false;
        shellUpdateProc._stdoutEndSeen = false;
        shellUpdateProc._waitStdoutRetried = false;
        shellUpdateProc._exited = false;
        shellUpdateProc._exitCode = -1;
        triggerStatusEvent("Updating Paithosh...", "info", false);
        shellUpdateProc.running = false;
        shellUpdateProc.running = true;
    }

    function checkHyprSyncStatus() {
        if (hyprSyncStatusProc.running || hyprSyncing) return;
        hyprSyncStatusProc.outBuf = "";
        hyprSyncStatusProc.errBuf = "";
        hyprSyncStatusProc._stdoutDone = false;
        hyprSyncStatusProc._stderrDone = false;
        hyprSyncStatusProc._exited = false;
        hyprSyncStatusProc._exitCode = -1;
        hyprSyncStatusProc.running = true;
    }

    function syncHyprConfig(mode) {
        if (hyprSyncing || shellUpdating || buildingCoreBackends) return;
        const syncMode = (mode === "update") ? "update" : "replace";
        hyprSyncing = true;
        hyprSyncError = "";
        hyprSyncProc.outBuf = "";
        hyprSyncProc.errBuf = "";
        hyprSyncProc._stdoutDone = false;
        hyprSyncProc._stderrDone = false;
        hyprSyncProc._exited = false;
        hyprSyncProc._exitCode = -1;
        if (CompositorService.isMango) {
            hyprSyncProc.command = [
                "bash", root.shellProjectRoot + "/installer/lib/wm/mangowm.sh",
                "sync", syncMode, "--repo-root", root.shellProjectRoot
            ];
            triggerStatusEvent(syncMode === "update" ? ("Updating " + CompositorService.compositorLabel + " config...") : ("Syncing " + CompositorService.compositorLabel + " defaults..."), "info", false);
        } else {
            hyprSyncProc.command = [
                "bash", root.shellProjectRoot + "/installer/lib/sync-hypr.sh",
                "--repo-root", root.shellProjectRoot,
                "--mode", syncMode
            ];
            triggerStatusEvent(syncMode === "update" ? "Updating Hyprland config..." : "Syncing Hyprland defaults...", "info", false);
        }
        hyprSyncProc.running = false;
        hyprSyncProc.running = true;
    }

    function installCompositor(wmId) {
        const clean = String(wmId || "").trim().toLowerCase();
        if (clean !== "hyprland" && clean !== "mangowm") return;
        if (installingDeps || buildingCoreBackends || shellUpdating) return;
        installingDeps = true;
        depsError = "";
        const auditP = root.shellProjectRoot + "/installer/lib/audit.sh";
        const applyP = root.shellProjectRoot + "/installer/lib/apply.sh";
        const cmdScript =
            'set -e; ' +
            'AUDIT=$(bash "$1" --json --wm "$3" </dev/null); ' +
            'PKGS=$(python3 -c \'import json,sys; d=json.loads(sys.argv[1]); print(",".join(p["pkg"] for p in d["packages"] if not p["installed"] and (p.get("required") or p.get("group")=="core") and p.get("pkg")))\' "$AUDIT" </dev/null); ' +
            'exec bash "$2" --wm "$3" --packages "$PKGS" --sync-wm true --autostart true --setup-portals true --install-sddm false --install-paisho false --sudo-stdin';
        triggerStatusEvent("Installing " + clean + "...", "info", false);
        BackupService.runPrivileged(
            "Install " + clean,
            "Install required packages and configure " + clean + " session.",
            "Install " + clean,
            ["bash", "-c", cmdScript, "sh", auditP, applyP, clean],
            (ok, parsed, out, err) => {
                root.installingDeps = false;
                if (ok) {
                    root.depsError = "";
                    root.triggerStatusEvent("Installed " + clean, "ok", true);
                    CompositorService.refreshInstalledCompositors();
                    root.checkRequiredDeps();
                } else {
                    const msg = BackupService.cleanErrorMessage(parsed, err, "Authentication cancelled or " + clean + " install failed");
                    root.depsError = msg;
                    root.triggerStatusEvent("Install " + clean + " failed", "danger", true);
                }
            },
            null,
            true,
            true
        );
    }

    function clearHyprFileDiff() {
        hyprDiffFile = "";
        hyprDiffLines = [];
        hyprDiffAdded = 0;
        hyprDiffDeleted = 0;
        hyprDiffTruncated = false;
        hyprDiffError = "";
        hyprDiffLoading = false;
    }

    function loadHyprFileDiff(relPath) {
        if (!BackendService.ready || !relPath || relPath.startsWith("/") || relPath.indexOf("..") !== -1) return;
        if (hyprDiffFile === relPath && !hyprDiffLoading) {
            clearHyprFileDiff();
            return;
        }
        hyprDiffFile = relPath;
        hyprDiffLines = [];
        hyprDiffAdded = 0;
        hyprDiffDeleted = 0;
        hyprDiffTruncated = false;
        hyprDiffError = "";
        hyprDiffLoading = true;
        hyprDiffProc.outBuf = "";
        hyprDiffProc.errBuf = "";
        hyprDiffProc._stdoutDone = false;
        hyprDiffProc._stderrDone = false;
        hyprDiffProc._exited = false;
        const xdgCfg = (Quickshell.env("XDG_CONFIG_HOME") || "").trim() || ((Quickshell.env("HOME") || "/tmp") + "/.config");
        hyprDiffProc.command = BackendService.internalCmd("hypr-diff", [
            "diff",
            root.shellProjectRoot + "/defaults/hypr/" + relPath,
            xdgCfg + "/hypr/" + relPath,
            relPath
        ]);
        hyprDiffProc.running = false;
        hyprDiffProc.running = true;
    }

    function checkRequiredDeps(onDone) {
        if (depsAuditProc.running) {
            if (typeof onDone === "function") depsAuditProc._callbacks.push(onDone);
            return;
        }
        depsError = "";
        depsAuditProc._callbacks = typeof onDone === "function" ? [onDone] : [];
        depsAuditProc.outBuf = "";
        depsAuditProc.errBuf = "";
        depsAuditProc._stdoutDone = false;
        depsAuditProc._stderrDone = false;
        depsAuditProc._exited = false;
        depsAuditProc._exitCode = -1;
        depsAuditProc.running = true;
    }

    function ensureNativeBackends(onDone) {
        const cb = typeof onDone === "function" ? onDone : null;
        if (root._shellScriptRunning) {
            if (cb) cb(false, "Shell update in progress");
            return;
        }
        if (nativeBuildProc.running) {
            if (cb) nativeBuildProc._callbacks.push(cb);
            return;
        }
        buildingCoreBackends = true;
        nativeBuildProc._callbacks = cb ? [cb] : [];
        nativeBuildProc.outBuf = "";
        nativeBuildProc.errBuf = "";
        nativeBuildProc._stderrDone = false;
        nativeBuildProc._exited = false;
        nativeBuildProc._exitCode = -1;
        nativeBuildProc.running = true;
    }

    function installCargoAndRebuild(onDone) {
        const cb = typeof onDone === "function" ? onDone : null;
        if (installingDeps || buildingCoreBackends) {
            if (cb) cb(false, "Another package or build task is in progress");
            return;
        }
        const cmdScript =
            'set -e; ' +
            'if command -v pacman >/dev/null 2>&1; then exec pacman -S --needed --noconfirm rust; ' +
            'elif command -v dnf5 >/dev/null 2>&1; then exec dnf5 install -y cargo rustc; ' +
            'elif command -v dnf >/dev/null 2>&1; then exec dnf install -y cargo rustc; ' +
            'elif command -v apt-get >/dev/null 2>&1; then apt-get update && exec apt-get install -y cargo rustc; ' +
            'else echo "error: No supported package manager found to install Cargo" >&2; exit 1; fi';
        installingDeps = true;
        depsError = "";
        shellUpdateStage = "Installing Rust toolchain (cargo)...";
        triggerStatusEvent("Installing Rust toolchain (cargo)...", "info", false);
        BackupService.runPrivileged(
            "Install Rust Toolchain",
            "Install cargo and rustc to build Paithosh native backends locally.",
            "Install Cargo",
            ["bash", "-c", cmdScript],
            (ok, parsed, out, err) => {
                root.installingDeps = false;
                if (!ok) {
                    const msg = BackupService.cleanErrorMessage(parsed, err, "Authentication cancelled or cargo install failed");
                    root.depsError = msg;
                    root.triggerStatusEvent("Cargo install failed", "danger", true);
                    if (cb) cb(false, msg);
                    return;
                }
                root.shellUpdateStage = "Building paithosh core backend...";
                root.triggerStatusEvent("Building paithosh core backend...", "info", false);
                root.ensureNativeBackends((buildOk, buildErr) => {
                    if (!buildOk) {
                        const msg = buildErr || "Cargo installed, but building paithosh core backend failed";
                        root.depsError = msg;
                        root.triggerStatusEvent("Core backend build failed", "danger", true);
                        if (cb) cb(false, msg);
                        return;
                    }
                    root.depsError = "";
                    BackendService.refresh(() => {
                        if (cb) cb(true, "");
                    }, true);
                });
            },
            null,
            false,
            false
        );
    }

    function installMissingCoreDeps(onDone) {
        const cb = typeof onDone === "function" ? onDone : null;
        if (installingDeps || buildingCoreBackends || root._shellScriptRunning) {
            if (cb) cb(false);
            return;
        }
        if (missingCorePkgs === "") {
            if (!BackendService.available || BackendService.needsRebuild || BackendService.paishoNeedsRebuild) {
                root.triggerStatusEvent("Building paithosh core backend...", "info", false);
                root.ensureNativeBackends((buildOk, buildErr) => {
                    if (!buildOk) {
                        root.depsError = buildErr || "Failed to build paithosh backend";
                        root.triggerStatusEvent("Core backend build failed", "danger", true);
                    } else {
                        root.depsError = "";
                        root.triggerStatusEvent("Core backend ready", "ok", true);
                    }
                    if (cb) cb(buildOk);
                });
                return;
            }
            if (cb) cb(true);
            return;
        }
        const aurRawStdin = missingCorePkgs.split(",").indexOf("quickshell-git") !== -1;
        const argv = [
            "bash", root.shellProjectRoot + "/installer/lib/apply.sh",
            "--packages-only",
            "--packages", missingCorePkgs
        ];
        if (aurRawStdin) argv.push("--sudo-stdin");
        installingDeps = true;
        depsError = "";
        BackupService.runPrivileged(
            "Install Required Shell Packages",
            "Install mandatory Paithosh dependencies (" + missingCorePkgs + ").",
            "Install Required",
            argv,
            (ok, parsed, out, err) => {
                root.installingDeps = false;
                if (ok) {
                    root.checkRequiredDeps((hasMissing) => {
                        CursorService.checkDeps(() => {
                            if (CursorService.depsReady) CursorService.applyNow(true);
                        });
                        AudioService.reprobeNormalize();
                        if (hasMissing) {
                            root.depsError = "Verification failed — still missing: " + root.missingCorePkgs;
                            root.triggerStatusEvent("Required packages incomplete", "danger", true);
                            if (cb) cb(false);
                        } else {
                            root.triggerStatusEvent("Building paithosh core backend...", "info", false);
                            root.ensureNativeBackends((buildOk, buildErr) => {
                                if (!buildOk) {
                                    root.depsError = buildErr || "Required packages installed, but building paithosh backend failed";
                                    root.triggerStatusEvent("Core backend build failed", "danger", true);
                                    if (cb) cb(false);
                                } else {
                                    root.depsError = "";
                                    root.triggerStatusEvent("Required packages & backend ready", "ok", true);
                                    if (cb) cb(true);
                                }
                            });
                        }
                    });
                } else {
                    const msg = BackupService.cleanErrorMessage(parsed, err, "Authentication cancelled or package install failed");
                    root.depsError = msg;
                    root.triggerStatusEvent("Required package install failed", "danger", true);
                    if (cb) cb(false);
                }
            },
            null,
            aurRawStdin,
            aurRawStdin
        );
    }

    function checkOtdAddon(forceRemote) {
        if (otdChecking || otdBusy) return;
        otdChecking = true;
        otdError = "";
        otdCheckProc.outBuf = "";
        otdCheckProc.errBuf = "";
        otdCheckProc._stdoutDone = false;
        otdCheckProc._stderrDone = false;
        otdCheckProc._exited = false;
        otdCheckProc._exitCode = -1;
        otdCheckProc.command = ["python3", root.shellProjectRoot + "/shell/scripts/paithosh-input.py", "otd-addon-check"]
            .concat(forceRemote ? ["--remote"] : []);
        otdCheckProc.running = false;
        otdCheckProc.running = true;
    }

    function installOrUpdateOtd(onDone) {
        const cb = typeof onDone === "function" ? onDone : null;
        if (otdBusy || updating || installingDeps) {
            if (cb) cb(false);
            return;
        }
        if (otdUnsupportedNote !== "") {
            otdError = otdUnsupportedNote;
            if (cb) cb(false);
            return;
        }
        const aurRawStdin = isArch;
        const argv = [
            "bash", root.shellProjectRoot + "/installer/lib/apply.sh",
            "--packages-only",
            "--packages", "opentabletdriver"
        ];
        if (aurRawStdin) argv.push("--sudo-stdin");
        otdBusy = true;
        otdError = "";
        const wasInstalled = otdInstalled;
        BackupService.runPrivileged(
            wasInstalled ? "Update OpenTabletDriver" : "Install OpenTabletDriver (Optional)",
            wasInstalled
                ? "Install the latest OpenTabletDriver release for osu! tablet support."
                : "Install optional OpenTabletDriver tablet driver (Only for osu! players; blacklists kernel tablet drivers).",
            wasInstalled ? "Update" : "Install",
            argv,
            (ok, parsed, out, err) => {
                root.otdBusy = false;
                if (ok) {
                    Quickshell.execDetached(["sh", "-c", "systemctl --user daemon-reload >/dev/null 2>&1 || true; systemctl --user enable --now opentabletdriver.service >/dev/null 2>&1 || true"]);
                    root.otdError = "";
                    root.triggerStatusEvent(wasInstalled ? "OpenTabletDriver updated" : "OpenTabletDriver installed", "ok", true);
                    root.checkOtdAddon(false);
                    if (cb) cb(true);
                } else {
                    const msg = BackupService.cleanErrorMessage(parsed, err, "Authentication cancelled or OpenTabletDriver install failed");
                    root.otdError = msg;
                    root.triggerStatusEvent("OpenTabletDriver install failed", "danger", true);
                    if (cb) cb(false);
                }
            },
            null,
            aurRawStdin,
            aurRawStdin
        );
    }

    Timer {
        id: shellReloadTimer
        interval: 400
        repeat: false
        onTriggered: {
            const needRelogin = root._pendingReloginAfterUpdate;
            root._pendingReloginAfterUpdate = false;
            root.shellReloadRequested(true, "Shell Updated", needRelogin);
        }
    }

    Timer {
        id: shellStdoutDrainTimer
        interval: 45
        repeat: false
        onTriggered: shellUpdateProc.tryFinish()
    }

    Process {
        id: shellCheckProc
        property string outBuf: ""
        property string errBuf: ""
        property bool _stdoutDone: false
        property bool _stderrDone: false
        property bool _exited: false
        property int _exitCode: -1

        function tryFinish() {
            if (!_stdoutDone || !_stderrDone || !_exited) return;
            _exited = false;
            root.shellChecking = false;
            const prevBehind = root.shellUpdateBehind;
            const lines = (outBuf || "").trim().split("\n");
            let err = "";
            const commits = [];
            const changelogLines = [];
            for (let i = 0; i < lines.length; ++i) {
                const eq = lines[i].indexOf("=");
                if (eq === -1) continue;
                const k = lines[i].slice(0, eq);
                const rawV = lines[i].slice(eq + 1).replace(/\r$/, "");
                const v = rawV.trim();
                if (k === "ERR") err = v;
                else if (k === "BRANCH") root.shellBranch = v;
                else if (k === "LOCAL") root.shellCommit = v;
                else if (k === "CUR_TAG") root.shellCurrentTag = v;
                else if (k === "TARGET") root.shellTargetVersion = v;
                else if (k === "BEHIND") root.shellUpdateBehind = parseInt(v, 10) || 0;
                else if (k === "AHEAD") root.shellUpdateAhead = parseInt(v, 10) || 0;
                else if (k === "SUMMARY") root.shellLatestSummary = v;
                else if (k === "CHANGELOG") changelogLines.push(rawV);
                else if (k === "COMMIT" && v !== "") {
                    const sp = v.indexOf(" ");
                    if (sp !== -1) commits.push({ hash: v.slice(0, sp), subject: v.slice(sp + 1).trim() });
                    else commits.push({ hash: v, subject: "" });
                }
            }
            root.shellCommits = (_exitCode === 0 && root.shellUpdateStream !== "release" && root.shellUpdateBehind > 0) ? commits : [];
            root.shellReleaseChangelog = (_exitCode === 0 && root.shellUpdateStream === "release" && (root.shellUpdateBehind > 0 || root.shellUpdateAhead > 0))
                ? changelogLines.join("\n").trim()
                : "";
            if (_exitCode !== 0) {
                const fallbackErr = root.extractShellError(errBuf);
                root.shellUpdateError = err !== "" ? err : (fallbackErr !== "" ? fallbackErr : "Failed to check shell updates");
            } else {
                root.shellUpdateError = "";
                if (root.shellUpdateBehind > 0 && root.shellUpdateBehind > prevBehind) {
                    const label = root.shellUpdateStream === "release" && root.shellTargetVersion !== ""
                        ? ("Paithosh " + root.shellTargetVersion + " available")
                        : ("Paithosh update available (" + root.shellUpdateBehind + ")");
                    root.triggerStatusEvent(label, "info", true);
                }
            }
            if (root.shellUpdateBehind > 0) {
                root.checkRequiredDeps();
                BackendService.refresh();
            }
        }

        command: [
            "sh", "-c",
            "dir=\"$1\"; stream=\"${2:-main}\"; active_wm=\"${3:-}\"; labwc_cap=\"2026.12.21.1\"; " +
            "git -C \"$dir\" rev-parse --is-inside-work-tree >/dev/null 2>&1 || { echo 'ERR=Not a git repository'; exit 1; }; " +
            "branch=$(git -C \"$dir\" symbolic-ref --short HEAD 2>/dev/null || echo HEAD); " +
            "local_hash=$(git -C \"$dir\" rev-parse --short HEAD 2>/dev/null || echo ''); " +
            "cur_tag=$(git -C \"$dir\" describe --tags --exact-match HEAD 2>/dev/null || echo ''); " +
            "remote=$(git -C \"$dir\" config \"branch.$branch.remote\" 2>/dev/null || echo origin); " +
            "git -C \"$dir\" remote get-url \"$remote\" >/dev/null 2>&1 || remote=origin; " +
            "if [ \"$(git -C \"$dir\" rev-parse --is-shallow-repository 2>/dev/null || echo false)\" = \"true\" ]; then " +
                "GIT_TERMINAL_PROMPT=0 timeout 60 git -C \"$dir\" fetch --unshallow --tags --force --quiet \"$remote\" 2>/dev/null || true; " +
            "fi; " +
            "if [ \"$active_wm\" = \"labwc\" ]; then " +
                "rc=0; GIT_TERMINAL_PROMPT=0 timeout \"${PAITHOSH_GIT_TIMEOUT:-30}\" git -C \"$dir\" fetch --tags --force --prune --quiet \"$remote\" 2>/dev/null || rc=$?; " +
                "[ \"$rc\" -eq 124 ] && { echo \"ERR=Timed out fetching releases from $remote\"; exit 1; }; " +
                "[ \"$rc\" -eq 0 ] || { echo \"ERR=Failed to fetch releases from $remote\"; exit 1; }; " +
                "latest_tag=\"$labwc_cap\"; " +
                "if git -C \"$dir\" rev-parse --verify \"${latest_tag}^{commit}\" >/dev/null 2>&1; then " +
                    "head_full=$(git -C \"$dir\" rev-parse HEAD 2>/dev/null || echo ''); " +
                    "tag_full=$(git -C \"$dir\" rev-parse \"${latest_tag}^{commit}\" 2>/dev/null || echo ''); " +
                    "if [ \"$head_full\" = \"$tag_full\" ]; then behind=0; ahead=0; " +
                    "else behind=$(git -C \"$dir\" rev-list --count \"HEAD..${latest_tag}\" 2>/dev/null || echo 0); " +
                    "ahead=$(git -C \"$dir\" rev-list --count \"${latest_tag}..HEAD\" 2>/dev/null || echo 0); fi; " +
                    "summary=''; [ \"$behind\" -gt 0 ] 2>/dev/null && summary=$(git -C \"$dir\" log -1 --pretty=%s \"$latest_tag\" 2>/dev/null || echo ''); " +
                "else behind=0; ahead=0; summary=''; fi; " +
                "printf 'BRANCH=%s\\nLOCAL=%s\\nCUR_TAG=%s\\nTARGET=%s\\nBEHIND=%s\\nAHEAD=%s\\nSUMMARY=%s\\n' \"$branch\" \"$local_hash\" \"$cur_tag\" \"$latest_tag\" \"$behind\" \"$ahead\" \"$summary\"; " +
                "exit 0; " +
            "fi; " +
            "if [ \"$stream\" = \"release\" ]; then " +
                "m_commit=''; m_tag=''; m_changelog=''; use_manifest=0; " +
                "if [ -f \"$dir/installer/lib/native-release.py\" ]; then " +
                    "m_err=$(mktemp /tmp/paithosh-chk-m.XXXXXX); m_rc=0; " +
                    "m_out=$(python3 \"$dir/installer/lib/native-release.py\" manifest --repo \"$dir\" --stream release --remote \"$remote\" --kv --with-changelog 2>\"$m_err\") || m_rc=$?; " +
                    "if [ \"$m_rc\" -eq 0 ]; then " +
                        "use_manifest=1; " +
                        "m_commit=$(printf '%s\\n' \"$m_out\" | sed -n 's/^MANIFEST_COMMIT=//p' | head -n1); " +
                        "m_tag=$(printf '%s\\n' \"$m_out\" | sed -n 's/^MANIFEST_TAG=//p' | head -n1); " +
                        "m_changelog=$(printf '%s\\n' \"$m_out\" | sed -n 's/^CHANGELOG=//p'); " +
                    "elif [ \"$m_rc\" -ne 3 ]; then " +
                        "m_msg=$(tail -n1 \"$m_err\" 2>/dev/null | sed 's/^error:[[:space:]]*//'); rm -f \"$m_err\"; " +
                        "echo \"ERR=${m_msg:-Failed to check published release manifest}\"; exit 1; " +
                    "fi; " +
                    "rm -f \"$m_err\"; " +
                "fi; " +
                "rc=0; GIT_TERMINAL_PROMPT=0 timeout \"${PAITHOSH_GIT_TIMEOUT:-30}\" git -C \"$dir\" fetch --tags --force --prune --quiet \"$remote\" 2>/dev/null || rc=$?; " +
                "[ \"$rc\" -eq 124 ] && { echo \"ERR=Timed out fetching releases from $remote\"; exit 1; }; " +
                "[ \"$rc\" -eq 0 ] || { echo \"ERR=Failed to fetch releases from $remote\"; exit 1; }; " +
                "if [ \"$use_manifest\" -eq 1 ] && [ -n \"$m_tag\" ]; then " +
                    "latest_tag=\"$m_tag\"; " +
                    "git -C \"$dir\" rev-parse --verify \"${latest_tag}^{commit}\" >/dev/null 2>&1 || { echo \"ERR=Published release tag ${latest_tag} not found in repository\"; exit 1; }; " +
                "else " +
                    "latest_tag=$(git -C \"$dir\" tag -l '[0-9][0-9][0-9][0-9].[0-9][0-9].[0-9][0-9]*' --sort=-v:refname 2>/dev/null | head -n1); " +
                    "[ -z \"$latest_tag\" ] && latest_tag=$(git -C \"$dir\" tag -l 'v*' --sort=-v:refname 2>/dev/null | head -n1); " +
                    "[ -z \"$latest_tag\" ] && latest_tag=$(git -C \"$dir\" tag -l --sort=-v:refname 2>/dev/null | head -n1); " +
                    "[ -n \"$latest_tag\" ] || { echo 'ERR=No release tags found in repository'; exit 1; }; " +
                "fi; " +
                "head_full=$(git -C \"$dir\" rev-parse HEAD 2>/dev/null || echo ''); " +
                "tag_full=$(git -C \"$dir\" rev-parse \"${latest_tag}^{commit}\" 2>/dev/null || echo ''); " +
                "if [ \"$head_full\" = \"$tag_full\" ]; then behind=0; ahead=0; " +
                "else behind=$(git -C \"$dir\" rev-list --count \"HEAD..${latest_tag}\" 2>/dev/null || echo 0); " +
                "ahead=$(git -C \"$dir\" rev-list --count \"${latest_tag}..HEAD\" 2>/dev/null || echo 0); fi; " +
                "summary=''; [ \"$behind\" -gt 0 ] 2>/dev/null && summary=$(git -C \"$dir\" log -1 --pretty=%s \"$latest_tag\" 2>/dev/null || echo ''); " +
                "printf 'BRANCH=%s\\nLOCAL=%s\\nCUR_TAG=%s\\nTARGET=%s\\nBEHIND=%s\\nAHEAD=%s\\nSUMMARY=%s\\n' \"$branch\" \"$local_hash\" \"$cur_tag\" \"$latest_tag\" \"$behind\" \"$ahead\" \"$summary\"; " +
                "if ([ \"$behind\" -gt 0 ] || [ \"$ahead\" -gt 0 ]) 2>/dev/null; then " +
                    "if [ -n \"$m_changelog\" ]; then printf '%s\\n' \"$m_changelog\" | sed 's/^/CHANGELOG=/'; " +
                    "else " +
                        "remote_url=$(git -C \"$dir\" remote get-url \"$remote\" 2>/dev/null || echo ''); " +
                        "gh_body=$(python3 -c 'import json, re, sys, urllib.parse, urllib.request\n" +
                        "url_raw, tag = sys.argv[1], sys.argv[2]\n" +
                        "m = re.search(r\"github\\.com[:/]([^/]+/[^/]+?)(?:\\.git)?/?$\", url_raw.strip())\n" +
                        "if not m: sys.exit(1)\n" +
                        "api_url = \"https://api.github.com/repos/\" + m.group(1) + \"/releases/tags/\" + urllib.parse.quote(tag, safe=\"\")\n" +
                        "req = urllib.request.Request(api_url, headers={\"Accept\": \"application/vnd.github+json\", \"User-Agent\": \"paithosh-shell\"})\n" +
                        "with urllib.request.urlopen(req, timeout=5) as resp:\n" +
                        "    body = (json.loads(resp.read().decode(\"utf-8\")).get(\"body\") or \"\").strip()\n" +
                        "if not body: sys.exit(1)\n" +
                        "print(body)\n' \"$remote_url\" \"$latest_tag\" 2>/dev/null || true); " +
                        "if [ -n \"$gh_body\" ]; then printf '%s\\n' \"$gh_body\" | sed 's/^/CHANGELOG=/'; " +
                        "else git -C \"$dir\" tag -l --format='%(contents)' \"$latest_tag\" 2>/dev/null | sed 's/^/CHANGELOG=/' || true; fi; " +
                    "fi; " +
                "fi; " +
            "else " +
                "m_commit=''; use_manifest=0; " +
                "if [ -f \"$dir/installer/lib/native-release.py\" ]; then " +
                    "m_err=$(mktemp /tmp/paithosh-chk-m.XXXXXX); m_rc=0; " +
                    "m_out=$(python3 \"$dir/installer/lib/native-release.py\" manifest --repo \"$dir\" --stream main --remote \"$remote\" --kv 2>\"$m_err\") || m_rc=$?; " +
                    "if [ \"$m_rc\" -eq 0 ]; then " +
                        "use_manifest=1; " +
                        "m_commit=$(printf '%s\\n' \"$m_out\" | sed -n 's/^MANIFEST_COMMIT=//p' | head -n1); " +
                    "elif [ \"$m_rc\" -ne 3 ]; then " +
                        "m_msg=$(tail -n1 \"$m_err\" 2>/dev/null | sed 's/^error:[[:space:]]*//'); rm -f \"$m_err\"; " +
                        "echo \"ERR=${m_msg:-Failed to check published main build manifest}\"; exit 1; " +
                    "fi; " +
                    "rm -f \"$m_err\"; " +
                "fi; " +
                "rc=0; GIT_TERMINAL_PROMPT=0 timeout \"${PAITHOSH_GIT_TIMEOUT:-30}\" git -C \"$dir\" fetch --prune --quiet \"$remote\" 2>/dev/null || rc=$?; " +
                "[ \"$rc\" -eq 124 ] && { echo \"ERR=Timed out fetching from $remote\"; exit 1; }; " +
                "[ \"$rc\" -eq 0 ] || { echo \"ERR=Failed to fetch from $remote\"; exit 1; }; " +
                "target_label=''; " +
                "if git -C \"$dir\" rev-parse --verify \"${remote}/HEAD\" >/dev/null 2>&1; then " +
                    "hr=$(git -C \"$dir\" symbolic-ref --short \"refs/remotes/${remote}/HEAD\" 2>/dev/null || true); " +
                    "[ -n \"$hr\" ] && git -C \"$dir\" rev-parse --verify \"$hr\" >/dev/null 2>&1 && target_label=\"$hr\"; " +
                "fi; " +
                "if [ -z \"$target_label\" ] && git -C \"$dir\" rev-parse --verify \"${remote}/master\" >/dev/null 2>&1; then target_label=\"${remote}/master\"; " +
                "elif [ -z \"$target_label\" ] && git -C \"$dir\" rev-parse --verify \"${remote}/main\" >/dev/null 2>&1; then target_label=\"${remote}/main\"; " +
                "elif [ -z \"$target_label\" ]; then echo \"ERR=Remote default branch not found on $remote\"; exit 1; fi; " +
                "if [ \"$use_manifest\" -eq 1 ] && [ -n \"$m_commit\" ]; then " +
                    "if ! git -C \"$dir\" rev-parse --verify \"${m_commit}^{commit}\" >/dev/null 2>&1; then " +
                        "GIT_TERMINAL_PROMPT=0 timeout \"${PAITHOSH_GIT_TIMEOUT:-30}\" git -C \"$dir\" fetch --quiet \"$remote\" \"$m_commit\" 2>/dev/null || true; " +
                    "fi; " +
                    "git -C \"$dir\" rev-parse --verify \"${m_commit}^{commit}\" >/dev/null 2>&1 || { echo \"ERR=Published build commit ${m_commit} not found in repository\"; exit 1; }; " +
                    "target_ref=\"$m_commit\"; " +
                "else target_ref=\"$target_label\"; fi; " +
                "behind=$(git -C \"$dir\" rev-list --count \"HEAD..${target_ref}\" 2>/dev/null || echo 0); " +
                "ahead=$(git -C \"$dir\" rev-list --count \"${target_ref}..HEAD\" 2>/dev/null || echo 0); " +
                "summary=''; [ \"$behind\" -gt 0 ] 2>/dev/null && summary=$(git -C \"$dir\" log -1 --pretty=%s \"$target_ref\" 2>/dev/null || echo ''); " +
                "printf 'BRANCH=%s\\nLOCAL=%s\\nCUR_TAG=%s\\nTARGET=%s\\nBEHIND=%s\\nAHEAD=%s\\nSUMMARY=%s\\n' \"$branch\" \"$local_hash\" \"$cur_tag\" \"$target_label\" \"$behind\" \"$ahead\" \"$summary\"; " +
                "[ \"$behind\" -gt 0 ] 2>/dev/null && git -C \"$dir\" log --pretty=format:'COMMIT=%h %s' -n 30 \"HEAD..${target_ref}\" 2>/dev/null || true; " +
            "fi",
            "sh", root.shellProjectRoot, root.shellUpdateStream, CompositorService.compositorId
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                shellCheckProc.outBuf = text || "";
                shellCheckProc._stdoutDone = true;
                shellCheckProc.tryFinish();
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                shellCheckProc.errBuf = text || "";
                shellCheckProc._stderrDone = true;
                shellCheckProc.tryFinish();
            }
        }
        onExited: function(exitCode) {
            shellCheckProc._exitCode = exitCode;
            shellCheckProc._exited = true;
            shellCheckProc.tryFinish();
        }
    }

    Process {
        id: shellUpdateProc
        property string outBuf: ""
        property string errBuf: ""
        property bool _stderrDone: false
        property bool _stdoutEndSeen: false
        property bool _waitStdoutRetried: false
        property bool _exited: false
        property int _exitCode: -1

        function tryFinish() {
            if (!_stderrDone || !_exited) return;
            if (_exitCode === 0 && !_stdoutEndSeen && !_waitStdoutRetried) {
                _waitStdoutRetried = true;
                shellStdoutDrainTimer.restart();
                return;
            }
            shellStdoutDrainTimer.stop();
            _exited = false;
            root._shellScriptRunning = false;

            if (_exitCode === 0) {
                root._pendingShellReloadAfterUpdate = true;
                const lines = (outBuf || "").trim().split("\n");
                let hyprSyncWarn = false;
                let repoHardReset = false;
                let needsCargo = false;
                let backendBuildWarn = false;
                let backendBuildErr = "";
                let paishoBuildWarn = false;
                let paishoBuildErr = "";
                let paishoUpdated = false;
                let sysSyncWarn = false;
                let sysSyncDeferred = false;
                let modulesPendingDeps = "";
                for (let i = 0; i < lines.length; ++i) {
                    const eq = lines[i].indexOf("=");
                    if (eq === -1) continue;
                    const k = lines[i].slice(0, eq);
                    const v = lines[i].slice(eq + 1).trim();
                    if (k === "BRANCH") root.shellBranch = v;
                    else if (k === "LOCAL") root.shellCommit = v;
                    else if (k === "CUR_TAG") root.shellCurrentTag = v;
                    else if (k === "REPO_HARD_RESET") repoHardReset = (v === "1");
                    else if (k === "HYPR_SYNC_WARN") hyprSyncWarn = true;
                    else if (k === "NEEDS_CARGO") needsCargo = true;
                    else if (k === "PAITHOSH_BUILD_WARN") backendBuildWarn = true;
                    else if (k === "PAITHOSH_BUILD_ERR") backendBuildErr = v;
                    else if (k === "PAISHO_BUILD_WARN") paishoBuildWarn = true;
                    else if (k === "PAISHO_BUILD_ERR") paishoBuildErr = v;
                    else if (k === "PAISHO_UPDATED") paishoUpdated = (v === "1");
                    else if (k === "SYS_SYNC_WARN") sysSyncWarn = true;
                    else if (k === "SYS_SYNC_DEFERRED") sysSyncDeferred = true;
                    else if (k === "MODULES_PENDING_DEPS") modulesPendingDeps = v;
                }
                if (paishoUpdated) root._pendingReloginAfterUpdate = true;
                root.shellUpdateBehind = 0;
                root.shellUpdateAhead = 0;
                root.shellLatestSummary = "";
                root.shellReleaseChangelog = "";
                root.shellCommits = [];
                root.shellUpdateError = "";
                if (hyprSyncWarn) {
                    root.hyprSyncError = "Hyprland config auto-sync reported a warning after shell update";
                }
                root.checkHyprSyncStatus();
                root.checkRequiredDeps((hasMissing) => {
                    if (hasMissing) {
                        root.shellUpdateProgress = Math.max(root.shellUpdateProgress, 88);
                        root.shellUpdateStage = "Installing required packages (" + root.missingCorePkgs + ")...";
                        root.triggerStatusEvent("Installing required shell packages (" + root.missingCorePkgs + ")...", "info", false);
                        root.installMissingCoreDeps((ok) => {
                            if (!ok) {
                                root._finishShellUpdate(
                                    false,
                                    root.depsError || "Updated shell — failed to install required dependencies",
                                    false, 0,
                                    "Updated shell — install missing deps in Updates", "danger"
                                );
                                return;
                            }
                            BackendService.refresh(() => {
                                root._finishShellUpdate(true, "", true, 400, "Paithosh updated — reloading...", "ok");
                            }, true);
                        });
                    } else {
                        const runNativeBuild = () => {
                        root.shellUpdateStage = "Building paithosh core backend...";
                        root.triggerStatusEvent("Building paithosh core backend...", "info", false);
                        root.ensureNativeBackends((buildOk, buildErr) => {
                            if (!buildOk) {
                                root._finishShellUpdate(
                                    false,
                                    buildErr || "Failed to build paithosh core backend",
                                    false, 0,
                                    "Updated shell — backend build failed", "danger"
                                );
                                return;
                            }
                            root._finishShellUpdate(true, "", true, 400, "Paithosh updated — reloading...", "ok");
                        });
                    };

                    if (needsCargo) {
                        root.shellUpdateProgress = Math.max(root.shellUpdateProgress, 90);
                        root.installCargoAndRebuild((ok, errMsg) => {
                            if (!ok) {
                                root._finishShellUpdate(
                                    false,
                                    errMsg || "Failed to install cargo and build paithosh core backend",
                                    false, 0,
                                    "Updated shell — backend build failed", "danger"
                                );
                                return;
                            }
                            root._finishShellUpdate(true, "", true, 400, "Paithosh updated — reloading...", "ok");
                        });
                    } else if (backendBuildWarn) {
                        const msg = backendBuildErr || root.extractShellError(shellUpdateProc.errBuf) || "Failed to build paithosh core backend";
                        BackendService.refresh(() => {
                            root._finishShellUpdate(false, msg, false, 0, "Updated shell — backend build failed", "danger");
                        }, false);
                    } else {
                        BackendService.refresh((avail) => {
                            if (!avail || BackendService.needsRebuild) {
                                runNativeBuild();
                                return;
                            }
                            if (paishoBuildWarn) {
                                root._finishShellUpdate(
                                    true, "", true, 1600,
                                    paishoBuildErr ? ("Shell updated (paisho warn: " + paishoBuildErr + ")") : "Shell updated (paisho build warning)",
                                    "warn"
                                );
                            } else if (sysSyncWarn || sysSyncDeferred) {
                                root._finishShellUpdate(
                                    true, "", true, 1400,
                                    sysSyncDeferred ? "Shell updated (system binary/SDDM sync deferred)" : "Shell updated (system sync warning)",
                                    "warn"
                                );
                            } else if (modulesPendingDeps !== "") {
                                root._finishShellUpdate(
                                    true, "", true, 1400,
                                    "Shell updated (module deps pending: " + modulesPendingDeps + ")",
                                    "warn"
                                );
                            } else {
                                root._finishShellUpdate(
                                    true, "", true, 400,
                                    repoHardReset ? "Paithosh reset & updated — reloading..." : "Paithosh updated — reloading...",
                                    "ok"
                                );
                            }
                        }, true);
                    }
                    }
                });
            } else {
                const parsedErr = root.extractShellError(errBuf);
                const msg = parsedErr !== "" ? parsedErr : (root.shellUpdateStream === "release" ? "Release checkout failed" : "Shell update failed");
                root._finishShellUpdate(false, msg, false, 0, "Shell update failed", "danger");
            }
        }

        command: [
            "bash", root.shellProjectRoot + "/installer/lib/update-shell.sh",
            root.shellProjectRoot,
            root.shellUpdateStream
        ]
        stdout: SplitParser {
            onRead: (line) => {
                const s = String(line || "").trim();
                if (!s) return;
                if (s === "UPDATE_END=1") {
                    shellUpdateProc._stdoutEndSeen = true;
                    shellUpdateProc.tryFinish();
                    return;
                }
                if (s.startsWith("STAGE|")) {
                    const parts = s.split("|");
                    const pct = Math.max(0, Math.min(100, parseInt(parts[1], 10) || 0));
                    const label = parts.slice(2).join("|").trim();
                    root.shellUpdateProgress = Math.max(root.shellUpdateProgress, pct);
                    if (label !== "") {
                        root.shellUpdateStage = label;
                        root.triggerStatusEvent(label + " (" + root.shellUpdateProgress + "%)", "info", false);
                    }
                    return;
                }
                shellUpdateProc.outBuf += (shellUpdateProc.outBuf !== "" ? "\n" : "") + s;
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                shellUpdateProc.errBuf = text || "";
                shellUpdateProc._stderrDone = true;
                shellUpdateProc.tryFinish();
            }
        }
        onExited: function(exitCode) {
            shellUpdateProc._exitCode = exitCode;
            shellUpdateProc._exited = true;
            shellUpdateProc.tryFinish();
        }
    }

    Process {
        id: hyprSyncStatusProc
        property string outBuf: ""
        property string errBuf: ""
        property bool _stdoutDone: false
        property bool _stderrDone: false
        property bool _exited: false
        property int _exitCode: -1

        function tryFinish() {
            if (!_stdoutDone || !_stderrDone || !_exited) return;
            _exited = false;
            if (_exitCode !== 0) {
                const parsedErr = root.extractShellError(errBuf);
                if (parsedErr !== "") root.hyprSyncError = parsedErr;
                return;
            }
            try {
                const data = JSON.parse((outBuf || "").trim());
                const st = data.state || "";
                const modFiles = Array.isArray(data.modifiedFiles) ? data.modifiedFiles : [];
                const modCount = modFiles.length;
                const pendCount = (Array.isArray(data.pendingFiles) ? data.pendingFiles.length : 0) + (data.rootMismatch ? 1 : 0);
                root.hyprSyncState = st;
                root.hyprModifiedFiles = modFiles;
                root.hyprSyncError = "";
                if (st === "synced") {
                    root.hyprSyncMessage = modCount > 0
                        ? ("Synced with defaults • " + modCount + " custom file(s) preserved")
                        : "Synced with defaults/hypr";
                } else if (st === "outdated") {
                    root.hyprSyncMessage = pendCount + (pendCount === 1 ? " default update available" : " default updates available")
                        + (modCount > 0 ? (" • " + modCount + " custom preserved") : "");
                } else if (st === "unmanaged") {
                    root.hyprSyncMessage = "Custom ~/.config/hypr detected (auto-sync skipped; click Sync Defaults to back up & apply)";
                } else if (st === "missing") {
                    root.hyprSyncMessage = "~/.config/hypr not configured yet";
                } else {
                    root.hyprSyncMessage = "";
                }
            } catch (e) {}
        }

        command: CompositorService.isMango
            ? [
                "bash", root.shellProjectRoot + "/installer/lib/wm/mangowm.sh",
                "sync", "status", "--repo-root", root.shellProjectRoot
              ]
            : [
                "bash", root.shellProjectRoot + "/installer/lib/sync-hypr.sh",
                "--repo-root", root.shellProjectRoot,
                "--status"
              ]
        stdout: StdioCollector {
            onStreamFinished: {
                hyprSyncStatusProc.outBuf = text || "";
                hyprSyncStatusProc._stdoutDone = true;
                hyprSyncStatusProc.tryFinish();
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                hyprSyncStatusProc.errBuf = text || "";
                hyprSyncStatusProc._stderrDone = true;
                hyprSyncStatusProc.tryFinish();
            }
        }
        onExited: function(exitCode) {
            hyprSyncStatusProc._exitCode = exitCode;
            hyprSyncStatusProc._exited = true;
            hyprSyncStatusProc.tryFinish();
        }
    }

    Process {
        id: hyprDiffProc
        property string outBuf: ""
        property string errBuf: ""
        property bool _stdoutDone: false
        property bool _stderrDone: false
        property bool _exited: false

        function tryFinish() {
            if (!_stdoutDone || !_stderrDone || !_exited) return;
            _exited = false;
            root.hyprDiffLoading = false;
            try {
                const data = JSON.parse((outBuf || "").trim());
                if (data.error) {
                    root.hyprDiffError = data.error;
                    root.hyprDiffLines = [];
                    return;
                }
                const lines = Array.isArray(data.lines) ? data.lines : [];
                if (lines.length === 0) {
                    root.hyprDiffError = "No manual custom diff (Settings-only changes are ignored)";
                    root.hyprDiffLines = [];
                    root.hyprDiffAdded = 0;
                    root.hyprDiffDeleted = 0;
                    root.hyprDiffTruncated = false;
                    return;
                }
                root.hyprDiffLines = lines;
                root.hyprDiffAdded = data.added || 0;
                root.hyprDiffDeleted = data.deleted || 0;
                root.hyprDiffTruncated = !!data.truncated;
                root.hyprDiffError = "";
            } catch (e) {
                const parsedErr = root.extractShellError(errBuf);
                root.hyprDiffError = parsedErr !== "" ? parsedErr : "Failed to parse diff output";
                root.hyprDiffLines = [];
            }
        }

        stdout: StdioCollector {
            onStreamFinished: {
                hyprDiffProc.outBuf = text || "";
                hyprDiffProc._stdoutDone = true;
                hyprDiffProc.tryFinish();
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                hyprDiffProc.errBuf = text || "";
                hyprDiffProc._stderrDone = true;
                hyprDiffProc.tryFinish();
            }
        }
        onExited: function() {
            hyprDiffProc._exited = true;
            hyprDiffProc.tryFinish();
        }
    }

    Process {
        id: hyprSyncProc
        property string outBuf: ""
        property string errBuf: ""
        property bool _stdoutDone: false
        property bool _stderrDone: false
        property bool _exited: false
        property int _exitCode: -1

        function tryFinish() {
            if (!_stdoutDone || !_stderrDone || !_exited) return;
            _exited = false;
            root.hyprSyncing = false;
            root.checkHyprSyncStatus();
            if (_exitCode === 0) {
                root.hyprSyncError = "";
                KeybindService.refresh();
                root.triggerStatusEvent("Hyprland config synced", "ok", true);
            } else {
                const parsedErr = root.extractShellError(errBuf);
                root.hyprSyncError = parsedErr !== "" ? parsedErr : "Failed to sync Hyprland config";
                root.triggerStatusEvent("Hyprland sync failed", "danger", true);
            }
        }

        stdout: StdioCollector {
            onStreamFinished: {
                hyprSyncProc.outBuf = text || "";
                hyprSyncProc._stdoutDone = true;
                hyprSyncProc.tryFinish();
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                hyprSyncProc.errBuf = text || "";
                hyprSyncProc._stderrDone = true;
                hyprSyncProc.tryFinish();
            }
        }
        onExited: function(exitCode) {
            hyprSyncProc._exitCode = exitCode;
            hyprSyncProc._exited = true;
            hyprSyncProc.tryFinish();
        }
    }

    Process {
        id: depsAuditProc
        property string outBuf: ""
        property string errBuf: ""
        property bool _stdoutDone: false
        property bool _stderrDone: false
        property bool _exited: false
        property int _exitCode: -1
        property var _callbacks: []
        command: ["bash", root.shellProjectRoot + "/installer/lib/audit.sh", "--json", "--wm", CompositorService.configuredCompositor || CompositorService.compositorId || "hyprland"]

        function tryFinish() {
            if (!_stdoutDone || !_stderrDone || !_exited) return;
            _exited = false;
            const cbs = depsAuditProc._callbacks.slice();
            depsAuditProc._callbacks = [];
            let hasMissing = false;
            if (_exitCode === 0) {
                try {
                    const data = JSON.parse(depsAuditProc.outBuf.trim());
                    const pkgs = Array.isArray(data.packages) ? data.packages : [];
                    const missing = [];
                    const tokList = [];
                    for (let i = 0; i < pkgs.length; ++i) {
                        const p = pkgs[i];
                        if (!p.installed && (p.required || p.group === "core")) {
                            missing.push(p);
                            const toks = String(p.pkg || "").split(/\s+/);
                            for (let j = 0; j < toks.length; ++j) {
                                if (toks[j] !== "" && tokList.indexOf(toks[j]) === -1) tokList.push(toks[j]);
                            }
                        }
                    }
                    root.missingCoreDeps = missing;
                    root.missingCorePkgs = tokList.join(",");
                    hasMissing = missing.length > 0 && root.missingCorePkgs !== "";
                } catch (e) {
                    root.depsError = "Failed to parse dependency audit";
                }
            } else {
                const parsedErr = root.extractShellError(depsAuditProc.errBuf);
                root.depsError = parsedErr !== "" ? parsedErr : ("Dependency audit failed (exit " + _exitCode + ")");
            }
            for (let k = 0; k < cbs.length; ++k) {
                cbs[k](hasMissing);
            }
        }

        stdout: StdioCollector {
            onStreamFinished: {
                depsAuditProc.outBuf = text || "";
                depsAuditProc._stdoutDone = true;
                depsAuditProc.tryFinish();
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                depsAuditProc.errBuf = text || "";
                depsAuditProc._stderrDone = true;
                depsAuditProc.tryFinish();
            }
        }
        onExited: (code) => {
            depsAuditProc._exitCode = code;
            depsAuditProc._exited = true;
            depsAuditProc.tryFinish();
        }
    }

    Process {
        id: nativeBuildProc
        property string outBuf: ""
        property string errBuf: ""
        property bool _stderrDone: false
        property bool _exited: false
        property int _exitCode: -1
        property var _callbacks: []

        command: [
            "bash", root.shellProjectRoot + "/installer/lib/build-native.sh",
            "--repo-root", root.shellProjectRoot,
            "--target", "all",
            "--stream", root.shellUpdateStream,
            "--stage-range", "65:95"
        ]

        function tryFinish() {
            if (!_stderrDone || !_exited) return;
            _exited = false;
            const ok = _exitCode === 0;
            const errMsg = ok ? "" : (root.extractShellError(errBuf) || "Failed to build paithosh core backend (exit " + _exitCode + ")");
            if (ok) {
                Quickshell.execDetached(["python3", Quickshell.shellDir + "/scripts/paithosh-file-portal.py", "--sync-only"]);
            }
            BackendService.refresh(() => {
                root.buildingCoreBackends = false;
                const cbs = nativeBuildProc._callbacks.slice();
                nativeBuildProc._callbacks = [];
                for (let i = 0; i < cbs.length; ++i) cbs[i](ok, errMsg);
            }, ok);
        }

        stdout: SplitParser {
            onRead: (line) => {
                const s = String(line || "").trim();
                if (!s) return;
                if (s.startsWith("STAGE|")) {
                    const parts = s.split("|");
                    const pct = Math.max(0, Math.min(100, parseInt(parts[1], 10) || 0));
                    const label = parts.slice(2).join("|").trim();
                    if (root.shellUpdating || root.buildingCoreBackends) {
                        root.shellUpdateProgress = Math.max(root.shellUpdateProgress, pct);
                        if (label !== "") root.shellUpdateStage = label;
                    }
                    return;
                }
                nativeBuildProc.outBuf += (nativeBuildProc.outBuf !== "" ? "\n" : "") + s;
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                nativeBuildProc.errBuf = text || "";
                nativeBuildProc._stderrDone = true;
                nativeBuildProc.tryFinish();
            }
        }
        onExited: (code) => {
            nativeBuildProc._exitCode = code;
            nativeBuildProc._exited = true;
            nativeBuildProc.tryFinish();
        }
    }

    Process {
        id: otdCheckProc
        property string outBuf: ""
        property string errBuf: ""
        property bool _stdoutDone: false
        property bool _stderrDone: false
        property bool _exited: false
        property int _exitCode: -1

        function tryFinish() {
            if (!_stdoutDone || !_stderrDone || !_exited) return;
            _exited = false;
            root.otdChecking = false;
            if (_exitCode === 0) {
                try {
                    const d = JSON.parse((outBuf || "").trim());
                    root.otdInstalled = Boolean(d.installed);
                    root.otdCurrentVersion = String(d.currentVersion || "");
                    root.otdLatestVersion = String(d.latestVersion || "");
                    root.otdUpdateAvailable = Boolean(d.updateAvailable);
                    root.otdUnsupportedNote = String(d.note || "");
                    root.otdError = String(d.error || "");
                    return;
                } catch (e) {}
            }
            const parsedErr = root.extractShellError(errBuf);
            root.otdError = parsedErr !== "" ? parsedErr : "Failed to check OpenTabletDriver status";
        }

        stdout: StdioCollector {
            onStreamFinished: {
                otdCheckProc.outBuf = text || "";
                otdCheckProc._stdoutDone = true;
                otdCheckProc.tryFinish();
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                otdCheckProc.errBuf = text || "";
                otdCheckProc._stderrDone = true;
                otdCheckProc.tryFinish();
            }
        }
        onExited: (code) => {
            otdCheckProc._exitCode = code;
            otdCheckProc._exited = true;
            otdCheckProc.tryFinish();
        }
    }
}
