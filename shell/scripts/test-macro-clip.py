#!/usr/bin/env python3
"""CLI integration tests for `paithosh macro-clip`."""

import json
import os
import shutil
import stat
import subprocess
import sys
import tempfile
from pathlib import Path


def _find_paithosh_bin() -> str:
    env_bin = os.environ.get("PAITHOSH_BIN", "").strip()
    if env_bin and os.access(env_bin, os.X_OK):
        return env_bin
    repo_root = Path(__file__).resolve().parents[2]
    for cand in (
        repo_root / "backend" / "target" / "release" / "paithosh",
        Path.home() / ".local" / "bin" / "paithosh",
        Path("/usr/local/bin/paithosh"),
    ):
        if cand.is_file() and os.access(cand, os.X_OK):
            return str(cand)
    found = shutil.which("paithosh")
    assert found, "paithosh binary not found"
    return found


PAITHOSH_BIN = _find_paithosh_bin()


def _make_mock_bin(bin_dir: Path, log_path: Path) -> None:
    bin_dir.mkdir(parents=True, exist_ok=True)

    def write_exe(name: str, body: str) -> None:
        p = bin_dir / name
        p.write_text("#!/usr/bin/env python3\n" + body, encoding="utf-8")
        p.chmod(p.stat().st_mode | stat.S_IEXEC)

    write_exe("wl-paste", f"""
import os, sys
args = sys.argv[1:]
if "--list-types" in args:
    print(os.environ.get("MOCK_MIME_LIST", "TARGETS\\ntext/plain;charset=utf-8"))
else:
    payload = os.environ.get("MOCK_CLIP_DATA", "hello").encode("latin1")
    sys.stdout.buffer.write(payload)
""")

    write_exe("wl-copy", f"""
import json, sys
data = sys.stdin.buffer.read()
with open({str(log_path)!r}, "a", encoding="utf-8") as f:
    f.write(json.dumps(["wl-copy", sys.argv[1:], data.decode("latin1")]) + "\\n")
""")

    write_exe("hyprctl", f"""
import json, os, sys
with open({str(log_path)!r}, "a", encoding="utf-8") as f:
    f.write(json.dumps(["hyprctl", sys.argv[1:]]) + "\\n")
if os.environ.get("MOCK_HYPR_FAIL_SEND") == "1" and "sendshortcut" in sys.argv:
    sys.exit(1)
""")

    write_exe("cliphist", """
import sys
if len(sys.argv) >= 3 and sys.argv[1] == "decode":
    idx = sys.argv[2]
    if idx == "1":
        sys.stdout.buffer.write(b"\\x89PNG\\r\\n\\x1a\\nfake-png")
    elif idx == "2":
        sys.stdout.buffer.write(b"file:///tmp/a.mp4\\n")
    elif idx == "3":
        sys.stdout.buffer.write("xin ch\\u00e0o".encode("utf-8"))
""")


def _run(args: list[str], env: dict[str, str]) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [PAITHOSH_BIN, "__internal", "macro-clip", *args],
        env=env, capture_output=True, text=True, check=False,
    )


def test_init_capture_dedupe_and_paste() -> None:
    with tempfile.TemporaryDirectory() as tmp:
        td = Path(tmp)
        session = td / "macro"
        log_path = td / "calls.jsonl"
        mock_bin = td / "bin"
        _make_mock_bin(mock_bin, log_path)
        env = dict(os.environ, PATH=f"{mock_bin}:{os.environ.get('PATH', '')}")

        # Init with pre-existing clipboard should skip first identical capture once
        env_init = dict(env, MOCK_CLIP_DATA="preexisting", MOCK_MIME_LIST="text/plain;charset=utf-8")
        assert _run(["init", str(session)], env_init).returncode == 0
        r0 = _run(["capture", str(session)], env_init)
        assert r0.returncode == 0 and r0.stdout.strip() == "COUNT|0", r0.stdout

        # Capture distinct items + consecutive duplicate ignored
        env1 = dict(env, MOCK_CLIP_DATA="alpha", MOCK_MIME_LIST="TARGETS\ntext/plain;charset=utf-8")
        assert _run(["capture", str(session)], env1).stdout.strip() == "COUNT|1"
        assert _run(["capture", str(session)], env1).stdout.strip() == "COUNT|1"

        env2 = dict(env, MOCK_CLIP_DATA="\x89PNG\r\n\x1a\n1234", MOCK_MIME_LIST="image/jpeg\nimage/png\ntext/plain")
        assert _run(["capture", str(session)], env2).stdout.strip() == "COUNT|2"

        # Non-consecutive duplicate allowed
        assert _run(["capture", str(session)], env1).stdout.strip() == "COUNT|3"

        manifest = json.loads((session / "manifest.json").read_text(encoding="utf-8"))
        assert [it["mime"] for it in manifest["items"]] == [
            "text/plain;charset=utf-8",
            "image/png",
            "text/plain;charset=utf-8",
        ]

        # Paste replays all 3 items in order after unbinding CTRL, V
        rp = _run(["paste", str(session)], env)
        assert rp.returncode == 0 and rp.stdout.strip() == "PASTED|3", (rp.stdout, rp.stderr)
        calls = [json.loads(ln) for ln in log_path.read_text(encoding="utf-8").splitlines()]
        assert calls[0] == ["hyprctl", ["eval", 'hl.unbind("CTRL + V")']]
        copies = [c for c in calls if c[0] == "wl-copy"]
        assert [c[2] for c in copies] == ["alpha", "\x89PNG\r\n\x1a\n1234", "alpha"]
        assert not session.exists()


