use crate::fonts::{FontEngine, FontFamily, FontWeight};
use crate::icons::IconCache;
use crate::theme::Rgba;
use std::f32::consts::FRAC_PI_2;
use tiny_skia::{
    Color, FillRule, LineCap, Mask, Paint, Path, PathBuilder, Pixmap, Rect, Stroke, Transform,
};

#[derive(Debug, Clone, Copy, Default)]
pub struct FRect {
    pub x: f32,
    pub y: f32,
    pub w: f32,
    pub h: f32,
}

impl FRect {
    pub const fn new(x: f32, y: f32, w: f32, h: f32) -> Self {
        Self { x, y, w, h }
    }

    pub fn contains(&self, px: f32, py: f32) -> bool {
        px >= self.x && px <= self.x + self.w && py >= self.y && py <= self.y + self.h
    }
}

fn to_skia_color(c: Rgba) -> Color {
    Color::from_rgba8(c.r, c.g, c.b, c.a)
}

pub fn rounded_rect_path(r: FRect, radius: f32) -> Option<Path> {
    if r.w <= 0.0 || r.h <= 0.0 {
        return None;
    }
    let rad = radius.min(r.w * 0.5).min(r.h * 0.5).max(0.0);
    if rad <= 0.01 {
        let mut pb = PathBuilder::new();
        pb.push_rect(Rect::from_xywh(r.x, r.y, r.w, r.h)?);
        return pb.finish();
    }
    let x0 = r.x;
    let y0 = r.y;
    let x1 = r.x + r.w;
    let y1 = r.y + r.h;
    let k = rad * 0.552_284_8;

    let mut pb = PathBuilder::new();
    pb.move_to(x0 + rad, y0);
    pb.line_to(x1 - rad, y0);
    pb.cubic_to(x1 - rad + k, y0, x1, y0 + rad - k, x1, y0 + rad);
    pb.line_to(x1, y1 - rad);
    pb.cubic_to(x1, y1 - rad + k, x1 - rad + k, y1, x1 - rad, y1);
    pb.line_to(x0 + rad, y1);
    pb.cubic_to(x0 + rad - k, y1, x0, y1 - rad + k, x0, y1 - rad);
    pb.line_to(x0, y0 + rad);
    pb.cubic_to(x0, y0 + rad - k, x0 + rad - k, y0, x0 + rad, y0);
    pb.close();
    pb.finish()
}

type MaskKey = (i32, i32, i32, i32, i32, i32);

#[derive(Debug, Clone)]
pub enum DrawCmd {
    Clear(u8),
    SplashGlow {
        reveal: f32,
        time: f32,
        color: Rgba,
    },
    PushScissor(FRect),
    PopScissor,
    SdfRect {
        rect: FRect,
        radii: [f32; 4], // [tl, tr, br, bl]
        fill: Rgba,
        stroke_width: f32,
        stroke_color: Rgba,
    },
    Arc {
        cx: f32,
        cy: f32,
        radius: f32,
        progress: f32,
        width: f32,
        color: Rgba,
    },
    Icon {
        name: &'static str,
        x: f32,
        y: f32,
        size: f32,
        cache_px: u32,
        tint: Option<Rgba>,
        rot_deg: f32,
        opacity: f32,
    },
    Text {
        text: String,
        x: f32,
        y_top: f32,
        family: FontFamily,
        weight: FontWeight,
        logical_px: f32,
        color: Rgba,
    },
}

pub struct Canvas {
    pub pixmap: Pixmap,
    pub scale: f32,
    pub gpu_cmds: Option<Vec<DrawCmd>>,
    clip_rects: Vec<FRect>,
    mask_pool: Vec<Mask>,
    mask_keys: Vec<Option<MaskKey>>,
    mask_rects: Vec<FRect>,
    mask_depth: usize,
}

impl Canvas {
    pub fn new(phys_w: u32, phys_h: u32, scale: f32) -> Option<Self> {
        Some(Self {
            pixmap: Pixmap::new(phys_w.max(1), phys_h.max(1))?,
            scale: scale.max(0.5),
            gpu_cmds: None,
            clip_rects: Vec::with_capacity(8),
            mask_pool: Vec::with_capacity(3),
            mask_keys: Vec::with_capacity(3),
            mask_rects: Vec::with_capacity(3),
            mask_depth: 0,
        })
    }

