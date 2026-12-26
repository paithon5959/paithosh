use std::collections::{BTreeMap, HashMap, HashSet};
use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::{Command};
use crate::util;

use super::*;

fn parse_desktop_file(path: &Path) -> Option<DesktopEntry> {
    let raw = fs::read_to_string(path).ok()?;
    let path_str = path.to_string_lossy();
    if path_str.contains("/flatpak/") {
        return None;
    }

    let mut in_entry = false;
    let mut entry_type = String::new();
    let mut name = String::new();
    let mut comment = String::new();
    let mut generic_name = String::new();
    let mut icon = String::new();
    let mut categories = String::new();
    let mut exec_line = String::new();
    let mut no_display = false;
    let mut hidden = false;
    let mut is_flatpak = false;

    for line in raw.lines() {
        let trimmed = line.trim();
        if trimmed.is_empty() || trimmed.starts_with('#') {
            continue;
        }
        if trimmed.starts_with('[') && trimmed.ends_with(']') {
            in_entry = trimmed == "[Desktop Entry]";
            continue;
        }
        if !in_entry {
            continue;
        }
        let Some((k, v)) = trimmed.split_once('=') else {
            continue;
        };
        let key = k.trim();
        let val = v.trim();
        match key {
            "Type" => entry_type = val.to_string(),
            "Name" if name.is_empty() => name = val.to_string(),
            "Comment" if comment.is_empty() => comment = val.to_string(),
            "GenericName" if generic_name.is_empty() => generic_name = val.to_string(),
            "Icon" if icon.is_empty() => icon = val.to_string(),
            "Categories" if categories.is_empty() => categories = val.to_string(),
            "Exec" if exec_line.is_empty() => exec_line = val.to_string(),
            "NoDisplay" => no_display = val.eq_ignore_ascii_case("true"),
            "Hidden" => hidden = val.eq_ignore_ascii_case("true"),
            "X-Flatpak" => is_flatpak = true,
            _ => {}
        }
    }

    if entry_type != "Application" || name.is_empty() || no_display || hidden || is_flatpak {
        return None;
    }
    let exec_low = exec_line.to_lowercase();
    if exec_low.starts_with("flatpak ") || exec_low.starts_with("/usr/bin/flatpak ") {
        return None;
    }

    let summary = if !comment.is_empty() {
        comment
    } else {
        generic_name
    };
    let category = map_desktop_category(&categories);
    Some(DesktopEntry {
        name,
        summary,
        icon,
        category,
        path: path.to_path_buf(),
    })
}

pub(super) fn map_desktop_category(cats: &str) -> String {
    let low = cats.to_lowercase();
    if low.contains("game") {
        "Games".to_string()
    } else if low.contains("development") || low.contains("ide") {
        "Dev".to_string()
    } else if low.contains("audio") || low.contains("video") || low.contains("music") {
        "Media".to_string()
    } else if low.contains("network") || low.contains("webbrowser") {
        "Internet".to_string()
    } else {
        "System".to_string()
    }
}

fn system_desktop_dirs() -> Vec<PathBuf> {
    if let Ok(over) = env::var("PAITHOSH_SYSTEM_DESKTOP_DIRS")
        && !over.trim().is_empty()
    {
        return env::split_paths(&over).collect();
    }
    vec![
        PathBuf::from("/usr/share/applications"),
        util::data_home().join("applications"),
    ]
}

pub(super) fn list_installed_system_apps(distro: &DistroInfo) -> Vec<SoftwareItem> {
    let mut entries = Vec::new();
    let mut seen_paths = HashSet::new();
    for dir in system_desktop_dirs() {
        let Ok(rd) = fs::read_dir(&dir) else {
            continue;
        };
        for ent in rd.flatten() {
            let p = ent.path();
            if p.extension().and_then(|s| s.to_str()) != Some("desktop") {
                continue;
            }
            if !seen_paths.insert(p.clone()) {
                continue;
            }
            if let Some(de) = parse_desktop_file(&p) {
                entries.push(de);
            }
        }
    }
    if entries.is_empty() {
        return Vec::new();
    }

    let owner_map = resolve_desktop_owners(&entries, distro);
    let mut by_pkg: BTreeMap<String, SoftwareItem> = BTreeMap::new();
    for de in entries {
        if let Some((pkg, ver, rpm_summary)) = owner_map.get(&de.path) {
            let summary = if !de.summary.is_empty() {
                de.summary.clone()
            } else {
                rpm_summary.clone()
            };
            by_pkg.entry(pkg.clone()).or_insert_with(|| SoftwareItem {
                id: pkg.clone(),
                name: de.name,
                summary,
                version: ver.clone(),
                source: "system".to_string(),
                origin: distro.pkg_mgr.clone(),
                installed: true,
                icon: if de.icon.is_empty() {
                    "settings".to_string()
                } else {
                    de.icon
                },
                category: de.category,
                missing_packages: Vec::new(),
                keywords: String::new(),
            });
        }
    }
    by_pkg.into_values().collect()
}

