use std::env;
use std::fs;
use std::io;
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::time::{SystemTime, UNIX_EPOCH};

use crate::wm::WmKind;

#[derive(Debug, Clone)]
pub struct Paths {
    pub repo_root: PathBuf,
    pub shell_dir: PathBuf,
    pub blackspace_dir: PathBuf,
    pub cache_dir: PathBuf,
    pub runtime_dir: PathBuf,
}

#[derive(Debug, Clone)]
pub struct PreflightReport {
    pub runtime_ok: bool,
    pub qs_bin: Option<PathBuf>,
    pub wm_kind: WmKind,
    pub wm_bin: Option<PathBuf>,
    pub wm_config_ok: bool,
    pub wm_config_err: String,
    pub shell_qml_ok: bool,
    pub blackspace_qml_ok: bool,
    pub blackspace_compositor_bin: Option<PathBuf>,
}

#[derive(Debug, Clone)]
pub struct IncidentReport {
    pub kind: String,
    pub title: String,
    pub summary: String,
    pub failed_ref: String,
    pub rollback_ref: String,
    pub compositor: String,
    pub timestamp: String,
    pub log: String,
}

fn home_dir() -> PathBuf {
    env::var_os("HOME")
        .filter(|v| !v.is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("/tmp"))
}

pub fn expand_tilde(path: &str) -> PathBuf {
    expand_tilde_with_home(path, &home_dir())
}

fn expand_tilde_with_home(path: &str, home: &Path) -> PathBuf {
    if path == "~" {
        return home.to_path_buf();
    }
    if let Some(rest) = path.strip_prefix("~/") {
        return home.join(rest);
    }
    PathBuf::from(path)
}

fn current_uid() -> Option<u32> {
    let status = fs::read_to_string("/proc/self/status").ok()?;
    for line in status.lines() {
        if let Some(rest) = line.strip_prefix("Uid:") {
            return rest.split_whitespace().next()?.parse::<u32>().ok();
        }
    }
    None
}

fn has_shell_qml(dir: &Path) -> bool {
    dir.join("shell/shell.qml").is_file()
}

pub fn config_home() -> PathBuf {
    env::var_os("XDG_CONFIG_HOME")
        .filter(|v| !v.is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| home_dir().join(".config"))
}

fn repo_root_from_paithosh_marker_in(cfg_home: &Path) -> Option<PathBuf> {
    let marker = cfg_home.join("paithosh/repo.path");
    let content = fs::read_to_string(marker).ok()?;
    let trimmed = content.trim();
    if trimmed.is_empty() {
        return None;
    }
    let pb = expand_tilde(trimmed);
    if has_shell_qml(&pb) { Some(pb) } else { None }
}

fn repo_root_from_paithosh_marker() -> Option<PathBuf> {
    repo_root_from_paithosh_marker_in(&config_home())
}

fn repo_root_from_hypr_lua_in(cfg_home: &Path, home: &Path) -> Option<PathBuf> {
    let lua_path = cfg_home.join("hypr/config/paithosh.lua");
    let content = fs::read_to_string(lua_path).ok()?;
    for line in content.lines() {
        let trimmed = line.trim();
        if let Some(rest) = trimmed.strip_prefix("root") {
            let rest = rest.trim_start();
            if let Some(after_eq) = rest.strip_prefix('=') {
                let val = after_eq.trim().trim_end_matches(',').trim();
                let unquoted = val
                    .strip_prefix('"')
                    .and_then(|s| s.strip_suffix('"'))
                    .or_else(|| val.strip_prefix('\'').and_then(|s| s.strip_suffix('\'')));
                if let Some(p) = unquoted {
                    let pb = expand_tilde_with_home(p, home);
                    if has_shell_qml(&pb) {
                        return Some(pb);
                    }
                }
            }
        }
    }
    None
}

fn repo_root_from_hypr_lua() -> Option<PathBuf> {
    repo_root_from_hypr_lua_in(&config_home(), &home_dir())
}

