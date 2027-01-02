#!/usr/bin/env python3
"""Kernel-level evdev/uinput macro recorder & player for Paithosh (stdlib-only)."""

import argparse
import fcntl
import json
import os
import select
import signal
import struct
import sys
import time
from pathlib import Path

EV_SYN = 0x00
EV_KEY = 0x01
EV_REL = 0x02
SYN_REPORT = 0x00

REL_X = 0x00
REL_Y = 0x01
REL_HWHEEL = 0x06
REL_WHEEL = 0x08

KEY_ESC = 1
KEY_A = 30
KEY_SPACE = 57
KEY_ENTER = 28

BTN_LEFT = 0x110
BTN_RIGHT = 0x111
BTN_MIDDLE = 0x112
BTN_SIDE = 0x113
BTN_EXTRA = 0x114
BTN_FORWARD = 0x115
BTN_BACK = 0x116
BTN_TASK = 0x117

UI_SET_EVBIT = 0x40045564
UI_SET_KEYBIT = 0x40045565
UI_SET_RELBIT = 0x40045566
UI_DEV_CREATE = 0x5501
UI_DEV_DESTROY = 0x5502
BUS_USB = 0x03

# EVIOCSCLOCKID = _IOW('E', 0xa0, int)
EVIOCSCLOCKID = 0x400445A0
CLOCK_MONOTONIC = 1

VIRTUAL_DEV_NAME = b"Paithosh Macro Virtual Input"

# struct input_event on 64-bit Linux: timeval (ll) + type (H) + code (H) + value (i) = 24 bytes
EVENT_FMT = "llHHi"
EVENT_SIZE = struct.calcsize(EVENT_FMT)

# struct uinput_user_dev: name[80], id(4xH), ff_effects_max(I), abs[4x64i] = 1116 bytes
UINPUT_USER_DEV_FMT = "=80sHHHHI256i"

STOP_KEY_MAP = {
    "F12": 88,
    "F11": 87,
    "F10": 68,
    "F9": 67,
    "PAUSE": 119,
    "SCROLLLOCK": 70,
    "ESC": 1,
    "ESCAPE": 1,
}

KEY_NAMES = {
    1: "Esc", 2: "1", 3: "2", 4: "3", 5: "4", 6: "5", 7: "6", 8: "7", 9: "8", 10: "9", 11: "0",
    12: "-", 13: "=", 14: "Bksp", 15: "Tab", 16: "Q", 17: "W", 18: "E", 19: "R", 20: "T",
    21: "Y", 22: "U", 23: "I", 24: "O", 25: "P", 26: "[", 27: "]", 28: "Enter", 29: "LCtrl",
    30: "A", 31: "S", 32: "D", 33: "F", 34: "G", 35: "H", 36: "J", 37: "K", 38: "L", 39: ";",
    40: "'", 41: "`", 42: "LShift", 43: "\\", 44: "Z", 45: "X", 46: "C", 47: "V", 48: "B",
    49: "N", 50: "M", 51: ",", 52: ".", 53: "/", 54: "RShift", 55: "KP*", 56: "LAlt", 57: "Space",
    58: "Caps", 59: "F1", 60: "F2", 61: "F3", 62: "F4", 63: "F5", 64: "F6", 65: "F7", 66: "F8",
    67: "F9", 68: "F10", 69: "NumLock", 70: "ScrollLock", 71: "KP7", 72: "KP8", 73: "KP9",
    74: "KP-", 75: "KP4", 76: "KP5", 77: "KP6", 78: "KP+", 79: "KP1", 80: "KP2", 81: "KP3",
    82: "KP0", 83: "KP.", 87: "F11", 88: "F12", 96: "KPEnter", 97: "RCtrl", 98: "KP/",
    99: "PrtSc", 100: "RAlt", 102: "Home", 103: "Up", 104: "PgUp", 105: "Left", 106: "Right",
    107: "End", 108: "Down", 109: "PgDn", 110: "Ins", 111: "Del", 119: "Pause",
    125: "Super", 126: "RSuper",
    BTN_LEFT: "Left Click",
    BTN_RIGHT: "Right Click",
    BTN_MIDDLE: "Middle Click",
    BTN_SIDE: "Mouse Back",
    BTN_EXTRA: "Mouse Forward",
    BTN_FORWARD: "Mouse Fwd",
    BTN_BACK: "Mouse Back",
    BTN_TASK: "Mouse Task",
}

