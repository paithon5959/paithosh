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

SELECTED_WM="hyprland"
BUILD_MANGO_SOURCE="false"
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
        --wm) require_arg $# "$1"; SELECTED_WM="$2"; shift 2 ;;
        --build-mango-source) require_arg $# "$1"; BUILD_MANGO_SOURCE="$2"; shift 2 ;;
        --backup-hypr|--backup-wm) require_arg $# "$1"; BACKUP_HYPR="$2"; shift 2 ;;
        --sync-hypr|--sync-wm) require_arg $# "$1"; SYNC_HYPR="$2"; shift 2 ;;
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

SELECTED_WM="${SELECTED_WM,,}"
[[ "$SELECTED_WM" != "mangowm" ]] && SELECTED_WM="hyprland"

UPDATE_STREAM="${UPDATE_STREAM,,}"
[[ "$UPDATE_STREAM" != "release" ]] && UPDATE_STREAM="main"

# Shared helper used by installer/lib/wm/*.sh
_update_portals_conf() {
    local conf_path="$1"
    local default_val="$2"
    python3 - "$conf_path" "$default_val" <<'PY'
import os, re, sys
conf_path, default_val = sys.argv[1], sys.argv[2]
target_ifaces = (
    "org.freedesktop.impl.portal.FileChooser",
    "org.freedesktop.impl.portal.AppChooser",
)
target_lines = [f"{iface}=paithosh\n" for iface in target_ifaces]
if not os.path.exists(conf_path):
    with open(conf_path, "w", encoding="utf-8") as f:
        f.write(f"[preferred]\ndefault={default_val}\n" + "".join(target_lines))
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
    lines.extend(["[preferred]\n", f"default={default_val}\n"] + target_lines)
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
}

# shellcheck source=./wm/hyprland.sh
source "${SCRIPT_DIR}/wm/${SELECTED_WM}.sh"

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

# 1. Backup existing WM configuration if requested
DID_BACKUP="false"
if [[ "$PACKAGES_ONLY" != "true" ]]; then
    emit_step "1/9" "Checking ${SELECTED_WM} configuration backup..."
    wm_backup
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
    printf '%s\n' "$REPO_ROOT" > "${PAITHOSH_DIR}/repo.path"
    printf '{\n  "compositor": "%s",\n  "version": 1\n}\n' "$SELECTED_WM" > "${PAITHOSH_DIR}/session.json"
    echo "[paithosh] Saved ${PAITHOSH_DIR}/session.json (compositor=${SELECTED_WM})"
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
    APPLY_MANIFEST_TMP=""
    APPLY_MANIFEST_COMMIT=""
    if git -C "$REPO_ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        remote="$(git -C "$REPO_ROOT" remote 2>/dev/null | head -n1 || true)"
        remote="${remote:-origin}"
        if [[ -f "${SCRIPT_DIR}/native-release.py" ]]; then
            APPLY_MANIFEST_TMP="$(mktemp /tmp/paithosh-apply-manifest.XXXXXX.json)"
            m_out="$(python3 "${SCRIPT_DIR}/native-release.py" manifest --repo "$REPO_ROOT" --stream "$UPDATE_STREAM" --remote "$remote" --out "$APPLY_MANIFEST_TMP" --kv 2>/dev/null)" || { rm -f "$APPLY_MANIFEST_TMP"; APPLY_MANIFEST_TMP=""; m_out=""; }
            if [[ -n "$m_out" ]]; then
                while IFS='=' read -r mk mv; do
                    case "$mk" in
                        MANIFEST_COMMIT) APPLY_MANIFEST_COMMIT="$mv" ;;
                        MANIFEST_TAG) [[ "$UPDATE_STREAM" == "release" ]] && LATEST_RELEASE_TAG="$mv" ;;
                    esac
                done <<< "$m_out"
            fi
        fi
        if [[ "$UPDATE_STREAM" == "release" ]]; then
            if [[ "$(git -C "$REPO_ROOT" rev-parse --is-shallow-repository 2>/dev/null || echo false)" == "true" ]]; then
                GIT_TERMINAL_PROMPT=0 timeout 45 git -C "$REPO_ROOT" fetch --unshallow --tags --force --quiet "$remote" 2>/dev/null || true
            else
                GIT_TERMINAL_PROMPT=0 timeout 30 git -C "$REPO_ROOT" fetch --tags --force --quiet "$remote" 2>/dev/null || true
            fi
            if [[ -z "${LATEST_RELEASE_TAG:-}" ]]; then
                LATEST_RELEASE_TAG="$(git -C "$REPO_ROOT" tag -l '[0-9][0-9][0-9][0-9].[0-9][0-9].[0-9][0-9]*' --sort=-v:refname 2>/dev/null | head -n1 || true)"
                [[ -z "$LATEST_RELEASE_TAG" ]] && LATEST_RELEASE_TAG="$(git -C "$REPO_ROOT" tag -l 'v*' --sort=-v:refname 2>/dev/null | head -n1 || true)"
                [[ -z "$LATEST_RELEASE_TAG" ]] && LATEST_RELEASE_TAG="$(git -C "$REPO_ROOT" tag -l --sort=-v:refname 2>/dev/null | head -n1 || true)"
            fi
            if [[ "$DEFER_RELEASE_CHECKOUT" == "true" && -n "$LATEST_RELEASE_TAG" ]]; then
                echo "[paithosh] Release tag $LATEST_RELEASE_TAG ready — checkout deferred until installer finishes."
            fi
        elif [[ -n "$APPLY_MANIFEST_COMMIT" && "$DEFER_RELEASE_CHECKOUT" != "true" ]]; then
            if git -C "$REPO_ROOT" rev-parse --verify "${APPLY_MANIFEST_COMMIT}^{commit}" >/dev/null 2>&1 \
                && [[ -z "$(git -C "$REPO_ROOT" status --porcelain 2>/dev/null || echo dirty)" ]]; then
                cur_b="$(git -C "$REPO_ROOT" symbolic-ref --short HEAD 2>/dev/null || echo master)"
                git -C "$REPO_ROOT" checkout --force -B "$cur_b" "$APPLY_MANIFEST_COMMIT" --quiet 2>/dev/null || true
                echo "[paithosh] Aligned main checkout to published build ${APPLY_MANIFEST_COMMIT:0:7}"
            fi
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

