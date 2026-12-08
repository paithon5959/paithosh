#!/usr/bin/env bash
# Hyprland-specific installer & config sync routines (isolated from wlroots WMs).

wm_backup() {
    local config_home="${XDG_CONFIG_HOME:-$HOME/.config}"
    local hypr_dir="${config_home}/hypr"
    DID_BACKUP="false"
    local hypr_has_content="false"
    if [[ -L "$hypr_dir" ]]; then
        hypr_has_content="true"
    elif [[ -d "$hypr_dir" ]] && [[ -n "$(find -L "$hypr_dir" -maxdepth 3 -type f -print -quit 2>/dev/null)" ]]; then
        hypr_has_content="true"
    elif [[ -e "$hypr_dir" && ! -d "$hypr_dir" ]]; then
        hypr_has_content="true"
    fi

    if [[ "${BACKUP_HYPR:-false}" == "true" && "$hypr_has_content" == "true" ]]; then
        local ts backup_base backup_path idx=1
        ts="$(date +%Y%m%d_%H%M%S)"
        backup_base="${config_home}/hypr.bak.${ts}"
        backup_path="$backup_base"
        while [[ -e "$backup_path" || -L "$backup_path" ]]; do
            backup_path="${backup_base}.${idx}"
            idx=$((idx + 1))
        done
        echo "[paithosh] Backing up $hypr_dir -> $backup_path"
        run_cmd cp -a "$hypr_dir" "$backup_path"
        DID_BACKUP="true"
    fi
}

wm_sync() {
    local mode="${1:-replace}"
    if [[ "${SYNC_HYPR:-false}" != "true" && "$mode" == "replace" ]]; then
        echo "[paithosh] Skipping default Hyprland config sync (keeping existing config)."
        return 0
    fi
    local sync_args=(--repo-root "$REPO_ROOT" --mode "$mode" --no-reload)
    [[ "${DRY_RUN:-false}" == "true" ]] && sync_args+=(--dry-run)
    if [[ "${DID_BACKUP:-false}" == "true" || "${BACKUP_HYPR:-false}" != "true" ]]; then
        sync_args+=(--no-backup)
    fi
    bash "$REPO_ROOT/installer/lib/sync-hypr.sh" "${sync_args[@]}"
}

wm_setup_autostart() {
    local config_home="${XDG_CONFIG_HOME:-$HOME/.config}"
    local hypr_dir="${config_home}/hypr"
    local autostart_lua="${hypr_dir}/config/autostart.lua"
    local hypr_lua="${hypr_dir}/hyprland.lua"
    local hypr_conf="${hypr_dir}/hyprland.conf"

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

    if [[ "${AUTOSTART:-true}" == "true" ]]; then
        local _sq="'" shell_cmd
        if [[ "$REPO_ROOT" == *[[:space:]"$_sq"\"\\]* ]]; then
            local escaped_shell_arg="${_sq}${REPO_ROOT//"$_sq"/"$_sq\\$_sq$_sq"}/shell${_sq}"
            shell_cmd="QS_NO_RELOAD_POPUP=1 qs -p ${escaped_shell_arg}"
        else
            shell_cmd="QS_NO_RELOAD_POPUP=1 qs -p ${REPO_ROOT}/shell"
        fi

        if [[ "${DRY_RUN:-false}" == "true" && "${SYNC_HYPR:-false}" == "true" ]]; then
            echo "[dry-run] Hyprland Lua autostart already provided by synced config/autostart.lua"
        elif [[ -f "$autostart_lua" ]]; then
            if has_paithosh_launch "$autostart_lua"; then
                echo "[paithosh] Autostart already present in $autostart_lua"
            elif [[ "${DRY_RUN:-false}" == "true" ]]; then
                echo "[dry-run] Ensure hl.exec_cmd(\"$shell_cmd\") in $autostart_lua"
            else
                python3 - "$autostart_lua" "$shell_cmd" <<'PY'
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
        new_txt = txt + f'{sep}\n-- Paithosh\nhl.on("hyprland.start", function()\n{line}\nend)\n'
with open(path, "w", encoding="utf-8") as f:
    f.write(new_txt)
PY
                echo "[paithosh] Added autostart to $autostart_lua"
            fi
        elif [[ -f "$hypr_lua" ]]; then
            if has_paithosh_launch "$hypr_lua"; then
                echo "[paithosh] Autostart already present in $hypr_lua"
            elif [[ "${DRY_RUN:-false}" == "true" ]]; then
                echo "[dry-run] Ensure hl.exec_cmd(\"$shell_cmd\") in $hypr_lua"
            else
                python3 - "$hypr_lua" "$shell_cmd" <<'PY'
import sys
path, cmd = sys.argv[1:3]
txt = open(path, "r", encoding="utf-8").read()
lua_cmd = cmd.replace("\\", "\\\\").replace('"', '\\"')
sep = "" if (not txt or txt.endswith("\n")) else "\n"
with open(path, "w", encoding="utf-8") as f:
    f.write(txt + f'{sep}\n-- Paithosh\nhl.on("hyprland.start", function()\n    hl.exec_cmd("{lua_cmd}")\nend)\n')
PY
                echo "[paithosh] Added autostart to $hypr_lua"
            fi
        else
            local exec_line="exec-once = ${shell_cmd}"
            if [[ "${DRY_RUN:-false}" == "true" ]]; then
                echo "[dry-run] Ensure '$exec_line' in $hypr_conf"
            else
                mkdir -p "$hypr_dir"
                touch "$hypr_conf"
                if ! has_paithosh_launch "$hypr_conf"; then
                    printf '\n# Paithosh\n%s\n' "$exec_line" >> "$hypr_conf"
                    echo "[paithosh] Added autostart to $hypr_conf"
                else
                    echo "[paithosh] Autostart already present in $hypr_conf"
                fi
            fi
        fi
    elif [[ "${SYNC_HYPR:-false}" == "true" ]]; then
        if [[ "${DRY_RUN:-false}" == "true" ]]; then
            echo "[dry-run] Would disable qs -p autostart in $autostart_lua"
        elif [[ -f "$autostart_lua" ]]; then
            disable_lua_autostart "$autostart_lua"
            echo "[paithosh] Disabled autostart in $autostart_lua as requested."
        fi
    fi
}

wm_setup_portals() {
    local config_home="${XDG_CONFIG_HOME:-$HOME/.config}"
    local local_bin="${HOME}/.local/bin"
    local xdp_cfg_dir="${config_home}/xdg-desktop-portal"
    local portals_conf="${xdp_cfg_dir}/hyprland-portals.conf"

    if [[ "${DRY_RUN:-false}" == "true" ]]; then
        echo "[dry-run] Symlink ${local_bin}/hyprland-share-picker -> ${REPO_ROOT}/shell/scripts/xdph-share-picker.sh"
        echo "[dry-run] Ensure FileChooser=paithosh & AppChooser=paithosh in ${portals_conf}"
        return 0
    fi

    mkdir -p "$local_bin" "$xdp_cfg_dir"
    ln -sf "${REPO_ROOT}/shell/scripts/xdph-share-picker.sh" "${local_bin}/hyprland-share-picker"
    _update_portals_conf "$portals_conf" "hyprland;gtk"
}
