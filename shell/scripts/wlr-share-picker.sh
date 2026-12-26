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
    if qs -p "$SHELL_DIR" ipc show 2>/dev/null | grep -q "target portal"; then
        TMPDIR="$(mktemp -d)"
        trap 'rm -rf "$TMPDIR"' EXIT
        RES_FILE="$TMPDIR/result"
        if qs -p "$SHELL_DIR" ipc call portal open "$RES_FILE" "" >/dev/null 2>&1; then
            for _ in $(seq 1 300); do
                if [[ -s "$RES_FILE" ]]; then
                    RAW="$(cat "$RES_FILE" 2>/dev/null || true)"
                    if [[ "$RAW" == "[SELECTION]/screen:"* ]]; then
                        printf '%s\n' "${RAW#\[SELECTION\]/screen:}"
                        exit 0
                    fi
                    exit 1
                fi
                sleep 0.1
            done
        fi
    fi
fi

# Fallback: first available output
printf '%s\n' "${OUTPUTS[0]}"