# 4. Install prebuilt (or fallback-built) paithosh core backend before sync-hypr / theme-sync / SDDM sync
emit_step "4/9" "Installing Paithosh core backend..."
if [[ -f "${REPO_ROOT}/backend/Cargo.toml" ]]; then
    LOCAL_BIN="${HOME}/.local/bin"
    PAITHOSH_BIN="${REPO_ROOT}/backend/target/release/paithosh"
    if [[ "$DRY_RUN" == "true" ]]; then
        echo "[dry-run] Download prebuilt paithosh backend (or build locally if cargo is present)"
        echo "[dry-run] Symlink ${LOCAL_BIN}/paithosh -> ${PAITHOSH_BIN}"
    elif [[ -f "${SCRIPT_DIR}/build-native.sh" ]]; then
        echo "[paithosh] Installing paithosh core backend..."
        b_rc=0
        b_args=(--repo-root "$REPO_ROOT" --target paithosh --stream "$UPDATE_STREAM" --stage-range 32:52)
        [[ -n "${APPLY_MANIFEST_TMP:-}" && -f "${APPLY_MANIFEST_TMP:-}" ]] && b_args+=(--manifest-file "$APPLY_MANIFEST_TMP")
        bash "${SCRIPT_DIR}/build-native.sh" "${b_args[@]}" || b_rc=$?
        if [[ "$b_rc" -ne 0 ]]; then
            echo "[paithosh] ERROR: Failed to install required paithosh core backend." >&2
            [[ -n "${APPLY_MANIFEST_TMP:-}" ]] && rm -f "$APPLY_MANIFEST_TMP"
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
        echo "[paithosh] ERROR: Failed to obtain paithosh core backend." >&2
        exit 1
    fi
fi

# 5. Sync default WM configuration if requested
emit_step "5/9" "Syncing default ${SELECTED_WM} configuration & theme..."
if [[ "$SELECTED_WM" == "mangowm" && "$BUILD_MANGO_SOURCE" == "true" ]]; then
    wm_build_from_source
fi
wm_sync replace

if [[ "$DRY_RUN" != "true" ]] && [[ -f "${REPO_ROOT}/shell/scripts/paithosh-cursor-gen.py" ]]; then
    if [[ "$SELECTED_WM" != "hyprland" ]] || command -v hyprcursor-util >/dev/null 2>&1; then
        python3 "${REPO_ROOT}/shell/scripts/paithosh-cursor-gen.py" apply --wm "$SELECTED_WM" --style sharp --size 24 --color-mode auto --no-live >/dev/null 2>&1 || true
    fi
fi

if [[ "$DRY_RUN" != "true" ]] && [[ -x "${REPO_ROOT}/backend/target/release/paithosh" ]]; then
    "${REPO_ROOT}/backend/target/release/paithosh" __internal theme-sync --preset "$THEME_PRESET" --no-live >/dev/null 2>&1 || true
fi

# 6. WM autostart integration & XDG Desktop Portals
emit_step "6/9" "Configuring ${SELECTED_WM} autostart & XDG Portals..."
wm_setup_autostart

