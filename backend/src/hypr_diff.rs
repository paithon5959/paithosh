use std::collections::{HashMap, HashSet};
use std::fs;
use std::path::Path;

use serde::Serialize;
use sha2::{Digest, Sha256};

fn is_ident_byte(b: u8) -> bool {
    b.is_ascii_alphanumeric() || b == b'_'
}

fn take_bool_len(s: &str) -> Option<usize> {
    if let Some(rest) = s.strip_prefix("true")
        && !rest.bytes().next().is_some_and(is_ident_byte)
    {
        return Some(4);
    }
    if let Some(rest) = s.strip_prefix("false")
        && !rest.bytes().next().is_some_and(is_ident_byte)
    {
        return Some(5);
    }
    None
}

fn take_digits_len(s: &str) -> Option<usize> {
    let n = s.bytes().take_while(|b| b.is_ascii_digit()).count();
    (n > 0).then_some(n)
}

fn take_float_len(s: &str) -> Option<usize> {
    let n = s
        .bytes()
        .take_while(|b| b.is_ascii_digit() || *b == b'.')
        .count();
    (n > 0).then_some(n)
}

fn take_signed_num_len(s: &str) -> Option<usize> {
    let bytes = s.as_bytes();
    let mut i = usize::from(bytes.first() == Some(&b'-'));
    let int_start = i;
    while i < bytes.len() && bytes[i].is_ascii_digit() {
        i += 1;
    }
    if i == int_start {
        return None;
    }
    if i < bytes.len() && bytes[i] == b'.' {
        let mut j = i + 1;
        while j < bytes.len() && bytes[j].is_ascii_digit() {
            j += 1;
        }
        if j > i + 1 {
            i = j;
        }
    }
    Some(i)
}

fn take_bool_or_signed_num_len(s: &str) -> Option<usize> {
    take_bool_len(s).or_else(|| take_signed_num_len(s))
}

fn find_key_eq_val_span(
    text: &str,
    key: &str,
    val_len: fn(&str) -> Option<usize>,
) -> Option<(usize, usize)> {
    let bytes = text.as_bytes();
    let mut search = 0usize;
    while let Some(rel) = text[search..].find(key) {
        let pos = search + rel;
        let prev_ok = pos == 0 || !is_ident_byte(bytes[pos - 1]);
        let after_key = pos + key.len();
        if prev_ok {
            let ws_after = text[after_key..]
                .bytes()
                .take_while(|b| b.is_ascii_whitespace())
                .count();
            if bytes.get(after_key + ws_after) == Some(&b'=') {
                let after_eq = after_key + ws_after + 1;
                let ws_val = text[after_eq..]
                    .bytes()
                    .take_while(|b| b.is_ascii_whitespace())
                    .count();
                let val_start = after_eq + ws_val;
                if let Some(len) = val_len(&text[val_start..]) {
                    return Some((val_start, val_start + len));
                }
            }
        }
        search = pos + key.len();
    }
    None
}

fn replace_key_val(
    text: &str,
    key: &str,
    val_len: fn(&str) -> Option<usize>,
    repl: &str,
) -> String {
    if let Some((s, e)) = find_key_eq_val_span(text, key, val_len) {
        format!("{}{repl}{}", &text[..s], &text[e..])
    } else {
        text.to_string()
    }
}

fn capture_key_val<'a>(
    text: &'a str,
    key: &str,
    val_len: fn(&str) -> Option<usize>,
) -> Option<&'a str> {
    find_key_eq_val_span(text, key, val_len).map(|(s, e)| &text[s..e])
}

fn find_key_quoted_span(text: &str, key: &str, allow_empty: bool) -> Option<(usize, usize)> {
    let bytes = text.as_bytes();
    let mut search = 0usize;
    while let Some(rel) = text[search..].find(key) {
        let pos = search + rel;
        let prev_ok = pos == 0 || !is_ident_byte(bytes[pos - 1]);
        let after_key = pos + key.len();
        if prev_ok {
            let ws_after = text[after_key..]
                .bytes()
                .take_while(|b| b.is_ascii_whitespace())
                .count();
            if bytes.get(after_key + ws_after) == Some(&b'=') {
                let after_eq = after_key + ws_after + 1;
                let ws_val = text[after_eq..]
                    .bytes()
                    .take_while(|b| b.is_ascii_whitespace())
                    .count();
                let q_start = after_eq + ws_val;
                if bytes.get(q_start) == Some(&b'"')
                    && let Some(end_rel) = text[q_start + 1..].find('"')
                    && (allow_empty || end_rel > 0)
                {
                    return Some((q_start + 1, q_start + 1 + end_rel));
                }
            }
        }
        search = pos + key.len();
    }
    None
}

