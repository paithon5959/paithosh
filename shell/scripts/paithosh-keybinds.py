#!/usr/bin/env python3
"""Read, write, and reset Hyprland Lua keybindings (~/.config/hypr/config/binds.lua)."""

import json
import os
import re
import shlex
import shutil
import subprocess
import sys

KNOWN_HEADERS = {
    "-- Keybindings",
    "-- Keybindings (managed by Paithosh Settings)",
    "-- Core applications & window management",
    "-- Paithosh shell IPC",
    "-- Paithosh Dynamic Island & Shell IPC",
    "-- Focus movement",
    "-- Workspaces 1-10",
    "-- Screenshot (grim + slurp -> clipboard + status bar notification)",
    "-- Screenshot & Capture",
    "-- Capture & Record",
    "-- Screen Recording (wf-recorder toggle -> <=20MB clipboard, >20MB ~/Videos)",
    "-- Cycle workspaces",
    "-- Applications",
    "-- Window & Workspace Management",
    "-- Mouse drag & resize",
    "-- Media & brightness",
    "-- Playerctl",
    "-- Custom Commands & Media",
    "-- Custom Lua (preserved)",
}


def cfg_dir():
    return os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")


def binds_file():
    return os.path.join(cfg_dir(), "hypr", "config", "binds.lua")


def strip_lua_strings_and_comments(line):
    out = []
    in_q = None
    esc = False
    i = 0
    n = len(line)
    while i < n:
        ch = line[i]
        if esc:
            esc = False
            i += 1
            continue
        if ch == "\\" and in_q:
            esc = True
            i += 1
            continue
        if in_q:
            if ch == in_q:
                in_q = None
            i += 1
            continue
        if ch in ('"', "'"):
            in_q = ch
            out.append(" ")
            i += 1
            continue
        if ch == "-" and i + 1 < n and line[i + 1] == "-":
            break
        out.append(ch)
        i += 1
    return "".join(out)


def count_block_delta(line):
    clean = strip_lua_strings_and_comments(line)
    opens = len(re.findall(r"(?<![.:])\b(?:if|do|function|repeat)\b", clean))
    closes = len(re.findall(r"(?<![.:])\b(?:end|until)\b", clean))
    return opens - closes, clean


def split_lua_args(s):
    args = []
    cur = []
    depth = 0
    in_q = None
    esc = False
    for ch in s:
        if esc:
            cur.append(ch)
            esc = False
            continue
        if ch == "\\" and in_q:
            cur.append(ch)
            esc = True
            continue
        if in_q:
            cur.append(ch)
            if ch == in_q:
                in_q = None
            continue
        if ch in ('"', "'"):
            in_q = ch
            cur.append(ch)
            continue
        if ch in "({[":
            depth += 1
        elif ch in ")}]":
            depth -= 1
        elif ch == "," and depth == 0:
            args.append("".join(cur).strip())
            cur = []
            continue
        cur.append(ch)
    tail = "".join(cur).strip()
    if tail:
        args.append(tail)
    return args


def parse_hl_bind_line(stripped):
    if not stripped.startswith("hl.bind("):
        return None
    start = stripped.find("(")
    depth = 0
    in_q = None
    esc = False
    end = -1
    for idx in range(start, len(stripped)):
        ch = stripped[idx]
        if esc:
            esc = False
            continue
        if ch == "\\" and in_q:
            esc = True
            continue
        if in_q:
            if ch == in_q:
                in_q = None
            continue
        if ch in ('"', "'"):
            in_q = ch
            continue
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
            if depth == 0:
                end = idx
                break
    if end == -1:
        return None
    trailing = stripped[end + 1:].strip()
    if trailing and not trailing.startswith("--"):
        return None
    args = split_lua_args(stripped[start + 1:end])
    if len(args) < 2:
        return None
    return args


def validate_lua_file(path):
    if shutil.which("luajit"):
        r = subprocess.run(["luajit", "-bl", path, "/dev/null"], capture_output=True, text=True)
        return r.returncode == 0, r.stderr or r.stdout
    if shutil.which("luac"):
        r = subprocess.run(["luac", "-p", path], capture_output=True, text=True)
        return r.returncode == 0, r.stderr or r.stdout
    if shutil.which("lua"):
        r = subprocess.run(["lua", "-e", "assert(loadfile(arg[1]))", path], capture_output=True, text=True)
        return r.returncode == 0, r.stderr or r.stdout
    return True, ""


