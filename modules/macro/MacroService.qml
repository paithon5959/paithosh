import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root

    required property var api
    required property string moduleId
    required property string moduleDir

    readonly property string scriptPath: moduleDir + "/scripts/paithosh-macro.py"
    readonly property string profilesDir: (Quickshell.env("HOME") || "") + "/.config/paithosh/appconfig/macro/profiles"

    // Persistent profiles & settings
    property var profiles: [] // [{ id, name, createdAt, durationMs, eventCount, keyCount, mouseClickCount, mouseMoveCount, stepCount }]
    property string selectedProfileId: ""
    property var selectedSteps: []

    property int countdownSec: 3
    property string loopMode: "once" // "once" | "count" | "infinite"
    property int loopCount: 3
    property real playbackSpeed: 1.0
    property string stopKey: "F12"
    property int stopKeyCode: 88
    property bool bindingStopKey: false

    // Runtime state
    property string phase: "idle" // "idle" | "countdown" | "recording" | "playing"
    property string pendingAction: "" // "record" | "play"
    property string activeProfileId: ""
    property string activeProfileName: ""
    property int countdownRemaining: 0
    property int elapsedMs: 0
    property int liveEventCount: 0
    property int liveKeyCount: 0
    property int liveMouseClickCount: 0
    property real playProgress: 0.0
    property int currentLoop: 0
    property int totalLoops: 1

    // Input permissions & status
    property bool permissionDenied: false
    property bool grantingAccess: false
    property string grantError: ""
    property int keyboardCount: 0
    property int mouseCount: 0
    property string statusMessage: ""
    property string statusTone: "" // "" | "ok" | "warn" | "danger"

    property bool _configLoaded: false
    property bool _destroyed: false
    property string _recordingTargetId: ""
    property string _recordingTargetName: ""
    property bool _recordingOverwrite: false

    signal grantFinished(bool ok, string errorText)

    readonly property var selectedProfile: {
        for (let i = 0; i < profiles.length; i++) {
            if (profiles[i].id === selectedProfileId) return profiles[i];
        }
        return null;
    }

    function profileFilePath(id) {
        const clean = String(id || "").replace(/[^a-zA-Z0-9_-]/g, "");
        return profilesDir + "/" + clean + ".json";
    }

    function formatDuration(ms) {
        const n = Math.max(0, Number(ms) || 0);
        if (n < 1000) return n + " ms";
        const secs = n / 1000.0;
        if (secs < 60) return secs.toFixed(2) + " s";
        const m = Math.floor(secs / 60);
        const s = Math.floor(secs % 60);
        return m + ":" + (s < 10 ? "0" : "") + s;
    }

    function _makeId() {
        return "m_" + Date.now().toString(36) + "_" + Math.floor(Math.random() * 10000).toString(36);
    }

    function _syncIsland() {
        if (_destroyed || !api) return;
        if (phase === "countdown") {
            api.clearProgress(moduleId);
            api.clearSplitPill(moduleId);
            api.setStatus(moduleId, {
                icon: "clock",
                text: (pendingAction === "record" ? "Recording in " : "Playing in ") + countdownRemaining + "s",
                tone: "warn",
                onClick: function() { api.openModule(moduleId); }
            });
        } else if (phase === "recording") {
            api.clearProgress(moduleId);
            api.clearStatus(moduleId);
            api.setSplitPill(moduleId, {
                icon: "circle-dot",
                text: "REC " + formatDuration(elapsedMs) + " • " + stopKey,
                tone: "danger",
                actionIcon: "square-rounded",
                onClick: function() { api.openModule(moduleId); },
                onActionClick: function() { root.stopActive(); }
            });
        } else if (phase === "playing") {
            api.clearStatus(moduleId);
            const loopText = totalLoops === 0
                ? ("Loop " + currentLoop)
                : (totalLoops > 1 ? (currentLoop + "/" + totalLoops) : "");
            const label = activeProfileName + (loopText ? (" • " + loopText) : "");
            api.setProgress(moduleId, {
                icon: "play",
                text: label,
                progress: playProgress,
                indeterminate: totalLoops === 0,
                tone: "accent",
                onClick: function() { api.openModule(moduleId); }
            });
            api.setSplitPill(moduleId, {
                icon: "play",
                text: label,
                tone: "accent",
                actionIcon: "square-rounded",
                onClick: function() { api.openModule(moduleId); },
                onActionClick: function() { root.stopActive(); }
            });
        } else {
            api.clearStatus(moduleId);
            api.clearSplitPill(moduleId);
            api.clearProgress(moduleId);
        }
    }

    function probeDevices() {
        if (_destroyed || probeProc.running) return;
        probeProc.command = ["python3", scriptPath, "probe"];
        probeProc.running = true;
    }

    function selectProfile(id) {
        const pid = String(id || "");
        if (selectedProfileId === pid && selectedSteps.length > 0) return;
        selectedProfileId = pid;
        selectedSteps = [];
        if (pid !== "") {
            inspectProfile(pid);
        }
    }

    function inspectProfile(id) {
        if (_destroyed || !id) return;
        if (inspectProc.running) inspectProc.running = false;
        inspectProc.command = ["python3", scriptPath, "inspect", "--profile", profileFilePath(id)];
        inspectProc.running = true;
    }

    function startRecording(name, overwriteId) {
        if (_destroyed || phase !== "idle") return;
        if (permissionDenied) {
            statusMessage = "Input access required before recording.";
            statusTone = "warn";
            return;
        }
        const trimmed = String(name || "").trim();
        const targetId = overwriteId ? String(overwriteId) : _makeId();
        let targetName = trimmed;
        if (!targetName) {
            targetName = "Profile " + (profiles.length + 1);
        }
        _recordingTargetId = targetId;
        _recordingTargetName = targetName;
        _recordingOverwrite = !!overwriteId;

        pendingAction = "record";
        activeProfileId = targetId;
        activeProfileName = targetName;
        elapsedMs = 0;
        liveEventCount = 0;
        liveKeyCount = 0;
        liveMouseClickCount = 0;
        statusMessage = "";
        statusTone = "";
        phase = countdownSec > 0 ? "countdown" : "recording";
        countdownRemaining = countdownSec;
        _syncIsland();

        macroProc.command = [
            "python3", scriptPath, "record",
            "--out", profileFilePath(targetId),
            "--stop-key", stopKeyCode > 0 ? String(stopKeyCode) : stopKey,
            "--countdown", String(countdownSec)
        ];
        macroProc.stdinEnabled = true;
        macroProc.running = true;
    }

    function playProfile(id) {
        if (_destroyed || phase !== "idle") return;
        const pid = String(id || selectedProfileId || "");
        if (!pid) return;
        if (permissionDenied) {
            statusMessage = "Input access required before playback.";
            statusTone = "warn";
            return;
        }
        let prof = null;
        for (let i = 0; i < profiles.length; i++) {
            if (profiles[i].id === pid) { prof = profiles[i]; break; }
        }
        if (!prof) return;

        const loops = loopMode === "infinite" ? 0 : (loopMode === "count" ? Math.max(1, loopCount) : 1);
        pendingAction = "play";
        activeProfileId = prof.id;
        activeProfileName = prof.name;
        playProgress = 0.0;
        currentLoop = 1;
        totalLoops = loops;
        statusMessage = "";
        statusTone = "";
        phase = countdownSec > 0 ? "countdown" : "playing";
        countdownRemaining = countdownSec;
        _syncIsland();

        macroProc.command = [
            "python3", scriptPath, "play",
            "--profile", profileFilePath(prof.id),
            "--stop-key", stopKeyCode > 0 ? String(stopKeyCode) : stopKey,
            "--countdown", String(countdownSec),
            "--loops", String(loops),
            "--speed", Number(playbackSpeed).toFixed(2)
        ];
        macroProc.stdinEnabled = true;
        macroProc.running = true;
    }

    function stopActive() {
        if (!macroProc.running) {
            phase = "idle";
            pendingAction = "";
            _syncIsland();
            return;
        }
        try {
            macroProc.write("stop\n");
        } catch (e) {
            macroProc.running = false;
        }
    }

    function renameProfile(id, newName) {
        const clean = String(newName || "").trim();
        if (!clean) return false;
        const next = [];
        for (let i = 0; i < profiles.length; i++) {
            const p = profiles[i];
            if (p.id === id) {
                next.push(Object.assign({}, p, { name: clean }));
            } else {
                next.push(p);
            }
        }
        profiles = next;
        saveConfig();
        return true;
    }

    function deleteProfile(id) {
        const pid = String(id || "");
        if (!pid) return;
        const next = [];
        for (let i = 0; i < profiles.length; i++) {
            if (profiles[i].id !== pid) next.push(profiles[i]);
        }
        profiles = next;
        if (selectedProfileId === pid) {
            selectedProfileId = next.length > 0 ? next[0].id : "";
            selectedSteps = [];
            if (selectedProfileId !== "") inspectProfile(selectedProfileId);
        }
        saveConfig();

        if (deleteProc.running) deleteProc.running = false;
        deleteProc.command = ["python3", scriptPath, "delete", "--profile", profileFilePath(pid)];
        deleteProc.running = true;
    }

    function setCountdownSec(val) {
        countdownSec = Math.max(0, Math.min(10, Number(val) || 0));
        saveConfig();
    }

    function setLoopMode(mode) {
        if (mode !== "once" && mode !== "count" && mode !== "infinite") return;
        loopMode = mode;
        saveConfig();
    }

    function setLoopCount(val) {
        loopCount = Math.max(2, Math.min(100, Math.round(Number(val) || 2)));
        saveConfig();
    }

    function setPlaybackSpeed(val) {
        const clamped = Math.max(0.5, Math.min(2.0, Number(val) || 1.0));
        playbackSpeed = Math.round(clamped * 20) / 20;
        saveConfig();
    }

    function setStopKey(keyName, keyCode) {
        stopKey = String(keyName || "F12");
        stopKeyCode = (keyCode !== undefined && Number(keyCode) > 0) ? Number(keyCode) : 0;
        saveConfig();
    }

    function startBindStopKey() {
        if (_destroyed || phase !== "idle" || permissionDenied) return;
        if (bindingStopKey) {
            cancelBindStopKey();
            return;
        }
        bindingStopKey = true;
        bindProc.command = ["python3", scriptPath, "capture-key", "--timeout", "10"];
        bindProc.stdinEnabled = true;
        bindProc.running = true;
    }

    function cancelBindStopKey() {
        if (!bindProc.running) {
            bindingStopKey = false;
            return;
        }
        try {
            bindProc.write("stop\n");
        } catch (e) {
            bindProc.running = false;
        }
        bindingStopKey = false;
    }

    function grantInputAccess(password) {
        if (grantingAccess) return;
        const user = Quickshell.env("USER") || "";
        if (!user) return;
        if (!password || String(password).length === 0) {
            grantError = "Password cannot be empty";
            grantFinished(false, grantError);
            return;
        }
        grantError = "";
        grantingAccess = true;
        grantProc.command = [
            "sudo", "-S", "-k", "-p", "", "sh", "-c",
            "usermod -aG input \"$1\" && (command -v setfacl >/dev/null 2>&1 && setfacl -m \"u:$1:r\" /dev/input/event* && setfacl -m \"u:$1:rw\" /dev/uinput || true)",
            "sh", user
        ];
        grantProc.stdinEnabled = true;
        grantProc.running = true;
        grantProc.write(String(password) + "\n");
        grantProc.stdinEnabled = false;
    }

    function loadConfig() {
        if (!api || !api.readConfig) {
            _configLoaded = true;
            return;
        }
        const defaults = {
            profiles: [],
            countdownSec: 3,
            loopMode: "once",
            loopCount: 3,
            playbackSpeed: 1.0,
            stopKey: "F12",
            stopKeyCode: 88
        };
        api.readConfig(moduleId, defaults, function(data, ok) {
            if (ok && data) {
                if (Array.isArray(data.profiles)) profiles = data.profiles;
                if (data.countdownSec !== undefined) countdownSec = Number(data.countdownSec);
                if (data.loopMode) loopMode = String(data.loopMode);
                if (data.loopCount !== undefined) loopCount = Number(data.loopCount);
                if (data.playbackSpeed !== undefined) playbackSpeed = Number(data.playbackSpeed);
                if (data.stopKey) stopKey = String(data.stopKey);
                if (data.stopKeyCode !== undefined) stopKeyCode = Number(data.stopKeyCode);
            }
            _configLoaded = true;
            if (profiles.length > 0 && selectedProfileId === "") {
                selectProfile(profiles[0].id);
            }
        });
    }

    function saveConfig() {
        if (!_configLoaded || !api || !api.writeConfig) return;
        api.writeConfig(moduleId, {
            profiles: profiles,
            countdownSec: countdownSec,
            loopMode: loopMode,
            loopCount: loopCount,
            playbackSpeed: playbackSpeed,
            stopKey: stopKey,
            stopKeyCode: stopKeyCode
        });
    }

    Process {
        id: probeProc
        stdout: SplitParser {
            onRead: function(line) {
                const raw = (line || "").trim();
                if (!raw) return;
                try {
                    const msg = JSON.parse(raw);
                    if (msg.type === "probe") {
                        root.permissionDenied = !msg.ok;
                        root.keyboardCount = Number(msg.keyboards) || 0;
                        root.mouseCount = Number(msg.mice) || 0;
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: inspectProc
        stdout: SplitParser {
            onRead: function(line) {
                const raw = (line || "").trim();
                if (!raw) return;
                try {
                    const msg = JSON.parse(raw);
                    if (msg.type === "inspect" && Array.isArray(msg.steps)) {
                        root.selectedSteps = msg.steps;
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: deleteProc
    }

    Process {
        id: bindProc
        stdout: SplitParser {
            onRead: function(line) {
                const raw = (line || "").trim();
                if (!raw) return;
                try {
                    const msg = JSON.parse(raw);
                    if (msg.type === "captured" && msg.code) {
                        root.setStopKey(String(msg.label || ("Key " + msg.code)), Number(msg.code));
                        root.statusMessage = "Stop key bound to " + root.stopKey;
                        root.statusTone = "ok";
                        if (root.api) root.api.playSound("success");
                    } else if (msg.type === "error" && msg.code === "permission_denied") {
                        root.permissionDenied = true;
                    }
                } catch (e) {}
            }
        }
        onExited: function(_code) {
            root.bindingStopKey = false;
        }
    }

    Process {
        id: grantProc
        onExited: function(code) {
            root.grantingAccess = false;
            if (code === 0) {
                root.permissionDenied = false;
                root.grantError = "";
                root.grantFinished(true, "");
                root.probeDevices();
            } else {
                root.grantError = "Authentication failed. Check your password and try again.";
                root.grantFinished(false, root.grantError);
            }
        }
    }

    Process {
        id: macroProc
        stdout: SplitParser {
            onRead: function(line) {
                const raw = (line || "").trim();
                if (!raw) return;
                try {
                    const msg = JSON.parse(raw);
                    if (msg.type === "countdown") {
                        root.phase = "countdown";
                        root.countdownRemaining = Number(msg.remaining) || 0;
                        if (root.api) root.api.playSound("pop");
                        root._syncIsland();
                    } else if (msg.type === "recording") {
                        root.phase = "recording";
                        root.elapsedMs = 0;
                        if (root.api) root.api.playSound("notify");
                        root._syncIsland();
                    } else if (msg.type === "tick") {
                        root.elapsedMs = Number(msg.elapsedMs) || 0;
                        root.liveEventCount = Number(msg.eventCount) || 0;
                        root.liveKeyCount = Number(msg.keyCount) || 0;
                        root.liveMouseClickCount = Number(msg.mouseClickCount) || 0;
                        root._syncIsland();
                    } else if (msg.type === "saved") {
                        const m = msg.meta || {};
                        const entry = {
                            id: root._recordingTargetId,
                            name: root._recordingTargetName,
                            createdAt: Date.now(),
                            durationMs: Number(m.durationMs) || 0,
                            eventCount: Number(m.eventCount) || 0,
                            keyCount: Number(m.keyCount) || 0,
                            mouseClickCount: Number(m.mouseClickCount) || 0,
                            mouseMoveCount: Number(m.mouseMoveCount) || 0,
                            stepCount: Number(m.stepCount) || 0
                        };
                        const next = [];
                        let replaced = false;
                        for (let i = 0; i < root.profiles.length; i++) {
                            if (root.profiles[i].id === entry.id) {
                                next.push(entry);
                                replaced = true;
                            } else {
                                next.push(root.profiles[i]);
                            }
                        }
                        if (!replaced) next.unshift(entry);
                        root.profiles = next;
                        root.selectedProfileId = entry.id;
                        root.selectedSteps = Array.isArray(msg.steps) ? msg.steps : [];
                        root.saveConfig();
                        root.statusMessage = "Saved \"" + entry.name + "\" (" + root.formatDuration(entry.durationMs) + ")";
                        root.statusTone = "ok";
                        if (root.api) root.api.playSound("success");
                    } else if (msg.type === "playing") {
                        root.phase = "playing";
                        root.playProgress = 0.0;
                        if (root.api) root.api.playSound("pop");
                        root._syncIsland();
                    } else if (msg.type === "progress") {
                        root.currentLoop = Number(msg.loop) || 1;
                        root.totalLoops = Number(msg.totalLoops);
                        root.playProgress = Number(msg.progress) || 0.0;
                        root._syncIsland();
                    } else if (msg.type === "finished") {
                        root.statusMessage = "Finished playing \"" + root.activeProfileName + "\"";
                        root.statusTone = "ok";
                        if (root.api) root.api.playSound("done");
                    } else if (msg.type === "stopped") {
                        root.statusMessage = "Stopped playback";
                        root.statusTone = "warn";
                        if (root.api) root.api.playSound("pop");
                    } else if (msg.type === "cancelled") {
                        root.statusMessage = "Cancelled";
                        root.statusTone = "";
                    } else if (msg.type === "error") {
                        if (msg.code === "permission_denied") {
                            root.permissionDenied = true;
                        }
                        root.statusMessage = String(msg.message || "Macro error");
                        root.statusTone = "danger";
                        if (root.api) root.api.playSound("error");
                    }
                } catch (e) {}
            }
        }
        onExited: function(_code) {
            root.phase = "idle";
            root.pendingAction = "";
            root.countdownRemaining = 0;
            root._syncIsland();
        }
    }

    Component.onCompleted: {
        loadConfig();
        probeDevices();
    }

    Component.onDestruction: {
        _destroyed = true;
        if (macroProc.running) macroProc.running = false;
        if (probeProc.running) probeProc.running = false;
        if (inspectProc.running) inspectProc.running = false;
        if (deleteProc.running) deleteProc.running = false;
        if (bindProc.running) bindProc.running = false;
        if (grantProc.running) grantProc.running = false;
        if (api && api.cleanupModule) api.cleanupModule(moduleId);
    }
}
