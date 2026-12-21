use std::collections::HashSet;
use std::env;
use std::fs::{self, File, OpenOptions};
use std::io::{self, Read, Write};
use std::os::unix::fs::OpenOptionsExt;
use std::os::unix::net::UnixStream;
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::sync::atomic::Ordering;
use std::thread;
use std::time::{Duration, Instant};

use serde_json::{Value, json};
use sha1::{Digest, Sha1};

use crate::util::{atomic_write_text, home_dir, install_term_flag, py_round, runtime_dir, which};

const SCHEMA_REV: &str = "v1";
const STYLES: [&str; 3] = ["sharp", "soft", "wedge"];
const OTD_DEFAULT_SOCKET: &str = "/tmp/CoreFxPipe_OpenTabletDriver.Daemon";
const PEN_ACTIVE_WINDOW_SECS: f64 = 0.090;
const OTD_RECONNECT_SECS: f64 = 2.0;
const TOUCH_RESCAN_SECS: f64 = 2.0;
const TOUCH_DEFAULT_PRESSURE: f64 = 0.65;
const TOUCH_TAP_PULSE_SECS: f64 = 0.12;

const EV_KEY: u16 = 0x01;
const EV_ABS: u16 = 0x03;
const BTN_LEFT: u16 = 0x110; // 272
const BTN_TOUCH: u16 = 0x14a; // 330
const BTN_TOOL_PEN: usize = 320;
const INPUT_PROP_DIRECT: usize = 1;
const ABS_X: u16 = 0x00;
const ABS_Y: u16 = 0x01;
const ABS_PRESSURE: u16 = 0x18; // 24
const ABS_MT_SLOT: u16 = 0x2f; // 47
const ABS_MT_POSITION_X: u16 = 0x35; // 53
const ABS_MT_POSITION_Y: u16 = 0x36; // 54
const ABS_MT_TRACKING_ID: u16 = 0x39; // 57
const ABS_MT_PRESSURE: u16 = 0x3a; // 58

const BLANK_CURSOR_THEME: &str = "paithosh-blank";
const BLANK_OVERRIDES: [&str; 22] = [
    "left_ptr",
    "arrow",
    "pointer",
    "hand2",
    "text",
    "xterm",
    "ibeam",
    "crosshair",
    "move",
    "grab",
    "grabbing",
    "not-allowed",
    "wait",
    "progress",
    "ew-resize",
    "ns-resize",
    "nesw-resize",
    "nwse-resize",
    "col-resize",
    "row-resize",
    "help",
    "copy",
];

fn write_blank_xcursor_dir(theme_dir: &PathBuf) {
    let cursors_dir = theme_dir.join("cursors");
    if fs::create_dir_all(&cursors_dir).is_err() {
        return;
    }
    // Minimal valid 1x1 transparent Xcursor file (header 16B + toc 12B + image chunk 36B + 4B pixel)
    let mut xcur = Vec::with_capacity(68);
    xcur.extend_from_slice(b"Xcur");
    xcur.extend_from_slice(&16u32.to_le_bytes()); // header size
    xcur.extend_from_slice(&0x0001_0000u32.to_le_bytes()); // version 1.0
    xcur.extend_from_slice(&1u32.to_le_bytes()); // ntoc = 1
    // TOC entry: type=IMAGE (0xfffd0002), subtype=16 (nominal size), position=28
    xcur.extend_from_slice(&0xfffd_0002u32.to_le_bytes());
    xcur.extend_from_slice(&16u32.to_le_bytes());
    xcur.extend_from_slice(&28u32.to_le_bytes());
    // Image chunk header (36 bytes)
    xcur.extend_from_slice(&36u32.to_le_bytes()); // chunk header size
    xcur.extend_from_slice(&0xfffd_0002u32.to_le_bytes()); // type = IMAGE
    xcur.extend_from_slice(&16u32.to_le_bytes()); // subtype = nominal size
    xcur.extend_from_slice(&1u32.to_le_bytes()); // version = 1
    xcur.extend_from_slice(&1u32.to_le_bytes()); // width = 1
    xcur.extend_from_slice(&1u32.to_le_bytes()); // height = 1
    xcur.extend_from_slice(&0u32.to_le_bytes()); // xhot = 0
    xcur.extend_from_slice(&0u32.to_le_bytes()); // yhot = 0
    xcur.extend_from_slice(&0u32.to_le_bytes()); // delay = 0
    xcur.extend_from_slice(&0u32.to_le_bytes()); // 1 transparent ARGB pixel

    let def_path = cursors_dir.join("default");
    if fs::write(&def_path, &xcur).is_ok() {
        for ov in BLANK_OVERRIDES {
            let link = cursors_dir.join(ov);
            let _ = fs::remove_file(&link);
            let _ = std::os::unix::fs::symlink("default", &link);
        }
    }
}

