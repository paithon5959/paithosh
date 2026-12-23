mod agent_helper;
mod blatant_opt;
mod commands;
mod cursor_daemon;
mod daemon;
mod dbus_min;
mod dir_watch;
mod discord_rpc;
mod drag_window;
mod drives;
mod hypr_diff;
mod input_indicator;
mod macro_clip;
mod module_config;
mod module_watch;
mod mouse_ctl;
mod mouse_emu;
mod open_file;
mod open_url;
mod paish;
mod pak;
mod remote_desktop;
mod search;
mod software;
mod storage;
mod sync_sddm;
mod tailscale;
mod theme_sync;
mod util;
mod wallpaper_border;
mod wallpaper_color;

use std::env;
use std::process;

fn run_internal(args: &[String]) -> i32 {
    if args.is_empty() {
        eprintln!("paithosh: missing internal subcommand");
        return 2;
    }
    let subcmd = args[0].as_str();
    let rest = &args[1..];
    match subcmd {
        "sync-sddm" => sync_sddm::run(rest),
        "agent-helper" => agent_helper::run(rest),
        "drives" => drives::run(rest),
        "macro-clip" => macro_clip::run(rest),
        "paish" => paish::run(rest),
        "storage" => storage::run(rest),
        "tailscale" => tailscale::run(rest),
        "pak" => pak::run(rest),
        "remote-desktop" => remote_desktop::run(rest),
        "theme-sync" => theme_sync::run(rest),
        "discord-rpc" => discord_rpc::run(rest),
        "drag-window" => drag_window::run(rest),
        "dir-watch" => dir_watch::run(rest),
        "input-indicator" => input_indicator::run(rest),
        "module-config" => module_config::run(rest),
        "module-watch" => module_watch::run(rest),
        "blatant-opt" => blatant_opt::run(rest),
        "cursor-daemon" => cursor_daemon::run(rest),
        "daemon" => daemon::run(rest),
        "hypr-diff" => hypr_diff::run(rest),
        "mouse-ctl" => mouse_ctl::run(rest),
        "mouse-emu" => mouse_emu::run(rest),
        "open-url" => open_url::run(rest),
        "search" => search::run(rest),
        "software" => software::run(rest),
        "wallpaper-border" => wallpaper_border::run(rest),
        "wallpaper-color" => wallpaper_color::run(rest),
        other => {
            eprintln!("paithosh: unknown internal subcommand '{other}'");
            2
        }
    }
}

fn main() {
    let args: Vec<String> = env::args().skip(1).collect();
    if args.is_empty() {
        commands::print_help();
        process::exit(2);
    }

    let subcmd = args[0].as_str();
    let rest = &args[1..];
    let code = match subcmd {
        "-h" | "--help" => {
            commands::print_help();
            0
        }
        "__internal" => run_internal(rest),
        _ => commands::run_user_command(subcmd, rest),
    };
    process::exit(code);
}
