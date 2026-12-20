use std::collections::{HashMap, HashSet};
use std::ffi::{CStr, CString};
use std::fs;
use std::mem::size_of;
use std::os::unix::ffi::OsStrExt;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread::{self, JoinHandle};

use tokio::sync::mpsc::UnboundedSender;

#[derive(Debug, Clone)]
pub enum WatcherEvent {
    Active {
        path: PathBuf,
        filename: String,
        size: u64,
        hint: String,
    },
    Completed {
        path: PathBuf,
        filename: String,
        size: u64,
        hint: String,
    },
    Removed {
        path: PathBuf,
    },
}

#[derive(Debug, Clone)]
struct TempRecord {
    hint: String,
    last_size: u64,
}

const TEMP_SUFFIXES: &[(&str, &str)] = &[
    (".crdownload", "Chromium Browser"),
    (".part", "Firefox / Zen"),
    (".opdownload", "Opera"),
    (".filepart", "External Transfer"),
    (".download", "Browser"),
    (".tmp", "External"),
];

pub fn detect_temp_suffix(name: &str) -> Option<(&'static str, &'static str)> {
    let lower = name.to_ascii_lowercase();
    for (suffix, hint) in TEMP_SUFFIXES {
        if lower.ends_with(suffix) {
            return Some((*suffix, *hint));
        }
    }
    None
}

fn is_ignored_name(name: &str) -> bool {
    name.is_empty()
        || name.starts_with('.')
        || name.ends_with(".swp")
        || name.ends_with('~')
        || name.ends_with(".paithosh-dl")
}

pub struct WatcherHandle {
    stop: Arc<AtomicBool>,
    join: Option<JoinHandle<()>>,
}

impl WatcherHandle {
    pub fn stop(mut self) {
        self.stop.store(true, Ordering::SeqCst);
        if let Some(j) = self.join.take() {
            let _ = j.join();
        }
    }
}

impl Drop for WatcherHandle {
    fn drop(&mut self) {
        self.stop.store(true, Ordering::SeqCst);
    }
}

pub fn start_watcher(
    dirs: Vec<PathBuf>,
    managed_paths: Arc<Mutex<HashSet<PathBuf>>>,
    tx: UnboundedSender<WatcherEvent>,
) -> Option<WatcherHandle> {
    if dirs.is_empty() {
        return None;
    }
    let stop = Arc::new(AtomicBool::new(false));
    let stop_flag = Arc::clone(&stop);

    let join = thread::spawn(move || {
        run_inotify_loop(dirs, managed_paths, tx, stop_flag);
    });

    Some(WatcherHandle {
        stop,
        join: Some(join),
    })
}

fn run_inotify_loop(
    dirs: Vec<PathBuf>,
    managed_paths: Arc<Mutex<HashSet<PathBuf>>>,
    tx: UnboundedSender<WatcherEvent>,
    stop: Arc<AtomicBool>,
) {
    let fd = unsafe { libc::inotify_init1(libc::IN_NONBLOCK | libc::IN_CLOEXEC) };
    if fd < 0 {
        return;
    }

    let mask = libc::IN_CREATE | libc::IN_CLOSE_WRITE | libc::IN_MOVED_TO | libc::IN_MOVED_FROM | libc::IN_DELETE;
    let mut wd_to_dir: HashMap<i32, PathBuf> = HashMap::new();

    for dir in dirs {
        if !dir.is_dir() {
            let _ = fs::create_dir_all(&dir);
        }
        if let Ok(c_path) = CString::new(dir.as_os_str().as_bytes()) {
            let wd = unsafe { libc::inotify_add_watch(fd, c_path.as_ptr(), mask) };
            if wd >= 0 {
                wd_to_dir.insert(wd, dir);
            }
        }
    }

    if wd_to_dir.is_empty() {
        unsafe { libc::close(fd) };
        return;
    }

    let mut active_temps: HashMap<PathBuf, TempRecord> = HashMap::new();
    let mut buf = [0u8; 8192];

    while !stop.load(Ordering::Relaxed) {
        let mut pfd = libc::pollfd {
            fd,
            events: libc::POLLIN,
            revents: 0,
        };
        let ready = unsafe { libc::poll(&mut pfd, 1, 500) };

        if ready > 0 && (pfd.revents & libc::POLLIN) != 0 {
            loop {
                let n = unsafe {
                    libc::read(fd, buf.as_mut_ptr() as *mut libc::c_void, buf.len())
                };
                if n <= 0 {
                    break;
                }
                let mut offset = 0usize;
                let total = n as usize;
                let hdr_size = size_of::<libc::inotify_event>();

                while offset + hdr_size <= total {
                    let ev = unsafe { &*(buf.as_ptr().add(offset) as *const libc::inotify_event) };
                    let name_len = ev.len as usize;
                    let step = hdr_size + name_len;
                    if offset + step > total {
                        break;
                    }
                    if name_len > 0 {
                        let name_ptr = unsafe { buf.as_ptr().add(offset + hdr_size) as *const libc::c_char };
                        let name = unsafe { CStr::from_ptr(name_ptr) }.to_string_lossy().to_string();
                        if !is_ignored_name(&name) {
                            if let Some(dir) = wd_to_dir.get(&ev.wd) {
                                let full_path = dir.join(&name);
                                handle_fs_event(
                                    ev.mask,
                                    &full_path,
                                    &name,
                                    &managed_paths,
                                    &mut active_temps,
                                    &tx,
                                );
                            }
                        }
                    }
                    offset += step;
                }
            }
        }

        // Refresh active temp file sizes periodically so UI sees live browser download progress
        let mut stale = Vec::new();
        for (path, rec) in &mut active_temps {
            match fs::metadata(path) {
                Ok(meta) => {
                    let sz = meta.len();
                    if sz != rec.last_size {
                        rec.last_size = sz;
                        let filename = path
                            .file_name()
                            .map(|s| s.to_string_lossy().to_string())
                            .unwrap_or_default();
                        let _ = tx.send(WatcherEvent::Active {
                            path: path.clone(),
                            filename,
                            size: sz,
                            hint: rec.hint.clone(),
                        });
                    }
                }
                Err(_) => stale.push(path.clone()),
            }
        }
        for p in stale {
            active_temps.remove(&p);
            let _ = tx.send(WatcherEvent::Removed { path: p });
        }
    }

    unsafe { libc::close(fd) };
}

