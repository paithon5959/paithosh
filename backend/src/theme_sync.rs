use std::env;
use std::fs::{self, File};
use std::io;
use std::os::unix::io::AsRawFd;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

use serde_json::Value;

use crate::util::{
    atomic_write_text, config_home, data_home, force_atomic_write_text, home_dir, json_f64,
    py_round, sha1_hex, which,
};

struct Tokens {
    is_dark: bool,
    pill_bg: String,
    surface_bg: String,
    surface_raised: String,
    surface_alt: String,
    surface_disabled: String,
    backdrop_bg: String,
    text: String,
    text_sub: String,
    text_muted: String,
    text_disabled: String,
    border_base: String,
    border_solid: String,
    #[allow(dead_code)]
    border_strong: String,
    #[allow(dead_code)]
    border_alpha: f64,
    border_rgba: String,
    #[allow(dead_code)]
    card_solid: String,
    card_rgba: String,
    #[allow(dead_code)]
    hover_solid: String,
    shade_rgba: String,
    shade_soft_rgba: String,
    bevel_light: String,
    bevel_midlight: String,
    bevel_mid: String,
    bevel_dark: String,
    accent: String,
    accent_fg: String,
    accent_hover: String,
    accent_inactive: String,
    selection_alt: String,
    accent_standalone: String,
    accent2_standalone: String,
    ok: String,
    ok_fg: String,
    ok_standalone: String,
    #[allow(dead_code)]
    info: String,
    warn: String,
    warn_fg: String,
    warn_standalone: String,
    danger: String,
    danger_fg: String,
    danger_standalone: String,
    gnome_accent: &'static str,
}

fn preset_payload(name: &str) -> Value {
    match name {
        "Nord Frost" => serde_json::json!({
            "pillBg": "#1a1f29", "surfaceBg": "#212734", "surfaceRaised": "#293040",
            "text": "#eceff4", "accent": "#88c0d0", "accent2": "#81a1c1", "accentFg": "#141a24",
            "borderColor": "#eceff4", "borderAlpha": 0.18, "cardAlpha": 0.09, "hoverAlpha": 0.15
        }),
        "Mica Monochrome" => serde_json::json!({
            "pillBg": "#141416", "surfaceBg": "#1b1b1e", "surfaceRaised": "#232327",
            "text": "#f2f2f4", "accent": "#d4d4d8", "accent2": "#d4d4d8", "accentFg": "#111113",
            "borderColor": "#f2f2f4", "borderAlpha": 0.16, "cardAlpha": 0.09, "hoverAlpha": 0.15
        }),
        "Catppuccin Mocha" => serde_json::json!({
            "pillBg": "#1e1e2e", "surfaceBg": "#181825", "surfaceRaised": "#313244",
            "text": "#cdd6f4", "accent": "#cba6f7", "accent2": "#89b4fa", "accentFg": "#11111b",
            "borderColor": "#cdd6f4", "borderAlpha": 0.18, "cardAlpha": 0.09, "hoverAlpha": 0.15
        }),
        "Mica Dark" => serde_json::json!({
            "pillBg": "#121418", "surfaceBg": "#161920", "surfaceRaised": "#1d212a",
            "text": "#eef2f9", "accent": "#a8c7fa", "accent2": "#a8c7fa", "accentFg": "#0b1220",
            "borderColor": "#eef2f9", "borderAlpha": 0.16, "cardAlpha": 0.09, "hoverAlpha": 0.15
        }),
        "Adaptive" => serde_json::json!({
            "pillBg": "#0d1216", "surfaceBg": "#10161c", "surfaceRaised": "#161e26",
            "text": "#edf6f5", "accent": "#80cbc4", "accent2": "#4db6ac", "accentFg": "#071a18",
            "borderColor": "#edf6f5", "borderAlpha": 0.16, "cardAlpha": 0.09, "hoverAlpha": 0.15
        }),
        _ => serde_json::json!({
            "pillBg": "#000000", "surfaceBg": "#0b0b0c", "surfaceRaised": "#101012",
            "text": "#ffffff", "accent": "#ffffff", "accent2": "#ffffff", "accentFg": "#000000",
            "borderColor": "#ffffff", "borderAlpha": 0.14, "cardAlpha": 0.08, "hoverAlpha": 0.14
        }),
    }
}

pub(crate) fn norm_hex(val: Option<&Value>, fallback: &str) -> String {
    let raw = match val {
        None | Some(Value::Null) => "",
        Some(Value::String(s)) => s.trim(),
        _ => return fallback.to_string(),
    };
    let s = raw.strip_prefix('#').unwrap_or(raw);
    if (s.len() == 6 || s.len() == 8) && s.bytes().all(|b| b.is_ascii_hexdigit()) {
        format!("#{}", s[..6].to_ascii_lowercase())
    } else {
        fallback.to_string()
    }
}

fn hex_to_rgb(hx: &str) -> (u8, u8, u8) {
    let s = hx.trim().trim_start_matches('#');
    if !s.is_ascii() || s.len() < 6 {
        return (0, 0, 0);
    }
    let r = u8::from_str_radix(&s[0..2], 16).unwrap_or(0);
    let g = u8::from_str_radix(&s[2..4], 16).unwrap_or(0);
    let b = u8::from_str_radix(&s[4..6], 16).unwrap_or(0);
    (r, g, b)
}

fn rgb_to_hex(r: f64, g: f64, b: f64) -> String {
    let ri = py_round(r.clamp(0.0, 255.0)) as u8;
    let gi = py_round(g.clamp(0.0, 255.0)) as u8;
    let bi = py_round(b.clamp(0.0, 255.0)) as u8;
    format!("#{ri:02x}{gi:02x}{bi:02x}")
}

fn hex_to_qargb(hx: &str, alpha: f64) -> String {
    let a = py_round(alpha.clamp(0.0, 1.0) * 255.0) as u8;
    format!("#{a:02x}{}", hx.trim_start_matches('#').to_ascii_lowercase())
}

fn hex_to_kde_rgb(hx: &str) -> String {
    let (r, g, b) = hex_to_rgb(hx);
    format!("{r},{g},{b}")
}

pub(crate) fn blend_hex(fg_hex: &str, bg_hex: &str, alpha: f64) -> String {
    let a = alpha.clamp(0.0, 1.0);
    let (r1, g1, b1) = hex_to_rgb(fg_hex);
    let (r2, g2, b2) = hex_to_rgb(bg_hex);
    rgb_to_hex(
        f64::from(r1) * a + f64::from(r2) * (1.0 - a),
        f64::from(g1) * a + f64::from(g2) * (1.0 - a),
        f64::from(b1) * a + f64::from(b2) * (1.0 - a),
    )
}

fn srgb_lin(u: u8) -> f64 {
    let c = (f64::from(u) / 255.0).clamp(0.0, 1.0);
    if c <= 0.04045 {
        c / 12.92
    } else {
        ((c + 0.055) / 1.055).powf(2.4)
    }
}

fn rel_luminance(hx: &str) -> f64 {
    let (r, g, b) = hex_to_rgb(hx);
    0.2126 * srgb_lin(r) + 0.7152 * srgb_lin(g) + 0.0722 * srgb_lin(b)
}

pub(crate) fn wcag_contrast(hx1: &str, hx2: &str) -> f64 {
    let y1 = rel_luminance(hx1);
    let y2 = rel_luminance(hx2);
    let (hi, lo) = if y1 >= y2 { (y1, y2) } else { (y2, y1) };
    (hi + 0.05) / (lo + 0.05)
}