fn ensure_blank_cursor_theme() -> bool {
    let icons_dir = home_dir().join(".local").join("share").join("icons");
    let theme_dir = icons_dir.join(BLANK_CURSOR_THEME);
    let marker = theme_dir.join(".built-ok");
    if marker.is_file() {
        return true;
    }
    if which("hyprcursor-util").is_none() {
        return false;
    }

    // Build on the same filesystem as icons_dir to avoid EXDEV on fs::rename
    let tmp_root = icons_dir.join(format!(".paithosh-blank-build-{}", std::process::id()));
    let raw_dir = tmp_root.join("raw");
    let def_dir = raw_dir.join("hyprcursors").join("default");
    let out_parent = tmp_root.join("out");
    if fs::create_dir_all(&def_dir).is_err() || fs::create_dir_all(&out_parent).is_err() {
        return false;
    }

    let manifest = format!(
        "name = {BLANK_CURSOR_THEME}\ndescription = Paithosh Blank Tablet Cursor\nversion = 1.0\ncursors_directory = hyprcursors\n"
    );
    let mut meta = String::from(
        "resize_algorithm = none\nhotspot_x = 0.5\nhotspot_y = 0.5\ndefine_size = 0, blank.svg\n",
    );
    for ov in BLANK_OVERRIDES {
        meta.push_str(&format!("define_override = {ov}\n"));
    }
    let blank_svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"16\" height=\"16\" viewBox=\"0 0 16 16\"/>\n";

    let ok_write = fs::write(raw_dir.join("manifest.hl"), manifest).is_ok()
        && fs::write(def_dir.join("meta.hl"), meta).is_ok()
        && fs::write(def_dir.join("blank.svg"), blank_svg).is_ok();
    if !ok_write {
        let _ = fs::remove_dir_all(&tmp_root);
        return false;
    }

    let status = Command::new("hyprcursor-util")
        .args(["--create", &raw_dir.to_string_lossy(), "-o", &out_parent.to_string_lossy()])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();

    let built_dir = out_parent.join(format!("theme_{BLANK_CURSOR_THEME}"));
    let installed = if status.map(|s| s.success()).unwrap_or(false) && built_dir.is_dir() {
        let _ = fs::remove_dir_all(&theme_dir);
        if fs::rename(&built_dir, &theme_dir).is_ok() {
            write_blank_xcursor_dir(&theme_dir);
            let _ = fs::write(
                theme_dir.join("index.theme"),
                format!("[Icon Theme]\nName={BLANK_CURSOR_THEME}\nComment=Paithosh Blank Tablet Cursor\n"),
            );
            let _ = fs::write(&marker, "1\n");
            true
        } else {
            false
        }
    } else {
        false
    };

    let _ = fs::remove_dir_all(&tmp_root);
    installed
}

struct CursorVisibilityGuard {
    sock_path: PathBuf,
    invisible: bool,
    restore_theme: String,
    restore_size: i64,
    blank_ready: bool,
}

impl CursorVisibilityGuard {
    fn new(sock_path: PathBuf, restore_theme: String, restore_size: i64) -> Self {
        Self {
            sock_path,
            invisible: false,
            restore_theme,
            restore_size,
            blank_ready: false,
        }
    }

    fn update_restore(&mut self, theme: &str, size: i64) {
        if !theme.is_empty() {
            self.restore_theme = theme.to_string();
        }
        self.restore_size = size;
    }

    fn set_invisible(&mut self, next: bool) {
        if self.invisible == next {
            return;
        }
        if next {
            if !self.blank_ready {
                self.blank_ready = ensure_blank_cursor_theme();
            }
            if self.blank_ready {
                let _ = hypr_query(
                    &self.sock_path,
                    format!("setcursor {BLANK_CURSOR_THEME} 16").as_bytes(),
                );
                self.invisible = true;
            }
        } else {
            let theme = if self.restore_theme.is_empty() {
                "default"
            } else {
                self.restore_theme.as_str()
            };
            let _ = hypr_query(
                &self.sock_path,
                format!("setcursor {theme} {}", self.restore_size).as_bytes(),
            );
            self.invisible = false;
        }
    }
}

impl Drop for CursorVisibilityGuard {
    fn drop(&mut self) {
        if self.invisible {
            let theme = if self.restore_theme.is_empty() {
                "default"
            } else {
                self.restore_theme.as_str()
            };
            let _ = hypr_query(
                &self.sock_path,
                format!("setcursor {theme} {}", self.restore_size).as_bytes(),
            );
            self.invisible = false;
        }
    }
}

fn find_otd_socket() -> Option<PathBuf> {
    if let Ok(env_sock) = env::var("OTD_SOCKET_PATH") {
        let trimmed = env_sock.trim();
        if !trimmed.is_empty() {
            let p = PathBuf::from(trimmed);
            if p.exists() {
                return Some(p);
            }
        }
    }
    let def = PathBuf::from(OTD_DEFAULT_SOCKET);
    if def.exists() {
        return Some(def);
    }
    let rt_cand = runtime_dir().join("CoreFxPipe_OpenTabletDriver.Daemon");
    if rt_cand.exists() {
        return Some(rt_cand);
    }
    None
}

fn send_jsonrpc(stream: &mut UnixStream, id: u64, method: &str, params: Value) -> bool {
    let body = json!({
        "jsonrpc": "2.0",
        "id": id,
        "method": method,
        "params": params,
    })
    .to_string();
    let frame = format!("Content-Length: {}\r\n\r\n{}", body.len(), body);
    stream.write_all(frame.as_bytes()).is_ok() && stream.flush().is_ok()
}

