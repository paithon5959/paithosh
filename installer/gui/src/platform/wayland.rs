use crate::fonts::FontEngine;
use crate::gpu::WaylandGpuRenderer;
use crate::icons::IconCache;
use crate::platform::{CursorKind, DisplayBackend, WindowEvent};
use crate::render::{rgba_to_bgra_into, DrawCmd};
use crate::xkb::{KeyEventKind, KeyTranslator};
use std::fs::File;
use std::os::fd::{AsFd, AsRawFd, FromRawFd, OwnedFd, RawFd};
use std::time::Instant;
use wayland_client::protocol::{
    wl_buffer, wl_callback, wl_compositor, wl_keyboard, wl_pointer, wl_registry, wl_seat, wl_shm,
    wl_shm_pool, wl_surface,
};
use wayland_client::{Connection, Dispatch, EventQueue, Proxy, QueueHandle, WEnum, delegate_noop};
use wayland_protocols::wp::cursor_shape::v1::client::{
    wp_cursor_shape_device_v1, wp_cursor_shape_manager_v1,
};
use wayland_protocols::wp::fractional_scale::v1::client::{
    wp_fractional_scale_manager_v1, wp_fractional_scale_v1,
};
use wayland_protocols::wp::viewporter::client::{wp_viewport, wp_viewporter};
use wayland_protocols::xdg::shell::client::{xdg_surface, xdg_toplevel, xdg_wm_base};
use wayland_protocols_wlr::layer_shell::v1::client::{zwlr_layer_shell_v1, zwlr_layer_surface_v1};

struct ShmBuf {
    _file: File,
    ptr: *mut u8,
    len: usize,
    _pool: wl_shm_pool::WlShmPool,
    buffer: wl_buffer::WlBuffer,
    width: u32,
    height: u32,
    busy: bool,
}

impl Drop for ShmBuf {
    fn drop(&mut self) {
        unsafe {
            if !self.ptr.is_null() && self.len > 0 {
                libc::munmap(self.ptr as *mut libc::c_void, self.len);
            }
        }
    }
}

fn create_shm_file(size: usize) -> Result<File, String> {
    let fd: RawFd = unsafe { libc::memfd_create(c"paithosh-installer".as_ptr(), libc::MFD_CLOEXEC) };
    let owned = if fd >= 0 {
        unsafe { OwnedFd::from_raw_fd(fd) }
    } else {
        let dir = std::env::var_os("XDG_RUNTIME_DIR")
            .map(std::path::PathBuf::from)
            .unwrap_or_else(std::env::temp_dir);
        let path = dir.join(format!("paithosh-shm-{}", std::process::id()));
        let f = std::fs::OpenOptions::new()
            .read(true)
            .write(true)
            .create(true)
            .truncate(true)
            .open(&path)
            .map_err(|e| format!("Failed to create shm file: {e}"))?;
        let _ = std::fs::remove_file(&path);
        f.into()
    };
    let file = File::from(owned);
    file.set_len(size as u64)
        .map_err(|e| format!("Failed to size shm file: {e}"))?;
    Ok(file)
}

struct WaylandState {
    compositor: Option<wl_compositor::WlCompositor>,
    shm: Option<wl_shm::WlShm>,
    layer_shell: Option<zwlr_layer_shell_v1::ZwlrLayerShellV1>,
    xdg_wm_base: Option<xdg_wm_base::XdgWmBase>,
    viewporter: Option<wp_viewporter::WpViewporter>,
    frac_scale_mgr: Option<wp_fractional_scale_manager_v1::WpFractionalScaleManagerV1>,
    cursor_shape_mgr: Option<wp_cursor_shape_manager_v1::WpCursorShapeManagerV1>,
    seat: Option<wl_seat::WlSeat>,
    pointer: Option<wl_pointer::WlPointer>,
    keyboard: Option<wl_keyboard::WlKeyboard>,
    cursor_device: Option<wp_cursor_shape_device_v1::WpCursorShapeDeviceV1>,
    surface: Option<wl_surface::WlSurface>,
    viewport: Option<wp_viewport::WpViewport>,
    _frac_scale: Option<wp_fractional_scale_v1::WpFractionalScaleV1>,
    _layer_surface: Option<zwlr_layer_surface_v1::ZwlrLayerSurfaceV1>,
    _xdg_surface: Option<xdg_surface::XdgSurface>,
    xdg_toplevel: Option<xdg_toplevel::XdgToplevel>,

