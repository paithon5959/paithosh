use crate::anim::out_cubic;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Rgba {
    pub r: u8,
    pub g: u8,
    pub b: u8,
    pub a: u8,
}

impl Rgba {
    pub const fn new(r: u8, g: u8, b: u8, a: u8) -> Self {
        Self { r, g, b, a }
    }

    pub const fn rgb(r: u8, g: u8, b: u8) -> Self {
        Self { r, g, b, a: 255 }
    }

    pub fn with_alpha_f(self, alpha: f32) -> Self {
        let a = (alpha.clamp(0.0, 1.0) * 255.0).round() as u8;
        Self { a, ..self }
    }

    pub fn to_hex(self) -> String {
        format!("#{:02x}{:02x}{:02x}", self.r, self.g, self.b)
    }
}

pub const OK: Rgba = Rgba::rgb(0x30, 0xd1, 0x58);
pub const INFO: Rgba = Rgba::rgb(0x0a, 0x84, 0xff);
pub const DANGER: Rgba = Rgba::rgb(0xff, 0x45, 0x3a);
pub const DANGER_TEXT: Rgba = Rgba::rgb(0xff, 0x69, 0x61);
pub const WARN: Rgba = Rgba::rgb(0xff, 0x9f, 0x0a);

#[derive(Debug, Clone, Copy)]
pub struct ThemePreset {
    pub name: &'static str,
    pub subtitle: &'static str,
    pub short_desc: &'static str,
    pub surface_theme: &'static str,
    pub preview_bg: Rgba,
    pub preview_accent: Rgba,
    pub pill_bg: Rgba,
    pub surface_bg: Rgba,
    pub surface_raised: Rgba,
    pub text: Rgba,
    pub accent: Rgba,
    pub accent_fg: Rgba,
    pub card_alpha: f32,
    pub hover_alpha: f32,
    pub border_alpha: f32,
}

