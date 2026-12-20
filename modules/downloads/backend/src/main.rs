mod engine;
mod store;
mod torrent;
mod watcher;

use std::io::{self, Write};
use std::path::PathBuf;
use std::sync::Arc;

use serde::Deserialize;
use tokio::io::{AsyncBufReadExt, BufReader};
use tokio::sync::mpsc;

use engine::{DaemonEvent, DownloadEngine};
use store::DownloadConfig;
use watcher::{WatcherEvent, WatcherHandle};

#[derive(Debug, Deserialize)]
#[serde(tag = "cmd", rename_all = "snake_case")]
enum Command {
    List,
    Add {
        url: String,
        #[serde(default)]
        filename: Option<String>,
        #[serde(default)]
        connections: Option<usize>,
    },
    Pause {
        id: String,
    },
    PauseAll,
    Resume {
        id: String,
    },
    ResumeAll,
    Cancel {
        id: String,
    },
    Remove {
        id: String,
        #[serde(default)]
        delete_file: bool,
    },
    ClearHistory,
    UpdateConfig {
        config: DownloadConfig,
    },
    Quit,
}

fn write_event(ev: &DaemonEvent) {
    if let Ok(line) = serde_json::to_string(ev) {
        let mut out = io::stdout().lock();
        let _ = writeln!(out, "{line}");
        let _ = out.flush();
    }
}

fn restart_watcher(
    handle_slot: &mut Option<WatcherHandle>,
    cfg: &DownloadConfig,
    engine: &Arc<DownloadEngine>,
    watch_tx: &mpsc::UnboundedSender<WatcherEvent>,
) {
    if let Some(old) = handle_slot.take() {
        old.stop();
    }
    if cfg.track_external {
        let dirs: Vec<PathBuf> = cfg.watch_dirs.iter().map(PathBuf::from).collect();
        *handle_slot = watcher::start_watcher(
            dirs,
            Arc::clone(&engine.managed_paths),
            watch_tx.clone(),
        );
    }
}

#[tokio::main]
async fn main() {
    let config = store::load_config();
    let history = store::load_history();
    let (ev_tx, mut ev_rx) = mpsc::unbounded_channel::<DaemonEvent>();
    let engine = DownloadEngine::new(config.clone(), history, ev_tx.clone());

    // Dedicated stdout writer task
    let writer_task = tokio::spawn(async move {
        while let Some(ev) = ev_rx.recv().await {
            write_event(&ev);
        }
    });

    // External download watcher bridge
    let (watch_tx, mut watch_rx) = mpsc::unbounded_channel::<WatcherEvent>();
    let mut watcher_handle: Option<WatcherHandle> = None;
    restart_watcher(&mut watcher_handle, &config, &engine, &watch_tx);

    let engine_watch = Arc::clone(&engine);
    let watch_bridge = tokio::spawn(async move {
        while let Some(ev) = watch_rx.recv().await {
            match ev {
                WatcherEvent::Active {
                    path,
                    filename,
                    size,
                    hint,
                } => engine_watch.handle_external_active(path, filename, size, hint),
                WatcherEvent::Completed {
                    path,
                    filename,
                    size,
                    hint,
                } => engine_watch.handle_external_completed(path, filename, size, hint),
                WatcherEvent::Removed { path } => engine_watch.handle_external_removed(path),
            }
        }
    });

    // Send initial state snapshot to QML
    engine.emit_snapshot();

    // Read JSON-Lines commands from stdin
    let stdin = tokio::io::stdin();
    let mut lines = BufReader::new(stdin).lines();

    while let Ok(Some(line)) = lines.next_line().await {
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }
        match serde_json::from_str::<Command>(trimmed) {
            Ok(Command::List) => engine.emit_snapshot(),
            Ok(Command::Add {
                url,
                filename,
                connections,
            }) => {
                if let Err(msg) = engine.add_download(url, filename, connections) {
                    let _ = ev_tx.send(DaemonEvent::Error { message: msg });
                }
            }
            Ok(Command::Pause { id }) => engine.pause(&id),
            Ok(Command::PauseAll) => engine.pause_all(),
            Ok(Command::Resume { id }) => engine.resume(&id),
            Ok(Command::ResumeAll) => engine.resume_all(),
            Ok(Command::Cancel { id }) => engine.cancel(&id),
            Ok(Command::Remove { id, delete_file }) => engine.remove(&id, delete_file),
            Ok(Command::ClearHistory) => engine.clear_history(),
            Ok(Command::UpdateConfig { config: next_cfg }) => {
                let updated = engine.update_config(next_cfg);
                restart_watcher(&mut watcher_handle, &updated, &engine, &watch_tx);
            }
            Ok(Command::Quit) => break,
            Err(e) => {
                let _ = ev_tx.send(DaemonEvent::Error {
                    message: format!("Invalid command: {e}"),
                });
            }
        }
    }

    // Graceful shutdown: pause active downloads, stop torrent session & watcher, drop all tx clones
    engine.shutdown().await;
    if let Some(h) = watcher_handle.take() {
        h.stop();
    }
    drop(watch_tx);
    let _ = watch_bridge.await;
    drop(engine);
    drop(ev_tx);
    let _ = writer_task.await;
}
