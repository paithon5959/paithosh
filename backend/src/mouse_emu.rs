use std::env;
use std::ffi::CString;
use std::fs::{self, OpenOptions};
use std::io::{self, BufRead, Read, Seek, SeekFrom, Write};
use std::mem::{size_of, zeroed};
use std::os::unix::io::{AsRawFd, RawFd};
use std::os::unix::net::UnixStream;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::slice;
use std::sync::atomic::Ordering;
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use serde::Deserialize;

use crate::util::install_term_flag;

const UI_SET_EVBIT: libc::Ioctl = 0x4004_5564;
const UI_SET_KEYBIT: libc::Ioctl = 0x4004_5565;
const UI_SET_RELBIT: libc::Ioctl = 0x4004_5566;
const UI_DEV_CREATE: libc::Ioctl = 0x5501;
const UI_DEV_DESTROY: libc::Ioctl = 0x5502;

const EV_SYN: u16 = 0x00;
const EV_KEY: u16 = 0x01;
const EV_REL: u16 = 0x02;
const SYN_REPORT: u16 = 0x00;

const REL_X: u16 = 0x00;
const REL_Y: u16 = 0x01;
const REL_WHEEL: u16 = 0x08;

const BTN_LEFT: i32 = 0x110;
const BTN_RIGHT: i32 = 0x111;
const BTN_MIDDLE: i32 = 0x112;
const BUS_USB: u16 = 0x03;

const TICK_HZ: f64 = 120.0;
const TICK_DT: f64 = 1.0 / TICK_HZ;

#[repr(C)]
struct UInputUserDev {
    name: [u8; 80],
    id_bustype: u16,
    id_vendor: u16,
    id_product: u16,
    id_version: u16,
    ff_effects_max: u32,
    absmax: [i32; 64],
    absmin: [i32; 64],
    absfuzz: [i32; 64],
    absflat: [i32; 64],
}

#[repr(C)]
struct InputEvent {
    tv_sec: libc::c_long,
    tv_usec: libc::c_long,
    type_: u16,
    code: u16,
    value: i32,
}

#[derive(Debug, Clone, Deserialize, PartialEq)]
#[serde(default)]
pub struct MouseEmuConfig {
    pub modifier: String,
    pub slow_mod: String,
    pub fast_mod: String,
    pub key_left: String,
    pub key_down: String,
    pub key_up: String,
    pub key_right: String,
    pub key_left_click: String,
    pub key_right_click: String,
    pub key_middle_click: String,
    pub key_scroll_up: String,
    pub key_scroll_down: String,
    pub accel_curve: String,
    pub curve_mode: String,
    pub base_speed: f64,
    pub max_speed: f64,
    pub accel_time_ms: f64,
    pub smoothness: f64,
    pub curve_strength: f64,
    pub scroll_speed: f64,
    pub slow_multiplier: f64,
    pub fast_multiplier: f64,
}

impl Default for MouseEmuConfig {
    fn default() -> Self {
        Self {
            modifier: "ALT".into(),
            slow_mod: "SHIFT".into(),
            fast_mod: "CTRL".into(),
            key_left: "h".into(),
            key_down: "j".into(),
            key_up: "k".into(),
            key_right: "l".into(),
            key_left_click: "u".into(),
            key_right_click: "o".into(),
            key_middle_click: "i".into(),
            key_scroll_up: "n".into(),
            key_scroll_down: "m".into(),
            accel_curve: "s_curve".into(),
            curve_mode: "arc".into(),
            base_speed: 260.0,
            max_speed: 1100.0,
            accel_time_ms: 420.0,
            smoothness: 0.45,
            curve_strength: 0.55,
            scroll_speed: 14.0,
            slow_multiplier: 0.30,
            fast_multiplier: 2.0,
        }
    }
}

struct VirtualMouse {
    fd: libc::c_int,
}

impl VirtualMouse {
    fn open() -> Result<Self, String> {
        let dev_path = env::var("PAITHOSH_UINPUT_DEV").unwrap_or_else(|_| "/dev/uinput".into());
        let c_path = CString::new(dev_path.as_str()).map_err(|_| "invalid uinput path".to_string())?;
        let fd = unsafe { libc::open(c_path.as_ptr(), libc::O_WRONLY | libc::O_NONBLOCK) };
        if fd < 0 {
            return Err(format!(
                "failed to open {dev_path}: {}",
                io::Error::last_os_error()
            ));
        }
        unsafe {
            let mut ok = libc::ioctl(fd, UI_SET_EVBIT, EV_KEY as libc::c_int) >= 0;
            ok &= libc::ioctl(fd, UI_SET_KEYBIT, BTN_LEFT) >= 0;
            ok &= libc::ioctl(fd, UI_SET_KEYBIT, BTN_RIGHT) >= 0;
            ok &= libc::ioctl(fd, UI_SET_KEYBIT, BTN_MIDDLE) >= 0;
            ok &= libc::ioctl(fd, UI_SET_EVBIT, EV_REL as libc::c_int) >= 0;
            ok &= libc::ioctl(fd, UI_SET_RELBIT, REL_X as libc::c_int) >= 0;
            ok &= libc::ioctl(fd, UI_SET_RELBIT, REL_Y as libc::c_int) >= 0;
            ok &= libc::ioctl(fd, UI_SET_RELBIT, REL_WHEEL as libc::c_int) >= 0;

            let mut udev: UInputUserDev = zeroed();
            let name = b"paithosh-mouse-emu";
            udev.name[..name.len()].copy_from_slice(name);
            udev.id_bustype = BUS_USB;
            udev.id_vendor = 0x1234;
            udev.id_product = 0x5679;
            udev.id_version = 1;

            if !ok || !write_all_raw(fd, &udev) || libc::ioctl(fd, UI_DEV_CREATE) < 0 {
                libc::close(fd);
                return Err("failed to create uinput relative mouse device".into());
            }
        }
        Ok(Self { fd })
    }

