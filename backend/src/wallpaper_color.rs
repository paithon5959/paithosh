use std::collections::{BTreeMap, HashSet};
use std::path::{Path, PathBuf};
use std::process::Command;

use image::{DynamicImage, ImageReader};
use serde::Serialize;

use crate::util::{home_dir, py_round};

#[derive(Clone, Copy, Debug)]
struct Cluster {
    l: f64,
    a: f64,
    b: f64,
    w: f64,
}

pub(crate) type Rgb = (f64, f64, f64);
pub(crate) type Lch = (f64, f64, f64);

struct ImageStats {
    mean_l: f64,
    p90_c: f64,
}

#[derive(Serialize)]
struct Palette {
    #[serde(rename = "pillBg")]
    pill_bg: String,
    #[serde(rename = "pillBgMid")]
    pill_bg_mid: String,
    #[serde(rename = "pillBg2")]
    pill_bg2: String,
    #[serde(rename = "surfaceBg")]
    surface_bg: String,
    #[serde(rename = "surfaceBgMid")]
    surface_bg_mid: String,
    #[serde(rename = "surfaceBg2")]
    surface_bg2: String,
    #[serde(rename = "surfaceRaised")]
    surface_raised: String,
    text: String,
    #[serde(rename = "borderColor")]
    border_color: String,
    accent: String,
    #[serde(rename = "accentMid")]
    accent_mid: String,
    accent2: String,
    #[serde(rename = "accentFg")]
    accent_fg: String,
    #[serde(rename = "gradientAngle")]
    gradient_angle: i32,
    #[serde(rename = "shellGradientEnabled")]
    shell_gradient_enabled: bool,
    #[serde(rename = "surfaceGradientEnabled")]
    surface_gradient_enabled: bool,
    #[serde(rename = "accentGradientEnabled")]
    accent_gradient_enabled: bool,
    #[serde(rename = "cardAlpha")]
    card_alpha: f64,
    #[serde(rename = "hoverAlpha")]
    hover_alpha: f64,
    #[serde(rename = "borderAlpha")]
    border_alpha: f64,
}

#[derive(Serialize)]
struct AnalyzeResponse {
    ok: bool,
    mode: &'static str,
    monochrome: bool,
    #[serde(rename = "extractedColors")]
    extracted_colors: Vec<String>,
    #[serde(rename = "refinedPalette")]
    refined_palette: Vec<String>,
    palette: Palette,
}

#[inline]
pub(crate) fn clamp(v: f64, lo: f64, hi: f64) -> f64 {
    if v < lo {
        lo
    } else if v > hi {
        hi
    } else {
        v
    }
}

#[inline]
fn srgb_to_linear(u: f64) -> f64 {
    let u = clamp(u, 0.0, 1.0);
    if u <= 0.04045 {
        u / 12.92
    } else {
        ((u + 0.055) / 1.055).powf(2.4)
    }
}

#[inline]
fn linear_to_srgb(u: f64) -> f64 {
    let u = clamp(u, 0.0, 1.0);
    if u <= 0.0031308 {
        12.92 * u
    } else {
        1.055 * u.powf(1.0 / 2.4) - 0.055
    }
}

pub(crate) fn rgb_to_oklab(r: f64, g: f64, b: f64) -> (f64, f64, f64) {
    let lr = srgb_to_linear(r);
    let lg = srgb_to_linear(g);
    let lb = srgb_to_linear(b);

    let l = 0.4122214708 * lr + 0.5363325363 * lg + 0.0514459929 * lb;
    let m = 0.2119034982 * lr + 0.6806995451 * lg + 0.1073969566 * lb;
    let s = 0.0883024619 * lr + 0.2817188376 * lg + 0.6299787005 * lb;

    let l_ = l.cbrt();
    let m_ = m.cbrt();
    let s_ = s.cbrt();

    let ok_l = 0.2104542553 * l_ + 0.7936177850 * m_ - 0.0040720468 * s_;
    let ok_a = 1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_;
    let ok_b = 0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_;
    (ok_l, ok_a, ok_b)
}

fn oklab_to_linear_rgb(ok_l: f64, a: f64, b: f64) -> Rgb {
    let l_ = ok_l + 0.3963377774 * a + 0.2158037573 * b;
    let m_ = ok_l - 0.1055613458 * a - 0.0638541728 * b;
    let s_ = ok_l - 0.0894841775 * a - 1.2914855480 * b;

    let l = l_ * l_ * l_;
    let m = m_ * m_ * m_;
    let s = s_ * s_ * s_;

    let lr = 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s;
    let lg = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s;
    let lb = -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s;
    (lr, lg, lb)
}

pub(crate) fn oklab_to_oklch(ok_l: f64, a: f64, b: f64) -> Lch {
    let c = a.hypot(b);
    let h = if c > 1e-7 {
        (b.atan2(a).to_degrees() + 360.0).rem_euclid(360.0)
    } else {
        0.0
    };
    (ok_l, c, h)
}

pub(crate) fn oklch_to_srgb_gamut(ok_l: f64, ok_c: f64, h_deg: f64) -> Rgb {
    let l = clamp(ok_l, 0.0, 1.0);
    let c = ok_c.max(0.0);
    let rad = h_deg.rem_euclid(360.0).to_radians();
    let ca = rad.cos();
    let sb = rad.sin();

    let in_gamut = |ch: f64| -> (bool, Rgb) {
        let (lr, lg, lb) = oklab_to_linear_rgb(l, ch * ca, ch * sb);
        let ok = (-1e-4..=1.0001).contains(&lr)
            && (-1e-4..=1.0001).contains(&lg)
            && (-1e-4..=1.0001).contains(&lb);
        (ok, (lr, lg, lb))
    };

    let (ok, mut lrgb) = in_gamut(c);
    if !ok {
        let mut lo = 0.0;
        let mut hi = c;
        let mut best = (l, l, l);
        for _ in 0..18 {
            let mid = 0.5 * (lo + hi);
            let (m_ok, m_lrgb) = in_gamut(mid);
            if m_ok {
                lo = mid;
                best = m_lrgb;
            } else {
                hi = mid;
            }
        }
        lrgb = best;
    }

    (
        linear_to_srgb(lrgb.0),
        linear_to_srgb(lrgb.1),
        linear_to_srgb(lrgb.2),
    )
}

pub(crate) fn srgb_to_hex(rgb: Rgb) -> String {
    let r = py_round(clamp(rgb.0, 0.0, 1.0) * 255.0) as u8;
    let g = py_round(clamp(rgb.1, 0.0, 1.0) * 255.0) as u8;
    let b = py_round(clamp(rgb.2, 0.0, 1.0) * 255.0) as u8;
    format!("#{r:02x}{g:02x}{b:02x}")
}