    pub fn new_gpu(scale: f32) -> Option<Self> {
        Some(Self {
            pixmap: Pixmap::new(1, 1)?,
            scale: scale.max(0.5),
            gpu_cmds: Some(Vec::with_capacity(512)),
            clip_rects: Vec::with_capacity(8),
            mask_pool: Vec::new(),
            mask_keys: Vec::new(),
            mask_rects: Vec::with_capacity(3),
            mask_depth: 0,
        })
    }

    pub fn fill_background(&mut self, scrim_alpha: u8) {
        self.clip_rects.clear();
        self.mask_rects.clear();
        self.mask_depth = 0;
        if let Some(ref mut cmds) = self.gpu_cmds {
            cmds.clear();
            cmds.push(DrawCmd::Clear(scrim_alpha));
            return;
        }
        self.pixmap.fill(Color::from_rgba8(0, 0, 0, scrim_alpha));
    }

    fn current_clip_bounds(&self) -> (i32, i32, i32, i32) {
        let pw = self.pixmap.width() as i32;
        let ph = self.pixmap.height() as i32;
        let mut x0 = 0;
        let mut y0 = 0;
        let mut x1 = pw;
        let mut y1 = ph;
        for r in &self.clip_rects {
            x0 = x0.max((r.x * self.scale).floor() as i32);
            y0 = y0.max((r.y * self.scale).floor() as i32);
            x1 = x1.min(((r.x + r.w) * self.scale).ceil() as i32);
            y1 = y1.min(((r.y + r.h) * self.scale).ceil() as i32);
        }
        (x0, y0, x1, y1)
    }

    /// Zero-allocation rectangular clip (clips text & bounds without allocating a fullscreen Mask).
    pub fn push_clip(&mut self, rect: FRect, _radius: f32) {
        self.clip_rects.push(rect);
        if let Some(ref mut cmds) = self.gpu_cmds {
            cmds.push(DrawCmd::PushScissor(rect));
        }
    }

    pub fn pop_clip(&mut self) {
        self.clip_rects.pop();
        if let Some(ref mut cmds) = self.gpu_cmds {
            cmds.push(DrawCmd::PopScissor);
        }
    }

    /// Cached pooled Mask clip — ONLY used for scroll viewports.
    pub fn push_masked_clip(&mut self, rect: FRect, radius: f32) {
        self.clip_rects.push(rect);
        self.mask_rects.push(rect);
        if let Some(ref mut cmds) = self.gpu_cmds {
            cmds.push(DrawCmd::PushScissor(rect));
            return;
        }
        let idx = self.mask_depth;
        self.mask_depth += 1;

        let key: MaskKey = (
            (rect.x * 10.0).round() as i32,
            (rect.y * 10.0).round() as i32,
            (rect.w * 10.0).round() as i32,
            (rect.h * 10.0).round() as i32,
            (radius * 10.0).round() as i32,
            (self.scale * 100.0).round() as i32,
        );

        if self.mask_pool.len() <= idx {
            if let Some(m) = Mask::new(self.pixmap.width(), self.pixmap.height()) {
                self.mask_pool.push(m);
                self.mask_keys.push(None);
            } else {
                return;
            }
        }

        if self.mask_keys[idx] != Some(key) {
            let m = &mut self.mask_pool[idx];
            m.clear();
            if let Some(path) = rounded_rect_path(rect, radius) {
                m.fill_path(&path, FillRule::Winding, true, Transform::from_scale(self.scale, self.scale));
            }
            self.mask_keys[idx] = Some(key);
        }
    }

    pub fn pop_masked_clip(&mut self) {
        self.clip_rects.pop();
        self.mask_rects.pop();
        if let Some(ref mut cmds) = self.gpu_cmds {
            cmds.push(DrawCmd::PopScissor);
            return;
        }
        if self.mask_depth > 0 {
            self.mask_depth -= 1;
        }
    }

    /// Returns true if `r` is completely outside the active masked scroll viewport (safe to cull!).
    #[inline]
    fn is_culled_by_mask(&self, r: FRect) -> bool {
        if let Some(mrect) = self.mask_rects.last() {
            return r.x + r.w <= mrect.x
                || r.x >= mrect.x + mrect.w
                || r.y + r.h <= mrect.y
                || r.y >= mrect.y + mrect.h;
        }
        false
    }

