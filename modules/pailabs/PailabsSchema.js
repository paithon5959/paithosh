.pragma library

var FRAMES = [
    { type: "column", label: "Column", icon: "layout", desc: "Vertical stack container" },
    { type: "row", label: "Row", icon: "grid-gap", desc: "Horizontal strip container" },
    { type: "grid", label: "Grid", icon: "grid", desc: "Multi-column grid container" },
    { type: "scroll", label: "Scroll", icon: "move-vertical", desc: "Scrollable vertical pane" },
    { type: "card", label: "Card", icon: "square-rounded", desc: "Elevated bordered surface" },
    { type: "settingGroup", label: "Setting Group", icon: "list", desc: "Grouped setting rows card" },
    { type: "settingRow", label: "Setting Row", icon: "sliders", desc: "Row with label & control slot" },
    { type: "advancedSection", label: "Advanced Section", icon: "settings", desc: "Collapsible section container" },
    { type: "split", label: "Split Pane", icon: "layout", desc: "Two-column split layout" }
];

var COMPONENTS = [
    { type: "heading", label: "Heading", icon: "pen", desc: "Page or section heading" },
    { type: "text", label: "Text", icon: "edit", desc: "Prose or monospace readout" },
    { type: "sectionLabel", label: "Section Label", icon: "minus", desc: "Muted section caption" },
    { type: "icon", label: "Icon", icon: "sparkles", desc: "Monochrome SvgIcon" },
    { type: "progressBar", label: "Progress Bar", icon: "bolt", desc: "Rounded horizontal progress" },
    { type: "divider", label: "Divider", icon: "minus", desc: "1px hairline separator" },
    { type: "spacer", label: "Spacer", icon: "move-vertical", desc: "Flexible empty space" },
    { type: "button", label: "Button", icon: "square-rounded", desc: "Standard action button" },
    { type: "largeButton", label: "Large Button", icon: "layers", desc: "Preset card button" },
    { type: "hubCard", label: "Hub Card", icon: "home", desc: "Navigation or quick tile" },
    { type: "toggle", label: "Toggle", icon: "sliders", desc: "Boolean pill switch" },
    { type: "slider", label: "Slider", icon: "sliders", desc: "Numeric range slider" },
    { type: "dropdown", label: "Dropdown", icon: "chevron-right", desc: "Single-option selector" },
    { type: "multiSelect", label: "Multi Select", icon: "check", desc: "Multi-option chips/menu" },
    { type: "segmentTab", label: "Segment Tab", icon: "layout", desc: "Sliding segmented tab bar" },
    { type: "inputField", label: "Input Field", icon: "terminal", desc: "Single-line text input" },
    { type: "checkbox", label: "Checkbox", icon: "check", desc: "Compact toggle checkbox" }
];

var PRESETS = [
    { id: "page_header", label: "Page Header", icon: "pen", desc: "Title + subtitle + action button" },
    { id: "settings_group", label: "Settings Group", icon: "settings", desc: "Card with Toggle and Slider rows" },
    { id: "preset_grid", label: "Preset Card Grid", icon: "grid", desc: "3-column LargeButton cards" },
    { id: "quick_hub", label: "Quick Hub 2×2", icon: "layers", desc: "2×2 HubCard navigation grid" },
    { id: "cli_runner", label: "CLI Command Runner", icon: "terminal", desc: "Input + Run button + mono output" },
    { id: "action_bar", label: "Form Action Bar", icon: "check", desc: "Right-aligned Cancel & Primary" }
];

var ACTION_TYPES = [
    { value: "run_cli", label: "Run CLI Command" },
    { value: "navigate", label: "Navigate to Page" },
    { value: "go_back", label: "Go Back" },
    { value: "open_modal", label: "Open Modal Page" },
    { value: "close_modal", label: "Close Modal" },
    { value: "set_state", label: "Set State Variable" },
    { value: "api_notify", label: "Send Notification" },
    { value: "api_status", label: "Island Inline Status" },
    { value: "api_progress", label: "Island Progress Ring" },
    { value: "api_clipboard", label: "Copy to Clipboard" },
    { value: "api_sound", label: "Play Sound Effect" },
    { value: "api_open_settings", label: "Open Settings Page" },
    { value: "api_open_files", label: "Open Files Path" }
];

