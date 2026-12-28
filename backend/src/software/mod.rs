mod desktop;
mod distro;
mod local;
mod modules;

pub use distro::detect_distro;
pub use modules::{
    atomic_install_dir, catalog_modules_dir, is_valid_module_id, paths_overlap,
    runtime_modules_dir,
};

use desktop::*;
use distro::*;
use local::*;
use modules::*;

use std::collections::{HashMap, HashSet};
use std::fs;
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::process::Command;
use std::time::Duration;

use serde::{Deserialize, Serialize};
use serde_json::json;

use crate::util;

const RESERVED_MODULE_IDS: &[&str] = &[
    "settings",
    "files",
    "software",
    "picker",
    "portal",
    "appchooser",
    "weather",
];

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DistroInfo {
    pub id: String,
    pub family: String,
    pub pretty: String,
    pub pkg_mgr: String,
    pub aur_helper: String,
}

#[derive(Debug, Clone, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct IslandConfig {
    #[serde(default = "default_true")]
    pub attachable: bool,
    #[serde(default = "default_true")]
    pub detachable: bool,
    #[serde(default = "default_pref_width")]
    pub preferred_width: u32,
    #[serde(default = "default_pref_height")]
    pub preferred_height: u32,
}

impl Default for IslandConfig {
    fn default() -> Self {
        Self {
            attachable: true,
            detachable: true,
            preferred_width: 920,
            preferred_height: 626,
        }
    }
}

fn default_true() -> bool {
    true
}

fn default_pref_width() -> u32 {
    920
}

fn default_pref_height() -> u32 {
    626
}

fn default_category() -> String {
    "System".to_string()
}

fn default_icon() -> String {
    "layers".to_string()
}

fn default_version() -> String {
    "1.0.0".to_string()
}

#[derive(Debug, Clone, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ModuleDepManifest {
    pub id: String,
    pub label: String,
    #[serde(default)]
    pub probe: String,
    #[serde(default = "default_true")]
    pub required: bool,
    #[serde(default)]
    pub packages: HashMap<String, String>,
}

#[derive(Debug, Clone, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ModuleManifest {
    pub id: String,
    pub name: String,
    #[serde(default = "default_version")]
    pub version: String,
    #[serde(default)]
    pub description: String,
    #[serde(default = "default_category")]
    pub category: String,
    #[serde(default = "default_icon")]
    pub icon: String,
    #[serde(default)]
    pub keywords: String,
    #[serde(default)]
    pub entry_view: String,
    #[serde(default)]
    pub entry_service: String,
    #[serde(default)]
    pub island: IslandConfig,
    #[serde(default)]
    pub allow_background: bool,
    #[serde(default)]
    pub dependencies: Vec<ModuleDepManifest>,
    #[serde(default)]
    pub config_files: Vec<String>,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ModuleDepStatus {
    pub id: String,
    pub label: String,
    pub probe: String,
    pub required: bool,
    pub satisfied: bool,
    pub resolved_pkg: String,
    pub packages: HashMap<String, String>,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ModuleEntry {
    pub id: String,
    pub name: String,
    pub version: String,
    pub installed_version: String,
    pub description: String,
    pub category: String,
    pub icon: String,
    pub keywords: String,
    pub entry_view: String,
    pub entry_service: String,
    pub island: IslandConfig,
    pub installed: bool,
    pub update_available: bool,
    pub install_dir: String,
    pub catalog_path: String,
    pub deps: Vec<ModuleDepStatus>,
    pub missing_deps: Vec<String>,
    pub missing_packages: Vec<String>,
    pub removable_packages: Vec<String>,
    pub all_deps_ready: bool,
    pub allow_background: bool,
    pub config_files: Vec<String>,
}

#[derive(Debug, Clone, Serialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct SoftwareItem {
    pub id: String,
    pub name: String,
    pub summary: String,
    pub version: String,
    pub source: String,
    pub origin: String,
    pub installed: bool,
    pub icon: String,
    pub category: String,
    pub missing_packages: Vec<String>,
    pub keywords: String,
}

#[derive(Debug, Clone, Serialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct LocalAppEntry {
    pub id: String,
    pub name: String,
    pub summary: String,
    pub exec_path: String,
    pub desktop_path: String,
    pub icon: String,
    pub category: String,
    pub file_name: String,
    pub size_bytes: u64,
    pub source: String,
    pub installed: bool,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct FlatpakRemote {
    name: String,
    scope: String,
}

#[derive(Debug, Clone)]
struct DesktopEntry {
    name: String,
    summary: String,
    icon: String,
    category: String,
    path: PathBuf,
}

#[derive(Debug, Clone)]
struct AppStreamApp {
    id: String,
    name: String,
    summary: String,
    version: String,
    release_ts: i64,
    remote: String,
    category: String,
}

fn print_help() {
    println!(
        "paithosh software — Software Manager & Internal Module backend\n\n\
         USAGE:\n\
           paithosh software <ACTION> [ARGS...]\n\n\
         ACTIONS:\n\
           info                                              Show distro, package manager, flatpak & module paths\n\
           modules [--repo <path>]                           List Paithosh modules with dependency probe status\n\
           list [--source all|modules|flatpak|system|local]  List installed software across sources\n\
           local-list                                        List managed local AppImages / executables\n\
           local-add <file>                                  Copy executable into ~/.config/paithosh/apps/<app>/ and create .desktop\n\
           featured [--source ...] [--sort popular|updated|name] [--limit N]\n\
                                                             List featured/popular apps for Discover\n\
           search <query> [--source ...] [--limit N]         Search modules, Flatpak, and system packages\n\
           details --source <src> <id>                       Show detailed metadata for a package or app\n\
           install --source <src> <id> [OPTIONS]             Install module, Flatpak app, or system package\n\
           remove --source <src> <id> [OPTIONS]              Remove module, Flatpak app, system package, or local app\n\
           --self-test                                       Run built-in validation & parser checks"
    );
}

fn modules_to_items(modules: &[ModuleEntry], only_installed: bool) -> Vec<SoftwareItem> {
    modules
        .iter()
        .filter(|m| !only_installed || m.installed)
        .map(|m| SoftwareItem {
            id: m.id.clone(),
            name: m.name.clone(),
            summary: m.description.clone(),
            version: m.version.clone(),
            source: "modules".to_string(),
            origin: "paithosh".to_string(),
            installed: m.installed,
            icon: m.icon.clone(),
            category: m.category.clone(),
            missing_packages: m.missing_packages.clone(),
            keywords: m.keywords.clone(),
        })
        .collect()
}

fn sanitize_search_query(q: &str) -> Result<String, String> {
    let trimmed = q.trim();
    if trimmed.is_empty() {
        return Err("search query cannot be empty".to_string());
    }
    if trimmed.len() > 96 {
        return Err("search query is too long".to_string());
    }
    if trimmed.starts_with('-') {
        return Err("search query cannot start with '-'".to_string());
    }
    if trimmed.chars().any(|c| c.is_control()) {
        return Err("search query contains control characters".to_string());
    }
    Ok(trimmed.to_string())
}

fn emit_stage(pct: u8, text: &str) {
    emit_stage_ex(pct, text, "");
}

fn emit_stage_ex(pct: u8, text: &str, speed: &str) {
    let mut out = io::stdout().lock();
    let payload = if speed.is_empty() {
        json!({"type": "stage", "pct": pct, "text": text})
    } else {
        json!({"type": "stage", "pct": pct, "text": text, "speed": speed})
    };
    let _ = writeln!(out, "{payload}");
    let _ = out.flush();
}

fn emit_done(ok: bool, source: &str, id: &str, error: &str) {
    let mut out = io::stdout().lock();
    let _ = writeln!(
        out,
        "{}",
        json!({"type": "done", "ok": ok, "source": source, "id": id, "error": error})
    );
    let _ = out.flush();
}

