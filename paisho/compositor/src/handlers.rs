use std::os::unix::io::OwnedFd;

use smithay::{
    backend::allocator::dmabuf::Dmabuf,
    backend::renderer::utils::on_commit_buffer_handler,
    delegate_compositor, delegate_data_control, delegate_data_device, delegate_dmabuf,
    delegate_layer_shell, delegate_output, delegate_seat, delegate_shm, delegate_xdg_decoration,
    delegate_xdg_shell,
    desktop::{LayerSurface, PopupKind, Window, layer_map_for_output},
    input::{Seat, SeatHandler, SeatState, pointer::CursorImageStatus},
    reexports::wayland_protocols::xdg::decoration::zv1::server::zxdg_toplevel_decoration_v1,
    reexports::wayland_protocols::xdg::shell::server::xdg_toplevel,
    reexports::wayland_server::{
        Client,
        protocol::{wl_buffer, wl_output::WlOutput, wl_seat, wl_surface::WlSurface},
    },
    utils::SERIAL_COUNTER,
    wayland::{
        buffer::BufferHandler,
        compositor::{CompositorClientState, CompositorHandler, CompositorState, get_parent, is_sync_subsurface},
        dmabuf::{DmabufGlobal, DmabufHandler, DmabufState, ImportNotifier},
        output::OutputHandler,
        seat::WaylandFocus,
        selection::{
            SelectionHandler,
            data_device::{
                ClientDndGrabHandler, DataDeviceHandler, DataDeviceState, ServerDndGrabHandler,
            },
            wlr_data_control::{DataControlHandler, DataControlState},
        },
        shell::{
            wlr_layer::{
                Layer, LayerSurface as WlrLayerSurface,
                WlrLayerShellHandler, WlrLayerShellState,
            },
            xdg::{
                PopupSurface, PositionerState, ToplevelSurface, XdgShellHandler, XdgShellState,
                decoration::XdgDecorationHandler,
            },
        },
        shm::{ShmHandler, ShmState},
    },
};

use crate::{
    config::compute_window_origin,
    input::{MoveSurfaceGrab, ResizeSurfaceGrab},
    state::{BlackspaceState, ClientState},
};

impl BufferHandler for BlackspaceState {
    fn buffer_destroyed(&mut self, _buffer: &wl_buffer::WlBuffer) {}
}

impl CompositorHandler for BlackspaceState {
    fn compositor_state(&mut self) -> &mut CompositorState {
        &mut self.compositor_state
    }

    fn client_compositor_state<'a>(&self, client: &'a Client) -> &'a CompositorClientState {
        &client.get_data::<ClientState>().unwrap().compositor_state
    }

    fn commit(&mut self, surface: &WlSurface) {
        on_commit_buffer_handler::<Self>(surface);
        if is_sync_subsurface(surface) {
            return;
        }
        self.dirty = true;

        let mut root = surface.clone();
        while let Some(parent) = get_parent(&root) {
            root = parent;
        }

        // 1. Handle popup commits
        self.popups.commit(surface);

        // 2. Handle xdg toplevel commits
        let matched_window = self
            .space
            .elements()
            .find(|w| w.wl_surface().as_deref() == Some(&root))
            .cloned();

        if let Some(window) = matched_window {
            window.on_commit();
            if let Some(toplevel) = window.toplevel() {
                let initial_done = smithay::wayland::compositor::with_states(
                    toplevel.wl_surface(),
                    |states| {
                        states
                            .data_map
                            .get::<smithay::wayland::shell::xdg::XdgToplevelSurfaceData>()
                            .is_some_and(|d| d.lock().unwrap_or_else(|e| e.into_inner()).initial_configure_sent)
                    },
                );
                if !initial_done {
                    toplevel.send_configure();
                } else {
                    let cur_loc = self.space.element_location(&window);
                    let geo = window.geometry();
                    if cur_loc.is_none() && geo.size.w > 0 && geo.size.h > 0 {
                        let (out_w, out_h) = self.output_bounds();
                        let origin = compute_window_origin(
                            geo.size.w,
                            geo.size.h,
                            out_w,
                            out_h,
                            self.spawn_count,
                        );
                        self.spawn_count = self.spawn_count.wrapping_add(1);
                        self.space.map_element(window.clone(), origin, true);
                        self.focus_window(&window, SERIAL_COUNTER.next_serial());
                    }
                }
            }
            return;
        }

        // 3. Handle layer-shell commits across all outputs
        let outputs: Vec<_> = self.space.outputs().cloned().collect();
        for output in outputs {
            let mut layer_surface = None;
            {
                let map = layer_map_for_output(&output);
                if let Some(ls) = map.layers().find(|l| l.wl_surface() == &root).cloned() {
                    layer_surface = Some(ls);
                }
            }
            if let Some(ls) = layer_surface {
                let initial_done = smithay::wayland::compositor::with_states(
                    ls.wl_surface(),
                    |states| {
                        states
                            .data_map
                            .get::<smithay::wayland::shell::wlr_layer::LayerSurfaceData>()
                            .is_some_and(|d| d.lock().unwrap_or_else(|e| e.into_inner()).initial_configure_sent)
                    },
                );
                if !initial_done {
                    let mut map = layer_map_for_output(&output);
                    map.arrange();
                    drop(map);
                    ls.layer_surface().send_configure();
                } else {
                    let mut map = layer_map_for_output(&output);
                    map.arrange();
                }
                break;
            }
        }
    }
}