    standalone: bool,
    configured: bool,
    logical_w: u32,
    logical_h: u32,
    scale: f32,
    pointer_x: f32,
    pointer_y: f32,
    last_pointer_serial: u32,
    current_cursor: CursorKind,
    key_translator: KeyTranslator,
    events: Vec<WindowEvent>,
    buffers: [Option<ShmBuf>; 2],
    frame_pending: bool,
    repeat_rate: i32,
    repeat_delay: i32,
    held_key: Option<(u32, Instant, bool)>,
}

impl WaylandState {
    fn new() -> Self {
        Self {
            compositor: None,
            shm: None,
            layer_shell: None,
            xdg_wm_base: None,
            viewporter: None,
            frac_scale_mgr: None,
            cursor_shape_mgr: None,
            seat: None,
            pointer: None,
            keyboard: None,
            cursor_device: None,
            surface: None,
            viewport: None,
            _frac_scale: None,
            _layer_surface: None,
            _xdg_surface: None,
            xdg_toplevel: None,
            standalone: false,
            configured: false,
            logical_w: 980,
            logical_h: 660,
            scale: 1.0,
            pointer_x: 0.0,
            pointer_y: 0.0,
            last_pointer_serial: 0,
            current_cursor: CursorKind::Default,
            key_translator: KeyTranslator::new(),
            events: Vec::new(),
            buffers: [None, None],
            frame_pending: false,
            repeat_rate: 25,
            repeat_delay: 400,
            held_key: None,
        }
    }

    fn apply_cursor(&self) {
        if let Some(ref dev) = self.cursor_device
            && self.last_pointer_serial != 0
        {
            let shape = match self.current_cursor {
                CursorKind::Default => wp_cursor_shape_device_v1::Shape::Default,
                CursorKind::Pointer => wp_cursor_shape_device_v1::Shape::Pointer,
                CursorKind::Text => wp_cursor_shape_device_v1::Shape::Text,
            };
            dev.set_shape(self.last_pointer_serial, shape);
        }
    }
}

delegate_noop!(WaylandState: ignore wl_compositor::WlCompositor);
delegate_noop!(WaylandState: ignore wl_shm::WlShm);
delegate_noop!(WaylandState: ignore wl_shm_pool::WlShmPool);
delegate_noop!(WaylandState: ignore wl_surface::WlSurface);
delegate_noop!(WaylandState: ignore zwlr_layer_shell_v1::ZwlrLayerShellV1);
delegate_noop!(WaylandState: ignore wp_viewporter::WpViewporter);
delegate_noop!(WaylandState: ignore wp_viewport::WpViewport);
delegate_noop!(WaylandState: ignore wp_fractional_scale_manager_v1::WpFractionalScaleManagerV1);
delegate_noop!(WaylandState: ignore wp_cursor_shape_manager_v1::WpCursorShapeManagerV1);
delegate_noop!(WaylandState: ignore wp_cursor_shape_device_v1::WpCursorShapeDeviceV1);

impl Dispatch<wl_registry::WlRegistry, ()> for WaylandState {
    fn event(
        state: &mut Self,
        reg: &wl_registry::WlRegistry,
        event: wl_registry::Event,
        _: &(),
        _: &Connection,
        qh: &QueueHandle<Self>,
    ) {
        if let wl_registry::Event::Global { name, interface, version } = event {
            match interface.as_str() {
                "wl_compositor" => {
                    state.compositor = Some(reg.bind(name, version.min(5), qh, ()));
                }
                "wl_shm" => {
                    state.shm = Some(reg.bind(name, version.min(1), qh, ()));
                }
                "zwlr_layer_shell_v1" => {
                    state.layer_shell = Some(reg.bind(name, version.min(4), qh, ()));
                }
                "xdg_wm_base" => {
                    state.xdg_wm_base = Some(reg.bind(name, version.min(5), qh, ()));
                }
                "wp_viewporter" => {
                    state.viewporter = Some(reg.bind(name, version.min(1), qh, ()));
                }
                "wp_fractional_scale_manager_v1" => {
                    state.frac_scale_mgr = Some(reg.bind(name, version.min(1), qh, ()));
                }
                "wp_cursor_shape_manager_v1" => {
                    state.cursor_shape_mgr = Some(reg.bind(name, version.min(1), qh, ()));
                }
                "wl_seat" => {
                    state.seat = Some(reg.bind(name, version.min(7), qh, ()));
                }
                _ => {}
            }
        }
    }
}

