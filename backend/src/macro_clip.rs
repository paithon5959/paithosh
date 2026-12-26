use std::fs;
use std::io::{self, BufRead, BufReader, Write};
use std::os::unix::process::CommandExt;
use std::path::{Component, Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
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

fn set_pdeathsig_term() {
    #[cfg(target_os = "linux")]
    unsafe {
        libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGTERM);
    }
}

fn kill_pid(pid: u32) {
    unsafe {
        libc::kill(pid as libc::pid_t, libc::SIGKILL);
    }
}

fn run_cmd(cmd: &[&str], input_bytes: Option<&[u8]>, detach: bool) -> (i32, Vec<u8>) {
    run_cmd_tracked(cmd, input_bytes, detach, None)
}

fn run_cmd_tracked(
    cmd: &[&str],
    input_bytes: Option<&[u8]>,
    detach: bool,
    active_pid: Option<&Arc<Mutex<Option<u32>>>>,
) -> (i32, Vec<u8>) {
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
    unsafe {
        command.pre_exec(|| {
            set_pdeathsig_term();
            Ok(())
        });
    }

    let Ok(mut child) = command.spawn() else {
        return (127, Vec::new());
    };
    let pid = child.id();
    if let Some(slot) = active_pid
        && let Ok(mut guard) = slot.lock()
    {
        *guard = Some(pid);
    }
    if let (Some(bytes), Some(mut stdin)) = (input_bytes, child.stdin.take()) {
        let _ = stdin.write_all(bytes);
    }
    let res = match child.wait_with_output() {
        Ok(out) => (out.status.code().unwrap_or(1), out.stdout),
        Err(_) => (1, Vec::new()),
    };
    if let Some(slot) = active_pid
        && let Ok(mut guard) = slot.lock()
        && *guard == Some(pid)
    {
        *guard = None;
    }
    res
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

fn is_safe_session_dir(session_dir: &Path) -> bool {
    if !session_dir.is_absolute()
        || session_dir
            .components()
            .any(|c| matches!(c, Component::ParentDir))
    {
        return false;
    }

    let home = crate::util::home_dir();
    let home_real = fs::canonicalize(&home).unwrap_or_else(|_| home.clone());
    let mut allowed_roots: Vec<PathBuf> = Vec::new();
    for root in [crate::util::runtime_dir(), std::env::temp_dir()] {
        if let Ok(canon) = fs::canonicalize(&root) {
            allowed_roots.push(canon);
        }
        allowed_roots.push(root);
    }

    if let Ok(meta) = fs::symlink_metadata(session_dir) {
        if meta.file_type().is_symlink() {
            return false;
        }
        let Ok(canon) = fs::canonicalize(session_dir) else {
            return false;
        };
        if canon == Path::new("/") || canon == home || canon == home_real {
            return false;
        }
        return allowed_roots
            .iter()
            .any(|r| canon != *r && canon.starts_with(r));
    }

    let mut existing = session_dir;
    let mut suffix: Vec<&std::ffi::OsStr> = Vec::new();
    while !existing.exists() {
        let Some(name) = existing.file_name() else {
            return false;
        };
        suffix.push(name);
        let Some(parent) = existing.parent() else {
            return false;
        };
        existing = parent;
    }
    let Ok(mut resolved) = fs::canonicalize(existing) else {
        return false;
    };
    for name in suffix.into_iter().rev() {
        resolved.push(name);
    }
    if resolved == Path::new("/") || resolved == home || resolved == home_real {
        return false;
    }
    allowed_roots
        .iter()
        .any(|r| resolved != *r && resolved.starts_with(r))
}

fn safe_remove_session_dir(session_dir: &Path) -> bool {
    if !is_safe_session_dir(session_dir) {
        eprintln!(
            "paithosh macro-clip: refusing unsafe session_dir '{}'",
            session_dir.display()
        );
        return false;
    }
    let _ = fs::remove_dir_all(session_dir);
    true
}

fn init_session(session_dir: &Path, skip_once_payload: Option<&[u8]>) -> i32 {
    if !safe_remove_session_dir(session_dir) {
        return 2;
    }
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
    read_current_clipboard_tracked(None, None)
}

fn read_current_clipboard_tracked(
    active_pid: Option<&Arc<Mutex<Option<u32>>>>,
    cancel_check: Option<(u64, &Arc<AtomicU64>)>,
) -> (String, Vec<u8>) {
    let (rc, raw_types) = run_cmd_tracked(&["wl-paste", "--list-types"], None, false, active_pid);
    if let Some((my_gen, gen_ref)) = cancel_check
        && gen_ref.load(Ordering::SeqCst) != my_gen
    {
        return (String::new(), Vec::new());
    }
    if rc != 0 || raw_types.is_empty() {
        return (String::new(), Vec::new());
    }
    let text = String::from_utf8_lossy(&raw_types);
    let mime = pick_mime(text.lines());
    if mime.is_empty() {
        return (String::new(), Vec::new());
    }
    let (rc2, payload) = run_cmd_tracked(
        &["wl-paste", "--no-newline", "--type", &mime],
        None,
        false,
        active_pid,
    );
    if let Some((my_gen, gen_ref)) = cancel_check
        && gen_ref.load(Ordering::SeqCst) != my_gen
    {
        return (String::new(), Vec::new());
    }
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

fn watch_session(session_dir: &Path) -> i32 {
    set_pdeathsig_term();

    let mut watcher_cmd = Command::new("wl-paste");
    watcher_cmd
        .args(["--watch", "echo", "TICK"])
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null());
    unsafe {
        watcher_cmd.pre_exec(|| {
            set_pdeathsig_term();
            Ok(())
        });
    }

    let Ok(mut watcher): Result<Child, _> = watcher_cmd.spawn() else {
        return 127;
    };
    let Some(stdout) = watcher.stdout.take() else {
        let _ = watcher.kill();
        let _ = watcher.wait();
        return 1;
    };

    let active_pid: Arc<Mutex<Option<u32>>> = Arc::new(Mutex::new(None));
    let manifest_lock: Arc<Mutex<()>> = Arc::new(Mutex::new(()));
    let generation = Arc::new(AtomicU64::new(0));
    let session_buf: PathBuf = session_dir.to_path_buf();

    let reader = BufReader::new(stdout);
    for line in reader.lines() {
        let Ok(ln) = line else {
            break;
        };
        if ln.trim().is_empty() {
            continue;
        }
        let my_gen = generation.fetch_add(1, Ordering::SeqCst) + 1;
        if let Ok(mut guard) = active_pid.lock()
            && let Some(prev_pid) = guard.take()
        {
            kill_pid(prev_pid);
        }

        let active_pid_c = Arc::clone(&active_pid);
        let manifest_lock_c = Arc::clone(&manifest_lock);
        let gen_c = Arc::clone(&generation);
        let dir_c = session_buf.clone();

        thread::spawn(move || {
            let (mime, payload) =
                read_current_clipboard_tracked(Some(&active_pid_c), Some((my_gen, &gen_c)));
            if gen_c.load(Ordering::SeqCst) != my_gen {
                return;
            }
            if mime.is_empty() || payload.is_empty() {
                return;
            }
            let _guard = manifest_lock_c.lock();
            if gen_c.load(Ordering::SeqCst) != my_gen {
                return;
            }
            let n = append_item(&dir_c, &mime, &payload);
            println!("COUNT|{n}");
            let _ = io::stdout().flush();
        });
    }

    if let Ok(mut guard) = active_pid.lock()
        && let Some(prev_pid) = guard.take()
    {
        kill_pid(prev_pid);
    }
    let _ = watcher.kill();
    let _ = watcher.wait();
    0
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

fn is_hyprland() -> bool {
    !std::env::var("HYPRLAND_INSTANCE_SIGNATURE")
        .unwrap_or_default()
        .is_empty()
}

fn escape_lua_string(s: &str) -> String {
    s.replace('\\', "\\\\")
        .replace('"', "\\\"")
        .replace('\r', "\\r")
        .replace('\n', "\\n")
}

fn arm_bind(shell_dir: &str) {
    if !is_hyprland() {
        return;
    }
    let ipc = format!("qs -p {} ipc call paithosh pasteMacroClipboard", shlex_quote(shell_dir));
    let lua_escaped = escape_lua_string(&ipc);
    let script = format!("hl.bind(\"CTRL + V\", hl.dsp.exec_cmd(\"{lua_escaped}\"))");
    let _ = run_cmd(&["hyprctl", "eval", &script], None, false);
}

fn unarm_bind() {
    if !is_hyprland() {
        return;
    }
    let _ = run_cmd(&["hyprctl", "eval", "hl.unbind(\"CTRL + V\")"], None, false);
}

fn inject_ctrl_v() {
    if is_hyprland() {
        let _ = run_cmd(
            &[
                "hyprctl",
                "eval",
                "hl.dispatch(hl.dsp.send_shortcut({ mods = \"CTRL\", key = \"V\" }))",
            ],
            None,
            false,
        );
        return;
    }
    let _ = run_cmd(&["wtype", "-M", "ctrl", "-k", "v", "-m", "ctrl"], None, false);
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
        inject_ctrl_v();
        pasted += 1;
        if idx + 1 < total {
            let is_media = mime.starts_with("image/") || mime == "text/uri-list";
            thread::sleep(Duration::from_millis(if is_media { 240 } else { 160 }));
        }
    }
    safe_remove_session_dir(session_dir);
    pasted
}

fn clear_session(session_dir: &Path) {
    unarm_bind();
    safe_remove_session_dir(session_dir);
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
            let rc = init_session(Path::new(&args[1]), skip);
            if rc != 0 {
                return rc;
            }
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
        "watch" if args.len() >= 2 => watch_session(Path::new(&args[1])),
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn session_dir_guard_blocks_unsafe_and_allows_valid() {
        assert!(!is_safe_session_dir(Path::new("/")));
        assert!(!is_safe_session_dir(Path::new("/etc")));
        assert!(!is_safe_session_dir(&crate::util::home_dir()));
        assert!(!is_safe_session_dir(&std::env::temp_dir()));
        assert!(!is_safe_session_dir(&crate::util::runtime_dir()));
        assert!(!is_safe_session_dir(Path::new("relative/session")));
        let trav = std::env::temp_dir().join("foo/../../etc");
        assert!(!is_safe_session_dir(&trav));

        let valid_tmp = std::env::temp_dir().join("paithosh-macro-clip-unit-test");
        assert!(is_safe_session_dir(&valid_tmp));
        let valid_rt = crate::util::runtime_dir().join("paithosh-macro-clip");
        assert!(is_safe_session_dir(&valid_rt));
    }

    #[test]
    fn lua_string_escape_strips_raw_newlines() {
        let escaped = escape_lua_string("a\\b\"c\r\nd");
        assert_eq!(escaped, "a\\\\b\\\"c\\r\\nd");
        assert!(!escaped.contains(['\r', '\n']));
    }
}
