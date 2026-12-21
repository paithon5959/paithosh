#!/usr/bin/env bash
set -euo pipefail

# Non-destructive demo & self-test runner for the Paithosh Installer.
# Usage:
#   ./installer/test_installer.sh --check
#   ./installer/test_installer.sh [--gui|--cli] [--os arch|fedora|debian|ubuntu] [--no-hypr]

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

MODE="gui"
MOCK_OS=""
NO_HYPR="false"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --check) MODE="check"; shift ;;
        --cli) MODE="cli"; shift ;;
        --gui) MODE="gui"; shift ;;
        --os) MOCK_OS="${2:-}"; shift 2 ;;
        --no-hypr) NO_HYPR="true"; shift ;;
        *) shift ;;
    esac
done

TMP_HOME=""
cleanup() {
    if [[ -n "$TMP_HOME" ]]; then
        rm -rf "$TMP_HOME"
    fi
}
trap cleanup EXIT

run_self_checks() {
    TMP_HOME="$(mktemp -d /tmp/paithosh-installer-check.XXXXXX)"
    unset XDG_CONFIG_HOME || true

    echo "[1/8] Checking shell & Python script syntax..."
    local sh_files=(
        "$REPO_ROOT/install.sh"
        "$REPO_ROOT/installer/install_cli.sh"
        "$REPO_ROOT/installer/lib/audit.sh"
        "$REPO_ROOT/installer/lib/apply.sh"
        "$REPO_ROOT/installer/lib/build-native.sh"
        "$REPO_ROOT/installer/lib/update-shell.sh"
        "$REPO_ROOT/installer/lib/sync-hypr.sh"
        "$REPO_ROOT/installer/lib/wm/hyprland.sh"
        "$REPO_ROOT/installer/lib/wm/labwc.sh"
        "$REPO_ROOT/installer/lib/wm/mangowm.sh"
        "$REPO_ROOT/installer/test_installer.sh"
        "$REPO_ROOT/shell/scripts/xdph-share-picker.sh"
        "$REPO_ROOT/shell/scripts/wlr-share-picker.sh"
        "$REPO_ROOT/shell/scripts/screen-record.sh"
        "$REPO_ROOT/shell/scripts/paithosh-btrfs.sh"
    )
    for sf in "${sh_files[@]}"; do
        bash -n "$sf"
    done
    python3 -m py_compile "$REPO_ROOT/shell/scripts/paithosh-file-portal.py" "$REPO_ROOT/shell/scripts/test-app-chooser.py" "$REPO_ROOT/shell/scripts/paithosh-cursor-gen.py" "$REPO_ROOT/shell/scripts/test-theme-sync.py" "$REPO_ROOT/shell/scripts/wm/labwc_adapter.py" "$REPO_ROOT/shell/scripts/wm/mango_adapter.py"
    python3 "$REPO_ROOT/shell/scripts/test-app-chooser.py" >/dev/null
    python3 "$REPO_ROOT/shell/scripts/test-theme-sync.py" >/dev/null
    echo "  PASS: syntax checks clean"

    echo "[2/8] Checking audit.sh JSON across arch/fedora/debian/ubuntu/unknown & verify-pkgs..."
    for os in arch fedora debian ubuntu unknown; do
        local json_out
        json_out="$(HOME="$TMP_HOME" PAITHOSH_MOCK_OS="$os" bash "$REPO_ROOT/installer/lib/audit.sh" --json)"
        python3 - "$os" "$json_out" <<'PY'
import json, sys
os_name, raw = sys.argv[1], sys.argv[2]
d = json.loads(raw)
pkgs = {p["id"]: p for p in d["packages"]}
all_pkg_strs = [p["pkg"] for p in d["packages"]]

assert "sudoNotRequired" in d["configs"], d["configs"]

if os_name == "unknown":
    assert len(pkgs) == 0, pkgs
    assert d["distro"]["unsupportedNote"], d["distro"]
    sys.exit(0)

assert "wf-recorder" in pkgs, os_name
assert "pw-play" in pkgs, os_name
assert "hyprcursor" in pkgs and pkgs["hyprcursor"]["group"] == "core" and pkgs["hyprcursor"].get("required") is True, pkgs.get("hyprcursor")
assert "cursor-render" in pkgs and pkgs["cursor-render"]["group"] == "core" and pkgs["cursor-render"].get("required") is True, pkgs.get("cursor-render")
assert "pillow" in pkgs and pkgs["pillow"]["group"] == "core" and pkgs["pillow"].get("required") is True, pkgs.get("pillow")
assert "qt6-multimedia" in pkgs and pkgs["qt6-multimedia"]["group"] == "core" and pkgs["qt6-multimedia"].get("required") is True, pkgs.get("qt6-multimedia")
assert "qt6ct" in pkgs and pkgs["qt6ct"]["group"] == "core" and pkgs["qt6ct"].get("required") is True, pkgs.get("qt6ct")
assert "qt5ct" in pkgs and pkgs["qt5ct"]["group"] == "core" and pkgs["qt5ct"].get("required") is True, pkgs.get("qt5ct")
assert "xdg-portal-gtk" in pkgs and pkgs["xdg-portal-gtk"]["group"] == "core" and pkgs["xdg-portal-gtk"].get("required") is True, pkgs.get("xdg-portal-gtk")
assert "gsettings-proxy" in pkgs and pkgs["gsettings-proxy"]["group"] == "core" and pkgs["gsettings-proxy"].get("required") is True, pkgs.get("gsettings-proxy")
assert "cargo" in pkgs and pkgs["cargo"]["group"] == "core" and pkgs["cargo"].get("required") is True, pkgs.get("cargo")
assert "cc" in pkgs and pkgs["cc"]["group"] == "core" and pkgs["cc"].get("required") is True, pkgs.get("cc")
assert "pkg-config" in pkgs and pkgs["pkg-config"]["group"] == "core" and pkgs["pkg-config"].get("required") is True, pkgs.get("pkg-config")
assert "qt6-wayland-compositor" not in pkgs, pkgs.get("qt6-wayland-compositor")
assert pkgs["wg-quick"]["group"] == "system", pkgs["wg-quick"]
assert "kdeconnectd" not in all_pkg_strs, all_pkg_strs
assert "policykit-1" not in all_pkg_strs, all_pkg_strs

if os_name == "fedora":
    assert pkgs["qt6-svg"]["pkg"] == "qt6-qtsvg"
    assert pkgs["qt6-multimedia"]["pkg"] == "qt6-qtmultimedia"
    assert pkgs["qt6ct"]["pkg"] == "qt6ct"
    assert pkgs["qt5ct"]["pkg"] == "qt5ct"
    assert pkgs["adw-gtk3"]["pkg"] == "adw-gtk3-theme" and pkgs["adw-gtk3"]["group"] == "core" and pkgs["adw-gtk3"].get("required") is True
    assert pkgs["xdg-portal-gtk"]["pkg"] == "xdg-desktop-portal-gtk"
    assert pkgs["gsettings-proxy"]["pkg"] == "gsettings-desktop-schemas"
    assert pkgs["kdeconnect-cli"]["pkg"] == "kde-connect"
    assert pkgs["pw-play"]["pkg"] == "pipewire-utils"
    assert pkgs["hyprcursor"]["pkg"] == "hyprcursor"
    assert pkgs["cursor-render"]["pkg"] == "python3-cairo librsvg2 python3-gobject"
    assert pkgs["pillow"]["pkg"] == "python3-pillow"
elif os_name == "arch":
    assert pkgs["qt6-svg"]["pkg"] == "qt6-svg"
    assert pkgs["qt6-multimedia"]["pkg"] == "qt6-multimedia qt6-multimedia-ffmpeg"
    assert pkgs["qt6ct"]["pkg"] == "qt6ct"
    assert pkgs["qt5ct"]["pkg"] == "qt5ct"
    assert pkgs["adw-gtk3"]["pkg"] == "adw-gtk-theme" and pkgs["adw-gtk3"]["group"] == "core" and pkgs["adw-gtk3"].get("required") is True
    assert pkgs["xdg-portal-gtk"]["pkg"] == "xdg-desktop-portal-gtk"
    assert pkgs["gsettings-proxy"]["pkg"] == "gsettings-desktop-schemas"
    assert pkgs["hyprcursor"]["pkg"] == "hyprcursor"
    assert pkgs["cursor-render"]["pkg"] == "python-cairo librsvg python-gobject"
    assert pkgs["pillow"]["pkg"] == "python-pillow"
    if d["distro"]["pkgMgr"] == "pacman":
        assert "quickshell-git" not in all_pkg_strs
        assert d["distro"]["aurWarning"]
elif os_name in ("debian", "ubuntu"):
    assert pkgs["qt6-svg"]["pkg"] == "qt6-svg-plugins"
    assert pkgs["qt6-multimedia"]["pkg"] == "qml6-module-qtmultimedia"
    assert pkgs["qt6ct"]["pkg"] == "qt6ct"
    assert pkgs["qt5ct"]["pkg"] == "qt5ct"
    assert "adw-gtk3" not in pkgs, pkgs.get("adw-gtk3")
    assert pkgs["xdg-portal-gtk"]["pkg"] == "xdg-desktop-portal-gtk"
    assert pkgs["gsettings-proxy"]["pkg"] == "libglib2.0-bin gsettings-desktop-schemas"
    assert pkgs["pkexec"]["pkg"] == "pkexec"
    assert pkgs["hyprcursor"]["pkg"] == "hyprcursor-util"
    assert pkgs["cursor-render"]["pkg"] == "python3-cairo gir1.2-rsvg-2.0 python3-gi"
    assert pkgs["pillow"]["pkg"] == "python3-pillow"
    assert d["distro"]["unsupportedNote"]
PY
    done
    # polkit-agent probe must use exec: and ignore polkit-agent-helper-1 / .so libs
    grep -Fq '"system|all|polkit-agent|exec:' "$REPO_ROOT/installer/lib/audit.sh"
    grep -Fq 'polkit-agent-helper' "$REPO_ROOT/installer/lib/audit.sh"
    # Verify multi-WM audit scoping (--wm labwc / --wm mangowm exclude Hyprland core packages)
    for wm_mode in labwc mangowm; do
        local wm_json
        local mock_os="arch"
        [[ "$wm_mode" == "mangowm" ]] && mock_os="fedora"
        wm_json="$(HOME="$TMP_HOME" PAITHOSH_MOCK_OS="$mock_os" bash "$REPO_ROOT/installer/lib/audit.sh" --json --wm "$wm_mode")"
        python3 - "$wm_mode" "$wm_json" <<'PY'
import json, sys
wm_mode, raw = sys.argv[1], sys.argv[2]
d = json.loads(raw)
pkgs = {p["id"]: p for p in d["packages"]}
assert d["compositors"]["selected"] == wm_mode, d["compositors"]
for hypr_only in ("hyprctl", "hyprland-guiutils", "hyprcursor", "hyprlock"):
    assert hypr_only not in pkgs, f"{hypr_only} leaked into --wm {wm_mode}"
assert "wlr-randr" in pkgs and "xdg-portal-wlr" in pkgs and "wtype" in pkgs, list(pkgs.keys())
if wm_mode == "labwc":
    assert "labwc" in pkgs
else:
    assert "mango" in pkgs and pkgs["mango"].get("sourceBuildAvailable") is True, pkgs.get("mango")
PY
    done
    # --verify-pkgs must pass for installed core tools and fail on nonexistent package
    bash "$REPO_ROOT/installer/lib/audit.sh" --verify-pkgs "python3,git" >/dev/null
    local vrc=0
    bash "$REPO_ROOT/installer/lib/audit.sh" --verify-pkgs "paithosh-nonexistent-pkg-xyz" >/dev/null 2>&1 || vrc=$?
    [[ "$vrc" -ne 0 ]]
    # Deleted CWD must not break gi/Rsvg Python probes (pkgutil.extend_path on '')
    python3 - "$REPO_ROOT/installer/lib/audit.sh" <<'PY'
import json, os, subprocess, sys, tempfile
audit_sh = sys.argv[1]
normal = {p["id"]: p["installed"] for p in json.loads(subprocess.check_output(["bash", audit_sh, "--json"], text=True))["packages"]}
d = tempfile.mkdtemp(prefix="paithosh-deleted-cwd-")
os.chdir(d)
os.rmdir(d)
deleted = {p["id"]: p["installed"] for p in json.loads(subprocess.check_output(["bash", audit_sh, "--json"], text=True, stderr=subprocess.DEVNULL))["packages"]}
assert deleted["cursor-render"] == normal["cursor-render"], (deleted["cursor-render"], normal["cursor-render"])
assert deleted["portal-py"] == normal["portal-py"], (deleted["portal-py"], normal["portal-py"])
PY
    echo "  PASS: 4-distro audit mappings, unknown fallback, polkit probe & verify-pkgs verified"

    echo "[3/8] Checking install_cli.sh --dry-run piped flow..."
    local cli_home="$TMP_HOME/cli"
    mkdir -p "$cli_home/.config/hypr/config"
    touch "$cli_home/.config/hypr/hyprland.lua" "$cli_home/.config/hypr/config/autostart.lua"
    local has_missing cli_in cli_out
    has_missing="$(HOME="$cli_home" bash "$REPO_ROOT/installer/lib/audit.sh" --json | python3 -c 'import json,sys; d=json.load(sys.stdin); print("1" if any((not p["installed"]) and (not p.get("required")) and p.get("group") != "core" for p in d["packages"]) else "0")')"
    if [[ "$has_missing" == "1" ]]; then
        cli_in=$'1\n2\n\n\n3\n6\nBOTTOM\ny\ny\ny\n'
    else
        cli_in=$'1\n2\n\n\n6\nBOTTOM\ny\ny\ny\n'
    fi
    cli_out="$(printf '%s' "$cli_in" | HOME="$cli_home" PAITHOSH_INSTALLER_DRY_RUN=1 bash "$REPO_ROOT/installer/install_cli.sh")"
    grep -q "Update stream         : release" <<<"$cli_out"
    grep -q "shellUpdateStream=release" <<<"$cli_out"
    grep -q "Hyprland default sync : true" <<<"$cli_out"
    grep -q "Catppuccin Mocha" <<<"$cli_out"
    grep -q "barPosition=bottom" <<<"$cli_out"
    grep -q "Registering XDG Desktop Portals" <<<"$cli_out"
    echo "  PASS: CLI dry-run piped execution verified"

    echo "[4/8] Checking apply.sh Lua & .conf idempotency + XDG portals..."
    local lua_home="$TMP_HOME/lua"
    mkdir -p "$lua_home/.config/hypr/config"
    cat > "$lua_home/.config/hypr/hyprland.lua" <<'EOF'
require("config.autostart")
EOF
    cat > "$lua_home/.config/hypr/config/autostart.lua" <<'EOF'
hl.on("hyprland.start", function ()
    hl.exec_cmd("fcitx5 -d")
end)
EOF
    PAITHOSH_SKIP_SYS_INSTALL=1 HOME="$lua_home" bash "$REPO_ROOT/installer/lib/apply.sh" \
        --backup-hypr true --packages "" --theme "Nord Frost" \
        --bar-position bottom --autostart true --setup-portals true \
        --install-paisho false --install-sddm false >/dev/null
    PAITHOSH_SKIP_SYS_INSTALL=1 HOME="$lua_home" bash "$REPO_ROOT/installer/lib/apply.sh" \
        --backup-hypr false --packages "" --theme "Nord Frost" \
        --bar-position bottom --autostart true --setup-portals true \
        --install-paisho false --install-sddm false >/dev/null

    compgen -G "$lua_home/.config/hypr.bak.*" >/dev/null
    [[ ! -e "$lua_home/.config/hypr/hyprland.conf" ]]
    [[ "$(grep -c "qs -p " "$lua_home/.config/hypr/config/autostart.lua")" -eq 1 ]]
    # Verify commented-out autostart is re-enabled when apply.sh runs with --autostart true
    sed -i 's/^\([[:space:]]*\)hl\.exec_cmd(.*qs -p/\1-- &/' "$lua_home/.config/hypr/config/autostart.lua"
    PAITHOSH_SKIP_SYS_INSTALL=1 HOME="$lua_home" bash "$REPO_ROOT/installer/lib/apply.sh" \
        --backup-hypr false --packages "" --theme "Nord Frost" \
        --bar-position bottom --autostart true --setup-portals true \
        --install-paisho false --install-sddm false >/dev/null
    [[ "$(grep -Ec '^[[:space:]]*hl\.exec_cmd\(.*qs -p ' "$lua_home/.config/hypr/config/autostart.lua")" -eq 1 ]]
    python3 - "$lua_home/.config/paithosh/settings.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d["themePreset"] == "Nord Frost", d
assert d["barPosition"] == "bottom", d
assert d["globalSurfaceTheme"] == "Adaptive", d
PY
    [[ -L "$lua_home/.local/bin/hyprland-share-picker" ]]
    grep -Fq "$REPO_ROOT/shell/scripts/paithosh-file-portal.py" "$lua_home/.local/share/dbus-1/services/org.freedesktop.impl.portal.desktop.paithosh.service"
    [[ -f "$lua_home/.local/share/xdg-desktop-portal/portals/paithosh.portal" ]]
    grep -Fq "org.freedesktop.impl.portal.AppChooser;" "$lua_home/.local/share/xdg-desktop-portal/portals/paithosh.portal"
    grep -Fq "org.freedesktop.impl.portal.FileChooser=paithosh" "$lua_home/.config/xdg-desktop-portal/hyprland-portals.conf"
    grep -Fq "org.freedesktop.impl.portal.AppChooser=paithosh" "$lua_home/.config/xdg-desktop-portal/hyprland-portals.conf"
    [[ -f "$lua_home/.config/gtk-4.0/paithosh.css" ]]
    [[ -f "$lua_home/.config/gtk-3.0/paithosh.css" ]]
    [[ -f "$lua_home/.config/qt6ct/colors/paithosh.conf" ]]
    [[ -f "$lua_home/.config/qt5ct/colors/paithosh.conf" ]]
    [[ -f "$lua_home/.config/kdeglobals" ]]
    grep -Fq "#88c0d0" "$lua_home/.config/gtk-4.0/paithosh.css"

    local conf_home="$TMP_HOME/conf"
    mkdir -p "$conf_home/.config/hypr"
    printf '# classic conf\n' > "$conf_home/.config/hypr/hyprland.conf"
    PAITHOSH_SKIP_SYS_INSTALL=1 HOME="$conf_home" bash "$REPO_ROOT/installer/lib/apply.sh" \
        --backup-hypr true --packages "" --theme "OLED Pure" \
        --bar-position top --autostart true --setup-portals true \
        --install-paisho false --install-sddm false >/dev/null
    PAITHOSH_SKIP_SYS_INSTALL=1 HOME="$conf_home" bash "$REPO_ROOT/installer/lib/apply.sh" \
        --backup-hypr false --packages "" --theme "OLED Pure" \
        --bar-position top --autostart true --setup-portals true \
        --install-paisho false --install-sddm false >/dev/null
    compgen -G "$conf_home/.config/hypr.bak.*" >/dev/null
    [[ "$(grep -c "exec-once = QS_NO_RELOAD_POPUP=1 qs -p " "$conf_home/.config/hypr/hyprland.conf")" -eq 1 ]]

    local pkg_only_home="$TMP_HOME/pkgonly"
    mkdir -p "$pkg_only_home"
    HOME="$pkg_only_home" bash "$REPO_ROOT/installer/lib/apply.sh" \
        --packages-only --dry-run --packages hyprcursor >/dev/null
    [[ ! -e "$pkg_only_home/.config/paithosh/settings.json" ]]

    # Verify apply.sh safety invariants: sudo -S -k, EXIT INT TERM trap, --sudoloop, cursor-gen after sync-hypr, safe tokenization
    python3 - "$REPO_ROOT/installer/lib/apply.sh" <<'PY'
import sys
txt = open(sys.argv[1], encoding="utf-8").read()
assert "sudo -S -k -p" in txt, "apply.sh must pass -k to sudo -S"
assert "trap cleanup EXIT INT TERM" in txt, "apply.sh must trap INT and TERM to wipe askpass"
assert "--sudoloop" in txt, "apply.sh must pass --sudoloop to AUR helpers"
assert txt.index("wm_sync replace") < txt.index("paithosh-cursor-gen.py"), "cursor-gen must run after wm_sync"
assert txt.index("wm_sync replace") < txt.index('paithosh" __internal theme-sync'), "theme-sync must run after wm_sync"
assert txt.index("backend/Cargo.toml") < txt.index("wm_sync replace"), "paithosh backend must build before wm_sync"
assert txt.index("backend/Cargo.toml") < txt.index('paithosh" __internal theme-sync'), "paithosh backend must build before theme-sync"
PY
    local glob_out
    glob_out="$(HOME="$pkg_only_home" bash "$REPO_ROOT/installer/lib/apply.sh" --packages-only --dry-run --packages "*bad*,git" 2>&1)"
    grep -Fq "ignoring invalid package token '*bad*'" <<<"$glob_out"
    grep -Fq "Verify installed packages: git" <<<"$glob_out"

    # Verify deferred vs CLI-end release checkout behavior
    local rel_repo="$TMP_HOME/release-repo"
    local rel_home="$TMP_HOME/release-home"
    mkdir -p "$rel_home"
    git clone --quiet --no-local "$REPO_ROOT" "$rel_repo" >/dev/null
    git -C "$rel_repo" remote set-url origin "file://$rel_repo"
    git -C "$rel_repo" tag -l | xargs -r git -C "$rel_repo" tag -d >/dev/null
    git -C "$rel_repo" config user.email "test@example.com"
    git -C "$rel_repo" config user.name "Test"
    local orig_head prev_commit
    prev_commit="$(git -C "$rel_repo" rev-parse HEAD)"
    git -C "$rel_repo" tag "v1.0" "$prev_commit"
    cp "$REPO_ROOT/installer/lib/apply.sh" "$rel_repo/installer/lib/apply.sh"
    cp -a "$REPO_ROOT/installer/lib/wm" "$rel_repo/installer/lib/"
    git -C "$rel_repo" add installer/lib/apply.sh installer/lib/wm
    git -C "$rel_repo" commit --allow-empty -q -m "use updated apply.sh"
    orig_head="$(git -C "$rel_repo" rev-parse HEAD)"

    # With --defer-release-checkout (GUI mode): writes shellUpdateStream=release WITHOUT mutating HEAD/QML
    local def_out
    def_out="$(PAITHOSH_SKIP_SYS_INSTALL=1 HOME="$rel_home" bash "$rel_repo/installer/lib/apply.sh" \
        --update-stream release --defer-release-checkout \
        --packages "" --sync-hypr false --autostart false --setup-portals false \
        --install-paisho false --install-sddm false 2>&1)"
    [[ "$(git -C "$rel_repo" rev-parse HEAD)" == "$orig_head" ]]
    grep -Fq '"shellUpdateStream": "release"' "$rel_home/.config/paithosh/package-settings.json"
    grep -Fq "checkout deferred until installer finishes" <<<"$def_out"

    # Without --defer-release-checkout (CLI mode): checks out release tag cleanly at the end
    PAITHOSH_SKIP_SYS_INSTALL=1 HOME="$rel_home" bash "$rel_repo/installer/lib/apply.sh" \
        --update-stream release \
        --packages "" --sync-hypr false --autostart false --setup-portals false \
        --install-paisho false --install-sddm false >/dev/null 2>&1
    [[ "$(git -C "$rel_repo" describe --tags --exact-match HEAD 2>/dev/null || true)" == "v1.0" ]]
    [[ "$(git -C "$rel_repo" rev-parse HEAD)" == "$prev_commit" ]]

    # Regression: --modules tasks installs into paithosh-modules (never deletes repo modules/)
    local mod_data="$TMP_HOME/mod-data"
    local mod_repo="$mod_data/paithosh"
    mkdir -p "$mod_repo/installer/lib" "$mod_repo/modules/tasks" "$mod_repo/defaults/hypr"
    cp -a "$REPO_ROOT/installer/lib/"*.sh "$mod_repo/installer/lib/"
    cp -a "$REPO_ROOT/installer/lib/wm" "$mod_repo/installer/lib/"
    cp -a "$REPO_ROOT/modules/tasks/." "$mod_repo/modules/tasks/"
    cp -a "$REPO_ROOT/defaults/hypr/." "$mod_repo/defaults/hypr/"
    PAITHOSH_SKIP_SYS_INSTALL=1 HOME="$TMP_HOME/mod-home" XDG_DATA_HOME="$mod_data" bash "$mod_repo/installer/lib/apply.sh" \
        --packages "" --sync-hypr false --autostart false --setup-portals false \
        --install-paisho false --install-sddm false --modules tasks >/dev/null
    [[ -f "$mod_repo/modules/tasks/module.json" ]]
    [[ -f "$mod_data/paithosh-modules/tasks/module.json" ]]

    # Regression: --sudo-stdin with --packages "" still validates password upfront (exit 42 on wrong password)
    # and batched root install never pipes via run_privileged tee
    local sudo_mock_bin="$TMP_HOME/sudo-mock"
    mkdir -p "$sudo_mock_bin"
    cat > "$sudo_mock_bin/sudo" <<'EOF'
#!/usr/bin/env bash
if [[ "$*" == *" -v "* ]]; then
    IFS= read -r pw || true
    [[ "$pw" == "good-pw" ]] && exit 0 || exit 1
fi
exit 0
EOF
    chmod +x "$sudo_mock_bin/sudo"
    local s42=0
    printf 'wrong-pw\n' | PATH="$sudo_mock_bin:$PATH" HOME="$TMP_HOME/mod-home" bash "$REPO_ROOT/installer/lib/apply.sh" \
        --sudo-stdin --packages "" --sync-hypr false --autostart false --setup-portals false \
        --install-paisho false --install-sddm true >/dev/null 2>&1 || s42=$?
    [[ "$s42" -eq 42 ]]
    ! grep -Fq "| run_privileged tee" "$REPO_ROOT/installer/lib/apply.sh"
    echo "  PASS: Lua & classic .conf apply idempotency + XDG portals + packages-only + safety verified"

    echo "[5/8] Checking symlink resolution for xdph-share-picker.sh..."
    local resolved_qml
    resolved_qml="$(bash -c '
        SCRIPT_REAL="$(readlink -f "$1")"
        echo "$(cd "$(dirname "$SCRIPT_REAL")/.." && pwd)/shell.qml"
    ' _ "$lua_home/.local/bin/hyprland-share-picker")"
    [[ "$resolved_qml" == "$REPO_ROOT/shell/shell.qml" ]]
    grep -Fq 'readlink -f' "$REPO_ROOT/shell/scripts/xdph-share-picker.sh"
    echo "  PASS: symlink resolution verified"

    echo "[6/8] Checking curl-pipe bootstrap & self-clone flow..."
    local help_out
    help_out="$(cat "$REPO_ROOT/install.sh" | bash -s -- --help)"
    grep -Fq -- "--dir" <<<"$help_out"
    grep -Fq "curl -fsSL" <<<"$help_out"

    local current_branch
    current_branch="$(git -C "$REPO_ROOT" rev-parse --abbrev-ref HEAD)"

    local boot_home="$TMP_HOME/boot-home"
    mkdir -p "$boot_home"
    local boot_dir="$TMP_HOME/boot-repo"
    local boot_out1
    boot_out1="$(env \
        HOME="$boot_home" \
        WAYLAND_DISPLAY="" \
        DISPLAY="" \
        PAITHOSH_NO_TTY_REATTACH=1 \
        PAITHOSH_REPO_URL="file://$REPO_ROOT" \
        PAITHOSH_BRANCH="$current_branch" \
        bash -s -- --dir "$boot_dir" --dry-run < "$REPO_ROOT/install.sh")"
    grep -Fq "Cloning Paithosh into $boot_dir" <<<"$boot_out1"
    grep -Fq "Installation complete!" <<<"$boot_out1"
    [[ -d "$boot_dir/.git" ]]

    local boot_out2
    boot_out2="$(env \
        HOME="$boot_home" \
        WAYLAND_DISPLAY="" \
        DISPLAY="" \
        PAITHOSH_NO_TTY_REATTACH=1 \
        PAITHOSH_REPO_URL="file://$REPO_ROOT" \
        PAITHOSH_BRANCH="$current_branch" \
        bash -s -- --dir "$boot_dir" --dry-run < "$REPO_ROOT/install.sh")"
    grep -Fq "Updating Paithosh in $boot_dir" <<<"$boot_out2"
    grep -Fq "Installation complete!" <<<"$boot_out2"

    local dryrun_home="$TMP_HOME/boot-dryrun-home"
    mkdir -p "$dryrun_home"
    local dryrun_out
    dryrun_out="$(env \
        HOME="$dryrun_home" \
        WAYLAND_DISPLAY="" \
        DISPLAY="" \
        PAITHOSH_NO_TTY_REATTACH=1 \
        PAITHOSH_REPO_URL="file://$REPO_ROOT" \
        PAITHOSH_BRANCH="$current_branch" \
        bash -s -- --dry-run < "$REPO_ROOT/install.sh")"
    grep -Fq "Installation complete!" <<<"$dryrun_out"
    [[ ! -e "$dryrun_home/.local/share/paithosh" ]]
    diff -u "$REPO_ROOT/install.sh" "$REPO_ROOT/web/install.sh"
    ! grep -Fq "ensure_quickshell" "$REPO_ROOT/install.sh"
    bash -c 'source <(sed "/^main \"\$@\"$/d" "$1"); WAYLAND_DISPLAY=wayland-1 XDG_CURRENT_DESKTOP=GNOME can_run_gui; WAYLAND_DISPLAY="" DISPLAY=:0 can_run_gui; ! WAYLAND_DISPLAY="" DISPLAY="" can_run_gui' _ "$REPO_ROOT/install.sh"
    echo "  PASS: curl-pipe bootstrap, self-clone & install.sh startup conditions verified"

    echo "[7/8] Checking sync-hypr.sh, --sync-hypr apply, Hyprland Lua config, KeybindService & shell updater..."
    local sync_home="$TMP_HOME/sync-home"
    mkdir -p "$sync_home"

    # 7a. Missing --repo-root value must exit 2 cleanly (not unbound variable)
    local rc=0
    HOME="$sync_home" XDG_CONFIG_HOME="$sync_home/.config" bash "$REPO_ROOT/installer/lib/sync-hypr.sh" --repo-root >/dev/null 2>&1 || rc=$?
    [[ "$rc" -eq 2 ]]

    # 7b. Status on missing config
    local st_missing
    st_missing="$(HOME="$sync_home" XDG_CONFIG_HOME="$sync_home/.config" bash "$REPO_ROOT/installer/lib/sync-hypr.sh" --repo-root "$REPO_ROOT" --status)"
    python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert d["state"]=="missing" and not d["managed"], d' "$st_missing"

    # 7c. Dry-run replace leaves filesystem clean
    HOME="$sync_home" XDG_CONFIG_HOME="$sync_home/.config" bash "$REPO_ROOT/installer/lib/sync-hypr.sh" --repo-root "$REPO_ROOT" --mode replace --dry-run --no-reload >/dev/null
    [[ ! -e "$sync_home/.config/hypr" ]]

    # 7d. Replace on fresh home + backup collision safety (2 calls in same second)
    local space_repo="$TMP_HOME/my repo"
    mkdir -p "$space_repo/defaults"
    cp -a "$REPO_ROOT/defaults/hypr" "$space_repo/defaults/hypr"
    HOME="$sync_home" XDG_CONFIG_HOME="$sync_home/.config" bash "$REPO_ROOT/installer/lib/sync-hypr.sh" --repo-root "$space_repo" --mode replace --no-reload >/dev/null
    [[ -f "$sync_home/.config/hypr/hyprland.lua" ]]
    [[ -f "$sync_home/.config/hypr/.paithosh-manifest" ]]
    grep -Fq 'root = "'"$space_repo"'"' "$sync_home/.config/hypr/config/paithosh.lua"

    # Replace twice rapidly -> collision-safe distinct backups
    HOME="$sync_home" XDG_CONFIG_HOME="$sync_home/.config" bash "$REPO_ROOT/installer/lib/sync-hypr.sh" --repo-root "$space_repo" --mode replace --no-reload >/dev/null
    HOME="$sync_home" XDG_CONFIG_HOME="$sync_home/.config" bash "$REPO_ROOT/installer/lib/sync-hypr.sh" --repo-root "$space_repo" --mode replace --no-reload >/dev/null
    local bkp_count
    bkp_count="$(find "$sync_home/.config" -maxdepth 1 -name 'hypr.bak.*' | wc -l | tr -d ' ')"
    [[ "$bkp_count" -ge 2 ]]

    # 7e. Staging validation failure preserves existing ~/.config/hypr untouched
    printf 'invalid lua syntax (\n' > "$space_repo/defaults/hypr/config/broken.lua"
    printf '%s\n' '-- sentinel' >> "$sync_home/.config/hypr/config/monitors.lua"
    rc=0
    HOME="$sync_home" XDG_CONFIG_HOME="$sync_home/.config" bash "$REPO_ROOT/installer/lib/sync-hypr.sh" --repo-root "$space_repo" --mode replace --no-reload >/dev/null 2>&1 || rc=$?
    [[ "$rc" -ne 0 ]]
    [[ ! -e "$sync_home/.config/hypr/config/broken.lua" ]]
    grep -Fq -- '-- sentinel' "$sync_home/.config/hypr/config/monitors.lua"
    rm -f "$space_repo/defaults/hypr/config/broken.lua"

    # 7f. 3-way manifest update: unmanaged skipped, managed preserves user edits + updates unmodified + adds new
    local unm_home="$TMP_HOME/unmanaged-home"
    mkdir -p "$unm_home/.config/hypr"
    printf '# my custom config\n' > "$unm_home/.config/hypr/hyprland.conf"
    HOME="$unm_home" XDG_CONFIG_HOME="$unm_home/.config" bash "$REPO_ROOT/installer/lib/sync-hypr.sh" --repo-root "$space_repo" --mode update --no-reload >/dev/null
    [[ ! -e "$unm_home/.config/hypr/.paithosh-manifest" ]]
    grep -Fq '# my custom config' "$unm_home/.config/hypr/hyprland.conf"

    # Reset sync_home cleanly for managed update test
    rm -rf "$sync_home/.config/hypr" "$sync_home/.config/hypr.bak."*
    HOME="$sync_home" XDG_CONFIG_HOME="$sync_home/.config" bash "$REPO_ROOT/installer/lib/sync-hypr.sh" --repo-root "$space_repo" --mode replace --no-reload >/dev/null
    # Simulate user modifying monitors.lua, while upstream updates rules.lua and adds extra.lua
    printf '\n%s\n' '-- user custom monitor' >> "$sync_home/.config/hypr/config/monitors.lua"
    printf '\n%s\n' '-- upstream rule update' >> "$space_repo/defaults/hypr/config/rules.lua"
    printf '%s\n' '-- upstream new file' > "$space_repo/defaults/hypr/config/extra.lua"
    local st_outdated
    st_outdated="$(HOME="$sync_home" XDG_CONFIG_HOME="$sync_home/.config" bash "$REPO_ROOT/installer/lib/sync-hypr.sh" --repo-root "$space_repo" --status)"
    python3 - "$st_outdated" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["state"] == "outdated", d
