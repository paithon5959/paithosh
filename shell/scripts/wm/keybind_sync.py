#!/usr/bin/env python3
"""Cross-WM keybind synchronization engine (Hyprland binds.lua as canonical source of truth).

Translates canonical Paithosh keybinds into native Labwc (rc.xml) and MangoWM (paithosh.conf)
bindings, automatically hiding/omitting binds that are not supported on the target WM.
"""

from __future__ import annotations

import os
import re
import shlex
import shutil
import subprocess
from pathlib import Path
from xml.sax.saxutils import escape as xml_escape

KEYBIND_BEGIN_XML = "<!-- PAITHOSH:KEYBINDS:BEGIN -->"
KEYBIND_END_XML = "<!-- PAITHOSH:KEYBINDS:END -->"
KEYBIND_BEGIN_CONF = "# PAITHOSH:KEYBINDS:BEGIN"
KEYBIND_END_CONF = "# PAITHOSH:KEYBINDS:END"

DEFAULT_PROGRAMS = {
    "terminal": "kitty",
    "fileManager": "nautilus",
    "menu": "rofi -show drun",
}


def cfg_home() -> Path:
    return Path(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"))


def _atomic_write(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(f".{path.name}.tmp.{os.getpid()}")
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(text)
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp, path)


def _expand_shell_command(bind: dict, shell_dir: str, wm: str) -> str:
    """Resolve a canonical bind's command/actionLua into an executable shell command."""
    action_lua = str(bind.get("actionLua") or "").strip()
    cmd = str(bind.get("command") or "").strip()
    qs_ipc = f"qs -p {shlex.quote(shell_dir)} ipc call paithosh "
    shot_sh = os.path.join(shell_dir, "scripts", "screenshot.sh")

    # Route grim/slurp screenshot binds through unified screenshot.sh helper (avoids shell/pipeline races)
    combined = f"{action_lua} {cmd}"
    if "grim" in combined and "slurp" in combined and "wl-copy" in combined:
        return f"{shlex.quote(shot_sh)} region-clip {shlex.quote(shell_dir)}"
    if "grim" in combined and "slurp" not in combined and "wl-copy" in combined and "activewindow" not in combined:
        return f"{shlex.quote(shot_sh)} full-clip {shlex.quote(shell_dir)}"
    if "grim" in combined and "slurp" in combined and "Screenshots" in combined:
        return f"{shlex.quote(shot_sh)} region-save {shlex.quote(shell_dir)}"
    if "grim" in combined and "slurp" not in combined and "Screenshots" in combined:
        return f"{shlex.quote(shot_sh)} full-save {shlex.quote(shell_dir)}"

    if "programs.terminal" in action_lua:
        return DEFAULT_PROGRAMS["terminal"]
    if "programs.fileManager" in action_lua:
        return DEFAULT_PROGRAMS["fileManager"]
    if "programs.menu" in action_lua:
        return DEFAULT_PROGRAMS["menu"]

    # Hyprland exit command -> target WM exit
    if "hyprshutdown" in action_lua or "hyprctl dispatch exit" in action_lua or "hyprshutdown" in cmd:
        if wm == "labwc":
            return "labwc --exit"
        if wm == "mangowm":
            return "mmsg -d quit"

    # Resolve qsIpc .. "..." concatenations if command wasn't already expanded
    if not cmd and "qsIpc" in action_lua:
        m = re.search(r'qsIpc\s*\.\.\s*"([^"]+)"', action_lua)
        if m:
            cmd = qs_ipc + m.group(1)
    elif cmd and "qsIpc" in cmd:
        cmd = cmd.replace("qsIpc .. ", qs_ipc).replace("qsIpc", qs_ipc)

    # Expand leading qs ipc call if stored as short IPC call
    if cmd.startswith("qs -p ") or cmd.startswith("qs ipc "):
        return cmd
    if cmd and "qsIpc" in action_lua and not cmd.startswith("qs "):
        if "&&" not in cmd:
            return qs_ipc + cmd
    return cmd


def _classify_wm_action(bind: dict) -> tuple[str, str]:
    """Return (kind, arg) for a canonical Hyprland bind."""
    action_lua = str(bind.get("actionLua") or "").strip()
    cmd = str(bind.get("command") or "").strip()
    combos = bind.get("combos") or []

    # Built-in synthetic entries from paithosh-keybinds.py
    bid = str(bind.get("id") or "")
    if bid == "builtin_super_tap" or action_lua == "__BUILTIN_SUPER_TAP__":
        return ("super_tap", "")
    if bid == "builtin_ws_loop":
        return ("ws_loop", "")

    # Mouse-only drag/resize binds
    for c in combos:
        if c.get("mouse") or "mouse:" in str(c.get("combo") or "").lower():
            return ("mouse_wm", "")

    # Super tap/release IPC (Hyprland-specific key-release trigger)
    if "superPressed" in action_lua or "superReleased" in action_lua or "superPressed" in cmd or "superReleased" in cmd:
        return ("super_tap", "")

    # Hyprland-only features
    if "toggleMouseEmu" in action_lua or "toggleMouseEmu" in cmd:
        return ("hypr_only", "mouse_emu")
    if "hyprctl activewindow" in action_lua or "hyprctl activewindow" in cmd:
        return ("hypr_only", "activewindow_shot")

    # Window & layout dispatchers
    if "hl.dsp.window.close" in action_lua:
        return ("win_close", "")
    if "hl.dsp.window.kill" in action_lua:
        return ("win_kill", "")
    if "hl.dsp.window.fullscreen" in action_lua:
        return ("win_fullscreen", "")
    if "hl.dsp.window.float" in action_lua:
        return ("win_float", "")
    if "hl.dsp.window.pseudo" in action_lua:
        return ("win_pseudo", "")
    if "togglesplit" in action_lua:
        return ("win_split", "")
    if "hl.dsp.window.drag" in action_lua or "hl.dsp.window.resize" in action_lua:
        return ("mouse_wm", "")

    m_dir = re.search(r'hl\.dsp\.focus\(\{\s*direction\s*=\s*"(left|right|up|down)"', action_lua)
    if m_dir:
        return ("focus_dir", m_dir.group(1))

    m_mdir = re.search(r'hl\.dsp\.window\.move\(\{\s*direction\s*=\s*"(left|right|up|down)"', action_lua)
    if m_mdir:
        return ("move_dir", m_mdir.group(1))

    m_ws = re.search(r'hl\.dsp\.focus\(\{\s*workspace\s*=\s*"?(e\+1|e-1|\d+)"?', action_lua)
    if m_ws:
        return ("focus_ws", m_ws.group(1))

    m_mws = re.search(r'hl\.dsp\.window\.move\(\{\s*workspace\s*=\s*"?(\d+)"?', action_lua)
    if m_mws:
        return ("move_ws", m_mws.group(1))

    if "hyprshutdown" in action_lua or "hyprctl dispatch exit" in action_lua:
        return ("wm_exit", "")

    if "hl.dsp.exec_cmd" in action_lua or cmd:
        return ("exec", "")

    return ("unknown", "")


def is_bind_supported(bind: dict, wm: str) -> bool:
    """Return True if a canonical Hyprland bind is supported on the target WM.
    Unsupported binds are hidden in UI and omitted when syncing that WM's config.
    """
    wm_norm = (wm or "hyprland").strip().lower()
    if wm_norm == "hyprland":
        return True

    kind, _ = _classify_wm_action(bind)
    if kind in ("mouse_wm", "super_tap", "hypr_only", "win_pseudo", "win_split", "unknown"):
        return False

    if wm_norm == "labwc":
        # Labwc is stacking-only: no tiling float toggle or directional tile focus/move
        if kind in ("win_float", "move_dir", "focus_dir"):
            return False
        return True

    if wm_norm == "mangowm":
        return True

    return True


_LABWC_MOD_MAP = {
    "SUPER": "W",
    "META": "W",
    "WIN": "W",
    "CTRL": "C",
    "CONTROL": "C",
    "ALT": "A",
    "SHIFT": "S",
}

_KEY_CASE_MAP = {
    "left": "Left",
    "right": "Right",
    "up": "Up",
    "down": "Down",
    "space": "space",
    "return": "Return",
    "enter": "Return",
    "escape": "Escape",
    "esc": "Escape",
    "tab": "Tab",
    "backspace": "BackSpace",
    "delete": "Delete",
    "print": "Print",
}


def _normalize_key_sym(key: str) -> str:
    k = key.strip()
    if not k:
        return ""
    low = k.lower()
    if low in _KEY_CASE_MAP:
        return _KEY_CASE_MAP[low]
    if k.startswith("XF86"):
        return k
    if len(k) == 1:
        return k.lower()
    return k


def translate_combo_labwc(combo: str) -> str:
    parts = [p.strip() for p in str(combo or "").split("+") if p.strip()]
    if not parts:
        return ""
    mods: list[str] = []
    key = ""
    for idx, tok in enumerate(parts):
        up = tok.upper()
        if idx < len(parts) - 1 and up in _LABWC_MOD_MAP:
            m = _LABWC_MOD_MAP[up]
            if m not in mods:
                mods.append(m)
        else:
            key = _normalize_key_sym(tok)
    if not key:
        return ""
    return "-".join(mods + [key]) if mods else key


def translate_combo_mango(combo: str) -> tuple[str, str]:
    parts = [p.strip() for p in str(combo or "").split("+") if p.strip()]
    if not parts:
        return ("", "")
    mods: list[str] = []
    key = ""
    for idx, tok in enumerate(parts):
        up = tok.upper()
        if idx < len(parts) - 1 and up in ("SUPER", "CTRL", "ALT", "SHIFT"):
            if up not in mods:
                mods.append(up)
        else:
            key = _normalize_key_sym(tok)
    if not key:
        return ("", "")
    return ("+".join(mods) if mods else "NONE", key)


def _wrap_shell_if_needed(cmd: str) -> str:
    """Wrap commands using shell syntax (pipes, &&, $(), redirections, ~) in sh -c."""
    if not cmd or cmd.startswith("sh -c ") or cmd.startswith("bash -c "):
        return cmd
    # Ensure slurp completes & succeeds before grim | wl-copy && notifyStatus runs
    if 'grim -g "$(slurp)"' in cmd:
        cmd = cmd.replace('grim -g "$(slurp)"', 'g="$(slurp)" && [ -n "$g" ] && grim -g "$g"')
    if any(tok in cmd for tok in ("|", "&&", "||", ";", "$(", "`", ">", "<", "~")):
        return f"sh -c {shlex.quote(cmd)}"
    return cmd


def render_labwc_keybinds_xml(binds: list[dict], shell_dir: str) -> str:
    lines: list[str] = [f"    {KEYBIND_BEGIN_XML}"]
    seen_keys: set[str] = set()

    for b in binds:
        if not isinstance(b, dict) or not is_bind_supported(b, "labwc"):
            continue
        kind, arg = _classify_wm_action(b)
        if kind == "ws_loop":
            for i in range(1, 5):
                k_go = f"W-{i}"
                k_mv = f"W-S-{i}"
                if k_go not in seen_keys:
                    seen_keys.add(k_go)
                    lines.append(f'    <keybind key="{k_go}">')
                    lines.append(f'      <action name="GoToDesktop" to="{i}" />')
                    lines.append("    </keybind>")
                if k_mv not in seen_keys:
                    seen_keys.add(k_mv)
                    lines.append(f'    <keybind key="{k_mv}">')
                    lines.append(f'      <action name="SendToDesktop" to="{i}" follow="yes" />')
                    lines.append("    </keybind>")
            continue
        action_xml = ""
        if kind in ("win_close", "win_kill"):
            action_xml = '<action name="Close" />'
        elif kind == "win_fullscreen":
            action_xml = '<action name="ToggleFullscreen" />'
        elif kind == "focus_dir":
            action_xml = f'<action name="Focus" direction="{arg}" />'
        elif kind == "focus_ws":
            if arg == "e+1":
                action_xml = '<action name="GoToDesktop" to="right" wrap="yes" />'
            elif arg == "e-1":
                action_xml = '<action name="GoToDesktop" to="left" wrap="yes" />'
            elif arg.isdigit():
                action_xml = f'<action name="GoToDesktop" to="{arg}" />'
        elif kind == "move_ws" and arg.isdigit():
            action_xml = f'<action name="SendToDesktop" to="{arg}" follow="yes" />'
        elif kind in ("exec", "wm_exit"):
            cmd = _wrap_shell_if_needed(_expand_shell_command(b, shell_dir, "labwc"))
            if cmd:
                action_xml = f'<action name="Execute" command="{xml_escape(cmd, {chr(34): "&quot;"})}" />'

        if not action_xml:
            continue

        for c in b.get("combos") or []:
            if c.get("release") or c.get("mouse"):
                continue
            lkey = translate_combo_labwc(c.get("combo") or "")
            if not lkey or lkey in seen_keys:
                continue
            seen_keys.add(lkey)
            lines.append(f'    <keybind key="{xml_escape(lkey)}">')
            lines.append(f"      {action_xml}")
            lines.append("    </keybind>")

    lines.append(f"    {KEYBIND_END_XML}")
    return "\n".join(lines)


def render_mango_keybinds_conf(binds: list[dict], shell_dir: str) -> str:
    lines: list[str] = [KEYBIND_BEGIN_CONF]
    seen_keys: set[tuple[str, str]] = set()

    for b in binds:
        if not isinstance(b, dict) or not is_bind_supported(b, "mangowm"):
            continue
        kind, arg = _classify_wm_action(b)
        if kind == "ws_loop":
            for i in range(1, 10):
                k_go = ("SUPER", str(i))
                k_mv = ("SUPER+SHIFT", str(i))
                if k_go not in seen_keys:
                    seen_keys.add(k_go)
                    lines.append(f"bind=SUPER,{i},view,{i}")
                if k_mv not in seen_keys:
                    seen_keys.add(k_mv)
                    lines.append(f"bind=SUPER+SHIFT,{i},tag,{i}")
            continue
        rhs = ""
        if kind in ("win_close", "win_kill"):
            rhs = "killclient"
        elif kind == "win_fullscreen":
            rhs = "togglefullscreen"
        elif kind == "win_float":
            rhs = "togglefloating"
        elif kind == "focus_dir":
            rhs = f"focusdir,{arg}"
        elif kind == "move_dir":
            rhs = f"exchange_client,{arg}"
        elif kind == "focus_ws":
            if arg == "e+1":
                rhs = "viewtoright"
            elif arg == "e-1":
                rhs = "viewtoleft"
            elif arg.isdigit():
                rhs = f"view,{arg}"
        elif kind == "move_ws" and arg.isdigit():
            rhs = f"tag,{arg}"
        elif kind == "wm_exit":
            rhs = "quit"
        elif kind == "exec":
            cmd = _wrap_shell_if_needed(_expand_shell_command(b, shell_dir, "mangowm"))
            if cmd:
                rhs = f"spawn,{cmd}"

        if not rhs:
            continue

        for c in b.get("combos") or []:
            if c.get("release") or c.get("mouse"):
                continue
            mods, key = translate_combo_mango(c.get("combo") or "")
            if not key or (mods, key) in seen_keys:
                continue
            seen_keys.add((mods, key))
            lines.append(f"bind={mods},{key},{rhs}")

    lines.append(KEYBIND_END_CONF)
    return "\n".join(lines)


def sync_to_labwc(binds: list[dict], shell_dir: str, live_reload: bool = True) -> bool:
    rc = cfg_home() / "labwc" / "rc.xml"
    if not rc.is_file():
        return False
    block = render_labwc_keybinds_xml(binds, shell_dir)
    text = rc.read_text(encoding="utf-8", errors="ignore")
    pat = re.compile(
        rf"[ \t]*{re.escape(KEYBIND_BEGIN_XML)}[\s\S]*?{re.escape(KEYBIND_END_XML)}",
        re.MULTILINE,
    )
    if pat.search(text):
        updated = pat.sub(lambda _m: block, text, count=1)
    elif "</keyboard>" in text:
        updated = text.replace("</keyboard>", f"{block}\n  </keyboard>", 1)
    elif "</labwc_config>" in text:
        updated = text.replace("</labwc_config>", f"  <keyboard>\n    <default />\n{block}\n  </keyboard>\n</labwc_config>", 1)
    else:
        updated = text + f"\n  <keyboard>\n{block}\n  </keyboard>\n"
    _atomic_write(rc, updated)
    if live_reload and shutil.which("labwc"):
        lpid = os.environ.get("LABWC_PID", "").strip()
        if not lpid:
            try:
                out = subprocess.check_output(["pgrep", "-u", str(os.getuid()), "-x", "labwc"], text=True, stderr=subprocess.DEVNULL).strip()
                lpid = out.splitlines()[0] if out else ""
            except Exception:
                lpid = ""
        if lpid:
            env = {**os.environ, "LABWC_PID": lpid}
            subprocess.run(["labwc", "--reconfigure"], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
    return True


def sync_to_mango(binds: list[dict], shell_dir: str, live_reload: bool = True) -> bool:
    pconf = cfg_home() / "mango" / "paithosh.conf"
    if not pconf.parent.is_dir():
        return False
    block = render_mango_keybinds_conf(binds, shell_dir)
    text = pconf.read_text(encoding="utf-8", errors="ignore") if pconf.is_file() else ""
    pat = re.compile(
        rf"^{re.escape(KEYBIND_BEGIN_CONF)}[\s\S]*?^{re.escape(KEYBIND_END_CONF)}",
        re.MULTILINE,
    )
    if pat.search(text):
        updated = pat.sub(lambda _m: block, text, count=1)
    else:
        updated = (text.rstrip() + "\n\n" + block + "\n") if text.strip() else (block + "\n")
    _atomic_write(pconf, updated)
    if live_reload and shutil.which("mmsg") and os.environ.get("PAISHO_COMPOSITOR") == "mangowm":
        subprocess.run(["mmsg", "-d", "reload_config"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
    return True


def sync_all_wms(binds: list[dict], shell_dir: str, live_reload: bool = True) -> dict[str, bool]:
    return {
        "labwc": sync_to_labwc(binds, shell_dir, live_reload=live_reload),
        "mangowm": sync_to_mango(binds, shell_dir, live_reload=live_reload),
    }
