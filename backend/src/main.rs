mod cursor_daemon;
mod dbus_min;
mod discord_rpc;
mod drives;
mod input_indicator;
mod macro_clip;
mod paish;
mod pak;
mod storage;
mod sync_sddm;
mod theme_sync;
mod util;

use std::env;
use std::process;

fn print_help() {
    println!(
        "paithosh {} — Core Rust backend CLI and daemons for Paithosh shell\n\n\
         USAGE:\n\
           paithosh <SUBCOMMAND> [ARGS...]\n\n\
         SUBCOMMANDS:\n\
           sync-sddm         Sync Lock Screen & appearance settings to SDDM theme.conf\n\
           drives            USB/Disk discovery, mount, and safe-remove\n\
           macro-clip        Macro Clipboard multi copy-paste helper\n\
           paish             Paithosh paish: v5 bit-packed theme codec\n\
           storage           Storage Sight & Shredder backend\n\
           pak               .pak user data backup, verify, and safe restore tool\n\
           theme-sync        Automatic GTK3/GTK4/Qt5/Qt6/KDE theme color sync\n\
           discord-rpc       Lightweight Discord Rich Presence daemon\n\
           input-indicator   Caps Lock & Fcitx5 input indicator daemon + popup helper\n\
           cursor-daemon     Live cursor auto-contrast & motion-blur daemon\n\n\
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
        "drives" => drives::run(rest),
        "macro-clip" => macro_clip::run(rest),
        "paish" => paish::run(rest),
        "storage" => storage::run(rest),
        "pak" => pak::run(rest),
        "theme-sync" => theme_sync::run(rest),
        "discord-rpc" => discord_rpc::run(rest),
        "input-indicator" => input_indicator::run(rest),
        "cursor-daemon" => cursor_daemon::run(rest),
        other => {
            eprintln!("paithosh: unknown subcommand '{other}' (try --help)");
            2
        }
    };
    process::exit(code);
}