MOUSE_BUTTONS = {BTN_LEFT, BTN_RIGHT, BTN_MIDDLE, BTN_SIDE, BTN_EXTRA, BTN_FORWARD, BTN_BACK, BTN_TASK}
TRACKED_REL = {REL_X, REL_Y, REL_WHEEL, REL_HWHEEL}
MAX_SUMMARY_STEPS = 250
REL_COALESCE_US = 4_000
SPIN_WAIT_THRESHOLD_NS = 2_000_000   # 2ms hybrid spin-wait window for sub-0.1ms key precision
STOP_POLL_INTERVAL_NS = 10_000_000   # Poll stop key every 10ms during playback

RUNNING = True


def _handle_term(_signum, _frame):
    global RUNNING
    RUNNING = False


def emit(payload: dict) -> None:
    sys.stdout.write(json.dumps(payload, separators=(",", ":")) + "\n")
    sys.stdout.flush()


def resolve_stop_key(raw: str) -> int:
    s = str(raw or "F12").strip().upper()
    if s in STOP_KEY_MAP:
        return STOP_KEY_MAP[s]
    try:
        code = int(s)
        if 1 <= code <= 248:
            return code
    except ValueError:
        pass
    for code, name in KEY_NAMES.items():
        if code <= 248 and name.upper() == s:
            return code
    return STOP_KEY_MAP["F12"]


def key_label(code: int) -> str:
    return KEY_NAMES.get(code, f"Key {code}")


def _eviocgbit(ev: int, length: int) -> int:
    return (2 << 30) | (length << 16) | (ord("E") << 8) | (0x20 + ev)


def _eviocgname(length: int) -> int:
    return (2 << 30) | (length << 16) | (ord("E") << 8) | 0x06


def _bit_is_set(buf: bytes, bit: int) -> bool:
    idx = bit // 8
    return idx < len(buf) and (buf[idx] & (1 << (bit % 8))) != 0


def _device_name(fd: int) -> str:
    try:
        buf = bytearray(128)
        fcntl.ioctl(fd, _eviocgname(len(buf)), buf)
        return buf.split(b"\x00", 1)[0].decode("utf-8", errors="replace")
    except OSError:
        return ""


def _classify_fd(fd: int) -> tuple[bool, bool]:
    """Returns (is_keyboard, is_mouse)."""
    try:
        ev_bits = bytearray(4)
        fcntl.ioctl(fd, _eviocgbit(0, 4), ev_bits)
        if not _bit_is_set(ev_bits, EV_KEY):
            return False, False
        key_bits = bytearray(96)
        fcntl.ioctl(fd, _eviocgbit(EV_KEY, 96), key_bits)
        is_kbd = (
            _bit_is_set(key_bits, KEY_A)
            and _bit_is_set(key_bits, KEY_SPACE)
            and _bit_is_set(key_bits, KEY_ENTER)
        )
        is_mouse = False
        if _bit_is_set(ev_bits, EV_REL):
            rel_bits = bytearray(4)
            fcntl.ioctl(fd, _eviocgbit(EV_REL, 4), rel_bits)
            is_mouse = (
                _bit_is_set(key_bits, BTN_LEFT)
                and _bit_is_set(rel_bits, REL_X)
                and _bit_is_set(rel_bits, REL_Y)
            )
        return is_kbd, is_mouse
    except OSError:
        return False, False


