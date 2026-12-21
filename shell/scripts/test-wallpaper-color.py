#!/usr/bin/env python3
"""Automated + visual color-matching test suite for `paithosh wallpaper-color`."""

from __future__ import annotations

import argparse
import json
import math
import os
import shutil
import subprocess
import tempfile
import time
from pathlib import Path
from typing import Any

from PIL import Image, ImageDraw, ImageFont

_SCRIPT_DIR = Path(__file__).resolve().parent
_REPO_ROOT = _SCRIPT_DIR.parents[1]


def _find_paithosh_bin() -> str:
    env_bin = os.environ.get("PAITHOSH_BIN", "").strip()
    if env_bin and os.access(env_bin, os.X_OK):
        return env_bin
    for cand in (
        _REPO_ROOT / "backend" / "target" / "release" / "paithosh",
        Path.home() / ".local" / "bin" / "paithosh",
        Path("/usr/local/bin/paithosh"),
    ):
        if cand.is_file() and os.access(cand, os.X_OK):
            return str(cand)
    found = shutil.which("paithosh")
    assert found, "paithosh binary not found"
    return found


_PAITHOSH_BIN = _find_paithosh_bin()


def _clamp(v: float, lo: float, hi: float) -> float:
    return lo if v < lo else (hi if v > hi else v)


def _srgb_to_linear(u: float) -> float:
    u = _clamp(u, 0.0, 1.0)
    return u / 12.92 if u <= 0.04045 else ((u + 0.055) / 1.055) ** 2.4


def _cbrt(x: float) -> float:
    return math.copysign(abs(x) ** (1.0 / 3.0), x)


def _rgb_to_oklab(r: float, g: float, b: float) -> tuple[float, float, float]:
    lr, lg, lb = _srgb_to_linear(r), _srgb_to_linear(g), _srgb_to_linear(b)
    l_ = _cbrt(0.4122214708 * lr + 0.5363325363 * lg + 0.0514459929 * lb)
    m_ = _cbrt(0.2119034982 * lr + 0.6806995451 * lg + 0.1073969566 * lb)
    s_ = _cbrt(0.0883024619 * lr + 0.2817188376 * lg + 0.6299787005 * lb)
    return (
        0.2104542553 * l_ + 0.7936177850 * m_ - 0.0040720468 * s_,
        1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_,
        0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_,
    )


def _oklab_to_oklch(L: float, a: float, b: float) -> tuple[float, float, float]:
    C = math.hypot(a, b)
    h = (math.degrees(math.atan2(b, a)) + 360.0) % 360.0 if C > 1e-7 else 0.0
    return (L, C, h)


def _hex_to_rgb(hx: str) -> tuple[float, float, float]:
    s = hx.strip().lstrip("#")
    return (int(s[0:2], 16) / 255.0, int(s[2:4], 16) / 255.0, int(s[4:6], 16) / 255.0)


def _oklab_of_hex(hx: str) -> tuple[float, float, float]:
    return _rgb_to_oklab(*_hex_to_rgb(hx))


def _oklch_of_hex(hx: str) -> tuple[float, float, float]:
    return _oklab_to_oklch(*_oklab_of_hex(hx))


def _oklab_dist(c1: tuple[float, float, float], c2: tuple[float, float, float]) -> float:
    return math.sqrt((c1[0] - c2[0]) ** 2 + (c1[1] - c2[1]) ** 2 + (c1[2] - c2[2]) ** 2)


def _wcag_contrast(rgb1: tuple[float, float, float], rgb2: tuple[float, float, float]) -> float:
    def _lum(c):
        return 0.2126 * _srgb_to_linear(c[0]) + 0.7152 * _srgb_to_linear(c[1]) + 0.0722 * _srgb_to_linear(c[2])
    y1, y2 = _lum(rgb1), _lum(rgb2)
    return (max(y1, y2) + 0.05) / (min(y1, y2) + 0.05)


def _hue_diff_deg(h1: float, h2: float) -> float:
    d = abs((h1 - h2) % 360.0)
    return 360.0 - d if d > 180.0 else d


def _analyze_path(path: Path, mode: str) -> dict[str, Any]:
    out = subprocess.check_output(
        [_PAITHOSH_BIN, "__internal", "wallpaper-color", str(path), "--mode", mode],
        text=True,
    )
    return json.loads(out)


