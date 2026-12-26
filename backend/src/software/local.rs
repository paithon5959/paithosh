use std::env;
use std::fs;
use std::io::{Read, Seek, SeekFrom};
use std::path::{Component, Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::{Duration};
use crate::util;

use super::*;

pub(super) fn local_apps_dir() -> PathBuf {
    if let Ok(xdg) = env::var("XDG_CONFIG_HOME") {
        let trimmed = xdg.trim();
        if !trimmed.is_empty() {
            return PathBuf::from(trimmed).join("paithosh").join("apps");
        }
    }
    util::home_dir()
        .join(".config")
        .join("paithosh")
        .join("apps")
}

pub(super) fn user_applications_dir() -> PathBuf {
    if let Ok(xdg) = env::var("XDG_DATA_HOME") {
        let trimmed = xdg.trim();
        if !trimmed.is_empty() {
            return PathBuf::from(trimmed).join("applications");
        }
    }
    util::home_dir()
        .join(".local")
        .join("share")
        .join("applications")
}

pub fn is_valid_local_app_id(id: &str) -> bool {
    if id.is_empty() || id.len() > 48 {
        return false;
    }
    let mut chars = id.chars();
    match chars.next() {
        Some(c) if c.is_ascii_lowercase() || c.is_ascii_digit() => {}
        _ => return false,
    }
    chars.all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '-' || c == '_')
}

fn strip_executable_suffix(name: &str) -> &str {
    let lower = name.to_lowercase();
    for ext in [".appimage", ".sh", ".bin", ".run", ".exe"] {
        if lower.ends_with(ext) && name.len() > ext.len() {
            return &name[..name.len() - ext.len()];
        }
    }
    name
}

fn slugify_app_name(raw: &str) -> String {
    let base = strip_executable_suffix(raw.trim());
    let mut out = String::new();
    let mut last_dash = false;
    for ch in base.chars() {
        if ch.is_ascii_alphanumeric() {
            out.push(ch.to_ascii_lowercase());
            last_dash = false;
        } else if !last_dash && !out.is_empty() {
            out.push('-');
            last_dash = true;
        }
    }
    while out.ends_with('-') {
        out.pop();
    }
    if out.len() > 48 {
        out.truncate(48);
        while out.ends_with('-') {
            out.pop();
        }
    }
    if out.is_empty() || !out.chars().next().map(|c| c.is_ascii_alphanumeric()).unwrap_or(false) {
        "local-app".to_string()
    } else {
        out
    }
}

fn humanize_app_name(raw: &str) -> String {
    let base = strip_executable_suffix(raw.trim());
    let parts: Vec<String> = base
        .split(|c: char| c == '-' || c == '_' || c == '.' || c.is_whitespace())
        .filter(|s| !s.is_empty())
        .map(|w| {
            let mut chars = w.chars();
            match chars.next() {
                Some(first) => format!("{}{}", first.to_uppercase(), chars.as_str()),
                None => String::new(),
            }
        })
        .collect();
    if parts.is_empty() {
        "Local App".to_string()
    } else {
        parts.join(" ")
    }
}

