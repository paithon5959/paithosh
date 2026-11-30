use std::fs;
use std::io::{self, Write};
use std::os::unix::process::CommandExt;
use std::path::Path;
use std::process::{Command, Stdio};
use std::thread;
use std::time::Duration;

use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

const INTERNAL_MIMES: &[&str] = &[
    "TARGETS",
    "TIMESTAMP",
    "MULTIPLE",
    "SAVE_TARGETS",
    "DELETE",
    "INSERT_PROPERTY",
    "INSERT_SELECTION",
];

#[derive(Debug, Clone, Serialize, Deserialize)]
struct ManifestItem {
    file: String,
    mime: String,
    sha256: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
struct Manifest {
    items: Vec<ManifestItem>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    skip_once_sha256: Option<String>,
}

fn sha256_hex(data: &[u8]) -> String {
    let mut h = Sha256::new();
    h.update(data);
    let digest = h.finalize();
    digest.iter().map(|b| format!("{b:02x}")).collect()
}

fn shlex_quote(s: &str) -> String {
    if s.is_empty() {
        return "''".to_string();
    }
    let safe = s.bytes().all(|b| {
        b.is_ascii_alphanumeric() || matches!(b, b'_' | b'@' | b'%' | b'+' | b'=' | b':' | b',' | b'.' | b'/' | b'-')
    });
    if safe {
        s.to_string()
    } else {
        format!("'{}'", s.replace('\'', "'\"'\"'"))
    }
}

fn run_cmd(cmd: &[&str], input_bytes: Option<&[u8]>, detach: bool) -> (i32, Vec<u8>) {
    let Some((prog, rest)) = cmd.split_first() else {
        return (1, Vec::new());
    };
    if detach {
        let mut command = Command::new(prog);
        command
            .args(rest)
            .stdin(if input_bytes.is_some() {
                Stdio::piped()
            } else {
                Stdio::null()
            })
            .stdout(Stdio::null())
            .stderr(Stdio::null());
        unsafe {
            command.pre_exec(|| {
                libc::setsid();
                Ok(())
            });
        }
        if let Ok(mut child) = command.spawn() {
            if let (Some(bytes), Some(mut stdin)) = (input_bytes, child.stdin.take()) {
                let _ = stdin.write_all(bytes);
                let _ = stdin.flush();
            }
            return (0, Vec::new());
        }
        return (1, Vec::new());
    }

    let mut command = Command::new(prog);
    command
        .args(rest)
        .stdin(if input_bytes.is_some() {
            Stdio::piped()
        } else {
            Stdio::null()
        })
        .stdout(Stdio::piped())
        .stderr(Stdio::null());

    let Ok(mut child) = command.spawn() else {
        return (127, Vec::new());
    };
    if let (Some(bytes), Some(mut stdin)) = (input_bytes, child.stdin.take()) {
        let _ = stdin.write_all(bytes);
    }
    match child.wait_with_output() {
        Ok(out) => (out.status.code().unwrap_or(1), out.stdout),
        Err(_) => (1, Vec::new()),
    }
}

pub fn pick_mime<'a>(mime_list: impl IntoIterator<Item = &'a str>) -> String {
    let mut cleaned: Vec<&str> = Vec::new();
    for raw in mime_list {
        let m = raw.trim();
        if !m.is_empty() && !INTERNAL_MIMES.contains(&m) {
            cleaned.push(m);
        }
    }
    if cleaned.is_empty() {
        return String::new();
    }
    if cleaned.contains(&"text/uri-list") {
        return "text/uri-list".to_string();
    }
    if cleaned.contains(&"image/png") {
        return "image/png".to_string();
    }
    for &m in &cleaned {
        if m.starts_with("image/") {
            return m.to_string();
        }
    }
    if cleaned.contains(&"text/plain;charset=utf-8") {
        return "text/plain;charset=utf-8".to_string();
    }
    if cleaned.contains(&"text/plain") {
        return "text/plain".to_string();
    }
    cleaned[0].to_string()
}

