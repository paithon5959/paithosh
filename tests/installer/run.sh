#!/usr/bin/env bash
set -euo pipefail

# Clean-slate rootless Podman E2E test runner for the Paithosh Installer.
# Runs the real installer in an ephemeral empty OS container (zero host packages)
# across Fedora (dnf5), Arch (pacman / paru), Debian & Ubuntu (apt), then
# verifies packages, native Rust builds, configs, and headless Wayland/Quickshell boot.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

DISTROS="fedora"
WM="hyprland"
PROFILE="recommended"
FLOW="curl-cli"
COLD="false"
KEEP_FAILED="false"
INTERACTIVE="false"
SHELL_ONLY="false"
AUDIT_ONLY="false"
OUT_DIR=""
IMAGE_OVERRIDE=""
LIST_MATRIX="false"

# Default official clean OCI images (override via env or --image)
IMG_FEDORA="${PAITHOSH_TEST_IMG_FEDORA:-registry.fedoraproject.org/fedora:45}"
IMG_ARCH="${PAITHOSH_TEST_IMG_ARCH:-docker.io/library/archlinux:latest}"
IMG_DEBIAN="${PAITHOSH_TEST_IMG_DEBIAN:-docker.io/library/debian:trixie}"
IMG_UBUNTU="${PAITHOSH_TEST_IMG_UBUNTU:-docker.io/library/ubuntu:25.04}"

usage() {
    cat <<'EOF'
Usage: ./tests/installer/run.sh [OPTIONS]

Options:
  --distro <list>      fedora | arch | arch-aur | debian | ubuntu | all
                       (comma-separated, default: fedora)
  --wm <wm>            hyprland | labwc | mangowm (default: hyprland)
  --profile <p>        core | recommended | all (default: recommended)
  --flow <f>           curl-cli | apply-direct (default: curl-cli)
  --audit-only         Run Stages 1-3 only (skip Stage 4 headless Wayland smoke boot)
  --cold               Disable persistent package & Cargo download caches
  --keep-failed        Drop into an interactive debug shell inside the container on failure
  --interactive        Forward host Wayland socket (+ /dev/dri) to view/test GUI or shell live
  --shell-only         After install, keep an interactive bash shell open inside the container
  --out <dir>          Output directory for logs & reports (default: /tmp/paithosh-installer-test-<ts>)
  --image <ref>        Override container OCI image (single-distro runs)
  --list-matrix        Show supported distros, default images, and cache status
  -h, --help           Show this help
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --distro) DISTROS="${2:-}"; shift 2 ;;
        --wm) WM="${2:-}"; shift 2 ;;
        --profile) PROFILE="${2:-}"; shift 2 ;;
        --flow) FLOW="${2:-}"; shift 2 ;;
        --audit-only) AUDIT_ONLY="true"; shift ;;
        --cold) COLD="true"; shift ;;
        --keep-failed) KEEP_FAILED="true"; shift ;;
        --interactive) INTERACTIVE="true"; shift ;;
        --shell-only) SHELL_ONLY="true"; shift ;;
        --out) OUT_DIR="${2:-}"; shift 2 ;;
        --image) IMAGE_OVERRIDE="${2:-}"; shift 2 ;;
        --list-matrix) LIST_MATRIX="true"; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "[installer-test] Unknown option: $1 (see --help)" >&2; exit 2 ;;
    esac
done

CACHE_ROOT="${XDG_CACHE_HOME:-$HOME/.cache}/paithosh-installer-test"

