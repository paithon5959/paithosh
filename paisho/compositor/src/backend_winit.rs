use std::cell::RefCell;
use std::rc::Rc;
use std::time::Duration;

use smithay::{
    backend::renderer::{
        ImportDma,
        damage::OutputDamageTracker,
        gles::GlesRenderer,
    },
    backend::winit::{self, WinitEvent, WinitGraphicsBackend},
    desktop::layer_map_for_output,
    output::{Mode, Output, PhysicalProperties, Subpixel},
    reexports::calloop::EventLoop,
    reexports::wayland_server::Display,
    reexports::winit::dpi::LogicalSize,
    reexports::winit::window::Window as WinitWindow,
    utils::Transform,
};

use crate::{
    input::handle_input_event,
    render::{CursorSprite, render_blackspace_output, send_output_frames},
    state::{BlackspaceState, attach_wayland_sources, signal_ready},
};

pub fn run_winit(requested_socket: Option<&str>) -> Result<(), Box<dyn std::error::Error>> {
    let mut event_loop: EventLoop<'static, BlackspaceState> = EventLoop::try_new()?;
    let display: Display<BlackspaceState> = Display::new()?;
    let (sock_name, display_rc) =
        attach_wayland_sources(&mut event_loop, display, requested_socket)?;

    let mut state = BlackspaceState::new(
        &mut display_rc.borrow_mut(),
        event_loop.get_signal(),
        sock_name.clone(),
    );

    let attrs = WinitWindow::default_attributes()
        .with_inner_size(LogicalSize::new(1280.0, 800.0))
        .with_title("Paithosh — Blackspace Compositor")
        .with_visible(true);
    let (backend, mut winit_loop) = winit::init_from_attributes::<GlesRenderer>(attrs)
        .map_err(|e| format!("Failed to initialize winit graphics backend: {e}"))?;
    let backend_rc: Rc<RefCell<WinitGraphicsBackend<GlesRenderer>>> =
        Rc::new(RefCell::new(backend));

    let init_size = backend_rc.borrow().window_size();
    let mode = Mode {
        size: init_size,
        refresh: 60_000,
    };

    let output = Output::new(
        "Blackspace-1".to_string(),
        PhysicalProperties {
            size: (0, 0).into(),
            subpixel: Subpixel::Unknown,
            make: "Paithosh".to_string(),
            model: "Blackspace-Winit".to_string(),
        },
    );
    output.change_current_state(
        Some(mode),
        Some(Transform::Flipped180),
        None,
        Some((0, 0).into()),
    );
    output.set_preferred(mode);
    output.create_global::<BlackspaceState>(&state.display_handle);
    state.space.map_output(&output, (0, 0));

    let dmabuf_formats = backend_rc.borrow_mut().renderer().dmabuf_formats();
    let dmabuf_global = state
        .dmabuf_state
        .create_global::<BlackspaceState>(&state.display_handle, dmabuf_formats);
    state.dmabuf_global = Some(dmabuf_global);

    let backend_for_dma = backend_rc.clone();
    state.dmabuf_importer = Some(Box::new(move |dmabuf| {
        backend_for_dma
            .borrow_mut()
            .renderer()
            .import_dmabuf(dmabuf, None)
            .is_ok()
    }));

    let mut damage_tracker = OutputDamageTracker::from_output(&output);
    let cursor_sprite = CursorSprite::new();

    signal_ready(&sock_name);

    while state.running {
        let status = winit_loop.dispatch_new_events(|event| match event {
            WinitEvent::Resized { size, .. } => {
                output.change_current_state(
                    Some(Mode {
                        size,
                        refresh: 60_000,
                    }),
                    None,
                    None,
                    None,
                );
                layer_map_for_output(&output).arrange();
            }
            WinitEvent::Input(ev) => handle_input_event(&mut state, ev),
            WinitEvent::CloseRequested => state.shutdown(),
            WinitEvent::Focus(_) | WinitEvent::Redraw => {}
        });

        match status {
            smithay::reexports::winit::platform::pump_events::PumpStatus::Continue => {}
            smithay::reexports::winit::platform::pump_events::PumpStatus::Exit(_) => {
                state.shutdown();
                break;
            }
        }

        event_loop.dispatch(Some(Duration::from_millis(1)), &mut state)?;
        {
            let mut d = display_rc.borrow_mut();
            d.dispatch_clients(&mut state)?;
            let _ = d.flush_clients();
        }
        state.space.refresh();
        state.popups.cleanup();

        let render_ok = {
            let mut b = backend_rc.borrow_mut();
            let age = b.buffer_age().unwrap_or(0);
            let damage_opt = {
                if let Ok((renderer, mut fb)) = b.bind() {
                    let res = render_blackspace_output(
                        &output,
                        &state,
                        renderer,
                        &mut fb,
                        age,
                        &mut damage_tracker,
                        &cursor_sprite,
                    );
                    res.ok().map(|r| r.damage.cloned())
                } else {
                    None
                }
            };
            match damage_opt {
                Some(damage) => b.submit(damage.as_deref()).is_ok(),
                None => false,
            }
        };
        if render_ok {
            send_output_frames(&state, &output);
        }
        let _ = display_rc.borrow_mut().flush_clients();
        std::thread::sleep(Duration::from_millis(12));
    }

    Ok(())
}
