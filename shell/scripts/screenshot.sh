#!/usr/bin/env bash
set -euo pipefail

# Unified Wayland screenshot helper (Hyprland, Labwc, MangoWM)
# Usage: screenshot.sh <region-clip|full-clip|region-save|full-save> [shell_dir]

MODE="${1:-region-clip}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHELL_DIR="${2:-$(cd "$SCRIPT_DIR/.." && pwd)}"

notify_island() {
    local msg="$1"
    qs -p "$SHELL_DIR" ipc call paithosh notifyStatus "$msg" >/dev/null 2>&1 || true
}

TMP_PNG="$(mktemp /tmp/paithosh-shot-XXXXXX.png)"
cleanup() {
    rm -f "$TMP_PNG"
}
trap cleanup EXIT

case "$MODE" in
    region-clip)
        GEOM="$(slurp 2>/dev/null)" || exit 0
        [[ -n "$GEOM" ]] || exit 0
        # Brief yield so slurp's layer surface unmaps cleanly before grim captures
        sleep 0.05
        grim -g "$GEOM" "$TMP_PNG"
        wl-copy --type image/png < "$TMP_PNG"
        notify_island "Region copied"
        ;;
    full-clip)
        grim "$TMP_PNG"
        wl-copy --type image/png < "$TMP_PNG"
        notify_island "Screenshot copied"
        ;;
    region-save)
        GEOM="$(slurp 2>/dev/null)" || exit 0
        [[ -n "$GEOM" ]] || exit 0
        sleep 0.05
        OUT_DIR="${HOME}/Pictures/Screenshots"
        mkdir -p "$OUT_DIR"
        OUT="${OUT_DIR}/region_$(date +%Y%m%d_%H%M%S).png"
        grim -g "$GEOM" "$OUT"
        notify_island "Region saved"
        ;;
    full-save)
        OUT_DIR="${HOME}/Pictures/Screenshots"
        mkdir -p "$OUT_DIR"
        OUT="${OUT_DIR}/shot_$(date +%Y%m%d_%H%M%S).png"
        grim "$OUT"
        notify_island "Screenshot saved"
        ;;
    *)
        echo "Usage: $0 <region-clip|full-clip|region-save|full-save> [shell_dir]" >&2
        exit 2
        ;;
esac
