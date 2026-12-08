#!/usr/bin/env bash
set -euo pipefail

# Paithosh Isolated Nested Hyprland Visual Test Launcher
# Usage:
#   ./tests/visual/run.sh                    # Launch Visual Test Browser + Nested Hyprland Stage
#   ./tests/visual/run.sh --scene <id>       # Open directly to a specific scene ID
#   ./tests/visual/run.sh --size 1440x900    # Custom nested Hyprland stage resolution
#   ./tests/visual/run.sh --scale 0.75       # Nested Hyprland scale (default 0.75)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

STAGE_SIZE="1440x900"
STAGE_SCALE="0.75"
INITIAL_SCENE=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --scene)
            INITIAL_SCENE="${2:-}"
            shift 2
            ;;
        --size)
            STAGE_SIZE="${2:-1440x900}"
            shift 2
            ;;
        --scale)
            STAGE_SCALE="${2:-0.75}"
            shift 2
            ;;
        -h|--help)
            sed -n '3,8p' "$0" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *)
            echo "[vtest] Unknown option: $1" >&2
            exit 2
            ;;
    esac
done

for bin in Hyprland qs hyprctl python3; do
    if ! command -v "$bin" >/dev/null 2>&1; then
        echo "[vtest] Missing required binary: $bin" >&2
        exit 1
    fi
done

PAITHOSH_BIN=""
for cand in "$REPO_ROOT/backend/target/release/paithosh" "$HOME/.local/bin/paithosh" "/usr/local/bin/paithosh" "$(command -v paithosh 2>/dev/null || true)"; do
    if [[ -n "$cand" && -x "$cand" ]]; then
        PAITHOSH_BIN="$cand"
        break
    fi
done

SANDBOX="$(mktemp -d /tmp/paithosh-vtest-XXXXXX)"
HYPR_PID=""

cleanup() {
    set +e
    if [[ -f "$SANDBOX/rec.pid" ]]; then
        kill "$(cat "$SANDBOX/rec.pid" 2>/dev/null)" 2>/dev/null || true
    fi
    if [[ -f "$SANDBOX/sandbox.pid" ]]; then
        kill "$(cat "$SANDBOX/sandbox.pid" 2>/dev/null)" 2>/dev/null || true
    fi
    if [[ -f "$SANDBOX/dummies.pids" ]]; then
        while read -r dpid; do
            [[ -n "$dpid" ]] && kill "$dpid" 2>/dev/null || true
        done < "$SANDBOX/dummies.pids"
    fi
    if [[ -f "$SANDBOX/shell.pid" ]]; then
        kill "$(cat "$SANDBOX/shell.pid" 2>/dev/null)" 2>/dev/null || true
    fi
    if [[ -n "$HYPR_PID" ]]; then
        kill "$HYPR_PID" 2>/dev/null || true
        wait "$HYPR_PID" 2>/dev/null || true
    fi
    rm -rf "$SANDBOX"
}
trap cleanup EXIT INT TERM

# 1. Prepare isolated HOME, XDG dirs, sample files, wallpapers & module symlinks
mkdir -p "$SANDBOX/home/.config/paithosh/wallpapers" \
         "$SANDBOX/home/.local/share/paithosh/modules" \
         "$SANDBOX/home/.cache/paithosh" \
         "$SANDBOX/home/Documents" \
         "$SANDBOX/home/Pictures" \
         "$SANDBOX/home/Downloads" \
         "$SANDBOX/hypr" \
         /tmp/paithosh-vtest-captures

cat > "$SANDBOX/home/.config/paithosh/settings.json" <<'JSON'
{
  "themePreset": "OLED Pure",
  "globalSurfaceTheme": "OLED Pure",
  "barPosition": "top",
  "topEdgeOffset": true,
  "islandCornerRadius": "26px (Default)",
  "gooeyEnabled": true,
  "reduceMotion": false,
  "speedMultiplier": 1.0,
  "systemSoundEnabled": false,
  "hideBarFullscreen": true,
  "autoHideOnOverlap": true,
  "dodgeCursor": false,
  "reserveIslandSpace": false,
  "wallpaperColorEnabled": false,
  "wallpaperColorMode": "Solid",
  "wallpapersDisabled": false,
  "transitionMode": "crossfade-scale"
}
JSON

