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
    { type: "split", label: "Split Pane", icon: "layout", desc: "Two-column split layout" },
    { type: "tabView", label: "Tab View", icon: "layers", desc: "Segmented tabs with per-tab layouts" }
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
    { type: "segmentTab", label: "Segmented Control", icon: "layout", desc: "Sliding multi-option selector" },
    { type: "inputField", label: "Input Field", icon: "terminal", desc: "Single-line text input" },
    { type: "checkbox", label: "Checkbox", icon: "check", desc: "Compact toggle checkbox" }
];

var PRESETS = [
    { id: "page_header", label: "Page Header", icon: "pen", desc: "Title + subtitle + action button" },
    { id: "settings_group", label: "Settings Group", icon: "settings", desc: "Card with Toggle and Slider rows" },
    { id: "preset_grid", label: "Preset Card Grid", icon: "grid", desc: "3-column LargeButton cards" },
    { id: "quick_hub", label: "Quick Hub 2×2", icon: "layers", desc: "2×2 HubCard navigation grid" },
    { id: "cli_runner", label: "CLI Command Runner", icon: "terminal", desc: "Input + Run button + mono output" },
    { id: "action_bar", label: "Form Action Bar", icon: "check", desc: "Right-aligned Cancel & Primary" },
    { id: "hero_quick_grid", label: "Hero + 3-Col Cards", icon: "home", desc: "Heading, 3-col cards & toggle group" },
    { id: "hub_stack_list", label: "Hub Link Stack", icon: "list", desc: "Label + stacked nav cards with pills" },
    { id: "hub_pair_row", label: "2-Col Link Row", icon: "external-link", desc: "Label + 2-col compact shortcut cards" },
    { id: "tabbed_group_view", label: "Tabbed Group View", icon: "layout", desc: "Heading + SegmentTab + grouped controls" },
    { id: "dropdown_stack_group", label: "Dropdown Stack Group", icon: "chevron-right", desc: "Grouped dropdown rows & trailing toggle" },
    { id: "mixer_slider_group", label: "Device & Slider Group", icon: "sliders", desc: "Dropdown, sliders & mute toggle rows" },
    { id: "preset4_dropdown_adv", label: "4-Col Cards + Advanced", icon: "grid", desc: "4-col cards, dropdowns & extra sliders" },
    { id: "slider_seg_toggles", label: "Slider, Mode & Toggles", icon: "sliders", desc: "Slider, SegmentTab & toggle switches" },
    { id: "preset3_progress_card", label: "3-Col Cards + Bar", icon: "gauge", desc: "3-col mode cards & progress card" },
    { id: "toggle_group_adv", label: "Toggles + Advanced Tune", icon: "sparkles", desc: "Toggle rows with collapsed slider panel" },
    { id: "status_action_card", label: "Status Banner + Progress", icon: "bolt", desc: "Icon status card, CTA, bar & options" },
    { id: "dual_action_groups", label: "Dual Action Groups", icon: "archive", desc: "Two grouped sections with row buttons" },
    { id: "usage_bars_cleanup", label: "Usage Bars + Actions", icon: "hard-drive", desc: "Stacked progress bars & action rows" },
    { id: "preset4_toggles_adv", label: "4-Col Cards + Toggles", icon: "grid", desc: "4-col cards, toggles & collapsed tuning" },
    { id: "preset3_toggle_dropdown", label: "3-Col Cards + Options", icon: "layers", desc: "3-col cards, toggle & dropdown row" },
    { id: "toggle_active_list", label: "Toggle + Active List", icon: "list", desc: "Master toggle, active card & item list" },
    { id: "toggles_input_apply", label: "Toggles + Inline Input", icon: "link", desc: "Grouped toggles with input & apply bar" },
    { id: "preset3_chips_group", label: "3-Col Cards + Chips", icon: "check", desc: "3-col cards, toggle & multi-select chips" },
    { id: "preset3_device_card", label: "3-Col Cards + Item Card", icon: "square-rounded", desc: "3-col cards, dual-action card & toggle" },
    { id: "preset3_featured_toggle", label: "3-Col Selector + Toggle", icon: "palette", desc: "3-col choice cards & single toggle row" },
    { id: "copy_apply_input_card", label: "Code Share Input Card", icon: "copy", desc: "Description, mono input, copy & apply" },
    { id: "triple_slider_group", label: "Triple Slider Group", icon: "sliders", desc: "Three grouped numeric range sliders" },
    { id: "media_card_schedule", label: "Preview Card + Tabs", icon: "image", desc: "Item card, SegmentTab & schedule rows" },
    { id: "search_key_list", label: "Search + Mono List", icon: "search", desc: "Search field + mono-subtitle action rows" },
    { id: "seg_sliders_group", label: "Modes & Dual Sliders", icon: "grid-gap", desc: "SegmentTabs paired with dual slider rows" },
    { id: "header_btn_ctrl_group", label: "Label CTA + Controls", icon: "layout", desc: "Section CTA row + tab, slider & dropdown" },
    { id: "key_value_spec_group", label: "Key-Value Info Group", icon: "info", desc: "Mono info rows + collapsed detail group" },
    { id: "status_card_grid", label: "2×2 Metric Card Grid", icon: "activity", desc: "2-col icon cards with mono status text" },
    { id: "warning_confirm_card", label: "Warning Confirm Card", icon: "alert-triangle", desc: "Alert card with Cancel & danger button" },
    { id: "sidebar_split_layout", label: "Sidebar + Main Split", icon: "layout", desc: "Two-pane nav sidebar & content workspace" }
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
    { value: "api_clear_status", label: "Clear Island Status" },
    { value: "api_split_pill", label: "Island Split Pill" },
    { value: "api_progress", label: "Island Progress Ring" },
    { value: "api_clear_progress", label: "Clear Progress Ring" },
    { value: "api_confirm", label: "Confirm Dialog" },
    { value: "api_clipboard", label: "Copy to Clipboard" },
    { value: "api_sound", label: "Play Sound Effect" },
    { value: "api_open_module", label: "Open Module" },
    { value: "api_close_module", label: "Close Module" },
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
    tabView: ["onSelected"],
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
    if (!node || node.kind === "custom") return [];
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
    if (type === "tabView") return { tabs: ["Tab 1", "Tab 2", "Tab 3"], activeTab: "Tab 1", accentThumb: false };
    return {};
}

function tabOptionValue(opt) {
    if (opt !== null && typeof opt === "object") {
        if (opt.value !== undefined) return String(opt.value);
        if (opt.label !== undefined) return String(opt.label);
        return "";
    }
    return String(opt === undefined || opt === null ? "" : opt);
}

function tabOptionLabel(opt) {
    if (opt !== null && typeof opt === "object") {
        if (opt.label !== undefined) return String(opt.label);
        if (opt.value !== undefined) return String(opt.value);
        return "";
    }
    return String(opt === undefined || opt === null ? "" : opt);
}

function syncTabViewChildren(node, tabs) {
    if (!node || node.type !== "tabView") return;
    var list = Array.isArray(tabs) && tabs.length > 0 ? tabs : ["Tab 1"];
    var existing = Array.isArray(node.children) ? node.children : [];
    var next = [];
    var vals = [];
    for (var i = 0; i < list.length; ++i) {
        var label = tabOptionLabel(list[i]) || ("Tab " + (i + 1));
        var val = tabOptionValue(list[i]) || label;
        vals.push(val);
        if (i < existing.length && existing[i]) {
            existing[i].name = label;
            next.push(existing[i]);
        } else {
            next.push(createNode("column", {
                name: label,
                layout: { spacing: 10, padding: 0, fillWidth: true, fillHeight: false }
            }));
        }
    }
    node.children = next;
    if (!node.props) node.props = {};
    node.props.tabs = list;
    if (vals.indexOf(String(node.props.activeTab || "")) === -1) {
        node.props.activeTab = vals[0];
    }
}

