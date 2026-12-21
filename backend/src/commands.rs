use std::env;
use std::fs;
use std::io::IsTerminal;
use std::path::PathBuf;
use std::process::{Command, Stdio};

use serde::Deserialize;
use serde_json::Value;

use crate::open_url::resolve_shell_dir;
use crate::util::{config_home, home_dir, which};

const COMMANDS_JSON: &str = include_str!("../../shell/commands.json");

#[derive(Debug, Clone, Deserialize)]
pub struct CommandDef {
    pub name: String,
    pub alias: String,
    #[serde(rename = "argHint")]
    pub arg_hint: String,
    pub desc: String,
    pub category: String,
    #[serde(default, rename = "argCompletions")]
    pub arg_completions: Vec<String>,
    #[serde(default)]
    pub examples: Vec<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct ThemePalette {
    accent: (u8, u8, u8),
    text: (u8, u8, u8),
    text_sub: (u8, u8, u8),
    text_muted: (u8, u8, u8),
    border: (u8, u8, u8),
    danger: (u8, u8, u8),
}

impl Default for ThemePalette {
    fn default() -> Self {
        Self {
            accent: (255, 255, 255),
            text: (255, 255, 255),
            text_sub: (180, 180, 188),
            text_muted: (125, 125, 134),
            border: (72, 72, 80),
            danger: (255, 105, 97),
        }
    }
}

struct Style {
    color: bool,
    palette: ThemePalette,
}

impl Style {
    fn new(color: bool, palette: ThemePalette) -> Self {
        Self { color, palette }
    }

    fn current() -> Self {
        Self::new(should_colorize(), load_theme_palette())
    }

    fn current_stderr() -> Self {
        Self::new(should_colorize_stderr(), load_theme_palette())
    }

    fn format_ok(&self, msg: &str) -> String {
        format!("{} {}", self.paint(self.palette.accent, "paithosh:", true), msg)
    }

    fn format_err(&self, prefix: &str, msg: &str) -> String {
        format!("{} {}", self.paint(self.palette.danger, prefix, true), msg)
    }

    fn paint(&self, rgb: (u8, u8, u8), text: &str, bold: bool) -> String {
        if !self.color || text.is_empty() {
            return text.to_string();
        }
        let (r, g, b) = rgb;
        if bold {
            format!("\x1b[1;38;2;{r};{g};{b}m{text}\x1b[0m")
        } else {
            format!("\x1b[38;2;{r};{g};{b}m{text}\x1b[0m")
        }
    }
}

pub fn load_commands() -> Vec<CommandDef> {
    serde_json::from_str(COMMANDS_JSON).expect("embedded shell/commands.json must be valid")
}

pub fn find_command<'a>(cmds: &'a [CommandDef], token: &str) -> Option<&'a CommandDef> {
    let low = token.trim().to_ascii_lowercase();
    cmds.iter()
        .find(|c| c.name.eq_ignore_ascii_case(&low) || (!c.alias.is_empty() && c.alias.eq_ignore_ascii_case(&low)))
}

fn should_colorize() -> bool {
    should_colorize_tty(std::io::stdout().is_terminal())
}

fn should_colorize_stderr() -> bool {
    should_colorize_tty(std::io::stderr().is_terminal())
}

fn should_colorize_tty(is_tty: bool) -> bool {
    if !is_tty {
        return false;
    }
    if env::var_os("NO_COLOR").is_some() {
        return false;
    }
    env::var("TERM").map(|t| t != "dumb").unwrap_or(true)
}

fn parse_hex_rgb(val: &str) -> Option<(u8, u8, u8)> {
    let s = val.trim().strip_prefix('#').unwrap_or(val.trim());
    if s.len() != 6 && s.len() != 8 {
        return None;
    }
    if !s.bytes().all(|b| b.is_ascii_hexdigit()) {
        return None;
    }
    let r = u8::from_str_radix(&s[0..2], 16).ok()?;
    let g = u8::from_str_radix(&s[2..4], 16).ok()?;
    let b = u8::from_str_radix(&s[4..6], 16).ok()?;
    Some((r, g, b))
}

fn cache_home() -> PathBuf {
    env::var_os("XDG_CACHE_HOME")
        .filter(|v| !v.is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| home_dir().join(".cache"))
}

