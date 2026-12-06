#!/usr/bin/env python3
"""File manager operations for FileService.qml (places, copy/move, trash, zip, atomic state)."""

import datetime
import json
import os
import re
import shutil
import sys
import tempfile
import urllib.parse
import zipfile


def unique_target(d, name, is_dir, label="copy"):
    cand = os.path.join(d, name)
    if not os.path.lexists(cand):
        return cand
    if is_dir or "." not in name or (name.startswith(".") and name.count(".") == 1):
        stem, ext = name, ""
    else:
        stem, ext = os.path.splitext(name)
    idx = 1
    while True:
        suffix = f" ({label})" if idx == 1 else f" ({label} {idx})"
        cand = os.path.join(d, f"{stem}{suffix}{ext}")
        if not os.path.lexists(cand):
            return cand
        idx += 1


def probe_places():
    home = os.path.expanduser("~")
    user_dirs = {}
    cfg = os.path.join(home, ".config", "user-dirs.dirs")
    if os.path.isfile(cfg):
        try:
            with open(cfg, "r", encoding="utf-8", errors="replace") as f:
                for line in f:
                    m = re.match(r'^\s*(XDG_\w+_DIR)\s*=\s*"(.*)"\s*$', line)
                    if m:
                        user_dirs[m.group(1)] = os.path.expanduser(m.group(2).replace("$HOME", home))
        except OSError:
            pass

    candidates = [
        ("Home", "Home", "home", home, True),
        ("Desktop", "Desktop", "folder", user_dirs.get("XDG_DESKTOP_DIR", os.path.join(home, "Desktop")), False),
        ("Documents", "Documents", "document", user_dirs.get("XDG_DOCUMENTS_DIR", os.path.join(home, "Documents")), False),
        ("Downloads", "Downloads", "download", user_dirs.get("XDG_DOWNLOAD_DIR", os.path.join(home, "Downloads")), False),
        ("Pictures", "Pictures", "image", user_dirs.get("XDG_PICTURES_DIR", os.path.join(home, "Pictures")), False),
        ("Music", "Music", "music", user_dirs.get("XDG_MUSIC_DIR", os.path.join(home, "Music")), False),
        ("Videos", "Videos", "video", user_dirs.get("XDG_VIDEOS_DIR", os.path.join(home, "Videos")), False),
        ("Projects", "Projects", "code", user_dirs.get("XDG_PROJECTS_DIR", os.path.join(home, "Projects")), False),
        ("Trash", "Trash", "trash", os.path.join(home, ".local", "share", "Trash", "files"), True),
    ]
    out, seen = [], set()
    for key, label, icon, path, force in candidates:
        norm = os.path.normpath(path)
        if norm in seen and key != "Trash":
            continue
        if force or os.path.isdir(norm):
            seen.add(norm)
            out.append({"key": key, "label": label, "icon": icon, "path": norm})
    print(json.dumps(out))
    return 0


def transfer_items(mode, dest_dir, srcs):
    dest_dir = os.path.abspath(dest_dir)
    if not os.path.isdir(dest_dir):
        sys.stderr.write("Destination directory does not exist\n")
        return 1
    label = "copy" if mode == "copy" else "moved"
    for s in srcs:
        src = os.path.abspath(s)
        if not os.path.lexists(src):
            continue
        if mode == "move" and os.path.dirname(src) == dest_dir:
            continue
        is_dir = os.path.isdir(src) and not os.path.islink(src)
        if is_dir:
            real_s, real_d = os.path.realpath(src), os.path.realpath(dest_dir)
            if real_d == real_s or real_d.startswith(real_s + os.sep):
                sys.stderr.write(f"Cannot {mode} '{os.path.basename(src)}' into itself\n")
                return 1
        dst = unique_target(dest_dir, os.path.basename(src), is_dir, label)
        if mode == "move":
            shutil.move(src, dst)
        elif is_dir:
            shutil.copytree(src, dst, symlinks=True)
        else:
            shutil.copy2(src, dst, follow_symlinks=False)
    return 0


