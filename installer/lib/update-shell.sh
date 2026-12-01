#!/usr/bin/env bash
set -euo pipefail

# Self-contained Paithosh Shell updater.
# Wrapped in main() so Bash parses the entire script into memory before git
# modifies files on disk during checkout/merge/reset.

main() {
    local dir="${1:-}"
    local stream="${2:-main}"

    if [[ -z "$dir" ]]; then
        echo "error: Missing repository directory argument" >&2
        return 2
    fi
    if [[ "$dir" != "/" ]]; then
        dir="${dir%/}"
        [[ -z "$dir" ]] && dir="/"
    fi
    stream="${stream,,}"
    [[ "$stream" != "release" ]] && stream="main"

    if [[ -n "${HOME:-}" ]]; then
        if [[ -d "${HOME}/.cargo/bin" && ":${PATH}:" != *":${HOME}/.cargo/bin:"* ]]; then
            export PATH="${HOME}/.cargo/bin:${PATH}"
        fi
        if [[ -d "${HOME}/.local/bin" && ":${PATH}:" != *":${HOME}/.local/bin:"* ]]; then
            export PATH="${HOME}/.local/bin:${PATH}"
        fi
    fi

    local target_user
    target_user="${SUDO_USER:-$(id -nu "${PKEXEC_UID:-$(id -u)}" 2>/dev/null || id -un)}"

    has_polkit_agent() {
        local uid
        uid="$(id -u)"
        pgrep -u "$uid" -x 'hyprpolkitagent|lxpolkit|xfce-polkit' >/dev/null 2>&1 && return 0
        pgrep -u "$uid" -f '(^|/)(hyprpolkitagent|polkit-gnome-authentication-agent-1|polkit-kde-authentication-agent-1|polkit-mate-authentication-agent-1|lxpolkit|xfce-polkit)($|[[:space:]])' >/dev/null 2>&1
    }

    fallback_build_native() {
        local repo="$1"
        if ! command -v cargo >/dev/null 2>&1; then
            echo "NEEDS_CARGO=1"
            return 0
        fi
        mkdir -p "${HOME:-/tmp}/.local/bin"
        if [[ -f "${repo}/backend/Cargo.toml" ]]; then
            local bbin="${repo}/backend/target/release/paithosh"
            if [[ ! -x "$bbin" ]] || [[ -n "$(find "${repo}/backend/src" "${repo}/backend/Cargo.toml" -newer "$bbin" 2>/dev/null | head -n1)" ]]; then
                printf 'STAGE|65|Building core backend...\n'
                local blog rc=0
                blog="$(mktemp /tmp/paithosh-fb-build.XXXXXX)"
                timeout "${PAITHOSH_CARGO_TIMEOUT:-600}" cargo build --release --locked --manifest-path "${repo}/backend/Cargo.toml" >"$blog" 2>&1 || rc=$?
                if [[ "$rc" -ne 0 ]]; then
                    local berr
                    berr="$(grep -E -m1 'error(\[E[0-9]+\])?:|linker .* not found' "$blog" 2>/dev/null || tail -n1 "$blog" 2>/dev/null || true)"
                    cat "$blog" >&2 || true
                    rm -f "$blog"
                    echo "PAITHOSH_BUILD_WARN=1"
                    [[ -n "$berr" ]] && printf 'PAITHOSH_BUILD_ERR=%s\n' "${berr//$'\r'/}"
                    return 0
                fi
                rm -f "$blog"
            fi
            if [[ -x "$bbin" ]]; then
                chmod +x "$bbin"
                ln -sf "$bbin" "${HOME:-/tmp}/.local/bin/paithosh"
            fi
        fi
        if [[ -f "${repo}/paisho/Cargo.toml" ]]; then
            local pbin="${repo}/paisho/target/release/paisho"
            if [[ ! -x "$pbin" ]] || [[ -n "$(find "${repo}/paisho/src" "${repo}/paisho/Cargo.toml" -newer "$pbin" 2>/dev/null | head -n1)" ]]; then
                printf 'STAGE|78|Building session supervisor...\n'
                local plog rc=0
                plog="$(mktemp /tmp/paithosh-fb-paisho.XXXXXX)"
                timeout "${PAITHOSH_CARGO_TIMEOUT:-600}" cargo build --release --locked --manifest-path "${repo}/paisho/Cargo.toml" >"$plog" 2>&1 || rc=$?
                if [[ "$rc" -ne 0 ]]; then
                    local perr
                    perr="$(grep -E -m1 'error(\[E[0-9]+\])?:|linker .* not found' "$plog" 2>/dev/null || tail -n1 "$plog" 2>/dev/null || true)"
                    cat "$plog" >&2 || true
                    rm -f "$plog"
                    echo "PAISHO_BUILD_WARN=1"
                    [[ -n "$perr" ]] && printf 'PAISHO_BUILD_ERR=%s\n' "${perr//$'\r'/}"
                    return 0
                fi
                rm -f "$plog"
            fi
            if [[ -x "$pbin" ]]; then
                chmod +x "$pbin"
                ln -sf "$pbin" "${HOME:-/tmp}/.local/bin/paisho"
            fi
        fi
    }

    printf 'STAGE|10|Checking repository...\n'
    if ! git -C "$dir" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        echo "Not a git repository" >&2
        return 1
    fi

    local git_dir
    git_dir="$(git -C "$dir" rev-parse --git-dir 2>/dev/null || true)"
    case "$git_dir" in
        /*) ;;
        *) git_dir="${dir}/${git_dir}" ;;
    esac

    if [[ ! -w "$dir" || ! -w "$git_dir" ]]; then
        echo "error: Repository directory is not writable by $(id -un)" >&2
        return 1
    fi
    if [[ -f "${git_dir}/index.lock" ]]; then
        echo "error: Stale git lock (${git_dir}/index.lock) — previous update was interrupted; remove it to retry" >&2
        return 1
    fi
    if [[ -f "${git_dir}/MERGE_HEAD" || -d "${git_dir}/rebase-merge" || -d "${git_dir}/rebase-apply" ]]; then
        echo "error: Unfinished git merge/rebase in repository blocks update" >&2
        return 1
    fi

    # Reset historically dirty SDDM file if tracked modifications exist from older versions
    git -C "$dir" checkout -- sddm/paithosh/theme.conf 2>/dev/null || true
    if ! git -C "$dir" diff --quiet || ! git -C "$dir" diff --cached --quiet; then
        echo "error: Local modifications in repository block update" >&2
        return 1
    fi

    local branch remote
    branch="$(git -C "$dir" symbolic-ref --short HEAD 2>/dev/null || true)"
    remote="$(git -C "$dir" config "branch.${branch}.remote" 2>/dev/null || echo origin)"
    git -C "$dir" remote get-url "$remote" >/dev/null 2>&1 || remote=origin

    printf 'STAGE|25|Fetching latest changes...\n'
    if [[ "$(git -C "$dir" rev-parse --is-shallow-repository 2>/dev/null || echo false)" == "true" ]]; then
        GIT_TERMINAL_PROMPT=0 timeout 60 git -C "$dir" fetch --unshallow --tags --force --quiet "$remote" 2>/dev/null || true
    fi

    if [[ "$stream" == "release" ]]; then
        GIT_TERMINAL_PROMPT=0 timeout 30 git -C "$dir" fetch --tags --force --prune --quiet "$remote"
        local latest_tag
        latest_tag="$(git -C "$dir" tag -l 'v*' --sort=-v:refname 2>/dev/null | head -n1 || true)"
        [[ -z "$latest_tag" ]] && latest_tag="$(git -C "$dir" tag -l --sort=-v:refname 2>/dev/null | head -n1 || true)"
        if [[ -z "$latest_tag" ]]; then
            echo "error: No release tags found in repository" >&2
            return 1
        fi
        printf 'STAGE|45|Switching to release %s...\n' "$latest_tag"
        git -C "$dir" checkout --quiet "$latest_tag"
    else
        GIT_TERMINAL_PROMPT=0 timeout 30 git -C "$dir" fetch --prune --quiet "$remote"
        local target="" target_branch="" head_ref=""
        if git -C "$dir" rev-parse --verify "${remote}/HEAD" >/dev/null 2>&1; then
            head_ref="$(git -C "$dir" symbolic-ref --short "refs/remotes/${remote}/HEAD" 2>/dev/null || true)"
            if [[ -n "$head_ref" ]] && git -C "$dir" rev-parse --verify "$head_ref" >/dev/null 2>&1; then
                target="$head_ref"
                target_branch="${head_ref#${remote}/}"
            fi
        fi
        if [[ -z "$target" ]] && git -C "$dir" rev-parse --verify "${remote}/master" >/dev/null 2>&1; then
            target_branch="master"
            target="${remote}/master"
        elif [[ -z "$target" ]] && git -C "$dir" rev-parse --verify "${remote}/main" >/dev/null 2>&1; then
            target_branch="main"
            target="${remote}/main"
        fi
        if [[ -z "$target" ]]; then
            echo "error: Remote default branch not found on $remote" >&2
            return 1
        fi

        printf 'STAGE|45|Applying updates...\n'
        if [[ "$branch" != "$target_branch" ]]; then
            if git -C "$dir" show-ref --verify --quiet "refs/heads/${target_branch}"; then
                git -C "$dir" checkout --quiet "$target_branch"
            else
                git -C "$dir" checkout --quiet -b "$target_branch" "$target"
            fi
        fi

        local merge_err_file
        merge_err_file="$(mktemp /tmp/paithosh-merge-err.XXXXXX)"
        if ! GIT_TERMINAL_PROMPT=0 timeout 30 git -C "$dir" merge --ff-only --quiet "$target" 2>"$merge_err_file"; then
            local merge_err
            merge_err="$(cat "$merge_err_file" 2>/dev/null || true)"
            rm -f "$merge_err_file"
            if grep -Eiq 'would be overwritten by merge|untracked working tree files' <<<"$merge_err"; then
                printf '%s\n' "$merge_err" >&2
                return 1
            fi
            git -C "$dir" reset --hard --quiet "$target"
        else
            rm -f "$merge_err_file"
        fi
    fi

    printf 'BRANCH=%s\nLOCAL=%s\nCUR_TAG=%s\n' \
        "$(git -C "$dir" symbolic-ref --short HEAD 2>/dev/null || echo HEAD)" \
        "$(git -C "$dir" rev-parse --short HEAD 2>/dev/null || echo '')" \
        "$(git -C "$dir" describe --tags --exact-match HEAD 2>/dev/null || echo '')"

    # Build Rust binaries BEFORE sync-hypr.sh so hypr-diff uses the updated paithosh binary!
    local need_cargo=0
    local build_script="${dir}/installer/lib/build-native.sh"
    if [[ -f "$build_script" ]]; then
        if [[ -f "${dir}/backend/Cargo.toml" ]]; then
            local b_err_file b_rc=0
            b_err_file="$(mktemp /tmp/paithosh-build-err.XXXXXX)"
            bash "$build_script" --repo-root "$dir" --target paithosh --stage-range 55:75 --quiet-ok 2>"$b_err_file" || b_rc=$?
            if [[ "$b_rc" -eq 10 ]]; then
                need_cargo=1
                echo "NEEDS_CARGO=1"
            elif [[ "$b_rc" -ne 0 ]]; then
                local b_msg
                b_msg="$(tail -n1 "$b_err_file" 2>/dev/null | tr '\r' ' ' || true)"
                cat "$b_err_file" >&2 || true
                echo "PAITHOSH_BUILD_WARN=1"
                [[ -n "$b_msg" ]] && printf 'PAITHOSH_BUILD_ERR=%s\n' "$b_msg"
            fi
            rm -f "$b_err_file"
        fi
        if [[ "$need_cargo" -eq 0 && -f "${dir}/paisho/Cargo.toml" ]]; then
            local p_err_file p_rc=0
            p_err_file="$(mktemp /tmp/paithosh-paisho-err.XXXXXX)"
            bash "$build_script" --repo-root "$dir" --target paisho --stage-range 75:82 --quiet-ok 2>"$p_err_file" || p_rc=$?
            if [[ "$p_rc" -eq 10 ]]; then
                need_cargo=1
                echo "NEEDS_CARGO=1"
            elif [[ "$p_rc" -ne 0 ]]; then
                local p_msg
                p_msg="$(tail -n1 "$p_err_file" 2>/dev/null | tr '\r' ' ' || true)"
                cat "$p_err_file" >&2 || true
                echo "PAISHO_BUILD_WARN=1"
                [[ -n "$p_msg" ]] && printf 'PAISHO_BUILD_ERR=%s\n' "$p_msg"
            fi
            rm -f "$p_err_file"
        fi
    elif [[ -f "${dir}/backend/Cargo.toml" || -f "${dir}/paisho/Cargo.toml" ]]; then
        fallback_build_native "$dir"
    fi

    if [[ -f "${dir}/installer/lib/sync-hypr.sh" ]]; then
        printf 'STAGE|86|Syncing Hyprland config...\n'
        bash "${dir}/installer/lib/sync-hypr.sh" --repo-root "$dir" --mode update || echo "HYPR_SYNC_WARN=1"
    fi

    # Auto-sync already-installed internal modules when dependencies are satisfied (zero pkexec)
    local bbin="${dir}/backend/target/release/paithosh"
    if [[ -x "$bbin" ]] && "$bbin" software --help >/dev/null 2>&1; then
        printf 'STAGE|90|Syncing installed modules...\n'
        local mod_json
        mod_json="$("$bbin" software modules --repo "$dir" 2>/dev/null || echo "[]")"
        python3 - "$bbin" "$dir" "$mod_json" <<'PY' || true
import json, os, stat, subprocess, sys

bbin, repo_root, raw_json = sys.argv[1:4]
try:
    mods = json.loads(raw_json or "[]")
except Exception:
    sys.exit(0)
if not isinstance(mods, list):
    sys.exit(0)

def tree_signature(root_dir):
    sig = []
    if not os.path.isdir(root_dir):
        return sig
    for base, dirs, files in os.walk(root_dir):
        dirs[:] = sorted(d for d in dirs if d != "__pycache__")
        for fn in sorted(files):
            if fn.endswith((".pyc", ".pyo")):
                continue
            full = os.path.join(base, fn)
            if not os.path.isfile(full):
                continue
            rel = os.path.relpath(full, root_dir).replace(os.sep, "/")
            try:
                with open(full, "rb") as f:
                    data = f.read()
                mode = stat.S_IMODE(os.stat(full).st_mode) & 0o111
            except OSError:
                continue
            sig.append((rel, mode, data))
    sig.sort(key=lambda x: x[0])
    return sig

synced = 0
pending_deps = []
for m in mods:
    if not isinstance(m, dict) or not m.get("installed"):
        continue
    mid = str(m.get("id") or "")
    cat_dir = str(m.get("catalogPath") or "")
    inst_dir = str(m.get("installDir") or "")
    missing = m.get("missingPackages") or []
    if not mid or not cat_dir or not inst_dir:
        continue
    if missing:
        pending_deps.append(mid)
        continue
    if m.get("updateAvailable") or tree_signature(cat_dir) != tree_signature(inst_dir):
        r = subprocess.run(
            [bbin, "software", "install", "--source", "modules", mid, "--no-deps", "--repo", repo_root],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        if r.returncode == 0:
            synced += 1

if synced > 0:
    print(f"MODULES_SYNCED={synced}")
if pending_deps:
    print("MODULES_PENDING_DEPS=" + ",".join(pending_deps))
PY
    fi

    # Combined single privileged sync: SDDM theme + /usr/local/bin/paisho + /usr/local/bin/paithosh symlink
    local sys_bin_dir="${PAITHOSH_SYS_BIN_DIR:-/usr/local/bin}"
    local sddm_dir="${PAITHOSH_SDDM_SYS_DIR:-/usr/share/sddm/themes/paithosh}"
    local pbin="${dir}/paisho/target/release/paisho"
    local sys_paisho="${sys_bin_dir}/paisho"
    local sys_paithosh="${sys_bin_dir}/paithosh"

    local need_sddm=0 need_sys_paisho=0 need_sys_paithosh=0
    if [[ -d "${dir}/sddm/paithosh" && -d "$sddm_dir" ]]; then
        if ! diff -rq -x PreviewHarness.qml -x theme.conf "${dir}/sddm/paithosh" "$sddm_dir" >/dev/null 2>&1; then
            need_sddm=1
        fi
    fi
    if [[ -x "$pbin" && ( -e "$sys_paisho" || -L "$sys_paisho" ) ]]; then
        if ! cmp -s "$pbin" "$sys_paisho" 2>/dev/null; then
            need_sys_paisho=1
        fi
    fi
    if [[ -x "$bbin" && ( -e "$sys_paithosh" || -L "$sys_paithosh" ) ]]; then
        if [[ ! -L "$sys_paithosh" ]]; then
            need_sys_paithosh=1
        else
            local cur_link want_link
            cur_link="$(readlink -f "$sys_paithosh" 2>/dev/null || true)"
            want_link="$(readlink -f "$bbin" 2>/dev/null || true)"
            if [[ -z "$cur_link" || "$cur_link" != "$want_link" ]]; then
                need_sys_paithosh=1
            fi
        fi
    fi

    if [[ "$need_sddm" -eq 1 || "$need_sys_paisho" -eq 1 || "$need_sys_paithosh" -eq 1 ]]; then
        local sys_script='
set -eu
need_sddm="$1"; sddm_src="$2"; sddm_dst="$3"; target_user="$4"
need_paisho="$5"; pbin="$6"; sys_paisho="$7"
need_paithosh="$8"; bbin="$9"; sys_paithosh="${10}"
if [ "$need_sddm" = "1" ]; then
    cp -r "$sddm_src/." "$sddm_dst/"
    rm -f "$sddm_dst/PreviewHarness.qml"
    chmod -R a+rX "$sddm_dst"
    [ -e "$sddm_dst/theme.conf" ] && chown "${target_user}:" "$sddm_dst/theme.conf" || true
    [ -e "$sddm_dst/assets" ] && chown -R "${target_user}:" "$sddm_dst/assets" || true
    if command -v restorecon >/dev/null 2>&1; then restorecon -RF "$sddm_dst" || true; fi
fi
if [ "$need_paisho" = "1" ]; then
    rm -f "$sys_paisho"
    install -Dm755 "$pbin" "$sys_paisho"
    if command -v restorecon >/dev/null 2>&1; then restorecon "$sys_paisho" || true; fi
fi
if [ "$need_paithosh" = "1" ]; then
    mkdir -p "$(dirname "$sys_paithosh")"
    ln -sfn "$bbin" "$sys_paithosh"
fi
'
        local can_write_directly=0
        if [[ "$EUID" -eq 0 ]]; then
            can_write_directly=1
        else
            can_write_directly=1
            [[ "$need_sddm" -eq 1 && ! -w "$sddm_dir" ]] && can_write_directly=0
            [[ "$need_sys_paisho" -eq 1 && ! -w "$sys_bin_dir" ]] && can_write_directly=0
            [[ "$need_sys_paithosh" -eq 1 && ! -w "$sys_bin_dir" ]] && can_write_directly=0
        fi

        if [[ "$can_write_directly" -eq 1 ]]; then
            printf 'STAGE|93|Syncing system binaries & login theme...\n'
            if ! sh -c "$sys_script" _ "$need_sddm" "${dir}/sddm/paithosh" "$sddm_dir" "$target_user" "$need_sys_paisho" "$pbin" "$sys_paisho" "$need_sys_paithosh" "$bbin" "$sys_paithosh"; then
                echo "SYS_SYNC_WARN=1"
            fi
        elif command -v pkexec >/dev/null 2>&1 && has_polkit_agent; then
            printf 'STAGE|93|Syncing system binaries & login theme...\n'
            if ! timeout 45 pkexec sh -c "$sys_script" _ "$need_sddm" "${dir}/sddm/paithosh" "$sddm_dir" "$target_user" "$need_sys_paisho" "$pbin" "$sys_paisho" "$need_sys_paithosh" "$bbin" "$sys_paithosh"; then
                echo "SYS_SYNC_WARN=1"
            fi
        else
            echo "SYS_SYNC_DEFERRED=1"
        fi
    fi

    if [[ -d "$sddm_dir" && -x "$bbin" ]]; then
        PAITHOSH_SDDM_SYS_DIR="$sddm_dir" "$bbin" sync-sddm || true
    fi

    printf 'STAGE|98|Finalizing update...\n'
    echo "UPDATE_END=1"
    return 0
}

main "$@"
exit $?
