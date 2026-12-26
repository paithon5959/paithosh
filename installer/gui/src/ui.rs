use crate::anim::{eval_snow_particles, Easing, SplashState, TweenBank};
use crate::fonts::{FontEngine, FontFamily, FontWeight};
use crate::icons::IconCache;
use crate::render::{Canvas, FRect};
use crate::state::{BarPosition, InstallerState, PkgPreset, UpdateStream, WmChoice};
use crate::theme::{LiveTheme, Rgba, ThemeBlender, DANGER, DANGER_TEXT, INFO, OK, PRESET_CATALOG, WARN};

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum HitAction {
    None,
    DragWindow,
    NavStep(usize),
    NavConfigSubstep(usize),
    Close,
    Back,
    NextOrInstall,
    RetryInstall,
    Finish,
    RetryAudit,
    SetStream(UpdateStream),
    SetWm(WmChoice),
    ToggleBuildMangoSource,
    SetSyncHypr(bool),
    ToggleBackupHypr,
    SetPkgPreset(PkgPreset),
    ToggleExtraPkg(String),
    ToggleInstalledAccordion,
    ToggleModule(String),
    SelectTheme(String),
    SetBarPos(BarPosition),
    ToggleAutostart,
    TogglePortals,
    ToggleSddm,
    TogglePaisho,
    ToggleShowLog,
    SudoCancel,
    SudoSubmit,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ScrollRegion {
    Changelogs = 0,
    Step1 = 1,
    Step2 = 2,
    InstallLog = 3,
}

pub struct UiEngine {
    pub tweens: TweenBank,
    pub splash: SplashState,
    pub theme_blender: ThemeBlender,
    pub snow_tick: f32,
    pub caret_ms: f32,
    pub hover_pos: (f32, f32),
    pub pressed_id: Option<String>,
    pub scroll_offsets: [f32; 4],
    pub scroll_targets: [f32; 4],
    pub hit_rects: Vec<(FRect, HitAction, String, bool)>,
    pub scroll_rects: Vec<(FRect, ScrollRegion, f32)>,
    pub audit_boxes: Vec<(String, FRect, FRect)>,
    pub auto_scroll_log: bool,
    pub standalone_window: bool,
    last_rendered_step: usize,
    last_rendered_substep: usize,
    step_slide_from: f32,
    step_slide_elapsed: f32,
    cached_log_len: usize,
    cached_log_width: i32,
    cached_log_lines: Vec<String>,
}

impl UiEngine {
    pub fn new(initial_theme: &str, standalone_window: bool) -> Self {
        Self {
            tweens: TweenBank::default(),
            splash: SplashState::new(),
            theme_blender: ThemeBlender::new(initial_theme),
            snow_tick: 0.0,
            caret_ms: 0.0,
            hover_pos: (-1000.0, -1000.0),
            pressed_id: None,
            scroll_offsets: [0.0; 4],
            scroll_targets: [0.0; 4],
            hit_rects: Vec::new(),
            scroll_rects: Vec::new(),
            audit_boxes: Vec::new(),
            auto_scroll_log: true,
            standalone_window,
            last_rendered_step: 0,
            last_rendered_substep: 0,
            step_slide_from: 0.0,
            step_slide_elapsed: 220.0,
            cached_log_len: usize::MAX,
            cached_log_width: -1,
            cached_log_lines: Vec::new(),
        }
    }

    pub fn tick(&mut self, dt_ms: f32) -> bool {
        let mut dirty = false;
        if self.splash.tick(dt_ms) {
            dirty = true;
        }
        if self.theme_blender.tick(dt_ms) {
            dirty = true;
        }
        if self.tweens.tick_all(dt_ms) {
            dirty = true;
        }
        if self.step_slide_elapsed < 220.0 {
            self.step_slide_elapsed = (self.step_slide_elapsed + dt_ms).min(220.0);
            dirty = true;
        }
        let scroll_alpha = 1.0 - (-dt_ms.max(0.0) / 45.0).exp();
        for i in 0..4 {
            let diff = self.scroll_targets[i] - self.scroll_offsets[i];
            if diff.abs() > 0.25 {
                self.scroll_offsets[i] += diff * scroll_alpha;
                dirty = true;
            } else if diff != 0.0 {
                self.scroll_offsets[i] = self.scroll_targets[i];
                dirty = true;
            }
        }
        if !self.splash.done && self.splash.scrim_alpha > 0.15 {
            self.snow_tick = (self.snow_tick + dt_ms / 9500.0).rem_euclid(1.0);
            dirty = true;
        }
        self.caret_ms = (self.caret_ms + dt_ms) % 1000.0;
        dirty
    }

    pub fn is_step_sliding(&self) -> bool {
        self.step_slide_elapsed < 220.0
    }

    pub fn is_scrolling(&self) -> bool {
        (0..4).any(|i| (self.scroll_targets[i] - self.scroll_offsets[i]).abs() > 0.25)
    }

    pub fn hovered_cursor_hand(&self) -> bool {
        let (hx, hy) = self.hover_pos;
        self.hit_rects
            .iter()
            .rev()
            .find(|(r, _, _, _)| r.contains(hx, hy))
            .is_some_and(|(_, act, _, is_text)| !matches!(act, HitAction::None | HitAction::DragWindow) && !*is_text)
    }

    pub fn hit_test(&self, x: f32, y: f32) -> Option<(HitAction, String)> {
        for (r, act, id, _) in self.hit_rects.iter().rev() {
            if r.contains(x, y) {
                return Some((act.clone(), id.clone()));
            }
        }
        None
    }

    pub fn scroll_at(&mut self, x: f32, y: f32, delta_y: f32) -> bool {
        for (r, reg, max_s) in self.scroll_rects.iter().rev() {
            if r.contains(x, y) {
                let idx = *reg as usize;
                let prev = self.scroll_targets[idx];
                let next = (prev + delta_y).clamp(0.0, (*max_s).max(0.0));
                if *reg == ScrollRegion::InstallLog && delta_y < 0.0 {
                    self.auto_scroll_log = false;
                } else if *reg == ScrollRegion::InstallLog && (next - *max_s).abs() < 2.0 {
                    self.auto_scroll_log = true;
                }
                self.scroll_targets[idx] = next;
                return (next - prev).abs() > 0.1;
            }
        }
        false
    }

    fn is_hovered(&self, r: FRect) -> bool {
        r.contains(self.hover_pos.0, self.hover_pos.1)
    }

    fn is_pressed(&self, id: &str) -> bool {
        self.pressed_id.as_deref() == Some(id)
    }

    fn push_hit(&mut self, r: FRect, action: HitAction, id: impl Into<String>, is_text: bool) {
        self.hit_rects.push((r, action, id.into(), is_text));
    }

    fn scale_rect(r: FRect, s: f32) -> FRect {
        if (s - 1.0).abs() < 1e-4 {
            return r;
        }
        let nw = r.w * s;
        let nh = r.h * s;
        FRect::new(r.x + (r.w - nw) * 0.5, r.y + (r.h - nh) * 0.5, nw, nh)
    }

    #[allow(clippy::too_many_arguments)]
    fn draw_pill_button(
        &mut self,
        c: &mut Canvas,
        fonts: &mut FontEngine,
        icons: &mut IconCache,
        t: &LiveTheme,
        id: &str,
        r: FRect,
        text: &str,
        icon: Option<&'static str>,
        active: bool,
        enabled: bool,
        radius: f32,
        font_px: f32,
        h_pad: f32,
        action: HitAction,
    ) {
        let hovered = enabled && self.is_hovered(r);
        let pressed = enabled && self.is_pressed(id);
        let sc = self.tweens.animate(
            &format!("btn_sc:{id}"),
            1.0,
            if pressed { 0.94 } else { 1.0 },
            160.0,
            Easing::OutBack(135),
        );
        let hov_t = self.tweens.animate(
            &format!("btn_hov:{id}"),
            0.0,
            if hovered { 1.0 } else { 0.0 },
            150.0,
            Easing::OutCubic,
        );
        let sr = Self::scale_rect(r, sc);

        let bg = if active {
            t.accent.with_alpha_f(if enabled { 1.0 } else { 0.36 })
        } else {
            let a = t.card_alpha + (t.hover_alpha - t.card_alpha) * hov_t;
            t.text.with_alpha_f(if enabled { a } else { a * 0.36 })
        };
        let fg = if active {
            t.accent_fg.with_alpha_f(if enabled { 1.0 } else { 0.45 })
        } else {
            t.text.with_alpha_f(if enabled { 1.0 } else { 0.36 })
        };

        c.push_clip(sr, radius);
        c.fill_rounded_rect(sr, radius, bg);
        if !active {
            c.stroke_rounded_rect(sr, radius, 1.0, t.text.with_alpha_f(if enabled { 0.08 + 0.08 * hov_t } else { 0.04 }));
        }

        let icon_sz = if font_px <= 11.5 { 13.0 } else { 14.0 };
        let gap = if icon.is_some() && !text.is_empty() { 6.0 } else { 0.0 };
        let max_tw = (sr.w - h_pad * 2.0 - if icon.is_some() { icon_sz + gap } else { 0.0 }).max(0.0);
        let elided = fonts.elide_right(text, FontFamily::Sans, FontWeight::DemiBold, font_px, max_tw);
        let tw = fonts.measure_width(&elided, FontFamily::Sans, FontWeight::DemiBold, font_px);
        let total_w = tw + if icon.is_some() { icon_sz + gap } else { 0.0 };
        let mut cx = sr.x + (sr.w - total_w) * 0.5;
        if let Some(ic) = icon {
            c.draw_icon(icons, ic, cx, sr.y + (sr.h - icon_sz) * 0.5, icon_sz, Some(fg), 0.0);
            cx += icon_sz + gap;
        }
        if !elided.is_empty() {
            let lh = fonts.line_height(FontFamily::Sans, FontWeight::DemiBold, font_px);
            c.draw_text(fonts, &elided, cx, sr.y + (sr.h - lh) * 0.5, FontFamily::Sans, FontWeight::DemiBold, font_px, fg);
        }
        c.pop_clip();

        if enabled {
            self.push_hit(r, action, id, false);
        }
    }

    fn draw_switch(
        &mut self,
        c: &mut Canvas,
        t: &LiveTheme,
        id: &str,
        x: f32,
        y: f32,
        checked: bool,
        hovered: bool,
    ) {
        let r = FRect::new(x, y, 38.0, 22.0);
        let pos_t = self.tweens.animate(
            &format!("sw:{id}"),
            if checked { 1.0 } else { 0.0 },
            if checked { 1.0 } else { 0.0 },
            220.0,
            Easing::OutBack(115),
        );
        let bg = if checked {
            t.accent
        } else {
            t.text.with_alpha_f(if hovered { 0.18 } else { 0.12 })
        };
        let border = if checked { t.accent } else { t.border_subtle };
        c.fill_rounded_rect(r, 11.0, bg);
        c.stroke_rounded_rect(r, 11.0, 1.0, border);
        let thumb_x = x + 3.0 + (r.w - 16.0 - 6.0) * pos_t;
        let thumb_col = if checked { t.accent_fg } else { t.text };
        c.fill_rounded_rect(FRect::new(thumb_x, y + 3.0, 16.0, 16.0), 8.0, thumb_col);
    }

    #[allow(clippy::too_many_arguments)]
    pub fn render(
        &mut self,
        c: &mut Canvas,
        fonts: &mut FontEngine,
        icons: &mut IconCache,
        state: &InstallerState,
        logical_w: f32,
        logical_h: f32,
    ) {
        self.hit_rects.clear();
        self.scroll_rects.clear();
        self.audit_boxes.clear();

        let t = self.theme_blender.live;

        // 1. Fullscreen Scrim + Splash Glow + Snow (single fill pass!)
        let scrim_a = if self.standalone_window { 0.94 } else { self.splash.scrim_alpha };
        c.fill_background((scrim_a * 255.0).round() as u8);

        if self.splash.splash_glow > 0.002 {
            c.draw_splash_glow(self.splash.splash_glow, self.splash.splash_shader_time, t.text);
        }

        for dot in eval_snow_particles(self.snow_tick, logical_w, logical_h, scrim_a) {
            c.fill_circle(dot.x + dot.size * 0.5, dot.y + dot.size * 0.5, dot.size * 0.5, t.text.with_alpha_f(dot.alpha));
        }

        // 2. Welcome Splash Emblem (+40% larger: 208px, cached 320px bitmap scaled on GPU!)
        if self.splash.splash_opacity > 0.01 && !self.standalone_window {
            let cx = logical_w * 0.5;
            let cy = logical_h * 0.5;
            let sz = 208.0 * self.splash.splash_scale;
            let ex = cx - sz * 0.5;
            let ey = cy - sz * 0.5 - 24.0;
            c.draw_icon_scaled(icons, "paithosh-body", ex, ey, sz, 320, self.splash.splash_opacity);

            if self.splash.splash_orb_opacity > 0.01 {
                let orb_sz = sz * (3.3 / 24.0) * self.splash.splash_orb_scale;
                let ox = ex + sz * (8.6 / 24.0) + self.splash.splash_orb_offset_x * self.splash.splash_scale * 1.4;
                let oy = ey + sz * (9.4 / 24.0) + self.splash.splash_orb_offset_y * self.splash.splash_scale * 1.4;
                c.fill_circle(ox, oy, orb_sz * 0.5, t.text.with_alpha_f(self.splash.splash_orb_opacity * self.splash.splash_opacity));
            }
            let title_w = fonts.measure_width("Paithosh", FontFamily::Sans, FontWeight::DemiBold, 26.0);
            c.draw_text(
                fonts,
                "Paithosh",
                cx - title_w * 0.5,
                ey + sz + 22.0,
                FontFamily::Sans,
                FontWeight::DemiBold,
                26.0,
                t.text.with_alpha_f(self.splash.splash_opacity),
            );
        }

        // 3. Centered Dialog Card
        let dlg_op = if self.standalone_window { 1.0 } else { self.splash.dialog_opacity };
        let dlg_sc = if self.standalone_window { 1.0 } else { self.splash.dialog_scale };
        if dlg_op <= 0.01 {
            return;
        }

        let base_w = if self.standalone_window { logical_w } else { (logical_w - 64.0).min(980.0).max(520.0) };
        let base_h = if self.standalone_window { logical_h } else { (logical_h - 64.0).min(660.0).max(400.0) };
        let dlg_r = Self::scale_rect(
            FRect::new((logical_w - base_w) * 0.5, (logical_h - base_h) * 0.5, base_w, base_h),
            dlg_sc,
        );

        c.push_clip(dlg_r, 16.0);
        c.fill_rounded_rect(dlg_r, 16.0, t.surface_bg.with_alpha_f(dlg_op));

        // Left Sidebar (236px, Theme.pillBg with matching left 16px corners — zero Mask!)
        let side_w = 236.0;
        let side_r = FRect::new(dlg_r.x, dlg_r.y, side_w, dlg_r.h);
        c.push_clip(side_r, 0.0);
        c.fill_left_rounded_rect(side_r, 16.0, t.pill_bg.with_alpha_f(dlg_op));
        self.render_sidebar(c, fonts, icons, &t, state, side_r);
        c.pop_clip();

        // Vertical Divider
        c.fill_rect(FRect::new(dlg_r.x + side_w, dlg_r.y, 1.0, dlg_r.h), t.border_subtle);

        // Right Content Column
        let right_r = FRect::new(dlg_r.x + side_w + 1.0, dlg_r.y, dlg_r.w - side_w - 1.0, dlg_r.h);
        c.push_clip(right_r, 0.0);
        self.render_right_pane(c, fonts, icons, &t, state, right_r);
        c.pop_clip();

        // Outer Card Border
        c.stroke_rounded_rect(dlg_r, 16.0, 1.0, t.border_subtle);
        c.pop_clip();

        // 4. Inline Sudo Password Modal Overlay
        let sudo_op = self.tweens.animate(
            "sudo_op",
            if state.sudo_prompt_open { 1.0 } else { 0.0 },
            if state.sudo_prompt_open { 1.0 } else { 0.0 },
            150.0,
            Easing::OutCubic,
        );
        if state.sudo_prompt_open || sudo_op > 0.01 {
            self.render_sudo_modal(c, fonts, icons, &t, state, logical_w, logical_h, sudo_op);
        }
    }

    fn render_sidebar(
        &mut self,
        c: &mut Canvas,
        fonts: &mut FontEngine,
        icons: &mut IconCache,
        t: &LiveTheme,
        state: &InstallerState,
        side_r: FRect,
    ) {
        let m = 16.0;
        let inner_w = side_r.w - m * 2.0;
        let mut y = side_r.y + m;

        // Brand Row
        let well = FRect::new(side_r.x + m, y, 34.0, 34.0);
        c.fill_rounded_rect(well, 10.0, t.accent.with_alpha_f(0.14));
        c.stroke_rounded_rect(well, 10.0, 1.0, t.accent.with_alpha_f(0.30));
        c.draw_icon(icons, "paithosh", well.x + 7.5, well.y + 7.5, 19.0, None, 0.0);

        let tx = well.x + 44.0;
        let tw = (inner_w - 44.0).max(10.0);
        let title_r = FRect::new(tx, y + 2.0, tw, 17.0);
        self.audit_boxes.push(("sidebar_title".into(), title_r, side_r));
        c.draw_text(fonts, &fonts.elide_right("Paithosh", FontFamily::Sans, FontWeight::Bold, 14.0, tw), tx, y + 2.0, FontFamily::Sans, FontWeight::Bold, 14.0, t.text);
        c.draw_text(fonts, &fonts.elide_right("Shell Installer", FontFamily::Sans, FontWeight::Regular, 11.0, tw), tx, y + 19.0, FontFamily::Sans, FontWeight::Regular, 11.0, t.text_sub);
        y += 46.0;

        // Distro Pill
        let dp_r = FRect::new(side_r.x + m, y, inner_w, 28.0);
        c.push_clip(dp_r, 8.0);
        c.fill_rounded_rect(dp_r, 8.0, t.card_bg);
        c.stroke_rounded_rect(dp_r, 8.0, 1.0, t.border_subtle);
        let d_txt = fonts.elide_right(&state.distro_info.pretty, FontFamily::Sans, FontWeight::Medium, 11.0, inner_w - 16.0);
        let d_w = fonts.measure_width(&d_txt, FontFamily::Sans, FontWeight::Medium, 11.0);
        c.draw_text(fonts, &d_txt, dp_r.x + (dp_r.w - d_w) * 0.5, dp_r.y + 7.0, FontFamily::Sans, FontWeight::Medium, 11.0, t.accent);
        c.pop_clip();
        y += 40.0;

        c.fill_rect(FRect::new(side_r.x + m, y, inner_w, 1.0), t.border_subtle);
        y += 13.0;

        // 5 Nav Steps
        let nav_items = [
            ("1. Welcome", "Version & changelogs", "home"),
            ("2. Config", "Backup, stream, addons & shell", "sliders"),
            ("3. Preferences", "Pre-configured themes", "palette"),
            ("4. Review", "Summary & disk estimate", "check"),
            ("5. Install", "Apply & progress", "terminal"),
        ];
        for (idx, (title, sub, icon)) in nav_items.iter().enumerate() {
            let nr = FRect::new(side_r.x + m, y, inner_w, 48.0);
            let active = state.step == idx;
            let done = state.step > idx;
            let can_click = state.can_navigate_to(idx);
            let hovered = can_click && self.is_hovered(nr);
            let nav_id = format!("nav_{idx}");
            let pressed = can_click && self.is_pressed(&nav_id);

            let sc = self.tweens.animate(&format!("nav_sc:{idx}"), 1.0, if pressed { 0.96 } else { 1.0 }, 140.0, Easing::OutBack(135));
            let pill_h = self.tweens.animate(&format!("nav_pill:{idx}"), if active { 15.0 } else { 0.0 }, if active { 15.0 } else { 0.0 }, 200.0, Easing::OutBack(120));
            let sr = Self::scale_rect(nr, sc);

            let bg = if active {
                t.accent.with_alpha_f(0.14)
            } else if hovered {
                t.card_hover
            } else {
                Rgba::new(0, 0, 0, 0)
            };
            c.push_clip(sr, 10.0);
            c.fill_rounded_rect(sr, 10.0, bg);
            if active {
                c.stroke_rounded_rect(sr, 10.0, 1.0, t.accent.with_alpha_f(0.42));
            }
            if pill_h > 0.5 {
                c.fill_rounded_rect(FRect::new(sr.x + 3.0, sr.y + (sr.h - pill_h) * 0.5, 3.0, pill_h), 1.5, t.accent);
            }
            let ic_name = if done { "check" } else { *icon };
            let ic_col = if active { t.accent } else if done { OK } else { t.text_sub };
            c.draw_icon(icons, ic_name, sr.x + 12.0, sr.y + 16.0, 16.0, Some(ic_col), 0.0);

            let t_w = (sr.w - 48.0).max(10.0);
            let t_wt = if active { FontWeight::DemiBold } else { FontWeight::Medium };
            let t_col = if active { t.text } else { t.text_sub };
            c.draw_text(fonts, &fonts.elide_right(title, FontFamily::Sans, t_wt, 12.0, t_w), sr.x + 38.0, sr.y + 8.0, FontFamily::Sans, t_wt, 12.0, t_col);
            c.draw_text(fonts, &fonts.elide_right(sub, FontFamily::Sans, FontWeight::Regular, 10.0, t_w), sr.x + 38.0, sr.y + 25.0, FontFamily::Sans, FontWeight::Regular, 10.0, t.text_muted);
            c.pop_clip();

            if can_click {
                self.push_hit(nr, HitAction::NavStep(idx), nav_id, false);
            }
            y += 56.0;
        }

        // Summary Footer Card at bottom
        let show_core = !state.loading_audit && state.missing_core_count > 0;
        let sum_h = if show_core { 104.0 } else { 86.0 };
        let sum_r = FRect::new(side_r.x + m, side_r.y + side_r.h - m - sum_h, inner_w, sum_h);
        c.push_clip(sum_r, 10.0);
        c.fill_rounded_rect(sum_r, 10.0, t.card_bg);
        c.stroke_rounded_rect(sum_r, 10.0, 1.0, t.border_subtle);
        let mut sy = sum_r.y + 10.0;
        c.draw_text(fonts, "Summary", sum_r.x + 10.0, sy, FontFamily::Sans, FontWeight::DemiBold, 10.0, t.text_sub);
        sy += 17.0;

        let mut draw_sum_row = |label: &str, val: &str, fam: FontFamily, val_col: Rgba| {
            c.draw_text(fonts, label, sum_r.x + 10.0, sy, FontFamily::Sans, FontWeight::Regular, 11.0, t.text_muted);
            let max_vw = (sum_r.w - 72.0).max(20.0);
            let ev = fonts.elide_right(val, fam, FontWeight::Regular, 11.0, max_vw);
            let vw = fonts.measure_width(&ev, fam, FontWeight::Regular, 11.0);
            c.draw_text(fonts, &ev, sum_r.x + sum_r.w - 10.0 - vw, sy, fam, FontWeight::Regular, 11.0, val_col);
            sy += 18.0;
        };

        let stream_txt = if state.opt_update_stream == UpdateStream::Release { "Release" } else { "Main" };
        draw_sum_row("Stream", stream_txt, FontFamily::Mono, t.text);
        let theme_txt = format!("{} ({})", state.opt_theme, state.opt_bar_pos.as_str());
        draw_sum_row("Theme", &theme_txt, FontFamily::Sans, t.text);
        if show_core {
            let core_txt = format!("{} required", state.missing_core_count);
            draw_sum_row("Core", &core_txt, FontFamily::Mono, WARN);
        }
        let ext_txt = format!("{} selected", state.selected_extra_count());
        draw_sum_row("Extras", &ext_txt, FontFamily::Mono, t.text);
        c.pop_clip();
    }

    fn render_right_pane(
        &mut self,
        c: &mut Canvas,
        fonts: &mut FontEngine,
        icons: &mut IconCache,
        t: &LiveTheme,
        state: &InstallerState,
        right_r: FRect,
    ) {
        // Header (54px)
        let hdr_r = FRect::new(right_r.x, right_r.y, right_r.w, 54.0);
        if self.standalone_window {
            self.push_hit(FRect::new(hdr_r.x, hdr_r.y, hdr_r.w - 110.0, hdr_r.h), HitAction::DragWindow, "drag_hdr", false);
        }
        let step_title = match state.step {
            0 => "Welcome to Paithosh",
            1 => match state.config_substep {
                0 => "Backup Your Data",
                1 => "Update Stream",
                2 => "Addons & Packages",
                _ => "Shell Settings",
            },
            2 => "Visual Preferences & Theme",
            3 => "Is This What You Need?",
            _ => "Installing Paithosh",
        };
        let hdr_tw = (hdr_r.w - 130.0).max(20.0);
        c.draw_text(fonts, &fonts.elide_right(step_title, FontFamily::Sans, FontWeight::DemiBold, 16.0, hdr_tw), hdr_r.x + 22.0, hdr_r.y + 16.0, FontFamily::Sans, FontWeight::DemiBold, 16.0, t.text);

        let close_r = FRect::new(hdr_r.x + hdr_r.w - 18.0 - 84.0, hdr_r.y + 12.0, 84.0, 30.0);
        self.draw_pill_button(c, fonts, icons, t, "close", close_r, "Close", Some("close"), false, !state.installing, 10.0, 12.0, 12.0, HitAction::Close);
        c.fill_rect(FRect::new(right_r.x, right_r.y + 54.0, right_r.w, 1.0), t.border_subtle);

        // Footer (60px)
        let ftr_y = right_r.y + right_r.h - 60.0;
        c.fill_rect(FRect::new(right_r.x, ftr_y, right_r.w, 1.0), t.border_subtle);
        let ftr_r = FRect::new(right_r.x, ftr_y + 1.0, right_r.w, 59.0);

        let show_back = (state.step > 0 && state.step < 4) || (state.step == 4 && state.install_done && state.install_exit_code != 0);
        if show_back {
            let back_r = FRect::new(ftr_r.x + 20.0, ftr_r.y + 14.0, 84.0, 32.0);
            self.draw_pill_button(c, fonts, icons, t, "back", back_r, "Back", None, false, true, 10.0, 12.0, 12.0, HitAction::Back);
        }

        let mut rx = ftr_r.x + ftr_r.w - 20.0;
        if state.step < 4 {
            let is_install = state.step == 3;
            let lbl = if is_install { "Install Now" } else { "Next" };
            let ic = if is_install { "download" } else { "chevron-right" };
            let bw = if is_install { 122.0 } else { 88.0 };
            rx -= bw;
            let next_r = FRect::new(rx, ftr_r.y + 14.0, bw, 32.0);
            self.draw_pill_button(c, fonts, icons, t, "next", next_r, lbl, Some(ic), true, state.can_advance_from_current(), 10.0, 12.0, 12.0, HitAction::NextOrInstall);
        } else if state.install_done {
            let finish_lbl = if state.install_exit_code == 0 && !state.is_dry_run { "Finish & Launch" } else { "Finish" };
            let fw = if state.install_exit_code == 0 && !state.is_dry_run { 146.0 } else { 92.0 };
            rx -= fw;
            let fin_r = FRect::new(rx, ftr_r.y + 14.0, fw, 32.0);
            self.draw_pill_button(c, fonts, icons, t, "finish", fin_r, finish_lbl, Some("check"), state.install_exit_code == 0, true, 10.0, 12.0, 12.0, HitAction::Finish);

            if state.install_exit_code != 0 {
                rx -= 96.0;
                let retry_r = FRect::new(rx, ftr_r.y + 14.0, 86.0, 32.0);
                self.draw_pill_button(c, fonts, icons, t, "retry", retry_r, "Retry", Some("refresh"), true, true, 10.0, 12.0, 12.0, HitAction::RetryInstall);
            }
        }

        // Sub-step pill bar for Step 1 (Config)
        let mut body_top = right_r.y + 72.0;
        if state.step == 1 {
            let sub_y = right_r.y + 66.0;
            let sub_w = right_r.w - 40.0;
            let tab_w = (sub_w - 24.0) * 0.25;
            let tabs = [
                (0, "1. Backup"),
                (1, "2. Stream"),
                (2, "3. Addons"),
                (3, "4. Shell"),
            ];
            for (si, lbl) in tabs {
                let tr = FRect::new(right_r.x + 20.0 + si as f32 * (tab_w + 8.0), sub_y, tab_w, 28.0);
                let act = state.config_substep == si;
                self.draw_pill_button(c, fonts, icons, t, &format!("cfg_tab_{si}"), tr, lbl, None, act, true, 8.0, 11.0, 8.0, HitAction::NavConfigSubstep(si));
            }
            body_top = right_r.y + 108.0;
        }

        // Body Content Area (pooled mask clip + 220ms OutCubic slide transition on step/substep change!)
        let cur_key = state.step * 10 + if state.step == 1 { state.config_substep } else { 0 };
        let prev_key = self.last_rendered_step * 10 + if self.last_rendered_step == 1 { self.last_rendered_substep } else { 0 };
        if cur_key != prev_key {
            self.step_slide_from = if cur_key > prev_key { 24.0 } else { -24.0 };
            self.step_slide_elapsed = 0.0;
            self.last_rendered_step = state.step;
            self.last_rendered_substep = state.config_substep;
            self.scroll_offsets[ScrollRegion::Step1 as usize] = 0.0;
            self.scroll_targets[ScrollRegion::Step1 as usize] = 0.0;
        }
        let slide_t = crate::anim::out_cubic((self.step_slide_elapsed / 220.0).clamp(0.0, 1.0));
        let slide_x = self.step_slide_from * (1.0 - slide_t);

        let body_clip = FRect::new(right_r.x + 20.0, body_top, right_r.w - 40.0, (ftr_y - body_top - 16.0).max(60.0));
        let body_r = FRect::new(body_clip.x + slide_x, body_clip.y, body_clip.w, body_clip.h);
        c.push_masked_clip(body_clip, 0.0);
        match state.step {
            0 => self.render_step0(c, fonts, icons, t, state, body_r),
            1 => self.render_step1(c, fonts, icons, t, state, body_r),
            2 => self.render_step2(c, fonts, icons, t, state, body_r),
            3 => self.render_step_review(c, fonts, icons, t, state, body_r),
            _ => self.render_step3(c, fonts, icons, t, state, body_r),
        }
        c.pop_masked_clip();
    }

    fn render_step0(
        &mut self,
        c: &mut Canvas,
        fonts: &mut FontEngine,
        icons: &mut IconCache,
        t: &LiveTheme,
        state: &InstallerState,
        body_r: FRect,
    ) {
        let mut y = body_r.y;

        // Hero Version Card (h=92)
        let hero_r = FRect::new(body_r.x, y, body_r.w, 92.0);
        c.push_clip(hero_r, 14.0);
        c.fill_rounded_rect(hero_r, 14.0, t.card_bg);
        c.stroke_rounded_rect(hero_r, 14.0, 1.0, t.border_subtle);

        let icon_well = FRect::new(hero_r.x + 16.0, hero_r.y + 20.0, 52.0, 52.0);
        c.fill_rounded_rect(icon_well, 14.0, t.pill_bg);
        c.stroke_rounded_rect(icon_well, 14.0, 1.0, t.accent.with_alpha_f(0.35));
        c.draw_icon(icons, "paithosh", icon_well.x + 11.0, icon_well.y + 11.0, 30.0, None, 0.0);

        let tx = icon_well.x + 66.0;
        let tw = (hero_r.x + hero_r.w - 16.0 - tx).max(20.0);
        c.draw_text(fonts, "Paithosh", tx, hero_r.y + 23.0, FontFamily::Sans, FontWeight::Bold, 16.0, t.text);
        let title_w = fonts.measure_width("Paithosh", FontFamily::Sans, FontWeight::Bold, 16.0);
        let vw = fonts.measure_width(&state.release.version, FontFamily::Mono, FontWeight::DemiBold, 11.0) + 14.0;
        let badge_r = FRect::new((tx + title_w + 8.0).min(hero_r.x + hero_r.w - 16.0 - vw), hero_r.y + 22.0, vw, 22.0);
        c.fill_rounded_rect(badge_r, 6.0, t.accent.with_alpha_f(0.16));
        c.draw_text(fonts, &state.release.version, badge_r.x + 7.0, badge_r.y + 4.0, FontFamily::Mono, FontWeight::DemiBold, 11.0, t.accent);

        let sub_full = format!("Minimal Dynamic Island desktop shell for {} & Quickshell.", state.opt_wm.label());
        let sub = fonts.elide_right(&sub_full, FontFamily::Sans, FontWeight::Regular, 12.0, tw);
        c.draw_text(fonts, &sub, tx, hero_r.y + 49.0, FontFamily::Sans, FontWeight::Regular, 12.0, t.text_sub);
        c.pop_clip();
        y += 106.0;

        // DIY Project Note at bottom
        let note_text = format!(
            "Paithosh is a personal DIY shell for {}. You stay in full control of every package and config change \u{2014} keeping a backup of your setup is always a good idea.",
            state.opt_wm.label()
        );
        let note_lines = fonts.wrap_lines(
            &note_text,
            FontFamily::Sans,
            FontWeight::Regular,
            11.0,
            body_r.w - 24.0,
        );
        let note_h = 24.0 + 22.0 + note_lines.len() as f32 * 16.0;
        let note_r = FRect::new(body_r.x, body_r.y + body_r.h - note_h, body_r.w, note_h);

        // Changelogs Card fills remaining height
        let cl_h = (note_r.y - 14.0 - y).max(90.0);
        let cl_r = FRect::new(body_r.x, y, body_r.w, cl_h);
        c.push_clip(cl_r, 12.0);
        c.fill_rounded_rect(cl_r, 12.0, t.surface_raised);
        c.stroke_rounded_rect(cl_r, 12.0, 1.0, t.border_subtle);
        c.draw_text(fonts, "Changelogs", cl_r.x + 16.0, cl_r.y + 15.0, FontFamily::Sans, FontWeight::DemiBold, 13.0, t.text);

        let rel_status = if state.loading_release {
            "Syncing GitHub release...".to_string()
        } else if state.release.from_github {
            if state.release.date.is_empty() {
                "GitHub Release".to_string()
            } else {
                format!("GitHub Release \u{00b7} {}", state.release.date)
            }
        } else {
            "Local release notes".to_string()
        };
        let rsw = fonts.measure_width(&rel_status, FontFamily::Mono, FontWeight::Regular, 10.0);
        c.draw_text(fonts, &rel_status, cl_r.x + cl_r.w - 16.0 - rsw, cl_r.y + 17.0, FontFamily::Mono, FontWeight::Regular, 10.0, t.text_muted);

        let cl_vp = FRect::new(cl_r.x + 16.0, cl_r.y + 42.0, cl_r.w - 32.0, cl_r.h - 56.0);
        let mut total_cl_h = 0.0f32;
        let mut wrapped_items = Vec::new();
        for item in &state.release.changelogs {
            let lines = fonts.wrap_lines(item, FontFamily::Sans, FontWeight::Regular, 12.0, cl_vp.w - 8.0);
            total_cl_h += lines.len() as f32 * 17.0 + 8.0;
            wrapped_items.push(lines);
        }
        let max_cl_s = (total_cl_h - cl_vp.h).max(0.0);
        self.scroll_offsets[ScrollRegion::Changelogs as usize] = self.scroll_offsets[ScrollRegion::Changelogs as usize].min(max_cl_s);
        self.scroll_targets[ScrollRegion::Changelogs as usize] = self.scroll_targets[ScrollRegion::Changelogs as usize].min(max_cl_s);
        let sy_off = self.scroll_offsets[ScrollRegion::Changelogs as usize];
        self.scroll_rects.push((cl_vp, ScrollRegion::Changelogs, max_cl_s));

        c.push_clip(cl_vp, 0.0);
        let mut cy = cl_vp.y - sy_off;
        for lines in wrapped_items {
            for ln in lines {
                if cy + 17.0 >= cl_vp.y && cy <= cl_vp.y + cl_vp.h {
                    c.draw_text(fonts, &ln, cl_vp.x, cy, FontFamily::Sans, FontWeight::Regular, 12.0, t.text_sub);
                }
                cy += 17.0;
            }
            cy += 8.0;
        }
        c.pop_clip();
        c.pop_clip();

        // Draw DIY Note
        c.push_clip(note_r, 12.0);
        c.fill_rounded_rect(note_r, 12.0, t.card_bg);
        c.stroke_rounded_rect(note_r, 12.0, 1.0, t.border_subtle);
        c.draw_icon(icons, "info", note_r.x + 12.0, note_r.y + 13.0, 14.0, Some(t.text_sub), 0.0);
        c.draw_text(fonts, "DIY Project Note", note_r.x + 34.0, note_r.y + 12.0, FontFamily::Sans, FontWeight::DemiBold, 12.0, t.text);
        let mut ny = note_r.y + 34.0;
        for ln in note_lines {
            c.draw_text(fonts, &ln, note_r.x + 12.0, ny, FontFamily::Sans, FontWeight::Regular, 11.0, t.text_muted);
            ny += 16.0;
        }
        c.pop_clip();
    }

    fn render_step1(
        &mut self,
        c: &mut Canvas,
        fonts: &mut FontEngine,
        icons: &mut IconCache,
        t: &LiveTheme,
        state: &InstallerState,
        body_r: FRect,
    ) {
        let mut content_h = 0.0f32;
        let off = self.scroll_offsets[ScrollRegion::Step1 as usize];
        let view_w = body_r.w - 8.0;
        let mut y = body_r.y - off;
        let y0_base = y;

        // Audit error card (shown on any Config sub-step if audit failed)
        if !state.audit_error.is_empty() {
            let err_lines = fonts.wrap_lines(&state.audit_error, FontFamily::Sans, FontWeight::Regular, 12.0, view_w - 130.0);
            let eh = (err_lines.len() as f32 * 17.0 + 24.0).max(52.0);
            let er = FRect::new(body_r.x, y, view_w, eh);
            c.push_clip(er, 12.0);
            c.fill_rounded_rect(er, 12.0, DANGER.with_alpha_f(0.12));
            c.stroke_rounded_rect(er, 12.0, 1.0, DANGER.with_alpha_f(0.45));
            c.draw_icon(icons, "alert-triangle", er.x + 12.0, er.y + (eh - 16.0) * 0.5, 16.0, Some(DANGER), 0.0);
            let mut ey = er.y + 12.0;
            for ln in err_lines {
                c.draw_text(fonts, &ln, er.x + 38.0, ey, FontFamily::Sans, FontWeight::Regular, 12.0, DANGER_TEXT);
                ey += 17.0;
            }
            let rbtn = FRect::new(er.x + er.w - 92.0, er.y + (eh - 30.0) * 0.5, 80.0, 30.0);
            self.draw_pill_button(c, fonts, icons, t, "retry_audit", rbtn, "Retry", Some("refresh"), false, true, 9.0, 12.0, 10.0, HitAction::RetryAudit);
            c.pop_clip();
            y += eh + 12.0;
        }

        match state.config_substep {
            // 2.1 Compositor & Backup
            0 => {
                c.draw_text(fonts, "Window Manager / Compositor", body_r.x, y, FontFamily::Sans, FontWeight::DemiBold, 11.0, t.text_muted);
                y += 18.0;
                let wm_w = (view_w - 8.0) / 2.0;
                let wms = [
                    (WmChoice::Hyprland, "Hyprland", "Full effects & Lua"),
                    (WmChoice::MangoWm, "MangoWM", "Experimental • SceneFX"),
                ];
                for (wi, (wval, wt, ws)) in wms.iter().enumerate() {
                    let wr = FRect::new(body_r.x + wi as f32 * (wm_w + 8.0), y, wm_w, 50.0);
                    let act = state.opt_wm == *wval;
                    let wh = self.is_hovered(wr);
                    let wid = format!("wm_{wi}");
                    let wsc = self.tweens.animate(&format!("sc:{wid}"), 1.0, if self.is_pressed(&wid) { 0.97 } else { 1.0 }, 140.0, Easing::OutBack(135));
                    let wsr = Self::scale_rect(wr, wsc);
                    c.push_clip(wsr, 10.0);
                    c.fill_rounded_rect(wsr, 10.0, if act { t.accent.with_alpha_f(0.14) } else if wh { t.card_hover } else { t.card_bg });
                    c.stroke_rounded_rect(wsr, 10.0, if act { 1.5 } else { 1.0 }, if act { t.accent } else { t.border_subtle });
                    let wtw = (wsr.w - 20.0).max(10.0);
                    c.draw_text(fonts, &fonts.elide_right(wt, FontFamily::Sans, FontWeight::DemiBold, 12.0, wtw), wsr.x + 10.0, wsr.y + 9.0, FontFamily::Sans, FontWeight::DemiBold, 12.0, t.text);
                    c.draw_text(fonts, &fonts.elide_right(ws, FontFamily::Sans, FontWeight::Regular, 10.0, wtw), wsr.x + 10.0, wsr.y + 27.0, FontFamily::Sans, FontWeight::Regular, 10.0, t.text_sub);
                    c.pop_clip();
                    self.push_hit(wr, HitAction::SetWm(*wval), wid, false);
                }
                y += 60.0;

                if state.opt_wm != WmChoice::Hyprland {
                    let eg_h = 58.0;
                    let eg = FRect::new(body_r.x, y, view_w, eg_h);
                    c.push_clip(eg, 12.0);
                    c.fill_rounded_rect(eg, 12.0, t.card_bg);
                    c.stroke_rounded_rect(eg, 12.0, 1.0, WARN.with_alpha_f(0.36));
                    let eiw = FRect::new(eg.x + 14.0, eg.y + 14.0, 30.0, 30.0);
                    c.fill_rounded_rect(eiw, 8.0, WARN.with_alpha_f(0.14));
                    c.stroke_rounded_rect(eiw, 8.0, 1.0, WARN.with_alpha_f(0.32));
                    c.draw_icon(icons, "alert-triangle", eiw.x + 7.5, eiw.y + 7.5, 15.0, Some(WARN), 0.0);
                    let etw = (eg.w - 72.0).max(10.0);
                    let etitle = format!("{} support is experimental", state.opt_wm.label());
                    c.draw_text(fonts, &fonts.elide_right(&etitle, FontFamily::Sans, FontWeight::DemiBold, 13.0, etw), eg.x + 56.0, eg.y + 12.0, FontFamily::Sans, FontWeight::DemiBold, 13.0, t.text);
                    c.draw_text(fonts, &fonts.elide_right("Visual effects, dynamic tiling, or automation may be limited compared to Hyprland.", FontFamily::Sans, FontWeight::Regular, 11.0, etw), eg.x + 56.0, eg.y + 30.0, FontFamily::Sans, FontWeight::Regular, 11.0, t.text_sub);
                    c.pop_clip();
                    y += eg_h + 10.0;
                }

                if state.mango_source_build_available() {
                    let br = FRect::new(body_r.x, y, view_w, 58.0);
                    let bh = self.is_hovered(br);
                    let bsc = self.tweens.animate("sc:mango_src", 1.0, if self.is_pressed("mango_src") { 0.99 } else { 1.0 }, 140.0, Easing::OutBack(135));
                    let sr = Self::scale_rect(br, bsc);
                    c.push_clip(sr, 12.0);
                    c.fill_rounded_rect(sr, 12.0, if bh { t.card_hover } else { t.card_bg });
                    c.stroke_rounded_rect(sr, 12.0, 1.0, if state.opt_build_mango_source { t.accent.with_alpha_f(0.42) } else { t.border_subtle });
                    let iw = FRect::new(sr.x + 14.0, sr.y + 14.0, 30.0, 30.0);
                    c.fill_rounded_rect(iw, 8.0, if state.opt_build_mango_source { t.accent.with_alpha_f(0.16) } else { t.surface_raised });
                    c.stroke_rounded_rect(iw, 8.0, 1.0, if state.opt_build_mango_source { t.accent.with_alpha_f(0.35) } else { t.border_subtle });
                    c.draw_icon(icons, "terminal", iw.x + 7.5, iw.y + 7.5, 15.0, Some(if state.opt_build_mango_source { t.accent } else { t.text_sub }), 0.0);
                    let tw = (sr.w - 118.0).max(10.0);
                    c.draw_text(fonts, &fonts.elide_right("Build MangoWM from source", FontFamily::Sans, FontWeight::Medium, 13.0, tw), sr.x + 56.0, sr.y + 12.0, FontFamily::Sans, FontWeight::Medium, 13.0, t.text);
                    c.draw_text(fonts, &fonts.elide_right("Clone and build MangoWM via meson/ninja on this distro", FontFamily::Sans, FontWeight::Regular, 11.0, tw), sr.x + 56.0, sr.y + 30.0, FontFamily::Sans, FontWeight::Regular, 11.0, t.text_sub);
                    self.draw_switch(c, t, "mango_src", sr.x + sr.w - 52.0, sr.y + 18.0, state.opt_build_mango_source, bh);
                    c.pop_clip();
                    self.push_hit(br, HitAction::ToggleBuildMangoSource, "mango_src", false);
                    y += 70.0;
                }

                let is_mango = state.opt_wm == WmChoice::MangoWm;
                let wm_lbl = state.opt_wm.label();
                let cfg_dir = if is_mango { "~/.config/mango" } else { "~/.config/hypr" };
                let wm_cfg_exists = if is_mango { state.mango_exists } else { state.hypr_exists };

                c.draw_text(fonts, &format!("{wm_lbl} Configuration & Backup"), body_r.x, y, FontFamily::Sans, FontWeight::DemiBold, 11.0, t.text_muted);
                y += 20.0;
                if wm_cfg_exists {
                    let hg_h = 175.0;
                    let hg = FRect::new(body_r.x, y, view_w, hg_h);
                    c.push_clip(hg, 12.0);
                    c.fill_rounded_rect(hg, 12.0, t.card_bg);
                    c.stroke_rounded_rect(hg, 12.0, 1.0, WARN.with_alpha_f(0.36));

                    let iw = FRect::new(hg.x + 14.0, hg.y + 14.0, 30.0, 30.0);
                    c.fill_rounded_rect(iw, 8.0, WARN.with_alpha_f(0.14));
                    c.stroke_rounded_rect(iw, 8.0, 1.0, WARN.with_alpha_f(0.32));
                    c.draw_icon(icons, "alert-triangle", iw.x + 7.5, iw.y + 7.5, 15.0, Some(WARN), 0.0);

                    let hx = hg.x + 54.0;
                    let detected_title = format!("Existing {cfg_dir} detected");
                    c.draw_text(fonts, &detected_title, hx, hg.y + 13.0, FontFamily::Sans, FontWeight::DemiBold, 13.0, t.text);
                    let meta = if is_mango {
                        if state.mango_managed_by_paithosh {
                            "managed".to_string()
                        } else {
                            "existing".to_string()
                        }
                    } else {
                        let kind_lbl = match state.hypr_config_kind.as_str() {
                            "lua" => "Lua",
                            "conf" => "conf",
                            _ => "custom",
                        };
                        format!("{} files \u{2022} {kind_lbl}", state.hypr_files)
                    };
                    let mw = fonts.measure_width(&meta, FontFamily::Mono, FontWeight::Medium, 10.0) + 10.0;
                    let title_w = fonts.measure_width(&detected_title, FontFamily::Sans, FontWeight::DemiBold, 13.0);
                    let mr = FRect::new((hx + title_w + 8.0).min(hg.x + hg.w - 14.0 - mw), hg.y + 13.0, mw, 18.0);
                    c.fill_rounded_rect(mr, 5.0, WARN.with_alpha_f(0.14));
                    c.draw_text(fonts, &meta, mr.x + 5.0, mr.y + 2.5, FontFamily::Mono, FontWeight::Medium, 10.0, WARN);

                    let h_sub = if state.opt_sync_hypr {
                        if is_mango {
                            "Replace ~/.config/mango with Paithosh MangoWM defaults."
                        } else {
                            "Replace ~/.config/hypr with Paithosh modular Lua defaults."
                        }
                    } else if is_mango {
                        "Keep existing config and source paithosh.conf."
                    } else if state.hypr_config_kind == "lua" {
                        "Keep existing config and only add Paithosh autostart."
                    } else {
                        "Keep existing config and append exec-once to hyprland.conf."
                    };
                    c.draw_text(fonts, &fonts.elide_right(h_sub, FontFamily::Sans, FontWeight::Regular, 11.0, hg.x + hg.w - 14.0 - hx), hx, hg.y + 33.0, FontFamily::Sans, FontWeight::Regular, 11.0, t.text_sub);

                    let m_w = (hg.w - 28.0 - 8.0) * 0.5;
                    let default_sub = if is_mango { "Clean MangoWM setup" } else { "Clean modular Lua setup" };
                    let modes = [
                        (true, "Replace with Defaults", default_sub, "code"),
                        (false, "Keep Existing Config", "Only inject autostart", "folder"),
                    ];
                    for (mi, (val, mt, ms, mic)) in modes.iter().enumerate() {
                        let mcr = FRect::new(hg.x + 14.0 + mi as f32 * (m_w + 8.0), hg.y + 56.0, m_w, 52.0);
                        let act = state.opt_sync_hypr == *val;
                        let mh = self.is_hovered(mcr);
                        let mid = format!("hypr_mode_{mi}");
                        let msc = self.tweens.animate(&format!("sc:{mid}"), 1.0, if self.is_pressed(&mid) { 0.97 } else { 1.0 }, 140.0, Easing::OutBack(135));
                        let msr = Self::scale_rect(mcr, msc);
                        c.push_clip(msr, 9.0);
                        c.fill_rounded_rect(msr, 9.0, if act { t.accent.with_alpha_f(0.14) } else if mh { t.card_hover } else { t.surface_raised });
                        c.stroke_rounded_rect(msr, 9.0, if act { 1.5 } else { 1.0 }, if act { t.accent } else { t.border_subtle });
                        c.draw_icon(icons, mic, msr.x + 12.0, msr.y + 18.5, 15.0, Some(if act { t.accent } else { t.text_muted }), 0.0);
                        let mtw = (msr.w - 49.0).max(10.0);
                        c.draw_text(fonts, &fonts.elide_right(mt, FontFamily::Sans, FontWeight::DemiBold, 12.0, mtw), msr.x + 37.0, msr.y + 10.0, FontFamily::Sans, FontWeight::DemiBold, 12.0, t.text);
                        c.draw_text(fonts, &fonts.elide_right(ms, FontFamily::Sans, FontWeight::Regular, 10.0, mtw), msr.x + 37.0, msr.y + 27.0, FontFamily::Sans, FontWeight::Regular, 10.0, t.text_sub);
                        c.pop_clip();
                        self.push_hit(mcr, HitAction::SetSyncHypr(*val), mid, false);
                    }

                    c.fill_rect(FRect::new(hg.x, hg.y + 120.0, hg.w, 1.0), t.border_subtle);

                    let bkp_r = FRect::new(hg.x, hg.y + 121.0, hg.w, 54.0);
                    let bkp_h = self.is_hovered(bkp_r);
                    if bkp_h {
                        c.fill_rect(bkp_r, t.card_hover);
                    }
                    let biw = FRect::new(bkp_r.x + 14.0, bkp_r.y + 12.0, 30.0, 30.0);
                    c.fill_rounded_rect(biw, 8.0, if state.opt_backup_hypr { OK.with_alpha_f(0.14) } else { t.surface_raised });
                    c.stroke_rounded_rect(biw, 8.0, 1.0, if state.opt_backup_hypr { OK.with_alpha_f(0.35) } else { t.border_subtle });
                    c.draw_icon(icons, "archive", biw.x + 7.5, biw.y + 7.5, 15.0, Some(if state.opt_backup_hypr { OK } else { t.text_sub }), 0.0);

                    let btx = bkp_r.x + 56.0;
                    let btw = (bkp_r.w - 118.0).max(10.0);
                    let bkp_title = format!("Backup old {wm_lbl} config");
                    c.draw_text(fonts, &fonts.elide_right(&bkp_title, FontFamily::Sans, FontWeight::Medium, 13.0, btw), btx, bkp_r.y + 10.0, FontFamily::Sans, FontWeight::Medium, 13.0, t.text);
                    let (b_sub, b_fam) = if state.opt_backup_hypr {
                        (format!("Saves snapshot to {cfg_dir}.bak.<timestamp>"), FontFamily::Mono)
                    } else if state.opt_sync_hypr {
                        (format!("Overwrite {cfg_dir} without backup"), FontFamily::Sans)
                    } else {
                        ("Update existing config in-place".to_string(), FontFamily::Sans)
                    };
                    c.draw_text(fonts, &fonts.elide_right(&b_sub, b_fam, FontWeight::Regular, 11.0, btw), btx, bkp_r.y + 28.0, b_fam, FontWeight::Regular, 11.0, t.text_sub);
                    self.draw_switch(c, t, "bkp_hypr", bkp_r.x + bkp_r.w - 52.0, bkp_r.y + 16.0, state.opt_backup_hypr, bkp_h);
                    c.pop_clip();
                    self.push_hit(bkp_r, HitAction::ToggleBackupHypr, "bkp_hypr", false);
                    y += hg_h + 12.0;
                } else if !state.loading_audit && state.audit_error.is_empty() {
                    let cr = FRect::new(body_r.x, y, view_w, 58.0);
                    let ch = self.is_hovered(cr);
                    let csc = self.tweens.animate("sc:clean_sync", 1.0, if self.is_pressed("clean_sync") { 0.99 } else { 1.0 }, 140.0, Easing::OutBack(135));
                    let sr = Self::scale_rect(cr, csc);
                    c.push_clip(sr, 12.0);
                    c.fill_rounded_rect(sr, 12.0, if ch { t.card_hover } else { t.card_bg });
                    c.stroke_rounded_rect(sr, 12.0, 1.0, if state.opt_sync_hypr { t.accent.with_alpha_f(0.42) } else { t.border_subtle });
                    let iw = FRect::new(sr.x + 14.0, sr.y + 14.0, 30.0, 30.0);
                    c.fill_rounded_rect(iw, 8.0, if state.opt_sync_hypr { t.accent.with_alpha_f(0.16) } else { t.surface_raised });
                    c.stroke_rounded_rect(iw, 8.0, 1.0, if state.opt_sync_hypr { t.accent.with_alpha_f(0.35) } else { t.border_subtle });
                    c.draw_icon(icons, "code", iw.x + 7.5, iw.y + 7.5, 15.0, Some(if state.opt_sync_hypr { t.accent } else { t.text_sub }), 0.0);
                    let tw = (sr.w - 118.0).max(10.0);
                    let sync_title = format!("Install Paithosh {wm_lbl} Defaults");
                    c.draw_text(fonts, &fonts.elide_right(&sync_title, FontFamily::Sans, FontWeight::Medium, 13.0, tw), sr.x + 56.0, sr.y + 12.0, FontFamily::Sans, FontWeight::Medium, 13.0, t.text);
                    let s_txt = if state.opt_sync_hypr {
                        if is_mango {
                            "Copies MangoWM config (config.conf, paithosh.conf) to ~/.config/mango"
                        } else {
                            "Copies modular Lua config (binds, monitors, theme) to ~/.config/hypr"
                        }
                    } else if is_mango {
                        "Skipped \u{2014} only a minimal paithosh.conf autostart will be created"
                    } else {
                        "Skipped \u{2014} only a minimal hyprland.conf autostart will be created"
                    };
                    c.draw_text(fonts, &fonts.elide_right(s_txt, FontFamily::Sans, FontWeight::Regular, 11.0, tw), sr.x + 56.0, sr.y + 30.0, FontFamily::Sans, FontWeight::Regular, 11.0, t.text_sub);
                    self.draw_switch(c, t, "clean_sync", sr.x + sr.w - 52.0, sr.y + 18.0, state.opt_sync_hypr, ch);
                    c.pop_clip();
                    self.push_hit(cr, HitAction::SetSyncHypr(!state.opt_sync_hypr), "clean_sync", false);
                    y += 70.0;
                }

                // Lua warning banner
                if !is_mango && state.hypr_lua_supported == Some(false) && state.opt_sync_hypr {
                    let lines = fonts.wrap_lines(
                        "Installed Hyprland binary does not appear to link liblua. Hyprland 0.57+ with Lua support is required for Paithosh's modular Lua configuration.",
                        FontFamily::Sans,
                        FontWeight::Regular,
                        11.0,
                        view_w - 45.0,
                    );
                    let bh = lines.len() as f32 * 16.0 + 20.0;
                    let br = FRect::new(body_r.x, y, view_w, bh);
                    c.push_clip(br, 10.0);
                    c.fill_rounded_rect(br, 10.0, WARN.with_alpha_f(0.10));
                    c.stroke_rounded_rect(br, 10.0, 1.0, WARN.with_alpha_f(0.40));
                    c.draw_icon(icons, "alert-triangle", br.x + 10.0, br.y + (bh - 15.0) * 0.5, 15.0, Some(WARN), 0.0);
                    let mut ly = br.y + 10.0;
                    for ln in lines {
                        c.draw_text(fonts, &ln, br.x + 35.0, ly, FontFamily::Sans, FontWeight::Regular, 11.0, t.text_sub);
                        ly += 16.0;
                    }
                    c.pop_clip();
                    y += bh + 12.0;
                }

                // Concise What Changes note card
                let note_r = FRect::new(body_r.x, y, view_w, 72.0);
                c.push_clip(note_r, 12.0);
                c.fill_rounded_rect(note_r, 12.0, t.surface_raised);
                c.stroke_rounded_rect(note_r, 12.0, 1.0, t.border_subtle);
                c.draw_icon(icons, "info", note_r.x + 14.0, note_r.y + 14.0, 15.0, Some(t.text_sub), 0.0);
                c.draw_text(fonts, "What gets touched", note_r.x + 38.0, note_r.y + 12.0, FontFamily::Sans, FontWeight::DemiBold, 12.0, t.text);
                let touched = format!("{cfg_dir} (with optional backup) \u{2022} ~/.config/paithosh/settings.json \u{2022} ~/.local/bin");
                c.draw_text(fonts, &fonts.elide_right(&touched, FontFamily::Mono, FontWeight::Regular, 10.0, view_w - 52.0), note_r.x + 38.0, note_r.y + 34.0, FontFamily::Mono, FontWeight::Regular, 10.0, t.text_sub);
                c.draw_text(fonts, &fonts.elide_right("Your personal files and other dotfiles are never modified.", FontFamily::Sans, FontWeight::Regular, 11.0, view_w - 52.0), note_r.x + 38.0, note_r.y + 50.0, FontFamily::Sans, FontWeight::Regular, 11.0, t.text_muted);
                c.pop_clip();
                y += 84.0;
            }

            // 2.2 Update Stream
            1 => {
                c.draw_text(fonts, "Choose how Paithosh receives updates", body_r.x, y, FontFamily::Sans, FontWeight::DemiBold, 11.0, t.text_muted);
                y += 22.0;
                let streams = [
                    (
                        UpdateStream::Main,
                        "Main (Rolling)",
                        "Latest features & fixes directly from GitHub main branch.",
                        "Best if you want new widgets and improvements immediately.",
                        "package-update",
                        "Recommended",
                    ),
                    (
                        UpdateStream::Release,
                        "Release (Stable)",
                        "Only updates on tagged, tested GitHub releases.",
                        "Best if you prefer fewer updates and maximum stability.",
                        "shield",
                        "Stable",
                    ),
                ];
                for (i, (st_val, title, sub1, sub2, ic, badge)) in streams.iter().enumerate() {
                    let cr = FRect::new(body_r.x, y, view_w, 92.0);
                    let active = state.opt_update_stream == *st_val;
                    let hovered = self.is_hovered(cr);
                    let cid = format!("stream_{i}");
                    let sc = self.tweens.animate(&format!("sc:{cid}"), 1.0, if self.is_pressed(&cid) { 0.98 } else { 1.0 }, 140.0, Easing::OutBack(135));
                    let sr = Self::scale_rect(cr, sc);
                    c.push_clip(sr, 12.0);
                    c.fill_rounded_rect(sr, 12.0, if active { t.accent.with_alpha_f(0.14) } else if hovered { t.card_hover } else { t.card_bg });
                    c.stroke_rounded_rect(sr, 12.0, if active { 1.5 } else { 1.0 }, if active { t.accent } else if hovered { t.accent.with_alpha_f(0.40) } else { t.border_subtle });

                    let iw = FRect::new(sr.x + 16.0, sr.y + 28.0, 36.0, 36.0);
                    c.fill_rounded_rect(iw, 10.0, if active { t.accent.with_alpha_f(0.18) } else { t.surface_raised });
                    c.stroke_rounded_rect(iw, 10.0, 1.0, if active { t.accent.with_alpha_f(0.35) } else { t.border_subtle });
                    c.draw_icon(icons, ic, iw.x + 10.0, iw.y + 10.0, 16.0, Some(if active { t.accent } else { t.text_sub }), 0.0);

                    let bw = fonts.measure_width(badge, FontFamily::Mono, FontWeight::Medium, 10.0) + 12.0;
                    let br = FRect::new(sr.x + sr.w - 16.0 - bw, sr.y + 16.0, bw, 20.0);
                    c.fill_rounded_rect(br, 6.0, if active { t.accent.with_alpha_f(0.20) } else { t.surface_raised });
                    c.draw_text(fonts, badge, br.x + 6.0, br.y + 3.5, FontFamily::Mono, FontWeight::Medium, 10.0, if active { t.accent } else { t.text_muted });

                    let tx = sr.x + 66.0;
                    let tw = (sr.x + sr.w - 16.0 - tx).max(20.0);
                    c.draw_text(fonts, title, tx, sr.y + 16.0, FontFamily::Sans, FontWeight::DemiBold, 14.0, t.text);
                    c.draw_text(fonts, &fonts.elide_right(sub1, FontFamily::Sans, FontWeight::Regular, 12.0, tw), tx, sr.y + 38.0, FontFamily::Sans, FontWeight::Regular, 12.0, t.text_sub);
                    c.draw_text(fonts, &fonts.elide_right(sub2, FontFamily::Sans, FontWeight::Regular, 11.0, tw), tx, sr.y + 58.0, FontFamily::Sans, FontWeight::Regular, 11.0, t.text_muted);
                    c.pop_clip();
                    self.push_hit(cr, HitAction::SetStream(*st_val), cid, false);
                    y += 104.0;
                }
            }

            // 2.3 Addons & Packages (Dynamic Ecosystem Modules + System Packages)
            2 => {
                // Distro Note banner
                if !state.distro_note.is_empty() {
                    let lines = fonts.wrap_lines(&state.distro_note, FontFamily::Sans, FontWeight::Regular, 11.0, view_w - 45.0);
                    let bh = lines.len() as f32 * 16.0 + 20.0;
                    let br = FRect::new(body_r.x, y, view_w, bh);
                    c.push_clip(br, 10.0);
                    c.fill_rounded_rect(br, 10.0, INFO.with_alpha_f(0.10));
                    c.stroke_rounded_rect(br, 10.0, 1.0, INFO.with_alpha_f(0.35));
                    c.draw_icon(icons, "info", br.x + 10.0, br.y + (bh - 15.0) * 0.5, 15.0, Some(INFO), 0.0);
                    let mut ly = br.y + 10.0;
                    for ln in lines {
                        c.draw_text(fonts, &ln, br.x + 35.0, ly, FontFamily::Sans, FontWeight::Regular, 11.0, t.text_sub);
                        ly += 16.0;
                    }
                    c.pop_clip();
                    y += bh + 12.0;
                }

                // Dynamic Paithosh Ecosystem Apps
                if !state.ecosystem_modules.is_empty() {
                    c.draw_text(fonts, "Paithosh Ecosystem Apps", body_r.x, y, FontFamily::Sans, FontWeight::DemiBold, 11.0, t.text_muted);
                    y += 20.0;
                    let mods = state.ecosystem_modules.clone();
                    let col_w = (view_w - 10.0) * 0.5;
                    for (mi, m) in mods.iter().enumerate() {
                        let col = mi % 2;
                        let row = mi / 2;
                        let mr = FRect::new(body_r.x + col as f32 * (col_w + 10.0), y + row as f32 * 76.0, col_w, 68.0);
                        let checked = state.opt_modules.get(&m.id).copied().unwrap_or(false);
                        let hov = self.is_hovered(mr);
                        let mid = format!("mod_{}", m.id);
                        c.push_clip(mr, 12.0);
                        c.fill_rounded_rect(mr, 12.0, if checked { t.accent.with_alpha_f(0.14) } else if hov { t.card_hover } else { t.card_bg });
                        c.stroke_rounded_rect(mr, 12.0, if checked { 1.5 } else { 1.0 }, if checked { t.accent } else { t.border_subtle });

                        let badge_txt = if checked { "Install" } else if m.installed { "Installed" } else { &m.category };
                        let bw = fonts.measure_width(badge_txt, FontFamily::Mono, FontWeight::Medium, 10.0) + 10.0;
                        let br = FRect::new(mr.x + mr.w - 12.0 - bw, mr.y + 12.0, bw, 18.0);
                        c.fill_rounded_rect(br, 5.0, if checked { t.accent.with_alpha_f(0.20) } else { t.surface_raised });
                        c.draw_text(fonts, badge_txt, br.x + 5.0, br.y + 2.5, FontFamily::Mono, FontWeight::Medium, 10.0, if checked { t.accent } else { t.text_muted });

                        let tw = (br.x - 8.0 - (mr.x + 14.0)).max(20.0);
                        c.draw_text(fonts, &fonts.elide_right(&m.name, FontFamily::Sans, FontWeight::DemiBold, 13.0, tw), mr.x + 14.0, mr.y + 12.0, FontFamily::Sans, FontWeight::DemiBold, 13.0, t.text);
                        c.draw_text(fonts, &fonts.elide_right(&m.description, FontFamily::Sans, FontWeight::Regular, 10.0, mr.w - 28.0), mr.x + 14.0, mr.y + 34.0, FontFamily::Sans, FontWeight::Regular, 10.0, t.text_sub);
                        c.pop_clip();
                        if mr.y + mr.h >= body_r.y && mr.y <= body_r.y + body_r.h {
                            self.push_hit(mr, HitAction::ToggleModule(m.id.clone()), mid, false);
                        }
                    }
                    let rows = mods.len().div_ceil(2) as f32;
                    y += rows * 76.0 + 6.0;
                }

                // Mandatory Core Packages Banner
                if !state.loading_audit && state.missing_core_count > 0 {
                    let pkg_str: String = state.missing_core_packages.iter().map(|p| p.pkg.as_str()).collect::<Vec<_>>().join("  \u{2022}  ");
                    let lines = fonts.wrap_lines(&pkg_str, FontFamily::Mono, FontWeight::Regular, 10.0, view_w - 45.0);
                    let bh = 20.0 + 18.0 + lines.len() as f32 * 14.0;
                    let br = FRect::new(body_r.x, y, view_w, bh);
                    c.push_clip(br, 10.0);
                    c.fill_rounded_rect(br, 10.0, WARN.with_alpha_f(0.10));
                    c.stroke_rounded_rect(br, 10.0, 1.0, WARN.with_alpha_f(0.36));
                    c.draw_icon(icons, "shield", br.x + 10.0, br.y + (bh - 15.0) * 0.5, 15.0, Some(WARN), 0.0);
                    let hdr_t = format!("Mandatory Core Packages ({} auto-installed)", state.missing_core_count);
                    c.draw_text(fonts, &fonts.elide_right(&hdr_t, FontFamily::Sans, FontWeight::DemiBold, 12.0, view_w - 45.0), br.x + 35.0, br.y + 10.0, FontFamily::Sans, FontWeight::DemiBold, 12.0, t.text);
                    let mut ly = br.y + 28.0;
                    for ln in lines {
                        c.draw_text(fonts, &ln, br.x + 35.0, ly, FontFamily::Mono, FontWeight::Regular, 10.0, t.text_sub);
                        ly += 14.0;
                    }
                    c.pop_clip();
                    y += bh + 12.0;
                }

                // Additional Packages Header
                c.draw_text(fonts, "System & Optional Packages", body_r.x, y + 4.0, FontFamily::Sans, FontWeight::DemiBold, 11.0, t.text_muted);
                if !state.loading_audit {
                    let lbl_w = fonts.measure_width("System & Optional Packages", FontFamily::Sans, FontWeight::DemiBold, 11.0);
                    let cnt_txt = if !state.missing_extra_packages.is_empty() {
                        format!("{}/{} selected", state.selected_extra_count(), state.missing_extra_packages.len())
                    } else {
                        format!("{} ready", state.installed_extra_packages.len())
                    };
                    let cw = fonts.measure_width(&cnt_txt, FontFamily::Mono, FontWeight::Medium, 10.0) + 10.0;
                    let cr = FRect::new(body_r.x + lbl_w + 8.0, y + 2.0, cw, 18.0);
                    c.fill_rounded_rect(cr, 5.0, t.surface_raised);
                    c.stroke_rounded_rect(cr, 5.0, 1.0, t.border_subtle);
                    c.draw_text(fonts, &cnt_txt, cr.x + 5.0, cr.y + 2.5, FontFamily::Mono, FontWeight::Medium, 10.0, t.text_sub);

                    if !state.missing_extra_packages.is_empty() {
                        let presets = [
                            (PkgPreset::Skip, "Skip Extras", 84.0),
                            (PkgPreset::All, "All Missing", 84.0),
                            (PkgPreset::Rec, "Recommended", 98.0),
                        ];
                        let mut px = body_r.x + view_w;
                        for (pm, plbl, pw) in presets {
                            px -= pw;
                            let pr = FRect::new(px, y - 2.0, pw, 26.0);
                            self.draw_pill_button(c, fonts, icons, t, &format!("pkg_pre_{plbl}"), pr, plbl, None, state.active_pkg_preset == pm, true, 8.0, 11.0, 8.0, HitAction::SetPkgPreset(pm));
                            px -= 8.0;
                        }
                    }
                }
                y += 32.0;

                if state.loading_audit {
                    let sr = FRect::new(body_r.x, y, view_w, 52.0);
                    c.push_clip(sr, 12.0);
                    c.fill_rounded_rect(sr, 12.0, t.card_bg);
                    c.stroke_rounded_rect(sr, 12.0, 1.0, t.border_subtle);
                    c.draw_icon(icons, "clock", sr.x + 14.0, sr.y + 18.5, 15.0, Some(t.text_sub), 0.0);
                    let msg = format!("Scanning packages for {}...", state.distro_info.pretty);
                    c.draw_text(fonts, &fonts.elide_right(&msg, FontFamily::Sans, FontWeight::Regular, 12.0, view_w - 54.0), sr.x + 39.0, sr.y + 18.0, FontFamily::Sans, FontWeight::Regular, 12.0, t.text_sub);
                    c.pop_clip();
                    y += 64.0;
                } else {
                    if state.missing_extra_packages.is_empty() {
                        let er = FRect::new(body_r.x, y, view_w, 54.0);
                        let is_unsup = state.distro_info.family == "unknown";
                        c.push_clip(er, 12.0);
                        c.fill_rounded_rect(er, 12.0, t.card_bg);
                        c.stroke_rounded_rect(er, 12.0, 1.0, t.border_subtle);
                        let iw = FRect::new(er.x + 14.0, er.y + 12.0, 30.0, 30.0);
                        let ic_col = if is_unsup { WARN } else { t.text_sub };
                        c.fill_rounded_rect(iw, 8.0, if is_unsup { WARN.with_alpha_f(0.14) } else { t.surface_raised });
                        c.stroke_rounded_rect(iw, 8.0, 1.0, if is_unsup { WARN.with_alpha_f(0.35) } else { t.border_subtle });
                        c.draw_icon(icons, if is_unsup { "alert-triangle" } else { "check" }, iw.x + 7.5, iw.y + 7.5, 15.0, Some(ic_col), 0.0);
                        let t1 = if is_unsup { "Unsupported package manager" } else { "All recommended & optional packages are installed" };
                        let t2 = if is_unsup {
                            "Install dependencies manually \u{2014} see installer/packages.txt".to_string()
                        } else {
                            format!("{} ({}) \u{2022} Nothing extra needed", state.distro_info.pkg_mgr, state.distro_info.family)
                        };
                        let tw = (er.w - 70.0).max(10.0);
                        c.draw_text(fonts, &fonts.elide_right(t1, FontFamily::Sans, FontWeight::Medium, 13.0, tw), er.x + 56.0, er.y + 10.0, FontFamily::Sans, FontWeight::Medium, 13.0, t.text);
                        c.draw_text(fonts, &fonts.elide_right(&t2, FontFamily::Mono, FontWeight::Regular, 10.0, tw), er.x + 56.0, er.y + 29.0, FontFamily::Mono, FontWeight::Regular, 10.0, t.text_muted);
                        c.pop_clip();
                        y += 66.0;
                    } else {
                        let gh = state.missing_extra_packages.len() as f32 * 52.0;
                        let gr = FRect::new(body_r.x, y, view_w, gh);
                        c.push_clip(gr, 12.0);
                        c.fill_rounded_rect(gr, 12.0, t.card_bg);
                        c.stroke_rounded_rect(gr, 12.0, 1.0, t.border_subtle);
                        let pkgs = state.missing_extra_packages.clone();
                        for (pi, p) in pkgs.iter().enumerate() {
                            let rr = FRect::new(gr.x, gr.y + pi as f32 * 52.0, gr.w, 52.0);
                            if rr.y + rr.h < body_r.y || rr.y > body_r.y + body_r.h {
                                continue;
                            }
                            let checked = state.selected_pkgs.get(&p.id).copied().unwrap_or(false);
                            let hov = self.is_hovered(rr);
                            if hov {
                                c.fill_rect(rr, t.card_hover);
                            }
                            if pi > 0 {
                                c.fill_rect(FRect::new(rr.x, rr.y, rr.w, 1.0), t.border_subtle);
                            }
                            let iw = FRect::new(rr.x + 14.0, rr.y + 11.0, 30.0, 30.0);
                            c.fill_rounded_rect(iw, 8.0, if checked { t.accent.with_alpha_f(0.16) } else { t.surface_raised });
                            c.stroke_rounded_rect(iw, 8.0, 1.0, if checked { t.accent.with_alpha_f(0.35) } else { t.border_subtle });
                            c.draw_icon(icons, if checked { "check" } else { "download" }, iw.x + 8.0, iw.y + 8.0, 14.0, Some(if checked { t.accent } else { t.text_muted }), 0.0);

                            let badge_txt = if checked { "Install" } else { "Skip" };
                            let bw = fonts.measure_width(badge_txt, FontFamily::Sans, FontWeight::DemiBold, 11.0) + 16.0;
                            let br = FRect::new(rr.x + rr.w - 14.0 - bw, rr.y + 14.0, bw, 24.0);
                            c.fill_rounded_rect(br, 6.0, if checked { t.accent.with_alpha_f(0.16) } else { t.surface_raised });
                            c.stroke_rounded_rect(br, 6.0, 1.0, if checked { t.accent.with_alpha_f(0.35) } else { t.border_subtle });
                            c.draw_text(fonts, badge_txt, br.x + 8.0, br.y + 5.0, FontFamily::Sans, FontWeight::DemiBold, 11.0, if checked { t.accent } else { t.text_muted });

                            let tw = (br.x - 10.0 - (rr.x + 56.0)).max(10.0);
                            c.draw_text(fonts, &fonts.elide_right(&p.label, FontFamily::Sans, FontWeight::Medium, 13.0, tw), rr.x + 56.0, rr.y + 9.0, FontFamily::Sans, FontWeight::Medium, 13.0, t.text);
                            let meta = format!("{} \u{2022} {}{}", p.pkg, p.group, if p.opt_in_only { " \u{2022} Only for osu! players (opt-in)" } else { "" });
                            c.draw_text(fonts, &fonts.elide_right(&meta, FontFamily::Mono, FontWeight::Regular, 10.0, tw), rr.x + 56.0, rr.y + 28.0, FontFamily::Mono, FontWeight::Regular, 10.0, t.text_muted);

                            if rr.y + rr.h >= body_r.y && rr.y <= body_r.y + body_r.h {
                                self.push_hit(rr, HitAction::ToggleExtraPkg(p.id.clone()), format!("pkg_{}", p.id), false);
                            }
                        }
                        c.pop_clip();
                        y += gh + 12.0;
                    }

                    if !state.installed_extra_packages.is_empty() {
                        let body_target = state.installed_extra_packages.len() as f32 * 42.0;
                        let exp_h = self.tweens.animate("inst_acc_h", 0.0, if state.show_installed_pkgs { body_target } else { 0.0 }, 320.0, Easing::OutCubic);
                        let rot_deg = self.tweens.animate("inst_acc_rot", 0.0, if state.show_installed_pkgs { 90.0 } else { 0.0 }, 320.0, Easing::OutCubic);
                        let ar = FRect::new(body_r.x, y, view_w, 46.0 + exp_h);
                        let head_r = FRect::new(ar.x, ar.y, ar.w, 46.0);
                        let head_hov = self.is_hovered(head_r);
                        c.push_clip(ar, 12.0);
                        c.fill_rounded_rect(ar, 12.0, t.card_bg);
                        c.stroke_rounded_rect(ar, 12.0, 1.0, if head_hov { t.accent.with_alpha_f(0.40) } else { t.border_subtle });
                        if head_hov {
                            c.fill_rect(head_r, t.card_hover);
                        }
                        c.draw_icon(icons, "check", head_r.x + 14.0, head_r.y + 16.0, 14.0, Some(t.text_sub), 0.0);
                        c.draw_text(fonts, "Already Installed", head_r.x + 38.0, head_r.y + 15.0, FontFamily::Sans, FontWeight::Medium, 12.0, t.text_sub);
                        let lw = fonts.measure_width("Already Installed", FontFamily::Sans, FontWeight::Medium, 12.0);
                        let cnt = state.installed_extra_packages.len().to_string();
                        let cw = fonts.measure_width(&cnt, FontFamily::Mono, FontWeight::Medium, 10.0) + 10.0;
                        let cr = FRect::new(head_r.x + 38.0 + lw + 10.0, head_r.y + 14.0, cw, 18.0);
                        c.fill_rounded_rect(cr, 5.0, t.surface_raised);
                        c.stroke_rounded_rect(cr, 5.0, 1.0, t.border_subtle);
                        c.draw_text(fonts, &cnt, cr.x + 5.0, cr.y + 2.5, FontFamily::Mono, FontWeight::Medium, 10.0, t.text_sub);
                        c.draw_icon(icons, "chevron-right", head_r.x + head_r.w - 28.0, head_r.y + 16.0, 14.0, Some(t.text_sub), rot_deg);

                        if exp_h > 0.5 {
                            let inst = state.installed_extra_packages.clone();
                            for (ii, p) in inst.iter().enumerate() {
                                let ir = FRect::new(ar.x, ar.y + 46.0 + ii as f32 * 42.0, ar.w, 42.0);
                                if ir.y + ir.h < body_r.y || ir.y > body_r.y + body_r.h || ir.y > ar.y + ar.h {
                                    continue;
                                }
                                c.fill_rect(FRect::new(ir.x, ir.y, ir.w, 1.0), t.border_subtle);
                                c.draw_icon(icons, "check", ir.x + 14.0, ir.y + 14.5, 13.0, Some(t.text_muted), 0.0);
                                let meta = format!("{} \u{2022} {}", p.pkg, p.group);
                                let mw = fonts.measure_width(&meta, FontFamily::Mono, FontWeight::Regular, 10.0).min(220.0);
                                let emeta = fonts.elide_right(&meta, FontFamily::Mono, FontWeight::Regular, 10.0, 220.0);
                                c.draw_text(fonts, &emeta, ir.x + ir.w - 14.0 - mw, ir.y + 14.0, FontFamily::Mono, FontWeight::Regular, 10.0, t.text_muted);
                                let ltw = (ir.w - 64.0 - mw).max(10.0);
                                c.draw_text(fonts, &fonts.elide_right(&p.label, FontFamily::Sans, FontWeight::Regular, 12.0, ltw), ir.x + 37.0, ir.y + 13.0, FontFamily::Sans, FontWeight::Regular, 12.0, t.text_sub);
                            }
                        }
                        c.pop_clip();
                        if head_r.y + head_r.h >= body_r.y && head_r.y <= body_r.y + body_r.h {
                            self.push_hit(head_r, HitAction::ToggleInstalledAccordion, "inst_acc", false);
                        }
                        y += ar.h + 12.0;
                    }
                }
            }

            // 2.4 Shell Settings (Dynamic Island Position, Autostart, Portals, SDDM + Live Preview, Paisho)
            _ => {
                c.draw_text(fonts, "Dynamic Island Position", body_r.x, y, FontFamily::Sans, FontWeight::DemiBold, 11.0, t.text_muted);
                y += 20.0;
                let col_w = (view_w - 10.0) * 0.5;
                let positions = [
                    (BarPosition::Top, "Top Edge (Default)", "Centered Dynamic Island at top"),
                    (BarPosition::Bottom, "Bottom Edge", "Dock-style Island at bottom"),
                ];
                for (i, (bp, title, sub)) in positions.iter().enumerate() {
                    let pr = FRect::new(body_r.x + i as f32 * (col_w + 10.0), y, col_w, 60.0);
                    let active = state.opt_bar_pos == *bp;
                    let hovered = self.is_hovered(pr);
                    let pid = format!("pos_{i}");
                    c.push_clip(pr, 12.0);
                    c.fill_rounded_rect(pr, 12.0, if active { t.accent.with_alpha_f(0.14) } else if hovered { t.card_hover } else { t.card_bg });
                    c.stroke_rounded_rect(pr, 12.0, if active { 1.5 } else { 1.0 }, if active { t.accent } else { t.border_subtle });
                    let tw = (pr.w - 44.0).max(10.0);
                    c.draw_text(fonts, &fonts.elide_right(title, FontFamily::Sans, FontWeight::DemiBold, 13.0, tw), pr.x + 12.0, pr.y + 11.0, FontFamily::Sans, FontWeight::DemiBold, 13.0, t.text);
                    c.draw_text(fonts, &fonts.elide_right(sub, FontFamily::Sans, FontWeight::Regular, 11.0, tw), pr.x + 12.0, pr.y + 31.0, FontFamily::Sans, FontWeight::Regular, 11.0, t.text_sub);
                    if active {
                        c.draw_icon(icons, "check", pr.x + pr.w - 28.0, pr.y + 22.0, 16.0, Some(t.accent), 0.0);
                    }
                    c.pop_clip();
                    self.push_hit(pr, HitAction::SetBarPos(*bp), pid, false);
                }
                y += 72.0;

                // SDDM Login Theme Card with Live Visual Preview
                let sddm_r = FRect::new(body_r.x, y, view_w, 122.0);
                let sddm_hov = self.is_hovered(sddm_r);
                c.push_clip(sddm_r, 12.0);
                c.fill_rounded_rect(sddm_r, 12.0, if sddm_hov { t.card_hover } else { t.card_bg });
                c.stroke_rounded_rect(sddm_r, 12.0, 1.0, if state.opt_install_sddm { t.accent.with_alpha_f(0.42) } else { t.border_subtle });

                // Left live mini SDDM preview (168x98)
                let pv = FRect::new(sddm_r.x + 12.0, sddm_r.y + 12.0, 168.0, 98.0);
                c.fill_rounded_rect(pv, 8.0, t.pill_bg);
                c.stroke_rounded_rect(pv, 8.0, 1.0, t.border_subtle);
                // Mini Dynamic Island pill (top or bottom matching opt_bar_pos)
                let pill_y = if state.opt_bar_pos == BarPosition::Bottom { pv.y + pv.h - 14.0 } else { pv.y + 6.0 };
                c.fill_rounded_rect(FRect::new(pv.x + 50.0, pill_y, 68.0, 8.0), 4.0, t.surface_raised);
                c.fill_circle(pv.x + 56.0, pill_y + 4.0, 2.0, t.accent);
                // Mini Whitespace SDDM clock + user pill
                let clk_w = fonts.measure_width("21:45", FontFamily::Mono, FontWeight::Bold, 16.0);
                c.draw_text(fonts, "21:45", pv.x + (pv.w - clk_w) * 0.5, pv.y + 24.0, FontFamily::Mono, FontWeight::Bold, 16.0, t.text);
                let inp_r = FRect::new(pv.x + 34.0, pv.y + 52.0, 100.0, 18.0);
                c.fill_rounded_rect(inp_r, 9.0, t.surface_raised);
                c.stroke_rounded_rect(inp_r, 9.0, 1.0, t.accent.with_alpha_f(0.45));
                c.draw_text(fonts, "\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}", inp_r.x + 12.0, inp_r.y + 2.0, FontFamily::Sans, FontWeight::Regular, 11.0, t.text_sub);
                let lbl_pv = "Whitespace SDDM";
                let lpw = fonts.measure_width(lbl_pv, FontFamily::Mono, FontWeight::Regular, 9.0);
                c.draw_text(fonts, lbl_pv, pv.x + (pv.w - lpw) * 0.5, pv.y + 74.0, FontFamily::Mono, FontWeight::Regular, 9.0, t.text_muted);

                // Right SDDM text & toggle
                let sx = pv.x + pv.w + 14.0;
                let stw = (sddm_r.x + sddm_r.w - 64.0 - sx).max(20.0);
                c.draw_text(fonts, &fonts.elide_right("Whitespace SDDM Login Theme", FontFamily::Sans, FontWeight::DemiBold, 13.0, stw), sx, sddm_r.y + 18.0, FontFamily::Sans, FontWeight::DemiBold, 13.0, t.text);
                c.draw_text(fonts, &fonts.elide_right("Syncs login screen with your chosen theme & Island edge.", FontFamily::Sans, FontWeight::Regular, 11.0, stw), sx, sddm_r.y + 40.0, FontFamily::Sans, FontWeight::Regular, 11.0, t.text_sub);
                c.draw_text(fonts, &fonts.elide_right("Installed to /usr/share/sddm/themes/paithosh", FontFamily::Mono, FontWeight::Regular, 10.0, stw), sx, sddm_r.y + 62.0, FontFamily::Mono, FontWeight::Regular, 10.0, t.text_muted);
                self.draw_switch(c, t, "sddm_sw", sddm_r.x + sddm_r.w - 52.0, sddm_r.y + 50.0, state.opt_install_sddm, sddm_hov);
                c.pop_clip();
                self.push_hit(sddm_r, HitAction::ToggleSddm, "sddm_sw", false);
                y += 134.0;

                // Paisho Session, Autostart & Portals Toggle Cards
                let auto_title = format!("{} Autostart", state.opt_wm.label());
                let auto_sub = if state.opt_wm == WmChoice::MangoWm {
                    "Launch Paithosh automatically in ~/.config/mango/paithosh.conf"
                } else if state.opt_sync_hypr || state.hypr_config_kind == "lua" {
                    "Launch Paithosh automatically in Hyprland Lua config"
                } else {
                    "Launch Paithosh automatically in ~/.config/hypr/hyprland.conf"
                };
                let toggles = [
                    ("paisho", "shield", "Paisho Session (Blackspace Recovery)", "Registers Paithosh (paisho) session for automatic crash recovery", state.opt_install_paisho, HitAction::TogglePaisho),
                    ("autostart", "bolt", auto_title.as_str(), auto_sub, state.opt_autostart, HitAction::ToggleAutostart),
                    ("portals", "layers", "XDG Desktop Portals", "Register Paithosh Screen Share picker & FileChooser portal", state.opt_setup_portals, HitAction::TogglePortals),
                ];
                for (tid, ic, title, sub, val, act) in toggles {
                    let tr = FRect::new(body_r.x, y, view_w, 56.0);
                    let hov = self.is_hovered(tr);
                    c.push_clip(tr, 12.0);
                    c.fill_rounded_rect(tr, 12.0, if hov { t.card_hover } else { t.card_bg });
                    c.stroke_rounded_rect(tr, 12.0, 1.0, if val { t.accent.with_alpha_f(0.42) } else { t.border_subtle });
                    let iw = FRect::new(tr.x + 14.0, tr.y + 13.0, 30.0, 30.0);
                    c.fill_rounded_rect(iw, 8.0, if val { t.accent.with_alpha_f(0.16) } else { t.surface_raised });
                    c.stroke_rounded_rect(iw, 8.0, 1.0, if val { t.accent.with_alpha_f(0.35) } else { t.border_subtle });
                    c.draw_icon(icons, ic, iw.x + 7.5, iw.y + 7.5, 15.0, Some(if val { t.accent } else { t.text_muted }), 0.0);
                    let tw = (tr.w - 118.0).max(10.0);
                    c.draw_text(fonts, &fonts.elide_right(title, FontFamily::Sans, FontWeight::Medium, 13.0, tw), tr.x + 56.0, tr.y + 10.0, FontFamily::Sans, FontWeight::Medium, 13.0, t.text);
                    c.draw_text(fonts, &fonts.elide_right(sub, FontFamily::Sans, FontWeight::Regular, 11.0, tw), tr.x + 56.0, tr.y + 29.0, FontFamily::Sans, FontWeight::Regular, 11.0, t.text_sub);
                    self.draw_switch(c, t, tid, tr.x + tr.w - 52.0, tr.y + 17.0, val, hov);
                    c.pop_clip();
                    self.push_hit(tr, act, tid, false);
                    y += 66.0;
                }
            }
        }

        content_h += y - y0_base;
        let max_s = (content_h - body_r.h).max(0.0);
        self.scroll_offsets[ScrollRegion::Step1 as usize] = self.scroll_offsets[ScrollRegion::Step1 as usize].min(max_s);
        self.scroll_targets[ScrollRegion::Step1 as usize] = self.scroll_targets[ScrollRegion::Step1 as usize].min(max_s);
        self.scroll_rects.push((body_r, ScrollRegion::Step1, max_s));
        self.draw_scrollbar(c, t, body_r, content_h, self.scroll_offsets[ScrollRegion::Step1 as usize]);
    }

    fn render_step2(
        &mut self,
        c: &mut Canvas,
        fonts: &mut FontEngine,
        icons: &mut IconCache,
        t: &LiveTheme,
        state: &InstallerState,
        body_r: FRect,
    ) {
        let view_w = body_r.w - 8.0;
        let off = self.scroll_offsets[ScrollRegion::Step2 as usize];
        let mut y = body_r.y - off;
        let y0_base = y;

        c.draw_text(fonts, "Pre-configured Themes (Live Preview)", body_r.x, y, FontFamily::Sans, FontWeight::DemiBold, 12.0, t.text_sub);
        y += 26.0;

        let col_w = (view_w - 12.0) * 0.5;
        for (idx, p) in PRESET_CATALOG.iter().enumerate() {
            let col = idx % 2;
            let row = idx / 2;
            let pr = FRect::new(body_r.x + col as f32 * (col_w + 12.0), y + row as f32 * 98.0, col_w, 86.0);
            let active = state.opt_theme == p.name;
            let hovered = self.is_hovered(pr);
            let pid = format!("theme_{idx}");
            let sc = self.tweens.animate(&format!("sc:{pid}"), 1.0, if self.is_pressed(&pid) { 0.97 } else { 1.0 }, 110.0, Easing::OutBack(135));
            let sr = Self::scale_rect(pr, sc);
            c.push_clip(sr, 12.0);
            c.fill_rounded_rect(sr, 12.0, if active { t.accent.with_alpha_f(0.14) } else if hovered { t.card_hover } else { t.card_bg });
            c.stroke_rounded_rect(sr, 12.0, if active { 1.5 } else { 1.0 }, if active { t.accent } else { t.border_subtle });

            let sw = FRect::new(sr.x + 14.0, sr.y + 20.0, 46.0, 46.0);
            c.fill_rounded_rect(sw, 11.0, p.preview_bg);
            c.stroke_rounded_rect(sw, 11.0, 1.0, t.border_subtle);
            c.fill_circle(sw.x + 23.0, sw.y + 23.0, 10.0, p.preview_accent);

            let tw = (sr.w - 98.0).max(10.0);
            c.draw_text(fonts, &fonts.elide_right(p.name, FontFamily::Sans, FontWeight::DemiBold, 13.0, tw), sr.x + 72.0, sr.y + 16.0, FontFamily::Sans, FontWeight::DemiBold, 13.0, t.text);
            c.draw_text(fonts, &fonts.elide_right(p.short_desc, FontFamily::Sans, FontWeight::Regular, 11.0, tw), sr.x + 72.0, sr.y + 36.0, FontFamily::Sans, FontWeight::Regular, 11.0, t.text_sub);
            c.draw_text(fonts, &fonts.elide_right(p.subtitle, FontFamily::Mono, FontWeight::Regular, 10.0, tw), sr.x + 72.0, sr.y + 54.0, FontFamily::Mono, FontWeight::Regular, 10.0, t.text_muted);
            if active {
                c.draw_icon(icons, "check", sr.x + sr.w - 28.0, sr.y + 35.0, 16.0, Some(t.accent), 0.0);
            }
            c.pop_clip();
            self.push_hit(pr, HitAction::SelectTheme(p.name.to_string()), pid, false);
        }
        y += 3.0 * 98.0 + 6.0;

        let content_h = y - y0_base;
        let max_s = (content_h - body_r.h).max(0.0);
        self.scroll_offsets[ScrollRegion::Step2 as usize] = self.scroll_offsets[ScrollRegion::Step2 as usize].min(max_s);
        self.scroll_targets[ScrollRegion::Step2 as usize] = self.scroll_targets[ScrollRegion::Step2 as usize].min(max_s);
        self.scroll_rects.push((body_r, ScrollRegion::Step2, max_s));
        self.draw_scrollbar(c, t, body_r, content_h, self.scroll_offsets[ScrollRegion::Step2 as usize]);
    }

    fn render_step_review(
        &mut self,
        c: &mut Canvas,
        fonts: &mut FontEngine,
        icons: &mut IconCache,
        t: &LiveTheme,
        state: &InstallerState,
        body_r: FRect,
    ) {
        let mut y = body_r.y;
        let view_w = body_r.w;

        // Top Disk Estimate + Ready Banner
        let top_r = FRect::new(body_r.x, y, view_w, 60.0);
        c.push_clip(top_r, 12.0);
        c.fill_rounded_rect(top_r, 12.0, t.accent.with_alpha_f(0.10));
        c.stroke_rounded_rect(top_r, 12.0, 1.0, t.accent.with_alpha_f(0.36));
        c.draw_icon(icons, "check", top_r.x + 16.0, top_r.y + 22.0, 16.0, Some(t.accent), 0.0);
        c.draw_text(fonts, "Ready to install Paithosh", top_r.x + 42.0, top_r.y + 12.0, FontFamily::Sans, FontWeight::DemiBold, 13.0, t.text);
        let est_sub = format!(
            "{} \u{2022} {} packages to install \u{2022} {} already installed",
            state.distro_info.pretty,
            state.selected_pkg_list().len(),
            state.installed_extra_packages.len()
        );
        let est_badge = format!("~{} MB", state.estimated_install_mb());
        let ebw = fonts.measure_width(&est_badge, FontFamily::Mono, FontWeight::Bold, 11.0) + 18.0;
        c.draw_text(fonts, &fonts.elide_right(&est_sub, FontFamily::Sans, FontWeight::Regular, 11.0, view_w - ebw - 64.0), top_r.x + 42.0, top_r.y + 32.0, FontFamily::Sans, FontWeight::Regular, 11.0, t.text_sub);
        let ebr = FRect::new(top_r.x + top_r.w - 14.0 - ebw, top_r.y + 17.0, ebw, 26.0);
        c.fill_rounded_rect(ebr, 7.0, t.accent);
        c.draw_text(fonts, &est_badge, ebr.x + 9.0, ebr.y + 6.0, FontFamily::Mono, FontWeight::Bold, 11.0, t.accent_fg);
        c.pop_clip();
        y += 74.0;

        // 2x2 Concise Summary Cards
        let col_w = (view_w - 12.0) * 0.5;
        let card_h = 112.0;

        let is_mango = state.opt_wm == WmChoice::MangoWm;
        let wm_cfg_exists = if is_mango { state.mango_exists } else { state.hypr_exists };
        let backup_line = if !wm_cfg_exists {
            if state.opt_sync_hypr {
                if is_mango { "Fresh MangoWM defaults" } else { "Fresh Lua defaults" }
            } else {
                "Minimal autostart"
            }
        } else if state.opt_sync_hypr {
            if state.opt_backup_hypr { "Replace + Backup" } else { "Replace (no backup)" }
        } else if state.opt_backup_hypr {
            "Keep existing + Backup"
        } else {
            "Keep existing in-place"
        };
        let stream_line = if state.opt_update_stream == UpdateStream::Release {
            "Release (Stable tags)"
        } else {
            "Main (Rolling GitHub)"
        };
        let mods_sel = state.selected_module_ids();
        let mods_line = if mods_sel.is_empty() {
            "None selected".to_string()
        } else {
            mods_sel.join(", ")
        };
        let pkgs_line = format!(
            "{} to install \u{2022} {} ready",
            state.selected_pkg_list().len(),
            state.installed_extra_packages.len()
        );
        let theme_line = format!("{} ({})", state.opt_theme, state.opt_bar_pos.as_str());
        let shell_flags = format!(
            "SDDM: {} \u{2022} Paisho: {}",
            if state.opt_install_sddm { "On" } else { "Off" },
            if state.opt_install_paisho { "On" } else { "Off" }
        );
        let auto_flags = format!(
            "Autostart: {} \u{2022} Portals: {}",
            if state.opt_autostart { "On" } else { "Off" },
            if state.opt_setup_portals { "On" } else { "Off" }
        );

        let backup_title = format!("Backup & {}", state.opt_wm.label());
        let cards = [
            (backup_title.as_str(), "archive", backup_line.to_string(), stream_line.to_string()),
            ("Addons & Packages", "download", pkgs_line, format!("Apps: {mods_line}")),
            ("Theme & Island", "palette", theme_line, format!("Est. footprint: ~{} MB", state.estimated_install_mb())),
            ("Shell & Session", "shield", shell_flags, auto_flags),
        ];

        for (ci, (title, ic, line1, line2)) in cards.iter().enumerate() {
            let col = ci % 2;
            let row = ci / 2;
            let cr = FRect::new(body_r.x + col as f32 * (col_w + 12.0), y + row as f32 * (card_h + 12.0), col_w, card_h);
            c.push_clip(cr, 12.0);
            c.fill_rounded_rect(cr, 12.0, t.card_bg);
            c.stroke_rounded_rect(cr, 12.0, 1.0, t.border_subtle);
            let iw = FRect::new(cr.x + 14.0, cr.y + 14.0, 28.0, 28.0);
            c.fill_rounded_rect(iw, 8.0, t.surface_raised);
            c.stroke_rounded_rect(iw, 8.0, 1.0, t.border_subtle);
            c.draw_icon(icons, ic, iw.x + 7.0, iw.y + 7.0, 14.0, Some(t.accent), 0.0);
            c.draw_text(fonts, title, cr.x + 52.0, cr.y + 19.0, FontFamily::Sans, FontWeight::DemiBold, 12.0, t.text_muted);

            let tw = (cr.w - 28.0).max(20.0);
            c.draw_text(fonts, &fonts.elide_right(line1, FontFamily::Sans, FontWeight::DemiBold, 13.0, tw), cr.x + 14.0, cr.y + 54.0, FontFamily::Sans, FontWeight::DemiBold, 13.0, t.text);
            c.draw_text(fonts, &fonts.elide_right(line2, FontFamily::Mono, FontWeight::Regular, 11.0, tw), cr.x + 14.0, cr.y + 78.0, FontFamily::Mono, FontWeight::Regular, 11.0, t.text_sub);
            c.pop_clip();
        }
    }

    fn render_step3(
        &mut self,
        c: &mut Canvas,
        fonts: &mut FontEngine,
        icons: &mut IconCache,
        t: &LiveTheme,
        state: &InstallerState,
        body_r: FRect,
    ) {
        let show_log = state.show_full_log || (state.install_done && state.install_exit_code != 0);
        let prog_anim = self.tweens.animate("inst_prog", 0.0, state.install_progress, 320.0, Easing::OutCubic);

        let top_y = if show_log { body_r.y + 4.0 } else { body_r.y + (body_r.h - 270.0).max(0.0) * 0.42 };
        let cx = body_r.x + body_r.w * 0.5;
        let cy = top_y + 70.0;

        // 140x140 track ring
        c.stroke_arc(cx, cy, 62.0, 1.0, 7.0, t.text.with_alpha_f(0.10));
        if state.installing {
            c.stroke_arc(cx, cy, 62.0, prog_anim, 7.0, t.accent);
            let pct = format!("{}%", (prog_anim * 100.0).round() as i32);
            let pw = fonts.measure_width(&pct, FontFamily::Mono, FontWeight::Bold, 22.0);
            c.draw_text(fonts, &pct, cx - pw * 0.5, cy - 13.0, FontFamily::Mono, FontWeight::Bold, 22.0, t.text);
        } else if state.install_done {
            let ok = state.install_exit_code == 0;
            let col = if ok { OK } else { DANGER };
            c.fill_circle(cx, cy, 48.0, col.with_alpha_f(0.16));
            c.stroke_rounded_rect(FRect::new(cx - 48.0, cy - 48.0, 96.0, 96.0), 48.0, 1.5, col);
            c.draw_icon(icons, if ok { "check" } else { "close" }, cx - 19.0, cy - 19.0, 38.0, Some(col), 0.0);
        }

        let mut y = top_y + 154.0;
        let st_title = if state.installing {
            "Installing Paithosh...".to_string()
        } else if state.install_exit_code == 0 {
            "Installation Complete!".to_string()
        } else {
            format!("Installation Failed (exit {})", state.install_exit_code)
        };
        let st_col = if state.install_done && state.install_exit_code == 0 {
            OK
        } else if state.install_done && state.install_exit_code != 0 {
            DANGER_TEXT
        } else {
            t.text
        };
        let stw = fonts.measure_width(&st_title, FontFamily::Sans, FontWeight::DemiBold, 16.0);
        c.draw_text(fonts, &st_title, cx - stw * 0.5, y, FontFamily::Sans, FontWeight::DemiBold, 16.0, st_col);
        y += 28.0;

        if !state.current_log_line.is_empty() {
            let el = fonts.elide_right(&state.current_log_line, FontFamily::Mono, FontWeight::Regular, 11.0, 520.0_f32.min(body_r.w - 20.0));
            let ew = fonts.measure_width(&el, FontFamily::Mono, FontWeight::Regular, 11.0);
            c.draw_text(fonts, &el, cx - ew * 0.5, y, FontFamily::Mono, FontWeight::Regular, 11.0, t.text_sub);
            y += 22.0;
        }

        if state.install_done && state.install_exit_code == 0 {
            let tip = "Tip: Select the Paithosh (paisho) session in SDDM for automatic Blackspace recovery.";
            let tw = fonts.measure_width(tip, FontFamily::Sans, FontWeight::Regular, 12.0);
            if tw <= body_r.w - 20.0 {
                c.draw_text(fonts, tip, cx - tw * 0.5, y, FontFamily::Sans, FontWeight::Regular, 12.0, t.text_sub);
                y += 24.0;
            }
        }

        if state.installing || (state.install_done && state.install_exit_code == 0) {
            let lbl = if state.show_full_log { "Hide Log" } else { "Show Log" };
            let br = FRect::new(cx - 42.0, y, 84.0, 26.0);
            self.draw_pill_button(c, fonts, icons, t, "toggle_log", br, lbl, None, false, true, 8.0, 11.0, 10.0, HitAction::ToggleShowLog);
            y += 38.0;
        }

        if show_log {
            let log_h = (body_r.y + body_r.h - y).max(80.0);
            let lr = FRect::new(body_r.x, y, body_r.w, log_h);
            c.push_clip(lr, 12.0);
            c.fill_rounded_rect(lr, 12.0, t.surface_raised);
            c.stroke_rounded_rect(lr, 12.0, 1.0, if state.install_done && state.install_exit_code != 0 { DANGER.with_alpha_f(0.45) } else { t.border_subtle });

            let lvp = FRect::new(lr.x + 12.0, lr.y + 12.0, lr.w - 24.0, lr.h - 24.0);
            let wrap_w = (lvp.w - 6.0).max(16.0);
            let wrap_w_i = wrap_w.round() as i32;
            if self.cached_log_len != state.install_log.len() || self.cached_log_width != wrap_w_i {
                self.cached_log_lines = fonts.wrap_lines(&state.install_log, FontFamily::Mono, FontWeight::Regular, 11.0, wrap_w);
                self.cached_log_len = state.install_log.len();
                self.cached_log_width = wrap_w_i;
            }
            let total_h = self.cached_log_lines.len() as f32 * 15.0;
            let max_s = (total_h - lvp.h).max(0.0);
            if self.auto_scroll_log {
                self.scroll_offsets[ScrollRegion::InstallLog as usize] = max_s;
                self.scroll_targets[ScrollRegion::InstallLog as usize] = max_s;
            } else {
                self.scroll_offsets[ScrollRegion::InstallLog as usize] = self.scroll_offsets[ScrollRegion::InstallLog as usize].min(max_s);
                self.scroll_targets[ScrollRegion::InstallLog as usize] = self.scroll_targets[ScrollRegion::InstallLog as usize].min(max_s);
            }
            let soff = self.scroll_offsets[ScrollRegion::InstallLog as usize];
            self.scroll_rects.push((lvp, ScrollRegion::InstallLog, max_s));
            let lcol = if state.install_done && state.install_exit_code != 0 { DANGER_TEXT } else { t.text_sub };

            c.push_clip(lvp, 0.0);
            let mut ly = lvp.y - soff;
            for ln in &self.cached_log_lines {
                if ly + 15.0 >= lvp.y && ly <= lvp.y + lvp.h {
                    c.draw_text(fonts, ln, lvp.x, ly, FontFamily::Mono, FontWeight::Regular, 11.0, lcol);
                }
                ly += 15.0;
            }
            c.pop_clip();
            c.pop_clip();
        }
    }

    fn draw_scrollbar(&self, c: &mut Canvas, t: &LiveTheme, vp: FRect, content_h: f32, offset: f32) {
        if content_h <= vp.h + 1.0 {
            return;
        }
        let ratio = (vp.h / content_h).clamp(0.1, 1.0);
        let thumb_h = (vp.h * ratio).max(24.0);
        let max_s = (content_h - vp.h).max(1.0);
        let thumb_y = vp.y + (vp.h - thumb_h) * (offset / max_s).clamp(0.0, 1.0);
        c.fill_rounded_rect(FRect::new(vp.x + vp.w - 4.0, thumb_y, 4.0, thumb_h), 2.0, t.text.with_alpha_f(0.24));
    }

    #[allow(clippy::too_many_arguments)]
    fn render_sudo_modal(
        &mut self,
        c: &mut Canvas,
        fonts: &mut FontEngine,
        icons: &mut IconCache,
        t: &LiveTheme,
        state: &InstallerState,
        w: f32,
        h: f32,
        op: f32,
    ) {
        c.fill_rect(FRect::new(0.0, 0.0, w, h), Rgba::new(0, 0, 0, (0.56 * op * 255.0).round() as u8));
        self.push_hit(FRect::new(0.0, 0.0, w, h), HitAction::SudoCancel, "sudo_scrim", false);

        let mw = (w - 48.0).min(400.0);
        let pkg_count = state.selected_pkg_list().len();
        let msg = if pkg_count > 0 {
            format!(
                "Enter your sudo password to install {pkg_count} selected package(s) via {} and configure system components.",
                state.distro_info.pkg_mgr
            )
        } else {
            "Enter your sudo password to install system binaries, Paisho session, and/or SDDM login theme.".to_string()
        };
        let msg_lines = fonts.wrap_lines(&msg, FontFamily::Sans, FontWeight::Regular, 12.0, mw - 36.0);
        let err_lines = if state.sudo_prompt_error.is_empty() {
            Vec::new()
        } else {
            fonts.wrap_lines(&state.sudo_prompt_error, FontFamily::Sans, FontWeight::Regular, 11.0, mw - 36.0)
        };
        let mh = 36.0 + 28.0 + msg_lines.len() as f32 * 16.0 + 12.0 + 38.0 + 12.0
            + if err_lines.is_empty() { 0.0 } else { err_lines.len() as f32 * 15.0 + 10.0 }
            + 34.0;
        let sc = 0.94 + 0.06 * op;
        let mr = Self::scale_rect(FRect::new((w - mw) * 0.5, (h - mh) * 0.5, mw, mh), sc);
        self.push_hit(mr, HitAction::None, "sudo_card", false);

        c.push_clip(mr, 14.0);
        c.fill_rounded_rect(mr, 14.0, t.surface_raised.with_alpha_f(op));
        c.stroke_rounded_rect(mr, 14.0, 1.0, t.border_subtle);

        let mut y = mr.y + 18.0;
        c.draw_text(fonts, "Administrator Authentication", mr.x + 18.0, y, FontFamily::Sans, FontWeight::DemiBold, 15.0, t.text);
        y += 28.0;
        for ln in msg_lines {
            c.draw_text(fonts, &ln, mr.x + 18.0, y, FontFamily::Sans, FontWeight::Regular, 12.0, t.text_sub);
            y += 16.0;
        }
        y += 12.0;

        let inp = FRect::new(mr.x + 18.0, y, mr.w - 36.0, 38.0);
        c.push_clip(inp, 8.0);
        c.fill_rounded_rect(inp, 8.0, t.pill_bg);
        c.stroke_rounded_rect(inp, 8.0, 1.0, t.accent);
        let dots = "\u{2022}".repeat(state.sudo_password_input.chars().count());
        let dw = fonts.measure_width(&dots, FontFamily::Sans, FontWeight::Regular, 13.0);
        let max_iw = inp.w - 20.0;
        let dx = if dw > max_iw { inp.x + 10.0 - (dw - max_iw) } else { inp.x + 10.0 };
        c.draw_text(fonts, &dots, dx, inp.y + 10.0, FontFamily::Sans, FontWeight::Regular, 13.0, t.text);
        if self.caret_ms < 550.0 {
            let cx = (dx + dw + 1.0).min(inp.x + inp.w - 8.0);
            c.fill_rect(FRect::new(cx, inp.y + 10.0, 2.0, 18.0), t.accent);
        }
        c.pop_clip();
        self.push_hit(inp, HitAction::None, "sudo_input", true);
        y += 50.0;

        for ln in err_lines {
            c.draw_text(fonts, &ln, mr.x + 18.0, y, FontFamily::Sans, FontWeight::Regular, 11.0, DANGER_TEXT);
            y += 15.0;
        }
        if !state.sudo_prompt_error.is_empty() {
            y += 8.0;
        }

        let auth_r = FRect::new(mr.x + mr.w - 18.0 - 166.0, y, 166.0, 32.0);
        self.draw_pill_button(c, fonts, icons, t, "sudo_ok", auth_r, "Authenticate & Install", None, true, true, 10.0, 12.0, 12.0, HitAction::SudoSubmit);
        let cancel_r = FRect::new(auth_r.x - 8.0 - 74.0, y, 74.0, 32.0);
        self.draw_pill_button(c, fonts, icons, t, "sudo_cancel", cancel_r, "Cancel", None, false, true, 10.0, 12.0, 12.0, HitAction::SudoCancel);
        c.pop_clip();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn containment_across_viewports_and_steps() {
        let mut fonts = FontEngine::load_system().expect("system font");
        let mut icons = IconCache::new();
        for (w, h) in [(800.0f32, 600.0f32), (1280.0, 720.0), (1920.0, 1080.0)] {
            for step in 0..5 {
                let substeps: &[usize] = if step == 1 { &[0, 1, 2, 3] } else { &[0] };
                for &sub in substeps {
                    let mut st = InstallerState::new(true);
                    st.step = step;
                    st.config_substep = sub;
                    st.loading_audit = false;
                    st.hypr_exists = true;
                    st.hypr_files = 12;
                    st.hypr_config_kind = "lua".into();
                    st.missing_core_count = 2;
                    st.distro_info.pretty = "Very Long Distribution Name That Should Elide".into();
                    if step == 4 {
                        st.installing = true;
                        st.install_progress = 0.55;
                        st.current_log_line = "Building Blackspace compositor (smithay)...".into();
                    }
                    let mut ui = UiEngine::new("Nord Frost", false);
                    ui.splash = SplashState::settled();
                    let mut canvas = Canvas::new(w as u32, h as u32, 1.0).unwrap();
                    ui.render(&mut canvas, &mut fonts, &mut icons, &st, w, h);
                    for (name, child, parent) in &ui.audit_boxes {
                        assert!(
                            child.x >= parent.x - 0.5 && child.x + child.w <= parent.x + parent.w + 0.5,
                            "Overflow in {name} at {w}x{h} step {step}.{sub}"
                        );
                    }
                }
            }
        }
    }

    #[test]
    fn scroll_clip_prevents_header_overflow() {
        let mut fonts = FontEngine::load_system().expect("system font");
        let mut icons = IconCache::new();
        let mut st = InstallerState::new(true);
        st.step = 1;
        st.loading_audit = false;
        st.hypr_exists = true;
        st.hypr_files = 12;
        st.hypr_config_kind = "lua".into();
        st.show_installed_pkgs = true;
        for i in 0..20 {
            st.installed_extra_packages.push(crate::state::PackageSpec {
                id: format!("pkg_{i}"),
                pkg: format!("pkg-{i}"),
                label: format!("Package {i}"),
                group: "recommended".into(),
                ..Default::default()
            });
        }
        let (w, h) = (1920u32, 1080u32);
        let mut ui = UiEngine::new("OLED Pure", false);
        ui.splash = SplashState::settled();
        let mut c_top = Canvas::new(w, h, 1.0).unwrap();
        ui.render(&mut c_top, &mut fonts, &mut icons, &st, w as f32, h as f32);

        // Scroll Step 1 down by 240px (puts Update Stream & Backup switch above the header!)
        ui.scroll_offsets[ScrollRegion::Step1 as usize] = 240.0;
        ui.scroll_targets[ScrollRegion::Step1 as usize] = 240.0;
        let mut c_scrolled = Canvas::new(w, h, 1.0).unwrap();
        ui.render(&mut c_scrolled, &mut fonts, &mut icons, &st, w as f32, h as f32);

        // Dialog top on 1920x1080 is y = (1080 - 660)/2 = 210, header ends at y = 210 + 62 = 272.
        // Pixels in y = 0..265 MUST be identical between top and scrolled frames (no bleed over header/scrim!).
        let top_px = c_top.pixmap.data();
        let scr_px = c_scrolled.pixmap.data();
        let mut diff_pixels = 0usize;
        for y in 0..265u32 {
            for x in 470..1450u32 {
                let idx = ((y * w + x) * 4) as usize;
                if top_px[idx..idx + 4] != scr_px[idx..idx + 4] {
                    diff_pixels += 1;
                }
            }
        }
        assert_eq!(
            diff_pixels, 0,
            "Scrolled Step 1 content bled into header/scrim ({diff_pixels} pixels changed)"
        );
    }
}
