use std::env;
use std::fs;
use std::io::{Read, Write};
use std::os::unix::net::UnixStream;
use std::path::{Path, PathBuf};
use std::process;
use std::sync::atomic::Ordering;
use std::time::{Duration, Instant, SystemTime};

use serde::Deserialize;

use crate::util::install_term_flag;

#[derive(Debug, Clone, Deserialize, PartialEq)]
#[serde(default)]
pub struct DragWindowConfig {
    pub top_zone_height: i32,
    pub right_exclude_width: i32,
    pub corner_size: i32,
    pub drag_threshold: i32,
    pub resize_enabled: bool,
    pub min_width: i32,
    pub min_height: i32,
}

impl Default for DragWindowConfig {
    fn default() -> Self {
        Self {
            top_zone_height: 36,
            right_exclude_width: 96,
            corner_size: 20,
            drag_threshold: 8,
            resize_enabled: true,
            min_width: 240,
            min_height: 160,
        }
    }
}

impl DragWindowConfig {
    fn clamped(mut self) -> Self {
        self.top_zone_height = self.top_zone_height.clamp(16, 80);
        self.right_exclude_width = self.right_exclude_width.clamp(0, 200);
        self.corner_size = self.corner_size.clamp(10, 48);
        self.drag_threshold = self.drag_threshold.clamp(2, 24);
        self.min_width = self.min_width.clamp(120, 800);
        self.min_height = self.min_height.clamp(100, 600);
        self
    }
}

#[cfg(test)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum HitZone {
    Move,
    ResizeTopLeft,
    ResizeTopRight,
    ResizeBottomLeft,
    ResizeBottomRight,
}

#[cfg(test)]
#[derive(Debug, Clone)]
pub struct ClientRect {
    pub address: String,
    pub x: i32,
    pub y: i32,
    pub w: i32,
    pub h: i32,
    pub floating: bool,
    pub mapped: bool,
    pub hidden: bool,
    pub fullscreen: i64,
    pub workspace_id: i64,
    pub focus_history_id: i64,
}

#[cfg(test)]
/// Determine whether cursor `(cx, cy)` hits a drag or corner-resize zone on `rect`.
/// Corners take priority over the top drag zone when `cfg.resize_enabled` is true.
pub fn hit_test_zone(
    cx: i32,
    cy: i32,
    rect: &ClientRect,
    cfg: &DragWindowConfig,
) -> Option<HitZone> {
    if !rect.floating || !rect.mapped || rect.hidden || rect.fullscreen != 0 {
        return None;
    }
    if cx < rect.x || cx >= rect.x + rect.w || cy < rect.y || cy >= rect.y + rect.h {
        return None;
    }

    let rx = cx - rect.x;
    let ry = cy - rect.y;

    if cfg.resize_enabled {
        let cs = cfg.corner_size.min(rect.w / 3).min(rect.h / 3).max(4);
        let in_left = rx < cs;
        let in_right = rx >= rect.w - cs;
        let in_top = ry < cs;
        let in_bottom = ry >= rect.h - cs;

        if in_top && in_left {
            return Some(HitZone::ResizeTopLeft);
        }
        if in_top && in_right {
            return Some(HitZone::ResizeTopRight);
        }
        if in_bottom && in_left {
            return Some(HitZone::ResizeBottomLeft);
        }
        if in_bottom && in_right {
            return Some(HitZone::ResizeBottomRight);
        }
    }

    let top_h = cfg.top_zone_height.min(rect.h);
    let max_x = (rect.w - cfg.right_exclude_width).max(0);
    if ry < top_h && rx < max_x {
        return Some(HitZone::Move);
    }

    None
}

#[cfg(test)]
/// Compute the new `(x, y, w, h)` for a resize operation given initial rect and cursor delta `(dx, dy)`.
pub fn compute_resize_rect(
    zone: HitZone,
    init_x: i32,
    init_y: i32,
    init_w: i32,
    init_h: i32,
    dx: i32,
    dy: i32,
    min_w: i32,
    min_h: i32,
) -> (i32, i32, i32, i32) {
    match zone {
        HitZone::ResizeBottomRight => (
            init_x,
            init_y,
            (init_w + dx).max(min_w),
            (init_h + dy).max(min_h),
        ),
        HitZone::ResizeBottomLeft => {
            let new_w = (init_w - dx).max(min_w);
            let new_x = init_x + (init_w - new_w);
            (new_x, init_y, new_w, (init_h + dy).max(min_h))
        }
        HitZone::ResizeTopRight => {
            let new_h = (init_h - dy).max(min_h);
            let new_y = init_y + (init_h - new_h);
            (init_x, new_y, (init_w + dx).max(min_w), new_h)
        }
        HitZone::ResizeTopLeft => {
            let new_w = (init_w - dx).max(min_w);
            let new_h = (init_h - dy).max(min_h);
            let new_x = init_x + (init_w - new_w);
            let new_y = init_y + (init_h - new_h);
            (new_x, new_y, new_w, new_h)
        }
        HitZone::Move => (init_x + dx, init_y + dy, init_w, init_h),
    }
}

