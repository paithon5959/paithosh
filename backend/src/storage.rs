use std::collections::HashSet;
use std::env;
use std::ffi::CString;
use std::fs;
use std::io::{self, Read, Write};
use std::os::unix::ffi::OsStrExt;
use std::os::unix::fs::MetadataExt;
use std::path::{Component, Path, PathBuf};
use std::process::Command;
use std::time::{SystemTime, UNIX_EPOCH};

use serde::Serialize;
use serde_json::{Value, json};

use crate::util::{home_dir, py_round_decimals, which};

const PROTECTED_DIR_NAMES: &[&str] = &[
    ".git",
    ".hg",
    ".svn",
    ".ssh",
    ".gnupg",
    ".config",
    ".local",
    ".cache",
    ".pki",
    ".mozilla",
    ".thunderbird",
    "node_modules",
    "__pycache__",
    ".venv",
    "venv",
];

const USER_CACHE_KEEP_PREFIXES: &[&str] = &[
    "fontconfig",
    "mesa_shader_cache",
    "nvidia",
    "qtshadercache",
    "hyprland",
    "quickshell",
    "paithosh",
    "mango",
];

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct UserFolder {
    name: String,
    path: String,
    bytes: u64,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct StaleFile {
    name: String,
    path: String,
    rel_path: String,
    parent_dir: String,
    size_bytes: u64,
    age_days: i64,
    ext: String,
    mtime: i64,
}

fn emit_result(payload: &Value) {
    println!("RESULT|{}", serde_json::to_string(payload).unwrap());
    let _ = io::stdout().flush();
}

fn now_secs_f64() -> f64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs_f64())
        .unwrap_or(0.0)
}

fn is_symlink(path: &Path) -> bool {
    fs::symlink_metadata(path)
        .map(|m| m.file_type().is_symlink())
        .unwrap_or(false)
}

fn resolve_strict_false(path: &Path) -> io::Result<PathBuf> {
    let abs = if path.is_absolute() {
        path.to_path_buf()
    } else {
        env::current_dir()?.join(path)
    };
    let mut existing = abs.as_path();
    let mut tail: Vec<std::ffi::OsString> = Vec::new();
    while !existing.exists() {
        if let Some(name) = existing.file_name() {
            tail.push(name.to_os_string());
            if let Some(parent) = existing.parent() {
                existing = parent;
            } else {
                break;
            }
        } else {
            break;
        }
    }
    let mut base = fs::canonicalize(existing).unwrap_or_else(|_| normalize_lexical(existing));
    for seg in tail.into_iter().rev() {
        base.push(seg);
    }
    Ok(normalize_lexical(&base))
}

fn normalize_lexical(path: &Path) -> PathBuf {
    let mut out = PathBuf::new();
    for comp in path.components() {
        match comp {
            Component::Prefix(p) => out.push(p.as_os_str()),
            Component::RootDir => out.push(Component::RootDir.as_os_str()),
            Component::CurDir => {}
            Component::ParentDir => {
                out.pop();
            }
            Component::Normal(s) => out.push(s),
        }
    }
    out
}

fn dir_size(path: &Path, mut seen_inodes: Option<&mut HashSet<(u64, u64)>>, max_depth: usize) -> u64 {
    let Ok(meta) = fs::symlink_metadata(path) else {
        return 0;
    };
    if meta.file_type().is_symlink() || !meta.is_dir() {
        return 0;
    }
    let mut total: u64 = 0;
    let mut stack: Vec<(PathBuf, usize)> = vec![(path.to_path_buf(), 0)];
    while let Some((cur, depth)) = stack.pop() {
        if depth > max_depth {
            continue;
        }
        let Ok(entries) = fs::read_dir(&cur) else {
            continue;
        };
        for entry in entries.flatten() {
            let Ok(ft) = entry.file_type() else {
                continue;
            };
            if ft.is_symlink() {
                continue;
            }
            let Ok(st) = fs::symlink_metadata(entry.path()) else {
                continue;
            };
            if st.is_dir() {
                stack.push((entry.path(), depth + 1));
            } else if st.is_file() {
                if let Some(ref mut seen) = seen_inodes {
                    let key = (st.dev(), st.ino());
                    if !seen.insert(key) {
                        continue;
                    }
                }
                total = total.saturating_add(st.len());
            }
        }
    }
    total
}

