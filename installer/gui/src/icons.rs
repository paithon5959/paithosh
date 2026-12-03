use crate::theme::Rgba;
use resvg::tiny_skia::{Pixmap, Transform};
use resvg::usvg;
use std::collections::HashMap;

const SVG_ALERT_TRIANGLE: &[u8] = include_bytes!("../../../shell/assets/icons/alert-triangle.svg");
const SVG_ARCHIVE: &[u8] = include_bytes!("../../../shell/assets/icons/archive.svg");
const SVG_BOLT: &[u8] = include_bytes!("../../../shell/assets/icons/bolt.svg");
const SVG_CHECK: &[u8] = include_bytes!("../../../shell/assets/icons/check.svg");
const SVG_CHEVRON_RIGHT: &[u8] = include_bytes!("../../../shell/assets/icons/chevron-right.svg");
const SVG_CLOCK: &[u8] = include_bytes!("../../../shell/assets/icons/clock.svg");
const SVG_CLOSE: &[u8] = include_bytes!("../../../shell/assets/icons/close.svg");
const SVG_CODE: &[u8] = include_bytes!("../../../shell/assets/icons/code.svg");
const SVG_DOWNLOAD: &[u8] = include_bytes!("../../../shell/assets/icons/download.svg");
const SVG_FOLDER: &[u8] = include_bytes!("../../../shell/assets/icons/folder.svg");
const SVG_HOME: &[u8] = include_bytes!("../../../shell/assets/icons/home.svg");
const SVG_INFO: &[u8] = include_bytes!("../../../shell/assets/icons/info.svg");
const SVG_LAYERS: &[u8] = include_bytes!("../../../shell/assets/icons/layers.svg");
const SVG_PACKAGE_UPDATE: &[u8] = include_bytes!("../../../shell/assets/icons/package-update.svg");
const SVG_PAITHOSH: &[u8] = include_bytes!("../../../shell/assets/icons/paithosh.svg");
const SVG_PAITHOSH_BODY: &[u8] = include_bytes!("../../../shell/assets/icons/paithosh-body.svg");
const SVG_PALETTE: &[u8] = include_bytes!("../../../shell/assets/icons/palette.svg");
const SVG_REFRESH: &[u8] = include_bytes!("../../../shell/assets/icons/refresh.svg");
const SVG_SHIELD: &[u8] = include_bytes!("../../../shell/assets/icons/shield.svg");
const SVG_SLIDERS: &[u8] = include_bytes!("../../../shell/assets/icons/sliders.svg");
const SVG_TERMINAL: &[u8] = include_bytes!("../../../shell/assets/icons/terminal.svg");

pub const ALL_ICON_NAMES: &[&str] = &[
    "alert-triangle",
    "archive",
    "bolt",
    "check",
    "chevron-right",
    "clock",
    "close",
    "code",
    "download",
    "folder",
    "home",
    "info",
    "layers",
    "package-update",
    "paithosh",
    "paithosh-body",
    "palette",
    "refresh",
    "shield",
    "sliders",
    "terminal",
];

fn svg_bytes(name: &str) -> Option<&'static [u8]> {
    match name {
        "alert-triangle" => Some(SVG_ALERT_TRIANGLE),
        "archive" => Some(SVG_ARCHIVE),
        "bolt" => Some(SVG_BOLT),
        "check" => Some(SVG_CHECK),
        "chevron-right" => Some(SVG_CHEVRON_RIGHT),
        "clock" => Some(SVG_CLOCK),
        "close" => Some(SVG_CLOSE),
        "code" => Some(SVG_CODE),
        "download" => Some(SVG_DOWNLOAD),
        "folder" => Some(SVG_FOLDER),
        "home" => Some(SVG_HOME),
        "info" => Some(SVG_INFO),
        "layers" => Some(SVG_LAYERS),
        "package-update" => Some(SVG_PACKAGE_UPDATE),
        "paithosh" => Some(SVG_PAITHOSH),
        "paithosh-body" => Some(SVG_PAITHOSH_BODY),
        "palette" => Some(SVG_PALETTE),
        "refresh" => Some(SVG_REFRESH),
        "shield" => Some(SVG_SHIELD),
        "sliders" => Some(SVG_SLIDERS),
        "terminal" => Some(SVG_TERMINAL),
        _ => None,
    }
}

