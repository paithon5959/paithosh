use std::collections::HashSet;
use std::env;
use std::fs;
use std::io::{self, BufRead, BufReader, Read, Write};
use std::os::unix::net::UnixStream;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::atomic::Ordering;
use std::thread;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use chrono::{Local, Timelike};
use rand::Rng;
use serde_json::{Map, Value, json};

use crate::util::{atomic_write_text, home_dir, install_term_flag, runtime_dir};

const DEFAULT_CLIENT_ID: &str = "920711890211053579";
const DEFAULT_LARGE_IMAGE: &str = "paithosh";
const OP_HANDSHAKE: u32 = 0;
const OP_FRAME: u32 = 1;
const OP_CLOSE: u32 = 2;

fn find_repo_root() -> Option<PathBuf> {
    let env_root = env::var("PAISHO_REPO_ROOT").unwrap_or_default();
    let trimmed = env_root.trim();
    if !trimmed.is_empty() {
        let p = PathBuf::from(trimmed);
        if p.join(".git").exists() {
            return Some(p);
        }
    }
    let exe = env::current_exe().ok()?;
    let real = fs::canonicalize(&exe).unwrap_or(exe);
    let mut cur = real.parent()?;
    for _ in 0..6 {
        if cur.join(".git").exists() {
            return Some(cur.to_path_buf());
        }
        cur = cur.parent()?;
    }
    None
}

fn resolve_paithosh_version() -> String {
    if let Some(root) = find_repo_root()
        && let Ok(out) = Command::new("git")
            .args(["-C", &root.to_string_lossy(), "describe", "--tags", "--always"])
            .output()
        && out.status.success()
    {
        let ver = String::from_utf8_lossy(&out.stdout).trim().to_string();
        if !ver.is_empty() {
            return ver;
        }
    }
    env!("CARGO_PKG_VERSION").to_string()
}

fn emit(ctx: Option<&crate::daemon::WorkerCtx>, payload: &Value) {
    let line = serde_json::to_string(payload).unwrap();
    if let Some(c) = ctx {
        c.emit(&line);
    } else {
        println!("{line}");
        let _ = io::stdout().flush();
    }
}

fn emit_status(
    ctx: Option<&crate::daemon::WorkerCtx>,
    discord_running: bool,
    connected: bool,
    details: &str,
    state: &str,
    yielding: bool,
    version: &str,
    start_ts: u64,
) {
    emit(ctx, &json!({
        "type": "status",
        "discord_running": discord_running,
        "connected": connected,
        "yielding": yielding,
        "details": details,
        "state": state,
        "version": version,
        "start_ts": start_ts,
    }));
}

fn load_config(path: &Path, mut cfg: Map<String, Value>) -> Map<String, Value> {
    if path.is_file()
        && let Ok(raw) = fs::read_to_string(path)
        && let Ok(Value::Object(saved)) = serde_json::from_str::<Value>(&raw)
    {
        for (k, v) in saved {
            cfg.insert(k, v);
        }
    }
    cfg
}

fn save_config(path: &Path, cfg: &Map<String, Value>) {
    if let Ok(pretty) = serde_json::to_string_pretty(&Value::Object(cfg.clone())) {
        let _ = atomic_write_text(path, &pretty);
    }
}

fn find_ipc_sockets() -> Vec<PathBuf> {
    let override_dir = env::var("PAITHOSH_DISCORD_IPC_DIR").unwrap_or_default();
    let trimmed = override_dir.trim();
    let search_dirs: Vec<PathBuf> = if !trimmed.is_empty() {
        vec![PathBuf::from(trimmed)]
    } else {
        let rt = runtime_dir();
        vec![
            rt.clone(),
            PathBuf::from("/tmp"),
            rt.join("app").join("com.discordapp.Discord"),
            rt.join("app").join("dev.vencord.Vesktop"),
            rt.join("snap.discord"),
        ]
    };

    let mut found = Vec::new();
    for base in search_dirs {
        if !base.is_dir() {
            continue;
        }
        for i in 0..10 {
            let p = base.join(format!("discord-ipc-{i}"));
            if p.exists() {
                found.push(p);
            }
        }
    }
    found
}