def atomic_install_lua(tmp_path, dst_path):
    ok_lua, lua_err = validate_lua_file(tmp_path)
    if not ok_lua:
        try:
            os.unlink(tmp_path)
        except OSError:
            pass
        sys.stderr.write((lua_err or "Invalid Lua syntax").strip() + "\n")
        return 1
    if os.path.exists(dst_path):
        shutil.copy2(dst_path, dst_path + ".bak")
    os.replace(tmp_path, dst_path)
    print("ok")
    return 0


def unquote(s):
    s = s.strip()
    if len(s) >= 2 and s[0] == s[-1] and s[0] in ('"', "'"):
        inner = s[1:-1]
        return re.sub(r"\\(.)", lambda m: {"n": "\n", "r": "\r", "t": "\t"}.get(m.group(1), m.group(1)), inner)
    return s


def split_lua_concat(s):
    parts = []
    cur = []
    depth = 0
    in_q = None
    esc = False
    i = 0
    n = len(s)
    while i < n:
        ch = s[i]
        if esc:
            cur.append(ch)
            esc = False
            i += 1
            continue
        if ch == "\\" and in_q:
            cur.append(ch)
            esc = True
            i += 1
            continue
        if in_q:
            cur.append(ch)
            if ch == in_q:
                in_q = None
            i += 1
            continue
        if ch in ('"', "'"):
            in_q = ch
            cur.append(ch)
            i += 1
            continue
        if ch in "({[":
            depth += 1
        elif ch in ")}]":
            depth -= 1
        elif depth == 0 and s[i:i + 2] == "..":
            tok = "".join(cur).strip()
            if tok:
                parts.append(tok)
            cur = []
            i += 2
            continue
        cur.append(ch)
        i += 1
    tail = "".join(cur).strip()
    if tail:
        parts.append(tail)
    return parts


