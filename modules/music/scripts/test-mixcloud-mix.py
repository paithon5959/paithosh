#!/usr/bin/env python3
"""Self-check suite for paithosh-mixcloud DSP filters and Progressive Audio Mix engine."""

from __future__ import annotations

import array
import importlib.util
import json
import math
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import wave


SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
DAEMON_PATH = os.path.join(SCRIPT_DIR, "paithosh-mixcloud.py")

spec = importlib.util.spec_from_file_location("paithosh_mixcloud", DAEMON_PATH)
assert spec is not None and spec.loader is not None
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)


def synth_beat_pcm(
    bpm: float,
    duration_s: float = 12.0,
    amp: float = 0.65,
    lead_silence_s: float = 0.0,
    phase_offset_s: float = 0.0,
    sample_rate: int = 11025,
) -> bytes:
    """Synthesize a crisp kick + sub-bass pulse train at `bpm` in mono s16le PCM."""
    n = int(round(duration_s * sample_rate))
    period = 60.0 / bpm
    buf = array.array("h", [0] * n)
    for i in range(n):
        t = i / float(sample_rate)
        if t < lead_silence_s:
            continue
        pos = (t - lead_silence_s + phase_offset_s) % period
        # Kick transient (exponential pitch drop 130->50 Hz over 90ms) + sustain tone
        env = math.exp(-pos * 22.0)
        freq = 50.0 + 80.0 * math.exp(-pos * 35.0)
        kick = math.sin(2.0 * math.pi * freq * pos) * env
        bed = 0.12 * math.sin(2.0 * math.pi * 110.0 * t)
        val = amp * (0.88 * kick + bed)
        ival = max(-32767, min(32767, int(round(val * 32767.0))))
        buf[i] = ival
    return buf.tobytes()


def test_pcm_analysis_and_mix_plan() -> None:
    pcm_a = synth_beat_pcm(bpm=120.0, duration_s=12.0, amp=0.60, lead_silence_s=0.0)
    pcm_b = synth_beat_pcm(bpm=124.0, duration_s=12.0, amp=0.30, lead_silence_s=2.0)

    an_a = mod.analyze_pcm_s16le(pcm_a, sample_rate=11025, silence_thresh_db=-38.0)
    an_b = mod.analyze_pcm_s16le(pcm_b, sample_rate=11025, silence_thresh_db=-38.0)

    assert an_a["valid"] and an_b["valid"], "PCM analysis failed on synthetic tracks"
    assert abs(an_a["bpm"] - 120.0) <= 1.5, f"Expected ~120 BPM, got {an_a['bpm']}"
    assert abs(an_b["bpm"] - 124.0) <= 1.5, f"Expected ~124 BPM, got {an_b['bpm']}"
    assert an_a["confidence"] >= 0.45, f"Low BPM confidence A: {an_a['confidence']}"
    assert an_b["confidence"] >= 0.45, f"Low BPM confidence B: {an_b['confidence']}"
    assert abs(an_b["active_start_s"] - 2.0) <= 0.20, f"Expected ~2.0s intro offset, got {an_b['active_start_s']}"

    # 0.60 vs 0.30 amplitude is +6.02 dB difference
    rms_delta = an_a["rms_dbfs"] - an_b["rms_dbfs"]
    assert 5.0 <= rms_delta <= 7.0, f"Expected ~+6dB RMS delta, got {rms_delta:.2f}"

    cfg = {
        "match_volume": True,
        "match_tempo": True,
        "match_offset": True,
        "max_gain_trim_db": 6.0,
        "max_tempo_shift_pct": 6.0,
    }
    plan = mod.compute_mix_plan(an_a, an_b, cfg)
    assert plan["tempo_matched"] is True, f"Expected tempo match: {plan}"
    expected_ratio = 120.0 / 124.0
    assert abs(plan["speed_b"] - expected_ratio) <= 0.025, f"Bad speed ratio: {plan['speed_b']}"
    assert 5.0 <= plan["gain_trim_db"] <= 6.0, f"Expected gain trim capped near +6dB, got {plan['gain_trim_db']}"
    assert abs(plan["intro_offset_b"] - 2.0) <= 0.20

    # Verify tight tempo cap rejects wide BPM gaps safely
    plan_tight = mod.compute_mix_plan(an_a, an_b, {**cfg, "max_tempo_shift_pct": 1.0})
    assert plan_tight["tempo_matched"] is False and plan_tight["speed_b"] == 1.0

    # Verify beat phase + buffer/manual offset alignment math
    t_b = mod.align_deck_b_target(
        pos_a=10.10,
        beat_anchor_a=0.0,
        beat_period_a=0.5,
        intro_offset_b=2.0,
        beat_anchor_b=0.25,
        beat_period_b=0.5,
        speed_b=1.0,
        seek_comp_s=0.10,
        manual_offset_ms=0.0,
    )
    # pos_a_future = 10.20 -> phase 0.20 -> phase_frac 0.40 -> desired_mod 0.20 on B
    # At base_b = 2.0, (2.0 - 0.25) % 0.5 = 0.25 -> delta = (0.20 - 0.25) % 0.5 = 0.45 -> target = 2.45
    assert abs(t_b - 2.45) < 1e-4, f"Expected 2.45s aligned target, got {t_b}"
    t_b_man = mod.align_deck_b_target(
        pos_a=10.10,
        beat_anchor_a=0.0,
        beat_period_a=0.5,
        intro_offset_b=2.0,
        beat_anchor_b=0.25,
        beat_period_b=0.5,
        speed_b=1.0,
        seek_comp_s=0.10,
        manual_offset_ms=50.0,
    )
    assert abs(t_b_man - 2.50) < 1e-4, f"Expected +50ms offset -> 2.50s, got {t_b_man}"

    # Verify graceful degradation on beatless/empty audio
    an_empty = mod.analyze_pcm_s16le(b"", 11025)
    assert an_empty["valid"] is False
    plan_fb = mod.compute_mix_plan(an_empty, an_b, cfg)
    assert plan_fb["valid"] is False and plan_fb["speed_b"] == 1.0 and plan_fb["gain_trim_db"] == 0.0


def test_crossfade_curves() -> None:
    for curve in ("progressive", "equal_power", "smooth_s", "linear"):
        ga0, gb0 = mod.crossfade_gains(0.0, curve)
        ga1, gb1 = mod.crossfade_gains(1.0, curve)
        assert abs(ga0 - 1.0) < 1e-6 and abs(gb0 - 0.0) < 1e-6, f"Bad start on {curve}: {(ga0, gb0)}"
        assert abs(ga1 - 0.0) < 1e-6 and abs(gb1 - 1.0) < 1e-6, f"Bad end on {curve}: {(ga1, gb1)}"

        prev_a, prev_b = ga0, gb0
        for step in range(1, 21):
            u = step / 20.0
            ga, gb = mod.crossfade_gains(u, curve)
            assert 0.0 <= ga <= 1.0 and 0.0 <= gb <= 1.0
            assert ga <= prev_a + 1e-9 and gb >= prev_b - 1e-9, f"Non-monotonic on {curve} at u={u}"
            if curve == "equal_power":
                assert abs(ga * ga + gb * gb - 1.0) < 1e-6
            prev_a, prev_b = ga, gb

    # Progressive curve intentionally brings Track B up early while Track A holds early
    ga_mid, gb_mid = mod.crossfade_gains(0.35, "progressive")
    assert abs(ga_mid - 1.0) < 1e-6 and gb_mid > 0.55, f"Unexpected progressive mid: {(ga_mid, gb_mid)}"


