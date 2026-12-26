#!/usr/bin/env python3
"""Self-contained Python 3 stdlib backend CLI for Pailabs."""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from typing import Any

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

import pailabs_codegen as codegen  # noqa: E402

MARKER_FILE = ".pailabs-built"
IGNORE_NAMES = shutil.ignore_patterns(".git", "__pycache__", "*.pyc", ".DS_Store")


def config_root() -> Path:
    override = os.environ.get("PAILABS_CONFIG_DIR", "").strip()
    if override:
        return Path(override).expanduser()
    xdg = os.environ.get("XDG_CONFIG_HOME", "").strip()
    base = Path(xdg).expanduser() if xdg else Path.home() / ".config"
    return base / "paithosh" / "appconfig" / "pailabs"


def projects_dir() -> Path:
    return config_root() / "projects"


def runtime_root() -> Path:
    override = os.environ.get("PAILABS_RUNTIME_DIR", "").strip()
    if override:
        return Path(override).expanduser()
    xdg = os.environ.get("XDG_DATA_HOME", "").strip()
    base = Path(xdg).expanduser() if xdg else Path.home() / ".local" / "share"
    return base / "paithosh-modules"


def write_atomic(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(prefix=".tmp-", dir=str(path.parent))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(text)
            fh.flush()
            os.fsync(fh.fileno())
        os.replace(tmp_name, path)
    except Exception:
        try:
            os.unlink(tmp_name)
        except OSError:
            pass
        raise


def _now_iso() -> str:
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())


def _project_path(pid: str) -> Path:
    codegen.validate_module_id(pid)
    return projects_dir() / pid


def _make_node(
    nid: str,
    kind: str,
    ntype: str,
    name: str,
    *,
    layout: dict[str, Any] | None = None,
    props: dict[str, Any] | None = None,
    bindings: dict[str, Any] | None = None,
    events: dict[str, Any] | None = None,
    children: list[dict[str, Any]] | None = None,
) -> dict[str, Any]:
    return {
        "id": nid,
        "kind": kind,
        "type": ntype,
        "name": name,
        "hidden": False,
        "layout": layout or {"spacing": 10, "padding": 0, "fillWidth": True, "fillHeight": False},
        "props": props or {},
        "bindings": bindings or {},
        "events": events or {},
        "children": children or [],
    }


