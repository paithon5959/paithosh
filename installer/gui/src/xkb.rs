use std::ffi::{c_char, c_int, c_void};

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum KeyEventKind {
    Escape,
    Return,
    Backspace,
    Paste,
    Text(String),
    None,
}

type FnCtxNew = unsafe extern "C" fn(u32) -> *mut c_void;
type FnCtxUnref = unsafe extern "C" fn(*mut c_void);
type FnMapFromStr = unsafe extern "C" fn(*mut c_void, *const c_char, u32, u32) -> *mut c_void;
type FnMapUnref = unsafe extern "C" fn(*mut c_void);
type FnStateNew = unsafe extern "C" fn(*mut c_void) -> *mut c_void;
type FnStateUnref = unsafe extern "C" fn(*mut c_void);
type FnStateUpdateMask = unsafe extern "C" fn(*mut c_void, u32, u32, u32, u32, u32, u32) -> u32;
type FnStateKeySym = unsafe extern "C" fn(*mut c_void, u32) -> u32;
type FnStateKeyUtf8 = unsafe extern "C" fn(*mut c_void, u32, *mut c_char, usize) -> c_int;

struct XkbLib {
    _handle: *mut c_void,
    ctx_new: FnCtxNew,
    ctx_unref: FnCtxUnref,
    map_from_str: FnMapFromStr,
    map_unref: FnMapUnref,
    state_new: FnStateNew,
    state_unref: FnStateUnref,
    state_update_mask: FnStateUpdateMask,
    state_key_sym: FnStateKeySym,
    state_key_utf8: FnStateKeyUtf8,
}

unsafe fn load_sym<T>(handle: *mut c_void, name: &[u8]) -> Option<T> {
    let ptr = unsafe { libc::dlsym(handle, name.as_ptr() as *const c_char) };
    if ptr.is_null() {
        None
    } else {
        Some(unsafe { std::mem::transmute_copy(&ptr) })
    }
}

impl XkbLib {
    fn open() -> Option<Self> {
        let handle = unsafe { libc::dlopen(c"libxkbcommon.so.0".as_ptr(), libc::RTLD_LAZY | libc::RTLD_LOCAL) };
        if handle.is_null() {
            return None;
        }
        unsafe {
            let ctx_new = load_sym(handle, b"xkb_context_new\0")?;
            let ctx_unref = load_sym(handle, b"xkb_context_unref\0")?;
            let map_from_str = load_sym(handle, b"xkb_keymap_new_from_string\0")?;
            let map_unref = load_sym(handle, b"xkb_keymap_unref\0")?;
            let state_new = load_sym(handle, b"xkb_state_new\0")?;
            let state_unref = load_sym(handle, b"xkb_state_unref\0")?;
            let state_update_mask = load_sym(handle, b"xkb_state_update_mask\0")?;
            let state_key_sym = load_sym(handle, b"xkb_state_key_get_one_sym\0")?;
            let state_key_utf8 = load_sym(handle, b"xkb_state_key_get_utf8\0")?;
            Some(Self {
                _handle: handle,
                ctx_new,
                ctx_unref,
                map_from_str,
                map_unref,
                state_new,
                state_unref,
                state_update_mask,
                state_key_sym,
                state_key_utf8,
            })
        }
    }
}

pub struct KeyTranslator {
    lib: Option<XkbLib>,
    ctx: *mut c_void,
    keymap: *mut c_void,
    state: *mut c_void,
    shift: bool,
    ctrl: bool,
    caps: bool,
}

impl KeyTranslator {
    pub fn new() -> Self {
        let lib = XkbLib::open();
        let ctx = lib
            .as_ref()
            .map(|l| unsafe { (l.ctx_new)(0) })
            .unwrap_or(std::ptr::null_mut());
        Self {
            lib,
            ctx,
            keymap: std::ptr::null_mut(),
            state: std::ptr::null_mut(),
            shift: false,
            ctrl: false,
            caps: false,
        }
    }

    pub fn set_keymap_string(&mut self, map_str: &str) {
        let Some(ref l) = self.lib else { return };
        if self.ctx.is_null() {
            return;
        }
        let Ok(cstr) = std::ffi::CString::new(map_str) else { return };
        unsafe {
            if !self.state.is_null() {
                (l.state_unref)(self.state);
                self.state = std::ptr::null_mut();
            }
            if !self.keymap.is_null() {
                (l.map_unref)(self.keymap);
                self.keymap = std::ptr::null_mut();
            }
            self.keymap = (l.map_from_str)(self.ctx, cstr.as_ptr(), 1, 0);
            if !self.keymap.is_null() {
                self.state = (l.state_new)(self.keymap);
            }
        }
    }

    pub fn update_modifiers(&mut self, depressed: u32, latched: u32, locked: u32, group: u32) {
        self.shift = (depressed & 1) != 0;
        self.caps = (locked & 2) != 0;
        self.ctrl = (depressed & 4) != 0;
        if let Some(ref l) = self.lib
            && !self.state.is_null()
        {
            unsafe {
                (l.state_update_mask)(self.state, depressed, latched, locked, 0, 0, group);
            }
        }
    }