def test_lavfi_presets_in_mpv() -> None:
    mpv_bin = shutil.which("mpv")
    assert mpv_bin, "mpv binary required for DSP verification"

    presets = {
        "standard": {"enabled": True, "bass_db": 0, "mid_db": 0, "high_db": 0, "limiter": True},
        "warm": {"enabled": True, "bass_db": 4.5, "mid_db": 0.5, "high_db": -1.0, "bass_freq": 85, "stereo_width": 1.05, "limiter": True},
        "bass": {"enabled": True, "bass_db": 7.0, "mid_db": -1.0, "high_db": 1.5, "bass_freq": 75, "bass_q": 0.8, "auto_headroom": True, "limiter": True},
        "vocal": {"enabled": True, "bass_db": -1.0, "mid_db": 3.5, "high_db": 2.0, "mid_freq": 1600, "mid_q": 1.2, "normalize": True, "limiter": True},
        "club": {"enabled": True, "bass_db": 4.0, "mid_db": -1.5, "high_db": 4.5, "stereo_width": 1.15, "limiter": True},
        "custom_full": {
            "enabled": True, "bass_db": 6.0, "mid_db": -2.0, "high_db": 3.5,
            "bass_freq": 80, "bass_q": 0.85, "mid_freq": 1200, "mid_q": 1.4,
            "high_freq": 11000, "high_q": 0.75, "preamp_db": -1.0, "auto_headroom": True,
            "normalize": True, "norm_peak": 0.90, "norm_frame_ms": 180,
            "stereo_width": 1.20, "crossfeed": True, "crossfeed_strength": 0.30,
            "limiter": True, "limiter_ceiling_db": -0.5,
        },
        "bypass": {"enabled": False, "bass_db": 8.0},
    }

    assert mod.build_lavfi_chain(presets["bypass"]) == ""

    for name, cfg in presets.items():
        chain = mod.build_lavfi_chain(cfg)
        if not cfg.get("enabled", True):
            continue
        cmd = [mpv_bin, "--no-video", "--ao=null", "--end=0.08", "--audio-pitch-correction=yes"]
        if chain:
            cmd.append(f"--af={chain}")
        cmd.append("av://lavfi:sine=frequency=440:duration=0.15")
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=6.0)
        assert proc.returncode == 0, f"mpv failed on DSP preset '{name}' ({chain}): {proc.stderr}"


def test_worker_thread_spawn_survives_thread_exit() -> None:
    """Regression test: mpv spawned from a worker thread must NOT die when the thread exits."""
    import threading
    import time

    daemon = mod.MixcloudDaemon()
    ok_box = [False]

    def _spawn_from_worker() -> None:
        ok_box[0] = daemon._spawn_deck(daemon._primary, initial_mix_gain=1.0)

    t = threading.Thread(target=_spawn_from_worker)
    t.start()
    t.join(timeout=6.0)
    time.sleep(0.35)
    try:
        assert ok_box[0] is True, "Failed to spawn mpv deck"
        assert daemon._primary.is_alive(), (
            f"mpv died immediately after worker thread exited (poll={daemon._primary.proc.poll() if daemon._primary.proc else None})"
        )
    finally:
        daemon.shutdown()


def synth_musical_pcm(
    bpm: float = 120.0,
    root_hz: float = 220.0,
    is_minor: bool = True,
    duration_s: float = 12.0,
    amp: float = 0.60,
    bar_accent_offset_beats: int = 0,
    soft_melodic: bool = False,
    reverb_tail_s: float = 0.0,
    sample_rate: int = 11025,
) -> bytes:
    """Synthesize musical chord + beat PCM (or soft melodic / bar-accented / reverb tail)."""
    n = int(round(duration_s * sample_rate))
    period = 60.0 / bpm
    third = root_hz * (2.0 ** (3.0 / 12.0) if is_minor else 2.0 ** (4.0 / 12.0))
    fifth = root_hz * (2.0 ** (7.0 / 12.0))
    body_end = max(1.0, duration_s - reverb_tail_s)
    buf = array.array("h", [0] * n)
    for i in range(n):
        t = i / float(sample_rate)
        if t >= body_end:
            # Quiet decaying reverb tail (~ -14 dB below main body)
            tail_env = 0.07 * math.exp(-(t - body_end) * 0.4)
            chord = 0.35 * (
                math.sin(2.0 * math.pi * root_hz * t)
                + math.sin(2.0 * math.pi * third * t)
                + math.sin(2.0 * math.pi * fifth * t)
            )
            val = amp * tail_env * chord
        else:
            beat_idx = int(t / period)
            pos = t % period
            is_downbeat = ((beat_idx - bar_accent_offset_beats) % 4) == 0
            if soft_melodic:
                # Snare/woodblock mid-high transient (no sub-bass kick) + pad chord
                env = math.exp(-pos * 28.0)
                transient = (
                    math.sin(2.0 * math.pi * 920.0 * pos) * 0.55
                    + math.sin(2.0 * math.pi * 2450.0 * pos) * 0.45
                ) * env
                chord = 0.28 * (
                    math.sin(2.0 * math.pi * root_hz * t)
                    + math.sin(2.0 * math.pi * third * t)
                    + math.sin(2.0 * math.pi * fifth * t)
                )
                val = amp * (0.55 * transient + 0.45 * chord)
            else:
                beat_boost = 1.65 if is_downbeat else 0.72
                env = math.exp(-pos * 22.0)
                freq = 50.0 + 80.0 * math.exp(-pos * 35.0)
                kick = math.sin(2.0 * math.pi * freq * pos) * env * beat_boost
                chord = 0.25 * (
                    math.sin(2.0 * math.pi * root_hz * t)
                    + math.sin(2.0 * math.pi * third * t)
                    + math.sin(2.0 * math.pi * fifth * t)
                )
                val = amp * (0.62 * kick + 0.38 * chord)
        ival = max(-32767, min(32767, int(round(val * 32767.0))))
        buf[i] = ival
    return buf.tobytes()


def _wav_rms_dbfs(wav_path: str, t0_s: float, t1_s: float) -> float:
    with wave.open(wav_path, "rb") as w:
        sr = w.getframerate()
        nch = w.getnchannels()
        raw = w.readframes(w.getnframes())
    arr = array.array("h")
    arr.frombytes(raw)
    i0 = max(0, int(round(t0_s * sr * nch)))
    i1 = min(len(arr), int(round(t1_s * sr * nch)))
    sl = arr[i0:i1]
    if not sl:
        return -140.0
    rms = math.sqrt(sum(x * x for x in sl) / float(len(sl))) / 32768.0
    return 20.0 * math.log10(max(1e-7, rms))


