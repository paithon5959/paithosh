use std::collections::HashMap;
use std::env;
use std::ffi::CString;
use std::fs;
use std::io::{self, Write};
use std::os::unix::ffi::OsStrExt;
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};

use serde::Serialize;

use crate::software;

const DEBOUNCE_MS: u64 = 250;

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub enum ChangeKind {
    View = 1,
    Service = 2,
    Manifest = 3,
}

impl ChangeKind {
    pub fn as_str(self) -> &'static str {
        match self {
            ChangeKind::View => "view",
            ChangeKind::Service => "service",
            ChangeKind::Manifest => "manifest",
        }
    }
}

#[derive(Serialize)]
struct ReloadEvent<'a> {
    event: &'static str,
    #[serde(rename = "moduleId")]
    module_id: &'a str,
    kind: &'a str,
    rev: u64,
}

pub fn is_ignored_name(name: &str) -> bool {
    name.is_empty()
        || name == "__pycache__"
        || name == ".git"
        || name.starts_with(".#")
        || name.ends_with('~')
        || name.ends_with(".swp")
        || name.ends_with(".swx")
        || name.ends_with(".tmp")
}

pub fn classify_rel_path(rel: &str, entry_service: Option<&str>) -> ChangeKind {
    let norm = rel.trim_start_matches('/');
    if norm == "module.json" {
        return ChangeKind::Manifest;
    }
    if norm.starts_with("scripts/") {
        return ChangeKind::Service;
    }
    if let Some(svc) = entry_service {
        let svc_norm = svc.trim_start_matches('/');
        if !svc_norm.is_empty() && norm == svc_norm {
            return ChangeKind::Service;
        }
    }
    if norm.ends_with("Service.qml") {
        return ChangeKind::Service;
    }
    ChangeKind::View
}

fn read_entry_service(mod_dir: &Path) -> Option<String> {
    let raw = fs::read_to_string(mod_dir.join("module.json")).ok()?;
    let val: serde_json::Value = serde_json::from_str(&raw).ok()?;
    val.get("entryService")
        .and_then(|v| v.as_str())
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
}

pub fn sync_if_installed(
    catalog_dir: &Path,
    runtime_dir: &Path,
    id: &str,
) -> Result<bool, String> {
    if software::paths_overlap(catalog_dir, runtime_dir) {
        return Ok(false);
    }
    if !software::is_valid_module_id(id) {
        return Ok(false);
    }
    let src = catalog_dir.join(id);
    if !src.is_dir() || !src.join("module.json").is_file() {
        return Ok(false);
    }
    let installed_target = runtime_dir.join(id);
    if !installed_target.is_dir() {
        return Ok(false);
    }
    software::atomic_install_dir(&src, runtime_dir, id)?;
    Ok(true)
}

struct InotifyWatcher {
    fd: i32,
    wd_to_path: HashMap<i32, PathBuf>,
}

impl InotifyWatcher {
    fn new() -> io::Result<Self> {
        let fd = unsafe { libc::inotify_init1(libc::IN_NONBLOCK | libc::IN_CLOEXEC) };
        if fd < 0 {
            return Err(io::Error::last_os_error());
        }
        Ok(Self {
            fd,
            wd_to_path: HashMap::new(),
        })
    }

    fn add_dir_recursive(&mut self, dir: &Path) {
        let is_real_dir = fs::symlink_metadata(dir)
            .map(|m| m.file_type().is_dir())
            .unwrap_or(false);
        if !is_real_dir {
            return;
        }
        if let Some(name) = dir.file_name().and_then(|n| n.to_str()) {
            if is_ignored_name(name) {
                return;
            }
        }
        if let Ok(c_path) = CString::new(dir.as_os_str().as_bytes()) {
            let mask = libc::IN_CLOSE_WRITE
                | libc::IN_CREATE
                | libc::IN_DELETE
                | libc::IN_MOVED_TO
                | libc::IN_MOVED_FROM
                | libc::IN_DELETE_SELF;
            let wd = unsafe { libc::inotify_add_watch(self.fd, c_path.as_ptr(), mask) };
            if wd >= 0 {
                self.wd_to_path.insert(wd, dir.to_path_buf());
            }
        }
        if let Ok(entries) = fs::read_dir(dir) {
            for entry in entries.flatten() {
                if !entry.file_type().map(|ft| ft.is_dir()).unwrap_or(false) {
                    continue;
                }
                self.add_dir_recursive(&entry.path());
            }
        }
    }

