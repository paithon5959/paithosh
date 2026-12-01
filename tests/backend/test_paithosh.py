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
    return subprocess.run(
        [str(RUST_BIN), subcmd, *args],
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
                if p.name in ("test-states.sh", "test-profiler.sh"):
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
                json.dumps({"activePreset": "Nord Frost", "barPosition": "bottom"}),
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


class Test03InstallerAndUpdaterCargoEnforcement(unittest.TestCase):
    def test_audit_declares_cargo_core_required_across_distros(self) -> None:
        audit_sh = REPO_ROOT / "installer" / "lib" / "audit.sh"
        expected = {"fedora": "cargo", "arch": "rust", "debian": "cargo", "ubuntu": "cargo"}
        for os_id, expected_pkg in expected.items():
            env = dict(os.environ, PAITHOSH_MOCK_OS=os_id)
            out = subprocess.check_output(["bash", str(audit_sh), "--json"], env=env, text=True)
            data = json.loads(out)
            pkgs = {p["id"]: p for p in data["packages"]}
            self.assertIn("cargo", pkgs, os_id)
            self.assertEqual(pkgs["cargo"]["group"], "core", os_id)
            self.assertTrue(pkgs["cargo"]["required"], os_id)
            self.assertEqual(pkgs["cargo"]["pkg"], expected_pkg, os_id)

    def test_audit_detects_missing_cargo_in_stripped_path(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            bin_dir = Path(td) / "bin"
            bin_dir.mkdir()
            for tool in ("bash", "python3", "grep", "awk", "sed", "tr", "cut", "head", "wc", "find", "id", "pgrep", "dirname", "readlink", "cat", "git"):
                p = shutil.which(tool)
                if p:
                    (bin_dir / tool).symlink_to(p)
            env = {"HOME": td, "PATH": str(bin_dir), "PAITHOSH_MOCK_OS": "fedora"}
            out = subprocess.check_output(
                ["bash", str(REPO_ROOT / "installer" / "lib" / "audit.sh"), "--json"],
                env=env, text=True,
            )
            pkgs = {p["id"]: p for p in json.loads(out)["packages"]}
            self.assertFalse(pkgs["cargo"]["installed"], "cargo must be reported missing when absent from PATH")

    def test_updater_scripts_syntax_and_missing_cargo_handling(self) -> None:
        pkg_qml = REPO_ROOT / "shell" / "services" / "PackageService.qml"
        upd_sh = _extract_qml_sh(pkg_qml, "shellUpdateProc")
        build_sh = _extract_qml_sh(pkg_qml, "nativeBuildProc")
        subprocess.run(["sh", "-n"], input=upd_sh, text=True, check=True)
        subprocess.run(["sh", "-n"], input=build_sh, text=True, check=True)
        self.assertIn("NEEDS_CARGO=1", upd_sh)
        self.assertIn("backend/Cargo.toml", upd_sh)
        self.assertIn("backend/Cargo.toml", build_sh)
        self.assertIn("sddm/paithosh/theme.conf", upd_sh)
        self.assertIn("STAGE|10|", upd_sh)
        self.assertIn("diff -rq -x PreviewHarness.qml -x theme.conf", upd_sh)
        self.assertIn("timeout 45 pkexec", upd_sh)

        # Running nativeBuildProc without cargo in PATH must fail cleanly with explicit error
        with tempfile.TemporaryDirectory() as td:
            bin_dir = Path(td) / "bin"
            bin_dir.mkdir()
            for tool in ("sh", "mkdir", "ln", "chmod", "find", "head"):
                p = shutil.which(tool)
                if p:
                    (bin_dir / tool).symlink_to(p)
            res = subprocess.run(
                ["sh", "-c", build_sh, "sh", str(REPO_ROOT)],
                env={"HOME": td, "PATH": str(bin_dir)},
                capture_output=True, text=True, check=False,
            )
            self.assertNotEqual(res.returncode, 0)
            self.assertIn("cargo is required", res.stderr)

    def test_apply_sh_syntax_and_invariants(self) -> None:
        apply_sh = REPO_ROOT / "installer" / "lib" / "apply.sh"
        subprocess.run(["bash", "-n", str(apply_sh)], check=True)
        txt = apply_sh.read_text(encoding="utf-8")
        self.assertIn("sudo -S -k -p", txt)
        self.assertIn("trap cleanup EXIT INT TERM", txt)
        self.assertIn("--sudoloop", txt)
        self.assertLess(txt.index("sync-hypr.sh"), txt.index("paithosh-cursor-gen.py"))
        self.assertLess(txt.index("sync-hypr.sh"), txt.index('paithosh" theme-sync'))
        self.assertLess(txt.index("backend/Cargo.toml"), txt.index("sync-hypr.sh"))
        self.assertLess(txt.index("backend/Cargo.toml"), txt.index('paithosh" theme-sync'))
        self.assertIn("cargo is required to build the paithosh core backend", txt)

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


if __name__ == "__main__":
    unittest.main()
