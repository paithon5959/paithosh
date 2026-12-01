# Changelog

## [v1.7.1] - 2026-12-01 (Hotfix)

### Fixed
- **Steam (Flatpak) & XWayland apps launch failure**: `paisho` now waits for `DISPLAY` in `systemd --user` environment (with `/tmp/.X11-unix` fallback) and propagates session environment variables (`DISPLAY`, `QT_IM_MODULE`, `XMODIFIERS`, `SDL_IM_MODULE`, `QT_QPA_PLATFORMTHEME`, `HYPRCURSOR_*`, `XCURSOR_*`, `XDPH_SHARE_PICKER`, `MOZ_ENABLE_WAYLAND`, `_JAVA_AWT_WM_NONREPARENTING`, `XDG_BACKEND`) to Quickshell (`qs`) on startup.
- **Hyprland autostart env sync**: Added `QT_IM_MODULE`, `XMODIFIERS`, and `SDL_IM_MODULE` to `dbus-update-activation-environment --systemd` in `defaults/hypr/config/autostart.lua`.
