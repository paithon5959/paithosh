#!/usr/bin/env python3
"""Paithosh Btrfs snapshot, verification, rollback, and system archive helper."""

from __future__ import annotations

import atexit
import datetime
import fcntl
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from typing import Any, NoReturn

os.environ["PATH"] = "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:" + os.environ.get("PATH", "")

LOCK_FILE = "/run/paithosh-btrfs.lock"
REGISTRY_DIR = "/var/lib/paithosh"
REGISTRY_FILE = "/var/lib/paithosh/snapshots.json"
SNAP_SUBDIR = "@paithosh-snapshots"

ETC_CANDIDATES = (
    "/etc/fstab",
    "/etc/crypttab",
    "/etc/os-release",
    "/etc/hostname",
    "/etc/hosts",
    "/etc/locale.conf",
    "/etc/vconsole.conf",
    "/etc/dnf",
    "/etc/yum.repos.d",
    "/etc/pacman.conf",
    "/etc/pacman.d",
    "/etc/systemd/system",
    "/etc/NetworkManager/system-connections",
)

ID_RE = re.compile(r"^[a-zA-Z0-9._-]+$")
SUBVOL_OPT_RE = re.compile(r"subvol=([^,]+)")
POLKIT_CMD = re.compile(
    r"(^|/)(hyprpolkitagent|polkit-gnome-authentication-agent-1|"
    r"polkit-kde-authentication-agent-1|polkit-mate-authentication-agent-1|"
    r"lxpolkit|xfce-polkit)($|[[:space:]])"
)

_top_mnt: str = ""
_lock_fd: int | None = None


def step(name: str, status: str, detail: str) -> None:
    clean = detail.replace("\r", " ").replace("\n", " ")
    print(f"STEP|{name}|{status}|{clean}", flush=True)


def result_json(payload: dict[str, Any] | str) -> None:
    if isinstance(payload, str):
        print(f"RESULT|{payload}", flush=True)
    else:
        print("RESULT|" + json.dumps(payload, ensure_ascii=False), flush=True)


def fail_json(msg: str) -> NoReturn:
    step("error", "fail", msg)
    result_json({"ok": False, "error": msg})
    sys.exit(1)


def cleanup_top() -> None:
    global _top_mnt, _lock_fd
    if _top_mnt:
        subprocess.run(["umount", _top_mnt], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
        try:
            os.rmdir(_top_mnt)
        except OSError:
            pass
        _top_mnt = ""
    if _lock_fd is not None:
        try:
            os.close(_lock_fd)
        except OSError:
            pass
        _lock_fd = None


def _on_signal(signum: int, _frame: Any) -> None:
    cleanup_top()
    sys.exit(128 + signum)


atexit.register(cleanup_top)
signal.signal(signal.SIGINT, _on_signal)
signal.signal(signal.SIGTERM, _on_signal)


def _run_out(cmd: list[str]) -> str:
    try:
        res = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, check=False)
        return res.stdout.strip()
    except OSError:
        return ""


def _read_text(path: str) -> str:
    try:
        return Path(path).read_text(encoding="utf-8", errors="replace").strip()
    except OSError:
        return ""


def validate_id(snap_id: str) -> None:
    if not ID_RE.match(snap_id):
        fail_json(f"Invalid snapshot ID: {snap_id}")


def require_root() -> None:
    if os.geteuid() != 0:
        fail_json("Root privileges required for Btrfs operation")


def _atomic_write_json(path: str, data: dict[str, Any], mode: int = 0o644) -> None:
    d = os.path.dirname(path)
    fd, tp = tempfile.mkstemp(dir=d)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(data, f, indent=2, ensure_ascii=False)
        os.chmod(tp, mode)
        os.replace(tp, path)
    except Exception:
        try:
            os.unlink(tp)
        except OSError:
            pass
        raise


def _load_registry(reg_file: str = REGISTRY_FILE) -> dict[str, Any]:
    reg: dict[str, Any] = {"snapshots": {}, "staged_rollback": None}
    if os.path.isfile(reg_file):
        try:
            with open(reg_file, "r", encoding="utf-8") as f:
                loaded = json.load(f)
            if isinstance(loaded, dict):
                if isinstance(loaded.get("snapshots"), dict):
                    reg["snapshots"] = loaded["snapshots"]
                reg["staged_rollback"] = loaded.get("staged_rollback")
        except Exception:
            pass
    return reg


