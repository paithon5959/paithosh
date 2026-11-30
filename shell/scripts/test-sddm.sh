#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="/home/paithon/Projects/paithosh"
SDDM_DIR="$ROOT_DIR/sddm/paithosh"
HARNESS="$SDDM_DIR/PreviewHarness.qml"
LOG_FILE="/tmp/paithosh-sddm-test.log"
SHOT_DIR="/tmp/paithosh-sddm-shots"
QS_PID=""

cleanup() {
    if [[ -n "${QS_PID:-}" ]] && kill -0 "$QS_PID" 2>/dev/null; then
        kill "$QS_PID" 2>/dev/null || true
        wait "$QS_PID" 2>/dev/null || true
    fi
}
trap cleanup EXIT

echo "=== [1/4] Static Standard & Containment Audit ==="

# 1. Zero Quickshell imports in pure SDDM files
if rg -n "import Quickshell" "$SDDM_DIR/Main.qml" "$SDDM_DIR/SddmTheme.qml" "$SDDM_DIR/components/" >/dev/null 2>&1; then
    echo "FAIL: Found Quickshell import in pure SDDM files!"
    rg -n "import Quickshell" "$SDDM_DIR/Main.qml" "$SDDM_DIR/SddmTheme.qml" "$SDDM_DIR/components/"
    exit 1
fi

# 2. Forbidden tokens / legacy drift
if rg -n "\bTheme\.red\b|\bTheme\.border\b|closePopover\(" "$SDDM_DIR" >/dev/null 2>&1; then
    echo "FAIL: Found forbidden legacy token!"
    rg -n "\bTheme\.red\b|\bTheme\.border\b|closePopover\(" "$SDDM_DIR"
    exit 1
fi

# 3. No hardcoded neutral hexes or Qt.rgba(1,1,1,...) outside SddmTheme.qml
if rg -n '#000000|#ffffff|#181820|Qt\.rgba\(1,\s*1,\s*1' "$SDDM_DIR/Main.qml" "$SDDM_DIR/components/" >/dev/null 2>&1; then
    echo "FAIL: Found hardcoded neutral color outside SddmTheme.qml!"
    rg -n '#000000|#ffffff|#181820|Qt\.rgba\(1,\s*1,\s*1' "$SDDM_DIR/Main.qml" "$SDDM_DIR/components/"
    exit 1
fi

# 4. No raw TextInput element outside AnimatedTextInput.qml
if rg -n "\bTextInput\s*\{" "$SDDM_DIR/Main.qml" "$SDDM_DIR/components/LoginView.qml" >/dev/null 2>&1; then
    echo "FAIL: Found raw TextInput in LoginView/Main!"
    exit 1
fi

# 5. No QML self-shadowing of SDDM context properties in Main.qml
if rg -n "\b(sessionModel\s*:\s*sessionModel|userModel\s*:\s*userModel)\b" "$SDDM_DIR/Main.qml" >/dev/null 2>&1; then
    echo "FAIL: Found QML self-shadowing of sessionModel/userModel in Main.qml!"
    exit 1
fi

# 5. Verify all referenced SVG icons exist
MISSING_ICONS=0
while IFS= read -r icon; do
    if [[ ! -f "$SDDM_DIR/assets/icons/${icon}.svg" ]]; then
        echo "FAIL: Missing SVG icon: ${icon}.svg"
        MISSING_ICONS=1
    fi
done < <(rg -IoN 'sourceName:\s*"([a-z0-9-]+)"' -r '$1' "$SDDM_DIR/components/" | sort -u)
if [[ "$MISSING_ICONS" -ne 0 ]]; then
    exit 1
fi

echo "PASS: Static audit clean."

echo "=== [2/4] Launch Quickshell Preview Harness ==="
rm -rf "$SHOT_DIR"
mkdir -p "$SHOT_DIR"
: > "$LOG_FILE"

quickshell -p "$HARNESS" >"$LOG_FILE" 2>&1 &
QS_PID=$!

# Wait for IPC to become ready
READY=0
for _ in $(seq 1 30); do
    if quickshell ipc -p "$HARNESS" call sddm getState >/dev/null 2>&1; then
        READY=1
        break
    fi
    sleep 0.25
done

if [[ "$READY" -ne 1 ]]; then
    echo "FAIL: PreviewHarness IPC did not come ready. Log:"
    cat "$LOG_FILE"
    exit 1
fi

call_ipc() {
    quickshell ipc -p "$HARNESS" call sddm "$@"
}

