use std::collections::HashSet;
use std::env;
use std::fs;
use std::io::{self, Read, Write};
use std::os::unix::net::UnixStream;
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::sync::atomic::Ordering;
use std::thread;
use std::time::{Duration, Instant};

use serde_json::Value;
use sha1::{Digest, Sha1};

use crate::util::{atomic_write_text, home_dir, install_term_flag, py_round, runtime_dir, which};

const SCHEMA_REV: &str = "v1";
const STYLES: [&str; 3] = ["sharp", "soft", "wedge"];

fn sanitize_style(style: &str) -> &'static str {
    match style.trim().to_lowercase().as_str() {
        "soft" => "soft",
        "wedge" => "wedge",
        _ => "sharp",
    }
}

fn sanitize_size(size: i64) -> i64 {
    size.clamp(16, 64)
}

fn pointer_path(style: &str) -> (&'static str, &'static str) {
    match style {
        "sharp" => (
            "M 7.50 4.60 L 7.50 22.80 L 11.90 18.60 L 15.20 26.80 L 18.20 25.50 L 14.90 17.30 L 21.40 17.30 Z",
            "miter",
        ),
        "soft" => (
            "M 7.50 6.40 Q 7.50 4.20 9.10 5.60 L 20.10 15.50 Q 21.80 17.00 19.60 17.10 L 15.10 17.10 L 17.90 23.90 Q 18.60 25.40 17.10 26.00 L 16.20 26.40 Q 14.70 27.00 14.00 25.50 L 11.40 19.20 L 8.90 21.70 Q 7.50 23.10 7.50 21.10 Z",
            "round",
        ),
        _ => (
            "M 7.60 6.60 Q 7.60 4.10 9.40 5.70 L 21.70 16.40 Q 23.50 18.00 21.10 18.30 L 15.20 18.90 Q 13.60 19.10 12.30 20.30 L 9.30 23.10 Q 7.60 24.60 7.60 22.30 Z",
            "round",
        ),
    }
}

fn render_default_svg(style: &str, fill: &str, outline: &str) -> String {
    let st = sanitize_style(style);
    let (ptr_d, ptr_join) = pointer_path(st);
    let stroke_w = if st == "sharp" { 2.2 } else { 2.5 };
    let body_markup = format!("<path d=\"{ptr_d}\"/>");
    let body = format!(
        "<g transform=\"translate(0.4, 1.3)\" opacity=\"0.28\" fill=\"#000000\" stroke=\"#000000\" stroke-width=\"{stroke_w:.2}\" stroke-linejoin=\"{ptr_join}\" stroke-linecap=\"round\">{body_markup}</g>\n  \
         <g fill=\"{outline}\" stroke=\"{outline}\" stroke-width=\"{stroke_w:.2}\" stroke-linejoin=\"{ptr_join}\" stroke-linecap=\"round\">{body_markup}</g>\n  \
         <g fill=\"{fill}\" stroke=\"none\">{body_markup}</g>"
    );
    format!(
        "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"32\" height=\"32\" viewBox=\"0 0 32 32\">\n  {body}\n</svg>\n"
    )
}

fn preview_tag_for(style: &str, fill: &str, outline: &str) -> String {
    let mut h = Sha1::new();
    h.update(format!("{SCHEMA_REV}:{}:{fill}:{outline}", sanitize_style(style)).as_bytes());
    let full: String = h.finalize().iter().map(|b| format!("{b:02x}")).collect();
    full[..8].to_string()
}

