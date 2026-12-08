#!/usr/bin/env python3
"""Paithosh Labwc config adapter (rc.xml, environment, autostart, themerc)."""

from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

NS = {"l": "http://openbox.org/3.4/rc"}


def cfg_dir() -> Path:
    return Path(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")) / "labwc"


def atomic_write(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(f".{path.name}.tmp.{os.getpid()}")
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(text)
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp, path)


def reconfigure_live() -> None:
    if shutil.which("labwc") and (os.environ.get("LABWC_PID") or os.environ.get("WAYLAND_DISPLAY")):
        subprocess.run(["labwc", "--reconfigure"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)


def _ensure_rc_xml() -> Path:
    rc = cfg_dir() / "rc.xml"
    if not rc.is_file():
        atomic_write(
            rc,
            '<?xml version="1.0"?>\n<labwc_config>\n  <core>\n    <gap>0</gap>\n  </core>\n  <desktops>\n    <number>4</number>\n  </desktops>\n  <keyboard>\n    <default />\n  </keyboard>\n  <libinput>\n    <device category="default">\n      <naturalScroll>no</naturalScroll>\n      <tap>yes</tap>\n      <disableWhileTyping>yes</disableWhileTyping>\n    </device>\n  </libinput>\n</labwc_config>\n',
        )
    return rc


def cmd_read_input() -> int:
    rc = _ensure_rc_xml()
    out = {
        "kbLayout": "us",
        "kbVariant": "",
        "kbOptions": "",
        "repeatDelay": 600,
        "repeatRate": 25,
        "mouseSensitivity": 0.0,
        "accelProfile": "adaptive",
        "touchpadNaturalScroll": False,
        "touchpadTapToClick": True,
        "touchpadDisableWhileTyping": True,
        "touchpadScrollFactor": 1.0,
        "touchpads": [],
    }
    env_path = cfg_dir() / "environment"
    if env_path.is_file():
        for ln in env_path.read_text(encoding="utf-8", errors="ignore").splitlines():
            ln = ln.strip()
            if ln.startswith("XKB_DEFAULT_LAYOUT="):
                out["kbLayout"] = ln.split("=", 1)[1].strip() or "us"
            elif ln.startswith("XKB_DEFAULT_VARIANT="):
                out["kbVariant"] = ln.split("=", 1)[1].strip()
            elif ln.startswith("XKB_DEFAULT_OPTIONS="):
                out["kbOptions"] = ln.split("=", 1)[1].strip()
    try:
        tree = ET.parse(rc)
        root = tree.getroot()
        kb = root.find("keyboard")
        if kb is not None:
            rd = kb.findtext("repeatDelay")
            rr = kb.findtext("repeatRate")
            if rd and rd.isdigit():
                out["repeatDelay"] = int(rd)
            if rr and rr.isdigit():
                out["repeatRate"] = int(rr)
        dev = root.find("./libinput/device")
        if dev is not None:
            ns = (dev.findtext("naturalScroll") or "no").strip().lower()
            tap = (dev.findtext("tap") or "yes").strip().lower()
            dwt = (dev.findtext("disableWhileTyping") or "yes").strip().lower()
            prof = (dev.findtext("accelProfile") or "adaptive").strip().lower()
            ps = dev.findtext("pointerSpeed")
            out["touchpadNaturalScroll"] = ns in ("yes", "true", "1")
            out["touchpadTapToClick"] = tap in ("yes", "true", "1")
            out["touchpadDisableWhileTyping"] = dwt in ("yes", "true", "1")
            out["accelProfile"] = "flat" if prof == "flat" else "adaptive"
            if ps:
                try:
                    out["mouseSensitivity"] = float(ps)
                except ValueError:
                    pass
    except ET.ParseError:
        pass
    print(json.dumps(out))
    return 0


def cmd_write_input(payload_json: str) -> int:
    data = json.loads(payload_json)
    rc = _ensure_rc_xml()

    # Update XKB env vars in ~/.config/labwc/environment
    env_path = cfg_dir() / "environment"
    existing = env_path.read_text(encoding="utf-8", errors="ignore").splitlines() if env_path.is_file() else []
    env_map: dict[str, str] = {}
    order: list[str] = []
    for ln in existing:
        if "=" in ln and not ln.lstrip().startswith("#"):
            k, v = ln.split("=", 1)
            k = k.strip()
            if k not in env_map:
                order.append(k)
            env_map[k] = v.strip()
    for k, v in (
        ("XKB_DEFAULT_LAYOUT", str(data.get("kbLayout") or "us")),
        ("XKB_DEFAULT_VARIANT", str(data.get("kbVariant") or "")),
        ("XKB_DEFAULT_OPTIONS", str(data.get("kbOptions") or "")),
    ):
        if k not in env_map:
            order.append(k)
        env_map[k] = v
    atomic_write(env_path, "\n".join(f"{k}={env_map[k]}" for k in order if env_map[k] != "" or not k.startswith("XKB_")) + "\n")

    try:
        tree = ET.parse(rc)
        root = tree.getroot()
    except ET.ParseError:
        root = ET.Element("labwc_config")
        tree = ET.ElementTree(root)

    kb = root.find("keyboard")
    if kb is None:
        kb = ET.SubElement(root, "keyboard")
    for tag, val in (("repeatDelay", str(int(data.get("repeatDelay", 600)))), ("repeatRate", str(int(data.get("repeatRate", 25))))):
        el = kb.find(tag)
        if el is None:
            el = ET.SubElement(kb, tag)
        el.text = val

    li = root.find("libinput")
    if li is None:
        li = ET.SubElement(root, "libinput")
    dev = li.find("device")
    if dev is None:
        dev = ET.SubElement(li, "device", {"category": "default"})
    for tag, val in (
        ("naturalScroll", "yes" if data.get("touchpadNaturalScroll") else "no"),
        ("tap", "yes" if data.get("touchpadTapToClick", True) else "no"),
        ("disableWhileTyping", "yes" if data.get("touchpadDisableWhileTyping", True) else "no"),
        ("accelProfile", "flat" if data.get("accelProfile") == "flat" else "adaptive"),
        ("pointerSpeed", f"{float(data.get('mouseSensitivity', 0.0)):.2f}"),
    ):
        el = dev.find(tag)
        if el is None:
            el = ET.SubElement(dev, tag)
        el.text = val

    ET.indent(tree, space="  ")
    atomic_write(rc, ET.tostring(root, encoding="unicode", xml_declaration=True) + "\n")
    reconfigure_live()
    return 0


def _labwc_to_combo(key_attr: str) -> str:
    parts = [p.strip() for p in key_attr.split("-") if p.strip()]
    mod_map = {"W": "SUPER", "C": "CTRL", "A": "ALT", "S": "SHIFT"}
    mods: list[str] = []
    key = ""
    for p in parts:
        if p in mod_map:
            mods.append(mod_map[p])
        else:
            key = p
    return " + ".join(mods + ([key] if key else []))


def _combo_to_labwc(combo: str) -> str:
    parts = [p.strip() for p in combo.split("+") if p.strip()]
    rev = {"SUPER": "W", "CTRL": "C", "CONTROL": "C", "ALT": "A", "SHIFT": "S"}
    mods: list[str] = []
    key = ""
    for p in parts:
        up = p.upper()
        if up in rev:
            mods.append(rev[up])
        else:
            key = p
    return "-".join(mods + ([key] if key else []))


def cmd_read_keybinds() -> int:
    rc = _ensure_rc_xml()
    binds: list[dict] = []
    try:
        root = ET.parse(rc).getroot()
        kb = root.find("keyboard")
        if kb is not None:
            idx = 0
            for kb_el in kb.findall("keybind"):
                key_attr = kb_el.get("key", "").strip()
                if not key_attr:
                    continue
                act = kb_el.find("action")
                act_name = act.get("name", "") if act is not None else ""
                cmd = act.findtext("command") if act is not None else ""
                cmd = (cmd or "").strip()
                combo = _labwc_to_combo(key_attr)
                cat = "island" if "ipc call paithosh" in cmd else ("screenshot" if ("grim" in cmd or "wf-recorder" in cmd) else ("window" if act_name != "Execute" else "command"))
                title = cmd if cmd else (act_name or key_attr)
                if "toggleLauncher" in cmd:
                    title = "Toggle Launcher"
                elif "toggleSearch" in cmd:
                    title = "Toggle Search"
                elif "toggleOverview" in cmd:
                    title = "Workspace Overview"
                elif "toggleClipboard" in cmd:
                    title = "Clipboard History"
                elif "pasteMacroClipboard" in cmd:
                    title = "Macro Clipboard Paste"
                elif "toggleMacroClipboard" in cmd:
                    title = "Macro Clipboard"
                elif "openFiles" in cmd:
                    title = "Open Files Drawer"
                elif "openSettings" in cmd:
                    title = "Open Settings"
                elif "lock" in cmd:
                    title = "Lock Screen"
                binds.append({
                    "id": f"labwc_{idx}",
                    "category": cat,
                    "tier": "core",
                    "title": title,
                    "subtitle": act_name or "Execute",
                    "command": cmd or act_name,
                    "actionLua": cmd or act_name,
                    "appId": "",
                    "mainMod": "SUPER",
                    "readOnly": act_name != "Execute",
                    "combos": [{"combo": combo, "release": False, "locked": False, "repeating": False, "mouse": False}],
                })
                idx += 1
    except ET.ParseError:
        pass
    print(json.dumps(binds))
    return 0


def cmd_write_keybinds(payload_json: str) -> int:
    binds = json.loads(payload_json)
    rc = _ensure_rc_xml()
    try:
        tree = ET.parse(rc)
        root = tree.getroot()
    except ET.ParseError:
        root = ET.Element("labwc_config")
        tree = ET.ElementTree(root)

    kb = root.find("keyboard")
    if kb is None:
        kb = ET.SubElement(root, "keyboard")
    for child in list(kb):
        if child.tag == "keybind":
            kb.remove(child)

    for b in binds:
        if not isinstance(b, dict):
            continue
        cmd = str(b.get("command") or b.get("actionLua") or "").strip()
        is_ro = bool(b.get("readOnly"))
        for c in b.get("combos") or []:
            key_attr = _combo_to_labwc(str(c.get("combo") or ""))
            if not key_attr:
                continue
            kb_el = ET.SubElement(kb, "keybind", {"key": key_attr})
            if is_ro and cmd in ("Close", "ToggleMaximize", "ToggleFullscreen", "Iconify", "GoToDesktop"):
                ET.SubElement(kb_el, "action", {"name": cmd})
            else:
                act = ET.SubElement(kb_el, "action", {"name": "Execute"})
                ce = ET.SubElement(act, "command")
                ce.text = cmd

    ET.indent(tree, space="  ")
    atomic_write(rc, ET.tostring(root, encoding="unicode", xml_declaration=True) + "\n")
    reconfigure_live()
    print("ok")
    return 0


def cmd_reset_keybinds(repo_root: str) -> int:
    src = Path(repo_root) / "defaults" / "labwc" / "rc.xml"
    if not src.is_file():
        sys.stderr.write("Default labwc rc.xml not found\n")
        return 1
    txt = src.read_text(encoding="utf-8").replace("@PAITHOSH_ROOT@", repo_root)
    atomic_write(_ensure_rc_xml(), txt)
    reconfigure_live()
    print("ok")
    return 0


def cmd_apply_display(_args: list[str]) -> int:
    # Live display changes are applied by wlr-randr; Labwc reads kanshi or runtime output state.
    return 0


def cmd_read_visual() -> int:
    print("{}")
    return 0


def cmd_write_visual(payload_json: str) -> int:
    try:
        data = json.loads(payload_json)
    except Exception:
        return 0
    tc = data.get("themeColors") or {}
    if not tc:
        return 0
    theme_dir = cfg_dir() / "themerc-override"
    # Keep OLED monochrome border color synced in ~/.config/openbox/ or ~/.config/labwc/themerc
    themerc = cfg_dir() / "themerc"
    if themerc.is_file():
        txt = themerc.read_text(encoding="utf-8", errors="ignore")
        acc = tc.get("border_active_a", "")
        m = re.search(r"rgba?\((?:rgb\()?([0-9a-fA-F]{6})", acc)
        if m:
            hex_col = "#" + m.group(1)
            txt = re.sub(r"(window\.active\.border\.color:\s*)#[0-9a-fA-F]{6}", r"\g<1>" + hex_col, txt)
            atomic_write(themerc, txt)
            reconfigure_live()
    _ = theme_dir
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
