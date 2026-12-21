#!/usr/bin/env python3
"""Unit & integration tests for Paithosh Input Settings backend and installer hooks."""

import importlib.util
import json
import os
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
INPUT_PY_PATH = REPO_ROOT / "shell" / "scripts" / "paithosh-input.py"
DEFAULT_INPUT_LUA = (REPO_ROOT / "defaults" / "hypr" / "config" / "input.lua").read_text(encoding="utf-8")


def _find_paithosh_bin() -> str:
    env_bin = os.environ.get("PAITHOSH_BIN", "").strip()
    if env_bin and os.access(env_bin, os.X_OK):
        return env_bin
    for cand in (
        REPO_ROOT / "backend" / "target" / "release" / "paithosh",
        Path.home() / ".local" / "bin" / "paithosh",
        Path("/usr/local/bin/paithosh"),
    ):
        if cand.is_file() and os.access(cand, os.X_OK):
            return str(cand)
    found = shutil.which("paithosh")
    assert found, "paithosh binary not found"
    return found


def _load_module(name, path):
    spec = importlib.util.spec_from_file_location(name, str(path))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class TestHyprInputDiff(unittest.TestCase):
    def setUp(self):
        self.bin = _find_paithosh_bin()

    def _compute_diff(self, rel, src_text, cur_text):
        with tempfile.TemporaryDirectory() as td:
            sp = Path(td) / "src.lua"
            cp = Path(td) / "cur.lua"
            sp.write_text(src_text, encoding="utf-8")
            cp.write_text(cur_text, encoding="utf-8")
            out = subprocess.check_output(
                [self.bin, "__internal", "hypr-diff", "diff", str(sp), str(cp), rel], text=True
            )
            return json.loads(out)

    def _reapply(self, rel, old_cur, new_src):
        with tempfile.TemporaryDirectory() as td:
            cp = Path(td) / "cur.lua"
            sp = Path(td) / "src.lua"
            op = Path(td) / "out.lua"
            cp.write_text(old_cur, encoding="utf-8")
            sp.write_text(new_src, encoding="utf-8")
            subprocess.run(
                [self.bin, "__internal", "hypr-diff", "reapply", str(cp), str(sp), rel, str(op)],
                check=True,
            )
            return op.read_text(encoding="utf-8")

    def test_managed_keys_and_device_block_produce_empty_diff(self):
        modified = (
            DEFAULT_INPUT_LUA
            .replace('kb_layout     = "us"', 'kb_layout     = "us,vn"')
            .replace('kb_variant    = ""', 'kb_variant    = "intl,"')
            .replace('kb_options    = ""', 'kb_options    = "grp:alt_shift_toggle"')
            .replace("repeat_delay  = 600", "repeat_delay  = 220")
            .replace("repeat_rate   = 25", "repeat_rate   = 40")
            .replace("sensitivity   = 0", "sensitivity   = -0.35")
            .replace('accel_profile = "adaptive"', 'accel_profile = "flat"')
            .replace("natural_scroll       = false", "natural_scroll       = true")
            .replace("tap_to_click         = true", "tap_to_click         = false")
            .replace("disable_while_typing = true", "disable_while_typing = false")
            .replace("scroll_factor        = 1.0", "scroll_factor        = 1.5")
            + '\n-- paithosh:input-devices:start\nhl.device({\n    name        = "alpsps/2-alps-dualpoint-touchpad",\n    sensitivity = 0.25,\n})\n-- paithosh:input-devices:end\n'
        )
        res = self._compute_diff("config/input.lua", DEFAULT_INPUT_LUA, modified)
        self.assertEqual(res["lines"], [], f"Expected zero user diff, got: {res}")

    def test_custom_gesture_is_detected_in_diff(self):
        modified = DEFAULT_INPUT_LUA + '\nhl.gesture({\n    fingers = 4,\n    direction = "vertical",\n    action = "close",\n})\n'
        res = self._compute_diff("config/input.lua", DEFAULT_INPUT_LUA, modified)
        self.assertGreater(len(res["lines"]), 0)

    def test_reapply_settings_preserves_managed_values_and_devices(self):
        old_cur = (
            DEFAULT_INPUT_LUA
            .replace('kb_layout     = "us"', 'kb_layout     = "de"')
            .replace("repeat_delay  = 600", "repeat_delay  = 300")
            .replace('accel_profile = "adaptive"', 'accel_profile = "flat"')
            .replace("natural_scroll       = false", "natural_scroll       = true")
            + '\n-- paithosh:input-devices:start\nhl.device({\n    name        = "synaptics-touchpad",\n    sensitivity = 0.40,\n})\n-- paithosh:input-devices:end\n'
        )
        new_src = DEFAULT_INPUT_LUA + "\n-- upstream default note\n"
        merged = self._reapply("config/input.lua", old_cur, new_src)
        self.assertIn('kb_layout     = "de"', merged)
        self.assertIn("repeat_delay  = 300", merged)
        self.assertIn('accel_profile = "flat"', merged)
        self.assertIn("natural_scroll       = true", merged)
        self.assertIn("synaptics-touchpad", merged)
        self.assertIn("sensitivity = 0.40", merged)
        self.assertIn("-- upstream default note", merged)


