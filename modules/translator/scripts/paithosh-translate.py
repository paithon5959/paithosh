#!/usr/bin/env python3
"""Paithosh Screen Text Extractor & Translator worker.

Captures screen/region via grim (+ slurp), extracts word/line bounding boxes
with Tesseract TSV, samples background/foreground colors via PIL, and
translates via Google Translate HTTP endpoint (stdlib urllib).
"""

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.parse
import urllib.request
from typing import Dict, List, Optional, Tuple

try:
    from PIL import Image
except ImportError:
    Image = None

try:
    from rapidocr import LangRec, RapidOCR as RapidOCRV3
except ImportError:
    RapidOCRV3 = None
    LangRec = None

try:
    from rapidocr_onnxruntime import RapidOCR as RapidOCRLegacy
except ImportError:
    RapidOCRLegacy = None

_CJK_CHAR = r"[\u3000-\u303f\u3040-\u309f\u30a0-\u30ff\u4e00-\u9fff\uac00-\ud7af\uff00-\uffef]"
_CJK_SPACE_RE = re.compile(rf"(?<={_CJK_CHAR})\s+(?={_CJK_CHAR})")


def _clean_cjk_spaces(text: str) -> str:
    return _CJK_SPACE_RE.sub("", text).strip()


def _is_cjk_langs(ocr_langs: str) -> bool:
    parts = {p.strip().lower() for p in (ocr_langs or "").split("+") if p.strip()}
    return bool(parts & {"jpn", "jpn_vert", "chi_sim", "chi_tra", "kor"})


def _poly_to_bbox(poly) -> Tuple[int, int, int, int]:
    xs = [float(pt[0]) for pt in poly]
    ys = [float(pt[1]) for pt in poly]
    x1, y1 = int(round(min(xs))), int(round(min(ys)))
    x2, y2 = int(round(max(xs))), int(round(max(ys)))
    return x1, y1, max(4, x2 - x1), max(4, y2 - y1)


def _emit(payload: dict, exit_code: int = 0) -> None:
    sys.stdout.write(json.dumps(payload, ensure_ascii=False) + "\n")
    sys.stdout.flush()
    sys.exit(exit_code)


def _parse_slurp_geom(geom: str) -> Tuple[int, int, int, int]:
    # Format: "X,Y WxH"
    pos_part, size_part = geom.strip().split(" ")
    x_str, y_str = pos_part.split(",")
    w_str, h_str = size_part.split("x")
    return int(x_str), int(y_str), int(w_str), int(h_str)


def _capture_image(mode: str, bbox: Optional[str]) -> Tuple[str, int, int, int, int]:
    if not shutil.which("grim"):
        raise RuntimeError("Missing screenshot capture tool (grim).")

    offset_x, offset_y = 0, 0
    geom_arg: Optional[str] = None

    if mode == "region":
        if not shutil.which("slurp"):
            raise RuntimeError("Missing region selector tool (slurp).")
        try:
            proc = subprocess.run(
                ["slurp", "-d", "-b", "#00000055", "-c", "#ffffffcc", "-w", "2"],
                capture_output=True,
                text=True,
                timeout=30,
            )
        except subprocess.TimeoutExpired:
            raise InterruptedError("cancelled")
        if proc.returncode != 0 or not proc.stdout.strip():
            raise InterruptedError("cancelled")
        geom_arg = proc.stdout.strip()
        offset_x, offset_y, _, _ = _parse_slurp_geom(geom_arg)
    elif mode == "bbox":
        if not bbox:
            raise RuntimeError("bbox mode requires --bbox x,y,w,h")
        parts = [int(p.strip()) for p in bbox.split(",")]
        if len(parts) != 4 or parts[2] <= 0 or parts[3] <= 0:
            raise RuntimeError("Invalid --bbox format")
        offset_x, offset_y, w, h = parts
        geom_arg = f"{offset_x},{offset_y} {w}x{h}"

    fd, tmp_path = tempfile.mkstemp(prefix="paithosh-tr-", suffix=".png")
    os.close(fd)

    cmd = ["grim"]
    if geom_arg:
        cmd.extend(["-g", geom_arg])
    cmd.append(tmp_path)

    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0:
        try:
            os.unlink(tmp_path)
        except OSError:
            pass
        raise RuntimeError(res.stderr.strip() or "Screen capture failed.")

    img_w, img_h = 0, 0
    if Image is not None:
        with Image.open(tmp_path) as im:
            img_w, img_h = im.size
    return tmp_path, offset_x, offset_y, img_w, img_h


