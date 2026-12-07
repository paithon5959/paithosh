#!/usr/bin/env python3
"""Self-contained Hyprland workspace preset automation engine for Paithosh."""

from __future__ import annotations

import argparse
import json
import os
import re
import shlex
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from typing import Any

DEFAULT_SETTINGS: dict[str, Any] = {
    "keybindsEnabled": True,
    "modifier": "SUPER + ALT",
    "closeKey": "X",
    "stashWorkspace": "special:paithosh_auto_stash",
    "focusFirstWorkspace": True,
}

FIELD_CODE_RE = re.compile(r"\s+%[fFuUdDnNickvm]")
DANGLING_URL_FLAG_RE = re.compile(r"\s+--url(?:\s+--)?\s*$")


def clean_desktop_exec(raw: str) -> str:
    cleaned = FIELD_CODE_RE.sub("", raw).strip()
    cleaned = DANGLING_URL_FLAG_RE.sub("", cleaned).strip()
    return cleaned


def cfg_dir() -> Path:
    base = os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")
    return Path(base)


def data_dir() -> Path:
    return cfg_dir() / "paithosh" / "appconfig" / "automation"


def presets_path() -> Path:
    return data_dir() / "presets.json"


def session_path() -> Path:
    return data_dir() / "session.json"


def applied_binds_path() -> Path:
    return data_dir() / "applied_binds.json"


def default_shell_dir() -> Path:
    return Path.home() / "Projects" / "paithosh" / "shell"


def write_json_atomic(path: Path, payload: Any) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(prefix=path.name + ".", dir=str(path.parent))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(payload, f, indent=2, ensure_ascii=False)
            f.write("\n")
        os.replace(tmp_name, path)
    except Exception:
        try:
            os.unlink(tmp_name)
        except OSError:
            pass
        raise