assert "config/rules.lua" in d["updatedFiles"], d
assert "config/extra.lua" in d["addedFiles"], d
assert "config/monitors.lua" in d["modifiedFiles"], d
PY
    HOME="$sync_home" XDG_CONFIG_HOME="$sync_home/.config" bash "$REPO_ROOT/installer/lib/sync-hypr.sh" --repo-root "$space_repo" --mode update --no-reload >/dev/null
    grep -Fq -- '-- user custom monitor' "$sync_home/.config/hypr/config/monitors.lua"
    grep -Fq -- '-- upstream rule update' "$sync_home/.config/hypr/config/rules.lua"
    [[ -f "$sync_home/.config/hypr/config/extra.lua" ]]

    # Second update should be a no-op (no extra backup)
    local bkp_before bkp_after
    bkp_before="$(find "$sync_home/.config" -maxdepth 1 -name 'hypr.bak.*' | wc -l | tr -d ' ')"
    HOME="$sync_home" XDG_CONFIG_HOME="$sync_home/.config" bash "$REPO_ROOT/installer/lib/sync-hypr.sh" --repo-root "$space_repo" --mode update --no-reload >/dev/null
    bkp_after="$(find "$sync_home/.config" -maxdepth 1 -name 'hypr.bak.*' | wc -l | tr -d ' ')"
    [[ "$bkp_before" -eq "$bkp_after" ]]

    # 7g. apply.sh --sync-hypr true + --backup-hypr true + --autostart true + custom XDG_CONFIG_HOME + INI [preferred]
    local apply_home="$TMP_HOME/apply-sync-home"
    local apply_xdg="$TMP_HOME/apply-xdg-cfg"
    mkdir -p "$apply_xdg/hypr" "$apply_xdg/xdg-desktop-portal"
    printf '# old conf\n' > "$apply_xdg/hypr/hyprland.conf"
    cat > "$apply_xdg/xdg-desktop-portal/hyprland-portals.conf" <<'EOF'