def test_mpv_cubic_volume_and_equal_power() -> None:
    mpv_bin = shutil.which("mpv")
    assert mpv_bin, "mpv binary required"
    with tempfile.TemporaryDirectory() as td:
        src = os.path.join(td, "sine.wav")
        out = os.path.join(td, "out.wav")
        subprocess.run(
            ["ffmpeg", "-y", "-loglevel", "error", "-f", "lavfi", "-i", "sine=frequency=440:duration=0.4", src],
            check=True,
        )

        def _measure(vol: float) -> float:
            if os.path.exists(out):
                os.unlink(out)
            subprocess.run(
                [
                    mpv_bin, "--no-video", "--ao=pcm", f"--ao-pcm-file={out}",
                    "--audio-format=s16", "--volume-max=150", f"--volume={vol}", src,
                ],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                check=True,
            )
            return _wav_rms_dbfs(out, 0.08, 0.32)

        db_base = _measure(mod.mpv_volume_from_linear(80, 1.0, 1.0, 1.0))
        db_mid = _measure(mod.mpv_volume_from_linear(80, 1.0, math.cos(math.pi * 0.25), 1.0))
        db_boost = _measure(mod.mpv_volume_from_linear(80, 1.0, 1.0, 10.0 ** (4.0 / 20.0)))

        mid_delta = db_mid - db_base
        boost_delta = db_boost - db_base
        assert -3.26 <= mid_delta <= -2.76, f"Expected -3.01dB equal-power midpoint, got {mid_delta:+.2f}dB"
        assert 3.70 <= boost_delta <= 4.30, f"Expected +4.00dB loudness trim, got {boost_delta:+.2f}dB"


def test_3band_bpm_and_phrase() -> None:
    # 1. Soft melodic track without sub-bass kick
    pcm_mel = synth_musical_pcm(bpm=104.0, root_hz=220.0, is_minor=True, duration_s=12.0, soft_melodic=True)
    an_mel = mod.analyze_pcm_s16le(pcm_mel, 11025, -38.0)
    assert an_mel["valid"] and abs(an_mel["bpm"] - 104.0) <= 1.5, f"Bad melodic BPM: {an_mel}"
    assert an_mel["confidence"] >= 0.35, f"Low melodic BPM confidence: {an_mel['confidence']}"

    # 2. 4-beat phrase downbeat detection (Beat-1 accented at beat offset 1 -> 0.5s, 2.5s, 4.5s...)
    pcm_bar = synth_musical_pcm(bpm=120.0, root_hz=220.0, is_minor=True, duration_s=12.0, bar_accent_offset_beats=1)
    an_bar = mod.analyze_pcm_s16le(pcm_bar, 11025, -38.0)
    assert an_bar["bar_confidence"] >= 0.15, f"Low bar confidence: {an_bar}"
    bar_err = min(abs(an_bar["bar_phase_s"] - 0.5), 2.0 - abs(an_bar["bar_phase_s"] - 0.5))
    assert bar_err <= 0.08, f"Expected bar_phase_s ~0.50s, got {an_bar['bar_phase_s']}"

    # 3. Smart outro energy drop detection before quiet reverb tail
    pcm_tail = synth_musical_pcm(bpm=120.0, duration_s=12.0, reverb_tail_s=3.2)
    an_tail = mod.analyze_pcm_s16le(pcm_tail, 11025, -38.0)
    assert 8.3 <= an_tail["outro_cue_s"] <= 9.6, f"Expected outro_cue_s near 8.8s, got {an_tail['outro_cue_s']}"


def test_key_and_harmonic_adaptation() -> None:
    pcm_am = synth_musical_pcm(bpm=120.0, root_hz=220.0, is_minor=True, duration_s=12.0)    # 8A
    pcm_c = synth_musical_pcm(bpm=122.0, root_hz=261.63, is_minor=False, duration_s=12.0)   # 8B (Relative)
    pcm_bbm = synth_musical_pcm(bpm=122.0, root_hz=233.08, is_minor=True, duration_s=12.0)  # 3A (Clash)

    t0 = time.monotonic()
    an_am = mod.analyze_pcm_s16le(pcm_am, 11025, -38.0)
    dt_ms = (time.monotonic() - t0) * 1000.0
    assert dt_ms < 250.0, f"12s PCM analysis too slow: {dt_ms:.1f}ms"

    an_c = mod.analyze_pcm_s16le(pcm_c, 11025, -38.0)
    an_bbm = mod.analyze_pcm_s16le(pcm_bbm, 11025, -38.0)

    assert an_am["camelot"] == "8A" and an_am["key_confidence"] >= 0.40, f"Bad Am key: {an_am}"
    assert an_c["camelot"] == "8B" and an_c["key_confidence"] >= 0.40, f"Bad C key: {an_c}"
    assert an_bbm["camelot"] == "3A" and an_bbm["key_confidence"] >= 0.40, f"Bad Bbm key: {an_bbm}"

    cfg = {
        "duration_s": 16.0,
        "eq_mode": "bass_swap",
        "harmonic_adapt": True,
        "phrase_sync": True,
        "match_volume": True,
        "match_tempo": True,
        "match_offset": True,
        "max_gain_trim_db": 6.0,
        "max_tempo_shift_pct": 6.0,
    }
    plan_rel = mod.compute_mix_plan(an_am, an_c, cfg)
    assert plan_rel["key_compat"] >= 0.90 and plan_rel["key_compat_label"] == "Relative", plan_rel
    assert 15.0 <= plan_rel["effective_duration_s"] <= 16.5 and plan_rel["effective_eq_mode"] == "bass_swap", plan_rel

    plan_clash = mod.compute_mix_plan(an_am, an_bbm, cfg)
    assert plan_clash["key_compat"] <= 0.30 and plan_clash["key_compat_label"] == "Clash", plan_clash
    assert plan_clash["effective_duration_s"] < 16.0 and plan_clash["effective_eq_mode"] == "stem_eq", plan_clash


def test_coupled_tempo_and_pll() -> None:
    bpm_a, bpm_b = 120.0, 125.0
    spd_b_init = bpm_a / bpm_b
    for step in range(21):
        u = step / 20.0
        sa, sb = mod.compute_coupled_speeds(u, bpm_a, bpm_b, spd_b_init, coupled=True)
        assert abs(sa - 1.0) <= 0.0301, f"Deck A speed exceeded ±3%: {sa}"
        assert abs(sa * bpm_a - sb * bpm_b) <= 0.05, f"Tempo drift at u={u}: {(sa, sb)}"

    # Micro-PLL wrapped phase error around period=0.5s
    e_ahead = mod.compute_phase_error_s(10.475, 0.0, 0.5, 2.025, 0.0, 0.5)   # B wrapped +50ms ahead
    e_behind = mod.compute_phase_error_s(10.025, 0.0, 0.5, 2.475, 0.0, 0.5)  # B is -50ms behind
    assert abs(e_ahead - 0.05) < 1e-4, f"Expected +0.05s wrapped phase error, got {e_ahead}"
    assert abs(e_behind + 0.05) < 1e-4, f"Expected -0.05s wrapped phase error, got {e_behind}"