if [[ "$LIST_MATRIX" == "true" ]]; then
    echo "Supported Distro Matrix:"
    printf "  %-10s  %-44s  %s\n" "fedora"   "$IMG_FEDORA" "Strict (dnf5 + COPR + full 4-stage)"
    printf "  %-10s  %-44s  %s\n" "arch"     "$IMG_ARCH"   "Compat (pure pacman; reports AUR gaps)"
    printf "  %-10s  %-44s  %s\n" "arch-aur" "$IMG_ARCH"   "Strict (pacman + paru-bin + full 4-stage)"
    printf "  %-10s  %-44s  %s\n" "debian"   "$IMG_DEBIAN" "Compat (apt; reports repo gaps)"
    printf "  %-10s  %-44s  %s\n" "ubuntu"   "$IMG_UBUNTU" "Compat (apt; reports repo gaps)"
    echo ""
    echo "Supported WMs: hyprland, labwc, mangowm"
    echo "Cache root: $CACHE_ROOT"
    if [[ -d "$CACHE_ROOT" ]]; then
        du -sh "$CACHE_ROOT"/* 2>/dev/null || echo "  (empty)"
    else
        echo "  (not created yet)"
    fi
    exit 0
fi

if ! command -v podman >/dev/null 2>&1; then
    echo "[installer-test] Error: podman is required but not installed." >&2
    exit 1
fi

WM="${WM,,}"
case "$WM" in
    hyprland|labwc|mangowm) ;;
    *) echo "[installer-test] Invalid --wm '$WM' (expected hyprland|labwc|mangowm)" >&2; exit 2 ;;
esac

PROFILE="${PROFILE,,}"
case "$PROFILE" in
    core|recommended|all) ;;
    *) echo "[installer-test] Invalid --profile '$PROFILE' (expected core|recommended|all)" >&2; exit 2 ;;
esac

FLOW="${FLOW,,}"
case "$FLOW" in
    curl-cli|apply-direct) ;;
    *) echo "[installer-test] Invalid --flow '$FLOW' (expected curl-cli|apply-direct)" >&2; exit 2 ;;
esac

if [[ "$DISTROS" == "all" ]]; then
    DISTROS="fedora,arch,debian,ubuntu"
fi

IFS=',' read -r -a DISTRO_LIST <<< "$DISTROS"
if [[ -n "$IMAGE_OVERRIDE" && ${#DISTRO_LIST[@]} -gt 1 ]]; then
    echo "[installer-test] --image can only be used with a single distro." >&2
    exit 2
fi

TS="$(date +%Y%m%d-%H%M%S)"
if [[ -z "$OUT_DIR" ]]; then
    OUT_DIR="/tmp/paithosh-installer-test-${TS}"
fi
mkdir -p "$OUT_DIR"

CURRENT_BRANCH="$(git -C "$REPO_ROOT" rev-parse --abbrev-ref HEAD 2>/dev/null || echo master)"
if [[ "$CURRENT_BRANCH" == "HEAD" ]]; then
    CURRENT_BRANCH="master"
fi

# If working tree has uncommitted edits, stage a lightweight ephemeral git clone
# in $OUT_DIR/.src-snapshot with those edits committed so container git clone sees them.
MOUNT_REPO="$REPO_ROOT"
SNAPSHOT_DIR=""
cleanup_snapshot() {
    [[ -n "$SNAPSHOT_DIR" && -d "$SNAPSHOT_DIR" ]] && rm -rf "$SNAPSHOT_DIR" || true
}
trap cleanup_snapshot EXIT

if [[ -n "$(git -C "$REPO_ROOT" status --porcelain 2>/dev/null || true)" ]]; then
    SNAPSHOT_DIR="${OUT_DIR}/.src-snapshot"
    git clone --quiet --no-local --branch "$CURRENT_BRANCH" "$REPO_ROOT" "$SNAPSHOT_DIR"
    # Overlay tracked modified & untracked non-ignored files (excluding build targets)
    python3 - "$REPO_ROOT" "$SNAPSHOT_DIR" <<'PY'
import os, shutil, subprocess, sys
src, dst = sys.argv[1], sys.argv[2]
out = subprocess.check_output(["git", "-C", src, "status", "--porcelain", "-uall"], text=True)
for ln in out.splitlines():
    if len(ln) < 4:
        continue
    st, rel = ln[:2], ln[3:]
    if " -> " in rel:
        rel = rel.split(" -> ", 1)[1]
    sp = os.path.join(src, rel)
    dp = os.path.join(dst, rel)
    if st.strip() == "D" or not os.path.exists(sp):
        if os.path.lexists(dp):
            os.unlink(dp)
    elif os.path.isfile(sp) or os.path.islink(sp):
        os.makedirs(os.path.dirname(dp), exist_ok=True)
        shutil.copy2(sp, dp, follow_symlinks=False)
PY
    git -C "$SNAPSHOT_DIR" config user.email "paithosh-test@local"
    git -C "$SNAPSHOT_DIR" config user.name "Paithosh Test"
    git -C "$SNAPSHOT_DIR" add -A
    git -C "$SNAPSHOT_DIR" commit -q --allow-empty -m "ephemeral working-tree snapshot"
    MOUNT_REPO="$SNAPSHOT_DIR"
fi

image_for_distro() {
    local d="$1"
    if [[ -n "$IMAGE_OVERRIDE" ]]; then
        echo "$IMAGE_OVERRIDE"
        return 0
    fi
    case "$d" in
        fedora) echo "$IMG_FEDORA" ;;
        arch|arch-aur) echo "$IMG_ARCH" ;;
        debian) echo "$IMG_DEBIAN" ;;
        ubuntu) echo "$IMG_UBUNTU" ;;
        *)
            echo "[installer-test] Unsupported distro '$d' (expected fedora|arch|arch-aur|debian|ubuntu|all)" >&2
            return 2
            ;;
    esac
}

echo "=================================================================="
echo "  Paithosh Clean-Slate Installer Test Runner (Rootless Podman)"
echo "=================================================================="
echo "  Distros     : ${DISTRO_LIST[*]}"
echo "  WM          : $WM"
echo "  Profile     : $PROFILE"
echo "  Flow        : $FLOW"
echo "  Cold run    : $COLD"
echo "  Interactive : $INTERACTIVE"
echo "  Output dir  : $OUT_DIR"
echo "=================================================================="
echo ""

OVERALL_RC=0

for raw_d in "${DISTRO_LIST[@]}"; do
    d="${raw_d// /}"
    d="${d,,}"
    [[ -z "$d" ]] && continue

    img="$(image_for_distro "$d")"
    cell_dir="$OUT_DIR/${d}-${WM}"
    mkdir -p "$cell_dir"

    echo ">>> Running cell: distro=${d} wm=${WM} image=${img}"

    declare -a PODMAN_ARGS=(
        run --rm
        --name "paithosh-itest-${d}-${WM}-$$"
        --hostname "paithosh-${d}"
        --shm-size=1g
        -v "${MOUNT_REPO}:/src/paithosh:ro,Z"
        -v "${cell_dir}:/out:Z"
        -e "TEST_DISTRO=${d}"
        -e "TEST_WM=${WM}"
        -e "TEST_PROFILE=${PROFILE}"
        -e "TEST_FLOW=${FLOW}"
        -e "TEST_BRANCH=${CURRENT_BRANCH}"
        -e "TEST_COLD=${COLD}"
        -e "TEST_AUDIT_ONLY=${AUDIT_ONLY}"
        -e "TEST_KEEP_FAILED=${KEEP_FAILED}"
        -e "TEST_INTERACTIVE=${INTERACTIVE}"
        -e "TEST_SHELL_ONLY=${SHELL_ONLY}"
    )

    if [[ "$COLD" != "true" ]]; then
        cargo_cache="$CACHE_ROOT/cargo-crates"
        mkdir -p "$cargo_cache"
        PODMAN_ARGS+=(-v "${cargo_cache}:/cache/cargo-crates:Z")

        case "$d" in
            fedora)
                dnf_cache="$CACHE_ROOT/fedora-dnf5"
                mkdir -p "$dnf_cache"
                PODMAN_ARGS+=(-v "${dnf_cache}:/var/cache/libdnf5:Z")
                ;;
            arch|arch-aur)
                pac_cache="$CACHE_ROOT/arch-pacman"
                mkdir -p "$pac_cache"
                PODMAN_ARGS+=(-v "${pac_cache}:/var/cache/pacman/pkg:Z")
                ;;
            debian)
                apt_cache="$CACHE_ROOT/debian-apt"
                mkdir -p "$apt_cache"
                PODMAN_ARGS+=(-v "${apt_cache}:/var/cache/apt/archives:Z")
                ;;
            ubuntu)
                apt_cache="$CACHE_ROOT/ubuntu-apt"
                mkdir -p "$apt_cache"
                PODMAN_ARGS+=(-v "${apt_cache}:/var/cache/apt/archives:Z")
                ;;
        esac
    fi

    if [[ "$INTERACTIVE" == "true" ]]; then
        if [[ -n "${WAYLAND_DISPLAY:-}" && -n "${XDG_RUNTIME_DIR:-}" && -S "${XDG_RUNTIME_DIR}/${WAYLAND_DISPLAY}" ]]; then
            PODMAN_ARGS+=(
                -v "${XDG_RUNTIME_DIR}/${WAYLAND_DISPLAY}:/tmp/host-wayland/${WAYLAND_DISPLAY}"
                -e "HOST_WAYLAND_DISPLAY=${WAYLAND_DISPLAY}"
            )
        fi
        if [[ -d /dev/dri ]]; then
            PODMAN_ARGS+=(--device /dev/dri)
        fi
    fi

    if [[ "$KEEP_FAILED" == "true" || "$INTERACTIVE" == "true" || "$SHELL_ONLY" == "true" ]]; then
        if [[ -t 0 && -t 1 ]]; then
            PODMAN_ARGS+=(-it)
        fi
    fi

    cell_rc=0
    podman "${PODMAN_ARGS[@]}" "$img" bash /src/paithosh/tests/installer/container-entry.sh || cell_rc=$?
    if [[ "$cell_rc" -ne 0 ]]; then
        OVERALL_RC=1
    fi
    echo ""
done

python3 "$SCRIPT_DIR/report.py" "$OUT_DIR" || OVERALL_RC=1
exit "$OVERALL_RC"