pub const PRESET_CATALOG: &[ThemePreset] = &[
    ThemePreset {
        name: "OLED Pure",
        subtitle: "Pure black \u{2022} 18px \u{2022} Blur 6px",
        short_desc: "High Contrast \u{2022} Default",
        surface_theme: "OLED Pure",
        preview_bg: Rgba::rgb(0x05, 0x05, 0x05),
        preview_accent: Rgba::rgb(0xff, 0xff, 0xff),
        pill_bg: Rgba::rgb(0x00, 0x00, 0x00),
        surface_bg: Rgba::rgb(0x0b, 0x0b, 0x0c),
        surface_raised: Rgba::rgb(0x10, 0x10, 0x12),
        text: Rgba::rgb(0xff, 0xff, 0xff),
        accent: Rgba::rgb(0xff, 0xff, 0xff),
        accent_fg: Rgba::rgb(0x00, 0x00, 0x00),
        card_alpha: 0.08,
        hover_alpha: 0.14,
        border_alpha: 0.14,
    },
    ThemePreset {
        name: "Nord Frost",
        subtitle: "Frost gradient \u{2022} 16px \u{2022} Blur 9px",
        short_desc: "Cool Slate \u{2022} Frost Gradient",
        surface_theme: "Adaptive",
        preview_bg: Rgba::rgb(0x1a, 0x1f, 0x29),
        preview_accent: Rgba::rgb(0x88, 0xc0, 0xd0),
        pill_bg: Rgba::rgb(0x1a, 0x1f, 0x29),
        surface_bg: Rgba::rgb(0x21, 0x27, 0x34),
        surface_raised: Rgba::rgb(0x29, 0x30, 0x40),
        text: Rgba::rgb(0xec, 0xef, 0xf4),
        accent: Rgba::rgb(0x88, 0xc0, 0xd0),
        accent_fg: Rgba::rgb(0x14, 0x1a, 0x24),
        card_alpha: 0.09,
        hover_alpha: 0.15,
        border_alpha: 0.18,
    },
    ThemePreset {
        name: "Mica Monochrome",
        subtitle: "Frosted slate \u{2022} 14px \u{2022} Blur 12px",
        short_desc: "Frosted Blur \u{2022} Glass",
        surface_theme: "Mica Dark",
        preview_bg: Rgba::rgb(0x14, 0x14, 0x16),
        preview_accent: Rgba::rgb(0xd4, 0xd4, 0xd8),
        pill_bg: Rgba::rgb(0x14, 0x14, 0x16),
        surface_bg: Rgba::rgb(0x1b, 0x1b, 0x1e),
        surface_raised: Rgba::rgb(0x23, 0x23, 0x27),
        text: Rgba::rgb(0xf2, 0xf2, 0xf4),
        accent: Rgba::rgb(0xd4, 0xd4, 0xd8),
        accent_fg: Rgba::rgb(0x11, 0x11, 0x13),
        card_alpha: 0.09,
        hover_alpha: 0.15,
        border_alpha: 0.16,
    },
    ThemePreset {
        name: "Catppuccin Mocha",
        subtitle: "Mauve gradient \u{2022} 16px \u{2022} Blur 10px",
        short_desc: "Pastel Mauve \u{2022} Dusk Gradient",
        surface_theme: "Adaptive",
        preview_bg: Rgba::rgb(0x1e, 0x1e, 0x2e),
        preview_accent: Rgba::rgb(0xcb, 0xa6, 0xf7),
        pill_bg: Rgba::rgb(0x1e, 0x1e, 0x2e),
        surface_bg: Rgba::rgb(0x18, 0x18, 0x25),
        surface_raised: Rgba::rgb(0x31, 0x32, 0x44),
        text: Rgba::rgb(0xcd, 0xd6, 0xf4),
        accent: Rgba::rgb(0xcb, 0xa6, 0xf7),
        accent_fg: Rgba::rgb(0x11, 0x11, 0x1b),
        card_alpha: 0.09,
        hover_alpha: 0.15,
        border_alpha: 0.18,
    },
    ThemePreset {
        name: "Mica Dark",
        subtitle: "Soft blue \u{2022} 6px \u{2022} Crisp",
        short_desc: "Soft Blue \u{2022} Minimal",
        surface_theme: "Mica Dark",
        preview_bg: Rgba::rgb(0x14, 0x16, 0x1a),
        preview_accent: Rgba::rgb(0xa8, 0xc7, 0xfa),
        pill_bg: Rgba::rgb(0x12, 0x14, 0x18),
        surface_bg: Rgba::rgb(0x16, 0x19, 0x20),
        surface_raised: Rgba::rgb(0x1d, 0x21, 0x2a),
        text: Rgba::rgb(0xee, 0xf2, 0xf9),
        accent: Rgba::rgb(0xa8, 0xc7, 0xfa),
        accent_fg: Rgba::rgb(0x0b, 0x12, 0x20),
        card_alpha: 0.09,
        hover_alpha: 0.15,
        border_alpha: 0.16,
    },
    ThemePreset {
        name: "Adaptive",
        subtitle: "Teal gradient \u{2022} 16px \u{2022} Blur 8px",
        short_desc: "Deep Teal \u{2022} Ocean Gradient",
        surface_theme: "Adaptive",
        preview_bg: Rgba::rgb(0x0d, 0x12, 0x16),
        preview_accent: Rgba::rgb(0x80, 0xcb, 0xc4),
        pill_bg: Rgba::rgb(0x0d, 0x12, 0x16),
        surface_bg: Rgba::rgb(0x10, 0x16, 0x1c),
        surface_raised: Rgba::rgb(0x16, 0x1e, 0x26),
        text: Rgba::rgb(0xed, 0xf6, 0xf5),
        accent: Rgba::rgb(0x80, 0xcb, 0xc4),
        accent_fg: Rgba::rgb(0x07, 0x1a, 0x18),
        card_alpha: 0.09,
        hover_alpha: 0.15,
        border_alpha: 0.16,
    },
];

