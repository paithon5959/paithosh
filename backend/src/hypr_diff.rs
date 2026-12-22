use std::collections::{HashMap, HashSet};
use std::fs;
use std::path::Path;
use std::sync::OnceLock;

use regex::{Captures, Regex};
use serde::Serialize;
use sha2::{Digest, Sha256};

macro_rules! re {
    ($pat:expr) => {{
        static RE: OnceLock<Regex> = OnceLock::new();
        RE.get_or_init(|| Regex::new($pat).unwrap())
    }};
}

const KNOWN_BINDS_HEADERS: &[&str] = &[
    "-- Keybindings",
    "-- Keybindings (managed by Paithosh Settings)",
    "-- Core applications & window management",
    "-- Paithosh shell IPC",
    "-- Paithosh Dynamic Island & Shell IPC",
    "-- Focus movement",
    "-- Workspaces 1-10",
    "-- Screenshot (grim + slurp -> clipboard + status bar notification)",
    "-- Screenshot & Capture",
    "-- Capture & Record",
    "-- Screen Recording (wf-recorder toggle -> <=20MB clipboard, >20MB ~/Videos)",
    "-- Cycle workspaces",
    "-- Applications",
    "-- Window & Workspace Management",
    "-- Mouse drag & resize",
    "-- Media & brightness",
    "-- Playerctl",
    "-- Custom Commands & Media",
    "-- Custom Lua (preserved)",
];

const CURSOR_ENV_KEYS: &[&str] = &[
    "HYPRCURSOR_THEME",
    "HYPRCURSOR_SIZE",
    "XCURSOR_THEME",
    "XCURSOR_SIZE",
];

const MONITOR_MANAGED_KEYS: &[&str] = &["output", "mode", "position", "scale", "transform"];
const INPUT_STR_KEYS: &[&str] = &["kb_layout", "kb_variant", "kb_options", "accel_profile"];
const INPUT_NUM_KEYS: &[&str] = &["repeat_delay", "repeat_rate", "sensitivity"];
const INPUT_TOUCHPAD_KEYS: &[&str] = &[
    "natural_scroll",
    "tap_to_click",
    "disable_while_typing",
    "scroll_factor",
];
const MANAGED_COLOR_KEYS: &[&str] = &[
    "pill_bg",
    "surface_bg",
    "surface_raised",
    "text",
    "text_sub",
    "text_muted",
    "border_active_a",
    "border_active_b",
    "border_inactive",
];

#[derive(Clone, Debug)]
struct NormEntry {
    line_num: usize,
    norm: String,
    raw: String,
}

#[derive(Serialize)]
struct DiffLine {
    #[serde(rename = "type")]
    kind: &'static str,
    text: String,
    line: usize,
}

#[derive(Serialize)]
struct DiffResult {
    file: String,
    added: usize,
    deleted: usize,
    truncated: bool,
    lines: Vec<DiffLine>,
}

fn strip_lua_strings_and_comments(line: &str) -> String {
    let bytes = line.as_bytes();
    let n = bytes.len();
    let mut out = String::with_capacity(n);
    let mut in_q: Option<u8> = None;
    let mut esc = false;
    let mut i = 0;

    while i < n {
        let ch = bytes[i];
        if esc {
            esc = false;
            i += 1;
            continue;
        }
        if ch == b'\\' && in_q.is_some() {
            esc = true;
            i += 1;
            continue;
        }
        if let Some(q) = in_q {
            if ch == q {
                in_q = None;
            }
            i += 1;
            continue;
        }
        if ch == b'"' || ch == b'\'' {
            in_q = Some(ch);
            out.push(' ');
            i += 1;
            continue;
        }
        if ch == b'-' && i + 1 < n && bytes[i + 1] == b'-' {
            break;
        }
        // Advance UTF-8 char safely when outside quotes/comments
        let s = &line[i..];
        let c = s.chars().next().unwrap();
        out.push(c);
        i += c.len_utf8();
    }
    out
}

fn count_block_delta(line: &str) -> (isize, String) {
    let clean = strip_lua_strings_and_comments(line);
    let b = clean.as_bytes();
    let mut opens: isize = 0;
    let mut closes: isize = 0;
    let mut i = 0;
    while i < b.len() {
        if b[i].is_ascii_alphanumeric() || b[i] == b'_' {
            let start = i;
            while i < b.len() && (b[i].is_ascii_alphanumeric() || b[i] == b'_') {
                i += 1;
            }
            let prev_ok = start == 0 || (b[start - 1] != b'.' && b[start - 1] != b':');
            if prev_ok {
                match &clean[start..i] {
                    "if" | "do" | "function" | "repeat" => opens += 1,
                    "end" | "until" => closes += 1,
                    _ => {}
                }
            }
        } else {
            i += 1;
        }
    }
    (opens - closes, clean)
}

fn is_managed_bind_line(stripped: &str) -> bool {
    if !stripped.starts_with("hl.bind(") {
        return false;
    }
    let Some(start) = stripped.find('(') else {
        return false;
    };
    let bytes = stripped.as_bytes();
    let mut depth: isize = 0;
    let mut in_q: Option<u8> = None;
    let mut esc = false;
    let mut end: Option<usize> = None;

    for (idx, &ch) in bytes.iter().enumerate().skip(start) {
        if esc {
            esc = false;
            continue;
        }
        if ch == b'\\' && in_q.is_some() {
            esc = true;
            continue;
        }
        if let Some(q) = in_q {
            if ch == q {
                in_q = None;
            }
            continue;
        }
        if ch == b'"' || ch == b'\'' {
            in_q = Some(ch);
            continue;
        }
        if ch == b'(' {
            depth += 1;
        } else if ch == b')' {
            depth -= 1;
            if depth == 0 {
                end = Some(idx);
                break;
            }
        }
    }

    let Some(end_idx) = end else {
        return false;
    };
    let tail = stripped[end_idx + 1..].trim();
    if !tail.is_empty() && !tail.starts_with("--") {
        return false;
    }
    true
}

