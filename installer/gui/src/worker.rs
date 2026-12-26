use crate::state::{AuditData, ReleaseInfo};
use std::io::{BufRead, BufReader, Write};
use std::os::fd::RawFd;
use std::path::Path;
use std::process::{Command, Stdio};
use std::sync::mpsc::Sender;
use std::thread;

#[derive(Debug, Clone)]
pub enum WorkerMsg {
    AuditOk(u64, AuditData),
    AuditErr(u64, String),
    ReleaseOk(ReleaseInfo),
    ReleaseFailed,
    ApplyLine { is_stderr: bool, line: String },
    ApplyExited(i32),
}

#[derive(Debug, Clone, Copy)]
pub enum SoundCue {
    Splash,
    Step,
    Start,
    Done,
}

#[derive(Clone)]
pub struct WakeFd {
    write_fd: RawFd,
}

impl WakeFd {
    pub fn notify(&self) {
        let b = [1u8; 1];
        unsafe {
            let _ = libc::write(self.write_fd, b.as_ptr() as *const libc::c_void, 1);
        }
    }
}

pub struct WakePipe {
    pub read_fd: RawFd,
    write_fd: RawFd,
}

impl WakePipe {
    pub fn new() -> Result<Self, String> {
        let mut fds = [0i32; 2];
        let rc = unsafe { libc::pipe(fds.as_mut_ptr()) };
        if rc != 0 {
            return Err("Failed to create wakeup pipe".to_string());
        }
        unsafe {
            for fd in fds {
                let flags = libc::fcntl(fd, libc::F_GETFL);
                if flags >= 0 {
                    libc::fcntl(fd, libc::F_SETFL, flags | libc::O_NONBLOCK);
                }
                let cflags = libc::fcntl(fd, libc::F_GETFD);
                if cflags >= 0 {
                    libc::fcntl(fd, libc::F_SETFD, cflags | libc::FD_CLOEXEC);
                }
            }
        }
        Ok(Self {
            read_fd: fds[0],
            write_fd: fds[1],
        })
    }

    pub fn sender(&self) -> WakeFd {
        WakeFd {
            write_fd: self.write_fd,
        }
    }

    pub fn drain(&self) {
        let mut buf = [0u8; 64];
        loop {
            let n = unsafe { libc::read(self.read_fd, buf.as_mut_ptr() as *mut libc::c_void, buf.len()) };
            if n <= 0 {
                break;
            }
        }
    }
}

impl Drop for WakePipe {
    fn drop(&mut self) {
        unsafe {
            libc::close(self.read_fd);
            libc::close(self.write_fd);
        }
    }
}

pub fn spawn_audit(repo_root: &Path, wm: &str, generation: u64, tx: Sender<WorkerMsg>, wake: WakeFd) {
    let script = repo_root.join("installer/lib/audit.sh");
    let wm_str = wm.to_string();
    thread::spawn(move || {
        let res = Command::new("bash")
            .arg(script)
            .arg("--json")
            .arg("--wm")
            .arg(wm_str)
            .stdin(Stdio::null())
            .output();
        match res {
            Ok(out) => {
                let stdout = String::from_utf8_lossy(&out.stdout).trim().to_string();
                let stderr = String::from_utf8_lossy(&out.stderr).trim().to_string();
                let code = out.status.code().unwrap_or(-1);
                if code != 0 && stdout.is_empty() {
                    let msg = if stderr.is_empty() {
                        format!("Audit script failed (exit {code}).")
                    } else {
                        stderr
                    };
                    let _ = tx.send(WorkerMsg::AuditErr(generation, msg));
                } else if stdout.is_empty() {
                    let msg = if stderr.is_empty() {
                        "System audit produced no output.".to_string()
                    } else {
                        stderr
                    };
                    let _ = tx.send(WorkerMsg::AuditErr(generation, msg));
                } else {
                    match serde_json::from_str::<AuditData>(&stdout) {
                        Ok(data) => {
                            let _ = tx.send(WorkerMsg::AuditOk(generation, data));
                        }
                        Err(e) => {
                            let _ = tx.send(WorkerMsg::AuditErr(generation, format!("Audit parse error: {e}")));
                        }
                    }
                }
            }
            Err(e) => {
                let _ = tx.send(WorkerMsg::AuditErr(generation, format!("Failed to run audit.sh: {e}")));
            }
        }
        wake.notify();
    });
}

