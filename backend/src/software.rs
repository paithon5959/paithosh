use std::collections::{BTreeMap, HashMap, HashSet};
use std::env;
use std::fs;
use std::io::{self, BufReader, Read, Seek, SeekFrom, Write};
use std::path::{Component, Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::thread;
use std::time::{Duration, Instant};

use flate2::read::GzDecoder;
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
           install --source <src> <id> [OPTIONS]             Install module, Flatpak app, or system package\n\
           remove --source <src> <id> [OPTIONS]              Remove module, Flatpak app, system package, or local app\n\
           --self-test                                       Run built-in validation & parser checks"
    );
}

pub fn is_valid_module_id(id: &str) -> bool {
    if id.is_empty() || id.len() > 48 || RESERVED_MODULE_IDS.contains(&id) {
        return false;
    }
    let bytes = id.as_bytes();
    if !(bytes[0].is_ascii_lowercase() || bytes[0].is_ascii_digit()) {
        return false;
    }
    bytes
        .iter()
        .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || *b == b'_' || *b == b'-')
}

pub fn is_safe_rel_path(rel: &str, allow_empty: bool) -> bool {
    if rel.is_empty() {
        return allow_empty;
    }
    if rel.contains('\0') || rel.contains('\\') || rel.starts_with('/') {
        return false;
    }
    let path = Path::new(rel);
    if path.is_absolute() {
        return false;
    }
    for comp in path.components() {
        match comp {
            Component::Normal(_) => {}
            Component::CurDir => {}
            Component::ParentDir | Component::RootDir | Component::Prefix(_) => return false,
        }
    }
    true
}

pub fn is_valid_pkg_name(pkg: &str) -> bool {
    if pkg.is_empty() || pkg.len() > 128 || pkg.contains("..") {
        return false;
    }
    let bytes = pkg.as_bytes();
    if !bytes[0].is_ascii_alphanumeric() {
        return false;
    }
    bytes.iter().all(|b| {
        b.is_ascii_alphanumeric()
            || matches!(b, b'.' | b'+' | b'_' | b':' | b'@' | b'/' | b'-')
    })
}

pub fn validate_manifest(m: &ModuleManifest) -> Result<(), String> {
    if !is_valid_module_id(&m.id) {
        return Err(format!("invalid or reserved module id '{}'", m.id));
    }
    if m.name.trim().is_empty() {
        return Err(format!("module '{}' must specify a non-empty name", m.id));
    }
    if !is_safe_rel_path(&m.entry_view, false) {
        return Err(format!(
            "module '{}' has unsafe entryView '{}'",
            m.id, m.entry_view
        ));
    }
    if !is_safe_rel_path(&m.entry_service, true) {
        return Err(format!(
            "module '{}' has unsafe entryService '{}'",
            m.id, m.entry_service
        ));
    }
    for cf in &m.config_files {
        if !is_safe_rel_path(cf, false) {
            return Err(format!("module '{}' has unsafe configFile '{}'", m.id, cf));
        }
    }
    for dep in &m.dependencies {
        if dep.id.trim().is_empty() || dep.label.trim().is_empty() {
            return Err(format!("module '{}' has dependency missing id/label", m.id));
        }
        for (fam, pkg_spec) in &dep.packages {
            if !matches!(fam.as_str(), "fedora" | "arch" | "debian") {
                return Err(format!(
                    "module '{}' dep '{}' has unsupported distro '{}'",
                    m.id, dep.id, fam
                ));
            }
            for tok in pkg_spec.split_whitespace() {
                if !is_valid_pkg_name(tok) {
                    return Err(format!(
                        "module '{}' dep '{}' has invalid package token '{}'",
                        m.id, dep.id, tok
                    ));
                }
            }
        }
    }
    Ok(())
}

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

