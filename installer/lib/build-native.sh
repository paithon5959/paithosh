#!/usr/bin/env bash
set -euo pipefail

# Single source of truth for building, verifying, and probing freshness of
# Paithosh's native Rust binaries (`paithosh` core backend & `paisho` supervisor).

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "${SCRIPT_DIR}/../.." && pwd)"
TARGET="all"
STREAM="main"
MANIFEST_FILE=""
LOCAL_ONLY="false"
STATUS_JSON="false"
FORCE_BUILD="false"
QUIET_OK="false"
PROGRESS_TEXT="false"
STAGE_RANGE=""

require_arg() {
    if [[ "$1" -lt 2 || -z "${2:-}" ]]; then
        echo "[paithosh] Missing value for option '$3'" >&2
        exit 2
    fi
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --repo-root)
            require_arg $# "${2:-}" "$1"
            REPO_ROOT="$2"
            shift 2
            ;;
        --target)
            require_arg $# "${2:-}" "$1"
            case "$2" in
                paithosh|paisho|installer|all) TARGET="$2" ;;
                *)
                    echo "[paithosh] Invalid target '$2' (expected: paithosh | paisho | installer | all)" >&2
                    exit 2
                    ;;
            esac
            shift 2
            ;;
        --status-json)
            STATUS_JSON="true"
            shift
            ;;
        --stage-range)
            require_arg $# "${2:-}" "$1"
            STAGE_RANGE="$2"
            shift 2
            ;;
        --stream)
            require_arg $# "${2:-}" "$1"
            STREAM="${2,,}"
            [[ "$STREAM" != "release" ]] && STREAM="main"
            shift 2
            ;;
        --manifest-file)
            require_arg $# "${2:-}" "$1"
            MANIFEST_FILE="$2"
            shift 2
            ;;
        --local-only)
            LOCAL_ONLY="true"
            shift
            ;;
        --force)
            FORCE_BUILD="true"
            shift
            ;;
        --quiet-ok)
            QUIET_OK="true"
            shift
            ;;
        --progress-text)
            PROGRESS_TEXT="true"
            shift
            ;;
        -h|--help)
            cat <<'EOF'
Usage: build-native.sh [--repo-root <dir>] [--target paithosh|paisho|installer|all] [--stream main|release] [--manifest-file <path>] [--local-only] [--status-json] [--stage-range start:end] [--force] [--quiet-ok] [--progress-text]
EOF
            exit 0
            ;;
        *)
            echo "[paithosh] Unknown option: $1" >&2
            exit 2
            ;;
    esac
done

if [[ "$REPO_ROOT" != "/" ]]; then
    REPO_ROOT="${REPO_ROOT%/}"
    [[ -z "$REPO_ROOT" ]] && REPO_ROOT="/"
fi

# Ensure rustup (~/.cargo/bin) and ~/.local/bin are visible in desktop/SDDM environments
if [[ -n "${HOME:-}" ]]; then
    if [[ -d "${HOME}/.cargo/bin" && ":${PATH}:" != *":${HOME}/.cargo/bin:"* ]]; then
        export PATH="${HOME}/.cargo/bin:${PATH}"
    fi
    if [[ -d "${HOME}/.local/bin" && ":${PATH}:" != *":${HOME}/.local/bin:"* ]]; then
        export PATH="${HOME}/.local/bin:${PATH}"
    fi
fi

MSRV_MAJOR=1
MSRV_MINOR=88

find_linker() {
    local l
    for l in cc gcc clang; do
        if command -v "$l" >/dev/null 2>&1; then
            printf '%s\n' "$l"
            return 0
        fi
    done
    return 1
}

get_rustc_version() {
    local rbin="${PAITHOSH_RUSTC_BIN:-rustc}"
    if ! command -v "$rbin" >/dev/null 2>&1; then
        return 1
    fi
    "$rbin" --version 2>/dev/null | head -n1 || true
}

