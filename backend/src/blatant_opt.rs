use std::env;
use std::fs::{self, OpenOptions};
use std::io::{Read, Write};
use std::os::unix::fs::MetadataExt;
use std::os::unix::io::AsRawFd;
use std::os::unix::net::UnixStream;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::atomic::Ordering;
use std::thread;
use std::time::{Duration, Instant};

use serde_json::{Value, json};

use crate::util::{
    config_home, force_atomic_write_text, install_term_flag, resolve_repo_root, runtime_dir, which,
};

const ACTIVATE_DEBOUNCE: Duration = Duration::from_millis(1500);
const RESTORE_DEBOUNCE: Duration = Duration::from_millis(1000);
const FALLBACK_POLL_INTERVAL: Duration = Duration::from_millis(500);
const SETTINGS_CHECK_INTERVAL: Duration = Duration::from_millis(2000);

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum SuspendMode {
    None,
    Killed,
    UiOnly,
}

const IGNORED_WINE_HELPERS: &[&str] = &[
    "explorer.exe",
    "winedevice.exe",
    "services.exe",
    "plugplay.exe",
    "svchost.exe",
    "rpcss.exe",
    "conhost.exe",
    "tabtip.exe",
    "wineboot.exe",
    "start.exe",
    "msiexec.exe",
    "crashhandler.exe",
];

fn lock_path() -> PathBuf {
    runtime_dir().join("paithosh-blatant-opt.lock")
}

fn pid_path() -> PathBuf {
    runtime_dir().join("paithosh-blatant-opt.pid")
}

fn suspend_sentinel_path() -> PathBuf {
    runtime_dir().join("paithosh-shell-suspended")
}

fn game_active_flag_path() -> PathBuf {
    runtime_dir().join("paithosh-game-active")
}

fn supervisor_ready() -> bool {
    env::var("PAISHO_MANAGED").as_deref() != Ok("1")
        || env::var("PAISHO_SUSPEND_PROTOCOL").as_deref() == Ok("1")
}

fn is_pid_alive_non_zombie(pid: u32) -> bool {
    let Ok(stat) = fs::read_to_string(format!("/proc/{pid}/stat")) else {
        return false;
    };
    let Some(pos) = stat.rfind(')') else {
        return false;
    };
    let rest = stat[pos + 1..].trim_start();
    !matches!(rest.chars().next(), Some('Z' | 'X') | None)
}

fn read_proc_cmdline(pid: u32) -> Option<Vec<String>> {
    let bytes = fs::read(format!("/proc/{pid}/cmdline")).ok()?;
    if bytes.is_empty() {
        return None;
    }
    Some(
        bytes
            .split(|&b| b == 0)
            .filter(|s| !s.is_empty())
            .map(|s| String::from_utf8_lossy(s).into_owned())
            .collect(),
    )
}

fn read_proc_comm(pid: u32) -> Option<String> {
    fs::read_to_string(format!("/proc/{pid}/comm"))
        .ok()
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
}

fn hypr_query(sock1: &Path, query: &[u8]) -> Option<String> {
    let mut stream = UnixStream::connect(sock1).ok()?;
    let _ = stream.set_read_timeout(Some(Duration::from_millis(300)));
    let _ = stream.set_write_timeout(Some(Duration::from_millis(300)));
    stream.write_all(query).ok()?;
    let mut buf = Vec::new();
    stream.read_to_end(&mut buf).ok()?;
    Some(String::from_utf8_lossy(&buf).into_owned())
}

fn parse_hypr_bool_option(raw: &str) -> Option<bool> {
    let val: Value = serde_json::from_str(raw).ok()?;
    if let Some(b) = val.get("bool").and_then(Value::as_bool) {
        return Some(b);
    }
    val.get("int").and_then(Value::as_i64).map(|i| i != 0)
}

fn parse_hypr_float_option(raw: &str) -> Option<f64> {
    let val: Value = serde_json::from_str(raw).ok()?;
    val.get("float").and_then(Value::as_f64)
}

fn build_hypr_perf_batch(blur: bool, shadow: bool, inactive_opacity: f64) -> String {
    format!(
        "[[BATCH]]keyword decoration:blur:enabled {blur};keyword decoration:shadow:enabled {shadow};keyword decoration:inactive_opacity {inactive_opacity:.2}"
    )
}