pub(crate) fn ensure_contrast(fg: &str, bg: &str, toward: &str, min_ratio: f64) -> String {
    if wcag_contrast(fg, bg) >= min_ratio {
        return fg.to_string();
    }
    for step in 1..=20 {
        let cand = blend_hex(toward, fg, (step as f64) / 20.0);
        if wcag_contrast(&cand, bg) >= min_ratio {
            return cand;
        }
    }
    if wcag_contrast(toward, bg) > wcag_contrast(fg, bg) {
        toward.to_string()
    } else {
        fg.to_string()
    }
}

fn rgb_to_hsv(r: f64, g: f64, b: f64) -> (f64, f64, f64) {
    let maxc = r.max(g).max(b);
    let minc = r.min(g).min(b);
    let v = maxc;
    if (maxc - minc).abs() < f64::EPSILON {
        return (0.0, 0.0, v);
    }
    let s = (maxc - minc) / maxc;
    let rc = (maxc - r) / (maxc - minc);
    let gc = (maxc - g) / (maxc - minc);
    let bc = (maxc - b) / (maxc - minc);
    let mut h = if (r - maxc).abs() < f64::EPSILON {
        bc - gc
    } else if (g - maxc).abs() < f64::EPSILON {
        2.0 + rc - bc
    } else {
        4.0 + gc - rc
    };
    h = (h / 6.0).rem_euclid(1.0);
    (h, s, v)
}

fn nearest_gnome_accent(hx: &str) -> &'static str {
    let (r, g, b) = hex_to_rgb(hx);
    let (h, s, _) = rgb_to_hsv(f64::from(r) / 255.0, f64::from(g) / 255.0, f64::from(b) / 255.0);
    if s < 0.14 {
        return "slate";
    }
    let deg = (h * 360.0).rem_euclid(360.0);
    if !(15.0..342.0).contains(&deg) {
        "red"
    } else if deg < 40.0 {
        "orange"
    } else if deg < 68.0 {
        "yellow"
    } else if deg < 155.0 {
        "green"
    } else if deg < 192.0 {
        "teal"
    } else if deg < 252.0 {
        "blue"
    } else if deg < 305.0 {
        "purple"
    } else {
        "pink"
    }
}

fn float_or_default(raw: &serde_json::Map<String, Value>, key: &str, default: f64) -> f64 {
    let v = json_f64(raw.get(key), default);
    if v == 0.0 { default } else { v }
}

fn build_tokens(raw: &serde_json::Map<String, Value>) -> Tokens {
    let pill = norm_hex(raw.get("pillBg"), "#000000");
    let surf = norm_hex(raw.get("surfaceBg"), "#0b0b0c");
    let raised = norm_hex(raw.get("surfaceRaised"), "#101012");
    let text = norm_hex(raw.get("text"), "#ffffff");
    let border_base = norm_hex(raw.get("borderColor"), &text);
    let accent = norm_hex(raw.get("accent"), "#ffffff");
    let accent2 = norm_hex(raw.get("accent2"), &accent);

    let raw_fg = norm_hex(raw.get("accentFg"), "");
    let accent_fg = if !raw_fg.is_empty() && wcag_contrast(&raw_fg, &accent) >= 4.5 {
        raw_fg
    } else if wcag_contrast("#000000", &accent) >= wcag_contrast("#ffffff", &accent) {
        "#000000".to_string()
    } else {
        "#ffffff".to_string()
    };

    let border_alpha = float_or_default(raw, "borderAlpha", 0.14).clamp(0.08, 0.60);
    let card_alpha = float_or_default(raw, "cardAlpha", 0.09).clamp(0.04, 0.30);
    let hover_alpha = float_or_default(raw, "hoverAlpha", 0.15).clamp(0.06, 0.35);

    let ok = norm_hex(raw.get("ok"), "#30d158");
    let info = norm_hex(raw.get("info"), "#0a84ff");
    let warn = norm_hex(raw.get("warn"), "#ff9f0a");
    let danger = norm_hex(raw.get("danger"), "#ff453a");
    let danger_text = norm_hex(raw.get("dangerText"), "#ff6961");

    let is_dark = rel_luminance(&surf) < 0.45;
    let backdrop_bg = blend_hex(&pill, &surf, 0.50);
    let surface_alt = blend_hex(&raised, &surf, 0.55);
    let surface_disabled = if is_dark {
        blend_hex(&surf, &pill, 0.40)
    } else {
        blend_hex(&pill, &surf, 0.25)
    };

    let text_sub = blend_hex(&text, &surf, 0.62);
    let text_muted = blend_hex(&text, &surf, 0.45);
    let text_disabled = blend_hex(&text, &surf, 0.36);

    let card_solid = blend_hex(&text, &surf, card_alpha);
    let hover_solid = blend_hex(&text, &surf, hover_alpha);
    let border_solid = blend_hex(&border_base, &surf, border_alpha.max(0.14));
    let border_strong = blend_hex(&border_base, &surf, (border_alpha.max(0.14) * 2.0).min(0.38));

    let bevel_light = blend_hex(&border_base, &raised, 0.24);
    let bevel_midlight = blend_hex(&border_base, &raised, 0.14);
    let bevel_mid = if is_dark {
        blend_hex(&pill, &raised, 0.45)
    } else {
        blend_hex("#000000", &raised, 0.10)
    };
    let bevel_dark = if is_dark {
        pill.clone()
    } else {
        blend_hex("#000000", &raised, 0.18)
    };

    let accent_standalone = ensure_contrast(&accent, &surf, &text, 4.5);
    let accent2_standalone = ensure_contrast(&accent2, &surf, &text, 4.5);
    let accent_hover = blend_hex(if is_dark { &text } else { "#000000" }, &accent, 0.12);
    let accent_inactive = blend_hex(&raised, &accent, 0.38);
    let selection_alt = blend_hex(&surf, &accent, 0.30);

    let pick_fg = |bg: &str| {
        if wcag_contrast("#000000", bg) >= wcag_contrast("#ffffff", bg) {
            "#000000".to_string()
        } else {
            "#ffffff".to_string()
        }
    };
    let ok_fg = pick_fg(&ok);
    let warn_fg = pick_fg(&warn);
    let danger_fg = pick_fg(&danger);

    let ok_standalone = ensure_contrast(&ok, &surf, &text, 4.5);
    let warn_standalone = ensure_contrast(&warn, &surf, &text, 4.5);
    let danger_standalone = ensure_contrast(if is_dark { &danger_text } else { &danger }, &surf, &text, 4.5);

    let (r_txt, g_txt, b_txt) = hex_to_rgb(&text);
    let (r_bdr, g_bdr, b_bdr) = hex_to_rgb(&border_base);

    Tokens {
        is_dark,
        pill_bg: pill,
        surface_bg: surf,
        surface_raised: raised,
        surface_alt,
        surface_disabled,
        backdrop_bg,
        text,
        text_sub,
        text_muted,
        text_disabled,
        border_base,
        border_solid,
        border_strong,
        border_alpha,
        border_rgba: format!("rgba({r_bdr}, {g_bdr}, {b_bdr}, {border_alpha:.3})"),
        card_solid,
        card_rgba: format!("rgba({r_txt}, {g_txt}, {b_txt}, {card_alpha:.3})"),
        hover_solid,
        shade_rgba: if is_dark {
            "rgba(0, 0, 0, 0.36)"
        } else {
            "rgba(0, 0, 0, 0.08)"
        }
        .to_string(),
        shade_soft_rgba: if is_dark {
            "rgba(0, 0, 0, 0.24)"
        } else {
            "rgba(0, 0, 0, 0.06)"
        }
        .to_string(),
        bevel_light,
        bevel_midlight,
        bevel_mid,
        bevel_dark,
        gnome_accent: nearest_gnome_accent(&accent),
        accent,
        accent_fg,
        accent_hover,
        accent_inactive,
        selection_alt,
        accent_standalone,
        accent2_standalone,
        ok,
        ok_fg,
        ok_standalone,
        info,
        warn,
        warn_fg,
        warn_standalone,
        danger,
        danger_fg,
        danger_standalone,
    }
}