def _make_gradient_img(w: int, h: int, c_tl: tuple[int, int, int], c_tr: tuple[int, int, int], c_bl: tuple[int, int, int], c_br: tuple[int, int, int]) -> Image.Image:
    img = Image.new("RGB", (w, h))
    px = img.load()
    for y in range(h):
        ty = y / max(1, h - 1)
        for x in range(w):
            tx = x / max(1, w - 1)
            r = int(round((1 - ty) * ((1 - tx) * c_tl[0] + tx * c_tr[0]) + ty * ((1 - tx) * c_bl[0] + tx * c_br[0])))
            g = int(round((1 - ty) * ((1 - tx) * c_tl[1] + tx * c_tr[1]) + ty * ((1 - tx) * c_bl[1] + tx * c_br[1])))
            b = int(round((1 - ty) * ((1 - tx) * c_tl[2] + tx * c_tr[2]) + ty * ((1 - tx) * c_bl[2] + tx * c_br[2])))
            px[x, y] = (r, g, b)
    return img


def _synthetic_wallpapers() -> list[tuple[str, Image.Image, float | None]]:
    cases: list[tuple[str, Image.Image, float | None]] = []

    oled = _make_gradient_img(192, 108, (4, 6, 14), (8, 12, 24), (2, 3, 7), (10, 14, 28))
    d = ImageDraw.Draw(oled)
    for sx, sy, col in [(30, 22, (165, 190, 245)), (96, 38, (220, 232, 255)), (150, 18, (140, 175, 240)), (62, 74, (190, 205, 235))]:
        d.ellipse((sx - 1, sy - 1, sx + 1, sy + 1), fill=col)
    cases.append(("synth:oled-dark", oled, None))

    snow = _make_gradient_img(192, 108, (226, 238, 250), (244, 248, 255), (202, 220, 238), (235, 242, 250))
    d = ImageDraw.Draw(snow)
    d.polygon([(0, 108), (58, 58), (118, 108)], fill=(182, 204, 226))
    d.polygon([(70, 108), (138, 50), (192, 108)], fill=(166, 192, 220))
    cases.append(("synth:bright-snow", snow, None))

    bw = _make_gradient_img(192, 108, (18, 18, 18), (95, 95, 95), (36, 36, 36), (225, 225, 225))
    d = ImageDraw.Draw(bw)
    d.rectangle((24, 24, 72, 82), fill=(150, 150, 150))
    d.ellipse((110, 30, 158, 78), fill=(52, 52, 52))
    cases.append(("synth:monochrome-bw", bw, None))

    sunset = _make_gradient_img(192, 108, (32, 20, 58), (82, 28, 72), (210, 82, 42), (245, 168, 56))
    d = ImageDraw.Draw(sunset)
    d.ellipse((78, 44, 114, 80), fill=(255, 205, 90))
    d.rectangle((0, 84, 192, 108), fill=(24, 14, 34))
    _, _, sunset_h = _oklab_to_oklch(*_rgb_to_oklab(230 / 255.0, 118 / 255.0, 50 / 255.0))
    cases.append(("synth:warm-sunset", sunset, sunset_h))

    nord = _make_gradient_img(192, 108, (22, 34, 48), (36, 62, 82), (48, 105, 128), (118, 186, 202))
    d = ImageDraw.Draw(nord)
    d.polygon([(0, 108), (74, 54), (150, 108)], fill=(30, 48, 66))
    _, _, nord_h = _oklab_to_oklch(*_rgb_to_oklab(76 / 255.0, 152 / 255.0, 172 / 255.0))
    cases.append(("synth:nord-ocean", nord, nord_h))

    cyber = _make_gradient_img(192, 108, (14, 10, 28), (34, 14, 54), (18, 22, 44), (16, 48, 68))
    d = ImageDraw.Draw(cyber)
    d.rectangle((22, 24, 68, 92), fill=(232, 48, 168))
    d.rectangle((112, 30, 164, 92), fill=(42, 214, 238))
    d.rectangle((74, 50, 104, 98), fill=(156, 72, 242))
    cases.append(("synth:cyberpunk-dual", cyber, None))

    pastel = _make_gradient_img(192, 108, (246, 198, 214), (218, 198, 246), (252, 232, 216), (240, 178, 202))
    d = ImageDraw.Draw(pastel)
    d.ellipse((50, 22, 142, 92), fill=(248, 174, 204))
    cases.append(("synth:pastel-anime", pastel, None))

    forest = _make_gradient_img(192, 108, (14, 34, 24), (26, 68, 42), (18, 46, 30), (88, 154, 78))
    d = ImageDraw.Draw(forest)
    d.polygon([(80, 0), (132, 0), (164, 108), (112, 108)], fill=(124, 186, 94))
    _, _, forest_h = _oklab_to_oklch(*_rgb_to_oklab(76 / 255.0, 150 / 255.0, 74 / 255.0))
    cases.append(("synth:emerald-forest", forest, forest_h))

    solid_red = Image.new("RGB", (192, 108), (0xB8, 0x32, 0x32))
    _, _, red_h = _oklab_to_oklch(*_rgb_to_oklab(0xB8 / 255.0, 0x32 / 255.0, 0x32 / 255.0))
    cases.append(("synth:solid-single-red", solid_red, red_h))

    return cases


