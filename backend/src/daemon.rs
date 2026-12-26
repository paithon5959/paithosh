use serde::Deserialize;
use std::collections::HashMap;
use std::io::{self, Write};
use std::panic::{self, AssertUnwindSafe};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, mpsc};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};

const SHUTDOWN_TIMEOUT: Duration = Duration::from_millis(1500);
const MAX_STDIN_LINE_BYTES: usize = 4 * 1024 * 1024;

fn sanitize_frame_field(s: &str) -> std::borrow::Cow<'_, str> {
    if s.contains(['\r', '\n']) {
        std::borrow::Cow::Owned(s.replace(['\r', '\n'], ""))
    } else {
        std::borrow::Cow::Borrowed(s)
    }
}

fn write_frame<W: Write>(out: &mut W, id: &str, line: &str) -> io::Result<()> {
    let cid = sanitize_frame_field(id);
    let cline = sanitize_frame_field(line);
    writeln!(out, "{cid}\t{cline}")?;
    out.flush()
}

pub struct WorkerCtx {
    pub id: String,
    pub stop: Arc<AtomicBool>,
    pub rx: Option<mpsc::Receiver<String>>,
    pub out: Arc<Mutex<io::Stdout>>,
}

impl WorkerCtx {
    pub fn emit(&self, line: &str) {
        if let Ok(mut out) = self.out.lock() {
            let _ = write_frame(&mut *out, &self.id, line);
        }
    }

    pub fn is_stopped(&self) -> bool {
        self.stop.load(Ordering::Relaxed)
    }
}

struct ActiveWorker {
    id: String,
    stop: Arc<AtomicBool>,
    tx: Option<mpsc::Sender<String>>,
    done_rx: mpsc::Receiver<()>,
    handle: JoinHandle<()>,
}

impl ActiveWorker {
    fn shutdown_until(self, deadline: Instant) {
        self.stop.store(true, Ordering::SeqCst);
        drop(self.tx);
        let wait = deadline.saturating_duration_since(Instant::now());
        match self.done_rx.recv_timeout(wait) {
            Ok(()) | Err(mpsc::RecvTimeoutError::Disconnected) => {
                let _ = self.handle.join();
            }
            Err(mpsc::RecvTimeoutError::Timeout) => {
                eprintln!(
                    "paithosh daemon: worker '{}' did not stop within timeout; detaching",
                    self.id
                );
            }
        }
    }

    fn shutdown(self) {
        self.shutdown_until(Instant::now() + SHUTDOWN_TIMEOUT);
    }
}

#[derive(Deserialize)]
struct ControlMsg {
    op: String,
    id: String,
    #[serde(default)]
    args: Vec<String>,
    #[serde(default)]
    line: String,
}

fn dispatch_worker(id: &str, args: &[String], ctx: WorkerCtx) -> i32 {
    match id {
        "search" => crate::search::run_worker(args, ctx),
        "module-watch" => crate::module_watch::run_worker(args, ctx),
        "drag-window" => crate::drag_window::run_worker(args, ctx),
        "wallpaper-border" => crate::wallpaper_border::run_worker(args, ctx),
        "discord-rpc" => crate::discord_rpc::run_worker(args, ctx),
        "mouse-emu" => crate::mouse_emu::run_worker(args, ctx),
        "cursor-daemon" => crate::cursor_daemon::run_worker(args, ctx),
        "input-indicator" => crate::input_indicator::run_worker(args, ctx),
        "dir-watch" => crate::dir_watch::run_worker(args, ctx),
        other => {
            eprintln!("paithosh daemon: unknown worker '{other}'");
            2
        }
    }
}

fn spawn_worker(
    id: String,
    args: Vec<String>,
    out: Arc<Mutex<io::Stdout>>,
) -> ActiveWorker {
    let stop = Arc::new(AtomicBool::new(false));
    let (tx, rx) = mpsc::channel::<String>();
    let (done_tx, done_rx) = mpsc::channel::<()>();
    let worker_stop = Arc::clone(&stop);
    let exit_stop = Arc::clone(&stop);
    let worker_id = id.clone();
    let worker_out = Arc::clone(&out);

    let handle = thread::Builder::new()
        .name(format!("w-{id}"))
        .spawn(move || {
            let ctx = WorkerCtx {
                id: worker_id.clone(),
                stop: worker_stop,
                rx: Some(rx),
                out: Arc::clone(&worker_out),
            };
            let res = panic::catch_unwind(AssertUnwindSafe(|| {
                dispatch_worker(&worker_id, &args, ctx)
            }));
            match res {
                Ok(code) => {
                    if !exit_stop.load(Ordering::SeqCst)
                        && let Ok(mut guard) = worker_out.lock()
                    {
                        let _ = write_frame(&mut *guard, &worker_id, &format!("__EXIT__\t{code}"));
                    }
                }
                Err(err) => {
                    let msg = err
                        .downcast_ref::<&str>()
                        .copied()
                        .or_else(|| err.downcast_ref::<String>().map(String::as_str))
                        .unwrap_or("panic");
                    eprintln!("paithosh daemon: worker '{worker_id}' panicked: {msg}");
                    if let Ok(mut guard) = worker_out.lock() {
                        let _ = write_frame(&mut *guard, &worker_id, "__PANIC__");
                    }
                }
            }
            let _ = done_tx.send(());
        })
        .expect("failed to spawn worker thread");

    ActiveWorker {
        id,
        stop,
        tx: Some(tx),
        done_rx,
        handle,
    }
}