def make_template_project(pid: str, name: str, template: str, icon: str = "layers", backend_dir: str = "") -> dict[str, Any]:
    codegen.validate_module_id(pid)
    tmpl = (template or "blank").strip().lower()
    now = _now_iso()

    if tmpl == "settings":
        state = [
            {"key": "autoStart", "type": "bool", "defaultValue": True, "persist": True},
            {"key": "intensity", "type": "int", "defaultValue": 65, "persist": True},
            {"key": "profile", "type": "string", "defaultValue": "Balanced", "persist": True},
        ]
        pages = [
            {
                "id": "general",
                "title": "General",
                "icon": "settings",
                "kind": "screen",
                "root": _make_node(
                    "root_general",
                    "frame",
                    "column",
                    "Page Root",
                    layout={"spacing": 12, "padding": 0, "fillWidth": True, "fillHeight": False},
                    children=[
                        _make_node("hdr_1", "component", "heading", "Title", props={"text": name, "fontSize": 20}),
                        _make_node("lbl_1", "component", "sectionLabel", "Section", props={"text": "Core Options"}),
                        _make_node(
                            "grp_1",
                            "frame",
                            "settingGroup",
                            "Options Group",
                            children=[
                                _make_node(
                                    "row_1",
                                    "frame",
                                    "settingRow",
                                    "Auto Start",
                                    props={"title": "Auto Start", "subtitle": "Launch automatically with session", "iconName": "bolt", "showDivider": False},
                                    children=[
                                        _make_node("tog_1", "component", "toggle", "Toggle", props={"checked": True}, bindings={"checked": "autoStart"})
                                    ],
                                ),
                                _make_node(
                                    "row_2",
                                    "frame",
                                    "settingRow",
                                    "Intensity",
                                    props={"title": "Level", "subtitle": "Adjust output strength", "iconName": "sliders", "showDivider": True},
                                    children=[
                                        _make_node("sld_1", "component", "slider", "Slider", props={"from": 0, "to": 100, "stepSize": 5, "unit": "%", "value": 65}, bindings={"value": "intensity"})
                                    ],
                                ),
                                _make_node(
                                    "row_3",
                                    "frame",
                                    "settingRow",
                                    "Profile",
                                    props={"title": "Profile", "subtitle": "Select active preset", "iconName": "layers", "showDivider": True},
                                    children=[
                                        _make_node("drp_1", "component", "dropdown", "Dropdown", props={"options": ["Quiet", "Balanced", "Performance"], "currentValue": "Balanced"}, bindings={"currentValue": "profile"})
                                    ],
                                ),
                            ],
                        ),
                    ],
                ),
            },
            {
                "id": "about",
                "title": "About",
                "icon": "info",
                "kind": "screen",
                "root": _make_node(
                    "root_about",
                    "frame",
                    "column",
                    "About Root",
                    children=[
                        _make_node("hdr_about", "component", "heading", "Title", props={"text": "About", "fontSize": 20}),
                        _make_node(
                            "card_about",
                            "frame",
                            "card",
                            "Info Card",
                            children=[
                                _make_node("txt_about", "component", "text", "Description", props={"text": f"{name} built with Pailabs.", "wrap": True}),
                            ],
                        ),
                    ],
                ),
            },
        ]
        shared_sidebar = True
    elif tmpl == "cli-tool":
        state = [
            {"key": "query", "type": "string", "defaultValue": "Hello from Pailabs", "persist": False},
            {"key": "output", "type": "string", "defaultValue": "Ready. Enter input and click Run Command.", "persist": False},
            {"key": "running", "type": "bool", "defaultValue": False, "persist": False},
        ]
        pages = [
            {
                "id": "home",
                "title": "Runner",
                "icon": "terminal",
                "kind": "screen",
                "root": _make_node(
                    "root_home",
                    "frame",
                    "column",
                    "Runner Root",
                    layout={"spacing": 12, "padding": 0, "fillWidth": True, "fillHeight": False},
                    children=[
                        _make_node(
                            "hdr_row",
                            "frame",
                            "row",
                            "Page Header",
                            layout={"spacing": 10, "padding": 0, "fillWidth": True, "fillHeight": False},
                            children=[
                                _make_node("hdr_title", "component", "heading", "Title", props={"text": name, "fontSize": 20}),
                                _make_node(
                                    "btn_help",
                                    "component",
                                    "button",
                                    "Help Button",
                                    layout={"fillWidth": False, "fillHeight": False},
                                    props={"text": "Help", "iconName": "info", "variant": "secondary"},
                                    events={"onClicked": [{"type": "open_modal", "pageId": "help_modal"}]},
                                ),
                            ],
                        ),
                        _make_node(
                            "cmd_row",
                            "frame",
                            "row",
                            "Command Bar",
                            layout={"spacing": 8, "padding": 0, "fillWidth": True, "fillHeight": False},
                            children=[
                                _make_node(
                                    "inp_query",
                                    "component",
                                    "inputField",
                                    "Input",
                                    props={"placeholder": "Argument passed to CLI...", "iconName": "terminal", "text": "Hello from Pailabs"},
                                    bindings={"text": "query"},
                                    events={
                                        "onAccepted": [
                                            {
                                                "type": "run_cli",
                                                "command": "echo",
                                                "args": ["{{state.query}}"],
                                                "parseMode": "text",
                                                "targetState": "output",
                                                "loadingState": "running",
                                            }
                                        ]
                                    },
                                ),
                                _make_node(
                                    "btn_run",
                                    "component",
                                    "button",
                                    "Run Button",
                                    layout={"fillWidth": False, "fillHeight": False},
                                    props={"text": "Run Command", "iconName": "play", "variant": "primary"},
                                    events={
                                        "onClicked": [
                                            {
                                                "type": "run_cli",
                                                "command": "echo",
                                                "args": ["{{state.query}}"],
                                                "parseMode": "text",
                                                "targetState": "output",
                                                "loadingState": "running",
                                            },
                                            {"type": "api_sound", "sound": "pop"},
                                        ]
                                    },
                                ),
                            ],
                        ),
                        _make_node("lbl_out", "component", "sectionLabel", "Output Label", props={"text": "Output"}),
                        _make_node(
                            "card_out",
                            "frame",
                            "card",
                            "Output Card",
                            children=[
                                _make_node(
                                    "txt_out",
                                    "component",
                                    "text",
                                    "Output Text",
                                    props={"text": "Ready.", "mono": True, "wrap": True, "tone": "primary"},
                                    bindings={"text": "output"},
                                )
                            ],
                        ),
                    ],
                ),
            },
            {
                "id": "help_modal",
                "title": "CLI Backend Guide",
                "icon": "info",
                "kind": "modal",
                "modalWidth": 420,
                "modalCancelText": "Close",
                "modalConfirmText": "",
                "root": _make_node(
                    "root_help",
                    "frame",
                    "column",
                    "Help Content",
                    children=[
                        _make_node(
                            "help_txt",
                            "component",
                            "text",
                            "Guide",
                            props={
                                "text": "Place your executable scripts or binaries inside the configured Backend Source Folder. Reference them with {{backendDir}}/your-tool.",
                                "wrap": True,
                            },
                        )
                    ],
                ),
            },
        ]
        shared_sidebar = True
    else:
        state = []
        pages = [
            {
                "id": "home",
                "title": "Home",
                "icon": "home",
                "kind": "screen",
                "root": _make_node(
                    "root_home",
                    "frame",
                    "column",
                    "Page Root",
                    layout={"spacing": 12, "padding": 0, "fillWidth": True, "fillHeight": False},
                    children=[
                        _make_node("hdr_1", "component", "heading", "Heading", props={"text": name, "fontSize": 20}),
                        _make_node("txt_1", "component", "text", "Subtitle", props={"text": "Drag frames and components from the left palette."}),
                    ],
                ),
            }
        ]
        shared_sidebar = False

    return {
        "schemaVersion": 1,
        "updatedAt": now,
        "meta": {
            "id": pid,
            "name": name,
            "version": "1.0.0",
            "description": f"{name} — built with Pailabs.",
            "category": "Utilities",
            "icon": icon or "layers",
            "keywords": pid.replace("-", " "),
        },
        "island": {
            "attachable": True,
            "detachable": True,
            "preferredWidth": 920,
            "preferredHeight": 626,
        },
        "backend": {
            "sourceDir": backend_dir or "",
        },
        "layout": {
            "sharedSidebar": shared_sidebar,
            "sidebarCompact": True,
            "sidebarShowHeader": True,
            "sidebarTitle": name,
            "sidebarSubtitle": "",
            "sidebarIcon": icon,
            "sidebarSearchable": False,
            "sidebarSearchPlaceholder": "Search",
            "sidebarCustomBody": False,
            "sidebarHeaderRoot": {
                "id": "sidebar_header_root",
                "kind": "frame",
                "type": "column",
                "name": "Sidebar Header",
                "layout": {"fillWidth": True, "fillHeight": False, "padding": 0},
                "props": {"spacing": 6},
                "children": [],
            },
            "sidebarBodyRoot": {
                "id": "sidebar_body_root",
                "kind": "frame",
                "type": "column",
                "name": "Sidebar Body",
                "layout": {"fillWidth": True, "fillHeight": True, "padding": 0},
                "props": {"spacing": 6},
                "children": [],
            },
            "sidebarFooterRoot": {
                "id": "sidebar_footer_root",
                "kind": "frame",
                "type": "column",
                "name": "Sidebar Footer",
                "layout": {"fillWidth": True, "fillHeight": False, "padding": 0},
                "props": {"spacing": 6},
                "children": [],
            },
        },
        "state": state,
        "pages": pages,
        "customComponents": [],
    }


