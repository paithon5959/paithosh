use crate::util;
use serde::Serialize;
use serde_json::Value;
use std::env;
use std::process::{Command, Stdio};

#[derive(Debug, Clone, Serialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct TailscalePeer {
    pub id: String,
    pub name: String,
    pub dns_name: String,
    pub ip: String,
    pub os: String,
    pub online: bool,
}

#[derive(Debug, Clone, Serialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct TailscaleStatus {
    pub installed: bool,
    pub daemon_running: bool,
    pub operator_ready: bool,
    pub backend_state: String,
    pub logged_in: bool,
    pub connected: bool,
    pub self_ip: String,
    pub self_dns: String,
    pub self_hostname: String,
    pub account_name: String,
    pub tailnet_name: String,
    pub shields_up: bool,
    pub accept_routes: bool,
    pub allow_lan_access: bool,
    pub peer_relay: bool,
    pub auth_url: String,
    pub peers: Vec<TailscalePeer>,
    pub error: String,
}

impl Default for TailscaleStatus {
    fn default() -> Self {
        Self {
            installed: false,
            daemon_running: false,
            operator_ready: false,
            backend_state: "Unavailable".to_string(),
            logged_in: false,
            connected: false,
            self_ip: String::new(),
            self_dns: String::new(),
            self_hostname: String::new(),
            account_name: String::new(),
            tailnet_name: String::new(),
            shields_up: false,
            accept_routes: false,
            allow_lan_access: false,
            peer_relay: false,
            auth_url: String::new(),
            peers: Vec::new(),
            error: String::new(),
        }
    }
}

fn find_tailscale_bin() -> Option<std::path::PathBuf> {
    util::which("tailscale").or_else(|| {
        let p = std::path::PathBuf::from("/usr/bin/tailscale");
        util::is_executable_file(&p).then_some(p)
    })
}

fn current_username() -> String {
    if let Ok(u) = env::var("USER")
        && !u.trim().is_empty()
    {
        return u;
    }
    if let Ok(out) = Command::new("id").arg("-un").output()
        && out.status.success()
    {
        return String::from_utf8_lossy(&out.stdout).trim().to_string();
    }
    String::new()
}

fn is_daemon_active() -> bool {
    Command::new("systemctl")
        .args(["is-active", "--quiet", "tailscaled"])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
}

fn pick_ipv4(ips: Option<&Value>) -> String {
    let Some(arr) = ips.and_then(|v| v.as_array()) else {
        return String::new();
    };
    for v in arr {
        if let Some(s) = v.as_str()
            && !s.contains(':')
        {
            return s.to_string();
        }
    }
    arr.first()
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .to_string()
}

fn trim_dns(s: &str) -> String {
    s.trim().trim_end_matches('.').to_string()
}

pub fn parse_status_json(raw: &str, daemon_running: bool) -> TailscaleStatus {
    let mut st = TailscaleStatus {
        installed: true,
        daemon_running,
        ..Default::default()
    };
    let Ok(v) = serde_json::from_str::<Value>(raw) else {
        st.error = "Failed to parse tailscale status output".to_string();
        return st;
    };

    let state = v
        .get("BackendState")
        .and_then(|x| x.as_str())
        .unwrap_or("Unknown");
    st.backend_state = state.to_string();
    st.connected = state == "Running";
    st.logged_in = matches!(state, "Running" | "Stopped" | "Starting");
    st.auth_url = v
        .get("AuthURL")
        .and_then(|x| x.as_str())
        .unwrap_or("")
        .to_string();

    if let Some(self_obj) = v.get("Self") {
        st.self_ip = pick_ipv4(self_obj.get("TailscaleIPs"));
        st.self_dns = trim_dns(
            self_obj
                .get("DNSName")
                .and_then(|x| x.as_str())
                .unwrap_or(""),
        );
        st.self_hostname = self_obj
            .get("HostName")
            .and_then(|x| x.as_str())
            .unwrap_or("")
            .to_string();

        if let Some(uid) = self_obj.get("UserID").and_then(|x| x.as_i64()) {
            let uid_key = uid.to_string();
            if let Some(user_obj) = v.get("User").and_then(|u| u.get(&uid_key)) {
                st.account_name = user_obj
                    .get("LoginName")
                    .or_else(|| user_obj.get("DisplayName"))
                    .and_then(|x| x.as_str())
                    .unwrap_or("")
                    .to_string();
            }
        }
    }

    st.tailnet_name = v
        .get("CurrentTailnet")
        .and_then(|t| t.get("Name"))
        .and_then(|x| x.as_str())
        .unwrap_or("")
        .to_string();

    if let Some(peer_map) = v.get("Peer").and_then(|p| p.as_object()) {
        for (id, p) in peer_map {
            let dns = trim_dns(p.get("DNSName").and_then(|x| x.as_str()).unwrap_or(""));
            let host = p
                .get("HostName")
                .and_then(|x| x.as_str())
                .unwrap_or("")
                .to_string();
            let short_dns = dns.split('.').next().unwrap_or("").to_string();
            let name = if !host.is_empty() {
                host
            } else if !short_dns.is_empty() {
                short_dns
            } else {
                id.clone()
            };
            let ip = pick_ipv4(p.get("TailscaleIPs"));
            let os = p
                .get("OS")
                .and_then(|x| x.as_str())
                .unwrap_or("")
                .to_string();
            let online = p.get("Online").and_then(|x| x.as_bool()).unwrap_or(false);
            st.peers.push(TailscalePeer {
                id: id.clone(),
                name,
                dns_name: dns,
                ip,
                os,
                online,
            });
        }
        st.peers
            .sort_by(|a, b| b.online.cmp(&a.online).then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase())));
    }

    st
}

