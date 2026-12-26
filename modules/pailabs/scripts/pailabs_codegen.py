#!/usr/bin/env python3
"""Deterministic JSON -> pure QML module compiler for Pailabs."""

from __future__ import annotations

import json
import re
from typing import Any

RESERVED_MODULE_IDS = {
    "settings",
    "files",
    "software",
    "picker",
    "portal",
    "appchooser",
    "weather",
    "pailabs",
}

VALID_ID_RE = re.compile(r"^[a-z0-9][a-z0-9_-]{0,47}$")
VALID_IDENT_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")
VALID_COMPONENT_RE = re.compile(r"^[A-Z][A-Za-z0-9_]*$")
PROP_DECL_RE = re.compile(
    r"^\s*(?:required\s+)?property\s+(string|int|real|double|bool|color|var)\s+([A-Za-z_][A-Za-z0-9_]*)\s*(?::\s*(.*?))?\s*$"
)
HARDCODED_HEX_RE = re.compile(r"['\"](#(?:000000|ffffff|000|fff))['\"]", re.IGNORECASE)


def is_valid_module_id(module_id: str) -> bool:
    return bool(VALID_ID_RE.match(module_id or "")) and module_id not in RESERVED_MODULE_IDS


def validate_module_id(module_id: str) -> None:
    if not module_id or not VALID_ID_RE.match(module_id):
        raise ValueError(
            f"Invalid module id '{module_id}'. Use lowercase letters, digits, '-' or '_' (max 48 chars)."
        )
    if module_id in RESERVED_MODULE_IDS:
        raise ValueError(f"Module id '{module_id}' is reserved by Paithosh.")


def to_pascal_id(module_id: str) -> str:
    parts = [p for p in re.split(r"[^a-zA-Z0-9]+", module_id or "") if p]
    if not parts:
        return "App"
    out = "".join(p[0].upper() + p[1:] for p in parts)
    if not out[0].isalpha():
        out = "App" + out
    return out


def _qstr(value: Any) -> str:
    return json.dumps(str(value if value is not None else ""), ensure_ascii=False)


def _qval(value: Any) -> str:
    return json.dumps(value, ensure_ascii=False)


def _parse_default_literal(prop_type: str, raw: str) -> Any:
    s = raw.strip().rstrip(";")
    if not s:
        if prop_type == "bool":
            return False
        if prop_type in ("int", "real", "double"):
            return 0
        if prop_type == "string":
            return ""
        return None
    if prop_type == "bool":
        return s.lower() == "true"
    if prop_type == "int":
        try:
            return int(float(s))
        except ValueError:
            return 0
    if prop_type in ("real", "double"):
        try:
            return float(s)
        except ValueError:
            return 0.0
    if prop_type == "string":
        if (s.startswith('"') and s.endswith('"')) or (s.startswith("'") and s.endswith("'")):
            try:
                return json.loads(s) if s.startswith('"') else s[1:-1]
            except json.JSONDecodeError:
                return s[1:-1]
        return s
    return s


def parse_qml_properties(source: str) -> list[dict[str, Any]]:
    """Extract top-level property declarations from a QML component source string."""
    props: list[dict[str, Any]] = []
    seen: set[str] = set()
    depth = 0
    in_block_comment = False

    for raw_line in (source or "").splitlines():
        line = raw_line
        if in_block_comment:
            end_idx = line.find("*/")
            if end_idx == -1:
                continue
            line = line[end_idx + 2 :]
            in_block_comment = False

        # Strip single-line comments outside quotes crudely enough for top-level prop scanning
        stripped = line
        comment_pos = stripped.find("//")
        if comment_pos != -1 and '"' not in stripped[:comment_pos] and "'" not in stripped[:comment_pos]:
            stripped = stripped[:comment_pos]

        if "/*" in stripped:
            s_idx = stripped.find("/*")
            e_idx = stripped.find("*/", s_idx + 2)
            if e_idx == -1:
                stripped = stripped[:s_idx]
                in_block_comment = True
            else:
                stripped = stripped[:s_idx] + stripped[e_idx + 2 :]

        # Split statements when multiple declarations share one line (e.g. `Item { property int a: 1; property bool b: true }`)
        segments = re.split(r"([{};])", stripped)
        for seg in segments:
            if seg == "{":
                depth += 1
                continue
            if seg == "}":
                depth = max(0, depth - 1)
                continue
            if seg == ";":
                continue
            if depth == 1:
                m = PROP_DECL_RE.match(seg)
                if m:
                    ptype, pname, raw_default = m.group(1), m.group(2), m.group(3) or ""
                    if pname not in seen and VALID_IDENT_RE.match(pname):
                        seen.add(pname)
                        default_val = _parse_default_literal(ptype, raw_default)
                        props.append(
                            {
                                "name": pname,
                                "type": "real" if ptype == "double" else ptype,
                                "defaultValue": default_val,
                            }
                        )

    return props


def lint_custom_qml(source: str) -> list[str]:
    """Return non-fatal static lint warnings for custom Paithosh QML components."""
    warnings: list[str] = []
    text = source or ""
    if re.search(r"^\s*pragma\s+Singleton\b", text, re.MULTILINE):
        warnings.append("Avoid 'pragma Singleton' in custom components; modules must hot-unload cleanly.")
    if re.search(r"^\s*import\s+qs\.services\b", text, re.MULTILINE):
        warnings.append("Do not 'import qs.services' inside modules; accept 'api' as a property instead.")
    if HARDCODED_HEX_RE.search(text):
        warnings.append("Detected hardcoded #000000/#ffffff color; prefer Theme.text, Theme.accentFg, or Theme.pillBg.")
    if not text.strip():
        warnings.append("Component source is empty.")
    return warnings


def _state_default_map(state_items: list[dict[str, Any]]) -> dict[str, Any]:
    out: dict[str, Any] = {}
    for item in state_items:
        key = str(item.get("key") or "").strip()
        if not key or not VALID_IDENT_RE.match(key):
            continue
        stype = str(item.get("type") or "string")
        val = item.get("defaultValue")
        if stype == "bool":
            out[key] = bool(val)
        elif stype == "int":
            try:
                out[key] = int(float(val)) if val is not None and val != "" else 0
            except (TypeError, ValueError):
                out[key] = 0
        elif stype == "real":
            try:
                out[key] = float(val) if val is not None and val != "" else 0.0
            except (TypeError, ValueError):
                out[key] = 0.0
        elif stype == "array":
            out[key] = val if isinstance(val, list) else []
        elif stype == "object":
            out[key] = val if isinstance(val, dict) else {}
        else:
            out[key] = "" if val is None else str(val)
    return out


def _persist_keys(state_items: list[dict[str, Any]]) -> list[str]:
    keys: list[str] = []
    for item in state_items:
        key = str(item.get("key") or "").strip()
        if key and VALID_IDENT_RE.match(key) and bool(item.get("persist")):
            keys.append(key)
    return keys


def _generate_manifest(project: dict[str, Any], pascal: str) -> str:
    meta = project.get("meta") or {}
    island = project.get("island") or {}
    mod_id = str(meta.get("id") or "")
    manifest = {
        "id": mod_id,
        "name": str(meta.get("name") or mod_id),
        "version": str(meta.get("version") or "1.0.0"),
        "description": str(meta.get("description") or ""),
        "category": str(meta.get("category") or "Utilities"),
        "icon": str(meta.get("icon") or "layers"),
        "keywords": str(meta.get("keywords") or mod_id),
        "entryView": f"{pascal}View.qml",
        "entryService": f"{pascal}Service.qml",
        "allowBackground": bool(meta.get("allowBackground", island.get("allowBackground", False))),
        "island": {
            "attachable": bool(island.get("attachable", True)),
            "detachable": bool(island.get("detachable", True)),
            "preferredWidth": max(480, int(island.get("preferredWidth") or 920)),
            "preferredHeight": max(360, int(island.get("preferredHeight") or 626)),
        },
        "dependencies": [],
        "configFiles": [f"appconfig/{mod_id}/{mod_id}.json"],
    }
    return json.dumps(manifest, indent=2, ensure_ascii=False) + "\n"