    /// Returns `Some(mask_idx)` if `r` straddles the active mask boundary, or `None` if fully inside.
    #[inline]
    fn mask_for_idx(&self, r: FRect) -> Option<usize> {
        let idx = self.mask_depth.checked_sub(1)?;
        if let Some(mrect) = self.mask_rects.get(idx)
            && r.x >= mrect.x + 1.0
            && r.y >= mrect.y + 1.0
            && r.x + r.w <= mrect.x + mrect.w - 1.0
            && r.y + r.h <= mrect.y + mrect.h - 1.0
        {
            return None;
        }
        Some(idx)
    }

    pub fn fill_left_rounded_rect(&mut self, r: FRect, radius: f32, color: Rgba) {
        if color.a == 0 || r.w <= 0.0 || r.h <= 0.0 {
            return;
        }
        let rad = radius.min(r.w).min(r.h * 0.5).max(0.0);
        if let Some(ref mut cmds) = self.gpu_cmds {
            cmds.push(DrawCmd::SdfRect {
                rect: r,
                radii: [rad, 0.0, 0.0, rad],
                fill: color,
                stroke_width: 0.0,
                stroke_color: Rgba::new(0, 0, 0, 0),
            });
            return;
        }
        let x0 = r.x;
        let y0 = r.y;
        let x1 = r.x + r.w;
        let y1 = r.y + r.h;
        let k = rad * 0.552_284_8;
        let mut pb = PathBuilder::new();
        pb.move_to(x0 + rad, y0);
        pb.line_to(x1, y0);
        pb.line_to(x1, y1);
        pb.line_to(x0 + rad, y1);
        pb.cubic_to(x0 + rad - k, y1, x0, y1 - rad + k, x0, y1 - rad);
        pb.line_to(x0, y0 + rad);
        pb.cubic_to(x0, y0 + rad - k, x0 + rad - k, y0, x0 + rad, y0);
        pb.close();
        if let Some(path) = pb.finish() {
            let mut paint = Paint::default();
            paint.set_color(to_skia_color(color));
            paint.anti_alias = true;
            let tf = Transform::from_scale(self.scale, self.scale);
            self.pixmap.fill_path(&path, &paint, FillRule::Winding, tf, None);
        }
    }

    pub fn fill_rect(&mut self, rect: FRect, color: Rgba) {
        if color.a == 0 || rect.w <= 0.0 || rect.h <= 0.0 || self.is_culled_by_mask(rect) {
            return;
        }
        if let Some(ref mut cmds) = self.gpu_cmds {
            cmds.push(DrawCmd::SdfRect {
                rect,
                radii: [0.0; 4],
                fill: color,
                stroke_width: 0.0,
                stroke_color: Rgba::new(0, 0, 0, 0),
            });
            return;
        }
        if let Some(r) = Rect::from_xywh(rect.x, rect.y, rect.w, rect.h) {
            let mut paint = Paint::default();
            paint.set_color(to_skia_color(color));
            paint.anti_alias = true;
            let tf = Transform::from_scale(self.scale, self.scale);
            let mask = self.mask_for_idx(rect).and_then(|i| self.mask_pool.get(i));
            self.pixmap.fill_rect(r, &paint, tf, mask);
        }
    }

    pub fn fill_rounded_rect(&mut self, rect: FRect, radius: f32, color: Rgba) {
        if color.a == 0 || self.is_culled_by_mask(rect) {
            return;
        }
        if let Some(ref mut cmds) = self.gpu_cmds {
            let rad = radius.min(rect.w * 0.5).min(rect.h * 0.5).max(0.0);
            cmds.push(DrawCmd::SdfRect {
                rect,
                radii: [rad; 4],
                fill: color,
                stroke_width: 0.0,
                stroke_color: Rgba::new(0, 0, 0, 0),
            });
            return;
        }
        if let Some(path) = rounded_rect_path(rect, radius) {
            let mut paint = Paint::default();
            paint.set_color(to_skia_color(color));
            paint.anti_alias = true;
            let tf = Transform::from_scale(self.scale, self.scale);
            let mask = self.mask_for_idx(rect).and_then(|i| self.mask_pool.get(i));
            self.pixmap.fill_path(&path, &paint, FillRule::Winding, tf, mask);
        }
    }