fn normalize_path(path: &Path) -> PathBuf {
    let abs = if path.is_absolute() {
        path.to_path_buf()
    } else {
        env::current_dir()
            .map(|c| c.join(path))
            .unwrap_or_else(|_| path.to_path_buf())
    };
    let mut existing = abs.clone();
    let mut tail = Vec::new();
    while !existing.exists() {
        let Some(name) = existing.file_name().map(|n| n.to_os_string()) else {
            break;
        };
        tail.push(name);
        let Some(parent) = existing.parent() else {
            break;
        };
        existing = parent.to_path_buf();
    }
    let mut base = fs::canonicalize(&existing).unwrap_or(existing);
    for comp in tail.into_iter().rev() {
        if comp == "." {
            continue;
        }
        if comp == ".." {
            base.pop();
        } else {
            base.push(comp);
        }
    }
    let mut cleaned = PathBuf::new();
    for c in base.components() {
        match c {
            Component::CurDir => {}
            Component::ParentDir => {
                cleaned.pop();
            }
            other => cleaned.push(other.as_os_str()),
        }
    }
    cleaned
}

pub fn paths_overlap(a: &Path, b: &Path) -> bool {
    let na = normalize_path(a);
    let nb = normalize_path(b);
    na == nb || na.starts_with(&nb) || nb.starts_with(&na)
}

fn migrate_legacy_runtime_modules_dir_in(data_home: &Path, new_dir: &Path) {
    if new_dir.exists() {
        return;
    }
    let legacy_parent = data_home.join("paithosh");
    let legacy = legacy_parent.join("modules");
    // Only migrate standalone non-repo installs; never touch a git checkout's tracked catalog
    if !legacy.is_dir()
        || legacy_parent.join(".git").exists()
        || legacy_parent.join("shell").join("shell.qml").is_file()
    {
        return;
    }
    if let Some(parent) = new_dir.parent() {
        let _ = fs::create_dir_all(parent);
    }
    if fs::rename(&legacy, new_dir).is_err() {
        if copy_dir_recursive(&legacy, new_dir).is_ok() {
            let _ = fs::remove_dir_all(&legacy);
        } else {
            let _ = fs::remove_dir_all(new_dir);
        }
    }
}

pub fn runtime_modules_dir_for(data_home: &Path) -> PathBuf {
    let new_dir = data_home.join("paithosh-modules");
    migrate_legacy_runtime_modules_dir_in(data_home, &new_dir);
    new_dir
}

pub fn runtime_modules_dir() -> PathBuf {
    if let Ok(over) = env::var("PAITHOSH_MODULES_DIR")
        && !over.trim().is_empty()
    {
        return PathBuf::from(over.trim());
    }
    runtime_modules_dir_for(&util::data_home())
}

pub fn detect_repo_root(explicit: Option<&str>) -> PathBuf {
    if let Some(p) = explicit
        && !p.trim().is_empty()
    {
        return PathBuf::from(p.trim());
    }
    if let Ok(p) = env::var("PAITHOSH_REPO_ROOT")
        && !p.trim().is_empty()
    {
        return PathBuf::from(p.trim());
    }
    if let Some(r) = util::resolve_repo_root() {
        return r;
    }
    if let Ok(exe) = env::current_exe() {
        for anc in exe.ancestors().skip(1) {
            if anc.join("modules").is_dir() || anc.join("shell").join("shell.qml").is_file() {
                return anc.to_path_buf();
            }
        }
    }
    if let Ok(cwd) = env::current_dir() {
        for anc in cwd.ancestors() {
            if anc.join("modules").is_dir() || anc.join("shell").join("shell.qml").is_file() {
                return anc.to_path_buf();
            }
        }
    }
    util::data_home().join("paithosh")
}

pub fn catalog_modules_dir(repo_root: &Path) -> PathBuf {
    repo_root.join("modules")
}

fn simple_glob_match(pattern: &str, text: &str) -> bool {
    let p: Vec<char> = pattern.chars().collect();
    let s: Vec<char> = text.chars().collect();
    let (mut pi, mut si) = (0usize, 0usize);
    let (mut star_pi, mut star_si) = (None, 0usize);

    while si < s.len() {
        if pi < p.len() && (p[pi] == '?' || p[pi] == s[si]) {
            pi += 1;
            si += 1;
        } else if pi < p.len() && p[pi] == '*' {
            star_pi = Some(pi);
            star_si = si;
            pi += 1;
        } else if let Some(sp) = star_pi {
            pi = sp + 1;
            star_si += 1;
            si = star_si;
        } else {
            return false;
        }
    }
    while pi < p.len() && p[pi] == '*' {
        pi += 1;
    }
    pi == p.len()
}

