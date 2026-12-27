use std::collections::{HashMap, HashSet};
use std::fs::{self, File, OpenOptions};
use std::os::unix::fs::FileExt;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use futures_util::StreamExt;
use reqwest::header::{ACCEPT_RANGES, CONTENT_DISPOSITION, CONTENT_LENGTH, CONTENT_RANGE, ETAG, RANGE};
use reqwest::{Client, StatusCode};
use serde::Serialize;
use tokio::sync::mpsc::UnboundedSender;
use tokio::sync::Semaphore;

use crate::store::{
    self, DownloadConfig, DownloadItem, DownloadSource, DownloadStatus, SectionState,
};
use crate::torrent::{self, TorrentManager};

static NEXT_DOWNLOAD_SEQ: AtomicU64 = AtomicU64::new(0);

fn next_download_id(prefix: &str) -> String {
    let seq = NEXT_DOWNLOAD_SEQ.fetch_add(1, Ordering::Relaxed);
    format!("{prefix}-{}-{seq}", store::now_ms())
}

#[derive(Debug, Clone, Serialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum DaemonEvent {
    Snapshot {
        config: DownloadConfig,
        items: Vec<DownloadItem>,
        interfaces: Vec<String>,
        global_speed_bps: u64,
        active_count: usize,
    },
    Progress {
        items: Vec<DownloadItem>,
        global_speed_bps: u64,
        active_count: usize,
    },
    Completed {
        item: DownloadItem,
    },
    ExternalDetected {
        item: DownloadItem,
    },
    ExternalCompleted {
        item: DownloadItem,
    },
    Error {
        message: String,
    },
}

pub fn plan_sections(total_bytes: u64, max_connections: usize, min_split_bytes: u64) -> Vec<SectionState> {
    if total_bytes == 0 {
        return Vec::new();
    }
    let min_split = min_split_bytes.max(1);
    let max_c = max_connections.max(1) as u64;
    let count = (total_bytes / min_split).max(1).min(max_c) as usize;
    let base = total_bytes / count as u64;
    let mut sections = Vec::with_capacity(count);
    let mut offset = 0u64;
    for i in 0..count {
        let end = if i + 1 == count {
            total_bytes - 1
        } else {
            offset + base - 1
        };
        sections.push(SectionState {
            id: i,
            start: offset,
            current: offset,
            end,
            done: false,
        });
        offset = end + 1;
    }
    sections
}

/// Dynamic Work-Stealing (IDM-style): when a worker finishes early, split the largest
/// active section in half so no single slow connection bottlenecks the tail.
pub fn steal_largest_section(sections: &mut Vec<SectionState>, min_split_bytes: u64) -> Option<usize> {
    let threshold = min_split_bytes.max(1).saturating_mul(2);
    let mut best_idx = None;
    let mut best_rem = 0u64;
    for (i, s) in sections.iter().enumerate() {
        let rem = s.remaining();
        if rem >= threshold && rem > best_rem {
            best_rem = rem;
            best_idx = Some(i);
        }
    }
    let donor_idx = best_idx?;
    let donor = &mut sections[donor_idx];
    let half = best_rem / 2;
    let new_start = donor.current + half;
    let old_end = donor.end;
    if new_start > old_end || new_start <= donor.current {
        return None;
    }
    donor.end = new_start - 1;
    let new_id = sections.len();
    sections.push(SectionState {
        id: new_id,
        start: new_start,
        current: new_start,
        end: old_end,
        done: false,
    });
    Some(new_id)
}

pub struct RateLimiter {
    limit_bps: AtomicU64,
    next_slot: Mutex<Instant>,
}

impl RateLimiter {
    pub fn new(kbps: u64) -> Self {
        Self {
            limit_bps: AtomicU64::new(kbps.saturating_mul(1024)),
            next_slot: Mutex::new(Instant::now()),
        }
    }

    pub fn set_kbps(&self, kbps: u64) {
        self.limit_bps.store(kbps.saturating_mul(1024), Ordering::Relaxed);
    }

    pub async fn acquire(&self, bytes: usize) {
        let bps = self.limit_bps.load(Ordering::Relaxed);
        if bps == 0 || bytes == 0 {
            return;
        }
        let dur = Duration::from_secs_f64(bytes as f64 / bps as f64);
        let sleep_for = {
            let mut guard = self.next_slot.lock().unwrap();
            let now = Instant::now();
            if *guard < now {
                *guard = now;
            }
            let wait = guard.saturating_duration_since(now);
            *guard += dur;
            wait
        };
        if !sleep_for.is_zero() {
            tokio::time::sleep(sleep_for).await;
        }
    }
}

struct TaskControl {
    paused: Arc<AtomicBool>,
    cancelled: Arc<AtomicBool>,
}

#[derive(Debug, Clone)]
pub struct ProbeResult {
    pub final_url: String,
    pub filename: String,
    pub total_bytes: Option<u64>,
    pub supports_range: bool,
    pub etag: Option<String>,
}

pub struct DownloadEngine {
    client: Client,
    pub config: Arc<Mutex<DownloadConfig>>,
    pub items: Arc<Mutex<Vec<DownloadItem>>>,
    controls: Arc<Mutex<HashMap<String, TaskControl>>>,
    custom_filenames: Arc<Mutex<HashSet<String>>>,
    pub managed_paths: Arc<Mutex<HashSet<PathBuf>>>,
    limiter: Arc<RateLimiter>,
    tx: UnboundedSender<DaemonEvent>,
    slots: Arc<Mutex<Arc<Semaphore>>>,
    pub torrent: Arc<TorrentManager>,
}

impl DownloadEngine {
    pub fn new(config: DownloadConfig, items: Vec<DownloadItem>, tx: UnboundedSender<DaemonEvent>) -> Arc<Self> {
        let client = Client::builder()
            .user_agent("Mozilla/5.0 (X11; Linux x86_64) PaithoshDownloads/1.0")
            .connect_timeout(Duration::from_secs(20))
            .pool_max_idle_per_host(16)
            .build()
            .expect("failed to build reqwest client");

        let max_conc = config.max_concurrent.clamp(1, 8);
        let limiter = Arc::new(RateLimiter::new(config.speed_limit_kbps));
        let torrent = TorrentManager::new();
        let engine = Arc::new(Self {
            client,
            config: Arc::new(Mutex::new(config)),
            items: Arc::new(Mutex::new(items)),
            controls: Arc::new(Mutex::new(HashMap::new())),
            custom_filenames: Arc::new(Mutex::new(HashSet::new())),
            managed_paths: Arc::new(Mutex::new(HashSet::new())),
            limiter,
            tx,
            slots: Arc::new(Mutex::new(Arc::new(Semaphore::new(max_conc)))),
            torrent,
        });

        let eng_prog = Arc::clone(&engine);
        let eng_done = Arc::clone(&engine);
        engine.torrent.spawn_poller(
            Arc::clone(&engine.config),
            Arc::clone(&engine.items),
            Arc::clone(&engine.managed_paths),
            Arc::new(move || eng_prog.emit_progress()),
            Arc::new(move |done_item| {
                let _ = eng_done.tx.send(DaemonEvent::Completed { item: done_item });
                eng_done.emit_snapshot();
            }),
        );
        engine
    }

    pub async fn shutdown(&self) {
        self.pause_all();
        self.torrent.shutdown().await;
    }