fn split_lines_keepends(text: &str) -> Vec<String> {
    let mut out = Vec::new();
    let mut start = 0usize;
    let bytes = text.as_bytes();
    for (i, &b) in bytes.iter().enumerate() {
        if b == b'\n' {
            out.push(text[start..=i].to_string());
            start = i + 1;
        }
    }
    if start < text.len() {
        out.push(text[start..].to_string());
    }
    out
}

fn is_any_ini_section(line: &str) -> bool {
    let s = line.trim();
    s.len() > 2 && s.starts_with('[') && s.ends_with(']')
}

fn is_ini_section(line: &str, sec: &str) -> bool {
    let s = line.trim();
    let header = format!("[{sec}]");
    if let Some(rest) = s.strip_prefix(&header) {
        let tail = rest.trim_start();
        tail.is_empty() || tail.starts_with('#')
    } else {
        false
    }
}

fn update_ini_sections(
    path: &Path,
    section_updates: &[(&str, Vec<(&str, String)>)],
    default_if_missing: Option<&[(&str, Vec<(&str, String)>)]>,
    create_if_missing: bool,
    force_rewrite: bool,
) -> io::Result<bool> {
    let mut lines: Vec<String> = if !path.exists() {
        if !create_if_missing {
            return Ok(false);
        }
        Vec::new()
    } else {
        let raw = fs::read(path)?;
        let txt = String::from_utf8_lossy(&raw);
        split_lines_keepends(&txt)
    };

    let apply_section = |mut cur_lines: Vec<String>,
                         sec: &str,
                         updates: &[(&str, String)],
                         only_if_absent: bool|
     -> Vec<String> {
        let mut sec_start: Option<usize> = None;
        let mut sec_end = cur_lines.len();
        for (i, ln) in cur_lines.iter().enumerate() {
            let trimmed_ln = ln.trim_end_matches(['\r', '\n']);
            if sec_start.is_none() {
                if is_ini_section(trimmed_ln, sec) {
                    sec_start = Some(i);
                }
            } else if is_any_ini_section(trimmed_ln) {
                sec_end = i;
                break;
            }
        }

        if sec_start.is_none() {
            if let Some(last) = cur_lines.last_mut() {
                if !last.ends_with('\n') {
                    last.push('\n');
                }
                if !last.trim().is_empty() {
                    cur_lines.push("\n".to_string());
                }
            }
            cur_lines.push(format!("[{sec}]\n"));
            for (k, v) in updates {
                cur_lines.push(format!("{k}={v}\n"));
            }
            return cur_lines;
        }

        let start = sec_start.unwrap();
        // Ordered remaining map
        let mut remaining: Vec<(&str, String)> = updates.to_vec();

        for line in cur_lines.iter_mut().take(sec_end).skip(start + 1) {
            let stripped = line.trim();
            if stripped.is_empty() || stripped.starts_with('#') || stripped.starts_with(';') || !stripped.contains('=') {
                continue;
            }
            let (k_part, v_part) = stripped.split_once('=').unwrap();
            let key = k_part.trim();
            let val = v_part.trim();
            if let Some(pos) = remaining.iter().position(|(rk, _)| *rk == key) {
                let (_, new_v) = remaining.remove(pos);
                if !(only_if_absent && !val.is_empty()) {
                    *line = format!("{key}={new_v}\n");
                }
            }
        }

        if !remaining.is_empty() {
            let mut ins = sec_end;
            while ins > start + 1 && cur_lines[ins - 1].trim().is_empty() {
                ins -= 1;
            }
            if ins > 0 && !cur_lines[ins - 1].ends_with('\n') {
                cur_lines[ins - 1].push('\n');
            }
            for (k, v) in remaining {
                cur_lines.insert(ins, format!("{k}={v}\n"));
                ins += 1;
            }
        }

        cur_lines
    };

    if let Some(defs) = default_if_missing {
        for (sec, kvs) in defs {
            lines = apply_section(lines, sec, kvs, true);
        }
    }
    for (sec, updates) in section_updates {
        lines = apply_section(lines, sec, updates, false);
    }

    let new_txt = lines.concat();
    if force_rewrite {
        force_atomic_write_text(path, &new_txt)?;
        Ok(true)
    } else {
        atomic_write_text(path, &new_txt)
    }
}

fn gtk_define_colors(t: &Tokens) -> Vec<String> {
    vec![
        "/* Auto-generated by Paithosh Theme Sync \u{2014} do not edit manually */".to_string(),
        format!("@define-color accent_bg_color {};", t.accent),
        format!("@define-color accent_fg_color {};", t.accent_fg),
        format!("@define-color accent_color {};", t.accent_standalone),
        format!("@define-color window_bg_color {};", t.surface_bg),
        format!("@define-color window_fg_color {};", t.text),
        format!("@define-color view_bg_color {};", t.surface_bg),
        format!("@define-color view_fg_color {};", t.text),
        format!("@define-color headerbar_bg_color {};", t.pill_bg),
        format!("@define-color headerbar_fg_color {};", t.text),
        format!("@define-color headerbar_border_color {};", t.border_base),
        format!("@define-color headerbar_backdrop_color {};", t.backdrop_bg),
        format!("@define-color headerbar_shade_color {};", t.shade_rgba),
        format!("@define-color headerbar_darker_shade_color {};", t.shade_rgba),
        format!("@define-color sidebar_bg_color {};", t.pill_bg),
        format!("@define-color sidebar_fg_color {};", t.text),
        format!("@define-color sidebar_backdrop_color {};", t.backdrop_bg),
        format!("@define-color sidebar_border_color {};", t.border_rgba),
        format!("@define-color sidebar_shade_color {};", t.shade_soft_rgba),
        format!("@define-color secondary_sidebar_bg_color {};", t.surface_raised),
        format!("@define-color secondary_sidebar_fg_color {};", t.text),
        format!("@define-color secondary_sidebar_backdrop_color {};", t.surface_bg),
        format!("@define-color secondary_sidebar_border_color {};", t.border_rgba),
        format!("@define-color secondary_sidebar_shade_color {};", t.shade_soft_rgba),
        format!("@define-color card_bg_color {};", t.card_rgba),
        format!("@define-color card_fg_color {};", t.text),
        format!("@define-color card_shade_color {};", t.shade_soft_rgba),
        format!("@define-color dialog_bg_color {};", t.surface_raised),
        format!("@define-color dialog_fg_color {};", t.text),
        format!("@define-color popover_bg_color {};", t.surface_raised),
        format!("@define-color popover_fg_color {};", t.text),
        format!("@define-color popover_shade_color {};", t.shade_soft_rgba),
        format!("@define-color thumbnail_bg_color {};", t.surface_raised),
        format!("@define-color thumbnail_fg_color {};", t.text),
        format!("@define-color shade_color {};", t.shade_soft_rgba),
        format!("@define-color scrollbar_outline_color {};", t.border_rgba),
        format!("@define-color destructive_bg_color {};", t.danger),
        format!("@define-color destructive_fg_color {};", t.danger_fg),
        format!("@define-color destructive_color {};", t.danger_standalone),
        format!("@define-color success_bg_color {};", t.ok),
        format!("@define-color success_fg_color {};", t.ok_fg),
        format!("@define-color success_color {};", t.ok_standalone),
        format!("@define-color warning_bg_color {};", t.warn),
        format!("@define-color warning_fg_color {};", t.warn_fg),
        format!("@define-color warning_color {};", t.warn_standalone),
        format!("@define-color error_bg_color {};", t.danger),
        format!("@define-color error_fg_color {};", t.danger_fg),
        format!("@define-color error_color {};", t.danger_standalone),
        format!("@define-color theme_fg_color {};", t.text),
        format!("@define-color theme_text_color {};", t.text),
        format!("@define-color theme_bg_color {};", t.surface_bg),
        format!("@define-color theme_base_color {};", t.surface_bg),
        format!("@define-color theme_selected_bg_color {};", t.accent),
        format!("@define-color theme_selected_fg_color {};", t.accent_fg),
        format!("@define-color theme_unfocused_fg_color {};", t.text_sub),
        format!("@define-color theme_unfocused_text_color {};", t.text_sub),
        format!("@define-color theme_unfocused_bg_color {};", t.backdrop_bg),
        format!("@define-color theme_unfocused_base_color {};", t.surface_bg),
        format!("@define-color theme_unfocused_selected_bg_color {};", t.accent_inactive),
        format!("@define-color theme_unfocused_selected_fg_color {};", t.text),
        format!("@define-color insensitive_bg_color {};", t.surface_disabled),
        format!("@define-color insensitive_fg_color {};", t.text_disabled),
        format!("@define-color insensitive_base_color {};", t.surface_disabled),
        format!("@define-color borders {};", t.border_solid),
        format!("@define-color unfocused_borders {};", t.border_solid),
        format!("@define-color content_view_bg {};", t.surface_bg),
        format!("@define-color link_color {};", t.accent_standalone),
        format!("@define-color link_visited_color {};", t.accent2_standalone),
    ]
}