[preferred]
default=hyprland;gtk

[other]
foo=bar
EOF
    PAITHOSH_SKIP_SYS_INSTALL=1 HOME="$apply_home" XDG_CONFIG_HOME="$apply_xdg" bash "$REPO_ROOT/installer/lib/apply.sh" \
        --backup-hypr true --sync-hypr true --packages "" --theme "Catppuccin Mocha" \
        --bar-position top --autostart true --setup-portals true \
        --install-paisho false --install-sddm false >/dev/null
    local apply_bkp_count
    apply_bkp_count="$(find "$apply_xdg" -maxdepth 1 -name 'hypr.bak.*' | wc -l | tr -d ' ')"
    [[ "$apply_bkp_count" -eq 1 ]]
    [[ ! -e "$apply_xdg/hypr/hyprland.conf" ]]
    [[ -f "$apply_xdg/hypr/config/paithosh.lua" ]]
    [[ -f "$apply_xdg/hypr/.paithosh-manifest" ]]
    [[ "$(grep -c 'qs -p ' "$apply_xdg/hypr/config/autostart.lua")" -eq 1 ]]
    python3 - "$apply_xdg/paithosh/settings.json" "$apply_xdg/xdg-desktop-portal/hyprland-portals.conf" <<'PY'
import json, sys
s = json.load(open(sys.argv[1]))
assert s["themePreset"] == "Catppuccin Mocha", s
assert s["globalSurfaceTheme"] == "Adaptive", s
portal_txt = open(sys.argv[2]).read()
pref, other = portal_txt.split("[other]", 1)
assert "org.freedesktop.impl.portal.FileChooser=paithosh" in pref, portal_txt
assert "org.freedesktop.impl.portal.FileChooser=paithosh" not in other, portal_txt
PY

    # 7h. apply.sh --sync-hypr true --autostart false disables qs -p in autostart.lua
    PAITHOSH_SKIP_SYS_INSTALL=1 HOME="$apply_home" XDG_CONFIG_HOME="$apply_xdg" bash "$REPO_ROOT/installer/lib/apply.sh" \
        --backup-hypr false --sync-hypr true --packages "" --theme "OLED Pure" \
        --bar-position top --autostart false --setup-portals false \
        --install-paisho false --install-sddm false >/dev/null
    grep -Eq '^[[:space:]]*--[[:space:]]*hl\.exec_cmd\(.*qs[[:space:]]+-p' "$apply_xdg/hypr/config/autostart.lua"

    # 7i. Hyprland --verify-config (if Hyprland with liblua is installed)
    if command -v Hyprland >/dev/null 2>&1 && ldd "$(command -v Hyprland)" 2>/dev/null | grep -qi 'liblua'; then
        local v_home="$TMP_HOME/verify-hypr"
        mkdir -p "$v_home/rt"
        chmod 700 "$v_home/rt"
        HOME="$v_home" XDG_CONFIG_HOME="$v_home/.config" bash "$REPO_ROOT/installer/lib/sync-hypr.sh" --repo-root "$REPO_ROOT" --mode replace --no-reload >/dev/null
        local v_out
        v_out="$(XDG_RUNTIME_DIR="$v_home/rt" HOME="$v_home" XDG_CONFIG_HOME="$v_home/.config" Hyprland --verify-config -c "$v_home/.config/hypr/hyprland.lua" 2>&1 || true)"
        grep -Fq "config ok" <<<"$v_out"
    fi

    # 7j. PackageService.qml & update-shell.sh must recover dirty repos via hard reset + clean (preserving .gitignored build dirs)
    local git_test="$TMP_HOME/git-upd"
    mkdir -p "$git_test"
    git init -q --bare "$git_test/origin.git"
    git init -q "$git_test/work"
    git -C "$git_test/work" config user.email test@test
    git -C "$git_test/work" config user.name test
    mkdir -p "$git_test/work/installer/lib" "$git_test/work/defaults/hypr"
    cp -a "$REPO_ROOT/installer/lib/sync-hypr.sh" "$git_test/work/installer/lib/"
    cp -a "$REPO_ROOT/defaults/hypr/." "$git_test/work/defaults/hypr/"
    echo "v1" > "$git_test/work/README.md"
    git -C "$git_test/work" add . && git -C "$git_test/work" commit -q -m "init"
    git -C "$git_test/work" branch -M master
    git -C "$git_test/work" remote add origin "$git_test/origin.git"
    git -C "$git_test/work" push -q -u origin master
    git clone -q --no-local --depth 1 --branch master "file://$git_test/origin.git" "$git_test/local"
    echo "v2" > "$git_test/work/README.md"
    git -C "$git_test/work" commit -q -am "v2"
    git -C "$git_test/work" push -q origin master
    echo "dirty" > "$git_test/local/README.md"
    echo "untracked" > "$git_test/local/stray.txt"

    python3 - "$REPO_ROOT/shell/services/PackageService.qml" "$REPO_ROOT/installer/lib/update-shell.sh" "$git_test/local" "$git_test/home" <<'PY'