    pub fn emit_snapshot(&self) {
        let cfg = self.config.lock().unwrap().clone();
        let items = self.items.lock().unwrap().clone();
        let (global_speed_bps, active_count) = compute_active_stats(&items);
        let _ = self.tx.send(DaemonEvent::Snapshot {
            config: cfg,
            items,
            interfaces: torrent::list_network_interfaces(),
            global_speed_bps,
            active_count,
        });
    }

    pub fn emit_progress(&self) {
        let items = self.items.lock().unwrap().clone();
        let (global_speed_bps, active_count) = compute_active_stats(&items);
        let _ = self.tx.send(DaemonEvent::Progress {
            items,
            global_speed_bps,
            active_count,
        });
    }

    pub fn persist_history(&self) {
        let items = self.items.lock().unwrap().clone();
        let _ = store::save_history(&items);
    }

    pub fn update_config(&self, mut next: DownloadConfig) -> DownloadConfig {
        next.sanitize();
        let old_conc = {
            let mut guard = self.config.lock().unwrap();
            let prev = guard.max_concurrent;
            *guard = next.clone();
            prev
        };
        self.limiter.set_kbps(next.speed_limit_kbps);
        if old_conc != next.max_concurrent {
            *self.slots.lock().unwrap() = Arc::new(Semaphore::new(next.max_concurrent));
        }
        let _ = store::save_config(&next);
        self.emit_snapshot();
        next
    }

    pub fn add_download(
        self: &Arc<Self>,
        url: String,
        custom_filename: Option<String>,
        custom_connections: Option<usize>,
    ) -> Result<String, String> {
        let trimmed = url.trim().to_string();
        let cfg = self.config.lock().unwrap().clone();

        if torrent::is_torrent_input(&trimmed) {
            if !cfg.torrent_vpn_interface.is_empty() && !torrent::is_interface_up(&cfg.torrent_vpn_interface) {
                return Err(format!(
                    "VPN Kill-Switch active: interface '{}' is down",
                    cfg.torrent_vpn_interface
                ));
            }
            let id = next_download_id("bt");
            let mut item = torrent::make_initial_torrent_item(id.clone(), trimmed.clone(), &cfg);
            if let Some(custom) = custom_filename.filter(|s| !s.trim().is_empty()) {
                item.filename = sanitize_filename(&custom);
            }
            {
                let mut items = self.items.lock().unwrap();
                items.insert(0, item);
            }
            self.persist_history();
            self.emit_snapshot();

            let eng = Arc::clone(self);
            let tid = id.clone();
            tokio::spawn(async move {
                match eng.torrent.add_torrent(&tid, &trimmed, &cfg, false).await {
                    Ok((_, _, info_hash, security_warning)) => {
                        let status_after_add = {
                            let mut items = eng.items.lock().unwrap();
                            if let Some(it) = items.iter_mut().find(|x| x.id == tid) {
                                it.info_hash = Some(info_hash);
                                if security_warning.is_some() {
                                    it.security_warning = security_warning;
                                }
                                Some(it.status.clone())
                            } else {
                                None
                            }
                        };
                        match status_after_add {
                            Some(DownloadStatus::Downloading | DownloadStatus::Queued) => {
                                if let Err(err_msg) = eng.torrent.unpause(&tid).await {
                                    let mut items = eng.items.lock().unwrap();
                                    if let Some(it) = items.iter_mut().find(|x| x.id == tid) {
                                        if it.status != DownloadStatus::Cancelled {
                                            it.status = DownloadStatus::Failed;
                                            it.error = Some(err_msg);
                                        }
                                    }
                                }
                            }
                            Some(DownloadStatus::Paused) => {}
                            _ => {
                                eng.torrent.remove(&tid, false).await;
                            }
                        }
                        eng.persist_history();
                        eng.emit_snapshot();
                    }
                    Err(err_msg) => {
                        {
                            let mut items = eng.items.lock().unwrap();
                            if let Some(it) = items.iter_mut().find(|x| x.id == tid) {
                                if it.status != DownloadStatus::Cancelled {
                                    it.status = DownloadStatus::Failed;
                                    it.error = Some(err_msg.clone());
                                }
                            }
                        }
                        eng.persist_history();
                        eng.emit_snapshot();
                    }
                }
            });
            return Ok(id);
        }

        if !(trimmed.starts_with("http://") || trimmed.starts_with("https://")) {
            return Err("Enter an HTTP/HTTPS URL, magnet link, or .torrent file path".to_string());
        }
        let max_conns = custom_connections
            .unwrap_or(cfg.max_connections)
            .clamp(1, 16);
        let id = next_download_id("dl");
        let custom_name = custom_filename
            .filter(|s| !s.trim().is_empty())
            .map(|s| sanitize_filename(&s));
        let has_custom_name = custom_name.is_some();
        let initial_name = custom_name.unwrap_or_else(|| filename_from_url(&trimmed));

        let item = DownloadItem {
            id: id.clone(),
            kind: "http".to_string(),
            url: trimmed,
            filename: initial_name.clone(),
            path: PathBuf::from(&cfg.download_dir)
                .join(&initial_name)
                .to_string_lossy()
                .to_string(),
            total_bytes: None,
            downloaded_bytes: 0,
            speed_bps: 0,
            eta_seconds: None,
            status: DownloadStatus::Queued,
            source: DownloadSource::Managed,
            source_hint: "Paithosh".to_string(),
            supports_range: false,
            etag: None,
            error: None,
            active_connections: 0,
            max_connections: max_conns,
            sections: Vec::new(),
            info_hash: None,
            peers_connected: 0,
            peers_seen: 0,
            upload_bps: 0,
            security_warning: None,
            security_badges: Vec::new(),
            created_at: store::now_ms(),
            completed_at: None,
        };

        if has_custom_name {
            self.custom_filenames.lock().unwrap().insert(id.clone());
        }
        {
            let mut items = self.items.lock().unwrap();
            items.insert(0, item);
        }
        self.persist_history();
        self.emit_snapshot();
        self.spawn_task(id.clone());
        Ok(id)
    }

    pub fn pause(&self, id: &str) {
        if let Some(ctrl) = self.controls.lock().unwrap().get(id) {
            ctrl.paused.store(true, Ordering::SeqCst);
        }
        let mut is_torrent = false;
        let mut changed = false;
        {
            let mut items = self.items.lock().unwrap();
            if let Some(it) = items.iter_mut().find(|x| x.id == id) {
                is_torrent = it.kind == "torrent";
                if matches!(it.status, DownloadStatus::Downloading | DownloadStatus::Queued) {
                    it.status = DownloadStatus::Paused;
                    it.speed_bps = 0;
                    it.upload_bps = 0;
                    it.peers_connected = 0;
                    it.eta_seconds = None;
                    it.active_connections = 0;
                    changed = true;
                }
            }
        }
        if is_torrent {
            let tm = Arc::clone(&self.torrent);
            let tid = id.to_string();
            tokio::spawn(async move { tm.pause(&tid).await });
        }
        if changed {
            self.persist_history();
            self.emit_snapshot();
        }
    }

    pub fn pause_all(&self) {
        let ids: Vec<String> = {
            let items = self.items.lock().unwrap();
            items
                .iter()
                .filter(|x| {
                    x.source == DownloadSource::Managed
                        && matches!(x.status, DownloadStatus::Downloading | DownloadStatus::Queued)
                })
                .map(|x| x.id.clone())
                .collect()
        };
        for id in ids {
            self.pause(&id);
        }
    }

