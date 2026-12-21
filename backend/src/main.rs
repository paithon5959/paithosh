mod agent_helper;
mod blatant_opt;
mod cursor_daemon;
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

fn print_help() {
    println!(
        "paithosh {} — Core Rust backend CLI and daemons for Paithosh shell\n\n\
         USAGE:\n\
           paithosh <SUBCOMMAND> [ARGS...]\n\n\
         SUBCOMMANDS:\n\
           sync-sddm         Sync Lock Screen & appearance settings to SDDM theme.conf
           agent-helper      Antigravity Agent 2.0 <-> Dynamic Island bridge\n\
           drives            USB/Disk discovery, mount, and safe-remove\n\
           macro-clip        Macro Clipboard multi copy-paste helper\n\
           paish             Paithosh paish: v5 bit-packed theme codec\n\
           storage           Storage Sight & Shredder backend\n\
           tailscale         Tailscale Remote Access VPN manager\n\
           pak               .pak user data backup, verify, and safe restore tool\n\
           remote-desktop    Sunshine remote desktop & virtual display manager\n\
           theme-sync        Automatic GTK3/GTK4/Qt5/Qt6/KDE theme color sync\n\
           discord-rpc       Lightweight Discord Rich Presence daemon\n\
           drag-window       Floating window top-zone drag & corner-resize daemon\n\
           dir-watch         Single-directory inotify watcher for live File Manager updates\n\
           input-indicator   Caps Lock & Fcitx5 input indicator daemon + popup helper\n\
           module-config     Atomic per-module JSON config store (~/.config/paithosh/appconfig/<id>/)\n\
           module-watch      Watch repo modules/ and hot-sync installed modules\n\
           blatant-opt       Suspend/restore Quickshell automatically for games & fullscreen apps
           cursor-daemon     Live cursor auto-contrast & motion-blur daemon\n\
           hypr-diff         Semantic Hyprland Lua config diff, manifest, and reapply\n\
           mouse-ctl         Virtual pointer injector via /dev/uinput\n\
           mouse-emu         Hold-modifier keyboard mouse emulation daemon\n\
           file              Open a folder or file in Paithosh Files (with system FM fallback)\n\
           open-url          Handle paithosh:// URI scheme deep links\n\
           search            Smart fuzzy/diacritic/acronym search engine & file finder\n\
           software          Software Manager & Internal Module registry/installer\n\
           wallpaper-border  Per-window wallpaper-region adaptive border daemon\n\
           wallpaper-color   OKLab/OKLCH adaptive wallpaper palette extractor\n\n\
         OPTIONS:\n\
           -h, --help        Show this help\n\
           -V, --version     Show version",
        env!("CARGO_PKG_VERSION")
    );
}

fn main() {
    let args: Vec<String> = env::args().skip(1).collect();
    if args.is_empty() {
        print_help();
        process::exit(2);
    }

    let subcmd = args[0].as_str();
    let rest = &args[1..];
    let code = match subcmd {
        "-h" | "--help" => {
            print_help();
            0
        }
        "-V" | "--version" => {
            println!("paithosh {}", env!("CARGO_PKG_VERSION"));
            0
        }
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
        "hypr-diff" => hypr_diff::run(rest),
        "mouse-ctl" => mouse_ctl::run(rest),
        "mouse-emu" => mouse_emu::run(rest),
        "file" => open_file::run(rest),
        "open-url" => open_url::run(rest),
        "search" => search::run(rest),
        "software" => software::run(rest),
        "wallpaper-border" => wallpaper_border::run(rest),
        "wallpaper-color" => wallpaper_color::run(rest),
        other => {
            eprintln!("paithosh: unknown subcommand '{other}' (try --help)");
            2
        }
    };
    process::exit(code);
}