    fn emit(&self, etype: u16, code: u16, val: i32) {
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default();
        let ev = InputEvent {
            tv_sec: now.as_secs() as libc::c_long,
            tv_usec: now.subsec_micros() as libc::c_long,
            type_: etype,
            code,
            value: val,
        };
        let _ = write_all_raw(self.fd, &ev);
    }

    fn move_rel(&self, dx: i32, dy: i32) {
        if dx == 0 && dy == 0 {
            return;
        }
        if dx != 0 {
            self.emit(EV_REL, REL_X, dx);
        }
        if dy != 0 {
            self.emit(EV_REL, REL_Y, dy);
        }
        self.emit(EV_SYN, SYN_REPORT, 0);
    }

    fn scroll(&self, delta: i32) {
        if delta == 0 {
            return;
        }
        self.emit(EV_REL, REL_WHEEL, delta);
        self.emit(EV_SYN, SYN_REPORT, 0);
    }

    fn button(&self, btn: i32, pressed: bool) {
        self.emit(EV_KEY, btn as u16, if pressed { 1 } else { 0 });
        self.emit(EV_SYN, SYN_REPORT, 0);
    }
}

impl Drop for VirtualMouse {
    fn drop(&mut self) {
        unsafe {
            let _ = libc::ioctl(self.fd, UI_DEV_DESTROY);
            libc::close(self.fd);
        }
    }
}

fn write_all_raw<T>(fd: libc::c_int, data: &T) -> bool {
    let bytes = unsafe { slice::from_raw_parts((data as *const T).cast::<u8>(), size_of::<T>()) };
    let mut off = 0;
    while off < bytes.len() {
        let rc = unsafe {
            libc::write(
                fd,
                bytes[off..].as_ptr().cast::<libc::c_void>(),
                bytes.len() - off,
            )
        };
        if rc <= 0 {
            return false;
        }
        off += rc as usize;
    }
    true
}

pub fn eval_accel_curve(curve: &str, t: f64) -> f64 {
    let u = t.clamp(0.0, 1.0);
    match curve {
        "linear" => u,
        "ease_in" => u * u,
        "exponential" => {
            let k = 3.0_f64;
            ((k * u).exp() - 1.0) / (k.exp() - 1.0)
        }
        _ => u * u * (3.0 - 2.0 * u), // s_curve (smoothstep)
    }
}

fn wrap_angle(mut a: f64) -> f64 {
    let pi = std::f64::consts::PI;
    while a > pi {
        a -= 2.0 * pi;
    }
    while a < -pi {
        a += 2.0 * pi;
    }
    a
}

#[derive(Default)]
struct HeldKeys {
    left: bool,
    right: bool,
    up: bool,
    down: bool,
    scroll_up: bool,
    scroll_down: bool,
    slow: bool,
    fast: bool,
    btn_left: bool,
    btn_right: bool,
    btn_middle: bool,
}

impl HeldKeys {
    fn any_move(&self) -> bool {
        self.left || self.right || self.up || self.down
    }

    fn any_scroll(&self) -> bool {
        self.scroll_up || self.scroll_down
    }
}

#[derive(Default)]
struct PhysicsState {
    vx: f64,
    vy: f64,
    ax: f64,
    ay: f64,
    ramp_t: f64,
    rem_x: f64,
    rem_y: f64,
    rem_scroll: f64,
}

