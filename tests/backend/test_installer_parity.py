#!/usr/bin/env python3
"""2-way differential parity & headless rendering test suite for paithosh-installer."""

import json
import os
import re
import stat
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
RUST_BIN = REPO_ROOT / "installer" / "gui" / "target" / "release" / "paithosh-installer"
AUDIT_SH = REPO_ROOT / "installer" / "lib" / "audit.sh"
THEME_QML = REPO_ROOT / "shell" / "Theme.qml"
LEGACY_QML = REPO_ROOT / "shell" / "InstallerWindow.qml"


def eval_rust(payload: dict) -> dict:
    res = subprocess.run(
        [str(RUST_BIN), "--repo-root", str(REPO_ROOT), "--eval-state"],
        input=json.dumps(payload),
        text=True,
        capture_output=True,
        check=True,
    )
    return json.loads(res.stdout)


def qml_expected_pkg_list(audit_data: dict, preset: str, toggled: list[str] | None = None) -> list[str]:
    pkgs = audit_data["packages"]
    is_core = lambda p: bool(p.get("group") == "core" or p.get("required"))
    missing_extra = [p for p in pkgs if not is_core(p) and not p["installed"]]
    selected = {}
    if preset != "skip":
        for p in missing_extra:
            if preset == "all" and not p.get("optInOnly"):
                selected[p["id"]] = True
            elif preset == "rec" and p.get("group") in ("wayland", "system"):
                selected[p["id"]] = True
    for tid in toggled or []:
        selected[tid] = not selected.get(tid, False)

    out: list[str] = []
    for p in pkgs:
        if not p["installed"] and is_core(p):
            for tok in p["pkg"].split():
                if tok not in out:
                    out.append(tok)
    for p in missing_extra:
        if selected.get(p["id"]):
            for tok in p["pkg"].split():
                if tok not in out:
                    out.append(tok)
    return out