fn replace_key_quoted(text: &str, key: &str, allow_empty: bool, repl: &str) -> String {
    if let Some((s, e)) = find_key_quoted_span(text, key, allow_empty) {
        format!("{}{repl}{}", &text[..s], &text[e..])
    } else {
        text.to_string()
    }
}

fn starts_with_key_brace(s: &str, key: &str) -> bool {
    let Some(rest) = s.strip_prefix(key) else {
        return false;
    };
    let rest = rest.trim_start();
    let Some(rest) = rest.strip_prefix('=') else {
        return false;
    };
    rest.trim_start().starts_with('{')
}

fn has_key_brace(text: &str, key: &str) -> bool {
    let bytes = text.as_bytes();
    let mut search = 0usize;
    while let Some(rel) = text[search..].find(key) {
        let pos = search + rel;
        let prev_ok = pos == 0 || !is_ident_byte(bytes[pos - 1]);
        let after = pos + key.len();
        if prev_ok {
            let rest = text[after..].trim_start();
            if let Some(after_eq) = rest.strip_prefix('=')
                && after_eq.trim_start().starts_with('{')
            {
                return true;
            }
        }
        search = after;
    }
    false
}

/// Returns `(block_start, inner_start, inner_end)` for `key = { ... }`.
fn find_brace_block(text: &str, key: &str, allow_nested: bool) -> Option<(usize, usize, usize)> {
    let bytes = text.as_bytes();
    let mut search = 0usize;
    while let Some(rel) = text[search..].find(key) {
        let pos = search + rel;
        let prev_ok = pos == 0 || !is_ident_byte(bytes[pos - 1]);
        let after = pos + key.len();
        if prev_ok {
            let ws1 = text[after..]
                .bytes()
                .take_while(|b| b.is_ascii_whitespace())
                .count();
            if bytes.get(after + ws1) == Some(&b'=') {
                let after_eq = after + ws1 + 1;
                let ws2 = text[after_eq..]
                    .bytes()
                    .take_while(|b| b.is_ascii_whitespace())
                    .count();
                let open_idx = after_eq + ws2;
                if bytes.get(open_idx) == Some(&b'{') {
                    let mut depth = 1usize;
                    let mut idx = open_idx + 1;
                    while idx < bytes.len() {
                        match bytes[idx] {
                            b'{' if allow_nested => depth += 1,
                            b'}' => {
                                depth -= 1;
                                if depth == 0 {
                                    return Some((pos, open_idx + 1, idx));
                                }
                            }
                            b'{' => {
                                break;
                            }
                            _ => {}
                        }
                        idx += 1;
                    }
                }
            }
        }
        search = after;
    }
    None
}

fn find_paithosh_spring_curve(text: &str) -> Option<(usize, usize)> {
    const PREFIX: &str = r#"hl.curve("paithoshSpring","#;
    let start = text.find(PREFIX)?;
    let rest = &text[start + PREFIX.len()..];
    let ws = rest.bytes().take_while(|b| b.is_ascii_whitespace()).count();
    if !rest[ws..].starts_with('{') {
        return None;
    }
    let inner_start = start + PREFIX.len() + ws + 1;
    let close_brace = text[inner_start..].find('}')? + inner_start;
    if text[close_brace + 1..].starts_with(')') {
        Some((start, close_brace + 2))
    } else {
        None
    }
}

