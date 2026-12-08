use std::env;
use std::ffi::OsStr;
use std::fs;
use std::io::{self, Read};
use std::os::fd::AsRawFd;
use std::os::unix::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::thread;
use std::time::Duration;

use crate::compositor::{
    RunningCompositor, pipe_and_drain, snapshot_hypr_sigs, snapshot_wayland_sockets,
    wait_for_compositor_socket,
};
use crate::env::{Paths, find_in_path};
use crate::wm::WmKind;

const F_SETFD: i32 = 2;

unsafe extern "C" {
    fn fcntl(fd: i32, cmd: i32, ...) -> i32;
}

pub fn spawn_hyprland_with_watchdog(
    bin: &Path,
    extra_args: &[&OsStr],
    envs: &[(&str, &OsStr)],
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

pub fn preflight(_paths: &Paths) -> (Option<PathBuf>, bool, String) {
    let bin = find_in_path("Hyprland");
    let Some(ref bin_path) = bin else {
        return (None, false, "Hyprland binary not found in PATH".to_string());
    };
    match Command::new(bin_path).arg("--verify-config").output() {
        Ok(out) => {
            let mut combined = String::from_utf8_lossy(&out.stdout).into_owned();
            let stderr = String::from_utf8_lossy(&out.stderr);
            if !stderr.is_empty() {
                if !combined.is_empty() && !combined.ends_with('\n') {
                    combined.push('\n');
                }
                combined.push_str(&stderr);
            }
            if out.status.success() {
                (bin, true, String::new())
            } else {
                (bin, false, combined.trim().to_string())
            }
        }
        Err(e) => (
            bin,
            false,
            format!("Failed to execute Hyprland --verify-config: {e}"),
        ),
    }
}

pub fn start(paths: &Paths) -> Result<RunningCompositor, String> {
    let bin = find_in_path("Hyprland").ok_or_else(|| "Hyprland binary not found".to_string())?;
    let before_sockets = snapshot_wayland_sockets(&paths.runtime_dir);
    let before_sigs = snapshot_hypr_sigs(&paths.runtime_dir);
    let log_file = paths.cache_dir.join("hyprland.log");

    let mut child = spawn_hyprland_with_watchdog(
        &bin,
        &[],
        &[
            ("PAISHO_MANAGED", OsStr::new("1")),
            ("PAISHO_COMPOSITOR", OsStr::new(WmKind::Hyprland.id())),
            ("PAISHO_REPO_ROOT", paths.repo_root.as_os_str()),
            (
                "XDG_CURRENT_DESKTOP",
                OsStr::new(WmKind::Hyprland.xdg_current_desktop()),
            ),
            (
                "XDG_SESSION_DESKTOP",
                OsStr::new(WmKind::Hyprland.xdg_session_desktop()),
            ),
        ],
    )
    .map_err(|e| format!("Failed to spawn Hyprland: {e}"))?;

    let logs = pipe_and_drain(&mut child, Some(&log_file));
    wait_for_compositor_socket(
        "Hyprland",
        Some(WmKind::Hyprland),
        child,
        logs,
        &paths.runtime_dir,
        &before_sockets,
        Some(&before_sigs),
        None,
        Duration::from_secs(8),
    )
}

pub fn collect_crash_log(paths: &Paths, comp: &RunningCompositor) -> String {
    let mut parts = Vec::new();

    if let Some(sig) = comp.hypr_sig.as_deref() {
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
            "paisho-hypr-test-{name}-{}-{nanos}",
            std::process::id()
        ));
        fs::create_dir_all(&dir).unwrap();
        dir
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
}
