#!/usr/bin/env python3
"""Lightweight evdev keyboard monitor for the Paithosh KeyShow module (stdlib-only)."""

import fcntl
import json
import os
import select
import signal
import struct
import sys
import time

EV_KEY = 0x01
KEY_A = 30
KEY_ENTER = 28
KEY_SPACE = 57

# struct input_event on 64-bit Linux: timeval (ll) + type (H) + code (H) + value (i) = 24 bytes
EVENT_FMT = "llHHi"
EVENT_SIZE = struct.calcsize(EVENT_FMT)

RUNNING = True


def _handle_term(_signum, _frame):
    global RUNNING
    RUNNING = False


def _eviocgbit(ev: int, length: int) -> int:
    return (2 << 30) | (length << 16) | (ord("E") << 8) | (0x20 + ev)


def _bit_is_set(buf: bytes, bit: int) -> bool:
    idx = bit // 8
    return idx < len(buf) and (buf[idx] & (1 << (bit % 8))) != 0


def _is_keyboard_fd(fd: int) -> bool:
    try:
        ev_bits = bytearray(4)
        fcntl.ioctl(fd, _eviocgbit(0, 4), ev_bits)
        if not _bit_is_set(ev_bits, EV_KEY):
            return False
        key_bits = bytearray(96)
        fcntl.ioctl(fd, _eviocgbit(1, 96), key_bits)
        return (
            _bit_is_set(key_bits, KEY_A)
            and _bit_is_set(key_bits, KEY_ENTER)
            and _bit_is_set(key_bits, KEY_SPACE)
        )
    except OSError:
        return False


def _emit(payload: dict) -> None:
    sys.stdout.write(json.dumps(payload, separators=(",", ":")) + "\n")
    sys.stdout.flush()


def _read_capslock_led() -> bool:
    try:
        for name in os.listdir("/sys/class/leds"):
            if name.endswith("::capslock"):
                p = os.path.join("/sys/class/leds", name, "brightness")
                with open(p, "r", encoding="utf-8") as fh:
                    if fh.read().strip() == "1":
                        return True
    except OSError:
        pass
    return False


def _scan_keyboards():
    devices = {}
    denied = 0
    opened_any = False
    try:
        names = sorted(n for n in os.listdir("/dev/input") if n.startswith("event"))
    except OSError:
        return devices, False

    for name in names:
        path = os.path.join("/dev/input", name)
        try:
            fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK)
            opened_any = True
            if _is_keyboard_fd(fd):
                devices[path] = fd
            else:
                os.close(fd)
        except PermissionError:
            denied += 1
        except OSError:
            pass

    return devices, (denied > 0 and not opened_any)


LETTERS = {
    16: "q", 17: "w", 18: "e", 19: "r", 20: "t", 21: "y", 22: "u", 23: "i", 24: "o", 25: "p",
    30: "a", 31: "s", 32: "d", 33: "f", 34: "g", 35: "h", 36: "j", 37: "k", 38: "l",
    44: "z", 45: "x", 46: "c", 47: "v", 48: "b", 49: "n", 50: "m",
}

PUNCT = {
    2: ("1", "!"), 3: ("2", "@"), 4: ("3", "#"), 5: ("4", "$"), 6: ("5", "%"),
    7: ("6", "^"), 8: ("7", "&"), 9: ("8", "*"), 10: ("9", "("), 11: ("0", ")"),
    12: ("-", "_"), 13: ("=", "+"), 26: ("[", "{"), 27: ("]", "}"), 39: (";", ":"),
    40: ("'", '"'), 41: ("`", "~"), 43: ("\\", "|"), 51: (",", "<"), 52: (".", ">"),
    53: ("/", "?"),
}

MODS = {29: "Ctrl", 97: "Ctrl", 42: "Shift", 54: "Shift", 56: "Alt", 100: "Alt", 125: "Super", 126: "Super"}

