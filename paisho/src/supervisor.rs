use std::env;
use std::fs;
use std::os::unix::fs::MetadataExt;
use std::os::unix::process::ExitStatusExt;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, ExitStatus, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::thread;
use std::time::{Duration, Instant};

use crate::compositor::{
    LogBuffer, RunningCompositor, pipe_and_drain, start_builtin_blackspace_compositor,
};
use crate::env::{
    IncidentReport, Paths, incident_path, iso_timestamp, run_preflight, write_incident,
};
use crate::rollback::{
    cleanup_rollback_worktree, current_head_short, pick_rollback_target, prepare_rollback_worktree,
    save_last_good_commit,
};
use crate::wm::{WmKind, parse_wm_id};

pub const EXIT_RETRY_NORMAL: i32 = 42;

const SIGHUP: i32 = 1;
const SIGINT: i32 = 2;
const SIGTERM: i32 = 15;
const BACKOFF_BASE_MS: u64 = 500;
const BACKOFF_MAX_MS: u64 = 4000;
const HEALTHY_RESET_SECS: u64 = 30;

static SHUTDOWN_REQUESTED: AtomicBool = AtomicBool::new(false);

#[repr(C)]
struct SigAction {
    sa_handler: usize,
    sa_mask: [u64; 16],
    sa_flags: i32,
    sa_restorer: usize,
}

unsafe extern "C" {
    fn sigaction(signum: i32, act: *const SigAction, oldact: *mut SigAction) -> i32;
}

extern "C" fn handle_shutdown_signal(_sig: i32) {
    SHUTDOWN_REQUESTED.store(true, Ordering::SeqCst);
}

fn install_shutdown_handler() {
    SHUTDOWN_REQUESTED.store(false, Ordering::SeqCst);
    let act = SigAction {
        sa_handler: handle_shutdown_signal as *const () as usize,
        sa_mask: [0u64; 16],
        sa_flags: 0, // No SA_RESTART so blocking syscalls wake cleanly
        sa_restorer: 0,
    };
    unsafe {
        let _ = sigaction(SIGTERM, &act, std::ptr::null_mut());
        let _ = sigaction(SIGINT, &act, std::ptr::null_mut());
        let _ = sigaction(SIGHUP, &act, std::ptr::null_mut());
    }
}

fn shutdown_requested() -> bool {
    SHUTDOWN_REQUESTED.load(Ordering::SeqCst)
}

fn sleep_or_shutdown(dur: Duration) -> bool {
    let deadline = Instant::now() + dur;
    while Instant::now() < deadline {
        if shutdown_requested() {
            return true;
        }
        let rem = deadline.saturating_duration_since(Instant::now());
        thread::sleep(rem.min(Duration::from_millis(100)));
    }
    shutdown_requested()
}

fn terminate_child(child: &mut Child) {
    let _ = child.kill();
    let _ = child.wait();
}

#[derive(Debug, Default)]
struct CrashBackoff {
    failures: u32,
}

impl CrashBackoff {
    fn new() -> Self {
        Self { failures: 0 }
    }

    fn record_failure(&mut self) -> Duration {
        let shift = self.failures.min(4);
        let ms = (BACKOFF_BASE_MS.saturating_mul(1u64 << shift)).min(BACKOFF_MAX_MS);
        self.failures = self.failures.saturating_add(1);
        Duration::from_millis(ms)
    }