import os, subprocess, sys
qml = open(sys.argv[1], encoding="utf-8").read()
assert "update-shell.sh" in qml, "PackageService.qml must invoke update-shell.sh"
os.makedirs(sys.argv[4], exist_ok=True)
res = subprocess.run(
    ["bash", sys.argv[2], sys.argv[3], "main"],
    env={
        "PATH": "/usr/local/bin:/usr/bin:/bin",
        "HOME": sys.argv[4],
        "PAITHOSH_SYS_BIN_DIR": os.path.join(sys.argv[4], "sys_bin"),
        "PAITHOSH_SDDM_SYS_DIR": os.path.join(sys.argv[4], "sys_sddm"),
    },
    capture_output=True, text=True
)
assert res.returncode == 0, f"Expected rc=0 via hard-reset recovery, got {res.returncode}, out={res.stdout}, err={res.stderr}"
assert "REPO_HARD_RESET=1" in res.stdout, res.stdout
assert "UPDATE_END=1" in res.stdout, res.stdout
assert open(os.path.join(sys.argv[3], "README.md"), encoding="utf-8").read() == "v2\n"
assert not os.path.exists(os.path.join(sys.argv[3], "stray.txt"))
st = subprocess.check_output(["git", "-C", sys.argv[3], "status", "--porcelain"], text=True)
assert st.strip() == "", f"Expected clean repo after hard reset, got: {st!r}"
PY

    # 7j-b. PackageService.qml shellCheckProc must unshallow --depth 1 clones so old tags are not flagged as BEHIND
    local sh_test="$TMP_HOME/git-shallow"
    mkdir -p "$sh_test"
    git init -q --bare "$sh_test/origin.git"
    git init -q "$sh_test/work"
    git -C "$sh_test/work" config user.email test@test
    git -C "$sh_test/work" config user.name test
    echo "r1" > "$sh_test/work/f.txt" && git -C "$sh_test/work" add . && git -C "$sh_test/work" commit -q -m "c1"
    git -C "$sh_test/work" tag "v1.1"
    echo "r2" > "$sh_test/work/f.txt" && git -C "$sh_test/work" commit -q -am "c2"
    git -C "$sh_test/work" branch -M master
    git -C "$sh_test/work" remote add origin "$sh_test/origin.git"
    git -C "$sh_test/work" push -q -u origin master --tags
    git clone -q --no-local --depth 1 --branch master "file://$sh_test/origin.git" "$sh_test/local"

    python3 - "$REPO_ROOT/shell/services/PackageService.qml" "$sh_test/local" "$sh_test/home" <<'PY'