var SOUND_CHOICES = ["pop", "notify", "done", "success", "bell", "error", "key"];

var TONE_CHOICES = ["accent", "ok", "info", "warn", "danger"];

var TEXT_TONE_CHOICES = ["primary", "sub", "muted", "accent", "ok", "warn", "danger"];

var CATEGORIES = ["Utilities", "Productivity", "Developer", "Media", "System", "Games"];

var ICON_CHOICES = [
    "flask", "layers", "layout", "grid", "grid-gap", "code", "sliders", "play",
    "packages", "folder", "folder-plus", "file-plus", "plus", "trash", "copy",
    "undo", "refresh", "eye", "eye-off", "terminal", "settings", "search",
    "check", "close", "chevron-right", "arrow-left", "arrow-up", "arrow-down",
    "external-link", "edit", "pen", "list", "monitor", "tablet", "sparkles",
    "bolt", "alert-triangle", "info", "square-rounded", "move-vertical", "home",
    "minus"
];

var VIEWPORTS = {
    island: { id: "island", label: "Island", width: 920, height: 626 },
    detached: { id: "detached", label: "Detached", width: 900, height: 580 },
    compact: { id: "compact", label: "Compact", width: 680, height: 480 }
};

var INTERACTIVE_EVENTS = {
    button: ["onClicked"],
    largeButton: ["onClicked"],
    hubCard: ["onClicked"],
    toggle: ["onToggled"],
    checkbox: ["onToggled"],
    slider: ["onMoved"],
    dropdown: ["onSelected"],
    multiSelect: ["onSelectionChanged"],
    segmentTab: ["onSelected"],
    inputField: ["onAccepted"]
};

var FRAME_TYPE_SET = {};
for (var _fi = 0; _fi < FRAMES.length; ++_fi) {
    FRAME_TYPE_SET[FRAMES[_fi].type] = true;
}

var _idSeq = 1;

function genId(prefix) {
    _idSeq += 1;
    var rnd = Math.floor(Math.random() * 1000).toString(36);
    return (prefix || "n") + "_" + Date.now().toString(36).slice(-4) + "_" + _idSeq + rnd;
}

function cloneDeep(obj) {
    if (obj === null || obj === undefined) return obj;
    return JSON.parse(JSON.stringify(obj));
}

function slugifyId(text) {
    var s = String(text || "").toLowerCase().trim();
    s = s.replace(/[^a-z0-9_-]+/g, "-").replace(/^-+|-+$/g, "").replace(/-+/g, "-");
    if (s.length > 48) s = s.slice(0, 48).replace(/-+$/g, "");
    return s;
}

function isFrameType(type) {
    return Boolean(FRAME_TYPE_SET[type]);
}

function isFrameNode(node) {
    return Boolean(node && node.kind === "frame");
}

function eventsForNode(node) {
    if (!node || node.kind !== "component") return [];
    return INTERACTIVE_EVENTS[node.type] || [];
}

