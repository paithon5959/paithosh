use std::cell::{Cell, RefCell};
use std::collections::HashMap;
use std::os::unix::io::{FromRawFd, IntoRawFd};
use std::path::Path;
use std::rc::Rc;
use std::time::Duration;

use smithay::{
    backend::{
        allocator::{
            Fourcc,
            gbm::{GbmAllocator, GbmBufferFlags, GbmDevice},
        },
        drm::{
            DrmDevice, DrmDeviceFd, DrmEvent,
            compositor::{DrmCompositor, FrameFlags},
            exporter::gbm::GbmFramebufferExporter,
        },
        egl::{EGLContext, EGLDisplay},
        libinput::{LibinputInputBackend, LibinputSessionInterface},
        renderer::{
            Color32F, ImportDma,
            gles::GlesRenderer,
        },
        session::{Event as SessionEvent, Session, libseat::LibSeatSession},
        udev::primary_gpu,
    },
    output::{Mode, Output, PhysicalProperties, Subpixel},
    reexports::{
        calloop::{
            EventLoop,
            timer::{TimeoutAction, Timer},
        },
        drm::control::{Device as ControlDevice, connector, crtc},
        input::Libinput,
        rustix::fs::OFlags,
        wayland_server::Display,
    },
    utils::{DeviceFd, Transform},
    wayland::dmabuf::DmabufFeedbackBuilder,
};

use crate::{
    input::handle_input_event,
    render::{CursorSprite, build_scene_elements, send_output_frames},
    state::{BlackspaceState, attach_wayland_sources, shutdown_requested, signal_ready},
};

type CompositorSurface = DrmCompositor<
    GbmAllocator<DrmDeviceFd>,
    GbmFramebufferExporter<DrmDeviceFd>,
    (),
    DrmDeviceFd,
>;

struct DrmOutputState {
    output: Output,
    compositor: CompositorSurface,
    pending_flip: bool,
    needs_redraw: bool,
}

fn pick_connector_mode(conn: &connector::Info) -> Option<smithay::reexports::drm::control::Mode> {
    conn.modes()
        .iter()
        .find(|m| m.mode_type().contains(smithay::reexports::drm::control::ModeTypeFlags::PREFERRED))
        .copied()
        .or_else(|| conn.modes().first().copied())
}

fn find_free_crtc(
    drm: &DrmDevice,
    res: &smithay::reexports::drm::control::ResourceHandles,
    conn: &connector::Info,
    used_crtcs: &[crtc::Handle],
) -> Option<crtc::Handle> {
    for enc_handle in conn.encoders() {
        let Ok(enc) = drm.get_encoder(*enc_handle) else {
            continue;
        };
        if let Some(c) = enc.crtc()
            && !used_crtcs.contains(&c)
        {
            return Some(c);
        }
        for c in res.filter_crtcs(enc.possible_crtcs()) {
            if !used_crtcs.contains(&c) {
                return Some(c);
            }
        }
    }
    None
}

fn should_render_output(session_paused: bool, needs_redraw: bool, pending_flip: bool) -> bool {
    !session_paused && needs_redraw && !pending_flip
}

fn render_drm_output(
    out_state: &mut DrmOutputState,
    state: &BlackspaceState,
    renderer: &mut GlesRenderer,
    cursor_sprite: &CursorSprite,
    session_paused: bool,
) -> Result<(), String> {
    if session_paused {
        return Ok(());
    }
    if out_state.pending_flip {
        return Ok(());
    }
    if !should_render_output(session_paused, out_state.needs_redraw, out_state.pending_flip) {
        return Ok(());
    }

    let elements = build_scene_elements(&out_state.output, state, renderer, cursor_sprite);

    let res = out_state
        .compositor
        .render_frame(
            renderer,
            &elements,
            Color32F::new(0.0, 0.0, 0.0, 1.0),
            FrameFlags::DEFAULT,
        )
        .map_err(|err| format!("DRM render_frame failed: {err}"))?;

    out_state.needs_redraw = false;
    if !res.is_empty {
        out_state
            .compositor
            .queue_frame(())
            .map_err(|err| format!("DRM queue_frame failed: {err}"))?;
        out_state.pending_flip = true;
    }
    send_output_frames(state, &out_state.output);
    Ok(())
}