fn preset_palette(name: &str) -> ThemePalette {
    match name {
        "Nord Frost" => ThemePalette {
            accent: (136, 192, 208),
            text: (236, 239, 244),
            text_sub: (180, 189, 202),
            text_muted: (130, 141, 158),
            border: (76, 86, 106),
            danger: (255, 105, 97),
        },
        "Mica Monochrome" => ThemePalette {
            accent: (212, 212, 216),
            text: (242, 242, 244),
            text_sub: (180, 180, 186),
            text_muted: (126, 126, 134),
            border: (68, 68, 74),
            danger: (255, 105, 97),
        },
        "Catppuccin Mocha" => ThemePalette {
            accent: (203, 166, 247),
            text: (205, 214, 244),
            text_sub: (166, 173, 200),
            text_muted: (127, 132, 156),
            border: (88, 91, 112),
            danger: (255, 105, 97),
        },
        "Mica Dark" => ThemePalette {
            accent: (168, 199, 250),
            text: (238, 242, 249),
            text_sub: (178, 186, 201),
            text_muted: (126, 136, 154),
            border: (68, 76, 90),
            danger: (255, 105, 97),
        },
        "Adaptive" => ThemePalette {
            accent: (128, 203, 196),
            text: (237, 246, 245),
            text_sub: (174, 190, 189),
            text_muted: (122, 140, 139),
            border: (64, 80, 84),
            danger: (255, 105, 97),
        },
        _ => ThemePalette::default(),
    }
}

fn load_theme_palette_from_cache(cache_path: &std::path::Path) -> Option<ThemePalette> {
    let raw = fs::read_to_string(cache_path).ok()?;
    let val: Value = serde_json::from_str(&raw).ok()?;
    let obj = val.as_object()?;
    let mut p = ThemePalette::default();
    if let Some(rgb) = obj.get("accent").and_then(|v| v.as_str()).and_then(parse_hex_rgb) {
        p.accent = rgb;
    } else {
        return None;
    }
    if let Some(rgb) = obj.get("text").and_then(|v| v.as_str()).and_then(parse_hex_rgb) {
        p.text = rgb;
    }
    if let Some(rgb) = obj.get("textSub").and_then(|v| v.as_str()).and_then(parse_hex_rgb) {
        p.text_sub = rgb;
    }
    if let Some(rgb) = obj.get("textMuted").and_then(|v| v.as_str()).and_then(parse_hex_rgb) {
        p.text_muted = rgb;
    }
    if let Some(rgb) = obj.get("border").and_then(|v| v.as_str()).and_then(parse_hex_rgb) {
        p.border = rgb;
    }
    Some(p)
}

fn load_theme_palette_from_settings(settings_path: &std::path::Path) -> Option<ThemePalette> {
    let raw = fs::read_to_string(settings_path).ok()?;
    let val: Value = serde_json::from_str(&raw).ok()?;
    let obj = val.as_object()?;
    let preset = obj
        .get("themePreset")
        .and_then(|v| v.as_str())
        .or_else(|| obj.get("surfaceTheme").and_then(|v| v.as_str()))
        .unwrap_or("OLED Pure");
    let mut p = preset_palette(preset);
    if obj.get("hasCustomText").and_then(|v| v.as_bool()).unwrap_or(false)
        && let Some(rgb) = obj.get("customText").and_then(|v| v.as_str()).and_then(parse_hex_rgb)
    {
        p.text = rgb;
    }
    if obj.get("hasCustomBorderColor").and_then(|v| v.as_bool()).unwrap_or(false)
        && let Some(rgb) = obj.get("customBorderColor").and_then(|v| v.as_str()).and_then(parse_hex_rgb)
    {
        p.border = rgb;
    }
    Some(p)
}

fn load_theme_palette() -> ThemePalette {
    let cache_path = cache_home().join("paithosh").join("theme-colors.json");
    if let Some(p) = load_theme_palette_from_cache(&cache_path) {
        return p;
    }
    let settings_path = config_home().join("paithosh").join("settings.json");
    if let Some(p) = load_theme_palette_from_settings(&settings_path) {
        return p;
    }
    ThemePalette::default()
}