    fn read_events(&mut self, catalog_dir: &Path, dirty: &mut HashMap<String, ChangeKind>) -> io::Result<()> {
        let mut buf = [0u8; 8192];
        loop {
            let n = unsafe { libc::read(self.fd, buf.as_mut_ptr() as *mut libc::c_void, buf.len()) };
            if n < 0 {
                let err = io::Error::last_os_error();
                if err.kind() == io::ErrorKind::WouldBlock {
                    break;
                }
                return Err(err);
            }
            if n == 0 {
                break;
            }
            let total = n as usize;
            let mut offset = 0usize;
            let hdr_size = std::mem::size_of::<libc::inotify_event>();
            while offset + hdr_size <= total {
                let ev = unsafe {
                    std::ptr::read_unaligned(buf.as_ptr().add(offset) as *const libc::inotify_event)
                };
                let name_len = ev.len as usize;
                let next_offset = offset + hdr_size + name_len;
                if next_offset > total {
                    break;
                }
                if (ev.mask & libc::IN_IGNORED) != 0 {
                    self.wd_to_path.remove(&ev.wd);
                    offset = next_offset;
                    continue;
                }

                let name = if name_len > 0 {
                    let slice = &buf[offset + hdr_size..next_offset];
                    let end = slice.iter().position(|&b| b == 0).unwrap_or(slice.len());
                    String::from_utf8_lossy(&slice[..end]).to_string()
                } else {
                    String::new()
                };

                if let Some(parent_dir) = self.wd_to_path.get(&ev.wd).cloned() {
                    if !name.is_empty() && !is_ignored_name(&name) {
                        let full_path = parent_dir.join(&name);
                        if (ev.mask & libc::IN_ISDIR) != 0
                            && (ev.mask & (libc::IN_CREATE | libc::IN_MOVED_TO)) != 0
                        {
                            self.add_dir_recursive(&full_path);
                        }
                        if let Ok(rel_to_catalog) = full_path.strip_prefix(catalog_dir) {
                            let mut comps = rel_to_catalog.components();
                            if let Some(first) = comps.next() {
                                let mod_id = first.as_os_str().to_string_lossy().to_string();
                                if software::is_valid_module_id(&mod_id) {
                                    let rel_inside = comps.as_path().to_string_lossy().to_string();
                                    let entry_svc = read_entry_service(&catalog_dir.join(&mod_id));
                                    let kind = classify_rel_path(&rel_inside, entry_svc.as_deref());
                                    let cur = dirty.entry(mod_id).or_insert(ChangeKind::View);
                                    if kind > *cur {
                                        *cur = kind;
                                    }
                                }
                            }
                        }
                    }
                }
                offset = next_offset;
            }
        }
        Ok(())
    }
}

impl Drop for InotifyWatcher {
    fn drop(&mut self) {
        if self.fd >= 0 {
            unsafe { libc::close(self.fd) };
        }
    }
}

fn print_help() {
    println!(
        "paithosh module-watch — Watch repo modules/ and hot-sync installed modules\n\n\
         USAGE:\n\
           paithosh module-watch [--repo <PATH>]\n\n\
         OPTIONS:\n\
           --repo <PATH>   Repository root containing modules/ (default: current directory)\n\
           -h, --help      Show this help"
    );
}

pub fn run(args: &[String]) -> i32 {
    run_impl(args, None)
}

pub fn run_worker(args: &[String], ctx: crate::daemon::WorkerCtx) -> i32 {
    run_impl(args, Some(ctx))
}