assert_state() {
    local expr="$1"
    local desc="$2"
    local json
    json="$(call_ipc getState)"
    if ! python3 -c "import json,sys; d=json.loads(sys.argv[1]); assert ($expr), f'Got: {d}'" "$json"; then
        echo "FAIL: $desc"
        exit 1
    fi
    echo "  PASS: $desc"
}

capture_shot() {
    local name="$1"
    if command -v grim >/dev/null 2>&1; then
        grim "$SHOT_DIR/${name}.png" >/dev/null 2>&1 || true
    elif command -v spectacle >/dev/null 2>&1; then
        spectacle -b -n -f -o "$SHOT_DIR/${name}.png" >/dev/null 2>&1 || true
    fi
}

echo "=== [3/4] Automated State & Pairwise Transition Tests ==="

# Idle
sleep 0.3
assert_state "d['inputOpen'] is False and d['activeSession'] == 'Paithosh'" "Initial idle state"
capture_shot "01-idle"

# Open password input + long password containment
call_ipc setInputOpen true
sleep 0.35
call_ipc setPassword "super-long-password-containment-check-1234567890"
sleep 0.3
assert_state "d['inputOpen'] is True" "Password input opened"
capture_shot "02-password-open"

# Wrong password -> shake + error
call_ipc submit
sleep 0.4
assert_state "d['isError'] is True and d['inputOpen'] is True" "Auth error triggers shake & keeps input open"
capture_shot "03-auth-error"

# Session popover while inputOpen (pairwise check: input stays or popover opens cleanly)
call_ipc toggleSessionPopover
sleep 0.45
assert_state "d['sessionPopoverOpen'] is True and d['powerPopoverOpen'] is False" "Session popover opened"
capture_shot "04-session-popover"

# Select KDE Plasma (index 3)
call_ipc selectSession 3
sleep 0.35
assert_state "d['sessionPopoverOpen'] is False and d['activeSession'] == 'KDE Plasma'" "Selected KDE Plasma session"

# Select Hyprland (index 1)
call_ipc toggleSessionPopover
sleep 0.3
call_ipc selectSession 1
sleep 0.35
assert_state "d['activeSession'] == 'Hyprland'" "Selected Hyprland session"

# Select 32+ char long session name (index 4)
call_ipc toggleSessionPopover
sleep 0.3
call_ipc selectSession 4
sleep 0.35
assert_state "d['selectedSessionIndex'] == 4" "Selected long session name (containment check)"
capture_shot "05-long-session"

# Power popover (pairwise: closes session/user popovers)
call_ipc togglePowerPopover
sleep 0.45
assert_state "d['powerPopoverOpen'] is True and d['sessionPopoverOpen'] is False" "Power popover opened"
capture_shot "06-power-popover"

# User popover
call_ipc toggleUserPopover
sleep 0.45
assert_state "d['userPopoverOpen'] is True and d['powerPopoverOpen'] is False" "User popover opened"
call_ipc selectUser "guest"
sleep 0.3
assert_state "d['activeUser'] == 'guest' and d['userPopoverOpen'] is False" "Switched user to guest"

# Bottom bar mirroring + Nord Frost preset
call_ipc setPreset "Nord Frost"
call_ipc setBarPosition "bottom"
call_ipc toggleSessionPopover
sleep 0.45
assert_state "d['barPosition'] == 'bottom' and d['preset'] == 'Nord Frost' and d['sessionPopoverOpen'] is True" "Bottom bar + Nord Frost preset"
capture_shot "07-bottom-nord-frost"

# Reduce motion + auth success
call_ipc setReduceMotion true
call_ipc selectSession 0
call_ipc setPassword "paithosh"
call_ipc submit
sleep 0.35
assert_state "d['loginSuccess'] is True and d['reduceMotion'] is True" "Login success with reduceMotion"
capture_shot "08-success"

# Reset
call_ipc reset
sleep 0.35
assert_state "d['inputOpen'] is False and d['loginSuccess'] is False and d['barPosition'] == 'top' and d['preset'] == 'OLED Pure'" "Reset to clean OLED Pure top idle"

echo "=== [4/4] QML / JS / Binding-Loop Log Audit ==="
if rg -n "TypeError|ReferenceError|Binding loop|Unable to assign|Cannot assign|QML.*Warning|QML.*Error" "$LOG_FILE" >/dev/null 2>&1; then
    echo "FAIL: Found QML/JS warnings or errors in log:"
    rg -n "TypeError|ReferenceError|Binding loop|Unable to assign|Cannot assign|QML.*Warning|QML.*Error" "$LOG_FILE"
    exit 1
fi

echo "PASS: Zero QML/JS/binding-loop warnings."
echo "Screenshots saved in: $SHOT_DIR"
ls -la "$SHOT_DIR" || true
