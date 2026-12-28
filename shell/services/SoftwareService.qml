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
    property var localApps: []
    property var featuredItems: []
    property var searchResults: []
    property string lastQuery: ""
    property string activeSourceFilter: "all" // "all" | "modules" | "flatpak" | "system" | "local"
    property string discoverSort: "popular" // "popular" | "updated" | "name"
    property bool infoLoaded: false
    property bool loadingInstalled: false
    property bool loadingLocalApps: false
    property bool addingLocalApp: false
    property string localAppError: ""
    property string localAppSuccess: ""
    property bool loadingFeatured: false
    property bool searching: false
    property bool loadingDetails: false
    property var selectedDetails: null
    property string selectedDetailsKey: ""
    property string busyId: ""
    property string busySource: ""
    property string busyAction: "" // "" | "install" | "remove"
    property int busyProgress: 0
    property string busyStage: ""
    property string busySpeed: ""
    property string lastError: ""
    property string lastMessage: ""
    property bool authPromptOpen: false
    property string authPromptTitle: "Administrator Password Required"
    property string authPromptDesc: ""
    property string authPromptActionLabel: "Authenticate"
    property string authPromptError: ""
    property var _pendingAuthOp: null
    property var _lastAuthOp: null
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
        infoProc.command = BackendService.internalCmd("software", ["info", "--repo", BackendService.repoRoot]);
        infoProc.running = true;
    }

    property var _listProcs: ({})

    function _abortListProc(kind) {
        const p = _listProcs[kind];
        if (p) {
            if (p.running) p.running = false;
            p.destroy();
            delete _listProcs[kind];
        }
    }

    function _runListQuery(kind, seq, args) {
        _abortListProc(kind);
        const p = jsonListProcComp.createObject(root, {
            kind: kind,
            seq: seq,
            command: BackendService.internalCmd("software", args)
        });
        _listProcs[kind] = p;
        p.running = true;
    }

    function refreshInstalled(source) {
        if (!BackendService.ready) return;
        const src = source || "all";
        loadingInstalled = true;
        _runListQuery("list", 0, ["list", "--source", src, "--repo", BackendService.repoRoot]);
    }

    function refreshLocalApps() {
        if (!BackendService.ready) return;
        loadingLocalApps = true;
        _runListQuery("local-list", 0, ["local-list", "--repo", BackendService.repoRoot]);
    }

    function _normalizeLocalPath(raw) {
        let p = String(raw || "").trim();
        if (p.startsWith("file://")) {
            p = p.slice(7);
            try { p = decodeURIComponent(p); } catch (e) {}
        }
        return p;
    }

    property var _localAddQueue: []
    property var _localAddCallback: null

    function addLocalApp(filePath, onDone) {
        const normalized = _normalizeLocalPath(filePath);
        if (normalized === "") {
            localAppError = "Invalid file path";
            if (typeof onDone === "function") onDone(false, "Invalid file path");
            return;
        }
        if (!BackendService.ready) {
            localAppError = "Backend not ready";
            if (typeof onDone === "function") onDone(false, "Backend not ready");
            return;
        }
        _localAddQueue.push({ path: normalized, cb: onDone || null });
        if (!addingLocalApp) {
            _pumpLocalAddQueue();
        }
    }

    function _pumpLocalAddQueue() {
        if (addingLocalApp || _localAddQueue.length === 0) return;
        const next = _localAddQueue.shift();
        addingLocalApp = true;
        localAppError = "";
        localAppSuccess = "";
        _localAddCallback = next.cb;
        localAddProc.outBuf = "";
        localAddProc.errBuf = "";
        localAddProc.command = BackendService.internalCmd("software", ["local-add", next.path, "--repo", BackendService.repoRoot]);
        localAddProc.running = false;
        localAddProc.running = true;
    }

    function launchLocalApp(item) {
        if (!item || !item.execPath) return;
        Quickshell.execDetached([String(item.execPath)]);
    }

    function launchItem(item, details) {
        if (!item) return;
        if (item.source === "modules") {
            ModuleApi.openModule(item.id, null);
            return;
        }
        if (item.source === "local") {
            launchLocalApp(item);
            return;
        }
        if (item.source === "flatpak") {
            Quickshell.execDetached(["flatpak", "run", String(item.id)]);
            return;
        }
        const execCmd = (details && details.exec) ? String(details.exec).trim() : "";
        if (execCmd !== "") {
            Quickshell.execDetached(["sh", "-c", execCmd]);
        } else {
            Quickshell.execDetached(["gtk-launch", String(item.id)]);
        }
    }

    function clearDetails() {
        _abortListProc("details");
        loadingDetails = false;
        selectedDetails = null;
        selectedDetailsKey = "";
    }

    function fetchDetails(item) {
        if (!item || !item.id || !BackendService.ready) return;
        const src = String(item.source || "system");
        const id = String(item.id);
        const key = src + ":" + id;
        selectedDetailsKey = key;
        selectedDetails = {
            id: id,
            source: src,
            name: item.name || id,
            summary: item.summary || "",
            description: item.summary || "",
            version: item.version || "",
            size: item.sizeBytes ? (Number(item.sizeBytes) / (1024 * 1024)).toFixed(1) + " MB" : "",
            license: "",
            origin: item.origin || "",
            homepage: "",
            location: item.execPath || item.id || "",
            exec: item.execPath || "",
            installed: Boolean(item.installed),
            dependencies: []
        };
        loadingDetails = true;
        const args = ["details", "--source", src, id, "--repo", BackendService.repoRoot];
        if (item.origin) {
            args.push("--origin");
            args.push(String(item.origin));
        }
        _runListQuery("details", 0, args);
    }

    function refreshFeatured(source, sort, limit) {
        if (!BackendService.ready) return;
        const src = source || activeSourceFilter || "all";
        const srt = sort || discoverSort || "popular";
        const lim = String(typeof limit === "number" ? limit : 18);
        _featuredSeq += 1;
        discoverSort = srt;
        loadingFeatured = true;
        _runListQuery("featured", _featuredSeq, [
            "featured",
            "--source", src,
            "--sort", srt,
            "--limit", lim,
            "--repo", BackendService.repoRoot
        ]);
    }

    function releaseViewCaches() {
        _searchSeq += 1;
        _featuredSeq += 1;
        _abortListProc("search");
        _abortListProc("featured");
        _abortListProc("list");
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
        _abortListProc("search");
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
        _runListQuery("search", _searchSeq, [
            "search", q,
            "--source", src,
            "--limit", lim,
            "--repo", BackendService.repoRoot
        ]);
    }

    function _runOp(action, source, id, extraArgs, onDone, opts) {
        if (!BackendService.ready) {
            if (typeof onDone === "function") onDone(false, "Backend not ready");
            return;
        }
        if (isBusy) {
            if (typeof onDone === "function") onDone(false, "Another operation is already running");
            return;
        }
        const modEntry = (source === "modules")
            ? (ModuleService.getCatalogModule(id) || ModuleService.getModule(id))
            : null;
        const modNeedsDeps = action === "install"
            && source === "modules"
            && !(opts && opts.noDeps)
            && (!modEntry || !Array.isArray(modEntry.missingPackages) || modEntry.missingPackages.length > 0);
        const needsPriv = (source === "system") || modNeedsDeps || Boolean(opts && opts.needsPriv);
        const sudoPassword = (opts && typeof opts.sudoPassword === "string") ? opts.sudoPassword : "";
        if (needsPriv && sudoPassword === "") {
            const mgr = (info && info.pkgMgr) ? info.pkgMgr : "package manager";
            const verb = action === "install" ? "install" : "remove";
            _pendingAuthOp = {
                action: action,
                source: source,
                id: id,
                extraArgs: (extraArgs || []).slice(),
                onDone: onDone || null,
                opts: Object.assign({}, opts || {})
            };
            authPromptTitle = "Administrator Password Required";
            authPromptDesc = "Enter your sudo password to " + verb + " " + id + " via " + mgr + ".";
            authPromptActionLabel = action === "install" ? "Authenticate & Install" : "Authenticate & Remove";
            authPromptError = "";
            authPromptOpen = true;
            ModuleApi.openSoftware(source === "modules" ? id : "");
            return;
        }
        if (typeof onDone === "function") {
            _opCallbacks.push(onDone);
        }
        _lastAuthOp = needsPriv ? {
            action: action,
            source: source,
            id: id,
            extraArgs: (extraArgs || []).slice(),
            onDone: onDone || null,
            opts: Object.assign({}, opts || {}, { sudoPassword: "" })
        } : null;
        busyAction = action;
        busySource = source;
        busyId = id;
        busyProgress = 8;
        busyStage = (action === "install" ? "Installing " : "Removing ") + id + "...";
        busySpeed = "";
        lastError = "";
        lastMessage = "";
        opProc.doneReceived = false;
        opProc.doneOk = false;
        opProc.doneErr = "";
        opProc.errBuf = "";

        const args = [action, "--source", source, id, "--repo", BackendService.repoRoot].concat(extraArgs || []);
        if (sudoPassword !== "") {
            args.push("--sudo-stdin");
        }
        opProc.command = BackendService.internalCmd("software", args);
        opProc.stdinEnabled = sudoPassword !== "";
        opProc.pendingStdin = sudoPassword !== "" ? (sudoPassword + "\n") : "";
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

    function cancelAuthPrompt() {
        authPromptOpen = false;
        authPromptError = "";
        const pending = _pendingAuthOp;
        _pendingAuthOp = null;
        if (pending && typeof pending.onDone === "function") {
            try { pending.onDone(false, "Authentication cancelled"); } catch (e) {}
        }
    }

    function submitAuthPassword(password) {
        if (!password || password.length === 0) {
            authPromptError = "Password cannot be empty";
            return;
        }
        const pending = _pendingAuthOp;
        if (!pending) {
            authPromptOpen = false;
            return;
        }
        _pendingAuthOp = null;
        authPromptOpen = false;
        authPromptError = "";
        const nextOpts = Object.assign({}, pending.opts || {}, { sudoPassword: password });
        _runOp(pending.action, pending.source, pending.id, pending.extraArgs, pending.onDone, nextOpts);
    }

    function installItem(source, id, opts, onDone) {
        const extra = [];
        if (opts && opts.noDeps) extra.push("--no-deps");
        if (opts && opts.user) extra.push("--user");
        if (opts && opts.origin) {
            extra.push("--origin");
            extra.push(String(opts.origin));
        }
        _runOp("install", source, id, extra, onDone, opts);
    }

    function removeItem(source, id, opts, onDone) {
        const extra = [];
        const removeDeps = Boolean(opts && opts.removeDeps);
        if (opts && opts.purgeData) extra.push("--purge-data");
        if (removeDeps) extra.push("--remove-deps");
        const nextOpts = removeDeps ? Object.assign({}, opts || {}, { needsPriv: true }) : opts;
        _runOp("remove", source, id, extra, onDone, nextOpts);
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

    Component {
        id: jsonListProcComp
        Process {
            id: qp
            property string kind: ""
            property int seq: 0
            property string outBuf: ""
            property string errBuf: ""
            stdout: StdioCollector { onStreamFinished: qp.outBuf = text || "" }
            stderr: StdioCollector { onStreamFinished: qp.errBuf = text || "" }
            onExited: function(code) {
                if (root._listProcs[qp.kind] === qp) delete root._listProcs[qp.kind];
                if (qp.kind === "list") root.loadingInstalled = false;
                else if (qp.kind === "local-list") root.loadingLocalApps = false;
                else if (qp.kind === "details") root.loadingDetails = false;
                else if (qp.kind === "search") {
                    if (qp.seq !== root._searchSeq) { qp.destroy(); return; }
                    root.searching = false;
                } else if (qp.kind === "featured") {
                    if (qp.seq !== root._featuredSeq) { qp.destroy(); return; }
                    root.loadingFeatured = false;
                }
                if (code === 0) {
                    try {
                        const parsed = JSON.parse((qp.outBuf || "").trim() || (qp.kind === "details" ? "{}" : "[]"));
                        if (qp.kind === "details") {
                            if (parsed && typeof parsed === "object" && (parsed.source + ":" + parsed.id) === root.selectedDetailsKey) {
                                root.selectedDetails = parsed;
                            }
                        } else if (Array.isArray(parsed)) {
                            if (qp.kind === "list") root.installedItems = parsed;
                            else if (qp.kind === "local-list") root.localApps = parsed;
                            else if (qp.kind === "search") root.searchResults = parsed;
                            else root.featuredItems = parsed;
                        }
                    } catch (e) {
                        root.lastError = "Failed parsing " + qp.kind + ": " + e;
                    }
                } else if (qp.errBuf.trim() !== "") {
                    root.lastError = qp.errBuf.trim();
                }
                qp.destroy();
            }
        }
    }

    Process {
        id: opProc
        property bool doneReceived: false
        property bool doneOk: false
        property string doneErr: ""
        property string errBuf: ""
        property string pendingStdin: ""
        running: false

        onRunningChanged: {
            if (running && pendingStdin !== "") {
                opProc.write(pendingStdin);
                opProc.pendingStdin = "";
                opProc.stdinEnabled = false;
            }
        }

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
                        if (typeof ev.speed === "string" && ev.speed !== "") {
                            root.busySpeed = ev.speed;
                        }
                        const statusText = root.busySpeed !== ""
                            ? (txt + " • " + root.busySpeed)
                            : txt;
                        ModuleApi.setStatus("paithosh-software", {
                            icon: root.busyAction === "install" ? "download" : "trash",
                            text: statusText,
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
            const isBadPwd = !ok && /incorrect sudo password|incorrect password|sorry, try again/i.test(err);

            root.busyId = "";
            root.busySource = "";
            root.busyAction = "";
            root.busyProgress = ok ? 100 : 0;
            root.busyStage = "";
            root.busySpeed = "";

            if (isBadPwd && root._lastAuthOp) {
                root._opCallbacks = [];
                root._pendingAuthOp = root._lastAuthOp;
                root._lastAuthOp = null;
                root.authPromptError = "Incorrect sudo password. Please try again.";
                root.authPromptOpen = true;
                ModuleApi.clearStatus("paithosh-software");
                return;
            }
            root._lastAuthOp = null;

            if (ok) {
                if (action === "remove" && source === "modules") {
                    ModuleService.onModuleUninstalled(targetId, ModuleApi.shellStateRef);
                }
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
            if (source === "local" || root.localApps.length > 0) {
                root.refreshLocalApps();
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

    Process {
        id: localAddProc
        property string outBuf: ""
        property string errBuf: ""
        running: false

        stdout: StdioCollector { onStreamFinished: localAddProc.outBuf = text || "" }
        stderr: StdioCollector { onStreamFinished: localAddProc.errBuf = text || "" }

        onExited: function(code) {
            root.addingLocalApp = false;
            let ok = false;
            let err = "";
            let addedName = "";
            try {
                const parsed = JSON.parse((localAddProc.outBuf || "").trim() || "{}");
                ok = Boolean(parsed && parsed.ok);
                if (ok && parsed.item) {
                    addedName = String(parsed.item.name || parsed.item.id || "App");
                } else {
                    err = String((parsed && parsed.error) || localAddProc.errBuf.trim() || "Failed to add app");
                }
            } catch (e) {
                ok = (code === 0);
                err = ok ? "" : (localAddProc.errBuf.trim() || "Failed to add app");
            }

            if (ok) {
                root.localAppError = "";
                root.localAppSuccess = "Added " + addedName + " to launcher";
                root.refreshLocalApps();
                if (root.installedItems.length > 0) {
                    root.refreshInstalled("all");
                }
                ModuleApi.setStatus("paithosh-software", {
                    icon: "check",
                    text: "Added " + addedName,
                    tone: "ok",
                    autoHideMs: 3000,
                    onClick: function() { ModuleApi.openSoftware(""); }
                });
            } else {
                root.localAppSuccess = "";
                root.localAppError = err;
            }

            const cb = root._localAddCallback;
            root._localAddCallback = null;
            if (typeof cb === "function") {
                try { cb(ok, ok ? addedName : err); } catch (e) {}
            }
            if (root._localAddQueue.length > 0) {
                root._pumpLocalAddQueue();
            }
        }
    }
}
