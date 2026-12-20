import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root

    required property var api
    required property string moduleId
    required property string moduleDir

    property var items: []
    property int revision: 0
    property bool daemonReady: false
    property bool buildingBackend: false
    property string lastError: ""
    property real globalSpeedBps: 0
    property int globalEtaSeconds: -1
    property int activeCount: 0
    property bool previewMode: false
    property var _savedItems: []

    // Config mirrored from Rust backend
    property string preset: "balanced"
    property int maxConnections: 8
    property int maxConcurrent: 3
    property int minSplitBytes: 1048576
    property int speedLimitKbps: 0
    property string downloadDir: (Quickshell.env("HOME") || "") + "/Downloads"
    property bool trackExternal: true
    property bool clipboardMonitor: true
    property bool notifyOnComplete: true

    // Torrent security config mirrored from Rust backend
    property bool torrentOutboundOnly: true
    property bool torrentStopSeeding: true
    property int torrentUploadLimitKbps: 128
    property string torrentVpnInterface: ""
    property string torrentSocks5Proxy: ""
    property bool torrentEnableDht: true
    property var availableInterfaces: []

    // Clipboard URL capture state
    property string clipboardCandidateUrl: ""
    property string _lastClipboardSeen: ""

    readonly property var _downloadableUrlRe: /^(magnet:\?xt=urn:btih:[a-zA-Z0-9]{20,}|https?:\/\/[^\s]+\.(zip|tar\.gz|tgz|tar\.xz|tar\.zst|tar\.bz2|7z|rar|iso|img|appimage|deb|rpm|flatpak|apk|exe|msi|dmg|pkg|pdf|mp4|mkv|webm|mp3|flac|wav|bin|torrent)(\?[^\s]*)?)$/i

    function isTorrentInput(raw) {
        const s = String(raw || "").trim().toLowerCase();
        return s.startsWith("magnet:?") || s.endsWith(".torrent");
    }

    function formatBytes(bytes) {
        const n = Number(bytes || 0);
        if (!isFinite(n) || n <= 0) return "0 B";
        const units = ["B", "KB", "MB", "GB", "TB"];
        let v = n;
        let idx = 0;
        while (v >= 1024 && idx < units.length - 1) {
            v /= 1024;
            idx++;
        }
        return (v >= 100 || idx === 0 ? v.toFixed(0) : v.toFixed(1)) + " " + units[idx];
    }

    function formatSpeed(bps) {
        const n = Number(bps || 0);
        if (!isFinite(n) || n <= 0) return "0 B/s";
        return formatBytes(n) + "/s";
    }

    function formatEta(secs) {
        if (secs === null || secs === undefined) return "--";
        const s = Math.max(0, Math.round(Number(secs)));
        if (!isFinite(s)) return "--";
        if (s < 60) return s + "s";
        const m = Math.floor(s / 60);
        const remS = s % 60;
        if (m < 60) return m + "m " + remS + "s";
        const h = Math.floor(m / 60);
        if (h < 24) return h + "h " + (m % 60) + "m";
        const d = Math.floor(h / 24);
        return d + "d " + (h % 24) + "h";
    }

    function _sendCmd(obj) {
        if (!daemonProc.running) return false;
        try {
            daemonProc.write(JSON.stringify(obj) + "\n");
            return true;
        } catch (e) {
            console.warn("[DownloadsService] stdin write failed:", e);
            return false;
        }
    }

    function addDownload(url, filename, connections) {
        const trimmed = String(url || "").trim();
        const isValidHttp = /^https?:\/\/\S+$/i.test(trimmed);
        const isValidTorrent = isTorrentInput(trimmed);
        if (!isValidHttp && !isValidTorrent) {
            root.lastError = "Enter a valid HTTP/HTTPS URL, magnet link, or .torrent path";
            return false;
        }
        root.lastError = "";
        if (clipboardCandidateUrl === trimmed) {
            clipboardCandidateUrl = "";
        }
        const payload = { cmd: "add", url: trimmed };
        if (filename && String(filename).trim() !== "") {
            payload.filename = String(filename).trim();
        }
        if (connections && Number(connections) >= 1) {
            payload.connections = Math.max(1, Math.min(16, Math.round(Number(connections))));
        }
        return _sendCmd(payload);
    }

    function pauseDownload(id) {
        return _sendCmd({ cmd: "pause", id: String(id || "") });
    }

    function pauseAll() {
        return _sendCmd({ cmd: "pause_all" });
    }

    function resumeDownload(id) {
        return _sendCmd({ cmd: "resume", id: String(id || "") });
    }

    function resumeAll() {
        return _sendCmd({ cmd: "resume_all" });
    }

    function cancelDownload(id) {
        return _sendCmd({ cmd: "cancel", id: String(id || "") });
    }

    function removeDownload(id, deleteFile) {
        return _sendCmd({ cmd: "remove", id: String(id || ""), delete_file: Boolean(deleteFile) });
    }

    function clearHistory() {
        return _sendCmd({ cmd: "clear_history" });
    }

    function dismissClipboardCandidate() {
        clipboardCandidateUrl = "";
    }

    function acceptClipboardCandidate() {
        if (clipboardCandidateUrl === "") return;
        const url = clipboardCandidateUrl;
        clipboardCandidateUrl = "";
        addDownload(url, "", 0);
    }

    function applyPreset(name) {
        const key = String(name || "balanced");
        let conns = root.maxConnections;
        let conc = root.maxConcurrent;
        let split = root.minSplitBytes;
        let cap = root.speedLimitKbps;
        if (key === "balanced") {
            conns = 8; conc = 3; split = 1048576; cap = 0;
        } else if (key === "turbo") {
            conns = 16; conc = 5; split = 524288; cap = 0;
        } else if (key === "eco") {
            conns = 4; conc = 2; split = 2097152; cap = 5120;
        }
        updateConfig({
            preset: key,
            maxConnections: conns,
            maxConcurrent: conc,
            minSplitBytes: split,
            speedLimitKbps: cap
        });
    }

    function updateConfig(patch) {
        const next = {
            preset: patch.preset !== undefined ? String(patch.preset) : root.preset,
            maxConnections: patch.maxConnections !== undefined ? Number(patch.maxConnections) : root.maxConnections,
            maxConcurrent: patch.maxConcurrent !== undefined ? Number(patch.maxConcurrent) : root.maxConcurrent,
            minSplitBytes: patch.minSplitBytes !== undefined ? Number(patch.minSplitBytes) : root.minSplitBytes,
            speedLimitKbps: patch.speedLimitKbps !== undefined ? Number(patch.speedLimitKbps) : root.speedLimitKbps,
            downloadDir: patch.downloadDir !== undefined ? String(patch.downloadDir) : root.downloadDir,
            watchDirs: [patch.downloadDir !== undefined ? String(patch.downloadDir) : root.downloadDir],
            trackExternal: patch.trackExternal !== undefined ? Boolean(patch.trackExternal) : root.trackExternal,
            clipboardMonitor: patch.clipboardMonitor !== undefined ? Boolean(patch.clipboardMonitor) : root.clipboardMonitor,
            notifyOnComplete: patch.notifyOnComplete !== undefined ? Boolean(patch.notifyOnComplete) : root.notifyOnComplete,
            torrentOutboundOnly: patch.torrentOutboundOnly !== undefined ? Boolean(patch.torrentOutboundOnly) : root.torrentOutboundOnly,
            torrentStopSeeding: patch.torrentStopSeeding !== undefined ? Boolean(patch.torrentStopSeeding) : root.torrentStopSeeding,
            torrentUploadLimitKbps: patch.torrentUploadLimitKbps !== undefined ? Number(patch.torrentUploadLimitKbps) : root.torrentUploadLimitKbps,
            torrentVpnInterface: patch.torrentVpnInterface !== undefined ? String(patch.torrentVpnInterface) : root.torrentVpnInterface,
            torrentSocks5Proxy: patch.torrentSocks5Proxy !== undefined ? String(patch.torrentSocks5Proxy) : root.torrentSocks5Proxy,
            torrentEnableDht: patch.torrentEnableDht !== undefined ? Boolean(patch.torrentEnableDht) : root.torrentEnableDht
        };
        _applyConfigLocal(next);
        _sendCmd({ cmd: "update_config", config: next });
    }

    function _applyConfigLocal(cfg) {
        if (!cfg || typeof cfg !== "object") return;
        if (cfg.preset !== undefined) root.preset = String(cfg.preset);
        if (cfg.maxConnections !== undefined) root.maxConnections = Number(cfg.maxConnections);
        if (cfg.maxConcurrent !== undefined) root.maxConcurrent = Number(cfg.maxConcurrent);
        if (cfg.minSplitBytes !== undefined) root.minSplitBytes = Number(cfg.minSplitBytes);
        if (cfg.speedLimitKbps !== undefined) root.speedLimitKbps = Number(cfg.speedLimitKbps);
        if (cfg.downloadDir !== undefined) root.downloadDir = String(cfg.downloadDir);
        if (cfg.trackExternal !== undefined) root.trackExternal = Boolean(cfg.trackExternal);
        if (cfg.clipboardMonitor !== undefined) root.clipboardMonitor = Boolean(cfg.clipboardMonitor);
        if (cfg.notifyOnComplete !== undefined) root.notifyOnComplete = Boolean(cfg.notifyOnComplete);
        if (cfg.torrentOutboundOnly !== undefined) root.torrentOutboundOnly = Boolean(cfg.torrentOutboundOnly);
        if (cfg.torrentStopSeeding !== undefined) root.torrentStopSeeding = Boolean(cfg.torrentStopSeeding);
        if (cfg.torrentUploadLimitKbps !== undefined) root.torrentUploadLimitKbps = Number(cfg.torrentUploadLimitKbps);
        if (cfg.torrentVpnInterface !== undefined) root.torrentVpnInterface = String(cfg.torrentVpnInterface);
        if (cfg.torrentSocks5Proxy !== undefined) root.torrentSocks5Proxy = String(cfg.torrentSocks5Proxy);
        if (cfg.torrentEnableDht !== undefined) root.torrentEnableDht = Boolean(cfg.torrentEnableDht);
    }

    function _syncIsland() {
        if (!api) return;
        const list = root.items || [];
        let active = 0;
        let knownTotal = 0;
        let knownDone = 0;
        let knownSpeed = 0;
        let speed = 0;

        for (let i = 0; i < list.length; ++i) {
            const it = list[i];
            if (!it || it.status !== "downloading") continue;
            active++;
            const itemSpeed = Number(it.speedBps || 0);
            speed += itemSpeed;
            const tot = Number(it.totalBytes || 0);
            const dl = Number(it.downloadedBytes || 0);
            if (tot > 0) {
                knownTotal += tot;
                knownDone += Math.min(tot, dl);
                knownSpeed += itemSpeed;
            }
        }

        const etaSecs = (knownTotal > knownDone && knownSpeed > 0)
            ? Math.round((knownTotal - knownDone) / knownSpeed)
            : -1;

        root.activeCount = active;
        root.globalSpeedBps = speed;
        root.globalEtaSeconds = etaSecs;

        if (active > 0) {
            const hasTotal = knownTotal > 0;
            const prog = hasTotal ? Math.max(0, Math.min(1, knownDone / knownTotal)) : 0;
            const pctText = hasTotal ? (Math.round(prog * 100) + "%") : (active + " active");
            const spdText = speed > 0 ? formatSpeed(speed) : "Downloading";
            const etaText = etaSecs >= 0 ? formatEta(etaSecs) : "";
            api.setProgress(root.moduleId, {
                progress: prog,
                indeterminate: !hasTotal,
                text: etaText ? (spdText + " • " + etaText) : spdText,
                icon: "download",
                tone: "accent",
                priority: 5,
                onClick: function() { api.openModule(root.moduleId); }
            });
            api.setStatus(root.moduleId, {
                icon: "download",
                text: spdText + " • " + pctText + (etaText ? (" • " + etaText) : ""),
                tone: "accent",
                progress: hasTotal ? prog : -1,
                onClick: function() { api.openModule(root.moduleId); }
            });
        } else {
            api.clearProgress(root.moduleId);
            api.clearStatus(root.moduleId);
        }
    }

    function _handleDaemonLine(rawLine) {
        const line = String(rawLine || "").trim();
        if (line === "") return;
        let msg = null;
        try {
            msg = JSON.parse(line);
        } catch (e) {
            return;
        }
        if (!msg || typeof msg !== "object") return;

        if (msg.type === "building") {
            root.buildingBackend = true;
            return;
        }

        root.buildingBackend = false;
        root.daemonReady = true;

        if (root.previewMode) return;

        if (msg.type === "snapshot") {
            if (msg.config) _applyConfigLocal(msg.config);
            if (Array.isArray(msg.interfaces)) root.availableInterfaces = msg.interfaces;
            if (Array.isArray(msg.items)) {
                root.items = msg.items;
                root.revision += 1;
            }
            _syncIsland();
        } else if (msg.type === "progress") {
            if (Array.isArray(msg.items)) {
                root.items = msg.items;
                root.revision += 1;
            }
            _syncIsland();
        } else if (msg.type === "completed") {
            if (root.notifyOnComplete && api && msg.item) {
                api.playSound("done");
                api.notify("Downloads", msg.item.filename || "Download complete", formatBytes(msg.item.totalBytes || msg.item.downloadedBytes));
            }
        } else if (msg.type === "external_completed") {
            if (root.notifyOnComplete && api && msg.item) {
                api.playSound("done");
                const srcLabel = msg.item.sourceHint ? ("Tracked from " + msg.item.sourceHint) : "Tracked download";
                api.notify("Downloads", msg.item.filename || "File saved", srcLabel + " • " + formatBytes(msg.item.downloadedBytes));
            }
        } else if (msg.type === "error") {
            root.lastError = String(msg.message || "Download error");
            if (api) api.playSound("error");
        }
    }

    function setVisualPreview(enabled) {
        const on = Boolean(enabled);
        if (on && !root.previewMode) {
            root._savedItems = root.items;
            root.previewMode = true;
            const now = Date.now();
            const total = 2400 * 1024 * 1024;
            const seg = Math.floor(total / 8);
            const secs = [];
            const fracs = [1.0, 0.86, 0.72, 1.0, 0.58, 0.44, 0.65, 0.35];
            for (let i = 0; i < 8; ++i) {
                const st = i * seg;
                const en = (i === 7) ? (total - 1) : ((i + 1) * seg - 1);
                const cur = Math.min(en + 1, st + Math.round((en - st + 1) * fracs[i]));
                secs.push({ id: i, start: st, current: cur, end: en, done: fracs[i] >= 1.0 });
            }
            root.items = [
                {
                    id: "preview-1",
                    url: "https://download.fedoraproject.org/pub/fedora/linux/releases/42/Workstation/x86_64/iso/Fedora-Workstation-42.iso",
                    filename: "Fedora-Workstation-42.iso",
                    path: root.downloadDir + "/Fedora-Workstation-42.iso",
                    totalBytes: total,
                    downloadedBytes: Math.round(total * 0.68),
                    speedBps: 44879052,
                    etaSeconds: 18,
                    status: "downloading",
                    source: "managed",
                    sourceHint: "Paithosh",
                    supportsRange: true,
                    activeConnections: 6,
                    maxConnections: 8,
                    sections: secs,
                    createdAt: now - 35000
                },
                {
                    id: "preview-2",
                    url: "",
                    filename: "design-assets-v3.zip.crdownload",
                    path: root.downloadDir + "/design-assets-v3.zip.crdownload",
                    totalBytes: null,
                    downloadedBytes: 192937984,
                    speedBps: 0,
                    etaSeconds: null,
                    status: "downloading",
                    source: "external",
                    sourceHint: "Chromium Browser",
                    supportsRange: false,
                    activeConnections: 1,
                    maxConnections: 1,
                    sections: [],
                    createdAt: now - 12000
                },
                {
                    id: "preview-3",
                    url: "https://static.rust-lang.org/dist/rust-1.85.0-x86_64-unknown-linux-gnu.tar.xz",
                    filename: "rust-1.85.0-x86_64-unknown-linux-gnu.tar.xz",
                    path: root.downloadDir + "/rust-1.85.0-x86_64-unknown-linux-gnu.tar.xz",
                    totalBytes: 327155712,
                    downloadedBytes: 327155712,
                    speedBps: 0,
                    etaSeconds: null,
                    status: "completed",
                    source: "managed",
                    sourceHint: "Paithosh",
                    supportsRange: true,
                    activeConnections: 0,
                    maxConnections: 8,
                    sections: [],
                    createdAt: now - 3600000,
                    completedAt: now - 3590000
                },
                {
                    id: "preview-4",
                    url: "",
                    filename: "paithosh-architecture-spec.pdf",
                    path: root.downloadDir + "/paithosh-architecture-spec.pdf",
                    totalBytes: 14889779,
                    downloadedBytes: 14889779,
                    speedBps: 0,
                    etaSeconds: null,
                    status: "completed",
                    source: "external",
                    sourceHint: "Firefox / Zen",
                    supportsRange: false,
                    activeConnections: 0,
                    maxConnections: 1,
                    sections: [],
                    createdAt: now - 7200000,
                    completedAt: now - 7198000
                }
            ];
            root.clipboardCandidateUrl = "https://releases.ubuntu.com/24.04/ubuntu-24.04.2-desktop-amd64.iso";
            root.revision += 1;
            _syncIsland();
        } else if (!on && root.previewMode) {
            root.previewMode = false;
            root.clipboardCandidateUrl = "";
            root.items = root._savedItems || [];
            root.revision += 1;
            _syncIsland();
        }
    }

    Process {
        id: daemonProc
        command: ["bash", root.moduleDir + "/scripts/run-backend.sh"]
        stdinEnabled: true
        stdout: SplitParser {
            onRead: function(line) { root._handleDaemonLine(line); }
        }
        onExited: function(code) {
            root.daemonReady = false;
            root.buildingBackend = false;
            if (code !== 0 && !root._destroying) {
                restartTimer.restart();
            }
        }
    }

    property bool _destroying: false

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

    Process {
        id: clipProc
        command: ["wl-paste", "--no-newline", "--type", "text/plain"]
        stdout: StdioCollector {
            onStreamFinished: {
                const txt = String(text || "").trim();
                if (txt === "" || txt === root._lastClipboardSeen) return;
                root._lastClipboardSeen = txt;
                if (root._downloadableUrlRe.test(txt)) {
                    root.clipboardCandidateUrl = txt;
                    if (root.api) {
                        root.api.notifyStatus("Download link detected — open Downloads");
                    }
                }
            }
        }
    }

    Timer {
        id: clipTimer
        interval: 2200
        repeat: true
        running: root.clipboardMonitor && root.daemonReady && !root.previewMode
        onTriggered: {
            if (!clipProc.running) {
                clipProc.running = true;
            }
        }
    }

    Component.onCompleted: {
        daemonProc.running = true;
        if (api) {
            api.on("module:downloads:preview", root.moduleId, function(payload) {
                root.setVisualPreview(Boolean(payload && payload.active));
            });
        }
    }

    Component.onDestruction: {
        root._destroying = true;
        restartTimer.stop();
        clipTimer.stop();
        if (clipProc.running) clipProc.running = false;
        if (daemonProc.running) {
            try { daemonProc.write("{\"cmd\":\"quit\"}\n"); } catch (e) {}
            daemonProc.running = false;
        }
        if (api) {
            api.cleanupModule(root.moduleId);
        }
    }
}