def cmd_read(args):
    shell_dir = args[0] if args and args[0] else os.path.expanduser("~/.config/paithosh/shell")
    qs_ipc = f"qs -p {shlex.quote(shell_dir)} ipc call paithosh "
    binds_path = binds_file()
    progs_path = os.path.join(cfg_dir(), "hypr", "config", "programs.lua")

    programs = {"terminal": "kitty", "fileManager": "dolphin", "menu": "hyprlauncher"}
    if os.path.exists(progs_path):
        ptxt = open(progs_path, encoding="utf-8").read()
        for k in ("terminal", "fileManager", "menu"):
            m = re.search(rf"""{k}\s*=\s*(["'])([^"']+)\1""", ptxt)
            if m:
                programs[k] = m.group(2)

    if not os.path.exists(binds_path):
        print("[]")
        return 0

    txt = open(binds_path, encoding="utf-8").read()
    mm = re.search(r"""local\s+mainMod\s*=\s*(["'])([^"']+)\1""", txt)
    main_mod = mm.group(2) if mm else "SUPER"

    def resolve_key(expr):
        expr = expr.strip()
        m = re.match(r"""^mainMod\s*\.\.\s*(["'])(.*)\1$""", expr)
        if m:
            return main_mod + unquote(m.group(1) + m.group(2) + m.group(1))
        return unquote(expr)

    def eval_lua_str_expr(expr):
        out = []
        for tok in split_lua_concat(expr):
            if tok == "qsIpc":
                out.append(qs_ipc)
            elif tok == "shellDir":
                out.append(shell_dir)
            elif tok.startswith("programs."):
                k = tok.split(".", 1)[1].strip()
                out.append(programs.get(k, k))
            else:
                out.append(unquote(tok))
        return "".join(out)

    def extract_exec_cmd(action_lua):
        s = action_lua.strip()
        if not s.startswith("hl.dsp.exec_cmd(") or not s.endswith(")"):
            return None
        return eval_lua_str_expr(s[len("hl.dsp.exec_cmd("):-1].strip())

    def classify(action_lua, cmd):
        al = action_lua.strip()
        c = cmd or ""
        if "grim" in c or "slurp" in c or "hyprshot" in c:
            if "activewindow" in c:
                return ("screenshot", "Active Window → Clipboard", "grim + hyprctl")
            if "slurp" in c and "wl-copy" in c:
                return ("screenshot", "Region Select → Clipboard", "grim + slurp")
            if "slurp" in c:
                return ("screenshot", "Region Select → Save PNG", "~/Pictures/Screenshots")
            if "wl-copy" in c:
                return ("screenshot", "Fullscreen → Clipboard", "grim")
            return ("screenshot", "Fullscreen → Save PNG", "~/Pictures/Screenshots")
        if "toggleScreenRecord" in c:
            return ("screenshot", "Screen Recording", "wf-recorder toggle")
        if "ipc call paithosh" in c or ("qs -p" in c and "paithosh" in c):
            island_map = (
                ("superPressed", "Launcher (Super Press)"),
                ("superReleased", "Launcher (Super Release)"),
                ("toggleLauncher", "Toggle Launcher"),
                ("toggleSearch", "Toggle Search"),
                ("toggleCommandPalette", "Command Palette (.)"),
                ("toggleOverview", "Workspace Overview"),
                ("toggleClipboard", "Clipboard History"),
                ("toggleDashboard mission", "Dashboard: Mission Control"),
                ("toggleDashboard tasks", "Dashboard: Task Manager"),
                ("toggleDashboard kde", "Dashboard: KDE Connect"),
                ("toggleDashboard power", "Dashboard: Power Station"),
                ("toggleHideBar", "Toggle Hide Bar"),
                ("toggleBarPosition", "Swap Bar Position"),
                ("setBarPosition", "Set Bar Position"),
                ("openSettings", "Open Settings"),
                ("openFiles", "Open Files Drawer"),
                ("nextWallpaper", "Next Wallpaper"),
                ("toggleMute", "Toggle Mute"),
                ("cycleAlert", "Cycle Island Alert"),
            )
            for key, label in island_map:
                if key in c:
                    return ("island", label, "")
            m_vol = re.search(r"adjustVolume\s+(-?\d+)", c)
            if m_vol:
                n = int(m_vol.group(1))
                return ("island", f"Volume {'Up' if n >= 0 else 'Down'} ({'+' if n >= 0 else ''}{n}%)", "")
            m_bri = re.search(r"adjustBrightness\s+(-?\d+)", c)
            if m_bri:
                n = int(m_bri.group(1))
                return ("island", f"Brightness {'Up' if n >= 0 else 'Down'} ({'+' if n >= 0 else ''}{n}%)", "")
            if re.search(r"\block\b", c):
                return ("island", "Lock Screen", "")
            short_c = c.split("ipc call paithosh", 1)[-1].strip() if "ipc call paithosh" in c else c
            return ("island", "Island: " + short_c, "")
        if "programs.terminal" in al:
            return ("apps", "Terminal", programs["terminal"])
        if "programs.fileManager" in al:
            return ("apps", "File Manager", programs["fileManager"])
        if "programs.menu" in al:
            return ("apps", "App Menu", programs["menu"])
        if c.startswith("gtk-launch "):
            rest = c[len("gtk-launch "):].strip()
            try:
                toks = shlex.split(rest)
                app_id = toks[0] if toks else rest.strip('"').strip("'")
            except Exception:
                app_id = rest.strip('"').strip("'")
            nice = app_id.replace(".desktop", "").split(".")[-1].replace("-", " ").title()
            return ("apps", "Launch " + nice, app_id)
        if al.startswith(("hl.dsp.window.", "hl.dsp.focus", "hl.dsp.layout")) or "hyprshutdown" in c:
            if "window.drag" in al:
                return ("window", "Drag Window (Mouse)", "Hold & drag mouse to move")
            if "window.resize" in al:
                return ("window", "Resize Window (Mouse)", "Hold & drag mouse to resize")
            if "window.close" in al:
                return ("window", "Close Active Window", "")
            if "window.kill" in al:
                return ("window", "Force Kill Window", "")
            if "window.fullscreen" in al:
                return ("window", "Toggle Fullscreen", "")
            if "window.float" in al:
                return ("window", "Toggle Floating", "")
            if "window.pseudo" in al:
                return ("window", "Toggle Pseudo-Tile", "")
            if "togglesplit" in al:
                return ("window", "Toggle Split", "")
            if "window.move" in al:
                for d in ("left", "right", "up", "down"):
                    if f'direction = "{d}"' in al or f"direction = '{d}'" in al:
                        return ("window", f"Move Window {d.title()}", "")
            for d in ("left", "right", "up", "down"):
                if f'direction = "{d}"' in al or f"direction = '{d}'" in al:
                    return ("window", f"Focus {d.title()}", "")
            if any(x in al for x in ('workspace = "r+1"', "workspace = 'r+1'", 'workspace = "e+1"', "workspace = 'e+1'")):
                return ("window", "Next Workspace", "")
            if any(x in al for x in ('workspace = "r-1"', "workspace = 'r-1'", 'workspace = "e-1"', "workspace = 'e-1'")):
                return ("window", "Previous Workspace", "")
            if "hyprshutdown" in c:
                return ("window", "Exit Hyprland", "hyprshutdown / exit")
            return ("window", "Window Action", al)
        if "wpctl" in c or "playerctl" in c:
            if "DEFAULT_AUDIO_SINK" in c:
                return ("command", "Mute Audio Output", "wpctl")
            if "DEFAULT_AUDIO_SOURCE" in c:
                return ("command", "Mute Microphone", "wpctl")
            if "playerctl next" in c:
                return ("command", "Media: Next Track", "playerctl")
            if "playerctl previous" in c:
                return ("command", "Media: Previous Track", "playerctl")
            if "playerctl play-pause" in c:
                return ("command", "Media: Play / Pause", "playerctl")
        return ("command", c if c else al, "")

    groups = {}
    order = []
    block_depth = 0
    in_long_comment = False
    has_ws_loop = False

    for raw_line in txt.splitlines():
        stripped = raw_line.strip()
        if in_long_comment:
            if "]]" in stripped:
                in_long_comment = False
            continue
        if stripped.startswith("--[["):
            if "]]" not in stripped[4:]:
                in_long_comment = True
            continue
        if not stripped or stripped.startswith("--"):
            continue

        delta, clean = count_block_delta(raw_line)
        if block_depth == 0:
            if re.match(r"^for\s+i\s*=\s*1\s*,\s*10\b.*\bdo\b", clean):
                has_ws_loop = True
            if delta > 0:
                block_depth += delta
                continue
        else:
            block_depth = max(0, block_depth + delta)
            continue

        hl_args = parse_hl_bind_line(stripped)
        if not hl_args:
            continue
        combo_str = resolve_key(hl_args[0])
        action_lua = hl_args[1].strip()
        is_mouse_combo = bool(re.search(r"\bmouse:(?:272|273|274)\b", combo_str))
        if ("mouse:" in combo_str or "mouse_" in combo_str) and not is_mouse_combo:
            continue
        if re.search(r"\bfunction\s*\(", strip_lua_strings_and_comments(action_lua)):
            continue

        opts_lua = hl_args[2].strip() if len(hl_args) >= 3 else ""
        cmd = extract_exec_cmd(action_lua)
        cat, title, subtitle = classify(action_lua, cmd)
        app_id = ""
        if cmd and cmd.startswith("gtk-launch "):
            rest = cmd[len("gtk-launch "):].strip()
            try:
                toks = shlex.split(rest)
                app_id = toks[0] if toks else rest.strip('"').strip("'")
            except Exception:
                app_id = rest.strip('"').strip("'")
        combo_obj = {
            "combo": combo_str,
            "opts": opts_lua,
            "release": bool(re.search(r"\brelease\s*=\s*true\b", opts_lua)),
            "locked": bool(re.search(r"\blocked\s*=\s*true\b", opts_lua)),
            "repeating": bool(re.search(r"\brepeating\s*=\s*true\b", opts_lua)),
        }
        if action_lua not in groups:
            groups[action_lua] = {
                "id": f"bind_{len(order)}",
                "category": cat,
                "title": title,
                "subtitle": subtitle,
                "actionType": cat,
                "actionLua": action_lua,
                "command": cmd or "",
                "appId": app_id,
                "groupTier": "core",
                "combos": [combo_obj],
                "readOnly": False,
                "mainMod": main_mod,
            }
            order.append(action_lua)
        else:
            groups[action_lua]["combos"].append(combo_obj)

    super_press_k = 'hl.dsp.exec_cmd(qsIpc .. "superPressed")'
    super_rel_k = 'hl.dsp.exec_cmd(qsIpc .. "superReleased")'
    has_super_pair = (super_press_k in groups and super_rel_k in groups)

    res = []
    for k in order:
        if has_super_pair and k in (super_press_k, super_rel_k):
            continue
        item = groups[k]
        all_xf86 = all(c["combo"].split("+")[-1].strip().upper().startswith("XF86") for c in item["combos"])
        item["groupTier"] = "system" if all_xf86 else "core"
        res.append(item)

    if has_super_pair:
        res.append({
            "id": "builtin_super_tap",
            "category": "island",
            "title": "Launcher & Bar Peek (Super Tap)",
            "subtitle": "Tap Super for Launcher • Hold to peek hidden bar",
            "actionType": "island",
            "actionLua": "__BUILTIN_SUPER_TAP__",
            "command": "",
            "appId": "",
            "groupTier": "system",
            "combos": [{"combo": "Super_L", "opts": "", "release": False, "locked": False, "repeating": False}],
            "readOnly": True,
            "mainMod": main_mod,
        })
    if has_ws_loop:
        res.append({
            "id": "builtin_ws_loop",
            "category": "window",
            "title": "Workspaces 1–10 (Focus & Move)",
            "subtitle": "Built-in Lua loop",
            "actionType": "window",
            "actionLua": "",
            "command": "",
            "appId": "",
            "groupTier": "system",
            "combos": [{"combo": f"{main_mod} + 1..0", "opts": ""}, {"combo": f"{main_mod} + SHIFT + 1..0", "opts": ""}],
            "readOnly": True,
            "mainMod": main_mod,
        })

    print(json.dumps(res))
    return 0