def _image_hash(img_path: str) -> str:
    if Image is None:
        with open(img_path, "rb") as f:
            return hashlib.sha1(f.read()).hexdigest()
    # Downscaled grayscale hash ignores subpixel jitter while catching text changes
    with Image.open(img_path) as im:
        thumb = im.convert("L").resize((96, 54))
        return hashlib.sha1(thumb.tobytes()).hexdigest()


def parse_tesseract_tsv(tsv_text: str, min_conf: float = 35.0) -> List[dict]:
    """Group Tesseract TSV words into line-level blocks with bounding boxes."""
    lines = tsv_text.splitlines()
    if len(lines) < 2:
        return []

    grouped: Dict[Tuple[int, int, int, int], List[dict]] = {}
    for row in lines[1:]:
        cols = row.split("\t")
        if len(cols) < 12:
            continue
        text = cols[11].strip()
        if not text:
            continue
        try:
            conf = float(cols[10])
            if conf < min_conf:
                continue
            key = (int(cols[1]), int(cols[2]), int(cols[3]), int(cols[4]))
            left, top, width, height = int(cols[6]), int(cols[7]), int(cols[8]), int(cols[9])
        except ValueError:
            continue
        if width <= 1 or height <= 1:
            continue
        grouped.setdefault(key, []).append(
            {"x": left, "y": top, "w": width, "h": height, "text": text}
        )

    blocks: List[dict] = []
    for words in grouped.values():
        x1 = min(w["x"] for w in words)
        y1 = min(w["y"] for w in words)
        x2 = max(w["x"] + w["w"] for w in words)
        y2 = max(w["y"] + w["h"] for w in words)
        joined = _clean_cjk_spaces(" ".join(w["text"] for w in words))
        if not joined:
            continue
        blocks.append(
            {
                "x": x1,
                "y": y1,
                "w": max(4, x2 - x1),
                "h": max(4, y2 - y1),
                "orig": joined,
            }
        )

    blocks.sort(key=lambda b: (b["y"], b["x"]))
    return blocks