pub fn run_drm(requested_socket: Option<&str>) -> Result<(), Box<dyn std::error::Error>> {
    let mut event_loop: EventLoop<'static, BlackspaceState> = EventLoop::try_new()?;
    let display: Display<BlackspaceState> = Display::new()?;
    let (sock_name, display_rc) =
        attach_wayland_sources(&mut event_loop, display, requested_socket)?;

    let mut state = BlackspaceState::new(
        &mut display_rc.borrow_mut(),
        event_loop.get_signal(),
        sock_name.clone(),
    );

    let (mut session, session_notifier) =
        LibSeatSession::new().map_err(|e| format!("Failed to open libseat session: {e}"))?;
    let seat_name = session.seat();

    let mut switcher_session = session.clone();
    state.vt_switcher = Some(Box::new(move |vt| {
        if let Err(err) = switcher_session.change_vt(vt) {
            tracing::warn!(vt, ?err, "Failed to change VT");
        }
    }));

    let gpu_path = primary_gpu(&seat_name)
        .map_err(|e| format!("Failed to enumerate primary GPU: {e}"))?
        .ok_or("No DRM GPU found on seat")?;

    let fd = session
        .open(
            &gpu_path,
            OFlags::RDWR | OFlags::CLOEXEC | OFlags::NOCTTY | OFlags::NONBLOCK,
        )
        .map_err(|e| format!("libseat failed to open {}: {e}", gpu_path.display()))?;
    // SAFETY: fd is a freshly opened DRM primary device OwnedFd.
    let device_fd = DrmDeviceFd::new(unsafe { DeviceFd::from_raw_fd(fd.into_raw_fd()) });

    let (mut drm, drm_notifier) = DrmDevice::new(device_fd.clone(), true)
        .map_err(|e| format!("Failed to initialize DrmDevice: {e}"))?;
    let gbm = GbmDevice::new(device_fd.clone())
        .map_err(|e| format!("Failed to initialize GbmDevice: {e}"))?;

    let egl_display = unsafe { EGLDisplay::new(gbm.clone()) }
        .map_err(|e| format!("Failed to initialize EGLDisplay: {e}"))?;
    let egl_context = EGLContext::new(&egl_display)
        .map_err(|e| format!("Failed to initialize EGLContext: {e}"))?;
    let renderer = unsafe { GlesRenderer::new(egl_context) }
        .map_err(|e| format!("Failed to initialize GlesRenderer: {e}"))?;
    let renderer_rc = Rc::new(RefCell::new(renderer));

    let dmabuf_formats = renderer_rc.borrow().dmabuf_formats();
    let dmabuf_global = if let Ok(dev_id) = device_fd.dev_id()
        && let Ok(feedback) = DmabufFeedbackBuilder::new(dev_id, dmabuf_formats.clone()).build()
    {
        state
            .dmabuf_state
            .create_global_with_default_feedback::<BlackspaceState>(
                &state.display_handle,
                &feedback,
            )
    } else {
        state
            .dmabuf_state
            .create_global::<BlackspaceState>(&state.display_handle, dmabuf_formats)
    };
    state.dmabuf_global = Some(dmabuf_global);

    let r_dma = renderer_rc.clone();
    state.dmabuf_importer = Some(Box::new(move |dmabuf| {
        r_dma
            .borrow_mut()
            .import_dmabuf(dmabuf, None)
            .is_ok()
    }));

    let mut libinput_ctx = Libinput::new_with_udev(LibinputSessionInterface::from(session.clone()));
    libinput_ctx
        .udev_assign_seat(&seat_name)
        .map_err(|()| format!("Failed to assign libinput seat {seat_name}"))?;
    let libinput_backend = LibinputInputBackend::new(libinput_ctx.clone());

    let res_handles = drm
        .resource_handles()
        .map_err(|e| format!("Failed to read DRM resources: {e}"))?;
    let mut used_crtcs: Vec<crtc::Handle> = Vec::new();
    let outputs_map: Rc<RefCell<HashMap<crtc::Handle, DrmOutputState>>> =
        Rc::new(RefCell::new(HashMap::new()));
    let mut x_offset = 0;

    for conn_handle in res_handles.connectors() {
        let Ok(conn) = drm.get_connector(*conn_handle, true) else {
            continue;
        };
        if conn.state() != connector::State::Connected {
            continue;
        }
        let Some(drm_mode) = pick_connector_mode(&conn) else {
            continue;
        };
        let Some(crtc_handle) = find_free_crtc(&drm, &res_handles, &conn, &used_crtcs) else {
            continue;
        };

        let surface = match drm.create_surface(crtc_handle, drm_mode, &[*conn_handle]) {
            Ok(s) => s,
            Err(err) => {
                tracing::warn!(?err, "Skipping connector: create_surface failed");
                continue;
            }
        };

        let (mw, mh) = drm_mode.size();
        let wl_mode = Mode {
            size: (mw as i32, mh as i32).into(),
            refresh: (drm_mode.vrefresh() as i32).max(1) * 1000,
        };
        let (pw, ph) = conn.size().unwrap_or((0, 0));
        let output_name = format!(
            "{:?}-{}",
            conn.interface(),
            conn.interface_id()
        );
        let output = Output::new(
            output_name,
            PhysicalProperties {
                size: (pw as i32, ph as i32).into(),
                subpixel: Subpixel::Unknown,
                make: "DRM".to_string(),
                model: Path::new(&gpu_path)
                    .file_name()
                    .and_then(|s| s.to_str())
                    .unwrap_or("card")
                    .to_string(),
            },
        );
        output.change_current_state(
            Some(wl_mode),
            Some(Transform::Normal),
            None,
            Some((x_offset, 0).into()),
        );
        output.set_preferred(wl_mode);

        let allocator = GbmAllocator::new(
            gbm.clone(),
            GbmBufferFlags::RENDERING | GbmBufferFlags::SCANOUT,
        );
        let exporter = GbmFramebufferExporter::new(gbm.clone(), None);
        let render_formats = renderer_rc
            .borrow()
            .egl_context()
            .dmabuf_render_formats()
            .clone();

        let drm_comp = match DrmCompositor::new(
            &output,
            surface,
            None,
            allocator,
            exporter,
            [Fourcc::Argb8888, Fourcc::Xrgb8888],
            render_formats,
            drm.cursor_size(),
            Some(gbm.clone()),
        ) {
            Ok(c) => c,
            Err(err) => {
                tracing::warn!(?err, "Skipping connector: DrmCompositor::new failed");
                continue;
            }
        };

        // Only publish global, map output, and advance x_offset after DrmCompositor succeeds
        output.create_global::<BlackspaceState>(&state.display_handle);
        state.space.map_output(&output, (x_offset, 0));
        x_offset += mw as i32;

        used_crtcs.push(crtc_handle);
        outputs_map.borrow_mut().insert(
            crtc_handle,
            DrmOutputState {
                output,
                compositor: drm_comp,
                pending_flip: false,
                needs_redraw: true,
            },
        );
    }

    if outputs_map.borrow().is_empty() {
        return Err("No active DRM outputs initialized".into());
    }

    let cursor_sprite = Rc::new(CursorSprite::new());
    let session_paused = Rc::new(Cell::new(false));

    // Initial frame before declaring readiness so broken flips fail early
    {
        let mut r = renderer_rc.borrow_mut();
        for out_state in outputs_map.borrow_mut().values_mut() {
            render_drm_output(out_state, &state, &mut r, &cursor_sprite, false)?;
        }
        state.dirty = false;
    }

    let mut input_for_session = libinput_ctx.clone();
    let drm_for_session = RefCell::new(drm);
    let outputs_for_session = outputs_map.clone();
    let paused_for_session = session_paused.clone();
    event_loop
        .handle()
        .insert_source(session_notifier, move |ev, _, state| match ev {
            SessionEvent::PauseSession => {
                paused_for_session.set(true);
                input_for_session.suspend();
                drm_for_session.borrow_mut().pause();
            }
            SessionEvent::ActivateSession => {
                paused_for_session.set(false);
                let _ = input_for_session.resume();
                let _ = drm_for_session.borrow_mut().activate(false);
                state.dirty = true;
                for out_state in outputs_for_session.borrow_mut().values_mut() {
                    out_state.compositor.reset_buffers();
                    out_state.pending_flip = false;
                    out_state.needs_redraw = true;
                }
            }
        })?;

    event_loop
        .handle()
        .insert_source(libinput_backend, move |ev, _, state| {
            handle_input_event(state, ev);
        })?;

    let outputs_for_drm = outputs_map.clone();
    let renderer_for_drm = renderer_rc.clone();
    let cursor_for_drm = cursor_sprite.clone();
    let paused_for_drm = session_paused.clone();
    event_loop
        .handle()
        .insert_source(drm_notifier, move |ev, _, state| match ev {
            DrmEvent::VBlank(crtc) => {
                let mut map = outputs_for_drm.borrow_mut();
                if state.dirty {
                    for o in map.values_mut() {
                        o.needs_redraw = true;
                    }
                    state.dirty = false;
                }
                if let Some(out_state) = map.get_mut(&crtc) {
                    let _ = out_state.compositor.frame_submitted();
                    out_state.pending_flip = false;
                    if should_render_output(
                        paused_for_drm.get(),
                        out_state.needs_redraw,
                        out_state.pending_flip,
                    ) {
                        let mut r = renderer_for_drm.borrow_mut();
                        if let Err(err) = render_drm_output(
                            out_state,
                            state,
                            &mut r,
                            &cursor_for_drm,
                            paused_for_drm.get(),
                        ) {
                            tracing::warn!(%err, "DRM VBlank redraw failed");
                        }
                    }
                }
            }
            DrmEvent::Error(err) => {
                tracing::warn!(?err, "DRM device error");
            }
        })?;

    let outputs_for_timer = outputs_map.clone();
    let renderer_for_timer = renderer_rc.clone();
    let cursor_for_timer = cursor_sprite.clone();
    let paused_for_timer = session_paused.clone();
    event_loop.handle().insert_source(
        Timer::from_duration(Duration::from_millis(16)),
        move |_, _, state| {
            if !paused_for_timer.get() {
                let mut map = outputs_for_timer.borrow_mut();
                if state.dirty {
                    for o in map.values_mut() {
                        o.needs_redraw = true;
                    }
                    state.dirty = false;
                }
                if map
                    .values()
                    .any(|o| should_render_output(false, o.needs_redraw, o.pending_flip))
                {
                    let mut r = renderer_for_timer.borrow_mut();
                    for out_state in map.values_mut() {
                        if let Err(err) =
                            render_drm_output(out_state, state, &mut r, &cursor_for_timer, false)
                        {
                            tracing::warn!(%err, "DRM timer redraw failed");
                        }
                    }
                }
            }
            TimeoutAction::ToDuration(Duration::from_millis(16))
        },
    )?;

    signal_ready(&sock_name);

    while state.running {
        if shutdown_requested() {
            state.shutdown();
            break;
        }
        event_loop.dispatch(Some(Duration::from_millis(16)), &mut state)?;
        if shutdown_requested() {
            state.shutdown();
            break;
        }
        let mut d = display_rc.borrow_mut();
        d.dispatch_clients(&mut state)?;
        let _ = d.flush_clients();
        state.space.refresh();
        state.popups.cleanup();
    }

    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_should_render_output_skips_idle_paused_and_pending_flip() {
        assert!(!should_render_output(true, true, false)); // VT paused
        assert!(!should_render_output(false, false, false)); // idle, undamaged
        assert!(!should_render_output(false, true, true)); // awaiting vblank
        assert!(should_render_output(false, true, false)); // active & dirty
    }
}
