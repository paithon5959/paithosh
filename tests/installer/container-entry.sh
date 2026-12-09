#!/usr/bin/env bash
set -euo pipefail

# Runs INSIDE the clean container as root for minimal user/cache prep,
# then drops to unprivileged user 'tester' for Stages 1-4.
# All artifacts are copied to /out by root at the end so host UID owns them cleanly.

DISTRO="${TEST_DISTRO:?TEST_DISTRO required}"
WM="${TEST_WM:-hyprland}"
PROFILE="${TEST_PROFILE:-recommended}"
FLOW="${TEST_FLOW:-curl-cli}"
BRANCH="${TEST_BRANCH:-master}"
COLD="${TEST_COLD:-false}"
AUDIT_ONLY="${TEST_AUDIT_ONLY:-false}"
KEEP_FAILED="${TEST_KEEP_FAILED:-false}"
INTERACTIVE="${TEST_INTERACTIVE:-false}"
SHELL_ONLY="${TEST_SHELL_ONLY:-false}"

WORK_OUT="/tmp/paithosh-out"
mkdir -p "$WORK_OUT" /out
chmod 777 "$WORK_OUT"

START_EPOCH="$(date +%s)"

sync_out_and_cache() {
    cp -a "$WORK_OUT"/. /out/ 2>/dev/null || true
    # Sync newly downloaded Cargo .crate files back to host cache (owned by root == host user)
    if [[ "$COLD" != "true" && -d /cache/cargo-crates && -d /home/tester/.cargo/registry/cache ]]; then
        mkdir -p /cache/cargo-crates
        find /home/tester/.cargo/registry/cache -type f -name '*.crate' -exec cp -n {} /cache/cargo-crates/ \; 2>/dev/null || true
    fi
}
trap sync_out_and_cache EXIT

log() {
    printf '[container:%s:%s] %s\n' "$DISTRO" "$WM" "$*"
}

# 0. Minimal container bootstrap: ONLY sudo (+ ca-certificates/shadow where needed).
#    Do NOT pre-install git, python3, cargo, gcc, quickshell, hyprland, etc.!
log "Stage 0: Preparing minimal unprivileged user 'tester' (zero Paithosh deps preinstalled)..."

case "$DISTRO" in
    fedora)
        if [[ "$COLD" != "true" ]]; then
            grep -qs '^keepcache=' /etc/dnf/dnf.conf 2>/dev/null || echo 'keepcache=True' >> /etc/dnf/dnf.conf
        fi
        if ! command -v sudo >/dev/null 2>&1; then
            dnf5 install -y --setopt=install_weak_deps=False sudo shadow-utils >/dev/null 2>&1 || \
            dnf install -y --setopt=install_weak_deps=False sudo shadow-utils >/dev/null 2>&1
        fi
        ;;
    arch|arch-aur)
        # Disable pacman 10s slow-transfer abort on flaky mirrors & install sudo only
        grep -qs '^DisableDownloadTimeout' /etc/pacman.conf 2>/dev/null || sed -i '/^\[options\]/a DisableDownloadTimeout' /etc/pacman.conf
        pacman -Sy --noconfirm --needed sudo >/dev/null 2>&1
        ;;
    debian|ubuntu)
        if [[ "$COLD" != "true" ]]; then
            rm -f /etc/apt/apt.conf.d/docker-clean || true
            echo 'Binary::apt::APT::Keep-Downloaded-Packages "true";' > /etc/apt/apt.conf.d/99keep-cache
        fi
        DEBIAN_FRONTEND=noninteractive apt-get update -qq >/dev/null 2>&1
        DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends sudo ca-certificates >/dev/null 2>&1
        ;;
    *)
        echo "Unsupported TEST_DISTRO: $DISTRO" >&2
        exit 2
        ;;
esac

if ! id tester >/dev/null 2>&1; then
    useradd -m -s /bin/bash tester
fi
if command -v chpasswd >/dev/null 2>&1; then
    echo "tester:tester" | chpasswd
fi
mkdir -p /etc/sudoers.d
echo "tester ALL=(ALL) NOPASSWD: ALL" > /etc/sudoers.d/99-tester
chmod 0440 /etc/sudoers.d/99-tester

run_as_tester() {
    sudo -H -u tester bash -lc "$1"
}