impl PhysicsState {
    fn step(&mut self, held: &HeldKeys, cfg: &MouseEmuConfig, dt: f64) -> (i32, i32, i32) {
        let mut ix = 0.0_f64;
        let mut iy = 0.0_f64;
        if held.left {
            ix -= 1.0;
        }
        if held.right {
            ix += 1.0;
        }
        if held.up {
            iy -= 1.0;
        }
        if held.down {
            iy += 1.0;
        }

        let input_len = (ix * ix + iy * iy).sqrt();
        let has_input = input_len > 0.001;
        if has_input {
            ix /= input_len;
            iy /= input_len;
        }

        let accel_sec = (cfg.accel_time_ms.clamp(50.0, 2000.0)) / 1000.0;
        let smooth = cfg.smoothness.clamp(0.0, 1.0);
        let curve_s = cfg.curve_strength.clamp(0.0, 1.0);

        if has_input {
            self.ramp_t = (self.ramp_t + dt / accel_sec).min(1.0);
        } else {
            self.ramp_t = 0.0;
        }

        let speed_mult = if held.slow {
            cfg.slow_multiplier.clamp(0.08, 0.9)
        } else if held.fast {
            cfg.fast_multiplier.clamp(1.1, 4.0)
        } else {
            1.0
        };

        let base = cfg.base_speed.clamp(40.0, 1500.0);
        let max_s = cfg.max_speed.clamp(base, 4000.0);
        let f = eval_accel_curve(&cfg.accel_curve, self.ramp_t);
        let target_speed = (base + (max_s - base) * f) * speed_mult;

        let tx = if has_input { ix * target_speed } else { 0.0 };
        let ty = if has_input { iy * target_speed } else { 0.0 };

        // Smooth acceleration & turning, but crisp braking on release so cursor never drifts on ice
        let tau = if has_input {
            0.006 + smooth * 0.065
        } else {
            0.003 + smooth * 0.012
        };
        let alpha = 1.0 - (-dt / tau).exp();

        if has_input && cfg.curve_mode == "arc" {
            let cur_speed = (self.vx * self.vx + self.vy * self.vy).sqrt();
            if cur_speed > 20.0 {
                let cur_ang = self.vy.atan2(self.vx);
                let tgt_ang = iy.atan2(ix);
                let diff = wrap_angle(tgt_ang - cur_ang);
                // Lower curve_strength -> tighter turn; higher -> wider, smoother arc.
                let turn_rate = 14.0 - curve_s * 9.5; // rad/s (14.0 .. 4.5)
                let max_step = turn_rate * dt;
                let new_ang = if diff.abs() <= max_step {
                    tgt_ang
                } else {
                    cur_ang + diff.signum() * max_step
                };
                let new_speed = cur_speed + (target_speed - cur_speed) * alpha;
                self.vx = new_ang.cos() * new_speed;
                self.vy = new_ang.sin() * new_speed;
            } else {
                self.vx += (tx - self.vx) * alpha;
                self.vy += (ty - self.vy) * alpha;
            }
            self.ax = 0.0;
            self.ay = 0.0;
        } else if has_input && cfg.curve_mode == "fluid" {
            // Critically-damped 2nd-order spring on 2D velocity + subtle perpendicular arc bias on reversals
            let omega = 26.0 - curve_s * 14.0; // rad/s (26 .. 12)
            let mut goal_x = tx;
            let mut goal_y = ty;
            let cur_speed = (self.vx * self.vx + self.vy * self.vy).sqrt();
            if cur_speed > 40.0 && curve_s > 0.05 {
                let dot = (self.vx * ix + self.vy * iy) / cur_speed;
                if dot < -0.75 {
                    // Gentle perpendicular arc kick so 180° reversals sweep organically
                    let kick = target_speed * 0.28 * curve_s;
                    goal_x += -iy * kick;
                    goal_y += ix * kick;
                }
            }
            let fx = omega * omega * (goal_x - self.vx) - 2.0 * omega * self.ax;
            let fy = omega * omega * (goal_y - self.vy) - 2.0 * omega * self.ay;
            self.ax += fx * dt;
            self.ay += fy * dt;
            self.vx += self.ax * dt;
            self.vy += self.ay * dt;
        } else {
            self.vx += (tx - self.vx) * alpha;
            self.vy += (ty - self.vy) * alpha;
            self.ax = 0.0;
            self.ay = 0.0;
        }

        if !has_input && (self.vx * self.vx + self.vy * self.vy) < 625.0 {
            self.vx = 0.0;
            self.vy = 0.0;
            self.ax = 0.0;
            self.ay = 0.0;
            self.rem_x = 0.0;
            self.rem_y = 0.0;
        }

        self.rem_x += self.vx * dt;
        self.rem_y += self.vy * dt;
        let dx = self.rem_x.trunc() as i32;
        let dy = self.rem_y.trunc() as i32;
        self.rem_x -= dx as f64;
        self.rem_y -= dy as f64;

        // Scroll accumulator
        let mut dscroll = 0;
        if held.any_scroll() {
            let sdir = if held.scroll_up { 1.0 } else { 0.0 } - if held.scroll_down { 1.0 } else { 0.0 };
            let srate = cfg.scroll_speed.clamp(2.0, 60.0) * speed_mult;
            self.rem_scroll += sdir * srate * dt;
            dscroll = self.rem_scroll.trunc() as i32;
            self.rem_scroll -= dscroll as f64;
        } else {
            self.rem_scroll = 0.0;
        }

        (dx, dy, dscroll)
    }

    fn is_idle(&self, held: &HeldKeys) -> bool {
        !held.any_move()
            && !held.any_scroll()
            && self.vx.abs() < 0.01
            && self.vy.abs() < 0.01
            && self.ramp_t <= 0.0001
    }
}

