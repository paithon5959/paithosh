mod backend_drm;
mod backend_headless;
mod backend_winit;
mod config;
mod handlers;
mod input;
mod render;
mod state;

use std::env;
use std::process;

use config::{BackendMode, select_backend_mode};

fn print_help() {
    println!(
        "paisho-compositor {} — Minimal Smithay Wayland fallback compositor for Paithosh Blackspace\n\n\
         USAGE:\n\
           paisho-compositor [OPTIONS]\n\n\
         OPTIONS:\n\
           --socket <name>   Bind explicit Wayland socket name\n\
           --drm             Force bare-metal DRM/KMS + libseat backend\n\
           --winit           Force nested winit backend\n\
           --headless        Run headless protocol backend (for tests)\n\
           -h, --help        Show this help\n\
           -V, --version     Show version",
        env!("CARGO_PKG_VERSION")
    );
}

fn main() {
    if let Ok(filter) = tracing_subscriber::EnvFilter::try_from_default_env() {
        tracing_subscriber::fmt().with_env_filter(filter).init();
    } else {
        tracing_subscriber::fmt()
            .with_env_filter("warn")
            .with_writer(std::io::stderr)
            .init();
    }

    let mut args = env::args().skip(1);
    let mut explicit_backend: Option<BackendMode> = None;
    let mut requested_socket: Option<String> = None;

    while let Some(arg) = args.next() {
        match arg.as_str() {
            "-h" | "--help" => {
                print_help();
                return;
            }
            "-V" | "--version" => {
                println!("paisho-compositor {}", env!("CARGO_PKG_VERSION"));
                return;
            }
            "--drm" => explicit_backend = Some(BackendMode::Drm),
            "--winit" => explicit_backend = Some(BackendMode::Winit),
            "--headless" => explicit_backend = Some(BackendMode::Headless),
            "--socket" => {
                let Some(val) = args.next() else {
                    eprintln!("[paisho-compositor] --socket requires a name");
                    process::exit(2);
                };
                requested_socket = Some(val);
            }
            other => {
                eprintln!("[paisho-compositor] Unknown argument: {other}");
                process::exit(2);
            }
        }
    }

    let has_wayland = env::var_os("WAYLAND_DISPLAY")
        .filter(|v| !v.is_empty())
        .is_some();
    let has_x11 = env::var_os("DISPLAY").filter(|v| !v.is_empty()).is_some();

    let mode = select_backend_mode(explicit_backend, has_wayland, has_x11);
    state::install_signal_handlers();
    let result = match mode {
        BackendMode::Drm => backend_drm::run_drm(requested_socket.as_deref()),
        BackendMode::Winit => backend_winit::run_winit(requested_socket.as_deref()),
        BackendMode::Headless => backend_headless::run_headless(requested_socket.as_deref()),
    };

    if let Err(err) = result {
        eprintln!("[paisho-compositor] Fatal error: {err}");
        process::exit(1);
    }
}
