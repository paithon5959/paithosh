#!/usr/bin/env python3
"""Shared crate fingerprinting, manifest resolution, and prebuilt binary installer.

Used by both GitHub Actions (.github/workflows/build-binaries.yml) and client
scripts (build-native.sh, update-shell.sh, apply.sh, PackageService.qml) so
fingerprints, manifest schema, and SHA256 verification stay in one place.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import platform
import re
import stat
import subprocess
import sys
import tempfile
import urllib.error
import urllib.request
from pathlib import Path

CRATE_SPECS: dict[str, dict[str, object]] = {
    "paithosh": {
        "crate_rel": "backend",
        "bin_name": "paithosh",
        "display": "core backend",
        "extra_files": ["shell/commands.json"],
    },
    "paisho": {
        "crate_rel": "paisho",
        "bin_name": "paisho",
        "display": "session supervisor",
        "extra_files": ["paisho/blackspace/alert-9note.wav"],
    },
    "paisho-compositor": {
        "crate_rel": "paisho/compositor",
        "bin_name": "paisho-compositor",
        "display": "Blackspace compositor",
        "extra_files": [],
    },
    "installer": {
        "crate_rel": "installer/gui",
        "bin_name": "paithosh-installer",
        "display": "GUI installer",
        "extra_files": [],
    },
}

EXIT_NON_GITHUB = 3
EXIT_NOT_FOUND = 4
EXIT_UNSUPPORTED_ARCH = 20
EXIT_FINGERPRINT_MISMATCH = 21


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        while True:
            chunk = f.read(65536)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest()


def compute_source_fingerprint(repo_root: Path, crate_key: str) -> str:
    spec = CRATE_SPECS[crate_key]
    crate_rel = str(spec["crate_rel"])
    crate_dir = repo_root / crate_rel
    h = hashlib.sha256()
    h.update(f"crate:{crate_rel}\n".encode("utf-8"))

    for fn in ("Cargo.toml", "Cargo.lock"):
        p = crate_dir / fn
        if p.is_file():
            h.update(f"FILE:{fn}\n".encode("utf-8"))
            with p.open("rb") as f:
                while True:
                    chunk = f.read(65536)
                    if not chunk:
                        break
                    h.update(chunk)
            h.update(b"\n")
        else:
            h.update(f"MISSING:{fn}\n".encode("utf-8"))

    src_dir = crate_dir / "src"
    rel_files: list[tuple[str, Path]] = []
    if src_dir.is_dir():
        for base, dirs, files in os.walk(src_dir):
            dirs.sort()
            for fn in sorted(files):
                full = Path(base) / fn
                if full.is_file():
                    rel = os.path.relpath(full, crate_dir).replace(os.sep, "/")
                    rel_files.append((rel, full))
    rel_files.sort(key=lambda item: item[0])
    for rel, full in rel_files:
        h.update(f"SRC:{rel}\n".encode("utf-8"))
        with full.open("rb") as f:
            while True:
                chunk = f.read(65536)
                if not chunk:
                    break
                h.update(chunk)
        h.update(b"\n")

    for extra_rel in sorted(spec["extra_files"]):  # type: ignore[arg-type]
        ep = repo_root / str(extra_rel)
        if ep.is_file():
            h.update(f"EXTRA:{extra_rel}\n".encode("utf-8"))
            with ep.open("rb") as f:
                while True:
                    chunk = f.read(65536)
                    if not chunk:
                        break
                    h.update(chunk)
            h.update(b"\n")
        else:
            h.update(f"MISSING_EXTRA:{extra_rel}\n".encode("utf-8"))

    return h.hexdigest()


def _git_output(repo_root: Path, *args: str) -> str:
    try:
        r = subprocess.run(
            ["git", "-C", str(repo_root), *args],
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
            timeout=5,
        )
        return r.stdout.strip() if r.returncode == 0 else ""
    except Exception:
        return ""


def resolve_release_base_url(repo_root: Path, remote_override: str = "") -> str | None:
    env_base = (os.environ.get("PAITHOSH_RELEASE_BASE_URL") or "").strip()
    if env_base:
        return env_base.rstrip("/")

    remote = remote_override.strip()
    if not remote:
        branch = _git_output(repo_root, "symbolic-ref", "--short", "HEAD")
        if branch:
            remote = _git_output(repo_root, "config", f"branch.{branch}.remote")
    if not remote or not _git_output(repo_root, "remote", "get-url", remote):
        if _git_output(repo_root, "remote", "get-url", "origin"):
            remote = "origin"
        else:
            remotes = _git_output(repo_root, "remote").splitlines()
            remote = remotes[0].strip() if remotes else ""

    if not remote:
        return None
    raw_url = _git_output(repo_root, "remote", "get-url", remote)
    m = re.search(r"github\.com[:/]([^/]+/[^/]+?)(?:\.git)?/?$", raw_url)
    if not m:
        return None
    return f"https://github.com/{m.group(1)}"


def manifest_url_for(base_url: str, stream: str) -> str:
    base = base_url.rstrip("/")
    if stream == "release":
        return f"{base}/releases/latest/download/manifest.json"
    return f"{base}/releases/download/nightly/manifest.json"


def validate_manifest(data: object) -> dict[str, object]:
    if not isinstance(data, dict):
        raise ValueError("manifest root must be a JSON object")
    if data.get("schema") != 1:
        raise ValueError(f"unsupported manifest schema: {data.get('schema')!r}")
    commit = str(data.get("commit") or "").strip()
    if not re.fullmatch(r"[0-9a-fA-F]{40}", commit):
        raise ValueError(f"invalid manifest commit SHA: {commit!r}")
    tag = str(data.get("tag") or "").strip()
    if not tag:
        raise ValueError("manifest missing tag")
    bins = data.get("binaries")
    if not isinstance(bins, dict) or "paithosh" not in bins:
        raise ValueError("manifest missing binaries.paithosh")
    for k, entry in bins.items():
        if not isinstance(entry, dict):
            raise ValueError(f"invalid binary entry for {k}")
        for req in ("url", "sha256", "source_fingerprint"):
            if not str(entry.get(req) or "").strip():
                raise ValueError(f"manifest binary {k} missing {req}")
    return data


def fetch_manifest(url: str, timeout: float = 12.0) -> dict[str, object]:
    req = urllib.request.Request(
        url,
        headers={
            "Accept": "application/json",
            "User-Agent": "paithosh-updater/1",
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            raw = resp.read().decode("utf-8")
    except urllib.error.HTTPError as exc:
        if exc.code == 404:
            raise FileNotFoundError(f"HTTP 404 fetching {url}") from exc
        raise RuntimeError(f"HTTP {exc.code} fetching manifest from {url}") from exc
    except urllib.error.URLError as exc:
        if isinstance(exc.reason, FileNotFoundError):
            raise FileNotFoundError(str(exc.reason)) from exc
        raise RuntimeError(f"Failed to fetch manifest from {url}: {exc.reason}") from exc
    except OSError as exc:
        if isinstance(exc, FileNotFoundError):
            raise
        raise RuntimeError(f"Failed to fetch manifest from {url}: {exc}") from exc

    try:
        parsed = json.loads(raw)
    except json.JSONDecodeError as exc:
        raise RuntimeError(f"Invalid JSON in manifest from {url}: {exc}") from exc
    return validate_manifest(parsed)


def bin_runs_ok(path: Path) -> bool:
    if not path.is_file() or not os.access(path, os.X_OK) or path.stat().st_size == 0:
        return False
    try:
        r = subprocess.run(
            [str(path), "--help"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=5,
        )
        return r.returncode == 0
    except Exception:
        return False


def ensure_local_symlink(bin_path: Path, bin_name: str) -> None:
    if bin_name == "paithosh-installer":
        return
    home_dir = Path(os.environ.get("HOME") or "/tmp")
    local_bin = home_dir / ".local" / "bin"
    local_bin.mkdir(parents=True, exist_ok=True)
    link = local_bin / bin_name
    tmp_link = local_bin / f".{bin_name}.tmp.{os.getpid()}"
    try:
        if tmp_link.is_symlink() or tmp_link.exists():
            tmp_link.unlink()
        os.symlink(str(bin_path), str(tmp_link))
        os.replace(str(tmp_link), str(link))
    finally:
        if tmp_link.is_symlink() or tmp_link.exists():
            try:
                tmp_link.unlink()
            except OSError:
                pass


def write_prebuilt_stamp(bin_path: Path, source_fp: str) -> None:
    stamp_path = bin_path.parent / ".paithosh-build-stamp"
    tmp_stamp = bin_path.parent / f".paithosh-build-stamp.tmp.{os.getpid()}"
    tmp_stamp.write_text(f"prebuilt:{source_fp}\n", encoding="utf-8")
    os.replace(str(tmp_stamp), str(stamp_path))


def download_to_file(url: str, dst: Path, timeout: float = 60.0) -> None:
    req = urllib.request.Request(
        url,
        headers={"User-Agent": "paithosh-updater/1"},
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp, dst.open("wb") as out:
        while True:
            chunk = resp.read(65536)
            if not chunk:
                break
            out.write(chunk)


def cmd_fingerprint(args: argparse.Namespace) -> int:
    repo_root = Path(args.repo).resolve()
    if args.crate:
        if args.crate not in CRATE_SPECS:
            print(f"error: unknown crate '{args.crate}'", file=sys.stderr)
            return 2
        print(compute_source_fingerprint(repo_root, args.crate))
        return 0
    out: dict[str, str] = {}
    for key in ("paithosh", "paisho", "paisho-compositor", "installer"):
        crate_dir = repo_root / str(CRATE_SPECS[key]["crate_rel"])
        if (crate_dir / "Cargo.toml").is_file():
            out[key] = compute_source_fingerprint(repo_root, key)
    print(json.dumps(out, sort_keys=True))
    return 0


def cmd_manifest(args: argparse.Namespace) -> int:
    repo_root = Path(args.repo).resolve()
    stream = "release" if str(args.stream).lower() == "release" else "main"
    base_url = resolve_release_base_url(repo_root, args.remote or "")
    if not base_url:
        return EXIT_NON_GITHUB

    url = manifest_url_for(base_url, stream)
    timeout = float(os.environ.get("PAITHOSH_MANIFEST_TIMEOUT", "12"))
    try:
        data = fetch_manifest(url, timeout=timeout)
    except FileNotFoundError as exc:
        print(f"error: No published {stream} build manifest yet ({exc})", file=sys.stderr)
        return EXIT_NOT_FOUND
    except Exception as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1

    if args.out:
        out_path = Path(args.out)
        out_path.parent.mkdir(parents=True, exist_ok=True)
        tmp = out_path.with_suffix(out_path.suffix + f".tmp.{os.getpid()}")
        tmp.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
        os.replace(str(tmp), str(out_path))

    if args.kv:
        print(f"MANIFEST_STREAM={data.get('stream', stream)}")
        print(f"MANIFEST_TAG={data.get('tag', '')}")
        print(f"MANIFEST_COMMIT={data.get('commit', '')}")
        if args.with_changelog:
            changelog = str(data.get("changelog") or "").strip()
            if changelog:
                for ln in changelog.splitlines():
                    print(f"CHANGELOG={ln}")
    else:
        print(json.dumps(data))
    return 0


def _target_keys(repo_root: Path, target: str) -> list[str]:
    if target == "paithosh":
        raw = ["paithosh"]
    elif target == "paisho":
        raw = ["paisho", "paisho-compositor"]
    else:
        raw = ["paithosh", "paisho", "paisho-compositor"]
    return [k for k in raw if (repo_root / str(CRATE_SPECS[k]["crate_rel"]) / "Cargo.toml").is_file()]


def cmd_install(args: argparse.Namespace) -> int:
    repo_root = Path(args.repo).resolve()
    stream = "release" if str(args.stream).lower() == "release" else "main"

    sys_name = (os.environ.get("PAITHOSH_MOCK_OS_NAME") or platform.system()).strip()
    machine = (os.environ.get("PAITHOSH_MOCK_ARCH") or platform.machine()).strip().lower()
    if sys_name != "Linux" or machine not in ("x86_64", "amd64"):
        print(
            f"error: No prebuilt binaries for {sys_name}/{machine} (only Linux x86_64 is prebuilt)",
            file=sys.stderr,
        )
        return EXIT_UNSUPPORTED_ARCH

    keys = _target_keys(repo_root, args.target)
    if not keys:
        return 0

    if args.manifest:
        try:
            data = validate_manifest(json.loads(Path(args.manifest).read_text(encoding="utf-8")))
        except Exception as exc:
            print(f"error: Invalid manifest file {args.manifest}: {exc}", file=sys.stderr)
            return 1
    else:
        base_url = resolve_release_base_url(repo_root, args.remote or "")
        if not base_url:
            return EXIT_NON_GITHUB
        url = manifest_url_for(base_url, stream)
        timeout = float(os.environ.get("PAITHOSH_MANIFEST_TIMEOUT", "12"))
        try:
            data = fetch_manifest(url, timeout=timeout)
        except FileNotFoundError as exc:
            print(f"error: No published {stream} build manifest yet ({exc})", file=sys.stderr)
            return EXIT_NOT_FOUND
        except Exception as exc:
            print(f"error: {exc}", file=sys.stderr)
            return 1

    bins_map = data["binaries"]
    assert isinstance(bins_map, dict)

    # Validate all target fingerprints before mutating any binary on disk
    local_fps: dict[str, str] = {}
    for key in keys:
        if key not in bins_map:
            print(f"error: Manifest does not include binary '{key}'", file=sys.stderr)
            return 1
        local_fp = compute_source_fingerprint(repo_root, key)
        manifest_fp = str(bins_map[key].get("source_fingerprint") or "").strip()
        if manifest_fp != local_fp:
            print(
                f"error: Prebuilt '{key}' fingerprint mismatch (local source differs from published {stream} manifest)",
                file=sys.stderr,
            )
            return EXIT_FINGERPRINT_MISMATCH
        local_fps[key] = local_fp

    s_pct, e_pct = 0, 0
    has_stage = False
    if args.stage_range and ":" in args.stage_range:
        parts = args.stage_range.split(":", 1)
        try:
            s_pct = int(parts[0])
            e_pct = int(parts[1])
            has_stage = True
        except ValueError:
            has_stage = False

    dl_timeout = float(os.environ.get("PAITHOSH_DOWNLOAD_TIMEOUT", "90"))
    total = len(keys)
    for idx, key in enumerate(keys):
        spec = CRATE_SPECS[key]
        crate_rel = str(spec["crate_rel"])
        bin_name = str(spec["bin_name"])
        display = str(spec["display"])
        entry = bins_map[key]
        want_sha = str(entry["sha256"]).strip().lower()
        dl_url = str(entry["url"]).strip()
        local_fp = local_fps[key]

        rel_dir = repo_root / crate_rel / "target" / "release"
        bin_path = rel_dir / bin_name

        cur_pct = s_pct + ((e_pct - s_pct) * idx // max(1, total)) if has_stage else 0
        next_pct = s_pct + ((e_pct - s_pct) * (idx + 1) // max(1, total)) if has_stage else 0

        if not args.force and bin_path.is_file() and os.access(bin_path, os.X_OK):
            try:
                if sha256_file(bin_path).lower() == want_sha and bin_runs_ok(bin_path):
                    write_prebuilt_stamp(bin_path, local_fp)
                    ensure_local_symlink(bin_path, bin_name)
                    if not args.quiet_ok:
                        print(f"[paithosh] {bin_name} prebuilt binary is up to date ({bin_path})", flush=True)
                    if has_stage:
                        print(f"STAGE|{next_pct}|{display} ready", flush=True)
                    continue
            except OSError:
                pass

        rel_dir.mkdir(parents=True, exist_ok=True)
        if not os.access(rel_dir, os.W_OK):
            print(
                f"error: {rel_dir} is not writable (likely root-owned from sudo install); run: sudo chown -R \"$USER:\" \"{rel_dir.parent}\"",
                file=sys.stderr,
            )
            return 1

        if has_stage:
            print(f"STAGE|{cur_pct}|Downloading {display}...", flush=True)
        elif args.progress_text:
            print(f"[paithosh] Downloading prebuilt {display}...", flush=True)

        fd, tmp_name = tempfile.mkstemp(prefix=f".{bin_name}.dl.", dir=str(rel_dir))
        os.close(fd)
        tmp_path = Path(tmp_name)
        try:
            download_to_file(dl_url, tmp_path, timeout=dl_timeout)
            got_sha = sha256_file(tmp_path).lower()
            if got_sha != want_sha:
                print(
                    f"error: SHA256 mismatch for {bin_name} (expected {want_sha[:12]}, got {got_sha[:12]})",
                    file=sys.stderr,
                )
                return 1
            tmp_path.chmod(tmp_path.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH | 0o755)
            if not bin_runs_ok(tmp_path):
                print(
                    f"error: Downloaded {bin_name} binary failed --help verification (incompatible system libraries?)",
                    file=sys.stderr,
                )
                return 1
            os.replace(str(tmp_path), str(bin_path))
            write_prebuilt_stamp(bin_path, local_fp)
            ensure_local_symlink(bin_path, bin_name)
        except Exception as exc:
            print(f"error: Failed to download prebuilt {bin_name}: {exc}", file=sys.stderr)
            return 1
        finally:
            if tmp_path.exists():
                try:
                    tmp_path.unlink()
                except OSError:
                    pass

        if has_stage:
            print(f"STAGE|{next_pct}|{display} ready", flush=True)
        print(f"[paithosh] Installed prebuilt {bin_name} -> {bin_path}", flush=True)

    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="native-release.py")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_fp = sub.add_parser("fingerprint")
    p_fp.add_argument("repo")
    p_fp.add_argument("--crate", default="")

    p_man = sub.add_parser("manifest")
    p_man.add_argument("--repo", required=True)
    p_man.add_argument("--stream", default="main")
    p_man.add_argument("--remote", default="")
    p_man.add_argument("--out", default="")
    p_man.add_argument("--kv", action="store_true")
    p_man.add_argument("--with-changelog", action="store_true")

    p_inst = sub.add_parser("install")
    p_inst.add_argument("--repo", required=True)
    p_inst.add_argument("--stream", default="main")
    p_inst.add_argument("--remote", default="")
    p_inst.add_argument("--target", default="all", choices=("paithosh", "paisho", "all"))
    p_inst.add_argument("--manifest", default="")
    p_inst.add_argument("--stage-range", default="")
    p_inst.add_argument("--force", action="store_true")
    p_inst.add_argument("--quiet-ok", action="store_true")
    p_inst.add_argument("--progress-text", action="store_true")

    args = parser.parse_args(argv)
    if args.cmd == "fingerprint":
        return cmd_fingerprint(args)
    if args.cmd == "manifest":
        return cmd_manifest(args)
    if args.cmd == "install":
        return cmd_install(args)
    return 2


if __name__ == "__main__":
    sys.exit(main())
