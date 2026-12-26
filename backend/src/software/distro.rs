use std::collections::{HashSet};
use std::env;
use std::fs;
use std::io::{self, BufReader, Read, Write};
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::thread;
use std::time::{Duration, Instant};
use flate2::read::GzDecoder;
use crate::util;

use super::*;

const POPULAR_FLATPAK_IDS: &[&str] = &[
    "org.videolan.VLC",
    "com.obsproject.Studio",
    "org.mozilla.firefox",
    "com.brave.Browser",
    "com.spotify.Client",
    "com.discordapp.Discord",
    "com.valvesoftware.Steam",
    "org.blender.Blender",
    "org.gimp.GIMP",
    "md.obsidian.Obsidian",
    "org.telegram.desktop",
    "com.visualstudio.code",
    "com.github.tchx84.Flatseal",
    "org.libreoffice.LibreOffice",
    "org.kde.krita",
    "org.qbittorrent.qBittorrent",
    "org.audacityteam.Audacity",
    "com.usebottles.bottles",
    "org.prismlauncher.PrismLauncher",
    "io.mpv.Mpv",
    "org.inkscape.Inkscape",
    "org.kde.kdenlive",
    "com.heroicgameslauncher.hgl",
    "app.zen_browser.zen",
    "fr.handbrake.ghb",
    "org.mozilla.Thunderbird",
    "com.bitwarden.desktop",
    "io.missioncenter.MissionCenter",
    "com.mattjakeman.ExtensionManager",
    "it.mijorus.gearlever",
];

pub fn detect_distro() -> DistroInfo {
    let (id, id_like, pretty) = match env::var("PAITHOSH_MOCK_OS")
        .unwrap_or_default()
        .trim()
        .to_lowercase()
        .as_str()
    {
        "arch" => (
            "arch".to_string(),
            String::new(),
            "Arch Linux (Mock)".to_string(),
        ),
        "fedora" => (
            "fedora".to_string(),
            String::new(),
            "Fedora Linux 45 (Mock)".to_string(),
        ),
        "debian" => (
            "debian".to_string(),
            String::new(),
            "Debian GNU/Linux 13 (Mock)".to_string(),
        ),
        "ubuntu" => (
            "ubuntu".to_string(),
            "debian".to_string(),
            "Ubuntu 25.04 (Mock)".to_string(),
        ),
        "unknown" => (
            "unknown".to_string(),
            String::new(),
            "Unknown Linux (Mock)".to_string(),
        ),
        _ => read_os_release(),
    };

    let hay = format!(" {} {} ", id.to_lowercase(), id_like.to_lowercase());
    let family = if hay.contains(" arch ")
        || hay.contains(" cachyos ")
        || hay.contains(" endeavouros ")
        || hay.contains(" manjaro ")
    {
        "arch"
    } else if hay.contains(" fedora ") || hay.contains(" rhel ") || hay.contains(" centos ") {
        "fedora"
    } else if hay.contains(" debian ")
        || hay.contains(" ubuntu ")
        || hay.contains(" pop ")
        || hay.contains(" linuxmint ")
    {
        "debian"
    } else {
        "unknown"
    };

    let mut aur_helper = String::new();
    let pkg_mgr = match family {
        "fedora" => {
            if util::which("dnf5").is_some() {
                "dnf5"
            } else {
                "dnf"
            }
        }
        "arch" => {
            if util::which("paru").is_some() {
                aur_helper = "paru".to_string();
            } else if util::which("yay").is_some() {
                aur_helper = "yay".to_string();
            }
            "pacman"
        }
        "debian" => "apt",
        _ => "unknown",
    };

    DistroInfo {
        id,
        family: family.to_string(),
        pretty,
        pkg_mgr: pkg_mgr.to_string(),
        aur_helper,
    }
}

fn read_os_release() -> (String, String, String) {
    let Ok(raw) = fs::read_to_string("/etc/os-release") else {
        return (
            "unknown".to_string(),
            String::new(),
            "Unknown Linux".to_string(),
        );
    };
    let mut id = String::from("unknown");
    let mut id_like = String::new();
    let mut pretty = String::new();
    for line in raw.lines() {
        let line = line.trim();
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        if let Some((k, v)) = line.split_once('=') {
            let val = v.trim().trim_matches('"').trim_matches('\'').to_string();
            match k.trim() {
                "ID" => id = val,
                "ID_LIKE" => id_like = val,
                "PRETTY_NAME" => pretty = val,
                _ => {}
            }
        }
    }
    if pretty.is_empty() {
        pretty = id.clone();
    }
    (id, id_like, pretty)
}

pub(super) fn list_flatpak_remotes() -> Vec<FlatpakRemote> {
    if util::which("flatpak").is_none() {
        return Vec::new();
    }
    let Ok(out) = Command::new("flatpak")
        .args(["remotes", "--columns=name,options"])
        .output()
    else {
        return Vec::new();
    };
    if !out.status.success() {
        return Vec::new();
    }
    parse_flatpak_remotes(&String::from_utf8_lossy(&out.stdout))
}