def _scan_custom_components(pdir: Path) -> tuple[list[dict[str, Any]], dict[str, str]]:
    cdir = pdir / "custom"
    meta_list: list[dict[str, Any]] = []
    file_map: dict[str, str] = {}
    if not cdir.is_dir():
        return meta_list, file_map
    for entry in sorted(cdir.glob("*.qml")):
        if not entry.is_file():
            continue
        stem = entry.stem
        if not codegen.VALID_COMPONENT_RE.match(stem):
            continue
        src = entry.read_text(encoding="utf-8")
        file_map[entry.name] = src
        meta_list.append(
            {
                "name": stem,
                "fileName": entry.name,
                "path": str(entry),
                "props": codegen.parse_qml_properties(src),
                "warnings": codegen.lint_custom_qml(src),
            }
        )
    return meta_list, file_map


def _load_project(pid: str) -> tuple[dict[str, Any], Path, dict[str, str]]:
    pdir = _project_path(pid)
    pfile = pdir / "project.json"
    if not pfile.is_file():
        raise FileNotFoundError(f"Project '{pid}' does not exist.")
    project = json.loads(pfile.read_text(encoding="utf-8"))
    custom_meta, custom_files = _scan_custom_components(pdir)
    project["customComponents"] = custom_meta
    return project, pdir, custom_files


