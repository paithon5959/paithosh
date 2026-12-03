use std::collections::HashSet;
use std::env;
use std::fs::{self, File, OpenOptions};
use std::io::{self, Read, Write};
use std::os::fd::AsRawFd;
use std::os::unix::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

use crate::env::{Paths, find_blackspace_compositor, find_in_path};

const MAX_LOG_BYTES: usize = 16 * 1024;
const F_SETFD: i32 = 2;

unsafe extern "C" {
    fn fcntl(fd: i32, cmd: i32, ...) -> i32;
}

fn spawn_hyprland_with_watchdog(
    bin: &Path,
    extra_args: &[&std::ffi::OsStr],
    envs: &[(&str, &std::ffi::OsStr)],
) -> io::Result<Child> {
    let (mut read_end, write_end) = io::pipe()?;
    let write_fd = write_end.as_raw_fd();

    let mut cmd = Command::new(bin);
    cmd.arg("--watchdog-fd")
        .arg(write_fd.to_string())
        .args(extra_args)
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    for (k, v) in envs {
        cmd.env(k, v);
    }
    // Clear FD_CLOEXEC only on the dedicated watchdog pipe write fd in the child.
    unsafe {
        cmd.pre_exec(move || {
            if fcntl(write_fd, F_SETFD, 0) == -1 {
                return Err(io::Error::last_os_error());
            }
            Ok(())
        });
    }

    let child = cmd.spawn()?;
    drop(write_end);
    thread::spawn(move || {
        let mut sink = [0u8; 256];
        while let Ok(n) = read_end.read(&mut sink) {
            if n == 0 {
                break;
            }
        }
    });
    Ok(child)
}

#[derive(Clone, Default)]
pub struct LogBuffer {
    inner: Arc<Mutex<Vec<u8>>>,
}

impl LogBuffer {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn push(&self, chunk: &[u8]) {
        let Ok(mut buf) = self.inner.lock() else {
            return;
        };
        if chunk.len() >= MAX_LOG_BYTES {
            buf.clear();
            buf.extend_from_slice(&chunk[chunk.len() - MAX_LOG_BYTES..]);
            return;
        }
        buf.extend_from_slice(chunk);
        if buf.len() > MAX_LOG_BYTES {
            let excess = buf.len() - MAX_LOG_BYTES;
            buf.drain(0..excess);
        }
    }

    pub fn snapshot(&self) -> String {
        let Ok(buf) = self.inner.lock() else {
            return String::new();
        };
        String::from_utf8_lossy(&buf).into_owned()
    }
}

pub fn spawn_drain<R: Read + Send + 'static>(
    mut reader: R,
    buf: LogBuffer,
    mut tee_file: Option<File>,
) {
    thread::spawn(move || {
        let mut chunk = [0u8; 4096];
        loop {
            match reader.read(&mut chunk) {
                Ok(0) | Err(_) => break,
                Ok(n) => {
                    let slice = &chunk[..n];
                    buf.push(slice);
                    if let Some(ref mut f) = tee_file {
                        let _ = f.write_all(slice);
                    }
                }
            }
        }
    });
}

pub fn pipe_and_drain(child: &mut Child, log_file_path: Option<&Path>) -> LogBuffer {
    let buf = LogBuffer::new();
    let tee_out = log_file_path.and_then(|p| {
        if let Some(parent) = p.parent() {
            let _ = fs::create_dir_all(parent);
        }
        OpenOptions::new()
            .create(true)
            .write(true)
            .truncate(true)
            .open(p)
            .ok()
    });
    let tee_err = tee_out.as_ref().and_then(|f| f.try_clone().ok());

    if let Some(stdout) = child.stdout.take() {
        spawn_drain(stdout, buf.clone(), tee_out);
    }
    if let Some(stderr) = child.stderr.take() {
        spawn_drain(stderr, buf.clone(), tee_err);
    }
    buf
}

pub struct RunningCompositor {
    pub name: String,
    pub child: Child,
    pub wayland_display: String,
    pub hypr_sig: Option<String>,
    pub logs: LogBuffer,
}

