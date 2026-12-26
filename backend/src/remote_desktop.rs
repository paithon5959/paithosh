use crate::util;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::collections::HashSet;
use std::env;
use std::fs::{self, OpenOptions};
use std::io::{self, Read, Write};
use std::net::UdpSocket;
use std::os::unix::fs::OpenOptionsExt;
use std::os::unix::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::thread;
use std::time::Duration;

const VIRTUAL_OUTPUT_NAME: &str = "PAITHOSH-VIRTUAL";

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(default, rename_all = "camelCase")]
pub struct RemoteDesktopConfig {
    pub auto_start: bool,
    pub preset: String,
    pub require_lan_encryption: bool,
    pub web_ui_local_only: bool,
    pub upnp_enabled: bool,
    pub lock_on_disconnect: bool,
    pub encoder: String,
    pub capture: String,
    pub port: u16,
    pub max_bitrate_mbps: u32,
    pub vd_layout_mode: String,
    pub vd_resolution_mode: String,
    pub vd_resolution: String,
    pub vd_refresh_rate: u32,
    pub vd_scale: f64,
    pub vd_orientation: String,
}

impl Default for RemoteDesktopConfig {
    fn default() -> Self {
        Self {
            auto_start: false,
            preset: "balanced".to_string(),
            require_lan_encryption: true,
            web_ui_local_only: true,
            upnp_enabled: false,
            lock_on_disconnect: false,
            encoder: "vaapi".to_string(),
            capture: "wlr".to_string(),
            port: 47989,
            max_bitrate_mbps: 0,
            vd_layout_mode: "extend-right".to_string(),
            vd_resolution_mode: "auto".to_string(),
            vd_resolution: "1920x1080".to_string(),
            vd_refresh_rate: 60,
            vd_scale: 1.0,
            vd_orientation: "landscape".to_string(),
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct LocalCreds {
    username: String,
    password: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct PairedClient {
    uuid: String,
    name: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct PendingPairing {
    id: String,
    name: String,
    address: String,
}

fn paithosh_config_dir() -> PathBuf {
    util::config_home().join("paithosh")
}

fn config_file_path() -> PathBuf {
    paithosh_config_dir().join("remote-desktop.json")
}

fn creds_file_path() -> PathBuf {
    paithosh_config_dir().join("remote-desktop-creds.json")
}

fn sunshine_dir() -> PathBuf {
    util::config_home().join("sunshine")
}

fn sunshine_conf_path() -> PathBuf {
    sunshine_dir().join("sunshine.conf")
}

fn sunshine_log_path() -> PathBuf {
    sunshine_dir().join("sunshine.log")
}

fn sunshine_pid_path() -> PathBuf {
    util::runtime_dir().join("paithosh-sunshine.pid")
}

fn inhibit_pid_path() -> PathBuf {
    util::runtime_dir().join("paithosh-sunshine-inhibit.pid")
}

fn paithosh_bin_for_prep() -> String {
    let local_bin = util::home_dir().join(".local/bin/paithosh");
    if util::is_executable_file(&local_bin) {
        return local_bin.to_string_lossy().to_string();
    }
    if let Ok(exe) = env::current_exe()
        && util::is_executable_file(&exe)
    {
        return exe.to_string_lossy().to_string();
    }
    "paithosh".to_string()
}

fn find_sunshine_bin() -> Option<PathBuf> {
    util::which("sunshine").or_else(|| {
        let p = PathBuf::from("/usr/bin/sunshine");
        util::is_executable_file(&p).then_some(p)
    })
}

fn write_secret_atomic(path: &Path, content: &str) -> io::Result<()> {
    let parent = path
        .parent()
        .ok_or_else(|| io::Error::new(io::ErrorKind::InvalidInput, "no parent dir"))?;
    fs::create_dir_all(parent)?;
    let pid = unsafe { libc::getpid() };
    let nanos = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_nanos())
        .unwrap_or(0);
    let tmp = parent.join(format!(".paithosh-rd-secret-{pid}-{nanos}.tmp"));
    let res = (|| -> io::Result<()> {
        let mut f = OpenOptions::new()
            .write(true)
            .create_new(true)
            .mode(0o600)
            .open(&tmp)?;
        f.write_all(content.as_bytes())?;
        f.sync_all()?;
        fs::rename(&tmp, path)?;
        Ok(())
    })();
    if res.is_err() {
        let _ = fs::remove_file(&tmp);
    }
    res
}

fn load_config() -> RemoteDesktopConfig {
    let path = config_file_path();
    let Ok(raw) = fs::read_to_string(&path) else {
        return RemoteDesktopConfig::default();
    };
    let mut cfg: RemoteDesktopConfig = serde_json::from_str(&raw).unwrap_or_default();
    sanitize_config(&mut cfg);
    cfg
}

fn is_valid_vd_resolution(res: &str) -> bool {
    let (dims, rate_opt) = match res.split_once('@') {
        Some((d, r)) => (d, Some(r)),
        None => (res, None),
    };
    let Some((w_str, h_str)) = dims.split_once('x') else {
        return false;
    };
    if w_str.is_empty()
        || h_str.is_empty()
        || !w_str.bytes().all(|b| b.is_ascii_digit())
        || !h_str.bytes().all(|b| b.is_ascii_digit())
    {
        return false;
    }
    let (Ok(w), Ok(h)) = (w_str.parse::<u32>(), h_str.parse::<u32>()) else {
        return false;
    };
    if !(320..=15360).contains(&w) || !(240..=8640).contains(&h) {
        return false;
    }
    if let Some(rate) = rate_opt {
        let (int_p, frac_ok) = match rate.split_once('.') {
            Some((i, f)) => (i, !f.is_empty() && f.len() <= 2 && f.bytes().all(|b| b.is_ascii_digit())),
            None => (rate, true),
        };
        if int_p.is_empty() || !int_p.bytes().all(|b| b.is_ascii_digit()) || !frac_ok {
            return false;
        }
        let Ok(hz) = rate.parse::<f64>() else {
            return false;
        };
        if !(24.0..=240.0).contains(&hz) {
            return false;
        }
    }
    true
}

fn sanitize_config(cfg: &mut RemoteDesktopConfig) {
    if cfg.port < 1024 || cfg.port > 65000 {
        cfg.port = 47989;
    }
    if !matches!(
        cfg.preset.as_str(),
        "low_latency" | "balanced" | "high_quality" | "custom"
    ) {
        cfg.preset = "balanced".to_string();
    }
    if !matches!(cfg.encoder.as_str(), "auto" | "vaapi" | "software") {
        cfg.encoder = "vaapi".to_string();
    }
    if !matches!(cfg.capture.as_str(), "wlr" | "auto" | "kms") {
        cfg.capture = "wlr".to_string();
    }
    if !matches!(
        cfg.vd_layout_mode.as_str(),
        "extend-right" | "extend-left" | "extend-up" | "extend-down" | "mirror"
    ) {
        cfg.vd_layout_mode = "extend-right".to_string();
    }
    if !matches!(cfg.vd_resolution_mode.as_str(), "auto" | "fixed") {
        cfg.vd_resolution_mode = "auto".to_string();
    }
    if !is_valid_vd_resolution(&cfg.vd_resolution) {
        cfg.vd_resolution = "1920x1080".to_string();
    }
    if cfg.vd_refresh_rate < 24 || cfg.vd_refresh_rate > 240 {
        cfg.vd_refresh_rate = 60;
    }
    if !(0.5..=3.0).contains(&cfg.vd_scale) {
        cfg.vd_scale = 1.0;
    }
    if !matches!(cfg.vd_orientation.as_str(), "landscape" | "portrait") {
        cfg.vd_orientation = "landscape".to_string();
    }
}

fn save_config(cfg: &RemoteDesktopConfig) -> io::Result<()> {
    let text = serde_json::to_string_pretty(cfg)
        .map_err(|e| io::Error::new(io::ErrorKind::InvalidData, e))?;
    util::force_atomic_write_text(&config_file_path(), &(text + "\n"))
}

fn generate_password() -> String {
    const CHARSET: &[u8] = b"ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789";
    (0..24)
        .map(|_| CHARSET[util::random_usize(CHARSET.len())] as char)
        .collect()
}

fn ensure_creds(sunshine_bin: Option<&Path>) -> Result<LocalCreds, String> {
    let path = creds_file_path();
    if let Ok(raw) = fs::read_to_string(&path)
        && let Ok(creds) = serde_json::from_str::<LocalCreds>(&raw)
        && !creds.username.is_empty()
        && !creds.password.is_empty()
    {
        return Ok(creds);
    }
    reset_creds_inner(sunshine_bin)
}

fn reset_creds_inner(sunshine_bin: Option<&Path>) -> Result<LocalCreds, String> {
    let creds = LocalCreds {
        username: "paithosh".to_string(),
        password: generate_password(),
    };
    let text = serde_json::to_string_pretty(&creds).map_err(|e| e.to_string())?;
    write_secret_atomic(&creds_file_path(), &(text + "\n"))
        .map_err(|e| format!("failed to write credentials: {e}"))?;

    if let Some(bin) = sunshine_bin {
        let out = Command::new(bin)
            .args(["--creds", &creds.username, &creds.password])
            .stdout(Stdio::null())
            .stderr(Stdio::piped())
            .output()
            .map_err(|e| format!("failed to run sunshine --creds: {e}"))?;
        if !out.status.success() {
            let err = String::from_utf8_lossy(&out.stderr);
            return Err(format!("sunshine --creds failed: {}", err.trim()));
        }
    }
    Ok(creds)
}

pub fn merge_sunshine_conf(
    existing: &str,
    cfg: &RemoteDesktopConfig,
    bin_path: &str,
    primary_name: &str,
) -> String {
    let prep_json = json!([{
        "do": format!("{bin_path} __internal remote-desktop prep-connect"),
        "undo": format!("{bin_path} __internal remote-desktop prep-disconnect"),
        "elevated": "false"
    }])
    .to_string();

    let qp_val = match cfg.preset.as_str() {
        "high_quality" => "20",
        "low_latency" => "28",
        _ => "24",
    };

    let target_output = if cfg.vd_layout_mode == "mirror" && !primary_name.is_empty() {
        primary_name.to_string()
    } else {
        VIRTUAL_OUTPUT_NAME.to_string()
    };

    let mut managed: Vec<(&str, Option<String>)> = vec![
        (
            "capture",
            (cfg.capture != "auto").then(|| cfg.capture.clone()),
        ),
        ("output_name", Some(target_output)),
        (
            "encoder",
            (cfg.encoder != "auto").then(|| cfg.encoder.clone()),
        ),
        (
            "lan_encryption_mode",
            Some(if cfg.require_lan_encryption { "2" } else { "1" }.to_string()),
        ),
        ("wan_encryption_mode", Some("2".to_string())),
        (
            "origin_web_ui_allowed",
            Some(if cfg.web_ui_local_only { "pc" } else { "lan" }.to_string()),
        ),
        (
            "upnp",
            Some(if cfg.upnp_enabled { "enabled" } else { "disabled" }.to_string()),
        ),
        ("port", Some(cfg.port.to_string())),
        (
            "max_bitrate",
            Some((cfg.max_bitrate_mbps.saturating_mul(1000)).to_string()),
        ),
        ("qp", Some(qp_val.to_string())),
        ("global_prep_cmd", Some(prep_json)),
    ];

    let managed_keys: HashSet<&str> = managed.iter().map(|(k, _)| *k).collect();
    let mut lines: Vec<String> = Vec::new();
    let mut seen: HashSet<String> = HashSet::new();

    for raw_line in existing.lines() {
        let trimmed = raw_line.trim();
        if trimmed.is_empty() || trimmed.starts_with('#') {
            lines.push(raw_line.to_string());
            continue;
        }
        if let Some((k_raw, _)) = trimmed.split_once('=') {
            let key = k_raw.trim();
            // Strip legacy invalid `output` key that causes Sunshine warning.
            if key == "output" {
                continue;
            }
            if managed_keys.contains(key) {
                if !seen.contains(key) {
                    seen.insert(key.to_string());
                    if let Some((_, Some(val))) = managed.iter().find(|(mk, _)| *mk == key) {
                        lines.push(format!("{key} = {val}"));
                    }
                }
                continue;
            }
        }
        lines.push(raw_line.to_string());
    }

    for (key, val_opt) in managed.drain(..) {
        if !seen.contains(key)
            && let Some(val) = val_opt
        {
            lines.push(format!("{key} = {val}"));
        }
    }

    let mut out = lines.join("\n");
    if !out.ends_with('\n') {
        out.push('\n');
    }
    out
}

fn sync_sunshine_conf(cfg: &RemoteDesktopConfig) -> io::Result<()> {
    let path = sunshine_conf_path();
    let existing = fs::read_to_string(&path).unwrap_or_default();
    let bin = paithosh_bin_for_prep();
    let (_, _, primary) = query_virtual_monitor();
    let merged = merge_sunshine_conf(&existing, cfg, &bin, &primary);
    util::force_atomic_write_text(&path, &merged)
}

fn pid_is_sunshine(pid: u32) -> bool {
    let Ok(comm) = fs::read_to_string(format!("/proc/{pid}/comm")) else {
        return false;
    };
    comm.trim().starts_with("sunshine")
}

fn read_sunshine_pid() -> Option<u32> {
    if let Ok(raw) = fs::read_to_string(sunshine_pid_path())
        && let Ok(pid) = raw.trim().parse::<u32>()
        && pid_is_sunshine(pid)
    {
        return Some(pid);
    }
    if let Ok(out) = Command::new("pgrep").args(["-x", "sunshine"]).output()
        && out.status.success()
    {
        let txt = String::from_utf8_lossy(&out.stdout);
        for line in txt.lines() {
            if let Ok(pid) = line.trim().parse::<u32>()
                && pid_is_sunshine(pid)
            {
                return Some(pid);
            }
        }
    }
    None
}

fn detect_host_ip() -> String {
    if let Ok(sock) = UdpSocket::bind("0.0.0.0:0")
        && sock.connect("1.1.1.1:80").is_ok()
        && let Ok(addr) = sock.local_addr()
    {
        let ip = addr.ip().to_string();
        if !ip.starts_with("127.") && ip != "0.0.0.0" {
            return ip;
        }
    }
    "127.0.0.1".to_string()
}

fn configured_primary_screen() -> Option<String> {
    let raw = fs::read_to_string(paithosh_config_dir().join("settings.json")).ok()?;
    let val: Value = serde_json::from_str(&raw).ok()?;
    val.get("primaryScreen")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(ToString::to_string)
}

fn pick_primary_monitor_name(mons: &[Value], preferred: Option<&str>) -> String {
    if let Some(pref) = preferred
        && !pref.is_empty()
        && pref != VIRTUAL_OUTPUT_NAME
        && mons
            .iter()
            .any(|m| m.get("name").and_then(Value::as_str) == Some(pref))
    {
        return pref.to_string();
    }
    for m in mons {
        let name = m.get("name").and_then(Value::as_str).unwrap_or("");
        if !name.is_empty() && name != VIRTUAL_OUTPUT_NAME {
            return name.to_string();
        }
    }
    String::new()
}

fn query_virtual_monitor() -> (bool, String, String) {
    let raw = env::var("HYPRLAND_INSTANCE_SIGNATURE")
        .ok()
        .filter(|s| !s.is_empty())
        .and_then(|sig| {
            let sock1 = util::runtime_dir().join("hypr").join(sig).join(".socket.sock");
            util::hypr_query(&sock1, b"j/monitors all", 300)
        });
    let Some(raw) = raw else {
        return (false, String::new(), String::new());
    };
    let Ok(mons) = serde_json::from_str::<Vec<Value>>(&raw) else {
        return (false, String::new(), String::new());
    };
    let primary = pick_primary_monitor_name(&mons, configured_primary_screen().as_deref());
    let mut virt_active = false;
    let mut virt_mode = String::new();
    for m in &mons {
        let name = m.get("name").and_then(|v| v.as_str()).unwrap_or("");
        if name == VIRTUAL_OUTPUT_NAME {
            virt_active = true;
            let w = m.get("width").and_then(|v| v.as_u64()).unwrap_or(0);
            let h = m.get("height").and_then(|v| v.as_u64()).unwrap_or(0);
            let hz = m
                .get("refreshRate")
                .and_then(|v| v.as_f64())
                .map(|r| r.round() as u64)
                .unwrap_or(60);
            if w > 0 && h > 0 {
                virt_mode = format!("{w} × {h} @ {hz}Hz");
            }
        }
    }
    (virt_active, virt_mode, primary)
}

fn api_call(
    port: u16,
    creds: &LocalCreds,
    method: &str,
    endpoint: &str,
    body: Option<&Value>,
) -> Result<Value, String> {
    let web_port = port.saturating_add(1);
    let url = format!("https://127.0.0.1:{web_port}{endpoint}");
    let mut cmd = Command::new("curl");
    cmd.args(["-skS", "--max-time", "4", "-X", method, "-K", "-"]);
    if let Some(json_body) = body {
        cmd.args([
            "-H",
            "Content-Type: application/json",
            "-d",
            &json_body.to_string(),
        ]);
    }
    cmd.arg(&url)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());

    let mut child = cmd
        .spawn()
        .map_err(|e| format!("failed to invoke curl: {e}"))?;
    if let Some(mut stdin) = child.stdin.take() {
        let cfg_line = format!("user = \"{}:{}\"\n", creds.username, creds.password);
        let _ = stdin.write_all(cfg_line.as_bytes());
    }
    let out = child
        .wait_with_output()
        .map_err(|e| format!("curl wait error: {e}"))?;
    if !out.status.success() {
        let err = String::from_utf8_lossy(&out.stderr);
        return Err(format!("API request failed: {}", err.trim()));
    }
    let raw = String::from_utf8_lossy(&out.stdout);
    if raw.trim().is_empty() {
        return Ok(json!({ "status": true }));
    }
    serde_json::from_str::<Value>(&raw)
        .map_err(|e| format!("invalid API JSON response: {e}"))
}

fn fetch_clients(port: u16, creds: &LocalCreds) -> Result<Vec<PairedClient>, String> {
    let val = api_call(port, creds, "GET", "/api/clients/list", None)?;
    let mut list = Vec::new();
    if let Some(arr) = val.get("named_certs").and_then(|v| v.as_array()) {
        for item in arr {
            let uuid = item
                .get("uuid")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            let name = item
                .get("name")
                .and_then(|v| v.as_str())
                .unwrap_or("Moonlight Client")
                .to_string();
            if !uuid.is_empty() {
                list.push(PairedClient { uuid, name });
            }
        }
    }
    Ok(list)
}

fn fetch_pending_pairings(port: u16, creds: &LocalCreds) -> Result<Vec<PendingPairing>, String> {
    let val = api_call(port, creds, "GET", "/api/pin", None)?;
    let mut list = Vec::new();
    if let Some(arr) = val.get("pairings").and_then(|v| v.as_array()) {
        for item in arr {
            let id = item
                .get("id")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            let name = item
                .get("name")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            let address = item
                .get("address")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            if !id.is_empty() {
                list.push(PendingPairing { id, name, address });
            }
        }
    }
    Ok(list)
}

pub fn validate_pin(pin: &str) -> Result<(), String> {
    if pin.len() == 4 && pin.bytes().all(|b| b.is_ascii_digit()) {
        Ok(())
    } else {
        Err("PIN must be exactly 4 digits".to_string())
    }
}

pub fn format_virtual_monitor_rule(
    cfg: &RemoteDesktopConfig,
    client_w: u32,
    client_h: u32,
    client_fps: u32,
    primary_name: &str,
) -> String {
    let mode = if cfg.vd_resolution_mode == "fixed" {
        let safe_res = if is_valid_vd_resolution(&cfg.vd_resolution) {
            cfg.vd_resolution.as_str()
        } else {
            "1920x1080"
        };
        if safe_res.contains('@') {
            safe_res.to_string()
        } else {
            format!("{safe_res}@{}", cfg.vd_refresh_rate)
        }
    } else {
        let w = if client_w >= 640 { client_w } else { 1920 };
        let h = if client_h >= 480 { client_h } else { 1080 };
        let fps = if client_fps >= 24 { client_fps } else { 60 };
        format!("{w}x{h}@{fps}")
    };

    let scale_str = format!("{:.2}", cfg.vd_scale)
        .trim_end_matches('0')
        .trim_end_matches('.')
        .to_string();
    let scale = if scale_str.is_empty() {
        "1".to_string()
    } else {
        scale_str
    };

    if cfg.vd_layout_mode == "mirror" && !primary_name.is_empty() {
        let pri = serde_json::to_string(primary_name).unwrap_or_else(|_| "\"\"".to_string());
        return format!(
            "hl.monitor({{ output = \"{VIRTUAL_OUTPUT_NAME}\", mode = \"{mode}\", position = \"auto\", scale = {scale}, mirror = {pri} }})"
        );
    }

    let pos = match cfg.vd_layout_mode.as_str() {
        "extend-left" => "auto-left",
        "extend-up" => "auto-up",
        "extend-down" => "auto-down",
        _ => "auto-right",
    };
    let tr = if cfg.vd_orientation == "portrait" {
        1
    } else {
        0
    };
    format!(
        "hl.monitor({{ output = \"{VIRTUAL_OUTPUT_NAME}\", disabled = false, mode = \"{mode}\", position = \"{pos}\", scale = {scale}, transform = {tr}, mirror = \"\" }})"
    )
}

fn cmd_status(args: &[String]) -> i32 {
    let light = args.iter().any(|a| a == "--light");
    let cfg = load_config();
    let sunshine_bin = find_sunshine_bin();
    let available = sunshine_bin.is_some();
    let pid = read_sunshine_pid();
    let running = pid.is_some();
    let (virtual_active, virtual_mode, _) = query_virtual_monitor();
    let host_ip = detect_host_ip();

    let mut api_ready = false;
    let mut paired_clients = Vec::new();
    let mut pending_pairings = Vec::new();
    if !light
        && running
        && let Ok(creds) = ensure_creds(sunshine_bin.as_deref())
        && let Ok(clients) = fetch_clients(cfg.port, &creds)
    {
        api_ready = true;
        paired_clients = clients;
        if let Ok(pending) = fetch_pending_pairings(cfg.port, &creds) {
            pending_pairings = pending;
        }
    }

    let out = json!({
        "available": available,
        "running": running,
        "pid": pid,
        "light": light,
        "apiReady": api_ready,
        "virtualActive": virtual_active,
        "virtualOutput": VIRTUAL_OUTPUT_NAME,
        "virtualMode": virtual_mode,
        "hostIp": host_ip,
        "port": cfg.port,
        "webUiPort": cfg.port.saturating_add(1),
        "pairedClients": paired_clients,
        "pendingPairings": pending_pairings,
        "config": cfg,
    });
    println!("{out}");
    0
}

fn start_sunshine(cfg: &RemoteDesktopConfig) -> Result<u32, String> {
    if let Some(pid) = read_sunshine_pid() {
        return Ok(pid);
    }
    let Some(bin) = find_sunshine_bin() else {
        return Err("sunshine binary not found".to_string());
    };
    ensure_creds(Some(&bin))?;
    sync_sunshine_conf(cfg).map_err(|e| format!("failed to sync sunshine.conf: {e}"))?;

    let log_path = sunshine_log_path();
    if let Some(parent) = log_path.parent() {
        let _ = fs::create_dir_all(parent);
    }
    let log_out = OpenOptions::new()
        .create(true)
        .append(true)
        .open(&log_path)
        .map_err(|e| format!("failed to open sunshine log: {e}"))?;
    let log_err = log_out
        .try_clone()
        .map_err(|e| format!("failed to clone log fd: {e}"))?;

    let mut cmd = Command::new(&bin);
    cmd.stdin(Stdio::null())
        .stdout(Stdio::from(log_out))
        .stderr(Stdio::from(log_err));
    unsafe {
        cmd.pre_exec(|| {
            libc::setsid();
            Ok(())
        });
    }
    let child = cmd
        .spawn()
        .map_err(|e| format!("failed to start sunshine: {e}"))?;
    let pid = child.id();
    let _ = util::force_atomic_write_text(&sunshine_pid_path(), &format!("{pid}\n"));

    // Brief wait so caller sees process settled
    for _ in 0..8 {
        if pid_is_sunshine(pid) {
            return Ok(pid);
        }
        thread::sleep(Duration::from_millis(120));
    }
    if pid_is_sunshine(pid) {
        Ok(pid)
    } else {
        Err("sunshine exited immediately after launch".to_string())
    }
}

fn stop_sunshine() -> Result<(), String> {
    if let Some(pid) = read_sunshine_pid() {
        unsafe {
            libc::kill(pid as libc::pid_t, libc::SIGTERM);
        }
        for _ in 0..20 {
            if !pid_is_sunshine(pid) {
                break;
            }
            thread::sleep(Duration::from_millis(100));
        }
        if pid_is_sunshine(pid) {
            unsafe {
                libc::kill(pid as libc::pid_t, libc::SIGKILL);
            }
            thread::sleep(Duration::from_millis(100));
        }
    }
    let _ = fs::remove_file(sunshine_pid_path());
    cleanup_virtual_and_inhibit(false);
    Ok(())
}

fn cmd_start() -> i32 {
    let cfg = load_config();
    match start_sunshine(&cfg) {
        Ok(pid) => {
            println!("{}", json!({ "ok": true, "pid": pid }));
            0
        }
        Err(e) => {
            println!("{}", json!({ "ok": false, "error": e }));
            1
        }
    }
}

fn cmd_stop() -> i32 {
    match stop_sunshine() {
        Ok(()) => {
            println!("{}", json!({ "ok": true }));
            0
        }
        Err(e) => {
            println!("{}", json!({ "ok": false, "error": e }));
            1
        }
    }
}

fn cmd_restart() -> i32 {
    let _ = stop_sunshine();
    thread::sleep(Duration::from_millis(200));
    cmd_start()
}

fn cmd_apply_config(args: &[String]) -> i32 {
    let mut json_arg: Option<String> = None;
    let mut restart = false;
    let mut use_stdin = false;

    for arg in args {
        if arg == "--restart" {
            restart = true;
        } else if arg == "-" || arg == "--stdin" {
            use_stdin = true;
        } else if json_arg.is_none() {
            json_arg = Some(arg.clone());
        }
    }

    let raw = if use_stdin || json_arg.is_none() {
        let mut buf = String::new();
        if io::stdin().read_to_string(&mut buf).is_err() {
            println!("{}", json!({ "ok": false, "error": "failed to read stdin" }));
            return 1;
        }
        buf
    } else {
        json_arg.unwrap_or_default()
    };

    let mut cfg: RemoteDesktopConfig = match serde_json::from_str(&raw) {
        Ok(c) => c,
        Err(e) => {
            println!("{}", json!({ "ok": false, "error": format!("invalid config JSON: {e}") }));
            return 1;
        }
    };
    sanitize_config(&mut cfg);

    let prev_mirror = load_config().vd_layout_mode == "mirror";
    let next_mirror = cfg.vd_layout_mode == "mirror";
    if prev_mirror != next_mirror {
        restart = true;
    }

    if let Err(e) = save_config(&cfg) {
        println!("{}", json!({ "ok": false, "error": format!("failed to save config: {e}") }));
        return 1;
    }
    if let Err(e) = sync_sunshine_conf(&cfg) {
        println!("{}", json!({ "ok": false, "error": format!("failed to update sunshine.conf: {e}") }));
        return 1;
    }

    // Hot-apply virtual display geometry if currently active (or create/remove virtual screen on mirror toggle)
    let (virt_active, _, primary) = query_virtual_monitor();
    if virt_active {
        if next_mirror {
            let _ = Command::new("hyprctl")
                .args(["output", "remove", VIRTUAL_OUTPUT_NAME])
                .output();
        } else {
            let rule = format_virtual_monitor_rule(&cfg, 1920, 1080, 60, &primary);
            let _ = Command::new("hyprctl")
                .args(["eval", &rule])
                .output();
        }
    } else if prev_mirror && !next_mirror && inhibit_pid_path().exists() {
        let create_out = Command::new("hyprctl")
            .args(["output", "create", "headless", VIRTUAL_OUTPUT_NAME])
            .output();
        if let Ok(out) = create_out
            && out.status.success()
        {
            thread::sleep(Duration::from_millis(200));
            let rule = format_virtual_monitor_rule(&cfg, 1920, 1080, 60, &primary);
            let _ = Command::new("hyprctl")
                .args(["eval", &rule])
                .output();
        }
    }

    if restart && read_sunshine_pid().is_some() {
        let _ = stop_sunshine();
        thread::sleep(Duration::from_millis(200));
        if let Err(e) = start_sunshine(&cfg) {
            println!("{}", json!({ "ok": false, "error": e }));
            return 1;
        }
    }

    println!("{}", json!({ "ok": true }));
    0
}

fn parse_flag_value(args: &[String], flag: &str) -> Option<String> {
    let mut i = 0;
    while i < args.len() {
        if args[i] == flag && i + 1 < args.len() {
            return Some(args[i + 1].clone());
        }
        if let Some(val) = args[i].strip_prefix(&format!("{flag}=")) {
            return Some(val.to_string());
        }
        i += 1;
    }
    None
}

fn cmd_pair(args: &[String]) -> i32 {
    let pin = parse_flag_value(args, "--pin").unwrap_or_default();
    let custom_name = parse_flag_value(args, "--name").unwrap_or_default();
    let mut pairing_id = parse_flag_value(args, "--pairing-id").unwrap_or_default();
    if let Err(e) = validate_pin(&pin) {
        println!("{}", json!({ "ok": false, "error": e }));
        return 2;
    }
    let cfg = load_config();
    let sunshine_bin = find_sunshine_bin();
    let creds = match ensure_creds(sunshine_bin.as_deref()) {
        Ok(c) => c,
        Err(e) => {
            println!("{}", json!({ "ok": false, "error": e }));
            return 1;
        }
    };

    let mut fallback_name = String::new();
    if pairing_id.trim().is_empty() {
        match fetch_pending_pairings(cfg.port, &creds) {
            Ok(pending) if !pending.is_empty() => {
                let latest = &pending[pending.len() - 1];
                pairing_id = latest.id.clone();
                if !latest.name.trim().is_empty() {
                    fallback_name = latest.name.trim().to_string();
                } else if !latest.address.trim().is_empty() {
                    fallback_name = format!("Moonlight ({})", latest.address.trim());
                }
            }
            Ok(_) => {
                println!(
                    "{}",
                    json!({
                        "ok": false,
                        "error": "No device waiting to pair — tap this PC in Moonlight first to get a PIN"
                    })
                );
                return 1;
            }
            Err(e) => {
                println!("{}", json!({ "ok": false, "error": e }));
                return 1;
            }
        }
    }

    let resolved_name = if !custom_name.trim().is_empty() {
        custom_name.trim().to_string()
    } else if !fallback_name.is_empty() {
        fallback_name
    } else {
        "Moonlight Device".to_string()
    };

    let payload = json!({
        "pairing_id": pairing_id.trim(),
        "pin": pin,
        "name": resolved_name
    });
    match api_call(cfg.port, &creds, "POST", "/api/pin", Some(&payload)) {
        Ok(resp) => {
            let status_ok = resp
                .get("status")
                .map(|v| v == true || v == "true")
                .unwrap_or(true);
            if status_ok {
                println!("{}", json!({ "ok": true, "name": resolved_name }));
                0
            } else {
                let msg = resp
                    .get("error")
                    .and_then(|v| v.as_str())
                    .unwrap_or("PIN did not match or pairing request expired");
                println!("{}", json!({ "ok": false, "error": msg }));
                1
            }
        }
        Err(e) => {
            println!("{}", json!({ "ok": false, "error": e }));
            1
        }
    }
}

fn cmd_clients() -> i32 {
    let cfg = load_config();
    let sunshine_bin = find_sunshine_bin();
    let creds = match ensure_creds(sunshine_bin.as_deref()) {
        Ok(c) => c,
        Err(e) => {
            println!("{}", json!({ "ok": false, "error": e }));
            return 1;
        }
    };
    match fetch_clients(cfg.port, &creds) {
        Ok(clients) => {
            println!("{}", json!({ "ok": true, "clients": clients }));
            0
        }
        Err(e) => {
            println!("{}", json!({ "ok": false, "error": e, "clients": [] }));
            1
        }
    }
}

fn cmd_unpair(args: &[String], all: bool) -> i32 {
    let cfg = load_config();
    let sunshine_bin = find_sunshine_bin();
    let creds = match ensure_creds(sunshine_bin.as_deref()) {
        Ok(c) => c,
        Err(e) => {
            println!("{}", json!({ "ok": false, "error": e }));
            return 1;
        }
    };
    let res = if all {
        api_call(cfg.port, &creds, "POST", "/api/clients/unpair-all", Some(&json!({})))
    } else {
        let Some(uuid) = parse_flag_value(args, "--uuid") else {
            println!("{}", json!({ "ok": false, "error": "missing --uuid" }));
            return 2;
        };
        api_call(
            cfg.port,
            &creds,
            "POST",
            "/api/clients/unpair",
            Some(&json!({ "uuid": uuid })),
        )
    };
    match res {
        Ok(_) => {
            println!("{}", json!({ "ok": true }));
            0
        }
        Err(e) => {
            println!("{}", json!({ "ok": false, "error": e }));
            1
        }
    }
}

fn cmd_reset_creds() -> i32 {
    let bin = find_sunshine_bin();
    match reset_creds_inner(bin.as_deref()) {
        Ok(_) => {
            if read_sunshine_pid().is_some() {
                let _ = stop_sunshine();
                thread::sleep(Duration::from_millis(200));
                let _ = start_sunshine(&load_config());
            }
            println!("{}", json!({ "ok": true }));
            0
        }
        Err(e) => {
            println!("{}", json!({ "ok": false, "error": e }));
            1
        }
    }
}

fn cmd_prep_connect() -> i32 {
    let cfg = load_config();
    let client_w = env::var("SUNSHINE_CLIENT_WIDTH")
        .ok()
        .and_then(|s| s.parse::<u32>().ok())
        .unwrap_or(1920);
    let client_h = env::var("SUNSHINE_CLIENT_HEIGHT")
        .ok()
        .and_then(|s| s.parse::<u32>().ok())
        .unwrap_or(1080);
    let client_fps = env::var("SUNSHINE_CLIENT_FPS")
        .ok()
        .and_then(|s| s.parse::<u32>().ok())
        .unwrap_or(60);

    let (_, _, primary) = query_virtual_monitor();

    // Clean any leftover virtual output before creating fresh
    let _ = Command::new("hyprctl")
        .args(["output", "remove", VIRTUAL_OUTPUT_NAME])
        .output();

    if cfg.vd_layout_mode == "mirror" {
        let target = if primary.is_empty() {
            "primary display"
        } else {
            primary.as_str()
        };
        notify_island(
            "Client Connected",
            &format!("Mirroring {target}"),
        );
        let w_str = client_w.to_string();
        let h_str = client_h.to_string();
        let fps_str = client_fps.to_string();
        qs_ipc_call(&["paithosh", "openVirtualDisplayModal", &w_str, &h_str, &fps_str]);
    } else {
        thread::sleep(Duration::from_millis(150));

        let create_out = Command::new("hyprctl")
            .args(["output", "create", "headless", VIRTUAL_OUTPUT_NAME])
            .output();
        if let Ok(out) = create_out
            && !out.status.success()
        {
            eprintln!(
                "paithosh remote-desktop: hyprctl output create failed: {}",
                String::from_utf8_lossy(&out.stderr)
            );
            return 1;
        }
        thread::sleep(Duration::from_millis(200));

        let rule = format_virtual_monitor_rule(&cfg, client_w, client_h, client_fps, &primary);
        let _ = Command::new("hyprctl")
            .args(["eval", &rule])
            .output();

        let mode_label = if cfg.vd_resolution_mode == "fixed" {
            format!("{} @ {}Hz", cfg.vd_resolution.replace('x', " × "), cfg.vd_refresh_rate)
        } else {
            format!("{client_w} × {client_h} @ {client_fps}Hz")
        };
        notify_island(
            "Client Connected",
            &format!("{mode_label} • Virtual display active"),
        );
    }

    // Kill stale inhibitor if any, then start fresh idle/sleep inhibitor
    kill_inhibit_pid();
    if let Some(inhibit_bin) = util::which("systemd-inhibit") {
        let mut cmd = Command::new(inhibit_bin);
        cmd.args([
            "--what=idle:sleep:handle-lid-switch",
            "--who=paithosh-remote",
            "--why=Remote desktop session",
            "--mode=block",
            "sleep",
            "infinity",
        ])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null());
        unsafe {
            cmd.pre_exec(|| {
                libc::setsid();
                Ok(())
            });
        }
        if let Ok(child) = cmd.spawn() {
            let _ = util::force_atomic_write_text(&inhibit_pid_path(), &format!("{}\n", child.id()));
        }
    }
    0
}

fn kill_inhibit_pid() {
    if let Ok(raw) = fs::read_to_string(inhibit_pid_path())
        && let Ok(pid) = raw.trim().parse::<u32>()
        && pid > 1
        && let Ok(cmdline) = fs::read(format!("/proc/{pid}/cmdline"))
    {
        let cmdline_str = String::from_utf8_lossy(&cmdline);
        if cmdline_str.contains("systemd-inhibit") && cmdline_str.contains("paithosh-remote") {
            unsafe {
                libc::kill(pid as libc::pid_t, libc::SIGTERM);
            }
        }
    }
    let _ = fs::remove_file(inhibit_pid_path());
}

fn cleanup_virtual_and_inhibit(lock_if_configured: bool) {
    kill_inhibit_pid();
    let _ = Command::new("hyprctl")
        .args(["output", "remove", VIRTUAL_OUTPUT_NAME])
        .output();
    if lock_if_configured {
        let cfg = load_config();
        if cfg.lock_on_disconnect {
            let locked = Command::new("qs")
                .args(["ipc", "call", "lock", "lock"])
                .status()
                .map(|s| s.success())
                .unwrap_or(false);
            if !locked {
                let _ = Command::new("loginctl").args(["lock-session"]).status();
            }
        }
    }
}

fn qs_ipc_call(call_args: &[&str]) {
    let mut tried_repo = false;
    if let Some(root) = util::resolve_repo_root() {
        let shell_dir = root.join("shell");
        if shell_dir.is_dir() {
            tried_repo = true;
            let shell_dir_str = shell_dir.to_string_lossy().to_string();
            let mut args = vec!["ipc", "-p", &shell_dir_str, "call"];
            args.extend_from_slice(call_args);
            let ok = Command::new("qs")
                .args(&args)
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status()
                .map(|s| s.success())
                .unwrap_or(false);
            if ok {
                return;
            }
        }
    }
    if !tried_repo {
        let mut args = vec!["ipc", "call"];
        args.extend_from_slice(call_args);
        let _ = Command::new("qs")
            .args(&args)
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
    }
}

fn notify_island(title: &str, body: &str) {
    qs_ipc_call(&["paithosh", "triggerNotif", "Remote Desktop", title, body]);
}

fn cmd_prep_disconnect() -> i32 {
    cleanup_virtual_and_inhibit(true);
    notify_island("Client Disconnected", "Virtual display removed");
    0
}

fn print_help() {
    println!(
        "paithosh remote-desktop — Sunshine & Hyprland Virtual Display manager\n\n\
         USAGE:\n\
           paithosh remote-desktop <ACTION> [ARGS...]\n\n\
         ACTIONS:\n\
           status                         Print JSON status, host IP, paired clients & config\n\
           start | stop | restart         Manage Sunshine daemon\n\
           apply-config <json> [--restart] Save config, sync sunshine.conf, hot-apply virtual display\n\
           pair --pin <4-digits> --name <name>  Pair a Moonlight client via Sunshine local API\n\
           clients                        List paired clients\n\
           unpair --uuid <uuid>           Remove a paired client\n\
           unpair-all                     Remove all paired clients\n\
           reset-creds                    Regenerate local Sunshine API credentials\n\
           prep-connect                   Create PAITHOSH-VIRTUAL 2nd screen & inhibit sleep\n\
           prep-disconnect                Remove PAITHOSH-VIRTUAL, release inhibitor & optional lock"
    );
}

pub fn run(args: &[String]) -> i32 {
    if args.is_empty() || args[0] == "-h" || args[0] == "--help" {
        print_help();
        return 0;
    }
    match args[0].as_str() {
        "status" => cmd_status(&args[1..]),
        "start" => cmd_start(),
        "stop" => cmd_stop(),
        "restart" => cmd_restart(),
        "apply-config" => cmd_apply_config(&args[1..]),
        "pair" => cmd_pair(&args[1..]),
        "clients" => cmd_clients(),
        "unpair" => cmd_unpair(&args[1..], false),
        "unpair-all" => cmd_unpair(&args[1..], true),
        "reset-creds" => cmd_reset_creds(),
        "prep-connect" => cmd_prep_connect(),
        "prep-disconnect" => cmd_prep_disconnect(),
        other => {
            eprintln!("paithosh remote-desktop: unknown action '{other}'");
            2
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_validate_pin() {
        assert!(validate_pin("0000").is_ok());
        assert!(validate_pin("4829").is_ok());
        assert!(validate_pin("123").is_err());
        assert!(validate_pin("12345").is_err());
        assert!(validate_pin("12a4").is_err());
        assert!(validate_pin("").is_err());
    }

    #[test]
    fn test_merge_sunshine_conf_preserves_custom_and_strips_legacy() {
        let existing = "\
# user comment
fps = 120
output = eDP-1
capture = kwin
origin_web_ui_allowed = wan
";
        let cfg = RemoteDesktopConfig {
            preset: "high_quality".to_string(),
            require_lan_encryption: true,
            web_ui_local_only: true,
            upnp_enabled: false,
            encoder: "vaapi".to_string(),
            capture: "wlr".to_string(),
            port: 47989,
            max_bitrate_mbps: 40,
            ..Default::default()
        };
        let merged = merge_sunshine_conf(existing, &cfg, "/home/u/.local/bin/paithosh", "eDP-1");
        assert!(merged.contains("# user comment"));
        assert!(merged.contains("fps = 120"));
        assert!(!merged.contains("\noutput = eDP-1"));
        assert!(merged.contains("capture = wlr"));
        assert!(merged.contains("output_name = PAITHOSH-VIRTUAL"));
        assert!(merged.contains("origin_web_ui_allowed = pc"));
        assert!(merged.contains("lan_encryption_mode = 2"));
        assert!(merged.contains("max_bitrate = 40000"));
        assert!(merged.contains("qp = 20"));
        assert!(merged.contains("paithosh __internal remote-desktop prep-connect"));
        assert!(merged.contains("paithosh __internal remote-desktop prep-disconnect"));

        let mirror_cfg = RemoteDesktopConfig {
            vd_layout_mode: "mirror".to_string(),
            ..cfg
        };
        let merged_mirror = merge_sunshine_conf(existing, &mirror_cfg, "/home/u/.local/bin/paithosh", "eDP-1");
        assert!(merged_mirror.contains("output_name = eDP-1"));
        assert!(!merged_mirror.contains("output_name = PAITHOSH-VIRTUAL"));
    }

    #[test]
    fn test_format_virtual_monitor_rule_modes() {
        let mut cfg = RemoteDesktopConfig::default();
        assert_eq!(
            format_virtual_monitor_rule(&cfg, 2560, 1440, 120, "eDP-1"),
            "hl.monitor({ output = \"PAITHOSH-VIRTUAL\", disabled = false, mode = \"2560x1440@120\", position = \"auto-right\", scale = 1, transform = 0, mirror = \"\" })"
        );

        cfg.vd_layout_mode = "extend-left".to_string();
        cfg.vd_scale = 1.25;
        cfg.vd_orientation = "portrait".to_string();
        assert_eq!(
            format_virtual_monitor_rule(&cfg, 1920, 1080, 60, "eDP-1"),
            "hl.monitor({ output = \"PAITHOSH-VIRTUAL\", disabled = false, mode = \"1920x1080@60\", position = \"auto-left\", scale = 1.25, transform = 1, mirror = \"\" })"
        );

        cfg.vd_layout_mode = "extend-up".to_string();
        assert!(format_virtual_monitor_rule(&cfg, 1920, 1080, 60, "eDP-1").contains("position = \"auto-up\""));

        cfg.vd_layout_mode = "extend-down".to_string();
        assert!(format_virtual_monitor_rule(&cfg, 1920, 1080, 60, "eDP-1").contains("position = \"auto-down\""));

        cfg.vd_layout_mode = "mirror".to_string();
        cfg.vd_resolution_mode = "fixed".to_string();
        cfg.vd_resolution = "1280x720".to_string();
        cfg.vd_refresh_rate = 90;
        assert_eq!(
            format_virtual_monitor_rule(&cfg, 2560, 1440, 120, "eDP-1"),
            "hl.monitor({ output = \"PAITHOSH-VIRTUAL\", mode = \"1280x720@90\", position = \"auto\", scale = 1.25, mirror = \"eDP-1\" })"
        );
    }

    #[test]
    fn test_config_roundtrip() {
        let cfg = RemoteDesktopConfig::default();
        let s = serde_json::to_string(&cfg).unwrap();
        let back: RemoteDesktopConfig = serde_json::from_str(&s).unwrap();
        assert_eq!(cfg, back);
    }

    #[test]
    fn test_pick_primary_monitor_name() {
        let mons = vec![
            json!({ "name": "eDP-1" }),
            json!({ "name": "HDMI-A-1" }),
            json!({ "name": "PAITHOSH-VIRTUAL" }),
        ];
        assert_eq!(pick_primary_monitor_name(&mons, Some("HDMI-A-1")), "HDMI-A-1");
        assert_eq!(pick_primary_monitor_name(&mons, Some("DP-9")), "eDP-1");
        assert_eq!(pick_primary_monitor_name(&mons, Some("PAITHOSH-VIRTUAL")), "eDP-1");
        assert_eq!(pick_primary_monitor_name(&mons, None), "eDP-1");
    }

    #[test]
    fn test_vd_resolution_validation_blocks_lua_injection() {
        assert!(is_valid_vd_resolution("1920x1080"));
        assert!(is_valid_vd_resolution("2560x1440@120"));
        assert!(is_valid_vd_resolution("1920x1080@59.94"));
        assert!(!is_valid_vd_resolution("1920x1080\"}}); os.execute(\"id\") --"));
        assert!(!is_valid_vd_resolution("0x0"));
        assert!(!is_valid_vd_resolution("abcxdef"));
        assert!(!is_valid_vd_resolution("1920x1080@999"));

        let mut cfg = RemoteDesktopConfig {
            vd_resolution_mode: "fixed".to_string(),
            vd_resolution: "1920x1080\"}}); os.execute(\"id\") --".to_string(),
            ..RemoteDesktopConfig::default()
        };
        sanitize_config(&mut cfg);
        assert_eq!(cfg.vd_resolution, "1920x1080");
    }
}