def _list_test_builds() -> list[dict[str, Any]]:
    rdir = runtime_root()
    if not rdir.is_dir():
        return []
    builds: list[dict[str, Any]] = []
    for entry in sorted(rdir.iterdir()):
        if not entry.is_dir():
            continue
        marker = entry / MARKER_FILE
        if not marker.is_file():
            continue
        info: dict[str, Any] = {"appId": entry.name, "dir": str(entry)}
        try:
            marker_json = json.loads(marker.read_text(encoding="utf-8"))
            if isinstance(marker_json, dict):
                info.update(marker_json)
        except Exception:
            pass
        manifest_path = entry / "module.json"
        if manifest_path.is_file():
            try:
                m = json.loads(manifest_path.read_text(encoding="utf-8"))
                info["name"] = m.get("name", entry.name)
                info["version"] = m.get("version", "1.0.0")
                info["icon"] = m.get("icon", "layers")
            except Exception:
                pass
        builds.append(info)
    return builds


def cmd_list(_args: argparse.Namespace) -> dict[str, Any]:
    p_root = projects_dir()
    builds = _list_test_builds()
    built_ids = {b.get("appId") for b in builds}
    items: list[dict[str, Any]] = []
    if p_root.is_dir():
        for entry in sorted(p_root.iterdir()):
            pfile = entry / "project.json"
            if not pfile.is_file():
                continue
            try:
                proj = json.loads(pfile.read_text(encoding="utf-8"))
                meta = proj.get("meta") or {}
                pid = str(meta.get("id") or entry.name)
                items.append(
                    {
                        "id": pid,
                        "name": str(meta.get("name") or pid),
                        "version": str(meta.get("version") or "1.0.0"),
                        "description": str(meta.get("description") or ""),
                        "category": str(meta.get("category") or "Utilities"),
                        "icon": str(meta.get("icon") or "layers"),
                        "pageCount": len(proj.get("pages") or []),
                        "updatedAt": str(proj.get("updatedAt") or ""),
                        "hasTestBuild": pid in built_ids,
                        "backendDir": str((proj.get("backend") or {}).get("sourceDir") or ""),
                    }
                )
            except Exception:
                continue
    return {"ok": True, "projects": items, "testBuilds": builds}


