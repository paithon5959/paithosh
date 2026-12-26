use std::env;
use std::fs::{self, File};
use std::io::{self, Read, Write};
use std::os::unix::fs::PermissionsExt;
use std::os::unix::net::UnixStream;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use serde_json::Value;

static TERM_FLAG: AtomicBool = AtomicBool::new(false);

extern "C" fn handle_term_signal(_sig: libc::c_int) {
    TERM_FLAG.store(true, Ordering::SeqCst);
}

pub fn install_term_flag() -> &'static AtomicBool {
    unsafe {
        let mut sa: libc::sigaction = std::mem::zeroed();
        sa.sa_sigaction = handle_term_signal as *const () as usize;
        libc::sigemptyset(&mut sa.sa_mask);
        sa.sa_flags = 0; // No SA_RESTART so blocking syscalls wake cleanly on SIGTERM/SIGINT
        libc::sigaction(libc::SIGTERM, &sa, std::ptr::null_mut());
        libc::sigaction(libc::SIGINT, &sa, std::ptr::null_mut());
    }
    &TERM_FLAG
}

pub fn hypr_query(sock_path: &Path, cmd: &[u8], timeout_ms: u64) -> Option<String> {
    const MAX_HYPR_RESPONSE_BYTES: usize = 16 * 1024 * 1024;
    let mut stream = UnixStream::connect(sock_path).ok()?;
    let timeout = Duration::from_millis(timeout_ms);
    let _ = stream.set_read_timeout(Some(timeout));
    let _ = stream.set_write_timeout(Some(timeout));
    stream.write_all(cmd).ok()?;
    stream.flush().ok()?;
    let mut out = Vec::new();
    let mut buf = [0u8; 8192];
    loop {
        match stream.read(&mut buf) {
            Ok(0) => break,
            Ok(n) => {
                let remaining = MAX_HYPR_RESPONSE_BYTES.saturating_sub(out.len());
                if remaining == 0 {
                    break;
                }
                let take = n.min(remaining);
                out.extend_from_slice(&buf[..take]);
                if take < n {
                    break;
                }
            }
            Err(e) if e.kind() == io::ErrorKind::Interrupted => continue,
            Err(_) => break,
        }
    }
    Some(String::from_utf8_lossy(&out).into_owned())
}

/// Match Python's `round(x)` banker's rounding (round half to even).
#[inline]
pub fn py_round(x: f64) -> f64 {
    x.round_ties_even()
}

/// Match Python's `round(x, ndigits)` using round-half-to-even.
#[inline]
pub fn py_round_decimals(x: f64, digits: i32) -> f64 {
    let factor = 10f64.powi(digits);
    let r = (x * factor).round_ties_even() / factor;
    if r == 0.0 { 0.0 } else { r }
}

pub fn home_dir() -> PathBuf {
    if let Some(h) = env::var_os("HOME")
        && !h.is_empty()
    {
        return PathBuf::from(h);
    }
    PathBuf::from("/tmp")
}

pub fn expand_tilde(path: &str) -> PathBuf {
    if path == "~" {
        return home_dir();
    }
    if let Some(rest) = path.strip_prefix("~/") {
        return home_dir().join(rest);
    }
    PathBuf::from(path)
}

pub fn config_home() -> PathBuf {
    if let Some(c) = env::var_os("XDG_CONFIG_HOME")
        && !c.is_empty()
    {
        return PathBuf::from(c);
    }
    home_dir().join(".config")
}

pub fn data_home() -> PathBuf {
    if let Some(d) = env::var_os("XDG_DATA_HOME")
        && !d.is_empty()
    {
        return PathBuf::from(d);
    }
    home_dir().join(".local").join("share")
}

pub fn runtime_dir() -> PathBuf {
    if let Some(r) = env::var_os("XDG_RUNTIME_DIR")
        && !r.is_empty()
    {
        return PathBuf::from(r);
    }
    let uid = unsafe { libc::geteuid() };
    PathBuf::from(format!("/run/user/{uid}"))
}

pub fn which(bin: &str) -> Option<PathBuf> {
    if bin.contains('/') {
        let p = PathBuf::from(bin);
        if is_executable_file(&p) {
            return Some(p);
        }
        return None;
    }
    let path_var = env::var_os("PATH")?;
    for dir in env::split_paths(&path_var) {
        let cand = dir.join(bin);
        if is_executable_file(&cand) {
            return Some(cand);
        }
    }
    None
}

pub fn is_executable_file(path: &Path) -> bool {
    let Ok(meta) = fs::metadata(path) else {
        return false;
    };
    meta.is_file() && (meta.permissions().mode() & 0o111 != 0)
}

