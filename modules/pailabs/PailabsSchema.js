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

var SETTING_CONTROL_SET = {
    toggle: true,
    checkbox: true,
    slider: true,
    dropdown: true,
    multiSelect: true,
    segmentTab: true,
    inputField: true,
    button: true,
    progressBar: true
};

function isSettingControlType(type) {
    return Boolean(SETTING_CONTROL_SET[type]);
}

function getContainerAxis(node) {
    if (!node) return "vertical";
    var t = node.type;
    if (t === "row" || t === "split" || t === "settingRow") return "horizontal";
    if (t === "grid") return "grid";
    return "vertical";
}

function getNodeDepth(root, id, depth) {
    if (!root || !id) return -1;
    var d = depth || 0;
    if (root.id === id) return d;
    var kids = root.children || [];
    for (var i = 0; i < kids.length; ++i) {
        var found = getNodeDepth(kids[i], id, d + 1);
        if (found >= 0) return found;
    }
    return -1;
}

function _nodeLabel(node) {
    if (!node) return "";
    return String(node.name || node.type || "Node");
}

function createAutoWrapper(type, children) {
    var nameMap = {
        row: "Row",
        column: "Column",
        settingGroup: "Setting Group"
    };
    var node = createNode(type, {
        name: nameMap[type] || type,
        layout: {
            spacing: type === "settingGroup" ? 0 : 8,
            padding: 0,
            fillWidth: true,
            fillHeight: false
        },
        children: []
    });
    node.autoWrapped = true;
    node.children = Array.isArray(children) ? children.slice() : [];
    return node;
}

function createAutoSettingRow(ctrlNode) {
    var p = (ctrlNode && ctrlNode.props) ? ctrlNode.props : {};
    var title = String(p.text || p.label || (ctrlNode ? (ctrlNode.name || ctrlNode.type) : "Setting"));
    var iconName = String(p.iconName || "sliders");
    var row = createNode("settingRow", {
        name: title,
        props: {
            title: title,
            subtitle: "",
            iconName: iconName,
            showDivider: false,
            monoSubtitle: false
        },
        children: []
    });
    row.autoWrapped = true;
    row.children = ctrlNode ? [ctrlNode] : [];
    return row;
}

function syncSettingGroupDividers(root) {
    if (!root) return;
    var kids = root.children || [];
    if (root.type === "settingGroup") {
        var rowIdx = 0;
        for (var i = 0; i < kids.length; ++i) {
            var ch = kids[i];
            if (ch && ch.type === "settingRow") {
                if (!ch.props) ch.props = {};
                ch.props.showDivider = rowIdx > 0;
                rowIdx += 1;
            }
        }
    }
    for (var j = 0; j < kids.length; ++j) {
        syncSettingGroupDividers(kids[j]);
    }
}

function cleanupAutoWrappers(root) {
    if (!root || !Array.isArray(root.children)) {
        syncSettingGroupDividers(root);
        return 0;
    }
    var removed = 0;
    for (var i = root.children.length - 1; i >= 0; --i) {
        var ch = root.children[i];
        if (!ch) continue;
        removed += cleanupAutoWrappers(ch);
        if (!ch.autoWrapped) continue;
        var len = Array.isArray(ch.children) ? ch.children.length : 0;
        if (len === 0) {
            root.children.splice(i, 1);
            removed += 1;
        } else if (len === 1 && (ch.type === "row" || ch.type === "column")) {
            root.children.splice(i, 1, ch.children[0]);
            removed += 1;
        }
    }
    syncSettingGroupDividers(root);
    return removed;
}

function _sideLabel(side) {
    if (side === "left") return "Left of";
    if (side === "right") return "Right of";
    if (side === "top" || side === "before") return "Before";
    if (side === "bottom" || side === "after") return "After";
    return "Inside";
}

