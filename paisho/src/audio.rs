use std::fs;
use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::thread;
use std::time::Duration;

const ALERT_WAV_BYTES: &[u8] = include_bytes!("../blackspace/alert-9note.wav");

struct SpeakerSink {
    name: String,
    speaker_port: String,
    orig_port: String,
    orig_mute: String,
    orig_vol: String,
}

struct SinkRestoreGuard {
    sink: String,
    speaker_port: String,
    orig_port: String,
    orig_mute: String,
    orig_vol: String,
}

impl Drop for SinkRestoreGuard {
    fn drop(&mut self) {
        if !self.orig_vol.is_empty() {
            let _ = Command::new("pactl")
                .args(["set-sink-volume", &self.sink, &self.orig_vol])
                .status();
        }
        if !self.orig_mute.is_empty() {
            let mute_val = if self.orig_mute == "yes" { "1" } else { "0" };
            let _ = Command::new("pactl")
                .args(["set-sink-mute", &self.sink, mute_val])
                .status();
        }
        if !self.orig_port.is_empty() && self.orig_port != self.speaker_port {
            let _ = Command::new("pactl")
                .args(["set-sink-port", &self.sink, &self.orig_port])
                .status();
        }
    }
}

fn extract_first_pct(line: &str) -> String {
    for token in line.split_whitespace() {
        let trimmed = token.trim_end_matches(',');
        if let Some(num) = trimmed.strip_suffix('%') {
            if !num.is_empty() && num.chars().all(|c| c.is_ascii_digit()) {
                return trimmed.to_string();
            }
        }
    }
    String::new()
}

fn find_speaker_sink() -> Option<SpeakerSink> {
    let output = Command::new("pactl").args(["list", "sinks"]).output().ok()?;
    if !output.status.success() {
        return None;
    }
    let text = String::from_utf8_lossy(&output.stdout);

    let mut chosen: Option<SpeakerSink> = None;
    let mut cur_sink = String::new();
    let mut cur_mute = String::new();
    let mut cur_vol = String::new();
    let mut cur_speaker = String::new();
    let mut in_ports = false;

    for line in text.lines() {
        if line.starts_with("Sink #") {
            cur_sink.clear();
            cur_mute.clear();
            cur_vol.clear();
            cur_speaker.clear();
            in_ports = false;
        } else if let Some(rest) = line.strip_prefix("\tName: ") {
            cur_sink = rest.trim().to_string();
        } else if let Some(rest) = line.strip_prefix("\tMute: ") {
            cur_mute = rest.trim().to_string();
        } else if let Some(rest) = line.strip_prefix("\tVolume: ") {
            cur_vol = extract_first_pct(rest);
        } else if line == "\tPorts:" {
            in_ports = true;
        } else if let Some(rest) = line.strip_prefix("\tActive Port: ") {
            in_ports = false;
            let active = rest.trim().to_string();
            if !cur_sink.is_empty() && !cur_speaker.is_empty() {
                let is_pci = cur_sink.starts_with("alsa_output.pci-");
                if chosen.is_none() || is_pci {
                    chosen = Some(SpeakerSink {
                        name: cur_sink.clone(),
                        speaker_port: cur_speaker.clone(),
                        orig_port: active,
                        orig_mute: cur_mute.clone(),
                        orig_vol: cur_vol.clone(),
                    });
                    if is_pci {
                        break;
                    }
                }
            }
        } else if line.starts_with('\t') {
            if in_ports {
                let port_line = line.trim_start_matches('\t');
                if let Some((port_name, _)) = port_line.split_once(':') {
                    let port_name = port_name.trim();
                    if port_name == "analog-output-speaker"
                        || (cur_speaker.is_empty() && port_name.contains("speaker"))
                    {
                        cur_speaker = port_name.to_string();
                    }
                }
            }
        } else {
            in_ports = false;
        }
    }

    chosen
}

fn play_wav_default(wav_path: &Path) {
    if Command::new("pw-play").arg(wav_path).status().is_ok() {
        return;
    }
    if Command::new("paplay").arg(wav_path).status().is_ok() {
        return;
    }
    let _ = Command::new("aplay").arg("-q").arg(wav_path).status();
}

fn play_wav_on_speaker(wav_path: &Path) {
    let Some(target) = find_speaker_sink() else {
        play_wav_default(wav_path);
        return;
    };

    let _guard = SinkRestoreGuard {
        sink: target.name.clone(),
        speaker_port: target.speaker_port.clone(),
        orig_port: target.orig_port.clone(),
        orig_mute: target.orig_mute.clone(),
        orig_vol: target.orig_vol.clone(),
    };

    if target.orig_port != target.speaker_port {
        let _ = Command::new("pactl")
            .args(["set-sink-port", &target.name, &target.speaker_port])
            .status();
        thread::sleep(Duration::from_millis(80));
    }

    if target.orig_mute == "yes" {
        let _ = Command::new("pactl")
            .args(["set-sink-mute", &target.name, "0"])
            .status();
    }

    if let Ok(vol_num) = target.orig_vol.trim_end_matches('%').parse::<u32>() {
        if vol_num < 50 {
            let _ = Command::new("pactl")
                .args(["set-sink-volume", &target.name, "60%"])
                .status();
        }
    }

    if Command::new("pw-play")
        .args(["--target", &target.name])
        .arg(wav_path)
        .status()
        .is_ok()
    {
        return;
    }

    if Command::new("paplay")
        .args(["-d", &target.name])
        .arg(wav_path)
        .status()
        .is_ok()
    {
        return;
    }

    play_wav_default(wav_path);
}

fn write_temp_wav(cache_dir: &Path) -> Option<PathBuf> {
    let _ = fs::create_dir_all(cache_dir);
    let wav_path = cache_dir.join("alert-9note.wav");
    fs::write(&wav_path, ALERT_WAV_BYTES).ok()?;
    Some(wav_path)
}

pub fn silence_all_audio() {
    if let Some(uid) = fs::metadata("/proc/self").ok().map(|m| m.uid()) {
        let uid_str = uid.to_string();
        for proc_name in ["pw-play", "paplay", "aplay"] {
            let _ = Command::new("pkill")
                .args(["-9", "-u", &uid_str, "-x", proc_name])
                .status();
        }
    }

    // ponytail: destroys active PipeWire stream nodes directly instead of muting; add process-level kill if apps auto-recreate streams.
    if let Ok(output) = Command::new("pactl").args(["list", "sink-inputs"]).output() {
        if output.status.success() {
            let text = String::from_utf8_lossy(&output.stdout);
            for line in text.lines() {
                if let Some(rest) = line.trim().strip_prefix("object.id = ") {
                    let id = rest.trim().trim_matches('"');
                    if !id.is_empty() && id.chars().all(|c| c.is_ascii_digit()) {
                        let _ = Command::new("pw-cli").args(["destroy", id]).status();
                    }
                }
            }
        }
    }
}

pub fn play_speaker_alert_blocking(cache_dir: &Path) {
    if let Some(wav_path) = write_temp_wav(cache_dir) {
        play_wav_on_speaker(&wav_path);
    }
}

pub fn enter_blackspace_audio_async(cache_dir: &Path) {
    let dir = cache_dir.to_path_buf();
    thread::spawn(move || {
        silence_all_audio();
        play_speaker_alert_blocking(&dir);
    });
}
