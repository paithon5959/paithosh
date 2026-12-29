import QtQuick
import Quickshell
import Quickshell.Io
import "PailabsSchema.js" as Schema

Scope {
    id: root

    required property var api
    required property string moduleId
    required property string moduleDir

    readonly property string cliPath: (moduleDir || "") + "/scripts/pailabs-cli.py"

    // Central & Project state
    property var projects: []
    property var testBuilds: []
    property bool loading: false
    property bool busy: false
    property string centralSection: "projects" // "projects" | "templates" | "builds" | "settings"

    // Pailabs global settings (persisted in appconfig/pailabs/pailabs.json via ModuleApi)
    readonly property var defaultLabsSettings: ({
        defaultViewport: "island",
        defaultExportDir: (Quickshell.env("HOME") || "/tmp") + "/Desktop",
        autoOpenExportDir: true,
        zoomStep: 0.1,
        showExperimentalBanner: true,
        showRoomDisclaimer: true,
        sfxEnabled: true
    })
    property var labsSettings: ({
        defaultViewport: "island",
        defaultExportDir: (Quickshell.env("HOME") || "/tmp") + "/Desktop",
        autoOpenExportDir: true,
        zoomStep: 0.1,
        showExperimentalBanner: true,
        showRoomDisclaimer: true,
        sfxEnabled: true
    })
    property real canvasZoom: 1.0
    property real canvasPanX: 0
    property real canvasPanY: 0

    // Room & Editor state
    property bool roomOpen: false
    property var activeProject: null
    property string activeProjectId: ""
    property string activeProjectDir: ""
    property bool dirty: false
    property int revision: 0
    property int treeRevision: 0
    property int propRevision: 0
    property string selectedPageId: ""
    property string selectedNodeId: ""
    property string previewHoverNodeId: ""
    property string drillScopeId: ""
    property string canvasMode: "design" // "design" | "preview"
    property string viewportPreset: "island" // "island" | "detached" | "compact"

    // Preview simulation state
    property var previewState: ({})
    property int previewStateRev: 0
    property string previewPageId: ""
    property var previewPageHistory: []
    property string previewModalId: ""

    // Undo / Redo & Clipboard
    property var _undoStack: []
    property var _redoStack: []
    property int historyRevision: 0
    property var _clipboardNode: null
    property int clipboardRevision: 0
    readonly property bool canUndo: { void historyRevision; return _undoStack.length > 0; }
    readonly property bool canRedo: { void historyRevision; return _redoStack.length > 0; }
    readonly property bool hasClipboard: { void clipboardRevision; return _clipboardNode !== null; }

    signal nodeContextMenuRequested(string nodeId, real hostX, real hostY)

    // Layer tree collapsed map
    property var collapsedNodes: ({})

    // Build / Debug Drawer
    property bool debugDrawerOpen: false
    property var buildLog: ({
        ok: true,
        summary: "No build run yet",
        files: [],
        warnings: [],
        error: "",
        targetDir: "",
        appId: "",
        timestamp: ""
    })

    // Pointer Drag & Drop Coordinator
    property bool dragging: false
    property string dragKind: "" // "palette" | "tree"
    property string dragNodeId: ""
    property string dragLabel: ""
    property string dragIcon: "layers"
    property var dragPayload: null
    property real dragX: 0
    property real dragY: 0
    property bool dragAltParent: false
    property string dropTargetId: ""
    property string dropPosition: "" // "inside" | "before" | "after" | "top" | "bottom" | "left" | "right"
    property string dropSurface: "" // "canvas" | "tree" | "trash"
    property bool dropValid: true
    property string dropActionText: ""
    property string dropPreviewMode: ""
    property string dropReceiverId: ""
    property string dropReceiverLabel: ""
    property var dropRect: null
    property var dropReceiverRect: null
    property var _dropPlan: null

    property var _canvasDropTargets: ({})
    property var _treeDropTargets: ({})
    property var _trashDropItem: null
    property var _canvasFlick: null
    property var _sidebarDropClip: null
    property var _treeFlick: null
    property var _lastDragRoot: null
    property real _lastDragX: 0
    property real _lastDragY: 0
    property double _lastSnapSfxMs: 0
    property double _lastUiSfxMs: 0
    property string _lastSnapSfxKey: ""
    property var _activeProcs: []

    function playLabsSfx(name, volScale) {
        if (labsSettings && labsSettings.sfxEnabled === false) return;
        if (!moduleDir || !name) return;
        // Skip generic click/toggle SFX now played globally by UI.Button/UI.Toggle
        if (name === "ui-click" || name === "ui-toggle-on" || name === "ui-toggle-off") return;
        const v = Math.max(0.0, Math.min(1.0, 0.72 * (volScale !== undefined ? volScale : 1.0)));
        if (v <= 0.001) return;
        Quickshell.execDetached(["pw-play", "--volume=" + v.toFixed(2), moduleDir + "/sounds/" + name + ".wav"]);
    }

    function _playPlanDropSfx(actionKind) {
        if (actionKind === "wrap-row" || actionKind === "wrap-column" || actionKind === "wrap-setting-row" || actionKind === "wrap-setting-group") {
            playLabsSfx("assemble-wrap", 0.78);
        } else if (actionKind === "insert-inside" || actionKind === "route-split-pane") {
            playLabsSfx("nest-frame", 0.74);
        } else {
            playLabsSfx("drop-component", 0.74);
        }
    }

    function _maybePlaySnapSfx() {
        if (!dropTargetId) {
            _lastSnapSfxKey = "";
            return;
        }
        const key = dropSurface + ":" + dropTargetId + ":" + dropPosition + ":" + (dropValid ? "1" : "0");
        if (key === _lastSnapSfxKey) return;
        _lastSnapSfxKey = key;
        const now = Date.now();
        if (now - _lastSnapSfxMs < 55) return;
        _lastSnapSfxMs = now;
        playLabsSfx("hover-snap", dropValid ? 0.34 : 0.24);
    }

    readonly property var activePage: {
        void treeRevision;
        if (!activeProject || !Array.isArray(activeProject.pages)) return null;
        for (let i = 0; i < activeProject.pages.length; ++i) {
            if (activeProject.pages[i] && activeProject.pages[i].id === selectedPageId) {
                return activeProject.pages[i];
            }
        }
        return activeProject.pages.length > 0 ? activeProject.pages[0] : null;
    }

    readonly property var selectedNode: {
        void treeRevision;
        if (!selectedNodeId) return null;
        const r = rootForNode(selectedNodeId);
        return r ? Schema.findNode(r, selectedNodeId) : null;
    }

    function _defaultSidebarRoot(slot) {
        if (slot === "header") {
            return {
                id: "sidebar_header_root",
                kind: "frame",
                type: "column",
                name: "Sidebar Header",
                layout: { fillWidth: true, fillHeight: false, padding: 0 },
                props: { spacing: 6 },
                children: []
            };
        }
        if (slot === "body") {
            return {
                id: "sidebar_body_root",
                kind: "frame",
                type: "column",
                name: "Sidebar Body",
                layout: { fillWidth: true, fillHeight: true, padding: 0 },
                props: { spacing: 6 },
                children: []
            };
        }
        return {
            id: "sidebar_footer_root",
            kind: "frame",
            type: "column",
            name: "Sidebar Footer",
            layout: { fillWidth: true, fillHeight: false, padding: 0 },
            props: { spacing: 6 },
            children: []
        };
    }

    function ensureSidebarRoots(proj) {
        if (!proj || typeof proj !== "object") return;
        if (!proj.layout || typeof proj.layout !== "object") proj.layout = {};
        const defs = [
            ["sidebarHeaderRoot", "header"],
            ["sidebarBodyRoot", "body"],
            ["sidebarFooterRoot", "footer"]
        ];
        for (let i = 0; i < defs.length; ++i) {
            const key = defs[i][0];
            const slot = defs[i][1];
            if (!proj.layout[key] || typeof proj.layout[key] !== "object") {
                proj.layout[key] = _defaultSidebarRoot(slot);
            } else {
                if (!proj.layout[key].kind) proj.layout[key].kind = "frame";
                if (!proj.layout[key].type) proj.layout[key].type = "column";
                if (!Array.isArray(proj.layout[key].children)) proj.layout[key].children = [];
            }
        }
    }

    readonly property var sidebarHeaderRoot: {
        void treeRevision;
        if (!activeProject || !activeProject.layout || !activeProject.layout.sharedSidebar) return null;
        return activeProject.layout.sidebarHeaderRoot || null;
    }

    readonly property var sidebarBodyRoot: {
        void treeRevision;
        if (!activeProject || !activeProject.layout || !activeProject.layout.sharedSidebar || !activeProject.layout.sidebarCustomBody) return null;
        return activeProject.layout.sidebarBodyRoot || null;
    }

    readonly property var sidebarFooterRoot: {
        void treeRevision;
        if (!activeProject || !activeProject.layout || !activeProject.layout.sharedSidebar) return null;
        return activeProject.layout.sidebarFooterRoot || null;
    }

    function allActiveRoots(proj) {
        const p = proj || activeProject;
        if (!p) return [];
        const out = [];
        const pg = Array.isArray(p.pages)
            ? (p.pages.find(function(it) { return it && it.id === root.selectedPageId; }) || p.pages[0])
            : null;
        if (pg && pg.root) out.push(pg.root);
        if (p.layout && p.layout.sharedSidebar) {
            if (p.layout.sidebarHeaderRoot) out.push(p.layout.sidebarHeaderRoot);
            if (p.layout.sidebarCustomBody && p.layout.sidebarBodyRoot) out.push(p.layout.sidebarBodyRoot);
            if (p.layout.sidebarFooterRoot) out.push(p.layout.sidebarFooterRoot);
        }
        return out;
    }

    function rootForNode(nodeId, proj) {
        const p = proj || activeProject;
        const roots = allActiveRoots(p);
        if (nodeId) {
            for (let i = 0; i < roots.length; ++i) {
                if (Schema.findNode(roots[i], nodeId)) return roots[i];
            }
        }
        return roots.length > 0 ? roots[0] : null;
    }

    function isRootNodeId(nodeId) {
        if (!nodeId) return false;
        const roots = allActiveRoots();
        for (let i = 0; i < roots.length; ++i) {
            if (roots[i] && roots[i].id === nodeId) return true;
        }
        return false;
    }

    function isSidebarNode(nodeId, proj) {
        const p = proj || activeProject;
        if (!nodeId || !p || !p.layout || !p.layout.sharedSidebar) return false;
        const sRoots = [p.layout.sidebarHeaderRoot, p.layout.sidebarBodyRoot, p.layout.sidebarFooterRoot];
        for (let i = 0; i < sRoots.length; ++i) {
            if (sRoots[i] && Schema.findNode(sRoots[i], nodeId)) return true;
        }
        return false;
    }

    function registerSidebarDropClip(item) {
        _sidebarDropClip = item || null;
    }

    Component.onCompleted: {
        refreshProjects();
        loadLabsSettings();
        if (api && typeof api.on === "function") {
            api.on("module:" + moduleId + ":open", moduleId, function(params) {
                let obj = params;
                if (typeof params === "string" && params.trim() !== "") {
                    try { obj = JSON.parse(params); } catch (e) { obj = null; }
                }
                if (!obj || typeof obj !== "object") return;
                if (obj.section) root.centralSection = String(obj.section);
                if (obj.openDemoRoom) root.openDemoRoom();
                if (obj.closeRoom) root.closeRoom();
            });
        }
    }

    Component.onDestruction: {
        roomOpen = false;
        const procs = _activeProcs.slice();
        _activeProcs = [];
        for (let i = 0; i < procs.length; ++i) {
            const p = procs[i];
            if (p) {
                try { p.running = false; p.destroy(); } catch (e) {}
            }
        }
        if (api && typeof api.cleanupModule === "function") {
            api.cleanupModule(moduleId);
        }
    }

    function _removeProc(proc) {
        _activeProcs = _activeProcs.filter(function(item) { return item !== proc; });
    }

    function loadLabsSettings() {
        if (!api || typeof api.readConfig !== "function") return;
        api.readConfig(moduleId, defaultLabsSettings, function(cfg) {
            const merged = Object.assign({}, defaultLabsSettings, cfg || {});
            root.labsSettings = merged;
            if (merged.defaultViewport === "island" || merged.defaultViewport === "detached" || merged.defaultViewport === "compact") {
                root.viewportPreset = merged.defaultViewport;
            }
        });
    }

    function updateLabsSetting(key, value) {
        const next = Object.assign({}, defaultLabsSettings, labsSettings || {});
        next[key] = value;
        labsSettings = next;
        if (key === "defaultViewport" && (value === "island" || value === "detached" || value === "compact")) {
            viewportPreset = value;
        }
        if (api && typeof api.writeConfig === "function") {
            api.writeConfig(moduleId, next);
        }
    }

    function resetLabsSettings() {
        const next = Object.assign({}, defaultLabsSettings);
        labsSettings = next;
        viewportPreset = next.defaultViewport;
        if (api && typeof api.writeConfig === "function") {
            api.writeConfig(moduleId, next);
        }
        if (api && typeof api.notifyStatus === "function") {
            api.notifyStatus("Pailabs settings reset to defaults");
        }
        playLabsSfx("ui-click", 0.55);
    }

    function setCanvasZoom(val) {
        const clamped = Math.max(0.4, Math.min(2.5, Number(val) || 1.0));
        canvasZoom = Math.round(clamped * 100) / 100;
    }

    function zoomIn() {
        const step = Number((labsSettings && labsSettings.zoomStep) || 0.1);
        setCanvasZoom(canvasZoom + step);
        playLabsSfx("ui-click", 0.36);
    }

    function zoomOut() {
        const step = Number((labsSettings && labsSettings.zoomStep) || 0.1);
        setCanvasZoom(canvasZoom - step);
        playLabsSfx("ui-click", 0.36);
    }

    function resetZoom() {
        canvasZoom = 1.0;
        canvasPanX = 0;
        canvasPanY = 0;
        playLabsSfx("ui-click", 0.48);
    }

    function runCli(args, stdinPayload, callback) {
        if (!cliPath) {
            if (typeof callback === "function") callback({ ok: false, error: "CLI path unavailable" });
            return;
        }
        const hasStdin = stdinPayload !== undefined && stdinPayload !== null;
        const proc = Qt.createQmlObject(
            'import QtQuick; import Quickshell.Io; Process { id: p; ' +
            'property bool _exited: false; property int _code: -1; ' +
            'property bool _outDone: false; property bool _errDone: false; ' +
            'property string _outText: ""; property string _errText: ""; ' +
            'stdinEnabled: ' + (hasStdin ? 'true' : 'false') + '; ' +
            'stdout: StdioCollector { onStreamFinished: { p._outText = text; p._outDone = true; } } ' +
            'stderr: StdioCollector { onStreamFinished: { p._errText = text; p._errDone = true; } } ' +
            '}',
            root,
            "PailabsCliProc"
        );
        if (!proc) {
            if (typeof callback === "function") callback({ ok: false, error: "Failed to spawn CLI process" });
            return;
        }
        proc.command = ["python3", cliPath].concat(args || []);
        _activeProcs = _activeProcs.concat([proc]);

        let finished = false;
        const flushTimer = Qt.createQmlObject('import QtQuick; Timer { interval: 180; repeat: false }', proc, "PailabsCliFlush");

        function finish(force) {
            if (finished || !proc._exited) return;
            if (!force && (!proc._outDone || !proc._errDone)) return;
            finished = true;
            if (flushTimer) flushTimer.stop();
            root._removeProc(proc);

            let res = { ok: false, error: "Empty CLI output" };
            const rawOut = String(proc._outText || "").trim();
            const rawErr = String(proc._errText || "").trim();
            if (rawOut !== "") {
                try {
                    res = JSON.parse(rawOut);
                } catch (e) {
                    res = { ok: proc._code === 0, error: rawErr || rawOut || "Invalid JSON from CLI" };
                }
            } else if (rawErr !== "") {
                res = { ok: false, error: rawErr };
            }
            if (typeof callback === "function") {
                try { callback(res); } catch (e) { console.warn("[Pailabs] callback error:", e); }
            }
            try { proc.destroy(); } catch (e) {}
        }

        proc.stdout.streamFinished.connect(function() { finish(false); });
        proc.stderr.streamFinished.connect(function() { finish(false); });
        if (flushTimer) flushTimer.triggered.connect(function() { finish(true); });
        proc.exited.connect(function(code) {
            proc._exited = true;
            proc._code = code;
            if (proc._outDone && proc._errDone) finish(false);
            else if (flushTimer) flushTimer.restart();
            else finish(true);
        });
        proc.running = true;
        if (hasStdin) {
            proc.write(String(stdinPayload));
            proc.stdinEnabled = false;
        }
    }

    function refreshProjects(cb) {
        loading = true;
        runCli(["list"], null, function(res) {
            root.loading = false;
            if (res && res.ok) {
                root.projects = Array.isArray(res.projects) ? res.projects : [];
                root.testBuilds = Array.isArray(res.testBuilds) ? res.testBuilds : [];
                root.revision += 1;
            }
            if (typeof cb === "function") cb(Boolean(res && res.ok), res);
        });
    }

    function createProject(id, name, template, icon, backendDir, openRoomAfter, cb) {
        const cleanId = Schema.slugifyId(id || name);
        if (!cleanId) {
            if (typeof cb === "function") cb(false, { error: "Invalid project ID" });
            return;
        }
        busy = true;
        const args = [
            "create",
            "--id", cleanId,
            "--name", String(name || cleanId).trim(),
            "--template", String(template || "blank"),
            "--icon", String(icon || "layers"),
            "--backend-dir", String(backendDir || "").trim()
        ];
        runCli(args, null, function(res) {
            root.busy = false;
            if (res && res.ok) {
                root.refreshProjects();
                root.playLabsSfx("page-create", 0.76);
                if (openRoomAfter) {
                    root._activateLoadedProject(res.project, res.projectDir);
                    root.roomOpen = true;
                }
            } else if (api && res && res.error) {
                api.notifyStatus(res.error);
                root.playLabsSfx("drop-invalid", 0.68);
            }
            if (typeof cb === "function") cb(Boolean(res && res.ok), res);
        });
    }

    function _activateLoadedProject(proj, dir) {
        const cloned = Schema.cloneDeep(proj);
        ensureSidebarRoots(cloned);
        activeProject = cloned;
        activeProjectId = (proj && proj.meta && proj.meta.id) ? String(proj.meta.id) : "";
        activeProjectDir = String(dir || "");
        dirty = false;
        _undoStack = [];
        _redoStack = [];
        historyRevision += 1;
        collapsedNodes = ({});
        canvasMode = "design";
        const pages = (activeProject && Array.isArray(activeProject.pages)) ? activeProject.pages : [];
        if (pages.length > 0) {
            selectedPageId = pages[0].id;
            selectedNodeId = pages[0].root ? pages[0].root.id : "";
            drillScopeId = "";
        } else {
            selectedPageId = "";
            selectedNodeId = "";
            drillScopeId = "";
        }
        resetPreviewState();
        treeRevision += 1;
    }

    function openProjectInRoom(id, cb) {
        const target = String(id || "").trim();
        if (!target) return;
        busy = true;
        runCli(["load", "--id", target], null, function(res) {
            root.busy = false;
            if (res && res.ok && res.project) {
                root._activateLoadedProject(res.project, res.projectDir);
                root.roomOpen = true;
            } else if (api && res && res.error) {
                api.notifyStatus(res.error);
            }
            if (typeof cb === "function") cb(Boolean(res && res.ok), res);
        });
    }

    function openDemoRoom() {
        openProjectInRoom("demo-studio", function(ok) {
            if (!ok) {
                createProject("demo-studio", "Demo Studio", "cli-tool", "terminal", "", true, null);
            }
        });
    }

    function closeRoom() {
        const wasOpen = roomOpen;
        cancelDrag();
        roomOpen = false;
        refreshProjects();
        if (wasOpen && api) api.openModule("pailabs");
    }

    function saveProject(cb) {
        if (!activeProject || !activeProjectId) {
            if (typeof cb === "function") cb(false, { error: "No active project" });
            return;
        }
        busy = true;
        const payload = JSON.stringify(activeProject, null, 2);
        runCli(["save", "--id", activeProjectId], payload, function(res) {
            root.busy = false;
            if (res && res.ok) {
                root.dirty = false;
                if (api) api.notifyStatus("Saved " + (root.activeProject.meta.name || root.activeProjectId));
                root.playLabsSfx("save-ok", 0.76);
                root.refreshProjects();
            } else if (api && res && res.error) {
                api.notifyStatus(res.error);
                root.playLabsSfx("drop-invalid", 0.70);
            }
            if (typeof cb === "function") cb(Boolean(res && res.ok), res);
        });
    }

    function duplicateProject(srcId, newId, newName, cb) {
        busy = true;
        runCli(["duplicate", "--id", srcId, "--new-id", newId, "--new-name", newName], null, function(res) {
            root.busy = false;
            if (res && res.ok) {
                if (api) api.notifyStatus("Duplicated project");
                root.refreshProjects();
            } else if (api && res && res.error) {
                api.notifyStatus(res.error);
            }
            if (typeof cb === "function") cb(Boolean(res && res.ok), res);
        });
    }

    function deleteProject(id, cb) {
        busy = true;
        runCli(["delete", "--id", id], null, function(res) {
            root.busy = false;
            if (res && res.ok) {
                if (root.activeProjectId === id) {
                    root.roomOpen = false;
                    root.activeProject = null;
                    root.activeProjectId = "";
                }
                if (api) api.notifyStatus("Deleted " + id);
                root.playLabsSfx("page-delete", 0.76);
                root.refreshProjects();
            } else if (api && res && res.error) {
                api.notifyStatus(res.error);
                root.playLabsSfx("drop-invalid", 0.68);
            }
            if (typeof cb === "function") cb(Boolean(res && res.ok), res);
        });
    }

    function _pushUndoSnapshot() {
        if (!activeProject) return;
        const snap = JSON.stringify(activeProject);
        const next = _undoStack.slice();
        next.push(snap);
        if (next.length > 40) next.shift();
        _undoStack = next;
        _redoStack = [];
        historyRevision += 1;
    }

    function mutateActiveProject(mutatorFn, recordUndo) {
        if (!activeProject || typeof mutatorFn !== "function") return;
        if (recordUndo !== false) _pushUndoSnapshot();
        const copy = Schema.cloneDeep(activeProject);
        mutatorFn(copy);
        activeProject = copy;
        dirty = true;
        treeRevision += 1;
    }

    function getNode(nodeId) {
        void propRevision;
        void treeRevision;
        if (!nodeId) return null;
        const r = rootForNode(nodeId);
        return r ? Schema.findNode(r, nodeId) : null;
    }

    function updateNodeField(nodeId, section, key, value) {
        if (!activeProject || !nodeId) return;
        const r = rootForNode(nodeId);
        const n = r ? Schema.findNode(r, nodeId) : null;
        if (!n) return;
        if (section === "name") {
            n.name = value;
        } else if (section === "layout") {
            const nextLayout = Object.assign({}, n.layout || {});
            nextLayout[key] = value;
            n.layout = nextLayout;
        } else if (section === "prop") {
            const nextProps = Object.assign({}, n.props || {});
            nextProps[key] = value;
            n.props = nextProps;
        } else if (section === "action" && key) {
            const nextEvents = Object.assign({}, n.events || {});
            const arr = Array.isArray(nextEvents[key.evName]) ? nextEvents[key.evName].slice() : [];
            if (arr[key.idx]) {
                arr[key.idx] = Object.assign({}, arr[key.idx]);
                arr[key.idx][key.field] = value;
                nextEvents[key.evName] = arr;
                n.events = nextEvents;
            }
        }
        dirty = true;
        propRevision += 1;
    }

    function undo() {
        if (_undoStack.length === 0 || !activeProject) return;
        const undoCopy = _undoStack.slice();
        const prev = undoCopy.pop();
        const redoCopy = _redoStack.slice();
        redoCopy.push(JSON.stringify(activeProject));
        _undoStack = undoCopy;
        _redoStack = redoCopy;
        activeProject = JSON.parse(prev);
        dirty = true;
        historyRevision += 1;
        treeRevision += 1;
        if (api) api.notifyStatus("Undo");
        playLabsSfx("undo", 0.68);
    }

    function redo() {
        if (_redoStack.length === 0 || !activeProject) return;
        const redoCopy = _redoStack.slice();
        const nextSnap = redoCopy.pop();
        const undoCopy = _undoStack.slice();
        undoCopy.push(JSON.stringify(activeProject));
        _undoStack = undoCopy;
        _redoStack = redoCopy;
        activeProject = JSON.parse(nextSnap);
        dirty = true;
        historyRevision += 1;
        treeRevision += 1;
        if (api) api.notifyStatus("Redo");
        playLabsSfx("redo", 0.68);
    }

    function selectPage(pageId, silent) {
        const nextId = String(pageId || "");
        const changed = (nextId !== "" && nextId !== selectedPageId);
        selectedPageId = nextId;
        const pg = activePage;
        selectedNodeId = (pg && pg.root) ? pg.root.id : "";
        drillScopeId = "";
        previewPageId = selectedPageId;
        previewModalId = "";
        treeRevision += 1;
        if (changed && !silent) playLabsSfx("page-switch", 0.56);
    }

    function updatePageField(pageId, key, value) {
        if (!activeProject || !Array.isArray(activeProject.pages) || !key) return;
        const pid = String(pageId || selectedPageId || "");
        const pg = activeProject.pages.find(function(p) { return p && p.id === pid; });
        if (!pg) return;
        pg[key] = value;
        dirty = true;
        propRevision += 1;
        if (key === "kind" || key === "title" || key === "icon") {
            treeRevision += 1;
        }
    }

    function deletePage(pageId) {
        if (!activeProject || !Array.isArray(activeProject.pages)) return false;
        const pid = String(pageId || selectedPageId || "");
        if (activeProject.pages.length <= 1) {
            if (api) api.notifyStatus("Cannot delete the last page");
            playLabsSfx("drop-invalid", 0.65);
            return false;
        }
        const idx = activeProject.pages.findIndex(function(p) { return p && p.id === pid; });
        if (idx === -1) return false;
        const deletedTitle = String(activeProject.pages[idx].title || pid);
        mutateActiveProject(function(p) {
            p.pages = (p.pages || []).filter(function(it) { return it && it.id !== pid; });
        }, true);
        const remaining = (activeProject && Array.isArray(activeProject.pages)) ? activeProject.pages : [];
        if (remaining.length > 0) {
            const nextIdx = Math.min(idx, remaining.length - 1);
            const nextPg = remaining[nextIdx];
            if (selectedPageId === pid) {
                selectedPageId = nextPg.id;
                selectedNodeId = (nextPg.root && nextPg.root.id) ? nextPg.root.id : "";
                drillScopeId = "";
            }
            if (previewPageId === pid) {
                const firstScreen = remaining.find(function(it) { return (it.kind || "screen") === "screen"; });
                previewPageId = firstScreen ? firstScreen.id : nextPg.id;
            }
        }
        if (previewModalId === pid) previewModalId = "";
        treeRevision += 1;
        if (api) api.notifyStatus("Deleted page: " + deletedTitle);
        playLabsSfx("page-delete", 0.78);
        return true;
    }

    function selectNode(nodeId) {
        const nid = String(nodeId || "");
        selectedNodeId = nid;
        // Keep drillScopeId synced to the parent if the user selects outside the current scope
        if (drillScopeId && activePage && activePage.root) {
            if (nid === drillScopeId || !Schema.isDescendant(activePage.root, drillScopeId, nid)) {
                const parentInfo = Schema.findParent(activePage.root, nid);
                drillScopeId = parentInfo ? parentInfo.parent.id : "";
            }
        }
        treeRevision += 1;
    }

    function isNodeInOpenScope(nodeId) {
        void treeRevision;
        if (!drillScopeId || !nodeId || !activePage || !activePage.root) return false;
        if (nodeId === drillScopeId) return true;
        return Schema.isDescendant(activePage.root, nodeId, drillScopeId);
    }

    function drillIntoFrame(frameId, fromItem, lx, ly) {
        if (!activePage || !activePage.root || !frameId) return false;
        const frame = Schema.findNode(activePage.root, frameId);
        if (!frame || !Schema.isFrameNode(frame)) return false;
        const kids = (frame.children || []).filter(function(c) { return c && !c.hidden; });
        if (kids.length === 0) return false;

        // Expand frame in Layer Tree so drilled child is visible
        if (collapsedNodes[frameId]) {
            const next = Object.assign({}, collapsedNodes);
            next[frameId] = false;
            collapsedNodes = next;
        }

        // Hit-test direct children at double-click coordinates
        let chosen = kids[0];
        if (fromItem && typeof lx === "number" && typeof ly === "number") {
            let bestArea = 1e12;
            for (let i = 0; i < kids.length; ++i) {
                const cid = kids[i].id;
                const entry = _canvasDropTargets[cid];
                if (!entry || !entry.item || !entry.item.visible) continue;
                try {
                    const pt = entry.item.mapToItem(fromItem, 0, 0);
                    const w = entry.item.width;
                    const h = entry.item.height;
                    if (w > 0 && h > 0 && lx >= pt.x && lx <= pt.x + w && ly >= pt.y && ly <= pt.y + h) {
                        const area = w * h;
                        if (area < bestArea) {
                            bestArea = area;
                            chosen = kids[i];
                        }
                    }
                } catch (e) {}
            }
        }

        drillScopeId = frameId;
        selectedNodeId = chosen.id;
        treeRevision += 1;
        playLabsSfx("ui-toggle-on", 0.50);
        return true;
    }

    function exitDrillScope() {
        if (!drillScopeId || !activePage || !activePage.root) return false;
        const prevScope = drillScopeId;
        const parentInfo = Schema.findParent(activePage.root, prevScope);
        selectedNodeId = prevScope;
        drillScopeId = parentInfo ? parentInfo.parent.id : "";
        treeRevision += 1;
        playLabsSfx("ui-toggle-off", 0.50);
        return true;
    }

    function toggleNodeCollapsed(nodeId) {
        const next = Object.assign({}, collapsedNodes);
        next[nodeId] = !next[nodeId];
        collapsedNodes = next;
        treeRevision += 1;
        playLabsSfx(next[nodeId] ? "ui-toggle-off" : "ui-toggle-on", 0.42);
    }

    function insertFromPalette(kind, typeOrPreset, customMeta, targetId, position) {
        if (!activePage || !activePage.root) return;
        let newNode = null;
        if (kind === "preset") {
            newNode = Schema.createPreset(typeOrPreset);
        } else if (kind === "custom" && customMeta) {
            const pDefaults = { componentName: customMeta.name };
            const plist = customMeta.props || [];
            for (let i = 0; i < plist.length; ++i) {
                pDefaults[plist[i].name] = plist[i].defaultValue;
            }
            newNode = Schema.createNode(customMeta.name, {
                kind: "custom",
                name: customMeta.name,
                props: pDefaults
            });
        } else {
            newNode = Schema.createNode(typeOrPreset);
        }
        const preferredTarget = targetId || selectedNodeId || activePage.root.id;
        let resolvedId = newNode.id;
        let appliedAction = "insert-inside";
        mutateActiveProject(function(proj) {
            ensureSidebarRoots(proj);
            const targetRoot = rootForNode(preferredTarget, proj);
            if (!targetRoot) return;
            const targetNode = Schema.findNode(targetRoot, preferredTarget);
            const side = position || ((targetNode && Schema.isFrameNode(targetNode)) ? "inside" : "bottom");
            const dragInfo = { kind: "palette", type: newNode.type, surface: "tree", relX: 0.5 };
            const plan = Schema.planDrop(targetRoot, dragInfo, preferredTarget, side);
            if (plan && plan.valid) {
                appliedAction = plan.actionKind || "insert-sibling";
                const applied = Schema.applyPlannedDrop(targetRoot, dragInfo, plan, newNode);
                if (applied) resolvedId = applied;
            } else {
                Schema.insertNode(targetRoot, preferredTarget, "inside", newNode);
                Schema.cleanupAutoWrappers(targetRoot);
            }
        }, true);
        selectedNodeId = resolvedId;
        treeRevision += 1;
        _playPlanDropSfx(appliedAction);
    }

    function deleteSelectedNode(nodeId) {
        const tid = nodeId || selectedNodeId;
        if (!tid || isRootNodeId(tid)) return;
        let nextSel = activePage && activePage.root ? activePage.root.id : "";
        mutateActiveProject(function(proj) {
            const targetRoot = rootForNode(tid, proj);
            if (!targetRoot) return;
            nextSel = targetRoot.id;
            const info = Schema.findParent(targetRoot, tid);
            if (info) nextSel = info.parent.id;
            Schema.removeNode(targetRoot, tid);
            Schema.cleanupAutoWrappers(targetRoot);
            if (!Schema.findNode(targetRoot, nextSel)) nextSel = targetRoot.id;
        }, true);
        selectedNodeId = nextSel;
        treeRevision += 1;
        playLabsSfx("drop-trash", 0.72);
    }

    function wrapSelectedNode(wrapperType, nodeId) {
        const tid = nodeId || selectedNodeId;
        if (!tid || isRootNodeId(tid)) return;
        let wrapId = tid;
        mutateActiveProject(function(proj) {
            const targetRoot = rootForNode(tid, proj);
            if (!targetRoot) return;
            const created = Schema.wrapNode(targetRoot, tid, wrapperType);
            if (created) wrapId = created;
        }, true);
        selectedNodeId = wrapId;
        treeRevision += 1;
        playLabsSfx("assemble-wrap", 0.78);
    }

    function unwrapSelectedFrame(nodeId) {
        const tid = nodeId || selectedNodeId;
        if (!tid || isRootNodeId(tid)) return;
        let nextSel = activePage && activePage.root ? activePage.root.id : "";
        mutateActiveProject(function(proj) {
            const targetRoot = rootForNode(tid, proj);
            if (!targetRoot) return;
            nextSel = targetRoot.id;
            const info = Schema.findParent(targetRoot, tid);
            if (info) nextSel = info.parent.id;
            Schema.unwrapFrame(targetRoot, tid);
            if (!Schema.findNode(targetRoot, nextSel)) nextSel = targetRoot.id;
        }, true);
        selectedNodeId = nextSel;
        treeRevision += 1;
        playLabsSfx("unwrap-frame", 0.72);
    }

    function duplicateSelectedNode(nodeId) {
        const tid = nodeId || selectedNodeId;
        if (!tid || isRootNodeId(tid)) return;
        let dupId = tid;
        mutateActiveProject(function(proj) {
            const targetRoot = rootForNode(tid, proj);
            if (!targetRoot) return;
            const dup = Schema.duplicateNode(targetRoot, tid);
            if (dup) dupId = dup.id;
        }, true);
        selectedNodeId = dupId;
        treeRevision += 1;
        playLabsSfx("copy-dup", 0.66);
    }

    function moveSelectedSibling(delta) {
        if (!selectedNodeId || isRootNodeId(selectedNodeId)) return;
        mutateActiveProject(function(proj) {
            const targetRoot = rootForNode(root.selectedNodeId, proj);
            if (!targetRoot) return;
            Schema.moveSibling(targetRoot, root.selectedNodeId, delta);
        }, true);
        playLabsSfx("hover-snap", 0.55);
    }

    function _regenNodeIds(node) {
        if (!node || typeof node !== "object") return node;
        const copy = Schema.cloneDeep(node);
        function walk(n) {
            if (!n || typeof n !== "object") return;
            n.id = Schema.genId(n.kind === "custom" ? "cst" : (n.kind === "frame" ? "frm" : "cmp"));
            if (Array.isArray(n.children)) {
                for (let i = 0; i < n.children.length; ++i) walk(n.children[i]);
            }
        }
        walk(copy);
        return copy;
    }

    function copyNode(nodeId) {
        const tid = nodeId || selectedNodeId;
        if (!tid) return false;
        const r = rootForNode(tid);
        const n = r ? Schema.findNode(r, tid) : null;
        if (!n) return false;
        _clipboardNode = Schema.cloneDeep(n);
        clipboardRevision += 1;
        if (api) api.notifyStatus("Copied " + (n.name || n.type));
        playLabsSfx("copy-dup", 0.56);
        return true;
    }

    function cutNode(nodeId) {
        const tid = nodeId || selectedNodeId;
        if (!tid || isRootNodeId(tid)) return false;
        if (!copyNode(tid)) return false;
        deleteSelectedNode(tid);
        if (api) api.notifyStatus("Cut node");
        return true;
    }

    function pasteNode(targetId) {
        if (!_clipboardNode || !activePage || !activePage.root) return false;
        const cloned = _regenNodeIds(_clipboardNode);
        const preferred = targetId || selectedNodeId || activePage.root.id;
        const curRoot = rootForNode(preferred);
        const targetNode = curRoot ? Schema.findNode(curRoot, preferred) : null;
        const pos = (targetNode && Schema.isFrameNode(targetNode)) ? "inside" : "after";
        mutateActiveProject(function(proj) {
            ensureSidebarRoots(proj);
            const targetRoot = rootForNode(preferred, proj);
            if (!targetRoot) return;
            Schema.insertNode(targetRoot, preferred, pos, cloned);
        }, true);
        selectedNodeId = cloned.id;
        treeRevision += 1;
        if (api) api.notifyStatus("Pasted " + (cloned.name || cloned.type));
        playLabsSfx("drop-component", 0.70);
        return true;
    }

    function toggleNodeHidden(nodeId) {
        const tid = nodeId || selectedNodeId;
        if (!tid || isRootNodeId(tid)) return;
        let nowHidden = false;
        mutateActiveProject(function(proj) {
            const targetRoot = rootForNode(tid, proj);
            const n = targetRoot ? Schema.findNode(targetRoot, tid) : null;
            if (n) {
                n.hidden = !n.hidden;
                nowHidden = Boolean(n.hidden);
            }
        }, true);
        playLabsSfx(nowHidden ? "ui-toggle-off" : "ui-toggle-on", 0.52);
    }

    function requestNodeContextMenu(nodeId, hostX, hostY) {
        if (!nodeId) return;
        selectNode(nodeId);
        nodeContextMenuRequested(String(nodeId), Number(hostX || 0), Number(hostY || 0));
    }

    // Preview simulation helpers
    function resetPreviewState() {
        const next = {};
        const items = (activeProject && Array.isArray(activeProject.state)) ? activeProject.state : [];
        for (let i = 0; i < items.length; ++i) {
            const it = items[i];
            if (it && it.key) next[it.key] = it.defaultValue;
        }
        previewState = next;
        previewStateRev += 1;
        previewPageHistory = [];
        previewModalId = "";
        const pages = (activeProject && Array.isArray(activeProject.pages)) ? activeProject.pages : [];
        const firstScreen = pages.find(function(p) { return (p.kind || "screen") === "screen"; });
        previewPageId = firstScreen ? firstScreen.id : (pages.length > 0 ? pages[0].id : "");
    }

    function getPreviewState(key, fallback) {
        void previewStateRev;
        return previewState[key] !== undefined ? previewState[key] : fallback;
    }

    function setPreviewState(key, val) {
        if (!key) return;
        const next = Object.assign({}, previewState);
        next[key] = val;
        previewState = next;
        previewStateRev += 1;
    }

    function previewExecuteActions(actions, eventVal) {
        if (!Array.isArray(actions)) return;
        for (let i = 0; i < actions.length; ++i) {
            const a = actions[i];
            if (!a || !a.type) continue;
            if (a.type === "navigate" && a.pageId) {
                previewPageHistory = previewPageHistory.concat([previewPageId]);
                previewPageId = a.pageId;
            } else if (a.type === "go_back" && previewPageHistory.length > 0) {
                const copy = previewPageHistory.slice();
                previewPageId = copy.pop();
                previewPageHistory = copy;
            } else if (a.type === "open_modal" && a.pageId) {
                previewModalId = a.pageId;
            } else if (a.type === "close_modal") {
                previewModalId = "";
            } else if (a.type === "set_state" && a.key) {
                setPreviewState(a.key, a.value === "{{value}}" ? eventVal : a.value);
            } else if (a.type === "run_cli") {
                if (api) api.notifyStatus("Preview: CLI runs in live build (" + (a.command || "cmd") + ")");
            } else if (a.type === "api_sound" && api) {
                api.playSound(a.sound || "pop");
            } else if (a.type === "api_status" && api) {
                api.notifyStatus("Preview: " + (a.text || "status"));
            }
        }
    }

    // Build / Export / Test Builds
    function buildAndRun(cb) {
        if (!activeProject || !activeProjectId) return;
        const proceed = function() {
            root.busy = true;
            root.debugDrawerOpen = true;
            root.runCli(["build", "--id", root.activeProjectId, "--target", "runtime"], null, function(res) {
                root.busy = false;
                const ts = new Date().toLocaleTimeString();
                if (res && res.ok) {
                    root.buildLog = {
                        ok: true,
                        summary: "Built " + res.appId + " (" + (res.files ? res.files.length : 0) + " files)" +
                            (res.backendCopied ? " • backend copied (" + res.backendFileCount + ")" : ""),
                        files: res.files || [],
                        warnings: res.warnings || [],
                        error: "",
                        targetDir: res.targetDir || "",
                        appId: res.appId || "",
                        timestamp: ts
                    };
                    root.refreshProjects();
                    root.playLabsSfx("save-ok", 0.80);
                    if (api && typeof api.reloadModule === "function") {
                        api.reloadModule(res.appId, true, function(reloaded) {
                            if (reloaded) api.notifyStatus("Running " + res.appId);
                        });
                    } else if (api) {
                        api.notifyStatus("Built to " + res.targetDir);
                    }
                } else {
                    root.buildLog = {
                        ok: false,
                        summary: "Build failed",
                        files: [],
                        warnings: [],
                        error: (res && res.error) ? String(res.error) : "Unknown error",
                        targetDir: "",
                        appId: root.activeProjectId,
                        timestamp: ts
                    };
                    if (api) api.notifyStatus("Build failed");
                    root.playLabsSfx("drop-invalid", 0.75);
                }
                if (typeof cb === "function") cb(Boolean(res && res.ok), res);
            });
        };
        if (dirty) {
            saveProject(function(ok) { if (ok) proceed(); });
        } else {
            proceed();
        }
    }

    function exportProject(destDir, cb) {
        if (!activeProject || !activeProjectId) return;
        const proceed = function() {
            root.busy = true;
            root.debugDrawerOpen = true;
            root.runCli(["build", "--id", root.activeProjectId, "--target", "export", "--dest", destDir], null, function(res) {
                root.busy = false;
                const ts = new Date().toLocaleTimeString();
                if (res && res.ok) {
                    root.buildLog = {
                        ok: true,
                        summary: "Exported " + res.appId + " to " + res.targetDir,
                        files: res.files || [],
                        warnings: res.warnings || [],
                        error: "",
                        targetDir: res.targetDir || "",
                        appId: res.appId || "",
                        timestamp: ts
                    };
                    if (api) api.notifyStatus("Exported to " + res.targetDir);
                    root.playLabsSfx("save-ok", 0.80);
                } else {
                    root.buildLog = {
                        ok: false,
                        summary: "Export failed",
                        files: [],
                        warnings: [],
                        error: (res && res.error) ? String(res.error) : "Unknown error",
                        targetDir: "",
                        appId: root.activeProjectId,
                        timestamp: ts
                    };
                    if (api && res && res.error) api.notifyStatus(res.error);
                    root.playLabsSfx("drop-invalid", 0.75);
                }
                if (typeof cb === "function") cb(Boolean(res && res.ok), res);
            });
        };
        if (dirty) saveProject(function(ok) { if (ok) proceed(); });
        else proceed();
    }

    function pickFolder(title, startDir, cb) {
        const args = ["pick-folder", "--title", String(title || "Select Folder")];
        if (startDir) {
            args.push("--start");
            args.push(String(startDir));
        }
        runCli(args, null, function(res) {
            if (typeof cb === "function") cb(res || { ok: false, error: "Picker failed" });
        });
    }

    function pickFile(title, startDir, fileFilter, cb) {
        const args = ["pick-file", "--title", String(title || "Select File")];
        if (startDir) {
            args.push("--start");
            args.push(String(startDir));
        }
        if (fileFilter) {
            args.push("--filter");
            args.push(String(fileFilter));
        }
        runCli(args, null, function(res) {
            if (typeof cb === "function") cb(res || { ok: false, error: "Picker failed" });
        });
    }

    function uninstallTestBuild(appId, cb) {
        runCli(["uninstall-test", "--app-id", String(appId || "")], null, function(res) {
            if (res && res.ok) {
                if (api) api.notifyStatus("Removed test build " + appId);
                if (api && typeof api.closeModule === "function") api.closeModule(appId);
                if (api && typeof api.refreshModules === "function") api.refreshModules();
                root.refreshProjects();
            } else if (api && res && res.error) {
                api.notifyStatus(res.error);
            }
            if (typeof cb === "function") cb(Boolean(res && res.ok), res);
        });
    }

    // Custom QML management
    function _refreshCustomMeta(cb) {
        if (!activeProjectId) return;
        runCli(["load", "--id", activeProjectId], null, function(res) {
            if (res && res.ok && res.project) {
                const copy = Schema.cloneDeep(activeProject);
                copy.customComponents = res.project.customComponents || [];
                activeProject = copy;
                treeRevision += 1;
            }
            if (typeof cb === "function") cb(Boolean(res && res.ok), res);
        });
    }

    function importCustomQml(srcPath, cb) {
        if (!activeProjectId) return;
        runCli(["custom-import", "--id", activeProjectId, "--src", String(srcPath || "").trim()], null, function(res) {
            if (res && res.ok) _refreshCustomMeta(function() { if (typeof cb === "function") cb(true, res); });
            else if (typeof cb === "function") cb(false, res);
        });
    }

    function saveCustomQml(name, source, cb) {
        if (!activeProjectId) return;
        runCli(["custom-save", "--id", activeProjectId, "--name", String(name || "").trim()], String(source || ""), function(res) {
            if (res && res.ok) _refreshCustomMeta(function() { if (typeof cb === "function") cb(true, res); });
            else if (typeof cb === "function") cb(false, res);
        });
    }

    function readCustomQml(name, cb) {
        if (!activeProjectId) return;
        runCli(["custom-read", "--id", activeProjectId, "--name", String(name || "").trim()], null, cb);
    }

    function deleteCustomQml(name, cb) {
        if (!activeProjectId) return;
        runCli(["custom-delete", "--id", activeProjectId, "--name", String(name || "").trim()], null, function(res) {
            if (res && res.ok) _refreshCustomMeta(function() { if (typeof cb === "function") cb(true, res); });
            else if (typeof cb === "function") cb(false, res);
        });
    }

    function openCustomExternal(fileName) {
        if (!activeProjectDir || !fileName) return;
        runCli(["open-external", "--path", activeProjectDir + "/custom/" + fileName], null, null);
    }

    // Drag & Drop registry
    function registerDropTarget(surface, nodeId, item, isFrame) {
        const map = surface === "tree" ? _treeDropTargets : _canvasDropTargets;
        map[nodeId] = { item: item, isFrame: Boolean(isFrame) };
    }

    function unregisterDropTarget(surface, nodeId) {
        const map = surface === "tree" ? _treeDropTargets : _canvasDropTargets;
        if (map[nodeId]) delete map[nodeId];
    }

    function registerTrashZone(item) {
        _trashDropItem = item || null;
    }

    function registerCanvasFlickable(flick) {
        _canvasFlick = flick || null;
    }

    function registerTreeFlickable(flick) {
        _treeFlick = flick || null;
    }

    function setDragAltParent(active) {
        const next = Boolean(active);
        if (dragAltParent === next) return;
        dragAltParent = next;
        if (dragging && _lastDragRoot) {
            updateDragPointer(_lastDragRoot, _lastDragX, _lastDragY);
        }
    }

    Timer {
        id: dragAutoScrollTimer
        interval: 16
        repeat: true
        running: root.dragging
        onTriggered: {
            if (!root.dragging || !root._lastDragRoot) return;
            let scrolled = false;
            const flicks = [root._canvasFlick, root._treeFlick];
            for (let i = 0; i < flicks.length; ++i) {
                const fl = flicks[i];
                if (!fl || !fl.visible) continue;
                const fr = root._itemRect(fl, root._lastDragRoot);
                if (!fr || fr.h <= 0) continue;
                if (root._lastDragX < fr.x || root._lastDragX > fr.x + fr.w) continue;
                const margin = 36;
                const maxY = Math.max(0, fl.contentHeight - fl.height);
                if (maxY <= 0) continue;
                if (root._lastDragY >= fr.y && root._lastDragY < fr.y + margin) {
                    const step = Math.max(2, Math.round(((fr.y + margin - root._lastDragY) / margin) * 10));
                    const nextY = Math.max(0, fl.contentY - step);
                    if (nextY !== fl.contentY) { fl.contentY = nextY; scrolled = true; }
                } else if (root._lastDragY <= fr.y + fr.h && root._lastDragY > fr.y + fr.h - margin) {
                    const step = Math.max(2, Math.round(((root._lastDragY - (fr.y + fr.h - margin)) / margin) * 10));
                    const nextY = Math.min(maxY, fl.contentY + step);
                    if (nextY !== fl.contentY) { fl.contentY = nextY; scrolled = true; }
                }
            }
            if (scrolled) {
                root.updateDragPointer(root._lastDragRoot, root._lastDragX, root._lastDragY);
            }
        }
    }

    function _itemRect(item, rootItem) {
        if (!item || !rootItem || !item.visible) return null;
        try {
            const p1 = item.mapToItem(rootItem, 0, 0);
            const p2 = item.mapToItem(rootItem, item.width, item.height);
            const w = p2.x - p1.x;
            const h = p2.y - p1.y;
            if (w <= 0 || h <= 0) return null;
            return { x: p1.x, y: p1.y, w: w, h: h };
        } catch (e) {
            return null;
        }
    }

    function _rectIntersects(a, b) {
        if (!a || !b) return true;
        return !(a.x + a.w < b.x || a.x > b.x + b.w || a.y + a.h < b.y || a.y > b.y + b.h);
    }

    function _pointInRect(gx, gy, r) {
        return Boolean(r && gx >= r.x && gx <= r.x + r.w && gy >= r.y && gy <= r.y + r.h);
    }

    function _previewNodeForPalette(payload) {
        if (!payload) return null;
        if (payload.kind === "preset") {
            return Schema.createPreset(payload.type);
        }
        if (payload.kind === "custom" && payload.customMeta) {
            const pDefaults = { componentName: payload.customMeta.name };
            const plist = payload.customMeta.props || [];
            for (let i = 0; i < plist.length; ++i) {
                pDefaults[plist[i].name] = plist[i].defaultValue;
            }
            return Schema.createNode(payload.customMeta.name, {
                kind: "custom",
                name: payload.customMeta.name,
                props: pDefaults
            });
        }
        return Schema.createNode(payload.type);
    }

    function _snapGapToSibling(frameNode, rootItem, gx, gy) {
        if (!frameNode || !Array.isArray(frameNode.children) || frameNode.children.length === 0) return null;
        const axis = Schema.getContainerAxis(frameNode);
        let best = null;
        let bestDist = 1e9;
        for (let i = 0; i < frameNode.children.length; ++i) {
            const ch = frameNode.children[i];
            if (!ch || ch.hidden) continue;
            if (dragKind === "tree" && dragNodeId && activePage && activePage.root && Schema.isDescendant(activePage.root, dragNodeId, ch.id)) continue;
            const entry = _canvasDropTargets[ch.id];
            if (!entry || !entry.item) continue;
            const r = _itemRect(entry.item, rootItem);
            if (!r) continue;
            if (axis === "horizontal") {
                const d = Math.min(Math.abs(gx - r.x), Math.abs(gx - (r.x + r.w)));
                if (d < bestDist && gy >= r.y - 16 && gy <= r.y + r.h + 16) {
                    bestDist = d;
                    best = { id: ch.id, node: ch, rect: r, side: gx < (r.x + r.w * 0.5) ? "left" : "right" };
                }
            } else {
                const d = Math.min(Math.abs(gy - r.y), Math.abs(gy - (r.y + r.h)));
                if (d < bestDist && d <= 28) {
                    bestDist = d;
                    best = { id: ch.id, node: ch, rect: r, side: gy < (r.y + r.h * 0.5) ? "top" : "bottom" };
                }
            }
        }
        return best;
    }

    function _resetDropFeedback() {
        dropTargetId = "";
        dropPosition = "";
        dropSurface = "";
        dropValid = true;
        dropActionText = "";
        dropPreviewMode = "";
        dropReceiverId = "";
        dropReceiverLabel = "";
        dropRect = null;
        dropReceiverRect = null;
        _dropPlan = null;
        _lastSnapSfxKey = "";
    }

    function startPaletteDrag(kind, typeOrPreset, label, icon, customMeta, startX, startY) {
        dragging = true;
        dragKind = "palette";
        dragNodeId = "";
        dragLabel = label || typeOrPreset;
        dragIcon = icon || "layers";
        dragPayload = { kind: kind, type: typeOrPreset, customMeta: customMeta || null };
        dragX = startX;
        dragY = startY;
        dragAltParent = false;
        _lastDragX = startX;
        _lastDragY = startY;
        _resetDropFeedback();
        playLabsSfx("pickup", 0.68);
    }

    function startTreeDrag(nodeId, label, icon, startX, startY) {
        if (!activePage || !activePage.root || nodeId === activePage.root.id) return;
        dragging = true;
        dragKind = "tree";
        dragNodeId = String(nodeId);
        dragLabel = label || nodeId;
        dragIcon = icon || "layers";
        dragPayload = { nodeId: nodeId };
        dragX = startX;
        dragY = startY;
        dragAltParent = false;
        _lastDragX = startX;
        _lastDragY = startY;
        _resetDropFeedback();
        playLabsSfx("pickup", 0.68);
    }

    function updateDragPointer(rootItem, gx, gy) {
        if (!dragging || !rootItem) return;
        dragX = gx;
        dragY = gy;
        _lastDragRoot = rootItem;
        _lastDragX = gx;
        _lastDragY = gy;

        if (!activePage || !activePage.root) {
            _resetDropFeedback();
            return;
        }

        // 1. Check left-panel trash drop zone first when dragging an existing node
        if (dragKind === "tree" && _trashDropItem && _trashDropItem.visible) {
            const tr = _itemRect(_trashDropItem, rootItem);
            if (_pointInRect(gx, gy, tr)) {
                dropTargetId = "__trash__";
                dropPosition = "delete";
                dropSurface = "trash";
                dropValid = true;
                dropActionText = "Release to delete";
                dropPreviewMode = "";
                dropReceiverId = "";
                dropReceiverLabel = "";
                dropRect = null;
                dropReceiverRect = null;
                _dropPlan = null;
                _maybePlaySnapSfx();
                return;
            }
        }

        const pageRoot = activePage.root;
        const draggedTreeNode = (dragKind === "tree" && dragNodeId) ? Schema.findNode(pageRoot, dragNodeId) : null;
        const incomingType = dragKind === "palette" && dragPayload
            ? (dragPayload.kind === "preset" ? "preset" : String(dragPayload.type || ""))
            : (draggedTreeNode ? String(draggedTreeNode.type || "") : "");
        const incomingIsFrame = Boolean(Schema.FRAME_TYPE_SET && Schema.FRAME_TYPE_SET[incomingType]);

        // 2. Check Layer Tree targets (1D) when pointer is inside the tree viewport
        const treeClip = _treeFlick ? _itemRect(_treeFlick, rootItem) : null;
        if (!treeClip || _pointInRect(gx, gy, treeClip)) {
            let treeBestId = "";
            let treeBestRect = null;
            let treeBestEntry = null;
            const treeKeys = Object.keys(_treeDropTargets);
            for (let i = 0; i < treeKeys.length; ++i) {
                const nid = treeKeys[i];
                const entry = _treeDropTargets[nid];
                if (!entry || !entry.item) continue;
                const r = _itemRect(entry.item, rootItem);
                if (!r || !_rectIntersects(r, treeClip)) continue;
                if (_pointInRect(gx, gy, r)) {
                    treeBestId = nid;
                    treeBestRect = r;
                    treeBestEntry = entry;
                    break;
                }
            }
            if (treeBestId && treeBestRect) {
                const targetRoot = rootForNode(treeBestId) || pageRoot;
                const srcRoot = (dragKind === "tree" && dragNodeId) ? rootForNode(dragNodeId) : null;
                const crossRoot = Boolean(dragKind === "tree" && srcRoot && srcRoot.id !== targetRoot.id);
                const isRoot = isRootNodeId(treeBestId);
                const relY = (gy - treeBestRect.y) / treeBestRect.h;
                let side = "inside";
                if (!isRoot) {
                    if (treeBestEntry.isFrame) {
                        if (relY < 0.24) side = "before";
                        else if (relY > 0.76) side = "after";
                        else side = "inside";
                    } else {
                        side = relY < 0.5 ? "before" : "after";
                    }
                }
                const treeDragInfo = {
                    kind: crossRoot ? "palette" : dragKind,
                    nodeId: crossRoot ? "" : dragNodeId,
                    type: incomingType,
                    surface: "tree",
                    relX: 0.5
                };
                const tPlan = Schema.planDrop(targetRoot, treeDragInfo, treeBestId, side);
                dropTargetId = tPlan.targetId || treeBestId;
                dropPosition = tPlan.side || side;
                dropSurface = "tree";
                dropValid = Boolean(tPlan.valid);
                dropActionText = String(tPlan.badgeText || "");
                dropPreviewMode = String(tPlan.previewMode || "");
                dropReceiverId = String(tPlan.receiverId || "");
                const tRecvNode = tPlan.receiverId ? Schema.findNode(targetRoot, tPlan.receiverId) : null;
                dropReceiverLabel = tRecvNode ? String(tRecvNode.name || tRecvNode.type || "") : "";
                dropRect = treeBestRect;
                dropReceiverRect = null;
                _dropPlan = tPlan;
                _maybePlaySnapSfx();
                return;
            }
        }

        // 3. 2D Canvas Hit-Testing (Page Canvas + Shared Sidebar slots)
        const canvasClip = _canvasFlick ? _itemRect(_canvasFlick, rootItem) : null;
        const sidebarClip = (_sidebarDropClip && activeProject && activeProject.layout && activeProject.layout.sharedSidebar)
            ? _itemRect(_sidebarDropClip, rootItem)
            : null;
        const inCanvas = Boolean(!canvasClip || _pointInRect(gx, gy, canvasClip));
        const inSidebar = Boolean(sidebarClip && _pointInRect(gx, gy, sidebarClip));
        if (!inCanvas && !inSidebar) {
            _resetDropFeedback();
            return;
        }

        const hits = [];
        const cKeys = Object.keys(_canvasDropTargets);
        for (let i = 0; i < cKeys.length; ++i) {
            const nid = cKeys[i];
            const nRoot = rootForNode(nid);
            if (!nRoot) continue;
            if (dragKind === "tree" && dragNodeId && Schema.isDescendant(nRoot, dragNodeId, nid)) continue;
            const entry = _canvasDropTargets[nid];
            if (!entry || !entry.item) continue;
            const clipRect = isSidebarNode(nid) ? sidebarClip : canvasClip;
            if (clipRect && !_pointInRect(gx, gy, clipRect)) continue;
            const r = _itemRect(entry.item, rootItem);
            if (!r || (clipRect && !_rectIntersects(r, clipRect))) continue;
            if (_pointInRect(gx, gy, r)) {
                hits.push({
                    id: nid,
                    rect: r,
                    entry: entry,
                    rootTree: nRoot,
                    depth: Schema.getNodeDepth(nRoot, nid, 0)
                });
            }
        }

        if (hits.length === 0) {
            _resetDropFeedback();
            return;
        }

        hits.sort(function(a, b) {
            if (b.depth !== a.depth) return b.depth - a.depth;
            return (a.rect.w * a.rect.h) - (b.rect.w * b.rect.h);
        });

        let picked = hits[0];
        const targetRoot = picked.rootTree || pageRoot;
        let pickedNode = Schema.findNode(targetRoot, picked.id);

        if (dragAltParent && picked.id !== targetRoot.id) {
            const pInfo = Schema.findParent(targetRoot, picked.id);
            if (pInfo && pInfo.parent && pInfo.parent.id !== targetRoot.id) {
                const pEntry = _canvasDropTargets[pInfo.parent.id];
                const pRect = pEntry ? _itemRect(pEntry.item, rootItem) : null;
                if (pRect) {
                    picked = { id: pInfo.parent.id, rect: pRect, entry: pEntry, rootTree: targetRoot, depth: Math.max(0, picked.depth - 1) };
                    pickedNode = pInfo.parent;
                }
            }
        }

        const r = picked.rect;
        const relX = (gx - r.x) / Math.max(1, r.w);
        const relY = (gy - r.y) / Math.max(1, r.h);
        const sideBandX = Math.min(Math.max(22, r.w * 0.25), 88);
        const sideBandY = Math.min(Math.max(14, r.h * 0.26), 44);
        const dxLeft = gx - r.x;
        const dxRight = (r.x + r.w) - gx;
        const dyTop = gy - r.y;
        const dyBottom = (r.y + r.h) - gy;
        let side = "inside";

        if (picked.id === targetRoot.id) {
            const snapRoot = _snapGapToSibling(pickedNode, rootItem, gx, gy);
            if (snapRoot) {
                picked = { id: snapRoot.id, rect: snapRoot.rect, entry: _canvasDropTargets[snapRoot.id], rootTree: targetRoot, depth: picked.depth + 1 };
                pickedNode = snapRoot.node;
                side = snapRoot.side;
            } else {
                side = "inside";
            }
        } else if (picked.entry && picked.entry.isFrame) {
            const kids = (pickedNode && Array.isArray(pickedNode.children)) ? pickedNode.children : [];
            const isEmpty = kids.length === 0;
            const isSettingRow = Boolean(pickedNode && pickedNode.type === "settingRow");
            const isSettingGroup = Boolean(pickedNode && pickedNode.type === "settingGroup");

            if (isSettingRow && incomingIsFrame) {
                // Dropping a SettingRow (or another frame) over a SettingRow -> insert before/after inside parent SettingGroup
                side = relY < 0.5 ? "top" : "bottom";
            } else if (isSettingRow) {
                // Dropping a control over a SettingRow -> generous middle band adds into row, edges create new row in SettingGroup
                const rowEdgeY = Math.min(Math.max(10, r.h * 0.22), 16);
                if (dyTop <= rowEdgeY) side = "top";
                else if (dyBottom <= rowEdgeY) side = "bottom";
                else side = "inside";
            } else {
                const rimX = isEmpty ? Math.min(6, r.w * 0.08) : 8;
                const rimY = (isEmpty || isSettingGroup) ? Math.min(5, r.h * 0.12) : 6;
                if (dxLeft <= rimX) side = "left";
                else if (dxRight <= rimX) side = "right";
                else if (dyTop <= rimY) side = "top";
                else if (dyBottom <= rimY) side = "bottom";
                else if (!isEmpty && !isSettingGroup) {
                    const snapIn = _snapGapToSibling(pickedNode, rootItem, gx, gy);
                    if (snapIn) {
                        picked = { id: snapIn.id, rect: snapIn.rect, entry: _canvasDropTargets[snapIn.id], rootTree: targetRoot, depth: picked.depth + 1 };
                        pickedNode = snapIn.node;
                        side = snapIn.side;
                    } else {
                        side = "inside";
                    }
                } else {
                    side = "inside";
                }
            }
        } else {
            const pInfo = Schema.findParent(targetRoot, picked.id);
            const pAxis = pInfo ? Schema.getContainerAxis(pInfo.parent) : "vertical";
            if (pAxis === "horizontal") {
                if (dyTop <= sideBandY && dyTop < dyBottom) side = "top";
                else if (dyBottom <= sideBandY) side = "bottom";
                else side = relX < 0.5 ? "left" : "right";
            } else if (pAxis === "grid") {
                side = relX < 0.5 ? "left" : "right";
            } else {
                if (dxLeft <= sideBandX && dxLeft < dxRight) side = "left";
                else if (dxRight <= sideBandX) side = "right";
                else side = relY < 0.5 ? "top" : "bottom";
            }
        }

        const srcRootCanvas = (dragKind === "tree" && dragNodeId) ? rootForNode(dragNodeId) : null;
        const crossRootCanvas = Boolean(dragKind === "tree" && srcRootCanvas && srcRootCanvas.id !== targetRoot.id);
        const dragInfo = {
            kind: crossRootCanvas ? "palette" : dragKind,
            nodeId: crossRootCanvas ? "" : dragNodeId,
            type: incomingType,
            surface: "canvas",
            relX: relX,
            relY: relY
        };
        const plan = Schema.planDrop(targetRoot, dragInfo, picked.id, side);
        const tEntry = plan.targetId ? _canvasDropTargets[plan.targetId] : null;
        const rEntry = plan.receiverId ? _canvasDropTargets[plan.receiverId] : null;

        dropTargetId = plan.targetId || picked.id;
        dropPosition = plan.side || side;
        dropSurface = "canvas";
        dropValid = Boolean(plan.valid);
        dropActionText = String(plan.badgeText || "");
        dropPreviewMode = String(plan.previewMode || "");
        dropReceiverId = String(plan.receiverId || "");
        const rNode = plan.receiverId ? Schema.findNode(targetRoot, plan.receiverId) : null;
        dropReceiverLabel = rNode ? String(rNode.name || rNode.type || "") : "";
        dropRect = (tEntry && tEntry.item) ? _itemRect(tEntry.item, rootItem) : picked.rect;
        dropReceiverRect = (rEntry && rEntry.item) ? _itemRect(rEntry.item, rootItem) : null;
        _dropPlan = plan;
        _maybePlaySnapSfx();
    }

    function commitDrag() {
        if (!dragging) return;
        const plan = _dropPlan;
        const targetId = dropTargetId;
        const surface = dropSurface;
        const kind = dragKind;
        const nodeId = dragNodeId;
        const payload = dragPayload;
        const valid = dropValid;
        cancelDrag();

        if (!targetId || !payload) return;
        if (surface === "trash" && kind === "tree" && nodeId) {
            deleteSelectedNode(nodeId);
            if (api) api.notifyStatus("Deleted node");
            return;
        }
        if (!valid || !plan || !plan.valid) {
            playLabsSfx("drop-invalid", 0.70);
            return;
        }

        let newNode = null;
        if (kind === "palette") {
            newNode = _previewNodeForPalette(payload);
            if (!newNode) return;
        }

        let focusId = nodeId;
        mutateActiveProject(function(proj) {
            ensureSidebarRoots(proj);
            const dstRoot = rootForNode(targetId, proj);
            if (!dstRoot) return;
            const srcRoot = (kind === "tree" && nodeId) ? rootForNode(nodeId, proj) : null;
            if (kind === "tree" && srcRoot && srcRoot.id !== dstRoot.id) {
                const movingNode = Schema.findNode(srcRoot, nodeId);
                if (!movingNode) return;
                const movedCopy = Schema.cloneDeep(movingNode);
                Schema.removeNode(srcRoot, nodeId);
                Schema.cleanupAutoWrappers(srcRoot);
                const crossInfo = {
                    kind: "palette",
                    nodeId: "",
                    type: movedCopy.type || "",
                    surface: surface,
                    relX: 0.5
                };
                const appliedId = Schema.applyPlannedDrop(dstRoot, crossInfo, plan, movedCopy);
                if (appliedId) focusId = appliedId;
                return;
            }
            const dragInfo = {
                kind: kind,
                nodeId: nodeId,
                type: newNode ? newNode.type : "",
                surface: surface,
                relX: 0.5
            };
            const appliedId = Schema.applyPlannedDrop(dstRoot, dragInfo, plan, newNode);
            if (appliedId) focusId = appliedId;
        }, true);
        if (focusId) selectedNodeId = focusId;
        treeRevision += 1;
        _playPlanDropSfx(plan.actionKind);
    }

    function cancelDrag() {
        dragging = false;
        dragKind = "";
        dragNodeId = "";
        dragPayload = null;
        dragAltParent = false;
        _lastDragRoot = null;
        _resetDropFeedback();
    }

    // Standalone Non-Attachable Room Window
    Loader {
        id: roomLoader
        active: root.roomOpen
        function syncSource() {
            if (!active) {
                if (source.toString() !== "") source = "";
                return;
            }
            if (source.toString() === "") {
                setSource("RoomWindow.qml", {
                    service: root,
                    api: root.api,
                    moduleDir: root.moduleDir
                });
            }
        }
        Component.onCompleted: syncSource()
        onActiveChanged: syncSource()
    }
}
