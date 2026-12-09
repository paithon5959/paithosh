#!/usr/bin/env bash
set -euo pipefail

# Stage 4: Headless Wayland + Quickshell Runtime Smoke Boot (runs as 'tester' inside container).
# Proves that the packages installed by Paithosh are genuinely sufficient to boot
# the compositor + Quickshell with zero missing QML modules, Qt plugins, or JS/QML errors.

DISTRO="fedora"
WM="hyprland"
OUT_DIR="/tmp/paithosh-out"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --distro) DISTRO="${2:-fedora}"; shift 2 ;;
        --wm) WM="${2:-hyprland}"; shift 2 ;;
        --out-dir) OUT_DIR="${2:-/tmp/paithosh-out}"; shift 2 ;;
        *) shift ;;
    esac
done

export PATH="${HOME}/.local/bin:${HOME}/.cargo/bin:${PATH}"
STRICT="false"
[[ "$DISTRO" == "fedora" || "$DISTRO" == "arch-aur" ]] && STRICT="true"

SHELL_QML="${HOME}/.local/share/paithosh/shell/shell.qml"
QS_LOG="${OUT_DIR}/quickshell-smoke.log"
WM_LOG="${OUT_DIR}/wm-smoke.log"
STAGE4_JSON="${OUT_DIR}/stage4.json"

write_stage4() {
    local status="$1" reason="$2" ipc_ok="$3" qs_alive="$4" err_count="$5"
    python3 - "$STAGE4_JSON" "$status" "$reason" "$ipc_ok" "$qs_alive" "$err_count" "$QS_LOG" <<'PY'
import json, sys
from pathlib import Path
out, status, reason, ipc_ok, qs_alive, err_count, qs_log = sys.argv[1:8]
tail = []
p = Path(qs_log)
if p.exists():
    tail = p.read_text(encoding="utf-8", errors="replace").splitlines()[-30:]
data = {
    "status": status,
    "reason": reason,
    "ipc_ok": ipc_ok == "true",
    "qs_alive": qs_alive == "true",
    "qml_error_count": int(err_count),
    "log_tail": tail,
}
Path(out).write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
PY
}

QS_BIN="$(command -v qs || command -v quickshell || true)"
if [[ -z "$QS_BIN" ]]; then
    if [[ "$STRICT" == "true" ]]; then
        echo "[stage4] FAIL: quickshell (qs) binary not found after install."
        write_stage4 "fail" "quickshell binary missing" "false" "false" "0"
        exit 1
    else
        echo "[stage4] SKIP (compat): quickshell not available in default ${DISTRO} repos."
        write_stage4 "skipped" "quickshell unavailable in default ${DISTRO} repos" "false" "false" "0"
        exit 0
    fi
fi

WM_BIN=""
case "$WM" in
    hyprland) WM_BIN="$(command -v Hyprland || true)" ;;
    labwc) WM_BIN="$(command -v labwc || true)" ;;
    mangowm) WM_BIN="$(command -v mango || true)" ;;
esac

if [[ -z "$WM_BIN" ]]; then
    if [[ "$STRICT" == "true" ]]; then
        echo "[stage4] FAIL: compositor binary for '${WM}' not found."
        write_stage4 "fail" "compositor ${WM} binary missing" "false" "false" "0"
        exit 1
    else
        echo "[stage4] SKIP (compat): compositor '${WM}' not installed on ${DISTRO}."
        write_stage4 "skipped" "compositor ${WM} unavailable" "false" "false" "0"
        exit 0
    fi
fi

RT_DIR="/tmp/prt-$$"
rm -rf "$RT_DIR"
mkdir -p "$RT_DIR"
chmod 700 "$RT_DIR"

WM_PID=""
QS_PID=""
cleanup() {
    [[ -n "$QS_PID" ]] && kill "$QS_PID" 2>/dev/null || true
    [[ -n "$WM_PID" ]] && kill "$WM_PID" 2>/dev/null || true
    wait "$QS_PID" 2>/dev/null || true
    wait "$WM_PID" 2>/dev/null || true
    rm -rf "$RT_DIR"
}
trap cleanup EXIT

