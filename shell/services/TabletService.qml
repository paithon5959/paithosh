pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property bool checked: false
    property bool busy: false
    property bool otdInstalled: false
    property bool daemonRunning: false
    property string otdVersion: ""

    property var tablets: []
    property int selectedTabletIndex: 0

    property var appliedSettings: null
    property var draftSettings: null
    property var undoStack: []
    property var lastAppliedSnapshot: null

    property bool hasDraftChanges: false
    readonly property bool canUndoDraft: undoStack.length > 0
    readonly property bool canUndoLastApply: lastAppliedSnapshot !== null

    // 15-second confirmation modal state after Apply
    property bool awaitingConfirm: false
    property int confirmCountdown: 15
    property string confirmSummary: ""
    property bool startingDaemon: false

    // Live 60Hz pen pointer & hot-plug state (only runs while Tablet pane is visible)
    property int _penWatchCount: 0
    property int _hotplugWatchCount: 0
    property bool _pendingHotplugAdd: false
    property bool watchingPen: false
    property bool penActive: false
    property real penNormX: 0.5
    property real penNormY: 0.5
    property real penPressure: 0.0
    property var penButtons: []

    // Analyze Area (in-memory pen trail + 64x40 heatmap; persists across Settings close while recording)
    property bool analyzeRecording: false
    property int analyzeSampleCount: 0
    property int analyzeRevision: 0
    readonly property int analyzeGridCols: 64
    readonly property int analyzeGridRows: 40
    property var analyzeGrid: []
    property int analyzeMaxBin: 0
    property var analyzeTrail: []
    property var analyzeBounds: null

    // Plugins & Filter metadata
    property var installedPlugins: []
    property var filterSchemas: ({})
    property var repoPlugins: []
    property bool repoLoading: false
    property bool pluginBusy: false
    property string pluginStatus: ""

    // Portable Paithosh Profiles (~/.config/paithosh/tablet-profiles/)
    property var profiles: []
    property string activeProfileName: ""
    property var missingImportPlugins: []
    property string profileStatus: ""
    property string lastError: ""

    readonly property string _scriptPath: decodeURIComponent(
        Qt.resolvedUrl("../scripts/paithosh-input.py").toString().replace(/^file:\/\//, "")
    )
    readonly property string _configDir: (Quickshell.env("XDG_CONFIG_HOME") || ((Quickshell.env("HOME") || "/tmp") + "/.config")) + "/paithosh"
    readonly property string _runtimeDir: Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"

    function _clone(obj) {
        return obj ? JSON.parse(JSON.stringify(obj)) : null;
    }

    function _syncDirtyFlag() {
        if (!draftSettings || !appliedSettings) {
            hasDraftChanges = false;
            return;
        }
        hasDraftChanges = JSON.stringify(draftSettings) !== JSON.stringify(appliedSettings);
    }

    function activeTablet() {
        if (tablets && tablets.length > 0) {
            const idx = Math.max(0, Math.min(tablets.length - 1, selectedTabletIndex));
            return tablets[idx];
        }
        return null;
    }

    function activeProfileIndex(settingsObj) {
        const s = settingsObj || draftSettings;
        if (!s || !Array.isArray(s.Profiles) || s.Profiles.length === 0) return -1;
        const tab = activeTablet();
        if (tab && tab.name) {
            for (let i = 0; i < s.Profiles.length; ++i) {
                if (s.Profiles[i] && s.Profiles[i].Tablet === tab.name) return i;
            }
        }
        return 0;
    }

    function activeProfile(settingsObj) {
        const s = settingsObj || draftSettings;
        const idx = activeProfileIndex(s);
        return idx >= 0 ? s.Profiles[idx] : null;
    }

    function refreshStatus() {
        if (statusProc.running) return;
        lastError = "";
        statusProc.command = ["python3", _scriptPath, "otd-status"];
        statusProc.running = true;
        refreshProfiles();
    }

    function startDaemon() {
        if (startingDaemon) return;
        startingDaemon = true;
        lastError = "";
        startDaemonProc.running = false;
        startDaemonProc.running = true;
    }

    function detectTablets() {
        if (!daemonRunning || detectProc.running) return;
        detectProc.running = true;
    }

    function pushUndoSnapshot() {
        if (!draftSettings) return;
        const snap = JSON.stringify(draftSettings);
        if (undoStack.length > 0 && undoStack[undoStack.length - 1] === snap) return;
        const next = undoStack.slice();
        next.push(snap);
        if (next.length > 30) next.shift();
        undoStack = next;
    }

    function mutateDraft(mutatorFn, recordUndo) {
        if (!draftSettings) return;
        const before = JSON.stringify(draftSettings);
        const clone = JSON.parse(before);
        mutatorFn(clone);
        const after = JSON.stringify(clone);
        if (before === after) return;
        if (recordUndo !== false) {
            const nextUndo = undoStack.slice();
            if (nextUndo.length === 0 || nextUndo[nextUndo.length - 1] !== before) {
                nextUndo.push(before);
                if (nextUndo.length > 30) nextUndo.shift();
                undoStack = nextUndo;
            }
        }
        draftSettings = clone;
        _syncDirtyFlag();
    }

    function mutateActiveProfile(mutatorFn, recordUndo) {
        mutateDraft((s) => {
            const idx = activeProfileIndex(s);
            if (idx >= 0 && s.Profiles[idx]) {
                mutatorFn(s.Profiles[idx], s);
            }
        }, recordUndo);
    }

    function undoDraft() {
        if (undoStack.length > 0) {
            const next = undoStack.slice();
            const prevJson = next.pop();
            undoStack = next;
            try {
                draftSettings = JSON.parse(prevJson);
                _syncDirtyFlag();
            } catch (e) {}
            return;
        }
        if (canUndoLastApply) {
            undoLastApply();
        }
    }

    function discardDraft() {
        if (!appliedSettings) return;
        draftSettings = _clone(appliedSettings);
        undoStack = [];
        hasDraftChanges = false;
    }

    function _buildChangeSummary(oldObj, newObj) {
        const pOld = activeProfile(oldObj);
        const pNew = activeProfile(newObj);
        if (!pOld || !pNew) return "Tablet configuration";
        const parts = [];
        if (JSON.stringify(pOld.OutputMode) !== JSON.stringify(pNew.OutputMode)) parts.push("Output Mode");
        if (JSON.stringify(pOld.AbsoluteModeSettings) !== JSON.stringify(pNew.AbsoluteModeSettings)
            || JSON.stringify(pOld.RelativeModeSettings) !== JSON.stringify(pNew.RelativeModeSettings)
            || oldObj.LockUsableAreaTablet !== newObj.LockUsableAreaTablet
            || oldObj.LockUsableAreaDisplay !== newObj.LockUsableAreaDisplay) {
            parts.push("Area & Mapping");
        }
        if (JSON.stringify(pOld.Filters) !== JSON.stringify(pNew.Filters)) parts.push("Filters");
        if (JSON.stringify(pOld.Bindings) !== JSON.stringify(pNew.Bindings)) parts.push("Pen Settings");
        return parts.length > 0 ? parts.join(" • ") : "Tablet Settings";
    }

    function applyDraft(onDone) {
        if (!daemonRunning || !draftSettings) {
            if (typeof onDone === "function") onDone(false);
            return;
        }
        lastError = "";
        lastAppliedSnapshot = _clone(appliedSettings);
        confirmSummary = _buildChangeSummary(appliedSettings, draftSettings);
        _runOtdApply(draftSettings, false, (ok, err) => {
            if (ok) {
                root.confirmCountdown = 15;
                root.awaitingConfirm = true;
                confirmTimer.restart();
            } else {
                root.lastError = err || "Failed to apply tablet settings";
            }
            if (typeof onDone === "function") onDone(ok);
        });
    }

    function confirmApplied() {
        confirmTimer.stop();
        awaitingConfirm = false;
        if (!draftSettings) return;
        appliedSettings = _clone(draftSettings);
        undoStack = [];
        hasDraftChanges = false;
        saveProc.command = ["python3", _scriptPath, "otd-save"];
        saveProc.running = false;
        saveProc.running = true;

        // Also mirror active state inside ~/.config/paithosh/tablet-active.json
        const snap = JSON.stringify(appliedSettings, null, 2);
        mirrorSaveProc.command = [
            "sh", "-c",
            'mkdir -p "$1" && tmp="$1/tablet-active.json.tmp.$$" && printf "%s" "$2" > "$tmp" && mv -f "$tmp" "$1/tablet-active.json"',
            "_", _configDir, snap
        ];
        mirrorSaveProc.running = false;
        mirrorSaveProc.running = true;
    }

    function revertPendingApply() {
        confirmTimer.stop();
        awaitingConfirm = false;
        if (!lastAppliedSnapshot) return;
        _runOtdApply(lastAppliedSnapshot, false, (ok, err) => {
            if (ok) {
                appliedSettings = _clone(lastAppliedSnapshot);
            } else {
                root.lastError = err || "Failed to revert tablet settings";
            }
        });
    }

    function undoLastApply() {
        if (!lastAppliedSnapshot) return;
        const target = _clone(lastAppliedSnapshot);
        draftSettings = target;
        _syncDirtyFlag();
        applyDraft();
    }

    function _runOtdApply(settingsObj, persist, cb) {
        const tmpFile = _runtimeDir + "/paithosh-otd-apply.json";
        const payload = JSON.stringify(settingsObj, null, 2);
        const args = ["sh", "-c", 'printf "%s" "$1" > "$2" && exec python3 "$3" otd-apply "$2"' + (persist ? " --persist" : ""), "_", payload, tmpFile, _scriptPath];
        applyProc._callback = typeof cb === "function" ? cb : null;
        applyProc.outBuf = "";
        applyProc.errBuf = "";
        applyProc._stdoutDone = false;
        applyProc._stderrDone = false;
        applyProc._exited = false;
        applyProc._exitCode = -1;
        applyProc.command = args;
        applyProc.running = false;
        applyProc.running = true;
    }

    function acquireHotplugWatch() {
        _hotplugWatchCount += 1;
        _syncHotplugProc();
    }

    function releaseHotplugWatch() {
        _hotplugWatchCount = Math.max(0, _hotplugWatchCount - 1);
        _syncHotplugProc();
    }

    function _syncHotplugProc() {
        const shouldRun = _hotplugWatchCount > 0 && otdInstalled && daemonRunning;
        if (shouldRun) {
            if (!hotplugProc.running) {
                hotplugProc.running = true;
            }
        } else {
            if (hotplugProc.running) hotplugProc.running = false;
            hotplugDebounce.stop();
            hotplugRetryTimer.stop();
            _pendingHotplugAdd = false;
        }
    }

    function acquirePenWatch() {
        _penWatchCount += 1;
        setWatchingPen(_penWatchCount > 0);
    }

    function releasePenWatch() {
        _penWatchCount = Math.max(0, _penWatchCount - 1);
        setWatchingPen(_penWatchCount > 0);
    }

    function setWatchingPen(active) {
        const next = Boolean(active);
        if (watchingPen === next) return;
        watchingPen = next;
        _syncWatchProc();
    }

    function _syncWatchProc() {
        const shouldRun = watchingPen && otdInstalled && daemonRunning && tablets.length > 0;
        if (shouldRun) {
            if (!watchProc.running) {
                watchProc.command = ["python3", _scriptPath, "otd-watch"];
                watchProc.running = true;
            }
        } else {
            if (watchProc.running) watchProc.running = false;
            penActive = false;
        }
    }

    function startAnalyze() {
        if (analyzeRecording) return;
        analyzeRecording = true;
        acquirePenWatch();
    }

    function stopAnalyze() {
        if (!analyzeRecording) return;
        analyzeRecording = false;
        _recomputeAnalyzeBounds();
        analyzeRevision += 1;
        releasePenWatch();
    }

    function clearAnalyze() {
        analyzeGrid = [];
        analyzeMaxBin = 0;
        analyzeTrail = [];
        analyzeSampleCount = 0;
        analyzeBounds = null;
        analyzeRevision += 1;
    }

    function _recomputeAnalyzeBounds() {
        const cols = analyzeGridCols;
        const rows = analyzeGridRows;
        if (analyzeSampleCount < 120 || analyzeGrid.length !== cols * rows) {
            analyzeBounds = null;
            return;
        }
        const xHist = new Array(cols).fill(0);
        const yHist = new Array(rows).fill(0);
        let total = 0;
        for (let r = 0; r < rows; ++r) {
            const rowOff = r * cols;
            for (let c = 0; c < cols; ++c) {
                const v = analyzeGrid[rowOff + c] || 0;
                if (v > 0) {
                    xHist[c] += v;
                    yHist[r] += v;
                    total += v;
                }
            }
        }
        if (total <= 0) {
            analyzeBounds = null;
            return;
        }
        const loTarget = total * 0.05;
        const hiTarget = total * 0.95;
        function pctRange(hist, n) {
            let acc = 0, lo = 0, hi = n - 1, loSet = false;
            for (let i = 0; i < n; ++i) {
                acc += hist[i];
                if (!loSet && acc >= loTarget) { lo = i; loSet = true; }
                if (acc >= hiTarget) { hi = i; break; }
            }
            return [lo / n, (hi + 1) / n];
        }
        const xr = pctRange(xHist, cols);
        const yr = pctRange(yHist, rows);
        analyzeBounds = { minX: xr[0], maxX: xr[1], minY: yr[0], maxY: yr[1] };
    }

    function _recordPenSample(nx, ny, prevActive) {
        const cols = analyzeGridCols;
        const rows = analyzeGridRows;
        if (analyzeGrid.length !== cols * rows) {
            analyzeGrid = new Array(cols * rows).fill(0);
        }
        const cx = Math.max(0, Math.min(1, nx));
        const cy = Math.max(0, Math.min(1, ny));
        const col = Math.min(cols - 1, Math.floor(cx * cols));
        const row = Math.min(rows - 1, Math.floor(cy * rows));
        const idx = row * cols + col;
        const nextBin = (analyzeGrid[idx] || 0) + 1;
        analyzeGrid[idx] = nextBin;
        if (nextBin > analyzeMaxBin) analyzeMaxBin = nextBin;

        // ponytail: 1500-point trail cap, raise or decimate if longer trails are requested
        const trail = analyzeTrail;
        const last = trail.length > 0 ? trail[trail.length - 1] : null;
        const dx = last ? (cx - last.x) : 1;
        const dy = last ? (cy - last.y) : 1;
        if (!prevActive || !last || (dx * dx + dy * dy) >= 0.000004) {
            trail.push({ x: cx, y: cy, brk: !prevActive });
            if (trail.length > 1500) trail.shift();
        }

        analyzeSampleCount += 1;
        if (analyzeSampleCount >= 120 && (analyzeSampleCount === 120 || analyzeSampleCount % 30 === 0)) {
            _recomputeAnalyzeBounds();
        }
        analyzeRevision += 1;
    }

    Component.onDestruction: {
        analyzeRecording = false;
        _penWatchCount = 0;
        _hotplugWatchCount = 0;
        watchingPen = false;
        if (watchProc.running) watchProc.running = false;
        if (hotplugProc.running) hotplugProc.running = false;
        hotplugDebounce.stop();
        hotplugRetryTimer.stop();
        if (confirmTimer.running) {
            confirmTimer.stop();
        }
    }

    function loadRepoPlugins(forceRefresh) {
        if (repoLoading) return;
        repoLoading = true;
        pluginStatus = "";
        const cmd = ["python3", _scriptPath, "otd-repo-list"];
        if (forceRefresh) cmd.push("--refresh");
        repoProc.outBuf = "";
        repoProc.errBuf = "";
        repoProc._stdoutDone = false;
        repoProc._stderrDone = false;
        repoProc._exited = false;
        repoProc.command = cmd;
        repoProc.running = false;
        repoProc.running = true;
    }

    function installPlugin(targetNameOrZip) {
        if (pluginBusy || !daemonRunning) return;
        pluginBusy = true;
        pluginStatus = "Installing plugin...";
        pluginOpProc.outBuf = "";
        pluginOpProc.errBuf = "";
        pluginOpProc._stdoutDone = false;
        pluginOpProc._stderrDone = false;
        pluginOpProc._exited = false;
        pluginOpProc._exitCode = -1;
        pluginOpProc.command = ["python3", _scriptPath, "otd-plugin-install", String(targetNameOrZip)];
        pluginOpProc.running = false;
        pluginOpProc.running = true;
    }

    function installLocalPluginZip() {
        if (pluginBusy || fileDialogProc.running) return;
        fileDialogProc._mode = "plugin-zip";
        fileDialogProc.command = ["zenity", "--file-selection", "--title=Install OpenTabletDriver Plugin (.zip)", "--file-filter=OpenTabletDriver Plugin (*.zip) | *.zip"];
        fileDialogProc.running = true;
    }

    function uninstallPlugin(folder) {
        if (pluginBusy || !daemonRunning) return;
        pluginBusy = true;
        pluginStatus = "Removing plugin...";
        pluginOpProc.outBuf = "";
        pluginOpProc.errBuf = "";
        pluginOpProc._stdoutDone = false;
        pluginOpProc._stderrDone = false;
        pluginOpProc._exited = false;
        pluginOpProc._exitCode = -1;
        pluginOpProc.command = ["python3", _scriptPath, "otd-plugin-uninstall", String(folder)];
        pluginOpProc.running = false;
        pluginOpProc.running = true;
    }

    function installMissingImportPlugins() {
        if (!missingImportPlugins || missingImportPlugins.length === 0 || pluginBusy) return;
        // Install sequentially starting from first missing plugin whose name matches repo
        const first = missingImportPlugins[0];
        if (first && first.name) {
            installPlugin(first.name);
        }
    }

    function refreshProfiles() {
        profileListProc.running = false;
        profileListProc.running = true;
    }

    function saveProfile(name) {
        if (!draftSettings) return;
        const clean = String(name || "").trim() || "default";
        const tmpFile = _runtimeDir + "/paithosh-otd-prof-save.json";
        const tab = activeTablet();
        const tname = tab ? tab.name : "";
        const payload = JSON.stringify(draftSettings);
        profileOpProc._kind = "save";
        profileOpProc.command = [
            "sh", "-c",
            'printf "%s" "$1" > "$2" && exec python3 "$3" tablet-profile-save "$4" "$2" --tablet "$5"',
            "_", payload, tmpFile, _scriptPath, clean, tname
        ];
        profileOpProc.outBuf = "";
        profileOpProc.errBuf = "";
        profileOpProc._stdoutDone = false;
        profileOpProc._stderrDone = false;
        profileOpProc._exited = false;
        profileOpProc._exitCode = -1;
        profileOpProc.running = false;
        profileOpProc.running = true;
        activeProfileName = clean;
    }

    function deleteProfile(name) {
        if (!name) return;
        profileOpProc._kind = "delete";
        profileOpProc.command = ["python3", _scriptPath, "tablet-profile-delete", String(name)];
        profileOpProc.outBuf = "";
        profileOpProc.errBuf = "";
        profileOpProc._stdoutDone = false;
        profileOpProc._stderrDone = false;
        profileOpProc._exited = false;
        profileOpProc._exitCode = -1;
        profileOpProc.running = false;
        profileOpProc.running = true;
    }

    function loadProfile(name) {
        const path = _configDir + "/tablet-profiles/" + String(name) + ".json";
        _runImportFromPath(path);
        activeProfileName = String(name);
    }

    function exportProfileToFile(name) {
        if (!draftSettings || fileDialogProc.running) return;
        const clean = String(name || activeProfileName || "paithosh-tablet").trim();
        const tmpFile = _runtimeDir + "/paithosh-otd-export-src.json";
        const payload = JSON.stringify(draftSettings);
        fileDialogProc._mode = "export-profile";
        fileDialogProc._pendingSrc = tmpFile;
        fileDialogProc.command = [
            "sh", "-c",
            'printf "%s" "$1" > "$2" && exec zenity --file-selection --save --confirm-overwrite --title="Export Tablet Config" --filename="$3.json"',
            "_", payload, tmpFile, clean
        ];
        fileDialogProc.running = true;
    }

    function copyProfileJson(name) {
        if (!draftSettings) return;
        const tmpFile = _runtimeDir + "/paithosh-otd-copy-src.json";
        const destFile = _runtimeDir + "/paithosh-otd-copy-out.json";
        const payload = JSON.stringify(draftSettings);
        Quickshell.execDetached([
            "sh", "-c",
            'printf "%s" "$1" > "$2" && python3 "$3" tablet-profile-export "$2" "$4" >/dev/null && wl-copy < "$4"',
            "_", payload, tmpFile, _scriptPath, destFile
        ]);
        profileStatus = "Config JSON copied to clipboard";
        profileStatusClearTimer.restart();
    }

    function importProfileFromFile() {
        if (fileDialogProc.running) return;
        fileDialogProc._mode = "import-profile";
        fileDialogProc.command = ["zenity", "--file-selection", "--title=Import Tablet Config (.json)", "--file-filter=Tablet Config (*.json) | *.json"];
        fileDialogProc.running = true;
    }

    function importProfileJson(rawJson) {
        const tmpAct = _runtimeDir + "/paithosh-otd-import-act.json";
        const monW = (CompositorService.monitorDetails && CompositorService.monitorDetails.length > 0) ? Number(CompositorService.monitorDetails[0].width || 1920) : 1920;
        const monH = (CompositorService.monitorDetails && CompositorService.monitorDetails.length > 0) ? Number(CompositorService.monitorDetails[0].height || 1080) : 1080;
        const tabJson = activeTablet() ? JSON.stringify(activeTablet()) : "{}";
        const actJson = JSON.stringify(draftSettings || appliedSettings || {});
        importProc.outBuf = "";
        importProc.errBuf = "";
        importProc._stdoutDone = false;
        importProc._stderrDone = false;
        importProc._exited = false;
        importProc._exitCode = -1;
        importProc.command = [
            "sh", "-c",
            'printf "%s" "$1" > "$2" && printf "%s" "$3" | exec python3 "$4" tablet-profile-import - --active-settings "$2" --tablet-json "$5" --monitor-w "$6" --monitor-h "$7"',
            "_", actJson, tmpAct, String(rawJson || ""), _scriptPath, tabJson, String(monW), String(monH)
        ];
        importProc.running = false;
        importProc.running = true;
    }

    function _runImportFromPath(srcPath) {
        const tmpAct = _runtimeDir + "/paithosh-otd-import-act.json";
        const monW = (CompositorService.monitorDetails && CompositorService.monitorDetails.length > 0) ? Number(CompositorService.monitorDetails[0].width || 1920) : 1920;
        const monH = (CompositorService.monitorDetails && CompositorService.monitorDetails.length > 0) ? Number(CompositorService.monitorDetails[0].height || 1080) : 1080;
        const tabJson = activeTablet() ? JSON.stringify(activeTablet()) : "{}";
        const actJson = JSON.stringify(draftSettings || appliedSettings || {});
        importProc.outBuf = "";
        importProc.errBuf = "";
        importProc._stdoutDone = false;
        importProc._stderrDone = false;
        importProc._exited = false;
        importProc._exitCode = -1;
        importProc.command = [
            "sh", "-c",
            'printf "%s" "$1" > "$2" && exec python3 "$3" tablet-profile-import "$4" --active-settings "$2" --tablet-json "$5" --monitor-w "$6" --monitor-h "$7"',
            "_", actJson, tmpAct, _scriptPath, srcPath, tabJson, String(monW), String(monH)
        ];
        importProc.running = false;
        importProc.running = true;
    }

    Timer {
        id: confirmTimer
        interval: 1000
        repeat: true
        onTriggered: {
            if (!root.awaitingConfirm) {
                stop();
                return;
            }
            if (root.confirmCountdown > 1) {
                root.confirmCountdown -= 1;
            } else {
                root.confirmCountdown = 0;
                root.revertPendingApply();
            }
        }
    }

    Timer {
        id: profileStatusClearTimer
        interval: 2600
        repeat: false
        onTriggered: root.profileStatus = ""
    }

    Process {
        id: statusProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.checked = true;
                try {
                    const d = JSON.parse((text || "").trim());
                    root.otdInstalled = Boolean(d.installed);
                    root.daemonRunning = Boolean(d.daemonRunning);
                    root.otdVersion = String(d.version || "");
                    root.tablets = Array.isArray(d.tablets) ? d.tablets : [];
                    if (root.selectedTabletIndex >= root.tablets.length) root.selectedTabletIndex = 0;
                    root.installedPlugins = Array.isArray(d.installedPlugins) ? d.installedPlugins : [];
                    root.filterSchemas = d.filterSchemas || ({});
                    if (d.settings && !root.hasDraftChanges && !root.awaitingConfirm) {
                        root.appliedSettings = d.settings;
                        root.draftSettings = root._clone(d.settings);
                        root.undoStack = [];
                        root.hasDraftChanges = false;
                    }
                    if (root.tablets.length === 0 && root.awaitingConfirm) {
                        confirmTimer.stop();
                        root.awaitingConfirm = false;
                    }
                    if (root.tablets.length === 0 && root._pendingHotplugAdd) {
                        root._pendingHotplugAdd = false;
                        hotplugRetryTimer.restart();
                    } else if (root.tablets.length > 0) {
                        root._pendingHotplugAdd = false;
                        hotplugRetryTimer.stop();
                    }
                    root._syncWatchProc();
                    root._syncHotplugProc();
                } catch (e) {
                    root.lastError = "Failed to inspect tablet driver state";
                }
            }
        }
    }

    Process {
        id: startDaemonProc
        command: ["sh", "-c", "systemctl --user daemon-reload >/dev/null 2>&1 || true; systemctl --user enable --now opentabletdriver.service"]
        onExited: (code) => {
            root.startingDaemon = false;
            if (code !== 0) {
                root.lastError = "Could not start tablet driver service";
            }
            Qt.callLater(root.refreshStatus);
        }
    }

    Process {
        id: detectProc
        command: ["python3", root._scriptPath, "otd-detect"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse((text || "").trim());
                    if (Array.isArray(d.tablets)) {
                        root.tablets = d.tablets;
                        root._syncWatchProc();
                    }
                } catch (e) {}
                root.refreshStatus();
            }
        }
    }

    Process {
        id: applyProc
        property var _callback: null
        property string outBuf: ""
        property string errBuf: ""
        property bool _stdoutDone: false
        property bool _stderrDone: false
        property bool _exited: false
        property int _exitCode: -1

        function tryFinish() {
            if (!_stdoutDone || !_stderrDone || !_exited) return;
            _exited = false;
            const cb = _callback;
            _callback = null;
            if (_exitCode === 0) {
                if (cb) cb(true, "");
            } else {
                let err = "Apply failed";
                try {
                    const parsed = JSON.parse((errBuf || "").trim());
                    if (parsed && parsed.error) err = parsed.error;
                } catch (e) {}
                if (cb) cb(false, err);
            }
        }
        stdout: StdioCollector { onStreamFinished: { applyProc.outBuf = text || ""; applyProc._stdoutDone = true; applyProc.tryFinish(); } }
        stderr: StdioCollector { onStreamFinished: { applyProc.errBuf = text || ""; applyProc._stderrDone = true; applyProc.tryFinish(); } }
        onExited: (code) => { applyProc._exitCode = code; applyProc._exited = true; applyProc.tryFinish(); }
    }

    Process { id: saveProc }
    Process { id: mirrorSaveProc }

    Timer {
        id: hotplugDebounce
        interval: 450
        repeat: false
        onTriggered: root.refreshStatus()
    }

    Timer {
        id: hotplugRetryTimer
        interval: 900
        repeat: false
        onTriggered: {
            if (root._hotplugWatchCount > 0 && root.daemonRunning && root.tablets.length === 0) {
                root.refreshStatus();
            }
        }
    }

    Process {
        id: hotplugProc
        running: false
        command: ["udevadm", "monitor", "--udev", "--subsystem-match=hidraw"]
        stdout: SplitParser {
            onRead: (line) => {
                const s = (line || "");
                if (s.indexOf(" add ") !== -1) {
                    root._pendingHotplugAdd = true;
                    hotplugDebounce.restart();
                } else if (s.indexOf(" remove ") !== -1) {
                    root._pendingHotplugAdd = false;
                    hotplugRetryTimer.stop();
                    hotplugDebounce.restart();
                }
            }
        }
    }

    Process {
        id: watchProc
        running: false
        stdinEnabled: true
        stdout: SplitParser {
            onRead: (line) => {
                const s = (line || "").trim();
                if (!s) return;
                try {
                    const ev = JSON.parse(s);
                    const prevActive = root.penActive;
                    root.penActive = Boolean(ev.active);
                    if (ev.active) {
                        const nx = Number(ev.normX || 0);
                        const ny = Number(ev.normY || 0);
                        root.penNormX = nx;
                        root.penNormY = ny;
                        root.penPressure = Number(ev.pressure || 0);
                        root.penButtons = Array.isArray(ev.buttons) ? ev.buttons : [];
                        if (root.analyzeRecording) {
                            root._recordPenSample(nx, ny, prevActive);
                        }
                    }
                } catch (e) {}
            }
        }
        onExited: root.penActive = false
    }

    Process {
        id: repoProc
        property string outBuf: ""
        property string errBuf: ""
        property bool _stdoutDone: false
        property bool _stderrDone: false
        property bool _exited: false
        function tryFinish() {
            if (!_stdoutDone || !_stderrDone || !_exited) return;
            _exited = false;
            root.repoLoading = false;
            try {
                const d = JSON.parse((outBuf || "").trim());
                if (Array.isArray(d.plugins)) root.repoPlugins = d.plugins;
            } catch (e) {
                root.pluginStatus = "Could not load plugin repository";
            }
        }
        stdout: StdioCollector { onStreamFinished: { repoProc.outBuf = text || ""; repoProc._stdoutDone = true; repoProc.tryFinish(); } }
        stderr: StdioCollector { onStreamFinished: { repoProc.errBuf = text || ""; repoProc._stderrDone = true; repoProc.tryFinish(); } }
        onExited: { repoProc._exited = true; repoProc.tryFinish(); }
    }

    Process {
        id: pluginOpProc
        property string outBuf: ""
        property string errBuf: ""
        property bool _stdoutDone: false
        property bool _stderrDone: false
        property bool _exited: false
        property int _exitCode: -1
        function tryFinish() {
            if (!_stdoutDone || !_stderrDone || !_exited) return;
            _exited = false;
            root.pluginBusy = false;
            if (_exitCode === 0) {
                root.pluginStatus = "Plugin updated";
                root.missingImportPlugins = [];
                root.refreshStatus();
                if (root.repoPlugins.length > 0) root.loadRepoPlugins(false);
            } else {
                let err = "Plugin operation failed";
                try {
                    const d = JSON.parse((errBuf || "").trim());
                    if (d && d.error) err = d.error;
                } catch (e) {}
                root.pluginStatus = err;
            }
        }
        stdout: StdioCollector { onStreamFinished: { pluginOpProc.outBuf = text || ""; pluginOpProc._stdoutDone = true; pluginOpProc.tryFinish(); } }
        stderr: StdioCollector { onStreamFinished: { pluginOpProc.errBuf = text || ""; pluginOpProc._stderrDone = true; pluginOpProc.tryFinish(); } }
        onExited: (code) => { pluginOpProc._exitCode = code; pluginOpProc._exited = true; pluginOpProc.tryFinish(); }
    }

    Process {
        id: profileListProc
        command: ["python3", root._scriptPath, "tablet-profile-list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse((text || "").trim());
                    if (Array.isArray(d.profiles)) root.profiles = d.profiles;
                } catch (e) {}
            }
        }
    }

    Process {
        id: profileOpProc
        property string _kind: ""
        property string outBuf: ""
        property string errBuf: ""
        property bool _stdoutDone: false
        property bool _stderrDone: false
        property bool _exited: false
        property int _exitCode: -1
        function tryFinish() {
            if (!_stdoutDone || !_stderrDone || !_exited) return;
            _exited = false;
            if (_exitCode === 0) {
                root.profileStatus = _kind === "delete" ? "Profile deleted" : "Profile saved";
                profileStatusClearTimer.restart();
                root.refreshProfiles();
            } else {
                root.profileStatus = "Profile operation failed";
            }
        }
        stdout: StdioCollector { onStreamFinished: { profileOpProc.outBuf = text || ""; profileOpProc._stdoutDone = true; profileOpProc.tryFinish(); } }
        stderr: StdioCollector { onStreamFinished: { profileOpProc.errBuf = text || ""; profileOpProc._stderrDone = true; profileOpProc.tryFinish(); } }
        onExited: (code) => { profileOpProc._exitCode = code; profileOpProc._exited = true; profileOpProc.tryFinish(); }
    }

    Process {
        id: importProc
        property string outBuf: ""
        property string errBuf: ""
        property bool _stdoutDone: false
        property bool _stderrDone: false
        property bool _exited: false
        property int _exitCode: -1
        function tryFinish() {
            if (!_stdoutDone || !_stderrDone || !_exited) return;
            _exited = false;
            if (_exitCode === 0) {
                try {
                    const d = JSON.parse((outBuf || "").trim());
                    if (d.adaptedSettings) {
                        root.pushUndoSnapshot();
                        root.draftSettings = d.adaptedSettings;
                        root._syncDirtyFlag();
                        root.missingImportPlugins = Array.isArray(d.missingPlugins) ? d.missingPlugins : [];
                        root.profileStatus = d.clamped
                            ? "Imported & clamped to tablet bounds (Review & Apply)"
                            : "Config adapted to draft (Review & Apply)";
                        profileStatusClearTimer.restart();
                    }
                    return;
                } catch (e) {}
            }
            let err = "Import failed";
            try {
                const pe = JSON.parse((errBuf || "").trim());
                if (pe && pe.error) err = pe.error;
            } catch (e) {}
            root.profileStatus = err;
        }
        stdout: StdioCollector { onStreamFinished: { importProc.outBuf = text || ""; importProc._stdoutDone = true; importProc.tryFinish(); } }
        stderr: StdioCollector { onStreamFinished: { importProc.errBuf = text || ""; importProc._stderrDone = true; importProc.tryFinish(); } }
        onExited: (code) => { importProc._exitCode = code; importProc._exited = true; importProc.tryFinish(); }
    }

    Process {
        id: fileDialogProc
        property string _mode: ""
        property string _pendingSrc: ""
        stdout: StdioCollector {
            onStreamFinished: {
                const chosen = (text || "").trim();
                if (!chosen) return;
                if (fileDialogProc._mode === "plugin-zip") {
                    root.installPlugin(chosen);
                } else if (fileDialogProc._mode === "import-profile") {
                    root._runImportFromPath(chosen);
                } else if (fileDialogProc._mode === "export-profile") {
                    exportProc.command = ["python3", root._scriptPath, "tablet-profile-export", fileDialogProc._pendingSrc, chosen];
                    exportProc.running = false;
                    exportProc.running = true;
                }
            }
        }
    }

    Process {
        id: exportProc
        onExited: (code) => {
            if (code === 0) {
                root.profileStatus = "Config exported";
                profileStatusClearTimer.restart();
            } else {
                root.profileStatus = "Export failed";
            }
        }
    }
}