pub fn force_atomic_write_text(path: &Path, content: &str) -> io::Result<()> {
    let abs = if path.is_absolute() {
        path.to_path_buf()
    } else {
        env::current_dir()?.join(path)
    };
    let parent = abs
        .parent()
        .ok_or_else(|| io::Error::new(io::ErrorKind::InvalidInput, "no parent dir"))?;
    fs::create_dir_all(parent)?;
    let pid = unsafe { libc::getpid() };
    let nanos = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_nanos())
        .unwrap_or(0);
    let tmp = parent.join(format!(".paithosh-sync-{pid}-{nanos}.tmp"));
    let res = (|| -> io::Result<()> {
        let mut f = File::create(&tmp)?;
        f.write_all(content.as_bytes())?;
        f.sync_all()?;
        fs::set_permissions(&tmp, fs::Permissions::from_mode(0o644))?;
        fs::rename(&tmp, &abs)?;
        Ok(())
    })();
    if res.is_err() {
        let _ = fs::remove_file(&tmp);
    }
    res
}

pub fn atomic_write_text(path: &Path, content: &str) -> io::Result<bool> {
    if let Ok(existing) = fs::read_to_string(path)
        && existing == content
    {
        return Ok(false);
    }
    force_atomic_write_text(path, content)?;
    Ok(true)
}

pub fn resolve_repo_root() -> Option<PathBuf> {
    if let Some(v) = env::var_os("PAITHOSH_REPO_ROOT")
        && !v.is_empty()
    {
        let p = PathBuf::from(v);
        if p.join("shell").join("shell.qml").is_file() {
            return Some(p);
        }
    }

    if let Ok(exe) = env::current_exe()
        && let Ok(canon) = fs::canonicalize(exe)
    {
        let mut cur = canon.parent();
        while let Some(dir) = cur {
            if dir.join("shell").join("shell.qml").is_file() && dir.join("sddm").join("paithosh").is_dir() {
                return Some(dir.to_path_buf());
            }
            cur = dir.parent();
        }
    }

    let marker_path = config_home().join("paithosh").join("repo.path");
    if let Ok(txt) = fs::read_to_string(&marker_path) {
        let p = expand_tilde(txt.trim());
        if p.join("shell").join("shell.qml").is_file() {
            return Some(p);
        }
    }

    let lua_path = config_home().join("hypr").join("config").join("paithosh.lua");
    if let Ok(txt) = fs::read_to_string(&lua_path) {
        for line in txt.lines() {
            let trimmed = line.trim();
            if trimmed.starts_with("root") && let Some((_, rhs)) = trimmed.split_once('=') {
                let val = rhs.trim().trim_end_matches(',').trim();
                let unquoted = val
                    .strip_prefix('"')
                    .and_then(|s| s.strip_suffix('"'))
                    .or_else(|| val.strip_prefix('\'').and_then(|s| s.strip_suffix('\'')));
                if let Some(path_str) = unquoted {
                    let p = expand_tilde(path_str);
                    if p.join("shell").join("shell.qml").is_file() {
                        return Some(p);
                    }
                }
            }
        }
    }

    None
}

/// Return string slice for a JSON string value, or `""`.
pub fn json_str(v: Option<&Value>) -> &str {
    v.and_then(Value::as_str).unwrap_or("")
}

/// Return non-empty string representation for a JSON value (bools as `"True"`/`"False"`).
pub fn json_non_empty_str(v: Option<&Value>) -> Option<String> {
    match v {
        None | Some(Value::Null) => None,
        Some(Value::String(s)) => (!s.is_empty()).then(|| s.clone()),
        Some(Value::Bool(b)) => Some(if *b { "True" } else { "False" }.to_string()),
        Some(other) => {
            let s = other.to_string();
            (!s.is_empty()).then_some(s)
        }
    }
}

/// Parse a finite `f64` from a JSON value, preserving valid `0.0`.
pub fn json_f64(v: Option<&Value>, default: f64) -> f64 {
    match v {
        Some(Value::Number(n)) => n.as_f64().filter(|x| x.is_finite()).unwrap_or(default),
        Some(Value::String(s)) => s
            .trim()
            .parse::<f64>()
            .ok()
            .filter(|x| x.is_finite())
            .unwrap_or(default),
        Some(Value::Bool(b)) => if *b { 1.0 } else { 0.0 },
        _ => default,
    }
}

/// Python-style truthiness for a JSON value, returning `default` when absent.
pub fn json_bool(v: Option<&Value>, default: bool) -> bool {
    match v {
        None => default,
        Some(Value::Null) => false,
        Some(Value::Bool(b)) => *b,
        Some(Value::Number(n)) => n.as_f64().unwrap_or(0.0) != 0.0,
        Some(Value::String(s)) => !s.is_empty(),
        Some(Value::Array(a)) => !a.is_empty(),
        Some(Value::Object(o)) => !o.is_empty(),
    }
}

