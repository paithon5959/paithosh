pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import ".."

Singleton {
    id: root

    property int _seq: 0
    property var _pending: ({})
    property var _channelLatest: ({})
    property var _bootQueue: ({})
    property bool daemonActive: false

    Component.onCompleted: _ensureDaemon()

    Connections {
        target: BackendService
        function onReadyChanged() {
            root._ensureDaemon();
        }
        function onBackendUpdated() {
            if (!BackendService.available) return;
            restartTimer.stop();
            if (daemonProc.running) daemonProc.running = false;
            Qt.callLater(function() {
                daemonProc.command = BackendService.cmd("search", ["daemon"]);
                root._ensureDaemon();
            });
        }
    }

    function _ensureDaemon() {
        if (!BackendService.ready || !BackendService.available) return;
        if (!daemonProc.running) {
            daemonProc.command = BackendService.cmd("search", ["daemon"]);
            daemonProc.running = true;
        }
    }

    function _flushBootQueue() {
        if (!daemonProc.running) return;
        const keys = Object.keys(_bootQueue);
        if (keys.length === 0) return;
        const queued = _bootQueue;
        _bootQueue = {};
        for (let i = 0; i < keys.length; ++i) {
            const payload = queued[keys[i]];
            if (payload) daemonProc.write(payload + "\n");
        }
    }

    Timer {
        id: restartTimer
        interval: 250
        repeat: false
        onTriggered: root._ensureDaemon()
    }

    Timer {
        id: flushTimer
        interval: 15
        repeat: false
        onTriggered: root._flushBootQueue()
    }

    Process {
        id: daemonProc
        running: false
        stdinEnabled: true
        command: BackendService.cmd("search", ["daemon"])
        onRunningChanged: {
            root.daemonActive = running;
            if (running) flushTimer.restart();
        }
        stdout: SplitParser {
            onRead: function(line) {
                const trimmed = (line || "").trim();
                if (!trimmed) return;
                let data = null;
                try {
                    data = JSON.parse(trimmed);
                } catch (e) {
                    return;
                }
                const id = data && typeof data.id === "number" ? data.id : 0;
                const entry = root._pending[id];
                if (!entry) return;
                delete root._pending[id];
                // Drop stale responses if a newer query was already issued on this channel
                if (root._channelLatest[entry.channel] !== id) return;
                if (entry.cb) entry.cb(Array.isArray(data.hits) ? data.hits : []);
            }
        }
        onExited: {
            root.daemonActive = false;
            if (BackendService.ready && BackendService.available) {
                restartTimer.restart();
            }
        }
    }

    function cancel(channel) {
        const ch = String(channel || "default");
        _seq += 1;
        _channelLatest[ch] = _seq;
        if (_bootQueue[ch]) delete _bootQueue[ch];
    }

    function rank(channel, query, items, limit, cb) {
        const ch = String(channel || "default");
        const q = String(query || "").trim();
        _seq += 1;
        const id = _seq;
        _channelLatest[ch] = id;

        const list = Array.isArray(items) ? items : [];
        if (q === "" || list.length === 0) {
            if (cb) cb([]);
            return id;
        }

        const req = {
            id: id,
            op: "rank",
            query: q,
            items: list
        };
        if (typeof limit === "number" && limit > 0) {
            req.limit = limit;
        }
        const payload = JSON.stringify(req);
        _pending[id] = { channel: ch, cb: cb };

        _ensureDaemon();
        if (daemonProc.running) {
            daemonProc.write(payload + "\n");
        } else {
            _bootQueue[ch] = payload;
        }
        return id;
    }

    function escapeHtml(str) {
        return String(str || "")
            .replace(/&/g, "&amp;")
            .replace(/</g, "&lt;")
            .replace(/>/g, "&gt;")
            .replace(/"/g, "&quot;")
            .replace(/'/g, "&#39;");
    }

    function highlightHtml(text, ranges, accentColor) {
        const s = String(text || "");
        if (!Array.isArray(ranges) || ranges.length === 0 || s.length === 0) {
            return escapeHtml(s);
        }
        const col = String(accentColor || Theme.accent);
        let out = "";
        let cursor = 0;
        for (let i = 0; i < ranges.length; ++i) {
            const r = ranges[i];
            if (!r || r.length < 2) continue;
            const start = Math.max(cursor, Math.min(s.length, r[0]));
            const end = Math.max(start, Math.min(s.length, r[1]));
            if (start > cursor) {
                out += escapeHtml(s.slice(cursor, start));
            }
            if (end > start) {
                out += "<span style=\"color:" + col + ";font-weight:700\">" + escapeHtml(s.slice(start, end)) + "</span>";
            }
            cursor = end;
        }
        if (cursor < s.length) {
            out += escapeHtml(s.slice(cursor));
        }
        return out;
    }
}
