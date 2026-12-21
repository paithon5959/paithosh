use std::fs;
use std::io::{self, Read};
use std::path::Path;

use serde_json::{Map, Value};

use crate::util::{py_round, py_round_decimals};

const PREFIX: &str = "paish:";
const SCHEMA_VERSION: u64 = 5;
const WALLPAPER_COLOR_MODES: [&str; 2] = ["Solid", "Gradient"];

const B64URL: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
const NAME_ALPHABET: &[u8; 40] = b"abcdefghijklmnopqrstuvwxyz0123456789-_ .";
const MAX_NAME_LEN: usize = 31;

const PRESET_NAMES: &[&str] = &[
    "OLED Pure",
    "Mica Dark",
    "Adaptive",
    "Nord Frost",
    "Mica Monochrome",
    "Catppuccin Mocha",
];
const SURFACE_THEME_NAMES: &[&str] = &["OLED Pure", "Mica Dark", "Adaptive"];
const ISLAND_RADII: &[&str] = &["12px", "18px", "26px (Default)"];
const CURSOR_STYLES: &[&str] = &["sharp", "soft", "wedge"];
const CURSOR_COLOR_MODES: &[&str] = &["auto", "theme", "fixed"];
const LOCK_EFFECT_PRESETS: &[&str] = &["none", "snow", "rain", "wind"];
const LOCK_AMBIENT_SOUNDS: &[&str] = &["none", "wind", "rain", "snow"];

fn b64_idx(ch: u8) -> Option<u8> {
    match ch {
        b'A'..=b'Z' => Some(ch - b'A'),
        b'a'..=b'z' => Some(ch - b'a' + 26),
        b'0'..=b'9' => Some(ch - b'0' + 52),
        b'-' => Some(62),
        b'_' => Some(63),
        _ => None,
    }
}

fn name_idx(ch: char) -> Option<usize> {
    if !ch.is_ascii() {
        return None;
    }
    let b = ch as u8;
    NAME_ALPHABET.iter().position(|&x| x == b)
}

fn json_as_f64(val: Option<&Value>) -> Option<f64> {
    match val? {
        Value::Null => None,
        Value::Bool(b) => Some(if *b { 1.0 } else { 0.0 }),
        Value::Number(n) => n.as_f64(),
        Value::String(s) => s.trim().parse::<f64>().ok(),
        _ => None,
    }
}

fn clamp_int(val: Option<&Value>, lo: i64, hi: i64, default: i64) -> i64 {
    let n = match json_as_f64(val) {
        Some(f) if f.is_finite() => py_round(f) as i64,
        _ => default,
    };
    n.clamp(lo, hi)
}

fn clamp_int_from_f64(val: f64, lo: i64, hi: i64, default: i64) -> i64 {
    if !val.is_finite() {
        return default.clamp(lo, hi);
    }
    (py_round(val) as i64).clamp(lo, hi)
}

fn clamp_float(val: Option<&Value>, lo: f64, hi: f64, default: f64) -> f64 {
    let f = match json_as_f64(val) {
        Some(v) => v,
        None => default,
    };
    f.clamp(lo, hi)
}

fn to_bool(val: Option<&Value>, default: bool) -> bool {
    match val {
        None => default,
        Some(Value::Bool(b)) => *b,
        Some(Value::Number(n)) => n.as_f64().unwrap_or(0.0) >= 0.5,
        Some(Value::String(s)) => {
            matches!(s.trim().to_lowercase().as_str(), "1" | "true" | "yes" | "on")
        }
        _ => default,
    }
}

fn str_idx(list: &[&str], val: Option<&Value>, default: usize) -> usize {
    if let Some(Value::String(s)) = val
        && let Some(pos) = list.iter().position(|&item| item == s)
    {
        return pos;
    }
    default
}

fn str_or(val: Option<&Value>, default: &str) -> String {
    match val {
        None | Some(Value::Null) => default.to_string(),
        Some(Value::String(s)) => s.clone(),
        Some(Value::Bool(b)) => if *b { "True" } else { "False" }.to_string(),
        Some(other) => other.to_string(),
    }
}

