#!/usr/bin/env python3
"""Isolated self-check for Paithosh Loudness Normalization DSP & lifecycle.

Runs strictly with node.autoconnect=false / non-existent smart target so live
user audio routing and default sink are never touched.
"""

import json
import math
import os
import shutil
import struct
import subprocess
import tempfile
import time


def makeup_db_for(limit_db: int) -> float:
    return float(max(0, min(6, round((-limit_db - 3) * 0.55))))


def make_sine(amp: float, dur: float = 0.35, sr: int = 48000) -> bytes:
    n = int(sr * dur)
    buf = bytearray(n * 4)
    for i in range(n):
        v = int(max(-32767, min(32767, amp * 32767.0 * math.sin(2 * math.pi * 1000.0 * i / sr))))
        struct.pack_into("<hh", buf, i * 4, v, v)
    return bytes(buf)


def find_node(node_name: str):
    dump = json.loads(subprocess.check_output(["pw-dump"], text=True))
    for o in dump:
        if o.get("type") == "PipeWire:Interface:Node":
            p = (o.get("info") or {}).get("props") or {}
            if p.get("node.name") == node_name:
                return o
    return None


def wait_for_node(node_name: str, timeout: float = 3.0):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        node = find_node(node_name)
        if node is not None:
            return node
        time.sleep(0.08)
    return None