fn write_preview_svgs(active_style: &str, fill: &str, outline: &str) -> (PathBuf, String) {
    let preview_dir = home_dir().join(".cache").join("paithosh").join("cursors");
    let _ = fs::create_dir_all(&preview_dir);
    let style = sanitize_style(active_style);
    let tag = preview_tag_for(style, fill, outline);

    let mut keep_names: HashSet<String> = STYLES
        .iter()
        .map(|st| format!("preview-{st}-{tag}.svg"))
        .collect();
    keep_names.insert(format!("active-{tag}.svg"));

    for st in STYLES {
        let target = preview_dir.join(format!("preview-{st}-{tag}.svg"));
        if !target.is_file() {
            let _ = atomic_write_text(&target, &render_default_svg(st, fill, outline));
        }
    }
    let active_target = preview_dir.join(format!("active-{tag}.svg"));
    if !active_target.is_file() {
        let _ = atomic_write_text(&active_target, &render_default_svg(style, fill, outline));
    }

    if let Ok(entries) = fs::read_dir(&preview_dir) {
        for entry in entries.flatten() {
            let name = entry.file_name().to_string_lossy().into_owned();
            if name.ends_with(".svg") && !keep_names.contains(&name) {
                let _ = fs::remove_file(entry.path());
            }
        }
    }
    (preview_dir, tag)
}

fn contrast_step(current_tone: &str, lum: f64) -> &'static str {
    if lum > 0.60 {
        "dark"
    } else if lum < 0.40 {
        "light"
    } else if current_tone == "dark" {
        "dark"
    } else {
        "light"
    }
}

fn json_f64(m: &Value, key: &str, default: f64) -> f64 {
    match m.get(key) {
        Some(Value::Number(n)) => {
            let v = n.as_f64().unwrap_or(default);
            if v == 0.0 { default } else { v }
        }
        _ => default,
    }
}

fn json_i64(m: &Value, key: &str, default: i64) -> i64 {
    match m.get(key) {
        Some(Value::Number(n)) => n.as_i64().unwrap_or(default),
        _ => default,
    }
}

fn sample_luminance_at(x: f64, y: f64, monitors: &[Value]) -> Option<f64> {
    which("grim")?;
    let (mut mx, mut my, mut mw, mut mh) = (0i64, 0i64, 1920i64, 1080i64);
    for m in monitors {
        let bx = json_i64(m, "x", 0);
        let by = json_i64(m, "y", 0);
        let bw = json_i64(m, "width", 1920);
        let bh = json_i64(m, "height", 1080);
        let scale = json_f64(m, "scale", 1.0);
        let lw = (py_round((bw as f64) / scale) as i64).max(1);
        let lh = (py_round((bh as f64) / scale) as i64).max(1);
        if (bx as f64) <= x && x < ((bx + lw) as f64) && (by as f64) <= y && y < ((by + lh) as f64) {
            mx = bx;
            my = by;
            mw = lw;
            mh = lh;
            break;
        }
    }

    let gx = (py_round(x) as i64 - 8).min(mx + mw - 16).max(mx);
    let gy = (py_round(y) as i64 - 8).min(my + mh - 16).max(my);
    let geom = format!("{gx},{gy} 16x16");

    let out = Command::new("grim")
        .args(["-g", &geom, "-t", "ppm", "-"])
        .output()
        .ok()?;
    if !out.status.success() || out.stdout.is_empty() {
        return None;
    }
    let data = &out.stdout;
    if !data.starts_with(b"P6") {
        return None;
    }

    let mut idx = 2usize;
    let mut token_count = 0usize;
    let n = data.len();
    while token_count < 3 && idx < n {
        while idx < n && matches!(data[idx], 9 | 10 | 13 | 32) {
            idx += 1;
        }
        if idx < n && data[idx] == b'#' {
            while idx < n && data[idx] != 10 {
                idx += 1;
            }
            continue;
        }
        let start = idx;
        while idx < n && !matches!(data[idx], 9 | 10 | 13 | 32) {
            idx += 1;
        }
        if idx > start {
            token_count += 1;
        }
    }
    if token_count < 3 || idx + 1 > n {
        return None;
    }
    idx += 1; // single whitespace byte after maxval
    let pixels = &data[idx..];
    if pixels.len() < 3 {
        return None;
    }
    let cnt = pixels.len() / 3;
    let mut total = 0.0f64;
    for chunk in pixels[..cnt * 3].chunks_exact(3) {
        total += 0.2126 * f64::from(chunk[0]) + 0.7152 * f64::from(chunk[1]) + 0.0722 * f64::from(chunk[2]);
    }
    Some(total / ((cnt as f64) * 255.0))
}

