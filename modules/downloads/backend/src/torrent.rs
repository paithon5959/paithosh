use std::collections::{HashMap, HashSet};
use std::fs;
use std::num::NonZeroU32;
use std::path::{Component, Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use librqbit::api::TorrentIdOrHash;
use librqbit::limits::LimitsConfig;
use librqbit::{
    AddTorrent, AddTorrentOptions, ConnectionOptions, ListenerOptions, ManagedTorrent, Session,
    SessionOptions,
};
use tokio::sync::Mutex as AsyncMutex;

type ManagedTorrentHandle = Arc<ManagedTorrent>;

use crate::store::{self, DownloadConfig, DownloadItem, DownloadSource, DownloadStatus};

const RISKY_EXTENSIONS: &[&str] = &[
    "sh", "bash", "zsh", "exe", "bat", "cmd", "msi", "appimage", "run", "elf", "py", "js", "vbs",
    "ps1", "scr", "com", "jar",
];

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TorrentSourceKind {
    Url,
    LocalFile,
}

pub fn is_remote_url(input: &str) -> bool {
    let lower = input.trim().to_ascii_lowercase();
    lower.starts_with("http://") || lower.starts_with("https://")
}

pub fn classify_torrent_source(input: &str) -> TorrentSourceKind {
    let lower = input.trim().to_ascii_lowercase();
    if lower.starts_with("magnet:") || lower.starts_with("http://") || lower.starts_with("https://") {
        TorrentSourceKind::Url
    } else {
        TorrentSourceKind::LocalFile
    }
}

pub fn is_torrent_input(input: &str) -> bool {
    let trimmed = input.trim();
    let lower = trimmed.to_ascii_lowercase();
    if lower.starts_with("magnet:?xt=urn:btih:") || lower.starts_with("magnet:?") {
        return true;
    }
    if is_remote_url(trimmed) {
        let no_frag = lower.split('#').next().unwrap_or(&lower);
        let no_query = no_frag.split('?').next().unwrap_or(no_frag);
        no_query.ends_with(".torrent")
    } else {
        lower.ends_with(".torrent")
    }
}

pub fn list_network_interfaces() -> Vec<String> {
    let Ok(entries) = fs::read_dir("/sys/class/net") else {
        return Vec::new();
    };
    let mut list = Vec::new();
    for entry in entries.flatten() {
        let name = entry.file_name().to_string_lossy().to_string();
        if name == "lo" || name.is_empty() {
            continue;
        }
        list.push(name);
    }
    list.sort();
    list
}

/// Checks if a Linux network interface exists and has IFF_UP set (handles wg0/tun0/tailscale0
/// whose operstate is often "unknown" while carrier/flags are UP).
pub fn is_interface_up(iface: &str) -> bool {
    let trimmed = iface.trim();
    if trimmed.is_empty() || trimmed.contains('/') || trimmed.contains("..") {
        return false;
    }
    let base = Path::new("/sys/class/net").join(trimmed);
    if !base.is_dir() {
        return false;
    }
    if let Ok(state) = fs::read_to_string(base.join("operstate")) {
        let s = state.trim().to_ascii_lowercase();
        if s == "down" || s == "notpresent" || s == "lowerlayerdown" {
            return false;
        }
        if s == "up" {
            return true;
        }
    }
    if let Ok(flags_raw) = fs::read_to_string(base.join("flags")) {
        let hex = flags_raw.trim().trim_start_matches("0x");
        if let Ok(val) = u32::from_str_radix(hex, 16) {
            return (val & 0x1) != 0; // IFF_UP
        }
    }
    false
}

/// Scans torrent relative file paths for path traversal (`..` / root) and risky executables.
pub fn audit_torrent_filenames(files: &[String]) -> Result<Option<String>, String> {
    let mut risky = Vec::new();
    for rel in files {
        let p = Path::new(rel);
        for comp in p.components() {
            if matches!(comp, Component::ParentDir | Component::RootDir | Component::Prefix(_)) {
                return Err(format!("Blocked unsafe torrent path: {rel}"));
            }
        }
        if let Some(ext) = p.extension().and_then(|e| e.to_str()) {
            let lower = ext.to_ascii_lowercase();
            if RISKY_EXTENSIONS.contains(&lower.as_str()) {
                risky.push(rel.clone());
            }
        }
    }
    if risky.is_empty() {
        Ok(None)
    } else {
        Ok(Some(format!(
            "Contains {} executable/script file(s) — inspect before running",
            risky.len()
        )))
    }
}

/// Verifies no symlinks inside `target_dir` escape `base_dir`.
pub fn verify_no_symlink_escape(base_dir: &Path, target: &Path) -> Result<(), String> {
    let canon_base = fs::canonicalize(base_dir).unwrap_or_else(|_| base_dir.to_path_buf());
    if !target.exists() {
        return Ok(());
    }
    let meta = fs::symlink_metadata(target).map_err(|e| e.to_string())?;
    if meta.file_type().is_symlink() {
        let resolved = fs::canonicalize(target).map_err(|e| e.to_string())?;
        if !resolved.starts_with(&canon_base) {
            let _ = fs::remove_file(target);
            return Err(format!(
                "Removed unsafe symlink escaping download directory: {}",
                target.display()
            ));
        }
    } else if meta.is_dir() {
        if let Ok(entries) = fs::read_dir(target) {
            for e in entries.flatten() {
                verify_no_symlink_escape(&canon_base, &e.path())?;
            }
        }
    }
    Ok(())
}

pub fn build_security_badges(cfg: &DownloadConfig) -> Vec<String> {
    let mut badges = Vec::new();
    if cfg.torrent_outbound_only {
        badges.push("Outbound-only".to_string());
    }
    if !cfg.torrent_vpn_interface.is_empty() {
        badges.push(format!("VPN: {}", cfg.torrent_vpn_interface));
    }
    if !cfg.torrent_socks5_proxy.is_empty() {
        badges.push("SOCKS5".to_string());
    }
    if cfg.torrent_stop_seeding {
        badges.push("No-Seed".to_string());
    }
    badges
}

fn build_session_options(cfg: &DownloadConfig, blocklist_url: Option<String>) -> SessionOptions {
    let mut opts = SessionOptions {
        // Hardening: disable Local Service Discovery multicast (zero LAN leak)
        disable_local_service_discovery: true,
        // Respect outbound-only setting (listen: None disables incoming ports & UPnP)
        listen: if cfg.torrent_outbound_only {
            None
        } else {
            Some(ListenerOptions::default())
        },
        // Hardening: kernel-level SO_BINDTODEVICE if VPN interface is set
        bind_device_name: if cfg.torrent_vpn_interface.is_empty() {
            None
        } else {
            Some(cfg.torrent_vpn_interface.clone())
        },
        // DHT enabled by default so trackerless magnets resolve peers
        dht: if cfg.torrent_enable_dht {
            Some(Default::default())
        } else {
            None
        },
        blocklist_url,
        // Upload & Download rate caps
        ratelimits: LimitsConfig {
            upload_bps: NonZeroU32::new(
                (cfg.torrent_upload_limit_kbps.saturating_mul(1024)).min(u32::MAX as u64) as u32,
            ),
            download_bps: NonZeroU32::new(
                (cfg.speed_limit_kbps.saturating_mul(1024)).min(u32::MAX as u64) as u32,
            ),
        },
        ..Default::default()
    };

    if !cfg.torrent_socks5_proxy.is_empty() {
        opts.connect = Some(ConnectionOptions {
            proxy_url: Some(cfg.torrent_socks5_proxy.clone()),
            enable_tcp: true,
            peer_opts: None,
        });
    }
    opts
}

fn ensure_private_blocklist_file() -> Option<String> {
    let path = store::config_dir().join("private_blocklist.p2p");
    let content = "\
Loopback:127.0.0.0-127.255.255.255
RFC1918-10:10.0.0.0-10.255.255.255
RFC1918-172:172.16.0.0-172.31.255.255
RFC1918-192:192.168.0.0-192.168.255.255
LinkLocal:169.254.0.0-169.254.255.255
";
    if let Some(parent) = path.parent() {
        let _ = fs::create_dir_all(parent);
    }
    if fs::write(&path, content).is_ok() {
        Some(format!("file://{}", path.to_string_lossy()))
    } else {
        None
    }
}

pub struct ActiveTorrent {
    pub rqbit_id: usize,
    pub handle: ManagedTorrentHandle,
    pub audited: bool,
}

pub struct TorrentManager {
    session: AsyncMutex<Option<Arc<Session>>>,
    session_fingerprint: Mutex<String>,
    handles: Arc<Mutex<HashMap<String, ActiveTorrent>>>,
    poller: Mutex<Option<tokio::task::JoinHandle<()>>>,
}

impl TorrentManager {
    pub fn new() -> Arc<Self> {
        Arc::new(Self {
            session: AsyncMutex::new(None),
            session_fingerprint: Mutex::new(String::new()),
            handles: Arc::new(Mutex::new(HashMap::new())),
            poller: Mutex::new(None),
        })
    }

    fn fingerprint(cfg: &DownloadConfig) -> String {
        format!(
            "{}|{}|{}|{}|{}|{}|{}",
            cfg.download_dir,
            cfg.torrent_outbound_only,
            cfg.torrent_vpn_interface,
            cfg.torrent_socks5_proxy,
            cfg.torrent_enable_dht,
            cfg.torrent_upload_limit_kbps,
            cfg.speed_limit_kbps
        )
    }

    pub async fn ensure_session(&self, cfg: &DownloadConfig) -> Result<Arc<Session>, String> {
        if !cfg.torrent_vpn_interface.is_empty() && !is_interface_up(&cfg.torrent_vpn_interface) {
            return Err(format!(
                "VPN Kill-Switch active: interface '{}' is down",
                cfg.torrent_vpn_interface
            ));
        }

        let fp = Self::fingerprint(cfg);
        let mut guard = self.session.lock().await;
        let same_fp = self
            .session_fingerprint
            .lock()
            .map(|g| *g == fp)
            .unwrap_or(false);
        if let Some(sess) = guard.as_ref() {
            if same_fp {
                return Ok(Arc::clone(sess));
            }
        }

        // Tear down stale session if security settings changed
        if let Some(old) = guard.take() {
            old.stop().await;
            self.handles.lock().unwrap().clear();
        }

        let out_dir = PathBuf::from(&cfg.download_dir);
        fs::create_dir_all(&out_dir).map_err(|e| format!("Cannot create download dir: {e}"))?;

        let opts = build_session_options(cfg, ensure_private_blocklist_file());

        // If blocklist file:// is rejected by a version, retry cleanly without blocklist_url
        let sess = match Session::new_with_opts(out_dir.clone(), opts).await {
            Ok(s) => s,
            Err(_) => Session::new_with_opts(out_dir, build_session_options(cfg, None))
                .await
                .map_err(|e| format!("Failed to start torrent engine: {e}"))?,
        };

        *self.session_fingerprint.lock().unwrap() = fp;
        *guard = Some(Arc::clone(&sess));
        Ok(sess)
    }

    pub async fn add_torrent(
        &self,
        item_id: &str,
        input: &str,
        cfg: &DownloadConfig,
        overwrite: bool,
    ) -> Result<(usize, ManagedTorrentHandle, String, Option<String>), String> {
        let sess = self.ensure_session(cfg).await?;
        let trimmed = input.trim();

        let add_req = match classify_torrent_source(trimmed) {
            TorrentSourceKind::Url => AddTorrent::from_url(trimmed),
            TorrentSourceKind::LocalFile => {
                let expanded = store::expand_tilde(trimmed);
                let bytes = fs::read(&expanded)
                    .map_err(|e| format!("Cannot read .torrent file '{expanded}': {e}"))?;
                AddTorrent::from_bytes(bytes)
            }
        };

        // Resolve metadata first with list_only so path traversal, executables, and disk space
        // are audited BEFORE creating files on disk or connecting for piece transfers.
        let list_resp = sess
            .add_torrent(
                add_req,
                Some(AddTorrentOptions {
                    list_only: true,
                    paused: true,
                    output_folder: Some(cfg.download_dir.clone()),
                    ..Default::default()
                }),
            )
            .await
            .map_err(|e| format!("Failed to inspect torrent metadata: {e}"))?;

        let list = match list_resp {
            librqbit::AddTorrentResponse::ListOnly(l) => l,
            librqbit::AddTorrentResponse::Added(id, h)
            | librqbit::AddTorrentResponse::AlreadyManaged(id, h) => {
                let _ = sess.pause(&h).await;
                return Err(format!("Unexpected non-list response for torrent {id}"));
            }
        };

        let mut files = Vec::new();
        let mut total_bytes = 0u64;
        for fd in list.info.iter_file_details() {
            files.push(fd.filename.to_pathbuf().to_string_lossy().to_string());
            total_bytes = total_bytes.saturating_add(fd.len);
        }
        let security_warning = audit_torrent_filenames(&files)?;

        let base_dir = PathBuf::from(&cfg.download_dir);
        let already_on_disk: u64 = if overwrite {
            files
                .iter()
                .filter_map(|rel| fs::metadata(base_dir.join(rel)).ok())
                .map(|m| m.len())
                .sum()
        } else {
            0
        };
        store::check_disk_space(&base_dir, total_bytes.saturating_sub(already_on_disk))?;

        let initial_peers = if list.seen_peers.is_empty() {
            None
        } else {
            Some(list.seen_peers)
        };
        let resp = sess
            .add_torrent(
                AddTorrent::from_bytes(list.torrent_bytes),
                Some(AddTorrentOptions {
                    paused: true,
                    overwrite,
                    output_folder: Some(cfg.download_dir.clone()),
                    initial_peers,
                    ..Default::default()
                }),
            )
            .await
            .map_err(|e| format!("Failed to add torrent: {e}"))?;

        let (rqbit_id, handle) = match resp {
            librqbit::AddTorrentResponse::Added(id, h)
            | librqbit::AddTorrentResponse::AlreadyManaged(id, h) => (id, h),
            librqbit::AddTorrentResponse::ListOnly(_) => {
                return Err("Unexpected list-only response".to_string());
            }
        };

        let info_hash = handle.info_hash().as_string();
        self.handles.lock().unwrap().insert(
            item_id.to_string(),
            ActiveTorrent {
                rqbit_id,
                handle: handle.clone(),
                audited: false,
            },
        );
        Ok((rqbit_id, handle, info_hash, security_warning))
    }

    pub async fn unpause(&self, item_id: &str) -> Result<(), String> {
        let handle = self
            .handles
            .lock()
            .unwrap()
            .get(item_id)
            .map(|a| a.handle.clone());
        if let (Some(h), Some(sess)) = (handle, self.session.lock().await.clone()) {
            sess.unpause(&h)
                .await
                .map_err(|e| format!("Failed to start torrent: {e}"))?;
        }
        Ok(())
    }

    pub async fn pause(&self, item_id: &str) {
        let handle = self
            .handles
            .lock()
            .unwrap()
            .get(item_id)
            .map(|a| a.handle.clone());
        if let (Some(h), Some(sess)) = (handle, self.session.lock().await.clone()) {
            let _ = sess.pause(&h).await;
        }
    }

    pub async fn resume(&self, item_id: &str, url: &str, cfg: &DownloadConfig) -> Result<(), String> {
        if !cfg.torrent_vpn_interface.is_empty() && !is_interface_up(&cfg.torrent_vpn_interface) {
            return Err(format!(
                "VPN Kill-Switch active: interface '{}' is down",
                cfg.torrent_vpn_interface
            ));
        }
        let handle = self
            .handles
            .lock()
            .unwrap()
            .get(item_id)
            .map(|a| a.handle.clone());
        if let (Some(h), Some(sess)) = (handle, self.session.lock().await.clone()) {
            sess.unpause(&h)
                .await
                .map_err(|e| format!("Failed to resume torrent: {e}"))?;
            Ok(())
        } else {
            self.add_torrent(item_id, url, cfg, true).await?;
            self.unpause(item_id).await
        }
    }

    pub async fn remove(&self, item_id: &str, delete_files: bool) {
        let active = self.handles.lock().unwrap().remove(item_id);
        if let (Some(a), Some(sess)) = (active, self.session.lock().await.clone()) {
            let _ = sess
                .delete(TorrentIdOrHash::Id(a.rqbit_id), delete_files)
                .await;
        }
    }

    pub async fn pause_all(&self) {
        let handles: Vec<ManagedTorrentHandle> = self
            .handles
            .lock()
            .unwrap()
            .values()
            .map(|a| a.handle.clone())
            .collect();
        if let Some(sess) = self.session.lock().await.clone() {
            for h in handles {
                let _ = sess.pause(&h).await;
            }
        }
    }

    pub async fn shutdown(&self) {
        if let Some(h) = self.poller.lock().unwrap().take() {
            h.abort();
        }
        self.pause_all().await;
        if let Some(sess) = self.session.lock().await.take() {
            let _ = tokio::time::timeout(Duration::from_secs(3), sess.stop()).await;
        }
        self.handles.lock().unwrap().clear();
    }

    /// Background poller: updates live torrent stats, enforces Anti-Seeding on completion,
    /// audits filenames/symlinks, and enforces VPN Kill-Switch every 500ms.
    pub fn spawn_poller(
        self: &Arc<Self>,
        config: Arc<Mutex<DownloadConfig>>,
        items: Arc<Mutex<Vec<DownloadItem>>>,
        managed_paths: Arc<Mutex<HashSet<PathBuf>>>,
        on_progress: Arc<dyn Fn() + Send + Sync>,
        on_complete: Arc<dyn Fn(DownloadItem) + Send + Sync>,
    ) {
        let mgr = Arc::clone(self);
        let jh = tokio::spawn(async move {
            let mut interval = tokio::time::interval(Duration::from_millis(500));
            loop {
                interval.tick().await;
                let active_ids: Vec<(String, ManagedTorrentHandle, bool)> = {
                    let guard = mgr.handles.lock().unwrap();
                    if guard.is_empty() {
                        continue;
                    }
                    guard
                        .iter()
                        .map(|(id, a)| (id.clone(), a.handle.clone(), a.audited))
                        .collect()
                };

                let cfg = config.lock().unwrap().clone();

                // 1. VPN Kill-Switch check
                if !cfg.torrent_vpn_interface.is_empty() && !is_interface_up(&cfg.torrent_vpn_interface) {
                    mgr.pause_all().await;
                    let warn_msg = format!(
                        "VPN Kill-Switch paused downloads: interface '{}' is down",
                        cfg.torrent_vpn_interface
                    );
                    let mut changed = false;
                    {
                        let mut list = items.lock().unwrap();
                        for it in list.iter_mut() {
                            if it.kind == "torrent"
                                && matches!(it.status, DownloadStatus::Downloading | DownloadStatus::Queued)
                            {
                                it.status = DownloadStatus::Paused;
                                it.speed_bps = 0;
                                it.upload_bps = 0;
                                it.peers_connected = 0;
                                it.security_warning = Some(warn_msg.clone());
                                changed = true;
                            }
                        }
                    }
                    if changed {
                        let snap = items.lock().unwrap().clone();
                        let _ = store::save_history(&snap);
                        on_progress();
                    }
                    continue;
                }

                // 2. Poll each active torrent handle
                let mut any_changed = false;
                let mut newly_completed: Vec<(String, DownloadItem)> = Vec::new();
                let mut newly_audited: Vec<String> = Vec::new();
                let mut unsafe_to_remove: Vec<(String, String)> = Vec::new();

                for (id, handle, already_audited) in active_ids {
                    let st = handle.stats();
                    let name_opt = handle.name();

                    // Audit filenames once metadata arrives
                    let mut audit_warn: Option<String> = None;
                    if !already_audited {
                        let meta_files: Option<Vec<String>> = handle
                            .with_metadata(|m| {
                                m.file_infos
                                    .iter()
                                    .map(|f| f.relative_filename.to_string_lossy().to_string())
                                    .collect()
                            })
                            .ok();
                        if let Some(files) = meta_files {
                            newly_audited.push(id.clone());
                            // Register paths in managed_paths so inotify watcher ignores them
                            let base_dir = PathBuf::from(&cfg.download_dir);
                            let remaining_needed = st.total_bytes.saturating_sub(st.progress_bytes);
                            if let Err(space_err) = store::check_disk_space(&base_dir, remaining_needed) {
                                unsafe_to_remove.push((id.clone(), space_err));
                                continue;
                            }
                            if let Ok(mut mp) = managed_paths.lock() {
                                if let Some(ref n) = name_opt {
                                    mp.insert(base_dir.join(n));
                                }
                                for f in &files {
                                    mp.insert(base_dir.join(f));
                                }
                            }
                            match audit_torrent_filenames(&files) {
                                Ok(w) => audit_warn = w,
                                Err(err) => {
                                    unsafe_to_remove.push((id.clone(), err));
                                    continue;
                                }
                            }
                        }
                    }

                    let (dl_bps, up_bps, peers_live, peers_seen) = match &st.live {
                        Some(live) => (
                            live.download_speed.as_bytes(),
                            live.upload_speed.as_bytes(),
                            live.snapshot.peer_stats.live as usize,
                            live.snapshot.peer_stats.seen as usize,
                        ),
                        None => (0, 0, 0, 0),
                    };
                    let eta_secs = if st.total_bytes > st.progress_bytes && dl_bps > 0 {
                        Some((st.total_bytes - st.progress_bytes) / dl_bps)
                    } else {
                        None
                    };

                    let mut list = items.lock().unwrap();
                    if let Some(it) = list.iter_mut().find(|x| x.id == id) {
                        if let Some(n) = name_opt {
                            if !n.is_empty() && it.filename != n {
                                it.filename = n.clone();
                                it.path = PathBuf::from(&cfg.download_dir)
                                    .join(&n)
                                    .to_string_lossy()
                                    .to_string();
                            }
                        }
                        if st.total_bytes > 0 {
                            it.total_bytes = Some(st.total_bytes);
                        }
                        it.downloaded_bytes = st.progress_bytes;
                        it.speed_bps = dl_bps;
                        it.upload_bps = up_bps;
                        it.peers_connected = peers_live;
                        it.peers_seen = peers_seen;
                        it.eta_seconds = eta_secs;
                        if let Some(w) = audit_warn {
                            it.security_warning = Some(w);
                        }
                        if let Some(err) = st.error {
                            it.status = DownloadStatus::Failed;
                            it.error = Some(err);
                            it.speed_bps = 0;
                            it.upload_bps = 0;
                        } else if st.finished && it.status != DownloadStatus::Completed {
                            // Verify no symlink escape on disk
                            let base_dir = PathBuf::from(&cfg.download_dir);
                            if let Err(sym_err) = verify_no_symlink_escape(&base_dir, Path::new(&it.path)) {
                                it.security_warning = Some(sym_err);
                            }
                            it.status = DownloadStatus::Completed;
                            it.completed_at = Some(store::now_ms());
                            it.speed_bps = 0;
                            it.upload_bps = 0;
                            it.peers_connected = 0;
                            it.eta_seconds = None;
                            newly_completed.push((id.clone(), it.clone()));
                        }
                        any_changed = true;
                    }
                }

                // Mark audited handles
                if !newly_audited.is_empty() {
                    let mut guard = mgr.handles.lock().unwrap();
                    for id in newly_audited {
                        if let Some(a) = guard.get_mut(&id) {
                            a.audited = true;
                        }
                    }
                }

                // Kill & fail any torrent caught attempting path traversal
                for (bad_id, err) in unsafe_to_remove {
                    mgr.remove(&bad_id, true).await;
                    let mut list = items.lock().unwrap();
                    if let Some(it) = list.iter_mut().find(|x| x.id == bad_id) {
                        it.status = DownloadStatus::Failed;
                        it.error = Some(err.clone());
                        it.security_warning = Some(err);
                        it.speed_bps = 0;
                        it.upload_bps = 0;
                    }
                    any_changed = true;
                }

                // 3. Anti-Seeding Gate: immediately stop seeding completed torrents when enabled
                for (done_id, done_item) in newly_completed {
                    if cfg.torrent_stop_seeding {
                        mgr.pause(&done_id).await;
                        mgr.handles.lock().unwrap().remove(&done_id);
                    }
                    let snap = items.lock().unwrap().clone();
                    let _ = store::save_history(&snap);
                    on_complete(done_item);
                }

                if any_changed {
                    on_progress();
                }
            }
        });
        *self.poller.lock().unwrap() = Some(jh);
    }
}

pub fn make_initial_torrent_item(id: String, input: String, cfg: &DownloadConfig) -> DownloadItem {
    let label = if input.to_ascii_lowercase().starts_with("magnet:") {
        extract_magnet_dn(&input).unwrap_or_else(|| "Resolving torrent metadata...".to_string())
    } else {
        let trimmed = input.trim();
        let cleaned = if is_remote_url(trimmed) {
            trimmed
                .split('#')
                .next()
                .unwrap_or(trimmed)
                .split('?')
                .next()
                .unwrap_or(trimmed)
        } else {
            trimmed
        };
        Path::new(cleaned)
            .file_stem()
            .and_then(|s| s.to_str())
            .unwrap_or("torrent")
            .to_string()
    };
    DownloadItem {
        id,
        kind: "torrent".to_string(),
        url: input,
        filename: label.clone(),
        path: PathBuf::from(&cfg.download_dir)
            .join(&label)
            .to_string_lossy()
            .to_string(),
        total_bytes: None,
        downloaded_bytes: 0,
        speed_bps: 0,
        eta_seconds: None,
        status: DownloadStatus::Downloading,
        source: DownloadSource::Managed,
        source_hint: "BitTorrent".to_string(),
        supports_range: false,
        etag: None,
        error: None,
        active_connections: 0,
        max_connections: 0,
        sections: Vec::new(),
        info_hash: None,
        peers_connected: 0,
        peers_seen: 0,
        upload_bps: 0,
        security_warning: None,
        security_badges: build_security_badges(cfg),
        created_at: store::now_ms(),
        completed_at: None,
    }
}

fn extract_magnet_dn(uri: &str) -> Option<String> {
    let query = uri.split_once('?')?.1;
    for part in query.split('&') {
        if let Some(val) = part.strip_prefix("dn=") {
            if !val.is_empty() {
                return Some(val.replace('+', " "));
            }
        }
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn recognizes_magnet_and_torrent_inputs() {
        assert!(is_torrent_input(
            "magnet:?xt=urn:btih:750A4C139AE8A0C130FA750010A625C05CF4430E"
        ));
        assert!(is_torrent_input("/tmp/ubuntu-24.04.torrent"));
        assert!(is_torrent_input(
            "https://example.com/ubuntu-24.04.torrent?token=abc"
        ));
        assert!(!is_torrent_input("https://example.com/archive.tar.gz"));
    }

    #[test]
    fn classifies_remote_torrent_urls_as_url() {
        assert_eq!(
            classify_torrent_source("https://example.com/file.torrent"),
            TorrentSourceKind::Url
        );
        assert_eq!(
            classify_torrent_source("HTTP://example.com/file.torrent?dl=1"),
            TorrentSourceKind::Url
        );
        assert_eq!(
            classify_torrent_source("magnet:?xt=urn:btih:750A4C139AE8A0C130FA750010A625C05CF4430E"),
            TorrentSourceKind::Url
        );
        assert_eq!(
            classify_torrent_source("/tmp/ubuntu-24.04.torrent"),
            TorrentSourceKind::LocalFile
        );
        assert_eq!(
            classify_torrent_source("~/Downloads/ubuntu-24.04.torrent"),
            TorrentSourceKind::LocalFile
        );
    }

    #[test]
    fn session_options_respect_torrent_outbound_only() {
        let mut cfg = DownloadConfig::default();
        cfg.torrent_outbound_only = true;
        assert!(build_session_options(&cfg, None).listen.is_none());

        cfg.torrent_outbound_only = false;
        assert!(build_session_options(&cfg, None).listen.is_some());
    }

    #[test]
    fn audits_path_traversal_and_executables() {
        assert!(audit_torrent_filenames(&["../../etc/passwd".into()]).is_err());
        assert!(audit_torrent_filenames(&["/etc/shadow".into()]).is_err());
        let warn = audit_torrent_filenames(&["readme.txt".into(), "install.sh".into()]).unwrap();
        assert!(warn.is_some());
        let clean = audit_torrent_filenames(&["movie.mkv".into(), "subs.srt".into()]).unwrap();
        assert!(clean.is_none());
    }

    #[test]
    fn vpn_interface_killswitch_detects_missing_iface() {
        assert!(!is_interface_up("wg_nonexistent_999"));
        assert!(!is_interface_up("../etc/passwd"));
    }
}