/// Fill `buf` with cryptographic random bytes from `/dev/urandom`.
pub fn random_bytes(buf: &mut [u8]) {
    if buf.is_empty() {
        return;
    }
    let mut f = File::open("/dev/urandom").expect("failed to open /dev/urandom");
    f.read_exact(buf).expect("failed to read /dev/urandom");
}

/// Return a uniformly distributed random `usize` in `0..bound`.
pub fn random_usize(bound: usize) -> usize {
    assert!(bound > 0, "random_usize bound must be > 0");
    let b = bound as u64;
    let zone = u64::MAX - (u64::MAX % b);
    let mut raw = [0u8; 8];
    loop {
        random_bytes(&mut raw);
        let v = u64::from_ne_bytes(raw);
        if v < zone {
            return (v % b) as usize;
        }
    }
}

/// Pure-Rust RFC 3174 SHA-1 returning lowercase 40-char hex.
pub fn sha1_hex(data: &[u8]) -> String {
    let mut h: [u32; 5] = [0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476, 0xC3D2E1F0];
    let bit_len = (data.len() as u64).wrapping_mul(8);

    let mut msg = Vec::with_capacity((data.len() + 9).div_ceil(64) * 64);
    msg.extend_from_slice(data);
    msg.push(0x80);
    while msg.len() % 64 != 56 {
        msg.push(0);
    }
    msg.extend_from_slice(&bit_len.to_be_bytes());

    let mut w = [0u32; 80];
    for chunk in msg.chunks_exact(64) {
        for (i, word) in w.iter_mut().take(16).enumerate() {
            *word = u32::from_be_bytes(chunk[i * 4..i * 4 + 4].try_into().unwrap());
        }
        for i in 16..80 {
            w[i] = (w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16]).rotate_left(1);
        }
        let [mut a, mut b, mut c, mut d, mut e] = h;
        for (i, &wi) in w.iter().enumerate() {
            let (f, k) = match i {
                0..=19 => ((b & c) | ((!b) & d), 0x5A827999u32),
                20..=39 => (b ^ c ^ d, 0x6ED9EBA1u32),
                40..=59 => ((b & c) | (b & d) | (c & d), 0x8F1BBCDCu32),
                _ => (b ^ c ^ d, 0xCA62C1D6u32),
            };
            let temp = a
                .rotate_left(5)
                .wrapping_add(f)
                .wrapping_add(e)
                .wrapping_add(k)
                .wrapping_add(wi);
            e = d;
            d = c;
            c = b.rotate_left(30);
            b = a;
            a = temp;
        }
        h[0] = h[0].wrapping_add(a);
        h[1] = h[1].wrapping_add(b);
        h[2] = h[2].wrapping_add(c);
        h[3] = h[3].wrapping_add(d);
        h[4] = h[4].wrapping_add(e);
    }
    format!("{:08x}{:08x}{:08x}{:08x}{:08x}", h[0], h[1], h[2], h[3], h[4])
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct LocalTm {
    pub year: i32,
    pub month: u32,
    pub day: u32,
    pub hour: u32,
    pub minute: u32,
    pub second: u32,
    pub gmtoff_secs: i64,
}

pub fn unix_now_secs() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0)
}

pub fn local_time_from_unix(secs: i64) -> Option<LocalTm> {
    let t = secs as libc::time_t;
    let mut tm: libc::tm = unsafe { std::mem::zeroed() };
    let res = unsafe { libc::localtime_r(&t, &mut tm) };
    if res.is_null() {
        return None;
    }
    Some(LocalTm {
        year: tm.tm_year + 1900,
        month: (tm.tm_mon + 1) as u32,
        day: tm.tm_mday as u32,
        hour: tm.tm_hour as u32,
        minute: tm.tm_min as u32,
        second: tm.tm_sec as u32,
        gmtoff_secs: tm.tm_gmtoff,
    })
}

pub fn local_time_now() -> LocalTm {
    local_time_from_unix(unix_now_secs()).unwrap_or(LocalTm {
        year: 1970,
        month: 1,
        day: 1,
        hour: 0,
        minute: 0,
        second: 0,
        gmtoff_secs: 0,
    })
}

pub fn format_iso_offset(gmtoff_secs: i64) -> String {
    let sign = if gmtoff_secs < 0 { '-' } else { '+' };
    let abs = gmtoff_secs.unsigned_abs();
    let h = abs / 3600;
    let m = (abs % 3600) / 60;
    format!("{sign}{h:02}:{m:02}")
}