fn count_ipc_connections(socket_paths: &[PathBuf]) -> usize {
    if socket_paths.is_empty() {
        return 0;
    }
    let mut targets: HashSet<String> = HashSet::new();
    for p in socket_paths {
        targets.insert(p.to_string_lossy().into_owned());
        if let Ok(real) = fs::canonicalize(p) {
            targets.insert(real.to_string_lossy().into_owned());
        }
    }
    let Ok(raw) = fs::read_to_string("/proc/net/unix") else {
        return 0;
    };
    let mut count = 0usize;
    for line in raw.lines().skip(1) {
        let parts: Vec<&str> = line.split_whitespace().collect();
        if parts.len() >= 8 && parts[5] == "03" {
            let path = parts[7..].join(" ");
            if targets.contains(path.trim()) {
                count += 1;
            }
        }
    }
    count
}

fn send_packet(sock: &mut UnixStream, opcode: u32, payload: &Value) -> io::Result<()> {
    let data = serde_json::to_vec(payload).map_err(io::Error::other)?;
    let mut pkt = Vec::with_capacity(8 + data.len());
    pkt.extend_from_slice(&opcode.to_le_bytes());
    pkt.extend_from_slice(&(data.len() as u32).to_le_bytes());
    pkt.extend_from_slice(&data);
    sock.write_all(&pkt)?;
    sock.flush()
}

fn recv_packet(sock: &mut UnixStream) -> io::Result<(u32, Value)> {
    let mut hdr = [0u8; 8];
    sock.read_exact(&mut hdr)?;
    let opcode = u32::from_le_bytes(hdr[0..4].try_into().unwrap());
    let length = u32::from_le_bytes(hdr[4..8].try_into().unwrap()) as usize;
    if length > 4 * 1024 * 1024 {
        return Err(io::Error::new(io::ErrorKind::InvalidData, "IPC packet too big"));
    }
    let mut body = vec![0u8; length];
    sock.read_exact(&mut body)?;
    let val = serde_json::from_slice(&body)
        .map_err(|e| io::Error::new(io::ErrorKind::InvalidData, e))?;
    Ok((opcode, val))
}

fn compositor_display_name() -> &'static str {
    if !env::var("HYPRLAND_INSTANCE_SIGNATURE")
        .unwrap_or_default()
        .is_empty()
    {
        return "Hyprland";
    }
    let forced = env::var("PAISHO_COMPOSITOR")
        .unwrap_or_default()
        .to_ascii_lowercase();
    if forced == "mangowm" {
        return "MangoWM";
    }
    let desk = env::var("XDG_CURRENT_DESKTOP")
        .unwrap_or_default()
        .to_ascii_lowercase();
    if desk.contains("mango") {
        return "MangoWM";
    }
    "Wayland"
}

fn get_active_window() -> String {
    if env::var("HYPRLAND_INSTANCE_SIGNATURE")
        .unwrap_or_default()
        .is_empty()
    {
        let path = crate::util::runtime_dir().join("paithosh-toplevel-state.json");
        let Ok(raw) = fs::read_to_string(path) else {
            return String::new();
        };
        let Ok(data) = serde_json::from_str::<Value>(raw.trim()) else {
            return String::new();
        };
        let cls = data
            .get("activeAppId")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .trim();
        if !cls.is_empty() {
            return cls.chars().take(28).collect();
        }
        let title = data
            .get("activeTitle")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .trim();
        return title.chars().take(28).collect();
    }
    let Ok(out) = Command::new("hyprctl").args(["activewindow", "-j"]).output() else {
        return String::new();
    };
    if !out.status.success() {
        return String::new();
    }
    let text = String::from_utf8_lossy(&out.stdout);
    let Ok(data) = serde_json::from_str::<Value>(text.trim()) else {
        return String::new();
    };
    let cls = data
        .get("class")
        .or_else(|| data.get("initialClass"))
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .trim();
    if !cls.is_empty() {
        return cls.chars().take(28).collect();
    }
    let title = data.get("title").and_then(|v| v.as_str()).unwrap_or("").trim();
    title.chars().take(28).collect()
}