impl XdgShellHandler for BlackspaceState {
    fn xdg_shell_state(&mut self) -> &mut XdgShellState {
        &mut self.xdg_shell_state
    }

    fn new_toplevel(&mut self, surface: ToplevelSurface) {
        surface.with_pending_state(|state| {
            state.states.set(xdg_toplevel::State::Activated);
        });
        let window = Window::new_wayland_window(surface.clone());
        let (out_w, out_h) = self.output_bounds();
        let origin = compute_window_origin(660, 480, out_w, out_h, self.spawn_count);
        self.spawn_count = self.spawn_count.wrapping_add(1);
        self.space.map_element(window.clone(), origin, true);
        self.dirty = true;
        surface.send_configure();
        self.focus_window(&window, SERIAL_COUNTER.next_serial());
    }

    fn new_popup(&mut self, surface: PopupSurface, _positioner: PositionerState) {
        if let Err(err) = self.popups.track_popup(PopupKind::Xdg(surface.clone())) {
            tracing::warn!(?err, "Failed to track xdg popup");
        }
        if let Err(err) = surface.send_configure() {
            tracing::warn!(?err, "Failed to configure xdg popup");
        }
    }

    fn toplevel_destroyed(&mut self, surface: ToplevelSurface) {
        let found = self
            .space
            .elements()
            .find(|w| w.toplevel().is_some_and(|t| t == &surface))
            .cloned();
        if let Some(w) = found {
            self.space.unmap_elem(&w);
            self.dirty = true;
        }
        if let Some(next) = self.space.elements().last().cloned() {
            self.focus_window(&next, SERIAL_COUNTER.next_serial());
        } else {
            self.focus_surface(None, SERIAL_COUNTER.next_serial());
        }
    }

    fn move_request(&mut self, surface: ToplevelSurface, seat: wl_seat::WlSeat, serial: smithay::utils::Serial) {
        let Some(seat) = Seat::from_resource(&seat) else {
            return;
        };
        let Some(pointer) = seat.get_pointer() else {
            return;
        };
        let Some(window) = self
            .space
            .elements()
            .find(|w| w.toplevel().is_some_and(|t| t == &surface))
            .cloned()
        else {
            return;
        };
        let initial_window_location = self.space.element_location(&window).unwrap_or_default();
        let start_data = smithay::input::pointer::GrabStartData {
            focus: None,
            button: crate::input::BTN_LEFT,
            location: self.pointer_location,
        };
        pointer.set_grab(
            self,
            MoveSurfaceGrab {
                start_data,
                window,
                initial_window_location,
            },
            serial,
            smithay::input::pointer::Focus::Clear,
        );
    }

    fn resize_request(
        &mut self,
        surface: ToplevelSurface,
        seat: wl_seat::WlSeat,
        serial: smithay::utils::Serial,
        _edges: xdg_toplevel::ResizeEdge,
    ) {
        let Some(seat) = Seat::from_resource(&seat) else {
            return;
        };
        let Some(pointer) = seat.get_pointer() else {
            return;
        };
        let Some(window) = self
            .space
            .elements()
            .find(|w| w.toplevel().is_some_and(|t| t == &surface))
            .cloned()
        else {
            return;
        };
        let initial_window_size = window.geometry().size;
        let start_data = smithay::input::pointer::GrabStartData {
            focus: None,
            button: crate::input::BTN_RIGHT,
            location: self.pointer_location,
        };
        pointer.set_grab(
            self,
            ResizeSurfaceGrab {
                start_data,
                window,
                initial_window_size,
            },
            serial,
            smithay::input::pointer::Focus::Clear,
        );
    }

    fn grab(&mut self, _surface: PopupSurface, _seat: wl_seat::WlSeat, _serial: smithay::utils::Serial) {}

    fn reposition_request(
        &mut self,
        surface: PopupSurface,
        positioner: PositionerState,
        token: u32,
    ) {
        surface.with_pending_state(|state| {
            state.geometry = positioner.get_geometry();
            state.positioner = positioner;
        });
        surface.send_repositioned(token);
    }
}

impl XdgDecorationHandler for BlackspaceState {
    fn new_decoration(&mut self, toplevel: ToplevelSurface) {
        toplevel.with_pending_state(|state| {
            state.decoration_mode = Some(zxdg_toplevel_decoration_v1::Mode::ClientSide);
        });
        toplevel.send_configure();
    }