/// Match `hl.env("KEY", "VAL")` (single or double quotes). Returns `(start, end, val)`.
fn find_hl_env_call<'a>(text: &'a str, key: &str) -> Option<(usize, usize, &'a str)> {
    let mut search = 0usize;
    while let Some(rel) = text[search..].find("hl.env(") {
        let start = search + rel;
        let mut idx = start + 7;
        idx += text[idx..]
            .bytes()
            .take_while(|b| b.is_ascii_whitespace())
            .count();
        let q1 = *text.as_bytes().get(idx)?;
        if q1 == b'"' || q1 == b'\'' {
            let k_start = idx + 1;
            if let Some(after_k) = text[k_start..].strip_prefix(key)
                && after_k.as_bytes().first() == Some(&q1)
            {
                let mut j = k_start + key.len() + 1;
                j += text[j..]
                    .bytes()
                    .take_while(|b| b.is_ascii_whitespace())
                    .count();
                if text.as_bytes().get(j) == Some(&b',') {
                    j += 1;
                    j += text[j..]
                        .bytes()
                        .take_while(|b| b.is_ascii_whitespace())
                        .count();
                    if let Some(&q2) = text.as_bytes().get(j)
                        && (q2 == b'"' || q2 == b'\'')
                    {
                        let v_start = j + 1;
                        if let Some(v_rel) = text[v_start..].find(q2 as char) {
                            let v_end = v_start + v_rel;
                            let mut end = v_end + 1;
                            end += text[end..]
                                .bytes()
                                .take_while(|b| b.is_ascii_whitespace())
                                .count();
                            if text.as_bytes().get(end) == Some(&b')') {
                                return Some((start, end + 1, &text[v_start..v_end]));
                            }
                        }
                    }
                }
            }
        }
        search = start + 7;
    }
    None
}

fn is_hl_exec_qs_line(line: &str) -> bool {
    let Some(pos) = line.find("hl.exec_cmd(") else {
        return false;
    };
    let rest = &line[pos + 12..];
    let mut s = 0usize;
    while let Some(rel) = rest[s..].find("qs") {
        let qp = s + rel;
        let after = &rest[qp + 2..];
        let ws = after
            .bytes()
            .take_while(|b| b.is_ascii_whitespace())
            .count();
        if ws > 0 && after[ws..].starts_with("-p") {
            return true;
        }
        s = qp + 2;
    }
    false
}

