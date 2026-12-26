#!/usr/bin/env bash
set -u

cmd_shell_check() {
    local dir="${1:-}"
    local stream="${2:-main}"
    git -C "$dir" rev-parse --is-inside-work-tree >/dev/null 2>&1 || { echo 'ERR=Not a git repository'; exit 1; }
    local branch local_hash cur_tag remote
    branch=$(git -C "$dir" symbolic-ref --short HEAD 2>/dev/null || echo HEAD)
    local_hash=$(git -C "$dir" rev-parse --short HEAD 2>/dev/null || echo '')
    cur_tag=$(git -C "$dir" describe --tags --exact-match HEAD 2>/dev/null || echo '')
    remote=$(git -C "$dir" config "branch.$branch.remote" 2>/dev/null || echo origin)
    git -C "$dir" remote get-url "$remote" >/dev/null 2>&1 || remote=origin
    if [ "$(git -C "$dir" rev-parse --is-shallow-repository 2>/dev/null || echo false)" = "true" ]; then
        GIT_TERMINAL_PROMPT=0 timeout 60 git -C "$dir" fetch --unshallow --tags --force --quiet "$remote" 2>/dev/null || true
    fi

    if [ "$stream" = "release" ]; then
        local m_commit='' m_tag='' m_changelog='' use_manifest=0 m_err m_rc m_out m_msg rc
        if [ -f "$dir/installer/lib/native-release.py" ]; then
            m_err=$(mktemp /tmp/paithosh-chk-m.XXXXXX)
            m_rc=0
            m_out=$(python3 "$dir/installer/lib/native-release.py" manifest --repo "$dir" --stream release --remote "$remote" --kv --with-changelog 2>"$m_err") || m_rc=$?
            if [ "$m_rc" -eq 0 ]; then
                use_manifest=1
                m_commit=$(printf '%s\n' "$m_out" | sed -n 's/^MANIFEST_COMMIT=//p' | head -n1)
                m_tag=$(printf '%s\n' "$m_out" | sed -n 's/^MANIFEST_TAG=//p' | head -n1)
                m_changelog=$(printf '%s\n' "$m_out" | sed -n 's/^CHANGELOG=//p')
            elif [ "$m_rc" -ne 3 ]; then
                m_msg=$(tail -n1 "$m_err" 2>/dev/null | sed 's/^error:[[:space:]]*//')
                rm -f "$m_err"
                echo "ERR=${m_msg:-Failed to check published release manifest}"
                exit 1
            fi
            rm -f "$m_err"
        fi
        rc=0
        GIT_TERMINAL_PROMPT=0 timeout "${PAITHOSH_GIT_TIMEOUT:-30}" git -C "$dir" fetch --tags --force --prune --quiet "$remote" 2>/dev/null || rc=$?
        [ "$rc" -eq 124 ] && { echo "ERR=Timed out fetching releases from $remote"; exit 1; }
        [ "$rc" -eq 0 ] || { echo "ERR=Failed to fetch releases from $remote"; exit 1; }
        local latest_tag
        if [ "$use_manifest" -eq 1 ] && [ -n "$m_tag" ]; then
            latest_tag="$m_tag"
            git -C "$dir" rev-parse --verify "${latest_tag}^{commit}" >/dev/null 2>&1 || { echo "ERR=Published release tag ${latest_tag} not found in repository"; exit 1; }
        else
            latest_tag=$(git -C "$dir" tag -l '[0-9][0-9][0-9][0-9].[0-9][0-9].[0-9][0-9]*' --sort=-v:refname 2>/dev/null | head -n1)
            [ -z "$latest_tag" ] && latest_tag=$(git -C "$dir" tag -l 'v*' --sort=-v:refname 2>/dev/null | head -n1)
            [ -z "$latest_tag" ] && latest_tag=$(git -C "$dir" tag -l --sort=-v:refname 2>/dev/null | head -n1)
            [ -n "$latest_tag" ] || { echo 'ERR=No release tags found in repository'; exit 1; }
        fi
        local head_full tag_full behind ahead summary
        head_full=$(git -C "$dir" rev-parse HEAD 2>/dev/null || echo '')
        tag_full=$(git -C "$dir" rev-parse "${latest_tag}^{commit}" 2>/dev/null || echo '')
        if [ "$head_full" = "$tag_full" ]; then
            behind=0
            ahead=0
        else
            behind=$(git -C "$dir" rev-list --count "HEAD..${latest_tag}" 2>/dev/null || echo 0)
            ahead=$(git -C "$dir" rev-list --count "${latest_tag}..HEAD" 2>/dev/null || echo 0)
        fi
        summary=''
        [ "$behind" -gt 0 ] 2>/dev/null && summary=$(git -C "$dir" log -1 --pretty=%s "$latest_tag" 2>/dev/null || echo '')
        printf 'BRANCH=%s\nLOCAL=%s\nCUR_TAG=%s\nTARGET=%s\nBEHIND=%s\nAHEAD=%s\nSUMMARY=%s\n' "$branch" "$local_hash" "$cur_tag" "$latest_tag" "$behind" "$ahead" "$summary"
        if ([ "$behind" -gt 0 ] || [ "$ahead" -gt 0 ]) 2>/dev/null; then
            if [ -n "$m_changelog" ]; then
                printf '%s\n' "$m_changelog" | sed 's/^/CHANGELOG=/'
            else
                local remote_url gh_body
                remote_url=$(git -C "$dir" remote get-url "$remote" 2>/dev/null || echo '')
                gh_body=$(python3 -c 'import json, re, sys, urllib.parse, urllib.request
url_raw, tag = sys.argv[1], sys.argv[2]
m = re.search(r"github\.com[:/]([^/]+/[^/]+?)(?:\.git)?/?$", url_raw.strip())
if not m: sys.exit(1)
api_url = "https://api.github.com/repos/" + m.group(1) + "/releases/tags/" + urllib.parse.quote(tag, safe="")
req = urllib.request.Request(api_url, headers={"Accept": "application/vnd.github+json", "User-Agent": "paithosh-shell"})
with urllib.request.urlopen(req, timeout=5) as resp:
    body = (json.loads(resp.read().decode("utf-8")).get("body") or "").strip()
if not body: sys.exit(1)
print(body)
' "$remote_url" "$latest_tag" 2>/dev/null || true)
                if [ -n "$gh_body" ]; then
                    printf '%s\n' "$gh_body" | sed 's/^/CHANGELOG=/'
                else
                    git -C "$dir" tag -l --format='%(contents)' "$latest_tag" 2>/dev/null | sed 's/^/CHANGELOG=/' || true
                fi
            fi
        fi
    else
        local m_commit='' use_manifest=0 m_err m_rc m_out m_msg rc
        if [ -f "$dir/installer/lib/native-release.py" ]; then
            m_err=$(mktemp /tmp/paithosh-chk-m.XXXXXX)
            m_rc=0
            m_out=$(python3 "$dir/installer/lib/native-release.py" manifest --repo "$dir" --stream main --remote "$remote" --kv 2>"$m_err") || m_rc=$?
            if [ "$m_rc" -eq 0 ]; then
                use_manifest=1
                m_commit=$(printf '%s\n' "$m_out" | sed -n 's/^MANIFEST_COMMIT=//p' | head -n1)
            elif [ "$m_rc" -ne 3 ]; then
                m_msg=$(tail -n1 "$m_err" 2>/dev/null | sed 's/^error:[[:space:]]*//')
                rm -f "$m_err"
                echo "ERR=${m_msg:-Failed to check published main build manifest}"
                exit 1
            fi
            rm -f "$m_err"
        fi
        rc=0
        GIT_TERMINAL_PROMPT=0 timeout "${PAITHOSH_GIT_TIMEOUT:-30}" git -C "$dir" fetch --prune --quiet "$remote" 2>/dev/null || rc=$?
        [ "$rc" -eq 124 ] && { echo "ERR=Timed out fetching from $remote"; exit 1; }
        [ "$rc" -eq 0 ] || { echo "ERR=Failed to fetch from $remote"; exit 1; }
        local target_label='' hr target_ref behind ahead summary
        if git -C "$dir" rev-parse --verify "${remote}/HEAD" >/dev/null 2>&1; then
            hr=$(git -C "$dir" symbolic-ref --short "refs/remotes/${remote}/HEAD" 2>/dev/null || true)
            [ -n "$hr" ] && git -C "$dir" rev-parse --verify "$hr" >/dev/null 2>&1 && target_label="$hr"
        fi
        if [ -z "$target_label" ] && git -C "$dir" rev-parse --verify "${remote}/master" >/dev/null 2>&1; then
            target_label="${remote}/master"
        elif [ -z "$target_label" ] && git -C "$dir" rev-parse --verify "${remote}/main" >/dev/null 2>&1; then
            target_label="${remote}/main"
        elif [ -z "$target_label" ]; then
            echo "ERR=Remote default branch not found on $remote"
            exit 1
        fi
        if [ "$use_manifest" -eq 1 ] && [ -n "$m_commit" ]; then
            if ! git -C "$dir" rev-parse --verify "${m_commit}^{commit}" >/dev/null 2>&1; then
                GIT_TERMINAL_PROMPT=0 timeout "${PAITHOSH_GIT_TIMEOUT:-30}" git -C "$dir" fetch --quiet "$remote" "$m_commit" 2>/dev/null || true
            fi
            git -C "$dir" rev-parse --verify "${m_commit}^{commit}" >/dev/null 2>&1 || { echo "ERR=Published build commit ${m_commit} not found in repository"; exit 1; }
            target_ref="$m_commit"
        else
            target_ref="$target_label"
        fi
        behind=$(git -C "$dir" rev-list --count "HEAD..${target_ref}" 2>/dev/null || echo 0)
        ahead=$(git -C "$dir" rev-list --count "${target_ref}..HEAD" 2>/dev/null || echo 0)
        summary=''
        [ "$behind" -gt 0 ] 2>/dev/null && summary=$(git -C "$dir" log -1 --pretty=%s "$target_ref" 2>/dev/null || echo '')
        printf 'BRANCH=%s\nLOCAL=%s\nCUR_TAG=%s\nTARGET=%s\nBEHIND=%s\nAHEAD=%s\nSUMMARY=%s\n' "$branch" "$local_hash" "$cur_tag" "$target_label" "$behind" "$ahead" "$summary"
        [ "$behind" -gt 0 ] 2>/dev/null && git -C "$dir" log --pretty=format:'COMMIT=%h %s' -n 30 "HEAD..${target_ref}" 2>/dev/null || true
    fi
}

cmd_pkg_check() {
    local beta="${1:-0}"
    local manual="${2:-0}"
    local dnf_helper="${3:-}"
    if command -v dnf5 >/dev/null 2>&1; then
        echo "BACKEND|dnf5"
        python3 "$dnf_helper" --check --tool dnf5 --beta "$beta" --manual "$manual"
        exit $?
    elif command -v dnf >/dev/null 2>&1; then
        echo "BACKEND|dnf"
        python3 "$dnf_helper" --check --tool dnf --beta "$beta" --manual "$manual"
        exit $?
    elif command -v pacman >/dev/null 2>&1; then
        echo "BACKEND|pacman"
        local err_file out rc err_txt line
        if command -v checkupdates >/dev/null 2>&1; then
            err_file=$(mktemp)
            out=$(checkupdates 2>"$err_file")
            rc=$?
            err_txt=$(tr "\r\n" "  " < "$err_file" | sed "s/[[:space:]]*$//")
            rm -f "$err_file"
            if [ "$rc" -eq 2 ]; then exit 0; fi
            if [ "$rc" -ne 0 ]; then echo "ERR|${err_txt:-Unable to check for updates}"; exit 1; fi
        else
            out=$(pacman -Qu 2>/dev/null)
            rc=$?
            if [ "$rc" -ne 0 ] && [ -z "$out" ]; then exit 0; fi
        fi
        printf "%s\n" "$out" | while IFS= read -r line; do
            case "$line" in *"[ignored]"*) continue ;; esac
            set -f; set -- $line; set +f
            [ $# -lt 4 ] && continue
            printf "PKG|%s|%s|%s|%s\n" "$1" "$2" "$4" "$1"
        done
        exit 0
    elif command -v apt-get >/dev/null 2>&1 && command -v apt >/dev/null 2>&1; then
        echo "BACKEND|apt"
        local out rc
        out=$(LANGUAGE=C LC_ALL=C apt list --upgradable 2>/dev/null)
        rc=$?
        if [ "$rc" -ne 0 ]; then echo "ERR|Unable to check for apt updates"; exit 1; fi
        printf "%s\n" "$out" | python3 -c 'import re, sys
for ln in sys.stdin:
    m = re.match(r"^([^/\s]+)/\S+\s+(\S+)\s+\S+\s+\[upgradable from:\s*([^\]]+)\]", ln.strip())
    if m: print(f"PKG|{m.group(1)}|{m.group(3).strip()}|{m.group(2)}|{m.group(1)}")'
        exit 0
    else
        echo "ERR|No supported package system found"
        exit 1
    fi
}

subcmd="${1:-}"
[ -n "$subcmd" ] && shift
case "$subcmd" in
    shell-check) cmd_shell_check "$@" ;;
    pkg-check) cmd_pkg_check "$@" ;;
    *) echo "ERR=Usage: paithosh-update-check.sh <shell-check|pkg-check> ..."; exit 1 ;;
esac