def _real_wallpapers() -> list[tuple[str, Path]]:
    found: list[tuple[str, Path]] = []
    wp_dir = Path.home() / ".config" / "paithosh" / "wallpapers"
    exts = {".png", ".jpg", ".jpeg", ".webp"}
    if wp_dir.is_dir():
        for p in sorted(wp_dir.iterdir()):
            if p.is_file() and p.suffix.lower() in exts:
                found.append((f"real:{p.name}", p))
    default_asset = _SCRIPT_DIR.parent / "assets" / "wallpapers" / "default.png"
    if default_asset.is_file():
        found.append(("asset:default.png", default_asset))
    return found


def _assert_case(name: str, res_solid: dict[str, Any], res_grad: dict[str, Any], expected_hue: float | None, ms_solid: float, ms_grad: float, max_ms: float = 250.0) -> dict[str, float]:
    assert res_solid.get("ok") is True, f"{name} solid failed: {res_solid}"
    assert res_grad.get("ok") is True, f"{name} grad failed: {res_grad}"
    assert ms_solid < max_ms, f"{name} solid slow: {ms_solid:.1f}ms (budget {max_ms:.0f}ms)"
    assert ms_grad < max_ms, f"{name} grad slow: {ms_grad:.1f}ms (budget {max_ms:.0f}ms)"

    ext_s = res_solid["extractedColors"]
    ext_g = res_grad["extractedColors"]
    ref_g = res_grad["refinedPalette"]
    assert 3 <= len(ext_s) <= 5, f"{name} solid expected 3-5 extractedColors, got {len(ext_s)}: {ext_s}"
    assert 10 <= len(ext_g) <= 12, f"{name} grad expected 10-12 extractedColors, got {len(ext_g)}: {ext_g}"
    assert 10 <= len(ref_g) <= 12, f"{name} grad expected 10-12 refinedPalette, got {len(ref_g)}: {ref_g}"

    ps = res_solid["palette"]
    pg = res_grad["palette"]

    assert ps["shellGradientEnabled"] is False and ps["surfaceGradientEnabled"] is False and ps["accentGradientEnabled"] is False
    assert pg["shellGradientEnabled"] is True and pg["surfaceGradientEnabled"] is True and pg["accentGradientEnabled"] is False
    assert pg["accent"] == pg["accentMid"] == pg["accent2"]
    assert 0 <= pg["gradientAngle"] <= 360

    metrics: dict[str, float] = {"min_text_cr": 99.0, "min_acc_cr": 99.0, "min_fg_cr": 99.0}

    for tag, pal in (("solid", ps), ("grad", pg)):
        text_rgb = _hex_to_rgb(pal["text"])
        fg_rgb = _hex_to_rgb(pal["accentFg"])
        bg_keys = ("pillBg", "pillBgMid", "pillBg2", "surfaceBg", "surfaceBgMid", "surfaceBg2")
        acc_keys = ("accent", "accentMid", "accent2")

        for bk in bg_keys:
            cr = _wcag_contrast(text_rgb, _hex_to_rgb(pal[bk]))
            metrics["min_text_cr"] = min(metrics["min_text_cr"], cr)
            assert cr >= 12.5, f"{name} [{tag}] text vs {bk} contrast {cr:.2f} < 12.5 ({pal['text']} on {pal[bk]})"

        for ak in acc_keys:
            acc_rgb = _hex_to_rgb(pal[ak])
            for bk in ("pillBg", "surfaceBg", "surfaceBg2"):
                cr_bg = _wcag_contrast(acc_rgb, _hex_to_rgb(pal[bk]))
                metrics["min_acc_cr"] = min(metrics["min_acc_cr"], cr_bg)
                assert cr_bg >= 6.0, f"{name} [{tag}] {ak} vs {bk} contrast {cr_bg:.2f} < 6.0 ({pal[ak]} on {pal[bk]})"
            cr_fg = _wcag_contrast(fg_rgb, acc_rgb)
            metrics["min_fg_cr"] = min(metrics["min_fg_cr"], cr_fg)
            assert cr_fg >= 7.0, f"{name} [{tag}] accentFg vs {ak} contrast {cr_fg:.2f} < 7.0 ({pal['accentFg']} on {pal[ak]})"

        l_pill = _oklab_of_hex(pal["pillBg"])[0]
        l_surf = _oklab_of_hex(pal["surfaceBg"])[0]
        l_rais = _oklab_of_hex(pal["surfaceRaised"])[0]
        assert l_pill <= l_surf <= l_rais, f"{name} [{tag}] elevation non-monotonic: {l_pill:.3f}, {l_surf:.3f}, {l_rais:.3f}"

    # Anti-slop gradient check: tonal same-hue sweep (no wide rainbow swings across surface stops)
    if not res_grad.get("monochrome"):
        for a, b in (("pillBg", "pillBg2"), ("surfaceBg", "surfaceBg2")):
            _, c1, h1 = _oklch_of_hex(pg[a])
            _, c2, h2 = _oklch_of_hex(pg[b])
            # Ignore near-black 8-bit quantization noise when chroma is tiny (< 0.022)
            if c1 > 0.022 and c2 > 0.022:
                hd = _hue_diff_deg(h1, h2)
                assert hd <= 22.0, f"{name} grad hue drift {a}->{b} too wide: {hd:.1f} deg"

    if name == "synth:monochrome-bw":
        for tag, pal in (("solid", ps), ("grad", pg)):
            assert _oklch_of_hex(pal["pillBg"])[1] < 0.02, f"{name} [{tag}] pillBg not restrained"
            assert _oklch_of_hex(pal["accent"])[1] < 0.03, f"{name} [{tag}] accent not restrained"

    if expected_hue is not None:
        _, _, h_acc = _oklch_of_hex(ps["accent"])
        _, _, h_pill = _oklch_of_hex(ps["pillBg"])
        hd_min = min(_hue_diff_deg(h_acc, expected_hue), _hue_diff_deg(h_pill, expected_hue))
        assert hd_min <= 45.0, f"{name} hue drift {hd_min:.1f} deg > 45 deg (expected ~{expected_hue:.1f}, got acc={h_acc:.1f}, pill={h_pill:.1f})"

    for a, b in (("pillBg", "pillBgMid"), ("pillBgMid", "pillBg2"), ("surfaceBg", "surfaceBgMid"), ("surfaceBgMid", "surfaceBg2")):
        de = _oklab_dist(_oklab_of_hex(pg[a]), _oklab_of_hex(pg[b]))
        assert de <= 0.16, f"{name} grad jump {a}->{b} too large: {de:.3f}"
    for a, b in (("accent", "accentMid"), ("accentMid", "accent2")):
        de = _oklab_dist(_oklab_of_hex(pg[a]), _oklab_of_hex(pg[b]))
        assert de <= 0.24, f"{name} grad accent jump {a}->{b} too large: {de:.3f}"

    return metrics