fn runtime_dir() -> PathBuf {
    env::var("XDG_RUNTIME_DIR")
        .map(PathBuf::from)
        .unwrap_or_else(|_| PathBuf::from("/tmp"))
}

fn default_config_path() -> PathBuf {
    let base = env::var("XDG_CONFIG_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|_| {
            PathBuf::from(env::var("HOME").unwrap_or_else(|_| "/tmp".into())).join(".config")
        });
    base.join("paithosh").join("drag-window.json")
}

fn load_config(path: &Path) -> DragWindowConfig {
    match fs::read_to_string(path) {
        Ok(raw) => serde_json::from_str::<DragWindowConfig>(&raw)
            .unwrap_or_default()
            .clamped(),
        Err(_) => DragWindowConfig::default().clamped(),
    }
}

fn hypr_eval(sock1: &Path, lua_script: &str) -> Option<String> {
    let mut stream = UnixStream::connect(sock1).ok()?;
    let _ = stream.set_read_timeout(Some(Duration::from_millis(250)));
    let _ = stream.set_write_timeout(Some(Duration::from_millis(250)));
    let payload = format!("eval {lua_script}");
    stream.write_all(payload.as_bytes()).ok()?;
    let mut buf = String::new();
    let _ = stream.read_to_string(&mut buf);
    Some(buf)
}

fn build_lua_config_table(cfg: &DragWindowConfig) -> String {
    format!(
        "{{ top_zone_height = {}, right_exclude_width = {}, corner_size = {}, drag_threshold = {}, resize_enabled = {}, min_width = {}, min_height = {} }}",
        cfg.top_zone_height,
        cfg.right_exclude_width,
        cfg.corner_size,
        cfg.drag_threshold,
        if cfg.resize_enabled { "true" } else { "false" },
        cfg.min_width,
        cfg.min_height,
    )
}

