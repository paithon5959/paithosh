use std::env;
use std::fs;
use std::io;
use std::path::{Path, PathBuf};

use chrono::Utc;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum DownloadStatus {
    Queued,
    Downloading,
    Paused,
    Completed,
    Failed,
    Cancelled,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum DownloadSource {
    Managed,
    External,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SectionState {
    pub id: usize,
    pub start: u64,
    pub current: u64,
    pub end: u64,
    pub done: bool,
}

impl SectionState {
    pub fn remaining(&self) -> u64 {
        if self.done || self.current > self.end {
            0
        } else {
            (self.end - self.current) + 1
        }
    }

    pub fn downloaded(&self) -> u64 {
        self.current.saturating_sub(self.start)
    }
}

fn default_kind_http() -> String {
    "http".to_string()
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DownloadItem {
    pub id: String,
    #[serde(default = "default_kind_http")]
    pub kind: String, // "http" | "torrent"
    pub url: String,
    pub filename: String,
    pub path: String,
    pub total_bytes: Option<u64>,
    pub downloaded_bytes: u64,
    pub speed_bps: u64,
    pub eta_seconds: Option<u64>,
    pub status: DownloadStatus,
    pub source: DownloadSource,
    #[serde(default)]
    pub source_hint: String,
    #[serde(default)]
    pub supports_range: bool,
    #[serde(default)]
    pub etag: Option<String>,
    #[serde(default)]
    pub error: Option<String>,
    #[serde(default)]
    pub active_connections: usize,
    #[serde(default)]
    pub max_connections: usize,
    #[serde(default)]
    pub sections: Vec<SectionState>,
    #[serde(default)]
    pub info_hash: Option<String>,
    #[serde(default)]
    pub peers_connected: usize,
    #[serde(default)]
    pub peers_seen: usize,
    #[serde(default)]
    pub upload_bps: u64,
    #[serde(default)]
    pub security_warning: Option<String>,
    #[serde(default)]
    pub security_badges: Vec<String>,
    pub created_at: i64,
    #[serde(default)]
    pub completed_at: Option<i64>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DownloadConfig {
    #[serde(default = "default_preset")]
    pub preset: String,
    #[serde(default = "default_max_connections")]
    pub max_connections: usize,
    #[serde(default = "default_max_concurrent")]
    pub max_concurrent: usize,
    #[serde(default = "default_min_split_bytes")]
    pub min_split_bytes: u64,
    #[serde(default)]
    pub speed_limit_kbps: u64,
    #[serde(default = "default_download_dir")]
    pub download_dir: String,
    #[serde(default = "default_watch_dirs")]
    pub watch_dirs: Vec<String>,
    #[serde(default = "default_true")]
    pub track_external: bool,
    #[serde(default = "default_true")]
    pub clipboard_monitor: bool,
    #[serde(default = "default_true")]
    pub notify_on_complete: bool,
    // High-security Torrent settings
    #[serde(default = "default_true")]
    pub torrent_outbound_only: bool,
    #[serde(default = "default_true")]
    pub torrent_stop_seeding: bool,
    #[serde(default = "default_torrent_upload_kbps")]
    pub torrent_upload_limit_kbps: u64,
    #[serde(default)]
    pub torrent_vpn_interface: String,
    #[serde(default)]
    pub torrent_socks5_proxy: String,
    #[serde(default = "default_true")]
    pub torrent_enable_dht: bool,
}

fn default_preset() -> String {
    "balanced".to_string()
}

fn default_max_connections() -> usize {
    8
}

fn default_max_concurrent() -> usize {
    3
}

fn default_min_split_bytes() -> u64 {
    1024 * 1024 // 1 MiB
}

fn default_torrent_upload_kbps() -> u64 {
    128
}

fn default_true() -> bool {
    true
}

pub fn home_dir() -> PathBuf {
    env::var_os("HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("/tmp"))
}

pub fn config_dir() -> PathBuf {
    let base = env::var_os("XDG_CONFIG_HOME")
        .filter(|v| !v.is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| home_dir().join(".config"));
    base.join("paithosh").join("appconfig").join("downloads")
}

pub fn default_download_dir() -> String {
    if let Ok(xdg) = env::var("XDG_DOWNLOAD_DIR") {
        let trimmed = xdg.trim();
        if !trimmed.is_empty() {
            return trimmed.to_string();
        }
    }
    home_dir().join("Downloads").to_string_lossy().to_string()
}

fn default_watch_dirs() -> Vec<String> {
    vec![default_download_dir()]
}

impl Default for DownloadConfig {
    fn default() -> Self {
        Self {
            preset: default_preset(),
            max_connections: default_max_connections(),
            max_concurrent: default_max_concurrent(),
            min_split_bytes: default_min_split_bytes(),
            speed_limit_kbps: 0,
            download_dir: default_download_dir(),
            watch_dirs: default_watch_dirs(),
            track_external: true,
            clipboard_monitor: true,
            notify_on_complete: true,
            torrent_outbound_only: true,
            torrent_stop_seeding: true,
            torrent_upload_limit_kbps: default_torrent_upload_kbps(),
            torrent_vpn_interface: String::new(),
            torrent_socks5_proxy: String::new(),
            torrent_enable_dht: true,
        }
    }
}

impl DownloadConfig {
    pub fn sanitize(&mut self) {
        self.max_connections = self.max_connections.clamp(1, 16);
        self.max_concurrent = self.max_concurrent.clamp(1, 8);
        self.min_split_bytes = self.min_split_bytes.clamp(256 * 1024, 16 * 1024 * 1024);
        self.torrent_vpn_interface = self.torrent_vpn_interface.trim().to_string();
        self.torrent_socks5_proxy = self.torrent_socks5_proxy.trim().to_string();
        if self.download_dir.trim().is_empty() {
            self.download_dir = default_download_dir();
        }
        self.download_dir = expand_tilde(&self.download_dir);
        if self.watch_dirs.is_empty() {
            self.watch_dirs = vec![self.download_dir.clone()];
        } else {
            self.watch_dirs = self
                .watch_dirs
                .iter()
                .map(|d| expand_tilde(d.trim()))
                .filter(|d| !d.is_empty())
                .collect();
        }
    }
}

pub fn expand_tilde(raw: &str) -> String {
    if let Some(rest) = raw.strip_prefix("~/") {
        home_dir().join(rest).to_string_lossy().to_string()
    } else if raw == "~" {
        home_dir().to_string_lossy().to_string()
    } else {
        raw.to_string()
    }
}

pub fn now_ms() -> i64 {
    Utc::now().timestamp_millis()
}

pub fn write_atomic_json<T: Serialize>(path: &Path, value: &T) -> io::Result<()> {
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent)?;
    }
    let tmp = path.with_extension("json.tmp");
    let data = serde_json::to_vec_pretty(value)
        .map_err(|e| io::Error::new(io::ErrorKind::InvalidData, e))?;
    fs::write(&tmp, data)?;
    fs::rename(&tmp, path)?;
    Ok(())
}

pub fn load_config() -> DownloadConfig {
    let path = config_dir().join("downloads.json");
    let mut cfg = fs::read(&path)
        .ok()
        .and_then(|b| serde_json::from_slice::<DownloadConfig>(&b).ok())
        .unwrap_or_default();
    cfg.sanitize();
    cfg
}

pub fn save_config(cfg: &DownloadConfig) -> io::Result<()> {
    write_atomic_json(&config_dir().join("downloads.json"), cfg)
}

pub fn load_history() -> Vec<DownloadItem> {
    let path = config_dir().join("history.json");
    let mut items = fs::read(&path)
        .ok()
        .and_then(|b| serde_json::from_slice::<Vec<DownloadItem>>(&b).ok())
        .unwrap_or_default();
    for item in &mut items {
        if item.source == DownloadSource::Managed
            && matches!(item.status, DownloadStatus::Downloading | DownloadStatus::Queued)
        {
            item.status = DownloadStatus::Paused;
            item.speed_bps = 0;
            item.upload_bps = 0;
            item.peers_connected = 0;
            item.eta_seconds = None;
            item.active_connections = 0;
        }
    }
    items
}

pub fn save_history(items: &[DownloadItem]) -> io::Result<()> {
    write_atomic_json(&config_dir().join("history.json"), &items)
}

pub fn available_disk_space(path: &Path) -> Option<u64> {
    use std::ffi::CString;
    use std::os::unix::ffi::OsStrExt;

    let mut cur = path;
    while !cur.exists() {
        cur = cur.parent()?;
    }
    let c_path = CString::new(cur.as_os_str().as_bytes()).ok()?;
    let mut st: libc::statvfs = unsafe { std::mem::zeroed() };
    let rc = unsafe { libc::statvfs(c_path.as_ptr(), &mut st) };
    if rc != 0 {
        return None;
    }
    Some((st.f_bavail as u64).saturating_mul(st.f_frsize as u64))
}

pub fn format_bytes_human(bytes: u64) -> String {
    const UNITS: &[&str] = &["B", "KB", "MB", "GB", "TB"];
    let mut v = bytes as f64;
    let mut idx = 0usize;
    while v >= 1024.0 && idx + 1 < UNITS.len() {
        v /= 1024.0;
        idx += 1;
    }
    if idx == 0 || v >= 100.0 {
        format!("{v:.0} {}", UNITS[idx])
    } else {
        format!("{v:.1} {}", UNITS[idx])
    }
}

pub fn check_disk_space(dir: &Path, required_bytes: u64) -> Result<(), String> {
    if required_bytes == 0 {
        return Ok(());
    }
    let Some(avail) = available_disk_space(dir) else {
        return Ok(());
    };
    if avail < required_bytes {
        return Err(format!(
            "Insufficient disk space: need {}, only {} available",
            format_bytes_human(required_bytes),
            format_bytes_human(avail)
        ));
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn disk_space_check_accepts_small_and_rejects_huge() {
        let tmp = std::env::temp_dir();
        assert!(available_disk_space(&tmp).unwrap_or(0) > 0);
        assert!(check_disk_space(&tmp, 1024).is_ok());
        let err = check_disk_space(&tmp, u64::MAX / 2).unwrap_err();
        assert!(err.contains("Insufficient disk space"));
    }
}