fn get_system_uptime() -> String {
    let Ok(raw) = fs::read_to_string("/proc/uptime") else {
        return String::new();
    };
    let Some(first) = raw.split_whitespace().next() else {
        return String::new();
    };
    let Ok(secs_f) = first.parse::<f64>() else {
        return String::new();
    };
    let secs = secs_f as u64;
    let days = secs / 86400;
    let rem = secs % 86400;
    let hours = rem / 3600;
    let mins = (rem % 3600) / 60;
    if days > 0 {
        format!("up {days}d {hours}h")
    } else if hours > 0 {
        format!("up {hours}h {mins}m")
    } else {
        format!("up {mins}m")
    }
}

fn cfg_str(cfg: &Map<String, Value>, key: &str, default: &str) -> String {
    match cfg.get(key) {
        None | Some(Value::Null) => default.to_string(),
        Some(Value::String(s)) => s.clone(),
        Some(other) => other.to_string(),
    }
}

fn cfg_bool(cfg: &Map<String, Value>, key: &str, default: bool) -> bool {
    match cfg.get(key) {
        None => default,
        Some(Value::Null) => false,
        Some(Value::Bool(b)) => *b,
        Some(Value::Number(n)) => n.as_f64().unwrap_or(0.0) != 0.0,
        Some(Value::String(s)) => !s.is_empty(),
        _ => default,
    }
}

fn pick_from_options(options: &[(&str, &str)], last_pair: Option<&(String, String)>) -> (String, String) {
    let mut pool: Vec<(&str, &str)> = options
        .iter()
        .copied()
        .filter(|(d, s)| match last_pair {
            Some((ld, ls)) => !(d == ld && s == ls),
            None => true,
        })
        .collect();
    if pool.is_empty() {
        pool.extend_from_slice(options);
    }
    let idx = rand::thread_rng().gen_range(0..pool.len());
    (pool[idx].0.to_string(), pool[idx].1.to_string())
}