impl Dispatch<wl_callback::WlCallback, ()> for WaylandState {
    fn event(
        state: &mut Self,
        _: &wl_callback::WlCallback,
        event: wl_callback::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        if let wl_callback::Event::Done { .. } = event {
            state.frame_pending = false;
        }
    }
}

impl Dispatch<wl_buffer::WlBuffer, usize> for WaylandState {
    fn event(
        state: &mut Self,
        _: &wl_buffer::WlBuffer,
        event: wl_buffer::Event,
        idx: &usize,
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        if let wl_buffer::Event::Release = event
            && let Some(Some(buf)) = state.buffers.get_mut(*idx)
        {
            buf.busy = false;
        }
    }
}

impl Dispatch<zwlr_layer_surface_v1::ZwlrLayerSurfaceV1, ()> for WaylandState {
    fn event(
        state: &mut Self,
        ls: &zwlr_layer_surface_v1::ZwlrLayerSurfaceV1,
        event: zwlr_layer_surface_v1::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        match event {
            zwlr_layer_surface_v1::Event::Configure { serial, width, height } => {
                ls.ack_configure(serial);
                if width > 0 {
                    state.logical_w = width;
                }
                if height > 0 {
                    state.logical_h = height;
                }
                state.configured = true;
                state.events.push(WindowEvent::Resized {
                    logical_w: state.logical_w,
                    logical_h: state.logical_h,
                    scale: state.scale,
                });
            }
            zwlr_layer_surface_v1::Event::Closed => {
                state.events.push(WindowEvent::CloseRequested);
            }
            _ => {}
        }
    }
}

impl Dispatch<xdg_wm_base::XdgWmBase, ()> for WaylandState {
    fn event(
        _: &mut Self,
        wm: &xdg_wm_base::XdgWmBase,
        event: xdg_wm_base::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        if let xdg_wm_base::Event::Ping { serial } = event {
            wm.pong(serial);
        }
    }
}

impl Dispatch<xdg_surface::XdgSurface, ()> for WaylandState {
    fn event(
        state: &mut Self,
        xs: &xdg_surface::XdgSurface,
        event: xdg_surface::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        if let xdg_surface::Event::Configure { serial } = event {
            xs.ack_configure(serial);
            state.configured = true;
            state.events.push(WindowEvent::Resized {
                logical_w: state.logical_w,
                logical_h: state.logical_h,
                scale: state.scale,
            });
        }
    }
}

impl Dispatch<xdg_toplevel::XdgToplevel, ()> for WaylandState {
    fn event(
        state: &mut Self,
        _: &xdg_toplevel::XdgToplevel,
        event: xdg_toplevel::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        match event {
            xdg_toplevel::Event::Configure { width, height, .. } => {
                if width > 0 {
                    state.logical_w = width as u32;
                }
                if height > 0 {
                    state.logical_h = height as u32;
                }
            }
            xdg_toplevel::Event::Close => {
                state.events.push(WindowEvent::CloseRequested);
            }
            _ => {}
        }
    }
}

impl Dispatch<wp_fractional_scale_v1::WpFractionalScaleV1, ()> for WaylandState {
    fn event(
        state: &mut Self,
        _: &wp_fractional_scale_v1::WpFractionalScaleV1,
        event: wp_fractional_scale_v1::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        if let wp_fractional_scale_v1::Event::PreferredScale { scale } = event {
            let next = (scale as f32 / 120.0).clamp(0.5, 4.0);
            if (next - state.scale).abs() > 0.01 {
                state.scale = next;
                state.events.push(WindowEvent::Resized {
                    logical_w: state.logical_w,
                    logical_h: state.logical_h,
                    scale: state.scale,
                });
            }
        }
    }
}