function defaultPropsFor(type) {
    if (type === "heading") return { text: "Heading", fontSize: 20 };
    if (type === "text") return { text: "Text content", fontSize: 12, mono: false, wrap: true, tone: "sub" };
    if (type === "sectionLabel") return { text: "Section" };
    if (type === "icon") return { iconName: "layers", iconSize: 18 };
    if (type === "progressBar") return { label: "Progress", value: 0.65, tone: "accent", showPercent: true, indeterminate: false };
    if (type === "divider") return {};
    if (type === "spacer") return {};
    if (type === "button") return { text: "Action", iconName: "", variant: "secondary" };
    if (type === "largeButton") return { title: "Preset", subtitle: "Quick summary", badge: "", iconName: "layers", cardHeight: 74, active: false };
    if (type === "hubCard") return { title: "Module", subtitle: "Open section", pillText: "", iconName: "layers" };
    if (type === "toggle") return { checked: false };
    if (type === "checkbox") return { checked: false };
    if (type === "slider") return { from: 0, to: 100, stepSize: 1, value: 50, unit: "%" };
    if (type === "dropdown") return { options: ["Option A", "Option B", "Option C"], currentValue: "Option A", placeholder: "Select..." };
    if (type === "multiSelect") return { options: ["Tag 1", "Tag 2", "Tag 3"], mode: "chips", selectedValues: [] };
    if (type === "segmentTab") return { options: ["Tab 1", "Tab 2", "Tab 3"], currentValue: "Tab 1", accentThumb: false };
    if (type === "inputField") return { text: "", placeholder: "Type here...", iconName: "" };
    if (type === "grid") return { columns: 2 };
    if (type === "settingRow") return { title: "Setting", subtitle: "Description", iconName: "sliders", showDivider: true, monoSubtitle: false };
    if (type === "advancedSection") return { title: "Advanced Settings", subtitle: "Fine-tune raw options", expanded: false };
    if (type === "split") return { splitRatio: 0.5 };
    return {};
}

function createNode(type, extra) {
    var ex = extra || {};
    var isCustom = Boolean(ex.kind === "custom");
    var isFrame = !isCustom && isFrameType(type);
    var label = ex.name || type;
    if (!ex.name && !isCustom) {
        var list = isFrame ? FRAMES : COMPONENTS;
        for (var i = 0; i < list.length; ++i) {
            if (list[i].type === type) {
                label = list[i].label;
                break;
            }
        }
    }
    var fillW = true;
    if (type === "button" || type === "toggle" || type === "checkbox" || type === "icon" || type === "slider" || type === "dropdown") {
        fillW = false;
    }
    var props = isCustom ? cloneDeep(ex.props || {}) : Object.assign(defaultPropsFor(type), ex.props || {});
    if (isCustom && props.componentName === undefined) props.componentName = type;

    return {
        id: ex.id || genId(isCustom ? "cst" : (isFrame ? "frm" : "cmp")),
        kind: isCustom ? "custom" : (isFrame ? "frame" : "component"),
        type: type,
        name: label,
        hidden: false,
        layout: Object.assign({
            spacing: (type === "column" || type === "card" || type === "scroll") ? 12 : 8,
            padding: type === "card" ? 14 : 0,
            fillWidth: fillW,
            fillHeight: type === "scroll",
            width: 0,
            height: 0
        }, ex.layout || {}),
        props: props,
        bindings: cloneDeep(ex.bindings || {}),
        events: cloneDeep(ex.events || {}),
        children: cloneDeep(ex.children || [])
    };
}