fn handle_control_line(
    line: &str,
    workers: &mut HashMap<String, ActiveWorker>,
    out: &Arc<Mutex<io::Stdout>>,
) -> bool {
    let trimmed = line.trim();
    if trimmed.is_empty() {
        return false;
    }
    let Ok(msg) = serde_json::from_str::<ControlMsg>(trimmed) else {
        eprintln!("paithosh daemon: invalid control JSON");
        return false;
    };
    match msg.op.as_str() {
        "start" => {
            if let Some(prev) = workers.remove(&msg.id) {
                prev.shutdown();
            }
            let worker = spawn_worker(msg.id.clone(), msg.args, Arc::clone(out));
            workers.insert(msg.id, worker);
        }
        "stop" => {
            if let Some(prev) = workers.remove(&msg.id) {
                prev.shutdown();
            }
        }
        "send" => {
            if let Some(w) = workers.get(&msg.id)
                && let Some(ref tx) = w.tx
            {
                let _ = tx.send(msg.line);
            }
        }
        "quit" => return true,
        other => {
            eprintln!("paithosh daemon: unknown op '{other}'");
        }
    }
    false
}

pub fn run(_args: &[String]) -> i32 {
    let initial_ppid = unsafe { libc::getppid() };
    unsafe {
        libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGTERM);
    }
    if unsafe { libc::getppid() } != initial_ppid {
        return 0;
    }
    let term = crate::util::install_term_flag();

    let out = Arc::new(Mutex::new(io::stdout()));
    let mut workers: HashMap<String, ActiveWorker> = HashMap::new();
    let mut line_buf: Vec<u8> = Vec::new();
    let mut read_buf = [0u8; 4096];

    'main: loop {
        if term.load(Ordering::SeqCst) {
            break;
        }
        let mut pfd = libc::pollfd {
            fd: libc::STDIN_FILENO,
            events: libc::POLLIN,
            revents: 0,
        };
        let poll_rc = unsafe { libc::poll(&mut pfd, 1, 200) };
        if poll_rc < 0 {
            let err = io::Error::last_os_error();
            if err.kind() == io::ErrorKind::Interrupted {
                continue;
            }
            break;
        }
        if poll_rc == 0 {
            continue;
        }
        if (pfd.revents & (libc::POLLIN | libc::POLLHUP | libc::POLLERR | libc::POLLNVAL)) == 0 {
            continue;
        }
        let n = unsafe {
            libc::read(
                libc::STDIN_FILENO,
                read_buf.as_mut_ptr() as *mut libc::c_void,
                read_buf.len(),
            )
        };
        if n < 0 {
            let err = io::Error::last_os_error();
            if err.kind() == io::ErrorKind::Interrupted {
                continue;
            }
            break;
        }
        if n == 0 {
            if !line_buf.is_empty() {
                let line = String::from_utf8_lossy(&line_buf);
                let _ = handle_control_line(&line, &mut workers, &out);
            }
            break;
        }
        for &b in &read_buf[..n as usize] {
            if b == b'\n' {
                let line = String::from_utf8_lossy(&line_buf).into_owned();
                line_buf.clear();
                if handle_control_line(&line, &mut workers, &out) {
                    break 'main;
                }
            } else if line_buf.len() < MAX_STDIN_LINE_BYTES {
                line_buf.push(b);
            }
        }
    }

    // Signal all workers to stop in parallel first, then join with a bounded shared grace window.
    let deadline = Instant::now() + SHUTDOWN_TIMEOUT;
    for w in workers.values() {
        w.stop.store(true, Ordering::SeqCst);
    }
    for (_, w) in workers {
        w.shutdown_until(deadline);
    }
    0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn worker_ctx_stop_flag_works() {
        let stop = Arc::new(AtomicBool::new(false));
        let ctx = WorkerCtx {
            id: "test".to_string(),
            stop: Arc::clone(&stop),
            rx: None,
            out: Arc::new(Mutex::new(io::stdout())),
        };
        assert!(!ctx.is_stopped());
        stop.store(true, Ordering::SeqCst);
        assert!(ctx.is_stopped());
    }

    #[test]
    fn control_msg_deserializes_all_ops() {
        let start: ControlMsg =
            serde_json::from_str(r#"{"op":"start","id":"search","args":["daemon"]}"#).unwrap();
        assert_eq!(start.op, "start");
        assert_eq!(start.id, "search");
        assert_eq!(start.args, vec!["daemon"]);

        let send: ControlMsg =
            serde_json::from_str(r#"{"op":"send","id":"search","line":"{\"id\":1}"}"#).unwrap();
        assert_eq!(send.op, "send");
        assert_eq!(send.line, r#"{"id":1}"#);

        let stop: ControlMsg = serde_json::from_str(r#"{"op":"stop","id":"search"}"#).unwrap();
        assert_eq!(stop.op, "stop");
        assert!(stop.args.is_empty());
    }

    #[test]
    fn unknown_worker_does_not_panic_host() {
        let out = Arc::new(Mutex::new(io::stdout()));
        let w = spawn_worker("nonexistent".to_string(), vec![], out);
        w.shutdown();
    }

    #[test]
    fn frame_sanitizes_newlines_and_formats_exit() {
        let mut buf = Vec::new();
        write_frame(&mut buf, "w\r1\n", "hello\nworld\r\n__EXIT__\t0").unwrap();
        assert_eq!(String::from_utf8(buf).unwrap(), "w1\thelloworld__EXIT__\t0\n");

        let mut exit_buf = Vec::new();
        write_frame(&mut exit_buf, "search", "__EXIT__\t2").unwrap();
        assert_eq!(String::from_utf8(exit_buf).unwrap(), "search\t__EXIT__\t2\n");
    }
}
