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
        showRoomDisclaimer: true
    })
    property var labsSettings: ({
        defaultViewport: "island",
        defaultExportDir: (Quickshell.env("HOME") || "/tmp") + "/Desktop",
        autoOpenExportDir: true,
        zoomStep: 0.1,
        showExperimentalBanner: true,
        showRoomDisclaimer: true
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
    property string dragLabel: ""
    property string dragIcon: "layers"
    property var dragPayload: null
    property real dragX: 0
    property real dragY: 0
    property string dropTargetId: ""
    property string dropPosition: "" // "inside" | "before" | "after"
    property string dropSurface: "" // "canvas" | "tree"

    property var _canvasDropTargets: ({})
    property var _treeDropTargets: ({})
    property var _trashDropItem: null
    property var _activeProcs: []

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
        if (!activePage || !activePage.root || !selectedNodeId) return null;
        return Schema.findNode(activePage.root, selectedNodeId);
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
    }

    function setCanvasZoom(val) {
        const clamped = Math.max(0.4, Math.min(2.5, Number(val) || 1.0));
        canvasZoom = Math.round(clamped * 100) / 100;
    }

    function zoomIn() {
        const step = Number((labsSettings && labsSettings.zoomStep) || 0.1);
        setCanvasZoom(canvasZoom + step);
    }

    function zoomOut() {
        const step = Number((labsSettings && labsSettings.zoomStep) || 0.1);
        setCanvasZoom(canvasZoom - step);
    }

    function resetZoom() {
        canvasZoom = 1.0;
        canvasPanX = 0;
        canvasPanY = 0;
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
                if (openRoomAfter) {
                    root._activateLoadedProject(res.project, res.projectDir);
                    root.roomOpen = true;
                }
            } else if (api && res && res.error) {
                api.notifyStatus(res.error);
            }
            if (typeof cb === "function") cb(Boolean(res && res.ok), res);
        });
    }

    function _activateLoadedProject(proj, dir) {
        activeProject = Schema.cloneDeep(proj);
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
        cancelDrag();
        roomOpen = false;
        refreshProjects();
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
                root.refreshProjects();
            } else if (api && res && res.error) {
                api.notifyStatus(res.error);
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
                root.refreshProjects();
            } else if (api && res && res.error) {
                api.notifyStatus(res.error);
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
        if (!activePage || !activePage.root || !nodeId) return null;
        return Schema.findNode(activePage.root, nodeId);
    }

    function updateNodeField(nodeId, section, key, value) {
        if (!activeProject || !activePage || !activePage.root || !nodeId) return;
        const n = Schema.findNode(activePage.root, nodeId);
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
    }

    function selectPage(pageId) {
        selectedPageId = String(pageId || "");
        const pg = activePage;
        selectedNodeId = (pg && pg.root) ? pg.root.id : "";
        drillScopeId = "";
        previewPageId = selectedPageId;
        previewModalId = "";
        treeRevision += 1;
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
        return true;
    }

    function exitDrillScope() {
        if (!drillScopeId || !activePage || !activePage.root) return false;
        const prevScope = drillScopeId;
        const parentInfo = Schema.findParent(activePage.root, prevScope);
        selectedNodeId = prevScope;
        drillScopeId = parentInfo ? parentInfo.parent.id : "";
        treeRevision += 1;
        return true;
    }

    function toggleNodeCollapsed(nodeId) {
        const next = Object.assign({}, collapsedNodes);
        next[nodeId] = !next[nodeId];
        collapsedNodes = next;
        treeRevision += 1;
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
        mutateActiveProject(function(proj) {
            const pg = proj.pages.find(function(p) { return p.id === root.selectedPageId; }) || proj.pages[0];
            if (!pg || !pg.root) return;
            Schema.insertNode(pg.root, preferredTarget, position || "inside", newNode);
        }, true);
        selectedNodeId = newNode.id;
        treeRevision += 1;
    }

    function deleteSelectedNode(nodeId) {
        const tid = nodeId || selectedNodeId;
        if (!activePage || !activePage.root || !tid || tid === activePage.root.id) return;
        let nextSel = activePage.root.id;
        mutateActiveProject(function(proj) {
            const pg = proj.pages.find(function(p) { return p.id === root.selectedPageId; }) || proj.pages[0];
            if (!pg || !pg.root) return;
            const info = Schema.findParent(pg.root, tid);
            if (info) nextSel = info.parent.id;
            Schema.removeNode(pg.root, tid);
        }, true);
        selectedNodeId = nextSel;
        treeRevision += 1;
    }

    function duplicateSelectedNode(nodeId) {
        const tid = nodeId || selectedNodeId;
        if (!activePage || !activePage.root || !tid || tid === activePage.root.id) return;
        let dupId = tid;
        mutateActiveProject(function(proj) {
            const pg = proj.pages.find(function(p) { return p.id === root.selectedPageId; }) || proj.pages[0];
            if (!pg || !pg.root) return;
            const dup = Schema.duplicateNode(pg.root, tid);
            if (dup) dupId = dup.id;
        }, true);
        selectedNodeId = dupId;
        treeRevision += 1;
    }

    function moveSelectedSibling(delta) {
        if (!activePage || !activePage.root || !selectedNodeId) return;
        mutateActiveProject(function(proj) {
            const pg = proj.pages.find(function(p) { return p.id === root.selectedPageId; }) || proj.pages[0];
            if (!pg || !pg.root) return;
            Schema.moveSibling(pg.root, root.selectedNodeId, delta);
        }, true);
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
        if (!activePage || !activePage.root || !tid) return false;
        const n = Schema.findNode(activePage.root, tid);
        if (!n) return false;
        _clipboardNode = Schema.cloneDeep(n);
        clipboardRevision += 1;
        if (api) api.notifyStatus("Copied " + (n.name || n.type));
        return true;
    }

    function cutNode(nodeId) {
        const tid = nodeId || selectedNodeId;
        if (!activePage || !activePage.root || !tid || tid === activePage.root.id) return false;
        if (!copyNode(tid)) return false;
        deleteSelectedNode(tid);
        if (api) api.notifyStatus("Cut node");
        return true;
    }

    function pasteNode(targetId) {
        if (!_clipboardNode || !activePage || !activePage.root) return false;
        const cloned = _regenNodeIds(_clipboardNode);
        const preferred = targetId || selectedNodeId || activePage.root.id;
        const targetNode = Schema.findNode(activePage.root, preferred);
        const pos = (targetNode && Schema.isFrameNode(targetNode)) ? "inside" : "after";
        mutateActiveProject(function(proj) {
            const pg = proj.pages.find(function(p) { return p.id === root.selectedPageId; }) || proj.pages[0];
            if (!pg || !pg.root) return;
            Schema.insertNode(pg.root, preferred, pos, cloned);
        }, true);
        selectedNodeId = cloned.id;
        treeRevision += 1;
        if (api) api.notifyStatus("Pasted " + (cloned.name || cloned.type));
        return true;
    }

    function toggleNodeHidden(nodeId) {
        const tid = nodeId || selectedNodeId;
        if (!activePage || !activePage.root || !tid || tid === activePage.root.id) return;
        mutateActiveProject(function(proj) {
            const pg = proj.pages.find(function(p) { return p.id === root.selectedPageId; }) || proj.pages[0];
            const n = pg ? Schema.findNode(pg.root, tid) : null;
            if (n) n.hidden = !n.hidden;
        }, true);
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

    function startPaletteDrag(kind, typeOrPreset, label, icon, customMeta, startX, startY) {
        dragging = true;
        dragKind = "palette";
        dragLabel = label || typeOrPreset;
        dragIcon = icon || "layers";
        dragPayload = { kind: kind, type: typeOrPreset, customMeta: customMeta || null };
        dragX = startX;
        dragY = startY;
        dropTargetId = "";
        dropPosition = "";
        dropSurface = "";
    }

    function startTreeDrag(nodeId, label, icon, startX, startY) {
        if (!activePage || !activePage.root || nodeId === activePage.root.id) return;
        dragging = true;
        dragKind = "tree";
        dragLabel = label || nodeId;
        dragIcon = icon || "layers";
        dragPayload = { nodeId: nodeId };
        dragX = startX;
        dragY = startY;
        dropTargetId = "";
        dropPosition = "";
        dropSurface = "";
    }

    function updateDragPointer(rootItem, gx, gy) {
        if (!dragging || !rootItem) return;
        dragX = gx;
        dragY = gy;

        let bestId = "";
        let bestPos = "";
        let bestSurface = "";
        let bestArea = 1e12;

        // Check left-panel trash drop zone first when dragging an existing node
        if (dragKind === "tree" && _trashDropItem && _trashDropItem.visible) {
            try {
                const tp1 = _trashDropItem.mapToItem(rootItem, 0, 0);
                const tp2 = _trashDropItem.mapToItem(rootItem, _trashDropItem.width, _trashDropItem.height);
                if (gx >= tp1.x && gx <= tp2.x && gy >= tp1.y && gy <= tp2.y) {
                    dropTargetId = "__trash__";
                    dropPosition = "delete";
                    dropSurface = "trash";
                    return;
                }
            } catch (e) {}
        }

        const surfaces = [
            { name: "tree", map: _treeDropTargets },
            { name: "canvas", map: _canvasDropTargets }
        ];
        for (let s = 0; s < surfaces.length; ++s) {
            const surf = surfaces[s];
            const keys = Object.keys(surf.map);
            for (let i = 0; i < keys.length; ++i) {
                const nid = keys[i];
                const entry = surf.map[nid];
                if (!entry || !entry.item || !entry.item.visible) continue;
                if (dragKind === "tree" && dragPayload && dragPayload.nodeId === nid) continue;
                let pt, pt2;
                try {
                    pt = entry.item.mapToItem(rootItem, 0, 0);
                    pt2 = entry.item.mapToItem(rootItem, entry.item.width, entry.item.height);
                } catch (e) {
                    continue;
                }
                const w = pt2.x - pt.x;
                const h = pt2.y - pt.y;
                if (w <= 0 || h <= 0) continue;
                if (gx >= pt.x && gx <= pt.x + w && gy >= pt.y && gy <= pt.y + h) {
                    const area = w * h;
                    if (area < bestArea) {
                        bestArea = area;
                        bestId = nid;
                        bestSurface = surf.name;
                        const isPageRoot = Boolean(activePage && activePage.root && nid === activePage.root.id);
                        const relY = (gy - pt.y) / h;
                        if (isPageRoot) {
                            bestPos = "inside";
                        } else if (entry.isFrame) {
                            if (relY < 0.22) bestPos = "before";
                            else if (relY > 0.78) bestPos = "after";
                            else bestPos = "inside";
                        } else {
                            bestPos = relY < 0.5 ? "before" : "after";
                        }
                    }
                }
            }
        }
        dropTargetId = bestId;
        dropPosition = bestPos;
        dropSurface = bestSurface;
    }

    function commitDrag() {
        if (!dragging) return;
        const targetId = dropTargetId;
        const pos = dropPosition || "inside";
        const surface = dropSurface;
        const kind = dragKind;
        const payload = dragPayload;
        cancelDrag();

        if (!targetId || !payload) return;
        if (surface === "trash" && kind === "tree" && payload.nodeId) {
            deleteSelectedNode(payload.nodeId);
            if (api) api.notifyStatus("Deleted node");
            return;
        }
        if (kind === "palette") {
            insertFromPalette(payload.kind, payload.type, payload.customMeta, targetId, pos);
        } else if (kind === "tree" && payload.nodeId) {
            if (!activePage || !activePage.root) return;
            mutateActiveProject(function(proj) {
                const pg = proj.pages.find(function(p) { return p.id === root.selectedPageId; }) || proj.pages[0];
                if (!pg || !pg.root) return;
                Schema.moveNode(pg.root, payload.nodeId, targetId, pos);
            }, true);
            selectedNodeId = payload.nodeId;
        }
    }

    function cancelDrag() {
        dragging = false;
        dragKind = "";
        dragPayload = null;
        dropTargetId = "";
        dropPosition = "";
        dropSurface = "";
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
