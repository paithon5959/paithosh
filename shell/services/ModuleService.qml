pragma Singleton
import QtQuick
import QtQml.Models
import Quickshell
import Quickshell.Io
import ".."

Singleton {
    id: root

    property var catalog: []
    property var installedModules: []
    property bool loading: false
    property int revision: 0
    property int serviceRevision: 0
    property var serviceErrors: ({})
    property int serviceErrorRevision: 0
    property var hotRevisions: ({})
    property var _services: ({})
    property var _pendingCallbacks: []
    property string openIslandApp: ""
    property var openDetachedApps: []
    property var _pendingUnloads: ({})

    property ListModel serviceModel: ListModel {}

    Timer {
        id: unloadSweepTimer
        interval: 80
        repeat: true
        running: Object.keys(root._pendingUnloads).length > 0
        onTriggered: root._sweepPendingUnloads()
    }

    Component.onCompleted: {
        if (BackendService.ready) refresh(null);
    }

    Connections {
        target: BackendService
        function onReadyChanged() {
            if (BackendService.ready) root.refresh(null);
        }
        function onBackendUpdated() {
            if (BackendService.ready && BackendService.available) root.refresh(null);
        }
    }

    function hotRev(id) {
        const target = String(id || "").trim();
        return Number(hotRevisions[target] || 0);
    }

    function _withRev(url, id) {
        if (!url || url === "") return "";
        const r = hotRev(id);
        return r > 0 ? (url + "?rev=" + r) : url;
    }

    // software.rs defaults omitted allowBackground to false; keep existing 0-dep
    // background modules running until manifests explicitly declare allowBackground.
    readonly property var _legacyBackgroundIds: ["agent-helper", "automation", "tasks"]

    function _isForegroundOnly(m) {
        if (!m || m.allowBackground === true) return false;
        if (Array.isArray(m.deps) && m.deps.length > 0) return true;
        return _legacyBackgroundIds.indexOf(String(m.id || "")) === -1;
    }

    function _isAppOpen(id) {
        const target = String(id || "").trim();
        return target !== "" && (openIslandApp === target || openDetachedApps.indexOf(target) !== -1);
    }

    function _sweepPendingUnloads() {
        const now = Date.now();
        const keys = Object.keys(_pendingUnloads);
        if (keys.length === 0) return;
        const next = {};
        let expired = false;
        for (let i = 0; i < keys.length; ++i) {
            const k = keys[i];
            if (now >= _pendingUnloads[k]) {
                expired = true;
            } else {
                next[k] = _pendingUnloads[k];
            }
        }
        _pendingUnloads = next;
        if (expired) {
            _syncServiceModel(installedModules);
        }
    }

    function setOpenApps(islandApp, detachedApps) {
        const nextIsland = String(islandApp || "").trim();
        const nextDetached = Array.isArray(detachedApps)
            ? detachedApps.map(function(a) { return String(a || "").trim(); }).filter(function(a) { return a !== ""; })
            : (String(detachedApps || "").trim() !== "" ? [String(detachedApps).trim()] : []);
        const sameDetached = nextDetached.length === openDetachedApps.length
            && nextDetached.every(function(a, idx) { return openDetachedApps[idx] === a; });
        if (nextIsland === openIslandApp && sameDetached) return;
        openIslandApp = nextIsland;
        openDetachedApps = nextDetached;

        const mounted = {};
        for (let i = 0; i < serviceModel.count; ++i) {
            mounted[serviceModel.get(i).moduleId] = true;
        }

        const nextPending = Object.assign({}, _pendingUnloads);
        let pendingChanged = false;
        const graceMs = Math.max(80, Theme.smoothMs + 60);

        for (let i = 0; i < installedModules.length; ++i) {
            const m = installedModules[i];
            if (!_isForegroundOnly(m)) continue;
            if (_isAppOpen(m.id)) {
                if (nextPending[m.id] !== undefined) {
                    delete nextPending[m.id];
                    pendingChanged = true;
                }
            } else if (mounted[m.id] && nextPending[m.id] === undefined) {
                const svc = _services[m.id];
                if (svc && typeof svc.stopTasks === "function") {
                    try { svc.stopTasks(); } catch (e) {}
                }
                nextPending[m.id] = Date.now() + graceMs;
                pendingChanged = true;
            }
        }

        if (pendingChanged) {
            _pendingUnloads = nextPending;
        }
        _syncServiceModel(installedModules);
    }

    function _syncServiceModel(installedList) {
        const wantById = {};
        const wantOrder = [];
        for (let i = 0; i < installedList.length; ++i) {
            const m = installedList[i];
            if (!m || !m.entryService || m.entryService === "") continue;
            if (_isForegroundOnly(m) && !_isAppOpen(m.id) && _pendingUnloads[m.id] === undefined) {
                continue;
            }
            const url = _withRev("file://" + m.installDir + "/" + m.entryService, m.id);
            wantById[m.id] = {
                moduleId: m.id,
                installDir: m.installDir,
                entryService: m.entryService,
                serviceUrl: url,
                version: String(m.installedVersion || m.version || "1.0.0")
            };
            wantOrder.push(m.id);
        }

        // Remove uninstalled or changed modules first without disturbing unchanged services
        for (let i = serviceModel.count - 1; i >= 0; --i) {
            const row = serviceModel.get(i);
            const target = wantById[row.moduleId];
            if (!target || row.serviceUrl !== target.serviceUrl || row.version !== target.version) {
                ModuleApi.cleanupModule(row.moduleId);
                unregisterServiceInstance(row.moduleId);
                serviceModel.remove(i);
            }
        }

        const haveIds = {};
        for (let i = 0; i < serviceModel.count; ++i) {
            haveIds[serviceModel.get(i).moduleId] = true;
        }
        for (let i = 0; i < wantOrder.length; ++i) {
            const id = wantOrder[i];
            if (!haveIds[id]) {
                serviceModel.append(wantById[id]);
            }
        }
    }

    function refresh(onDone) {
        if (typeof onDone === "function") {
            _pendingCallbacks.push(onDone);
        }
        if (!BackendService.ready) return;
        if (loading) return;
        loading = true;
        probeProc._reset();
        probeProc.command = BackendService.internalCmd("software", ["modules", "--repo", BackendService.repoRoot]);
        probeProc.running = false;
        probeProc.running = true;
    }

    function reloadModule(id, onDone) {
        const target = String(id || "").trim();
        if (target === "") {
            if (typeof onDone === "function") onDone(false);
            return;
        }
        refresh(function(ok) {
            if (!ok || !isInstalled(target)) {
                if (typeof onDone === "function") onDone(false);
                return;
            }
            setServiceError(target, "");
            const next = Object.assign({}, hotRevisions);
            next[target] = Number(next[target] || 0) + 1;
            hotRevisions = next;
            _syncServiceModel(installedModules);
            revision += 1;
            if (typeof onDone === "function") onDone(true);
        });
    }

    function _findById(list, id) {
        const target = String(id || "").trim();
        if (target === "") return null;
        for (let i = 0; i < list.length; ++i) {
            if (list[i] && list[i].id === target) return list[i];
        }
        return null;
    }

    function getModule(id) { return _findById(installedModules, id); }
    function getCatalogModule(id) { return _findById(catalog, id); }

    function isInstalled(id) {
        return getModule(id) !== null;
    }

    function getService(id) {
        void serviceRevision;
        const target = String(id || "").trim();
        return _services[target] || null;
    }

    function registerServiceInstance(id, obj) {
        const target = String(id || "").trim();
        if (target === "" || !obj) return;
        const next = Object.assign({}, _services);
        next[target] = obj;
        _services = next;
        serviceRevision += 1;
    }

    function unregisterServiceInstance(id) {
        const target = String(id || "").trim();
        if (target === "" || !_services[target]) return;
        const next = Object.assign({}, _services);
        delete next[target];
        _services = next;
        serviceRevision += 1;
    }

    function setServiceError(id, msg) {
        const target = String(id || "").trim();
        if (target === "") return;
        const text = String(msg || "").trim();
        const prev = String(serviceErrors[target] || "");
        if (prev === text) return;
        const next = Object.assign({}, serviceErrors);
        if (text === "") delete next[target];
        else next[target] = text;
        serviceErrors = next;
        serviceErrorRevision += 1;
    }

    function getServiceError(id) {
        void serviceErrorRevision;
        const target = String(id || "").trim();
        if (target === "") return "";
        return String(serviceErrors[target] || "");
    }

    function resolveViewUrl(id) {
        const mod = getModule(id);
        if (!mod || !mod.installDir || !mod.entryView) return "";
        return _withRev("file://" + mod.installDir + "/" + mod.entryView, mod.id);
    }

    function handleHotReloadEvent(ev) {
        if (!ev || ev.event !== "reloaded") return;
        const id = String(ev.moduleId || "").trim();
        if (id === "") return;
        const mod = getModule(id);
        if (!mod) return;

        const next = Object.assign({}, hotRevisions);
        next[id] = Number(next[id] || 0) + 1;
        hotRevisions = next;

        const displayName = (mod.name && String(mod.name).trim() !== "") ? String(mod.name).trim() : id;
        const notifyReload = () => ModuleApi.setStatus("__hotreload", {
            icon: "refresh",
            text: "Reloaded " + displayName,
            tone: "ok",
            autoHideMs: 1800
        });
        const kind = String(ev.kind || "view");
        if (kind === "service" || kind === "manifest") {
            refresh(function(ok) { if (ok) notifyReload(); });
        } else {
            revision += 1;
            notifyReload();
        }
    }

    function onModuleUninstalled(id, shellState) {
        const target = String(id || "").trim();
        if (target === "") return;
        if (shellState) {
            if (shellState.islandApp === target) shellState.collapseIslandApp();
            if (shellState.isDetached(target)) shellState.closeDetachedApp(target);
        }
        ModuleApi.cleanupModule(target);
        unregisterServiceInstance(target);
        setServiceError(target, "");
        // Remove from serviceModel immediately so Loader destroys its service synchronously
        for (let i = serviceModel.count - 1; i >= 0; --i) {
            if (serviceModel.get(i).moduleId === target) {
                serviceModel.remove(i);
            }
        }
        installedModules = installedModules.filter(function(m) { return m && m.id !== target; });
        revision += 1;
    }

    Process {
        id: probeProc
        property string outBuf: ""
        property string errBuf: ""
        property bool _exited: false
        property int _exitCode: -1
        property bool _outDone: false
        property bool _errDone: false
        property bool _finished: false
        running: false

        function _reset() {
            probeFlushTimer.stop();
            outBuf = "";
            errBuf = "";
            _exited = false;
            _exitCode = -1;
            _outDone = false;
            _errDone = false;
            _finished = false;
        }

        function _tryFinish(force) {
            if (_finished || !_exited) return;
            if (!force && (!_outDone || !_errDone)) return;
            _finished = true;
            probeFlushTimer.stop();
            const rawOut = outBuf || (stdout ? String(stdout.text || "") : "");
            root.loading = false;
            if (_exitCode === 0) {
                try {
                    const parsed = JSON.parse(rawOut.trim() || "[]");
                    if (Array.isArray(parsed)) {
                        root.catalog = parsed;
                        const inst = parsed.filter(function(m) { return Boolean(m && m.installed); });
                        root.installedModules = inst;
                        const instSet = {};
                        for (let i = 0; i < inst.length; ++i) instSet[inst[i].id] = true;
                        const errKeys = Object.keys(root.serviceErrors);
                        if (errKeys.length > 0) {
                            const nextErrs = {};
                            let changed = false;
                            for (let i = 0; i < errKeys.length; ++i) {
                                const k = errKeys[i];
                                if (instSet[k]) nextErrs[k] = root.serviceErrors[k];
                                else changed = true;
                            }
                            if (changed) {
                                root.serviceErrors = nextErrs;
                                root.serviceErrorRevision += 1;
                            }
                        }
                        root._syncServiceModel(inst);
                        root.revision += 1;
                    }
                } catch (e) {}
            }

            const cbs = root._pendingCallbacks.slice();
            root._pendingCallbacks = [];
            for (let i = 0; i < cbs.length; ++i) {
                try {
                    cbs[i](_exitCode === 0);
                } catch (e) {}
            }
        }

        Timer {
            id: probeFlushTimer
            interval: 150
            repeat: false
            onTriggered: probeProc._tryFinish(true)
        }

        stdout: StdioCollector {
            onStreamFinished: {
                probeProc.outBuf = text || "";
                probeProc._outDone = true;
                probeProc._tryFinish(false);
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                probeProc.errBuf = text || "";
                probeProc._errDone = true;
                probeProc._tryFinish(false);
            }
        }
        onExited: function(code) {
            probeProc._exited = true;
            probeProc._exitCode = code;
            if (probeProc._outDone && probeProc._errDone) probeProc._tryFinish(false);
            else probeFlushTimer.restart();
        }
    }

    readonly property bool watchShouldRun: BackendService.ready && BackendService.available && BackendService.repoRoot !== "" && root.installedModules.length > 0

    function _syncWatchWorker() {
        if (watchShouldRun) {
            if (!BackendService.isWorkerRunning("module-watch")) {
                BackendService.startWorker("module-watch", ["--repo", BackendService.repoRoot], function(line) {
                    const raw = String(line || "").trim();
                    if (raw === "") return;
                    try {
                        root.handleHotReloadEvent(JSON.parse(raw));
                    } catch (e) {}
                });
            }
        } else {
            BackendService.stopWorker("module-watch");
        }
    }

    onWatchShouldRunChanged: _syncWatchWorker()
}