def test_mixtr_eq_modes_in_mpv() -> None:
    mpv_bin = shutil.which("mpv")
    assert mpv_bin, "mpv binary required"
    assert mod.build_mix_eq_filter("out", "clean", 0.0, 10.0) == ""

    with tempfile.TemporaryDirectory() as td:
        src = os.path.join(td, "bass_mid.wav")
        out = os.path.join(td, "eq_out.wav")
        subprocess.run(
            [
                "ffmpeg", "-y", "-loglevel", "error", "-f", "lavfi",
                "-i", "aevalsrc=0.45*sin(2*PI*90*t)+0.25*sin(2*PI*2200*t):s=44100:d=3.2",
                src,
            ],
            check=True,
        )

        for mode in ("bass_swap", "stem_eq", "filter_sweep"):
            for role in ("out", "in"):
                flt = mod.build_mix_eq_filter(role, mode, 0.4, 2.2, xover_hz=180.0, depth_db=18.0)
                assert flt.startswith("@mixtr:lavfi=[")
                p = subprocess.run(
                    [mpv_bin, "--no-video", "--ao=null", "--end=0.25", f"--af={flt}", src],
                    capture_output=True, text=True, timeout=6.0,
                )
                assert p.returncode == 0, f"mpv failed on @mixtr {mode}/{role}: {p.stderr}"

        # Measure actual 90Hz attenuation on bass_swap out vs in using 90Hz pure sine
        src_bass = os.path.join(td, "bass90.wav")
        subprocess.run(
            ["ffmpeg", "-y", "-loglevel", "error", "-f", "lavfi", "-i", "sine=frequency=90:duration=3.2", src_bass],
            check=True,
        )
        for role in ("out", "in"):
            if os.path.exists(out):
                os.unlink(out)
            flt = mod.build_mix_eq_filter(role, "bass_swap", 0.4, 2.2, xover_hz=180.0, depth_db=18.0)
            subprocess.run(
                [mpv_bin, "--no-video", "--ao=pcm", f"--ao-pcm-file={out}", "--audio-format=s16", f"--af={flt}", src_bass],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True,
            )
            early = _wav_rms_dbfs(out, 0.10, 0.35)
            late = _wav_rms_dbfs(out, 2.75, 3.00)
            if role == "out":
                assert early - late >= 10.0, f"Expected >=10dB bass cut on out: {early:.1f} -> {late:.1f}"
            else:
                assert late - early >= 10.0, f"Expected >=10dB bass rise on in: {early:.1f} -> {late:.1f}"

        # Verify @mixtr + @dsp IPC isolation
        sock_path = os.path.join(td, "ipc.sock")
        proc = subprocess.Popen(
            [
                mpv_bin, "--no-video", "--ao=null", "--idle=yes",
                "--af=@dsp:lavfi=[alimiter=limit=0.944]", f"--input-ipc-server={sock_path}", src,
            ],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )
        try:
            for _ in range(40):
                if os.path.exists(sock_path):
                    break
                time.sleep(0.05)
            s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            s.settimeout(1.0)
            s.connect(sock_path)
            time.sleep(0.2)

            def _call(cmd: list, rid: int) -> dict:
                s.sendall((json.dumps({"command": cmd, "request_id": rid}) + "\n").encode())
                buf = b""
                deadline = time.monotonic() + 1.0
                while time.monotonic() < deadline:
                    buf += s.recv(4096)
                    while b"\n" in buf:
                        ln, buf = buf.split(b"\n", 1)
                        msg = json.loads(ln.decode())
                        if msg.get("request_id") == rid:
                            return msg
                return {}

            eq = mod.build_mix_eq_filter("out", "stem_eq", 0.5, 2.0)
            assert _call(["af", "pre", eq], 1).get("error") == "success"
            assert _call(["af", "remove", "@dsp"], 2).get("error") == "success"
            assert _call(["af", "add", "@dsp:lavfi=[bass=g=3:f=90:t=q:w=0.7,alimiter=limit=0.944]"], 3).get("error") == "success"
            assert _call(["af", "remove", "@mixtr"], 4).get("error") == "success"
            labels = [f.get("label") for f in (_call(["get_property", "af"], 5).get("data") or [])]
            assert labels == ["dsp"], f"Expected only ['dsp'] after removing @mixtr, got {labels}"
            s.close()
        finally:
            proc.terminate()
            proc.wait(timeout=2)