# 6b. XDG Desktop Portals (Screen Share picker + FileChooser & AppChooser D-Bus service)
if [[ "$SETUP_PORTALS" == "true" ]]; then
    echo "[paithosh] Registering XDG Desktop Portals..."
    DBUS_DIR="${HOME}/.local/share/dbus-1/services"
    PORTALS_DIR="${HOME}/.local/share/xdg-desktop-portal/portals"
    if [[ "$DRY_RUN" == "true" ]]; then
        echo "[dry-run] Write ${DBUS_DIR}/org.freedesktop.impl.portal.desktop.paithosh.service"
        echo "[dry-run] Write ${DBUS_DIR}/org.freedesktop.FileManager1.service"
        echo "[dry-run] Write ${DBUS_DIR}/org.kde.kuiserver.service"
        echo "[dry-run] Write ${DBUS_DIR}/org.kde.JobViewServer.service"
        echo "[dry-run] Write ${PORTALS_DIR}/paithosh.portal"
    else
        mkdir -p "$DBUS_DIR" "$PORTALS_DIR"
        for bus_name in \
            org.freedesktop.impl.portal.desktop.paithosh \
            org.freedesktop.FileManager1 \
            org.kde.kuiserver \
            org.kde.JobViewServer; do
            cat > "${DBUS_DIR}/${bus_name}.service" <<EOF
[D-BUS Service]
Name=${bus_name}
Exec=${REPO_ROOT}/shell/scripts/paithosh-file-portal.py
EOF
        done

        cat > "${PORTALS_DIR}/paithosh.portal" <<'EOF'
[portal]
DBusName=org.freedesktop.impl.portal.desktop.paithosh
Interfaces=org.freedesktop.impl.portal.FileChooser;org.freedesktop.impl.portal.AppChooser;
UseIn=Hyprland;hyprland;wlroots;mango
EOF
    fi
    wm_setup_portals
    echo "[paithosh] XDG Desktop Portals configured."
fi

# 6c. Register paithosh:// URI scheme handler & Paithosh Files (inode/directory)
APPS_DIR="${HOME}/.local/share/applications"
URL_DESKTOP="${APPS_DIR}/paithosh-url.desktop"
FILES_DESKTOP="${APPS_DIR}/paithosh-files.desktop"
if [[ "$DRY_RUN" == "true" ]]; then
    echo "[dry-run] Write ${URL_DESKTOP} and register x-scheme-handler/paithosh"
    echo "[dry-run] Write ${FILES_DESKTOP} and register inode/directory"
else
    mkdir -p "$APPS_DIR"
    cat > "$URL_DESKTOP" <<'EOF'
[Desktop Entry]
Type=Application
Name=Paithosh URL Handler
Exec=paithosh __internal open-url %u
NoDisplay=true
MimeType=x-scheme-handler/paithosh;
EOF
    cat > "$FILES_DESKTOP" <<'EOF'
[Desktop Entry]
Type=Application
Name=Paithosh Files
Comment=Open folders in Paithosh Files
Exec=paithosh file %U
Icon=system-file-manager
NoDisplay=true
MimeType=inode/directory;
EOF
    if command -v xdg-mime >/dev/null 2>&1; then
        xdg-mime default paithosh-url.desktop x-scheme-handler/paithosh || true
        xdg-mime default paithosh-files.desktop inode/directory || true
    fi
    command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$APPS_DIR" >/dev/null 2>&1 || true
fi

# 7. Install prebuilt (or fallback-built) paisho supervisor + Blackspace compositor (system install batched in Step 8)
emit_step "7/9" "Installing Paisho supervisor & Blackspace compositor..."
PAISHO_BIN="${REPO_ROOT}/paisho/target/release/paisho"
PAISHO_COMP_BIN="${REPO_ROOT}/paisho/compositor/target/release/paisho-compositor"
if [[ "$INSTALL_PAISHO" == "true" && -f "${REPO_ROOT}/paisho/Cargo.toml" ]]; then
    LOCAL_BIN="${HOME}/.local/bin"
    if [[ "$DRY_RUN" == "true" ]]; then
        echo "[dry-run] Download prebuilt paisho & paisho-compositor (or build locally if cargo is present)"
        echo "[dry-run] Symlink ${LOCAL_BIN}/paisho -> ${PAISHO_BIN} and ${LOCAL_BIN}/paisho-compositor -> ${PAISHO_COMP_BIN}"
    elif [[ -f "${SCRIPT_DIR}/build-native.sh" ]]; then
        echo "[paithosh] Installing paisho supervisor & Blackspace compositor..."
        p_args=(--repo-root "$REPO_ROOT" --target paisho --stream "$UPDATE_STREAM" --stage-range 62:88)
        [[ -n "${APPLY_MANIFEST_TMP:-}" && -f "${APPLY_MANIFEST_TMP:-}" ]] && p_args+=(--manifest-file "$APPLY_MANIFEST_TMP")
        if ! bash "${SCRIPT_DIR}/build-native.sh" "${p_args[@]}"; then
            echo "[paithosh] Warning: paisho install failed (continuing without paisho binary)." >&2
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
        echo "[paithosh] Note: paisho binary unavailable; skipping."
    fi
fi
[[ -n "${APPLY_MANIFEST_TMP:-}" ]] && rm -f "$APPLY_MANIFEST_TMP"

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
                    "$PAITHOSH_BIN" __internal sync-sddm || true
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
