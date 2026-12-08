use std::fs;
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::time::Duration;

use crate::compositor::{
    RunningCompositor, pipe_and_drain, snapshot_wayland_sockets, wait_for_compositor_socket,
};
use crate::env::{Paths, config_home, find_in_path};
use crate::wm::WmKind;

pub fn preflight(_paths: &Paths) -> (Option<PathBuf>, bool, String) {
    let bin = find_in_path("mango");
    if bin.is_none() {
        return (None, false, "mango binary not found in PATH".to_string());
    }
    let cfg = config_home().join("mango/config.conf");
    if cfg.exists() {
        if let Err(e) = fs::read_to_string(&cfg) {
            return (
                bin,
                false,
                format!("Failed to read {}: {e}", cfg.display()),
            );
        }
    }
    (bin, true, String::new())
}

pub fn start(paths: &Paths) -> Result<RunningCompositor, String> {
    let bin = find_in_path("mango").ok_or_else(|| "mango binary not found".to_string())?;
    let before_sockets = snapshot_wayland_sockets(&paths.runtime_dir);
    let log_file = paths.cache_dir.join("mangowm.log");

    let mut cmd = Command::new(&bin);
    cmd.env("PAISHO_MANAGED", "1")
        .env("PAISHO_COMPOSITOR", WmKind::MangoWm.id())
        .env("PAISHO_REPO_ROOT", &paths.repo_root)
        .env(
            "XDG_CURRENT_DESKTOP",
            WmKind::MangoWm.xdg_current_desktop(),
        )
        .env(
            "XDG_SESSION_DESKTOP",
            WmKind::MangoWm.xdg_session_desktop(),
        )
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());

    let mut child = cmd
        .spawn()
        .map_err(|e| format!("Failed to spawn mango: {e}"))?;
    let logs = pipe_and_drain(&mut child, Some(&log_file));

    wait_for_compositor_socket(
        "MangoWM",
        Some(WmKind::MangoWm),
        child,
        logs,
        &paths.runtime_dir,
        &before_sockets,
        None,
        None,
        Duration::from_secs(8),
    )
}

pub fn collect_crash_log(paths: &Paths, _comp: &RunningCompositor) -> String {
    let log_file = paths.cache_dir.join("mangowm.log");
    let Ok(content) = fs::read_to_string(&log_file) else {
        return String::new();
    };
    let tail: Vec<&str> = content.lines().rev().take(40).collect();
    if tail.is_empty() {
        return String::new();
    }
    let mut ordered = tail;
    ordered.reverse();
    format!("=== mangowm.log ===\n{}", ordered.join("\n"))
}