struct HyprPerfGuard {
    saved: Option<(bool, bool, f64)>,
}

impl HyprPerfGuard {
    fn is_active(&self) -> bool {
        self.saved.is_some()
    }

    fn activate(&mut self, sock1: &Path) {
        if self.saved.is_some() {
            return;
        }
        let blur = hypr_query(sock1, b"j/getoption decoration:blur:enabled")
            .as_deref()
            .and_then(parse_hypr_bool_option)
            .unwrap_or(true);
        let shadow = hypr_query(sock1, b"j/getoption decoration:shadow:enabled")
            .as_deref()
            .and_then(parse_hypr_bool_option)
            .unwrap_or(true);
        let opacity = hypr_query(sock1, b"j/getoption decoration:inactive_opacity")
            .as_deref()
            .and_then(parse_hypr_float_option)
            .unwrap_or(0.95);
        self.saved = Some((blur, shadow, opacity));
        let _ = hypr_query(sock1, build_hypr_perf_batch(false, false, 1.0).as_bytes());
        let _ = fs::write(game_active_flag_path(), b"1");
    }

    fn restore(&mut self, sock1: &Path) {
        let _ = fs::remove_file(game_active_flag_path());
        if let Some((blur, shadow, opacity)) = self.saved.take() {
            let _ = hypr_query(
                sock1,
                build_hypr_perf_batch(blur, shadow, opacity).as_bytes(),
            );
        }
    }
}

fn is_ignored_wine_helper(name_lower: &str) -> bool {
    IGNORED_WINE_HELPERS.contains(&name_lower)
}

pub fn is_exe_token(tok: &str) -> bool {
    let clean = tok.trim().trim_matches(|c| c == '"' || c == '\'');
    if clean.is_empty() {
        return false;
    }
    let base = clean.rsplit(['/', '\\']).next().unwrap_or(clean);
    let lower = base.to_ascii_lowercase();
    lower.ends_with(".exe") && !is_ignored_wine_helper(&lower)
}