import re, subprocess, sys
qml = open(sys.argv[1], encoding="utf-8").read()
m = re.search(r'id:\s*shellCheckProc[\s\S]*?command:\s*\[\s*"sh",\s*"-c",\s*((?:"(?:[^"\\]|\\.)*"\s*\+\s*)*"(?:[^"\\]|\\.)*")', qml)
assert m, "Could not locate shellCheckProc command in PackageService.qml"
parts = re.findall(r'"((?:[^"\\]|\\.)*)"', m.group(1))
script = bytes("".join(parts), "utf-8").decode("unicode_escape")
res = subprocess.run(
    ["sh", "-c", script, "sh", sys.argv[2], "release"],
    env={"PATH": "/usr/local/bin:/usr/bin:/bin", "HOME": sys.argv[3]},
    capture_output=True, text=True, check=True
)
kv = dict(ln.split("=", 1) for ln in res.stdout.splitlines() if "=" in ln)
assert kv.get("TARGET") == "v1.1", kv
assert kv.get("BEHIND") == "0", f"Shallow clone release false behind: {kv}"
assert kv.get("AHEAD") == "1", f"Expected AHEAD=1 vs v1.1: {kv}"
PY

    # 7l. PackageService.qml checkProc DNF parser must handle multi-kernel, multilib, epoch, and stop at Obsoleting packages
    python3 - "$REPO_ROOT/shell/services/PackageService.qml" "$TMP_HOME" <<'PY'