if [[ -f "$REPO_ROOT/shell/assets/wallpapers/default.png" ]]; then
    cp "$REPO_ROOT/shell/assets/wallpapers/default.png" "$SANDBOX/home/.config/paithosh/wallpapers/00-default.png"
fi

# Generate 3 distinct colorful gradient wallpapers with Python stdlib (zero Pillow dependency)
python3 - "$SANDBOX/home/.config/paithosh/wallpapers" "$SANDBOX/home/Pictures" <<'PY'
import os, struct, sys, zlib

wp_dir, pic_dir = sys.argv[1], sys.argv[2]

def write_grad_png(path, c1, c2, w=320, h=180):
    rows = []
    for y in range(h):
        ty = y / max(1, h - 1)
        row = bytearray([0])
        for x in range(w):
            tx = x / max(1, w - 1)
            t = 0.65 * tx + 0.35 * ty
            r = int(c1[0] + (c2[0] - c1[0]) * t) & 0xFF
            g = int(c1[1] + (c2[1] - c1[1]) * t) & 0xFF
            b = int(c1[2] + (c2[2] - c1[2]) * t) & 0xFF
            row.extend((r, g, b))
        rows.append(bytes(row))
    raw = b"".join(rows)
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    ihdr = struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)

write_grad_png(os.path.join(wp_dir, "01-midnight-nord.png"), (22, 34, 56), (94, 152, 186))
write_grad_png(os.path.join(wp_dir, "02-amber-dusk.png"), (38, 24, 34), (214, 128, 66))
write_grad_png(os.path.join(wp_dir, "03-emerald-mist.png"), (14, 38, 36), (72, 188, 164))
write_grad_png(os.path.join(pic_dir, "sample-landscape.png"), (28, 42, 68), (136, 192, 208))
PY

printf '# Paithosh Visual Test Sandbox\nIsolated sample document for FilesView & PickerView.\n' > "$SANDBOX/home/Documents/notes.md"
printf '{"name":"paithosh-vtest","isolated":true}\n' > "$SANDBOX/home/Documents/config.json"
printf 'Sample download artifact\n' > "$SANDBOX/home/Downloads/archive-sample.txt"

