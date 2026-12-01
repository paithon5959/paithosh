pragma Singleton
import QtQuick
import QtQml.Models
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property var catalog: []
    property var installedModules: []
    property bool ready: false
    property bool loading: false
    property string lastError: ""
    property int revision: 0
    property int serviceRevision: 0
    property var hotRevisions: ({})
    property var _services: ({})
    property var _pendingCallbacks: []

    property ListModel serviceModel: ListModel {}

    signal serviceLoaded(string moduleId)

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

    function _syncServiceModel(installedList) {
        const wantById = {};
        const wantOrder = [];
        for (let i = 0; i < installedList.length; ++i) {
            const m = installedList[i];
            if (!m || !m.entryService || m.entryService === "") continue;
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
        lastError = "";
        probeProc.outBuf = "";
        probeProc.errBuf = "";
        probeProc.command = BackendService.cmd("software", ["modules", "--repo", BackendService.repoRoot]);
        probeProc.running = false;
        probeProc.running = true;
    }

    function getModule(id) {
        const target = String(id || "").trim();
        if (target === "") return null;
        for (let i = 0; i < installedModules.length; ++i) {
            if (installedModules[i] && installedModules[i].id === target) return installedModules[i];
        }
        return null;
    }

    function getCatalogModule(id) {
        const target = String(id || "").trim();
        if (target === "") return null;
        for (let i = 0; i < catalog.length; ++i) {
            if (catalog[i] && catalog[i].id === target) return catalog[i];
        }
        return null;
    }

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
        serviceLoaded(target);
    }

    function unregisterServiceInstance(id) {
        const target = String(id || "").trim();
        if (target === "" || !_services[target]) return;
        const next = Object.assign({}, _services);
        delete next[target];
        _services = next;
        serviceRevision += 1;
    }

    function resolveViewUrl(id) {
        const mod = getModule(id);
        if (!mod || !mod.installDir || !mod.entryView) return "";
        return _withRev("file://" + mod.installDir + "/" + mod.entryView, mod.id);
    }

    function resolveServiceUrl(id) {
        const mod = getModule(id);
        if (!mod || !mod.installDir || !mod.entryService) return "";
        return _withRev("file://" + mod.installDir + "/" + mod.entryService, mod.id);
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
        const kind = String(ev.kind || "view");
        if (kind === "service" || kind === "manifest") {
            refresh(function(ok) {
                if (ok) {
                    ModuleApi.setStatus("__hotreload", {
                        icon: "refresh",
                        text: "Reloaded " + displayName,
                        tone: "ok",
                        autoHideMs: 1800
                    });
                }
            });
        } else {
            revision += 1;
            ModuleApi.setStatus("__hotreload", {
                icon: "refresh",
                text: "Reloaded " + displayName,
                tone: "ok",
                autoHideMs: 1800
            });
        }
    }

    function onModuleUninstalled(id, shellState) {
        const target = String(id || "").trim();
        if (target === "") return;
        if (shellState) {
            if (shellState.islandApp === target) shellState.collapseIslandApp();
            if (shellState.detachedApp === target) shellState.closeDetachedApp();
        }
        ModuleApi.cleanupModule(target);
        unregisterServiceInstance(target);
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
        running: false

        stdout: StdioCollector {
            onStreamFinished: probeProc.outBuf = text || ""
        }
        stderr: StdioCollector {
            onStreamFinished: probeProc.errBuf = text || ""
        }
        onExited: function(code) {
            root.loading = false;
            if (code === 0) {
                try {
                    const parsed = JSON.parse((probeProc.outBuf || "").trim() || "[]");
                    if (Array.isArray(parsed)) {
                        root.catalog = parsed;
                        const inst = parsed.filter(function(m) { return Boolean(m && m.installed); });
                        root.installedModules = inst;
                        root._syncServiceModel(inst);
                        root.ready = true;
                        root.revision += 1;
                    }
                } catch (e) {
                    root.lastError = "Failed to parse modules catalog: " + e;
                }
            } else {
                root.lastError = (probeProc.errBuf || "Failed to query modules").trim();
            }

            const cbs = root._pendingCallbacks.slice();
            root._pendingCallbacks = [];
            for (let i = 0; i < cbs.length; ++i) {
                try {
                    cbs[i](code === 0);
                } catch (e) {}
            }
        }
    }

    Process {
        id: watchProc
        running: BackendService.ready && BackendService.available && BackendService.repoRoot !== "" && root.installedModules.length > 0
        command: BackendService.cmd("module-watch", ["--repo", BackendService.repoRoot])
        stdout: SplitParser {
            onRead: function(line) {
                const raw = String(line || "").trim();
                if (raw === "") return;
                try {
                    root.handleHotReloadEvent(JSON.parse(raw));
                } catch (e) {}
            }
        }
    }
}