def _load_keybind_sync():
    wm_dir = os.path.join(os.path.dirname(os.path.abspath(__file__)), "wm")
    if wm_dir not in sys.path:
        sys.path.insert(0, wm_dir)
    import keybind_sync
    return keybind_sync


def _read_canonical_binds(args):
    """Read canonical binds list from ~/.config/hypr/config/binds.lua (or repo defaults)."""
    binds_path = binds_file()
    if not os.path.isfile(binds_path):
        shell_dir = args[0] if args else ""
        repo_root = os.path.dirname(shell_dir.rstrip("/")) if shell_dir else os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
        default_binds = os.path.join(repo_root, "defaults", "hypr", "config", "binds.lua")
        if os.path.isfile(default_binds):
            os.makedirs(os.path.dirname(binds_path), exist_ok=True)
            shutil.copy2(default_binds, binds_path)
    import io
    buf = io.StringIO()
    old_stdout = sys.stdout
    try:
        sys.stdout = buf
        cmd_read(args)
    finally:
        sys.stdout = old_stdout
    try:
        return json.loads(buf.getvalue() or "[]")
    except Exception:
        return []


def cmd_write(args):
    binds = json.loads(args[0])
    fallback_raw = args[1] if len(args) > 1 and args[1] else os.path.expanduser("~/.config/paithosh/shell")
    binds_path = binds_file()

    main_mod = "SUPER"
    has_ws_loop = not os.path.exists(binds_path)
    preserved_custom = []

    if os.path.exists(binds_path):
        old_txt = open(binds_path, encoding="utf-8").read()
        mm = re.search(r"""local\s+mainMod\s*=\s*(["'])([^"']+)\1""", old_txt)
        if mm:
            main_mod = mm.group(2)

        old_lines = old_txt.splitlines()
        i = 0
        n_lines = len(old_lines)
        in_long_comment = False
        while i < n_lines:
            raw = old_lines[i]
            stripped = raw.strip()
            if in_long_comment:
                preserved_custom.append(raw)
                if "]]" in stripped:
                    in_long_comment = False
                i += 1
                continue
            if stripped.startswith("--[["):
                preserved_custom.append(raw)
                if "]]" not in stripped[4:]:
                    in_long_comment = True
                i += 1
                continue
            if not stripped or stripped in KNOWN_HEADERS:
                i += 1
                continue
            if re.match(r"^local\s+(?:programs\s*=\s*require\(|(?:ok_p\s*,\s*)?paithosh\s*=|shellDir\s*=|qsIpc\s*=|mainMod\s*=)", stripped):
                i += 1
                continue

            delta, clean = count_block_delta(raw)
            if delta > 0:
                block = [raw]
                depth = delta
                is_shell_quote = bool(re.match(r"^local\s+function\s+shellQuote\b", clean))
                is_ws_for = bool(re.match(r"^for\s+i\s*=\s*1\s*,\s*10\b.*\bdo\b", clean))
                i += 1
                while i < n_lines and depth > 0:
                    b_raw = old_lines[i]
                    block.append(b_raw)
                    b_delta, _ = count_block_delta(b_raw)
                    depth = max(0, depth + b_delta)
                    i += 1
                if is_shell_quote:
                    continue
                if is_ws_for:
                    has_ws_loop = True
                    continue
                preserved_custom.extend(block)
                continue

            hl_args = parse_hl_bind_line(stripped)
            if hl_args:
                k_expr = hl_args[0].strip()
                a_expr = hl_args[1].strip()
                is_managed_mouse = bool(re.search(r"\bmouse:(?:272|273|274)\b", k_expr))
                is_managed = (
                    (
                        is_managed_mouse
                        or ("mouse:" not in k_expr and "mouse_" not in k_expr)
                    )
                    and not re.search(r"\bfunction\s*\(", strip_lua_strings_and_comments(a_expr))
                )
                if is_managed:
                    i += 1
                    continue

            preserved_custom.append(raw)
            i += 1

    def fmt_key(combo):
        c = combo.strip()
        prefix = main_mod + " + "
        if main_mod and c.startswith(prefix):
            rest = c[len(prefix):].replace("\\", "\\\\").replace('"', '\\"')
            return f'mainMod .. " + {rest}"'
        escaped = c.replace("\\", "\\\\").replace('"', '\\"')
        return f'"{escaped}"'

    cat_titles = [
        ("island", "Paithosh Dynamic Island & Shell IPC"),
        ("screenshot", "Capture & Record"),
        ("apps", "Applications"),
        ("window", "Window & Workspace Management"),
        ("command", "Custom Commands & Media"),
    ]
    fallback_shell = fallback_raw.replace("\\", "\\\\").replace('"', '\\"')
    main_mod_esc = main_mod.replace("\\", "\\\\").replace('"', '\\"')

    lines = [
        "-- Keybindings (managed by Paithosh Settings)",
        "",
        "local function shellQuote(s)",
        r'''    return "'" .. tostring(s):gsub("'", "'\\''") .. "'"''',
        "end",
        "",
        'local programs = require("config.programs")',
        'local ok_p, paithosh = pcall(require, "config.paithosh")',
        f'local shellDir = (ok_p and type(paithosh) == "table" and paithosh.root) and (paithosh.root .. "/shell") or "{fallback_shell}"',
        'local qsIpc    = "qs -p " .. shellQuote(shellDir) .. " ipc call paithosh "',
        f'local mainMod  = "{main_mod_esc}"',
        "",
    ]

    has_super_tap = any(b.get("id") == "builtin_super_tap" for b in binds)
    if any(b.get("id") == "builtin_ws_loop" for b in binds):
        has_ws_loop = True

    for cat_key, cat_header in cat_titles:
        cat_items = [b for b in binds if not b.get("readOnly") and b.get("category") == cat_key]
        emit_super_here = (cat_key == "island" and has_super_tap)
        if not cat_items and not emit_super_here:
            continue
        lines.append(f"-- {cat_header}")
        if emit_super_here:
            lines.append('hl.bind("Super_L", hl.dsp.exec_cmd(qsIpc .. "superPressed"))')
            lines.append('hl.bind("SUPER + Super_L", hl.dsp.exec_cmd(qsIpc .. "superReleased"), { release = true })')
        for b in cat_items:
            action_lua = b.get("actionLua", "").strip()
            if not action_lua or action_lua == "__BUILTIN_SUPER_TAP__":
                continue
            for c in b.get("combos", []):
                combo_val = c.get("combo", "")
                k_expr = fmt_key(combo_val)
                opts = c.get("opts", "").strip()
                if "mouse:" in combo_val and "mouse" not in opts:
                    if opts.startswith("{") and opts.endswith("}"):
                        inner = opts[1:-1].strip()
                        opts = f"{{ mouse = true, {inner} }}" if inner else "{ mouse = true }"
                    else:
                        opts = "{ mouse = true }"
                lines.append(f"hl.bind({k_expr}, {action_lua}, {opts})" if opts else f"hl.bind({k_expr}, {action_lua})")
        lines.append("")

    if has_ws_loop:
        lines.extend([
            "-- Workspaces 1-10",
            "for i = 1, 10 do",
            "    local key = tostring(i % 10)",
            '    hl.bind(mainMod .. " + " .. key,          hl.dsp.focus({ workspace = i }))',
            '    hl.bind(mainMod .. " + SHIFT + " .. key,  hl.dsp.window.move({ workspace = i }))',
            "end",
            "",
        ])

    if preserved_custom:
        lines.append("-- Custom Lua (preserved)")
        lines.extend(preserved_custom)
        lines.append("")

    os.makedirs(os.path.dirname(binds_path), exist_ok=True)
    tmp_path = f"{binds_path}.tmp.{os.getpid()}"
    with open(tmp_path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))
        f.flush()
        os.fsync(f.fileno())
    return atomic_install_lua(tmp_path, binds_path)


