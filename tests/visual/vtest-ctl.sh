#!/usr/bin/env bash
set -euo pipefail

# Control helper scoped strictly to the isolated nested Wayland stage & sandbox.

SANDBOX="${PVT_SANDBOX_DIR:-}"
COMPOSITOR="${PVT_COMPOSITOR:-hyprland}"
NESTED_XDG_DESKTOP="${PVT_NESTED_XDG_DESKTOP:-}"
NESTED_WAYLAND="${PVT_NESTED_WAYLAND:-}"
NESTED_HYPR="${PVT_NESTED_HYPR_SIG:-}"
SHELL_PID="${PVT_SHELL_PID:-}"
REPO_ROOT="${PVT_REPO_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
PAITHOSH_BIN="${PVT_PAITHOSH_BIN:-}"

if [[ -z "$SANDBOX" || -z "$NESTED_WAYLAND" ]]; then
    echo "[vtest-ctl] Missing PVT_* nested environment variables" >&2
    exit 1
fi

if [[ "$COMPOSITOR" == "hyprland" && -z "$NESTED_HYPR" ]]; then
    echo "[vtest-ctl] Missing PVT_NESTED_HYPR_SIG for hyprland stage" >&2
    exit 1
fi

nested_hyprctl() {
    [[ "$COMPOSITOR" == "hyprland" && -n "$NESTED_HYPR" ]] || return 0
    HYPRLAND_INSTANCE_SIGNATURE="$NESTED_HYPR" hyprctl "$@"
}

CMD="${1:-}"
shift || true

case "$CMD" in
    compositor-speed|hypr-speed)
        RATE="${1:-1.0}"
        if [[ "$COMPOSITOR" != "hyprland" ]]; then
            exit 0
        fi
        python3 - "$RATE" "$NESTED_HYPR" <<'PY'
import os, subprocess, sys
rate = max(0.1, min(2.5, float(sys.argv[1])))
sig = sys.argv[2]
def sp(base):
    return round(max(0.2, min(40.0, base / rate)), 2)