def _generate_service(project: dict[str, Any]) -> str:
    state_items = project.get("state") or []
    defaults = _state_default_map(state_items)
    persist = _persist_keys(state_items)

    return f"""import QtQuick
import Quickshell
import Quickshell.Io

Scope {{
    id: root

    required property var api
    required property string moduleId
    required property string moduleDir

    readonly property var defaultState: ({_qval(defaults)})
    readonly property var persistKeys: {_qval(persist)}

    property var state: Object.assign({{}}, defaultState)
    property int stateRevision: 0
    property var _activeProcs: []
    property bool _configLoaded: false

    Component.onCompleted: {{
        if (persistKeys.length > 0 && api && typeof api.readConfig === "function") {{
            api.readConfig(moduleId, defaultState, function(cfg, ok) {{
                if (ok && cfg && typeof cfg === "object") {{
                    const next = Object.assign({{}}, root.state);
                    for (let i = 0; i < root.persistKeys.length; ++i) {{
                        const k = root.persistKeys[i];
                        if (cfg[k] !== undefined) next[k] = cfg[k];
                    }}
                    root.state = next;
                    root.stateRevision += 1;
                }}
                root._configLoaded = true;
            }});
        }} else {{
            _configLoaded = true;
        }}
    }}

    Component.onDestruction: {{
        const list = _activeProcs.slice();
        _activeProcs = [];
        for (let i = 0; i < list.length; ++i) {{
            const p = list[i];
            if (p) {{
                try {{ p.running = false; p.destroy(); }} catch (e) {{}}
            }}
        }}
        if (api && typeof api.cleanupModule === "function") {{
            api.cleanupModule(moduleId);
        }}
    }}

    function getState(key, fallbackVal) {{
        void stateRevision;
        if (!key) return fallbackVal;
        return state[key] !== undefined ? state[key] : fallbackVal;
    }}

    function _persistIfNeeded() {{
        if (!_configLoaded || persistKeys.length === 0 || !api || typeof api.writeConfig !== "function") return;
        const payload = {{}};
        for (let i = 0; i < persistKeys.length; ++i) {{
            const k = persistKeys[i];
            if (state[k] !== undefined) payload[k] = state[k];
        }}
        api.writeConfig(moduleId, payload);
    }}

    function setState(key, value) {{
        const k = String(key || "").trim();
        if (!k) return;
        const next = Object.assign({{}}, state);
        next[k] = value;
        state = next;
        stateRevision += 1;
        if (persistKeys.indexOf(k) !== -1) _persistIfNeeded();
    }}

    function mergeState(obj) {{
        if (!obj || typeof obj !== "object" || Array.isArray(obj)) return;
        const next = Object.assign({{}}, state);
        const keys = Object.keys(obj);
        let shouldPersist = false;
        for (let i = 0; i < keys.length; ++i) {{
            const k = keys[i];
            next[k] = obj[k];
            if (persistKeys.indexOf(k) !== -1) shouldPersist = true;
        }}
        state = next;
        stateRevision += 1;
        if (shouldPersist) _persistIfNeeded();
    }}

    function interpolate(template, eventVal) {{
        const backendDir = (moduleDir || "") + "/backend";
        const valStr = (eventVal === undefined || eventVal === null) ? "" : String(eventVal);
        return String(template || "").replace(/\\{{\\{{\\s*([^}}]+?)\\s*\\}}\\}}/g, function(_, expr) {{
            if (expr === "backendDir") return backendDir;
            if (expr === "moduleDir") return moduleDir || "";
            if (expr === "value") return valStr;
            if (expr.indexOf("state.") === 0) {{
                const key = expr.slice(6);
                const v = root.state[key];
                return (v === undefined || v === null) ? "" : String(v);
            }}
            return "";
        }});
    }}

    function _removeProc(proc) {{
        _activeProcs = _activeProcs.filter(function(item) {{ return item !== proc; }});
    }}

    function runCli(commandStr, argList, opts, eventVal) {{
        const cfg = (opts && typeof opts === "object") ? opts : {{}};
        const cmd = interpolate(commandStr, eventVal).trim();
        if (!cmd) return;
        const resolvedArgs = Array.isArray(argList)
            ? argList.map(function(a) {{ return interpolate(a, eventVal); }})
            : [];
        const loadingKey = String(cfg.loadingState || "").trim();
        const targetKey = String(cfg.targetState || "").trim();
        const parseMode = String(cfg.parseMode || "text");
        if (loadingKey) setState(loadingKey, true);

        const proc = Qt.createQmlObject(
            'import QtQuick; import Quickshell.Io; Process {{ id: p; ' +
            'property bool _exited: false; property int _code: -1; ' +
            'property bool _outDone: false; property bool _errDone: false; ' +
            'property string _outText: ""; property string _errText: ""; ' +
            'stdout: StdioCollector {{ onStreamFinished: {{ p._outText = text; p._outDone = true; }} }} ' +
            'stderr: StdioCollector {{ onStreamFinished: {{ p._errText = text; p._errDone = true; }} }} ' +
            '}}',
            root,
            "PailabsGeneratedCliProc"
        );
        if (!proc) {{
            if (loadingKey) setState(loadingKey, false);
            if (api && typeof api.notifyStatus === "function") api.notifyStatus("Failed to start command");
            return;
        }}
        proc.command = [cmd].concat(resolvedArgs);
        _activeProcs = _activeProcs.concat([proc]);

        let finished = false;
        const flushTimer = Qt.createQmlObject('import QtQuick; Timer {{ interval: 150; repeat: false }}', proc, "PailabsCliFlush");

        function tryFinish(force) {{
            if (finished || !proc._exited) return;
            if (!force && (!proc._outDone || !proc._errDone)) return;
            finished = true;
            if (flushTimer) flushTimer.stop();
            root._removeProc(proc);
            if (loadingKey) root.setState(loadingKey, false);

            const outText = String(proc._outText || "").replace(/\\s+$/, "");
            const errText = String(proc._errText || "").trim();
            if (proc._code === 0) {{
                if (parseMode === "json") {{
                    try {{
                        const parsed = JSON.parse(outText || "{{}}");
                        if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {{
                            root.mergeState(parsed);
                        }} else if (targetKey) {{
                            root.setState(targetKey, parsed);
                        }}
                    }} catch (e) {{
                        if (targetKey) root.setState(targetKey, outText);
                        if (api && typeof api.notifyStatus === "function") api.notifyStatus("Invalid JSON output");
                    }}
                }} else if (parseMode === "text" && targetKey) {{
                    root.setState(targetKey, outText);
                }}
            }} else {{
                const msg = errText || ("Command exited with code " + proc._code);
                if (targetKey && parseMode === "text") root.setState(targetKey, msg);
                if (api && typeof api.notifyStatus === "function") api.notifyStatus(msg);
            }}
            try {{ proc.destroy(); }} catch (e) {{}}
        }}

        proc.stdout.streamFinished.connect(function() {{ tryFinish(false); }});
        proc.stderr.streamFinished.connect(function() {{ tryFinish(false); }});
        if (flushTimer) flushTimer.triggered.connect(function() {{ tryFinish(true); }});
        proc.exited.connect(function(code) {{
            proc._exited = true;
            proc._code = code;
            if (proc._outDone && proc._errDone) tryFinish(false);
            else if (flushTimer) flushTimer.restart();
            else tryFinish(true);
        }});
        proc.running = true;
    }}
}}
"""


def _safe_prop(props: dict[str, Any], key: str, default: Any) -> Any:
    val = props.get(key)
    return default if val is None else val


def _expr_for_string(node: dict[str, Any], prop_key: str, default: str, binding_key: str | None = None) -> str:
    bindings = node.get("bindings") or {}
    props = node.get("props") or {}
    bkey = bindings.get(binding_key or prop_key)
    if isinstance(bkey, str) and bkey.strip():
        return f'String(root.stateVal({_qstr(bkey.strip())}, {_qstr(_safe_prop(props, prop_key, default))}))'
    raw = str(_safe_prop(props, prop_key, default))
    if "{{" in raw and "}}" in raw:
        return f'root.formatText({_qstr(raw)})'
    return _qstr(raw)


def _expr_for_bool(node: dict[str, Any], prop_key: str, default: bool, binding_key: str | None = None) -> str:
    bindings = node.get("bindings") or {}
    props = node.get("props") or {}
    bkey = bindings.get(binding_key or prop_key)
    if isinstance(bkey, str) and bkey.strip():
        return f'Boolean(root.stateVal({_qstr(bkey.strip())}, {"true" if bool(_safe_prop(props, prop_key, default)) else "false"}))'
    return "true" if bool(_safe_prop(props, prop_key, default)) else "false"


def _expr_for_num(node: dict[str, Any], prop_key: str, default: float, binding_key: str | None = None) -> str:
    bindings = node.get("bindings") or {}
    props = node.get("props") or {}
    bkey = bindings.get(binding_key or prop_key)
    try:
        fallback = float(_safe_prop(props, prop_key, default))
    except (TypeError, ValueError):
        fallback = float(default)
    if isinstance(bkey, str) and bkey.strip():
        return f'Number(root.stateVal({_qstr(bkey.strip())}, {fallback}))'
    return str(int(fallback)) if fallback.is_integer() else str(fallback)


SETTING_ROW_DEFAULT_WIDTHS = {
    "slider": 188,
    "dropdown": 156,
    "inputField": 184,
    "progressBar": 160,
}