pub fn resolve_paths(explicit_repo: Option<&Path>) -> Paths {
    let repo_root = if let Some(explicit) = explicit_repo {
        explicit.to_path_buf()
    } else if let Some(env_root) = env::var_os("PAISHO_REPO_ROOT").filter(|v| !v.is_empty()) {
        PathBuf::from(env_root)
    } else {
        let mut found: Option<PathBuf> = None;
        if let Ok(exe) = env::current_exe() {
            for ancestor in exe.ancestors() {
                if has_shell_qml(ancestor) {
                    found = Some(ancestor.to_path_buf());
                    break;
                }
            }
        }
        if found.is_none() {
            found = repo_root_from_paithosh_marker();
        }
        if found.is_none() {
            found = repo_root_from_hypr_lua();
        }
        if found.is_none()
            && let Ok(cwd) = env::current_dir()
            && has_shell_qml(&cwd)
        {
            found = Some(cwd);
        }
        found.unwrap_or_else(|| {
            env::var_os("XDG_DATA_HOME")
                .filter(|v| !v.is_empty())
                .map(PathBuf::from)
                .unwrap_or_else(|| home_dir().join(".local/share"))
                .join("paithosh")
        })
    };

    let shell_dir = repo_root.join("shell");
    let repo_blackspace = repo_root.join("paisho/blackspace");
    let blackspace_dir = if repo_blackspace.join("shell.qml").is_file() {
        repo_blackspace
    } else if let Some(exe_bs) = env::current_exe()
        .ok()
        .and_then(|e| e.parent().map(|p| p.join("blackspace")))
        .filter(|p| p.join("shell.qml").is_file())
    {
        exe_bs
    } else {
        repo_blackspace
    };

    let cache_dir = env::var_os("XDG_CACHE_HOME")
        .filter(|v| !v.is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| home_dir().join(".cache"))
        .join("paisho");

    let runtime_dir = env::var_os("XDG_RUNTIME_DIR")
        .filter(|v| !v.is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| {
            current_uid()
                .map(|uid| PathBuf::from(format!("/run/user/{uid}")))
                .unwrap_or_else(env::temp_dir)
        });

    Paths {
        repo_root,
        shell_dir,
        blackspace_dir,
        cache_dir,
        runtime_dir,
    }
}

pub fn find_in_path(bin: &str) -> Option<PathBuf> {
    if bin.contains('/') {
        let p = PathBuf::from(bin);
        if is_executable(&p) {
            return Some(p);
        }
        return None;
    }
    let path_var = env::var_os("PATH")?;
    for dir in env::split_paths(&path_var) {
        let candidate = dir.join(bin);
        if is_executable(&candidate) {
            return Some(candidate);
        }
    }
    None
}

fn is_executable(path: &Path) -> bool {
    fs::metadata(path)
        .map(|m| m.is_file() && (m.permissions().mode() & 0o111 != 0))
        .unwrap_or(false)
}

fn is_nonempty_file(path: &Path) -> bool {
    fs::metadata(path)
        .map(|m| m.is_file() && m.len() > 0)
        .unwrap_or(false)
}

fn probe_writable_dir(dir: &Path) -> bool {
    if fs::create_dir_all(dir).is_err() {
        return false;
    }
    let probe = dir.join(format!(".paisho-probe-{}", std::process::id()));
    match fs::OpenOptions::new()
        .create(true)
        .write(true)
        .truncate(true)
        .open(&probe)
    {
        Ok(_) => {
            let _ = fs::remove_file(&probe);
            true
        }
        Err(_) => false,
    }
}