pub fn parse_github_release_json(raw: &str) -> Option<ReleaseInfo> {
    let val: serde_json::Value = serde_json::from_str(raw).ok()?;
    let tag = val.get("tag_name").and_then(|v| v.as_str()).unwrap_or("").trim().to_string();
    let pub_at = val.get("published_at").and_then(|v| v.as_str()).unwrap_or("");
    let date: String = pub_at.chars().take(10).collect();
    let body = val.get("body").and_then(|v| v.as_str()).unwrap_or("");

    let mut lines = Vec::new();
    for raw_ln in body.lines() {
        let mut s = raw_ln.trim();
        if s.is_empty() || s.starts_with('#') {
            continue;
        }
        for prefix in ["- ", "* ", "\u{2022} "] {
            if let Some(rest) = s.strip_prefix(prefix) {
                s = rest.trim_start();
                break;
            }
        }
        let cleaned = s.replace('`', "").replace("**", "");
        let cleaned = cleaned.trim();
        if !cleaned.is_empty() {
            lines.push(format!("\u{2022} {cleaned}"));
        }
    }

    let def = ReleaseInfo::default();
    Some(ReleaseInfo {
        version: if tag.is_empty() { def.version } else { tag },
        date,
        from_github: true,
        changelogs: if lines.is_empty() { def.changelogs } else { lines },
    })
}

pub fn spawn_release_fetch(tx: Sender<WorkerMsg>, wake: WakeFd) {
    thread::spawn(move || {
        let out = Command::new("curl")
            .args([
                "-fsSL",
                "--max-time",
                "5",
                "-H",
                "Accept: application/vnd.github+json",
                "-H",
                "User-Agent: paithosh-installer",
                "https://api.github.com/repos/paithon5959/paithosh/releases/latest",
            ])
            .stdin(Stdio::null())
            .output();
        if let Ok(o) = out
            && o.status.success()
            && let Some(info) = parse_github_release_json(&String::from_utf8_lossy(&o.stdout))
        {
            let _ = tx.send(WorkerMsg::ReleaseOk(info));
        } else {
            let _ = tx.send(WorkerMsg::ReleaseFailed);
        }
        wake.notify();
    });
}

pub fn spawn_apply(
    args: Vec<String>,
    mut sudo_password: Option<String>,
    tx: Sender<WorkerMsg>,
    wake: WakeFd,
) {
    thread::spawn(move || {
        let mut cmd = Command::new("bash");
        cmd.args(&args)
            .stdout(Stdio::piped())
            .stderr(Stdio::piped());
        if sudo_password.is_some() {
            cmd.stdin(Stdio::piped());
        } else {
            cmd.stdin(Stdio::null());
        }

        let mut child = match cmd.spawn() {
            Ok(c) => c,
            Err(e) => {
                if let Some(ref mut pw) = sudo_password {
                    unsafe {
                        pw.as_bytes_mut().fill(0);
                    }
                }
                let _ = tx.send(WorkerMsg::ApplyLine {
                    is_stderr: true,
                    line: format!("Failed to start apply.sh: {e}"),
                });
                let _ = tx.send(WorkerMsg::ApplyExited(1));
                wake.notify();
                return;
            }
        };

        if let Some(mut pw) = sudo_password.take() {
            if let Some(mut stdin) = child.stdin.take() {
                let _ = writeln!(stdin, "{pw}");
                let _ = stdin.flush();
            }
            unsafe {
                pw.as_bytes_mut().fill(0);
            }
        }

        let stdout = child.stdout.take();
        let stderr = child.stderr.take();

        let tx_out = tx.clone();
        let wake_out = wake.clone();
        let h_out = stdout.map(|s| {
            thread::spawn(move || {
                let reader = BufReader::new(s);
                for ln in reader.lines().map_while(Result::ok) {
                    let _ = tx_out.send(WorkerMsg::ApplyLine {
                        is_stderr: false,
                        line: ln,
                    });
                    wake_out.notify();
                }
            })
        });

        let tx_err = tx.clone();
        let wake_err = wake.clone();
        let h_err = stderr.map(|s| {
            thread::spawn(move || {
                let reader = BufReader::new(s);
                for ln in reader.lines().map_while(Result::ok) {
                    let _ = tx_err.send(WorkerMsg::ApplyLine {
                        is_stderr: true,
                        line: ln,
                    });
                    wake_err.notify();
                }
            })
        });

        let code = child.wait().ok().and_then(|s| s.code()).unwrap_or(1);
        if let Some(h) = h_out {
            let _ = h.join();
        }
        if let Some(h) = h_err {
            let _ = h.join();
        }
        let _ = tx.send(WorkerMsg::ApplyExited(code));
        wake.notify();
    });
}