pub(crate) fn hex_to_rgb(hx: &str) -> Rgb {
    let s = hx.trim().trim_start_matches('#');
    if !s.is_ascii() || s.len() < 6 {
        return (0.0, 0.0, 0.0);
    }
    let r = u8::from_str_radix(&s[0..2], 16).unwrap_or(0) as f64 / 255.0;
    let g = u8::from_str_radix(&s[2..4], 16).unwrap_or(0) as f64 / 255.0;
    let b = u8::from_str_radix(&s[4..6], 16).unwrap_or(0) as f64 / 255.0;
    (r, g, b)
}

#[inline]
pub(crate) fn oklab_dist(c1: (f64, f64, f64), c2: (f64, f64, f64)) -> f64 {
    ((c1.0 - c2.0).powi(2) + (c1.1 - c2.1).powi(2) + (c1.2 - c2.2).powi(2)).sqrt()
}

#[inline]
fn relative_luminance(rgb: Rgb) -> f64 {
    0.2126 * srgb_to_linear(rgb.0) + 0.7152 * srgb_to_linear(rgb.1) + 0.0722 * srgb_to_linear(rgb.2)
}

#[inline]
pub(crate) fn wcag_contrast(rgb1: Rgb, rgb2: Rgb) -> f64 {
    let y1 = relative_luminance(rgb1);
    let y2 = relative_luminance(rgb2);
    let hi = y1.max(y2);
    let lo = y1.min(y2);
    (hi + 0.05) / (lo + 0.05)
}

#[inline]
pub(crate) fn hue_diff_deg(h1: f64, h2: f64) -> f64 {
    let d = (h1 - h2).rem_euclid(360.0).abs();
    if d > 180.0 { 360.0 - d } else { d }
}

#[inline]
pub(crate) fn lerp_hue_deg(h1: f64, h2: f64, t: f64) -> f64 {
    let delta = (h2 - h1 + 540.0).rem_euclid(360.0) - 180.0;
    (h1 + delta * t + 360.0).rem_euclid(360.0)
}

fn clamp_hue_step(base_h: f64, target_h: f64, min_deg: f64, max_deg: f64) -> f64 {
    let delta = (target_h - base_h + 540.0).rem_euclid(360.0) - 180.0;
    if delta.abs() < 1e-4 {
        return (base_h + min_deg).rem_euclid(360.0);
    }
    let sign = if delta >= 0.0 { 1.0 } else { -1.0 };
    let mag = clamp(delta.abs(), min_deg, max_deg);
    (base_h + sign * mag + 360.0).rem_euclid(360.0)
}

pub(crate) fn ensure_contrast(lch: Lch, bg_rgbs: &[Rgb], min_ratio: f64, lift: bool) -> Lch {
    let (mut l, mut c, h) = lch;
    let rgb = oklch_to_srgb_gamut(l, c, h);
    let min_cr = bg_rgbs
        .iter()
        .map(|&bg| wcag_contrast(rgb, bg))
        .fold(f64::INFINITY, f64::min);
    if min_cr >= min_ratio {
        return (l, c, h);
    }
    let step = if lift { 0.014 } else { -0.014 };
    for _ in 0..60 {
        l = clamp(l + step, 0.02, 0.985);
        let rgb = oklch_to_srgb_gamut(l, c, h);
        let cr = bg_rgbs
            .iter()
            .map(|&bg| wcag_contrast(rgb, bg))
            .fold(f64::INFINITY, f64::min);
        if cr >= min_ratio {
            break;
        }
        if (lift && l >= 0.984) || (!lift && l <= 0.021) {
            c *= 0.85;
        }
    }
    (l, c, h)
}

fn pick_accent_fg(
    accent_lchs: &[Lch],
    base_h: f64,
    monochrome: bool,
    min_ratio: f64,
) -> (Vec<Lch>, String) {
    let dark_ink = if !monochrome {
        (0.04, 0.004, base_h)
    } else {
        (0.04, 0.0, 0.0)
    };
    let dark_rgb_raw = oklch_to_srgb_gamut(dark_ink.0, dark_ink.1, dark_ink.2);
    let dark_hex = if monochrome {
        "#000000".to_string()
    } else {
        srgb_to_hex(dark_rgb_raw)
    };
    let dark_rgb = hex_to_rgb(&dark_hex);
    let light_rgb = (1.0, 1.0, 1.0);

    let rgbs: Vec<Rgb> = accent_lchs
        .iter()
        .map(|&(l, c, h)| oklch_to_srgb_gamut(l, c, h))
        .collect();
    let min_dark = rgbs
        .iter()
        .map(|&r| wcag_contrast(dark_rgb, r))
        .fold(f64::INFINITY, f64::min);
    let min_light = rgbs
        .iter()
        .map(|&r| wcag_contrast(light_rgb, r))
        .fold(f64::INFINITY, f64::min);

    let use_dark = min_dark >= min_light || min_dark >= min_ratio;
    let fg_rgb = if use_dark { dark_rgb } else { light_rgb };
    let fg_hex = if use_dark {
        dark_hex
    } else {
        "#ffffff".to_string()
    };

    let mut adjusted = Vec::with_capacity(accent_lchs.len());
    for &(l, c, h) in accent_lchs {
        let mut cur_l = l;
        for _ in 0..45 {
            let r = oklch_to_srgb_gamut(cur_l, c, h);
            if wcag_contrast(fg_rgb, r) >= min_ratio {
                break;
            }
            cur_l = clamp(cur_l + if use_dark { 0.015 } else { -0.015 }, 0.25, 0.95);
        }
        adjusted.push((cur_l, c, h));
    }
    (adjusted, fg_hex)
}

fn sample_raw_rgb(raw: &[u8], w: u32, h: u32, nw: u32, nh: u32, stride: usize, is_luma: bool) -> Vec<[u8; 3]> {
    let wu = w as usize;
    let hu = h as usize;
    let nwu = nw as usize;
    let nhu = nh as usize;
    let mut out = Vec::with_capacity(nwu * nhu);

    if (nw, nh) == (w, h) {
        for p in raw.chunks_exact(stride).take(wu * hu) {
            if is_luma {
                out.push([p[0], p[0], p[0]]);
            } else {
                out.push([p[0], p[1], p[2]]);
            }
        }
        return out;
    }

    for oy in 0..nhu {
        let y0 = (oy * hu) / nhu;
        let y1 = (((oy + 1) * hu) / nhu).max(y0 + 1).min(hu);
        let sy = ((y1 - y0) / 4).max(1);
        for ox in 0..nwu {
            let x0 = (ox * wu) / nwu;
            let x1 = (((ox + 1) * wu) / nwu).max(x0 + 1).min(wu);
            let sx = ((x1 - x0) / 4).max(1);
            let mut sr = 0u32;
            let mut sg = 0u32;
            let mut sb = 0u32;
            let mut cnt = 0u32;
            let mut y = y0;
            while y < y1 {
                let row_off = y * wu;
                let mut x = x0;
                while x < x1 {
                    let off = (row_off + x) * stride;
                    if is_luma {
                        let v = raw[off] as u32;
                        sr += v;
                        sg += v;
                        sb += v;
                    } else {
                        sr += raw[off] as u32;
                        sg += raw[off + 1] as u32;
                        sb += raw[off + 2] as u32;
                    }
                    cnt += 1;
                    x += sx;
                }
                y += sy;
            }
            let half = cnt / 2;
            out.push([
                ((sr + half) / cnt) as u8,
                ((sg + half) / cnt) as u8,
                ((sb + half) / cnt) as u8,
            ]);
        }
    }
    out
}

