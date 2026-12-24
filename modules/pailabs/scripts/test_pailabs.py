#!/usr/bin/env python3
"""Unit & integration tests for Pailabs Python CLI and QML codegen."""

from __future__ import annotations

import json
import os
import stat
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent
CLI_PATH = SCRIPT_DIR / "pailabs-cli.py"
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

import pailabs_codegen as codegen  # noqa: E402


class PailabsTestBase(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory(prefix="pailabs-test-")
        self.tmp_root = Path(self._tmp.name)
        self.cfg_dir = self.tmp_root / "config"
        self.rt_dir = self.tmp_root / "runtime"
        self.export_dir = self.tmp_root / "export"
        self.backend_dir = self.tmp_root / "user-backend"
        self.cfg_dir.mkdir(parents=True)
        self.rt_dir.mkdir(parents=True)
        self.export_dir.mkdir(parents=True)
        self.backend_dir.mkdir(parents=True)
        self.env = os.environ.copy()
        self.env["PAILABS_CONFIG_DIR"] = str(self.cfg_dir)
        self.env["PAILABS_RUNTIME_DIR"] = str(self.rt_dir)

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def run_cli(self, *args: str, stdin_data: str | None = None) -> tuple[int, dict]:
        proc = subprocess.run(
            [sys.executable, str(CLI_PATH), *args],
            input=stdin_data,
            text=True,
            capture_output=True,
            env=self.env,
            timeout=20,
        )
        payload = json.loads((proc.stdout or "{}").strip() or "{}")
        return proc.returncode, payload


class TestCodegenAndParser(unittest.TestCase):
    def test_validate_ids(self) -> None:
        self.assertTrue(codegen.is_valid_module_id("my-tool_01"))
        self.assertFalse(codegen.is_valid_module_id(""))
        self.assertFalse(codegen.is_valid_module_id("BadCaps"))
        self.assertFalse(codegen.is_valid_module_id("settings"))
        self.assertFalse(codegen.is_valid_module_id("pailabs"))
        self.assertFalse(codegen.is_valid_module_id("../escape"))

    def test_parse_and_lint_custom_qml(self) -> None:
        src = """pragma Singleton
import QtQuick
import qs.services
Item {
    property string label: "Load"
    property real level: 0.75
    property bool active: true
    property int count: 4
    Rectangle {
        property string nestedIgnore: "nope"
        color: "#ffffff"
    }
}
"""
        props = codegen.parse_qml_properties(src)
        self.assertEqual([p["name"] for p in props], ["label", "level", "active", "count"])
        self.assertEqual(props[0]["defaultValue"], "Load")
        self.assertEqual(props[1]["defaultValue"], 0.75)
        self.assertIs(props[2]["defaultValue"], True)
        self.assertEqual(props[3]["defaultValue"], 4)
        warnings = codegen.lint_custom_qml(src)
        self.assertEqual(len(warnings), 3)

    def test_generate_all_frames_components_and_actions(self) -> None:
        project = {
            "meta": {
                "id": "kitchen-sink",
                "name": "Kitchen Sink",
                "version": "1.2.0",
                "description": "Tests every node type.",
                "category": "Developer",
                "icon": "code",
                "keywords": "test",
            },
            "island": {"attachable": True, "detachable": True, "preferredWidth": 920, "preferredHeight": 626},
            "layout": {"sharedSidebar": True, "sidebarCompact": True, "sidebarTitle": "Sink"},
            "state": [
                {"key": "msg", "type": "string", "defaultValue": "hi", "persist": True},
                {"key": "pct", "type": "real", "defaultValue": 0.4, "persist": False},
                {"key": "flag", "type": "bool", "defaultValue": False, "persist": False},
            ],
            "pages": [
                {
                    "id": "home",
                    "title": "Home",
                    "icon": "home",
                    "kind": "screen",
                    "root": {
                        "id": "r1",
                        "kind": "frame",
                        "type": "column",
                        "children": [
                            {"id": "c_h", "kind": "component", "type": "heading", "props": {"text": "Title"}},
                            {"id": "c_t", "kind": "component", "type": "text", "props": {"text": "Val: {{state.msg}}", "mono": True}},
                            {"id": "c_sl", "kind": "component", "type": "sectionLabel", "props": {"text": "Section"}},
                            {"id": "c_ic", "kind": "component", "type": "icon", "props": {"iconName": "terminal"}},
                            {"id": "c_pb", "kind": "component", "type": "progressBar", "bindings": {"value": "pct"}},
                            {"id": "c_dv", "kind": "component", "type": "divider"},
                            {"id": "c_sp", "kind": "component", "type": "spacer"},
                            {
                                "id": "f_row",
                                "kind": "frame",
                                "type": "row",
                                "children": [
                                    {
                                        "id": "c_btn",
                                        "kind": "component",
                                        "type": "button",
                                        "props": {"text": "Run", "variant": "primary"},
                                        "events": {
                                            "onClicked": [
                                                {"type": "run_cli", "command": "{{backendDir}}/run.sh", "args": ["{{state.msg}}"], "parseMode": "json"},
                                                {"type": "open_modal", "pageId": "dlg"},
                                                {"type": "api_status", "text": "Done", "tone": "ok"},
                                            ]
                                        },
                                    },
                                    {"id": "c_lb", "kind": "component", "type": "largeButton", "props": {"title": "Preset"}},
                                    {"id": "c_hc", "kind": "component", "type": "hubCard", "props": {"title": "Hub"}},
                                ],
                            },
                            {
                                "id": "f_grid",
                                "kind": "frame",
                                "type": "grid",
                                "props": {"columns": 2},
                                "children": [
                                    {"id": "c_chk", "kind": "component", "type": "checkbox", "bindings": {"checked": "flag"}},
                                    {"id": "c_ms", "kind": "component", "type": "multiSelect", "props": {"options": ["A", "B"]}},
                                    {"id": "c_seg", "kind": "component", "type": "segmentTab", "props": {"options": ["One", "Two", "Three"], "currentValue": "One", "accentThumb": True}},
                                ],
                            },
                            {
                                "id": "f_grp",
                                "kind": "frame",
                                "type": "settingGroup",
                                "children": [
                                    {
                                        "id": "f_sr",
                                        "kind": "frame",
                                        "type": "settingRow",
                                        "props": {"title": "Row", "showDivider": False},
                                        "children": [
                                            {"id": "c_tg", "kind": "component", "type": "toggle", "bindings": {"checked": "flag"}},
                                            {"id": "c_sld", "kind": "component", "type": "slider", "bindings": {"value": "pct"}},
                                            {"id": "c_drp", "kind": "component", "type": "dropdown", "props": {"options": ["X", "Y"]}},
                                        ],
                                    }
                                ],
                            },
                            {
                                "id": "f_adv",
                                "kind": "frame",
                                "type": "advancedSection",
                                "children": [
                                    {"id": "c_inp", "kind": "component", "type": "inputField", "bindings": {"text": "msg"}}
                                ],
                            },
                            {"id": "f_scroll", "kind": "frame", "type": "scroll", "children": []},
                            {"id": "f_card", "kind": "frame", "type": "card", "children": []},
                            {"id": "f_split", "kind": "frame", "type": "split", "children": []},
                            {"id": "c_cust", "kind": "custom", "type": "StatusMeter", "props": {"label": "CPU", "level": 0.6}},
                        ],
                    },
                },
                {
                    "id": "dlg",
                    "title": "Confirm",
                    "kind": "modal",
                    "modalWidth": 380,
                    "root": {"id": "mr1", "kind": "frame", "type": "column", "children": []},
                },
            ],
        }
        custom = {"StatusMeter.qml": "import QtQuick\nItem { property string label: \"X\"; property real level: 0 }\n"}
        files = codegen.generate_module(project, custom)
        self.assertIn("module.json", files)
        self.assertIn("KitchenSinkService.qml", files)
        self.assertIn("KitchenSinkView.qml", files)
        self.assertIn("components/StatusMeter.qml", files)

        manifest = json.loads(files["module.json"])
        self.assertEqual(manifest["configFiles"], ["appconfig/kitchen-sink/kitchen-sink.json"])
        self.assertEqual(manifest["entryView"], "KitchenSinkView.qml")
        self.assertEqual(manifest["entryService"], "KitchenSinkService.qml")

        svc = files["KitchenSinkService.qml"]
        self.assertIn("Scope {", svc)
        self.assertNotIn("pragma Singleton", svc)
        self.assertIn("api.readConfig", svc)
        self.assertIn("api.writeConfig", svc)
        self.assertIn("api.cleanupModule(moduleId)", svc)

        view = files["KitchenSinkView.qml"]
        self.assertNotIn("import qs.services", view)
        self.assertIn('import "components" as Custom', view)
        self.assertIn("Custom.StatusMeter", view)
        self.assertIn("UI.Sidebar", view)
        self.assertIn("UI.Modal", view)
        self.assertIn("UI.SettingGroup", view)
        self.assertIn("UI.SettingRow", view)
        self.assertIn("UI.AdvancedSection", view)
        self.assertIn("UI.LargeButton", view)
        self.assertIn("UI.HubCard", view)
        self.assertIn("UI.MultiSelect", view)
        self.assertIn("UI.SegmentTab", view)
        self.assertIn("UI.Checkbox", view)
        self.assertIn("UI.ProgressBar", view)


class TestPailabsCli(PailabsTestBase):
    def test_project_crud_and_templates(self) -> None:
        for tmpl, pid in [("blank", "app-blank"), ("settings", "app-settings"), ("cli-tool", "app-cli")]:
            code, res = self.run_cli("create", "--id", pid, "--name", pid.title(), "--template", tmpl)
            self.assertEqual(code, 0, res)
            self.assertTrue(res["ok"])

        code, res = self.run_cli("list")
        self.assertEqual(code, 0)
        self.assertEqual(len(res["projects"]), 3)

        code, res = self.run_cli("load", "--id", "app-cli")
        self.assertEqual(code, 0)
        proj = res["project"]
        proj["meta"]["version"] = "2.0.0"

        code, res = self.run_cli("save", "--id", "app-cli", stdin_data=json.dumps(proj))
        self.assertEqual(code, 0)

        code, res = self.run_cli("duplicate", "--id", "app-cli", "--new-id", "app-cli-copy", "--new-name", "CLI Copy")
        self.assertEqual(code, 0)
        self.assertEqual(res["project"]["meta"]["version"], "2.0.0")

        code, res = self.run_cli("delete", "--id", "app-cli-copy")
        self.assertEqual(code, 0)

        # Reject reserved ID
        code, res = self.run_cli("create", "--id", "settings", "--name", "Bad")
        self.assertNotEqual(code, 0)
        self.assertFalse(res["ok"])

    def test_custom_qml_roundtrip(self) -> None:
        self.run_cli("create", "--id", "cust-app", "--name", "Custom App")
        qml_src = 'import QtQuick\nItem { property string badge: "OK"; property int count: 3 }\n'
        code, res = self.run_cli("custom-save", "--id", "cust-app", "--name", "MyBadge", stdin_data=qml_src)
        self.assertEqual(code, 0, res)
        self.assertEqual([p["name"] for p in res["props"]], ["badge", "count"])

        code, res = self.run_cli("custom-read", "--id", "cust-app", "--name", "MyBadge")
        self.assertEqual(code, 0)
        self.assertIn('property string badge: "OK"', res["source"])

        src_file = self.tmp_root / "ExternalChip.qml"
        src_file.write_text('import QtQuick\nItem { property bool on: false }\n', encoding="utf-8")
        code, res = self.run_cli("custom-import", "--id", "cust-app", "--src", str(src_file))
        self.assertEqual(code, 0, res)
        self.assertEqual(res["name"], "ExternalChip")

        code, res = self.run_cli("custom-delete", "--id", "cust-app", "--name", "ExternalChip")
        self.assertEqual(code, 0)

    def test_build_runtime_guard_backend_exec_and_export(self) -> None:
        # 1. Create a fake system module without .pailabs-built marker
        sys_mod = self.rt_dir / "sys-tool"
        sys_mod.mkdir()
        (sys_mod / "module.json").write_text('{"id":"sys-tool"}', encoding="utf-8")

        self.run_cli("create", "--id", "sys-tool", "--name", "Sys Tool")
        code, res = self.run_cli("build", "--id", "sys-tool", "--target", "runtime")
        self.assertNotEqual(code, 0)
        self.assertIn(".pailabs-built", res["error"])

        # Refuse uninstalling non-pailabs module
        code, res = self.run_cli("uninstall-test", "--app-id", "sys-tool")
        self.assertNotEqual(code, 0)

        # 2. Prepare executable backend script + ignored .git dir
        be_script = self.backend_dir / "tool.sh"
        be_script.write_text("#!/bin/sh\necho ok\n", encoding="utf-8")
        be_script.chmod(be_script.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)
        (self.backend_dir / ".git").mkdir()
        (self.backend_dir / ".git" / "HEAD").write_text("ref: refs/heads/main\n", encoding="utf-8")

        code, res = self.run_cli(
            "create",
            "--id",
            "demo-tool",
            "--name",
            "Demo Tool",
            "--template",
            "cli-tool",
            "--backend-dir",
            str(self.backend_dir),
        )
        self.assertEqual(code, 0, res)

        # 3. Runtime build writes .pailabs-built and preserves +x
        code, res = self.run_cli("build", "--id", "demo-tool", "--target", "runtime")
        self.assertEqual(code, 0, res)
        self.assertTrue(res["backendCopied"])
        self.assertEqual(res["backendFileCount"], 1)
        rt_mod = self.rt_dir / "demo-tool"
        self.assertTrue((rt_mod / ".pailabs-built").is_file())
        self.assertFalse((rt_mod / "backend" / ".git").exists())
        copied_mode = (rt_mod / "backend" / "tool.sh").stat().st_mode
        self.assertTrue(copied_mode & stat.S_IXUSR)

        # 4. Rebuild succeeds when marker exists
        code, res = self.run_cli("build", "--id", "demo-tool", "--target", "runtime")
        self.assertEqual(code, 0, res)

        # 5. Export produces clean folder without .pailabs-built
        code, res = self.run_cli("build", "--id", "demo-tool", "--target", "export", "--dest", str(self.export_dir))
        self.assertEqual(code, 0, res)
        exp_mod = self.export_dir / "demo-tool"
        self.assertTrue((exp_mod / "module.json").is_file())
        self.assertTrue((exp_mod / "backend" / "tool.sh").is_file())
        self.assertFalse((exp_mod / ".pailabs-built").exists())

        # 6. List reports testBuild & uninstall-test removes cleanly
        code, res = self.run_cli("list")
        self.assertEqual(len(res["testBuilds"]), 1)
        self.assertEqual(res["testBuilds"][0]["appId"], "demo-tool")

        code, res = self.run_cli("uninstall-test", "--app-id", "demo-tool")
        self.assertEqual(code, 0)
        self.assertTrue(res["removed"])
        self.assertFalse(rt_mod.exists())


if __name__ == "__main__":
    unittest.main()