def test_ytmusic_parsing_and_format_selection() -> None:
    yt = mod.ytmusic_api
    # URL video ID extraction across all supported YouTube / YouTube Music forms
    assert yt.parse_youtube_video_id("https://music.youtube.com/watch?v=kAw9xGI8vgk&si=abc") == "kAw9xGI8vgk"
    assert yt.parse_youtube_video_id("https://www.youtube.com/watch?v=1N8hOpMqvYs") == "1N8hOpMqvYs"
    assert yt.parse_youtube_video_id("youtu.be/suxP321fM5s?t=30") == "suxP321fM5s"
    assert yt.parse_youtube_video_id("https://youtube.com/shorts/kAw9xGI8vgk") == "kAw9xGI8vgk"
    assert yt.parse_youtube_video_id("https://www.mixcloud.com/dj/show/") is None
    assert yt.parse_youtube_video_id("not a url") is None

    # Duration, plays, and thumbnail upscaling
    assert yt.parse_duration_text("3:45") == 225
    assert yt.parse_duration_text("1:02:03") == 3723
    assert yt.parse_duration_text("invalid") == 0
    assert yt.parse_plays_text("479K plays") == 479_000
    assert yt.parse_plays_text("1.2M plays") == 1_200_000
    assert yt.parse_plays_text("12,345 views") == 12_345
    assert yt.upscale_yt_thumbnail("https://lh3.googleusercontent.com/abc=w60-h60-l90-rj", "kAw9xGI8vgk", 544) == "https://lh3.googleusercontent.com/abc=w544-h544-l90-rj"
    assert yt.upscale_yt_thumbnail("", "kAw9xGI8vgk", 544) == "https://i.ytimg.com/vi/kAw9xGI8vgk/hqdefault.jpg"

    # Mock Innertube musicResponsiveListItemRenderer parsing
    mock_item = {
        "musicResponsiveListItemRenderer": {
            "playlistItemData": {"videoId": "kAw9xGI8vgk"},
            "thumbnail": {
                "musicThumbnailRenderer": {
                    "thumbnail": {
                        "thumbnails": [
                            {"url": "https://lh3.googleusercontent.com/thumb=w60-h60-l90-rj"},
                            {"url": "https://lh3.googleusercontent.com/thumb=w120-h120-l90-rj"},
                        ]
                    }
                }
            },
            "flexColumns": [
                {"musicResponsiveListItemFlexColumnRenderer": {"text": {"runs": [{"text": "Midnight Lo-Fi"}]}}},
                {
                    "musicResponsiveListItemFlexColumnRenderer": {
                        "text": {
                            "runs": [
                                {"text": "Lumosound", "navigationEndpoint": {"browseEndpoint": {"browseId": "UCHyTDJszs60I7FwvJ-2OE4Q"}}},
                                {"text": " • "},
                                {"text": "Chill Sessions", "navigationEndpoint": {"browseEndpoint": {"browseId": "MPREb_RbvsarzzPG0"}}},
                                {"text": " • "},
                                {"text": "3:03:37"},
                            ]
                        }
                    }
                },
                {"musicResponsiveListItemFlexColumnRenderer": {"text": {"runs": [{"text": "479K plays"}]}}},
            ],
        }
    }
    parsed = yt.parse_music_list_item(mock_item)
    assert parsed is not None
    assert parsed["source"] == "youtube"
    assert parsed["key"] == "yt:kAw9xGI8vgk"
    assert parsed["url"] == "https://music.youtube.com/watch?v=kAw9xGI8vgk"
    assert parsed["name"] == "Midnight Lo-Fi"
    assert parsed["artist"] == "Lumosound"
    assert parsed["username"] == "UCHyTDJszs60I7FwvJ-2OE4Q"
    assert parsed["album"] == "Chill Sessions"
    assert parsed["duration"] == 11017
    assert parsed["plays"] == 479_000
    assert "=w544-h544-" in parsed["artLarge"]

    # Mock standard YouTube videoRenderer parsing (e.g. visual novel OSTs)
    mock_vr = {
        "videoId": "dQ5g1Va7CjI",
        "title": {"runs": [{"text": "SubaHibi OST: Yoru no Himawari"}]},
        "ownerText": {
            "runs": [
                {"text": "Cecelia IsAWeeb", "navigationEndpoint": {"browseEndpoint": {"browseId": "UCtest1234567890"}}}
            ]
        },
        "lengthText": {"simpleText": "2:45"},
        "viewCountText": {"simpleText": "1,040,950 views"},
        "thumbnail": {"thumbnails": [{"url": "https://i.ytimg.com/vi/dQ5g1Va7CjI/hqdefault.jpg"}]},
    }
    parsed_v = yt.parse_youtube_video_renderer(mock_vr)
    assert parsed_v is not None
    assert parsed_v["source"] == "youtube_video"
    assert parsed_v["key"] == "yt:dQ5g1Va7CjI"
    assert parsed_v["url"] == "https://www.youtube.com/watch?v=dQ5g1Va7CjI"
    assert parsed_v["duration"] == 165
    assert parsed_v["plays"] == 1_040_950
    assert parsed_v["username"] == "UCtest1234567890"
    # Live streams without lengthText are skipped safely
    assert yt.parse_youtube_video_renderer({"videoId": "dQ5g1Va7CjI", "title": {"runs": [{"text": "Live"}]}}) is None

    # Smart search intent detection & suggestion parsing
    assert yt.is_video_intent_query("subahibi ost") is True
    assert yt.is_video_intent_query("nier automata piano cover") is True
    assert yt.is_video_intent_query("daft punk get lucky") is False
    mock_sug = {
        "contents": [{
            "searchSuggestionsSectionRenderer": {
                "contents": [
                    {"searchSuggestionRenderer": {"navigationEndpoint": {"searchEndpoint": {"query": "subahibi ost"}}}},
                    {"searchSuggestionRenderer": {"navigationEndpoint": {"searchEndpoint": {"query": "subahibi ost"}}}},
                    {"searchSuggestionRenderer": {"navigationEndpoint": {"searchEndpoint": {"query": "subahibi piano"}}}},
                ]
            }
        }]
    }
    assert yt.parse_search_suggestions(mock_sug, limit=5) == ["subahibi ost", "subahibi piano"]

    # Source-aware yt-dlp format selector
    assert mod.select_ytdlp_format("https://music.youtube.com/watch?v=kAw9xGI8vgk").startswith("bestaudio")
    assert mod.select_ytdlp_format("https://www.youtube.com/watch?v=dQ5g1Va7CjI").startswith("bestaudio")
    assert mod.select_ytdlp_format("https://www.mixcloud.com/dj/show/").startswith("hls-192")


