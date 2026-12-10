#!/usr/bin/env python3
"""Paithosh Input backend: XKB layouts/keymap preview, Hyprland input.lua I/O, and OpenTabletDriver RPC."""

from __future__ import annotations

import argparse
import copy
import datetime
import fcntl
import glob
import hashlib
import json
import os
import re
import select
import shutil
import signal
import socket
import stat
import struct
import subprocess
import sys
import tarfile
import tempfile
import time
import urllib.request
import xml.etree.ElementTree as ET
import zipfile
from collections import deque
from pathlib import Path
from typing import Any

XKB_EVDEV_XML = Path("/usr/share/X11/xkb/rules/evdev.xml")
XKB_SYMBOLS_DIR = Path("/usr/share/X11/xkb/symbols")

SWITCH_OPTIONS = [
    {"id": "", "label": "None"},
    {"id": "grp:alt_shift_toggle", "label": "Alt + Shift"},
    {"id": "grp:win_space_toggle", "label": "Super + Space"},
    {"id": "grp:ctrl_shift_toggle", "label": "Ctrl + Shift"},
    {"id": "grp:caps_toggle", "label": "Caps Lock"},
]

KEYSYM_MAP: dict[str, str] = {
    "grave": "`", "asciitilde": "~", "exclam": "!", "at": "@", "numbersign": "#",
    "dollar": "$", "percent": "%", "asciicircum": "^", "ampersand": "&",
    "asterisk": "*", "parenleft": "(", "parenright": ")", "minus": "-",
    "underscore": "_", "equal": "=", "plus": "+", "bracketleft": "[",
    "braceleft": "{", "bracketright": "]", "braceright": "}", "semicolon": ";",
    "colon": ":", "apostrophe": "'", "quotedbl": '"', "backslash": "\\",
    "bar": "|", "comma": ",", "less": "<", "period": ".", "greater": ">",
    "slash": "/", "question": "?", "space": " ", "EuroSign": "€",
    "sterling": "£", "yen": "¥", "cent": "¢", "currency": "¤", "section": "§",
    "degree": "°", "twosuperior": "²", "threesuperior": "³", "onesuperior": "¹",
    "ssharp": "ß", "plusminus": "±", "multiply": "×", "division": "÷",
    "guillemotleft": "«", "guillemotright": "»", "notsign": "¬", "mu": "µ",
    "DongSign": "₫", "dstroke": "đ", "Dstroke": "Đ",
    "abreve": "ă", "Abreve": "Ă", "acircumflex": "â", "Acircumflex": "Â",
    "ecircumflex": "ê", "Ecircumflex": "Ê", "ocircumflex": "ô", "Ocircumflex": "Ô",
    "ohorn": "ơ", "Ohorn": "Ơ", "uhorn": "ư", "Uhorn": "Ư",
    "eacute": "é", "Eacute": "É", "egrave": "è", "Egrave": "È",
    "agrave": "à", "Agrave": "À", "ugrave": "ù", "Ugrave": "Ù",
    "ccedilla": "ç", "Ccedilla": "Ç", "adiaeresis": "ä", "Adiaeresis": "Ä",
    "odiaeresis": "ö", "Odiaeresis": "Ö", "udiaeresis": "ü", "Udiaeresis": "Ü",
    "aring": "å", "Aring": "Å", "oslash": "ø", "Oslash": "Ø", "ae": "æ", "AE": "Æ",
    "ntilde": "ñ", "Ntilde": "Ñ", "thorn": "þ", "THORN": "Þ", "eth": "ð", "ETH": "Ð",
    "exclamdown": "¡", "questiondown": "¿", "ordfeminine": "ª", "masculine": "º",
    "dead_grave": "`", "dead_acute": "´", "dead_circumflex": "^",
    "dead_tilde": "~", "dead_diaeresis": "¨", "dead_cedilla": "¸",
    "dead_caron": "ˇ", "dead_ring": "˚", "dead_abovering": "˚",
    "dead_hook": "̉", "dead_belowdot": ".", "dead_horn": "̛",
    "VoidSymbol": "", "NoSymbol": "",
}

CYRILLIC_MAP: dict[str, str] = {
    "Cyrillic_a": "а", "Cyrillic_A": "А", "Cyrillic_be": "б", "Cyrillic_BE": "Б",
    "Cyrillic_ve": "в", "Cyrillic_VE": "В", "Cyrillic_ghe": "г", "Cyrillic_GHE": "Г",
    "Cyrillic_de": "д", "Cyrillic_DE": "Д", "Cyrillic_ie": "е", "Cyrillic_IE": "Е",
    "Cyrillic_io": "ё", "Cyrillic_IO": "Ё", "Cyrillic_zhe": "ж", "Cyrillic_ZHE": "Ж",
    "Cyrillic_ze": "з", "Cyrillic_ZE": "З", "Cyrillic_i": "и", "Cyrillic_I": "И",
    "Cyrillic_shorti": "й", "Cyrillic_SHORTI": "Й", "Cyrillic_ka": "к", "Cyrillic_KA": "К",
    "Cyrillic_el": "л", "Cyrillic_EL": "Л", "Cyrillic_em": "м", "Cyrillic_EM": "М",
    "Cyrillic_en": "н", "Cyrillic_EN": "Н", "Cyrillic_o": "о", "Cyrillic_O": "О",
    "Cyrillic_pe": "п", "Cyrillic_PE": "П", "Cyrillic_er": "р", "Cyrillic_ER": "Р",
    "Cyrillic_es": "с", "Cyrillic_ES": "С", "Cyrillic_te": "т", "Cyrillic_TE": "Т",
    "Cyrillic_u": "у", "Cyrillic_U": "У", "Cyrillic_ef": "ф", "Cyrillic_EF": "Ф",
    "Cyrillic_ha": "х", "Cyrillic_HA": "Х", "Cyrillic_tse": "ц", "Cyrillic_TSE": "Ц",
    "Cyrillic_che": "ч", "Cyrillic_CHE": "Ч", "Cyrillic_sha": "ш", "Cyrillic_SHA": "Ш",
    "Cyrillic_shcha": "щ", "Cyrillic_SHCHA": "Щ", "Cyrillic_hardsign": "ъ", "Cyrillic_HARDSIGN": "Ъ",
    "Cyrillic_yeru": "ы", "Cyrillic_YERU": "Ы", "Cyrillic_softsign": "ь", "Cyrillic_SOFTSIGN": "Ь",
    "Cyrillic_e": "э", "Cyrillic_E": "Э", "Cyrillic_yu": "ю", "Cyrillic_YU": "Ю",
    "Cyrillic_ya": "я", "Cyrillic_YA": "Я",
}
KEYSYM_MAP.update(CYRILLIC_MAP)

US_DEFAULT_KEYS: dict[str, tuple[str, str]] = {
    "TLDE": ("`", "~"), "AE01": ("1", "!"), "AE02": ("2", "@"), "AE03": ("3", "#"),
    "AE04": ("4", "$"), "AE05": ("5", "%"), "AE06": ("6", "^"), "AE07": ("7", "&"),
    "AE08": ("8", "*"), "AE09": ("9", "("), "AE10": ("0", ")"), "AE11": ("-", "_"),
    "AE12": ("=", "+"),
    "AD01": ("q", "Q"), "AD02": ("w", "W"), "AD03": ("e", "E"), "AD04": ("r", "R"),
    "AD05": ("t", "T"), "AD06": ("y", "Y"), "AD07": ("u", "U"), "AD08": ("i", "I"),
    "AD09": ("o", "O"), "AD10": ("p", "P"), "AD11": ("[", "{"), "AD12": ("]", "}"),
    "AC01": ("a", "A"), "AC02": ("s", "S"), "AC03": ("d", "D"), "AC04": ("f", "F"),
    "AC05": ("g", "G"), "AC06": ("h", "H"), "AC07": ("j", "J"), "AC08": ("k", "K"),
    "AC09": ("l", "L"), "AC10": (";", ":"), "AC11": ("'", '"'), "BKSL": ("\\", "|"),
    "AB01": ("z", "Z"), "AB02": ("x", "X"), "AB03": ("c", "C"), "AB04": ("v", "V"),
    "AB05": ("b", "B"), "AB06": ("n", "N"), "AB07": ("m", "M"), "AB08": (",", "<"),
    "AB09": (".", ">"), "AB10": ("/", "?"),
}

ANSI_KEY_ROWS: list[list[tuple[str, float, str]]] = [
    [
        ("TLDE", 1.0, ""), ("AE01", 1.0, ""), ("AE02", 1.0, ""), ("AE03", 1.0, ""),
        ("AE04", 1.0, ""), ("AE05", 1.0, ""), ("AE06", 1.0, ""), ("AE07", 1.0, ""),
        ("AE08", 1.0, ""), ("AE09", 1.0, ""), ("AE10", 1.0, ""), ("AE11", 1.0, ""),
        ("AE12", 1.0, ""), ("BKSP", 1.8, "⌫"),
    ],
    [
        ("TAB", 1.4, "Tab"), ("AD01", 1.0, ""), ("AD02", 1.0, ""), ("AD03", 1.0, ""),
        ("AD04", 1.0, ""), ("AD05", 1.0, ""), ("AD06", 1.0, ""), ("AD07", 1.0, ""),
        ("AD08", 1.0, ""), ("AD09", 1.0, ""), ("AD10", 1.0, ""), ("AD11", 1.0, ""),
        ("AD12", 1.0, ""), ("BKSL", 1.4, ""),
    ],
    [
        ("CAPS", 1.7, "Caps"), ("AC01", 1.0, ""), ("AC02", 1.0, ""), ("AC03", 1.0, ""),
        ("AC04", 1.0, ""), ("AC05", 1.0, ""), ("AC06", 1.0, ""), ("AC07", 1.0, ""),
        ("AC08", 1.0, ""), ("AC09", 1.0, ""), ("AC10", 1.0, ""), ("AC11", 1.0, ""),
        ("RTRN", 2.1, "Enter"),
    ],
    [
        ("LFSH", 2.2, "Shift"), ("AB01", 1.0, ""), ("AB02", 1.0, ""), ("AB03", 1.0, ""),
        ("AB04", 1.0, ""), ("AB05", 1.0, ""), ("AB06", 1.0, ""), ("AB07", 1.0, ""),
        ("AB08", 1.0, ""), ("AB09", 1.0, ""), ("AB10", 1.0, ""), ("RTSH", 2.6, "Shift"),
    ],
]

DEFAULT_INPUT_LUA_TEMPLATE = """-- Input & gestures

hl.config({
    input = {
        kb_layout     = "us",
        kb_variant    = "",
        kb_model      = "",
        kb_options    = "",
        kb_rules      = "",
        repeat_delay  = 600,
        repeat_rate   = 25,

        follow_mouse  = 1,
        sensitivity   = 0,
        accel_profile = "adaptive",

        touchpad = {
            natural_scroll       = false,
            tap_to_click         = true,
            disable_while_typing = true,
            scroll_factor        = 1.0,
        },
    },
})

hl.gesture({
    fingers   = 3,
    direction = "horizontal",
    action    = "workspace",
})
"""


def _config_home() -> Path:
    return Path(os.environ.get("XDG_CONFIG_HOME") or (Path.home() / ".config"))


def _default_input_lua_path() -> Path:
    return _config_home() / "hypr" / "config" / "input.lua"


def _clamp(v: float, lo: float, hi: float) -> float:
    return max(lo, min(hi, float(v)))