class TestXkbAndHyprInput(unittest.TestCase):
    def setUp(self):
        self.mod = _load_module("paithosh_input", INPUT_PY_PATH)

    def test_xkb_layouts_include_common_codes(self):
        res = self.mod.get_xkb_layouts()
        codes = {x["code"] for x in res["layouts"]}
        for expected in ("us", "vn", "de", "fr"):
            self.assertIn(expected, codes)

    def test_xkb_keymap_variants_and_fallback(self):
        us = self.mod.get_xkb_keymap("us")
        us_row1 = {k["code"]: k for k in us["rows"][1]}
        self.assertEqual(us_row1["AD01"]["base"], "q")
        self.assertEqual(us_row1["AD06"]["base"], "y")

        de = self.mod.get_xkb_keymap("de")
        de_row1 = {k["code"]: k for k in de["rows"][1]}
        de_row3 = {k["code"]: k for k in de["rows"][3]}
        self.assertEqual(de_row1["AD06"]["base"], "z")
        self.assertEqual(de_row3["AB01"]["base"], "y")

        fr = self.mod.get_xkb_keymap("fr")
        fr_row1 = {k["code"]: k for k in fr["rows"][1]}
        self.assertEqual(fr_row1["AD01"]["base"], "a")
        self.assertEqual(fr_row1["AD02"]["base"], "z")

        missing = self.mod.get_xkb_keymap("nonexistent_zz")
        miss_row1 = {k["code"]: k for k in missing["rows"][1]}
        self.assertEqual(miss_row1["AD01"]["base"], "q")

    def test_write_and_read_hypr_input_round_trip(self):
        with tempfile.TemporaryDirectory() as td:
            cfg_path = Path(td) / "input.lua"
            cfg_path.write_text(DEFAULT_INPUT_LUA, encoding="utf-8")
            payload = {
                "kbLayout": "us,vn",
                "kbVariant": "intl,",
                "kbOptions": "grp:alt_shift_toggle",
                "repeatDelay": 240,
                "repeatRate": 45,
                "mouseSensitivity": -0.35,
                "accelProfile": "",  # must normalize to "adaptive", never ""
                "touchpadNaturalScroll": True,
                "touchpadTapToClick": False,
                "touchpadDisableWhileTyping": False,
                "touchpadScrollFactor": 1.4,
                "touchpads": [{"name": "alpsps/2-alps-dualpoint-touchpad", "sensitivity": 0.3}],
            }
            self.mod.write_hypr_input(payload, cfg_path)
            written = cfg_path.read_text(encoding="utf-8")
            self.assertIn("tap_to_click", written)
            self.assertNotIn("tap-to-click", written)
            self.assertIn('accel_profile = "adaptive"', written)
            self.assertIn('action    = "workspace"', written)

            parsed = self.mod.read_hypr_input(cfg_path)
            self.assertEqual(parsed["kbLayout"], "us,vn")
            self.assertEqual(parsed["kbVariant"], "intl,")
            self.assertEqual(parsed["kbOptions"], "grp:alt_shift_toggle")
            self.assertEqual(parsed["repeatDelay"], 240)
            self.assertEqual(parsed["repeatRate"], 45)
            self.assertAlmostEqual(parsed["mouseSensitivity"], -0.35)
            self.assertEqual(parsed["accelProfile"], "adaptive")
            self.assertTrue(parsed["touchpadNaturalScroll"])
            self.assertFalse(parsed["touchpadTapToClick"])
            self.assertFalse(parsed["touchpadDisableWhileTyping"])
            self.assertAlmostEqual(parsed["touchpadScrollFactor"], 1.4)
            self.assertEqual(parsed["touchpads"][0]["name"], "alpsps/2-alps-dualpoint-touchpad")
            self.assertAlmostEqual(parsed["touchpads"][0]["sensitivity"], 0.3)