def cmd_reset(args):
    repo_root = args[0] if args else ""
    src_path = os.path.join(repo_root, "defaults", "hypr", "config", "binds.lua")
    binds_path = binds_file()
    if not os.path.isfile(src_path):
        sys.stderr.write("Default binds.lua not found\n")
        return 1
    os.makedirs(os.path.dirname(binds_path), exist_ok=True)
    tmp_path = f"{binds_path}.tmp.{os.getpid()}"
    shutil.copy2(src_path, tmp_path)
    return atomic_install_lua(tmp_path, binds_path)


def main():
    if len(sys.argv) < 2:
        return 2
    args = sys.argv[1:]
    wm = "hyprland"
    filtered = []
    i = 0
    while i < len(args):
        if args[i] == "--wm" and i + 1 < len(args):
            wm = (args[i + 1] or "hyprland").strip().lower()
            i += 2
        else:
            filtered.append(args[i])
            i += 1
    if not filtered:
        return 2
    sub = filtered[0]
    rest = filtered[1:]
    if sub == "sync":
        shell_dir = rest[0] if rest else os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
        ks = _load_keybind_sync()
        canonical = _read_canonical_binds([shell_dir])
        ks.sync_all_wms(canonical, shell_dir, live_reload=True)
        print("ok")
        return 0

    if sub == "read":
        if wm == "hyprland":
            return cmd_read(rest)
        ks = _load_keybind_sync()
        canonical = _read_canonical_binds(rest)
        filtered_binds = [b for b in canonical if ks.is_bind_supported(b, wm)]
        print(json.dumps(filtered_binds))
        return 0

    if sub == "write":
        if not rest:
            return 2
        ks = _load_keybind_sync()
        shell_dir = rest[1] if len(rest) > 1 and rest[1] else os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
        if wm != "hyprland":
            # Preserve Hyprland-only (hidden) binds so editing on MangoWM never drops them
            edited = json.loads(rest[0])
            existing = _read_canonical_binds([shell_dir])
            hidden = [b for b in existing if not ks.is_bind_supported(b, wm)]
            merged = list(edited) + hidden
            rc = cmd_write([json.dumps(merged), shell_dir])
        else:
            rc = cmd_write(rest)
        if rc == 0:
            canonical = _read_canonical_binds([shell_dir])
            ks.sync_all_wms(canonical, shell_dir, live_reload=True)
        return rc

    if sub == "reset":
        rc = cmd_reset(rest)
        if rc == 0:
            repo_root = rest[0] if rest else os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
            shell_dir = os.path.join(repo_root, "shell")
            ks = _load_keybind_sync()
            canonical = _read_canonical_binds([shell_dir])
            ks.sync_all_wms(canonical, shell_dir, live_reload=True)
        return rc
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