fn parse_flatpak_remotes(raw: &str) -> Vec<FlatpakRemote> {
    let mut remotes = Vec::new();
    for line in raw.lines() {
        let t = line.trim();
        if t.is_empty() {
            continue;
        }
        let mut parts = t.split('\t');
        let name = parts.next().unwrap_or("").trim();
        if name.is_empty() || name.eq_ignore_ascii_case("Name") {
            continue;
        }
        let opts = parts.next().unwrap_or("").to_lowercase();
        let scope = if opts.split(',').any(|o| o.trim() == "user") {
            "user"
        } else {
            "system"
        };
        remotes.push(FlatpakRemote {
            name: name.to_string(),
            scope: scope.to_string(),
        });
    }
    remotes
}

pub fn parse_flatpak_list(raw: &str) -> Vec<SoftwareItem> {
    let mut items = Vec::new();
    for line in raw.lines() {
        let t = line.trim();
        if t.is_empty() {
            continue;
        }
        let cols: Vec<&str> = t.split('\t').collect();
        if cols.is_empty() {
            continue;
        }
        let id = cols[0].trim();
        if id.is_empty() || id.eq_ignore_ascii_case("Application ID") {
            continue;
        }
        let name = cols.get(1).map(|s| s.trim()).filter(|s| !s.is_empty()).unwrap_or(id);
        let version = cols.get(2).map(|s| s.trim()).unwrap_or("");
        let summary = cols.get(3).map(|s| s.trim()).unwrap_or("");
        let origin = cols.get(4).map(|s| s.trim()).filter(|s| !s.is_empty()).unwrap_or("flatpak");
        let installation = cols.get(5).map(|s| s.trim()).unwrap_or("system");
        let full_origin = if installation.is_empty() {
            origin.to_string()
        } else {
            format!("{origin} ({installation})")
        };
        items.push(SoftwareItem {
            id: id.to_string(),
            name: name.to_string(),
            summary: summary.to_string(),
            version: version.to_string(),
            source: "flatpak".to_string(),
            origin: full_origin,
            installed: true,
            icon: id.to_string(),
            category: "Flatpak".to_string(),
            missing_packages: Vec::new(),
            keywords: String::new(),
        });
    }
    items
}

pub(super) fn list_installed_flatpaks() -> Vec<SoftwareItem> {
    if util::which("flatpak").is_none() {
        return Vec::new();
    }
    let Ok(out) = Command::new("flatpak")
        .args([
            "list",
            "--app",
            "--columns=application,name,version,description,origin,installation",
        ])
        .output()
    else {
        return Vec::new();
    };
    if !out.status.success() {
        return Vec::new();
    }
    parse_flatpak_list(&String::from_utf8_lossy(&out.stdout))
}

fn unescape_xml(s: &str) -> String {
    if !s.contains('&') {
        return s.to_string();
    }
    s.replace("&amp;", "&")
        .replace("&lt;", "<")
        .replace("&gt;", ">")
        .replace("&quot;", "\"")
        .replace("&apos;", "'")
}

fn extract_tag_text_first(block: &str, tag: &str) -> String {
    let exact_open = format!("<{tag}>");
    let close = format!("</{tag}>");
    if let Some(start) = block.find(&exact_open) {
        let rest = &block[start + exact_open.len()..];
        if let Some(end) = rest.find(&close) {
            return unescape_xml(rest[..end].trim());
        }
    }
    String::new()
}

fn extract_attr(tag_slice: &str, attr: &str) -> String {
    let pat_dq = format!("{attr}=\"");
    if let Some(idx) = tag_slice.find(&pat_dq) {
        let rest = &tag_slice[idx + pat_dq.len()..];
        if let Some(end) = rest.find('"') {
            return unescape_xml(rest[..end].trim());
        }
    }
    let pat_sq = format!("{attr}='");
    if let Some(idx) = tag_slice.find(&pat_sq) {
        let rest = &tag_slice[idx + pat_sq.len()..];
        if let Some(end) = rest.find('\'') {
            return unescape_xml(rest[..end].trim());
        }
    }
    String::new()
}

fn extract_flatpak_bundle_id(block: &str) -> String {
    let mut pos = 0usize;
    while let Some(rel) = block[pos..].find("<bundle") {
        let start = pos + rel;
        let rest = &block[start..];
        let Some(gt) = rest.find('>') else {
            break;
        };
        let header = &rest[..gt];
        if extract_attr(header, "type") == "flatpak" {
            let after = &rest[gt + 1..];
            if let Some(end) = after.find("</bundle>") {
                let b = after[..end].trim();
                // Format: app/<app-id>/<arch>/<branch>
                let parts: Vec<&str> = b.split('/').collect();
                if parts.len() >= 2 && parts[0] == "app" && !parts[1].is_empty() {
                    return parts[1].to_string();
                }
            }
        }
        pos = start + gt + 1;
    }
    String::new()
}

pub(super) fn truncate_utf8_len(s: &str, max_bytes: usize) -> usize {
    if s.len() <= max_bytes {
        return s.len();
    }
    let mut end = max_bytes;
    while end > 0 && !s.is_char_boundary(end) {
        end -= 1;
    }
    end
}