fn build_lua_install_script(cfg: &DragWindowConfig, owner_pid: u32) -> String {
    let cfg_tbl = build_lua_config_table(cfg);
    format!(
        r#"
if _G._pdw_binds then
  for _, b in ipairs(_G._pdw_binds) do
    pcall(function() b:unbind() end)
  end
end
_G._pdw_binds = {{}}
_G._pdw_owner = {owner_pid}
_G._pdw_gen = (_G._pdw_gen or 0) + 1
_G._pdw_cfg = {cfg_tbl}
_G._pdw_state = nil

local _gen = _G._pdw_gen

local function _pdw_hit_zone(cx, cy, w, cfg)
  if not w.floating or not w.mapped or w.hidden or (w.fullscreen or 0) ~= 0 then
    return nil
  end
  local wx, wy = w.at.x, w.at.y
  local ww, wh = w.size.x, w.size.y
  if cx < wx or cx >= wx + ww or cy < wy or cy >= wy + wh then
    return nil
  end
  local rx = cx - wx
  local ry = cy - wy

  if cfg.resize_enabled then
    local cs = math.max(4, math.min(cfg.corner_size, math.floor(ww / 3), math.floor(wh / 3)))
    local in_l = rx < cs
    local in_r = rx >= ww - cs
    local in_t = ry < cs
    local in_b = ry >= wh - cs
    if in_t and in_l then return "tl" end
    if in_t and in_r then return "tr" end
    if in_b and in_l then return "bl" end
    if in_b and in_r then return "br" end
  end

  local top_h = math.min(cfg.top_zone_height, wh)
  local max_x = math.max(0, ww - cfg.right_exclude_width)
  if ry < top_h and rx < max_x then
    return "move"
  end
  return nil
end

local function _pdw_compute_rect(zone, ix, iy, iw, ih, dx, dy, min_w, min_h)
  if zone == "move" then
    return ix + dx, iy + dy, iw, ih
  elseif zone == "br" then
    return ix, iy, math.max(min_w, iw + dx), math.max(min_h, ih + dy)
  elseif zone == "bl" then
    local nw = math.max(min_w, iw - dx)
    local nx = ix + (iw - nw)
    return nx, iy, nw, math.max(min_h, ih + dy)
  elseif zone == "tr" then
    local nh = math.max(min_h, ih - dy)
    local ny = iy + (ih - nh)
    return ix, ny, math.max(min_w, iw + dx), nh
  elseif zone == "tl" then
    local nw = math.max(min_w, iw - dx)
    local nh = math.max(min_h, ih - dy)
    local nx = ix + (iw - nw)
    local ny = iy + (ih - nh)
    return nx, ny, nw, nh
  end
  return ix, iy, iw, ih
end

local function _pdw_apply(addr, zone, nx, ny, nw, nh)
  local target = "address:" .. addr
  if zone == "move" then
    hl.dispatch(hl.dsp.window.move({{ window = target, x = nx, y = ny, exact = true }}))
  else
    -- Hyprland's window.resize resizes symmetrically around center, so always
    -- follow resize with an exact move to keep the opposite corner anchored.
    hl.dispatch(hl.dsp.window.resize({{ window = target, x = nw, y = nh, exact = true }}))
    hl.dispatch(hl.dsp.window.move({{ window = target, x = nx, y = ny, exact = true }}))
  end
end

local function _pdw_tick()
  if _gen ~= _G._pdw_gen then
    _G._pdw_state = nil
    return
  end
  local st = _G._pdw_state
  if not st then return end
  local cfg = _G._pdw_cfg
  local cp = hl.get_cursor_pos()
  if not cp then
    hl.timer(_pdw_tick, {{ timeout = 8, type = "oneshot" }})
    return
  end
  local cx = math.floor(cp.x + 0.5)
  local cy = math.floor(cp.y + 0.5)
  local dx = cx - st.sx
  local dy = cy - st.sy

  if not st.active then
    if dx * dx + dy * dy >= cfg.drag_threshold * cfg.drag_threshold then
      st.active = true
      local nx, ny, nw, nh = _pdw_compute_rect(st.zone, st.ix, st.iy, st.iw, st.ih, dx, dy, cfg.min_width, cfg.min_height)
      _pdw_apply(st.addr, st.zone, nx, ny, nw, nh)
      st.lx, st.ly, st.lw, st.lh = nx, ny, nw, nh
    end
  else
    local nx, ny, nw, nh = _pdw_compute_rect(st.zone, st.ix, st.iy, st.iw, st.ih, dx, dy, cfg.min_width, cfg.min_height)
    if nx ~= st.lx or ny ~= st.ly or nw ~= st.lw or nh ~= st.lh then
      _pdw_apply(st.addr, st.zone, nx, ny, nw, nh)
      st.lx, st.ly, st.lw, st.lh = nx, ny, nw, nh
    end
  end

  if _G._pdw_state == st then
    hl.timer(_pdw_tick, {{ timeout = 8, type = "oneshot" }})
  end
end

local function _pdw_press()
  if _gen ~= _G._pdw_gen then return end
  local cfg = _G._pdw_cfg
  local cp = hl.get_cursor_pos()
  if not cp then return end
  local cx = math.floor(cp.x + 0.5)
  local cy = math.floor(cp.y + 0.5)

  local active_ws = {{}}
  for _, m in ipairs(hl.get_monitors()) do
    if m.active_workspace then
      active_ws[m.active_workspace.id] = true
    end
  end

  local floating = {{}}
  for _, w in ipairs(hl.get_windows()) do
    if w.floating and w.mapped and not w.hidden and (w.fullscreen or 0) == 0 then
      local ws = w.workspace
      if ws and active_ws[ws.id] then
        table.insert(floating, w)
      end
    end
  end
  table.sort(floating, function(a, b)
    return (a.focus_history_id or 999999) < (b.focus_history_id or 999999)
  end)

  for _, w in ipairs(floating) do
    local wx, wy = w.at.x, w.at.y
    local ww, wh = w.size.x, w.size.y
    if cx >= wx and cx < wx + ww and cy >= wy and cy < wy + wh then
      local zone = _pdw_hit_zone(cx, cy, w, cfg)
      if zone then
        _G._pdw_state = {{
          addr = w.address,
          zone = zone,
          sx = cx,
          sy = cy,
          ix = wx,
          iy = wy,
          iw = ww,
          ih = wh,
          active = false,
        }}
        hl.timer(_pdw_tick, {{ timeout = 8, type = "oneshot" }})
      else
        _G._pdw_state = nil
      end
      return
    end
  end
  _G._pdw_state = nil
end

local function _pdw_release()
  if _gen ~= _G._pdw_gen then return end
  _G._pdw_state = nil
end

table.insert(_G._pdw_binds, hl.bind("mouse:272", _pdw_press, {{ non_consuming = true }}))
table.insert(_G._pdw_binds, hl.bind("mouse:272", _pdw_release, {{ non_consuming = true, release = true }}))
"#
    )
}