fn normalize_animations_line(line: &str, in_animations: &mut bool) -> String {
    let mut out = line.to_string();
    let s = line.trim();
    if re!(r"^animations\s*=\s*\{").is_match(s) {
        *in_animations = true;
    }
    if *in_animations {
        if re!(r"^enabled\s*=\s*(true|false)\s*,?(\s*--.*)?$").is_match(s) {
            out = re!(r"(enabled\s*=\s*)(true|false)")
                .replace(&out, |c: &Captures| format!("{}<SETTINGS:animations.enabled>", &c[1]))
                .into_owned();
        }
        if s.contains('}') {
            *in_animations = false;
        }
    }
    if out.contains("hl.curve(\"paithoshSpring\"") {
        out = re!(r#"hl\.curve\("paithoshSpring",\s*\{[^}]*\}\)"#)
            .replace(
                &out,
                regex::NoExpand(
                    r#"hl.curve("paithoshSpring", { type = "spring", mass = 1, stiffness = <SETTINGS:spring.stiffness>, damping = <SETTINGS:spring.damping> })"#,
                ),
            )
            .into_owned();
    }
    out
}

fn normalize_appearance_line(line: &str, section: &mut Option<&'static str>) -> String {
    let s = line.trim();
    if re!(r"^shadow\s*=\s*\{").is_match(s) {
        *section = Some("shadow");
    } else if re!(r"^blur\s*=\s*\{").is_match(s) {
        *section = Some("blur");
    } else if re!(r"^cursor\s*=\s*\{").is_match(s) {
        *section = Some("cursor");
    }

    let mut out = line.to_string();
    match *section {
        Some("shadow") => {
            out = re!(r"(enabled\s*=\s*)(true|false)")
                .replace(&out, |c: &Captures| format!("{}<SETTINGS:shadow.enabled>", &c[1]))
                .into_owned();
            if s.contains('}') {
                *section = None;
            }
            return out;
        }
        Some("blur") => {
            out = re!(r"(enabled\s*=\s*)(true|false)")
                .replace(&out, |c: &Captures| format!("{}<SETTINGS:blur.enabled>", &c[1]))
                .into_owned();
            out = re!(r"(size\s*=\s*)\d+")
                .replace(&out, |c: &Captures| format!("{}<SETTINGS:blur.size>", &c[1]))
                .into_owned();
            out = re!(r"(passes\s*=\s*)\d+")
                .replace(&out, |c: &Captures| format!("{}<SETTINGS:blur.passes>", &c[1]))
                .into_owned();
            out = re!(r"(vibrancy\s*=\s*)[0-9.]+")
                .replace(&out, |c: &Captures| format!("{}<SETTINGS:blur.vibrancy>", &c[1]))
                .into_owned();
            if s.contains('}') {
                *section = None;
            }
            return out;
        }
        Some("cursor") => {
            out = re!(r"(enable_hyprcursor\s*=\s*)(true|false)")
                .replace(&out, |c: &Captures| {
                    format!("{}<SETTINGS:cursor.enable_hyprcursor>", &c[1])
                })
                .into_owned();
            out = re!(r"(sync_gsettings_theme\s*=\s*)(true|false)")
                .replace(&out, |c: &Captures| {
                    format!("{}<SETTINGS:cursor.sync_gsettings_theme>", &c[1])
                })
                .into_owned();
            if s.contains('}') {
                *section = None;
            }
            return out;
        }
        _ => {}
    }

    out = re!(r"(\bgaps_in\s*=\s*)\d+")
        .replace(&out, |c: &Captures| format!("{}<SETTINGS:gaps_in>", &c[1]))
        .into_owned();
    out = re!(r"(\bgaps_out\s*=\s*)\d+")
        .replace(&out, |c: &Captures| format!("{}<SETTINGS:gaps_out>", &c[1]))
        .into_owned();
    out = re!(r"(\bborder_size\s*=\s*)\d+")
        .replace(&out, |c: &Captures| format!("{}<SETTINGS:border_size>", &c[1]))
        .into_owned();
    out = re!(r#"(\blayout\s*=\s*)"[^"]+""#)
        .replace(&out, |c: &Captures| format!("{}\"<SETTINGS:layout>\"", &c[1]))
        .into_owned();
    out = re!(r"(\brounding\s*=\s*)\d+")
        .replace(&out, |c: &Captures| format!("{}<SETTINGS:rounding>", &c[1]))
        .into_owned();
    out = re!(r"(\binactive_opacity\s*=\s*)[0-9.]+")
        .replace(&out, |c: &Captures| format!("{}<SETTINGS:inactive_opacity>", &c[1]))
        .into_owned();
    out = re!(r"(active_border\s*=\s*\{[^\n]*?\bangle\s*=\s*)\d+")
        .replace(&out, |c: &Captures| {
            format!("{}<SETTINGS:active_border.angle>", &c[1])
        })
        .into_owned();
    out
}

fn normalize_colors_line(line: &str) -> String {
    static RES: OnceLock<Vec<(&'static str, Regex)>> = OnceLock::new();
    let res = RES.get_or_init(|| {
        MANAGED_COLOR_KEYS
            .iter()
            .map(|&k| (k, Regex::new(&format!(r#"(\b{k}\s*=\s*)"[^"]*""#)).unwrap()))
            .collect()
    });
    for (key, re) in res {
        if re.is_match(line) {
            return re
                .replace(line, |c: &Captures| {
                    format!("{}\"<SETTINGS:colors.{key}>\"", &c[1])
                })
                .into_owned();
        }
    }
    line.to_string()
}

fn normalize_env_line(line: &str) -> String {
    static RES: OnceLock<Vec<(&'static str, Regex)>> = OnceLock::new();
    let res = RES.get_or_init(|| {
        CURSOR_ENV_KEYS
            .iter()
            .map(|&k| {
                (
                    k,
                    Regex::new(&format!(
                        r#"hl\.env\(\s*["']{}["']\s*,\s*["'][^"']*["']\s*\)"#,
                        regex::escape(k)
                    ))
                    .unwrap(),
                )
            })
            .collect()
    });
    for (key, re) in res {
        if re.is_match(line) {
            let rep = format!("hl.env(\"{key}\", \"<SETTINGS:env.{key}>\")");
            return re.replace(line, regex::NoExpand(&rep)).into_owned();
        }
    }
    line.to_string()
}

fn normalize_autostart_line(line: &str) -> String {
    if re!(r"hl\.exec_cmd\(.*qs\s+-p").is_match(line) {
        "<SETTINGS:autostart.qs>".to_string()
    } else {
        line.to_string()
    }
}

fn extract_monitors_non_managed(lines: &[&str]) -> Vec<NormEntry> {
    let start_re = Regex::new(r"^hl\.monitor\(\s*\{\s*$").unwrap();
    let end_re = Regex::new(r"^\}\s*\)\s*$").unwrap();
    let key_re = Regex::new(r"^([a-zA-Z_][a-zA-Z0-9_]*)\s*=").unwrap();

    let mut kept = Vec::new();
    let mut i = 0;
    let n = lines.len();
    while i < n {
        let raw = lines[i];
        let s = raw.trim();
        if start_re.is_match(s) {
            let mut j = i + 1;
            let mut closed = false;
            while j < n {
                if end_re.is_match(lines[j].trim()) {
                    closed = true;
                    break;
                }
                j += 1;
            }
            if closed {
                let mut all_managed = true;
                for &b_raw in &lines[i + 1..j] {
                    let bs = b_raw.trim();
                    if bs.is_empty() {
                        continue;
                    }
                    if let Some(cap) = key_re.captures(bs) {
                        if !MONITOR_MANAGED_KEYS.contains(&&cap[1]) {
                            all_managed = false;
                            break;
                        }
                    } else {
                        all_managed = false;
                        break;
                    }
                }
                if all_managed {
                    i = j + 1;
                    continue;
                }
            }
        }
        if s.is_empty() {
            i += 1;
            continue;
        }
        kept.push(NormEntry {
            line_num: i + 1,
            norm: raw.to_string(),
            raw: raw.to_string(),
        });
        i += 1;
    }
    kept
}

fn extract_input_non_managed(lines: &[&str]) -> Vec<NormEntry> {
    let re_input = Regex::new(r"\binput\s*=\s*\{").unwrap();
    let re_tp = Regex::new(r"\btouchpad\s*=\s*\{").unwrap();

    let mut kept: Vec<NormEntry> = Vec::new();
    let mut in_devices_block = false;
    let mut in_input = false;
    let mut in_touchpad = false;
    let mut input_depth: isize = 0;
    let mut touchpad_depth: isize = 0;

    for (i, &raw) in lines.iter().enumerate() {
        let s = raw.trim();
        if s == "-- paithosh:input-devices:start" {
            while let Some(last) = kept.last() {
                if last.norm.trim().is_empty() {
                    kept.pop();
                } else {
                    break;
                }
            }
            in_devices_block = true;
            continue;
        }
        if in_devices_block {
            if s == "-- paithosh:input-devices:end" {
                in_devices_block = false;
            }
            continue;
        }

        let clean = strip_lua_strings_and_comments(raw);
        if !in_input && re_input.is_match(&clean) {
            in_input = true;
            input_depth = 0;
        }
        if in_input && !in_touchpad && re_tp.is_match(&clean) {
            in_touchpad = true;
            touchpad_depth = 0;
        }

        let mut norm = raw.to_string();
        if in_touchpad {
            static TP_RES: OnceLock<Vec<(&'static str, Regex)>> = OnceLock::new();
            let res = TP_RES.get_or_init(|| {
                INPUT_TOUCHPAD_KEYS
                    .iter()
                    .map(|&k| (k, Regex::new(&format!(r"(\b{k}\s*=\s*)(true|false|-?[0-9]+(?:\.[0-9]+)?)")).unwrap()))
                    .collect()
            });
            for (key, re) in res {
                if re.is_match(&norm) {
                    norm = re
                        .replace(&norm, |c: &Captures| {
                            format!("{}<SETTINGS:input.touchpad.{key}>", &c[1])
                        })
                        .into_owned();
                    break;
                }
            }
        } else if in_input {
            static STR_RES: OnceLock<Vec<(&'static str, Regex)>> = OnceLock::new();
            let s_res = STR_RES.get_or_init(|| {
                INPUT_STR_KEYS
                    .iter()
                    .map(|&k| (k, Regex::new(&format!(r#"(\b{k}\s*=\s*)"[^"]*""#)).unwrap()))
                    .collect()
            });
            let mut matched = false;
            for (key, re) in s_res {
                if re.is_match(&norm) {
                    norm = re
                        .replace(&norm, |c: &Captures| {
                            format!("{}\"<SETTINGS:input.{key}>\"", &c[1])
                        })
                        .into_owned();
                    matched = true;
                    break;
                }
            }
            if !matched {
                static NUM_RES: OnceLock<Vec<(&'static str, Regex)>> = OnceLock::new();
                let n_res = NUM_RES.get_or_init(|| {
                    INPUT_NUM_KEYS
                        .iter()
                        .map(|&k| (k, Regex::new(&format!(r"(\b{k}\s*=\s*)-?[0-9]+(?:\.[0-9]+)?")).unwrap()))
                        .collect()
                });
                for (key, re) in n_res {
                    if re.is_match(&norm) {
                        norm = re
                            .replace(&norm, |c: &Captures| {
                                format!("{}<SETTINGS:input.{key}>", &c[1])
                            })
                            .into_owned();
                        break;
                    }
                }
            }
        }

        let opens = clean.bytes().filter(|&b| b == b'{').count() as isize;
        let closes = clean.bytes().filter(|&b| b == b'}').count() as isize;
        let delta_braces = opens - closes;
        if in_touchpad {
            touchpad_depth += delta_braces;
            if touchpad_depth <= 0 {
                in_touchpad = false;
            }
        }
        if in_input {
            input_depth += delta_braces;
            if input_depth <= 0 {
                in_input = false;
            }
        }

        kept.push(NormEntry {
            line_num: i + 1,
            norm,
            raw: raw.to_string(),
        });
    }
    kept
}

fn extract_binds_non_managed(lines: &[&str]) -> Vec<NormEntry> {
    let known: HashSet<&str> = KNOWN_BINDS_HEADERS.iter().copied().collect();
    let re_progs = Regex::new(r"^local\s+programs\s*=\s*require\(").unwrap();
    let re_paithosh = Regex::new(r"^local\s+(?:ok_p\s*,\s*)?paithosh\s*=").unwrap();
    let re_shell_dir = Regex::new(r"^local\s+shellDir\s*=").unwrap();
    let re_qs_ipc = Regex::new(r"^local\s+qsIpc\s*=").unwrap();
    let re_main_mod = Regex::new(r"^local\s+mainMod\s*=").unwrap();
    let re_shell_quote = Regex::new(r"^local\s+function\s+shellQuote\b").unwrap();
    let re_ws_for = Regex::new(r"^for\s+i\s*=\s*1\s*,\s*10\b.*\bdo\b").unwrap();

    let mut kept = Vec::new();
    let mut i = 0;
    let n = lines.len();
    let mut in_long_comment = false;

    while i < n {
        let raw = lines[i];
        let stripped = raw.trim();
        if in_long_comment {
            kept.push(NormEntry {
                line_num: i + 1,
                norm: raw.to_string(),
                raw: raw.to_string(),
            });
            if stripped.contains("]]") {
                in_long_comment = false;
            }
            i += 1;
            continue;
        }
        if let Some(rest) = stripped.strip_prefix("--[[") {
            kept.push(NormEntry {
                line_num: i + 1,
                norm: raw.to_string(),
                raw: raw.to_string(),
            });
            if !rest.contains("]]") {
                in_long_comment = true;
            }
            i += 1;
            continue;
        }
        if stripped.is_empty() || known.contains(stripped) {
            i += 1;
            continue;
        }
        if re_progs.is_match(stripped)
            || re_paithosh.is_match(stripped)
            || re_shell_dir.is_match(stripped)
            || re_qs_ipc.is_match(stripped)
            || re_main_mod.is_match(stripped)
        {
            i += 1;
            continue;
        }

        let (delta, clean) = count_block_delta(raw);
        if delta > 0 {
            let mut block = vec![(i, raw)];
            let mut depth = delta;
            let is_shell_quote = re_shell_quote.is_match(&clean);
            let is_ws_for = re_ws_for.is_match(&clean);
            i += 1;
            while i < n && depth > 0 {
                let b_raw = lines[i];
                block.push((i, b_raw));
                let (b_delta, _) = count_block_delta(b_raw);
                depth = (depth + b_delta).max(0);
                i += 1;
            }
            if is_shell_quote || is_ws_for {
                continue;
            }
            for (idx, b_raw) in block {
                kept.push(NormEntry {
                    line_num: idx + 1,
                    norm: b_raw.to_string(),
                    raw: b_raw.to_string(),
                });
            }
            continue;
        }

        if is_managed_bind_line(stripped) {
            i += 1;
            continue;
        }

        kept.push(NormEntry {
            line_num: i + 1,
            norm: raw.to_string(),
            raw: raw.to_string(),
        });
        i += 1;
    }
    kept
}

fn extract_rules_non_managed(lines: &[&str]) -> Vec<NormEntry> {
    let mut kept: Vec<NormEntry> = Vec::new();
    let mut in_spawn_mode = false;

    for (i, &raw) in lines.iter().enumerate() {
        let s = raw.trim();
        if s == "-- paithosh:spawn-mode:start" {
            while let Some(last) = kept.last() {
                if last.norm.trim().is_empty() {
                    kept.pop();
                } else {
                    break;
                }
            }
            in_spawn_mode = true;
            continue;
        }
        if in_spawn_mode {
            if s == "-- paithosh:spawn-mode:end" {
                in_spawn_mode = false;
            }
            continue;
        }
        kept.push(NormEntry {
            line_num: i + 1,
            norm: raw.to_string(),
            raw: raw.to_string(),
        });
    }
    kept
}

fn normalize_entries(rel: &str, text: &str) -> Vec<NormEntry> {
    let clean = text.replace("\r\n", "\n");
    let mut lines: Vec<&str> = clean.split('\n').collect();
    if lines.last() == Some(&"") {
        lines.pop();
    }

    match rel {
        "config/monitors.lua" => return extract_monitors_non_managed(&lines),
        "config/input.lua" => return extract_input_non_managed(&lines),
        "config/binds.lua" => return extract_binds_non_managed(&lines),
        "config/rules.lua" => return extract_rules_non_managed(&lines),
        _ => {}
    }

    let mut in_animations = false;
    let mut section: Option<&'static str> = None;
    let mut out = Vec::with_capacity(lines.len());

    for (idx, &raw) in lines.iter().enumerate() {
        let norm = match rel {
            "config/animations.lua" => normalize_animations_line(raw, &mut in_animations),
            "config/appearance.lua" => normalize_appearance_line(raw, &mut section),
            "config/env.lua" => normalize_env_line(raw),
            "config/autostart.lua" => normalize_autostart_line(raw),
            "theme/colors.lua" => normalize_colors_line(raw),
            _ => raw.to_string(),
        };
        out.push(NormEntry {
            line_num: idx + 1,
            norm,
            raw: raw.to_string(),
        });
    }
    out
}

fn norm_sha256(rel: &str, text: &str) -> String {
    let entries = normalize_entries(rel, text);
    let mut joined = String::new();
    for (idx, e) in entries.iter().enumerate() {
        if idx > 0 {
            joined.push('\n');
        }
        joined.push_str(&e.norm);
    }
    let digest = Sha256::digest(joined.as_bytes());
    let mut hex = String::with_capacity(64);
    for b in digest {
        use std::fmt::Write as _;
        let _ = write!(&mut hex, "{b:02x}");
    }
    hex
}

// --- Exact port of Python difflib.SequenceMatcher(..., autojunk=False) ---

#[derive(Clone, Copy, PartialEq, Eq)]
enum OpTag {
    Equal,
    Replace,
    Delete,
    Insert,
}

type Opcode = (OpTag, usize, usize, usize, usize);

struct SequenceMatcher<'a> {
    a: &'a [&'a str],
    b: &'a [&'a str],
    b2j: HashMap<&'a str, Vec<usize>>,
}

impl<'a> SequenceMatcher<'a> {
    fn new(a: &'a [&'a str], b: &'a [&'a str]) -> Self {
        let mut b2j: HashMap<&'a str, Vec<usize>> = HashMap::new();
        for (i, &elt) in b.iter().enumerate() {
            b2j.entry(elt).or_default().push(i);
        }
        Self { a, b, b2j }
    }

    fn find_longest_match(&self, alo: usize, ahi: usize, blo: usize, bhi: usize) -> (usize, usize, usize) {
        let (mut besti, mut bestj, mut bestsize) = (alo, blo, 0usize);
        let mut j2len: HashMap<usize, usize> = HashMap::new();

        for i in alo..ahi {
            let mut newj2len: HashMap<usize, usize> = HashMap::new();
            if let Some(js) = self.b2j.get(self.a[i]) {
                for &j in js {
                    if j < blo {
                        continue;
                    }
                    if j >= bhi {
                        break;
                    }
                    let k = if j > 0 { j2len.get(&(j - 1)).copied().unwrap_or(0) } else { 0 } + 1;
                    newj2len.insert(j, k);
                    if k > bestsize {
                        besti = i + 1 - k;
                        bestj = j + 1 - k;
                        bestsize = k;
                    }
                }
            }
            j2len = newj2len;
        }

        while besti > alo && bestj > blo && self.a[besti - 1] == self.b[bestj - 1] {
            besti -= 1;
            bestj -= 1;
            bestsize += 1;
        }
        while besti + bestsize < ahi
            && bestj + bestsize < bhi
            && self.a[besti + bestsize] == self.b[bestj + bestsize]
        {
            bestsize += 1;
        }
        (besti, bestj, bestsize)
    }

    fn get_matching_blocks(&self) -> Vec<(usize, usize, usize)> {
        let (la, lb) = (self.a.len(), self.b.len());
        let mut queue = vec![(0, la, 0, lb)];
        let mut matching_blocks = Vec::new();
        while let Some((alo, ahi, blo, bhi)) = queue.pop() {
            let (i, j, k) = self.find_longest_match(alo, ahi, blo, bhi);
            if k > 0 {
                matching_blocks.push((i, j, k));
                if alo < i && blo < j {
                    queue.push((alo, i, blo, j));
                }
                if i + k < ahi && j + k < bhi {
                    queue.push((i + k, ahi, j + k, bhi));
                }
            }
        }
        matching_blocks.sort_unstable();

        let (mut i1, mut j1, mut k1) = (0, 0, 0);
        let mut non_adjacent = Vec::new();
        for (i2, j2, k2) in matching_blocks {
            if i1 + k1 == i2 && j1 + k1 == j2 {
                k1 += k2;
            } else {
                if k1 > 0 {
                    non_adjacent.push((i1, j1, k1));
                }
                i1 = i2;
                j1 = j2;
                k1 = k2;
            }
        }
        if k1 > 0 {
            non_adjacent.push((i1, j1, k1));
        }
        non_adjacent.push((la, lb, 0));
        non_adjacent
    }

    fn get_opcodes(&self) -> Vec<Opcode> {
        let (mut i, mut j) = (0, 0);
        let mut answer = Vec::new();
        for (ai, bj, size) in self.get_matching_blocks() {
            let tag = if i < ai && j < bj {
                Some(OpTag::Replace)
            } else if i < ai {
                Some(OpTag::Delete)
            } else if j < bj {
                Some(OpTag::Insert)
            } else {
                None
            };
            if let Some(t) = tag {
                answer.push((t, i, ai, j, bj));
            }
            i = ai + size;
            j = bj + size;
            if size > 0 {
                answer.push((OpTag::Equal, ai, i, bj, j));
            }
        }
        answer
    }

    fn get_grouped_opcodes(&self, n: usize) -> Vec<Vec<Opcode>> {
        let mut codes = self.get_opcodes();
        if codes.is_empty() {
            codes.push((OpTag::Equal, 0, 0, 0, 0));
        }
        if let Some((OpTag::Equal, i1, i2, j1, j2)) = codes.first().copied() {
            codes[0] = (
                OpTag::Equal,
                i1.max(i2.saturating_sub(n)),
                i2,
                j1.max(j2.saturating_sub(n)),
                j2,
            );
        }
        if let Some((OpTag::Equal, i1, i2, j1, j2)) = codes.last().copied() {
            let last_idx = codes.len() - 1;
            codes[last_idx] = (OpTag::Equal, i1, i2.min(i1 + n), j1, j2.min(j1 + n));
        }

        let nn = n + n;
        let mut groups = Vec::new();
        let mut group: Vec<Opcode> = Vec::new();
        for (tag, mut i1, i2, mut j1, j2) in codes {
            if tag == OpTag::Equal && i2 - i1 > nn {
                group.push((tag, i1, i2.min(i1 + n), j1, j2.min(j1 + n)));
                groups.push(group);
                group = Vec::new();
                i1 = i1.max(i2.saturating_sub(n));
                j1 = j1.max(j2.saturating_sub(n));
            }
            group.push((tag, i1, i2, j1, j2));
        }
        if !group.is_empty() && !(group.len() == 1 && group[0].0 == OpTag::Equal) {
            groups.push(group);
        }
        groups
    }
}

fn compute_user_diff(rel: &str, default_text: &str, local_text: &str, max_lines: usize) -> DiffResult {
    let ent_a = normalize_entries(rel, default_text);
    let ent_b = normalize_entries(rel, local_text);
    let norm_a: Vec<&str> = ent_a.iter().map(|e| e.norm.as_str()).collect();
    let norm_b: Vec<&str> = ent_b.iter().map(|e| e.norm.as_str()).collect();

    let sm = SequenceMatcher::new(&norm_a, &norm_b);
    let mut diff_lines = Vec::new();
    let mut added_count = 0usize;
    let mut deleted_count = 0usize;
    let mut truncated = false;

    for group in sm.get_grouped_opcodes(2) {
        if group.iter().all(|g| g.0 == OpTag::Equal) {
            continue;
        }
        let first = group.first().unwrap();
        let last = group.last().unwrap();
        let a_start = if first.1 < ent_a.len() {
            ent_a[first.1].line_num
        } else {
            ent_a.last().map(|e| e.line_num + 1).unwrap_or(1)
        };
        let b_start = if first.3 < ent_b.len() {
            ent_b[first.3].line_num
        } else {
            ent_b.last().map(|e| e.line_num + 1).unwrap_or(1)
        };
        let a_len = last.2 - first.1;
        let b_len = last.4 - first.3;
        diff_lines.push(DiffLine {
            kind: "hunk",
            text: format!("@@ -{a_start},{a_len} +{b_start},{b_len} @@"),
            line: 0,
        });

        for &(tag, i1, i2, j1, j2) in &group {
            if tag == OpTag::Equal {
                for idx in j1..j2 {
                    diff_lines.push(DiffLine {
                        kind: "ctx",
                        text: format!(" {}", ent_b[idx].raw),
                        line: ent_b[idx].line_num,
                    });
                }
            } else if matches!(tag, OpTag::Replace | OpTag::Delete) {
                for idx in i1..i2 {
                    diff_lines.push(DiffLine {
                        kind: "del",
                        text: format!("-{}", ent_a[idx].raw),
                        line: ent_a[idx].line_num,
                    });
                    deleted_count += 1;
                }
            }
            if matches!(tag, OpTag::Replace | OpTag::Insert) {
                for idx in j1..j2 {
                    diff_lines.push(DiffLine {
                        kind: "add",
                        text: format!("+{}", ent_b[idx].raw),
                        line: ent_b[idx].line_num,
                    });
                    added_count += 1;
                }
            }

            if diff_lines.len() >= max_lines {
                diff_lines.truncate(max_lines);
                truncated = true;
                break;
            }
        }
        if truncated {
            break;
        }
    }

    DiffResult {
        file: rel.to_string(),
        added: added_count,
        deleted: deleted_count,
        truncated,
        lines: diff_lines,
    }
}

fn reapply_settings(rel: &str, old_cur_text: &str, new_src_text: &str) -> String {
    if rel == "config/animations.lua" {
        let mut out = new_src_text.to_string();
        if let Some(m) = Regex::new(r"(?s)animations\s*=\s*\{[^}]*?enabled\s*=\s*(true|false)")
            .unwrap()
            .captures(old_cur_text)
        {
            let val = &m[1];
            out = Regex::new(r"(?s)(animations\s*=\s*\{[^}]*?enabled\s*=\s*)(true|false)")
                .unwrap()
                .replace(&out, |c: &Captures| format!("{}{val}", &c[1]))
                .into_owned();
        }
        if let Some(m) = Regex::new(r#"hl\.curve\("paithoshSpring",\s*\{[^}]*\}\)"#)
            .unwrap()
            .find(old_cur_text)
        {
            out = Regex::new(r#"hl\.curve\("paithoshSpring",\s*\{[^}]*\}\)"#)
                .unwrap()
                .replace(&out, regex::NoExpand(m.as_str()))
                .into_owned();
        }
        return out;
    }

    if rel == "config/appearance.lua" {
        let mut out = new_src_text.to_string();
        let simple_pats: &[(&str, &str)] = &[
            (r"(\bgaps_in\s*=\s*)(\d+)", ""),
            (r"(\bgaps_out\s*=\s*)(\d+)", ""),
            (r"(\bborder_size\s*=\s*)(\d+)", ""),
            (r#"(\blayout\s*=\s*)"([^"]+)""#, "\""),
            (r"(\brounding\s*=\s*)(\d+)", ""),
            (r"(\binactive_opacity\s*=\s*)([0-9.]+)", ""),
        ];
        for &(pat, quote) in simple_pats {
            let re = Regex::new(pat).unwrap();
            if let Some(m) = re.captures(old_cur_text) {
                let val = &m[2];
                out = re
                    .replace(&out, |c: &Captures| {
                        if quote.is_empty() {
                            format!("{}{val}", &c[1])
                        } else {
                            format!("{}\"{val}\"", &c[1])
                        }
                    })
                    .into_owned();
            }
        }
        if let Some(m) = Regex::new(r"(?s)shadow\s*=\s*\{[^}]*?enabled\s*=\s*(true|false)")
            .unwrap()
            .captures(old_cur_text)
        {
            let val = &m[1];
            out = Regex::new(r"(?s)(shadow\s*=\s*\{[^}]*?enabled\s*=\s*)(true|false)")
                .unwrap()
                .replace(&out, |c: &Captures| format!("{}{val}", &c[1]))
                .into_owned();
        }
        if let Some(m) = Regex::new(r"(?s)blur\s*=\s*\{[^}]*\}")
            .unwrap()
            .find(old_cur_text)
        {
            out = Regex::new(r"(?s)blur\s*=\s*\{[^}]*\}")
                .unwrap()
                .replace(&out, regex::NoExpand(m.as_str()))
                .into_owned();
        }
        if let Some(m_cur) = Regex::new(r"(?s)cursor\s*=\s*\{([^}]*)\}")
            .unwrap()
            .captures(old_cur_text)
        {
            let cur_blk = &m_cur[1];
            for key in ["enable_hyprcursor", "sync_gsettings_theme"] {
                let km_re = Regex::new(&format!(r"{key}\s*=\s*(true|false)")).unwrap();
                if let Some(km) = km_re.captures(cur_blk) {
                    let val = &km[1];
                    let rep_re = Regex::new(&format!(
                        r"(?s)(cursor\s*=\s*\{{[^}}]*?{key}\s*=\s*)(true|false)"
                    ))
                    .unwrap();
                    out = rep_re
                        .replace(&out, |c: &Captures| format!("{}{val}", &c[1]))
                        .into_owned();
                }
            }
        }
        if let Some(m_ang) =
            Regex::new(r"active_border\s*=\s*\{(?:[^{}]|\{[^{}]*\})*?\bangle\s*=\s*(\d+)")
                .unwrap()
                .captures(old_cur_text)
        {
            let val = &m_ang[1];
            out = Regex::new(r"(active_border\s*=\s*\{(?:[^{}]|\{[^{}]*\})*?\bangle\s*=\s*)\d+")
                .unwrap()
                .replace(&out, |c: &Captures| format!("{}{val}", &c[1]))
                .into_owned();
        }
        return out;
    }

    if rel == "theme/colors.lua" {
        let mut out = new_src_text.to_string();
        for &key in MANAGED_COLOR_KEYS {
            let re = Regex::new(&format!(r#"(\b{key}\s*=\s*)"([^"]*)""#)).unwrap();
            if let Some(m) = re.captures(old_cur_text) {
                let val = &m[2];
                out = re
                    .replace(&out, |c: &Captures| format!("{}\"{val}\"", &c[1]))
                    .into_owned();
            }
        }
        return out;
    }

    if rel == "config/env.lua" {
        let mut out = new_src_text.to_string();
        for &key in CURSOR_ENV_KEYS {
            let re = Regex::new(&format!(
                r#"hl\.env\(\s*["']{}["']\s*,\s*["']([^"']*)["']\s*\)"#,
                regex::escape(key)
            ))
            .unwrap();
            if let Some(m) = re.captures(old_cur_text) {
                let repl = format!("hl.env(\"{key}\", \"{}\")", &m[1]);
                if re.is_match(&out) {
                    out = re.replace(&out, regex::NoExpand(&repl)).into_owned();
                } else {
                    if !out.is_empty() && !out.ends_with('\n') {
                        out.push('\n');
                    }
                    out.push_str(&repl);
                    out.push('\n');
                }
            }
        }
        return out;
    }

    if rel == "config/input.lua" {
        let mut out = new_src_text.to_string();
        let dev_strip = Regex::new(r"(?s)-- paithosh:input-devices:start.*?-- paithosh:input-devices:end\n?").unwrap();
        let old_no_dev = dev_strip.replace_all(old_cur_text, "").into_owned();

        for &key in INPUT_STR_KEYS {
            let re = Regex::new(&format!(r#"(\b{key}\s*=\s*)"([^"]*)""#)).unwrap();
            if let Some(m) = re.captures(&old_no_dev) {
                let val = &m[2];
                out = re
                    .replace(&out, |c: &Captures| format!("{}\"{val}\"", &c[1]))
                    .into_owned();
            }
        }
        for &key in INPUT_NUM_KEYS {
            let re = Regex::new(&format!(r"(\b{key}\s*=\s*)(-?[0-9]+(?:\.[0-9]+)?)")).unwrap();
            if let Some(m) = re.captures(&old_no_dev) {
                let val = &m[2];
                out = re
                    .replace(&out, |c: &Captures| format!("{}{val}", &c[1]))
                    .into_owned();
            }
        }
        if let Some(m_tp) = Regex::new(r"(?s)touchpad\s*=\s*\{([^}]*)\}")
            .unwrap()
            .captures(&old_no_dev)
        {
            let tp_blk = &m_tp[1];
            for &key in INPUT_TOUCHPAD_KEYS {
                let km_re =
                    Regex::new(&format!(r"\b{key}\s*=\s*(true|false|-?[0-9]+(?:\.[0-9]+)?)"))
                        .unwrap();
                if let Some(km) = km_re.captures(tp_blk) {
                    let val = &km[1];
                    let rep_re = Regex::new(&format!(
                        r"(?s)(touchpad\s*=\s*\{{[^}}]*?\b{key}\s*=\s*)(true|false|-?[0-9]+(?:\.[0-9]+)?)"
                    ))
                    .unwrap();
                    out = rep_re
                        .replace(&out, |c: &Captures| format!("{}{val}", &c[1]))
                        .into_owned();
                }
            }
        }

        let dev_blk_m = dev_strip.find(old_cur_text).map(|m| m.as_str().trim_end().to_string());
        let dev_clean =
            Regex::new(r"(?s)\n?-- paithosh:input-devices:start.*?-- paithosh:input-devices:end\n?")
                .unwrap();
        out = dev_clean.replace_all(&out, "\n").trim_end().to_string();
        out.push('\n');
        if let Some(blk) = dev_blk_m {
            out.push('\n');
            out.push_str(&blk);
            out.push('\n');
        }
        return out;
    }

    if rel == "config/monitors.lua" {
        let re = Regex::new(r"(?s)hl\.monitor\(\s*\{[^}]*\}\s*\)").unwrap();
        let blocks: Vec<&str> = re.find_iter(old_cur_text).map(|m| m.as_str()).collect();
        if !blocks.is_empty() {
            let header_lines: Vec<&str> = new_src_text
                .lines()
                .filter(|l| l.trim().starts_with("--"))
                .collect();
            let mut out = if header_lines.is_empty() {
                String::new()
            } else {
                format!("{}\n\n", header_lines.join("\n"))
            };
            out.push_str(&blocks.join("\n\n"));
            out.push('\n');
            return out;
        }
        return new_src_text.to_string();
    }

    if rel == "config/autostart.lua" {
        let re = Regex::new(r"(?m)^[ \t]*(--[ \t]*)?hl\.exec_cmd\(.*qs\s+-p.*$").unwrap();
        if let Some(m) = re.find(old_cur_text) {
            return re.replace(new_src_text, regex::NoExpand(m.as_str())).into_owned();
        }
        return new_src_text.to_string();
    }

    if rel == "config/rules.lua" {
        let spawn_re = Regex::new(
            r"(?s)-- paithosh:spawn-mode:start.*?-- paithosh:spawn-mode:end",
        )
        .unwrap();
        if let Some(m) = spawn_re.find(old_cur_text) {
            let blk = m.as_str();
            if spawn_re.is_match(new_src_text) {
                return spawn_re
                    .replace(new_src_text, regex::NoExpand(blk))
                    .into_owned();
            }
            let mut out = new_src_text.trim_end().to_string();
            out.push_str("\n\n");
            out.push_str(blk);
            out.push('\n');
            return out;
        }
        return new_src_text.to_string();
    }

    new_src_text.to_string()
}

fn collect_files(root: &Path, dir: &Path, out: &mut Vec<(String, String)>) -> Result<(), String> {
    let entries = fs::read_dir(dir).map_err(|e| format!("{}: {e}", dir.display()))?;
    for entry in entries {
        let entry = entry.map_err(|e| e.to_string())?;
        let path = entry.path();
        if path.is_dir() {
            collect_files(root, &path, out)?;
        } else if path.is_file() {
            let rel = path
                .strip_prefix(root)
                .map_err(|e| e.to_string())?
                .to_string_lossy()
                .replace('\\', "/");
            if rel == "config/paithosh.lua" {
                continue;
            }
            let txt = fs::read_to_string(&path).map_err(|e| format!("{}: {e}", path.display()))?;
            out.push((rel.clone(), norm_sha256(&rel, &txt)));
        }
    }
    Ok(())
}

pub fn run(args: &[String]) -> i32 {
    if args.is_empty() {
        return 2;
    }
    match args[0].as_str() {
        "diff" => {
            if args.len() < 4 {
                return 2;
            }
            let (src_file, cur_file, rel) = (&args[1], &args[2], &args[3]);
            let src_txt = match fs::read_to_string(src_file) {
                Ok(s) => s,
                Err(e) => {
                    println!(
                        "{}",
                        serde_json::json!({ "error": e.to_string(), "lines": [] })
                    );
                    return 1;
                }
            };
            let cur_txt = match fs::read_to_string(cur_file) {
                Ok(s) => s,
                Err(e) => {
                    println!(
                        "{}",
                        serde_json::json!({ "error": e.to_string(), "lines": [] })
                    );
                    return 1;
                }
            };
            let res = compute_user_diff(rel, &src_txt, &cur_txt, 200);
            println!("{}", serde_json::to_string(&res).unwrap());
            0
        }
        "reapply" => {
            if args.len() < 5 {
                return 2;
            }
            let (old_cur, new_src, rel, out_file) = (&args[1], &args[2], &args[3], &args[4]);
            let old_txt = match fs::read_to_string(old_cur) {
                Ok(s) => s,
                Err(e) => {
                    eprintln!("paithosh hypr-diff reapply: {e}");
                    return 1;
                }
            };
            let src_txt = match fs::read_to_string(new_src) {
                Ok(s) => s,
                Err(e) => {
                    eprintln!("paithosh hypr-diff reapply: {e}");
                    return 1;
                }
            };
            let merged = reapply_settings(rel, &old_txt, &src_txt);
            if let Err(e) = fs::write(out_file, merged) {
                eprintln!("paithosh hypr-diff reapply: {e}");
                return 1;
            }
            0
        }
        "norm-manifest" => {
            if args.len() < 3 {
                return 2;
            }
            let (src_dir, out_manifest) = (Path::new(&args[1]), Path::new(&args[2]));
            let mut entries = Vec::new();
            if let Err(e) = collect_files(src_dir, src_dir, &mut entries) {
                eprintln!("paithosh hypr-diff norm-manifest: {e}");
                return 1;
            }
            entries.sort_by(|a, b| a.0.cmp(&b.0));
            let mut buf = String::new();
            for (rel, digest) in entries {
                buf.push_str(&digest);
                buf.push_str("  ");
                buf.push_str(&rel);
                buf.push('\n');
            }
            if let Err(e) = fs::write(out_manifest, buf) {
                eprintln!("paithosh hypr-diff norm-manifest: {e}");
                return 1;
            }
            0
        }
        "norm-sha256" => {
            if args.len() < 3 {
                return 2;
            }
            let (rel, file) = (&args[1], &args[2]);
            match fs::read_to_string(file) {
                Ok(txt) => {
                    println!("{}", norm_sha256(rel, &txt));
                    0
                }
                Err(e) => {
                    eprintln!("paithosh hypr-diff norm-sha256: {e}");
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
    fn block_delta_ignores_method_calls_and_strings() {
        assert_eq!(count_block_delta("hl.on(\"end\", function()").0, 1);
        assert_eq!(count_block_delta("obj:end() -- function").0, 0);
        assert_eq!(count_block_delta("end").0, -1);
    }

    #[test]
    fn sequence_matcher_and_diff_match_hunks() {
        let a = "a = 1\nb = 2\nc = 3\n";
        let b = "a = 1\nb = 99\nc = 3\nd = 4\n";
        let res = compute_user_diff("config/other.lua", a, b, 200);
        assert_eq!(res.added, 2);
        assert_eq!(res.deleted, 1);
        assert_eq!(res.lines[0].text, "@@ -1,3 +1,4 @@");
    }

    #[test]
    fn reapply_preserves_appearance_dollars_and_values() {
        let old = "gaps_in = 12\nlayout = \"master\"\nshadow = {\n  enabled = false\n}\nactive_border = { col = 1, angle = 75 }\n";
        let src = "gaps_in = 5\nlayout = \"dwindle\"\nshadow = {\n  enabled = true\n}\nactive_border = { col = 1, angle = 45 }\n";
        let merged = reapply_settings("config/appearance.lua", old, src);
        assert!(merged.contains("gaps_in = 12"));
        assert!(merged.contains("layout = \"master\""));
        assert!(merged.contains("enabled = false"));
        assert!(merged.contains("angle = 75"));
    }
}