pub(super) fn parse_appstream_xml(xml: &str, remote: &str) -> Vec<AppStreamApp> {
    let mut apps = Vec::new();
    let mut pos = 0usize;
    let tag_len = "<component".len();
    while let Some(rel_start) = xml[pos..].find("<component") {
        let comp_start = pos + rel_start;
        let after_start = &xml[comp_start..];
        let next_b = after_start.as_bytes().get(tag_len).copied();
        if !matches!(next_b, Some(b' ' | b'>' | b'\t' | b'\n' | b'\r')) {
            pos = comp_start + tag_len;
            continue;
        }
        let Some(gt_rel) = after_start.find('>') else {
            break;
        };
        let open_tag = &after_start[..gt_rel];
        let comp_type = extract_attr(open_tag, "type");
        let Some(end_rel) = after_start.find("</component>") else {
            break;
        };
        let block = &after_start[gt_rel + 1..end_rel];
        pos = comp_start + end_rel + "</component>".len();

        if comp_type != "desktop-application" && comp_type != "desktop" {
            continue;
        }
        let mut id = extract_flatpak_bundle_id(block);
        if id.is_empty() {
            id = extract_tag_text_first(block, "id");
            if let Some(stripped) = id.strip_suffix(".desktop") {
                id = stripped.to_string();
            }
        }
        if id.is_empty() {
            continue;
        }
        let name = extract_tag_text_first(block, "name");
        if name.is_empty() {
            continue;
        }
        let summary = extract_tag_text_first(block, "summary");
        let (version, release_ts) = if let Some(rel_idx) = block.find("<release ") {
            let rel_slice = &block[rel_idx..];
            let end_tag = rel_slice
                .find('>')
                .unwrap_or_else(|| truncate_utf8_len(rel_slice, 200));
            let header = &rel_slice[..end_tag];
            let ver = extract_attr(header, "version");
            let ts = extract_attr(header, "timestamp").parse::<i64>().unwrap_or(0);
            (ver, ts)
        } else {
            (String::new(), 0)
        };
        let category = extract_tag_text_first(block, "category");
        apps.push(AppStreamApp {
            id,
            name,
            summary,
            version,
            release_ts,
            remote: remote.to_string(),
            category: if category.is_empty() {
                "Flatpak".to_string()
            } else {
                category
            },
        });
    }
    apps
}

fn find_local_appstream_files() -> Vec<(String, PathBuf)> {
    let bases: Vec<PathBuf> = if let Ok(over) = env::var("PAITHOSH_FLATPAK_APPSTREAM_DIR")
        && !over.trim().is_empty()
    {
        vec![PathBuf::from(over.trim())]
    } else {
        vec![
            util::data_home().join("flatpak").join("appstream"),
            PathBuf::from("/var/lib/flatpak/appstream"),
        ]
    };

    let mut found = Vec::new();
    for base in bases {
        let Ok(remotes) = fs::read_dir(&base) else {
            continue;
        };
        for rem in remotes.flatten() {
            let rem_path = rem.path();
            if !rem_path.is_dir() {
                continue;
            }
            let remote_name = rem.file_name().to_string_lossy().to_string();
            let Ok(arches) = fs::read_dir(&rem_path) else {
                continue;
            };
            for arch in arches.flatten() {
                let arch_path = arch.path();
                if !arch_path.is_dir() {
                    continue;
                }
                let candidates = [
                    arch_path.join("active").join("appstream.xml"),
                    arch_path.join("appstream.xml"),
                    arch_path.join("active").join("appstream.xml.gz"),
                    arch_path.join("appstream.xml.gz"),
                ];
                if let Some(chosen) = candidates.into_iter().find(|p| p.is_file()) {
                    found.push((remote_name.clone(), chosen));
                    break;
                }
            }
        }
    }
    found.sort_by(|a, b| {
        let pa = if a.0 == "flathub" { 0 } else { 1 };
        let pb = if b.0 == "flathub" { 0 } else { 1 };
        pa.cmp(&pb).then_with(|| a.0.cmp(&b.0))
    });
    found
}

fn read_appstream_text(path: &Path) -> Option<String> {
    let is_gz = path
        .extension()
        .and_then(|s| s.to_str())
        .is_some_and(|ext| ext == "gz");
    if is_gz {
        let file = fs::File::open(path).ok()?;
        let mut decoder = GzDecoder::new(BufReader::new(file));
        let mut out = String::new();
        decoder.read_to_string(&mut out).ok()?;
        Some(out)
    } else {
        fs::read_to_string(path).ok()
    }
}

pub(super) fn run_command_bounded(mut cmd: Command, timeout: Duration) -> Result<std::process::Output, String> {
    cmd.stdout(Stdio::piped()).stderr(Stdio::piped());
    let mut child: Child = cmd
        .spawn()
        .map_err(|e| format!("failed to spawn command: {e}"))?;
    let stdout_pipe = child.stdout.take();
    let stderr_pipe = child.stderr.take();
    let stdout_handle = thread::spawn(move || -> io::Result<Vec<u8>> {
        let mut buf = Vec::new();
        if let Some(mut r) = stdout_pipe {
            r.read_to_end(&mut buf)?;
        }
        Ok(buf)
    });
    let stderr_handle = thread::spawn(move || -> io::Result<Vec<u8>> {
        let mut buf = Vec::new();
        if let Some(mut r) = stderr_pipe {
            r.read_to_end(&mut buf)?;
        }
        Ok(buf)
    });

    let deadline = Instant::now() + timeout;
    let status = loop {
        match child.try_wait() {
            Ok(Some(st)) => break Ok(st),
            Ok(None) => {
                if Instant::now() >= deadline {
                    let _ = child.kill();
                    let _ = child.wait();
                    break Err("command timed out".to_string());
                }
                thread::sleep(Duration::from_millis(25));
            }
            Err(e) => break Err(format!("wait error: {e}")),
        }
    };

    let stdout_res = stdout_handle
        .join()
        .unwrap_or_else(|_| Err(io::Error::other("stdout reader panicked")));
    let stderr_res = stderr_handle
        .join()
        .unwrap_or_else(|_| Err(io::Error::other("stderr reader panicked")));

    let status = status?;
    let stdout = stdout_res.map_err(|e| format!("failed reading stdout: {e}"))?;
    let stderr = stderr_res.map_err(|e| format!("failed reading stderr: {e}"))?;
    Ok(std::process::Output {
        status,
        stdout,
        stderr,
    })
}

