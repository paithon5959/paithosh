#!/usr/bin/env python3
"""Paithosh MangoWM config adapter (~/.config/mango/config.conf & paithosh.conf)."""

from __future__ import annotations

from contextlib import contextmanager
import fcntl
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path


def cfg_dir() -> Path:
    return Path(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")) / "mango"


def atomic_write(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(f".{path.name}.tmp.{os.getpid()}")
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(text)
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp, path)


def reload_live() -> None:
    if shutil.which("mmsg") and os.environ.get("WAYLAND_DISPLAY"):
        subprocess.run(["mmsg", "-d", "reload_config"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)


def _upsert_kv(text: str, key: str, value: str) -> str:
    pat = re.compile(rf"^(\s*{re.escape(key)}\s*=\s*).*$", re.MULTILINE)
    if pat.search(text):
        return pat.sub(rf"\g<1>{value}", text, count=1)
    return text.rstrip() + f"\n{key}={value}\n"


def _read_kv_map(path: Path) -> dict[str, str]:
    res: dict[str, str] = {}
    if not path.is_file():
        return res
    for ln in path.read_text(encoding="utf-8", errors="ignore").splitlines():
        s = ln.strip()
        if not s or s.startswith("#") or "=" not in s:
            continue
        k, v = s.split("=", 1)
        res[k.strip()] = v.strip()
    return res


@contextmanager
def _config_lock():
    lock_dir = os.environ.get("XDG_RUNTIME_DIR") or "/tmp"
    lock_path = os.path.join(lock_dir, f"paithosh-mango-cfg-{os.getuid()}.lock")
    with open(lock_path, "w", encoding="utf-8") as lf:
        fcntl.flock(lf, fcntl.LOCK_EX)
        yield


def _is_fcitx_running() -> bool:
    uid = str(os.getuid())
    for proc in ("fcitx5", "fcitx"):
        try:
            res = subprocess.run(
                ["pgrep", "-u", uid, "-x", proc],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                timeout=1.0,
                check=False,
            )
            if res.returncode == 0:
                return True
        except Exception:
            pass
    return False


def cmd_read_input() -> int:
    kv = _read_kv_map(cfg_dir() / "paithosh.conf")
    kv_main = _read_kv_map(cfg_dir() / "config.conf")
    merged = {**kv_main, **kv}
    out = {
        "kbLayout": merged.get("xkb_rules_layout", "us"),
        "kbVariant": merged.get("xkb_rules_variant", ""),
        "kbOptions": merged.get("xkb_rules_options", ""),
        "repeatDelay": int(merged.get("repeat_delay", "600") or 600),
        "repeatRate": int(merged.get("repeat_rate", "25") or 25),
        "mouseSensitivity": float(merged.get("accel_speed", "0.0") or 0.0),
        "accelProfile": "flat" if merged.get("accel_profile", "2") in ("1", "flat") else "adaptive",
        "touchpadNaturalScroll": merged.get("natural_scrolling", "0") == "1",
        "touchpadTapToClick": merged.get("tap_to_click", "1") == "1",
        "touchpadDisableWhileTyping": merged.get("disable_while_typing", "1") == "1",
        "touchpadScrollFactor": 1.0,
        "touchpads": [],
        "fcitxRunning": _is_fcitx_running(),
    }
    print(json.dumps(out))
    return 0


def cmd_write_input(payload_json: str) -> int:
    data = json.loads(payload_json)
    pconf = cfg_dir() / "paithosh.conf"
    with _config_lock():
        txt = pconf.read_text(encoding="utf-8", errors="ignore") if pconf.is_file() else ""
        updates = {
            "xkb_rules_layout": str(data.get("kbLayout") or "us"),
            "xkb_rules_variant": str(data.get("kbVariant") or ""),
            "xkb_rules_options": str(data.get("kbOptions") or ""),
            "repeat_delay": str(int(data.get("repeatDelay", 600))),
            "repeat_rate": str(int(data.get("repeatRate", 25))),
            "accel_speed": f"{float(data.get('mouseSensitivity', 0.0)):.2f}",
            "accel_profile": "1" if data.get("accelProfile") == "flat" else "2",
            "natural_scrolling": "1" if data.get("touchpadNaturalScroll") else "0",
            "tap_to_click": "1" if data.get("touchpadTapToClick", True) else "0",
            "disable_while_typing": "1" if data.get("touchpadDisableWhileTyping", True) else "0",
        }
        for k, v in updates.items():
            txt = _upsert_kv(txt, k, v)
        atomic_write(pconf, txt)
    reload_live()
    return 0


def cmd_read_keybinds() -> int:
    pconf = cfg_dir() / "paithosh.conf"
    binds: list[dict] = []
    if pconf.is_file():
        idx = 0
        for ln in pconf.read_text(encoding="utf-8", errors="ignore").splitlines():
            s = ln.strip()
            if not s.startswith("bind="):
                continue
            rest = s[5:]
            parts = [p.strip() for p in rest.split(",", 3)]
            if len(parts) < 3:
                continue
            mods, key, action = parts[0], parts[1], parts[2]
            arg = parts[3] if len(parts) > 3 else ""
            combo = " + ".join(([mods] if mods and mods.lower() != "none" else []) + [key])
            cmd = arg if action == "spawn" else f"{action} {arg}".strip()
            cat = "island" if "ipc call paithosh" in cmd else ("screenshot" if ("grim" in cmd or "wf-recorder" in cmd) else ("command" if action == "spawn" else "window"))
            binds.append({
                "id": f"mango_{idx}",
                "category": cat,
                "tier": "core",
                "title": cmd or action,
                "subtitle": action,
                "command": cmd,
                "actionLua": cmd,
                "appId": "",
                "mainMod": "SUPER",
                "readOnly": action != "spawn",
                "combos": [{"combo": combo, "release": False, "locked": False, "repeating": False, "mouse": False}],
            })
            idx += 1
    print(json.dumps(binds))
    return 0


def cmd_write_keybinds(payload_json: str) -> int:
    binds = json.loads(payload_json)
    pconf = cfg_dir() / "paithosh.conf"
    with _config_lock():
        existing = pconf.read_text(encoding="utf-8", errors="ignore").splitlines() if pconf.is_file() else []
        kept = [ln for ln in existing if not ln.strip().startswith("bind=")]
        new_binds: list[str] = []
        for b in binds:
            if not isinstance(b, dict):
                continue
            cmd = str(b.get("command") or b.get("actionLua") or "").strip()
            is_ro = bool(b.get("readOnly"))
            for c in b.get("combos") or []:
                combo = str(c.get("combo") or "")
                parts = [p.strip() for p in combo.split("+") if p.strip()]
                if not parts:
                    continue
                mods = "+".join(parts[:-1]) if len(parts) > 1 else "none"
                key = parts[-1]
                if is_ro and " " in cmd:
                    act, arg = cmd.split(" ", 1)
                    new_binds.append(f"bind={mods},{key},{act},{arg}")
                elif is_ro:
                    new_binds.append(f"bind={mods},{key},{cmd}")
                else:
                    new_binds.append(f"bind={mods},{key},spawn,{cmd}")
        atomic_write(pconf, "\n".join(kept + new_binds) + "\n")
    reload_live()
    print("ok")
    return 0


def cmd_reset_keybinds(repo_root: str) -> int:
    src = Path(repo_root) / "defaults" / "mango" / "paithosh.conf"
    if not src.is_file():
        sys.stderr.write("Default mango paithosh.conf not found\n")
        return 1
    txt = src.read_text(encoding="utf-8").replace("@PAITHOSH_ROOT@", repo_root)
    with _config_lock():
        atomic_write(cfg_dir() / "paithosh.conf", txt)
    reload_live()
    print("ok")
    return 0


def _format_monitorrule(out: str, mode: str, pos: str, scale: str, tr: str) -> str:
    """Format MangoWM monitorrule using numeric x,y,width,height,refresh fields (omit non-numeric tails)."""
    parts = [out, "0.5", "1", "tile", str(tr), str(scale)]
    pm = re.fullmatch(r"(-?\d+)[,x](-?\d+)", str(pos or "").strip())
    if pm:
        parts.extend([pm.group(1), pm.group(2)])
        mm = re.fullmatch(r"(\d+)x(\d+)(?:@(\d+(?:\.\d+)?)(?:Hz)?)?", str(mode or "").strip(), re.IGNORECASE)
        if mm:
            parts.extend([mm.group(1), mm.group(2)])
            if mm.group(3):
                parts.append(mm.group(3))
    return "monitorrule=" + ",".join(parts)


def cmd_apply_display(args: list[str]) -> int:
    if len(args) < 5:
        return 0
    out, mode, pos, scale, tr = args[:5]
    pconf = cfg_dir() / "paithosh.conf"
    with _config_lock():
        txt = pconf.read_text(encoding="utf-8", errors="ignore") if pconf.is_file() else ""
        line = _format_monitorrule(out, mode, pos, scale, tr)
        pat = re.compile(rf"^monitorrule={re.escape(out)},.*$", re.MULTILINE)
        if pat.search(txt):
            txt = pat.sub(line, txt, count=1)
        else:
            txt = txt.rstrip() + "\n" + line + "\n"
        atomic_write(pconf, txt)
    return 0


def cmd_read_visual() -> int:
    kv = {**_read_kv_map(cfg_dir() / "config.conf"), **_read_kv_map(cfg_dir() / "paithosh.conf")}
    res = {
        "gapsIn": int(kv.get("gappih", "6") or 6),
        "gapsOut": int(kv.get("gappoh", "12") or 12),
        "borderSize": int(kv.get("borderpx", "1") or 1),
        "cornerRounding": int(kv.get("border_radius", "16") or 16),
        "blurEnabled": kv.get("blur", "1") == "1",
        "blurSize": int(kv.get("blur_params_radius", "6") or 6),
        "blurPasses": int(kv.get("blur_params_num_passes", "2") or 2),
        "shadowEnabled": kv.get("shadows", "1") == "1",
        "animationsEnabled": kv.get("animations", "1") == "1",
        "inactiveOpacity": float(kv.get("unfocused_opacity", "0.95") or 0.95),
        "layoutName": "floating" if kv.get("default_layout", "tile") == "floating" else "tiling",
    }
    print(json.dumps(res))
    return 0


def cmd_write_visual(payload_json: str) -> int:
    data = json.loads(payload_json)
    pconf = cfg_dir() / "paithosh.conf"
    with _config_lock():
        txt = pconf.read_text(encoding="utf-8", errors="ignore") if pconf.is_file() else ""
        if "gapsIn" in data:
            txt = _upsert_kv(txt, "gappih", str(int(data["gapsIn"])))
            txt = _upsert_kv(txt, "gappiv", str(int(data["gapsIn"])))
        if "gapsOut" in data:
            txt = _upsert_kv(txt, "gappoh", str(int(data["gapsOut"])))
            txt = _upsert_kv(txt, "gappov", str(int(data["gapsOut"])))
        if "borderSize" in data:
            txt = _upsert_kv(txt, "borderpx", str(int(data["borderSize"])))
        if "cornerRounding" in data:
            txt = _upsert_kv(txt, "border_radius", str(int(data["cornerRounding"])))
        if "blurEnabled" in data:
            txt = _upsert_kv(txt, "blur", "1" if data["blurEnabled"] else "0")
        if "blurSize" in data:
            txt = _upsert_kv(txt, "blur_params_radius", str(int(data["blurSize"])))
        if "blurPasses" in data:
            txt = _upsert_kv(txt, "blur_params_num_passes", str(int(data["blurPasses"])))
        if "shadowEnabled" in data:
            txt = _upsert_kv(txt, "shadows", "1" if data["shadowEnabled"] else "0")
        if "animationsEnabled" in data:
            txt = _upsert_kv(txt, "animations", "1" if data["animationsEnabled"] else "0")
        if "inactiveOpacity" in data:
            txt = _upsert_kv(txt, "unfocused_opacity", f"{float(data['inactiveOpacity']):.2f}")
        if "layoutName" in data:
            layout_val = "floating" if str(data["layoutName"]).strip().lower() == "floating" else "tile"
            txt = _upsert_kv(txt, "default_layout", layout_val)
        tc = data.get("themeColors") or {}
        if tc:
            m = re.search(r"([0-9a-fA-F]{6})", str(tc.get("border_active_a", "")))
            if m:
                txt = _upsert_kv(txt, "focuscolor", "0x" + m.group(1) + "ff")
            m2 = re.search(r"([0-9a-fA-F]{6})", str(tc.get("border_inactive", "")))
            if m2:
                txt = _upsert_kv(txt, "bordercolor", "0x" + m2.group(1) + "55")
        atomic_write(pconf, txt)
    reload_live()
    return 0


def main() -> int:
    if len(sys.argv) < 2:
        return 2
    sub, rest = sys.argv[1], sys.argv[2:]
    if sub == "read-input":
        return cmd_read_input()
    if sub == "write-input" and rest:
        return cmd_write_input(rest[0])
    if sub == "read-keybinds":
        return cmd_read_keybinds()
    if sub == "write-keybinds" and rest:
        return cmd_write_keybinds(rest[0])
    if sub == "reset-keybinds" and rest:
        return cmd_reset_keybinds(rest[0])
    if sub == "apply-display":
        return cmd_apply_display(rest)
    if sub == "read-visual":
        return cmd_read_visual()
    if sub == "write-visual" and rest:
        return cmd_write_visual(rest[0])
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
