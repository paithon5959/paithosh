#!/usr/bin/env python3
"""Paithosh Macro Clipboard helper (multi copy-paste over wl-clipboard + Hyprland)."""

import hashlib
import json
import shlex
import shutil
import subprocess
import sys
import time
from pathlib import Path

INTERNAL_MIMES = {
    "TARGETS",
    "TIMESTAMP",
    "MULTIPLE",
    "SAVE_TARGETS",
    "DELETE",
    "INSERT_PROPERTY",
    "INSERT_SELECTION",
}

UNBIND_CMD = ["hyprctl", "eval", 'hl.unbind("CTRL + V")']
# ponytail: targets standard GUI Ctrl+V; add terminal class map if Ctrl+Shift+V paste is needed
PASTE_SHORTCUT_CMD = ["hyprctl", "eval", 'hl.dispatch(hl.dsp.send_shortcut({ mods = "CTRL", key = "V" }))']


def default_runner(cmd, input_bytes=None, detach=False):
    if detach:
        proc = subprocess.Popen(
            cmd,
            stdin=subprocess.PIPE if input_bytes is not None else subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
        if input_bytes is not None and proc.stdin is not None:
            try:
                proc.stdin.write(input_bytes)
            finally:
                proc.stdin.close()
        return 0, b""
    res = subprocess.run(
        cmd,
        input=input_bytes,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        check=False,
    )
    return res.returncode, res.stdout


def pick_mime(mime_list):
    cleaned = [m.strip() for m in mime_list if m and m.strip() and m.strip() not in INTERNAL_MIMES]
    if not cleaned:
        return ""
    if "text/uri-list" in cleaned:
        return "text/uri-list"
    if "image/png" in cleaned:
        return "image/png"
    for m in cleaned:
        if m.startswith("image/"):
            return m
    if "text/plain;charset=utf-8" in cleaned:
        return "text/plain;charset=utf-8"
    if "text/plain" in cleaned:
        return "text/plain"
    return cleaned[0]


def detect_mime_from_bytes(data):
    if not data:
        return ""
    if data.startswith(b"\x89PNG\r\n\x1a\n"):
        return "image/png"
    if data.startswith(b"\xff\xd8\xff"):
        return "image/jpeg"
    if len(data) >= 12 and data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return "image/webp"
    if data.startswith((b"GIF87a", b"GIF89a")):
        return "image/gif"
    try:
        text = data.decode("utf-8").strip()
        if text:
            lines = [ln.strip() for ln in text.splitlines() if ln.strip()]
            if lines and all(ln.startswith("file://") for ln in lines):
                return "text/uri-list"
    except UnicodeDecodeError:
        return "application/octet-stream"
    return "text/plain;charset=utf-8"


def load_manifest(session_dir):
    path = Path(session_dir) / "manifest.json"
    if not path.exists():
        return {"items": []}
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        if isinstance(data, dict) and isinstance(data.get("items"), list):
            return data
    except Exception:
        pass
    return {"items": []}


def save_manifest(session_dir, manifest):
    sdir = Path(session_dir)
    sdir.mkdir(parents=True, exist_ok=True)
    tmp = sdir / "manifest.json.tmp"
    tmp.write_text(json.dumps(manifest), encoding="utf-8")
    tmp.replace(sdir / "manifest.json")


def init_session(session_dir, skip_once_payload=None):
    sdir = Path(session_dir)
    shutil.rmtree(sdir, ignore_errors=True)
    (sdir / "items").mkdir(parents=True, exist_ok=True)
    manifest = {"items": []}
    if skip_once_payload:
        manifest["skip_once_sha256"] = hashlib.sha256(skip_once_payload).hexdigest()
    save_manifest(sdir, manifest)
    return 0


def append_item(session_dir, mime, payload):
    if not mime or not payload:
        return len(load_manifest(session_dir)["items"])
    sdir = Path(session_dir)
    items_dir = sdir / "items"
    items_dir.mkdir(parents=True, exist_ok=True)
    manifest = load_manifest(sdir)
    items = manifest["items"]
    digest = hashlib.sha256(payload).hexdigest()
    skip_once = manifest.pop("skip_once_sha256", "")
    if skip_once:
        save_manifest(sdir, manifest)
        if skip_once == digest:
            return len(items)
    if items and items[-1].get("sha256") == digest and items[-1].get("mime") == mime:
        return len(items)
    idx = len(items) + 1
    fname = f"{idx:04d}.bin"
    (items_dir / fname).write_bytes(payload)
    items.append({"file": fname, "mime": mime, "sha256": digest})
    save_manifest(sdir, manifest)
    return len(items)


def _read_current_clipboard(runner=default_runner):
    rc, raw_types = runner(["wl-paste", "--list-types"])
    if rc != 0 or not raw_types:
        return "", b""
    mime = pick_mime(raw_types.decode("utf-8", errors="ignore").splitlines())
    if not mime:
        return "", b""
    rc, payload = runner(["wl-paste", "--no-newline", "--type", mime])
    if rc != 0 or not payload:
        return "", b""
    return mime, payload


def capture_current(session_dir, runner=default_runner):
    mime, payload = _read_current_clipboard(runner=runner)
    if not mime or not payload:
        return len(load_manifest(session_dir)["items"])
    return append_item(session_dir, mime, payload)


def arm_from_cliphist_ids(session_dir, ids, runner=default_runner):
    init_session(session_dir)
    if not ids:
        return 0
    count = 0
    for clip_id in ids:
        cid = str(clip_id).strip()
        if not cid.isdigit():
            continue
        rc, payload = runner(["cliphist", "decode", cid])
        if rc != 0 or not payload:
            continue
        mime = detect_mime_from_bytes(payload)
        if mime:
            count = append_item(session_dir, mime, payload)
    return count


def arm_bind(shell_dir, runner=default_runner):
    ipc = f"qs -p {shlex.quote(str(shell_dir))} ipc call paithosh pasteMacroClipboard"
    lua_escaped = ipc.replace("\\", "\\\\").replace('"', '\\"')
    runner(["hyprctl", "eval", f'hl.bind("CTRL + V", hl.dsp.exec_cmd("{lua_escaped}"))'])


def unarm_bind(runner=default_runner):
    try:
        runner(UNBIND_CMD)
    except Exception:
        pass


def paste_session(session_dir, runner=default_runner, sleeper=time.sleep):
    sdir = Path(session_dir)
    unarm_bind(runner=runner)
    pasted = 0
    try:
        manifest = load_manifest(sdir)
        items = manifest.get("items", [])
        for idx, item in enumerate(items):
            fpath = sdir / "items" / item["file"]
            if not fpath.exists():
                continue
            payload = fpath.read_bytes()
            mime = item.get("mime", "text/plain;charset=utf-8")
            runner(["wl-copy", "--type", mime], input_bytes=payload, detach=True)
            sleeper(0.05)
            runner(PASTE_SHORTCUT_CMD)
            pasted += 1
            if idx + 1 < len(items):
                is_media = mime.startswith("image/") or mime == "text/uri-list"
                sleeper(0.24 if is_media else 0.16)
    finally:
        shutil.rmtree(sdir, ignore_errors=True)
    return pasted


def clear_session(session_dir, runner=default_runner):
    unarm_bind(runner=runner)
    shutil.rmtree(Path(session_dir), ignore_errors=True)


def main(argv):
    if len(argv) < 2:
        return 2
    cmd = argv[1]
    if cmd == "init" and len(argv) >= 3:
        _, existing = _read_current_clipboard()
        init_session(argv[2], skip_once_payload=existing or None)
        print("COUNT|0", flush=True)
        return 0
    if cmd == "capture" and len(argv) >= 3:
        n = capture_current(argv[2])
        print(f"COUNT|{n}", flush=True)
        return 0
    if cmd == "arm-ids" and len(argv) >= 3:
        n = arm_from_cliphist_ids(argv[2], argv[3:])
        print(f"COUNT|{n}", flush=True)
        return 0
    if cmd == "arm-bind" and len(argv) >= 3:
        arm_bind(argv[2])
        return 0
    if cmd == "unarm-bind":
        unarm_bind()
        return 0
    if cmd == "paste" and len(argv) >= 3:
        n = paste_session(argv[2])
        print(f"PASTED|{n}", flush=True)
        return 0
    if cmd == "clear" and len(argv) >= 3:
        clear_session(argv[2])
        print("COUNT|0", flush=True)
        return 0
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