pub fn parse_flatpak_search_cli(raw: &str, installed_ids: &HashSet<String>, limit: usize) -> Vec<SoftwareItem> {
    let mut out = Vec::new();
    for line in raw.lines() {
        let t = line.trim();
        if t.is_empty() {
            continue;
        }
        let cols: Vec<&str> = t.split('\t').collect();
        if cols.is_empty() {
            continue;
        }
        let id = cols[0].trim();
        if id.is_empty() || id.eq_ignore_ascii_case("Application ID") || id.eq_ignore_ascii_case("No matches found") {
            continue;
        }
        let name = cols.get(1).map(|s| s.trim()).filter(|s| !s.is_empty()).unwrap_or(id);
        let summary = cols.get(2).map(|s| s.trim()).unwrap_or("");
        let version = cols.get(3).map(|s| s.trim()).unwrap_or("");
        let origin = cols.get(4).map(|s| s.trim()).filter(|s| !s.is_empty()).unwrap_or("flathub");
        out.push(SoftwareItem {
            id: id.to_string(),
            name: name.to_string(),
            summary: summary.to_string(),
            version: version.to_string(),
            source: "flatpak".to_string(),
            origin: origin.to_string(),
            installed: installed_ids.contains(id),
            icon: id.to_string(),
            category: "Flatpak".to_string(),
            missing_packages: Vec::new(),
            keywords: String::new(),
        });
        if out.len() >= limit {
            break;
        }
    }
    out
}

pub(super) fn search_flatpaks(query: &str, installed_ids: &HashSet<String>, limit: usize) -> Vec<SoftwareItem> {
    let force_cli = env::var("PAITHOSH_FLATPAK_SEARCH_CLI").as_deref() == Ok("1")
        || !env::var("PAITHOSH_MOCK_OS").unwrap_or_default().trim().is_empty();

    if !force_cli {
        let files = find_local_appstream_files();
        if !files.is_empty() {
            let q = query.to_lowercase();
            let mut ranked: Vec<(u8, SoftwareItem)> = Vec::new();
            let mut seen = HashSet::new();
            for (remote, path) in files {
                let Some(xml) = read_appstream_text(&path) else {
                    continue;
                };
                for app in parse_appstream_xml(&xml, &remote) {
                    if !seen.insert(app.id.clone()) {
                        continue;
                    }
                    let name_low = app.name.to_lowercase();
                    let id_low = app.id.to_lowercase();
                    let sum_low = app.summary.to_lowercase();
                    let rank = if name_low == q {
                        0
                    } else if name_low.starts_with(&q) {
                        1
                    } else if name_low.contains(&q) || id_low.contains(&q) {
                        2
                    } else if sum_low.contains(&q) {
                        3
                    } else {
                        continue;
                    };
                    ranked.push((
                        rank,
                        SoftwareItem {
                            id: app.id.clone(),
                            name: app.name,
                            summary: app.summary,
                            version: app.version,
                            source: "flatpak".to_string(),
                            origin: app.remote,
                            installed: installed_ids.contains(&app.id),
                            icon: app.id.clone(),
                            category: app.category,
                            missing_packages: Vec::new(),
                            keywords: String::new(),
                        },
                    ));
                }
            }
            ranked.sort_by(|a, b| a.0.cmp(&b.0).then_with(|| a.1.name.cmp(&b.1.name)));
            return ranked.into_iter().take(limit).map(|(_, it)| it).collect();
        }
    }

    if util::which("flatpak").is_none() {
        return Vec::new();
    }
    let mut cmd = Command::new("flatpak");
    cmd.args([
        "search",
        "--columns=application,name,description,version,remotes",
        "--",
        query,
    ]);
    match run_command_bounded(cmd, Duration::from_secs(5)) {
        Ok(out) if out.status.success() => {
            parse_flatpak_search_cli(&String::from_utf8_lossy(&out.stdout), installed_ids, limit)
        }
        _ => Vec::new(),
    }
}

pub fn strip_rpm_arch(name: &str) -> &str {
    const ARCHES: &[&str] = &[
        ".x86_64", ".noarch", ".i686", ".aarch64", ".armv7hl", ".s390x", ".ppc64le", ".riscv64",
    ];
    for suf in ARCHES {
        if let Some(stem) = name.strip_suffix(suf) {
            return stem;
        }
    }
    name
}

