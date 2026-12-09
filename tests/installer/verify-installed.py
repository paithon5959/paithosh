#!/usr/bin/env python3
"""Stage 3 Post-Install Integrity Verifier (runs as 'tester' inside clean container)."""

import argparse
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path


def run_cmd(cmd, env=None, timeout=30):
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, env=env, timeout=timeout)
        return p.returncode, p.stdout, p.stderr
    except Exception as e:
        return -1, "", str(e)


def check_python_imports():
    checks = {
        "cairo": "import cairo",
        "gi_rsvg": "import gi; gi.require_version('Rsvg', '2.0'); from gi.repository import Rsvg",
        "pillow": "from PIL import Image",
        "dbus_gi": "import dbus; from gi.repository import GLib",
    }
    results = {}
    for name, code in checks.items():
        rc, _, err = run_cmd([sys.executable, "-c", code], timeout=10)
        results[name] = {"ok": rc == 0, "error": err.strip().splitlines()[-1] if rc != 0 and err.strip() else ""}
    return results


def check_binary(path: Path, args=("--help",)):
    if not path.exists():
        return {"exists": False, "executable": False, "ldd_missing": [], "run_ok": False}
    exe = os.access(path, os.X_OK)
    ldd_missing = []
    rc, out, _ = run_cmd(["ldd", str(path)], timeout=10)
    if rc == 0:
        for ln in out.splitlines():
            if "not found" in ln:
                ldd_missing.append(ln.strip())
    run_rc, _, _ = run_cmd([str(path), *args], timeout=10)
    return {
        "exists": True,
        "executable": exe,
        "ldd_missing": ldd_missing,
        "run_ok": run_rc == 0,
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--distro", required=True)
    ap.add_argument("--wm", required=True)
    ap.add_argument("--profile", required=True)
    ap.add_argument("--install-rc", type=int, required=True)
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    home = Path.home()
    repo = home / ".local" / "share" / "paithosh"
    cfg = home / ".config"
    local_bin = home / ".local" / "bin"

    env = os.environ.copy()
    env["PATH"] = f"{local_bin}:{home / '.cargo' / 'bin'}:{env.get('PATH', '')}"

    strict_distro = args.distro in ("fedora", "arch-aur")

    # 1. Post-install audit.sh --json
    audit_script = repo / "installer" / "lib" / "audit.sh"
    if not audit_script.exists():
        audit_script = Path("/src/paithosh/installer/lib/audit.sh")

    rc, out, err = run_cmd(["bash", str(audit_script), "--json", "--wm", args.wm], env=env, timeout=30)
    audit_data = {}
    if rc == 0 and out.strip():
        try:
            audit_data = json.loads(out)
        except Exception as e:
            err = f"JSON parse error: {e}"

    target_groups = {"core"}
    if args.profile == "recommended":
        target_groups = {"core", "wayland", "system"}
    elif args.profile == "all":
        target_groups = {"core", "wayland", "system", "optional"}

    missing_core = []
    missing_selected = []
    installed_count = 0
    total_count = 0
    for p in audit_data.get("packages", []):
        total_count += 1
        if p.get("installed"):
            installed_count += 1
            continue
        if p.get("optInOnly"):
            continue
        item = {"id": p["id"], "group": p["group"], "pkg": p["pkg"], "label": p["label"]}
        if p.get("group") == "core" or p.get("required"):
            missing_core.append(item)
        if p.get("group") in target_groups:
            missing_selected.append(item)

    # 2. Native Rust binaries
    binaries = {
        "paithosh": check_binary(local_bin / "paithosh", ("--help",)),
        "paisho": check_binary(local_bin / "paisho", ("--help",)),
        "paisho-compositor": check_binary(local_bin / "paisho-compositor", ("--help",)),
    }

    # 3. Python runtime imports
    py_imports = check_python_imports()

    # 4. Generated configs & portals
    configs = {
        "settings.json": (cfg / "paithosh" / "settings.json").is_file(),
        "session.json": (cfg / "paithosh" / "session.json").is_file(),
        "package-settings.json": (cfg / "paithosh" / "package-settings.json").is_file(),
        "repo.path": (cfg / "paithosh" / "repo.path").is_file(),
        "paithosh.portal": (home / ".local" / "share" / "xdg-desktop-portal" / "portals" / "paithosh.portal").is_file(),
        "dbus_portal_service": (home / ".local" / "share" / "dbus-1" / "services" / "org.freedesktop.impl.portal.desktop.paithosh.service").is_file(),
        "gtk4_theme": (cfg / "gtk-4.0" / "paithosh.css").is_file(),
        "qt6ct_theme": (cfg / "qt6ct" / "colors" / "paithosh.conf").is_file(),
    }
    if args.wm == "hyprland":
        configs["wm_config"] = (cfg / "hypr" / "hyprland.lua").is_file()
    elif args.wm == "labwc":
        configs["wm_config"] = (cfg / "labwc" / "rc.xml").is_file()
    else:
        configs["wm_config"] = (cfg / "mango" / "config.conf").is_file()

    # Determine status
    failures = []
    if strict_distro:
        if args.install_rc != 0:
            failures.append(f"installer exited with code {args.install_rc}")
        if missing_core:
            failures.append(f"missing core packages: {[m['id'] for m in missing_core]}")
        if missing_selected:
            failures.append(f"missing selected ({args.profile}) packages: {[m['id'] for m in missing_selected]}")
        if not binaries["paithosh"]["run_ok"]:
            failures.append("paithosh native Rust backend missing or failed --help")
        for k in ("cairo", "gi_rsvg", "pillow"):
            if not py_imports[k]["ok"]:
                failures.append(f"python import {k} failed: {py_imports[k]['error']}")
        for ck, ok in configs.items():
            if not ok:
                failures.append(f"missing config/artifact: {ck}")
        status = "pass" if not failures else "fail"
    else:
        # Compat mode (pure arch pacman / debian / ubuntu):
        # Audit succeeded and produced package gap report.
        if not audit_data:
            failures.append(f"audit.sh failed: {err}")
            status = "fail"
        else:
            status = "pass" if (args.install_rc == 0 and not missing_core) else "compat_partial"

    report = {
        "status": status,
        "strict": strict_distro,
        "distro": args.distro,
        "wm": args.wm,
        "profile": args.profile,
        "install_rc": args.install_rc,
        "audit_summary": {
            "installed": installed_count,
            "total": total_count,
            "missing_core": missing_core,
            "missing_selected": missing_selected,
            "aur_warning": audit_data.get("distro", {}).get("aurWarning", ""),
            "unsupported_note": audit_data.get("distro", {}).get("unsupportedNote", ""),
        },
        "binaries": binaries,
        "python_imports": py_imports,
        "configs": configs,
        "failures": failures,
    }

    Path(args.out).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")

    print(f"[stage3] Status: {status.upper()} (installed {installed_count}/{total_count}, missing_core={len(missing_core)})")
    if missing_core:
        print("[stage3] Missing core:", ", ".join(f"{m['id']}({m['pkg']})" for m in missing_core))
    if failures:
        for f in failures:
            print(f"[stage3] FAIL: {f}")

    sys.exit(0 if status in ("pass", "compat_partial") else 1)


if __name__ == "__main__":
    main()