import os, re, subprocess, sys
qml = open(sys.argv[1], encoding="utf-8").read()
tmp_home = sys.argv[2]
m = re.search(r'id:\s*checkProc[\s\S]*?command:\s*\[\s*"sh",\s*"-c",\s*\[([\s\S]*?)\]\.join\("\\n"\)', qml)
assert m, "Could not locate checkProc in PackageService.qml"
parts = re.findall(r"'((?:[^'\\]|\\.)*)'", m.group(1))
def js_unescape(s):
    out = []; i = 0
    while i < len(s):
        if s[i] == "\\" and i + 1 < len(s):
            nxt = s[i+1]
            out.append({"n":"\n","t":"\t","\\":"\\","'":"'",'"':'"'}.get(nxt, "\\"+nxt))
            i += 2
        else: out.append(s[i]); i += 1
    return "".join(out)
script = "\n".join(js_unescape(p) for p in parts)

mock_bin = os.path.join(tmp_home, "mock-dnf-bin")
os.makedirs(mock_bin, exist_ok=True)
def stub(name, body):
    p = os.path.join(mock_bin, name)
    open(p, "w").write("#!/usr/bin/env bash\n" + body + "\n")
    os.chmod(p, 0o755)

stub("dnf5", """cat <<'EOF'
Upgrades
kernel-core.x86_64           7.3.5-300.fc45           updates-testing
glibc.x86_64                 2.44-3.fc45              updates
glibc.i686                   2.44-3.fc45              updates
java-25-openjdk.x86_64       1:25.0.5.1.2-1.1.fc45    updates

Obsoleting packages
replacement-pkg.x86_64       2.0-1.fc45               updates
    replacing old-pkg.x86_64 1.0-1.fc45               @System
EOF
exit 100""")
stub("rpm", """cat <<'EOF'
kernel-core.x86_64\tkernel-core\t(none)\t7.3.3-200.fc44
kernel-core.x86_64\tkernel-core\t(none)\t7.3.4-300.fc45
kernel-core.x86_64\tkernel-core\t(none)\t7.3.4-200.fc44
glibc.x86_64\tglibc\t(none)\t2.44-2.fc45
glibc.i686\tglibc\t(none)\t2.44-2.fc45
java-25-openjdk.x86_64\tjava-25-openjdk\t1\t25.0.5.0.8-3.1.fc45
EOF""")
stub("python3", f'exec "{sys.executable}" "$@"')

