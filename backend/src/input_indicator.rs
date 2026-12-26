use std::fs;
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::thread;
use std::time::{Duration, Instant};

use serde_json::json;

use crate::dbus_min::DbusClient;
use crate::util::{home_dir, install_term_flag};

fn emit(payload: &serde_json::Value) {
    println!("{}", serde_json::to_string(payload).unwrap());
    let _ = io::stdout().flush();
}

fn read_capslock() -> bool {
    let Ok(entries) = fs::read_dir("/sys/class/leds") else {
        return false;
    };
    for entry in entries.flatten() {
        let name = entry.file_name().to_string_lossy().into_owned();
        if name.ends_with("::capslock") {
            let p = entry.path().join("brightness");
            if let Ok(txt) = fs::read_to_string(&p)
                && txt.trim() == "1"
            {
                return true;
            }
        }
    }
    false
}

fn format_im_info(im_name: &str, native_name: &str, lang_code: &str) -> (String, String, bool) {
    if im_name.is_empty() {
        return ("Keyboard".to_string(), "EN".to_string(), false);
    }
    let mapped = match im_name {
        "keyboard-us" => Some(("English", "EN", false)),
        "keyboard-us-intl" => Some(("English Intl", "EN", false)),
        "keyboard-gb" => Some(("English UK", "EN", false)),
        "unikey" => Some(("Unikey", "VI", true)),
        "bamboo" => Some(("Bamboo", "VI", true)),
        "mozc" => Some(("Mozc", "JA", true)),
        "anthy" => Some(("Anthy", "JA", true)),
        "pinyin" => Some(("Pinyin", "ZH", true)),
        "rime" => Some(("Rime", "ZH", true)),
        "hangul" => Some(("Hangul", "KO", true)),
        _ => None,
    };
    if let Some((l, b, a)) = mapped {
        return (l.to_string(), b.to_string(), a);
    }

    if let Some(rest) = im_name.strip_prefix("keyboard-") {
        let seg = rest.split('-').next().unwrap_or("");
        let code: String = seg.to_uppercase().chars().take(2).collect();
        let code_final = if code.is_empty() { "EN".to_string() } else { code };
        let mut label = if !native_name.is_empty() {
            native_name.to_string()
        } else {
            format!("Keyboard ({code_final})")
        };
        if let Some(stripped) = label.strip_prefix("Keyboard - ") {
            label = stripped.to_string();
        }
        let active = code_final != "EN" && code_final != "US";
        return (label, code_final, active);
    }

    let badge_src = if !lang_code.is_empty() { lang_code } else { im_name };
    let badge: String = badge_src.to_uppercase().chars().take(2).collect();
    let label = if !native_name.is_empty() {
        native_name.to_string()
    } else {
        let mut chars = im_name.chars();
        match chars.next() {
            Some(first) => first.to_uppercase().collect::<String>() + chars.as_str().to_lowercase().as_str(),
            None => String::new(),
        }
    };
    (label, badge, true)
}

struct FcitxClient {
    conn: Option<DbusClient>,
    last_retry: Option<Instant>,
}

impl FcitxClient {
    fn new() -> Self {
        Self {
            conn: None,
            last_retry: None,
        }
    }

    fn ensure_connected(&mut self) -> bool {
        if self.conn.is_some() {
            return true;
        }
        if let Some(prev) = self.last_retry
            && prev.elapsed() < Duration::from_secs(2)
        {
            return false;
        }
        self.last_retry = Some(Instant::now());
        match DbusClient::connect_session() {
            Ok(c) => {
                self.conn = Some(c);
                true
            }
            Err(_) => false,
        }
    }

    fn get_current_im(&mut self) -> Option<(String, String, String)> {
        if !self.ensure_connected() {
            return None;
        }
        let client = self.conn.as_mut()?;
        match client.fcitx_current_im() {
            Ok(info) => Some((info.im_name, info.native_name, info.lang_code)),
            Err(_) => {
                self.conn = None;
                None
            }
        }
    }

    fn reload_config(&mut self) {
        if self.ensure_connected()
            && let Some(client) = self.conn.as_mut()
        {
            if client.fcitx_reload_config().is_ok() {
                return;
            }
            self.conn = None;
        }
        let _ = Command::new("fcitx5-remote")
            .arg("-r")
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
    }
}