fn downsample_dynamic_image(img: &DynamicImage, max_dim: u32) -> Result<(u32, u32, Vec<[u8; 3]>), String> {
    let w = img.width();
    let h = img.height();
    if w == 0 || h == 0 {
        return Err("Image has zero dimensions".to_string());
    }
    let scale = (max_dim as f64 / (w.max(h) as f64)).min(1.0);
    let nw = (py_round(w as f64 * scale) as u32).max(1);
    let nh = (py_round(h as f64 * scale) as u32).max(1);

    let pixels = match img {
        DynamicImage::ImageRgb8(buf) => sample_raw_rgb(buf.as_raw(), w, h, nw, nh, 3, false),
        DynamicImage::ImageRgba8(buf) => sample_raw_rgb(buf.as_raw(), w, h, nw, nh, 4, false),
        DynamicImage::ImageLuma8(buf) => sample_raw_rgb(buf.as_raw(), w, h, nw, nh, 1, true),
        DynamicImage::ImageLumaA8(buf) => sample_raw_rgb(buf.as_raw(), w, h, nw, nh, 2, true),
        other => {
            let rgb = other.to_rgb8();
            sample_raw_rgb(rgb.as_raw(), w, h, nw, nh, 3, false)
        }
    };
    Ok((nw, nh, pixels))
}

pub(crate) fn load_and_resize_pixels(path: &Path, max_dim: u32) -> Result<(u32, u32, Vec<[u8; 3]>), String> {
    let decoded = ImageReader::open(path)
        .map_err(|e| e.to_string())
        .and_then(|r| r.with_guessed_format().map_err(|e| e.to_string()))
        .and_then(|r| r.decode().map_err(|e| e.to_string()));

    match decoded {
        Ok(img) => downsample_dynamic_image(&img, max_dim),
        Err(img_err) => {
            let proc = Command::new("magick")
                .args([&path.to_string_lossy(), "-resize", "96x96>", "-depth", "8", "rgb:-"])
                .output();
            let proc = match proc {
                Ok(out) if out.status.success() && !out.stdout.is_empty() => out,
                _ => {
                    return Err(format!("Failed to decode image {}: {img_err}", path.display()));
                }
            };
            let wh_out = Command::new("magick")
                .args([&path.to_string_lossy(), "-resize", "96x96>", "-format", "%w %h", "info:"])
                .output()
                .map_err(|e| e.to_string())?;
            if !wh_out.status.success() {
                return Err(format!("Failed to query dimensions via magick for {}", path.display()));
            }
            let txt = String::from_utf8_lossy(&wh_out.stdout);
            let mut it = txt.split_whitespace();
            let w: u32 = it.next().and_then(|s| s.parse().ok()).unwrap_or(0);
            let h: u32 = it.next().and_then(|s| s.parse().ok()).unwrap_or(0);
            if w == 0 || h == 0 || proc.stdout.len() < (w * h * 3) as usize {
                return Err(format!("Invalid magick RGB buffer for {}", path.display()));
            }
            let pixels = proc.stdout[..(w * h * 3) as usize]
                .chunks_exact(3)
                .map(|c| [c[0], c[1], c[2]])
                .collect();
            Ok((w, h, pixels))
        }
    }
}

fn compute_gradient_angle(w: u32, h: u32, pixels: &[[u8; 3]]) -> i32 {
    let mut grid = [[0.0f64; 4]; 4];
    let mut counts = [[0u32; 4]; 4];
    let wi = w as usize;
    let hi = h as usize;

    for y in 0..hi {
        let gy = ((y * 4) / hi).min(3);
        let row_off = y * wi;
        for x in 0..wi {
            let gx = ((x * 4) / wi).min(3);
            let [r, g, b] = pixels[row_off + x];
            let lum = (0.2126 * r as f64 + 0.7152 * g as f64 + 0.0722 * b as f64) / 255.0;
            grid[gy][gx] += lum;
            counts[gy][gx] += 1;
        }
    }

    for gy in 0..4 {
        for gx in 0..4 {
            if counts[gy][gx] > 0 {
                grid[gy][gx] /= counts[gy][gx] as f64;
            }
        }
    }

    let mut dx = 0.0;
    let mut dy = 0.0;
    for (gy, row) in grid.iter().enumerate() {
        let wy = (gy as f64 - 1.5) / 1.5;
        for (gx, &val) in row.iter().enumerate() {
            let wx = (gx as f64 - 1.5) / 1.5;
            dx += wx * val;
            dy += wy * val;
        }
    }

    if dx.hypot(dy) < 0.025 {
        return 135;
    }
    let deg = dx.atan2(-dy).to_degrees();
    (py_round((deg + 360.0).rem_euclid(360.0)) as i32).rem_euclid(360)
}

fn weighted_quantile(pairs: &mut [(f64, f64)], q: f64) -> f64 {
    pairs.sort_by(|a, b| a.0.total_cmp(&b.0));
    let mut acc = 0.0;
    for &(val, w) in pairs.iter() {
        acc += w;
        if acc >= q {
            return val;
        }
    }
    pairs.last().map(|p| p.0).unwrap_or(0.0)
}

fn bin_image_oklab(pixels: &[[u8; 3]]) -> (Vec<Cluster>, ImageStats) {
    let total = pixels.len();
    if total == 0 {
        return (
            vec![Cluster {
                l: 0.15,
                a: 0.0,
                b: 0.0,
                w: 1.0,
            }],
            ImageStats {
                mean_l: 0.15,
                p90_c: 0.0,
            },
        );
    }

    let mut bins: BTreeMap<u16, [u64; 4]> = BTreeMap::new();
    for &[r, g, b] in pixels {
        let key = (((r as u16) >> 4) << 8) | (((g as u16) >> 4) << 4) | ((b as u16) >> 4);
        let slot = bins.entry(key).or_insert([0; 4]);
        slot[0] += 1;
        slot[1] += r as u64;
        slot[2] += g as u64;
        slot[3] += b as u64;
    }

    let mut items = Vec::with_capacity(bins.len());
    let mut c_hist = Vec::with_capacity(bins.len());
    let mut mean_l = 0.0;

    for &[cnt, sr, sg, sb] in bins.values() {
        let w = cnt as f64 / total as f64;
        let denom = (cnt as f64) * 255.0;
        let cr = sr as f64 / denom;
        let cg = sg as f64 / denom;
        let cb = sb as f64 / denom;
        let (l, a, b) = rgb_to_oklab(cr, cg, cb);
        let c = a.hypot(b);
        items.push(Cluster { l, a, b, w });
        c_hist.push((c, w));
        mean_l += l * w;
    }

    let stats = ImageStats {
        mean_l,
        p90_c: weighted_quantile(&mut c_hist, 0.90),
    };
    (items, stats)
}