fn path_glob_exists(pattern: &str) -> bool {
    if !pattern.contains('*') && !pattern.contains('?') {
        return Path::new(pattern).exists();
    }
    let pat = pattern.trim();
    let is_abs = pat.starts_with('/');
    let parts: Vec<&str> = pat
        .split('/')
        .filter(|seg| !seg.is_empty())
        .collect();
    if parts.is_empty() {
        return false;
    }
    let start = if is_abs {
        PathBuf::from("/")
    } else {
        PathBuf::from(".")
    };
    fn walk(dir: &Path, parts: &[&str], idx: usize) -> bool {
        if idx >= parts.len() {
            return dir.exists();
        }
        let seg = parts[idx];
        if !seg.contains('*') && !seg.contains('?') {
            let next = dir.join(seg);
            return walk(&next, parts, idx + 1);
        }
        let Ok(entries) = fs::read_dir(dir) else {
            return false;
        };
        for entry in entries.flatten() {
            let name = entry.file_name();
            let Some(name_str) = name.to_str() else {
                continue;
            };
            if simple_glob_match(seg, name_str) && walk(&entry.path(), parts, idx + 1) {
                return true;
            }
        }
        false
    }
    walk(&start, &parts, 0)
}

pub fn probe_dependency(probe: &str) -> bool {
    let trimmed = probe.trim();
    if trimmed.is_empty() {
        return true;
    }
    if let Some(bins) = trimmed.strip_prefix("bin:") {
        return bins
            .split(',')
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .any(|b| util::which(b).is_some());
    }
    if let Some(globs) = trimmed.strip_prefix("glob:") {
        return globs
            .split(';')
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .any(path_glob_exists);
    }
    util::which(trimmed).is_some()
}

fn load_manifest_from_dir(dir: &Path) -> Option<ModuleManifest> {
    let path = dir.join("module.json");
    let raw = fs::read_to_string(&path).ok()?;
    let manifest: ModuleManifest = serde_json::from_str(&raw).ok()?;
    if validate_manifest(&manifest).is_err() {
        return None;
    }
    Some(manifest)
}

fn scan_manifests(root_dir: &Path) -> BTreeMap<String, (PathBuf, ModuleManifest)> {
    let mut out = BTreeMap::new();
    let Ok(entries) = fs::read_dir(root_dir) else {
        return out;
    };
    for entry in entries.flatten() {
        let p = entry.path();
        if !p.is_dir() {
            continue;
        }
        if let Some(name) = p.file_name().and_then(|s| s.to_str())
            && name.starts_with('.')
        {
            continue;
        }
        if let Some(m) = load_manifest_from_dir(&p) {
            out.insert(m.id.clone(), (p, m));
        }
    }
    out
}