def _emit_layout_attached(
    node: dict[str, Any],
    in_layout: bool,
    default_fill: bool = True,
    parent_type: str = "",
    child_index: int = 0,
    split_ratio: float = 0.5,
) -> list[str]:
    if not in_layout:
        return []
    layout = node.get("layout") or {}
    ntype = str(node.get("type") or "")
    kind = str(node.get("kind") or "component")
    lines: list[str] = []

    if parent_type == "settingRow":
        fill_w = False
    elif parent_type == "split" and child_index in (0, 1):
        fill_w = True
    else:
        fill_w = bool(layout.get("fillWidth", default_fill))

    fill_h = bool(layout.get("fillHeight", False))
    try:
        pref_w = int(layout.get("width", 0) or 0)
    except (TypeError, ValueError):
        pref_w = 0
    try:
        pref_h = int(layout.get("height", 0) or 0)
    except (TypeError, ValueError):
        pref_h = 0

    if fill_w:
        lines.append("Layout.fillWidth: true")
    if fill_h:
        lines.append("Layout.fillHeight: true")

    if pref_w > 0:
        lines.append(f"Layout.preferredWidth: {pref_w}")
    elif parent_type == "settingRow" and ntype in SETTING_ROW_DEFAULT_WIDTHS:
        lines.append(f"Layout.preferredWidth: {SETTING_ROW_DEFAULT_WIDTHS[ntype]}")
    elif parent_type == "split" and child_index in (0, 1):
        clamped = max(0.2, min(0.8, float(split_ratio or 0.5)))
        weight = clamped if child_index == 0 else (1.0 - clamped)
        lines.append("Layout.minimumWidth: 0")
        lines.append(f"Layout.preferredWidth: {max(100, int(round(weight * 1000)))}")
    elif parent_type == "row" and kind == "frame" and fill_w:
        lines.append("Layout.minimumWidth: 0")
        lines.append("Layout.preferredWidth: 1")

    if pref_h > 0:
        lines.append(f"Layout.preferredHeight: {pref_h}")

    align_h = str(layout.get("alignH") or "").strip()
    align_v = str(layout.get("alignV") or "").strip()
    align_flags: list[str] = []
    if align_h == "left":
        align_flags.append("Qt.AlignLeft")
    elif align_h == "center":
        align_flags.append("Qt.AlignHCenter")
    elif align_h == "right":
        align_flags.append("Qt.AlignRight")
    if align_v == "top":
        align_flags.append("Qt.AlignTop")
    elif align_v == "center":
        align_flags.append("Qt.AlignVCenter")
    elif align_v == "bottom":
        align_flags.append("Qt.AlignBottom")
    if align_flags:
        lines.append(f"Layout.alignment: {' | '.join(align_flags)}")
    return lines


def _actions_js(node: dict[str, Any], event_name: str, arg_expr: str = "null") -> str:
    events = node.get("events") or {}
    actions = events.get(event_name)
    if not isinstance(actions, list) or not actions:
        return ""
    return f"root.executeActions({_qval(actions)}, {arg_expr})"


def _visible_when_expr(node: dict[str, Any]) -> str:
    vw = node.get("visibleWhen")
    if not isinstance(vw, dict):
        return ""
    key = str(vw.get("stateKey") or "").strip()
    if not key:
        return ""
    op = str(vw.get("op") or "eq")
    if op == "truthy":
        return f"Boolean(root.stateVal({_qstr(key)}, false))"
    if op == "falsy":
        return f"!Boolean(root.stateVal({_qstr(key)}, false))"
    val = _qstr(vw.get("value", ""))
    cmp_op = "!==" if op == "neq" else "==="
    return f'String(root.stateVal({_qstr(key)}, "")) {cmp_op} {val}'


def _inject_visible(block: str, node: dict[str, Any], indent: int) -> str:
    vis_expr = _visible_when_expr(node)
    if not vis_expr or not block:
        return block
    brace = block.find("{")
    if brace == -1:
        return block
    if "\n" not in block:
        return block[: brace + 1] + f" visible: {vis_expr};" + block[brace + 1 :]
    return block[: brace + 1] + f"\n{' ' * (indent + 4)}visible: {vis_expr}" + block[brace + 1 :]


def _emit_context_hover(node: dict[str, Any], indent: int) -> str:
    ch = node.get("contextHover")
    if not isinstance(ch, dict) or not ch.get("enabled"):
        return ""
    pad = " " * indent
    inner = " " * (indent + 4)
    lines = [f"{pad}UI.ContextHover {{"]
    title = str(ch.get("title") or "").strip()
    desc = str(ch.get("description") or "").strip()
    media = str(ch.get("mediaSource") or "").strip()
    mtype = str(ch.get("mediaType") or "auto").strip()
    mheight = ch.get("mediaHeight")
    place = str(ch.get("placement") or "auto").strip()
    follow = bool(ch.get("followCursor", False))
    delay = ch.get("delayMs")
    details = ch.get("details")

    if title:
        lines.append(f"{inner}title: {_qstr(title)}")
    if desc:
        lines.append(f"{inner}description: {_qstr(desc)}")
    if media:
        lines.append(f"{inner}mediaSource: {_qstr(media)}")
    if mtype and mtype != "auto":
        lines.append(f"{inner}mediaType: {_qstr(mtype)}")
    if isinstance(mheight, (int, float)) and mheight > 0 and mheight != 140:
        lines.append(f"{inner}mediaHeight: {int(mheight)}")
    if place and place != "auto":
        lines.append(f"{inner}placement: {_qstr(place)}")
    if follow:
        lines.append(f"{inner}followCursor: true")
    if isinstance(delay, (int, float)) and int(delay) != 500:
        lines.append(f"{inner}delayMs: {max(0, int(delay))}")
    if isinstance(details, list) and len(details) > 0:
        clean_details = [
            {"label": str(d.get("label") or ""), "value": str(d.get("value") or "")}
            for d in details
            if isinstance(d, dict) and (str(d.get("label") or "").strip() or str(d.get("value") or "").strip())
        ]
        if clean_details:
            lines.append(f"{inner}details: {_qval(clean_details)}")
    lines.append(f"{pad}}}")
    return "\n".join(lines)


def _inject_context_hover(block: str, node: dict[str, Any], indent: int) -> str:
    ch_qml = _emit_context_hover(node, indent + 4)
    if not ch_qml or not block:
        return block
    close_idx = block.rfind("}")
    if close_idx == -1:
        return block
    if "\n" not in block:
        return block[:close_idx].rstrip() + "\n" + ch_qml + "\n" + (" " * indent) + "}"
    return block[:close_idx].rstrip() + "\n" + ch_qml + "\n" + (" " * indent) + "}"


def _emit_node(
    node: dict[str, Any],
    indent: int,
    in_layout: bool,
    custom_names: set[str],
    parent_type: str = "",
    child_index: int = 0,
    split_ratio: float = 0.5,
) -> str:
    raw = _emit_node_inner(node, indent, in_layout, custom_names, parent_type, child_index, split_ratio)
    raw = _inject_visible(raw, node, indent)
    return _inject_context_hover(raw, node, indent)


