use std::process::Command;

use serde::Serialize;
use serde_json::{Value, json};

const LSBLK_COLS: &str =
    "NAME,PATH,TYPE,RM,HOTPLUG,TRAN,SIZE,LABEL,PARTLABEL,PARTTYPE,MOUNTPOINTS,FSTYPE,MODEL,PKNAME";
const REMOVABLE_TRANS: &[&str] = &["usb", "mmc", "firewire", "thunderbolt"];
const VIRTUAL_TYPES: &[&str] = &["loop", "zram", "ram", "rom"];
const SYSTEM_MOUNTS: &[&str] = &[
    "/", "/boot", "/boot/efi", "/efi", "/home", "/var", "/usr", "/nix", "/opt", "[SWAP]",
];
const SKIP_FSTYPES: &[&str] = &[
    "swap",
    "squashfs",
    "crypto_LUKS",
    "LVM2_member",
    "linux_raid_member",
    "BitLocker",
];
const SKIP_PARTTYPES: &[&str] = &[
    "c12a7328-f81f-11d2-ba4b-00a0c93ec93b",
    "0xef",
    "e3c9e316-0b5c-4db8-817d-f92df00215ae",
    "de94bba4-06d1-4d40-a16a-bfd50179d6ac",
    "21686148-6449-6e6f-744e-656564454649",
];

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct DriveInfo {
    device: String,
    parent_device: String,
    name: String,
    label: String,
    model: String,
    fstype: String,
    size: i64,
    mountpoint: String,
    mounted: bool,
    removable: bool,
    transport: String,
    icon: &'static str,
}

fn clean(val: Option<&Value>) -> String {
    match val {
        None | Some(Value::Null) => String::new(),
        Some(Value::String(s)) => s.trim().to_string(),
        Some(Value::Bool(b)) => if *b { "True" } else { "False" }.to_string(),
        Some(other) => other.to_string().trim().to_string(),
    }
}

fn json_bool(val: Option<&Value>) -> bool {
    match val {
        None | Some(Value::Null) => false,
        Some(Value::Bool(b)) => *b,
        Some(Value::Number(n)) => n.as_f64().unwrap_or(0.0) != 0.0,
        Some(Value::String(s)) => !s.is_empty(),
        Some(Value::Array(a)) => !a.is_empty(),
        Some(Value::Object(o)) => !o.is_empty(),
    }
}

fn json_int(val: Option<&Value>) -> i64 {
    match val {
        None | Some(Value::Null) => 0,
        Some(Value::Number(n)) => n.as_i64().unwrap_or_else(|| n.as_f64().unwrap_or(0.0) as i64),
        Some(Value::String(s)) => s.trim().parse::<i64>().unwrap_or(0),
        Some(Value::Bool(b)) => i64::from(*b),
        _ => 0,
    }
}

fn mountpoint_of(node: &Value) -> String {
    if let Some(mps) = node.get("mountpoints").and_then(|v| v.as_array()) {
        for m in mps {
            let s = clean(Some(m));
            if !s.is_empty() {
                return s;
            }
        }
    }
    clean(node.get("mountpoint"))
}

fn is_system_mount(mp: &str) -> bool {
    if mp.is_empty() {
        return false;
    }
    if SYSTEM_MOUNTS.contains(&mp) {
        return true;
    }
    mp.starts_with("/boot/")
        || mp.starts_with("/var/")
        || mp.starts_with("/usr/")
        || mp.starts_with("/sys/")
        || mp.starts_with("/proc/")
        || mp.starts_with("/dev/")
        || mp.starts_with("/snap/")
}

fn collect_mounts(node: &Value) -> Vec<String> {
    let mut out = Vec::new();
    let mp = mountpoint_of(node);
    if !mp.is_empty() {
        out.push(mp);
    }
    if let Some(children) = node.get("children").and_then(|v| v.as_array()) {
        for ch in children {
            out.extend(collect_mounts(ch));
        }
    }
    out
}

