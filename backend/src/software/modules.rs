use std::collections::{BTreeMap, HashSet};
use std::env;
use std::fs;
use std::io::{self};
use std::path::{Component, Path, PathBuf};
use std::process::{Command};
use crate::util;

use super::*;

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

pub(super) fn collect_core_packages(repo_root: &Path) -> HashSet<String> {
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
