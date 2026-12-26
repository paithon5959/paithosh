use smithay::{
    backend::input::{
        AbsolutePositionEvent, Axis, AxisSource, ButtonState, Event, InputBackend, InputEvent,
        KeyState, KeyboardKeyEvent, PointerAxisEvent, PointerButtonEvent, PointerMotionEvent,
    },
    desktop::Window,
    input::{
        keyboard::FilterResult,
        pointer::{
            AxisFrame, ButtonEvent, GestureHoldBeginEvent, GestureHoldEndEvent,
            GesturePinchBeginEvent, GesturePinchEndEvent, GesturePinchUpdateEvent,
            GestureSwipeBeginEvent, GestureSwipeEndEvent, GestureSwipeUpdateEvent, GrabStartData,
            MotionEvent, PointerGrab, PointerInnerHandle, RelativeMotionEvent,
        },
    },
    reexports::wayland_server::protocol::wl_surface::WlSurface,
    utils::{Logical, Point, SERIAL_COUNTER, Size},
    wayland::seat::WaylandFocus,
};

use crate::{
    config::{KeyAction, map_keybind},
    state::BlackspaceState,
};

pub const BTN_LEFT: u32 = 0x110;
pub const BTN_RIGHT: u32 = 0x111;

pub struct MoveSurfaceGrab {
    pub start_data: GrabStartData<BlackspaceState>,
    pub window: Window,
    pub initial_window_location: Point<i32, Logical>,
}

impl PointerGrab<BlackspaceState> for MoveSurfaceGrab {
    fn motion(
        &mut self,
        data: &mut BlackspaceState,
        handle: &mut PointerInnerHandle<'_, BlackspaceState>,
        _focus: Option<(WlSurface, Point<f64, Logical>)>,
        event: &MotionEvent,
    ) {
        handle.motion(data, None, event);
        let delta = event.location - self.start_data.location;
        let new_loc = (
            self.initial_window_location.x + delta.x as i32,
            self.initial_window_location.y + delta.y as i32,
        );
        data.space.map_element(self.window.clone(), new_loc, true);
        data.dirty = true;
    }

    fn relative_motion(
        &mut self,
        data: &mut BlackspaceState,
        handle: &mut PointerInnerHandle<'_, BlackspaceState>,
        focus: Option<(WlSurface, Point<f64, Logical>)>,
        event: &RelativeMotionEvent,
    ) {
        handle.relative_motion(data, focus, event);
    }

    fn button(
        &mut self,
        data: &mut BlackspaceState,
        handle: &mut PointerInnerHandle<'_, BlackspaceState>,
        event: &ButtonEvent,
    ) {
        handle.button(data, event);
        if handle.current_pressed().is_empty() {
            handle.unset_grab(self, data, event.serial, event.time, true);
        }
    }

    fn axis(
        &mut self,
        data: &mut BlackspaceState,
        handle: &mut PointerInnerHandle<'_, BlackspaceState>,
        details: AxisFrame,
    ) {
        handle.axis(data, details);
    }

    fn frame(&mut self, data: &mut BlackspaceState, handle: &mut PointerInnerHandle<'_, BlackspaceState>) {
        handle.frame(data);
    }

    fn gesture_swipe_begin(
        &mut self,
        data: &mut BlackspaceState,
        handle: &mut PointerInnerHandle<'_, BlackspaceState>,
        event: &GestureSwipeBeginEvent,
    ) {
        handle.gesture_swipe_begin(data, event);
    }

    fn gesture_swipe_update(
        &mut self,
        data: &mut BlackspaceState,
        handle: &mut PointerInnerHandle<'_, BlackspaceState>,
        event: &GestureSwipeUpdateEvent,
    ) {
        handle.gesture_swipe_update(data, event);
    }

    fn gesture_swipe_end(
        &mut self,
        data: &mut BlackspaceState,
        handle: &mut PointerInnerHandle<'_, BlackspaceState>,
        event: &GestureSwipeEndEvent,
    ) {
        handle.gesture_swipe_end(data, event);
    }

    fn gesture_pinch_begin(
        &mut self,
        data: &mut BlackspaceState,
        handle: &mut PointerInnerHandle<'_, BlackspaceState>,
        event: &GesturePinchBeginEvent,
    ) {
        handle.gesture_pinch_begin(data, event);
    }