def _decode_keysym(sym: str) -> str:
    sym = sym.strip()
    if not sym:
        return ""
    if sym in KEYSYM_MAP:
        return KEYSYM_MAP[sym]
    if len(sym) == 1:
        return sym
    if sym.startswith("U") and re.fullmatch(r"U[0-9a-fA-F]{4,6}", sym):
        cp = int(sym[1:], 16)
        return chr(cp) if 0x20 <= cp <= 0x10FFFF else ""
    if sym.startswith("0x") and re.fullmatch(r"0x100[0-9a-fA-F]{4}", sym, re.IGNORECASE):
        cp = int(sym[5:], 16)
        if 0x0300 <= cp <= 0x036F:
            return chr(0x25CC) + chr(cp)
        return chr(cp) if 0x20 <= cp <= 0x10FFFF else ""
    return ""


def get_xkb_layouts() -> dict[str, Any]:
    layouts: list[dict[str, Any]] = []
    if XKB_EVDEV_XML.is_file():
        try:
            root = ET.parse(XKB_EVDEV_XML).getroot()
            for layout_el in root.findall("./layoutList/layout"):
                code = (layout_el.findtext("configItem/name") or "").strip()
                desc = (layout_el.findtext("configItem/description") or code).strip()
                if not code:
                    continue
                variants = [{"code": "", "description": "Default"}]
                for var_el in layout_el.findall("./variantList/variant"):
                    v_code = (var_el.findtext("configItem/name") or "").strip()
                    v_desc = (var_el.findtext("configItem/description") or v_code).strip()
                    if v_code:
                        variants.append({"code": v_code, "description": v_desc})
                layouts.append({"code": code, "description": desc, "variants": variants})
        except Exception:
            layouts = []
    if not layouts:
        layouts = [{"code": "us", "description": "English (US)", "variants": [{"code": "", "description": "Default"}]}]
    else:
        layouts.sort(key=lambda item: (0 if item["code"] == "us" else (1 if item["code"] == "vn" else 2), item["description"].lower()))
    return {"layouts": layouts, "switchOptions": SWITCH_OPTIONS}


def _extract_xkb_sections(text: str) -> tuple[dict[str, str], str]:
    sections: dict[str, str] = {}
    default_sec = ""
    pos = 0
    pat = re.compile(r'(?ms)(default\s+[^{]*?)?xkb_symbols\s+"([^"]+)"\s*\{')
    for m in pat.finditer(text):
        sec_name = m.group(2)
        is_def = bool(m.group(1) and "default" in m.group(1)) or ("default" in text[max(0, m.start() - 60):m.start()])
        start = m.end()
        depth = 1
        i = start
        in_str = False
        while i < len(text) and depth > 0:
            ch = text[i]
            if ch == '"' and (i == 0 or text[i - 1] != "\\"):
                in_str = not in_str
            elif not in_str:
                if ch == "{":
                    depth += 1
                elif ch == "}":
                    depth -= 1
            i += 1
        body = text[start:i - 1] if depth == 0 else text[start:]
        sections[sec_name] = body
        if is_def and not default_sec:
            default_sec = sec_name
        pos = i
    if not default_sec:
        default_sec = "basic" if "basic" in sections else (next(iter(sections), ""))
    return sections, default_sec


def _parse_xkb_section(file_name: str, sec_name: str, keymap: dict[str, tuple[str, str]], seen: set[tuple[str, str]]) -> None:
    if len(seen) > 48:
        return
    sym_file = XKB_SYMBOLS_DIR / file_name
    if not sym_file.is_file():
        return
    try:
        raw = sym_file.read_text(encoding="utf-8", errors="ignore")
    except OSError:
        return
    # Strip C/C++ line comments
    clean = re.sub(r"//.*", "", raw)
    sections, default_sec = _extract_xkb_sections(clean)
    target_sec = sec_name or default_sec
    if target_sec not in sections:
        return
    tag = (file_name, target_sec)
    if tag in seen:
        return
    seen.add(tag)

    body = sections[target_sec]
    for line in body.split(";"):
        stmt = line.strip()
        if not stmt:
            continue
        inc = re.match(r'^include\s+"([^"(]+)(?:\(([^)]+)\))?"', stmt)
        if inc:
            _parse_xkb_section(inc.group(1), inc.group(2) or "", keymap, seen)
            continue
        km = re.search(r'\bkey\s+<([A-Z0-9]+)>\s*\{\s*\[\s*([^\]]+)\]', stmt)
        if km:
            code = km.group(1)
            syms = [s.strip() for s in km.group(2).split(",")]
            if syms:
                base = _decode_keysym(syms[0])
                shift = _decode_keysym(syms[1]) if len(syms) > 1 else ""
                if not shift and len(base) == 1 and base.isalpha():
                    shift = base.upper()
                if base or shift:
                    prev_b, prev_s = keymap.get(code, ("", ""))
                    keymap[code] = (base or prev_b, shift or prev_s)


def get_xkb_keymap(layout: str, variant: str = "") -> dict[str, Any]:
    primary_layout = (layout or "us").split(",")[0].strip() or "us"
    primary_variant = (variant or "").split(",")[0].strip()
    keymap: dict[str, tuple[str, str]] = dict(US_DEFAULT_KEYS)
    _parse_xkb_section(primary_layout, primary_variant, keymap, set())

    rows: list[list[dict[str, Any]]] = []
    for row_spec in ANSI_KEY_ROWS:
        row_out = []
        for code, width, fixed_label in row_spec:
            if fixed_label:
                row_out.append({"code": code, "base": fixed_label, "shift": fixed_label, "w": width, "modifier": True})
            else:
                b, s = keymap.get(code, US_DEFAULT_KEYS.get(code, (code, code)))
                row_out.append({"code": code, "base": b, "shift": s or b, "w": width, "modifier": False})
        rows.append(row_out)
    return {"layout": primary_layout, "variant": primary_variant, "rows": rows}


def _strip_lua_comments(text: str) -> str:
    return re.sub(r"--[^\n]*", "", text)


def _extract_lua_block(text: str, name: str) -> str:
    m = re.search(rf"\b{name}\s*=\s*\{{", text)
    if not m:
        return ""
    i = m.end()
    depth = 1
    in_q: str | None = None
    esc = False
    while i < len(text) and depth > 0:
        ch = text[i]
        if esc:
            esc = False
        elif ch == "\\" and in_q:
            esc = True
        elif in_q:
            if ch == in_q:
                in_q = None
        elif ch in ('"', "'"):
            in_q = ch
        elif ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
        i += 1
    return text[m.end():i - 1] if depth == 0 else ""


def _hypr_getoption(opt: str) -> Any:
    if not shutil.which("hyprctl") or not os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        return None
    try:
        out = subprocess.check_output(["hyprctl", "getoption", opt, "-j"], stderr=subprocess.DEVNULL, text=True, timeout=1.5)
        data = json.loads(out)
        if "str" in data:
            val = data["str"]
            return "" if val == "[[EMPTY]]" else val
        if "int" in data:
            return data["int"]
        if "float" in data:
            return data["float"]
        if "set" in data:
            return data.get("int", data.get("float"))
    except Exception:
        return None
    return None


def _list_touchpad_devices() -> list[str]:
    if not shutil.which("hyprctl") or not os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        return []
    try:
        out = subprocess.check_output(["hyprctl", "devices", "-j"], stderr=subprocess.DEVNULL, text=True, timeout=1.5)
        data = json.loads(out)
        names: list[str] = []
        for m in data.get("mice", []):
            name = str(m.get("name") or "")
            if not name:
                continue
            low = name.lower()
            if "virtual-tablet" in low or "virtual-pointer" in low:
                continue
            if any(tok in low for tok in ("touchpad", "trackpad", "synaptics", "elan")) and name not in names:
                names.append(name)
        return names
    except Exception:
        return []