pub(super) fn find_elf_payload_offset(path: &Path) -> Option<u64> {
    let mut f = fs::File::open(path).ok()?;
    let file_len = f.metadata().ok()?.len();
    if file_len < 64 {
        return None;
    }
    let mut hdr = [0u8; 64];
    f.read_exact(&mut hdr).ok()?;
    if &hdr[0..4] != b"\x7fELF" {
        return None;
    }
    let ei_class = hdr[4];
    let is_le = match hdr[5] {
        1 => true,
        2 => false,
        _ => return None,
    };
    let rd_u16 = |b: &[u8]| {
        let a = [b[0], b[1]];
        if is_le { u16::from_le_bytes(a) } else { u16::from_be_bytes(a) }
    };
    let rd_u32 = |b: &[u8]| {
        let a = [b[0], b[1], b[2], b[3]];
        if is_le { u32::from_le_bytes(a) } else { u32::from_be_bytes(a) }
    };
    let rd_u64 = |b: &[u8]| {
        let a = [b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7]];
        if is_le { u64::from_le_bytes(a) } else { u64::from_be_bytes(a) }
    };

    let mut max_end = 0u64;
    match ei_class {
        1 => {
            // ELF32
            let e_phoff = u64::from(rd_u32(&hdr[28..32]));
            let e_shoff = u64::from(rd_u32(&hdr[32..36]));
            let e_phentsize = u64::from(rd_u16(&hdr[42..44]));
            let e_phnum = u64::from(rd_u16(&hdr[44..46]));
            let e_shentsize = u64::from(rd_u16(&hdr[46..48]));
            let e_shnum = u64::from(rd_u16(&hdr[48..50]));
            if e_shoff > 0 && e_shnum > 0 {
                let sh_end = e_shoff.checked_add(e_shentsize.checked_mul(e_shnum)?)?;
                max_end = max_end.max(sh_end);
            }
            if e_phoff > 0 && e_phnum > 0 && e_phentsize >= 32 {
                let ph_table_end = e_phoff.checked_add(e_phentsize.checked_mul(e_phnum)?)?;
                max_end = max_end.max(ph_table_end);
                let mut ph = [0u8; 32];
                for i in 0..e_phnum.min(4096) {
                    let off = e_phoff.checked_add(i.checked_mul(e_phentsize)?)?;
                    if off.checked_add(32)? > file_len {
                        return None;
                    }
                    f.seek(SeekFrom::Start(off)).ok()?;
                    f.read_exact(&mut ph).ok()?;
                    let p_offset = u64::from(rd_u32(&ph[4..8]));
                    let p_filesz = u64::from(rd_u32(&ph[16..20]));
                    max_end = max_end.max(p_offset.checked_add(p_filesz)?);
                }
            }
        }
        2 => {
            // ELF64
            let e_phoff = rd_u64(&hdr[32..40]);
            let e_shoff = rd_u64(&hdr[40..48]);
            let e_phentsize = u64::from(rd_u16(&hdr[54..56]));
            let e_phnum = u64::from(rd_u16(&hdr[56..58]));
            let e_shentsize = u64::from(rd_u16(&hdr[58..60]));
            let e_shnum = u64::from(rd_u16(&hdr[60..62]));
            if e_shoff > 0 && e_shnum > 0 {
                let sh_end = e_shoff.checked_add(e_shentsize.checked_mul(e_shnum)?)?;
                max_end = max_end.max(sh_end);
            }
            if e_phoff > 0 && e_phnum > 0 && e_phentsize >= 56 {
                let ph_table_end = e_phoff.checked_add(e_phentsize.checked_mul(e_phnum)?)?;
                max_end = max_end.max(ph_table_end);
                let mut ph = [0u8; 56];
                for i in 0..e_phnum.min(4096) {
                    let off = e_phoff.checked_add(i.checked_mul(e_phentsize)?)?;
                    if off.checked_add(56)? > file_len {
                        return None;
                    }
                    f.seek(SeekFrom::Start(off)).ok()?;
                    f.read_exact(&mut ph).ok()?;
                    let p_offset = rd_u64(&ph[8..16]);
                    let p_filesz = rd_u64(&ph[32..40]);
                    max_end = max_end.max(p_offset.checked_add(p_filesz)?);
                }
            }
        }
        _ => return None,
    }

    if max_end == 0 || max_end.checked_add(4)? > file_len {
        return None;
    }
    let mut magic = [0u8; 4];
    f.seek(SeekFrom::Start(max_end)).ok()?;
    f.read_exact(&mut magic).ok()?;
    if &magic == b"hsqs" {
        Some(max_end)
    } else {
        None
    }
}

fn contained_regular_file(root_real: &Path, cand: &Path) -> Option<PathBuf> {
    let meta = fs::symlink_metadata(cand).ok()?;
    if !meta.file_type().is_symlink() && !meta.is_file() {
        return None;
    }
    let real = fs::canonicalize(cand).ok()?;
    if real == root_real || !real.starts_with(root_real) {
        return None;
    }
    let real_meta = fs::metadata(&real).ok()?;
    if !real_meta.is_file() || real_meta.len() == 0 {
        return None;
    }
    Some(real)
}

pub(super) fn sanitize_desktop_value(raw: &str) -> String {
    raw.replace(['\r', '\n'], " ").trim().to_string()
}

pub(super) fn escape_desktop_exec_arg(arg: &str) -> String {
    let mut out = String::with_capacity(arg.len());
    for ch in arg.chars() {
        match ch {
            '\r' | '\n' => continue,
            '\\' => out.push_str("\\\\"),
            '"' => out.push_str("\\\""),
            '$' => out.push_str("\\$"),
            '`' => out.push_str("\\`"),
            '%' => out.push_str("%%"),
            _ => out.push(ch),
        }
    }
    out
}