function createPreset(presetId) {
    if (presetId === "page_header") {
        return createNode("row", {
            name: "Page Header",
            layout: { spacing: 12, padding: 0, fillWidth: true, fillHeight: false },
            children: [
                createNode("column", {
                    name: "Title Block",
                    layout: { spacing: 2, padding: 0, fillWidth: true, fillHeight: false },
                    children: [
                        createNode("heading", { name: "Page Title", props: { text: "Overview", fontSize: 20 } }),
                        createNode("text", { name: "Subtitle", props: { text: "Manage settings and run commands.", fontSize: 12, tone: "sub" } })
                    ]
                }),
                createNode("button", { name: "Primary Action", props: { text: "Run", iconName: "play", variant: "primary" } })
            ]
        });
    }
    if (presetId === "settings_group") {
        return createNode("settingGroup", {
            name: "Settings Group",
            children: [
                createNode("settingRow", {
                    name: "Enable Row",
                    props: { title: "Enable Feature", subtitle: "Activate module behavior", iconName: "bolt", showDivider: false },
                    children: [createNode("toggle", { props: { checked: true } })]
                }),
                createNode("settingRow", {
                    name: "Level Row",
                    props: { title: "Intensity", subtitle: "Adjust scale factor", iconName: "sliders", showDivider: true },
                    children: [createNode("slider", { props: { from: 0, to: 100, stepSize: 5, value: 60, unit: "%" } })]
                })
            ]
        });
    }
    if (presetId === "preset_grid") {
        return createNode("grid", {
            name: "Preset Card Grid",
            props: { columns: 3 },
            layout: { spacing: 10, padding: 0, fillWidth: true, fillHeight: false },
            children: [
                createNode("largeButton", { props: { title: "Quiet", subtitle: "Low overhead", iconName: "moon", active: false } }),
                createNode("largeButton", { props: { title: "Balanced", subtitle: "Default profile", iconName: "sliders", active: true } }),
                createNode("largeButton", { props: { title: "Fast", subtitle: "Max throughput", iconName: "bolt", active: false } })
            ]
        });
    }
    if (presetId === "quick_hub") {
        return createNode("grid", {
            name: "Quick Hub 2×2",
            props: { columns: 2 },
            layout: { spacing: 10, padding: 0, fillWidth: true, fillHeight: false },
            children: [
                createNode("hubCard", { props: { title: "Status", subtitle: "System overview", iconName: "info" } }),
                createNode("hubCard", { props: { title: "Commands", subtitle: "CLI actions", iconName: "terminal" } }),
                createNode("hubCard", { props: { title: "Logs", subtitle: "Recent output", iconName: "list" } }),
                createNode("hubCard", { props: { title: "Options", subtitle: "Preferences", iconName: "settings" } })
            ]
        });
    }
    if (presetId === "cli_runner") {
        return createNode("column", {
            name: "CLI Command Runner",
            layout: { spacing: 10, padding: 0, fillWidth: true, fillHeight: false },
            children: [
                createNode("row", {
                    name: "Command Bar",
                    layout: { spacing: 8, padding: 0, fillWidth: true, fillHeight: false },
                    children: [
                        createNode("inputField", { props: { placeholder: "Arguments...", iconName: "terminal" }, layout: { fillWidth: true, fillHeight: false } }),
                        createNode("button", { props: { text: "Run", iconName: "play", variant: "primary" } })
                    ]
                }),
                createNode("card", {
                    name: "Output Console",
                    layout: { spacing: 6, padding: 14, fillWidth: true, fillHeight: false },
                    children: [
                        createNode("text", { props: { text: "Ready.", mono: true, wrap: true, tone: "primary" } })
                    ]
                })
            ]
        });
    }
    if (presetId === "action_bar") {
        return createNode("row", {
            name: "Form Action Bar",
            layout: { spacing: 8, padding: 0, fillWidth: true, fillHeight: false },
            children: [
                createNode("spacer", {}),
                createNode("button", { props: { text: "Cancel", variant: "secondary" } }),
                createNode("button", { props: { text: "Save Changes", variant: "primary" } })
            ]
        });
    }
    return createNode("card", {});
}

function findNode(root, id) {
    if (!root || !id) return null;
    if (root.id === id) return root;
    var kids = root.children || [];
    for (var i = 0; i < kids.length; ++i) {
        var found = findNode(kids[i], id);
        if (found) return found;
    }
    return null;
}

function findParent(root, id) {
    if (!root || !id) return null;
    var kids = root.children || [];
    for (var i = 0; i < kids.length; ++i) {
        if (kids[i] && kids[i].id === id) {
            return { parent: root, index: i };
        }
        var deeper = findParent(kids[i], id);
        if (deeper) return deeper;
    }
    return null;
}

function isDescendant(root, ancestorId, targetId) {
    var anc = findNode(root, ancestorId);
    if (!anc || ancestorId === targetId) return ancestorId === targetId;
    return findNode(anc, targetId) !== null;
}