def _is_fcitx_running() -> bool:
    try:
        res = subprocess.run(["pgrep", "-u", str(os.getuid()), "-x", "fcitx5"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=1.0)
        return res.returncode == 0
    except Exception:
        return False


def read_hypr_input(config_path: Path | None = None) -> dict[str, Any]:
    path = config_path or _default_input_lua_path()
    text = ""
    if path.is_file():
        text = path.read_text(encoding="utf-8", errors="ignore")

    clean = _strip_lua_comments(text)
    inp_blk = _extract_lua_block(clean, "input")
    tp_blk = _extract_lua_block(inp_blk, "touchpad") if inp_blk else ""

    def get_str(blk: str, key: str, default: str) -> str:
        m = re.search(rf'\b{key}\s*=\s*"([^"]*)"', blk)
        return m.group(1) if m else default

    def get_num(blk: str, key: str, default: float) -> float:
        m = re.search(rf"\b{key}\s*=\s*(-?[0-9]+(?:\.[0-9]+)?)", blk)
        return float(m.group(1)) if m else default

    def get_bool(blk: str, key: str, default: bool) -> bool:
        m = re.search(rf"\b{key}\s*=\s*(true|false)", blk)
        return (m.group(1) == "true") if m else default

    kb_layout = get_str(inp_blk, "kb_layout", str(_hypr_getoption("input:kb_layout") or "us"))
    kb_variant = get_str(inp_blk, "kb_variant", str(_hypr_getoption("input:kb_variant") or ""))
    kb_options = get_str(inp_blk, "kb_options", str(_hypr_getoption("input:kb_options") or ""))
    repeat_delay = int(round(get_num(inp_blk, "repeat_delay", float(_hypr_getoption("input:repeat_delay") or 600))))
    repeat_rate = int(round(get_num(inp_blk, "repeat_rate", float(_hypr_getoption("input:repeat_rate") or 25))))
    mouse_sens = round(get_num(inp_blk, "sensitivity", float(_hypr_getoption("input:sensitivity") or 0.0)), 2)
    raw_accel = get_str(inp_blk, "accel_profile", str(_hypr_getoption("input:accel_profile") or "adaptive")).strip().lower()
    accel_profile = "flat" if raw_accel == "flat" else "adaptive"

    nat_scroll = get_bool(tp_blk, "natural_scroll", False)
    tap_click = get_bool(tp_blk, "tap_to_click", True)
    dwt = get_bool(tp_blk, "disable_while_typing", True)
    scroll_fac = round(get_num(tp_blk, "scroll_factor", 1.0), 2)

    # Parse managed/existing hl.device({ name = "...", sensitivity = ... }) blocks
    dev_sens_map: dict[str, float] = {}
    for m in re.finditer(r"hl\.device\s*\(\s*\{([^}]*)\}\s*\)", clean, flags=re.DOTALL):
        blk = m.group(1)
        nm = re.search(r'\bname\s*=\s*"([^"]+)"', blk)
        sm = re.search(r"\bsensitivity\s*=\s*(-?[0-9]+(?:\.[0-9]+)?)", blk)
        if nm and sm:
            dev_sens_map[nm.group(1)] = round(float(sm.group(1)), 2)

    detected_tp = _list_touchpad_devices()
    touchpads: list[dict[str, Any]] = []
    seen_tp: set[str] = set()
    for name in detected_tp:
        seen_tp.add(name)
        touchpads.append({"name": name, "sensitivity": dev_sens_map.get(name, 0.0)})
    for name, sens in dev_sens_map.items():
        if name not in seen_tp and any(t in name.lower() for t in ("touchpad", "trackpad", "synaptics", "elan")):
            touchpads.append({"name": name, "sensitivity": sens})

    return {
        "kbLayout": kb_layout,
        "kbVariant": kb_variant,
        "kbOptions": kb_options,
        "repeatDelay": int(_clamp(repeat_delay, 100, 2000)),
        "repeatRate": int(_clamp(repeat_rate, 5, 100)),
        "mouseSensitivity": round(_clamp(mouse_sens, -1.0, 1.0), 2),
        "accelProfile": accel_profile,
        "touchpads": touchpads,
        "touchpadNaturalScroll": nat_scroll,
        "touchpadTapToClick": tap_click,
        "touchpadDisableWhileTyping": dwt,
        "touchpadScrollFactor": round(_clamp(scroll_fac, 0.1, 3.0), 2),
        "fcitxRunning": _is_fcitx_running(),
    }


def _lua_quote(val: str) -> str:
    return '"' + str(val).replace("\\", "\\\\").replace('"', '\\"').replace("\n", "") + '"'


def _set_or_insert_lua_kv(text: str, block_name: str, key: str, value_expr: str, indent: str) -> str:
    pat_kv = rf"(\b{re.escape(key)}\s*=\s*)(\"[^\"]*\"|true|false|-?[0-9]+(?:\.[0-9]+)?)"
    m_blk = re.search(rf"\b{block_name}\s*=\s*\{{", text)
    if not m_blk:
        return text
    start = m_blk.end()
    depth = 1
    i = start
    in_q: str | None = None
    esc = False
    while i < len(text) and depth > 0:
        ch = text[i]
        if esc:
            esc = False
        elif ch == "\\" and in_q:
            esc = True
        elif in_q:
            if ch == in_q:
                in_q = None
        elif ch in ('"', "'"):
            in_q = ch
        elif ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
        i += 1
    end = i - 1
    inner = text[start:end]
    # Only replace outside nested subtables if updating `input` directly
    if block_name == "input" and key != "touchpad":
        tp_m = re.search(r"\btouchpad\s*=\s*\{", inner)
        search_head = inner[:tp_m.start()] if tp_m else inner
        if re.search(pat_kv, search_head):
            new_head = re.sub(pat_kv, lambda mm: mm.group(1) + value_expr, search_head, count=1)
            return text[:start] + new_head + inner[len(search_head):] + text[end:]
        insert_line = f"\n{indent}{key} = {value_expr},"
        if tp_m:
            return text[:start] + search_head.rstrip() + insert_line + "\n" + inner[tp_m.start() - len(indent):] + text[end:]
        return text[:start] + inner.rstrip() + insert_line + "\n    " + text[end:]
    if re.search(pat_kv, inner):
        new_inner = re.sub(pat_kv, lambda mm: mm.group(1) + value_expr, inner, count=1)
        return text[:start] + new_inner + text[end:]
    return text[:start] + inner.rstrip() + f"\n{indent}{key} = {value_expr},\n        " + text[end:]


def write_hypr_input(payload: dict[str, Any], config_path: Path | None = None) -> dict[str, Any]:
    path = config_path or _default_input_lua_path()
    path.parent.mkdir(parents=True, exist_ok=True)

    kb_layout = str(payload.get("kbLayout") or "us").strip() or "us"
    kb_variant = str(payload.get("kbVariant") or "").strip()
    kb_options = str(payload.get("kbOptions") or "").strip()
    repeat_delay = int(_clamp(float(payload.get("repeatDelay", 600)), 100, 2000))
    repeat_rate = int(_clamp(float(payload.get("repeatRate", 25)), 5, 100))
    mouse_sens = round(_clamp(float(payload.get("mouseSensitivity", 0.0)), -1.0, 1.0), 2)
    raw_accel = str(payload.get("accelProfile") or "adaptive").strip().lower()
    accel_profile = "flat" if raw_accel == "flat" else "adaptive"
    nat_scroll = bool(payload.get("touchpadNaturalScroll", False))
    tap_click = bool(payload.get("touchpadTapToClick", True))
    dwt = bool(payload.get("touchpadDisableWhileTyping", True))
    scroll_fac = round(_clamp(float(payload.get("touchpadScrollFactor", 1.0)), 0.1, 3.0), 2)
    touchpads = payload.get("touchpads") if isinstance(payload.get("touchpads"), list) else []

    lock_dir = os.environ.get("XDG_RUNTIME_DIR") or "/tmp"
    lock_path = os.path.join(lock_dir, f"paithosh-hypr-cfg-{os.getuid()}.lock")
    with open(lock_path, "w", encoding="utf-8") as lf:
        fcntl.flock(lf, fcntl.LOCK_EX)
        txt = path.read_text(encoding="utf-8") if path.is_file() else DEFAULT_INPUT_LUA_TEMPLATE
        if not txt.strip() or not re.search(r"\binput\s*=\s*\{", txt):
            txt = DEFAULT_INPUT_LUA_TEMPLATE

        txt = _set_or_insert_lua_kv(txt, "input", "kb_layout", _lua_quote(kb_layout), "        ")
        txt = _set_or_insert_lua_kv(txt, "input", "kb_variant", _lua_quote(kb_variant), "        ")
        txt = _set_or_insert_lua_kv(txt, "input", "kb_options", _lua_quote(kb_options), "        ")
        txt = _set_or_insert_lua_kv(txt, "input", "repeat_delay", str(repeat_delay), "        ")
        txt = _set_or_insert_lua_kv(txt, "input", "repeat_rate", str(repeat_rate), "        ")
        txt = _set_or_insert_lua_kv(txt, "input", "sensitivity", f"{mouse_sens:.2f}", "        ")
        txt = _set_or_insert_lua_kv(txt, "input", "accel_profile", _lua_quote(accel_profile), "        ")

        if not re.search(r"\btouchpad\s*=\s*\{", txt):
            txt = _set_or_insert_lua_kv(txt, "input", "touchpad", "{\n        }", "        ")
        txt = _set_or_insert_lua_kv(txt, "touchpad", "natural_scroll", "true" if nat_scroll else "false", "            ")
        txt = _set_or_insert_lua_kv(txt, "touchpad", "tap_to_click", "true" if tap_click else "false", "            ")
        txt = _set_or_insert_lua_kv(txt, "touchpad", "disable_while_typing", "true" if dwt else "false", "            ")
        txt = _set_or_insert_lua_kv(txt, "touchpad", "scroll_factor", f"{scroll_fac:.2f}", "            ")

        txt = re.sub(
            r"\n?-- paithosh:input-devices:start.*?-- paithosh:input-devices:end\n?",
            "\n",
            txt,
            flags=re.DOTALL,
        ).rstrip() + "\n"

        dev_lines: list[str] = []
        for tp in touchpads:
            if not isinstance(tp, dict):
                continue
            name = str(tp.get("name") or "").strip()
            if not name:
                continue
            sens = round(_clamp(float(tp.get("sensitivity", 0.0)), -1.0, 1.0), 2)
            dev_lines.append(
                "hl.device({\n"
                f"    name        = {_lua_quote(name)},\n"
                f"    sensitivity = {sens:.2f},\n"
                "})"
            )
        if dev_lines:
            txt += "\n-- paithosh:input-devices:start\n" + "\n".join(dev_lines) + "\n-- paithosh:input-devices:end\n"

        tmp = Path(f"{path}.tmp.{os.getpid()}")
        tmp.write_text(txt, encoding="utf-8")
        if shutil.which("luac"):
            chk = subprocess.run(["luac", "-p", str(tmp)], capture_output=True, text=True)
            if chk.returncode != 0:
                tmp.unlink(missing_ok=True)
                raise RuntimeError(f"Lua syntax error: {chk.stderr.strip()}")
        with open(tmp, "r+", encoding="utf-8") as tf:
            tf.flush()
            os.fsync(tf.fileno())
        os.replace(tmp, path)

    return {"ok": True, "path": str(path)}


OTD_DEFAULT_SOCKET = "/tmp/CoreFxPipe_OpenTabletDriver.Daemon"
OTD_REPO_TAR_URL = "https://github.com/OpenTabletDriver/Plugin-Repository/archive/refs/heads/master.tar.gz"
OTD_REPO_CACHE_TTL_SEC = 6 * 3600


def _cache_home() -> Path:
    return Path(os.environ.get("XDG_CACHE_HOME") or (Path.home() / ".cache"))


def _paithosh_profiles_dir() -> Path:
    return _config_home() / "paithosh" / "tablet-profiles"


def _otd_config_dir() -> Path:
    return _config_home() / "OpenTabletDriver"


def _find_otd_socket() -> str:
    env_sock = os.environ.get("OTD_SOCKET_PATH", "").strip()
    if env_sock and os.path.exists(env_sock):
        return env_sock
    if os.path.exists(OTD_DEFAULT_SOCKET):
        return OTD_DEFAULT_SOCKET
    rt = os.environ.get("XDG_RUNTIME_DIR", "").strip()
    if rt:
        cand = os.path.join(rt, "CoreFxPipe_OpenTabletDriver.Daemon")
        if os.path.exists(cand):
            return cand
    return ""


class OtdRpcClient:
    """Minimal StreamJsonRpc client over OpenTabletDriver's Unix socket."""

    def __init__(self, socket_path: str, timeout: float = 4.0) -> None:
        self.socket_path = socket_path
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.settimeout(timeout)
        self.sock.connect(socket_path)
        self._buf = b""
        self._next_id = 1

    def close(self) -> None:
        try:
            self.sock.close()
        except OSError:
            pass

    def __enter__(self) -> "OtdRpcClient":
        return self

    def __exit__(self, *_: Any) -> None:
        self.close()

    def send_raw(self, payload: dict[str, Any]) -> None:
        body = json.dumps(payload, separators=(",", ":")).encode("utf-8")
        frame = f"Content-Length: {len(body)}\r\n\r\n".encode("ascii") + body
        self.sock.sendall(frame)

    def recv_frame(self) -> dict[str, Any] | None:
        while b"\r\n\r\n" not in self._buf:
            chunk = self.sock.recv(8192)
            if not chunk:
                return None
            self._buf += chunk
        hdr, rest = self._buf.split(b"\r\n\r\n", 1)
        cl = 0
        for line in hdr.decode("ascii", errors="ignore").split("\r\n"):
            if line.lower().startswith("content-length:"):
                cl = int(line.split(":", 1)[1].strip())
        while len(rest) < cl:
            chunk = self.sock.recv(max(4096, cl - len(rest)))
            if not chunk:
                return None
            rest += chunk
        body = rest[:cl]
        self._buf = rest[cl:]
        return json.loads(body.decode("utf-8"))

    def call(self, method: str, params: list[Any] | None = None) -> Any:
        req_id = self._next_id
        self._next_id += 1
        self.send_raw({
            "jsonrpc": "2.0",
            "id": req_id,
            "method": method,
            "params": params if params is not None else [],
        })
        while True:
            msg = self.recv_frame()
            if msg is None:
                raise ConnectionError(f"OTD daemon closed connection during {method}")
            if msg.get("id") == req_id:
                if "error" in msg and msg["error"] is not None:
                    err = msg["error"]
                    raise RuntimeError(err.get("message") if isinstance(err, dict) else str(err))
                return msg.get("result")


def _read_compressed_uint(buf: bytes, idx: int) -> tuple[int, int]:
    if idx >= len(buf):
        return 0, idx
    b0 = buf[idx]
    if (b0 & 0x80) == 0:
        return b0, idx + 1
    if (b0 & 0xC0) == 0x80 and idx + 1 < len(buf):
        return ((b0 & 0x3F) << 8) | buf[idx + 1], idx + 2
    if idx + 3 < len(buf):
        val = ((b0 & 0x1F) << 24) | (buf[idx + 1] << 16) | (buf[idx + 2] << 8) | buf[idx + 3]
        return val, idx + 4
    return 0, len(buf)


def _read_ser_string(buf: bytes, idx: int) -> tuple[str | None, int]:
    if idx >= len(buf):
        return None, idx
    if buf[idx] == 0xFF:
        return None, idx + 1
    ln, st = _read_compressed_uint(buf, idx)
    if st + ln > len(buf):
        return None, len(buf)
    return buf[st:st + ln].decode("utf-8", errors="replace"), st + ln


def _read_ser_elem(buf: bytes, idx: int, etype: int) -> tuple[Any, int]:
    if etype == 0x02 and idx < len(buf):  # bool
        return bool(buf[idx]), idx + 1
    if etype in (0x08, 0x09) and idx + 4 <= len(buf):  # i4/u4
        fmt = "<i" if etype == 0x08 else "<I"
        return struct.unpack_from(fmt, buf, idx)[0], idx + 4
    if etype in (0x0A, 0x0B) and idx + 8 <= len(buf):  # i8/u8
        fmt = "<q" if etype == 0x0A else "<Q"
        return struct.unpack_from(fmt, buf, idx)[0], idx + 8
    if etype == 0x0C and idx + 4 <= len(buf):  # r4
        return round(struct.unpack_from("<f", buf, idx)[0], 6), idx + 4
    if etype == 0x0D and idx + 8 <= len(buf):  # r8
        return round(struct.unpack_from("<d", buf, idx)[0], 6), idx + 8
    if etype == 0x0E:  # string
        return _read_ser_string(buf, idx)
    if etype == 0x1C and idx < len(buf):  # boxed object
        inner_type = buf[idx]
        if inner_type == 0xFF:
            return None, idx + 1
        return _read_ser_elem(buf, idx + 1, inner_type)
    return None, len(buf)


def _decode_attr_fixed_args(sig: bytes, blob: bytes) -> list[Any]:
    if len(sig) < 3 or len(blob) < 2 or blob[0] != 0x01 or blob[1] != 0x00:
        return []
    param_count = sig[1]
    idx = 2
    sig_idx = 3  # skip callConv, paramCount, retType (0x01=void)
    args: list[Any] = []
    for _ in range(param_count):
        if sig_idx >= len(sig):
            break
        etype = sig[sig_idx]
        sig_idx += 1
        val, idx = _read_ser_elem(blob, idx, etype)
        args.append(val)
    return args


def parse_dotnet_plugin_dll(dll_path: Path) -> dict[str, dict[str, Any]]:
    """Extract OTD plugin class & property metadata from a .NET assembly using pure-Python ECMA-335 parsing."""
    try:
        data = dll_path.read_bytes()
        if len(data) < 0x80 or data[:2] != b"MZ":
            return {}
        e_lfanew = struct.unpack_from("<I", data, 0x3C)[0]
        if e_lfanew + 24 >= len(data) or data[e_lfanew:e_lfanew + 4] != b"PE\0\0":
            return {}
        num_sec = struct.unpack_from("<H", data, e_lfanew + 6)[0]
        opt_size = struct.unpack_from("<H", data, e_lfanew + 20)[0]
        magic = struct.unpack_from("<H", data, e_lfanew + 24)[0]
        dd_off = e_lfanew + 24 + (112 if magic == 0x20B else 96)
        cli_rva, _ = struct.unpack_from("<II", data, dd_off + 14 * 8)
        if cli_rva == 0:
            return {}
        sec_off = e_lfanew + 24 + opt_size
        sections = [
            struct.unpack_from("<IIII", data[sec_off + i * 40:sec_off + (i + 1) * 40], 8)
            for i in range(num_sec)
        ]

        def rva_to_off(rva: int) -> int:
            for vsize, vaddr, rsize, raddr in sections:
                if vaddr <= rva < vaddr + max(vsize, rsize):
                    return raddr + (rva - vaddr)
            raise ValueError(f"Unmapped RVA {rva}")

        cli_off = rva_to_off(cli_rva)
        meta_rva, _ = struct.unpack_from("<II", data, cli_off + 8)
        meta_off = rva_to_off(meta_rva)
        if data[meta_off:meta_off + 4] != b"BSJB":
            return {}
        ver_len = struct.unpack_from("<I", data, meta_off + 12)[0]
        pos = (meta_off + 16 + ver_len + 3) & ~3
        num_streams = struct.unpack_from("<H", data, pos + 2)[0]
        pos += 4
        streams: dict[str, bytes] = {}
        for _ in range(num_streams):
            s_off, s_sz = struct.unpack_from("<II", data, pos)
            pos += 8
            end_name = data.index(b"\0", pos)
            sname = data[pos:end_name].decode("ascii", errors="ignore")
            pos = (end_name + 4) & ~3
            streams[sname] = data[meta_off + s_off:meta_off + s_off + s_sz]

        strs = streams.get("#Strings", b"")
        blobs = streams.get("#Blob", b"")
        t = streams.get("#~") or streams.get("#-") or b""
        if len(t) < 24:
            return {}

        def get_str(idx: int) -> str:
            if idx <= 0 or idx >= len(strs):
                return ""
            end = strs.find(b"\0", idx)
            return strs[idx:end].decode("utf-8", errors="replace") if end != -1 else ""

        def get_blob(idx: int) -> bytes:
            if idx <= 0 or idx >= len(blobs):
                return b""
            ln, st = _read_compressed_uint(blobs, idx)
            return blobs[st:st + ln]

        heap_sizes, _, valid, _ = struct.unpack_from("<BBQQ", t, 6)
        str_sz = 4 if (heap_sizes & 1) else 2
        guid_sz = 4 if (heap_sizes & 2) else 2
        blob_sz = 4 if (heap_sizes & 4) else 2
        rc: dict[int, int] = {}
        off = 24
        for tid in range(64):
            if (valid >> tid) & 1:
                rc[tid] = struct.unpack_from("<I", t, off)[0]
                off += 4
            else:
                rc[tid] = 0

        def idx_sz(tids: list[int], bits: int) -> int:
            mx = max((rc.get(tid, 0) for tid in tids), default=0)
            return 4 if mx >= (1 << (16 - bits)) else 2

        def tbl_sz(tid: int) -> int:
            return 4 if rc.get(tid, 0) >= 65536 else 2

        tdor_sz = idx_sz([0x02, 0x01, 0x1B], 2)
        hc_sz = idx_sz([0x06, 0x04, 0x01, 0x02, 0x08, 0x09, 0x0A, 0x00, 0x0E, 0x17, 0x14, 0x11, 0x1A, 0x1B, 0x20, 0x23, 0x26, 0x27, 0x2A, 0x2C], 5)
        cat_sz = idx_sz([0x06, 0x0A], 3)
        mrp_sz = idx_sz([0x02, 0x01, 0x1A, 0x06, 0x1B], 3)
        res_sz = idx_sz([0x00, 0x1A, 0x23, 0x01], 2)
        hs_sz = idx_sz([0x17, 0x14], 1)
        hfm_sz = idx_sz([0x04, 0x08], 1)
        hca_sz = idx_sz([0x04, 0x08, 0x17], 2)
        mds_sz = idx_sz([0x06, 0x0A], 1)
        impl_sz = idx_sz([0x26, 0x23, 0x27], 2)
        hs_sec_sz = idx_sz([0x02, 0x06, 0x20], 2)
        tom_sz = idx_sz([0x02, 0x06], 1)

        row_sizes = {
            0x00: 2 + str_sz + guid_sz * 3,
            0x01: res_sz + str_sz + str_sz,
            0x02: 4 + str_sz + str_sz + tdor_sz + tbl_sz(0x04) + tbl_sz(0x06),
            0x04: 2 + str_sz + blob_sz,
            0x06: 4 + 2 + 2 + str_sz + blob_sz + tbl_sz(0x08),
            0x08: 2 + 2 + str_sz,
            0x09: tbl_sz(0x02) + tdor_sz,
            0x0A: mrp_sz + str_sz + blob_sz,
            0x0B: 2 + hca_sz + blob_sz,
            0x0C: hc_sz + cat_sz + blob_sz,
            0x0D: hfm_sz + blob_sz,
            0x0E: 2 + hs_sec_sz + blob_sz,
            0x0F: 2 + 4 + tbl_sz(0x02),
            0x10: 4 + tbl_sz(0x04),
            0x11: blob_sz,
            0x12: tbl_sz(0x02) + tbl_sz(0x14),
            0x14: 2 + str_sz + tdor_sz,
            0x15: tbl_sz(0x02) + tbl_sz(0x17),
            0x17: 2 + str_sz + blob_sz,
            0x18: 2 + tbl_sz(0x06) + hs_sz,
            0x19: tbl_sz(0x02) + mds_sz + mds_sz,
            0x1A: str_sz,
            0x1B: blob_sz,
            0x1C: 2 + hfm_sz + str_sz + tbl_sz(0x1A),
            0x1D: 4 + tbl_sz(0x04),
            0x20: 4 + 2 * 4 + 4 + blob_sz + str_sz + str_sz,
            0x23: 2 * 4 + 4 + blob_sz + str_sz + str_sz + blob_sz,
            0x26: 4 + str_sz + blob_sz,
            0x27: 4 + 4 + str_sz + str_sz + impl_sz,
            0x28: 4 + 4 + str_sz + impl_sz,
            0x29: tbl_sz(0x02) + tbl_sz(0x02),
            0x2A: 2 + 2 + tom_sz + str_sz,
            0x2B: mds_sz + blob_sz,
            0x2C: tbl_sz(0x2A) + tdor_sz,
        }

        offsets: dict[int, int] = {}
        for tid in range(64):
            if (valid >> tid) & 1:
                if tid not in row_sizes:
                    return {}
                offsets[tid] = off
                off += rc[tid] * row_sizes[tid]

        def read_u(p: int, sz: int) -> tuple[int, int]:
            if sz == 4:
                return struct.unpack_from("<I", t, p)[0], p + 4
            return struct.unpack_from("<H", t, p)[0], p + 2

        type_refs: dict[int, tuple[str, str]] = {}
        for r in range(1, rc[0x01] + 1):
            p = offsets[0x01] + (r - 1) * row_sizes[0x01]
            _, p = read_u(p, res_sz)
            nm_i, p = read_u(p, str_sz)
            ns_i, p = read_u(p, str_sz)
            type_refs[r] = (get_str(ns_i), get_str(nm_i))

        type_defs: dict[int, tuple[str, str]] = {}
        td_abstract: dict[int, bool] = {}
        for r in range(1, rc[0x02] + 1):
            p = offsets[0x02] + (r - 1) * row_sizes[0x02]
            flags, p = read_u(p, 4)
            td_abstract[r] = bool(flags & 0x000000A0)
            nm_i, p = read_u(p, str_sz)
            ns_i, p = read_u(p, str_sz)
            type_defs[r] = (get_str(ns_i), get_str(nm_i))

        props: dict[int, dict[str, Any]] = {}
        type_map = {0x02: "bool", 0x08: "int", 0x09: "int", 0x0A: "int", 0x0C: "float", 0x0D: "double", 0x0E: "string"}
        for r in range(1, rc[0x17] + 1):
            p = offsets[0x17] + (r - 1) * row_sizes[0x17]
            p += 2
            nm_i, p = read_u(p, str_sz)
            sig_i, p = read_u(p, blob_sz)
            sig = get_blob(sig_i)
            ptype = type_map.get(sig[2], "string") if len(sig) >= 3 else "string"
            props[r] = {"property": get_str(nm_i), "type": ptype}

        prop_owner: dict[int, int] = {}
        pm_list: list[tuple[int, int]] = []
        for r in range(1, rc[0x15] + 1):
            p = offsets[0x15] + (r - 1) * row_sizes[0x15]
            parent_td, p = read_u(p, tbl_sz(0x02))
            plist_start, p = read_u(p, tbl_sz(0x17))
            pm_list.append((parent_td, plist_start))
        for i, (parent_td, start_p) in enumerate(pm_list):
            end_p = pm_list[i + 1][1] if i + 1 < len(pm_list) else rc[0x17] + 1
            for pr in range(start_p, end_p):
                prop_owner[pr] = parent_td

        member_refs: dict[int, tuple[tuple[str, str], str, bytes]] = {}
        for r in range(1, rc[0x0A] + 1):
            p = offsets[0x0A] + (r - 1) * row_sizes[0x0A]
            cls_coded, p = read_u(p, mrp_sz)
            nm_i, p = read_u(p, str_sz)
            sig_i, p = read_u(p, blob_sz)
            tag = cls_coded & 7
            rid = cls_coded >> 3
            cls_name = type_refs.get(rid, ("", "")) if tag == 1 else (type_defs.get(rid, ("", "")) if tag == 0 else ("", ""))
            member_refs[r] = (cls_name, get_str(nm_i), get_blob(sig_i))

        class_names: dict[int, str] = {}
        prop_meta: dict[tuple[int, int], dict[str, Any]] = {}

        for r in range(1, rc[0x0C] + 1):
            p = offsets[0x0C] + (r - 1) * row_sizes[0x0C]
            parent, p = read_u(p, hc_sz)
            ctype, p = read_u(p, cat_sz)
            val_i, p = read_u(p, blob_sz)
            ptag, prid = parent & 0x1F, parent >> 5
            ctag, crid = ctype & 0x07, ctype >> 3
            if ctag != 3 or crid not in member_refs:
                continue
            attr_cls, _, attr_sig = member_refs[crid]
            attr_name = attr_cls[1]
            args = _decode_attr_fixed_args(attr_sig, get_blob(val_i))
            if ptag == 0x02 and attr_name == "PluginNameAttribute" and args and args[0]:
                class_names[prid] = str(args[0])
            elif ptag == 0x09 and prid in props:
                if attr_name not in {
                    "PropertyAttribute",
                    "BooleanPropertyAttribute",
                    "SliderPropertyAttribute",
                    "UnitAttribute",
                    "DefaultPropertyValueAttribute",
                    "ToolTipAttribute",
                }:
                    continue
                owner_td = prop_owner.get(prid, 0)
                if not owner_td:
                    continue
                entry = prop_meta.setdefault((owner_td, prid), dict(props[prid]))
                entry.setdefault("label", entry["property"])
                entry.setdefault("unit", "")
                entry.setdefault("defaultValue", None)
                entry.setdefault("min", None)
                entry.setdefault("max", None)
                entry.setdefault("tooltip", "")
                if attr_name == "PropertyAttribute" and args and args[0]:
                    entry["label"] = str(args[0])
                elif attr_name == "BooleanPropertyAttribute" and args:
                    entry["type"] = "bool"
                    if args[0]:
                        entry["label"] = str(args[0])
                elif attr_name == "UnitAttribute" and args and args[0]:
                    entry["unit"] = str(args[0])
                elif attr_name == "DefaultPropertyValueAttribute" and args:
                    entry["defaultValue"] = args[0]
                elif attr_name == "ToolTipAttribute" and args and args[0]:
                    entry["tooltip"] = str(args[0])
                elif attr_name == "SliderPropertyAttribute" and len(args) >= 4:
                    if args[0]:
                        entry["label"] = str(args[0])
                    entry["min"] = args[1]
                    entry["max"] = args[2]
                    if entry.get("defaultValue") is None:
                        entry["defaultValue"] = args[3]

        out: dict[str, dict[str, Any]] = {}
        props_by_td: dict[int, list[dict[str, Any]]] = {}
        for (td_id, _), pmeta in sorted(prop_meta.items(), key=lambda kv: kv[0][1]):
            props_by_td.setdefault(td_id, []).append(pmeta)

        for td_id in sorted(set(class_names.keys()) | set(props_by_td.keys())):
            if td_abstract.get(td_id, False):
                continue
            ns, name = type_defs.get(td_id, ("", ""))
            if not name:
                continue
            path = f"{ns}.{name}" if ns else name
            out[path] = {
                "path": path,
                "pluginName": class_names.get(td_id) or name,
                "properties": props_by_td.get(td_id, []),
            }
        return out
    except Exception:
        return {}


def _detect_otd_version() -> str:
    if shutil.which("rpm"):
        try:
            res = subprocess.run(["rpm", "-q", "--qf", "%{VERSION}", "opentabletdriver"], capture_output=True, text=True, timeout=2)
            if res.returncode == 0 and res.stdout.strip():
                return res.stdout.strip()
        except Exception:
            pass
    if shutil.which("pacman"):
        try:
            res = subprocess.run(["pacman", "-Q", "opentabletdriver"], capture_output=True, text=True, timeout=2)
            if res.returncode == 0 and res.stdout.strip():
                parts = res.stdout.strip().split()
                if len(parts) >= 2:
                    return parts[1].split("-")[0]
        except Exception:
            pass
    if shutil.which("dpkg-query"):
        try:
            res = subprocess.run(["dpkg-query", "-W", "-f=${Version}", "opentabletdriver"], capture_output=True, text=True, timeout=2)
            if res.returncode == 0 and res.stdout.strip():
                return res.stdout.strip().split("-")[0]
        except Exception:
            pass
    if shutil.which("otd"):
        try:
            res = subprocess.run(["otd", "--version"], capture_output=True, text=True, timeout=2)
            m = re.search(r"(\d+(?:\.\d+)+)", res.stdout + res.stderr)
            if m:
                return m.group(1)
        except Exception:
            pass
    return ""


def _format_tablets(raw_tablets: list[Any]) -> list[dict[str, Any]]:
    out: list[dict[str, Any]] = []
    for t in raw_tablets or []:
        if not isinstance(t, dict):
            continue
        props = t.get("Properties") or {}
        specs = props.get("Specifications") or {}
        dig = specs.get("Digitizer") or {}
        pen = specs.get("Pen") or {}
        out.append({
            "name": str(props.get("Name") or "Unknown Tablet"),
            "widthMm": float(dig.get("Width") or 0.0),
            "heightMm": float(dig.get("Height") or 0.0),
            "maxX": float(dig.get("MaxX") or 0.0),
            "maxY": float(dig.get("MaxY") or 0.0),
            "maxPressure": float(pen.get("MaxPressure") or 8191.0),
            "buttonCount": int(pen.get("ButtonCount") or 2),
        })
    return out


def _scan_installed_plugins(plugin_dir: Path, settings: dict[str, Any] | None = None) -> tuple[list[dict[str, Any]], dict[str, dict[str, Any]]]:
    installed: list[dict[str, Any]] = []
    schemas: dict[str, dict[str, Any]] = {}
    if plugin_dir.is_dir():
        for entry in sorted(plugin_dir.iterdir(), key=lambda p: p.name.lower()):
            if not entry.is_dir():
                continue
            meta_file = entry / "metadata.json"
            meta: dict[str, Any] = {}
            if meta_file.is_file():
                try:
                    meta = json.loads(meta_file.read_text(encoding="utf-8"))
                except Exception:
                    meta = {}
            installed.append({
                "folder": entry.name,
                "name": str(meta.get("Name") or entry.name),
                "owner": str(meta.get("Owner") or ""),
                "version": str(meta.get("PluginVersion") or ""),
                "description": str(meta.get("Description") or ""),
            })
            for dll in sorted(entry.glob("*.dll")):
                parsed = parse_dotnet_plugin_dll(dll)
                for path_key, info in parsed.items():
                    info["folder"] = entry.name
                    schemas[path_key] = info

    # Fallback: ensure any filter already present in settings.json has a renderable schema
    for prof in (settings or {}).get("Profiles", []) or []:
        if not isinstance(prof, dict):
            continue
        for flt in prof.get("Filters", []) or []:
            if not isinstance(flt, dict):
                continue
            fpath = str(flt.get("Path") or "")
            if not fpath:
                continue
            if fpath not in schemas:
                schemas[fpath] = {
                    "path": fpath,
                    "pluginName": fpath.split(".")[-1],
                    "folder": "",
                    "properties": [],
                }
            known_props = {p["property"] for p in schemas[fpath]["properties"]}
            for st in flt.get("Settings", []) or []:
                pname = str(st.get("Property") or "")
                if pname and pname not in known_props:
                    val = st.get("Value")
                    ptype = "bool" if isinstance(val, bool) else ("int" if isinstance(val, int) else ("float" if isinstance(val, float) else "string"))
                    schemas[fpath]["properties"].append({
                        "property": pname,
                        "label": pname,
                        "unit": "",
                        "type": ptype,
                        "defaultValue": val,
                        "min": None,
                        "max": None,
                        "tooltip": "",
                    })
                    known_props.add(pname)
    return installed, schemas


def otd_status() -> dict[str, Any]:
    installed = bool(shutil.which("otd-daemon"))
    sock_path = _find_otd_socket()
    version = _detect_otd_version() if installed else ""
    daemon_running = False
    tablets: list[dict[str, Any]] = []
    settings: dict[str, Any] | None = None
    plugin_dir = _otd_config_dir() / "Plugins"

    if sock_path:
        try:
            with OtdRpcClient(sock_path, timeout=2.5) as client:
                daemon_running = True
                raw_tablets = client.call("GetTablets", [])
                tablets = _format_tablets(raw_tablets)
                settings = client.call("GetSettings", [])
                try:
                    app_info = client.call("GetApplicationInfo", [])
                    if isinstance(app_info, dict) and app_info.get("PluginDirectory"):
                        plugin_dir = Path(app_info["PluginDirectory"])
                except Exception:
                    pass
        except Exception:
            daemon_running = False

    if not daemon_running and shutil.which("systemctl"):
        try:
            res = subprocess.run(["systemctl", "--user", "is-active", "opentabletdriver.service"], capture_output=True, text=True, timeout=1.5)
            if res.returncode == 0 and res.stdout.strip() == "active" and sock_path:
                daemon_running = True
        except Exception:
            pass

    if settings is None:
        sfile = _otd_config_dir() / "settings.json"
        if sfile.is_file():
            try:
                settings = json.loads(sfile.read_text(encoding="utf-8"))
            except Exception:
                settings = None

    installed_plugins, filter_schemas = _scan_installed_plugins(plugin_dir, settings)
    return {
        "installed": installed,
        "daemonRunning": daemon_running,
        "version": version,
        "socketPath": sock_path,
        "tablets": tablets,
        "settings": settings,
        "installedPlugins": installed_plugins,
        "filterSchemas": filter_schemas,
    }


def otd_apply(settings_path: Path, persist: bool = False) -> dict[str, Any]:
    sock_path = _find_otd_socket()
    if not sock_path:
        raise RuntimeError("OpenTabletDriver daemon socket not available")
    settings = json.loads(settings_path.read_text(encoding="utf-8"))
    if not isinstance(settings, dict) or "Profiles" not in settings:
        raise ValueError("Invalid OpenTabletDriver settings payload")
    with OtdRpcClient(sock_path, timeout=4.0) as client:
        client.call("SetSettings", [settings])
        app_info = {}
        if persist:
            try:
                app_info = client.call("GetApplicationInfo", []) or {}
            except Exception:
                app_info = {}
    if persist:
        persisted = False
        if shutil.which("otd"):
            try:
                res = subprocess.run(["otd", "savedefaultsettings"], capture_output=True, text=True, timeout=4)
                persisted = (res.returncode == 0)
            except Exception:
                persisted = False
        if not persisted:
            sfile = Path(app_info.get("SettingsFile") or (_otd_config_dir() / "settings.json"))
            sfile.parent.mkdir(parents=True, exist_ok=True)
            tmp = Path(f"{sfile}.tmp.{os.getpid()}")
            tmp.write_text(json.dumps(settings, indent=2), encoding="utf-8")
            os.replace(tmp, sfile)
    return {"ok": True, "persisted": persist}


def otd_save() -> dict[str, Any]:
    sock_path = _find_otd_socket()
    if not sock_path:
        raise RuntimeError("OpenTabletDriver daemon socket not available")
    if shutil.which("otd"):
        res = subprocess.run(["otd", "savedefaultsettings"], capture_output=True, text=True, timeout=4)
        if res.returncode == 0:
            return {"ok": True}
    with OtdRpcClient(sock_path, timeout=3.0) as client:
        settings = client.call("GetSettings", [])
        app_info = client.call("GetApplicationInfo", []) or {}
    sfile = Path(app_info.get("SettingsFile") or (_otd_config_dir() / "settings.json"))
    sfile.parent.mkdir(parents=True, exist_ok=True)
    tmp = Path(f"{sfile}.tmp.{os.getpid()}")
    tmp.write_text(json.dumps(settings, indent=2), encoding="utf-8")
    os.replace(tmp, sfile)
    return {"ok": True}


def otd_detect() -> dict[str, Any]:
    sock_path = _find_otd_socket()
    if not sock_path:
        raise RuntimeError("OpenTabletDriver daemon socket not available")
    with OtdRpcClient(sock_path, timeout=4.0) as client:
        client.call("DetectTablets", [])
        time.sleep(0.15)
        tablets = _format_tablets(client.call("GetTablets", []))
    return {"ok": True, "tablets": tablets}


def _parse_debug_report_payload(msg: dict[str, Any]) -> dict[str, Any] | None:
    params = msg.get("params")
    if not isinstance(params, list) or not params:
        return None
    item = params[0]
    if not isinstance(item, dict):
        return None
    raw_tab = item.get("Tablet")
    if isinstance(raw_tab, dict):
        tname = str((raw_tab.get("Properties") or {}).get("Name") or raw_tab.get("Name") or "")
    else:
        tname = str(raw_tab or "")

    rep = item.get("Data")
    if not isinstance(rep, dict):
        rep = item.get("ReportData")
    if not isinstance(rep, dict):
        rep = item
    pos = rep.get("Position")
    if isinstance(pos, dict) and "X" in pos and "Y" in pos:
        return {
            "tablet": tname,
            "x": float(pos["X"]),
            "y": float(pos["Y"]),
            "pressure": float(rep.get("Pressure") or 0.0),
            "buttons": list(rep.get("PenButtons") or []),
            "outOfRange": "Position" not in rep,
        }

    txt = str(item.get("DecodedTabletData") or item.get("Formatted") or "")
    if txt:
        pm = re.search(r"Position:\s*\[?\s*(-?\d+(?:\.\d+)?)\s*[,;]\s*(-?\d+(?:\.\d+)?)", txt)
        if pm:
            pr_m = re.search(r"Pressure:\s*(\d+(?:\.\d+)?)", txt)
            return {
                "tablet": tname,
                "x": float(pm.group(1)),
                "y": float(pm.group(2)),
                "pressure": float(pr_m.group(1)) if pr_m else 0.0,
                "buttons": [],
                "outOfRange": False,
            }
    return None


def otd_watch() -> int:
    sock_path = _find_otd_socket()
    if not sock_path:
        print(json.dumps({"active": False, "error": "OTD daemon not running"}), flush=True)
        return 1

    stop_flag = False

    def _on_sig(_signum: int, _frame: Any) -> None:
        nonlocal stop_flag
        stop_flag = True

    signal.signal(signal.SIGTERM, _on_sig)
    signal.signal(signal.SIGINT, _on_sig)

    client = OtdRpcClient(sock_path, timeout=2.0)
    tablet_bounds: dict[str, tuple[float, float, float]] = {}
    default_bounds = (1.0, 1.0, 8191.0)
    try:
        raw_tablets = client.call("GetTablets", [])
        for t in _format_tablets(raw_tablets):
            b = (max(1.0, t["maxX"]), max(1.0, t["maxY"]), max(1.0, t["maxPressure"]))
            tablet_bounds[t["name"]] = b
            if default_bounds == (1.0, 1.0, 8191.0):
                default_bounds = b
        client.call("SetTabletDebug", [True])
        client.sock.settimeout(0.1)

        last_emit = 0.0
        last_report = 0.0
        was_active = False
        report_times: deque[float] = deque(maxlen=256)
        try:
            stdin_fd = sys.stdin.fileno()
            stdin_is_pipe = stat.S_ISFIFO(os.fstat(stdin_fd).st_mode)
        except Exception:
            stdin_fd = -1
            stdin_is_pipe = False

        while not stop_flag:
            while not stop_flag and b"\r\n\r\n" in client._buf:
                try:
                    msg = client.recv_frame()
                except socket.timeout:
                    break
                except Exception:
                    msg = None
                if msg is None:
                    stop_flag = True
                    break
                if msg.get("method") == "DeviceReport":
                    parsed = _parse_debug_report_payload(msg)
                    now = time.monotonic()
                    if parsed:
                        last_report = now
                        report_times.append(now)
                        while report_times and (now - report_times[0]) > 0.5:
                            report_times.popleft()
                        if (now - last_emit) >= 0.016:
                            max_x, max_y, max_p = tablet_bounds.get(parsed["tablet"], default_bounds)
                            rate_hz = 0
                            latency_ms = 0.0
                            if len(report_times) >= 4:
                                span = report_times[-1] - report_times[0]
                                if span > 0.05:
                                    rate_hz = int(round((len(report_times) - 1) / span))
                                    latency_ms = round(1000.0 / max(1, rate_hz), 2)
                            out_ev = {
                                "active": True,
                                "tablet": parsed["tablet"],
                                "normX": round(_clamp(parsed["x"] / max_x, 0.0, 1.0), 4),
                                "normY": round(_clamp(parsed["y"] / max_y, 0.0, 1.0), 4),
                                "pressure": round(_clamp(parsed["pressure"] / max_p, 0.0, 1.0), 4),
                                "buttons": parsed["buttons"],
                                "rateHz": rate_hz,
                                "latencyMs": latency_ms,
                            }
                            print(json.dumps(out_ev), flush=True)
                            last_emit = now
                            was_active = True
                    elif was_active and (now - last_emit) >= 0.016:
                        report_times.clear()
                        print(json.dumps({"active": False}), flush=True)
                        last_emit = now
                        was_active = False

            if stop_flag:
                break

            watch_fds: list[Any] = [client.sock]
            if stdin_is_pipe and stdin_fd >= 0:
                watch_fds.append(sys.stdin)
            try:
                rlist, _, _ = select.select(watch_fds, [], [], 0.15)
            except (InterruptedError, ValueError, OSError):
                break

            if stdin_is_pipe and sys.stdin in rlist:
                chunk = os.read(stdin_fd, 64)
                if not chunk:
                    break

            if client.sock in rlist:
                try:
                    chunk = client.sock.recv(8192)
                except socket.timeout:
                    chunk = b""
                except OSError:
                    break
                if not chunk:
                    break
                client._buf += chunk
            else:
                if was_active and (time.monotonic() - last_report) >= 0.4:
                    report_times.clear()
                    print(json.dumps({"active": False}), flush=True)
                    was_active = False
    finally:
        try:
            client.sock.settimeout(1.0)
            client.call("SetTabletDebug", [False])
        except Exception:
            pass
        client.close()
    return 0


def _ver_tuple(ver: str | None) -> tuple[int, ...]:
    if not ver:
        return ()
    parts = re.findall(r"\d+", str(ver))
    return tuple(int(x) for x in parts[:4])


def _is_driver_compatible(installed_ver: str, sup_ver: str | None, max_ver: str | None) -> bool:
    iv = _ver_tuple(installed_ver) or (0, 6, 7, 0)
    sv = _ver_tuple(sup_ver)
    mv = _ver_tuple(max_ver)
    if not sv:
        return False
    # Enforce matching 0.6.x API family when running 0.6+
    if iv >= (0, 6, 0, 0) and sv < (0, 6, 0, 0):
        return False
    if iv[:2] != sv[:2] and iv[0] != sv[0]:
        return False
    if sv > iv:
        return False
    if mv and iv > mv:
        return False
    return True


def otd_repo_list(force_refresh: bool = False) -> dict[str, Any]:
    cache_dir = _cache_home() / "paithosh"
    cache_dir.mkdir(parents=True, exist_ok=True)
    tar_path = cache_dir / "otd-plugin-repo.tar.gz"

    if force_refresh or not tar_path.is_file() or (time.time() - tar_path.stat().st_mtime) > OTD_REPO_CACHE_TTL_SEC:
        req = urllib.request.Request(OTD_REPO_TAR_URL, headers={"User-Agent": "paithosh-input"})
        with urllib.request.urlopen(req, timeout=15) as resp:
            tmp = tar_path.with_suffix(".tmp")
            tmp.write_bytes(resp.read())
            os.replace(tmp, tar_path)

    installed_ver = _detect_otd_version() or "0.6.7"
    installed_plugins, _ = _scan_installed_plugins(_otd_config_dir() / "Plugins")
    inst_by_name = {p["name"].lower(): p for p in installed_plugins}

    best: dict[str, dict[str, Any]] = {}
    with tarfile.open(tar_path, mode="r:gz") as tf:
        for member in tf.getmembers():
            if not member.isfile() or "/Repository/" not in member.name or not member.name.endswith(".json"):
                continue
            fobj = tf.extractfile(member)
            if not fobj:
                continue
            try:
                meta = json.loads(fobj.read().decode("utf-8"))
            except Exception:
                continue
            if not isinstance(meta, dict) or not meta.get("Name"):
                continue
            if not _is_driver_compatible(installed_ver, meta.get("SupportedDriverVersion"), meta.get("MaxSupportedDriverVersion")):
                continue
            key = str(meta["Name"]).strip().lower()
            prev = best.get(key)
            if prev is None:
                best[key] = meta
            else:
                cur_rank = (_ver_tuple(meta.get("SupportedDriverVersion")), _ver_tuple(meta.get("PluginVersion")))
                prev_rank = (_ver_tuple(prev.get("SupportedDriverVersion")), _ver_tuple(prev.get("PluginVersion")))
                if cur_rank > prev_rank:
                    best[key] = meta

    plugins: list[dict[str, Any]] = []
    for key in sorted(best.keys()):
        meta = best[key]
        inst = inst_by_name.get(key)
        plugins.append({
            "name": meta["Name"],
            "owner": meta.get("Owner") or "",
            "description": meta.get("Description") or "",
            "version": meta.get("PluginVersion") or "",
            "supportedDriver": meta.get("SupportedDriverVersion") or "",
            "repositoryUrl": meta.get("RepositoryUrl") or "",
            "downloadUrl": meta.get("DownloadUrl") or "",
            "sha256": meta.get("SHA256") or "",
            "installed": inst is not None,
            "installedFolder": inst["folder"] if inst else "",
            "installedVersion": inst["version"] if inst else "",
            "raw": meta,
        })
    return {"ok": True, "driverVersion": installed_ver, "plugins": plugins}


def otd_plugin_install(target: str) -> dict[str, Any]:
    sock_path = _find_otd_socket()
    if not sock_path:
        raise RuntimeError("OpenTabletDriver daemon not running")

    p = Path(target).expanduser()
    if p.is_file():
        if not zipfile.is_zipfile(p):
            raise ValueError("Selected plugin file is not a valid .zip archive")
        with OtdRpcClient(sock_path, timeout=10.0) as client:
            ok = client.call("InstallPlugin", [str(p.resolve())])
            client.call("LoadPlugins", [])
        return {"ok": bool(ok) if ok is not None else True, "installed": p.name}

    repo = otd_repo_list(force_refresh=False)
    needle = target.strip().lower()
    match = next((pl for pl in repo["plugins"] if pl["name"].lower() == needle), None)
    if not match:
        raise ValueError(f"Plugin '{target}' not found in compatible repository")

    dl_url = match["downloadUrl"]
    if not dl_url:
        raise RuntimeError(f"No download URL for plugin '{match['name']}'")

    with tempfile.TemporaryDirectory(prefix="paithosh-otd-plugin-") as td:
        zip_path = Path(td) / f"{re.sub(r'[^a-zA-Z0-9._-]', '_', match['name'])}.zip"
        req = urllib.request.Request(dl_url, headers={"User-Agent": "paithosh-input"})
        with urllib.request.urlopen(req, timeout=25) as resp:
            data = resp.read()
        expected_sha = (match.get("sha256") or "").strip().lower()
        if expected_sha:
            actual_sha = hashlib.sha256(data).hexdigest().lower()
            if actual_sha != expected_sha:
                raise RuntimeError(f"SHA256 mismatch for {match['name']}")
        zip_path.write_bytes(data)
        with OtdRpcClient(sock_path, timeout=10.0) as client:
            ok = client.call("InstallPlugin", [str(zip_path)])
            client.call("LoadPlugins", [])
    return {"ok": bool(ok) if ok is not None else True, "installed": match["name"]}


def otd_plugin_uninstall(folder: str) -> dict[str, Any]:
    sock_path = _find_otd_socket()
    if not sock_path:
        raise RuntimeError("OpenTabletDriver daemon not running")
    clean_folder = Path(folder).name
    if not clean_folder:
        raise ValueError("Invalid plugin folder")
    with OtdRpcClient(sock_path, timeout=6.0) as client:
        ok = client.call("UninstallPlugin", [clean_folder])
        client.call("LoadPlugins", [])
    return {"ok": bool(ok) if ok is not None else True, "uninstalled": clean_folder}


def _safe_profile_name(name: str) -> str:
    clean = re.sub(r"[^a-zA-Z0-9._ -]", "_", (name or "").strip()).strip(" .")
    return clean or "default"


def _profile_from_otd_settings(name: str, settings: dict[str, Any], tablet_name: str = "") -> dict[str, Any]:
    profiles = settings.get("Profiles") or []
    prof = None
    if tablet_name:
        prof = next((p for p in profiles if isinstance(p, dict) and p.get("Tablet") == tablet_name), None)
    if prof is None and profiles:
        prof = profiles[0] if isinstance(profiles[0], dict) else {}
    prof = copy.deepcopy(prof or {})

    installed_plugins, schemas = _scan_installed_plugins(_otd_config_dir() / "Plugins", settings)
    folder_to_plugin = {p["folder"]: p for p in installed_plugins}
    req_plugins: list[dict[str, str]] = []
    seen_req: set[str] = set()
    for flt in prof.get("Filters", []) or []:
        if not isinstance(flt, dict):
            continue
        fpath = str(flt.get("Path") or "")
        sch = schemas.get(fpath)
        if sch and sch.get("folder") and sch["folder"] not in seen_req:
            folder = sch["folder"]
            seen_req.add(folder)
            pinfo = folder_to_plugin.get(folder, {})
            req_plugins.append({
                "folder": folder,
                "name": pinfo.get("name") or folder,
                "version": pinfo.get("version") or "",
            })

    return {
        "schema": "paithosh-tablet-v1",
        "name": _safe_profile_name(name),
        "updatedAt": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "sourceTablet": str(prof.get("Tablet") or ""),
        "outputMode": prof.get("OutputMode") or {"Path": "OpenTabletDriver.Desktop.Output.AbsoluteMode", "Settings": [], "Enable": True},
        "absoluteModeSettings": prof.get("AbsoluteModeSettings") or {},
        "relativeModeSettings": prof.get("RelativeModeSettings") or {},
        "lockUsableAreaDisplay": bool(settings.get("LockUsableAreaDisplay", True)),
        "lockUsableAreaTablet": bool(settings.get("LockUsableAreaTablet", True)),
        "filters": prof.get("Filters") or [],
        "tools": settings.get("Tools") or [],
        "requiredPlugins": req_plugins,
        "bindings": prof.get("Bindings") or {},
    }


def tablet_profile_list() -> dict[str, Any]:
    pdir = _paithosh_profiles_dir()
    items: list[dict[str, Any]] = []
    if pdir.is_dir():
        files = sorted(pdir.glob("*.json"), key=lambda p: p.stat().st_mtime, reverse=True)
        for fp in files:
            try:
                d = json.loads(fp.read_text(encoding="utf-8"))
                items.append({
                    "name": fp.stem,
                    "path": str(fp),
                    "sourceTablet": str(d.get("sourceTablet") or ""),
                    "updatedAt": str(d.get("updatedAt") or ""),
                    "filterCount": len(d.get("filters") or []),
                })
            except Exception:
                continue
    return {"ok": True, "profiles": items}


def tablet_profile_save(name: str, json_path: Path, tablet_name: str = "") -> dict[str, Any]:
    raw = json.loads(json_path.read_text(encoding="utf-8"))
    if raw.get("schema") == "paithosh-tablet-v1":
        prof = dict(raw)
        prof["name"] = _safe_profile_name(name)
        prof["updatedAt"] = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    elif "Profiles" in raw:
        prof = _profile_from_otd_settings(name, raw, tablet_name)
    else:
        prof = _profile_from_otd_settings(name, {"Profiles": [raw]}, tablet_name)
    pdir = _paithosh_profiles_dir()
    pdir.mkdir(parents=True, exist_ok=True)
    out_file = pdir / f"{_safe_profile_name(name)}.json"
    tmp = Path(f"{out_file}.tmp.{os.getpid()}")
    tmp.write_text(json.dumps(prof, indent=2), encoding="utf-8")
    os.replace(tmp, out_file)
    return {"ok": True, "profile": prof, "path": str(out_file)}


def tablet_profile_delete(name: str) -> dict[str, Any]:
    fp = _paithosh_profiles_dir() / f"{_safe_profile_name(name)}.json"
    if fp.is_file():
        fp.unlink()
    return {"ok": True}


def tablet_profile_export(name_or_path: str, dest_path: Path) -> dict[str, Any]:
    cand = Path(name_or_path).expanduser()
    if cand.is_file():
        raw = json.loads(cand.read_text(encoding="utf-8"))
        prof = raw if raw.get("schema") == "paithosh-tablet-v1" else _profile_from_otd_settings(cand.stem, raw)
    else:
        fp = _paithosh_profiles_dir() / f"{_safe_profile_name(name_or_path)}.json"
        if not fp.is_file():
            raise FileNotFoundError(f"Profile '{name_or_path}' not found")
        prof = json.loads(fp.read_text(encoding="utf-8"))
    dest_path.parent.mkdir(parents=True, exist_ok=True)
    dest_path.write_text(json.dumps(prof, indent=2), encoding="utf-8")
    return {"ok": True, "path": str(dest_path)}


def tablet_profile_import(
    src_raw: str,
    active_settings: dict[str, Any] | None = None,
    tablet_info: dict[str, Any] | None = None,
    monitor_w: float = 0.0,
    monitor_h: float = 0.0,
) -> dict[str, Any]:
    raw_obj = json.loads(src_raw)
    if isinstance(raw_obj, dict) and raw_obj.get("schema") == "paithosh-tablet-v1":
        prof = raw_obj
    elif isinstance(raw_obj, dict) and "Profiles" in raw_obj:
        prof = _profile_from_otd_settings("imported", raw_obj)
    elif isinstance(raw_obj, dict) and ("AbsoluteModeSettings" in raw_obj or "OutputMode" in raw_obj or "Bindings" in raw_obj):
        prof = _profile_from_otd_settings("imported", {"Profiles": [raw_obj]})
    else:
        raise ValueError("Unrecognized tablet config format (expected Paithosh profile or OpenTabletDriver settings)")

    base = copy.deepcopy(active_settings) if isinstance(active_settings, dict) and active_settings.get("Profiles") else None
    if base is None:
        st = otd_status()
        base = copy.deepcopy(st.get("settings") or {"Revision": "0.6.7", "Profiles": [], "LockUsableAreaDisplay": True, "LockUsableAreaTablet": True, "Tools": []})
        if not tablet_info and st.get("tablets"):
            tablet_info = st["tablets"][0]

    target_name = str((tablet_info or {}).get("name") or prof.get("sourceTablet") or "Tablet")
    width_mm = float((tablet_info or {}).get("widthMm") or 0.0)
    height_mm = float((tablet_info or {}).get("heightMm") or 0.0)

    profiles = base.setdefault("Profiles", [])
    idx = next((i for i, p in enumerate(profiles) if isinstance(p, dict) and p.get("Tablet") == target_name), None)
    if idx is None:
        if profiles:
            idx = 0
            target_name = str(profiles[0].get("Tablet") or target_name)
        else:
            profiles.append({"Tablet": target_name})
            idx = 0

    target_prof = copy.deepcopy(profiles[idx])
    target_prof["Tablet"] = target_name
    target_prof["OutputMode"] = copy.deepcopy(prof.get("outputMode") or target_prof.get("OutputMode") or {"Path": "OpenTabletDriver.Desktop.Output.AbsoluteMode", "Settings": [], "Enable": True})
    if prof.get("relativeModeSettings"):
        target_prof["RelativeModeSettings"] = copy.deepcopy(prof["relativeModeSettings"])
    if prof.get("bindings"):
        target_prof["Bindings"] = copy.deepcopy(prof["bindings"])
    target_prof["Filters"] = copy.deepcopy(prof.get("filters") or [])

    abs_cfg = copy.deepcopy(prof.get("absoluteModeSettings") or target_prof.get("AbsoluteModeSettings") or {})
    tab_area = dict(abs_cfg.get("Tablet") or {"Width": width_mm or 80.0, "Height": height_mm or 45.0, "X": (width_mm or 80.0) / 2.0, "Y": (height_mm or 45.0) / 2.0, "Rotation": 0.0})
    disp_area = dict(abs_cfg.get("Display") or {"Width": monitor_w or 1920.0, "Height": monitor_h or 1080.0, "X": (monitor_w or 1920.0) / 2.0, "Y": (monitor_h or 1080.0) / 2.0, "Rotation": 0.0})

    if monitor_w > 0 and monitor_h > 0:
        if abs(float(disp_area.get("Width") or 0) - monitor_w) > 1.0 or abs(float(disp_area.get("Height") or 0) - monitor_h) > 1.0:
            disp_area["Width"] = float(monitor_w)
            disp_area["Height"] = float(monitor_h)
            disp_area["X"] = float(monitor_w) / 2.0
            disp_area["Y"] = float(monitor_h) / 2.0

    lock_usable = bool(prof.get("lockUsableAreaTablet", base.get("LockUsableAreaTablet", True)))
    lock_aspect = bool(abs_cfg.get("LockAspectRatio", True))
    clamped = False

    if lock_usable and width_mm > 0 and height_mm > 0:
        w = max(1.0, float(tab_area.get("Width") or width_mm))
        h = max(1.0, float(tab_area.get("Height") or height_mm))
        if w > width_mm or h > height_mm:
            clamped = True
            if lock_aspect:
                scale = min(width_mm / w, height_mm / h)
                w = round(w * scale, 4)
                h = round(h * scale, 4)
            else:
                w = min(w, width_mm)
                h = min(h, height_mm)
        x = float(tab_area.get("X") if tab_area.get("X") is not None else w / 2.0)
        y = float(tab_area.get("Y") if tab_area.get("Y") is not None else h / 2.0)
        cx = _clamp(x, w / 2.0, width_mm - w / 2.0)
        cy = _clamp(y, h / 2.0, height_mm - h / 2.0)
        if abs(cx - x) > 1e-4 or abs(cy - y) > 1e-4:
            clamped = True
        tab_area["Width"] = w
        tab_area["Height"] = h
        tab_area["X"] = round(cx, 6)
        tab_area["Y"] = round(cy, 6)

    abs_cfg["Tablet"] = tab_area
    abs_cfg["Display"] = disp_area
    target_prof["AbsoluteModeSettings"] = abs_cfg
    profiles[idx] = target_prof

    if "lockUsableAreaDisplay" in prof:
        base["LockUsableAreaDisplay"] = bool(prof["lockUsableAreaDisplay"])
    if "lockUsableAreaTablet" in prof:
        base["LockUsableAreaTablet"] = bool(prof["lockUsableAreaTablet"])
    if isinstance(prof.get("tools"), list):
        base["Tools"] = copy.deepcopy(prof["tools"])

    # Detect any referenced plugin/filter not currently installed
    installed_plugins, schemas = _scan_installed_plugins(_otd_config_dir() / "Plugins", None)
    inst_folders = {p["folder"].lower(): p for p in installed_plugins}
    inst_names = {p["name"].lower(): p for p in installed_plugins}
    missing: list[dict[str, Any]] = []
    missing_seen: set[str] = set()

    for req_p in prof.get("requiredPlugins") or []:
        if not isinstance(req_p, dict):
            continue
        rname = str(req_p.get("name") or req_p.get("folder") or "")
        rfolder = str(req_p.get("folder") or "")
        if rname.lower() not in inst_names and rfolder.lower() not in inst_folders and rname:
            if rname.lower() not in missing_seen:
                missing_seen.add(rname.lower())
                missing.append({"name": rname, "folder": rfolder, "path": ""})

    for flt in target_prof.get("Filters", []) or []:
        if not isinstance(flt, dict):
            continue
        fpath = str(flt.get("Path") or "")
        if fpath and not fpath.startswith("OpenTabletDriver.Desktop.") and fpath not in schemas:
            # Built-in vs third-party plugin check: if no DLL schema matched, report missing
            guess_name = fpath.split(".")[0]
            if guess_name.lower() not in missing_seen and fpath.lower() not in missing_seen:
                missing_seen.add(fpath.lower())
                missing.append({"name": guess_name, "folder": "", "path": fpath})

    return {
        "ok": True,
        "profile": prof,
        "adaptedSettings": base,
        "missingPlugins": missing,
        "clamped": clamped,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Paithosh input helper")
    sub = parser.add_subparsers(dest="cmd", required=True)

    sub.add_parser("xkb-layouts")

    p_km = sub.add_parser("xkb-keymap")
    p_km.add_argument("layout")
    p_km.add_argument("variant", nargs="?", default="")

    p_rh = sub.add_parser("read-hypr-input")
    p_rh.add_argument("--config", default="")
    p_rh.add_argument("--wm", default="hyprland")

    p_wh = sub.add_parser("write-hypr-input")
    p_wh.add_argument("payload")
    p_wh.add_argument("--config", default="")
    p_wh.add_argument("--wm", default="hyprland")

    sub.add_parser("otd-status")
    sub.add_parser("otd-detect")
    sub.add_parser("otd-save")
    sub.add_parser("otd-watch")

    p_oa = sub.add_parser("otd-apply")
    p_oa.add_argument("settings_path")
    p_oa.add_argument("--persist", action="store_true")

    p_rl = sub.add_parser("otd-repo-list")
    p_rl.add_argument("--refresh", action="store_true")

    p_pi = sub.add_parser("otd-plugin-install")
    p_pi.add_argument("target")

    p_pu = sub.add_parser("otd-plugin-uninstall")
    p_pu.add_argument("folder")

    sub.add_parser("tablet-profile-list")

    p_ps = sub.add_parser("tablet-profile-save")
    p_ps.add_argument("name")
    p_ps.add_argument("json_path")
    p_ps.add_argument("--tablet", default="")

    p_pd = sub.add_parser("tablet-profile-delete")
    p_pd.add_argument("name")

    p_pe = sub.add_parser("tablet-profile-export")
    p_pe.add_argument("name_or_path")
    p_pe.add_argument("dest_path")

    p_pim = sub.add_parser("tablet-profile-import")
    p_pim.add_argument("src_path")
    p_pim.add_argument("--active-settings", default="")
    p_pim.add_argument("--tablet-json", default="")
    p_pim.add_argument("--monitor-w", type=float, default=0.0)
    p_pim.add_argument("--monitor-h", type=float, default=0.0)

    p_oac = sub.add_parser("otd-addon-check")
    p_oac.add_argument("--remote", action="store_true")

    args = parser.parse_args()
    try:
        if args.cmd in ("read-hypr-input", "write-hypr-input"):
            wm = (getattr(args, "wm", "hyprland") or "hyprland").strip().lower()
            if wm in ("labwc", "mangowm"):
                adapter_name = "labwc_adapter.py" if wm == "labwc" else "mango_adapter.py"
                adapter_path = Path(__file__).resolve().parent / "wm" / adapter_name
                sub_cmd = "read-input" if args.cmd == "read-hypr-input" else "write-input"
                cmd_args = [sys.executable, str(adapter_path), sub_cmd]
                if args.cmd == "write-hypr-input":
                    cmd_args.append(args.payload)
                proc = subprocess.run(cmd_args, check=False)
                return proc.returncode
        if args.cmd == "xkb-layouts":
            out = get_xkb_layouts()
        elif args.cmd == "xkb-keymap":
            out = get_xkb_keymap(args.layout, args.variant)
        elif args.cmd == "read-hypr-input":
            out = read_hypr_input(Path(args.config) if args.config else None)
        elif args.cmd == "write-hypr-input":
            data = json.loads(args.payload)
            out = write_hypr_input(data, Path(args.config) if args.config else None)
        elif args.cmd == "otd-status":
            out = otd_status()
        elif args.cmd == "otd-detect":
            out = otd_detect()
        elif args.cmd == "otd-save":
            out = otd_save()
        elif args.cmd == "otd-watch":
            return otd_watch()
        elif args.cmd == "otd-apply":
            out = otd_apply(Path(args.settings_path), persist=args.persist)
        elif args.cmd == "otd-repo-list":
            out = otd_repo_list(force_refresh=args.refresh)
        elif args.cmd == "otd-plugin-install":
            out = otd_plugin_install(args.target)
        elif args.cmd == "otd-plugin-uninstall":
            out = otd_plugin_uninstall(args.folder)
        elif args.cmd == "tablet-profile-list":
            out = tablet_profile_list()
        elif args.cmd == "tablet-profile-save":
            out = tablet_profile_save(args.name, Path(args.json_path), args.tablet)
        elif args.cmd == "tablet-profile-delete":
            out = tablet_profile_delete(args.name)
        elif args.cmd == "tablet-profile-export":
            out = tablet_profile_export(args.name_or_path, Path(args.dest_path))
        elif args.cmd == "tablet-profile-import":
            src_raw = sys.stdin.read() if args.src_path == "-" else Path(args.src_path).read_text(encoding="utf-8")
            act = json.loads(Path(args.active_settings).read_text(encoding="utf-8")) if args.active_settings else None
            tinfo = json.loads(args.tablet_json) if args.tablet_json else None
            out = tablet_profile_import(src_raw, act, tinfo, args.monitor_w, args.monitor_h)
        elif args.cmd == "otd-addon-check":
            import urllib.request
            installed = shutil.which("otd-daemon") is not None
            cur_ver = ""
            if installed:
                for cmd in (
                    ["rpm", "-q", "--qf", "%{VERSION}", "opentabletdriver"],
                    ["pacman", "-Q", "opentabletdriver"],
                    ["dpkg-query", "-W", "-f=${Version}", "opentabletdriver"],
                ):
                    if shutil.which(cmd[0]):
                        r = subprocess.run(cmd, capture_output=True, text=True)
                        if r.returncode == 0 and r.stdout.strip():
                            s = r.stdout.strip()
                            cur_ver = s.split()[1].split("-")[0] if cmd[0] == "pacman" and len(s.split()) >= 2 else s.split("-")[0]
                            break
            fam, mgr = "", ""
            if os.path.isfile("/etc/os-release"):
                txt = open("/etc/os-release", encoding="utf-8", errors="ignore").read().lower()
                if any(k in txt for k in ("arch", "cachyos", "endeavouros", "manjaro")):
                    fam = "arch"
                    mgr = "paru" if shutil.which("paru") else ("yay" if shutil.which("yay") else "pacman")
                elif "fedora" in txt:
                    fam = "fedora"
                elif any(k in txt for k in ("debian", "ubuntu", "mint", "pop")):
                    fam = "debian"
            note = "An AUR helper is required on Arch Linux to install or update OpenTabletDriver." if fam == "arch" and mgr == "pacman" else ""
            latest, err = "", ""
            if args.remote or installed:
                try:
                    if fam == "arch":
                        req = urllib.request.Request("https://aur.archlinux.org/rpc/v5/info?arg[]=opentabletdriver", headers={"User-Agent": "paithosh-updater"})
                        with urllib.request.urlopen(req, timeout=8) as resp:
                            results = json.loads(resp.read().decode("utf-8")).get("results") or []
                            if results:
                                latest = str(results[0].get("Version") or "").split("-")[0]
                    else:
                        req = urllib.request.Request("https://api.github.com/repos/OpenTabletDriver/OpenTabletDriver/releases/latest", headers={"Accept": "application/vnd.github+json", "User-Agent": "paithosh-updater"})
                        with urllib.request.urlopen(req, timeout=8) as resp:
                            latest = str(json.loads(resp.read().decode("utf-8")).get("tag_name") or "").lstrip("vV")
                except Exception as exc:
                    err = str(exc)
            vtuple = lambda v: tuple(int(x) for x in re.findall(r"\d+", str(v))[:4])
            upd = bool(installed and cur_ver and latest and vtuple(latest) > vtuple(cur_ver))
            out = {"installed": installed, "currentVersion": cur_ver, "latestVersion": latest, "updateAvailable": upd, "note": note, "error": err}
        else:
            return 2
        print(json.dumps(out, ensure_ascii=False))
        return 0
    except Exception as exc:
        print(json.dumps({"ok": False, "error": str(exc)}), file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