    fn gesture_pinch_update(
        &mut self,
        data: &mut BlackspaceState,
        handle: &mut PointerInnerHandle<'_, BlackspaceState>,
        event: &GesturePinchUpdateEvent,
    ) {
        handle.gesture_pinch_update(data, event);
    }

    fn gesture_pinch_end(
        &mut self,
        data: &mut BlackspaceState,
        handle: &mut PointerInnerHandle<'_, BlackspaceState>,
        event: &GesturePinchEndEvent,
    ) {
        handle.gesture_pinch_end(data, event);
    }

    fn gesture_hold_begin(
        &mut self,
        data: &mut BlackspaceState,
        handle: &mut PointerInnerHandle<'_, BlackspaceState>,
        event: &GestureHoldBeginEvent,
    ) {
        handle.gesture_hold_begin(data, event);
    }

    fn gesture_hold_end(
        &mut self,
        data: &mut BlackspaceState,
        handle: &mut PointerInnerHandle<'_, BlackspaceState>,
        event: &GestureHoldEndEvent,
    ) {
        handle.gesture_hold_end(data, event);
    }

    fn start_data(&self) -> &GrabStartData<BlackspaceState> {
        &self.start_data
    }

    fn unset(&mut self, _data: &mut BlackspaceState) {}
}

pub struct ResizeSurfaceGrab {
    pub start_data: GrabStartData<BlackspaceState>,
    pub window: Window,
    pub initial_window_size: Size<i32, Logical>,
}

impl PointerGrab<BlackspaceState> for ResizeSurfaceGrab {
    fn motion(
        &mut self,
        data: &mut BlackspaceState,
        handle: &mut PointerInnerHandle<'_, BlackspaceState>,
        _focus: Option<(WlSurface, Point<f64, Logical>)>,
        event: &MotionEvent,
    ) {
        handle.motion(data, None, event);
        let delta = event.location - self.start_data.location;
        let new_w = (self.initial_window_size.w + delta.x as i32).max(320);
        let new_h = (self.initial_window_size.h + delta.y as i32).max(200);
        if let Some(toplevel) = self.window.toplevel() {
            toplevel.with_pending_state(|state| {
                state.size = Some((new_w, new_h).into());
            });
            toplevel.send_pending_configure();
        }
        data.dirty = true;
    }

    fn relative_motion(
        &mut self,
        data: &mut BlackspaceState,
        handle: &mut PointerInnerHandle<'_, BlackspaceState>,
        focus: Option<(WlSurface, Point<f64, Logical>)>,
        event: &RelativeMotionEvent,
    ) {
        handle.relative_motion(data, focus, event);
    }

    fn button(
        &mut self,
        data: &mut BlackspaceState,
        handle: &mut PointerInnerHandle<'_, BlackspaceState>,
        event: &ButtonEvent,
    ) {
        handle.button(data, event);
        if handle.current_pressed().is_empty() {
            handle.unset_grab(self, data, event.serial, event.time, true);
        }
    }

    fn axis(
        &mut self,
        data: &mut BlackspaceState,
        handle: &mut PointerInnerHandle<'_, BlackspaceState>,
        details: AxisFrame,
    ) {
        handle.axis(data, details);
    }

    fn frame(&mut self, data: &mut BlackspaceState, handle: &mut PointerInnerHandle<'_, BlackspaceState>) {
        handle.frame(data);
    }

    fn gesture_swipe_begin(
        &mut self,
        data: &mut BlackspaceState,
        handle: &mut PointerInnerHandle<'_, BlackspaceState>,
        event: &GestureSwipeBeginEvent,
    ) {
        handle.gesture_swipe_begin(data, event);
    }

    fn gesture_swipe_update(
        &mut self,
        data: &mut BlackspaceState,
        handle: &mut PointerInnerHandle<'_, BlackspaceState>,
        event: &GestureSwipeUpdateEvent,
    ) {
        handle.gesture_swipe_update(data, event);
    }

    fn gesture_swipe_end(
        &mut self,
        data: &mut BlackspaceState,
        handle: &mut PointerInnerHandle<'_, BlackspaceState>,
        event: &GestureSwipeEndEvent,
    ) {
        handle.gesture_swipe_end(data, event);
    }