fn build_lua_uninstall_script(owner_pid: u32) -> String {
    format!(
        r#"
if _G._pdw_owner == {owner_pid} then
  _G._pdw_gen = (_G._pdw_gen or 0) + 1
  _G._pdw_state = nil
  if _G._pdw_binds then
    for _, b in ipairs(_G._pdw_binds) do
      pcall(function() b:unbind() end)
    end
  end
  _G._pdw_binds = nil
  _G._pdw_owner = nil
end
"#
    )
}

fn run_daemon(cfg_path: PathBuf, stop_override: Option<std::sync::Arc<std::sync::atomic::AtomicBool>>) -> i32 {
    let sig = env::var("HYPRLAND_INSTANCE_SIGNATURE").unwrap_or_default();
    if sig.is_empty() {
        eprintln!("drag-window: HYPRLAND_INSTANCE_SIGNATURE is not set");
        return 1;
    }
    let sock1 = runtime_dir().join("hypr").join(sig).join(".socket.sock");
    if !sock1.exists() {
        eprintln!("drag-window: Hyprland socket not found at {}", sock1.display());
        return 1;
    }

    let term: &std::sync::atomic::AtomicBool = match stop_override.as_deref() {
        Some(flag) => flag,
        None => install_term_flag(),
    };
    let owner_pid = process::id();
    let mut cfg = load_config(&cfg_path);
    let mut cfg_mtime: Option<SystemTime> = fs::metadata(&cfg_path).and_then(|m| m.modified()).ok();

    let install_script = build_lua_install_script(&cfg, owner_pid);
    if let Some(resp) = hypr_eval(&sock1, &install_script) {
        if resp.trim() != "ok" {
            eprintln!("drag-window: hypr eval install response: {}", resp.trim());
        }
    }

    let mut last_cfg_check = Instant::now();
    let mut last_health_check = Instant::now();

    while !term.load(Ordering::Relaxed) {
        std::thread::sleep(Duration::from_millis(200));

        let now = Instant::now();
        if now.duration_since(last_cfg_check) >= Duration::from_millis(500) {
            last_cfg_check = now;
            if let Ok(meta) = fs::metadata(&cfg_path) {
                if let Ok(mtime) = meta.modified() {
                    if cfg_mtime != Some(mtime) {
                        cfg_mtime = Some(mtime);
                        cfg = load_config(&cfg_path);
                        let upd = format!(
                            "if _G._pdw_owner == {owner_pid} then _G._pdw_cfg = {} end",
                            build_lua_config_table(&cfg)
                        );
                        let _ = hypr_eval(&sock1, &upd);
                    }
                }
            }
        }

        // Re-install hooks automatically if `hyprctl reload` reset the Lua state.
        if now.duration_since(last_health_check) >= Duration::from_secs(3) {
            last_health_check = now;
            let probe = format!("if _G._pdw_owner ~= {owner_pid} then error('reinstall') end");
            if let Some(resp) = hypr_eval(&sock1, &probe) {
                if resp.contains("reinstall") {
                    let script = build_lua_install_script(&cfg, owner_pid);
                    let _ = hypr_eval(&sock1, &script);
                }
            }
        }
    }

    let _ = hypr_eval(&sock1, &build_lua_uninstall_script(owner_pid));
    0
}

pub fn run(args: &[String]) -> i32 {
    run_impl(args, None)
}

pub fn run_worker(args: &[String], ctx: crate::daemon::WorkerCtx) -> i32 {
    run_impl(args, Some(ctx.stop))
}