function insertNode(root, targetId, position, newNode) {
    if (!root || !newNode) return false;
    var target = findNode(root, targetId);
    if (!target) {
        if (!Array.isArray(root.children)) root.children = [];
        root.children.push(newNode);
        return true;
    }
    var pos = position || "inside";
    if (pos === "inside" && isFrameNode(target)) {
        if (!Array.isArray(target.children)) target.children = [];
        target.children.push(newNode);
        return true;
    }
    var parentInfo = findParent(root, targetId);
    if (!parentInfo) {
        if (!Array.isArray(root.children)) root.children = [];
        root.children.push(newNode);
        return true;
    }
    var idx = pos === "before" ? parentInfo.index : parentInfo.index + 1;
    parentInfo.parent.children.splice(idx, 0, newNode);
    return true;
}

function removeNode(root, id) {
    if (!root || !id || root.id === id) return null;
    var info = findParent(root, id);
    if (!info) return null;
    var removed = info.parent.children.splice(info.index, 1);
    return removed.length > 0 ? removed[0] : null;
}

function moveNode(root, dragId, targetId, position) {
    if (!root || !dragId || !targetId || dragId === targetId || dragId === root.id) return false;
    if (isDescendant(root, dragId, targetId)) return false;
    var removed = removeNode(root, dragId);
    if (!removed) return false;
    var ok = insertNode(root, targetId, position, removed);
    if (!ok) {
        root.children.push(removed);
        return false;
    }
    return true;
}

function moveSibling(root, id, delta) {
    var info = findParent(root, id);
    if (!info) return false;
    var arr = info.parent.children;
    var nextIdx = info.index + delta;
    if (nextIdx < 0 || nextIdx >= arr.length) return false;
    var item = arr.splice(info.index, 1)[0];
    arr.splice(nextIdx, 0, item);
    return true;
}

function _rekeyTree(node) {
    var copy = cloneDeep(node);
    copy.id = genId(copy.kind === "custom" ? "cst" : (copy.kind === "frame" ? "frm" : "cmp"));
    if (Array.isArray(copy.children)) {
        copy.children = copy.children.map(_rekeyTree);
    }
    return copy;
}

function duplicateNode(root, id) {
    var info = findParent(root, id);
    if (!info) return null;
    var orig = info.parent.children[info.index];
    var dup = _rekeyTree(orig);
    dup.name = (orig.name || orig.type) + " Copy";
    info.parent.children.splice(info.index + 1, 0, dup);
    return dup;
}

function flattenTree(root, collapsedMap) {
    var out = [];
    var cmap = collapsedMap || {};
    function walk(node, depth) {
        if (!node) return;
        var isFrame = isFrameNode(node);
        var kids = node.children || [];
        var collapsed = Boolean(cmap[node.id]);
        out.push({
            node: node,
            depth: depth,
            isFrame: isFrame,
            hasChildren: kids.length > 0,
            collapsed: collapsed
        });
        if (isFrame && !collapsed) {
            for (var i = 0; i < kids.length; ++i) {
                walk(kids[i], depth + 1);
            }
        }
    }
    walk(root, 0);
    return out;
}

var TWO_WAY_CONTROL_TYPES = {
    toggle: true,
    checkbox: true,
    slider: true,
    dropdown: true,
    multiSelect: true,
    segmentTab: true,
    inputField: true
};

function extractStateRefs(text) {
    var s = String(text || "");
    if (s.indexOf("state.") === -1) return [];
    var re = /\{\{\s*state\.([a-zA-Z0-9_.-]+)\s*\}\}/g;
    var found = [];
    var seen = {};
    var m;
    while ((m = re.exec(s)) !== null) {
        var key = m[1].split(".")[0];
        if (key && !seen[key]) {
            seen[key] = true;
            found.push(key);
        }
    }
    return found;
}