def test_arm_ids_and_unbind_on_failure() -> None:
    with tempfile.TemporaryDirectory() as tmp:
        td = Path(tmp)
        session = td / "macro"
        log_path = td / "calls.jsonl"
        mock_bin = td / "bin"
        _make_mock_bin(mock_bin, log_path)
        env = dict(os.environ, PATH=f"{mock_bin}:{os.environ.get('PATH', '')}")

        r_empty = _run(["arm-ids", str(session)], env)
        assert r_empty.returncode == 0 and r_empty.stdout.strip() == "COUNT|0"

        r_arm = _run(["arm-ids", str(session), "1", "2", "3"], env)
        assert r_arm.returncode == 0 and r_arm.stdout.strip() == "COUNT|3"
        manifest = json.loads((session / "manifest.json").read_text(encoding="utf-8"))
        assert [it["mime"] for it in manifest["items"]] == [
            "image/png",
            "text/uri-list",
            "text/plain;charset=utf-8",
        ]

        # Even if sendshortcut fails, unbind must run first and session cleaned
        env_fail = dict(env, MOCK_HYPR_FAIL_SEND="1")
        _run(["paste", str(session)], env_fail)
        calls = [json.loads(ln) for ln in log_path.read_text(encoding="utf-8").splitlines()]
        assert calls[0] == ["hyprctl", ["eval", 'hl.unbind("CTRL + V")']]


def test_watch_cancels_stalled_capture_and_exits_cleanly() -> None:
    import signal
    import time

    with tempfile.TemporaryDirectory() as tmp:
        td = Path(tmp)
        session = td / "macro"
        mock_bin = td / "bin"
        mock_bin.mkdir(parents=True, exist_ok=True)
        stalled_pid_file = td / "stalled.pid"
        state_file = td / "state.txt"
        state_file.write_text("stall", encoding="utf-8")

        wl_paste = mock_bin / "wl-paste"
        wl_paste.write_text(f"""#!/usr/bin/env python3
import os, sys, time
from pathlib import Path

args = sys.argv[1:]
state_file = Path({str(state_file)!r})
stalled_pid_file = Path({str(stalled_pid_file)!r})

if "--watch" in args:
    print("TICK", flush=True)
    # Wait until stalled capture has started
    for _ in range(50):
        if stalled_pid_file.exists():
            break
        time.sleep(0.05)
    state_file.write_text("ok", encoding="utf-8")
    print("TICK", flush=True)
    # Stay alive until parent kills us
    time.sleep(30)
elif "--list-types" in args:
    if state_file.read_text(encoding="utf-8").strip() == "stall":
        print("image/png")
    else:
        print("text/plain;charset=utf-8")
else:
    if state_file.read_text(encoding="utf-8").strip() == "stall":
        stalled_pid_file.write_text(str(os.getpid()), encoding="utf-8")
        time.sleep(30)
    else:
        sys.stdout.buffer.write(b"recovered")
""", encoding="utf-8")
        wl_paste.chmod(wl_paste.stat().st_mode | stat.S_IEXEC)

        env = dict(os.environ, PATH=f"{mock_bin}:{os.environ.get('PATH', '')}")
        proc = subprocess.Popen(
            [PAITHOSH_BIN, "__internal", "macro-clip", "watch", str(session)],
            env=env,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        try:
            assert proc.stdout is not None
            line = proc.stdout.readline().strip()
            assert line == "COUNT|1", f"expected COUNT|1, got {line!r}"

            # Verify stalled first wl-paste child was killed
            stalled_pid = int(stalled_pid_file.read_text(encoding="utf-8").strip())
            time.sleep(0.1)
            alive = True
            try:
                os.kill(stalled_pid, 0)
            except ProcessLookupError:
                alive = False
            assert not alive, f"stalled wl-paste PID {stalled_pid} should have been killed"

            manifest = json.loads((session / "manifest.json").read_text(encoding="utf-8"))
            assert len(manifest["items"]) == 1
            assert manifest["items"][0]["mime"] == "text/plain;charset=utf-8"
        finally:
            proc.send_signal(signal.SIGTERM)
            proc.wait(timeout=5)


def main() -> int:
    for fn in (
        test_init_capture_dedupe_and_paste,
        test_arm_ids_and_unbind_on_failure,
        test_watch_cancels_stalled_capture_and_exits_cleanly,
    ):
        fn()
        print(f"PASS: {fn.__name__}")
    print("All macro-clip Rust CLI tests passed.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