fn action_info(repo_root: &Path, runtime_dir: &Path) -> i32 {
    let distro = detect_distro();
    let remotes = list_flatpak_remotes();
    let payload = json!({
        "distroId": distro.id,
        "distroFamily": distro.family,
        "distroPretty": distro.pretty,
        "pkgMgr": distro.pkg_mgr,
        "aurHelper": distro.aur_helper,
        "hasFlatpak": util::which("flatpak").is_some(),
        "flatpakRemotes": remotes,
        "catalogDir": catalog_modules_dir(repo_root).to_string_lossy(),
        "runtimeDir": runtime_dir.to_string_lossy(),
        "hasPkexec": util::which("pkexec").is_some(),
    });
    println!("{payload}");
    0
}

fn action_modules(repo_root: &Path, runtime_dir: &Path) -> i32 {
    let distro = detect_distro();
    let modules = collect_modules(repo_root, runtime_dir, &distro);
    match serde_json::to_string(&modules) {
        Ok(s) => {
            println!("{s}");
            0
        }
        Err(e) => {
            eprintln!("paithosh software: serialization failed: {e}");
            1
        }
    }
}

fn action_local_list() -> i32 {
    let apps_root = local_apps_dir();
    let desktop_root = user_applications_dir();
    let items = list_local_apps_in(&apps_root, &desktop_root);
    match serde_json::to_string(&items) {
        Ok(s) => {
            println!("{s}");
            0
        }
        Err(e) => {
            eprintln!("paithosh software: serialization failed: {e}");
            1
        }
    }
}

fn action_local_add(args: &[String]) -> i32 {
    let file_arg = args.iter().find(|a| !a.starts_with("--")).cloned();
    let Some(raw_path) = file_arg else {
        println!(
            "{}",
            json!({ "ok": false, "error": "usage: paithosh software local-add <file>" })
        );
        return 2;
    };
    let apps_root = local_apps_dir();
    let desktop_root = user_applications_dir();
    match add_local_app_in(Path::new(&raw_path), &apps_root, &desktop_root) {
        Ok(item) => {
            println!("{}", json!({ "ok": true, "item": item }));
            0
        }
        Err(err) => {
            println!("{}", json!({ "ok": false, "error": err }));
            1
        }
    }
}

fn action_list(args: &[String], repo_root: &Path, runtime_dir: &Path) -> i32 {
    let mut source = "all".to_string();
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--source" if i + 1 < args.len() => {
                source = args[i + 1].to_lowercase();
                i += 2;
            }
            _ => i += 1,
        }
    }
    if !matches!(source.as_str(), "all" | "modules" | "flatpak" | "system" | "local") {
        eprintln!("paithosh software: invalid --source '{source}'");
        return 2;
    }

    let distro = detect_distro();
    let mut out = Vec::new();
    if source == "all" || source == "modules" {
        let mods = collect_modules(repo_root, runtime_dir, &distro);
        out.extend(modules_to_items(&mods, true));
    }
    if source == "all" || source == "local" {
        let locals = list_local_apps_in(&local_apps_dir(), &user_applications_dir());
        out.extend(local_apps_to_items(&locals));
    }
    if source == "all" || source == "flatpak" {
        out.extend(list_installed_flatpaks());
    }
    if source == "all" || source == "system" {
        out.extend(list_installed_system_apps(&distro));
    }

    match serde_json::to_string(&out) {
        Ok(s) => {
            println!("{s}");
            0
        }
        Err(e) => {
            eprintln!("paithosh software: serialization failed: {e}");
            1
        }
    }
}

fn action_search(args: &[String], repo_root: &Path, runtime_dir: &Path) -> i32 {
    let mut query = String::new();
    let mut source = "all".to_string();
    let mut limit: usize = 32;
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--source" if i + 1 < args.len() => {
                source = args[i + 1].to_lowercase();
                i += 2;
            }
            "--limit" if i + 1 < args.len() => {
                limit = args[i + 1].parse::<usize>().unwrap_or(32).clamp(1, 100);
                i += 2;
            }
            val if query.is_empty() => {
                query = val.to_string();
                i += 1;
            }
            _ => i += 1,
        }
    }

    if !matches!(source.as_str(), "all" | "modules" | "flatpak" | "system") {
        eprintln!("paithosh software: invalid --source '{source}'");
        return 2;
    }
    let clean_q = match sanitize_search_query(&query) {
        Ok(q) => q,
        Err(e) => {
            eprintln!("paithosh software: {e}");
            return 2;
        }
    };
    let q_low = clean_q.to_lowercase();
    let distro = detect_distro();
    let mut results = Vec::new();

    if source == "all" || source == "modules" {
        let mods = collect_modules(repo_root, runtime_dir, &distro);
        for item in modules_to_items(&mods, false) {
            let hay = format!(
                "{} {} {} {}",
                item.id, item.name, item.summary, item.keywords
            )
            .to_lowercase();
            if hay.contains(&q_low) {
                results.push(item);
            }
        }
    }

    if source == "all" || source == "flatpak" {
        let fp_installed: HashSet<String> = list_installed_flatpaks()
            .into_iter()
            .map(|it| it.id)
            .collect();
        results.extend(search_flatpaks(&clean_q, &fp_installed, limit));
    }

    if source == "all" || source == "system" {
        let sys_installed: HashSet<String> = list_installed_system_apps(&distro)
            .into_iter()
            .map(|it| it.id)
            .collect();
        results.extend(search_system(&clean_q, &distro, &sys_installed, limit));
    }

    if results.len() > limit * 2 {
        results.truncate(limit * 2);
    }

    match serde_json::to_string(&results) {
        Ok(s) => {
            println!("{s}");
            0
        }
        Err(e) => {
            eprintln!("paithosh software: serialization failed: {e}");
            1
        }
    }
}

fn curated_system_packages(
    distro: &DistroInfo,
    installed_ids: &HashSet<String>,
    sort: &str,
    limit: usize,
) -> Vec<SoftwareItem> {
    // Popular cross-distro desktop packages so Discover & Spotlight always work even without Flatpak
    let catalog: &[(&str, &str, &str, &str, &str)] = &[
        ("obs-studio", "OBS Studio", "Free and open source software for video recording and live streaming.", "Media", "video stream record"),
        ("vlc", "VLC Media Player", "Cross-platform multimedia player for audio, video, and network streams.", "Media", "video audio player"),
        ("gimp", "GIMP", "GNU Image Manipulation Program for photo editing and graphic design.", "Media", "image editor photo"),
        ("audacity", "Audacity", "Multi-track audio editor and recorder for podcasts and music.", "Media", "audio sound edit"),
        ("blender", "Blender", "3D creation suite for modeling, animation, rendering, and VFX.", "Media", "3d render animation"),
        ("neovim", "Neovim", "Hyperextensible Vim-based text editor with built-in LSP support.", "Utilities", "editor code vim terminal"),
        ("btop", "btop", "Modern resource monitor showing CPU, memory, disks, and network.", "Utilities", "monitor system cpu"),
        ("fastfetch", "Fastfetch", "Fast, customizable system information tool for the terminal.", "Utilities", "system info terminal"),
        ("flameshot", "Flameshot", "Powerful yet simple screenshot software with in-place annotations.", "Utilities", "screenshot capture"),
        ("firefox", "Firefox", "Fast, private, and extensible web browser from Mozilla.", "Network", "browser web internet"),
        ("qbittorrent", "qBittorrent", "Open source BitTorrent client with built-in search and RSS.", "Network", "torrent download"),
        ("thunderbird", "Thunderbird", "Free email, calendar, and contacts client by Mozilla.", "Network", "email mail client"),
        ("obsidian", "Obsidian", "Local-first markdown knowledge base and linked note editor.", "Productivity", "notes markdown knowledge"),
        ("libreoffice", "LibreOffice", "Full-featured open source office suite for docs, sheets, and slides.", "Productivity", "office docs writer calc"),
        ("inkscape", "Inkscape", "Vector graphics editor for SVG illustrations, logos, and diagrams.", "Productivity", "vector svg design"),
    ];

    let mut items: Vec<SoftwareItem> = catalog
        .iter()
        .map(|(id, name, summary, category, keywords)| {
            let is_inst = installed_ids.contains(*id)
                || installed_ids.iter().any(|k| k.starts_with(&format!("{id}-")))
                || util::which(id).is_some();
            SoftwareItem {
                id: (*id).to_string(),
                name: (*name).to_string(),
                summary: (*summary).to_string(),
                version: String::new(),
                source: "system".to_string(),
                origin: distro.pkg_mgr.clone(),
                installed: is_inst,
                icon: "packages".to_string(),
                category: (*category).to_string(),
                missing_packages: Vec::new(),
                keywords: (*keywords).to_string(),
            }
        })
        .collect();

    if sort == "name" {
        items.sort_by(|a, b| a.name.to_lowercase().cmp(&b.name.to_lowercase()));
    } else if sort == "updated" {
        items.reverse();
    }
    items.truncate(limit);
    items
}