def cmd_create(args: argparse.Namespace) -> dict[str, Any]:
    pid = args.id.strip()
    pdir = _project_path(pid)
    if pdir.exists():
        raise FileExistsError(f"Project '{pid}' already exists.")
    name = (args.name or pid).strip()
    proj = make_template_project(pid, name, args.template, args.icon, args.backend_dir)
    (pdir / "custom").mkdir(parents=True, exist_ok=True)
    write_atomic(pdir / "project.json", json.dumps(proj, indent=2, ensure_ascii=False) + "\n")
    return {"ok": True, "project": proj, "projectDir": str(pdir)}


def cmd_load(args: argparse.Namespace) -> dict[str, Any]:
    proj, pdir, _ = _load_project(args.id.strip())
    return {"ok": True, "project": proj, "projectDir": str(pdir)}


def cmd_save(args: argparse.Namespace) -> dict[str, Any]:
    pid = args.id.strip()
    pdir = _project_path(pid)
    raw = sys.stdin.read()
    proj = json.loads(raw)
    if not isinstance(proj, dict):
        raise ValueError("Project JSON must be an object.")
    meta = proj.get("meta") or {}
    new_id = str(meta.get("id") or pid).strip()
    codegen.validate_module_id(new_id)
    proj["updatedAt"] = _now_iso()
    pdir.mkdir(parents=True, exist_ok=True)
    write_atomic(pdir / "project.json", json.dumps(proj, indent=2, ensure_ascii=False) + "\n")
    return {"ok": True, "updatedAt": proj["updatedAt"], "projectDir": str(pdir)}


def cmd_duplicate(args: argparse.Namespace) -> dict[str, Any]:
    src_proj, src_dir, _ = _load_project(args.id.strip())
    new_id = args.new_id.strip()
    dst_dir = _project_path(new_id)
    if dst_dir.exists():
        raise FileExistsError(f"Project '{new_id}' already exists.")
    shutil.copytree(src_dir, dst_dir, ignore=IGNORE_NAMES)
    src_proj["meta"]["id"] = new_id
    src_proj["meta"]["name"] = (args.new_name or f"{src_proj['meta'].get('name', new_id)} Copy").strip()
    src_proj["updatedAt"] = _now_iso()
    write_atomic(dst_dir / "project.json", json.dumps(src_proj, indent=2, ensure_ascii=False) + "\n")
    return {"ok": True, "project": src_proj, "projectDir": str(dst_dir)}


def cmd_delete(args: argparse.Namespace) -> dict[str, Any]:
    pdir = _project_path(args.id.strip())
    if not pdir.exists():
        raise FileNotFoundError(f"Project '{args.id}' does not exist.")
    shutil.rmtree(pdir)
    return {"ok": True, "deleted": args.id.strip()}


def _validate_custom_name(name: str) -> str:
    clean = (name or "").strip()
    if clean.endswith(".qml"):
        clean = clean[:-4]
    if not codegen.VALID_COMPONENT_RE.match(clean):
        raise ValueError(f"Custom component name '{name}' must be PascalCase (e.g. StatusMeter).")
    return clean


def cmd_custom_import(args: argparse.Namespace) -> dict[str, Any]:
    _, pdir, _ = _load_project(args.id.strip())
    src = Path(args.src).expanduser()
    if not src.is_file() or src.suffix != ".qml":
        raise FileNotFoundError(f"Custom QML file not found: {src}")
    cname = _validate_custom_name(args.name or src.stem)
    text = src.read_text(encoding="utf-8")
    dst = pdir / "custom" / f"{cname}.qml"
    write_atomic(dst, text)
    return {
        "ok": True,
        "name": cname,
        "fileName": dst.name,
        "path": str(dst),
        "props": codegen.parse_qml_properties(text),
        "warnings": codegen.lint_custom_qml(text),
    }


