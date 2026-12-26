use std::collections::HashSet;
use std::fs::{self, File, OpenOptions};
use std::io::{Read, Write};
use std::path::Path;
use std::process::{Child, Command, Stdio};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

use crate::env::{Paths, find_blackspace_compositor};
use crate::wm::WmKind;

const MAX_LOG_BYTES: usize = 16 * 1024;
const MAX_LINE_BYTES: usize = 4096;
const READY_PREFIX: &str = "PAISHO_COMPOSITOR_READY=";
const STOP_GRACE: Duration = Duration::from_millis(1500);

pub(crate) const SIGTERM: i32 = 15;

pub const SOFTWARE_FALLBACK_ENV: &[(&str, &str)] = &[
    ("LIBGL_ALWAYS_SOFTWARE", "1"),
    ("GALLIUM_DRIVER", "llvmpipe"),
    ("WLR_RENDERER_ALLOW_SOFTWARE", "1"),
];

pub type ReadyLatch = Arc<Mutex<Option<String>>>;

unsafe extern "C" {
    fn kill(pid: i32, sig: i32) -> i32;
}

pub(crate) fn send_signal(pid: u32, sig: i32) -> bool {
    let Ok(p) = i32::try_from(pid) else {
        return false;
    };
    unsafe { kill(p, sig) == 0 }
}

pub fn apply_software_fallback_env(cmd: &mut Command) {
    for (k, v) in SOFTWARE_FALLBACK_ENV {
        cmd.env(k, v);
    }
}

fn new_ready_latch() -> ReadyLatch {
    Arc::new(Mutex::new(None))
}

fn latch_ready_line(line: &str, latch: &ReadyLatch) {
    if let Some(rest) = line.trim().strip_prefix(READY_PREFIX) {
        let sock = rest.trim();
        if !sock.is_empty()
            && let Ok(mut guard) = latch.lock()
            && guard.is_none()
        {
            *guard = Some(sock.to_string());
        }
    }
}

fn feed_ready_latch(chunk: &[u8], pending: &mut String, latch: &ReadyLatch) {
    if latch.lock().ok().is_some_and(|g| g.is_some()) {
        return;
    }
    pending.push_str(&String::from_utf8_lossy(chunk));
    while let Some(pos) = pending.find('\n') {
        let line = pending[..pos].to_string();
        pending.drain(..=pos);
        latch_ready_line(&line, latch);
        if latch.lock().ok().is_some_and(|g| g.is_some()) {
            pending.clear();
            return;
        }
    }
    if pending.len() > MAX_LINE_BYTES {
        let excess = pending.len() - MAX_LINE_BYTES;
        let mut cut = excess;
        while cut < pending.len() && !pending.is_char_boundary(cut) {
            cut += 1;
        }
        pending.drain(..cut);
    }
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

pub fn spawn_drain_with_ready<R: Read + Send + 'static>(
    mut reader: R,
    buf: LogBuffer,
    mut tee_file: Option<File>,
    ready: Option<ReadyLatch>,
) {
    thread::spawn(move || {
        let mut chunk = [0u8; 4096];
        let mut pending = String::new();
        loop {
            match reader.read(&mut chunk) {
                Ok(0) | Err(_) => break,
                Ok(n) => {
                    let slice = &chunk[..n];
                    buf.push(slice);
                    if let Some(ref latch) = ready {
                        feed_ready_latch(slice, &mut pending, latch);
                    }
                    if let Some(ref mut f) = tee_file {
                        let _ = f.write_all(slice);
                    }
                }
            }
        }
        if let Some(ref latch) = ready
            && !pending.is_empty()
        {
            latch_ready_line(&pending, latch);
        }
    });
}

#[allow(dead_code)]
pub fn spawn_drain<R: Read + Send + 'static>(reader: R, buf: LogBuffer, tee_file: Option<File>) {
    spawn_drain_with_ready(reader, buf, tee_file, None);
}

fn pipe_and_drain_inner(
    child: &mut Child,
    log_file_path: Option<&Path>,
    append: bool,
    ready: Option<ReadyLatch>,
) -> LogBuffer {
    let buf = LogBuffer::new();
    let tee_out = log_file_path.and_then(|p| {
        if let Some(parent) = p.parent() {
            let _ = fs::create_dir_all(parent);
        }
        OpenOptions::new()
            .create(true)
            .write(true)
            .truncate(!append)
            .append(append)
            .open(p)
            .ok()
    });
    let tee_err = tee_out.as_ref().and_then(|f| f.try_clone().ok());

    if let Some(stdout) = child.stdout.take() {
        spawn_drain_with_ready(stdout, buf.clone(), tee_out, ready.clone());
    }
    if let Some(stderr) = child.stderr.take() {
        spawn_drain_with_ready(stderr, buf.clone(), tee_err, ready);
    }
    buf
}