fn normalize_island_radius_idx(val: Option<&Value>) -> u64 {
    let s = match val {
        None | Some(Value::Null) => "26px (Default)".to_string(),
        Some(Value::String(st)) => {
            if st.is_empty() {
                "26px (Default)".to_string()
            } else {
                st.clone()
            }
        }
        Some(other) => other.to_string(),
    };
    if s.contains("12") {
        0
    } else if s.contains("18") {
        1
    } else {
        2
    }
}

fn normalize_hex_rgb(val: Option<&Value>) -> u64 {
    let s = match val {
        None | Some(Value::Null) => "ffffff".to_string(),
        Some(Value::String(st)) => {
            if st.is_empty() {
                "ffffff".to_string()
            } else {
                st.clone()
            }
        }
        Some(other) => other.to_string(),
    };
    let raw: String = s
        .chars()
        .filter(|c| c.is_ascii_hexdigit())
        .map(|c| c.to_ascii_lowercase())
        .collect();
    if raw.len() != 6 {
        0xffffff
    } else {
        u64::from_str_radix(&raw, 16).unwrap_or(0xffffff)
    }
}

fn opt_hex_rgb(val: Option<&Value>) -> Option<u64> {
    let s = str_or(val, "");
    let raw: String = s
        .trim()
        .chars()
        .filter(|c| c.is_ascii_hexdigit())
        .map(|c| c.to_ascii_lowercase())
        .collect();
    if raw.len() != 6 {
        None
    } else {
        u64::from_str_radix(&raw, 16).ok()
    }
}

fn normalize_profile_name(val: Option<&Value>) -> String {
    let raw = str_or(val, "").trim().to_lowercase();
    let mut out = String::with_capacity(raw.len());
    for ch in raw.chars() {
        if name_idx(ch).is_some() {
            out.push(ch);
        } else {
            out.push('_');
        }
    }
    let cleaned = out.trim_matches(|c| c == '_' || c == ' ');
    cleaned.chars().take(MAX_NAME_LEN).collect()
}

struct BitWriter {
    bits: Vec<u8>,
}

impl BitWriter {
    fn new() -> Self {
        Self { bits: Vec::with_capacity(320) }
    }

    fn write(&mut self, value: u64, width: usize) {
        let mask = if width >= 64 { u64::MAX } else { (1u64 << width) - 1 };
        let v = value & mask;
        for shift in (0..width).rev() {
            self.bits.push(((v >> shift) & 1) as u8);
        }
    }

    fn to_b64url(&self) -> String {
        let mut bits = self.bits.clone();
        let rem = bits.len() % 6;
        if rem != 0 {
            bits.resize(bits.len() + (6 - rem), 0);
        }
        let mut out = String::with_capacity(bits.len() / 6);
        for chunk in bits.chunks_exact(6) {
            let idx = ((chunk[0] << 5)
                | (chunk[1] << 4)
                | (chunk[2] << 3)
                | (chunk[3] << 2)
                | (chunk[4] << 1)
                | chunk[5]) as usize;
            out.push(B64URL[idx] as char);
        }
        out
    }
}

struct BitReader {
    bits: Vec<u8>,
    pos: usize,
}

impl BitReader {
    fn from_payload(payload: &str) -> Result<Self, String> {
        let mut bits = Vec::with_capacity(payload.len() * 6);
        for ch in payload.chars() {
            if !ch.is_ascii() {
                return Err(format!("Invalid base64url character: {:?}", ch));
            }
            let Some(idx) = b64_idx(ch as u8) else {
                return Err(format!("Invalid base64url character: {:?}", ch));
            };
            for shift in (0..6).rev() {
                bits.push((idx >> shift) & 1);
            }
        }
        Ok(Self { bits, pos: 0 })
    }

    fn remaining(&self) -> usize {
        self.bits.len() - self.pos
    }

    fn read(&mut self, width: usize) -> Result<u64, String> {
        if self.remaining() < width {
            return Err("Unexpected end of paish bitstream".to_string());
        }
        let mut val = 0u64;
        for _ in 0..width {
            val = (val << 1) | u64::from(self.bits[self.pos]);
            self.pos += 1;
        }
        Ok(val)
    }
}