    pub fn resume(self: &Arc<Self>, id: &str) {
        let mut torrent_url: Option<String> = None;
        let should_spawn = {
            let mut items = self.items.lock().unwrap();
            if let Some(it) = items.iter_mut().find(|x| x.id == id) {
                if it.source == DownloadSource::Managed
                    && matches!(it.status, DownloadStatus::Paused | DownloadStatus::Failed)
                {
                    if it.kind == "torrent" {
                        it.status = DownloadStatus::Downloading;
                        it.error = None;
                        torrent_url = Some(it.url.clone());
                        false
                    } else {
                        it.status = DownloadStatus::Queued;
                        it.error = None;
                        true
                    }
                } else {
                    false
                }
            } else {
                false
            }
        };
        if let Some(url) = torrent_url {
            let cfg = self.config.lock().unwrap().clone();
            let eng = Arc::clone(self);
            let tid = id.to_string();
            self.persist_history();
            self.emit_snapshot();
            tokio::spawn(async move {
                if let Err(err_msg) = eng.torrent.resume(&tid, &url, &cfg).await {
                    {
                        let mut items = eng.items.lock().unwrap();
                        if let Some(it) = items.iter_mut().find(|x| x.id == tid) {
                            it.status = DownloadStatus::Paused;
                            it.error = Some(err_msg.clone());
                            it.security_warning = Some(err_msg);
                        }
                    }
                    eng.persist_history();
                    eng.emit_snapshot();
                }
            });
            return;
        }
        if should_spawn {
            self.persist_history();
            self.emit_snapshot();
            self.spawn_task(id.to_string());
        }
    }

    pub fn resume_all(self: &Arc<Self>) {
        let ids: Vec<String> = {
            let items = self.items.lock().unwrap();
            items
                .iter()
                .filter(|x| x.source == DownloadSource::Managed && x.status == DownloadStatus::Paused)
                .map(|x| x.id.clone())
                .collect()
        };
        for id in ids {
            self.resume(&id);
        }
    }

    pub fn cancel(&self, id: &str) {
        if let Some(ctrl) = self.controls.lock().unwrap().get(id) {
            ctrl.cancelled.store(true, Ordering::SeqCst);
        }
        let mut is_torrent = false;
        let mut changed = false;
        {
            let mut items = self.items.lock().unwrap();
            if let Some(it) = items.iter_mut().find(|x| x.id == id) {
                if matches!(
                    it.status,
                    DownloadStatus::Downloading | DownloadStatus::Queued | DownloadStatus::Paused
                ) {
                    is_torrent = it.kind == "torrent";
                    it.status = DownloadStatus::Cancelled;
                    it.speed_bps = 0;
                    it.upload_bps = 0;
                    it.peers_connected = 0;
                    it.eta_seconds = None;
                    it.active_connections = 0;
                    changed = true;
                }
            }
        }
        if is_torrent {
            let tm = Arc::clone(&self.torrent);
            let tid = id.to_string();
            tokio::spawn(async move { tm.remove(&tid, false).await });
        }
        if changed {
            self.persist_history();
            self.emit_snapshot();
        }
    }

    pub fn remove(&self, id: &str, delete_file: bool) {
        if let Some(ctrl) = self.controls.lock().unwrap().get(id) {
            ctrl.cancelled.store(true, Ordering::SeqCst);
        }
        self.custom_filenames.lock().unwrap().remove(id);
        let removed: Option<(String, bool)> = {
            let mut items = self.items.lock().unwrap();
            let pos = items.iter().position(|x| x.id == id);
            pos.map(|idx| {
                let it = items.remove(idx);
                (it.path, it.kind == "torrent")
            })
        };
        if let Some((p, is_bt)) = removed {
            if is_bt {
                let tm = Arc::clone(&self.torrent);
                let tid = id.to_string();
                tokio::spawn(async move { tm.remove(&tid, delete_file).await });
            } else if delete_file {
                let _ = fs::remove_file(p);
            }
        }
        self.persist_history();
        self.emit_snapshot();
    }

    pub fn clear_history(&self) {
        let active_ids: HashSet<String> = {
            let mut items = self.items.lock().unwrap();
            items.retain(|x| matches!(x.status, DownloadStatus::Downloading | DownloadStatus::Queued | DownloadStatus::Paused));
            items.iter().map(|x| x.id.clone()).collect()
        };
        self.custom_filenames.lock().unwrap().retain(|id| active_ids.contains(id));
        self.persist_history();
        self.emit_snapshot();
    }

    pub fn handle_external_active_batch(&self, updates: Vec<crate::watcher::ExternalActiveUpdate>) {
        if updates.is_empty() {
            return;
        }
        let mut items = self.items.lock().unwrap();
        let mut base_ts = store::now_ms();
        for upd in updates {
            let path_str = upd.path.to_string_lossy().to_string();
            if let Some(existing) = items
                .iter_mut()
                .find(|x| x.source == DownloadSource::External && x.path == path_str)
            {
                existing.downloaded_bytes = upd.size;
                existing.speed_bps = upd.speed_bps;
                existing.source_hint = upd.hint;
            } else {
                base_ts += 1;
                let item = DownloadItem {
                    id: format!("ext-{base_ts}"),
                    kind: "http".to_string(),
                    url: String::new(),
                    filename: upd.filename,
                    path: path_str,
                    total_bytes: None,
                    downloaded_bytes: upd.size,
                    speed_bps: upd.speed_bps,
                    eta_seconds: None,
                    status: DownloadStatus::Downloading,
                    source: DownloadSource::External,
                    source_hint: upd.hint,
                    supports_range: false,
                    etag: None,
                    error: None,
                    active_connections: 1,
                    max_connections: 1,
                    sections: Vec::new(),
                    info_hash: None,
                    peers_connected: 0,
                    peers_seen: 0,
                    upload_bps: 0,
                    security_warning: None,
                    security_badges: Vec::new(),
                    created_at: base_ts,
                    completed_at: None,
                };
                items.insert(0, item.clone());
                let _ = self.tx.send(DaemonEvent::ExternalDetected { item });
            }
        }
        drop(items);
        self.emit_progress();
    }

    pub fn handle_external_removed(&self, path: PathBuf) {
        let path_str = path.to_string_lossy().to_string();
        let changed = {
            let mut items = self.items.lock().unwrap();
            let before = items.len();
            items.retain(|x| !(x.source == DownloadSource::External && x.status == DownloadStatus::Downloading && x.path == path_str));
            items.len() != before
        };
        if changed {
            self.emit_snapshot();
        }
    }