fn extract_appimage_metadata(
    exec_path: &Path,
    app_dir: &Path,
) -> (Option<String>, Option<String>, Option<String>, Option<String>) {
    let is_appimage = exec_path
        .file_name()
        .and_then(|s| s.to_str())
        .map(|s| s.to_lowercase().ends_with(".appimage"))
        .unwrap_or(false);
    if !is_appimage {
        return (None, None, None, None);
    }

    // Never execute untrusted AppImage binaries; inspect the embedded SquashFS with unsquashfs.
    let Some(offset) = find_elf_payload_offset(exec_path) else {
        return (None, None, None, None);
    };
    let Some(unsquashfs) = util::which("unsquashfs") else {
        return (None, None, None, None);
    };

    let tmp_dir = env::temp_dir().join(format!(
        "paithosh-appimage-{}-{}",
        std::process::id(),
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0)
    ));
    if fs::create_dir_all(&tmp_dir).is_err() {
        return (None, None, None, None);
    }

    let root = tmp_dir.join("squashfs-root");
    let offset_str = offset.to_string();
    let dest_str = root.to_string_lossy().to_string();
    let mut cmd = Command::new(&unsquashfs);
    cmd.args(["-o", &offset_str, "-d", &dest_str, "-no-progress"])
        .arg(exec_path)
        .args(["*.desktop", ".DirIcon", "usr/share/icons"])
        .stdin(Stdio::null());
    let _ = run_command_bounded(cmd, Duration::from_secs(8));

    let Ok(root_real) = fs::canonicalize(&root) else {
        let _ = fs::remove_dir_all(&tmp_dir);
        return (None, None, None, None);
    };

    let mut name: Option<String> = None;
    let mut comment: Option<String> = None;
    let mut categories: Option<String> = None;
    let mut icon_key: Option<String> = None;

    if let Ok(entries) = fs::read_dir(&root_real) {
        for ent in entries.flatten() {
            let p = ent.path();
            if p.extension().and_then(|e| e.to_str()) == Some("desktop")
                && let Some(safe_desktop) = contained_regular_file(&root_real, &p)
            {
                if let Ok(text) = fs::read_to_string(&safe_desktop) {
                    let mut in_entry = false;
                    for raw_line in text.lines() {
                        let line = raw_line.trim();
                        if line.starts_with('[') && line.ends_with(']') {
                            in_entry = line == "[Desktop Entry]";
                            continue;
                        }
                        if !in_entry {
                            continue;
                        }
                        if let Some((k, v)) = line.split_once('=') {
                            let val = v.trim();
                            if val.is_empty() {
                                continue;
                            }
                            match k.trim() {
                                "Name" if name.is_none() => name = Some(val.to_string()),
                                "Comment" if comment.is_none() => comment = Some(val.to_string()),
                                "Categories" if categories.is_none() => {
                                    categories = Some(val.to_string())
                                }
                                "Icon" if icon_key.is_none() => icon_key = Some(val.to_string()),
                                _ => {}
                            }
                        }
                    }
                }
                break;
            }
        }
    }

    let mut icon_path: Option<String> = None;
    let mut candidates: Vec<PathBuf> = Vec::new();
    let dir_icon = root_real.join(".DirIcon");
    if dir_icon.exists() || fs::symlink_metadata(&dir_icon).is_ok() {
        candidates.push(dir_icon);
    }
    if let Some(ref ik) = icon_key {
        let safe_key = Path::new(ik);
        if !safe_key.is_absolute()
            && !safe_key.components().any(|c| matches!(c, Component::ParentDir))
        {
            candidates.push(root_real.join(format!("{ik}.svg")));
            candidates.push(root_real.join(format!("{ik}.png")));
        }
    }
    if let Ok(entries) = fs::read_dir(&root_real) {
        for ent in entries.flatten() {
            let p = ent.path();
            if let Some(ext) = p.extension().and_then(|e| e.to_str()) {
                let ext_l = ext.to_lowercase();
                if ext_l == "svg" || ext_l == "png" {
                    candidates.push(p);
                }
            }
        }
    }

    for cand in candidates {
        if let Some(safe_file) = contained_regular_file(&root_real, &cand) {
            let ext = safe_file
                .extension()
                .and_then(|e| e.to_str())
                .map(|e| e.to_lowercase())
                .filter(|e| e == "svg" || e == "png")
                .unwrap_or_else(|| "png".to_string());
            let dest_icon = app_dir.join(format!("icon.{ext}"));
            if fs::copy(&safe_file, &dest_icon).is_ok() {
                icon_path = Some(dest_icon.to_string_lossy().to_string());
                break;
            }
        }
    }

    let _ = fs::remove_dir_all(&tmp_dir);
    (name, comment, categories, icon_path)
}