function planDrop(root, dragInfo, targetId, side) {
    if (!root || !dragInfo || !targetId) {
        return { valid: false, reason: "missing", badgeText: "No drop target", targetId: "", receiverId: "", previewMode: "invalid", side: side || "inside" };
    }
    var target = findNode(root, targetId);
    if (!target) {
        return { valid: false, reason: "missing", badgeText: "No drop target", targetId: "", receiverId: "", previewMode: "invalid", side: side || "inside" };
    }

    var isTreeDrag = dragInfo.kind === "tree";
    var isTreeSurface = dragInfo.surface === "tree";
    if (isTreeDrag) {
        if (!dragInfo.nodeId || dragInfo.nodeId === root.id) {
            return { valid: false, reason: "root", badgeText: "Cannot move page root", targetId: targetId, receiverId: targetId, previewMode: "invalid", side: side || "inside" };
        }
        if (isDescendant(root, dragInfo.nodeId, targetId)) {
            return { valid: false, reason: "cycle", badgeText: "Cannot drop inside itself", targetId: targetId, receiverId: targetId, previewMode: "invalid", side: side || "inside" };
        }
    }

    var draggedNode = isTreeDrag ? findNode(root, dragInfo.nodeId) : null;
    var incomingType = isTreeDrag ? (draggedNode ? String(draggedNode.type || "") : "") : String(dragInfo.type || "");
    var incomingIsCtrl = isSettingControlType(incomingType);
    var tInfo = findParent(root, targetId);
    var tParent = tInfo ? tInfo.parent : null;
    var tParentAxis = tParent ? getContainerAxis(tParent) : "vertical";
    var normSide = side || "inside";

    if (!isTreeSurface && tParent) {
        if (normSide === "before") normSide = tParentAxis === "horizontal" ? "left" : "top";
        else if (normSide === "after") normSide = tParentAxis === "horizontal" ? "right" : "bottom";
    }

    var isBefore = (normSide === "top" || normSide === "left" || normSide === "before");

    // Inside a Split pane with 2+ children -> route into left or right pane
    if (normSide === "inside" && target.type === "split" && Array.isArray(target.children) && target.children.length >= 2) {
        var paneIdx = (dragInfo.relX !== undefined && dragInfo.relX >= 0.5) ? 1 : 0;
        var paneNode = target.children[paneIdx];
        var paneName = paneIdx === 0 ? "Left" : "Right";
        return {
            valid: true,
            reason: "",
            actionKind: "route-split-pane",
            previewMode: "inside",
            targetId: paneNode.id,
            receiverId: paneNode.id,
            splitId: target.id,
            paneIndex: paneIdx,
            side: "inside",
            badgeText: "Into " + paneName + " Pane • " + _nodeLabel(target)
        };
    }

    // Inside SettingGroup
    if (normSide === "inside" && target.type === "settingGroup") {
        if (incomingIsCtrl) {
            return {
                valid: true,
                reason: "",
                actionKind: "wrap-setting-row",
                previewMode: "inside",
                targetId: target.id,
                receiverId: target.id,
                side: "inside",
                badgeText: "New Setting Row • in " + _nodeLabel(target)
            };
        }
        return {
            valid: true,
            reason: "",
            actionKind: "insert-inside",
            previewMode: "inside",
            targetId: target.id,
            receiverId: target.id,
            side: "inside",
            badgeText: "Inside " + _nodeLabel(target)
        };
    }

    // SettingRow only accepts inline controls/leaf components — never nest a SettingRow or another frame inside it
    if (normSide === "inside" && target.type === "settingRow" && (incomingType === "settingRow" || FRAME_TYPE_SET[incomingType])) {
        normSide = (dragInfo.relY !== undefined && dragInfo.relY < 0.5) ? "top" : "bottom";
        isBefore = (normSide === "top");
    }

    // Inside any Frame
    if (normSide === "inside" && isFrameNode(target)) {
        if (incomingType === "settingRow" && target.type !== "settingGroup") {
            return {
                valid: true,
                reason: "",
                actionKind: "wrap-setting-group",
                previewMode: "inside",
                targetId: target.id,
                receiverId: target.id,
                side: "inside",
                badgeText: "New Setting Group • in " + _nodeLabel(target)
            };
        }
        return {
            valid: true,
            reason: "",
            actionKind: "insert-inside",
            previewMode: "inside",
            targetId: target.id,
            receiverId: target.id,
            side: "inside",
            badgeText: (target.type === "settingRow" ? "Add into " : "Inside ") + _nodeLabel(target)
        };
    }

    // Fallback to root if no parent
    if (!tParent) {
        if (incomingType === "settingRow" && root.type !== "settingGroup") {
            return {
                valid: true,
                reason: "",
                actionKind: "wrap-setting-group",
                previewMode: "inside",
                targetId: root.id,
                receiverId: root.id,
                side: "inside",
                badgeText: "Wrap in Setting Group"
            };
        }
        return {
            valid: true,
            reason: "",
            actionKind: "insert-inside",
            previewMode: "inside",
            targetId: root.id,
            receiverId: root.id,
            side: "inside",
            badgeText: "Inside " + _nodeLabel(root)
        };
    }

    // Sibling drop inside a Split with 2+ children
    if (tParent.type === "split" && Array.isArray(tParent.children) && tParent.children.length >= 2) {
        if (normSide === "left" || normSide === "right") {
            var spIdx = tInfo.index;
            var spPane = spIdx === 0 ? "Left" : "Right";
            return {
                valid: true,
                reason: "",
                actionKind: "route-split-pane",
                previewMode: "inside",
                targetId: target.id,
                receiverId: target.id,
                splitId: tParent.id,
                paneIndex: spIdx,
                side: "inside",
                badgeText: "Into " + spPane + " Pane • " + _nodeLabel(tParent)
            };
        }
        if (!isTreeSurface && (normSide === "top" || normSide === "bottom")) {
            return {
                valid: true,
                reason: "",
                actionKind: "wrap-column",
                previewMode: "wrap-" + normSide,
                targetId: target.id,
                receiverId: tParent.id,
                side: normSide,
                badgeText: (normSide === "top" ? "Above " : "Below ") + _nodeLabel(target) + " • New Column"
            };
        }
    }

    // Sibling drop inside a SettingGroup
    if (tParent.type === "settingGroup") {
        if (target.type === "settingRow" && (normSide === "left" || normSide === "right") && incomingIsCtrl) {
            return {
                valid: true,
                reason: "",
                actionKind: "insert-inside",
                previewMode: "inside",
                targetId: target.id,
                receiverId: target.id,
                side: "inside",
                badgeText: "Add to " + _nodeLabel(target)
            };
        }
        if ((normSide === "top" || normSide === "bottom" || normSide === "before" || normSide === "after") && incomingIsCtrl) {
            return {
                valid: true,
                reason: "",
                actionKind: "wrap-setting-row",
                previewMode: "line-h",
                targetId: target.id,
                receiverId: tParent.id,
                side: normSide,
                badgeText: (isBefore ? "Before " : "After ") + _nodeLabel(target) + " • in " + _nodeLabel(tParent)
            };
        }
    }

    // Dropping a SettingRow outside a SettingGroup -> auto-wrap SettingGroup
    if (incomingType === "settingRow" && tParent.type !== "settingGroup") {
        var sgMode = (normSide === "left" || normSide === "right") ? ("wrap-" + normSide) : "line-h";
        return {
            valid: true,
            reason: "",
            actionKind: "wrap-setting-group",
            previewMode: sgMode,
            targetId: target.id,
            receiverId: tParent.id,
            side: normSide,
            badgeText: "New Setting Group • in " + _nodeLabel(tParent)
        };
    }

    // 2D Auto-Wrap Row (left/right inside vertical container on canvas)
    if (!isTreeSurface && tParentAxis === "vertical" && (normSide === "left" || normSide === "right")) {
        return {
            valid: true,
            reason: "",
            actionKind: "wrap-row",
            previewMode: "wrap-" + normSide,
            targetId: target.id,
            receiverId: tParent.id,
            side: normSide,
            badgeText: "Beside " + _nodeLabel(target) + " • New Row"
        };
    }

    // 2D Auto-Wrap Column (top/bottom inside horizontal container on canvas)
    if (!isTreeSurface && tParentAxis === "horizontal" && tParent.type !== "settingRow" && (normSide === "top" || normSide === "bottom")) {
        return {
            valid: true,
            reason: "",
            actionKind: "wrap-column",
            previewMode: "wrap-" + normSide,
            targetId: target.id,
            receiverId: tParent.id,
            side: normSide,
            badgeText: (normSide === "top" ? "Above " : "Below ") + _nodeLabel(target) + " • New Column"
        };
    }

    var isHorizLine = (normSide === "left" || normSide === "right") || (!isTreeSurface && (tParentAxis === "horizontal" || tParentAxis === "grid"));
    return {
        valid: true,
        reason: "",
        actionKind: "insert-sibling",
        previewMode: isHorizLine ? "line-v" : "line-h",
        targetId: target.id,
        receiverId: tParent.id,
        side: normSide,
        badgeText: _sideLabel(normSide) + " " + _nodeLabel(target) + " • in " + _nodeLabel(tParent)
    };
}