pub fn encode_state(state: &Map<String, Value>) -> String {
    let mut bw = BitWriter::new();

    // 0. Header (4 bits)
    bw.write(SCHEMA_VERSION, 4);

    // 1. Theme & Accent (48 bits)
    let preset_val = state.get("presetName").or_else(|| state.get("activePreset"));
    bw.write(str_idx(&PRESET_NAMES, preset_val, 0) as u64, 4);
    bw.write(str_idx(&SURFACE_THEME_NAMES, state.get("globalSurfaceTheme"), 0) as u64, 3);
    bw.write(u64::from(to_bool(state.get("customAccentActive"), false)), 1);
    let accent_mode = str_or(state.get("accentMode"), "Solid");
    bw.write(u64::from(accent_mode == "Gradient"), 1);
    let hue = clamp_float(state.get("hueVal"), 0.0, 1.0, 0.0);
    let sat = clamp_float(state.get("satVal"), 0.0, 1.0, 0.0);
    let val = clamp_float(state.get("valVal"), 0.0, 1.0, 0.92);
    bw.write(clamp_int_from_f64(hue * 360.0, 0, 360, 0) as u64, 9);
    bw.write(clamp_int_from_f64(sat * 100.0, 0, 100, 0) as u64, 7);
    bw.write(clamp_int_from_f64(val * 100.0, 0, 100, 92) as u64, 7);
    bw.write(clamp_int(state.get("gradientAngle"), 0, 360, 135) as u64, 9);
    bw.write(u64::from(to_bool(state.get("gooeyEnabled"), true)), 1);
    let speed = clamp_float(state.get("speedMultiplier"), 0.5, 2.5, 1.0);
    bw.write(clamp_int_from_f64((speed - 0.5) * 20.0, 0, 40, 10) as u64, 6);

    // 2. Decoration, Motion & Blur (51 bits)
    bw.write(clamp_int(state.get("cornerRounding"), 0, 28, 18) as u64, 5);
    bw.write(u64::from(to_bool(state.get("shadowEnabled"), true)), 1);
    bw.write(clamp_int(state.get("shadowRange"), 0, 48, 24) as u64, 6);
    let inact = clamp_float(state.get("inactiveOpacity"), 0.6, 1.0, 0.96);
    bw.write(clamp_int_from_f64(inact * 100.0 - 60.0, 0, 40, 36) as u64, 6);
    bw.write(u64::from(to_bool(state.get("animationsEnabled"), true)), 1);
    bw.write((clamp_int(state.get("springStiffness"), 80, 600, 260) - 80) as u64, 10);
    bw.write((clamp_int(state.get("springDamping"), 5, 60, 23) - 5) as u64, 6);
    bw.write(u64::from(to_bool(state.get("blurEnabled"), true)), 1);
    bw.write((clamp_int(state.get("blurSize"), 1, 24, 6) - 1) as u64, 5);
    bw.write((clamp_int(state.get("blurPasses"), 1, 6, 2) - 1) as u64, 3);
    let vib = clamp_float(state.get("blurVibrancy"), 0.0, 1.0, 0.12);
    bw.write(clamp_int_from_f64(vib * 100.0, 0, 100, 12) as u64, 7);

    // 3. Layout & Dynamic Island (30 bits)
    let layout_name = str_or(state.get("layoutName"), "tiling");
    bw.write(u64::from(layout_name == "floating"), 1);
    bw.write((clamp_int(state.get("masterRatio"), 30, 80, 55) - 30) as u64, 6);
    bw.write(u64::from(to_bool(state.get("preserveSplit"), true)), 1);
    bw.write(clamp_int(state.get("gapsIn"), 0, 32, 6) as u64, 6);
    bw.write(clamp_int(state.get("gapsOut"), 0, 48, 12) as u64, 6);
    bw.write(clamp_int(state.get("borderSize"), 0, 6, 1) as u64, 3);
    bw.write(u64::from(to_bool(state.get("activeBorderHighlight"), true)), 1);
    let bar_pos = str_or(state.get("barPosition"), "top");
    bw.write(u64::from(bar_pos == "bottom"), 1);
    bw.write(normalize_island_radius_idx(state.get("islandCornerRadius")), 2);
    bw.write(u64::from(to_bool(state.get("topEdgeOffset"), true)), 1);
    bw.write(u64::from(to_bool(state.get("hideBarFullscreen"), true)), 1);
    bw.write(u64::from(to_bool(state.get("autoHideOnOverlap"), false)), 1);

    // 4. Cursor (35 bits)
    bw.write(str_idx(&CURSOR_STYLES, state.get("cursorStyle"), 0) as u64, 2);
    bw.write((clamp_int(state.get("cursorSize"), 16, 64, 24) - 16) as u64, 6);
    bw.write(str_idx(&CURSOR_COLOR_MODES, state.get("cursorColorMode"), 0) as u64, 2);
    bw.write(normalize_hex_rgb(state.get("cursorFixedColor")), 24);
    bw.write(u64::from(to_bool(state.get("cursorMotionBlur"), false)), 1);

    // 5. Lock Screen (30 bits)
    bw.write(str_idx(&LOCK_EFFECT_PRESETS, state.get("lockEffectPreset"), 0) as u64, 2);
    bw.write(str_idx(&LOCK_AMBIENT_SOUNDS, state.get("lockAmbientSound"), 1) as u64, 2);
    bw.write(u64::from(to_bool(state.get("lockSilentMode"), false)), 1);
    bw.write(u64::from(to_bool(state.get("lockSfxEnabled"), true)), 1);
    bw.write(u64::from(to_bool(state.get("lockShowNotifications"), true)), 1);
    bw.write(u64::from(to_bool(state.get("lockHideNotifContent"), false)), 1);
    bw.write(u64::from(to_bool(state.get("lockShowMedia"), true)), 1);
    bw.write(u64::from(to_bool(state.get("lockShowSystemAlerts"), true)), 1);
    bw.write((clamp_int(state.get("lockEffectIntensity"), 50, 150, 100) - 50) as u64, 7);
    bw.write((clamp_int(state.get("lockAmbientVolume"), 5, 100, 35) - 5) as u64, 7);
    bw.write((clamp_int(state.get("lockDimOpacity"), 15, 75, 36) - 15) as u64, 6);

    // 6. Embedded Profile / Preset Name (5 + 6*L bits)
    let clean_name = normalize_profile_name(state.get("profileName"));
    bw.write(clean_name.len() as u64, 5);
    for ch in clean_name.chars() {
        bw.write(name_idx(ch).unwrap_or(0) as u64, 6);
    }

    // 7. Extended Colors & Gradients (v3)
    let shell_grad = to_bool(state.get("shellGradientEnabled"), false);
    bw.write(u64::from(shell_grad), 1);
    if shell_grad {
        bw.write(normalize_hex_rgb(state.get("pillBg2")), 24);
    }

    let surf_grad = to_bool(state.get("surfaceGradientEnabled"), false);
    bw.write(u64::from(surf_grad), 1);
    if surf_grad {
        bw.write(normalize_hex_rgb(state.get("surfaceBg2")), 24);
    }

    let custom_acc2 = to_bool(state.get("customAccent2Active"), false);
    bw.write(u64::from(custom_acc2), 1);
    if custom_acc2 {
        bw.write(normalize_hex_rgb(state.get("accent2")), 24);
    }

    let palette_slots = [
        opt_hex_rgb(state.get("customPillBg")),
        opt_hex_rgb(state.get("customSurfaceBg")),
        opt_hex_rgb(state.get("customSurfaceRaised")),
        opt_hex_rgb(state.get("customText")),
        opt_hex_rgb(state.get("customBorderColor")),
    ];
    let has_palette = palette_slots.iter().any(|x| x.is_some());
    bw.write(u64::from(has_palette), 1);
    if has_palette {
        for slot_rgb in palette_slots {
            if let Some(rgb) = slot_rgb {
                bw.write(1, 1);
                bw.write(rgb, 24);
            } else {
                bw.write(0, 1);
            }
        }
    }

    // 8. Adaptive Wallpaper Color Mode (v4: 2 bits)
    let wp_disabled = to_bool(state.get("wallpapersDisabled"), false);
    let wp_enabled = !wp_disabled && to_bool(state.get("wallpaperColorEnabled"), false);
    let wp_mode_idx = if str_or(state.get("wallpaperColorMode"), "Solid")
        .trim()
        .eq_ignore_ascii_case("gradient")
    {
        1
    } else {
        0
    };
    bw.write(u64::from(wp_enabled), 1);
    bw.write(wp_mode_idx, 1);

    // 9. Wallpapers Disabled Flag (v5: 1 bit)
    bw.write(u64::from(wp_disabled), 1);

    format!("{PREFIX}{}", bw.to_b64url())
}