fn breeze_gtk_define_colors(t: &Tokens) -> Vec<String> {
    vec![
        format!("@define-color theme_fg_color_breeze {};", t.text),
        format!("@define-color theme_text_color_breeze {};", t.text),
        format!("@define-color theme_bg_color_breeze {};", t.surface_bg),
        format!("@define-color theme_base_color_breeze {};", t.surface_bg),
        format!("@define-color content_view_bg_breeze {};", t.surface_bg),
        format!("@define-color theme_selected_bg_color_breeze {};", t.accent),
        format!("@define-color theme_selected_fg_color_breeze {};", t.accent_fg),
        format!("@define-color theme_hovering_selected_bg_color_breeze {};", t.accent_hover),
        format!("@define-color theme_view_active_decoration_color_breeze {};", t.accent),
        format!("@define-color theme_view_hover_decoration_color_breeze {};", t.accent_hover),
        format!("@define-color theme_button_background_normal_breeze {};", t.surface_raised),
        format!("@define-color theme_button_background_backdrop_breeze {};", t.surface_raised),
        format!("@define-color theme_button_background_insensitive_breeze {};", t.surface_disabled),
        format!("@define-color theme_button_background_backdrop_insensitive_breeze {};", t.surface_disabled),
        format!("@define-color theme_button_foreground_normal_breeze {};", t.text),
        format!("@define-color theme_button_foreground_active_breeze {};", t.accent_fg),
        format!("@define-color theme_button_foreground_insensitive_breeze {};", t.text_disabled),
        format!("@define-color theme_button_decoration_focus_breeze {};", t.accent),
        format!("@define-color theme_button_decoration_hover_breeze {};", t.accent_hover),
        format!("@define-color theme_header_background_breeze {};", t.pill_bg),
        format!("@define-color theme_header_background_light_breeze {};", t.pill_bg),
        format!("@define-color theme_header_background_backdrop_breeze {};", t.backdrop_bg),
        format!("@define-color theme_header_foreground_breeze {};", t.text),
        format!("@define-color theme_header_foreground_backdrop_breeze {};", t.text_sub),
        format!("@define-color theme_titlebar_background_breeze {};", t.pill_bg),
        format!("@define-color theme_titlebar_background_light_breeze {};", t.pill_bg),
        format!("@define-color theme_titlebar_background_backdrop_breeze {};", t.backdrop_bg),
        format!("@define-color theme_titlebar_foreground_breeze {};", t.text),
        format!("@define-color theme_titlebar_foreground_backdrop_breeze {};", t.text_sub),
        format!("@define-color borders_breeze {};", t.border_solid),
        format!("@define-color insensitive_borders_breeze {};", t.border_solid),
        format!("@define-color insensitive_bg_color_breeze {};", t.surface_disabled),
        format!("@define-color insensitive_base_color_breeze {};", t.surface_disabled),
        format!("@define-color insensitive_fg_color_breeze {};", t.text_disabled),
        format!("@define-color insensitive_base_fg_color_breeze {};", t.text_disabled),
        format!("@define-color theme_unfocused_fg_color_breeze {};", t.text_sub),
        format!("@define-color theme_unfocused_text_color_breeze {};", t.text_sub),
        format!("@define-color theme_unfocused_bg_color_breeze {};", t.backdrop_bg),
        format!("@define-color theme_unfocused_base_color_breeze {};", t.surface_bg),
        format!("@define-color theme_unfocused_selected_bg_color_breeze {};", t.accent_inactive),
        format!("@define-color theme_unfocused_selected_fg_color_breeze {};", t.text),
        format!("@define-color tooltip_background_breeze {};", t.surface_raised),
        format!("@define-color tooltip_text_breeze {};", t.text),
        format!("@define-color link_color_breeze {};", t.accent_standalone),
        format!("@define-color link_visited_color_breeze {};", t.accent2_standalone),
        format!("@define-color success_color_breeze {};", t.ok_standalone),
        format!("@define-color warning_color_breeze {};", t.warn_standalone),
        format!("@define-color error_color_breeze {};", t.danger_standalone),
    ]
}

fn render_gtk3_css(t: &Tokens) -> String {
    let mut lines = gtk_define_colors(t);
    lines.extend(breeze_gtk_define_colors(t));
    lines.extend([
        String::new(),
        "button.suggested-action:not(.flat),".to_string(),
        "button.suggested-action:not(.flat):hover,".to_string(),
        "button.suggested-action:not(.flat):active,".to_string(),
        "button.suggested-action:not(.flat):checked {".to_string(),
        "  color: @accent_fg_color;".to_string(),
        "}".to_string(),
        "switch:checked > slider {".to_string(),
        "  background-color: @accent_fg_color;".to_string(),
        "}".to_string(),
    ]);
    format!("{}\n", lines.join("\n"))
}