def test_adaptive_beat_grid_and_spectral_swap() -> None:
    """Verify adaptive 4/8/16/32 beat-grid duration & 3-band spectral swap decisions."""
    base_a = {
        "valid": True, "bpm": 128.0, "confidence": 0.85,
        "beat_phase_s": 0.0, "bar_phase_s": 0.0, "bar_confidence": 0.65,
        "rms_dbfs": -14.0, "lufs_est": -14.0, "active_start_s": 0.0,
        "active_end_s": 180.0, "outro_cue_s": 175.0,
        "camelot": "8A", "key_confidence": 0.70,
        "outro_bands": {"low": 0.50, "mid": 0.30, "high": 0.20},
        "intro_bands": {"low": 0.50, "mid": 0.30, "high": 0.20},
    }
    base_b = dict(base_a)
    cfg = {"duration_s": 14.0, "eq_mode": "bass_swap", "phrase_sync": True, "harmonic_adapt": True}

    # 1. Harmonic + phrase-locked 128 BPM with clean bass -> 32 beats (15.0s), bass_swap @ 0.50
    p1 = mod.compute_mix_plan(base_a, base_b, cfg)
    assert p1["mix_beats"] == 32, f"Expected 32 beats, got {p1}"
    assert abs(p1["effective_duration_s"] - 15.0) < 0.05
    assert p1["effective_eq_mode"] == "bass_swap"
    assert p1["swap_center"] == 0.50
    assert "32 beats" in p1["note"]

    # 2. Vocal/Mid clash -> auto stem_eq (Vocal Pocket), deeper mid cut (10dB), shorter 8 beats
    voc_a = {**base_a, "outro_bands": {"low": 0.20, "mid": 0.62, "high": 0.18}}
    voc_b = {**base_b, "intro_bands": {"low": 0.20, "mid": 0.60, "high": 0.20}}
    p2 = mod.compute_mix_plan(voc_a, voc_b, cfg)
    assert p2["mix_beats"] == 8, f"Expected 8 beats on vocal clash, got {p2}"
    assert p2["effective_eq_mode"] == "stem_eq"
    assert p2["mid_depth_db"] == 10.0
    assert "Vocal Pocket" in p2["note"]
    filt = mod.build_mix_eq_filter("out", p2["effective_eq_mode"], 10.0, p2["effective_duration_s"], mid_depth_db=p2["mid_depth_db"])
    assert "-10.0" in filt, f"Expected -10.0 dB mid cut in filter: {filt}"

    # 3. Vocal clash + Key clash -> tight 4/8 beat cut
    clash_b = {**voc_b, "camelot": "3A"}
    p3 = mod.compute_mix_plan(voc_a, clash_b, {**cfg, "bpm": 90.0})
    assert p3["mix_beats"] in (4, 8), f"Expected 4 or 8 beats on double clash, got {p3}"

    # 4. Bass asymmetry -> swap_center shifts early (0.35) or late (0.65)
    heavy_in_b = {**base_b, "intro_bands": {"low": 0.60, "mid": 0.25, "high": 0.15}}
    thin_out_a = {**base_a, "outro_bands": {"low": 0.25, "mid": 0.35, "high": 0.40}}
    heavy_out_a = {**base_a, "outro_bands": {"low": 0.60, "mid": 0.25, "high": 0.15}}
    thin_in_b = {**base_b, "intro_bands": {"low": 0.25, "mid": 0.35, "high": 0.40}}
    assert mod.compute_mix_plan(thin_out_a, heavy_in_b, cfg)["swap_center"] == 0.35
    assert mod.compute_mix_plan(heavy_out_a, thin_in_b, cfg)["swap_center"] == 0.65

    # 5. Ambient / low-bass both -> auto filter_sweep
    amb_a = {**base_a, "outro_bands": {"low": 0.12, "mid": 0.38, "high": 0.50}}
    amb_b = {**base_b, "intro_bands": {"low": 0.15, "mid": 0.35, "high": 0.50}}
    p5 = mod.compute_mix_plan(amb_a, amb_b, cfg)
    assert p5["effective_eq_mode"] == "filter_sweep", f"Expected filter_sweep for ambient, got {p5}"

    # 6. Unreliable BPM -> safe fallback to duration_s (mix_beats == 0)
    nobpm_a = {**base_a, "bpm": 0.0, "confidence": 0.0}
    p6 = mod.compute_mix_plan(nobpm_a, base_b, cfg)
    assert p6["mix_beats"] == 0 and p6["effective_duration_s"] == 14.0

    # 7. Cooldown / energy-dip detection for Mix Now lookahead
    sr = 11025
    dur = 14.0
    n = int(sr * dur)
    buf = array.array("h", [0] * n)
    for i in range(n):
        t = i / float(sr)
        # 0-6s loud chorus, 6-10s cooldown dip, 10-14s loud chorus again
        gain = 0.20 if (6.0 <= t < 10.0) else 0.72
        val = gain * (0.6 * math.sin(2.0 * math.pi * 110.0 * t) + 0.4 * math.sin(2.0 * math.pi * 660.0 * t))
        buf[i] = max(-32767, min(32767, int(round(val * 32767.0))))
    an_cd = mod.analyze_pcm_s16le(buf.tobytes(), sample_rate=sr, silence_thresh_db=-38.0)
    assert an_cd["cooldown_found"] is True, f"Expected cooldown_found: {an_cd}"
    assert 5.5 <= an_cd["cooldown_cue_s"] <= 8.8, f"Cooldown cue outside dip window: {an_cd['cooldown_cue_s']}"


def test_ytdlp_browser_cookies_and_fallback() -> None:
    from pathlib import Path
    from unittest import mock

    # 1. Native & Flatpak auto-detection + keyring fallback order
    with tempfile.TemporaryDirectory() as td:
        home = Path(td)
        assert mod.detect_installed_browser(home=home) == ""
        assert mod.build_cookie_candidates("auto", home=home) == []

        # Flatpak Brave detected when native missing
        fp_brave = home / ".var/app/com.brave.Browser/config/BraveSoftware/Brave-Browser"
        fp_brave.mkdir(parents=True)
        detected = mod.detect_installed_browser(home=home)
        assert detected == f"brave:{fp_brave}", f"Expected Flatpak brave, got {detected}"
        cands = mod.build_cookie_candidates("auto", home=home)
        assert cands == [
            f"brave:{fp_brave}",
            f"brave+gnomekeyring:{fp_brave}",
            f"brave+basictext:{fp_brave}",
        ], f"Unexpected Flatpak candidates: {cands}"

        # Native Brave takes precedence over Flatpak
        native_brave = home / ".config/BraveSoftware/Brave-Browser"
        native_brave.mkdir(parents=True)
        assert mod.detect_installed_browser(home=home) == "brave"
        assert mod.build_cookie_candidates("brave", home=home) == [
            "brave",
            "brave+gnomekeyring",
            "brave+basictext",
        ]
        # Cached spec is promoted to first
        assert mod.build_cookie_candidates("brave", cached_spec="brave+basictext", home=home) == [
            "brave+basictext",
            "brave",
            "brave+gnomekeyring",
        ]
        # Firefox needs no Chromium keyring fallbacks
        assert mod.build_cookie_candidates("firefox", home=home) == ["firefox"]
        # Off disables cookies
        assert mod.build_cookie_candidates("", home=home) == []

    # 2. Error classification
    assert mod.is_cookie_read_error("ERROR: Failed to decrypt with kwallet") is True
    assert mod.is_cookie_read_error("ERROR: Could not find brave cookies database") is True
    assert mod.is_cookie_read_error("ERROR: [youtube] abc: Sign in to confirm you're not a bot.") is False

    # 3. Daemon _run_ytdlp_with_cookies: Mixcloud skips cookies, YouTube falls back on keyring error & caches spec
    daemon = mod.MixcloudDaemon()
    daemon._set_yt_cookies_browser("brave")
    daemon._url_cache["https://music.youtube.com/watch?v=test1234567"] = (1.0, "cached")
    daemon._set_yt_cookies_browser("firefox")
    assert daemon._url_cache == {}, "Changing cookie browser must clear URL cache"
    daemon._set_yt_cookies_browser("brave")

    calls: list[list[str]] = []

    def fake_run(cmd, capture_output=True, text=True, timeout=25.0):
        calls.append(list(cmd))
        if "--cookies-from-browser" in cmd:
            spec = cmd[cmd.index("--cookies-from-browser") + 1]
            if spec == "brave":
                return subprocess.CompletedProcess(cmd, 1, "", "ERROR: Failed to decrypt using kwallet")
            if spec == "brave+gnomekeyring":
                return subprocess.CompletedProcess(cmd, 0, "https://stream.example/audio.m4a\n", "")
        return subprocess.CompletedProcess(cmd, 0, "https://mixcloud.example/hls.m3u8\n", "")

    with mock.patch.object(mod, "_resolve_browser_spec", return_value="brave"), mock.patch.object(mod.subprocess, "run", side_effect=fake_run):
        # Mixcloud must NOT pass --cookies-from-browser
        p_mc = daemon._run_ytdlp_with_cookies("yt-dlp", ["-g"], "https://www.mixcloud.com/user/show/", 10.0)
        assert p_mc.returncode == 0
        assert "--cookies-from-browser" not in calls[-1]

        # YouTube tries brave -> kwallet error -> brave+gnomekeyring -> success & cached
        p_yt = daemon._run_ytdlp_with_cookies("yt-dlp", ["-g"], "https://music.youtube.com/watch?v=UFawyajVaiw", 10.0)
        assert p_yt.returncode == 0
        assert daemon._yt_cookies_resolved_spec == "brave+gnomekeyring"
        assert calls[-2][calls[-2].index("--cookies-from-browser") + 1] == "brave"
        assert calls[-1][calls[-1].index("--cookies-from-browser") + 1] == "brave+gnomekeyring"

    # 4. Requested format not available (EJS n-challenge failure on main player JS) -> fallback to player_js_variant=tv & cache
    tv_calls: list[list[str]] = []

    def fake_run_format_err(cmd, capture_output=True, text=True, timeout=25.0):
        tv_calls.append(list(cmd))
        if "--extractor-args" in cmd and "youtube:player_js_variant=tv" in cmd:
            return subprocess.CompletedProcess(cmd, 0, "https://stream.example/tv_variant_audio.m4a\n", "")
        return subprocess.CompletedProcess(
            cmd,
            1,
            "",
            "ERROR: [youtube] UFawyajVaiw: Requested format is not available. Use --list-formats for a list of available formats",
        )

    with mock.patch.object(mod, "_resolve_browser_spec", return_value="brave"), mock.patch.object(mod.subprocess, "run", side_effect=fake_run_format_err):
        p_tv = daemon._run_ytdlp_with_cookies("yt-dlp", ["-g"], "https://music.youtube.com/watch?v=UFawyajVaiw", 10.0)
        assert p_tv.returncode == 0, f"Expected player_js_variant=tv fallback to succeed, got rc={p_tv.returncode}"
        assert "tv_variant_audio.m4a" in p_tv.stdout
        assert daemon._yt_prefer_tv_js_variant is True
        assert any("youtube:player_js_variant=tv" in c for c in tv_calls)
        # Second call goes straight to player_js_variant=tv (1 subprocess call)
        before = len(tv_calls)
        p_tv2 = daemon._run_ytdlp_with_cookies("yt-dlp", ["-g"], "https://music.youtube.com/watch?v=UFawyajVaiw", 10.0)
        assert p_tv2.returncode == 0
        assert len(tv_calls) - before == 1
        assert "youtube:player_js_variant=tv" in tv_calls[-1]


