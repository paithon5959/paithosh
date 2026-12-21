#!/usr/bin/env python3
"""Read and update Hyprland Lua config files (monitors.lua, animations.lua, appearance.lua, rules.lua, colors.lua)."""

import fcntl
import json
import os
import re
import sys

SPAWN_MODE_START = "-- paithosh:spawn-mode:start"
SPAWN_MODE_END = "-- paithosh:spawn-mode:end"


def _spawn_mode_block(mode):
    if mode == "floating":
        return (
            f"{SPAWN_MODE_START}\n"
            "-- Mode: floating (new windows spawn floating & centered; existing windows stay unchanged)\n"
            "hl.window_rule({\n"
            '    name   = "paithosh-spawn-floating",\n'
            '    match  = { class = ".*" },\n'
            "    float  = true,\n"
            "    center = true,\n"
            "})\n"
            f"{SPAWN_MODE_END}"
        )
    return (
        f"{SPAWN_MODE_START}\n"
        "-- Mode: tiling (new windows tile automatically with dwindle)\n"
        f"{SPAWN_MODE_END}"
    )


def _read_spawn_mode(rules_path):
    if not os.path.exists(rules_path):
        return "tiling"
    txt = open(rules_path, encoding="utf-8").read()
    m = re.search(
        re.escape(SPAWN_MODE_START) + r"(.*?)" + re.escape(SPAWN_MODE_END),
        txt,
        flags=re.DOTALL,
    )
    body = m.group(1) if m else txt
    if re.search(r'^\s*name\s*=\s*"paithosh-spawn-floating"', body, flags=re.MULTILINE):
        return "floating"
    return "tiling"


def cmd_apply_display(args):
    out, mode, pos, scale, tr = args[:5]
    cfg_path = os.path.expanduser("~/.config/hypr/config/monitors.lua")
    if not os.path.exists(cfg_path):
        return 0
    with open(cfg_path, "r", encoding="utf-8") as f:
        text = f.read()
    pattern = re.compile(r'(hl\.monitor\(\{[^}]*?output\s*=\s*"' + re.escape(out) + r'"[^}]*?\}\))', re.DOTALL)
    new_block = (
        "hl.monitor({\n"
        f'    output    = "{out}",\n'
        f'    mode      = "{mode}",\n'
        f'    position  = "{pos}",\n'
        f"    scale     = {scale},\n"
        f"    transform = {tr},\n"
        "})"
    )
    if pattern.search(text):
        text = pattern.sub(new_block, text, count=1)
    else:
        text = text.rstrip() + "\n\n" + new_block + "\n"
    with open(cfg_path, "w", encoding="utf-8") as f:
        f.write(text)
    return 0


def cmd_read_visual():
    res = {}
    anim_path = os.path.expanduser("~/.config/hypr/config/animations.lua")
    if os.path.exists(anim_path):
        txt = open(anim_path, encoding="utf-8").read()
        m = re.search(r"animations\s*=\s*\{[^}]*?enabled\s*=\s*(true|false)", txt, re.DOTALL)
        if m:
            res["animationsEnabled"] = (m.group(1) == "true")
        ms = re.search(r'hl\.curve\("paithoshSpring"[^)]*?stiffness\s*=\s*(\d+)[^)]*?damping\s*=\s*(\d+)', txt, re.DOTALL)
        if ms:
            res["springStiffness"] = int(ms.group(1))
            res["springDamping"] = int(ms.group(2))

    app_path = os.path.expanduser("~/.config/hypr/config/appearance.lua")
    if os.path.exists(app_path):
        txt = open(app_path, encoding="utf-8").read()
        for key, pat, cast in [
            ("gapsIn", r"gaps_in\s*=\s*(\d+)", int),
            ("gapsOut", r"gaps_out\s*=\s*(\d+)", int),
            ("borderSize", r"border_size\s*=\s*(\d+)", int),
            ("cornerRounding", r"rounding\s*=\s*(\d+)", int),
            ("inactiveOpacity", r"inactive_opacity\s*=\s*([0-9.]+)", float),
        ]:
            m = re.search(pat, txt)
            if m:
                res[key] = cast(m.group(1))
        msh = re.search(r"shadow\s*=\s*\{[^}]*?enabled\s*=\s*(true|false)", txt, re.DOTALL)
        if msh:
            res["shadowEnabled"] = (msh.group(1) == "true")
        mb = re.search(r"blur\s*=\s*\{([^}]*)\}", txt, re.DOTALL)
        if mb:
            blk = mb.group(1)
            for key, pat, cast in [
                ("blurEnabled", r"enabled\s*=\s*(true|false)", lambda v: v == "true"),
                ("blurSize", r"size\s*=\s*(\d+)", int),
                ("blurPasses", r"passes\s*=\s*(\d+)", int),
                ("blurVibrancy", r"vibrancy\s*=\s*([0-9.]+)", float),
            ]:
                m = re.search(pat, blk)
                if m:
                    res[key] = cast(m.group(1))
    res["layoutName"] = _read_spawn_mode(os.path.expanduser("~/.config/hypr/config/rules.lua"))
    print(json.dumps(res))
    return 0