    pub fn handle_external_completed(&self, path: PathBuf, filename: String, size: u64, hint: String) {
        let path_str = path.to_string_lossy().to_string();
        let item = {
            let mut items = self.items.lock().unwrap();
            // Deduplicate recent identical external path
            if let Some(existing) = items.iter_mut().find(|x| x.source == DownloadSource::External && x.path == path_str) {
                existing.downloaded_bytes = size;
                existing.total_bytes = Some(size);
                existing.status = DownloadStatus::Completed;
                existing.completed_at = Some(store::now_ms());
                existing.source_hint = hint;
                existing.clone()
            } else {
                let it = DownloadItem {
                    id: format!("ext-{}", store::now_ms()),
                    kind: "http".to_string(),
                    url: String::new(),
                    filename,
                    path: path_str,
                    total_bytes: Some(size),
                    downloaded_bytes: size,
                    speed_bps: 0,
                    eta_seconds: None,
                    status: DownloadStatus::Completed,
                    source: DownloadSource::External,
                    source_hint: hint,
                    supports_range: false,
                    etag: None,
                    error: None,
                    active_connections: 0,
                    max_connections: 1,
                    sections: Vec::new(),
                    info_hash: None,
                    peers_connected: 0,
                    peers_seen: 0,
                    upload_bps: 0,
                    security_warning: None,
                    security_badges: Vec::new(),
                    created_at: store::now_ms(),
                    completed_at: Some(store::now_ms()),
                };
                items.insert(0, it.clone());
                it
            }
        };
        self.persist_history();
        let _ = self.tx.send(DaemonEvent::ExternalCompleted { item });
        self.emit_snapshot();
    }

    fn spawn_task(self: &Arc<Self>, id: String) {
        let engine = Arc::clone(self);
        tokio::spawn(async move {
            let sem = engine.slots.lock().unwrap().clone();
            let _permit = match sem.acquire_owned().await {
                Ok(p) => p,
                Err(_) => return,
            };

            let paused = Arc::new(AtomicBool::new(false));
            let cancelled = Arc::new(AtomicBool::new(false));
            {
                let mut ctrls = engine.controls.lock().unwrap();
                ctrls.insert(
                    id.clone(),
                    TaskControl {
                        paused: Arc::clone(&paused),
                        cancelled: Arc::clone(&cancelled),
                    },
                );
            }

            let res = engine.run_download(&id, Arc::clone(&paused), Arc::clone(&cancelled)).await;
            engine.controls.lock().unwrap().remove(&id);

            match res {
                Ok(final_status) => {
                    let completed_item = {
                        let mut items = engine.items.lock().unwrap();
                        if let Some(it) = items.iter_mut().find(|x| x.id == id) {
                            it.status = final_status.clone();
                            it.speed_bps = 0;
                            it.eta_seconds = None;
                            it.active_connections = 0;
                            if final_status == DownloadStatus::Completed {
                                it.completed_at = Some(store::now_ms());
                                if let Some(t) = it.total_bytes {
                                    it.downloaded_bytes = t;
                                }
                                Some(it.clone())
                            } else {
                                None
                            }
                        } else {
                            None
                        }
                    };
                    engine.persist_history();
                    if let Some(done) = completed_item {
                        let _ = engine.tx.send(DaemonEvent::Completed { item: done });
                    }
                    engine.emit_snapshot();
                }
                Err(err_msg) => {
                    {
                        let mut items = engine.items.lock().unwrap();
                        if let Some(it) = items.iter_mut().find(|x| x.id == id) {
                            if cancelled.load(Ordering::Relaxed) {
                                it.status = DownloadStatus::Cancelled;
                            } else if paused.load(Ordering::Relaxed) {
                                it.status = DownloadStatus::Paused;
                            } else {
                                it.status = DownloadStatus::Failed;
                                it.error = Some(err_msg);
                            }
                            it.speed_bps = 0;
                            it.eta_seconds = None;
                            it.active_connections = 0;
                        }
                    }
                    engine.persist_history();
                    engine.emit_snapshot();
                }
            }
        });
    }

    async fn probe_url(&self, url: &str) -> Result<ProbeResult, String> {
        // Try HEAD first
        if let Ok(resp) = self.client.head(url).send().await {
            if resp.status().is_success() {
                let final_url = resp.url().to_string();
                let headers = resp.headers();
                let total_bytes = headers
                    .get(CONTENT_LENGTH)
                    .and_then(|v| v.to_str().ok())
                    .and_then(|s| s.parse::<u64>().ok());
                let supports_range = headers
                    .get(ACCEPT_RANGES)
                    .and_then(|v| v.to_str().ok())
                    .map(|s| s.to_ascii_lowercase().contains("bytes"))
                    .unwrap_or(false);
                let etag = headers
                    .get(ETAG)
                    .and_then(|v| v.to_str().ok())
                    .map(|s| s.to_string());
                let filename = headers
                    .get(CONTENT_DISPOSITION)
                    .and_then(|v| v.to_str().ok())
                    .and_then(parse_content_disposition_filename)
                    .unwrap_or_else(|| filename_from_url(&final_url));
                if total_bytes.is_some() {
                    return Ok(ProbeResult {
                        final_url,
                        filename,
                        total_bytes,
                        supports_range,
                        etag,
                    });
                }
            }
        }

        // Fallback: GET Range: bytes=0-0
        let resp = self
            .client
            .get(url)
            .header(RANGE, "bytes=0-0")
            .send()
            .await
            .map_err(|e| format!("Network error: {e}"))?;

        if !(resp.status().is_success() || resp.status() == StatusCode::PARTIAL_CONTENT) {
            return Err(format!("Server returned HTTP {}", resp.status().as_u16()));
        }

        let final_url = resp.url().to_string();
        let headers = resp.headers();
        let supports_range = resp.status() == StatusCode::PARTIAL_CONTENT
            || headers
                .get(ACCEPT_RANGES)
                .and_then(|v| v.to_str().ok())
                .map(|s| s.to_ascii_lowercase().contains("bytes"))
                .unwrap_or(false);

        let total_bytes = headers
            .get(CONTENT_RANGE)
            .and_then(|v| v.to_str().ok())
            .and_then(parse_content_range_total)
            .or_else(|| {
                headers
                    .get(CONTENT_LENGTH)
                    .and_then(|v| v.to_str().ok())
                    .and_then(|s| s.parse::<u64>().ok())
            });

        let etag = headers
            .get(ETAG)
            .and_then(|v| v.to_str().ok())
            .map(|s| s.to_string());

        let filename = headers
            .get(CONTENT_DISPOSITION)
            .and_then(|v| v.to_str().ok())
            .and_then(parse_content_disposition_filename)
            .unwrap_or_else(|| filename_from_url(&final_url));

        Ok(ProbeResult {
            final_url,
            filename,
            total_bytes,
            supports_range,
            etag,
        })
    }