def cmd_custom_save(args: argparse.Namespace) -> dict[str, Any]:
    _, pdir, _ = _load_project(args.id.strip())
    cname = _validate_custom_name(args.name)
    text = sys.stdin.read()
    dst = pdir / "custom" / f"{cname}.qml"
    write_atomic(dst, text)
    return {
        "ok": True,
        "name": cname,
        "fileName": dst.name,
        "path": str(dst),
        "props": codegen.parse_qml_properties(text),
        "warnings": codegen.lint_custom_qml(text),
    }


def cmd_custom_read(args: argparse.Namespace) -> dict[str, Any]:
    _, pdir, _ = _load_project(args.id.strip())
    cname = _validate_custom_name(args.name)
    path = pdir / "custom" / f"{cname}.qml"
    if not path.is_file():
        raise FileNotFoundError(f"Custom component '{cname}' not found.")
    text = path.read_text(encoding="utf-8")
    return {
        "ok": True,
        "name": cname,
        "fileName": path.name,
        "path": str(path),
        "source": text,
        "props": codegen.parse_qml_properties(text),
        "warnings": codegen.lint_custom_qml(text),
    }


def cmd_custom_delete(args: argparse.Namespace) -> dict[str, Any]:
    _, pdir, _ = _load_project(args.id.strip())
    cname = _validate_custom_name(args.name)
    path = pdir / "custom" / f"{cname}.qml"
    if path.exists():
        path.unlink()
    return {"ok": True, "deleted": cname}


def _atomic_replace_dir(stage: Path, dest: Path) -> None:
    if dest.exists():
        if not dest.is_dir():
            raise PermissionError(f"Refusing to replace non-directory '{dest}'.")
        if any(dest.iterdir()) and not (dest / "module.json").is_file():
            raise PermissionError(
                f"Refusing to replace non-empty directory '{dest}' because it does not contain module.json."
            )
    dest.parent.mkdir(parents=True, exist_ok=True)
    backup = dest.parent / f".bak-{dest.name}-{int(time.time() * 1000)}"
    had_old = dest.exists()
    try:
        if had_old:
            os.replace(dest, backup)
        os.replace(stage, dest)
    except Exception:
        if had_old and backup.exists() and not dest.exists():
            os.replace(backup, dest)
        raise
    else:
        if backup.exists():
            shutil.rmtree(backup, ignore_errors=True)