pub fn collect_modules(repo_root: &Path, runtime_dir: &Path, distro: &DistroInfo) -> Vec<ModuleEntry> {
    let catalog = scan_manifests(&catalog_modules_dir(repo_root));
    let installed = scan_manifests(runtime_dir);

    let mut all_ids: Vec<String> = catalog
        .keys()
        .chain(installed.keys())
        .cloned()
        .collect::<HashSet<_>>()
        .into_iter()
        .collect();
    all_ids.sort();

    let mut entries = Vec::with_capacity(all_ids.len());
    for id in all_ids {
        let cat = catalog.get(&id);
        let inst = installed.get(&id);
        let (active_manifest, catalog_path) = match (cat, inst) {
            (Some((cp, cm)), _) => (cm, cp.to_string_lossy().to_string()),
            (None, Some((_, im))) => (im, String::new()),
            (None, None) => continue,
        };
        let (is_installed, install_dir, installed_version) = match inst {
            Some((ip, im)) => (
                true,
                ip.to_string_lossy().to_string(),
                im.version.clone(),
            ),
            None => (false, String::new(), String::new()),
        };
        let update_available = is_installed && cat.is_some() && installed_version != active_manifest.version;

        let mut deps = Vec::with_capacity(active_manifest.dependencies.len());
        let mut missing_deps = Vec::new();
        let mut missing_packages = Vec::new();
        let mut seen_pkgs = HashSet::new();

        for dep in &active_manifest.dependencies {
            let satisfied = probe_dependency(&dep.probe);
            let resolved_pkg = dep
                .packages
                .get(&distro.family)
                .cloned()
                .unwrap_or_default();
            if dep.required && !satisfied {
                missing_deps.push(dep.id.clone());
                for tok in resolved_pkg.split_whitespace() {
                    if seen_pkgs.insert(tok.to_string()) {
                        missing_packages.push(tok.to_string());
                    }
                }
            }
            deps.push(ModuleDepStatus {
                id: dep.id.clone(),
                label: dep.label.clone(),
                probe: dep.probe.clone(),
                required: dep.required,
                satisfied,
                resolved_pkg,
                packages: dep.packages.clone(),
            });
        }

        let all_deps_ready = missing_deps.is_empty();
        entries.push(ModuleEntry {
            id: active_manifest.id.clone(),
            name: active_manifest.name.clone(),
            version: active_manifest.version.clone(),
            installed_version,
            description: active_manifest.description.clone(),
            category: active_manifest.category.clone(),
            icon: active_manifest.icon.clone(),
            keywords: active_manifest.keywords.clone(),
            entry_view: active_manifest.entry_view.clone(),
            entry_service: active_manifest.entry_service.clone(),
            island: active_manifest.island.clone(),
            installed: is_installed,
            update_available,
            install_dir,
            catalog_path,
            deps,
            missing_deps,
            missing_packages,
            removable_packages: Vec::new(),
            all_deps_ready,
            allow_background: active_manifest.allow_background,
            config_files: active_manifest.config_files.clone(),
        });
    }

    // Compute exclusive removable packages per module (required + satisfied, not used by other installed modules or shell core)
    let core_pkgs = collect_core_packages(repo_root);
    for i in 0..entries.len() {
        let mut other_pkgs: HashSet<String> = HashSet::new();
        for (j, other) in entries.iter().enumerate() {
            if j == i || !other.installed {
                continue;
            }
            for d in &other.deps {
                for tok in d.resolved_pkg.split_whitespace() {
                    other_pkgs.insert(tok.to_string());
                }
            }
        }
        let mut seen = HashSet::new();
        let mut removable = Vec::new();
        for d in &entries[i].deps {
            if d.required && d.satisfied {
                for tok in d.resolved_pkg.split_whitespace() {
                    if !other_pkgs.contains(tok)
                        && !core_pkgs.contains(tok)
                        && seen.insert(tok.to_string())
                    {
                        removable.push(tok.to_string());
                    }
                }
            }
        }
        entries[i].removable_packages = removable;
    }

    entries
}

fn collect_core_packages(repo_root: &Path) -> HashSet<String> {
    let audit_sh = repo_root.join("installer").join("lib").join("audit.sh");
    if !audit_sh.is_file() {
        return HashSet::new();
    }
    let Ok(out) = Command::new("bash").arg(&audit_sh).arg("--json").output() else {
        return HashSet::new();
    };
    if !out.status.success() {
        return HashSet::new();
    }
    let Ok(val) = serde_json::from_slice::<serde_json::Value>(&out.stdout) else {
        return HashSet::new();
    };
    let mut core = HashSet::new();
    if let Some(pkgs) = val.get("packages").and_then(|v| v.as_array()) {
        for item in pkgs {
            let is_core = item.get("group").and_then(|v| v.as_str()) == Some("core")
                || item.get("required").and_then(|v| v.as_bool()) == Some(true);
            if !is_core {
                continue;
            }
            if let Some(pkg_str) = item.get("pkg").and_then(|v| v.as_str()) {
                for tok in pkg_str.split_whitespace() {
                    core.insert(tok.to_string());
                }
            }
        }
    }
    core
}