impl Dispatch<wl_seat::WlSeat, ()> for WaylandState {
    fn event(
        state: &mut Self,
        seat: &wl_seat::WlSeat,
        event: wl_seat::Event,
        _: &(),
        _: &Connection,
        qh: &QueueHandle<Self>,
    ) {
        if let wl_seat::Event::Capabilities { capabilities: WEnum::Value(caps) } = event {
            if caps.contains(wl_seat::Capability::Pointer) && state.pointer.is_none() {
                let ptr = seat.get_pointer(qh, ());
                if let Some(ref mgr) = state.cursor_shape_mgr {
                    state.cursor_device = Some(mgr.get_pointer(&ptr, qh, ()));
                }
                state.pointer = Some(ptr);
            }
            if caps.contains(wl_seat::Capability::Keyboard) && state.keyboard.is_none() {
                state.keyboard = Some(seat.get_keyboard(qh, ()));
            }
        }
    }
}

impl Dispatch<wl_pointer::WlPointer, ()> for WaylandState {
    fn event(
        state: &mut Self,
        _: &wl_pointer::WlPointer,
        event: wl_pointer::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        match event {
            wl_pointer::Event::Enter { serial, surface_x, surface_y, .. } => {
                state.last_pointer_serial = serial;
                state.pointer_x = surface_x as f32;
                state.pointer_y = surface_y as f32;
                state.apply_cursor();
                state.events.push(WindowEvent::PointerMove(state.pointer_x, state.pointer_y));
            }
            wl_pointer::Event::Motion { surface_x, surface_y, .. } => {
                state.pointer_x = surface_x as f32;
                state.pointer_y = surface_y as f32;
                state.events.push(WindowEvent::PointerMove(state.pointer_x, state.pointer_y));
            }
            wl_pointer::Event::Button { serial, button, state: WEnum::Value(bs), .. } => {
                state.last_pointer_serial = serial;
                if button == 0x110 {
                    state.events.push(WindowEvent::PointerButton {
                        x: state.pointer_x,
                        y: state.pointer_y,
                        pressed: bs == wl_pointer::ButtonState::Pressed,
                    });
                }
            }
            wl_pointer::Event::Axis { axis: WEnum::Value(wl_pointer::Axis::VerticalScroll), value, .. } => {
                state.events.push(WindowEvent::Scroll(state.pointer_x, state.pointer_y, value as f32 * 3.0));
            }
            _ => {}
        }
    }
}

impl Dispatch<wl_keyboard::WlKeyboard, ()> for WaylandState {
    fn event(
        state: &mut Self,
        _: &wl_keyboard::WlKeyboard,
        event: wl_keyboard::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        match event {
            wl_keyboard::Event::Keymap { format: WEnum::Value(wl_keyboard::KeymapFormat::XkbV1), fd, size } => {
                let len = size as usize;
                if len == 0 {
                    return;
                }
                let ptr = unsafe {
                    libc::mmap(
                        std::ptr::null_mut(),
                        len,
                        libc::PROT_READ,
                        libc::MAP_PRIVATE,
                        fd.as_raw_fd(),
                        0,
                    )
                };
                if ptr != libc::MAP_FAILED {
                    let slice = unsafe { std::slice::from_raw_parts(ptr as *const u8, len) };
                    let valid_len = slice.iter().position(|&b| b == 0).unwrap_or(len);
                    if let Ok(s) = std::str::from_utf8(&slice[..valid_len]) {
                        state.key_translator.set_keymap_string(s);
                    }
                    unsafe {
                        libc::munmap(ptr, len);
                    }
                }
            }
            wl_keyboard::Event::Modifiers { mods_depressed, mods_latched, mods_locked, group, .. } => {
                state.key_translator.update_modifiers(mods_depressed, mods_latched, mods_locked, group);
            }
            wl_keyboard::Event::RepeatInfo { rate, delay } => {
                state.repeat_rate = rate;
                state.repeat_delay = delay;
            }
            wl_keyboard::Event::Key { key, state: WEnum::Value(ks), .. } => {
                let pressed = ks == wl_keyboard::KeyState::Pressed;
                state.key_translator.update_fallback_mod_key(key, pressed);
                if pressed {
                    let kind = state.key_translator.translate_evdev(key);
                    if !matches!(kind, KeyEventKind::None) {
                        state.events.push(WindowEvent::Key(kind));
                    }
                    if state.repeat_rate > 0 {
                        state.held_key = Some((key, Instant::now(), false));
                    }
                } else if let Some((hk, _, _)) = state.held_key
                    && hk == key
                {
                    state.held_key = None;
                }
            }
            wl_keyboard::Event::Leave { .. } => {
                state.held_key = None;
            }
            _ => {}
        }
    }
}