fn render_gtk4_css(t: &Tokens) -> String {
    let mut lines = gtk_define_colors(t);
    lines.extend(breeze_gtk_define_colors(t));
    lines.extend([
        String::new(),
        ":root {".to_string(),
        format!("  --accent-bg-color: {};", t.accent),
        format!("  --accent-fg-color: {};", t.accent_fg),
        format!("  --accent-color: {};", t.accent_standalone),
        format!("  --window-bg-color: {};", t.surface_bg),
        format!("  --window-fg-color: {};", t.text),
        format!("  --view-bg-color: {};", t.surface_bg),
        format!("  --view-fg-color: {};", t.text),
        format!("  --headerbar-bg-color: {};", t.pill_bg),
        format!("  --headerbar-fg-color: {};", t.text),
        format!("  --headerbar-backdrop-color: {};", t.backdrop_bg),
        format!("  --headerbar-border-color: {};", t.border_base),
        format!("  --headerbar-shade-color: {};", t.shade_rgba),
        format!("  --headerbar-darker-shade-color: {};", t.shade_rgba),
        format!("  --sidebar-bg-color: {};", t.pill_bg),
        format!("  --sidebar-fg-color: {};", t.text),
        format!("  --sidebar-backdrop-color: {};", t.backdrop_bg),
        format!("  --sidebar-border-color: {};", t.border_rgba),
        format!("  --sidebar-shade-color: {};", t.shade_soft_rgba),
        format!("  --secondary-sidebar-bg-color: {};", t.surface_raised),
        format!("  --secondary-sidebar-fg-color: {};", t.text),
        format!("  --secondary-sidebar-backdrop-color: {};", t.surface_bg),
        format!("  --secondary-sidebar-border-color: {};", t.border_rgba),
        format!("  --secondary-sidebar-shade-color: {};", t.shade_soft_rgba),
        format!("  --card-bg-color: {};", t.card_rgba),
        format!("  --card-fg-color: {};", t.text),
        format!("  --card-shade-color: {};", t.shade_soft_rgba),
        format!("  --dialog-bg-color: {};", t.surface_raised),
        format!("  --dialog-fg-color: {};", t.text),
        format!("  --popover-bg-color: {};", t.surface_raised),
        format!("  --popover-fg-color: {};", t.text),
        format!("  --popover-shade-color: {};", t.shade_soft_rgba),
        format!("  --thumbnail-bg-color: {};", t.surface_raised),
        format!("  --thumbnail-fg-color: {};", t.text),
        format!("  --overview-bg-color: {};", t.pill_bg),
        format!("  --overview-fg-color: {};", t.text),
        format!("  --destructive-bg-color: {};", t.danger),
        format!("  --destructive-fg-color: {};", t.danger_fg),
        format!("  --destructive-color: {};", t.danger_standalone),
        format!("  --success-bg-color: {};", t.ok),
        format!("  --success-fg-color: {};", t.ok_fg),
        format!("  --success-color: {};", t.ok_standalone),
        format!("  --warning-bg-color: {};", t.warn),
        format!("  --warning-fg-color: {};", t.warn_fg),
        format!("  --warning-color: {};", t.warn_standalone),
        format!("  --error-bg-color: {};", t.danger),
        format!("  --error-fg-color: {};", t.danger_fg),
        format!("  --error-color: {};", t.danger_standalone),
        format!("  --shade-color: {};", t.shade_soft_rgba),
        format!("  --scrollbar-outline-color: {};", t.border_rgba),
        format!("  --border-color: {};", t.border_rgba),
        "}".to_string(),
        "switch:checked > slider {".to_string(),
        "  background-color: var(--accent-fg-color);".to_string(),
        "}".to_string(),
    ]);
    format!("{}\n", lines.join("\n"))
}

fn is_paithosh_css_import(line: &str) -> bool {
    let s = line.trim();
    let Some(rest) = s.strip_prefix("@import") else {
        return false;
    };
    if !rest.starts_with(char::is_whitespace) {
        return false;
    }
    let inner = rest.trim_start();
    let Some(inner) = inner.strip_suffix(';').map(str::trim_end) else {
        return false;
    };
    let arg = if let Some(u) = inner.strip_prefix("url(").and_then(|x| x.strip_suffix(')')) {
        u.trim()
    } else {
        inner
    };
    arg == "\"paithosh.css\"" || arg == "'paithosh.css'"
}

fn ensure_gtk_css_import(gtk_css_path: &Path) -> io::Result<()> {
    let existing = if gtk_css_path.exists() {
        String::from_utf8_lossy(&fs::read(gtk_css_path)?).into_owned()
    } else {
        String::new()
    };

    let mut cleaned_lines: Vec<String> = Vec::new();
    for ln in existing.lines() {
        let s = ln.trim();
        if s == "/* paithosh-theme-sync */" {
            continue;
        }
        if is_paithosh_css_import(s) {
            continue;
        }
        cleaned_lines.push(ln.to_string());
    }
    while matches!(cleaned_lines.last(), Some(l) if l.trim().is_empty()) {
        cleaned_lines.pop();
    }
    if !cleaned_lines.is_empty() {
        cleaned_lines.push(String::new());
    }
    cleaned_lines.push("/* paithosh-theme-sync */".to_string());
    cleaned_lines.push("@import url(\"paithosh.css\");".to_string());
    let _ = atomic_write_text(gtk_css_path, &format!("{}\n", cleaned_lines.join("\n")))?;
    Ok(())
}

fn resolve_adw_gtk3_theme(is_dark: bool, home_dir: &Path, data_home: &Path) -> String {
    let preferred = if is_dark {
        ["adw-gtk3-dark", "adw-gtk3"]
    } else {
        ["adw-gtk3", "adw-gtk3-dark"]
    };
    let bases = [
        data_home.join("themes"),
        home_dir.join(".themes"),
        PathBuf::from("/usr/local/share/themes"),
        PathBuf::from("/usr/share/themes"),
    ];
    for name in preferred {
        for base in &bases {
            if base.join(name).join("gtk-3.0").join("gtk.css").is_file() {
                return name.to_string();
            }
        }
    }
    String::new()
}

fn render_qt_scheme(t: &Tokens, include_accent_role: bool) -> String {
    #[allow(clippy::too_many_arguments)]
    let row = |win_txt: &str,
               btn: &str,
               txt: &str,
               btn_txt: &str,
               base: &str,
               win: &str,
               hi: &str,
               hi_txt: &str,
               link: &str,
               link_vis: &str,
               alt_base: &str,
               acc: &str| {
        let mut cols = vec![
            hex_to_qargb(win_txt, 1.0),
            hex_to_qargb(btn, 1.0),
            hex_to_qargb(&t.bevel_light, 1.0),
            hex_to_qargb(&t.bevel_midlight, 1.0),
            hex_to_qargb(&t.bevel_dark, 1.0),
            hex_to_qargb(&t.bevel_mid, 1.0),
            hex_to_qargb(txt, 1.0),
            hex_to_qargb(&t.text, 1.0),
            hex_to_qargb(btn_txt, 1.0),
            hex_to_qargb(base, 1.0),
            hex_to_qargb(win, 1.0),
            hex_to_qargb(&t.pill_bg, 1.0),
            hex_to_qargb(hi, 1.0),
            hex_to_qargb(hi_txt, 1.0),
            hex_to_qargb(link, 1.0),
            hex_to_qargb(link_vis, 1.0),
            hex_to_qargb(alt_base, 1.0),
            "#ff000000".to_string(),
            hex_to_qargb(&t.surface_raised, 1.0),
            hex_to_qargb(&t.text, 1.0),
            hex_to_qargb(&t.text_muted, 0.55),
        ];
        if include_accent_role {
            cols.push(hex_to_qargb(acc, 1.0));
        }
        cols.join(", ")
    };

    let active = row(
        &t.text,
        &t.surface_raised,
        &t.text,
        &t.text,
        &t.surface_bg,
        &t.surface_bg,
        &t.accent,
        &t.accent_fg,
        &t.accent_standalone,
        &t.accent2_standalone,
        &t.surface_alt,
        &t.accent,
    );
    let disabled = row(
        &t.text_disabled,
        &t.surface_disabled,
        &t.text_disabled,
        &t.text_disabled,
        &t.surface_disabled,
        &t.surface_disabled,
        &t.surface_raised,
        &t.text_disabled,
        &t.text_muted,
        &t.text_muted,
        &t.surface_disabled,
        &t.accent_inactive,
    );
    let inactive = row(
        &t.text_sub,
        &t.surface_raised,
        &t.text_sub,
        &t.text_sub,
        &t.surface_bg,
        &t.backdrop_bg,
        &t.accent_inactive,
        &t.text,
        &t.accent_standalone,
        &t.accent2_standalone,
        &t.surface_alt,
        &t.accent_inactive,
    );
    format!("[ColorScheme]\nactive_colors={active}\ndisabled_colors={disabled}\ninactive_colors={inactive}\n")
}