    async fn run_download(
        self: &Arc<Self>,
        id: &str,
        paused: Arc<AtomicBool>,
        cancelled: Arc<AtomicBool>,
    ) -> Result<DownloadStatus, String> {
        let (url, existing_name, existing_path, existing_sections, existing_etag, max_conns) = {
            let mut items = self.items.lock().unwrap();
            let it = items
                .iter_mut()
                .find(|x| x.id == id)
                .ok_or_else(|| "Download item removed".to_string())?;
            if it.status != DownloadStatus::Queued {
                return Ok(it.status.clone());
            }
            it.status = DownloadStatus::Downloading;
            it.error = None;
            (
                it.url.clone(),
                it.filename.clone(),
                PathBuf::from(&it.path),
                it.sections.clone(),
                it.etag.clone(),
                it.max_connections,
            )
        };
        self.emit_snapshot();

        if paused.load(Ordering::Relaxed) {
            return Ok(DownloadStatus::Paused);
        }
        if cancelled.load(Ordering::Relaxed) {
            return Ok(DownloadStatus::Cancelled);
        }

        let probe = self.probe_url(&url).await?;
        let cfg = self.config.lock().unwrap().clone();
        let download_dir = PathBuf::from(&cfg.download_dir);
        fs::create_dir_all(&download_dir).map_err(|e| format!("Cannot create download dir: {e}"))?;

        let can_resume = probe.supports_range
            && !existing_sections.is_empty()
            && existing_path.exists()
            && (existing_etag.is_none() || probe.etag.is_none() || existing_etag == probe.etag);

        if let Some(total) = probe.total_bytes {
            let already_alloc = if can_resume {
                fs::metadata(&existing_path).map(|m| m.len()).unwrap_or(0)
            } else {
                0
            };
            store::check_disk_space(&download_dir, total.saturating_sub(already_alloc))?;
        }

        let has_custom_name = self.custom_filenames.lock().unwrap().contains(id);
        let desired_name = if has_custom_name {
            existing_name
        } else {
            probe.filename.clone()
        };
        let target_path = if can_resume {
            existing_path
        } else {
            unique_dest_path(&download_dir, &desired_name)
        };
        let final_name = target_path
            .file_name()
            .map(|s| s.to_string_lossy().to_string())
            .unwrap_or(desired_name);

        self.managed_paths.lock().unwrap().insert(target_path.clone());
        let _guard = ManagedPathGuard {
            set: Arc::clone(&self.managed_paths),
            path: target_path.clone(),
        };

        let result = if probe.supports_range && probe.total_bytes.unwrap_or(0) > 0 {
            let total = probe.total_bytes.unwrap();
            let sections_vec = if can_resume {
                existing_sections
            } else {
                plan_sections(total, max_conns, cfg.min_split_bytes)
            };

            let file = OpenOptions::new()
                .create(true)
                .read(true)
                .write(true)
                .open(&target_path)
                .map_err(|e| format!("Cannot open file: {e}"))?;
            if !can_resume {
                file.set_len(total)
                    .map_err(|e| format!("Cannot pre-allocate file: {e}"))?;
            }
            let shared_file = Arc::new(file);

            {
                let mut items = self.items.lock().unwrap();
                if let Some(it) = items.iter_mut().find(|x| x.id == id) {
                    it.filename = final_name;
                    it.path = target_path.to_string_lossy().to_string();
                    it.total_bytes = Some(total);
                    it.supports_range = true;
                    it.etag = probe.etag.clone();
                    it.sections = sections_vec.clone();
                }
            }
            self.emit_snapshot();

            self.run_multi_section(
                id,
                &probe.final_url,
                shared_file,
                total,
                sections_vec,
                max_conns,
                cfg.min_split_bytes,
                paused,
                cancelled,
            )
            .await
        } else {
            {
                let mut items = self.items.lock().unwrap();
                if let Some(it) = items.iter_mut().find(|x| x.id == id) {
                    it.filename = final_name;
                    it.path = target_path.to_string_lossy().to_string();
                    it.total_bytes = probe.total_bytes;
                    it.supports_range = false;
                    it.etag = probe.etag.clone();
                    it.sections.clear();
                }
            }
            self.emit_snapshot();

            self.run_single_stream(id, &probe.final_url, &target_path, probe.total_bytes, paused, cancelled)
                .await
        };

        if matches!(result, Ok(DownloadStatus::Cancelled)) {
            let _ = fs::remove_file(&target_path);
        }
        result
    }

    #[allow(clippy::too_many_arguments)]
    async fn run_multi_section(
        self: &Arc<Self>,
        id: &str,
        url: &str,
        file: Arc<File>,
        total_bytes: u64,
        initial_sections: Vec<SectionState>,
        max_conns: usize,
        min_split_bytes: u64,
        paused: Arc<AtomicBool>,
        cancelled: Arc<AtomicBool>,
    ) -> Result<DownloadStatus, String> {
        let sections = Arc::new(Mutex::new(initial_sections));
        let active_workers = Arc::new(AtomicU64::new(0));
        let first_error: Arc<Mutex<Option<String>>> = Arc::new(Mutex::new(None));

        // Claim queue of unfinished section indices
        let pending_indices: Arc<Mutex<Vec<usize>>> = {
            let guard = sections.lock().unwrap();
            let idxs: Vec<usize> = guard
                .iter()
                .enumerate()
                .filter(|(_, s)| !s.done && s.remaining() > 0)
                .map(|(i, _)| i)
                .collect();
            Arc::new(Mutex::new(idxs))
        };

        let worker_count = max_conns.max(1);
        let mut handles = Vec::with_capacity(worker_count);

        for _ in 0..worker_count {
            let client = self.client.clone();
            let url = url.to_string();
            let file = Arc::clone(&file);
            let sections = Arc::clone(&sections);
            let pending = Arc::clone(&pending_indices);
            let active = Arc::clone(&active_workers);
            let limiter = Arc::clone(&self.limiter);
            let paused = Arc::clone(&paused);
            let cancelled = Arc::clone(&cancelled);
            let first_error = Arc::clone(&first_error);

            handles.push(tokio::spawn(async move {
                loop {
                    if paused.load(Ordering::Relaxed)
                        || cancelled.load(Ordering::Relaxed)
                        || first_error.lock().unwrap().is_some()
                    {
                        break;
                    }

                    // Claim an existing unfinished section or steal half of the largest active section
                    let sec_idx = {
                        let mut p = pending.lock().unwrap();
                        if let Some(i) = p.pop() {
                            Some(i)
                        } else {
                            let mut secs = sections.lock().unwrap();
                            steal_largest_section(&mut secs, min_split_bytes)
                        }
                    };

                    let Some(idx) = sec_idx else {
                        break;
                    };

                    active.fetch_add(1, Ordering::Relaxed);
                    let res = download_section(
                        &client,
                        &url,
                        &file,
                        &sections,
                        idx,
                        &limiter,
                        &paused,
                        &cancelled,
                    )
                    .await;
                    active.fetch_sub(1, Ordering::Relaxed);

                    if let Err(err) = res {
                        let mut e = first_error.lock().unwrap();
                        if e.is_none() {
                            *e = Some(err);
                        }
                        break;
                    }
                }
            }));
        }

        // Progress reporter tick (~250ms)
        let mut last_bytes = {
            let secs = sections.lock().unwrap();
            secs.iter().map(|s| s.downloaded()).sum::<u64>()
        };
        let mut last_tick = Instant::now();
        let mut smoothed_bps = 0f64;

        loop {
            tokio::time::sleep(Duration::from_millis(250)).await;
            let now = Instant::now();
            let dt = now.duration_since(last_tick).as_secs_f64().max(0.05);
            let (secs_snap, downloaded_now, all_done) = {
                let secs = sections.lock().unwrap();
                let dl: u64 = secs.iter().map(|s| s.downloaded()).sum();
                let done = secs.iter().all(|s| s.done || s.remaining() == 0);
                (secs.clone(), dl, done)
            };

            let delta = downloaded_now.saturating_sub(last_bytes);
            let inst_bps = delta as f64 / dt;
            smoothed_bps = if smoothed_bps == 0.0 {
                inst_bps
            } else {
                smoothed_bps * 0.65 + inst_bps * 0.35
            };
            let speed_bps = smoothed_bps.round() as u64;
            let rem = total_bytes.saturating_sub(downloaded_now);
            let eta = if speed_bps > 0 {
                Some(rem / speed_bps)
            } else {
                None
            };

            {
                let mut items = self.items.lock().unwrap();
                if let Some(it) = items.iter_mut().find(|x| x.id == id) {
                    it.downloaded_bytes = downloaded_now.min(total_bytes);
                    it.speed_bps = speed_bps;
                    it.eta_seconds = eta;
                    it.active_connections = active_workers.load(Ordering::Relaxed) as usize;
                    it.sections = secs_snap;
                }
            }
            self.emit_progress();

            last_bytes = downloaded_now;
            last_tick = now;

            let workers_finished = handles.iter().all(|h| h.is_finished());
            if workers_finished || all_done {
                break;
            }
        }

        for h in handles {
            let _ = h.await;
        }

        // Sync final section state into item
        let final_secs = sections.lock().unwrap().clone();
        let final_dl: u64 = final_secs.iter().map(|s| s.downloaded()).sum();
        {
            let mut items = self.items.lock().unwrap();
            if let Some(it) = items.iter_mut().find(|x| x.id == id) {
                it.sections = final_secs.clone();
                it.downloaded_bytes = final_dl.min(total_bytes);
            }
        }

        if cancelled.load(Ordering::Relaxed) {
            return Ok(DownloadStatus::Cancelled);
        }
        if paused.load(Ordering::Relaxed) {
            return Ok(DownloadStatus::Paused);
        }
        if let Some(err) = first_error.lock().unwrap().clone() {
            return Err(err);
        }
        let _ = file.sync_data();
        Ok(DownloadStatus::Completed)
    }

