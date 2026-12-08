#!/usr/bin/env bash
# Labwc (wlroots) installer & lightweight config sync routines.

_labwc_dir() {
    printf '%s/labwc' "${XDG_CONFIG_HOME:-$HOME/.config}"
}

wm_backup() {
    local dir cfg_home="${XDG_CONFIG_HOME:-$HOME/.config}"
    dir="$(_labwc_dir)"
    DID_BACKUP="false"
    if [[ "${BACKUP_HYPR:-false}" == "true" && ( -d "$dir" || -L "$dir" ) ]]; then
        local ts backup_base backup_path idx=1
        ts="$(date +%Y%m%d_%H%M%S)"
        backup_base="${cfg_home}/labwc.bak.${ts}"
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
    local src="${REPO_ROOT}/defaults/labwc"
    local dst
    dst="$(_labwc_dir)"

    if [[ "$mode" == "status" ]]; then
        if [[ ! -f "$dst/.paithosh-manifest" ]]; then
            printf '{"state":"missing","modified":[]}\n'
        else
            printf '{"state":"synced","modified":[]}\n'
        fi
        return 0
    fi

    if [[ "$mode" == "replace" && "${SYNC_HYPR:-true}" != "true" ]]; then
        echo "[paithosh] Skipping default Labwc config sync (keeping existing config)."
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
    if [[ "$mode" == "update" && -f "$dst/rc.xml" ]]; then
        # Lightweight managed-block update: replace only <!-- PAITHOSH:BEGIN --> ... <!-- PAITHOSH:END -->
        python3 - "$src/rc.xml" "$dst/rc.xml" "$REPO_ROOT" <<'PY'
import re, sys
src_txt = open(sys.argv[1], encoding="utf-8").read().replace("@PAITHOSH_ROOT@", sys.argv[3])
dst_txt = open(sys.argv[2], encoding="utf-8").read()
pat = re.compile(r"<!-- PAITHOSH:BEGIN -->.*?<!-- PAITHOSH:END -->", re.DOTALL)
m_src = pat.search(src_txt)
if m_src and pat.search(dst_txt):
    new_dst = pat.sub(lambda _: m_src.group(0), dst_txt, count=1)
    open(sys.argv[2], "w", encoding="utf-8").write(new_dst)
PY
    else
        for f in rc.xml autostart environment themerc; do
            if [[ -f "$src/$f" ]]; then
                sed "s|@PAITHOSH_ROOT@|${REPO_ROOT}|g" "$src/$f" > "$dst/$f"
            fi
        done
        chmod +x "$dst/autostart" 2>/dev/null || true
    fi
    if [[ -f "${REPO_ROOT}/shell/scripts/paithosh-keybinds.py" ]]; then
        python3 "${REPO_ROOT}/shell/scripts/paithosh-keybinds.py" sync "${REPO_ROOT}/shell" >/dev/null 2>&1 || true
    fi
    (cd "$dst" && sha256sum rc.xml autostart environment themerc 2>/dev/null > "$dst/.paithosh-manifest" || true)
    echo "[paithosh] Synced Labwc config to $dst"
}

wm_setup_autostart() {
    local dst
    dst="$(_labwc_dir)"
    local autostart_f="$dst/autostart"
    if [[ "${AUTOSTART:-true}" == "true" ]]; then
        if [[ "${DRY_RUN:-false}" == "true" ]]; then
            echo "[dry-run] Ensure Paithosh shell launch in $autostart_f"
            return 0
        fi
        mkdir -p "$dst"
        if [[ ! -f "$autostart_f" ]]; then
            sed "s|@PAITHOSH_ROOT@|${REPO_ROOT}|g" "${REPO_ROOT}/defaults/labwc/autostart" > "$autostart_f"
            chmod +x "$autostart_f"
        elif ! grep -q "qs -p" "$autostart_f"; then
            printf '\nif [ "${PAISHO_MANAGED:-0}" != "1" ]; then\n    QS_NO_RELOAD_POPUP=1 qs -p "%s/shell" >/dev/null 2>&1 &\nfi\n' "$REPO_ROOT" >> "$autostart_f"
        fi
    fi
}

wm_setup_portals() {
    local config_home="${XDG_CONFIG_HOME:-$HOME/.config}"
    local xdp_cfg_dir="${config_home}/xdg-desktop-portal"
    local wlr_cfg_dir="${config_home}/xdg-desktop-portal-wlr"

    if [[ "${DRY_RUN:-false}" == "true" ]]; then
        echo "[dry-run] Configure ${xdp_cfg_dir}/{labwc,wlroots}-portals.conf & ${wlr_cfg_dir}/config"
        return 0
    fi

    mkdir -p "$xdp_cfg_dir" "$wlr_cfg_dir"
    _update_portals_conf "${xdp_cfg_dir}/labwc-portals.conf" "wlr;gtk"
    _update_portals_conf "${xdp_cfg_dir}/wlroots-portals.conf" "wlr;gtk"
    cat > "${wlr_cfg_dir}/config" <<EOF
[screencast]
chooser_type=dmenu
chooser_cmd=${REPO_ROOT}/shell/scripts/wlr-share-picker.sh
EOF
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
