pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string homeDir: Quickshell.env("HOME") || "/tmp"
    readonly property string trashDir: homeDir + "/.local/share/Trash/files"
    readonly property string statePath: homeDir + "/.config/paithosh/files-state.json"
    readonly property string _opsScript: Quickshell.shellDir + "/scripts/paithosh-file-ops.py"
    property bool _placesLoaded: false

    // Shared & Persistent UI/Manager State (synced between Island Files, Detached Files & Picker)
    property var starredPaths: []
    property var quickActionFolders: []
    property var folderVisits: ({})
    property var clipboardPaths: []
    property string clipboardMode: "" // "" | "copy" | "cut"
    property string lastPath: homeDir
    property string pendingSelectPath: ""
    property string pendingOpenPath: ""
    property bool prefListView: false
    property bool prefShowHidden: false
    property string prefSortBy: "name" // "name" | "mtime" | "size" | "type"
    property bool prefSortAsc: true
    // ponytail: in-memory session tabs only; persist in files-state.json if restore-after-restart is needed
    property var tabs: []
    property int activeTabIndex: 0
    property int _nextTabId: 1
    property bool _stateLoaded: false
    property var drives: []
    property var busyDrives: ({})
    signal stateLoaded()
    signal driveUnmounted(string mountpoint)

    property var resolvedPlaces: [
        { key: "Home", label: "Home", icon: "home", path: homeDir },
        { key: "Documents", label: "Documents", icon: "document", path: homeDir + "/Documents" },
        { key: "Downloads", label: "Downloads", icon: "download", path: homeDir + "/Downloads" },
        { key: "Pictures", label: "Pictures", icon: "image", path: homeDir + "/Pictures" },
        { key: "Music", label: "Music", icon: "music", path: homeDir + "/Music" },
        { key: "Projects", label: "Projects", icon: "code", path: homeDir + "/Projects" },
        { key: "Trash", label: "Trash", icon: "trash", path: trashDir }
    ]

    Component {
        id: procComp
        Process {
            id: proc
            property var cb: null
            property string outBuf: ""
            property string errBuf: ""
            property bool _exited: false
            property int _exitCode: -1
            property bool _outDone: false
            property bool _errDone: false
            property bool _finished: false

            function _tryFinish(force) {
                if (_finished || !_exited) return;
                if (!force && (!_outDone || !_errDone)) return;
                _finished = true;
                flushTimer.stop();
                const outText = outBuf || (stdout ? String(stdout.text || "") : "");
                const errText = errBuf || (stderr ? String(stderr.text || "") : "");
                if (cb) cb(_exitCode === 0, outText, errText, _exitCode);
                destroy();
            }

            Timer {
                id: flushTimer
                interval: 150
                repeat: false
                onTriggered: proc._tryFinish(true)
            }

            stdout: StdioCollector {
                onStreamFinished: {
                    proc.outBuf = text;
                    proc._outDone = true;
                    proc._tryFinish(false);
                }
            }
            stderr: StdioCollector {
                onStreamFinished: {
                    proc.errBuf = text;
                    proc._errDone = true;
                    proc._tryFinish(false);
                }
            }
            onExited: (exitCode, exitStatus) => {
                proc._exited = true;
                proc._exitCode = exitCode;
                if (proc._outDone && proc._errDone) proc._tryFinish(false);
                else flushTimer.restart();
            }
        }
    }

    Timer {
        id: saveStateTimer
        interval: 180
        repeat: false
        onTriggered: root.writeStateNow()
    }

    Timer {
        id: driveRefreshTimer
        interval: 350
        repeat: false
        onTriggered: root.refreshDrives()
    }

    Timer {
        id: driveMonitorRestartTimer
        interval: 3000
        repeat: false
        onTriggered: {
            if (!driveMonitorProc.running) driveMonitorProc.running = true;
        }
    }

    Process {
        id: driveMonitorProc
        command: ["udevadm", "monitor", "--udev", "--subsystem-match=block"]
        running: true
        stdout: SplitParser {
            onRead: (line) => {
                if (line && (line.indexOf("add") !== -1 || line.indexOf("remove") !== -1 || line.indexOf("change") !== -1)) {
                    driveRefreshTimer.restart();
                }
            }
        }
        onExited: driveMonitorRestartTimer.restart()
    }

    FileView {
        id: stateFileView
        path: root.statePath
        preload: true
        onLoaded: {
            try {
                const raw = (text() || "").trim();
                if (raw !== "") {
                    const obj = JSON.parse(raw);
                    if (Array.isArray(obj.starredPaths)) starredPaths = obj.starredPaths.filter(p => typeof p === "string" && p !== "");
                    if (Array.isArray(obj.quickActionFolders)) quickActionFolders = obj.quickActionFolders.filter(p => typeof p === "string" && p !== "").slice(0, 6);
                    if (obj.folderVisits && typeof obj.folderVisits === "object" && !Array.isArray(obj.folderVisits)) folderVisits = obj.folderVisits;
                    if (typeof obj.prefListView === "boolean") prefListView = obj.prefListView;
                    if (typeof obj.prefShowHidden === "boolean") prefShowHidden = obj.prefShowHidden;
                    if (typeof obj.prefSortBy === "string") prefSortBy = obj.prefSortBy;
                    if (typeof obj.prefSortAsc === "boolean") prefSortAsc = obj.prefSortAsc;
                }
            } catch (e) {}
            _stateLoaded = true;
            stateLoaded();
        }
        onLoadFailed: {
            _stateLoaded = true;
            stateLoaded();
        }
    }

    Component.onCompleted: {
        if (BackendService.ready) refreshDrives();
    }

    Connections {
        target: BackendService
        function onReadyChanged() {
            if (BackendService.ready) root.refreshDrives();
        }
        function onBackendUpdated() {
            if (BackendService.ready && BackendService.available) root.refreshDrives();
        }
    }

    function _setDriveBusy(dev, state) {
        const next = Object.assign({}, busyDrives || {});
        if (state) next[dev] = state;
        else delete next[dev];
        busyDrives = next;
    }

    function isDriveBusy(dev) {
        return Boolean(dev && busyDrives && busyDrives[dev]);
    }

    function driveBusyText(dev) {
        const s = (dev && busyDrives) ? busyDrives[dev] : "";
        if (s === "mounting") return "Mounting…";
        if (s === "ejecting") return "Ejecting…";
        return "";
    }

    function driveForPath(path) {
        if (!path || !drives || drives.length === 0) return null;
        for (let i = 0; i < drives.length; ++i) {
            const d = drives[i];
            if (d.mountpoint && (path === d.mountpoint || path.startsWith(d.mountpoint + "/"))) {
                return d;
            }
        }
        return null;
    }

    function refreshDrives() {
        if (!BackendService.ready) return;
        runCmd(BackendService.internalCmd("drives", ["list"]), (ok, out) => {
            if (!ok || !out) return;
            try {
                const parsed = JSON.parse(out.trim());
                if (Array.isArray(parsed)) {
                    const prev = drives || [];
                    drives = parsed;
                    // Notify open views if a previously mounted drive vanished
                    for (let i = 0; i < prev.length; ++i) {
                        const mp = prev[i].mountpoint;
                        if (!mp) continue;
                        let stillMounted = false;
                        for (let j = 0; j < parsed.length; ++j) {
                            if (parsed[j].mountpoint === mp) { stillMounted = true; break; }
                        }
                        if (!stillMounted) driveUnmounted(mp);
                    }
                }
            } catch (e) {}
        });
    }

    function mountDrive(drive, cb) {
        if (!drive || !drive.device || isDriveBusy(drive.device)) return;
        const dev = drive.device;
        _setDriveBusy(dev, "mounting");
        runCmd(BackendService.internalCmd("drives", ["mount", dev]), (ok, out, err) => {
            _setDriveBusy(dev, "");
            let res = null;
            try { res = JSON.parse((out || "").trim()); } catch (e) {}
            refreshDrives();
            if (cb) cb(Boolean(ok && res && res.ok), (res && res.mountpoint) || "", (res && res.error) || (err || "").trim() || "Failed to mount drive");
        });
    }

    function ejectDrive(drive, cb) {
        if (!drive || !drive.device || isDriveBusy(drive.device)) return;
        const dev = drive.device;
        const mp = drive.mountpoint || "";
        _setDriveBusy(dev, "ejecting");
        const driveArgs = ["eject", dev];
        if (drive.parentDevice) driveArgs.push("--parent", drive.parentDevice);
        if (drive.removable) driveArgs.push("--removable");
        runCmd(BackendService.internalCmd("drives", driveArgs), (ok, out, err) => {
            _setDriveBusy(dev, "");
            let res = null;
            try { res = JSON.parse((out || "").trim()); } catch (e) {}
            const success = Boolean(ok && res && res.ok);
            if (success && mp) driveUnmounted(mp);
            refreshDrives();
            if (cb) cb(success, Boolean(res && res.poweredOff), (res && res.error) || (err || "").trim() || "Failed to safely remove drive");
        });
    }

    function runCmd(cmdArray, cb) {
        procComp.createObject(root, {
            command: cmdArray,
            cb: cb || null,
            running: true
        });
    }

    property var videoThumbs: ({})
    property var _videoThumbPending: ({})

    function fileUrl(path) {
        if (!path) return "";
        return "file://" + String(path).split("/").map(seg => encodeURIComponent(seg)).join("/");
    }

    // ponytail: /tmp cache per session, no disk eviction
    function requestVideoThumb(path, cb) {
        if (!path) return;
        const cached = videoThumbs[path];
        if (cached) {
            if (cb) cb(cached);
            return;
        }
        if (_videoThumbPending[path]) {
            if (cb) _videoThumbPending[path].push(cb);
            return;
        }
        _videoThumbPending[path] = cb ? [cb] : [];
        const thumbDir = (Quickshell.env("XDG_RUNTIME_DIR") || ("/tmp/paithosh-" + (Quickshell.env("USER") || "user"))) + "/paithosh-thumbs";
        const thumb = thumbDir + "/" + Qt.md5(path) + ".jpg";
        runCmd(["sh", "-c", "mkdir -p \"$3\" && [ -s \"$2\" ] || ffmpeg -y -loglevel error -i \"$1\" -frames:v 1 -vf \"scale=320:-1\" -q:v 5 \"$2\"", "sh", path, thumb, thumbDir], (ok) => {
            const waiters = _videoThumbPending[path] || [];
            delete _videoThumbPending[path];
            if (ok) {
                const url = fileUrl(thumb);
                videoThumbs[path] = url;
                for (let i = 0; i < waiters.length; ++i) waiters[i](url);
            }
        });
    }

    function writeTextLine(path, text) {
        if (!path) return;
        Quickshell.execDetached(["sh", "-c", 'printf "%s\\n" "$1" > "$2"', "sh", String(text || ""), String(path)]);
    }

    function saveState() {
        if (!_stateLoaded) return;
        saveStateTimer.restart();
    }

    function writeStateNow() {
        const data = JSON.stringify({
            starredPaths: starredPaths || [],
            quickActionFolders: quickActionFolders || [],
            folderVisits: folderVisits || {},
            prefListView: prefListView,
            prefShowHidden: prefShowHidden,
            prefSortBy: prefSortBy,
            prefSortAsc: prefSortAsc
        }, null, 2);
        runCmd(["python3", _opsScript, "write-state", statePath, data], null);
    }

    function ensurePlacesLoaded() {
        if (_placesLoaded) return;
        _placesLoaded = true;
        probePlaces();
    }

    function probePlaces() {
        runCmd(["python3", _opsScript, "probe-places"], (ok, out) => {
            if (!ok || !out) return;
            try {
                const parsed = JSON.parse(out.trim());
                if (Array.isArray(parsed) && parsed.length > 0) {
                    resolvedPlaces = parsed;
                }
            } catch (e) {}
        });
    }

    function isStarred(path) {
        return starredPaths.indexOf(path) !== -1;
    }

    function toggleStar(path) {
        if (!path) return;
        const next = starredPaths.slice();
        const idx = next.indexOf(path);
        if (idx === -1) next.push(path);
        else next.splice(idx, 1);
        starredPaths = next;
        saveState();
    }

    // --- Home Page: Most Visited & User-Pinned Quick Actions (3-6 folders) ---
    function defaultQuickActionFolders() {
        const defaults = [
            homeDir + "/Desktop",
            homeDir + "/Documents",
            homeDir + "/Downloads",
            homeDir + "/Pictures"
        ];
        const places = resolvedPlaces || [];
        const out = [];
        for (let i = 0; i < places.length && out.length < 4; ++i) {
            const p = places[i].path;
            if (p && p !== homeDir && p !== trashDir) out.push(p);
        }
        return out.length >= 3 ? out : defaults;
    }

    function effectiveQuickActionFolders() {
        if (quickActionFolders && quickActionFolders.length > 0) return quickActionFolders;
        return defaultQuickActionFolders();
    }

    function isQuickAction(path) {
        if (!path) return false;
        return effectiveQuickActionFolders().indexOf(path) !== -1;
    }

    function addQuickAction(path) {
        if (!path || path === trashDir) return false;
        const cur = effectiveQuickActionFolders().slice();
        if (cur.indexOf(path) !== -1) return true;
        if (cur.length >= 6) return false;
        cur.push(path);
        quickActionFolders = cur;
        saveState();
        return true;
    }

    function removeQuickAction(path) {
        if (!path) return false;
        const cur = effectiveQuickActionFolders().slice();
        const idx = cur.indexOf(path);
        if (idx === -1) return false;
        cur.splice(idx, 1);
        quickActionFolders = cur;
        saveState();
        return true;
    }

    function toggleQuickAction(path) {
        if (!path) return false;
        return isQuickAction(path) ? removeQuickAction(path) : addQuickAction(path);
    }

    function recordFolderVisit(path) {
        if (!path || path === "/" || path === trashDir || path.startsWith(trashDir + "/")) return;
        const next = Object.assign({}, folderVisits || {});
        const prev = next[path] || { count: 0, lastTs: 0 };
        next[path] = {
            count: (Number(prev.count) || 0) + 1,
            lastTs: Math.floor(Date.now() / 1000)
        };
        // ponytail: cap at 64 entries by trimming lowest-count/oldest if exceeded
        const keys = Object.keys(next);
        if (keys.length > 64) {
            keys.sort((a, b) => (next[a].count - next[b].count) || (next[a].lastTs - next[b].lastTs));
            for (let i = 0; i < keys.length - 64; ++i) delete next[keys[i]];
        }
        folderVisits = next;
        saveState();
    }

    function folderMetaFor(path) {
        if (!path) return { label: "Folder", icon: "folder", path: "" };
        if (path === homeDir) return { label: "Home (~)", icon: "home", path: path };
        if (path === "/") return { label: "Root (/)", icon: "hard-drive", path: "/" };
        const places = resolvedPlaces || [];
        for (let i = 0; i < places.length; ++i) {
            if (places[i].path === path) return { label: places[i].label, icon: places[i].icon || "folder", path: path };
        }
        const parts = path.split("/").filter(Boolean);
        return { label: parts.length > 0 ? parts[parts.length - 1] : "/", icon: "folder", path: path };
    }

    function getMostVisitedFolders(limit) {
        const cap = limit || 4;
        const visits = folderVisits || {};
        const entries = [];
        const keys = Object.keys(visits);
        for (let i = 0; i < keys.length; ++i) {
            const p = keys[i];
            const v = visits[p];
            if (!v || !(v.count > 0)) continue;
            const meta = folderMetaFor(p);
            entries.push({
                path: p,
                label: meta.label,
                icon: meta.icon,
                count: Number(v.count) || 0,
                lastTs: Number(v.lastTs) || 0
            });
        }
        entries.sort((a, b) => (b.count - a.count) || (b.lastTs - a.lastTs));
        const result = entries.slice(0, cap);
        // Fill remaining slots with sensible defaults so Row 1 is never empty on first run
        const seen = {};
        for (let i = 0; i < result.length; ++i) seen[result[i].path] = true;
        const fallbacks = [homeDir].concat(defaultQuickActionFolders());
        for (let i = 0; i < fallbacks.length && result.length < cap; ++i) {
            const fp = fallbacks[i];
            if (!fp || seen[fp]) continue;
            seen[fp] = true;
            const meta = folderMetaFor(fp);
            result.push({
                path: fp,
                label: meta.label,
                icon: meta.icon,
                count: 0,
                lastTs: 0
            });
        }
        return result;
    }

    function getStorageVolumes(cb) {
        runCmd([
            "sh", "-c",
            "df -B1 -x tmpfs -x devtmpfs -x squashfs -x overlay -x efivarfs -x ramfs --output=source,fstype,size,used,avail,pcent,target 2>/dev/null | tail -n +2"
        ], (ok, out) => {
            if (!ok || !out) {
                if (cb) cb([]);
                return;
            }
            const lines = out.trim().split("\n");
            const seenSources = {};
            const volumes = [];
            for (let i = 0; i < lines.length; ++i) {
                const line = lines[i].trim();
                if (!line) continue;
                const m = line.match(/^(\S+)\s+(\S+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)%\s+(.+)$/);
                if (!m) continue;
                const source = m[1];
                const fstype = m[2];
                const size = parseInt(m[3], 10) || 0;
                const used = parseInt(m[4], 10) || 0;
                const avail = parseInt(m[5], 10) || 0;
                const pcent = parseInt(m[6], 10) || 0;
                const target = m[7].trim();
                if (size <= 0 || !source.startsWith("/dev/")) continue;
                if (target.startsWith("/boot") || target.startsWith("/sys") || target.startsWith("/proc")) continue;
                if (seenSources[source]) {
                    // Prefer "/" over subvolume mountpoints like "/home" on same btrfs device
                    if (target === "/") seenSources[source].mountpoint = "/";
                    continue;
                }
                const drv = driveForPath(target);
                let label = (drv && drv.label) ? drv.label : "";
                if (!label) {
                    if (target === "/") label = "System";
                    else if (target === homeDir) label = "Home";
                    else {
                        const segs = target.split("/").filter(Boolean);
                        label = segs.length > 0 ? segs[segs.length - 1] : target;
                    }
                }
                const icon = (drv && drv.icon) ? drv.icon : (target === "/" ? "hard-drive" : "hard-drive");
                const vol = {
                    source: source,
                    fstype: fstype,
                    size: size,
                    used: used,
                    avail: avail,
                    pcent: Math.max(0, Math.min(100, pcent)),
                    mountpoint: target,
                    label: label,
                    icon: icon,
                    removable: Boolean(drv && drv.removable)
                };
                seenSources[source] = vol;
                volumes.push(vol);
            }
            volumes.sort((a, b) => {
                if (a.mountpoint === "/") return -1;
                if (b.mountpoint === "/") return 1;
                return (a.label || "").localeCompare(b.label || "");
            });
            if (cb) cb(volumes);
        });
    }

    function setClipboard(paths, mode) {
        clipboardPaths = (paths || []).slice();
        clipboardMode = clipboardPaths.length > 0 ? (mode || "copy") : "";
    }

    function clearClipboard() {
        clipboardPaths = [];
        clipboardMode = "";
    }

    function setViewPref(listView) {
        prefListView = Boolean(listView);
        saveState();
    }

    function setHiddenPref(hidden) {
        prefShowHidden = Boolean(hidden);
        saveState();
    }

    function setSortPref(by, asc) {
        prefSortBy = by || "name";
        prefSortAsc = Boolean(asc);
        saveState();
    }

    function formatSize(bytes) {
        if (isNaN(bytes) || bytes < 0) return "";
        if (bytes < 1024) return bytes + " B";
        if (bytes < 1048576) return (bytes / 1024).toFixed(1) + " KB";
        if (bytes < 1073741824) return (bytes / 1048576).toFixed(1) + " MB";
        return (bytes / 1073741824).toFixed(2) + " GB";
    }

    function formatDate(epochSec) {
        if (!epochSec || isNaN(epochSec) || epochSec <= 0) return "";
        const d = new Date(epochSec * 1000);
        const now = new Date();
        const todayStart = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
        const yestStart = todayStart - 86400000;
        const t = d.getTime();
        if (t >= todayStart) return "Today " + Qt.formatTime(d, "hh:mm");
        if (t >= yestStart) return "Yesterday";
        if (d.getFullYear() === now.getFullYear()) return Qt.formatDate(d, "MMM d");
        return Qt.formatDate(d, "yyyy-MM-dd");
    }

    function classifyType(name, rawType) {
        if (rawType === "d") return "folder";
        const lower = (name || "").toLowerCase();
        if (lower.endsWith(".paish")) return "paish";
        if (/\.(pak|zip|tar|tar\.gz|tgz|tar\.xz|txz|tar\.bz2|7z|rar|zst|osz)$/.test(lower)) return "archive";
        if (/\.(png|jpg|jpeg|webp|gif|svg|bmp|ico|avif|tiff|heic)$/.test(lower)) return "image";
        if (/\.(mp4|mkv|webm|mov|avi|flv|wmv|m4v)$/.test(lower)) return "video";
        if (/\.(mp3|flac|wav|ogg|m4a|opus|aac)$/.test(lower)) return "music";
        if (/\.(pdf|doc|docx|odt|rtf|txt|csv|xls|xlsx|ppt|pptx|epub)$/.test(lower)) return "document";
        if (/\.(qml|js|ts|tsx|jsx|py|sh|zsh|bash|conf|cfg|ini|css|scss|html|xml|json|md|rs|go|c|cpp|h|hpp|java|kt|yaml|yml|toml|lua|sql|nix|dockerfile)$/.test(lower)) return "code";
        return "file";
    }

    function iconForType(type) {
        return type === "paish" ? "paithosh" : (type || "file");
    }

    function sortItems(items, sortBy, sortAsc) {
        if (!items || items.length === 0) return [];
        const by = sortBy || "name";
        const dir = (sortAsc === false) ? -1 : 1;
        const arr = items.slice();
        arr.sort((a, b) => {
            const aDir = a.type === "folder" ? 0 : 1;
            const bDir = b.type === "folder" ? 0 : 1;
            if (aDir !== bDir) return aDir - bDir;
            let cmp = 0;
            if (by === "mtime") {
                cmp = (a.mtime || 0) - (b.mtime || 0);
            } else if (by === "size") {
                cmp = (a.size || 0) - (b.size || 0);
            } else if (by === "type") {
                cmp = (a.type || "").localeCompare(b.type || "");
            }
            if (cmp === 0) {
                cmp = (a.name || "").localeCompare(b.name || "", undefined, { numeric: true, sensitivity: "base" });
            }
            return cmp * dir;
        });
        return arr;
    }

    function listDir(path, showHidden, cb) {
        const target = path || homeDir;
        const isTrash = target === trashDir;
        const cmd = isTrash
            ? "if [ ! -d \"$1\" ]; then exit 0; fi; find -L \"$1\" -mindepth 1 -maxdepth 1 -printf '%y\\t%s\\t%T@\\t%f\\n' 2>/dev/null || true"
            : "if [ ! -d \"$1\" ]; then echo 'Directory not found' >&2; exit 1; fi; if [ ! -r \"$1\" ]; then echo 'Permission denied' >&2; exit 1; fi; find -L \"$1\" -mindepth 1 -maxdepth 1 -printf '%y\\t%s\\t%T@\\t%f\\n' 2>/dev/null || true";
        runCmd(["sh", "-c", cmd, "sh", target], (ok, out, err) => {
            _parseListDirOutput(target, showHidden, isTrash ? true : ok, out, err, cb);
        });
    }

    function _parseListDirOutput(target, showHidden, ok, out, err, cb) {
        if (!ok) {
            if (cb) cb(false, [], (err || "").trim() || "Failed to read directory");
            return;
        }
        const items = [];
        const lines = (out || "").split("\n");
        for (let i = 0; i < lines.length; ++i) {
            const line = lines[i];
            if (!line) continue;
            const parts = line.split("\t");
            if (parts.length < 4) continue;
            const rawType = parts[0];
            const sizeNum = parseInt(parts[1], 10);
            const mtimeNum = parseFloat(parts[2]) || 0;
            const name = parts.slice(3).join("\t");
            if (!name) continue;
            if (!showHidden && name.startsWith(".")) continue;
            const type = classifyType(name, rawType);
            const fullPath = (target === "/" ? "" : target) + "/" + name;
            items.push({
                name: name,
                path: fullPath,
                parentDir: target,
                type: type,
                size: isNaN(sizeNum) ? 0 : sizeNum,
                mtime: mtimeNum,
                modifiedText: formatDate(mtimeNum),
                isHidden: name.startsWith("."),
                meta: type === "folder" ? "Folder" : formatSize(sizeNum)
            });
        }
        if (cb) cb(true, items, "");
    }

    function getDiskUsage(path, cb) {
        const target = path || homeDir;
        runCmd([
            "sh", "-c",
            "df -BG --output=size,avail \"$1\" 2>/dev/null | tail -n1",
            "sh", target
        ], (ok, out) => {
            const parts = (out || "").trim().split(/\s+/);
            if (ok && parts.length >= 2) {
                if (cb) cb(parts[0].replace("G", " GB") + " • " + parts[1].replace("G", " GB") + " free");
            } else {
                if (cb) cb("");
            }
        });
    }

    function openFile(path) {
        if (!path) return;
        Quickshell.execDetached(["xdg-open", path]);
    }

    function openTerminal(dirPath) {
        const target = dirPath || homeDir;
        Quickshell.execDetached([
            "sh", "-c",
            "command -v kitty >/dev/null && exec kitty --directory \"$1\"; command -v konsole >/dev/null && exec konsole --workdir \"$1\"; exec xdg-open \"$1\"",
            "sh", target
        ]);
    }

    function createFile(dirPath, name, cb) {
        const clean = String(name || "").trim();
        if (!clean || clean === "." || clean === ".." || clean.indexOf("/") !== -1) {
            if (cb) cb(false, "Invalid file name");
            return;
        }
        const full = (dirPath === "/" ? "" : dirPath) + "/" + clean;
        runCmd([
            "sh", "-c",
            "if [ -e \"$1\" ]; then echo 'An item with that name already exists' >&2; exit 1; fi; touch -- \"$1\"",
            "sh", full
        ], (ok, out, err) => {
            if (cb) cb(ok, (err || "").trim());
        });
    }

    function listRecent(cb) {
        runCmd([
            "sh", "-c",
            "find \"$HOME\" -maxdepth 3 -type f -mtime -7 -not -path '*/.*' -printf '%T@\\t%s\\t%p\\n' 2>/dev/null | sort -nr | head -n 50"
        ], (ok, out) => {
            const items = [];
            const lines = (out || "").split("\n");
            for (let i = 0; i < lines.length; ++i) {
                const line = lines[i];
                if (!line) continue;
                const parts = line.split("\t");
                if (parts.length < 3) continue;
                const mtimeNum = parseFloat(parts[0]) || 0;
                const sizeNum = parseInt(parts[1], 10);
                const fullPath = parts.slice(2).join("\t");
                const slash = fullPath.lastIndexOf("/");
                const name = slash >= 0 ? fullPath.slice(slash + 1) : fullPath;
                const parent = slash > 0 ? fullPath.slice(0, slash) : "/";
                if (!name) continue;
                const type = classifyType(name, "f");
                items.push({
                    name: name,
                    path: fullPath,
                    parentDir: parent,
                    type: type,
                    size: isNaN(sizeNum) ? 0 : sizeNum,
                    mtime: mtimeNum,
                    modifiedText: formatDate(mtimeNum),
                    isHidden: name.startsWith("."),
                    meta: formatSize(sizeNum)
                });
            }
            if (cb) cb(true, items, "");
        });
    }

    function searchFiles(dirPath, query, showHidden, cb) {
        const target = dirPath || homeDir;
        const q = String(query || "").trim();
        if (!q) {
            listDir(target, showHidden, cb);
            return;
        }
        const args = ["files", target, q, "--max-depth", "4", "--limit", "150"];
        if (showHidden) args.push("--hidden");
        runCmd(BackendService.internalCmd("search", args), (ok, out, err) => {
            if (!ok) {
                if (cb) cb(false, [], (err || "").trim() || "Search failed");
                return;
            }
            let parsed = null;
            try {
                parsed = JSON.parse((out || "").trim());
            } catch (e) {
                if (cb) cb(false, [], "Invalid search response");
                return;
            }
            const rawItems = (parsed && Array.isArray(parsed.items)) ? parsed.items : [];
            const items = [];
            for (let i = 0; i < rawItems.length; ++i) {
                const it = rawItems[i];
                const fullPath = String(it.path || "");
                const name = String(it.name || "");
                if (!name || !fullPath) continue;
                const slash = fullPath.lastIndexOf("/");
                const parent = slash > 0 ? fullPath.slice(0, slash) : "/";
                const rawType = it.is_dir ? "d" : "f";
                const sizeNum = Number(it.size || 0);
                const mtimeNum = Number(it.mtime || 0);
                const type = classifyType(name, rawType);
                let relParent = "";
                if (parent !== target) {
                    relParent = parent.startsWith(target + "/") ? parent.slice(target.length + 1) : parent;
                }
                const baseMeta = type === "folder" ? "Folder" : formatSize(sizeNum);
                items.push({
                    name: name,
                    path: fullPath,
                    parentDir: parent,
                    relPath: relParent,
                    type: type,
                    size: isNaN(sizeNum) ? 0 : sizeNum,
                    mtime: mtimeNum,
                    modifiedText: formatDate(mtimeNum),
                    isHidden: name.startsWith("."),
                    meta: relParent !== "" ? (relParent + " • " + baseMeta) : baseMeta,
                    searchScore: Number(it.score || 0),
                    highlightRanges: Array.isArray(it.ranges) ? it.ranges : []
                });
            }
            if (cb) cb(true, items, "");
        });
    }

    function getProperties(path, cb) {
        if (!path) return;
        runCmd([
            "sh", "-c",
            "stat --printf='%A\\t%U:%G\\t%s\\t%y\\t%F\\n' -- \"$1\" 2>/dev/null && if [ -d \"$1\" ]; then find -L \"$1\" -mindepth 1 -maxdepth 1 2>/dev/null | wc -l; fi",
            "sh", path
        ], (ok, out, err) => {
            if (!ok || !out.trim()) {
                if (cb) cb(false, null, (err || "").trim() || "stat failed");
                return;
            }
            const lines = out.trim().split("\n");
            const parts = lines[0].split("\t");
            const perms = parts[0] || "";
            const isDir = perms.startsWith("d");
            const isSymlink = perms.startsWith("l");
            const rawBytes = parseInt(parts[2] || "0", 10);
            const itemCount = lines.length > 1 ? parseInt(lines[1].trim(), 10) : -1;
            const sizeLabel = isDir && !isNaN(itemCount) && itemCount >= 0
                ? (itemCount + (itemCount === 1 ? " item" : " items"))
                : formatSize(rawBytes);
            const rawKind = (parts[4] || (isDir ? "directory" : "regular file")).trim();
            let kindLabel = rawKind;
            if (rawKind === "regular file" || rawKind === "regular empty file") kindLabel = "File";
            else if (rawKind === "directory") kindLabel = "Folder";
            else if (rawKind === "symbolic link") kindLabel = "Shortcut (Link)";
            else if (rawKind.length > 0) kindLabel = rawKind.charAt(0).toUpperCase() + rawKind.slice(1);
            const ownerParts = (parts[1] || "").split(":");
            const ownerUser = ownerParts[0] || "";
            const ownerGroup = ownerParts[1] || "";
            const ownerRead = perms.length >= 2 && perms[1] === "r";
            const ownerWrite = perms.length >= 3 && perms[2] === "w";
            const ownerExec = perms.length >= 4 && (perms[3] === "x" || perms[3] === "s");
            const othersRead = perms.length >= 8 && (perms[4] === "r" || perms[7] === "r");
            const othersWrite = perms.length >= 9 && (perms[5] === "w" || perms[8] === "w");
            if (cb) cb(true, {
                permissions: perms,
                owner: parts[1] || "",
                ownerUser: ownerUser,
                ownerGroup: ownerGroup,
                size: sizeLabel,
                modified: (parts[3] || "").split(".")[0],
                kind: rawKind,
                kindLabel: kindLabel,
                isDir: isDir,
                isSymlink: isSymlink,
                executable: !isDir && perms.indexOf("x") !== -1,
                ownerRead: ownerRead,
                ownerWrite: ownerWrite,
                ownerExec: ownerExec,
                othersRead: othersRead,
                othersWrite: othersWrite
            }, "");
        });
    }

    function setExecutable(path, enabled, cb) {
        if (!path) return;
        runCmd(["chmod", enabled ? "+x" : "-x", "--", path], (ok, out, err) => {
            if (cb) cb(ok, (err || "").trim());
        });
    }

    function setPermissionMode(path, modeSpec, cb) {
        if (!path || !modeSpec) return;
        runCmd(["chmod", modeSpec, "--", path], (ok, out, err) => {
            if (cb) cb(ok, (err || "").trim());
        });
    }

    function copyToClipboard(text) {
        if (!text) return;
        Quickshell.execDetached([
            "sh", "-c",
            "if command -v wl-copy >/dev/null; then printf '%s' \"$1\" | wl-copy; elif command -v xclip >/dev/null; then printf '%s' \"$1\" | xclip -selection clipboard; fi",
            "sh", text
        ]);
    }

    function measureSize(paths, cb) {
        if (!paths || paths.length === 0) {
            if (cb) cb(0);
            return;
        }
        const cmd = ["sh", "-c", "du -sb -- \"$@\" 2>/dev/null | awk '{s+=$1} END {print s+0}'", "sh"].concat(paths);
        runCmd(cmd, (ok, out) => {
            const bytes = parseInt((out || "").trim(), 10);
            if (cb) cb(isNaN(bytes) ? 0 : bytes);
        });
    }

    function dirSize(path, cb) {
        measureSize(path ? [path] : [], cb);
    }

    function _validName(name) {
        const clean = String(name || "").trim();
        return (!clean || clean === "." || clean === ".." || clean.indexOf("/") !== -1 || clean.indexOf("\\") !== -1) ? "" : clean;
    }

    function createFolder(dirPath, name, cb) {
        const clean = _validName(name);
        if (!clean) {
            if (cb) cb(false, "Invalid folder name");
            return;
        }
        const full = (dirPath === "/" ? "" : dirPath) + "/" + clean;
        runCmd([
            "sh", "-c",
            "if [ -e \"$1\" ]; then echo 'An item with that name already exists' >&2; exit 1; fi; mkdir -p -- \"$1\"",
            "sh", full
        ], (ok, out, err) => {
            if (cb) cb(ok, (err || "").trim());
        });
    }

    function renameItem(fullPath, newName, cb) {
        const clean = _validName(newName);
        if (!fullPath || !clean) {
            if (cb) cb(false, "Invalid name");
            return;
        }
        const slash = fullPath.lastIndexOf("/");
        const parent = slash > 0 ? fullPath.slice(0, slash) : "/";
        const oldName = slash >= 0 ? fullPath.slice(slash + 1) : fullPath;
        if (clean === oldName) {
            if (cb) cb(true, "");
            return;
        }
        const dest = (parent === "/" ? "" : parent) + "/" + clean;
        runCmd([
            "sh", "-c",
            "if [ -e \"$2\" ]; then echo 'An item with that name already exists' >&2; exit 1; fi; mv -- \"$1\" \"$2\"",
            "sh", fullPath, dest
        ], (ok, out, err) => {
            if (cb) cb(ok, (err || "").trim());
        });
    }

    function copyItems(paths, destDir, cb) {
        if (!paths || paths.length === 0) return;
        runCmd(["python3", _opsScript, "copy", destDir].concat(paths), (ok, out, err) => {
            if (cb) cb(ok, (err || "").trim());
        });
    }

    function moveItems(paths, destDir, cb) {
        if (!paths || paths.length === 0) return;
        runCmd(["python3", _opsScript, "move", destDir].concat(paths), (ok, out, err) => {
            if (cb) cb(ok, (err || "").trim());
        });
    }

    function deleteItems(paths, permanent, cb) {
        if (!paths || paths.length === 0) return;
        if (permanent) {
            runCmd(["rm", "-rf", "--"].concat(paths), (ok, out, err) => {
                if (cb) cb(ok, (err || "").trim());
            });
            return;
        }
        runCmd(["python3", _opsScript, "trash"].concat(paths), (ok, out, err) => {
            if (cb) cb(ok, (err || "").trim());
        });
    }

    function restoreFromTrash(paths, cb) {
        if (!paths || paths.length === 0) return;
        runCmd(["python3", _opsScript, "restore"].concat(paths), (ok, out, err) => {
            if (cb) cb(ok, (err || "").trim());
        });
    }

    function restoreOriginalPaths(origPaths, cb) {
        if (!origPaths || origPaths.length === 0) return;
        const script = [
            "import json, os, sys, urllib.parse",
            "home = os.path.expanduser('~')",
            "info_dir = os.path.join(home, '.local/share/Trash/info')",
            "files_dir = os.path.join(home, '.local/share/Trash/files')",
            "want = set(os.path.abspath(p) for p in sys.argv[1:])",
            "best = {}",
            "if os.path.isdir(info_dir):",
            "    for fn in os.listdir(info_dir):",
            "        if not fn.endswith('.trashinfo'): continue",
            "        tname = fn[:-10]",
            "        if not os.path.lexists(os.path.join(files_dir, tname)): continue",
            "        ip = os.path.join(info_dir, fn)",
            "        orig = None; ddate = ''",
            "        try:",
            "            mt = os.path.getmtime(ip)",
            "            with open(ip, 'r', encoding='utf-8', errors='replace') as f:",
            "                for line in f:",
            "                    if line.startswith('Path='): orig = urllib.parse.unquote(line[5:].strip())",
            "                    elif line.startswith('DeletionDate='): ddate = line[13:].strip()",
            "        except OSError: continue",
            "        if not orig: continue",
            "        if not os.path.isabs(orig): orig = os.path.join(home, orig)",
            "        key = os.path.abspath(orig)",
            "        if key in want:",
            "            prev = best.get(key)",
            "            if prev is None or (ddate, mt) >= (prev[0], prev[1]):",
            "                best[key] = (ddate, mt, tname)",
            "print(json.dumps([v[2] for v in best.values()]))"
        ].join("\n");
        runCmd(["python3", "-c", script].concat(origPaths), (ok, out, err) => {
            if (!ok) {
                if (cb) cb(false, (err || "").trim() || "Could not locate trashed item(s)");
                return;
            }
            let names = [];
            try { names = JSON.parse((out || "").trim() || "[]"); } catch (e) {}
            if (!names || names.length === 0) {
                if (cb) cb(false, "Item is no longer in Trash");
                return;
            }
            restoreFromTrash(names, cb);
        });
    }

    function emptyTrash(cb) {
        runCmd(["python3", _opsScript, "empty-trash"], (ok, out, err) => {
            if (ok) SoundService.playTrashEmpty();
            else SoundService.playActionError();
            if (cb) cb(ok, (err || "").trim());
        });
    }

    function inspectArchive(archivePath, password, cb) {
        if (typeof password === "function") {
            cb = password;
            password = "";
        }
        const lower = archivePath.toLowerCase();
        const is7z = lower.endsWith(".7z") || lower.endsWith(".rar");
        let cmd;
        if (lower.endsWith(".zip") || lower.endsWith(".osz") || lower.endsWith(".pak")) {
            cmd = ["unzip", "-Z1", "--", archivePath];
        } else if (is7z) {
            cmd = ["7z", "l", "-ba", "-slt", password ? ("-p" + password) : "-p", "--", archivePath];
        } else {
            cmd = ["tar", "-tf", archivePath, "--"];
        }
        runCmd(cmd, (ok, out, err) => {
            if (!ok) {
                const errText = (err || out || "").trim();
                const needsPwd = /password|encrypted|skipping:.*incorrect/i.test(errText);
                if (cb) cb(false, [], errText || "Cannot read archive", needsPwd);
                return;
            }
            const entries = [];
            if (is7z) {
                const blocks = (out || "").split(/\r?\n\r?\n/);
                for (let i = 0; i < blocks.length; ++i) {
                    const bLines = blocks[i].split(/\r?\n/);
                    let entryName = "";
                    let isDir = false;
                    for (let j = 0; j < bLines.length; ++j) {
                        const line = bLines[j];
                        if (line.startsWith("Path = ")) entryName = line.slice(7).trim();
                        else if (line === "Folder = +") isDir = true;
                    }
                    if (!entryName) continue;
                    entries.push({
                        name: isDir && !entryName.endsWith("/") ? (entryName + "/") : entryName,
                        path: "",
                        type: isDir ? "folder" : classifyType(entryName, "f"),
                        meta: "Compressed"
                    });
                }
            } else {
                const lines = (out || "").trim().split("\n");
                for (let i = 0; i < lines.length; ++i) {
                    const entryName = lines[i].trim();
                    if (!entryName) continue;
                    const isDir = entryName.endsWith("/");
                    entries.push({
                        name: entryName,
                        path: "",
                        type: isDir ? "folder" : classifyType(entryName, "f"),
                        meta: "Compressed"
                    });
                }
            }
            if (cb) cb(true, entries, "", false);
        });
    }

    function createArchive(paths, destDir, archiveName, format, level, password, cb) {
        if (!paths || paths.length === 0) return;
        // Support legacy signature: createArchive(paths, destDir, zipName, cb)
        if (typeof format === "function") {
            cb = format;
            format = "zip";
            level = "normal";
            password = "";
        }
        const fmt = String(format || "zip").toLowerCase().replace(/^\.+/, "");
        const ext = "." + fmt;
        const cleanName = _validName(archiveName || ("Archive" + ext));
        if (!cleanName) {
            if (cb) cb(false, "Invalid archive name");
            return;
        }
        const finalName = cleanName.toLowerCase().endsWith(ext) ? cleanName : (cleanName + ext);
        const outPath = (destDir === "/" ? "" : destDir) + "/" + finalName;
        const lvl = String(level || "normal").toLowerCase();
        const pwd = (fmt === "zip" || fmt === "7z") ? String(password || "") : "";
        runCmd(["python3", _opsScript, "create-archive", outPath, fmt, lvl, pwd].concat(paths), (ok, out, err) => {
            if (cb) cb(ok, (err || "").trim());
        });
    }

    function extractArchive(archivePath, destDir, password, cb) {
        const lower = archivePath.toLowerCase();
        const base = archivePath.split("/").pop().replace(/\.(pak|zip|osz|7z|rar|tar\.gz|tgz|tar\.xz|txz|tar\.bz2|tar)$/i, "") || "extracted";
        const outDir = (destDir === "/" ? "" : destDir) + "/" + base;
        const pFlag = password ? ("-p" + password) : "-p";
        let cmd;
        if (lower.endsWith(".zip") || lower.endsWith(".osz") || lower.endsWith(".pak")) {
            cmd = ["sh", "-c", "mkdir -p \"$3\" && if command -v 7z >/dev/null 2>&1; then 7z x -y \"$2\" -o\"$3\" -- \"$1\"; else unzip -o -P \"$4\" -d \"$3\" -- \"$1\"; fi", "sh", archivePath, pFlag, outDir, password || ""];
        } else if (lower.endsWith(".7z") || lower.endsWith(".rar")) {
            cmd = ["sh", "-c", "mkdir -p \"$3\" && 7z x -y \"$2\" -o\"$3\" -- \"$1\"", "sh", archivePath, pFlag, outDir];
        } else {
            cmd = ["sh", "-c", "mkdir -p \"$2\" && tar -xf \"$1\" -C \"$2\" --", "sh", archivePath, outDir];
        }
        runCmd(cmd, (ok, out, err) => {
            const errText = (err || out || "").trim();
            const needsPwd = !ok && /password|encrypted|skipping:.*incorrect/i.test(errText);
            if (cb) cb(ok, outDir, errText, needsPwd);
        });
    }
}