fn action_featured(args: &[String], repo_root: &Path, runtime_dir: &Path) -> i32 {
    let mut source = "all".to_string();
    let mut sort = "popular".to_string();
    let mut limit: usize = 24;
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--source" if i + 1 < args.len() => {
                source = args[i + 1].to_lowercase();
                i += 2;
            }
            "--sort" if i + 1 < args.len() => {
                sort = args[i + 1].to_lowercase();
                i += 2;
            }
            "--limit" if i + 1 < args.len() => {
                if let Ok(n) = args[i + 1].parse::<usize>() {
                    limit = n.clamp(1, 60);
                }
                i += 2;
            }
            _ => i += 1,
        }
    }

    let distro = detect_distro();
    let mut results = Vec::new();
    let mut seen_ids: HashSet<String> = HashSet::new();

    if source == "all" || source == "flatpak" {
        let fp_installed: HashSet<String> = list_installed_flatpaks()
            .into_iter()
            .map(|it| it.id)
            .collect();
        let fp_limit = if source == "all" { limit.min(10) } else { limit };
        for it in featured_flatpaks(&fp_installed, &sort, fp_limit) {
            seen_ids.insert(it.id.to_lowercase());
            results.push(it);
        }
    }

    if source == "all" || source == "system" {
        let sys_apps = list_installed_system_apps(&distro);
        let sys_installed: HashSet<String> = sys_apps.iter().map(|it| it.id.clone()).collect();
        let curated_limit = if source == "all" { 12 } else { limit };
        for it in curated_system_packages(&distro, &sys_installed, &sort, curated_limit) {
            if seen_ids.insert(it.id.to_lowercase()) {
                results.push(it);
            }
        }
        if source == "system" {
            let mut extra = sys_apps;
            extra.sort_by(|a, b| a.name.to_lowercase().cmp(&b.name.to_lowercase()));
            for it in extra {
                if results.len() >= limit {
                    break;
                }
                if seen_ids.insert(it.id.to_lowercase()) {
                    results.push(it);
                }
            }
        }
    }

    if source == "all" || source == "modules" {
        let mods = collect_modules(repo_root, runtime_dir, &distro);
        for it in modules_to_items(&mods, false) {
            if seen_ids.insert(it.id.to_lowercase()) {
                results.push(it);
            }
        }
    }

    if sort == "name" {
        results.sort_by(|a, b| a.name.to_lowercase().cmp(&b.name.to_lowercase()));
    }
    let cap = if source == "all" { limit.max(results.len().min(30)) } else { limit };
    results.truncate(cap);

    match serde_json::to_string(&results) {
        Ok(s) => {
            println!("{s}");
            0
        }
        Err(e) => {
            eprintln!("paithosh software: serialization failed: {e}");
            1
        }
    }
}

fn action_install(args: &[String], repo_root: &Path, runtime_dir: &Path) -> i32 {
    let mut source = String::new();
    let mut id = String::new();
    let mut origin = String::new();
    let mut no_deps = false;
    let mut force_user = false;
    let mut sudo_stdin = false;
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--source" if i + 1 < args.len() => {
                source = args[i + 1].to_lowercase();
                i += 2;
            }
            "--origin" if i + 1 < args.len() => {
                origin = args[i + 1].trim().to_string();
                i += 2;
            }
            "--no-deps" => {
                no_deps = true;
                i += 1;
            }
            "--user" => {
                force_user = true;
                i += 1;
            }
            "--sudo-stdin" => {
                sudo_stdin = true;
                i += 1;
            }
            val if id.is_empty() && !val.starts_with("--") => {
                id = val.to_string();
                i += 1;
            }
            _ => i += 1,
        }
    }

    if source.is_empty() || id.is_empty() {
        emit_done(false, &source, &id, "usage: install --source <modules|flatpak|system> <id>");
        return 2;
    }

    let distro = detect_distro();
    let res = match source.as_str() {
        "modules" => {
            if !is_valid_module_id(&id) {
                Err(format!("invalid module id '{id}'"))
            } else {
                let mods = collect_modules(repo_root, runtime_dir, &distro);
                match mods.into_iter().find(|m| m.id == id) {
                    None => Err(format!("module '{id}' not found in catalog")),
                    Some(entry) if entry.catalog_path.is_empty() => {
                        Err(format!("module '{id}' has no catalog source"))
                    }
                    Some(entry) => {
                        emit_stage(10, &format!("Checking dependencies for {}...", entry.name));
                        let dep_res = if !no_deps && !entry.missing_packages.is_empty() {
                            run_privileged_pkg_cmd(&distro, true, &entry.missing_packages, 20, 50, sudo_stdin)
                        } else {
                            Ok(())
                        };
                        dep_res.and_then(|_| {
                            emit_stage(80, &format!("Installing {} module files...", entry.name));
                            atomic_install_dir(Path::new(&entry.catalog_path), runtime_dir, &id)?;
                            emit_stage(100, &format!("{} installed", entry.name));
                            Ok(())
                        })
                    }
                }
            }
        }
        "flatpak" => {
            if !is_valid_pkg_name(&id) {
                Err(format!("invalid Flatpak ID '{id}'"))
            } else {
                let remotes = list_flatpak_remotes();
                let use_user = force_user
                    || (remotes.iter().any(|r| r.scope == "user")
                        && !remotes.iter().any(|r| r.scope == "system"));
                let scope_flag = if use_user { "--user" } else { "--system" };
                let chosen_origin = if !origin.is_empty() && is_valid_pkg_name(&origin) {
                    origin
                } else if remotes.iter().any(|r| r.name == "flathub") {
                    "flathub".to_string()
                } else {
                    String::new()
                };
                let mut fp_args = vec!["install", "-y", "--noninteractive", scope_flag];
                if !chosen_origin.is_empty() {
                    fp_args.push(chosen_origin.as_str());
                }
                fp_args.push(id.as_str());
                run_flatpak_stream(&fp_args, &format!("Installing Flatpak {id}..."))
            }
        }
        "system" => {
            if !is_valid_pkg_name(&id) {
                Err(format!("invalid package name '{id}'"))
            } else {
                run_privileged_pkg_cmd(&distro, true, &[id.clone()], 15, 80, sudo_stdin)
            }
        }
        other => Err(format!("unknown source '{other}'")),
    };

    match res {
        Ok(()) => {
            emit_done(true, &source, &id, "");
            0
        }
        Err(e) => {
            emit_done(false, &source, &id, &e);
            1
        }
    }
}