fn build_kde_color_sections(t: &Tokens) -> Vec<(&'static str, Vec<(&'static str, String)>)> {
    let c_pill = hex_to_kde_rgb(&t.pill_bg);
    let c_surf = hex_to_kde_rgb(&t.surface_bg);
    let c_raised = hex_to_kde_rgb(&t.surface_raised);
    let c_alt = hex_to_kde_rgb(&t.surface_alt);
    let c_back = hex_to_kde_rgb(&t.backdrop_bg);
    let c_txt = hex_to_kde_rgb(&t.text);
    let c_sub = hex_to_kde_rgb(&t.text_sub);
    let c_muted = hex_to_kde_rgb(&t.text_muted);
    let c_dis = hex_to_kde_rgb(&t.text_disabled);
    let c_acc = hex_to_kde_rgb(&t.accent);
    let c_acc_hov = hex_to_kde_rgb(&t.accent_hover);
    let c_acc_fg = hex_to_kde_rgb(&t.accent_fg);
    let c_acc_sa = hex_to_kde_rgb(&t.accent_standalone);
    let c_acc2_sa = hex_to_kde_rgb(&t.accent2_standalone);
    let c_sel_alt = hex_to_kde_rgb(&t.selection_alt);
    let c_ok = hex_to_kde_rgb(&t.ok_standalone);
    let c_warn = hex_to_kde_rgb(&t.warn_standalone);
    let c_err = hex_to_kde_rgb(&t.danger_standalone);
    let c_bdr = hex_to_kde_rgb(&t.border_solid);

    let palette_block = |bg_norm: &str, bg_alt: &str, fg_norm: &str, deco: &str| {
        vec![
            ("BackgroundAlternate", bg_alt.to_string()),
            ("BackgroundNormal", bg_norm.to_string()),
            ("DecorationFocus", deco.to_string()),
            ("DecorationHover", c_acc_hov.clone()),
            ("ForegroundActive", c_acc_sa.clone()),
            ("ForegroundInactive", c_muted.clone()),
            ("ForegroundLink", c_acc_sa.clone()),
            ("ForegroundNegative", c_err.clone()),
            ("ForegroundNeutral", c_warn.clone()),
            ("ForegroundNormal", fg_norm.to_string()),
            ("ForegroundPositive", c_ok.clone()),
            ("ForegroundVisited", c_acc2_sa.clone()),
        ]
    };

    vec![
        (
            "ColorEffects:Disabled",
            vec![
                ("ChangeSelectionColor", String::new()),
                ("Color", c_dis),
                ("ColorAmount", "0".to_string()),
                ("ColorEffect", "0".to_string()),
                ("ContrastAmount", "0.65".to_string()),
                ("ContrastEffect", "1".to_string()),
                ("Enable", String::new()),
                ("IntensityAmount", "0.1".to_string()),
                ("IntensityEffect", "2".to_string()),
            ],
        ),
        (
            "ColorEffects:Inactive",
            vec![
                ("ChangeSelectionColor", "true".to_string()),
                ("Color", c_sub.clone()),
                ("ColorAmount", "0.025".to_string()),
                ("ColorEffect", "2".to_string()),
                ("ContrastAmount", "0.1".to_string()),
                ("ContrastEffect", "2".to_string()),
                ("Enable", "false".to_string()),
                ("IntensityAmount", "0".to_string()),
                ("IntensityEffect", "0".to_string()),
            ],
        ),
        ("Colors:Button", palette_block(&c_raised, &c_alt, &c_txt, &c_acc)),
        ("Colors:Complementary", palette_block(&c_pill, &c_raised, &c_txt, &c_acc)),
        ("Colors:Header", palette_block(&c_pill, &c_raised, &c_txt, &c_acc)),
        ("Colors:Header][Inactive", palette_block(&c_back, &c_surf, &c_sub, &c_acc)),
        (
            "Colors:Selection",
            vec![
                ("BackgroundAlternate", c_sel_alt),
                ("BackgroundNormal", c_acc.clone()),
                ("DecorationFocus", c_acc.clone()),
                ("DecorationHover", c_acc_hov.clone()),
                ("ForegroundActive", c_acc_fg.clone()),
                ("ForegroundInactive", c_acc_fg.clone()),
                ("ForegroundLink", c_acc_fg.clone()),
                ("ForegroundNegative", c_err.clone()),
                ("ForegroundNeutral", c_warn.clone()),
                ("ForegroundNormal", c_acc_fg.clone()),
                ("ForegroundPositive", c_ok.clone()),
                ("ForegroundVisited", c_acc_fg),
            ],
        ),
        ("Colors:Tooltip", palette_block(&c_raised, &c_alt, &c_txt, &c_acc)),
        ("Colors:View", palette_block(&c_surf, &c_alt, &c_txt, &c_acc)),
        ("Colors:Window", palette_block(&c_surf, &c_raised, &c_txt, &c_acc)),
        (
            "WM",
            vec![
                ("activeBackground", c_pill),
                ("activeBlend", c_bdr.clone()),
                ("activeForeground", c_txt),
                ("inactiveBackground", c_back),
                ("inactiveBlend", c_bdr),
                ("inactiveForeground", c_muted),
            ],
        ),
    ]
}

fn render_kde_colorscheme_file(sections: &[(&str, Vec<(&str, String)>)]) -> String {
    let mut out: Vec<String> = Vec::new();
    out.push("[General]".to_string());
    out.push("Name=Paithosh".to_string());
    out.push("ColorScheme=Paithosh".to_string());
    out.push(String::new());
    for (sec, kv) in sections {
        out.push(format!("[{sec}]"));
        for (k, v) in kv {
            out.push(format!("{k}={v}"));
        }
        out.push(String::new());
    }
    out.join("\n")
}

fn has_qt_platformtheme_env(txt: &str) -> bool {
    let mut rest = txt;
    while let Some(pos) = rest.find("hl.env(") {
        let after = rest[pos + 7..].trim_start();
        let q1 = after.as_bytes().first().copied();
        if matches!(q1, Some(b'"' | b'\'')) {
            let k_rest = &after[1..];
            let end_q = q1.unwrap() as char;
            if let Some(after_key) = k_rest
                .strip_prefix("QT_QPA_PLATFORMTHEME")
                .and_then(|s| s.strip_prefix(end_q))
                .map(str::trim_start)
                .and_then(|s| s.strip_prefix(','))
                .map(str::trim_start)
                && let Some(q2) = after_key.chars().next()
                && (q2 == '"' || q2 == '\'')
                && let Some(close) = after_key[1..].find(q2)
                && after_key[1 + close + 1..].trim_start().starts_with(')')
            {
                return true;
            }
        }
        rest = &rest[pos + 7..];
    }
    false
}

