pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property var entries: []
    property var pinnedIds: ({})
    property var thumbCache: ({})
    property var _thumbCallbacks: ({})

    // Macro Clipboard (multi copy-paste) state
    property bool macroEnabled: true
    property string macroPhase: "idle" // "idle" | "recording" | "ready" | "pasting"
    property int macroCount: 0
    readonly property bool macroActive: macroPhase !== "idle"

    signal macroStatus(string message, string tone)

    readonly property string _runtimeDir: Quickshell.env("XDG_RUNTIME_DIR") || ("/tmp/paithosh-" + (Quickshell.env("USER") || "user"))
    readonly property string thumbDir: _runtimeDir + "/paithosh-clip-thumbs"
    readonly property string macroDir: _runtimeDir + "/paithosh-macro-clip"

    function _unarmBind() {
        if (!BackendService.ready) return;
        Quickshell.execDetached(BackendService.internalCmd("macro-clip", ["unarm-bind"]));
    }

    onMacroEnabledChanged: {
        if (!macroEnabled && macroActive) {
            cancelMacro(true);
        }
    }

    function toggleMacro() {
        if (!macroEnabled) {
            macroStatus("Macro Clipboard disabled in Accessibility", "warn");
            return;
        }
        if (macroPhase === "pasting") return;
        if (macroPhase === "recording") {
            macroWatchProc.running = false;
            if (macroCount <= 0) {
                cancelMacro(true);
                macroStatus("Macro Clipboard empty", "info");
                return;
            }
            macroPhase = "ready";
            if (BackendService.ready) {
                Quickshell.execDetached(BackendService.internalCmd("macro-clip", ["arm-bind", Quickshell.shellDir]));
            }
            SoundService.playRecordStop();
            macroStatus("Macro ready • " + macroCount + " " + (macroCount === 1 ? "item" : "items") + " (Ctrl+V)", "ok");
            return;
        }
        if (!BackendService.ready) {
            macroStatus("Backend not ready", "warn");
            return;
        }
        // Start fresh recording from idle or ready
        if (macroPhase === "ready") {
            _unarmBind();
        }
        macroWatchProc.running = false;
        macroCount = 0;
        macroPhase = "recording";
        macroInitProc.command = BackendService.internalCmd("macro-clip", ["init", macroDir]);
        macroInitProc.running = true;
        SoundService.playRecordStart();
        macroStatus("Macro Clipboard active", "info");
    }

    function armMacroFromIds(ids) {
        if (!macroEnabled || !BackendService.ready || !ids || ids.length === 0) return;
        if (macroPhase === "pasting") return;
        macroWatchProc.running = false;
        const extra = [macroDir];
        for (let i = 0; i < ids.length; ++i) {
            extra.push(String(ids[i]));
        }
        macroArmIdsProc.armedCount = 0;
        macroArmIdsProc.command = BackendService.internalCmd("macro-clip", ["arm-ids"].concat(extra));
        macroArmIdsProc.running = true;
    }

    function pasteMacro() {
        if (macroPhase !== "ready" || macroPasteProc.running || !BackendService.ready) {
            _unarmBind();
            return;
        }
        macroPhase = "pasting";
        macroPasteProc.pastedCount = 0;
        macroPasteProc.command = BackendService.internalCmd("macro-clip", ["paste", macroDir]);
        macroPasteProc.running = true;
    }

    function cancelMacro(silent) {
        macroWatchProc.running = false;
        macroPhase = "idle";
        macroCount = 0;
        if (BackendService.ready) {
            Quickshell.execDetached(BackendService.internalCmd("macro-clip", ["clear", macroDir]));
        }
        if (!silent) {
            macroStatus("Macro Clipboard cancelled", "info");
        }
    }

    function extractLocalPath(preview) {
        const p = (preview || "").trim();
        if (!p || p.indexOf("\n") !== -1) return "";
        if (p.startsWith("file://")) {
            const raw = p.slice(7);
            try { return decodeURIComponent(raw); } catch (e) { return raw; }
        }
        if (p.startsWith("/")) return p;
        return "";
    }

    function isBinaryImage(preview) {
        return /^\[\[ binary data .* (png|jpe?g|webp|bmp|gif|tiff)/i.test((preview || "").trim());
    }

    function detectKind(preview) {
        const p = (preview || "").trim();
        if (isBinaryImage(p)) return "image";
        const localPath = extractLocalPath(p);
        if (localPath !== "") {
            if (/\.(png|jpe?g|webp|bmp|gif|tiff|avif|svg)$/i.test(localPath)) return "image";
            if (/\.(mp4|mkv|webm|mov|avi|m4v|flv|wmv|ts)$/i.test(localPath)) return "video";
        }
        if (/^https?:\/\/\S+$/i.test(p)) return "url";
        if (/^#([0-9a-f]{3}|[0-9a-f]{6}|[0-9a-f]{8})$/i.test(p) || /^rgba?\(/i.test(p)) return "color";
        if (/[{};=>]|^\s*(import|const|let|var|function|def|class|fn)\b/.test(p)) return "code";
        return "text";
    }

    function requestThumbnail(item, cb) {
        if (!item || !cb) return;
        if (item.kind === "image" && item.mediaPath) {
            cb("file://" + item.mediaPath);
            return;
        }
        if (item.kind !== "image" && item.kind !== "video") return;

        const key = item.kind === "video" ? ("vid:" + item.mediaPath) : ("bin:" + item.id);
        const cached = thumbCache[key];
        if (cached !== undefined) {
            if (cached !== "") cb(cached);
            return;
        }

        if (_thumbCallbacks[key]) {
            _thumbCallbacks[key].push(cb);
            return;
        }
        _thumbCallbacks[key] = [cb];

        let cmd;
        let outPath;
        if (item.kind === "video") {
            outPath = thumbDir + "/vid-" + Qt.md5(item.mediaPath) + ".jpg";
            cmd = [
                "sh", "-c",
                "mkdir -p \"$3\" && ([ -s \"$2\" ] || ffmpeg -y -loglevel error -i \"$1\" -frames:v 1 -vf \"scale=320:-1\" -q:v 5 \"$2\")",
                "sh", item.mediaPath, outPath, thumbDir
            ];
        } else {
            const numId = String(Number(item.id));
            outPath = item.displayLocation || (thumbDir + "/clip-" + numId + ".img");
            cmd = [
                "sh", "-c",
                "mkdir -p \"$3\" && ([ -s \"$2\" ] || cliphist decode \"$1\" > \"$2\")",
                "sh", numId, outPath, thumbDir
            ];
        }

        thumbProcComp.createObject(root, {
            command: cmd,
            cacheKey: key,
            outPath: outPath,
            running: true
        });
    }

    function refresh() {
        if (listProc.running) return;
        listProc.buffer = "";
        listProc.running = true;
    }

    function copyEntry(id) {
        if (!id) return;
        copyProc.command = ["sh", "-c", "cliphist decode " + Number(id) + " | wl-copy"];
        copyProc.running = true;
    }

    function deleteEntry(rawLine, id) {
        if (!rawLine) return;
        deleteProc.command = ["sh", "-c", 'printf "%s\\n" "$1" | cliphist delete', "sh", rawLine];
        deleteProc.running = true;
        if (thumbCache["bin:" + id] !== undefined) {
            const nextCache = Object.assign({}, thumbCache);
            delete nextCache["bin:" + id];
            thumbCache = nextCache;
        }
        if (pinnedIds[id]) {
            const next = Object.assign({}, pinnedIds);
            delete next[id];
            pinnedIds = next;
        }
    }

    function clearAll() {
        pinnedIds = ({});
        thumbCache = ({});
        wipeProc.running = true;
    }

    function togglePin(id) {
        const next = Object.assign({}, pinnedIds);
        if (next[id]) delete next[id];
        else next[id] = true;
        pinnedIds = next;
        rebuildSorted();
    }

    function isPinned(id) {
        return !!pinnedIds[id];
    }

    function rebuildSorted() {
        const copy = entries.slice();
        copy.sort(function(a, b) {
            const pa = !!pinnedIds[a.id];
            const pb = !!pinnedIds[b.id];
            if (pa !== pb) return pa ? -1 : 1;
            return Number(b.id) - Number(a.id);
        });
        entries = copy;
    }

    function search(query, kindFilter) {
        const q = (query || "").trim().toLowerCase();
        const k = kindFilter || "All";
        const out = [];
        for (let i = 0; i < entries.length; ++i) {
            const item = entries[i];
            if (k === "Pinned" && !pinnedIds[item.id]) continue;
            if (k === "Text" && item.kind !== "text" && item.kind !== "code") continue;
            if (k === "Links" && item.kind !== "url") continue;
            if (k === "Images" && item.kind !== "image") continue;
            if (k === "Media" && item.kind !== "image" && item.kind !== "video") continue;
            if (q !== "" && item.preview.toLowerCase().indexOf(q) === -1) continue;
            out.push(item);
        }
        return out;
    }

    // Keep wl-paste --watch cliphist store alive as long as the shell runs
    Process {
        id: watchTextProc
        command: ["wl-paste", "--type", "text", "--watch", "cliphist", "store"]
        running: true
    }

    Process {
        id: watchImageProc
        command: ["wl-paste", "--type", "image", "--watch", "cliphist", "store"]
        running: true
    }

    Process {
        id: listProc
        property string buffer: ""
        command: ["cliphist", "list"]
        stdout: SplitParser {
            splitMarker: ""
            onRead: data => { listProc.buffer += data; }
        }
        onExited: (code, status) => {
            if (code !== 0) return;
            const lines = listProc.buffer.split("\n");
            const dateStr = Qt.formatDate(new Date(), "yyyy-MM-dd");
            const parsed = [];
            for (let i = 0; i < lines.length && parsed.length < 150; ++i) {
                const line = lines[i];
                if (!line) continue;
                const tabIdx = line.indexOf("\t");
                if (tabIdx <= 0) continue;
                const id = line.slice(0, tabIdx);
                const preview = line.slice(tabIdx + 1);
                const kind = root.detectKind(preview);
                const isBinImg = root.isBinaryImage(preview);
                let displayTitle = "";
                let displayLocation = "";
                if (isBinImg) {
                    const extMatch = preview.match(/\b(png|jpe?g|webp|bmp|gif|tiff)\b/i);
                    const ext = extMatch ? extMatch[1].toLowerCase() : "png";
                    displayTitle = "image-" + dateStr;
                    displayLocation = root.thumbDir + "/image-" + dateStr + "-" + Number(id) + "." + ext;
                }
                parsed.push({
                    id: id,
                    rawLine: line,
                    preview: preview,
                    kind: kind,
                    mediaPath: (kind === "image" || kind === "video") ? root.extractLocalPath(preview) : "",
                    isBinaryImage: isBinImg,
                    displayTitle: displayTitle,
                    displayLocation: displayLocation
                });
            }
            root.entries = parsed;
            root.rebuildSorted();
        }
    }

    Process {
        id: copyProc
        onExited: (code, status) => {
            if (code === 0) refreshTimer.restart();
        }
    }

    Process {
        id: deleteProc
        onExited: (code, status) => {
            root.refresh();
        }
    }

    Process {
        id: wipeProc
        command: ["cliphist", "wipe"]
        onExited: (code, status) => {
            root.refresh();
        }
    }

    Timer {
        id: refreshTimer
        interval: 120
        onTriggered: root.refresh()
    }

    Component {
        id: thumbProcComp
        Process {
            property string cacheKey: ""
            property string outPath: ""
            onExited: (code, status) => {
                const url = (code === 0 && outPath) ? ("file://" + outPath) : "";
                root.thumbCache[cacheKey] = url;
                const cbs = root._thumbCallbacks[cacheKey] || [];
                delete root._thumbCallbacks[cacheKey];
                if (url !== "") {
                    for (let i = 0; i < cbs.length; ++i) {
                        try { cbs[i](url); } catch (e) {}
                    }
                }
                destroy();
            }
        }
    }

    Process {
        id: macroInitProc
        onExited: (code, status) => {
            if (code === 0 && root.macroPhase === "recording" && BackendService.ready) {
                macroWatchProc.command = BackendService.internalCmd("macro-clip", ["watch", root.macroDir]);
                macroWatchProc.running = true;
            } else if (root.macroPhase === "recording") {
                root.cancelMacro(true);
                root.macroStatus("Macro Clipboard failed to start", "warn");
            }
        }
    }

    Process {
        id: macroWatchProc
        stdout: SplitParser {
            onRead: data => {
                const line = data.trim();
                if (line.indexOf("COUNT|") === 0) {
                    const n = parseInt(line.slice(6), 10);
                    if (!isNaN(n) && root.macroPhase === "recording") {
                        if (n > root.macroCount) {
                            SoundService.playBubblePop();
                        }
                        root.macroCount = n;
                    }
                }
            }
        }
    }

    Process {
        id: macroArmIdsProc
        property int armedCount: 0
        stdout: SplitParser {
            onRead: data => {
                const line = data.trim();
                if (line.indexOf("COUNT|") === 0) {
                    const n = parseInt(line.slice(6), 10);
                    if (!isNaN(n)) macroArmIdsProc.armedCount = n;
                }
            }
        }
        onExited: (code, status) => {
            if (code === 0 && armedCount > 0 && root.macroEnabled) {
                root.macroCount = armedCount;
                root.macroPhase = "ready";
                if (BackendService.ready) {
                    Quickshell.execDetached(BackendService.internalCmd("macro-clip", ["arm-bind", Quickshell.shellDir]));
                }
                SoundService.playRecordStop();
                root.macroStatus("Macro ready • " + armedCount + " " + (armedCount === 1 ? "item" : "items") + " (Ctrl+V)", "ok");
            } else {
                root.cancelMacro(true);
            }
        }
    }

    Process {
        id: macroPasteProc
        property int pastedCount: 0
        stdout: SplitParser {
            onRead: data => {
                const line = data.trim();
                if (line.indexOf("PASTED|") === 0) {
                    const n = parseInt(line.slice(7), 10);
                    if (!isNaN(n)) macroPasteProc.pastedCount = n;
                }
            }
        }
        onExited: (code, status) => {
            const n = pastedCount;
            root.macroPhase = "idle";
            root.macroCount = 0;
            root._unarmBind();
            if (n > 0) {
                SoundService.playBubblePop();
                root.macroStatus("Pasted " + n + " " + (n === 1 ? "item" : "items"), "ok");
            }
            refreshTimer.restart();
        }
    }

    Connections {
        target: BackendService
        function onReadyChanged() {
            if (BackendService.ready) root._unarmBind();
        }
        function onBackendUpdated() {
            if (BackendService.ready && BackendService.available && root.macroPhase === "idle") {
                root._unarmBind();
            }
        }
    }

    Component.onCompleted: {
        refresh();
        if (BackendService.ready) root._unarmBind();
    }
}
