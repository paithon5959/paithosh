pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property var info: ({
        distroId: "",
        distroFamily: "",
        distroPretty: "",
        pkgMgr: "",
        aurHelper: "",
        hasFlatpak: false,
        flatpakRemotes: [],
        catalogDir: "",
        runtimeDir: "",
        hasPkexec: false
    })
    property var installedItems: []
    property var featuredItems: []
    property var searchResults: []
    property string lastQuery: ""
    property string activeSourceFilter: "all" // "all" | "modules" | "flatpak" | "system"
    property string discoverSort: "popular" // "popular" | "updated" | "name"
    property bool infoLoaded: false
    property bool loadingInstalled: false
    property bool loadingFeatured: false
    property bool searching: false
    property string busyId: ""
    property string busySource: ""
    property string busyAction: "" // "" | "install" | "remove"
    property int busyProgress: 0
    property string busyStage: ""
    property string lastError: ""
    property string lastMessage: ""
    property int _searchSeq: 0
    property int _featuredSeq: 0
    property var _opCallbacks: []

    readonly property bool isBusy: busyId !== ""

    Component.onCompleted: {
        if (BackendService.ready) refreshInfo();
    }

    Connections {
        target: BackendService
        function onReadyChanged() {
            if (BackendService.ready && !root.infoLoaded) root.refreshInfo();
        }
        function onBackendUpdated() {
            if (BackendService.ready && BackendService.available) root.refreshInfo();
        }
    }

    function refreshInfo() {
        if (!BackendService.ready || infoProc.running) return;
        infoProc.outBuf = "";
        infoProc.command = BackendService.cmd("software", ["info", "--repo", BackendService.repoRoot]);
        infoProc.running = true;
    }

    function refreshInstalled(source) {
        if (!BackendService.ready) return;
        const src = source || "all";
        loadingInstalled = true;
        listProc.outBuf = "";
        listProc.errBuf = "";
        listProc.command = BackendService.cmd("software", ["list", "--source", src, "--repo", BackendService.repoRoot]);
        listProc.running = false;
        listProc.running = true;
    }

    function refreshFeatured(source, sort, limit) {
        if (!BackendService.ready) return;
        const src = source || activeSourceFilter || "all";
        const srt = sort || discoverSort || "popular";
        const lim = String(typeof limit === "number" ? limit : 18);
        _featuredSeq += 1;
        discoverSort = srt;
        loadingFeatured = true;
        featuredProc.seq = _featuredSeq;
        featuredProc.outBuf = "";
        featuredProc.errBuf = "";
        featuredProc.command = BackendService.cmd("software", [
            "featured",
            "--source", src,
            "--sort", srt,
            "--limit", lim,
            "--repo", BackendService.repoRoot
        ]);
        featuredProc.running = false;
        featuredProc.running = true;
    }

    function releaseViewCaches() {
        _searchSeq += 1;
        _featuredSeq += 1;
        if (searchProc.running) searchProc.running = false;
        if (featuredProc.running) featuredProc.running = false;
        if (listProc.running) listProc.running = false;
        searching = false;
        loadingFeatured = false;
        loadingInstalled = false;
        lastQuery = "";
        searchResults = [];
        featuredItems = [];
        if (!isBusy) {
            installedItems = [];
        }
    }

    function clearSearch() {
        _searchSeq += 1;
        if (searchProc.running) searchProc.running = false;
        searching = false;
        lastQuery = "";
        searchResults = [];
    }

    function search(query, source, limit) {
        const q = String(query || "").trim();
        if (q === "") {
            clearSearch();
            return;
        }
        if (!BackendService.ready) return;
        const src = source || activeSourceFilter || "all";
        const lim = String(typeof limit === "number" ? limit : 32);
        _searchSeq += 1;
        searching = true;
        lastQuery = q;
        lastError = "";
        searchProc.seq = _searchSeq;
        searchProc.outBuf = "";
        searchProc.errBuf = "";
        searchProc.command = BackendService.cmd("software", [
            "search", q,
            "--source", src,
            "--limit", lim,
            "--repo", BackendService.repoRoot
        ]);
        searchProc.running = false;
        searchProc.running = true;
    }

    function _runOp(action, source, id, extraArgs, onDone) {
        if (!BackendService.ready) {
            if (typeof onDone === "function") onDone(false, "Backend not ready");
            return;
        }
        if (isBusy) {
            if (typeof onDone === "function") onDone(false, "Another operation is already running");
            return;
        }
        if (typeof onDone === "function") {
            _opCallbacks.push(onDone);
        }
        busyAction = action;
        busySource = source;
        busyId = id;
        busyProgress = 8;
        busyStage = (action === "install" ? "Installing " : "Removing ") + id + "...";
        lastError = "";
        lastMessage = "";
        opProc.doneReceived = false;
        opProc.doneOk = false;
        opProc.doneErr = "";
        opProc.errBuf = "";

        const args = [action, "--source", source, id, "--repo", BackendService.repoRoot].concat(extraArgs || []);
        opProc.command = BackendService.cmd("software", args);
        opProc.running = false;
        opProc.running = true;

        ModuleApi.setStatus("paithosh-software", {
            icon: action === "install" ? "download" : "trash",
            text: busyStage,
            tone: "info",
            progress: 0.08,
            onClick: function() {
                ModuleApi.openSoftware(source === "modules" ? id : "");
            }
        });
    }

    function installItem(source, id, opts, onDone) {
        const extra = [];
        if (opts && opts.noDeps) extra.push("--no-deps");
        if (opts && opts.user) extra.push("--user");
        if (opts && opts.origin) {
            extra.push("--origin");
            extra.push(String(opts.origin));
        }
        _runOp("install", source, id, extra, onDone);
    }

    function removeItem(source, id, opts, onDone) {
        const extra = [];
        if (opts && opts.purgeData) extra.push("--purge-data");
        if (source === "modules") {
            ModuleService.onModuleUninstalled(id, ModuleApi.shellStateRef);
        }
        _runOp("remove", source, id, extra, onDone);
    }

    Process {
        id: infoProc
        property string outBuf: ""
        running: false
        stdout: StdioCollector {
            onStreamFinished: infoProc.outBuf = text || ""
        }
        onExited: function(code) {
            if (code !== 0) return;
            try {
                const parsed = JSON.parse((infoProc.outBuf || "").trim() || "{}");
                if (parsed && typeof parsed === "object") {
                    root.info = parsed;
                    root.infoLoaded = true;
                }
            } catch (e) {}
        }
    }

    Process {
        id: listProc
        property string outBuf: ""
        property string errBuf: ""
        running: false
        stdout: StdioCollector {
            onStreamFinished: listProc.outBuf = text || ""
        }
        stderr: StdioCollector {
            onStreamFinished: listProc.errBuf = text || ""
        }
        onExited: function(code) {
            root.loadingInstalled = false;
            if (code === 0) {
                try {
                    const parsed = JSON.parse((listProc.outBuf || "").trim() || "[]");
                    if (Array.isArray(parsed)) root.installedItems = parsed;
                } catch (e) {
                    root.lastError = "Failed parsing installed list: " + e;
                }
            } else if (listProc.errBuf.trim() !== "") {
                root.lastError = listProc.errBuf.trim();
            }
        }
    }

    Process {
        id: searchProc
        property int seq: 0
        property string outBuf: ""
        property string errBuf: ""
        running: false
        stdout: StdioCollector {
            onStreamFinished: searchProc.outBuf = text || ""
        }
        stderr: StdioCollector {
            onStreamFinished: searchProc.errBuf = text || ""
        }
        onExited: function(code) {
            if (searchProc.seq !== root._searchSeq) return;
            root.searching = false;
            if (code === 0) {
                try {
                    const parsed = JSON.parse((searchProc.outBuf || "").trim() || "[]");
                    if (Array.isArray(parsed)) root.searchResults = parsed;
                } catch (e) {
                    root.lastError = "Failed parsing search results: " + e;
                }
            } else if (searchProc.errBuf.trim() !== "") {
                root.lastError = searchProc.errBuf.trim();
            }
        }
    }

    Process {
        id: featuredProc
        property int seq: 0
        property string outBuf: ""
        property string errBuf: ""
        running: false
        stdout: StdioCollector {
            onStreamFinished: featuredProc.outBuf = text || ""
        }
        stderr: StdioCollector {
            onStreamFinished: featuredProc.errBuf = text || ""
        }
        onExited: function(code) {
            if (featuredProc.seq !== root._featuredSeq) return;
            root.loadingFeatured = false;
            if (code === 0) {
                try {
                    const parsed = JSON.parse((featuredProc.outBuf || "").trim() || "[]");
                    if (Array.isArray(parsed)) root.featuredItems = parsed;
                } catch (e) {
                    root.lastError = "Failed parsing featured apps: " + e;
                }
            } else if (featuredProc.errBuf.trim() !== "") {
                root.lastError = featuredProc.errBuf.trim();
            }
        }
    }

    Process {
        id: opProc
        property bool doneReceived: false
        property bool doneOk: false
        property string doneErr: ""
        property string errBuf: ""
        running: false

        stdout: SplitParser {
            onRead: function(line) {
                const t = (line || "").trim();
                if (t === "") return;
                try {
                    const ev = JSON.parse(t);
                    if (ev.type === "stage") {
                        const pct = typeof ev.pct === "number" ? Math.max(0, Math.min(100, Math.round(ev.pct))) : root.busyProgress;
                        const txt = String(ev.text || root.busyStage);
                        root.busyProgress = pct;
                        root.busyStage = txt;
                        ModuleApi.setStatus("paithosh-software", {
                            icon: root.busyAction === "install" ? "download" : "trash",
                            text: txt,
                            tone: "info",
                            progress: pct / 100.0,
                            onClick: function() {
                                ModuleApi.openSoftware(root.busySource === "modules" ? root.busyId : "");
                            }
                        });
                    } else if (ev.type === "done") {
                        opProc.doneReceived = true;
                        opProc.doneOk = Boolean(ev.ok);
                        opProc.doneErr = String(ev.error || "");
                    }
                } catch (e) {}
            }
        }

        stderr: StdioCollector {
            onStreamFinished: opProc.errBuf = text || ""
        }

        onExited: function(code) {
            const action = root.busyAction;
            const source = root.busySource;
            const targetId = root.busyId;
            const ok = opProc.doneReceived ? opProc.doneOk : (code === 0);
            const err = opProc.doneReceived
                ? opProc.doneErr
                : ((opProc.errBuf || "").trim() || (ok ? "" : "Operation failed"));

            root.busyId = "";
            root.busySource = "";
            root.busyAction = "";
            root.busyProgress = ok ? 100 : 0;
            root.busyStage = "";

            if (ok) {
                const msg = (action === "install" ? "Installed " : "Removed ") + targetId;
                root.lastMessage = msg;
                root.lastError = "";
                ModuleApi.setStatus("paithosh-software", {
                    icon: "check",
                    text: msg,
                    tone: "ok",
                    autoHideMs: 3200,
                    onClick: function() {
                        if (source === "modules" && action === "install") {
                            ModuleApi.openModule(targetId, null);
                        } else {
                            ModuleApi.openSoftware("");
                        }
                    }
                });
            } else {
                root.lastError = err;
                ModuleApi.setStatus("paithosh-software", {
                    icon: "alert-triangle",
                    text: (action === "install" ? "Install failed: " : "Remove failed: ") + targetId,
                    tone: "danger",
                    autoHideMs: 4500,
                    onClick: function() {
                        ModuleApi.openSoftware(source === "modules" ? targetId : "");
                    }
                });
            }

            if (source === "modules") {
                ModuleService.refresh(null);
            }
            if (root.installedItems.length > 0) {
                root.refreshInstalled("all");
            }
            if (root.featuredItems.length > 0) {
                root.refreshFeatured(root.activeSourceFilter, root.discoverSort, 18);
            }
            if (root.lastQuery !== "") {
                root.search(root.lastQuery, root.activeSourceFilter, 32);
            }

            const cbs = root._opCallbacks.slice();
            root._opCallbacks = [];
            for (let i = 0; i < cbs.length; ++i) {
                try {
                    cbs[i](ok, err);
                } catch (e) {}
            }
        }
    }
}