fn detect_mount_info(target: &str) -> (String, String) {
    let mut best_mp = "/".to_string();
    let mut best_fs = "unknown".to_string();
    if let Ok(raw) = fs::read("/proc/mounts") {
        let text = String::from_utf8_lossy(&raw);
        for line in text.lines() {
            let mut parts = line.split_whitespace();
            let Some(_dev) = parts.next() else { continue };
            let Some(mp) = parts.next() else { continue };
            let Some(fs_type) = parts.next() else { continue };
            if target.starts_with(mp) && mp.len() >= best_mp.len() {
                best_mp = mp.to_string();
                best_fs = fs_type.to_string();
            }
        }
    }
    (best_mp, best_fs)
}

fn is_protected_path(path: &Path, home: &Path, shell_dir: Option<&Path>) -> bool {
    let Ok(resolved) = resolve_strict_false(path) else {
        return true;
    };
    let Ok(home_res) = resolve_strict_false(home) else {
        return true;
    };

    if resolved == home_res || !resolved.starts_with(&home_res) {
        return true;
    }

    if let Some(sd) = shell_dir
        && let Ok(shell_res) = resolve_strict_false(sd)
        && (resolved == shell_res || resolved.starts_with(&shell_res))
    {
        return true;
    }

    let Ok(rel) = resolved.strip_prefix(&home_res) else {
        return true;
    };
    for comp in rel.components() {
        if let Component::Normal(os) = comp {
            let part = os.to_string_lossy();
            if PROTECTED_DIR_NAMES.contains(&part.as_ref()) || part.starts_with('.') {
                return true;
            }
        }
    }
    false
}

fn py_suffix_ext(name: &str) -> String {
    if let Some(idx) = name.rfind('.')
        && idx > 0
    {
        return name[idx + 1..].to_lowercase();
    }
    String::new()
}

fn scan_stale_files(
    home: &Path,
    stale_days: i64,
    min_mb: i64,
    shell_dir: Option<&Path>,
    limit: usize,
    now_ts: Option<f64>,
) -> Vec<StaleFile> {
    let now = now_ts.unwrap_or_else(now_secs_f64);
    let min_bytes = (min_mb.max(1) as u64) * 1024 * 1024;
    let cutoff_sec = (stale_days.max(1) as f64) * 86400.0;
    let shell_res = shell_dir.and_then(|s| resolve_strict_false(s).ok());
    let home_res = resolve_strict_false(home).unwrap_or_else(|_| home.to_path_buf());

    let mut candidates: Vec<StaleFile> = Vec::new();
    let mut stack: Vec<PathBuf> = vec![home_res.clone()];
    while let Some(cur) = stack.pop() {
        let Ok(entries) = fs::read_dir(&cur) else {
            continue;
        };
        for entry in entries.flatten() {
            let Ok(ft) = entry.file_type() else {
                continue;
            };
            if ft.is_symlink() {
                continue;
            }
            let p = entry.path();
            let name = entry.file_name().to_string_lossy().into_owned();
            if name.starts_with('.') || PROTECTED_DIR_NAMES.contains(&name.as_str()) {
                continue;
            }
            if let Some(ref sr) = shell_res
                && resolve_strict_false(&p).ok().as_ref() == Some(sr)
            {
                continue;
            }
            let Ok(st) = fs::symlink_metadata(&p) else {
                continue;
            };
            if st.is_dir() {
                stack.push(p);
            } else if st.is_file() {
                if st.len() < min_bytes {
                    continue;
                }
                let mtime_f = st.mtime() as f64 + (st.mtime_nsec() as f64) * 1e-9;
                let atime_f = st.atime() as f64 + (st.atime_nsec() as f64) * 1e-9;
                let last_touch = mtime_f.max(atime_f);
                let age_sec = now - last_touch;
                if age_sec < cutoff_sec {
                    continue;
                }
                let age_days = (age_sec / 86400.0).floor() as i64;
                let ext = py_suffix_ext(&name);
                let rel = p
                    .strip_prefix(&home_res)
                    .map(|r| r.to_string_lossy().into_owned())
                    .unwrap_or_default();
                let parent_dir = p
                    .parent()
                    .map(|par| par.to_string_lossy().into_owned())
                    .unwrap_or_default();
                candidates.push(StaleFile {
                    name,
                    path: p.to_string_lossy().into_owned(),
                    rel_path: format!("~/{rel}"),
                    parent_dir,
                    size_bytes: st.len(),
                    age_days: stale_days.max(age_days),
                    ext,
                    mtime: st.mtime(),
                });
            }
        }
    }

    candidates.sort_by(|a, b| b.size_bytes.cmp(&a.size_bytes));
    candidates.truncate(limit);
    candidates
}