struct PrefsSnapshot {
    operator_ready: bool,
    shields_up: bool,
    accept_routes: bool,
    allow_lan_access: bool,
    peer_relay: bool,
}

fn query_prefs(bin: &std::path::Path, user: &str) -> PrefsSnapshot {
    let euid = unsafe { libc::geteuid() };
    let fallback = PrefsSnapshot {
        operator_ready: euid == 0,
        shields_up: false,
        accept_routes: false,
        allow_lan_access: false,
        peer_relay: false,
    };
    let Ok(out) = Command::new(bin).args(["debug", "prefs"]).output() else {
        return fallback;
    };
    if !out.status.success() {
        return fallback;
    }
    let Ok(v) = serde_json::from_slice::<Value>(&out.stdout) else {
        return fallback;
    };
    let op = v
        .get("OperatorUser")
        .and_then(|x| x.as_str())
        .unwrap_or("");
    PrefsSnapshot {
        operator_ready: euid == 0 || (!user.is_empty() && op == user),
        shields_up: v.get("ShieldsUp").and_then(|x| x.as_bool()).unwrap_or(false),
        accept_routes: v.get("RouteAll").and_then(|x| x.as_bool()).unwrap_or(false),
        allow_lan_access: v
            .get("ExitNodeAllowLANAccess")
            .and_then(|x| x.as_bool())
            .unwrap_or(false),
        peer_relay: v.get("RelayServerPort").is_some_and(|x| !x.is_null()),
    }
}

fn collect_status() -> TailscaleStatus {
    let Some(bin) = find_tailscale_bin() else {
        return TailscaleStatus {
            installed: false,
            backend_state: "NotInstalled".to_string(),
            error: "Tailscale is not installed".to_string(),
            ..Default::default()
        };
    };

    let daemon_running = is_daemon_active();
    if !daemon_running {
        return TailscaleStatus {
            installed: true,
            daemon_running: false,
            backend_state: "DaemonStopped".to_string(),
            ..Default::default()
        };
    }

    let out = match Command::new(&bin).args(["status", "--json"]).output() {
        Ok(o) => o,
        Err(e) => {
            return TailscaleStatus {
                installed: true,
                daemon_running: true,
                backend_state: "Error".to_string(),
                error: format!("Failed to run tailscale status: {e}"),
                ..Default::default()
            };
        }
    };

    let raw = String::from_utf8_lossy(&out.stdout);
    let mut st = if raw.trim().starts_with('{') {
        parse_status_json(&raw, true)
    } else {
        let err = String::from_utf8_lossy(&out.stderr).trim().to_string();
        TailscaleStatus {
            installed: true,
            daemon_running: true,
            backend_state: "Error".to_string(),
            error: if err.is_empty() {
                "Unable to query tailscaled".to_string()
            } else {
                err
            },
            ..Default::default()
        }
    };

    let user = current_username();
    let prefs = query_prefs(&bin, &user);
    st.operator_ready = prefs.operator_ready;
    st.shields_up = prefs.shields_up;
    st.accept_routes = prefs.accept_routes;
    st.allow_lan_access = prefs.allow_lan_access;
    st.peer_relay = prefs.peer_relay;
    st
}

fn extract_https_url(text: &str) -> String {
    for tok in text.split_whitespace() {
        let cleaned = tok.trim_matches(|c: char| matches!(c, '"' | '\'' | '<' | '>' | ',' | ')'));
        if cleaned.starts_with("https://") {
            return cleaned.to_string();
        }
    }
    String::new()
}

fn build_up_args(auth_key: &str) -> Vec<String> {
    let mut cmd_args = vec![
        "up".to_string(),
        "--accept-routes=false".to_string(),
        "--ssh=false".to_string(),
        if auth_key.is_empty() {
            "--timeout=6s".to_string()
        } else {
            "--timeout=10s".to_string()
        },
    ];
    if !auth_key.is_empty() {
        cmd_args.push("--auth-key".to_string());
        cmd_args.push(auth_key.to_string());
    }
    cmd_args
}

