#!/usr/bin/env python3
"""Comprehensive test suite for Paithosh updater, hard-reset recovery,
error preservation, and runtime module path isolation.
"""

from __future__ import annotations

import json
import os
import re
import shutil
import stat
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
UPDATE_SH = REPO_ROOT / "installer" / "lib" / "update-shell.sh"
APPLY_SH = REPO_ROOT / "installer" / "lib" / "apply.sh"
INSTALL_SH = REPO_ROOT / "install.sh"
PKG_QML = REPO_ROOT / "shell" / "services" / "PackageService.qml"
RUST_BIN = REPO_ROOT / "backend" / "target" / "release" / "paithosh"

MINIMAL_PATH = "/usr/local/bin:/usr/bin:/bin"


def git(repo: Path, *args: str, check: bool = True, env: dict[str, str] | None = None) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["git", "-C", str(repo), *args],
        check=check,
        capture_output=True,
        text=True,
        env=env,
    )


def extract_shell_check_script() -> str:
    qml = PKG_QML.read_text(encoding="utf-8")
    m = re.search(
        r'id:\s*shellCheckProc[\s\S]*?command:\s*\[\s*"sh",\s*"-c",\s*((?:"(?:[^"\\]|\\.)*"\s*\+\s*)*"(?:[^"\\]|\\.)*")',
        qml,
    )
    assert m, "Could not locate shellCheckProc command in PackageService.qml"
    parts = re.findall(r'"((?:[^"\\]|\\.)*)"', m.group(1))
    return bytes("".join(parts), "utf-8").decode("unicode_escape")


class UpdaterTestMixin:
    def _build_env(self, base: Path, extra_env: dict[str, str] | None = None) -> dict[str, str]:
        home = base / "home"
        cfg = home / ".config"
        data = home / ".local" / "share"
        sys_bin = base / "sys_bin"
        sys_sddm = base / "sys_sddm"
        for d in (home, cfg, data, sys_bin, sys_sddm):
            d.mkdir(parents=True, exist_ok=True)
        env = {
            "HOME": str(home),
            "XDG_CONFIG_HOME": str(cfg),
            "XDG_DATA_HOME": str(data),
            "PATH": MINIMAL_PATH,
            "PAITHOSH_SYS_BIN_DIR": str(sys_bin),
            "PAITHOSH_SDDM_SYS_DIR": str(sys_sddm),
            "PAITHOSH_NO_TTY_REATTACH": "1",
        }
        if extra_env:
            env.update(extra_env)
        return env

    def _create_repo_pair(
        self,
        base: Path,
        default_branch: str = "master",
        shallow: bool = False,
        local_name: str = "local",
        with_music_module: bool = True,
        copy_real_rust_bin: bool = False,
    ) -> tuple[Path, Path, Path]:
        origin = base / "origin.git"
        work = base / "work"
        local = base / local_name

        subprocess.run(["git", "init", "-q", "--bare", "-b", default_branch, str(origin)], check=True)
        subprocess.run(["git", "init", "-q", str(work)], check=True)
        git(work, "config", "user.email", "test@paithosh.dev")
        git(work, "config", "user.name", "Paithosh Test")

        (work / "shell").mkdir(parents=True)
        (work / "shell" / "shell.qml").write_text("// shell v1\n", encoding="utf-8")
        (work / "sddm" / "paithosh").mkdir(parents=True)
        (work / "sddm" / "paithosh" / "theme.conf").write_text("[General]\nPreset=Default\n", encoding="utf-8")
        (work / "sddm" / "paithosh" / "Main.qml").write_text("// sddm v1\n", encoding="utf-8")
        (work / "defaults" / "hypr" / "config").mkdir(parents=True)
        (work / "defaults" / "hypr" / "config" / "appearance.lua").write_text("-- hypr v1\n", encoding="utf-8")
        (work / "backend" / "src").mkdir(parents=True)
        (work / "backend" / ".gitignore").write_text("/target/\n", encoding="utf-8")
        (work / "backend" / "Cargo.lock").write_text("# lock v1\n", encoding="utf-8")
        (work / "paisho" / "src").mkdir(parents=True)
        (work / "paisho" / ".gitignore").write_text("/target/\n", encoding="utf-8")
        (work / ".gitignore").write_text("__pycache__/\n*.py[cod]\n", encoding="utf-8")

        (work / "installer" / "lib").mkdir(parents=True)
        shutil.copy2(UPDATE_SH, work / "installer" / "lib" / "update-shell.sh")
        sync_hypr = work / "installer" / "lib" / "sync-hypr.sh"
        sync_hypr.write_text("#!/usr/bin/env bash\nexit 0\n", encoding="utf-8")
        sync_hypr.chmod(0o755)
        (work / "README.md").write_text("v1\n", encoding="utf-8")

        if with_music_module:
            mod_dir = work / "modules" / "music"
            mod_dir.mkdir(parents=True)
            (mod_dir / "module.json").write_text(
                json.dumps({
                    "id": "music",
                    "name": "Music",
                    "version": "1.0.0",
                    "entryView": "MusicView.qml",
                    "dependencies": [],
                }),
                encoding="utf-8",
            )
            (mod_dir / "MusicView.qml").write_text("// music v1\n", encoding="utf-8")

        git(work, "add", ".")
        git(work, "commit", "-q", "-m", "initial v1")
        git(work, "branch", "-M", default_branch)
        git(work, "remote", "add", "origin", str(origin))
        git(work, "push", "-q", "-u", "origin", default_branch)

        clone_args = ["git", "clone", "-q", "--no-local", "--branch", default_branch]
        if shallow:
            clone_args += ["--depth", "1"]
        clone_args += [f"file://{origin}", str(local)]
        subprocess.run(clone_args, check=True)
        git(local, "config", "user.email", "local@paithosh.dev")
        git(local, "config", "user.name", "Local User")

        if copy_real_rust_bin and RUST_BIN.is_file():
            rel_dir = local / "backend" / "target" / "release"
            rel_dir.mkdir(parents=True, exist_ok=True)
            shutil.copy2(RUST_BIN, rel_dir / "paithosh")
            (rel_dir / "paithosh").chmod(0o755)

        return origin, work, local

    def _commit_upstream(
        self,
        work: Path,
        updates: dict[str, str],
        message: str,
        branch: str = "master",
        tag: str | None = None,
        force: bool = False,
    ) -> str:
        for rel, content in updates.items():
            p = work / rel
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_text(content, encoding="utf-8")
        git(work, "add", *updates.keys())
        git(work, "commit", "-q", "-m", message)
        push_args = ["push", "-q"]
        if force:
            push_args.append("-f")
        push_args += ["origin", branch]
        git(work, *push_args)
        if tag:
            git(work, "tag", tag)
            git(work, "push", "-q", "origin", tag)
        return git(work, "rev-parse", "HEAD").stdout.strip()

    def _run_update(self, base: Path, local: Path, stream: str = "main", extra_env: dict[str, str] | None = None) -> subprocess.CompletedProcess[str]:
        env = self._build_env(base, extra_env)
        return subprocess.run(
            ["bash", str(UPDATE_SH), str(local), stream],
            env=env,
            capture_output=True,
            text=True,
            check=False,
        )

    def _run_check(self, base: Path, local: Path, stream: str = "main", extra_env: dict[str, str] | None = None) -> tuple[subprocess.CompletedProcess[str], dict[str, str]]:
        env = self._build_env(base, extra_env)
        script = extract_shell_check_script()
        res = subprocess.run(
            ["sh", "-c", script, "sh", str(local), stream],
            env=env,
            capture_output=True,
            text=True,
            check=False,
        )
        kv = {}
        for ln in res.stdout.splitlines():
            if "=" in ln and not ln.startswith("COMMIT=") and not ln.startswith("CHANGELOG="):
                k, v = ln.split("=", 1)
                kv[k] = v
        return res, kv

    def _assert_clean_at(self, local: Path, expected_head: str) -> None:
        head = git(local, "rev-parse", "HEAD").stdout.strip()
        self.assertEqual(head, expected_head)
        st = git(local, "status", "--porcelain").stdout.strip()
        self.assertEqual(st, "", f"Working tree not clean: {st!r}")


