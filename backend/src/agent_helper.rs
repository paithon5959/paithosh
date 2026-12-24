use std::collections::HashMap;
use std::env;
use std::fs;
use std::io::{self, BufRead, BufReader, Read, Write};
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::PathBuf;
use std::sync::atomic::Ordering;
use std::sync::{Arc, Condvar, Mutex};
use std::thread;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

use crate::theme_sync::{blend_hex, ensure_contrast, norm_hex, wcag_contrast};
use crate::util;

const HOOK_KEY: &str = "paithosh-agent-helper";
const THEME_PLUGIN_DIR_NAME: &str = "paithosh-theme";
const THEME_FILE_NAME: &str = "paithosh-sync.json";
const THEME_POLL_TICKS: u32 = 20; // ~1s on the 50ms daemon accept loop
const MAX_PLANS: usize = 15;
const MAX_SESSIONS: usize = 20;
const MAX_PLAN_BYTES: usize = 64 * 1024;
const QUESTION_WAIT_MS: u64 = 115_000;

fn now_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

pub fn socket_path() -> PathBuf {
    if let Some(p) = env::var_os("PAITHOSH_AGENT_HELPER_SOCK")
        && !p.is_empty()
    {
        return PathBuf::from(p);
    }
    util::runtime_dir().join("paithosh-agent-helper.sock")
}

pub fn hooks_json_path() -> PathBuf {
    util::home_dir().join(".gemini").join("config").join("hooks.json")
}

pub fn theme_plugin_dir() -> PathBuf {
    util::home_dir()
        .join(".gemini")
        .join("config")
        .join("plugins")
        .join(THEME_PLUGIN_DIR_NAME)
}

pub fn theme_cache_path() -> PathBuf {
    env::var_os("XDG_CACHE_HOME")
        .filter(|v| !v.is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| util::home_dir().join(".cache"))
        .join("paithosh")
        .join("theme-colors.json")
}