    pub fn stroke_rounded_rect(&mut self, rect: FRect, radius: f32, width: f32, color: Rgba) {
        if color.a == 0 || width <= 0.0 || self.is_culled_by_mask(rect) {
            return;
        }
        if let Some(ref mut cmds) = self.gpu_cmds {
            let rad = radius.min(rect.w * 0.5).min(rect.h * 0.5).max(0.0);
            cmds.push(DrawCmd::SdfRect {
                rect,
                radii: [rad; 4],
                fill: Rgba::new(0, 0, 0, 0),
                stroke_width: width,
                stroke_color: color,
            });
            return;
        }
        let inset = width * 0.5;
        let inner = FRect::new(
            rect.x + inset,
            rect.y + inset,
            (rect.w - width).max(0.0),
            (rect.h - width).max(0.0),
        );
        if let Some(path) = rounded_rect_path(inner, (radius - inset).max(0.0)) {
            let mut paint = Paint::default();
            paint.set_color(to_skia_color(color));
            paint.anti_alias = true;
            let stroke = Stroke {
                width,
                ..Default::default()
            };
            let tf = Transform::from_scale(self.scale, self.scale);
            let mask = self.mask_for_idx(rect).and_then(|i| self.mask_pool.get(i));
            self.pixmap.stroke_path(&path, &paint, &stroke, tf, mask);
        }
    }

    pub fn fill_circle(&mut self, cx: f32, cy: f32, radius: f32, color: Rgba) {
        let bb = FRect::new(cx - radius, cy - radius, radius * 2.0, radius * 2.0);
        if color.a == 0 || radius <= 0.0 || self.is_culled_by_mask(bb) {
            return;
        }
        if let Some(ref mut cmds) = self.gpu_cmds {
            cmds.push(DrawCmd::SdfRect {
                rect: bb,
                radii: [radius; 4],
                fill: color,
                stroke_width: 0.0,
                stroke_color: Rgba::new(0, 0, 0, 0),
            });
            return;
        }
        if let Some(path) = PathBuilder::from_circle(cx, cy, radius) {
            let mut paint = Paint::default();
            paint.set_color(to_skia_color(color));
            paint.anti_alias = true;
            let tf = Transform::from_scale(self.scale, self.scale);
            let mask = self.mask_for_idx(bb).and_then(|i| self.mask_pool.get(i));
            self.pixmap.fill_path(&path, &paint, FillRule::Winding, tf, mask);
        }
    }

    pub fn stroke_arc(
        &mut self,
        cx: f32,
        cy: f32,
        radius: f32,
        progress: f32,
        width: f32,
        color: Rgba,
    ) {
        let p = progress.clamp(0.0, 1.0);
        if color.a == 0 || p <= 0.001 || radius <= 0.0 {
            return;
        }
        if let Some(ref mut cmds) = self.gpu_cmds {
            cmds.push(DrawCmd::Arc {
                cx,
                cy,
                radius,
                progress: p,
                width,
                color,
            });
            return;
        }
        let steps = ((p * 64.0).ceil() as usize).max(6);
        let start = -FRAC_PI_2;
        let sweep = std::f32::consts::TAU * p;
        let mut pb = PathBuilder::new();
        for i in 0..=steps {
            let ang = start + sweep * (i as f32 / steps as f32);
            let x = cx + radius * ang.cos();
            let y = cy + radius * ang.sin();
            if i == 0 {
                pb.move_to(x, y);
            } else {
                pb.line_to(x, y);
            }
        }
        if let Some(path) = pb.finish() {
            let mut paint = Paint::default();
            paint.set_color(to_skia_color(color));
            paint.anti_alias = true;
            let stroke = Stroke {
                width,
                line_cap: LineCap::Round,
                ..Default::default()
            };
            let tf = Transform::from_scale(self.scale, self.scale);
            let mask = self.mask_depth.checked_sub(1).and_then(|i| self.mask_pool.get(i));
            self.pixmap.stroke_path(&path, &paint, &stroke, tf, mask);
        }
    }

