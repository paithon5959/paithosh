mod anim;
mod fonts;
mod gpu;
mod icons;
mod platform;
mod render;
mod state;
mod theme;
mod ui;
mod worker;
mod xkb;

use anim::SplashState;
use fonts::FontEngine;
use icons::IconCache;
use platform::wayland::WaylandBackend;
use platform::x11::X11Backend;
use platform::{CursorKind, DisplayBackend, WindowEvent};
use render::Canvas;
use serde::Deserialize;
use state::{BarPosition, InstallerState, PkgPreset, UpdateStream, WmChoice};
use std::io::Read;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::mpsc;
use std::time::Instant;
use theme::{find_preset, PRESET_CATALOG};
use ui::{HitAction, UiEngine};
use worker::{
    play_sound, spawn_apply, spawn_audit, spawn_post_install_launcher, spawn_release_fetch,
    SoundCue, WakePipe, WorkerMsg,
};
use xkb::KeyEventKind;

fn detect_repo_root(explicit: Option<PathBuf>) -> PathBuf {
    if let Some(p) = explicit {
        return p;
    }
    if let Ok(exe) = std::env::current_exe() {
        // <repo>/installer/gui/target/release/paithosh-installer -> <repo>
        let mut cur = exe.as_path();
        for _ in 0..5 {
            if let Some(parent) = cur.parent() {
                if parent.join("installer/lib/audit.sh").is_file() {
                    return parent.to_path_buf();
                }
                cur = parent;
            }
        }
    }
    std::env::current_dir().unwrap_or_else(|_| PathBuf::from("."))
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct EvalInput {
    #[serde(default)]
    audit_json: String,
    #[serde(default)]
    dry_run: bool,
    #[serde(default)]
    wm: Option<String>,
    #[serde(default)]
    build_mango_source: Option<bool>,
    #[serde(default)]
    modules: Vec<String>,
    #[serde(default)]
    pkg_preset: Option<String>,
    #[serde(default)]
    toggle_pkgs: Vec<String>,
    #[serde(default)]
    update_stream: Option<String>,
    #[serde(default)]
    backup_hypr: Option<bool>,
    #[serde(default)]
    sync_hypr: Option<bool>,
    #[serde(default)]
    theme: Option<String>,
    #[serde(default)]
    bar_position: Option<String>,
    #[serde(default)]
    autostart: Option<bool>,
    #[serde(default)]
    setup_portals: Option<bool>,
    #[serde(default)]
    install_paisho: Option<bool>,
    #[serde(default)]
    install_sddm: Option<bool>,
    #[serde(default)]
    has_sudo_pwd: bool,
    #[serde(default)]
    apply_lines: Vec<String>,
    #[serde(default)]
    apply_exit_code: Option<i32>,
}

fn run_eval_state(repo_root: &Path) -> i32 {
    let mut raw = String::new();
    if let Err(e) = std::io::stdin().read_to_string(&mut raw) {
        eprintln!("Failed to read stdin: {e}");
        return 2;
    }
    let inp: EvalInput = match serde_json::from_str(&raw) {
        Ok(v) => v,
        Err(e) => {
            eprintln!("Invalid eval JSON: {e}");
            return 2;
        }
    };

    let mut st = InstallerState::new(inp.dry_run);
    st.load_ecosystem_modules(repo_root);
    if let Some(ref wm) = inp.wm {
        st.opt_wm = if wm == "mangowm" {
            WmChoice::MangoWm
        } else {
            WmChoice::Hyprland
        };
    }
    if let Some(v) = inp.build_mango_source {
        st.opt_build_mango_source = v;
    }
    for m in &inp.modules {
        st.opt_modules.insert(m.clone(), true);
    }
    if !inp.audit_json.trim().is_empty() {
        let _ = st.apply_audit_json(&inp.audit_json);
    }
    if let Some(ref pm) = inp.pkg_preset {
        let mode = match pm.as_str() {
            "all" => PkgPreset::All,
            "skip" => PkgPreset::Skip,
            _ => PkgPreset::Rec,
        };
        st.select_package_preset(mode);
    }
    for id in &inp.toggle_pkgs {
        st.toggle_extra_pkg(id);
    }
    if let Some(ref s) = inp.update_stream {
        st.opt_update_stream = if s == "release" {
            UpdateStream::Release
        } else {
            UpdateStream::Main
        };
    }
    if let Some(v) = inp.backup_hypr {
        st.opt_backup_hypr = v;
    }
    if let Some(v) = inp.sync_hypr {
        st.opt_sync_hypr = v;
    }
    if let Some(ref th) = inp.theme {
        st.opt_theme = th.clone();
    }
    if let Some(ref bp) = inp.bar_position {
        st.opt_bar_pos = if bp == "bottom" {
            BarPosition::Bottom
        } else {
            BarPosition::Top
        };
    }
    if let Some(v) = inp.autostart {
        st.opt_autostart = v;
    }
    if let Some(v) = inp.setup_portals {
        st.opt_setup_portals = v;
    }
    if let Some(v) = inp.install_paisho {
        st.opt_install_paisho = v;
    }
    if let Some(v) = inp.install_sddm {
        st.opt_install_sddm = v;
    }

    let selected_pkgs = st.selected_pkg_list();
    let needs_sudo = st.needs_sudo_prompt();
    let apply_args = st.build_apply_args(repo_root, inp.has_sudo_pwd);

    if !inp.apply_lines.is_empty() || inp.apply_exit_code.is_some() {
        st.begin_install();
        for ln in &inp.apply_lines {
            st.parse_apply_stdout_line(ln);
        }
        if let Some(code) = inp.apply_exit_code {
            st.handle_apply_exit(code);
        }
    }

    let launcher_cmd = st.build_post_install_launcher_cmd(repo_root);
    let presets: Vec<_> = PRESET_CATALOG
        .iter()
        .map(|p| {
            serde_json::json!({
                "name": p.name,
                "surfaceTheme": p.surface_theme,
                "pillBg": p.pill_bg.to_hex(),
                "surfaceBg": p.surface_bg.to_hex(),
                "surfaceRaised": p.surface_raised.to_hex(),
                "text": p.text.to_hex(),
                "accent": p.accent.to_hex(),
                "accentFg": p.accent_fg.to_hex(),
            })
        })
        .collect();

    let out = serde_json::json!({
        "wm": st.opt_wm.as_str(),
        "modules": st.selected_module_ids(),
        "missingCoreCount": st.missing_core_count,
        "missingExtraCount": st.missing_extra_packages.len(),
        "installedExtraCount": st.installed_extra_packages.len(),
        "selectedExtraCount": st.selected_extra_count(),
        "selectedPkgList": selected_pkgs,
        "distroNote": st.distro_note,
        "needsSudoPrompt": needs_sudo,
        "applyArgs": apply_args,
        "installProgress": st.install_progress,
        "stepCeiling": st.step_ceiling,
        "installDone": st.install_done,
        "installExitCode": st.install_exit_code,
        "sudoPromptOpen": st.sudo_prompt_open,
        "sudoPromptError": st.sudo_prompt_error,
        "postInstallCmd": launcher_cmd,
        "themePresets": presets,
    });
    println!("{out}");
    0
}

#[allow(clippy::too_many_arguments)]
fn run_dump_frame(
    mode: &str,
    theme_name: &str,
    out_path: &Path,
    w: u32,
    h: u32,
    audit_path: Option<&Path>,
    show_sudo: bool,
) -> i32 {
    let mut fonts = match FontEngine::load_system() {
        Ok(f) => f,
        Err(e) => {
            eprintln!("{e}");
            return 1;
        }
    };
    let mut icons = IconCache::new();
    let mut st = InstallerState::new(true);
    st.opt_theme = find_preset(theme_name).name.to_string();

    if let Some(ap) = audit_path
        && let Ok(raw) = std::fs::read_to_string(ap)
    {
        let _ = st.apply_audit_json(&raw);
    } else {
        st.loading_audit = false;
        st.distro_info.pretty = "Fedora Linux 45".to_string();
        st.distro_info.family = "fedora".to_string();
        st.distro_info.pkg_mgr = "dnf5".to_string();
        st.hypr_exists = true;
        st.hypr_files = 8;
        st.hypr_config_kind = "lua".to_string();
    }

    let mut ui = UiEngine::new(&st.opt_theme, false);
    ui.splash = if mode == "splash" {
        SplashState::at_splash_peak()
    } else {
        SplashState::settled()
    };

    match mode {
        "splash" | "0" => st.step = 0,
        "1" => st.step = 1,
        "1-acc" => {
            st.step = 1;
            st.show_installed_pkgs = true;
        }
        "2" => st.step = 2,
        "3" => st.step = 3,
        "4" => {
            st.step = 4;
            st.installing = true;
            st.install_progress = 0.55;
            st.current_log_line = "Building paithosh core backend...".to_string();
        }
        "3-done" | "4-done" => {
            st.step = 4;
            st.install_done = true;
            st.install_exit_code = 0;
            st.install_progress = 1.0;
            st.current_log_line = "Installation complete!".to_string();
        }
        "3-error" | "4-error" => {
            st.step = 4;
            st.install_done = true;
            st.install_exit_code = 1;
            st.current_log_line = "error: Package installation failed".to_string();
            st.install_log = "Starting Paithosh installation...\nSTEP|2/9|Installing selected system packages...\nerror: Package installation failed\n".to_string();
        }
        _ => {}
    }
    if show_sudo || mode == "sudo" {
        st.step = 3;
        st.sudo_prompt_open = true;
        st.sudo_password_input = "secret".to_string();
    }

    let mut canvas = match Canvas::new(w, h, 1.0) {
        Some(c) => c,
        None => {
            eprintln!("Failed to allocate canvas");
            return 1;
        }
    };
    ui.render(&mut canvas, &mut fonts, &mut icons, &st, w as f32, h as f32);
    ui.tick(500.0);
    ui.render(&mut canvas, &mut fonts, &mut icons, &st, w as f32, h as f32);
    if let Err(e) = canvas.pixmap.save_png(out_path) {
        eprintln!("Failed to save PNG: {e}");
        return 1;
    }
    0
}

fn read_clipboard_text() -> Option<String> {
    for (bin, args) in [("wl-paste", ["--no-newline"].as_slice()), ("xclip", ["-o", "-selection", "clipboard"].as_slice())] {
        if let Ok(out) = Command::new(bin).args(args).output()
            && out.status.success()
        {
            let s = String::from_utf8_lossy(&out.stdout).trim_end_matches(['\r', '\n']).to_string();
            if !s.is_empty() {
                return Some(s);
            }
        }
    }
    None
}

fn clear_sudo_password(st: &mut InstallerState) {
    unsafe {
        st.sudo_password_input.as_bytes_mut().fill(0);
    }
    st.sudo_password_input.clear();
}

fn trigger_install(
    st: &mut InstallerState,
    ui: &mut UiEngine,
    repo_root: &Path,
    tx: &mpsc::Sender<WorkerMsg>,
    wake: &worker::WakeFd,
) {
    if st.installing || st.loading_audit || !st.audit_error.is_empty() {
        return;
    }
    if st.needs_sudo_prompt() {
        st.sudo_prompt_error.clear();
        clear_sudo_password(st);
        st.sudo_prompt_open = true;
        return;
    }
    launch_apply(st, ui, repo_root, None, tx, wake);
}

fn launch_apply(
    st: &mut InstallerState,
    ui: &mut UiEngine,
    repo_root: &Path,
    sudo_pwd: Option<String>,
    tx: &mpsc::Sender<WorkerMsg>,
    wake: &worker::WakeFd,
) {
    if st.installing {
        return;
    }
    play_sound(repo_root, SoundCue::Start);
    st.begin_install();
    ui.auto_scroll_log = true;
    play_sound(repo_root, SoundCue::Step);
    let args = st.build_apply_args(repo_root, sudo_pwd.is_some());
    spawn_apply(args, sudo_pwd, tx.clone(), wake.clone());
}

fn run_gui(repo_root: &Path, is_dry_run: bool, wayland_only: bool, x11_only: bool) -> i32 {
    let mut fonts = match FontEngine::load_system() {
        Ok(f) => f,
        Err(e) => {
            eprintln!("[paithosh] {e}");
            return 1;
        }
    };
    let mut icons = IconCache::new();

    let mut backend: Box<dyn DisplayBackend> = if !x11_only && std::env::var_os("WAYLAND_DISPLAY").is_some() {
        match WaylandBackend::connect() {
            Ok(wb) => Box::new(wb),
            Err(we) => {
                if wayland_only || std::env::var_os("DISPLAY").is_none() {
                    eprintln!("[paithosh] {we}");
                    return 1;
                }
                match X11Backend::connect() {
                    Ok(xb) => Box::new(xb),
                    Err(xe) => {
                        eprintln!("[paithosh] {we}; {xe}");
                        return 1;
                    }
                }
            }
        }
    } else if !wayland_only && std::env::var_os("DISPLAY").is_some() {
        match X11Backend::connect() {
            Ok(xb) => Box::new(xb),
            Err(xe) => {
                eprintln!("[paithosh] {xe}");
                return 1;
            }
        }
    } else {
        eprintln!("[paithosh] No Wayland or X11 display detected.");
        return 1;
    };

    let wake_pipe = match WakePipe::new() {
        Ok(p) => p,
        Err(e) => {
            eprintln!("[paithosh] {e}");
            return 1;
        }
    };
    let wake = wake_pipe.sender();
    let (tx, rx) = mpsc::channel::<WorkerMsg>();

    let mut st = InstallerState::new(is_dry_run);
    st.load_ecosystem_modules(repo_root);
    st.has_backend = repo_root.join("backend").is_dir();
    let mut ui = UiEngine::new(&st.opt_theme, backend.is_standalone_window());
    if backend.is_standalone_window() {
        ui.splash = SplashState::settled();
    }

    let mut audit_generation: u64 = 1;
    spawn_audit(repo_root, st.opt_wm.as_str(), audit_generation, tx.clone(), wake.clone());
    spawn_release_fetch(tx.clone(), wake.clone());

    let (mut lw, mut lh, mut scale) = backend.size_and_scale();
    let mut canvas = if backend.uses_gpu() {
        match Canvas::new_gpu(scale) {
            Some(c) => c,
            None => return 1,
        }
    } else {
        match Canvas::new(((lw as f32 * scale).round() as u32).max(1), ((lh as f32 * scale).round() as u32).max(1), scale) {
            Some(c) => c,
            None => return 1,
        }
    };

    let profile_live = std::env::var("PAITHOSH_PROFILE_LIVE").as_deref() == Ok("1");
    let profile_start = Instant::now();
    let mut prof_intervals: Vec<f64> = Vec::new();
    let mut prof_render_ms: Vec<f64> = Vec::new();
    let mut prof_present_ms: Vec<f64> = Vec::new();
    let mut prof_last_present: Option<Instant> = None;

    let mut events = Vec::new();
    let mut last_tick = Instant::now();
    let mut need_redraw = true;
    let mut should_exit = false;

    while !should_exit {
        let now = Instant::now();
        let dt_ms = now.duration_since(last_tick).as_secs_f32() * 1000.0;
        last_tick = now;

        if ui.tick(dt_ms) {
            need_redraw = true;
        }
        if !ui.splash.splash_sound_fired && ui.splash.splash_opacity > 0.05 {
            ui.splash.splash_sound_fired = true;
            play_sound(repo_root, SoundCue::Splash);
        }

        while let Ok(msg) = rx.try_recv() {
            match msg {
                WorkerMsg::AuditOk(audit_gen, data) => {
                    if audit_gen != audit_generation {
                        continue;
                    }
                    need_redraw = true;
                    if let Ok(raw) = serde_json::to_string(&data) {
                        let _ = st.apply_audit_json(&raw);
                    }
                }
                WorkerMsg::AuditErr(audit_gen, err) => {
                    if audit_gen != audit_generation {
                        continue;
                    }
                    need_redraw = true;
                    st.loading_audit = false;
                    st.audit_error = err;
                }
                WorkerMsg::ReleaseOk(rel) => {
                    need_redraw = true;
                    st.loading_release = false;
                    st.release = rel;
                }
                WorkerMsg::ReleaseFailed => {
                    need_redraw = true;
                    st.loading_release = false;
                }
                WorkerMsg::ApplyLine { is_stderr, line } => {
                    need_redraw = true;
                    if is_stderr {
                        st.parse_apply_stderr_line(&line);
                    } else {
                        st.parse_apply_stdout_line(&line);
                    }
                }
                WorkerMsg::ApplyExited(code) => {
                    need_redraw = true;
                    st.handle_apply_exit(code);
                    if code == 0 {
                        play_sound(repo_root, SoundCue::Done);
                    }
                }
            }
        }

        if let Err(e) = backend.dispatch_pending(&mut events) {
            eprintln!("[paithosh] {e}");
            break;
        }

        for ev in events.drain(..) {
            need_redraw = true;
            match ev {
                WindowEvent::CloseRequested => {
                    if !st.installing {
                        if let Some(cmd) = st.build_post_install_launcher_cmd(repo_root) {
                            spawn_post_install_launcher(&cmd);
                        }
                        should_exit = true;
                    }
                }
                WindowEvent::Resized { logical_w, logical_h, scale: sc } => {
                    lw = logical_w.max(1);
                    lh = logical_h.max(1);
                    scale = sc.max(0.5);
                    if backend.uses_gpu() {
                        canvas.scale = scale;
                    } else {
                        let pw = ((lw as f32 * scale).round() as u32).max(1);
                        let ph = ((lh as f32 * scale).round() as u32).max(1);
                        if let Some(nc) = Canvas::new(pw, ph, scale) {
                            canvas = nc;
                        }
                    }
                }
                WindowEvent::PointerMove(x, y) => {
                    ui.hover_pos = (x, y);
                    let cur = if st.sudo_prompt_open
                        && ui.hit_test(x, y).is_some_and(|(_, id)| id == "sudo_input")
                    {
                        CursorKind::Text
                    } else if ui.hovered_cursor_hand() {
                        CursorKind::Pointer
                    } else {
                        CursorKind::Default
                    };
                    backend.set_cursor(cur);
                }
                WindowEvent::PointerButton { x, y, pressed } => {
                    ui.hover_pos = (x, y);
                    if pressed {
                        if let Some((act, id)) = ui.hit_test(x, y) {
                            if matches!(act, HitAction::DragWindow) {
                                backend.start_drag();
                            } else {
                                ui.pressed_id = Some(id);
                            }
                        }
                    } else {
                        let prev_id = ui.pressed_id.take();
                        if let (Some(pid), Some((act, cid))) = (prev_id, ui.hit_test(x, y))
                            && pid == cid
                        {
                            match act {
                                HitAction::NavStep(idx) => {
                                    if st.can_navigate_to(idx) && st.step != idx {
                                        st.step = idx;
                                        play_sound(repo_root, SoundCue::Step);
                                    }
                                }
                                HitAction::NavConfigSubstep(sub) => {
                                    if st.step == 1 && sub <= 3 && st.config_substep != sub {
                                        st.config_substep = sub;
                                        play_sound(repo_root, SoundCue::Step);
                                    }
                                }
                                HitAction::Close | HitAction::Finish => {
                                    if !st.installing {
                                        if let Some(cmd) = st.build_post_install_launcher_cmd(repo_root) {
                                            spawn_post_install_launcher(&cmd);
                                        }
                                        should_exit = true;
                                    }
                                }
                                HitAction::Back => {
                                    let prev_step = st.step;
                                    let prev_sub = st.config_substep;
                                    if st.step == 4 {
                                        st.step = 3;
                                    } else if st.step == 1 && st.config_substep > 0 {
                                        st.config_substep -= 1;
                                    } else if st.step == 2 {
                                        st.step = 1;
                                        st.config_substep = 3;
                                    } else {
                                        st.step = st.step.saturating_sub(1);
                                    }
                                    if st.step != prev_step || st.config_substep != prev_sub {
                                        play_sound(repo_root, SoundCue::Step);
                                    }
                                }
                                HitAction::NextOrInstall => {
                                    if st.step == 0 && st.can_advance_from_current() {
                                        st.step = 1;
                                        st.config_substep = 0;
                                        play_sound(repo_root, SoundCue::Step);
                                    } else if st.step == 1 && st.can_advance_from_current() {
                                        if st.config_substep < 3 {
                                            st.config_substep += 1;
                                        } else {
                                            st.step = 2;
                                        }
                                        play_sound(repo_root, SoundCue::Step);
                                    } else if st.step == 2 && st.can_advance_from_current() {
                                        st.step = 3;
                                        play_sound(repo_root, SoundCue::Step);
                                    } else if st.step == 3 {
                                        trigger_install(&mut st, &mut ui, repo_root, &tx, &wake);
                                    }
                                }
                                HitAction::RetryInstall => {
                                    trigger_install(&mut st, &mut ui, repo_root, &tx, &wake);
                                }
                                HitAction::RetryAudit => {
                                    st.loading_audit = true;
                                    st.audit_error.clear();
                                    audit_generation = audit_generation.wrapping_add(1);
                                    spawn_audit(repo_root, st.opt_wm.as_str(), audit_generation, tx.clone(), wake.clone());
                                }
                                HitAction::SetWm(wm) => {
                                    if st.opt_wm != wm {
                                        st.opt_wm = wm;
                                        st.loading_audit = true;
                                        st.audit_error.clear();
                                        audit_generation = audit_generation.wrapping_add(1);
                                        spawn_audit(repo_root, st.opt_wm.as_str(), audit_generation, tx.clone(), wake.clone());
                                    }
                                }
                                HitAction::ToggleBuildMangoSource => {
                                    st.opt_build_mango_source = !st.opt_build_mango_source;
                                }
                                HitAction::SetStream(s) => st.opt_update_stream = s,
                                HitAction::SetSyncHypr(v) => {
                                    st.opt_sync_hypr = v;
                                    if v {
                                        st.opt_backup_hypr = true;
                                    }
                                }
                                HitAction::ToggleBackupHypr => st.opt_backup_hypr = !st.opt_backup_hypr,
                                HitAction::SetPkgPreset(pm) => st.select_package_preset(pm),
                                HitAction::ToggleExtraPkg(id) => st.toggle_extra_pkg(&id),
                                HitAction::ToggleInstalledAccordion => {
                                    st.show_installed_pkgs = !st.show_installed_pkgs;
                                }
                                HitAction::ToggleModule(id) => st.toggle_module(&id),
                                HitAction::SelectTheme(name) => {
                                    st.opt_theme = name.clone();
                                    ui.theme_blender.set_preset(&name, false);
                                }
                                HitAction::SetBarPos(bp) => st.opt_bar_pos = bp,
                                HitAction::ToggleAutostart => st.opt_autostart = !st.opt_autostart,
                                HitAction::TogglePortals => st.opt_setup_portals = !st.opt_setup_portals,
                                HitAction::ToggleSddm => st.opt_install_sddm = !st.opt_install_sddm,
                                HitAction::TogglePaisho => st.opt_install_paisho = !st.opt_install_paisho,
                                HitAction::ToggleShowLog => st.show_full_log = !st.show_full_log,
                                HitAction::SudoCancel => {
                                    clear_sudo_password(&mut st);
                                    st.sudo_prompt_error.clear();
                                    st.sudo_prompt_open = false;
                                    if st.step == 4 && !st.installing && !st.install_done {
                                        st.step = 3;
                                    }
                                }
                                HitAction::SudoSubmit => {
                                    if st.sudo_password_input.is_empty() {
                                        st.sudo_prompt_error = "Password cannot be empty.".to_string();
                                    } else {
                                        let pwd = std::mem::take(&mut st.sudo_password_input);
                                        st.sudo_prompt_error.clear();
                                        st.sudo_prompt_open = false;
                                        launch_apply(&mut st, &mut ui, repo_root, Some(pwd), &tx, &wake);
                                    }
                                }
                                HitAction::None | HitAction::DragWindow => {}
                            }
                        }
                    }
                }
                WindowEvent::Scroll(x, y, dy) => {
                    if !st.sudo_prompt_open {
                        ui.scroll_at(x, y, dy);
                    }
                }
                WindowEvent::Key(kind) => {
                    if st.sudo_prompt_open {
                        match kind {
                            KeyEventKind::Escape => {
                                clear_sudo_password(&mut st);
                                st.sudo_prompt_error.clear();
                                st.sudo_prompt_open = false;
                                if st.step == 4 && !st.installing && !st.install_done {
                                    st.step = 3;
                                }
                            }
                            KeyEventKind::Return => {
                                if st.sudo_password_input.is_empty() {
                                    st.sudo_prompt_error = "Password cannot be empty.".to_string();
                                } else {
                                    let pwd = std::mem::take(&mut st.sudo_password_input);
                                    st.sudo_prompt_error.clear();
                                    st.sudo_prompt_open = false;
                                    launch_apply(&mut st, &mut ui, repo_root, Some(pwd), &tx, &wake);
                                }
                            }
                            KeyEventKind::Backspace => {
                                st.sudo_password_input.pop();
                            }
                            KeyEventKind::Paste => {
                                if let Some(p) = read_clipboard_text() {
                                    st.sudo_password_input.push_str(&p);
                                }
                            }
                            KeyEventKind::Text(s) => {
                                st.sudo_password_input.push_str(&s);
                            }
                            KeyEventKind::None => {}
                        }
                    } else if matches!(kind, KeyEventKind::Escape) && !st.installing {
                        if let Some(cmd) = st.build_post_install_launcher_cmd(repo_root) {
                            spawn_post_install_launcher(&cmd);
                        }
                        should_exit = true;
                    }
                }
            }
        }

        if should_exit {
            break;
        }

        if need_redraw && backend.can_present() {
            let t0 = Instant::now();
            ui.render(&mut canvas, &mut fonts, &mut icons, &st, lw as f32, lh as f32);
            let t1 = Instant::now();
            if let Some(ref cmds) = canvas.gpu_cmds {
                let pw = ((lw as f32 * scale).round() as u32).max(1);
                let ph = ((lh as f32 * scale).round() as u32).max(1);
                let _ = backend.present_gpu(cmds, &mut icons, &mut fonts, pw, ph);
            } else {
                let _ = backend.present_rgba(canvas.pixmap.data(), canvas.pixmap.width(), canvas.pixmap.height());
            }
            let t2 = Instant::now();
            if profile_live {
                if let Some(prev) = prof_last_present {
                    prof_intervals.push(t2.duration_since(prev).as_secs_f64() * 1000.0);
                }
                prof_last_present = Some(t2);
                prof_render_ms.push(t1.duration_since(t0).as_secs_f64() * 1000.0);
                prof_present_ms.push(t2.duration_since(t1).as_secs_f64() * 1000.0);
            }
            need_redraw = false;
        }
        let _ = backend.flush();

        if profile_live && profile_start.elapsed().as_secs_f64() >= 4.0 {
            let mut iv = prof_intervals.clone();
            iv.sort_by(|a, b| a.total_cmp(b));
            let mut rn = prof_render_ms.clone();
            rn.sort_by(|a, b| a.total_cmp(b));
            let mut pr = prof_present_ms.clone();
            pr.sort_by(|a, b| a.total_cmp(b));
            let pct = |v: &[f64], p: f64| -> f64 {
                if v.is_empty() {
                    0.0
                } else {
                    v[((v.len() - 1) as f64 * p).round() as usize]
                }
            };
            let frames = prof_render_ms.len();
            let elapsed = profile_start.elapsed().as_secs_f64();
            let over20 = iv.iter().filter(|&&x| x > 20.0).count();
            let over33 = iv.iter().filter(|&&x| x > 33.3).count();
            let mode_lbl = if backend.uses_gpu() { "GPU EGL/GLES2" } else { "CPU wl_shm" };
            eprintln!("=== LIVE WAYLAND PROFILE [{mode_lbl}] ({lw}x{lh} @ scale={scale:.2}, {elapsed:.2}s) ===");
            eprintln!("  presented frames : {frames} ({:.1} FPS)", frames as f64 / elapsed);
            eprintln!(
                "  frame interval   : p50={:.2}ms  p95={:.2}ms  max={:.2}ms  (>20ms: {over20}, >33ms: {over33})",
                pct(&iv, 0.50),
                pct(&iv, 0.95),
                pct(&iv, 1.00)
            );
            eprintln!(
                "  ui.render()      : p50={:.2}ms  p95={:.2}ms  max={:.2}ms",
                pct(&rn, 0.50),
                pct(&rn, 0.95),
                pct(&rn, 1.00)
            );
            eprintln!(
                "  present()        : p50={:.2}ms  p95={:.2}ms  max={:.2}ms",
                pct(&pr, 0.50),
                pct(&pr, 0.95),
                pct(&pr, 1.00)
            );
            break;
        }

        let animating = !ui.splash.done
            || ui.theme_blender.is_animating()
            || ui.tweens.any_active()
            || ui.is_scrolling()
            || ui.is_step_sliding();
        let timeout_ms = if !backend.can_present() {
            50
        } else if animating {
            16
        } else if st.sudo_prompt_open {
            200
        } else {
            500
        };

        match backend.wait_events(wake_pipe.read_fd, timeout_ms, &mut events) {
            Ok(wake_fired) => {
                if wake_fired {
                    wake_pipe.drain();
                }
            }
            Err(e) => {
                eprintln!("[paithosh] {e}");
                break;
            }
        }
    }

    clear_sudo_password(&mut st);
    0
}

fn run_bench_fps() -> i32 {
    let mut fonts = match FontEngine::load_system() {
        Ok(f) => f,
        Err(e) => {
            eprintln!("{e}");
            return 1;
        }
    };
    let mut icons = IconCache::new();
    let mut st = InstallerState::new(true);
    st.loading_audit = false;
    st.hypr_exists = true;
    st.hypr_files = 8;
    st.hypr_config_kind = "lua".to_string();
    st.distro_info.pretty = "Fedora Linux 45 (KDE Plasma Desktop Edition)".to_string();
    st.step = 1;
    let mut ui = UiEngine::new("OLED Pure", false);
    ui.splash = SplashState::settled();
    let (w, h) = (1920u32, 1080u32);
    let mut canvas = Canvas::new(w, h, 1.0).unwrap();
    let mut bgra = vec![0u8; (w * h * 4) as usize];

    // Phase 1: Measure individual hot paths at 1920x1080
    let mut sum_bg = 0.0;
    let mut sum_glow = 0.0;
    let mut sum_splash = 0.0;
    let mut sum_expand = 0.0;
    let mut sum_step1 = 0.0;
    let mut sum_swiz = 0.0;

    for i in 0..30usize {
        let t = Instant::now();
        canvas.fill_background(200);
        sum_bg += t.elapsed().as_secs_f64() * 1000.0;

        let t = Instant::now();
        canvas.draw_splash_glow(0.85, i as f32 * 0.05, theme::PRESET_CATALOG[0].text);
        sum_glow += t.elapsed().as_secs_f64() * 1000.0;

        let t = Instant::now();
        render::rgba_to_bgra_into(canvas.pixmap.data(), &mut bgra);
        sum_swiz += t.elapsed().as_secs_f64() * 1000.0;
    }

    // Splash emerge (logo scaling + glow)
    ui.splash = SplashState::new();
    ui.splash.elapsed_ms = 720.0;
    for _ in 0..30 {
        let t = Instant::now();
        ui.tick(16.67);
        ui.render(&mut canvas, &mut fonts, &mut icons, &st, w as f32, h as f32);
        render::rgba_to_bgra_into(canvas.pixmap.data(), &mut bgra);
        sum_splash += t.elapsed().as_secs_f64() * 1000.0;
    }

    // Dialog expand (2040..2400ms)
    ui.splash.elapsed_ms = 2040.0;
    ui.splash.done = false;
    for _ in 0..20 {
        let t = Instant::now();
        ui.tick(16.67);
        ui.render(&mut canvas, &mut fonts, &mut icons, &st, w as f32, h as f32);
        render::rgba_to_bgra_into(canvas.pixmap.data(), &mut bgra);
        sum_expand += t.elapsed().as_secs_f64() * 1000.0;
    }

    // Steady-state Step 1
    ui.splash = SplashState::settled();
    ui.render(&mut canvas, &mut fonts, &mut icons, &st, w as f32, h as f32);
    let frames = 60usize;
    for _ in 0..frames {
        let t = Instant::now();
        ui.tick(16.67);
        ui.render(&mut canvas, &mut fonts, &mut icons, &st, w as f32, h as f32);
        render::rgba_to_bgra_into(canvas.pixmap.data(), &mut bgra);
        sum_step1 += t.elapsed().as_secs_f64() * 1000.0;
    }

    println!("=== 1920x1080 Frame Breakdown ===");
    println!("  fill_background : {:.2} ms", sum_bg / 30.0);
    println!("  draw_splash_glow: {:.2} ms", sum_glow / 30.0);
    println!("  rgba_to_bgra    : {:.2} ms", sum_swiz / 30.0);
    println!("  SPLASH frame    : {:.2} ms ({:.1} FPS)", sum_splash / 30.0, 1000.0 / (sum_splash / 30.0));
    println!("  EXPAND frame    : {:.2} ms ({:.1} FPS)", sum_expand / 20.0, 1000.0 / (sum_expand / 20.0));
    println!("  STEADY Step 1   : {:.2} ms ({:.1} FPS)", sum_step1 / frames as f64, 1000.0 / (sum_step1 / frames as f64));
    0
}

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let mut repo_arg: Option<PathBuf> = None;
    let mut dry_run = std::env::var("PAITHOSH_INSTALLER_DRY_RUN").as_deref() == Ok("1");
    let mut wayland_only = false;
    let mut x11_only = false;
    let mut eval_state = false;
    let mut bench_fps = false;
    let mut dump_mode: Option<String> = None;
    let mut dump_theme = "OLED Pure".to_string();
    let mut dump_out = PathBuf::from("/tmp/paithosh-installer-frame.png");
    let mut dump_w = 1280u32;
    let mut dump_h = 720u32;
    let mut dump_audit: Option<PathBuf> = None;
    let mut dump_sudo = false;

    let mut i = 0usize;
    while i < args.len() {
        match args[i].as_str() {
            "-h" | "--help" => {
                println!(
                    "paithosh-installer {}\nUSAGE: paithosh-installer [--repo-root <dir>] [--dry-run] [--wayland-only|--x11-only] [--eval-state] [--dump-frame <mode>]",
                    env!("CARGO_PKG_VERSION")
                );
                return;
            }
            "-V" | "--version" => {
                println!("paithosh-installer {}", env!("CARGO_PKG_VERSION"));
                return;
            }
            "--repo-root" if i + 1 < args.len() => {
                repo_arg = Some(PathBuf::from(&args[i + 1]));
                i += 2;
            }
            "--dry-run" => {
                dry_run = true;
                i += 1;
            }
            "--wayland-only" => {
                wayland_only = true;
                i += 1;
            }
            "--x11-only" => {
                x11_only = true;
                i += 1;
            }
            "--eval-state" => {
                eval_state = true;
                i += 1;
            }
            "--bench-fps" => {
                bench_fps = true;
                i += 1;
            }
            "--dump-frame" if i + 1 < args.len() => {
                dump_mode = Some(args[i + 1].clone());
                i += 2;
            }
            "--theme" if i + 1 < args.len() => {
                dump_theme = args[i + 1].clone();
                i += 2;
            }
            "--out" if i + 1 < args.len() => {
                dump_out = PathBuf::from(&args[i + 1]);
                i += 2;
            }
            "--width" if i + 1 < args.len() => {
                dump_w = args[i + 1].parse().unwrap_or(1280);
                i += 2;
            }
            "--height" if i + 1 < args.len() => {
                dump_h = args[i + 1].parse().unwrap_or(720);
                i += 2;
            }
            "--audit-json" if i + 1 < args.len() => {
                dump_audit = Some(PathBuf::from(&args[i + 1]));
                i += 2;
            }
            "--sudo-modal" => {
                dump_sudo = true;
                i += 1;
            }
            other => {
                eprintln!("Unknown option: {other}");
                std::process::exit(2);
            }
        }
    }

    let repo_root = detect_repo_root(repo_arg);
    let code = if bench_fps {
        run_bench_fps()
    } else if eval_state {
        run_eval_state(&repo_root)
    } else if let Some(ref mode) = dump_mode {
        run_dump_frame(
            mode,
            &dump_theme,
            &dump_out,
            dump_w,
            dump_h,
            dump_audit.as_deref(),
            dump_sudo,
        )
    } else {
        run_gui(&repo_root, dry_run, wayland_only, x11_only)
    };
    std::process::exit(code);
}
