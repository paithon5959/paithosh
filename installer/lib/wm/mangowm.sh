#!/usr/bin/env bash
# MangoWM (wlroots + SceneFX) installer & lightweight config sync routines.

_mango_dir() {
    printf '%s/mango' "${XDG_CONFIG_HOME:-$HOME/.config}"
}

wm_backup() {
    local dir cfg_home="${XDG_CONFIG_HOME:-$HOME/.config}"
    dir="$(_mango_dir)"
    DID_BACKUP="false"
    if [[ "${BACKUP_HYPR:-false}" == "true" && ( -d "$dir" || -L "$dir" ) ]]; then
        local ts backup_base backup_path idx=1
        ts="$(date +%Y%m%d_%H%M%S)"
        backup_base="${cfg_home}/mango.bak.${ts}"
        backup_path="$backup_base"
        while [[ -e "$backup_path" || -L "$backup_path" ]]; do
            backup_path="${backup_base}.${idx}"
            idx=$((idx + 1))
        done
        echo "[paithosh] Backing up $dir -> $backup_path"
        run_cmd cp -a "$dir" "$backup_path"
        DID_BACKUP="true"
    fi
}

wm_sync() {
    local mode="${1:-replace}"
    local src="${REPO_ROOT}/defaults/mango"
    local dst
    dst="$(_mango_dir)"

    if [[ "$mode" == "status" ]]; then
        if [[ ! -f "$dst/.paithosh-manifest" ]]; then
            printf '{"state":"missing","modified":[]}\n'
        else
            printf '{"state":"synced","modified":[]}\n'
        fi
        return 0
    fi

    if [[ "$mode" == "replace" && "${SYNC_HYPR:-true}" != "true" ]]; then
        echo "[paithosh] Skipping default MangoWM config sync (keeping existing config)."
        return 0
    fi

    if [[ "$mode" == "update" && ! -f "$dst/.paithosh-manifest" ]]; then
        return 0
    fi

    if [[ "${DRY_RUN:-false}" == "true" ]]; then
        echo "[dry-run] Sync $src -> $dst (mode=$mode)"
        return 0
    fi

    mkdir -p "$dst"
    sed "s|@PAITHOSH_ROOT@|${REPO_ROOT}|g" "$src/paithosh.conf" > "$dst/paithosh.conf"
    if [[ "$mode" == "replace" || ! -f "$dst/config.conf" ]]; then
        cp -f "$src/config.conf" "$dst/config.conf"
    elif ! grep -q "paithosh.conf" "$dst/config.conf"; then
        printf '\nsource=~/.config/mango/paithosh.conf\n' >> "$dst/config.conf"
    fi
    if [[ -f "${REPO_ROOT}/shell/scripts/paithosh-keybinds.py" ]]; then
        python3 "${REPO_ROOT}/shell/scripts/paithosh-keybinds.py" sync "${REPO_ROOT}/shell" >/dev/null 2>&1 || true
    fi
    (cd "$dst" && sha256sum paithosh.conf config.conf 2>/dev/null > "$dst/.paithosh-manifest" || true)
    echo "[paithosh] Synced MangoWM config to $dst"
}

wm_setup_autostart() {
    local dst
    dst="$(_mango_dir)"
    local pconf="$dst/paithosh.conf"
    if [[ "${AUTOSTART:-true}" == "true" ]]; then
        if [[ "${DRY_RUN:-false}" == "true" ]]; then
            echo "[dry-run] Ensure Paithosh shell launch in $pconf"
            return 0
        fi
        mkdir -p "$dst"
        if [[ ! -f "$pconf" ]]; then
            sed "s|@PAITHOSH_ROOT@|${REPO_ROOT}|g" "${REPO_ROOT}/defaults/mango/paithosh.conf" > "$pconf"
        elif ! grep -q "qs -p" "$pconf"; then
            printf '\nexec-once=sh -c '\''[ "${PAISHO_MANAGED:-0}" != "1" ] && QS_NO_RELOAD_POPUP=1 qs -p "%s/shell"'\''\n' "$REPO_ROOT" >> "$pconf"
        fi
    fi
}

wm_setup_portals() {
    local config_home="${XDG_CONFIG_HOME:-$HOME/.config}"
    local xdp_cfg_dir="${config_home}/xdg-desktop-portal"
    local wlr_cfg_dir="${config_home}/xdg-desktop-portal-wlr"

    if [[ "${DRY_RUN:-false}" == "true" ]]; then
        echo "[dry-run] Configure ${xdp_cfg_dir}/{mango,wlroots}-portals.conf & ${wlr_cfg_dir}/config"
        return 0
    fi

    mkdir -p "$xdp_cfg_dir" "$wlr_cfg_dir"
    _update_portals_conf "${xdp_cfg_dir}/mango-portals.conf" "wlr;gtk"
    _update_portals_conf "${xdp_cfg_dir}/wlroots-portals.conf" "wlr;gtk"
    cat > "${wlr_cfg_dir}/config" <<EOF
[screencast]
chooser_type=dmenu
chooser_cmd=${REPO_ROOT}/shell/scripts/wlr-share-picker.sh
EOF
}

wm_build_from_source() {
    if command -v mango >/dev/null 2>&1; then
        echo "[paithosh] mango binary already present; skipping source build."
        return 0
    fi
    if [[ "${DRY_RUN:-false}" == "true" ]]; then
        echo "[dry-run] Would clone & build mangowm from source via meson/ninja"
        return 0
    fi
    if ! command -v meson >/dev/null 2>&1 || ! command -v ninja >/dev/null 2>&1; then
        echo "[paithosh] Missing meson/ninja to build mangowm from source." >&2
        return 1
    fi
    local tmp_dir
    tmp_dir="$(mktemp -d /tmp/paithosh-mango-build.XXXXXX)"
    echo "[paithosh] Building MangoWM from source in $tmp_dir..."
    git clone --depth 1 https://github.com/DreamMaoMao/mango.git "$tmp_dir/mango"
    meson setup --prefix=/usr --buildtype=release "$tmp_dir/mango/build" "$tmp_dir/mango"
    ninja -C "$tmp_dir/mango/build"
    run_privileged ninja -C "$tmp_dir/mango/build" install
    rm -rf "$tmp_dir"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    set -euo pipefail
    SUB="${1:-}"
    shift || true
    MODE="update"
    REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --repo-root) REPO_ROOT="${2:-$REPO_ROOT}"; shift 2 ;;
            --mode) MODE="${2:-update}"; shift 2 ;;
            replace|update|status) MODE="$1"; shift ;;
            *) shift ;;
        esac
    done
    case "$SUB" in
        sync) SYNC_HYPR="true"; wm_sync "$MODE" ;;
        *) echo "Usage: $0 sync [replace|update|status] [--repo-root PATH]" >&2; exit 2 ;;
    esac
fi