pub fn parse_dnf_search(raw: &str, pkg_mgr: &str, installed_ids: &HashSet<String>, limit: usize) -> Vec<SoftwareItem> {
    let mut out = Vec::new();
    let mut seen = HashSet::new();
    for raw_line in raw.lines() {
        let cleaned = raw_line.replace('\r', "");
        let t = cleaned.trim();
        if t.is_empty()
            || t.starts_with("Matched fields:")
            || t.starts_with("===")
            || t.starts_with("No matches")
        {
            continue;
        }
        let (pkg_raw, summary) = if let Some((l, r)) = t.split_once('\t') {
            (l.trim(), r.trim())
        } else if let Some((l, r)) = t.split_once(" : ") {
            (l.trim(), r.trim())
        } else {
            continue;
        };
        let pkg = strip_rpm_arch(pkg_raw);
        if pkg.is_empty() || !is_valid_pkg_name(pkg) || !seen.insert(pkg.to_string()) {
            continue;
        }
        out.push(SoftwareItem {
            id: pkg.to_string(),
            name: pkg.to_string(),
            summary: summary.to_string(),
            version: String::new(),
            source: "system".to_string(),
            origin: pkg_mgr.to_string(),
            installed: installed_ids.contains(pkg),
            icon: "settings".to_string(),
            category: "System".to_string(),
            missing_packages: Vec::new(),
            keywords: String::new(),
        });
        if out.len() >= limit {
            break;
        }
    }
    out
}

pub fn parse_pacman_search(raw: &str, origin: &str, installed_ids: &HashSet<String>, limit: usize) -> Vec<SoftwareItem> {
    let mut out = Vec::new();
    let mut seen = HashSet::new();
    let lines: Vec<&str> = raw.lines().collect();
    let mut i = 0usize;
    while i < lines.len() {
        let line = lines[i];
        if !line.starts_with(' ') && !line.starts_with('\t') && line.contains('/') {
            let mut parts = line.trim().split_whitespace();
            let repo_pkg = parts.next().unwrap_or("");
            let version = parts.next().unwrap_or("");
            let is_inst = line.contains("[installed");
            let pkg = repo_pkg.split_once('/').map(|(_, p)| p).unwrap_or(repo_pkg);
            let mut summary = String::new();
            if i + 1 < lines.len() && (lines[i + 1].starts_with("    ") || lines[i + 1].starts_with('\t')) {
                summary = lines[i + 1].trim().to_string();
                i += 1;
            }
            if !pkg.is_empty() && is_valid_pkg_name(pkg) && seen.insert(pkg.to_string()) {
                out.push(SoftwareItem {
                    id: pkg.to_string(),
                    name: pkg.to_string(),
                    summary,
                    version: version.to_string(),
                    source: "system".to_string(),
                    origin: origin.to_string(),
                    installed: is_inst || installed_ids.contains(pkg),
                    icon: "settings".to_string(),
                    category: "System".to_string(),
                    missing_packages: Vec::new(),
                    keywords: String::new(),
                });
                if out.len() >= limit {
                    break;
                }
            }
        }
        i += 1;
    }
    out
}

pub fn parse_apt_search(raw: &str, installed_ids: &HashSet<String>, limit: usize) -> Vec<SoftwareItem> {
    let mut out = Vec::new();
    let mut seen = HashSet::new();
    for line in raw.lines() {
        let t = line.trim();
        if t.is_empty() {
            continue;
        }
        let Some((pkg_part, sum_part)) = t.split_once(" - ") else {
            continue;
        };
        let pkg = pkg_part.trim();
        if pkg.is_empty() || !is_valid_pkg_name(pkg) || !seen.insert(pkg.to_string()) {
            continue;
        }
        out.push(SoftwareItem {
            id: pkg.to_string(),
            name: pkg.to_string(),
            summary: sum_part.trim().to_string(),
            version: String::new(),
            source: "system".to_string(),
            origin: "apt".to_string(),
            installed: installed_ids.contains(pkg),
            icon: "settings".to_string(),
            category: "System".to_string(),
            missing_packages: Vec::new(),
            keywords: String::new(),
        });
        if out.len() >= limit {
            break;
        }
    }
    out
}