pub struct WaylandBackend {
    // Drop GPU/EGL resources BEFORE `state` (wl_surface) and `conn` (wl_display)!
    gpu: Option<WaylandGpuRenderer>,
    state: WaylandState,
    queue: EventQueue<WaylandState>,
    conn: Connection,
}

impl WaylandBackend {
    pub fn connect() -> Result<Self, String> {
        let conn = Connection::connect_to_env().map_err(|e| format!("Wayland connect failed: {e}"))?;
        let mut queue: EventQueue<WaylandState> = conn.new_event_queue();
        let qh = queue.handle();
        let display = conn.display();
        let _reg = display.get_registry(&qh, ());

        let mut state = WaylandState::new();
        queue.roundtrip(&mut state).map_err(|e| format!("Wayland roundtrip failed: {e}"))?;

        let compositor = state.compositor.clone().ok_or("Missing wl_compositor")?;
        if state.shm.is_none() {
            return Err("Missing wl_shm".to_string());
        }

        let surface = compositor.create_surface(&qh, ());
        if let Some(ref vp_mgr) = state.viewporter {
            state.viewport = Some(vp_mgr.get_viewport(&surface, &qh, ()));
        }
        if let Some(ref fs_mgr) = state.frac_scale_mgr {
            state._frac_scale = Some(fs_mgr.get_fractional_scale(&surface, &qh, ()));
        }

        if let Some(ref ls_mgr) = state.layer_shell {
            let ls = ls_mgr.get_layer_surface(
                &surface,
                None,
                zwlr_layer_shell_v1::Layer::Overlay,
                "paithosh-installer".to_string(),
                &qh,
                (),
            );
            ls.set_anchor(
                zwlr_layer_surface_v1::Anchor::Top
                    | zwlr_layer_surface_v1::Anchor::Bottom
                    | zwlr_layer_surface_v1::Anchor::Left
                    | zwlr_layer_surface_v1::Anchor::Right,
            );
            ls.set_exclusive_zone(-1);
            ls.set_keyboard_interactivity(zwlr_layer_surface_v1::KeyboardInteractivity::Exclusive);
            state._layer_surface = Some(ls);
            state.standalone = false;
        } else if let Some(ref wm) = state.xdg_wm_base {
            let xs = wm.get_xdg_surface(&surface, &qh, ());
            let top = xs.get_toplevel(&qh, ());
            top.set_title("Paithosh Installer".to_string());
            top.set_app_id("paithosh-installer".to_string());
            top.set_min_size(760, 520);
            state._xdg_surface = Some(xs);
            state.xdg_toplevel = Some(top);
            state.standalone = true;
            state.logical_w = 980;
            state.logical_h = 660;
        } else {
            return Err("Neither zwlr_layer_shell_v1 nor xdg_wm_base available".to_string());
        }

        state.surface = Some(surface);
        state.surface.as_ref().unwrap().commit();
        queue.roundtrip(&mut state).map_err(|e| format!("Wayland configure roundtrip failed: {e}"))?;

        let gpu = if std::env::var("PAITHOSH_FORCE_CPU").as_deref() == Ok("1") {
            None
        } else {
            let dpy_ptr = conn.backend().display_ptr() as *mut std::ffi::c_void;
            let surf_ptr = state.surface.as_ref().unwrap().id().as_ptr() as *mut std::ffi::c_void;
            let pw = ((state.logical_w as f32 * state.scale).round() as u32).max(1);
            let ph = ((state.logical_h as f32 * state.scale).round() as u32).max(1);
            WaylandGpuRenderer::new(dpy_ptr, surf_ptr, pw, ph).ok()
        };

        Ok(Self { conn, queue, state, gpu })
    }