fn is_paithosh_window(class_str: &str, initial_class: &str) -> bool {
    for raw in [class_str, initial_class] {
        let lower = raw.to_ascii_lowercase();
        if lower.contains("quickshell") || lower.contains("paithosh") || lower.contains("paisho") {
            return true;
        }
    }
    false
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub enum GameTier {
    None,
    Windowed,
    Fullscreen,
}

pub fn classify_trigger_client(
    client: &Value,
    proc_cmdline: Option<&[String]>,
    proc_comm: Option<&str>,
) -> GameTier {
    if !client.get("mapped").and_then(Value::as_bool).unwrap_or(true) {
        return GameTier::None;
    }
    if client.get("hidden").and_then(Value::as_bool).unwrap_or(false) {
        return GameTier::None;
    }

    let class_str = client.get("class").and_then(Value::as_str).unwrap_or("");
    let initial_class = client
        .get("initialClass")
        .and_then(Value::as_str)
        .unwrap_or("");
    if is_paithosh_window(class_str, initial_class) {
        return GameTier::None;
    }

    let fs = client.get("fullscreen").and_then(Value::as_i64).unwrap_or(0);
    let fs_client = client
        .get("fullscreenClient")
        .and_then(Value::as_i64)
        .unwrap_or(0);
    if fs >= 2 || fs_client >= 2 {
        return GameTier::Fullscreen;
    }

    for cls in [class_str, initial_class] {
        let lower = cls.to_ascii_lowercase();
        if lower.starts_with("steam_app_") || lower == "gamescope" {
            return GameTier::Windowed;
        }
    }

    let content_type = client
        .get("contentType")
        .and_then(Value::as_str)
        .unwrap_or("");
    if content_type.eq_ignore_ascii_case("game") {
        return GameTier::Windowed;
    }

    if client
        .get("tearingHint")
        .and_then(Value::as_bool)
        .unwrap_or(false)
    {
        return GameTier::Windowed;
    }

    if is_exe_token(class_str) || is_exe_token(initial_class) {
        return GameTier::Windowed;
    }

    if proc_comm.is_some_and(is_exe_token) {
        return GameTier::Windowed;
    }

    if proc_cmdline.is_some_and(|args| args.iter().any(|a| is_exe_token(a))) {
        return GameTier::Windowed;
    }

    GameTier::None
}

pub fn is_trigger_client(
    client: &Value,
    proc_cmdline: Option<&[String]>,
    proc_comm: Option<&str>,
) -> bool {
    classify_trigger_client(client, proc_cmdline, proc_comm) != GameTier::None
}

fn detect_game_tier(sock1: &Path) -> GameTier {
    let Some(raw) = hypr_query(sock1, b"j/clients") else {
        return GameTier::None;
    };
    let Ok(Value::Array(clients)) = serde_json::from_str::<Value>(&raw) else {
        return GameTier::None;
    };
    let mut best = GameTier::None;
    for client in &clients {
        let pid = client
            .get("pid")
            .and_then(Value::as_i64)
            .and_then(|p| u32::try_from(p).ok())
            .filter(|&p| p > 0);
        let cmdline = pid.and_then(read_proc_cmdline);
        let comm = pid.and_then(read_proc_comm);
        best = best.max(classify_trigger_client(
            client,
            cmdline.as_deref(),
            comm.as_deref(),
        ));
        if best == GameTier::Fullscreen {
            return best;
        }
    }
    best
}

fn read_settings_flags() -> Option<(bool, bool)> {
    let path = config_home().join("paithosh").join("settings.json");
    let raw = fs::read_to_string(path).ok()?;
    let val: Value = serde_json::from_str(&raw).ok()?;
    let enabled = val.get("blatantOptimization").and_then(Value::as_bool)?;
    let keep_services = val
        .get("blatantOptKeepServices")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    Some((enabled, keep_services))
}

fn set_ui_suspended(shell_dir: &Path, suspended: bool) -> bool {
    let Some(qs_bin) = which("qs").or_else(|| which("quickshell")) else {
        return false;
    };
    Command::new(&qs_bin)
        .args(["ipc", "-p"])
        .arg(shell_dir)
        .args([
            "call",
            "paithosh",
            "setBlatantUiSuspended",
            if suspended { "true" } else { "false" },
        ])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .is_ok_and(|s| s.success())
}

fn find_matching_qs_pids(shell_dir: &Path) -> Vec<u32> {
    let uid = unsafe { libc::geteuid() };
    let canon_dir = fs::canonicalize(shell_dir).unwrap_or_else(|_| shell_dir.to_path_buf());
    let raw_str = shell_dir.to_string_lossy();
    let canon_str = canon_dir.to_string_lossy();

    let mut out = Vec::new();
    let Ok(entries) = fs::read_dir("/proc") else {
        return out;
    };
    for entry in entries.flatten() {
        let name = entry.file_name();
        let Some(pid_str) = name.to_str() else {
            continue;
        };
        let Ok(pid) = pid_str.parse::<u32>() else {
            continue;
        };
        if pid == 0 || pid == std::process::id() {
            continue;
        }
        let Ok(meta) = entry.metadata() else {
            continue;
        };
        if meta.uid() != uid {
            continue;
        }
        let Some(comm) = read_proc_comm(pid) else {
            continue;
        };
        if comm != "qs" && comm != "quickshell" {
            continue;
        }
        let Some(cmdline) = read_proc_cmdline(pid) else {
            continue;
        };
        let joined = cmdline.join(" ");
        if joined.contains("blackspace") {
            continue;
        }
        if joined.contains(raw_str.as_ref()) || joined.contains(canon_str.as_ref()) {
            out.push(pid);
        }
    }
    out
}

fn suspend_shell(shell_dir: &Path) {
    let _ = force_atomic_write_text(&suspend_sentinel_path(), &format!("{}\n", std::process::id()));

    let pids = find_matching_qs_pids(shell_dir);
    for &pid in &pids {
        unsafe {
            libc::kill(pid as libc::pid_t, libc::SIGTERM);
        }
    }

    let deadline = Instant::now() + Duration::from_millis(2500);
    while Instant::now() < deadline {
        if find_matching_qs_pids(shell_dir).is_empty() {
            return;
        }
        thread::sleep(Duration::from_millis(50));
    }

    for pid in find_matching_qs_pids(shell_dir) {
        unsafe {
            libc::kill(pid as libc::pid_t, libc::SIGKILL);
        }
    }
    let kill_deadline = Instant::now() + Duration::from_millis(500);
    while Instant::now() < kill_deadline {
        if find_matching_qs_pids(shell_dir).is_empty() {
            break;
        }
        thread::sleep(Duration::from_millis(50));
    }
}

fn spawn_qs_detached(shell_dir: &Path) {
    let Some(qs_bin) = which("qs").or_else(|| which("quickshell")) else {
        return;
    };
    if let Some(setsid_bin) = which("setsid") {
        let _ = Command::new(setsid_bin)
            .arg("-f")
            .arg(&qs_bin)
            .arg("-d")
            .arg("-p")
            .arg(shell_dir)
            .env("QS_NO_RELOAD_POPUP", "1")
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn();
    } else {
        let _ = Command::new(&qs_bin)
            .arg("-d")
            .arg("-p")
            .arg(shell_dir)
            .env("QS_NO_RELOAD_POPUP", "1")
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn();
    }
}

fn restore_shell(shell_dir: &Path) {
    let _ = fs::remove_file(suspend_sentinel_path());

    if env::var("PAISHO_MANAGED").as_deref() == Ok("1") {
        let deadline = Instant::now() + Duration::from_millis(2500);
        while Instant::now() < deadline {
            if !find_matching_qs_pids(shell_dir).is_empty() {
                return;
            }
            thread::sleep(Duration::from_millis(100));
        }
    }

    if find_matching_qs_pids(shell_dir).is_empty() {
        spawn_qs_detached(shell_dir);
    }
}

fn active_watcher_pid() -> Option<u32> {
    let raw = fs::read_to_string(pid_path()).ok()?;
    let pid = raw.trim().parse::<u32>().ok()?;
    if pid == 0 || !is_pid_alive_non_zombie(pid) {
        return None;
    }
    let cmdline = read_proc_cmdline(pid)?;
    let joined = cmdline.join(" ");
    if joined.contains("paithosh") && joined.contains("blatant-opt") {
        Some(pid)
    } else {
        None
    }
}

fn resolve_shell_dir(override_dir: Option<PathBuf>) -> Option<PathBuf> {
    if let Some(d) = override_dir
        && d.join("shell.qml").is_file()
    {
        return Some(d);
    }
    resolve_repo_root().map(|r| r.join("shell"))
}

fn cmd_watch(args: &[String]) -> i32 {
    let mut shell_dir_override: Option<PathBuf> = None;
    let mut keep_services_cli = false;
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--shell-dir" if i + 1 < args.len() => {
                shell_dir_override = Some(PathBuf::from(&args[i + 1]));
                i += 2;
            }
            "--keep-services" => {
                keep_services_cli = true;
                i += 1;
            }
            _ => return 2,
        }
    }

    let Some(shell_dir) = resolve_shell_dir(shell_dir_override) else {
        eprintln!("[paithosh blatant-opt] could not resolve shell directory");
        return 1;
    };

    let rt = runtime_dir();
    let _ = fs::create_dir_all(&rt);
    let Ok(lock_file) = OpenOptions::new()
        .create(true)
        .write(true)
        .truncate(false)
        .open(lock_path())
    else {
        return 1;
    };

    let locked = unsafe { libc::flock(lock_file.as_raw_fd(), libc::LOCK_EX | libc::LOCK_NB) };
    if locked != 0 {
        // Another watcher instance is already active.
        return 0;
    }

    let _ = force_atomic_write_text(&pid_path(), &format!("{}\n", std::process::id()));
    let term = install_term_flag();

    let sig = env::var("HYPRLAND_INSTANCE_SIGNATURE").unwrap_or_default();
    if sig.is_empty() {
        if env::var("WAYLAND_DISPLAY").unwrap_or_default().is_empty() {
            let _ = fs::remove_file(pid_path());
            return 1;
        }
        return cmd_watch_wlroots(&shell_dir, keep_services_cli, &term);
    }
    let hypr_dir = rt.join("hypr").join(sig);
    let sock1 = hypr_dir.join(".socket.sock");
    let sock2 = hypr_dir.join(".socket2.sock");
    if !sock1.exists() {
        let _ = fs::remove_file(pid_path());
        return 1;
    }

    let mut ev_sock: Option<UnixStream> = if sock2.exists() {
        UnixStream::connect(&sock2)
            .ok()
            .and_then(|s| s.set_nonblocking(true).ok().map(|()| s))
    } else {
        None
    };

    let mut suspend_mode = SuspendMode::None;
    let mut hypr_perf = HyprPerfGuard { saved: None };
    let mut keep_services = read_settings_flags()
        .map(|(_, ks)| ks)
        .unwrap_or(keep_services_cli);
    let mut pending_activate_since: Option<Instant> = None;
    let mut pending_restore_since: Option<Instant> = None;
    let mut last_settings_check = Instant::now();
    let mut need_eval = true;

    while !term.load(Ordering::SeqCst) {
        let now = Instant::now();

        if now.duration_since(last_settings_check) >= SETTINGS_CHECK_INTERVAL {
            last_settings_check = now;
            if let Some((enabled, ks)) = read_settings_flags() {
                if !enabled {
                    break;
                }
                keep_services = ks;
            }
        }

        if let Some(ref mut es) = ev_sock {
            let mut buf = [0u8; 4096];
            match es.read(&mut buf) {
                Ok(0) => {
                    ev_sock = None;
                    if !sock1.exists() {
                        break;
                    }
                }
                Ok(n) => {
                    let ev = String::from_utf8_lossy(&buf[..n]);
                    if ev.contains("openwindow>>")
                        || ev.contains("closewindow>>")
                        || ev.contains("fullscreen>>")
                        || ev.contains("activewindow>>")
                        || ev.contains("workspacev2>>")
                        || ev.contains("changefloatingmode>>")
                    {
                        need_eval = true;
                    }
                }
                Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {}
                Err(_) => {
                    ev_sock = None;
                }
            }
        } else if !sock1.exists() {
            break;
        } else if sock2.exists() {
            ev_sock = UnixStream::connect(&sock2)
                .ok()
                .and_then(|s| s.set_nonblocking(true).ok().map(|()| s));
            need_eval = true;
        }

        // Always re-evaluate periodically as a safety fallback for cmdline/process changes
        // and to advance debounce timers cleanly.
        let tier = if need_eval
            || pending_activate_since.is_some()
            || pending_restore_since.is_some()
            || suspend_mode != SuspendMode::None
            || hypr_perf.is_active()
        {
            need_eval = false;
            detect_game_tier(&sock1)
        } else {
            GameTier::None
        };

        let want_perf = tier != GameTier::None;
        let want_ui_suspend = tier == GameTier::Fullscreen;

        if want_perf {
            pending_restore_since = None;
            let since = *pending_activate_since.get_or_insert(now);
            if now.duration_since(since) >= ACTIVATE_DEBOUNCE {
                hypr_perf.activate(&sock1);
                if want_ui_suspend
                    && suspend_mode == SuspendMode::None
                    && (keep_services || supervisor_ready())
                {
                    if keep_services {
                        if set_ui_suspended(&shell_dir, true) {
                            suspend_mode = SuspendMode::UiOnly;
                        }
                    } else {
                        suspend_shell(&shell_dir);
                        suspend_mode = SuspendMode::Killed;
                    }
                } else if !want_ui_suspend && suspend_mode != SuspendMode::None {
                    // Transitioned from Fullscreen -> Windowed: restore shell UI, keep HyprPerfGuard
                    match suspend_mode {
                        SuspendMode::UiOnly => {
                            let _ = set_ui_suspended(&shell_dir, false);
                        }
                        SuspendMode::Killed => {
                            restore_shell(&shell_dir);
                        }
                        SuspendMode::None => {}
                    }
                    suspend_mode = SuspendMode::None;
                }
            }
        } else {
            pending_activate_since = None;
            if suspend_mode != SuspendMode::None || hypr_perf.is_active() {
                let since = *pending_restore_since.get_or_insert(now);
                if now.duration_since(since) >= RESTORE_DEBOUNCE {
                    pending_restore_since = None;
                    match suspend_mode {
                        SuspendMode::UiOnly => {
                            let _ = set_ui_suspended(&shell_dir, false);
                        }
                        SuspendMode::Killed => {
                            restore_shell(&shell_dir);
                        }
                        SuspendMode::None => {}
                    }
                    suspend_mode = SuspendMode::None;
                    hypr_perf.restore(&sock1);
                }
            }
        }

        thread::sleep(FALLBACK_POLL_INTERVAL);
    }

    if sock1.exists() {
        hypr_perf.restore(&sock1);
        match suspend_mode {
            SuspendMode::UiOnly => {
                let _ = set_ui_suspended(&shell_dir, false);
            }
            SuspendMode::Killed => {
                restore_shell(&shell_dir);
            }
            SuspendMode::None => {
                let _ = fs::remove_file(suspend_sentinel_path());
            }
        }
    } else {
        let _ = fs::remove_file(suspend_sentinel_path());
    }
    let _ = fs::remove_file(pid_path());
    drop(lock_file);
    0
}