pub fn find_preset(name: &str) -> &'static ThemePreset {
    PRESET_CATALOG
        .iter()
        .find(|p| p.name.eq_ignore_ascii_case(name))
        .unwrap_or(&PRESET_CATALOG[0])
}

#[derive(Debug, Clone, Copy)]
pub struct LiveTheme {
    pub pill_bg: Rgba,
    pub surface_bg: Rgba,
    pub surface_raised: Rgba,
    pub text: Rgba,
    pub text_sub: Rgba,
    pub text_muted: Rgba,
    pub accent: Rgba,
    pub accent_fg: Rgba,
    pub card_bg: Rgba,
    pub card_hover: Rgba,
    pub border_subtle: Rgba,
    pub card_alpha: f32,
    pub hover_alpha: f32,
    pub border_alpha: f32,
}

impl LiveTheme {
    pub fn from_preset(p: &ThemePreset) -> Self {
        Self {
            pill_bg: p.pill_bg,
            surface_bg: p.surface_bg,
            surface_raised: p.surface_raised,
            text: p.text,
            text_sub: p.text.with_alpha_f(0.62),
            text_muted: p.text.with_alpha_f(0.45),
            accent: p.accent,
            accent_fg: p.accent_fg,
            card_bg: p.text.with_alpha_f(p.card_alpha),
            card_hover: p.text.with_alpha_f(p.hover_alpha),
            border_subtle: p.text.with_alpha_f(p.border_alpha),
            card_alpha: p.card_alpha,
            hover_alpha: p.hover_alpha,
            border_alpha: p.border_alpha,
        }
    }
}

fn srgb_to_linear(u: f32) -> f32 {
    if u <= 0.04045 {
        u / 12.92
    } else {
        ((u + 0.055) / 1.055).powf(2.4)
    }
}

fn linear_to_srgb(u: f32) -> f32 {
    let u = u.clamp(0.0, 1.0);
    if u <= 0.0031308 {
        12.92 * u
    } else {
        1.055 * u.powf(1.0 / 2.4) - 0.055
    }
}

pub fn rgb_to_oklab(c: Rgba) -> [f32; 3] {
    let r = srgb_to_linear(c.r as f32 / 255.0);
    let g = srgb_to_linear(c.g as f32 / 255.0);
    let b = srgb_to_linear(c.b as f32 / 255.0);

    let l = (0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b).cbrt();
    let m = (0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b).cbrt();
    let s = (0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b).cbrt();

    [
        0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
        1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
        0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s,
    ]
}

pub fn oklab_to_rgb(lab: [f32; 3], a: u8) -> Rgba {
    let l_ = lab[0] + 0.3963377774 * lab[1] + 0.2158037573 * lab[2];
    let m_ = lab[0] - 0.1055613458 * lab[1] - 0.0638541728 * lab[2];
    let s_ = lab[0] - 0.0894841775 * lab[1] - 1.2914855480 * lab[2];

    let l = l_ * l_ * l_;
    let m = m_ * m_ * m_;
    let s = s_ * s_ * s_;

    let r = 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s;
    let g = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s;
    let b = -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s;

    Rgba::new(
        (linear_to_srgb(r) * 255.0).round().clamp(0.0, 255.0) as u8,
        (linear_to_srgb(g) * 255.0).round().clamp(0.0, 255.0) as u8,
        (linear_to_srgb(b) * 255.0).round().clamp(0.0, 255.0) as u8,
        a,
    )
}

fn lerp_lab(a: [f32; 3], b: [f32; 3], t: f32) -> Rgba {
    oklab_to_rgb(
        [
            a[0] + (b[0] - a[0]) * t,
            a[1] + (b[1] - a[1]) * t,
            a[2] + (b[2] - a[2]) * t,
        ],
        255,
    )
}