def _emit_node_inner(
    node: dict[str, Any],
    indent: int,
    in_layout: bool,
    custom_names: set[str],
    parent_type: str = "",
    child_index: int = 0,
    split_ratio: float = 0.5,
) -> str:
    pad = " " * indent
    kind = str(node.get("kind") or "component")
    ntype = str(node.get("type") or "")
    props = node.get("props") or {}
    layout = node.get("layout") or {}
    children = node.get("children") or []
    hidden = bool(node.get("hidden", False))
    bindings = node.get("bindings") or {}

    if hidden:
        return ""

    # Frame containers
    if kind == "frame":
        spacing = int(layout.get("spacing") if layout.get("spacing") is not None else 10)
        padding = int(layout.get("padding") if layout.get("padding") is not None else 0)
        child_blocks = [
            b
            for idx, c in enumerate(children)
            if (b := _emit_node(c, indent + 4, True, custom_names, parent_type=ntype, child_index=idx))
        ]
        joined_children = ("\n\n").join(child_blocks)

        if ntype == "column":
            la = _emit_layout_attached(node, in_layout, True, parent_type=parent_type, child_index=child_index, split_ratio=split_ratio)
            if padding > 0:
                la_str = "".join(f"\n{pad}    {line}" for line in la)
                inner_pad = " " * (indent + 8)
                inner = ("\n\n").join(
                    b
                    for idx, c in enumerate(children)
                    if (b := _emit_node(c, indent + 8, True, custom_names, parent_type=ntype, child_index=idx))
                )
                return (
                    f"{pad}Item {{{la_str}\n"
                    f"{pad}    implicitWidth: col_{_safe_id(node)}.implicitWidth + {padding * 2}\n"
                    f"{pad}    implicitHeight: col_{_safe_id(node)}.implicitHeight + {padding * 2}\n"
                    f"{pad}    ColumnLayout {{\n"
                    f"{inner_pad}id: col_{_safe_id(node)}\n"
                    f"{inner_pad}anchors.fill: parent\n"
                    f"{inner_pad}anchors.margins: {padding}\n"
                    f"{inner_pad}spacing: {spacing}\n"
                    f"{inner}\n"
                    f"{pad}    }}\n"
                    f"{pad}}}"
                )
            la_str = "".join(f"\n{pad}    {line}" for line in la)
            return f"{pad}ColumnLayout {{{la_str}\n{pad}    spacing: {spacing}\n{joined_children}\n{pad}}}"

        if ntype == "row":
            la = _emit_layout_attached(node, in_layout, True, parent_type=parent_type, child_index=child_index, split_ratio=split_ratio)
            la_str = "".join(f"\n{pad}    {line}" for line in la)
            if padding > 0:
                inner_pad = " " * (indent + 8)
                inner = ("\n\n").join(
                    b
                    for idx, c in enumerate(children)
                    if (b := _emit_node(c, indent + 8, True, custom_names, parent_type=ntype, child_index=idx))
                )
                return (
                    f"{pad}Item {{{la_str}\n"
                    f"{pad}    implicitWidth: row_{_safe_id(node)}.implicitWidth + {padding * 2}\n"
                    f"{pad}    implicitHeight: row_{_safe_id(node)}.implicitHeight + {padding * 2}\n"
                    f"{pad}    RowLayout {{\n"
                    f"{inner_pad}id: row_{_safe_id(node)}\n"
                    f"{inner_pad}anchors.fill: parent\n"
                    f"{inner_pad}anchors.margins: {padding}\n"
                    f"{inner_pad}spacing: {spacing}\n"
                    f"{inner}\n"
                    f"{pad}    }}\n"
                    f"{pad}}}"
                )
            return f"{pad}RowLayout {{{la_str}\n{pad}    spacing: {spacing}\n{joined_children}\n{pad}}}"

        if ntype == "grid":
            cols = max(1, int(props.get("columns") or 2))
            la = _emit_layout_attached(node, in_layout, True, parent_type=parent_type, child_index=child_index, split_ratio=split_ratio)
            la_str = "".join(f"\n{pad}    {line}" for line in la)
            return (
                f"{pad}GridLayout {{{la_str}\n"
                f"{pad}    columns: {cols}\n"
                f"{pad}    columnSpacing: {spacing}\n"
                f"{pad}    rowSpacing: {spacing}\n"
                f"{joined_children}\n"
                f"{pad}}}"
            )

        if ntype == "scroll":
            la = _emit_layout_attached(node, in_layout, True, parent_type=parent_type, child_index=child_index, split_ratio=split_ratio)
            if not any("fillHeight" in x or "preferredHeight" in x for x in la):
                la.append("Layout.fillHeight: true")
            la_str = "".join(f"\n{pad}    {line}" for line in la)
            nid = _safe_id(node)
            inner = ("\n\n").join(
                b
                for idx, c in enumerate(children)
                if (b := _emit_node(c, indent + 8, True, custom_names, parent_type=ntype, child_index=idx))
            )
            return (
                f"{pad}Flickable {{{la_str}\n"
                f"{pad}    clip: true\n"
                f"{pad}    contentWidth: width\n"
                f"{pad}    contentHeight: scrollCol_{nid}.implicitHeight + {padding * 2}\n"
                f"{pad}    boundsBehavior: Flickable.StopAtBounds\n"
                f"{pad}    ColumnLayout {{\n"
                f"{pad}        id: scrollCol_{nid}\n"
                f"{pad}        x: {padding}\n"
                f"{pad}        y: {padding}\n"
                f"{pad}        width: Math.max(0, parent.width - {padding * 2})\n"
                f"{pad}        spacing: {spacing}\n"
                f"{inner}\n"
                f"{pad}    }}\n"
                f"{pad}}}"
            )

        if ntype == "card":
            la = _emit_layout_attached(node, in_layout, True, parent_type=parent_type, child_index=child_index, split_ratio=split_ratio)
            la_str = "".join(f"\n{pad}    {line}" for line in la)
            nid = _safe_id(node)
            pad_val = padding if padding > 0 else 14
            inner = ("\n\n").join(
                b
                for idx, c in enumerate(children)
                if (b := _emit_node(c, indent + 8, True, custom_names, parent_type=ntype, child_index=idx))
            )
            return (
                f"{pad}Rectangle {{{la_str}\n"
                f"{pad}    implicitHeight: cardCol_{nid}.implicitHeight + {pad_val * 2}\n"
                f"{pad}    radius: Theme.radiusCard\n"
                f"{pad}    color: Theme.cardBg\n"
                f"{pad}    border.width: 1\n"
                f"{pad}    border.color: Theme.borderSubtle\n"
                f"{pad}    clip: true\n"
                f"{pad}    ColumnLayout {{\n"
                f"{pad}        id: cardCol_{nid}\n"
                f"{pad}        anchors.left: parent.left\n"
                f"{pad}        anchors.right: parent.right\n"
                f"{pad}        anchors.top: parent.top\n"
                f"{pad}        anchors.margins: {pad_val}\n"
                f"{pad}        spacing: {spacing}\n"
                f"{inner}\n"
                f"{pad}    }}\n"
                f"{pad}}}"
            )

        if ntype == "settingGroup":
            return f"{pad}UI.SettingGroup {{\n{joined_children}\n{pad}}}"

        if ntype == "settingRow":
            title = _expr_for_string(node, "title", "Setting")
            subtitle = _expr_for_string(node, "subtitle", "")
            icon_name = _qstr(_safe_prop(props, "iconName", ""))
            show_div = "true" if bool(_safe_prop(props, "showDivider", True)) else "false"
            mono_sub = "true" if bool(_safe_prop(props, "monoSubtitle", False)) else "false"
            inner = ("\n\n").join(
                b
                for idx, c in enumerate(children)
                if (b := _emit_node(c, indent + 4, True, custom_names, parent_type="settingRow", child_index=idx))
            )
            return (
                f"{pad}UI.SettingRow {{\n"
                f"{pad}    title: {title}\n"
                f"{pad}    subtitle: {subtitle}\n"
                f"{pad}    iconName: {icon_name}\n"
                f"{pad}    showDivider: {show_div}\n"
                f"{pad}    monoSubtitle: {mono_sub}\n"
                f"{inner}\n"
                f"{pad}}}"
            )

        if ntype == "advancedSection":
            title = _expr_for_string(node, "title", "Advanced Settings")
            subtitle = _expr_for_string(node, "subtitle", "Fine-tune options")
            expanded = _expr_for_bool(node, "expanded", False)
            return (
                f"{pad}UI.AdvancedSection {{\n"
                f"{pad}    title: {title}\n"
                f"{pad}    subtitle: {subtitle}\n"
                f"{pad}    expanded: {expanded}\n"
                f"{joined_children}\n"
                f"{pad}}}"
            )

        if ntype == "tabView":
            la = _emit_layout_attached(node, in_layout, True, parent_type=parent_type, child_index=child_index, split_ratio=split_ratio)
            la_str = "".join(f"\n{pad}    {line}" for line in la)
            nid = _safe_id(node)
            raw_tabs = _safe_prop(props, "tabs", ["Tab 1", "Tab 2", "Tab 3"])
            tabs = raw_tabs if isinstance(raw_tabs, list) and raw_tabs else ["Tab 1"]

            def _tab_val(t: Any) -> str:
                if isinstance(t, dict):
                    return str(t.get("value") if t.get("value") is not None else t.get("label") or "")
                return str(t)

            tab_vals = [_tab_val(t) for t in tabs]
            default_tab = str(_safe_prop(props, "activeTab", tab_vals[0]))
            if default_tab not in tab_vals:
                default_tab = tab_vals[0]
            accent_thumb = "true" if _safe_prop(props, "accentThumb", False) else "false"
            bkey = str(bindings.get("activeTab") or bindings.get("currentValue") or "").strip()
            cur_expr = f"String(root.stateVal({_qstr(bkey)}, {_qstr(default_tab)}))" if bkey else f"tabView_{nid}.activeTab"
            sel_parts = [f"root.setStateVal({_qstr(bkey)}, value)"] if bkey else [f"tabView_{nid}.activeTab = String(value)"]
            ev = _actions_js(node, "onSelected", "value")
            if ev:
                sel_parts.append(ev)
            state_prop = "" if bkey else f"\n{pad}    property string activeTab: {_qstr(default_tab)}"
            pane_blocks: list[str] = []
            for idx, tab_val in enumerate(tab_vals):
                if idx >= len(children):
                    continue
                pane_child = _emit_node(children[idx], indent + 8, True, custom_names, parent_type="tabView", child_index=idx)
                if not pane_child:
                    continue
                pane_blocks.append(
                    f"{pad}    ColumnLayout {{\n"
                    f"{pad}        Layout.fillWidth: true\n"
                    f"{pad}        visible: {cur_expr} === {_qstr(tab_val)}\n"
                    f"{pane_child}\n"
                    f"{pad}    }}"
                )
            joined_panes = "\n\n".join(pane_blocks)
            return (
                f"{pad}ColumnLayout {{\n"
                f"{pad}    id: tabView_{nid}{la_str}{state_prop}\n"
                f"{pad}    spacing: {spacing}\n"
                f"{pad}    UI.SegmentTab {{\n"
                f"{pad}        Layout.fillWidth: true\n"
                f"{pad}        options: {_qval(tabs)}\n"
                f"{pad}        currentValue: {cur_expr}\n"
                f"{pad}        accentThumb: {accent_thumb}\n"
                f"{pad}        onSelected: (value, label) => {{ {'; '.join(sel_parts)}; }}\n"
                f"{pad}    }}\n"
                f"{joined_panes}\n"
                f"{pad}}}"
            )

        if ntype == "split":
            la = _emit_layout_attached(node, in_layout, True, parent_type=parent_type, child_index=child_index, split_ratio=split_ratio)
            la_str = "".join(f"\n{pad}    {line}" for line in la)
            ratio = float(_safe_prop(props, "splitRatio", 0.5))
            ratio = max(0.2, min(0.8, ratio))
            left_block = _emit_node(children[0], indent + 4, True, custom_names, parent_type="split", child_index=0, split_ratio=ratio) if len(children) > 0 else ""
            right_block = _emit_node(children[1], indent + 4, True, custom_names, parent_type="split", child_index=1, split_ratio=ratio) if len(children) > 1 else ""
            extras = "\n\n".join(
                b
                for idx, c in enumerate(children[2:], start=2)
                if (b := _emit_node(c, indent + 4, True, custom_names, parent_type="split", child_index=idx, split_ratio=ratio))
            )
            parts = [p for p in [left_block, right_block, extras] if p]
            return (
                f"{pad}RowLayout {{{la_str}\n"
                f"{pad}    spacing: {spacing}\n"
                + "\n\n".join(parts)
                + f"\n{pad}}}"
            )

    # Custom QML component
    if kind == "custom":
        cname = str(node.get("type") or props.get("componentName") or "")
        if cname in custom_names and VALID_COMPONENT_RE.match(cname):
            la = _emit_layout_attached(node, in_layout, True, parent_type=parent_type, child_index=child_index, split_ratio=split_ratio)
            prop_lines = list(la)
            for pk, pv in props.items():
                if pk == "componentName" or not VALID_IDENT_RE.match(pk):
                    continue
                if isinstance(pv, bool):
                    prop_lines.append(f"{pk}: {'true' if pv else 'false'}")
                elif isinstance(pv, (int, float)):
                    prop_lines.append(f"{pk}: {pv}")
                elif isinstance(pv, str):
                    prop_lines.append(f"{pk}: {_qstr(pv)}")
            body = "".join(f"\n{pad}    {line}" for line in prop_lines)
            return f"{pad}Custom.{cname} {{{body}\n{pad}}}"
        return f"{pad}Item {{ implicitHeight: 24; implicitWidth: 24 }}"

    # Standard Components
    la = _emit_layout_attached(
        node,
        in_layout,
        default_fill=ntype in ("heading", "text", "sectionLabel", "progressBar", "divider", "inputField", "largeButton", "hubCard"),
        parent_type=parent_type,
        child_index=child_index,
        split_ratio=split_ratio,
    )
    la_str = "".join(f"\n{pad}    {line}" for line in la)

    if ntype == "heading":
        txt = _expr_for_string(node, "text", "Heading")
        fsize = int(_safe_prop(props, "fontSize", 20))
        return (
            f"{pad}Text {{{la_str}\n"
            f"{pad}    Layout.minimumWidth: 0\n"
            f"{pad}    text: {txt}\n"
            f"{pad}    color: Theme.text\n"
            f"{pad}    font.family: Theme.fontSans\n"
            f"{pad}    font.pixelSize: {fsize}\n"
            f"{pad}    font.weight: Font.Bold\n"
            f"{pad}    elide: Text.ElideRight\n"
            f"{pad}}}"
        )

    if ntype == "text":
        txt = _expr_for_string(node, "text", "Text")
        fsize = int(_safe_prop(props, "fontSize", 12))
        mono = bool(_safe_prop(props, "mono", False))
        wrap = bool(_safe_prop(props, "wrap", False))
        tone = str(_safe_prop(props, "tone", "sub"))
        color_expr = {
            "primary": "Theme.text",
            "muted": "Theme.textMuted",
            "accent": "Theme.accent",
            "ok": "Theme.ok",
            "warn": "Theme.warn",
            "danger": "Theme.dangerText",
        }.get(tone, "Theme.textSub")
        elide_line = f"{pad}    wrapMode: Text.Wrap" if wrap else f"{pad}    elide: Text.ElideRight"
        return (
            f"{pad}Text {{{la_str}\n"
            f"{pad}    Layout.minimumWidth: 0\n"
            f"{pad}    text: {txt}\n"
            f"{pad}    color: {color_expr}\n"
            f"{pad}    font.family: {'Theme.fontMono' if mono else 'Theme.fontSans'}\n"
            f"{pad}    font.pixelSize: {fsize}\n"
            f"{elide_line}\n"
            f"{pad}}}"
        )

    if ntype == "sectionLabel":
        txt = _expr_for_string(node, "text", "Section")
        return f"{pad}UI.SectionLabel {{{la_str}\n{pad}    text: {txt}\n{pad}}}"

    if ntype == "icon":
        icon_name = _qstr(_safe_prop(props, "iconName", "layers"))
        size = int(_safe_prop(props, "iconSize", 18))
        return (
            f"{pad}SvgIcon {{{la_str}\n"
            f"{pad}    sourceName: {icon_name}\n"
            f"{pad}    iconSize: {size}\n"
            f"{pad}    color: Theme.textSub\n"
            f"{pad}}}"
        )

    if ntype == "progressBar":
        val_expr = _expr_for_num(node, "value", 0.5)
        tone = _qstr(_safe_prop(props, "tone", "accent"))
        label = _expr_for_string(node, "label", "")
        show_pct = "true" if bool(_safe_prop(props, "showPercent", True)) else "false"
        indet = "true" if bool(_safe_prop(props, "indeterminate", False)) else "false"
        return (
            f"{pad}UI.ProgressBar {{{la_str}\n"
            f"{pad}    value: {val_expr}\n"
            f"{pad}    tone: {tone}\n"
            f"{pad}    label: {label}\n"
            f"{pad}    showPercent: {show_pct}\n"
            f"{pad}    indeterminate: {indet}\n"
            f"{pad}}}"
        )

    if ntype == "divider":
        return f"{pad}Rectangle {{{la_str}\n{pad}    height: 1\n{pad}    color: Theme.borderSubtle\n{pad}}}"

    if ntype == "spacer":
        if parent_type in ("row", "split", "settingRow"):
            return f"{pad}Item {{ Layout.fillWidth: true; implicitWidth: 16; implicitHeight: 1 }}"
        return f"{pad}Item {{ Layout.fillWidth: true; implicitHeight: 16 }}"

    if ntype == "button":
        txt = _expr_for_string(node, "text", "Button")
        icon_name = _qstr(_safe_prop(props, "iconName", ""))
        variant = _qstr(_safe_prop(props, "variant", "secondary"))
        on_click = _actions_js(node, "onClicked")
        handler = f"\n{pad}    onClicked: {on_click}" if on_click else ""
        return (
            f"{pad}UI.Button {{{la_str}\n"
            f"{pad}    text: {txt}\n"
            f"{pad}    iconName: {icon_name}\n"
            f"{pad}    variant: {variant}{handler}\n"
            f"{pad}}}"
        )

    if ntype == "largeButton":
        title = _expr_for_string(node, "title", "Action")
        subtitle = _expr_for_string(node, "subtitle", "")
        badge = _expr_for_string(node, "badge", "")
        icon_name = _qstr(_safe_prop(props, "iconName", "layers"))
        card_h = int(_safe_prop(props, "cardHeight", 74))
        active = _expr_for_bool(node, "active", False)
        on_click = _actions_js(node, "onClicked")
        handler = f"\n{pad}    onClicked: {on_click}" if on_click else ""
        return (
            f"{pad}UI.LargeButton {{{la_str}\n"
            f"{pad}    title: {title}\n"
            f"{pad}    subtitle: {subtitle}\n"
            f"{pad}    badge: {badge}\n"
            f"{pad}    iconName: {icon_name}\n"
            f"{pad}    cardHeight: {card_h}\n"
            f"{pad}    active: {active}{handler}\n"
            f"{pad}}}"
        )

    if ntype == "hubCard":
        title = _expr_for_string(node, "title", "Card")
        subtitle = _expr_for_string(node, "subtitle", "")
        pill = _expr_for_string(node, "pillText", "")
        icon_name = _qstr(_safe_prop(props, "iconName", "layers"))
        on_click = _actions_js(node, "onClicked")
        handler = f"\n{pad}    onClicked: {on_click}" if on_click else ""
        return (
            f"{pad}UI.HubCard {{{la_str}\n"
            f"{pad}    title: {title}\n"
            f"{pad}    subtitle: {subtitle}\n"
            f"{pad}    pillText: {pill}\n"
            f"{pad}    iconName: {icon_name}{handler}\n"
            f"{pad}}}"
        )

    if ntype == "toggle":
        checked = _expr_for_bool(node, "checked", False)
        bkey = str(bindings.get("checked") or "").strip()
        parts = []
        if bkey:
            parts.append(f"root.setStateVal({_qstr(bkey)}, nextVal)")
            state_line = f"{pad}    checked: {checked}"
        else:
            parts.append("_localVal = nextVal")
            state_line = f"{pad}    property bool _localVal: {checked}\n{pad}    checked: _localVal"
        ev = _actions_js(node, "onToggled", "nextVal")
        if ev:
            parts.append(ev)
        handler = f"\n{pad}    onToggled: (nextVal) => {{ {'; '.join(parts)}; }}" if parts else ""
        return f"{pad}UI.Toggle {{{la_str}\n{state_line}{handler}\n{pad}}}"

    if ntype == "checkbox":
        checked = _expr_for_bool(node, "checked", False)
        bkey = str(bindings.get("checked") or "").strip()
        parts = []
        if bkey:
            parts.append(f"root.setStateVal({_qstr(bkey)}, nextVal)")
            state_line = f"{pad}    checked: {checked}"
        else:
            parts.append("_localVal = nextVal")
            state_line = f"{pad}    property bool _localVal: {checked}\n{pad}    checked: _localVal"
        ev = _actions_js(node, "onToggled", "nextVal")
        if ev:
            parts.append(ev)
        handler = f"\n{pad}    onToggled: (nextVal) => {{ {'; '.join(parts)}; }}" if parts else ""
        return f"{pad}UI.Checkbox {{{la_str}\n{state_line}{handler}\n{pad}}}"

    if ntype == "slider":
        s_from = float(_safe_prop(props, "from", 0))
        s_to = float(_safe_prop(props, "to", 100))
        s_step = float(_safe_prop(props, "stepSize", 1))
        unit = _qstr(_safe_prop(props, "unit", "%"))
        val = _expr_for_num(node, "value", 50)
        bkey = str(bindings.get("value") or "").strip()
        parts = []
        if bkey:
            parts.append(f"root.setStateVal({_qstr(bkey)}, newVal)")
            val_line = f"{pad}    value: {val}"
        else:
            parts.append("_localVal = newVal")
            val_line = f"{pad}    property real _localVal: {val}\n{pad}    value: _localVal"
        ev = _actions_js(node, "onMoved", "newVal")
        if ev:
            parts.append(ev)
        handler = f"\n{pad}    onMoved: (newVal) => {{ {'; '.join(parts)}; }}" if parts else ""
        return (
            f"{pad}UI.Slider {{{la_str}\n"
            f"{pad}    from: {s_from}\n"
            f"{pad}    to: {s_to}\n"
            f"{pad}    stepSize: {s_step}\n"
            f"{pad}    unit: {unit}\n"
            f"{val_line}{handler}\n"
            f"{pad}}}"
        )

    if ntype == "dropdown":
        raw_opts = _safe_prop(props, "options", ["Option A", "Option B"])
        opts = raw_opts if isinstance(raw_opts, list) else [o.strip() for o in str(raw_opts).split(",") if o.strip()]
        cur = _expr_for_string(node, "currentValue", opts[0] if opts else "")
        placeholder = _qstr(_safe_prop(props, "placeholder", "Select..."))
        bkey = str(bindings.get("currentValue") or bindings.get("value") or "").strip()
        parts = []
        if bkey:
            parts.append(f"root.setStateVal({_qstr(bkey)}, value)")
            cur_line = f"{pad}    currentValue: {cur}"
        else:
            parts.append("_localVal = value")
            cur_line = f"{pad}    property string _localVal: {cur}\n{pad}    currentValue: _localVal"
        ev = _actions_js(node, "onSelected", "value")
        if ev:
            parts.append(ev)
        handler = f"\n{pad}    onSelected: (value, label) => {{ {'; '.join(parts)}; }}" if parts else ""
        return (
            f"{pad}UI.Dropdown {{{la_str}\n"
            f"{pad}    options: {_qval(opts)}\n"
            f"{cur_line}\n"
            f"{pad}    placeholder: {placeholder}{handler}\n"
            f"{pad}}}"
        )

    if ntype == "multiSelect":
        raw_opts = _safe_prop(props, "options", ["Item 1", "Item 2"])
        opts = raw_opts if isinstance(raw_opts, list) else [o.strip() for o in str(raw_opts).split(",") if o.strip()]
        mode = _qstr(_safe_prop(props, "mode", "chips"))
        bkey = str(bindings.get("selectedValues") or bindings.get("value") or "").strip()
        parts = []
        if bkey:
            parts.append(f"root.setStateVal({_qstr(bkey)}, values)")
            sel_line = f"{pad}    selectedValues: root.stateVal({_qstr(bkey)}, [])"
        else:
            parts.append("_localVal = values")
            sel_line = f"{pad}    property var _localVal: []\n{pad}    selectedValues: _localVal"
        ev = _actions_js(node, "onSelectionChanged", "values")
        if ev:
            parts.append(ev)
        handler = f"\n{pad}    onSelectionChanged: (values) => {{ {'; '.join(parts)}; }}" if parts else ""
        return (
            f"{pad}UI.MultiSelect {{{la_str}\n"
            f"{pad}    mode: {mode}\n"
            f"{pad}    options: {_qval(opts)}\n"
            f"{sel_line}{handler}\n"
            f"{pad}}}"
        )

    if ntype == "segmentTab":
        raw_opts = _safe_prop(props, "options", ["Tab 1", "Tab 2", "Tab 3"])
        opts = raw_opts if isinstance(raw_opts, list) else [o.strip() for o in str(raw_opts).split(",") if o.strip()]
        cur = _expr_for_string(node, "currentValue", _safe_prop(props, "currentValue", opts[0] if opts else ""))
        accent_thumb = "true" if _safe_prop(props, "accentThumb", False) else "false"
        bkey = str(bindings.get("currentValue") or bindings.get("value") or "").strip()
        parts = []
        if bkey:
            parts.append(f"root.setStateVal({_qstr(bkey)}, value)")
            cur_line = f"{pad}    currentValue: {cur}"
        else:
            parts.append("_localVal = value")
            cur_line = f"{pad}    property string _localVal: {cur}\n{pad}    currentValue: _localVal"
        ev = _actions_js(node, "onSelected", "value")
        if ev:
            parts.append(ev)
        handler = f"\n{pad}    onSelected: (value, label) => {{ {'; '.join(parts)}; }}" if parts else ""
        return (
            f"{pad}UI.SegmentTab {{{la_str}\n"
            f"{pad}    options: {_qval(opts)}\n"
            f"{cur_line}\n"
            f"{pad}    accentThumb: {accent_thumb}{handler}\n"
            f"{pad}}}"
        )

    if ntype == "inputField":
        placeholder = _qstr(_safe_prop(props, "placeholder", "Enter value..."))
        icon_name = _qstr(_safe_prop(props, "iconName", ""))
        bkey = str(bindings.get("text") or bindings.get("value") or "").strip()
        ev = _actions_js(node, "onAccepted", "text")
        nid = _safe_id(node)
        extra_lines: list[str] = []
        if bkey:
            default_txt = _qstr(_safe_prop(props, "text", ""))
            extra_lines.append(
                f"property string _lastSynced: String(root.stateVal({_qstr(bkey)}, {default_txt}))"
            )
            extra_lines.append("Component.onCompleted: text = _lastSynced")
            extra_lines.append(
                "on_LastSyncedChanged: { if (!activeFocus && text !== _lastSynced) text = _lastSynced; }"
            )
            extra_lines.append(
                f"onTextChanged: {{ if (text !== _lastSynced) root.setStateVal({_qstr(bkey)}, text); }}"
            )
        else:
            extra_lines.append(f"text: {_qstr(_safe_prop(props, 'text', ''))}")
        if ev:
            extra_lines.append(f"onAccepted: {ev}")
        extra = "".join(f"\n{pad}    {line}" for line in extra_lines)
        return (
            f"{pad}UI.InputField {{{la_str}\n"
            f"{pad}    id: inp_{nid}\n"
            f"{pad}    placeholder: {placeholder}\n"
            f"{pad}    iconName: {icon_name}{extra}\n"
            f"{pad}}}"
        )

    return f"{pad}Item {{ implicitHeight: 24; implicitWidth: 24 }}"