    #[allow(clippy::too_many_arguments)]
    pub fn draw_icon(
        &mut self,
        icons: &mut IconCache,
        name: &'static str,
        x: f32,
        y: f32,
        logical_size: f32,
        tint: Option<Rgba>,
        rot_deg: f32,
    ) {
        let bb = FRect::new(x, y, logical_size, logical_size);
        if self.is_culled_by_mask(bb) {
            return;
        }
        let phys_sz = (logical_size * self.scale).round().max(1.0) as u32;
        if let Some(ref mut cmds) = self.gpu_cmds {
            cmds.push(DrawCmd::Icon {
                name,
                x,
                y,
                size: logical_size,
                cache_px: phys_sz,
                tint,
                rot_deg,
                opacity: 1.0,
            });
            return;
        }
        if let Some(pm) = icons.get(name, phys_sz, tint, rot_deg) {
            let paint = tiny_skia::PixmapPaint::default();
            let tf = Transform::from_translate((x * self.scale).round(), (y * self.scale).round());
            let mask = self.mask_for_idx(bb).and_then(|i| self.mask_pool.get(i));
            self.pixmap.draw_pixmap(0, 0, pm.as_ref(), &paint, tf, mask);
        }
    }

    #[allow(clippy::too_many_arguments)]
    pub fn draw_icon_scaled(
        &mut self,
        icons: &mut IconCache,
        name: &'static str,
        x: f32,
        y: f32,
        logical_size: f32,
        cache_px: u32,
        opacity: f32,
    ) {
        if opacity <= 0.01 || logical_size <= 0.5 {
            return;
        }
        if let Some(ref mut cmds) = self.gpu_cmds {
            cmds.push(DrawCmd::Icon {
                name,
                x,
                y,
                size: logical_size,
                cache_px,
                tint: None,
                rot_deg: 0.0,
                opacity: opacity.clamp(0.0, 1.0),
            });
            return;
        }
        if let Some(pm) = icons.get(name, cache_px, None, 0.0) {
            let paint = tiny_skia::PixmapPaint {
                opacity: opacity.clamp(0.0, 1.0),
                quality: tiny_skia::FilterQuality::Bilinear,
                ..Default::default()
            };
            let s = (logical_size * self.scale) / (cache_px as f32);
            let tf = Transform::from_scale(s, s)
                .post_translate(x * self.scale, y * self.scale);
            self.pixmap.draw_pixmap(0, 0, pm.as_ref(), &paint, tf, None);
        }
    }

    #[allow(clippy::too_many_arguments)]
    pub fn draw_text(
        &mut self,
        fonts: &mut FontEngine,
        text: &str,
        x: f32,
        y_top: f32,
        family: FontFamily,
        weight: FontWeight,
        logical_px: f32,
        color: Rgba,
    ) {
        if color.a == 0 || text.is_empty() {
            return;
        }
        if let Some(ref mut cmds) = self.gpu_cmds {
            cmds.push(DrawCmd::Text {
                text: text.to_string(),
                x,
                y_top,
                family,
                weight,
                logical_px,
                color,
            });
            return;
        }
        let clip = self.current_clip_bounds();
        fonts.draw_text(
            &mut self.pixmap,
            clip,
            text,
            x * self.scale,
            y_top * self.scale,
            family,
            weight,
            logical_px * self.scale,
            color,
        );
    }