#[derive(Debug, Clone)]
pub struct ThemeBlender {
    pub live: LiveTheme,
    from: LiveTheme,
    to: LiveTheme,
    elapsed_ms: f32,
    duration_ms: f32,
    active: bool,
}

impl ThemeBlender {
    pub fn new(preset_name: &str) -> Self {
        let initial = LiveTheme::from_preset(find_preset(preset_name));
        Self {
            live: initial,
            from: initial,
            to: initial,
            elapsed_ms: 0.0,
            duration_ms: 280.0,
            active: false,
        }
    }

    pub fn set_preset(&mut self, preset_name: &str, instant: bool) {
        let target = LiveTheme::from_preset(find_preset(preset_name));
        if instant {
            self.live = target;
            self.from = target;
            self.to = target;
            self.active = false;
            self.elapsed_ms = 0.0;
            return;
        }
        self.from = self.live;
        self.to = target;
        self.elapsed_ms = 0.0;
        self.active = true;
    }

    pub fn is_animating(&self) -> bool {
        self.active
    }

    pub fn tick(&mut self, dt_ms: f32) -> bool {
        if !self.active {
            return false;
        }
        self.elapsed_ms += dt_ms;
        let raw_t = (self.elapsed_ms / self.duration_ms).clamp(0.0, 1.0);
        if raw_t >= 1.0 {
            self.live = self.to;
            self.active = false;
            return true;
        }
        let t = out_cubic(raw_t);
        self.live.pill_bg = lerp_lab(rgb_to_oklab(self.from.pill_bg), rgb_to_oklab(self.to.pill_bg), t);
        self.live.surface_bg = lerp_lab(rgb_to_oklab(self.from.surface_bg), rgb_to_oklab(self.to.surface_bg), t);
        self.live.surface_raised = lerp_lab(rgb_to_oklab(self.from.surface_raised), rgb_to_oklab(self.to.surface_raised), t);
        self.live.text = lerp_lab(rgb_to_oklab(self.from.text), rgb_to_oklab(self.to.text), t);
        self.live.accent = lerp_lab(rgb_to_oklab(self.from.accent), rgb_to_oklab(self.to.accent), t);
        self.live.accent_fg = lerp_lab(rgb_to_oklab(self.from.accent_fg), rgb_to_oklab(self.to.accent_fg), t);

        self.live.card_alpha = self.from.card_alpha + (self.to.card_alpha - self.from.card_alpha) * t;
        self.live.hover_alpha = self.from.hover_alpha + (self.to.hover_alpha - self.from.hover_alpha) * t;
        self.live.border_alpha = self.from.border_alpha + (self.to.border_alpha - self.from.border_alpha) * t;

        self.live.text_sub = self.live.text.with_alpha_f(0.62);
        self.live.text_muted = self.live.text.with_alpha_f(0.45);
        self.live.card_bg = self.live.text.with_alpha_f(self.live.card_alpha);
        self.live.card_hover = self.live.text.with_alpha_f(self.live.hover_alpha);
        self.live.border_subtle = self.live.text.with_alpha_f(self.live.border_alpha);
        true
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn oklab_roundtrip_and_blend() {
        for preset in PRESET_CATALOG {
            let lab = rgb_to_oklab(preset.accent);
            let back = oklab_to_rgb(lab, 255);
            assert!((back.r as i16 - preset.accent.r as i16).abs() <= 2);
            assert!((back.g as i16 - preset.accent.g as i16).abs() <= 2);
            assert!((back.b as i16 - preset.accent.b as i16).abs() <= 2);
        }

        let mut blender = ThemeBlender::new("OLED Pure");
        blender.set_preset("Nord Frost", false);
        assert!(blender.is_animating());
        blender.tick(140.0);
        assert!(blender.is_animating());
        blender.tick(200.0);
        assert!(!blender.is_animating());
        assert_eq!(blender.live.accent, find_preset("Nord Frost").accent);
    }
}