fn measure_package_cache_bytes() -> u64 {
    let cands = [
        "/var/cache/libdnf5",
        "/var/cache/dnf",
        "/var/cache/pacman/pkg",
    ];
    let mut total = 0u64;
    for c in cands {
        let p = Path::new(c);
        if p.exists() {
            total = total.saturating_add(dir_size(p, None, 16));
        }
    }
    total
}

fn statvfs_root() -> (u64, u64, u64) {
    let c_path = CString::new("/").unwrap();
    let mut vfs: libc::statvfs = unsafe { std::mem::zeroed() };
    let rc = unsafe { libc::statvfs(c_path.as_ptr(), &mut vfs) };
    if rc != 0 {
        return (0, 0, 0);
    }
    let frsize = vfs.f_frsize as u64;
    let total = (vfs.f_blocks as u64).saturating_mul(frsize);
    let free = (vfs.f_bavail as u64).saturating_mul(frsize);
    let bfree = (vfs.f_bfree as u64).saturating_mul(frsize);
    let used = total.saturating_sub(bfree);
    (total, used, free)
}

fn run_scan(stale_days: i64, min_mb: i64, shell_dir_str: &str) -> Value {
    let home = home_dir();
    let shell_dir = if shell_dir_str.is_empty() {
        None
    } else {
        Some(PathBuf::from(shell_dir_str))
    };

    let (total_bytes, used_bytes, free_bytes) = statvfs_root();
    let (mount_point, fs_type) = detect_mount_info("/");

    let app_paths = [
        PathBuf::from("/opt"),
        PathBuf::from("/var/lib/flatpak"),
        PathBuf::from("/var/lib/snapd"),
        home.join(".local/share/flatpak"),
        home.join(".local/share/Steam"),
        home.join(".local/share/applications"),
        home.join("Applications"),
    ];
    let mut apps_bytes: u64 = app_paths
        .iter()
        .filter(|p| p.exists())
        .map(|p| dir_size(p, None, 16))
        .sum();

    let user_cache_bytes = dir_size(&home.join(".cache"), None, 16)
        .saturating_add(dir_size(&home.join(".local/share/Trash"), None, 16));

    let pkg_cache_bytes = measure_package_cache_bytes();
    let var_tmp_bytes = dir_size(Path::new("/var/tmp"), None, 16);
    let journal_bytes = dir_size(Path::new("/var/log/journal"), None, 16);
    let system_cache_bytes = pkg_cache_bytes
        .saturating_add(var_tmp_bytes)
        .saturating_add(journal_bytes);
    let mut tmp_cache_bytes = user_cache_bytes.saturating_add(system_cache_bytes);

    let shell_bytes = match shell_dir.as_ref() {
        Some(sd) if sd.exists() => dir_size(sd, None, 16),
        _ => 0,
    };

    let mut user_folders: Vec<UserFolder> = Vec::new();
    let mut user_docs_bytes: u64 = 0;
    if let Ok(entries) = fs::read_dir(&home) {
        for entry in entries.flatten() {
            let Ok(ft) = entry.file_type() else {
                continue;
            };
            if ft.is_symlink() {
                continue;
            }
            let name = entry.file_name().to_string_lossy().into_owned();
            if name.starts_with('.') || name == "Applications" {
                continue;
            }
            let p = entry.path();
            let Ok(st) = fs::symlink_metadata(&p) else {
                continue;
            };
            if st.is_dir() {
                let sz = dir_size(&p, None, 16);
                user_docs_bytes = user_docs_bytes.saturating_add(sz);
                if sz > 0 {
                    user_folders.push(UserFolder {
                        name,
                        path: p.to_string_lossy().into_owned(),
                        bytes: sz,
                    });
                }
            } else if st.is_file() {
                user_docs_bytes = user_docs_bytes.saturating_add(st.len());
            }
        }
    }

    user_folders.sort_by(|a, b| b.bytes.cmp(&a.bytes));
    user_folders.truncate(6);

    let accounted_non_os = apps_bytes
        .saturating_add(tmp_cache_bytes)
        .saturating_add(user_docs_bytes);
    if accounted_non_os > used_bytes && accounted_non_os > 0 {
        let scale = (used_bytes as f64) / (accounted_non_os as f64);
        apps_bytes = ((apps_bytes as f64) * scale) as u64;
        tmp_cache_bytes = ((tmp_cache_bytes as f64) * scale) as u64;
        user_docs_bytes = used_bytes.saturating_sub(apps_bytes.saturating_add(tmp_cache_bytes));
    }
    let os_shell_bytes = used_bytes.saturating_sub(
        apps_bytes
            .saturating_add(tmp_cache_bytes)
            .saturating_add(user_docs_bytes),
    );

    let denom = total_bytes.max(1) as f64;
    let pct = |v: u64| py_round_decimals(((v as f64) / denom) * 100.0, 1);

    let categories = json!([
        {
            "key": "apps",
            "label": "Apps",
            "bytes": apps_bytes,
            "pct": pct(apps_bytes),
            "detail": "Flatpak, /opt, Steam & local apps",
            "iconName": "grid",
        },
        {
            "key": "os",
            "label": "OS & Shell",
            "bytes": os_shell_bytes,
            "pct": pct(os_shell_bytes),
            "detail": "System root, kernel & Paithosh shell",
            "iconName": "terminal",
        },
        {
            "key": "cache",
            "label": "Tmp & Cache",
            "bytes": tmp_cache_bytes,
            "pct": pct(tmp_cache_bytes),
            "detail": "User cache, Trash, pkg cache & journal",
            "iconName": "archive",
        },
        {
            "key": "docs",
            "label": "User Documents",
            "bytes": user_docs_bytes,
            "pct": pct(user_docs_bytes),
            "detail": "Home directories & personal files",
            "iconName": "folder",
        },
    ]);

    let stale_files = scan_stale_files(&home, stale_days, min_mb, shell_dir.as_deref(), 100, None);
    let stale_total_bytes: u64 = stale_files.iter().map(|i| i.size_bytes).sum();

    json!({
        "ok": true,
        "mountPoint": mount_point,
        "fsType": fs_type,
        "totalBytes": total_bytes,
        "usedBytes": used_bytes,
        "freeBytes": free_bytes,
        "usedPct": pct(used_bytes),
        "shellBytes": shell_bytes,
        "userCacheBytes": user_cache_bytes,
        "systemCacheBytes": system_cache_bytes,
        "categories": categories,
        "userFolders": user_folders,
        "staleFiles": stale_files,
        "staleTotalBytes": stale_total_bytes,
        "staleDays": stale_days,
        "minMb": min_mb,
    })
}