fn run_impl(args: &[String], stop_override: Option<std::sync::Arc<std::sync::atomic::AtomicBool>>) -> i32 {
    let mut cfg_path = default_config_path();
    let mut i = 0;
    let mut subcmd = "daemon";
    if let Some(first) = args.first() {
        if !first.starts_with('-') {
            subcmd = first.as_str();
            i = 1;
        }
    }
    while i < args.len() {
        match args[i].as_str() {
            "--config" => {
                if let Some(val) = args.get(i + 1) {
                    cfg_path = PathBuf::from(val);
                    i += 2;
                    continue;
                }
            }
            "--help" | "-h" => {
                println!(
                    "Usage: paithosh drag-window [daemon] [--config <path>]\n\n\
                     Hyprland Lua-hooked drag & 4-corner resize for floating windows without Super."
                );
                return 0;
            }
            _ => {}
        }
        i += 1;
    }

    match subcmd {
        "daemon" => run_daemon(cfg_path, stop_override),
        other => {
            eprintln!("drag-window: unknown subcommand '{other}'");
            1
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample_floating() -> ClientRect {
        ClientRect {
            address: "0x1234".into(),
            x: 100,
            y: 200,
            w: 600,
            h: 400,
            floating: true,
            mapped: true,
            hidden: false,
            fullscreen: 0,
            workspace_id: 1,
            focus_history_id: 0,
        }
    }

    #[test]
    fn tiled_windows_are_ignored() {
        let mut c = sample_floating();
        c.floating = false;
        let cfg = DragWindowConfig::default();
        assert_eq!(hit_test_zone(110, 210, &c, &cfg), None);
        assert_eq!(hit_test_zone(300, 210, &c, &cfg), None);
    }

    #[test]
    fn all_four_corners_have_priority() {
        let c = sample_floating();
        let cfg = DragWindowConfig::default();
        assert_eq!(hit_test_zone(105, 205, &c, &cfg), Some(HitZone::ResizeTopLeft));
        assert_eq!(hit_test_zone(695, 205, &c, &cfg), Some(HitZone::ResizeTopRight));
        assert_eq!(hit_test_zone(105, 595, &c, &cfg), Some(HitZone::ResizeBottomLeft));
        assert_eq!(hit_test_zone(695, 595, &c, &cfg), Some(HitZone::ResizeBottomRight));
    }

    #[test]
    fn top_zone_and_right_exclusion_work() {
        let c = sample_floating();
        let cfg = DragWindowConfig {
            top_zone_height: 36,
            right_exclude_width: 96,
            corner_size: 20,
            resize_enabled: true,
            ..Default::default()
        };
        assert_eq!(hit_test_zone(300, 215, &c, &cfg), Some(HitZone::Move));
        assert_eq!(hit_test_zone(650, 215, &c, &cfg), None);
        assert_eq!(hit_test_zone(300, 250, &c, &cfg), None);
    }

    #[test]
    fn corner_resize_clamps_to_min_size_and_anchors_opposite_edge() {
        let (x, y, w, h) = compute_resize_rect(
            HitZone::ResizeTopLeft,
            100,
            200,
            600,
            400,
            500,
            350,
            240,
            160,
        );
        assert_eq!((w, h), (240, 160));
        assert_eq!((x, y), (100 + (600 - 240), 200 + (400 - 160)));

        let (x2, y2, w2, h2) = compute_resize_rect(
            HitZone::ResizeBottomRight,
            100,
            200,
            600,
            400,
            50,
            -40,
            240,
            160,
        );
        assert_eq!((x2, y2, w2, h2), (100, 200, 650, 360));
    }

    #[test]
    fn lua_scripts_bind_non_consuming_mouse_272_and_anchor_resize() {
        let cfg = DragWindowConfig::default();
        let install = build_lua_install_script(&cfg, 4242);
        assert!(install.contains("hl.bind(\"mouse:272\", _pdw_press, { non_consuming = true })"));
        assert!(install.contains("hl.bind(\"mouse:272\", _pdw_release, { non_consuming = true, release = true })"));
        assert!(install.contains("hl.dsp.window.resize"));
        assert!(install.contains("hl.dsp.window.move"));
        assert!(!install.contains("hl.dsp.focus"));
        let uninstall = build_lua_uninstall_script(4242);
        assert!(uninstall.contains("_G._pdw_owner == 4242"));
        assert!(uninstall.contains("b:unbind()"));
    }
}