    fn maybe_reset_after(&mut self, uptime: Duration) {
        if uptime >= Duration::from_secs(HEALTHY_RESET_SECS) {
            self.failures = 0;
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ExitKind {
    Clean,
    Failed(String),
}

pub fn classify_exit(status: ExitStatus) -> ExitKind {
    if status.success() {
        return ExitKind::Clean;
    }
    if let Some(sig) = status.signal() {
        return ExitKind::Failed(format!("terminated by signal {sig}"));
    }
    match status.code() {
        Some(code) => ExitKind::Failed(format!("exited with exit code {code}")),
        None => ExitKind::Failed("terminated unexpectedly".to_string()),
    }
}

pub fn has_fatal_qs_error(log: &str) -> bool {
    for needle in [
        "Could not open config",
        "Failed to load configuration",
        "Failed to load",
        "Failed to create root",
        "FATAL:",
    ] {
        if log.contains(needle) {
            return true;
        }
    }
    false
}

pub fn check_shell_ipc_ready(
    qs_bin: &Path,
    shell_dir: &Path,
    wayland_display: &str,
    hypr_sig: Option<&str>,
) -> bool {
    let mut cmd = Command::new(qs_bin);
    cmd.args(["ipc", "-p"])
        .arg(shell_dir)
        .arg("show")
        .env("WAYLAND_DISPLAY", wayland_display);
    if let Some(sig) = hypr_sig {
        cmd.env("HYPRLAND_INSTANCE_SIGNATURE", sig);
    }
    let Ok(out) = cmd.output() else {
        return false;
    };
    out.status.success() && String::from_utf8_lossy(&out.stdout).contains("target paithosh")
}

struct RunningShell {
    child: Child,
    logs: LogBuffer,
}

const SESSION_ENV_KEYS: &[&str] = &[
    "DISPLAY",
    "QT_IM_MODULE",
    "XMODIFIERS",
    "SDL_IM_MODULE",
    "QT_QPA_PLATFORMTHEME",
    "HYPRCURSOR_THEME",
    "HYPRCURSOR_SIZE",
    "XCURSOR_THEME",
    "XCURSOR_SIZE",
    "XDPH_SHARE_PICKER",
    "MOZ_ENABLE_WAYLAND",
    "_JAVA_AWT_WM_NONREPARENTING",
    "XDG_BACKEND",
    "XDG_CURRENT_DESKTOP",
    "XDG_SESSION_DESKTOP",
    "PAISHO_COMPOSITOR",
];

pub fn parse_systemd_session_env(raw: &str) -> Vec<(String, String)> {
    let mut out = Vec::new();
    for line in raw.lines() {
        let Some((k, v)) = line.split_once('=') else {
            continue;
        };
        if v.is_empty() || !SESSION_ENV_KEYS.contains(&k) {
            continue;
        }
        out.push((k.to_string(), v.to_string()));
    }
    out
}

fn read_systemd_user_env() -> Vec<(String, String)> {
    let Ok(out) = Command::new("systemctl")
        .args(["--user", "show-environment"])
        .output()
    else {
        return Vec::new();
    };
    if !out.status.success() {
        return Vec::new();
    }
    parse_systemd_session_env(&String::from_utf8_lossy(&out.stdout))
}

fn detect_user_x11_display() -> Option<String> {
    let uid = fs::metadata("/proc/self").ok()?.uid();
    let mut candidates: Vec<u32> = Vec::new();
    for entry in fs::read_dir("/tmp/.X11-unix").ok()?.flatten() {
        let Ok(meta) = entry.metadata() else {
            continue;
        };
        if meta.uid() != uid {
            continue;
        }
        let name = entry.file_name();
        let Some(s) = name.to_str() else { continue };
        if let Some(rest) = s.strip_prefix('X')
            && let Ok(num) = rest.parse::<u32>()
        {
            candidates.push(num);
        }
    }
    candidates.sort_unstable();
    candidates.last().map(|n| format!(":{n}"))
}

fn collect_session_env(hypr_sig: Option<&str>, wait_for_display: Duration) -> Vec<(String, String)> {
    let deadline = Instant::now() + wait_for_display;
    let mut pairs = read_systemd_user_env();

    if hypr_sig.is_some() {
        while !pairs.iter().any(|(k, _)| k == "DISPLAY") && Instant::now() < deadline {
            thread::sleep(Duration::from_millis(150));
            pairs = read_systemd_user_env();
        }
    }

    if !pairs.iter().any(|(k, _)| k == "DISPLAY") {
        if let Ok(d) = env::var("DISPLAY")
            && !d.is_empty()
        {
            pairs.push(("DISPLAY".to_string(), d));
        } else if let Some(d) = detect_user_x11_display() {
            pairs.push(("DISPLAY".to_string(), d));
        }
    }

    pairs
}

fn launch_and_verify_shell(
    qs_bin: &Path,
    shell_dir: &Path,
    repo_root: &Path,
    wayland_display: &str,
    hypr_sig: Option<&str>,
    wm_kind: Option<WmKind>,
    log_file: &Path,
) -> Result<RunningShell, String> {
    let session_env = collect_session_env(hypr_sig, Duration::from_secs(4));
    let mut cmd = Command::new(qs_bin);
    for (k, v) in &session_env {
        cmd.env(k, v);
    }
    cmd.arg("-p")
        .arg(shell_dir)
        .env("QS_NO_RELOAD_POPUP", "1")
        .env("NO_COLOR", "1")
        .env("PAISHO_MANAGED", "1")
        .env("PAISHO_SUSPEND_PROTOCOL", "1")
        .env("PAISHO_REPO_ROOT", repo_root)
        .env("WAYLAND_DISPLAY", wayland_display)
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    if let Some(wm) = wm_kind {
        cmd.env("PAISHO_COMPOSITOR", wm.id())
            .env("XDG_CURRENT_DESKTOP", wm.xdg_current_desktop())
            .env("XDG_SESSION_DESKTOP", wm.xdg_session_desktop());
    }
    if let Some(sig) = hypr_sig {
        cmd.env("HYPRLAND_INSTANCE_SIGNATURE", sig);
    }

    let mut child = cmd
        .spawn()
        .map_err(|e| format!("Failed to spawn Quickshell: {e}"))?;
    let logs = pipe_and_drain(&mut child, Some(log_file));

    let started = Instant::now();
    let timeout = Duration::from_secs(6);
    while started.elapsed() < timeout {
        if let Ok(Some(status)) = child.try_wait() {
            let reason = match classify_exit(status) {
                ExitKind::Clean => "exited immediately (code 0) without registering IPC".to_string(),
                ExitKind::Failed(r) => r,
            };
            let snap = logs.snapshot();
            return Err(format!("Quickshell {reason}\n{}", snap.trim()));
        }

        if check_shell_ipc_ready(qs_bin, shell_dir, wayland_display, hypr_sig) {
            return Ok(RunningShell { child, logs });
        }

        let snap = logs.snapshot();
        if started.elapsed() >= Duration::from_millis(1500) && has_fatal_qs_error(&snap) {
            let _ = child.kill();
            let _ = child.wait();
            return Err(format!("Quickshell QML load error\n{}", snap.trim()));
        }

        thread::sleep(Duration::from_millis(200));
    }

    let _ = child.kill();
    let _ = child.wait();
    let snap = logs.snapshot();
    Err(format!(
        "Quickshell timed out waiting for 'target paithosh' IPC\n{}",
        snap.trim()
    ))
}

fn retry_marker_path(paths: &Paths) -> PathBuf {
    paths.cache_dir.join("retry-requested")
}

fn clear_retry_marker(paths: &Paths) {
    let _ = fs::remove_file(retry_marker_path(paths));
}

fn take_retry_marker(paths: &Paths) -> bool {
    let marker = retry_marker_path(paths);
    if marker.exists() {
        let _ = fs::remove_file(&marker);
        return true;
    }
    false
}

fn suspend_sentinel_path(paths: &Paths) -> PathBuf {
    paths.runtime_dir.join("paithosh-shell-suspended")
}

fn is_pid_alive_non_zombie(pid: u32) -> bool {
    let Ok(stat) = fs::read_to_string(format!("/proc/{pid}/stat")) else {
        return false;
    };
    let Some(pos) = stat.rfind(')') else {
        return false;
    };
    let rest = stat[pos + 1..].trim_start();
    !matches!(rest.chars().next(), Some('Z' | 'X') | None)
}

fn is_shell_suspended(paths: &Paths) -> bool {
    let sentinel = suspend_sentinel_path(paths);
    let Ok(raw) = fs::read_to_string(&sentinel) else {
        return false;
    };
    if let Ok(pid) = raw.trim().parse::<u32>()
        && pid > 0
        && is_pid_alive_non_zombie(pid)
    {
        return true;
    }
    let _ = fs::remove_file(&sentinel);
    false
}

fn spawn_blackspace(
    qs_bin: &Path,
    paths: &Paths,
    mode: &str,
    incident_file: &Path,
    wayland_display: &str,
    hypr_sig: Option<&str>,
    wm_kind: Option<WmKind>,
) -> std::io::Result<Child> {
    let mut cmd = Command::new(qs_bin);
    cmd.arg("-p")
        .arg(&paths.blackspace_dir)
        .env("PAISHO_MODE", mode)
        .env("PAISHO_INCIDENT_FILE", incident_file)
        .env("PAISHO_CACHE_DIR", &paths.cache_dir)
        .env("PAISHO_REPO_ROOT", &paths.repo_root)
        .env("QS_NO_RELOAD_POPUP", "1")
        .env("QS_DISABLE_FILE_WATCHER", "1")
        .env("WAYLAND_DISPLAY", wayland_display);
    if let Some(wm) = wm_kind {
        cmd.env("PAISHO_COMPOSITOR", wm.id())
            .env("XDG_CURRENT_DESKTOP", wm.xdg_current_desktop())
            .env("XDG_SESSION_DESKTOP", wm.xdg_session_desktop());
    }
    if let Some(sig) = hypr_sig {
        cmd.env("HYPRLAND_INSTANCE_SIGNATURE", sig);
    }
    if mode != "preview" {
        crate::audio::enter_blackspace_audio_async(&paths.cache_dir);
    }
    cmd.spawn()
}

fn tty_emergency_shell(incident_file: Option<&Path>, title: &str, detail: &str) -> i32 {
    eprintln!("\n============================================================");
    eprintln!("  PAISHO — BLACKSPACE TTY EMERGENCY RECOVERY");
    eprintln!("============================================================");
    eprintln!("  {title}");
    if !detail.trim().is_empty() {
        eprintln!("\n{detail}");
    }
    if let Some(p) = incident_file {
        eprintln!("\n  Incident report: {}", p.display());
    }
    eprintln!("  Opening emergency shell. Type 'exit' to leave.");
    eprintln!("============================================================\n");

    let shell = env::var("SHELL")
        .ok()
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "/bin/bash".to_string());
    match Command::new(shell).status() {
        Ok(s) => s.code().unwrap_or(1),
        Err(_) => 1,
    }
}

fn run_blackspace_on_builtin_compositor(
    paths: &Paths,
    qs_bin: &Path,
    inc_path: &Path,
    force_winit: bool,
) -> Result<bool, String> {
    let mut comp = start_builtin_blackspace_compositor(paths, force_winit)?;
    let mut bs_child = match spawn_blackspace(
        qs_bin,
        paths,
        "fallback",
        inc_path,
        &comp.wayland_display,
        None,
        None,
    ) {
        Ok(c) => c,
        Err(e) => {
            comp.stop();
            return Err(format!("Failed to spawn Blackspace Quickshell: {e}"));
        }
    };

    loop {
        if shutdown_requested() {
            terminate_child(&mut bs_child);
            comp.stop();
            return Ok(false);
        }
        if let Ok(Some(_)) = bs_child.try_wait() {
            comp.stop();
            break;
        }
        if let Ok(Some(_)) = comp.child.try_wait() {
            terminate_child(&mut bs_child);
            break;
        }
        thread::sleep(Duration::from_millis(120));
    }

    Ok(take_retry_marker(paths))
}

fn enter_blackspace_with_temp_display(
    paths: &Paths,
    qs_bin: &Path,
    mut report: IncidentReport,
) -> bool {
    report.compositor = "paisho-compositor (Smithay)".to_string();
    let inc_path = write_incident(paths, &report).unwrap_or_else(|_| incident_path(paths));
    clear_retry_marker(paths);

    match run_blackspace_on_builtin_compositor(paths, qs_bin, &inc_path, false) {
        Ok(retry) => retry,
        Err(builtin_err) => {
            report.log = format!(
                "{}\n\nBuilt-in Blackspace compositor error:\n{builtin_err}",
                report.log
            );
            let final_inc = write_incident(paths, &report).ok().or(Some(inc_path));
            tty_emergency_shell(final_inc.as_deref(), &report.title, &report.log);
            false
        }
    }
}

enum ShellRecoveryOutcome {
    Running {
        shell: Option<RunningShell>,
        notice: Option<Child>,
    },
    RetryNormal,
    CompositorExited(ExitKind),
}

fn recover_shell_on_compositor(
    paths: &Paths,
    qs_bin: &Path,
    wayland_display: &str,
    hypr_sig: Option<&str>,
    wm_kind: Option<WmKind>,
    compositor_name: &str,
    comp_child: Option<&mut Child>,
    head_err: String,
) -> ShellRecoveryOutcome {
    let failed_ref = current_head_short(&paths.repo_root).unwrap_or_else(|| "HEAD".to_string());
    let mut combined_log = format!("=== Failed shell ({failed_ref}) ===\n{head_err}");

    if let Some(target) = pick_rollback_target(paths) {
        match prepare_rollback_worktree(paths, &target) {
            Ok(wt_shell_dir) => {
                let wt_log = paths.cache_dir.join("shell-rollback.log");
                match launch_and_verify_shell(
                    qs_bin,
                    &wt_shell_dir,
                    &paths.repo_root,
                    wayland_display,
                    hypr_sig,
                    wm_kind,
                    &wt_log,
                ) {
                    Ok(shell) => {
                        let report = IncidentReport {
                            kind: "shell_rollback".to_string(),
                            title: format!("Paithosh rolled back to {}", target.label),
                            summary: format!(
                                "Current shell ({failed_ref}) failed to start. Running fallback commit {} in an isolated worktree.",
                                target.short_hash
                            ),
                            failed_ref,
                            rollback_ref: target.label.clone(),
                            compositor: compositor_name.to_string(),
                            timestamp: iso_timestamp(),
                            log: combined_log,
                        };
                        let notice = write_incident(paths, &report).ok().and_then(|inc| {
                            spawn_blackspace(
                                qs_bin,
                                paths,
                                "notice",
                                &inc,
                                wayland_display,
                                hypr_sig,
                                wm_kind,
                            )
                            .ok()
                        });
                        return ShellRecoveryOutcome::Running {
                            shell: Some(shell),
                            notice,
                        };
                    }
                    Err(wt_err) => {
                        combined_log.push_str(&format!(
                            "\n\n=== Rollback target ({}) also failed ===\n{}",
                            target.label, wt_err
                        ));
                    }
                }
            }
            Err(e) => {
                combined_log.push_str(&format!(
                    "\n\n=== Rollback worktree setup failed ({}) ===\n{e}",
                    target.label
                ));
            }
        }
    } else {
        combined_log.push_str("\n\n=== No earlier commit or release tag available for rollback ===");
    }

    let report = IncidentReport {
        kind: "shell_failed_blackspace".to_string(),
        title: "Paithosh shell failed — entered Blackspace".to_string(),
        summary: "Main shell and rollback fallback could not start. Running minimal Blackspace recovery shell.".to_string(),
        failed_ref,
        rollback_ref: "Blackspace".to_string(),
        compositor: compositor_name.to_string(),
        timestamp: iso_timestamp(),
        log: combined_log,
    };
    let inc = write_incident(paths, &report).unwrap_or_else(|_| incident_path(paths));
    clear_retry_marker(paths);

    let Ok(mut bs_child) = spawn_blackspace(
        qs_bin,
        paths,
        "fallback",
        &inc,
        wayland_display,
        hypr_sig,
        wm_kind,
    ) else {
        return ShellRecoveryOutcome::CompositorExited(ExitKind::Failed(
            "Failed to spawn Blackspace on compositor".to_string(),
        ));
    };

    let mut comp_opt = comp_child;
    loop {
        if shutdown_requested() {
            terminate_child(&mut bs_child);
            return ShellRecoveryOutcome::CompositorExited(ExitKind::Clean);
        }
        if let Some(ref mut h) = comp_opt
            && let Ok(Some(status)) = h.try_wait()
        {
            terminate_child(&mut bs_child);
            return ShellRecoveryOutcome::CompositorExited(classify_exit(status));
        }
        if let Ok(Some(_)) = bs_child.try_wait() {
            if take_retry_marker(paths) {
                return ShellRecoveryOutcome::RetryNormal;
            }
            // User closed Blackspace without requesting retry; exit cleanly instead of idling on a blank compositor.
            return ShellRecoveryOutcome::CompositorExited(ExitKind::Clean);
        }
        thread::sleep(Duration::from_millis(150));
    }
}

fn check_shell_replaced(
    qs_bin: &Path,
    shell_dir: &Path,
    wayland_display: &str,
    hypr_sig: Option<&str>,
) -> bool {
    let deadline = Instant::now() + Duration::from_secs(2);
    while Instant::now() < deadline {
        if check_shell_ipc_ready(qs_bin, shell_dir, wayland_display, hypr_sig) {
            return true;
        }
        thread::sleep(Duration::from_millis(250));
    }
    false
}

enum SessionLoopOutcome {
    Active {
        shell: Option<RunningShell>,
        notice: Option<Child>,
    },
    RetrySession,
    Exit(i32),
}

fn handle_compositor_crash(
    paths: &Paths,
    qs_bin: &Path,
    comp: &RunningCompositor,
    reason: &str,
    summary: &str,
) -> bool {
    let crash_extra = comp
        .wm_kind
        .map(|wm| wm.collect_crash_log(paths, comp))
        .unwrap_or_default();
    let kind = comp
        .wm_kind
        .map(|wm| format!("{}_crash", wm.id()))
        .unwrap_or_else(|| "compositor_crash".to_string());
    let report = IncidentReport {
        kind,
        title: format!("{} crashed ({reason})", comp.name),
        summary: summary.to_string(),
        failed_ref: current_head_short(&paths.repo_root).unwrap_or_else(|| "HEAD".to_string()),
        rollback_ref: "Blackspace".to_string(),
        compositor: "Temp Wayland".to_string(),
        timestamp: iso_timestamp(),
        log: if crash_extra.is_empty() {
            comp.logs.snapshot()
        } else {
            format!("{}\n\n{crash_extra}", comp.logs.snapshot())
        },
    };
    enter_blackspace_with_temp_display(paths, qs_bin, report)
}

fn ensure_shell_on_compositor(
    paths: &Paths,
    qs_bin: &Path,
    comp: &mut RunningCompositor,
    shell_log_path: &Path,
    backoff: &mut CrashBackoff,
    mut initial_failure: Option<String>,
) -> SessionLoopOutcome {
    loop {
        if shutdown_requested() {
            cleanup_rollback_worktree(paths);
            return SessionLoopOutcome::Exit(0);
        }
        let err = match initial_failure.take() {
            Some(e) => e,
            None => match launch_and_verify_shell(
                qs_bin,
                &paths.shell_dir,
                &paths.repo_root,
                &comp.wayland_display,
                comp.hypr_sig.as_deref(),
                comp.wm_kind,
                shell_log_path,
            ) {
                Ok(shell) => {
                    let _ = save_last_good_commit(paths);
                    cleanup_rollback_worktree(paths);
                    return SessionLoopOutcome::Active {
                        shell: Some(shell),
                        notice: None,
                    };
                }
                Err(e) => e,
            },
        };

        match recover_shell_on_compositor(
            paths,
            qs_bin,
            &comp.wayland_display,
            comp.hypr_sig.as_deref(),
            comp.wm_kind,
            &comp.name,
            Some(&mut comp.child),
            err,
        ) {
            ShellRecoveryOutcome::Running { shell, notice } => {
                return SessionLoopOutcome::Active { shell, notice };
            }
            ShellRecoveryOutcome::RetryNormal => {
                let delay = backoff.record_failure();
                if sleep_or_shutdown(delay) {
                    cleanup_rollback_worktree(paths);
                    return SessionLoopOutcome::Exit(0);
                }
                continue;
            }
            ShellRecoveryOutcome::CompositorExited(ExitKind::Clean) => {
                cleanup_rollback_worktree(paths);
                return SessionLoopOutcome::Exit(0);
            }
            ShellRecoveryOutcome::CompositorExited(ExitKind::Failed(reason)) => {
                let msg = format!("{} exited unexpectedly while running.", comp.name);
                if handle_compositor_crash(paths, qs_bin, comp, &reason, &msg) {
                    return SessionLoopOutcome::RetrySession;
                }
                return SessionLoopOutcome::Exit(1);
            }
        }
    }
}

pub fn run_session(paths: &Paths, wm_override: Option<WmKind>) -> i32 {
    install_shutdown_handler();
    let mut session_backoff = CrashBackoff::new();
    loop {
        if shutdown_requested() {
            cleanup_rollback_worktree(paths);
            return 0;
        }
        let preflight = run_preflight(paths, wm_override, true);
        if !preflight.runtime_ok {
            return tty_emergency_shell(
                None,
                "Runtime directory is missing or not writable",
                &format!("XDG_RUNTIME_DIR: {}", paths.runtime_dir.display()),
            );
        }
        let Some(qs_bin) = preflight.qs_bin.clone() else {
            return tty_emergency_shell(
                None,
                "Quickshell (qs) not found in PATH",
                "Install Quickshell and re-run paisho.",
            );
        };

        let wm_kind = preflight.wm_kind;
        if preflight.wm_bin.is_none() || !preflight.wm_config_ok {
            let skip_safe = preflight.wm_bin.is_none();
            let report = IncidentReport {
                kind: format!("{}_preflight_failed", wm_kind.id()),
                title: if skip_safe {
                    format!("{} binary not found", wm_kind.display_name())
                } else {
                    format!("{} configuration error detected", wm_kind.display_name())
                },
                summary: "Pre-flight check failed before session startup. Entered Blackspace on a temporary Wayland display.".to_string(),
                failed_ref: current_head_short(&paths.repo_root).unwrap_or_else(|| "HEAD".to_string()),
                rollback_ref: "Blackspace".to_string(),
                compositor: "Temp Wayland".to_string(),
                timestamp: iso_timestamp(),
                log: preflight.wm_config_err,
            };
            if enter_blackspace_with_temp_display(paths, &qs_bin, report) {
                if sleep_or_shutdown(session_backoff.record_failure()) {
                    cleanup_rollback_worktree(paths);
                    return 0;
                }
                continue;
            }
            return 1;
        }

        let mut comp = match wm_kind.start(paths) {
            Ok(c) => c,
            Err(err) => {
                let report = IncidentReport {
                    kind: format!("{}_boot_failed", wm_kind.id()),
                    title: format!("{} failed to start", wm_kind.display_name()),
                    summary: format!(
                        "{} exited or timed out before opening a Wayland display.",
                        wm_kind.display_name()
                    ),
                    failed_ref: current_head_short(&paths.repo_root).unwrap_or_else(|| "HEAD".to_string()),
                    rollback_ref: "Blackspace".to_string(),
                    compositor: "Temp Wayland".to_string(),
                    timestamp: iso_timestamp(),
                    log: err,
                };
                if enter_blackspace_with_temp_display(paths, &qs_bin, report) {
                    if sleep_or_shutdown(session_backoff.record_failure()) {
                        cleanup_rollback_worktree(paths);
                        return 0;
                    }
                    continue;
                }
                return 1;
            }
        };

        let session_started = Instant::now();
        let mut shell_backoff = CrashBackoff::new();
        let shell_log_path = paths.cache_dir.join("shell.log");
        let (mut active_shell, mut notice_child) = match ensure_shell_on_compositor(
            paths,
            &qs_bin,
            &mut comp,
            &shell_log_path,
            &mut shell_backoff,
            None,
        ) {
            SessionLoopOutcome::Active { shell, notice } => (shell, notice),
            SessionLoopOutcome::RetrySession => {
                comp.stop();
                session_backoff.maybe_reset_after(session_started.elapsed());
                if sleep_or_shutdown(session_backoff.record_failure()) {
                    cleanup_rollback_worktree(paths);
                    return 0;
                }
                continue;
            }
            SessionLoopOutcome::Exit(code) => {
                comp.stop();
                cleanup_rollback_worktree(paths);
                return code;
            }
        };
        let mut shell_started = Instant::now();
        let mut shell_replaced = false;
        let mut shell_suspended = false;

        // Runtime supervision loop
        let mut last_ipc_check = Instant::now();
        loop {
            if shutdown_requested() {
                if let Some(mut s) = active_shell.take() {
                    terminate_child(&mut s.child);
                }
                if let Some(mut n) = notice_child.take() {
                    terminate_child(&mut n);
                }
                comp.stop();
                cleanup_rollback_worktree(paths);
                return 0;
            }
            if let Ok(Some(status)) = comp.child.try_wait() {
                if let Some(mut s) = active_shell.take() {
                    terminate_child(&mut s.child);
                }
                if let Some(mut n) = notice_child.take() {
                    terminate_child(&mut n);
                }
                match classify_exit(status) {
                    ExitKind::Clean => {
                        cleanup_rollback_worktree(paths);
                        return 0;
                    }
                    ExitKind::Failed(reason) => {
                        session_backoff.maybe_reset_after(session_started.elapsed());
                        let summary = format!(
                            "{} crashed during your session. Entered Blackspace on a temporary Wayland display.",
                            comp.name
                        );
                        if handle_compositor_crash(paths, &qs_bin, &comp, &reason, &summary) {
                            if sleep_or_shutdown(session_backoff.record_failure()) {
                                cleanup_rollback_worktree(paths);
                                return 0;
                            }
                            break; // outer loop restarts full session
                        }
                        return 1;
                    }
                }
            }

            if let Some(ref mut s) = active_shell {
                if let Ok(Some(status)) = s.child.try_wait() {
                    if is_shell_suspended(paths) {
                        active_shell = None;
                        shell_replaced = false;
                        shell_suspended = true;
                        continue;
                    }
                    if check_shell_replaced(
                        &qs_bin,
                        &paths.shell_dir,
                        &comp.wayland_display,
                        comp.hypr_sig.as_deref(),
                    ) {
                        active_shell = None;
                        shell_replaced = true;
                        last_ipc_check = Instant::now();
                        continue;
                    }
                    let err_msg = match classify_exit(status) {
                        ExitKind::Clean => format!(
                            "Quickshell exited unexpectedly (code 0)\n{}",
                            s.logs.snapshot()
                        ),
                        ExitKind::Failed(reason) => {
                            format!("Quickshell crashed ({reason})\n{}", s.logs.snapshot())
                        }
                    };
                    if let Some(mut n) = notice_child.take() {
                        terminate_child(&mut n);
                    }
                    shell_backoff.maybe_reset_after(shell_started.elapsed());
                    if sleep_or_shutdown(shell_backoff.record_failure()) {
                        comp.stop();
                        cleanup_rollback_worktree(paths);
                        return 0;
                    }
                    match ensure_shell_on_compositor(
                        paths,
                        &qs_bin,
                        &mut comp,
                        &shell_log_path,
                        &mut shell_backoff,
                        Some(err_msg),
                    ) {
                        SessionLoopOutcome::Active { shell, notice } => {
                            active_shell = shell;
                            notice_child = notice;
                            shell_started = Instant::now();
                            shell_replaced = false;
                        }
                        SessionLoopOutcome::RetrySession => {
                            comp.stop();
                            break;
                        }
                        SessionLoopOutcome::Exit(code) => {
                            comp.stop();
                            cleanup_rollback_worktree(paths);
                            return code;
                        }
                    }
                }
            } else if shell_replaced && last_ipc_check.elapsed() >= Duration::from_secs(2) {
                last_ipc_check = Instant::now();
                if !check_shell_ipc_ready(
                    &qs_bin,
                    &paths.shell_dir,
                    &comp.wayland_display,
                    comp.hypr_sig.as_deref(),
                ) {
                    shell_replaced = false;
                    if is_shell_suspended(paths) {
                        shell_suspended = true;
                        continue;
                    }
                    if let Some(mut n) = notice_child.take() {
                        terminate_child(&mut n);
                    }
                    shell_backoff.maybe_reset_after(shell_started.elapsed());
                    if sleep_or_shutdown(shell_backoff.record_failure()) {
                        comp.stop();
                        cleanup_rollback_worktree(paths);
                        return 0;
                    }
                    match ensure_shell_on_compositor(
                        paths,
                        &qs_bin,
                        &mut comp,
                        &shell_log_path,
                        &mut shell_backoff,
                        Some("Replaced Quickshell instance disappeared".to_string()),
                    ) {
                        SessionLoopOutcome::Active { shell, notice } => {
                            active_shell = shell;
                            notice_child = notice;
                            shell_started = Instant::now();
                        }
                        SessionLoopOutcome::RetrySession => {
                            comp.stop();
                            break;
                        }
                        SessionLoopOutcome::Exit(code) => {
                            comp.stop();
                            cleanup_rollback_worktree(paths);
                            return code;
                        }
                    }
                }
            } else if shell_suspended && !is_shell_suspended(paths) {
                shell_suspended = false;
                if check_shell_ipc_ready(
                    &qs_bin,
                    &paths.shell_dir,
                    &comp.wayland_display,
                    comp.hypr_sig.as_deref(),
                ) {
                    shell_replaced = true;
                    last_ipc_check = Instant::now();
                } else {
                    if let Some(mut n) = notice_child.take() {
                        terminate_child(&mut n);
                    }
                    match ensure_shell_on_compositor(
                        paths,
                        &qs_bin,
                        &mut comp,
                        &shell_log_path,
                        &mut shell_backoff,
                        None,
                    ) {
                        SessionLoopOutcome::Active { shell, notice } => {
                            active_shell = shell;
                            notice_child = notice;
                            shell_started = Instant::now();
                            shell_replaced = false;
                        }
                        SessionLoopOutcome::RetrySession => {
                            comp.stop();
                            break;
                        }
                        SessionLoopOutcome::Exit(code) => {
                            comp.stop();
                            cleanup_rollback_worktree(paths);
                            return code;
                        }
                    }
                }
            }

            if let Some(ref mut n) = notice_child
                && let Ok(Some(_)) = n.try_wait()
            {
                notice_child = None;
            }

            thread::sleep(Duration::from_millis(150));
        }
    }
}

pub fn run_shell_only(paths: &Paths) -> i32 {
    install_shutdown_handler();
    let preflight = run_preflight(paths, None, false);
    let Some(qs_bin) = preflight.qs_bin else {
        eprintln!("[paisho] Quickshell (qs) not found in PATH.");
        return 1;
    };
    let wayland_display = match env::var("WAYLAND_DISPLAY").ok().filter(|s| !s.is_empty()) {
        Some(d) => d,
        None => {
            eprintln!("[paisho] WAYLAND_DISPLAY is not set; cannot run shell-only mode.");
            return 1;
        }
    };
    let hypr_sig = env::var("HYPRLAND_INSTANCE_SIGNATURE")
        .ok()
        .filter(|s| !s.is_empty());
    let wm_kind = env::var("PAISHO_COMPOSITOR")
        .ok()
        .and_then(|s| parse_wm_id(&s))
        .or_else(|| {
            env::var("XDG_CURRENT_DESKTOP")
                .ok()
                .and_then(|d| {
                    let lower = d.to_ascii_lowercase();
                    if lower.contains("hyprland") {
                        Some(WmKind::Hyprland)
                    } else if lower.contains("mango") {
                        Some(WmKind::MangoWm)
                    } else {
                        None
                    }
                })
        });
    let comp_name = env::var("XDG_CURRENT_DESKTOP")
        .ok()
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "Wayland".to_string());
    let shell_log_path = paths.cache_dir.join("shell.log");
    let mut backoff = CrashBackoff::new();
    let mut notice_child: Option<Child> = None;

    loop {
        if shutdown_requested() {
            if let Some(mut n) = notice_child.take() {
                terminate_child(&mut n);
            }
            cleanup_rollback_worktree(paths);
            return 0;
        }
        let mut active_shell = match launch_and_verify_shell(
            &qs_bin,
            &paths.shell_dir,
            &paths.repo_root,
            &wayland_display,
            hypr_sig.as_deref(),
            wm_kind,
            &shell_log_path,
        ) {
            Ok(s) => {
                let _ = save_last_good_commit(paths);
                cleanup_rollback_worktree(paths);
                s
            }
            Err(err) => {
                match recover_shell_on_compositor(
                    paths,
                    &qs_bin,
                    &wayland_display,
                    hypr_sig.as_deref(),
                    wm_kind,
                    &comp_name,
                    None,
                    err,
                ) {
                    ShellRecoveryOutcome::Running {
                        shell: Some(s),
                        notice,
                    } => {
                        if let Some(mut prev) = notice_child.take() {
                            terminate_child(&mut prev);
                        }
                        notice_child = notice;
                        s
                    }
                    ShellRecoveryOutcome::Running {
                        shell: None,
                        notice,
                    } => {
                        if let Some(mut n) = notice {
                            terminate_child(&mut n);
                        }
                        if let Some(mut n) = notice_child.take() {
                            terminate_child(&mut n);
                        }
                        return 0;
                    }
                    ShellRecoveryOutcome::RetryNormal => {
                        if sleep_or_shutdown(backoff.record_failure()) {
                            if let Some(mut n) = notice_child.take() {
                                terminate_child(&mut n);
                            }
                            return 0;
                        }
                        continue;
                    }
                    ShellRecoveryOutcome::CompositorExited(ExitKind::Clean) => {
                        if let Some(mut n) = notice_child.take() {
                            terminate_child(&mut n);
                        }
                        return 0;
                    }
                    ShellRecoveryOutcome::CompositorExited(ExitKind::Failed(_)) => {
                        if let Some(mut n) = notice_child.take() {
                            terminate_child(&mut n);
                        }
                        return 1;
                    }
                }
            }
        };

        let shell_started = Instant::now();
        let status = loop {
            if shutdown_requested() {
                terminate_child(&mut active_shell.child);
                if let Some(mut n) = notice_child.take() {
                    terminate_child(&mut n);
                }
                cleanup_rollback_worktree(paths);
                return 0;
            }
            if let Some(ref mut n) = notice_child
                && let Ok(Some(_)) = n.try_wait()
            {
                notice_child = None;
            }
            match active_shell.child.try_wait() {
                Ok(Some(s)) => break s,
                Ok(None) => thread::sleep(Duration::from_millis(150)),
                Err(_) => {
                    if let Some(mut n) = notice_child.take() {
                        terminate_child(&mut n);
                    }
                    return 1;
                }
            }
        };

        if is_shell_suspended(paths) {
            while is_shell_suspended(paths) {
                if shutdown_requested() {
                    if let Some(mut n) = notice_child.take() {
                        terminate_child(&mut n);
                    }
                    cleanup_rollback_worktree(paths);
                    return 0;
                }
                if let Some(ref mut n) = notice_child
                    && let Ok(Some(_)) = n.try_wait()
                {
                    notice_child = None;
                }
                thread::sleep(Duration::from_millis(150));
            }
            continue;
        }

        match classify_exit(status) {
            ExitKind::Clean => {
                if let Some(mut n) = notice_child.take() {
                    terminate_child(&mut n);
                }
                return 0;
            }
            ExitKind::Failed(reason) => {
                backoff.maybe_reset_after(shell_started.elapsed());
                if let Some(mut n) = notice_child.take() {
                    terminate_child(&mut n);
                }
                let err_msg = format!(
                    "Quickshell crashed ({reason})\n{}",
                    active_shell.logs.snapshot()
                );
                match recover_shell_on_compositor(
                    paths,
                    &qs_bin,
                    &wayland_display,
                    hypr_sig.as_deref(),
                    wm_kind,
                    &comp_name,
                    None,
                    err_msg,
                ) {
                    ShellRecoveryOutcome::Running {
                        shell: Some(mut rolled),
                        notice,
                    } => {
                        let mut rolled_notice = notice;
                        loop {
                            if shutdown_requested() {
                                terminate_child(&mut rolled.child);
                                if let Some(mut n) = rolled_notice.take() {
                                    terminate_child(&mut n);
                                }
                                cleanup_rollback_worktree(paths);
                                return 0;
                            }
                            if let Some(ref mut n) = rolled_notice
                                && let Ok(Some(_)) = n.try_wait()
                            {
                                rolled_notice = None;
                            }
                            match rolled.child.try_wait() {
                                Ok(Some(_)) | Err(_) => break,
                                Ok(None) => thread::sleep(Duration::from_millis(150)),
                            }
                        }
                        if let Some(mut n) = rolled_notice.take() {
                            terminate_child(&mut n);
                        }
                        return 0;
                    }
                    ShellRecoveryOutcome::Running {
                        shell: None,
                        notice,
                    } => {
                        if let Some(mut n) = notice {
                            terminate_child(&mut n);
                        }
                        return 0;
                    }
                    ShellRecoveryOutcome::RetryNormal => {
                        if sleep_or_shutdown(backoff.record_failure()) {
                            return 0;
                        }
                        continue;
                    }
                    ShellRecoveryOutcome::CompositorExited(ExitKind::Clean) => return 0,
                    ShellRecoveryOutcome::CompositorExited(ExitKind::Failed(_)) => return 1,
                }
            }
        }
    }
}

pub fn run_blackspace_cli(paths: &Paths, mode: &str, incident_override: Option<&Path>) -> i32 {
    install_shutdown_handler();
    let preflight = run_preflight(paths, None, false);
    let Some(qs_bin) = preflight.qs_bin else {
        eprintln!("[paisho] Quickshell (qs) not found in PATH.");
        return 1;
    };
    let inc = incident_override
        .map(PathBuf::from)
        .unwrap_or_else(|| incident_path(paths));

    if mode == "compositor" {
        if preflight.blackspace_compositor_bin.is_none() {
            eprintln!(
                "[paisho] paisho-compositor binary not found (build paisho/compositor or install to PATH)."
            );
            return 1;
        }
        clear_retry_marker(paths);
        let has_outer_display = env::var_os("WAYLAND_DISPLAY")
            .filter(|v| !v.is_empty())
            .is_some()
            || env::var_os("DISPLAY").filter(|v| !v.is_empty()).is_some();
        return match run_blackspace_on_builtin_compositor(paths, &qs_bin, &inc, has_outer_display) {
            Ok(true) => EXIT_RETRY_NORMAL,
            Ok(false) => 0,
            Err(e) => {
                eprintln!("[paisho] Failed to start Blackspace compositor: {e}");
                1
            }
        };
    }

    if !preflight.blackspace_qml_ok {
        eprintln!(
            "[paisho] Missing Blackspace entrypoint at {}",
            paths.blackspace_dir.join("shell.qml").display()
        );
        return 1;
    }
    let wayland_display = env::var("WAYLAND_DISPLAY").unwrap_or_default();
    if wayland_display.is_empty() {
        eprintln!("[paisho] WAYLAND_DISPLAY is not set.");
        return 1;
    }
    let hypr_sig = env::var("HYPRLAND_INSTANCE_SIGNATURE")
        .ok()
        .filter(|s| !s.is_empty());

    clear_retry_marker(paths);
    match spawn_blackspace(
        &qs_bin,
        paths,
        mode,
        &inc,
        &wayland_display,
        hypr_sig.as_deref(),
        None,
    ) {
        Ok(mut child) => match child.wait() {
            Ok(status) => {
                if take_retry_marker(paths) {
                    EXIT_RETRY_NORMAL
                } else {
                    status.code().unwrap_or(0)
                }
            }
            Err(_) => 1,
        },
        Err(e) => {
            eprintln!("[paisho] Failed to start Blackspace: {e}");
            1
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::process::ExitStatus;

    #[test]
    fn test_classify_exit_zero_is_clean() {
        let status = ExitStatus::from_raw(0);
        assert_eq!(classify_exit(status), ExitKind::Clean);
    }

    #[test]
    fn test_classify_exit_nonzero_is_failed() {
        let status = ExitStatus::from_raw(1 << 8);
        assert_eq!(
            classify_exit(status),
            ExitKind::Failed("exited with exit code 1".to_string())
        );
    }

    #[test]
    fn test_classify_exit_signal_is_failed() {
        let status = ExitStatus::from_raw(11);
        assert_eq!(
            classify_exit(status),
            ExitKind::Failed("terminated by signal 11".to_string())
        );
    }

    #[test]
    fn test_detect_fatal_qs_log_patterns() {
        assert!(has_fatal_qs_error("Could not open config file at \"/bad\""));
        assert!(has_fatal_qs_error("WARN scene: Failed to load configuration"));
        assert!(has_fatal_qs_error("FATAL: QML root missing"));
        assert!(!has_fatal_qs_error("INFO: Quickshell initialized normally"));
        assert!(!has_fatal_qs_error("qt.qpa.wayland: harmless notice"));
    }

    #[test]
    fn test_parse_systemd_session_env_extracts_allowlisted_vars() {
        let sample = "\
HOME=/home/paithon
DISPLAY=:1
QT_IM_MODULE=fcitx
XMODIFIERS=@im=fcitx
SDL_IM_MODULE=fcitx
QT_QPA_PLATFORMTHEME=qt6ct
HYPRCURSOR_THEME=paithosh-wedge
EMPTY_VAR=
DISPLAY=
UNRELATED=foo=bar
";
        let parsed = parse_systemd_session_env(sample);
        assert_eq!(
            parsed,
            vec![
                ("DISPLAY".to_string(), ":1".to_string()),
                ("QT_IM_MODULE".to_string(), "fcitx".to_string()),
                ("XMODIFIERS".to_string(), "@im=fcitx".to_string()),
                ("SDL_IM_MODULE".to_string(), "fcitx".to_string()),
                ("QT_QPA_PLATFORMTHEME".to_string(), "qt6ct".to_string()),
                ("HYPRCURSOR_THEME".to_string(), "paithosh-wedge".to_string()),
            ]
        );
    }

    fn temp_supervisor_paths(name: &str) -> Paths {
        let nanos = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        let dir = env::temp_dir().join(format!("paisho-sup-test-{name}-{}-{nanos}", std::process::id()));
        fs::create_dir_all(&dir).unwrap();
        Paths {
            repo_root: dir.clone(),
            shell_dir: dir.join("shell"),
            blackspace_dir: dir.join("paisho/blackspace"),
            cache_dir: dir.join("cache"),
            runtime_dir: dir.join("runtime"),
        }
    }

    #[test]
    fn test_is_shell_suspended_missing_file() {
        let paths = temp_supervisor_paths("missing");
        fs::create_dir_all(&paths.runtime_dir).unwrap();
        assert!(!is_shell_suspended(&paths));
        let _ = fs::remove_dir_all(&paths.repo_root);
    }

    #[test]
    fn test_is_shell_suspended_live_pid() {
        let paths = temp_supervisor_paths("live");
        fs::create_dir_all(&paths.runtime_dir).unwrap();
        let sentinel = suspend_sentinel_path(&paths);
        fs::write(&sentinel, format!("{}\n", std::process::id())).unwrap();
        assert!(is_shell_suspended(&paths));
        assert!(sentinel.exists());
        let _ = fs::remove_dir_all(&paths.repo_root);
    }

    #[test]
    fn test_is_shell_suspended_dead_pid_cleans_stale_file() {
        let paths = temp_supervisor_paths("dead");
        fs::create_dir_all(&paths.runtime_dir).unwrap();
        let sentinel = suspend_sentinel_path(&paths);
        fs::write(&sentinel, "999999999\n").unwrap();
        assert!(!is_shell_suspended(&paths));
        assert!(!sentinel.exists());
        let _ = fs::remove_dir_all(&paths.repo_root);
    }

    #[test]
    fn test_crash_backoff_exponential_cap_and_healthy_reset() {
        let mut backoff = CrashBackoff::new();
        assert_eq!(backoff.record_failure(), Duration::from_millis(500));
        assert_eq!(backoff.record_failure(), Duration::from_millis(1000));
        assert_eq!(backoff.record_failure(), Duration::from_millis(2000));
        assert_eq!(backoff.record_failure(), Duration::from_millis(4000));
        assert_eq!(backoff.record_failure(), Duration::from_millis(4000));

        // Short uptime does not reset
        backoff.maybe_reset_after(Duration::from_secs(10));
        assert_eq!(backoff.record_failure(), Duration::from_millis(4000));

        // Healthy uptime >= 30s resets back to 500ms
        backoff.maybe_reset_after(Duration::from_secs(30));
        assert_eq!(backoff.record_failure(), Duration::from_millis(500));
    }

    #[test]
    fn test_install_shutdown_handler_registers_safely() {
        let act = SigAction {
            sa_handler: handle_shutdown_signal as *const () as usize,
            sa_mask: [0u64; 16],
            sa_flags: 0,
            sa_restorer: 0,
        };
        let rc = unsafe { sigaction(SIGTERM, &act, std::ptr::null_mut()) };
        assert_eq!(rc, 0);
        SHUTDOWN_REQUESTED.store(false, Ordering::SeqCst);
        assert!(!shutdown_requested());
    }
}