def read_json(path: Path, default: Any) -> Any:
    if not path.exists():
        return default
    try:
        with path.open("r", encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return default


def normalize_settings(raw: Any) -> dict[str, Any]:
    s = dict(DEFAULT_SETTINGS)
    if isinstance(raw, dict):
        if "keybindsEnabled" in raw:
            s["keybindsEnabled"] = bool(raw["keybindsEnabled"])
        if isinstance(raw.get("modifier"), str) and raw["modifier"].strip():
            s["modifier"] = raw["modifier"].strip().upper()
        if isinstance(raw.get("closeKey"), str) and raw["closeKey"].strip():
            s["closeKey"] = raw["closeKey"].strip()
        if isinstance(raw.get("stashWorkspace"), str) and raw["stashWorkspace"].strip():
            s["stashWorkspace"] = raw["stashWorkspace"].strip()
        if "focusFirstWorkspace" in raw:
            s["focusFirstWorkspace"] = bool(raw["focusFirstWorkspace"])
    return s


def normalize_app(raw: Any) -> dict[str, Any] | None:
    if not isinstance(raw, dict):
        return None
    exec_cmd = str(raw.get("exec") or "").strip()
    wm_class = str(raw.get("wmClass") or "").strip()
    name = str(raw.get("name") or wm_class or exec_cmd).strip()
    if not exec_cmd and not wm_class:
        return None
    try:
        ws = int(raw.get("workspace", 1))
    except (TypeError, ValueError):
        ws = 1
    ws = max(1, min(10, ws))
    icon = str(raw.get("icon") or "bolt").strip() or "bolt"
    return {
        "name": name,
        "exec": exec_cmd,
        "wmClass": wm_class,
        "workspace": ws,
        "icon": icon,
    }


def normalize_preset(raw: Any, idx: int = 0) -> dict[str, Any] | None:
    if not isinstance(raw, dict):
        return None
    pid = str(raw.get("id") or f"preset-{idx + 1}").strip()
    name = str(raw.get("name") or f"Preset {idx + 1}").strip()
    icon = str(raw.get("icon") or "bolt").strip() or "bolt"
    try:
        slot = int(raw.get("slot", 0))
    except (TypeError, ValueError):
        slot = 0
    if slot < 0 or slot > 9:
        slot = 0
    try:
        focus_ws = int(raw.get("focusWorkspace", 1))
    except (TypeError, ValueError):
        focus_ws = 1
    focus_ws = max(1, min(10, focus_ws))
    apps: list[dict[str, Any]] = []
    for item in raw.get("apps") or []:
        norm = normalize_app(item)
        if norm is not None:
            apps.append(norm)
    return {
        "id": pid,
        "name": name,
        "icon": icon,
        "slot": slot,
        "focusWorkspace": focus_ws,
        "apps": apps,
    }


def load_config() -> dict[str, Any]:
    p = presets_path()
    if not p.exists():
        cfg = {
            "version": 1,
            "settings": dict(DEFAULT_SETTINGS),
            "presets": [],
        }
        write_json_atomic(p, cfg)
        return cfg
    raw = read_json(p, {})
    settings = normalize_settings(raw.get("settings"))
    presets: list[dict[str, Any]] = []
    seen_slots: set[int] = set()
    for i, item in enumerate(raw.get("presets") or []):
        np = normalize_preset(item, i)
        if np is None:
            continue
        if np["slot"] > 0:
            if np["slot"] in seen_slots:
                np["slot"] = 0
            else:
                seen_slots.add(np["slot"])
        presets.append(np)
    return {
        "version": 1,
        "settings": settings,
        "presets": presets,
    }


def load_session() -> dict[str, Any] | None:
    s = read_json(session_path(), None)
    return s if isinstance(s, dict) and s.get("activePresetId") else None


def get_status_payload() -> dict[str, Any]:
    cfg = load_config()
    return {
        "presets": cfg["presets"],
        "settings": cfg["settings"],
        "session": load_session(),
    }


def _client_ws_id(client: dict[str, Any]) -> int:
    ws = client.get("workspace")
    if isinstance(ws, dict):
        try:
            return int(ws.get("id", 0))
        except (TypeError, ValueError):
            return 0
    return 0


def _window_matches_app(win: dict[str, Any], needle: str, exact: bool) -> bool:
    if not needle:
        return False
    c1 = str(win.get("class") or "").strip().lower()
    c2 = str(win.get("initialClass") or "").strip().lower()
    if exact:
        return c1 == needle or c2 == needle
    return (needle in c1 if c1 else False) or (needle in c2 if c2 else False)


def match_preset_windows(
    preset_apps: list[dict[str, Any]],
    available_windows: list[dict[str, Any]],
) -> tuple[list[tuple[dict[str, Any], dict[str, Any]]], list[dict[str, Any]], list[dict[str, Any]]]:
    """Match preset apps against available Hyprland windows without double-claiming."""
    claimed: set[str] = set()
    reused: list[tuple[dict[str, Any], dict[str, Any]]] = []
    to_launch: list[dict[str, Any]] = []

    for app in preset_apps:
        needle = str(app.get("wmClass") or "").strip().lower()
        if not needle:
            exec_base = os.path.basename(str(app.get("exec") or "").split()[0]) if app.get("exec") else ""
            needle = exec_base.lower()

        matched = None
        for exact in (True, False):
            for win in available_windows:
                addr = str(win.get("address") or "")
                if not addr or addr in claimed:
                    continue
                if _window_matches_app(win, needle, exact=exact):
                    matched = win
                    break
            if matched is not None:
                break

        if matched is not None:
            claimed.add(str(matched["address"]))
            reused.append((app, matched))
        else:
            to_launch.append(app)

    unmatched = [w for w in available_windows if str(w.get("address") or "") not in claimed]
    return reused, to_launch, unmatched


def _lua_ws(ws: int | str) -> str:
    if isinstance(ws, int):
        return str(ws)
    s = str(ws).strip()
    if s.isdigit():
        return s
    return _lua_str(s)


def lua_move_window(addr: str, ws: int | str) -> str:
    return f"hl.dispatch(hl.dsp.window.move({{ workspace = {_lua_ws(ws)}, silent = true, window = {_lua_str('address:' + addr)} }}))"


def lua_close_window(addr: str) -> str:
    return f"hl.dispatch(hl.dsp.window.close({{ window = {_lua_str('address:' + addr)} }}))"


def lua_focus_workspace(ws: int | str) -> str:
    return f"hl.dispatch(hl.dsp.focus({{ workspace = {_lua_ws(ws)} }}))"


def lua_exec_on_workspace(ws: int, exec_cmd: str) -> str:
    return f"hl.dispatch(hl.dsp.exec_cmd({_lua_str(f'[workspace {ws} silent] {exec_cmd}')}))"


def plan_activation(
    preset: dict[str, Any],
    current_clients: list[dict[str, Any]],
    active_ws: int,
    existing_session: dict[str, Any] | None,
    stash_ws: str,
    focus_first_ws: bool = True,
) -> dict[str, Any]:
    live_by_addr: dict[str, dict[str, Any]] = {}
    for c in current_clients:
        addr = str(c.get("address") or "")
        if addr:
            live_by_addr[addr] = c

    if existing_session is None:
        original_active_ws = active_ws if active_ws > 0 else 1
        original_windows: list[dict[str, Any]] = []
        for c in current_clients:
            addr = str(c.get("address") or "")
            ws_id = _client_ws_id(c)
            if addr and ws_id > 0:
                original_windows.append(
                    {
                        "address": addr,
                        "class": str(c.get("class") or ""),
                        "initialClass": str(c.get("initialClass") or ""),
                        "pid": int(c.get("pid") or 0),
                        "workspaceId": ws_id,
                    }
                )
        pool = list(original_windows)
        prev_launched_live: set[str] = set()
    else:
        original_active_ws = int(existing_session.get("originalActiveWorkspace") or 1)
        original_windows = [
            w for w in (existing_session.get("originalWindows") or [])
            if str(w.get("address") or "") in live_by_addr
        ]
        pool = list(original_windows)
        prev_launched_live = set()
        for addr in existing_session.get("launchedAddresses") or []:
            if addr in live_by_addr:
                c = live_by_addr[addr]
                prev_launched_live.add(addr)
                pool.append(
                    {
                        "address": addr,
                        "class": str(c.get("class") or ""),
                        "initialClass": str(c.get("initialClass") or ""),
                        "pid": int(c.get("pid") or 0),
                        "workspaceId": _client_ws_id(c),
                    }
                )

    apps = preset.get("apps") or []
    reused_pairs, to_launch, unmatched = match_preset_windows(apps, pool)

    original_addr_set = {str(w["address"]) for w in original_windows}
    reused_orig_addrs: list[str] = []
    kept_launched_addrs: list[str] = []
    move_commands: list[str] = []

    for app, win in reused_pairs:
        addr = str(win["address"])
        target_ws = int(app.get("workspace") or 1)
        move_commands.append(lua_move_window(addr, target_ws))
        if addr in original_addr_set:
            reused_orig_addrs.append(addr)
        elif addr in prev_launched_live:
            kept_launched_addrs.append(addr)

    stashed_addrs: list[str] = []
    close_addresses: list[str] = []
    for win in unmatched:
        addr = str(win["address"])
        if addr in prev_launched_live:
            close_addresses.append(addr)
        elif addr in original_addr_set:
            stashed_addrs.append(addr)
            move_commands.append(lua_move_window(addr, stash_ws))

    focus_ws = int(preset.get("focusWorkspace") or 0)
    if focus_ws <= 0 and apps:
        focus_ws = int(apps[0].get("workspace") or 1)
    if focus_first_ws and focus_ws > 0:
        move_commands.append(lua_focus_workspace(focus_ws))

    new_session = {
        "activePresetId": preset["id"],
        "activePresetName": preset["name"],
        "activePresetIcon": preset.get("icon") or "bolt",
        "activatedAt": int(time.time()),
        "originalActiveWorkspace": original_active_ws,
        "originalWindows": original_windows,
        "reusedAddresses": reused_orig_addrs,
        "stashedAddresses": stashed_addrs,
        "launchedAddresses": kept_launched_addrs,
    }

    return {
        "close_addresses": close_addresses,
        "move_commands": move_commands,
        "launch_apps": to_launch,
        "new_session": new_session,
    }


def plan_close(session: dict[str, Any], current_clients: list[dict[str, Any]]) -> list[str]:
    live_addrs = {str(c.get("address") or "") for c in current_clients if c.get("address")}
    orig_ws_by_addr = {
        str(w.get("address") or ""): int(w.get("workspaceId") or 1)
        for w in (session.get("originalWindows") or [])
        if w.get("address")
    }

    cmds: list[str] = []
    for addr in session.get("launchedAddresses") or []:
        if addr in live_addrs:
            cmds.append(lua_close_window(addr))

    restore_addrs = list(session.get("reusedAddresses") or []) + list(session.get("stashedAddresses") or [])
    for addr in restore_addrs:
        if addr in live_addrs:
            ws_id = max(1, orig_ws_by_addr.get(addr, 1))
            cmds.append(lua_move_window(addr, ws_id))

    orig_active = int(session.get("originalActiveWorkspace") or 1)
    if orig_active > 0:
        cmds.append(lua_focus_workspace(orig_active))
    return cmds


def _hypr_mod_string(modifier: str) -> str:
    tokens = [t.strip().upper() for t in modifier.replace("+", " ").split() if t.strip()]
    return " ".join(tokens)


def _lua_bind_combo(modifier: str, key: str) -> str:
    tokens = [t.strip().upper() for t in modifier.replace("+", " ").split() if t.strip()]
    tokens.append(key.strip())
    return " + ".join(tokens)


def _shell_quote(s: str) -> str:
    return shlex.quote(s)


def generate_automation_lua(
    presets: list[dict[str, Any]],
    settings: dict[str, Any],
    script_path: str,
    shell_dir: str,
) -> tuple[str, list[tuple[str, str]]]:
    """Return (lua_file_content, list_of_(hypr_bind_spec, shell_cmd))."""
    if not settings.get("keybindsEnabled", True):
        return (
            "-- Paithosh Automation Keybindings (disabled)\n",
            [],
        )

    modifier = str(settings.get("modifier") or "SUPER + ALT")
    close_key = str(settings.get("closeKey") or "X").strip()
    hypr_mod = _hypr_mod_string(modifier)

    lines = [
        "-- Paithosh Automation Keybindings (auto-generated)",
        "local function q(s) return \"'\" .. tostring(s):gsub(\"'\", \"'\\\\''\") .. \"'\" end",
        f"local autoCmd = \"python3 \" .. q({_lua_str(script_path)})",
        f"local shellArg = \" --notify-shell --shell-dir \" .. q({_lua_str(shell_dir)})",
        "",
    ]
    live_binds: list[tuple[str, str]] = []

    slotted = sorted([p for p in presets if int(p.get("slot") or 0) > 0], key=lambda p: int(p["slot"]))
    for p in slotted:
        slot = int(p["slot"])
        combo = _lua_bind_combo(modifier, str(slot))
        exec_str = (
            f"python3 {_shell_quote(script_path)} activate --slot {slot} "
            f"--notify-shell --shell-dir {_shell_quote(shell_dir)}"
        )
        lines.append(
            f'hl.bind({_lua_str(combo)}, hl.dsp.exec_cmd(autoCmd .. " activate --slot {slot}" .. shellArg))'
        )
        live_binds.append((combo, exec_str))

    if close_key:
        close_combo = _lua_bind_combo(modifier, close_key)
        close_exec = (
            f"python3 {_shell_quote(script_path)} close "
            f"--notify-shell --shell-dir {_shell_quote(shell_dir)}"
        )
        lines.append(
            f'hl.bind({_lua_str(close_combo)}, hl.dsp.exec_cmd(autoCmd .. " close" .. shellArg))'
        )
        live_binds.append((close_combo, close_exec))

    lines.append("")
    return "\n".join(lines), live_binds


def _lua_str(s: str) -> str:
    escaped = s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")
    return f'"{escaped}"'


def _run_hyprctl(args: list[str]) -> tuple[int, str]:
    try:
        res = subprocess.run(
            ["hyprctl", *args],
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        )
        return res.returncode, res.stdout
    except Exception:
        return 1, ""


def _hypr_clients() -> list[dict[str, Any]]:
    rc, out = _run_hyprctl(["clients", "-j"])
    if rc != 0 or not out.strip():
        return []
    try:
        data = json.loads(out)
        return data if isinstance(data, list) else []
    except Exception:
        return []


def _hypr_active_workspace() -> int:
    rc, out = _run_hyprctl(["activeworkspace", "-j"])
    if rc != 0 or not out.strip():
        return 1
    try:
        data = json.loads(out)
        return int(data.get("id", 1))
    except Exception:
        return 1


def _hypr_eval(lua_statements: list[str]) -> tuple[int, str]:
    stmts = [s.strip() for s in lua_statements if s and s.strip()]
    if not stmts:
        return 0, ""
    return _run_hyprctl(["eval", "; ".join(stmts)])


def _hypr_batch(commands: list[str]) -> None:
    _hypr_eval(commands)


def _notify_shell(shell_dir: str) -> None:
    try:
        subprocess.Popen(
            ["qs", "-p", shell_dir, "ipc", "call", "paithosh", "moduleEmit", "automation:sync", ""],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
    except Exception:
        pass


def cmd_activate(preset_id: str | None, slot: int | None, notify_shell: bool, shell_dir: str) -> int:
    cfg = load_config()
    presets = cfg["presets"]
    settings = cfg["settings"]

    target = None
    if preset_id:
        for p in presets:
            if p["id"] == preset_id:
                target = p
                break
    elif slot is not None:
        for p in presets:
            if int(p.get("slot") or 0) == slot:
                target = p
                break

    if target is None:
        print(json.dumps({"error": "Preset not found", **get_status_payload()}))
        return 1

    clients = _hypr_clients()
    active_ws = _hypr_active_workspace()
    existing = load_session()
    plan = plan_activation(
        target,
        clients,
        active_ws,
        existing,
        settings["stashWorkspace"],
        settings["focusFirstWorkspace"],
    )

    pre_addrs = {str(c.get("address") or "") for c in clients if c.get("address")}

    batch_cmds: list[str] = []
    for addr in plan["close_addresses"]:
        batch_cmds.append(lua_close_window(addr))
    batch_cmds.extend(plan["move_commands"])
    _hypr_eval(batch_cmds)

    launch_apps = plan["launch_apps"]
    launch_stmts: list[str] = []
    for app in launch_apps:
        exec_cmd = clean_desktop_exec(str(app.get("exec") or ""))
        if not exec_cmd:
            continue
        ws = int(app.get("workspace") or 1)
        launch_stmts.append(lua_exec_on_workspace(ws, exec_cmd))
    if launch_stmts:
        _hypr_eval(launch_stmts)

    new_session = plan["new_session"]
    write_json_atomic(session_path(), new_session)
    if notify_shell:
        _notify_shell(shell_dir)

    if launch_apps:
        focus_ws = int(target.get("focusWorkspace") or 0)
        if focus_ws <= 0 and (target.get("apps") or []):
            focus_ws = int(target["apps"][0].get("workspace") or 1)
        enforce_focus = bool(settings.get("focusFirstWorkspace", True)) and focus_ws > 0
        launched_ws_set = {int(a.get("workspace") or 1) for a in launch_apps}

        pending = list(launch_apps)
        deadline = time.monotonic() + 10.0
        settle_until = 0.0
        seen_new: set[str] = set()
        session_dirty = False

        while time.monotonic() < deadline:
            if not pending and settle_until > 0.0 and time.monotonic() >= settle_until:
                break
            time.sleep(0.25)
            now_clients = _hypr_clients()
            live_now = {str(c.get("address") or "") for c in now_clients if c.get("address")}
            fresh = [
                c for c in now_clients
                if str(c.get("address") or "") not in pre_addrs
                and str(c.get("address") or "") not in seen_new
            ]
            if not fresh:
                if enforce_focus:
                    cur_ws = _hypr_active_workspace()
                    if cur_ws != focus_ws and cur_ws in launched_ws_set:
                        _hypr_eval([lua_focus_workspace(focus_ws)])
                continue

            fix_moves: list[str] = []
            # 1) Match against still-pending apps first
            if pending:
                reused_new, still_pending, fresh_rem = match_preset_windows(pending, fresh)
                for app, win in reused_new:
                    addr = str(win["address"])
                    seen_new.add(addr)
                    new_session["launchedAddresses"].append(addr)
                    session_dirty = True
                    target_ws = int(app.get("workspace") or 1)
                    if _client_ws_id(win) != target_ws:
                        fix_moves.append(lua_move_window(addr, target_ws))
                pending = still_pending
                if not pending:
                    # Wait briefly after last launch to catch splash -> main window swaps (e.g. Discord)
                    settle_until = time.monotonic() + 4.0
            else:
                fresh_rem = fresh

            # 2) Catch secondary/replacement windows (e.g. Discord main window after splash closes)
            if fresh_rem:
                extra_matched, _, _ = match_preset_windows(launch_apps, fresh_rem)
                for app, win in extra_matched:
                    addr = str(win["address"])
                    seen_new.add(addr)
                    new_session["launchedAddresses"].append(addr)
                    session_dirty = True
                    target_ws = int(app.get("workspace") or 1)
                    if _client_ws_id(win) != target_ws:
                        fix_moves.append(lua_move_window(addr, target_ws))
                    if not pending:
                        settle_until = max(settle_until, time.monotonic() + 2.0)

            if enforce_focus:
                cur_ws = _hypr_active_workspace()
                if cur_ws != focus_ws and cur_ws in launched_ws_set:
                    fix_moves.append(lua_focus_workspace(focus_ws))

            if fix_moves:
                _hypr_eval(fix_moves)

            # Prune dead splash addresses from launchedAddresses
            pruned = [a for a in new_session["launchedAddresses"] if a in live_now]
            if len(pruned) != len(new_session["launchedAddresses"]):
                new_session["launchedAddresses"] = pruned
                session_dirty = True

            if session_dirty:
                write_json_atomic(session_path(), new_session)
                session_dirty = False

        if not new_session["launchedAddresses"]:
            now_clients = _hypr_clients()
            for c in now_clients:
                addr = str(c.get("address") or "")
                if addr and addr not in pre_addrs and _client_ws_id(c) > 0:
                    new_session["launchedAddresses"].append(addr)
            write_json_atomic(session_path(), new_session)

    if notify_shell:
        _notify_shell(shell_dir)

    print(json.dumps(get_status_payload(), ensure_ascii=False))
    return 0


def cmd_close(notify_shell: bool, shell_dir: str) -> int:
    session = load_session()
    if session is not None:
        clients = _hypr_clients()
        cmds = plan_close(session, clients)
        _hypr_batch(cmds)
        try:
            session_path().unlink(missing_ok=True)
        except OSError:
            pass
    if notify_shell:
        _notify_shell(shell_dir)
    print(json.dumps(get_status_payload(), ensure_ascii=False))
    return 0


def _index_desktop_entries() -> list[dict[str, str]]:
    dirs = [
        Path.home() / ".local" / "share" / "applications",
        Path("/usr/local/share/applications"),
        Path("/usr/share/applications"),
    ]
    entries: list[dict[str, str]] = []
    for d in dirs:
        if not d.is_dir():
            continue
        for f in d.glob("*.desktop"):
            try:
                text = f.read_text(encoding="utf-8", errors="ignore")
            except OSError:
                continue
            in_main = False
            name = ""
            exec_line = ""
            wm_class = ""
            no_display = False
            for line in text.splitlines():
                line = line.strip()
                if not line or line.startswith("#"):
                    continue
                if line.startswith("["):
                    in_main = line == "[Desktop Entry]"
                    continue
                if not in_main or "=" not in line:
                    continue
                k, v = line.split("=", 1)
                if k == "Name" and not name:
                    name = v.strip()
                elif k == "Exec" and not exec_line:
                    exec_line = clean_desktop_exec(v)
                elif k == "StartupWMClass" and not wm_class:
                    wm_class = v.strip()
                elif k == "NoDisplay" and v.strip().lower() == "true":
                    no_display = True
            if no_display or not exec_line:
                continue
            entries.append(
                {
                    "stem": f.stem.lower(),
                    "name": name or f.stem,
                    "exec": exec_line,
                    "wmClass": wm_class.lower(),
                }
            )
    return entries


def cmd_capture(preset_name: str) -> int:
    clients = _hypr_clients()
    entries = _index_desktop_entries()
    apps: list[dict[str, Any]] = []
    seen_keys: set[tuple[str, int]] = set()
    first_ws = 1

    for c in clients:
        ws_id = _client_ws_id(c)
        if ws_id <= 0 or ws_id > 10:
            continue
        cls = str(c.get("class") or c.get("initialClass") or "").strip()
        if not cls:
            continue
        key = (cls.lower(), ws_id)
        if key in seen_keys:
            continue
        seen_keys.add(key)
        if not apps:
            first_ws = ws_id

        cls_l = cls.lower()
        matched_entry = None
        for e in entries:
            if e["wmClass"] == cls_l or e["stem"] == cls_l:
                matched_entry = e
                break
        if matched_entry is None:
            for e in entries:
                exec_bin = os.path.basename(e["exec"].split()[0]).lower() if e["exec"].split() else ""
                if exec_bin == cls_l or cls_l in e["stem"]:
                    matched_entry = e
                    break

        apps.append(
            {
                "name": matched_entry["name"] if matched_entry else cls,
                "exec": matched_entry["exec"] if matched_entry else cls.lower(),
                "wmClass": cls,
                "workspace": ws_id,
                "icon": "bolt",
            }
        )

    preset = {
        "id": f"captured-{int(time.time())}",
        "name": preset_name or "Captured Layout",
        "icon": "layout",
        "slot": 0,
        "focusWorkspace": first_ws,
        "apps": apps,
    }
    print(json.dumps(preset, ensure_ascii=False))
    return 0


def cmd_sync_binds(clear_only: bool, script_path: str, shell_dir: str) -> int:
    if not Path(script_path).is_file():
        script_path = str(Path(__file__).resolve())
    cfg = load_config()
    presets = [] if clear_only else cfg["presets"]
    settings = dict(cfg["settings"])
    if clear_only:
        settings["keybindsEnabled"] = False

    lua_content, live_binds = generate_automation_lua(presets, settings, script_path, shell_dir)
    hypr_cfg = cfg_dir() / "hypr"
    auto_lua_path = hypr_cfg / "config" / "automation.lua"
    auto_lua_path.parent.mkdir(parents=True, exist_ok=True)
    tmp_fd, tmp_lua = tempfile.mkstemp(prefix="automation.lua.", dir=str(auto_lua_path.parent))
    with os.fdopen(tmp_fd, "w", encoding="utf-8") as f:
        f.write(lua_content)
    os.replace(tmp_lua, auto_lua_path)

    hyprland_lua = hypr_cfg / "hyprland.lua"
    if hyprland_lua.exists():
        txt = hyprland_lua.read_text(encoding="utf-8")
        if "config.automation" not in txt:
            if not txt.endswith("\n"):
                txt += "\n"
            txt += 'pcall(require, "config.automation")\n'
            hyprland_lua.write_text(txt, encoding="utf-8")

    prev_combos = read_json(applied_binds_path(), [])
    unbind_set: list[str] = []
    if isinstance(prev_combos, list):
        for combo in prev_combos:
            if isinstance(combo, str) and combo.strip() and "," not in combo and combo not in unbind_set:
                unbind_set.append(combo)
    for combo, _ in live_binds:
        if combo not in unbind_set:
            unbind_set.append(combo)

    eval_stmts: list[str] = [f"hl.unbind({_lua_str(c)})" for c in unbind_set]
    new_combos: list[str] = []
    for combo, cmd in live_binds:
        new_combos.append(combo)
        eval_stmts.append(f"hl.bind({_lua_str(combo)}, hl.dsp.exec_cmd({_lua_str(cmd)}))")

    _hypr_eval(eval_stmts)
    write_json_atomic(applied_binds_path(), new_combos)
    return 0


def cmd_save(script_path: str, shell_dir: str) -> int:
    raw_txt = sys.stdin.read()
    try:
        raw = json.loads(raw_txt)
    except Exception as exc:
        print(json.dumps({"error": f"Invalid JSON: {exc}"}))
        return 1

    settings = normalize_settings(raw.get("settings"))
    presets: list[dict[str, Any]] = []
    seen_slots: set[int] = set()
    for i, item in enumerate(raw.get("presets") or []):
        np = normalize_preset(item, i)
        if np is None:
            continue
        if np["slot"] > 0:
            if np["slot"] in seen_slots:
                np["slot"] = 0
            else:
                seen_slots.add(np["slot"])
        presets.append(np)

    payload = {
        "version": 1,
        "settings": settings,
        "presets": presets,
    }
    write_json_atomic(presets_path(), payload)
    cmd_sync_binds(clear_only=False, script_path=script_path, shell_dir=shell_dir)
    print(json.dumps(get_status_payload(), ensure_ascii=False))
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="paithosh-automation")
    sub = parser.add_subparsers(dest="cmd", required=True)

    sub.add_parser("status")

    p_save = sub.add_parser("save")
    p_save.add_argument("--stdin", action="store_true")
    p_save.add_argument("--script-path", default=str(Path(__file__).resolve()))
    p_save.add_argument("--shell-dir", default=str(default_shell_dir()))

    p_act = sub.add_parser("activate")
    p_act.add_argument("--id", dest="preset_id", default=None)
    p_act.add_argument("--slot", type=int, default=None)
    p_act.add_argument("--notify-shell", action="store_true")
    p_act.add_argument("--shell-dir", default=str(default_shell_dir()))

    p_cls = sub.add_parser("close")
    p_cls.add_argument("--notify-shell", action="store_true")
    p_cls.add_argument("--shell-dir", default=str(default_shell_dir()))

    p_cap = sub.add_parser("capture")
    p_cap.add_argument("--name", default="Captured Layout")

    p_sync = sub.add_parser("sync-binds")
    p_sync.add_argument("--clear", action="store_true")
    p_sync.add_argument("--script-path", default=str(Path(__file__).resolve()))
    p_sync.add_argument("--shell-dir", default=str(default_shell_dir()))

    args = parser.parse_args(argv)
    if args.cmd == "status":
        print(json.dumps(get_status_payload(), ensure_ascii=False))
        return 0
    if args.cmd == "save":
        return cmd_save(args.script_path, args.shell_dir)
    if args.cmd == "activate":
        return cmd_activate(args.preset_id, args.slot, args.notify_shell, args.shell_dir)
    if args.cmd == "close":
        return cmd_close(args.notify_shell, args.shell_dir)
    if args.cmd == "capture":
        return cmd_capture(args.name)
    if args.cmd == "sync-binds":
        return cmd_sync_binds(args.clear, args.script_path, args.shell_dir)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