fn weighted_kmeans_oklab(points: &[Cluster], k: usize, max_iter: usize) -> Vec<Cluster> {
    if points.is_empty() {
        return vec![Cluster {
            l: 0.15,
            a: 0.0,
            b: 0.0,
            w: 1.0,
        }];
    }

    let mut sorted_pts = points.to_vec();
    sorted_pts.sort_by(|x, y| {
        y.w.total_cmp(&x.w)
            .then_with(|| x.l.total_cmp(&y.l))
            .then_with(|| x.a.total_cmp(&y.a))
            .then_with(|| x.b.total_cmp(&y.b))
    });

    let mut centers = vec![(sorted_pts[0].l, sorted_pts[0].a, sorted_pts[0].b)];
    let mut min_d2: Vec<f64> = sorted_pts
        .iter()
        .map(|p| {
            (p.l - centers[0].0).powi(2) + (p.a - centers[0].1).powi(2) + (p.b - centers[0].2).powi(2)
        })
        .collect();

    let target_k = k.min(sorted_pts.len());
    for _ in 1..target_k {
        let mut best_idx = 0;
        let mut best_score = -1.0;
        for (idx, p) in sorted_pts.iter().enumerate() {
            let sc = p.w * min_d2[idx];
            if sc > best_score {
                best_score = sc;
                best_idx = idx;
            }
        }
        if best_score <= 1e-12 {
            break;
        }
        let nc = (sorted_pts[best_idx].l, sorted_pts[best_idx].a, sorted_pts[best_idx].b);
        centers.push(nc);
        for (idx, p) in sorted_pts.iter().enumerate() {
            let d2 = (p.l - nc.0).powi(2) + (p.a - nc.1).powi(2) + (p.b - nc.2).powi(2);
            if d2 < min_d2[idx] {
                min_d2[idx] = d2;
            }
        }
    }

    let m = centers.len();
    let mut assigns = vec![0usize; sorted_pts.len()];
    for _ in 0..max_iter {
        let mut changed = false;
        let mut sums = vec![[0.0f64; 4]; m];
        for (idx, p) in sorted_pts.iter().enumerate() {
            let mut best_c = 0;
            let mut best_d2 = 1e9;
            for (ci, &(cl, ca, cb)) in centers.iter().enumerate() {
                let d2 = (p.l - cl).powi(2) + (p.a - ca).powi(2) + (p.b - cb).powi(2);
                if d2 < best_d2 {
                    best_d2 = d2;
                    best_c = ci;
                }
            }
            if assigns[idx] != best_c {
                assigns[idx] = best_c;
                changed = true;
            }
            sums[best_c][0] += p.l * p.w;
            sums[best_c][1] += p.a * p.w;
            sums[best_c][2] += p.b * p.w;
            sums[best_c][3] += p.w;
        }

        for (ci, s) in sums.iter().enumerate() {
            if s[3] > 1e-9 {
                centers[ci] = (s[0] / s[3], s[1] / s[3], s[2] / s[3]);
            }
        }
        if !changed {
            break;
        }
    }

    let mut final_w = vec![0.0f64; m];
    let mut final_s = vec![[0.0f64; 3]; m];
    for (idx, p) in sorted_pts.iter().enumerate() {
        let ci = assigns[idx];
        final_w[ci] += p.w;
        final_s[ci][0] += p.l * p.w;
        final_s[ci][1] += p.a * p.w;
        final_s[ci][2] += p.b * p.w;
    }

    let mut out = Vec::new();
    for ci in 0..m {
        let w = final_w[ci];
        if w > 1e-9 {
            out.push(Cluster {
                l: final_s[ci][0] / w,
                a: final_s[ci][1] / w,
                b: final_s[ci][2] / w,
                w,
            });
        }
    }
    out.sort_by(|x, y| y.w.total_cmp(&x.w));
    out
}

fn merge_and_bound_clusters(
    clusters: &[Cluster],
    merge_dist: f64,
    min_count: usize,
    max_count: usize,
    noise_thresh: f64,
) -> Vec<Cluster> {
    let mut cur = clusters.to_vec();
    let mut merged = true;
    while merged && cur.len() > min_count {
        merged = false;
        'outer: for i in 0..cur.len() {
            for j in (i + 1)..cur.len() {
                if oklab_dist((cur[i].l, cur[i].a, cur[i].b), (cur[j].l, cur[j].a, cur[j].b))
                    < merge_dist
                {
                    let (w1, w2) = (cur[i].w, cur[j].w);
                    let wt = w1 + w2;
                    cur[i] = Cluster {
                        l: (cur[i].l * w1 + cur[j].l * w2) / wt,
                        a: (cur[i].a * w1 + cur[j].a * w2) / wt,
                        b: (cur[i].b * w1 + cur[j].b * w2) / wt,
                        w: wt,
                    };
                    cur.remove(j);
                    merged = true;
                    break 'outer;
                }
            }
        }
    }

    cur.sort_by(|x, y| y.w.total_cmp(&x.w));
    while cur.len() > min_count && cur.last().map(|c| c.w).unwrap_or(1.0) < noise_thresh {
        cur.pop();
    }
    cur.truncate(max_count);

    let mut seen_hex: HashSet<String> = cur
        .iter()
        .map(|c| {
            let (l, ch, h) = oklab_to_oklch(c.l, c.a, c.b);
            srgb_to_hex(oklch_to_srgb_gamut(l, ch, h))
        })
        .collect();
    let mut step_idx = 0usize;
    while cur.len() < min_count {
        let base = cur[step_idx % cur.len()];
        let (l, c, h) = oklab_to_oklch(base.l, base.a, base.b);
        let delta_l =
            (if step_idx % 2 == 0 { 0.14 } else { -0.14 }) * (1.0 + (step_idx / 2) as f64 * 0.5);
        let cand_l = clamp(l + delta_l, 0.08, 0.94);
        let cand_h = (h + (if step_idx % 2 == 0 { 18.0 } else { -18.0 }) * (step_idx / 2) as f64)
            .rem_euclid(360.0);
        let mut rgb = oklch_to_srgb_gamut(cand_l, c, cand_h);
        let mut hx = srgb_to_hex(rgb);
        if seen_hex.contains(&hx) {
            let alt_l = clamp(0.15 + (step_idx as f64 * 0.13) % 0.75, 0.08, 0.94);
            rgb = oklch_to_srgb_gamut(alt_l, c, cand_h);
            hx = srgb_to_hex(rgb);
        }
        seen_hex.insert(hx);
        let (nl, na, nb) = rgb_to_oklab(rgb.0, rgb.1, rgb.2);
        cur.push(Cluster {
            l: nl,
            a: na,
            b: nb,
            w: 0.01,
        });
        step_idx += 1;
    }
    cur
}