fn split_lines_keepends(text: &str) -> Vec<String> {
    let mut out = Vec::new();
    let mut start = 0usize;
    for (i, &b) in text.as_bytes().iter().enumerate() {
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

fn set_fcitx_popup(show: bool) -> i32 {
    let fcitx_cfg: PathBuf = home_dir().join(".config").join("fcitx5").join("config");
    let value_str = if show { "True" } else { "False" };
    if let Some(parent) = fcitx_cfg.parent() {
        let _ = fs::create_dir_all(parent);
    }

    let mut lines: Vec<String> = if fcitx_cfg.exists() {
        let raw = fs::read_to_string(&fcitx_cfg).unwrap_or_default();
        split_lines_keepends(&raw)
    } else {
        Vec::new()
    };

    let mut changed = false;
    let mut found_key = false;
    let mut found_share = false;
    let mut in_behavior = false;
    let mut behavior_idx: Option<usize> = None;

    for (i, line) in lines.iter_mut().enumerate() {
        let stripped = line.trim();
        if stripped.starts_with('[') && stripped.ends_with(']') {
            in_behavior = stripped == "[Behavior]";
            if in_behavior {
                behavior_idx = Some(i);
            }
            continue;
        }
        if in_behavior && let Some((k, v)) = stripped.split_once('=') {
            let key = k.trim();
            let val = v.trim();
            if key == "ShowInputMethodInformation" {
                found_key = true;
                let new_line = format!("ShowInputMethodInformation={value_str}\n");
                if *line != new_line {
                    *line = new_line;
                    changed = true;
                }
            } else if key == "ShareInputState" {
                found_share = true;
                if !show && val.eq_ignore_ascii_case("no") {
                    *line = "ShareInputState=All\n".to_string();
                    changed = true;
                }
            }
        }
    }

    if !found_key {
        if let Some(b_idx) = behavior_idx {
            lines.insert(b_idx + 1, format!("ShowInputMethodInformation={value_str}\n"));
        } else {
            if let Some(last) = lines.last_mut()
                && !last.ends_with('\n')
            {
                last.push('\n');
            }
            lines.push("\n[Behavior]\n".to_string());
            lines.push(format!("ShowInputMethodInformation={value_str}\n"));
            behavior_idx = Some(lines.len() - 2);
        }
        changed = true;
    }

    if !show && !found_share {
        if let Some(b_idx) = behavior_idx {
            lines.insert(b_idx + 1, "ShareInputState=All\n".to_string());
        } else {
            lines.push("ShareInputState=All\n".to_string());
        }
        changed = true;
    }

    if changed {
        let tmp_path = PathBuf::from(format!("{}.paithosh.tmp", fcitx_cfg.display()));
        if fs::write(&tmp_path, lines.concat().as_bytes()).is_ok() {
            let _ = fs::rename(&tmp_path, Path::new(&fcitx_cfg));
        }
    }

    let mut client = FcitxClient::new();
    client.reload_config();
    0
}

fn watch_loop(
    watch_caps: bool,
    watch_fcitx: bool,
    stop: &AtomicBool,
    mut emit_line: impl FnMut(&serde_json::Value),
) -> i32 {
    let mut fcitx = if watch_fcitx { Some(FcitxClient::new()) } else { None };
    let mut last_caps = if watch_caps { Some(read_capslock()) } else { None };
    let mut last_im: Option<String> = None;
    if let Some(ref mut client) = fcitx
        && let Some((im, _, _)) = client.get_current_im()
    {
        last_im = Some(im);
    }

    while !stop.load(Ordering::Relaxed) {
        thread::sleep(Duration::from_millis(140));
        if stop.load(Ordering::Relaxed) {
            break;
        }

        if watch_caps {
            let cur_caps = read_capslock();
            if Some(cur_caps) != last_caps {
                last_caps = Some(cur_caps);
                emit_line(&json!({
                    "kind": "capslock",
                    "label": "Caps Lock",
                    "badge": if cur_caps { "ON" } else { "OFF" },
                    "active": cur_caps,
                }));
            }
        }

        if let Some(ref mut client) = fcitx
            && let Some((im_name, native_name, lang_code)) = client.get_current_im()
        {
            match last_im {
                None => {
                    last_im = Some(im_name);
                }
                Some(ref prev) if prev != &im_name => {
                    last_im = Some(im_name.clone());
                    let (label, badge, active) = format_im_info(&im_name, &native_name, &lang_code);
                    emit_line(&json!({
                        "kind": "fcitx",
                        "im": im_name,
                        "label": label,
                        "badge": badge,
                        "active": active,
                    }));
                }
                _ => {}
            }
        }
    }
    0
}

fn parse_watch_flags(args: &[String]) -> Option<(bool, bool)> {
    let mut caps = 1i32;
    let mut fcitx = 1i32;
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--caps" if i + 1 < args.len() => {
                caps = args[i + 1].parse().unwrap_or(1);
                i += 2;
            }
            "--fcitx" if i + 1 < args.len() => {
                fcitx = args[i + 1].parse().unwrap_or(1);
                i += 2;
            }
            _ => return None,
        }
    }
    Some((caps != 0, fcitx != 0))
}

pub fn run_worker(args: &[String], ctx: crate::daemon::WorkerCtx) -> i32 {
    let flags = if args.first().map(String::as_str) == Some("watch") {
        &args[1..]
    } else {
        args
    };
    let Some((caps, fcitx)) = parse_watch_flags(flags) else {
        return 2;
    };
    watch_loop(caps, fcitx, &ctx.stop, |payload| {
        if let Ok(line) = serde_json::to_string(payload) {
            ctx.emit(&line);
        }
    })
}

pub fn run(args: &[String]) -> i32 {
    if args.is_empty() {
        return 2;
    }
    match args[0].as_str() {
        "watch" => {
            let Some((caps, fcitx)) = parse_watch_flags(&args[1..]) else {
                return 2;
            };
            let initial_ppid = unsafe { libc::getppid() };
            unsafe {
                libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGTERM);
            }
            if unsafe { libc::getppid() } != initial_ppid {
                return 0;
            }
            let term = install_term_flag();
            watch_loop(caps, fcitx, term, emit)
        }
        "set-fcitx-popup" => {
            if args.len() < 2 {
                return 2;
            }
            match args[1].as_str() {
                "true" => set_fcitx_popup(true),
                "false" => set_fcitx_popup(false),
                _ => 2,
            }
        }
        _ => 2,
    }
}