fn cmd_stop() -> i32 {
    if let Some(pid) = active_watcher_pid() {
        unsafe {
            libc::kill(pid as libc::pid_t, libc::SIGTERM);
        }
        let deadline = Instant::now() + Duration::from_secs(2);
        while Instant::now() < deadline {
            if !is_pid_alive_non_zombie(pid) {
                break;
            }
            thread::sleep(Duration::from_millis(50));
        }
    }
    let _ = fs::remove_file(pid_path());
    if let Ok(raw) = fs::read_to_string(suspend_sentinel_path())
        && raw
            .trim()
            .parse::<u32>()
            .ok()
            .is_none_or(|p| !is_pid_alive_non_zombie(p))
    {
        let _ = fs::remove_file(suspend_sentinel_path());
    }
    0
}

fn cmd_status() -> i32 {
    let running = active_watcher_pid().is_some();
    let suspended = fs::read_to_string(suspend_sentinel_path())
        .ok()
        .and_then(|s| s.trim().parse::<u32>().ok())
        .is_some_and(is_pid_alive_non_zombie);
    let keep_services = read_settings_flags().map(|(_, ks)| ks).unwrap_or(false);
    println!(
        "{}",
        json!({
            "running": running,
            "suspended": suspended,
            "supervisorReady": supervisor_ready(),
            "keepServices": keep_services,
        })
    );
    0
}