fn action_remove(args: &[String], repo_root: &Path, runtime_dir: &Path) -> i32 {
    let mut source = String::new();
    let mut id = String::new();
    let mut purge_data = false;
    let mut remove_deps = false;
    let mut sudo_stdin = false;
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--source" if i + 1 < args.len() => {
                source = args[i + 1].to_lowercase();
                i += 2;
            }
            "--purge-data" => {
                purge_data = true;
                i += 1;
            }
            "--remove-deps" => {
                remove_deps = true;
                i += 1;
            }
            "--sudo-stdin" => {
                sudo_stdin = true;
                i += 1;
            }
            val if id.is_empty() && !val.starts_with("--") => {
                id = val.to_string();
                i += 1;
            }
            _ => i += 1,
        }
    }

    if source.is_empty() || id.is_empty() {
        emit_done(false, &source, &id, "usage: remove --source <modules|flatpak|system> <id>");
        return 2;
    }

    let distro = detect_distro();
    let res = match source.as_str() {
        "modules" => {
            emit_stage(20, &format!("Removing module {id}..."));
            let cat_dir = catalog_modules_dir(repo_root);
            if paths_overlap(&cat_dir, runtime_dir) {
                Err("refusing to remove module from repository catalog directory".to_string())
            } else {
                let deps_to_remove = if remove_deps {
                    collect_modules(repo_root, runtime_dir, &distro)
                        .into_iter()
                        .find(|m| m.id == id)
                        .map(|m| m.removable_packages)
                        .unwrap_or_default()
                } else {
                    Vec::new()
                };
                let pkg_res = if !deps_to_remove.is_empty() {
                    run_privileged_pkg_cmd(&distro, false, &deps_to_remove, 35, 50, sudo_stdin)
                } else {
                    Ok(())
                };
                pkg_res.and_then(|_| {
                    safe_remove_module_dir(runtime_dir, &id, purge_data).map(|_| {
                        let done_msg = if deps_to_remove.is_empty() {
                            format!("Module {id} removed")
                        } else {
                            format!("Module {id} and packages removed")
                        };
                        emit_stage(100, &done_msg);
                    })
                })
            }
        }
        "flatpak" => {
            if !is_valid_pkg_name(&id) {
                Err(format!("invalid Flatpak ID '{id}'"))
            } else {
                run_flatpak_stream(
                    &["uninstall", "-y", "--noninteractive", id.as_str()],
                    &format!("Removing Flatpak {id}..."),
                )
            }
        }
        "local" => {
            emit_stage(40, &format!("Removing local app {id}..."));
            remove_local_app_in(&id, &local_apps_dir(), &user_applications_dir()).map(|_| {
                emit_stage(100, &format!("Local app {id} removed"));
            })
        }
        "system" => {
            if !is_valid_pkg_name(&id) {
                Err(format!("invalid package name '{id}'"))
            } else {
                run_privileged_pkg_cmd(&distro, false, &[id.clone()], 15, 80, sudo_stdin)
            }
        }
        other => Err(format!("unknown source '{other}'")),
    };

    match res {
        Ok(()) => {
            emit_done(true, &source, &id, "");
            0
        }
        Err(e) => {
            emit_done(false, &source, &id, &e);
            1
        }
    }
}

fn format_size_bytes(bytes: u64) -> String {
    if bytes == 0 {
        return String::new();
    }
    const KB: f64 = 1024.0;
    const MB: f64 = 1024.0 * 1024.0;
    const GB: f64 = 1024.0 * 1024.0 * 1024.0;
    let b = bytes as f64;
    if b >= GB {
        format!("{:.2} GB", b / GB)
    } else if b >= MB {
        format!("{:.1} MB", b / MB)
    } else if b >= KB {
        format!("{:.1} KB", b / KB)
    } else {
        format!("{bytes} B")
    }
}

fn dir_size_bytes(path: &Path) -> u64 {
    let Ok(meta) = fs::symlink_metadata(path) else {
        return 0;
    };
    if meta.is_file() {
        return meta.len();
    }
    if !meta.is_dir() {
        return 0;
    }
    let mut total = 0u64;
    let Ok(entries) = fs::read_dir(path) else {
        return 0;
    };
    for ent in entries.flatten() {
        total = total.saturating_add(dir_size_bytes(&ent.path()));
    }
    total
}

fn parse_kv_output(raw: &str) -> std::collections::HashMap<String, String> {
    let mut map = std::collections::HashMap::new();
    let mut last_key: Option<String> = None;
    for line in raw.lines() {
        if let Some((k, v)) = line.split_once(':') {
            let key = k.trim().to_lowercase();
            let val = v.trim();
            if !key.is_empty() && !key.contains("  ") && !line.starts_with(' ') && !line.starts_with('\t') {
                if !val.is_empty() {
                    map.entry(key.clone()).or_insert_with(|| val.to_string());
                } else {
                    map.entry(key.clone()).or_default();
                }
                last_key = Some(key);
                continue;
            }
        }
        if (line.starts_with(' ') || line.starts_with('\t')) && !line.trim().is_empty() {
            if let Some(ref k) = last_key {
                let entry = map.entry(k.clone()).or_default();
                if !entry.is_empty() {
                    entry.push('\n');
                }
                entry.push_str(line.trim());
            }
        }
    }
    map
}

fn split_dep_list(raw: &str) -> Vec<String> {
    raw.split(|c: char| c == ' ' || c == ',' || c == '\n')
        .map(|s| s.trim())
        .filter(|s| !s.is_empty() && *s != "None" && *s != "none")
        .map(|s| s.to_string())
        .take(24)
        .collect()
}

fn run_text(prog: &str, args: &[&str]) -> Option<String> {
    let mut cmd = Command::new(prog);
    cmd.args(args);
    let out = run_command_bounded(cmd, Duration::from_secs(6)).ok()?;
    if !out.status.success() {
        return None;
    }
    Some(String::from_utf8_lossy(&out.stdout).into_owned())
}

