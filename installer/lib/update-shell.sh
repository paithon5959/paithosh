#!/usr/bin/env bash
set -euo pipefail

# Self-contained Paithosh updater.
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
        if [[ -f "${repo}/paisho/compositor/Cargo.toml" ]]; then
            local cbin="${repo}/paisho/compositor/target/release/paisho-compositor"
            if [[ ! -x "$cbin" ]] || [[ -n "$(find "${repo}/paisho/compositor/src" "${repo}/paisho/compositor/Cargo.toml" -newer "$cbin" 2>/dev/null | head -n1)" ]]; then
                printf 'STAGE|82|Building fallback compositor...\n'
                local clog rc=0
                clog="$(mktemp /tmp/paithosh-fb-comp.XXXXXX)"
                timeout "${PAITHOSH_CARGO_TIMEOUT:-600}" cargo build --release --locked --manifest-path "${repo}/paisho/compositor/Cargo.toml" >"$clog" 2>&1 || rc=$?
                if [[ "$rc" -ne 0 ]]; then
                    local cerr
                    cerr="$(grep -E -m1 'error(\[E[0-9]+\])?:|linker .* not found' "$clog" 2>/dev/null || tail -n1 "$clog" 2>/dev/null || true)"
                    cat "$clog" >&2 || true
                    rm -f "$clog"
                    echo "PAISHO_BUILD_WARN=1"
                    [[ -n "$cerr" ]] && printf 'PAISHO_BUILD_ERR=%s\n' "${cerr//$'\r'/}"
                    return 0
                fi
                rm -f "$clog"
            fi
            if [[ -x "$cbin" ]]; then
                chmod +x "$cbin"
                ln -sf "$cbin" "${HOME:-/tmp}/.local/bin/paisho-compositor"
            fi
        fi
    }

    local fetch_timeout="${PAITHOSH_GIT_TIMEOUT:-30}"
    local unshallow_timeout="${PAITHOSH_GIT_UNSHALLOW_TIMEOUT:-${PAITHOSH_GIT_TIMEOUT:-60}}"

    printf 'STAGE|10|Checking repository...\n'
    if ! git -C "$dir" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        echo "error: Not a git repository" >&2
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

    local branch remote=""
    branch="$(git -C "$dir" symbolic-ref --short HEAD 2>/dev/null || true)"
    if [[ -n "$branch" ]]; then
        remote="$(git -C "$dir" config "branch.${branch}.remote" 2>/dev/null || true)"
    fi
    if [[ -z "$remote" ]] || ! git -C "$dir" remote get-url "$remote" >/dev/null 2>&1; then
        if git -C "$dir" remote get-url origin >/dev/null 2>&1; then
            remote="origin"
        else
            remote="$(git -C "$dir" remote 2>/dev/null | head -n1 || true)"
        fi
    fi
    if [[ -z "$remote" ]] || ! git -C "$dir" remote get-url "$remote" >/dev/null 2>&1; then
        echo "error: No git remote configured in repository" >&2
        return 1
    fi

    run_git_fetch() {
        local err_file rc=0
        err_file="$(mktemp /tmp/paithosh-fetch-err.XXXXXX)"
        GIT_TERMINAL_PROMPT=0 timeout "$fetch_timeout" git -C "$dir" fetch "$@" "$remote" 2>"$err_file" || rc=$?
        if [[ "$rc" -eq 124 ]]; then
            rm -f "$err_file"
            echo "error: Timed out fetching updates from ${remote}" >&2
            return 1
        fi
        if [[ "$rc" -ne 0 ]]; then
            if [[ -s "$err_file" ]]; then
                cat "$err_file" >&2 || true
            else
                echo "error: Failed to fetch updates from ${remote}" >&2
            fi
            rm -f "$err_file"
            return 1
        fi
        rm -f "$err_file"
        return 0
    }

    has_in_progress_git_op() {
        [[ -f "${git_dir}/MERGE_HEAD" \
            || -d "${git_dir}/rebase-merge" \
            || -d "${git_dir}/rebase-apply" \
            || -f "${git_dir}/CHERRY_PICK_HEAD" \
            || -f "${git_dir}/REVERT_HEAD" \
            || -f "${git_dir}/BISECT_LOG" ]]
    }

    abort_in_progress_git_ops() {
        if [[ -d "${git_dir}/rebase-merge" || -d "${git_dir}/rebase-apply" ]]; then
            git -C "$dir" rebase --abort >/dev/null 2>&1 || rm -rf "${git_dir}/rebase-merge" "${git_dir}/rebase-apply"
        fi
        if [[ -f "${git_dir}/MERGE_HEAD" ]]; then
            git -C "$dir" merge --abort >/dev/null 2>&1 || rm -f "${git_dir}/MERGE_HEAD" "${git_dir}/MERGE_MSG" "${git_dir}/MERGE_MODE"
        fi
        if [[ -f "${git_dir}/CHERRY_PICK_HEAD" ]]; then
            git -C "$dir" cherry-pick --abort >/dev/null 2>&1 || rm -f "${git_dir}/CHERRY_PICK_HEAD"
        fi
        if [[ -f "${git_dir}/REVERT_HEAD" ]]; then
            git -C "$dir" revert --abort >/dev/null 2>&1 || rm -f "${git_dir}/REVERT_HEAD"
        fi
        if [[ -f "${git_dir}/BISECT_LOG" ]]; then
            git -C "$dir" bisect reset >/dev/null 2>&1 || rm -f "${git_dir}/BISECT_LOG" "${git_dir}/BISECT_START" "${git_dir}/BISECT_NAMES" "${git_dir}/BISECT_RUN" "${git_dir}/BISECT_TERMS" "${git_dir}/BISECT_HEAD" "${git_dir}/BISECT_EXPECTED_REV"
        fi
    }

    printf 'STAGE|25|Fetching latest changes...\n'
    if [[ "$(git -C "$dir" rev-parse --is-shallow-repository 2>/dev/null || echo false)" == "true" ]]; then
        GIT_TERMINAL_PROMPT=0 timeout "$unshallow_timeout" git -C "$dir" fetch --unshallow --tags --force --quiet "$remote" 2>/dev/null || true
    fi

    local target="" target_branch="" target_commit=""
    local manifest_tmp=""
    local native_release_py="${dir}/installer/lib/native-release.py"
    local labwc_cap="2026.12.21.1"
    local running_wm="${PAISHO_COMPOSITOR:-}"
    running_wm="${running_wm,,}"
    local xdg_desk="${XDG_CURRENT_DESKTOP:-}"
    if [[ -z "$running_wm" && -n "${LABWC_PID:-}" ]]; then
        running_wm="labwc"
    elif [[ -z "$running_wm" && "${xdg_desk,,}" == *labwc* ]]; then
        running_wm="labwc"
    fi
    if [[ "$running_wm" == "labwc" ]]; then
        run_git_fetch --tags --force --prune --quiet || return 1
        if ! git -C "$dir" rev-parse --verify "${labwc_cap}^{commit}" >/dev/null 2>&1; then
            echo "error: Labwc final release tag ${labwc_cap} not found" >&2
            return 1
        fi
        target="$labwc_cap"
        target_commit="$(git -C "$dir" rev-parse "${labwc_cap}^{commit}")"
        stream="release"
        printf 'STAGE|30|Labwc capped at final release %s...\n' "$labwc_cap"
    else
        local manifest_commit="" manifest_tag="" use_manifest=0 manifest_fallback_local=0
        if [[ -f "$native_release_py" ]]; then
            manifest_tmp="$(mktemp /tmp/paithosh-manifest.XXXXXX.json)"
            local m_out="" m_err_file m_rc=0
            m_err_file="$(mktemp /tmp/paithosh-manifest-err.XXXXXX)"
            m_out="$(python3 "$native_release_py" manifest --repo "$dir" --stream "$stream" --remote "$remote" --out "$manifest_tmp" --kv 2>"$m_err_file")" || m_rc=$?
            if [[ "$m_rc" -eq 0 ]]; then
                use_manifest=1
                while IFS='=' read -r mk mv; do
                    case "$mk" in
                        MANIFEST_COMMIT) manifest_commit="$mv" ;;
                        MANIFEST_TAG) manifest_tag="$mv" ;;
                    esac
                done <<< "$m_out"
            elif [[ "$m_rc" -eq 3 ]]; then
                # Non-GitHub remote (e.g. local file:// test repo) without PAITHOSH_RELEASE_BASE_URL
                rm -f "$manifest_tmp"
                manifest_tmp=""
            else
                if [[ -s "$m_err_file" ]]; then
                    cat "$m_err_file" >&2 || true
                else
                    echo "error: Failed to fetch published ${stream} build manifest" >&2
                fi
                rm -f "$m_err_file" "$manifest_tmp"
                manifest_tmp=""
                if command -v cargo >/dev/null 2>&1; then
                    echo "warning: Falling back to local cargo build" >&2
                    manifest_fallback_local=1
                else
                    return 1
                fi
            fi
            rm -f "$m_err_file"
        fi

        if [[ "$stream" == "release" ]]; then
            run_git_fetch --tags --force --prune --quiet || { rm -f "${manifest_tmp:-}"; return 1; }
            if [[ "$use_manifest" -eq 1 && -n "$manifest_tag" ]]; then
                if ! git -C "$dir" rev-parse --verify "${manifest_tag}^{commit}" >/dev/null 2>&1; then
                    echo "error: Published release tag ${manifest_tag} not found in repository" >&2
                    rm -f "${manifest_tmp:-}"
                    return 1
                fi
                target="$manifest_tag"
                target_commit="$(git -C "$dir" rev-parse "${manifest_tag}^{commit}")"
                if [[ -n "$manifest_commit" && "$target_commit" != "$manifest_commit" ]]; then
                    echo "error: Release tag ${manifest_tag} commit mismatch against published manifest" >&2
                    rm -f "${manifest_tmp:-}"
                    return 1
                fi
            else
                local latest_tag
                latest_tag="$(git -C "$dir" tag -l '[0-9][0-9][0-9][0-9].[0-9][0-9].[0-9][0-9]*' --sort=-v:refname 2>/dev/null | head -n1 || true)"
                [[ -z "$latest_tag" ]] && latest_tag="$(git -C "$dir" tag -l 'v*' --sort=-v:refname 2>/dev/null | head -n1 || true)"
                [[ -z "$latest_tag" ]] && latest_tag="$(git -C "$dir" tag -l --sort=-v:refname 2>/dev/null | head -n1 || true)"
                if [[ -z "$latest_tag" ]] || ! git -C "$dir" rev-parse --verify "${latest_tag}^{commit}" >/dev/null 2>&1; then
                    echo "error: No release tags found in repository" >&2
                    rm -f "${manifest_tmp:-}"
                    return 1
                fi
                target="$latest_tag"
                target_commit="$(git -C "$dir" rev-parse "${latest_tag}^{commit}")"
            fi
        else
            run_git_fetch --prune --quiet || { rm -f "${manifest_tmp:-}"; return 1; }
            local head_ref=""
            if git -C "$dir" rev-parse --verify "${remote}/HEAD" >/dev/null 2>&1; then
                head_ref="$(git -C "$dir" symbolic-ref --short "refs/remotes/${remote}/HEAD" 2>/dev/null || true)"
                if [[ -n "$head_ref" ]] && git -C "$dir" rev-parse --verify "${head_ref}^{commit}" >/dev/null 2>&1; then
                    target="$head_ref"
                    target_branch="${head_ref#${remote}/}"
                fi
            fi
            if [[ -z "$target" ]] && git -C "$dir" rev-parse --verify "${remote}/master^{commit}" >/dev/null 2>&1; then
                target_branch="master"
                target="${remote}/master"
            elif [[ -z "$target" ]] && git -C "$dir" rev-parse --verify "${remote}/main^{commit}" >/dev/null 2>&1; then
                target_branch="main"
                target="${remote}/main"
            fi
            if [[ -z "$target" ]]; then
                echo "error: Remote default branch not found on $remote" >&2
                rm -f "${manifest_tmp:-}"
                return 1
            fi
            if [[ "$use_manifest" -eq 1 && -n "$manifest_commit" ]]; then
                if ! git -C "$dir" rev-parse --verify "${manifest_commit}^{commit}" >/dev/null 2>&1; then
                    GIT_TERMINAL_PROMPT=0 timeout "$fetch_timeout" git -C "$dir" fetch --quiet "$remote" "$manifest_commit" 2>/dev/null || true
                fi
                if ! git -C "$dir" rev-parse --verify "${manifest_commit}^{commit}" >/dev/null 2>&1; then
                    echo "error: Published build commit ${manifest_commit:0:7} not found in repository" >&2
                    rm -f "${manifest_tmp:-}"
                    return 1
                fi
                target="$manifest_commit"
                target_commit="$manifest_commit"
            else
                target_commit="$(git -C "$dir" rev-parse "${target}^{commit}")"
            fi
        fi
    fi

    hard_reset_to_target() {
        printf 'STAGE|42|Resetting local repository changes...\n'
        abort_in_progress_git_ops
        git -C "$dir" clean -ffd --quiet -e backend/target -e paisho/target -e paisho/compositor/target -e installer/gui/target 2>/dev/null || true
        git -C "$dir" reset --hard --quiet 2>/dev/null || true
        git -C "$dir" clean -ffd --quiet -e backend/target -e paisho/target -e paisho/compositor/target -e installer/gui/target 2>/dev/null || true
        if [[ "$stream" == "release" ]]; then
            git -C "$dir" checkout --force --detach --quiet "$target"
            git -C "$dir" reset --hard --quiet "$target"
        else
            git -C "$dir" checkout --force -B "$target_branch" "$target" --quiet
            git -C "$dir" reset --hard --quiet "$target"
            git -C "$dir" branch --set-upstream-to="${remote}/${target_branch}" "$target_branch" >/dev/null 2>&1 || true
        fi
        git -C "$dir" clean -ffd --quiet -e backend/target -e paisho/target -e paisho/compositor/target -e installer/gui/target
        local cur_head
        cur_head="$(git -C "$dir" rev-parse HEAD 2>/dev/null || true)"
        if [[ "$cur_head" != "$target_commit" ]] || ! git -C "$dir" diff --quiet || ! git -C "$dir" diff --cached --quiet; then
            echo "error: Failed to reset repository to ${target}" >&2
            return 1
        fi
        echo "REPO_HARD_RESET=1"
        return 0
    }

    local need_reset=0
    if has_in_progress_git_op; then
        need_reset=1
    elif [[ -n "$(git -C "$dir" status --porcelain 2>/dev/null || echo dirty)" ]]; then
        need_reset=1
    fi

    if [[ "$need_reset" -eq 0 ]]; then
        if [[ "$stream" == "release" ]]; then
            printf 'STAGE|45|Switching to release %s...\n' "$target"
            git -C "$dir" checkout --detach --quiet "$target" 2>/dev/null || need_reset=1
        else
            printf 'STAGE|45|Applying updates...\n'
            if [[ "$branch" != "$target_branch" ]]; then
                if git -C "$dir" show-ref --verify --quiet "refs/heads/${target_branch}"; then
                    git -C "$dir" checkout --quiet "$target_branch" 2>/dev/null || need_reset=1
                else
                    git -C "$dir" checkout --quiet -b "$target_branch" "$target" 2>/dev/null || need_reset=1
                fi
            fi
            if [[ "$need_reset" -eq 0 ]]; then
                GIT_TERMINAL_PROMPT=0 timeout "$fetch_timeout" git -C "$dir" merge --ff-only --quiet "$target" 2>/dev/null || need_reset=1
            fi
        fi
        if [[ "$need_reset" -eq 0 ]]; then
            local cur_head
            cur_head="$(git -C "$dir" rev-parse HEAD 2>/dev/null || true)"
            [[ "$cur_head" != "$target_commit" ]] && need_reset=1
        fi
    fi

    if [[ "$need_reset" -eq 1 ]]; then
        hard_reset_to_target || return 1
    fi

    printf 'BRANCH=%s\nLOCAL=%s\nCUR_TAG=%s\n' \
        "$(git -C "$dir" symbolic-ref --short HEAD 2>/dev/null || echo HEAD)" \
        "$(git -C "$dir" rev-parse --short HEAD 2>/dev/null || echo '')" \
        "$(git -C "$dir" describe --tags --exact-match HEAD 2>/dev/null || echo '')"

    # Snapshot paisho / paisho-compositor hashes before build to detect supervisor changes
    local pbin="${dir}/paisho/target/release/paisho"
    local cbin="${dir}/paisho/compositor/target/release/paisho-compositor"
    local paisho_hash_before="" comp_hash_before=""
    [[ -f "$pbin" ]] && paisho_hash_before="$(sha256sum "$pbin" 2>/dev/null | awk '{print $1}' || true)"
    [[ -f "$cbin" ]] && comp_hash_before="$(sha256sum "$cbin" 2>/dev/null | awk '{print $1}' || true)"

    # Install prebuilt (or fallback-built) Rust binaries BEFORE sync-hypr.sh so hypr-diff uses the updated paithosh binary!
    local need_cargo=0
    local build_script="${dir}/installer/lib/build-native.sh"
    local -a bn_extra_args=(--stream "$stream")
    [[ -n "$manifest_tmp" && -f "$manifest_tmp" ]] && bn_extra_args+=(--manifest-file "$manifest_tmp")
    [[ "${manifest_fallback_local:-0}" -eq 1 ]] && bn_extra_args+=(--local-only)
    if [[ -f "$build_script" ]]; then
        if [[ -f "${dir}/backend/Cargo.toml" ]]; then
            local b_err_file b_rc=0
            b_err_file="$(mktemp /tmp/paithosh-build-err.XXXXXX)"
            bash "$build_script" --repo-root "$dir" --target paithosh "${bn_extra_args[@]}" --stage-range 55:75 --quiet-ok 2>"$b_err_file" || b_rc=$?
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
            bash "$build_script" --repo-root "$dir" --target paisho "${bn_extra_args[@]}" --stage-range 75:82 --quiet-ok 2>"$p_err_file" || p_rc=$?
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
    [[ -n "$manifest_tmp" ]] && rm -f "$manifest_tmp"

    local active_wm="hyprland"
    local session_json="${XDG_CONFIG_HOME:-$HOME/.config}/paithosh/session.json"
    if [[ -f "$session_json" ]]; then
        active_wm="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("compositor","hyprland"))' "$session_json" 2>/dev/null || echo hyprland)"
        active_wm="${active_wm,,}"
    fi
    if [[ "$active_wm" == "mangowm" ]]; then
        if [[ -f "${dir}/installer/lib/wm/${active_wm}.sh" ]]; then
            printf 'STAGE|86|Syncing %s config...\n' "$active_wm"
            bash "${dir}/installer/lib/wm/${active_wm}.sh" sync update --repo-root "$dir" || echo "HYPR_SYNC_WARN=1"
        fi
    elif [[ -f "${dir}/installer/lib/sync-hypr.sh" ]]; then
        printf 'STAGE|86|Syncing Hyprland config...\n'
        bash "${dir}/installer/lib/sync-hypr.sh" --repo-root "$dir" --mode update || echo "HYPR_SYNC_WARN=1"
    fi

    # Auto-sync already-installed internal modules when dependencies are satisfied (zero pkexec)
    local bbin="${dir}/backend/target/release/paithosh"
    if [[ -x "$bbin" ]] && "$bbin" __internal software --help >/dev/null 2>&1; then
        printf 'STAGE|90|Syncing installed modules...\n'
        local mod_json
        mod_json="$("$bbin" __internal software modules --repo "$dir" 2>/dev/null || echo "[]")"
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
    if os.path.realpath(cat_dir) == os.path.realpath(inst_dir):
        continue
    if missing:
        pending_deps.append(mid)
        continue
    if m.get("updateAvailable") or tree_signature(cat_dir) != tree_signature(inst_dir):
        r = subprocess.run(
            [bbin, "__internal", "software", "install", "--source", "modules", mid, "--no-deps", "--repo", repo_root],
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

    # Combined single privileged sync: SDDM theme + /usr/local/bin/{paisho,paisho-compositor} + /usr/local/bin/paithosh symlink
    local sys_bin_dir="${PAITHOSH_SYS_BIN_DIR:-/usr/local/bin}"
    local sddm_dir="${PAITHOSH_SDDM_SYS_DIR:-/usr/share/sddm/themes/paithosh}"
    local sys_paisho="${sys_bin_dir}/paisho"
    local sys_comp="${sys_bin_dir}/paisho-compositor"
    local sys_paithosh="${sys_bin_dir}/paithosh"

    local need_sddm=0 need_sys_paisho=0 need_sys_comp=0 need_sys_paithosh=0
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
    if [[ -x "$cbin" ]] && ! cmp -s "$cbin" "$sys_comp" 2>/dev/null; then
        need_sys_comp=1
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

    if [[ "$need_sddm" -eq 1 || "$need_sys_paisho" -eq 1 || "$need_sys_comp" -eq 1 || "$need_sys_paithosh" -eq 1 ]]; then
        local sys_script='
set -eu
need_sddm="$1"; sddm_src="$2"; sddm_dst="$3"; target_user="$4"
need_paisho="$5"; pbin="$6"; sys_paisho="$7"
need_paithosh="$8"; bbin="$9"; sys_paithosh="${10}"
need_comp="${11}"; cbin="${12}"; sys_comp="${13}"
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
if [ "$need_comp" = "1" ]; then
    rm -f "$sys_comp"
    install -Dm755 "$cbin" "$sys_comp"
    if command -v restorecon >/dev/null 2>&1; then restorecon "$sys_comp" || true; fi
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
            [[ "$need_sys_comp" -eq 1 && ! -w "$sys_bin_dir" ]] && can_write_directly=0
            [[ "$need_sys_paithosh" -eq 1 && ! -w "$sys_bin_dir" ]] && can_write_directly=0
        fi

        if [[ "$can_write_directly" -eq 1 ]]; then
            printf 'STAGE|93|Syncing system binaries & login theme...\n'
            if ! sh -c "$sys_script" _ "$need_sddm" "${dir}/sddm/paithosh" "$sddm_dir" "$target_user" "$need_sys_paisho" "$pbin" "$sys_paisho" "$need_sys_paithosh" "$bbin" "$sys_paithosh" "$need_sys_comp" "$cbin" "$sys_comp"; then
                echo "SYS_SYNC_WARN=1"
            fi
        elif command -v pkexec >/dev/null 2>&1 && has_polkit_agent; then
            printf 'STAGE|93|Syncing system binaries & login theme...\n'
            if ! timeout 45 pkexec sh -c "$sys_script" _ "$need_sddm" "${dir}/sddm/paithosh" "$sddm_dir" "$target_user" "$need_sys_paisho" "$pbin" "$sys_paisho" "$need_sys_paithosh" "$bbin" "$sys_paithosh" "$need_sys_comp" "$cbin" "$sys_comp"; then
                echo "SYS_SYNC_WARN=1"
            fi
        else
            echo "SYS_SYNC_DEFERRED=1"
        fi
    fi

    local paisho_hash_after="" comp_hash_after=""
    [[ -f "$pbin" ]] && paisho_hash_after="$(sha256sum "$pbin" 2>/dev/null | awk '{print $1}' || true)"
    [[ -f "$cbin" ]] && comp_hash_after="$(sha256sum "$cbin" 2>/dev/null | awk '{print $1}' || true)"
    if [[ ( -n "$paisho_hash_after" && "$paisho_hash_after" != "$paisho_hash_before" ) \
       || ( -n "$comp_hash_after" && "$comp_hash_after" != "$comp_hash_before" ) \
       || "$need_sys_paisho" -eq 1 || "$need_sys_comp" -eq 1 ]]; then
        echo "PAISHO_UPDATED=1"
    fi

    if [[ -d "$sddm_dir" && -x "$bbin" ]]; then
        PAITHOSH_SDDM_SYS_DIR="$sddm_dir" "$bbin" __internal sync-sddm || true
    fi

    # Idempotently register paithosh:// URL scheme handler (user-level, zero root)
    if [[ -n "${HOME:-}" ]]; then
        local apps_dir="${HOME}/.local/share/applications"
        local url_desktop="${apps_dir}/paithosh-url.desktop"
        mkdir -p "$apps_dir"
        local url_entry='[Desktop Entry]
Type=Application
Name=Paithosh URL Handler
Exec=paithosh __internal open-url %u
NoDisplay=true
MimeType=x-scheme-handler/paithosh;'
        if [[ ! -f "$url_desktop" ]] || [[ "$(cat "$url_desktop" 2>/dev/null)" != "$url_entry" ]]; then
            printf '%s\n' "$url_entry" > "$url_desktop"
            command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$apps_dir" >/dev/null 2>&1 || true
        fi
        if command -v xdg-mime >/dev/null 2>&1; then
            local cur_handler
            cur_handler="$(xdg-mime query default x-scheme-handler/paithosh 2>/dev/null || true)"
            if [[ "$cur_handler" != "paithosh-url.desktop" ]]; then
                xdg-mime default paithosh-url.desktop x-scheme-handler/paithosh || true
            fi
        fi
    fi

    printf 'STAGE|98|Finalizing update...\n'
    echo "UPDATE_END=1"
    return 0
}

main "$@"
exit $?
