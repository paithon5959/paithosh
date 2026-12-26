use std::env;
use std::ffi::CString;
use std::fs;
use std::os::unix::ffi::OsStrExt;
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};

use serde_json::Value;

use crate::util::{home_dir, py_round};

fn is_writable(path: &Path) -> bool {
    let Ok(c) = CString::new(path.as_os_str().as_bytes()) else {
        return false;
    };
    unsafe { libc::access(c.as_ptr(), libc::W_OK) == 0 }
}

fn json_truthy(v: Option<&Value>) -> bool {
    match v {
        None | Some(Value::Null) => false,
        Some(Value::Bool(b)) => *b,
        Some(Value::Number(n)) => n.as_f64().unwrap_or(0.0) != 0.0,
        Some(Value::String(s)) => !s.is_empty(),
        Some(Value::Array(a)) => !a.is_empty(),
        Some(Value::Object(o)) => !o.is_empty(),
    }
}

fn json_non_empty_str(v: Option<&Value>) -> Option<String> {
    match v {
        None | Some(Value::Null) => None,
        Some(Value::String(s)) => {
            if s.is_empty() {
                None
            } else {
                Some(s.clone())
            }
        }
        Some(Value::Bool(b)) => Some(if *b { "True" } else { "False" }.to_string()),
        Some(other) => {
            let s = other.to_string();
            if s.is_empty() { None } else { Some(s) }
        }
    }
}

fn json_float(v: Option<&Value>, default: f64) -> Result<f64, ()> {
    match v {
        None => Ok(default),
        Some(Value::Null) => Err(()),
        Some(Value::Number(n)) => n.as_f64().ok_or(()),
        Some(Value::String(s)) => s.trim().parse::<f64>().map_err(|_| ()),
        Some(Value::Bool(b)) => Ok(if *b { 1.0 } else { 0.0 }),
        _ => Err(()),
    }
}

fn resolve_preset(data: &serde_json::Map<String, Value>) -> String {
    for key in ["themePreset", "activePreset", "globalSurfaceTheme", "surfaceTheme"] {
        if let Some(raw) = json_non_empty_str(data.get(key)) {
            let clean: String = raw
                .chars()
                .filter(|c| *c != '\r' && *c != '\n')
                .collect();
            if !clean.trim().is_empty() {
                return clean;
            }
        }
    }
    "OLED Pure".to_string()
}

pub fn sync_target(theme_dir: &Path, data: &serde_json::Map<String, Value>) -> bool {
    let conf = theme_dir.join("theme.conf");
    let dir_writable = theme_dir.is_dir() && is_writable(theme_dir);
    if !dir_writable && !(conf.exists() && is_writable(&conf)) {
        return false;
    }

    let preset = resolve_preset(data);

    let bar_pos = match data.get("barPosition").and_then(|v| v.as_str()) {
        Some("bottom") => "bottom",
        _ => "top",
    };

    let dim_f = json_float(data.get("lockDimOpacity"), 36.0).unwrap_or(36.0);
    let dim = (py_round(dim_f) as i64).clamp(15, 75);

    let reduce_motion = if json_truthy(data.get("reduceMotion")) {
        "true"
    } else {
        "false"
    };

    let speed_raw = match data.get("speedMultiplier") {
        None => 1.0,
        Some(v) => {
            if !json_truthy(Some(v)) {
                1.0
            } else {
                json_float(Some(v), 1.0).unwrap_or(1.0)
            }
        }
    };

    let content = format!(
        "[General]\n\
         Preset={preset}\n\
         BarPosition={bar_pos}\n\
         Background=\n\
         DimOpacity={dim}\n\
         ReduceMotion={reduce_motion}\n\
         SpeedMultiplier={speed_raw:.2}\n"
    );

    let written = if dir_writable {
        crate::util::force_atomic_write_text(&conf, &content).is_ok()
    } else {
        fs::write(&conf, content.as_bytes()).is_ok()
    };
    if !written {
        return false;
    }
    let _ = fs::set_permissions(&conf, fs::Permissions::from_mode(0o644));
    true
}