    fn pump_key_repeat(&mut self) {
        if let Some((hk, ref mut last_t, ref mut started)) = self.state.held_key
            && self.state.repeat_rate > 0
        {
            let thresh_ms = if *started {
                1000 / self.state.repeat_rate.max(1)
            } else {
                self.state.repeat_delay.max(50)
            };
            if last_t.elapsed().as_millis() as i32 >= thresh_ms {
                *last_t = Instant::now();
                *started = true;
                let kind = self.state.key_translator.translate_evdev(hk);
                if !matches!(kind, KeyEventKind::None) {
                    self.state.events.push(kind_to_event(kind));
                }
            }
        }
    }
}

impl DisplayBackend for WaylandBackend {
    fn is_standalone_window(&self) -> bool {
        self.state.standalone
    }

    fn uses_gpu(&self) -> bool {
        self.gpu.is_some()
    }

    fn can_present(&self) -> bool {
        if self.gpu.is_some() {
            !self.state.frame_pending
        } else {
            !self.state.frame_pending
                && (self.state.buffers[0].as_ref().is_none_or(|b| !b.busy)
                    || self.state.buffers[1].as_ref().is_none_or(|b| !b.busy))
        }
    }

    fn size_and_scale(&self) -> (u32, u32, f32) {
        (self.state.logical_w.max(1), self.state.logical_h.max(1), self.state.scale)
    }

    fn dispatch_pending(&mut self, events: &mut Vec<WindowEvent>) -> Result<(), String> {
        self.queue
            .dispatch_pending(&mut self.state)
            .map_err(|e| format!("Wayland dispatch error: {e}"))?;
        if let Some(guard) = self.conn.prepare_read() {
            let _ = guard.read();
        }
        self.queue
            .dispatch_pending(&mut self.state)
            .map_err(|e| format!("Wayland dispatch error: {e}"))?;
        self.pump_key_repeat();
        events.append(&mut self.state.events);
        Ok(())
    }

    fn wait_events(
        &mut self,
        wake_fd: RawFd,
        timeout_ms: i32,
        events: &mut Vec<WindowEvent>,
    ) -> Result<bool, String> {
        // 1. Dispatch any events already queued in userspace before preparing a socket read.
        self.queue
            .dispatch_pending(&mut self.state)
            .map_err(|e| format!("Wayland dispatch error: {e}"))?;
        if !self.state.events.is_empty() {
            self.pump_key_repeat();
            events.append(&mut self.state.events);
            return Ok(false);
        }

        // 2. Flush all outgoing requests (including surface.frame + commit) before sleeping.
        let _ = self.conn.flush();

        // 3. Acquire wayland-client's read guard BEFORE poll(). If prepare_read() returns None,
        //    unread events are already buffered in userspace -> dispatch immediately without sleeping!
        let mut wake_fired = false;
        if let Some(guard) = self.conn.prepare_read() {
            let mut pfds = [
                libc::pollfd {
                    fd: guard.connection_fd().as_raw_fd(),
                    events: libc::POLLIN,
                    revents: 0,
                },
                libc::pollfd {
                    fd: wake_fd,
                    events: libc::POLLIN,
                    revents: 0,
                },
            ];
            let ret = unsafe { libc::poll(pfds.as_mut_ptr(), 2, timeout_ms) };
            if ret > 0 {
                if (pfds[0].revents & libc::POLLIN) != 0 {
                    let _ = guard.read();
                } else {
                    drop(guard);
                }
                if (pfds[1].revents & libc::POLLIN) != 0 {
                    wake_fired = true;
                }
            } else {
                drop(guard);
            }
        }

        self.queue
            .dispatch_pending(&mut self.state)
            .map_err(|e| format!("Wayland dispatch error: {e}"))?;
        self.pump_key_repeat();
        events.append(&mut self.state.events);
        Ok(wake_fired)
    }

    fn flush(&mut self) -> Result<(), String> {
        self.conn.flush().map_err(|e| format!("Wayland flush error: {e}"))
    }

