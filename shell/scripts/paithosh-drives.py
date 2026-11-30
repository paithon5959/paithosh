#!/usr/bin/env python3
"""Paithosh USB/Disk discovery, mount, and safe-remove helper (stdlib only)."""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys

LSBLK_COLS = "NAME,PATH,TYPE,RM,HOTPLUG,TRAN,SIZE,LABEL,PARTLABEL,PARTTYPE,MOUNTPOINTS,FSTYPE,MODEL,PKNAME"
REMOVABLE_TRANS = {"usb", "mmc", "firewire", "thunderbolt"}
VIRTUAL_TYPES = {"loop", "zram", "ram", "rom"}
SYSTEM_MOUNTS = {"/", "/boot", "/boot/efi", "/efi", "/home", "/var", "/usr", "/nix", "/opt", "[SWAP]"}
SKIP_FSTYPES = {"swap", "squashfs", "crypto_LUKS", "LVM2_member", "linux_raid_member", "BitLocker"}
SKIP_PARTTYPES = {
    "c12a7328-f81f-11d2-ba4b-00a0c93ec93b",  # GPT EFI System Partition
    "0xef",                                  # MBR EFI System Partition
    "e3c9e316-0b5c-4db8-817d-f92df00215ae",  # Microsoft Reserved
    "de94bba4-06d1-4d40-a16a-bfd50179d6ac",  # Windows Recovery
    "21686148-6449-6e6f-744e-656564454649",  # BIOS boot
}


def _clean(val: object) -> str:
    return str(val).strip() if val is not None else ""


def _mountpoint_of(node: dict) -> str:
    mps = node.get("mountpoints")
    if isinstance(mps, list):
        for m in mps:
            s = _clean(m)
            if s:
                return s
    return _clean(node.get("mountpoint"))


def _is_system_mount(mp: str) -> bool:
    if not mp:
        return False
    if mp in SYSTEM_MOUNTS:
        return True
    return mp.startswith(("/boot/", "/var/", "/usr/", "/sys/", "/proc/", "/dev/", "/snap/"))


def parse_blockdevices(data: dict) -> list[dict]:
    drives: list[dict] = []
    devices = data.get("blockdevices") if isinstance(data, dict) else []
    if not isinstance(devices, list):
        return drives

    def walk(node: dict, root_disk: dict) -> None:
        ntype = _clean(node.get("type")).lower()
        if ntype in VIRTUAL_TYPES:
            return
        children = node.get("children") or []
        fstype = _clean(node.get("fstype"))
        mp = _mountpoint_of(node)

        # Recurse into children (partitions, unlocked crypt volumes) first
        if children:
            for ch in children:
                walk(ch, root_disk)
            return

        # Leaf node: must have a mountable filesystem or already be mounted
        if not fstype and not mp:
            return
        if fstype in SKIP_FSTYPES:
            return
        if _clean(node.get("parttype")).lower() in SKIP_PARTTYPES:
            return
        if _is_system_mount(mp):
            return

        tran = (_clean(node.get("tran")) or _clean(root_disk.get("tran"))).lower()
        rm = bool(node.get("rm")) or bool(root_disk.get("rm"))
        hotplug = bool(node.get("hotplug")) or bool(root_disk.get("hotplug"))
        removable = rm or hotplug or (tran in REMOVABLE_TRANS)

        # Skip unmounted partitions on the root OS disk unless removable
        # (non-removable extra disks or mounted secondary partitions still show)
        root_mps = _collect_mounts(root_disk)
        root_is_os_disk = any(_is_system_mount(m) for m in root_mps)
        if root_is_os_disk and not removable and not mp:
            return

        dev_path = _clean(node.get("path")) or ("/dev/" + _clean(node.get("name")))
        parent_dev = _clean(root_disk.get("path")) or dev_path
        model = _clean(root_disk.get("model"))
        label = _clean(node.get("label")) or _clean(node.get("partlabel")) or model or _clean(node.get("name"))
        size = int(node.get("size") or 0)

        drives.append({
            "device": dev_path,
            "parentDevice": parent_dev,
            "name": _clean(node.get("name")),
            "label": label,
            "model": model,
            "fstype": fstype,
            "size": size,
            "mountpoint": mp,
            "mounted": bool(mp),
            "removable": removable,
            "transport": tran,
            "icon": "usb" if (tran == "usb" or removable) else "hard-drive",
        })

    for dev in devices:
        walk(dev, dev)

    drives.sort(key=lambda d: (not d["removable"], not d["mounted"], d["label"].lower(), d["device"]))
    return drives


