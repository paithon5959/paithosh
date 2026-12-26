#!/usr/bin/env bash
set -u

read_temp() {
    local t='' h n v z ty
    for h in /sys/class/hwmon/hwmon*; do
        n=$(cat "$h/name" 2>/dev/null)
        case "$n" in
            coretemp|k10temp|zenpower|cpu_thermal|soc_thermal)
                v=$(cat "$h/temp1_input" 2>/dev/null)
                if [ -n "$v" ] && [ "$v" -gt 0 ] 2>/dev/null; then
                    t="$v"
                    break
                fi
                ;;
        esac
    done
    if [ -z "$t" ]; then
        for z in /sys/class/thermal/thermal_zone*; do
            ty=$(cat "$z/type" 2>/dev/null)
            case "$ty" in
                x86_pkg_temp|Tctl|Tdie|*cpu*|*CPU*|*soc*|*core*)
                    v=$(cat "$z/temp" 2>/dev/null)
                    if [ -n "$v" ] && [ "$v" -gt 0 ] 2>/dev/null; then
                        t="$v"
                        break
                    fi
                    ;;
            esac
        done
    fi
    if [ -z "$t" ]; then
        for z in /sys/class/thermal/thermal_zone*; do
            v=$(cat "$z/temp" 2>/dev/null)
            if [ -n "$v" ] && [ "$v" -gt 0 ] 2>/dev/null; then
                t="$v"
                break
            fi
        done
    fi
    [ -n "$t" ] && printf '%s\n' "$t" || true
}

cmd_stats() {
    local t nv gdone c u vu vt gt fa fn fx
    head -n1 /proc/stat
    grep -E 'MemTotal|MemAvailable|SwapTotal|SwapFree' /proc/meminfo
    cat /proc/uptime
    t=$(read_temp)
    [ -n "$t" ] && printf 'TEMP=%s\n' "$t"
    awk -F'[: ]+' 'NR>2 && $1!="" && $1!="lo" {rx+=$2; tx+=$10} END {printf "NET=%s %s\n", rx+0, tx+0}' /proc/net/dev 2>/dev/null
    if command -v nvidia-smi >/dev/null 2>&1; then
        nv=$(nvidia-smi --query-gpu=utilization.gpu,memory.used,memory.total,temperature.gpu --format=csv,noheader,nounits 2>/dev/null | head -n1)
        [ -n "$nv" ] && printf 'GPU_NV=%s\n' "$nv"
    else
        gdone=0
        for c in /sys/class/drm/card*/device; do
            if [ -r "$c/gpu_busy_percent" ]; then
                u=$(cat "$c/gpu_busy_percent" 2>/dev/null)
                vu=$(cat "$c/mem_info_vram_used" 2>/dev/null || echo 0)
                vt=$(cat "$c/mem_info_vram_total" 2>/dev/null || echo 0)
                gt=$(cat "$c"/hwmon/hwmon*/temp1_input 2>/dev/null | head -n1 || echo 0)
                printf 'GPU_AMD=%s,%s,%s,%s\n' "$u" "$vu" "$vt" "$gt"
                gdone=1
                break
            fi
        done
        if [ "$gdone" -eq 0 ]; then
            for c in /sys/class/drm/card*; do
                if [ -r "$c/gt_act_freq_mhz" ] && [ -r "$c/gt_max_freq_mhz" ]; then
                    fa=$(cat "$c/gt_act_freq_mhz" 2>/dev/null || echo 0)
                    fn=$(cat "$c/gt_min_freq_mhz" 2>/dev/null || echo 0)
                    fx=$(cat "$c/gt_max_freq_mhz" 2>/dev/null || echo 1)
                    printf 'GPU_INTEL=%s,%s,%s\n' "$fa" "$fn" "$fx"
                    break
                fi
            done
        fi
    fi
}

case "${1:-}" in
    temp) read_temp ;;
    stats) cmd_stats ;;
    *) echo "Usage: paithosh-telemetry.sh <stats|temp>" >&2; exit 1 ;;
esac