fn list_flatpak_remotes() -> Vec<FlatpakRemote> {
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

fn list_installed_flatpaks() -> Vec<SoftwareItem> {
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

fn map_desktop_category(cats: &str) -> String {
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

fn list_installed_system_apps(distro: &DistroInfo) -> Vec<SoftwareItem> {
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

fn resolve_rpm_owners_with<F>(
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

fn truncate_utf8_len(s: &str, max_bytes: usize) -> usize {
    if s.len() <= max_bytes {
        return s.len();
    }
    let mut end = max_bytes;
    while end > 0 && !s.is_char_boundary(end) {
        end -= 1;
    }
    end
}

fn parse_appstream_xml(xml: &str, remote: &str) -> Vec<AppStreamApp> {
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

fn run_command_bounded(mut cmd: Command, timeout: Duration) -> Result<std::process::Output, String> {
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

fn search_flatpaks(query: &str, installed_ids: &HashSet<String>, limit: usize) -> Vec<SoftwareItem> {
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

fn search_system(query: &str, distro: &DistroInfo, installed_ids: &HashSet<String>, limit: usize) -> Vec<SoftwareItem> {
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

fn strip_ansi(s: &str) -> String {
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

fn extract_speed(s: &str) -> Option<String> {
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

fn run_privileged_pkg_cmd(distro: &DistroInfo, install: bool, pkgs: &[String], base_pct: u8, span_pct: u8, sudo_stdin: bool) -> Result<(), String> {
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

fn copy_dir_recursive(src: &Path, dst: &Path) -> io::Result<()> {
    fs::create_dir_all(dst)?;
    for entry in fs::read_dir(src)? {
        let entry = entry?;
        let name = entry.file_name();
        let name_str = name.to_string_lossy();
        if name_str == "__pycache__"
            || name_str == ".git"
            || name_str.ends_with(".swp")
            || name_str.ends_with(".tmp")
            || name_str.ends_with('~')
            || name_str.starts_with(".#")
        {
            continue;
        }
        let s_path = entry.path();
        let d_path = dst.join(&name);
        let meta = fs::symlink_metadata(&s_path)?;
        if meta.file_type().is_symlink() {
            continue;
        }
        if meta.is_dir() {
            copy_dir_recursive(&s_path, &d_path)?;
        } else if meta.is_file() {
            fs::copy(&s_path, &d_path)?;
            let perms = meta.permissions();
            fs::set_permissions(&d_path, perms)?;
        }
    }
    Ok(())
}

pub fn atomic_install_dir(src: &Path, runtime_dir: &Path, id: &str) -> Result<PathBuf, String> {
    if !is_valid_module_id(id) {
        return Err(format!("invalid module id '{id}'"));
    }
    if !src.is_dir() {
        return Err(format!("module catalog directory missing: {}", src.display()));
    }
    let target = runtime_dir.join(id);
    if paths_overlap(src, &target) || paths_overlap(src, runtime_dir) {
        return Err("refusing to install module over its own catalog directory".to_string());
    }
    fs::create_dir_all(runtime_dir).map_err(|e| format!("failed creating runtime dir: {e}"))?;

    let pid = unsafe { libc::getpid() };
    let staging = runtime_dir.join(format!(".staging-{id}-{pid}"));
    let backup = runtime_dir.join(format!(".backup-{id}-{pid}"));

    let _ = fs::remove_dir_all(&staging);
    let _ = fs::remove_dir_all(&backup);

    copy_dir_recursive(src, &staging).map_err(|e| {
        let _ = fs::remove_dir_all(&staging);
        format!("failed copying module files: {e}")
    })?;

    if target.exists() {
        fs::rename(&target, &backup).map_err(|e| {
            let _ = fs::remove_dir_all(&staging);
            format!("failed preparing target replace: {e}")
        })?;
    }

    if let Err(e) = fs::rename(&staging, &target) {
        if backup.exists() {
            let _ = fs::rename(&backup, &target);
        }
        let _ = fs::remove_dir_all(&staging);
        return Err(format!("failed finalizing module install: {e}"));
    }

    if backup.exists() {
        let _ = fs::remove_dir_all(&backup);
    }
    Ok(target)
}

pub fn safe_remove_module_dir(runtime_dir: &Path, id: &str, purge_data: bool) -> Result<(), String> {
    if !is_valid_module_id(id) {
        return Err(format!("invalid module id '{id}'"));
    }
    let target = runtime_dir.join(id);
    if !target.exists() {
        return Err(format!("module '{id}' is not installed"));
    }
    let manifest = load_manifest_from_dir(&target);
    let canon_root = fs::canonicalize(runtime_dir)
        .map_err(|e| format!("cannot canonicalize modules dir: {e}"))?;
    let canon_target = fs::canonicalize(&target)
        .map_err(|e| format!("cannot canonicalize module dir: {e}"))?;
    if !canon_target.starts_with(&canon_root) || canon_target == canon_root {
        return Err("refusing to remove path outside modules directory".to_string());
    }
    fs::remove_dir_all(&canon_target).map_err(|e| format!("failed removing module dir: {e}"))?;

    if purge_data && let Some(m) = manifest {
        let cfg_base = util::config_home().join("paithosh");
        if let Ok(canon_cfg) = fs::canonicalize(&cfg_base) {
            for rel in &m.config_files {
                if !is_safe_rel_path(rel, false) {
                    continue;
                }
                let p = cfg_base.join(rel);
                if p.exists()
                    && let Ok(cp) = fs::canonicalize(&p)
                    && cp.starts_with(&canon_cfg)
                    && cp != canon_cfg
                {
                    if cp.is_dir() {
                        let _ = fs::remove_dir_all(cp);
                    } else {
                        let _ = fs::remove_file(cp);
                    }
                }
            }
        }
    }
    Ok(())
}

fn run_flatpak_stream(args: &[&str], label: &str) -> Result<(), String> {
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

fn extract_percent(s: &str) -> Option<u8> {
    for tok in s.split_whitespace() {
        if let Some(num) = tok.strip_suffix('%')
            && let Ok(val) = num.trim().parse::<f32>()
        {
            return Some(val.round().clamp(0.0, 100.0) as u8);
        }
    }
    None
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

fn local_apps_dir() -> PathBuf {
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

fn user_applications_dir() -> PathBuf {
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

fn find_elf_payload_offset(path: &Path) -> Option<u64> {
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

fn sanitize_desktop_value(raw: &str) -> String {
    raw.replace(['\r', '\n'], " ").trim().to_string()
}

fn escape_desktop_exec_arg(arg: &str) -> String {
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

fn add_local_app_in(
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

fn list_local_apps_in(_apps_root: &Path, desktop_root: &Path) -> Vec<LocalAppEntry> {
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

fn local_apps_to_items(entries: &[LocalAppEntry]) -> Vec<SoftwareItem> {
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

fn remove_local_app_in(id: &str, apps_root: &Path, desktop_root: &Path) -> Result<(), String> {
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

fn popularity_rank(id: &str) -> usize {
    POPULAR_FLATPAK_IDS
        .iter()
        .position(|p| p.eq_ignore_ascii_case(id))
        .unwrap_or(usize::MAX)
}

fn rank_featured_flatpaks(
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

fn featured_flatpaks(installed_ids: &HashSet<String>, sort: &str, limit: usize) -> Vec<SoftwareItem> {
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

fn action_featured(args: &[String], repo_root: &Path, runtime_dir: &Path) -> i32 {
    let mut source = "all".to_string();
    let mut sort = "popular".to_string();
    let mut limit: usize = 18;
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

    if source == "all" || source == "modules" {
        let mods = collect_modules(repo_root, runtime_dir, &distro);
        results.extend(modules_to_items(&mods, false));
    }

    if source == "all" || source == "flatpak" {
        let fp_installed: HashSet<String> = list_installed_flatpaks()
            .into_iter()
            .map(|it| it.id)
            .collect();
        let remaining = limit.saturating_sub(results.len()).max(1);
        results.extend(featured_flatpaks(&fp_installed, &sort, remaining));
    }

    if source == "system" {
        let mut sys = list_installed_system_apps(&distro);
        sys.sort_by(|a, b| a.name.to_lowercase().cmp(&b.name.to_lowercase()));
        sys.truncate(limit);
        results.extend(sys);
    }

    if sort == "name" {
        results.sort_by(|a, b| a.name.to_lowercase().cmp(&b.name.to_lowercase()));
    }
    results.truncate(limit);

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