    async fn run_single_stream(
        self: &Arc<Self>,
        id: &str,
        url: &str,
        target_path: &Path,
        total_bytes: Option<u64>,
        paused: Arc<AtomicBool>,
        cancelled: Arc<AtomicBool>,
    ) -> Result<DownloadStatus, String> {
        let resp = self
            .client
            .get(url)
            .send()
            .await
            .map_err(|e| format!("Network error: {e}"))?;
        if !resp.status().is_success() {
            return Err(format!("Server returned HTTP {}", resp.status().as_u16()));
        }

        let file = File::create(target_path).map_err(|e| format!("Cannot create file: {e}"))?;
        let mut stream = resp.bytes_stream();
        let mut downloaded = 0u64;
        let mut last_bytes = 0u64;
        let mut last_tick = Instant::now();

        while let Some(chunk_res) = stream.next().await {
            if cancelled.load(Ordering::Relaxed) {
                return Ok(DownloadStatus::Cancelled);
            }
            if paused.load(Ordering::Relaxed) {
                return Ok(DownloadStatus::Paused);
            }
            let chunk = chunk_res.map_err(|e| format!("Stream error: {e}"))?;
            self.limiter.acquire(chunk.len()).await;
            file.write_at(&chunk, downloaded)
                .map_err(|e| format!("Disk write error: {e}"))?;
            downloaded += chunk.len() as u64;

            let now = Instant::now();
            if now.duration_since(last_tick) >= Duration::from_millis(250) {
                let dt = now.duration_since(last_tick).as_secs_f64().max(0.05);
                let speed = ((downloaded - last_bytes) as f64 / dt).round() as u64;
                let eta = total_bytes.and_then(|t| {
                    if speed > 0 {
                        Some(t.saturating_sub(downloaded) / speed)
                    } else {
                        None
                    }
                });
                {
                    let mut items = self.items.lock().unwrap();
                    if let Some(it) = items.iter_mut().find(|x| x.id == id) {
                        it.downloaded_bytes = downloaded;
                        it.speed_bps = speed;
                        it.eta_seconds = eta;
                        it.active_connections = 1;
                    }
                }
                self.emit_progress();
                last_bytes = downloaded;
                last_tick = now;
            }
        }

        let _ = file.sync_data();
        {
            let mut items = self.items.lock().unwrap();
            if let Some(it) = items.iter_mut().find(|x| x.id == id) {
                it.downloaded_bytes = downloaded;
                if it.total_bytes.is_none() {
                    it.total_bytes = Some(downloaded);
                }
            }
        }
        Ok(DownloadStatus::Completed)
    }
}

#[allow(clippy::too_many_arguments)]
async fn download_section(
    client: &Client,
    url: &str,
    file: &File,
    sections: &Arc<Mutex<Vec<SectionState>>>,
    idx: usize,
    limiter: &RateLimiter,
    paused: &AtomicBool,
    cancelled: &AtomicBool,
) -> Result<(), String> {
    const MAX_RETRIES: u32 = 4;
    let mut attempt = 0u32;

    loop {
        if paused.load(Ordering::Relaxed) || cancelled.load(Ordering::Relaxed) {
            return Ok(());
        }

        let (cur, end) = {
            let mut secs = sections.lock().unwrap();
            let s = &mut secs[idx];
            if s.done || s.current > s.end {
                s.done = true;
                return Ok(());
            }
            (s.current, s.end)
        };

        let range_hdr = format!("bytes={cur}-{end}");
        let resp_res = client.get(url).header(RANGE, range_hdr).send().await;
        let resp = match resp_res {
            Ok(r) if r.status() == StatusCode::PARTIAL_CONTENT => r,
            Ok(r) if cur == 0 && r.status() == StatusCode::OK => r,
            Ok(r) if r.status().is_success() => {
                return Err(format!(
                    "Server ignored Range header (HTTP {}) at offset {cur} on section {idx}",
                    r.status().as_u16()
                ));
            }
            Ok(r) => {
                attempt += 1;
                if attempt > MAX_RETRIES {
                    return Err(format!("HTTP {} on section {idx}", r.status().as_u16()));
                }
                tokio::time::sleep(Duration::from_millis(350 * (1u64 << attempt.min(4)))).await;
                continue;
            }
            Err(e) => {
                attempt += 1;
                if attempt > MAX_RETRIES {
                    return Err(format!("Network error on section {idx}: {e}"));
                }
                tokio::time::sleep(Duration::from_millis(350 * (1u64 << attempt.min(4)))).await;
                continue;
            }
        };

        let mut stream = resp.bytes_stream();
        let mut stream_err: Option<String> = None;

        while let Some(chunk_res) = stream.next().await {
            if paused.load(Ordering::Relaxed) || cancelled.load(Ordering::Relaxed) {
                return Ok(());
            }
            let chunk = match chunk_res {
                Ok(c) => c,
                Err(e) => {
                    stream_err = Some(format!("Stream interrupted: {e}"));
                    break;
                }
            };
            if chunk.is_empty() {
                continue;
            }

            limiter.acquire(chunk.len()).await;

            // Atomically reserve exact byte window [write_offset, write_offset + take) BEFORE writing
            // so a work-stealing thief can never overlap with an in-flight write.
            let (write_offset, take, finished_now) = {
                let mut secs = sections.lock().unwrap();
                let s = &mut secs[idx];
                if s.done || s.current > s.end {
                    s.done = true;
                    (0u64, 0usize, true)
                } else {
                    let allowed = ((s.end - s.current) + 1) as usize;
                    let t = chunk.len().min(allowed);
                    let off = s.current;
                    s.current += t as u64;
                    let done = s.current > s.end;
                    if done {
                        s.done = true;
                    }
                    (off, t, done)
                }
            };

            if take > 0 {
                if let Err(e) = file.write_at(&chunk[..take], write_offset) {
                    return Err(format!("Disk write error: {e}"));
                }
            }
            if finished_now {
                return Ok(());
            }
        }

        if let Some(err) = stream_err {
            attempt += 1;
            if attempt > MAX_RETRIES {
                return Err(err);
            }
            tokio::time::sleep(Duration::from_millis(350 * (1u64 << attempt.min(4)))).await;
            continue;
        }

        // Stream ended cleanly — verify if section is complete
        let done = {
            let mut secs = sections.lock().unwrap();
            let s = &mut secs[idx];
            if s.current > s.end {
                s.done = true;
                true
            } else {
                false
            }
        };
        if done {
            return Ok(());
        }
        attempt += 1;
        if attempt > MAX_RETRIES {
            return Err(format!("Incomplete section {idx}"));
        }
    }
}