def trash_items(srcs):
    trash_base = os.path.expanduser("~/.local/share/Trash")
    files_dir = os.path.join(trash_base, "files")
    info_dir = os.path.join(trash_base, "info")
    os.makedirs(files_dir, exist_ok=True)
    os.makedirs(info_dir, exist_ok=True)
    now_str = datetime.datetime.now().strftime("%Y-%m-%dT%H:%M:%S")
    for raw in srcs:
        src = os.path.abspath(raw)
        if not os.path.lexists(src):
            continue
        base = os.path.basename(src)
        if not base:
            continue
        tname, n = base, 2
        while os.path.lexists(os.path.join(files_dir, tname)) or os.path.lexists(os.path.join(info_dir, tname + ".trashinfo")):
            tname = f"{base}.{n}"
            n += 1
        with open(os.path.join(info_dir, tname + ".trashinfo"), "w", encoding="utf-8") as f:
            f.write(f"[Trash Info]\nPath={urllib.parse.quote(src, safe='/')}\nDeletionDate={now_str}\n")
        shutil.move(src, os.path.join(files_dir, tname))
    return 0


def restore_trash(srcs):
    trash_base = os.path.expanduser("~/.local/share/Trash")
    files_dir = os.path.join(trash_base, "files")
    info_dir = os.path.join(trash_base, "info")
    home = os.path.expanduser("~")
    for p in srcs:
        base = os.path.basename(p.rstrip("/"))
        src = os.path.join(files_dir, base)
        info = os.path.join(info_dir, base + ".trashinfo")
        if not os.path.lexists(src):
            continue
        orig = None
        if os.path.isfile(info):
            with open(info, "r", encoding="utf-8", errors="replace") as f:
                for line in f:
                    if line.startswith("Path="):
                        orig = urllib.parse.unquote(line[5:].strip())
                        break
        if not orig:
            orig = os.path.join(home, base)
        if not os.path.isabs(orig):
            orig = os.path.join(home, orig)
        os.makedirs(os.path.dirname(orig), exist_ok=True)
        dst = unique_target(os.path.dirname(orig), os.path.basename(orig), os.path.isdir(src), "restored")
        shutil.move(src, dst)
        if os.path.exists(info):
            os.remove(info)
    return 0


def empty_trash():
    trash_base = os.path.expanduser("~/.local/share/Trash")
    for sub in ("files", "info"):
        d = os.path.join(trash_base, sub)
        if os.path.isdir(d):
            for entry in os.listdir(d):
                fp = os.path.join(d, entry)
                if os.path.isdir(fp) and not os.path.islink(fp):
                    shutil.rmtree(fp, ignore_errors=True)
                else:
                    try:
                        os.unlink(fp)
                    except OSError:
                        pass
    ds = os.path.join(trash_base, "directorysizes")
    if os.path.isfile(ds):
        try:
            os.unlink(ds)
        except OSError:
            pass
    return 0


def create_zip(out_zip, srcs):
    with zipfile.ZipFile(out_zip, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        for raw in srcs:
            s = os.path.abspath(raw)
            if not os.path.lexists(s):
                continue
            base_parent = os.path.dirname(s)
            if os.path.isdir(s) and not os.path.islink(s):
                for root_dir, dirs, files in os.walk(s):
                    rel_dir = os.path.relpath(root_dir, base_parent)
                    if not dirs and not files:
                        zf.write(root_dir, rel_dir)
                    for fn in files:
                        fp = os.path.join(root_dir, fn)
                        zf.write(fp, os.path.relpath(fp, base_parent))
            else:
                zf.write(s, os.path.basename(s))
    return 0


def write_state(path, data):
    d = os.path.dirname(path)
    os.makedirs(d, exist_ok=True)
    fd, tp = tempfile.mkstemp(dir=d)
    os.write(fd, data.encode("utf-8"))
    os.close(fd)
    os.replace(tp, path)
    return 0


def main():
    if len(sys.argv) < 2:
        return 2
    sub, rest = sys.argv[1], sys.argv[2:]
    if sub == "probe-places":
        return probe_places()
    if sub in ("copy", "move") and rest:
        return transfer_items(sub, rest[0], rest[1:])
    if sub == "trash":
        return trash_items(rest)
    if sub == "restore":
        return restore_trash(rest)
    if sub == "empty-trash":
        return empty_trash()
    if sub == "create-zip" and rest:
        return create_zip(rest[0], rest[1:])
    if sub == "write-state" and len(rest) >= 2:
        return write_state(rest[0], rest[1])
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