pub fn play_sound(repo_root: &Path, cue: SoundCue) {
    let (file, vol) = match cue {
        SoundCue::Splash => ("icon-pop.wav", "0.80"),
        SoundCue::Step => ("installer-step.wav", "0.65"),
        SoundCue::Start => ("installer-start.wav", "0.85"),
        SoundCue::Done => ("installer-done.wav", "0.90"),
    };
    let path = repo_root.join("shell/assets/sounds").join(file);
    if !path.is_file() {
        return;
    }
    if let Ok(mut child) = Command::new("pw-play")
        .arg(format!("--volume={vol}"))
        .arg(path)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
    {
        thread::spawn(move || {
            let _ = child.wait();
        });
    }
}

pub fn spawn_post_install_launcher(cmd: &[String]) {
    if cmd.is_empty() {
        return;
    }
    let _ = Command::new(&cmd[0])
        .args(&cmd[1..])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn();
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::mpsc;

    #[test]
    fn parse_release_notes_cleans_markdown() {
        let json = serde_json::json!({
            "tag_name": "v2.0",
            "published_at": "2026-12-01T10:00:00Z",
            "body": "## Highlights\n- **Fast** `rust` installer\n* Second item\n"
        })
        .to_string();
        let info = parse_github_release_json(&json).unwrap();
        assert_eq!(info.version, "v2.0");
        assert_eq!(info.date, "2026-12-01");
        assert!(info.from_github);
        assert_eq!(info.changelogs, vec!["\u{2022} Fast rust installer", "\u{2022} Second item"]);
    }

    #[test]
    fn apply_worker_streams_and_handles_exit_42() {
        let pipe = WakePipe::new().unwrap();
        let (tx, rx) = mpsc::channel();
        let tmp = std::env::temp_dir().join(format!("paithosh-worker-test-{}", std::process::id()));
        std::fs::create_dir_all(&tmp).unwrap();
        let mock = tmp.join("mock_apply.sh");
        std::fs::write(
            &mock,
            "#!/usr/bin/env bash\nread -r pw\necho 'STEP|1/2|Checking'\necho 'err line' >&2\nif [ \"$pw\" = \"bad\" ]; then exit 42; fi\nexit 0\n",
        )
        .unwrap();

        spawn_apply(
            vec![mock.to_string_lossy().into_owned()],
            Some("bad".to_string()),
            tx,
            pipe.sender(),
        );

        let mut exited = None;
        let mut lines = Vec::new();
        while let Ok(msg) = rx.recv() {
            match msg {
                WorkerMsg::ApplyLine { line, .. } => lines.push(line),
                WorkerMsg::ApplyExited(c) => {
                    exited = Some(c);
                    break;
                }
                _ => {}
            }
        }
        let _ = std::fs::remove_dir_all(&tmp);
        assert_eq!(exited, Some(42));
        assert!(lines.contains(&"STEP|1/2|Checking".to_string()));
        assert!(lines.contains(&"err line".to_string()));
    }
}