fn hypr_query(sock_path: &PathBuf, cmd: &[u8]) -> Option<String> {
    let mut stream = UnixStream::connect(sock_path).ok()?;
    let _ = stream.set_read_timeout(Some(Duration::from_millis(250)));
    let _ = stream.set_write_timeout(Some(Duration::from_millis(250)));
    stream.write_all(cmd).ok()?;
    stream.flush().ok()?;
    let mut out = Vec::new();
    let mut buf = [0u8; 4096];
    loop {
        match stream.read(&mut buf) {
            Ok(0) => break,
            Ok(n) => {
                out.extend_from_slice(&buf[..n]);
                if n < buf.len() {
                    break;
                }
            }
            Err(_) => break,
        }
    }
    Some(String::from_utf8_lossy(&out).into_owned())
}

fn monitor_refresh_at(x: f64, y: f64, monitors: &[Value]) -> f64 {
    for m in monitors {
        let bx = json_i64(m, "x", 0) as f64;
        let by = json_i64(m, "y", 0) as f64;
        let bw = json_i64(m, "width", 1920) as f64;
        let bh = json_i64(m, "height", 1080) as f64;
        let scale = json_f64(m, "scale", 1.0);
        let lw = (bw / scale).max(1.0);
        let lh = (bh / scale).max(1.0);
        if bx <= x && x < bx + lw && by <= y && y < by + lh {
            let hz = json_f64(m, "refreshRate", 60.0);
            return hz.clamp(30.0, 360.0);
        }
    }
    if let Some(m0) = monitors.first() {
        return json_f64(m0, "refreshRate", 60.0).clamp(30.0, 360.0);
    }
    60.0
}

fn frame_velocity(dx: f64, dy: f64, dt: f64, refresh_hz: f64) -> (f64, f64) {
    let safe_dt = dt.clamp(0.002, 0.05);
    let frame_dt = 1.0 / refresh_hz.clamp(30.0, 360.0);
    let scale = frame_dt / safe_dt;
    let vx = (dx * scale).clamp(-110.0, 110.0);
    let vy = (dy * scale).clamp(-110.0, 110.0);
    (vx, vy)
}