def cmd_build(args: argparse.Namespace) -> dict[str, Any]:
    proj, pdir, custom_files = _load_project(args.id.strip())
    app_id = str((proj.get("meta") or {}).get("id") or "").strip()
    codegen.validate_module_id(app_id)
    target = args.target

    if target == "runtime":
        parent = runtime_root()
        dest = parent / app_id
        if dest.exists() and not (dest / MARKER_FILE).is_file():
            raise PermissionError(
                f"Refusing to overwrite '{dest}' because it was not built by Pailabs (missing {MARKER_FILE})."
            )
    else:
        raw_dest = (args.dest or "").strip()
        if not raw_dest:
            raise ValueError("Missing --dest for export build.")
        parent = Path(raw_dest).expanduser()
        dest = parent / app_id

    backend_src_raw = str((proj.get("backend") or {}).get("sourceDir") or "").strip()
    backend_src: Path | None = None
    if backend_src_raw:
        backend_src = Path(backend_src_raw).expanduser()
        if not backend_src.is_dir():
            raise FileNotFoundError(f"Backend source folder not found: {backend_src}")

    generated = codegen.generate_module(proj, custom_files)
    warnings: list[str] = []
    for cname, src in custom_files.items():
        for w in codegen.lint_custom_qml(src):
            warnings.append(f"{cname}: {w}")

    parent.mkdir(parents=True, exist_ok=True)
    stage = Path(tempfile.mkdtemp(prefix=f".pailabs-stage-{app_id}-", dir=str(parent)))
    files_written: list[str] = []
    backend_count = 0
    try:
        for rel_path, content in generated.items():
            out_path = stage / rel_path
            write_atomic(out_path, content)
            files_written.append(rel_path)

        if backend_src is not None:
            be_dst = stage / "backend"
            shutil.copytree(backend_src, be_dst, copy_function=shutil.copy2, ignore=IGNORE_NAMES)
            for p in sorted(be_dst.rglob("*")):
                if p.is_file():
                    backend_count += 1
                    files_written.append(str(p.relative_to(stage)))

        if target == "runtime":
            marker_payload = {
                "projectId": args.id.strip(),
                "appId": app_id,
                "name": (proj.get("meta") or {}).get("name", app_id),
                "version": (proj.get("meta") or {}).get("version", "1.0.0"),
                "builtAt": _now_iso(),
            }
            write_atomic(stage / MARKER_FILE, json.dumps(marker_payload, indent=2) + "\n")

        # Best-effort qmllint syntax scan on generated QML files
        qmllint = shutil.which("qmllint")
        if qmllint:
            qml_paths = [str(p) for p in sorted(stage.rglob("*.qml"))]
            if qml_paths:
                try:
                    res = subprocess.run([qmllint] + qml_paths, capture_output=True, text=True, timeout=10)
                    for line in (res.stderr or "").splitlines():
                        clean = line.strip()
                        if clean and "Failed to import qs" not in clean and "Warnings occurred" not in clean:
                            warnings.append(f"qmllint: {clean}")
                except Exception:
                    pass

        _atomic_replace_dir(stage, dest)
    except Exception:
        if stage.exists():
            shutil.rmtree(stage, ignore_errors=True)
        raise

    return {
        "ok": True,
        "appId": app_id,
        "target": target,
        "targetDir": str(dest),
        "files": sorted(files_written),
        "backendCopied": backend_src is not None,
        "backendFileCount": backend_count,
        "warnings": warnings[:30],
    }


def cmd_uninstall_test(args: argparse.Namespace) -> dict[str, Any]:
    app_id = args.app_id.strip()
    codegen.validate_module_id(app_id)
    dest = runtime_root() / app_id
    if not dest.exists():
        return {"ok": True, "removed": False, "appId": app_id}
    if not (dest / MARKER_FILE).is_file():
        raise PermissionError(f"Refusing to remove '{dest}' because it lacks {MARKER_FILE}.")
    shutil.rmtree(dest)
    return {"ok": True, "removed": True, "appId": app_id}


def cmd_open_external(args: argparse.Namespace) -> dict[str, Any]:
    target = Path(args.path).expanduser()
    if not target.exists():
        raise FileNotFoundError(f"Path not found: {target}")
    opener = shutil.which("xdg-open")
    if not opener:
        raise RuntimeError("xdg-open is not available on this system.")
    subprocess.Popen(
        [opener, str(target)],
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )
    return {"ok": True, "opened": str(target)}


def _run_portal_picker(title: str, start: str, directory: bool, file_filter: str = "") -> dict[str, Any]:
    if not start or not Path(start).is_dir():
        start = str(Path.home())
    env = os.environ.copy()
    env["GTK_USE_PORTAL"] = "1"
    zenity = shutil.which("zenity")
    kdialog = shutil.which("kdialog")
    if zenity:
        cmd = [zenity, "--file-selection", f"--title={title}", f"--filename={start.rstrip('/')}/"]
        if directory:
            cmd.append("--directory")
        elif file_filter:
            cmd.append(f"--file-filter={file_filter}")
        proc = subprocess.run(cmd, capture_output=True, text=True, env=env)
        if proc.returncode == 0:
            chosen = proc.stdout.strip()
            return {"ok": True, "path": chosen, "cancelled": not bool(chosen)}
        return {"ok": True, "path": "", "cancelled": True}
    if kdialog:
        if directory:
            cmd = [kdialog, "--getexistingdirectory", start, "--title", title]
        else:
            cmd = [kdialog, "--getopenfilename", start]
            if file_filter:
                cmd.append(file_filter)
            cmd.extend(["--title", title])
        proc = subprocess.run(cmd, capture_output=True, text=True, env=env)
        if proc.returncode == 0:
            chosen = proc.stdout.strip()
            return {"ok": True, "path": chosen, "cancelled": not bool(chosen)}
        return {"ok": True, "path": "", "cancelled": True}
    return {"ok": False, "error": "No system portal picker (zenity or kdialog) found."}