fn pad_right(s: &str, width: usize) -> String {
    let len = s.chars().count();
    if len >= width {
        s.to_string()
    } else {
        format!("{s}{}", " ".repeat(width - len))
    }
}

fn render_help(cmds: &[CommandDef], color: bool, palette: ThemePalette) -> String {
    let st = Style::new(color, palette);
    let rule = st.paint(st.palette.border, &"─".repeat(72), false);
    let mut out = String::new();

    out.push_str(&format!(
        "{}  {}\n",
        st.paint(st.palette.accent, "paithosh", true),
        st.paint(st.palette.text_muted, "Command Palette & Desktop CLI", false)
    ));
    out.push_str(&rule);
    out.push('\n');
    out.push('\n');

    out.push_str(&format!("{}\n", st.paint(st.palette.text_muted, "Usage", true)));
    out.push_str(&format!(
        "  {} {}\n",
        st.paint(st.palette.accent, "paithosh", false),
        st.paint(st.palette.text, "<command> [args...]", false)
    ));
    out.push_str(&format!(
        "  {} {}  {}\n",
        st.paint(st.palette.accent, "paithosh", false),
        st.paint(st.palette.text_sub, "<port>", false),
        st.paint(st.palette.text_muted, "Open http://localhost:<port> in browser", false)
    ));

    let name_w = cmds.iter().map(|c| c.name.chars().count()).max().unwrap_or(8).max(8) + 2;
    let alias_w = 5usize;
    let arg_w = cmds.iter().map(|c| c.arg_hint.chars().count()).max().unwrap_or(16).max(16) + 2;

    let groups: &[(&str, &[&str])] = &[
        ("System", &["System"]),
        ("Audio & Display", &["Audio", "Display"]),
        ("Window", &["Window"]),
        ("Tools & Apps", &["Tools", "Help"]),
    ];

    for (title, cats) in groups {
        let items: Vec<&CommandDef> = cmds.iter().filter(|c| cats.contains(&c.category.as_str())).collect();
        if items.is_empty() {
            continue;
        }
        out.push('\n');
        out.push_str(&format!("{}\n", st.paint(st.palette.text_muted, title, true)));
        for c in items {
            let alias_raw = if !c.alias.is_empty() && c.alias != c.name {
                c.alias.as_str()
            } else {
                ""
            };
            let name_col = st.paint(st.palette.accent, &pad_right(&c.name, name_w), true);
            let alias_col = st.paint(st.palette.text_muted, &pad_right(alias_raw, alias_w), false);
            let arg_col = st.paint(st.palette.text_sub, &pad_right(&c.arg_hint, arg_w), false);
            let desc_col = st.paint(st.palette.text, &c.desc, false);
            out.push_str(&format!("  {name_col}{alias_col}{arg_col}{desc_col}\n"));
        }
    }

    out.push('\n');
    out.push_str(&rule);
    out.push('\n');
    out.push_str(&format!(
        "  {}  {}\n",
        st.paint(st.palette.text_sub, "-h, --help", false),
        st.paint(st.palette.text_muted, "Show help, or run paithosh <command> --help", false)
    ));
    out.push_str(&format!(
        "  {}\n",
        st.paint(
            st.palette.text_muted,
            "Same commands work in Command Palette with a leading dot (e.g. .vol 50, .file ~)",
            false
        )
    ));
    out
}

pub fn print_help() {
    let cmds = load_commands();
    let palette = load_theme_palette();
    print!("{}", render_help(&cmds, should_colorize(), palette));
}