fn get_status_for_config(cfg: &Map<String, Value>, last_pair: Option<&(String, String)>) -> (String, String) {
    let preset = cfg_str(cfg, "preset", "auto");
    let theme = cfg_str(cfg, "theme", "").trim().to_string();
    let show_theme = cfg_bool(cfg, "showTheme", true);

    let (mut details, mut state) = if preset == "custom" {
        let now_str = Local::now().format("%H:%M").to_string();
        let win = {
            let w = get_active_window();
            if w.is_empty() { "desktop".to_string() } else { w }
        };
        let up = {
            let u = get_system_uptime();
            if u.is_empty() { "up 0m".to_string() } else { u }
        };
        let thm = if theme.is_empty() {
            "Paithosh".to_string()
        } else {
            theme.clone()
        };
        let raw_d = cfg_str(cfg, "customDetails", "");
        let raw_s = cfg_str(cfg, "customState", "");
        let mut d = if raw_d.trim().is_empty() {
            "Running Paithosh".to_string()
        } else {
            raw_d.trim().to_string()
        };
        let mut s = if raw_s.trim().is_empty() {
            format!("Wayland \u{2022} {}", compositor_display_name())
        } else {
            raw_s.trim().to_string()
        };
        for (k, v) in [
            ("{window}", win.as_str()),
            ("{uptime}", up.as_str()),
            ("{theme}", thm.as_str()),
            ("{time}", now_str.as_str()),
        ] {
            d = d.replace(k, v);
            s = s.replace(k, v);
        }
        (d, s)
    } else if preset == "larper" {
        pick_from_options(
            &[
                ("Compiling kernel with -O3 -funroll-loops", "0.2ms bar latency verified"),
                ("Editing Hyprland dotfiles (again)", "Definitely productive right now"),
                ("I use Fedora btw", "Former KDE enjoyer in disguise"),
                ("Vibecoding a Wayland shell", "Zero bloat, maximum ego"),
                ("Tuning spring physics at 240Hz", "Peak Linux larper energy"),
                ("Inspecting /proc/meminfo for fun", "Minimalism is a lifestyle"),
            ],
            last_pair,
        )
    } else if preset == "satire" {
        pick_from_options(
            &[
                ("Entirely vibecoded shell", "Built purely to mess around"),
                ("Poking fun at ricing ego", "Actually daily-driving KDE"),
                ("Maintaining this on pure whim", "PRs closed without comment"),
                ("Absurd personal DIY shell", "Fedora user, priorities shifted"),
            ],
            last_pair,
        )
    } else if preset == "minimal" {
        (
            "Paithosh".to_string(),
            format!("Wayland \u{2022} {}", compositor_display_name()),
        )
    } else if preset == "music" {
        let m_title = cfg_str(cfg, "musicTitle", "").trim().to_string();
        let m_artist = cfg_str(cfg, "musicArtist", "").trim().to_string();
        let m_playing = cfg_bool(cfg, "musicPlaying", false);
        let m_source = cfg_str(cfg, "musicSource", "").trim().to_string();
        if !m_title.is_empty() {
            let prefix = if m_playing { "Listening to" } else { "Paused:" };
            let d = format!("{prefix} {m_title}");
            let s = if !m_artist.is_empty() {
                format!("by {m_artist}")
            } else if !m_source.is_empty() {
                format!("via {m_source}")
            } else {
                "Paithosh Music".to_string()
            };
            (d, s)
        } else {
            ("Paithosh Music".to_string(), "Idle \u{2022} Ready to spin".to_string())
        }
    } else if preset == "dj" {
        pick_from_options(
            &[
                ("Crate digging on Mixcloud", "Sidechain RMS ducking active"),
                ("Spinning DJ sets in Wayland", "Smooth audio ducking \u{2022} Paithosh"),
                ("Vibing to Mixcloud streams", "Zero-latency media island"),
                ("Mixing beats on Hyprland", "Hybrid sidechain RMS audio"),
                ("Late night Mixcloud session", "Auto-ducking on notifications"),
            ],
            last_pair,
        )
    } else {
        let hour = Local::now().hour();
        let opts: &[(&str, &str)] = if (5..9).contains(&hour) {
            &[
                ("Booting up the day", "Fresh Hyprland session"),
                ("Morning coffee & rice", "Paithosh"),
                ("Early bird on Linux", "Ready to build"),
            ]
        } else if (9..12).contains(&hour) {
            &[
                ("In the zone", "Crafting on Hyprland"),
                ("Morning productivity", "Paithosh"),
                ("Building cool things", "Wayland \u{2022} Quickshell"),
            ]
        } else if (12..14).contains(&hour) {
            &[
                ("Lunch break mode", "BRB, refueling"),
                ("Recharging batteries", "Idle on Paithosh"),
            ]
        } else if (14..18).contains(&hour) {
            &[
                ("Deep work session", "Paithosh"),
                ("Tweaking pixels & shaders", "Hyprland desktop"),
                ("Afternoon flow", "Wayland \u{2022} Quickshell"),
            ]
        } else if (18..22).contains(&hour) {
            &[
                ("Evening chill", "Vibing on Linux"),
                ("Music & terminal", "Paithosh"),
                ("Winding down", "Hyprland desktop"),
            ]
        } else if hour >= 22 || hour < 1 {
            &[
                ("Night owl session", "Late night rice"),
                ("Quiet hours on Linux", "Paithosh"),
            ]
        } else {
            &[
                ("3AM debugging energy", "Why does this work?"),
                ("Still awake on Hyprland", "Send coffee"),
            ]
        };
        pick_from_options(opts, last_pair)
    };

    if show_theme && !theme.is_empty() && !cfg_str(cfg, "customState", "").contains("{theme}") {
        state = format!("{state} \u{2022} {theme}");
    }
    let _ = &mut details;
    (details, state)
}