fn clean_user_cache(home: &Path) -> Value {
    let mut freed: u64 = 0;
    let mut removed: u64 = 0;
    let mut errors: Vec<String> = Vec::new();

    let cache_dir = home.join(".cache");
    if cache_dir.exists() {
        match fs::read_dir(&cache_dir) {
            Ok(entries) => {
                for entry in entries.flatten() {
                    let name = entry.file_name().to_string_lossy().into_owned();
                    if USER_CACHE_KEEP_PREFIXES.iter().any(|pref| name.starts_with(pref)) {
                        continue;
                    }
                    let p = entry.path();
                    let Ok(st) = fs::symlink_metadata(&p) else {
                        continue;
                    };
                    if st.file_type().is_symlink() || st.is_file() {
                        let sz = st.len();
                        match fs::remove_file(&p) {
                            Ok(()) => {
                                freed = freed.saturating_add(sz);
                                removed += 1;
                            }
                            Err(e) => errors.push(format!("{name}: {e}")),
                        }
                    } else if st.is_dir() {
                        let sz = dir_size(&p, None, 16);
                        match fs::remove_dir_all(&p) {
                            Ok(()) => {
                                freed = freed.saturating_add(sz);
                                removed += 1;
                            }
                            Err(e) => errors.push(format!("{name}: {e}")),
                        }
                    }
                }
            }
            Err(e) => errors.push(e.to_string()),
        }
    }

    for sub in ["files", "info"] {
        let tdir = home.join(".local/share/Trash").join(sub);
        if tdir.exists() {
            match fs::read_dir(&tdir) {
                Ok(entries) => {
                    for entry in entries.flatten() {
                        let name = entry.file_name().to_string_lossy().into_owned();
                        let p = entry.path();
                        let Ok(st) = fs::symlink_metadata(&p) else {
                            continue;
                        };
                        if st.is_dir() && !st.file_type().is_symlink() {
                            let sz = dir_size(&p, None, 16);
                            match fs::remove_dir_all(&p) {
                                Ok(()) => {
                                    freed = freed.saturating_add(sz);
                                    removed += 1;
                                }
                                Err(e) => errors.push(format!("Trash/{sub}/{name}: {e}")),
                            }
                        } else {
                            let sz = st.len();
                            match fs::remove_file(&p) {
                                Ok(()) => {
                                    freed = freed.saturating_add(sz);
                                    removed += 1;
                                }
                                Err(e) => errors.push(format!("Trash/{sub}/{name}: {e}")),
                            }
                        }
                    }
                }
                Err(e) => errors.push(e.to_string()),
            }
        }
    }

    errors.truncate(10);
    json!({
        "ok": true,
        "scope": "user",
        "freedBytes": freed,
        "removedCount": removed,
        "errors": errors,
    })
}