function convertSegmentTabToTabView(node) {
    if (!node || node.type !== "segmentTab") return;
    var p = node.props || {};
    var opts = Array.isArray(p.options) && p.options.length > 0 ? cloneDeep(p.options) : ["Tab 1", "Tab 2", "Tab 3"];
    var cur = p.currentValue !== undefined ? String(p.currentValue) : tabOptionValue(opts[0]);
    node.kind = "frame";
    node.type = "tabView";
    if (!node.name || node.name === "Segment Tab" || node.name === "Segmented Control") node.name = "Tab View";
    node.props = {
        tabs: opts,
        activeTab: cur,
        accentThumb: Boolean(p.accentThumb)
    };
    if (!node.layout) node.layout = {};
    node.layout.fillWidth = true;
    if (node.layout.spacing === undefined) node.layout.spacing = 12;
    if (node.bindings && node.bindings.currentValue) {
        node.bindings.activeTab = node.bindings.currentValue;
        delete node.bindings.currentValue;
    }
    node.children = [];
    syncTabViewChildren(node, opts);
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

    var node = {
        id: ex.id || genId(isCustom ? "cst" : (isFrame ? "frm" : "cmp")),
        kind: isCustom ? "custom" : (isFrame ? "frame" : "component"),
        type: type,
        name: label,
        hidden: false,
        layout: Object.assign({
            spacing: (type === "column" || type === "card" || type === "scroll" || type === "tabView") ? 12 : 8,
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
    if (ex.visibleWhen) node.visibleWhen = cloneDeep(ex.visibleWhen);
    if (ex.contextHover) node.contextHover = cloneDeep(ex.contextHover);
    if (type === "tabView") {
        syncTabViewChildren(node, node.props.tabs);
    }
    return node;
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
    if (presetId === "hero_quick_grid") {
        return createNode("column", {
            name: "Hero + 3-Col Cards",
            layout: { spacing: 12, padding: 0, fillWidth: true, fillHeight: false },
            children: [
                createNode("column", {
                    name: "Hero Header",
                    layout: { spacing: 2, padding: 0, fillWidth: true, fillHeight: false },
                    children: [
                        createNode("heading", { props: { text: "Workspace", fontSize: 20 } }),
                        createNode("text", { props: { text: "Quick access to featured sections and controls.", fontSize: 12, tone: "sub" } })
                    ]
                }),
                createNode("sectionLabel", { props: { text: "Featured" } }),
                createNode("grid", {
                    name: "Featured Grid",
                    props: { columns: 3 },
                    layout: { spacing: 10, padding: 0, fillWidth: true, fillHeight: false },
                    children: [
                        createNode("largeButton", { props: { title: "Card A", subtitle: "Summary • Meta", iconName: "layers", active: false } }),
                        createNode("largeButton", { props: { title: "Card B", subtitle: "Selected", iconName: "sparkles", active: true } }),
                        createNode("largeButton", { props: { title: "Card C", subtitle: "72% • Active", iconName: "bolt", active: false } })
                    ]
                }),
                createNode("sectionLabel", { props: { text: "Quick Controls" } }),
                createNode("settingGroup", {
                    children: [
                        createNode("settingRow", {
                            props: { title: "Option One", subtitle: "Brief description of this toggle", iconName: "sliders", showDivider: false },
                            children: [createNode("toggle", { props: { checked: true } })]
                        }),
                        createNode("settingRow", {
                            props: { title: "Option Two", subtitle: "Secondary behavior switch", iconName: "check", showDivider: true },
                            children: [createNode("toggle", { props: { checked: false } })]
                        })
                    ]
                })
            ]
        });
    }
    if (presetId === "hub_stack_list") {
        return createNode("column", {
            name: "Hub Link Stack",
            layout: { spacing: 8, padding: 0, fillWidth: true, fillHeight: false },
            children: [
                createNode("sectionLabel", { props: { text: "Categories" } }),
                createNode("hubCard", { props: { title: "Section One", subtitle: "Short description for this view", pillText: "12 items", iconName: "layers" } }),
                createNode("hubCard", { props: { title: "Section Two", subtitle: "Short description for this view", pillText: "Active", iconName: "activity" } }),
                createNode("hubCard", { props: { title: "Section Three", subtitle: "Short description for this view", pillText: "Default", iconName: "sliders" } }),
                createNode("hubCard", { props: { title: "Section Four", subtitle: "Short description for this view", pillText: "48% used", iconName: "folder" } })
            ]
        });
    }
    if (presetId === "hub_pair_row") {
        return createNode("column", {
            name: "2-Col Link Row",
            layout: { spacing: 8, padding: 0, fillWidth: true, fillHeight: false },
            children: [
                createNode("sectionLabel", { props: { text: "Related" } }),
                createNode("grid", {
                    props: { columns: 2 },
                    layout: { spacing: 10, padding: 0, fillWidth: true, fillHeight: false },
                    children: [
                        createNode("hubCard", { props: { title: "Link One", subtitle: "Open related section", pillText: "42", iconName: "external-link" } }),
                        createNode("hubCard", { props: { title: "Link Two", subtitle: "Open related section", pillText: "New", iconName: "layers" } })
                    ]
                })
            ]
        });
    }
    if (presetId === "tabbed_group_view") {
        return createNode("column", {
            name: "Tabbed Group View",
            layout: { spacing: 12, padding: 0, fillWidth: true, fillHeight: false },
            children: [
                createNode("heading", { props: { text: "Section Title", fontSize: 20 } }),
                createNode("tabView", {
                    name: "Tab View",
                    props: { tabs: ["General", "Appearance", "Advanced"], activeTab: "General", accentThumb: false },
                    children: [
                        createNode("column", {
                            name: "General",
                            children: [
                                createNode("settingGroup", {
                                    children: [
                                        createNode("settingRow", {
                                            props: { title: "Selection", subtitle: "Choose one option from the menu", iconName: "list", showDivider: false },
                                            children: [createNode("dropdown", { props: { options: ["Option A", "Option B", "Option C"], currentValue: "Option A" } })]
                                        }),
                                        createNode("settingRow", {
                                            props: { title: "Alignment", subtitle: "Switch between two modes", iconName: "layout", showDivider: true },
                                            children: [createNode("segmentTab", { props: { options: ["Left", "Right"], currentValue: "Left", accentThumb: false } })]
                                        })
                                    ]
                                })
                            ]
                        }),
                        createNode("column", {
                            name: "Appearance",
                            children: [
                                createNode("settingGroup", {
                                    children: [
                                        createNode("settingRow", {
                                            props: { title: "Compact Mode", subtitle: "Reduce spacing between rows", iconName: "sliders", showDivider: false },
                                            children: [createNode("toggle", { props: { checked: false } })]
                                        }),
                                        createNode("settingRow", {
                                            props: { title: "Scale", subtitle: "Adjust interface density", iconName: "sliders", showDivider: true },
                                            children: [createNode("slider", { props: { from: 50, to: 150, stepSize: 10, value: 100, unit: "%" } })]
                                        })
                                    ]
                                })
                            ]
                        }),
                        createNode("column", {
                            name: "Advanced",
                            children: [
                                createNode("settingGroup", {
                                    children: [
                                        createNode("settingRow", {
                                            props: { title: "Debug Logging", subtitle: "Capture detailed diagnostic output", iconName: "terminal", showDivider: false },
                                            children: [createNode("toggle", { props: { checked: false } })]
                                        })
                                    ]
                                })
                            ]
                        })
                    ]
                })
            ]
        });
    }
    if (presetId === "dropdown_stack_group") {
        return createNode("column", {
            name: "Dropdown Stack Group",
            layout: { spacing: 12, padding: 0, fillWidth: true, fillHeight: false },
            children: [
                createNode("sectionLabel", { props: { text: "Configuration" } }),
                createNode("settingGroup", {
                    children: [
                        createNode("settingRow", {
                            props: { title: "Primary Choice", subtitle: "Preset A • Value 01", iconName: "layers", showDivider: false, monoSubtitle: true },
                            children: [createNode("dropdown", { props: { options: ["Option A", "Option B", "Option C"], currentValue: "Option A" } })]
                        }),
                        createNode("settingRow", {
                            props: { title: "Scale Factor", subtitle: "Adjust relative multiplier", iconName: "maximize", showDivider: true },
                            children: [createNode("dropdown", { props: { options: ["1.0x", "1.25x", "1.5x", "2.0x"], currentValue: "1.0x" } })]
                        }),
                        createNode("settingRow", {
                            props: { title: "Interval", subtitle: "Sampling or update frequency", iconName: "activity", showDivider: true },
                            children: [createNode("dropdown", { props: { options: ["Low", "Medium", "High"], currentValue: "Medium" } })]
                        }),
                        createNode("settingRow", {
                            props: { title: "Extra Mode", subtitle: "Toggle optional behavior", iconName: "sparkles", showDivider: true },
                            children: [createNode("toggle", { props: { checked: false } })]
                        })
                    ]
                })
            ]
        });
    }
    if (presetId === "mixer_slider_group") {
        return createNode("column", {
            name: "Device & Slider Group",
            layout: { spacing: 12, padding: 0, fillWidth: true, fillHeight: false },
            children: [
                createNode("sectionLabel", { props: { text: "Levels" } }),
                createNode("settingGroup", {
                    children: [
                        createNode("settingRow", {
                            props: { title: "Target", subtitle: "Active source or channel", iconName: "list", showDivider: false },
                            children: [createNode("dropdown", { props: { options: ["Channel A", "Channel B", "Channel C"], currentValue: "Channel A" } })]
                        }),
                        createNode("settingRow", {
                            props: { title: "Primary Level", subtitle: "Main range control", iconName: "sliders", showDivider: true },
                            children: [createNode("slider", { props: { from: 0, to: 100, stepSize: 2, value: 72, unit: "%" } })]
                        }),
                        createNode("settingRow", {
                            props: { title: "Bypass", subtitle: "Temporarily disable output", iconName: "minus", showDivider: true },
                            children: [createNode("toggle", { props: { checked: false } })]
                        }),
                        createNode("settingRow", {
                            props: { title: "Secondary Level", subtitle: "Balance or offset control", iconName: "sliders", showDivider: true },
                            children: [createNode("slider", { props: { from: 0, to: 100, stepSize: 2, value: 64, unit: "%" } })]
                        })
                    ]
                })
            ]
        });
    }
    if (presetId === "preset4_dropdown_adv") {
        return createNode("column", {
            name: "4-Col Cards + Advanced",
            layout: { spacing: 12, padding: 0, fillWidth: true, fillHeight: false },
            children: [
                createNode("sectionLabel", { props: { text: "Profiles" } }),
                createNode("grid", {
                    props: { columns: 4 },
                    layout: { spacing: 8, padding: 0, fillWidth: true, fillHeight: false },
                    children: [
                        createNode("largeButton", { props: { title: "Fast", subtitle: "Low delay", iconName: "bolt", active: false } }),
                        createNode("largeButton", { props: { title: "Balanced", subtitle: "Default", iconName: "sliders", active: true } }),
                        createNode("largeButton", { props: { title: "Calm", subtitle: "Low rate", iconName: "moon", active: false } }),
                        createNode("largeButton", { props: { title: "Custom", subtitle: "Manual", iconName: "edit", active: false } })
                    ]
                }),
                createNode("settingGroup", {
                    children: [
                        createNode("settingRow", {
                            props: { title: "Mode", subtitle: "Primary selection value", iconName: "list", showDivider: false },
                            children: [createNode("dropdown", { props: { options: ["Alpha", "Beta", "Gamma", "Delta"], currentValue: "Alpha" } })]
                        }),
                        createNode("settingRow", {
                            props: { title: "Variant", subtitle: "Secondary option value", iconName: "globe", showDivider: true },
                            children: [createNode("dropdown", { props: { options: ["Standard", "Compact", "Wide"], currentValue: "Standard" } })]
                        })
                    ]
                }),
                createNode("advancedSection", {
                    props: { title: "Fine Tuning", subtitle: "Additional numeric thresholds", expanded: false },
                    children: [
                        createNode("settingGroup", {
                            children: [
                                createNode("settingRow", {
                                    props: { title: "Delay", subtitle: "Wait before action starts", iconName: "clock", showDivider: false },
                                    children: [createNode("slider", { props: { from: 100, to: 800, stepSize: 10, value: 250, unit: "ms" } })]
                                }),
                                createNode("settingRow", {
                                    props: { title: "Rate", subtitle: "Items processed per second", iconName: "activity", showDivider: true },
                                    children: [createNode("slider", { props: { from: 10, to: 80, stepSize: 1, value: 35, unit: "/s" } })]
                                })
                            ]
                        })
                    ]
                })
            ]
        });
    }
    if (presetId === "slider_seg_toggles") {
        return createNode("column", {
            name: "Slider, Mode & Toggles",
            layout: { spacing: 12, padding: 0, fillWidth: true, fillHeight: false },
            children: [
                createNode("sectionLabel", { props: { text: "Behavior" } }),
                createNode("settingGroup", {
                    children: [
                        createNode("settingRow", {
                            props: { title: "Sensitivity", subtitle: "Adjust response scaling", iconName: "sliders", showDivider: false },
                            children: [createNode("slider", { props: { from: -100, to: 100, stepSize: 5, value: 0, unit: "%" } })]
                        }),
                        createNode("settingRow", {
                            props: { title: "Curve Mode", subtitle: "Choose linear or adaptive response", iconName: "activity", showDivider: true },
                            children: [createNode("segmentTab", { props: { options: ["Flat", "Adaptive"], currentValue: "Flat", accentThumb: false } })]
                        }),
                        createNode("settingRow", {
                            props: { title: "Option A", subtitle: "Enable first behavior flag", iconName: "circle-dot", showDivider: true },
                            children: [createNode("toggle", { props: { checked: true } })]
                        }),
                        createNode("settingRow", {
                            props: { title: "Option B", subtitle: "Enable second behavior flag", iconName: "circle-dot", showDivider: true },
                            children: [createNode("toggle", { props: { checked: true } })]
                        }),
                        createNode("settingRow", {
                            props: { title: "Option C", subtitle: "Enable third behavior flag", iconName: "circle-dot", showDivider: true },
                            children: [createNode("toggle", { props: { checked: true } })]
                        })
                    ]
                })
            ]
        });
    }
    if (presetId === "preset3_progress_card") {
        return createNode("column", {
            name: "3-Col Cards + Bar",
            layout: { spacing: 12, padding: 0, fillWidth: true, fillHeight: false },
            children: [
                createNode("sectionLabel", { props: { text: "Mode" } }),
                createNode("grid", {
                    props: { columns: 3 },
                    layout: { spacing: 10, padding: 0, fillWidth: true, fillHeight: false },
                    children: [
                        createNode("largeButton", { props: { title: "Eco", subtitle: "Low usage", iconName: "moon", active: false } }),
                        createNode("largeButton", { props: { title: "Balanced", subtitle: "Auto scaling", iconName: "gauge", active: true } }),
                        createNode("largeButton", { props: { title: "Boost", subtitle: "Max speed", iconName: "bolt", active: false } })
                    ]
                }),
                createNode("card", {
                    layout: { spacing: 8, padding: 14, fillWidth: true, fillHeight: false },
                    children: [
                        createNode("progressBar", { props: { label: "Capacity", value: 0.84, tone: "accent", showPercent: true } }),
                        createNode("text", { props: { text: "Status • 84% remaining", fontSize: 11, mono: true, tone: "muted" } })
                    ]
                })
            ]
        });
    }
    if (presetId === "toggle_group_adv") {
        return createNode("column", {
            name: "Toggles + Advanced Tune",
            layout: { spacing: 12, padding: 0, fillWidth: true, fillHeight: false },
            children: [
                createNode("sectionLabel", { props: { text: "Options" } }),
                createNode("settingGroup", {
                    children: [
                        createNode("settingRow", {
                            props: { title: "First Switch", subtitle: "Toggle primary behavior on or off", iconName: "sliders", showDivider: false },
                            children: [createNode("toggle", { props: { checked: false } })]
                        }),
                        createNode("settingRow", {
                            props: { title: "Second Switch", subtitle: "Enable enhanced visual effects", iconName: "sparkles", showDivider: true },
                            children: [createNode("toggle", { props: { checked: true } })]
                        }),
                        createNode("settingRow", {
                            props: { title: "Third Switch", subtitle: "Use lightweight fallback mode", iconName: "contrast", showDivider: true },
                            children: [createNode("toggle", { props: { checked: false } })]
                        })
                    ]
                }),
                createNode("advancedSection", {
                    props: { title: "Advanced Parameters", subtitle: "Optional raw multiplier", expanded: false },
                    children: [
                        createNode("settingGroup", {
                            children: [
                                createNode("settingRow", {
                                    props: { title: "Scale Factor", subtitle: "Global multiplier value", iconName: "gauge", showDivider: false },
                                    children: [createNode("slider", { props: { from: 25, to: 200, stepSize: 5, value: 100, unit: "%" } })]
                                })
                            ]
                        })
                    ]
                })
            ]
        });
    }
    if (presetId === "status_action_card") {
        return createNode("column", {
            name: "Status Banner + Progress",
            layout: { spacing: 12, padding: 0, fillWidth: true, fillHeight: false },
            children: [
                createNode("card", {
                    layout: { spacing: 10, padding: 14, fillWidth: true, fillHeight: false },
                    children: [
                        createNode("row", {
                            layout: { spacing: 10, padding: 0, fillWidth: true, fillHeight: false },
                            children: [
                                createNode("icon", { props: { iconName: "check", iconSize: 22 } }),
                                createNode("column", {
                                    layout: { spacing: 2, padding: 0, fillWidth: true, fillHeight: false },
                                    children: [
                                        createNode("text", { props: { text: "Everything looks good", fontSize: 14, tone: "primary" } }),
                                        createNode("text", { props: { text: "Last synced 12m ago • v1.0", fontSize: 11, mono: true, tone: "muted" } })
                                    ]
                                }),
                                createNode("button", { props: { text: "Refresh", iconName: "refresh", variant: "primary" } })
                            ]
                        }),
                        createNode("progressBar", { props: { label: "Progress", value: 1.0, tone: "accent", showPercent: true } })
                    ]
                }),
                createNode("settingGroup", {
                    children: [
                        createNode("settingRow", {
                            props: { title: "Channel", subtitle: "Select active source tier", iconName: "layers", showDivider: false },
                            children: [createNode("dropdown", { props: { options: ["Standard", "Preview", "Archive"], currentValue: "Standard" } })]
                        }),
                        createNode("settingRow", {
                            props: { title: "Auto Refresh", subtitle: "Run periodic check in background", iconName: "clock", showDivider: true },
                            children: [createNode("toggle", { props: { checked: true } })]
                        })
                    ]
                })
            ]
        });
    }
    if (presetId === "dual_action_groups") {
        return createNode("column", {
            name: "Dual Action Groups",
            layout: { spacing: 12, padding: 0, fillWidth: true, fillHeight: false },
            children: [
                createNode("sectionLabel", { props: { text: "Primary Actions" } }),
                createNode("settingGroup", {
                    children: [
                        createNode("settingRow", {
                            props: { title: "Create Item", subtitle: "Save a new entry to the list", iconName: "archive", showDivider: false },
                            children: [createNode("button", { props: { text: "Create", iconName: "plus", variant: "primary" } })]
                        }),
                        createNode("settingRow", {
                            props: { title: "Restore Latest", subtitle: "2026-12-26 09:30 • v1.2", iconName: "restore", showDivider: true, monoSubtitle: true },
                            children: [createNode("button", { props: { text: "Restore", variant: "secondary" } })]
                        })
                    ]
                }),
                createNode("sectionLabel", { props: { text: "Secondary Actions" } }),
                createNode("settingGroup", {
                    children: [
                        createNode("settingRow", {
                            props: { title: "Export Bundle", subtitle: "Save selected items to a file", iconName: "upload", showDivider: false },
                            children: [createNode("button", { props: { text: "Export", iconName: "download", variant: "secondary" } })]
                        })
                    ]
                })
            ]
        });
    }
    if (presetId === "usage_bars_cleanup") {
        return createNode("column", {
            name: "Usage Bars + Actions",
            layout: { spacing: 12, padding: 0, fillWidth: true, fillHeight: false },
            children: [
                createNode("sectionLabel", { props: { text: "Usage" } }),
                createNode("card", {
                    layout: { spacing: 10, padding: 14, fillWidth: true, fillHeight: false },
                    children: [
                        createNode("progressBar", { props: { label: "Primary Quota (240 / 512)", value: 0.47, tone: "accent", showPercent: true } }),
                        createNode("progressBar", { props: { label: "Temporary Files (6.4 GB)", value: 0.22, tone: "warn", showPercent: true } })
                    ]
                }),
                createNode("settingGroup", {
                    children: [
                        createNode("settingRow", {
                            props: { title: "Clear Temporary Items", subtitle: "Remove unused cached entries", iconName: "trash", showDivider: false },
                            children: [createNode("button", { props: { text: "Clear", variant: "danger" } })]
                        }),
                        createNode("settingRow", {
                            props: { title: "Archive Folder", subtitle: "Review older stored bundles", iconName: "folder", showDivider: true },
                            children: [createNode("button", { props: { text: "Inspect", variant: "secondary" } })]
                        })
                    ]
                })
            ]
        });
    }
    if (presetId === "preset4_toggles_adv") {
        return createNode("column", {
            name: "4-Col Cards + Toggles",
            layout: { spacing: 12, padding: 0, fillWidth: true, fillHeight: false },
            children: [
                createNode("sectionLabel", { props: { text: "Presets" } }),
                createNode("grid", {
                    props: { columns: 4 },
                    layout: { spacing: 8, padding: 0, fillWidth: true, fillHeight: false },
                    children: [
                        createNode("largeButton", { props: { title: "Tight", subtitle: "Low • 5px", iconName: "bolt", active: false } }),
                        createNode("largeButton", { props: { title: "Medium", subtitle: "Std • 8px", iconName: "sliders", active: true } }),
                        createNode("largeButton", { props: { title: "Wide", subtitle: "Soft • 12px", iconName: "moon", active: false } }),
                        createNode("largeButton", { props: { title: "Custom", subtitle: "Manual", iconName: "edit", active: false } })
                    ]
                }),
                createNode("settingGroup", {
                    children: [
                        createNode("settingRow", {
                            props: { title: "Feature A", subtitle: "Toggle primary behavior", iconName: "layout", showDivider: false },
                            children: [createNode("toggle", { props: { checked: true } })]
                        }),
                        createNode("settingRow", {
                            props: { title: "Feature B", subtitle: "Toggle secondary behavior", iconName: "maximize", showDivider: true },
                            children: [createNode("toggle", { props: { checked: true } })]
                        })
                    ]
                }),
                createNode("advancedSection", {
                    props: { title: "Thresholds & Spacing", subtitle: "Fine-tune numeric values", expanded: false },
                    children: [
                        createNode("settingGroup", {
                            children: [
                                createNode("settingRow", {
                                    props: { title: "Size", subtitle: "Base dimension in pixels", iconName: "move-vertical", showDivider: false },
                                    children: [createNode("slider", { props: { from: 16, to: 64, stepSize: 2, value: 36, unit: "px" } })]
                                }),
                                createNode("settingRow", {
                                    props: { title: "Threshold", subtitle: "Minimum trigger distance", iconName: "sliders", showDivider: true },
                                    children: [createNode("slider", { props: { from: 2, to: 20, stepSize: 1, value: 8, unit: "px" } })]
                                })
                            ]
                        })
                    ]
                })
            ]
        });
    }
    if (presetId === "preset3_toggle_dropdown") {
        return createNode("column", {
            name: "3-Col Cards + Options",
            layout: { spacing: 12, padding: 0, fillWidth: true, fillHeight: false },
            children: [
                createNode("sectionLabel", { props: { text: "Speed Profiles" } }),
                createNode("grid", {
                    props: { columns: 3 },
                    layout: { spacing: 10, padding: 0, fillWidth: true, fillHeight: false },
                    children: [
                        createNode("largeButton", { props: { title: "Slow", subtitle: "High precision", iconName: "sliders", active: false } }),
                        createNode("largeButton", { props: { title: "Standard", subtitle: "Balanced pace", iconName: "gauge", active: true } }),
                        createNode("largeButton", { props: { title: "Fast", subtitle: "Quick glide", iconName: "bolt", active: false } })
                    ]
                }),
                createNode("settingGroup", {
                    children: [
                        createNode("settingRow", {
                            props: { title: "Enable Mode", subtitle: "Activate this profile behavior", iconName: "check", showDivider: false },
                            children: [createNode("toggle", { props: { checked: false } })]
                        }),
                        createNode("settingRow", {
                            props: { title: "Easing Curve", subtitle: "Transition shape over time", iconName: "activity", showDivider: true },
                            children: [createNode("dropdown", { props: { options: ["Linear", "Ease In", "Spring"], currentValue: "Ease In" } })]
                        })
                    ]
                })
            ]
        });
    }
    if (presetId === "toggle_active_list") {
        return createNode("column", {
            name: "Toggle + Active List",
            layout: { spacing: 12, padding: 0, fillWidth: true, fillHeight: false },
            children: [
                createNode("settingGroup", {
                    children: [
                        createNode("settingRow", {
                            props: { title: "Enable Service", subtitle: "Turn active connection on or off", iconName: "bolt", showDivider: false },
                            children: [createNode("toggle", { props: { checked: true } })]
                        })
                    ]
                }),
                createNode("card", {
                    layout: { spacing: 8, padding: 14, fillWidth: true, fillHeight: false },
                    children: [
                        createNode("row", {
                            layout: { spacing: 10, padding: 0, fillWidth: true, fillHeight: false },
                            children: [
                                createNode("icon", { props: { iconName: "check", iconSize: 18 } }),
                                createNode("column", {
                                    layout: { spacing: 1, padding: 0, fillWidth: true, fillHeight: false },
                                    children: [
                                        createNode("text", { props: { text: "Active Item", fontSize: 13, tone: "primary" } }),
                                        createNode("text", { props: { text: "Connected • ID 1042", fontSize: 11, mono: true, tone: "muted" } })
                                    ]
                                }),
                                createNode("button", { props: { text: "Stop", variant: "danger" } })
                            ]
                        })
                    ]
                }),
                createNode("sectionLabel", { props: { text: "Available items" } }),
                createNode("settingGroup", {
                    children: [
                        createNode("settingRow", {
                            props: { title: "Item One", subtitle: "Tier A • Ready", iconName: "layers", showDivider: false, monoSubtitle: true },
                            children: [createNode("button", { props: { text: "Select", variant: "secondary" } })]
                        }),
                        createNode("settingRow", {
                            props: { title: "Item Two", subtitle: "Tier B • Idle", iconName: "layers", showDivider: true, monoSubtitle: true },
                            children: [createNode("button", { props: { text: "Select", variant: "secondary" } })]
                        })
                    ]
                })
            ]
        });
    }
    if (presetId === "toggles_input_apply") {
        return createNode("column", {
            name: "Toggles + Inline Input",
            layout: { spacing: 12, padding: 0, fillWidth: true, fillHeight: false },
            children: [
                createNode("sectionLabel", { props: { text: "ROUTING" } }),
                createNode("settingGroup", {
                    children: [
                        createNode("settingRow", {
                            props: { title: "Channel A", subtitle: "mode-a • Primary route", iconName: "shield", showDivider: false, monoSubtitle: true },
                            children: [createNode("toggle", { props: { checked: false } })]
                        }),
                        createNode("settingRow", {
                            props: { title: "Channel B", subtitle: "Secondary fallback route", iconName: "globe", showDivider: true },
                            children: [createNode("toggle", { props: { checked: true } })]
                        })
                    ]
                }),
                createNode("sectionLabel", { props: { text: "ENDPOINT" } }),
                createNode("row", {
                    layout: { spacing: 8, padding: 0, fillWidth: true, fillHeight: false },
                    children: [
                        createNode("inputField", { props: { placeholder: "Enter value or URL...", iconName: "link" }, layout: { fillWidth: true, fillHeight: false } }),
                        createNode("button", { props: { text: "Apply", variant: "primary" } })
                    ]
                })
            ]
        });
    }
    if (presetId === "preset3_chips_group") {
        return createNode("column", {
            name: "3-Col Cards + Chips",
            layout: { spacing: 12, padding: 0, fillWidth: true, fillHeight: false },
            children: [
                createNode("sectionLabel", { props: { text: "Presets" } }),
                createNode("grid", {
                    props: { columns: 3 },
                    layout: { spacing: 10, padding: 0, fillWidth: true, fillHeight: false },
                    children: [
                        createNode("largeButton", { props: { title: "Minimal", subtitle: "Basic fields", iconName: "minus", active: false } }),
                        createNode("largeButton", { props: { title: "Standard", subtitle: "Recommended", iconName: "sparkles", active: true } }),
                        createNode("largeButton", { props: { title: "Full", subtitle: "All fields", iconName: "activity", active: false } })
                    ]
                }),
                createNode("settingGroup", {
                    children: [
                        createNode("settingRow", {
                            props: { title: "Enable Sharing", subtitle: "Include selected tags in output", iconName: "check", showDivider: false },
                            children: [createNode("toggle", { props: { checked: true } })]
                        }),
                        createNode("settingRow", {
                            props: { title: "Visible Tags", subtitle: "Pick multiple items below", iconName: "eye", showDivider: true },
                            children: [createNode("multiSelect", { props: { options: ["Tag A", "Tag B", "Tag C", "Tag D"], mode: "chips", selectedValues: ["Tag A", "Tag B"] } })]
                        })
                    ]
                })
            ]
        });
    }
    if (presetId === "preset3_device_card") {
        return createNode("column", {
            name: "3-Col Cards + Item Card",
            layout: { spacing: 12, padding: 0, fillWidth: true, fillHeight: false },
            children: [
                createNode("sectionLabel", { props: { text: "Quick Modes" } }),
                createNode("grid", {
                    props: { columns: 3 },
                    layout: { spacing: 8, padding: 0, fillWidth: true, fillHeight: false },
                    children: [
                        createNode("largeButton", { props: { title: "Sync All", subtitle: "Full updates", iconName: "refresh", active: true } }),
                        createNode("largeButton", { props: { title: "Quiet", subtitle: "Essential only", iconName: "bell-off", active: false } }),
                        createNode("largeButton", { props: { title: "Paused", subtitle: "Manual", iconName: "close", active: false } })
                    ]
                }),
                createNode("card", {
                    layout: { spacing: 8, padding: 14, fillWidth: true, fillHeight: false },
                    children: [
                        createNode("row", {
                            layout: { spacing: 10, padding: 0, fillWidth: true, fillHeight: false },
                            children: [
                                createNode("icon", { props: { iconName: "square-rounded", iconSize: 18 } }),
                                createNode("column", {
                                    layout: { spacing: 1, padding: 0, fillWidth: true, fillHeight: false },
                                    children: [
                                        createNode("text", { props: { text: "Target Item", fontSize: 13, tone: "primary" } }),
                                        createNode("text", { props: { text: "Ready • 78% quota", fontSize: 11, mono: true, tone: "muted" } })
                                    ]
                                }),
                                createNode("button", { props: { text: "Test", iconName: "bell", variant: "secondary" } }),
                                createNode("button", { props: { text: "Send", iconName: "upload", variant: "primary" } })
                            ]
                        })
                    ]
                }),
                createNode("settingGroup", {
                    children: [
                        createNode("settingRow", {
                            props: { title: "Auto Dispatch", subtitle: "Process dropped items immediately", iconName: "upload", showDivider: false },
                            children: [createNode("toggle", { props: { checked: true } })]
                        })
                    ]
                })
            ]
        });
    }
    if (presetId === "preset3_featured_toggle") {
        return createNode("column", {
            name: "3-Col Selector + Toggle",
            layout: { spacing: 12, padding: 0, fillWidth: true, fillHeight: false },
            children: [
                createNode("sectionLabel", { props: { text: "Style" } }),
                createNode("grid", {
                    props: { columns: 3 },
                    layout: { spacing: 10, padding: 0, fillWidth: true, fillHeight: false },
                    children: [
                        createNode("largeButton", { props: { title: "Option A", subtitle: "Default style", iconName: "circle", active: true } }),
                        createNode("largeButton", { props: { title: "Option B", subtitle: "Alternate style", iconName: "sparkles", active: false } }),
                        createNode("largeButton", { props: { title: "Option C", subtitle: "Minimal style", iconName: "layers", active: false } })
                    ]
                }),
                createNode("settingGroup", {
                    children: [
                        createNode("settingRow", {
                            props: { title: "Automatic Mode", subtitle: "Adapt selection dynamically", iconName: "palette", showDivider: false },
                            children: [createNode("toggle", { props: { checked: false } })]
                        })
                    ]
                })
            ]
        });
    }
    if (presetId === "copy_apply_input_card") {
        return createNode("column", {
            name: "Code Share Input Card",
            layout: { spacing: 8, padding: 0, fillWidth: true, fillHeight: false },
            children: [
                createNode("sectionLabel", { props: { text: "Share Token" } }),
                createNode("card", {
                    layout: { spacing: 8, padding: 14, fillWidth: true, fillHeight: false },
                    children: [
                        createNode("text", { props: { text: "Copy or paste a share code to import a saved configuration.", fontSize: 12, tone: "sub" } }),
                        createNode("row", {
                            layout: { spacing: 8, padding: 0, fillWidth: true, fillHeight: false },
                            children: [
                                createNode("inputField", { props: { placeholder: "token://v1/...", iconName: "code" }, layout: { fillWidth: true, fillHeight: false } }),
                                createNode("button", { props: { text: "Copy", iconName: "copy", variant: "secondary" } }),
                                createNode("button", { props: { text: "Apply", iconName: "check", variant: "primary" } })
                            ]
                        })
                    ]
                })
            ]
        });
    }
    if (presetId === "triple_slider_group") {
        return createNode("column", {
            name: "Triple Slider Group",
            layout: { spacing: 12, padding: 0, fillWidth: true, fillHeight: false },
            children: [
                createNode("sectionLabel", { props: { text: "Parameters" } }),
                createNode("settingGroup", {
                    children: [
                        createNode("settingRow", {
                            props: { title: "Value A", subtitle: "First numeric range control", iconName: "sliders", showDivider: false },
                            children: [createNode("slider", { props: { from: 0, to: 100, stepSize: 1, value: 40, unit: "px" } })]
                        }),
                        createNode("settingRow", {
                            props: { title: "Value B", subtitle: "Second numeric range control", iconName: "sliders", showDivider: true },
                            children: [createNode("slider", { props: { from: 0, to: 100, stepSize: 2, value: 80, unit: "%" } })]
                        }),
                        createNode("settingRow", {
                            props: { title: "Value C", subtitle: "Third numeric range control", iconName: "sliders", showDivider: true },
                            children: [createNode("slider", { props: { from: 0, to: 24, stepSize: 1, value: 10, unit: "x" } })]
                        })
                    ]
                })
            ]
        });
    }
    if (presetId === "media_card_schedule") {
        return createNode("column", {
            name: "Preview Card + Tabs",
            layout: { spacing: 12, padding: 0, fillWidth: true, fillHeight: false },
            children: [
                createNode("sectionLabel", { props: { text: "Preview" } }),
                createNode("card", {
                    layout: { spacing: 10, padding: 14, fillWidth: true, fillHeight: false },
                    children: [
                        createNode("row", {
                            layout: { spacing: 10, padding: 0, fillWidth: true, fillHeight: false },
                            children: [
                                createNode("icon", { props: { iconName: "image", iconSize: 22 } }),
                                createNode("column", {
                                    layout: { spacing: 1, padding: 0, fillWidth: true, fillHeight: false },
                                    children: [
                                        createNode("text", { props: { text: "sample-asset.png", fontSize: 13, mono: true, tone: "primary" } }),
                                        createNode("text", { props: { text: "1920×1080 • Ready", fontSize: 11, mono: true, tone: "muted" } })
                                    ]
                                }),
                                createNode("button", { props: { text: "Browse", iconName: "folder", variant: "secondary" } })
                            ]
                        }),
                        createNode("segmentTab", { props: { options: ["Mode A", "Mode B", "Mode C", "None"], currentValue: "Mode A", accentThumb: false } })
                    ]
                }),
                createNode("settingGroup", {
                    children: [
                        createNode("settingRow", {
                            props: { title: "Auto Cycle", subtitle: "Rotate active item on schedule", iconName: "refresh", showDivider: false },
                            children: [createNode("toggle", { props: { checked: false } })]
                        }),
                        createNode("settingRow", {
                            props: { title: "Interval", subtitle: "Delay between each switch", iconName: "clock", showDivider: true },
                            children: [createNode("slider", { props: { from: 5, to: 120, stepSize: 5, value: 30, unit: "m" } })]
                        })
                    ]
                })
            ]
        });
    }
    if (presetId === "search_key_list") {
        return createNode("column", {
            name: "Search + Mono List",
            layout: { spacing: 10, padding: 0, fillWidth: true, fillHeight: false },
            children: [
                createNode("inputField", { props: { placeholder: "Filter items...", iconName: "search" }, layout: { fillWidth: true, fillHeight: false } }),
                createNode("settingGroup", {
                    children: [
                        createNode("settingRow", {
                            props: { title: "Action One", subtitle: "KEY + A", iconName: "bolt", showDivider: false, monoSubtitle: true },
                            children: [createNode("button", { props: { text: "Edit", variant: "secondary" } })]
                        }),
                        createNode("settingRow", {
                            props: { title: "Action Two", subtitle: "KEY + B", iconName: "layers", showDivider: true, monoSubtitle: true },
                            children: [createNode("button", { props: { text: "Edit", variant: "secondary" } })]
                        }),
                        createNode("settingRow", {
                            props: { title: "Action Three", subtitle: "KEY + C", iconName: "check", showDivider: true, monoSubtitle: true },
                            children: [createNode("button", { props: { text: "Edit", variant: "secondary" } })]
                        })
                    ]
                })
            ]
        });
    }
    if (presetId === "seg_sliders_group") {
        return createNode("column", {
            name: "Modes & Dual Sliders",
            layout: { spacing: 12, padding: 0, fillWidth: true, fillHeight: false },
            children: [
                createNode("sectionLabel", { props: { text: "Arrangement" } }),
                createNode("settingGroup", {
                    children: [
                        createNode("settingRow", {
                            props: { title: "Mode", subtitle: "Choose active layout style", iconName: "layout", showDivider: false },
                            children: [createNode("segmentTab", { props: { options: ["Auto", "Fixed", "Free"], currentValue: "Auto", accentThumb: false } })]
                        }),
                        createNode("settingRow", {
                            props: { title: "Inner Size", subtitle: "Spacing between elements", iconName: "grid-gap", showDivider: true },
                            children: [createNode("slider", { props: { from: 0, to: 24, stepSize: 1, value: 8, unit: "px" } })]
                        }),
                        createNode("settingRow", {
                            props: { title: "Outer Size", subtitle: "Margin around container", iconName: "maximize", showDivider: true },
                            children: [createNode("slider", { props: { from: 0, to: 32, stepSize: 1, value: 12, unit: "px" } })]
                        }),
                        createNode("settingRow", {
                            props: { title: "Anchor", subtitle: "Primary edge placement", iconName: "move-vertical", showDivider: true },
                            children: [createNode("segmentTab", { props: { options: ["Start", "End"], currentValue: "Start", accentThumb: false } })]
                        })
                    ]
                })
            ]
        });
    }
    if (presetId === "header_btn_ctrl_group") {
        return createNode("column", {
            name: "Label CTA + Controls",
            layout: { spacing: 12, padding: 0, fillWidth: true, fillHeight: false },
            children: [
                createNode("row", {
                    layout: { spacing: 10, padding: 0, fillWidth: true, fillHeight: false },
                    children: [
                        createNode("sectionLabel", { props: { text: "Section" } }),
                        createNode("spacer", {}),
                        createNode("button", { props: { text: "Preview", iconName: "eye", variant: "secondary" } })
                    ]
                }),
                createNode("settingGroup", {
                    children: [
                        createNode("settingRow", {
                            props: { title: "Format", subtitle: "Toggle between two display styles", iconName: "clock", showDivider: false },
                            children: [createNode("segmentTab", { props: { options: ["Style A", "Style B"], currentValue: "Style A", accentThumb: false } })]
                        }),
                        createNode("settingRow", {
                            props: { title: "Strength", subtitle: "Adjust intensity level", iconName: "sliders", showDivider: true },
                            children: [createNode("slider", { props: { from: 0, to: 32, stepSize: 2, value: 16, unit: "px" } })]
                        }),
                        createNode("settingRow", {
                            props: { title: "Timeout", subtitle: "Delay before auto action", iconName: "clock", showDivider: true },
                            children: [createNode("dropdown", { props: { options: ["1 min", "5 min", "15 min", "Never"], currentValue: "5 min" } })]
                        })
                    ]
                })
            ]
        });
    }
    if (presetId === "key_value_spec_group") {
        return createNode("column", {
            name: "Key-Value Info Group",
            layout: { spacing: 12, padding: 0, fillWidth: true, fillHeight: false },
            children: [
                createNode("sectionLabel", { props: { text: "Summary" } }),
                createNode("settingGroup", {
                    children: [
                        createNode("settingRow", { props: { title: "Field One", subtitle: "Value A • 2026", iconName: "info", showDivider: false, monoSubtitle: true } }),
                        createNode("settingRow", { props: { title: "Field Two", subtitle: "Standard • Ready", iconName: "layers", showDivider: true, monoSubtitle: true } }),
                        createNode("settingRow", { props: { title: "Field Three", subtitle: "8 units • Active", iconName: "cpu", showDivider: true, monoSubtitle: true } }),
                        createNode("settingRow", { props: { title: "Field Four", subtitle: "6.2 / 16 • 38%", iconName: "activity", showDivider: true, monoSubtitle: true } })
                    ]
                }),
                createNode("advancedSection", {
                    props: { title: "Additional Details", subtitle: "Expand to view extra metadata", expanded: false },
                    children: [
                        createNode("settingGroup", {
                            children: [
                                createNode("settingRow", { props: { title: "Build ID", subtitle: "rel-2026.12", iconName: "terminal", showDivider: false, monoSubtitle: true } }),
                                createNode("settingRow", { props: { title: "Profile", subtitle: "Default", iconName: "layers", showDivider: true, monoSubtitle: true } })
                            ]
                        })
                    ]
                })
            ]
        });
    }
    if (presetId === "status_card_grid") {
        return createNode("column", {
            name: "2×2 Metric Card Grid",
            layout: { spacing: 8, padding: 0, fillWidth: true, fillHeight: false },
            children: [
                createNode("sectionLabel", { props: { text: "Metrics" } }),
                createNode("grid", {
                    props: { columns: 2 },
                    layout: { spacing: 10, padding: 0, fillWidth: true, fillHeight: false },
                    children: [
                        createNode("card", {
                            layout: { spacing: 4, padding: 14, fillWidth: true, fillHeight: false },
                            children: [
                                createNode("row", {
                                    layout: { spacing: 8, padding: 0, fillWidth: true, fillHeight: false },
                                    children: [
                                        createNode("icon", { props: { iconName: "document", iconSize: 16 } }),
                                        createNode("text", { props: { text: "Metric One", fontSize: 13, tone: "primary" } })
                                    ]
                                }),
                                createNode("text", { props: { text: "Verified • No issues", fontSize: 11, mono: true, tone: "muted" } })
                            ]
                        }),
                        createNode("card", {
                            layout: { spacing: 4, padding: 14, fillWidth: true, fillHeight: false },
                            children: [
                                createNode("row", {
                                    layout: { spacing: 8, padding: 0, fillWidth: true, fillHeight: false },
                                    children: [
                                        createNode("icon", { props: { iconName: "layers", iconSize: 16 } }),
                                        createNode("text", { props: { text: "Metric Two", fontSize: 13, tone: "primary" } })
                                    ]
                                }),
                                createNode("text", { props: { text: "Connected • Ready", fontSize: 11, mono: true, tone: "muted" } })
                            ]
                        }),
                        createNode("card", {
                            layout: { spacing: 4, padding: 14, fillWidth: true, fillHeight: false },
                            children: [
                                createNode("row", {
                                    layout: { spacing: 8, padding: 0, fillWidth: true, fillHeight: false },
                                    children: [
                                        createNode("icon", { props: { iconName: "activity", iconSize: 16 } }),
                                        createNode("text", { props: { text: "Metric Three", fontSize: 13, tone: "primary" } })
                                    ]
                                }),
                                createNode("text", { props: { text: "Active • 12ms", fontSize: 11, mono: true, tone: "muted" } })
                            ]
                        }),
                        createNode("card", {
                            layout: { spacing: 4, padding: 14, fillWidth: true, fillHeight: false },
                            children: [
                                createNode("row", {
                                    layout: { spacing: 8, padding: 0, fillWidth: true, fillHeight: false },
                                    children: [
                                        createNode("icon", { props: { iconName: "gauge", iconSize: 16 } }),
                                        createNode("text", { props: { text: "Metric Four", fontSize: 13, tone: "primary" } })
                                    ]
                                }),
                                createNode("text", { props: { text: "46% • Nominal", fontSize: 11, mono: true, tone: "muted" } })
                            ]
                        })
                    ]
                })
            ]
        });
    }
    if (presetId === "warning_confirm_card") {
        return createNode("card", {
            name: "Warning Confirm Card",
            layout: { spacing: 10, padding: 14, fillWidth: true, fillHeight: false },
            children: [
                createNode("row", {
                    layout: { spacing: 10, padding: 0, fillWidth: true, fillHeight: false },
                    children: [
                        createNode("icon", { props: { iconName: "alert-triangle", iconSize: 20 } }),
                        createNode("column", {
                            layout: { spacing: 2, padding: 0, fillWidth: true, fillHeight: false },
                            children: [
                                createNode("text", { props: { text: "Delete Selected Item?", fontSize: 14, tone: "primary" } }),
                                createNode("text", { props: { text: "This action permanently removes the item and cannot be undone.", fontSize: 12, tone: "sub", wrap: true } })
                            ]
                        })
                    ]
                }),
                createNode("row", {
                    layout: { spacing: 8, padding: 0, fillWidth: true, fillHeight: false },
                    children: [
                        createNode("spacer", {}),
                        createNode("button", { props: { text: "Cancel", variant: "secondary" } }),
                        createNode("button", { props: { text: "Delete", iconName: "trash", variant: "danger" } })
                    ]
                })
            ]
        });
    }
    if (presetId === "sidebar_split_layout") {
        return createNode("split", {
            name: "Sidebar + Main Split",
            props: { splitRatio: 0.28 },
            layout: { spacing: 10, padding: 0, fillWidth: true, fillHeight: true },
            children: [
                createNode("column", {
                    name: "Sidebar Nav",
                    layout: { spacing: 6, padding: 8, fillWidth: true, fillHeight: true },
                    children: [
                        createNode("inputField", { props: { placeholder: "Filter...", iconName: "search" }, layout: { fillWidth: true, fillHeight: false } }),
                        createNode("button", { props: { text: "Overview", iconName: "home", variant: "secondary" }, layout: { fillWidth: true, fillHeight: false } }),
                        createNode("button", { props: { text: "Section A", iconName: "layers", variant: "subtle" }, layout: { fillWidth: true, fillHeight: false } }),
                        createNode("button", { props: { text: "Section B", iconName: "list", variant: "subtle" }, layout: { fillWidth: true, fillHeight: false } }),
                        createNode("button", { props: { text: "Section C", iconName: "activity", variant: "subtle" }, layout: { fillWidth: true, fillHeight: false } }),
                        createNode("button", { props: { text: "Section D", iconName: "info", variant: "subtle" }, layout: { fillWidth: true, fillHeight: false } })
                    ]
                }),
                createNode("column", {
                    name: "Workspace",
                    layout: { spacing: 12, padding: 8, fillWidth: true, fillHeight: true },
                    children: [
                        createNode("heading", { props: { text: "Overview", fontSize: 20 } }),
                        createNode("settingGroup", {
                            children: [
                                createNode("settingRow", {
                                    props: { title: "Enable Feature", subtitle: "Primary option row", iconName: "sliders", showDivider: false },
                                    children: [createNode("toggle", { props: { checked: true } })]
                                }),
                                createNode("settingRow", {
                                    props: { title: "Intensity", subtitle: "Adjust scaling factor", iconName: "gauge", showDivider: true },
                                    children: [createNode("slider", { props: { from: 0, to: 100, stepSize: 5, value: 60, unit: "%" } })]
                                })
                            ]
                        })
                    ]
                })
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

    // Inside a Tab View -> route into the active tab's panel
    if (normSide === "inside" && target.type === "tabView" && Array.isArray(target.children) && target.children.length > 0) {
        var tvTabs = (target.props && Array.isArray(target.props.tabs)) ? target.props.tabs : [];
        var tvVals = tvTabs.map(tabOptionValue);
        var tvCur = (target.props && target.props.activeTab !== undefined) ? String(target.props.activeTab) : (tvVals[0] || "");
        var tvIdx = tvVals.indexOf(tvCur);
        if (tvIdx < 0 || tvIdx >= target.children.length) tvIdx = 0;
        var tvPane = target.children[tvIdx];
        var tvName = (tvTabs[tvIdx] !== undefined ? tabOptionLabel(tvTabs[tvIdx]) : "") || _nodeLabel(tvPane);
        return {
            valid: true,
            reason: "",
            actionKind: "insert-inside",
            previewMode: "inside",
            targetId: tvPane.id,
            receiverId: tvPane.id,
            side: "inside",
            badgeText: "Into " + tvName + " • " + _nodeLabel(target)
        };
    }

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
    tabView: true,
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

            if (node.visibleWhen && node.visibleWhen.stateKey) {
                var vwKey = String(node.visibleWhen.stateKey).trim();
                if (vwKey) {
                    addUse(vwKey, {
                        pageId: pageId,
                        pageTitle: pageTitle,
                        nodeId: nodeId,
                        nodeName: nodeName,
                        nodeType: nodeType,
                        mode: "read",
                        source: "visibility",
                        detail: "Controls visibility (" + String(node.visibleWhen.op || "eq") + ")"
                    });
                }
            }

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