pub fn detect_mime_from_bytes(data: &[u8]) -> &'static str {
    if data.is_empty() {
        return "";
    }
    if data.starts_with(b"\x89PNG\r\n\x1a\n") {
        return "image/png";
    }
    if data.starts_with(b"\xff\xd8\xff") {
        return "image/jpeg";
    }
    if data.len() >= 12 && &data[..4] == b"RIFF" && &data[8..12] == b"WEBP" {
        return "image/webp";
    }
    if data.starts_with(b"GIF87a") || data.starts_with(b"GIF89a") {
        return "image/gif";
    }
    match std::str::from_utf8(data) {
        Ok(txt) => {
            let trimmed = txt.trim();
            if !trimmed.is_empty() {
                let lines: Vec<&str> = trimmed
                    .lines()
                    .map(|l| l.trim())
                    .filter(|l| !l.is_empty())
                    .collect();
                if !lines.is_empty() && lines.iter().all(|l| l.starts_with("file://")) {
                    return "text/uri-list";
                }
            }
            "text/plain;charset=utf-8"
        }
        Err(_) => "application/octet-stream",
    }
}

fn load_manifest(session_dir: &Path) -> Manifest {
    let path = session_dir.join("manifest.json");
    let Ok(raw) = fs::read_to_string(&path) else {
        return Manifest::default();
    };
    serde_json::from_str::<Manifest>(&raw).unwrap_or_default()
}

fn save_manifest(session_dir: &Path, manifest: &Manifest) -> io::Result<()> {
    fs::create_dir_all(session_dir)?;
    let tmp = session_dir.join("manifest.json.tmp");
    let json = serde_json::to_string(manifest)?;
    fs::write(&tmp, json.as_bytes())?;
    fs::rename(&tmp, session_dir.join("manifest.json"))?;
    Ok(())
}

fn init_session(session_dir: &Path, skip_once_payload: Option<&[u8]>) -> i32 {
    let _ = fs::remove_dir_all(session_dir);
    let _ = fs::create_dir_all(session_dir.join("items"));
    let manifest = Manifest {
        items: Vec::new(),
        skip_once_sha256: skip_once_payload.filter(|d| !d.is_empty()).map(sha256_hex),
    };
    let _ = save_manifest(session_dir, &manifest);
    0
}

fn append_item(session_dir: &Path, mime: &str, payload: &[u8]) -> usize {
    if mime.is_empty() || payload.is_empty() {
        return load_manifest(session_dir).items.len();
    }
    let items_dir = session_dir.join("items");
    let _ = fs::create_dir_all(&items_dir);
    let mut manifest = load_manifest(session_dir);
    let digest = sha256_hex(payload);

    if let Some(skip_once) = manifest.skip_once_sha256.take()
        && !skip_once.is_empty()
    {
        let _ = save_manifest(session_dir, &manifest);
        if skip_once == digest {
            return manifest.items.len();
        }
    }

    if let Some(last) = manifest.items.last()
        && last.sha256 == digest
        && last.mime == mime
    {
        return manifest.items.len();
    }

    let idx = manifest.items.len() + 1;
    let fname = format!("{idx:04}.bin");
    let _ = fs::write(items_dir.join(&fname), payload);
    manifest.items.push(ManifestItem {
        file: fname,
        mime: mime.to_string(),
        sha256: digest,
    });
    let _ = save_manifest(session_dir, &manifest);
    manifest.items.len()
}

fn read_current_clipboard() -> (String, Vec<u8>) {
    let (rc, raw_types) = run_cmd(&["wl-paste", "--list-types"], None, false);
    if rc != 0 || raw_types.is_empty() {
        return (String::new(), Vec::new());
    }
    let text = String::from_utf8_lossy(&raw_types);
    let mime = pick_mime(text.lines());
    if mime.is_empty() {
        return (String::new(), Vec::new());
    }
    let (rc2, payload) = run_cmd(&["wl-paste", "--no-newline", "--type", &mime], None, false);
    if rc2 != 0 || payload.is_empty() {
        return (String::new(), Vec::new());
    }
    (mime, payload)
}

fn capture_current(session_dir: &Path) -> usize {
    let (mime, payload) = read_current_clipboard();
    if mime.is_empty() || payload.is_empty() {
        return load_manifest(session_dir).items.len();
    }
    append_item(session_dir, &mime, &payload)
}