fn cluster_hexes(clusters: &[Cluster]) -> Vec<String> {
    let mut out = Vec::new();
    let mut seen = HashSet::new();
    for c in clusters {
        let (l, ch, h) = oklab_to_oklch(c.l, c.a, c.b);
        let hx = srgb_to_hex(oklch_to_srgb_gamut(l, ch, h));
        if seen.insert(hx.clone()) {
            out.push(hx);
        }
    }
    out
}

fn first_max_by<T: Copy, F: Fn(T) -> f64>(items: &[T], score: F) -> T {
    let mut best = items[0];
    let mut best_sc = score(best);
    for &item in &items[1..] {
        let sc = score(item);
        if sc > best_sc {
            best_sc = sc;
            best = item;
        }
    }
    best
}

fn pick_base_and_accent_clusters(clusters: &[Cluster]) -> (Cluster, Cluster, Cluster) {
    let lch_list: Vec<(Lch, Cluster)> = clusters
        .iter()
        .map(|&c| (oklab_to_oklch(c.l, c.a, c.b), c))
        .collect();

    // Anchor base hue on the truly dominant atmospheric area (gentle chroma tie-breaker, never letting a small blue corner hijack)
    let (base_lch, base_c) = first_max_by(&lch_list, |(lch, c)| {
        let mid_pref = 1.0 - 0.22 * (lch.0 - 0.50).abs();
        let chroma_pref = 1.0 + 1.2 * lch.1.min(0.10);
        c.w * mid_pref * chroma_pref
    });

    // Gamut-balanced salience: normalizes OKLab chroma by lightness so mid-dark blue shadows
    // don't outscore larger warm/pastel peach, gold, or rose regions.
    let salience = |lch: Lch, w: f64, ref_h: Option<f64>| -> f64 {
        let (l, c, h) = lch;
        let rel_c = c / (l * (1.0 - l) + 0.06).sqrt();
        let sweet = (-((l - 0.64) / 0.45).powi(2)).exp();
        let dark_shadow_penalty = if l < 0.34 { 0.55 } else { 1.0 };
        let harmony_bonus = match ref_h {
            Some(rh) if hue_diff_deg(h, rh) <= 55.0 => 1.15,
            _ => 1.0,
        };
        rel_c.max(0.004) * w.max(0.005).powf(0.65) * sweet * dark_shadow_penalty * harmony_bonus
    };

    let (acc1_lch, acc1_c) = first_max_by(&lch_list, |(lch, c)| salience(lch, c.w, Some(base_lch.2)));

    let sec_score = |(lch, c): (Lch, Cluster)| -> f64 {
        let hd = hue_diff_deg(lch.2, acc1_lch.2);
        let sep = if (22.0..=85.0).contains(&hd) {
            1.35
        } else if hd > 85.0 {
            1.10
        } else {
            0.35
        };
        salience(lch, c.w, None) * sep
    };

    let (_, acc2_c) = first_max_by(&lch_list, sec_score);

    (base_c, acc1_c, acc2_c)
}

fn build_solid_palette(clusters: &[Cluster], stats: &ImageStats, angle: i32) -> AnalyzeResponse {
    let solid_clusters = merge_and_bound_clusters(clusters, 0.06, 3, 5, 0.015);
    let mut extracted = cluster_hexes(&solid_clusters);
    while extracted.len() < 3 && !solid_clusters.is_empty() {
        let (l, c, h) = oklab_to_oklch(solid_clusters[0].l, solid_clusters[0].a, solid_clusters[0].b);
        let cand = srgb_to_hex(oklch_to_srgb_gamut(
            clamp(l + 0.16 * extracted.len() as f64, 0.1, 0.92),
            c,
            h,
        ));
        if !extracted.contains(&cand) {
            extracted.push(cand);
        } else {
            extracted.push(srgb_to_hex(oklch_to_srgb_gamut(
                0.18 + 0.25 * extracted.len() as f64,
                c,
                (h + 24.0 * extracted.len() as f64).rem_euclid(360.0),
            )));
        }
    }
    extracted.truncate(5);

    let is_mono = stats.p90_c < 0.025;
    let mean_l = stats.mean_l;
    let (base_c, acc_c, _) = pick_base_and_accent_clusters(&solid_clusters);
    let (_, base_cap_c, base_h) = oklab_to_oklch(base_c.l, base_c.a, base_c.b);
    let (acc_l, acc_cap_c, acc_h) = oklab_to_oklch(acc_c.l, acc_c.a, acc_c.b);

    let (pill_lch, surf_lch, raised_lch, mut acc_lch, mut text_lch, border_lch) = if is_mono {
        let pill_l = clamp(0.075 + 0.055 * mean_l, 0.075, 0.130);
        let surf_l = pill_l + 0.048;
        let raised_l = surf_l + 0.058;
        (
            (pill_l, 0.0, 0.0),
            (surf_l, 0.0, 0.0),
            (raised_l, 0.0, 0.0),
            (if mean_l > 0.5 { 0.92 } else { 0.90 }, 0.0, 0.0),
            (0.975, 0.0, 0.0),
            (0.86, 0.0, 0.0),
        )
    } else {
        // Grounded dark glass: obsidian-anchored regardless of wallpaper brightness, faithfully tinted
        let pill_l = clamp(0.085 + 0.060 * mean_l, 0.085, 0.145);
        let surf_l = pill_l + 0.050;
        let raised_l = surf_l + 0.060;
        let pill_cap_c = clamp(base_cap_c * 0.20, 0.010, 0.026);
        let surf_cap_c = clamp(base_cap_c * 0.24, 0.014, 0.032);
        let raised_cap_c = clamp(base_cap_c * 0.28, 0.018, 0.038);

        let target_acc_c = if acc_cap_c >= 0.040 {
            clamp(acc_cap_c * 0.96, 0.075, 0.155)
        } else {
            acc_cap_c.max(0.045)
        };
        let target_acc_l = clamp(acc_l.max(0.70), 0.70, 0.82);
        (
            (pill_l, pill_cap_c, base_h),
            (surf_l, surf_cap_c, base_h),
            (raised_l, raised_cap_c, base_h),
            (target_acc_l, target_acc_c, acc_h),
            (0.970, 0.006, base_h),
            (
                0.86,
                clamp(base_cap_c * 0.28, 0.016, 0.040),
                lerp_hue_deg(base_h, acc_h, 0.30),
            ),
        )
    };

    let pill_rgb = oklch_to_srgb_gamut(pill_lch.0, pill_lch.1, pill_lch.2);
    let surf_rgb = oklch_to_srgb_gamut(surf_lch.0, surf_lch.1, surf_lch.2);
    let bg_rgbs = [pill_rgb, surf_rgb];

    text_lch = ensure_contrast(text_lch, &bg_rgbs, 12.5, true);
    acc_lch = ensure_contrast(acc_lch, &bg_rgbs, 6.0, true);
    let (adj_acc, _) = pick_accent_fg(&[acc_lch], base_h, is_mono, 7.0);
    acc_lch = ensure_contrast(adj_acc[0], &bg_rgbs, 6.0, true);
    let (_, accent_fg_hex) = pick_accent_fg(&[acc_lch], base_h, is_mono, 7.0);

    let pill_hex = srgb_to_hex(pill_rgb);
    let surf_hex = srgb_to_hex(surf_rgb);
    let raised_hex = srgb_to_hex(oklch_to_srgb_gamut(raised_lch.0, raised_lch.1, raised_lch.2));
    let text_hex = srgb_to_hex(oklch_to_srgb_gamut(text_lch.0, text_lch.1, text_lch.2));
    let acc_hex = srgb_to_hex(oklch_to_srgb_gamut(acc_lch.0, acc_lch.1, acc_lch.2));
    let border_hex = srgb_to_hex(oklch_to_srgb_gamut(border_lch.0, border_lch.1, border_lch.2));

    AnalyzeResponse {
        ok: true,
        mode: "Solid",
        monochrome: is_mono,
        extracted_colors: extracted,
        refined_palette: vec![
            pill_hex.clone(),
            surf_hex.clone(),
            raised_hex.clone(),
            acc_hex.clone(),
            text_hex.clone(),
        ],
        palette: Palette {
            pill_bg: pill_hex.clone(),
            pill_bg_mid: pill_hex.clone(),
            pill_bg2: pill_hex,
            surface_bg: surf_hex.clone(),
            surface_bg_mid: surf_hex.clone(),
            surface_bg2: surf_hex,
            surface_raised: raised_hex,
            text: text_hex,
            border_color: border_hex,
            accent: acc_hex.clone(),
            accent_mid: acc_hex.clone(),
            accent2: acc_hex,
            accent_fg: accent_fg_hex,
            gradient_angle: angle,
            shell_gradient_enabled: false,
            surface_gradient_enabled: false,
            accent_gradient_enabled: false,
            card_alpha: if is_mono { 0.09 } else { 0.10 },
            hover_alpha: if is_mono { 0.15 } else { 0.17 },
            border_alpha: if is_mono { 0.18 } else { 0.20 },
        },
    }
}