fn render_command_help(cmd: &CommandDef, color: bool, palette: ThemePalette) -> String {
    let st = Style::new(color, palette);
    let rule = st.paint(st.palette.border, &"─".repeat(56), false);
    let mut out = String::new();

    let usage_tail = if cmd.arg_hint.is_empty() {
        String::new()
    } else {
        format!(" {}", cmd.arg_hint)
    };
    out.push_str(&format!(
        "{} {}{}\n",
        st.paint(st.palette.accent, "paithosh", true),
        st.paint(st.palette.accent, &cmd.name, true),
        st.paint(st.palette.text_sub, &usage_tail, false)
    ));
    out.push_str(&rule);
    out.push('\n');
    out.push_str(&format!("{}\n", st.paint(st.palette.text, &cmd.desc, false)));

    if !cmd.alias.is_empty() && cmd.alias != cmd.name {
        out.push_str(&format!(
            "\n{}  {} {}\n",
            st.paint(st.palette.text_muted, "Alias  ", true),
            st.paint(st.palette.text_sub, &cmd.alias, false),
            st.paint(st.palette.text_muted, &format!("(Command Palette: .{} or .{})", cmd.name, cmd.alias), false)
        ));
    } else {
        out.push_str(&format!(
            "\n{}  {}\n",
            st.paint(st.palette.text_muted, "Palette", true),
            st.paint(st.palette.text_muted, &format!(".{}", cmd.name), false)
        ));
    }

    if !cmd.arg_completions.is_empty() {
        out.push_str(&format!(
            "{}  {}\n",
            st.paint(st.palette.text_muted, "Values ", true),
            st.paint(st.palette.text_sub, &cmd.arg_completions.join(", "), false)
        ));
    }

    if !cmd.examples.is_empty() {
        out.push_str(&format!("\n{}\n", st.paint(st.palette.text_muted, "Examples", true)));
        for ex in &cmd.examples {
            out.push_str(&format!("  {}\n", st.paint(st.palette.text_sub, ex, false)));
        }
    }
    out
}

pub fn print_command_help(cmd: &CommandDef) {
    let palette = load_theme_palette();
    print!("{}", render_command_help(cmd, should_colorize(), palette));
}

fn is_port_token(token: &str) -> bool {
    (2..=5).contains(&token.len()) && token.bytes().all(|b| b.is_ascii_digit())
}

fn parse_ipc_reply(raw: &str) -> Option<(bool, String)> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return None;
    }
    let val: Value = serde_json::from_str(trimmed).ok()?;
    let inner = match val {
        Value::String(s) => serde_json::from_str::<Value>(s.trim()).ok()?,
        other => other,
    };
    let obj = inner.as_object()?;
    let ok = obj.get("ok")?.as_bool()?;
    let msg = obj
        .get("message")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .to_string();
    Some((ok, msg))
}

fn open_localhost_port(port: &str) -> i32 {
    let url = format!("http://localhost:{port}");
    match Command::new("xdg-open")
        .arg(&url)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
    {
        Ok(_) => {
            println!("{}", Style::current().format_ok(&format!("Opened {url}")));
            0
        }
        Err(e) => {
            eprintln!("{}", Style::current_stderr().format_err("paithosh:", &format!("failed to open {url}: {e}")));
            1
        }
    }
}

