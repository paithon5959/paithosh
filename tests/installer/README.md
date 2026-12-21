# Paithosh Clean-Slate Installer Test System (`tests/installer/`)

End-to-end installer verification inside **ephemeral, empty rootless Podman containers** — zero host packages, zero host `$HOME` leakage, real `dnf5` / `pacman` / `paru` / `apt-get`, real Cargo builds, and a **headless Wayland + Quickshell runtime smoke boot**.

## Quick Start

```bash
# 1. Inspect supported distros, images, and cache usage
./tests/installer/run.sh --list-matrix

# 2. Full 4-stage clean-slate test on Fedora (dnf5 + COPR + Cargo + Headless Quickshell boot)
./tests/installer/run.sh --distro fedora --wm hyprland

# 3. Test across multiple distros in one run
./tests/installer/run.sh --distro fedora,arch,ubuntu --wm hyprland

# 4. Test Arch with AUR helper (paru-bin) + MangoWM
./tests/installer/run.sh --distro arch-aur --wm mangowm

# 5. 100% cold network run (bypass persistent package & Cargo download caches)
./tests/installer/run.sh --distro fedora --cold

# 6. Interactive Wayland passthrough (view/test shell or GUI installer live from clean container)
./tests/installer/run.sh --distro fedora --interactive
```

## 4-Stage Pipeline

1. **Stage 1 — Clean Pre-Audit & Bootstrap**: Verifies `qs`, `Hyprland`, `cargo`, `python3`, and `git` are NOT preinstalled, then runs `install.sh` via the exact `curl | bash` piped flow against the read-only mounted repo (`/src/paithosh:ro`).
2. **Stage 2 — Real Installer Execution**: Runs `install_cli.sh` + `apply.sh` as unprivileged user `tester` with real package installation, Rust `paithosh`/`paisho` compilation, WM config sync, theme sync, and XDG portal setup.
3. **Stage 3 — Post-Install Integrity Audit (`verify-installed.py`)**: Re-runs `audit.sh --json` (asserts 0 missing core/selected packages on strict distros), checks native Rust binaries + `ldd`, verifies Python C-bindings (`cairo`, `gi/Rsvg`, `PIL`, `dbus`), and validates generated configs/portals.
4. **Stage 4 — Headless Wayland + Quickshell Smoke Boot (`smoke-boot.sh`)**: Launches `dbus-run-session` + headless compositor (`AQUAMARINE_BACKEND=headless` / `WLR_BACKENDS=headless` + `LIBGL_ALWAYS_SOFTWARE=1`) + `PAITHOSH_VISUAL_TEST=1 qs -p shell/shell.qml`, probes `visualtest.getState` and `openIslandApp settings` via IPC, and fails on any missing QML module, Qt plugin error, or JS/QML warning.

## Caching & Isolation

- Every run uses `podman run --rm` on a **100% fresh container rootfs** (zero preinstalled packages).
- Download caches are persisted under `~/.cache/paithosh-installer-test/` (`dnf5`, `pacman`, `apt`, and `.crate` files — never `target/`). Use `--cold` to disable all caches.
- All logs and `summary.json` are written to `/tmp/paithosh-installer-test-<timestamp>/` (or `--out <dir>`).