    fn gesture_pinch_begin(
        &mut self,
        data: &mut BlackspaceState,
        handle: &mut PointerInnerHandle<'_, BlackspaceState>,
        event: &GesturePinchBeginEvent,
    ) {
        handle.gesture_pinch_begin(data, event);
    }

    fn gesture_pinch_update(
        &mut self,
        data: &mut BlackspaceState,
        handle: &mut PointerInnerHandle<'_, BlackspaceState>,
        event: &GesturePinchUpdateEvent,
    ) {
        handle.gesture_pinch_update(data, event);
    }

    fn gesture_pinch_end(
        &mut self,
        data: &mut BlackspaceState,
        handle: &mut PointerInnerHandle<'_, BlackspaceState>,
        event: &GesturePinchEndEvent,
    ) {
        handle.gesture_pinch_end(data, event);
    }

    fn gesture_hold_begin(
        &mut self,
        data: &mut BlackspaceState,
        handle: &mut PointerInnerHandle<'_, BlackspaceState>,
        event: &GestureHoldBeginEvent,
    ) {
        handle.gesture_hold_begin(data, event);
    }

    fn gesture_hold_end(
        &mut self,
        data: &mut BlackspaceState,
        handle: &mut PointerInnerHandle<'_, BlackspaceState>,
        event: &GestureHoldEndEvent,
    ) {
        handle.gesture_hold_end(data, event);
    }

    fn start_data(&self) -> &GrabStartData<BlackspaceState> {
        &self.start_data
    }

    fn unset(&mut self, _data: &mut BlackspaceState) {}
}