fn sync_hypr_env_lua(config_home: &Path) {
    let env_path = config_home.join("hypr").join("config").join("env.lua");
    if !env_path.is_file() {
        return;
    }
    let lock_dir = env::var("XDG_RUNTIME_DIR")
        .ok()
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "/tmp".to_string());
    let uid = unsafe { libc::geteuid() };
    let lock_path = PathBuf::from(lock_dir).join(format!("paithosh-hypr-cfg-{uid}.lock"));
    let Ok(lf) = File::create(&lock_path) else {
        return;
    };
    unsafe {
        libc::flock(lf.as_raw_fd(), libc::LOCK_EX);
    }
    let txt = match fs::read(&env_path) {
        Ok(b) => String::from_utf8_lossy(&b).into_owned(),
        Err(_) => return,
    };
    if has_qt_platformtheme_env(&txt) {
        return;
    }
    let sep = if txt.is_empty() || txt.ends_with('\n') { "" } else { "\n" };
    let new_txt = format!("{txt}{sep}hl.env(\"QT_QPA_PLATFORMTHEME\", \"qt6ct\")\n");
    let _ = atomic_write_text(&env_path, &new_txt);
}

fn sync_live_session(t: &Tokens, gtk3_theme: &str) {
    if which("gsettings").is_some() {
        let scheme = if t.is_dark { "prefer-dark" } else { "prefer-light" };
        let _ = Command::new("gsettings")
            .args(["set", "org.gnome.desktop.interface", "color-scheme", scheme])
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
        if !gtk3_theme.is_empty() {
            let _ = Command::new("gsettings")
                .args(["set", "org.gnome.desktop.interface", "gtk-theme", gtk3_theme])
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status();
        }
        if let Ok(out) = Command::new("gsettings")
            .args(["list-keys", "org.gnome.desktop.interface"])
            .output()
            && out.status.success()
        {
            let text = String::from_utf8_lossy(&out.stdout);
            if text.lines().any(|l| l == "accent-color") {
                let _ = Command::new("gsettings")
                    .args(["set", "org.gnome.desktop.interface", "accent-color", t.gnome_accent])
                    .stdout(Stdio::null())
                    .stderr(Stdio::null())
                    .status();
            }
        }
    }

    if env::var("QT_QPA_PLATFORMTHEME").ok().as_deref() != Some("qt6ct") {
        if which("dbus-update-activation-environment").is_some() {
            let _ = Command::new("dbus-update-activation-environment")
                .args(["--systemd", "QT_QPA_PLATFORMTHEME=qt6ct"])
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status();
        }
        if which("systemctl").is_some() {
            let _ = Command::new("systemctl")
                .args(["--user", "set-environment", "QT_QPA_PLATFORMTHEME=qt6ct"])
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status();
        }
    }
}

fn file_contains_bytes(path: &Path, needle: &[u8]) -> bool {
    let Ok(buf) = fs::read(path) else {
        return false;
    };
    buf.windows(needle.len()).any(|w| w == needle)
}

fn qt6ct_supports_kcolorscheme() -> bool {
    let needle = b"isKColorScheme";
    let mut candidates: Vec<PathBuf> = Vec::new();
    if let Ok(entries) = fs::read_dir("/usr") {
        for e in entries.flatten() {
            let name = e.file_name().to_string_lossy().into_owned();
            if name.starts_with("lib") && e.path().is_dir() {
                let lib_dir = e.path();
                if let Ok(sub) = fs::read_dir(&lib_dir) {
                    for se in sub.flatten() {
                        let sname = se.file_name().to_string_lossy().into_owned();
                        if sname.starts_with("libqt6ct-common.so") {
                            candidates.push(se.path());
                        } else if se.path().is_dir() {
                            if let Ok(sub2) = fs::read_dir(se.path()) {
                                for se2 in sub2.flatten() {
                                    if se2.file_name().to_string_lossy().starts_with("libqt6ct-common.so") {
                                        candidates.push(se2.path());
                                    }
                                }
                            }
                            let p2 = se.path().join("qt6/plugins/platformthemes/libqt6ct.so");
                            if p2.exists() {
                                candidates.push(p2);
                            }
                        }
                    }
                }
                let p1 = lib_dir.join("qt6/plugins/platformthemes/libqt6ct.so");
                if p1.exists() {
                    candidates.push(p1);
                }
            }
        }
    }
    candidates.iter().any(|p| file_contains_bytes(p, needle))
}

fn write_cli_theme_cache(t: &Tokens) {
    let cache_dir = env::var_os("XDG_CACHE_HOME")
        .filter(|v| !v.is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| home_dir().join(".cache"))
        .join("paithosh");
    let payload = serde_json::json!({
        "accent": t.accent_standalone,
        "accent2": t.accent2_standalone,
        "text": t.text,
        "textSub": t.text_sub,
        "textMuted": t.text_muted,
        "border": t.border_solid,
        "pillBg": t.pill_bg,
        "surfaceBg": t.surface_bg,
        "isDark": t.is_dark,
    });
    if let Ok(raw) = serde_json::to_string_pretty(&payload) {
        let _ = atomic_write_text(&cache_dir.join("theme-colors.json"), &format!("{raw}\n"));
    }
}