/// Parse an OpenTabletDriver `DeviceReport` JSON-RPC message.
/// Returns `Some(pressure_norm)` when the report carries a valid pen position.
fn parse_otd_device_report(msg: &Value, max_pressure: f64) -> Option<f64> {
    if msg.get("method").and_then(Value::as_str) != Some("DeviceReport") {
        return None;
    }
    let item = match msg.get("params") {
        Some(Value::Array(arr)) => arr.first()?,
        Some(Value::Object(_)) => msg.get("params")?,
        _ => return None,
    };
    let rep = item
        .get("Data")
        .filter(|v| v.is_object())
        .or_else(|| item.get("Report").filter(|v| v.is_object()))
        .or_else(|| item.get("ReportData").filter(|v| v.is_object()))
        .unwrap_or(item);

    if let Some(pos) = rep.get("Position").and_then(Value::as_object)
        && pos.contains_key("X")
        && pos.contains_key("Y")
    {
        let raw_p = rep
            .get("Pressure")
            .and_then(Value::as_f64)
            .unwrap_or(0.0)
            .max(0.0);
        let denom = max_pressure.max(1.0);
        return Some((raw_p / denom).clamp(0.0, 1.0));
    }

    let txt = item
        .get("DecodedTabletData")
        .or_else(|| item.get("Formatted"))
        .and_then(Value::as_str)
        .unwrap_or("");
    if txt.contains("Position:") {
        let mut pressure = 0.0f64;
        if let Some(idx) = txt.find("Pressure:") {
            let tail = txt[idx + 9..].trim_start();
            let num_str: String = tail
                .chars()
                .take_while(|c| c.is_ascii_digit() || *c == '.')
                .collect();
            if let Ok(p) = num_str.parse::<f64>() {
                pressure = (p / max_pressure.max(1.0)).clamp(0.0, 1.0);
            }
        }
        return Some(pressure);
    }
    None
}

/// Detect OpenTabletDriver `Message` notifications that indicate `SetTabletDebug(true)`
/// may have been cleared globally (e.g. another IPC client disconnected or tablet re-initialized).
fn is_otd_debug_reset_message(msg: &Value) -> bool {
    if msg.get("method").and_then(Value::as_str) != Some("Message") {
        return false;
    }
    let item = match msg.get("params") {
        Some(Value::Array(arr)) => match arr.first() {
            Some(v) => v,
            None => return false,
        },
        Some(v @ Value::Object(_)) => v,
        _ => return false,
    };
    let group = item.get("Group").and_then(Value::as_str).unwrap_or("");
    let text = item.get("Message").and_then(Value::as_str).unwrap_or("");
    let text_lower = text.to_ascii_lowercase();
    (group.eq_ignore_ascii_case("Tablet") && text_lower.contains("disabled"))
        || (group.eq_ignore_ascii_case("IPC") && text_lower.contains("disconnected"))
        || (group.eq_ignore_ascii_case("Settings") && text_lower.contains("driver is enabled"))
}

struct OtdPenMonitor {
    stream: Option<UnixStream>,
    buf: Vec<u8>,
    last_connect_try: Option<Instant>,
    last_debug_reenable: Option<Instant>,
    rpc_id: u64,
    max_pressure: f64,
}

impl OtdPenMonitor {
    fn new() -> Self {
        Self {
            stream: None,
            buf: Vec::with_capacity(4096),
            last_connect_try: None,
            last_debug_reenable: None,
            rpc_id: 1,
            max_pressure: 8191.0,
        }
    }

    fn next_rpc_id(&mut self) -> u64 {
        let id = self.rpc_id;
        self.rpc_id = self.rpc_id.wrapping_add(1).max(1);
        id
    }

    fn re_enable_debug(&mut self, now: Instant) {
        if let Some(prev) = self.last_debug_reenable
            && now.duration_since(prev).as_secs_f64() < 0.25
        {
            return;
        }
        let id = self.next_rpc_id();
        let Some(ref mut stream) = self.stream else {
            return;
        };
        let _ = stream.set_nonblocking(false);
        let _ = stream.set_write_timeout(Some(Duration::from_millis(120)));
        let ok = send_jsonrpc(stream, id, "SetTabletDebug", json!([true]));
        let nb_ok = stream.set_nonblocking(true).is_ok();
        if ok && nb_ok {
            self.last_debug_reenable = Some(now);
        } else {
            self.stream = None;
            self.buf.clear();
        }
    }

    fn try_connect(&mut self, now: Instant) {
        if self.stream.is_some() {
            return;
        }
        if let Some(prev) = self.last_connect_try
            && now.duration_since(prev).as_secs_f64() < OTD_RECONNECT_SECS
        {
            return;
        }
        self.last_connect_try = Some(now);
        let Some(sock_path) = find_otd_socket() else {
            return;
        };
        let Ok(mut stream) = UnixStream::connect(&sock_path) else {
            return;
        };
        let _ = stream.set_write_timeout(Some(Duration::from_millis(250)));
        let id = self.next_rpc_id();
        if !send_jsonrpc(&mut stream, id, "SetTabletDebug", json!([true])) {
            return;
        }
        if stream.set_nonblocking(true).is_err() {
            return;
        }
        self.buf.clear();
        self.last_debug_reenable = Some(now);
        self.stream = Some(stream);
    }

