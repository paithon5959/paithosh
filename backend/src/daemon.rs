use serde::Deserialize;
use std::collections::HashMap;
use std::io::{self, BufRead, Write};
use std::panic::{self, AssertUnwindSafe};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, mpsc};
use std::thread::{self, JoinHandle};

pub struct WorkerCtx {
    pub id: String,
    pub stop: Arc<AtomicBool>,
    pub rx: Option<mpsc::Receiver<String>>,
    pub out: Arc<Mutex<io::Stdout>>,
}

impl WorkerCtx {
    pub fn emit(&self, line: &str) {
        if let Ok(mut out) = self.out.lock() {
            let _ = writeln!(out, "{}\t{}", self.id, line);
            let _ = out.flush();
        }
    }

    pub fn is_stopped(&self) -> bool {
        self.stop.load(Ordering::Relaxed)
    }
}

struct ActiveWorker {
    stop: Arc<AtomicBool>,
    tx: Option<mpsc::Sender<String>>,
    handle: JoinHandle<()>,
}

impl ActiveWorker {
    fn shutdown(self) {
        self.stop.store(true, Ordering::SeqCst);
        drop(self.tx);
        let _ = self.handle.join();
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
    let worker_stop = Arc::clone(&stop);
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
            if let Err(err) = res {
                let msg = err
                    .downcast_ref::<&str>()
                    .copied()
                    .or_else(|| err.downcast_ref::<String>().map(String::as_str))
                    .unwrap_or("panic");
                eprintln!("paithosh daemon: worker '{worker_id}' panicked: {msg}");
                if let Ok(mut guard) = worker_out.lock() {
                    let _ = writeln!(guard, "{worker_id}\t__PANIC__");
                    let _ = guard.flush();
                }
            }
        })
        .expect("failed to spawn worker thread");

    ActiveWorker {
        stop,
        tx: Some(tx),
        handle,
    }
}

pub fn run(_args: &[String]) -> i32 {
    unsafe {
        libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGTERM);
    }

    let out = Arc::new(Mutex::new(io::stdout()));
    let mut workers: HashMap<String, ActiveWorker> = HashMap::new();
    let stdin = io::stdin();

    for line_res in stdin.lock().lines() {
        let Ok(line) = line_res else { break };
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }
        let Ok(msg) = serde_json::from_str::<ControlMsg>(trimmed) else {
            eprintln!("paithosh daemon: invalid control JSON");
            continue;
        };
        match msg.op.as_str() {
            "start" => {
                if let Some(prev) = workers.remove(&msg.id) {
                    prev.shutdown();
                }
                let worker = spawn_worker(msg.id.clone(), msg.args, Arc::clone(&out));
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
            "quit" => break,
            other => {
                eprintln!("paithosh daemon: unknown op '{other}'");
            }
        }
    }

    // Signal all workers to stop in parallel first, then join them.
    for w in workers.values() {
        w.stop.store(true, Ordering::SeqCst);
    }
    for (_, mut w) in workers {
        drop(w.tx.take());
        let _ = w.handle.join();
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
}