pub fn run(args: &[String]) -> i32 {
    let mut style = "sharp".to_string();
    let mut auto_contrast = 0i32;
    let mut motion_blur = 0i32;
    let mut size = 24i64;
    let mut light_theme = String::new();
    let mut dark_theme = String::new();
    let mut initial_tone = "light".to_string();

    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--style" if i + 1 < args.len() => {
                style = args[i + 1].clone();
                i += 2;
            }
            "--auto-contrast" if i + 1 < args.len() => {
                auto_contrast = args[i + 1].parse().unwrap_or(0);
                i += 2;
            }
            "--motion-blur" if i + 1 < args.len() => {
                motion_blur = args[i + 1].parse().unwrap_or(0);
                i += 2;
            }
            "--size" if i + 1 < args.len() => {
                size = args[i + 1].parse().unwrap_or(24);
                i += 2;
            }
            "--light-theme" if i + 1 < args.len() => {
                light_theme = args[i + 1].clone();
                i += 2;
            }
            "--dark-theme" if i + 1 < args.len() => {
                dark_theme = args[i + 1].clone();
                i += 2;
            }
            "--initial-tone" if i + 1 < args.len() => {
                initial_tone = args[i + 1].clone();
                i += 2;
            }
            _ => return 2,
        }
    }

    let auto_contrast = auto_contrast != 0;
    let motion_blur = motion_blur != 0;
    if !auto_contrast && !motion_blur {
        return 0;
    }

    let sig = env::var("HYPRLAND_INSTANCE_SIGNATURE").unwrap_or_default();
    if sig.is_empty() {
        return 1;
    }
    let rt = runtime_dir();
    let hypr_dir = rt.join("hypr").join(sig);
    let sock1 = hypr_dir.join(".socket.sock");
    let sock2 = hypr_dir.join(".socket2.sock");
    if !sock1.exists() {
        return 1;
    }

    let term = install_term_flag();
    let style = sanitize_style(&style);
    let size = sanitize_size(size);
    let mut tone: &str = if initial_tone == "dark" { "dark" } else { "light" };

    let mut monitors: Vec<Value> = hypr_query(&sock1, b"j/monitors")
        .and_then(|s| serde_json::from_str::<Value>(&s).ok())
        .and_then(|v| v.as_array().cloned())
        .unwrap_or_default();

    let mut ev_sock: Option<UnixStream> = if auto_contrast && sock2.exists() {
        UnixStream::connect(&sock2)
            .ok()
            .and_then(|s| s.set_nonblocking(true).ok().map(|()| s))
    } else {
        None
    };

    let mut last_x: Option<f64> = None;
    let mut last_y: Option<f64> = None;
    let mut last_poll_ts = Instant::now();
    let mut last_move_ts = last_poll_ts;
    let mut last_sample_x: Option<f64> = None;
    let mut last_sample_y: Option<f64> = None;
    let mut last_sample_ts: Option<Instant> = None;
    let mut pending_contrast = true;
    let mut is_moving = false;
    let mut vx = 0.0f64;
    let mut vy = 0.0f64;
    let mut prev_vx: f64;
    let mut prev_vy: f64;
    let mut mon_refresh_ts = Some(last_poll_ts);
    let mut next_tick = last_poll_ts;

    while !term.load(Ordering::SeqCst) {
        let now = Instant::now();
        let need_mon_refresh = match mon_refresh_ts {
            None => true,
            Some(prev) => now.duration_since(prev).as_secs_f64() > 5.0,
        };
        if need_mon_refresh {
            mon_refresh_ts = Some(now);
            if let Some(mr) = hypr_query(&sock1, b"j/monitors")
                && let Ok(Value::Array(pm)) = serde_json::from_str::<Value>(&mr)
            {
                monitors = pm;
            }
        }

        if let Some(ref mut es) = ev_sock {
            let mut buf = [0u8; 4096];
            match es.read(&mut buf) {
                Ok(0) => {
                    ev_sock = None;
                }
                Ok(n) => {
                    let ev_data = String::from_utf8_lossy(&buf[..n]);
                    if ev_data.contains("activewindow>>")
                        || ev_data.contains("workspacev2>>")
                        || ev_data.contains("focusedmon>>")
                    {
                        pending_contrast = true;
                        if ev_data.contains("focusedmon>>") {
                            mon_refresh_ts = None;
                        }
                    }
                }
                Err(_) => {}
            }
        }

        let pos_opt = hypr_query(&sock1, b"cursorpos").and_then(|raw| {
            let (sx, sy) = raw.trim().split_once(',')?;
            let cx = sx.trim().parse::<f64>().ok()?;
            let cy = sy.trim().parse::<f64>().ok()?;
            Some((cx, cy))
        });

        let (cx, cy) = match pos_opt {
            Some(pair) => pair,
            None => {
                thread::sleep(Duration::from_millis(50));
                next_tick = Instant::now();
                continue;
            }
        };

        if last_x.is_none() || last_y.is_none() {
            last_x = Some(cx);
            last_y = Some(cy);
            last_sample_x = Some(cx);
            last_sample_y = Some(cy);
            last_poll_ts = now;
        }

        let lx = last_x.unwrap();
        let ly = last_y.unwrap();
        let refresh_hz = monitor_refresh_at(cx, cy, &monitors);
        let frame_dt = 1.0 / refresh_hz;
        let dt = now.duration_since(last_poll_ts).as_secs_f64();
        last_poll_ts = now;

        let dx = cx - lx;
        let dy = cy - ly;
        let dist = dx.hypot(dy);

        if dist >= 0.75 {
            let (inst_vx, inst_vy) = frame_velocity(dx, dy, dt, refresh_hz);
            prev_vx = vx;
            prev_vy = vy;
            vx = vx * 0.25 + inst_vx * 0.75;
            vy = vy * 0.25 + inst_vy * 0.75;
            let speed = vx.hypot(vy);
            last_x = Some(cx);
            last_y = Some(cy);
            last_move_ts = now;
            is_moving = true;
            if motion_blur {
                println!(
                    "POS {cx:.1} {cy:.1} {vx:.2} {vy:.2} {prev_vx:.2} {prev_vy:.2} {speed:.2} {refresh_hz:.1}"
                );
                let _ = io::stdout().flush();
            }
            if auto_contrast {
                let moved_far = match (last_sample_x, last_sample_y) {
                    (Some(sx), Some(sy)) => (cx - sx).hypot(cy - sy) >= 24.0,
                    _ => true,
                };
                if moved_far {
                    pending_contrast = true;
                }
            }
        } else {
            let idle_for = now.duration_since(last_move_ts).as_secs_f64();
            if is_moving && idle_for >= (frame_dt * 1.4).max(0.018) {
                is_moving = false;
                vx = 0.0;
                vy = 0.0;
                if motion_blur {
                    println!("IDLE {cx:.1} {cy:.1} {refresh_hz:.1}");
                    let _ = io::stdout().flush();
                }
            }
        }

        if auto_contrast && !light_theme.is_empty() && !dark_theme.is_empty() {
            let settled = now.duration_since(last_move_ts).as_secs_f64() >= 0.12;
            let cooldown_ok = match last_sample_ts {
                None => true,
                Some(prev) => now.duration_since(prev).as_secs_f64() >= 0.28,
            };
            if pending_contrast && settled && cooldown_ok {
                pending_contrast = false;
                last_sample_ts = Some(now);
                last_sample_x = Some(cx);
                last_sample_y = Some(cy);
                if let Some(lum) = sample_luminance_at(cx, cy, &monitors) {
                    let next_tone = contrast_step(tone, lum);
                    if next_tone != tone {
                        tone = next_tone;
                        let next_theme = if tone == "dark" { &dark_theme } else { &light_theme };
                        let _ = hypr_query(&sock1, format!("setcursor {next_theme} {size}").as_bytes());
                        if which("gsettings").is_some() {
                            let _ = Command::new("gsettings")
                                .args(["set", "org.gnome.desktop.interface", "cursor-theme", next_theme])
                                .stdout(Stdio::null())
                                .stderr(Stdio::null())
                                .status();
                        }
                        let n_fill = if tone == "dark" { "#111113" } else { "#ffffff" };
                        let n_out = if tone == "dark" { "#ffffff" } else { "#0b0b0c" };
                        let (_, n_tag) = write_preview_svgs(style, n_fill, n_out);
                        println!("CONTRAST {tone} {lum:.3} {n_tag}");
                        let _ = io::stdout().flush();
                    }
                }
            }
        }

        let idle_for = now.duration_since(last_move_ts).as_secs_f64();
        let target_dt = if motion_blur {
            if is_moving || idle_for < 0.35 {
                frame_dt
            } else if idle_for < 2.0 {
                1.0 / 60.0
            } else {
                0.050
            }
        } else {
            0.065
        };

        let target_dur = Duration::from_secs_f64(target_dt);
        next_tick += target_dur;
        let after = Instant::now();
        if let Some(lag) = after.checked_duration_since(next_tick)
            && lag.as_secs_f64() > target_dt * 1.5
        {
            next_tick = after + target_dur;
        }
        if let Some(sleep_dur) = next_tick.checked_duration_since(after)
            && sleep_dur.as_secs_f64() > 0.0005
        {
            thread::sleep(sleep_dur);
        }
    }

    0
}
