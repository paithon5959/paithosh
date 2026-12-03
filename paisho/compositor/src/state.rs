use std::collections::HashSet;
use std::process::Command;
use std::sync::Arc;
use std::time::Instant;

use smithay::{
    backend::allocator::dmabuf::Dmabuf,
    desktop::{LayerSurface, PopupManager, Space, Window, WindowSurfaceType, layer_map_for_output},
    input::{Seat, SeatState, keyboard::XkbConfig, pointer::CursorImageStatus},
    reexports::calloop::LoopSignal,
    reexports::wayland_server::{
        Display, DisplayHandle,
        backend::{ClientData, ClientId, DisconnectReason},
        protocol::wl_surface::WlSurface,
    },
    utils::{Logical, Point, Serial},
    wayland::{
        compositor::{CompositorClientState, CompositorState},
        dmabuf::{DmabufGlobal, DmabufState},
        output::OutputManagerState,
        seat::WaylandFocus,
        selection::data_device::DataDeviceState,
        shell::wlr_layer::{Layer as WlrLayer, WlrLayerShellState},
        shell::xdg::{XdgShellState, decoration::XdgDecorationState},
        shm::ShmState,
    },
};

use crate::config::{bin_in_path, flatpak_app_installed, resolve_browser_command, resolve_terminal_command};

#[derive(Default)]
pub struct ClientState {
    pub compositor_state: CompositorClientState,
}

impl ClientData for ClientState {
    fn initialized(&self, _client_id: ClientId) {}
    fn disconnected(&self, _client_id: ClientId, _reason: DisconnectReason) {}
}

pub struct BlackspaceState {
    pub display_handle: DisplayHandle,
    pub loop_signal: LoopSignal,
    pub socket_name: String,
    pub start_time: Instant,
    pub running: bool,

    pub compositor_state: CompositorState,
    pub xdg_shell_state: XdgShellState,
    pub _xdg_decoration_state: XdgDecorationState,
    pub layer_shell_state: WlrLayerShellState,
    pub shm_state: ShmState,
    pub _output_manager_state: OutputManagerState,
    pub dmabuf_state: DmabufState,
    pub dmabuf_global: Option<DmabufGlobal>,
    pub seat_state: SeatState<Self>,
    pub seat: Seat<Self>,
    pub data_device_state: DataDeviceState,

    pub space: Space<Window>,
    pub popups: PopupManager,
    pub pointer_location: Point<f64, Logical>,
    pub cursor_status: CursorImageStatus,
    pub spawn_count: u32,
    pub suppressed_keys: HashSet<u32>,

    pub vt_switcher: Option<Box<dyn FnMut(i32)>>,
    pub dmabuf_importer: Option<Box<dyn FnMut(&Dmabuf) -> bool>>,
}

impl BlackspaceState {
    pub fn new(display: &mut Display<Self>, loop_signal: LoopSignal, socket_name: String) -> Self {
        let dh = display.handle();
        let compositor_state = CompositorState::new::<Self>(&dh);
        let xdg_shell_state = XdgShellState::new::<Self>(&dh);
        let xdg_decoration_state = XdgDecorationState::new::<Self>(&dh);
        let layer_shell_state = WlrLayerShellState::new::<Self>(&dh);
        let shm_state = ShmState::new::<Self>(&dh, vec![]);
        let output_manager_state = OutputManagerState::new_with_xdg_output::<Self>(&dh);
        let dmabuf_state = DmabufState::new();
        let data_device_state = DataDeviceState::new::<Self>(&dh);

        let mut seat_state = SeatState::new();
        let mut seat = seat_state.new_wl_seat(&dh, "seat0");
        if let Err(err) = seat.add_keyboard(XkbConfig::default(), 250, 30) {
            tracing::warn!(?err, "Failed to initialize XKB keyboard on seat0");
        }
        seat.add_pointer();

        Self {
            display_handle: dh,
            loop_signal,
            socket_name,
            start_time: Instant::now(),
            running: true,

            compositor_state,
            xdg_shell_state,
            _xdg_decoration_state: xdg_decoration_state,
            layer_shell_state,
            shm_state,
            _output_manager_state: output_manager_state,
            dmabuf_state,
            dmabuf_global: None,
            seat_state,
            seat,
            data_device_state,

            space: Space::default(),
            popups: PopupManager::default(),
            pointer_location: Point::from((320.0, 240.0)),
            cursor_status: CursorImageStatus::default_named(),
            spawn_count: 0,
            suppressed_keys: HashSet::new(),

            vt_switcher: None,
            dmabuf_importer: None,
        }
    }