fn build_gradient_palette(clusters: &[Cluster], stats: &ImageStats, angle: i32) -> AnalyzeResponse {
    let grad_clusters = merge_and_bound_clusters(clusters, 0.03, 10, 12, 0.004);
    let mut extracted = cluster_hexes(&grad_clusters);
    let mut idx = 0usize;
    while extracted.len() < 10 && !grad_clusters.is_empty() && idx < 64 {
        let c0 = grad_clusters[idx % grad_clusters.len()];
        let (_, c, h) = oklab_to_oklch(c0.l, c0.a, c0.b);
        let cand_l = clamp(0.10 + 0.08 * ((idx % 11) as f64) + 0.015 * ((idx / 11) as f64), 0.08, 0.94);
        let cand_h = (h + 18.0 * idx as f64).rem_euclid(360.0);
        let hx = srgb_to_hex(oklch_to_srgb_gamut(cand_l, c, cand_h));
        if !extracted.contains(&hx) {
            extracted.push(hx);
        }
        idx += 1;
    }
    extracted.truncate(12);

    let is_mono = stats.p90_c < 0.025;
    let mean_l = stats.mean_l;

    let mut by_l = grad_clusters.clone();
    by_l.sort_by(|a, b| a.l.total_cmp(&b.l));
    let n = by_l.len();
    let shadows = &by_l[..1.max(n / 3)];
    let mids = &by_l[1.max(n / 3)..2.max((2 * n) / 3).min(n)];
    let mids = if mids.is_empty() { shadows } else { mids };
    let (base_c, acc1_c, acc2_c) = pick_base_and_accent_clusters(&grad_clusters);

    let (_, base_cap_c, base_h) = oklab_to_oklch(base_c.l, base_c.a, base_c.b);
    let sh_c = first_max_by(shadows, |c| c.w);
    let md_c = first_max_by(mids, |c| c.w);
    let (_, sh_cap_c, sh_h) = oklab_to_oklch(sh_c.l, sh_c.a, sh_c.b);
    let (_, md_cap_c, md_h) = oklab_to_oklch(md_c.l, md_c.a, md_c.b);
    let (a1_l, a1_cap_c, a1_h) = oklab_to_oklch(acc1_c.l, acc1_c.a, acc1_c.b);
    let _ = acc2_c;

    // Anti-slop tonal atmospheric depth: subtle same-hue sweep on dark surfaces, crisp solid accent
    let (mut pill_stops, mut surf_stops, mut raised_lch, border_lch, mut text_lch, mut acc_lch) =
        if is_mono {
            let pill_l = clamp(0.075 + 0.050 * mean_l, 0.075, 0.125);
            let p_stops = vec![
                (pill_l, 0.0, 0.0),
                (pill_l + 0.022, 0.0, 0.0),
                (pill_l + 0.044, 0.0, 0.0),
            ];
            let surf_l = pill_l + 0.048;
            let s_stops = vec![
                (surf_l, 0.0, 0.0),
                (surf_l + 0.022, 0.0, 0.0),
                (surf_l + 0.044, 0.0, 0.0),
            ];
            let r_lch = ((s_stops[2].0 + 0.048).min(0.32), 0.0, 0.0);
            let a_lch = (if mean_l > 0.5 { 0.92 } else { 0.90 }, 0.0, 0.0);
            (
                p_stops,
                s_stops,
                r_lch,
                (0.86, 0.0, 0.0),
                (0.975, 0.0, 0.0),
                a_lch,
            )
        } else {
            let h_s1 = if sh_cap_c > 0.015 {
                lerp_hue_deg(base_h, sh_h, 0.45)
            } else {
                base_h
            };
            let h_s2 = clamp_hue_step(h_s1, if md_cap_c > 0.015 { md_h } else { base_h }, 3.0, 10.0);
            let h_s_mid = lerp_hue_deg(h_s1, h_s2, 0.50);

            let h_f1 = base_h;
            let h_f2 = clamp_hue_step(h_f1, if md_cap_c > 0.015 { md_h } else { a1_h }, 4.0, 12.0);
            let h_f_mid = lerp_hue_deg(h_f1, h_f2, 0.50);

            let pill_l = clamp(0.085 + 0.055 * mean_l, 0.085, 0.140);
            let pill_cap_c = clamp(sh_cap_c.max(base_cap_c) * 0.20, 0.010, 0.026);
            let p_stops = vec![
                (pill_l, pill_cap_c, h_s1),
                (pill_l + 0.022, clamp(pill_cap_c * 1.04, 0.010, 0.028), h_s_mid),
                (pill_l + 0.044, clamp(pill_cap_c * 1.08, 0.012, 0.030), h_s2),
            ];

            let surf_l = pill_l + 0.048;
            let surf_cap_c = clamp(md_cap_c.max(base_cap_c) * 0.24, 0.014, 0.032);
            let s_stops = vec![
                (surf_l, surf_cap_c, h_f1),
                (surf_l + 0.022, clamp(surf_cap_c * 1.04, 0.014, 0.034), h_f_mid),
                (surf_l + 0.044, clamp(surf_cap_c * 1.08, 0.016, 0.036), h_f2),
            ];

            let raised_l = (s_stops[2].0 + 0.048).min(0.32);
            let r_lch = (raised_l, clamp(surf_cap_c * 1.12, 0.018, 0.040), h_f_mid);
            let b_lch = (
                0.86,
                clamp(base_cap_c * 0.28, 0.016, 0.040),
                lerp_hue_deg(h_f1, a1_h, 0.30),
            );
            let t_lch = (0.970, 0.006, h_f1);

            let target_acc_c = if a1_cap_c >= 0.040 {
                clamp(a1_cap_c * 0.96, 0.075, 0.155)
            } else {
                a1_cap_c.max(0.045)
            };
            let target_acc_l = clamp(a1_l.max(0.70), 0.70, 0.82);
            let a_lch = (target_acc_l, target_acc_c, a1_h);

            (p_stops, s_stops, r_lch, b_lch, t_lch, a_lch)
        };

    let mut dark_rgbs: Vec<Rgb> = pill_stops
        .iter()
        .chain(surf_stops.iter())
        .map(|&(l, c, h)| oklch_to_srgb_gamut(l, c, h))
        .collect();
    text_lch = ensure_contrast(text_lch, &dark_rgbs, 12.5, true);
    let text_rgb = oklch_to_srgb_gamut(text_lch.0, text_lch.1, text_lch.2);

    for group in [&mut pill_stops, &mut surf_stops] {
        for item in group.iter_mut() {
            let (mut l, c, h) = *item;
            while wcag_contrast(text_rgb, oklch_to_srgb_gamut(l, c, h)) < 12.5 && l > 0.06 {
                l -= 0.008;
            }
            *item = (l, c, h);
        }
        for i in 1..group.len() {
            if group[i].0 < group[i - 1].0 + 0.016 {
                group[i].0 = group[i - 1].0 + 0.016;
            }
        }
    }

    if surf_stops[0].0 < pill_stops[0].0 + 0.036 {
        let shift = (pill_stops[0].0 + 0.036) - surf_stops[0].0;
        for s in &mut surf_stops {
            s.0 += shift;
        }
    }
    if raised_lch.0 < surf_stops[2].0 + 0.042 {
        raised_lch.0 = (surf_stops[2].0 + 0.042).min(0.34);
    }

    dark_rgbs = pill_stops
        .iter()
        .chain(surf_stops.iter())
        .map(|&(l, c, h)| oklch_to_srgb_gamut(l, c, h))
        .collect();
    acc_lch = ensure_contrast(acc_lch, &dark_rgbs, 6.0, true);
    let (adj_acc, _) = pick_accent_fg(&[acc_lch], base_h, is_mono, 7.0);
    acc_lch = ensure_contrast(adj_acc[0], &dark_rgbs, 6.0, true);
    let (_, accent_fg_hex) = pick_accent_fg(&[acc_lch], base_h, is_mono, 7.0);

    let p1 = srgb_to_hex(oklch_to_srgb_gamut(pill_stops[0].0, pill_stops[0].1, pill_stops[0].2));
    let pm = srgb_to_hex(oklch_to_srgb_gamut(pill_stops[1].0, pill_stops[1].1, pill_stops[1].2));
    let p2 = srgb_to_hex(oklch_to_srgb_gamut(pill_stops[2].0, pill_stops[2].1, pill_stops[2].2));
    let s1 = srgb_to_hex(oklch_to_srgb_gamut(surf_stops[0].0, surf_stops[0].1, surf_stops[0].2));
    let sm = srgb_to_hex(oklch_to_srgb_gamut(surf_stops[1].0, surf_stops[1].1, surf_stops[1].2));
    let s2 = srgb_to_hex(oklch_to_srgb_gamut(surf_stops[2].0, surf_stops[2].1, surf_stops[2].2));
    let raised_hex = srgb_to_hex(oklch_to_srgb_gamut(raised_lch.0, raised_lch.1, raised_lch.2));
    let border_hex = srgb_to_hex(oklch_to_srgb_gamut(border_lch.0, border_lch.1, border_lch.2));
    let text_hex = srgb_to_hex(text_rgb);
    let acc_hex = srgb_to_hex(oklch_to_srgb_gamut(acc_lch.0, acc_lch.1, acc_lch.2));
    let acc_deep_hex = srgb_to_hex(oklch_to_srgb_gamut(
        clamp(acc_lch.0 - 0.10, 0.45, 0.85),
        acc_lch.1 * 0.90,
        acc_lch.2,
    ));
    let acc_soft_hex = srgb_to_hex(oklch_to_srgb_gamut(
        clamp(acc_lch.0 + 0.08, 0.65, 0.92),
        acc_lch.1 * 0.72,
        acc_lch.2,
    ));

    let refined_12 = vec![
        p1.clone(),
        pm.clone(),
        p2.clone(),
        s1.clone(),
        sm.clone(),
        s2.clone(),
        raised_hex.clone(),
        border_hex.clone(),
        acc_deep_hex,
        acc_hex.clone(),
        acc_soft_hex,
        text_hex.clone(),
    ];

    AnalyzeResponse {
        ok: true,
        mode: "Gradient",
        monochrome: is_mono,
        extracted_colors: extracted,
        refined_palette: refined_12,
        palette: Palette {
            pill_bg: p1,
            pill_bg_mid: pm,
            pill_bg2: p2,
            surface_bg: s1,
            surface_bg_mid: sm,
            surface_bg2: s2,
            surface_raised: raised_hex,
            text: text_hex,
            border_color: border_hex,
            accent: acc_hex.clone(),
            accent_mid: acc_hex.clone(),
            accent2: acc_hex,
            accent_fg: accent_fg_hex,
            gradient_angle: angle,
            shell_gradient_enabled: true,
            surface_gradient_enabled: true,
            accent_gradient_enabled: false,
            card_alpha: if is_mono { 0.09 } else { 0.10 },
            hover_alpha: if is_mono { 0.15 } else { 0.17 },
            border_alpha: if is_mono { 0.18 } else { 0.20 },
        },
    }
}