pub fn decode_code(code: &str) -> Result<Value, String> {
    let raw = code.trim();
    if !raw.starts_with(PREFIX) {
        return Err("Invalid prefix: expected lowercase 'paish:'".to_string());
    }
    let payload = raw[PREFIX.len()..].trim();
    if payload.is_empty() {
        return Err("Empty paish payload".to_string());
    }

    let mut br = BitReader::from_payload(payload)?;

    // 0. Header (4 bits)
    let version = br.read(4)?;
    if !matches!(version, 2..=5) {
        return Err(format!("Unsupported paish schema version: {version}"));
    }

    // 1. Theme & Accent (48 bits)
    let preset_idx = (br.read(4)? as usize).min(PRESET_NAMES.len() - 1);
    let surface_idx = (br.read(3)? as usize).min(SURFACE_THEME_NAMES.len() - 1);
    let custom_accent = br.read(1)? == 1;
    let accent_mode = if br.read(1)? == 1 { "Gradient" } else { "Solid" };
    let hue_val = py_round_decimals((br.read(9)?.min(360) as f64) / 360.0, 4);
    let sat_val = py_round_decimals((br.read(7)?.min(100) as f64) / 100.0, 2);
    let val_val = py_round_decimals((br.read(7)?.min(100) as f64) / 100.0, 2);
    let gradient_angle = br.read(9)?.min(360);
    let gooey_enabled = br.read(1)? == 1;
    let speed_multiplier = py_round_decimals(0.5 + (br.read(6)?.min(40) as f64) * 0.05, 2);

    // 2. Decoration, Motion & Blur (51 bits)
    let corner_rounding = br.read(5)?.min(28);
    let shadow_enabled = br.read(1)? == 1;
    let shadow_range = br.read(6)?.min(48);
    let inactive_opacity = py_round_decimals(((60 + br.read(6)?.min(40)) as f64) / 100.0, 2);
    let animations_enabled = br.read(1)? == 1;
    let spring_stiffness = 80 + br.read(10)?.min(520);
    let spring_damping = 5 + br.read(6)?.min(55);
    let blur_enabled = br.read(1)? == 1;
    let blur_size = 1 + br.read(5)?.min(23);
    let blur_passes = 1 + br.read(3)?.min(5);
    let blur_vibrancy = py_round_decimals((br.read(7)?.min(100) as f64) / 100.0, 2);

    // 3. Layout & Dynamic Island (30 bits)
    let layout_name = if br.read(1)? == 1 { "floating" } else { "tiling" };
    let master_ratio = 30 + br.read(6)?.min(50);
    let preserve_split = br.read(1)? == 1;
    let gaps_in = br.read(6)?.min(32);
    let gaps_out = br.read(6)?.min(48);
    let border_size = br.read(3)?.min(6);
    let active_border_highlight = br.read(1)? == 1;
    let bar_position = if br.read(1)? == 1 { "bottom" } else { "top" };
    let island_rad_idx = (br.read(2)? as usize).min(ISLAND_RADII.len() - 1);
    let top_edge_offset = br.read(1)? == 1;
    let hide_bar_fullscreen = br.read(1)? == 1;
    let auto_hide_on_overlap = br.read(1)? == 1;

    // 4. Cursor (35 bits)
    let cursor_style_idx = (br.read(2)? as usize).min(CURSOR_STYLES.len() - 1);
    let cursor_size = 16 + br.read(6)?.min(48);
    let cursor_color_mode_idx = (br.read(2)? as usize).min(CURSOR_COLOR_MODES.len() - 1);
    let cursor_fixed_rgb = br.read(24)?;
    let cursor_motion_blur = br.read(1)? == 1;

    // 5. Lock Screen (30 bits)
    let lock_effect_idx = (br.read(2)? as usize).min(LOCK_EFFECT_PRESETS.len() - 1);
    let lock_sound_idx = (br.read(2)? as usize).min(LOCK_AMBIENT_SOUNDS.len() - 1);
    let lock_silent = br.read(1)? == 1;
    let lock_sfx = br.read(1)? == 1;
    let lock_show_notif = br.read(1)? == 1;
    let lock_hide_notif = br.read(1)? == 1;
    let lock_show_media = br.read(1)? == 1;
    let lock_show_alerts = br.read(1)? == 1;
    let lock_intensity = 50 + br.read(7)?.min(100);
    let lock_volume = 5 + br.read(7)?.min(95);
    let lock_dim = 15 + br.read(6)?.min(60);

    // 6. Embedded Profile / Preset Name (5 + 6*L bits)
    let name_len = br.read(5)? as usize;
    let mut profile_name = String::with_capacity(name_len);
    for _ in 0..name_len {
        let c_idx = br.read(6)? as usize;
        if c_idx < NAME_ALPHABET.len() {
            profile_name.push(NAME_ALPHABET[c_idx] as char);
        }
    }

    // 7. Extended Colors & Gradients (v3; clean defaults for v2)
    let mut shell_grad = false;
    let mut pill_bg2 = String::new();
    let mut surf_grad = false;
    let mut surf_bg2 = String::new();
    let mut custom_acc2 = false;
    let mut accent2 = String::new();
    let mut custom_palette = false;
    let mut c_pill = String::new();
    let mut c_surf = String::new();
    let mut c_raised = String::new();
    let mut c_text = String::new();
    let mut c_border = String::new();

    let mut wp_enabled = false;
    let mut wp_mode = "Solid";
    let mut wp_disabled = false;

    if version >= 3 && br.remaining() >= 4 {
        shell_grad = br.read(1)? == 1;
        if shell_grad {
            pill_bg2 = format!("#{:06x}", br.read(24)?);
        }
        surf_grad = br.read(1)? == 1;
        if surf_grad {
            surf_bg2 = format!("#{:06x}", br.read(24)?);
        }
        custom_acc2 = br.read(1)? == 1;
        if custom_acc2 {
            accent2 = format!("#{:06x}", br.read(24)?);
        }
        custom_palette = br.read(1)? == 1;
        if custom_palette {
            let mut decoded_slots = [String::new(), String::new(), String::new(), String::new(), String::new()];
            for slot in &mut decoded_slots {
                if br.read(1)? == 1 {
                    *slot = format!("#{:06x}", br.read(24)?);
                }
            }
            [c_pill, c_surf, c_raised, c_text, c_border] = decoded_slots;
        }
    }

    if version >= 4 && br.remaining() >= 2 {
        wp_enabled = br.read(1)? == 1;
        wp_mode = WALLPAPER_COLOR_MODES[br.read(1)? as usize];
    }

    if version >= 5 && br.remaining() >= 1 {
        wp_disabled = br.read(1)? == 1;
        if wp_disabled {
            wp_enabled = false;
        }
    }

    let mut out = Map::new();
    out.insert("version".into(), Value::from(version));
    out.insert("presetName".into(), Value::from(PRESET_NAMES[preset_idx]));
    out.insert("globalSurfaceTheme".into(), Value::from(SURFACE_THEME_NAMES[surface_idx]));
    out.insert("customAccentActive".into(), Value::from(custom_accent));
    out.insert("accentMode".into(), Value::from(accent_mode));
    out.insert("hueVal".into(), Value::from(hue_val));
    out.insert("satVal".into(), Value::from(sat_val));
    out.insert("valVal".into(), Value::from(val_val));
    out.insert("gradientAngle".into(), Value::from(gradient_angle));
    out.insert("gooeyEnabled".into(), Value::from(gooey_enabled));
    out.insert("speedMultiplier".into(), Value::from(speed_multiplier));
    out.insert("cornerRounding".into(), Value::from(corner_rounding));
    out.insert("shadowEnabled".into(), Value::from(shadow_enabled));
    out.insert("shadowRange".into(), Value::from(shadow_range));
    out.insert("inactiveOpacity".into(), Value::from(inactive_opacity));
    out.insert("animationsEnabled".into(), Value::from(animations_enabled));
    out.insert("springStiffness".into(), Value::from(spring_stiffness));
    out.insert("springDamping".into(), Value::from(spring_damping));
    out.insert("blurEnabled".into(), Value::from(blur_enabled));
    out.insert("blurSize".into(), Value::from(blur_size));
    out.insert("blurPasses".into(), Value::from(blur_passes));
    out.insert("blurVibrancy".into(), Value::from(blur_vibrancy));
    out.insert("layoutName".into(), Value::from(layout_name));
    out.insert("masterRatio".into(), Value::from(master_ratio));
    out.insert("preserveSplit".into(), Value::from(preserve_split));
    out.insert("gapsIn".into(), Value::from(gaps_in));
    out.insert("gapsOut".into(), Value::from(gaps_out));
    out.insert("borderSize".into(), Value::from(border_size));
    out.insert("activeBorderHighlight".into(), Value::from(active_border_highlight));
    out.insert("barPosition".into(), Value::from(bar_position));
    out.insert("islandCornerRadius".into(), Value::from(ISLAND_RADII[island_rad_idx]));
    out.insert("topEdgeOffset".into(), Value::from(top_edge_offset));
    out.insert("hideBarFullscreen".into(), Value::from(hide_bar_fullscreen));
    out.insert("autoHideOnOverlap".into(), Value::from(auto_hide_on_overlap));
    out.insert("cursorStyle".into(), Value::from(CURSOR_STYLES[cursor_style_idx]));
    out.insert("cursorSize".into(), Value::from(cursor_size));
    out.insert("cursorColorMode".into(), Value::from(CURSOR_COLOR_MODES[cursor_color_mode_idx]));
    out.insert("cursorFixedColor".into(), Value::from(format!("#{cursor_fixed_rgb:06x}")));
    out.insert("cursorMotionBlur".into(), Value::from(cursor_motion_blur));
    out.insert("lockEffectPreset".into(), Value::from(LOCK_EFFECT_PRESETS[lock_effect_idx]));
    out.insert("lockAmbientSound".into(), Value::from(LOCK_AMBIENT_SOUNDS[lock_sound_idx]));
    out.insert("lockSilentMode".into(), Value::from(lock_silent));
    out.insert("lockSfxEnabled".into(), Value::from(lock_sfx));
    out.insert("lockShowNotifications".into(), Value::from(lock_show_notif));
    out.insert("lockHideNotifContent".into(), Value::from(lock_hide_notif));
    out.insert("lockShowMedia".into(), Value::from(lock_show_media));
    out.insert("lockShowSystemAlerts".into(), Value::from(lock_show_alerts));
    out.insert("lockEffectIntensity".into(), Value::from(lock_intensity));
    out.insert("lockAmbientVolume".into(), Value::from(lock_volume));
    out.insert("lockDimOpacity".into(), Value::from(lock_dim));
    out.insert("profileName".into(), Value::from(profile_name));
    out.insert("shellGradientEnabled".into(), Value::from(shell_grad));
    out.insert("pillBg2".into(), Value::from(pill_bg2));
    out.insert("surfaceGradientEnabled".into(), Value::from(surf_grad));
    out.insert("surfaceBg2".into(), Value::from(surf_bg2));
    out.insert("customAccent2Active".into(), Value::from(custom_acc2));
    out.insert("accent2".into(), Value::from(accent2));
    out.insert("customPaletteActive".into(), Value::from(custom_palette));
    out.insert("customPillBg".into(), Value::from(c_pill));
    out.insert("customSurfaceBg".into(), Value::from(c_surf));
    out.insert("customSurfaceRaised".into(), Value::from(c_raised));
    out.insert("customText".into(), Value::from(c_text));
    out.insert("customBorderColor".into(), Value::from(c_border));
    out.insert("wallpaperColorEnabled".into(), Value::from(wp_enabled));
    out.insert("wallpaperColorMode".into(), Value::from(wp_mode));
    out.insert("wallpapersDisabled".into(), Value::from(wp_disabled));
    Ok(Value::Object(out))
}