for mod in "$REPO_ROOT"/modules/*; do
    [[ -d "$mod" ]] || continue
    ln -sfn "$mod" "$SANDBOX/home/.local/share/paithosh/modules/$(basename "$mod")"
done

# 2. Build isolated nested Hyprland Lua config
cp -r "$REPO_ROOT/defaults/hypr/"* "$SANDBOX/hypr/"

cat > "$SANDBOX/hypr/nested.lua" <<LUA
package.path = "${SANDBOX}/hypr/?.lua;" .. package.path

hl.config({ autogenerated = false })

hl.monitor({
    output   = "WL-1",
    mode     = "${STAGE_SIZE}@60",
    position = "0x0",
    scale    = ${STAGE_SCALE},
})

require("config.appearance")
require("config.animations")
require("config.rules")

hl.bind("SUPER + Q", hl.dsp.window.close())

hl.on("hyprland.start", function ()
    local cmd = string.format(
        'printf "NESTED_WAYLAND_DISPLAY=%%s\\nNESTED_HYPR_SIG=%%s\\n" "\$WAYLAND_DISPLAY" "\$HYPRLAND_INSTANCE_SIGNATURE" > %q; ' ..
        '(HOME=%q XDG_CONFIG_HOME=%q XDG_DATA_HOME=%q XDG_CACHE_HOME=%q ' ..
        'PAISHO_REPO_ROOT=%q PAITHOSH_BIN=%q PAITHOSH_VISUAL_TEST=1 QS_NO_RELOAD_POPUP=1 ' ..
        'exec qs -p %q) > %q 2>&1 & echo \$! > %q',
        "${SANDBOX}/ready.env",
        "${SANDBOX}/home",
        "${SANDBOX}/home/.config",
        "${SANDBOX}/home/.local/share",
        "${SANDBOX}/home/.cache",
        "${REPO_ROOT}",
        "${PAITHOSH_BIN}",
        "${REPO_ROOT}/shell",
        "${SANDBOX}/shell.log",
        "${SANDBOX}/shell.pid"
    )
    hl.exec_cmd(cmd)
end)
LUA

# Verify generated Lua config before launching
if ! VERIFY_OUT="$(Hyprland --verify-config -c "$SANDBOX/hypr/nested.lua" 2>&1)"; then
    echo "[vtest] Nested Hyprland config error:" >&2
    echo "$VERIFY_OUT" >&2
    exit 1
fi

# 3. Launch isolated nested Hyprland compositor
echo "[vtest] Starting isolated nested Hyprland (${STAGE_SIZE})..."
Hyprland -c "$SANDBOX/hypr/nested.lua" > "$SANDBOX/hypr.log" 2>&1 &
HYPR_PID=$!

# Wait for nested Wayland + Hyprland + Quickshell visualtest IPC
for _ in $(seq 1 150); do
    if [[ -f "$SANDBOX/ready.env" && -f "$SANDBOX/shell.pid" ]]; then
        SHELL_PID="$(cat "$SANDBOX/shell.pid" 2>/dev/null || true)"
        if [[ -n "$SHELL_PID" ]] && qs ipc --pid "$SHELL_PID" show 2>/dev/null | grep -q "target visualtest"; then
            break
        fi
    fi
    if ! kill -0 "$HYPR_PID" 2>/dev/null; then
        echo "[vtest] Nested Hyprland exited unexpectedly. Log:" >&2
        tail -n 40 "$SANDBOX/hypr.log" >&2 || true
        exit 1
    fi
    sleep 0.1
done

if [[ ! -f "$SANDBOX/ready.env" || ! -f "$SANDBOX/shell.pid" ]]; then
    echo "[vtest] Timed out waiting for nested Hyprland / Quickshell." >&2
    tail -n 40 "$SANDBOX/hypr.log" "$SANDBOX/shell.log" 2>/dev/null || true
    exit 1
fi

# shellcheck disable=SC1090
source "$SANDBOX/ready.env"
SHELL_PID="$(cat "$SANDBOX/shell.pid")"

if ! qs ipc --pid "$SHELL_PID" show 2>/dev/null | grep -q "target visualtest"; then
    echo "[vtest] VisualTestBridge IPC not registered in nested shell. Log:" >&2
    tail -n 40 "$SANDBOX/shell.log" >&2 || true
    exit 1
fi

echo "[vtest] Nested Stage ready (WAYLAND_DISPLAY=$NESTED_WAYLAND_DISPLAY, SHELL_PID=$SHELL_PID)"
echo "[vtest] Opening Paithosh Visual Test Browser on host..."

# 4. Prepare Quickshell wrapper root inside sandbox so shell/ & tests/ resolve inside config dir
mkdir -p "$SANDBOX/qs-root"
ln -sfn "$REPO_ROOT/shell" "$SANDBOX/qs-root/shell"
ln -sfn "$REPO_ROOT/tests" "$SANDBOX/qs-root/tests"
cat > "$SANDBOX/qs-root/browser.qml" <<'QML'
import "tests/visual/browser"
BrowserApp {}
QML
cat > "$SANDBOX/qs-root/sandbox.qml" <<'QML'
import "tests/visual/sandbox"
SandboxApp {}
QML
cat > "$SANDBOX/qs-root/dummy.qml" <<'QML'
import "tests/visual/sandbox"
DummyClient {}
QML

# 5. Auto-adjust host Hyprland dwindle splitratio (~70% Nested Stage / ~30% Browser) once Browser maps
if [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then
    (
        for _ in $(seq 1 40); do
            if hyprctl clients -j 2>/dev/null | grep -q "Paithosh Visual Test Browser"; then
                sleep 0.2
                hyprctl dispatch 'hl.dsp.focus({ window = "class:^(Hyprland)$" })' >/dev/null 2>&1 || true
                hyprctl dispatch 'hl.dsp.layout("splitratio exact 1.40")' >/dev/null 2>&1 || true
                break
            fi
            sleep 0.1
        done
    ) &
fi

# 6. Launch Host Visual Test Browser (foreground; exiting closes nested stage cleanly)
PVT_SANDBOX_DIR="$SANDBOX" \
PVT_NESTED_WAYLAND="$NESTED_WAYLAND_DISPLAY" \
PVT_NESTED_HYPR_SIG="$NESTED_HYPR_SIG" \
PVT_SHELL_PID="$SHELL_PID" \
PVT_REPO_ROOT="$REPO_ROOT" \
PVT_PAITHOSH_BIN="$PAITHOSH_BIN" \
PVT_INITIAL_SCENE="$INITIAL_SCENE" \
QS_NO_RELOAD_POPUP=1 \
qs -p "$SANDBOX/qs-root/browser.qml"