fn run_impl(args: &[String], ctx: Option<crate::daemon::WorkerCtx>) -> i32 {
    let mut repo_root: Option<PathBuf> = None;
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "-h" | "--help" => {
                print_help();
                return 0;
            }
            "--repo" => {
                if i + 1 >= args.len() {
                    eprintln!("paithosh module-watch: --repo requires a path");
                    return 2;
                }
                repo_root = Some(PathBuf::from(&args[i + 1]));
                i += 2;
            }
            other => {
                eprintln!("paithosh module-watch: unknown argument '{other}'");
                return 2;
            }
        }
    }

    let repo = repo_root.unwrap_or_else(|| env::current_dir().unwrap_or_else(|_| PathBuf::from(".")));
    let catalog_dir = software::catalog_modules_dir(&repo);
    let runtime_dir = software::runtime_modules_dir();

    if !catalog_dir.is_dir() {
        eprintln!(
            "paithosh module-watch: catalog modules directory not found: {}",
            catalog_dir.display()
        );
        return 1;
    }
    if software::paths_overlap(&catalog_dir, &runtime_dir) {
        eprintln!(
            "paithosh module-watch: refusing to watch overlapping catalog ({}) and runtime ({}) dirs",
            catalog_dir.display(),
            runtime_dir.display()
        );
        return 1;
    }

    if ctx.is_none() {
        unsafe {
            libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGTERM);
        }
    }
    let mut watcher = match InotifyWatcher::new() {
        Ok(w) => w,
        Err(e) => {
            eprintln!("paithosh module-watch: inotify init failed: {e}");
            return 1;
        }
    };
    watcher.add_dir_recursive(&catalog_dir);

    let mut dirty: HashMap<String, ChangeKind> = HashMap::new();
    let mut last_event_at: Option<Instant> = None;
    let mut revs: HashMap<String, u64> = HashMap::new();
    let stdout = io::stdout();

    loop {
        if ctx.as_ref().is_some_and(|c| c.is_stopped()) {
            return 0;
        }
        let timeout_ms = if dirty.is_empty() { 250 } else { 100 };
        let mut pfd = libc::pollfd {
            fd: watcher.fd,
            events: libc::POLLIN,
            revents: 0,
        };
        let rc = unsafe { libc::poll(&mut pfd, 1, timeout_ms) };
        if rc < 0 {
            let err = io::Error::last_os_error();
            if err.kind() == io::ErrorKind::Interrupted {
                continue;
            }
            eprintln!("paithosh module-watch: poll failed: {err}");
            return 1;
        }

        if (pfd.revents & libc::POLLIN) != 0 {
            let prev_len = dirty.len();
            if let Err(e) = watcher.read_events(&catalog_dir, &mut dirty) {
                eprintln!("paithosh module-watch: read failed: {e}");
                return 1;
            }
            if !dirty.is_empty() || dirty.len() > prev_len {
                last_event_at = Some(Instant::now());
            }
        }

        if !dirty.is_empty() {
            let elapsed = last_event_at
                .map(|t| t.elapsed() >= Duration::from_millis(DEBOUNCE_MS))
                .unwrap_or(false);
            if elapsed {
                let batch = std::mem::take(&mut dirty);
                last_event_at = None;
                let mut keys: Vec<String> = batch.keys().cloned().collect();
                keys.sort();

                for id in keys {
                    let kind = batch[&id];
                    match sync_if_installed(&catalog_dir, &runtime_dir, &id) {
                        Ok(true) => {
                            let rev = revs.entry(id.clone()).or_insert(0);
                            *rev += 1;
                            let ev = ReloadEvent {
                                event: "reloaded",
                                module_id: &id,
                                kind: kind.as_str(),
                                rev: *rev,
                            };
                            if let Some(ref c) = ctx {
                                if let Ok(line) = serde_json::to_string(&ev) {
                                    c.emit(&line);
                                }
                            } else {
                                let mut out = stdout.lock();
                                if serde_json::to_writer(&mut out, &ev).is_err()
                                    || out.write_all(b"\n").is_err()
                                    || out.flush().is_err()
                                {
                                    return 0;
                                }
                            }
                        }
                        Ok(false) => {}
                        Err(e) => {
                            eprintln!("paithosh module-watch: sync failed for '{id}': {e}");
                        }
                    }
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn temp_test_dir(tag: &str) -> PathBuf {
        let pid = unsafe { libc::getpid() };
        let nanos = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir = env::temp_dir().join(format!("paithosh_modwatch_{tag}_{pid}_{nanos}"));
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn test_is_ignored_name() {
        assert!(is_ignored_name("__pycache__"));
        assert!(is_ignored_name(".git"));
        assert!(is_ignored_name("MusicView.qml.swp"));
        assert!(is_ignored_name("file.tmp"));
        assert!(is_ignored_name("MusicView.qml~"));
        assert!(is_ignored_name(".#MusicView.qml"));
        assert!(!is_ignored_name("MusicView.qml"));
        assert!(!is_ignored_name("module.json"));
        assert!(!is_ignored_name("paithosh-mixcloud.py"));
    }

    #[test]
    fn test_classify_change_kind() {
        assert_eq!(classify_rel_path("module.json", Some("MusicService.qml")), ChangeKind::Manifest);
        assert_eq!(classify_rel_path("MusicService.qml", Some("MusicService.qml")), ChangeKind::Service);
        assert_eq!(classify_rel_path("scripts/helper.py", Some("MusicService.qml")), ChangeKind::Service);
        assert_eq!(classify_rel_path("MusicView.qml", Some("MusicService.qml")), ChangeKind::View);
        assert_eq!(classify_rel_path("components/Board.qml", Some("ChessService.qml")), ChangeKind::View);
        assert!(ChangeKind::Manifest > ChangeKind::Service);
        assert!(ChangeKind::Service > ChangeKind::View);
    }

    #[test]
    fn test_sync_if_installed_skips_uninstalled_and_syncs_installed() {
        let root = temp_test_dir("sync");
        let catalog = root.join("catalog");
        let runtime = root.join("runtime");
        let cat_mod = catalog.join("demo");
        fs::create_dir_all(&cat_mod).unwrap();
        fs::create_dir_all(&runtime).unwrap();
        fs::write(cat_mod.join("module.json"), r#"{"id":"demo","name":"Demo","version":"1.0.0"}"#).unwrap();
        fs::write(cat_mod.join("DemoView.qml"), "// v1").unwrap();

        // Uninstalled: must skip
        assert!(!sync_if_installed(&catalog, &runtime, "demo").unwrap());
        assert!(!runtime.join("demo").exists());

        // Installed: must sync updated content
        fs::create_dir_all(runtime.join("demo")).unwrap();
        fs::write(cat_mod.join("DemoView.qml"), "// v2").unwrap();
        assert!(sync_if_installed(&catalog, &runtime, "demo").unwrap());
        let synced = fs::read_to_string(runtime.join("demo").join("DemoView.qml")).unwrap();
        assert_eq!(synced, "// v2");

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn test_sync_if_installed_refuses_overlapping_dirs() {
        let root = temp_test_dir("overlap");
        let catalog = root.join("modules");
        let cat_mod = catalog.join("demo");
        fs::create_dir_all(&cat_mod).unwrap();
        fs::write(cat_mod.join("module.json"), r#"{"id":"demo","name":"Demo","version":"1.0.0"}"#).unwrap();

        assert!(!sync_if_installed(&catalog, &catalog, "demo").unwrap());
        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn test_add_dir_recursive_skips_symlinks() {
        let root = temp_test_dir("symlink");
        let sub = root.join("sub");
        fs::create_dir_all(&sub).unwrap();
        let cycle = sub.join("loop");
        std::os::unix::fs::symlink(&root, &cycle).unwrap();

        let mut watcher = InotifyWatcher::new().unwrap();
        watcher.add_dir_recursive(&root);

        let mut watched: Vec<PathBuf> = watcher.wd_to_path.values().cloned().collect();
        watched.sort();
        assert_eq!(watched, vec![root.clone(), sub]);

        let _ = fs::remove_dir_all(&root);
    }
}
