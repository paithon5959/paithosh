pub mod wayland;
pub mod x11;

use crate::fonts::FontEngine;
use crate::icons::IconCache;
use crate::render::DrawCmd;
use crate::xkb::KeyEventKind;
use std::os::fd::RawFd;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CursorKind {
    Default,
    Pointer,
    Text,
}

#[derive(Debug, Clone)]
pub enum WindowEvent {
    PointerMove(f32, f32),
    PointerButton { x: f32, y: f32, pressed: bool },
    Scroll(f32, f32, f32), // x, y, delta_y
    Key(KeyEventKind),
    Resized { logical_w: u32, logical_h: u32, scale: f32 },
    CloseRequested,
}

pub trait DisplayBackend {
    fn is_standalone_window(&self) -> bool;
    fn uses_gpu(&self) -> bool {
        false
    }
    fn can_present(&self) -> bool {
        true
    }
    fn size_and_scale(&self) -> (u32, u32, f32);
    fn dispatch_pending(&mut self, events: &mut Vec<WindowEvent>) -> Result<(), String>;
    fn wait_events(
        &mut self,
        wake_fd: RawFd,
        timeout_ms: i32,
        events: &mut Vec<WindowEvent>,
    ) -> Result<bool, String>;
    fn flush(&mut self) -> Result<(), String>;
    fn set_cursor(&mut self, cursor: CursorKind);
    fn start_drag(&mut self);
    fn present_rgba(&mut self, rgba: &[u8], phys_w: u32, phys_h: u32) -> Result<(), String>;
    fn present_gpu(
        &mut self,
        _cmds: &[DrawCmd],
        _icons: &mut IconCache,
        _fonts: &mut FontEngine,
        _phys_w: u32,
        _phys_h: u32,
    ) -> Result<(), String> {
        Err("GPU rendering not supported by this backend".to_string())
    }
}