class TestOpenTabletDriverBackend(unittest.TestCase):
    def setUp(self):
        self.mod = _load_module("paithosh_input", INPUT_PY_PATH)

    def test_ecma335_parser_on_hawku_and_corrupt_bytes(self):
        with tempfile.TemporaryDirectory() as td:
            corrupt = Path(td) / "corrupt.dll"
            corrupt.write_bytes(b"MZ\x00\x01\x02corrupt-garbage")
            self.assertEqual(self.mod.parse_dotnet_plugin_dll(corrupt), {})
            non_pe = Path(td) / "text.dll"
            non_pe.write_text("not a dll", encoding="utf-8")
            self.assertEqual(self.mod.parse_dotnet_plugin_dll(non_pe), {})

        hawku = Path.home() / ".config" / "OpenTabletDriver" / "Plugins" / "HawkuFilters" / "HawkuFilters.dll"
        if hawku.is_file():
            parsed = self.mod.parse_dotnet_plugin_dll(hawku)
            self.assertIn("OpenTabletDriver.Plugin.NoiseReduction", parsed)
            nr_props = {p["property"]: p for p in parsed["OpenTabletDriver.Plugin.NoiseReduction"]["properties"]}
            self.assertEqual(nr_props["Samples"]["label"], "Buffer")
            self.assertEqual(nr_props["DistanceThreshold"]["unit"], "mm")
            self.assertIn("TabletDriverFilters.Hawku.Smoothing", parsed)
            self.assertNotIn("TabletDriverFilters.MillimeterPositionedPipelineElement", parsed)
            self.assertNotIn("TabletDriverFilters.MillimeterAsyncPositionedPipelineElement", parsed)

    def test_otd_rpc_client_skips_notifications(self):
        with tempfile.TemporaryDirectory() as td:
            sock_path = os.path.join(td, "mock.sock")
            srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            srv.bind(sock_path)
            srv.listen(1)

            def serve():
                conn, _ = srv.accept()
                with conn:
                    conn.recv(4096)
                    for msg in (
                        {"jsonrpc": "2.0", "method": "Message", "params": [{"Message": "noise"}]},
                        {"jsonrpc": "2.0", "id": 1, "result": [{"Properties": {"Name": "MockTablet"}}]},
                    ):
                        b = json.dumps(msg).encode("utf-8")
                        conn.sendall(f"Content-Length: {len(b)}\r\n\r\n".encode("ascii") + b)

            t = threading.Thread(target=serve, daemon=True)
            t.start()
            with self.mod.OtdRpcClient(sock_path, timeout=2.0) as client:
                res = client.call("GetTablets", [])
            srv.close()
            self.assertEqual(res[0]["Properties"]["Name"], "MockTablet")

    def test_otd_watch_emits_normalized_and_disables_debug_on_sigterm(self):
        with tempfile.TemporaryDirectory() as td:
            sock_path = os.path.join(td, "watch.sock")
            srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            srv.bind(sock_path)
            srv.listen(1)
            received_methods = []
            ready_ev = threading.Event()

            def read_frame(conn, buf):
                while b"\r\n\r\n" not in buf:
                    c = conn.recv(4096)
                    if not c:
                        return None, buf
                    buf += c
                hdr, rest = buf.split(b"\r\n\r\n", 1)
                cl = 0
                for ln in hdr.decode("ascii").split("\r\n"):
                    if ln.lower().startswith("content-length:"):
                        cl = int(ln.split(":", 1)[1].strip())
                while len(rest) < cl:
                    rest += conn.recv(cl - len(rest))
                return json.loads(rest[:cl].decode("utf-8")), rest[cl:]

            def send_frame(conn, obj):
                b = json.dumps(obj).encode("utf-8")
                conn.sendall(f"Content-Length: {len(b)}\r\n\r\n".encode("ascii") + b)

            def serve():
                conn, _ = srv.accept()
                conn.settimeout(3.0)
                buf = b""
                with conn:
                    while True:
                        try:
                            msg, buf = read_frame(conn, buf)
                        except Exception:
                            break
                        if msg is None:
                            break
                        m = msg.get("method")
                        received_methods.append((m, msg.get("params")))
                        if m == "GetTablets":
                            send_frame(conn, {
                                "jsonrpc": "2.0", "id": msg["id"],
                                "result": [{"Properties": {"Name": "MockTab", "Specifications": {"Digitizer": {"Width": 100.0, "Height": 50.0, "MaxX": 10000.0, "MaxY": 5000.0}, "Pen": {"MaxPressure": 4095.0, "ButtonCount": 2}}}}],
                            })
                        elif m == "SetTabletDebug":
                            send_frame(conn, {"jsonrpc": "2.0", "id": msg["id"], "result": None})
                            if msg.get("params") == [True]:
                                send_frame(conn, {
                                    "jsonrpc": "2.0", "method": "DeviceReport",
                                    "params": [{"Tablet": "MockTab", "ReportData": {"Position": {"X": 2500.0, "Y": 2500.0}, "Pressure": 2047.5, "PenButtons": [True, False]}}],
                                })
                                ready_ev.set()
                            elif msg.get("params") == [False]:
                                break

            t = threading.Thread(target=serve, daemon=True)
            t.start()
            env = dict(os.environ, OTD_SOCKET_PATH=sock_path)
            proc = subprocess.Popen(
                [sys.executable, str(INPUT_PY_PATH), "otd-watch"],
                env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
            )
            self.assertTrue(ready_ev.wait(timeout=3.0))
            line = proc.stdout.readline()
            proc.send_signal(signal.SIGTERM)
            proc.wait(timeout=3.0)
            proc.stdout.close()
            proc.stderr.close()
            t.join(timeout=2.0)
            srv.close()

            ev = json.loads(line)
            self.assertTrue(ev["active"])
            self.assertAlmostEqual(ev["normX"], 0.25, places=3)
            self.assertAlmostEqual(ev["normY"], 0.5, places=3)
            self.assertAlmostEqual(ev["pressure"], 0.5, places=3)
            self.assertIn(("SetTabletDebug", [False]), received_methods)

    def test_profile_import_adapts_mm_clamps_monitor_and_flags_missing_plugins(self):
        paithosh_prof = {
            "schema": "paithosh-tablet-v1",
            "name": "osu-big",
            "sourceTablet": "BigTablet",
            "outputMode": {"Path": "OpenTabletDriver.Desktop.Output.AbsoluteMode", "Settings": [], "Enable": True},
            "absoluteModeSettings": {
                "Display": {"Width": 2560.0, "Height": 1440.0, "X": 1280.0, "Y": 720.0, "Rotation": 0.0},
                "Tablet": {"Width": 100.0, "Height": 60.0, "X": 90.0, "Y": 40.0, "Rotation": 0.0},
                "EnableClipping": True,
                "EnableAreaLimiting": False,
                "LockAspectRatio": True,
            },
            "lockUsableAreaTablet": True,
            "filters": [{"Path": "FakeVendor.MissingPlugin.SmoothFilter", "Settings": [{"Property": "Rate", "Value": 10}], "Enable": True}],
            "requiredPlugins": [{"folder": "MissingPlugin", "name": "MissingPlugin", "version": "1.0.0"}],
            "bindings": {"TipActivationThreshold": 2.5},
        }
        active_settings = {"Revision": "0.6.7", "Profiles": [{"Tablet": "SmallTablet"}], "LockUsableAreaDisplay": True, "LockUsableAreaTablet": True, "Tools": []}
        small_tab = {"name": "SmallTablet", "widthMm": 80.0, "heightMm": 50.0}
        res = self.mod.tablet_profile_import(json.dumps(paithosh_prof), active_settings, small_tab, monitor_w=1920.0, monitor_h=1080.0)
        self.assertTrue(res["clamped"])
        t_area = res["adaptedSettings"]["Profiles"][0]["AbsoluteModeSettings"]["Tablet"]
        d_area = res["adaptedSettings"]["Profiles"][0]["AbsoluteModeSettings"]["Display"]
        self.assertLessEqual(t_area["Width"], 80.0)
        self.assertLessEqual(t_area["Height"], 50.0)
        self.assertAlmostEqual(t_area["Width"] / t_area["Height"], 100.0 / 60.0, places=2)
        self.assertEqual(d_area["Width"], 1920.0)
        self.assertEqual(d_area["Height"], 1080.0)
        self.assertTrue(any(m["name"] == "MissingPlugin" for m in res["missingPlugins"]))

        # Also accepts native OpenTabletDriver settings.json directly
        native_otd = {
            "Revision": "0.6.7",
            "Profiles": [{
                "Tablet": "OtherTablet",
                "AbsoluteModeSettings": {
                    "Display": {"Width": 1920.0, "Height": 1080.0, "X": 960.0, "Y": 540.0, "Rotation": 0.0},
                    "Tablet": {"Width": 45.0, "Height": 25.3125, "X": 40.0, "Y": 25.0, "Rotation": 0.0},
                    "LockAspectRatio": True,
                },
                "Filters": [],
                "Bindings": {"TipActivationThreshold": 1.5},
            }],
        }
        res2 = self.mod.tablet_profile_import(json.dumps(native_otd), active_settings, small_tab, monitor_w=1920.0, monitor_h=1080.0)
        self.assertFalse(res2["clamped"])
        self.assertEqual(res2["adaptedSettings"]["Profiles"][0]["AbsoluteModeSettings"]["Tablet"]["Width"], 45.0)
        self.assertEqual(res2["adaptedSettings"]["Profiles"][0]["Bindings"]["TipActivationThreshold"], 1.5)