    pub fn primary_output(&self) -> Option<smithay::output::Output> {
        self.space.outputs().next().cloned()
    }

    pub fn output_bounds(&self) -> (i32, i32) {
        self.primary_output()
            .and_then(|o| self.space.output_geometry(&o))
            .map(|g| (g.size.w.max(320), g.size.h.max(240)))
            .unwrap_or((1280, 800))
    }

    pub fn layer_surface_under(
        &self,
        layer: WlrLayer,
        pos: Point<f64, Logical>,
    ) -> Option<(WlSurface, Point<f64, Logical>)> {
        let output = self.primary_output()?;
        let output_loc = self.space.output_geometry(&output)?.loc.to_f64();
        let map = layer_map_for_output(&output);
        let layers: Vec<LayerSurface> = map.layers_on(layer).cloned().collect();
        for ls in layers.into_iter().rev() {
            if let Some(geo) = map.layer_geometry(&ls) {
                let origin = output_loc + geo.loc.to_f64();
                if let Some((surf, surf_loc)) =
                    ls.surface_under(pos - origin, WindowSurfaceType::ALL)
                {
                    return Some((surf, origin + surf_loc.to_f64()));
                }
            }
        }
        None
    }

    pub fn surface_under(&self, pos: Point<f64, Logical>) -> Option<(WlSurface, Point<f64, Logical>)> {
        if let Some(hit) = self.layer_surface_under(WlrLayer::Overlay, pos) {
            return Some(hit);
        }
        if let Some(hit) = self.layer_surface_under(WlrLayer::Top, pos) {
            return Some(hit);
        }
        if let Some((window, win_loc)) = self.space.element_under(pos)
            && let Some((surf, surf_loc)) =
                window.surface_under(pos - win_loc.to_f64(), WindowSurfaceType::ALL)
        {
            return Some((surf, win_loc.to_f64() + surf_loc.to_f64()));
        }
        if let Some(hit) = self.layer_surface_under(WlrLayer::Bottom, pos) {
            return Some(hit);
        }
        self.layer_surface_under(WlrLayer::Background, pos)
    }

    pub fn focus_window(&mut self, window: &Window, serial: Serial) {
        self.space.raise_element(window, true);
        let target_toplevel = window.toplevel().map(|t| t.wl_surface().clone());

        let all_windows: Vec<Window> = self.space.elements().cloned().collect();
        for w in all_windows {
            if let Some(tl) = w.toplevel() {
                let is_target = target_toplevel
                    .as_ref()
                    .is_some_and(|t| t == tl.wl_surface());
                tl.with_pending_state(|state| {
                    if is_target {
                        state.states.set(smithay::reexports::wayland_protocols::xdg::shell::server::xdg_toplevel::State::Activated);
                    } else {
                        state.states.unset(smithay::reexports::wayland_protocols::xdg::shell::server::xdg_toplevel::State::Activated);
                    }
                });
                tl.send_pending_configure();
            }
        }

        if let Some(surface) = target_toplevel {
            self.focus_surface(Some(surface), serial);
        }
    }

    pub fn focus_surface(&mut self, surface: Option<WlSurface>, serial: Serial) {
        if let Some(keyboard) = self.seat.get_keyboard() {
            keyboard.set_focus(self, surface, serial);
        }
    }

