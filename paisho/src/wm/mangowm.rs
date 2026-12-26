use std::fs;
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::Duration;

use crate::compositor::{
    RunningCompositor, pipe_and_drain, snapshot_wayland_sockets, wait_for_compositor_socket,
};
use crate::env::{Paths, config_home, find_in_path};
use crate::wm::WmKind;

fn is_executable_file(path: &Path) -> bool {
    fs::metadata(path)
        .map(|m| m.is_file() && (m.permissions().mode() & 0o111 != 0))
        .unwrap_or(false)
}

pub(crate) fn preflight_with(bin: Option<PathBuf>, cfg: &Path) -> (Option<PathBuf>, bool, String) {
    let Some(bin_path) = bin else {
        return (None, false, "mango binary not found in PATH".to_string());
    };
    if !is_executable_file(&bin_path) {
        return (
            None,
            false,
            format!("mango binary is not executable: {}", bin_path.display()),
        );
    }
    if !cfg.exists() {
        return (
            Some(bin_path),
            false,
            format!("MangoWM config not found: {}", cfg.display()),
        );
    }
    let meta = match fs::metadata(cfg) {
        Ok(m) => m,
        Err(e) => {
            return (
                Some(bin_path),
                false,
                format!("Failed to stat {}: {e}", cfg.display()),
            );
        }
    };
    if !meta.is_file() {
        return (
            Some(bin_path),
            false,
            format!("MangoWM config is not a regular file: {}", cfg.display()),
        );
    }
    if let Err(e) = fs::read_to_string(cfg) {
        return (
            Some(bin_path),
            false,
            format!("Failed to read {}: {e}", cfg.display()),
        );
    }
    (Some(bin_path), true, String::new())
}

pub fn preflight(_paths: &Paths) -> (Option<PathBuf>, bool, String) {
    let bin = find_in_path("mango");
    let cfg = config_home().join("mango/config.conf");
    preflight_with(bin, &cfg)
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

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn temp_dir(name: &str) -> PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        let dir = std::env::temp_dir().join(format!(
            "paisho-mango-test-{name}-{}-{nanos}",
            std::process::id()
        ));
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn test_preflight_checks_binary_exec_and_config_readable() {
        let dir = temp_dir("preflight");
        let bin = dir.join("mango");
        let cfg = dir.join("config.conf");

        // Missing binary
        let (b, ok, err) = preflight_with(None, &cfg);
        assert!(b.is_none() && !ok && err.contains("not found"));

        // Non-executable binary
        fs::write(&bin, "#!/bin/sh\n").unwrap();
        fs::set_permissions(&bin, fs::Permissions::from_mode(0o644)).unwrap();
        let (b, ok, err) = preflight_with(Some(bin.clone()), &cfg);
        assert!(b.is_none() && !ok && err.contains("not executable"));

        // Executable binary, missing config
        fs::set_permissions(&bin, fs::Permissions::from_mode(0o755)).unwrap();
        let (b, ok, err) = preflight_with(Some(bin.clone()), &cfg);
        assert!(b.is_some() && !ok && err.contains("config not found"));

        // Directory instead of regular file
        fs::create_dir_all(&cfg).unwrap();
        let (b, ok, err) = preflight_with(Some(bin.clone()), &cfg);
        assert!(b.is_some() && !ok && err.contains("not a regular file"));
        fs::remove_dir(&cfg).unwrap();

        // Valid binary + readable config
        fs::write(&cfg, "monitor=*\n").unwrap();
        let (b, ok, err) = preflight_with(Some(bin.clone()), &cfg);
        assert!(b.is_some() && ok && err.is_empty());

        let _ = fs::remove_dir_all(&dir);
    }
}
