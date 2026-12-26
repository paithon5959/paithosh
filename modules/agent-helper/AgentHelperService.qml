import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root

    required property var api
    required property string moduleId
    required property string moduleDir

    property var pendingQuestions: []
    property var plans: []
    property var sessions: []
    property bool hooksInstalled: false
    property string socketPath: ""
    property bool daemonConnected: false
    property bool autoOpenOnQuestion: true
    property bool themeSyncEnabled: true
    property var themeSync: ({})
    property string requestedSection: ""
    property int revision: 0

    property string _lastQuestionId: ""
    property string _lastPlanId: ""
    property bool _destroying: false

    function _syncStatusPill() {
        if (_destroying || !api) return;
        if (pendingQuestions.length > 0) {
            const count = pendingQuestions.length;
            api.setStatus(moduleId, {
                icon: "message-square",
                text: count === 1 ? "Agent asks" : (count + " questions"),
                tone: "warn",
                onClick: function() {
                    root.requestedSection = "questions";
                    api.openModule(moduleId, { section: "questions" });
                }
            });
        } else if (plans.length > 0 && plans[0] && plans[0].awaitingApproval) {
            api.setStatus(moduleId, {
                icon: "file",
                text: "Approve plan",
                tone: "warn",
                onClick: function() {
                    root.requestedSection = "plans";
                    api.openModule(moduleId, { section: "plans" });
                }
            });
        } else if (plans.length > 0 && plans[0] && plans[0].id !== _lastPlanId) {
            _lastPlanId = String(plans[0].id || "");
            api.setStatus(moduleId, {
                icon: "file",
                text: "Plan ready",
                tone: "info",
                autoHideMs: 12000,
                onClick: function() {
                    root.requestedSection = "plans";
                    api.openModule(moduleId, { section: "plans" });
                }
            });
        } else {
            api.clearStatus(moduleId);
        }
    }

    function _handleDaemonLine(line) {
        const raw = String(line || "").trim();
        if (raw === "") return;
        let msg = null;
        try {
            msg = JSON.parse(raw);
        } catch (e) {
            return;
        }
        if (!msg || msg.event !== "state") return;

        const nextQuestions = Array.isArray(msg.pendingQuestions) ? msg.pendingQuestions : [];
        const nextPlans = Array.isArray(msg.plans) ? msg.plans : [];
        const nextSessions = Array.isArray(msg.sessions) ? msg.sessions : [];

        const topQId = nextQuestions.length > 0 && nextQuestions[0] ? String(nextQuestions[0].requestId || "") : "";
        const isNewQuestion = topQId !== "" && topQId !== _lastQuestionId;
        if (topQId !== "") _lastQuestionId = topQId;
        if (nextQuestions.length === 0) _lastQuestionId = "";

        if (_lastPlanId === "" && nextPlans.length > 0 && nextPlans[0]) {
            _lastPlanId = String(nextPlans[0].id || "");
        }

        root.hooksInstalled = Boolean(msg.hooksInstalled);
        root.socketPath = String(msg.socketPath || "");
        root.pendingQuestions = nextQuestions;
        root.plans = nextPlans;
        root.sessions = nextSessions;
        if (msg.themeSync && typeof msg.themeSync === "object") {
            root.themeSync = msg.themeSync;
        }
        root.daemonConnected = true;
        root.revision += 1;

        _syncStatusPill();

        if (isNewQuestion && root.autoOpenOnQuestion && api) {
            root.requestedSection = "questions";
            api.openModule(moduleId, { section: "questions" });
        }
    }

    function _sendCmd(obj) {
        if (!daemonProc.running) return false;
        try {
            daemonProc.write(JSON.stringify(obj) + "\n");
            return true;
        } catch (e) {
            return false;
        }
    }

    function answerQuestion(requestId, answers) {
        if (!requestId) return false;
        return _sendCmd({ cmd: "reply", requestId: String(requestId), answers: answers || {} });
    }

    function dismissQuestion(requestId) {
        if (!requestId) return false;
        return _sendCmd({ cmd: "dismiss", requestId: String(requestId) });
    }

    function approvePlan(requestId) {
        if (!requestId) return false;
        return _sendCmd({ cmd: "approve-plan", requestId: String(requestId) });
    }

    function rejectPlan(requestId, feedback) {
        if (!requestId) return false;
        return _sendCmd({ cmd: "reject-plan", requestId: String(requestId), feedback: String(feedback || "") });
    }

    function setHooksEnabled(enable) {
        return _sendCmd({ cmd: enable ? "install-hooks" : "uninstall-hooks" });
    }

    function refreshState() {
        return _sendCmd({ cmd: "refresh" });
    }

    function _saveConfig() {
        if (!api) return;
        api.writeConfig(moduleId, {
            autoOpenOnQuestion: root.autoOpenOnQuestion,
            themeSyncEnabled: root.themeSyncEnabled
        });
    }

    function setAutoOpenOnQuestion(val) {
        const next = Boolean(val);
        if (root.autoOpenOnQuestion === next) return;
        root.autoOpenOnQuestion = next;
        _saveConfig();
    }

    function setThemeSyncEnabled(val) {
        const next = Boolean(val);
        if (root.themeSyncEnabled === next) return;
        root.themeSyncEnabled = next;
        _saveConfig();
        _sendCmd({ cmd: "set-theme-sync", enabled: next });
    }

    function syncThemeNow() {
        return _sendCmd({ cmd: "sync-theme" });
    }

    Process {
        id: daemonProc
        command: ["paithosh", "__internal", "agent-helper", "daemon"]
        stdinEnabled: true
        running: false
        stdout: SplitParser {
            onRead: function(line) {
                root._handleDaemonLine(line);
            }
        }
        onStarted: {
            root._sendCmd({ cmd: "set-theme-sync", enabled: root.themeSyncEnabled });
        }
        onExited: function() {
            root.daemonConnected = false;
            if (!root._destroying) {
                restartTimer.restart();
            }
        }
    }

    Timer {
        id: restartTimer
        interval: 2500
        repeat: false
        onTriggered: {
            if (!root._destroying && !daemonProc.running) {
                daemonProc.running = true;
            }
        }
    }

    Component.onCompleted: {
        if (api) {
            api.readConfig(moduleId, { autoOpenOnQuestion: true, themeSyncEnabled: true }, function(cfg) {
                if (cfg && typeof cfg.autoOpenOnQuestion === "boolean") {
                    root.autoOpenOnQuestion = cfg.autoOpenOnQuestion;
                }
                if (cfg && typeof cfg.themeSyncEnabled === "boolean") {
                    root.themeSyncEnabled = cfg.themeSyncEnabled;
                    root._sendCmd({ cmd: "set-theme-sync", enabled: root.themeSyncEnabled });
                }
            });
            api.on("module:" + moduleId + ":open", moduleId, function(params) {
                if (params && typeof params === "object" && params.section) {
                    root.requestedSection = String(params.section);
                }
            });
        }
        daemonProc.running = true;
    }

    Component.onDestruction: {
        _destroying = true;
        restartTimer.stop();
        if (daemonProc.running) {
            daemonProc.running = false;
        }
        if (api) {
            api.offAll(moduleId);
            api.clearStatus(moduleId);
        }
    }
}