SPECIALS = {
    1: "Esc", 14: "Bksp", 15: "Tab", 28: "Enter", 96: "Enter", 57: "Space", 58: "Caps",
    59: "F1", 60: "F2", 61: "F3", 62: "F4", 63: "F5", 64: "F6",
    65: "F7", 66: "F8", 67: "F9", 68: "F10", 87: "F11", 88: "F12",
    99: "PrtSc", 102: "Home", 103: "Up", 104: "PgUp", 105: "Left", 106: "Right",
    107: "End", 108: "Down", 109: "PgDn", 110: "Ins", 111: "Del",
    113: "Mute", 114: "Vol-", 115: "Vol+",
}


def map_keycode(code: int, shifted: bool, capslock: bool):
    if code in LETTERS:
        ch = LETTERS[code]
        return (ch.upper() if (shifted ^ capslock) else ch, False, False)
    if code in PUNCT:
        lo, hi = PUNCT[code]
        return (hi if shifted else lo, False, False)
    if code in MODS:
        return (MODS[code], True, True)
    if code in SPECIALS:
        return (SPECIALS[code], True, False)
    return None


def main() -> int:
    show_modifiers = True
    for arg in sys.argv[1:]:
        if arg in ("-h", "--help"):
            print("paithosh-keyshow.py — KeyShow evdev keyboard monitor [--no-modifiers]")
            return 0
        if arg == "--no-modifiers":
            show_modifiers = False
        else:
            sys.stderr.write(f"paithosh-keyshow.py: unknown argument '{arg}'\n")
            return 2

    signal.signal(signal.SIGTERM, _handle_term)
    signal.signal(signal.SIGINT, _handle_term)

    devices, perm_denied = _scan_keyboards()
    if perm_denied:
        _emit({
            "type": "error",
            "code": "permission_denied",
            "message": "Permission denied reading /dev/input/event*. Add user to 'input' group.",
        })
        return 1

    _emit({"type": "ready", "devices": len(devices)})

    shift_left = False
    shift_right = False
    capslock = _read_capslock_led()
    last_rescan = time.monotonic()

    try:
        while RUNNING:
            now = time.monotonic()
            if now - last_rescan >= 2.0:
                last_rescan = now
                fresh, _ = _scan_keyboards()
                if set(fresh.keys()) != set(devices.keys()):
                    for fd in devices.values():
                        try:
                            os.close(fd)
                        except OSError:
                            pass
                    devices = fresh
                    _emit({"type": "ready", "devices": len(devices)})
                else:
                    for fd in fresh.values():
                        try:
                            os.close(fd)
                        except OSError:
                            pass

            if not devices:
                time.sleep(0.25)
                continue

            fds = list(devices.values())
            try:
                ready, _, _ = select.select(fds, [], [], 0.25)
            except (OSError, ValueError):
                continue

            for fd in ready:
                while True:
                    try:
                        data = os.read(fd, EVENT_SIZE * 32)
                    except BlockingIOError:
                        break
                    except OSError:
                        break
                    if not data or len(data) < EVENT_SIZE:
                        break
                    for off in range(0, len(data) - EVENT_SIZE + 1, EVENT_SIZE):
                        _, _, ev_type, code, value = struct.unpack_from(EVENT_FMT, data, off)
                        if ev_type != EV_KEY:
                            continue
                        if code == 42:
                            shift_left = value != 0
                        elif code == 54:
                            shift_right = value != 0
                        elif code == 58 and value == 1:
                            capslock = not capslock

                        if value in (1, 2):
                            mapped = map_keycode(code, shift_left or shift_right, capslock)
                            if mapped is None:
                                continue
                            label, special, is_mod = mapped
                            if is_mod and (not show_modifiers or value == 2):
                                continue
                            _emit({
                                "type": "key",
                                "code": code,
                                "label": label,
                                "special": special,
                            })
    finally:
        for fd in devices.values():
            try:
                os.close(fd)
            except OSError:
                pass

    return 0


if __name__ == "__main__":
    sys.exit(main())