def _safe_id(node: dict[str, Any]) -> str:
    raw = str(node.get("id") or "node")
    cleaned = re.sub(r"[^A-Za-z0-9_]", "_", raw)
    return cleaned if cleaned and cleaned[0].isalpha() else f"n_{cleaned}"


def _generate_view(project: dict[str, Any], custom_names: set[str]) -> str:
    meta = project.get("meta") or {}
    island = project.get("island") or {}
    layout_cfg = project.get("layout") or {}
    pages = project.get("pages") or []

    screen_pages = [p for p in pages if str(p.get("kind") or "screen") == "screen"]
    modal_pages = [p for p in pages if str(p.get("kind") or "screen") == "modal"]
    if not screen_pages:
        screen_pages = [
            {
                "id": "home",
                "title": "Home",
                "icon": "home",
                "kind": "screen",
                "root": {"id": "root_home", "kind": "frame", "type": "column", "children": []},
            }
        ]

    first_page_id = str(screen_pages[0].get("id") or "home")
    shared_sidebar = bool(layout_cfg.get("sharedSidebar", False))
    sidebar_compact = bool(layout_cfg.get("sidebarCompact", True))
    sidebar_show_header = bool(layout_cfg.get("sidebarShowHeader", True))
    sidebar_title = str(layout_cfg.get("sidebarTitle") or meta.get("name") or "App")
    sidebar_subtitle = str(layout_cfg.get("sidebarSubtitle") or "").strip()
    sidebar_icon = str(layout_cfg.get("sidebarIcon") or meta.get("icon") or "layers")
    sidebar_search = bool(layout_cfg.get("sidebarSearchable", False))
    sidebar_search_placeholder = str(layout_cfg.get("sidebarSearchPlaceholder") or "Search")
    sidebar_custom_body = bool(layout_cfg.get("sidebarCustomBody", False))
    sidebar_header_root = layout_cfg.get("sidebarHeaderRoot") if isinstance(layout_cfg.get("sidebarHeaderRoot"), dict) else None
    sidebar_body_root = layout_cfg.get("sidebarBodyRoot") if isinstance(layout_cfg.get("sidebarBodyRoot"), dict) else None
    sidebar_footer_root = layout_cfg.get("sidebarFooterRoot") if isinstance(layout_cfg.get("sidebarFooterRoot"), dict) else None
    pref_w = max(480, int(island.get("preferredWidth") or 920))
    pref_h = max(360, int(island.get("preferredHeight") or 626))

    top_nav_items = [
        {
            "key": str(p.get("id") or ""),
            "label": str(p.get("title") or p.get("id") or "Page"),
            "iconName": str(p.get("icon") or ""),
        }
        for p in screen_pages
        if str(p.get("sidebarPosition") or "top") != "bottom"
    ]
    bottom_nav_items = [
        {
            "key": str(p.get("id") or ""),
            "label": str(p.get("title") or p.get("id") or "Page"),
            "iconName": str(p.get("icon") or ""),
        }
        for p in screen_pages
        if str(p.get("sidebarPosition") or "top") == "bottom"
    ]

    custom_import = 'import "components" as Custom\n' if custom_names else ""

    screen_blocks: list[str] = []
    for sp in screen_pages:
        pid = str(sp.get("id") or "home")
        root_node = sp.get("root") or {"id": f"root_{pid}", "kind": "frame", "type": "column", "children": []}
        emitted_root = _emit_node(root_node, 24, True, custom_names)
        screen_blocks.append(
            f"""                    ColumnLayout {{
                        visible: root.currentPageId === {_qstr(pid)}
                        width: parent.width
                        spacing: Theme.sectionSpacing
{emitted_root}
                    }}"""
        )

    modal_blocks: list[str] = []
    for mp in modal_pages:
        mid = str(mp.get("id") or "modal")
        mtitle = str(mp.get("title") or "Dialog")
        msubtitle = str(mp.get("modalSubtitle") or "")
        mwidth = max(280, int(mp.get("modalWidth") or 420))
        mcancel = str(mp.get("modalCancelText") if mp.get("modalCancelText") is not None else "Close")
        mconfirm = str(mp.get("modalConfirmText") or "")
        mdanger = bool(mp.get("modalConfirmDanger", False))
        mdismiss = bool(mp.get("modalDismissOnBackdrop", True))
        root_node = mp.get("root") or {"id": f"root_{mid}", "kind": "frame", "type": "column", "children": []}
        emitted_modal_body = _emit_node(root_node, 8, True, custom_names)
        modal_blocks.append(
            f"""    UI.Modal {{
        open: root.activeModalId === {_qstr(mid)}
        title: {_qstr(mtitle)}
        subtitle: {_qstr(msubtitle)}
        cardWidth: {mwidth}
        cancelText: {_qstr(mcancel)}
        confirmText: {_qstr(mconfirm)}
        confirmDanger: {"true" if mdanger else "false"}
        dismissOnBackdrop: {"true" if mdismiss else "false"}
        onClosed: root.closeModal()
        onConfirmed: root.closeModal()
{emitted_modal_body}
    }}"""
        )

    sidebar_qml = ""
    if shared_sidebar:
        search_ph_line = (
            f"            searchPlaceholder: {_qstr(sidebar_search_placeholder)}\n"
            if sidebar_search
            else ""
        )
        nav_items_line = "" if sidebar_custom_body else f"            navItems: {_qval(top_nav_items)}\n"
        footer_nav_line = (
            f"            footerNavItems: {_qval(bottom_nav_items)}\n"
            if (bottom_nav_items and not sidebar_custom_body)
            else ""
        )
        hdr_children = (sidebar_header_root.get("children") or []) if sidebar_header_root else []
        body_children = (sidebar_body_root.get("children") or []) if sidebar_body_root else []
        ftr_children = (sidebar_footer_root.get("children") or []) if sidebar_footer_root else []

        title_row_block = ""
        if sidebar_show_header:
            if sidebar_subtitle:
                title_block = f"""                    ColumnLayout {{
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 1
                        Text {{
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: {_qstr(sidebar_title)}
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }}
                        Text {{
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: {_qstr(sidebar_subtitle)}
                            color: Theme.textMuted
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }}
                    }}"""
            else:
                title_block = f"""                    Text {{
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: {_qstr(sidebar_title)}
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: 14
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }}"""
            title_row_block = f"""                RowLayout {{
                    Layout.fillWidth: true
                    spacing: 8
                    Rectangle {{
                        width: 30; height: 30; radius: Theme.radiusControl
                        color: Theme.surfaceRaised; border.width: 1; border.color: Theme.borderSubtle
                        SvgIcon {{
                            anchors.centerIn: parent
                            sourceName: {_qstr(sidebar_icon)}
                            iconSize: 15
                            color: Theme.text
                        }}
                    }}
{title_block}
                }}
"""

        hdr_custom_block = ""
        if hdr_children:
            emitted_hdr = _emit_node(sidebar_header_root, 16, True, custom_names)
            hdr_custom_block = f"{emitted_hdr}\n"

        header_block = ""
        if title_row_block or hdr_custom_block:
            header_block = f"""            header: ColumnLayout {{
                Layout.fillWidth: true
                spacing: 8
{title_row_block}{hdr_custom_block}            }}
"""

        body_block = ""
        if sidebar_custom_body:
            emitted_body = (
                _emit_node(sidebar_body_root, 20, True, custom_names)
                if body_children
                else "                    Item { Layout.fillWidth: true }"
            )
            body_block = f"""            body: Flickable {{
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: width
                contentHeight: sbBodyCol.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                ColumnLayout {{
                    id: sbBodyCol
                    width: parent.width
                    spacing: 6
{emitted_body}
                }}
            }}
"""

        footer_block = ""
        if ftr_children:
            emitted_ftr = _emit_node(sidebar_footer_root, 16, True, custom_names)
            footer_block = f"""            footer: ColumnLayout {{
                Layout.fillWidth: true
                spacing: 6
{emitted_ftr}
            }}
"""

        sidebar_qml = f"""        UI.Sidebar {{
            compact: {"true" if sidebar_compact else "false"}
            currentKey: root.currentPageId
            searchable: {"true" if sidebar_search else "false"}
{search_ph_line}{nav_items_line}{footer_nav_line}            onItemClicked: (it) => {{ if (it && it.key) root.navigate(it.key); }}
{header_block}{body_block}{footer_block}        }}
"""

    joined_screens = "\n\n".join(screen_blocks)
    joined_modals = "\n\n".join(modal_blocks)

    return f"""import QtQuick
import QtQuick.Layouts
import qs
import qs.components
import qs.components.common
import qs.components.ui as UI
{custom_import}
FocusScope {{
    id: root

    required property var shellState
    required property var api
    required property var moduleService
    required property string moduleDir

    implicitWidth: {pref_w}
    implicitHeight: {pref_h}

    property string currentPageId: {_qstr(first_page_id)}
    property var pageHistory: []
    property string activeModalId: ""

    readonly property string appId: {_qstr(meta.get("id") or "")}

    function stateVal(key, fallbackVal) {{
        if (moduleService && typeof moduleService.getState === "function") {{
            return moduleService.getState(key, fallbackVal);
        }}
        return fallbackVal;
    }}

    function setStateVal(key, value) {{
        if (moduleService && typeof moduleService.setState === "function") {{
            moduleService.setState(key, value);
        }}
    }}

    function formatText(template) {{
        if (moduleService && typeof moduleService.interpolate === "function") {{
            return moduleService.interpolate(template, "");
        }}
        return String(template || "");
    }}

    function navigate(pageId) {{
        const target = String(pageId || "").trim();
        if (!target || target === currentPageId) return;
        pageHistory = pageHistory.concat([currentPageId]);
        currentPageId = target;
        pageScroll.contentY = 0;
    }}

    function goBack() {{
        if (pageHistory.length === 0) return;
        const copy = pageHistory.slice();
        const prev = copy.pop();
        pageHistory = copy;
        currentPageId = prev;
        pageScroll.contentY = 0;
    }}

    function openModal(modalId) {{
        activeModalId = String(modalId || "").trim();
    }}

    function closeModal() {{
        activeModalId = "";
    }}

    function _splitArgs(raw) {{
        const s = String(raw || "");
        const out = [];
        const re = /"([^"\\\\]*(?:\\\\.[^"\\\\]*)*)"|'([^']*)'|(\\S+)/g;
        let m;
        while ((m = re.exec(s)) !== null) {{
            if (m[1] !== undefined) out.push(m[1].replace(/\\\\(["\\\\])/g, "$1"));
            else if (m[2] !== undefined) out.push(m[2]);
            else out.push(m[3]);
        }}
        return out;
    }}

    function executeActions(actions, eventVal) {{
        if (!Array.isArray(actions)) return;
        for (let i = 0; i < actions.length; ++i) {{
            const a = actions[i];
            if (!a || !a.type) continue;
            const cfg = (a.config && typeof a.config === "object") ? a.config : a;
            if (a.type === "run_cli" && moduleService && typeof moduleService.runCli === "function") {{
                const rawArgs = Array.isArray(cfg.args)
                    ? cfg.args
                    : _splitArgs(cfg.argsText);
                moduleService.runCli(cfg.command || "", rawArgs, cfg, eventVal);
            }} else if (a.type === "navigate") {{
                navigate(cfg.pageId || "");
            }} else if (a.type === "go_back") {{
                goBack();
            }} else if (a.type === "open_modal") {{
                openModal(cfg.pageId || "");
            }} else if (a.type === "close_modal") {{
                closeModal();
            }} else if (a.type === "set_state") {{
                const val = String(cfg.value === undefined ? "" : cfg.value);
                setStateVal(cfg.key || "", val === "{{{{value}}}}" ? eventVal : (moduleService ? moduleService.interpolate(val, eventVal) : val));
            }} else if (a.type === "api_notify" && api) {{
                api.notify(formatText(cfg.app || {_qstr(meta.get("name") or "App")}), formatText(cfg.title || ""), formatText(cfg.body || ""));
            }} else if (a.type === "api_status" && api) {{
                api.setStatus(appId, {{
                    icon: String(cfg.icon || "info"),
                    text: moduleService ? moduleService.interpolate(cfg.text || "", eventVal) : String(cfg.text || ""),
                    tone: String(cfg.tone || "info"),
                    autoHideMs: Number(cfg.autoHideMs || 2500)
                }});
            }} else if (a.type === "api_clear_status" && api && typeof api.clearStatus === "function") {{
                api.clearStatus(appId);
            }} else if (a.type === "api_split_pill" && api && typeof api.setSplitPill === "function") {{
                api.setSplitPill(appId, {{
                    icon: String(cfg.icon || "layers"),
                    text: moduleService ? moduleService.interpolate(cfg.text || "", eventVal) : String(cfg.text || ""),
                    tone: String(cfg.tone || "accent"),
                    actionIcon: String(cfg.actionIcon || "")
                }});
            }} else if (a.type === "api_progress" && api) {{
                const pVal = moduleService ? Number(moduleService.interpolate(cfg.progress || "0", eventVal)) : 0;
                api.setProgress(appId, {{
                    text: moduleService ? moduleService.interpolate(cfg.text || "", eventVal) : String(cfg.text || ""),
                    progress: isFinite(pVal) ? pVal : 0,
                    tone: String(cfg.tone || "accent"),
                    autoHideMs: Number(cfg.autoHideMs || 0)
                }});
            }} else if (a.type === "api_clear_progress" && api && typeof api.clearProgress === "function") {{
                api.clearProgress(appId);
            }} else if (a.type === "api_confirm" && api && typeof api.confirm === "function") {{
                api.confirm({{
                    title: formatText(cfg.title || "Confirm Action"),
                    body: moduleService ? moduleService.interpolate(cfg.body || "", eventVal) : String(cfg.body || ""),
                    confirmText: String(cfg.confirmText || "Confirm"),
                    cancelText: String(cfg.cancelText || "Cancel"),
                    danger: Boolean(cfg.danger)
                }});
            }} else if (a.type === "api_clipboard" && api) {{
                const cText = moduleService ? moduleService.interpolate(cfg.text || "{{{{value}}}}", eventVal) : String(eventVal || "");
                api.copyToClipboard(cText, String(cfg.feedback || "Copied"));
            }} else if (a.type === "api_sound" && api) {{
                api.playSound(String(cfg.sound || "notify"));
            }} else if (a.type === "api_open_module" && api && typeof api.openModule === "function") {{
                api.openModule(String(cfg.moduleId || appId));
            }} else if (a.type === "api_close_module" && api && typeof api.closeModule === "function") {{
                api.closeModule(String(cfg.moduleId || appId));
            }} else if (a.type === "api_open_settings" && api) {{
                api.openSettings(String(cfg.page || "home"));
            }} else if (a.type === "api_open_files" && api) {{
                api.openFiles(moduleService ? moduleService.interpolate(cfg.path || "", eventVal) : String(cfg.path || ""));
            }}
        }}
    }}

    RowLayout {{
        anchors.fill: parent
        spacing: 0

{sidebar_qml}        Rectangle {{
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: Theme.surfaceBg
            clip: true

            Flickable {{
                id: pageScroll
                anchors.fill: parent
                anchors.leftMargin: 20
                anchors.rightMargin: 20
                anchors.topMargin: 16
                anchors.bottomMargin: 16
                contentWidth: width
                contentHeight: pageStack.implicitHeight + 16
                boundsBehavior: Flickable.StopAtBounds

                Item {{
                    id: pageStack
                    width: parent.width
                    implicitHeight: {{
                        let h = 0;
                        for (let i = 0; i < children.length; ++i) {{
                            if (children[i].visible) h = Math.max(h, children[i].implicitHeight);
                        }}
                        return h;
                    }}

{joined_screens}
                }}
            }}
        }}
    }}

{joined_modals}
}}
"""


def generate_module(project: dict[str, Any], custom_files: dict[str, str] | None = None) -> dict[str, str]:
    """Compile a Pailabs project dict into pure standalone module files."""
    if not isinstance(project, dict):
        raise ValueError("Project payload must be a JSON object.")
    meta = project.get("meta") or {}
    mod_id = str(meta.get("id") or "").strip()
    validate_module_id(mod_id)

    pascal = to_pascal_id(mod_id)
    custom_map = custom_files or {}
    custom_names: set[str] = set()
    outputs: dict[str, str] = {}

    for fname, content in custom_map.items():
        clean_name = fname.strip()
        if clean_name.endswith(".qml"):
            stem = clean_name[:-4]
            if VALID_COMPONENT_RE.match(stem):
                custom_names.add(stem)
                outputs[f"components/{stem}.qml"] = content

    outputs["module.json"] = _generate_manifest(project, pascal)
    outputs[f"{pascal}Service.qml"] = _generate_service(project)
    outputs[f"{pascal}View.qml"] = _generate_view(project, custom_names)
    return outputs
