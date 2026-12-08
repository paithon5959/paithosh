#!/usr/bin/env bash
set -euo pipefail

# Dual-platform Visual Test Matrix Runner & Static Integrity Verifier
# Usage:
#   ./tests/visual/run-matrix.sh [--static-only] [--compositors hyprland,labwc,mangowm]

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

STATIC_ONLY="false"
COMPOSITORS_CSV="hyprland,labwc,mangowm"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --static-only)
            STATIC_ONLY="true"
            shift
            ;;
        --compositors)
            COMPOSITORS_CSV="${2:-hyprland,labwc,mangowm}"
            shift 2
            ;;
        -h|--help)
            sed -n '3,6p' "$0" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *)
            echo "[matrix] Unknown option: $1" >&2
            exit 2
            ;;
    esac
done

echo "[matrix] Stage 1: Static & syntax verification..."

# 1. Shell syntax checks
for sf in "$SCRIPT_DIR/run.sh" "$SCRIPT_DIR/vtest-ctl.sh" "$SCRIPT_DIR/run-matrix.sh" "$SCRIPT_DIR"/stages/*.sh; do
    bash -n "$sf"
done
echo "  PASS: bash -n on visual test scripts & stage drivers"

# 2. Strict Hyprland isolation check
HYPR_IMPORTS="$(rg -l "Quickshell\.Hyprland" "$REPO_ROOT/shell" || true)"
EXPECTED_HYPR="$REPO_ROOT/shell/services/wm/HyprlandBackend.qml"
if [[ "$HYPR_IMPORTS" != "$EXPECTED_HYPR" ]]; then
    echo "  FAIL: Quickshell.Hyprland import leaked outside HyprlandBackend.qml:" >&2
    echo "$HYPR_IMPORTS" >&2
    exit 1
fi
echo "  PASS: Quickshell.Hyprland strictly isolated to HyprlandBackend.qml"

# 3. Catalog + Scene JS + VisualTestBridge.qml IPC integrity validator
python3 - "$REPO_ROOT" <<'PY'
import pathlib, re, sys

repo = pathlib.Path(sys.argv[1])
scenes_dir = repo / "tests" / "visual" / "scenes"
catalog_txt = (scenes_dir / "Catalog.js").read_text(encoding="utf-8")
bridge_txt = (repo / "shell" / "components" / "VisualTestBridge.qml").read_text(encoding="utf-8")

# Extract all IPC function names inside VisualTestBridge.qml
ipc_fns = set(re.findall(r"\bfunction\s+([A-Za-z0-9_]+)\s*\(", bridge_txt))
assert ipc_fns, "No IPC functions parsed from VisualTestBridge.qml"

# Verify Catalog imports all scene files and registers them
imported = re.findall(r'\.import\s+"([^"]+\.js)"\s+as\s+(S\d+)', catalog_txt)
assert len(imported) >= 13, f"Expected >= 13 suites in Catalog.js, found {len(imported)}"

total_scenes = 0
for fname, alias in imported:
    assert f"{alias}.SUITE" in catalog_txt, f"{alias}.SUITE missing from _RAW_SUITES"
    fpath = scenes_dir / fname
    assert fpath.is_file(), f"Missing scene file: {fpath}"
    txt = fpath.read_text(encoding="utf-8")
    assert txt.count("{") == txt.count("}"), f"Unbalanced braces in {fname}"
    assert txt.count("[") == txt.count("]"), f"Unbalanced brackets in {fname}"
    scene_ids = re.findall(r'^\s*id:\s*"([^"]+)"', txt, re.M)
    total_scenes += max(0, len(scene_ids) - 1)  # minus SUITE.id

    # Verify every visualtest IPC call exists in VisualTestBridge.qml
    for m in re.finditer(r'target:\s*"visualtest"\s*,\s*fn:\s*"([^"]+)"', txt):
        fn_name = m.group(1)
        assert fn_name in ipc_fns, f"{fname}: visualtest.{fn_name} not found in VisualTestBridge.qml"

print(f"  PASS: {len(imported)} suites ({total_scenes} scenes) validated against VisualTestBridge.qml")
PY

if [[ "$STATIC_ONLY" == "true" ]]; then
    echo "[matrix] Done (--static-only)."
    exit 0
fi

echo "[matrix] Stage 2: Compositor availability matrix..."
IFS=',' read -ra COMPS <<<"$COMPOSITORS_CSV"
for comp in "${COMPS[@]}"; do
    comp="$(echo "$comp" | xargs)"
    case "$comp" in
        hyprland) bin="Hyprland" ;;
        labwc)    bin="labwc" ;;
        mangowm)  bin="mango" ;;
        *)
            echo "  SKIP [$comp]: unknown compositor"
            continue
            ;;
    esac
    if command -v "$bin" >/dev/null 2>&1; then
        echo "  AVAILABLE [$comp]: $(command -v "$bin")"
    else
        echo "  SKIP [$comp]: '$bin' binary not installed on this host"
    fi
done
