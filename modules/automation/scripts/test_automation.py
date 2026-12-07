#!/usr/bin/env python3
"""Unit tests for paithosh-automation.py."""

import importlib.util
import io
import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock

SCRIPT_PATH = Path(__file__).resolve().parent / "paithosh-automation.py"
SPEC = importlib.util.spec_from_file_location("paithosh_automation", SCRIPT_PATH)
assert SPEC and SPEC.loader
auto = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(auto)


class TestAutomationEngine(unittest.TestCase):
    def test_match_windows_no_double_claim(self):
        preset_apps = [
            {"name": "Term 1", "exec": "kitty", "wmClass": "kitty", "workspace": 1},
            {"name": "Term 2", "exec": "kitty", "wmClass": "kitty", "workspace": 2},
            {"name": "Browser", "exec": "firefox", "wmClass": "firefox", "workspace": 3},
        ]
        windows = [
            {"address": "0x1", "class": "kitty", "initialClass": "kitty", "workspaceId": 4},
            {"address": "0x2", "class": "firefox", "initialClass": "firefox", "workspaceId": 5},
        ]
        reused, to_launch, unmatched = auto.match_preset_windows(preset_apps, windows)
        self.assertEqual(len(reused), 2)
        self.assertEqual(reused[0][1]["address"], "0x1")
        self.assertEqual(reused[1][1]["address"], "0x2")
        self.assertEqual(len(to_launch), 1)
        self.assertEqual(to_launch[0]["name"], "Term 2")
        self.assertEqual(unmatched, [])

    def test_plan_activation_reuse_stash_and_preset_switch(self):
        coding = {
            "id": "coding",
            "name": "Coding",
            "icon": "code",
            "slot": 1,
            "focusWorkspace": 1,
            "apps": [
                {"name": "Antigravity", "exec": "antigravity", "wmClass": "Antigravity", "workspace": 1},
                {"name": "Browser", "exec": "firefox", "wmClass": "firefox", "workspace": 2},
            ],
        }
        initial_clients = [
            {"address": "0xbr", "class": "firefox", "initialClass": "firefox", "pid": 100, "workspace": {"id": 3}},
            {"address": "0xkt", "class": "kitty", "initialClass": "kitty", "pid": 101, "workspace": {"id": 1}},
        ]
        plan1 = auto.plan_activation(
            coding, initial_clients, active_ws=3, existing_session=None, stash_ws="special:paithosh_auto_stash"
        )
        self.assertEqual(plan1["close_addresses"], [])
        self.assertEqual(len(plan1["launch_apps"]), 1)
        self.assertEqual(plan1["launch_apps"][0]["name"], "Antigravity")
        self.assertIn(auto.lua_move_window("0xbr", 2), plan1["move_commands"])
        self.assertIn(auto.lua_move_window("0xkt", "special:paithosh_auto_stash"), plan1["move_commands"])
        self.assertIn(auto.lua_focus_workspace(1), plan1["move_commands"])

        sess1 = plan1["new_session"]
        sess1["launchedAddresses"] = ["0xag"]
        self.assertEqual(sess1["originalActiveWorkspace"], 3)
        self.assertEqual(sess1["reusedAddresses"], ["0xbr"])
        self.assertEqual(sess1["stashedAddresses"], ["0xkt"])

        # Switch to a second preset that keeps Browser (WS 4) and adds Terminal (reused from stash)
        research = {
            "id": "research",
            "name": "Research",
            "icon": "globe",
            "slot": 2,
            "focusWorkspace": 4,
            "apps": [
                {"name": "Browser", "exec": "firefox", "wmClass": "firefox", "workspace": 4},
                {"name": "Terminal", "exec": "kitty", "wmClass": "kitty", "workspace": 5},
            ],
        }
        clients_after_1 = [
            {"address": "0xbr", "class": "firefox", "initialClass": "firefox", "pid": 100, "workspace": {"id": 2}},
            {"address": "0xag", "class": "Antigravity", "initialClass": "Antigravity", "pid": 200, "workspace": {"id": 1}},
            {"address": "0xkt", "class": "kitty", "initialClass": "kitty", "pid": 101, "workspace": {"id": -99}},
        ]
        plan2 = auto.plan_activation(
            research, clients_after_1, active_ws=1, existing_session=sess1, stash_ws="special:paithosh_auto_stash"
        )
        # Antigravity was launched by preset 1 and not needed by preset 2 -> closed
        self.assertEqual(plan2["close_addresses"], ["0xag"])
        self.assertEqual(plan2["launch_apps"], [])
        self.assertIn(auto.lua_move_window("0xbr", 4), plan2["move_commands"])
        self.assertIn(auto.lua_move_window("0xkt", 5), plan2["move_commands"])
        # Original workspace snapshot is preserved
        self.assertEqual(plan2["new_session"]["originalActiveWorkspace"], 3)

        # Closing preset 2 restores both 0xbr -> WS 3 and 0xkt -> WS 1, focuses WS 3
        close_cmds = auto.plan_close(plan2["new_session"], clients_after_1)
        self.assertIn(auto.lua_move_window("0xbr", 3), close_cmds)
        self.assertIn(auto.lua_move_window("0xkt", 1), close_cmds)
        self.assertIn(auto.lua_focus_workspace(3), close_cmds)

    def test_clean_desktop_exec_strips_field_and_dangling_url_flag(self):
        self.assertEqual(auto.clean_desktop_exec("/usr/bin/discord --url -- %u"), "/usr/bin/discord")
        self.assertEqual(auto.clean_desktop_exec("firefox %U"), "firefox")

    def test_save_status_and_sync_binds_isolated(self):
        with tempfile.TemporaryDirectory() as tmp:
            env = {"XDG_CONFIG_HOME": tmp}
            with mock.patch.dict(os.environ, env):
                with mock.patch.object(auto, "_hypr_eval") as mock_eval:
                    payload = {
                        "settings": {
                            "keybindsEnabled": True,
                            "modifier": "SUPER + ALT",
                            "closeKey": "X",
                            "stashWorkspace": "special:paithosh_auto_stash",
                            "focusFirstWorkspace": True,
                        },
                        "presets": [
                            {
                                "id": "coding",
                                "name": "Coding",
                                "icon": "code",
                                "slot": 1,
                                "focusWorkspace": 1,
                                "apps": [
                                    {"name": "Firefox", "exec": "firefox", "wmClass": "firefox", "workspace": 2}
                                ],
                            }
                        ],
                    }
                    with mock.patch("sys.stdin", io.StringIO(json.dumps(payload))):
                        rc = auto.cmd_save("/opt/paithosh-automation.py", "/opt/shell")
                    self.assertEqual(rc, 0)
                    self.assertTrue(mock_eval.called)

                    status = auto.get_status_payload()
                    self.assertEqual(len(status["presets"]), 1)
                    self.assertEqual(status["presets"][0]["slot"], 1)
                    self.assertIsNone(status["session"])

                    lua_path = Path(tmp) / "hypr" / "config" / "automation.lua"
                    self.assertTrue(lua_path.exists())
                    lua_txt = lua_path.read_text(encoding="utf-8")
                    self.assertIn('hl.bind("SUPER + ALT + 1"', lua_txt)
                    self.assertIn('hl.bind("SUPER + ALT + X"', lua_txt)

                    auto.cmd_sync_binds(True, "/opt/paithosh-automation.py", "/opt/shell")
                    self.assertIn("disabled", lua_path.read_text(encoding="utf-8"))


if __name__ == "__main__":
    unittest.main()