function applyPlannedDrop(root, dragInfo, plan, newNodeOrNull) {
    if (!root || !plan || !plan.valid) return null;
    var node = null;
    if (dragInfo && dragInfo.kind === "tree") {
        node = removeNode(root, dragInfo.nodeId);
    } else {
        node = newNodeOrNull || null;
    }
    if (!node) return null;

    var toInsert = node;
    if (plan.actionKind === "wrap-setting-row" && node.type !== "settingRow") {
        toInsert = createAutoSettingRow(node);
    } else if (plan.actionKind === "wrap-setting-group" && node.type === "settingRow") {
        toInsert = createAutoWrapper("settingGroup", [node]);
    }

    if (plan.actionKind === "route-split-pane") {
        var splitNode = findNode(root, plan.splitId);
        if (splitNode && Array.isArray(splitNode.children) && splitNode.children[plan.paneIndex]) {
            var pane = splitNode.children[plan.paneIndex];
            if (isFrameNode(pane)) {
                if (!Array.isArray(pane.children)) pane.children = [];
                pane.children.push(toInsert);
            } else {
                var col = createAutoWrapper("column", [pane, toInsert]);
                splitNode.children[plan.paneIndex] = col;
            }
        }
    } else if (plan.actionKind === "insert-inside" || ((plan.actionKind === "wrap-setting-row" || plan.actionKind === "wrap-setting-group") && plan.side === "inside")) {
        var receiver = findNode(root, plan.targetId);
        if (receiver && isFrameNode(receiver)) {
            if (!Array.isArray(receiver.children)) receiver.children = [];
            receiver.children.push(toInsert);
        } else {
            if (!Array.isArray(root.children)) root.children = [];
            root.children.push(toInsert);
        }
    } else if (plan.actionKind === "wrap-row") {
        var rInfo = findParent(root, plan.targetId);
        if (rInfo) {
            var rTarget = rInfo.parent.children[rInfo.index];
            var rPair = plan.side === "left" ? [toInsert, rTarget] : [rTarget, toInsert];
            rInfo.parent.children.splice(rInfo.index, 1, createAutoWrapper("row", rPair));
        } else {
            root.children.push(toInsert);
        }
    } else if (plan.actionKind === "wrap-column") {
        var cInfo = findParent(root, plan.targetId);
        if (cInfo) {
            var cTarget = cInfo.parent.children[cInfo.index];
            var cPair = plan.side === "top" ? [toInsert, cTarget] : [cTarget, toInsert];
            cInfo.parent.children.splice(cInfo.index, 1, createAutoWrapper("column", cPair));
        } else {
            root.children.push(toInsert);
        }
    } else {
        var sInfo = findParent(root, plan.targetId);
        if (sInfo) {
            var before = (plan.side === "top" || plan.side === "left" || plan.side === "before");
            var idx = before ? sInfo.index : sInfo.index + 1;
            sInfo.parent.children.splice(idx, 0, toInsert);
        } else {
            if (!Array.isArray(root.children)) root.children = [];
            root.children.push(toInsert);
        }
    }

    cleanupAutoWrappers(root);
    return node.id;
}

function wrapNode(root, nodeId, wrapperType) {
    if (!root || !nodeId || nodeId === root.id) return null;
    var info = findParent(root, nodeId);
    if (!info) return null;
    var orig = info.parent.children[info.index];
    var wrapper = createNode(wrapperType, {
        layout: {
            spacing: wrapperType === "settingGroup" ? 0 : (wrapperType === "card" ? 8 : 8),
            padding: wrapperType === "card" ? 14 : 0,
            fillWidth: true,
            fillHeight: false
        },
        children: []
    });
    wrapper.autoWrapped = false;
    wrapper.children = [orig];
    info.parent.children.splice(info.index, 1, wrapper);
    syncSettingGroupDividers(root);
    return wrapper.id;
}

function unwrapFrame(root, frameId) {
    if (!root || !frameId || frameId === root.id) return false;
    var info = findParent(root, frameId);
    if (!info) return false;
    var frame = info.parent.children[info.index];
    if (!isFrameNode(frame) || !Array.isArray(frame.children) || frame.children.length === 0) return false;
    var args = [info.index, 1].concat(frame.children);
    Array.prototype.splice.apply(info.parent.children, args);
    cleanupAutoWrappers(root);
    return true;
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