fn self_test() -> Result<(), String> {
    let legacy_v2 = "paish:Iz0t1iUEqGSKZCNBJGYxiqBB___-FtkeVOGIKAoWm";
    let dec_v2 = decode_code(legacy_v2)?;
    assert_eq!(dec_v2["version"], 2);
    assert_eq!(dec_v2["shellGradientEnabled"], false);
    assert_eq!(dec_v2["customPaletteActive"], false);
    assert_eq!(dec_v2["customPillBg"], "");
    assert_eq!(dec_v2["wallpaperColorEnabled"], false);
    assert_eq!(dec_v2["wallpaperColorMode"], "Solid");
    assert_eq!(dec_v2["wallpapersDisabled"], false);

    let mut inv = Map::new();
    inv.insert("wallpapersDisabled".into(), Value::Bool(true));
    inv.insert("wallpaperColorEnabled".into(), Value::Bool(true));
    inv.insert("wallpaperColorMode".into(), Value::String("Gradient".into()));
    let inv_code = encode_state(&inv);
    let inv_dec = decode_code(&inv_code)?;
    assert_eq!(inv_dec["wallpapersDisabled"], true);
    assert_eq!(inv_dec["wallpaperColorEnabled"], false);

    let c0 = encode_state(&Map::new());
    let mut named = Map::new();
    named.insert("presetName".into(), Value::String("Nord Frost".into()));
    named.insert("profileName".into(), Value::String("nord-frost".into()));
    let c1 = encode_state(&named);
    assert!(c0.len() <= 48);
    assert_eq!(encode_state(decode_code(&c1)?.as_object().unwrap()), c1);

    println!("OK (paish self-test passed: {}, {})", c0, c1);
    Ok(())
}

