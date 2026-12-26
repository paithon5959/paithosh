use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet};
use std::path::Path;

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct DistroInfo {
    #[serde(default)]
    pub id: String,
    #[serde(default)]
    pub family: String,
    #[serde(default)]
    pub pkg_mgr: String,
    #[serde(default = "default_pretty")]
    pub pretty: String,
    #[serde(default)]
    pub copr_needed: bool,
    #[serde(default)]
    pub aur_warning: String,
    #[serde(default)]
    pub unsupported_note: String,
}

fn default_pretty() -> String {
    "Detecting...".to_string()
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct ConfigAudit {
    #[serde(default)]
    pub hypr_exists: bool,
    #[serde(default)]
    pub hypr_files: i32,
    #[serde(default = "default_none")]
    pub hypr_config_kind: String,
    #[serde(default)]
    pub hypr_managed_by_paithosh: bool,
    #[serde(default)]
    pub hypr_lua_supported: Option<bool>,
    #[serde(default)]
    pub paithosh_exists: bool,
    #[serde(default)]
    pub polkit_agent_active: bool,
    #[serde(default)]
    pub sudo_not_required: bool,
}

fn default_none() -> String {
    "none".to_string()
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct CompositorConfigs {
    #[serde(default)]
    pub mango_exists: bool,
    #[serde(default)]
    pub mango_managed_by_paithosh: bool,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct CompositorsAudit {
    #[serde(default)]
    pub configs: CompositorConfigs,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct PackageSpec {
    #[serde(default)]
    pub id: String,
    #[serde(default)]
    pub group: String,
    #[serde(default)]
    pub required: bool,
    #[serde(default)]
    pub opt_in_only: bool,
    #[serde(default)]
    pub source_build_available: bool,
    #[serde(default)]
    pub bin: String,
    #[serde(default)]
    pub pkg: String,
    #[serde(default)]
    pub label: String,
    #[serde(default)]
    pub installed: bool,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AuditData {
    #[serde(default)]
    pub distro: DistroInfo,
    #[serde(default)]
    pub compositors: CompositorsAudit,
    #[serde(default)]
    pub configs: ConfigAudit,
    #[serde(default)]
    pub packages: Vec<PackageSpec>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct ReleaseInfo {
    pub version: String,
    pub date: String,
    pub from_github: bool,
    pub changelogs: Vec<String>,
}

impl Default for ReleaseInfo {
    fn default() -> Self {
        Self {
            version: "latest".to_string(),
            date: String::new(),
            from_github: false,
            changelogs: vec![
                "\u{2022} Added Shell updater".to_string(),
                "\u{2022} Dynamic Island shell for Hyprland with Mission Control, Media, Power, Weather, and Task Manager".to_string(),
                "\u{2022} Redesigned File Manager, File View, and File Picker with dual layout and Wayland drag-and-drop".to_string(),
                "\u{2022} Built-in Settings UI, Workspace Overview, Clipboard History, Screen Recorder, and VPN/Proxy controls".to_string(),
                "\u{2022} One-line curl installer with auto-clone, anti-bloat distro audit, GUI overlay, and TTY CLI mode".to_string(),
            ],
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum PkgPreset {
    Rec,
    All,
    Skip,
    Custom,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum UpdateStream {
    Main,
    Release,
}

impl UpdateStream {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Main => "main",
            Self::Release => "release",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum WmChoice {
    Hyprland,
    MangoWm,
}

impl WmChoice {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Hyprland => "hyprland",
            Self::MangoWm => "mangowm",
        }
    }

    pub fn label(self) -> &'static str {
        match self {
            Self::Hyprland => "Hyprland",
            Self::MangoWm => "MangoWM",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum BarPosition {
    Top,
    Bottom,
}

impl BarPosition {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Top => "top",
            Self::Bottom => "bottom",
        }
    }
}

#[derive(Debug, Clone, Default)]
pub struct ModuleAddon {
    pub id: String,
    pub name: String,
    pub description: String,
    pub category: String,
    pub deps_by_family: HashMap<String, Vec<String>>,
    pub installed: bool,
}

#[derive(Debug, Clone)]
pub struct InstallerState {
    pub step: usize,           // 0: Welcome, 1: Config, 2: Preferences, 3: Review, 4: Install
    pub config_substep: usize, // 0: Backup, 1: Stream, 2: Addons, 3: Shell
    pub loading_audit: bool,
    pub audit_error: String,
    pub distro_info: DistroInfo,
    pub hypr_exists: bool,
    pub hypr_files: i32,
    pub hypr_config_kind: String,
    pub hypr_managed_by_paithosh: bool,
    pub hypr_lua_supported: Option<bool>,
    pub mango_exists: bool,
    pub mango_managed_by_paithosh: bool,
    pub has_backend: bool,
    pub paithosh_exists: bool,
    pub polkit_agent_active: bool,
    pub sudo_not_required: bool,
    pub copr_needed: bool,
    pub distro_note: String,
    pub packages: Vec<PackageSpec>,
    pub missing_core_packages: Vec<PackageSpec>,
    pub missing_extra_packages: Vec<PackageSpec>,
    pub installed_extra_packages: Vec<PackageSpec>,
    pub missing_core_count: usize,
    pub selected_pkgs: HashMap<String, bool>,
    pub active_pkg_preset: PkgPreset,
    pub show_installed_pkgs: bool,

    // Dynamic Paithosh ecosystem modules (modules/*/module.json)
    pub ecosystem_modules: Vec<ModuleAddon>,
    pub opt_modules: HashMap<String, bool>,

    // User preferences
    pub opt_wm: WmChoice,
    pub opt_build_mango_source: bool,
    pub opt_update_stream: UpdateStream,
    pub opt_backup_hypr: bool,
    pub opt_sync_hypr: bool,
    pub opt_theme: String,
    pub opt_bar_pos: BarPosition,
    pub opt_autostart: bool,
    pub opt_setup_portals: bool,
    pub opt_install_sddm: bool,
    pub opt_install_paisho: bool,

    // Install execution state
    pub installing: bool,
    pub install_done: bool,
    pub install_exit_code: i32,
    pub install_progress: f32,
    pub step_ceiling: f32,
    pub current_log_line: String,
    pub show_full_log: bool,
    pub install_log: String,
    pub sudo_prompt_open: bool,
    pub sudo_prompt_error: String,
    pub sudo_password_input: String,
    pub is_dry_run: bool,

    // Release metadata
    pub loading_release: bool,
    pub release: ReleaseInfo,
}

impl InstallerState {
    pub fn new(is_dry_run: bool) -> Self {
        Self {
            step: 0,
            config_substep: 0,
            loading_audit: true,
            audit_error: String::new(),
            distro_info: DistroInfo {
                pretty: "Detecting...".to_string(),
                ..Default::default()
            },
            hypr_exists: false,
            hypr_files: 0,
            hypr_config_kind: "none".to_string(),
            hypr_managed_by_paithosh: false,
            hypr_lua_supported: None,
            mango_exists: false,
            mango_managed_by_paithosh: false,
            has_backend: false,
            paithosh_exists: false,
            polkit_agent_active: false,
            sudo_not_required: false,
            copr_needed: false,
            distro_note: String::new(),
            packages: Vec::new(),
            missing_core_packages: Vec::new(),
            missing_extra_packages: Vec::new(),
            installed_extra_packages: Vec::new(),
            missing_core_count: 0,
            selected_pkgs: HashMap::new(),
            active_pkg_preset: PkgPreset::Rec,
            show_installed_pkgs: false,
            ecosystem_modules: Vec::new(),
            opt_modules: HashMap::new(),
            opt_wm: WmChoice::Hyprland,
            opt_build_mango_source: false,
            opt_update_stream: UpdateStream::Main,
            opt_backup_hypr: true,
            opt_sync_hypr: true,
            opt_theme: "OLED Pure".to_string(),
            opt_bar_pos: BarPosition::Top,
            opt_autostart: true,
            opt_setup_portals: true,
            opt_install_sddm: true,
            opt_install_paisho: true,
            installing: false,
            install_done: false,
            install_exit_code: -1,
            install_progress: 0.0,
            step_ceiling: 0.20,
            current_log_line: String::new(),
            show_full_log: false,
            install_log: String::new(),
            sudo_prompt_open: false,
            sudo_prompt_error: String::new(),
            sudo_password_input: String::new(),
            is_dry_run,
            loading_release: true,
            release: ReleaseInfo::default(),
        }
    }

    pub fn is_core_pkg(p: &PackageSpec) -> bool {
        p.group == "core" || p.required
    }

    pub fn apply_audit_json(&mut self, raw: &str) -> Result<(), String> {
        let trimmed = raw.trim();
        if trimmed.is_empty() {
            let msg = "System audit produced no output.".to_string();
            self.loading_audit = false;
            self.audit_error = msg.clone();
            return Err(msg);
        }
        let data: AuditData = serde_json::from_str(trimmed).map_err(|e| {
            let msg = format!("Audit parse error: {e}");
            self.loading_audit = false;
            self.audit_error = msg.clone();
            self.install_log.push_str(&msg);
            self.install_log.push('\n');
            msg
        })?;

        self.loading_audit = false;
        self.audit_error.clear();
        self.copr_needed = data.distro.copr_needed;

        let mut notes = Vec::new();
        if self.copr_needed {
            notes.push("Fedora COPR lionheartp/Hyprland will be enabled automatically.");
        }
        if !data.distro.aur_warning.is_empty() {
            notes.push(data.distro.aur_warning.as_str());
        }
        if !data.distro.unsupported_note.is_empty() {
            notes.push(data.distro.unsupported_note.as_str());
        }
        self.distro_note = notes.join(" ");

        self.distro_info = data.distro;
        self.hypr_exists = data.configs.hypr_exists;
        self.hypr_files = data.configs.hypr_files;
        self.hypr_config_kind = if data.configs.hypr_config_kind.is_empty() {
            "none".to_string()
        } else {
            data.configs.hypr_config_kind
        };
        self.hypr_managed_by_paithosh = data.configs.hypr_managed_by_paithosh;
        self.hypr_lua_supported = data.configs.hypr_lua_supported;
        self.mango_exists = data.compositors.configs.mango_exists;
        self.mango_managed_by_paithosh = data.compositors.configs.mango_managed_by_paithosh;
        self.paithosh_exists = data.configs.paithosh_exists;
        self.polkit_agent_active = data.configs.polkit_agent_active;
        self.sudo_not_required = data.configs.sudo_not_required;
        self.packages = data.packages;

        self.rebuild_package_lists();
        self.select_package_preset(PkgPreset::Rec);
        Ok(())
    }

    pub fn rebuild_package_lists(&mut self) {
        let mut core_missing = Vec::new();
        let mut missing_extra = Vec::new();
        let mut installed_extra = Vec::new();
        for p in &self.packages {
            if Self::is_core_pkg(p) {
                if !p.installed {
                    core_missing.push(p.clone());
                }
                continue;
            }
            if p.installed {
                installed_extra.push(p.clone());
            } else {
                missing_extra.push(p.clone());
            }
        }
        self.missing_core_count = core_missing.len();
        self.missing_core_packages = core_missing;
        self.missing_extra_packages = missing_extra;
        self.installed_extra_packages = installed_extra;
    }

    pub fn select_package_preset(&mut self, mode: PkgPreset) {
        self.active_pkg_preset = mode;
        let mut next = HashMap::new();
        if mode != PkgPreset::Skip {
            for p in &self.missing_extra_packages {
                let pick = match mode {
                    PkgPreset::All => !p.opt_in_only,
                    PkgPreset::Rec => p.group == "wayland" || p.group == "system",
                    PkgPreset::Skip | PkgPreset::Custom => false,
                };
                if pick {
                    next.insert(p.id.clone(), true);
                }
            }
        }
        self.selected_pkgs = next;
    }

    pub fn probe_satisfied(probe: &str) -> bool {
        use std::os::unix::fs::PermissionsExt;
        let Some((kind, arg)) = probe.split_once(':') else {
            return false;
        };
        match kind {
            "bin" => {
                let path_var = std::env::var_os("PATH").unwrap_or_default();
                for bin in arg.split(',').map(str::trim).filter(|s| !s.is_empty()) {
                    for dir in std::env::split_paths(&path_var) {
                        let cand = dir.join(bin);
                        if cand.is_file()
                            && let Ok(meta) = std::fs::metadata(&cand)
                            && (meta.permissions().mode() & 0o111) != 0
                        {
                            return true;
                        }
                    }
                }
                false
            }
            "glob" => arg.split(';').map(str::trim).filter(|s| !s.is_empty()).any(glob_exists),
            _ => false,
        }
    }

    pub fn mango_source_build_available(&self) -> bool {
        self.opt_wm == WmChoice::MangoWm
            && self.packages.iter().any(|p| p.source_build_available)
    }

    pub fn load_ecosystem_modules(&mut self, repo_root: &Path) {
        let mod_dir = repo_root.join("modules");
        let Ok(entries) = std::fs::read_dir(&mod_dir) else {
            return;
        };
        let installed_root = std::env::var_os("PAITHOSH_MODULES_DIR")
            .filter(|v| !v.is_empty())
            .map(std::path::PathBuf::from)
            .unwrap_or_else(|| {
                let data_home = std::env::var_os("XDG_DATA_HOME")
                    .map(std::path::PathBuf::from)
                    .unwrap_or_else(|| {
                        std::env::var_os("HOME")
                            .map(|h| std::path::PathBuf::from(h).join(".local/share"))
                            .unwrap_or_else(|| std::path::PathBuf::from("/tmp"))
                    });
                data_home.join("paithosh-modules")
            });

        let mut list = Vec::new();
        for ent in entries.flatten() {
            let manifest_path = ent.path().join("module.json");
            if !manifest_path.is_file() {
                continue;
            }
            let Ok(raw) = std::fs::read_to_string(&manifest_path) else {
                continue;
            };
            let Ok(v) = serde_json::from_str::<serde_json::Value>(&raw) else {
                continue;
            };
            let id = v.get("id").and_then(|s| s.as_str()).unwrap_or("").trim().to_string();
            if id.is_empty() {
                continue;
            }
            let name = v.get("name").and_then(|s| s.as_str()).unwrap_or(&id).to_string();
            let description = v.get("description").and_then(|s| s.as_str()).unwrap_or("").to_string();
            let category = v.get("category").and_then(|s| s.as_str()).unwrap_or("App").to_string();
            let mut deps_by_family: HashMap<String, Vec<String>> = HashMap::new();
            if let Some(deps) = v.get("dependencies").and_then(|d| d.as_array()) {
                for dep in deps {
                    if dep.get("required").and_then(|r| r.as_bool()) == Some(false) {
                        continue;
                    }
                    if let Some(probe) = dep.get("probe").and_then(|p| p.as_str())
                        && Self::probe_satisfied(probe)
                    {
                        continue;
                    }
                    if let Some(pkgs) = dep.get("packages").and_then(|p| p.as_object()) {
                        for (fam, pval) in pkgs {
                            if let Some(ps) = pval.as_str() {
                                deps_by_family
                                    .entry(fam.clone())
                                    .or_default()
                                    .push(ps.to_string());
                            }
                        }
                    }
                }
            }
            let installed = installed_root.join(&id).is_dir();
            list.push(ModuleAddon {
                id,
                name,
                description,
                category,
                deps_by_family,
                installed,
            });
        }
        list.sort_by(|a, b| a.name.cmp(&b.name));
        self.ecosystem_modules = list;
    }

    pub fn toggle_module(&mut self, id: &str) {
        let cur = self.opt_modules.get(id).copied().unwrap_or(false);
        self.opt_modules.insert(id.to_string(), !cur);
    }

    pub fn selected_module_ids(&self) -> Vec<String> {
        self.ecosystem_modules
            .iter()
            .filter(|m| self.opt_modules.get(&m.id).copied().unwrap_or(false))
            .map(|m| m.id.clone())
            .collect()
    }

    pub fn estimated_install_mb(&self) -> u32 {
        let base_shell_mb = 48u32;
        let pkgs_mb = self.selected_pkg_list().len() as u32 * 18;
        let mods_mb = self.selected_module_ids().len() as u32 * 12;
        let paisho_mb = if self.opt_install_paisho { 14 } else { 0 };
        let sddm_mb = if self.opt_install_sddm { 4 } else { 0 };
        base_shell_mb + pkgs_mb + mods_mb + paisho_mb + sddm_mb
    }

    pub fn toggle_extra_pkg(&mut self, id: &str) {
        self.active_pkg_preset = PkgPreset::Custom;
        let cur = self.selected_pkgs.get(id).copied().unwrap_or(false);
        self.selected_pkgs.insert(id.to_string(), !cur);
    }

    pub fn selected_extra_count(&self) -> usize {
        self.missing_extra_packages
            .iter()
            .filter(|p| self.selected_pkgs.get(&p.id).copied().unwrap_or(false))
            .count()
    }

    fn append_pkg_tokens(out: &mut Vec<String>, seen: &mut HashSet<String>, pkg_str: &str) {
        for tok in pkg_str.split_whitespace() {
            if !tok.is_empty() && seen.insert(tok.to_string()) {
                out.push(tok.to_string());
            }
        }
    }

    pub fn selected_pkg_list(&self) -> Vec<String> {
        let mut out = Vec::new();
        let mut seen = HashSet::new();
        for p in &self.packages {
            if !p.installed && Self::is_core_pkg(p) {
                Self::append_pkg_tokens(&mut out, &mut seen, &p.pkg);
            }
        }
        for p in &self.missing_extra_packages {
            if self.selected_pkgs.get(&p.id).copied().unwrap_or(false) {
                Self::append_pkg_tokens(&mut out, &mut seen, &p.pkg);
            }
        }
        let fam = self.distro_info.family.as_str();
        for m in &self.ecosystem_modules {
            if self.opt_modules.get(&m.id).copied().unwrap_or(false)
                && let Some(pkgs) = m.deps_by_family.get(fam)
            {
                for ps in pkgs {
                    Self::append_pkg_tokens(&mut out, &mut seen, ps);
                }
            }
        }
        out
    }

    pub fn needs_privileged_ops(&self) -> bool {
        !self.selected_pkg_list().is_empty()
            || self.opt_install_paisho
            || self.opt_install_sddm
            || self.has_backend
    }

    pub fn needs_sudo_prompt(&self) -> bool {
        if self.is_dry_run || self.sudo_not_required {
            return false;
        }
        self.needs_privileged_ops()
    }

    pub fn can_navigate_to(&self, target_step: usize) -> bool {
        if self.installing || target_step >= 4 {
            return false;
        }
        target_step < 2 || (!self.loading_audit && self.audit_error.is_empty())
    }

    pub fn can_advance_from_current(&self) -> bool {
        !self.installing && (self.step == 0 || (!self.loading_audit && self.audit_error.is_empty()))
    }

    pub fn build_apply_args(&self, repo_root: &Path, has_sudo_pwd: bool) -> Vec<String> {
        let pkgs = self.selected_pkg_list().join(",");
        let mut cmd = vec![
            repo_root.join("installer/lib/apply.sh").to_string_lossy().into_owned(),
            "--wm".to_string(),
            self.opt_wm.as_str().to_string(),
            "--backup-hypr".to_string(),
            if (self.opt_wm != WmChoice::Hyprland || self.hypr_exists) && self.opt_backup_hypr { "true" } else { "false" }.to_string(),
            "--sync-hypr".to_string(),
            if self.opt_sync_hypr { "true" } else { "false" }.to_string(),
            "--packages".to_string(),
            pkgs,
            "--update-stream".to_string(),
            self.opt_update_stream.as_str().to_string(),
            "--theme".to_string(),
            self.opt_theme.clone(),
            "--bar-position".to_string(),
            self.opt_bar_pos.as_str().to_string(),
            "--autostart".to_string(),
            if self.opt_autostart { "true" } else { "false" }.to_string(),
            "--setup-portals".to_string(),
            if self.opt_setup_portals { "true" } else { "false" }.to_string(),
            "--install-sddm".to_string(),
            if self.opt_install_sddm { "true" } else { "false" }.to_string(),
            "--install-paisho".to_string(),
            if self.opt_install_paisho { "true" } else { "false" }.to_string(),
        ];
        if self.opt_wm == WmChoice::MangoWm && self.opt_build_mango_source {
            cmd.push("--build-mango-source".to_string());
            cmd.push("true".to_string());
        }
        let mods = self.selected_module_ids();
        if !mods.is_empty() {
            cmd.push("--modules".to_string());
            cmd.push(mods.join(","));
        }
        if has_sudo_pwd {
            cmd.push("--sudo-stdin".to_string());
        }
        if self.is_dry_run {
            cmd.push("--dry-run".to_string());
        }
        cmd
    }

    pub fn begin_install(&mut self) {
        self.step = 4;
        self.installing = true;
        self.install_done = false;
        self.install_exit_code = -1;
        self.install_progress = 0.04;
        self.step_ceiling = 0.20;
        self.current_log_line = "Preparing installation...".to_string();
        self.show_full_log = false;
        self.install_log = "Starting Paithosh installation...\n".to_string();
    }

    pub fn parse_apply_stdout_line(&mut self, line: &str) {
        if let Some(rest) = line.strip_prefix("STAGE|") {
            let mut parts = rest.splitn(2, '|');
            if let (Some(pct_s), Some(msg)) = (parts.next(), parts.next()) {
                if let Ok(pct) = pct_s.trim().parse::<f32>() {
                    let p = (pct / 100.0).clamp(0.0, 0.99);
                    if p > self.install_progress {
                        self.install_progress = p;
                    }
                    if p > self.step_ceiling {
                        self.step_ceiling = p;
                    }
                }
                let msg_t = msg.trim();
                if !msg_t.is_empty() {
                    self.current_log_line = msg_t.to_string();
                    if !msg_t.ends_with(")...") {
                        self.install_log.push_str(msg_t);
                        self.install_log.push('\n');
                    }
                }
                return;
            }
        }
        if let Some(rest) = line.strip_prefix("STEP|") {
            let mut parts = rest.splitn(2, '|');
            if let (Some(kn), Some(msg)) = (parts.next(), parts.next()) {
                let mut kn_it = kn.split('/');
                if let (Some(k_s), Some(n_s)) = (kn_it.next(), kn_it.next())
                    && let (Ok(k), Ok(n)) = (k_s.trim().parse::<f32>(), n_s.trim().parse::<f32>())
                    && n > 0.0
                {
                    let p = ((k - 0.5) / n).min(0.95);
                    if p > self.install_progress {
                        self.install_progress = p;
                    }
                    self.step_ceiling = (k / n).min(0.97);
                }
                let msg_t = msg.trim();
                if !msg_t.is_empty() {
                    self.current_log_line = msg_t.to_string();
                    self.install_log.push_str(msg_t);
                    self.install_log.push('\n');
                }
                return;
            }
        }
        self.install_log.push_str(line);
        self.install_log.push('\n');
        let trimmed = line.trim();
        if !trimmed.is_empty() {
            self.current_log_line = trimmed.to_string();
        }
        self.install_progress = (self.install_progress + 0.01).min(self.step_ceiling);
    }

    pub fn parse_apply_stderr_line(&mut self, line: &str) {
        self.install_log.push_str(line);
        self.install_log.push('\n');
        let trimmed = line.trim();
        if !trimmed.is_empty() {
            self.current_log_line = trimmed.to_string();
        }
    }

    pub fn handle_apply_exit(&mut self, code: i32) {
        self.install_exit_code = code;
        self.installing = false;
        if code == 42 {
            self.install_done = false;
            self.sudo_prompt_error = "Incorrect sudo password. Please try again.".to_string();
            self.sudo_prompt_open = true;
            return;
        }
        if code == 0 {
            self.install_progress = 1.0;
        }
        self.install_done = true;
    }

    pub fn build_post_install_launcher_cmd(&self, repo_root: &Path) -> Option<Vec<String>> {
        if !(self.install_done && self.install_exit_code == 0 && !self.is_dry_run) {
            return None;
        }
        let shell_dir = repo_root.join("shell").to_string_lossy().into_owned();
        let sync_hypr_flag = if self.opt_sync_hypr { "1" } else { "0" };
        let wm_flag = self.opt_wm.as_str();
        let script = concat!(
            "exec </dev/null >/dev/null 2>&1; ",
            "shell_dir=\"$1\"; sync_hypr=\"$2\"; wm=\"$3\"; uid=\"$(id -u)\"; ",
            "pkill -u \"$uid\" -x qs 2>/dev/null || true; ",
            "pkill -u \"$uid\" -x quickshell 2>/dev/null || true; ",
            "i=0; while [ $i -lt 30 ] && (pgrep -u \"$uid\" -x qs >/dev/null 2>&1 || pgrep -u \"$uid\" -x quickshell >/dev/null 2>&1); do ",
            "  sleep 0.1; i=$((i + 1)); ",
            "done; ",
            "pkill -9 -u \"$uid\" -x qs 2>/dev/null || true; ",
            "pkill -9 -u \"$uid\" -x quickshell 2>/dev/null || true; ",
            "if [ \"$sync_hypr\" = \"1\" ]; then ",
            "  if [ \"$wm\" = \"hyprland\" ] && [ -n \"${HYPRLAND_INSTANCE_SIGNATURE:-}\" ] && command -v hyprctl >/dev/null 2>&1; then ",
            "    hyprctl reload >/dev/null 2>&1 || true; sleep 0.2; ",
            "  elif [ \"$wm\" = \"mangowm\" ] && command -v mmsg >/dev/null 2>&1; then ",
            "    mmsg -d reload_config >/dev/null 2>&1 || true; sleep 0.2; ",
            "  fi; ",
            "fi; ",
            "if command -v qs >/dev/null 2>&1; then ",
            "  exec env QS_NO_RELOAD_POPUP=1 qs -d -p \"$shell_dir\" </dev/null >/dev/null 2>&1; ",
            "elif command -v quickshell >/dev/null 2>&1; then ",
            "  exec env QS_NO_RELOAD_POPUP=1 quickshell -d -p \"$shell_dir\" </dev/null >/dev/null 2>&1; ",
            "fi"
        );
        Some(vec![
            "setsid".to_string(),
            "-f".to_string(),
            "sh".to_string(),
            "-c".to_string(),
            script.to_string(),
            "_".to_string(),
            shell_dir,
            sync_hypr_flag.to_string(),
            wm_flag.to_string(),
        ])
    }
}

fn wildcard_match(pat: &str, text: &str) -> bool {
    if !pat.contains('*') {
        return pat == text;
    }
    let mut parts = pat.split('*');
    let first = parts.next().unwrap_or("");
    if !text.starts_with(first) {
        return false;
    }
    let mut rest = &text[first.len()..];
    let last = pat.rsplit('*').next().unwrap_or("");
    let mid: Vec<&str> = parts.collect();
    for (i, part) in mid.iter().enumerate() {
        if i + 1 == mid.len() {
            return rest.ends_with(last);
        }
        let Some(pos) = rest.find(part) else {
            return false;
        };
        rest = &rest[pos + part.len()..];
    }
    true
}

fn glob_match_parts(base: &Path, parts: &[&str]) -> bool {
    let Some((&seg, rest)) = parts.split_first() else {
        return base.exists();
    };
    if seg.is_empty() {
        return glob_match_parts(base, rest);
    }
    if !seg.contains('*') {
        let next = base.join(seg);
        return next.exists() && glob_match_parts(&next, rest);
    }
    let Ok(entries) = std::fs::read_dir(base) else {
        return false;
    };
    entries.flatten().any(|e| {
        e.file_name()
            .to_str()
            .is_some_and(|n| wildcard_match(seg, n))
            && glob_match_parts(&e.path(), rest)
    })
}

fn glob_exists(pat: &str) -> bool {
    if !pat.contains('*') {
        return Path::new(pat).exists();
    }
    let (base, rem) = if let Some(stripped) = pat.strip_prefix('/') {
        (Path::new("/"), stripped)
    } else {
        (Path::new("."), pat)
    };
    let parts: Vec<&str> = rem.split('/').collect();
    glob_match_parts(base, &parts)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample_audit_json(pkg_mgr: &str, polkit: bool, sudo_nr: bool) -> String {
        serde_json::json!({
            "distro": {
                "id": "arch",
                "family": "arch",
                "pkgMgr": pkg_mgr,
                "pretty": "Arch Linux",
                "coprNeeded": false,
                "aurWarning": "",
                "unsupportedNote": ""
            },
            "configs": {
                "hyprExists": true,
                "hyprFiles": 5,
                "hyprConfigKind": "lua",
                "hyprManagedByPaithosh": true,
                "hyprLuaSupported": true,
                "paithoshExists": false,
                "polkitAgentActive": polkit,
                "sudoNotRequired": sudo_nr
            },
            "packages": [
                { "id": "cursor-render", "group": "core", "required": true, "optInOnly": false, "bin": "cursor-render", "pkg": "python-cairo librsvg python-gobject", "label": "Cursor Renderer", "installed": false },
                { "id": "git", "group": "core", "required": true, "optInOnly": false, "bin": "git", "pkg": "git", "label": "Git", "installed": true },
                { "id": "grim", "group": "wayland", "required": false, "optInOnly": false, "bin": "grim", "pkg": "grim", "label": "Grim", "installed": false },
                { "id": "portal-py", "group": "wayland", "required": false, "optInOnly": false, "bin": "portal-py", "pkg": "python-dbus python-gobject", "label": "Portal Py", "installed": false },
                { "id": "wpctl", "group": "system", "required": false, "optInOnly": false, "bin": "wpctl", "pkg": "wireplumber", "label": "WirePlumber", "installed": true },
                { "id": "ffmpeg", "group": "optional", "required": false, "optInOnly": false, "bin": "ffmpeg", "pkg": "ffmpeg", "label": "FFmpeg", "installed": false },
                { "id": "opentabletdriver", "group": "optional", "required": false, "optInOnly": true, "bin": "otd-daemon", "pkg": "opentabletdriver", "label": "OpenTabletDriver", "installed": false }
            ]
        }).to_string()
    }

    #[test]
    fn preset_and_multi_token_dedup() {
        let mut st = InstallerState::new(false);
        st.apply_audit_json(&sample_audit_json("pacman", true, false)).unwrap();

        assert_eq!(st.missing_core_count, 1);
        assert_eq!(st.missing_extra_packages.len(), 4);
        assert_eq!(st.installed_extra_packages.len(), 1);
        assert_eq!(st.selected_extra_count(), 2);

        // Dedup python-gobject across cursor-render and portal-py
        assert_eq!(
            st.selected_pkg_list(),
            vec!["python-cairo", "librsvg", "python-gobject", "grim", "python-dbus"]
        );

        st.select_package_preset(PkgPreset::All);
        assert_eq!(st.selected_extra_count(), 3); // excludes opentabletdriver
        assert!(!st.selected_pkg_list().contains(&"opentabletdriver".to_string()));

        st.select_package_preset(PkgPreset::Skip);
        assert_eq!(st.selected_extra_count(), 0);
        // Core still included
        assert_eq!(st.selected_pkg_list(), vec!["python-cairo", "librsvg", "python-gobject"]);
    }

    #[test]
    fn sudo_prompt_truth_table() {
        for dry_run in [false, true] {
            for polkit in [false, true] {
                for sudo_nr in [false, true] {
                    for mgr in ["pacman", "paru"] {
                        let mut st = InstallerState::new(dry_run);
                        st.apply_audit_json(&sample_audit_json(mgr, polkit, sudo_nr)).unwrap();
                        let expected = !dry_run && !sudo_nr;
                        assert_eq!(
                            st.needs_sudo_prompt(),
                            expected,
                            "dry={dry_run} polkit={polkit} sudo_nr={sudo_nr} mgr={mgr}"
                        );
                    }
                }
            }
        }

        // Even with 0 packages selected, Paisho or SDDM still require sudo prompt
        let mut st = InstallerState::new(false);
        assert!(st.selected_pkg_list().is_empty());
        assert!(st.needs_sudo_prompt());
        st.opt_install_paisho = false;
        assert!(st.needs_sudo_prompt()); // SDDM still true
        st.opt_install_sddm = false;
        assert!(!st.needs_sudo_prompt());
        st.has_backend = true;
        assert!(st.needs_sudo_prompt()); // backend/ requires installing /usr/local/bin/paithosh
    }

    #[test]
    fn mango_audit_and_dir_glob() {
        let raw = serde_json::json!({
            "distro": { "id": "fedora", "family": "fedora", "pkgMgr": "dnf5", "pretty": "Fedora" },
            "compositors": {
                "configs": { "mangoExists": true, "mangoManagedByPaithosh": true }
            },
            "configs": {},
            "packages": [
                { "id": "mango", "group": "core", "required": false, "optInOnly": true, "sourceBuildAvailable": true, "pkg": "", "label": "MangoWM", "installed": false }
            ]
        })
        .to_string();
        let mut st = InstallerState::new(false);
        st.opt_wm = WmChoice::MangoWm;
        st.apply_audit_json(&raw).unwrap();
        assert!(st.mango_exists);
        assert!(st.mango_managed_by_paithosh);
        assert!(st.mango_source_build_available());

        let tmp = std::env::temp_dir().join(format!("paithosh-glob-{}", std::process::id()));
        let target = tmp.join("lib64/sub/libdemo.so");
        std::fs::create_dir_all(target.parent().unwrap()).unwrap();
        std::fs::write(&target, b"").unwrap();
        let pat = format!("glob:{}/lib*/sub/lib*.so", tmp.display());
        assert!(InstallerState::probe_satisfied(&pat));
        let miss = format!("glob:{}/lib*/sub/missing*.so", tmp.display());
        assert!(!InstallerState::probe_satisfied(&miss));
        let _ = std::fs::remove_dir_all(&tmp);
    }

    #[test]
    fn step_progress_and_exit_42() {
        let mut st = InstallerState::new(false);
        st.begin_install();
        st.parse_apply_stdout_line("STEP|2/6|Installing selected system packages...");
        assert!((st.install_progress - 0.25).abs() < 1e-5);
        assert!((st.step_ceiling - (2.0 / 6.0)).abs() < 1e-5);
        st.parse_apply_stdout_line("STAGE|74|Building Blackspace compositor (smithay)...");
        assert!((st.install_progress - 0.74).abs() < 1e-5);
        assert_eq!(st.current_log_line, "Building Blackspace compositor (smithay)...");
        st.parse_apply_stdout_line("STAGE|50|Should not regress");
        assert!((st.install_progress - 0.74).abs() < 1e-5);
        st.handle_apply_exit(42);
        assert!(!st.install_done);
        assert!(st.sudo_prompt_open);
        assert_eq!(st.sudo_prompt_error, "Incorrect sudo password. Please try again.");
    }

    #[test]
    fn module_dep_probe_and_optional_filtering() {
        let tmp = std::env::temp_dir().join(format!("paithosh-mod-probe-{}", std::process::id()));
        let mod_dir = tmp.join("modules/demo");
        std::fs::create_dir_all(&mod_dir).unwrap();
        std::fs::write(
            mod_dir.join("module.json"),
            serde_json::json!({
                "id": "demo",
                "name": "Demo",
                "dependencies": [
                    { "id": "sh", "probe": "bin:sh", "required": true, "packages": { "fedora": "bash" } },
                    { "id": "opt", "probe": "bin:definitely-missing-opt", "required": false, "packages": { "fedora": "ffmpeg-free" } },
                    { "id": "req", "probe": "bin:definitely-missing-req", "required": true, "packages": { "fedora": "needed-pkg" } }
                ]
            })
            .to_string(),
        )
        .unwrap();

        let mut st = InstallerState::new(false);
        st.distro_info.family = "fedora".to_string();
        st.load_ecosystem_modules(&tmp);
        assert_eq!(st.ecosystem_modules.len(), 1);
        assert_eq!(
            st.ecosystem_modules[0].deps_by_family.get("fedora"),
            Some(&vec!["needed-pkg".to_string()])
        );
        let _ = std::fs::remove_dir_all(&tmp);
    }

    #[test]
    fn launcher_cmd_guards() {
        let mut st = InstallerState::new(true);
        st.install_done = true;
        st.install_exit_code = 0;
        assert!(st.build_post_install_launcher_cmd(Path::new("/repo")).is_none());

        st.is_dry_run = false;
        let cmd = st.build_post_install_launcher_cmd(Path::new("/repo")).unwrap();
        assert_eq!(cmd[0], "setsid");
        assert_eq!(cmd[6], "/repo/shell");
        assert_eq!(cmd[7], "1");
    }
}