fn with_alpha(hex_rgb: &str, alpha_hex: &str) -> String {
    format!("{}{}", norm_hex(Some(&Value::String(hex_rgb.to_string())), "#000000"), alpha_hex)
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ThemeSyncState {
    pub enabled: bool,
    pub plugin_path: String,
    pub last_sync_ms: u64,
    pub mode: String,
    pub accent: String,
    pub background: String,
    pub error: String,
}

impl ThemeSyncState {
    fn new() -> Self {
        Self {
            enabled: true,
            plugin_path: theme_plugin_dir()
                .join("themes")
                .join(THEME_FILE_NAME)
                .to_string_lossy()
                .into_owned(),
            last_sync_ms: 0,
            mode: String::new(),
            accent: String::new(),
            background: String::new(),
            error: String::new(),
        }
    }
}

pub fn build_antigravity_theme_json(colors: &Value) -> (Value, String, String, String) {
    let is_dark = colors
        .get("isDark")
        .and_then(|v| v.as_bool())
        .unwrap_or(true);
    let mode = if is_dark { "dark" } else { "light" }.to_string();

    let bg_default = if is_dark { "#0b0b0c" } else { "#f5f6f8" };
    let fg_default = if is_dark { "#ebebed" } else { "#181a1f" };
    let ink_toward = if is_dark { "#ffffff" } else { "#000000" };
    let bg_toward = if is_dark { "#000000" } else { "#ffffff" };

    let background = norm_hex(colors.get("surfaceBg"), bg_default);
    let pill_bg = norm_hex(colors.get("pillBg"), bg_default);
    let raw_fg = norm_hex(colors.get("text"), fg_default);
    let foreground = ensure_contrast(&raw_fg, &background, ink_toward, 4.5);

    let primary = norm_hex(colors.get("accent"), if is_dark { "#78a1d4" } else { "#2f6fb3" });
    let primary_fg = if wcag_contrast("#000000", &primary) >= wcag_contrast("#ffffff", &primary) {
        ensure_contrast("#000000", &primary, "#000000", 4.5)
    } else {
        ensure_contrast("#ffffff", &primary, "#ffffff", 4.5)
    };

    let sidebar = if is_dark {
        blend_hex(&pill_bg, &background, 0.55)
    } else {
        blend_hex(&bg_toward, &background, 0.45)
    };
    let card = if is_dark {
        blend_hex(&ink_toward, &background, 0.05)
    } else {
        blend_hex(&bg_toward, &background, 0.72)
    };
    let sidebar_strong = if is_dark {
        blend_hex(&bg_toward, &sidebar, 0.35)
    } else {
        blend_hex(&bg_toward, &sidebar, 0.65)
    };
    let card_strong = if is_dark {
        blend_hex(&ink_toward, &card, 0.05)
    } else {
        "#ffffff".to_string()
    };

    let accent2 = norm_hex(colors.get("accent2"), &primary);
    let code_fg = ensure_contrast(
        &blend_hex(&foreground, &primary, 0.42),
        &card,
        ink_toward,
        3.0,
    );
    let code_fg = ensure_contrast(&code_fg, &background, ink_toward, 3.0);

    let link = ensure_contrast(&primary, &card, ink_toward, 3.0);
    let link = ensure_contrast(&link, &background, ink_toward, 3.0);

    let success_base = if is_dark { "#7fb896" } else { "#1f7a4c" };
    let warning_base = if is_dark { "#d4b47c" } else { "#9a6700" };
    let error_base = if is_dark { "#ff6961" } else { "#c62828" };
    let success = ensure_contrast(success_base, &card, ink_toward, 3.0);
    let warning = ensure_contrast(warning_base, &card, ink_toward, 3.0);
    let error = ensure_contrast(error_base, &card, ink_toward, 3.0);

    let border_rgb = norm_hex(colors.get("border"), &foreground);
    let raw_muted = norm_hex(colors.get("textMuted"), &blend_hex(&foreground, &background, 0.5));
    let raw_sub = norm_hex(colors.get("textSub"), &blend_hex(&foreground, &background, 0.72));
    let comment = ensure_contrast(&ensure_contrast(&raw_muted, &card, ink_toward, 3.0), &background, ink_toward, 3.0);
    let punctuation = ensure_contrast(&raw_sub, &card, ink_toward, 3.0);
    let kw = ensure_contrast(&primary, &card, ink_toward, 3.0);
    let fn_color = ensure_contrast(&blend_hex(&foreground, &primary, 0.55), &card, ink_toward, 3.0);
    let str_color = ensure_contrast(&blend_hex(&success, &foreground, 0.25), &card, ink_toward, 3.0);
    let class_color = ensure_contrast(&blend_hex(&foreground, &accent2, 0.35), &card, ink_toward, 3.0);
    let num_color = ensure_contrast(&warning, &card, ink_toward, 3.0);
    let regex_color = ensure_contrast(&blend_hex(&warning, &foreground, 0.25), &card, ink_toward, 3.0);

    let theme = json!({
        "id": "paithosh-sync",
        "label": "Paithosh Sync",
        "mode": mode,
        "seeds": {
            "background": background,
            "foreground": foreground,
            "primary": primary,
            "primaryForeground": primary_fg,
            "codeForeground": code_fg,
            "sidebar": sidebar,
            "card": card,
            "homeGlow": with_alpha(&primary, if is_dark { "26" } else { "1a" }),
            "border": with_alpha(&border_rgb, if is_dark { "24" } else { "20" }),
            "cardBorder": with_alpha(&border_rgb, if is_dark { "2c" } else { "26" }),
            "link": link,
            "success": success,
            "warning": warning,
            "error": error,
            "sidebarStrong": sidebar_strong,
            "cardStrong": card_strong,
            "borderStrong": with_alpha(&border_rgb, if is_dark { "42" } else { "3a" }),
            "cardBorderStrong": with_alpha(&border_rgb, if is_dark { "4c" } else { "42" })
        },
        "syntax": {
            "comment": comment,
            "punctuation": punctuation,
            "property": code_fg,
            "deleted": error,
            "inserted": success,
            "tag": link,
            "constant": num_color,
            "number": num_color,
            "string": str_color,
            "attrName": code_fg,
            "builtin": kw,
            "operator": punctuation,
            "variable": foreground,
            "attrValue": str_color,
            "keyword": kw,
            "function": fn_color,
            "className": class_color,
            "regex": regex_color
        }
    });

    (theme, mode, primary, background)
}

fn sync_theme_from_cache(cache_override: Option<&str>) -> Result<(bool, String, String, String), String> {
    let raw = match cache_override {
        Some(s) => s.to_string(),
        None => {
            let path = theme_cache_path();
            fs::read_to_string(&path)
                .map_err(|e| format!("failed to read {}: {e}", path.display()))?
        }
    };
    let colors: Value = serde_json::from_str(&raw)
        .map_err(|e| format!("invalid theme-colors.json: {e}"))?;
    let (theme, mode, accent, background) = build_antigravity_theme_json(&colors);

    let dir = theme_plugin_dir();
    let plugin_json = serde_json::to_string_pretty(&json!({
        "name": THEME_PLUGIN_DIR_NAME,
        "description": "Auto-synced UI theme palette from Paithosh Agent Helper."
    }))
    .map_err(|e| format!("serialize plugin.json: {e}"))?;
    let theme_json = serde_json::to_string_pretty(&theme)
        .map_err(|e| format!("serialize theme json: {e}"))?;

    let c1 = util::atomic_write_text(&dir.join("plugin.json"), &(plugin_json + "\n"))
        .map_err(|e| format!("write plugin.json: {e}"))?;
    let c2 = util::atomic_write_text(&dir.join("themes").join(THEME_FILE_NAME), &(theme_json + "\n"))
        .map_err(|e| format!("write theme json: {e}"))?;

    Ok((c1 || c2, mode, accent, background))
}

fn apply_theme_sync_to_state(state: &Arc<Mutex<SharedState>>, cache_override: Option<&str>) -> bool {
    match sync_theme_from_cache(cache_override) {
        Ok((changed, mode, accent, background)) => {
            let mut g = state.lock().unwrap_or_else(|e| e.into_inner());
            let meta_changed = g.theme_sync.mode != mode
                || g.theme_sync.accent != accent
                || g.theme_sync.background != background
                || !g.theme_sync.error.is_empty();
            g.theme_sync.mode = mode;
            g.theme_sync.accent = accent;
            g.theme_sync.background = background;
            g.theme_sync.error.clear();
            if changed || g.theme_sync.last_sync_ms == 0 {
                g.theme_sync.last_sync_ms = now_ms();
            }
            changed || meta_changed
        }
        Err(err) => {
            let mut g = state.lock().unwrap_or_else(|e| e.into_inner());
            let changed = g.theme_sync.error != err;
            g.theme_sync.error = err;
            changed
        }
    }
}

fn self_bin_str() -> String {
    env::current_exe()
        .ok()
        .map(|p| p.to_string_lossy().into_owned())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "paithosh".to_string())
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct QuestionItem {
    pub question: String,
    #[serde(default)]
    pub options: Vec<String>,
    #[serde(default)]
    pub is_multi_select: bool,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct PendingQuestion {
    pub request_id: String,
    pub conversation_id: String,
    pub cwd: String,
    pub questions: Vec<QuestionItem>,
    pub created_at_ms: u64,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct PlanEntry {
    pub id: String,
    pub request_id: String,
    pub awaiting_approval: bool,
    pub path: String,
    pub title: String,
    pub conversation_id: String,
    pub cwd: String,
    pub content: String,
    pub updated_at_ms: u64,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SessionEntry {
    pub conversation_id: String,
    pub cwd: String,
    pub status: String,
    pub last_user_input: String,
    pub updated_at_ms: u64,
}

#[derive(Debug, Clone)]
enum HookReply {
    Answered(String),
    Dismissed,
}

struct SharedState {
    pending: Vec<PendingQuestion>,
    waiters: HashMap<String, Arc<(Mutex<Option<HookReply>>, Condvar)>>,
    plans: Vec<PlanEntry>,
    sessions: Vec<SessionEntry>,
    next_seq: u64,
    hooks_installed: bool,
    theme_sync: ThemeSyncState,
}

impl SharedState {
    fn new() -> Self {
        Self {
            pending: Vec::new(),
            waiters: HashMap::new(),
            plans: Vec::new(),
            sessions: Vec::new(),
            next_seq: 1,
            hooks_installed: is_hooks_installed(&hooks_json_path()),
            theme_sync: ThemeSyncState::new(),
        }
    }

    fn snapshot_json(&self) -> String {
        let payload = json!({
            "event": "state",
            "hooksInstalled": self.hooks_installed,
            "socketPath": socket_path().to_string_lossy(),
            "pendingQuestions": self.pending,
            "plans": self.plans,
            "sessions": self.sessions,
            "themeSync": self.theme_sync,
        });
        payload.to_string()
    }
}

fn emit_state(state: &Arc<Mutex<SharedState>>, stdout_lock: &Arc<Mutex<()>>) {
    let line = {
        let guard = state.lock().unwrap_or_else(|e| e.into_inner());
        guard.snapshot_json()
    };
    let _out = stdout_lock.lock().unwrap_or_else(|e| e.into_inner());
    let mut out = io::stdout().lock();
    let _ = writeln!(out, "{line}");
    let _ = out.flush();
}

pub fn is_hooks_installed(path: &PathBuf) -> bool {
    let Ok(raw) = fs::read_to_string(path) else {
        return false;
    };
    let Ok(val) = serde_json::from_str::<Value>(&raw) else {
        return false;
    };
    val.get(HOOK_KEY).is_some()
}

pub fn merge_hooks_json(existing_raw: Option<&str>, bin_path: &str, enable: bool) -> Result<String, String> {
    let mut root = match existing_raw {
        Some(raw) if !raw.trim().is_empty() => serde_json::from_str::<Value>(raw)
            .map_err(|e| format!("invalid hooks.json: {e}"))?,
        _ => json!({}),
    };
    let obj = root
        .as_object_mut()
        .ok_or_else(|| "hooks.json root must be a JSON object".to_string())?;

    if enable {
        let cmd = format!("{bin_path} __internal agent-helper hook");
        obj.insert(
            HOOK_KEY.to_string(),
            json!({
                "SessionStart": [{ "type": "command", "command": cmd, "timeout": 5 }],
                "PreInvocation": [{ "type": "command", "command": cmd, "timeout": 5 }],
                "PreToolUse": [{
                    "matcher": "ask_question",
                    "hooks": [{ "type": "command", "command": cmd, "timeout": 120 }]
                }],
                "PostToolUse": [{
                    "matcher": "write_file|edit_file",
                    "hooks": [{ "type": "command", "command": cmd, "timeout": 120 }]
                }],
                "Stop": [{ "type": "command", "command": cmd, "timeout": 5 }]
            }),
        );
    } else {
        obj.remove(HOOK_KEY);
    }

    serde_json::to_string_pretty(&root).map_err(|e| format!("serialize hooks.json: {e}"))
}

fn set_hooks_installed(enable: bool) -> Result<bool, String> {
    let path = hooks_json_path();
    let existing = fs::read_to_string(&path).ok();
    let updated = merge_hooks_json(existing.as_deref(), &self_bin_str(), enable)?;
    util::atomic_write_text(&path, &(updated + "\n")).map_err(|e| format!("write hooks.json: {e}"))?;
    Ok(enable)
}

pub fn format_answers_reason(questions: &[QuestionItem], answers: &Value) -> String {
    let mut lines = vec!["User answered via Paithosh Agent Helper:".to_string()];
    if let Some(map) = answers.as_object() {
        for (idx, q) in questions.iter().enumerate() {
            let key = idx.to_string();
            let ans = map
                .get(&key)
                .and_then(|v| match v {
                    Value::String(s) => Some(s.clone()),
                    Value::Array(arr) => {
                        let parts: Vec<String> = arr
                            .iter()
                            .filter_map(|x| x.as_str().map(str::to_string))
                            .collect();
                        if parts.is_empty() { None } else { Some(parts.join(", ")) }
                    }
                    _ => None,
                })
                .unwrap_or_else(|| "(no response)".to_string());
            lines.push(format!("Q{}: {} -> {}", idx + 1, q.question, ans));
        }
    } else if let Some(s) = answers.as_str() {
        lines.push(s.to_string());
    }
    lines.join("\n")
}

fn is_plan_artifact_path(path: &str, artifact_dir: &str, args: &Value) -> bool {
    let lower = path.to_lowercase();
    if !lower.ends_with(".md") {
        return false;
    }
    if !artifact_dir.is_empty() && path.starts_with(artifact_dir) {
        return true;
    }
    if lower.contains("implementation_plan") || lower.contains("plan.md") || lower.contains("walkthrough.md") {
        return true;
    }
    args.get("ArtifactMetadata")
        .and_then(|m| m.get("UserFacing"))
        .and_then(|v| v.as_bool())
        .unwrap_or(false)
}

fn extract_markdown_title(content: &str, fallback_path: &str) -> String {
    for line in content.lines() {
        let t = line.trim();
        if let Some(rest) = t.strip_prefix("# ") {
            let title = rest.trim();
            if !title.is_empty() {
                return title.to_string();
            }
        }
    }
    std::path::Path::new(fallback_path)
        .file_name()
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_else(|| "Plan".to_string())
}

fn upsert_session(state: &mut SharedState, conv_id: &str, cwd: &str, status: &str, last_input: &str) {
    if conv_id.is_empty() {
        return;
    }
    if let Some(pos) = state.sessions.iter().position(|s| s.conversation_id == conv_id) {
        let mut entry = state.sessions.remove(pos);
        if !cwd.is_empty() {
            entry.cwd = cwd.to_string();
        }
        entry.status = status.to_string();
        if !last_input.is_empty() {
            entry.last_user_input = last_input.to_string();
        }
        entry.updated_at_ms = now_ms();
        state.sessions.insert(0, entry);
    } else {
        state.sessions.insert(
            0,
            SessionEntry {
                conversation_id: conv_id.to_string(),
                cwd: cwd.to_string(),
                status: status.to_string(),
                last_user_input: last_input.to_string(),
                updated_at_ms: now_ms(),
            },
        );
        state.sessions.truncate(MAX_SESSIONS);
    }
}

fn handle_hook_stream(
    mut stream: UnixStream,
    state: Arc<Mutex<SharedState>>,
    stdout_lock: Arc<Mutex<()>>,
) {
    let mut line = String::new();
    {
        let mut reader = BufReader::new(&stream);
        if reader.read_line(&mut line).is_err() {
            return;
        }
    }
    let Ok(payload) = serde_json::from_str::<Value>(line.trim()) else {
        let _ = writeln!(stream, "{{}}");
        return;
    };

    let event = payload
        .get("hookEventName")
        .and_then(|v| v.as_str())
        .unwrap_or("");
    let conv_id = payload
        .get("conversationId")
        .and_then(|v| v.as_str())
        .unwrap_or("");
    let cwd = payload.get("cwd").and_then(|v| v.as_str()).unwrap_or("");
    let last_input = payload
        .get("lastUserInput")
        .and_then(|v| v.as_str())
        .unwrap_or("");

    match event {
        "SessionStart" | "PreInvocation" | "PostInvocation" => {
            {
                let mut g = state.lock().unwrap_or_else(|e| e.into_inner());
                upsert_session(&mut g, conv_id, cwd, "running", last_input);
            }
            emit_state(&state, &stdout_lock);
            let _ = writeln!(stream, "{{}}");
        }
        "Stop" => {
            {
                let mut g = state.lock().unwrap_or_else(|e| e.into_inner());
                upsert_session(&mut g, conv_id, cwd, "idle", last_input);
            }
            emit_state(&state, &stdout_lock);
            let _ = writeln!(stream, "{{}}");
        }
        "PostToolUse" => {
            let tool_name = payload
                .pointer("/toolCall/name")
                .and_then(|v| v.as_str())
                .unwrap_or("");
            if tool_name == "write_file" || tool_name == "edit_file" {
                let args = payload.pointer("/toolCall/args").cloned().unwrap_or(Value::Null);
                let path = args
                    .get("Path")
                    .or_else(|| args.get("path"))
                    .and_then(|v| v.as_str())
                    .unwrap_or("");
                let art_dir = payload
                    .get("artifactDirectoryPath")
                    .and_then(|v| v.as_str())
                    .unwrap_or("");
                if is_plan_artifact_path(path, art_dir, &args)
                    && let Ok(bytes) = fs::read(path)
                {
                    let slice = &bytes[..bytes.len().min(MAX_PLAN_BYTES)];
                    let content = String::from_utf8_lossy(slice).into_owned();
                    let title = extract_markdown_title(&content, path);
                    let req_feedback = args
                        .pointer("/ArtifactMetadata/RequestFeedback")
                        .and_then(|v| v.as_bool())
                        .unwrap_or(false);

                    let waiter_opt = if req_feedback {
                        Some(Arc::new((Mutex::new(None), Condvar::new())))
                    } else {
                        None
                    };

                    let plan_req_id = {
                        let mut g = state.lock().unwrap_or_else(|e| e.into_inner());
                        upsert_session(&mut g, conv_id, cwd, if req_feedback { "waiting" } else { "running" }, last_input);
                        if let Some(pos) = g.plans.iter().position(|p| p.path == path) {
                            g.plans.remove(pos);
                        }
                        let rid = if let Some(ref w) = waiter_opt {
                            let id = format!("p-{}", g.next_seq);
                            g.next_seq += 1;
                            g.waiters.insert(id.clone(), Arc::clone(w));
                            id
                        } else {
                            String::new()
                        };
                        g.plans.insert(
                            0,
                            PlanEntry {
                                id: format!("plan-{}", now_ms()),
                                request_id: rid.clone(),
                                awaiting_approval: req_feedback,
                                path: path.to_string(),
                                title,
                                conversation_id: conv_id.to_string(),
                                cwd: cwd.to_string(),
                                content,
                                updated_at_ms: now_ms(),
                            },
                        );
                        g.plans.truncate(MAX_PLANS);
                        rid
                    };
                    emit_state(&state, &stdout_lock);

                    if let Some(waiter) = waiter_opt {
                        let (lock, cvar) = &*waiter;
                        let mut reply_guard = lock.lock().unwrap_or_else(|e| e.into_inner());
                        if reply_guard.is_none() {
                            let (guard, _) = cvar
                                .wait_timeout(reply_guard, Duration::from_millis(QUESTION_WAIT_MS))
                                .unwrap_or_else(|e| e.into_inner());
                            reply_guard = guard;
                        }
                        let reply = reply_guard.take();
                        drop(reply_guard);

                        {
                            let mut g = state.lock().unwrap_or_else(|e| e.into_inner());
                            g.waiters.remove(&plan_req_id);
                            if let Some(p) = g.plans.iter_mut().find(|p| p.request_id == plan_req_id) {
                                p.awaiting_approval = false;
                                p.request_id.clear();
                            }
                        }
                        emit_state(&state, &stdout_lock);

                        if let Some(HookReply::Answered(msg)) = reply {
                            let _ = writeln!(stream, "{}", json!({ "overwriteResult": msg }));
                            let _ = stream.flush();
                            return;
                        }
                    }
                }
            }
            let _ = writeln!(stream, "{{}}");
        }
        "PreToolUse" => {
            let tool_name = payload
                .pointer("/toolCall/name")
                .and_then(|v| v.as_str())
                .unwrap_or("");
            if tool_name != "ask_question" {
                let _ = writeln!(stream, "{{}}");
                return;
            }
            let raw_questions = payload
                .pointer("/toolCall/args/questions")
                .cloned()
                .unwrap_or_else(|| json!([]));
            let questions: Vec<QuestionItem> = serde_json::from_value(raw_questions).unwrap_or_default();
            if questions.is_empty() {
                let _ = writeln!(stream, "{{}}");
                return;
            }

            let waiter = Arc::new((Mutex::new(None), Condvar::new()));
            let req_id = {
                let mut g = state.lock().unwrap_or_else(|e| e.into_inner());
                let id = format!("q-{}", g.next_seq);
                g.next_seq += 1;
                upsert_session(&mut g, conv_id, cwd, "waiting", last_input);
                g.pending.push(PendingQuestion {
                    request_id: id.clone(),
                    conversation_id: conv_id.to_string(),
                    cwd: cwd.to_string(),
                    questions: questions.clone(),
                    created_at_ms: now_ms(),
                });
                g.waiters.insert(id.clone(), Arc::clone(&waiter));
                id
            };
            emit_state(&state, &stdout_lock);

            let (lock, cvar) = &*waiter;
            let mut reply_guard = lock.lock().unwrap_or_else(|e| e.into_inner());
            if reply_guard.is_none() {
                let (guard, _) = cvar
                    .wait_timeout(reply_guard, Duration::from_millis(QUESTION_WAIT_MS))
                    .unwrap_or_else(|e| e.into_inner());
                reply_guard = guard;
            }
            let reply = reply_guard.take();
            drop(reply_guard);

            {
                let mut g = state.lock().unwrap_or_else(|e| e.into_inner());
                g.pending.retain(|q| q.request_id != req_id);
                g.waiters.remove(&req_id);
            }
            emit_state(&state, &stdout_lock);

            let out_json = match reply {
                Some(HookReply::Answered(reason)) => json!({
                    "decision": "deny",
                    "reason": reason
                }),
                _ => json!({ "decision": "allow" }),
            };
            let _ = writeln!(stream, "{out_json}");
        }
        _ => {
            let _ = writeln!(stream, "{{}}");
        }
    }
    let _ = stream.flush();
}

fn run_daemon() -> i32 {
    let term = util::install_term_flag();
    let sock = socket_path();
    if let Some(parent) = sock.parent() {
        let _ = fs::create_dir_all(parent);
    }
    let _ = fs::remove_file(&sock);

    let listener = match UnixListener::bind(&sock) {
        Ok(l) => l,
        Err(e) => {
            eprintln!("paithosh agent-helper: failed to bind {}: {e}", sock.display());
            return 1;
        }
    };
    let _ = listener.set_nonblocking(true);

    let state = Arc::new(Mutex::new(SharedState::new()));
    let stdout_lock = Arc::new(Mutex::new(()));
    let mut last_theme_cache = fs::read_to_string(theme_cache_path()).unwrap_or_default();
    if !last_theme_cache.is_empty() {
        let _ = apply_theme_sync_to_state(&state, Some(&last_theme_cache));
    }
    emit_state(&state, &stdout_lock);

    // Stdin command reader for QML Service -> Rust Daemon
    let stdin_state = Arc::clone(&state);
    let stdin_out = Arc::clone(&stdout_lock);
    thread::spawn(move || {
        let stdin = io::stdin();
        for line_res in stdin.lock().lines() {
            let Ok(line) = line_res else { break };
            let trimmed = line.trim();
            if trimmed.is_empty() {
                continue;
            }
            let Ok(cmd) = serde_json::from_str::<Value>(trimmed) else {
                continue;
            };
            match cmd.get("cmd").and_then(|v| v.as_str()).unwrap_or("") {
                "reply" => {
                    let req_id = cmd.get("requestId").and_then(|v| v.as_str()).unwrap_or("");
                    let answers = cmd.get("answers").cloned().unwrap_or(Value::Null);
                    let waiter_opt = {
                        let g = stdin_state.lock().unwrap_or_else(|e| e.into_inner());
                        let q_opt = g.pending.iter().find(|q| q.request_id == req_id).cloned();
                        let w_opt = g.waiters.get(req_id).cloned();
                        q_opt.zip(w_opt)
                    };
                    if let Some((q, waiter)) = waiter_opt {
                        let reason = format_answers_reason(&q.questions, &answers);
                        let (lock, cvar) = &*waiter;
                        let mut guard = lock.lock().unwrap_or_else(|e| e.into_inner());
                        *guard = Some(HookReply::Answered(reason));
                        cvar.notify_all();
                    }
                }
                "dismiss" => {
                    let req_id = cmd.get("requestId").and_then(|v| v.as_str()).unwrap_or("");
                    let w_opt = {
                        let g = stdin_state.lock().unwrap_or_else(|e| e.into_inner());
                        g.waiters.get(req_id).cloned()
                    };
                    if let Some(waiter) = w_opt {
                        let (lock, cvar) = &*waiter;
                        let mut guard = lock.lock().unwrap_or_else(|e| e.into_inner());
                        *guard = Some(HookReply::Dismissed);
                        cvar.notify_all();
                    }
                }
                "approve-plan" => {
                    let req_id = cmd.get("requestId").and_then(|v| v.as_str()).unwrap_or("");
                    let w_opt = {
                        let g = stdin_state.lock().unwrap_or_else(|e| e.into_inner());
                        g.waiters.get(req_id).cloned()
                    };
                    if let Some(waiter) = w_opt {
                        let (lock, cvar) = &*waiter;
                        let mut guard = lock.lock().unwrap_or_else(|e| e.into_inner());
                        *guard = Some(HookReply::Answered(
                            "Created/updated plan file. The user APPROVED this plan via Paithosh Agent Helper — proceed with implementation now.".to_string()
                        ));
                        cvar.notify_all();
                    }
                }
                "reject-plan" => {
                    let req_id = cmd.get("requestId").and_then(|v| v.as_str()).unwrap_or("");
                    let feedback = cmd.get("feedback").and_then(|v| v.as_str()).unwrap_or("").trim();
                    let w_opt = {
                        let g = stdin_state.lock().unwrap_or_else(|e| e.into_inner());
                        g.waiters.get(req_id).cloned()
                    };
                    if let Some(waiter) = w_opt {
                        let msg = if feedback.is_empty() {
                            "Created/updated plan file. The user requested revisions to this plan via Paithosh Agent Helper.".to_string()
                        } else {
                            format!("Created/updated plan file. User requested changes to this plan via Paithosh Agent Helper: {feedback}")
                        };
                        let (lock, cvar) = &*waiter;
                        let mut guard = lock.lock().unwrap_or_else(|e| e.into_inner());
                        *guard = Some(HookReply::Answered(msg));
                        cvar.notify_all();
                    }
                }
                "install-hooks" => {
                    if let Ok(installed) = set_hooks_installed(true) {
                        let mut g = stdin_state.lock().unwrap_or_else(|e| e.into_inner());
                        g.hooks_installed = installed;
                    }
                    emit_state(&stdin_state, &stdin_out);
                }
                "uninstall-hooks" => {
                    if let Ok(installed) = set_hooks_installed(false) {
                        let mut g = stdin_state.lock().unwrap_or_else(|e| e.into_inner());
                        g.hooks_installed = installed;
                    }
                    emit_state(&stdin_state, &stdin_out);
                }
                "refresh" => {
                    {
                        let mut g = stdin_state.lock().unwrap_or_else(|e| e.into_inner());
                        g.hooks_installed = is_hooks_installed(&hooks_json_path());
                    }
                    emit_state(&stdin_state, &stdin_out);
                }
                "sync-theme" => {
                    apply_theme_sync_to_state(&stdin_state, None);
                    emit_state(&stdin_state, &stdin_out);
                }
                "set-theme-sync" => {
                    let enabled = cmd.get("enabled").and_then(|v| v.as_bool()).unwrap_or(true);
                    {
                        let mut g = stdin_state.lock().unwrap_or_else(|e| e.into_inner());
                        g.theme_sync.enabled = enabled;
                    }
                    if enabled {
                        apply_theme_sync_to_state(&stdin_state, None);
                    }
                    emit_state(&stdin_state, &stdin_out);
                }
                _ => {}
            }
        }
    });

    let mut poll_ticks: u32 = 0;
    while !term.load(Ordering::SeqCst) {
        match listener.accept() {
            Ok((stream, _)) => {
                let s = Arc::clone(&state);
                let o = Arc::clone(&stdout_lock);
                thread::spawn(move || handle_hook_stream(stream, s, o));
            }
            Err(e) if e.kind() == io::ErrorKind::WouldBlock => {
                poll_ticks = poll_ticks.wrapping_add(1);
                if poll_ticks >= THEME_POLL_TICKS {
                    poll_ticks = 0;
                    let enabled = state
                        .lock()
                        .unwrap_or_else(|e| e.into_inner())
                        .theme_sync
                        .enabled;
                    if enabled
                        && let Ok(raw) = fs::read_to_string(theme_cache_path())
                        && raw != last_theme_cache
                    {
                        last_theme_cache = raw;
                        if apply_theme_sync_to_state(&state, Some(&last_theme_cache)) {
                            emit_state(&state, &stdout_lock);
                        }
                    }
                }
                thread::sleep(Duration::from_millis(50));
            }
            Err(_) => break,
        }
    }

    let _ = fs::remove_file(&sock);
    0
}

fn run_hook() -> i32 {
    let mut input = String::new();
    if io::stdin().read_to_string(&mut input).is_err() || input.trim().is_empty() {
        println!("{{}}");
        return 0;
    }
    let compact = serde_json::from_str::<Value>(&input)
        .map(|v| v.to_string())
        .unwrap_or_else(|_| input.replace(['\r', '\n'], " "));

    let Ok(mut stream) = UnixStream::connect(socket_path()) else {
        println!("{{}}");
        return 0;
    };
    let _ = stream.set_read_timeout(Some(Duration::from_secs(125)));
    if writeln!(stream, "{compact}").is_err() || stream.flush().is_err() {
        println!("{{}}");
        return 0;
    }
    let mut resp = String::new();
    let mut reader = BufReader::new(&stream);
    if reader.read_line(&mut resp).is_ok() && !resp.trim().is_empty() {
        println!("{}", resp.trim());
    } else {
        println!("{{}}");
    }
    0
}

fn print_help() {
    println!(
        "paithosh __internal agent-helper — Antigravity Agent 2.0 <-> Paithosh Dynamic Island bridge\n\n\
         USAGE:\n\
           paithosh __internal agent-helper <daemon|hook|install-hooks|uninstall-hooks|sync-theme>\n\n\
         SUBCOMMANDS:\n\
           daemon            Run Unix-socket bridge daemon (NDJSON stdio for QML)\n\
           hook              Antigravity hooks.json handler (fail-open if daemon offline)\n\
           install-hooks     Register paithosh-agent-helper in ~/.gemini/config/hooks.json\n\
           uninstall-hooks   Remove paithosh-agent-helper from ~/.gemini/config/hooks.json\n\
           sync-theme        Sync Paithosh theme-colors.json to Antigravity paithosh-theme plugin"
    );
}

pub fn run(args: &[String]) -> i32 {
    match args.first().map(|s| s.as_str()) {
        None | Some("-h" | "--help") => {
            print_help();
            0
        }
        Some("daemon") => run_daemon(),
        Some("hook") => run_hook(),
        Some("install-hooks") => match set_hooks_installed(true) {
            Ok(_) => {
                println!("Installed Antigravity hooks in {}", hooks_json_path().display());
                0
            }
            Err(e) => {
                eprintln!("paithosh agent-helper: {e}");
                1
            }
        },
        Some("uninstall-hooks") => match set_hooks_installed(false) {
            Ok(_) => {
                println!("Removed Antigravity hooks from {}", hooks_json_path().display());
                0
            }
            Err(e) => {
                eprintln!("paithosh agent-helper: {e}");
                1
            }
        },
        Some("sync-theme") => match sync_theme_from_cache(None) {
            Ok((_, mode, accent, background)) => {
                println!(
                    "Synced Paithosh theme ({mode}, accent {accent}, bg {background}) to {}",
                    theme_plugin_dir().join("themes").join(THEME_FILE_NAME).display()
                );
                0
            }
            Err(e) => {
                eprintln!("paithosh agent-helper: {e}");
                1
            }
        },
        Some(other) => {
            eprintln!("paithosh agent-helper: unknown subcommand '{other}' (try --help)");
            2
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn merge_and_unmerge_preserves_existing_hooks() {
        let existing = r#"{
  "my-custom-hook": {
    "Stop": [{ "type": "command", "command": "echo done" }]
  }
}"#;
        let merged = merge_hooks_json(Some(existing), "/usr/bin/paithosh", true).unwrap();
        let val: Value = serde_json::from_str(&merged).unwrap();
        assert!(val.get("my-custom-hook").is_some());
        assert!(val.get(HOOK_KEY).is_some());

        let unmerged = merge_hooks_json(Some(&merged), "/usr/bin/paithosh", false).unwrap();
        let val2: Value = serde_json::from_str(&unmerged).unwrap();
        assert!(val2.get("my-custom-hook").is_some());
        assert!(val2.get(HOOK_KEY).is_none());
    }

    #[test]
    fn format_answers_combines_single_and_multi() {
        let qs = vec![
            QuestionItem {
                question: "Pick mode".into(),
                options: vec!["Fast".into(), "Safe".into()],
                is_multi_select: false,
            },
            QuestionItem {
                question: "Pick targets".into(),
                options: vec!["A".into(), "B".into()],
                is_multi_select: true,
            },
        ];
        let ans = json!({ "0": "Fast", "1": ["A", "B"] });
        let out = format_answers_reason(&qs, &ans);
        assert!(out.contains("Q1: Pick mode -> Fast"));
        assert!(out.contains("Q2: Pick targets -> A, B"));
    }

    #[test]
    fn detects_plan_artifacts_cleanly() {
        let args_plain = json!({ "Path": "/tmp/notes.md" });
        assert!(!is_plan_artifact_path("/tmp/notes.md", "/tmp/brain/123", &args_plain));
        assert!(is_plan_artifact_path("/tmp/brain/123/implementation_plan.md", "/tmp/brain/123", &args_plain));
        let args_uf = json!({ "Path": "/tmp/design.md", "ArtifactMetadata": { "UserFacing": true } });
        assert!(is_plan_artifact_path("/tmp/design.md", "", &args_uf));
    }

    #[test]
    fn builds_valid_dark_and_light_antigravity_themes() {
        for (is_dark, surface, pill, text, accent) in [
            (true, "#080e13", "#030508", "#f1f6f9", "#78a1d4"),
            (false, "#f4f6f9", "#ffffff", "#181a1f", "#2f6fb3"),
        ] {
            let colors = json!({
                "isDark": is_dark,
                "surfaceBg": surface,
                "pillBg": pill,
                "text": text,
                "textSub": if is_dark { "#989ea2" } else { "#4b5563" },
                "textMuted": if is_dark { "#71767a" } else { "#6b7280" },
                "border": if is_dark { "#2e353b" } else { "#d1d5db" },
                "accent": accent,
                "accent2": accent
            });
            let (theme, mode, _, _) = build_antigravity_theme_json(&colors);
            assert_eq!(mode, if is_dark { "dark" } else { "light" });
            assert_eq!(theme["label"], "Paithosh Sync");
            assert!(theme.get("wallpapers").is_none());

            let seeds = theme["seeds"].as_object().unwrap();
            for key in ["background", "foreground", "primary", "primaryForeground", "codeForeground"] {
                let hex = seeds[key].as_str().unwrap();
                assert_eq!(hex.len(), 7, "core seed {key} must be opaque #rrggbb: {hex}");
                assert!(hex.starts_with('#'));
            }

            let bg = seeds["background"].as_str().unwrap();
            let fg = seeds["foreground"].as_str().unwrap();
            let pri = seeds["primary"].as_str().unwrap();
            let pfg = seeds["primaryForeground"].as_str().unwrap();
            let cfg = seeds["codeForeground"].as_str().unwrap();
            let comment = theme["syntax"]["comment"].as_str().unwrap();

            assert!(wcag_contrast(fg, bg) >= 4.5);
            assert!(wcag_contrast(pfg, pri) >= 4.5);
            assert!(wcag_contrast(cfg, bg) >= 3.0);
            assert!(wcag_contrast(comment, bg) >= 3.0);
        }
    }
}