pub(super) fn search_system(query: &str, distro: &DistroInfo, installed_ids: &HashSet<String>, limit: usize) -> Vec<SoftwareItem> {
    match distro.family.as_str() {
        "fedora" => {
            let tool = if util::which("dnf5").is_some() { "dnf5" } else { "dnf" };
            if util::which(tool).is_none() {
                return Vec::new();
            }
            let try_run = |cache_only: bool| -> Option<String> {
                let mut cmd = Command::new(tool);
                cmd.args(["search", "--quiet"]);
                if cache_only {
                    cmd.arg("-C");
                }
                cmd.arg("--").arg(query);
                let out = run_command_bounded(cmd, Duration::from_secs(8)).ok()?;
                if out.status.success() {
                    Some(String::from_utf8_lossy(&out.stdout).into_owned())
                } else {
                    None
                }
            };
            let raw = try_run(true).or_else(|| try_run(false)).unwrap_or_default();
            parse_dnf_search(&raw, tool, installed_ids, limit)
        }
        "arch" => {
            let tool = if !distro.aur_helper.is_empty() && util::which(&distro.aur_helper).is_some() {
                distro.aur_helper.as_str()
            } else {
                "pacman"
            };
            if util::which(tool).is_none() {
                return Vec::new();
            }
            let mut cmd = Command::new(tool);
            cmd.args(["-Ss", "--", query]);
            let Ok(out) = run_command_bounded(cmd, Duration::from_secs(8)) else {
                return Vec::new();
            };
            if !out.status.success() {
                return Vec::new();
            }
            parse_pacman_search(&String::from_utf8_lossy(&out.stdout), tool, installed_ids, limit)
        }
        "debian" => {
            if util::which("apt-cache").is_none() {
                return Vec::new();
            }
            let mut cmd = Command::new("apt-cache");
            cmd.args(["search", "--", query]);
            let Ok(out) = run_command_bounded(cmd, Duration::from_secs(8)) else {
                return Vec::new();
            };
            if !out.status.success() {
                return Vec::new();
            }
            parse_apt_search(&String::from_utf8_lossy(&out.stdout), installed_ids, limit)
        }
        _ => Vec::new(),
    }
}

pub fn build_pkg_action_args(distro: &DistroInfo, install: bool, pkgs: &[String]) -> Result<(String, Vec<String>), String> {
    if pkgs.is_empty() {
        return Err("no packages specified".to_string());
    }
    for p in pkgs {
        if !is_valid_pkg_name(p) {
            return Err(format!("invalid package name '{p}'"));
        }
    }
    let mut args = Vec::new();
    match distro.family.as_str() {
        "fedora" => {
            let mgr = distro.pkg_mgr.clone();
            args.push(if install { "install" } else { "remove" }.to_string());
            args.push("-y".to_string());
            args.push("--".to_string());
            args.extend(pkgs.iter().cloned());
            Ok((mgr, args))
        }
        "arch" => {
            if install {
                args.extend(["-S", "--needed", "--noconfirm", "--"].iter().map(|s| (*s).to_string()));
            } else {
                args.extend(["-R", "--noconfirm", "--"].iter().map(|s| (*s).to_string()));
            }
            args.extend(pkgs.iter().cloned());
            Ok(("pacman".to_string(), args))
        }
        "debian" => {
            if install {
                args.extend(["install", "-y", "--"].iter().map(|s| (*s).to_string()));
            } else {
                args.extend(["remove", "-y", "--"].iter().map(|s| (*s).to_string()));
            }
            args.extend(pkgs.iter().cloned());
            Ok(("apt-get".to_string(), args))
        }
        other => Err(format!("unsupported distro family '{other}'")),
    }
}

fn use_pkexec() -> bool {
    let is_root = unsafe { libc::geteuid() } == 0;
    let disabled = env::var("PAITHOSH_NO_PKEXEC").as_deref() == Ok("1");
    !is_root && !disabled
}

pub(super) fn strip_ansi(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    let mut chars = s.chars().peekable();
    while let Some(c) = chars.next() {
        if c == '\x1b' {
            match chars.peek() {
                Some(&'[') => {
                    let _ = chars.next();
                    for nc in chars.by_ref() {
                        if ('@'..='~').contains(&nc) {
                            break;
                        }
                    }
                }
                Some(&']') => {
                    let _ = chars.next();
                    while let Some(nc) = chars.next() {
                        if nc == '\x07' {
                            break;
                        }
                        if nc == '\x1b' && chars.peek() == Some(&'\\') {
                            let _ = chars.next();
                            break;
                        }
                    }
                }
                _ => {}
            }
            continue;
        }
        if !c.is_control() || c == ' ' || c == '\t' {
            out.push(c);
        }
    }
    out
}

pub(super) fn extract_speed(s: &str) -> Option<String> {
    let toks: Vec<&str> = s.split_whitespace().collect();
    for (idx, tok) in toks.iter().enumerate() {
        let clean = tok.trim_matches(|c: char| matches!(c, '(' | ')' | '[' | ']' | ',' | '|' | ';'));
        let lower = clean.to_lowercase();
        if lower.ends_with("/s")
            && (lower.contains("b/s") || lower.contains("ib/s"))
        {
            if clean.chars().next().is_some_and(|c| c.is_ascii_digit()) {
                return Some(clean.to_string());
            }
            if idx > 0 {
                let prev = toks[idx - 1].trim_matches(|c: char| matches!(c, '(' | ')' | '[' | ']' | ',' | '|'));
                if prev.chars().next().is_some_and(|c| c.is_ascii_digit()) {
                    return Some(format!("{prev} {clean}"));
                }
            }
        }
    }
    None
}

