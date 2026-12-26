use std::env;
use std::fs::{self, File};
use std::io::{self, Read, Write};
use std::os::unix::fs::PermissionsExt;
use std::os::unix::net::UnixStream;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::Duration;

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