fn uuid_v4() -> String {
    let mut b = [0u8; 16];
    rand::thread_rng().fill(&mut b);
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    format!(
        "{:02x}{:02x}{:02x}{:02x}-{:02x}{:02x}-{:02x}{:02x}-{:02x}{:02x}-{:02x}{:02x}{:02x}{:02x}{:02x}{:02x}",
        b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]
    )
}

fn build_activity(
    start_ts: u64,
    details: &str,
    state: &str,
    show_elapsed: bool,
    large_image: &str,
    large_text: Option<&str>,
) -> Value {
    let mut activity = json!({
        "details": details,
        "state": state,
        "instance": false,
    });
    if show_elapsed {
        activity["timestamps"] = json!({"start": start_ts});
    }
    let img = large_image.trim();
    if !img.is_empty() {
        let mut assets = json!({
            "large_image": img,
        });
        if let Some(txt) = large_text.map(str::trim).filter(|s| !s.is_empty()) {
            assets["large_text"] = json!(txt);
        }
        activity["assets"] = assets;
    }
    activity
}

fn set_activity(
    sock: &mut UnixStream,
    start_ts: u64,
    details: &str,
    state: &str,
    show_elapsed: bool,
    large_image: &str,
    large_text: Option<&str>,
) -> io::Result<()> {
    let activity = build_activity(start_ts, details, state, show_elapsed, large_image, large_text);
    let payload = json!({
        "cmd": "SET_ACTIVITY",
        "args": {
            "pid": unsafe { libc::getpid() },
            "activity": activity,
        },
        "nonce": uuid_v4(),
    });
    send_packet(sock, OP_FRAME, &payload)?;
    let _ = recv_packet(sock)?;
    Ok(())
}

fn poll_stdin_commands(
    stdin_reader: &mut BufReader<io::Stdin>,
    stdin_closed: &mut bool,
    timeout_sec: f64,
) -> Vec<Map<String, Value>> {
    let mut cmds = Vec::new();
    let timeout_ms = (timeout_sec.max(0.0) * 1000.0) as i32;
    if *stdin_closed {
        if timeout_ms > 0 {
            thread::sleep(Duration::from_millis(timeout_ms as u64));
        }
        return cmds;
    }

    if !stdin_reader.buffer().is_empty() {
        let mut line = String::new();
        if let Ok(n) = stdin_reader.read_line(&mut line) {
            if n == 0 {
                *stdin_closed = true;
            } else if let Ok(Value::Object(obj)) = serde_json::from_str::<Value>(line.trim()) {
                cmds.push(obj);
            }
        }
        return cmds;
    }

    let mut pfd = libc::pollfd {
        fd: 0,
        events: libc::POLLIN,
        revents: 0,
    };
    let rc = unsafe { libc::poll(&mut pfd, 1, timeout_ms) };
    if rc <= 0 {
        return cmds;
    }
    if (pfd.revents & (libc::POLLIN | libc::POLLHUP)) != 0 {
        let mut line = String::new();
        match stdin_reader.read_line(&mut line) {
            Ok(0) => {
                *stdin_closed = true;
            }
            Ok(_) => {
                let trimmed = line.trim();
                if !trimmed.is_empty()
                    && let Ok(Value::Object(obj)) = serde_json::from_str::<Value>(trimmed)
                {
                    cmds.push(obj);
                }
            }
            Err(_) => {}
        }
    }
    cmds
}