fn walk_device(node: &Value, root_disk: &Value, drives: &mut Vec<DriveInfo>) {
    let ntype = clean(node.get("type")).to_lowercase();
    if VIRTUAL_TYPES.contains(&ntype.as_str()) {
        return;
    }
    if let Some(children) = node.get("children").and_then(|v| v.as_array())
        && !children.is_empty()
    {
        for ch in children {
            walk_device(ch, root_disk, drives);
        }
        return;
    }

    let fstype = clean(node.get("fstype"));
    let mp = mountpoint_of(node);
    if fstype.is_empty() && mp.is_empty() {
        return;
    }
    if SKIP_FSTYPES.contains(&fstype.as_str()) {
        return;
    }
    let parttype = clean(node.get("parttype")).to_lowercase();
    if SKIP_PARTTYPES.contains(&parttype.as_str()) {
        return;
    }
    if is_system_mount(&mp) {
        return;
    }

    let tran = {
        let t = clean(node.get("tran"));
        if t.is_empty() {
            clean(root_disk.get("tran")).to_lowercase()
        } else {
            t.to_lowercase()
        }
    };
    let rm = json_bool(node.get("rm")) || json_bool(root_disk.get("rm"));
    let hotplug = json_bool(node.get("hotplug")) || json_bool(root_disk.get("hotplug"));
    let removable = rm || hotplug || REMOVABLE_TRANS.contains(&tran.as_str());

    let root_mps = collect_mounts(root_disk);
    let root_is_os_disk = root_mps.iter().any(|m| is_system_mount(m));
    if root_is_os_disk && !removable && mp.is_empty() {
        return;
    }

    let name = clean(node.get("name"));
    let dev_path = {
        let p = clean(node.get("path"));
        if p.is_empty() { format!("/dev/{name}") } else { p }
    };
    let parent_dev = {
        let p = clean(root_disk.get("path"));
        if p.is_empty() { dev_path.clone() } else { p }
    };
    let model = clean(root_disk.get("model"));
    let label = {
        let l1 = clean(node.get("label"));
        if !l1.is_empty() {
            l1
        } else {
            let l2 = clean(node.get("partlabel"));
            if !l2.is_empty() {
                l2
            } else if !model.is_empty() {
                model.clone()
            } else {
                name.clone()
            }
        }
    };
    let size = json_int(node.get("size"));
    let mounted = !mp.is_empty();
    let icon = if tran == "usb" || removable {
        "usb"
    } else {
        "hard-drive"
    };

    drives.push(DriveInfo {
        device: dev_path,
        parent_device: parent_dev,
        name,
        label,
        model,
        fstype,
        size,
        mountpoint: mp,
        mounted,
        removable,
        transport: tran,
        icon,
    });
}

fn parse_blockdevices(data: &Value) -> Vec<DriveInfo> {
    let mut drives = Vec::new();
    let Some(devices) = data.get("blockdevices").and_then(|v| v.as_array()) else {
        return drives;
    };
    for dev in devices {
        walk_device(dev, dev, &mut drives);
    }
    drives.sort_by(|a, b| {
        (!a.removable, !a.mounted, a.label.to_lowercase(), &a.device).cmp(&(
            !b.removable,
            !b.mounted,
            b.label.to_lowercase(),
            &b.device,
        ))
    });
    drives
}

fn lsblk_json() -> Value {
    let Ok(out) = Command::new("lsblk").args(["-J", "-b", "-o", LSBLK_COLS]).output() else {
        return json!({ "blockdevices": [] });
    };
    if !out.status.success() {
        return json!({ "blockdevices": [] });
    }
    let text = String::from_utf8_lossy(&out.stdout);
    if text.trim().is_empty() {
        return json!({ "blockdevices": [] });
    }
    serde_json::from_str(&text).unwrap_or_else(|_| json!({ "blockdevices": [] }))
}

fn friendly_udisks_error(stderr: &str, fallback: &str) -> (String, bool) {
    let txt = stderr.trim();
    let low = txt.to_lowercase();
    if low.contains("target is busy")
        || low.contains("device or resource busy")
        || low.contains("is currently in use")
    {
        return (
            "Drive is busy \u{2014} close open files or terminals first".to_string(),
            true,
        );
    }
    if low.contains("not authorized") || low.contains("authentication") {
        return ("Permission denied by polkit/udisks2".to_string(), false);
    }
    if low.contains("not mounted") {
        return ("Drive is not mounted".to_string(), false);
    }
    let first = txt.lines().next().map(|l| l.trim()).unwrap_or("");
    let msg = if first.is_empty() { fallback } else { first };
    (msg.to_string(), false)
}

fn parse_udisks_mountpoint(stdout: &str) -> String {
    let trimmed = stdout.trim();
    let bytes = trimmed.as_bytes();
    for i in 0..bytes.len().saturating_sub(2) {
        if &bytes[i..i + 2] == b"at"
            && (i == 0 || (!bytes[i - 1].is_ascii_alphanumeric() && bytes[i - 1] != b'_'))
            && bytes[i + 2].is_ascii_whitespace()
        {
            let rest = trimmed[i + 2..].trim();
            let mp = rest.strip_suffix('.').unwrap_or(rest).trim();
            if !mp.is_empty() {
                return mp.to_string();
            }
        }
    }
    String::new()
}