fn refresh_desktop_database(desktop_root: &Path) {
    let _ = Command::new("update-desktop-database")
        .arg(desktop_root)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();
}

fn unquote_exec_path(exec_val: &str) -> String {
    let trimmed = exec_val.trim();
    if let Some(rest) = trimmed.strip_prefix('"') {
        if let Some(end) = rest.find('"') {
            return rest[..end].to_string();
        }
    }
    trimmed
        .split_whitespace()
        .next()
        .unwrap_or("")
        .to_string()
}

pub(super) fn add_local_app_in(
    src_path: &Path,
    apps_root: &Path,
    desktop_root: &Path,
) -> Result<LocalAppEntry, String> {
    if !src_path.exists() {
        return Err(format!("file not found: {}", src_path.display()));
    }
    let src_meta = fs::metadata(src_path)
        .map_err(|e| format!("failed to inspect {}: {e}", src_path.display()))?;
    if !src_meta.is_file() {
        return Err("dropped item must be a regular file, not a directory".to_string());
    }

    let file_name = src_path
        .file_name()
        .and_then(|s| s.to_str())
        .ok_or_else(|| "invalid file name".to_string())?
        .to_string();
    let slug = slugify_app_name(&file_name);
    let fallback_name = humanize_app_name(&file_name);

    let app_dir = apps_root.join(&slug);
    fs::create_dir_all(&app_dir)
        .map_err(|e| format!("failed to create {}: {e}", app_dir.display()))?;
    fs::create_dir_all(desktop_root)
        .map_err(|e| format!("failed to create {}: {e}", desktop_root.display()))?;

    let dest_exec = app_dir.join(&file_name);
    let tmp_exec = app_dir.join(format!(".{file_name}.tmp-{}", std::process::id()));
    fs::copy(src_path, &tmp_exec)
        .map_err(|e| format!("failed to copy file to {}: {e}", dest_exec.display()))?;

    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let perms = fs::Permissions::from_mode(0o755);
        fs::set_permissions(&tmp_exec, perms)
            .map_err(|e| format!("failed to mark executable: {e}"))?;
    }

    fs::rename(&tmp_exec, &dest_exec)
        .map_err(|e| format!("failed to finalize {}: {e}", dest_exec.display()))?;

    let (ext_name, ext_comment, ext_cats, ext_icon) =
        extract_appimage_metadata(&dest_exec, &app_dir);

    let safe_file_name = sanitize_desktop_value(&file_name);
    let display_name = sanitize_desktop_value(&ext_name.unwrap_or(fallback_name));
    let summary = sanitize_desktop_value(
        &ext_comment.unwrap_or_else(|| format!("Local executable ({safe_file_name})")),
    );
    let raw_cats = sanitize_desktop_value(&ext_cats.unwrap_or_else(|| "Utility;".to_string()));
    let category = map_desktop_category(&raw_cats);
    let icon = sanitize_desktop_value(
        &ext_icon.unwrap_or_else(|| "application-x-executable".to_string()),
    );

    let desktop_path = desktop_root.join(format!("paithosh-app-{slug}.desktop"));
    let exec_str = dest_exec.to_string_lossy().to_string();
    let escaped_exec = escape_desktop_exec_arg(&exec_str);
    let desktop_content = format!(
        "[Desktop Entry]\n\
         Type=Application\n\
         Name={display_name}\n\
         Comment={summary}\n\
         Exec=\"{escaped_exec}\" %U\n\
         Icon={icon}\n\
         Terminal=false\n\
         Categories={raw_cats}\n\
         X-Paithosh-Managed=true\n\
         X-Paithosh-AppId={slug}\n"
    );
    fs::write(&desktop_path, desktop_content)
        .map_err(|e| format!("failed to write {}: {e}", desktop_path.display()))?;

    refresh_desktop_database(desktop_root);

    let size_bytes = fs::metadata(&dest_exec).map(|m| m.len()).unwrap_or(0);
    Ok(LocalAppEntry {
        id: slug,
        name: display_name,
        summary,
        exec_path: exec_str,
        desktop_path: desktop_path.to_string_lossy().to_string(),
        icon,
        category,
        file_name,
        size_bytes,
        source: "local".to_string(),
        installed: true,
    })
}