    pub fn update_fallback_mod_key(&mut self, evdev_key: u32, pressed: bool) {
        match evdev_key {
            42 | 54 => self.shift = pressed,
            29 | 97 => self.ctrl = pressed,
            58 if pressed => self.caps = !self.caps,
            _ => {}
        }
    }

    pub fn translate_evdev(&self, evdev_key: u32) -> KeyEventKind {
        if let Some(ref l) = self.lib
            && !self.state.is_null()
        {
            let xkb_key = evdev_key + 8;
            let sym = unsafe { (l.state_key_sym)(self.state, xkb_key) };
            match sym {
                0xff1b => return KeyEventKind::Escape,
                0xff0d | 0xff8d => return KeyEventKind::Return,
                0xff08 => return KeyEventKind::Backspace,
                0x0076 | 0x0056 if self.ctrl => return KeyEventKind::Paste,
                _ => {
                    if self.ctrl {
                        return KeyEventKind::None;
                    }
                    let mut buf = [0i8; 32];
                    let n = unsafe { (l.state_key_utf8)(self.state, xkb_key, buf.as_mut_ptr(), buf.len()) };
                    if n > 0 {
                        let bytes: Vec<u8> = buf[..(n as usize).min(buf.len())].iter().map(|&b| b as u8).collect();
                        if let Ok(s) = String::from_utf8(bytes) {
                            let filtered: String = s.chars().filter(|c| !c.is_control()).collect();
                            if !filtered.is_empty() {
                                return KeyEventKind::Text(filtered);
                            }
                        }
                    }
                    return KeyEventKind::None;
                }
            }
        }
        fallback_evdev(evdev_key, self.shift, self.caps, self.ctrl)
    }
}

impl Drop for KeyTranslator {
    fn drop(&mut self) {
        if let Some(ref l) = self.lib {
            unsafe {
                if !self.state.is_null() {
                    (l.state_unref)(self.state);
                }
                if !self.keymap.is_null() {
                    (l.map_unref)(self.keymap);
                }
                if !self.ctx.is_null() {
                    (l.ctx_unref)(self.ctx);
                }
            }
        }
    }
}

pub fn fallback_evdev(code: u32, shift: bool, caps: bool, ctrl: bool) -> KeyEventKind {
    match code {
        1 => KeyEventKind::Escape,
        28 | 96 => KeyEventKind::Return,
        14 => KeyEventKind::Backspace,
        47 if ctrl => KeyEventKind::Paste,
        _ if ctrl => KeyEventKind::None,
        57 => KeyEventKind::Text(" ".to_string()),
        2..=13 => {
            let un = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0', '-', '='];
            let sh = ['!', '@', '#', '$', '%', '^', '&', '*', '(', ')', '_', '+'];
            let idx = (code - 2) as usize;
            KeyEventKind::Text((if shift { sh[idx] } else { un[idx] }).to_string())
        }
        16..=27 => {
            let un = ['q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p', '[', ']'];
            let sh = ['Q', 'W', 'E', 'R', 'T', 'Y', 'U', 'I', 'O', 'P', '{', '}'];
            let idx = (code - 16) as usize;
            let upper = if idx < 10 { shift ^ caps } else { shift };
            KeyEventKind::Text((if upper { sh[idx] } else { un[idx] }).to_string())
        }
        30..=41 => {
            let un = ['a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l', ';', '\'', '`'];
            let sh = ['A', 'S', 'D', 'F', 'G', 'H', 'J', 'K', 'L', ':', '"', '~'];
            let idx = (code - 30) as usize;
            let upper = if idx < 9 { shift ^ caps } else { shift };
            KeyEventKind::Text((if upper { sh[idx] } else { un[idx] }).to_string())
        }
        43..=53 => {
            let un = ['\\', 'z', 'x', 'c', 'v', 'b', 'n', 'm', ',', '.', '/'];
            let sh = ['|', 'Z', 'X', 'C', 'V', 'B', 'N', 'M', '<', '>', '?'];
            let idx = (code - 43) as usize;
            let upper = if (1..=7).contains(&idx) { shift ^ caps } else { shift };
            KeyEventKind::Text((if upper { sh[idx] } else { un[idx] }).to_string())
        }
        _ => KeyEventKind::None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fallback_evdev_translates_basic_keys() {
        assert_eq!(fallback_evdev(1, false, false, false), KeyEventKind::Escape);
        assert_eq!(fallback_evdev(28, false, false, false), KeyEventKind::Return);
        assert_eq!(fallback_evdev(14, false, false, false), KeyEventKind::Backspace);
        assert_eq!(fallback_evdev(47, false, false, true), KeyEventKind::Paste);
        assert_eq!(fallback_evdev(30, false, false, false), KeyEventKind::Text("a".into()));
        assert_eq!(fallback_evdev(30, true, false, false), KeyEventKind::Text("A".into()));
        assert_eq!(fallback_evdev(2, true, false, false), KeyEventKind::Text("!".into()));
    }
}
