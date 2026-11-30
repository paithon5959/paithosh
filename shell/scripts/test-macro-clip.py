#!/usr/bin/env python3
"""Unit tests for paithosh-macro-clip.py."""

import importlib.util
import json
import os
import sys
import tempfile
from pathlib import Path

SCRIPT_PATH = Path(__file__).resolve().parent / "paithosh-macro-clip.py"


def load_module():
    spec = importlib.util.spec_from_file_location("paithosh_macro_clip", SCRIPT_PATH)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"Cannot load {SCRIPT_PATH}")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def test_pick_mime_priority():
    mod = load_module()
    assert mod.pick_mime(["TARGETS", "TIMESTAMP", "text/plain", "text/uri-list"]) == "text/uri-list"
    assert mod.pick_mime(["TARGETS", "image/jpeg", "image/png", "text/plain"]) == "image/png"
    assert mod.pick_mime(["SAVE_TARGETS", "image/webp", "text/plain"]) == "image/webp"
    assert mod.pick_mime(["TARGETS", "text/plain", "text/plain;charset=utf-8"]) == "text/plain;charset=utf-8"
    assert mod.pick_mime(["TARGETS", "MULTIPLE", "TIMESTAMP", "SAVE_TARGETS"]) == ""
    assert mod.pick_mime(["text/html", "application/pdf"]) == "text/html"


def test_detect_mime_from_bytes():
    mod = load_module()
    assert mod.detect_mime_from_bytes(b"\x89PNG\r\n\x1a\nrest") == "image/png"
    assert mod.detect_mime_from_bytes(b"\xff\xd8\xff\xe0jpegdata") == "image/jpeg"
    assert mod.detect_mime_from_bytes(b"RIFF\x00\x00\x00\x00WEBPdata") == "image/webp"
    assert mod.detect_mime_from_bytes(b"GIF89adata") == "image/gif"
    assert mod.detect_mime_from_bytes(b"file:///home/u/a.mp4\nfile:///home/u/b.png\n") == "text/uri-list"
    assert mod.detect_mime_from_bytes("xin chào thế giới".encode("utf-8")) == "text/plain;charset=utf-8"


def test_capture_dedupes_consecutive_only():
    mod = load_module()
    with tempfile.TemporaryDirectory() as tmp:
        session = Path(tmp) / "macro"
        mod.init_session(session)
        assert mod.append_item(session, "text/plain;charset=utf-8", b"hello") == 1
        # Consecutive duplicate ignored
        assert mod.append_item(session, "text/plain;charset=utf-8", b"hello") == 1
        # Different item appended
        assert mod.append_item(session, "image/png", b"\x89PNG\r\n\x1a\n1234") == 2
        # Non-consecutive duplicate allowed
        assert mod.append_item(session, "text/plain;charset=utf-8", b"hello") == 3
        # Empty payload ignored
        assert mod.append_item(session, "text/plain;charset=utf-8", b"") == 3

        manifest = mod.load_manifest(session)
        assert len(manifest["items"]) == 3
        assert [it["mime"] for it in manifest["items"]] == [
            "text/plain;charset=utf-8",
            "image/png",
            "text/plain;charset=utf-8",
        ]


def test_paste_unbinds_before_replay_even_on_failure():
    mod = load_module()
    calls = []

    def fake_run(cmd, input_bytes=None, detach=False):
        calls.append((list(cmd), detach))
        if len(cmd) >= 3 and "send_shortcut" in cmd[2]:
            raise RuntimeError("simulated sendshortcut failure")
        return 0, b""

    with tempfile.TemporaryDirectory() as tmp:
        session = Path(tmp) / "macro"
        mod.init_session(session)
        mod.append_item(session, "text/plain;charset=utf-8", b"one")
        mod.append_item(session, "image/png", b"\x89PNG\r\n\x1a\nimg")

        try:
            mod.paste_session(session, runner=fake_run, sleeper=lambda _: None)
            assert False, "Expected RuntimeError to propagate"
        except RuntimeError as exc:
            assert "simulated sendshortcut failure" in str(exc)

        # Very first command MUST be unbind CTRL + V via hyprctl eval
        assert len(calls) >= 1
        assert calls[0][0] == ["hyprctl", "eval", 'hl.unbind("CTRL + V")']
        # Session directory must be cleaned up in finally
        assert not session.exists()