fn action_details(args: &[String], repo_root: &Path, runtime_dir: &Path) -> i32 {
    let mut source = String::new();
    let mut id = String::new();
    let mut origin = String::new();
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--source" if i + 1 < args.len() => {
                source = args[i + 1].clone();
                i += 2;
            }
            "--origin" if i + 1 < args.len() => {
                origin = args[i + 1].clone();
                i += 2;
            }
            val if !val.starts_with('-') && id.is_empty() => {
                id = val.to_string();
                i += 1;
            }
            _ => i += 1,
        }
    }
    if source.is_empty() || id.is_empty() {
        eprintln!("paithosh software details: usage: details --source <src> <id>");
        return 2;
    }

    let distro = detect_distro();
    let payload = match source.as_str() {
        "modules" => {
            let modules = collect_modules(repo_root, runtime_dir, &distro);
            let Some(m) = modules.into_iter().find(|x| x.id == id) else {
                eprintln!("paithosh software details: module '{id}' not found");
                return 1;
            };
            let loc = if m.installed && !m.install_dir.is_empty() {
                m.install_dir.clone()
            } else {
                m.catalog_path.clone()
            };
            let size = format_size_bytes(dir_size_bytes(Path::new(&loc)));
            let deps: Vec<String> = m
                .deps
                .iter()
                .map(|d| {
                    if !d.resolved_pkg.is_empty() {
                        d.resolved_pkg.clone()
                    } else {
                        d.label.clone()
                    }
                })
                .collect();
            json!({
                "id": m.id,
                "source": "modules",
                "name": m.name,
                "summary": m.description,
                "description": m.description,
                "version": m.version,
                "size": size,
                "license": "MIT",
                "origin": "paithosh",
                "homepage": "",
                "location": loc,
                "exec": "",
                "installed": m.installed,
                "dependencies": deps,
            })
        }
        "local" => {
            let locals = list_local_apps_in(&local_apps_dir(), &user_applications_dir());
            let Some(l) = locals.into_iter().find(|x| x.id == id) else {
                eprintln!("paithosh software details: local app '{id}' not found");
                return 1;
            };
            json!({
                "id": l.id,
                "source": "local",
                "name": l.name,
                "summary": l.summary,
                "description": l.summary,
                "version": "local",
                "size": format_size_bytes(l.size_bytes),
                "license": "",
                "origin": "local-app",
                "homepage": "",
                "location": l.exec_path,
                "exec": l.exec_path,
                "installed": true,
                "dependencies": [],
            })
        }
        "flatpak" => {
            let raw_local = run_text("flatpak", &["info", &id]);
            let installed = raw_local.is_some();
            let raw = raw_local.or_else(|| {
                let remote = if origin.is_empty() { "flathub" } else { origin.as_str() };
                run_text("flatpak", &["remote-info", remote, &id])
            }).unwrap_or_default();
            let kv = parse_kv_output(&raw);
            let mut deps = Vec::new();
            if let Some(rt) = kv.get("runtime").filter(|s| !s.is_empty()) {
                deps.push(rt.clone());
            }
            if let Some(sdk) = kv.get("sdk").filter(|s| !s.is_empty()) {
                deps.push(sdk.clone());
            }
            let loc = kv
                .get("location")
                .cloned()
                .unwrap_or_else(|| id.clone());
            json!({
                "id": id,
                "source": "flatpak",
                "name": kv.get("name").cloned().unwrap_or_else(|| id.clone()),
                "summary": kv.get("subject").cloned().unwrap_or_default(),
                "description": kv.get("subject").cloned().unwrap_or_default(),
                "version": kv.get("version").cloned().unwrap_or_default(),
                "size": kv.get("installed").or_else(|| kv.get("download")).cloned().unwrap_or_default(),
                "license": kv.get("license").cloned().unwrap_or_default(),
                "origin": kv.get("origin").cloned().unwrap_or_else(|| if origin.is_empty() { "flathub".to_string() } else { origin }),
                "homepage": "",
                "location": loc,
                "exec": if installed { format!("flatpak run {id}") } else { String::new() },
                "installed": installed,
                "dependencies": deps,
            })
        }
        _ => {
            let (raw, installed) = match distro.family.as_str() {
                "arch" => match run_text("pacman", &["-Qi", &id]) {
                    Some(s) => (s, true),
                    None => (run_text("pacman", &["-Si", &id]).unwrap_or_default(), false),
                },
                "debian" => match run_text("dpkg", &["-s", &id]) {
                    Some(s) => (s, true),
                    None => (run_text("apt-cache", &["show", &id]).unwrap_or_default(), false),
                },
                _ => match run_text("rpm", &["-qi", &id]) {
                    Some(s) => (s, true),
                    None => (run_text(distro.pkg_mgr.as_str(), &["info", &id]).unwrap_or_default(), false),
                },
            };
            let kv = parse_kv_output(&raw);
            let deps_raw = kv
                .get("depends on")
                .or_else(|| kv.get("depends"))
                .cloned()
                .unwrap_or_default();
            let raw_size = kv
                .get("installed size")
                .or_else(|| kv.get("size"))
                .or_else(|| kv.get("installed-size"))
                .cloned()
                .unwrap_or_default();
            let size = match raw_size.trim().parse::<u64>() {
                Ok(bytes) => format_size_bytes(bytes),
                Err(_) => raw_size,
            };
            let desc = kv
                .get("description")
                .or_else(|| kv.get("summary"))
                .cloned()
                .unwrap_or_default();
            let summary = kv
                .get("summary")
                .cloned()
                .unwrap_or_else(|| desc.lines().next().unwrap_or("").to_string());
            let pkg_origin = kv
                .get("repository")
                .or_else(|| kv.get("from repo"))
                .or_else(|| kv.get("packager"))
                .cloned()
                .unwrap_or_else(|| distro.pkg_mgr.clone());
            json!({
                "id": id,
                "source": "system",
                "name": kv.get("name").cloned().unwrap_or_else(|| id.clone()),
                "summary": summary,
                "description": desc,
                "version": kv.get("version").cloned().unwrap_or_default(),
                "size": size,
                "license": kv.get("licenses").or_else(|| kv.get("license")).cloned().unwrap_or_default(),
                "origin": pkg_origin,
                "homepage": kv.get("url").or_else(|| kv.get("homepage")).cloned().unwrap_or_default(),
                "location": id,
                "exec": "",
                "installed": installed,
                "dependencies": split_dep_list(&deps_raw),
            })
        }
    };
    println!("{payload}");
    0
}

fn self_test() -> i32 {
    assert!(is_valid_module_id("music"));
    assert!(is_valid_module_id("my-mod_2"));
    assert!(!is_valid_module_id("settings"));
    assert!(!is_valid_module_id("../evil"));
    assert!(!is_valid_module_id(""));
    assert!(is_safe_rel_path("MusicView.qml", false));
    assert_eq!(strip_ansi("\x1b[32m45%\x1b[0m"), "45%");
    assert_eq!(extract_percent("[1/3] Downloading foo 42% | 12.4 MiB/s"), Some(42));
    assert_eq!(extract_speed("[1/3] Downloading foo 42% | 12.4 MiB/s").as_deref(), Some("12.4 MiB/s"));
    assert_eq!(extract_speed("Downloading 850kB/s (60%)").as_deref(), Some("850kB/s"));
    assert!(!is_safe_rel_path("../secret", false));
    assert!(!is_safe_rel_path("/etc/passwd", false));
    assert!(is_valid_pkg_name("ffmpeg-free"));
    assert!(!is_valid_pkg_name("foo;rm"));
    assert!(!is_valid_pkg_name("-badflag"));

    let xml = r#"<components><component type="desktop-application"><id>org.videolan.VLC</id><name>VLC</name><summary>Media player</summary><releases><release version="3.0.21"/></releases></component></components>"#;
    let apps = parse_appstream_xml(xml, "flathub");
    assert_eq!(apps.len(), 1);
    assert_eq!(apps[0].id, "org.videolan.VLC");
    assert_eq!(apps[0].version, "3.0.21");

    let empty = HashSet::new();
    let dnf = parse_dnf_search("Matched fields: name\r\n vlc.x86_64\tMedia player\r\n", "dnf5", &empty, 10);
    assert_eq!(dnf.len(), 1);
    assert_eq!(dnf[0].id, "vlc");

    let pac = parse_pacman_search("extra/vlc 3.0.21-1\n    Video player\n", "pacman", &empty, 10);
    assert_eq!(pac.len(), 1);
    assert_eq!(pac[0].version, "3.0.21-1");

    let apt = parse_apt_search("vlc - multimedia player and streamer\n", &empty, 10);
    assert_eq!(apt.len(), 1);
    assert_eq!(apt[0].id, "vlc");

    println!("paithosh software self-test OK");
    0
}

