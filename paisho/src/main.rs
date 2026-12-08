mod audio;
mod compositor;
mod env;
mod rollback;
mod supervisor;
mod wm;

use std::env as std_env;
use std::path::PathBuf;
use std::process;

fn print_help() {
    println!(
        "paisho {} — Minimal shell & Wayland session supervisor for Paithosh\n\n\
         USAGE:\n\
           paisho [COMMAND] [OPTIONS]\n\n\
         COMMANDS:\n\
           session                  Supervise configured WM + Paithosh shell (default)\n\
           shell                    Supervise Paithosh shell only on active WAYLAND_DISPLAY\n\
           check                    Run pre-flight environment checks and exit\n\
           blackspace               Launch standalone Blackspace shell directly\n\
           alert                    Play 9-note warning SFX on external speaker\n\n\
         OPTIONS:\n\
           --repo <path>            Explicit path to Paithosh repository root\n\
           --wm <id>                Override compositor (hyprland | labwc | mangowm)\n\
           --preview                (blackspace) Preview Blackspace inside active session\n\
           --notice                 (blackspace) Show rollback error notice dialog\n\
           --compositor             (blackspace) Launch built-in Blackspace Wayland compositor\n\
           --incident <file>        (blackspace) Path to incident JSON file\n\
           -h, --help               Show this help\n\
           -V, --version            Show version",
        env!("CARGO_PKG_VERSION")
    );
}

fn run_check(repo_override: Option<PathBuf>, wm_override: Option<wm::WmKind>) -> i32 {
    let paths = env::resolve_paths(repo_override.as_deref());
    let report = env::run_preflight(&paths, wm_override, true);

    let mark = |ok: bool| if ok { "OK" } else { "FAIL" };
    println!("paisho pre-flight check");
    println!("  repo_root      : {}", paths.repo_root.display());
    println!(
        "  compositor     : {} ({})",
        report.wm_kind.display_name(),
        report.wm_kind.id()
    );
    println!(
        "  runtime_dir    : [{}] {}",
        mark(report.runtime_ok),
        paths.runtime_dir.display()
    );
    println!(
        "  quickshell     : [{}] {}",
        mark(report.qs_bin.is_some()),
        report
            .qs_bin
            .as_ref()
            .map(|p| p.display().to_string())
            .unwrap_or_else(|| "missing".to_string())
    );
    println!(
        "  wm_bin         : [{}] {}",
        mark(report.wm_bin.is_some()),
        report
            .wm_bin
            .as_ref()
            .map(|p| p.display().to_string())
            .unwrap_or_else(|| format!("missing ({})", report.wm_kind.binary_name()))
    );
    println!("  wm_config      : [{}]", mark(report.wm_config_ok));
    if !report.wm_config_ok && !report.wm_config_err.is_empty() {
        println!("    detail: {}", report.wm_config_err);
    }
    println!(
        "  shell_qml      : [{}] {}",
        mark(report.shell_qml_ok),
        paths.shell_dir.join("shell.qml").display()
    );
    println!(
        "  blackspace_qml : [{}] {}",
        mark(report.blackspace_qml_ok),
        paths.blackspace_dir.join("shell.qml").display()
    );
    println!(
        "  blackspace_comp: [{}] {}",
        mark(report.blackspace_compositor_bin.is_some()),
        report
            .blackspace_compositor_bin
            .as_ref()
            .map(|p| p.display().to_string())
            .unwrap_or_else(|| "missing (paisho-compositor)".to_string())
    );

    let all_ok = report.runtime_ok
        && report.qs_bin.is_some()
        && report.wm_bin.is_some()
        && report.wm_config_ok
        && report.shell_qml_ok
        && report.blackspace_qml_ok
        && report.blackspace_compositor_bin.is_some();
    if all_ok { 0 } else { 1 }
}

fn main() {
    let mut args = std_env::args().skip(1);
    let mut subcmd = String::from("session");
    let mut subcmd_set = false;
    let mut repo_override: Option<PathBuf> = None;
    let mut wm_override: Option<wm::WmKind> = None;
    let mut bs_mode = String::from("fallback");
    let mut incident_override: Option<PathBuf> = None;

    while let Some(arg) = args.next() {
        match arg.as_str() {
            "-h" | "--help" => {
                print_help();
                return;
            }
            "-V" | "--version" => {
                println!("paisho {}", env!("CARGO_PKG_VERSION"));
                return;
            }
            "--repo" => {
                let Some(val) = args.next() else {
                    eprintln!("[paisho] --repo requires a path");
                    process::exit(2);
                };
                repo_override = Some(PathBuf::from(val));
            }
            "--wm" => {
                let Some(val) = args.next() else {
                    eprintln!("[paisho] --wm requires a compositor id (hyprland|labwc|mangowm)");
                    process::exit(2);
                };
                let Some(parsed) = wm::parse_wm_id(&val) else {
                    eprintln!("[paisho] Unknown compositor '{val}' (expected hyprland, labwc, or mangowm)");
                    process::exit(2);
                };
                wm_override = Some(parsed);
            }
            "--preview" => bs_mode = "preview".to_string(),
            "--notice" => bs_mode = "notice".to_string(),
            "--compositor" => bs_mode = "compositor".to_string(),
            "--incident" => {
                let Some(val) = args.next() else {
                    eprintln!("[paisho] --incident requires a file path");
                    process::exit(2);
                };
                incident_override = Some(PathBuf::from(val));
            }
            "session" | "shell" | "check" | "blackspace" | "alert" if !subcmd_set => {
                subcmd = arg;
                subcmd_set = true;
            }
            other => {
                eprintln!("[paisho] Unknown argument: {other} (try --help)");
                process::exit(2);
            }
        }
    }

    let code = match subcmd.as_str() {
        "check" => run_check(repo_override, wm_override),
        "shell" => supervisor::run_shell_only(&env::resolve_paths(repo_override.as_deref())),
        "blackspace" => supervisor::run_blackspace_cli(
            &env::resolve_paths(repo_override.as_deref()),
            &bs_mode,
            incident_override.as_deref(),
        ),
        "alert" => {
            let paths = env::resolve_paths(repo_override.as_deref());
            audio::play_speaker_alert_blocking(&paths.cache_dir);
            0
        }
        _ => supervisor::run_session(&env::resolve_paths(repo_override.as_deref()), wm_override),
    };
    process::exit(code);
}