fn runtime_dir() -> PathBuf {
    PathBuf::from(env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/tmp".into()))
}

fn event_file_path_in(dir: &Path) -> PathBuf {
    dir.join("paithosh-mouse-emu.ev")
}

fn daemon_event_file_path_in(dir: &Path, pid: u32) -> PathBuf {
    dir.join(format!("paithosh-mouse-emu-{pid}.ev"))
}

fn active_pid_file_path_in(dir: &Path) -> PathBuf {
    dir.join("paithosh-mouse-emu.pid")
}

fn resolve_send_event_path_in(dir: &Path) -> PathBuf {
    if let Ok(raw) = fs::read_to_string(active_pid_file_path_in(dir))
        && let Ok(pid) = raw.trim().parse::<u32>()
    {
        return daemon_event_file_path_in(dir, pid);
    }
    event_file_path_in(dir)
}

struct ActiveEventGuard {
    pid_file: PathBuf,
    pid_text: String,
    ev_path: PathBuf,
}

impl ActiveEventGuard {
    fn register(dir: &Path, pid: u32) -> Self {
        let pid_file = active_pid_file_path_in(dir);
        let pid_text = pid.to_string();
        let ev_path = daemon_event_file_path_in(dir, pid);
        let _ = fs::write(&ev_path, b"");
        let _ = crate::util::force_atomic_write_text(&pid_file, &pid_text);
        Self {
            pid_file,
            pid_text,
            ev_path,
        }
    }
}

impl Drop for ActiveEventGuard {
    fn drop(&mut self) {
        if let Ok(cur) = fs::read_to_string(&self.pid_file)
            && cur.trim() == self.pid_text
        {
            let _ = fs::remove_file(&self.pid_file);
        }
        let _ = fs::remove_file(&self.ev_path);
    }
}

fn open_hypr_socket2() -> Option<UnixStream> {
    let sig = env::var("HYPRLAND_INSTANCE_SIGNATURE").ok()?;
    if sig.is_empty() {
        return None;
    }
    let rt = env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/tmp".into());
    let sock2 = PathBuf::from(rt).join("hypr").join(sig).join(".socket2.sock");
    let s = UnixStream::connect(&sock2).ok()?;
    s.set_nonblocking(true).ok()?;
    Some(s)
}

fn sanitize_token(raw: &str) -> String {
    raw.chars()
        .filter(|c| c.is_ascii_alphanumeric() || *c == '_' || *c == ' ')
        .collect::<String>()
        .trim()
        .to_string()
}

fn combine_mods(base: &str, extra: &str) -> Option<String> {
    let b = sanitize_token(base).to_uppercase();
    let e = sanitize_token(extra).to_uppercase();
    if e.is_empty() || b.split_whitespace().any(|t| t == e) {
        return None;
    }
    if b.is_empty() {
        Some(e)
    } else {
        Some(format!("{b} {e}"))
    }
}

fn format_lua_combo(mods: &str, key: &str) -> String {
    let mut parts: Vec<&str> = mods.split_whitespace().filter(|s| !s.is_empty()).collect();
    if !key.is_empty() {
        parts.push(key);
    }
    parts.join(" + ")
}

fn lua_escape(s: &str) -> String {
    s.replace('\\', "\\\\").replace('"', "\\\"")
}

fn lua_mod_expr(mod_str: &str) -> String {
    let upper = mod_str.to_uppercase();
    let mut clauses = Vec::new();
    if upper.contains("ALT") {
        clauses.push("(hl.is_key_down(\"Alt_L\") or hl.is_key_down(\"Alt_R\"))");
    }
    if upper.contains("SUPER") {
        clauses.push("(hl.is_key_down(\"Super_L\") or hl.is_key_down(\"Super_R\"))");
    }
    if upper.contains("CTRL") || upper.contains("CONTROL") {
        clauses.push("(hl.is_key_down(\"Control_L\") or hl.is_key_down(\"Control_R\"))");
    }
    if upper.contains("SHIFT") {
        clauses.push("(hl.is_key_down(\"Shift_L\") or hl.is_key_down(\"Shift_R\"))");
    }
    if clauses.is_empty() {
        "false".into()
    } else {
        clauses.join(" and ")
    }
}

fn lua_key_check(key_raw: &str) -> String {
    let k = sanitize_token(key_raw);
    if k.is_empty() {
        "false".into()
    } else {
        format!("hl.is_key_down(\"{k}\")")
    }
}

fn build_hypr_binds(cfg: &MouseEmuConfig, ev_path: &str, owner_pid: u32) -> (Vec<String>, Vec<String>) {
    let mut lua_lines = Vec::new();
    let mut registered: Vec<String> = Vec::new();

    let base_mod = sanitize_token(&cfg.modifier).to_uppercase();
    let slow_combo = combine_mods(&base_mod, &cfg.slow_mod);
    let fast_combo = combine_mods(&base_mod, &cfg.fast_mod);
    let ev_esc = lua_escape(ev_path);

    let mod_expr = lua_mod_expr(&base_mod);
    let slow_expr = if slow_combo.is_some() {
        lua_mod_expr(&cfg.slow_mod)
    } else {
        "false".into()
    };
    let fast_expr = if fast_combo.is_some() {
        lua_mod_expr(&cfg.fast_mod)
    } else {
        "false".into()
    };

    // In-process Lua state poller using hl.is_key_down + 8ms oneshot timer while hold modifier is down.
    // Eliminates Hyprland bindr single-slot release drops on overlapping/rolling key presses.
    lua_lines.push(format!("_G._pmu_owner = {owner_pid}"));
    lua_lines.push("_G._pmu_gen = (_G._pmu_gen or 0) + 1".into());
    lua_lines.push("local _gen = _G._pmu_gen".into());
    lua_lines.push("local _pumping = false".into());
    lua_lines.push("local _last_mask = -1".into());
    lua_lines.push(format!(
        "local function _pmu_write(m) if m == _last_mask then return end _last_mask = m; local f = io.open(\"{ev_esc}\", \"a\"); if f then f:write(\"state \", tostring(m), \"\\n\"); f:close() end end"
    ));
    lua_lines.push(format!(
        "local function _pmu_sample() \
         if not ({mod_expr}) then return 0, false end \
         local m = 0 \
         if {kl} then m = m + 1 end \
         if {kd} then m = m + 2 end \
         if {ku} then m = m + 4 end \
         if {kr} then m = m + 8 end \
         if {su} then m = m + 16 end \
         if {sd} then m = m + 32 end \
         if {bl} then m = m + 64 end \
         if {br} then m = m + 128 end \
         if {bm} then m = m + 256 end \
         if {slow_expr} then m = m + 512 end \
         if {fast_expr} then m = m + 1024 end \
         return m, true end",
        kl = lua_key_check(&cfg.key_left),
        kd = lua_key_check(&cfg.key_down),
        ku = lua_key_check(&cfg.key_up),
        kr = lua_key_check(&cfg.key_right),
        su = lua_key_check(&cfg.key_scroll_up),
        sd = lua_key_check(&cfg.key_scroll_down),
        bl = lua_key_check(&cfg.key_left_click),
        br = lua_key_check(&cfg.key_right_click),
        bm = lua_key_check(&cfg.key_middle_click),
    ));
    lua_lines.push(
        "local function _pmu_tick() \
         if _gen ~= _G._pmu_gen then _pumping = false; return end \
         local m, active = _pmu_sample() \
         _pmu_write(m) \
         if active then hl.timer(_pmu_tick, { timeout = 8, type = \"oneshot\" }) else _pumping = false end end"
            .into(),
    );
    lua_lines.push(
        "local function _pmu_wake() \
         if _gen ~= _G._pmu_gen then return end \
         local m, active = _pmu_sample() \
         _pmu_write(m) \
         if active and not _pumping then _pumping = true; hl.timer(_pmu_tick, { timeout = 8, type = \"oneshot\" }) end end"
            .into(),
    );

    // Bind press-only to consume keys in Hyprland and wake the real-state poller
    let mut add_consume = |mods: &str, key_raw: &str| {
        let key = sanitize_token(key_raw);
        if key.is_empty() {
            return;
        }
        let combo = format_lua_combo(mods, &key);
        if !registered.contains(&combo) {
            lua_lines.push(format!(
                "hl.bind(\"{combo}\", _pmu_wake, {{ locked = true }})"
            ));
            registered.push(combo);
        }
    };

    let all_keys = [
        &cfg.key_left,
        &cfg.key_down,
        &cfg.key_up,
        &cfg.key_right,
        &cfg.key_scroll_up,
        &cfg.key_scroll_down,
        &cfg.key_left_click,
        &cfg.key_right_click,
        &cfg.key_middle_click,
    ];
    for k in all_keys {
        add_consume(&base_mod, k);
        if let Some(ref sm) = slow_combo {
            add_consume(sm, k);
        }
        if let Some(ref fm) = fast_combo {
            add_consume(fm, k);
        }
    }

    (lua_lines, registered)
}

fn run_hyprctl_eval(lines: &[String]) {
    if lines.is_empty() {
        return;
    }
    let script = lines.join("\n");
    if let Ok(sig) = env::var("HYPRLAND_INSTANCE_SIGNATURE")
        && !sig.is_empty()
    {
        let sock1 = crate::util::runtime_dir().join("hypr").join(sig).join(".socket.sock");
        if sock1.exists() {
            let payload = format!("eval {script}");
            let _ = crate::util::hypr_query(&sock1, payload.as_bytes(), 250);
            return;
        }
    }
    let _ = Command::new("hyprctl")
        .args(["eval", &script])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();
}

fn build_hypr_unbind_script(registered: &[String], owner_pid: u32) -> Vec<String> {
    if registered.is_empty() {
        return Vec::new();
    }
    let mut cmds: Vec<String> = Vec::with_capacity(registered.len() + 3);
    cmds.push(format!("if _G._pmu_owner == {owner_pid} then"));
    cmds.push("_G._pmu_gen = (_G._pmu_gen or 0) + 1".into());
    cmds.extend(
        registered
            .iter()
            .map(|combo| format!("hl.unbind(\"{combo}\")")),
    );
    cmds.push("end".into());
    cmds
}

struct HyprBindGuard {
    registered: Vec<String>,
    ev_path: String,
    owner_pid: u32,
}

impl HyprBindGuard {
    fn new(ev_path: PathBuf, owner_pid: u32) -> Self {
        Self {
            registered: Vec::new(),
            ev_path: ev_path.to_string_lossy().into_owned(),
            owner_pid,
        }
    }

    fn unbind_all(&mut self) {
        if self.registered.is_empty() {
            return;
        }
        let cmds = build_hypr_unbind_script(&self.registered, self.owner_pid);
        self.registered.clear();
        run_hyprctl_eval(&cmds);
    }

    fn apply(&mut self, cfg: &MouseEmuConfig) {
        self.unbind_all();
        let (cmds, reg) = build_hypr_binds(cfg, &self.ev_path, self.owner_pid);
        run_hyprctl_eval(&cmds);
        self.registered = reg;
    }
}

impl Drop for HyprBindGuard {
    fn drop(&mut self) {
        self.unbind_all();
    }
}

struct SharedState {
    cfg: MouseEmuConfig,
    cfg_dirty: bool,
    held: HeldKeys,
    pending_btns: Vec<(i32, bool)>,
    stdin_eof: bool,
}

fn apply_state_mask(st: &mut SharedState, mask: u32) {
    st.held.left = (mask & 1) != 0;
    st.held.down = (mask & 2) != 0;
    st.held.up = (mask & 4) != 0;
    st.held.right = (mask & 8) != 0;
    st.held.scroll_up = (mask & 16) != 0;
    st.held.scroll_down = (mask & 32) != 0;
    st.held.slow = (mask & 512) != 0;
    st.held.fast = (mask & 1024) != 0;

    let bl = (mask & 64) != 0;
    if st.held.btn_left != bl {
        st.held.btn_left = bl;
        st.pending_btns.push((BTN_LEFT, bl));
    }
    let br = (mask & 128) != 0;
    if st.held.btn_right != br {
        st.held.btn_right = br;
        st.pending_btns.push((BTN_RIGHT, br));
    }
    let bm = (mask & 256) != 0;
    if st.held.btn_middle != bm {
        st.held.btn_middle = bm;
        st.pending_btns.push((BTN_MIDDLE, bm));
    }
}

fn apply_event_line(st: &mut SharedState, line: &str) {
    let mut parts = line.split_whitespace();
    let Some(verb) = parts.next() else { return };
    if verb == "state" {
        if let Some(m_str) = parts.next()
            && let Ok(mask) = m_str.parse::<u32>()
        {
            apply_state_mask(st, mask);
        }
        return;
    }
    if verb == "release-all" {
        apply_state_mask(st, 0);
        return;
    }
    let is_down = match verb {
        "down" => true,
        "up" => false,
        _ => return,
    };
    let Some(raw_act) = parts.next() else { return };
    let (act, mod_hint) = if let Some(base) = raw_act.strip_suffix("_slow") {
        (base, Some("slow"))
    } else if let Some(base) = raw_act.strip_suffix("_fast") {
        (base, Some("fast"))
    } else {
        (raw_act, None)
    };

    if is_down {
        match mod_hint {
            Some("slow") => st.held.slow = true,
            Some("fast") => st.held.fast = true,
            None => {}
            _ => {}
        }
    }

    match act {
        "left" => st.held.left = is_down,
        "right" => st.held.right = is_down,
        "up" => st.held.up = is_down,
        "down" => st.held.down = is_down,
        "scroll_up" => st.held.scroll_up = is_down,
        "scroll_down" => st.held.scroll_down = is_down,
        "slow" => st.held.slow = is_down,
        "fast" => st.held.fast = is_down,
        "btn_left" => {
            if st.held.btn_left != is_down {
                st.held.btn_left = is_down;
                st.pending_btns.push((BTN_LEFT, is_down));
            }
        }
        "btn_right" => {
            if st.held.btn_right != is_down {
                st.held.btn_right = is_down;
                st.pending_btns.push((BTN_RIGHT, is_down));
            }
        }
        "btn_middle" => {
            if st.held.btn_middle != is_down {
                st.held.btn_middle = is_down;
                st.pending_btns.push((BTN_MIDDLE, is_down));
            }
        }
        _ => {}
    }
}

fn run_send_in(dir: &Path, args: &[String]) -> i32 {
    if args.is_empty() {
        eprintln!("Usage: paithosh mouse-emu send <down|up|release-all> [action]");
        return 1;
    }
    let path = resolve_send_event_path_in(dir);
    if let Ok(mut f) = OpenOptions::new().create(true).append(true).open(&path) {
        let _ = writeln!(f, "{}", args.join(" "));
    }
    0
}

fn run_send(args: &[String]) -> i32 {
    run_send_in(&runtime_dir(), args)
}

struct InotifyWatch {
    fd: RawFd,
    _wd: i32,
}

impl InotifyWatch {
    fn new(path: &std::path::Path) -> Option<Self> {
        let c_path = CString::new(path.to_string_lossy().as_bytes()).ok()?;
        let fd = unsafe { libc::inotify_init1(libc::IN_NONBLOCK | libc::IN_CLOEXEC) };
        if fd < 0 {
            return None;
        }
        let wd = unsafe { libc::inotify_add_watch(fd, c_path.as_ptr(), libc::IN_MODIFY) };
        if wd < 0 {
            unsafe { libc::close(fd) };
            return None;
        }
        Some(Self { fd, _wd: wd })
    }

    fn drain(&self) {
        let mut buf = [0u8; 512];
        loop {
            let n = unsafe { libc::read(self.fd, buf.as_mut_ptr().cast(), buf.len()) };
            if n <= 0 {
                break;
            }
        }
    }
}

impl AsRawFd for InotifyWatch {
    fn as_raw_fd(&self) -> RawFd {
        self.fd
    }
}

impl Drop for InotifyWatch {
    fn drop(&mut self) {
        unsafe { libc::close(self.fd) };
    }
}

fn run_daemon(
    stop_override: Option<std::sync::Arc<std::sync::atomic::AtomicBool>>,
    rx_override: Option<std::sync::mpsc::Receiver<String>>,
) -> i32 {
    let term: &std::sync::atomic::AtomicBool = match stop_override.as_deref() {
        Some(flag) => flag,
        None => install_term_flag(),
    };
    let vmouse = match VirtualMouse::open() {
        Ok(v) => v,
        Err(err) => {
            eprintln!("paithosh mouse-emu: {err}");
            return 1;
        }
    };

    let pid = std::process::id();
    let rt_dir = runtime_dir();
    let active_guard = ActiveEventGuard::register(&rt_dir, pid);
    let ev_path = active_guard.ev_path.clone();
    let mut ev_file = match OpenOptions::new()
        .read(true)
        .write(true)
        .create(true)
        .open(&ev_path)
    {
        Ok(f) => f,
        Err(err) => {
            eprintln!("paithosh mouse-emu: failed to open {}: {err}", ev_path.display());
            return 1;
        }
    };
    let mut ev_offset: u64 = 0;
    let mut ev_buf = String::new();

    let shared = Arc::new(Mutex::new(SharedState {
        cfg: MouseEmuConfig::default(),
        cfg_dirty: true,
        held: HeldKeys::default(),
        pending_btns: Vec::new(),
        stdin_eof: false,
    }));

    // Stdin/channel config reader thread (JSON lines from MouseEmuService.qml)
    let shared_stdin = Arc::clone(&shared);
    if let Some(rx) = rx_override {
        thread::spawn(move || {
            for txt in rx {
                let trimmed = txt.trim();
                if trimmed.is_empty() {
                    continue;
                }
                if let Ok(new_cfg) = serde_json::from_str::<MouseEmuConfig>(trimmed)
                    && let Ok(mut st) = shared_stdin.lock()
                {
                    st.cfg = new_cfg;
                    st.cfg_dirty = true;
                }
            }
            if let Ok(mut st) = shared_stdin.lock() {
                st.stdin_eof = true;
            }
        });
    } else {
        thread::spawn(move || {
            let stdin = io::stdin();
            for line in stdin.lock().lines() {
                match line {
                    Ok(txt) => {
                        let trimmed = txt.trim();
                        if trimmed.is_empty() {
                            continue;
                        }
                        if let Ok(new_cfg) = serde_json::from_str::<MouseEmuConfig>(trimmed)
                            && let Ok(mut st) = shared_stdin.lock()
                        {
                            st.cfg = new_cfg;
                            st.cfg_dirty = true;
                        }
                    }
                    Err(_) => break,
                }
            }
            if let Ok(mut st) = shared_stdin.lock() {
                st.stdin_eof = true;
            }
        });
    }

    let mut bind_guard = HyprBindGuard::new(ev_path.clone(), pid);
    let ev_watch = InotifyWatch::new(&ev_path);
    let mut hypr_sock = open_hypr_socket2();
    let mut hypr_buf = String::new();
    let mut hypr_raw = [0u8; 2048];
    let mut physics = PhysicsState::default();
    let mut last_tick = Instant::now();

    while !term.load(Ordering::Relaxed) {
        // Re-apply Hyprland binds whenever Hyprland reloads its config
        if let Some(ref mut sock) = hypr_sock {
            let mut drop_sock = false;
            loop {
                match sock.read(&mut hypr_raw) {
                    Ok(0) => {
                        drop_sock = true;
                        break;
                    }
                    Ok(n) => {
                        hypr_buf.push_str(&String::from_utf8_lossy(&hypr_raw[..n]));
                        let mut reloaded = false;
                        while let Some(pos) = hypr_buf.find('\n') {
                            let line = hypr_buf[..pos].trim();
                            if line.starts_with("configreloaded>>") {
                                reloaded = true;
                            }
                            hypr_buf.drain(..=pos);
                        }
                        if reloaded && let Ok(mut st) = shared.lock() {
                            st.cfg_dirty = true;
                        }
                    }
                    Err(e) if e.kind() == io::ErrorKind::WouldBlock => break,
                    Err(_) => {
                        drop_sock = true;
                        break;
                    }
                }
            }
            if drop_sock {
                hypr_sock = None;
            }
        }

        // Drain newly appended lines from tmpfs event file in strict FIFO order
        if ev_file.seek(SeekFrom::Start(ev_offset)).is_ok() {
            let mut chunk = String::new();
            if let Ok(n) = ev_file.read_to_string(&mut chunk)
                && n > 0
            {
                ev_offset += n as u64;
                ev_buf.push_str(&chunk);
                if let Ok(mut st) = shared.lock() {
                    while let Some(pos) = ev_buf.find('\n') {
                        let line = ev_buf[..pos].trim().to_string();
                        ev_buf.drain(..=pos);
                        if !line.is_empty() {
                            apply_event_line(&mut st, &line);
                        }
                    }
                }
            }
        }

        let (cfg_to_apply, btns, dx, dy, dscroll, idle, eof) = {
            let Ok(mut st) = shared.lock() else { break };
            let cfg_update = if st.cfg_dirty {
                st.cfg_dirty = false;
                Some(st.cfg.clone())
            } else {
                None
            };
            let btns: Vec<(i32, bool)> = st.pending_btns.drain(..).collect();
            let now = Instant::now();
            let dt = (now.duration_since(last_tick).as_secs_f64()).clamp(0.001, 0.05);
            last_tick = now;
            let (dx, dy, dscroll) = physics.step(&st.held, &st.cfg, dt);
            let idle = physics.is_idle(&st.held);
            (cfg_update, btns, dx, dy, dscroll, idle, st.stdin_eof)
        };

        if eof {
            break;
        }
        if let Some(new_cfg) = cfg_to_apply {
            bind_guard.apply(&new_cfg);
        }
        for (btn, pressed) in btns {
            vmouse.button(btn, pressed);
        }
        if dx != 0 || dy != 0 {
            vmouse.move_rel(dx, dy);
        }
        if dscroll != 0 {
            vmouse.scroll(dscroll);
        }

        if idle && ev_offset > 65_536 && ev_buf.is_empty() {
            let _ = ev_file.set_len(0);
            ev_offset = 0;
        }

        // Block on inotify+poll when idle (~2/s safety timeout, <0.2ms wakeup); 120Hz when active
        if idle {
            if let Some(ref w) = ev_watch {
                let mut fds = Vec::with_capacity(2);
                fds.push(libc::pollfd {
                    fd: w.as_raw_fd(),
                    events: libc::POLLIN,
                    revents: 0,
                });
                if let Some(ref sock) = hypr_sock {
                    fds.push(libc::pollfd {
                        fd: sock.as_raw_fd(),
                        events: libc::POLLIN,
                        revents: 0,
                    });
                }
                unsafe {
                    libc::poll(fds.as_mut_ptr(), fds.len() as libc::nfds_t, 250);
                }
                w.drain();
            } else {
                thread::sleep(Duration::from_millis(10));
            }
        } else {
            thread::sleep(Duration::from_micros((TICK_DT * 1_000_000.0) as u64));
        }
    }

    drop(active_guard);
    0
}

pub fn run(args: &[String]) -> i32 {
    let Some(sub) = args.first().map(String::as_str) else {
        println!("Usage: paithosh mouse-emu <daemon|send ...>");
        return 1;
    };
    match sub {
        "daemon" => run_daemon(None, None),
        "send" => run_send(&args[1..]),
        "-h" | "--help" => {
            println!("Usage: paithosh mouse-emu <daemon|send ...>");
            0
        }
        other => {
            eprintln!("paithosh mouse-emu: unknown action '{other}'");
            1
        }
    }
}

pub fn run_worker(_args: &[String], mut ctx: crate::daemon::WorkerCtx) -> i32 {
    let rx = ctx.rx.take();
    run_daemon(Some(ctx.stop), rx)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn accel_curves_bounded_and_monotonic() {
        for curve in ["linear", "ease_in", "s_curve", "exponential"] {
            assert!((eval_accel_curve(curve, 0.0) - 0.0).abs() < 1e-6);
            assert!((eval_accel_curve(curve, 1.0) - 1.0).abs() < 1e-6);
            let a = eval_accel_curve(curve, 0.25);
            let b = eval_accel_curve(curve, 0.50);
            let c = eval_accel_curve(curve, 0.75);
            assert!(a < b && b < c, "curve {curve} not monotonic: {a}, {b}, {c}");
        }
        // ease_in and exponential start gentler than linear
        assert!(eval_accel_curve("ease_in", 0.25) < eval_accel_curve("linear", 0.25));
        assert!(eval_accel_curve("exponential", 0.25) < eval_accel_curve("linear", 0.25));
    }

    #[test]
    fn arc_steering_curves_smoothly_on_turn() {
        let cfg = MouseEmuConfig {
            curve_mode: "arc".into(),
            curve_strength: 0.7,
            smoothness: 0.3,
            ..Default::default()
        };
        let mut phys = PhysicsState::default();
        let mut held = HeldKeys {
            right: true,
            ..Default::default()
        };
        for _ in 0..30 {
            phys.step(&held, &cfg, TICK_DT);
        }
        assert!(phys.vx > 100.0 && phys.vy.abs() < 1.0);

        // Switch Right -> Up: arc steering should keep positive vx while turning toward -vy
        held.right = false;
        held.up = true;
        phys.step(&held, &cfg, TICK_DT);
        assert!(phys.vx > 50.0, "expected curved momentum vx > 50, got {}", phys.vx);
        assert!(phys.vy < -5.0, "expected turning vy < -5, got {}", phys.vy);
    }

    #[test]
    fn release_brakes_crisply_without_long_coast() {
        let cfg = MouseEmuConfig::default();
        let mut phys = PhysicsState::default();
        let mut held = HeldKeys {
            right: true,
            ..Default::default()
        };
        for _ in 0..60 {
            phys.step(&held, &cfg, TICK_DT);
        }
        assert!(phys.vx > 800.0);

        // Release key: must stop within 6 ticks (~50ms) and drift <= 15px
        held.right = false;
        let mut drift_px = 0;
        for _ in 0..6 {
            let (dx, _, _) = phys.step(&held, &cfg, TICK_DT);
            drift_px += dx;
        }
        assert!(phys.vx == 0.0, "expected full stop within 50ms, vx={}", phys.vx);
        assert!(drift_px <= 15, "expected crisp stop <= 15px drift, got {drift_px}px");
    }

    #[test]
    fn hypr_binds_use_is_key_down_poller_and_state_bitmask() {
        let cfg = MouseEmuConfig::default();
        let (cmds, reg) = build_hypr_binds(&cfg, "/run/user/1000/paithosh-mouse-emu-4242.ev", 4242);
        let joined = cmds.join("\n");
        assert!(joined.contains("_G._pmu_owner = 4242"));
        assert!(joined.contains("hl.is_key_down(\"Alt_L\")"));
        assert!(joined.contains("hl.is_key_down(\"h\")"));
        assert!(joined.contains("hl.timer(_pmu_tick, { timeout = 8, type = \"oneshot\" })"));
        assert!(joined.contains("hl.bind(\"ALT + h\", _pmu_wake, { locked = true })"));
        assert!(joined.contains("hl.bind(\"ALT + SHIFT + h\", _pmu_wake, { locked = true })"));
        assert!(joined.contains("hl.bind(\"ALT + CTRL + h\", _pmu_wake, { locked = true })"));
        assert!(!reg.is_empty());

        let unbind = build_hypr_unbind_script(&reg, 4242).join("\n");
        assert!(unbind.starts_with("if _G._pmu_owner == 4242 then\n"));
        assert!(unbind.contains("hl.unbind(\"ALT + h\")"));
        assert!(unbind.ends_with("\nend"));

        let mut st = SharedState {
            cfg,
            cfg_dirty: false,
            held: HeldKeys::default(),
            pending_btns: Vec::new(),
            stdin_eof: false,
        };
        apply_event_line(&mut st, "state 67"); // left(1) + down(2) + btn_left(64)
        assert!(st.held.left && st.held.down && !st.held.up && st.held.btn_left);
        assert_eq!(st.pending_btns, vec![(BTN_LEFT, true)]);
        st.pending_btns.clear();

        apply_event_line(&mut st, "state 0"); // release all
        assert!(!st.held.left && !st.held.down && !st.held.btn_left);
        assert_eq!(st.pending_btns, vec![(BTN_LEFT, false)]);
    }

    #[test]
    fn send_writes_to_active_daemon_event_file() {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir = env::temp_dir().join(format!("paithosh_mouse_emu_ev_{}_{nanos}", std::process::id()));
        fs::create_dir_all(&dir).unwrap();

        // Fallback when no daemon is registered
        assert_eq!(resolve_send_event_path_in(&dir), event_file_path_in(&dir));

        let guard = ActiveEventGuard::register(&dir, 4242);
        let expected = daemon_event_file_path_in(&dir, 4242);
        assert_eq!(guard.ev_path, expected);
        assert_eq!(resolve_send_event_path_in(&dir), expected);

        let args = vec!["down".to_string(), "left".to_string()];
        assert_eq!(run_send_in(&dir, &args), 0);
        assert_eq!(fs::read_to_string(&expected).unwrap(), "down left\n");

        // Guard drop removes both pointer and event file
        drop(guard);
        assert!(!expected.exists());
        assert!(!active_pid_file_path_in(&dir).exists());

        let _ = fs::remove_dir_all(&dir);
    }
}