    fn set_cursor(&mut self, cursor: CursorKind) {
        if self.state.current_cursor != cursor {
            self.state.current_cursor = cursor;
            self.state.apply_cursor();
        }
    }

    fn start_drag(&mut self) {
        if let (Some(top), Some(seat)) = (&self.state.xdg_toplevel, &self.state.seat)
            && self.state.last_pointer_serial != 0
        {
            top._move(seat, self.state.last_pointer_serial);
        }
    }

    fn present_rgba(&mut self, rgba: &[u8], phys_w: u32, phys_h: u32) -> Result<(), String> {
        if !self.state.configured || phys_w == 0 || phys_h == 0 {
            return Ok(());
        }
        let shm = self.state.shm.as_ref().ok_or("Missing wl_shm")?.clone();
        let qh = self.queue.handle();

        let slot = if self.state.buffers[0].as_ref().is_none_or(|b| !b.busy) {
            0
        } else if self.state.buffers[1].as_ref().is_none_or(|b| !b.busy) {
            1
        } else {
            return Ok(());
        };

        let need_alloc = self.state.buffers[slot]
            .as_ref()
            .is_none_or(|b| b.width != phys_w || b.height != phys_h);
        if need_alloc {
            let stride = (phys_w * 4) as i32;
            let len = (stride as usize) * (phys_h as usize);
            let file = create_shm_file(len)?;
            let ptr = unsafe {
                libc::mmap(
                    std::ptr::null_mut(),
                    len,
                    libc::PROT_READ | libc::PROT_WRITE,
                    libc::MAP_SHARED,
                    file.as_raw_fd(),
                    0,
                )
            };
            if ptr == libc::MAP_FAILED {
                return Err("mmap failed for wl_shm".to_string());
            }
            let pool = shm.create_pool(file.as_fd(), len as i32, &qh, ());
            let buffer = pool.create_buffer(
                0,
                phys_w as i32,
                phys_h as i32,
                stride,
                wl_shm::Format::Argb8888,
                &qh,
                slot,
            );
            self.state.buffers[slot] = Some(ShmBuf {
                _file: file,
                ptr: ptr as *mut u8,
                len,
                _pool: pool,
                buffer,
                width: phys_w,
                height: phys_h,
                busy: false,
            });
        }

        let buf = self.state.buffers[slot].as_mut().unwrap();
        let dst = unsafe { std::slice::from_raw_parts_mut(buf.ptr, buf.len) };
        let copy_len = rgba.len().min(dst.len());
        rgba_to_bgra_into(&rgba[..copy_len], &mut dst[..copy_len]);
        buf.busy = true;

        let surface = self.state.surface.as_ref().unwrap();
        if let Some(ref vp) = self.state.viewport {
            vp.set_destination(self.state.logical_w as i32, self.state.logical_h as i32);
        }
        surface.frame(&qh, ());
        self.state.frame_pending = true;
        surface.attach(Some(&buf.buffer), 0, 0);
        surface.damage_buffer(0, 0, phys_w as i32, phys_h as i32);
        surface.commit();
        self.conn.flush().map_err(|e| format!("Wayland present flush error: {e}"))?;
        Ok(())
    }

    fn present_gpu(
        &mut self,
        cmds: &[DrawCmd],
        icons: &mut IconCache,
        fonts: &mut FontEngine,
        phys_w: u32,
        phys_h: u32,
    ) -> Result<(), String> {
        if !self.state.configured || phys_w == 0 || phys_h == 0 {
            return Ok(());
        }
        let gpu = self.gpu.as_mut().ok_or("GPU renderer not initialized")?;
        let qh = self.queue.handle();
        let surface = self.state.surface.as_ref().unwrap();
        if let Some(ref vp) = self.state.viewport {
            vp.set_destination(self.state.logical_w as i32, self.state.logical_h as i32);
        }
        surface.frame(&qh, ());
        self.state.frame_pending = true;
        gpu.render_and_swap(cmds, icons, fonts, phys_w, phys_h, self.state.scale)?;
        self.conn.flush().map_err(|e| format!("Wayland GPU flush error: {e}"))?;
        Ok(())
    }
}

fn kind_to_event(kind: KeyEventKind) -> WindowEvent {
    WindowEvent::Key(kind)
}