fn is_managed(path: &Path, managed_paths: &Arc<Mutex<HashSet<PathBuf>>>) -> bool {
    managed_paths
        .lock()
        .map(|set| set.contains(path))
        .unwrap_or(false)
}

fn handle_fs_event(
    mask: u32,
    full_path: &Path,
    name: &str,
    managed_paths: &Arc<Mutex<HashSet<PathBuf>>>,
    active_temps: &mut HashMap<PathBuf, TempRecord>,
    tx: &UnboundedSender<WatcherEvent>,
) {
    if is_managed(full_path, managed_paths) {
        return;
    }

    if let Some((_suffix, hint)) = detect_temp_suffix(name) {
        if (mask & (libc::IN_DELETE | libc::IN_MOVED_FROM)) != 0 {
            if active_temps.remove(full_path).is_some() {
                let _ = tx.send(WatcherEvent::Removed {
                    path: full_path.to_path_buf(),
                });
            }
            return;
        }
        if (mask & (libc::IN_CREATE | libc::IN_MOVED_TO | libc::IN_CLOSE_WRITE)) != 0 {
            let size = fs::metadata(full_path).map(|m| m.len()).unwrap_or(0);
            active_temps.insert(
                full_path.to_path_buf(),
                TempRecord {
                    hint: hint.to_string(),
                    last_size: size,
                },
            );
            let _ = tx.send(WatcherEvent::Active {
                path: full_path.to_path_buf(),
                filename: name.to_string(),
                size,
                hint: hint.to_string(),
            });
        }
        return;
    }

    if (mask & (libc::IN_MOVED_TO | libc::IN_CLOSE_WRITE)) != 0 {
        let Ok(meta) = fs::metadata(full_path) else {
            return;
        };
        if !meta.is_file() || meta.len() == 0 {
            return;
        }
        // Check if this finalized a known browser temp file (e.g. file.zip.crdownload -> file.zip)
        let mut inferred_hint = "External".to_string();
        let mut matched_temp: Option<PathBuf> = None;
        for (suffix, hint) in TEMP_SUFFIXES {
            let candidate = PathBuf::from(format!("{}{}", full_path.to_string_lossy(), suffix));
            if active_temps.contains_key(&candidate) {
                inferred_hint = (*hint).to_string();
                matched_temp = Some(candidate);
                break;
            }
        }
        if let Some(temp_path) = matched_temp {
            active_temps.remove(&temp_path);
            let _ = tx.send(WatcherEvent::Removed { path: temp_path });
        }

        let _ = tx.send(WatcherEvent::Completed {
            path: full_path.to_path_buf(),
            filename: name.to_string(),
            size: meta.len(),
            hint: inferred_hint,
        });
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::Duration;

    #[test]
    fn detects_browser_temp_and_final_rename() {
        let dir = std::env::temp_dir().join(format!("paithosh-dl-watch-test-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();

        let (tx, mut rx) = tokio::sync::mpsc::unbounded_channel();
        let managed = Arc::new(Mutex::new(HashSet::new()));
        let handle = start_watcher(vec![dir.clone()], managed, tx).unwrap();

        thread::sleep(Duration::from_millis(80));
        let temp = dir.join("ubuntu.iso.crdownload");
        fs::write(&temp, vec![1u8; 4096]).unwrap();
        thread::sleep(Duration::from_millis(80));
        let final_path = dir.join("ubuntu.iso");
        fs::rename(&temp, &final_path).unwrap();

        let mut saw_completed = false;
        for _ in 0..20 {
            while let Ok(ev) = rx.try_recv() {
                if let WatcherEvent::Completed { filename, size, .. } = ev {
                    if filename == "ubuntu.iso" && size == 4096 {
                        saw_completed = true;
                    }
                }
            }
            if saw_completed {
                break;
            }
            thread::sleep(Duration::from_millis(50));
        }

        handle.stop();
        let _ = fs::remove_dir_all(&dir);
        assert!(saw_completed, "expected WatcherEvent::Completed for ubuntu.iso");
    }
}
