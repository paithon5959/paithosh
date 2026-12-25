use std::collections::{HashMap, HashSet};
use std::env;
use std::io::{self, Read, Write};
use std::os::unix::net::UnixStream;
use std::path::PathBuf;
use std::sync::atomic::Ordering;
use std::thread;
use std::time::{Duration, Instant};

use serde_json::Value;

use crate::util::{install_term_flag, runtime_dir};
use crate::wallpaper_color::{
    clamp, expand_tilde, load_and_resize_pixels, oklab_dist, oklab_to_oklch, oklch_to_srgb_gamut,
    rgb_to_oklab, srgb_to_hex,
};

#[derive(Clone, Debug)]
struct MonitorRect {
    id: i64,
    x: f64,
    y: f64,
    w: f64,
    h: f64,
}

#[derive(Clone, Debug)]
struct WindowRect {
    address: String,
    monitor: i64,
    x: f64,
    y: f64,
    w: f64,
    h: f64,
}

#[derive(Clone, Debug)]
struct BorderColors {
    active_a: String,
    active_b: String,
    inactive: String,
    active_lab: (f64, f64, f64),
    inactive_lab: (f64, f64, f64),
}

fn json_f64(m: &Value, key: &str, default: f64) -> f64 {
    m.get(key)
        .and_then(Value::as_f64)
        .filter(|v| v.is_finite())
        .unwrap_or(default)
}

fn json_i64(m: &Value, key: &str, default: i64) -> i64 {
    m.get(key).and_then(Value::as_i64).unwrap_or(default)
}