def cmd_write_visual(payload_json):
    cfg = json.loads(payload_json)
    lock_dir = os.environ.get("XDG_RUNTIME_DIR") or "/tmp"
    lock_path = os.path.join(lock_dir, f"paithosh-hypr-cfg-{os.getuid()}.lock")
    with open(lock_path, "w") as lf:
        fcntl.flock(lf, fcntl.LOCK_EX)
        staged = []

        def stage_update(path, updater):
            if not os.path.exists(path):
                return
            with open(path, "r", encoding="utf-8") as f:
                txt = f.read()
            if not txt.strip():
                return
            new_txt = updater(txt)
            if not new_txt or not new_txt.strip() or new_txt == txt:
                return
            tmp = f"{path}.tmp.{os.getpid()}"
            with open(tmp, "w", encoding="utf-8") as f:
                f.write(new_txt)
                f.flush()
                os.fsync(f.fileno())
            staged.append((tmp, path))

        if cfg.get("animations"):
            def update_animations(txt):
                an_en = "true" if cfg["animationsEnabled"] else "false"
                txt = re.sub(r"(animations\s*=\s*\{[^}]*?enabled\s*=\s*)(true|false)", r"\g<1>" + an_en, txt, count=1, flags=re.DOTALL)
                new_line = f'hl.curve("paithoshSpring", {{ type = "spring", mass = 1, stiffness = {cfg["springStiffness"]}, damping = {cfg["springDamping"]} }})'
                return re.sub(r'hl\.curve\("paithoshSpring",\s*\{[^}]*\}\)', new_line, txt, count=1)

            stage_update(os.path.expanduser("~/.config/hypr/config/animations.lua"), update_animations)

        if cfg.get("colors") and cfg.get("themeColors"):
            tc = cfg["themeColors"]

            def update_colors(txt):
                for key in ("pill_bg", "surface_bg", "surface_raised", "text", "text_sub", "text_muted", "border_active_a", "border_active_b", "border_inactive"):
                    val = tc.get(key)
                    if val:
                        txt = re.sub(rf'(\b{key}\s*=\s*)"[^"]*"', lambda m, v=val: m.group(1) + f'"{v}"', txt, count=1)
                return txt

            stage_update(os.path.expanduser("~/.config/hypr/theme/colors.lua"), update_colors)

        if cfg.get("appearance"):
            def update_appearance(txt):
                txt = re.sub(r"(gaps_in\s*=\s*)\d+", r"\g<1>" + str(cfg["gapsIn"]), txt, count=1)
                txt = re.sub(r"(gaps_out\s*=\s*)\d+", r"\g<1>" + str(cfg["gapsOut"]), txt, count=1)
                txt = re.sub(r"(border_size\s*=\s*)\d+", r"\g<1>" + str(cfg["borderSize"]), txt, count=1)
                txt = re.sub(r'(layout\s*=\s*)"[^"]+"', r'\g<1>"dwindle"', txt, count=1)
                txt = re.sub(r"(rounding\s*=\s*)\d+", r"\g<1>" + str(cfg["cornerRounding"]), txt, count=1)
                txt = re.sub(r"(inactive_opacity\s*=\s*)[0-9.]+", r"\g<1>" + f'{cfg["inactiveOpacity"]:.2f}', txt, count=1)
                sh_en = "true" if cfg["shadowEnabled"] else "false"
                txt = re.sub(r"(shadow\s*=\s*\{[^}]*?enabled\s*=\s*)(true|false)", r"\g<1>" + sh_en, txt, count=1, flags=re.DOTALL)
                bl_en = "true" if cfg["blurEnabled"] else "false"
                new_blk = (
                    "blur = {\n"
                    f"            enabled  = {bl_en},\n"
                    f"            size     = {cfg['blurSize']},\n"
                    f"            passes   = {cfg['blurPasses']},\n"
                    f"            vibrancy = {cfg['blurVibrancy']:.2f},\n"
                    "        }"
                )
                txt = re.sub(r"blur\s*=\s*\{[^}]*\}", new_blk, txt, count=1, flags=re.DOTALL)
                tc = cfg.get("themeColors")
                if tc and "activeBorderAngle" in tc:
                    txt = re.sub(r"(active_border\s*=\s*\{(?:[^{}]|\{[^{}]*\})*?\bangle\s*=\s*)\d+", r"\g<1>" + str(int(tc["activeBorderAngle"])), txt, count=1)
                return txt

            stage_update(os.path.expanduser("~/.config/hypr/config/appearance.lua"), update_appearance)

        if cfg.get("rules") or "layoutName" in cfg:
            mode = "floating" if cfg.get("layoutName") == "floating" else "tiling"
            block = _spawn_mode_block(mode)
            marker_pat = re.compile(
                re.escape(SPAWN_MODE_START) + r".*?" + re.escape(SPAWN_MODE_END),
                flags=re.DOTALL,
            )

            def update_rules(txt):
                if marker_pat.search(txt):
                    return marker_pat.sub(block, txt, count=1)
                return txt.rstrip() + "\n\n" + block + "\n"

            stage_update(os.path.expanduser("~/.config/hypr/config/rules.lua"), update_rules)

        for tmp, path in staged:
            os.replace(tmp, path)
    return 0


def main():
    if len(sys.argv) < 2:
        return 2
    sub, rest = sys.argv[1], sys.argv[2:]
    if sub == "apply-display" and len(rest) >= 5:
        return cmd_apply_display(rest)
    if sub == "read-visual":
        return cmd_read_visual()
    if sub == "write-visual" and rest:
        return cmd_write_visual(rest[0])
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
