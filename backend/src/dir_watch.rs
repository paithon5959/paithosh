use std::ffi::CString;
use std::io::{self, Write};
use std::os::unix::ffi::OsStrExt;
use std::path::Path;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, Instant};

use crate::util::install_term_flag;

const DEBOUNCE_MS: u64 = 250;

struct DirWatcher {
    fd: i32,
    wd: i32,
}

impl DirWatcher {
    fn new(path: &Path) -> io::Result<Self> {
        let fd = unsafe { libc::inotify_init1(libc::IN_NONBLOCK | libc::IN_CLOEXEC) };
        if fd < 0 {
            return Err(io::Error::last_os_error());
        }
        let c_path = CString::new(path.as_os_str().as_bytes())
            .map_err(|_| io::Error::new(io::ErrorKind::InvalidInput, "invalid path"))?;
        let mask = libc::IN_CREATE
            | libc::IN_DELETE
            | libc::IN_MOVED_FROM
            | libc::IN_MOVED_TO
            | libc::IN_CLOSE_WRITE
            | libc::IN_MODIFY
            | libc::IN_ATTRIB
            | libc::IN_DELETE_SELF
            | libc::IN_MOVE_SELF;
        let wd = unsafe { libc::inotify_add_watch(fd, c_path.as_ptr(), mask) };
        if wd < 0 {
            let err = io::Error::last_os_error();
            unsafe { libc::close(fd) };
            return Err(err);
        }
        Ok(Self { fd, wd })
    }

    /// Drain all currently queued inotify events.
    /// Returns `(saw_any_event, saw_self_removed)`.
    fn drain_events(&self) -> io::Result<(bool, bool)> {
        let mut buf = [0u8; 4096];
        let mut saw_any = false;
        let mut self_removed = false;

        loop {
            let n = unsafe {
                libc::read(
                    self.fd,
                    buf.as_mut_ptr() as *mut libc::c_void,
                    buf.len(),
                )
            };
            if n < 0 {
                let err = io::Error::last_os_error();
                if err.kind() == io::ErrorKind::WouldBlock {
                    break;
                }
                if err.kind() == io::ErrorKind::Interrupted {
                    continue;
                }
                return Err(err);
            }
            if n == 0 {
                break;
            }

            let total = n as usize;
            let header_size = std::mem::size_of::<libc::inotify_event>();
            let mut offset = 0usize;
            while offset + header_size <= total {
                let ev = unsafe {
                    std::ptr::read_unaligned(
                        buf.as_ptr().add(offset) as *const libc::inotify_event,
                    )
                };
                let mask = ev.mask;
                if (mask & (libc::IN_DELETE_SELF | libc::IN_MOVE_SELF | libc::IN_IGNORED)) != 0 {
                    self_removed = true;
                }
                saw_any = true;
                offset += header_size + (ev.len as usize);
            }
        }

        Ok((saw_any, self_removed))
    }

    fn poll_readable(&self, timeout_ms: i32) -> io::Result<bool> {
        let mut pfd = libc::pollfd {
            fd: self.fd,
            events: libc::POLLIN,
            revents: 0,
        };
        let rc = unsafe { libc::poll(&mut pfd as *mut libc::pollfd, 1, timeout_ms) };
        if rc < 0 {
            let err = io::Error::last_os_error();
            if err.kind() == io::ErrorKind::Interrupted {
                return Ok(false);
            }
            return Err(err);
        }
        Ok(rc > 0 && (pfd.revents & libc::POLLIN) != 0)
    }
}

impl Drop for DirWatcher {
    fn drop(&mut self) {
        unsafe {
            if self.wd >= 0 {
                libc::inotify_rm_watch(self.fd, self.wd);
            }
            if self.fd >= 0 {
                libc::close(self.fd);
            }
        }
    }
}

fn parse_args(args: &[String]) -> (&Path, u64) {
    let dir_path = Path::new(&args[0]);
    let mut debounce_ms = DEBOUNCE_MS;
    let mut i = 1;
    while i < args.len() {
        if args[i] == "--debounce-ms" && i + 1 < args.len() {
            if let Ok(v) = args[i + 1].parse::<u64>() {
                debounce_ms = v.clamp(20, 5000);
            }
            i += 2;
        } else {
            i += 1;
        }
    }
    (dir_path, debounce_ms)
}