    /// Ports shell/assets/shaders/splash_glow.frag using a zero-sqrt d^2 LUT in 2x2 blocks (<1.5ms at 1080p).
    pub fn draw_splash_glow(&mut self, reveal: f32, time: f32, glow_color: Rgba) {
        if reveal <= 0.002 {
            return;
        }
        if let Some(ref mut cmds) = self.gpu_cmds {
            cmds.push(DrawCmd::SplashGlow {
                reveal,
                time,
                color: glow_color,
            });
            return;
        }
        let pw = self.pixmap.width() as usize;
        let ph = self.pixmap.height() as usize;
        let rev = reveal.clamp(0.0, 1.0);
        let ease_rev = 1.0 - (1.0 - rev).powf(2.6);
        let spread = 0.42 + (1.0 - 0.42) * ease_rev;

        // Precompute 256-entry d^2 -> premultiplied alpha LUT (0..255) once per frame (256 iterations!)
        let mut lut = [0u16; 256];
        for (i, slot) in lut.iter_mut().enumerate() {
            let d2 = (i as f32) / 255.0; // normalized r^2 in [0, 1]
            let outer = (-d2 * 3.4).exp() * 0.095;
            let inner = (-d2 * 15.0).exp() * 0.075;
            let a = ((outer + inner) * ease_rev).clamp(0.0, 0.65);
            *slot = (a * 255.0 + 0.5) as u16;
        }

        let tr = ((0.84 + (glow_color.r as f32 / 255.0 - 0.84) * 0.55) * 255.0) as u32;
        let tg = ((0.87 + (glow_color.g as f32 / 255.0 - 0.87) * 0.55) * 255.0) as u32;
        let tb = ((0.92 + (glow_color.b as f32 / 255.0 - 0.92) * 0.55) * 255.0) as u32;

        let drift_x = ((time * 0.85).cos() * 0.014 + 0.010) * ph as f32;
        let drift_y = ((time * 0.7).sin() * 0.010 - 0.015) * ph as f32;
        let cx = pw as f32 * 0.5 + drift_x;
        let cy = ph as f32 * 0.5 + drift_y;
        let rx = (ph as f32 * 0.56 * spread).max(1.0);
        let ry = (ph as f32 * 0.46 * spread).max(1.0);
        let inv_rx2 = 255.0 / (rx * rx);
        let inv_ry2 = 255.0 / (ry * ry);

        let x0 = ((cx - rx).floor().max(0.0) as usize) & !1;
        let x1 = ((cx + rx).ceil().min(pw as f32) as usize) & !1;
        let y0 = ((cy - ry).floor().max(0.0) as usize) & !1;
        let y1 = ((cy + ry).ceil().min(ph as f32) as usize) & !1;
        if x0 >= x1 || y0 >= y1 {
            return;
        }

        let data = self.pixmap.data_mut();
        let mut y = y0;
        while y + 1 < y1 {
            let dy = (y as f32 + 0.5) - cy;
            let dy2 = dy * dy * inv_ry2;
            if dy2 < 255.0 {
                let row0 = y * pw;
                let row1 = (y + 1) * pw;
                let mut x = x0;
                while x + 1 < x1 {
                    let dx = (x as f32 + 0.5) - cx;
                    let idx_f = dx * dx * inv_rx2 + dy2;
                    if idx_f < 255.0 {
                        let a = lut[idx_f as usize] as u32;
                        if a > 0 {
                            let inv = 255 - a;
                            let add_r = (tr * a) >> 8;
                            let add_g = (tg * a) >> 8;
                            let add_b = (tb * a) >> 8;
                            for p in [row0 + x, row0 + x + 1, row1 + x, row1 + x + 1] {
                                let o = p * 4;
                                data[o] = (add_r + ((data[o] as u32 * inv) >> 8)).min(255) as u8;
                                data[o + 1] = (add_g + ((data[o + 1] as u32 * inv) >> 8)).min(255) as u8;
                                data[o + 2] = (add_b + ((data[o + 2] as u32 * inv) >> 8)).min(255) as u8;
                                data[o + 3] = (a + ((data[o + 3] as u32 * inv) >> 8)).min(255) as u8;
                            }
                        }
                    }
                    x += 2;
                }
            }
            y += 2;
        }
    }
}

/// Fast SIMD-friendly premultiplied RGBA8888 -> BGRA8888 swizzle.
pub fn rgba_to_bgra_into(src: &[u8], dst: &mut [u8]) {
    let len = src.len().min(dst.len()) & !3;
    let src = &src[..len];
    let dst = &mut dst[..len];

    let chunks_s = src.chunks_exact(16);
    let chunks_d = dst.chunks_exact_mut(16);
    let rem_s = chunks_s.remainder();
    let mut chunks_d_iter = chunks_d;
    for (s, d) in chunks_s.zip(&mut chunks_d_iter) {
        d[0] = s[2]; d[1] = s[1]; d[2] = s[0]; d[3] = s[3];
        d[4] = s[6]; d[5] = s[5]; d[6] = s[4]; d[7] = s[7];
        d[8] = s[10]; d[9] = s[9]; d[10] = s[8]; d[11] = s[11];
        d[12] = s[14]; d[13] = s[13]; d[14] = s[12]; d[15] = s[15];
    }
    let rem_d = chunks_d_iter.into_remainder();
    for (s, d) in rem_s.chunks_exact(4).zip(rem_d.chunks_exact_mut(4)) {
        d[0] = s[2];
        d[1] = s[1];
        d[2] = s[0];
        d[3] = s[3];
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rgba_to_bgra_swizzles_correctly() {
        let src = [10u8, 20, 30, 200, 255, 0, 128, 255];
        let mut dst = [0u8; 8];
        rgba_to_bgra_into(&src, &mut dst);
        assert_eq!(dst, [30, 20, 10, 200, 128, 0, 255, 255]);
    }
}