fn wlroots_state_path() -> PathBuf {
    runtime_dir().join("paithosh-toplevel-state.json")
}

pub fn parse_wlroots_trigger(raw: &str) -> bool {
    let Ok(val) = serde_json::from_str::<Value>(raw) else {
        return false;
    };
    let active_app = val.get("activeAppId").and_then(|v| v.as_str()).unwrap_or("");
    if is_paithosh_window(active_app, active_app) {
        return false;
    }
    let any_fs = val.get("anyFullscreen").and_then(|v| v.as_bool()).unwrap_or(false);
    if any_fs {
        if let Some(arr) = val.get("fullscreenApps").and_then(|v| v.as_array()) {
            let mut non_shell_fs = false;
            for item in arr {
                let app = item.as_str().unwrap_or("");
                if !is_paithosh_window(app, app) {
                    non_shell_fs = true;
                    break;
                }
            }
            if non_shell_fs {
                return true;
            }
        } else {
            return true;
        }
    }
    let synthetic = json!({ "class": active_app, "fullscreen": 0, "mapped": true, "hidden": false });
    is_trigger_client(&synthetic, None, None)
}

fn cmd_watch_wlroots(
    shell_dir: &Path,
    keep_services_cli: bool,
    term: &std::sync::atomic::AtomicBool,
) -> i32 {
    let mut suspend_mode = SuspendMode::None;
    let mut pending_activate_since: Option<Instant> = None;
    let mut pending_restore_since: Option<Instant> = None;
    let mut keep_services = read_settings_flags()
        .map(|(_, ks)| ks)
        .unwrap_or(keep_services_cli);
    let mut last_settings_check = Instant::now();
    let state_path = wlroots_state_path();

    while !term.load(Ordering::Relaxed) {
        let now = Instant::now();
        if now.duration_since(last_settings_check) >= SETTINGS_CHECK_INTERVAL {
            last_settings_check = now;
            if let Some((enabled, ks)) = read_settings_flags() {
                if !enabled {
                    break;
                }
                keep_services = ks;
            }
        }

        let trigger = fs::read_to_string(&state_path)
            .map(|raw| parse_wlroots_trigger(&raw))
            .unwrap_or(false);

        if trigger {
            pending_restore_since = None;
            if suspend_mode == SuspendMode::None && (keep_services || supervisor_ready()) {
                let since = *pending_activate_since.get_or_insert(now);
                if now.duration_since(since) >= ACTIVATE_DEBOUNCE {
                    pending_activate_since = None;
                    if keep_services {
                        if set_ui_suspended(shell_dir, true) {
                            suspend_mode = SuspendMode::UiOnly;
                        }
                    } else {
                        suspend_shell(shell_dir);
                        suspend_mode = SuspendMode::Killed;
                    }
                }
            }
        } else {
            pending_activate_since = None;
            if suspend_mode != SuspendMode::None {
                let since = *pending_restore_since.get_or_insert(now);
                if now.duration_since(since) >= RESTORE_DEBOUNCE {
                    pending_restore_since = None;
                    match suspend_mode {
                        SuspendMode::UiOnly => {
                            let _ = set_ui_suspended(shell_dir, false);
                        }
                        SuspendMode::Killed => {
                            restore_shell(shell_dir);
                        }
                        SuspendMode::None => {}
                    }
                    suspend_mode = SuspendMode::None;
                }
            }
        }

        thread::sleep(FALLBACK_POLL_INTERVAL);
    }

    match suspend_mode {
        SuspendMode::UiOnly => {
            let _ = set_ui_suspended(shell_dir, false);
        }
        SuspendMode::Killed => {
            restore_shell(shell_dir);
        }
        SuspendMode::None => {}
    }

    let _ = fs::remove_file(pid_path());
    0
}