pub fn find_blackspace_compositor(paths: &Paths) -> Option<PathBuf> {
    let repo_bin = paths
        .repo_root
        .join("paisho/compositor/target/release/paisho-compositor");
    if is_executable(&repo_bin) {
        return Some(repo_bin);
    }
    if let Ok(exe) = env::current_exe()
        && let Some(dir) = exe.parent()
    {
        let sibling = dir.join("paisho-compositor");
        if is_executable(&sibling) {
            return Some(sibling);
        }
    }
    find_in_path("paisho-compositor")
}

pub fn run_preflight(
    paths: &Paths,
    wm_override: Option<WmKind>,
    check_wm: bool,
) -> PreflightReport {
    let runtime_ok = probe_writable_dir(&paths.runtime_dir);
    let qs_bin = find_in_path("qs").or_else(|| find_in_path("quickshell"));
    let wm_kind = wm_override.unwrap_or_else(|| crate::wm::read_configured_wm(&config_home()));

    let (wm_bin, wm_config_ok, wm_config_err) = if !check_wm {
        (find_in_path(wm_kind.binary_name()), true, String::new())
    } else {
        wm_kind.preflight(paths)
    };

    let shell_qml_ok = is_nonempty_file(&paths.shell_dir.join("shell.qml"));
    let blackspace_qml_ok = is_nonempty_file(&paths.blackspace_dir.join("shell.qml"));
    let blackspace_compositor_bin = find_blackspace_compositor(paths);

    PreflightReport {
        runtime_ok,
        qs_bin,
        wm_kind,
        wm_bin,
        wm_config_ok,
        wm_config_err,
        shell_qml_ok,
        blackspace_qml_ok,
        blackspace_compositor_bin,
    }
}

pub fn escape_json_str(s: &str) -> String {
    let mut out = String::with_capacity(s.len() + 8);
    for ch in s.chars() {
        match ch {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => {
                out.push_str(&format!("\\u{:04x}", c as u32));
            }
            c => out.push(c),
        }
    }
    out
}

pub fn iso_timestamp() -> String {
    if let Ok(out) = Command::new("date").args(["-u", "+%Y-%m-%dT%H:%M:%SZ"]).output()
        && out.status.success()
    {
        let s = String::from_utf8_lossy(&out.stdout).trim().to_string();
        if !s.is_empty() {
            return s;
        }
    }
    let secs = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0);
    format!("{secs}")
}

pub fn incident_path(paths: &Paths) -> PathBuf {
    paths.cache_dir.join("last-incident.json")
}