pub fn pipe_and_drain(child: &mut Child, log_file_path: Option<&Path>) -> LogBuffer {
    pipe_and_drain_inner(child, log_file_path, false, None)
}

pub fn pipe_and_drain_with_ready(
    child: &mut Child,
    log_file_path: Option<&Path>,
    append: bool,
) -> (LogBuffer, ReadyLatch) {
    let latch = new_ready_latch();
    let buf = pipe_and_drain_inner(child, log_file_path, append, Some(latch.clone()));
    (buf, latch)
}

pub struct RunningCompositor {
    pub name: String,
    pub wm_kind: Option<WmKind>,
    pub child: Child,
    pub wayland_display: String,
    pub hypr_sig: Option<String>,
    pub logs: LogBuffer,
}

impl RunningCompositor {
    pub fn stop(&mut self) {
        if matches!(self.child.try_wait(), Ok(Some(_))) {
            return;
        }
        let _ = send_signal(self.child.id(), SIGTERM);
        let deadline = Instant::now() + STOP_GRACE;
        while Instant::now() < deadline {
            if matches!(self.child.try_wait(), Ok(Some(_))) {
                return;
            }
            thread::sleep(Duration::from_millis(50));
        }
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

pub(crate) fn wait_for_compositor_socket(
    name: &str,
    wm_kind: Option<WmKind>,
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
                wm_kind,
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

enum StartFailure {
    Spawn(String),
    Runtime(String),
}

fn start_compositor_bin_once(
    comp_bin: &Path,
    paths: &Paths,
    force_winit: bool,
    software_fallback: bool,
) -> Result<RunningCompositor, StartFailure> {
    let sock_name = format!("paisho-blackspace-{}", std::process::id());
    let sock_path = paths.runtime_dir.join(&sock_name);
    let _ = fs::remove_file(&sock_path);

    let fallback_log = paths.cache_dir.join("fallback-compositor.log");
    let mut cmd = Command::new(comp_bin);
    cmd.args(["--socket", &sock_name]);
    if force_winit {
        cmd.arg("--winit");
    }
    if software_fallback {
        apply_software_fallback_env(&mut cmd);
    }
    cmd.stdout(Stdio::piped()).stderr(Stdio::piped());

    let mut child = cmd
        .spawn()
        .map_err(|e| StartFailure::Spawn(format!("Failed to spawn {}: {e}", comp_bin.display())))?;
    let (logs, ready_latch) =
        pipe_and_drain_with_ready(&mut child, Some(&fallback_log), software_fallback);

    let deadline = Instant::now() + Duration::from_secs(8);
    while Instant::now() < deadline {
        if let Ok(Some(status)) = child.try_wait() {
            let log_tail = logs.snapshot();
            return Err(StartFailure::Runtime(format!(
                "paisho-compositor exited early ({status})\n{}",
                log_tail.trim()
            )));
        }

        let latched = ready_latch.lock().ok().and_then(|g| g.clone());
        let ready_sock = latched.or_else(|| parse_ready_socket(&logs.snapshot()));
        if let Some(ready_sock) = ready_sock
            && paths.runtime_dir.join(&ready_sock).exists()
        {
            return Ok(RunningCompositor {
                name: if software_fallback {
                    "paisho-compositor (Smithay, llvmpipe)".to_string()
                } else {
                    "paisho-compositor (Smithay)".to_string()
                },
                wm_kind: None,
                child,
                wayland_display: ready_sock,
                hypr_sig: None,
                logs,
            });
        }

        thread::sleep(Duration::from_millis(50));
    }

    let _ = send_signal(child.id(), SIGTERM);
    let kill_deadline = Instant::now() + STOP_GRACE;
    while Instant::now() < kill_deadline {
        if matches!(child.try_wait(), Ok(Some(_))) {
            break;
        }
        thread::sleep(Duration::from_millis(50));
    }
    if !matches!(child.try_wait(), Ok(Some(_))) {
        let _ = child.kill();
        let _ = child.wait();
    }
    let log_tail = logs.snapshot();
    Err(StartFailure::Runtime(format!(
        "paisho-compositor timed out waiting for PAISHO_COMPOSITOR_READY\n{}",
        log_tail.trim()
    )))
}

pub fn start_compositor_bin(
    comp_bin: &Path,
    paths: &Paths,
    force_winit: bool,
) -> Result<RunningCompositor, String> {
    match start_compositor_bin_once(comp_bin, paths, force_winit, false) {
        Ok(comp) => Ok(comp),
        Err(StartFailure::Spawn(err)) => Err(err),
        Err(StartFailure::Runtime(hw_err)) => {
            eprintln!(
                "[paisho] Hardware EGL launch failed; retrying paisho-compositor with software EGL fallback (llvmpipe)..."
            );
            match start_compositor_bin_once(comp_bin, paths, force_winit, true) {
                Ok(comp) => Ok(comp),
                Err(StartFailure::Spawn(sw_err)) | Err(StartFailure::Runtime(sw_err)) => Err(format!(
                    "{hw_err}\n\nSoftware EGL fallback retry also failed:\n{sw_err}"
                )),
            }
        }
    }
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

#[cfg(test)]
mod tests {
    use super::*;
    use std::env;
    use std::path::PathBuf;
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

    #[test]
    fn test_ready_latch_survives_split_chunks_and_log_eviction() {
        let buf = LogBuffer::new();
        let latch = new_ready_latch();
        let mut pending = String::new();

        let part1 = b"booting...\nPAISHO_COMPOSITOR_REA";
        let part2 = b"DY=paisho-bs-42\n";
        buf.push(part1);
        feed_ready_latch(part1, &mut pending, &latch);
        assert_eq!(*latch.lock().unwrap(), None);

        buf.push(part2);
        feed_ready_latch(part2, &mut pending, &latch);
        assert_eq!(
            *latch.lock().unwrap(),
            Some("paisho-bs-42".to_string())
        );

        let spam = vec![b'X'; 32 * 1024];
        buf.push(&spam);
        feed_ready_latch(&spam, &mut pending, &latch);
        assert_eq!(parse_ready_socket(&buf.snapshot()), None);
        assert_eq!(
            *latch.lock().unwrap(),
            Some("paisho-bs-42".to_string())
        );
    }

    #[test]
    fn test_software_fallback_retries_with_egl_env_vars() {
        use std::os::unix::fs::PermissionsExt;

        let dir = temp_dir("sw-fallback");
        let run_dir = dir.join("run");
        fs::create_dir_all(&run_dir).unwrap();
        let script = dir.join("fake-sw-comp.sh");
        let sock_file = run_dir.join(format!("paisho-blackspace-{}", std::process::id()));
        fs::write(
            &script,
            format!(
                "#!/usr/bin/env bash\n\
                 if [[ \"${{LIBGL_ALWAYS_SOFTWARE:-}}\" != \"1\" || \"${{GALLIUM_DRIVER:-}}\" != \"llvmpipe\" || \"${{WLR_RENDERER_ALLOW_SOFTWARE:-}}\" != \"1\" ]]; then\n\
                   echo 'EGL init failed on hardware GPU' >&2\n\
                   exit 1\n\
                 fi\n\
                 : > '{}'\n\
                 echo 'PAISHO_COMPOSITOR_READY=paisho-blackspace-{}'\n\
                 sleep 5\n",
                sock_file.display(),
                std::process::id()
            ),
        )
        .unwrap();
        fs::set_permissions(&script, fs::Permissions::from_mode(0o755)).unwrap();

        let paths = Paths {
            repo_root: dir.clone(),
            shell_dir: dir.join("shell"),
            blackspace_dir: dir.join("blackspace"),
            cache_dir: dir.join("cache"),
            runtime_dir: run_dir,
        };
        let mut comp = start_compositor_bin(&script, &paths, false)
            .expect("expected software fallback retry to succeed");
        assert!(comp.name.contains("llvmpipe"));
        assert_eq!(
            comp.wayland_display,
            format!("paisho-blackspace-{}", std::process::id())
        );
        comp.stop();
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn test_running_compositor_stop_sends_sigterm_gracefully() {
        use std::os::unix::fs::PermissionsExt;

        let dir = temp_dir("stop-sigterm");
        let marker = dir.join("got-sigterm");
        let script = dir.join("term-trap.sh");
        fs::write(
            &script,
            format!(
                "#!/usr/bin/env bash\n\
                 trap 'echo TERM > \"{}\"; exit 0' TERM\n\
                 while true; do sleep 0.1; done\n",
                marker.display()
            ),
        )
        .unwrap();
        fs::set_permissions(&script, fs::Permissions::from_mode(0o755)).unwrap();

        let child = Command::new(&script)
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
            .unwrap();
        thread::sleep(Duration::from_millis(120));

        let mut comp = RunningCompositor {
            name: "test".to_string(),
            wm_kind: None,
            child,
            wayland_display: "wayland-test".to_string(),
            hypr_sig: None,
            logs: LogBuffer::new(),
        };
        comp.stop();
        assert!(marker.exists(), "expected SIGTERM trap to run before SIGKILL");
        let _ = fs::remove_dir_all(&dir);
    }
}