impl RunningCompositor {
    pub fn stop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

pub fn snapshot_wayland_sockets(runtime_dir: &Path) -> HashSet<String> {
    let mut set = HashSet::new();
    let Ok(entries) = fs::read_dir(runtime_dir) else {
        return set;
    };
    for entry in entries.flatten() {
        let name = entry.file_name();
        let s = name.to_string_lossy();
        if s.starts_with("wayland-") && !s.ends_with(".lock") {
            set.insert(s.into_owned());
        }
    }
    set
}

pub fn diff_new_socket(before: &HashSet<String>, runtime_dir: &Path) -> Option<String> {
    let mut candidates: Vec<String> = snapshot_wayland_sockets(runtime_dir)
        .into_iter()
        .filter(|s| !before.contains(s))
        .collect();
    candidates.sort();
    candidates.into_iter().next()
}

pub fn snapshot_hypr_sigs(runtime_dir: &Path) -> HashSet<String> {
    let mut set = HashSet::new();
    let Ok(entries) = fs::read_dir(runtime_dir.join("hypr")) else {
        return set;
    };
    for entry in entries.flatten() {
        if entry.file_type().map(|t| t.is_dir()).unwrap_or(false) {
            set.insert(entry.file_name().to_string_lossy().into_owned());
        }
    }
    set
}

pub fn diff_new_hypr_sig(before: &HashSet<String>, runtime_dir: &Path) -> Option<String> {
    let mut candidates: Vec<String> = snapshot_hypr_sigs(runtime_dir)
        .into_iter()
        .filter(|s| !before.contains(s))
        .collect();
    candidates.sort();
    candidates.into_iter().next()
}

fn wait_for_compositor_socket(
    name: &str,
    mut child: Child,
    logs: LogBuffer,
    runtime_dir: &Path,
    before_sockets: &HashSet<String>,
    before_sigs: Option<&HashSet<String>>,
    expected_socket: Option<&str>,
    timeout: Duration,
) -> Result<RunningCompositor, String> {
    let deadline = Instant::now() + timeout;
    while Instant::now() < deadline {
        if let Ok(Some(status)) = child.try_wait() {
            let log_tail = logs.snapshot();
            return Err(format!(
                "{name} exited early ({status})\n{}",
                log_tail.trim()
            ));
        }

        let found_socket = if let Some(expected) = expected_socket {
            runtime_dir.join(expected).exists().then(|| expected.to_string())
        } else {
            diff_new_socket(before_sockets, runtime_dir)
        };

        if let Some(socket) = found_socket {
            thread::sleep(Duration::from_millis(200));
            if let Ok(Some(status)) = child.try_wait() {
                let log_tail = logs.snapshot();
                return Err(format!(
                    "{name} crashed immediately after opening {socket} ({status})\n{}",
                    log_tail.trim()
                ));
            }
            let hypr_sig = before_sigs.and_then(|s| diff_new_hypr_sig(s, runtime_dir));
            return Ok(RunningCompositor {
                name: name.to_string(),
                child,
                wayland_display: socket,
                hypr_sig,
                logs,
            });
        }

        thread::sleep(Duration::from_millis(100));
    }

    let _ = child.kill();
    let _ = child.wait();
    let log_tail = logs.snapshot();
    Err(format!(
        "{name} timed out waiting for Wayland socket\n{}",
        log_tail.trim()
    ))
}

pub fn start_normal_hyprland(paths: &Paths) -> Result<RunningCompositor, String> {
    let bin = find_in_path("Hyprland").ok_or_else(|| "Hyprland binary not found".to_string())?;
    let before_sockets = snapshot_wayland_sockets(&paths.runtime_dir);
    let before_sigs = snapshot_hypr_sigs(&paths.runtime_dir);
    let log_file = paths.cache_dir.join("hyprland.log");

    let mut child = spawn_hyprland_with_watchdog(
        &bin,
        &[],
        &[
            ("PAISHO_MANAGED", std::ffi::OsStr::new("1")),
            ("PAISHO_REPO_ROOT", paths.repo_root.as_os_str()),
        ],
    )
    .map_err(|e| format!("Failed to spawn Hyprland: {e}"))?;

    let logs = pipe_and_drain(&mut child, Some(&log_file));
    wait_for_compositor_socket(
        "Hyprland",
        child,
        logs,
        &paths.runtime_dir,
        &before_sockets,
        Some(&before_sigs),
        None,
        Duration::from_secs(8),
    )
}

pub fn parse_ready_socket(log: &str) -> Option<String> {
    for line in log.lines() {
        let trimmed = line.trim();
        if let Some(rest) = trimmed.strip_prefix("PAISHO_COMPOSITOR_READY=") {
            let sock = rest.trim();
            if !sock.is_empty() {
                return Some(sock.to_string());
            }
        }
    }
    None
}

pub fn start_compositor_bin(
    comp_bin: &Path,
    paths: &Paths,
    force_winit: bool,
) -> Result<RunningCompositor, String> {
    let sock_name = format!("paisho-blackspace-{}", std::process::id());
    let sock_path = paths.runtime_dir.join(&sock_name);
    let _ = fs::remove_file(&sock_path);

    let fallback_log = paths.cache_dir.join("fallback-compositor.log");
    let mut cmd = Command::new(comp_bin);
    cmd.args(["--socket", &sock_name]);
    if force_winit {
        cmd.arg("--winit");
    }
    cmd.stdout(Stdio::piped()).stderr(Stdio::piped());

    let mut child = cmd
        .spawn()
        .map_err(|e| format!("Failed to spawn {}: {e}", comp_bin.display()))?;
    let logs = pipe_and_drain(&mut child, Some(&fallback_log));

    let deadline = Instant::now() + Duration::from_secs(8);
    while Instant::now() < deadline {
        if let Ok(Some(status)) = child.try_wait() {
            let log_tail = logs.snapshot();
            return Err(format!(
                "paisho-compositor exited early ({status})\n{}",
                log_tail.trim()
            ));
        }

        let snap = logs.snapshot();
        if let Some(ready_sock) = parse_ready_socket(&snap)
            && paths.runtime_dir.join(&ready_sock).exists()
        {
            return Ok(RunningCompositor {
                name: "paisho-compositor (Smithay)".to_string(),
                child,
                wayland_display: ready_sock,
                hypr_sig: None,
                logs,
            });
        }

        thread::sleep(Duration::from_millis(50));
    }

    let _ = child.kill();
    let _ = child.wait();
    let log_tail = logs.snapshot();
    Err(format!(
        "paisho-compositor timed out waiting for PAISHO_COMPOSITOR_READY\n{}",
        log_tail.trim()
    ))
}

pub fn start_builtin_blackspace_compositor(
    paths: &Paths,
    force_winit: bool,
) -> Result<RunningCompositor, String> {
    let comp_bin = find_blackspace_compositor(paths).ok_or_else(|| {
        "paisho-compositor binary not found in repo target, sibling directory, or PATH".to_string()
    })?;
    start_compositor_bin(&comp_bin, paths, force_winit)
}

pub fn collect_hyprland_crash_log(paths: &Paths, hypr_sig: Option<&str>) -> String {
    let mut parts = Vec::new();

    if let Some(sig) = hypr_sig {
        let sig_log = paths.runtime_dir.join("hypr").join(sig).join("hyprland.log");
        if let Ok(content) = fs::read_to_string(&sig_log) {
            let tail: Vec<&str> = content.lines().rev().take(40).collect();
            if !tail.is_empty() {
                let mut ordered = tail;
                ordered.reverse();
                parts.push(format!("=== hyprland.log ===\n{}", ordered.join("\n")));
            }
        }
    }

    if let Some(home) = env::var_os("HOME").map(PathBuf::from) {
        let crash_dir = home.join(".cache/hyprland");
        if let Ok(entries) = fs::read_dir(&crash_dir) {
            let mut reports: Vec<(std::time::SystemTime, PathBuf)> = entries
                .flatten()
                .filter_map(|e| {
                    let name = e.file_name().to_string_lossy().into_owned();
                    if !name.starts_with("hyprlandCrashReport") {
                        return None;
                    }
                    let mtime = e.metadata().ok()?.modified().ok()?;
                    Some((mtime, e.path()))
                })
                .collect();
            reports.sort_by_key(|(t, _)| *t);
            if let Some((_, newest)) = reports.last()
                && let Ok(content) = fs::read_to_string(newest)
            {
                let lines: Vec<&str> = content.lines().take(50).collect();
                if !lines.is_empty() {
                    parts.push(format!(
                        "=== {} ===\n{}",
                        newest.display(),
                        lines.join("\n")
                    ));
                }
            }
        }
    }

    parts.join("\n\n")
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::UNIX_EPOCH;

    fn temp_dir(name: &str) -> PathBuf {
        let nanos = std::time::SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        let dir = env::temp_dir().join(format!(
            "paisho-comp-test-{name}-{}-{nanos}",
            std::process::id()
        ));
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn test_diff_new_socket_ignores_existing_and_lock_files() {
        let dir = temp_dir("sock");
        fs::write(dir.join("wayland-0"), "").unwrap();
        fs::write(dir.join("wayland-0.lock"), "").unwrap();

        let before = snapshot_wayland_sockets(&dir);
        assert!(before.contains("wayland-0"));
        assert!(!before.contains("wayland-0.lock"));
        assert_eq!(diff_new_socket(&before, &dir), None);

        fs::write(dir.join("wayland-1.lock"), "").unwrap();
        fs::write(dir.join("wayland-1"), "").unwrap();
        assert_eq!(
            diff_new_socket(&before, &dir),
            Some("wayland-1".to_string())
        );

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn test_log_buffer_caps_memory_and_keeps_tail() {
        let buf = LogBuffer::new();
        let data = vec![b'A'; 64 * 1024];
        buf.push(&data);
        buf.push(b"TAIL_MARKER");

        let snap = buf.snapshot();
        assert!(snap.len() <= MAX_LOG_BYTES);
        assert!(snap.ends_with("TAIL_MARKER"));
    }

    #[test]
    fn test_watchdog_pipe_fd_is_dedicated_and_writable() {
        let dir = temp_dir("watchdog");
        let script = dir.join("fake-hypr.sh");
        fs::write(
            &script,
            "#!/usr/bin/env bash\nset -euo pipefail\n[[ \"$1\" == \"--watchdog-fd\" ]]\nfd=\"$2\"\n(( fd > 2 ))\nprintf 'vax' >&\"$fd\"\n",
        )
        .unwrap();
        use std::os::unix::fs::PermissionsExt;
        fs::set_permissions(&script, fs::Permissions::from_mode(0o755)).unwrap();

        let mut child = spawn_hyprland_with_watchdog(&script, &[], &[]).unwrap();
        let status = child.wait().unwrap();
        assert!(status.success(), "child failed to write to dedicated watchdog fd");
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn test_parse_ready_socket_extracts_name_and_ignores_noise() {
        assert_eq!(parse_ready_socket("loading...\n"), None);
        assert_eq!(parse_ready_socket("PAISHO_COMPOSITOR_READY=   \n"), None);
        assert_eq!(
            parse_ready_socket("warn: minor\nPAISHO_COMPOSITOR_READY=paisho-blackspace-99\n"),
            Some("paisho-blackspace-99".to_string())
        );
    }

    #[test]
    fn test_builtin_compositor_missing_binary_returns_err() {
        let dir = temp_dir("missing-comp");
        let non_exist = dir.join("does-not-exist-compositor");
        let paths = Paths {
            repo_root: dir.clone(),
            shell_dir: dir.join("shell"),
            blackspace_dir: dir.join("blackspace"),
            cache_dir: dir.join("cache"),
            runtime_dir: dir.join("run"),
        };
        let err = start_compositor_bin(&non_exist, &paths, false)
            .err()
            .expect("expected error when compositor binary is missing");
        assert!(err.contains("Failed to spawn"), "unexpected error: {err}");
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn test_builtin_compositor_early_exit_returns_err_immediately() {
        let dir = temp_dir("early-exit");
        let run_dir = dir.join("run");
        fs::create_dir_all(&run_dir).unwrap();
        let script = dir.join("fake-compositor.sh");
        fs::write(
            &script,
            "#!/usr/bin/env bash\necho 'DRM Open failed: EACCES' >&2\nexit 1\n",
        )
        .unwrap();
        use std::os::unix::fs::PermissionsExt;
        fs::set_permissions(&script, fs::Permissions::from_mode(0o755)).unwrap();

        let paths = Paths {
            repo_root: dir.clone(),
            shell_dir: dir.join("shell"),
            blackspace_dir: dir.join("blackspace"),
            cache_dir: dir.join("cache"),
            runtime_dir: run_dir,
        };
        let err = start_compositor_bin(&script, &paths, false)
            .err()
            .expect("expected immediate error on early exit");
        assert!(err.contains("exited early"), "unexpected error: {err}");
        assert!(err.contains("DRM Open failed"), "missing stderr log: {err}");
        let _ = fs::remove_dir_all(&dir);
    }
}