fn apply_theme(raw_palette: &serde_json::Map<String, Value>, live: bool) {
    let home = home_dir();
    let cfg_home = config_home();
    let dat_home = data_home();

    let t = build_tokens(raw_palette);
    let prefer_dark = if t.is_dark { "true" } else { "false" };
    let gtk3_theme = resolve_adw_gtk3_theme(t.is_dark, &home, &dat_home);

    // 1. GTK4 / Libadwaita
    let gtk4_dir = cfg_home.join("gtk-4.0");
    let _ = atomic_write_text(&gtk4_dir.join("paithosh.css"), &render_gtk4_css(&t));
    let _ = ensure_gtk_css_import(&gtk4_dir.join("gtk.css"));
    let _ = update_ini_sections(
        &gtk4_dir.join("settings.ini"),
        &[(
            "Settings",
            vec![("gtk-application-prefer-dark-theme", prefer_dark.to_string())],
        )],
        None,
        true,
        false,
    );

    // 2. GTK3
    let gtk3_dir = cfg_home.join("gtk-3.0");
    let _ = atomic_write_text(&gtk3_dir.join("paithosh.css"), &render_gtk3_css(&t));
    let _ = ensure_gtk_css_import(&gtk3_dir.join("gtk.css"));
    let mut gtk3_ini = vec![("gtk-application-prefer-dark-theme", prefer_dark.to_string())];
    if !gtk3_theme.is_empty() {
        gtk3_ini.push(("gtk-theme-name", gtk3_theme.clone()));
    }
    let _ = update_ini_sections(
        &gtk3_dir.join("settings.ini"),
        &[("Settings", gtk3_ini)],
        None,
        true,
        false,
    );

    // 3. KDE Frameworks / Kirigami / Breeze (.colors + kdeglobals)
    let kde_sections = build_kde_color_sections(&t);
    let kde_scheme_txt = render_kde_colorscheme_file(&kde_sections);
    let kde_scheme_file = dat_home.join("color-schemes").join("Paithosh.colors");
    let kde_scheme_changed = atomic_write_text(&kde_scheme_file, &kde_scheme_txt).unwrap_or(false);

    let kde_hash = sha1_hex(kde_scheme_txt.as_bytes());

    let mut kde_updates = kde_sections;
    kde_updates.push((
        "General",
        vec![
            ("ColorScheme", "Paithosh".to_string()),
            ("ColorSchemeHash", kde_hash),
        ],
    ));
    let _ = update_ini_sections(&cfg_home.join("kdeglobals"), &kde_updates, None, true, false);

    // 4. Qt6 & Qt5 (qt6ct / qt5ct)
    let use_kcolorscheme_qt6 = qt6ct_supports_kcolorscheme();
    for (ver, include_accent) in [("qt6ct", true), ("qt5ct", false)] {
        let qdir = cfg_home.join(ver);
        let conf_scheme_path = qdir.join("colors").join("paithosh.conf");
        let conf_scheme_changed =
            atomic_write_text(&conf_scheme_path, &render_qt_scheme(&t, include_accent)).unwrap_or(false);

        let (active_scheme_path, any_scheme_changed) = if ver == "qt6ct" && use_kcolorscheme_qt6 {
            (&kde_scheme_file, kde_scheme_changed || conf_scheme_changed)
        } else {
            (&conf_scheme_path, conf_scheme_changed)
        };
        let defaults = [("Appearance", vec![("style", "Fusion".to_string())])];
        let updates = [(
            "Appearance",
            vec![
                ("color_scheme_path", active_scheme_path.to_string_lossy().into_owned()),
                ("custom_palette", "true".to_string()),
            ],
        )];
        let _ = update_ini_sections(
            &qdir.join(format!("{ver}.conf")),
            &updates,
            Some(&defaults),
            true,
            any_scheme_changed,
        );
    }

    // 5. Hyprland env.lua, CLI theme cache & live portals/gsettings
    write_cli_theme_cache(&t);
    sync_hypr_env_lua(&cfg_home);
    if live {
        sync_live_session(&t, &gtk3_theme);
    }
}

pub fn run(args: &[String]) -> i32 {
    let mut json_arg: Option<String> = None;
    let mut preset_arg: Option<String> = None;
    let mut no_live = false;

    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--json" if i + 1 < args.len() => {
                json_arg = Some(args[i + 1].clone());
                i += 2;
            }
            "--preset" if i + 1 < args.len() => {
                preset_arg = Some(args[i + 1].clone());
                i += 2;
            }
            "--no-live" => {
                no_live = true;
                i += 1;
            }
            _ => return 2,
        }
    }

    if json_arg.is_some() == preset_arg.is_some() {
        eprintln!("[paithosh-theme-sync] Specify exactly one of --json or --preset");
        return 2;
    }

    let val = if let Some(j) = json_arg {
        match serde_json::from_str::<Value>(&j) {
            Ok(v) if v.is_object() => v,
            Ok(_) => {
                eprintln!("[paithosh-theme-sync] Invalid --json payload: JSON payload must be an object");
                return 2;
            }
            Err(e) => {
                eprintln!("[paithosh-theme-sync] Invalid --json payload: {e}");
                return 2;
            }
        }
    } else {
        preset_payload(preset_arg.as_deref().unwrap_or("OLED Pure"))
    };

    apply_theme(val.as_object().unwrap(), !no_live);
    0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn palette_tokens_and_templates_generate_expected_outputs() {
        let val = preset_payload("Catppuccin Mocha");
        let t = build_tokens(val.as_object().unwrap());
        assert!(t.is_dark);
        assert_eq!(t.accent, "#cba6f7");
        assert!(wcag_contrast(&t.accent_fg, &t.accent) >= 4.5);

        let gtk3 = render_gtk3_css(&t);
        assert!(gtk3.contains("@define-color accent_bg_color #cba6f7;"));
        assert!(gtk3.contains("@define-color window_bg_color #181825;"));
        assert!(gtk3.contains("button.suggested-action"));

        let gtk4 = render_gtk4_css(&t);
        assert!(gtk4.contains("--accent-bg-color: #cba6f7;"));
        assert!(gtk4.contains("--border-color:"));

        let qt6 = render_qt_scheme(&t, true);
        assert!(qt6.starts_with("[ColorScheme]\nactive_colors="));
        let active_cols = qt6
            .lines()
            .find(|l| l.starts_with("active_colors="))
            .unwrap()
            .split(',')
            .count();
        assert_eq!(active_cols, 22);
        let qt5 = render_qt_scheme(&t, false);
        let qt5_cols = qt5
            .lines()
            .find(|l| l.starts_with("active_colors="))
            .unwrap()
            .split(',')
            .count();
        assert_eq!(qt5_cols, 21);

        let kde_sections = build_kde_color_sections(&t);
        let kde_txt = render_kde_colorscheme_file(&kde_sections);
        assert!(kde_txt.starts_with("[General]\nName=Paithosh\nColorScheme=Paithosh\n"));
        assert!(kde_txt.contains("[Colors:Header][Inactive]"));
        let hash = sha1_hex(kde_txt.as_bytes());
        assert_eq!(hash.len(), 40);
        assert!(hash.bytes().all(|b| b.is_ascii_hexdigit()));
        assert_eq!(hash, sha1_hex(kde_txt.as_bytes()));
    }

    #[test]
    fn ini_css_and_env_matchers_work_without_regex() {
        assert!(is_any_ini_section("  [Settings] "));
        assert!(!is_any_ini_section("[]"));
        assert!(is_ini_section("[Colors:Header][Inactive] # comment", "Colors:Header][Inactive"));
        assert!(!is_ini_section("[GeneralX]", "General"));

        assert!(is_paithosh_css_import(r#"@import url("paithosh.css");"#));
        assert!(is_paithosh_css_import(r#"@import 'paithosh.css';"#));
        assert!(!is_paithosh_css_import(r#"@import url("other.css");"#));
        assert!(!is_paithosh_css_import(r#"@importurl("paithosh.css");"#));

        assert!(has_qt_platformtheme_env(r#"hl.env("QT_QPA_PLATFORMTHEME", "qt6ct")"#));
        assert!(has_qt_platformtheme_env(r#"hl.env( 'QT_QPA_PLATFORMTHEME' , 'kde' )"#));
        assert!(!has_qt_platformtheme_env(r#"hl.env("XCURSOR_SIZE", "24")"#));
    }

    #[test]
    fn update_ini_sections_updates_and_inserts_cleanly() {
        let nanos = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let path = env::temp_dir().join(format!("paithosh-theme-sync-test-{nanos}.ini"));
        fs::write(&path, "[General]\nColorScheme=Old\nOther=1\n\n[Colors:Window]\nFoo=Bar\n").unwrap();
        let changed = update_ini_sections(
            &path,
            &[(
                "General",
                vec![
                    ("ColorScheme", "Paithosh".to_string()),
                    ("ColorSchemeHash", "deadbeef".to_string()),
                ],
            )],
            None,
            false,
            false,
        )
        .unwrap();
        assert!(changed);
        let text = fs::read_to_string(&path).unwrap();
        assert!(text.contains("ColorScheme=Paithosh\n"));
        assert!(text.contains("ColorSchemeHash=deadbeef\n"));
        assert!(text.contains("[Colors:Window]\nFoo=Bar\n"));
        let _ = fs::remove_file(&path);
    }
}