fn arm_from_cliphist_ids(session_dir: &Path, ids: &[String]) -> usize {
    init_session(session_dir, None);
    if ids.is_empty() {
        return 0;
    }
    let mut count = 0usize;
    for clip_id in ids {
        let cid = clip_id.trim();
        if cid.is_empty() || !cid.bytes().all(|b| b.is_ascii_digit()) {
            continue;
        }
        let (rc, payload) = run_cmd(&["cliphist", "decode", cid], None, false);
        if rc != 0 || payload.is_empty() {
            continue;
        }
        let mime = detect_mime_from_bytes(&payload);
        if !mime.is_empty() {
            count = append_item(session_dir, mime, &payload);
        }
    }
    count
}

fn arm_bind(shell_dir: &str) {
    let ipc = format!("qs -p {} ipc call paithosh pasteMacroClipboard", shlex_quote(shell_dir));
    let lua_escaped = ipc.replace('\\', "\\\\").replace('"', "\\\"");
    let script = format!("hl.bind(\"CTRL + V\", hl.dsp.exec_cmd(\"{lua_escaped}\"))");
    let _ = run_cmd(&["hyprctl", "eval", &script], None, false);
}

fn unarm_bind() {
    let _ = run_cmd(&["hyprctl", "eval", "hl.unbind(\"CTRL + V\")"], None, false);
}

fn paste_session(session_dir: &Path) -> usize {
    unarm_bind();
    let mut pasted = 0usize;
    let manifest = load_manifest(session_dir);
    let total = manifest.items.len();
    for (idx, item) in manifest.items.iter().enumerate() {
        let fpath = session_dir.join("items").join(&item.file);
        let Ok(payload) = fs::read(&fpath) else {
            continue;
        };
        let mime = if item.mime.is_empty() {
            "text/plain;charset=utf-8"
        } else {
            item.mime.as_str()
        };
        let _ = run_cmd(&["wl-copy", "--type", mime], Some(&payload), true);
        thread::sleep(Duration::from_millis(50));
        let _ = run_cmd(
            &[
                "hyprctl",
                "eval",
                "hl.dispatch(hl.dsp.send_shortcut({ mods = \"CTRL\", key = \"V\" }))",
            ],
            None,
            false,
        );
        pasted += 1;
        if idx + 1 < total {
            let is_media = mime.starts_with("image/") || mime == "text/uri-list";
            thread::sleep(Duration::from_millis(if is_media { 240 } else { 160 }));
        }
    }
    let _ = fs::remove_dir_all(session_dir);
    pasted
}

fn clear_session(session_dir: &Path) {
    unarm_bind();
    let _ = fs::remove_dir_all(session_dir);
}

pub fn run(args: &[String]) -> i32 {
    if args.is_empty() {
        return 2;
    }
    let cmd = args[0].as_str();
    match cmd {
        "init" if args.len() >= 2 => {
            let (_, existing) = read_current_clipboard();
            let skip = if existing.is_empty() { None } else { Some(existing.as_slice()) };
            init_session(Path::new(&args[1]), skip);
            println!("COUNT|0");
            let _ = io::stdout().flush();
            0
        }
        "capture" if args.len() >= 2 => {
            let n = capture_current(Path::new(&args[1]));
            println!("COUNT|{n}");
            let _ = io::stdout().flush();
            0
        }
        "arm-ids" if args.len() >= 2 => {
            let n = arm_from_cliphist_ids(Path::new(&args[1]), &args[2..]);
            println!("COUNT|{n}");
            let _ = io::stdout().flush();
            0
        }
        "arm-bind" if args.len() >= 2 => {
            arm_bind(&args[1]);
            0
        }
        "unarm-bind" => {
            unarm_bind();
            0
        }
        "paste" if args.len() >= 2 => {
            let n = paste_session(Path::new(&args[1]));
            println!("PASTED|{n}");
            let _ = io::stdout().flush();
            0
        }
        "clear" if args.len() >= 2 => {
            clear_session(Path::new(&args[1]));
            println!("COUNT|0");
            let _ = io::stdout().flush();
            0
        }
        _ => 2,
    }
}
