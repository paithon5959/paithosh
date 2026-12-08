#!/usr/bin/env bash
# Nested MangoWM visual test stage driver (sourced by tests/visual/run.sh)

stage_check_deps() {
    for bin in mango qs python3; do
        if ! command -v "$bin" >/dev/null 2>&1; then
            echo "[vtest] Missing required binary for mangowm stage: $bin" >&2
            exit 1
        fi
    done
}

stage_prepare_config() {
    mkdir -p "$SANDBOX/mango"
    if [[ -d "$REPO_ROOT/defaults/mango" ]]; then
        cp -r "$REPO_ROOT/defaults/mango/"* "$SANDBOX/mango/"
    fi

    cat > "$SANDBOX/mango/start-shell.sh" <<SH
#!/usr/bin/env bash
printf "NESTED_WAYLAND_DISPLAY=%s\nNESTED_HYPR_SIG=\nNESTED_COMPOSITOR=mangowm\n" "\$WAYLAND_DISPLAY" > "${SANDBOX}/ready.env"
(
    HOME="${SANDBOX}/home" \
    XDG_CONFIG_HOME="${SANDBOX}/home/.config" \
    XDG_DATA_HOME="${SANDBOX}/home/.local/share" \
    XDG_CACHE_HOME="${SANDBOX}/home/.cache" \
    PAISHO_REPO_ROOT="${REPO_ROOT}" \
    PAITHOSH_BIN="${PAITHOSH_BIN}" \
    PAISHO_COMPOSITOR=mangowm \
    XDG_CURRENT_DESKTOP="mango:wlroots" \
    XDG_SESSION_DESKTOP=mango \
    PAITHOSH_VISUAL_TEST=1 \
    QS_NO_RELOAD_POPUP=1 \
    exec qs -p "${REPO_ROOT}/shell"
) > "${SANDBOX}/shell.log" 2>&1 &
echo \$! > "${SANDBOX}/shell.pid"
SH
    chmod +x "$SANDBOX/mango/start-shell.sh"

    cat > "$SANDBOX/mango/nested.conf" <<CONF
# Isolated MangoWM visual test stage config
source=${SANDBOX}/mango/paithosh.conf
exec-once=${SANDBOX}/mango/start-shell.sh
CONF
}

stage_launch() {
    local backend="${PVT_WLR_BACKEND:-}"
    if [[ -z "$backend" ]]; then
        if [[ -n "${WAYLAND_DISPLAY:-}" ]]; then
            backend="wayland"
        else
            backend="headless"
        fi
    fi
    echo "[vtest] Starting isolated nested MangoWM (${STAGE_SIZE}, backend=${backend})..."
    STAGE_LOG="$SANDBOX/mangowm.log"
    STAGE_XDG_CURRENT_DESKTOP="mango:wlroots"
    WLR_BACKENDS="$backend" mango -c "$SANDBOX/mango/nested.conf" > "$STAGE_LOG" 2>&1 &
    STAGE_PID=$!
}