def _collect_mounts(node: dict) -> list[str]:
    out: list[str] = []
    mp = _mountpoint_of(node)
    if mp:
        out.append(mp)
    for ch in node.get("children") or []:
        out.extend(_collect_mounts(ch))
    return out


def lsblk_json() -> dict:
    res = subprocess.run(
        ["lsblk", "-J", "-b", "-o", LSBLK_COLS],
        capture_output=True, text=True, check=False,
    )
    if res.returncode != 0 or not res.stdout.strip():
        return {"blockdevices": []}
    try:
        return json.loads(res.stdout)
    except json.JSONDecodeError:
        return {"blockdevices": []}


def _friendly_udisks_error(stderr: str, fallback: str) -> tuple[str, bool]:
    txt = (stderr or "").strip()
    low = txt.lower()
    if "target is busy" in low or "device or resource busy" in low or "is currently in use" in low:
        return "Drive is busy — close open files or terminals first", True
    if "not authorized" in low or "authentication" in low:
        return "Permission denied by polkit/udisks2", False
    if "not mounted" in low:
        return "Drive is not mounted", False
    first = txt.splitlines()[0].strip() if txt else fallback
    return first, False


def mount_device(device: str) -> dict:
    if not device.startswith("/dev/"):
        return {"ok": False, "error": "Invalid block device"}
    res = subprocess.run(
        ["udisksctl", "mount", "--no-user-interaction", "-b", device],
        capture_output=True, text=True, check=False,
    )
    if res.returncode == 0:
        m = re.search(r"\bat\s+(.+?)\.?\s*$", res.stdout.strip())
        mp = m.group(1).strip() if m else ""
        if not mp:
            for d in parse_blockdevices(lsblk_json()):
                if d["device"] == device and d["mountpoint"]:
                    mp = d["mountpoint"]
                    break
        return {"ok": True, "device": device, "mountpoint": mp}
    msg, busy = _friendly_udisks_error(res.stderr or res.stdout, "Failed to mount drive")
    return {"ok": False, "device": device, "error": msg, "busy": busy}


def eject_device(device: str, parent_device: str, removable: bool) -> dict:
    if not device.startswith("/dev/"):
        return {"ok": False, "error": "Invalid block device"}

    drives = parse_blockdevices(lsblk_json())
    target_parent = parent_device if parent_device.startswith("/dev/") else device

    # For removable drives, safely unmount every mounted partition on the same physical device before power-off
    if removable:
        to_unmount = [d["device"] for d in drives if d["parentDevice"] == target_parent and d["mounted"]]
    else:
        to_unmount = [d["device"] for d in drives if d["device"] == device and d["mounted"]]

    for dev in to_unmount:
        res = subprocess.run(
            ["udisksctl", "unmount", "--no-user-interaction", "-b", dev],
            capture_output=True, text=True, check=False,
        )
        if res.returncode != 0:
            msg, busy = _friendly_udisks_error(res.stderr or res.stdout, f"Failed to unmount {dev}")
            return {"ok": False, "device": dev, "error": msg, "busy": busy, "poweredOff": False}

    powered_off = False
    if removable:
        res = subprocess.run(
            ["udisksctl", "power-off", "--no-user-interaction", "-b", target_parent],
            capture_output=True, text=True, check=False,
        )
        if res.returncode == 0:
            powered_off = True
        else:
            # Unmount already succeeded; only fail if power-off reports busy
            msg, busy = _friendly_udisks_error(res.stderr or res.stdout, "")
            if busy:
                return {"ok": False, "device": target_parent, "error": msg, "busy": True, "poweredOff": False}

    return {"ok": True, "device": device, "parentDevice": target_parent, "poweredOff": powered_off}