def scan_input_devices(keyboards_only: bool = False):
    """Scans /dev/input/event* for keyboards and mice, skipping our own virtual device."""
    devices = {}
    kbd_count = 0
    mouse_count = 0
    denied = 0
    opened_any = False

    try:
        names = sorted(n for n in os.listdir("/dev/input") if n.startswith("event"))
    except OSError:
        return devices, 0, 0, True

    own_name = VIRTUAL_DEV_NAME.decode("ascii")
    for name in names:
        path = os.path.join("/dev/input", name)
        try:
            fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK)
            opened_any = True
            dev_name = _device_name(fd)
            if dev_name == own_name:
                os.close(fd)
                continue
            is_kbd, is_mouse = _classify_fd(fd)
            if is_kbd or (is_mouse and not keyboards_only):
                # Align kernel input_event timestamps with CLOCK_MONOTONIC
                try:
                    fcntl.ioctl(fd, EVIOCSCLOCKID, struct.pack("i", CLOCK_MONOTONIC))
                except OSError:
                    pass
                devices[path] = fd
                if is_kbd:
                    kbd_count += 1
                if is_mouse:
                    mouse_count += 1
            else:
                os.close(fd)
        except PermissionError:
            denied += 1
        except OSError:
            pass

    perm_denied = denied > 0 and not opened_any
    return devices, kbd_count, mouse_count, perm_denied


def close_devices(devices: dict) -> None:
    for fd in devices.values():
        try:
            os.close(fd)
        except OSError:
            pass
    devices.clear()


def check_uinput_access() -> bool:
    uinput_path = os.environ.get("PAITHOSH_UINPUT_DEV", "/dev/uinput")
    return os.path.exists(uinput_path) and os.access(uinput_path, os.R_OK | os.W_OK)


