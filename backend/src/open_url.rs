use std::env;
use std::path::PathBuf;
use std::process::Command;

/// Parse `paithosh://software/<app>` and return the validated lowercase module ID.
pub fn parse_software_uri(raw: &str) -> Option<String> {
    let trimmed = raw.trim();
    let rest = trimmed
        .strip_prefix("paithosh://")
        .or_else(|| trimmed.strip_prefix("PAITHOSH://"))?;
    // Strip query string and fragment
    let path = rest.split(['?', '#']).next().unwrap_or("");
    let mut parts = path.trim_matches('/').split('/');
    let host = parts.next()?;
    if !host.eq_ignore_ascii_case("software") {
        return None;
    }
    let app = parts.next()?.trim().to_ascii_lowercase();
    if parts.next().is_some() || !is_valid_module_id(&app) {
        return None;
    }
    Some(app)
}

fn is_valid_module_id(id: &str) -> bool {
    let bytes = id.as_bytes();
    if bytes.is_empty() || bytes.len() > 48 {
        return false;
    }
    let first = bytes[0];
    if !(first.is_ascii_lowercase() || first.is_ascii_digit()) {
        return false;
    }
    bytes
        .iter()
        .all(|&b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'_' || b == b'-')
}

pub(crate) fn resolve_shell_dir() -> PathBuf {
    if let Ok(dir) = env::var("PAITHOSH_SHELL_DIR") {
        let p = PathBuf::from(dir);
        if p.join("shell.qml").is_file() {
            return p;
        }
    }
    if let Ok(home) = env::var("HOME") {
        let p = PathBuf::from(home).join(".config/quickshell/paithosh");
        if p.join("shell.qml").is_file() {
            return p;
        }
    }
    if let Ok(exe) = env::current_exe().and_then(|p| p.canonicalize()) {
        // backend/target/release/paithosh -> repo_root/shell
        if let Some(repo_root) = exe.ancestors().nth(4) {
            let p = repo_root.join("shell");
            if p.join("shell.qml").is_file() {
                return p;
            }
        }
    }
    PathBuf::from(".")
}

pub fn run(args: &[String]) -> i32 {
    let Some(uri) = args.first() else {
        eprintln!("Usage: paithosh open-url <paithosh://software/<app>>");
        return 2;
    };
    let Some(app_id) = parse_software_uri(uri) else {
        eprintln!("paithosh open-url: unsupported or invalid URI: {uri}");
        return 2;
    };

    let shell_dir = resolve_shell_dir();
    let status = Command::new("qs")
        .arg("ipc")
        .arg("-p")
        .arg(&shell_dir)
        .args(["call", "paithosh", "openSoftware", &app_id])
        .status();

    match status {
        Ok(s) if s.success() => 0,
        Ok(s) => s.code().unwrap_or(1),
        Err(err) => {
            eprintln!("paithosh open-url: failed to invoke qs ipc: {err}");
            1
        }
    }
}

#[cfg(test)]
mod tests {
    use super::parse_software_uri;

    #[test]
    fn parses_valid_software_uris() {
        assert_eq!(parse_software_uri("paithosh://software/music").as_deref(), Some("music"));
        assert_eq!(parse_software_uri("paithosh://software/agent-helper/").as_deref(), Some("agent-helper"));
        assert_eq!(parse_software_uri("PAITHOSH://Software/Chess?ref=web#top").as_deref(), Some("chess"));
    }

    #[test]
    fn rejects_invalid_uris() {
        assert_eq!(parse_software_uri("https://software/music"), None);
        assert_eq!(parse_software_uri("paithosh://settings/theme"), None);
        assert_eq!(parse_software_uri("paithosh://software/"), None);
        assert_eq!(parse_software_uri("paithosh://software/music/extra"), None);
        assert_eq!(parse_software_uri("paithosh://software/../etc"), None);
        assert_eq!(parse_software_uri("paithosh://software/-bad"), None);
    }
}