# Optional: seed Cargo crate cache into tester's home if available (never target/!)
if [[ "$COLD" != "true" && -d /cache/cargo-crates ]]; then
    crate_count="$(find /cache/cargo-crates -maxdepth 1 -name '*.crate' 2>/dev/null | wc -l | tr -d ' ')"
    if [[ "$crate_count" -gt 0 ]]; then
        log "Seeding $crate_count cached .crate files into /home/tester/.cargo..."
        mkdir -p /home/tester/.cargo/registry/cache/index.crates.io-1949cf8c6b5b557f
        cp -n /cache/cargo-crates/*.crate /home/tester/.cargo/registry/cache/index.crates.io-1949cf8c6b5b557f/ 2>/dev/null || true
        chown -R tester:tester /home/tester/.cargo
    fi
fi

# For arch-aur: bootstrap paru-bin as tester (minimal prerequisite to test AUR path)
if [[ "$DISTRO" == "arch-aur" ]]; then
    log "Bootstrapping paru-bin for arch-aur test mode..."
    pacman -S --noconfirm --needed base-devel git >/dev/null 2>&1
    run_as_tester '
        set -euo pipefail
        tmp="$(mktemp -d)"
        git clone --depth 1 https://aur.archlinux.org/paru-bin.git "$tmp/paru-bin" >/dev/null 2>&1
        cd "$tmp/paru-bin"
        makepkg -si --noconfirm >/dev/null 2>&1
        rm -rf "$tmp"
    '
fi

# Forward host Wayland socket permissions if --interactive
if [[ "$INTERACTIVE" == "true" && -n "${HOST_WAYLAND_DISPLAY:-}" && -S "/tmp/host-wayland/${HOST_WAYLAND_DISPLAY}" ]]; then
    chmod 777 /tmp/host-wayland "/tmp/host-wayland/${HOST_WAYLAND_DISPLAY}" 2>/dev/null || true
fi

# Record clean-slate pre-check (verify none of the core Paithosh binaries were preinstalled)
PRECHECK_JSON="$WORK_OUT/stage1.json"
{
    printf '{\n'
    printf '  "distro": "%s",\n' "$DISTRO"
    printf '  "wm": "%s",\n' "$WM"
    printf '  "profile": "%s",\n' "$PROFILE"
    printf '  "flow": "%s",\n' "$FLOW"
    printf '  "preinstalled": {\n'
    printf '    "qs": %s,\n' "$(command -v qs >/dev/null 2>&1 && echo true || echo false)"
    printf '    "hyprland": %s,\n' "$(command -v Hyprland >/dev/null 2>&1 && echo true || echo false)"
    printf '    "cargo": %s,\n' "$(command -v cargo >/dev/null 2>&1 && echo true || echo false)"
    printf '    "python3": %s,\n' "$(command -v python3 >/dev/null 2>&1 && echo true || echo false)"
    printf '    "git": %s\n' "$(command -v git >/dev/null 2>&1 && echo true || echo false)"
    printf '  }\n'
    printf '}\n'
} > "$PRECHECK_JSON"

log "Stage 1 & 2: Running Paithosh installer as unprivileged user 'tester'..."
INSTALL_LOG="$WORK_OUT/install.log"
INSTALL_RC=0

run_as_tester "
set -euo pipefail
export TEST_DISTRO='$DISTRO'
export TEST_WM='$WM'
export TEST_PROFILE='$PROFILE'
export TEST_FLOW='$FLOW'
export TEST_BRANCH='$BRANCH'
export WORK_OUT='$WORK_OUT'
export PAITHOSH_NO_TTY_REATTACH=1
export PAITHOSH_REPO_URL='file:///src/paithosh'
export PAITHOSH_BRANCH='$BRANCH'

# Build deterministic answers for install_cli.sh
wm_choice=1
[[ '$WM' == 'labwc' ]] && wm_choice=2
[[ '$WM' == 'mangowm' ]] && wm_choice=3

pkg_choice=1
[[ '$PROFILE' == 'all' ]] && pkg_choice=2
[[ '$PROFILE' == 'core' ]] && pkg_choice=3

if [[ '$FLOW' == 'curl-cli' ]]; then
    # Feed yes to bootstrap prompts (git, python3) + CLI wizard choices
    # Note: install.sh prompt_yn defaults to 'y' when stdin is not a tty and /dev/tty is disabled,
    # while install_cli.sh reads from stdin.
    if [[ '$WM' == 'hyprland' ]]; then
        cli_input=\"\${wm_choice}\n1\ny\n\${pkg_choice}\n1\ntop\ny\ny\ny\n\"
    elif [[ '$WM' == 'mangowm' ]]; then
        cli_input=\"\${wm_choice}\nn\n1\ny\ny\n\${pkg_choice}\n1\ntop\ny\ny\ny\n\"
    else
        cli_input=\"\${wm_choice}\n1\ny\ny\n\${pkg_choice}\n1\ntop\ny\ny\ny\n\"
    fi
    # Run bootstrap via install.sh piped (exact curl|bash flow)
    printf '%b' \"\$cli_input\" | bash -s -- --cli < /src/paithosh/install.sh
else
    # apply-direct: bootstrap git+python3 via install.sh helpers, clone repo, then run apply.sh directly
    if ! command -v git >/dev/null 2>&1 || ! command -v python3 >/dev/null 2>&1; then
        case '$DISTRO' in
            fedora) sudo dnf5 install -y git python3 || sudo dnf install -y git python3 ;;
            arch|arch-aur) sudo pacman -Sy --noconfirm --needed git python ;;
            debian|ubuntu) sudo env DEBIAN_FRONTEND=noninteractive apt-get update && sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y git python3 ;;
        esac
    fi
    mkdir -p \"\$HOME/.local/share\"
    git clone --branch '$BRANCH' file:///src/paithosh \"\$HOME/.local/share/paithosh\"
    audit_json=\"\$(bash \"\$HOME/.local/share/paithosh/installer/lib/audit.sh\" --json --wm '$WM')\"
    printf '%s\n' \"\$audit_json\" > \"\$WORK_OUT/pre-audit.json\"
    pkgs=\"\$(python3 - \"\$audit_json\" '$PROFILE' <<'PY'
import json, sys
d = json.loads(sys.argv[1])
prof = sys.argv[2]
groups = {'core'} if prof == 'core' else ({'core', 'wayland', 'system'} if prof == 'recommended' else {'core', 'wayland', 'system', 'optional'})
seen = []
for p in d['packages']:
    if not p['installed'] and p['group'] in groups and not p.get('optInOnly'):
        for tok in p['pkg'].split():
            if tok and tok not in seen:
                seen.append(tok)
print(','.join(seen))
PY
)\"
    bash \"\$HOME/.local/share/paithosh/installer/lib/apply.sh\" \
        --wm '$WM' \
        --sync-hypr true \
        --backup-hypr false \
        --packages \"\$pkgs\" \
        --update-stream main \
        --theme 'OLED Pure' \
        --bar-position top \
        --autostart true \
        --setup-portals true \
        --install-paisho true \
        --install-sddm false
fi
" 2>&1 | tee "$INSTALL_LOG" || INSTALL_RC=${PIPESTATUS[0]}

printf '%s\n' "$INSTALL_RC" > "$WORK_OUT/install.rc"
log "Stage 2 finished with exit code: $INSTALL_RC"

# Stage 3: Post-install integrity audit (always run even if install exited non-zero, to capture exact missing deps)
log "Stage 3: Running post-install integrity audit..."
STAGE3_RC=0
run_as_tester "
    python3 /src/paithosh/tests/installer/verify-installed.py \
        --distro '$DISTRO' \
        --wm '$WM' \
        --profile '$PROFILE' \
        --install-rc '$INSTALL_RC' \
        --out '$WORK_OUT/stage3.json'
" || STAGE3_RC=$?
log "Stage 3 finished with exit code: $STAGE3_RC"

# Stage 4: Headless Wayland + Quickshell Runtime Smoke Boot
STAGE4_RC=0
if [[ "$AUDIT_ONLY" == "true" ]]; then
    log "Stage 4: Skipped (--audit-only)"
    printf '{"status":"skipped","reason":"audit-only"}\n' > "$WORK_OUT/stage4.json"
elif [[ "$INTERACTIVE" == "true" && -n "${HOST_WAYLAND_DISPLAY:-}" ]]; then
    log "Stage 4: Launching interactive Wayland shell connected to host ($HOST_WAYLAND_DISPLAY)..."
    run_as_tester "
        export XDG_RUNTIME_DIR=/tmp/host-wayland
        export WAYLAND_DISPLAY='$HOST_WAYLAND_DISPLAY'
        export PATH=\"\$HOME/.local/bin:\$HOME/.cargo/bin:\$PATH\"
        echo '=== Interactive Container Shell (Host Wayland Connected) ==='
        echo 'Try: qs -p ~/.local/share/paithosh/shell/shell.qml'
        exec bash -i
    " || STAGE4_RC=$?
    printf '{"status":"interactive","rc":%d}\n' "$STAGE4_RC" > "$WORK_OUT/stage4.json"
else
    log "Stage 4: Running headless Wayland + Quickshell runtime smoke boot..."
    run_as_tester "
        bash /src/paithosh/tests/installer/smoke-boot.sh \
            --distro '$DISTRO' \
            --wm '$WM' \
            --out-dir '$WORK_OUT'
    " || STAGE4_RC=$?
    log "Stage 4 finished with exit code: $STAGE4_RC"
fi

END_EPOCH="$(date +%s)"
ELAPSED="$((END_EPOCH - START_EPOCH))"

# Write consolidated cell meta
cat > "$WORK_OUT/cell-meta.json" <<EOF
{
  "distro": "$DISTRO",
  "wm": "$WM",
  "profile": "$PROFILE",
  "flow": "$FLOW",
  "cold": $COLD,
  "install_rc": $INSTALL_RC,
  "stage3_rc": $STAGE3_RC,
  "stage4_rc": $STAGE4_RC,
  "elapsed_sec": $ELAPSED
}
EOF

FINAL_RC=0
if [[ "$DISTRO" == "fedora" || "$DISTRO" == "arch-aur" ]]; then
    [[ "$INSTALL_RC" -ne 0 || "$STAGE3_RC" -ne 0 || "$STAGE4_RC" -ne 0 ]] && FINAL_RC=1
else
    # Compat distros (arch pure, debian, ubuntu): Stage 3 returns 0 on expected compat-partial, non-zero on unexpected failure
    [[ "$STAGE3_RC" -ne 0 ]] && FINAL_RC=1
fi

if [[ "$SHELL_ONLY" == "true" || ( "$KEEP_FAILED" == "true" && "$FINAL_RC" -ne 0 ) ]]; then
    log "Dropping into interactive debug shell (exit to finish)..."
    run_as_tester "export PATH=\"\$HOME/.local/bin:\$HOME/.cargo/bin:\$PATH\"; exec bash -i" || true
fi

exit "$FINAL_RC"