lua = "\n".join([
    f'hl.animation({{ leaf = "global",        enabled = true, speed = {sp(10.0)}, bezier = "default" }})',
    f'hl.animation({{ leaf = "border",        enabled = true, speed = {sp(5.0)},  bezier = "easeOutQuint" }})',
    f'hl.animation({{ leaf = "windows",       enabled = true, speed = {sp(4.5)},  spring = "paithoshSpring" }})',
    f'hl.animation({{ leaf = "windowsIn",     enabled = true, speed = {sp(4.2)},  spring = "paithoshSpring", style = "popin 87%" }})',
    f'hl.animation({{ leaf = "windowsOut",    enabled = true, speed = {sp(1.8)},  bezier = "quick", style = "popin 87%" }})',
    f'hl.animation({{ leaf = "fadeIn",        enabled = true, speed = {sp(2.0)},  bezier = "almostLinear" }})',
    f'hl.animation({{ leaf = "fadeOut",       enabled = true, speed = {sp(1.6)},  bezier = "almostLinear" }})',
    f'hl.animation({{ leaf = "fade",          enabled = true, speed = {sp(3.2)},  bezier = "quick" }})',
    f'hl.animation({{ leaf = "layers",        enabled = true, speed = {sp(4.0)},  bezier = "easeOutQuint" }})',
    f'hl.animation({{ leaf = "layersIn",      enabled = true, speed = {sp(4.2)},  bezier = "easeOutQuint", style = "fade" }})',
    f'hl.animation({{ leaf = "layersOut",     enabled = true, speed = {sp(1.8)},  bezier = "quick", style = "fade" }})',
    f'hl.animation({{ leaf = "workspaces",    enabled = true, speed = {sp(3.2)},  bezier = "easeOutQuint", style = "slidefade 15%" }})',
    f'hl.animation({{ leaf = "workspacesIn",  enabled = true, speed = {sp(3.2)},  bezier = "easeOutQuint", style = "slidefade 15%" }})',
    f'hl.animation({{ leaf = "workspacesOut", enabled = true, speed = {sp(2.6)},  bezier = "easeOutQuint", style = "slidefade 15%" }})',
])
env = os.environ.copy()
env["HYPRLAND_INSTANCE_SIGNATURE"] = sig
subprocess.run(["hyprctl", "eval", lua], env=env, check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
PY
        ;;

    wm-dispatch|hypr-dispatch)
        DISP="${1:-}"
        ARG="${2:-}"
        if [[ "$COMPOSITOR" == "hyprland" ]]; then
            case "$DISP" in
                workspace)
                    nested_hyprctl dispatch "hl.dsp.focus({ workspace = ${ARG:-1} })" >/dev/null
                    ;;
                togglefloating)
                    nested_hyprctl dispatch 'hl.dsp.window.float({ action = "toggle" })' >/dev/null
                    ;;
                setfloating)
                    nested_hyprctl dispatch 'hl.dsp.window.float({ action = "float" })' >/dev/null
                    ;;
                fullscreen)
                    nested_hyprctl dispatch 'hl.dsp.window.fullscreen({ mode = "fullscreen" })' >/dev/null
                    ;;
                centerwindow)
                    nested_hyprctl dispatch 'hl.dsp.window.center()' >/dev/null
                    ;;
                *)
                    nested_hyprctl dispatch "$DISP" >/dev/null
                    ;;
            esac
        elif [[ "$COMPOSITOR" == "mangowm" ]] && command -v mmsg >/dev/null 2>&1; then
            case "$DISP" in
                workspace)
                    WAYLAND_DISPLAY="$NESTED_WAYLAND" mmsg -t "${ARG:-1}" >/dev/null 2>&1 || true
                    ;;
                fullscreen)
                    WAYLAND_DISPLAY="$NESTED_WAYLAND" mmsg -d togglefullscreen >/dev/null 2>&1 || true
                    ;;
                togglefloating)
                    WAYLAND_DISPLAY="$NESTED_WAYLAND" mmsg -d togglefloating >/dev/null 2>&1 || true
                    ;;
            esac
            if [[ "$DISP" == "workspace" && -n "$SHELL_PID" ]]; then
                qs ipc --pid "$SHELL_PID" call visualtest switchWorkspace "${ARG:-1}" >/dev/null 2>&1 || true
            fi
        else
            case "$DISP" in
                workspace)
                    [[ -n "$SHELL_PID" ]] && qs ipc --pid "$SHELL_PID" call visualtest switchWorkspace "${ARG:-1}" >/dev/null
                    ;;
                fullscreen)
                    [[ -n "$SHELL_PID" ]] && qs ipc --pid "$SHELL_PID" call visualtest toggleActiveFullscreen >/dev/null
                    ;;
            esac
        fi
        ;;

    dummy-spawn)
        TITLE="${1:-Paithosh Test Window}"
        WS="${2:-}"
        MODE="${3:-}"
        if [[ -n "$WS" ]]; then
            if [[ "$COMPOSITOR" == "hyprland" ]]; then
                nested_hyprctl dispatch "hl.dsp.focus({ workspace = ${WS} })" >/dev/null || true
            else
                "$0" wm-dispatch workspace "$WS" >/dev/null 2>&1 || true
            fi
        fi
        (WAYLAND_DISPLAY="$NESTED_WAYLAND" \
        HYPRLAND_INSTANCE_SIGNATURE="${NESTED_HYPR:-}" \
        PAISHO_COMPOSITOR="$COMPOSITOR" \
        XDG_CURRENT_DESKTOP="${NESTED_XDG_DESKTOP:-}" \
        HOME="$SANDBOX/home" \
        XDG_CONFIG_HOME="$SANDBOX/home/.config" \
        PVT_DUMMY_TITLE="$TITLE" \
        QS_NO_RELOAD_POPUP=1 \
        exec qs -p "$SANDBOX/qs-root/dummy.qml") >/dev/null 2>&1 &
        DPID=$!
        echo "$DPID" >> "$SANDBOX/dummies.pids"
        sleep 0.35
        if [[ "$MODE" == "floating" && "$COMPOSITOR" == "hyprland" ]]; then
            nested_hyprctl dispatch 'hl.dsp.window.float({ action = "toggle" })' >/dev/null || true
        elif [[ "$MODE" == "fullscreen" ]]; then
            "$0" wm-dispatch fullscreen 0 >/dev/null 2>&1 || true
        fi
        echo "$DPID"
        ;;

    dummy-move-edge)
        EDGE="${1:-top}"
        [[ "$COMPOSITOR" == "hyprland" ]] || exit 0
        nested_hyprctl dispatch 'hl.dsp.window.float({ action = "float" })' >/dev/null 2>&1 || true
        if [[ "$EDGE" == "top" ]]; then
            nested_hyprctl dispatch 'hl.dsp.window.move({ x = 420, y = 4 })' >/dev/null 2>&1 || true
        elif [[ "$EDGE" == "bottom" ]]; then
            nested_hyprctl dispatch 'hl.dsp.window.move({ x = 420, y = 510 })' >/dev/null 2>&1 || true
        else
            nested_hyprctl dispatch 'hl.dsp.window.center()' >/dev/null 2>&1 || true
        fi
        ;;

    dummy-close-all)
        if [[ -f "$SANDBOX/dummies.pids" ]]; then
            while read -r dpid; do
                [[ -n "$dpid" ]] && kill "$dpid" 2>/dev/null || true
            done < "$SANDBOX/dummies.pids"
            : > "$SANDBOX/dummies.pids"
        fi
        ;;

    sandbox-open)
        WIDGET="${1:-animated-text-input}"
        SPID=""
        if [[ -f "$SANDBOX/sandbox.pid" ]]; then
            SPID="$(cat "$SANDBOX/sandbox.pid" 2>/dev/null || true)"
        fi
        if [[ -z "$SPID" ]] || ! kill -0 "$SPID" 2>/dev/null; then
            (WAYLAND_DISPLAY="$NESTED_WAYLAND" \
            HYPRLAND_INSTANCE_SIGNATURE="${NESTED_HYPR:-}" \
            PAISHO_COMPOSITOR="$COMPOSITOR" \
            XDG_CURRENT_DESKTOP="${NESTED_XDG_DESKTOP:-}" \
            HOME="$SANDBOX/home" \
            XDG_CONFIG_HOME="$SANDBOX/home/.config" \
            QS_NO_RELOAD_POPUP=1 \
            exec qs -p "$SANDBOX/qs-root/sandbox.qml") >"$SANDBOX/sandbox.log" 2>&1 &
            SPID=$!
            echo "$SPID" > "$SANDBOX/sandbox.pid"
            for _ in $(seq 1 60); do
                if qs ipc --pid "$SPID" show 2>/dev/null | grep -q "target sandbox"; then
                    break
                fi
                sleep 0.1
            done
        fi
        qs ipc --pid "$SPID" call sandbox selectWidget "$WIDGET" >/dev/null
        ;;

    sandbox-call)
        SPID="$(cat "$SANDBOX/sandbox.pid" 2>/dev/null || true)"
        if [[ -z "$SPID" ]] || ! kill -0 "$SPID" 2>/dev/null; then
            echo "[vtest-ctl] SandboxApp not running" >&2
            exit 1
        fi
        qs ipc --pid "$SPID" call sandbox "$@"
        ;;

    sandbox-close)
        if [[ -f "$SANDBOX/sandbox.pid" ]]; then
            SPID="$(cat "$SANDBOX/sandbox.pid" 2>/dev/null || true)"
            [[ -n "$SPID" ]] && kill "$SPID" 2>/dev/null || true
            rm -f "$SANDBOX/sandbox.pid"
        fi
        ;;

    hot-reload)
        CUR_PID="$(cat "$SANDBOX/shell.pid" 2>/dev/null || echo "$SHELL_PID")"
        if [[ -n "$CUR_PID" ]] && kill -0 "$CUR_PID" 2>/dev/null; then
            kill "$CUR_PID" 2>/dev/null || true
            for _ in $(seq 1 30); do
                kill -0 "$CUR_PID" 2>/dev/null || break
                sleep 0.05
            done
        fi
        (WAYLAND_DISPLAY="$NESTED_WAYLAND" \
        HYPRLAND_INSTANCE_SIGNATURE="${NESTED_HYPR:-}" \
        PAISHO_COMPOSITOR="$COMPOSITOR" \
        XDG_CURRENT_DESKTOP="${NESTED_XDG_DESKTOP:-}" \
        HOME="$SANDBOX/home" \
        XDG_CONFIG_HOME="$SANDBOX/home/.config" \
        XDG_DATA_HOME="$SANDBOX/home/.local/share" \
        XDG_CACHE_HOME="$SANDBOX/home/.cache" \
        PAISHO_REPO_ROOT="$REPO_ROOT" \
        PAITHOSH_BIN="$PAITHOSH_BIN" \
        PAITHOSH_VISUAL_TEST=1 \
        QS_NO_RELOAD_POPUP=1 \
        exec qs -p "$REPO_ROOT/shell") >"$SANDBOX/shell.log" 2>&1 &
        NEW_PID=$!
        echo "$NEW_PID" > "$SANDBOX/shell.pid"
        for _ in $(seq 1 80); do
            if qs ipc --pid "$NEW_PID" show 2>/dev/null | grep -q "target visualtest"; then
                echo "$NEW_PID"
                exit 0
            fi
            sleep 0.1
        done
        echo "[vtest-ctl] Hot-reload timed out" >&2
        exit 1
        ;;

    screenshot)
        mkdir -p /tmp/paithosh-vtest-captures
        OUT="/tmp/paithosh-vtest-captures/shot_$(date +%Y%m%d_%H%M%S).png"
        WAYLAND_DISPLAY="$NESTED_WAYLAND" grim "$OUT"
        echo "$OUT"
        ;;

    record-toggle)
        mkdir -p /tmp/paithosh-vtest-captures
        if [[ -f "$SANDBOX/rec.pid" ]]; then
            RPID="$(cat "$SANDBOX/rec.pid" 2>/dev/null || true)"
            if [[ -n "$RPID" ]] && kill -0 "$RPID" 2>/dev/null; then
                kill -INT "$RPID" 2>/dev/null || true
                wait "$RPID" 2>/dev/null || true
                rm -f "$SANDBOX/rec.pid"
                echo "stopped:$(cat "$SANDBOX/rec.path" 2>/dev/null || true)"
                exit 0
            fi
            rm -f "$SANDBOX/rec.pid"
        fi
        if ! command -v wf-recorder >/dev/null 2>&1; then
            echo "error:wf-recorder not installed"
            exit 1
        fi
        OUT="/tmp/paithosh-vtest-captures/rec_$(date +%Y%m%d_%H%M%S).mp4"
        WAYLAND_DISPLAY="$NESTED_WAYLAND" wf-recorder -f "$OUT" >/dev/null 2>&1 &
        echo "$!" > "$SANDBOX/rec.pid"
        echo "$OUT" > "$SANDBOX/rec.path"
        echo "recording:$OUT"
        ;;

    *)
        echo "[vtest-ctl] Unknown command: $CMD" >&2
        exit 2
        ;;
esac