fn poll_channel_commands(
    rx: &std::sync::mpsc::Receiver<String>,
    closed: &mut bool,
    timeout_sec: f64,
) -> Vec<Map<String, Value>> {
    use std::sync::mpsc::RecvTimeoutError;
    let mut cmds = Vec::new();
    if *closed {
        return cmds;
    }
    let dur = Duration::from_secs_f64(timeout_sec.max(0.0));
    match rx.recv_timeout(dur) {
        Ok(line) => {
            let trimmed = line.trim();
            if !trimmed.is_empty()
                && let Ok(Value::Object(obj)) = serde_json::from_str::<Value>(trimmed)
            {
                cmds.push(obj);
            }
            while let Ok(more) = rx.try_recv() {
                let t = more.trim();
                if !t.is_empty()
                    && let Ok(Value::Object(obj)) = serde_json::from_str::<Value>(t)
                {
                    cmds.push(obj);
                }
            }
        }
        Err(RecvTimeoutError::Timeout) => {}
        Err(RecvTimeoutError::Disconnected) => {
            *closed = true;
        }
    }
    cmds
}

pub fn run(args: &[String]) -> i32 {
    run_impl(args, None)
}

pub fn run_worker(args: &[String], ctx: crate::daemon::WorkerCtx) -> i32 {
    run_impl(args, Some(ctx))
}

