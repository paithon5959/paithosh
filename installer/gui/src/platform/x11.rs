use crate::platform::{CursorKind, DisplayBackend, WindowEvent};
use crate::render::rgba_to_bgra_into;
use crate::xkb::KeyEventKind;
use std::os::fd::{AsRawFd, RawFd};
use x11rb::connection::Connection;
use x11rb::protocol::xproto::{
    AtomEnum, ConfigureWindowAux, ConnectionExt, CreateGCAux, CreateWindowAux, EventMask,
    ImageFormat, PropMode, WindowClass,
};
use x11rb::protocol::Event;
use x11rb::rust_connection::RustConnection;
use x11rb::wrapper::ConnectionExt as _;

pub struct X11Backend {
    conn: RustConnection,
    win: u32,
    gc: u32,
    depth: u8,
    wm_delete: u32,
    width: u32,
    height: u32,
    bgra_buf: Vec<u8>,
    shift: bool,
    ctrl: bool,
    caps: bool,
}

impl X11Backend {
    pub fn connect() -> Result<Self, String> {
        let (conn, screen_num) = RustConnection::connect(None)
            .map_err(|e| format!("X11 connect failed: {e}"))?;
        let setup = conn.setup();
        let screen = setup
            .roots
            .get(screen_num)
            .ok_or_else(|| "Missing X11 screen".to_string())?;

        let width = 980u32.min(screen.width_in_pixels as u32);
        let height = 660u32.min(screen.height_in_pixels as u32);
        let x = ((screen.width_in_pixels as i32) - (width as i32)) / 2;
        let y = ((screen.height_in_pixels as i32) - (height as i32)) / 2;

        let win = conn.generate_id().map_err(|e| e.to_string())?;
        let gc = conn.generate_id().map_err(|e| e.to_string())?;

        let aux = CreateWindowAux::new()
            .background_pixel(screen.black_pixel)
            .event_mask(
                EventMask::EXPOSURE
                    | EventMask::STRUCTURE_NOTIFY
                    | EventMask::POINTER_MOTION
                    | EventMask::BUTTON_PRESS
                    | EventMask::BUTTON_RELEASE
                    | EventMask::KEY_PRESS
                    | EventMask::KEY_RELEASE,
            );

        let depth = screen.root_depth;
        conn.create_window(
            depth,
            win,
            screen.root,
            x as i16,
            y as i16,
            width as u16,
            height as u16,
            0,
            WindowClass::INPUT_OUTPUT,
            screen.root_visual,
            &aux,
        )
        .map_err(|e| e.to_string())?;

        conn.create_gc(gc, win, &CreateGCAux::new())
            .map_err(|e| e.to_string())?;

        let wm_protocols = conn.intern_atom(false, b"WM_PROTOCOLS").map_err(|e| e.to_string())?.reply().map_err(|e| e.to_string())?.atom;
        let wm_delete = conn.intern_atom(false, b"WM_DELETE_WINDOW").map_err(|e| e.to_string())?.reply().map_err(|e| e.to_string())?.atom;
        conn.change_property32(PropMode::REPLACE, win, wm_protocols, AtomEnum::ATOM, &[wm_delete])
            .map_err(|e| e.to_string())?;

        let title = b"Paithosh Installer";
        conn.change_property8(PropMode::REPLACE, win, AtomEnum::WM_NAME, AtomEnum::STRING, title)
            .map_err(|e| e.to_string())?;

        conn.map_window(win).map_err(|e| e.to_string())?;
        conn.configure_window(win, &ConfigureWindowAux::new().x(x).y(y))
            .map_err(|e| e.to_string())?;
        conn.flush().map_err(|e| e.to_string())?;

        Ok(Self {
            conn,
            win,
            gc,
            depth,
            wm_delete,
            width,
            height,
            bgra_buf: Vec::new(),
            shift: false,
            ctrl: false,
            caps: false,
        })
    }
}

impl DisplayBackend for X11Backend {
    fn is_standalone_window(&self) -> bool {
        true
    }

    fn size_and_scale(&self) -> (u32, u32, f32) {
        (self.width.max(1), self.height.max(1), 1.0)
    }