pub fn format_timestamp_compact() -> String {
    let t = local_time_now();
    format!(
        "{:04}{:02}{:02}-{:02}{:02}{:02}",
        t.year, t.month, t.day, t.hour, t.minute, t.second
    )
}

pub fn dos_datetime_from_unix(mtime: i64) -> (u16, u16) {
    if mtime < 315_532_800 {
        return (0, (1 << 5) | 1);
    }
    let Some(dt) = local_time_from_unix(mtime) else {
        return (0, (1 << 5) | 1);
    };
    let yr = dt.year.clamp(1980, 2107) as u16;
    let mon = dt.month as u16;
    let day = dt.day as u16;
    let hr = dt.hour as u16;
    let min = dt.minute as u16;
    let sec = (dt.second / 2) as u16;
    ((hr << 11) | (min << 5) | sec, ((yr - 1980) << 9) | (mon << 5) | day)
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn sha1_hex_matches_rfc3174_vectors() {
        assert_eq!(sha1_hex(b""), "da39a3ee5e6b4b0d3255bfef95601890afd80709");
        assert_eq!(sha1_hex(b"abc"), "a9993e364706816aba3e25717850c26c9cd0d89d");
        assert_eq!(
            sha1_hex(b"abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"),
            "84983e441c3bd26ebaae4aa1f95129e5e54670f1"
        );
    }

    #[test]
    fn random_helpers_produce_valid_values() {
        let mut a = [0u8; 32];
        let mut b = [0u8; 32];
        random_bytes(&mut a);
        random_bytes(&mut b);
        assert_ne!(a, b);
        assert_eq!(random_usize(1), 0);
        for _ in 0..32 {
            assert!(random_usize(7) < 7);
        }
    }

    #[test]
    fn local_time_and_dos_datetime_helpers_work() {
        let now = local_time_now();
        assert!(now.year >= 2024 && (1..=12).contains(&now.month) && (1..=31).contains(&now.day));
        assert!(now.hour < 24 && now.minute < 60 && now.second <= 60);

        let compact = format_timestamp_compact();
        assert_eq!(compact.len(), 15);
        assert_eq!(compact.as_bytes()[8], b'-');

        assert_eq!(format_iso_offset(0), "+00:00");
        assert_eq!(format_iso_offset(-5 * 3600 - 30 * 60), "-05:30");
        assert_eq!(format_iso_offset(7 * 3600), "+07:00");

        // Pre-1980 clamps to 1980-01-01 00:00:00
        assert_eq!(dos_datetime_from_unix(0), (0, (1 << 5) | 1));
        // Valid 2020+ timestamp produces non-zero date
        let (dt, dd) = dos_datetime_from_unix(1_700_000_000);
        let yr = ((dd >> 9) & 0x7f) + 1980;
        assert!(yr == 2023);
        let _ = dt;
    }

    #[test]
    fn json_helpers_preserve_valid_zero() {
        let v = json!({
            "zero": 0.0,
            "zero_str": "0",
            "bad_str": "nope",
            "null": null,
            "empty": "",
            "text": "hello",
            "flag_t": true,
            "flag_f": false,
            "num_zero": 0,
            "num_one": 1,
        });
        assert_eq!(json_f64(v.get("zero"), 42.0), 0.0);
        assert_eq!(json_f64(v.get("zero_str"), 42.0), 0.0);
        assert_eq!(json_f64(v.get("bad_str"), 42.0), 42.0);
        assert_eq!(json_f64(v.get("null"), 42.0), 42.0);
        assert_eq!(json_f64(v.get("missing"), 42.0), 42.0);
        assert_eq!(json_f64(v.get("flag_t"), 42.0), 1.0);
        assert_eq!(json_f64(v.get("flag_f"), 42.0), 0.0);

        assert_eq!(json_str(v.get("text")), "hello");
        assert_eq!(json_str(v.get("missing")), "");
        assert_eq!(json_non_empty_str(v.get("empty")), None);
        assert_eq!(json_non_empty_str(v.get("text")).as_deref(), Some("hello"));
        assert_eq!(json_non_empty_str(v.get("flag_t")).as_deref(), Some("True"));

        assert!(json_bool(v.get("flag_t"), false));
        assert!(!json_bool(v.get("flag_f"), true));
        assert!(!json_bool(v.get("null"), true));
        assert!(json_bool(v.get("missing"), true));
        assert!(!json_bool(v.get("num_zero"), true));
        assert!(json_bool(v.get("num_one"), false));
        assert!(!json_bool(v.get("empty"), true));
        assert!(json_bool(v.get("text"), false));
    }
}