def _lerp_rgb(c1: tuple[float, float, float], c2: tuple[float, float, float], c3: tuple[float, float, float], t: float) -> tuple[int, int, int]:
    omt = 1.0 - t
    r = int(round(_clamp(omt * omt * c1[0] + 2 * omt * t * c2[0] + t * t * c3[0], 0.0, 1.0) * 255))
    g = int(round(_clamp(omt * omt * c1[1] + 2 * omt * t * c2[1] + t * t * c3[1], 0.0, 1.0) * 255))
    b = int(round(_clamp(omt * omt * c1[2] + 2 * omt * t * c2[2] + t * t * c3[2], 0.0, 1.0) * 255))
    return (r, g, b)


def _render_contact_sheet(rows: list[dict[str, Any]], out_path: Path) -> None:
    row_h = 112
    pad = 16
    width = 1280
    height = 68 + len(rows) * row_h + pad
    canvas = Image.new("RGB", (width, height), (11, 11, 12))
    draw = ImageDraw.Draw(canvas)
    font = ImageFont.load_default()

    draw.text((pad, 18), "Paithosh Adaptive Wallpaper Color Suite — Solid (3-5) & Gradient (10-12) Verification", fill=(255, 255, 255), font=font)
    draw.text((pad, 38), "Columns: Wallpaper | Solid 3-5 Extracted | Solid Mini-UI | Gradient 10-12 Refined | Gradient 3-Stop Mini-UI | WCAG Ratios", fill=(168, 174, 184), font=font)

    for idx, row in enumerate(rows):
        y0 = 64 + idx * row_h
        draw.rounded_rectangle((pad, y0, width - pad, y0 + row_h - 10), radius=10, fill=(18, 19, 22), outline=(42, 45, 52), width=1)
        thumb = row["img"].convert("RGB").resize((128, 72), Image.Resampling.BILINEAR)
        canvas.paste(thumb, (pad + 10, y0 + 10))
        draw.text((pad + 10, y0 + 85), row["name"][:22], fill=(228, 232, 238), font=font)

        sx = pad + 150
        ext_s = row["solid"]["extractedColors"]
        for ci, hx in enumerate(ext_s):
            draw.rounded_rectangle((sx + ci * 26, y0 + 14, sx + ci * 26 + 22, y0 + 48), radius=5, fill=hx, outline=(60, 64, 72))
        draw.text((sx, y0 + 56), f"Solid: {len(ext_s)} colors", fill=(160, 166, 176), font=font)

        ps = row["solid"]["palette"]
        mx = sx + 142
        draw.rounded_rectangle((mx, y0 + 12, mx + 178, y0 + 86), radius=8, fill=ps["surfaceBg"], outline=ps["borderColor"])
        draw.rounded_rectangle((mx + 8, y0 + 18, mx + 170, y0 + 42), radius=8, fill=ps["pillBg"])
        draw.text((mx + 16, y0 + 25), "Island", fill=ps["text"], font=font)
        draw.rounded_rectangle((mx + 106, y0 + 22, mx + 162, y0 + 38), radius=6, fill=ps["accent"])
        draw.text((mx + 114, y0 + 25), "Focus", fill=ps["accentFg"], font=font)
        draw.rounded_rectangle((mx + 8, y0 + 49, mx + 170, y0 + 78), radius=6, fill=ps["surfaceRaised"])
        draw.text((mx + 16, y0 + 58), f"{ps['pillBg']} -> {ps['accent']}", fill=ps["text"], font=font)

        gx = mx + 194
        ref_g = row["grad"]["refinedPalette"]
        sw_w = max(14, int(236 / max(1, len(ref_g))))
        for ci, hx in enumerate(ref_g):
            x1 = gx + ci * (sw_w + 2)
            draw.rounded_rectangle((x1, y0 + 14, x1 + sw_w, y0 + 48), radius=4, fill=hx, outline=(52, 56, 64))
        draw.text((gx, y0 + 56), f"Grad: {len(ref_g)} refined @ {row['grad']['palette']['gradientAngle']}deg", fill=(160, 166, 176), font=font)

        pg = row["grad"]["palette"]
        ux = gx + 258
        s1, sm, s2 = _hex_to_rgb(pg["surfaceBg"]), _hex_to_rgb(pg["surfaceBgMid"]), _hex_to_rgb(pg["surfaceBg2"])
        for px_i in range(180):
            draw.line((ux + px_i, y0 + 14, ux + px_i, y0 + 84), fill=_lerp_rgb(s1, sm, s2, px_i / 179.0))
        draw.rounded_rectangle((ux, y0 + 12, ux + 180, y0 + 86), radius=8, outline=pg["borderColor"], width=1)

        p1, pm, p2 = _hex_to_rgb(pg["pillBg"]), _hex_to_rgb(pg["pillBgMid"]), _hex_to_rgb(pg["pillBg2"])
        for px_i in range(160):
            draw.line((ux + 10 + px_i, y0 + 20, ux + 10 + px_i, y0 + 42), fill=_lerp_rgb(p1, pm, p2, px_i / 159.0))
        draw.text((ux + 16, y0 + 25), "3-Stop", fill=pg["text"], font=font)

        a1, am, a2 = _hex_to_rgb(pg["accent"]), _hex_to_rgb(pg["accentMid"]), _hex_to_rgb(pg["accent2"])
        for px_i in range(74):
            draw.line((ux + 92 + px_i, y0 + 22, ux + 92 + px_i, y0 + 38), fill=_lerp_rgb(a1, am, a2, px_i / 73.0))
        draw.text((ux + 102, y0 + 25), "Accent", fill=pg["accentFg"], font=font)
        draw.rounded_rectangle((ux + 10, y0 + 50, ux + 170, y0 + 78), radius=6, fill=pg["surfaceRaised"])
        draw.text((ux + 16, y0 + 58), f"{pg['accent']} -> {pg['accent2']}", fill=pg["text"], font=font)

        m = row["metrics"]
        cx = ux + 192
        draw.text((cx, y0 + 20), f"Txt CR: {m['min_text_cr']:.1f}:1", fill=(48, 209, 88), font=font)
        draw.text((cx, y0 + 38), f"Acc CR: {m['min_acc_cr']:.1f}:1", fill=(48, 209, 88), font=font)
        draw.text((cx, y0 + 56), f"Ink CR: {m['min_fg_cr']:.1f}:1", fill=(48, 209, 88), font=font)

    out_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(out_path)