// Analyzes every state variable's usages (reads, writes, two-way bindings)
// and state-to-state data flows across all pages of a Pailabs project.
function analyzeStateUsage(project) {
    var byKey = {};
    var declaredOrder = [];
    var declaredSet = {};
    var flows = [];
    var missingKeys = [];
    var missingSet = {};
    var totalRefs = 0;

    function ensureBucket(key) {
        if (!byKey[key]) {
            byKey[key] = {
                key: key,
                declared: Boolean(declaredSet[key]),
                uses: [],
                reads: 0,
                writes: 0
            };
        }
        if (!declaredSet[key] && !missingSet[key]) {
            missingSet[key] = true;
            missingKeys.push(key);
        }
        return byKey[key];
    }

    function addUse(key, entry) {
        var bucket = ensureBucket(key);
        bucket.uses.push(entry);
        if (entry.mode === "read" || entry.mode === "two-way") bucket.reads += 1;
        if (entry.mode === "write" || entry.mode === "two-way") bucket.writes += 1;
        totalRefs += 1;
    }

    var stateList = (project && Array.isArray(project.state)) ? project.state : [];
    for (var si = 0; si < stateList.length; ++si) {
        var st = stateList[si];
        if (!st || !st.key) continue;
        declaredSet[st.key] = true;
        declaredOrder.push(st.key);
        byKey[st.key] = {
            key: st.key,
            declared: true,
            uses: [],
            reads: 0,
            writes: 0
        };
    }

    var pages = (project && Array.isArray(project.pages)) ? project.pages : [];
    for (var pi = 0; pi < pages.length; ++pi) {
        var page = pages[pi];
        if (!page || !page.root) continue;
        var pageTitle = String(page.title || page.id || "Page");
        var pageId = String(page.id || "");

        function walk(node) {
            if (!node) return;
            var nodeId = String(node.id || "");
            var nodeName = String(node.name || node.type || "Node");
            var nodeType = String(node.type || "");
            var bindings = node.bindings || {};
            var boundKeys = [];
            var propKeys = Object.keys(bindings);

            for (var bi = 0; bi < propKeys.length; ++bi) {
                var propKey = propKeys[bi];
                var stateKey = String(bindings[propKey] || "").trim();
                if (!stateKey) continue;
                var isTwoWay = Boolean(TWO_WAY_CONTROL_TYPES[nodeType]);
                boundKeys.push(stateKey);
                addUse(stateKey, {
                    pageId: pageId,
                    pageTitle: pageTitle,
                    nodeId: nodeId,
                    nodeName: nodeName,
                    nodeType: nodeType,
                    mode: isTwoWay ? "two-way" : "read",
                    source: "binding",
                    detail: isTwoWay
                        ? ("Connected to \"" + propKey + "\" (updates when changed)")
                        : ("Displayed in \"" + propKey + "\"")
                });
            }

            // Scan {{state.key}} references inside node props
            var props = node.props || {};
            var pNames = Object.keys(props);
            for (var pni = 0; pni < pNames.length; ++pni) {
                var pn = pNames[pni];
                var val = props[pn];
                if (typeof val !== "string" && !Array.isArray(val)) continue;
                var refs = extractStateRefs(Array.isArray(val) ? val.join(" ") : val);
                for (var ri = 0; ri < refs.length; ++ri) {
                    addUse(refs[ri], {
                        pageId: pageId,
                        pageTitle: pageTitle,
                        nodeId: nodeId,
                        nodeName: nodeName,
                        nodeType: nodeType,
                        mode: "read",
                        source: "template",
                        detail: "Shown in \"" + pn + "\" as {{state." + refs[ri] + "}}"
                    });
                }
            }

            // Scan events & actions for reads, writes, and state-to-state exchanges
            var events = node.events || {};
            var evNames = Object.keys(events);
            for (var ei = 0; ei < evNames.length; ++ei) {
                var evName = evNames[ei];
                var actions = Array.isArray(events[evName]) ? events[evName] : [];
                for (var ai = 0; ai < actions.length; ++ai) {
                    var act = actions[ai];
                    if (!act || typeof act !== "object") continue;
                    var actType = String(act.type || "");
                    var actRefs = [];
                    var actFields = ["command", "argsText", "text", "title", "value", "path"];
                    for (var fi = 0; fi < actFields.length; ++fi) {
                        var fv = act[actFields[fi]];
                        if (typeof fv === "string") {
                            var found = extractStateRefs(fv);
                            for (var fri = 0; fri < found.length; ++fri) {
                                if (actRefs.indexOf(found[fri]) === -1) actRefs.push(found[fri]);
                            }
                        }
                    }
                    if (Array.isArray(act.args)) {
                        var argFound = extractStateRefs(act.args.join(" "));
                        for (var afi = 0; afi < argFound.length; ++afi) {
                            if (actRefs.indexOf(argFound[afi]) === -1) actRefs.push(argFound[afi]);
                        }
                    }

                    for (var r2 = 0; r2 < actRefs.length; ++r2) {
                        addUse(actRefs[r2], {
                            pageId: pageId,
                            pageTitle: pageTitle,
                            nodeId: nodeId,
                            nodeName: nodeName,
                            nodeType: nodeType,
                            mode: "read",
                            source: "action",
                            detail: "Read by " + actType + " on " + evName
                        });
                    }

                    var targetState = "";
                    var actionLabel = actType;
                    if (actType === "run_cli") {
                        targetState = String(act.targetState || "").trim();
                        actionLabel = "Run CLI (" + (String(act.command || "cmd").trim() || "cmd") + ")";
                    } else if (actType === "set_state") {
                        targetState = String(act.key || "").trim();
                        actionLabel = "Set State";
                    }

                    if (targetState) {
                        addUse(targetState, {
                            pageId: pageId,
                            pageTitle: pageTitle,
                            nodeId: nodeId,
                            nodeName: nodeName,
                            nodeType: nodeType,
                            mode: "write",
                            source: "action",
                            detail: "Updated by " + actionLabel + " on " + evName
                        });

                        // Determine source states feeding this target state
                        var sources = actRefs.slice();
                        for (var bki = 0; bki < boundKeys.length; ++bki) {
                            if (sources.indexOf(boundKeys[bki]) === -1) sources.push(boundKeys[bki]);
                        }
                        if (sources.length > 0) {
                            for (var srci = 0; srci < sources.length; ++srci) {
                                var srcKey = sources[srci];
                                flows.push({
                                    from: srcKey,
                                    to: targetState,
                                    via: actionLabel,
                                    eventName: evName,
                                    pageId: pageId,
                                    pageTitle: pageTitle,
                                    nodeId: nodeId,
                                    nodeName: nodeName,
                                    selfUpdate: srcKey === targetState,
                                    summary: srcKey === targetState
                                        ? ("When " + nodeName + " triggers " + evName + ", " + actionLabel + " refreshes \"" + targetState + "\".")
                                        : ("When " + nodeName + " triggers " + evName + ", \"" + srcKey + "\" feeds " + actionLabel + " and updates \"" + targetState + "\".")
                                });
                            }
                        } else {
                            flows.push({
                                from: "",
                                to: targetState,
                                via: actionLabel,
                                eventName: evName,
                                pageId: pageId,
                                pageTitle: pageTitle,
                                nodeId: nodeId,
                                nodeName: nodeName,
                                selfUpdate: false,
                                summary: "When " + nodeName + " triggers " + evName + ", " + actionLabel + " updates \"" + targetState + "\"."
                            });
                        }
                    }
                }
            }

            var kids = node.children || [];
            for (var ki = 0; ki < kids.length; ++ki) walk(kids[ki]);
        }

        walk(page.root);
    }

    return {
        byKey: byKey,
        declaredOrder: declaredOrder,
        missingKeys: missingKeys,
        flows: flows,
        totalRefs: totalRefs
    };
}