    fn request_mode(
        &mut self,
        toplevel: ToplevelSurface,
        _mode: zxdg_toplevel_decoration_v1::Mode,
    ) {
        toplevel.with_pending_state(|state| {
            state.decoration_mode = Some(zxdg_toplevel_decoration_v1::Mode::ClientSide);
        });
        toplevel.send_configure();
    }

    fn unset_mode(&mut self, toplevel: ToplevelSurface) {
        toplevel.with_pending_state(|state| {
            state.decoration_mode = Some(zxdg_toplevel_decoration_v1::Mode::ClientSide);
        });
        toplevel.send_configure();
    }
}

impl WlrLayerShellHandler for BlackspaceState {
    fn shell_state(&mut self) -> &mut WlrLayerShellState {
        &mut self.layer_shell_state
    }

    fn new_layer_surface(
        &mut self,
        surface: WlrLayerSurface,
        output: Option<WlOutput>,
        _layer: Layer,
        namespace: String,
    ) {
        let target_output = output
            .as_ref()
            .and_then(smithay::output::Output::from_resource)
            .or_else(|| self.primary_output());
        let Some(out) = target_output else {
            return;
        };

        let desktop_layer = LayerSurface::new(surface, namespace.clone());
        let wl_surf = desktop_layer.wl_surface().clone();
        let mut map = layer_map_for_output(&out);
        if let Err(err) = map.map_layer(&desktop_layer) {
            tracing::warn!(namespace, ?err, "Failed to map layer surface");
            return;
        }
        map.arrange();
        drop(map);
        self.dirty = true;

        if desktop_layer.can_receive_keyboard_focus() {
            self.focus_surface(Some(wl_surf), SERIAL_COUNTER.next_serial());
        }
    }

    fn new_popup(&mut self, _parent: WlrLayerSurface, popup: PopupSurface) {
        let _ = self.popups.track_popup(PopupKind::Xdg(popup.clone()));
        let _ = popup.send_configure();
    }

    fn layer_destroyed(&mut self, surface: WlrLayerSurface) {
        let outputs: Vec<_> = self.space.outputs().cloned().collect();
        for out in outputs {
            let mut map = layer_map_for_output(&out);
            let found = map
                .layers()
                .find(|l| l.layer_surface() == &surface)
                .cloned();
            if let Some(layer) = found {
                map.unmap_layer(&layer);
                map.arrange();
                self.dirty = true;
            }
        }
    }
}

impl ShmHandler for BlackspaceState {
    fn shm_state(&self) -> &ShmState {
        &self.shm_state
    }
}

impl OutputHandler for BlackspaceState {}

impl SelectionHandler for BlackspaceState {
    type SelectionUserData = ();
}

impl DataDeviceHandler for BlackspaceState {
    fn data_device_state(&self) -> &DataDeviceState {
        &self.data_device_state
    }
}

impl DataControlHandler for BlackspaceState {
    fn data_control_state(&self) -> &DataControlState {
        &self.data_control_state
    }
}

impl ClientDndGrabHandler for BlackspaceState {}
impl ServerDndGrabHandler for BlackspaceState {
    fn send(&mut self, _mime_type: String, _fd: OwnedFd, _seat: Seat<Self>) {}
}

impl DmabufHandler for BlackspaceState {
    fn dmabuf_state(&mut self) -> &mut DmabufState {
        &mut self.dmabuf_state
    }

    fn dmabuf_imported(
        &mut self,
        _global: &DmabufGlobal,
        dmabuf: Dmabuf,
        notifier: ImportNotifier,
    ) {
        let ok = if let Some(ref mut importer) = self.dmabuf_importer {
            importer(&dmabuf)
        } else {
            false
        };
        if ok {
            let _ = notifier.successful::<Self>();
        } else {
            notifier.failed();
        }
    }
}

impl SeatHandler for BlackspaceState {
    type KeyboardFocus = WlSurface;
    type PointerFocus = WlSurface;
    type TouchFocus = WlSurface;

    fn seat_state(&mut self) -> &mut SeatState<Self> {
        &mut self.seat_state
    }

    fn focus_changed(&mut self, _seat: &Seat<Self>, _focused: Option<&WlSurface>) {}

    fn cursor_image(&mut self, _seat: &Seat<Self>, image: CursorImageStatus) {
        self.cursor_status = image;
    }
}

delegate_compositor!(BlackspaceState);
delegate_xdg_shell!(BlackspaceState);
delegate_xdg_decoration!(BlackspaceState);
delegate_layer_shell!(BlackspaceState);
delegate_shm!(BlackspaceState);
delegate_output!(BlackspaceState);
delegate_dmabuf!(BlackspaceState);
delegate_data_device!(BlackspaceState);
delegate_data_control!(BlackspaceState);
delegate_seat!(BlackspaceState);
