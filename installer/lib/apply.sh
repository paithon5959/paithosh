#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
if [[ -n "${HOME:-}" ]]; then
    if [[ -d "${HOME}/.cargo/bin" && ":${PATH}:" != *":${HOME}/.cargo/bin:"* ]]; then
        export PATH="${HOME}/.cargo/bin:${PATH}"
    fi
    if [[ -d "${HOME}/.local/bin" && ":${PATH}:" != *":${HOME}/.local/bin:"* ]]; then
        export PATH="${HOME}/.local/bin:${PATH}"
    fi
fi
TARGET_USER="${SUDO_USER:-$(id -nu "${PKEXEC_UID:-$(id -u)}" 2>/dev/null || id -un)}"
# shellcheck source=./audit.sh
source "$SCRIPT_DIR/audit.sh"

BACKUP_HYPR="false"
SYNC_HYPR="false"
INSTALL_PKGS=""
UPDATE_STREAM="main"
THEME_PRESET="OLED Pure"
BAR_POSITION="top"
AUTOSTART="true"
SETUP_PORTALS="true"
INSTALL_SDDM="true"
INSTALL_PAISHO="true"
INSTALL_MODULES=""
SUDO_STDIN="false"
DRY_RUN="false"
PACKAGES_ONLY="false"
DEFER_RELEASE_CHECKOUT="false"
SKIP_SYS_INSTALL="false"
[[ "${PAITHOSH_SKIP_SYS_INSTALL:-0}" == "1" ]] && SKIP_SYS_INSTALL="true"

require_arg() {
    if [[ "$1" -lt 2 ]]; then
        echo "[paithosh] Missing value for option '$2'" >&2
        exit 2
    fi
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --backup-hypr) require_arg $# "$1"; BACKUP_HYPR="$2"; shift 2 ;;
        --sync-hypr) require_arg $# "$1"; SYNC_HYPR="$2"; shift 2 ;;
        --packages) require_arg $# "$1"; INSTALL_PKGS="$2"; shift 2 ;;
        --update-stream) require_arg $# "$1"; UPDATE_STREAM="$2"; shift 2 ;;
        --theme) require_arg $# "$1"; THEME_PRESET="$2"; shift 2 ;;
        --bar-position) require_arg $# "$1"; BAR_POSITION="$2"; shift 2 ;;
        --autostart) require_arg $# "$1"; AUTOSTART="$2"; shift 2 ;;
        --setup-portals) require_arg $# "$1"; SETUP_PORTALS="$2"; shift 2 ;;
        --install-sddm) require_arg $# "$1"; INSTALL_SDDM="$2"; shift 2 ;;
        --install-paisho) require_arg $# "$1"; INSTALL_PAISHO="$2"; shift 2 ;;
        --modules) require_arg $# "$1"; INSTALL_MODULES="$2"; shift 2 ;;
        --sudo-stdin) SUDO_STDIN="true"; shift ;;
        --dry-run) DRY_RUN="true"; shift ;;
        --packages-only) PACKAGES_ONLY="true"; shift ;;
        --defer-release-checkout) DEFER_RELEASE_CHECKOUT="true"; shift ;;
        --skip-system-install) SKIP_SYS_INSTALL="true"; shift ;;
        *) echo "[paithosh] Unknown option: $1" >&2; exit 2 ;;
    esac
done

BAR_POSITION="${BAR_POSITION,,}"
[[ "$BAR_POSITION" != "bottom" ]] && BAR_POSITION="top"

UPDATE_STREAM="${UPDATE_STREAM,,}"
[[ "$UPDATE_STREAM" != "release" ]] && UPDATE_STREAM="main"

SUDO_PWD=""
ASKPASS_DIR=""
cleanup() {
    unset SUDO_PWD || true
    if [[ -n "${ASKPASS_DIR:-}" && -d "${ASKPASS_DIR:-}" ]]; then
        rm -rf "$ASKPASS_DIR"
    fi
}
trap cleanup EXIT INT TERM

emit_step() {
    printf 'STEP|%s|%s\n' "$1" "$2"
}

run_cmd() {
    if [[ "$DRY_RUN" == "true" ]]; then
        echo "[dry-run] $*"
        sleep 0.15
    else
        "$@"
    fi
}

run_privileged() {
    if [[ "$DRY_RUN" == "true" ]]; then
        run_cmd sudo "$@"
        return 0
    fi
    if [[ "$EUID" -eq 0 ]]; then
        "$@"
    elif [[ "$SUDO_STDIN" == "true" ]]; then
        sudo -S -k -p "" "$@" <<<"$SUDO_PWD"
    elif [[ -t 0 ]]; then
        sudo "$@"
    elif sudo -n true 2>/dev/null; then
        sudo -n "$@"
    elif command -v pkexec >/dev/null 2>&1 && has_active_polkit_agent; then
        pkexec "$@"
    else
        echo "[paithosh] Privilege escalation requires a TTY, active Polkit agent, or --sudo-stdin." >&2
        return 1
    fi
}

run_aur_helper() {
    local helper="$1"
    shift
    if [[ "$DRY_RUN" == "true" ]]; then
        run_cmd "$helper" "$@"
        return 0
    fi
    if [[ "$EUID" -eq 0 ]]; then
        echo "[paithosh] AUR helper ($helper) cannot run as root." >&2
        return 1
    fi
    if [[ "$SUDO_STDIN" == "true" ]]; then
        if [[ -z "$ASKPASS_DIR" ]]; then
            ASKPASS_DIR="$(mktemp -d)"
            chmod 700 "$ASKPASS_DIR"
            printf '%s\n' "$SUDO_PWD" > "$ASKPASS_DIR/pw"
            chmod 600 "$ASKPASS_DIR/pw"
            cat > "$ASKPASS_DIR/askpass.sh" <<'EOF'
#!/usr/bin/env sh
cat "$(dirname "$0")/pw"
EOF
            chmod 700 "$ASKPASS_DIR/askpass.sh"
        fi
        SUDO_ASKPASS="$ASKPASS_DIR/askpass.sh" "$helper" --sudoloop --sudoflags "-A" "$@"
    elif [[ -t 0 ]] || sudo -n true 2>/dev/null; then
        "$helper" --sudoloop "$@"
    else
        echo "[paithosh] AUR helper ($helper) requires a TTY or --sudo-stdin." >&2
        return 1
    fi
}

