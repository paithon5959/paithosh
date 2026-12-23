#!/usr/bin/env python3
"""Smooth sidechain auto-ducker for Paithosh screen recording.

Monitors a microphone source via parec and smoothly adjusts ONLY the volume of
the recording null-sink's desktop-audio loopback stream (matched by Owner Module).
Live speaker/headphone output is never touched.
"""

from __future__ import annotations

import math
import re
import signal
import statistics
import struct
import subprocess
import sys
import time

RATE = 16000
FRAME_MS = 30
FRAME_SAMPLES = RATE * FRAME_MS // 1000  # 480 samples
FRAME_BYTES = FRAME_SAMPLES * 2  # s16le mono

HOLD_S = 0.45
TAU_DOWN_S = 0.080  # ~240 ms smooth fade down
TAU_UP_S = 0.350    # ~1.0 s smooth fade back up

DEFAULT_DUCK_DB = -12.0 # natural broadcast duck (-12 dB = 63% in pactl cubic scale)
OPEN_MARGIN_DB = 10.0   # speak trigger above adaptive noise floor
CLOSE_MARGIN_DB = 6.0   # release hysteresis above adaptive noise floor
MIN_OPEN_DB = -42.0     # never trigger on ultra-quiet electrical floor
MIN_FLOOR_DB = -60.0    # ignore parec startup silence/zeros when calibrating
SETTLE_FRAMES = 18      # discard ~0.54s of ALSA wake-up pop after first frame arrives
WARMUP_FRAMES = 15      # collect ~0.45s of settled frames to seed median noise floor
FLOOR_DROP_TAU_S = 0.25 # adapt down quickly when room gets quieter
FLOOR_RISE_TAU_S = 4.0  # adapt up slowly while idle so speech is never chased

_running = True


def _handle_stop(_signum: int, _frame: object) -> None:
    global _running
    _running = False


def find_sink_input_id(owner_module_id: str, timeout_s: float = 3.0) -> str | None:
    deadline = time.monotonic() + timeout_s
    target_line = f"Owner Module: {owner_module_id}"
    while _running and time.monotonic() < deadline:
        try:
            out = subprocess.check_output(
                ["pactl", "list", "sink-inputs"],
                stderr=subprocess.DEVNULL,
                text=True,
                timeout=1.0,
            )
        except (subprocess.SubprocessError, OSError):
            out = ""
        current_id: str | None = None
        for line in out.splitlines():
            m = re.match(r"^Sink Input #(\d+)", line)
            if m:
                current_id = m.group(1)
            elif current_id and line.strip() == target_line:
                return current_id
        time.sleep(0.05)
    return None


def set_stream_volume(sink_input_id: str, pct: int) -> None:
    subprocess.run(
        ["pactl", "set-sink-input-volume", sink_input_id, f"{pct}%"],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        timeout=0.5,
    )


def frame_rms_db(buf: bytes) -> float:
    count = len(buf) // 2
    if count == 0:
        return -100.0
    samples = struct.unpack(f"<{count}h", buf)
    sq_sum = 0.0
    for s in samples:
        sq_sum += s * s
    rms = math.sqrt(sq_sum / count) / 32768.0
    if rms <= 1e-6:
        return -100.0
    return 20.0 * math.log10(rms)


def step_envelope(
    cur_db: float,
    target_db: float,
    dt: float,
    tau_down: float = TAU_DOWN_S,
    tau_up: float = TAU_UP_S,
) -> float:
    tau = tau_down if target_db < cur_db else tau_up
    alpha = 1.0 - math.exp(-max(dt, 0.0) / max(tau, 1e-4))
    return cur_db + (target_db - cur_db) * alpha


def update_noise_floor(
    floor_db: float | None, rms_db: float, dt: float, ducked: bool
) -> float | None:
    if rms_db < -65.0:
        return floor_db
    clamped = max(MIN_FLOOR_DB, rms_db)
    if floor_db is None:
        return clamped
    if clamped < floor_db:
        alpha = 1.0 - math.exp(-max(dt, 0.0) / FLOOR_DROP_TAU_S)
        return max(MIN_FLOOR_DB, floor_db + (clamped - floor_db) * alpha)
    if not ducked:
        alpha = 1.0 - math.exp(-max(dt, 0.0) / FLOOR_RISE_TAU_S)
        return floor_db + (clamped - floor_db) * alpha
    return floor_db