fn watch_loop(
    dir_path: &Path,
    debounce_ms: u64,
    stop: &AtomicBool,
    mut on_line: impl FnMut(&str) -> bool,
) -> i32 {
    if !dir_path.is_dir() {
        eprintln!("dir-watch: not a directory: {}", dir_path.display());
        return 1;
    }

    let watcher = match DirWatcher::new(dir_path) {
        Ok(w) => w,
        Err(e) => {
            eprintln!("dir-watch: failed to watch {}: {}", dir_path.display(), e);
            return 1;
        }
    };

    let debounce = Duration::from_millis(debounce_ms);
    let mut pending_since: Option<Instant> = None;
    let mut pending_deleted = false;

    while !stop.load(Ordering::Relaxed) {
        let timeout_ms = match pending_since {
            None => 200,
            Some(since) => {
                let elapsed = since.elapsed();
                if elapsed >= debounce {
                    0
                } else {
                    (debounce - elapsed).as_millis().min(200) as i32
                }
            }
        };

        let ready = match watcher.poll_readable(timeout_ms) {
            Ok(r) => r,
            Err(e) => {
                eprintln!("dir-watch: poll error: {e}");
                return 1;
            }
        };

        if ready {
            match watcher.drain_events() {
                Ok((saw_any, self_removed)) => {
                    if saw_any {
                        if pending_since.is_none() {
                            pending_since = Some(Instant::now());
                        }
                        if self_removed {
                            pending_deleted = true;
                        }
                    }
                }
                Err(e) => {
                    eprintln!("dir-watch: read error: {e}");
                    return 1;
                }
            }
        }

        if let Some(since) = pending_since {
            if since.elapsed() >= debounce || pending_deleted {
                let line = if pending_deleted { "deleted" } else { "changed" };
                if !on_line(line) {
                    return 0;
                }
                if pending_deleted {
                    return 0;
                }
                pending_since = None;
            }
        }
    }
    0
}

pub fn run_worker(args: &[String], ctx: crate::daemon::WorkerCtx) -> i32 {
    if args.is_empty() {
        return 2;
    }
    let (dir_path, debounce_ms) = parse_args(args);
    watch_loop(dir_path, debounce_ms, &ctx.stop, |line| {
        ctx.emit(line);
        !ctx.is_stopped()
    })
}

pub fn run(args: &[String]) -> i32 {
    if args.is_empty() || args[0] == "-h" || args[0] == "--help" {
        println!(
            "USAGE:\n  paithosh dir-watch <DIR_PATH> [--debounce-ms N]\n\n\
             Watches a single directory via Linux inotify and prints 'changed' (or 'deleted')\n\
             lines to stdout whenever entries are created, renamed, modified, or removed."
        );
        return if args.is_empty() { 2 } else { 0 };
    }

    let initial_ppid = unsafe { libc::getppid() };
    unsafe {
        libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGTERM);
    }
    if unsafe { libc::getppid() } != initial_ppid {
        return 0;
    }
    let term = install_term_flag();
    let (dir_path, debounce_ms) = parse_args(args);
    let stdout = io::stdout();
    let mut out = stdout.lock();
    watch_loop(dir_path, debounce_ms, term, |line| {
        out.write_all(line.as_bytes()).is_ok()
            && out.write_all(b"\n").is_ok()
            && out.flush().is_ok()
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn temp_dir(tag: &str) -> std::path::PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let p = std::env::temp_dir().join(format!("paithosh-dir-watch-{tag}-{nanos}"));
        fs::create_dir_all(&p).unwrap();
        p
    }

    #[test]
    fn detects_download_create_modify_and_rename() {
        let dir = temp_dir("download");
        let watcher = DirWatcher::new(&dir).unwrap();

        let partial = dir.join("archive.zip.download");
        fs::write(&partial, b"chunk1").unwrap();
        assert!(watcher.poll_readable(500).unwrap());
        let (saw, removed) = watcher.drain_events().unwrap();
        assert!(saw);
        assert!(!removed);

        let final_path = dir.join("archive.zip");
        fs::rename(&partial, &final_path).unwrap();
        assert!(watcher.poll_readable(500).unwrap());
        let (saw2, removed2) = watcher.drain_events().unwrap();
        assert!(saw2);
        assert!(!removed2);

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn detects_self_removal() {
        let dir = temp_dir("selfrm");
        let watcher = DirWatcher::new(&dir).unwrap();
        fs::remove_dir(&dir).unwrap();
        assert!(watcher.poll_readable(500).unwrap());
        let (saw, removed) = watcher.drain_events().unwrap();
        assert!(saw);
        assert!(removed);
    }
}
