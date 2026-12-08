#!/usr/bin/env bash
# Drop-in dmenu-compatible output picker for xdg-desktop-portal-wlr.
# Reads candidate output names from stdin and prints the selected output to stdout.
set -euo pipefail

mapfile -t OUTPUTS
[[ ${#OUTPUTS[@]} -eq 0 ]] && exit 1

if [[ ${#OUTPUTS[@]} -eq 1 ]]; then
    printf '%s\n' "${OUTPUTS[0]}"
    exit 0
fi

if command -v qs >/dev/null 2>&1; then
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    SHELL_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
    if qs -p "$SHELL_DIR" ipc show 2>/dev/null | grep -q "target paithosh"; then
        RES_FILE="$(mktemp /tmp/paithosh-wlr-portal-XXXXXX)"
        rm -f "$RES_FILE"
        qs -p "$SHELL_DIR" ipc call paithosh openPortalPicker "$RES_FILE" "" >/dev/null 2>&1 || true
        for _ in $(seq 1 300); do
            if [[ -s "$RES_FILE" ]]; then
                RAW="$(cat "$RES_FILE" 2>/dev/null || true)"
                rm -f "$RES_FILE"
                if [[ "$RAW" == "[SELECTION]/screen:"* ]]; then
                    printf '%s\n' "${RAW#\[SELECTION\]/screen:}"
                    exit 0
                fi
                exit 1
            fi
            sleep 0.1
        done
        rm -f "$RES_FILE"
    fi
fi

# Fallback: first available output
printf '%s\n' "${OUTPUTS[0]}"
