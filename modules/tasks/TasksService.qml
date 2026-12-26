import QtQuick
import Quickshell

Scope {
    id: root

    required property var api
    required property string moduleId
    required property string moduleDir

    property var tasks: []
    property int revision: 0
    property string statusBanner: ""
    property string statusTone: "" // "ok" | "warn" | ""
    property bool alarmActive: false
    property int _dateTick: 0

    readonly property string todayIso: {
        void root._dateTick;
        return _formatDateIso(new Date());
    }
    readonly property string tomorrowIso: {
        void root._dateTick;
        const d = new Date();
        d.setDate(d.getDate() + 1);
        return _formatDateIso(d);
    }

    readonly property bool hasArmedReminders: {
        void revision;
        for (let i = 0; i < tasks.length; ++i) {
            const t = tasks[i];
            if (t && !t.done && t.remind && !t.reminded && t.time && t.time !== "") {
                return true;
            }
        }
        return false;
    }

    function _pad2(n) {
        return n < 10 ? ("0" + n) : String(n);
    }

    function _formatDateIso(d) {
        return d.getFullYear() + "-" + _pad2(d.getMonth() + 1) + "-" + _pad2(d.getDate());
    }

    function normalizeTime(raw) {
        const s = String(raw || "").trim();
        if (s === "") return "";
        let h = -1;
        let m = 0;
        const colon = /^(\d{1,2}):(\d{1,2})$/.exec(s);
        const compact = /^(\d{2})(\d{2})$/.exec(s);
        const hourOnly = /^(\d{1,2})$/.exec(s);
        if (colon) {
            h = parseInt(colon[1], 10);
            m = parseInt(colon[2], 10);
        } else if (compact) {
            h = parseInt(compact[1], 10);
            m = parseInt(compact[2], 10);
        } else if (hourOnly) {
            h = parseInt(hourOnly[1], 10);
            m = 0;
        } else {
            return null;
        }
        if (isNaN(h) || isNaN(m) || h < 0 || h > 23 || m < 0 || m > 59) return null;
        return _pad2(h) + ":" + _pad2(m);
    }

    function _taskTimestamp(t) {
        if (!t || !t.date || !t.time) return -1;
        const dp = String(t.date).split("-");
        const tp = String(t.time).split(":");
        if (dp.length !== 3 || tp.length !== 2) return -1;
        const dt = new Date(
            parseInt(dp[0], 10),
            parseInt(dp[1], 10) - 1,
            parseInt(dp[2], 10),
            parseInt(tp[0], 10),
            parseInt(tp[1], 10),
            0,
            0
        );
        return isNaN(dt.getTime()) ? -1 : dt.getTime();
    }

    function isOverdue(t) {
        if (!t || t.done || !t.time) return false;
        const ts = _taskTimestamp(t);
        return ts > 0 && ts < Date.now();
    }

    function _sortTasks(list) {
        const copy = list.slice();
        copy.sort(function(a, b) {
            if (Boolean(a.done) !== Boolean(b.done)) return a.done ? 1 : -1;
            const ad = a.date || "9999-99-99";
            const bd = b.date || "9999-99-99";
            if (ad !== bd) return ad < bd ? -1 : 1;
            const at = a.time || "99:99";
            const bt = b.time || "99:99";
            if (at !== bt) return at < bt ? -1 : 1;
            return (b.createdAt || 0) - (a.createdAt || 0);
        });
        return copy;
    }

    function _showBanner(msg, tone) {
        root.statusBanner = String(msg || "");
        root.statusTone = tone || "ok";
        if (root.statusBanner !== "") {
            bannerTimer.restart();
        }
    }

    function clearBanner() {
        bannerTimer.stop();
        root.statusBanner = "";
        root.statusTone = "";
    }

    function stopAlarm() {
        root.alarmActive = false;
        alarmTimer.stop();
        if (root.api && typeof root.api.clearStatus === "function") {
            root.api.clearStatus(root.moduleId);
        }
    }

    function _save() {
        if (!root.api || typeof root.api.writeConfig !== "function") return;
        root.api.writeConfig(root.moduleId, {
            version: 1,
            tasks: root.tasks
        });
    }

    function addTask(title, dateIso, timeRaw, remind) {
        const cleanTitle = String(title || "").trim();
        if (cleanTitle === "") return false;

        const normTime = normalizeTime(timeRaw);
        if (normTime === null) {
            _showBanner("Invalid time format. Use HH:MM (e.g. 14:30)", "warn");
            return false;
        }

        const useRemind = Boolean(remind) && normTime !== "";
        const cleanDate = (dateIso && String(dateIso).trim() !== "") ? String(dateIso).trim() : root.todayIso;
        const now = Date.now();
        const item = {
            id: "t_" + now + "_" + Math.floor(Math.random() * 1000),
            title: cleanTitle,
            date: cleanDate,
            time: normTime,
            remind: useRemind,
            reminded: false,
            done: false,
            createdAt: now
        };

        root.tasks = _sortTasks(root.tasks.concat([item]));
        root.revision += 1;
        _save();

        if (useRemind) {
            _showBanner("Added with reminder at " + normTime, "ok");
        } else if (normTime !== "") {
            _showBanner("Scheduled for " + normTime, "ok");
        } else {
            _showBanner("Added task", "ok");
        }
        return true;
    }

    function toggleDone(id) {
        stopAlarm();
        const next = [];
        for (let i = 0; i < root.tasks.length; ++i) {
            const t = root.tasks[i];
            if (t.id === id) {
                const copy = Object.assign({}, t);
                copy.done = !copy.done;
                next.push(copy);
            } else {
                next.push(t);
            }
        }
        root.tasks = _sortTasks(next);
        root.revision += 1;
        _save();
    }

    function toggleRemind(id) {
        const next = [];
        let msg = "";
        let tone = "ok";
        for (let i = 0; i < root.tasks.length; ++i) {
            const t = root.tasks[i];
            if (t.id === id) {
                if (!t.time || t.time === "") {
                    msg = "Set a time to enable reminders";
                    tone = "warn";
                    next.push(t);
                } else {
                    const copy = Object.assign({}, t);
                    copy.remind = !copy.remind;
                    copy.reminded = false;
                    msg = copy.remind ? ("Reminder set for " + copy.time) : "Reminder turned off";
                    next.push(copy);
                }
            } else {
                next.push(t);
            }
        }
        root.tasks = _sortTasks(next);
        root.revision += 1;
        _save();
        if (msg !== "") _showBanner(msg, tone);
    }

    function deleteTask(id) {
        stopAlarm();
        const next = root.tasks.filter(function(t) { return t && t.id !== id; });
        if (next.length === root.tasks.length) return;
        root.tasks = next;
        root.revision += 1;
        _save();
    }

    function clearCompleted() {
        const next = root.tasks.filter(function(t) { return t && !t.done; });
        const removed = root.tasks.length - next.length;
        if (removed <= 0) return;
        root.tasks = next;
        root.revision += 1;
        _save();
        _showBanner("Cleared " + removed + (removed === 1 ? " completed task" : " completed tasks"), "ok");
    }

    function _checkReminders() {
        const now = Date.now();
        let changed = false;
        const next = [];
        for (let i = 0; i < root.tasks.length; ++i) {
            const t = root.tasks[i];
            if (t && !t.done && t.remind && !t.reminded && t.time && t.time !== "") {
                const ts = _taskTimestamp(t);
                if (ts > 0 && now >= ts) {
                    const copy = Object.assign({}, t);
                    copy.reminded = true;
                    next.push(copy);
                    changed = true;
                    if (root.api) {
                        root.alarmActive = true;
                        alarmTimer.restart();
                        if (typeof root.api.playSound === "function") {
                            root.api.playSound("bell");
                        }
                        if (typeof root.api.notify === "function") {
                            root.api.notify("Tasks", "Task Reminder", copy.title + " (" + copy.time + ")");
                        }
                        if (typeof root.api.setStatus === "function") {
                            root.api.setStatus(root.moduleId, {
                                icon: "bell",
                                text: copy.time + " • " + copy.title,
                                tone: "warn",
                                autoHideMs: 30000,
                                onClick: function() {
                                    root.stopAlarm();
                                    if (root.api && typeof root.api.openModule === "function") {
                                        root.api.openModule(root.moduleId);
                                    }
                                }
                            });
                        }
                    }
                    continue;
                }
            }
            next.push(t);
        }
        if (changed) {
            root.tasks = _sortTasks(next);
            root.revision += 1;
            _save();
        }
    }

    Timer {
        id: dateTickTimer
        interval: 60000
        repeat: true
        running: true
        onTriggered: root._dateTick += 1
    }

    Timer {
        id: reminderTimer
        interval: 15000
        repeat: true
        running: root.hasArmedReminders
        onTriggered: root._checkReminders()
    }

    Timer {
        id: bannerTimer
        interval: 4000
        repeat: false
        onTriggered: root.clearBanner()
    }

    Timer {
        id: alarmTimer
        interval: 1200
        repeat: true
        running: root.alarmActive
        onTriggered: {
            if (root.api && typeof root.api.playSound === "function") {
                root.api.playSound("bell");
            }
        }
    }

    Component.onCompleted: {
        if (root.api && typeof root.api.readConfig === "function") {
            root.api.readConfig(root.moduleId, { version: 1, tasks: [] }, function(parsed, ok) {
                const list = (ok && parsed && Array.isArray(parsed.tasks)) ? parsed.tasks : [];
                root.tasks = root._sortTasks(list);
                root.revision += 1;
                root._checkReminders();
            });
        }
    }

    Component.onDestruction: {
        dateTickTimer.stop();
        reminderTimer.stop();
        bannerTimer.stop();
        alarmTimer.stop();
        if (root.api && typeof root.api.cleanupModule === "function") {
            root.api.cleanupModule(root.moduleId);
        }
    }
}