fn run_impl(args: &[String], mut ctx: Option<crate::daemon::WorkerCtx>) -> i32 {
    let mut client_id_arg = String::new();
    let mut theme_arg = String::new();
    let mut config_file_arg = home_dir()
        .join(".config")
        .join("paithosh")
        .join("discord-rpc.json")
        .to_string_lossy()
        .into_owned();
    let mut poll_interval: f64 = 2.0;

    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--client-id" if i + 1 < args.len() => {
                client_id_arg = args[i + 1].clone();
                i += 2;
            }
            "--theme" if i + 1 < args.len() => {
                theme_arg = args[i + 1].clone();
                i += 2;
            }
            "--config-file" if i + 1 < args.len() => {
                config_file_arg = args[i + 1].clone();
                i += 2;
            }
            "--poll-interval" if i + 1 < args.len() => {
                poll_interval = args[i + 1].parse::<f64>().unwrap_or(2.0);
                i += 2;
            }
            _ => return 2,
        }
    }

    let rx_chan = ctx.as_mut().and_then(|c| c.rx.take());
    let term: &std::sync::atomic::AtomicBool = match ctx.as_ref() {
        Some(c) => c.stop.as_ref(),
        None => install_term_flag(),
    };
    let env_cid = env::var("PAITHOSH_DISCORD_CLIENT_ID").unwrap_or_else(|_| DEFAULT_CLIENT_ID.to_string());
    let mut defaults = Map::new();
    defaults.insert("enabled".into(), Value::Bool(true));
    defaults.insert("yieldToOtherRpc".into(), Value::Bool(true));
    defaults.insert("preset".into(), Value::String("auto".into()));
    defaults.insert("customDetails".into(), Value::String("Compiling kernel with -O3".into()));
    defaults.insert("customState".into(), Value::String("I use Fedora btw".into()));
    defaults.insert("showTheme".into(), Value::Bool(true));
    defaults.insert("showElapsed".into(), Value::Bool(true));
    defaults.insert("showVersion".into(), Value::Bool(true));
    defaults.insert("largeImage".into(), Value::String(DEFAULT_LARGE_IMAGE.into()));
    defaults.insert("showActiveWindow".into(), Value::Bool(false));
    defaults.insert("showUptime".into(), Value::Bool(false));
    defaults.insert("updateInterval".into(), json!(60));
    defaults.insert("clientId".into(), Value::String(env_cid));
    defaults.insert("theme".into(), Value::String(theme_arg.clone()));

    let version = resolve_paithosh_version();
    let config_path = PathBuf::from(&config_file_arg);
    let mut cfg = load_config(&config_path, defaults);
    if !client_id_arg.is_empty() {
        cfg.insert("clientId".into(), Value::String(client_id_arg));
    }
    if !theme_arg.is_empty() {
        cfg.insert("theme".into(), Value::String(theme_arg));
    }
    if cfg_str(&cfg, "clientId", "").is_empty() {
        cfg.insert("clientId".into(), Value::String(DEFAULT_CLIENT_ID.to_string()));
    }

    let start_ts = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0);
    emit(
        ctx.as_ref(),
        &json!({"type": "config", "config": Value::Object(cfg.clone()), "version": &version, "start_ts": start_ts}),
    );
    let mut last_state: Option<(bool, bool, bool)> = None;
    let mut last_pair: Option<(String, String)> = None;
    let mut stdin_reader = if rx_chan.is_none() {
        Some(BufReader::new(io::stdin()))
    } else {
        None
    };
    let mut stdin_closed = false;

    let update_status = |last_state: &mut Option<(bool, bool, bool)>, dr: bool, conn: bool, yld: bool| {
        let st = (dr, conn, yld);
        if *last_state != Some(st) {
            emit_status(ctx.as_ref(), dr, conn, "", "", yld, &version, start_ts);
            *last_state = Some(st);
        }
    };

    let apply_stdin = |cfg: &mut Map<String, Value>,
                       sr: &mut Option<BufReader<io::Stdin>>,
                       sc: &mut bool,
                       timeout: f64|
     -> bool {
        let mut changed = false;
        let cmds = if let Some(ref rx) = rx_chan {
            poll_channel_commands(rx, sc, timeout)
        } else if let Some(reader) = sr.as_mut() {
            poll_stdin_commands(reader, sc, timeout)
        } else {
            Vec::new()
        };
        for cmd in cmds {
            let c = cmd.get("cmd").and_then(|v| v.as_str()).unwrap_or("");
            if c == "config"
                && let Some(Value::Object(new_cfg)) = cmd.get("config")
            {
                for (k, v) in new_cfg {
                    cfg.insert(k.clone(), v.clone());
                }
                if cfg_str(cfg, "clientId", "").is_empty() {
                    cfg.insert("clientId".into(), Value::String(DEFAULT_CLIENT_ID.to_string()));
                }
                save_config(&config_path, cfg);
                changed = true;
            } else if c == "reroll" {
                changed = true;
            }
        }
        changed
    };

    while !term.load(Ordering::SeqCst) {
        apply_stdin(&mut cfg, &mut stdin_reader, &mut stdin_closed, 0.05);

        if !cfg_bool(&cfg, "enabled", true) {
            update_status(&mut last_state, false, false, false);
            apply_stdin(&mut cfg, &mut stdin_reader, &mut stdin_closed, poll_interval);
            continue;
        }

        let sockets = find_ipc_sockets();
        if sockets.is_empty() {
            update_status(&mut last_state, false, false, false);
            apply_stdin(&mut cfg, &mut stdin_reader, &mut stdin_closed, poll_interval);
            continue;
        }

        if cfg_bool(&cfg, "yieldToOtherRpc", true) && count_ipc_connections(&sockets) > 0 {
            update_status(&mut last_state, true, false, true);
            apply_stdin(&mut cfg, &mut stdin_reader, &mut stdin_closed, poll_interval);
            continue;
        }

        let active_client_id = {
            let c = cfg_str(&cfg, "clientId", DEFAULT_CLIENT_ID);
            if c.is_empty() {
                DEFAULT_CLIENT_ID.to_string()
            } else {
                c
            }
        };

        let mut sock: Option<UnixStream> = None;
        for path in &sockets {
            if let Ok(mut cand) = UnixStream::connect(path) {
                let _ = cand.set_read_timeout(Some(Duration::from_secs(5)));
                let _ = cand.set_write_timeout(Some(Duration::from_secs(5)));
                let hs = json!({"v": 1, "client_id": active_client_id});
                if send_packet(&mut cand, OP_HANDSHAKE, &hs).is_ok() && recv_packet(&mut cand).is_ok() {
                    sock = Some(cand);
                    break;
                }
            }
        }

        let Some(mut conn) = sock else {
            update_status(&mut last_state, false, false, false);
            apply_stdin(&mut cfg, &mut stdin_reader, &mut stdin_closed, poll_interval);
            continue;
        };

        last_state = Some((true, true, false));
        let mut force_update = true;
        let mut last_update: Option<Instant> = None;

        while !term.load(Ordering::SeqCst) {
            if !cfg_bool(&cfg, "enabled", true) {
                break;
            }
            let cur_cid = {
                let c = cfg_str(&cfg, "clientId", DEFAULT_CLIENT_ID);
                if c.is_empty() { DEFAULT_CLIENT_ID.to_string() } else { c }
            };
            if cur_cid != active_client_id {
                break;
            }
            if cfg_bool(&cfg, "yieldToOtherRpc", true) && count_ipc_connections(&sockets) > 1 {
                update_status(&mut last_state, true, false, true);
                break;
            }

            let interval_s = match cfg.get("updateInterval") {
                Some(Value::Number(n)) => n.as_f64().unwrap_or(60.0),
                _ => 60.0,
            }
            .max(15.0);

            let due = match last_update {
                None => true,
                Some(prev) => prev.elapsed().as_secs_f64() >= interval_s,
            };

            if force_update || due {
                let (details, state) = get_status_for_config(&cfg, last_pair.as_ref());
                last_pair = Some((details.clone(), state.clone()));
                let show_elapsed = cfg_bool(&cfg, "showElapsed", true);
                let show_version = cfg_bool(&cfg, "showVersion", true);
                let large_image = cfg_str(&cfg, "largeImage", DEFAULT_LARGE_IMAGE);
                let large_text = if show_version {
                    Some(format!("Paithosh {version}"))
                } else {
                    None
                };
                if set_activity(
                    &mut conn,
                    start_ts,
                    &details,
                    &state,
                    show_elapsed,
                    &large_image,
                    large_text.as_deref(),
                )
                .is_err()
                {
                    update_status(&mut last_state, false, false, false);
                    break;
                }
                emit_status(ctx.as_ref(), true, true, &details, &state, false, &version, start_ts);
                last_state = Some((true, true, false));
                last_update = Some(Instant::now());
                force_update = false;
            }

            if apply_stdin(&mut cfg, &mut stdin_reader, &mut stdin_closed, 0.5) {
                force_update = true;
            }
        }

        let _ = send_packet(&mut conn, OP_CLOSE, &json!({}));
    }

    0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn activity_includes_large_image_and_version_tooltip() {
        let act = build_activity(
            1000,
            "Listening to track",
            "by Artist",
            true,
            "paithosh",
            Some("Paithosh 2026.12.22-7-gbc5f1e8"),
        );
        assert_eq!(act["assets"]["large_image"], "paithosh");
        assert_eq!(act["assets"]["large_text"], "Paithosh 2026.12.22-7-gbc5f1e8");
        assert_eq!(act["timestamps"]["start"], 1000);
    }

    #[test]
    fn activity_omits_large_text_when_disabled_and_assets_when_empty() {
        let no_txt = build_activity(1000, "d", "s", false, "paithosh", None);
        assert_eq!(no_txt["assets"]["large_image"], "paithosh");
        assert!(no_txt["assets"].get("large_text").is_none());
        assert!(no_txt.get("timestamps").is_none());

        let no_img = build_activity(1000, "d", "s", false, "   ", Some("Paithosh v1"));
        assert!(no_img.get("assets").is_none());
    }
}