res = subprocess.run(
    ["sh", "-c", script, "_", "0", "0"],
    env={"PATH": mock_bin + ":/usr/bin:/bin", "HOME": tmp_home},
    capture_output=True, text=True, check=True
)
lines = [ln for ln in res.stdout.splitlines() if ln.startswith("PKG|")]
assert lines == [
    "PKG|kernel-core|7.3.4-300.fc45|7.3.5-300.fc45|kernel-core.x86_64",
    "PKG|glibc|2.44-2.fc45|2.44-3.fc45|glibc.x86_64",
    "PKG|glibc|2.44-2.fc45|2.44-3.fc45|glibc.i686",
    "PKG|java-25-openjdk|1:25.0.5.0.8-3.1.fc45|1:25.0.5.1.2-1.1.fc45|java-25-openjdk.x86_64",
], f"Unexpected parsed DNF lines: {lines}"
PY

    # 7k. KeybindService.qml parser classifies qsIpc binds from defaults/hypr/config/binds.lua
    #     and writeProc preserves custom Lua, mainMod, escapes quotes/backslashes, & guards syntax
    local kb_home="$TMP_HOME/kb-home"
    HOME="$kb_home" XDG_CONFIG_HOME="$kb_home/.config" bash "$REPO_ROOT/installer/lib/sync-hypr.sh" --repo-root "$REPO_ROOT" --mode replace --no-reload >/dev/null
    python3 - "$REPO_ROOT/shell/services/KeybindService.qml" "$kb_home" "$REPO_ROOT/shell" <<'PY'
import json, os, re, shutil, subprocess, sys
qml = open(sys.argv[1], encoding="utf-8").read()
m = re.search(r'id:\s*readProc\s*\n\s*command:\s*\["python3",\s*"-c",\s*`([\s\S]*?)`', qml)
assert m, "Could not locate readProc script in KeybindService.qml"
py_src = m.group(1).replace("\\\\", "\\")
mw = re.search(r'id:\s*writeProc[\s\S]*?command:\s*\["python3",\s*"-c",\s*`([\s\S]*?)`', qml)
assert mw, "Could not locate writeProc script in KeybindService.qml"
write_src = mw.group(1).replace("\\\\", "\\")

env = {"PATH": "/usr/local/bin:/usr/bin:/bin", "HOME": sys.argv[2]}
res = subprocess.run(
    ["python3", "-c", py_src, sys.argv[3]],
    env=env, capture_output=True, text=True, check=True
)
binds = json.loads(res.stdout)
cats = {}
titles = {b["title"]: b for b in binds}
for b in binds:
    cats[b["category"]] = cats.get(b["category"], 0) + 1