pub fn run_user_command(token: &str, rest: &[String]) -> i32 {
    if rest.is_empty() && is_port_token(token) {
        return open_localhost_port(token);
    }

    let cmds = load_commands();
    let Some(cmd) = find_command(&cmds, token) else {
        let st = Style::current_stderr();
        eprintln!(
            "{}",
            st.format_err("paithosh:", &format!("unknown command '{token}' (try 'paithosh --help')"))
        );
        return 2;
    };

    if cmd.name == "file" {
        return crate::open_file::run(rest);
    }

    if rest.iter().any(|a| a == "-h" || a == "--help") {
        print_command_help(cmd);
        return 0;
    }

    let Some(qs_bin) = which("qs").or_else(|| which("quickshell")) else {
        eprintln!("{}", Style::current_stderr().format_err("paithosh:", "quickshell ('qs') not found in PATH"));
        return 1;
    };
    let shell_dir = resolve_shell_dir();
    let arg_str = rest.join(" ");

    let output = match Command::new(&qs_bin)
        .arg("-p")
        .arg(&shell_dir)
        .arg("ipc")
        .arg("call")
        .arg("paithosh")
        .arg("runCommand")
        .arg(&cmd.name)
        .arg(&arg_str)
        .output()
    {
        Ok(o) => o,
        Err(e) => {
            eprintln!(
                "{}",
                Style::current_stderr().format_err("paithosh:", &format!("failed to invoke {}: {e}", qs_bin.display()))
            );
            return 1;
        }
    };

    if !output.status.success() {
        let err = String::from_utf8_lossy(&output.stderr).trim().to_string();
        let st = Style::current_stderr();
        if err.is_empty() {
            eprintln!("{}", st.format_err("paithosh:", "failed to reach Paithosh shell (is Quickshell running?)"));
        } else {
            eprintln!("{}", st.format_err("paithosh:", &err));
        }
        return 1;
    }

    let stdout = String::from_utf8_lossy(&output.stdout);
    if let Some((ok, msg)) = parse_ipc_reply(&stdout) {
        if ok {
            if !msg.is_empty() {
                println!("{}", Style::current().format_ok(&msg));
            }
            return 0;
        }
        let prefix = format!("paithosh {}:", cmd.name);
        let text = if !msg.is_empty() { msg.as_str() } else { "command failed" };
        eprintln!("{}", Style::current_stderr().format_err(&prefix, text));
        return 1;
    }

    let plain = stdout.trim();
    if matches!(plain, "Function not found." | "Target not found.") {
        eprintln!(
            "{}",
            Style::current_stderr().format_err(
                "paithosh:",
                &format!(
                    "shell IPC endpoint is outdated ({plain}) — run 'qs -p {} ipc call paithosh reloadShell hard'",
                    shell_dir.display()
                )
            )
        );
        return 1;
    }
    if !plain.is_empty() {
        println!("{}", Style::current().format_ok(plain));
    }
    0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn embedded_commands_registry_is_valid_and_lookup_works() {
        let cmds = load_commands();
        assert_eq!(cmds.len(), 24);
        assert_eq!(find_command(&cmds, "vol").unwrap().name, "vol");
        assert_eq!(find_command(&cmds, "t").unwrap().name, "theme");
        assert_eq!(find_command(&cmds, "lay").unwrap().name, "layout");
        assert_eq!(find_command(&cmds, "fm").unwrap().name, "file");
        assert_eq!(find_command(&cmds, "sw").unwrap().name, "software");
        assert_eq!(find_command(&cmds, "?").unwrap().name, "cmd");
        assert!(find_command(&cmds, "drag-window").is_none());
    }

    #[test]
    fn help_omits_version_and_internal_daemons_and_uses_theme_rgb() {
        let cmds = load_commands();
        let palette = ThemePalette {
            accent: (136, 192, 208),
            ..ThemePalette::default()
        };
        let plain = render_help(&cmds, false, palette);
        assert!(!plain.contains("0.1.0"));
        assert!(!plain.contains("--version"));
        assert!(!plain.contains("\x1b["));
        for hidden in ["drag-window", "cursor-daemon", "discord-rpc", "theme-sync", "hypr-diff"] {
            assert!(!plain.contains(hidden), "hidden daemon leaked: {hidden}");
        }
        for c in &cmds {
            assert!(plain.contains(&c.name), "missing command: {}", c.name);
        }

        let colored = render_help(&cmds, true, palette);
        assert!(colored.contains("\x1b[1;38;2;136;192;208m"));
    }

    #[test]
    fn formats_ok_and_err_with_theme_prefix() {
        let palette = ThemePalette {
            accent: (136, 192, 208),
            danger: (255, 105, 97),
            ..ThemePalette::default()
        };
        let plain = Style::new(false, palette);
        assert_eq!(plain.format_ok("Toggled audio mute"), "paithosh: Toggled audio mute");
        assert_eq!(plain.format_err("paithosh mute:", "Expected on, off, or toggle"), "paithosh mute: Expected on, off, or toggle");

        let colored = Style::new(true, palette);
        assert_eq!(
            colored.format_ok("Toggled audio mute"),
            "\x1b[1;38;2;136;192;208mpaithosh:\x1b[0m Toggled audio mute"
        );
        assert_eq!(
            colored.format_err("paithosh:", "unknown command 'sd'"),
            "\x1b[1;38;2;255;105;97mpaithosh:\x1b[0m unknown command 'sd'"
        );
    }

    #[test]
    fn parses_raw_and_quoted_ipc_json_replies() {
        assert_eq!(
            parse_ipc_reply(r#"{"ok":true,"message":"Volume set to 50%"}"#),
            Some((true, "Volume set to 50%".to_string()))
        );
        assert_eq!(
            parse_ipc_reply(r#""{\"ok\":false,\"message\":\"Invalid volume\"}""#),
            Some((false, "Invalid volume".to_string()))
        );
        assert_eq!(parse_ipc_reply(""), None);
    }
}
