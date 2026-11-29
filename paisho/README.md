# paisho

Minimal zero-dependency Rust session & shell supervisor for Paithosh, with automatic safe rollback and standalone **Blackspace** fallback mode.

## Build

```bash
cargo build --release --manifest-path paisho/Cargo.toml
```

Binary output: `paisho/target/release/paisho`

## CLI Usage

```bash
paisho                      # Supervise Hyprland + Paithosh shell (default session entry)
paisho check                # Run pre-flight checks (runtime dir, qs, Hyprland --verify-config, QML files)
paisho shell                # Supervise Paithosh shell on the active WAYLAND_DISPLAY
paisho blackspace           # Launch standalone Blackspace fallback shell
paisho blackspace --preview # Preview Blackspace in a fullscreen window (close with Super + Q)
paisho blackspace --notice  # Show rollback notice dialog for ~/.cache/paisho/last-incident.json
```

## Optional Session Install

```bash
sudo install -Dm755 paisho/target/release/paisho /usr/local/bin/paisho
sudo install -Dm644 paisho/paisho.desktop /usr/share/wayland-sessions/paisho.desktop
```