fn stream_progress_chunks<R: io::Read>(mut reader: R, base_pct: u8, span_pct: u8) {
    let mut buf = [0u8; 512];
    let mut pending = Vec::<u8>::new();
    let mut line_count = 0u32;
    let mut last_pct = base_pct;
    let mut last_emit = std::time::Instant::now() - Duration::from_millis(200);
    let max_pct = base_pct.saturating_add(span_pct).min(98);

    let mut handle_chunk = |raw: &[u8]| {
        let s = String::from_utf8_lossy(raw);
        let clean = strip_ansi(&s);
        let t = clean.trim();
        if t.is_empty() {
            return;
        }
        line_count = line_count.saturating_add(1);
        let parsed_pct = extract_percent(t);
        let speed = extract_speed(t).unwrap_or_default();
        let next_pct = if let Some(p) = parsed_pct {
            let scaled = base_pct.saturating_add(((p as f32 / 100.0) * (span_pct as f32)).round() as u8);
            scaled.clamp(base_pct, max_pct)
        } else {
            let frac = ((line_count.min(20) as f32) / 20.0 * (span_pct as f32)) as u8;
            base_pct.saturating_add(frac).min(max_pct).max(last_pct)
        };
        let pct_changed = next_pct != last_pct;
        if !pct_changed && speed.is_empty() && last_emit.elapsed() < Duration::from_millis(90) {
            return;
        }
        last_pct = next_pct;
        last_emit = std::time::Instant::now();
        let short = if t.chars().count() > 68 {
            let cut: String = t.chars().take(65).collect();
            format!("{cut}...")
        } else {
            t.to_string()
        };
        emit_stage_ex(next_pct, &short, &speed);
    };

    loop {
        match reader.read(&mut buf) {
            Ok(0) => break,
            Ok(n) => {
                for &b in &buf[..n] {
                    if b == b'\r' || b == b'\n' {
                        if !pending.is_empty() {
                            handle_chunk(&pending);
                            pending.clear();
                        }
                    } else if pending.len() < 1024 {
                        pending.push(b);
                    }
                }
            }
            Err(_) => break,
        }
    }
    if !pending.is_empty() {
        handle_chunk(&pending);
    }
}

fn open_pty_stdout() -> Option<(fs::File, fs::File)> {
    use std::os::fd::FromRawFd;
    let mut master: libc::c_int = -1;
    let mut slave: libc::c_int = -1;
    let mut ws = libc::winsize {
        ws_row: 30,
        ws_col: 120,
        ws_xpixel: 0,
        ws_ypixel: 0,
    };
    let rc = unsafe {
        libc::openpty(
            &mut master,
            &mut slave,
            std::ptr::null_mut(),
            std::ptr::null_mut(),
            &mut ws,
        )
    };
    if rc != 0 || master < 0 || slave < 0 {
        return None;
    }
    unsafe {
        Some((fs::File::from_raw_fd(master), fs::File::from_raw_fd(slave)))
    }
}

pub(super) fn run_privileged_pkg_cmd(distro: &DistroInfo, install: bool, pkgs: &[String], base_pct: u8, span_pct: u8, sudo_stdin: bool) -> Result<(), String> {
    let (tool, args) = build_pkg_action_args(distro, install, pkgs)?;
    let is_root = unsafe { libc::geteuid() } == 0;
    let mut sudo_pw = String::new();
    let mut cmd = if !is_root && sudo_stdin {
        if util::which("sudo").is_none() {
            return Err("sudo is not installed for privileged package operation".to_string());
        }
        let mut line = String::new();
        let _ = io::stdin().read_line(&mut line);
        sudo_pw = line.trim_end_matches(&['\r', '\n'][..]).to_string();
        if sudo_pw.is_empty() {
            return Err("Incorrect sudo password".to_string());
        }
        let mut c = Command::new("sudo");
        c.args(["-S", "-k", "-p", ""]).arg(&tool).args(&args);
        c
    } else if use_pkexec() {
        if util::which("pkexec").is_none() {
            return Err("pkexec is not installed for privileged package operation".to_string());
        }
        let mut c = Command::new("pkexec");
        c.arg(&tool);
        c.args(&args);
        c
    } else {
        let mut c = Command::new(&tool);
        c.args(&args);
        c
    };

    if distro.family == "debian" {
        cmd.env("DEBIAN_FRONTEND", "noninteractive");
    }

    emit_stage(
        base_pct,
        &format!(
            "{} {}...",
            if install { "Installing" } else { "Removing" },
            pkgs.join(", ")
        ),
    );

    if !sudo_pw.is_empty() {
        cmd.stdin(Stdio::piped());
    }
    let pty_master = if let Some((master, slave)) = open_pty_stdout() {
        cmd.stdout(Stdio::from(slave));
        Some(master)
    } else {
        cmd.stdout(Stdio::piped());
        None
    };
    cmd.stderr(Stdio::piped());
    let mut child = cmd
        .spawn()
        .map_err(|e| format!("failed to launch {tool}: {e}"))?;
    drop(cmd);

    if !sudo_pw.is_empty()
        && let Some(mut stdin) = child.stdin.take()
    {
        let _ = writeln!(stdin, "{sudo_pw}");
        let _ = stdin.flush();
    }

    let stderr_handle = child.stderr.take().map(|err| {
        thread::spawn(move || {
            let mut buf = String::new();
            let mut r = BufReader::new(err);
            let _ = r.read_to_string(&mut buf);
            buf
        })
    });

    if let Some(master) = pty_master {
        stream_progress_chunks(master, base_pct, span_pct);
    } else if let Some(stdout) = child.stdout.take() {
        stream_progress_chunks(stdout, base_pct, span_pct);
    }

    let status = child
        .wait()
        .map_err(|e| format!("failed waiting on {tool}: {e}"))?;
    let err_txt = stderr_handle
        .and_then(|h| h.join().ok())
        .unwrap_or_default();

    if !status.success() {
        let lower_err = err_txt.to_lowercase();
        if !sudo_pw.is_empty()
            && (lower_err.contains("incorrect password")
                || lower_err.contains("sorry, try again")
                || lower_err.contains("authentication failure"))
        {
            return Err("Incorrect sudo password".to_string());
        }
        let msg = err_txt
            .lines()
            .rev()
            .find(|l| !l.trim().is_empty())
            .unwrap_or("package operation failed or authentication was cancelled")
            .trim()
            .to_string();
        return Err(msg);
    }
    Ok(())
}