def cmd_pick_folder(args: argparse.Namespace) -> dict[str, Any]:
    return _run_portal_picker(args.title or "Select Folder", args.start or "", directory=True)


def cmd_pick_file(args: argparse.Namespace) -> dict[str, Any]:
    return _run_portal_picker(
        args.title or "Select File",
        args.start or "",
        directory=False,
        file_filter=args.filter or "",
    )


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="pailabs-cli.py")
    sub = parser.add_subparsers(dest="cmd", required=True)

    sub.add_parser("list")

    p_create = sub.add_parser("create")
    p_create.add_argument("--id", required=True)
    p_create.add_argument("--name", default="")
    p_create.add_argument("--template", default="blank", choices=["blank", "settings", "cli-tool"])
    p_create.add_argument("--icon", default="layers")
    p_create.add_argument("--backend-dir", default="")

    p_load = sub.add_parser("load")
    p_load.add_argument("--id", required=True)

    p_save = sub.add_parser("save")
    p_save.add_argument("--id", required=True)

    p_dup = sub.add_parser("duplicate")
    p_dup.add_argument("--id", required=True)
    p_dup.add_argument("--new-id", required=True)
    p_dup.add_argument("--new-name", default="")

    p_del = sub.add_parser("delete")
    p_del.add_argument("--id", required=True)

    p_ci = sub.add_parser("custom-import")
    p_ci.add_argument("--id", required=True)
    p_ci.add_argument("--src", required=True)
    p_ci.add_argument("--name", default="")

    p_cs = sub.add_parser("custom-save")
    p_cs.add_argument("--id", required=True)
    p_cs.add_argument("--name", required=True)

    p_cr = sub.add_parser("custom-read")
    p_cr.add_argument("--id", required=True)
    p_cr.add_argument("--name", required=True)

    p_cd = sub.add_parser("custom-delete")
    p_cd.add_argument("--id", required=True)
    p_cd.add_argument("--name", required=True)

    p_build = sub.add_parser("build")
    p_build.add_argument("--id", required=True)
    p_build.add_argument("--target", choices=["runtime", "export"], default="runtime")
    p_build.add_argument("--dest", default="")

    p_un = sub.add_parser("uninstall-test")
    p_un.add_argument("--app-id", required=True)

    p_op = sub.add_parser("open-external")
    p_op.add_argument("--path", required=True)

    p_pf = sub.add_parser("pick-folder")
    p_pf.add_argument("--title", default="Select Folder")
    p_pf.add_argument("--start", default="")

    p_pfile = sub.add_parser("pick-file")
    p_pfile.add_argument("--title", default="Select File")
    p_pfile.add_argument("--start", default="")
    p_pfile.add_argument("--filter", default="")

    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    handlers = {
        "list": cmd_list,
        "create": cmd_create,
        "load": cmd_load,
        "save": cmd_save,
        "duplicate": cmd_duplicate,
        "delete": cmd_delete,
        "custom-import": cmd_custom_import,
        "custom-save": cmd_custom_save,
        "custom-read": cmd_custom_read,
        "custom-delete": cmd_custom_delete,
        "build": cmd_build,
        "uninstall-test": cmd_uninstall_test,
        "open-external": cmd_open_external,
        "pick-folder": cmd_pick_folder,
        "pick-file": cmd_pick_file,
    }
    try:
        result = handlers[args.cmd](args)
        print(json.dumps(result, ensure_ascii=False))
        return 0
    except Exception as exc:
        print(json.dumps({"ok": False, "error": str(exc)}, ensure_ascii=False))
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