fn analyze_pixels(w: u32, h: u32, pixels: &[[u8; 3]], mode: &str) -> AnalyzeResponse {
    let is_gradient = mode.trim().eq_ignore_ascii_case("gradient");
    let angle = compute_gradient_angle(w, h, pixels);
    let (points, stats) = bin_image_oklab(pixels);
    let k = if is_gradient { 12 } else { 5 };
    let clusters = weighted_kmeans_oklab(&points, k, 18);
    if is_gradient {
        build_gradient_palette(&clusters, &stats, angle)
    } else {
        build_solid_palette(&clusters, &stats, angle)
    }
}

pub(crate) fn expand_tilde(raw: &str) -> PathBuf {
    if let Some(rest) = raw.strip_prefix("~/") {
        home_dir().join(rest)
    } else if raw == "~" {
        home_dir()
    } else {
        PathBuf::from(raw)
    }
}

pub fn run(args: &[String]) -> i32 {
    let mut image_arg: Option<String> = None;
    let mut mode = "solid".to_string();
    let mut i = 0;

    while i < args.len() {
        let a = args[i].as_str();
        if a == "--mode" {
            if i + 1 >= args.len() {
                eprintln!("paithosh wallpaper-color: --mode requires a value");
                return 2;
            }
            mode = args[i + 1].clone();
            i += 2;
        } else if let Some(val) = a.strip_prefix("--mode=") {
            mode = val.to_string();
            i += 1;
        } else if a.starts_with('-') {
            eprintln!("paithosh wallpaper-color: unknown option '{a}'");
            return 2;
        } else if image_arg.is_none() {
            image_arg = Some(args[i].clone());
            i += 1;
        } else {
            eprintln!("paithosh wallpaper-color: unexpected argument '{a}'");
            return 2;
        }
    }

    if !matches!(mode.as_str(), "solid" | "gradient" | "Solid" | "Gradient") {
        eprintln!("paithosh wallpaper-color: invalid mode '{mode}'");
        return 2;
    }

    let Some(raw_path) = image_arg else {
        eprintln!("Usage: paithosh wallpaper-color <image> [--mode solid|gradient]");
        return 2;
    };

    let p = expand_tilde(&raw_path);
    if !p.is_file() {
        println!(
            "{}",
            serde_json::json!({ "ok": false, "error": format!("Wallpaper image not found: {}", p.display()) })
        );
        return 1;
    }

    match load_and_resize_pixels(&p, 96) {
        Ok((w, h, pixels)) => {
            let res = analyze_pixels(w, h, &pixels, &mode);
            println!("{}", serde_json::to_string(&res).unwrap());
            0
        }
        Err(err) => {
            println!("{}", serde_json::json!({ "ok": false, "error": err }));
            1
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn oklab_oklch_roundtrip_and_wcag() {
        let (l, a, b) = rgb_to_oklab(0.0, 122.0 / 255.0, 1.0);
        let (ll, c, h) = oklab_to_oklch(l, a, b);
        let rgb = oklch_to_srgb_gamut(ll, c, h);
        assert_eq!(srgb_to_hex(rgb), "#007aff");
        assert!(wcag_contrast((1.0, 1.0, 1.0), (0.0, 0.0, 0.0)) > 20.9);
    }

    #[test]
    fn uniform_and_monochrome_meet_wcag_and_counts() {
        let red_pixels = vec![[0xb8u8, 0x32, 0x32]; 32 * 32];
        let solid = analyze_pixels(32, 32, &red_pixels, "Solid");
        let grad = analyze_pixels(32, 32, &red_pixels, "Gradient");
        assert!((3..=5).contains(&solid.extracted_colors.len()));
        assert!((10..=12).contains(&grad.extracted_colors.len()));
        assert!((10..=12).contains(&grad.refined_palette.len()));
        assert!(!grad.palette.accent_gradient_enabled);
        assert_eq!(grad.palette.accent, grad.palette.accent2);
        assert!(
            wcag_contrast(hex_to_rgb(&solid.palette.text), hex_to_rgb(&solid.palette.pill_bg))
                >= 12.5
        );
        assert!(
            wcag_contrast(hex_to_rgb(&grad.palette.text), hex_to_rgb(&grad.palette.surface_bg2))
                >= 12.5
        );
        assert!(
            wcag_contrast(hex_to_rgb(&grad.palette.accent), hex_to_rgb(&grad.palette.surface_bg2))
                >= 6.0
        );
        assert!(
            wcag_contrast(hex_to_rgb(&grad.palette.accent_fg), hex_to_rgb(&grad.palette.accent))
                >= 7.0
        );

        let mono_pixels = vec![[128u8, 128, 128]; 32 * 32];
        let mono = analyze_pixels(32, 32, &mono_pixels, "Solid");
        assert!(mono.monochrome);

        let mono_grad = analyze_pixels(32, 32, &mono_pixels, "Gradient");
        assert!(mono_grad.monochrome);
        assert!((10..=12).contains(&mono_grad.extracted_colors.len()));

        assert_eq!(hex_to_rgb(""), (0.0, 0.0, 0.0));
        assert_eq!(hex_to_rgb("#abc"), (0.0, 0.0, 0.0));
        assert_eq!(hex_to_rgb("#ééé"), (0.0, 0.0, 0.0));
    }

    #[test]
    fn warm_sunset_with_blue_corner_keeps_warm_accent() {
        // 72% warm sunset peach/rose + 28% darker blue twilight sky corner
        let mut pixels = Vec::with_capacity(32 * 32);
        for y in 0..32 {
            for x in 0..32 {
                if x >= 22 && y < 28 {
                    pixels.push([0x4cu8, 0x58, 0x80]); // twilight blue corner
                } else {
                    pixels.push([0xd8u8, 0xb0, 0xa2]); // warm sunset peach-rose
                }
            }
        }
        let grad = analyze_pixels(32, 32, &pixels, "Gradient");
        let (l, a, b) = {
            let rgb = hex_to_rgb(&grad.palette.accent);
            rgb_to_oklab(rgb.0, rgb.1, rgb.2)
        };
        let (_, _, acc_h) = oklab_to_oklch(l, a, b);
        assert!(
            !(195.0..=290.0).contains(&acc_h),
            "Warm sunset wallpaper should not collapse to blue accent, got {} (h={acc_h:.1})",
            grad.palette.accent
        );
    }
}