pub fn run(args: &[String]) -> i32 {
    if args.is_empty() {
        eprintln!("paish error: missing subcommand");
        return 2;
    }
    match args[0].as_str() {
        "self-test" => match self_test() {
            Ok(()) => 0,
            Err(e) => {
                eprintln!("paish error: {e}");
                1
            }
        },
        "encode" => {
            let mut json_str: Option<String> = None;
            let mut out_path: Option<String> = None;
            let mut i = 1;
            while i < args.len() {
                match args[i].as_str() {
                    "--json" if i + 1 < args.len() => {
                        json_str = Some(args[i + 1].clone());
                        i += 2;
                    }
                    "--out" if i + 1 < args.len() => {
                        out_path = Some(args[i + 1].clone());
                        i += 2;
                    }
                    _ => return 2,
                }
            }
            let raw_json = match json_str {
                Some(s) => s,
                None => {
                    let mut buf = String::new();
                    if io::stdin().read_to_string(&mut buf).is_err() {
                        eprintln!("paish error: failed reading stdin");
                        return 1;
                    }
                    buf
                }
            };
            let val: Value = match serde_json::from_str(&raw_json) {
                Ok(v) => v,
                Err(e) => {
                    eprintln!("paish error: {e}");
                    return 1;
                }
            };
            let Some(obj) = val.as_object() else {
                eprintln!("paish error: JSON payload must be an object");
                return 1;
            };
            let code = encode_state(obj);
            if let Some(op) = out_path {
                let p = Path::new(&op);
                if let Some(parent) = p.parent()
                    && !parent.as_os_str().is_empty()
                {
                    let _ = fs::create_dir_all(parent);
                }
                if let Err(e) = fs::write(p, format!("{code}\n")) {
                    eprintln!("paish error: {e}");
                    return 1;
                }
            }
            println!("{code}");
            0
        }
        "decode" => {
            if args.len() < 2 {
                return 2;
            }
            match decode_code(&args[1]) {
                Ok(val) => {
                    println!("{}", serde_json::to_string(&val).unwrap());
                    0
                }
                Err(e) => {
                    eprintln!("paish error: {e}");
                    1
                }
            }
        }
        "decode-file" => {
            if args.len() < 2 {
                return 2;
            }
            let p = Path::new(&args[1]);
            if !p.is_file() {
                eprintln!("File not found: {}", p.display());
                return 2;
            }
            let content = match fs::read_to_string(p) {
                Ok(c) => c,
                Err(e) => {
                    eprintln!("paish error: {e}");
                    return 1;
                }
            };
            match decode_code(content.trim()) {
                Ok(val) => {
                    println!("{}", serde_json::to_string(&val).unwrap());
                    0
                }
                Err(e) => {
                    eprintln!("paish error: {e}");
                    1
                }
            }
        }
        _ => 2,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn paish_self_test() {
        self_test().unwrap();
    }
}
