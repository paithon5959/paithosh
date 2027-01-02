#!/usr/bin/env python3
"""Unit tests for Paithosh Macro evdev/uinput recording & playback engine."""

import importlib.util
import json
import struct
import tempfile
from pathlib import Path

SCRIPT_PATH = Path(__file__).resolve().parent / "paithosh-macro.py"
spec = importlib.util.spec_from_file_location("paithosh_macro", SCRIPT_PATH)
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)


def test_struct_abi():
    assert mod.EVENT_SIZE == 24, f"Expected 24-byte input_event, got {mod.EVENT_SIZE}"
    assert struct.calcsize(mod.UINPUT_USER_DEV_FMT) == 1116, "uinput_user_dev ABI mismatch"


def test_record_hold_and_ignore_autorepeat():
    rec = mod.EventRecorder(stop_key=88)  # F12
    assert not rec.feed(100_000, mod.EV_KEY, 17, 1)  # W press @ 100ms
    assert not rec.feed(150_000, mod.EV_KEY, 17, 2)  # W auto-repeat -> ignored
    assert not rec.feed(200_000, mod.EV_KEY, 17, 2)  # W auto-repeat -> ignored
    assert not rec.feed(350_000, mod.EV_KEY, 17, 0)  # W release (250ms hold)
    assert not rec.feed(400_000, mod.EV_KEY, mod.BTN_LEFT, 1)  # Left click down
    assert not rec.feed(480_000, mod.EV_KEY, mod.BTN_LEFT, 0)  # Left click up (80ms hold)
    assert rec.feed(500_000, mod.EV_KEY, 88, 1)  # F12 stop key -> stops and excluded

    out = rec.finalize(2_500_000)  # Stopped at 2500ms after trailing idle -> should trim to 480ms
    assert out["version"] == 2
    assert out["durationUs"] == 480_000
    assert out["durationMs"] == 480, f"Expected trailing idle trim to 480ms, got {out['durationMs']}"
    assert out["keyCount"] == 1
    assert out["mouseClickCount"] == 1
    assert len(out["events"]) == 4  # W down/up, Left down/up (no repeats, no F12)
    assert len(out["steps"]) == 2
    assert out["steps"][0] == {"kind": "key", "label": "W", "code": 17, "startMs": 100, "holdMs": 250}
    assert out["steps"][1] == {"kind": "mouse", "label": "Left Click", "code": mod.BTN_LEFT, "startMs": 400, "holdMs": 80}


def test_resolve_custom_stop_keys():
    assert mod.resolve_stop_key("F12") == 88
    assert mod.resolve_stop_key("Ins") == 110
    assert mod.resolve_stop_key("End") == 107
    assert mod.resolve_stop_key("66") == 66  # F8 numeric code


def test_record_auto_releases_held_keys_on_stop():
    rec = mod.EventRecorder(stop_key=88)
    rec.feed(50_000, mod.EV_KEY, 42, 1)  # LShift held down
    rec.feed(100_000, mod.EV_KEY, 30, 1)  # A held down
    assert rec.feed(300_000, mod.EV_KEY, 88, 1)  # Stopped while LShift + A still held

    out = rec.finalize(300_000)
    assert len(rec.held_keys) == 0
    releases = [ev for ev in out["events"] if ev[1] == mod.EV_KEY and ev[3] == 0]
    assert len(releases) == 2
    assert all(ev[0] == 300_000 for ev in releases)
    assert out["steps"][0]["holdMs"] == 250
    assert out["steps"][1]["holdMs"] == 200


def test_record_mouse_move_coalescing():
    rec = mod.EventRecorder(stop_key=88)
    # Within 4ms (4000us) window: should coalesce into single REL_X=15, REL_Y=-6
    rec.feed(10_000, mod.EV_REL, mod.REL_X, 5)
    rec.feed(11_000, mod.EV_REL, mod.REL_X, 10)
    rec.feed(12_000, mod.EV_REL, mod.REL_Y, -6)
    # Next window (>= 4ms later): flushes previous and starts new
    rec.feed(20_000, mod.EV_REL, mod.REL_X, 3)

    out = rec.finalize(25_000)
    rel_events = [ev for ev in out["events"] if ev[1] == mod.EV_REL]
    assert rel_events == [
        [10_000, mod.EV_REL, mod.REL_X, 15],
        [10_000, mod.EV_REL, mod.REL_Y, -6],
        [20_000, mod.EV_REL, mod.REL_X, 3],
    ]
    assert out["mouseMoveCount"] == 3


def test_playback_speed_schedule():
    events_v2 = [
        [100_000, mod.EV_KEY, 17, 1],
        [300_000, mod.EV_KEY, 17, 0],
    ]
    fast = mod.compute_playback_schedule(events_v2, 2.0, version=2)
    slow = mod.compute_playback_schedule(events_v2, 0.5, version=2)
    assert fast[0][0] == 50_000_000 and fast[1][0] == 150_000_000
    assert slow[0][0] == 200_000_000 and slow[1][0] == 600_000_000

    # Backwards compatibility with v1 millisecond profiles
    events_v1 = [[100, mod.EV_KEY, 17, 1]]
    v1_sched = mod.compute_playback_schedule(events_v1, 1.0, version=1)
    assert v1_sched[0][0] == 100_000_000


def test_atomic_save_roundtrip():
    with tempfile.TemporaryDirectory() as tmp:
        p = Path(tmp) / "profiles" / "demo.json"
        data = {"version": 1, "durationMs": 420, "events": [[10, 1, 30, 1], [110, 1, 30, 0]]}
        mod.atomic_write_json(p, data)
        assert p.is_file()
        assert json.loads(p.read_text(encoding="utf-8")) == data


if __name__ == "__main__":
    test_struct_abi()
    test_record_hold_and_ignore_autorepeat()
    test_resolve_custom_stop_keys()
    test_record_auto_releases_held_keys_on_stop()
    test_record_mouse_move_coalescing()
    test_playback_speed_schedule()
    test_atomic_save_roundtrip()
    print("OK: all 7 macro engine tests passed")