fn clean_system_cache() -> Value {
    if unsafe { libc::geteuid() } != 0 {
        return json!({
            "ok": false,
            "error": "Root privileges required for system cache cleanup"
        });
    }

    let before_bytes = measure_package_cache_bytes()
        .saturating_add(dir_size(Path::new("/var/tmp"), None, 16))
        .saturating_add(dir_size(Path::new("/var/log/journal"), None, 16));
    let mut ran: Vec<&'static str> = Vec::new();
    let mut errors: Vec<String> = Vec::new();

    if which("dnf5").is_some() {
        ran.push("dnf5 clean all");
        if let Ok(out) = Command::new("dnf5").args(["clean", "all"]).output()
            && !out.status.success()
        {
            let err = String::from_utf8_lossy(&out.stderr).trim().to_string();
            if !err.is_empty() {
                errors.push(err);
            }
        }
    } else if which("dnf").is_some() {
        ran.push("dnf clean all");
        if let Ok(out) = Command::new("dnf").args(["clean", "all"]).output()
            && !out.status.success()
        {
            let err = String::from_utf8_lossy(&out.stderr).trim().to_string();
            if !err.is_empty() {
                errors.push(err);
            }
        }
    } else if which("pacman").is_some() {
        ran.push("pacman -Sc");
        if let Ok(out) = Command::new("pacman").args(["-Sc", "--noconfirm"]).output()
            && !out.status.success()
        {
            let err = String::from_utf8_lossy(&out.stderr).trim().to_string();
            if !err.is_empty() {
                errors.push(err);
            }
        }
    }

    if which("journalctl").is_some() {
        ran.push("journalctl --vacuum-time=7d");
        if let Ok(out) = Command::new("journalctl").args(["--vacuum-time=7d"]).output()
            && !out.status.success()
        {
            let err = String::from_utf8_lossy(&out.stderr).trim().to_string();
            if !err.is_empty() {
                errors.push(err);
            }
        }
    }

    let now = now_secs_f64();
    let var_tmp = Path::new("/var/tmp");
    if var_tmp.exists()
        && let Ok(entries) = fs::read_dir(var_tmp)
    {
        for entry in entries.flatten() {
            let Ok(ft) = entry.file_type() else { continue };
            if ft.is_symlink() {
                continue;
            }
            let Ok(st) = fs::symlink_metadata(entry.path()) else { continue };
            if st.is_file() && (now - (st.mtime() as f64)) > 86400.0 {
                let _ = fs::remove_file(entry.path());
            }
        }
    }

    let after_bytes = measure_package_cache_bytes()
        .saturating_add(dir_size(Path::new("/var/tmp"), None, 16))
        .saturating_add(dir_size(Path::new("/var/log/journal"), None, 16));
    let freed = before_bytes.saturating_sub(after_bytes);
    errors.truncate(10);

    json!({
        "ok": true,
        "scope": "system",
        "freedBytes": freed,
        "commands": ran,
        "errors": errors,
    })
}