pub(super) fn list_local_apps_in(_apps_root: &Path, desktop_root: &Path) -> Vec<LocalAppEntry> {
    let mut out = Vec::new();
    let entries = match fs::read_dir(desktop_root) {
        Ok(e) => e,
        Err(_) => return out,
    };
    for ent in entries.flatten() {
        let p = ent.path();
        let fname = match p.file_name().and_then(|s| s.to_str()) {
            Some(s) if s.starts_with("paithosh-app-") && s.ends_with(".desktop") => s,
            _ => continue,
        };
        let text = match fs::read_to_string(&p) {
            Ok(t) => t,
            Err(_) => continue,
        };
        let mut in_entry = false;
        let mut managed = false;
        let mut id = String::new();
        let mut name = String::new();
        let mut summary = String::new();
        let mut exec_raw = String::new();
        let mut icon = String::new();
        let mut cats = String::new();

        for raw_line in text.lines() {
            let line = raw_line.trim();
            if line.starts_with('[') && line.ends_with(']') {
                in_entry = line == "[Desktop Entry]";
                continue;
            }
            if !in_entry {
                continue;
            }
            if let Some((k, v)) = line.split_once('=') {
                match k.trim() {
                    "X-Paithosh-Managed" => managed = v.trim().eq_ignore_ascii_case("true"),
                    "X-Paithosh-AppId" => id = v.trim().to_string(),
                    "Name" if name.is_empty() => name = v.trim().to_string(),
                    "Comment" if summary.is_empty() => summary = v.trim().to_string(),
                    "Exec" if exec_raw.is_empty() => exec_raw = v.trim().to_string(),
                    "Icon" if icon.is_empty() => icon = v.trim().to_string(),
                    "Categories" if cats.is_empty() => cats = v.trim().to_string(),
                    _ => {}
                }
            }
        }
        if !managed {
            continue;
        }
        if id.is_empty() {
            id = fname
                .trim_start_matches("paithosh-app-")
                .trim_end_matches(".desktop")
                .to_string();
        }
        let exec_path = unquote_exec_path(&exec_raw);
        let exec_pb = PathBuf::from(&exec_path);
        let file_name = exec_pb
            .file_name()
            .and_then(|s| s.to_str())
            .unwrap_or("")
            .to_string();
        let size_bytes = fs::metadata(&exec_pb).map(|m| m.len()).unwrap_or(0);
        if name.is_empty() {
            name = humanize_app_name(&id);
        }
        out.push(LocalAppEntry {
            id,
            name,
            summary,
            exec_path,
            desktop_path: p.to_string_lossy().to_string(),
            icon,
            category: map_desktop_category(&cats),
            file_name,
            size_bytes,
            source: "local".to_string(),
            installed: true,
        });
    }
    out.sort_by(|a, b| a.name.to_lowercase().cmp(&b.name.to_lowercase()));
    out
}

pub(super) fn local_apps_to_items(entries: &[LocalAppEntry]) -> Vec<SoftwareItem> {
    entries
        .iter()
        .map(|e| SoftwareItem {
            id: e.id.clone(),
            name: e.name.clone(),
            summary: e.summary.clone(),
            version: String::new(),
            source: "local".to_string(),
            origin: "Local App".to_string(),
            installed: true,
            icon: e.icon.clone(),
            category: e.category.clone(),
            missing_packages: Vec::new(),
            keywords: format!("{} {} local appimage", e.name, e.file_name),
        })
        .collect()
}

pub(super) fn remove_local_app_in(id: &str, apps_root: &Path, desktop_root: &Path) -> Result<(), String> {
    if !is_valid_local_app_id(id) {
        return Err(format!("invalid local app id '{id}'"));
    }
    let desktop_path = desktop_root.join(format!("paithosh-app-{id}.desktop"));
    if desktop_path.exists() {
        fs::remove_file(&desktop_path)
            .map_err(|e| format!("failed to remove {}: {e}", desktop_path.display()))?;
    }
    let app_dir = apps_root.join(id);
    if app_dir.exists() {
        fs::remove_dir_all(&app_dir)
            .map_err(|e| format!("failed to remove {}: {e}", app_dir.display()))?;
    }
    refresh_desktop_database(desktop_root);
    Ok(())
}
