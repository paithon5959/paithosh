pub mod hyprland;
pub mod labwc;
pub mod mangowm;

use std::fs;
use std::path::{Path, PathBuf};

use crate::compositor::RunningCompositor;
use crate::env::Paths;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum WmKind {
    Hyprland,
    Labwc,
    MangoWm,
}

pub fn parse_wm_id(raw: &str) -> Option<WmKind> {
    match raw.trim().to_ascii_lowercase().as_str() {
        "hyprland" => Some(WmKind::Hyprland),
        "labwc" => Some(WmKind::Labwc),
        "mangowm" | "mango" => Some(WmKind::MangoWm),
        _ => None,
    }
}

/// Zero-dependency parser for `$XDG_CONFIG_HOME/paithosh/session.json`.
/// Extracts `"compositor": "<id>"` and falls back to `WmKind::Hyprland`.
pub fn read_configured_wm(config_home: &Path) -> WmKind {
    let path = config_home.join("paithosh/session.json");
    let Ok(content) = fs::read_to_string(path) else {
        return WmKind::Hyprland;
    };
    extract_compositor_field(&content)
        .and_then(|val| parse_wm_id(&val))
        .unwrap_or(WmKind::Hyprland)
}

fn extract_compositor_field(json: &str) -> Option<String> {
    let bytes = json.as_bytes();
    let needle = b"\"compositor\"";
    let mut search_from = 0;
    while let Some(rel) = json[search_from..].find("\"compositor\"") {
        let mut idx = search_from + rel + needle.len();
        while idx < bytes.len() && bytes[idx].is_ascii_whitespace() {
            idx += 1;
        }
        if idx >= bytes.len() || bytes[idx] != b':' {
            search_from += rel + needle.len();
            continue;
        }
        idx += 1;
        while idx < bytes.len() && bytes[idx].is_ascii_whitespace() {
            idx += 1;
        }
        if idx >= bytes.len() || bytes[idx] != b'"' {
            return None;
        }
        idx += 1;
        let start = idx;
        while idx < bytes.len() {
            if bytes[idx] == b'\\' {
                idx += 2;
                continue;
            }
            if bytes[idx] == b'"' {
                return std::str::from_utf8(&bytes[start..idx])
                    .ok()
                    .map(str::to_string);
            }
            idx += 1;
        }
        return None;
    }
    None
}

impl WmKind {
    pub fn id(self) -> &'static str {
        match self {
            WmKind::Hyprland => "hyprland",
            WmKind::Labwc => "labwc",
            WmKind::MangoWm => "mangowm",
        }
    }

    pub fn display_name(self) -> &'static str {
        match self {
            WmKind::Hyprland => "Hyprland",
            WmKind::Labwc => "Labwc",
            WmKind::MangoWm => "MangoWM",
        }
    }

    pub fn binary_name(self) -> &'static str {
        match self {
            WmKind::Hyprland => "Hyprland",
            WmKind::Labwc => "labwc",
            WmKind::MangoWm => "mango",
        }
    }

    pub fn xdg_current_desktop(self) -> &'static str {
        match self {
            WmKind::Hyprland => "Hyprland",
            WmKind::Labwc => "labwc:wlroots",
            WmKind::MangoWm => "mango:wlroots",
        }
    }

    pub fn xdg_session_desktop(self) -> &'static str {
        match self {
            WmKind::Hyprland => "Hyprland",
            WmKind::Labwc => "labwc",
            WmKind::MangoWm => "mango",
        }
    }

    pub fn preflight(self, paths: &Paths) -> (Option<PathBuf>, bool, String) {
        match self {
            WmKind::Hyprland => hyprland::preflight(paths),
            WmKind::Labwc => labwc::preflight(paths),
            WmKind::MangoWm => mangowm::preflight(paths),
        }
    }

    pub fn start(self, paths: &Paths) -> Result<RunningCompositor, String> {
        match self {
            WmKind::Hyprland => hyprland::start(paths),
            WmKind::Labwc => labwc::start(paths),
            WmKind::MangoWm => mangowm::start(paths),
        }
    }

    pub fn collect_crash_log(self, paths: &Paths, comp: &RunningCompositor) -> String {
        match self {
            WmKind::Hyprland => hyprland::collect_crash_log(paths, comp),
            WmKind::Labwc => labwc::collect_crash_log(paths, comp),
            WmKind::MangoWm => mangowm::collect_crash_log(paths, comp),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn temp_dir(name: &str) -> PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        let dir = std::env::temp_dir().join(format!(
            "paisho-wm-test-{name}-{}-{nanos}",
            std::process::id()
        ));
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn test_parse_wm_id_accepts_known_variants() {
        assert_eq!(parse_wm_id("hyprland"), Some(WmKind::Hyprland));
        assert_eq!(parse_wm_id("Hyprland"), Some(WmKind::Hyprland));
        assert_eq!(parse_wm_id(" labwc "), Some(WmKind::Labwc));
        assert_eq!(parse_wm_id("mangowm"), Some(WmKind::MangoWm));
        assert_eq!(parse_wm_id("mango"), Some(WmKind::MangoWm));
        assert_eq!(parse_wm_id("sway"), None);
    }

    #[test]
    fn test_read_configured_wm_parses_session_json_with_fallbacks() {
        let dir = temp_dir("session");
        assert_eq!(read_configured_wm(&dir), WmKind::Hyprland);

        fs::create_dir_all(dir.join("paithosh")).unwrap();
        let file = dir.join("paithosh/session.json");

        fs::write(&file, r#"{"compositor": "labwc", "version": 1}"#).unwrap();
        assert_eq!(read_configured_wm(&dir), WmKind::Labwc);

        fs::write(
            &file,
            "{\n  \"version\": 1,\n  \"compositor\" :   \"mangowm\"\n}\n",
        )
        .unwrap();
        assert_eq!(read_configured_wm(&dir), WmKind::MangoWm);

        fs::write(&file, r#"{"compositor": "unknown"}"#).unwrap();
        assert_eq!(read_configured_wm(&dir), WmKind::Hyprland);

        let _ = fs::remove_dir_all(&dir);
    }
}
