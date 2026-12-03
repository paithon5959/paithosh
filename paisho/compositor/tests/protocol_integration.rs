use std::collections::HashMap;
use std::io::{BufRead, BufReader};
use std::os::unix::io::AsFd;
use std::os::unix::net::UnixStream;
use std::process::{Child, Command, Stdio};
use std::time::{Duration, Instant};

use wayland_client::{
    Connection, Dispatch, QueueHandle,
    protocol::{
        wl_buffer, wl_compositor, wl_data_device_manager, wl_output, wl_registry, wl_seat,
        wl_shm, wl_shm_pool, wl_surface,
    },
};
use wayland_protocols::{
    wp::linux_dmabuf::zv1::client::zwp_linux_dmabuf_v1,
    xdg::{
        decoration::zv1::client::zxdg_decoration_manager_v1,
        shell::client::{xdg_popup, xdg_positioner, xdg_surface, xdg_toplevel, xdg_wm_base},
    },
};
use wayland_protocols_wlr::layer_shell::v1::client::{zwlr_layer_shell_v1, zwlr_layer_surface_v1};

struct TestCompositor {
    child: Child,
    socket_name: String,
    runtime_dir: std::path::PathBuf,
}

impl TestCompositor {
    fn spawn() -> Self {
        let bin = env!("CARGO_BIN_EXE_paisho-compositor");
        let runtime_dir = std::env::temp_dir().join(format!(
            "paisho-comp-int-{}-{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .map(|d| d.as_nanos())
                .unwrap_or(0)
        ));
        std::fs::create_dir_all(&runtime_dir).unwrap();
        let sock = format!("paisho-test-{}", std::process::id());

        let mut child = Command::new(bin)
            .args(["--headless", "--socket", &sock])
            .env("XDG_RUNTIME_DIR", &runtime_dir)
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn()
            .expect("spawn paisho-compositor --headless");

        let stdout = child.stdout.take().expect("stdout");
        let mut reader = BufReader::new(stdout);
        let mut line = String::new();
        let deadline = Instant::now() + Duration::from_secs(5);
        let mut ready_sock = None;
        while Instant::now() < deadline {
            line.clear();
            if reader.read_line(&mut line).unwrap_or(0) > 0
                && let Some(rest) = line.trim().strip_prefix("PAISHO_COMPOSITOR_READY=")
            {
                ready_sock = Some(rest.trim().to_string());
                break;
            }
            if let Ok(Some(status)) = child.try_wait() {
                panic!("compositor exited early with {status}");
            }
        }
        let socket_name = ready_sock.expect("PAISHO_COMPOSITOR_READY not emitted");
        assert!(
            runtime_dir.join(&socket_name).exists(),
            "Wayland socket missing in runtime dir"
        );

        Self {
            child,
            socket_name,
            runtime_dir,
        }
    }

    fn connect(&self) -> Connection {
        let stream = UnixStream::connect(self.runtime_dir.join(&self.socket_name))
            .expect("connect to headless compositor socket");
        Connection::from_socket(stream).expect("wayland Connection::from_socket")
    }
}

impl Drop for TestCompositor {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
        let _ = std::fs::remove_dir_all(&self.runtime_dir);
    }
}

#[derive(Default)]
struct ClientState {
    globals: HashMap<String, (u32, u32)>, // interface -> (name, version)
    xdg_surface_configured: bool,
    toplevel_configured: Option<(i32, i32, Vec<u8>)>,
    popup_configured: Option<(i32, i32, i32, i32)>,
    layer_configures: Vec<(u32, u32)>,
}

impl Dispatch<wl_registry::WlRegistry, ()> for ClientState {
    fn event(
        state: &mut Self,
        _: &wl_registry::WlRegistry,
        event: wl_registry::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        if let wl_registry::Event::Global {
            name,
            interface,
            version,
        } = event
        {
            state.globals.insert(interface, (name, version));
        }
    }
}