fn find_marker_block(text: &str, start_marker: &str, end_marker: &str) -> Option<(usize, usize)> {
    let start = text.find(start_marker)?;
    let after = start + start_marker.len();
    let end_rel = text[after..].find(end_marker)?;
    let end = after + end_rel + end_marker.len();
    Some((start, end))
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

fn is_key_bool_line(s: &str, key: &str) -> bool {
    let Some(rest) = s.strip_prefix(key) else {
        return false;
    };
    let Some(rest) = rest.trim_start().strip_prefix('=') else {
        return false;
    };
    let rest = rest.trim_start();
    let Some(len) = take_bool_len(rest) else {
        return false;
    };
    let tail = rest[len..].trim_start();
    let tail = tail.strip_prefix(',').map(str::trim_start).unwrap_or(tail);
    tail.is_empty() || tail.starts_with("--")
}

fn normalize_animations_line(line: &str, in_animations: &mut bool) -> String {
    let mut out = line.to_string();
    let s = line.trim();
    if starts_with_key_brace(s, "animations") {
        *in_animations = true;
    }
    if *in_animations {
        if is_key_bool_line(s, "enabled") {
            out = replace_key_val(&out, "enabled", take_bool_len, "<SETTINGS:animations.enabled>");
        }
        if s.contains('}') {
            *in_animations = false;
        }
    }
    if let Some((cs, ce)) = find_paithosh_spring_curve(&out) {
        let rep = r#"hl.curve("paithoshSpring", { type = "spring", mass = 1, stiffness = <SETTINGS:spring.stiffness>, damping = <SETTINGS:spring.damping> })"#;
        out = format!("{}{rep}{}", &out[..cs], &out[ce..]);
    }
    out
}

fn normalize_appearance_line(line: &str, section: &mut Option<&'static str>) -> String {
    let s = line.trim();
    if starts_with_key_brace(s, "shadow") {
        *section = Some("shadow");
    } else if starts_with_key_brace(s, "blur") {
        *section = Some("blur");
    } else if starts_with_key_brace(s, "cursor") {
        *section = Some("cursor");
    }

    let mut out = line.to_string();
    match *section {
        Some("shadow") => {
            out = replace_key_val(&out, "enabled", take_bool_len, "<SETTINGS:shadow.enabled>");
            if s.contains('}') {
                *section = None;
            }
            return out;
        }
        Some("blur") => {
            out = replace_key_val(&out, "enabled", take_bool_len, "<SETTINGS:blur.enabled>");
            out = replace_key_val(&out, "size", take_digits_len, "<SETTINGS:blur.size>");
            out = replace_key_val(&out, "passes", take_digits_len, "<SETTINGS:blur.passes>");
            out = replace_key_val(&out, "vibrancy", take_float_len, "<SETTINGS:blur.vibrancy>");
            if s.contains('}') {
                *section = None;
            }
            return out;
        }
        Some("cursor") => {
            out = replace_key_val(
                &out,
                "enable_hyprcursor",
                take_bool_len,
                "<SETTINGS:cursor.enable_hyprcursor>",
            );
            out = replace_key_val(
                &out,
                "sync_gsettings_theme",
                take_bool_len,
                "<SETTINGS:cursor.sync_gsettings_theme>",
            );
            if s.contains('}') {
                *section = None;
            }
            return out;
        }
        _ => {}
    }

    out = replace_key_val(&out, "gaps_in", take_digits_len, "<SETTINGS:gaps_in>");
    out = replace_key_val(&out, "gaps_out", take_digits_len, "<SETTINGS:gaps_out>");
    out = replace_key_val(&out, "border_size", take_digits_len, "<SETTINGS:border_size>");
    out = replace_key_quoted(&out, "layout", false, "<SETTINGS:layout>");
    out = replace_key_val(&out, "rounding", take_digits_len, "<SETTINGS:rounding>");
    out = replace_key_val(
        &out,
        "inactive_opacity",
        take_float_len,
        "<SETTINGS:inactive_opacity>",
    );
    if let Some((_, inner_s, inner_e)) = find_brace_block(&out, "active_border", true) {
        let inner = &out[inner_s..inner_e];
        let new_inner = replace_key_val(inner, "angle", take_digits_len, "<SETTINGS:active_border.angle>");
        if new_inner != inner {
            out = format!("{}{new_inner}{}", &out[..inner_s], &out[inner_e..]);
        }
    }
    out
}

fn normalize_colors_line(line: &str) -> String {
    for &key in MANAGED_COLOR_KEYS {
        if find_key_quoted_span(line, key, true).is_some() {
            return replace_key_quoted(line, key, true, &format!("<SETTINGS:colors.{key}>"));
        }
    }
    line.to_string()
}

fn normalize_env_line(line: &str) -> String {
    for &key in CURSOR_ENV_KEYS {
        if let Some((s, e, _)) = find_hl_env_call(line, key) {
            let rep = format!("hl.env(\"{key}\", \"<SETTINGS:env.{key}>\")");
            return format!("{}{rep}{}", &line[..s], &line[e..]);
        }
    }
    line.to_string()
}

fn normalize_autostart_line(line: &str) -> String {
    if is_hl_exec_qs_line(line) {
        "<SETTINGS:autostart.qs>".to_string()
    } else {
        line.to_string()
    }
}

fn is_monitor_block_start(s: &str) -> bool {
    s.strip_prefix("hl.monitor(")
        .map(str::trim)
        .is_some_and(|r| r == "{")
}

fn is_monitor_block_end(s: &str) -> bool {
    s.strip_prefix('}')
        .map(str::trim)
        .is_some_and(|r| r == ")")
}

fn leading_assign_key(s: &str) -> Option<&str> {
    let bytes = s.as_bytes();
    let first = *bytes.first()?;
    if !(first.is_ascii_alphabetic() || first == b'_') {
        return None;
    }
    let len = bytes.iter().take_while(|&&b| is_ident_byte(b)).count();
    let rest = s[len..].trim_start();
    rest.starts_with('=').then_some(&s[..len])
}

fn extract_monitors_non_managed(lines: &[&str]) -> Vec<NormEntry> {
    let mut kept = Vec::new();
    let mut i = 0;
    let n = lines.len();
    while i < n {
        let raw = lines[i];
        let s = raw.trim();
        if is_monitor_block_start(s) {
            let mut j = i + 1;
            let mut closed = false;
            while j < n {
                if is_monitor_block_end(lines[j].trim()) {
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
                    if let Some(key) = leading_assign_key(bs) {
                        if !MONITOR_MANAGED_KEYS.contains(&key) {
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
        if !in_input && has_key_brace(&clean, "input") {
            in_input = true;
            input_depth = 0;
        }
        if in_input && !in_touchpad && has_key_brace(&clean, "touchpad") {
            in_touchpad = true;
            touchpad_depth = 0;
        }

        let mut norm = raw.to_string();
        if in_touchpad {
            for &key in INPUT_TOUCHPAD_KEYS {
                if find_key_eq_val_span(&norm, key, take_bool_or_signed_num_len).is_some() {
                    norm = replace_key_val(
                        &norm,
                        key,
                        take_bool_or_signed_num_len,
                        &format!("<SETTINGS:input.touchpad.{key}>"),
                    );
                    break;
                }
            }
        } else if in_input {
            let mut matched = false;
            for &key in INPUT_STR_KEYS {
                if find_key_quoted_span(&norm, key, true).is_some() {
                    norm = replace_key_quoted(&norm, key, true, &format!("<SETTINGS:input.{key}>"));
                    matched = true;
                    break;
                }
            }
            if !matched {
                for &key in INPUT_NUM_KEYS {
                    if find_key_eq_val_span(&norm, key, take_signed_num_len).is_some() {
                        norm = replace_key_val(
                            &norm,
                            key,
                            take_signed_num_len,
                            &format!("<SETTINGS:input.{key}>"),
                        );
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

fn is_managed_bind_preamble(stripped: &str) -> bool {
    let Some(after_local) = stripped.strip_prefix("local") else {
        return false;
    };
    if !after_local.starts_with(char::is_whitespace) {
        return false;
    }
    let rest = after_local.trim_start();
    if let Some(after_name) = rest.strip_prefix("programs") {
        return after_name
            .trim_start()
            .strip_prefix('=')
            .map(str::trim_start)
            .is_some_and(|s| s.starts_with("require("));
    }
    if let Some(after_ok) = rest.strip_prefix("ok_p") {
        let r = after_ok.trim_start().strip_prefix(',').map(str::trim_start);
        return r
            .and_then(|s| s.strip_prefix("paithosh"))
            .map(str::trim_start)
            .is_some_and(|s| s.starts_with('='));
    }
    for name in ["paithosh", "shellDir", "qsIpc", "mainMod"] {
        if let Some(after_name) = rest.strip_prefix(name)
            && after_name.trim_start().starts_with('=')
        {
            return true;
        }
    }
    false
}

fn is_shell_quote_fn(clean: &str) -> bool {
    let Some(r) = clean.trim_start().strip_prefix("local") else {
        return false;
    };
    if !r.starts_with(char::is_whitespace) {
        return false;
    }
    let Some(r) = r.trim_start().strip_prefix("function") else {
        return false;
    };
    if !r.starts_with(char::is_whitespace) {
        return false;
    }
    let Some(r) = r.trim_start().strip_prefix("shellQuote") else {
        return false;
    };
    !r.bytes().next().is_some_and(is_ident_byte)
}

fn is_ws_for_loop(clean: &str) -> bool {
    let Some(r) = clean.trim_start().strip_prefix("for") else {
        return false;
    };
    if !r.starts_with(char::is_whitespace) {
        return false;
    }
    let Some(r) = r.trim_start().strip_prefix('i') else {
        return false;
    };
    let Some(r) = r.trim_start().strip_prefix('=') else {
        return false;
    };
    let Some(r) = r.trim_start().strip_prefix('1') else {
        return false;
    };
    let Some(r) = r.trim_start().strip_prefix(',') else {
        return false;
    };
    let Some(r) = r.trim_start().strip_prefix("10") else {
        return false;
    };
    if r.bytes().next().is_some_and(is_ident_byte) {
        return false;
    }
    // Check word-bounded `do` in remainder
    let bytes = r.as_bytes();
    let mut s = 0usize;
    while let Some(rel) = r[s..].find("do") {
        let p = s + rel;
        let prev_ok = p == 0 || !is_ident_byte(bytes[p - 1]);
        let next_ok = p + 2 == bytes.len() || !is_ident_byte(bytes[p + 2]);
        if prev_ok && next_ok {
            return true;
        }
        s = p + 2;
    }
    false
}

fn extract_binds_non_managed(lines: &[&str]) -> Vec<NormEntry> {
    let known: HashSet<&str> = KNOWN_BINDS_HEADERS.iter().copied().collect();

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
        if stripped.is_empty() || known.contains(stripped) || is_managed_bind_preamble(stripped) {
            i += 1;
            continue;
        }

        let (delta, clean) = count_block_delta(raw);
        if delta > 0 {
            let mut block = vec![(i, raw)];
            let mut depth = delta;
            let is_shell_quote = is_shell_quote_fn(&clean);
            let is_ws_for = is_ws_for_loop(&clean);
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
        if let Some((_, os, oe)) = find_brace_block(old_cur_text, "animations", false)
            && let Some(val) = capture_key_val(&old_cur_text[os..oe], "enabled", take_bool_len)
            && let Some((_, ns, ne)) = find_brace_block(&out, "animations", false)
        {
            let new_inner = replace_key_val(&out[ns..ne], "enabled", take_bool_len, val);
            out = format!("{}{new_inner}{}", &out[..ns], &out[ne..]);
        }
        if let Some((os, oe)) = find_paithosh_spring_curve(old_cur_text)
            && let Some((ns, ne)) = find_paithosh_spring_curve(&out)
        {
            out = format!("{}{}{}", &out[..ns], &old_cur_text[os..oe], &out[ne..]);
        }
        return out;
    }

    if rel == "config/appearance.lua" {
        let mut out = new_src_text.to_string();
        for &(key, val_fn) in &[
            ("gaps_in", take_digits_len as fn(&str) -> Option<usize>),
            ("gaps_out", take_digits_len),
            ("border_size", take_digits_len),
            ("rounding", take_digits_len),
            ("inactive_opacity", take_float_len),
        ] {
            if let Some(val) = capture_key_val(old_cur_text, key, val_fn) {
                out = replace_key_val(&out, key, val_fn, val);
            }
        }
        if let Some((s, e)) = find_key_quoted_span(old_cur_text, "layout", false) {
            out = replace_key_quoted(&out, "layout", false, &old_cur_text[s..e]);
        }
        if let Some((_, os, oe)) = find_brace_block(old_cur_text, "shadow", false)
            && let Some(val) = capture_key_val(&old_cur_text[os..oe], "enabled", take_bool_len)
            && let Some((_, ns, ne)) = find_brace_block(&out, "shadow", false)
        {
            let new_inner = replace_key_val(&out[ns..ne], "enabled", take_bool_len, val);
            out = format!("{}{new_inner}{}", &out[..ns], &out[ne..]);
        }
        if let Some((os, _, oe)) = find_brace_block(old_cur_text, "blur", false)
            && let Some((ns, _, ne)) = find_brace_block(&out, "blur", false)
        {
            out = format!("{}{}{}", &out[..ns], &old_cur_text[os..oe + 1], &out[ne + 1..]);
        }
        if let Some((_, os, oe)) = find_brace_block(old_cur_text, "cursor", false) {
            let cur_blk = &old_cur_text[os..oe];
            for key in ["enable_hyprcursor", "sync_gsettings_theme"] {
                if let Some(val) = capture_key_val(cur_blk, key, take_bool_len)
                    && let Some((_, ns, ne)) = find_brace_block(&out, "cursor", false)
                {
                    let new_inner = replace_key_val(&out[ns..ne], key, take_bool_len, val);
                    out = format!("{}{new_inner}{}", &out[..ns], &out[ne..]);
                }
            }
        }
        if let Some((_, os, oe)) = find_brace_block(old_cur_text, "active_border", true)
            && let Some(val) = capture_key_val(&old_cur_text[os..oe], "angle", take_digits_len)
            && let Some((_, ns, ne)) = find_brace_block(&out, "active_border", true)
        {
            let new_inner = replace_key_val(&out[ns..ne], "angle", take_digits_len, val);
            out = format!("{}{new_inner}{}", &out[..ns], &out[ne..]);
        }
        return out;
    }

    if rel == "theme/colors.lua" {
        let mut out = new_src_text.to_string();
        for &key in MANAGED_COLOR_KEYS {
            if let Some((s, e)) = find_key_quoted_span(old_cur_text, key, true) {
                out = replace_key_quoted(&out, key, true, &old_cur_text[s..e]);
            }
        }
        return out;
    }

    if rel == "config/env.lua" {
        let mut out = new_src_text.to_string();
        for &key in CURSOR_ENV_KEYS {
            if let Some((_, _, val)) = find_hl_env_call(old_cur_text, key) {
                let repl = format!("hl.env(\"{key}\", \"{val}\")");
                if let Some((ns, ne, _)) = find_hl_env_call(&out, key) {
                    out = format!("{}{repl}{}", &out[..ns], &out[ne..]);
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
        const START_M: &str = "-- paithosh:input-devices:start";
        const END_M: &str = "-- paithosh:input-devices:end";

        let dev_blk_m = find_marker_block(old_cur_text, START_M, END_M)
            .map(|(s, e)| old_cur_text[s..e].trim_end().to_string());
        let old_no_dev = if let Some((s, mut e)) = find_marker_block(old_cur_text, START_M, END_M) {
            if old_cur_text.as_bytes().get(e) == Some(&b'\n') {
                e += 1;
            }
            format!("{}{}", &old_cur_text[..s], &old_cur_text[e..])
        } else {
            old_cur_text.to_string()
        };

        let mut out = new_src_text.to_string();
        for &key in INPUT_STR_KEYS {
            if let Some((s, e)) = find_key_quoted_span(&old_no_dev, key, true) {
                out = replace_key_quoted(&out, key, true, &old_no_dev[s..e]);
            }
        }
        for &key in INPUT_NUM_KEYS {
            if let Some(val) = capture_key_val(&old_no_dev, key, take_signed_num_len) {
                out = replace_key_val(&out, key, take_signed_num_len, val);
            }
        }
        if let Some((_, os, oe)) = find_brace_block(&old_no_dev, "touchpad", false) {
            let tp_blk = &old_no_dev[os..oe];
            for &key in INPUT_TOUCHPAD_KEYS {
                if let Some(val) = capture_key_val(tp_blk, key, take_bool_or_signed_num_len)
                    && let Some((_, ns, ne)) = find_brace_block(&out, "touchpad", false)
                {
                    let new_inner =
                        replace_key_val(&out[ns..ne], key, take_bool_or_signed_num_len, val);
                    out = format!("{}{new_inner}{}", &out[..ns], &out[ne..]);
                }
            }
        }

        while let Some((mut s, mut e)) = find_marker_block(&out, START_M, END_M) {
            if s > 0 && out.as_bytes()[s - 1] == b'\n' {
                s -= 1;
            }
            if out.as_bytes().get(e) == Some(&b'\n') {
                e += 1;
            }
            out = format!("{}\n{}", &out[..s], &out[e..]);
        }
        out = out.trim_end().to_string();
        out.push('\n');
        if let Some(blk) = dev_blk_m {
            out.push('\n');
            out.push_str(&blk);
            out.push('\n');
        }
        return out;
    }

    if rel == "config/monitors.lua" {
        let mut blocks: Vec<&str> = Vec::new();
        let mut search = 0usize;
        while let Some(rel_p) = old_cur_text[search..].find("hl.monitor(") {
            let start = search + rel_p;
            let rest = &old_cur_text[start + 11..];
            let ws = rest.bytes().take_while(|b| b.is_ascii_whitespace()).count();
            if rest[ws..].starts_with('{') {
                let inner = start + 11 + ws + 1;
                if let Some(close_rel) = old_cur_text[inner..].find('}') {
                    let after_brace = inner + close_rel + 1;
                    let ws2 = old_cur_text[after_brace..]
                        .bytes()
                        .take_while(|b| b.is_ascii_whitespace())
                        .count();
                    if old_cur_text.as_bytes().get(after_brace + ws2) == Some(&b')') {
                        let end = after_brace + ws2 + 1;
                        blocks.push(&old_cur_text[start..end]);
                        search = end;
                        continue;
                    }
                }
            }
            search = start + 11;
        }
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
        let old_qs = old_cur_text.lines().find(|l| {
            let t = l.trim_start();
            let t = t.strip_prefix("--").map(str::trim_start).unwrap_or(t);
            is_hl_exec_qs_line(t)
        });
        if let Some(old_line) = old_qs {
            let mut replaced = false;
            let out_lines: Vec<&str> = new_src_text
                .split('\n')
                .map(|l| {
                    if !replaced {
                        let t = l.trim_start();
                        let t = t.strip_prefix("--").map(str::trim_start).unwrap_or(t);
                        if is_hl_exec_qs_line(t) {
                            replaced = true;
                            return old_line;
                        }
                    }
                    l
                })
                .collect();
            return out_lines.join("\n");
        }
        return new_src_text.to_string();
    }

    if rel == "config/rules.lua" {
        const START_M: &str = "-- paithosh:spawn-mode:start";
        const END_M: &str = "-- paithosh:spawn-mode:end";
        if let Some((os, oe)) = find_marker_block(old_cur_text, START_M, END_M) {
            let blk = &old_cur_text[os..oe];
            if let Some((ns, ne)) = find_marker_block(new_src_text, START_M, END_M) {
                return format!("{}{blk}{}", &new_src_text[..ns], &new_src_text[ne..]);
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