def test_paste_replays_all_items_in_order():
    mod = load_module()
    calls = []

    def fake_run(cmd, input_bytes=None, detach=False):
        calls.append((list(cmd), input_bytes, detach))
        return 0, b""

    with tempfile.TemporaryDirectory() as tmp:
        session = Path(tmp) / "macro"
        mod.init_session(session)
        mod.append_item(session, "text/plain;charset=utf-8", b"first")
        mod.append_item(session, "image/png", b"\x89PNG\r\n\x1a\nimg")

        pasted = mod.paste_session(session, runner=fake_run, sleeper=lambda _: None)
        assert pasted == 2
        assert calls[0][0] == ["hyprctl", "eval", 'hl.unbind("CTRL + V")']
        assert calls[1] == (["wl-copy", "--type", "text/plain;charset=utf-8"], b"first", True)
        assert calls[2][0] == ["hyprctl", "eval", 'hl.dispatch(hl.dsp.send_shortcut({ mods = "CTRL", key = "V" }))']
        assert calls[3] == (["wl-copy", "--type", "image/png"], b"\x89PNG\r\n\x1a\nimg", True)
        assert calls[4][0] == ["hyprctl", "eval", 'hl.dispatch(hl.dsp.send_shortcut({ mods = "CTRL", key = "V" }))']
        assert not session.exists()


def test_arm_ids_empty_returns_zero():
    mod = load_module()
    with tempfile.TemporaryDirectory() as tmp:
        session = Path(tmp) / "macro"
        assert mod.arm_from_cliphist_ids(session, [], runner=lambda *a, **k: (0, b"")) == 0
        assert mod.load_manifest(session)["items"] == []


def test_arm_ids_decodes_and_detects_mimes():
    mod = load_module()
    payloads = {
        "101": b"\x89PNG\r\n\x1a\npngbytes",
        "102": b"file:///tmp/video.mp4\n",
        "103": b"plain text",
    }

    def fake_run(cmd, input_bytes=None, detach=False):
        assert cmd[:2] == ["cliphist", "decode"]
        return 0, payloads[cmd[2]]

    with tempfile.TemporaryDirectory() as tmp:
        session = Path(tmp) / "macro"
        count = mod.arm_from_cliphist_ids(session, ["101", "102", "103"], runner=fake_run)
        assert count == 3
        manifest = mod.load_manifest(session)
        assert [it["mime"] for it in manifest["items"]] == [
            "image/png",
            "text/uri-list",
            "text/plain;charset=utf-8",
        ]


def test_init_skips_preexisting_clipboard_once():
    mod = load_module()
    with tempfile.TemporaryDirectory() as tmp:
        session = Path(tmp) / "macro"
        mod.init_session(session, skip_once_payload=b"stale-before-toggle")
        # First watch callback delivers pre-existing clipboard -> skipped
        assert mod.append_item(session, "text/plain;charset=utf-8", b"stale-before-toggle") == 0
        # If user intentionally copies the exact same text again -> captured!
        assert mod.append_item(session, "text/plain;charset=utf-8", b"stale-before-toggle") == 1


def main():
    tests = [
        test_pick_mime_priority,
        test_detect_mime_from_bytes,
        test_capture_dedupes_consecutive_only,
        test_paste_unbinds_before_replay_even_on_failure,
        test_paste_replays_all_items_in_order,
        test_arm_ids_empty_returns_zero,
        test_arm_ids_decodes_and_detects_mimes,
        test_init_skips_preexisting_clipboard_once,
    ]
    for fn in tests:
        fn()
        print(f"PASS: {fn.__name__}")
    print(f"All {len(tests)} tests passed.")


if __name__ == "__main__":
    main()
