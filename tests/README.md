# Testing

Quick commands to test Paithosh without messing up your daily desktop setup.

## Backend

```bash
# Rust backend
cargo test --manifest-path backend/Cargo.toml

# Python tests (CLI, installer parity, shell updater)
python3 -m unittest discover -s tests/backend -p 'test_*.py' -v
```

## Installer

```bash
# Interactive dry-run GUI installer preview (opens a window; not a headless script test)
bash installer/test_installer.sh

# Full container test (more details in tests/installer/README.md)
./tests/installer/run.sh
```

## Visual & Animations

Opens a nested compositor window so your real config stays untouched.

```bash
# Open the visual test browser with Hyprland
./tests/visual/run.sh

# Jump straight to one scene
./tests/visual/run.sh --scene island.open-settings-morph

# Change window size/scale (default: 1440x900 @ 0.75)
./tests/visual/run.sh --size 1600x960 --scale 0.7

# Test across Hyprland and MangoWM
./tests/visual/run-matrix.sh
```

What to check while running visual tests:
- Lower **Rate** to `10%–25%` to catch clipping or weird animation bounces.
- Flip the quick toggles (top/bottom bar, themes, reduce motion, gooey) to make sure nothing breaks.
- Check the **Logs** drawer for errors, binding loops, or missing icons.

## Memory & Resource Check

Run this after touching heavy views, shaders, or background processes:

```bash
bash shell/scripts/test-profiler.sh
```

Look at RSS growth after closing popovers/apps to make sure memory isn't leaking.