class Test01NormalPullAndRelease(unittest.TestCase, UpdaterTestMixin):
    def test_01_clean_fast_forward_pull_main(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, work, local = self._create_repo_pair(base)
            v2_sha = self._commit_upstream(work, {"README.md": "v2\n"}, "feat: bump to v2")

            chk, kv = self._run_check(base, local, "main")
            self.assertEqual(chk.returncode, 0, chk.stderr)
            self.assertEqual(kv["BEHIND"], "1")
            self.assertEqual(kv["AHEAD"], "0")
            self.assertIn("COMMIT=", chk.stdout)

            upd = self._run_update(base, local, "main")
            self.assertEqual(upd.returncode, 0, upd.stderr + upd.stdout)
            self.assertIn("UPDATE_END=1", upd.stdout)
            self.assertNotIn("REPO_HARD_RESET=1", upd.stdout)
            self._assert_clean_at(local, v2_sha)
            self.assertEqual((local / "README.md").read_text(encoding="utf-8"), "v2\n")

            chk2, kv2 = self._run_check(base, local, "main")
            self.assertEqual(chk2.returncode, 0)
            self.assertEqual(kv2["BEHIND"], "0")

    def test_02_already_up_to_date_noop_main(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, work, local = self._create_repo_pair(base)
            v1_sha = git(work, "rev-parse", "HEAD").stdout.strip()

            upd = self._run_update(base, local, "main")
            self.assertEqual(upd.returncode, 0, upd.stderr + upd.stdout)
            self.assertIn("UPDATE_END=1", upd.stdout)
            self.assertNotIn("REPO_HARD_RESET=1", upd.stdout)
            self._assert_clean_at(local, v1_sha)

    def test_03_clean_release_stream_checkout_and_upgrade(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, work, local = self._create_repo_pair(base)
            git(work, "tag", "v1.0")
            git(work, "push", "-q", "origin", "v1.0")
            v11_sha = self._commit_upstream(work, {"README.md": "v1.1\n"}, "release v1.1", tag="v1.1")
            _ = self._commit_upstream(work, {"README.md": "main-dev\n"}, "untagged dev commit")

            chk, kv = self._run_check(base, local, "release")
            self.assertEqual(chk.returncode, 0, chk.stderr)
            self.assertEqual(kv["TARGET"], "v1.1")
            self.assertEqual(kv["BEHIND"], "1")

            upd = self._run_update(base, local, "release")
            self.assertEqual(upd.returncode, 0, upd.stderr + upd.stdout)
            self.assertIn("CUR_TAG=v1.1", upd.stdout)
            self.assertIn("BRANCH=HEAD", upd.stdout)
            self.assertNotIn("REPO_HARD_RESET=1", upd.stdout)
            self._assert_clean_at(local, v11_sha)

            v12_sha = self._commit_upstream(work, {"README.md": "v1.2\n"}, "release v1.2", tag="v1.2")
            upd2 = self._run_update(base, local, "release")
            self.assertEqual(upd2.returncode, 0, upd2.stderr + upd2.stdout)
            self.assertIn("CUR_TAG=v1.2", upd2.stdout)
            self._assert_clean_at(local, v12_sha)

    def test_03b_calver_tags_override_legacy_v_tags_and_sort_hotfixes(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, work, local = self._create_repo_pair(base)
            git(work, "tag", "v1.12.2")
            git(work, "push", "-q", "origin", "v1.12.2")
            cal_sha = self._commit_upstream(work, {"README.md": "2026.12.18\n"}, "release 2026.12.18", tag="2026.12.18")

            chk, kv = self._run_check(base, local, "release")
            self.assertEqual(chk.returncode, 0, chk.stderr)
            self.assertEqual(kv["TARGET"], "2026.12.18")
            self.assertEqual(kv["BEHIND"], "1")

            upd = self._run_update(base, local, "release")
            self.assertEqual(upd.returncode, 0, upd.stderr + upd.stdout)
            self.assertIn("CUR_TAG=2026.12.18", upd.stdout)
            self._assert_clean_at(local, cal_sha)

            # Same-day hotfix ordering: .1 < .2 < .10
            self._commit_upstream(work, {"README.md": "h1\n"}, "hotfix 1", tag="2026.12.18.1")
            self._commit_upstream(work, {"README.md": "h2\n"}, "hotfix 2", tag="2026.12.18.2")
            h10_sha = self._commit_upstream(work, {"README.md": "h10\n"}, "hotfix 10", tag="2026.12.18.10")

            chk2, kv2 = self._run_check(base, local, "release")
            self.assertEqual(chk2.returncode, 0, chk2.stderr)
            self.assertEqual(kv2["TARGET"], "2026.12.18.10")

            upd2 = self._run_update(base, local, "release")
            self.assertEqual(upd2.returncode, 0, upd2.stderr + upd2.stdout)
            self.assertIn("CUR_TAG=2026.12.18.10", upd2.stdout)
            self._assert_clean_at(local, h10_sha)

    def test_04_switch_from_release_detached_head_back_to_main(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, work, local = self._create_repo_pair(base)
            git(work, "tag", "v1.0")
            git(work, "push", "-q", "origin", "v1.0")
            v2_sha = self._commit_upstream(work, {"README.md": "v2\n"}, "c2")

            upd_rel = self._run_update(base, local, "release")
            self.assertEqual(upd_rel.returncode, 0, upd_rel.stderr)
            self.assertNotEqual(git(local, "symbolic-ref", "--short", "HEAD", check=False).returncode, 0)

            upd_main = self._run_update(base, local, "main")
            self.assertEqual(upd_main.returncode, 0, upd_main.stderr + upd_main.stdout)
            self.assertIn("BRANCH=master", upd_main.stdout)
            self._assert_clean_at(local, v2_sha)

    def test_05_shallow_clone_main_and_release_update(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            origin = base / "origin.git"
            work = base / "work"
            subprocess.run(["git", "init", "-q", "--bare", "-b", "master", str(origin)], check=True)
            subprocess.run(["git", "init", "-q", str(work)], check=True)
            git(work, "config", "user.email", "t@t")
            git(work, "config", "user.name", "t")
            (work / "README.md").write_text("c1\n", encoding="utf-8")
            git(work, "add", ".")
            git(work, "commit", "-q", "-m", "c1")
            git(work, "tag", "v1.0")
            (work / "README.md").write_text("c2\n", encoding="utf-8")
            git(work, "commit", "-q", "-am", "c2")
            git(work, "branch", "-M", "master")
            git(work, "remote", "add", "origin", str(origin))
            git(work, "push", "-q", "-u", "origin", "master", "--tags")

            local = base / "local"
            subprocess.run(["git", "clone", "-q", "--no-local", "--depth", "1", "--branch", "master", f"file://{origin}", str(local)], check=True)
            c3_sha = self._commit_upstream(work, {"README.md": "c3\n"}, "c3")

            upd = self._run_update(base, local, "main")
            self.assertEqual(upd.returncode, 0, upd.stderr + upd.stdout)
            self._assert_clean_at(local, c3_sha)

            upd_rel = self._run_update(base, local, "release")
            self.assertEqual(upd_rel.returncode, 0, upd_rel.stderr + upd_rel.stdout)
            self.assertIn("CUR_TAG=v1.0", upd_rel.stdout)

    def test_06_remote_default_branch_main_instead_of_master(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, work, local = self._create_repo_pair(base, default_branch="main")
            v2_sha = self._commit_upstream(work, {"README.md": "main-v2\n"}, "c2", branch="main")

            upd = self._run_update(base, local, "main")
            self.assertEqual(upd.returncode, 0, upd.stderr + upd.stdout)
            self.assertIn("BRANCH=main", upd.stdout)
            self._assert_clean_at(local, v2_sha)

    def test_07_repo_path_with_spaces(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, work, local = self._create_repo_pair(base, local_name="my paithosh repo")
            v2_sha = self._commit_upstream(work, {"README.md": "v2-spaces\n"}, "c2")
            (local / "README.md").write_text("dirty spaces\n", encoding="utf-8")

            upd = self._run_update(base, local, "main")
            self.assertEqual(upd.returncode, 0, upd.stderr + upd.stdout)
            self.assertIn("REPO_HARD_RESET=1", upd.stdout)
            self._assert_clean_at(local, v2_sha)
            self.assertEqual((local / "README.md").read_text(encoding="utf-8"), "v2-spaces\n")


class Test02LocalModificationsAndConflictRecovery(unittest.TestCase, UpdaterTestMixin):
    def test_08_unstaged_tracked_modification_recovers(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, work, local = self._create_repo_pair(base)
            v2_sha = self._commit_upstream(work, {"README.md": "v2\n", "shell/shell.qml": "// shell v2\n"}, "v2")

            (local / "shell" / "shell.qml").write_text("// dirty edit\n", encoding="utf-8")
            (local / "sddm" / "paithosh" / "theme.conf").write_text("[General]\nPreset=Dirty\n", encoding="utf-8")
            (local / "backend" / "Cargo.lock").write_text("# dirty lock\n", encoding="utf-8")

            upd = self._run_update(base, local, "main")
            self.assertEqual(upd.returncode, 0, upd.stderr + upd.stdout)
            self.assertIn("REPO_HARD_RESET=1", upd.stdout)
            self.assertIn("UPDATE_END=1", upd.stdout)
            self._assert_clean_at(local, v2_sha)
            self.assertEqual((local / "shell" / "shell.qml").read_text(encoding="utf-8"), "// shell v2\n")

    def test_09_staged_index_modification_recovers(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, work, local = self._create_repo_pair(base)
            v2_sha = self._commit_upstream(work, {"README.md": "v2\n"}, "v2")

            (local / "README.md").write_text("staged edit\n", encoding="utf-8")
            git(local, "add", "README.md")

            upd = self._run_update(base, local, "main")
            self.assertEqual(upd.returncode, 0, upd.stderr + upd.stdout)
            self.assertIn("REPO_HARD_RESET=1", upd.stdout)
            self._assert_clean_at(local, v2_sha)
            self.assertEqual((local / "README.md").read_text(encoding="utf-8"), "v2\n")

    def test_10_deleted_tracked_files_and_deleted_module_dir_recovers(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, work, local = self._create_repo_pair(base)
            v2_sha = self._commit_upstream(work, {"modules/music/MusicView.qml": "// music v2\n"}, "v2")

            (local / "README.md").unlink()
            shutil.rmtree(local / "modules" / "music")

            upd = self._run_update(base, local, "main")
            self.assertEqual(upd.returncode, 0, upd.stderr + upd.stdout)
            self.assertIn("REPO_HARD_RESET=1", upd.stdout)
            self._assert_clean_at(local, v2_sha)
            self.assertTrue((local / "README.md").is_file())
            self.assertEqual((local / "modules" / "music" / "MusicView.qml").read_text(encoding="utf-8"), "// music v2\n")

    def test_11_chmod_mode_change_recovers(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, work, local = self._create_repo_pair(base)
            v2_sha = self._commit_upstream(work, {"README.md": "v2\n"}, "v2")

            sh_path = local / "installer" / "lib" / "sync-hypr.sh"
            sh_path.chmod(0o644)
            self.assertIn("sync-hypr.sh", git(local, "diff", "--name-only").stdout)

            upd = self._run_update(base, local, "main")
            self.assertEqual(upd.returncode, 0, upd.stderr + upd.stdout)
            self.assertIn("REPO_HARD_RESET=1", upd.stdout)
            self._assert_clean_at(local, v2_sha)
            self.assertNotEqual(sh_path.stat().st_mode & stat.S_IXUSR, 0)

    def test_12_untracked_collision_stray_files_nested_repo_cleaned_preserving_target(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, work, local = self._create_repo_pair(base)
            v2_sha = self._commit_upstream(work, {"shell/new_widget.qml": "// upstream widget\n"}, "add widget")

            (local / "shell" / "new_widget.qml").write_text("// colliding untracked\n", encoding="utf-8")
            (local / "stray.qml").write_text("// stray\n", encoding="utf-8")
            nested = local / "nested_sub"
            subprocess.run(["git", "init", "-q", str(nested)], check=True)
            (nested / "junk.txt").write_text("junk", encoding="utf-8")

            keep_b = local / "backend" / "target" / "release" / "keep-bin"
            keep_p = local / "paisho" / "target" / "release" / "keep-paisho"
            keep_b.parent.mkdir(parents=True, exist_ok=True)
            keep_p.parent.mkdir(parents=True, exist_ok=True)
            keep_b.write_text("binary", encoding="utf-8")
            keep_p.write_text("paisho", encoding="utf-8")

            upd = self._run_update(base, local, "main")
            self.assertEqual(upd.returncode, 0, upd.stderr + upd.stdout)
            self.assertIn("REPO_HARD_RESET=1", upd.stdout)
            self._assert_clean_at(local, v2_sha)
            self.assertEqual((local / "shell" / "new_widget.qml").read_text(encoding="utf-8"), "// upstream widget\n")
            self.assertFalse((local / "stray.qml").exists())
            self.assertFalse(nested.exists())
            self.assertTrue(keep_b.is_file(), "backend/target must be preserved across git clean")
            self.assertTrue(keep_p.is_file(), "paisho/target must be preserved across git clean")

    def test_13_tracked_file_replaced_by_untracked_directory_recovers(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, work, local = self._create_repo_pair(base)
            v2_sha = self._commit_upstream(work, {"README.md": "v2 file\n"}, "v2")

            readme = local / "README.md"
            readme.unlink()
            (readme / "sub").mkdir(parents=True)
            (readme / "sub" / "blocker.txt").write_text("dir blocker\n", encoding="utf-8")

            upd = self._run_update(base, local, "main")
            self.assertEqual(upd.returncode, 0, upd.stderr + upd.stdout)
            self.assertIn("REPO_HARD_RESET=1", upd.stdout)
            self._assert_clean_at(local, v2_sha)
            self.assertTrue(readme.is_file())
            self.assertEqual(readme.read_text(encoding="utf-8"), "v2 file\n")

    def test_14_diverged_local_commits_and_upstream_force_push_recovers(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, work, local = self._create_repo_pair(base)

            (local / "README.md").write_text("local commit 1\n", encoding="utf-8")
            git(local, "commit", "-q", "-am", "local c1")
            (local / "local_only.txt").write_text("only local\n", encoding="utf-8")
            git(local, "add", "local_only.txt")
            git(local, "commit", "-q", "-m", "local c2")

            git(work, "commit", "-q", "--amend", "-m", "rewritten initial")
            (work / "README.md").write_text("force pushed v2\n", encoding="utf-8")
            git(work, "commit", "-q", "-am", "rewritten v2")
            git(work, "push", "-q", "-f", "origin", "master")
            forced_sha = git(work, "rev-parse", "HEAD").stdout.strip()

            upd = self._run_update(base, local, "main")
            self.assertEqual(upd.returncode, 0, upd.stderr + upd.stdout)
            self.assertIn("REPO_HARD_RESET=1", upd.stdout)
            self._assert_clean_at(local, forced_sha)
            self.assertFalse((local / "local_only.txt").exists())

    def test_15_local_commits_ahead_with_zero_behind_resets_to_remote(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, work, local = self._create_repo_pair(base)
            upstream_sha = git(work, "rev-parse", "HEAD").stdout.strip()

            (local / "README.md").write_text("ahead local\n", encoding="utf-8")
            git(local, "commit", "-q", "-am", "ahead commit")

            upd = self._run_update(base, local, "main")
            self.assertEqual(upd.returncode, 0, upd.stderr + upd.stdout)
            self.assertIn("REPO_HARD_RESET=1", upd.stdout)
            self._assert_clean_at(local, upstream_sha)
            self.assertEqual((local / "README.md").read_text(encoding="utf-8"), "v1\n")

    def test_16_unfinished_merge_conflict_recovers(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, work, local = self._create_repo_pair(base)
            v2_sha = self._commit_upstream(work, {"README.md": "upstream line\n"}, "upstream conflict")

            (local / "README.md").write_text("local line\n", encoding="utf-8")
            git(local, "commit", "-q", "-am", "local conflict")
            git(local, "fetch", "-q", "origin")
            merge_res = git(local, "merge", "--no-edit", "origin/master", check=False)
            self.assertNotEqual(merge_res.returncode, 0)
            self.assertTrue((local / ".git" / "MERGE_HEAD").is_file())

            upd = self._run_update(base, local, "main")
            self.assertEqual(upd.returncode, 0, upd.stderr + upd.stdout)
            self.assertIn("REPO_HARD_RESET=1", upd.stdout)
            self.assertFalse((local / ".git" / "MERGE_HEAD").exists())
            self._assert_clean_at(local, v2_sha)
            self.assertEqual((local / "README.md").read_text(encoding="utf-8"), "upstream line\n")

    def test_17_unfinished_rebase_recovers(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, work, local = self._create_repo_pair(base)
            v2_sha = self._commit_upstream(work, {"README.md": "upstream rebase\n"}, "upstream rebase")

            (local / "README.md").write_text("local rebase\n", encoding="utf-8")
            git(local, "commit", "-q", "-am", "local rebase")
            git(local, "fetch", "-q", "origin")
            rb_res = git(local, "rebase", "origin/master", check=False)
            self.assertNotEqual(rb_res.returncode, 0)
            self.assertTrue((local / ".git" / "rebase-merge").is_dir() or (local / ".git" / "rebase-apply").is_dir())

            upd = self._run_update(base, local, "main")
            self.assertEqual(upd.returncode, 0, upd.stderr + upd.stdout)
            self.assertIn("REPO_HARD_RESET=1", upd.stdout)
            self.assertFalse((local / ".git" / "rebase-merge").exists())
            self.assertFalse((local / ".git" / "rebase-apply").exists())
            self._assert_clean_at(local, v2_sha)

    def test_18_unfinished_cherry_pick_recovers(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, work, local = self._create_repo_pair(base)
            v2_sha = self._commit_upstream(work, {"README.md": "upstream v2\n"}, "v2")
            v3_sha = self._commit_upstream(work, {"README.md": "upstream v3\n"}, "v3")

            git(local, "fetch", "-q", "origin")
            cp_res = git(local, "cherry-pick", v3_sha, check=False)
            self.assertNotEqual(cp_res.returncode, 0)
            self.assertTrue((local / ".git" / "CHERRY_PICK_HEAD").is_file())
            _ = v2_sha

            upd = self._run_update(base, local, "main")
            self.assertEqual(upd.returncode, 0, upd.stderr + upd.stdout)
            self.assertIn("REPO_HARD_RESET=1", upd.stdout)
            self.assertFalse((local / ".git" / "CHERRY_PICK_HEAD").exists())
            self._assert_clean_at(local, v3_sha)

    def test_19_dirty_and_untracked_collision_on_release_stream_recovers(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, work, local = self._create_repo_pair(base)
            git(work, "tag", "v1.0")
            git(work, "push", "-q", "origin", "v1.0")
            v11_sha = self._commit_upstream(work, {"README.md": "rel 1.1\n", "shell/rel.qml": "// rel 1.1\n"}, "rel 1.1", tag="v1.1")

            (local / "README.md").write_text("dirty\n", encoding="utf-8")
            (local / "shell" / "rel.qml").write_text("// collide\n", encoding="utf-8")

            upd = self._run_update(base, local, "release")
            self.assertEqual(upd.returncode, 0, upd.stderr + upd.stdout)
            self.assertIn("REPO_HARD_RESET=1", upd.stdout)
            self.assertIn("CUR_TAG=v1.1", upd.stdout)
            self._assert_clean_at(local, v11_sha)
            self.assertEqual((local / "shell" / "rel.qml").read_text(encoding="utf-8"), "// rel 1.1\n")

    def test_20_wrong_local_branch_switches_and_resets_to_default(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, work, local = self._create_repo_pair(base)
            v2_sha = self._commit_upstream(work, {"README.md": "v2\n"}, "v2")

            git(local, "checkout", "-q", "-b", "feature/wip")
            (local / "README.md").write_text("feature commit\n", encoding="utf-8")
            git(local, "commit", "-q", "-am", "feature c1")
            (local / "shell" / "shell.qml").write_text("// dirty feature\n", encoding="utf-8")

            upd = self._run_update(base, local, "main")
            self.assertEqual(upd.returncode, 0, upd.stderr + upd.stdout)
            self.assertIn("REPO_HARD_RESET=1", upd.stdout)
            self.assertIn("BRANCH=master", upd.stdout)
            self._assert_clean_at(local, v2_sha)

    def test_21_dirty_same_commit_still_resets_clean(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, work, local = self._create_repo_pair(base)
            v1_sha = git(work, "rev-parse", "HEAD").stdout.strip()

            (local / "README.md").write_text("local tweak\n", encoding="utf-8")
            (local / "extra.txt").write_text("extra\n", encoding="utf-8")

            upd = self._run_update(base, local, "main")
            self.assertEqual(upd.returncode, 0, upd.stderr + upd.stdout)
            self.assertIn("REPO_HARD_RESET=1", upd.stdout)
            self._assert_clean_at(local, v1_sha)
            self.assertFalse((local / "extra.txt").exists())

    def test_22_install_sh_and_apply_sh_recover_dirty_repo(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            origin, work, local = self._create_repo_pair(base)
            # Ensure work has current install scripts & tags
            git(work, "tag", "v1.0")
            git(work, "push", "-q", "origin", "v1.0")
            shutil.copy2(INSTALL_SH, work / "install.sh")
            shutil.copy2(APPLY_SH, work / "installer" / "lib" / "apply.sh")
            shutil.copy2(REPO_ROOT / "installer" / "lib" / "audit.sh", work / "installer" / "lib" / "audit.sh")
            shutil.copytree(REPO_ROOT / "installer" / "lib" / "wm", work / "installer" / "lib" / "wm", dirs_exist_ok=True)
            shutil.copy2(REPO_ROOT / "installer" / "install_cli.sh", work / "installer" / "install_cli.sh")
            (work / "README.md").write_text("v2-from-install\n", encoding="utf-8")
            git(work, "add", ".")
            git(work, "commit", "-q", "-m", "v2")
            v2_sha = git(work, "rev-parse", "HEAD").stdout.strip()
            git(work, "push", "-q", "origin", "master")

            # Make local dirty + stray file and test install.sh re-bootstrap
            (local / "README.md").write_text("dirty local\n", encoding="utf-8")
            (local / "stray.txt").write_text("stray\n", encoding="utf-8")
            env = self._build_env(base, {
                "WAYLAND_DISPLAY": "",
                "PAITHOSH_REPO_URL": f"file://{origin}",
                "PAITHOSH_BRANCH": "master",
            })
            inst_res = subprocess.run(
                ["bash", "-s", "--", "--dir", str(local), "--dry-run"],
                input=INSTALL_SH.read_text(encoding="utf-8"),
                env=env,
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(inst_res.returncode, 0, inst_res.stderr + inst_res.stdout)
            self.assertIn("Updating Paithosh in", inst_res.stdout)
            self._assert_clean_at(local, v2_sha)
            self.assertFalse((local / "stray.txt").exists())

            # Make local dirty again and run apply.sh --update-stream release
            # Isolate sudo/pkexec & stdin so apply.sh never prompts or mutates host /usr/share/sddm
            stub_bin = base / "stub_bin"
            stub_bin.mkdir(exist_ok=True)
            for priv in ("sudo", "pkexec"):
                sp = stub_bin / priv
                sp.write_text("#!/usr/bin/env bash\nexit 1\n", encoding="utf-8")
                sp.chmod(0o755)
            apply_env = dict(env, PATH=f"{stub_bin}:{MINIMAL_PATH}")
            (local / "README.md").write_text("dirty before apply\n", encoding="utf-8")
            (local / "stray2.txt").write_text("stray2\n", encoding="utf-8")
            app_res = subprocess.run(
                [
                    "bash", str(local / "installer" / "lib" / "apply.sh"),
                    "--update-stream", "release",
                    "--packages", "",
                    "--sync-hypr", "false",
                    "--autostart", "false",
                    "--setup-portals", "false",
                ],
                env=apply_env,
                stdin=subprocess.DEVNULL,
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(app_res.returncode, 0, app_res.stderr + app_res.stdout)
            self.assertEqual(git(local, "describe", "--tags", "--exact-match", "HEAD").stdout.strip(), "v1.0")
            self.assertEqual(git(local, "status", "--porcelain").stdout.strip(), "")
            self.assertFalse((local / "stray2.txt").exists())


class Test03UnrecoverableUpdateErrors(unittest.TestCase, UpdaterTestMixin):
    def test_23_error_missing_repo_arg(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            env = self._build_env(Path(td))
            res = subprocess.run(["bash", str(UPDATE_SH)], env=env, capture_output=True, text=True, check=False)
            self.assertEqual(res.returncode, 2)
            self.assertIn("Missing repository directory argument", res.stderr)

    def test_24_error_not_a_git_repository(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            non_git = base / "plain_dir"
            non_git.mkdir()
            (non_git / "keep.txt").write_text("keep\n", encoding="utf-8")
            res = self._run_update(base, non_git, "main")
            self.assertEqual(res.returncode, 1)
            self.assertIn("Not a git repository", res.stderr)
            self.assertEqual((non_git / "keep.txt").read_text(encoding="utf-8"), "keep\n")

    def test_25_error_nonexistent_directory(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            res = self._run_update(base, base / "does_not_exist", "main")
            self.assertEqual(res.returncode, 1)
            self.assertIn("Not a git repository", res.stderr)

    def test_26_error_readonly_repo_and_git_dir(self) -> None:
        if os.geteuid() == 0:
            self.skipTest("chmod 0555 does not restrict root")
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, _, local = self._create_repo_pair(base)
            local.chmod(0o555)
            try:
                res = self._run_update(base, local, "main")
                self.assertEqual(res.returncode, 1)
                self.assertIn("not writable", res.stderr)
            finally:
                local.chmod(0o755)

    def test_27_error_index_lock_blocks_cleanly(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, _, local = self._create_repo_pair(base)
            (local / "README.md").write_text("dirty\n", encoding="utf-8")
            (local / ".git" / "index.lock").write_text("", encoding="utf-8")
            res = self._run_update(base, local, "main")
            self.assertEqual(res.returncode, 1)
            self.assertIn("index.lock", res.stderr)
            self.assertEqual((local / "README.md").read_text(encoding="utf-8"), "dirty\n")

    def test_28_error_no_git_remote_configured(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, _, local = self._create_repo_pair(base)
            git(local, "remote", "remove", "origin")
            (local / "README.md").write_text("preserve me\n", encoding="utf-8")
            (local / "stray.txt").write_text("preserve untracked\n", encoding="utf-8")

            res = self._run_update(base, local, "main")
            self.assertEqual(res.returncode, 1)
            self.assertIn("No git remote", res.stderr)
            self.assertEqual((local / "README.md").read_text(encoding="utf-8"), "preserve me\n")
            self.assertTrue((local / "stray.txt").is_file())

    def test_29_error_unreachable_remote_preserves_local_state(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, _, local = self._create_repo_pair(base)
            git(local, "remote", "set-url", "origin", "file:///nonexistent/paithosh-missing.git")
            (local / "README.md").write_text("preserve dirty\n", encoding="utf-8")
            (local / "stray.txt").write_text("preserve stray\n", encoding="utf-8")

            res = self._run_update(base, local, "main")
            self.assertEqual(res.returncode, 1)
            self.assertTrue(len(res.stderr.strip()) > 0)
            self.assertEqual((local / "README.md").read_text(encoding="utf-8"), "preserve dirty\n")
            self.assertTrue((local / "stray.txt").is_file())

    def test_30_error_fetch_timeout_reports_clear_error(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, _, local = self._create_repo_pair(base)
            (local / "README.md").write_text("preserve timeout\n", encoding="utf-8")
            (local / "stray.txt").write_text("preserve stray\n", encoding="utf-8")

            real_git = shutil.which("git")
            assert real_git
            wrap_bin = base / "wrap_bin"
            wrap_bin.mkdir()
            git_wrap = wrap_bin / "git"
            git_wrap.write_text(
                f"#!/usr/bin/env bash\n"
                f"for arg in \"$@\"; do\n"
                f"  if [ \"$arg\" = \"fetch\" ]; then sleep 4; exit 1; fi\n"
                f"done\n"
                f"exec \"{real_git}\" \"$@\"\n",
                encoding="utf-8",
            )
            git_wrap.chmod(0o755)

            res = self._run_update(
                base,
                local,
                "main",
                extra_env={"PATH": f"{wrap_bin}:{MINIMAL_PATH}", "PAITHOSH_GIT_TIMEOUT": "1"},
            )
            self.assertEqual(res.returncode, 1)
            self.assertIn("Timed out fetching", res.stderr)
            self.assertEqual((local / "README.md").read_text(encoding="utf-8"), "preserve timeout\n")
            self.assertTrue((local / "stray.txt").is_file())

    def test_31_error_no_release_tags_on_release_stream(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, _, local = self._create_repo_pair(base)
            (local / "README.md").write_text("preserve no-tags\n", encoding="utf-8")

            res = self._run_update(base, local, "release")
            self.assertEqual(res.returncode, 1)
            self.assertIn("No release tags found", res.stderr)
            self.assertEqual((local / "README.md").read_text(encoding="utf-8"), "preserve no-tags\n")

    def test_32_error_missing_remote_default_branch(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            origin, _, local = self._create_repo_pair(base)
            git(local, "fetch", "-q", "origin")
            # Remove master & HEAD from bare remote, keeping only a custom branch
            git(origin, "branch", "custom-only", "master")
            git(origin, "symbolic-ref", "HEAD", "refs/heads/nonexistent-default")
            git(origin, "branch", "-D", "master")
            git(local, "update-ref", "-d", "refs/remotes/origin/HEAD")
            git(local, "update-ref", "-d", "refs/remotes/origin/master")

            (local / "README.md").write_text("preserve missing-branch\n", encoding="utf-8")
            res = self._run_update(base, local, "main")
            self.assertEqual(res.returncode, 1)
            self.assertIn("Remote default branch not found", res.stderr)
            self.assertEqual((local / "README.md").read_text(encoding="utf-8"), "preserve missing-branch\n")

    def test_33_package_service_qml_check_errors_and_hard_reset_contract(self) -> None:
        qml_txt = PKG_QML.read_text(encoding="utf-8")
        self.assertIn("REPO_HARD_RESET", qml_txt)
        self.assertIn("Paithosh reset & updated", qml_txt)
        self.assertNotIn("Fast-forward pull failed", qml_txt)

        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, _, local = self._create_repo_pair(base)
            git(local, "remote", "set-url", "origin", "file:///nonexistent/missing.git")

            res_bad, kv_bad = self._run_check(base, local, "main")
            self.assertNotEqual(res_bad.returncode, 0)
            self.assertIn("Failed to fetch", kv_bad.get("ERR", ""))

            real_git = shutil.which("git")
            assert real_git
            wrap_bin = base / "wrap_bin"
            wrap_bin.mkdir()
            git_wrap = wrap_bin / "git"
            git_wrap.write_text(
                f"#!/usr/bin/env bash\n"
                f"for arg in \"$@\"; do\n"
                f"  if [ \"$arg\" = \"fetch\" ]; then sleep 4; exit 1; fi\n"
                f"done\n"
                f"exec \"{real_git}\" \"$@\"\n",
                encoding="utf-8",
            )
            git_wrap.chmod(0o755)
            res_to, kv_to = self._run_check(
                base,
                local,
                "main",
                extra_env={"PATH": f"{wrap_bin}:{MINIMAL_PATH}", "PAITHOSH_GIT_TIMEOUT": "1"},
            )
            self.assertNotEqual(res_to.returncode, 0)
            self.assertIn("Timed out fetching", kv_to.get("ERR", ""))


class Test04ModulePathIsolationAndAntiCollision(unittest.TestCase, UpdaterTestMixin):
    @unittest.skipUnless(RUST_BIN.is_file(), "Release paithosh binary not built")
    def test_34_runtime_modules_dir_never_collides_with_default_repo_install(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            home = base / "home"
            share = home / ".local" / "share"
            share.mkdir(parents=True)
            origin = base / "origin.git"
            work = base / "work"
            repo = share / "paithosh"

            subprocess.run(["git", "init", "-q", "--bare", "-b", "master", str(origin)], check=True)
            subprocess.run(["git", "init", "-q", str(work)], check=True)
            git(work, "config", "user.email", "t@t")
            git(work, "config", "user.name", "t")
            (work / "shell").mkdir(parents=True)
            (work / "shell" / "shell.qml").write_text("// shell\n", encoding="utf-8")
            (work / "sddm" / "paithosh").mkdir(parents=True)
            (work / "sddm" / "paithosh" / "Main.qml").write_text("// sddm\n", encoding="utf-8")
            (work / "installer" / "lib").mkdir(parents=True)
            (work / "defaults" / "hypr").mkdir(parents=True)
            shutil.copy2(UPDATE_SH, work / "installer" / "lib" / "update-shell.sh")
            sh = work / "installer" / "lib" / "sync-hypr.sh"
            sh.write_text("#!/usr/bin/env bash\nexit 0\n", encoding="utf-8")
            sh.chmod(0o755)
            mod_dir = work / "modules" / "music"
            mod_dir.mkdir(parents=True)
            (mod_dir / "module.json").write_text(
                json.dumps({"id": "music", "name": "Music", "version": "1.0.0", "entryView": "MusicView.qml", "dependencies": []}),
                encoding="utf-8",
            )
            (mod_dir / "MusicView.qml").write_text("// music v1\n", encoding="utf-8")
            (work / "backend").mkdir(exist_ok=True)
            (work / "backend" / ".gitignore").write_text("/target/\n", encoding="utf-8")
            git(work, "add", ".")
            git(work, "commit", "-q", "-m", "v1")
            git(work, "branch", "-M", "master")
            git(work, "remote", "add", "origin", str(origin))
            git(work, "push", "-q", "-u", "origin", "master")
            subprocess.run(["git", "clone", "-q", "--no-local", "--branch", "master", f"file://{origin}", str(repo)], check=True)

            # Place real paithosh binary inside repo backend/target/release (without PAITHOSH_MODULES_DIR!)
            repo_bin = repo / "backend" / "target" / "release" / "paithosh"
            repo_bin.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(RUST_BIN, repo_bin)
            repo_bin.chmod(0o755)

            env = {
                "HOME": str(home),
                "XDG_CONFIG_HOME": str(home / ".config"),
                "XDG_DATA_HOME": str(share),
                "PATH": MINIMAL_PATH,
                "PAITHOSH_REPO_ROOT": str(repo),
                "PAITHOSH_SYS_BIN_DIR": str(base / "sys_bin"),
                "PAITHOSH_SDDM_SYS_DIR": str(base / "sys_sddm"),
            }
            (base / "sys_bin").mkdir()
            (base / "sys_sddm").mkdir()

            info = json.loads(subprocess.check_output([str(repo_bin), "__internal", "software", "info"], env=env, text=True))
            expected_rt = str(share / "paithosh-modules")
            self.assertEqual(info["runtimeDir"], expected_rt)
            self.assertEqual(info["catalogDir"], str(repo / "modules"))

            # Install and remove module -> repo git status stays completely clean
            inst = subprocess.run([str(repo_bin), "__internal", "software", "install", "--source", "modules", "music", "--no-deps"], env=env, capture_output=True, text=True, check=True)
            self.assertTrue((share / "paithosh-modules" / "music" / "MusicView.qml").is_file())
            self.assertEqual(git(repo, "status", "--porcelain").stdout.strip(), "", inst.stdout)

            subprocess.run([str(repo_bin), "__internal", "software", "remove", "--source", "modules", "music"], env=env, capture_output=True, text=True, check=True)
            self.assertFalse((share / "paithosh-modules" / "music").exists())
            self.assertEqual(git(repo, "status", "--porcelain").stdout.strip(), "")

            # Reinstall, push upstream v2 update, run update-shell.sh -> updates both repo catalog & runtime modules cleanly
            subprocess.run([str(repo_bin), "__internal", "software", "install", "--source", "modules", "music", "--no-deps"], env=env, check=True, capture_output=True)
            self._commit_upstream(
                work,
                {
                    "modules/music/module.json": json.dumps({"id": "music", "name": "Music", "version": "1.0.1", "entryView": "MusicView.qml", "dependencies": []}),
                    "modules/music/MusicView.qml": "// music v2\n",
                },
                "music 1.0.1",
            )
            upd = subprocess.run(["bash", str(UPDATE_SH), str(repo), "main"], env=env, capture_output=True, text=True, check=False)
            self.assertEqual(upd.returncode, 0, upd.stderr + upd.stdout)
            self.assertIn("MODULES_SYNCED=1", upd.stdout)
            self.assertEqual((share / "paithosh-modules" / "music" / "MusicView.qml").read_text(encoding="utf-8"), "// music v2\n")
            self.assertEqual(git(repo, "status", "--porcelain").stdout.strip(), "")

    @unittest.skipUnless(RUST_BIN.is_file(), "Release paithosh binary not built")
    def test_35_software_and_module_watch_refuse_overlapping_dirs(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, _, local = self._create_repo_pair(base)
            env = self._build_env(base, {
                "PAITHOSH_REPO_ROOT": str(local),
                "PAITHOSH_MODULES_DIR": str(local / "modules"),
            })

            r_inst = subprocess.run(
                [str(RUST_BIN), "__internal", "software", "install", "--source", "modules", "music", "--no-deps", "--repo", str(local)],
                env=env, capture_output=True, text=True, check=False,
            )
            self.assertNotEqual(r_inst.returncode, 0)
            self.assertIn("refusing", r_inst.stdout.lower() + r_inst.stderr.lower())

            r_rem = subprocess.run(
                [str(RUST_BIN), "__internal", "software", "remove", "--source", "modules", "music", "--repo", str(local)],
                env=env, capture_output=True, text=True, check=False,
            )
            self.assertNotEqual(r_rem.returncode, 0)
            self.assertIn("refusing", r_rem.stdout.lower() + r_rem.stderr.lower())
            self.assertTrue((local / "modules" / "music" / "module.json").is_file(), "catalog must never be deleted")

            r_watch = subprocess.run(
                [str(RUST_BIN), "__internal", "module-watch", "--repo", str(local)],
                env=env, capture_output=True, text=True, check=False,
            )
            self.assertNotEqual(r_watch.returncode, 0)
            self.assertIn("refusing", r_watch.stderr.lower())

    @unittest.skipUnless(RUST_BIN.is_file(), "Release paithosh binary not built")
    def test_36_legacy_non_repo_runtime_modules_auto_migration(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)

            # Case A: Non-repo standalone install migrates XDG_DATA_HOME/paithosh/modules -> paithosh-modules
            share_a = base / "case_a" / "share"
            legacy_a = share_a / "paithosh" / "modules" / "demo"
            legacy_a.mkdir(parents=True)
            (legacy_a / "module.json").write_text('{"id":"demo","name":"Demo","version":"1.0.0"}', encoding="utf-8")
            env_a = {"HOME": str(base / "case_a"), "XDG_DATA_HOME": str(share_a), "PATH": MINIMAL_PATH}
            info_a = json.loads(subprocess.check_output([str(RUST_BIN), "__internal", "software", "info"], env=env_a, text=True))
            self.assertEqual(info_a["runtimeDir"], str(share_a / "paithosh-modules"))
            self.assertTrue((share_a / "paithosh-modules" / "demo" / "module.json").is_file())
            self.assertFalse((share_a / "paithosh" / "modules").exists())

            # Case B: Real git repo checkout NEVER gets its modules/ migrated or moved
            share_b = base / "case_b" / "share"
            repo_b = share_b / "paithosh"
            (repo_b / ".git").mkdir(parents=True)
            (repo_b / "modules" / "music").mkdir(parents=True)
            (repo_b / "modules" / "music" / "module.json").write_text('{"id":"music","name":"Music","version":"1.0.0"}', encoding="utf-8")
            env_b = {"HOME": str(base / "case_b"), "XDG_DATA_HOME": str(share_b), "PATH": MINIMAL_PATH}
            info_b = json.loads(subprocess.check_output([str(RUST_BIN), "__internal", "software", "info"], env=env_b, text=True))
            self.assertEqual(info_b["runtimeDir"], str(share_b / "paithosh-modules"))
            self.assertTrue((repo_b / "modules" / "music" / "module.json").is_file())
            self.assertFalse((share_b / "paithosh-modules").exists())


class TestPrebuiltManifestUpdater(UpdaterTestMixin, unittest.TestCase):
    """End-to-end verification of CI manifest-gated updates & prebuilt binaries."""

    BUILD_SH = REPO_ROOT / "installer" / "lib" / "build-native.sh"
    NATIVE_PY = REPO_ROOT / "installer" / "lib" / "native-release.py"

    def _no_cargo_path(self, base: Path) -> str:
        bin_dir = base / "nocargo_bin"
        bin_dir.mkdir(exist_ok=True)
        for tool in (
            "bash", "sh", "python3", "git", "dirname", "basename", "mkdir", "ln", "chmod",
            "find", "head", "tail", "tr", "mv", "rm", "mktemp", "mkfifo", "timeout", "grep",
            "sed", "awk", "cat", "id", "cmp", "readlink", "sha256sum", "diff", "cp", "install",
            "pgrep", "wc", "cut",
        ):
            p = shutil.which(tool)
            if p and not (bin_dir / tool).exists():
                (bin_dir / tool).symlink_to(p)
        return str(bin_dir)

    def _setup_prebuilt_repo(self, base: Path) -> tuple[Path, Path, Path, Path]:
        origin, work, local = self._create_repo_pair(base, with_music_module=False)
        shutil.copy2(self.BUILD_SH, work / "installer" / "lib" / "build-native.sh")
        shutil.copy2(self.NATIVE_PY, work / "installer" / "lib" / "native-release.py")
        (work / "shell" / "commands.json").write_text('{"commands":[]}\n', encoding="utf-8")
        (work / "paisho" / "blackspace").mkdir(parents=True, exist_ok=True)
        (work / "paisho" / "blackspace" / "alert-9note.wav").write_bytes(b"RIFFdemo")
        (work / "backend" / "Cargo.toml").write_text('[package]\nname = "paithosh"\nversion = "0.1.0"\nedition = "2024"\n', encoding="utf-8")
        (work / "backend" / "src" / "main.rs").write_text("fn main() { /* v1 */ }\n", encoding="utf-8")
        (work / "paisho" / "Cargo.toml").write_text('[package]\nname = "paisho"\nversion = "0.1.0"\nedition = "2024"\n', encoding="utf-8")
        (work / "paisho" / "Cargo.lock").write_text("# paisho lock v1\n", encoding="utf-8")
        (work / "paisho" / "src" / "main.rs").write_text("fn main() { /* paisho v1 */ }\n", encoding="utf-8")
        (work / "paisho" / "compositor" / "src").mkdir(parents=True, exist_ok=True)
        (work / "paisho" / "compositor" / ".gitignore").write_text("/target/\n", encoding="utf-8")
        (work / "paisho" / "compositor" / "Cargo.toml").write_text('[package]\nname = "paisho-compositor"\nversion = "0.1.0"\nedition = "2024"\n', encoding="utf-8")
        (work / "paisho" / "compositor" / "Cargo.lock").write_text("# comp lock v1\n", encoding="utf-8")
        (work / "paisho" / "compositor" / "src" / "main.rs").write_text("fn main() { /* comp v1 */ }\n", encoding="utf-8")
        git(work, "add", ".")
        git(work, "commit", "-q", "-m", "add native crates v1")
        git(work, "push", "-q", "origin", "master")
        git(local, "pull", "-q", "--ff-only", "origin", "master")

        rel_root = base / "mock_releases"
        rel_root.mkdir(parents=True, exist_ok=True)
        return origin, work, local, rel_root

    def _publish_mock_manifest(
        self,
        rel_root: Path,
        work: Path,
        stream: str,
        commit: str,
        tag: str,
        version_marker: str,
        changelog: str = "",
        corrupt_paithosh: bool = False,
    ) -> dict[str, object]:
        import hashlib

        fps = json.loads(subprocess.check_output(["python3", str(self.NATIVE_PY), "fingerprint", str(work)], text=True))
        if stream == "release":
            dl_dir = rel_root / "releases" / "latest" / "download"
        else:
            dl_dir = rel_root / "releases" / "download" / "nightly"
        dl_dir.mkdir(parents=True, exist_ok=True)

        bins_map = {}
        for key in ("paithosh", "paisho", "paisho-compositor"):
            fp = fps[key]
            asset = f"{key}-linux-x86_64-{fp[:12]}" if stream == "main" else f"{key}-linux-x86_64"
            p = dl_dir / asset
            p.write_text(f"#!/usr/bin/env bash\necho '{key} {version_marker}'\nexit 0\n", encoding="utf-8")
            p.chmod(0o755)
            sha = hashlib.sha256(p.read_bytes()).hexdigest()
            if corrupt_paithosh and key == "paithosh":
                p.write_text("#!/usr/bin/env bash\necho tampered\n", encoding="utf-8")
            bins_map[key] = {
                "asset": asset,
                "url": p.resolve().as_uri(),
                "sha256": sha,
                "source_fingerprint": fp,
            }

        manifest = {
            "schema": 1,
            "stream": stream,
            "tag": tag,
            "commit": commit,
            "built_at": "2026-12-25T15:00:00Z",
            "arch": "x86_64",
            "changelog": changelog,
            "binaries": bins_map,
        }
        (dl_dir / "manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
        return manifest

    def test_37_main_stream_mid_build_guard_and_green_light_zero_cargo(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, work, local, rel_root = self._setup_prebuilt_repo(base)
            commit_a = git(work, "rev-parse", "HEAD").stdout.strip()
            self._publish_mock_manifest(rel_root, work, "main", commit_a, "nightly", "v1")

            # Push commit B to master while nightly manifest STILL points to commit A (CI mid-build!)
            commit_b = self._commit_upstream(
                work,
                {
                    "shell/shell.qml": "// shell v2\n",
                    "backend/src/main.rs": "fn main() { /* v2 */ }\n",
                },
                "feat: v2 backend & shell",
            )

            extra = {
                "PATH": self._no_cargo_path(base),
                "PAITHOSH_RELEASE_BASE_URL": rel_root.resolve().as_uri(),
                "PAITHOSH_MOCK_ARCH": "x86_64",
            }
            res_mid, kv_mid = self._run_check(base, local, "main", extra_env=extra)
            self.assertEqual(res_mid.returncode, 0, res_mid.stderr + res_mid.stdout)
            self.assertEqual(kv_mid.get("BEHIND"), "0", f"Must NOT report update while CI is building B: {kv_mid}")

            # Now CI finishes building commit B and atomically updates nightly/manifest.json (green light!)
            self._publish_mock_manifest(rel_root, work, "main", commit_b, "nightly", "v2")

            res_ready, kv_ready = self._run_check(base, local, "main", extra_env=extra)
            self.assertEqual(res_ready.returncode, 0, res_ready.stderr + res_ready.stdout)
            self.assertEqual(kv_ready.get("BEHIND"), "1", kv_ready)

            # Apply update with ZERO cargo/rustc in PATH -> downloads prebuilt binaries cleanly!
            upd = self._run_update(base, local, "main", extra_env=extra)
            self.assertEqual(upd.returncode, 0, upd.stderr + upd.stdout)
            self.assertNotIn("NEEDS_CARGO=1", upd.stdout)
            self.assertNotIn("PAITHOSH_BUILD_WARN=1", upd.stdout)
            self.assertNotIn("PAISHO_BUILD_WARN=1", upd.stdout)
            self._assert_clean_at(local, commit_b)

            # Verify all 3 prebuilt binaries installed & executable, and build-native --status-json reports fresh!
            for rel, bname in (("backend", "paithosh"), ("paisho", "paisho"), ("paisho/compositor", "paisho-compositor")):
                bp = local / rel / "target" / "release" / bname
                self.assertTrue(bp.is_file() and os.access(bp, os.X_OK), f"missing {bp}")
                out = subprocess.check_output([str(bp), "--help"], text=True).strip()
                self.assertEqual(out, f"{bname} v2")

            st = json.loads(subprocess.check_output(
                ["bash", str(local / "installer" / "lib" / "build-native.sh"), "--repo-root", str(local), "--status-json"],
                env=self._build_env(base, extra),
                text=True,
            ))
            self.assertTrue(st["paithoshOk"])
            self.assertFalse(st["paithoshNeedsRebuild"], st)
            self.assertTrue(st["paishoOk"])
            self.assertTrue(st["compositorOk"])
            self.assertFalse(st["paishoNeedsRebuild"], st)

    def test_38_main_stream_qml_only_skips_binary_redownload(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, work, local, rel_root = self._setup_prebuilt_repo(base)
            commit_a = git(work, "rev-parse", "HEAD").stdout.strip()
            self._publish_mock_manifest(rel_root, work, "main", commit_a, "nightly", "v1")
            extra = {
                "PATH": self._no_cargo_path(base),
                "PAITHOSH_RELEASE_BASE_URL": rel_root.resolve().as_uri(),
                "PAITHOSH_MOCK_ARCH": "x86_64",
            }
            upd1 = self._run_update(base, local, "main", extra_env=extra)
            self.assertEqual(upd1.returncode, 0, upd1.stderr + upd1.stdout)

            # Commit C touches only QML -> manifest reuses same binary SHA256
            commit_c = self._commit_upstream(work, {"shell/shell.qml": "// shell v3\n"}, "ui: qml tweak")
            self._publish_mock_manifest(rel_root, work, "main", commit_c, "nightly", "v1")

            upd2 = self._run_update(base, local, "main", extra_env=extra)
            self.assertEqual(upd2.returncode, 0, upd2.stderr + upd2.stdout)
            self._assert_clean_at(local, commit_c)
            self.assertNotIn("Downloading core backend", upd2.stdout)
            self.assertNotIn("Downloading session supervisor", upd2.stdout)

    def test_39_release_stream_draft_guard_and_published_manifest(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, work, local, rel_root = self._setup_prebuilt_repo(base)
            commit_1 = git(work, "rev-parse", "HEAD").stdout.strip()
            git(work, "tag", "2026.12.25")
            git(work, "push", "-q", "origin", "2026.12.25")
            git(local, "fetch", "-q", "--tags", "origin")
            git(local, "checkout", "-q", "--detach", "2026.12.25")
            self._publish_mock_manifest(rel_root, work, "release", commit_1, "2026.12.25", "r1", changelog="Release 1 notes")

            # Push new tag 2026.12.26 while CI Draft Release is still building (latest/download/manifest.json still 2026.12.25!)
            commit_2 = self._commit_upstream(
                work,
                {"backend/src/main.rs": "fn main() { /* r2 */ }\n"},
                "release 2026.12.26",
                tag="2026.12.26",
            )
            extra = {
                "PATH": self._no_cargo_path(base),
                "PAITHOSH_RELEASE_BASE_URL": rel_root.resolve().as_uri(),
                "PAITHOSH_MOCK_ARCH": "x86_64",
            }
            res_draft, kv_draft = self._run_check(base, local, "release", extra_env=extra)
            self.assertEqual(res_draft.returncode, 0, res_draft.stderr + res_draft.stdout)
            self.assertEqual(kv_draft.get("TARGET"), "2026.12.25")
            self.assertEqual(kv_draft.get("BEHIND"), "0", "Must NOT expose unpublished Draft release tag")

            # Now CI publishes 2026.12.26 -> latest/download/manifest.json flips atomically
            self._publish_mock_manifest(rel_root, work, "release", commit_2, "2026.12.26", "r2", changelog="- Added CI prebuilt binaries")

            res_pub, kv_pub = self._run_check(base, local, "release", extra_env=extra)
            self.assertEqual(res_pub.returncode, 0, res_pub.stderr + res_pub.stdout)
            self.assertEqual(kv_pub.get("TARGET"), "2026.12.26")
            self.assertEqual(kv_pub.get("BEHIND"), "1")
            self.assertIn("CHANGELOG=- Added CI prebuilt binaries", res_pub.stdout)

            upd = self._run_update(base, local, "release", extra_env=extra)
            self.assertEqual(upd.returncode, 0, upd.stderr + upd.stdout)
            self._assert_clean_at(local, commit_2)
            out = subprocess.check_output([str(local / "backend" / "target" / "release" / "paithosh"), "--help"], text=True).strip()
            self.assertEqual(out, "paithosh r2")

    def test_40_sha256_tamper_rejected_and_local_cargo_fallback(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, work, local, rel_root = self._setup_prebuilt_repo(base)
            commit_a = git(work, "rev-parse", "HEAD").stdout.strip()
            self._publish_mock_manifest(rel_root, work, "main", commit_a, "nightly", "v1", corrupt_paithosh=True)

            # 1. Without cargo: tampered binary fails cleanly (exit 1, NOT exit 10 NEEDS_CARGO)
            extra = {
                "PATH": self._no_cargo_path(base),
                "PAITHOSH_RELEASE_BASE_URL": rel_root.resolve().as_uri(),
                "PAITHOSH_MOCK_ARCH": "x86_64",
            }
            res_fail = subprocess.run(
                ["bash", str(local / "installer" / "lib" / "build-native.sh"), "--repo-root", str(local), "--target", "paithosh", "--stream", "main"],
                env=self._build_env(base, extra),
                capture_output=True, text=True, check=False,
            )
            self.assertEqual(res_fail.returncode, 1, res_fail.stderr)
            self.assertIn("SHA256 mismatch", res_fail.stderr)

            # 2. With cargo/rustc/cc available: falls back to local cargo build automatically
            fb_bin = base / "with_cargo_bin"
            fb_bin.mkdir()
            for name, body in (
                ("rustc", "echo 'rustc 1.90.0 (test)'\n"),
                ("cc", "exit 0\n"),
                (
                    "cargo",
                    'm=""; while [ $# -gt 0 ]; do [ "$1" = "--manifest-path" ] && { m="$2"; shift 2; continue; }; shift; done\n'
                    'd="$(dirname "$m")/target/release"; mkdir -p "$d"\n'
                    'printf "#!/usr/bin/env bash\\necho local-fallback\\nexit 0\\n" > "$d/paithosh"\n'
                    'chmod +x "$d/paithosh"\n',
                ),
            ):
                p = fb_bin / name
                p.write_text("#!/usr/bin/env bash\n" + body, encoding="utf-8")
                p.chmod(0o755)
            extra_fb = dict(extra, PATH=f"{fb_bin}:{extra['PATH']}")
            res_fb = subprocess.run(
                ["bash", str(local / "installer" / "lib" / "build-native.sh"), "--repo-root", str(local), "--target", "paithosh", "--stream", "main"],
                env=self._build_env(base, extra_fb),
                capture_output=True, text=True, check=False,
            )
            self.assertEqual(res_fb.returncode, 0, res_fb.stderr + res_fb.stdout)
            self.assertIn("falling back to local cargo build", res_fb.stderr)
            out = subprocess.check_output([str(local / "backend" / "target" / "release" / "paithosh"), "--help"], text=True).strip()
            self.assertEqual(out, "local-fallback")

    def test_41_local_rust_edit_invalidates_prebuilt_stamp(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, work, local, rel_root = self._setup_prebuilt_repo(base)
            commit_a = git(work, "rev-parse", "HEAD").stdout.strip()
            self._publish_mock_manifest(rel_root, work, "main", commit_a, "nightly", "v1")
            extra = {
                "PATH": self._no_cargo_path(base),
                "PAITHOSH_RELEASE_BASE_URL": rel_root.resolve().as_uri(),
                "PAITHOSH_MOCK_ARCH": "x86_64",
            }
            res = subprocess.run(
                ["bash", str(local / "installer" / "lib" / "build-native.sh"), "--repo-root", str(local), "--target", "paithosh", "--stream", "main"],
                env=self._build_env(base, extra),
                capture_output=True, text=True, check=False,
            )
            self.assertEqual(res.returncode, 0, res.stderr + res.stdout)

            # Edit shell/commands.json (embedded via include_str! in backend) -> must mark paithosh outdated!
            (local / "shell" / "commands.json").write_text('{"commands":["new"]}\n', encoding="utf-8")
            st = json.loads(subprocess.check_output(
                ["bash", str(local / "installer" / "lib" / "build-native.sh"), "--repo-root", str(local), "--status-json"],
                env=self._build_env(base, extra),
                text=True,
            ))
            self.assertTrue(st["paithoshNeedsRebuild"], st)
            self.assertEqual(st["paithoshStaleReason"], "outdated")


class TestUrlHandlerRegistration(unittest.TestCase, UpdaterTestMixin):
    def test_42_update_shell_registers_url_handler_idempotently(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            _, _, local = self._create_repo_pair(base)
            stub_bin = base / "stub_bin"
            stub_bin.mkdir()
            mime_log = base / "xdg_mime.log"
            xdg_mime = stub_bin / "xdg-mime"
            xdg_mime.write_text(
                f'#!/usr/bin/env bash\necho "$*" >> "{mime_log}"\nexit 0\n',
                encoding="utf-8",
            )
            xdg_mime.chmod(0o755)
            upd_db = stub_bin / "update-desktop-database"
            upd_db.write_text("#!/usr/bin/env bash\nexit 0\n", encoding="utf-8")
            upd_db.chmod(0o755)

            extra_env = {"PATH": f"{stub_bin}:{MINIMAL_PATH}"}
            upd1 = self._run_update(base, local, "main", extra_env=extra_env)
            self.assertEqual(upd1.returncode, 0, upd1.stderr + upd1.stdout)

            desktop = base / "home" / ".local" / "share" / "applications" / "paithosh-url.desktop"
            self.assertTrue(desktop.is_file(), f"Expected {desktop} to be created by update-shell.sh")
            content1 = desktop.read_text(encoding="utf-8")
            self.assertIn("MimeType=x-scheme-handler/paithosh;", content1)
            self.assertIn("open-url %u", content1)
            self.assertTrue(mime_log.is_file(), "Expected xdg-mime to register x-scheme-handler/paithosh")
            self.assertIn("default paithosh-url.desktop x-scheme-handler/paithosh", mime_log.read_text(encoding="utf-8"))

            upd2 = self._run_update(base, local, "main", extra_env=extra_env)
            self.assertEqual(upd2.returncode, 0, upd2.stderr + upd2.stdout)
            content2 = desktop.read_text(encoding="utf-8")
            self.assertEqual(content1, content2, "Repeated update-shell.sh runs must keep desktop file identical")


if __name__ == "__main__":
    unittest.main(verbosity=2)