pub fn run(_args: &[String]) -> i32 {
    let settings_path = home_dir().join(".config").join("paithosh").join("settings.json");
    if !settings_path.is_file() {
        return 0;
    }

    let raw = match fs::read_to_string(&settings_path) {
        Ok(s) => s,
        Err(_) => return 1,
    };
    let parsed: Value = match serde_json::from_str(&raw) {
        Ok(v) => v,
        Err(_) => return 1,
    };
    let Some(obj) = parsed.as_object() else {
        return 1;
    };

    // Only write to a repo theme dir when explicitly requested via env var;
    // mutating the tracked `<repo>/sddm/paithosh/theme.conf` dirties the git
    // working tree and blocks shell updates.
    let repo_theme = env::var("PAITHOSH_SDDM_REPO_DIR")
        .ok()
        .filter(|v| !v.is_empty())
        .map(PathBuf::from);

    let sys_theme = if let Ok(v) = env::var("PAITHOSH_SDDM_SYS_DIR")
        && !v.is_empty()
    {
        PathBuf::from(v)
    } else {
        PathBuf::from("/usr/share/sddm/themes/paithosh")
    };

    if let Some(rt) = repo_theme {
        sync_target(&rt, obj);
    }
    sync_target(&sys_theme, obj);
    0
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn temp_theme_dir(tag: &str) -> PathBuf {
        let nanos = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir = env::temp_dir().join(format!("paithosh_sync_sddm_{tag}_{}_{nanos}", std::process::id()));
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn preset_precedence_theme_preset_first() {
        let val = json!({
            "themePreset": "Catppuccin Mocha",
            "activePreset": "Nord Frost",
            "globalSurfaceTheme": "Mica Dark",
            "surfaceTheme": "Adaptive",
        });
        assert_eq!(resolve_preset(val.as_object().unwrap()), "Catppuccin Mocha");
    }

    #[test]
    fn preset_fallback_legacy_and_global_surface_theme() {
        let legacy = json!({
            "activePreset": "Nord Frost",
            "globalSurfaceTheme": "Mica Dark",
            "surfaceTheme": "Adaptive",
        });
        assert_eq!(resolve_preset(legacy.as_object().unwrap()), "Nord Frost");

        let global = json!({
            "globalSurfaceTheme": "Mica Dark",
            "surfaceTheme": "Adaptive",
        });
        assert_eq!(resolve_preset(global.as_object().unwrap()), "Mica Dark");

        let surface = json!({
            "surfaceTheme": "Adaptive",
        });
        assert_eq!(resolve_preset(surface.as_object().unwrap()), "Adaptive");

        let empty = json!({});
        assert_eq!(resolve_preset(empty.as_object().unwrap()), "OLED Pure");
    }

    #[test]
    fn sync_target_strips_newlines_and_writes_atomically_0644() {
        let dir = temp_theme_dir("sanitize");
        let val = json!({
            "themePreset": "Nord Frost\r\n[Injected]\nFoo=bar",
            "barPosition": "bottom",
            "lockDimOpacity": 42,
        });
        assert!(sync_target(&dir, val.as_object().unwrap()));

        let conf = dir.join("theme.conf");
        let text = fs::read_to_string(&conf).unwrap();
        assert!(text.contains("Preset=Nord Frost[Injected]Foo=bar\n"), "got:\n{text}");
        assert!(!text.contains("[Injected]\n"));
        assert!(!text.contains("\nFoo=bar"));
        assert!(text.contains("BarPosition=bottom\n"));
        assert!(text.contains("DimOpacity=42\n"));
        let mode = fs::metadata(&conf).unwrap().permissions().mode() & 0o777;
        assert_eq!(mode, 0o644);

        let _ = fs::remove_dir_all(&dir);
    }
}