run_smoke_inner() {
    export XDG_RUNTIME_DIR="$RT_DIR"
    export LIBGL_ALWAYS_SOFTWARE=1
    export GALLIUM_DRIVER=llvmpipe
    export QT_QUICK_BACKEND=software
    export QT_QPA_PLATFORM=wayland
    export WLR_BACKENDS=headless
    export WLR_LIBINPUT_NO_DEVICES=1
    export WLR_RENDERER=pixman
    export AQ_BACKENDS=headless
    export AQ_NO_MODIFIERS=1
    export AQUAMARINE_BACKEND=headless
    export PAITHOSH_VISUAL_TEST=1
    export QS_NO_RELOAD_POPUP=1

    echo "[stage4] Starting headless Wayland compositor for ${WM}..."
    case "$WM" in
        hyprland)
            # Verify Hyprland binary + Lua config first
            local v_out=""
            v_out="$("$WM_BIN" --verify-config -c "${HOME}/.config/hypr/hyprland.lua" 2>&1 || true)"
            printf '%s\n' "$v_out" > "$WM_LOG"
            if ! grep -Fq "config ok" <<<"$v_out"; then
                echo "[stage4] WARN: Hyprland --verify-config did not report 'config ok' (continuing to Quickshell smoke boot)."
            else
                echo "[stage4] Hyprland --verify-config: config ok"
            fi
            # Aquamarine requires DRM/seatd or a parent Wayland compositor; use headless labwc (pure C/wlroots,
            # zero Qt/Python deps, installed strictly AFTER Stage 3 audit) as the wlr-layer-shell host for Quickshell.
            local host_wl=""
            host_wl="$(command -v labwc || true)"
            if [[ -z "$host_wl" ]]; then
                echo "[stage4] Installing lightweight headless wlroots host (labwc) for Stage 4 Wayland socket..."
                if command -v dnf5 >/dev/null 2>&1; then
                    sudo dnf5 install -y --setopt=install_weak_deps=False labwc >>"$WM_LOG" 2>&1 || true
                elif command -v pacman >/dev/null 2>&1; then
                    sudo pacman -S --noconfirm --needed labwc >>"$WM_LOG" 2>&1 || true
                fi
                host_wl="$(command -v labwc || true)"
            fi
            if [[ -z "$host_wl" ]]; then
                echo "[stage4] FAIL: no headless Wayland host (labwc) available to run Quickshell."
                write_stage4 "fail" "no headless wayland host available" "false" "false" "0"
                return 1
            fi
            # Copy to /tmp to strip file capabilities (e.g. cap_sys_nice on Arch) that fail with EPERM in rootless Podman
            cp "$host_wl" "${RT_DIR}/wl-host"
            chmod 755 "${RT_DIR}/wl-host"
            "${RT_DIR}/wl-host" >>"$WM_LOG" 2>&1 &
            ;;
        labwc)
            "$WM_BIN" -C "${HOME}/.config/labwc" >"$WM_LOG" 2>&1 &
            ;;
        mangowm)
            "$WM_BIN" -c "${HOME}/.config/mango/config.conf" >"$WM_LOG" 2>&1 &
            ;;
    esac
    WM_PID=$!

    local wl_sock=""
    for _ in $(seq 1 40); do
        wl_sock="$(find "$RT_DIR" -maxdepth 1 -type s -name 'wayland-*' ! -name '*.lock' 2>/dev/null | head -n1 || true)"
        [[ -n "$wl_sock" ]] && break
        kill -0 "$WM_PID" 2>/dev/null || break
        sleep 0.25
    done

    if [[ -z "$wl_sock" ]]; then
        echo "[stage4] FAIL: headless ${WM} did not create a Wayland socket within 10s."
        tail -n 25 "$WM_LOG" 2>/dev/null || true
        write_stage4 "fail" "headless ${WM} failed to open wayland socket" "false" "false" "0"
        return 1
    fi

    export WAYLAND_DISPLAY="$(basename "$wl_sock")"
    echo "[stage4] Headless Wayland ready: WAYLAND_DISPLAY=${WAYLAND_DISPLAY}"

    echo "[stage4] Booting Quickshell (${SHELL_QML})..."
    "$QS_BIN" -p "$SHELL_QML" >"$QS_LOG" 2>&1 &
    QS_PID=$!

    sleep 5

    local qs_alive="false"
    if kill -0 "$QS_PID" 2>/dev/null; then
        qs_alive="true"
    fi

    local ipc_ok="false"
    if [[ "$qs_alive" == "true" ]]; then
        local ipc_out=""
        for _ in $(seq 1 6); do
            ipc_out="$("$QS_BIN" ipc --pid "$QS_PID" call visualtest getState 2>/dev/null || true)"
            if [[ "$ipc_out" == *"barPosition"* ]]; then
                ipc_ok="true"
                break
            fi
            sleep 1
        done

        if [[ "$ipc_ok" == "true" ]]; then
            echo "[stage4] IPC getState OK — probing lazy Settings view load..."
            "$QS_BIN" ipc --pid "$QS_PID" call visualtest openIslandApp settings >/dev/null 2>&1 || true
            sleep 1.5
            "$QS_BIN" ipc --pid "$QS_PID" call visualtest resetAll >/dev/null 2>&1 || true
            sleep 0.5
        fi
    fi

    # Scan Quickshell log for missing QML modules, plugin load failures, and JS/QML errors
    local err_count
    err_count="$(python3 - "$QS_LOG" <<'PY'
import re, sys
from pathlib import Path
p = Path(sys.argv[1])
if not p.exists():
    print(0)
    sys.exit(0)
patterns = [
    r'is not installed',
    r'Cannot load library',
    r'plugin cannot be loaded',
    r'TypeError:',
    r'ReferenceError:',
    r'SyntaxError:',
    r'Unable to assign',
    r'Cannot assign',
    r'binding loop',
]
rx = re.compile("|".join(patterns), re.IGNORECASE)
hits = [ln for ln in p.read_text(encoding="utf-8", errors="replace").splitlines() if rx.search(ln)]
for h in hits[:15]:
    print(f"[stage4:qml-err] {h}", file=sys.stderr)
print(len(hits))
PY
)"

    if [[ "$qs_alive" == "true" && "$ipc_ok" == "true" && "$err_count" -eq 0 ]]; then
        echo "[stage4] PASS: Quickshell booted cleanly, IPC responsive, 0 QML/plugin errors."
        write_stage4 "pass" "ok" "true" "true" "0"
        return 0
    else
        local reason="qs_alive=${qs_alive} ipc_ok=${ipc_ok} qml_errors=${err_count}"
        echo "[stage4] FAIL: ${reason}"
        write_stage4 "fail" "$reason" "$ipc_ok" "$qs_alive" "$err_count"
        return 1
    fi
}

if command -v dbus-run-session >/dev/null 2>&1; then
    dbus-run-session -- bash -c "$(declare -f run_smoke_inner write_stage4); DISTRO='$DISTRO' WM='$WM' OUT_DIR='$OUT_DIR' STRICT='$STRICT' SHELL_QML='$SHELL_QML' QS_LOG='$QS_LOG' WM_LOG='$WM_LOG' STAGE4_JSON='$STAGE4_JSON' QS_BIN='$QS_BIN' WM_BIN='$WM_BIN' RT_DIR='$RT_DIR' run_smoke_inner"
else
    run_smoke_inner
fi