def test_sidechain_ignores_filter_chains_and_normalizer() -> None:
    """Sidechain ducking must ignore PipeWire filter-chain/passive playback streams (e.g. Loudness Normalization)."""
    from unittest import mock

    fake_pactl_out = """Sink Input #11116
\tDriver: PipeWire
\tClient: n/a
\tSink: 72
\tCorked: no
\tMute: no
\tVolume: front-left: 65536 / 100% / 0.00 dB,   front-right: 65536 / 100% / 0.00 dB
\tProperties:
\t\tnode.name = "paithosh_normalized_playback"
\t\tnode.passive = "true"
\t\tnode.group = "filter-chain-698436-8"
\t\tnode.link-group = "filter-chain-698436-8"
\t\tnode.virtual = "true"
\t\tmedia.name = "Normalized Output"
\t\tmedia.class = "Stream/Output/Audio"

Sink Input #16376
\tDriver: PipeWire
\tSink: 11115
\tCorked: no
\tMute: no
\tVolume: front-left: 65536 / 100% / 0.00 dB,   front-right: 65536 / 100% / 0.00 dB
\tProperties:
\t\tnode.name = "paithosh-mixcloud"
\t\tapplication.name = "paithosh-mixcloud"
\t\tmedia.name = "Paithosh Music"

Sink Input #16400
\tDriver: PipeWire
\tSink: 72
\tCorked: no
\tMute: no
\tVolume: front-left: 65536 / 100% / 0.00 dB,   front-right: 65536 / 100% / 0.00 dB
\tProperties:
\t\tnode.name = "effect_output.eq6"
\t\tnode.link-group = "filter-chain-1234-1"
\t\tmedia.name = "Equalizer Sink"

Sink Input #16501
\tDriver: PipeWire
\tSink: 11115
\tCorked: no
\tMute: no
\tVolume: front-left: 65536 / 100% / 0.00 dB,   front-right: 65536 / 100% / 0.00 dB
\tProperties:
\t\tnode.name = "Brave"
\t\tapplication.name = "Brave"
\t\tmedia.name = "YouTube"
"""
    daemon = mod.MixcloudDaemon.__new__(mod.MixcloudDaemon)
    daemon._pactl_path = "pactl"
    daemon._state_lock = mod.threading.Lock()
    daemon._duck_lock = mod.threading.Lock()
    daemon._primary = None
    daemon._staging = None
    daemon._duck_ignored_custom = set()

    fake_proc = subprocess.CompletedProcess(["pactl", "list", "sink-inputs"], 0, fake_pactl_out, "")
    with mock.patch.object(mod.subprocess, "run", return_value=fake_proc):
        streams = daemon._list_external_sink_inputs()
    ids = [sid for sid, _ in streams]
    assert ids == ["16501"], f"Expected only external Brave stream ['16501'], got {streams}"


def test_auto_dj_scoring_and_watch_related() -> None:
    # 1. Watch-related parser on mock InnerTube `next` payload
    mock_entry = {
        "playlistPanelVideoRenderer": {
            "videoId": "dQw4w9WgXcQ",
            "title": {"runs": [{"text": "Midnight Groove"}]},
            "shortBylineText": {
                "runs": [
                    {
                        "text": "DJ Nova",
                        "navigationEndpoint": {"browseEndpoint": {"browseId": "UC123456"}},
                    }
                ]
            },
            "lengthText": {"runs": [{"text": "4:12"}]},
            "thumbnail": {"thumbnails": [{"url": "https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg"}]},
        }
    }
    parsed = mod.ytmusic_api.parse_watch_playlist_item(mock_entry)
    assert parsed is not None and parsed["key"] == "yt:dQw4w9WgXcQ", f"Bad parsed watch item: {parsed}"
    assert parsed["artist"] == "DJ Nova" and parsed["duration"] == 252, f"Bad metadata: {parsed}"

    # 2. Metadata scoring favors related + taste artist + genre overlap
    curr = {"key": "yt:seed0000001", "artist": "Artist A", "tags": ["Deep House", "Chill"]}
    cand_good = {"key": "yt:cand0000001", "name": "Deep House Sunset", "artist": "Fav Artist", "tags": ["Deep House"], "duration": 240}
    cand_weak = {"key": "yt:cand0000002", "name": "Random Clip", "artist": "Unknown", "tags": ["Metal"], "duration": 30}
    s_good = mod.score_candidate_metadata(cand_good, curr, ["Fav Artist"], ["Deep House"], "deep-house", from_related=True)
    s_weak = mod.score_candidate_metadata(cand_weak, curr, ["Fav Artist"], ["Deep House"], "deep-house", from_related=False)
    assert s_good > s_weak + 40.0, f"Expected strong metadata separation: {s_good} vs {s_weak}"

    # 3. Audio scoring favors tight BPM (incl. half-time) + Camelot harmonic match over clash
    s_exact, r_exact = mod.score_candidate_audio(50.0, 124.0, "8A", 125.0, "8A", bpm_tolerance_pct=8.0)
    s_half, _ = mod.score_candidate_audio(50.0, 124.0, "8A", 62.5, "8B", bpm_tolerance_pct=8.0)
    s_clash, _ = mod.score_candidate_audio(50.0, 124.0, "8A", 155.0, "3A", bpm_tolerance_pct=8.0)
    assert s_exact > s_clash + 40.0, f"Expected BPM+Key match to beat clash: {s_exact} vs {s_clash}"
    assert s_half > s_clash + 30.0, f"Expected half-time + relative key to beat clash: {s_half} vs {s_clash}"
    assert "125 BPM" in r_exact and "8A" in r_exact, f"Unexpected reason string: {r_exact}"