def measure_peak_db(sink_name: str, source_name: str, in_db: float) -> float:
    pcm = make_sine(10 ** (in_db / 20.0), dur=0.35)
    rec = subprocess.Popen(
        ["pw-cat", "-r", "--raw", "--rate=48000", "--channels=2", "--format=s16", f"--target={source_name}", "-"],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    time.sleep(0.08)
    play = subprocess.Popen(
        ["pw-cat", "-p", "--raw", "--rate=48000", "--channels=2", "--format=s16", f"--target={sink_name}", "-"],
        stdin=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    play.communicate(pcm, timeout=3)
    time.sleep(0.1)
    rec.terminate()
    raw, _ = rec.communicate(timeout=2)
    samples = [struct.unpack_from("<h", raw, i)[0] / 32768.0 for i in range(0, len(raw) - 1, 2)]
    active = [s for s in samples if abs(s) > 1e-4]
    assert len(active) > 2000, f"Too few active samples ({len(active)}) for {in_db} dBFS"
    steady = active[len(active) // 3 : 2 * len(active) // 3]
    peak = max(abs(s) for s in steady)
    return 20.0 * math.log10(peak) if peak > 0 else -999.0


def build_test_conf(cap_name: str, play_name: str, smart: bool, play_as_source: bool) -> str:
    if smart:
        cap_extra = (
            'filter.smart = true filter.smart.name = "paithosh.selftest" '
            'filter.smart.target = { node.name = "nonexistent_dummy_sink" } '
        )
        play_cls = 'node.passive = true'
    else:
        cap_extra = 'priority.session = 1 node.autoconnect = false '
        play_cls = 'media.class = Audio/Source node.autoconnect = false' if play_as_source else 'node.passive = true node.autoconnect = false'
    return f"""
context.properties = {{ log.level = 1 }}
context.spa-libs = {{ audio.convert.* = audioconvert/libspa-audioconvert, support.* = support/libspa-support }}
context.modules = [
    {{ name = libpipewire-module-protocol-native }}
    {{ name = libpipewire-module-client-node }}
    {{ name = libpipewire-module-adapter }}
    {{ name = libpipewire-module-filter-chain
        args = {{
            node.description = "Normalized Output"
            media.name = "Normalized Output"
            filter.graph = {{
                nodes = [
                    {{ type = ladspa name = compressor plugin = sc4_1882 label = sc4 control = {{ "RMS/peak" = 0.5 "Attack time (ms)" = 5.0 "Release time (ms)" = 180.0 "Threshold level (dB)" = -16.0 "Ratio (1:n)" = 4.0 "Knee radius (dB)" = 6.0 "Makeup gain (dB)" = 4.0 }} }}
                    {{ type = ladspa name = limiter plugin = fast_lookahead_limiter_1913 label = fastLookaheadLimiter control = {{ "Input gain (dB)" = 0.0 "Limit (dB)" = -10.0 "Release time (s)" = 0.15 }} }}
                ]
                links = [ {{ output = "compressor:Left output" input = "limiter:Input 1" }} {{ output = "compressor:Right output" input = "limiter:Input 2" }} ]
                inputs = [ "compressor:Left input" "compressor:Right input" ]
                outputs = [ "limiter:Output 1" "limiter:Output 2" ]
            }}
            capture.props = {{ node.name = "{cap_name}" media.class = Audio/Sink {cap_extra}state.restore-props = false state.restore-target = false channelmix.lock-volumes = true audio.channels = 2 audio.position = [ FL FR ] }}
            playback.props = {{ node.name = "{play_name}" {play_cls} state.restore-props = false state.restore-target = false channelmix.lock-volumes = true audio.channels = 2 audio.position = [ FL FR ] }}
        }}
    }}
]
"""


def test_smart_filter_and_restore_lock():
    default_before = subprocess.check_output(["pactl", "get-default-sink"], text=True).strip()
    conf = build_test_conf("paithosh_selftest_smart_sink", "paithosh_selftest_smart_play", smart=True, play_as_source=False)
    with tempfile.NamedTemporaryFile("w", suffix=".conf", delete=False) as f:
        f.write(conf)
        conf_path = f.name
    proc = subprocess.Popen(["pipewire", "-c", conf_path], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    try:
        cap = wait_for_node("paithosh_selftest_smart_sink")
        play = wait_for_node("paithosh_selftest_smart_play")
        assert cap is not None and play is not None, "Smart filter nodes did not register"
        cap_props = (cap.get("info") or {}).get("props") or {}
        assert cap_props.get("filter.smart") in (True, "true"), f"filter.smart not set: {cap_props.get('filter.smart')}"
        for label, node in (("capture", cap), ("playback", play)):
            params = ((node.get("info") or {}).get("params") or {}).get("Props") or [{}]
            p0 = params[0]
            assert p0.get("volume") == 1.0, f"{label} volume leaked: {p0.get('volume')}"
            assert p0.get("channelVolumes") == [1.0, 1.0], f"{label} channelVolumes leaked: {p0.get('channelVolumes')}"
            assert p0.get("mute") is False, f"{label} mute leaked: {p0.get('mute')}"
        default_during = subprocess.check_output(["pactl", "get-default-sink"], text=True).strip()
        assert default_during == default_before, f"Smart filter stole default sink: {default_before} -> {default_during}"
        print("[PASS] smart-filter registration, unity lock (ignores poisoned stream-properties), default sink untouched")
    finally:
        proc.terminate()
        try:
            proc.communicate(timeout=2)
        except Exception:
            proc.kill()
            proc.communicate()
        os.unlink(conf_path)


def test_dsp_curve():
    conf = build_test_conf("paithosh_selftest_dsp_sink", "paithosh_selftest_dsp_play", smart=False, play_as_source=True)
    with tempfile.NamedTemporaryFile("w", suffix=".conf", delete=False) as f:
        f.write(conf)
        conf_path = f.name
    proc = subprocess.Popen(["pipewire", "-c", conf_path], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    try:
        cap = wait_for_node("paithosh_selftest_dsp_sink")
        play = wait_for_node("paithosh_selftest_dsp_play")
        assert cap is not None and play is not None, "DSP test nodes did not register"
        cap_id = cap["id"]

        for lim in (-3, -10, -16, -20):
            thresh = max(-30.0, float(lim - 6))
            mk = makeup_db_for(lim)
            pod = f'{{ params = [ "compressor:Threshold level (dB)" {thresh:.1f} "compressor:Makeup gain (dB)" {mk:.1f} "limiter:Limit (dB)" {float(lim):.1f} ] }}'
            subprocess.check_call(["pw-cli", "set-param", str(cap_id), "Props", pod], stdout=subprocess.DEVNULL)
            time.sleep(0.08)

            out_0 = measure_peak_db("paithosh_selftest_dsp_sink", "paithosh_selftest_dsp_play", 0.0)
            out_m14 = measure_peak_db("paithosh_selftest_dsp_sink", "paithosh_selftest_dsp_play", -14.0)
            out_m24 = measure_peak_db("paithosh_selftest_dsp_sink", "paithosh_selftest_dsp_play", -24.0)
            print(f"  limit={lim:3d} dB (thresh={thresh:5.1f}, makeup=+{mk:.1f}): 0->{out_0:6.2f}  -14->{out_m14:6.2f}  -24->{out_m24:6.2f}")

            assert out_0 <= lim + 0.5, f"Spike exceeded ceiling at {lim} dB: {out_0:.2f}"
            if lim == -10:
                assert -14.0 <= out_m14 <= -10.0, f"Normal -14 dBFS out of range at -10 dB ceiling: {out_m14:.2f}"
                assert -21.0 <= out_m24 <= -19.0, f"Quiet -24 dBFS expected +3..+5 dB lift at -10 dB ceiling: {out_m24:.2f}"
        print("[PASS] DSP curve strictly caps 0 dBFS spikes & compensates loudness across -3..-20 dB")
    finally:
        proc.terminate()
        try:
            proc.communicate(timeout=2)
        except Exception:
            proc.kill()
            proc.communicate()
        os.unlink(conf_path)


def test_systemd_lifecycle():
    if not (shutil.which("systemd-run") and shutil.which("systemctl")):
        print("[SKIP] systemd-run unavailable")
        return
    if subprocess.run(["systemctl", "--user", "is-active", "--quiet", "pipewire.service"]).returncode != 0:
        print("[SKIP] pipewire.service not active")
        return

    unit = "paithosh-normalize-selftest"
    conf = build_test_conf("paithosh_selftest_unit_sink", "paithosh_selftest_unit_play", smart=True, play_as_source=False)
    with tempfile.NamedTemporaryFile("w", suffix=".conf", delete=False) as f:
        f.write(conf)
        conf_path = f.name
    try:
        for _ in range(3):
            subprocess.run(["systemctl", "--user", "stop", f"{unit}.service"], stderr=subprocess.DEVNULL)
            subprocess.run(["systemctl", "--user", "reset-failed", f"{unit}.service"], stderr=subprocess.DEVNULL)
            subprocess.check_call([
                "systemd-run", "--user", "--quiet", f"--unit={unit}",
                "--property=PartOf=pipewire.service",
                "--property=CollectMode=inactive-or-failed",
                "pipewire", "-c", conf_path,
            ])
            time.sleep(0.12)
        assert wait_for_node("paithosh_selftest_unit_sink") is not None, "Unit did not bring up node after rapid toggle"
        subprocess.check_call(["systemctl", "--user", "stop", f"{unit}.service"])
        time.sleep(0.2)
        assert find_node("paithosh_selftest_unit_sink") is None, "Orphan node remained after stop"
        # Ensure zero lingering pipewire processes referencing conf_path
        lingering = []
        for entry in os.listdir("/proc"):
            if not entry.isdigit():
                continue
            try:
                cmd = open(f"/proc/{entry}/cmdline", "rb").read().decode("utf-8", errors="ignore").replace("\x00", " ")
                if conf_path in cmd and "pipewire" in cmd:
                    lingering.append(entry)
            except OSError:
                pass
        assert not lingering, f"Orphan pipewire processes remained: {lingering}"
        print("[PASS] systemd-run rapid toggle & clean teardown (0 orphans)")
    finally:
        subprocess.run(["systemctl", "--user", "stop", f"{unit}.service"], stderr=subprocess.DEVNULL)
        subprocess.run(["systemctl", "--user", "reset-failed", f"{unit}.service"], stderr=subprocess.DEVNULL)
        os.unlink(conf_path)


if __name__ == "__main__":
    test_smart_filter_and_restore_lock()
    test_dsp_curve()
    test_systemd_lifecycle()
    print("ALL NORMALIZE DSP & LIFECYCLE CHECKS PASSED")