#[derive(Hash, PartialEq, Eq)]
struct CacheKey {
    name: &'static str,
    px: u32,
    rot_deg_x10: i16,
    tint: Option<(u8, u8, u8, u8)>,
}

pub struct IconCache {
    trees: HashMap<&'static str, usvg::Tree>,
    pixmaps: HashMap<CacheKey, Pixmap>,
}

impl IconCache {
    pub fn new() -> Self {
        let mut trees = HashMap::new();
        let opt = usvg::Options::default();
        for &name in ALL_ICON_NAMES {
            if let Some(bytes) = svg_bytes(name)
                && let Ok(tree) = usvg::Tree::from_data(bytes, &opt)
            {
                trees.insert(name, tree);
            }
        }
        Self {
            trees,
            pixmaps: HashMap::new(),
        }
    }

    pub fn get(&mut self, name: &'static str, px: u32, tint: Option<Rgba>, rot_deg: f32) -> Option<&Pixmap> {
        let px = px.max(1);
        let rot_deg_x10 = (rot_deg * 10.0).round() as i16;
        let key = CacheKey {
            name,
            px,
            rot_deg_x10,
            tint: tint.map(|c| (c.r, c.g, c.b, c.a)),
        };

        if !self.pixmaps.contains_key(&key) {
            let tree = self.trees.get(name)?;
            let mut pm = Pixmap::new(px, px)?;
            let sz = tree.size();
            let sx = px as f32 / sz.width().max(1.0);
            let sy = px as f32 / sz.height().max(1.0);
            let half = px as f32 * 0.5;
            let tf = if rot_deg_x10 != 0 {
                Transform::from_scale(sx, sy)
                    .post_rotate_at(rot_deg, half, half)
            } else {
                Transform::from_scale(sx, sy)
            };
            resvg::render(tree, tf, &mut pm.as_mut());

            if let Some(c) = tint {
                let cr = c.r as f32 / 255.0;
                let cg = c.g as f32 / 255.0;
                let cb = c.b as f32 / 255.0;
                let ca = c.a as f32 / 255.0;
                for px_bytes in pm.data_mut().chunks_exact_mut(4) {
                    let a = px_bytes[3];
                    if a == 0 {
                        continue;
                    }
                    let af = (a as f32 / 255.0) * ca;
                    px_bytes[0] = (cr * af * 255.0).round().clamp(0.0, 255.0) as u8;
                    px_bytes[1] = (cg * af * 255.0).round().clamp(0.0, 255.0) as u8;
                    px_bytes[2] = (cb * af * 255.0).round().clamp(0.0, 255.0) as u8;
                    px_bytes[3] = (af * 255.0).round().clamp(0.0, 255.0) as u8;
                }
            }
            self.pixmaps.insert(key, pm);
        }

        let lookup = CacheKey {
            name,
            px,
            rot_deg_x10,
            tint: tint.map(|c| (c.r, c.g, c.b, c.a)),
        };
        self.pixmaps.get(&lookup)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn all_embedded_svgs_rasterize() {
        let mut cache = IconCache::new();
        for &name in ALL_ICON_NAMES {
            let pm = cache.get(name, 32, Some(Rgba::rgb(255, 255, 255)), 0.0);
            assert!(pm.is_some(), "Failed to rasterize SVG: {name}");
            let has_alpha = pm.unwrap().data().chunks_exact(4).any(|p| p[3] > 0);
            assert!(has_alpha, "SVG produced blank pixmap: {name}");
        }
    }
}