def test_mixing_edge_case_fixes() -> None:
    """Regression tests for half/double-time PLL, large BPM gap fallback, headroom, Goertzel C3, wide BPM & 3/4."""
    base = {
        "valid": True, "bpm": 140.0, "confidence": 0.90,
        "beat_phase_s": 0.0, "bar_phase_s": 0.0, "bar_confidence": 0.65,
        "beats_per_bar": 4, "tempo_unstable": False,
        "rms_dbfs": -12.0, "lufs_est": -12.0, "active_start_s": 0.0,
        "active_end_s": 180.0, "outro_cue_s": 175.0,
        "camelot": "8A", "key_confidence": 0.75,
        "outro_bands": {"low": 0.45, "mid": 0.35, "high": 0.20},
        "intro_bands": {"low": 0.45, "mid": 0.35, "high": 0.20},
    }
    cfg = {"duration_s": 14.0, "eq_mode": "bass_swap", "curve": "progressive", "match_tempo": True, "max_tempo_shift_pct": 6.0}

    # 1. Half-time (140 -> 72 BPM) & double-time (72 -> 140 BPM) scale beat_period_b so PLL phase error stays ~0ms
    p_half = mod.compute_mix_plan(base, {**base, "bpm": 72.0}, cfg)
    assert p_half["tempo_matched"] and p_half["tempo_scale"] == 0.5, p_half
    per_a, per_b, spd_b = p_half["beat_period_a"], p_half["beat_period_b"], p_half["speed_b"]
    # After 1 full beat of A, Deck B advances per_a * spd_b == per_b -> 0ms phase error
    err_half = mod.compute_phase_error_s(per_a, 0.0, per_a, per_a * spd_b, 0.0, per_b)
    assert abs(err_half) < 0.002, f"Half-time PLL phase error too large: {err_half * 1000:.2f}ms"

    p_dbl = mod.compute_mix_plan({**base, "bpm": 72.0}, base, cfg)
    assert p_dbl["tempo_matched"] and p_dbl["tempo_scale"] == 2.0, p_dbl
    err_dbl = mod.compute_phase_error_s(p_dbl["beat_period_a"], 0.0, p_dbl["beat_period_a"], p_dbl["beat_period_a"] * p_dbl["speed_b"], 0.0, p_dbl["beat_period_b"])
    assert abs(err_dbl) < 0.002, f"Double-time PLL phase error too large: {err_dbl * 1000:.2f}ms"

    # 2. Large BPM gap (95 -> 128 BPM) triggers short equal_power + filter_sweep fallback (<=4.5s)
    p_gap = mod.compute_mix_plan({**base, "bpm": 95.0}, {**base, "bpm": 128.0}, cfg)
    assert p_gap["tempo_matched"] is False
    assert p_gap["effective_duration_s"] <= 4.5, f"Expected short fallback on BPM gap: {p_gap}"
    assert p_gap["effective_eq_mode"] == "filter_sweep" and p_gap["effective_curve"] == "equal_power", p_gap

    # 3. Overlap headroom guard prevents dual-deck clipping & stays continuous at endpoints
    ga0, gb0 = mod.apply_overlap_headroom(1.0, 0.0, 2.0)
    assert ga0 == 1.0 and gb0 == 0.0
    ga_mid, gb_mid = mod.apply_overlap_headroom(0.875, 0.875, 1.5)
    assert ga_mid + gb_mid * 1.5 <= 1.03, f"Headroom guard failed: {ga_mid + gb_mid * 1.5}"

    # 4. Goertzel 1024-win resolves C#3 Major (low octave) accurately without leakage to 4A
    sr = 11025
    n = int(4.0 * sr)
    buf_cs3 = array.array("h", [0] * n)
    freqs = [440.0 * (2.0 ** ((m - 69) / 12.0)) for m in (49, 53, 56)]
    for i in range(n):
        t = i / float(sr)
        v = sum(math.sin(2.0 * math.pi * f * t) for f in freqs) / 3.0
        buf_cs3[i] = int(round(v * 20000.0))
    _, cam_cs3, conf_cs3 = mod.detect_key_chroma(buf_cs3, sr)
    assert cam_cs3 == "3B" and conf_cs3 >= 0.40, f"Expected C#3 Major -> 3B, got {(cam_cs3, conf_cs3)}"

    # 5. Wide BPM (186 BPM DnB) detected accurately without forced halving
    pcm_186 = synth_beat_pcm(bpm=186.0, duration_s=12.0, amp=0.60)
    an_186 = mod.analyze_pcm_s16le(pcm_186, 11025, -38.0)
    assert abs(an_186["bpm"] - 186.0) <= 2.0, f"Expected ~186 BPM, got {an_186['bpm']}"

    # 6. Vocal clash catches heavy-bass vocal with high=0.08
    hbv = {**base, "outro_bands": {"low": 0.34, "mid": 0.57, "high": 0.09}, "intro_bands": {"low": 0.34, "mid": 0.57, "high": 0.09}}
    p_voc = mod.compute_mix_plan(hbv, hbv, cfg)
    assert "Vocal Pocket" in p_voc["note"] and p_voc["effective_eq_mode"] == "stem_eq", p_voc


def main() -> None:
    test_pcm_analysis_and_mix_plan()
    test_crossfade_curves()
    test_lavfi_presets_in_mpv()
    test_mpv_cubic_volume_and_equal_power()
    test_3band_bpm_and_phrase()
    test_key_and_harmonic_adaptation()
    test_coupled_tempo_and_pll()
    test_mixtr_eq_modes_in_mpv()
    test_worker_thread_spawn_survives_thread_exit()
    test_ytmusic_parsing_and_format_selection()
    test_adaptive_beat_grid_and_spectral_swap()
    test_ytdlp_browser_cookies_and_fallback()
    test_sidechain_ignores_filter_chains_and_normalizer()
    test_auto_dj_scoring_and_watch_related()
    test_mixing_edge_case_fixes()
    print("PASS: All paithosh-mixcloud DSP, cubic volume, key, phrase, coupled-tempo, PLL, @mixtr, adaptive beat-grid, YT Music, browser cookies, sidechain filter-chain, Auto-DJ & mpv checks passed.")


if __name__ == "__main__":
    main()