pub fn run(args: &[String]) -> i32 {
    if args.is_empty() {
        eprintln!("Usage: paithosh blatant-opt <watch|stop|status> [OPTIONS]");
        return 2;
    }
    match args[0].as_str() {
        "watch" => cmd_watch(&args[1..]),
        "stop" => cmd_stop(),
        "status" => cmd_status(),
        other => {
            eprintln!("paithosh blatant-opt: unknown subcommand '{other}'");
            2
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_fullscreen_2_triggers_but_maximized_1_does_not() {
        let fs2 = json!({ "class": "firefox", "fullscreen": 2, "mapped": true, "hidden": false });
        assert!(is_trigger_client(&fs2, None, None));

        let fsc2 = json!({ "class": "mpv", "fullscreenClient": 2, "mapped": true, "hidden": false });
        assert!(is_trigger_client(&fsc2, None, None));

        let max1 = json!({ "class": "firefox", "fullscreen": 1, "fullscreenClient": 1, "mapped": true, "hidden": false });
        assert!(!is_trigger_client(&max1, None, None));
    }

    #[test]
    fn test_game_hints_trigger() {
        assert!(is_trigger_client(
            &json!({ "class": "steam_app_730", "fullscreen": 0 }),
            None,
            None
        ));
        assert!(is_trigger_client(
            &json!({ "initialClass": "gamescope", "fullscreen": 0 }),
            None,
            None
        ));
        assert!(is_trigger_client(
            &json!({ "class": "osu!", "contentType": "game", "fullscreen": 0 }),
            None,
            None
        ));
        assert!(is_trigger_client(
            &json!({ "class": "sdl_app", "tearingHint": true, "fullscreen": 0 }),
            None,
            None
        ));
    }

    #[test]
    fn test_exe_class_and_cmdline_trigger() {
        assert!(is_trigger_client(
            &json!({ "class": "eldenring.exe", "fullscreen": 0 }),
            None,
            None
        ));
        let win_args = vec![
            "wine64".to_string(),
            "C:\\Games\\MyGame\\Launcher.EXE".to_string(),
        ];
        assert!(is_trigger_client(
            &json!({ "class": "wine", "fullscreen": 0 }),
            Some(&win_args),
            Some("wine64-preloader")
        ));
        let linux_args = vec!["/mnt/games/app.exe".to_string()];
        assert!(is_trigger_client(
            &json!({ "class": "proton", "fullscreen": 0 }),
            Some(&linux_args),
            None
        ));
    }

    #[test]
    fn test_wine_helpers_ignored_unless_fullscreen() {
        for helper in ["explorer.exe", "winedevice.exe", "services.exe", "conhost.exe"] {
            let args = vec![format!("C:\\windows\\system32\\{helper}")];
            assert!(
                !is_trigger_client(&json!({ "class": helper, "fullscreen": 0 }), Some(&args), None),
                "{helper} should be ignored when not fullscreen"
            );
            assert!(
                is_trigger_client(&json!({ "class": helper, "fullscreen": 2 }), Some(&args), None),
                "{helper} should trigger if explicitly fullscreen==2"
            );
        }
    }

    #[test]
    fn test_paithosh_and_quickshell_windows_never_trigger() {
        assert!(!is_trigger_client(
            &json!({ "class": "org.quickshell", "fullscreen": 2 }),
            None,
            None
        ));
        assert!(!is_trigger_client(
            &json!({ "initialClass": "paithosh-overlay", "fullscreen": 2 }),
            None,
            None
        ));
        assert!(!is_trigger_client(
            &json!({ "class": "paisho-blackspace", "fullscreen": 2 }),
            None,
            None
        ));
    }

    #[test]
    fn test_unmapped_or_hidden_windows_never_trigger() {
        assert!(!is_trigger_client(
            &json!({ "class": "game.exe", "fullscreen": 2, "mapped": false }),
            None,
            None
        ));
        assert!(!is_trigger_client(
            &json!({ "class": "game.exe", "fullscreen": 2, "mapped": true, "hidden": true }),
            None,
            None
        ));
    }

    #[test]
    fn test_wlroots_state_trigger_and_shell_exclusion() {
        let fs_game = r#"{"compositor":"mangowm","activeAppId":"mpv","anyFullscreen":true,"fullscreenApps":["mpv"]}"#;
        assert!(parse_wlroots_trigger(fs_game));

        let fs_shell = r#"{"compositor":"mangowm","activeAppId":"org.quickshell","anyFullscreen":true,"fullscreenApps":["org.quickshell"]}"#;
        assert!(!parse_wlroots_trigger(fs_shell));

        let idle_term = r#"{"compositor":"mangowm","activeAppId":"kitty","anyFullscreen":false,"fullscreenApps":[]}"#;
        assert!(!parse_wlroots_trigger(idle_term));
    }

    #[test]
    fn test_parse_hypr_bool_option() {
        assert_eq!(parse_hypr_bool_option(r#"{"bool":true,"set":true}"#), Some(true));
        assert_eq!(parse_hypr_bool_option(r#"{"bool":false,"set":true}"#), Some(false));
        assert_eq!(parse_hypr_bool_option(r#"{"int":1,"set":true}"#), Some(true));
        assert_eq!(parse_hypr_bool_option(r#"{"int":0,"set":false}"#), Some(false));
        assert_eq!(parse_hypr_bool_option("not json"), None);
    }

    #[test]
    fn test_classify_trigger_client_tiers() {
        let fs = json!({ "class": "steam_app_730", "fullscreen": 2, "mapped": true });
        assert_eq!(classify_trigger_client(&fs, None, None), GameTier::Fullscreen);

        let win = json!({ "class": "steam_app_730", "fullscreen": 0, "mapped": true });
        assert_eq!(classify_trigger_client(&win, None, None), GameTier::Windowed);

        let term = json!({ "class": "kitty", "fullscreen": 0, "mapped": true });
        assert_eq!(classify_trigger_client(&term, None, None), GameTier::None);
    }

    #[test]
    fn test_parse_hypr_float_option() {
        assert_eq!(parse_hypr_float_option(r#"{"float":0.95,"set":true}"#), Some(0.95));
        assert_eq!(parse_hypr_float_option("bad"), None);
    }

    #[test]
    fn test_build_hypr_perf_batch() {
        assert_eq!(
            build_hypr_perf_batch(false, false, 1.0),
            "[[BATCH]]keyword decoration:blur:enabled false;keyword decoration:shadow:enabled false;keyword decoration:inactive_opacity 1.00"
        );
        assert_eq!(
            build_hypr_perf_batch(true, true, 0.95),
            "[[BATCH]]keyword decoration:blur:enabled true;keyword decoration:shadow:enabled true;keyword decoration:inactive_opacity 0.95"
        );
    }
}