assert cats.get("island", 0) >= 8, cats
assert cats.get("screenshot", 0) >= 2, cats
assert "Clipboard History" in titles and titles["Clipboard History"]["category"] == "island", titles.keys()
assert "Screen Recording" in titles and titles["Screen Recording"]["category"] == "screenshot", titles.keys()
assert "Launcher & Bar Peek (Super Tap)" in titles, titles.keys()

binds_path = os.path.join(sys.argv[2], ".config", "hypr", "config", "binds.lua")
orig_txt = open(binds_path, encoding="utf-8").read()
orig_txt = orig_txt.replace('local mainMod  = "SUPER"', 'local mainMod  = "ALT"')
custom_block = '\n-- User custom snippet\nlocal myCustomFlag = 1\nhl.unbind("SUPER + Z")\nhl.bind("SUPER + mouse_down", hl.dsp.focus({ workspace = "e+1" }))\n'
open(binds_path, "w", encoding="utf-8").write(orig_txt + custom_block)

binds = json.loads(subprocess.check_output(["python3", "-c", py_src, sys.argv[3]], env=env, text=True))
m_sw = re.search(r'id:\s*"shotWindowClip".*?lua:\s*\'(.*?)\',\s*opts:', qml)
assert m_sw, "Could not locate shotWindowClip in KeybindService.qml"
sw_lua = m_sw.group(1).replace("\\'", "'").replace("\\\\", "\\")
binds.append({
    "id": "bind_test_sw",
    "category": "screenshot",
    "title": "Active Window → Clipboard",
    "subtitle": "grim + hyprctl",
    "actionType": "screenshot",
    "actionLua": sw_lua,
    "command": "",
    "appId": "",
    "groupTier": "core",
    "combos": [{"combo": "ALT + SHIFT + W", "opts": "", "release": False, "locked": False, "repeating": False}],
    "readOnly": False,
    "mainMod": "ALT",
})
binds.append({
    "id": "bind_test_esc",
    "category": "command",
    "title": 'echo "a\\b"',
    "subtitle": "",
    "actionType": "command",
    "actionLua": 'hl.dsp.exec_cmd("echo \\"a\\\\b\\"")',
    "command": 'echo "a\\b"',
    "appId": "",
    "groupTier": "core",
    "combos": [{"combo": "ALT + F9", "opts": "", "release": False, "locked": False, "repeating": False}],
    "readOnly": False,
    "mainMod": "ALT",
})

wres = subprocess.run(["python3", "-c", write_src, json.dumps(binds), sys.argv[3]], env=env, capture_output=True, text=True)
assert wres.returncode == 0 and wres.stdout.strip() == "ok", f"writeProc failed: {wres.stderr}"
written1 = open(binds_path, encoding="utf-8").read()
assert 'local mainMod  = "ALT"' in written1, "Lost custom mainMod"
assert "local myCustomFlag = 1" in written1, "Lost custom local variable"
assert 'hl.unbind("SUPER + Z")' in written1, "Lost hl.unbind"
assert "mouse_down" in written1, "Lost custom mouse_down bind"
if shutil.which("luajit"):
    subprocess.run(["luajit", "-bl", binds_path, "/dev/null"], check=True)

binds2 = json.loads(subprocess.check_output(["python3", "-c", py_src, sys.argv[3]], env=env, text=True))
assert any(b["command"] == 'echo "a\\b"' for b in binds2), "Escaped command round-trip mismatch"
subprocess.run(["python3", "-c", write_src, json.dumps(binds2), sys.argv[3]], env=env, check=True, capture_output=True, text=True)
written2 = open(binds_path, encoding="utf-8").read()
assert written1 == written2, "Second round-trip mutated binds.lua (not idempotent)"

bad_binds = list(binds2) + [{
    "id": "bind_bad",
    "category": "command",
    "title": "broken",
    "subtitle": "",
    "actionType": "command",
    "actionLua": 'hl.dsp.exec_cmd("unterminated',
    "command": "broken",
    "appId": "",
    "groupTier": "core",
    "combos": [{"combo": "ALT + F10", "opts": "", "release": False, "locked": False, "repeating": False}],
    "readOnly": False,
    "mainMod": "ALT",
}]
bad_res = subprocess.run(["python3", "-c", write_src, json.dumps(bad_binds), sys.argv[3]], env=env, capture_output=True, text=True)
if shutil.which("luajit") or shutil.which("luac") or shutil.which("lua"):
    assert bad_res.returncode != 0, "Expected invalid Lua syntax to be rejected"
    assert open(binds_path, encoding="utf-8").read() == written2, "binds.lua was modified despite Lua syntax failure"
PY
    echo "  PASS: sync-hypr.sh, Hyprland Lua verify, KeybindService & shell updater verified"

    echo "[8/8] Checking pure-Rust GUI installer unit tests, parity & build cache..."
    cargo test --manifest-path "$REPO_ROOT/installer/gui/Cargo.toml" >/dev/null
    bash "$REPO_ROOT/installer/lib/build-native.sh" --repo-root "$REPO_ROOT" --target installer --quiet-ok
    python3 "$REPO_ROOT/tests/backend/test_installer_parity.py" >/dev/null
    echo "  PASS: pure-Rust GUI installer tests, parity & build cache verified"

    echo "ALL INSTALLER CHECKS PASSED"
}

if [[ "$MODE" == "check" ]]; then
    run_self_checks
    exit 0
fi

if [[ "$NO_HYPR" == "true" || "$MODE" == "cli" ]]; then
    TMP_HOME="$(mktemp -d)"
    if [[ "$NO_HYPR" == "false" ]]; then
        mkdir -p "$TMP_HOME/.config/hypr"
        touch "$TMP_HOME/.config/hypr/hyprland.conf"
    fi
fi

ENV_ARGS=("PAITHOSH_INSTALLER_DRY_RUN=1" "QS_DISABLE_FILE_WATCHER=1" "QS_NO_RELOAD_POPUP=1")
[[ -n "$MOCK_OS" ]] && ENV_ARGS+=("PAITHOSH_MOCK_OS=$MOCK_OS")
[[ -n "$TMP_HOME" ]] && ENV_ARGS+=("HOME=$TMP_HOME")

if [[ "$MODE" == "cli" || ( -z "${WAYLAND_DISPLAY:-}" && -z "${DISPLAY:-}" ) ]]; then
    echo "[test] CLI dry-run (os=${MOCK_OS:-real}, no-hypr=$NO_HYPR)..."
    env "${ENV_ARGS[@]}" bash "$REPO_ROOT/installer/lib/audit.sh" --json | head -n 12
    env "${ENV_ARGS[@]}" bash "$REPO_ROOT/installer/lib/apply.sh" \
        --dry-run \
        --backup-hypr "$([[ "$NO_HYPR" == "true" ]] && echo false || echo true)" \
        --packages "hyprlock,grim,slurp" \
        --theme "Nord Frost" \
        --bar-position top \
        --autostart true \
        --setup-portals true
    exit 0
fi

echo "[test] Launching pure-Rust GUI dry-run (os=${MOCK_OS:-real}, no-hypr=$NO_HYPR)..."
echo "[test] Press Esc or Close anytime to exit."
bash "$REPO_ROOT/installer/lib/build-native.sh" --repo-root "$REPO_ROOT" --target installer --quiet-ok
exec env "${ENV_ARGS[@]}" "$REPO_ROOT/installer/gui/target/release/paithosh-installer" --repo-root "$REPO_ROOT" --dry-run
