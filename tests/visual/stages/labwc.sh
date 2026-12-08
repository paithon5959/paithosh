#!/usr/bin/env bash
# Nested Labwc visual test stage driver (sourced by tests/visual/run.sh)

stage_check_deps() {
    for bin in labwc qs python3; do
        if ! command -v "$bin" >/dev/null 2>&1; then
            echo "[vtest] Missing required binary for labwc stage: $bin" >&2
            exit 1
        fi
    done
}

stage_prepare_config() {
    mkdir -p "$SANDBOX/labwc"
    if [[ -d "$REPO_ROOT/defaults/labwc" ]]; then
        cp -r "$REPO_ROOT/defaults/labwc/"* "$SANDBOX/labwc/"
    fi

    cat > "$SANDBOX/labwc/autostart" <<SH
#!/usr/bin/env bash
printf "NESTED_WAYLAND_DISPLAY=%s\nNESTED_HYPR_SIG=\nNESTED_COMPOSITOR=labwc\n" "\$WAYLAND_DISPLAY" > "${SANDBOX}/ready.env"
(
    HOME="${SANDBOX}/home" \
    XDG_CONFIG_HOME="${SANDBOX}/home/.config" \
    XDG_DATA_HOME="${SANDBOX}/home/.local/share" \
    XDG_CACHE_HOME="${SANDBOX}/home/.cache" \
    PAISHO_REPO_ROOT="${REPO_ROOT}" \
    PAITHOSH_BIN="${PAITHOSH_BIN}" \
    PAISHO_COMPOSITOR=labwc \
    XDG_CURRENT_DESKTOP="labwc:wlroots" \
    XDG_SESSION_DESKTOP=labwc \
    PAITHOSH_VISUAL_TEST=1 \
    QS_NO_RELOAD_POPUP=1 \
    exec qs -p "${REPO_ROOT}/shell"
) > "${SANDBOX}/shell.log" 2>&1 &
echo \$! > "${SANDBOX}/shell.pid"
SH
    chmod +x "$SANDBOX/labwc/autostart"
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
    echo "[vtest] Starting isolated nested Labwc (${STAGE_SIZE}, backend=${backend})..."
    STAGE_LOG="$SANDBOX/labwc.log"
    STAGE_XDG_CURRENT_DESKTOP="labwc:wlroots"
    WLR_BACKENDS="$backend" labwc -C "$SANDBOX/labwc" -s "$SANDBOX/labwc/autostart" > "$STAGE_LOG" 2>&1 &
    STAGE_PID=$!
}