fn mount_device(device: &str) -> (Value, bool) {
    if !device.starts_with("/dev/") {
        return (json!({"ok": false, "error": "Invalid block device"}), false);
    }
    let out = match Command::new("udisksctl")
        .args(["mount", "--no-user-interaction", "-b", device])
        .output()
    {
        Ok(o) => o,
        Err(e) => {
            return (
                json!({"ok": false, "device": device, "error": e.to_string(), "busy": false}),
                false,
            );
        }
    };
    let stdout = String::from_utf8_lossy(&out.stdout);
    let stderr = String::from_utf8_lossy(&out.stderr);
    if out.status.success() {
        let mut mp = parse_udisks_mountpoint(&stdout);
        if mp.is_empty() {
            for d in parse_blockdevices(&lsblk_json()) {
                if d.device == device && !d.mountpoint.is_empty() {
                    mp = d.mountpoint;
                    break;
                }
            }
        }
        return (json!({"ok": true, "device": device, "mountpoint": mp}), true);
    }
    let err_src = if !stderr.is_empty() {
        stderr.as_ref()
    } else {
        stdout.as_ref()
    };
    let (msg, busy) = friendly_udisks_error(err_src, "Failed to mount drive");
    (
        json!({"ok": false, "device": device, "error": msg, "busy": busy}),
        false,
    )
}

fn eject_device(device: &str, parent_device: &str, removable: bool) -> (Value, bool) {
    if !device.starts_with("/dev/") {
        return (json!({"ok": false, "error": "Invalid block device"}), false);
    }
    let drives = parse_blockdevices(&lsblk_json());
    let target_parent = if parent_device.starts_with("/dev/") {
        parent_device
    } else {
        device
    };

    let to_unmount: Vec<String> = if removable {
        drives
            .into_iter()
            .filter(|d| d.parent_device == target_parent && d.mounted)
            .map(|d| d.device)
            .collect()
    } else {
        drives
            .into_iter()
            .filter(|d| d.device == device && d.mounted)
            .map(|d| d.device)
            .collect()
    };

    for dev in to_unmount {
        let out = match Command::new("udisksctl")
            .args(["unmount", "--no-user-interaction", "-b", &dev])
            .output()
        {
            Ok(o) => o,
            Err(e) => {
                return (
                    json!({"ok": false, "device": dev, "error": e.to_string(), "busy": false, "poweredOff": false}),
                    false,
                );
            }
        };
        if !out.status.success() {
            let stdout = String::from_utf8_lossy(&out.stdout);
            let stderr = String::from_utf8_lossy(&out.stderr);
            let err_src = if !stderr.is_empty() {
                stderr.as_ref()
            } else {
                stdout.as_ref()
            };
            let fallback = format!("Failed to unmount {dev}");
            let (msg, busy) = friendly_udisks_error(err_src, &fallback);
            return (
                json!({"ok": false, "device": dev, "error": msg, "busy": busy, "poweredOff": false}),
                false,
            );
        }
    }

    let mut powered_off = false;
    if removable
        && let Ok(out) = Command::new("udisksctl")
            .args(["power-off", "--no-user-interaction", "-b", target_parent])
            .output()
    {
        if out.status.success() {
            powered_off = true;
        } else {
            let stdout = String::from_utf8_lossy(&out.stdout);
            let stderr = String::from_utf8_lossy(&out.stderr);
            let err_src = if !stderr.is_empty() {
                stderr.as_ref()
            } else {
                stdout.as_ref()
            };
            let (msg, busy) = friendly_udisks_error(err_src, "");
            if busy {
                return (
                    json!({"ok": false, "device": target_parent, "error": msg, "busy": true, "poweredOff": false}),
                    false,
                );
            }
        }
    }

    (
        json!({"ok": true, "device": device, "parentDevice": target_parent, "poweredOff": powered_off}),
        true,
    )
}