fn percent_encode_path(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for &b in s.as_bytes() {
        if b.is_ascii_alphanumeric() || matches!(b, b'_' | b'.' | b'-' | b'~' | b'/') {
            out.push(b as char);
        } else {
            out.push_str(&format!("%{b:02X}"));
        }
    }
    out
}

fn split_stem_suffix(name: &str) -> (&str, &str) {
    if let Some(idx) = name.rfind('.')
        && idx > 0
    {
        return (&name[..idx], &name[idx..]);
    }
    (name, "")
}

fn move_to_trash(path: &Path, home: &Path) -> io::Result<()> {
    if which("gio").is_some()
        && let Ok(out) = Command::new("gio").arg("trash").arg(path).output()
        && out.status.success()
    {
        return Ok(());
    }

    let trash_root = home.join(".local/share/Trash");
    let files_dir = trash_root.join("files");
    let info_dir = trash_root.join("info");
    fs::create_dir_all(&files_dir)?;
    fs::create_dir_all(&info_dir)?;

    let base = path
        .file_name()
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_else(|| "file".to_string());
    let (stem, suf) = split_stem_suffix(&base);
    let mut dest_name = base.clone();
    let mut counter = 1u64;
    while files_dir.join(&dest_name).exists() || info_dir.join(format!("{dest_name}.trashinfo")).exists() {
        dest_name = format!("{stem}.{counter}{suf}");
        counter += 1;
    }

    let tn = crate::util::local_time_now();
    let ts = format!(
        "{:04}-{:02}-{:02}T{:02}:{:02}:{:02}",
        tn.year, tn.month, tn.day, tn.hour, tn.minute, tn.second
    );
    let resolved = resolve_strict_false(path)?;
    let quoted = percent_encode_path(&resolved.to_string_lossy());
    let info_content = format!("[Trash Info]\nPath={quoted}\nDeletionDate={ts}\n");
    fs::write(info_dir.join(format!("{dest_name}.trashinfo")), info_content.as_bytes())?;

    let target_file = files_dir.join(&dest_name);
    if let Err(err) = fs::rename(path, &target_file) {
        if err.raw_os_error() == Some(libc::EXDEV) {
            fs::copy(path, &target_file)?;
            fs::remove_file(path)?;
        } else {
            return Err(err);
        }
    }
    Ok(())
}

