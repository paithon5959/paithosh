#!/usr/bin/env python3
"""End-to-end verification suite for the Rust `paithosh` core backend,
installer mandatory `cargo` enforcement, and shell updater required-package pipeline.
"""

from __future__ import annotations

import gzip
import json
import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
RUST_BIN = REPO_ROOT / "backend" / "target" / "release" / "paithosh"
SCRIPTS_DIR = REPO_ROOT / "shell" / "scripts"
DELETED_PY = (
    "shell/scripts/sync-sddm.py",
    "shell/scripts/paithosh-drives.py",
    "shell/scripts/paithosh-macro-clip.py",
    "shell/scripts/paithosh-paish.py",
    "shell/scripts/paithosh-storage.py",
    "shell/scripts/paithosh-pak.py",
    "shell/scripts/paithosh-theme-sync.py",
    "shell/scripts/discord-rpc.py",
    "shell/scripts/paithosh-input-indicator.py",
    "shell/scripts/mouse-ctl.py",
    "shell/scripts/paithosh-wallpaper-color.py",
    "installer/lib/hypr-config-diff.py",
)
EXTRACTED_MUSIC_SHELL_FILES = (
    "shell/services/MixcloudService.qml",
    "shell/components/MusicView.qml",
    "shell/components/MusicSettingsPage.qml",
    "shell/scripts/paithosh-mixcloud.py",
    "shell/scripts/test-mixcloud-mix.py",
)


def run_rust(subcmd: str, args: list[str], env: dict[str, str] | None = None, stdin_data: str | None = None) -> subprocess.CompletedProcess[str]:
    cmd = [str(RUST_BIN), subcmd, *args] if subcmd == "file" else [str(RUST_BIN), "__internal", subcmd, *args]
    return subprocess.run(
        cmd,
        env=env,
        input=stdin_data,
        capture_output=True,
        text=True,
        check=False,
    )


def _extract_qml_sh(qml_path: Path, proc_id: str) -> str:
    qml = qml_path.read_text(encoding="utf-8")
    m = re.search(
        rf'id:\s*{re.escape(proc_id)}[\s\S]*?command:\s*\[\s*"sh",\s*"-c",\s*((?:"(?:[^"\\]|\\.)*"\s*\+\s*)*"(?:[^"\\]|\\.)*")',
        qml,
    )
    assert m, f"Could not locate {proc_id} sh command in {qml_path}"
    parts = re.findall(r'"((?:[^"\\]|\\.)*)"', m.group(1))
    return bytes("".join(parts), "utf-8").decode("unicode_escape")


class Test01CleanupAndBinary(unittest.TestCase):
    def test_deleted_scripts_removed_and_binary_ready(self) -> None:
        self.assertTrue(RUST_BIN.is_file() and os.access(RUST_BIN, os.X_OK), f"Missing {RUST_BIN}")
        for rel in DELETED_PY:
            self.assertFalse((REPO_ROOT / rel).exists(), f"Obsolete script still exists: {rel}")

        # Verify no active QML or installer scripts reference deleted .py or extracted Music files
        removed_paths = DELETED_PY + EXTRACTED_MUSIC_SHELL_FILES
        for rel in EXTRACTED_MUSIC_SHELL_FILES:
            self.assertFalse((REPO_ROOT / rel).exists(), f"Extracted music file still exists in shell: {rel}")

        pattern = re.compile("|".join(re.escape(Path(rel).name) for rel in removed_paths))
        for root in (REPO_ROOT / "shell", REPO_ROOT / "installer"):
            for p in root.rglob("*"):
                if not p.is_file() or p.suffix not in (".qml", ".sh", ".py"):
                    continue
                if p.name in ("test-profiler.sh",):
                    continue
                txt = p.read_text(encoding="utf-8", errors="ignore")
                self.assertIsNone(pattern.search(txt), f"Stale reference to removed/extracted file in {p}")