fn run_self_test() -> i32 {
    let sample = json!({
        "blockdevices": [
            {
                "name": "sda", "path": "/dev/sda", "type": "disk", "rm": false, "hotplug": false,
                "tran": "sata", "size": 128000000000i64, "model": "OS SSD",
                "children": [
                    {"name": "sda1", "path": "/dev/sda1", "type": "part", "size": 500000000i64,
                     "parttype": "c12a7328-f81f-11d2-ba4b-00a0c93ec93b", "mountpoints": ["/boot/efi"], "fstype": "vfat"},
                    {"name": "sda2", "path": "/dev/sda2", "type": "part", "size": 120000000000i64,
                     "label": "fedora", "mountpoints": ["/", "/home"], "fstype": "btrfs"},
                    {"name": "sda3", "path": "/dev/sda3", "type": "part", "size": 4000000000i64,
                     "label": "UnmountedOS", "mountpoints": [null], "fstype": "ext4"},
                ],
            },
            {
                "name": "sdb", "path": "/dev/sdb", "type": "disk", "rm": true, "hotplug": true,
                "tran": "usb", "size": 32000000000i64, "model": "SanDisk Ultra",
                "children": [
                    {"name": "sdb1", "path": "/dev/sdb1", "type": "part", "size": 31900000000i64,
                     "label": "WORK_USB", "mountpoints": ["/run/media/u/WORK_USB"], "fstype": "exfat"},
                ],
            },
            {
                "name": "sdc", "path": "/dev/sdc", "type": "disk", "rm": true, "hotplug": true,
                "tran": "usb", "size": 16000000000i64, "model": "Superfloppy",
                "label": "RAW_USB", "mountpoints": [], "fstype": "vfat",
            },
            {
                "name": "nvme1n1", "path": "/dev/nvme1n1", "type": "disk", "rm": false, "hotplug": false,
                "tran": "nvme", "size": 500000000000i64, "model": "Data NVMe",
                "children": [
                    {"name": "nvme1n1p1", "path": "/dev/nvme1n1p1", "type": "part", "size": 500000000000i64,
                     "label": "Games", "mountpoints": ["/mnt/games"], "fstype": "ext4"},
                ],
            },
            {
                "name": "zram0", "path": "/dev/zram0", "type": "zram", "rm": false,
                "size": 8000000000i64, "mountpoints": ["[SWAP]"], "fstype": "swap",
            },
        ]
    });
    let parsed = parse_blockdevices(&sample);
    let names: Vec<&str> = parsed.iter().map(|d| d.name.as_str()).collect();
    assert_eq!(names, vec!["sdb1", "sdc", "nvme1n1p1"]);
    assert!(parsed[0].icon == "usb" && parsed[0].removable && parsed[0].mounted);
    assert!(parsed[1].icon == "usb" && !parsed[1].mounted && parsed[1].parent_device == "/dev/sdc");
    assert!(parsed[2].icon == "hard-drive" && !parsed[2].removable && parsed[2].label == "Games");
    let (msg, busy) = friendly_udisks_error("Error unmounting /dev/sdb1: GDBus.Error: target is busy", "fail");
    assert!(busy && msg.to_lowercase().contains("busy"));
    assert_eq!(parse_udisks_mountpoint("Mounted /dev/sdb1 at /run/media/u/My Drive."), "/run/media/u/My Drive");
    assert_eq!(parse_udisks_mountpoint("Mounted /dev/data at /mnt/data"), "/mnt/data");
    println!("SELF-TEST PASSED");
    0
}

pub fn run(args: &[String]) -> i32 {
    if args.iter().any(|a| a == "--self-test") {
        return run_self_test();
    }
    if args.is_empty() {
        return 1;
    }
    match args[0].as_str() {
        "list" => {
            let drives = parse_blockdevices(&lsblk_json());
            println!("{}", serde_json::to_string(&drives).unwrap_or_else(|_| "[]".to_string()));
            0
        }
        "mount" => {
            if args.len() < 2 {
                return 2;
            }
            let (res, ok) = mount_device(&args[1]);
            println!("{}", serde_json::to_string(&res).unwrap());
            if ok { 0 } else { 1 }
        }
        "eject" => {
            if args.len() < 2 {
                return 2;
            }
            let device = &args[1];
            let mut parent = String::new();
            let mut removable = false;
            let mut i = 2;
            while i < args.len() {
                match args[i].as_str() {
                    "--parent" if i + 1 < args.len() => {
                        parent = args[i + 1].clone();
                        i += 2;
                    }
                    "--removable" => {
                        removable = true;
                        i += 1;
                    }
                    _ => return 2,
                }
            }
            let (res, ok) = eject_device(device, &parent, removable);
            println!("{}", serde_json::to_string(&res).unwrap());
            if ok { 0 } else { 1 }
        }
        _ => 2,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn drives_self_test() {
        assert_eq!(run_self_test(), 0);
    }
}