pub fn write_incident(paths: &Paths, report: &IncidentReport) -> io::Result<PathBuf> {
    fs::create_dir_all(&paths.cache_dir)?;
    let path = incident_path(paths);
    let json = format!(
        "{{\n  \"kind\": \"{}\",\n  \"title\": \"{}\",\n  \"summary\": \"{}\",\n  \"failedRef\": \"{}\",\n  \"rollbackRef\": \"{}\",\n  \"compositor\": \"{}\",\n  \"timestamp\": \"{}\",\n  \"log\": \"{}\"\n}}\n",
        escape_json_str(&report.kind),
        escape_json_str(&report.title),
        escape_json_str(&report.summary),
        escape_json_str(&report.failed_ref),
        escape_json_str(&report.rollback_ref),
        escape_json_str(&report.compositor),
        escape_json_str(&report.timestamp),
        escape_json_str(&report.log),
    );
    let tmp = paths
        .cache_dir
        .join(format!(".last-incident.{}.tmp", std::process::id()));
    fs::write(&tmp, json)?;
    fs::rename(&tmp, &path)?;
    Ok(path)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn temp_dir(name: &str) -> PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        let dir = env::temp_dir().join(format!("paisho-env-test-{name}-{}-{nanos}", std::process::id()));
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn test_escape_json_str() {
        let raw = "line1\nline2\t\"quoted\"\\slash\r\x07";
        let escaped = escape_json_str(raw);
        assert_eq!(escaped, "line1\\nline2\\t\\\"quoted\\\"\\\\slash\\r\\u0007");
    }

    #[test]
    fn test_write_incident_produces_valid_fields() {
        let dir = temp_dir("incident");
        let paths = Paths {
            repo_root: dir.clone(),
            shell_dir: dir.join("shell"),
            blackspace_dir: dir.join("paisho/blackspace"),
            cache_dir: dir.join("cache"),
            runtime_dir: dir.join("run"),
        };
        let report = IncidentReport {
            kind: "shell_crash".to_string(),
            title: "Shell failed".to_string(),
            summary: "Bad \"QML\"\nline2".to_string(),
            failed_ref: "abc1234".to_string(),
            rollback_ref: "v1.5".to_string(),
            compositor: "Hyprland (safe)".to_string(),
            timestamp: "2026-11-29T11:00:00Z".to_string(),
            log: "err\ttrace".to_string(),
        };
        let out_path = write_incident(&paths, &report).unwrap();
        let content = fs::read_to_string(out_path).unwrap();
        for key in [
            "\"kind\": \"shell_crash\"",
            "\"title\": \"Shell failed\"",
            "\"summary\": \"Bad \\\"QML\\\"\\nline2\"",
            "\"failedRef\": \"abc1234\"",
            "\"rollbackRef\": \"v1.5\"",
            "\"compositor\": \"Hyprland (safe)\"",
            "\"timestamp\": \"2026-11-29T11:00:00Z\"",
            "\"log\": \"err\\ttrace\"",
        ] {
            assert!(content.contains(key), "missing {key} in:\n{content}");
        }
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn test_resolve_paths_explicit_repo() {
        let dir = temp_dir("resolve");
        fs::create_dir_all(dir.join("shell")).unwrap();
        fs::create_dir_all(dir.join("paisho/blackspace")).unwrap();
        fs::write(dir.join("shell/shell.qml"), "ShellRoot {}").unwrap();
        fs::write(dir.join("paisho/blackspace/shell.qml"), "ShellRoot {}").unwrap();

        let paths = resolve_paths(Some(&dir));
        assert_eq!(paths.repo_root, dir);
        assert_eq!(paths.shell_dir, dir.join("shell"));
        assert_eq!(paths.blackspace_dir, dir.join("paisho/blackspace"));
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn test_repo_root_from_paithosh_marker() {
        let dir = temp_dir("marker");
        let cfg = dir.join("cfg");
        let repo = dir.join("repo");
        fs::create_dir_all(cfg.join("paithosh")).unwrap();
        fs::create_dir_all(repo.join("shell")).unwrap();
        fs::write(repo.join("shell/shell.qml"), "ShellRoot {}").unwrap();
        fs::write(cfg.join("paithosh/repo.path"), format!("{}\n", repo.display())).unwrap();

        assert_eq!(repo_root_from_paithosh_marker_in(&cfg), Some(repo));
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn test_expand_tilde_and_hypr_lua_tilde() {
        let dir = temp_dir("tilde");
        let fake_home = dir.join("home");
        let cfg = fake_home.join(".config");
        let repo = fake_home.join("Projects/paithosh");
        fs::create_dir_all(cfg.join("hypr/config")).unwrap();
        fs::create_dir_all(repo.join("shell")).unwrap();
        fs::write(repo.join("shell/shell.qml"), "ShellRoot {}").unwrap();
        fs::write(
            cfg.join("hypr/config/paithosh.lua"),
            "return {\n  root = \"~/Projects/paithosh\",\n}\n",
        )
        .unwrap();

        assert_eq!(expand_tilde_with_home("~", &fake_home), fake_home);
        assert_eq!(
            expand_tilde_with_home("~/Projects/paithosh", &fake_home),
            repo
        );
        assert_eq!(
            expand_tilde_with_home("/abs/path", &fake_home),
            PathBuf::from("/abs/path")
        );
        assert_eq!(repo_root_from_hypr_lua_in(&cfg, &fake_home), Some(repo));
        let _ = fs::remove_dir_all(&dir);
    }
}