class TestInstallerParity(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        if not RUST_BIN.is_file():
            raise RuntimeError(f"Missing release binary: {RUST_BIN}")

    def test_01_five_distro_audit_and_presets(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            for mock_os in ("arch", "fedora", "debian", "ubuntu", "unknown"):
                env = os.environ.copy()
                env["HOME"] = tmp
                env["PAITHOSH_MOCK_OS"] = mock_os
                audit_raw = subprocess.check_output(["bash", str(AUDIT_SH), "--json"], env=env, text=True)
                audit_data = json.loads(audit_raw)

                for preset in ("rec", "all", "skip"):
                    r = eval_rust({"auditJson": audit_raw, "pkgPreset": preset})
                    exp = qml_expected_pkg_list(audit_data, preset)
                    self.assertEqual(r["selectedPkgList"], exp, f"{mock_os}/{preset}")

                if mock_os != "unknown":
                    r_otd = eval_rust({"auditJson": audit_raw, "pkgPreset": "rec", "togglePkgs": ["opentabletdriver"]})
                    exp_otd = qml_expected_pkg_list(audit_data, "rec", ["opentabletdriver"])
                    self.assertEqual(r_otd["selectedPkgList"], exp_otd, f"{mock_os}/otd")

    def test_02_needs_sudo_prompt_16_cases(self) -> None:
        for dry_run in (False, True):
            for polkit in (False, True):
                for sudo_nr in (False, True):
                    for mgr in ("pacman", "paru"):
                        audit_obj = {
                            "distro": {"id": "arch", "family": "arch", "pkgMgr": mgr, "pretty": "Arch"},
                            "configs": {"polkitAgentActive": polkit, "sudoNotRequired": sudo_nr},
                            "packages": [
                                {"id": "grim", "group": "wayland", "required": False, "optInOnly": False, "bin": "grim", "pkg": "grim", "label": "Grim", "installed": False}
                            ],
                        }
                        r = eval_rust({"auditJson": json.dumps(audit_obj), "dryRun": dry_run, "pkgPreset": "rec"})
                        expected = (not dry_run) and (not sudo_nr)
                        self.assertEqual(r["needsSudoPrompt"], expected)

        # Empty package list still needs sudo prompt if installPaisho or installSddm is enabled
        empty_audit = {
            "distro": {"id": "fedora", "family": "fedora", "pkgMgr": "dnf5", "pretty": "Fedora"},
            "configs": {"polkitAgentActive": True, "sudoNotRequired": False},
            "packages": [],
        }
        r_paisho = eval_rust({"auditJson": json.dumps(empty_audit), "installPaisho": True, "installSddm": False})
        self.assertTrue(r_paisho["needsSudoPrompt"])
        r_sddm = eval_rust({"auditJson": json.dumps(empty_audit), "installPaisho": False, "installSddm": True})
        self.assertTrue(r_sddm["needsSudoPrompt"])
        r_none = eval_rust({"auditJson": json.dumps(empty_audit), "installPaisho": False, "installSddm": False})
        self.assertFalse(r_none["needsSudoPrompt"])

    def test_03_apply_args_and_step_progress_and_exit_42(self) -> None:
        audit_obj = {
            "distro": {"id": "fedora", "family": "fedora", "pkgMgr": "dnf5", "pretty": "Fedora"},
            "configs": {"hyprExists": True, "hyprFiles": 4, "hyprConfigKind": "lua", "polkitAgentActive": True},
            "packages": [
                {"id": "grim", "group": "wayland", "required": False, "optInOnly": False, "bin": "grim", "pkg": "grim", "label": "Grim", "installed": False}
            ],
        }
        r = eval_rust({
            "auditJson": json.dumps(audit_obj),
            "dryRun": True,
            "pkgPreset": "rec",
            "updateStream": "release",
            "backupHypr": True,
            "syncHypr": False,
            "theme": "Nord Frost",
            "barPosition": "bottom",
            "autostart": False,
            "setupPortals": True,
            "hasSudoPwd": True,
            "applyLines": [
                "STEP|3/9|Writing Paithosh settings & directories...",
                "STAGE|75|Building Blackspace compositor (smithay)...",
            ],
            "applyExitCode": 42,
        })
        args = r["applyArgs"]
        self.assertIn("--backup-hypr", args)
        self.assertEqual(args[args.index("--backup-hypr") + 1], "true")
        self.assertEqual(args[args.index("--sync-hypr") + 1], "false")
        self.assertEqual(args[args.index("--update-stream") + 1], "release")
        self.assertEqual(args[args.index("--theme") + 1], "Nord Frost")
        self.assertEqual(args[args.index("--bar-position") + 1], "bottom")
        self.assertEqual(args[args.index("--autostart") + 1], "false")
        self.assertEqual(args[args.index("--setup-portals") + 1], "true")
        self.assertIn("--sudo-stdin", args)
        self.assertIn("--dry-run", args)
        self.assertNotIn("--defer-release-checkout", args)
        self.assertAlmostEqual(r["installProgress"], 0.75, places=4)
        self.assertFalse(r["installDone"])
        self.assertTrue(r["sudoPromptOpen"])
        self.assertEqual(r["sudoPromptError"], "Incorrect sudo password. Please try again.")

    def test_04_theme_presets_match_theme_qml(self) -> None:
        r = eval_rust({})
        presets = {p["name"]: p for p in r["themePresets"]}
        theme_src = THEME_QML.read_text(encoding="utf-8")
        for name in ("OLED Pure", "Nord Frost", "Mica Monochrome", "Catppuccin Mocha", "Mica Dark", "Adaptive"):
            self.assertIn(name, presets)
            m = re.search(rf'name:\s*"{re.escape(name)}"[\s\S]*?accent:\s*"(#[0-9a-fA-F]{{6}})"', theme_src)
            self.assertIsNotNone(m, f"Missing {name} in Theme.qml")
            self.assertEqual(presets[name]["accent"], m.group(1).lower())

    def test_05_post_install_launcher_trace(self) -> None:
        r_dry = eval_rust({"dryRun": True, "applyExitCode": 0})
        self.assertIsNone(r_dry["postInstallCmd"])

        for sync_hypr in (True, False):
            r = eval_rust({"dryRun": False, "syncHypr": sync_hypr, "applyExitCode": 0})
            cmd = r["postInstallCmd"]
            self.assertIsNotNone(cmd)
            self.assertEqual(cmd[0], "setsid")
            sh_script = cmd[4]
            with tempfile.TemporaryDirectory() as tmp:
                mock_bin = Path(tmp) / "bin"
                mock_bin.mkdir()
                log_file = Path(tmp) / "trace.log"

                def stub(name: str, body: str) -> None:
                    p = mock_bin / name
                    p.write_text(f"#!/usr/bin/env bash\n{body}\n", encoding="utf-8")
                    p.chmod(p.stat().st_mode | stat.S_IXUSR)

                stub("pgrep", "exit 1")
                stub("pkill", f'echo "pkill:$*" >> "{log_file}"; exit 0')
                stub("hyprctl", f'echo "hyprctl:$*" >> "{log_file}"')
                stub("qs", f'echo "qs:NO_POPUP=${{QS_NO_RELOAD_POPUP:-}}:$*" >> "{log_file}"')

                env = os.environ.copy()
                env["PATH"] = f"{mock_bin}:{env.get('PATH', '')}"
                env["HYPRLAND_INSTANCE_SIGNATURE"] = "sig-test"
                subprocess.run(["sh", "-c", sh_script, "_", cmd[6], cmd[7]], env=env, check=True)
                lines = log_file.read_text(encoding="utf-8").splitlines()
                self.assertEqual(lines[-1], f"qs:NO_POPUP=1:-d -p {REPO_ROOT / 'shell'}")
                if sync_hypr:
                    self.assertIn("hyprctl:reload", lines)
                else:
                    self.assertNotIn("hyprctl:reload", lines)

    def test_06_headless_dump_frames(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            for mode, theme, w, h in [
                ("splash", "OLED Pure", 1280, 720),
                ("0", "OLED Pure", 800, 600),
                ("1", "OLED Pure", 1280, 720),
                ("2", "Nord Frost", 1280, 720),
                ("3", "OLED Pure", 1280, 720),
                ("4", "Catppuccin Mocha", 1280, 720),
                ("4-done", "OLED Pure", 1920, 1080),
                ("4-error", "OLED Pure", 1280, 720),
                ("sudo", "OLED Pure", 1280, 720),
            ]:
                out_png = Path(tmp) / f"{mode}-{w}x{h}.png"
                subprocess.run(
                    [
                        str(RUST_BIN),
                        "--dump-frame", mode,
                        "--theme", theme,
                        "--width", str(w),
                        "--height", str(h),
                        "--out", str(out_png),
                    ],
                    check=True,
                )
                self.assertTrue(out_png.is_file() and out_png.stat().st_size > 1000)

    def test_07_qml_direct_parity_if_present(self) -> None:
        if not LEGACY_QML.is_file():
            return
        qml = LEGACY_QML.read_text(encoding="utf-8")
        self.assertIn("Incorrect sudo password. Please try again.", qml)
        self.assertIn("Fedora COPR lionheartp/Hyprland will be enabled automatically.", qml)


if __name__ == "__main__":
    unittest.main()