struct ManagedPathGuard {
    set: Arc<Mutex<HashSet<PathBuf>>>,
    path: PathBuf,
}

impl Drop for ManagedPathGuard {
    fn drop(&mut self) {
        if let Ok(mut guard) = self.set.lock() {
            guard.remove(&self.path);
        }
    }
}

fn compute_active_stats(items: &[DownloadItem]) -> (u64, usize) {
    let mut speed = 0u64;
    let mut active = 0usize;
    for it in items {
        if it.status == DownloadStatus::Downloading {
            active += 1;
            speed = speed.saturating_add(it.speed_bps);
        }
    }
    (speed, active)
}

fn parse_content_range_total(val: &str) -> Option<u64> {
    let (_, total) = val.split_once('/')?;
    total.trim().parse::<u64>().ok()
}

fn parse_content_disposition_filename(val: &str) -> Option<String> {
    for part in val.split(';') {
        let trimmed = part.trim();
        let lower = trimmed.to_ascii_lowercase();
        if let Some(rest) = lower.strip_prefix("filename*=") {
            let orig = &trimmed[trimmed.len() - rest.len()..];
            let raw = orig.split("''").nth(1).unwrap_or(orig).trim_matches('"');
            let cleaned = sanitize_filename(&percent_decode(raw));
            if !cleaned.is_empty() {
                return Some(cleaned);
            }
        } else if let Some(rest) = lower.strip_prefix("filename=") {
            let orig = &trimmed[trimmed.len() - rest.len()..];
            let raw = orig.trim_matches('"').trim_matches('\'');
            let cleaned = sanitize_filename(&percent_decode(raw));
            if !cleaned.is_empty() {
                return Some(cleaned);
            }
        }
    }
    None
}

pub fn filename_from_url(url: &str) -> String {
    let no_query = url.split('?').next().unwrap_or(url);
    let no_frag = no_query.split('#').next().unwrap_or(no_query);
    let seg = no_frag.rsplit('/').next().unwrap_or("");
    let cleaned = sanitize_filename(&percent_decode(seg));
    if cleaned.is_empty() {
        "download.bin".to_string()
    } else {
        cleaned
    }
}

fn percent_decode(s: &str) -> String {
    let bytes = s.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            if let Ok(hex) = std::str::from_utf8(&bytes[i + 1..i + 3]) {
                if let Ok(val) = u8::from_str_radix(hex, 16) {
                    out.push(val);
                    i += 3;
                    continue;
                }
            }
        }
        out.push(bytes[i]);
        i += 1;
    }
    String::from_utf8_lossy(&out).to_string()
}

pub fn sanitize_filename(raw: &str) -> String {
    let name: String = raw
        .trim()
        .chars()
        .filter(|c| *c != '/' && *c != '\\' && *c != '\0' && !c.is_control())
        .collect();
    let trimmed = name.trim_matches('.').trim();
    if trimmed.is_empty() {
        "download.bin".to_string()
    } else {
        trimmed.to_string()
    }
}

fn unique_dest_path(dir: &Path, filename: &str) -> PathBuf {
    let base = dir.join(filename);
    if !base.exists() {
        return base;
    }
    let stem = Path::new(filename)
        .file_stem()
        .and_then(|s| s.to_str())
        .unwrap_or(filename);
    let ext = Path::new(filename)
        .extension()
        .and_then(|s| s.to_str());
    for n in 1..1000 {
        let candidate = match ext {
            Some(e) => dir.join(format!("{stem} ({n}).{e}")),
            None => dir.join(format!("{stem} ({n})")),
        };
        if !candidate.exists() {
            return candidate;
        }
    }
    dir.join(format!("{stem}-{}", store::now_ms()))
}

#[cfg(test)]
mod tests {
    use super::*;
    use sha2::{Digest, Sha256};
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    use tokio::net::TcpListener;

    #[test]
    fn work_stealing_covers_exact_range_without_gaps() {
        let mut secs = plan_sections(10_000_000, 4, 1_000_000);
        assert_eq!(secs.len(), 4);
        // Simulate section 0 finishing early while section 1 is untouched
        secs[0].current = secs[0].end + 1;
        secs[0].done = true;

        let stolen = steal_largest_section(&mut secs, 1_000_000);
        assert!(stolen.is_some());
        assert_eq!(secs.len(), 5);

        // Verify exact partition of [0, 9_999_999]
        secs.sort_by_key(|s| s.start);
        assert_eq!(secs[0].start, 0);
        for w in secs.windows(2) {
            assert_eq!(w[0].end + 1, w[1].start);
        }
        assert_eq!(secs.last().unwrap().end, 9_999_999);
    }

    async fn spawn_test_http_server(payload: Arc<Vec<u8>>, support_range: bool) -> String {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        tokio::spawn(async move {
            loop {
                let Ok((mut sock, _)) = listener.accept().await else {
                    break;
                };
                let data = Arc::clone(&payload);
                tokio::spawn(async move {
                    let mut buf = [0u8; 4096];
                    let Ok(n) = sock.read(&mut buf).await else {
                        return;
                    };
                    let req = String::from_utf8_lossy(&buf[..n]);
                    let first_line = req.lines().next().unwrap_or("");
                    let is_head = first_line.starts_with("HEAD ");
                    let range_req = req
                        .lines()
                        .find(|l| l.to_ascii_lowercase().starts_with("range:"))
                        .and_then(|l| l.split_once(':'))
                        .map(|(_, v)| v.trim().to_string());

                    if support_range {
                        if let Some(r) = range_req.and_then(|v| v.strip_prefix("bytes=").map(|s| s.to_string())) {
                            if let Some((a, b)) = r.split_once('-') {
                                let start: usize = a.parse().unwrap_or(0);
                                let end: usize = b.parse().unwrap_or(data.len() - 1).min(data.len() - 1);
                                let slice = &data[start..=end];
                                let hdr = format!(
                                    "HTTP/1.1 206 Partial Content\r\nContent-Length: {}\r\nContent-Range: bytes {}-{}/{}\r\nAccept-Ranges: bytes\r\nETag: \"test-etag\"\r\nConnection: close\r\n\r\n",
                                    slice.len(),
                                    start,
                                    end,
                                    data.len()
                                );
                                let _ = sock.write_all(hdr.as_bytes()).await;
                                if !is_head {
                                    let _ = sock.write_all(slice).await;
                                }
                                return;
                            }
                        }
                        let hdr = format!(
                            "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nAccept-Ranges: bytes\r\nETag: \"test-etag\"\r\nConnection: close\r\n\r\n",
                            data.len()
                        );
                        let _ = sock.write_all(hdr.as_bytes()).await;
                        if !is_head {
                            let _ = sock.write_all(&data).await;
                        }
                    } else {
                        let hdr = format!(
                            "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                            data.len()
                        );
                        let _ = sock.write_all(hdr.as_bytes()).await;
                        if !is_head {
                            let _ = sock.write_all(&data).await;
                        }
                    }
                });
            }
        });
        format!("http://127.0.0.1:{}/payload.bin", addr.port())
    }