    fn disconnect(&mut self) {
        if let Some(mut s) = self.stream.take() {
            let _ = s.set_nonblocking(false);
            let _ = s.set_write_timeout(Some(Duration::from_millis(120)));
            let id = self.next_rpc_id();
            let _ = send_jsonrpc(&mut s, id, "SetTabletDebug", json!([false]));
        }
        self.buf.clear();
    }

    /// Non-blocking poll for pen reports. Returns `(received_pen_report, latest_pressure, connected)`.
    fn poll(&mut self, now: Instant) -> (bool, f64, bool) {
        self.try_connect(now);
        let Some(ref mut stream) = self.stream else {
            return (false, 0.0, false);
        };

        let mut tmp = [0u8; 4096];
        let mut disconnected = false;
        loop {
            match stream.read(&mut tmp) {
                Ok(0) => {
                    disconnected = true;
                    break;
                }
                Ok(n) => {
                    self.buf.extend_from_slice(&tmp[..n]);
                    if self.buf.len() > 262_144 {
                        self.buf.clear();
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
            self.stream = None;
            self.buf.clear();
            return (false, 0.0, false);
        }

        let mut got_pen = false;
        let mut latest_pressure = 0.0f64;
        let mut need_reenable = false;

        while let Some(hdr_end) = self.buf.windows(4).position(|w| w == b"\r\n\r\n") {
            let hdr_str = String::from_utf8_lossy(&self.buf[..hdr_end]);
            let content_len = hdr_str
                .lines()
                .find_map(|line| {
                    let (k, v) = line.split_once(':')?;
                    if k.trim().eq_ignore_ascii_case("content-length") {
                        v.trim().parse::<usize>().ok()
                    } else {
                        None
                    }
                })
                .unwrap_or(0);
            let body_start = hdr_end + 4;
            if content_len == 0 {
                self.buf.drain(..body_start);
                continue;
            }
            if self.buf.len() < body_start + content_len {
                break;
            }
            let body = &self.buf[body_start..body_start + content_len];
            if let Ok(val) = serde_json::from_slice::<Value>(body) {
                if let Some(p) = parse_otd_device_report(&val, self.max_pressure) {
                    got_pen = true;
                    latest_pressure = p;
                    need_reenable = false;
                } else if is_otd_debug_reset_message(&val) {
                    need_reenable = true;
                }
            }
            self.buf.drain(..body_start + content_len);
        }

        if need_reenable {
            self.re_enable_debug(now);
        }

        (got_pen, latest_pressure, self.stream.is_some())
    }
}

impl Drop for OtdPenMonitor {
    fn drop(&mut self) {
        self.disconnect();
    }
}

fn bitmap_has_bit(hex_words: &str, bit: usize) -> bool {
    let word_bits = std::mem::size_of::<usize>() * 8;
    let word_from_right = bit / word_bits;
    let bit_in_word = bit % word_bits;
    let mut words = hex_words.split_whitespace().rev();
    match words.nth(word_from_right) {
        Some(w) => usize::from_str_radix(w, 16)
            .map(|v| (v & (1usize << bit_in_word)) != 0)
            .unwrap_or(false),
        None => false,
    }
}

fn parse_touchscreen_devices(proc_devices: &str) -> Vec<PathBuf> {
    let mut out = Vec::new();
    for block in proc_devices.split("\n\n") {
        let mut prop = "";
        let mut ev = "";
        let mut key = "";
        let mut abs = "";
        let mut handlers = "";
        for line in block.lines() {
            let line = line.trim();
            if let Some(v) = line.strip_prefix("B: PROP=") {
                prop = v;
            } else if let Some(v) = line.strip_prefix("B: EV=") {
                ev = v;
            } else if let Some(v) = line.strip_prefix("B: KEY=") {
                key = v;
            } else if let Some(v) = line.strip_prefix("B: ABS=") {
                abs = v;
            } else if let Some(v) = line.strip_prefix("H: Handlers=") {
                handlers = v;
            }
        }
        let is_direct = bitmap_has_bit(prop, INPUT_PROP_DIRECT);
        let has_ev = bitmap_has_bit(ev, EV_KEY as usize) && bitmap_has_bit(ev, EV_ABS as usize);
        let has_touch =
            bitmap_has_bit(key, BTN_TOUCH as usize) || bitmap_has_bit(abs, ABS_MT_TRACKING_ID as usize);
        let has_btn_left = bitmap_has_bit(key, BTN_LEFT as usize);
        let has_mt_pos =
            bitmap_has_bit(abs, ABS_MT_POSITION_X as usize) && bitmap_has_bit(abs, ABS_MT_POSITION_Y as usize);
        let is_pen = bitmap_has_bit(key, BTN_TOOL_PEN);
        let has_abs_xy = bitmap_has_bit(abs, ABS_X as usize) && bitmap_has_bit(abs, ABS_Y as usize);
        let is_touchscreen = has_touch && (has_mt_pos || (!is_pen && has_abs_xy));
        let is_direct_abs_pointer = !is_pen && has_btn_left && has_abs_xy;
        if is_direct && has_ev && (is_touchscreen || is_direct_abs_pointer) {
            for tok in handlers.split_whitespace() {
                if tok.starts_with("event") && tok[5..].chars().all(|c| c.is_ascii_digit()) {
                    out.push(PathBuf::from(format!("/dev/input/{tok}")));
                    break;
                }
            }
        }
    }
    out
}

#[repr(C)]
#[derive(Default)]
struct InputAbsInfo {
    value: i32,
    minimum: i32,
    maximum: i32,
    fuzz: i32,
    flat: i32,
    resolution: i32,
}

fn query_abs_max(fd: std::os::unix::io::RawFd, code: u16) -> Option<i32> {
    // _IOR('E', 0x40 + code, struct input_absinfo)
    let size = std::mem::size_of::<InputAbsInfo>() as u64;
    let req = (2u64 << 30) | (size << 16) | ((b'E' as u64) << 8) | (0x40u64 + code as u64);
    let mut info = InputAbsInfo::default();
    let rc = unsafe { libc::ioctl(fd, req as libc::Ioctl, &mut info as *mut InputAbsInfo) };
    if rc == 0 && info.maximum > info.minimum {
        Some(info.maximum)
    } else {
        None
    }
}

struct TouchDevice {
    path: PathBuf,
    file: File,
    pressure_max: f64,
    mt_pressure_max: f64,
    current_slot: i32,
    active_slots: HashSet<i32>,
    btn_touch: bool,
    pressure: f64,
    tap_pulse_until: Option<Instant>,
}

impl TouchDevice {
    fn open(path: PathBuf) -> Option<Self> {
        let file = OpenOptions::new()
            .read(true)
            .custom_flags(libc::O_NONBLOCK)
            .open(&path)
            .ok()?;
        let fd = std::os::unix::io::AsRawFd::as_raw_fd(&file);
        let pressure_max = query_abs_max(fd, ABS_PRESSURE).unwrap_or(0) as f64;
        let mt_pressure_max = query_abs_max(fd, ABS_MT_PRESSURE).unwrap_or(0) as f64;
        Some(Self {
            path,
            file,
            pressure_max,
            mt_pressure_max,
            current_slot: 0,
            active_slots: HashSet::new(),
            btn_touch: false,
            pressure: 0.0,
            tap_pulse_until: None,
        })
    }

    fn is_touching(&self, now: Instant) -> bool {
        self.btn_touch
            || !self.active_slots.is_empty()
            || self.tap_pulse_until.map(|t| now < t).unwrap_or(false)
    }

    fn effective_pressure(&self, now: Instant) -> f64 {
        if self.pressure > 0.0 {
            self.pressure
        } else if self.is_touching(now) {
            TOUCH_DEFAULT_PRESSURE
        } else {
            0.0
        }
    }

    /// Reads all queued evdev events. Returns `(alive, got_activity)`.
    fn poll(&mut self, now: Instant) -> (bool, bool) {
        let ev_size = std::mem::size_of::<libc::input_event>();
        let mut buf = [0u8; 4096];
        let mut got_activity = false;
        let mut alive = true;
        loop {
            match self.file.read(&mut buf) {
                Ok(0) => {
                    alive = false;
                    break;
                }
                Ok(n) => {
                    let count = n / ev_size;
                    for i in 0..count {
                        let ev: libc::input_event = unsafe {
                            std::ptr::read_unaligned(buf.as_ptr().add(i * ev_size) as *const libc::input_event)
                        };
                        match ev.type_ {
                            EV_KEY if ev.code == BTN_TOUCH || ev.code == BTN_LEFT => {
                                got_activity = true;
                                if ev.value != 0 {
                                    self.btn_touch = true;
                                    self.tap_pulse_until = Some(now + Duration::from_secs_f64(TOUCH_TAP_PULSE_SECS));
                                    if self.pressure <= 0.0 {
                                        self.pressure = TOUCH_DEFAULT_PRESSURE;
                                    }
                                } else {
                                    self.btn_touch = false;
                                    self.active_slots.clear();
                                    self.pressure = 0.0;
                                }
                            }
                            EV_ABS => match ev.code {
                                ABS_MT_SLOT => {
                                    self.current_slot = ev.value;
                                }
                                ABS_MT_TRACKING_ID => {
                                    got_activity = true;
                                    if ev.value >= 0 {
                                        self.active_slots.insert(self.current_slot);
                                        self.tap_pulse_until = Some(now + Duration::from_secs_f64(TOUCH_TAP_PULSE_SECS));
                                        if self.pressure <= 0.0 {
                                            self.pressure = TOUCH_DEFAULT_PRESSURE;
                                        }
                                    } else {
                                        self.active_slots.remove(&self.current_slot);
                                        if !self.btn_touch && self.active_slots.is_empty() {
                                            self.pressure = 0.0;
                                        }
                                    }
                                }
                                ABS_MT_PRESSURE if self.mt_pressure_max > 0.0 => {
                                    self.pressure = (ev.value as f64 / self.mt_pressure_max).clamp(0.0, 1.0);
                                    if self.is_touching(now) {
                                        got_activity = true;
                                    }
                                }
                                ABS_PRESSURE if self.pressure_max > 0.0 => {
                                    self.pressure = (ev.value as f64 / self.pressure_max).clamp(0.0, 1.0);
                                    if self.is_touching(now) {
                                        got_activity = true;
                                    }
                                }
                                ABS_MT_POSITION_X | ABS_MT_POSITION_Y | ABS_X | ABS_Y => {
                                    if self.is_touching(now) {
                                        got_activity = true;
                                    }
                                }
                                _ => {}
                            },
                            _ => {}
                        }
                    }
                }
                Err(e) if e.kind() == io::ErrorKind::WouldBlock => break,
                Err(_) => {
                    alive = false;
                    break;
                }
            }
        }
        (alive, got_activity)
    }
}

struct TouchMonitor {
    devices: Vec<TouchDevice>,
    last_scan: Option<Instant>,
}

impl TouchMonitor {
    fn new() -> Self {
        Self {
            devices: Vec::new(),
            last_scan: None,
        }
    }

    fn has_devices(&self) -> bool {
        !self.devices.is_empty()
    }

    fn rescan(&mut self, now: Instant) {
        let should_scan = match self.last_scan {
            None => true,
            Some(prev) => now.duration_since(prev).as_secs_f64() >= TOUCH_RESCAN_SECS,
        };
        if !should_scan {
            return;
        }
        self.last_scan = Some(now);
        let Ok(raw) = fs::read_to_string("/proc/bus/input/devices") else {
            return;
        };
        let wanted = parse_touchscreen_devices(&raw);
        self.devices.retain(|d| wanted.contains(&d.path));
        for path in wanted {
            if !self.devices.iter().any(|d| d.path == path)
                && let Some(dev) = TouchDevice::open(path)
            {
                self.devices.push(dev);
            }
        }
    }

    /// Returns `(touching, pressure, got_activity)`.
    fn poll(&mut self, now: Instant) -> (bool, f64, bool) {
        self.rescan(now);
        let mut touching = false;
        let mut pressure = 0.0f64;
        let mut got_activity = false;
        self.devices.retain_mut(|dev| {
            let (alive, act) = dev.poll(now);
            if act {
                got_activity = true;
            }
            if alive && dev.is_touching(now) {
                touching = true;
                let ep = dev.effective_pressure(now);
                if ep > pressure {
                    pressure = ep;
                }
            }
            alive
        });
        (touching, pressure, got_activity)
    }
}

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

/// Suppress the custom tablet pen cursor when the focused window is a true fullscreen
/// app or a game (e.g. osu!, Steam/Wine/SDL games) that manages its own cursor.
fn should_suppress_pen_cursor(win: &Value) -> bool {
    let fs = json_i64(win, "fullscreen", 0);
    let fs_client = json_i64(win, "fullscreenClient", 0);
    let content_type = win
        .get("contentType")
        .and_then(Value::as_str)
        .unwrap_or("");
    let tearing = win
        .get("tearingHint")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    fs == 2 || fs_client == 2 || content_type.eq_ignore_ascii_case("game") || tearing
}

fn query_suppress_pen_cursor(sock1: &PathBuf) -> bool {
    hypr_query(sock1, b"j/activewindow")
        .and_then(|s| serde_json::from_str::<Value>(&s).ok())
        .map(|v| should_suppress_pen_cursor(&v))
        .unwrap_or(false)
}

pub fn run(args: &[String]) -> i32 {
    unsafe {
        libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGTERM);
    }
    let mut style = "sharp".to_string();
    let mut auto_contrast = 0i32;
    let mut motion_blur = 0i32;
    let mut tablet_cursor = 0i32;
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
            "--tablet-cursor" if i + 1 < args.len() => {
                tablet_cursor = args[i + 1].parse().unwrap_or(0);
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
    let tablet_cursor = tablet_cursor != 0;
    if !auto_contrast && !motion_blur && !tablet_cursor {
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

    let mut ev_sock: Option<UnixStream> = if (auto_contrast || tablet_cursor) && sock2.exists() {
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
    let initial_restore_theme = if tone == "dark" && !dark_theme.is_empty() {
        dark_theme.clone()
    } else if !light_theme.is_empty() {
        light_theme.clone()
    } else {
        dark_theme.clone()
    };
    let mut otd_mon = OtdPenMonitor::new();
    let mut touch_mon = TouchMonitor::new();
    let mut vis_guard = CursorVisibilityGuard::new(sock1.clone(), initial_restore_theme, size);
    let mut pen_active = false;
    let mut touch_active = false;
    let mut need_touch_pos_snap = false;
    let mut suppress_pen = if tablet_cursor {
        query_suppress_pen_cursor(&sock1)
    } else {
        false
    };
    let mut last_pen_ts: Option<Instant> = None;
    let mut last_touch_ts: Option<Instant> = None;
    let mut last_pen_pressure = 0.0f64;
    let mut last_emitted_pressure = -1.0f64;
    let game_active_flag = runtime_dir().join("paithosh-game-active");

    while !term.load(Ordering::SeqCst) {
        let now = Instant::now();
        let game_active = game_active_flag.exists();
        if tablet_cursor {
            let (got_pen, pen_p, otd_connected) = otd_mon.poll(now);
            let (touching, touch_p, got_touch) = touch_mon.poll(now);
            if suppress_pen {
                if pen_active || touch_active {
                    pen_active = false;
                    touch_active = false;
                    need_touch_pos_snap = false;
                    last_pen_pressure = 0.0;
                    last_emitted_pressure = -1.0;
                    vis_guard.set_invisible(false);
                    println!("SOURCE mouse");
                    let _ = io::stdout().flush();
                }
            } else if got_pen {
                last_pen_ts = Some(now);
                last_pen_pressure = pen_p;
                touch_active = false;
                need_touch_pos_snap = false;
                if !pen_active {
                    pen_active = true;
                    vis_guard.set_invisible(true);
                    println!("SOURCE pen {pen_p:.2}");
                    let _ = io::stdout().flush();
                    last_emitted_pressure = pen_p;
                } else if (pen_p - last_emitted_pressure).abs() >= 0.02 {
                    println!("SOURCE pen {pen_p:.2}");
                    let _ = io::stdout().flush();
                    last_emitted_pressure = pen_p;
                }
            } else if !pen_active && touching {
                if got_touch {
                    last_touch_ts = Some(now);
                }
                last_pen_pressure = touch_p;
                if !touch_active {
                    touch_active = true;
                    need_touch_pos_snap = true;
                    vis_guard.set_invisible(true);
                    println!("SOURCE pen {touch_p:.2}");
                    let _ = io::stdout().flush();
                    last_emitted_pressure = touch_p;
                } else if (touch_p - last_emitted_pressure).abs() >= 0.02 {
                    println!("SOURCE pen {touch_p:.2}");
                    let _ = io::stdout().flush();
                    last_emitted_pressure = touch_p;
                }
            } else if touch_active && !touching {
                touch_active = false;
                need_touch_pos_snap = false;
                last_pen_pressure = 0.0;
                last_emitted_pressure = -1.0;
                vis_guard.set_invisible(false);
                println!("SOURCE mouse");
                let _ = io::stdout().flush();
            } else if !otd_connected && pen_active {
                pen_active = false;
                last_pen_pressure = 0.0;
                last_emitted_pressure = -1.0;
                vis_guard.set_invisible(false);
                println!("SOURCE mouse");
                let _ = io::stdout().flush();
            }
        }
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
                        || ev_data.contains("fullscreen>>")
                    {
                        if auto_contrast {
                            pending_contrast = true;
                        }
                        if tablet_cursor {
                            suppress_pen = query_suppress_pen_cursor(&sock1);
                            if suppress_pen && (pen_active || touch_active) {
                                pen_active = false;
                                touch_active = false;
                                need_touch_pos_snap = false;
                                last_pen_pressure = 0.0;
                                last_emitted_pressure = -1.0;
                                vis_guard.set_invisible(false);
                                println!("SOURCE mouse");
                                let _ = io::stdout().flush();
                            }
                        }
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

        let mut custom_cursor_active = pen_active || touch_active;
        let stream_pos = motion_blur || custom_cursor_active;

        if need_touch_pos_snap {
            need_touch_pos_snap = false;
            last_x = Some(cx);
            last_y = Some(cy);
            last_move_ts = now;
            println!("POS {cx:.1} {cy:.1} 0.00 0.00 0.00 0.00 0.00 {refresh_hz:.1}");
            let _ = io::stdout().flush();
        } else if dist >= 0.75 {
            if tablet_cursor && pen_active {
                let pen_recent = last_pen_ts
                    .map(|t| now.duration_since(t).as_secs_f64() <= PEN_ACTIVE_WINDOW_SECS)
                    .unwrap_or(false);
                if !pen_recent {
                    pen_active = false;
                    last_pen_pressure = 0.0;
                    last_emitted_pressure = -1.0;
                    vis_guard.set_invisible(false);
                    println!("SOURCE mouse");
                    let _ = io::stdout().flush();
                }
            } else if tablet_cursor && touch_active {
                let touch_recent = last_touch_ts
                    .map(|t| now.duration_since(t).as_secs_f64() <= PEN_ACTIVE_WINDOW_SECS)
                    .unwrap_or(false);
                if !touch_recent {
                    touch_active = false;
                    last_pen_pressure = 0.0;
                    last_emitted_pressure = -1.0;
                    vis_guard.set_invisible(false);
                    println!("SOURCE mouse");
                    let _ = io::stdout().flush();
                }
            }
            custom_cursor_active = pen_active || touch_active;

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
            if motion_blur || custom_cursor_active {
                println!(
                    "POS {cx:.1} {cy:.1} {vx:.2} {vy:.2} {prev_vx:.2} {prev_vy:.2} {speed:.2} {refresh_hz:.1}"
                );
                let _ = io::stdout().flush();
            }
            if auto_contrast && !custom_cursor_active && !game_active {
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
                if stream_pos {
                    println!("IDLE {cx:.1} {cy:.1} {refresh_hz:.1}");
                    let _ = io::stdout().flush();
                }
            }
        }

        if auto_contrast && !custom_cursor_active && !game_active && !light_theme.is_empty() && !dark_theme.is_empty() {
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
                        vis_guard.update_restore(next_theme, size);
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
        let target_dt = if motion_blur || custom_cursor_active {
            if is_moving || idle_for < 0.35 {
                frame_dt
            } else if idle_for < 2.0 {
                1.0 / 60.0
            } else {
                0.050
            }
        } else if tablet_cursor && !game_active && (idle_for < 1.5 || touch_mon.has_devices()) {
            0.032
        } else if game_active || idle_for >= 1.5 {
            0.120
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

    let _ = last_pen_pressure;
    0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_otd_structured_device_report() {
        let msg = json!({
            "jsonrpc": "2.0",
            "method": "DeviceReport",
            "params": [{
                "Tablet": "Wacom CTL-472",
                "Data": {
                    "Position": { "X": 1200.0, "Y": 800.0 },
                    "Pressure": 4095.5
                }
            }]
        });
        let p = parse_otd_device_report(&msg, 8191.0).expect("should parse pen position");
        assert!((p - 0.5).abs() < 0.01);
    }

    #[test]
    fn ignores_out_of_range_and_non_device_reports() {
        let out_of_range = json!({
            "jsonrpc": "2.0",
            "method": "DeviceReport",
            "params": [{ "Report": { "AuxButtons": [false] } }]
        });
        assert!(parse_otd_device_report(&out_of_range, 8191.0).is_none());

        let other = json!({ "jsonrpc": "2.0", "method": "Ping", "params": [] });
        assert!(parse_otd_device_report(&other, 8191.0).is_none());
    }

    #[test]
    fn suppresses_pen_cursor_for_fullscreen_or_game_windows() {
        assert!(should_suppress_pen_cursor(&json!({ "fullscreen": 2 })));
        assert!(should_suppress_pen_cursor(&json!({ "fullscreenClient": 2 })));
        assert!(should_suppress_pen_cursor(&json!({ "contentType": "game" })));
        assert!(should_suppress_pen_cursor(&json!({ "tearingHint": true })));
        assert!(!should_suppress_pen_cursor(&json!({
            "fullscreen": 0,
            "fullscreenClient": 0,
            "contentType": "none",
            "tearingHint": false
        })));
        // Maximized-with-bar (fullscreen == 1) should keep tablet cursor active
        assert!(!should_suppress_pen_cursor(&json!({ "fullscreen": 1 })));
    }

    #[test]
    fn detects_otd_debug_reset_messages() {
        let disabled = json!({
            "jsonrpc": "2.0",
            "method": "Message",
            "params": [{ "Group": "Tablet", "Message": "Tablet debugging is disabled" }]
        });
        assert!(is_otd_debug_reset_message(&disabled));

        let enabled = json!({
            "jsonrpc": "2.0",
            "method": "Message",
            "params": [{ "Group": "Tablet", "Message": "Tablet debugging is enabled" }]
        });
        assert!(!is_otd_debug_reset_message(&enabled));

        let disconnected = json!({
            "jsonrpc": "2.0",
            "method": "Message",
            "params": [{ "Group": "IPC", "Message": "Disconnected from a client." }]
        });
        assert!(is_otd_debug_reset_message(&disconnected));

        let connected = json!({
            "jsonrpc": "2.0",
            "method": "Message",
            "params": [{ "Group": "IPC", "Message": "Connected to a client." }]
        });
        assert!(!is_otd_debug_reset_message(&connected));

        let driver_enabled = json!({
            "jsonrpc": "2.0",
            "method": "Message",
            "params": [{ "Group": "Settings", "Message": "Driver is enabled." }]
        });
        assert!(is_otd_debug_reset_message(&driver_enabled));

        let report = json!({
            "jsonrpc": "2.0",
            "method": "DeviceReport",
            "params": []
        });
        assert!(!is_otd_debug_reset_message(&report));
    }

    #[test]
    fn parses_libvirtualhid_touchscreen_and_abs_mouse_only() {
        let sample = "\
N: Name=\"libvirtualhid Touchscreen\"
H: Handlers=mouse7 event31 
B: PROP=2
B: EV=b
B: KEY=400 0 0 0 0 0
B: ABS=670800001000003

N: Name=\"libvirtualhid Pen Tablet\"
H: Handlers=mouse8 event256 
B: PROP=3
B: EV=b
B: KEY=1e1f 0 0 0 0 0
B: ABS=f000003

N: Name=\"libvirtualhid Mouse (Absolute)\"
H: Handlers=mouse6 event25 js1 
B: PROP=2
B: EV=f
B: KEY=1f0000 0 0 0 0
B: REL=1940
B: ABS=3

N: Name=\"AlpsPS/2 ALPS DualPoint TouchPad\"
H: Handlers=mouse2 event10 
B: PROP=0
B: EV=b
B: KEY=e420 70000 0 0 0 0
B: ABS=260800001000003
";
        let found = parse_touchscreen_devices(sample);
        assert_eq!(
            found,
            vec![
                PathBuf::from("/dev/input/event31"),
                PathBuf::from("/dev/input/event25"),
            ]
        );
    }
}