    pub fn close_focused_window(&mut self) {
        if let Some(keyboard) = self.seat.get_keyboard()
            && let Some(focused) = keyboard.current_focus()
        {
            let window = self
                .space
                .elements()
                .find(|w| w.wl_surface().as_deref() == Some(&focused))
                .cloned();
            if let Some(w) = window
                && let Some(tl) = w.toplevel()
            {
                tl.send_close();
                return;
            }
        }
        if let Some(top_win) = self.space.elements().last().cloned()
            && let Some(tl) = top_win.toplevel()
        {
            tl.send_close();
        }
    }

    pub fn spawn_client(&self, args: Vec<String>) {
        let Some((prog, rest)) = args.split_first() else {
            return;
        };
        let mut cmd = Command::new(prog);
        cmd.args(rest)
            .env("WAYLAND_DISPLAY", &self.socket_name)
            .env("MOZ_ENABLE_WAYLAND", "1")
            .env("OZONE_PLATFORM", "wayland")
            .env("ELECTRON_OZONE_PLATFORM_HINT", "auto")
            .env("QT_QPA_PLATFORM", "wayland")
            .env("GDK_BACKEND", "wayland")
            .env_remove("DISPLAY")
            .env_remove("HYPRLAND_INSTANCE_SIGNATURE");
        if let Err(err) = cmd.spawn() {
            tracing::warn!(prog, ?err, "Failed to spawn client");
        }
    }

    pub fn spawn_terminal(&self) {
        let env_term = std::env::var("TERMINAL").ok();
        let cmd = resolve_terminal_command(env_term.as_deref(), bin_in_path);
        self.spawn_client(cmd);
    }

    pub fn spawn_browser(&self) {
        let cmd = resolve_browser_command(bin_in_path, flatpak_app_installed);
        self.spawn_client(cmd);
    }

    pub fn shutdown(&mut self) {
        self.running = false;
        self.loop_signal.stop();
    }
}

pub fn new_client_state() -> Arc<ClientState> {
    Arc::new(ClientState::default())
}

pub fn attach_wayland_sources(
    event_loop: &mut smithay::reexports::calloop::EventLoop<'static, BlackspaceState>,
    display: Display<BlackspaceState>,
    requested_socket: Option<&str>,
) -> Result<(String, std::rc::Rc<std::cell::RefCell<Display<BlackspaceState>>>), Box<dyn std::error::Error>>
{
    use std::cell::RefCell;
    use std::os::unix::io::AsFd;
    use std::rc::Rc;
    use smithay::reexports::calloop::{Interest, Mode, PostAction, generic::Generic};
    use smithay::reexports::wayland_server::ListeningSocket;

    let listener = match requested_socket {
        Some(name) => ListeningSocket::bind(name)?,
        None => ListeningSocket::bind_auto("paisho-bs", 1..=64)?,
    };
    let sock_name = listener
        .socket_name()
        .and_then(|s| s.to_str())
        .ok_or("Invalid Wayland socket name")?
        .to_string();

    let dh = display.handle();
    event_loop.handle().insert_source(
        Generic::new(listener, Interest::READ, Mode::Level),
        move |_, socket, state| {
            let mut dh = dh.clone();
            while let Ok(Some(stream)) = socket.accept() {
                if let Err(err) = dh.insert_client(stream, new_client_state()) {
                    tracing::warn!(?err, "Failed to insert Wayland client");
                }
            }
            state.space.refresh();
            Ok(PostAction::Continue)
        },
    )?;

    let display_fd = display.as_fd().try_clone_to_owned()?;
    let display_rc = Rc::new(RefCell::new(display));
    let display_cb = display_rc.clone();
    event_loop.handle().insert_source(
        Generic::new(display_fd, Interest::READ, Mode::Level),
        move |_, _, state| {
            let mut d = display_cb.borrow_mut();
            if let Err(err) = d.dispatch_clients(state) {
                tracing::warn!(?err, "Error dispatching Wayland clients");
            }
            let _ = d.flush_clients();
            Ok(PostAction::Continue)
        },
    )?;

    Ok((sock_name, display_rc))
}

pub fn signal_ready(socket_name: &str) {
    use std::io::Write;
    println!("PAISHO_COMPOSITOR_READY={socket_name}");
    let _ = std::io::stdout().flush();
}

