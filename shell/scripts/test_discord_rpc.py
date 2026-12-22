#!/usr/bin/env python3
"""End-to-end tests for Discord RPC yielding in `paithosh discord-rpc`."""

from __future__ import annotations

import json
import os
import select
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

OP_FRAME = 1
OP_CLOSE = 2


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


class MockDiscordServer:
    """Minimal Discord IPC Unix socket server that handles HANDSHAKE and SET_ACTIVITY."""

    def __init__(self, path: str) -> None:
        self.path = path
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.bind(path)
        self.sock.listen(8)
        self.sock.settimeout(0.2)
        self._stop = threading.Event()
        self._conns: list[socket.socket] = []
        self.activities: list[dict] = []
        self._lock = threading.Lock()
        self._thread = threading.Thread(target=self._serve, daemon=True)
        self._thread.start()

    def _serve(self) -> None:
        while not self._stop.is_set():
            try:
                conn, _ = self.sock.accept()
            except socket.timeout:
                continue
            except OSError:
                break
            with self._lock:
                self._conns.append(conn)
            threading.Thread(target=self._handle, args=(conn,), daemon=True).start()

    def _handle(self, conn: socket.socket) -> None:
        conn.settimeout(0.5)
        try:
            while not self._stop.is_set():
                try:
                    hdr = conn.recv(8)
                except socket.timeout:
                    continue
                if not hdr or len(hdr) < 8:
                    break
                op, length = struct.unpack("<II", hdr)
                body = b""
                while len(body) < length:
                    chunk = conn.recv(length - len(body))
                    if not chunk:
                        break
                    body += chunk
                if op == OP_CLOSE:
                    break
                try:
                    msg = json.loads(body.decode("utf-8"))
                    if msg.get("cmd") == "SET_ACTIVITY":
                        with self._lock:
                            self.activities.append(msg.get("args", {}).get("activity", {}))
                except (ValueError, UnicodeDecodeError):
                    pass
                reply = json.dumps({"cmd": "DISPATCH", "evt": "READY"}).encode("utf-8")
                conn.sendall(struct.pack("<II", OP_FRAME, len(reply)) + reply)
        except OSError:
            pass
        finally:
            try:
                conn.close()
            except OSError:
                pass

    def close(self) -> None:
        self._stop.set()
        try:
            self.sock.close()
        except OSError:
            pass
        with self._lock:
            for c in self._conns:
                try:
                    c.close()
                except OSError:
                    pass
        if os.path.exists(self.path):
            os.unlink(self.path)


def wait_for_event(proc: subprocess.Popen, predicate, timeout: float = 5.0) -> dict:
    deadline = time.monotonic() + timeout
    assert proc.stdout is not None
    while time.monotonic() < deadline:
        rem = max(0.05, deadline - time.monotonic())
        ready, _, _ = select.select([proc.stdout], [], [], rem)
        if not ready:
            continue
        line = proc.stdout.readline()
        if not line:
            break
        ev = json.loads(line)
        if predicate(ev):
            return ev
    raise AssertionError("Timed out waiting for matching daemon event")


def test_daemon_yield_lifecycle() -> None:
    with tempfile.TemporaryDirectory() as tmp:
        sock_path = os.path.join(tmp, "discord-ipc-0")
        cfg_path = os.path.join(tmp, "discord-rpc.json")
        srv = MockDiscordServer(sock_path)
        env = dict(os.environ, PAITHOSH_DISCORD_IPC_DIR=tmp)
        proc = subprocess.Popen(
            [PAITHOSH_BIN, "__internal", "discord-rpc", "--config-file", cfg_path, "--poll-interval", "0.2"],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            env=env,
        )
        ext: socket.socket | None = None
        try:
            assert proc.stdin is not None
            # 1. Initial config defaults to yieldToOtherRpc=True and connects
            cfg_ev = wait_for_event(proc, lambda e: e.get("type") == "config")
            assert cfg_ev["config"]["yieldToOtherRpc"] is True
            assert cfg_ev["config"]["showVersion"] is True
            assert cfg_ev["config"]["largeImage"] == "paithosh"
            assert isinstance(cfg_ev.get("version"), str) and cfg_ev["version"] != ""
            ver = cfg_ev["version"]
            wait_for_event(proc, lambda e: e.get("connected") is True and e.get("yielding") is False)
            with srv._lock:
                assert srv.activities, "Expected at least one SET_ACTIVITY packet"
                first_act = srv.activities[-1]
            assert first_act.get("assets", {}).get("large_image") == "paithosh"
            assert first_act.get("assets", {}).get("large_text") == f"Paithosh {ver}"

            # 2. External RPC connects -> shell yields automatically
            ext = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            ext.connect(sock_path)
            wait_for_event(
                proc,
                lambda e: e.get("discord_running") is True
                and e.get("connected") is False
                and e.get("yielding") is True,
            )

            # 3. External RPC disconnects -> shell resumes automatically
            ext.close()
            ext = None
            wait_for_event(proc, lambda e: e.get("connected") is True and e.get("yielding") is False)

            # 4. Disable yieldToOtherRpc -> stays connected when external RPC connects
            proc.stdin.write(json.dumps({"cmd": "config", "config": {"yieldToOtherRpc": False}}) + "\n")
            proc.stdin.flush()
            wait_for_event(proc, lambda e: e.get("connected") is True and e.get("yielding") is False)

            ext = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            ext.connect(sock_path)
            time.sleep(0.8)
            assert proc.poll() is None
            with open(cfg_path, "r", encoding="utf-8") as f:
                saved = json.load(f)
            assert saved["yieldToOtherRpc"] is False

            # 5. Re-enable yieldToOtherRpc while external RPC is active -> yields immediately
            proc.stdin.write(json.dumps({"cmd": "config", "config": {"yieldToOtherRpc": True}}) + "\n")
            proc.stdin.flush()
            wait_for_event(
                proc,
                lambda e: e.get("discord_running") is True
                and e.get("connected") is False
                and e.get("yielding") is True,
            )
        finally:
            if ext is not None:
                ext.close()
            proc.terminate()
            proc.wait(timeout=3)
            srv.close()


if __name__ == "__main__":
    test_daemon_yield_lifecycle()
    print("OK: all Discord RPC yield tests passed")