class TestInstallerOptionalOtd(unittest.TestCase):
    def test_audit_exposes_opentabletdriver_optional_opt_in(self):
        audit_sh = REPO_ROOT / "installer" / "lib" / "audit.sh"
        for fam in ("fedora", "arch", "debian"):
            out = subprocess.check_output(
                ["bash", str(audit_sh), "--json"],
                env=dict(os.environ, PAITHOSH_MOCK_OS=fam),
                text=True,
            )
            d = json.loads(out)
            pkgs = {p["id"]: p for p in d["packages"]}
            self.assertIn("opentabletdriver", pkgs, fam)
            otd = pkgs["opentabletdriver"]
            self.assertEqual(otd["group"], "optional")
            self.assertFalse(otd["required"])
            self.assertTrue(otd.get("optInOnly"))

    def test_apply_dry_run_opentabletdriver_succeeds(self):
        apply_sh = REPO_ROOT / "installer" / "lib" / "apply.sh"
        for fam in ("fedora", "arch", "debian"):
            res = subprocess.run(
                ["bash", str(apply_sh), "--packages-only", "--dry-run", "--packages", "opentabletdriver"],
                env=dict(os.environ, PAITHOSH_MOCK_OS=fam),
                capture_output=True, text=True, check=True,
            )
            self.assertEqual(res.returncode, 0)

    def test_install_cli_excludes_opt_in_from_all_missing(self):
        cli_src = (REPO_ROOT / "installer" / "install_cli.sh").read_text(encoding="utf-8")
        self.assertIn("optInOnly", cli_src)
        self.assertIn("include_opt_in=False", cli_src)


if __name__ == "__main__":
    unittest.main()