impl Dispatch<wl_compositor::WlCompositor, ()> for ClientState {
    fn event(
        _: &mut Self,
        _: &wl_compositor::WlCompositor,
        _: wl_compositor::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}

impl Dispatch<wl_surface::WlSurface, ()> for ClientState {
    fn event(
        _: &mut Self,
        _: &wl_surface::WlSurface,
        _: wl_surface::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}

impl Dispatch<wl_shm::WlShm, ()> for ClientState {
    fn event(
        _: &mut Self,
        _: &wl_shm::WlShm,
        _: wl_shm::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}

impl Dispatch<wl_shm_pool::WlShmPool, ()> for ClientState {
    fn event(
        _: &mut Self,
        _: &wl_shm_pool::WlShmPool,
        _: wl_shm_pool::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}

impl Dispatch<wl_buffer::WlBuffer, ()> for ClientState {
    fn event(
        _: &mut Self,
        _: &wl_buffer::WlBuffer,
        _: wl_buffer::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}

impl Dispatch<wl_seat::WlSeat, ()> for ClientState {
    fn event(
        _: &mut Self,
        _: &wl_seat::WlSeat,
        _: wl_seat::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}

impl Dispatch<wl_output::WlOutput, ()> for ClientState {
    fn event(
        _: &mut Self,
        _: &wl_output::WlOutput,
        _: wl_output::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}

impl Dispatch<wl_data_device_manager::WlDataDeviceManager, ()> for ClientState {
    fn event(
        _: &mut Self,
        _: &wl_data_device_manager::WlDataDeviceManager,
        _: wl_data_device_manager::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}

impl Dispatch<zxdg_decoration_manager_v1::ZxdgDecorationManagerV1, ()> for ClientState {
    fn event(
        _: &mut Self,
        _: &zxdg_decoration_manager_v1::ZxdgDecorationManagerV1,
        _: zxdg_decoration_manager_v1::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}

impl Dispatch<zwp_linux_dmabuf_v1::ZwpLinuxDmabufV1, ()> for ClientState {
    fn event(
        _: &mut Self,
        _: &zwp_linux_dmabuf_v1::ZwpLinuxDmabufV1,
        _: zwp_linux_dmabuf_v1::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}

impl Dispatch<xdg_wm_base::XdgWmBase, ()> for ClientState {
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

impl Dispatch<xdg_surface::XdgSurface, ()> for ClientState {
    fn event(
        state: &mut Self,
        surf: &xdg_surface::XdgSurface,
        event: xdg_surface::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        if let xdg_surface::Event::Configure { serial } = event {
            state.xdg_surface_configured = true;
            surf.ack_configure(serial);
        }
    }
}

impl Dispatch<xdg_toplevel::XdgToplevel, ()> for ClientState {
    fn event(
        state: &mut Self,
        _: &xdg_toplevel::XdgToplevel,
        event: xdg_toplevel::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        if let xdg_toplevel::Event::Configure {
            width,
            height,
            states,
        } = event
        {
            state.toplevel_configured = Some((width, height, states));
        }
    }
}

impl Dispatch<xdg_positioner::XdgPositioner, ()> for ClientState {
    fn event(
        _: &mut Self,
        _: &xdg_positioner::XdgPositioner,
        _: xdg_positioner::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}

impl Dispatch<xdg_popup::XdgPopup, ()> for ClientState {
    fn event(
        state: &mut Self,
        _: &xdg_popup::XdgPopup,
        event: xdg_popup::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        if let xdg_popup::Event::Configure {
            x,
            y,
            width,
            height,
        } = event
        {
            state.popup_configured = Some((x, y, width, height));
        }
    }
}

impl Dispatch<zwlr_layer_shell_v1::ZwlrLayerShellV1, ()> for ClientState {
    fn event(
        _: &mut Self,
        _: &zwlr_layer_shell_v1::ZwlrLayerShellV1,
        _: zwlr_layer_shell_v1::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}

impl Dispatch<zwlr_layer_surface_v1::ZwlrLayerSurfaceV1, ()> for ClientState {
    fn event(
        state: &mut Self,
        ls: &zwlr_layer_surface_v1::ZwlrLayerSurfaceV1,
        event: zwlr_layer_surface_v1::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        if let zwlr_layer_surface_v1::Event::Configure {
            serial,
            width,
            height,
        } = event
        {
            state.layer_configures.push((width, height));
            ls.ack_configure(serial);
        }
    }
}

fn create_shm_buffer(
    shm: &wl_shm::WlShm,
    qh: &QueueHandle<ClientState>,
    w: i32,
    h: i32,
) -> (std::fs::File, wl_buffer::WlBuffer) {
    let stride = w * 4;
    let size = (stride * h) as usize;
    let file = tempfile_in_shm(size);
    let pool = shm.create_pool(file.as_fd(), size as i32, qh, ());
    let buf = pool.create_buffer(0, w, h, stride, wl_shm::Format::Argb8888, qh, ());
    (file, buf)
}

fn tempfile_in_shm(size: usize) -> std::fs::File {
    let path = std::env::temp_dir().join(format!(
        "paisho-wl-shm-{}-{}",
        std::process::id(),
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0)
    ));
    let f = std::fs::OpenOptions::new()
        .create(true)
        .read(true)
        .write(true)
        .truncate(true)
        .open(&path)
        .unwrap();
    f.set_len(size as u64).unwrap();
    let _ = std::fs::remove_file(&path);
    f
}

#[test]
fn test_readiness_banner_and_required_globals() {
    let comp = TestCompositor::spawn();
    let conn = comp.connect();
    let mut queue = conn.new_event_queue();
    let qh = queue.handle();
    let display = conn.display();
    let _registry = display.get_registry(&qh, ());

    let mut state = ClientState::default();
    queue.roundtrip(&mut state).unwrap();

    for req in [
        "wl_compositor",
        "wl_shm",
        "wl_seat",
        "wl_data_device_manager",
        "xdg_wm_base",
        "zxdg_decoration_manager_v1",
        "zwlr_layer_shell_v1",
        "wl_output",
        "zwp_linux_dmabuf_v1",
    ] {
        assert!(
            state.globals.contains_key(req),
            "missing required global: {req} (got {:?})",
            state.globals.keys().collect::<Vec<_>>()
        );
    }

    assert!(
        state.globals["wl_compositor"].1 >= 4,
        "wl_compositor version too low"
    );
    assert!(
        state.globals["wl_data_device_manager"].1 >= 3,
        "wl_data_device_manager must be >= v3 for kitty/GLFW (got v{})",
        state.globals["wl_data_device_manager"].1
    );
}

#[test]
fn test_xdg_toplevel_configure_and_shm_commit() {
    let comp = TestCompositor::spawn();
    let conn = comp.connect();
    let mut queue = conn.new_event_queue();
    let qh = queue.handle();
    let registry = conn.display().get_registry(&qh, ());

    let mut state = ClientState::default();
    queue.roundtrip(&mut state).unwrap();

    let wl_comp: wl_compositor::WlCompositor =
        registry.bind(state.globals["wl_compositor"].0, 4, &qh, ());
    let wm_base: xdg_wm_base::XdgWmBase =
        registry.bind(state.globals["xdg_wm_base"].0, 2, &qh, ());
    let shm: wl_shm::WlShm = registry.bind(state.globals["wl_shm"].0, 1, &qh, ());

    let surf = wl_comp.create_surface(&qh, ());
    let xdg_surf = wm_base.get_xdg_surface(&surf, &qh, ());
    let toplevel = xdg_surf.get_toplevel(&qh, ());
    toplevel.set_title("Test Terminal".to_string());
    surf.commit();

    queue.roundtrip(&mut state).unwrap();
    assert!(state.xdg_surface_configured, "xdg_surface never configured");
    let (_, _, states) = state
        .toplevel_configured
        .as_ref()
        .expect("toplevel never configured");
    // XdgToplevel Activated state == 4 (u32 little-endian in wl_array)
    assert!(
        states.chunks_exact(4).any(|c| u32::from_ne_bytes(c.try_into().unwrap()) == 4),
        "toplevel not marked Activated on create"
    );

    let (_backing, buf) = create_shm_buffer(&shm, &qh, 64, 64);
    surf.attach(Some(&buf), 0, 0);
    surf.commit();
    queue.roundtrip(&mut state).unwrap();
}

#[test]
fn test_wlr_layer_shell_background_and_top_island() {
    let comp = TestCompositor::spawn();
    let conn = comp.connect();
    let mut queue = conn.new_event_queue();
    let qh = queue.handle();
    let registry = conn.display().get_registry(&qh, ());

    let mut state = ClientState::default();
    queue.roundtrip(&mut state).unwrap();

    let wl_comp: wl_compositor::WlCompositor =
        registry.bind(state.globals["wl_compositor"].0, 4, &qh, ());
    let layer_shell: zwlr_layer_shell_v1::ZwlrLayerShellV1 =
        registry.bind(state.globals["zwlr_layer_shell_v1"].0, 1, &qh, ());

    // Background fullscreen layer (Blackspace void)
    let bg_surf = wl_comp.create_surface(&qh, ());
    let bg_layer = layer_shell.get_layer_surface(
        &bg_surf,
        None,
        zwlr_layer_shell_v1::Layer::Background,
        "paisho-blackspace-void".to_string(),
        &qh,
        (),
    );
    bg_layer.set_anchor(
        zwlr_layer_surface_v1::Anchor::Top
            | zwlr_layer_surface_v1::Anchor::Bottom
            | zwlr_layer_surface_v1::Anchor::Left
            | zwlr_layer_surface_v1::Anchor::Right,
    );
    bg_surf.commit();

    // Top BlackspaceIsland layer
    let top_surf = wl_comp.create_surface(&qh, ());
    let top_layer = layer_shell.get_layer_surface(
        &top_surf,
        None,
        zwlr_layer_shell_v1::Layer::Top,
        "paisho-blackspace-island".to_string(),
        &qh,
        (),
    );
    top_layer.set_anchor(zwlr_layer_surface_v1::Anchor::Top);
    top_layer.set_size(240, 54);
    top_surf.commit();

    queue.roundtrip(&mut state).unwrap();
    assert_eq!(state.layer_configures.len(), 2);
    assert_eq!(state.layer_configures[0], (1280, 800));
    assert_eq!(state.layer_configures[1], (240, 54));
}

#[test]
fn test_xdg_popup_configure() {
    let comp = TestCompositor::spawn();
    let conn = comp.connect();
    let mut queue = conn.new_event_queue();
    let qh = queue.handle();
    let registry = conn.display().get_registry(&qh, ());

    let mut state = ClientState::default();
    queue.roundtrip(&mut state).unwrap();

    let wl_comp: wl_compositor::WlCompositor =
        registry.bind(state.globals["wl_compositor"].0, 4, &qh, ());
    let wm_base: xdg_wm_base::XdgWmBase =
        registry.bind(state.globals["xdg_wm_base"].0, 2, &qh, ());

    let parent_wl = wl_comp.create_surface(&qh, ());
    let parent_xdg = wm_base.get_xdg_surface(&parent_wl, &qh, ());
    let _toplevel = parent_xdg.get_toplevel(&qh, ());
    parent_wl.commit();
    queue.roundtrip(&mut state).unwrap();

    let pos = wm_base.create_positioner(&qh, ());
    pos.set_size(180, 120);
    pos.set_anchor_rect(10, 10, 40, 24);
    let popup_wl = wl_comp.create_surface(&qh, ());
    let popup_xdg = wm_base.get_xdg_surface(&popup_wl, &qh, ());
    let _popup = popup_xdg.get_popup(Some(&parent_xdg), &pos, &qh, ());
    popup_wl.commit();

    queue.roundtrip(&mut state).unwrap();
    let (_, _, pw, ph) = state.popup_configured.expect("popup never configured");
    assert_eq!((pw, ph), (180, 120));
}