pub fn run(args: &[String]) -> i32 {
    if args.is_empty() {
        print_help();
        return 2;
    }

    let mut explicit_repo: Option<String> = None;
    let mut forwarded = Vec::with_capacity(args.len());
    let mut i = 0;
    while i < args.len() {
        if args[i] == "--repo" && i + 1 < args.len() {
            explicit_repo = Some(args[i + 1].clone());
            i += 2;
        } else {
            forwarded.push(args[i].clone());
            i += 1;
        }
    }

    if forwarded.is_empty() {
        print_help();
        return 2;
    }

    let repo_root = detect_repo_root(explicit_repo.as_deref());
    let runtime_dir = runtime_modules_dir();

    match forwarded[0].as_str() {
        "-h" | "--help" => {
            print_help();
            0
        }
        "--self-test" => self_test(),
        "info" => action_info(&repo_root, &runtime_dir),
        "modules" => action_modules(&repo_root, &runtime_dir),
        "list" => action_list(&forwarded[1..], &repo_root, &runtime_dir),
        "local-list" => action_local_list(),
        "local-add" => action_local_add(&forwarded[1..]),
        "featured" => action_featured(&forwarded[1..], &repo_root, &runtime_dir),
        "search" => action_search(&forwarded[1..], &repo_root, &runtime_dir),
        "details" => action_details(&forwarded[1..], &repo_root, &runtime_dir),
        "install" => action_install(&forwarded[1..], &repo_root, &runtime_dir),
        "remove" => action_remove(&forwarded[1..], &repo_root, &runtime_dir),
        other => {
            eprintln!("paithosh software: unknown action '{other}'");
            2
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::env;
    use std::fs;
    use std::process::Command;
    use std::time::Duration;
    use std::os::unix::fs::PermissionsExt;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn temp_dir(tag: &str) -> PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        let p = env::temp_dir().join(format!("paithosh-sw-{tag}-{}-{nanos}", unsafe {
            libc::getpid()
        }));
        fs::create_dir_all(&p).unwrap();
        p
    }

    #[test]
    fn validates_ids_paths_and_packages() {
        assert!(is_valid_module_id("music"));
        assert!(is_valid_module_id("notes_2-beta"));
        assert!(!is_valid_module_id("settings"));
        assert!(!is_valid_module_id("software"));
        assert!(!is_valid_module_id("Music"));
        assert!(!is_valid_module_id("../escape"));

        assert!(is_safe_rel_path("MusicView.qml", false));
        assert!(is_safe_rel_path("", true));
        assert!(!is_safe_rel_path("", false));
        assert!(!is_safe_rel_path("../bad.qml", false));
        assert!(!is_safe_rel_path("/abs/bad.qml", false));

        assert!(is_valid_pkg_name("ffmpeg-free"));
        assert!(is_valid_pkg_name("org.videolan.VLC"));
        assert!(!is_valid_pkg_name("vlc;rm -rf /"));
        assert!(!is_valid_pkg_name("-y"));
    }

    #[test]
    fn parses_appstream_and_distro_search_outputs() {
        let xml = r#"
        <components version="0.8">
          <component type="desktop-application">
            <id>org.mozilla.firefox</id>
            <name>Firefox</name>
            <name xml:lang="vi">Trình duyệt Firefox</name>
            <summary>Fast &amp; Private Web Browser</summary>
            <developer><name>Mozilla</name></developer>
            <releases><release version="133.0" timestamp="1"/></releases>
            <categories><category>Network</category></categories>
          </component>
          <component type="addon">
            <id>ignored.addon</id>
            <name>Ignored</name>
          </component>
        </components>"#;
        let apps = parse_appstream_xml(xml, "flathub");
        assert_eq!(apps.len(), 1);
        assert_eq!(apps[0].id, "org.mozilla.firefox");
        assert_eq!(apps[0].name, "Firefox");
        assert_eq!(apps[0].summary, "Fast & Private Web Browser");
        assert_eq!(apps[0].version, "133.0");
        assert_eq!(apps[0].category, "Network");

        let inst: HashSet<String> = ["vlc".to_string()].into_iter().collect();
        let dnf = parse_dnf_search(
            "Matched fields: name (exact)\r\n vlc.x86_64\tMedia player\r\n vlc-cli.noarch\tCLI\r\n",
            "dnf5",
            &inst,
            10,
        );
        assert_eq!(dnf.len(), 2);
        assert!(dnf[0].installed);
        assert!(!dnf[1].installed);

        let pac = parse_pacman_search(
            "extra/vlc 3.0.21-1 [installed]\n    Multi-platform player\nextra/mpv 0.39.0-1\n    Video player\n",
            "pacman",
            &HashSet::new(),
            10,
        );
        assert_eq!(pac.len(), 2);
        assert!(pac[0].installed);
        assert_eq!(pac[1].id, "mpv");

        let apt = parse_apt_search(
            "mpv - video player based on MPlayer/mplayer2\n",
            &HashSet::new(),
            10,
        );
        assert_eq!(apt.len(), 1);
        assert_eq!(apt[0].id, "mpv");

        let fp = parse_flatpak_list(
            "com.obsproject.Studio\tOBS Studio\t33.0.3\tLive stream\tflathub\tsystem\n",
        );
        assert_eq!(fp.len(), 1);
        assert_eq!(fp[0].origin, "flathub (system)");
    }

    #[test]
    fn builds_distro_pkg_commands_and_atomic_install_remove() {
        let fed = DistroInfo {
            id: "fedora".into(),
            family: "fedora".into(),
            pretty: "Fedora".into(),
            pkg_mgr: "dnf5".into(),
            aur_helper: String::new(),
        };
        let (bin, args) = build_pkg_action_args(&fed, true, &["mpv".into()]).unwrap();
        assert_eq!(bin, "dnf5");
        assert_eq!(args, vec!["install", "-y", "--", "mpv"]);

        let arch = DistroInfo {
            id: "arch".into(),
            family: "arch".into(),
            pretty: "Arch".into(),
            pkg_mgr: "pacman".into(),
            aur_helper: "paru".into(),
        };
        let (bin_a, args_a) = build_pkg_action_args(&arch, false, &["mpv".into()]).unwrap();
        assert_eq!(bin_a, "pacman");
        assert_eq!(args_a, vec!["-R", "--noconfirm", "--", "mpv"]);

        let tmp = temp_dir("lifecycle");
        let cat_mod = tmp.join("catalog").join("sample");
        fs::create_dir_all(cat_mod.join("scripts")).unwrap();
        fs::write(
            cat_mod.join("module.json"),
            r#"{"id":"sample","name":"Sample","entryView":"SampleView.qml","configFiles":["sample.json"]}"#,
        )
        .unwrap();
        fs::write(cat_mod.join("SampleView.qml"), "// qml\n").unwrap();
        let script = cat_mod.join("scripts").join("run.sh");
        fs::write(&script, "#!/bin/sh\necho ok\n").unwrap();
        fs::set_permissions(&script, fs::Permissions::from_mode(0o755)).unwrap();

        let runtime = tmp.join("runtime");
        let dest = atomic_install_dir(&cat_mod, &runtime, "sample").unwrap();
        assert!(dest.join("SampleView.qml").is_file());
        let mode = fs::metadata(dest.join("scripts").join("run.sh"))
            .unwrap()
            .permissions()
            .mode();
        assert_ne!(mode & 0o111, 0);

        safe_remove_module_dir(&runtime, "sample", false).unwrap();
        assert!(!dest.exists());
        let _ = fs::remove_dir_all(tmp);
    }

    #[test]
    fn computes_allow_background_and_exclusive_removable_packages() {
        let tmp = temp_dir("removable_deps");
        let repo = tmp.join("repo");
        let cat = repo.join("modules");
        let runtime = tmp.join("runtime");
        fs::create_dir_all(cat.join("alpha")).unwrap();
        fs::create_dir_all(cat.join("beta")).unwrap();

        // Both modules use `sh` (always present on Linux -> satisfied: true) as required dep,
        // plus alpha has an exclusive `sh`? No: give alpha `true` (exclusive) and `sh` (shared) and `ls` (optional).
        fs::write(
            cat.join("alpha").join("module.json"),
            r#"{
                "id": "alpha",
                "name": "Alpha",
                "entryView": "AlphaView.qml",
                "dependencies": [
                    { "id": "exclusive-req", "label": "Excl", "probe": "bin:sh", "required": true, "packages": { "fedora": "alpha-only", "arch": "alpha-only", "debian": "alpha-only" } },
                    { "id": "shared-req", "label": "Shared", "probe": "bin:sh", "required": true, "packages": { "fedora": "shared-pkg", "arch": "shared-pkg", "debian": "shared-pkg" } },
                    { "id": "opt-dep", "label": "Opt", "probe": "bin:sh", "required": false, "packages": { "fedora": "opt-pkg", "arch": "opt-pkg", "debian": "opt-pkg" } }
                ]
            }"#,
        )
        .unwrap();
        fs::write(cat.join("alpha").join("AlphaView.qml"), "// qml\n").unwrap();

        fs::write(
            cat.join("beta").join("module.json"),
            r#"{
                "id": "beta",
                "name": "Beta",
                "entryView": "BetaView.qml",
                "allowBackground": true,
                "dependencies": [
                    { "id": "shared-req", "label": "Shared", "probe": "bin:sh", "required": true, "packages": { "fedora": "shared-pkg", "arch": "shared-pkg", "debian": "shared-pkg" } }
                ]
            }"#,
        )
        .unwrap();
        fs::write(cat.join("beta").join("BetaView.qml"), "// qml\n").unwrap();

        atomic_install_dir(&cat.join("alpha"), &runtime, "alpha").unwrap();
        atomic_install_dir(&cat.join("beta"), &runtime, "beta").unwrap();

        let distro = DistroInfo {
            id: "fedora".into(),
            family: "fedora".into(),
            pretty: "Fedora".into(),
            pkg_mgr: "dnf5".into(),
            aur_helper: String::new(),
        };
        let entries = collect_modules(&repo, &runtime, &distro);
        let alpha = entries.iter().find(|m| m.id == "alpha").unwrap();
        let beta = entries.iter().find(|m| m.id == "beta").unwrap();

        assert!(!alpha.allow_background);
        assert!(beta.allow_background);
        assert_eq!(alpha.removable_packages, vec!["alpha-only".to_string()]);
        assert!(beta.removable_packages.is_empty());

        let _ = fs::remove_dir_all(tmp);
    }

    #[test]
    fn excludes_core_packages_from_removable_packages() {
        let tmp = std::env::temp_dir().join(format!(
            "paithosh-core-pkg-filter-test-{}",
            std::process::id()
        ));
        let _ = fs::remove_dir_all(&tmp);
        let repo = tmp.join("repo");
        let audit_dir = repo.join("installer").join("lib");
        fs::create_dir_all(&audit_dir).unwrap();

        fs::write(
            audit_dir.join("audit.sh"),
            r#"#!/usr/bin/env bash
cat <<'EOF'
{"packages":[
  {"pkg":"core-shell-pkg","group":"core","required":true},
  {"pkg":"optional-noncore-pkg","group":"extra","required":false}
]}
EOF
"#,
        )
        .unwrap();

        let core = collect_core_packages(&repo);
        assert!(core.contains("core-shell-pkg"));
        assert!(!core.contains("optional-noncore-pkg"));

        let _ = fs::remove_dir_all(tmp);
    }

    #[test]
    fn ranks_featured_flatpaks_by_popular_updated_and_name() {
        let xml = r#"
        <components version="0.8">
          <component type="desktop-application">
            <id>org.example.Zebra</id>
            <name>Zebra</name>
            <summary>Newest release</summary>
            <releases><release version="2.0" timestamp="1760000000"/></releases>
          </component>
          <component type="desktop-application">
            <id>org.videolan.VLC</id>
            <name>VLC</name>
            <summary>Media player</summary>
            <releases><release version="3.0.21" timestamp="1710000000"/></releases>
          </component>
          <component type="desktop-application">
            <id>org.blender.Blender</id>
            <name>Blender</name>
            <summary>3D creation suite</summary>
            <releases><release version="4.3" timestamp="1740000000"/></releases>
          </component>
        </components>"#;
        let apps = parse_appstream_xml(xml, "flathub");
        assert_eq!(apps.len(), 3);
        let inst: HashSet<String> = ["org.videolan.VLC".to_string()].into_iter().collect();

        let by_pop = rank_featured_flatpaks(apps.clone(), &inst, "popular", 10);
        assert_eq!(by_pop[0].id, "org.videolan.VLC");
        assert!(by_pop[0].installed);
        assert_eq!(by_pop[1].id, "org.blender.Blender");

        let by_upd = rank_featured_flatpaks(apps.clone(), &inst, "updated", 10);
        assert_eq!(by_upd[0].id, "org.example.Zebra");
        assert_eq!(by_upd[1].id, "org.blender.Blender");

        let by_name = rank_featured_flatpaks(apps, &inst, "name", 10);
        assert_eq!(by_name[0].name, "Blender");
        assert_eq!(by_name[1].name, "VLC");
        assert_eq!(by_name[2].name, "Zebra");
    }

    #[test]
    fn test_paths_overlap_existing_and_nonexisting() {
        let tmp = temp_dir("overlap");
        let a = tmp.join("repo").join("modules");
        let b = tmp.join("repo").join("modules").join("music");
        let c = tmp.join("paithosh-modules");
        fs::create_dir_all(&a).unwrap();
        assert!(paths_overlap(&a, &a));
        assert!(paths_overlap(&a, &b));
        assert!(paths_overlap(&b, &a));
        assert!(paths_overlap(&a.join("..").join("modules"), &a));
        assert!(!paths_overlap(&a, &c));
        assert!(!paths_overlap(&b, &c));
        let _ = fs::remove_dir_all(tmp);
    }

    #[test]
    fn test_runtime_modules_dir_distinct_from_repo_and_migration_safety() {
        let tmp = temp_dir("mig");

        // 1. Standalone non-repo install migrates legacy paithosh/modules -> paithosh-modules
        let standalone_dh = tmp.join("standalone");
        let legacy_mod = standalone_dh.join("paithosh").join("modules").join("music");
        fs::create_dir_all(&legacy_mod).unwrap();
        fs::write(legacy_mod.join("module.json"), "{}").unwrap();
        let resolved = runtime_modules_dir_for(&standalone_dh);
        assert_eq!(resolved, standalone_dh.join("paithosh-modules"));
        assert!(resolved.join("music").join("module.json").is_file());
        assert!(!standalone_dh.join("paithosh").join("modules").exists());

        // 2. Git repo checkout NEVER has its modules/ moved or touched
        let repo_dh = tmp.join("repo_dh");
        let repo_dir = repo_dh.join("paithosh");
        fs::create_dir_all(repo_dir.join(".git")).unwrap();
        fs::create_dir_all(repo_dir.join("modules").join("music")).unwrap();
        fs::write(repo_dir.join("modules").join("music").join("module.json"), "{}").unwrap();
        let resolved_repo = runtime_modules_dir_for(&repo_dh);
        assert_eq!(resolved_repo, repo_dh.join("paithosh-modules"));
        assert!(repo_dir.join("modules").join("music").join("module.json").is_file());
        assert!(!resolved_repo.exists());

        let _ = fs::remove_dir_all(tmp);
    }

    #[test]
    fn test_atomic_install_dir_refuses_overlap() {
        let tmp = temp_dir("refuse_overlap");
        let cat_dir = tmp.join("repo").join("modules");
        let cat_mod = cat_dir.join("music");
        fs::create_dir_all(&cat_mod).unwrap();
        fs::write(cat_mod.join("module.json"), r#"{"id":"music","name":"Music"}"#).unwrap();

        let err = atomic_install_dir(&cat_mod, &cat_dir, "music").unwrap_err();
        assert!(err.contains("refusing"), "{err}");
        let err2 = atomic_install_dir(&cat_mod, &cat_mod, "sub").unwrap_err();
        assert!(err2.contains("refusing"), "{err2}");
        let _ = fs::remove_dir_all(tmp);
    }

    #[test]
    fn test_local_app_add_list_and_remove() {
        let tmp = temp_dir("local_apps");
        let src_dir = tmp.join("downloads");
        let apps_root = tmp.join("config").join("paithosh").join("apps");
        let desktop_root = tmp.join("share").join("applications");
        fs::create_dir_all(&src_dir).unwrap();

        let src_file = src_dir.join("My_Cool_Tool.sh");
        fs::write(&src_file, "#!/bin/sh\necho hi\n").unwrap();

        let added = add_local_app_in(&src_file, &apps_root, &desktop_root).unwrap();
        assert_eq!(added.id, "my-cool-tool");
        assert_eq!(added.name, "My Cool Tool");
        assert_eq!(added.source, "local");
        assert!(Path::new(&added.exec_path).is_file());
        assert_eq!(
            Path::new(&added.exec_path),
            apps_root.join("my-cool-tool").join("My_Cool_Tool.sh")
        );
        assert!(Path::new(&added.desktop_path).is_file());

        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            let mode = fs::metadata(&added.exec_path).unwrap().permissions().mode();
            assert_ne!(mode & 0o111, 0, "copied file must be executable");
        }

        let listed = list_local_apps_in(&apps_root, &desktop_root);
        assert_eq!(listed.len(), 1);
        assert_eq!(listed[0].id, "my-cool-tool");

        remove_local_app_in("my-cool-tool", &apps_root, &desktop_root).unwrap();
        assert!(!apps_root.join("my-cool-tool").exists());
        assert!(!Path::new(&added.desktop_path).exists());
        assert!(list_local_apps_in(&apps_root, &desktop_root).is_empty());

        let _ = fs::remove_dir_all(tmp);
    }

    #[test]
    fn test_resolve_rpm_owners_mixed_and_multi_owned() {
        let paths: Vec<String> = vec![
            "/usr/share/applications/a.desktop".into(),
            "/usr/share/applications/unowned.desktop".into(),
            "/usr/share/applications/multi.desktop".into(),
            "/usr/share/applications/b.desktop".into(),
        ];
        let sim = |batch: &[String]| -> Option<String> {
            let mut lines = Vec::new();
            for p in batch {
                match p.as_str() {
                    "/usr/share/applications/a.desktop" => {
                        lines.push("pkg-a\t1.0\tApp A".to_string());
                    }
                    "/usr/share/applications/unowned.desktop" => {
                        lines.push(format!("file {p} is not owned by any package"));
                    }
                    "/usr/share/applications/multi.desktop" => {
                        lines.push("pkg-m1\t2.0\tMulti First".to_string());
                        lines.push("pkg-m2\t2.1\tMulti Second".to_string());
                    }
                    "/usr/share/applications/b.desktop" => {
                        lines.push("pkg-b\t3.0\tApp B".to_string());
                    }
                    _ => lines.push(format!("error: missing {p}")),
                }
            }
            Some(lines.join("\n"))
        };

        let mut out = HashMap::new();
        resolve_rpm_owners_with(&paths, &sim, &mut out);
        assert_eq!(out.len(), 3);
        assert_eq!(
            out.get(Path::new("/usr/share/applications/a.desktop")),
            Some(&("pkg-a".to_string(), "1.0".to_string(), "App A".to_string()))
        );
        assert_eq!(out.get(Path::new("/usr/share/applications/unowned.desktop")), None);
        assert_eq!(
            out.get(Path::new("/usr/share/applications/multi.desktop")),
            Some(&("pkg-m1".to_string(), "2.0".to_string(), "Multi First".to_string()))
        );
        assert_eq!(
            out.get(Path::new("/usr/share/applications/b.desktop")),
            Some(&("pkg-b".to_string(), "3.0".to_string(), "App B".to_string()))
        );
    }

    #[test]
    fn test_run_command_bounded_drains_large_stdout_without_deadlock() {
        let mut cmd = Command::new("sh");
        cmd.args(["-c", "head -c 300000 /dev/zero | tr '\\0' 'x'"]);
        let out = run_command_bounded(cmd, Duration::from_secs(5)).expect("must not deadlock");
        assert!(out.status.success());
        assert_eq!(out.stdout.len(), 300_000);
    }

    #[test]
    fn test_find_elf_payload_offset_elf32_elf64_and_invalid() {
        let tmp = env::temp_dir().join(format!("paithosh-elf-test-{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        fs::create_dir_all(&tmp).unwrap();

        // ELF64 LE with section header ending at 128 and SquashFS magic right after
        let mut elf64 = vec![0u8; 128 + 16];
        elf64[0..4].copy_from_slice(b"\x7fELF");
        elf64[4] = 2; // ELF64
        elf64[5] = 1; // LE
        elf64[40..48].copy_from_slice(&64u64.to_le_bytes()); // e_shoff
        elf64[58..60].copy_from_slice(&64u16.to_le_bytes()); // e_shentsize
        elf64[60..62].copy_from_slice(&1u16.to_le_bytes()); // e_shnum
        elf64[128..132].copy_from_slice(b"hsqs");
        let p64 = tmp.join("test64.AppImage");
        fs::write(&p64, &elf64).unwrap();
        assert_eq!(find_elf_payload_offset(&p64), Some(128));

        // ELF32 LE with program header segment ending at 160 and SquashFS magic right after
        let mut elf32 = vec![0u8; 160 + 8];
        elf32[0..4].copy_from_slice(b"\x7fELF");
        elf32[4] = 1; // ELF32
        elf32[5] = 1; // LE
        elf32[28..32].copy_from_slice(&52u32.to_le_bytes()); // e_phoff
        elf32[42..44].copy_from_slice(&32u16.to_le_bytes()); // e_phentsize
        elf32[44..46].copy_from_slice(&1u16.to_le_bytes()); // e_phnum
        elf32[52 + 4..52 + 8].copy_from_slice(&84u32.to_le_bytes()); // p_offset
        elf32[52 + 16..52 + 20].copy_from_slice(&76u32.to_le_bytes()); // p_filesz -> 160
        elf32[160..164].copy_from_slice(b"hsqs");
        let p32 = tmp.join("test32.AppImage");
        fs::write(&p32, &elf32).unwrap();
        assert_eq!(find_elf_payload_offset(&p32), Some(160));

        // ELF without SquashFS magic returns None
        let p_nomagic = tmp.join("nomagic.AppImage");
        elf64[128..132].copy_from_slice(b"NOPE");
        fs::write(&p_nomagic, &elf64).unwrap();
        assert_eq!(find_elf_payload_offset(&p_nomagic), None);

        // Non-ELF returns None
        let p_txt = tmp.join("notelf.AppImage");
        fs::write(&p_txt, b"#!/bin/sh\necho pwned\n").unwrap();
        assert_eq!(find_elf_payload_offset(&p_txt), None);

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn test_desktop_escaping_and_utf8_truncation() {
        assert_eq!(sanitize_desktop_value("Good\r\nExec=evil"), "Good  Exec=evil");
        assert_eq!(
            escape_desktop_exec_arg("/opt/a\"b\\c$d`e%f\r\ng"),
            "/opt/a\\\"b\\\\c\\$d\\`e%%fg"
        );

        let mut s = "a".repeat(199);
        s.push('é'); // spans bytes 199..201
        s.push_str("tail");
        let end = truncate_utf8_len(&s, 200);
        assert_eq!(end, 199);
        assert!(s.is_char_boundary(end));

        let xml = format!(
            "<component type=\"desktop\"><id>org.example.App</id><name>App</name><release version=\"1.0\" attr=\"{s}\"/></component>"
        );
        let parsed = parse_appstream_xml(&xml, "flathub");
        assert_eq!(parsed.len(), 1);
    }
}
