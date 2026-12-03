use crate::theme::Rgba;
use ab_glyph::{point, Font, FontArc, PxScale, ScaleFont};
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::process::Command;
use tiny_skia::Pixmap;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum FontFamily {
    Sans,
    Mono,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum FontWeight {
    Regular,
    Medium,
    DemiBold,
    Bold,
}

pub type GlyphKey = (u8, u16, u32, u8);

pub struct FontEngine {
    sans_reg: FontArc,
    sans_semi: FontArc,
    sans_bold: FontArc,
    mono_reg: FontArc,
    mono_bold: FontArc,
    gamma_lut: [f32; 256],
    // Key: (font_id, px_size_x10, glyph_id, subpixel_phase_0_3)
    glyph_cache: HashMap<GlyphKey, (i32, i32, u32, u32, Vec<u8>)>,
}

/// Converts CSS/Qt `font.pixelSize` (EM-square pixels) into ab_glyph `PxScale` (full ascent-descent height).
#[inline]
fn em_to_px_scale(font: &FontArc, em_px: f32) -> PxScale {
    let h = font.height_unscaled();
    let upem = font.units_per_em().unwrap_or(h).max(1.0);
    PxScale::from(em_px * (h / upem))
}

fn fc_match(pattern: &str) -> Option<PathBuf> {
    let out = Command::new("fc-match")
        .args(["-f", "%{file}", pattern])
        .output()
        .ok()?;
    if !out.status.success() {
        return None;
    }
    let s = String::from_utf8_lossy(&out.stdout).trim().to_string();
    if s.is_empty() {
        return None;
    }
    let p = PathBuf::from(s);
    p.is_file().then_some(p)
}

fn find_font_in_dirs(candidates: &[&str]) -> Option<PathBuf> {
    fn walk(dir: &Path, candidates: &[&str], depth: usize) -> Option<PathBuf> {
        if depth > 4 {
            return None;
        }
        let entries = std::fs::read_dir(dir).ok()?;
        for ent in entries.flatten() {
            let p = ent.path();
            if p.is_dir() {
                if let Some(found) = walk(&p, candidates, depth + 1) {
                    return Some(found);
                }
            } else if let Some(name) = p.file_name().and_then(|n| n.to_str()) {
                let low = name.to_ascii_lowercase();
                if (low.ends_with(".ttf") || low.ends_with(".otf"))
                    && candidates.iter().any(|c| low.contains(c))
                {
                    return Some(p);
                }
            }
        }
        None
    }

    for root in ["/usr/share/fonts", "/usr/local/share/fonts"] {
        let p = Path::new(root);
        if p.is_dir()
            && let Some(found) = walk(p, candidates, 0)
        {
            return Some(found);
        }
    }
    None
}

fn load_font_chain(fc_patterns: &[&str], file_hints: &[&str]) -> Option<FontArc> {
    for pat in fc_patterns {
        if let Some(p) = fc_match(pat)
            && let Ok(bytes) = std::fs::read(&p)
            && let Ok(font) = FontArc::try_from_vec(bytes)
        {
            return Some(font);
        }
    }
    if let Some(p) = find_font_in_dirs(file_hints)
        && let Ok(bytes) = std::fs::read(&p)
        && let Ok(font) = FontArc::try_from_vec(bytes)
    {
        return Some(font);
    }
    None
}

impl FontEngine {
    pub fn load_system() -> Result<Self, String> {
        let sans_reg = load_font_chain(
            &["Open Sans:style=Regular", "Open Sans", "sans-serif"],
            &["opensans-regular", "dejavusans.ttf", "liberationsans-regular", "adwaitasans", "notosans-regular"],
        )
        .ok_or_else(|| "No usable sans-serif system font found".to_string())?;

        let sans_semi = load_font_chain(
            &["Open Sans:style=SemiBold", "Open Sans:weight=demibold", "sans-serif:bold"],
            &["opensans-semibold", "opensans-bold", "dejavusans-bold"],
        )
        .unwrap_or_else(|| sans_reg.clone());

        let sans_bold = load_font_chain(
            &["Open Sans:style=Bold", "sans-serif:bold"],
            &["opensans-bold", "dejavusans-bold", "liberationsans-bold"],
        )
        .unwrap_or_else(|| sans_semi.clone());

        let mono_reg = load_font_chain(
            &["JetBrains Mono:style=Regular", "JetBrains Mono", "monospace"],
            &["jetbrainsmono-regular", "dejavusansmono.ttf", "liberationmono-regular", "adwaitamono"],
        )
        .unwrap_or_else(|| sans_reg.clone());

        let mono_bold = load_font_chain(
            &["JetBrains Mono:style=Bold", "monospace:bold"],
            &["jetbrainsmono-bold", "dejavusansmono-bold"],
        )
        .unwrap_or_else(|| mono_reg.clone());

        let mut gamma_lut = [0.0f32; 256];
        for (i, slot) in gamma_lut.iter_mut().enumerate() {
            // Gamma-boosted coverage so light text on dark OLED surfaces matches FreeType/Qt stem weight
            *slot = (i as f32 / 255.0).powf(0.76);
        }

        Ok(Self {
            sans_reg,
            sans_semi,
            sans_bold,
            mono_reg,
            mono_bold,
            gamma_lut,
            glyph_cache: HashMap::new(),
        })
    }

    fn pick(&self, family: FontFamily, weight: FontWeight) -> (&FontArc, u8) {
        match (family, weight) {
            (FontFamily::Sans, FontWeight::Regular | FontWeight::Medium) => (&self.sans_reg, 0),
            (FontFamily::Sans, FontWeight::DemiBold) => (&self.sans_semi, 1),
            (FontFamily::Sans, FontWeight::Bold) => (&self.sans_bold, 2),
            (FontFamily::Mono, FontWeight::Regular | FontWeight::Medium) => (&self.mono_reg, 3),
            (FontFamily::Mono, FontWeight::DemiBold | FontWeight::Bold) => (&self.mono_bold, 4),
        }
    }

    pub fn measure_width(&self, text: &str, family: FontFamily, weight: FontWeight, px_size: f32) -> f32 {
        let (font, _) = self.pick(family, weight);
        let scaled = font.as_scaled(em_to_px_scale(font, px_size));
        let mut w = 0.0f32;
        let mut prev = None;
        for ch in text.chars() {
            let gid = font.glyph_id(ch);
            if let Some(p) = prev {
                w += scaled.kern(p, gid);
            }
            w += scaled.h_advance(gid);
            prev = Some(gid);
        }
        w
    }

    pub fn line_height(&self, family: FontFamily, weight: FontWeight, px_size: f32) -> f32 {
        let (font, _) = self.pick(family, weight);
        let scaled = font.as_scaled(em_to_px_scale(font, px_size));
        (scaled.ascent() - scaled.descent()).max(px_size * 1.25)
    }

    pub fn elide_right(&self, text: &str, family: FontFamily, weight: FontWeight, px_size: f32, max_w: f32) -> String {
        if max_w <= 0.0 {
            return String::new();
        }
        if self.measure_width(text, family, weight, px_size) <= max_w {
            return text.to_string();
        }
        let ell = "\u{2026}";
        let ell_w = self.measure_width(ell, family, weight, px_size);
        if ell_w > max_w {
            return String::new();
        }
        let mut out = String::new();
        for ch in text.chars() {
            out.push(ch);
            let w = self.measure_width(&out, family, weight, px_size) + ell_w;
            if w > max_w {
                out.pop();
                break;
            }
        }
        out.push('\u{2026}');
        out
    }

    pub fn wrap_lines(&self, text: &str, family: FontFamily, weight: FontWeight, px_size: f32, max_w: f32) -> Vec<String> {
        if max_w <= 4.0 {
            return vec![];
        }
        let mut lines = Vec::new();
        for raw_para in text.split('\n') {
            if raw_para.is_empty() {
                lines.push(String::new());
                continue;
            }
            let mut cur = String::new();
            for word in raw_para.split_whitespace() {
                let candidate = if cur.is_empty() {
                    word.to_string()
                } else {
                    format!("{cur} {word}")
                };
                if self.measure_width(&candidate, family, weight, px_size) <= max_w {
                    cur = candidate;
                    continue;
                }
                if !cur.is_empty() {
                    lines.push(std::mem::take(&mut cur));
                }
                if self.measure_width(word, family, weight, px_size) <= max_w {
                    cur = word.to_string();
                } else {
                    for ch in word.chars() {
                        cur.push(ch);
                        if self.measure_width(&cur, family, weight, px_size) > max_w {
                            cur.pop();
                            if !cur.is_empty() {
                                lines.push(std::mem::take(&mut cur));
                            }
                            cur.push(ch);
                        }
                    }
                }
            }
            if !cur.is_empty() {
                lines.push(cur);
            }
        }
        if lines.is_empty() {
            lines.push(String::new());
        }
        lines
    }

    #[allow(clippy::too_many_arguments)]
    pub fn draw_text(
        &mut self,
        pixmap: &mut Pixmap,
        clip: (i32, i32, i32, i32),
        text: &str,
        x: f32,
        y_top: f32,
        family: FontFamily,
        weight: FontWeight,
        px_size: f32,
        color: Rgba,
    ) {
        if color.a == 0 || text.is_empty() {
            return;
        }
        let (font_ref, fid) = self.pick(family, weight);
        let font = font_ref.clone();
        let px_scale = em_to_px_scale(&font, px_size);
        let scaled = font.as_scaled(px_scale);
        let baseline_y = (y_top + scaled.ascent()).round();
        let mut pen_x = x;
        let mut prev = None;
        let key_px = (px_size * 10.0).round().clamp(1.0, 65000.0) as u16;

        let pw = pixmap.width() as i32;
        let ph = pixmap.height() as i32;
        let cx0 = clip.0.max(0);
        let cy0 = clip.1.max(0);
        let cx1 = clip.2.min(pw);
        let cy1 = clip.3.min(ph);
        if cx0 >= cx1 || cy0 >= cy1 {
            return;
        }

        let buf = pixmap.data_mut();
        let sr = color.r as f32;
        let sg = color.g as f32;
        let sb = color.b as f32;
        let sa = color.a as f32 / 255.0;

        for ch in text.chars() {
            let gid = font.glyph_id(ch);
            if let Some(p) = prev {
                pen_x += scaled.kern(p, gid);
            }
            let adv = scaled.h_advance(gid);
            let pen_floor = pen_x.floor();
            let sub_phase = (((pen_x - pen_floor) * 4.0).floor() as u8).min(3);
            let sub_x = sub_phase as f32 * 0.25;

            let gkey = (fid, key_px, gid.0 as u32, sub_phase);
            if !self.glyph_cache.contains_key(&gkey) {
                let glyph = gid.with_scale_and_position(px_scale, point(sub_x, 0.0));
                if let Some(outlined) = font.outline_glyph(glyph) {
                    let bb = outlined.px_bounds();
                    let gw = bb.width().ceil().max(0.0) as u32;
                    let gh = bb.height().ceil().max(0.0) as u32;
                    let mut cov = vec![0u8; (gw * gh) as usize];
                    outlined.draw(|gx, gy, c| {
                        let idx = (gy * gw + gx) as usize;
                        if idx < cov.len() {
                            cov[idx] = (c.clamp(0.0, 1.0) * 255.0).round() as u8;
                        }
                    });
                    self.glyph_cache.insert(
                        gkey,
                        (bb.min.x.floor() as i32, bb.min.y.floor() as i32, gw, gh, cov),
                    );
                } else {
                    self.glyph_cache.insert(gkey, (0, 0, 0, 0, Vec::new()));
                }
            }

            if let Some((ox, oy, gw, gh, cov)) = self.glyph_cache.get(&gkey)
                && *gw > 0
                && *gh > 0
            {
                let dst_x0 = pen_floor as i32 + *ox;
                let dst_y0 = baseline_y as i32 + *oy;
                let gy_start = (cy0 - dst_y0).max(0);
                let gy_end = (cy1 - dst_y0).min(*gh as i32);
                let gx_start = (cx0 - dst_x0).max(0);
                let gx_end = (cx1 - dst_x0).min(*gw as i32);
                if gy_start < gy_end && gx_start < gx_end {
                    let gw_usize = *gw as usize;
                    for gy in gy_start..gy_end {
                        let py = (dst_y0 + gy) as usize;
                        let row_off = py * (pw as usize);
                        let g_off = (gy as usize) * gw_usize;
                        for gx in gx_start..gx_end {
                            let c_byte = cov[g_off + gx as usize];
                            if c_byte == 0 {
                                continue;
                            }
                            let a = self.gamma_lut[c_byte as usize] * sa;
                            let inv = 1.0 - a;
                            let idx = (row_off + (dst_x0 + gx) as usize) * 4;
                            buf[idx] = (sr * a + buf[idx] as f32 * inv + 0.5) as u8;
                            buf[idx + 1] = (sg * a + buf[idx + 1] as f32 * inv + 0.5) as u8;
                            buf[idx + 2] = (sb * a + buf[idx + 2] as f32 * inv + 0.5) as u8;
                            buf[idx + 3] = (a * 255.0 + buf[idx + 3] as f32 * inv + 0.5).min(255.0) as u8;
                        }
                    }
                }
            }
            pen_x += adv;
            prev = Some(gid);
        }
    }

    /// Layouts glyphs for GPU atlas rendering, emitting gamma-boosted alpha coverage bitmaps.
    #[allow(clippy::too_many_arguments)]
    pub fn layout_glyphs<F>(
        &mut self,
        text: &str,
        x: f32,
        y_top: f32,
        family: FontFamily,
        weight: FontWeight,
        px_size: f32,
        mut emit: F,
    ) where
        F: FnMut(GlyphKey, i32, i32, u32, u32, &[u8]),
    {
        if text.is_empty() {
            return;
        }
        let (font_ref, fid) = self.pick(family, weight);
        let font = font_ref.clone();
        let px_scale = em_to_px_scale(&font, px_size);
        let scaled = font.as_scaled(px_scale);
        let baseline_y = (y_top + scaled.ascent()).round();
        let mut pen_x = x;
        let mut prev = None;
        let key_px = (px_size * 10.0).round().clamp(1.0, 65000.0) as u16;

        for ch in text.chars() {
            let gid = font.glyph_id(ch);
            if let Some(p) = prev {
                pen_x += scaled.kern(p, gid);
            }
            let adv = scaled.h_advance(gid);
            let pen_floor = pen_x.floor();
            let sub_phase = (((pen_x - pen_floor) * 4.0).floor() as u8).min(3);
            let sub_x = sub_phase as f32 * 0.25;

            let gkey = (fid, key_px, gid.0 as u32, sub_phase);
            if !self.glyph_cache.contains_key(&gkey) {
                let glyph = gid.with_scale_and_position(px_scale, point(sub_x, 0.0));
                if let Some(outlined) = font.outline_glyph(glyph) {
                    let bb = outlined.px_bounds();
                    let gw = bb.width().ceil().max(0.0) as u32;
                    let gh = bb.height().ceil().max(0.0) as u32;
                    let mut cov = vec![0u8; (gw * gh) as usize];
                    outlined.draw(|gx, gy, c| {
                        let idx = (gy * gw + gx) as usize;
                        if idx < cov.len() {
                            cov[idx] = (c.clamp(0.0, 1.0) * 255.0).round() as u8;
                        }
                    });
                    self.glyph_cache.insert(
                        gkey,
                        (bb.min.x.floor() as i32, bb.min.y.floor() as i32, gw, gh, cov),
                    );
                } else {
                    self.glyph_cache.insert(gkey, (0, 0, 0, 0, Vec::new()));
                }
            }

            if let Some((ox, oy, gw, gh, cov)) = self.glyph_cache.get(&gkey)
                && *gw > 0
                && *gh > 0
            {
                let dst_x = pen_floor as i32 + *ox;
                let dst_y = baseline_y as i32 + *oy;
                emit(gkey, dst_x, dst_y, *gw, *gh, cov);
            }
            pen_x += adv;
            prev = Some(gid);
        }
    }

    #[inline]
    pub fn gamma_byte(&self, cov: u8) -> u8 {
        (self.gamma_lut[cov as usize] * 255.0 + 0.5).min(255.0) as u8
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn elide_and_wrap_stay_within_bounds() {
        let engine = FontEngine::load_system().expect("system font available");
        let max_w = 140.0;
        let elided = engine.elide_right(
            "VeryLongPackageNameOrPathThatMustNeverOverflowTheContainerBoundary",
            FontFamily::Mono,
            FontWeight::Regular,
            11.0,
            max_w,
        );
        assert!(elided.ends_with('\u{2026}'));
        assert!(engine.measure_width(&elided, FontFamily::Mono, FontWeight::Regular, 11.0) <= max_w + 0.5);

        let wrapped = engine.wrap_lines(
            "https://github.com/paithon5959/paithosh/releases/latest/download/very_long_token_without_spaces",
            FontFamily::Sans,
            FontWeight::Regular,
            12.0,
            max_w,
        );
        assert!(wrapped.len() >= 2);
        for ln in wrapped {
            assert!(engine.measure_width(&ln, FontFamily::Sans, FontWeight::Regular, 12.0) <= max_w + 0.5);
        }
    }
}