class Test02CoreSubcommands(unittest.TestCase):
    def test_paish_roundtrip_and_self_test(self) -> None:
        self.assertEqual(run_rust("paish", ["self-test"]).returncode, 0)
        payload = json.dumps({"presetName": "Nord Frost", "barPosition": "bottom", "profileName": "work"})
        enc = run_rust("paish", ["encode", "--json", payload])
        self.assertEqual(enc.returncode, 0, enc.stderr)
        code = enc.stdout.strip()
        self.assertTrue(code.startswith("paish:"))
        dec = run_rust("paish", ["decode", code])
        self.assertEqual(dec.returncode, 0, dec.stderr)
        obj = json.loads(dec.stdout)
        self.assertEqual(obj["presetName"], "Nord Frost")
        self.assertEqual(obj["barPosition"], "bottom")
        self.assertEqual(obj["profileName"], "work")

    def test_drives_and_storage_self_tests(self) -> None:
        self.assertEqual(run_rust("drives", ["--self-test"]).returncode, 0)
        self.assertEqual(run_rust("storage", ["--self-test"]).returncode, 0)

    def test_sync_sddm_and_input_indicator_cli(self) -> None:
        repo_conf = REPO_ROOT / "sddm" / "paithosh" / "theme.conf"
        repo_conf_before = repo_conf.read_bytes()
        with tempfile.TemporaryDirectory() as td:
            home = Path(td)
            cfg = home / ".config" / "paithosh"
            cfg.mkdir(parents=True)
            (cfg / "settings.json").write_text(
                json.dumps({"themePreset": "Nord Frost", "globalSurfaceTheme": "Graphite", "barPosition": "bottom"}),
                encoding="utf-8",
            )
            sys_dir = home / "sys_sddm"
            sys_dir.mkdir()
            env = dict(
                os.environ,
                HOME=str(home),
                XDG_CONFIG_HOME=str(home / ".config"),
                PAITHOSH_SDDM_SYS_DIR=str(sys_dir),
            )
            env.pop("PAITHOSH_SDDM_REPO_DIR", None)
            res = run_rust("sync-sddm", [], env=env)
            self.assertEqual(res.returncode, 0, res.stderr)

            sys_conf = (sys_dir / "theme.conf").read_text(encoding="utf-8")
            self.assertIn("Preset=Nord Frost", sys_conf)
            self.assertIn("BarPosition=bottom", sys_conf)
            self.assertEqual(
                repo_conf.read_bytes(),
                repo_conf_before,
                "sync-sddm must not modify tracked repo sddm/paithosh/theme.conf by default",
            )

            # globalSurfaceTheme fallback when themePreset is absent
            (cfg / "settings.json").write_text(
                json.dumps({"globalSurfaceTheme": "Graphite", "barPosition": "top"}),
                encoding="utf-8",
            )
            res_surf = run_rust("sync-sddm", [], env=env)
            self.assertEqual(res_surf.returncode, 0, res_surf.stderr)
            surf_conf = (sys_dir / "theme.conf").read_text(encoding="utf-8")
            self.assertIn("Preset=Graphite", surf_conf)
            self.assertIn("BarPosition=top", surf_conf)

            # Legacy activePreset fallback
            (cfg / "settings.json").write_text(
                json.dumps({"activePreset": "Legacy Ocean", "barPosition": "bottom"}),
                encoding="utf-8",
            )
            res_legacy = run_rust("sync-sddm", [], env=env)
            self.assertEqual(res_legacy.returncode, 0, res_legacy.stderr)
            self.assertIn("Preset=Legacy Ocean", (sys_dir / "theme.conf").read_text(encoding="utf-8"))

            # Newline sanitization: CR/LF inside themePreset must not inject INI keys
            (cfg / "settings.json").write_text(
                json.dumps({"themePreset": "Nord\nInjected=true\r\nFoo=Bar", "barPosition": "bottom"}),
                encoding="utf-8",
            )
            res_san = run_rust("sync-sddm", [], env=env)
            self.assertEqual(res_san.returncode, 0, res_san.stderr)
            san_lines = (sys_dir / "theme.conf").read_text(encoding="utf-8").splitlines()
            self.assertEqual(len(san_lines), 7, f"Unexpected injected lines: {san_lines!r}")
            self.assertFalse(any(line.startswith(("Injected=", "Foo=")) for line in san_lines), san_lines)

            # Explicit PAITHOSH_SDDM_REPO_DIR override should still work
            explicit_repo = home / "explicit_repo_sddm"
            explicit_repo.mkdir()
            env_explicit = dict(env, PAITHOSH_SDDM_REPO_DIR=str(explicit_repo))
            res2 = run_rust("sync-sddm", [], env=env_explicit)
            self.assertEqual(res2.returncode, 0, res2.stderr)
            self.assertIn("BarPosition=bottom", (explicit_repo / "theme.conf").read_text(encoding="utf-8"))

            fcitx_res = run_rust("input-indicator", ["set-fcitx-popup", "false"], env=env)
            self.assertEqual(fcitx_res.returncode, 0, fcitx_res.stderr)
            fcitx_cfg = home / ".config" / "fcitx5" / "config"
            self.assertTrue(fcitx_cfg.is_file())
            self.assertIn("ShowInputMethodInformation=False", fcitx_cfg.read_text(encoding="utf-8"))

    def test_cursor_daemon_preview_and_startup(self) -> None:
        r = run_rust("cursor-daemon", ["--help"])
        self.assertIn(r.returncode, (0, 2))

    def test_module_config_roundtrip_and_validation(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            td_p = Path(td)
            env = os.environ.copy()
            env["HOME"] = str(td_p)
            env["XDG_CONFIG_HOME"] = str(td_p / "config")

            # Missing config returns {}
            get0 = run_rust("module-config", ["get", "vtest-demo"], env=env)
            self.assertEqual(get0.returncode, 0, get0.stderr)
            self.assertEqual(json.loads(get0.stdout), {})

            # Set via stdin
            payload = {"enabled": True, "threshold": 42, "tags": ["alpha", "beta"]}
            set_res = run_rust(
                "module-config",
                ["set", "vtest-demo"],
                env=env,
                stdin_data=json.dumps(payload),
            )
            self.assertEqual(set_res.returncode, 0, set_res.stderr)

            cfg_file = td_p / "config" / "paithosh" / "appconfig" / "vtest-demo" / "vtest-demo.json"
            self.assertTrue(cfg_file.is_file())

            get1 = run_rust("module-config", ["get", "vtest-demo"], env=env)
            self.assertEqual(get1.returncode, 0, get1.stderr)
            self.assertEqual(json.loads(get1.stdout), payload)

            # Reject path traversal and non-object JSON
            bad_id = run_rust("module-config", ["get", "../secret"], env=env)
            self.assertNotEqual(bad_id.returncode, 0)

            bad_json = run_rust("module-config", ["set", "vtest-demo"], env=env, stdin_data="[1,2,3]")
            self.assertNotEqual(bad_json.returncode, 0)

            # Legacy ~/.config/paithosh/modules/<id>.json migrates to appconfig/<id>/<id>.json
            legacy_dir = td_p / "config" / "paithosh" / "modules"
            legacy_dir.mkdir(parents=True, exist_ok=True)
            legacy_file = legacy_dir / "vtest-legacy.json"
            legacy_file.write_text(json.dumps({"migrated": True}), encoding="utf-8")
            mig_get = run_rust("module-config", ["get", "vtest-legacy"], env=env)
            self.assertEqual(mig_get.returncode, 0, mig_get.stderr)
            self.assertEqual(json.loads(mig_get.stdout), {"migrated": True})
            self.assertFalse(legacy_file.exists())
            self.assertTrue((td_p / "config" / "paithosh" / "appconfig" / "vtest-legacy" / "vtest-legacy.json").is_file())


class Test03InstallerAndUpdaterCargoEnforcement(unittest.TestCase):
    @staticmethod
    def _mk_stub(bin_dir: Path, name: str, body: str) -> Path:
        p = bin_dir / name
        p.write_text("#!/usr/bin/env bash\nset -euo pipefail\n" + body, encoding="utf-8")
        p.chmod(p.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)
        return p

    def test_audit_declares_runtime_compositor_libs_and_omits_cargo_core(self) -> None:
        audit_sh = REPO_ROOT / "installer" / "lib" / "audit.sh"
        expected_libseat = {"fedora": "libseat", "arch": "seatd", "debian": "libseat1", "ubuntu": "libseat1"}
        expected_libgbm = {"fedora": "mesa-libgbm", "arch": "mesa", "debian": "libgbm1", "ubuntu": "libgbm1"}
        for os_id, seat_pkg in expected_libseat.items():
            env = dict(os.environ, PAITHOSH_MOCK_OS=os_id)
            out = subprocess.check_output(["bash", str(audit_sh), "--json"], env=env, text=True)
            data = json.loads(out)
            pkgs = {p["id"]: p for p in data["packages"]}
            for removed in ("cargo", "cc", "pkg-config", "libseat-dev", "libgbm-dev", "libdrm-dev", "libinput-dev", "libxkbcommon-dev", "libudev-dev"):
                self.assertNotIn(removed, pkgs, f"{removed} must not be mandatory on {os_id}")
            for rt in ("libseat", "libgbm", "libdrm", "libinput", "libxkbcommon", "libudev"):
                self.assertIn(rt, pkgs, f"{rt} missing on {os_id}")
                self.assertEqual(pkgs[rt]["group"], "core", os_id)
                self.assertTrue(pkgs[rt]["required"], os_id)
            self.assertEqual(pkgs["libseat"]["pkg"], seat_pkg, os_id)
            self.assertEqual(pkgs["libgbm"]["pkg"], expected_libgbm[os_id], os_id)

    def test_build_native_guards_and_fingerprint_staleness(self) -> None:
        build_sh_path = REPO_ROOT / "installer" / "lib" / "build-native.sh"
        upd_sh_path = REPO_ROOT / "installer" / "lib" / "update-shell.sh"
        subprocess.run(["bash", "-n", str(build_sh_path)], check=True)
        subprocess.run(["bash", "-n", str(upd_sh_path)], check=True)

        with tempfile.TemporaryDirectory() as td:
            td_p = Path(td)
            bin_dir = td_p / "bin"
            bin_dir.mkdir()
            for tool in (
                "bash", "sh", "python3", "dirname", "basename", "mkdir", "ln", "chmod", "find", "head", "tail",
                "tr", "mv", "rm", "mktemp", "mkfifo", "timeout", "grep", "cat", "id", "cmp", "readlink",
            ):
                p = shutil.which(tool)
                if p:
                    (bin_dir / tool).symlink_to(p)

            # Create fake repo with backend & paisho crates
            fake_repo = td_p / "repo"
            for crate_rel, bname in (("backend", "paithosh"), ("paisho", "paisho")):
                cdir = fake_repo / crate_rel
                (cdir / "src").mkdir(parents=True)
                (cdir / "Cargo.toml").write_text(f'[package]\nname = "{bname}"\nversion = "0.1.0"\nedition = "2024"\n', encoding="utf-8")
                (cdir / "Cargo.lock").write_text("# lock v1\n", encoding="utf-8")
                (cdir / "src" / "main.rs").write_text("fn main() {}\n", encoding="utf-8")
                (cdir / "src" / "extra.rs").write_text("pub fn x() {}\n", encoding="utf-8")

            home_dir = td_p / "home"
            home_dir.mkdir()
            base_env = {"HOME": str(home_dir), "PATH": str(bin_dir)}

            # 1. Missing cargo -> exits 10 (NEEDS_CARGO) with explicit error
            res_no_cargo = subprocess.run(
                ["bash", str(build_sh_path), "--repo-root", str(fake_repo), "--target", "all"],
                env=base_env, capture_output=True, text=True, check=False,
            )
            self.assertEqual(res_no_cargo.returncode, 10, res_no_cargo.stderr)
            self.assertIn("cargo is required", res_no_cargo.stderr)

            # 2. Old rustc (<1.88) in ~/.cargo/bin -> detected via PATH normalization and fails MSRV
            rustup_bin = home_dir / ".cargo" / "bin"
            rustup_bin.mkdir(parents=True)
            self._mk_stub(rustup_bin, "cargo", "echo 'cargo 1.80.0'\n")
            self._mk_stub(rustup_bin, "rustc", "echo 'rustc 1.80.0 (old)'\n")
            res_msrv = subprocess.run(
                ["bash", str(build_sh_path), "--repo-root", str(fake_repo), "--target", "paithosh"],
                env=base_env, capture_output=True, text=True, check=False,
            )
            self.assertNotEqual(res_msrv.returncode, 0)
            self.assertNotEqual(res_msrv.returncode, 10)
            self.assertIn("1.88+", res_msrv.stderr)

            # 3. Valid rustc >= 1.88 but missing C linker (cc/gcc/clang)
            self._mk_stub(rustup_bin, "rustc", "echo 'rustc 1.100.0 (ok)'\n")
            res_nocc = subprocess.run(
                ["bash", str(build_sh_path), "--repo-root", str(fake_repo), "--target", "paithosh"],
                env=base_env, capture_output=True, text=True, check=False,
            )
            self.assertNotEqual(res_nocc.returncode, 0)
            self.assertIn("linker", res_nocc.stderr.lower())

            # 4. Add cc + mock cargo that builds executable scripts & logs flags
            self._mk_stub(bin_dir, "cc", "exit 0\n")
            cargo_log = td_p / "cargo_calls.log"
            self._mk_stub(
                rustup_bin,
                "cargo",
                f'echo "$*" >> "{cargo_log}"\n'
                'manifest=""\n'
                'while [ $# -gt 0 ]; do\n'
                '  if [ "$1" = "--manifest-path" ]; then manifest="$2"; shift 2; else shift; fi\n'
                'done\n'
                'cdir="$(dirname "$manifest")"\n'
                'name="$(basename "$cdir")"\n'
                '[ "$name" = "backend" ] && bname="paithosh" || bname="paisho"\n'
                'echo "   Compiling $bname v0.1.0"\n'
                'mkdir -p "$cdir/target/release"\n'
                'printf "#!/bin/sh\\necho $bname 0.1.0\\n" > "$cdir/target/release/$bname"\n'
                'chmod +x "$cdir/target/release/$bname"\n',
            )
            res_ok = subprocess.run(
                ["bash", str(build_sh_path), "--repo-root", str(fake_repo), "--target", "all", "--stage-range", "55:82"],
                env=base_env, capture_output=True, text=True, check=False,
            )
            self.assertEqual(res_ok.returncode, 0, res_ok.stderr + res_ok.stdout)
            self.assertIn("--locked", cargo_log.read_text(encoding="utf-8"))
            self.assertIn("STAGE|55|", res_ok.stdout)
            self.assertTrue((home_dir / ".local" / "bin" / "paithosh").is_symlink())
            self.assertTrue((home_dir / ".local" / "bin" / "paisho").is_symlink())

            # 5. Status JSON reports clean, and deleting symlink repairs it even when need_build=0
            st1 = json.loads(subprocess.check_output(
                ["bash", str(build_sh_path), "--repo-root", str(fake_repo), "--status-json"],
                env=base_env, text=True,
            ))
            self.assertFalse(st1["paithoshNeedsRebuild"])
            self.assertFalse(st1["paishoNeedsRebuild"])
            self.assertTrue(st1["cargoOk"] and st1["msrvOk"] and st1["linkerOk"])

            (home_dir / ".local" / "bin" / "paisho").unlink()
            calls_before = len(cargo_log.read_text(encoding="utf-8").splitlines())
            subprocess.run(
                ["bash", str(build_sh_path), "--repo-root", str(fake_repo), "--target", "all"],
                env=base_env, check=True, capture_output=True, text=True,
            )
            calls_after = len(cargo_log.read_text(encoding="utf-8").splitlines())
            self.assertEqual(calls_before, calls_after, "Should not recompile when up to date")
            self.assertTrue((home_dir / ".local" / "bin" / "paisho").is_symlink(), "Must repair symlink even when need_build=0")

            # 6. Cargo.lock edit must trigger stale detection + rebuild
            (fake_repo / "backend" / "Cargo.lock").write_text("# lock v2\n", encoding="utf-8")
            st_lock = json.loads(subprocess.check_output(
                ["bash", str(build_sh_path), "--repo-root", str(fake_repo), "--status-json"],
                env=base_env, text=True,
            ))
            self.assertTrue(st_lock["paithoshNeedsRebuild"])
            self.assertEqual(st_lock["paithoshStaleReason"], "outdated")
            subprocess.run(["bash", str(build_sh_path), "--repo-root", str(fake_repo), "--target", "paithosh"], env=base_env, check=True, capture_output=True)

            # 7. Manual cargo build (bin newer than stamp) + newer source mtime with same fingerprint must still rebuild and clear stale status
            b_bin = fake_repo / "backend" / "target" / "release" / "paithosh"
            b_stamp = fake_repo / "backend" / "target" / "release" / ".paithosh-build-stamp"
            b_src = fake_repo / "backend" / "src" / "main.rs"
            now = b_stamp.stat().st_mtime
            os.utime(b_stamp, (now - 100, now - 100))
            os.utime(b_bin, (now - 50, now - 50))
            os.utime(b_src, (now, now))
            st_manual = json.loads(subprocess.check_output(
                ["bash", str(build_sh_path), "--repo-root", str(fake_repo), "--status-json"],
                env=base_env, text=True,
            ))
            self.assertTrue(st_manual["paithoshNeedsRebuild"])
            subprocess.run(["bash", str(build_sh_path), "--repo-root", str(fake_repo), "--target", "paithosh"], env=base_env, check=True, capture_output=True)
            st_after = json.loads(subprocess.check_output(
                ["bash", str(build_sh_path), "--repo-root", str(fake_repo), "--status-json"],
                env=base_env, text=True,
            ))
            self.assertFalse(st_after["paithoshNeedsRebuild"], "Rebuild must clear stale status when binary was newer than stamp")

            # 7. Deleting a source file (even with older mtimes) must trigger stale detection!
            (fake_repo / "backend" / "src" / "extra.rs").unlink()
            st_del = json.loads(subprocess.check_output(
                ["bash", str(build_sh_path), "--repo-root", str(fake_repo), "--status-json"],
                env=base_env, text=True,
            ))
            self.assertTrue(st_del["paithoshNeedsRebuild"])
            subprocess.run(["bash", str(build_sh_path), "--repo-root", str(fake_repo), "--target", "paithosh"], env=base_env, check=True, capture_output=True)

            # 8. Corrupt / 0-byte binary must be flagged broken (not accepted by [ -x ])
            # Place a working fallback binary in /usr/local/bin equivalent via PATH to confirm fallback detection
            fb_dir = td_p / "fb_bin"
            fb_dir.mkdir()
            fb_paithosh = fb_dir / "paithosh"
            fb_paithosh.write_text("#!/bin/sh\necho old 0.0.1\n", encoding="utf-8")
            fb_paithosh.chmod(0o755)
            repo_bin = fake_repo / "backend" / "target" / "release" / "paithosh"
            repo_bin.write_bytes(b"")
            st_broken = json.loads(subprocess.check_output(
                ["bash", str(build_sh_path), "--repo-root", str(fake_repo), "--status-json"],
                env={"HOME": str(home_dir), "PATH": f"{bin_dir}:{fb_dir}"},
                text=True,
            ))
            self.assertTrue(st_broken["paithoshNeedsRebuild"])
            self.assertEqual(st_broken["paithoshStaleReason"], "broken")
            self.assertTrue(st_broken["usingFallback"])

            # 9. Read-only target directory reports explicit chown diagnostic
            (fake_repo / "backend" / "target").chmod(0o555)
            try:
                res_ro = subprocess.run(
                    ["bash", str(build_sh_path), "--repo-root", str(fake_repo), "--target", "paithosh"],
                    env=base_env, capture_output=True, text=True, check=False,
                )
                self.assertNotEqual(res_ro.returncode, 0)
                self.assertIn("not writable", res_ro.stderr)
            finally:
                (fake_repo / "backend" / "target").chmod(0o755)

    def test_update_shell_order_guards_and_e2e(self) -> None:
        upd_sh_path = REPO_ROOT / "installer" / "lib" / "update-shell.sh"
        pkg_qml = REPO_ROOT / "shell" / "services" / "PackageService.qml"
        backend_qml = REPO_ROOT / "shell" / "services" / "BackendService.qml"

        upd_txt = upd_sh_path.read_text(encoding="utf-8")
        # Build MUST execute before sync-hypr.sh, and updater uses --prune and --tags --force
        self.assertLess(upd_txt.index('build_script="${dir}/installer/lib/build-native.sh"'), upd_txt.index('bash "${dir}/installer/lib/sync-hypr.sh"'))
        self.assertIn("fetch --prune", upd_txt)
        self.assertIn("fetch --tags --force", upd_txt)
        self.assertIn("has_polkit_agent", upd_txt)
        self.assertIn("UPDATE_END=1", upd_txt)

        pkg_txt = pkg_qml.read_text(encoding="utf-8")
        self.assertIn("update-shell.sh", pkg_txt)
        self.assertIn("build-native.sh", pkg_txt)
        self.assertIn("Quickshell.watchFiles = false", pkg_txt)
        self.assertIn("_restoreWatchFiles", pkg_txt)
        self.assertIn("PAISHO_REPO_ROOT", pkg_txt)
        self.assertIn("shellReloadRequested(true", pkg_txt)
        self.assertNotIn("shellReloadRequested(false", pkg_txt)

        back_txt = backend_qml.read_text(encoding="utf-8")
        self.assertIn("PAISHO_REPO_ROOT", back_txt)
        self.assertIn("needsRebuild", back_txt)
        self.assertIn("backendUpdated", back_txt)
        self.assertIn("!_stdoutDone || !_exited", back_txt)

        # Verify BackendService centrally restarts multiplexed workers on backendUpdated
        self.assertIn("onBackendUpdated", back_txt)
        self.assertIn("_replayDaemonWorkers", back_txt)
        for svc in ("SearchService.qml", "DiscordRpcService.qml", "DragWindowService.qml", "MouseEmuService.qml"):
            self.assertIn("startWorker", (REPO_ROOT / "shell" / "services" / svc).read_text(encoding="utf-8"), svc)
        # Verify non-multiplexed core services still subscribe to onBackendUpdated
        for svc in (
            "InputIndicatorService.qml", "CursorService.qml", "ModuleService.qml",
            "SoftwareService.qml", "ClipboardService.qml", "FileService.qml",
        ):
            self.assertIn("onBackendUpdated", (REPO_ROOT / "shell" / "services" / svc).read_text(encoding="utf-8"), svc)

        # End-to-end updater test in temporary git repo with real order trace & Polkit-free sys-sync check
        with tempfile.TemporaryDirectory() as td:
            td_p = Path(td)
            origin = td_p / "origin.git"
            work = td_p / "work"
            local = td_p / "local"
            home = td_p / "home"
            sys_bins = td_p / "sys_bin"
            sddm_dst = td_p / "sys_sddm"
            home.mkdir()
            sys_bins.mkdir()
            sddm_dst.mkdir()
            (sys_bins / "paithosh").write_text("old-copy", encoding="utf-8")

            subprocess.run(["git", "init", "-q", "--bare", str(origin)], check=True)
            subprocess.run(["git", "init", "-q", str(work)], check=True)
            subprocess.run(["git", "-C", str(work), "config", "user.email", "t@t"], check=True)
            subprocess.run(["git", "-C", str(work), "config", "user.name", "t"], check=True)

            trace_log = td_p / "trace.log"
            (work / "installer" / "lib").mkdir(parents=True)
            (work / "defaults" / "hypr").mkdir(parents=True)
            (work / "backend" / "src").mkdir(parents=True)
            (work / "paisho" / "src").mkdir(parents=True)
            (work / "sddm" / "paithosh").mkdir(parents=True)
            (work / "sddm" / "paithosh" / "Main.qml").write_text("// sddm v1\n", encoding="utf-8")
            (work / "backend" / "Cargo.toml").write_text('[package]\nname="paithosh"\nversion="0.1.0"\n', encoding="utf-8")
            (work / "paisho" / "Cargo.toml").write_text('[package]\nname="paisho"\nversion="0.1.0"\n', encoding="utf-8")

            bn = work / "installer" / "lib" / "build-native.sh"
            bn.write_text(
                f'#!/usr/bin/env bash\nset -eu\necho "build:$*" >> "{trace_log}"\n'
                'target=""; repo=""\n'
                'while [ $# -gt 0 ]; do case "$1" in --target) target="$2"; shift 2 ;; --repo-root) repo="$2"; shift 2 ;; *) shift ;; esac; done\n'
                'if [ "$target" = "paithosh" ] || [ "$target" = "all" ]; then\n'
                '  mkdir -p "$repo/backend/target/release"\n'
                '  printf "#!/bin/sh\\nexit 0\\n" > "$repo/backend/target/release/paithosh"\n'
                '  chmod +x "$repo/backend/target/release/paithosh"\n'
                'fi\n'
                'if [ "$target" = "paisho" ] || [ "$target" = "all" ]; then\n'
                '  mkdir -p "$repo/paisho/target/release"\n'
                '  printf "#!/bin/sh\\nexit 0\\n" > "$repo/paisho/target/release/paisho"\n'
                '  chmod +x "$repo/paisho/target/release/paisho"\n'
                'fi\n',
                encoding="utf-8",
            )
            bn.chmod(0o755)
            sh_sync = work / "installer" / "lib" / "sync-hypr.sh"
            sh_sync.write_text(f'#!/usr/bin/env bash\necho "sync-hypr:$*" >> "{trace_log}"\n', encoding="utf-8")
            sh_sync.chmod(0o755)
            shutil.copy2(upd_sh_path, work / "installer" / "lib" / "update-shell.sh")

            subprocess.run(["git", "-C", str(work), "add", "."], check=True)
            subprocess.run(["git", "-C", str(work), "commit", "-q", "-m", "v1"], check=True)
            subprocess.run(["git", "-C", str(work), "branch", "-M", "master"], check=True)
            subprocess.run(["git", "-C", str(work), "tag", "v1.0"], check=True)
            subprocess.run(["git", "-C", str(work), "remote", "add", "origin", str(origin)], check=True)
            subprocess.run(["git", "-C", str(work), "push", "-q", "-u", "origin", "master", "--tags"], check=True)

            subprocess.run(["git", "clone", "-q", "--no-local", "--branch", "master", f"file://{origin}", str(local)], check=True)

            # Commit v2 upstream
            (work / "sddm" / "paithosh" / "Main.qml").write_text("// sddm v2\n", encoding="utf-8")
            subprocess.run(["git", "-C", str(work), "commit", "-q", "-am", "v2"], check=True)
            subprocess.run(["git", "-C", str(work), "push", "-q", "origin", "master"], check=True)

            # Stale index.lock must be rejected cleanly
            lock_p = local / ".git" / "index.lock"
            lock_p.write_text("", encoding="utf-8")
            env_upd = dict(
                os.environ,
                HOME=str(home),
                PAITHOSH_SYS_BIN_DIR=str(sys_bins),
                PAITHOSH_SDDM_SYS_DIR=str(sddm_dst),
            )
            r_lock = subprocess.run(["bash", str(upd_sh_path), str(local), "main"], env=env_upd, capture_output=True, text=True)
            self.assertNotEqual(r_lock.returncode, 0)
            self.assertIn("index.lock", r_lock.stderr)
            lock_p.unlink()

            # Clean update runs build-native BEFORE sync-hypr, migrates sys paithosh to symlink, updates sddm, emits UPDATE_END=1
            r_ok = subprocess.run(["bash", str(upd_sh_path), str(local), "main"], env=env_upd, capture_output=True, text=True)
            self.assertEqual(r_ok.returncode, 0, r_ok.stderr + r_ok.stdout)
            self.assertIn("UPDATE_END=1", r_ok.stdout)
            trace = trace_log.read_text(encoding="utf-8").splitlines()
            build_idxs = [i for i, l in enumerate(trace) if l.startswith("build:")]
            sync_idxs = [i for i, l in enumerate(trace) if l.startswith("sync-hypr:")]
            self.assertTrue(build_idxs and sync_idxs and max(build_idxs) < min(sync_idxs), trace)
            self.assertTrue((sys_bins / "paithosh").is_symlink(), "stale regular /usr/local/bin/paithosh must be migrated to symlink")
            self.assertEqual((sddm_dst / "Main.qml").read_text(encoding="utf-8"), "// sddm v2\n")

    def test_apply_sh_syntax_and_invariants(self) -> None:
        apply_sh = REPO_ROOT / "installer" / "lib" / "apply.sh"
        subprocess.run(["bash", "-n", str(apply_sh)], check=True)
        txt = apply_sh.read_text(encoding="utf-8")
        self.assertIn("sudo -S -k -p", txt)
        self.assertIn("trap cleanup EXIT INT TERM", txt)
        self.assertIn("--sudoloop", txt)
        self.assertLess(txt.index("wm_sync replace"), txt.index("paithosh-cursor-gen.py"))
        self.assertLess(txt.index("wm_sync replace"), txt.index('paithosh" __internal theme-sync'))
        self.assertLess(txt.index("backend/Cargo.toml"), txt.index("wm_sync replace"))
        hypr_wm = (REPO_ROOT / "installer" / "lib" / "wm" / "hyprland.sh").read_text(encoding="utf-8")
        self.assertIn("sync-hypr.sh", hypr_wm)
        self.assertLess(txt.index("backend/Cargo.toml"), txt.index('paithosh" __internal theme-sync'))
        self.assertLess(txt.index("Checked out release tag"), txt.index("backend/Cargo.toml"))
        self.assertIn("ln -sfn", txt)
        self.assertIn("TARGET_USER", txt)
        self.assertIn("Failed to install required paithosh core backend", txt)
        self.assertIn("native-release.py", txt)

    def test_hypr_diff_mouse_ctl_and_wallpaper_color(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            td_p = Path(td)
            manifest = td_p / "norm.manifest"
            m_res = run_rust("hypr-diff", ["norm-manifest", str(REPO_ROOT / "defaults" / "hypr"), str(manifest)])
            self.assertEqual(m_res.returncode, 0, m_res.stderr)
            self.assertIn("config/input.lua", manifest.read_text(encoding="utf-8"))

            src_f = REPO_ROOT / "defaults" / "hypr" / "config" / "appearance.lua"
            cur_f = td_p / "cur_appearance.lua"
            managed_only = src_f.read_text(encoding="utf-8").replace("gaps_in = 6", "gaps_in = 14", 1)
            cur_f.write_text(managed_only, encoding="utf-8")
            m_diff = json.loads(run_rust("hypr-diff", ["diff", str(src_f), str(cur_f), "config/appearance.lua"]).stdout)
            self.assertEqual(m_diff["lines"], [])

            cur_f.write_text(managed_only + "-- custom\n", encoding="utf-8")
            d_res = run_rust("hypr-diff", ["diff", str(src_f), str(cur_f), "config/appearance.lua"])
            self.assertEqual(d_res.returncode, 0, d_res.stderr)
            d_json = json.loads(d_res.stdout)
            self.assertEqual(d_json["added"], 1)

            rules_src = REPO_ROOT / "defaults" / "hypr" / "config" / "rules.lua"
            rules_cur = td_p / "cur_rules.lua"
            rules_text = rules_src.read_text(encoding="utf-8")
            floating_block = (
                "-- paithosh:spawn-mode:start\n"
                "-- Mode: floating (new windows spawn floating & centered; existing windows stay unchanged)\n"
                "hl.window_rule({\n"
                '    name   = "paithosh-spawn-floating",\n'
                '    match  = { class = ".*" },\n'
                "    float  = true,\n"
                "    center = true,\n"
                "})\n"
                "-- paithosh:spawn-mode:end"
            )
            tiling_block = (
                "-- paithosh:spawn-mode:start\n"
                "-- Mode: tiling (new windows tile automatically with dwindle)\n"
                "-- paithosh:spawn-mode:end"
            )
            rules_cur.write_text(rules_text.replace(tiling_block, floating_block, 1), encoding="utf-8")
            r_diff = json.loads(run_rust("hypr-diff", ["diff", str(rules_src), str(rules_cur), "config/rules.lua"]).stdout)
            self.assertEqual(r_diff["lines"], [])
            self.assertEqual(r_diff["added"], 0)
            self.assertEqual(r_diff["deleted"], 0)

            rules_cur.write_text(rules_text.replace(tiling_block, floating_block, 1).rstrip() + "\n-- custom rule\n", encoding="utf-8")
            r_diff2 = json.loads(run_rust("hypr-diff", ["diff", str(rules_src), str(rules_cur), "config/rules.lua"]).stdout)
            self.assertEqual(r_diff2["added"], 1)

            mc_res = run_rust("mouse-ctl", ["move"])
            self.assertEqual(mc_res.returncode, 1)
            self.assertIn("Usage:", mc_res.stdout)

            wp_res = run_rust("wallpaper-color", [str(REPO_ROOT / "shell" / "assets" / "wallpapers" / "default.png"), "--mode", "gradient"])
            self.assertEqual(wp_res.returncode, 0, wp_res.stderr)
            wp_json = json.loads(wp_res.stdout)
            self.assertTrue(wp_json["ok"])
            self.assertEqual(wp_json["mode"], "Gradient")
            self.assertGreaterEqual(len(wp_json["refinedPalette"]), 10)

    def test_search_rank_daemon_and_files(self) -> None:
        # 1. One-shot rank: separator folding, acronym, Vietnamese diacritics, typo
        req = {
            "id": 7,
            "op": "rank",
            "query": "wifi",
            "items": [
                {"id": "wifi", "primary": "Wi-Fi", "secondary": "Wireless", "keywords": "network"},
                {"id": "vpn", "primary": "VPN & Proxy", "secondary": "WireGuard", "keywords": "proxy"},
            ],
        }
        r = run_rust("search", ["rank"], stdin_data=json.dumps(req))
        self.assertEqual(r.returncode, 0, r.stderr)
        resp = json.loads(r.stdout)
        self.assertEqual(resp["id"], 7)
        self.assertEqual([h["id"] for h in resp["hits"]], ["wifi"])
        self.assertEqual(resp["hits"][0]["ranges"], [[0, 5]])

        # 2. Persistent NDJSON daemon: multiple sequential requests
        ndjson = "\n".join([
            json.dumps({
                "id": 1,
                "op": "rank",
                "query": "vsc",
                "items": [
                    {"id": "code", "primary": "VS Code", "secondary": "Editor", "keywords": "dev"},
                    {"id": "vlc", "primary": "VLC Media Player", "secondary": "Video", "keywords": "media"},
                ],
            }),
            json.dumps({
                "id": 2,
                "op": "rank",
                "query": "tien dien",
                "items": [
                    {"id": "bill", "primary": "Tiền điện.pdf", "secondary": "", "keywords": ""},
                    {"id": "pic", "primary": "wallpaper.png", "secondary": "", "keywords": ""},
                ],
            }),
            json.dumps({"id": 3, "op": "quit"}),
        ]) + "\n"
        d = run_rust("search", ["daemon"], stdin_data=ndjson)
        self.assertEqual(d.returncode, 0, d.stderr)
        lines = [json.loads(ln) for ln in d.stdout.strip().splitlines() if ln.strip()]
        self.assertEqual(len(lines), 2)
        self.assertEqual([h["id"] for h in lines[0]["hits"]], ["code"])
        self.assertEqual([h["id"] for h in lines[1]["hits"]], ["bill"])
        self.assertEqual(lines[1]["hits"][0]["ranges"], [[0, 4], [5, 9]])

        # 3. Recursive file search with typo + hidden toggle
        with tempfile.TemporaryDirectory() as td:
            root_d = Path(td)
            (root_d / "ming-vanilla").mkdir()
            (root_d / "ming-vanilla" / ".ming-secret.txt").write_text("x", encoding="utf-8")
            (root_d / "Wallpapers").mkdir()

            f1 = run_rust("search", ["files", str(root_d), "mint"])
            self.assertEqual(f1.returncode, 0, f1.stderr)
            items1 = json.loads(f1.stdout)["items"]
            self.assertEqual([i["name"] for i in items1], ["ming-vanilla"])

            f2 = run_rust("search", ["files", str(root_d), "ming", "--hidden"])
            self.assertEqual(f2.returncode, 0, f2.stderr)
            names2 = {i["name"] for i in json.loads(f2.stdout)["items"]}
            self.assertEqual(names2, {"ming-vanilla", ".ming-secret.txt"})


class Test05SoftwareAndModules(unittest.TestCase):
    @staticmethod
    def _mk_stub(bin_dir: Path, name: str, script_body: str) -> None:
        p = bin_dir / name
        p.write_text("#!/usr/bin/env bash\nset -euo pipefail\n" + script_body, encoding="utf-8")
        p.chmod(p.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)

    def test_self_test_info_and_security_rejections(self) -> None:
        st = run_rust("software", ["--self-test"])
        self.assertEqual(st.returncode, 0, st.stderr)
        self.assertIn("self-test OK", st.stdout)

        with tempfile.TemporaryDirectory() as td:
            td_p = Path(td)
            mod_dir = td_p / "modules"
            env = dict(os.environ, PAITHOSH_MODULES_DIR=str(mod_dir), PAITHOSH_REPO_ROOT=str(REPO_ROOT))
            info = json.loads(run_rust("software", ["info"], env=env).stdout)
            self.assertEqual(info["runtimeDir"], str(mod_dir))
            self.assertEqual(info["catalogDir"], str(REPO_ROOT / "modules"))

            for bad_id in ("../evil", "settings", "Music"):
                r = run_rust("software", ["install", "--source", "modules", bad_id], env=env)
                self.assertNotEqual(r.returncode, 0)
                self.assertFalse(json.loads(r.stdout.strip().splitlines()[-1])["ok"])

            for bad_pkg in ("mpv;rm", "-badflag", "pkg/../evil"):
                r = run_rust("software", ["install", "--source", "system", bad_pkg], env=env)
                self.assertNotEqual(r.returncode, 0)
                self.assertFalse(json.loads(r.stdout.strip().splitlines()[-1])["ok"])

    def test_music_module_install_remove_deps_and_config_preservation(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            td_p = Path(td)
            bin_dir = td_p / "bin"
            bin_dir.mkdir()
            for tool in ("bash", "sh", "mkdir", "printf"):
                real = shutil.which(tool)
                if real:
                    (bin_dir / tool).symlink_to(real)

            log_file = td_p / "pkg_calls.log"
            self._mk_stub(
                bin_dir,
                "dnf5",
                f'echo "dnf5 $*" >> "{log_file}"\necho "Installed $*"\n',
            )

            cfg_home = td_p / "cfg"
            (cfg_home / "paithosh").mkdir(parents=True)
            mix_cfg = cfg_home / "paithosh" / "mixcloud.json"
            mix_cfg.write_text('{"volume":77}', encoding="utf-8")
            runtime_dir = td_p / "runtime_modules"

            base_env = {
                "HOME": str(td_p),
                "XDG_CONFIG_HOME": str(cfg_home),
                "PATH": str(bin_dir),
                "PAITHOSH_MOCK_OS": "fedora",
                "PAITHOSH_NO_PKEXEC": "1",
                "PAITHOSH_MODULES_DIR": str(runtime_dir),
                "PAITHOSH_REPO_ROOT": str(REPO_ROOT),
            }

            # Case A: missing required deps (mpv & yt-dlp) -> must invoke dnf5 install
            mods_before = json.loads(run_rust("software", ["modules"], env=base_env).stdout)
            music_b = next(m for m in mods_before if m["id"] == "music")
            self.assertFalse(music_b["installed"])
            self.assertEqual(set(music_b["missingPackages"]), {"mpv", "yt-dlp"})

            inst = run_rust("software", ["install", "--source", "modules", "music"], env=base_env)
            self.assertEqual(inst.returncode, 0, inst.stderr + inst.stdout)
            events = [json.loads(ln) for ln in inst.stdout.strip().splitlines()]
            self.assertTrue(events[-1]["ok"])
            self.assertIn("dnf5 install -y -- mpv yt-dlp", log_file.read_text(encoding="utf-8"))

            daemon_dst = runtime_dir / "music" / "scripts" / "paithosh-mixcloud.py"
            self.assertTrue(daemon_dst.is_file())
            self.assertTrue(os.access(daemon_dst, os.X_OK))

            # Remove preserves system deps and mixcloud.json
            rem = run_rust("software", ["remove", "--source", "modules", "music"], env=base_env)
            self.assertEqual(rem.returncode, 0, rem.stderr + rem.stdout)
            self.assertFalse((runtime_dir / "music").exists())
            self.assertEqual(mix_cfg.read_text(encoding="utf-8"), '{"volume":77}')

            # Case B: satisfied deps -> zero dnf5 calls!
            log_file.unlink()
            self._mk_stub(bin_dir, "mpv", "exit 0\n")
            self._mk_stub(bin_dir, "yt-dlp", "exit 0\n")
            inst2 = run_rust("software", ["install", "--source", "modules", "music"], env=base_env)
            self.assertEqual(inst2.returncode, 0, inst2.stderr + inst2.stdout)
            self.assertFalse(log_file.exists(), "must not invoke pkg manager when deps are already satisfied")

    def test_cross_distro_fedora_arch_debian_and_flatpak_appstream_mocks(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            td_p = Path(td)
            desktop_dir = td_p / "applications"
            desktop_dir.mkdir()
            (desktop_dir / "kitty.desktop").write_text(
                "[Desktop Entry]\nType=Application\nName=Kitty\nComment=Fast terminal\nCategories=System;\nExec=kitty\n",
                encoding="utf-8",
            )
            (desktop_dir / "org.mozilla.firefox.desktop").write_text(
                "[Desktop Entry]\nType=Application\nName=Firefox\nExec=flatpak run org.mozilla.firefox\nX-Flatpak=org.mozilla.firefox\n",
                encoding="utf-8",
            )

            appstream_dir = td_p / "appstream" / "flathub" / "x86_64" / "active"
            appstream_dir.mkdir(parents=True)
            (appstream_dir / "appstream.xml").write_text(
                '<components><component type="desktop-application"><id>org.videolan.VLC</id><name>VLC</name><summary>Media Player</summary><releases><release version="3.0.24"/></releases></component></components>',
                encoding="utf-8",
            )
            fed_as = td_p / "appstream" / "fedora" / "x86_64"
            fed_as.mkdir(parents=True)
            with gzip.open(fed_as / "appstream.xml.gz", "wt", encoding="utf-8") as gz:
                gz.write('<components><component type="desktop"><id>org.gimp.GIMP</id><name>GIMP</name><summary>Image Editor</summary></component></components>')

            cases = [
                ("fedora", "dnf5", {
                    "dnf5": 'if [ "${1:-}" = "search" ]; then printf "Matched fields: name\\n vlc.x86_64\\tVLC media player\\n"; else echo "FED:$*" >> "$PAITHOSH_MOCK_LOG"; fi\n',
                    "rpm": 'printf "kitty\\t0.51.1\\tTerminal\\n"\n',
                }, "vlc", "FED:install -y -- vlc"),
                ("arch", "pacman", {
                    "pacman": 'if [ "${1:-}" = "-Qo" ]; then printf "%s is owned by kitty 0.51.1\\n" "$2"; elif [ "${1:-}" = "-Ss" ]; then printf "extra/vlc 3.0.21-1\\n    VLC player\\n"; else echo "ARCH:$*" >> "$PAITHOSH_MOCK_LOG"; fi\n',
                }, "vlc", "ARCH:-S --needed --noconfirm -- vlc"),
                ("debian", "apt", {
                    "apt-cache": 'printf "vlc - multimedia player\\n"\n',
                    "apt-get": 'echo "DEB:$*" >> "$PAITHOSH_MOCK_LOG"\n',
                    "dpkg": 'printf "kitty: %s\\n" "$2"\n',
                }, "vlc", "DEB:install -y -- vlc"),
            ]

            for mock_os, expected_mgr, stubs, query, expected_call in cases:
                sub_dir = td_p / f"case_{mock_os}"
                bin_dir = sub_dir / "bin"
                bin_dir.mkdir(parents=True)
                for tool in ("bash", "sh", "printf"):
                    real = shutil.which(tool)
                    if real:
                        (bin_dir / tool).symlink_to(real)
                for name, body in stubs.items():
                    self._mk_stub(bin_dir, name, body)
                self._mk_stub(
                    bin_dir,
                    "flatpak",
                    'if [ "${1:-}" = "remotes" ]; then printf "flathub\\tsystem\\n"; '
                    'elif [ "${1:-}" = "list" ]; then printf "org.videolan.VLC\\tVLC\\t3.0.24\\tPlayer\\tflathub\\tsystem\\n"; '
                    'elif [ "${1:-}" = "search" ]; then printf "org.videolan.VLC\\tVLC\\tMedia player\\t3.0.24\\tflathub\\n"; '
                    'else echo "FP:$*" >> "$PAITHOSH_MOCK_LOG"; fi\n',
                )
                call_log = sub_dir / "calls.log"
                env = {
                    "HOME": str(td_p),
                    "PATH": str(bin_dir),
                    "PAITHOSH_MOCK_OS": mock_os,
                    "PAITHOSH_NO_PKEXEC": "1",
                    "PAITHOSH_MODULES_DIR": str(sub_dir / "mods"),
                    "PAITHOSH_REPO_ROOT": str(REPO_ROOT),
                    "PAITHOSH_SYSTEM_DESKTOP_DIRS": str(desktop_dir),
                    "PAITHOSH_FLATPAK_APPSTREAM_DIR": str(td_p / "appstream"),
                    "PAITHOSH_MOCK_LOG": str(call_log),
                }

                info = json.loads(run_rust("software", ["info"], env=env).stdout)
                self.assertEqual(info["pkgMgr"], expected_mgr)

                listed = json.loads(run_rust("software", ["list", "--source", "all"], env=env).stdout)
                sys_ids = [it["id"] for it in listed if it["source"] == "system"]
                self.assertEqual(sys_ids, ["kitty"], f"Flatpak desktop should be filtered on {mock_os}")
                fp_ids = [it["id"] for it in listed if it["source"] == "flatpak"]
                self.assertEqual(fp_ids, ["org.videolan.VLC"])

                searched = json.loads(run_rust("software", ["search", query, "--source", "all"], env=env).stdout)
                self.assertTrue(any(it["source"] == "system" and it["id"] == "vlc" for it in searched), mock_os)
                self.assertTrue(any(it["source"] == "flatpak" and it["id"] == "org.videolan.VLC" for it in searched), mock_os)

                # Local AppStream XML path (without PAITHOSH_MOCK_OS) finds both .xml and .xml.gz
                app_env = dict(env)
                app_env.pop("PAITHOSH_MOCK_OS")
                gimp_hits = json.loads(run_rust("software", ["search", "gimp", "--source", "flatpak"], env=app_env).stdout)
                self.assertTrue(any(it["id"] == "org.gimp.GIMP" for it in gimp_hits))
                featured = json.loads(run_rust("software", ["featured", "--source", "flatpak", "--sort", "popular", "--limit", "6"], env=app_env).stdout)
                self.assertTrue(any(it["id"] == "org.gimp.GIMP" for it in featured))

                inst_sys = run_rust("software", ["install", "--source", "system", "vlc"], env=env)
                self.assertEqual(inst_sys.returncode, 0, inst_sys.stdout + inst_sys.stderr)
                inst_fp = run_rust("software", ["install", "--source", "flatpak", "org.videolan.VLC"], env=env)
                self.assertEqual(inst_fp.returncode, 0, inst_fp.stdout + inst_fp.stderr)
                rem_fp = run_rust("software", ["remove", "--source", "flatpak", "org.videolan.VLC"], env=env)
                self.assertEqual(rem_fp.returncode, 0, rem_fp.stdout + rem_fp.stderr)
                log_txt = call_log.read_text(encoding="utf-8")
                self.assertIn(expected_call, log_txt)
                self.assertIn("FP:install -y --noninteractive --system flathub org.videolan.VLC", log_txt)
                self.assertIn("FP:uninstall -y --noninteractive org.videolan.VLC", log_txt)

    def test_module_manifests_declare_required_deps(self) -> None:
        dl_manifest = json.loads((REPO_ROOT / "modules" / "downloads" / "module.json").read_text(encoding="utf-8"))
        dl_deps = {d["id"]: d for d in dl_manifest.get("dependencies", []) if isinstance(d, dict)}
        self.assertIn("cargo", dl_deps, "modules/downloads/module.json must declare cargo dependency")
        self.assertTrue(dl_deps["cargo"].get("required"), "cargo dependency in downloads module must be required")

        tr_manifest = json.loads((REPO_ROOT / "modules" / "translator" / "module.json").read_text(encoding="utf-8"))
        tr_deps = {d["id"]: d for d in tr_manifest.get("dependencies", []) if isinstance(d, dict)}
        self.assertIn("slurp", tr_deps, "modules/translator/module.json must declare slurp dependency")


class TestModuleWatch(unittest.TestCase):
    def test_module_watch_syncs_installed_module(self) -> None:
        import select
        import time

        with tempfile.TemporaryDirectory(prefix="paithosh_mw_") as tmp:
            tmp_path = Path(tmp)
            repo = tmp_path / "repo"
            cat_inst = repo / "modules" / "demo"
            cat_uninst = repo / "modules" / "uninst"
            cat_inst.mkdir(parents=True)
            cat_uninst.mkdir(parents=True)

            manifest = {
                "id": "demo",
                "name": "Demo",
                "version": "1.0.0",
                "entryView": "DemoView.qml",
                "entryService": "DemoService.qml",
            }
            (cat_inst / "module.json").write_text(json.dumps(manifest), encoding="utf-8")
            (cat_inst / "DemoView.qml").write_text("// view v1\n", encoding="utf-8")
            (cat_inst / "DemoService.qml").write_text("// svc v1\n", encoding="utf-8")
            (cat_uninst / "module.json").write_text(json.dumps({"id": "uninst", "name": "Uninst"}), encoding="utf-8")
            (cat_uninst / "UninstView.qml").write_text("// v1\n", encoding="utf-8")

            xdg_data = tmp_path / "xdg_data"
            runtime_demo = xdg_data / "paithosh-modules" / "demo"
            runtime_demo.mkdir(parents=True)
            (runtime_demo / "DemoView.qml").write_text("// view v1\n", encoding="utf-8")

            env = dict(os.environ)
            env["XDG_DATA_HOME"] = str(xdg_data)

            proc = subprocess.Popen(
                [str(RUST_BIN), "__internal", "module-watch", "--repo", str(repo)],
                env=env,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                text=True,
            )
            try:
                time.sleep(0.15)
                # Edit uninstalled module: should not sync or emit
                (cat_uninst / "UninstView.qml").write_text("// v2\n", encoding="utf-8")
                time.sleep(0.45)
                self.assertFalse((xdg_data / "paithosh-modules" / "uninst").exists())

                # Edit installed module view: should sync & emit kind == "view"
                (cat_inst / "DemoView.qml").write_text("// view v2\n", encoding="utf-8")
                assert proc.stdout is not None
                rlist, _, _ = select.select([proc.stdout], [], [], 3.0)
                self.assertTrue(rlist, "Timed out waiting for module-watch view event")
                ev1 = json.loads(proc.stdout.readline())
                self.assertEqual(ev1["event"], "reloaded")
                self.assertEqual(ev1["moduleId"], "demo")
                self.assertEqual(ev1["kind"], "view")
                self.assertEqual((runtime_demo / "DemoView.qml").read_text(encoding="utf-8"), "// view v2\n")

                # Edit installed module service: should sync & emit kind == "service"
                (cat_inst / "DemoService.qml").write_text("// svc v2\n", encoding="utf-8")
                rlist, _, _ = select.select([proc.stdout], [], [], 3.0)
                self.assertTrue(rlist, "Timed out waiting for module-watch service event")
                ev2 = json.loads(proc.stdout.readline())
                self.assertEqual(ev2["moduleId"], "demo")
                self.assertEqual(ev2["kind"], "service")
                self.assertEqual((runtime_demo / "DemoService.qml").read_text(encoding="utf-8"), "// svc v2\n")
            finally:
                proc.terminate()
                proc.wait(timeout=3)
                if proc.stdout:
                    proc.stdout.close()
                if proc.stderr:
                    proc.stderr.close()


class TestBlatantOpt(unittest.TestCase):
    def test_blatant_opt_status_and_stop(self) -> None:
        with tempfile.TemporaryDirectory(prefix="paithosh_bo_") as tmp:
            env = dict(os.environ)
            env["XDG_RUNTIME_DIR"] = tmp
            env.pop("PAISHO_MANAGED", None)
            env.pop("PAISHO_SUSPEND_PROTOCOL", None)

            st = run_rust("blatant-opt", ["status"], env=env)
            self.assertEqual(st.returncode, 0, st.stdout + st.stderr)
            data = json.loads(st.stdout)
            self.assertFalse(data["running"])
            self.assertFalse(data["suspended"])
            self.assertTrue(data["supervisorReady"])
            self.assertIsInstance(data["keepServices"], bool)

            env["PAISHO_MANAGED"] = "1"
            st_old = run_rust("blatant-opt", ["status"], env=env)
            self.assertEqual(st_old.returncode, 0)
            self.assertFalse(json.loads(st_old.stdout)["supervisorReady"])

            stop_res = run_rust("blatant-opt", ["stop"], env=env)
            self.assertEqual(stop_res.returncode, 0, stop_res.stdout + stop_res.stderr)


class TestRemoteDesktop(unittest.TestCase):
    def test_remote_desktop_status_apply_config_and_pin_validation(self) -> None:
        with tempfile.TemporaryDirectory(prefix="paithosh_rd_") as tmp:
            env = dict(os.environ)
            env["HOME"] = tmp
            env["XDG_CONFIG_HOME"] = str(Path(tmp) / ".config")
            env["XDG_RUNTIME_DIR"] = str(Path(tmp) / "run")
            Path(env["XDG_RUNTIME_DIR"]).mkdir(parents=True, exist_ok=True)

            st = run_rust("remote-desktop", ["status"], env=env)
            self.assertEqual(st.returncode, 0, st.stdout + st.stderr)
            st_data = json.loads(st.stdout)
            self.assertIn("available", st_data)
            self.assertIn("running", st_data)
            self.assertEqual(st_data["virtualOutput"], "PAITHOSH-VIRTUAL")

            cfg_payload = json.dumps({
                "autoStart": True,
                "preset": "high_quality",
                "requireLanEncryption": True,
                "webUiLocalOnly": True,
                "upnpEnabled": False,
                "lockOnDisconnect": True,
                "encoder": "vaapi",
                "capture": "wlr",
                "port": 47989,
                "maxBitrateMbps": 60,
                "vdLayoutMode": "extend-left",
                "vdResolutionMode": "fixed",
                "vdResolution": "2560x1440",
                "vdRefreshRate": 90,
                "vdScale": 1.25,
                "vdOrientation": "portrait",
            })
            ap = run_rust("remote-desktop", ["apply-config", cfg_payload], env=env)
            self.assertEqual(ap.returncode, 0, ap.stdout + ap.stderr)
            self.assertTrue(json.loads(ap.stdout)["ok"])

            sun_conf = Path(env["XDG_CONFIG_HOME"]) / "sunshine" / "sunshine.conf"
            self.assertTrue(sun_conf.is_file())
            conf_txt = sun_conf.read_text(encoding="utf-8")
            self.assertIn("output_name = PAITHOSH-VIRTUAL", conf_txt)
            self.assertIn("capture = wlr", conf_txt)
            self.assertIn("lan_encryption_mode = 2", conf_txt)
            self.assertIn("origin_web_ui_allowed = pc", conf_txt)
            self.assertIn("upnp = disabled", conf_txt)
            self.assertIn("max_bitrate = 60000", conf_txt)
            self.assertIn("__internal remote-desktop prep-connect", conf_txt)
            self.assertIn("__internal remote-desktop prep-disconnect", conf_txt)

            bad_pin = run_rust("remote-desktop", ["pair", "--pin", "12a4", "--name", "Phone"], env=env)
            self.assertEqual(bad_pin.returncode, 2)
            self.assertFalse(json.loads(bad_pin.stdout)["ok"])

    def test_software_local_apps(self):
        with tempfile.TemporaryDirectory() as td:
            td_p = Path(td)
            env = os.environ.copy()
            env["HOME"] = str(td_p)
            env["XDG_CONFIG_HOME"] = str(td_p / "config")
            env["XDG_DATA_HOME"] = str(td_p / "share")

            src_file = td_p / "Demo_App.sh"
            src_file.write_text("#!/bin/sh\necho demo\n", encoding="utf-8")

            add_res = run_rust("software", ["local-add", str(src_file)], env=env)
            self.assertEqual(add_res.returncode, 0, add_res.stdout + add_res.stderr)
            add_data = json.loads(add_res.stdout)
            self.assertTrue(add_data["ok"])
            item = add_data["item"]
            self.assertEqual(item["id"], "demo-app")
            self.assertEqual(item["name"], "Demo App")
            expected_exec = td_p / "config" / "paithosh" / "apps" / "demo-app" / "Demo_App.sh"
            self.assertEqual(Path(item["execPath"]), expected_exec)
            self.assertTrue(expected_exec.is_file())
            self.assertTrue(os.access(expected_exec, os.X_OK))
            self.assertTrue(Path(item["desktopPath"]).is_file())

            list_res = run_rust("software", ["local-list"], env=env)
            self.assertEqual(list_res.returncode, 0, list_res.stdout + list_res.stderr)
            listed = json.loads(list_res.stdout)
            self.assertEqual(len(listed), 1)
            self.assertEqual(listed[0]["id"], "demo-app")

            inst_res = run_rust("software", ["list", "--source", "local"], env=env)
            self.assertEqual(inst_res.returncode, 0, inst_res.stdout + inst_res.stderr)
            inst_items = json.loads(inst_res.stdout)
            self.assertEqual(len(inst_items), 1)
            self.assertEqual(inst_items[0]["source"], "local")

            rm_res = run_rust("software", ["remove", "--source", "local", "demo-app"], env=env)
            self.assertEqual(rm_res.returncode, 0, rm_res.stdout + rm_res.stderr)
            self.assertFalse(expected_exec.parent.exists())
            self.assertFalse(Path(item["desktopPath"]).exists())


class Test09Tailscale(unittest.TestCase):
    def test_tailscale_status_json_and_core_package_audit(self) -> None:
        st_res = run_rust("tailscale", ["status"])
        self.assertEqual(st_res.returncode, 0, st_res.stdout + st_res.stderr)
        data = json.loads(st_res.stdout)
        for key in (
            "installed",
            "daemonRunning",
            "operatorReady",
            "backendState",
            "loggedIn",
            "connected",
            "selfIp",
            "selfDns",
            "shieldsUp",
            "acceptRoutes",
            "allowLanAccess",
            "peerRelay",
            "peers",
            "error",
        ):
            self.assertIn(key, data)
        self.assertIsInstance(data["peers"], list)

        audit_sh = REPO_ROOT / "installer" / "lib" / "audit.sh"
        for os_id in ("arch", "fedora", "debian"):
            env = dict(os.environ)
            env["PAITHOSH_MOCK_OS"] = os_id
            proc = subprocess.run(
                ["bash", "-c", f'source "{audit_sh}" && audit_json'],
                env=env,
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(proc.returncode, 0, proc.stderr)
            audit_data = json.loads(proc.stdout)
            ts_pkgs = [p for p in audit_data.get("packages", []) if p.get("id") == "tailscale"]
            self.assertEqual(len(ts_pkgs), 1, f"Missing tailscale in audit_json for {os_id}")
            self.assertEqual(ts_pkgs[0]["group"], "core")
            self.assertTrue(ts_pkgs[0]["required"])
            self.assertEqual(ts_pkgs[0]["pkg"], "tailscale")


class Test10AgentHelper(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.bin_path = str(RUST_BIN)

    def test_agent_helper_hooks_and_roundtrip(self) -> None:
        res = subprocess.run(
            [self.bin_path, "__internal", "agent-helper", "--help"],
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn("daemon", res.stdout)

        with tempfile.TemporaryDirectory() as tmp:
            env = dict(os.environ)
            env["HOME"] = tmp
            sock_path = os.path.join(tmp, "ah.sock")
            env["PAITHOSH_AGENT_HELPER_SOCK"] = sock_path

            # Fail-open when daemon is offline
            hook_off = subprocess.run(
                [self.bin_path, "__internal", "agent-helper", "hook"],
                input='{"hookEventName":"Stop","conversationId":"c1"}\n',
                env=env,
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(hook_off.returncode, 0, hook_off.stderr)
            self.assertEqual(hook_off.stdout.strip(), "{}")

            # install-hooks & uninstall-hooks preserve existing keys
            hooks_file = Path(tmp) / ".gemini" / "config" / "hooks.json"
            hooks_file.parent.mkdir(parents=True, exist_ok=True)
            hooks_file.write_text('{"keep-me":{"Stop":[]}}\n', encoding="utf-8")

            inst = subprocess.run([self.bin_path, "__internal", "agent-helper", "install-hooks"], env=env, capture_output=True, text=True, check=False)
            self.assertEqual(inst.returncode, 0, inst.stderr)
            data = json.loads(hooks_file.read_text(encoding="utf-8"))
            self.assertIn("keep-me", data)
            self.assertIn("paithosh-agent-helper", data)

            uninst = subprocess.run([self.bin_path, "__internal", "agent-helper", "uninstall-hooks"], env=env, capture_output=True, text=True, check=False)
            self.assertEqual(uninst.returncode, 0, uninst.stderr)
            data2 = json.loads(hooks_file.read_text(encoding="utf-8"))
            self.assertIn("keep-me", data2)
            self.assertNotIn("paithosh-agent-helper", data2)

            # Live daemon roundtrip: ask_question + reply
            daemon = subprocess.Popen(
                [self.bin_path, "__internal", "agent-helper", "daemon"],
                env=env,
                stdin=subprocess.PIPE,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                text=True,
            )
            try:
                assert daemon.stdout is not None and daemon.stdin is not None
                init_state = json.loads(daemon.stdout.readline())
                self.assertEqual(init_state["event"], "state")

                q_payload = json.dumps({
                    "hookEventName": "PreToolUse",
                    "conversationId": "conv-1",
                    "cwd": tmp,
                    "toolCall": {
                        "id": "t1",
                        "name": "ask_question",
                        "args": {"questions": [{"question": "Pick one?", "options": ["A", "B"]}]},
                    },
                })
                hook_proc = subprocess.Popen(
                    [self.bin_path, "__internal", "agent-helper", "hook"],
                    env=env,
                    stdin=subprocess.PIPE,
                    stdout=subprocess.PIPE,
                    stderr=subprocess.PIPE,
                    text=True,
                )
                assert hook_proc.stdin is not None
                hook_proc.stdin.write(q_payload)
                hook_proc.stdin.close()
                hook_proc.stdin = None

                pending_state = None
                for _ in range(5):
                    st = json.loads(daemon.stdout.readline())
                    if st.get("pendingQuestions"):
                        pending_state = st
                        break
                self.assertIsNotNone(pending_state)
                req_id = pending_state["pendingQuestions"][0]["requestId"]

                daemon.stdin.write(json.dumps({"cmd": "reply", "requestId": req_id, "answers": {"0": "A"}}) + "\n")
                daemon.stdin.flush()

                out, err = hook_proc.communicate(timeout=5)
                self.assertEqual(hook_proc.returncode, 0, err)
                decision = json.loads(out.strip())
                self.assertEqual(decision["decision"], "deny")
                self.assertIn("Pick one? -> A", decision["reason"])
            finally:
                daemon.terminate()
                daemon.wait(timeout=5)

    def test_agent_helper_theme_sync_writes_plugin(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            cache_dir = Path(tmp) / "cache" / "paithosh"
            cache_dir.mkdir(parents=True, exist_ok=True)
            (cache_dir / "theme-colors.json").write_text(
                json.dumps({
                    "accent": "#78a1d4",
                    "accent2": "#78a1d4",
                    "border": "#2e353b",
                    "isDark": True,
                    "pillBg": "#030508",
                    "surfaceBg": "#080e13",
                    "text": "#f1f6f9",
                    "textMuted": "#71767a",
                    "textSub": "#989ea2",
                }),
                encoding="utf-8",
            )
            env = dict(os.environ, HOME=tmp, XDG_CACHE_HOME=str(Path(tmp) / "cache"))
            res = subprocess.run(
                [self.bin_path, "__internal", "agent-helper", "sync-theme"],
                env=env,
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(res.returncode, 0, res.stderr)

            plugin_dir = Path(tmp) / ".gemini" / "config" / "plugins" / "paithosh-theme"
            plugin_meta = json.loads((plugin_dir / "plugin.json").read_text(encoding="utf-8"))
            self.assertEqual(plugin_meta["name"], "paithosh-theme")

            theme_data = json.loads((plugin_dir / "themes" / "paithosh-sync.json").read_text(encoding="utf-8"))
            self.assertEqual(theme_data["label"], "Paithosh Sync")
            self.assertEqual(theme_data["mode"], "dark")
            self.assertNotIn("wallpapers", theme_data)
            for key in ("background", "foreground", "primary", "primaryForeground", "codeForeground"):
                val = theme_data["seeds"][key]
                self.assertEqual(len(val), 7, f"{key} must be opaque #rrggbb: {val}")
                self.assertTrue(val.startswith("#"))


class TestKeyMonitor(unittest.TestCase):
    def test_keyshow_script_help_and_module_manifest(self) -> None:
        script = REPO_ROOT / "modules" / "keyshow" / "scripts" / "paithosh-keyshow.py"
        r = subprocess.run(["python3", str(script), "--help"], capture_output=True, text=True, check=False)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("paithosh-keyshow.py", r.stdout)

        with tempfile.TemporaryDirectory() as td:
            env = dict(os.environ, PAITHOSH_MODULES_DIR=td, PAITHOSH_REPO_ROOT=str(REPO_ROOT))
            mods = json.loads(run_rust("software", ["modules"], env=env).stdout)
            ks = next((m for m in mods if m["id"] == "keyshow"), None)
            self.assertIsNotNone(ks, "keyshow module missing from catalog")
            self.assertEqual(ks["name"], "KeyShow")
            self.assertEqual(ks["icon"], "keyboard")


class TestOpenFile(unittest.TestCase):
    def _make_stub_bin(self, bin_dir: Path, name: str, log_path: Path, exit_code: int = 0) -> None:
        script = bin_dir / name
        script.write_text(
            f"#!{sys.executable}\n"
            f"import json, sys\n"
            f"with open({str(log_path)!r}, 'a', encoding='utf-8') as f:\n"
            f"    f.write(json.dumps({{'bin': {name!r}, 'args': sys.argv[1:]}}) + '\\n')\n"
            f"raise SystemExit({exit_code})\n",
            encoding="utf-8",
        )
        script.chmod(0o755)

    def _read_log(self, log_path: Path) -> list[dict]:
        if not log_path.exists():
            return []
        return [json.loads(line) for line in log_path.read_text(encoding="utf-8").splitlines() if line.strip()]

    def test_help_and_invalid_flag_and_missing_path(self) -> None:
        r_help = run_rust("file", ["--help"])
        self.assertEqual(r_help.returncode, 0, r_help.stderr)
        self.assertIn("Usage: paithosh file", r_help.stdout)

        r_flag = run_rust("file", ["--bogus"])
        self.assertEqual(r_flag.returncode, 2)

        with tempfile.TemporaryDirectory() as td:
            missing = Path(td) / "no-such-folder"
            r_miss = run_rust("file", [str(missing)])
            self.assertEqual(r_miss.returncode, 1)
            self.assertFalse(missing.exists())

    def test_dir_uri_file_and_detach_dispatch_to_qs(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            bin_dir = root / "bin"
            shell_dir = root / "shell"
            target_dir = root / "My Skins"
            bin_dir.mkdir()
            shell_dir.mkdir()
            target_dir.mkdir()
            (shell_dir / "shell.qml").write_text("// stub\n", encoding="utf-8")
            target_file = target_dir / "skin.ini"
            target_file.write_text("[General]\n", encoding="utf-8")
            log_path = root / "calls.jsonl"
            self._make_stub_bin(bin_dir, "qs", log_path, exit_code=0)

            env = dict(
                os.environ,
                PATH=f"{bin_dir}:{os.environ.get('PATH', '')}",
                PAITHOSH_SHELL_DIR=str(shell_dir),
            )

            # 1) file:// URI with %20
            uri = f"file://{str(target_dir).replace(' ', '%20')}"
            r_uri = run_rust("file", [uri], env=env)
            self.assertEqual(r_uri.returncode, 0, r_uri.stderr)

            # 2) regular file -> parent dir + selectPath + --detach
            r_file = run_rust("file", ["--detach", str(target_file)], env=env)
            self.assertEqual(r_file.returncode, 0, r_file.stderr)

            calls = self._read_log(log_path)
            self.assertEqual(len(calls), 3, calls)
            self.assertEqual(
                calls[0]["args"],
                ["ipc", "-p", str(shell_dir), "call", "paithosh", "openFilesAt", str(target_dir.resolve()), ""],
            )
            self.assertEqual(
                calls[1]["args"],
                [
                    "ipc",
                    "-p",
                    str(shell_dir),
                    "call",
                    "paithosh",
                    "openFilesAt",
                    str(target_dir.resolve()),
                    str(target_file.resolve()),
                ],
            )
            self.assertEqual(
                calls[2]["args"],
                ["ipc", "-p", str(shell_dir), "call", "paithosh", "detachApp", "files"],
            )

    def test_falls_back_to_dolphin_when_qs_fails(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            bin_dir = root / "bin"
            shell_dir = root / "shell"
            target_dir = root / "folder"
            bin_dir.mkdir()
            shell_dir.mkdir()
            target_dir.mkdir()
            (shell_dir / "shell.qml").write_text("// stub\n", encoding="utf-8")
            log_path = root / "calls.jsonl"
            self._make_stub_bin(bin_dir, "qs", log_path, exit_code=1)
            self._make_stub_bin(bin_dir, "dolphin", log_path, exit_code=0)

            env = dict(
                os.environ,
                PATH=str(bin_dir),
                PAITHOSH_SHELL_DIR=str(shell_dir),
            )
            r = run_rust("file", [str(target_dir)], env=env)
            self.assertEqual(r.returncode, 0, r.stderr)

            # Wait briefly for detached fallback process to write log
            import time
            deadline = time.time() + 2.0
            calls = []
            while time.time() < deadline:
                calls = self._read_log(log_path)
                if len(calls) >= 2:
                    break
                time.sleep(0.05)

            self.assertEqual([c["bin"] for c in calls], ["qs", "dolphin"])
            self.assertEqual(calls[1]["args"], [str(target_dir.resolve())])


class TestOpenUrl(unittest.TestCase):
    def _make_qs_stub(self, bin_dir: Path, log_path: Path) -> None:
        script = bin_dir / "qs"
        script.write_text(
            f"#!{sys.executable}\n"
            f"import json, sys\n"
            f"with open({str(log_path)!r}, 'a', encoding='utf-8') as f:\n"
            f"    f.write(json.dumps(sys.argv[1:]) + '\\n')\n",
            encoding="utf-8",
        )
        script.chmod(0o755)

    def _read_log(self, log_path: Path) -> list[list[str]]:
        if not log_path.exists():
            return []
        return [json.loads(line) for line in log_path.read_text(encoding="utf-8").splitlines() if line.strip()]

    def test_rejects_query_fragment_extra_segments_encoded_separators_and_reserved_ids(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            bin_dir = root / "bin"
            shell_dir = root / "shell"
            bin_dir.mkdir()
            shell_dir.mkdir()
            (shell_dir / "shell.qml").write_text("// stub\n", encoding="utf-8")
            log_path = root / "calls.jsonl"
            self._make_qs_stub(bin_dir, log_path)
            env = dict(os.environ, PATH=f"{bin_dir}:{os.environ.get('PATH', '')}", PAITHOSH_SHELL_DIR=str(shell_dir))

            invalid_uris = (
                "paithosh://software/music?ref=web",
                "paithosh://software/music#top",
                "paithosh://software/music/extra",
                "paithosh://software/music%2Fextra",
                "paithosh://software/music%3Ffoo=1",
                "paithosh://software/music%23frag",
                "paithosh://software/..%2Fetc",
                "paithosh://software/settings",
                "paithosh://software/files",
                "paithosh://software/software",
            )
            for uri in invalid_uris:
                res = run_rust("open-url", [uri], env=env)
                self.assertNotEqual(res.returncode, 0, f"Expected rejection for {uri!r}, got exit 0")
            self.assertEqual(self._read_log(log_path), [], "qs must not be invoked for invalid URIs")

    def test_valid_software_uri_dispatches_request_module_install(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            bin_dir = root / "bin"
            shell_dir = root / "shell"
            bin_dir.mkdir()
            shell_dir.mkdir()
            (shell_dir / "shell.qml").write_text("// stub\n", encoding="utf-8")
            log_path = root / "calls.jsonl"
            self._make_qs_stub(bin_dir, log_path)
            env = dict(os.environ, PATH=f"{bin_dir}:{os.environ.get('PATH', '')}", PAITHOSH_SHELL_DIR=str(shell_dir))

            res = run_rust("open-url", ["paithosh://software/music"], env=env)
            self.assertEqual(res.returncode, 0, res.stderr)
            self.assertEqual(
                self._read_log(log_path),
                [["ipc", "-p", str(shell_dir), "call", "paithosh", "requestModuleInstall", "music"]],
            )


class TestCommandPaletteCli(unittest.TestCase):
    def test_help_hides_internal_daemons_and_version_and_respects_no_color(self) -> None:
        cmds = json.loads((REPO_ROOT / "shell" / "commands.json").read_text(encoding="utf-8"))
        env = dict(os.environ, NO_COLOR="1")
        r = subprocess.run([str(RUST_BIN), "--help"], env=env, capture_output=True, text=True, check=False)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertNotIn("0.1.0", r.stdout)
        self.assertNotIn("--version", r.stdout)
        self.assertNotIn("\x1b[", r.stdout)
        for hidden in ("drag-window", "cursor-daemon", "discord-rpc", "theme-sync", "hypr-diff", "module-watch", "blatant-opt"):
            self.assertNotIn(hidden, r.stdout, f"hidden daemon leaked in --help: {hidden}")
        for c in cmds:
            self.assertIn(c["name"], r.stdout, f"missing command in --help: {c['name']}")

        for flag in ("--version", "-V"):
            rv = subprocess.run([str(RUST_BIN), flag], capture_output=True, text=True, check=False)
            self.assertNotEqual(rv.returncode, 0, f"{flag} should be rejected")

    def test_theme_sync_writes_cache_and_pty_help_uses_theme_ansi(self) -> None:
        import pty
        import select

        with tempfile.TemporaryDirectory() as td:
            home = Path(td)
            env = dict(
                os.environ,
                HOME=str(home),
                XDG_CONFIG_HOME=str(home / ".config"),
                XDG_DATA_HOME=str(home / ".local" / "share"),
                XDG_CACHE_HOME=str(home / ".cache"),
                TERM="xterm-256color",
            )
            env.pop("NO_COLOR", None)
            ts = run_rust("theme-sync", ["--preset", "Nord Frost", "--no-live"], env=env)
            self.assertEqual(ts.returncode, 0, ts.stderr)

            cache_file = home / ".cache" / "paithosh" / "theme-colors.json"
            self.assertTrue(cache_file.is_file(), f"missing {cache_file}")
            palette = json.loads(cache_file.read_text(encoding="utf-8"))
            self.assertEqual(palette["accent"].lower(), "#88c0d0")

            master, slave = pty.openpty()
            proc = subprocess.Popen(
                [str(RUST_BIN), "--help"],
                env=env,
                stdin=slave,
                stdout=slave,
                stderr=slave,
                close_fds=True,
            )
            os.close(slave)
            chunks: list[bytes] = []
            while True:
                rlist, _, _ = select.select([master], [], [], 2.0)
                if not rlist:
                    break
                try:
                    data = os.read(master, 4096)
                except OSError:
                    break
                if not data:
                    break
                chunks.append(data)
            os.close(master)
            proc.wait(timeout=5)
            out = b"".join(chunks).decode("utf-8", errors="replace")
            self.assertEqual(proc.returncode, 0)
            self.assertIn("\x1b[1;38;2;136;192;208m", out)
            self.assertNotIn("0.1.0", out)

    def test_per_command_help_and_ipc_dispatch(self) -> None:
        for tok in ("vol", "t", "fm"):
            r = subprocess.run([str(RUST_BIN), tok, "--help"], capture_output=True, text=True, check=False)
            self.assertEqual(r.returncode, 0, r.stderr)
            self.assertIn("paithosh", r.stdout)

        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            bin_dir = root / "bin"
            shell_dir = root / "shell"
            bin_dir.mkdir()
            shell_dir.mkdir()
            (shell_dir / "shell.qml").write_text("// stub\n", encoding="utf-8")
            log_path = root / "calls.jsonl"
            qs_stub = bin_dir / "qs"
            qs_stub.write_text(
                f"#!{sys.executable}\n"
                "import json, os, sys\n"
                f"log = {str(log_path)!r}\n"
                "with open(log, 'a', encoding='utf-8') as f:\n"
                "    f.write(json.dumps(sys.argv[1:]) + '\\n')\n"
                "if os.environ.get('STUB_FAIL') == '1':\n"
                "    print(json.dumps({'ok': False, 'message': 'Invalid volume'}))\n"
                "else:\n"
                "    print(json.dumps({'ok': True, 'message': 'OK'}))\n",
                encoding="utf-8",
            )
            os.chmod(qs_stub, 0o755)
            env = dict(os.environ, PATH=str(bin_dir), PAITHOSH_SHELL_DIR=str(shell_dir))

            for args, expected_name, expected_arg in [
                (["vol", "50"], "vol", "50"),
                (["t", "nord"], "theme", "nord"),
                (["dnd", "off"], "dnd", "off"),
            ]:
                res = subprocess.run([str(RUST_BIN), *args], env=env, capture_output=True, text=True, check=False)
                self.assertEqual(res.returncode, 0, res.stderr)
                self.assertIn("OK", res.stdout)

            calls = [json.loads(line) for line in log_path.read_text(encoding="utf-8").splitlines()]
            self.assertEqual(
                calls,
                [
                    ["-p", str(shell_dir), "ipc", "call", "paithosh", "runCommand", "vol", "50"],
                    ["-p", str(shell_dir), "ipc", "call", "paithosh", "runCommand", "theme", "nord"],
                    ["-p", str(shell_dir), "ipc", "call", "paithosh", "runCommand", "dnd", "off"],
                ],
            )

            fail_env = dict(env, STUB_FAIL="1")
            rf = subprocess.run([str(RUST_BIN), "vol", "abc"], env=fail_env, capture_output=True, text=True, check=False)
            self.assertEqual(rf.returncode, 1)
            self.assertIn("Invalid volume", rf.stderr)

            r_fm = subprocess.run([str(RUST_BIN), "fm", "/tmp"], env=env, capture_output=True, text=True, check=False)
            self.assertEqual(r_fm.returncode, 0, r_fm.stderr)
            calls2 = [json.loads(line) for line in log_path.read_text(encoding="utf-8").splitlines()]
            self.assertIn("openFilesAt", calls2[-1])


if __name__ == "__main__":
    unittest.main()
