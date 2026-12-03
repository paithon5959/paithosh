use std::time::Duration;

use smithay::{
    backend::allocator::{Format, Fourcc, Modifier},
    output::{Mode, Output, PhysicalProperties, Subpixel},
    reexports::calloop::EventLoop,
    reexports::wayland_server::Display,
    utils::Transform,
};

use crate::state::{BlackspaceState, attach_wayland_sources, signal_ready};

pub fn run_headless(requested_socket: Option<&str>) -> Result<(), Box<dyn std::error::Error>> {
    let mut event_loop: EventLoop<'static, BlackspaceState> = EventLoop::try_new()?;
    let display: Display<BlackspaceState> = Display::new()?;
    let (sock_name, display_rc) =
        attach_wayland_sources(&mut event_loop, display, requested_socket)?;

    let mut state = BlackspaceState::new(
        &mut display_rc.borrow_mut(),
        event_loop.get_signal(),
        sock_name.clone(),
    );

    let output = Output::new(
        "Headless-1".to_string(),
        PhysicalProperties {
            size: (300, 190).into(),
            subpixel: Subpixel::Unknown,
            make: "Paithosh".to_string(),
            model: "Blackspace-Headless".to_string(),
        },
    );
    let mode = Mode {
        size: (1280, 800).into(),
        refresh: 60_000,
    };
    output.change_current_state(Some(mode), Some(Transform::Normal), None, Some((0, 0).into()));
    output.set_preferred(mode);
    output.create_global::<BlackspaceState>(&state.display_handle);
    state.space.map_output(&output, (0, 0));

    let formats = [
        Format {
            code: Fourcc::Argb8888,
            modifier: Modifier::Linear,
        },
        Format {
            code: Fourcc::Xrgb8888,
            modifier: Modifier::Linear,
        },
        Format {
            code: Fourcc::Argb8888,
            modifier: Modifier::Invalid,
        },
        Format {
            code: Fourcc::Xrgb8888,
            modifier: Modifier::Invalid,
        },
    ];
    let global = state
        .dmabuf_state
        .create_global::<BlackspaceState>(&state.display_handle, formats);
    state.dmabuf_global = Some(global);
    state.dmabuf_importer = Some(Box::new(|_| true));

    signal_ready(&sock_name);

    while state.running {
        event_loop.dispatch(Some(Duration::from_millis(16)), &mut state)?;
        let mut d = display_rc.borrow_mut();
        d.dispatch_clients(&mut state)?;
        let _ = d.flush_clients();
        state.space.refresh();
        state.popups.cleanup();
    }

    Ok(())
}