class EventRecorder:
    """Pure recording state machine with microsecond precision (testable without hardware)."""

    def __init__(self, stop_key: int):
        self.stop_key = stop_key
        self.events: list[list[int]] = []  # [t_us, type, code, value]
        self.held_keys: dict[int, int] = {}  # code -> start_us
        self.steps: list[dict] = []
        self.key_count = 0
        self.mouse_click_count = 0
        self.mouse_move_count = 0
        self._pending_rel: dict[int, int] = {}
        self._pending_rel_us: int | None = None
        self.last_us = 0

    def _flush_rel(self) -> None:
        if not self._pending_rel or self._pending_rel_us is None:
            return
        t_us = self._pending_rel_us
        for code, val in self._pending_rel.items():
            if val != 0:
                self.events.append([t_us, EV_REL, code, val])
                if code in (REL_X, REL_Y):
                    self.mouse_move_count += 1
        self._pending_rel.clear()
        self._pending_rel_us = None

    def feed(self, t_us: int, ev_type: int, code: int, value: int) -> bool:
        """Processes one input event at microsecond offset t_us. Returns True if stop_key pressed."""
        t_us = max(0, int(t_us))
        self.last_us = max(self.last_us, t_us)

        if ev_type == EV_KEY:
            if value == 2:
                return False  # Ignore kernel auto-repeat
            if code == self.stop_key:
                if value == 1:
                    self._flush_rel()
                    return True
                return False

            self._flush_rel()
            if value == 1:
                if code not in self.held_keys:
                    self.held_keys[code] = t_us
                    self.events.append([t_us, EV_KEY, code, 1])
                    if code in MOUSE_BUTTONS:
                        self.mouse_click_count += 1
                    else:
                        self.key_count += 1
            elif value == 0:
                start_us = self.held_keys.pop(code, None)
                if start_us is not None:
                    self.events.append([t_us, EV_KEY, code, 0])
                    if len(self.steps) < MAX_SUMMARY_STEPS:
                        self.steps.append({
                            "kind": "mouse" if code in MOUSE_BUTTONS else "key",
                            "label": key_label(code),
                            "code": code,
                            "startMs": start_us // 1000,
                            "holdMs": max(0, (t_us - start_us) // 1000),
                        })
            return False

        if ev_type == EV_REL and code in TRACKED_REL and value != 0:
            if code in (REL_WHEEL, REL_HWHEEL):
                self._flush_rel()
                self.events.append([t_us, EV_REL, code, int(value)])
                if len(self.steps) < MAX_SUMMARY_STEPS:
                    direction = "Scroll Up" if value > 0 else "Scroll Down"
                    if code == REL_HWHEEL:
                        direction = "Scroll Right" if value > 0 else "Scroll Left"
                    self.steps.append({
                        "kind": "mouse",
                        "label": direction,
                        "code": code,
                        "startMs": t_us // 1000,
                        "holdMs": 0,
                    })
                return False

            # Coalesce REL_X/REL_Y within short REL_COALESCE_US window for crisp 1000Hz mice
            if self._pending_rel_us is not None and (t_us - self._pending_rel_us) >= REL_COALESCE_US:
                self._flush_rel()
            if self._pending_rel_us is None:
                self._pending_rel_us = t_us
            self._pending_rel[code] = self._pending_rel.get(code, 0) + int(value)
            return False

        return False

    def finalize(self, end_us: int | None = None) -> dict:
        """Flushes pending relative deltas, releases held keys, and trims trailing idle time."""
        self._flush_rel()
        if self.held_keys:
            final_us = max(self.last_us, int(end_us) if end_us is not None else self.last_us)
            for code, start_us in list(self.held_keys.items()):
                self.events.append([final_us, EV_KEY, code, 0])
                if len(self.steps) < MAX_SUMMARY_STEPS:
                    self.steps.append({
                        "kind": "mouse" if code in MOUSE_BUTTONS else "key",
                        "label": key_label(code),
                        "code": code,
                        "startMs": start_us // 1000,
                        "holdMs": max(0, (final_us - start_us) // 1000),
                    })
            self.held_keys.clear()
        elif self.events:
            # Trim trailing silence after the last recorded action
            final_us = int(self.events[-1][0])
        else:
            final_us = 0
        self.steps.sort(key=lambda s: s["startMs"])
        return {
            "version": 2,
            "durationUs": final_us,
            "durationMs": final_us // 1000,
            "eventCount": len(self.events),
            "keyCount": self.key_count,
            "mouseClickCount": self.mouse_click_count,
            "mouseMoveCount": self.mouse_move_count,
            "steps": self.steps,
            "events": self.events,
        }


class VirtualInputDevice:
    """Zero-dependency Linux /dev/uinput combined keyboard + relative mouse emitter."""

    def __init__(self, dev_path: str | None = None):
        self.dev_path = dev_path or os.environ.get("PAITHOSH_UINPUT_DEV", "/dev/uinput")
        self.fd: int | None = None
        self.held_keys: set[int] = set()

    def open(self) -> None:
        fd = os.open(self.dev_path, os.O_WRONLY | os.O_NONBLOCK)
        try:
            fcntl.ioctl(fd, UI_SET_EVBIT, EV_SYN)
            fcntl.ioctl(fd, UI_SET_EVBIT, EV_KEY)
            fcntl.ioctl(fd, UI_SET_EVBIT, EV_REL)

            for code in range(1, 249):
                fcntl.ioctl(fd, UI_SET_KEYBIT, code)
            for btn in MOUSE_BUTTONS:
                fcntl.ioctl(fd, UI_SET_KEYBIT, btn)
            for rel in TRACKED_REL:
                fcntl.ioctl(fd, UI_SET_RELBIT, rel)

            name_bytes = VIRTUAL_DEV_NAME[:79].ljust(80, b"\x00")
            uidev = struct.pack(
                UINPUT_USER_DEV_FMT,
                name_bytes,
                BUS_USB,
                0x1D6B,
                0x0104,
                1,
                0,
                *([0] * 256),
            )
            os.write(fd, uidev)
            fcntl.ioctl(fd, UI_DEV_CREATE)
            self.fd = fd
        except Exception:
            os.close(fd)
            raise

    def emit_event(self, ev_type: int, code: int, value: int, sync: bool = True) -> None:
        if self.fd is None:
            return
        if ev_type == EV_KEY:
            if value == 1:
                self.held_keys.add(code)
            elif value == 0:
                self.held_keys.discard(code)
        now = time.time()
        sec = int(now)
        usec = int((now - sec) * 1_000_000)
        buf = struct.pack(EVENT_FMT, sec, usec, ev_type, code, int(value))
        if sync:
            buf += struct.pack(EVENT_FMT, sec, usec, EV_SYN, SYN_REPORT, 0)
        os.write(self.fd, buf)

    def release_all_held(self) -> None:
        if self.fd is None or not self.held_keys:
            return
        for code in list(self.held_keys):
            try:
                self.emit_event(EV_KEY, code, 0, sync=True)
            except OSError:
                pass
        self.held_keys.clear()

    def close(self) -> None:
        if self.fd is None:
            return
        try:
            self.release_all_held()
        finally:
            try:
                fcntl.ioctl(self.fd, UI_DEV_DESTROY)
            except OSError:
                pass
            try:
                os.close(self.fd)
            except OSError:
                pass
            self.fd = None


def _stdin_fd() -> int | None:
    try:
        if not sys.stdin.isatty():
            fd = sys.stdin.fileno()
            flags = fcntl.fcntl(fd, fcntl.F_GETFL)
            fcntl.fcntl(fd, fcntl.F_SETFL, flags | os.O_NONBLOCK)
            return fd
    except Exception:
        pass
    return None


def _check_stdin_stop(stdin_fd: int | None) -> bool:
    if stdin_fd is None:
        return False
    try:
        data = os.read(stdin_fd, 256)
        if not data:
            return False
        return b"stop" in data.lower()
    except BlockingIOError:
        return False
    except OSError:
        return False


def _drain_devices_for_stop(devices: dict, stop_key: int) -> bool:
    """Reads pending events from keyboard/input fds; returns True if stop_key pressed."""
    if not devices:
        return False
    fds = list(devices.values())
    try:
        readable, _, _ = select.select(fds, [], [], 0)
    except (OSError, ValueError):
        return False
    for fd in readable:
        while True:
            try:
                raw = os.read(fd, EVENT_SIZE * 16)
            except BlockingIOError:
                break
            except OSError:
                break
            if not raw:
                break
            for off in range(0, len(raw) - (len(raw) % EVENT_SIZE), EVENT_SIZE):
                _, _, ev_type, code, value = struct.unpack_from(EVENT_FMT, raw, off)
                if ev_type == EV_KEY and code == stop_key and value == 1:
                    return True
    return False


def _run_countdown(seconds: int, devices: dict, stop_key: int, stdin_fd: int | None) -> bool:
    """Counts down seconds, listening for stop_key/stdin/SIGTERM. Returns True if completed."""
    global RUNNING
    if seconds <= 0:
        return True
    for rem in range(seconds, 0, -1):
        emit({"type": "countdown", "remaining": rem})
        end_t = time.monotonic() + 1.0
        while RUNNING and time.monotonic() < end_t:
            if _drain_devices_for_stop(devices, stop_key):
                RUNNING = False
                return False
            if stdin_fd is not None:
                try:
                    r, _, _ = select.select([stdin_fd], [], [], 0)
                    if r and _check_stdin_stop(stdin_fd):
                        RUNNING = False
                        return False
                except (OSError, ValueError):
                    pass
            time.sleep(min(0.02, max(0.0, end_t - time.monotonic())))
        if not RUNNING:
            return False
    return True


def atomic_write_json(path: Path, data: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(data, fh, separators=(",", ":"))
    os.replace(tmp, path)


def cmd_probe(_args) -> int:
    devices, kbd_count, mouse_count, evdev_denied = scan_input_devices(keyboards_only=False)
    close_devices(devices)
    uinput_ok = check_uinput_access()
    ok = (not evdev_denied) and uinput_ok
    emit({
        "type": "probe",
        "ok": ok,
        "evdevDenied": evdev_denied,
        "uinputOk": uinput_ok,
        "keyboards": kbd_count,
        "mice": mouse_count,
    })
    return 0


def cmd_record(args) -> int:
    global RUNNING
    stop_key = resolve_stop_key(args.stop_key)
    out_path = Path(args.out).expanduser()
    devices, kbd_count, mouse_count, evdev_denied = scan_input_devices(keyboards_only=False)
    if evdev_denied or not check_uinput_access():
        close_devices(devices)
        emit({"type": "error", "code": "permission_denied", "message": "Input device permission required"})
        return 1

    stdin_fd = _stdin_fd()
    try:
        if not _run_countdown(max(0, int(args.countdown)), devices, stop_key, stdin_fd):
            emit({"type": "cancelled"})
            return 0

        # Drain stale events accumulated during countdown
        _drain_devices_for_stop(devices, -1)

        recorder = EventRecorder(stop_key)
        t0_us = time.monotonic_ns() // 1_000
        last_tick = time.monotonic()
        emit({"type": "recording", "keyboards": kbd_count, "mice": mouse_count})

        while RUNNING:
            watch_fds = list(devices.values())
            if stdin_fd is not None:
                watch_fds.append(stdin_fd)
            try:
                readable, _, _ = select.select(watch_fds, [], [], 0.05)
            except (OSError, ValueError):
                break

            stopped_by_key = False
            for fd in readable:
                if stdin_fd is not None and fd == stdin_fd:
                    if _check_stdin_stop(stdin_fd):
                        RUNNING = False
                        break
                    continue
                while True:
                    try:
                        raw = os.read(fd, EVENT_SIZE * 32)
                    except BlockingIOError:
                        break
                    except OSError:
                        break
                    if not raw:
                        break
                    fallback_us = (time.monotonic_ns() // 1_000) - t0_us
                    for off in range(0, len(raw) - (len(raw) % EVENT_SIZE), EVENT_SIZE):
                        tv_sec, tv_usec, ev_type, code, value = struct.unpack_from(EVENT_FMT, raw, off)
                        ev_us = (tv_sec * 1_000_000 + tv_usec) - t0_us
                        # Use hardware CLOCK_MONOTONIC timestamp when sane; fall back otherwise
                        t_us = ev_us if (0 <= ev_us <= fallback_us + 2_000_000) else fallback_us
                        if recorder.feed(t_us, ev_type, code, value):
                            stopped_by_key = True
                            break
                    if stopped_by_key:
                        break
                if stopped_by_key or not RUNNING:
                    break

            if stopped_by_key:
                break

            now = time.monotonic()
            if now - last_tick >= 0.15:
                last_tick = now
                elapsed_ms = ((time.monotonic_ns() // 1_000) - t0_us) // 1_000
                emit({
                    "type": "tick",
                    "elapsedMs": elapsed_ms,
                    "eventCount": len(recorder.events),
                    "keyCount": recorder.key_count,
                    "mouseClickCount": recorder.mouse_click_count,
                })

        final_us = (time.monotonic_ns() // 1_000) - t0_us
        payload = recorder.finalize(final_us)
        atomic_write_json(out_path, payload)
        emit({
            "type": "saved",
            "path": str(out_path),
            "meta": {
                "durationMs": payload["durationMs"],
                "eventCount": payload["eventCount"],
                "keyCount": payload["keyCount"],
                "mouseClickCount": payload["mouseClickCount"],
                "mouseMoveCount": payload["mouseMoveCount"],
                "stepCount": len(payload["steps"]),
            },
            "steps": payload["steps"],
        })
        return 0
    finally:
        close_devices(devices)


def compute_playback_schedule(events: list, speed: float, version: int = 2) -> list[tuple[int, int, int, int]]:
    """Returns [(target_ns, ev_type, code, value), ...] scaled by speed."""
    spd = max(0.25, min(4.0, float(speed)))
    unit_ns = 1_000 if int(version or 1) >= 2 else 1_000_000
    return [
        (int((int(ev[0]) * unit_ns) / spd), int(ev[1]), int(ev[2]), int(ev[3]))
        for ev in events
        if len(ev) >= 4
    ]


def _wait_until_ns(
    target_abs_ns: int,
    loop_start_ns: int,
    scaled_duration_ns: int,
    loop_idx: int,
    loops: int,
    devices: dict,
    stop_key: int,
    stdin_fd: int | None,
    state: dict,
) -> bool:
    """Hybrid sleep + spin-wait to target_abs_ns (< 0.1ms precision). Returns False if stopped."""
    global RUNNING
    while RUNNING:
        now_ns = time.monotonic_ns()
        rem_ns = target_abs_ns - now_ns
        if rem_ns <= 0:
            return True

        # Only poll stop key every STOP_POLL_INTERVAL_NS so rapid back-to-back keys have zero overhead
        if now_ns - state["last_stop_poll_ns"] >= STOP_POLL_INTERVAL_NS:
            state["last_stop_poll_ns"] = now_ns
            if _drain_devices_for_stop(devices, stop_key) or _check_stdin_stop(stdin_fd):
                RUNNING = False
                return False

        if now_ns - state["last_prog_ns"] >= 100_000_000:
            state["last_prog_ns"] = now_ns
            prog = min(1.0, max(0.0, (now_ns - loop_start_ns) / max(1, scaled_duration_ns)))
            emit({"type": "progress", "loop": loop_idx, "totalLoops": loops, "progress": round(prog, 3)})

        if rem_ns > SPIN_WAIT_THRESHOLD_NS:
            # Sleep leaving ~1.5ms margin for exact spin-wait landing
            sleep_ns = min(8_000_000, rem_ns - 1_500_000)
            if sleep_ns > 0:
                time.sleep(sleep_ns / 1_000_000_000.0)
        else:
            # Tight spin-wait for the final <= 2ms: avoids Linux timer slack overshoot
            while time.monotonic_ns() < target_abs_ns:
                pass
            return True
    return False


def cmd_play(args) -> int:
    global RUNNING
    profile_path = Path(args.profile).expanduser()
    if not profile_path.is_file():
        emit({"type": "error", "code": "not_found", "message": "Profile file not found"})
        return 1

    try:
        with open(profile_path, "r", encoding="utf-8") as fh:
            data = json.load(fh)
    except Exception as exc:
        emit({"type": "error", "code": "invalid_profile", "message": str(exc)})
        return 1

    events = data.get("events") or []
    version = int(data.get("version") or 1)
    duration_us = int(data.get("durationUs") or (int(data.get("durationMs") or 1) * 1000))
    duration_ms = max(1, duration_us // 1000)
    stop_key = resolve_stop_key(args.stop_key)
    loops = max(0, int(args.loops))  # 0 = infinite
    speed = max(0.25, min(4.0, float(args.speed)))
    schedule = compute_playback_schedule(events, speed, version=version)
    scaled_duration_ns = max(1, int((duration_us * 1_000) / speed))

    if not check_uinput_access():
        emit({"type": "error", "code": "permission_denied", "message": "/dev/uinput permission required"})
        return 1

    devices, _, _, evdev_denied = scan_input_devices(keyboards_only=True)
    if evdev_denied:
        close_devices(devices)
        emit({"type": "error", "code": "permission_denied", "message": "/dev/input permission required"})
        return 1

    stdin_fd = _stdin_fd()
    vdev = VirtualInputDevice()
    try:
        vdev.open()
        # Allow compositor/libinput to register the new virtual device before emitting
        time.sleep(0.08)

        if not _run_countdown(max(0, int(args.countdown)), devices, stop_key, stdin_fd):
            emit({"type": "cancelled"})
            return 0

        _drain_devices_for_stop(devices, -1)
        emit({"type": "playing", "loops": loops, "speed": speed, "durationMs": duration_ms})

        loop_idx = 0
        stopped_early = False

        while RUNNING and (loops == 0 or loop_idx < loops):
            loop_idx += 1
            loop_start_ns = time.monotonic_ns()
            wait_state = {"last_stop_poll_ns": loop_start_ns, "last_prog_ns": loop_start_ns}
            emit({"type": "progress", "loop": loop_idx, "totalLoops": loops, "progress": 0.0})

            for target_ns, ev_type, code, value in schedule:
                ok = _wait_until_ns(
                    loop_start_ns + target_ns,
                    loop_start_ns,
                    scaled_duration_ns,
                    loop_idx,
                    loops,
                    devices,
                    stop_key,
                    stdin_fd,
                    wait_state,
                )
                if not ok or not RUNNING:
                    stopped_early = True
                    break
                vdev.emit_event(ev_type, code, value, sync=True)

            # Release any held keys between loops for safety
            vdev.release_all_held()
            if stopped_early or not RUNNING:
                break

            # Wait remaining tail duration of the recording before starting next loop
            ok = _wait_until_ns(
                loop_start_ns + scaled_duration_ns,
                loop_start_ns,
                scaled_duration_ns,
                loop_idx,
                loops,
                devices,
                stop_key,
                stdin_fd,
                wait_state,
            )
            if not ok or not RUNNING:
                stopped_early = True
                break
            emit({"type": "progress", "loop": loop_idx, "totalLoops": loops, "progress": 1.0})

        emit({"type": "stopped" if stopped_early else "finished", "loopsCompleted": loop_idx})
        return 0
    finally:
        vdev.close()
        close_devices(devices)


def cmd_inspect(args) -> int:
    profile_path = Path(args.profile).expanduser()
    if not profile_path.is_file():
        emit({"type": "error", "code": "not_found", "message": "Profile not found"})
        return 1
    try:
        with open(profile_path, "r", encoding="utf-8") as fh:
            data = json.load(fh)
        emit({
            "type": "inspect",
            "durationMs": int(data.get("durationMs") or 0),
            "eventCount": int(data.get("eventCount") or len(data.get("events") or [])),
            "keyCount": int(data.get("keyCount") or 0),
            "mouseClickCount": int(data.get("mouseClickCount") or 0),
            "mouseMoveCount": int(data.get("mouseMoveCount") or 0),
            "steps": data.get("steps") or [],
        })
        return 0
    except Exception as exc:
        emit({"type": "error", "code": "invalid_profile", "message": str(exc)})
        return 1


def cmd_delete(args) -> int:
    profile_path = Path(args.profile).expanduser()
    try:
        if profile_path.is_file():
            profile_path.unlink()
        emit({"type": "deleted", "path": str(profile_path)})
        return 0
    except OSError as exc:
        emit({"type": "error", "code": "delete_failed", "message": str(exc)})
        return 1


def cmd_capture_key(args) -> int:
    global RUNNING
    timeout_sec = max(1.0, min(30.0, float(args.timeout)))
    devices, _, _, evdev_denied = scan_input_devices(keyboards_only=True)
    if evdev_denied:
        close_devices(devices)
        emit({"type": "error", "code": "permission_denied", "message": "Input device permission required"})
        return 1

    stdin_fd = _stdin_fd()
    try:
        _drain_devices_for_stop(devices, -1)
        emit({"type": "listening"})
        deadline = time.monotonic() + timeout_sec
        while RUNNING and time.monotonic() < deadline:
            watch_fds = list(devices.values())
            if stdin_fd is not None:
                watch_fds.append(stdin_fd)
            rem = max(0.01, min(0.08, deadline - time.monotonic()))
            try:
                readable, _, _ = select.select(watch_fds, [], [], rem)
            except (OSError, ValueError):
                break
            for fd in readable:
                if stdin_fd is not None and fd == stdin_fd:
                    if _check_stdin_stop(stdin_fd):
                        emit({"type": "cancelled"})
                        return 0
                    continue
                while True:
                    try:
                        raw = os.read(fd, EVENT_SIZE * 16)
                    except BlockingIOError:
                        break
                    except OSError:
                        break
                    if not raw:
                        break
                    for off in range(0, len(raw) - (len(raw) % EVENT_SIZE), EVENT_SIZE):
                        _, _, ev_type, code, value = struct.unpack_from(EVENT_FMT, raw, off)
                        if ev_type == EV_KEY and value == 1 and 1 <= code <= 248:
                            emit({"type": "captured", "code": code, "label": key_label(code)})
                            return 0
        emit({"type": "cancelled"})
        return 0
    finally:
        close_devices(devices)


def main() -> int:
    signal.signal(signal.SIGTERM, _handle_term)
    signal.signal(signal.SIGINT, _handle_term)

    parser = argparse.ArgumentParser(description="Paithosh Macro evdev/uinput engine")
    sub = parser.add_subparsers(dest="cmd", required=True)

    sub.add_parser("probe")

    p_rec = sub.add_parser("record")
    p_rec.add_argument("--out", required=True)
    p_rec.add_argument("--stop-key", default="F12")
    p_rec.add_argument("--countdown", type=int, default=3)

    p_play = sub.add_parser("play")
    p_play.add_argument("--profile", required=True)
    p_play.add_argument("--stop-key", default="F12")
    p_play.add_argument("--countdown", type=int, default=3)
    p_play.add_argument("--loops", type=int, default=1)
    p_play.add_argument("--speed", type=float, default=1.0)

    p_ins = sub.add_parser("inspect")
    p_ins.add_argument("--profile", required=True)

    p_del = sub.add_parser("delete")
    p_del.add_argument("--profile", required=True)

    p_cap = sub.add_parser("capture-key")
    p_cap.add_argument("--timeout", type=float, default=10.0)

    args = parser.parse_args()
    handlers = {
        "probe": cmd_probe,
        "record": cmd_record,
        "play": cmd_play,
        "inspect": cmd_inspect,
        "delete": cmd_delete,
        "capture-key": cmd_capture_key,
    }
    return handlers[args.cmd](args)


if __name__ == "__main__":
    sys.exit(main())