def _polkit_active() -> bool:
    uid = str(os.getuid())
    try:
        r1 = subprocess.run(
            ["pgrep", "-u", uid, "-x", "hyprpolkitagent|lxpolkit|xfce-polkit"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        )
        if r1.returncode == 0:
            return True
        r2 = subprocess.run(
            ["pgrep", "-u", uid, "-f", POLKIT_CMD.pattern],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        )
        return r2.returncode == 0
    except OSError:
        return False


def detect_btrfs_env() -> dict[str, Any]:
    root_fstype = _run_out(["findmnt", "-n", "-v", "-o", "FSTYPE", "/"])
    root_source = _run_out(["findmnt", "-n", "-v", "-o", "SOURCE", "/"])
    root_fsroot = _run_out(["findmnt", "-n", "-v", "-o", "FSROOT", "/"])
    root_opts = _run_out(["findmnt", "-n", "-v", "-o", "OPTIONS", "/"])
    root_dev = root_source.split("[", 1)[0]
    root_subvol = root_fsroot.lstrip("/")
    if not root_subvol:
        m = SUBVOL_OPT_RE.search(root_opts)
        if m:
            root_subvol = m.group(1).lstrip("/")
    root_uuid = _run_out(["findmnt", "-n", "-v", "-o", "UUID", "/"])
    if not root_uuid and root_dev:
        root_uuid = _run_out(["blkid", "-s", "UUID", "-o", "value", root_dev])

    home_source = _run_out(["findmnt", "-n", "-v", "-o", "SOURCE", "/home"])
    home_fsroot = _run_out(["findmnt", "-n", "-v", "-o", "FSROOT", "/home"])
    home_mounted = subprocess.run(
        ["findmnt", "-n", "/home"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False
    ).returncode == 0
    home_separate = home_mounted and (home_source != root_source or home_fsroot != root_fsroot)

    boot_fstype = _run_out(["findmnt", "-n", "-v", "-o", "FSTYPE", "/boot"])
    boot_separate = bool(boot_fstype)

    kernel_running = os.uname().release
    vmlinuz_exists = os.path.isfile(f"/boot/vmlinuz-{kernel_running}")
    initramfs_exists = (
        os.path.isfile(f"/boot/initramfs-{kernel_running}.img")
        or os.path.isfile(f"/boot/initramfs-{kernel_running}")
    )

    boot_id = _read_text("/proc/sys/kernel/random/boot_id")

    disk_used_pct = 0
    disk_avail_bytes = 0
    df_out = _run_out(["df", "-B1", "--output=pcent,avail", "/"])
    if df_out:
        parts = df_out.splitlines()[-1].split()
        if len(parts) >= 2:
            try:
                disk_used_pct = int(parts[0].replace("%", "") or 0)
            except ValueError:
                disk_used_pct = 0
            try:
                disk_avail_bytes = int(parts[1] or 0)
            except ValueError:
                disk_avail_bytes = 0

    is_btrfs_root = root_fstype == "btrfs" and bool(root_subvol) and bool(root_uuid)

    legacy_nested_count = 0
    legacy_dir = "/.snapshots/paithosh"
    if os.path.isdir(legacy_dir):
        try:
            legacy_nested_count = sum(
                1 for e in os.scandir(legacy_dir) if e.is_dir(follow_symlinks=False)
            )
        except OSError:
            pass

    return {
        "isBtrfsRoot": is_btrfs_root,
        "rootFstype": root_fstype,
        "rootDevice": root_dev,
        "rootUuid": root_uuid,
        "rootSubvol": root_subvol,
        "homeSeparateSubvol": home_separate,
        "bootSeparate": boot_separate,
        "bootFstype": boot_fstype,
        "kernelRunning": kernel_running,
        "vmlinuzExists": vmlinuz_exists,
        "initramfsExists": initramfs_exists,
        "polkitAgentActive": _polkit_active(),
        "diskUsedPct": disk_used_pct,
        "diskAvailBytes": disk_avail_bytes,
        "legacyNestedCount": legacy_nested_count,
        "registryPath": REGISTRY_FILE,
        "snapshotTopDir": SNAP_SUBDIR,
        "_bootId": boot_id,
    }


def _public_env(env: dict[str, Any]) -> dict[str, Any]:
    return {k: v for k, v in env.items() if not k.startswith("_")}


def mount_top_level(env: dict[str, Any]) -> str:
    global _top_mnt, _lock_fd
    require_root()
    if not env["isBtrfsRoot"]:
        fail_json(
            f"Root (/) is not a named Btrfs subvolume "
            f"(fstype={env['rootFstype']}, subvol={env['rootSubvol']})"
        )
    os.makedirs("/run", exist_ok=True)
    fd = os.open(LOCK_FILE, os.O_WRONLY | os.O_CREAT, 0o644)
    deadline = time.monotonic() + 15.0
    acquired = False
    while True:
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
            acquired = True
            break
        except BlockingIOError:
            if time.monotonic() >= deadline:
                break
            time.sleep(0.1)
    if not acquired:
        os.close(fd)
        fail_json(f"Could not acquire Btrfs lock ({LOCK_FILE})")
    _lock_fd = fd
    mnt = tempfile.mkdtemp(prefix="paithosh-btrfs-top.", dir="/run")
    _top_mnt = mnt
    rc = subprocess.run(
        ["mount", "-t", "btrfs", "-o", "subvolid=5", f"UUID={env['rootUuid']}", mnt],
        check=False,
    ).returncode
    if rc != 0:
        fail_json(f"Failed to mount Btrfs top-level subvolid=5 (UUID={env['rootUuid']})")
    return mnt


def parse_btrfs_show(snap_path: str) -> dict[str, Any] | None:
    try:
        res = subprocess.run(
            ["btrfs", "subvolume", "show", snap_path],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            check=False,
        )
    except OSError:
        return None
    if res.returncode != 0:
        return None
    info: dict[str, Any] = {
        "uuid": "",
        "parentUuid": "",
        "subvolId": 0,
        "readOnly": False,
        "name": "",
    }
    for line in res.stdout.splitlines():
        if ":" not in line:
            continue
        k, v = (p.strip() for p in line.split(":", 1))
        low = k.lower()
        if low == "name":
            info["name"] = v
        elif low == "uuid":
            info["uuid"] = v
        elif low == "parent uuid":
            info["parentUuid"] = "" if v == "-" else v
        elif low == "subvolume id":
            try:
                info["subvolId"] = int(v)
            except ValueError:
                pass
        elif low == "flags":
            info["readOnly"] = "readonly" in v.lower()
    return info


def find_matched_kernels(snap_path: str, preferred_req: str = "") -> dict[str, Any]:
    mod_dirs: list[str] = []
    for base in ("usr/lib/modules", "lib/modules"):
        p = os.path.join(snap_path, base)
        if os.path.isdir(p):
            try:
                for d in os.listdir(p):
                    if os.path.isdir(os.path.join(p, d)) and d not in mod_dirs:
                        mod_dirs.append(d)
            except OSError:
                pass
    sorted_mods = sorted(mod_dirs)
    matched = [k for k in sorted_mods if os.path.isfile(f"/boot/vmlinuz-{k}")]
    chosen = ""
    if preferred_req and preferred_req in matched:
        chosen = preferred_req
    elif matched:
        chosen = matched[-1]
    return {
        "snapshotKernels": sorted_mods,
        "matchedKernels": matched,
        "preferredKernel": chosen,
    }


def _parse_flags(args: list[str], value_flags: set[str], bool_flags: set[str] | None = None) -> tuple[dict[str, str], set[str], list[str]]:
    bool_flags = bool_flags or set()
    opts: dict[str, str] = {}
    bopts: set[str] = set()
    rest: list[str] = []
    i = 0
    while i < len(args):
        a = args[i]
        if a == "--":
            rest = args[i + 1 :]
            break
        if a in value_flags:
            if i + 1 >= len(args):
                fail_json(f"Missing value for {a}")
            opts[a] = args[i + 1]
            i += 2
        elif a in bool_flags:
            bopts.add(a)
            i += 1
        else:
            fail_json(f"Unknown arg: {a}")
    return opts, bopts, rest


def _sha256_file(path: str) -> str:
    import hashlib

    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def cmd_probe(args: list[str]) -> None:
    opts, _, _ = _parse_flags(args, {"--sys-dir"})
    sys_dir = opts.get("--sys-dir", "")
    env = detect_btrfs_env()
    boot_id = env["_bootId"]
    reg = _load_registry()

    staged = reg.get("staged_rollback")
    if isinstance(staged, dict) and staged.get("boot_id") and boot_id and staged.get("boot_id") != boot_id:
        staged = None

    by_id: dict[str, dict[str, Any]] = {}

    for sid, rec in reg["snapshots"].items():
        if not isinstance(rec, dict):
            continue
        b = rec.get("btrfs") or {}
        arc = rec.get("archive") or {}
        by_id[sid] = {
            "id": sid,
            "name": arc.get("name") or f"{sid}.tar.gz",
            "path": arc.get("path") or (os.path.join(sys_dir, f"{sid}.tar.gz") if sys_dir else ""),
            "metaPath": os.path.join(sys_dir, f"{sid}.meta.json") if sys_dir else "",
            "createdAt": rec.get("created_at") or "",
            "mtime": rec.get("mtime") or 0,
            "dateText": rec.get("date_text") or "",
            "sizeBytes": int(arc.get("size_bytes") or 0),
            "reason": rec.get("reason") or "",
            "trigger": rec.get("trigger") or "manual",
            "hasBtrfsSnap": bool(b.get("created")),
            "btrfsVerified": bool(b.get("verified")),
            "btrfsUuid": b.get("uuid") or "",
            "subvolId": int(b.get("subvol_id") or 0),
            "readOnly": bool(b.get("read_only")),
            "snapshotSubvol": b.get("subvol_path") or f"{SNAP_SUBDIR}/{sid}",
            "kernel": rec.get("kernel") or "",
            "archiveSha256": arc.get("sha256") or "",
            "steps": rec.get("steps") or [],
            "isPreRollback": bool(rec.get("is_pre_rollback")),
            "etcBackedUpCount": int(rec.get("etc_backed_up_count") or 0),
            "etcSkippedCount": int(rec.get("etc_skipped_count") or 0),
        }

    if sys_dir and os.path.isdir(sys_dir):
        all_ids: set[str] = set()
        for entry in os.listdir(sys_dir):
            if entry.endswith(".meta.json"):
                all_ids.add(entry[:-10])
            elif entry.endswith(".tar.gz"):
                all_ids.add(entry[:-7])

        for sid in all_ids:
            meta_p = os.path.join(sys_dir, f"{sid}.meta.json")
            tar_p = os.path.join(sys_dir, f"{sid}.tar.gz")
            meta: dict[str, Any] = {}
            if os.path.isfile(meta_p):
                try:
                    with open(meta_p, "r", encoding="utf-8") as f:
                        loaded = json.load(f)
                    if isinstance(loaded, dict):
                        meta = loaded
                except Exception:
                    meta = {}
            st = None
            for probe_p in (tar_p, meta_p):
                if os.path.isfile(probe_p):
                    try:
                        st = os.stat(probe_p)
                        break
                    except OSError:
                        pass
            size_bytes = os.path.getsize(tar_p) if os.path.isfile(tar_p) else 0
            mtime = st.st_mtime if st else 0
            dt_text = datetime.datetime.fromtimestamp(mtime).strftime("%Y-%m-%d %H:%M") if mtime else ""

            if sid in by_id:
                item = by_id[sid]
                if os.path.isfile(tar_p):
                    item["path"] = tar_p
                    item["name"] = os.path.basename(tar_p)
                    item["sizeBytes"] = size_bytes
                if mtime and not item["mtime"]:
                    item["mtime"] = mtime
                if dt_text and not item["dateText"]:
                    item["dateText"] = dt_text
                continue

            b_meta = meta.get("btrfs") if isinstance(meta.get("btrfs"), dict) else {}
            a_meta = meta.get("archive") if isinstance(meta.get("archive"), dict) else {}
            boot_meta = meta.get("boot") if isinstance(meta.get("boot"), dict) else {}
            by_id[sid] = {
                "id": sid,
                "name": os.path.basename(tar_p) if os.path.isfile(tar_p) else sid,
                "path": tar_p if os.path.isfile(tar_p) else meta_p,
                "metaPath": meta_p if os.path.isfile(meta_p) else "",
                "createdAt": meta.get("date") or "",
                "mtime": mtime,
                "dateText": dt_text,
                "sizeBytes": size_bytes,
                "reason": meta.get("reason") or "",
                "trigger": meta.get("trigger") or "manual",
                "hasBtrfsSnap": bool(b_meta.get("created")),
                "btrfsVerified": bool(b_meta.get("verified")),
                "btrfsUuid": b_meta.get("uuid") or "",
                "subvolId": int(b_meta.get("subvol_id") or 0),
                "readOnly": bool(b_meta.get("read_only")),
                "snapshotSubvol": b_meta.get("subvol_path") or "",
                "kernel": boot_meta.get("kernel") or "",
                "archiveSha256": a_meta.get("sha256") or "",
                "steps": meta.get("steps") or [],
                "isPreRollback": False,
                "etcBackedUpCount": len(a_meta.get("etc_backed_up") or []),
                "etcSkippedCount": len(a_meta.get("etc_skipped") or []),
            }

    items = list(by_id.values())
    for it in items:
        created_at = it["createdAt"]
        if not it["dateText"] and created_at:
            try:
                it["dateText"] = datetime.datetime.fromisoformat(created_at).strftime("%Y-%m-%d %H:%M")
            except Exception:
                it["dateText"] = created_at[:16]
        if not it["mtime"] and created_at:
            try:
                it["mtime"] = datetime.datetime.fromisoformat(created_at).timestamp()
            except Exception:
                it["mtime"] = 0

    items.sort(key=lambda x: float(x.get("mtime") or 0), reverse=True)
    result_json({"ok": True, "env": _public_env(env), "stagedRollback": staged, "snapshots": items})


def _do_create(
    snap_id: str,
    reason: str,
    trigger: str,
    sys_dir: str,
    home_dir: str,
    with_btrfs: bool,
    emit_result: bool,
) -> None:
    if not snap_id:
        fail_json("Missing --id")
    if not sys_dir:
        fail_json("Missing --sys-dir")
    if not home_dir:
        fail_json("Missing --home-dir")
    validate_id(snap_id)

    env = detect_btrfs_env()
    steps: list[dict[str, str]] = []

    def add_step(st_name: str, st_status: str, st_detail: str) -> None:
        step(st_name, st_status, st_detail)
        steps.append({"step": st_name, "status": st_status, "detail": st_detail})

    btrfs_created = False
    btrfs_verified = False
    btrfs_uuid = ""
    btrfs_parent_uuid = ""
    btrfs_subvol_id = 0
    btrfs_ro = False
    snap_rel = f"{SNAP_SUBDIR}/{snap_id}"

    if with_btrfs:
        require_root()
        top_mnt = mount_top_level(env)
        os.makedirs(os.path.join(top_mnt, SNAP_SUBDIR), exist_ok=True)
        snap_full = os.path.join(top_mnt, snap_rel)
        if os.path.lexists(snap_full):
            fail_json(f"Snapshot {snap_rel} already exists")
        add_step("btrfs_mount", "ok", f"Mounted top-level Btrfs subvolid=5 ({env['rootDevice']})")

        rc = subprocess.run(
            ["btrfs", "subvolume", "snapshot", "-r", os.path.join(top_mnt, env["rootSubvol"]), snap_full],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        ).returncode
        if rc != 0:
            fail_json(f"btrfs subvolume snapshot failed for {env['rootSubvol']} -> {snap_rel}")
        btrfs_created = True

        show_info = parse_btrfs_show(snap_full)
        if show_info is None:
            fail_json(f"btrfs subvolume show verification failed on {snap_rel}")
        btrfs_uuid = show_info["uuid"]
        btrfs_parent_uuid = show_info["parentUuid"]
        btrfs_subvol_id = show_info["subvolId"]
        btrfs_ro = show_info["readOnly"]

        if not btrfs_ro:
            fail_json(f"Snapshot {snap_rel} is not marked read-only")
        if not btrfs_uuid:
            fail_json(f"Snapshot {snap_rel} has empty Btrfs UUID")
        if not os.path.isfile(os.path.join(snap_full, "etc/fstab")):
            fail_json(f"Snapshot {snap_rel} missing /etc/fstab marker")
        if not (
            os.path.isfile(os.path.join(snap_full, "usr/lib/os-release"))
            or os.path.isfile(os.path.join(snap_full, "etc/os-release"))
        ):
            fail_json(f"Snapshot {snap_rel} missing os-release marker")
        btrfs_verified = True
        add_step(
            "btrfs_snapshot",
            "ok",
            f"Verified read-only snapshot {snap_rel} (UUID {btrfs_uuid[:8]}..., ID {btrfs_subvol_id})",
        )

        if env["vmlinuzExists"]:
            add_step("boot_check", "ok", f"Matched running kernel {env['kernelRunning']} in /boot")
        else:
            add_step("boot_check", "warn", f"Running kernel {env['kernelRunning']} not found in /boot")
        cleanup_top()
    else:
        add_step("btrfs_snapshot", "warn", "Btrfs snapshot disabled — creating package & config archive only")

    os.makedirs(sys_dir, exist_ok=True)
    stage = tempfile.mkdtemp()
    arc_tmp = os.path.join(sys_dir, f"{snap_id}.tar.gz.tmp")
    arc_final = os.path.join(sys_dir, f"{snap_id}.tar.gz")
    etc_backed_up: list[str] = []
    etc_skipped: list[str] = []
    try:
        etc_stage = os.path.join(stage, "etc-files")
        os.makedirs(etc_stage, exist_ok=True)

        pkg_file = os.path.join(stage, "packages.txt")
        if shutil.which("rpm"):
            r = subprocess.run(
                ["rpm", "-qa", "--qf", "%{NAME}\t%{EVR}\t%{ARCH}\n"],
                stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, check=False,
            )
            Path(pkg_file).write_text("\n".join(sorted(r.stdout.splitlines())) + ("\n" if r.stdout else ""), encoding="utf-8")
        elif shutil.which("pacman"):
            r = subprocess.run(["pacman", "-Q"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, check=False)
            Path(pkg_file).write_text(r.stdout, encoding="utf-8")
        elif shutil.which("dpkg-query"):
            r = subprocess.run(
                ["dpkg-query", "-W", "-f=${Package}\t${Version}\t${Architecture}\n"],
                stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, check=False,
            )
            Path(pkg_file).write_text("\n".join(sorted(r.stdout.splitlines())) + ("\n" if r.stdout else ""), encoding="utf-8")

        repo_file = os.path.join(stage, "repos.txt")
        if shutil.which("dnf5"):
            r = subprocess.run(["dnf5", "repolist", "--enabled"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, check=False)
            Path(repo_file).write_text(r.stdout, encoding="utf-8")
        elif shutil.which("dnf"):
            r = subprocess.run(["dnf", "repolist"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, check=False)
            Path(repo_file).write_text(r.stdout, encoding="utf-8")
        elif os.path.isfile("/etc/pacman.conf"):
            try:
                shutil.copy2("/etc/pacman.conf", repo_file)
            except OSError:
                pass
        elif os.path.isdir("/etc/apt"):
            r = subprocess.run(
                ["grep", "-rn", "^deb", "/etc/apt/sources.list", "/etc/apt/sources.list.d/"],
                stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, check=False,
            )
            Path(repo_file).write_text(r.stdout, encoding="utf-8")

        sys_info_parts = [
            _run_out(["uname", "-a"]),
            "--- /etc/os-release ---",
            _read_text("/etc/os-release"),
            "--- /etc/fstab ---",
            _read_text("/etc/fstab"),
            "--- findmnt -t btrfs ---",
            _run_out(["findmnt", "-t", "btrfs"]),
            "--- /boot ---",
            _run_out(["ls", "-la", "/boot"]),
        ]
        Path(os.path.join(stage, "system-info.txt")).write_text("\n".join(sys_info_parts) + "\n", encoding="utf-8")

        cfg_src = os.path.join(home_dir, ".config", "paithosh")
        if os.path.isdir(cfg_src):
            subprocess.run(
                ["cp", "-a", cfg_src, os.path.join(stage, "paithosh-config")],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False,
            )

        for ep in ETC_CANDIDATES:
            if os.path.lexists(ep):
                rc = subprocess.run(
                    ["cp", "-a", "--parents", ep, etc_stage],
                    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False,
                ).returncode
                if rc == 0:
                    etc_backed_up.append(ep)
                else:
                    etc_skipped.append(f"{ep} (permission denied)")

        if os.path.isdir(os.path.join(etc_stage, "etc")):
            rc = subprocess.run(
                ["tar", "-czf", os.path.join(stage, "etc-snapshot.tar.gz"), "-C", etc_stage, "etc"],
                check=False,
            ).returncode
            if rc != 0:
                fail_json("Failed to archive /etc snapshot")
        shutil.rmtree(etc_stage, ignore_errors=True)

        rc = subprocess.run(["tar", "-czf", arc_tmp, "-C", stage, "."], check=False).returncode
        if rc != 0:
            try:
                os.unlink(arc_tmp)
            except OSError:
                pass
            fail_json(f"Failed to create system archive {arc_final}")
    finally:
        shutil.rmtree(stage, ignore_errors=True)

    arc_sha = _sha256_file(arc_tmp)
    arc_bytes = os.path.getsize(arc_tmp)
    os.replace(arc_tmp, arc_final)

    add_step(
        "sys_archive",
        "ok",
        f"Saved state archive ({len(etc_backed_up)} /etc paths, {len(etc_skipped)} skipped, sha256 {arc_sha[:12]}...)",
    )

    now_iso = datetime.datetime.now().astimezone().isoformat(timespec="seconds")
    meta_path = os.path.join(sys_dir, f"{snap_id}.meta.json")
    meta: dict[str, Any] = {
        "id": snap_id,
        "date": now_iso,
        "reason": reason,
        "trigger": trigger,
        "btrfs": {
            "created": btrfs_created,
            "verified": btrfs_verified,
            "uuid": btrfs_uuid,
            "parent_uuid": btrfs_parent_uuid,
            "subvol_id": btrfs_subvol_id,
            "read_only": btrfs_ro,
            "subvol_path": snap_rel if btrfs_created else "",
            "root_subvol": env["rootSubvol"],
            "root_uuid": env["rootUuid"],
        },
        "boot": {
            "kernel": env["kernelRunning"],
            "boot_separate": env["bootSeparate"],
            "boot_fstype": env["bootFstype"],
            "vmlinuz_exists": env["vmlinuzExists"],
        },
        "archive": {
            "name": os.path.basename(arc_final),
            "path": arc_final,
            "sha256": arc_sha,
            "size_bytes": arc_bytes,
            "etc_backed_up": etc_backed_up,
            "etc_skipped": etc_skipped,
        },
        "steps": steps,
    }
    _atomic_write_json(meta_path, meta)

    if os.geteuid() == 0 and os.path.isdir(home_dir):
        try:
            st = os.stat(home_dir)
            for p in (sys_dir, arc_final, meta_path):
                try:
                    os.chown(p, st.st_uid, st.st_gid)
                except OSError:
                    pass
        except OSError:
            pass

    if os.geteuid() == 0 and btrfs_created:
        os.makedirs(REGISTRY_DIR, exist_ok=True)
        reg = _load_registry()
        reg["snapshots"][snap_id] = {
            "id": snap_id,
            "created_at": meta["date"],
            "mtime": time.time(),
            "reason": meta["reason"],
            "trigger": meta["trigger"],
            "kernel": meta["boot"]["kernel"],
            "btrfs": meta["btrfs"],
            "archive": {
                "name": meta["archive"]["name"],
                "path": meta["archive"]["path"],
                "sha256": meta["archive"]["sha256"],
                "size_bytes": meta["archive"]["size_bytes"],
            },
            "etc_backed_up_count": len(etc_backed_up),
            "etc_skipped_count": len(etc_skipped),
            "steps": steps,
            "is_pre_rollback": False,
        }
        _atomic_write_json(REGISTRY_FILE, reg)

    if emit_result:
        result_json({
            "ok": True,
            "id": snap_id,
            "btrfsCreated": btrfs_created,
            "btrfsVerified": btrfs_verified,
            "btrfsUuid": btrfs_uuid,
            "archivePath": arc_final,
            "archiveSha256": arc_sha,
            "steps": steps,
        })


def cmd_create(args: list[str]) -> None:
    opts, bopts, _ = _parse_flags(
        args,
        {"--id", "--reason", "--trigger", "--sys-dir", "--home-dir", "--with-btrfs"},
        {"--no-result"},
    )
    _do_create(
        snap_id=opts.get("--id", ""),
        reason=opts.get("--reason", "Manual system backup"),
        trigger=opts.get("--trigger", "manual"),
        sys_dir=opts.get("--sys-dir", ""),
        home_dir=opts.get("--home-dir", ""),
        with_btrfs=opts.get("--with-btrfs", "1") == "1",
        emit_result="--no-result" not in bopts,
    )


def cmd_pre_update(args: list[str]) -> None:
    opts, _, pkgs = _parse_flags(
        args,
        {"--id", "--reason", "--sys-dir", "--home-dir", "--with-btrfs", "--tool", "--all", "--beta", "--ignore"},
    )
    require_root()
    snap_id = opts.get("--id", "")
    reason = opts.get("--reason", "Pre-update snapshot")
    sys_dir = opts.get("--sys-dir", "")
    home_dir = opts.get("--home-dir", "")
    with_btrfs = opts.get("--with-btrfs", "1") == "1"
    tool = opts.get("--tool", "")
    all_pkgs = opts.get("--all", "1") == "1"
    beta = opts.get("--beta", "0")
    ignore_pkgs = opts.get("--ignore", "")

    if not tool:
        fail_json("Missing --tool")
    if not all_pkgs and not pkgs and tool != "pacman":
        fail_json("No packages specified for upgrade")

    try:
        _do_create(snap_id, reason, "pre-update", sys_dir, home_dir, with_btrfs, emit_result=False)
    except SystemExit:
        fail_json("Pre-update snapshot failed; package upgrade aborted for system safety")

    step("pkg_upgrade", "info", f"Running {tool} package upgrade...")
    rc = 0
    if tool in ("dnf5", "dnf"):
        helper = os.path.join(os.path.dirname(os.path.abspath(__file__)), "paithosh-dnf-upgrade.py")
        if os.path.isfile(helper):
            cmd = [sys.executable, helper, "--tool", tool, "--all", "1" if all_pkgs else "0", "--beta", beta]
            if not all_pkgs:
                cmd += ["--"] + pkgs
            rc = subprocess.run(cmd, check=False).returncode
        else:
            flags = ["--refresh"]
            if beta == "1":
                flags.append("--enablerepo=updates-testing")
            cmd = [tool, "upgrade", "-y"] + flags
            if not all_pkgs:
                cmd += ["--"] + pkgs
            rc = subprocess.run(cmd, check=False).returncode
    elif tool == "pacman":
        cmd = ["pacman", "-Syu", "--noconfirm"]
        if ignore_pkgs:
            cmd += ["--ignore", ignore_pkgs]
        rc = subprocess.run(cmd, check=False).returncode
    elif tool == "apt":
        apt_env = dict(os.environ, DEBIAN_FRONTEND="noninteractive")
        rc = subprocess.run(["apt-get", "update"], env=apt_env, check=False).returncode
        if rc == 0:
            if all_pkgs:
                rc = subprocess.run(["apt-get", "upgrade", "-y"], env=apt_env, check=False).returncode
            else:
                rc = subprocess.run(["apt-get", "install", "-y", "--only-upgrade", "--"] + pkgs, env=apt_env, check=False).returncode
    else:
        fail_json(f"Unsupported package tool: {tool}")

    if rc != 0:
        step("pkg_upgrade", "fail", f"{tool} upgrade failed (exit {rc})")
        result_json({
            "ok": False,
            "id": snap_id,
            "error": f"Package upgrade failed (exit {rc}). Snapshot {snap_id} is preserved for rollback.",
        })
        sys.exit(rc)

    step("pkg_upgrade", "ok", "Packages upgraded cleanly")
    result_json({"ok": True, "id": snap_id})


def _run_verify_internal(snap_id: str, sys_dir: str, env: dict[str, Any]) -> tuple[bool, str, dict[str, Any], str]:
    validate_id(snap_id)
    top_mnt = mount_top_level(env)

    snap_path = os.path.join(top_mnt, SNAP_SUBDIR, snap_id)
    checks: list[dict[str, str]] = []
    can_rb = True
    btrfs_uuid = ""
    subvol_id = 0
    read_only = False
    matched_kernels: list[str] = []
    preferred_kernel = ""
    archive_sha_ok: bool | None = None

    def add_chk(name: str, status: str, detail: str) -> None:
        checks.append({"name": name, "status": status, "detail": detail})

    if not os.path.isdir(snap_path):
        add_chk("Snapshot subvolume", "fail", f"Not found at {SNAP_SUBDIR}/{snap_id}")
        can_rb = False
    else:
        show_info = parse_btrfs_show(snap_path)
        if show_info is not None:
            btrfs_uuid = show_info["uuid"]
            subvol_id = show_info["subvolId"]
            read_only = show_info["readOnly"]
            add_chk("Btrfs subvolume", "ok", f"UUID {btrfs_uuid[:8]}... (ID {subvol_id})")
        else:
            add_chk("Btrfs subvolume", "fail", "Not a valid Btrfs subvolume")
            can_rb = False

        reg_uuid = ""
        rec_kernel = ""
        if os.path.isfile(REGISTRY_FILE):
            reg = _load_registry()
            rec = reg["snapshots"].get(snap_id)
            if isinstance(rec, dict):
                reg_uuid = str((rec.get("btrfs") or {}).get("uuid") or "")
                rec_kernel = str(rec.get("kernel") or "")
        if reg_uuid:
            if reg_uuid == btrfs_uuid:
                add_chk("Registry UUID match", "ok", f"Matches {REGISTRY_FILE}")
            else:
                add_chk("Registry UUID match", "fail", f"Mismatch: live {btrfs_uuid} vs registry {reg_uuid}")
                can_rb = False

        if read_only:
            add_chk("Read-only flag", "ok", "Snapshot is immutable (readonly)")
        else:
            add_chk("Read-only flag", "warn", "Subvolume is writable (e.g. pre-rollback backup)")

        if os.path.isfile(os.path.join(snap_path, "etc/fstab")) and (
            os.path.isfile(os.path.join(snap_path, "usr/lib/os-release"))
            or os.path.isfile(os.path.join(snap_path, "etc/os-release"))
        ):
            add_chk("Root filesystem markers", "ok", "/etc/fstab and os-release present")
        else:
            add_chk("Root filesystem markers", "fail", "Missing /etc/fstab or os-release inside snapshot")
            can_rb = False

        k_info = find_matched_kernels(snap_path, rec_kernel)
        matched_kernels = k_info["matchedKernels"]
        preferred_kernel = k_info["preferredKernel"]
        if preferred_kernel:
            add_chk("/boot kernel compatibility", "ok", f"Kernel {preferred_kernel} present in both snapshot & /boot")
        else:
            add_chk(
                "/boot kernel compatibility",
                "fail",
                "No snapshot kernel exists in /boot/vmlinuz-* — rollback blocked to prevent unbootable system",
            )
            can_rb = False

    if env["homeSeparateSubvol"]:
        add_chk("/home preservation", "ok", "/home is separate subvolume — user files untouched by rollback")
    else:
        add_chk("/home preservation", "warn", "/home is not a separate mount")

    if sys_dir:
        tar_p = os.path.join(sys_dir, f"{snap_id}.tar.gz")
        meta_p = os.path.join(sys_dir, f"{snap_id}.meta.json")
        if os.path.isfile(tar_p) and os.path.isfile(meta_p):
            exp_sha = ""
            try:
                with open(meta_p, "r", encoding="utf-8") as f:
                    meta = json.load(f)
                exp_sha = str((meta.get("archive") or {}).get("sha256") or "")
            except Exception:
                pass
            got_sha = _sha256_file(tar_p)
            if exp_sha:
                if exp_sha == got_sha:
                    archive_sha_ok = True
                    add_chk("State archive SHA-256", "ok", f"Verified ({got_sha[:12]}...)")
                else:
                    archive_sha_ok = False
                    add_chk("State archive SHA-256", "warn", "Archive checksum mismatch")

    payload = {
        "ok": can_rb,
        "canRollback": can_rb,
        "id": snap_id,
        "btrfsUuid": btrfs_uuid,
        "subvolId": subvol_id,
        "readOnly": read_only,
        "matchedKernels": matched_kernels,
        "preferredKernel": preferred_kernel,
        "bootKernelOk": preferred_kernel != "",
        "archiveShaOk": archive_sha_ok,
        "homeSeparate": env["homeSeparateSubvol"],
        "checks": checks,
    }
    return can_rb, preferred_kernel, payload, top_mnt


def cmd_verify(args: list[str]) -> None:
    opts, _, _ = _parse_flags(args, {"--id", "--sys-dir"})
    snap_id = opts.get("--id", "")
    sys_dir = opts.get("--sys-dir", "")
    if not snap_id:
        fail_json("Missing --id")
    require_root()
    env = detect_btrfs_env()
    can_rb, _, payload, _ = _run_verify_internal(snap_id, sys_dir, env)
    result_json(payload)
    sys.exit(0 if can_rb else 1)


def cmd_rollback(args: list[str]) -> None:
    opts, _, _ = _parse_flags(args, {"--id", "--sys-dir"})
    snap_id = opts.get("--id", "")
    sys_dir = opts.get("--sys-dir", "")
    if not snap_id:
        fail_json("Missing --id")
    require_root()
    validate_id(snap_id)
    env = detect_btrfs_env()
    boot_id = env["_bootId"]

    if os.path.isfile(REGISTRY_FILE):
        reg = _load_registry()
        sr = reg.get("staged_rollback")
        if isinstance(sr, dict) and (not sr.get("boot_id") or sr.get("boot_id") == boot_id):
            target = sr.get("target_id", "")
            if target:
                fail_json(f"A rollback to {target} is already staged for next boot. Reboot or undo it first.")

    can_rb, preferred_kernel, payload, top_mnt = _run_verify_internal(snap_id, sys_dir, env)
    if not can_rb:
        result_json(payload)
        sys.exit(1)

    snap_path = os.path.join(top_mnt, SNAP_SUBDIR, snap_id)
    staging_path = os.path.join(top_mnt, f"@paithosh-staging-{snap_id}")
    if os.path.lexists(staging_path):
        rc = subprocess.run(
            ["btrfs", "subvolume", "delete", staging_path],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False,
        ).returncode
        if rc != 0:
            fail_json(f"Stale staging subvolume exists at @paithosh-staging-{snap_id}")

    step("rollback_clone", "info", f"Creating writable root clone from {SNAP_SUBDIR}/{snap_id}...")
    rc = subprocess.run(
        ["btrfs", "subvolume", "snapshot", snap_path, staging_path],
        stdout=subprocess.DEVNULL, check=False,
    ).returncode
    if rc != 0:
        fail_json("Failed to clone snapshot for rollback")
    if not os.path.isfile(os.path.join(staging_path, "etc/fstab")):
        subprocess.run(["btrfs", "subvolume", "delete", staging_path], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
        fail_json("Cloned root failed /etc/fstab check")

    stamp = datetime.datetime.now().strftime("%Y-%m-%d_%H-%M-%S")
    prev_name = f"pre-rollback-{stamp}"
    if os.path.lexists(os.path.join(top_mnt, SNAP_SUBDIR, prev_name)):
        prev_name = f"pre-rollback-{stamp}-{os.getpid()}"
    prev_rel = f"{SNAP_SUBDIR}/{prev_name}"
    active_path = os.path.join(top_mnt, env["rootSubvol"])
    prev_path = os.path.join(top_mnt, prev_rel)

    step("rollback_swap", "info", f"Swapping subvol={env['rootSubvol']} (keeping previous root at {prev_rel})...")
    try:
        os.rename(active_path, prev_path)
    except OSError:
        subprocess.run(["btrfs", "subvolume", "delete", staging_path], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
        fail_json(f"Failed to move active subvol={env['rootSubvol']} aside")
    try:
        os.rename(staging_path, active_path)
    except OSError:
        try:
            os.rename(prev_path, active_path)
        except OSError:
            pass
        fail_json("Failed to activate staged root; restored original subvolume")

    prev_default_kernel = ""
    if shutil.which("grubby") and preferred_kernel and os.path.isfile(f"/boot/vmlinuz-{preferred_kernel}"):
        prev_default_kernel = _run_out(["grubby", "--default-kernel"])
        target_k = f"/boot/vmlinuz-{preferred_kernel}"
        if prev_default_kernel != target_k:
            rc = subprocess.run(
                ["grubby", "--set-default", target_k],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False,
            ).returncode
            if rc == 0:
                step("boot_kernel", "ok", f"Set /boot default kernel to {preferred_kernel}")
            else:
                step("boot_kernel", "warn", "Could not update default kernel via grubby; verify GRUB selection on boot")
        else:
            step("boot_kernel", "ok", f"Default /boot kernel already matches {preferred_kernel}")

    prev_show = parse_btrfs_show(prev_path)
    prev_uuid = prev_show["uuid"] if prev_show else ""
    prev_sid = prev_show["subvolId"] if prev_show else 0

    os.makedirs(REGISTRY_DIR, exist_ok=True)
    reg = _load_registry()
    now_iso = datetime.datetime.now().astimezone().isoformat(timespec="seconds")
    reg["snapshots"][prev_name] = {
        "id": prev_name,
        "created_at": now_iso,
        "mtime": time.time(),
        "reason": f"Previous root preserved before rollback to {snap_id}",
        "trigger": "pre-rollback",
        "kernel": env["kernelRunning"],
        "btrfs": {
            "created": True,
            "verified": True,
            "uuid": prev_uuid,
            "parent_uuid": "",
            "subvol_id": prev_sid,
            "read_only": False,
            "subvol_path": prev_rel,
            "root_subvol": env["rootSubvol"],
            "root_uuid": "",
        },
        "archive": {"name": prev_name, "path": "", "sha256": "", "size_bytes": 0},
        "etc_backed_up_count": 0,
        "etc_skipped_count": 0,
        "steps": [],
        "is_pre_rollback": True,
    }
    staged = {
        "target_id": snap_id,
        "prev_name": prev_name,
        "prev_subvol": prev_rel,
        "staged_at": now_iso,
        "preferred_kernel": preferred_kernel,
        "prev_default_kernel": prev_default_kernel,
        "boot_id": boot_id,
        "root_subvol": env["rootSubvol"],
    }
    reg["staged_rollback"] = staged
    _atomic_write_json(REGISTRY_FILE, reg)

    step("rollback_staged", "ok", f"Rollback staged to {snap_id}. /home untouched. Reboot to activate.")
    result_json({"ok": True, "stagedRollback": staged})


def cmd_undo_rollback(_args: list[str]) -> None:
    require_root()
    env = detect_btrfs_env()
    boot_id = env["_bootId"]
    if not os.path.isfile(REGISTRY_FILE):
        fail_json("No staged rollback record found")

    reg = _load_registry()
    sr = reg.get("staged_rollback")
    if not isinstance(sr, dict):
        fail_json("No active staged rollback found")
    if sr.get("boot_id") and sr.get("boot_id") != boot_id:
        fail_json("System has already rebooted since rollback was staged; undo is only available before reboot")

    prev_subvol = str(sr.get("prev_subvol") or "")
    prev_name = str(sr.get("prev_name") or "")
    prev_def_k = str(sr.get("prev_default_kernel") or "")

    top_mnt = mount_top_level(env)
    prev_path = os.path.join(top_mnt, prev_subvol)
    if not os.path.isdir(prev_path):
        fail_json(f"Previous root subvolume {prev_subvol} is missing")

    active_path = os.path.join(top_mnt, env["rootSubvol"])
    tmp_undo = os.path.join(top_mnt, f"@paithosh-undo-{int(time.time())}-{os.getpid()}")
    try:
        os.rename(active_path, tmp_undo)
    except OSError:
        fail_json("Failed to move staged root aside")
    try:
        os.rename(prev_path, active_path)
    except OSError:
        try:
            os.rename(tmp_undo, active_path)
        except OSError:
            pass
        fail_json("Failed to restore previous root subvolume")
    subprocess.run(["btrfs", "subvolume", "delete", tmp_undo], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)

    if prev_def_k and os.path.isfile(prev_def_k) and shutil.which("grubby"):
        subprocess.run(["grubby", "--set-default", prev_def_k], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)

    reg["staged_rollback"] = None
    if prev_name and isinstance(reg.get("snapshots"), dict):
        reg["snapshots"].pop(prev_name, None)
    _atomic_write_json(REGISTRY_FILE, reg)

    step("undo_rollback", "ok", "Staged rollback undone; original root restored")
    result_json({"ok": True})


def cmd_delete(args: list[str]) -> None:
    opts, _, _ = _parse_flags(args, {"--id", "--sys-dir", "--has-btrfs"})
    snap_id = opts.get("--id", "")
    sys_dir = opts.get("--sys-dir", "")
    has_btrfs = opts.get("--has-btrfs", "0") == "1"
    if not snap_id:
        fail_json("Missing --id")
    validate_id(snap_id)
    env = detect_btrfs_env()
    boot_id = env["_bootId"]

    if os.path.isfile(REGISTRY_FILE):
        reg = _load_registry()
        sr = reg.get("staged_rollback")
        if isinstance(sr, dict) and (not sr.get("boot_id") or sr.get("boot_id") == boot_id):
            if sr.get("target_id") == snap_id or sr.get("prev_name") == snap_id:
                fail_json(f"Cannot delete snapshot {snap_id} while it is part of a staged rollback")
        if snap_id in (reg.get("snapshots") or {}):
            has_btrfs = True

    if has_btrfs:
        require_root()
        top_mnt = mount_top_level(env)
        snap_path = os.path.join(top_mnt, SNAP_SUBDIR, snap_id)
        if os.path.isdir(snap_path):
            rc = subprocess.run(
                ["btrfs", "subvolume", "delete", snap_path],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False,
            ).returncode
            if rc != 0:
                fail_json(f"Failed to delete Btrfs subvolume {SNAP_SUBDIR}/{snap_id}; archive preserved")
            step("btrfs_delete", "ok", f"Deleted Btrfs subvolume {SNAP_SUBDIR}/{snap_id}")
        if os.path.isfile(REGISTRY_FILE):
            reg = _load_registry()
            if isinstance(reg.get("snapshots"), dict):
                reg["snapshots"].pop(snap_id, None)
            _atomic_write_json(REGISTRY_FILE, reg)
        cleanup_top()

    if sys_dir:
        for ext in (".tar.gz", ".meta.json"):
            p = os.path.join(sys_dir, f"{snap_id}{ext}")
            try:
                os.unlink(p)
            except FileNotFoundError:
                pass
    step("delete_done", "ok", f"Deleted system backup {snap_id}")
    result_json({"ok": True, "id": snap_id})


def main() -> None:
    if len(sys.argv) < 2:
        fail_json("Usage: paithosh-btrfs.py <probe|create|pre-update|verify|rollback|undo-rollback|delete> ...")
    subcmd = sys.argv[1]
    rest = sys.argv[2:]
    dispatch = {
        "probe": cmd_probe,
        "create": cmd_create,
        "pre-update": cmd_pre_update,
        "verify": cmd_verify,
        "rollback": cmd_rollback,
        "undo-rollback": cmd_undo_rollback,
        "delete": cmd_delete,
    }
    fn = dispatch.get(subcmd)
    if fn is None:
        fail_json(f"Unknown subcommand: {subcmd}")
    fn(rest)


if __name__ == "__main__":
    main()