pub fn handle_input_event<B: InputBackend>(state: &mut BlackspaceState, event: InputEvent<B>) {
    match event {
        InputEvent::Keyboard { event } => {
            let serial = SERIAL_COUNTER.next_serial();
            let time = Event::time_msec(&event);
            let keycode = event.key_code();
            let key_state = event.state();
            let Some(keyboard) = state.seat.get_keyboard() else {
                return;
            };

            let action = keyboard.input::<KeyAction, _>(
                state,
                keycode,
                key_state,
                serial,
                time,
                |state, modifiers, handle| {
                    let raw = keycode.raw();
                    if key_state == KeyState::Released {
                        if state.suppressed_keys.remove(&raw) {
                            return FilterResult::Intercept(KeyAction::Forward);
                        }
                        return FilterResult::Forward;
                    }

                    let keysym = handle.modified_sym().raw();
                    let action = map_keybind(
                        modifiers.ctrl,
                        modifiers.alt,
                        modifiers.logo,
                        modifiers.shift,
                        keysym,
                    );
                    if action == KeyAction::Forward {
                        FilterResult::Forward
                    } else {
                        state.suppressed_keys.insert(raw);
                        FilterResult::Intercept(action)
                    }
                },
            );

            if let Some(action) = action {
                match action {
                    KeyAction::SwitchVt(vt) => {
                        if let Some(ref mut switcher) = state.vt_switcher {
                            switcher(vt);
                        }
                    }
                    KeyAction::SpawnTerminal => state.spawn_terminal(),
                    KeyAction::SpawnBrowser => state.spawn_browser(),
                    KeyAction::CloseFocused => state.close_focused_window(),
                    KeyAction::Quit => state.shutdown(),
                    KeyAction::Forward => {}
                }
            }
        }
        InputEvent::PointerMotion { event } => {
            let delta = event.delta();
            let bounds = state.output_union_bounds();
            let (new_x, new_y) = crate::state::clamp_pointer_to_bounds(
                state.pointer_location.x + delta.x,
                state.pointer_location.y + delta.y,
                bounds,
            );
            state.pointer_location = Point::from((new_x, new_y));
            state.dirty = true;

            let under = state.surface_under(state.pointer_location);
            if let Some(pointer) = state.seat.get_pointer() {
                pointer.motion(
                    state,
                    under,
                    &MotionEvent {
                        location: state.pointer_location,
                        serial: SERIAL_COUNTER.next_serial(),
                        time: event.time_msec(),
                    },
                );
                pointer.frame(state);
            }
        }
        InputEvent::PointerMotionAbsolute { event } => {
            let (min_x, min_y, max_x, max_y) = state.output_union_bounds();
            let total_w = (max_x - min_x).max(320);
            let total_h = (max_y - min_y).max(240);
            let local = event.position_transformed((total_w, total_h).into());
            let (clamped_x, clamped_y) = crate::state::clamp_pointer_to_bounds(
                local.x + min_x as f64,
                local.y + min_y as f64,
                (min_x, min_y, max_x, max_y),
            );
            let pos = Point::from((clamped_x, clamped_y));
            state.pointer_location = pos;
            state.dirty = true;

            let under = state.surface_under(pos);
            if let Some(pointer) = state.seat.get_pointer() {
                pointer.motion(
                    state,
                    under,
                    &MotionEvent {
                        location: pos,
                        serial: SERIAL_COUNTER.next_serial(),
                        time: event.time_msec(),
                    },
                );
                pointer.frame(state);
            }
        }
        InputEvent::PointerButton { event } => {
            let Some(pointer) = state.seat.get_pointer() else {
                return;
            };
            let serial = SERIAL_COUNTER.next_serial();
            let button = event.button_code();
            let btn_state = event.state();

            if btn_state == ButtonState::Pressed {
                let logo_held = state
                    .seat
                    .get_keyboard()
                    .map(|k| k.modifier_state().logo)
                    .unwrap_or(false);

                let under_window = state
                    .space
                    .element_under(state.pointer_location)
                    .map(|(w, loc)| (w.clone(), loc));

                if logo_held && let Some((window, loc)) = under_window.clone() {
                    if button == BTN_LEFT {
                        state.focus_window(&window, serial);
                        let start_data = GrabStartData {
                            focus: None,
                            button,
                            location: state.pointer_location,
                        };
                        pointer.set_grab(
                            state,
                            MoveSurfaceGrab {
                                start_data,
                                window,
                                initial_window_location: loc,
                            },
                            serial,
                            smithay::input::pointer::Focus::Clear,
                        );
                        return;
                    } else if button == BTN_RIGHT {
                        state.focus_window(&window, serial);
                        let size = window.geometry().size;
                        let start_data = GrabStartData {
                            focus: None,
                            button,
                            location: state.pointer_location,
                        };
                        pointer.set_grab(
                            state,
                            ResizeSurfaceGrab {
                                start_data,
                                window,
                                initial_window_size: size,
                            },
                            serial,
                            smithay::input::pointer::Focus::Clear,
                        );
                        return;
                    }
                }

                if let Some((hit_surf, _)) = state.surface_under(state.pointer_location) {
                    if let Some((window, _)) = under_window {
                        if window
                            .wl_surface()
                            .is_some_and(|ws| *ws == hit_surf)
                            || state.space.elements().any(|w| w.wl_surface().as_deref() == Some(&hit_surf))
                        {
                            state.focus_window(&window, serial);
                        } else {
                            state.focus_surface(Some(hit_surf), serial);
                        }
                    } else {
                        state.focus_surface(Some(hit_surf), serial);
                    }
                }
            }

            pointer.button(
                state,
                &ButtonEvent {
                    button,
                    state: btn_state,
                    serial,
                    time: event.time_msec(),
                },
            );
            pointer.frame(state);
            state.dirty = true;
        }
        InputEvent::PointerAxis { event } => {
            let source = event.source();
            let horiz = event
                .amount(Axis::Horizontal)
                .unwrap_or_else(|| event.amount_v120(Axis::Horizontal).unwrap_or(0.0) * 15.0 / 120.0);
            let vert = event
                .amount(Axis::Vertical)
                .unwrap_or_else(|| event.amount_v120(Axis::Vertical).unwrap_or(0.0) * 15.0 / 120.0);
            let mut frame = AxisFrame::new(event.time_msec()).source(source);
            if horiz != 0.0 {
                frame = frame.value(Axis::Horizontal, horiz);
            }
            if vert != 0.0 {
                frame = frame.value(Axis::Vertical, vert);
            }
            if source == AxisSource::Finger {
                if event.amount(Axis::Horizontal) == Some(0.0) {
                    frame = frame.stop(Axis::Horizontal);
                }
                if event.amount(Axis::Vertical) == Some(0.0) {
                    frame = frame.stop(Axis::Vertical);
                }
            }
            if let Some(pointer) = state.seat.get_pointer() {
                pointer.axis(state, frame);
                pointer.frame(state);
            }
        }
        _ => {}
    }
}