def run_self_test() -> int:
    sample = {
        "blockdevices": [
            {
                "name": "sda", "path": "/dev/sda", "type": "disk", "rm": False, "hotplug": False,
                "tran": "sata", "size": 128000000000, "model": "OS SSD",
                "children": [
                    {"name": "sda1", "path": "/dev/sda1", "type": "part", "size": 500000000,
                     "parttype": "c12a7328-f81f-11d2-ba4b-00a0c93ec93b", "mountpoints": ["/boot/efi"], "fstype": "vfat"},
                    {"name": "sda2", "path": "/dev/sda2", "type": "part", "size": 120000000000,
                     "label": "fedora", "mountpoints": ["/", "/home"], "fstype": "btrfs"},
                    {"name": "sda3", "path": "/dev/sda3", "type": "part", "size": 4000000000,
                     "label": "UnmountedOS", "mountpoints": [None], "fstype": "ext4"},
                ],
            },
            {
                "name": "sdb", "path": "/dev/sdb", "type": "disk", "rm": True, "hotplug": True,
                "tran": "usb", "size": 32000000000, "model": "SanDisk Ultra",
                "children": [
                    {"name": "sdb1", "path": "/dev/sdb1", "type": "part", "size": 31900000000,
                     "label": "WORK_USB", "mountpoints": ["/run/media/u/WORK_USB"], "fstype": "exfat"},
                ],
            },
            {
                "name": "sdc", "path": "/dev/sdc", "type": "disk", "rm": True, "hotplug": True,
                "tran": "usb", "size": 16000000000, "model": "Superfloppy",
                "label": "RAW_USB", "mountpoints": [], "fstype": "vfat",
            },
            {
                "name": "nvme1n1", "path": "/dev/nvme1n1", "type": "disk", "rm": False, "hotplug": False,
                "tran": "nvme", "size": 500000000000, "model": "Data NVMe",
                "children": [
                    {"name": "nvme1n1p1", "path": "/dev/nvme1n1p1", "type": "part", "size": 500000000000,
                     "label": "Games", "mountpoints": ["/mnt/games"], "fstype": "ext4"},
                ],
            },
            {
                "name": "zram0", "path": "/dev/zram0", "type": "zram", "rm": False,
                "size": 8000000000, "mountpoints": ["[SWAP]"], "fstype": "swap",
            },
        ]
    }
    parsed = parse_blockdevices(sample)
    names = [d["name"] for d in parsed]
    assert names == ["sdb1", "sdc", "nvme1n1p1"], f"Unexpected order/filter: {names}"
    assert parsed[0]["icon"] == "usb" and parsed[0]["removable"] is True and parsed[0]["mounted"] is True
    assert parsed[1]["icon"] == "usb" and parsed[1]["mounted"] is False and parsed[1]["parentDevice"] == "/dev/sdc"
    assert parsed[2]["icon"] == "hard-drive" and parsed[2]["removable"] is False and parsed[2]["label"] == "Games"
    msg, busy = _friendly_udisks_error("Error unmounting /dev/sdb1: GDBus.Error: target is busy", "fail")
    assert busy is True and "busy" in msg.lower()
    print("SELF-TEST PASSED")
    return 0


def main() -> int:
    p = argparse.ArgumentParser(description="Paithosh USB/Disk helper")
    p.add_argument("--self-test", action="store_true")
    sub = p.add_subparsers(dest="cmd")
    sub.add_parser("list")
    pm = sub.add_parser("mount")
    pm.add_argument("device")
    pe = sub.add_parser("eject")
    pe.add_argument("device")
    pe.add_argument("--parent", default="")
    pe.add_argument("--removable", action="store_true")

    args = p.parse_args()
    if args.self_test:
        return run_self_test()
    if args.cmd == "list":
        print(json.dumps(parse_blockdevices(lsblk_json()), separators=(",", ":")))
        return 0
    if args.cmd == "mount":
        res = mount_device(args.device)
        print(json.dumps(res, separators=(",", ":")))
        return 0 if res.get("ok") else 1
    if args.cmd == "eject":
        res = eject_device(args.device, args.parent, args.removable)
        print(json.dumps(res, separators=(",", ":")))
        return 0 if res.get("ok") else 1
    p.print_help()
    return 1


if __name__ == "__main__":
    sys.exit(main())