fn parse_rpm_owner_line(line: &str) -> Option<(String, String, String)> {
    let t = line.trim();
    if t.is_empty() || t.starts_with("file ") || t.starts_with("error:") || !t.contains('\t') {
        return None;
    }
    let mut cols = t.split('\t');
    let pkg = cols.next()?.trim();
    if pkg.is_empty() {
        return None;
    }
    let ver = cols.next().unwrap_or("").trim().to_string();
    let sum = cols.next().unwrap_or("").trim().to_string();
    Some((pkg.to_string(), ver, sum))
}

fn try_zip_rpm_owners(
    paths: &[String],
    stdout: &str,
) -> Option<HashMap<PathBuf, (String, String, String)>> {
    let lines: Vec<&str> = stdout.lines().collect();
    if lines.len() != paths.len() {
        return None;
    }
    let mut out = HashMap::new();
    for (path, line) in paths.iter().zip(lines.iter()) {
        let t = line.trim();
        if t.contains('\t') {
            let owner = parse_rpm_owner_line(t)?;
            out.insert(PathBuf::from(path), owner);
        } else {
            let expected = format!("file {path}");
            let matches_path = t
                .strip_prefix(&expected)
                .is_some_and(|rest| rest.is_empty() || rest.starts_with(' '));
            if !matches_path {
                return None;
            }
        }
    }
    Some(out)
}

pub(super) fn resolve_rpm_owners_with<F>(
    paths: &[String],
    query: &F,
    out: &mut HashMap<PathBuf, (String, String, String)>,
) where
    F: Fn(&[String]) -> Option<String>,
{
    if paths.is_empty() {
        return;
    }
    let Some(stdout) = query(paths) else {
        return;
    };
    if paths.len() == 1 {
        if let Some(owner) = stdout.lines().find_map(parse_rpm_owner_line) {
            out.insert(PathBuf::from(&paths[0]), owner);
        }
        return;
    }
    if let Some(zipped) = try_zip_rpm_owners(paths, &stdout) {
        out.extend(zipped);
        return;
    }
    let mid = paths.len() / 2;
    resolve_rpm_owners_with(&paths[..mid], query, out);
    resolve_rpm_owners_with(&paths[mid..], query, out);
}

fn resolve_desktop_owners(
    entries: &[DesktopEntry],
    distro: &DistroInfo,
) -> HashMap<PathBuf, (String, String, String)> {
    let mut map = HashMap::new();
    let paths: Vec<String> = entries
        .iter()
        .map(|e| e.path.to_string_lossy().to_string())
        .collect();
    if paths.is_empty() {
        return map;
    }

    match distro.family.as_str() {
        "fedora" => {
            if util::which("rpm").is_none() {
                return map;
            }
            resolve_rpm_owners_with(
                &paths,
                &|batch| {
                    let out = Command::new("rpm")
                        .arg("-qf")
                        .arg("--qf")
                        .arg("%{NAME}\t%{VERSION}\t%{SUMMARY}\n")
                        .args(batch)
                        .output()
                        .ok()?;
                    Some(String::from_utf8_lossy(&out.stdout).into_owned())
                },
                &mut map,
            );
        }
        "arch" => {
            if util::which("pacman").is_none() {
                return map;
            }
            let Ok(out) = Command::new("pacman").arg("-Qo").args(&paths).output() else {
                return map;
            };
            let text = String::from_utf8_lossy(&out.stdout);
            for line in text.lines() {
                // `<path> is owned by <pkg> <version>`
                if let Some((p_str, rest)) = line.split_once(" is owned by ") {
                    let mut parts = rest.trim().split_whitespace();
                    if let Some(pkg) = parts.next() {
                        let ver = parts.next().unwrap_or("").to_string();
                        map.insert(PathBuf::from(p_str.trim()), (pkg.to_string(), ver, String::new()));
                    }
                }
            }
        }
        "debian" => {
            if util::which("dpkg").is_none() {
                return map;
            }
            let Ok(out) = Command::new("dpkg").arg("-S").args(&paths).output() else {
                return map;
            };
            let text = String::from_utf8_lossy(&out.stdout);
            for line in text.lines() {
                // `<pkg>: <path>`
                if let Some((pkg_part, p_str)) = line.split_once(": ") {
                    let pkg = pkg_part.split(',').next().unwrap_or(pkg_part).trim();
                    if !pkg.is_empty() {
                        map.insert(
                            PathBuf::from(p_str.trim()),
                            (pkg.to_string(), String::new(), String::new()),
                        );
                    }
                }
            }
        }
        _ => {}
    }
    map
}