pub(super) fn run_flatpak_stream(args: &[&str], label: &str) -> Result<(), String> {
    if util::which("flatpak").is_none() {
        return Err("flatpak is not installed".to_string());
    }
    emit_stage(12, label);
    let mut cmd = Command::new("flatpak");
    cmd.args(args).stdout(Stdio::piped()).stderr(Stdio::piped());
    let mut child = cmd
        .spawn()
        .map_err(|e| format!("failed to launch flatpak: {e}"))?;

    let stderr_handle = child.stderr.take().map(|err| {
        thread::spawn(move || {
            let mut buf = String::new();
            let mut r = BufReader::new(err);
            let _ = r.read_to_string(&mut buf);
            buf
        })
    });

    if let Some(stdout) = child.stdout.take() {
        stream_progress_chunks(stdout, 15, 80);
    }

    let status = child
        .wait()
        .map_err(|e| format!("failed waiting on flatpak: {e}"))?;
    let err_txt = stderr_handle
        .and_then(|h| h.join().ok())
        .unwrap_or_default();
    if !status.success() {
        let msg = err_txt
            .lines()
            .rev()
            .find(|l| !l.trim().is_empty())
            .unwrap_or("flatpak operation failed")
            .trim()
            .to_string();
        return Err(msg);
    }
    Ok(())
}

pub(super) fn extract_percent(s: &str) -> Option<u8> {
    for tok in s.split_whitespace() {
        if let Some(num) = tok.strip_suffix('%')
            && let Ok(val) = num.trim().parse::<f32>()
        {
            return Some(val.round().clamp(0.0, 100.0) as u8);
        }
    }
    None
}

fn popularity_rank(id: &str) -> usize {
    POPULAR_FLATPAK_IDS
        .iter()
        .position(|p| p.eq_ignore_ascii_case(id))
        .unwrap_or(usize::MAX)
}

pub(super) fn rank_featured_flatpaks(
    apps: Vec<AppStreamApp>,
    installed_ids: &HashSet<String>,
    sort: &str,
    limit: usize,
) -> Vec<SoftwareItem> {
    let mut deduped: Vec<AppStreamApp> = Vec::new();
    let mut seen = HashSet::new();
    for app in apps {
        if seen.insert(app.id.to_lowercase()) {
            deduped.push(app);
        }
    }

    match sort {
        "updated" => {
            deduped.sort_by(|a, b| {
                b.release_ts
                    .cmp(&a.release_ts)
                    .then_with(|| popularity_rank(&a.id).cmp(&popularity_rank(&b.id)))
                    .then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase()))
            });
        }
        "name" => {
            // Prefer curated popular apps when sorting A-Z so users see recognizable titles first
            let mut curated: Vec<AppStreamApp> = deduped
                .iter()
                .filter(|a| popularity_rank(&a.id) != usize::MAX)
                .cloned()
                .collect();
            if curated.len() >= limit {
                deduped = curated;
            } else {
                let mut curated_ids: HashSet<String> =
                    curated.iter().map(|a| a.id.clone()).collect();
                for app in deduped {
                    if curated.len() >= limit {
                        break;
                    }
                    if !app.summary.is_empty() && curated_ids.insert(app.id.clone()) {
                        curated.push(app);
                    }
                }
                deduped = curated;
            }
            deduped.sort_by(|a, b| a.name.to_lowercase().cmp(&b.name.to_lowercase()));
        }
        _ => {
            // "popular" (default)
            deduped.sort_by(|a, b| {
                popularity_rank(&a.id)
                    .cmp(&popularity_rank(&b.id))
                    .then_with(|| b.release_ts.cmp(&a.release_ts))
                    .then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase()))
            });
        }
    }

    deduped
        .into_iter()
        .take(limit)
        .map(|app| SoftwareItem {
            id: app.id.clone(),
            name: app.name,
            summary: app.summary,
            version: app.version,
            source: "flatpak".to_string(),
            origin: app.remote,
            installed: installed_ids.contains(&app.id),
            icon: app.id,
            category: app.category,
            missing_packages: Vec::new(),
            keywords: String::new(),
        })
        .collect()
}

pub(super) fn featured_flatpaks(installed_ids: &HashSet<String>, sort: &str, limit: usize) -> Vec<SoftwareItem> {
    let files = find_local_appstream_files();
    if files.is_empty() {
        return Vec::new();
    }
    let mut all_apps = Vec::new();
    for (remote, path) in files {
        let Some(xml) = read_appstream_text(&path) else {
            continue;
        };
        all_apps.extend(parse_appstream_xml(&xml, &remote));
    }
    rank_featured_flatpaks(all_apps, installed_ids, sort, limit)
}