def main() -> int:
    parser = argparse.ArgumentParser(description="Test Paithosh wallpaper color matching suite")
    parser.add_argument("--render-sheet", default=None, help="Optional PNG path for visual contact sheet")
    args = parser.parse_args()

    sheet_rows: list[dict[str, Any]] = []

    with tempfile.TemporaryDirectory(prefix="paithosh-wp-color-test-") as td:
        tmp_dir = Path(td)
        for idx, (name, img, expected_hue) in enumerate(_synthetic_wallpapers()):
            img_path = tmp_dir / f"synth_{idx}.png"
            img.save(img_path)

            t0 = time.perf_counter()
            res_s = _analyze_path(img_path, mode="solid")
            ms_s = (time.perf_counter() - t0) * 1000.0

            t1 = time.perf_counter()
            res_g = _analyze_path(img_path, mode="gradient")
            ms_g = (time.perf_counter() - t1) * 1000.0

            res_s2 = _analyze_path(img_path, mode="solid")
            res_g2 = _analyze_path(img_path, mode="gradient")
            assert res_s["palette"] == res_s2["palette"], f"{name} solid non-deterministic!"
            assert res_g["palette"] == res_g2["palette"], f"{name} grad non-deterministic!"

            metrics = _assert_case(name, res_s, res_g, expected_hue, ms_s, ms_g)
            print(
                f"PASS {name:<24} | Solid({len(res_s['extractedColors'])}): {ms_s:5.1f}ms | "
                f"Grad({len(res_g['refinedPalette'])}): {ms_g:5.1f}ms | "
                f"CR txt={metrics['min_text_cr']:.1f} acc={metrics['min_acc_cr']:.1f} ink={metrics['min_fg_cr']:.1f}"
            )
            sheet_rows.append({"name": name, "img": img, "solid": res_s, "grad": res_g, "metrics": metrics})

    for name, path in _real_wallpapers():
        t0 = time.perf_counter()
        res_s = _analyze_path(path, mode="solid")
        ms_s = (time.perf_counter() - t0) * 1000.0

        t1 = time.perf_counter()
        res_g = _analyze_path(path, mode="gradient")
        ms_g = (time.perf_counter() - t1) * 1000.0

        res_s2 = _analyze_path(path, mode="solid")
        assert res_s["palette"] == res_s2["palette"], f"{name} solid non-deterministic!"

        with Image.open(path) as im:
            rgb_im = im.convert("RGB")
            mp = im.width * im.height
        max_ms = 650.0 if mp > 10_000_000 else 250.0
        metrics = _assert_case(name, res_s, res_g, None, ms_s, ms_g, max_ms=max_ms)
        print(
            f"PASS {name:<24} | Solid({len(res_s['extractedColors'])}): {ms_s:5.1f}ms | "
            f"Grad({len(res_g['refinedPalette'])}): {ms_g:5.1f}ms | "
            f"CR txt={metrics['min_text_cr']:.1f} acc={metrics['min_acc_cr']:.1f} ink={metrics['min_fg_cr']:.1f}"
        )
        sheet_rows.append({"name": name, "img": rgb_im, "solid": res_s, "grad": res_g, "metrics": metrics})

    if args.render_sheet:
        out_p = Path(args.render_sheet)
        _render_contact_sheet(sheet_rows, out_p)
        print(f"Rendered contact sheet: {out_p} ({len(sheet_rows)} wallpapers)")

    print(f"ALL OK ({len(sheet_rows)} wallpapers x 2 modes verified)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
