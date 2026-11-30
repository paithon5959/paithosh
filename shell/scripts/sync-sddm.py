#!/usr/bin/env python3
"""Sync Paithosh Lock Screen & appearance settings to SDDM Whitespace theme.conf."""
import json
import os
import shutil
import sys
from pathlib import Path

SETTINGS = Path.home() / ".config/paithosh/settings.json"
REPO_THEME = Path(__file__).resolve().parents[2] / "sddm/paithosh"
SYS_THEME = Path("/usr/share/sddm/themes/paithosh")


def sync_target(theme_dir: Path, data: dict) -> bool:
    conf = theme_dir / "theme.conf"
    assets = theme_dir / "assets"
    if not theme_dir.is_dir() or not os.access(theme_dir, os.W_OK):
        if not (conf.exists() and os.access(conf, os.W_OK)):
            return False

    bg_value = ""
    wp_disabled = bool(data.get("wallpapersDisabled", False))
    wp_raw = str(data.get("wallpaperPath", "") or "").replace("file://", "").strip()
    if not wp_disabled and wp_raw and Path(wp_raw).is_file() and assets.is_dir() and os.access(assets, os.W_OK):
        ext = Path(wp_raw).suffix.lower() or ".png"
        dst = assets / f"wallpaper{ext}"
        for old in assets.glob("wallpaper.*"):
            if old != dst:
                old.unlink(missing_ok=True)
        shutil.copy2(wp_raw, dst)
        os.chmod(dst, 0o644)
        bg_value = f"assets/wallpaper{ext}"

    preset = str(data.get("activePreset") or data.get("surfaceTheme") or "OLED Pure")
    bar_pos = "bottom" if data.get("barPosition") == "bottom" else "top"
    dim = max(15, min(75, int(round(float(data.get("lockDimOpacity", 36))))))
    reduce_motion = "true" if data.get("reduceMotion", False) else "false"
    speed = float(data.get("speedMultiplier", 1.0) or 1.0)

    content = (
        "[General]\n"
        f"Preset={preset}\n"
        f"BarPosition={bar_pos}\n"
        f"Background={bg_value}\n"
        f"DimOpacity={dim}\n"
        f"ReduceMotion={reduce_motion}\n"
        f"SpeedMultiplier={speed:.2f}\n"
    )
    conf.write_text(content, encoding="utf-8")
    os.chmod(conf, 0o644)
    return True


def main() -> int:
    if not SETTINGS.is_file():
        return 0
    try:
        data = json.loads(SETTINGS.read_text(encoding="utf-8"))
    except Exception:
        return 1

    sync_target(REPO_THEME, data)
    sync_target(SYS_THEME, data)
    return 0


if __name__ == "__main__":
    sys.exit(main())