    fn wait_events(
        &mut self,
        wake_fd: RawFd,
        timeout_ms: i32,
        events: &mut Vec<WindowEvent>,
    ) -> Result<bool, String> {
        self.dispatch_pending(events)?;
        if !events.is_empty() {
            return Ok(false);
        }
        let _ = self.conn.flush();
        let mut pfds = [
            libc::pollfd {
                fd: self.conn.stream().as_raw_fd(),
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
        let wake_fired = ret > 0 && (pfds[1].revents & libc::POLLIN) != 0;
        self.dispatch_pending(events)?;
        Ok(wake_fired)
    }

    fn dispatch_pending(&mut self, events: &mut Vec<WindowEvent>) -> Result<(), String> {
        while let Some(ev) = self.conn.poll_for_event().map_err(|e| e.to_string())? {
            match ev {
                Event::MotionNotify(m) => {
                    events.push(WindowEvent::PointerMove(m.event_x as f32, m.event_y as f32));
                }
                Event::ButtonPress(b) => match b.detail {
                    1 => events.push(WindowEvent::PointerButton {
                        x: b.event_x as f32,
                        y: b.event_y as f32,
                        pressed: true,
                    }),
                    4 => events.push(WindowEvent::Scroll(b.event_x as f32, b.event_y as f32, -30.0)),
                    5 => events.push(WindowEvent::Scroll(b.event_x as f32, b.event_y as f32, 30.0)),
                    _ => {}
                },
                Event::ButtonRelease(b) if b.detail == 1 => {
                    events.push(WindowEvent::PointerButton {
                        x: b.event_x as f32,
                        y: b.event_y as f32,
                        pressed: false,
                    });
                }
                Event::KeyPress(k) => {
                    let evdev = (k.detail as u32).saturating_sub(8);
                    match evdev {
                        42 | 54 => self.shift = true,
                        29 | 97 => self.ctrl = true,
                        58 => self.caps = !self.caps,
                        _ => {
                            let kind = crate::xkb::fallback_evdev(evdev, self.shift, self.caps, self.ctrl);
                            if !matches!(kind, KeyEventKind::None) {
                                events.push(WindowEvent::Key(kind));
                            }
                        }
                    }
                }
                Event::KeyRelease(k) => {
                    let evdev = (k.detail as u32).saturating_sub(8);
                    match evdev {
                        42 | 54 => self.shift = false,
                        29 | 97 => self.ctrl = false,
                        _ => {}
                    }
                }
                Event::ConfigureNotify(c) => {
                    let nw = (c.width as u32).max(1);
                    let nh = (c.height as u32).max(1);
                    if nw != self.width || nh != self.height {
                        self.width = nw;
                        self.height = nh;
                        events.push(WindowEvent::Resized {
                            logical_w: nw,
                            logical_h: nh,
                            scale: 1.0,
                        });
                    }
                }
                Event::ClientMessage(cm) => {
                    if cm.data.as_data32()[0] == self.wm_delete {
                        events.push(WindowEvent::CloseRequested);
                    }
                }
                _ => {}
            }
        }
        Ok(())
    }

    fn flush(&mut self) -> Result<(), String> {
        self.conn.flush().map_err(|e| e.to_string())
    }

    fn set_cursor(&mut self, _cursor: CursorKind) {}
    fn start_drag(&mut self) {}

    fn present_rgba(&mut self, rgba: &[u8], phys_w: u32, phys_h: u32) -> Result<(), String> {
        if phys_w == 0 || phys_h == 0 {
            return Ok(());
        }
        let needed = (phys_w * phys_h * 4) as usize;
        if self.bgra_buf.len() != needed {
            self.bgra_buf.resize(needed, 0);
        }
        rgba_to_bgra_into(&rgba[..needed.min(rgba.len())], &mut self.bgra_buf);

        let row_bytes = (phys_w * 4) as usize;
        let max_chunk_rows = (128 * 1024 / row_bytes).max(1) as u32;
        let mut y = 0u32;
        while y < phys_h {
            let h = (phys_h - y).min(max_chunk_rows);
            let start = (y as usize) * row_bytes;
            let end = start + (h as usize) * row_bytes;
            self.conn
                .put_image(
                    ImageFormat::Z_PIXMAP,
                    self.win,
                    self.gc,
                    phys_w as u16,
                    h as u16,
                    0,
                    y as i16,
                    0,
                    self.depth,
                    &self.bgra_buf[start..end],
                )
                .map_err(|e| e.to_string())?;
            y += h;
        }
        self.conn.flush().map_err(|e| e.to_string())?;
        Ok(())
    }
}