fn shred_files(paths: &[String], mode: &str, home: &Path, shell_dir: Option<&Path>) -> Value {
    let mut freed: u64 = 0;
    let mut removed: u64 = 0;
    let mut skipped: Vec<String> = Vec::new();

    for raw in paths {
        let p = Path::new(raw);
        if is_symlink(p) || !p.exists() {
            skipped.push(format!("{raw} (missing or symlink)"));
            continue;
        }
        let st = match fs::symlink_metadata(p) {
            Ok(s) => s,
            Err(e) => {
                skipped.push(format!("{raw} ({e})"));
                continue;
            }
        };
        if !st.is_file() {
            skipped.push(format!("{raw} (not a regular file)"));
            continue;
        }
        if is_protected_path(p, home, shell_dir) {
            skipped.push(format!("{raw} (protected path)"));
            continue;
        }
        let sz = st.len();
        let res = if mode == "permanent" {
            fs::remove_file(p)
        } else {
            move_to_trash(p, home)
        };
        match res {
            Ok(()) => {
                freed = freed.saturating_add(sz);
                removed += 1;
            }
            Err(e) => skipped.push(format!("{raw} ({e})")),
        }
    }

    skipped.truncate(10);
    json!({
        "ok": true,
        "mode": mode,
        "freedBytes": freed,
        "removedCount": removed,
        "skipped": skipped,
    })
}

fn run_self_test() -> i32 {
    let pid = unsafe { libc::getpid() };
    let tmp = env::temp_dir().join(format!("paithosh-storage-selftest-{pid}"));
    let _ = fs::remove_dir_all(&tmp);
    let fake_home = tmp.join("home");
    let docs = fake_home.join("Documents");
    let prot = fake_home.join(".config");
    fs::create_dir_all(&docs).unwrap();
    fs::create_dir_all(&prot).unwrap();

    let two_mb = vec![b'x'; 2 * 1024 * 1024];
    let old_big = docs.join("old_archive.bin");
    fs::write(&old_big, &two_mb).unwrap();
    let old_ts = (now_secs_f64() - (45.0 * 86400.0)) as libc::time_t;
    set_utime(&old_big, old_ts);

    let recent_big = docs.join("recent_video.bin");
    fs::write(&recent_big, vec![b'y'; 2 * 1024 * 1024]).unwrap();

    let small_old = docs.join("tiny.txt");
    fs::write(&small_old, vec![b'z'; 128]).unwrap();
    set_utime(&small_old, old_ts);

    let hidden_old = prot.join("secret.bin");
    fs::write(&hidden_old, vec![b's'; 2 * 1024 * 1024]).unwrap();
    set_utime(&hidden_old, old_ts);

    let sym = docs.join("link.bin");
    std::os::unix::fs::symlink(&old_big, &sym).unwrap();

    let found = scan_stale_files(&fake_home, 30, 1, None, 100, None);
    assert_eq!(found.len(), 1);
    assert_eq!(found[0].name, "old_archive.bin");

    let res_prot = shred_files(
        &[hidden_old.to_string_lossy().into_owned(), sym.to_string_lossy().into_owned()],
        "permanent",
        &fake_home,
        None,
    );
    assert_eq!(res_prot["removedCount"], 0);
    assert!(hidden_old.exists());

    let res_trash = shred_files(
        &[old_big.to_string_lossy().into_owned()],
        "trash",
        &fake_home,
        None,
    );
    assert_eq!(res_trash["removedCount"], 1);
    assert!(!old_big.exists());
    assert!(fake_home.join(".local/share/Trash/files/old_archive.bin").exists() || which("gio").is_some());

    let res_perm = shred_files(
        &[recent_big.to_string_lossy().into_owned()],
        "permanent",
        &fake_home,
        None,
    );
    assert_eq!(res_perm["removedCount"], 1);
    assert!(!recent_big.exists());

    let _ = fs::remove_dir_all(&tmp);
    println!("SELF-TEST PASSED");
    0
}

