use std::collections::HashMap;
use std::f32::consts::TAU;

#[inline]
pub fn out_cubic(t: f32) -> f32 {
    let t = t.clamp(0.0, 1.0);
    1.0 - (1.0 - t).powi(3)
}

#[inline]
pub fn in_cubic(t: f32) -> f32 {
    let t = t.clamp(0.0, 1.0);
    t * t * t
}

#[inline]
pub fn in_out_cubic(t: f32) -> f32 {
    let t = t.clamp(0.0, 1.0);
    if t < 0.5 {
        4.0 * t * t * t
    } else {
        1.0 - (-2.0 * t + 2.0).powi(3) / 2.0
    }
}

#[inline]
pub fn out_quint(t: f32) -> f32 {
    let t = t.clamp(0.0, 1.0);
    1.0 - (1.0 - t).powi(5)
}

#[inline]
pub fn out_back(t: f32, overshoot: f32) -> f32 {
    let t = t.clamp(0.0, 1.0);
    let c3 = overshoot + 1.0;
    1.0 + c3 * (t - 1.0).powi(3) + overshoot * (t - 1.0).powi(2)
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Easing {
    OutCubic,
    OutBack(u16), // stored as overshoot * 100
}

impl Easing {
    pub fn apply(self, t: f32) -> f32 {
        match self {
            Self::OutCubic => out_cubic(t),
            Self::OutBack(ov) => out_back(t, ov as f32 / 100.0),
        }
    }
}

#[derive(Debug, Clone)]
pub struct Tween {
    pub value: f32,
    from: f32,
    to: f32,
    elapsed_ms: f32,
    duration_ms: f32,
    easing: Easing,
    active: bool,
}

impl Tween {
    pub fn new(initial: f32) -> Self {
        Self {
            value: initial,
            from: initial,
            to: initial,
            elapsed_ms: 0.0,
            duration_ms: 160.0,
            easing: Easing::OutCubic,
            active: false,
        }
    }

    pub fn set_target(&mut self, target: f32, duration_ms: f32, easing: Easing) {
        if (self.to - target).abs() < 1e-4 && (self.active || (self.value - target).abs() < 1e-4) {
            return;
        }
        self.from = self.value;
        self.to = target;
        self.elapsed_ms = 0.0;
        self.duration_ms = duration_ms.max(1.0);
        self.easing = easing;
        self.active = true;
    }

    pub fn tick(&mut self, dt_ms: f32) -> bool {
        if !self.active {
            return false;
        }
        self.elapsed_ms += dt_ms;
        let raw = (self.elapsed_ms / self.duration_ms).clamp(0.0, 1.0);
        if raw >= 1.0 {
            self.value = self.to;
            self.active = false;
            return true;
        }
        let eased = self.easing.apply(raw);
        self.value = self.from + (self.to - self.from) * eased;
        true
    }

    pub fn is_active(&self) -> bool {
        self.active
    }
}

#[derive(Debug, Default)]
pub struct TweenBank {
    tweens: HashMap<String, Tween>,
}

impl TweenBank {
    pub fn animate(&mut self, key: &str, default_val: f32, target: f32, duration_ms: f32, easing: Easing) -> f32 {
        let tw = self.tweens.entry(key.to_string()).or_insert_with(|| Tween::new(default_val));
        tw.set_target(target, duration_ms, easing);
        tw.value
    }

    pub fn tick_all(&mut self, dt_ms: f32) -> bool {
        let mut any = false;
        for tw in self.tweens.values_mut() {
            if tw.tick(dt_ms) {
                any = true;
            }
        }
        any
    }

    pub fn any_active(&self) -> bool {
        self.tweens.values().any(|tw| tw.is_active())
    }
}

#[derive(Debug, Clone)]
pub struct SplashState {
    pub elapsed_ms: f32,
    pub scrim_alpha: f32,
    pub splash_glow: f32,
    pub splash_shader_time: f32,
    pub splash_opacity: f32,
    pub splash_scale: f32,
    pub splash_orb_offset_x: f32,
    pub splash_orb_offset_y: f32,
    pub splash_orb_scale: f32,
    pub splash_orb_opacity: f32,
    pub dialog_open: bool,
    pub dialog_opacity: f32,
    pub dialog_scale: f32,
    pub splash_sound_fired: bool,
    pub done: bool,
}

impl SplashState {
    pub fn new() -> Self {
        Self {
            elapsed_ms: 0.0,
            scrim_alpha: 0.0,
            splash_glow: 0.0,
            splash_shader_time: 0.0,
            splash_opacity: 0.0,
            splash_scale: 0.68,
            splash_orb_offset_x: 34.0,
            splash_orb_offset_y: 30.0,
            splash_orb_scale: 0.25,
            splash_orb_opacity: 0.0,
            dialog_open: false,
            dialog_opacity: 0.0,
            dialog_scale: 0.72,
            splash_sound_fired: false,
            done: false,
        }
    }

    /// Jump directly to steady-state (used for --dump-frame)
    pub fn settled() -> Self {
        Self {
            elapsed_ms: 3000.0,
            scrim_alpha: 0.78,
            splash_glow: 0.0,
            splash_shader_time: 0.0,
            splash_opacity: 0.0,
            splash_scale: 1.18,
            splash_orb_offset_x: 0.0,
            splash_orb_offset_y: 0.0,
            splash_orb_scale: 1.0,
            splash_orb_opacity: 1.0,
            dialog_open: true,
            dialog_opacity: 1.0,
            dialog_scale: 1.0,
            splash_sound_fired: true,
            done: true,
        }
    }

    /// Jump to mid-splash peak (used for --dump-frame splash)
    pub fn at_splash_peak() -> Self {
        Self {
            elapsed_ms: 1700.0,
            scrim_alpha: 0.78,
            splash_glow: 1.0,
            splash_shader_time: 0.75,
            splash_opacity: 1.0,
            splash_scale: 1.0,
            splash_orb_offset_x: 0.0,
            splash_orb_offset_y: 0.0,
            splash_orb_scale: 1.0,
            splash_orb_opacity: 1.0,
            dialog_open: false,
            dialog_opacity: 0.0,
            dialog_scale: 0.72,
            splash_sound_fired: true,
            done: false,
        }
    }

    pub fn tick(&mut self, dt_ms: f32) -> bool {
        if self.done {
            return false;
        }
        self.elapsed_ms += dt_ms;
        let t = self.elapsed_ms;

        // 0..720ms: scrim 0 -> 0.78
        if t < 720.0 {
            self.scrim_alpha = 0.78 * in_out_cubic(t / 720.0);
        } else {
            self.scrim_alpha = 0.78;
        }

        // 720..1480ms: splash emerge (760ms)
        if t >= 720.0 && t < 2040.0 {
            let p = ((t - 720.0) / 760.0).clamp(0.0, 1.0);
            self.splash_glow = out_cubic(p);
            self.splash_opacity = out_cubic(((t - 720.0) / 540.0).clamp(0.0, 1.0));
            self.splash_scale = 0.68 + 0.32 * out_quint(((t - 720.0) / 680.0).clamp(0.0, 1.0));

            if t >= 870.0 {
                let op = ((t - 870.0) / 560.0).clamp(0.0, 1.0);
                self.splash_orb_opacity = out_cubic(((t - 870.0) / 240.0).clamp(0.0, 1.0));
                let ob = out_back(op, 1.45);
                self.splash_orb_offset_x = 34.0 * (1.0 - ob);
                self.splash_orb_offset_y = 30.0 * (1.0 - ob);
                let sp = ((t - 870.0) / 520.0).clamp(0.0, 1.0);
                self.splash_orb_scale = 0.25 + 0.75 * out_back(sp, 1.35);
            }
        } else if t >= 2040.0 {
            // 2040..2400ms: splash out (360ms) + dialog expand
            self.dialog_open = true;
            let p_glow = ((t - 2040.0) / 360.0).clamp(0.0, 1.0);
            self.splash_glow = 1.0 - out_cubic(p_glow);
            let p_op = ((t - 2040.0) / 260.0).clamp(0.0, 1.0);
            self.splash_opacity = 1.0 - out_cubic(p_op);
            let p_sc = ((t - 2040.0) / 300.0).clamp(0.0, 1.0);
            self.splash_scale = 1.0 + 0.18 * in_cubic(p_sc);

            let d_op = ((t - 2040.0) / 260.0).clamp(0.0, 1.0);
            self.dialog_opacity = out_cubic(d_op);
            let d_sc = ((t - 2040.0) / 360.0).clamp(0.0, 1.0);
            self.dialog_scale = 0.72 + 0.28 * out_back(d_sc, 1.08);
            if t >= 2420.0 {
                self.splash_glow = 0.0;
                self.splash_opacity = 0.0;
                self.dialog_opacity = 1.0;
                self.dialog_scale = 1.0;
                self.done = true;
            }
        }

        if self.splash_glow > 0.002 {
            self.splash_shader_time = ((t - 720.0).max(0.0) / 8000.0) * TAU;
        }
        true
    }
}

pub struct SnowDot {
    pub x: f32,
    pub y: f32,
    pub size: f32,
    pub alpha: f32,
}

pub fn eval_snow_particles(tick_0_to_1: f32, width: f32, height: f32, scrim_alpha: f32) -> Vec<SnowDot> {
    if scrim_alpha <= 0.15 {
        return Vec::new();
    }
    let layer_op = (scrim_alpha / 0.72).min(1.0);
    let mut out = Vec::with_capacity(28);
    for i in 0..28usize {
        let sz = 4.0 + (i % 5) as f32;
        let base_x = ((i * 137) % 100) as f32 / 100.0;
        let speed = 1.0 + (i % 3) as f32 * 0.32;
        let progress = (tick_0_to_1 * speed + i as f32 * 0.137).rem_euclid(1.0);
        let wrapped_x = (base_x - progress * 0.42).rem_euclid(1.0);
        let x = width * wrapped_x + (tick_0_to_1 * TAU + i as f32).sin() * 8.0;
        let y = progress * (height + 28.0) - 14.0;
        let alpha = (0.16 + (i % 4) as f32 * 0.08) * layer_op;
        out.push(SnowDot { x, y, size: sz, alpha });
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn easings_and_splash_timeline() {
        assert!((out_cubic(0.0) - 0.0).abs() < 1e-6);
        assert!((out_cubic(1.0) - 1.0).abs() < 1e-6);
        assert!(out_back(0.7, 1.35) > 1.0);
        assert!((out_back(1.0, 1.35) - 1.0).abs() < 1e-5);

        let mut sp = SplashState::new();
        for _ in 0..160 {
            sp.tick(16.0);
        }
        assert!(sp.done);
        assert!(sp.dialog_open);
        assert!((sp.dialog_scale - 1.0).abs() < 1e-4);
        assert!((sp.scrim_alpha - 0.78).abs() < 1e-4);
    }
}