    #[tokio::test]
    async fn multi_section_and_fallback_downloads_verify_sha256() {
        let payload: Vec<u8> = (0..(512 * 1024)).map(|i| ((i * 31 + 17) % 251) as u8).collect();
        let expected_hash = Sha256::digest(&payload);
        let payload_arc = Arc::new(payload);

        let tmp = std::env::temp_dir().join(format!("paithosh-dl-eng-test-{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        fs::create_dir_all(&tmp).unwrap();

        // 1. Multi-section Range download
        let url_range = spawn_test_http_server(Arc::clone(&payload_arc), true).await;
        let (tx, mut rx) = tokio::sync::mpsc::unbounded_channel();
        let mut cfg = DownloadConfig::default();
        cfg.download_dir = tmp.to_string_lossy().to_string();
        cfg.max_connections = 4;
        cfg.min_split_bytes = 64 * 1024;
        let engine = DownloadEngine::new(cfg, Vec::new(), tx);

        let id = engine.add_download(url_range, Some("multi.bin".into()), Some(4)).unwrap();
        let mut completed_path = None;
        let deadline = Instant::now() + Duration::from_secs(10);
        while Instant::now() < deadline {
            if let Ok(ev) = tokio::time::timeout(Duration::from_millis(200), rx.recv()).await {
                if let Some(DaemonEvent::Completed { item }) = ev {
                    if item.id == id {
                        assert!(item.supports_range);
                        assert!(item.sections.len() >= 4);
                        completed_path = Some(item.path);
                        break;
                    }
                }
            }
        }
        let multi_path = completed_path.expect("multi-section download did not complete");
        let got_multi = fs::read(&multi_path).unwrap();
        assert_eq!(Sha256::digest(&got_multi), expected_hash);

        // 2. Single-stream fallback download (no Accept-Ranges)
        let url_single = spawn_test_http_server(Arc::clone(&payload_arc), false).await;
        let id2 = engine.add_download(url_single, Some("single.bin".into()), Some(4)).unwrap();
        let mut single_path = None;
        let deadline2 = Instant::now() + Duration::from_secs(10);
        while Instant::now() < deadline2 {
            if let Ok(ev) = tokio::time::timeout(Duration::from_millis(200), rx.recv()).await {
                if let Some(DaemonEvent::Completed { item }) = ev {
                    if item.id == id2 {
                        assert!(!item.supports_range);
                        single_path = Some(item.path);
                        break;
                    }
                }
            }
        }
        let got_single = fs::read(single_path.expect("single fallback did not complete")).unwrap();
        assert_eq!(Sha256::digest(&got_single), expected_hash);

        let _ = fs::remove_dir_all(&tmp);
    }

    #[tokio::test]
    async fn range_200_ok_when_offset_nonzero_rejected_without_corruption() {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        tokio::spawn(async move {
            if let Ok((mut sock, _)) = listener.accept().await {
                let mut buf = [0u8; 2048];
                let _ = sock.read(&mut buf).await;
                let body = vec![0x55u8; 256];
                let hdr = format!(
                    "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                    body.len()
                );
                let _ = sock.write_all(hdr.as_bytes()).await;
                let _ = sock.write_all(&body).await;
            }
        });

        let tmp = std::env::temp_dir().join(format!("paithosh-dl-range200-test-{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        fs::create_dir_all(&tmp).unwrap();
        let file_path = tmp.join("out.bin");
        fs::write(&file_path, vec![0xAAu8; 256]).unwrap();

        let file = OpenOptions::new().read(true).write(true).open(&file_path).unwrap();
        let sections = Arc::new(Mutex::new(vec![SectionState {
            id: 0,
            start: 128,
            current: 128,
            end: 255,
            done: false,
        }]));
        let client = Client::new();
        let limiter = RateLimiter::new(0);
        let paused = AtomicBool::new(false);
        let cancelled = AtomicBool::new(false);

        let res = download_section(
            &client,
            &format!("http://127.0.0.1:{}/file.bin", addr.port()),
            &file,
            &sections,
            0,
            &limiter,
            &paused,
            &cancelled,
        )
        .await;

        assert!(res.is_err());
        assert!(res.unwrap_err().contains("ignored Range header"));
        assert!(fs::read(&file_path).unwrap().iter().all(|&b| b == 0xAA));
        let _ = fs::remove_dir_all(&tmp);
    }

    #[tokio::test]
    async fn custom_filename_preserved_over_content_disposition() {
        let payload = Arc::new(b"hello custom filename world".to_vec());
        let expected_hash = Sha256::digest(&*payload);

        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        tokio::spawn(async move {
            loop {
                let Ok((mut sock, _)) = listener.accept().await else {
                    break;
                };
                let data = Arc::clone(&payload);
                tokio::spawn(async move {
                    let mut buf = [0u8; 2048];
                    let Ok(n) = sock.read(&mut buf).await else {
                        return;
                    };
                    let req = String::from_utf8_lossy(&buf[..n]);
                    let is_head = req.starts_with("HEAD ");
                    let hdr = format!(
                        "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nContent-Disposition: attachment; filename=\"server-name.bin\"\r\nConnection: close\r\n\r\n",
                        data.len()
                    );
                    let _ = sock.write_all(hdr.as_bytes()).await;
                    if !is_head {
                        let _ = sock.write_all(&data).await;
                    }
                });
            }
        });

        let tmp = std::env::temp_dir().join(format!("paithosh-dl-customname-test-{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        fs::create_dir_all(&tmp).unwrap();

        let (tx, mut rx) = tokio::sync::mpsc::unbounded_channel();
        let mut cfg = DownloadConfig::default();
        cfg.download_dir = tmp.to_string_lossy().to_string();
        let engine = DownloadEngine::new(cfg, Vec::new(), tx);

        let url = format!("http://127.0.0.1:{}/url-name.bin", addr.port());
        let custom_id = engine
            .add_download(url.clone(), Some("my-custom.bin".into()), Some(1))
            .unwrap();
        let auto_id = engine.add_download(url, None, Some(1)).unwrap();

        let mut custom_item = None;
        let mut auto_item = None;
        let deadline = Instant::now() + Duration::from_secs(10);
        while Instant::now() < deadline && (custom_item.is_none() || auto_item.is_none()) {
            if let Ok(Some(DaemonEvent::Completed { item })) =
                tokio::time::timeout(Duration::from_millis(200), rx.recv()).await
            {
                if item.id == custom_id {
                    custom_item = Some(item);
                } else if item.id == auto_id {
                    auto_item = Some(item);
                }
            }
        }

        let custom_item = custom_item.expect("custom download did not complete");
        assert_eq!(custom_item.filename, "my-custom.bin");
        assert_eq!(
            Path::new(&custom_item.path).file_name().and_then(|s| s.to_str()),
            Some("my-custom.bin")
        );
        assert_eq!(Sha256::digest(fs::read(&custom_item.path).unwrap()), expected_hash);

        let auto_item = auto_item.expect("auto download did not complete");
        assert_eq!(auto_item.filename, "server-name.bin");
        assert_eq!(Sha256::digest(fs::read(&auto_item.path).unwrap()), expected_hash);

        let _ = fs::remove_dir_all(&tmp);
    }
}