IFS='|' read -r DISTRO_ID FAMILY PKG_MGR PRETTY_NAME <<<"$(detect_distro)"
echo "[paithosh] Distro: $PRETTY_NAME ($FAMILY / $PKG_MGR)"

# Sanitize & deduplicate selected packages (handles comma or space separated tokens without globbing)
declare -a PKG_LIST=()
declare -A _SEEN_PKG=()
declare -a _RAW_PKGS=()
set -f
IFS=', ' read -r -a _RAW_PKGS <<< "$INSTALL_PKGS"
set +f
for raw_tok in ${_RAW_PKGS[@]+"${_RAW_PKGS[@]}"}; do
    [[ -z "$raw_tok" ]] && continue
    if [[ "$raw_tok" =~ ^[a-zA-Z0-9][a-zA-Z0-9._+-]*$ ]]; then
        if [[ -z "${_SEEN_PKG[$raw_tok]:-}" ]]; then
            _SEEN_PKG["$raw_tok"]=1
            PKG_LIST+=("$raw_tok")
        fi
    else
        echo "[paithosh] Warning: ignoring invalid package token '$raw_tok'" >&2
    fi
done

NEEDS_PRIV="false"
if [[ ${#PKG_LIST[@]} -gt 0 ]]; then
    NEEDS_PRIV="true"
elif [[ "$PACKAGES_ONLY" != "true" && "$SKIP_SYS_INSTALL" != "true" ]]; then
    if [[ "$INSTALL_PAISHO" == "true" || "$INSTALL_SDDM" == "true" || -d "${REPO_ROOT}/backend" ]]; then
        NEEDS_PRIV="true"
    fi
fi

if [[ "$SUDO_STDIN" == "true" ]]; then
    IFS= read -r SUDO_PWD || true
    if [[ "$NEEDS_PRIV" == "true" && "$DRY_RUN" != "true" && "$EUID" -ne 0 ]]; then
        if ! printf '%s\n' "$SUDO_PWD" | sudo -S -k -v -p "" >/dev/null 2>&1; then
            echo "[paithosh] Incorrect sudo password." >&2
            exit 42
        fi
    fi
fi

CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"

# 1. Backup existing ~/.config/hypr if requested
if [[ "$PACKAGES_ONLY" != "true" ]]; then
    emit_step "1/9" "Checking Hyprland configuration backup..."
    HYPR_DIR="${CONFIG_HOME}/hypr"
    DID_BACKUP="false"
    HYPR_HAS_CONTENT="false"
    if [[ -L "$HYPR_DIR" ]]; then
        HYPR_HAS_CONTENT="true"
    elif [[ -d "$HYPR_DIR" ]] && [[ -n "$(find -L "$HYPR_DIR" -maxdepth 3 -type f -print -quit 2>/dev/null)" ]]; then
        HYPR_HAS_CONTENT="true"
    elif [[ -e "$HYPR_DIR" && ! -d "$HYPR_DIR" ]]; then
        HYPR_HAS_CONTENT="true"
    fi

    if [[ "$BACKUP_HYPR" == "true" && "$HYPR_HAS_CONTENT" == "true" ]]; then
        TS="$(date +%Y%m%d_%H%M%S)"
        BACKUP_BASE="${CONFIG_HOME}/hypr.bak.${TS}"
        BACKUP_PATH="$BACKUP_BASE"
        BKP_IDX=1
        while [[ -e "$BACKUP_PATH" || -L "$BACKUP_PATH" ]]; do
            BACKUP_PATH="${BACKUP_BASE}.${BKP_IDX}"
            BKP_IDX=$((BKP_IDX + 1))
        done
        echo "[paithosh] Backing up $HYPR_DIR -> $BACKUP_PATH"
        run_cmd cp -a "$HYPR_DIR" "$BACKUP_PATH"
        DID_BACKUP="true"
    fi
fi

# 2. Install selected missing packages using distro-appropriate package manager
emit_step "2/9" "Installing selected system packages..."

install_opentabletdriver_release() {
    local fam="$1" mgr="$2"
    if [[ "$DRY_RUN" == "true" ]]; then
        echo "[dry-run] Fetch latest OpenTabletDriver release from GitHub Releases and install via $mgr"
        echo "[dry-run] Enable user service opentabletdriver.service"
        return 0
    fi
    local tmp_dir pkg_file
    tmp_dir="$(mktemp -d /tmp/paithosh-otd.XXXXXX)"
    chmod 755 "$tmp_dir"
    if ! pkg_file="$(python3 - "$fam" "$tmp_dir" <<'PY'
import json, os, platform, sys, urllib.request

fam, out_dir = sys.argv[1], sys.argv[2]
arch = platform.machine().lower()
is_arm = arch in ("aarch64", "arm64")

req = urllib.request.Request(
    "https://api.github.com/repos/OpenTabletDriver/OpenTabletDriver/releases/latest",
    headers={"Accept": "application/vnd.github+json", "User-Agent": "paithosh-installer"},
)
with urllib.request.urlopen(req, timeout=20) as resp:
    rel = json.loads(resp.read().decode("utf-8"))

assets = rel.get("assets") or []
want_ext = ".rpm" if fam == "fedora" else ".deb"
picked = None
for a in assets:
    name = str(a.get("name") or "")
    low = name.lower()
    if not low.endswith(want_ext):
        continue
    if is_arm and ("arm64" in low or "aarch64" in low):
        picked = a
        break
    if (not is_arm) and ("x86_64" in low or "x64" in low or "amd64" in low):
        picked = a
        break

if not picked:
    print(f"[paithosh] No matching OpenTabletDriver {want_ext} release asset found for {arch}.", file=sys.stderr)
    sys.exit(1)

dl_url = picked["browser_download_url"]
dest = os.path.join(out_dir, picked["name"])
dl_req = urllib.request.Request(dl_url, headers={"User-Agent": "paithosh-installer"})
with urllib.request.urlopen(dl_req, timeout=60) as dl_resp, open(dest, "wb") as out_f:
    while True:
        chunk = dl_resp.read(65536)
        if not chunk:
            break
        out_f.write(chunk)
print(dest)
PY
    )"; then
        rm -rf "$tmp_dir"
        return 1
    fi

    echo "[paithosh] Installing OpenTabletDriver package: $(basename "$pkg_file")"
    if [[ "$fam" == "fedora" ]]; then
        run_privileged "$mgr" install -y "$pkg_file"
    elif [[ "$fam" == "debian" ]]; then
        run_privileged env DEBIAN_FRONTEND=noninteractive apt-get install -y "$pkg_file"
    fi
    rm -rf "$tmp_dir"
}

enable_opentabletdriver_service() {
    [[ "$DRY_RUN" == "true" ]] && return 0
    if [[ "$EUID" -ne 0 ]]; then
        if command -v systemctl >/dev/null 2>&1; then
            systemctl --user daemon-reload >/dev/null 2>&1 || true
            systemctl --user enable --now opentabletdriver.service >/dev/null 2>&1 || true
        fi
    else
        local target_uid="${PKEXEC_UID:-${SUDO_UID:-}}"
        if [[ -n "$target_uid" ]] && command -v systemctl >/dev/null 2>&1; then
            local target_user bus_addr
            target_user="$(id -nu "$target_uid" 2>/dev/null || true)"
            bus_addr="/run/user/${target_uid}/bus"
            if [[ -n "$target_user" && -S "$bus_addr" ]]; then
                su -s /bin/sh "$target_user" -c "XDG_RUNTIME_DIR='/run/user/${target_uid}' DBUS_SESSION_BUS_ADDRESS='unix:path=${bus_addr}' systemctl --user daemon-reload && XDG_RUNTIME_DIR='/run/user/${target_uid}' DBUS_SESSION_BUS_ADDRESS='unix:path=${bus_addr}' systemctl --user enable --now opentabletdriver.service" >/dev/null 2>&1 || true
            fi
        fi
    fi
}

if [[ ${#PKG_LIST[@]} -gt 0 ]]; then
    echo "[paithosh] Installing packages (${#PKG_LIST[@]}): ${PKG_LIST[*]}"
    declare -a ORIG_PKG_LIST=("${PKG_LIST[@]}")
    INSTALL_OTD="false"
    declare -a FILTERED_PKGS=()
    for pkg in "${PKG_LIST[@]}"; do
        if [[ "$pkg" == "opentabletdriver" && ( "$FAMILY" == "fedora" || "$FAMILY" == "debian" ) ]]; then
            INSTALL_OTD="true"
        else
            [[ "$pkg" == "opentabletdriver" ]] && INSTALL_OTD="true"
            FILTERED_PKGS+=("$pkg")
        fi
    done
    PKG_LIST=(${FILTERED_PKGS[@]+"${FILTERED_PKGS[@]}"})

    NEED_FEDORA_COPR="false"
    if [[ "$FAMILY" == "fedora" && ${#PKG_LIST[@]} -gt 0 ]] && ! fedora_hypr_copr_enabled; then
        for pkg in "${PKG_LIST[@]}"; do
            case "$pkg" in
                quickshell|hyprland|hyprland-guiutils|hyprcursor|hyprlock|hyprpolkitagent|xdg-desktop-portal-hyprland)
                    NEED_FEDORA_COPR="true"
                    break
                    ;;
            esac
        done
    fi

    INSTALL_MGR="$PKG_MGR"
    if [[ "$EUID" -eq 0 && ( "$INSTALL_MGR" == "paru" || "$INSTALL_MGR" == "yay" ) ]]; then
        if [[ "$DRY_RUN" != "true" && ${#PKG_LIST[@]} -gt 0 ]]; then
            if ! compgen -G "/var/lib/pacman/sync/*.db" >/dev/null 2>&1; then
                pacman -Syu --noconfirm >/dev/null 2>&1 || true
            fi
            declare -a _AUR_ONLY=()
            for pkg in "${PKG_LIST[@]}"; do
                if ! pacman -Si "$pkg" >/dev/null 2>&1; then
                    _AUR_ONLY+=("$pkg")
                fi
            done
            if [[ ${#_AUR_ONLY[@]} -gt 0 ]]; then
                echo "[paithosh] AUR package(s) cannot be built as root: ${_AUR_ONLY[*]}. Re-run as a normal user." >&2
                exit 1
            fi
        fi
        INSTALL_MGR="pacman"
    fi

    if [[ ${#PKG_LIST[@]} -gt 0 ]]; then
        case "$INSTALL_MGR" in
            pacman)
                for pkg in "${PKG_LIST[@]}"; do
                    if [[ "$pkg" == "opentabletdriver" && "$DRY_RUN" != "true" ]] && ! pacman -Si opentabletdriver >/dev/null 2>&1; then
                        echo "[paithosh] OpenTabletDriver requires an AUR helper (paru or yay) on Arch Linux." >&2
                        exit 1
                    fi
                done
                if ! compgen -G "/var/lib/pacman/sync/*.db" >/dev/null 2>&1; then
                    run_privileged pacman -Syu --needed --noconfirm "${PKG_LIST[@]}"
                else
                    if ! run_privileged pacman -S --needed --noconfirm "${PKG_LIST[@]}"; then
                        echo "[paithosh] Retrying pacman with full system sync (-Syu)..."
                        run_privileged pacman -Syu --needed --noconfirm "${PKG_LIST[@]}"
                    fi
                fi
                ;;
            paru|yay)
                declare -a AUR_EXTRA_FLAGS=()
                if [[ ! -t 0 ]]; then
                    if [[ "$INSTALL_MGR" == "paru" ]]; then
                        AUR_EXTRA_FLAGS+=(--skipreview)
                    else
                        AUR_EXTRA_FLAGS+=(--answerdiff None --answerclean None)
                    fi
                fi
                if ! compgen -G "/var/lib/pacman/sync/*.db" >/dev/null 2>&1; then
                    run_aur_helper "$INSTALL_MGR" -Syu --needed --noconfirm ${AUR_EXTRA_FLAGS[@]+"${AUR_EXTRA_FLAGS[@]}"} "${PKG_LIST[@]}"
                else
                    if ! run_aur_helper "$INSTALL_MGR" -S --needed --noconfirm ${AUR_EXTRA_FLAGS[@]+"${AUR_EXTRA_FLAGS[@]}"} "${PKG_LIST[@]}"; then
                        echo "[paithosh] Retrying $INSTALL_MGR with full system sync (-Syu)..."
                        run_aur_helper "$INSTALL_MGR" -Syu --needed --noconfirm ${AUR_EXTRA_FLAGS[@]+"${AUR_EXTRA_FLAGS[@]}"} "${PKG_LIST[@]}"
                    fi
                fi
                ;;
            dnf|dnf5)
                if [[ "$NEED_FEDORA_COPR" == "true" ]]; then
                    echo "[paithosh] Enabling Fedora COPR lionheartp/Hyprland..."
                    run_privileged sh -c 'mgr="$1"; shift; "$mgr" copr enable -y lionheartp/Hyprland && exec "$mgr" install -y -- "$@"' _ "$PKG_MGR" "${PKG_LIST[@]}"
                else
                    run_privileged "$PKG_MGR" install -y -- "${PKG_LIST[@]}"
                fi
                ;;
            apt)
                run_privileged env DEBIAN_FRONTEND=noninteractive sh -c 'apt-get update && exec apt-get install -y -- "$@"' _ "${PKG_LIST[@]}"
                ;;
            *)
                echo "[paithosh] Unsupported package manager '$PKG_MGR' — cannot install: ${PKG_LIST[*]}" >&2
                exit 1
                ;;
        esac
    fi

    if [[ "$INSTALL_OTD" == "true" ]]; then
        if [[ "$FAMILY" == "fedora" || "$FAMILY" == "debian" ]]; then
            install_opentabletdriver_release "$FAMILY" "$PKG_MGR"
        fi
        enable_opentabletdriver_service
    fi

    if [[ "$DRY_RUN" == "true" ]]; then
        echo "[dry-run] Verify installed packages: ${ORIG_PKG_LIST[*]}"
    else
        verify_installed_packages "${ORIG_PKG_LIST[@]}"
    fi
else
    echo "[paithosh] No packages selected for installation."
fi

if [[ "$PACKAGES_ONLY" == "true" ]]; then
    echo "[paithosh] Required packages step complete."
    exit 0
fi

# 3. Create Paithosh directories & initial settings
emit_step "3/9" "Writing Paithosh settings & directories..."
PAITHOSH_DIR="${CONFIG_HOME}/paithosh"
SHOTS_DIR="${HOME}/Pictures/Screenshots"
LATEST_RELEASE_TAG=""
run_cmd mkdir -p "$PAITHOSH_DIR" "$SHOTS_DIR"

SETTINGS_FILE="${PAITHOSH_DIR}/settings.json"
PKG_SETTINGS_FILE="${PAITHOSH_DIR}/package-settings.json"
if [[ "$DRY_RUN" == "true" ]]; then
    echo "[dry-run] Write $SETTINGS_FILE (theme=$THEME_PRESET, barPosition=$BAR_POSITION)"
    echo "[dry-run] Write $PKG_SETTINGS_FILE (shellUpdateStream=$UPDATE_STREAM)"
    if [[ "$UPDATE_STREAM" == "release" ]]; then
        echo "[dry-run] Switch $REPO_ROOT to latest release tag"
    fi
else
    python3 - "$SETTINGS_FILE" "$THEME_PRESET" "$BAR_POSITION" "$PKG_SETTINGS_FILE" "$UPDATE_STREAM" <<'PY'
import json, os, sys
path, theme, pos, pkg_path, update_stream = sys.argv[1:6]
surface_map = {
    "OLED Pure": "OLED Pure",
    "Nord Frost": "Adaptive",
    "Mica Monochrome": "Mica Dark",
    "Mica Dark": "Mica Dark",
    "Adaptive": "Adaptive",
    "Catppuccin Mocha": "Adaptive",
}
data = {}
if os.path.exists(path):
    try:
        with open(path, "r", encoding="utf-8") as f:
            loaded = json.load(f)
            if isinstance(loaded, dict):
                data = loaded
    except Exception:
        data = {}
data["themePreset"] = theme
data["barPosition"] = pos
if theme in surface_map:
    data["globalSurfaceTheme"] = surface_map[theme]
with open(path, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
print(f"[paithosh] Saved {path}")

pkg_data = {}
if os.path.exists(pkg_path):
    try:
        with open(pkg_path, "r", encoding="utf-8") as f:
            loaded = json.load(f)
            if isinstance(loaded, dict):
                pkg_data = loaded
    except Exception:
        pkg_data = {}
pkg_data["shellUpdateStream"] = "release" if update_stream == "release" else "main"
with open(pkg_path, "w", encoding="utf-8") as f:
    json.dump(pkg_data, f, indent=2)
    f.write("\n")
print(f"[paithosh] Saved {pkg_path} (shellUpdateStream={pkg_data['shellUpdateStream']})")
PY
    if [[ "$UPDATE_STREAM" == "release" ]] && git -C "$REPO_ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        remote="$(git -C "$REPO_ROOT" remote 2>/dev/null | head -n1 || true)"
        remote="${remote:-origin}"
        if [[ "$(git -C "$REPO_ROOT" rev-parse --is-shallow-repository 2>/dev/null || echo false)" == "true" ]]; then
            GIT_TERMINAL_PROMPT=0 timeout 45 git -C "$REPO_ROOT" fetch --unshallow --tags --force --quiet "$remote" 2>/dev/null || true
        else
            GIT_TERMINAL_PROMPT=0 timeout 30 git -C "$REPO_ROOT" fetch --tags --force --quiet "$remote" 2>/dev/null || true
        fi
        LATEST_RELEASE_TAG="$(git -C "$REPO_ROOT" tag -l 'v*' --sort=-v:refname 2>/dev/null | head -n1 || true)"
        [[ -z "$LATEST_RELEASE_TAG" ]] && LATEST_RELEASE_TAG="$(git -C "$REPO_ROOT" tag -l --sort=-v:refname 2>/dev/null | head -n1 || true)"
        if [[ "$DEFER_RELEASE_CHECKOUT" == "true" && -n "$LATEST_RELEASE_TAG" ]]; then
            echo "[paithosh] Release tag $LATEST_RELEASE_TAG ready — checkout deferred until installer finishes."
        fi
    fi
fi

{
# In CLI/non-deferred release mode, check out the release tag BEFORE building binaries and syncing Hyprland config
if [[ "$DRY_RUN" != "true" && "$UPDATE_STREAM" == "release" && "$DEFER_RELEASE_CHECKOUT" != "true" && -n "${LATEST_RELEASE_TAG:-}" ]]; then
    if [[ -z "$(git -C "$REPO_ROOT" status --porcelain 2>/dev/null || echo dirty)" ]] && git -C "$REPO_ROOT" checkout --detach --quiet "$LATEST_RELEASE_TAG" 2>/dev/null; then
        echo "[paithosh] Checked out release tag $LATEST_RELEASE_TAG"
    else
        echo "[paithosh] Resetting local changes to check out release tag $LATEST_RELEASE_TAG..."
        git -C "$REPO_ROOT" clean -ffd --quiet -e backend/target -e paisho/target -e paisho/compositor/target -e installer/gui/target 2>/dev/null || true
        git -C "$REPO_ROOT" reset --hard --quiet 2>/dev/null || true
        if git -C "$REPO_ROOT" checkout --force --detach --quiet "$LATEST_RELEASE_TAG" \
            && git -C "$REPO_ROOT" reset --hard --quiet "$LATEST_RELEASE_TAG" \
            && git -C "$REPO_ROOT" clean -ffd --quiet -e backend/target -e paisho/target -e paisho/compositor/target -e installer/gui/target 2>/dev/null; then
            echo "[paithosh] Checked out release tag $LATEST_RELEASE_TAG"
        else
            echo "[paithosh] Warning: could not check out release tag $LATEST_RELEASE_TAG" >&2
        fi
    fi
fi

# 4. Build mandatory paithosh core Rust backend before sync-hypr / theme-sync / SDDM sync
emit_step "4/9" "Building Paithosh core backend..."
if [[ -f "${REPO_ROOT}/backend/Cargo.toml" ]]; then
    LOCAL_BIN="${HOME}/.local/bin"
    PAITHOSH_BIN="${REPO_ROOT}/backend/target/release/paithosh"
    if [[ "$DRY_RUN" == "true" ]]; then
        echo "[dry-run] Build paithosh backend (cargo build --release --locked --manifest-path ${REPO_ROOT}/backend/Cargo.toml)"
        echo "[dry-run] Symlink ${LOCAL_BIN}/paithosh -> ${PAITHOSH_BIN}"
    elif [[ -f "${SCRIPT_DIR}/build-native.sh" ]]; then
        echo "[paithosh] Building paithosh core backend..."
        b_rc=0
        bash "${SCRIPT_DIR}/build-native.sh" --repo-root "$REPO_ROOT" --target paithosh --stage-range 32:52 || b_rc=$?
        if [[ "$b_rc" -eq 10 ]]; then
            echo "[paithosh] ERROR: cargo is required to build the paithosh core backend. Install cargo/rust and re-run." >&2
            exit 1
        elif [[ "$b_rc" -ne 0 ]]; then
            echo "[paithosh] ERROR: Failed to build required paithosh core backend." >&2
            exit 1
        fi
    elif command -v cargo >/dev/null 2>&1; then
        echo "[paithosh] Building paithosh core backend..."
        if cargo build --release --locked --manifest-path "${REPO_ROOT}/backend/Cargo.toml"; then
            mkdir -p "$LOCAL_BIN"
            chmod +x "$PAITHOSH_BIN"
            ln -sf "$PAITHOSH_BIN" "${LOCAL_BIN}/paithosh"
            echo "[paithosh] Installed ${LOCAL_BIN}/paithosh"
        else
            echo "[paithosh] ERROR: Failed to build required paithosh core backend." >&2
            exit 1
        fi
    else
        echo "[paithosh] ERROR: cargo is required to build the paithosh core backend. Install cargo/rust and re-run." >&2
        exit 1
    fi
fi

# 5. Sync default Hyprland Lua configuration if requested
emit_step "5/9" "Syncing default Hyprland configuration & theme..."
if [[ "$SYNC_HYPR" == "true" ]]; then
    SYNC_ARGS=(--repo-root "$REPO_ROOT" --mode replace --no-reload)
    [[ "$DRY_RUN" == "true" ]] && SYNC_ARGS+=(--dry-run)
    if [[ "$DID_BACKUP" == "true" || "$BACKUP_HYPR" != "true" ]]; then
        SYNC_ARGS+=(--no-backup)
    fi
    bash "$SCRIPT_DIR/sync-hypr.sh" "${SYNC_ARGS[@]}"
else
    echo "[paithosh] Skipping default Hyprland config sync (keeping existing config)."
fi

if [[ "$DRY_RUN" != "true" ]] && command -v hyprcursor-util >/dev/null 2>&1 && [[ -f "${REPO_ROOT}/shell/scripts/paithosh-cursor-gen.py" ]]; then
    python3 "${REPO_ROOT}/shell/scripts/paithosh-cursor-gen.py" apply --style sharp --size 24 --color-mode auto --no-live >/dev/null 2>&1 || true
fi

if [[ "$DRY_RUN" != "true" ]] && [[ -x "${REPO_ROOT}/backend/target/release/paithosh" ]]; then
    "${REPO_ROOT}/backend/target/release/paithosh" theme-sync --preset "$THEME_PRESET" --no-live >/dev/null 2>&1 || true
fi

# 6. Hyprland autostart integration & XDG Desktop Portals
emit_step "6/9" "Configuring Hyprland autostart & XDG Portals..."
AUTOSTART_LUA="${HYPR_DIR}/config/autostart.lua"
HYPR_LUA="${HYPR_DIR}/hyprland.lua"
HYPR_CONF="${HYPR_DIR}/hyprland.conf"

has_paithosh_launch() {
    local f="$1"
    [[ -f "$f" ]] || return 1
    local active
    active="$(grep -Ev '^[[:space:]]*(--|#)' "$f" || true)"
    if grep -Eq 'qs[[:space:]]+-p[[:space:]]+.*(paithosh/shell|shell/shell\.qml|paithosh\.root)' <<<"$active"; then
        return 0
    fi
    if grep -Eq 'qs[[:space:]]+-p' <<<"$active" && grep -Fq "${REPO_ROOT}/shell" <<<"$active"; then
        return 0
    fi
    return 1
}

disable_lua_autostart() {
    local f="$1"
    [[ -f "$f" ]] || return 0
    python3 - "$f" <<'PY'
import re, sys
path = sys.argv[1]
txt = open(path, "r", encoding="utf-8").read()
out_lines = []
changed = False
for line in txt.splitlines(keepends=True):
    if not line.lstrip().startswith("--") and re.search(r'hl\.exec_cmd\(.*qs\s+-p', line):
        indent = line[:len(line) - len(line.lstrip())]
        out_lines.append(indent + "-- " + line.lstrip())
        changed = True
    else:
        out_lines.append(line)
if changed:
    with open(path, "w", encoding="utf-8") as f:
        f.write("".join(out_lines))
PY
}

if [[ "$AUTOSTART" == "true" ]]; then
    _sq="'"
    if [[ "$REPO_ROOT" == *[[:space:]"$_sq"\"\\]* ]]; then
        escaped_shell_arg="${_sq}${REPO_ROOT//"$_sq"/"$_sq\\$_sq$_sq"}/shell${_sq}"
        SHELL_CMD="QS_NO_RELOAD_POPUP=1 qs -p ${escaped_shell_arg}"
    else
        SHELL_CMD="QS_NO_RELOAD_POPUP=1 qs -p ${REPO_ROOT}/shell"
    fi

    if [[ "$DRY_RUN" == "true" && "$SYNC_HYPR" == "true" ]]; then
        echo "[dry-run] Hyprland Lua autostart already provided by synced config/autostart.lua"
    elif [[ -f "$AUTOSTART_LUA" ]]; then
        if has_paithosh_launch "$AUTOSTART_LUA"; then
            echo "[paithosh] Autostart already present in $AUTOSTART_LUA"
        elif [[ "$DRY_RUN" == "true" ]]; then
            echo "[dry-run] Ensure hl.exec_cmd(\"$SHELL_CMD\") in $AUTOSTART_LUA"
        else
            python3 - "$AUTOSTART_LUA" "$SHELL_CMD" <<'PY'
import re, sys
path, cmd = sys.argv[1:3]
txt = open(path, "r", encoding="utf-8").read()
out_lines = []
uncommented = False
for ln in txt.splitlines(keepends=True):
    m_c = re.match(r'^([ \t]*)--[ \t]*(hl\.exec_cmd\(.*qs\s+-p.*)$', ln)
    if not uncommented and m_c:
        out_lines.append(m_c.group(1) + m_c.group(2) + ("\n" if ln.endswith("\n") else ""))
        uncommented = True
    else:
        out_lines.append(ln)
if uncommented:
    new_txt = "".join(out_lines)
else:
    lua_cmd = cmd.replace("\\", "\\\\").replace('"', '\\"')
    line = f'    hl.exec_cmd("{lua_cmd}")'
    hm = re.search(r'hl\.on\(\s*["\']hyprland\.start["\']', txt)
    m = re.search(r'(?m)^([ \t]*)end\)', txt[hm.end():]) if hm else None
    if hm and m:
        idx = hm.end() + m.start()
        new_txt = txt[:idx] + line + "\n" + txt[idx:]
    else:
        sep = "" if (not txt or txt.endswith("\n")) else "\n"
        new_txt = txt + f'{sep}\n-- Paithosh Shell\nhl.on("hyprland.start", function()\n{line}\nend)\n'
with open(path, "w", encoding="utf-8") as f:
    f.write(new_txt)
PY
            echo "[paithosh] Added autostart to $AUTOSTART_LUA"
        fi
    elif [[ -f "$HYPR_LUA" ]]; then
        if has_paithosh_launch "$HYPR_LUA"; then
            echo "[paithosh] Autostart already present in $HYPR_LUA"
        elif [[ "$DRY_RUN" == "true" ]]; then
            echo "[dry-run] Ensure hl.exec_cmd(\"$SHELL_CMD\") in $HYPR_LUA"
        else
            python3 - "$HYPR_LUA" "$SHELL_CMD" <<'PY'
import sys
path, cmd = sys.argv[1:3]
txt = open(path, "r", encoding="utf-8").read()
lua_cmd = cmd.replace("\\", "\\\\").replace('"', '\\"')
sep = "" if (not txt or txt.endswith("\n")) else "\n"
with open(path, "w", encoding="utf-8") as f:
    f.write(txt + f'{sep}\n-- Paithosh Shell\nhl.on("hyprland.start", function()\n    hl.exec_cmd("{lua_cmd}")\nend)\n')
PY
            echo "[paithosh] Added autostart to $HYPR_LUA"
        fi
    else
        EXEC_LINE="exec-once = ${SHELL_CMD}"
        if [[ "$DRY_RUN" == "true" ]]; then
            echo "[dry-run] Ensure '$EXEC_LINE' in $HYPR_CONF"
        else
            mkdir -p "$HYPR_DIR"
            touch "$HYPR_CONF"
            if ! has_paithosh_launch "$HYPR_CONF"; then
                printf '\n# Paithosh Shell\n%s\n' "$EXEC_LINE" >> "$HYPR_CONF"
                echo "[paithosh] Added autostart to $HYPR_CONF"
            else
                echo "[paithosh] Autostart already present in $HYPR_CONF"
            fi
        fi
    fi
elif [[ "$SYNC_HYPR" == "true" ]]; then
    if [[ "$DRY_RUN" == "true" ]]; then
        echo "[dry-run] Would disable qs -p autostart in $AUTOSTART_LUA"
    elif [[ -f "$AUTOSTART_LUA" ]]; then
        disable_lua_autostart "$AUTOSTART_LUA"
        echo "[paithosh] Disabled autostart in $AUTOSTART_LUA as requested."
    fi
fi

# 6b. XDG Desktop Portals (Screen Share picker + FileChooser & AppChooser D-Bus service)
if [[ "$SETUP_PORTALS" == "true" ]]; then
    echo "[paithosh] Registering XDG Desktop Portals..."
    LOCAL_BIN="${HOME}/.local/bin"
    DBUS_DIR="${HOME}/.local/share/dbus-1/services"
    PORTALS_DIR="${HOME}/.local/share/xdg-desktop-portal/portals"
    XDP_CFG_DIR="${CONFIG_HOME}/xdg-desktop-portal"
    PORTALS_CONF="${XDP_CFG_DIR}/hyprland-portals.conf"

    if [[ "$DRY_RUN" == "true" ]]; then
        echo "[dry-run] Symlink ${LOCAL_BIN}/hyprland-share-picker -> ${REPO_ROOT}/shell/scripts/xdph-share-picker.sh"
        echo "[dry-run] Write ${DBUS_DIR}/org.freedesktop.impl.portal.desktop.paithosh.service"
        echo "[dry-run] Write ${PORTALS_DIR}/paithosh.portal"
        echo "[dry-run] Ensure FileChooser=paithosh & AppChooser=paithosh in ${PORTALS_CONF}"
    else
        mkdir -p "$LOCAL_BIN" "$DBUS_DIR" "$PORTALS_DIR" "$XDP_CFG_DIR"
        ln -sf "${REPO_ROOT}/shell/scripts/xdph-share-picker.sh" "${LOCAL_BIN}/hyprland-share-picker"

        cat > "${DBUS_DIR}/org.freedesktop.impl.portal.desktop.paithosh.service" <<EOF
[D-BUS Service]
Name=org.freedesktop.impl.portal.desktop.paithosh
Exec=${REPO_ROOT}/shell/scripts/paithosh-file-portal.py
EOF

        cat > "${PORTALS_DIR}/paithosh.portal" <<'EOF'
[portal]
DBusName=org.freedesktop.impl.portal.desktop.paithosh
Interfaces=org.freedesktop.impl.portal.FileChooser;org.freedesktop.impl.portal.AppChooser;
UseIn=Hyprland;hyprland
EOF

        python3 - "$PORTALS_CONF" <<'PY'
import os, re, sys

conf_path = sys.argv[1]
target_ifaces = (
    "org.freedesktop.impl.portal.FileChooser",
    "org.freedesktop.impl.portal.AppChooser",
)
target_lines = [f"{iface}=paithosh\n" for iface in target_ifaces]

if not os.path.exists(conf_path):
    with open(conf_path, "w", encoding="utf-8") as f:
        f.write("[preferred]\ndefault=hyprland;gtk\n" + "".join(target_lines))
    sys.exit(0)

with open(conf_path, "r", encoding="utf-8") as f:
    lines = f.readlines()

pref_start = None
pref_end = len(lines)
for idx, ln in enumerate(lines):
    s = ln.strip()
    if pref_start is None:
        if re.match(r'^\[preferred\]\s*(#.*)?$', s, re.IGNORECASE):
            pref_start = idx
    elif s.startswith("[") and "]" in s:
        pref_end = idx
        break

if pref_start is None:
    if lines and not lines[-1].endswith("\n"):
        lines[-1] += "\n"
    if lines and lines[-1].strip() != "":
        lines.append("\n")
    lines.extend(["[preferred]\n", "default=hyprland;gtk\n"] + target_lines)
else:
    for iface, target_line in zip(target_ifaces, target_lines):
        pattern = re.compile(rf'^\s*{re.escape(iface)}\s*=')
        replaced = False
        for idx in range(pref_start + 1, pref_end):
            if pattern.match(lines[idx]):
                lines[idx] = target_line
                replaced = True
                break
        if not replaced:
            insert_at = pref_end
            while insert_at > pref_start + 1 and lines[insert_at - 1].strip() == "":
                insert_at -= 1
            if insert_at > 0 and not lines[insert_at - 1].endswith("\n"):
                lines[insert_at - 1] += "\n"
            lines.insert(insert_at, target_line)
            pref_end += 1

with open(conf_path, "w", encoding="utf-8") as f:
    f.writelines(lines)
PY
        echo "[paithosh] XDG Desktop Portals configured."
    fi
fi

# 7. Build paisho supervisor + Blackspace compositor (system install batched in Step 8)
emit_step "7/9" "Building Paisho supervisor & Blackspace compositor..."
PAISHO_BIN="${REPO_ROOT}/paisho/target/release/paisho"
PAISHO_COMP_BIN="${REPO_ROOT}/paisho/compositor/target/release/paisho-compositor"
if [[ "$INSTALL_PAISHO" == "true" && -f "${REPO_ROOT}/paisho/Cargo.toml" ]]; then
    LOCAL_BIN="${HOME}/.local/bin"
    if [[ "$DRY_RUN" == "true" ]]; then
        echo "[dry-run] Build paisho & paisho-compositor"
        echo "[dry-run] Symlink ${LOCAL_BIN}/paisho -> ${PAISHO_BIN} and ${LOCAL_BIN}/paisho-compositor -> ${PAISHO_COMP_BIN}"
    elif [[ -f "${SCRIPT_DIR}/build-native.sh" ]]; then
        echo "[paithosh] Building paisho supervisor & Blackspace compositor..."
        if ! bash "${SCRIPT_DIR}/build-native.sh" --repo-root "$REPO_ROOT" --target paisho --stage-range 62:88; then
            echo "[paithosh] Warning: paisho build failed (continuing without paisho binary)." >&2
        fi
    elif command -v cargo >/dev/null 2>&1; then
        echo "[paithosh] Building paisho supervisor..."
        if cargo build --release --locked --manifest-path "${REPO_ROOT}/paisho/Cargo.toml"; then
            mkdir -p "$LOCAL_BIN"
            chmod +x "$PAISHO_BIN"
            ln -sf "$PAISHO_BIN" "${LOCAL_BIN}/paisho"
            echo "[paithosh] Installed ${LOCAL_BIN}/paisho"
        else
            echo "[paithosh] Warning: paisho build failed (continuing without paisho binary)." >&2
        fi
    else
        echo "[paithosh] Note: cargo not found; skipping paisho build."
    fi
fi

# 8. Batched system-wide install: /usr/local/bin/{paisho,paisho-compositor,paithosh}, paisho.desktop & SDDM theme
emit_step "8/9" "Installing system binaries & SDDM login theme..."
PAITHOSH_BIN="${REPO_ROOT}/backend/target/release/paithosh"
if [[ "$SKIP_SYS_INSTALL" == "true" ]]; then
    echo "[paithosh] Skipping system-wide binary & SDDM installation (--skip-system-install)."
else
    do_paisho=0; do_comp=0; do_desktop=0; do_sys_paithosh=0; do_sddm=0
    if [[ "$INSTALL_PAISHO" == "true" && -f "${REPO_ROOT}/paisho/Cargo.toml" ]]; then
        [[ "$DRY_RUN" == "true" || -x "$PAISHO_BIN" ]] && do_paisho=1
        if [[ -f "${REPO_ROOT}/paisho/compositor/Cargo.toml" ]] && [[ "$DRY_RUN" == "true" || -x "$PAISHO_COMP_BIN" ]]; then
            do_comp=1
        fi
        [[ -f "${REPO_ROOT}/paisho/paisho.desktop" ]] && do_desktop=1
    fi
    if [[ -f "${REPO_ROOT}/backend/Cargo.toml" ]] && [[ "$DRY_RUN" == "true" || -x "$PAITHOSH_BIN" ]]; then
        do_sys_paithosh=1
    fi
    if [[ "$INSTALL_SDDM" == "true" && -d "${REPO_ROOT}/sddm/paithosh" ]] && (command -v sddm >/dev/null 2>&1 || [[ -d /usr/share/sddm/themes ]]); then
        do_sddm=1
    fi

    if [[ "$DRY_RUN" == "true" ]]; then
        [[ "$do_paisho" -eq 1 || "$do_comp" -eq 1 ]] && echo "[dry-run] Install /usr/local/bin/{paisho,paisho-compositor} and /usr/share/wayland-sessions/paisho.desktop (if privileged)"
        [[ "$do_sys_paithosh" -eq 1 ]] && echo "[dry-run] Symlink /usr/local/bin/paithosh -> ${PAITHOSH_BIN} (if privileged)"
        [[ "$do_sddm" -eq 1 ]] && echo "[dry-run] Install Whitespace SDDM theme -> /usr/share/sddm/themes/paithosh & /etc/sddm.conf.d/paithosh.conf"
    elif [[ "$do_paisho" -eq 1 || "$do_comp" -eq 1 || "$do_desktop" -eq 1 || "$do_sys_paithosh" -eq 1 || "$do_sddm" -eq 1 ]]; then
        SYS_INSTALL_SCRIPT='
set -eu
do_paisho="$1"; pbin="$2"
do_comp="$3"; cbin="$4"
do_desktop="$5"; desktop_src="$6"
do_sys_paithosh="$7"; bbin="$8"
do_sddm="$9"; sddm_src="${10}"; target_user="${11}"

if [ "$do_paisho" = "1" ] && [ -x "$pbin" ]; then
    rm -f /usr/local/bin/paisho
    install -Dm755 "$pbin" /usr/local/bin/paisho
    if command -v restorecon >/dev/null 2>&1; then restorecon /usr/local/bin/paisho || true; fi
fi
if [ "$do_comp" = "1" ] && [ -x "$cbin" ]; then
    rm -f /usr/local/bin/paisho-compositor
    install -Dm755 "$cbin" /usr/local/bin/paisho-compositor
    if command -v restorecon >/dev/null 2>&1; then restorecon /usr/local/bin/paisho-compositor || true; fi
fi
if [ "$do_desktop" = "1" ] && [ -f "$desktop_src" ]; then
    install -Dm644 "$desktop_src" /usr/share/wayland-sessions/paisho.desktop
fi
if [ "$do_sys_paithosh" = "1" ] && [ -x "$bbin" ]; then
    mkdir -p /usr/local/bin
    ln -sfn "$bbin" /usr/local/bin/paithosh
fi
if [ "$do_sddm" = "1" ] && [ -d "$sddm_src" ]; then
    rm -rf /usr/share/sddm/themes/paithosh
    cp -r "$sddm_src" /usr/share/sddm/themes/paithosh
    rm -f /usr/share/sddm/themes/paithosh/PreviewHarness.qml
    chmod -R a+rX /usr/share/sddm/themes/paithosh
    [ -e /usr/share/sddm/themes/paithosh/theme.conf ] && chown "${target_user}:" /usr/share/sddm/themes/paithosh/theme.conf || true
    [ -e /usr/share/sddm/themes/paithosh/assets ] && chown -R "${target_user}:" /usr/share/sddm/themes/paithosh/assets || true
    if command -v restorecon >/dev/null 2>&1; then restorecon -RF /usr/share/sddm/themes/paithosh || true; fi
    mkdir -p /etc/sddm.conf.d
    printf "[Theme]\nCurrent=paithosh\n" > /etc/sddm.conf.d/paithosh.conf
fi
'
        if run_privileged sh -c "$SYS_INSTALL_SCRIPT" _ \
            "$do_paisho" "$PAISHO_BIN" \
            "$do_comp" "$PAISHO_COMP_BIN" \
            "$do_desktop" "${REPO_ROOT}/paisho/paisho.desktop" \
            "$do_sys_paithosh" "$PAITHOSH_BIN" \
            "$do_sddm" "${REPO_ROOT}/sddm/paithosh" "$TARGET_USER"; then
            if [[ "$do_sddm" -eq 1 ]]; then
                if [[ -x "$PAITHOSH_BIN" ]]; then
                    "$PAITHOSH_BIN" sync-sddm || true
                fi
                echo "[paithosh] Installed Whitespace SDDM theme (/usr/share/sddm/themes/paithosh)."
            fi
        else
            echo "[paithosh] Warning: system-wide binary/SDDM installation failed (continuing)." >&2
        fi
    fi
fi

# 9. Install selected Paithosh ecosystem modules (modules/*/module.json)
emit_step "9/9" "Installing selected Paithosh ecosystem modules..."
if [[ -n "$INSTALL_MODULES" ]]; then
    MOD_TARGET_ROOT="${PAITHOSH_MODULES_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/paithosh-modules}"
    IFS=',' read -ra MOD_LIST <<< "$INSTALL_MODULES"
    for mod_id in "${MOD_LIST[@]}"; do
        mod_id="${mod_id// /}"
        [[ -z "$mod_id" ]] && continue
        MOD_SRC="${REPO_ROOT}/modules/${mod_id}"
        if [[ ! -f "${MOD_SRC}/module.json" ]]; then
            echo "[paithosh] Skipping unknown module: ${mod_id}"
            continue
        fi
        MOD_DST="${MOD_TARGET_ROOT}/${mod_id}"
        SRC_REAL="$(readlink -f "$MOD_SRC" 2>/dev/null || echo "$MOD_SRC")"
        DST_REAL="$(readlink -f "$MOD_DST" 2>/dev/null || echo "$MOD_DST")"
        if [[ "$SRC_REAL" == "$DST_REAL" ]]; then
            echo "[paithosh] Warning: refusing to overwrite source module directory ${MOD_SRC}." >&2
            continue
        fi
        if [[ "$DRY_RUN" == "true" ]]; then
            echo "[dry-run] Install ecosystem module '${mod_id}' -> ${MOD_DST}"
        else
            mkdir -p "$MOD_TARGET_ROOT"
            TMP_MOD="$(mktemp -d "${MOD_TARGET_ROOT}/.${mod_id}.tmp.XXXXXX")"
            cp -a "${MOD_SRC}/." "$TMP_MOD/"
            rm -rf "${MOD_DST:?}"
            mv "$TMP_MOD" "$MOD_DST"
            echo "[paithosh] Installed ecosystem module '${mod_id}' -> ${MOD_DST}."
        fi
    done
fi

    echo "[paithosh] Tip: Select the 'Paithosh (paisho)' session in SDDM for automatic Blackspace recovery."
    echo "[paithosh] Installation complete!"
    exit 0
}