check_msrv() {
    local ver_line="$1"
    local semver
    semver="$(printf '%s' "$ver_line" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n1 || true)"
    if [[ -z "$semver" ]]; then
        semver="$(printf '%s' "$ver_line" | grep -oE '[0-9]+\.[0-9]+' | head -n1 || true)"
    fi
    if [[ -z "$semver" ]]; then
        return 0
    fi
    local maj min
    maj=$((10#${semver%%.*}))
    min="${semver#*.}"
    min=$((10#${min%%.*}))
    if [[ "$maj" -lt "$MSRV_MAJOR" || ( "$maj" -eq "$MSRV_MAJOR" && "$min" -lt "$MSRV_MINOR" ) ]]; then
        echo "error: Rust ${MSRV_MAJOR}.${MSRV_MINOR}+ is required for edition 2024 (found ${semver}); upgrade rust/cargo or install via rustup" >&2
        return 1
    fi
    return 0
}

_CLEANUP_PATHS=()
cleanup_build_tmp() {
    local p
    for p in ${_CLEANUP_PATHS[@]+"${_CLEANUP_PATHS[@]}"}; do
        [[ -n "$p" ]] && rm -f "$p" 2>/dev/null || true
    done
}
trap cleanup_build_tmp EXIT INT TERM

compute_fingerprint() {
    local crate_dir="$1"
    local rustc_ver="$2"
    local extra_csv="${3:-}"
    python3 - "$REPO_ROOT" "$crate_dir" "$rustc_ver" "$extra_csv" <<'PY'
import hashlib, os, sys

repo_root, crate_dir, rustc_ver, extra_csv = sys.argv[1:5]
h = hashlib.sha256()
h.update(f"rustc:{rustc_ver}\n".encode("utf-8"))

for fn in ("Cargo.toml", "Cargo.lock"):
    p = os.path.join(crate_dir, fn)
    if os.path.isfile(p):
        h.update(f"FILE:{fn}\n".encode("utf-8"))
        with open(p, "rb") as f:
            while True:
                chunk = f.read(65536)
                if not chunk:
                    break
                h.update(chunk)
        h.update(b"\n")
    else:
        h.update(f"MISSING:{fn}\n".encode("utf-8"))

src_dir = os.path.join(crate_dir, "src")
rel_files = []
if os.path.isdir(src_dir):
    for base, dirs, files in os.walk(src_dir):
        dirs.sort()
        for fn in sorted(files):
            full = os.path.join(base, fn)
            if os.path.isfile(full):
                rel = os.path.relpath(full, crate_dir).replace(os.sep, "/")
                rel_files.append((rel, full))

rel_files.sort(key=lambda item: item[0])
for rel, full in rel_files:
    h.update(f"SRC:{rel}\n".encode("utf-8"))
    with open(full, "rb") as f:
        while True:
            chunk = f.read(65536)
            if not chunk:
                break
            h.update(chunk)
    h.update(b"\n")

for extra_rel in sorted(x for x in extra_csv.split(",") if x):
    ep = os.path.join(repo_root, extra_rel)
    if os.path.isfile(ep):
        h.update(f"EXTRA:{extra_rel}\n".encode("utf-8"))
        with open(ep, "rb") as f:
            while True:
                chunk = f.read(65536)
                if not chunk:
                    break
                h.update(chunk)
        h.update(b"\n")
    else:
        h.update(f"MISSING_EXTRA:{extra_rel}\n".encode("utf-8"))

print(h.hexdigest())
PY
}

emit_status_json() {
    local rustc_ver="" cargo_ok="false" msrv_ok="true" linker_ok="false"
    local cbin="${PAITHOSH_CARGO_BIN:-cargo}"
    if command -v "$cbin" >/dev/null 2>&1 && command -v "${PAITHOSH_RUSTC_BIN:-rustc}" >/dev/null 2>&1; then
        cargo_ok="true"
        rustc_ver="$(get_rustc_version)"
        if ! check_msrv "$rustc_ver" 2>/dev/null; then
            msrv_ok="false"
        fi
    fi
    if find_linker >/dev/null 2>&1; then
        linker_ok="true"
    fi

    python3 - "$REPO_ROOT" "${HOME:-/tmp}" "$cargo_ok" "$rustc_ver" "$msrv_ok" "$linker_ok" <<'PY'
import hashlib, json, os, shutil, subprocess, sys

repo_root, home_dir, cargo_ok_s, rustc_ver, msrv_ok_s, linker_ok_s = sys.argv[1:7]
cargo_ok = cargo_ok_s == "true"
msrv_ok = msrv_ok_s == "true"
linker_ok = linker_ok_s == "true"

def bin_runs_ok(path):
    if not path or not os.path.isfile(path) or not os.access(path, os.X_OK):
        return False
    if os.path.getsize(path) == 0:
        return False
    try:
        r = subprocess.run([path, "--help"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3)
        return r.returncode == 0
    except Exception:
        return False

def crate_fingerprint(crate_dir, extra_files=()):
    h = hashlib.sha256()
    h.update(f"rustc:{rustc_ver}\n".encode("utf-8"))
    for fn in ("Cargo.toml", "Cargo.lock"):
        p = os.path.join(crate_dir, fn)
        if os.path.isfile(p):
            h.update(f"FILE:{fn}\n".encode("utf-8"))
            with open(p, "rb") as f:
                while True:
                    c = f.read(65536)
                    if not c:
                        break
                    h.update(c)
            h.update(b"\n")
        else:
            h.update(f"MISSING:{fn}\n".encode("utf-8"))
    src_dir = os.path.join(crate_dir, "src")
    rel_files = []
    if os.path.isdir(src_dir):
        for base, dirs, files in os.walk(src_dir):
            dirs.sort()
            for fn in sorted(files):
                full = os.path.join(base, fn)
                if os.path.isfile(full):
                    rel = os.path.relpath(full, crate_dir).replace(os.sep, "/")
                    rel_files.append((rel, full))
    rel_files.sort(key=lambda x: x[0])
    for rel, full in rel_files:
        h.update(f"SRC:{rel}\n".encode("utf-8"))
        with open(full, "rb") as f:
            while True:
                c = f.read(65536)
                if not c:
                    break
                h.update(c)
        h.update(b"\n")
    for extra_rel in sorted(extra_files):
        ep = os.path.join(repo_root, extra_rel)
        if os.path.isfile(ep):
            h.update(f"EXTRA:{extra_rel}\n".encode("utf-8"))
            with open(ep, "rb") as f:
                while True:
                    c = f.read(65536)
                    if not c:
                        break
                    h.update(c)
            h.update(b"\n")
        else:
            h.update(f"MISSING_EXTRA:{extra_rel}\n".encode("utf-8"))
    return h.hexdigest()

def source_fingerprint(crate_rel, crate_dir, extra_files=()):
    h = hashlib.sha256()
    h.update(f"crate:{crate_rel}\n".encode("utf-8"))
    for fn in ("Cargo.toml", "Cargo.lock"):
        p = os.path.join(crate_dir, fn)
        if os.path.isfile(p):
            h.update(f"FILE:{fn}\n".encode("utf-8"))
            with open(p, "rb") as f:
                while True:
                    c = f.read(65536)
                    if not c:
                        break
                    h.update(c)
            h.update(b"\n")
        else:
            h.update(f"MISSING:{fn}\n".encode("utf-8"))
    src_dir = os.path.join(crate_dir, "src")
    rel_files = []
    if os.path.isdir(src_dir):
        for base, dirs, files in os.walk(src_dir):
            dirs.sort()
            for fn in sorted(files):
                full = os.path.join(base, fn)
                if os.path.isfile(full):
                    rel = os.path.relpath(full, crate_dir).replace(os.sep, "/")
                    rel_files.append((rel, full))
    rel_files.sort(key=lambda x: x[0])
    for rel, full in rel_files:
        h.update(f"SRC:{rel}\n".encode("utf-8"))
        with open(full, "rb") as f:
            while True:
                c = f.read(65536)
                if not c:
                    break
                h.update(c)
        h.update(b"\n")
    for extra_rel in sorted(extra_files):
        ep = os.path.join(repo_root, extra_rel)
        if os.path.isfile(ep):
            h.update(f"EXTRA:{extra_rel}\n".encode("utf-8"))
            with open(ep, "rb") as f:
                while True:
                    c = f.read(65536)
                    if not c:
                        break
                    h.update(c)
            h.update(b"\n")
        else:
            h.update(f"MISSING_EXTRA:{extra_rel}\n".encode("utf-8"))
    return h.hexdigest()

def latest_source_mtime(crate_dir, extra_files=()):
    latest = 0.0
    for fn in ("Cargo.toml", "Cargo.lock"):
        p = os.path.join(crate_dir, fn)
        if os.path.isfile(p):
            latest = max(latest, os.path.getmtime(p))
    src_dir = os.path.join(crate_dir, "src")
    if os.path.isdir(src_dir):
        for base, _, files in os.walk(src_dir):
            for fn in files:
                full = os.path.join(base, fn)
                if os.path.isfile(full):
                    latest = max(latest, os.path.getmtime(full))
    for extra_rel in extra_files:
        ep = os.path.join(repo_root, extra_rel)
        if os.path.isfile(ep):
            latest = max(latest, os.path.getmtime(ep))
    return latest

def inspect_crate(crate_rel, bin_name, extra_files=()):
    crate_dir = os.path.join(repo_root, crate_rel)
    manifest = os.path.join(crate_dir, "Cargo.toml")
    bin_path = os.path.join(crate_dir, "target", "release", bin_name)
    stamp_path = os.path.join(crate_dir, "target", "release", ".paithosh-build-stamp")
    has_manifest = os.path.isfile(manifest)
    if not has_manifest:
        return False, False, False, "", bin_path

    ok = bin_runs_ok(bin_path)
    if not ok:
        reason = "broken" if os.path.lexists(bin_path) else "missing"
        return True, False, True, reason, bin_path

    bin_mtime = os.path.getmtime(bin_path)
    if os.path.isfile(stamp_path):
        stamp_mtime = os.path.getmtime(stamp_path)
        # Trust stamp if generated at or after the binary (manual cargo build makes binary newer)
        if stamp_mtime + 0.05 >= bin_mtime:
            try:
                saved = open(stamp_path, "r", encoding="utf-8").read().strip()
            except OSError:
                saved = ""
            if saved.startswith("prebuilt:"):
                want_fp = source_fingerprint(crate_rel, crate_dir, extra_files)
                if saved[len("prebuilt:"):] != want_fp:
                    return True, True, True, "outdated", bin_path
                return True, True, False, "", bin_path
            cur = crate_fingerprint(crate_dir, extra_files)
            if saved != cur:
                return True, True, True, "outdated", bin_path
            return True, True, False, "", bin_path

    if latest_source_mtime(crate_dir, extra_files) > bin_mtime:
        return True, True, True, "outdated", bin_path
    return True, True, False, "", bin_path

b_has, b_ok, b_stale, b_reason, repo_bbin = inspect_crate("backend", "paithosh", ("shell/commands.json",))
p_has, p_ok, p_stale, p_reason, repo_pbin = inspect_crate("paisho", "paisho", ("paisho/blackspace/alert-9note.wav",))
c_has, c_ok, c_stale, c_reason, repo_cbin = inspect_crate("paisho/compositor", "paisho-compositor", ())

local_bin = os.path.join(home_dir, ".local", "bin", "paithosh")
sys_bin = "/usr/local/bin/paithosh"
path_cands = [os.path.join(d, "paithosh") for d in os.environ.get("PATH", "").split(os.pathsep) if d]

chosen_bin = ""
for cand in [repo_bbin, local_bin, sys_bin, *path_cands]:
    if cand and bin_runs_ok(cand):
        chosen_bin = cand
        break

using_fallback = False
if chosen_bin and b_has:
    if os.path.realpath(chosen_bin) != os.path.realpath(repo_bbin):
        using_fallback = True
        if not b_stale:
            b_stale = True
            b_reason = "fallback-only"
        elif b_reason == "missing":
            b_reason = "fallback-only"

sys_paithosh_stale = False
if os.path.lexists(sys_bin):
    if os.path.islink(sys_bin):
        if not os.path.exists(sys_bin) or (b_ok and os.path.realpath(sys_bin) != os.path.realpath(repo_bbin)):
            sys_paithosh_stale = True
    elif b_ok:
        try:
            with open(sys_bin, "rb") as f1, open(repo_bbin, "rb") as f2:
                sys_paithosh_stale = (f1.read() != f2.read())
        except OSError:
            sys_paithosh_stale = True

sys_pbin = "/usr/local/bin/paisho"
sys_paisho_stale = False
if p_ok and os.path.lexists(sys_pbin):
    if not os.path.exists(sys_pbin):
        sys_paisho_stale = True
    else:
        try:
            with open(sys_pbin, "rb") as f1, open(repo_pbin, "rb") as f2:
                sys_paisho_stale = (f1.read() != f2.read())
        except OSError:
            sys_paisho_stale = True

sys_cbin = "/usr/local/bin/paisho-compositor"
sys_comp_stale = False
if c_ok and os.path.lexists(sys_cbin):
    if not os.path.exists(sys_cbin):
        sys_comp_stale = True
    else:
        try:
            with open(sys_cbin, "rb") as f1, open(repo_cbin, "rb") as f2:
                sys_comp_stale = (f1.read() != f2.read())
        except OSError:
            sys_comp_stale = True

print(json.dumps({
    "binPath": chosen_bin,
    "available": bool(chosen_bin),
    "usingFallback": using_fallback,
    "paithoshNeedsRebuild": bool(b_has and b_stale),
    "paithoshStaleReason": b_reason,
    "paithoshOk": b_ok,
    "paishoNeedsRebuild": bool((p_has and p_stale) or (c_has and c_stale)),
    "paishoStaleReason": p_reason if (p_has and p_stale) else c_reason,
    "paishoOk": p_ok,
    "compositorOk": c_ok,
    "compositorNeedsRebuild": bool(c_has and c_stale),
    "sysPaithoshStale": sys_paithosh_stale,
    "sysPaishoStale": sys_paisho_stale or sys_comp_stale,
    "sysCompositorStale": sys_comp_stale,
    "cargoOk": cargo_ok,
    "rustcVersion": rustc_ver,
    "msrvOk": msrv_ok,
    "linkerOk": linker_ok,
}))
PY
}

if [[ "$STATUS_JSON" == "true" ]]; then
    emit_status_json
    exit 0
fi

# Prebuilt-first path for core binaries (paithosh, paisho, paisho-compositor).
# Automatically falls back to local cargo build only when cargo + MSRV + cc are already installed.
CARGO_BIN="${PAITHOSH_CARGO_BIN:-cargo}"
RUSTC_BIN="${PAITHOSH_RUSTC_BIN:-rustc}"
NATIVE_RELEASE_PY="${SCRIPT_DIR}/native-release.py"

can_local_cargo_build() {
    command -v "$CARGO_BIN" >/dev/null 2>&1 || return 1
    command -v "$RUSTC_BIN" >/dev/null 2>&1 || return 1
    local rv
    rv="$(get_rustc_version)"
    check_msrv "$rv" >/dev/null 2>&1 || return 1
    find_linker >/dev/null 2>&1 || return 1
    return 0
}

if [[ "$TARGET" != "installer" && "$LOCAL_ONLY" != "true" && "${PAITHOSH_FORCE_LOCAL_BUILD:-0}" != "1" && -f "$NATIVE_RELEASE_PY" ]]; then
    pre_err="$(mktemp /tmp/paithosh-prebuilt-err.XXXXXX)"
    _CLEANUP_PATHS+=("$pre_err")
    pre_args=(install --repo "$REPO_ROOT" --stream "$STREAM" --target "$TARGET")
    [[ -n "$MANIFEST_FILE" ]] && pre_args+=(--manifest "$MANIFEST_FILE")
    [[ -n "$STAGE_RANGE" ]] && pre_args+=(--stage-range "$STAGE_RANGE")
    [[ "$FORCE_BUILD" == "true" ]] && pre_args+=(--force)
    [[ "$QUIET_OK" == "true" ]] && pre_args+=(--quiet-ok)
    [[ "$PROGRESS_TEXT" == "true" ]] && pre_args+=(--progress-text)

    pre_rc=0
    python3 "$NATIVE_RELEASE_PY" "${pre_args[@]}" 2>"$pre_err" || pre_rc=$?
    if [[ "$pre_rc" -eq 0 ]]; then
        rm -f "$pre_err"
        exit 0
    elif [[ "$pre_rc" -ne 3 ]]; then
        pre_msg="$(tail -n1 "$pre_err" 2>/dev/null | tr '\r' ' ' || true)"
        if can_local_cargo_build; then
            echo "[paithosh] Prebuilt binary unavailable (${pre_msg:-exit ${pre_rc}}); falling back to local cargo build..." >&2
            rm -f "$pre_err"
        else
            if [[ -s "$pre_err" ]]; then
                cat "$pre_err" >&2
            else
                echo "error: Failed to install prebuilt binaries (exit ${pre_rc})" >&2
            fi
            rm -f "$pre_err"
            exit 1
        fi
    else
        rm -f "$pre_err"
    fi
fi

# Local cargo build path (fallback when cargo is installed, --local-only, or non-GitHub test repos)
if ! command -v "$CARGO_BIN" >/dev/null 2>&1 || ! command -v "$RUSTC_BIN" >/dev/null 2>&1; then
    echo "error: cargo is required to build paithosh core backend" >&2
    exit 10
fi

RUSTC_VER="$(get_rustc_version)"
check_msrv "$RUSTC_VER" || exit 1
if ! find_linker >/dev/null 2>&1; then
    echo "error: C linker 'cc' not found — install gcc (Arch/Fedora) or build-essential (Debian/Ubuntu)" >&2
    exit 1
fi

extract_cargo_error() {
    local log_file="$1"
    python3 - "$log_file" <<'PY'
import re, sys

try:
    lines = open(sys.argv[1], "r", encoding="utf-8", errors="replace").read().splitlines()
except OSError:
    sys.exit(0)

cleaned = [ln.strip() for ln in lines if ln.strip()]
if not cleaned:
    sys.exit(0)

patterns = [
    r'linker `[^`]+` not found|linker .* not found',
    r'No space left on device',
    r'Permission denied',
    r'the lock file .* needs to be updated|Cargo\.lock needs to be updated',
    r'failed to download|Could not resolve host|spurious network error|timed out',
    r'failed to parse manifest',
    r'^error\[E\d+\]:',
    r'^error:',
]
for pat in patterns:
    rx = re.compile(pat, re.IGNORECASE)
    for ln in cleaned:
        if "could not compile" in ln.lower() and pat == r'^error:':
            continue
        if rx.search(ln):
            print(ln)
            sys.exit(0)

for ln in reversed(cleaned):
    if not ln.startswith("warning:"):
        print(ln)
        sys.exit(0)
print(cleaned[-1])
PY
}

run_cargo_for_crate() {
    local crate_dir="$1"
    local display_name="$2"
    local log_file="$3"
    local s_pct="$4"
    local e_pct="$5"
    local timeout_sec="${PAITHOSH_CARGO_TIMEOUT:-600}"

    local -a cargo_cmd=("$CARGO_BIN" build --release --locked --manifest-path "${crate_dir}/Cargo.toml")
    local orig_user=""
    if [[ "$EUID" -eq 0 ]]; then
        if [[ -n "${SUDO_USER:-}" && "${SUDO_USER}" != "root" ]]; then
            orig_user="$SUDO_USER"
        elif [[ -n "${PKEXEC_UID:-}" && "${PKEXEC_UID}" != "0" ]]; then
            orig_user="$(id -nu "$PKEXEC_UID" 2>/dev/null || true)"
        fi
    fi

    local -a exec_cmd=()
    if [[ -n "$orig_user" ]]; then
        local orig_home
        orig_home="$(eval echo "~${orig_user}" 2>/dev/null || true)"
        local run_path="$PATH"
        if [[ -n "$orig_home" && -d "$orig_home/.cargo/bin" && ":${run_path}:" != *":${orig_home}/.cargo/bin:"* ]]; then
            run_path="${orig_home}/.cargo/bin:${run_path}"
        fi
        if command -v runuser >/dev/null 2>&1; then
            exec_cmd=(runuser -u "$orig_user" -- env "HOME=${orig_home:-$HOME}" "PATH=$run_path" timeout "$timeout_sec" "${cargo_cmd[@]}")
        else
            exec_cmd=(su -s /bin/sh "$orig_user" -c 'HOME="$1" PATH="$2" exec timeout "$3" "$4" build --release --locked --manifest-path "$5"' _ "${orig_home:-$HOME}" "$run_path" "$timeout_sec" "$CARGO_BIN" "${crate_dir}/Cargo.toml")
        fi
    else
        exec_cmd=(timeout "$timeout_sec" "${cargo_cmd[@]}")
    fi

    : > "$log_file"
    local compile_count=0
    local dl_count=0
    local phase=""
    local span=0
    local dl_span=0
    if [[ -n "$STAGE_RANGE" ]]; then
        span=$(( e_pct - s_pct ))
        [[ "$span" -lt 1 ]] && span=1
        if [[ "$span" -ge 8 ]]; then
            dl_span=$(( span / 8 ))
        fi
        printf 'STAGE|%s|Building %s...\n' "$s_pct" "$display_name"
    elif [[ "$PROGRESS_TEXT" == "true" ]]; then
        echo "[paithosh] Building ${display_name}..."
    fi

    local fifo
    fifo="$(mktemp -u /tmp/paithosh-cargo-fifo.XXXXXX)"
    _CLEANUP_PATHS+=("$fifo")
    mkfifo "$fifo"
    "${exec_cmd[@]}" >"$fifo" 2>&1 &
    local cargo_pid=$!

    while IFS= read -r ln || [[ -n "$ln" ]]; do
        printf '%s\n' "$ln" >> "$log_file"
        if [[ "$ln" =~ ^[[:space:]]*Updating[[:space:]]+ ]]; then
            if [[ -n "$STAGE_RANGE" && "$phase" != "updating" ]]; then
                phase="updating"
                printf 'STAGE|%s|Updating crate index for %s...\n' "$s_pct" "$display_name"
            elif [[ "$PROGRESS_TEXT" == "true" && "$phase" != "updating" ]]; then
                phase="updating"
                echo "[paithosh] Updating crate index for ${display_name}..."
            fi
        elif [[ "$ln" =~ ^[[:space:]]*(Downloading|Downloaded)[[:space:]]+ ]]; then
            dl_count=$(( dl_count + 1 ))
            if [[ -n "$STAGE_RANGE" ]]; then
                if [[ "$phase" != "downloading" || $(( dl_count % 5 )) -eq 1 ]]; then
                    phase="downloading"
                    local dl_adv=0
                    if [[ "$dl_span" -gt 0 ]]; then
                        dl_adv=$(( dl_span * dl_count / (dl_count + 10) ))
                    fi
                    local pct=$(( s_pct + dl_adv ))
                    [[ "$pct" -ge "$e_pct" ]] && pct=$(( e_pct - 1 ))
                    printf 'STAGE|%s|Downloading crates for %s...\n' "$pct" "$display_name"
                fi
            elif [[ "$PROGRESS_TEXT" == "true" && "$phase" != "downloading" ]]; then
                phase="downloading"
                echo "[paithosh] Downloading crates for ${display_name}..."
            fi
        elif [[ "$ln" =~ ^[[:space:]]*Compiling[[:space:]]+([^[:space:]]+) ]]; then
            local krate="${BASH_REMATCH[1]}"
            compile_count=$(( compile_count + 1 ))
            phase="compiling"
            if [[ -n "$STAGE_RANGE" ]]; then
                local comp_base=$(( s_pct + dl_span ))
                local comp_span=$(( e_pct - comp_base - 1 ))
                [[ "$comp_span" -lt 1 ]] && comp_span=1
                # Smooth asymptotic progress inside [comp_base, e_pct - 1]
                local adv=$(( comp_span * compile_count / (compile_count + 14) ))
                local pct=$(( comp_base + adv ))
                [[ "$pct" -ge "$e_pct" ]] && pct=$(( e_pct - 1 ))
                printf 'STAGE|%s|Building %s (%s)...\n' "$pct" "$display_name" "$krate"
            elif [[ "$PROGRESS_TEXT" == "true" && ( "$compile_count" -eq 1 || $(( compile_count % 12 )) -eq 0 ) ]]; then
                echo "[paithosh] Building ${display_name} (${krate})..."
            fi
        elif [[ "$ln" =~ ^[[:space:]]*Finished[[:space:]]+ ]]; then
            if [[ -n "$STAGE_RANGE" && "$phase" != "finished" ]]; then
                phase="finished"
                local fin_pct=$(( e_pct - 1 ))
                [[ "$fin_pct" -lt "$s_pct" ]] && fin_pct="$e_pct"
                printf 'STAGE|%s|Finalizing %s...\n' "$fin_pct" "$display_name"
            fi
        fi
    done < "$fifo"

    local rc=0
    wait "$cargo_pid" || rc=$?
    rm -f "$fifo"
    return "$rc"
}

ensure_local_symlink() {
    local bin_path="$1"
    local bin_name="$2"
    if [[ "$bin_name" == "paithosh-installer" ]]; then
        chmod +x "$bin_path"
        return 0
    fi
    local local_bin="${HOME:-/tmp}/.local/bin"
    mkdir -p "$local_bin"
    chmod +x "$bin_path"
    ln -sf "$bin_path" "${local_bin}/${bin_name}"
}

build_one_crate() {
    local crate_rel="$1"
    local bin_name="$2"
    local display_name="$3"
    local s_pct="$4"
    local e_pct="$5"

    local crate_dir="${REPO_ROOT}/${crate_rel}"
    local manifest="${crate_dir}/Cargo.toml"
    if [[ ! -f "$manifest" ]]; then
        return 0
    fi

    local target_dir="${crate_dir}/target"
    local bin_path="${target_dir}/release/${bin_name}"
    local stamp_path="${target_dir}/release/.paithosh-build-stamp"

    local cur_fp extra_csv=""
    [[ "$crate_rel" == "backend" ]] && extra_csv="shell/commands.json"
    [[ "$crate_rel" == "paisho" ]] && extra_csv="paisho/blackspace/alert-9note.wav"
    cur_fp="$(compute_fingerprint "$crate_dir" "$RUSTC_VER" "$extra_csv")"

    local bin_valid="false"
    if [[ -f "$bin_path" && -x "$bin_path" && -s "$bin_path" ]] && "$bin_path" --help >/dev/null 2>&1; then
        bin_valid="true"
    fi

    local saved_fp=""
    if [[ -f "$stamp_path" ]]; then
        saved_fp="$(tr -d ' \t\r\n' < "$stamp_path" 2>/dev/null || true)"
    fi

    local need_build="false"
    if [[ "$FORCE_BUILD" == "true" ]]; then
        need_build="true"
    elif [[ "$bin_valid" != "true" ]]; then
        need_build="true"
    elif [[ "$saved_fp" != "$cur_fp" ]]; then
        need_build="true"
    elif [[ "$bin_path" -nt "$stamp_path" ]]; then
        need_build="true"
    fi

    if [[ "$need_build" != "true" ]]; then
        ensure_local_symlink "$bin_path" "$bin_name"
        if [[ "$QUIET_OK" != "true" ]]; then
            echo "[paithosh] ${bin_name} binary is up to date (${bin_path})"
        fi
        return 0
    fi

    # Check target dir writability for unprivileged users before invoking cargo
    if [[ "$EUID" -ne 0 ]]; then
        local chk_dir
        for chk_dir in "$target_dir" "${target_dir}/release" "${target_dir}/release/deps" "${target_dir}/release/incremental" "${target_dir}/release/.fingerprint"; do
            if [[ -e "$chk_dir" && ! -w "$chk_dir" ]]; then
                echo "error: ${chk_dir} is not writable (likely root-owned from sudo install); run: sudo chown -R \"\$USER:\" \"${target_dir}\"" >&2
                return 1
            fi
        done
    fi

    local log_file
    log_file="$(mktemp /tmp/paithosh-build-log.XXXXXX)"
    _CLEANUP_PATHS+=("$log_file")

    local rc=0
    run_cargo_for_crate "$crate_dir" "$display_name" "$log_file" "$s_pct" "$e_pct" || rc=$?
    if [[ "$rc" -ne 0 ]]; then
        if [[ "$rc" -eq 124 ]]; then
            echo "error: Cargo build for ${bin_name} timed out after ${PAITHOSH_CARGO_TIMEOUT:-600}s" >&2
        else
            local err_line
            err_line="$(extract_cargo_error "$log_file" || true)"
            if [[ -n "$err_line" ]]; then
                echo "$err_line" >&2
            else
                echo "error: Failed to build ${bin_name} (cargo exit ${rc})" >&2
            fi
        fi
        rm -f "$log_file"
        return 1
    fi
    rm -f "$log_file"

    if [[ ! -f "$bin_path" || ! -x "$bin_path" ]] || ! "$bin_path" --help >/dev/null 2>&1; then
        echo "error: Built ${bin_name} binary at ${bin_path} failed --help check" >&2
        return 1
    fi

    ensure_local_symlink "$bin_path" "$bin_name"
    local tmp_stamp="${stamp_path}.tmp.$$"
    printf '%s\n' "$cur_fp" > "$tmp_stamp"
    mv -f "$tmp_stamp" "$stamp_path"
    if [[ -n "$STAGE_RANGE" ]]; then
        printf 'STAGE|%s|%s ready\n' "$e_pct" "$display_name"
    fi
    echo "[paithosh] Built ${bin_name} -> ${bin_path} (symlinked ${HOME:-/tmp}/.local/bin/${bin_name})"
    return 0
}

S_PAITHOSH=10
E_PAITHOSH=75
S_PAISHO=75
E_PAISHO=95
if [[ "$STAGE_RANGE" == *:* ]]; then
    S_ALL="${STAGE_RANGE%%:*}"
    E_ALL="${STAGE_RANGE#*:}"
    if [[ "$TARGET" == "all" ]]; then
        MID=$(( S_ALL + (E_ALL - S_ALL) * 75 / 100 ))
        S_PAITHOSH="$S_ALL"
        E_PAITHOSH="$MID"
        S_PAISHO="$MID"
        E_PAISHO="$E_ALL"
    else
        S_PAITHOSH="$S_ALL"
        E_PAITHOSH="$E_ALL"
        S_PAISHO="$S_ALL"
        E_PAISHO="$E_ALL"
    fi
fi

if [[ "$TARGET" == "paithosh" ]]; then
    build_one_crate "backend" "paithosh" "core backend" "$S_PAITHOSH" "$E_PAITHOSH"
elif [[ "$TARGET" == "installer" ]]; then
    build_one_crate "installer/gui" "paithosh-installer" "GUI installer" "$S_PAITHOSH" "$E_PAITHOSH"
elif [[ "$TARGET" == "paisho" ]]; then
    if [[ -f "${REPO_ROOT}/paisho/compositor/Cargo.toml" ]]; then
        PAISHO_SPAN=$(( E_PAISHO - S_PAISHO ))
        MID_PAISHO="$E_PAISHO"
        if [[ "$PAISHO_SPAN" -gt 1 ]]; then
            STEP_P=$(( PAISHO_SPAN / 10 ))
            [[ "$STEP_P" -lt 1 ]] && STEP_P=1
            MID_PAISHO=$(( S_PAISHO + STEP_P ))
            [[ "$MID_PAISHO" -ge "$E_PAISHO" ]] && MID_PAISHO=$(( E_PAISHO - 1 ))
        fi
        build_one_crate "paisho" "paisho" "session supervisor" "$S_PAISHO" "$MID_PAISHO"
        build_one_crate "paisho/compositor" "paisho-compositor" "Blackspace compositor" "$MID_PAISHO" "$E_PAISHO"
    else
        build_one_crate "paisho" "paisho" "session supervisor" "$S_PAISHO" "$E_PAISHO"
    fi
else
    build_one_crate "backend" "paithosh" "core backend" "$S_PAITHOSH" "$E_PAITHOSH"
    if [[ -f "${REPO_ROOT}/paisho/compositor/Cargo.toml" ]]; then
        PAISHO_SPAN=$(( E_PAISHO - S_PAISHO ))
        MID_PAISHO="$E_PAISHO"
        if [[ "$PAISHO_SPAN" -gt 1 ]]; then
            STEP_P=$(( PAISHO_SPAN / 10 ))
            [[ "$STEP_P" -lt 1 ]] && STEP_P=1
            MID_PAISHO=$(( S_PAISHO + STEP_P ))
            [[ "$MID_PAISHO" -ge "$E_PAISHO" ]] && MID_PAISHO=$(( E_PAISHO - 1 ))
        fi
        build_one_crate "paisho" "paisho" "session supervisor" "$S_PAISHO" "$MID_PAISHO"
        build_one_crate "paisho/compositor" "paisho-compositor" "Blackspace compositor" "$MID_PAISHO" "$E_PAISHO"
    else
        build_one_crate "paisho" "paisho" "session supervisor" "$S_PAISHO" "$E_PAISHO"
    fi
fi