def _contrast_fg(r: int, g: int, b: int) -> str:
    # WCAG relative luminance threshold
    lum = (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255.0
    return "#121216" if lum > 0.52 else "#f5f5f7"


def _sample_block_colors(img: "Image.Image", block: dict) -> Tuple[str, str]:
    iw, ih = img.size
    x1 = max(0, block["x"] - 2)
    y1 = max(0, block["y"] - 2)
    x2 = min(iw - 1, block["x"] + block["w"] + 2)
    y2 = min(ih - 1, block["y"] + block["h"] + 2)

    samples: List[Tuple[int, int, int]] = []
    step_x = max(1, (x2 - x1) // 10)
    step_y = max(1, (y2 - y1) // 6)

    for x in range(x1, x2 + 1, step_x):
        samples.append(img.getpixel((x, y1))[:3])
        samples.append(img.getpixel((x, y2))[:3])
    for y in range(y1, y2 + 1, step_y):
        samples.append(img.getpixel((x1, y))[:3])
        samples.append(img.getpixel((x2, y))[:3])

    if not samples:
        return "#141418", "#f5f5f7"

    # Median per channel resists text stroke contamination on the border
    rs = sorted(p[0] for p in samples)
    gs = sorted(p[1] for p in samples)
    bs = sorted(p[2] for p in samples)
    mid = len(samples) // 2
    r, g, b = rs[mid], gs[mid], bs[mid]
    return f"#{r:02x}{g:02x}{b:02x}", _contrast_fg(r, g, b)


def _run_rapidocr(img_path: str, ocr_langs: str, min_score: float = 0.45) -> List[dict]:
    blocks: List[dict] = []
    if RapidOCRV3 is not None and LangRec is not None:
        parts = {p.strip().lower() for p in (ocr_langs or "").split("+") if p.strip()}
        lang_type = LangRec.CH
        if "jpn" in parts or "jpn_vert" in parts:
            lang_type = LangRec.JAPAN
        elif "kor" in parts:
            lang_type = LangRec.KOREAN
        engine = RapidOCRV3(params={"Global.log_level": "error", "Rec.lang_type": lang_type})
        res = engine(img_path)
        if res and res.boxes is not None and res.txts is not None and res.scores is not None:
            for poly, text, score in zip(res.boxes, res.txts, res.scores):
                if float(score) < min_score:
                    continue
                cleaned = _clean_cjk_spaces(str(text))
                if not cleaned:
                    continue
                x, y, w, h = _poly_to_bbox(poly)
                blocks.append({"x": x, "y": y, "w": w, "h": h, "orig": cleaned})
    elif RapidOCRLegacy is not None:
        engine = RapidOCRLegacy()
        result, _ = engine(img_path)
        for item in (result or []):
            if not item or len(item) < 3:
                continue
            poly, text, score = item[0], item[1], float(item[2])
            if score < min_score:
                continue
            cleaned = _clean_cjk_spaces(str(text))
            if not cleaned:
                continue
            x, y, w, h = _poly_to_bbox(poly)
            blocks.append({"x": x, "y": y, "w": w, "h": h, "orig": cleaned})
    blocks.sort(key=lambda b: (b["y"], b["x"]))
    return blocks


def _run_tesseract(img_path: str, ocr_langs: str) -> List[dict]:
    if not shutil.which("tesseract"):
        raise RuntimeError("OCR engine is not installed. Install Tesseract from Software Manager.")

    cmd = ["tesseract", img_path, "stdout", "-l", ocr_langs, "--psm", "3", "tsv"]
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0:
        err = res.stderr.strip()
        if "Error opening data file" in err or "Failed loading language" in err:
            raise RuntimeError(f"Missing Tesseract language pack for '{ocr_langs}'.")
        raise RuntimeError(err or "OCR extraction failed.")
    return parse_tesseract_tsv(res.stdout)


def _run_ocr(img_path: str, ocr_langs: str) -> List[dict]:
    if _is_cjk_langs(ocr_langs) and (RapidOCRV3 is not None or RapidOCRLegacy is not None):
        return _run_rapidocr(img_path, ocr_langs)
    return _run_tesseract(img_path, ocr_langs)


def _split_long_text(text: str, max_len: int = 4000) -> List[Tuple[str, str]]:
    """Split text into (chunk, sep_after) pairs with len(chunk) <= max_len."""
    out: List[Tuple[str, str]] = []
    pos = 0
    n = len(text)
    while n - pos > max_len:
        end = pos + max_len
        window = text[pos:end]
        cut = window.rfind("\n")
        if cut > 0:
            out.append((text[pos:pos + cut], "\n"))
            pos = pos + cut + 1
            continue
        sent_cut = -1
        for sep in (". ", "! ", "? ", "。", "！", "？"):
            idx = window.rfind(sep)
            if idx >= 0:
                cand = idx + len(sep)
                if cand > sent_cut:
                    sent_cut = cand
        if sent_cut > 0:
            piece = text[pos:pos + sent_cut]
            if piece.endswith(" "):
                out.append((piece[:-1], " "))
            else:
                out.append((piece, ""))
            pos += sent_cut
            continue
        ws_cut = max(window.rfind(" "), window.rfind("\t"))
        if ws_cut > 0:
            out.append((text[pos:pos + ws_cut], text[pos + ws_cut]))
            pos = pos + ws_cut + 1
            continue
        out.append((window, ""))
        pos = end
    if pos < n:
        out.append((text[pos:], ""))
    return out


def _translate_batch(texts: List[str], source: str, target: str) -> List[str]:
    if not texts:
        return []
    # ponytail: single batched Google Translate request per capture; chunk if >4000 chars
    sep = "\n␞\n"
    joined = sep.join(texts)
    if len(joined) > 4200:
        if len(texts) == 1:
            parts_out: List[str] = []
            for chunk, sep_after in _split_long_text(texts[0], 4000):
                if chunk.strip():
                    parts_out.append(_translate_batch([chunk], source, target)[0])
                else:
                    parts_out.append(chunk)
                parts_out.append(sep_after)
            return ["".join(parts_out)]
        mid = len(texts) // 2
        return _translate_batch(texts[:mid], source, target) + _translate_batch(
            texts[mid:], source, target
        )

    params = urllib.parse.urlencode(
        {
            "client": "gtx",
            "sl": source or "auto",
            "tl": target or "vi",
            "dt": "t",
            "q": joined,
        }
    )
    url = f"https://translate.googleapis.com/translate_a/single?{params}"
    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
    with urllib.request.urlopen(req, timeout=8) as resp:
        data = json.loads(resp.read().decode("utf-8"))

    translated_full = "".join(seg[0] for seg in (data[0] or []) if seg and seg[0])
    parts = [p.strip() for p in translated_full.split("␞")]
    if len(parts) == len(texts):
        return parts

    # Fallback: split by newline if delimiter was altered
    nl_parts = [p.strip() for p in translated_full.splitlines() if p.strip()]
    if len(nl_parts) == len(texts):
        return nl_parts

    # Safe fallback: pad/truncate to match length
    out = []
    for i, orig in enumerate(texts):
        out.append(parts[i] if i < len(parts) and parts[i] else orig)
    return out


def _self_test() -> None:
    sample_tsv = (
        "level\tpage_num\tblock_num\tpar_num\tline_num\tword_num\tleft\ttop\twidth\theight\tconf\ttext\n"
        "5\t1\t1\t1\t1\t1\t10\t20\t40\t18\t92\tHello\n"
        "5\t1\t1\t1\t1\t2\t56\t20\t44\t18\t88\tworld\n"
        "5\t1\t1\t1\t1\t3\t105\t20\t10\t18\t12\tnoise\n"
        "5\t1\t2\t1\t1\t1\t10\t60\t80\t20\t95\tSettings\n"
    )
    blocks = parse_tesseract_tsv(sample_tsv)
    assert len(blocks) == 2, f"Expected 2 blocks, got {len(blocks)}"
    assert blocks[0]["orig"] == "Hello world", blocks[0]
    assert (blocks[0]["x"], blocks[0]["y"], blocks[0]["w"], blocks[0]["h"]) == (10, 20, 90, 18)
    assert blocks[1]["orig"] == "Settings"
    assert _contrast_fg(255, 255, 255) == "#121216"
    assert _contrast_fg(16, 16, 20) == "#f5f5f7"
    assert _parse_slurp_geom("100,200 320x180") == (100, 200, 320, 180)
    assert _clean_cjk_spaces("こん にち は world") == "こんにちは world"
    assert _poly_to_bbox([[10, 20], [110, 20], [110, 50], [10, 50]]) == (10, 20, 100, 30)
    assert _is_cjk_langs("jpn+eng") is True
    assert _is_cjk_langs("eng+vie") is False
    for sample in (
        ("line one\n" * 600).rstrip("\n"),
        ("Sentence one. " * 400).rstrip(" "),
        ("word " * 1000).rstrip(" "),
        "a" * 9000,
    ):
        chunks = _split_long_text(sample, 4000)
        assert len(chunks) >= 2 and all(len(c) <= 4000 for c, _ in chunks)
        assert "".join(c + s for c, s in chunks) == sample
    orig_urlopen = urllib.request.urlopen

    class _FakeResp:
        def __init__(self, body: bytes) -> None:
            self._body = body

        def read(self) -> bytes:
            return self._body

        def __enter__(self) -> "_FakeResp":
            return self

        def __exit__(self, *args) -> None:
            return None

    def _fake_urlopen(req, timeout=8):
        q = urllib.parse.parse_qs(urllib.parse.urlparse(req.full_url).query)["q"][0]
        return _FakeResp(json.dumps([[[q, q]]]).encode("utf-8"))

    urllib.request.urlopen = _fake_urlopen
    try:
        long_text = "word " * 1000
        assert _translate_batch([long_text.strip()], "en", "vi") == [long_text.strip()]
    finally:
        urllib.request.urlopen = orig_urlopen
    print("paithosh-translate.py self-test OK")


def main() -> None:
    parser = argparse.ArgumentParser(description="Paithosh Screen Translator Worker")
    parser.add_argument("--mode", choices=["screen", "region", "bbox"], default="region")
    parser.add_argument("--bbox", default="", help="x,y,w,h for bbox mode")
    parser.add_argument("--ocr-langs", default="eng+vie")
    parser.add_argument("--source", default="auto")
    parser.add_argument("--target", default="vi")
    parser.add_argument("--extract-only", action="store_true")
    parser.add_argument("--prev-hash", default="")
    parser.add_argument("--image", default="", help="Use an existing image file instead of capturing")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()

    if args.self_test:
        _self_test()
        return

    tmp_path = ""
    owns_tmp = False
    try:
        if args.image:
            tmp_path = args.image
            offset_x, offset_y = 0, 0
            img_w, img_h = 0, 0
            if Image is not None:
                with Image.open(tmp_path) as im:
                    img_w, img_h = im.size
        else:
            tmp_path, offset_x, offset_y, img_w, img_h = _capture_image(args.mode, args.bbox)
            owns_tmp = True
        img_hash = _image_hash(tmp_path)
        if args.prev_hash and args.prev_hash == img_hash:
            _emit(
                {
                    "ok": True,
                    "unchanged": True,
                    "hash": img_hash,
                    "offsetX": offset_x,
                    "offsetY": offset_y,
                    "imageWidth": img_w,
                    "imageHeight": img_h,
                    "blocks": [],
                }
            )

        blocks = _run_ocr(tmp_path, args.ocr_langs)

        if Image is not None and blocks:
            with Image.open(tmp_path).convert("RGB") as im:
                for b in blocks:
                    bg_hex, fg_hex = _sample_block_colors(im, b)
                    b["bgHex"] = bg_hex
                    b["fgHex"] = fg_hex
                    b["fontSize"] = max(11, min(32, int(b["h"] * 0.78)))
        else:
            for b in blocks:
                b["bgHex"] = "#141418"
                b["fgHex"] = "#f5f5f7"
                b["fontSize"] = max(11, min(32, int(b["h"] * 0.78)))

        if args.extract_only or not blocks:
            for b in blocks:
                b["trans"] = b["orig"]
        else:
            translated = _translate_batch([b["orig"] for b in blocks], args.source, args.target)
            for b, tr in zip(blocks, translated):
                b["trans"] = tr

        plain_orig = "\n".join(b["orig"] for b in blocks)
        plain_trans = "\n".join(b["trans"] for b in blocks)

        _emit(
            {
                "ok": True,
                "unchanged": False,
                "hash": img_hash,
                "offsetX": offset_x,
                "offsetY": offset_y,
                "imageWidth": img_w,
                "imageHeight": img_h,
                "plainOrig": plain_orig,
                "plainTrans": plain_trans,
                "blocks": blocks,
            }
        )
    except InterruptedError:
        _emit({"ok": False, "cancelled": True, "error": "Selection cancelled."}, exit_code=0)
    except Exception as exc:
        _emit({"ok": False, "cancelled": False, "error": str(exc)}, exit_code=1)
    finally:
        if owns_tmp and tmp_path and os.path.exists(tmp_path):
            try:
                os.unlink(tmp_path)
            except OSError:
                pass


if __name__ == "__main__":
    main()