fn set_utime(path: &Path, ts: libc::time_t) {
    let Ok(c) = CString::new(path.as_os_str().as_bytes()) else {
        return;
    };
    let times = [
        libc::timespec { tv_sec: ts, tv_nsec: 0 },
        libc::timespec { tv_sec: ts, tv_nsec: 0 },
    ];
    unsafe {
        libc::utimensat(libc::AT_FDCWD, c.as_ptr(), times.as_ptr(), 0);
    }
}

pub fn run(args: &[String]) -> i32 {
    if args.iter().any(|a| a == "--self-test") {
        return run_self_test();
    }
    if args.is_empty() {
        return 1;
    }
    match args[0].as_str() {
        "scan" => {
            let mut stale_days = 30i64;
            let mut min_mb = 50i64;
            let mut shell_dir = String::new();
            let mut i = 1;
            while i < args.len() {
                match args[i].as_str() {
                    "--stale-days" if i + 1 < args.len() => {
                        stale_days = args[i + 1].parse().unwrap_or(30);
                        i += 2;
                    }
                    "--min-mb" if i + 1 < args.len() => {
                        min_mb = args[i + 1].parse().unwrap_or(50);
                        i += 2;
                    }
                    "--shell-dir" if i + 1 < args.len() => {
                        shell_dir = args[i + 1].clone();
                        i += 2;
                    }
                    _ => return 2,
                }
            }
            emit_result(&run_scan(stale_days, min_mb, &shell_dir));
            0
        }
        "clean-cache" => {
            let mut scope = String::new();
            let mut i = 1;
            while i < args.len() {
                match args[i].as_str() {
                    "--scope" if i + 1 < args.len() => {
                        scope = args[i + 1].clone();
                        i += 2;
                    }
                    _ => return 2,
                }
            }
            match scope.as_str() {
                "user" => {
                    emit_result(&clean_user_cache(&home_dir()));
                    0
                }
                "system" => {
                    emit_result(&clean_system_cache());
                    0
                }
                _ => 2,
            }
        }
        "shred-files" => {
            let mut mode = "trash".to_string();
            let mut shell_dir = String::new();
            let mut i = 1;
            while i < args.len() {
                match args[i].as_str() {
                    "--mode" if i + 1 < args.len() => {
                        mode = args[i + 1].clone();
                        i += 2;
                    }
                    "--shell-dir" if i + 1 < args.len() => {
                        shell_dir = args[i + 1].clone();
                        i += 2;
                    }
                    _ => return 2,
                }
            }
            if mode != "trash" && mode != "permanent" {
                return 2;
            }
            let mut raw_stdin = String::new();
            let _ = io::stdin().read_to_string(&mut raw_stdin);
            let trimmed = raw_stdin.trim();
            let paths: Vec<String> = if trimmed.is_empty() {
                Vec::new()
            } else {
                match serde_json::from_str::<Value>(trimmed) {
                    Ok(Value::Array(arr)) => arr
                        .into_iter()
                        .map(|v| match v {
                            Value::String(s) => s,
                            other => other.to_string(),
                        })
                        .collect(),
                    Ok(_) => Vec::new(),
                    Err(_) => {
                        emit_result(&json!({"ok": false, "error": "Invalid JSON file list"}));
                        return 1;
                    }
                }
            };
            let sd = if shell_dir.is_empty() {
                None
            } else {
                Some(PathBuf::from(shell_dir))
            };
            emit_result(&shred_files(&paths, &mode, &home_dir(), sd.as_deref()));
            0
        }
        _ => 2,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn storage_self_test() {
        assert_eq!(run_self_test(), 0);
    }
}