def db_to_pactl_pct(db: float) -> int:
    # PipeWire/PulseAudio sink-input percentage is cubic: dB = 60 * log10(pct / 100).
    return max(1, min(100, round(100.0 * (10.0 ** (db / 60.0)))))


def main() -> int:
    if len(sys.argv) < 3:
        print(
            "Usage: paithosh-rec-duck.py <loopback_module_id> <mic_source> [duck_db] [open_margin_db]",
            file=sys.stderr,
        )
        return 2

    signal.signal(signal.SIGTERM, _handle_stop)
    signal.signal(signal.SIGINT, _handle_stop)

    loopback_mod = sys.argv[1]
    mic_source = sys.argv[2]
    duck_db = max(-36.0, min(0.0, float(sys.argv[3]) if len(sys.argv) >= 4 else DEFAULT_DUCK_DB))
    duck_pct = db_to_pactl_pct(duck_db)
    open_margin_db = float(sys.argv[4]) if len(sys.argv) >= 5 else OPEN_MARGIN_DB
    close_margin_db = max(2.0, open_margin_db - (OPEN_MARGIN_DB - CLOSE_MARGIN_DB))

    sink_input_id = find_sink_input_id(loopback_mod)
    if not sink_input_id:
        return 1

    # Always reset to 100% on start (WirePlumber may restore a previously ducked volume).
    set_stream_volume(sink_input_id, 100)

    cur_db = 0.0
    last_pct = 100
    last_hold_time = -1e9
    ducked = False
    noise_floor_db: float | None = None
    frame_idx = 0
    warmup_samples: list[float] = []
    last_tick = time.monotonic()

    proc = subprocess.Popen(
        [
            "parec",
            "--raw",
            "--format=s16le",
            f"--rate={RATE}",
            "--channels=1",
            f"--latency-msec={FRAME_MS}",
            "-d",
            mic_source,
        ],
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
    )

    try:
        assert proc.stdout is not None
        while _running:
            buf = proc.stdout.read(FRAME_BYTES)
            if not buf or len(buf) < FRAME_BYTES:
                break

            now = time.monotonic()
            dt = min(now - last_tick, 0.25)
            last_tick = now

            rms_db = frame_rms_db(buf)
            frame_idx += 1

            # Ignore ALSA wake-up pop/decay after parec actually delivers its first frame.
            if frame_idx <= SETTLE_FRAMES:
                continue

            if noise_floor_db is None:
                if rms_db >= -65.0:
                    warmup_samples.append(max(MIN_FLOOR_DB, rms_db))
                if len(warmup_samples) >= WARMUP_FRAMES:
                    noise_floor_db = statistics.median(warmup_samples)
                    warmup_samples.clear()
                continue

            noise_floor_db = update_noise_floor(noise_floor_db, rms_db, dt, ducked)
            open_db = max(MIN_OPEN_DB, noise_floor_db + open_margin_db)
            close_db = max(MIN_OPEN_DB - 4.0, noise_floor_db + close_margin_db)

            if rms_db >= open_db:
                ducked = True
                last_hold_time = now
            elif ducked:
                if rms_db >= close_db:
                    last_hold_time = now
                elif (now - last_hold_time) >= HOLD_S:
                    ducked = False

            target_db = duck_db if ducked else 0.0
            cur_db = step_envelope(cur_db, target_db, dt)

            pct = max(duck_pct, min(100, db_to_pactl_pct(cur_db)))
            if pct != last_pct:
                set_stream_volume(sink_input_id, pct)
                last_pct = pct
    finally:
        try:
            set_stream_volume(sink_input_id, 100)
        except (subprocess.SubprocessError, OSError):
            pass
        proc.terminate()
        try:
            proc.wait(timeout=1.0)
        except subprocess.TimeoutExpired:
            proc.kill()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