fn cmd_up(args: &[String]) -> i32 {
    let Some(bin) = find_tailscale_bin() else {
        println!(r#"{{"ok":false,"error":"Tailscale is not installed"}}"#);
        return 1;
    };

    let mut auth_key = String::new();
    let mut i = 0;
    while i < args.len() {
        if args[i] == "--auth-key" && i + 1 < args.len() {
            auth_key = args[i + 1].trim().to_string();
            i += 2;
        } else {
            i += 1;
        }
    }

    let cmd_args = build_up_args(&auth_key);

    let out = match Command::new(&bin).args(&cmd_args).output() {
        Ok(o) => o,
        Err(e) => {
            println!(
                "{}",
                serde_json::json!({ "ok": false, "error": format!("Failed to run tailscale up: {e}") })
            );
            return 1;
        }
    };

    if out.status.success() {
        let st = collect_status();
        println!(
            "{}",
            serde_json::json!({
                "ok": true,
                "needsLogin": st.backend_state == "NeedsLogin",
                "authUrl": st.auth_url,
                "connected": st.connected,
            })
        );
        return 0;
    }

    let stderr_str = String::from_utf8_lossy(&out.stderr).trim().to_string();
    let stdout_str = String::from_utf8_lossy(&out.stdout).trim().to_string();
    let combined = format!("{stdout_str}\n{stderr_str}");

    let st = collect_status();
    let mut auth_url = st.auth_url.clone();
    if auth_url.is_empty() {
        auth_url = extract_https_url(&combined);
    }

    if !auth_url.is_empty() {
        println!(
            "{}",
            serde_json::json!({
                "ok": true,
                "needsLogin": true,
                "authUrl": auth_url,
                "connected": false,
            })
        );
        return 0;
    }

    let err_msg = if !stderr_str.is_empty() {
        stderr_str
    } else if !stdout_str.is_empty() {
        stdout_str
    } else {
        "tailscale up failed".to_string()
    };
    println!(
        "{}",
        serde_json::json!({ "ok": false, "error": err_msg })
    );
    1
}

fn run_simple(subargs: &[&str]) -> i32 {
    let Some(bin) = find_tailscale_bin() else {
        println!(r#"{{"ok":false,"error":"Tailscale is not installed"}}"#);
        return 1;
    };
    match Command::new(&bin).args(subargs).output() {
        Ok(out) if out.status.success() => {
            println!(r#"{{"ok":true}}"#);
            0
        }
        Ok(out) => {
            let err = String::from_utf8_lossy(&out.stderr).trim().to_string();
            let msg = if err.is_empty() {
                format!("tailscale {} failed", subargs.join(" "))
            } else {
                err
            };
            println!("{}", serde_json::json!({ "ok": false, "error": msg }));
            1
        }
        Err(e) => {
            println!(
                "{}",
                serde_json::json!({ "ok": false, "error": e.to_string() })
            );
            1
        }
    }
}

fn build_methods_args(args: &[String]) -> Result<Vec<String>, String> {
    let mut set_args = vec!["set".to_string()];
    for arg in args {
        if let Some(val) = arg.strip_prefix("--accept-routes=") {
            match val {
                "true" | "false" => set_args.push(format!("--accept-routes={val}")),
                _ => return Err(format!("invalid --accept-routes value '{val}'")),
            }
        } else if let Some(val) = arg.strip_prefix("--lan-access=") {
            match val {
                "true" | "false" => set_args.push(format!("--exit-node-allow-lan-access={val}")),
                _ => return Err(format!("invalid --lan-access value '{val}'")),
            }
        } else if let Some(val) = arg.strip_prefix("--peer-relay=") {
            match val {
                "true" => set_args.push("--relay-server-port=0".to_string()),
                "false" => set_args.push("--relay-server-port=".to_string()),
                _ => return Err(format!("invalid --peer-relay value '{val}'")),
            }
        } else {
            return Err(format!("unknown methods flag '{arg}'"));
        }
    }
    if set_args.len() == 1 {
        return Err("Usage: paithosh tailscale methods [--accept-routes=<true|false>] [--lan-access=<true|false>] [--peer-relay=<true|false>]".to_string());
    }
    Ok(set_args)
}

fn cmd_methods(args: &[String]) -> i32 {
    match build_methods_args(args) {
        Ok(set_args) => {
            let refs: Vec<&str> = set_args.iter().map(|s| s.as_str()).collect();
            run_simple(&refs)
        }
        Err(msg) => {
            println!("{}", serde_json::json!({ "ok": false, "error": msg }));
            2
        }
    }
}

pub fn run(args: &[String]) -> i32 {
    let sub = args.first().map(|s| s.as_str()).unwrap_or("status");
    match sub {
        "status" => {
            let st = collect_status();
            println!(
                "{}",
                serde_json::to_string(&st).unwrap_or_else(|_| "{}".to_string())
            );
            0
        }
        "up" => cmd_up(&args[1..]),
        "down" => run_simple(&["down"]),
        "logout" => run_simple(&["logout"]),
        "shields" => {
            let mode = args.get(1).map(|s| s.as_str()).unwrap_or("");
            match mode {
                "on" | "true" => run_simple(&["set", "--shields-up=true"]),
                "off" | "false" => run_simple(&["set", "--shields-up=false"]),
                _ => {
                    println!(r#"{{"ok":false,"error":"Usage: paithosh tailscale shields <on|off>"}}"#);
                    2
                }
            }
        }
        "methods" => cmd_methods(&args[1..]),
        "-h" | "--help" => {
            println!("Usage: paithosh tailscale <status|up|down|logout|shields <on|off>|methods ...>");
            0
        }
        other => {
            println!(
                "{}",
                serde_json::json!({ "ok": false, "error": format!("unknown subcommand '{other}'") })
            );
            2
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parse_running_status_with_peers() {
        let sample = r#"{
            "BackendState": "Running",
            "AuthURL": "",
            "CurrentTailnet": { "Name": "example.ts.net" },
            "Self": {
                "HostName": "my-pc",
                "DNSName": "my-pc.example.ts.net.",
                "TailscaleIPs": ["100.64.0.10", "fd7a::1"],
                "UserID": 42
            },
            "User": {
                "42": { "LoginName": "alice@example.com", "DisplayName": "Alice" }
            },
            "Peer": {
                "node-b": {
                    "HostName": "z-server",
                    "DNSName": "z-server.example.ts.net.",
                    "TailscaleIPs": ["100.64.0.20"],
                    "OS": "linux",
                    "Online": false
                },
                "node-a": {
                    "HostName": "pixel-phone",
                    "DNSName": "pixel-phone.example.ts.net.",
                    "TailscaleIPs": ["100.64.0.15"],
                    "OS": "android",
                    "Online": true
                }
            }
        }"#;

        let st = parse_status_json(sample, true);
        assert!(st.installed);
        assert!(st.daemon_running);
        assert!(st.logged_in);
        assert!(st.connected);
        assert_eq!(st.self_ip, "100.64.0.10");
        assert_eq!(st.self_dns, "my-pc.example.ts.net");
        assert_eq!(st.account_name, "alice@example.com");
        assert_eq!(st.tailnet_name, "example.ts.net");
        assert_eq!(st.peers.len(), 2);
        assert_eq!(st.peers[0].name, "pixel-phone");
        assert!(st.peers[0].online);
        assert_eq!(st.peers[1].name, "z-server");
        assert!(!st.peers[1].online);
    }

    #[test]
    fn parse_needs_login_status() {
        let sample = r#"{
            "BackendState": "NeedsLogin",
            "AuthURL": "https://login.tailscale.com/a/abc123"
        }"#;
        let st = parse_status_json(sample, true);
        assert!(!st.logged_in);
        assert!(!st.connected);
        assert_eq!(st.backend_state, "NeedsLogin");
        assert_eq!(st.auth_url, "https://login.tailscale.com/a/abc123");
    }

    #[test]
    fn extract_url_from_stderr() {
        let s = "To authenticate, visit:\n\n\thttps://login.tailscale.com/a/123456\n";
        assert_eq!(
            extract_https_url(s),
            "https://login.tailscale.com/a/123456"
        );
    }

    #[test]
    fn up_args_preserve_operator_without_reset() {
        let interactive = build_up_args("");
        assert!(!interactive.iter().any(|a| a == "--reset"));
        assert!(interactive.iter().any(|a| a == "--accept-routes=false"));
        assert!(interactive.iter().any(|a| a == "--ssh=false"));

        let headless = build_up_args("tskey-auth-abc");
        assert!(!headless.iter().any(|a| a == "--reset"));
        assert!(headless.iter().any(|a| a == "--auth-key"));
    }

    #[test]
    fn methods_args_build_expected_set_flags() {
        let ok = build_methods_args(&[
            "--accept-routes=true".to_string(),
            "--lan-access=false".to_string(),
            "--peer-relay=true".to_string(),
        ])
        .expect("valid methods args");
        assert_eq!(
            ok,
            vec![
                "set",
                "--accept-routes=true",
                "--exit-node-allow-lan-access=false",
                "--relay-server-port=0"
            ]
        );
        assert!(build_methods_args(&[]).is_err());
        assert!(build_methods_args(&["--bogus=1".to_string()]).is_err());
    }
}