fn hypr_query(sock_path: &PathBuf, cmd: &[u8]) -> Option<String> {
    let mut stream = UnixStream::connect(sock_path).ok()?;
    let _ = stream.set_read_timeout(Some(Duration::from_millis(300)));
    let _ = stream.set_write_timeout(Some(Duration::from_millis(300)));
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

fn fetch_monitors(sock1: &PathBuf) -> Vec<MonitorRect> {
    let Some(raw) = hypr_query(sock1, b"j/monitors") else {
        return Vec::new();
    };
    let Ok(Value::Array(arr)) = serde_json::from_str::<Value>(&raw) else {
        return Vec::new();
    };
    let mut out = Vec::with_capacity(arr.len());
    for m in arr {
        let id = json_i64(&m, "id", 0);
        let x = json_f64(&m, "x", 0.0);
        let y = json_f64(&m, "y", 0.0);
        let bw = json_f64(&m, "width", 1920.0);
        let bh = json_f64(&m, "height", 1080.0);
        let scale = json_f64(&m, "scale", 1.0).max(0.25);
        let transform = json_i64(&m, "transform", 0);
        let (lw, lh) = if transform % 2 == 1 {
            (bh / scale, bw / scale)
        } else {
            (bw / scale, bh / scale)
        };
        out.push(MonitorRect {
            id,
            x,
            y,
            w: lw.max(1.0),
            h: lh.max(1.0),
        });
    }
    out
}

fn fetch_visible_windows(sock1: &PathBuf) -> Vec<WindowRect> {
    let Some(raw) = hypr_query(sock1, b"j/clients") else {
        return Vec::new();
    };
    let Ok(Value::Array(arr)) = serde_json::from_str::<Value>(&raw) else {
        return Vec::new();
    };
    let mut out = Vec::with_capacity(arr.len());
    for c in arr {
        let mapped = c.get("mapped").and_then(Value::as_bool).unwrap_or(false);
        let hidden = c.get("hidden").and_then(Value::as_bool).unwrap_or(false);
        if !mapped || hidden {
            continue;
        }
        let Some(addr) = c.get("address").and_then(Value::as_str) else {
            continue;
        };
        if addr.is_empty() {
            continue;
        }
        let at = c.get("at").and_then(Value::as_array);
        let sz = c.get("size").and_then(Value::as_array);
        let (Some(at), Some(sz)) = (at, sz) else {
            continue;
        };
        if at.len() < 2 || sz.len() < 2 {
            continue;
        }
        let x = at[0].as_f64().unwrap_or(0.0);
        let y = at[1].as_f64().unwrap_or(0.0);
        let w = sz[0].as_f64().unwrap_or(0.0);
        let h = sz[1].as_f64().unwrap_or(0.0);
        if w < 8.0 || h < 8.0 {
            continue;
        }
        out.push(WindowRect {
            address: addr.to_string(),
            monitor: json_i64(&c, "monitor", 0),
            x,
            y,
            w,
            h,
        });
    }
    out
}

/// Map a window rect on a monitor to pixel bounds inside the cover-fit (`PreserveAspectCrop`) wallpaper buffer.
fn map_window_to_image_crop(
    win: &WindowRect,
    mon: &MonitorRect,
    img_w: u32,
    img_h: u32,
) -> (usize, usize, usize, usize) {
    let u0 = clamp((win.x - mon.x) / mon.w, 0.0, 1.0);
    let v0 = clamp((win.y - mon.y) / mon.h, 0.0, 1.0);
    let u1 = clamp((win.x + win.w - mon.x) / mon.w, u0, 1.0);
    let v1 = clamp((win.y + win.h - mon.y) / mon.h, v0, 1.0);

    let img_aspect = (img_w as f64) / (img_h.max(1) as f64);
    let mon_aspect = mon.w / mon.h.max(1.0);

    let (vis_u0, vis_uw, vis_v0, vis_vh) = if img_aspect > mon_aspect {
        let uw = mon_aspect / img_aspect;
        ((1.0 - uw) * 0.5, uw, 0.0, 1.0)
    } else {
        let vh = img_aspect / mon_aspect;
        (0.0, 1.0, (1.0 - vh) * 0.5, vh)
    };

    let iu0 = vis_u0 + u0 * vis_uw;
    let iu1 = vis_u0 + u1 * vis_uw;
    let iv0 = vis_v0 + v0 * vis_vh;
    let iv1 = vis_v0 + v1 * vis_vh;

    let wi = img_w as usize;
    let hi = img_h as usize;
    let x0 = ((iu0 * wi as f64).floor() as usize).min(wi.saturating_sub(1));
    let x1 = ((iu1 * wi as f64).ceil() as usize).clamp(x0 + 1, wi);
    let y0 = ((iv0 * hi as f64).floor() as usize).min(hi.saturating_sub(1));
    let y1 = ((iv1 * hi as f64).ceil() as usize).clamp(y0 + 1, hi);
    (x0, y0, x1, y1)
}

/// Sample the wallpaper crop behind a window and derive harmonious, high-contrast active/inactive border colors.
fn compute_region_border(
    pixels: &[[u8; 3]],
    img_w: u32,
    crop: (usize, usize, usize, usize),
    gradient_mode: bool,
) -> BorderColors {
    let (x0, y0, x1, y1) = crop;
    let wi = img_w as usize;
    let cw = (x1 - x0).max(1);
    let ch = (y1 - y0).max(1);
    let step_x = (cw / 24).max(1);
    let step_y = (ch / 24).max(1);

    let mut sum_w = 0.0f64;
    let mut sum_l = 0.0f64;
    let mut sum_a = 0.0f64;
    let mut sum_b = 0.0f64;

    let mut ch_w = 0.0f64;
    let mut ch_a = 0.0f64;
    let mut ch_b = 0.0f64;
    let mut sum_c = 0.0f64;

    let mut y = y0;
    while y < y1 {
        let ny = (y - y0) as f64 / ch as f64;
        let edge_y = ny < 0.20 || ny > 0.80;
        let row_off = y * wi;
        let mut x = x0;
        while x < x1 {
            let nx = (x - x0) as f64 / cw as f64;
            let edge = edge_y || nx < 0.20 || nx > 0.80;
            let w = if edge { 1.6 } else { 1.0 };
            let [r, g, b] = pixels[row_off + x];
            let (l, a, ok_b) = rgb_to_oklab(r as f64 / 255.0, g as f64 / 255.0, b as f64 / 255.0);
            let c = a.hypot(ok_b);

            sum_w += w;
            sum_l += l * w;
            sum_a += a * w;
            sum_b += ok_b * w;
            sum_c += c * w;

            // Salience-weighted chroma vector preserves vivid local hue without grey washout
            let cw_i = w * (c.powf(0.85) + 0.008);
            ch_w += cw_i;
            ch_a += a * cw_i;
            ch_b += ok_b * cw_i;

            x += step_x;
        }
        y += step_y;
    }

    let mean_l = if sum_w > 0.0 { sum_l / sum_w } else { 0.2 };
    let mean_c = if sum_w > 0.0 { sum_c / sum_w } else { 0.0 };
    let avg_a = if ch_w > 0.0 { ch_a / ch_w } else { sum_a / sum_w.max(1.0) };
    let avg_b = if ch_w > 0.0 { ch_b / ch_w } else { sum_b / sum_w.max(1.0) };
    let (_, sal_c, hue) = oklab_to_oklch(mean_l, avg_a, avg_b);

    let is_mono = mean_c < 0.020 && sal_c < 0.028;
    let bright_bg = mean_l >= 0.62;

    // Active border: crisp, luminous on dark zones; deeper & rich on very bright wallpaper zones
    let active_l = if bright_bg {
        clamp(0.56 - 0.14 * (mean_l - 0.62), 0.44, 0.56)
    } else {
        clamp(0.74 + 0.08 * (1.0 - mean_l), 0.72, 0.84)
    };
    let active_c = if is_mono {
        0.0
    } else {
        clamp(sal_c.max(mean_c) * 0.92, 0.055, 0.140)
    };
    let active_a_rgb = oklch_to_srgb_gamut(active_l, active_c, hue);
    let active_a_hex = srgb_to_hex(active_a_rgb);
    let active_lab = rgb_to_oklab(active_a_rgb.0, active_a_rgb.1, active_a_rgb.2);

    // Second stop: subtle tonal companion in Gradient mode (max 8 deg shift), soft fade in Solid mode
    let active_b_hex = if gradient_mode {
        let b_l = if bright_bg {
            clamp(active_l - 0.10, 0.34, 0.52)
        } else {
            clamp(active_l - 0.12, 0.58, 0.74)
        };
        let b_h = if is_mono { 0.0 } else { (hue + 8.0).rem_euclid(360.0) };
        let b_c = if is_mono { 0.0 } else { active_c * 0.86 };
        srgb_to_hex(oklch_to_srgb_gamut(b_l, b_c, b_h))
    } else {
        active_a_hex.clone()
    };

    // Inactive border: calm muted sibling of the same local region hue
    let inactive_l = if bright_bg { 0.42 } else { 0.54 };
    let inactive_c = if is_mono {
        0.0
    } else {
        clamp(sal_c * 0.35, 0.018, 0.042)
    };
    let inactive_rgb = oklch_to_srgb_gamut(inactive_l, inactive_c, hue);
    let inactive_hex = srgb_to_hex(inactive_rgb);
    let inactive_lab = rgb_to_oklab(inactive_rgb.0, inactive_rgb.1, inactive_rgb.2);

    BorderColors {
        active_a: active_a_hex,
        active_b: active_b_hex,
        inactive: inactive_hex,
        active_lab,
        inactive_lab,
    }
}

fn strip_hash(hex: &str) -> &str {
    hex.trim().trim_start_matches('#')
}

fn build_set_prop_lua(addr: &str, c: &BorderColors, gradient_mode: bool) -> String {
    let a = strip_hash(&c.active_a);
    let b = strip_hash(&c.active_b);
    let inact = strip_hash(&c.inactive);
    let active_val = if gradient_mode {
        format!("rgba({a}ee) rgba({b}cc) 45deg")
    } else {
        format!("rgba({a}ee) rgba({a}77) 45deg")
    };
    let inactive_val = format!("rgba({inact}58)");
    format!(
        "hl.dispatch(hl.dsp.window.set_prop({{ window = \"address:{addr}\", prop = \"active_border_color\", value = \"{active_val}\" }})); hl.dispatch(hl.dsp.window.set_prop({{ window = \"address:{addr}\", prop = \"inactive_border_color\", value = \"{inactive_val}\" }}))"
    )
}

fn build_unset_prop_lua(addr: &str) -> String {
    format!(
        "hl.dispatch(hl.dsp.window.set_prop({{ window = \"address:{addr}\", prop = \"active_border_color\", value = \"unset\" }})); hl.dispatch(hl.dsp.window.set_prop({{ window = \"address:{addr}\", prop = \"inactive_border_color\", value = \"unset\" }}))"
    )
}

fn apply_all_borders(
    sock1: &PathBuf,
    monitors: &[MonitorRect],
    pixels: &[[u8; 3]],
    img_w: u32,
    img_h: u32,
    gradient_mode: bool,
    cache: &mut HashMap<String, BorderColors>,
) {
    let windows = fetch_visible_windows(sock1);
    let mut live_addrs = HashSet::with_capacity(windows.len());
    let mut lua_cmds = Vec::new();

    for win in &windows {
        live_addrs.insert(win.address.clone());
        let mon = monitors
            .iter()
            .find(|m| m.id == win.monitor)
            .or_else(|| monitors.first());
        let Some(mon) = mon else {
            continue;
        };
        let crop = map_window_to_image_crop(win, mon, img_w, img_h);
        let next = compute_region_border(pixels, img_w, crop, gradient_mode);

        let changed = match cache.get(&win.address) {
            Some(prev) => {
                oklab_dist(prev.active_lab, next.active_lab) > 0.015
                    || oklab_dist(prev.inactive_lab, next.inactive_lab) > 0.015
            }
            None => true,
        };
        if changed {
            lua_cmds.push(build_set_prop_lua(&win.address, &next, gradient_mode));
            cache.insert(win.address.clone(), next);
        }
    }

    cache.retain(|addr, _| live_addrs.contains(addr));

    if !lua_cmds.is_empty() {
        let batch = format!("eval {}", lua_cmds.join("; "));
        if let Some(resp) = hypr_query(sock1, batch.as_bytes()) {
            if resp.contains("error:") {
                eprintln!("paithosh wallpaper-border: hypr eval failed: {}", resp.trim());
            }
        }
    }
}

fn clear_all_borders(sock1: &PathBuf, cache: &HashMap<String, BorderColors>) {
    if cache.is_empty() {
        return;
    }
    let lua_cmds: Vec<String> = cache.keys().map(|addr| build_unset_prop_lua(addr)).collect();
    let batch = format!("eval {}", lua_cmds.join("; "));
    let _ = hypr_query(sock1, batch.as_bytes());
}

fn is_relevant_event(line: &str) -> (bool, bool) {
    let ev = line.split(">>").next().unwrap_or("");
    let monitor_ev = matches!(ev, "monitoradded" | "monitorremoved" | "monitoraddedv2");
    let win_ev = matches!(
        ev,
        "activewindow"
            | "activewindowv2"
            | "openwindow"
            | "closewindow"
            | "movewindow"
            | "movewindowv2"
            | "workspacev2"
            | "changefloatingmode"
            | "fullscreen"
            | "togglegroup"
            | "moveintogroup"
            | "moveoutofgroup"
            | "activespecial"
    );
    (win_ev || monitor_ev, monitor_ev)
}

pub fn run(args: &[String]) -> i32 {
    run_impl(args, None)
}

pub fn run_worker(args: &[String], ctx: crate::daemon::WorkerCtx) -> i32 {
    run_impl(args, Some(ctx.stop))
}

fn run_impl(args: &[String], stop_override: Option<std::sync::Arc<std::sync::atomic::AtomicBool>>) -> i32 {
    if stop_override.is_none() {
        unsafe {
            libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGTERM);
        }
    }

    let mut image_arg: Option<String> = None;
    let mut mode = "solid".to_string();
    let mut once = false;
    let mut i = 0;

    while i < args.len() {
        let a = args[i].as_str();
        if a == "--mode" && i + 1 < args.len() {
            mode = args[i + 1].clone();
            i += 2;
        } else if let Some(val) = a.strip_prefix("--mode=") {
            mode = val.to_string();
            i += 1;
        } else if a == "--once" {
            once = true;
            i += 1;
        } else if a.starts_with('-') {
            eprintln!("paithosh wallpaper-border: unknown option '{a}'");
            return 2;
        } else if image_arg.is_none() {
            image_arg = Some(args[i].clone());
            i += 1;
        } else {
            eprintln!("paithosh wallpaper-border: unexpected argument '{a}'");
            return 2;
        }
    }

    let Some(raw_path) = image_arg else {
        eprintln!("Usage: paithosh wallpaper-border <image> [--mode solid|gradient] [--once]");
        return 2;
    };

    let p = expand_tilde(&raw_path);
    if !p.is_file() {
        eprintln!("paithosh wallpaper-border: image not found: {}", p.display());
        return 1;
    }

    let (img_w, img_h, pixels) = match load_and_resize_pixels(&p, 192) {
        Ok(res) => res,
        Err(err) => {
            eprintln!("paithosh wallpaper-border: {err}");
            return 1;
        }
    };

    let sig = env::var("HYPRLAND_INSTANCE_SIGNATURE").unwrap_or_default();
    if sig.is_empty() {
        return 1;
    }
    let hypr_dir = runtime_dir().join("hypr").join(sig);
    let sock1 = hypr_dir.join(".socket.sock");
    let sock2 = hypr_dir.join(".socket2.sock");
    if !sock1.exists() {
        return 1;
    }

    let gradient_mode = mode.trim().eq_ignore_ascii_case("gradient");
    let mut monitors = fetch_monitors(&sock1);
    let mut cache: HashMap<String, BorderColors> = HashMap::new();

    apply_all_borders(&sock1, &monitors, &pixels, img_w, img_h, gradient_mode, &mut cache);
    if once {
        return 0;
    }

    let term: &std::sync::atomic::AtomicBool = match stop_override.as_deref() {
        Some(flag) => flag,
        None => install_term_flag(),
    };
    let game_active_flag = runtime_dir().join("paithosh-game-active");
    let mut ev_sock = if sock2.exists() {
        UnixStream::connect(&sock2)
            .ok()
            .and_then(|s| s.set_nonblocking(true).ok().map(|()| s))
    } else {
        None
    };

    let mut ev_buf = String::new();
    let mut pending_sync = false;
    let mut last_event_ts = Instant::now();
    // ponytail: gentle 900ms fallback sync catches floating drag/resize moves that don't emit movewindow events
    let mut last_sync_ts = Instant::now();
    let mut tmp = [0u8; 4096];

    while !term.load(Ordering::SeqCst) {
        if let Some(ref mut s) = ev_sock {
            let mut disconnected = false;
            loop {
                match s.read(&mut tmp) {
                    Ok(0) => {
                        disconnected = true;
                        break;
                    }
                    Ok(n) => {
                        ev_buf.push_str(&String::from_utf8_lossy(&tmp[..n]));
                        if ev_buf.len() > 65_536 {
                            ev_buf.clear();
                        }
                    }
                    Err(e) if e.kind() == io::ErrorKind::WouldBlock => break,
                    Err(_) => {
                        disconnected = true;
                        break;
                    }
                }
            }
            if disconnected {
                ev_sock = None;
                ev_buf.clear();
            }
            while let Some(nl) = ev_buf.find('\n') {
                let line = ev_buf[..nl].trim().to_string();
                ev_buf.drain(..=nl);
                let (rel, mon_ev) = is_relevant_event(&line);
                if mon_ev {
                    monitors = fetch_monitors(&sock1);
                }
                if rel {
                    pending_sync = true;
                    last_event_ts = Instant::now();
                }
            }
        } else if sock2.exists() {
            ev_sock = UnixStream::connect(&sock2)
                .ok()
                .and_then(|s| s.set_nonblocking(true).ok().map(|()| s));
        }

        let now = Instant::now();
        let due_event = pending_sync && now.duration_since(last_event_ts) >= Duration::from_millis(55);
        let due_periodic = now.duration_since(last_sync_ts) >= Duration::from_millis(900);

        if (due_event || due_periodic) && !game_active_flag.exists() {
            pending_sync = false;
            last_sync_ts = now;
            apply_all_borders(&sock1, &monitors, &pixels, img_w, img_h, gradient_mode, &mut cache);
        }

        thread::sleep(Duration::from_millis(40));
    }

    clear_all_borders(&sock1, &cache);
    0
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::wallpaper_color::{hex_to_rgb, hue_diff_deg};

    #[test]
    fn split_wallpaper_produces_distinct_per_window_borders() {
        let w = 64u32;
        let h = 32u32;
        let mut pixels = vec![[0u8; 3]; (w * h) as usize];
        for y in 0..h as usize {
            for x in 0..w as usize {
                // Left half deep blue, right half warm amber-orange
                pixels[y * w as usize + x] = if x < 32 { [24, 62, 168] } else { [210, 108, 36] };
            }
        }
        let mon = MonitorRect { id: 0, x: 0.0, y: 0.0, w: 1920.0, h: 1080.0 };
        let left_win = WindowRect { address: "0x1".into(), monitor: 0, x: 20.0, y: 20.0, w: 800.0, h: 900.0 };
        let right_win = WindowRect { address: "0x2".into(), monitor: 0, x: 1000.0, y: 20.0, w: 800.0, h: 900.0 };

        let crop_l = map_window_to_image_crop(&left_win, &mon, w, h);
        let crop_r = map_window_to_image_crop(&right_win, &mon, w, h);
        let b_l = compute_region_border(&pixels, w, crop_l, true);
        let b_r = compute_region_border(&pixels, w, crop_r, true);

        let (_, _, h_l) = oklab_to_oklch(b_l.active_lab.0, b_l.active_lab.1, b_l.active_lab.2);
        let (_, _, h_r) = oklab_to_oklch(b_r.active_lab.0, b_r.active_lab.1, b_r.active_lab.2);
        assert!(
            hue_diff_deg(h_l, h_r) > 90.0,
            "Expected distinct hues for left ({h_l:.1}) vs right ({h_r:.1})"
        );
        // Active border should be brighter than inactive border on dark/mid zones
        assert!(b_l.active_lab.0 > b_l.inactive_lab.0 + 0.12);
        assert!(b_r.active_lab.0 > b_r.inactive_lab.0 + 0.12);
        assert_ne!(hex_to_rgb(&b_l.active_a), hex_to_rgb(&b_r.active_a));
    }

    #[test]
    fn bright_snow_region_uses_darker_visible_border() {
        let w = 32u32;
        let h = 18u32;
        let pixels = vec![[238u8, 244, 252]; (w * h) as usize];
        let b = compute_region_border(&pixels, w, (0, 0, 32, 18), false);
        assert!(
            b.active_lab.0 < 0.60,
            "Expected deeper active border on bright snow, got L={:.3}",
            b.active_lab.0
        );
    }

    #[test]
    fn lua_commands_use_valid_hyprland_border_props() {
        let colors = BorderColors {
            active_a: "#ff0000".into(),
            active_b: "#00ff00".into(),
            inactive: "#333333".into(),
            active_lab: (0.0, 0.0, 0.0),
            inactive_lab: (0.0, 0.0, 0.0),
        };
        let set_lua = build_set_prop_lua("0x123", &colors, true);
        assert!(set_lua.contains("prop = \"active_border_color\""));
        assert!(set_lua.contains("prop = \"inactive_border_color\""));
        assert!(!set_lua.contains("prop = \"border_color\""));

        let unset_lua = build_unset_prop_lua("0x123");
        assert!(unset_lua.contains("prop = \"active_border_color\""));
        assert!(unset_lua.contains("prop = \"inactive_border_color\""));
        assert!(!unset_lua.contains("prop = \"border_color\""));
    }
}
