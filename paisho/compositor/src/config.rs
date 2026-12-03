use std::process::Command;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BackendMode {
    Drm,
    Winit,
    Headless,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum KeyAction {
    Forward,
    SwitchVt(i32),
    SpawnTerminal,
    SpawnBrowser,
    CloseFocused,
    Quit,
}

pub fn select_backend_mode(
    explicit: Option<BackendMode>,
    has_wayland: bool,
    has_x11: bool,
) -> BackendMode {
    if let Some(mode) = explicit {
        return mode;
    }
    if has_wayland || has_x11 {
        BackendMode::Winit
    } else {
        BackendMode::Drm
    }
}

pub fn map_keybind(
    mods_ctrl: bool,
    mods_alt: bool,
    mods_logo: bool,
    mods_shift: bool,
    keysym: u32,
) -> KeyAction {
    const XF86_SWITCH_VT_1: u32 = 0x1008_FE01;
    const XF86_SWITCH_VT_12: u32 = 0x1008_FE0C;
    const KEY_F1: u32 = 0xFFBE;
    const KEY_F12: u32 = 0xFFC9;

    if (XF86_SWITCH_VT_1..=XF86_SWITCH_VT_12).contains(&keysym) {
        return KeyAction::SwitchVt((keysym - XF86_SWITCH_VT_1 + 1) as i32);
    }
    if mods_ctrl && mods_alt && (KEY_F1..=KEY_F12).contains(&keysym) {
        return KeyAction::SwitchVt((keysym - KEY_F1 + 1) as i32);
    }

    if mods_logo && !mods_ctrl && !mods_alt {
        match keysym {
            0x74 | 0x54 if !mods_shift => return KeyAction::SpawnTerminal, // t / T
            0x62 | 0x42 if !mods_shift => return KeyAction::SpawnBrowser,  // b / B
            0x71 | 0x51 if !mods_shift => return KeyAction::CloseFocused,  // q / Q
            0x6D | 0x4D if mods_shift => return KeyAction::Quit,           // Shift+M
            _ => {}
        }
    }

    KeyAction::Forward
}

pub fn compute_window_origin(
    win_w: i32,
    win_h: i32,
    out_w: i32,
    out_h: i32,
    spawn_index: u32,
) -> (i32, i32) {
    let safe_out_w = out_w.max(320);
    let safe_out_h = out_h.max(240);
    let cascade = (spawn_index % 5) as i32 * 28;

    let centered_x = ((safe_out_w - win_w) / 2) + cascade;
    let centered_y = ((safe_out_h - win_h) / 2) + cascade;

    let max_x = (safe_out_w - 160).max(16);
    let max_y = (safe_out_h - 120).max(78);

    (centered_x.clamp(16, max_x), centered_y.clamp(78, max_y))
}

pub fn resolve_terminal_command(
    env_terminal: Option<&str>,
    exists: impl Fn(&str) -> bool,
) -> Vec<String> {
    if let Some(term) = env_terminal.map(str::trim).filter(|s| !s.is_empty())
        && exists(term)
    {
        return vec![term.to_string()];
    }
    for cand in [
        "kitty",
        "konsole",
        "foot",
        "alacritty",
        "ghostty",
        "wezterm",
        "xterm",
    ] {
        if exists(cand) {
            return vec![cand.to_string()];
        }
    }
    vec!["xterm".to_string()]
}

pub fn resolve_browser_command(
    exists: impl Fn(&str) -> bool,
    has_flatpak_app: impl Fn(&str) -> bool,
) -> Vec<String> {
    for (bin, chromium_flags) in [
        ("firefox", false),
        ("zen-browser", false),
        ("brave", true),
        ("brave-browser", true),
        ("chromium", true),
        ("google-chrome", true),
    ] {
        if exists(bin) {
            let mut cmd = vec![bin.to_string()];
            if chromium_flags {
                cmd.push("--ozone-platform=wayland".to_string());
            }
            return cmd;
        }
    }

    if exists("flatpak") {
        for (app_id, chromium_flags) in [
            ("com.brave.Browser", true),
            ("org.mozilla.firefox", false),
            ("app.zen_browser.zen", false),
            ("org.chromium.Chromium", true),
            ("com.google.Chrome", true),
            ("io.gitlab.librewolf-community", false),
        ] {
            if has_flatpak_app(app_id) {
                let mut cmd = vec![
                    "flatpak".to_string(),
                    "run".to_string(),
                    "--socket=wayland".to_string(),
                    app_id.to_string(),
                ];
                if chromium_flags {
                    cmd.push("--ozone-platform=wayland".to_string());
                }
                return cmd;
            }
        }
    }

    vec!["xdg-open".to_string(), "https://".to_string()]
}

pub fn bin_in_path(bin: &str) -> bool {
    let Some(path) = std::env::var_os("PATH") else {
        return false;
    };
    if bin.contains('/') {
        return std::path::Path::new(bin).is_file();
    }
    std::env::split_paths(&path).any(|dir| dir.join(bin).is_file())
}

pub fn flatpak_app_installed(app_id: &str) -> bool {
    Command::new("flatpak")
        .args(["info", app_id])
        .stdout(std::process::Stdio::null())
        .stderr(std::process::Stdio::null())
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
}

/// Monochrome 16x20 arrow cursor in ABGR8888 / RGBA8888 (white fill, 1px black border).
pub fn build_cursor_rgba() -> (u32, u32, Vec<u8>) {
    const W: usize = 16;
    const H: usize = 20;
    const PATTERN: [&str; H] = [
        "X...............",
        "XX..............",
        "XWX.............",
        "XWWX............",
        "XWWWX...........",
        "XWWWWX..........",
        "XWWWWWX.........",
        "XWWWWWWX........",
        "XWWWWWWWX.......",
        "XWWWWWWWWX......",
        "XWWWWWWWWWX.....",
        "XWWWWXXXXXX.....",
        "XWWXWX..........",
        "XWX.XWX.........",
        "XX..XWX.........",
        "X....XWX........",
        ".....XWX........",
        "......XWX.......",
        "......XX........",
        "................",
    ];
    let mut data = Vec::with_capacity(W * H * 4);
    for row in PATTERN {
        for ch in row.bytes() {
            match ch {
                b'W' => data.extend_from_slice(&[255, 255, 255, 255]),
                b'X' => data.extend_from_slice(&[0, 0, 0, 255]),
                _ => data.extend_from_slice(&[0, 0, 0, 0]),
            }
        }
    }
    (W as u32, H as u32, data)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_select_backend_mode() {
        assert_eq!(select_backend_mode(None, false, false), BackendMode::Drm);
        assert_eq!(select_backend_mode(None, true, false), BackendMode::Winit);
        assert_eq!(select_backend_mode(None, false, true), BackendMode::Winit);
        assert_eq!(
            select_backend_mode(Some(BackendMode::Headless), true, true),
            BackendMode::Headless
        );
        assert_eq!(
            select_backend_mode(Some(BackendMode::Drm), true, true),
            BackendMode::Drm
        );
    }

    #[test]
    fn test_map_keybind_recovery_and_vt_switch() {
        assert_eq!(
            map_keybind(false, false, true, false, b't' as u32),
            KeyAction::SpawnTerminal
        );
        assert_eq!(
            map_keybind(false, false, true, false, b'b' as u32),
            KeyAction::SpawnBrowser
        );
        assert_eq!(
            map_keybind(false, false, true, false, b'q' as u32),
            KeyAction::CloseFocused
        );
        assert_eq!(
            map_keybind(false, false, true, true, b'M' as u32),
            KeyAction::Quit
        );
        assert_eq!(
            map_keybind(false, false, true, false, b'm' as u32),
            KeyAction::Forward
        );
        assert_eq!(
            map_keybind(true, true, false, false, 0xFFBF), // F2
            KeyAction::SwitchVt(2)
        );
        assert_eq!(
            map_keybind(false, false, false, false, 0x1008_FE03),
            KeyAction::SwitchVt(3)
        );
        assert_eq!(
            map_keybind(false, false, false, false, b'a' as u32),
            KeyAction::Forward
        );
    }

    #[test]
    fn test_compute_window_origin_centers_and_cascades_below_island() {
        let (x0, y0) = compute_window_origin(660, 480, 1920, 1080, 0);
        assert_eq!((x0, y0), (630, 300));

        let (x1, y1) = compute_window_origin(660, 480, 1920, 1080, 1);
        assert_eq!((x1, y1), (658, 328));

        // Clamped below BlackspaceIsland on short outputs
        let (xs, ys) = compute_window_origin(800, 700, 1280, 720, 0);
        assert!(xs >= 16);
        assert!(ys >= 78);
    }

    #[test]
    fn test_resolve_terminal_command() {
        let cmd = resolve_terminal_command(Some("foot"), |b| b == "foot" || b == "kitty");
        assert_eq!(cmd, vec!["foot"]);

        let fallback = resolve_terminal_command(Some("missing-term"), |b| b == "konsole");
        assert_eq!(fallback, vec!["konsole"]);
    }

    #[test]
    fn test_resolve_browser_command_native_and_flatpak() {
        let native = resolve_browser_command(|b| b == "brave", |_| false);
        assert_eq!(native, vec!["brave", "--ozone-platform=wayland"]);

        let flatpak_brave =
            resolve_browser_command(|b| b == "flatpak", |id| id == "com.brave.Browser");
        assert_eq!(
            flatpak_brave,
            vec![
                "flatpak",
                "run",
                "--socket=wayland",
                "com.brave.Browser",
                "--ozone-platform=wayland"
            ]
        );

        let flatpak_fx =
            resolve_browser_command(|b| b == "flatpak", |id| id == "org.mozilla.firefox");
        assert_eq!(
            flatpak_fx,
            vec!["flatpak", "run", "--socket=wayland", "org.mozilla.firefox"]
        );

        let fallback = resolve_browser_command(|_| false, |_| false);
        assert_eq!(fallback, vec!["xdg-open", "https://"]);
    }

    #[test]
    fn test_cursor_bitmap_dimensions_and_pixels() {
        let (w, h, rgba) = build_cursor_rgba();
        assert_eq!((w, h), (16, 20));
        assert_eq!(rgba.len(), (w * h * 4) as usize);
        // Top-left pixel is black outline, interior pixel at (1,2) is white
        assert_eq!(&rgba[0..4], &[0, 0, 0, 255]);
        let idx = (2 * 16 + 1) * 4;
        assert_eq!(&rgba[idx..idx + 4], &[255, 255, 255, 255]);
    }
}
