pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.SystemTray

Singleton {
    id: root

    property bool suspended: false

    property int cpuPct: 0
    property int ramPct: 0
    property int gpuPct: 0
    property string gpuDetail: ""
    property int cpuTempC: 0
    property int cpuThreadCount: 1
    property bool cpuHistorySeeded: false
    property bool ramHistorySeeded: false
    property bool gpuHistorySeeded: false

    property string netDownText: "0 B/s"
    property string netUpText: "0 B/s"
    property real _lastNetRx: -1
    property real _lastNetTx: -1
    property double _lastNetMs: 0
    readonly property bool overheatAlert: cpuTempC >= 90
    property bool _lastOverheatAlert: false
    property double _lastOverheatSfxMs: 0

    onOverheatAlertChanged: {
        if (overheatAlert && !_lastOverheatAlert) {
            const now = Date.now();
            if (now - _lastOverheatSfxMs > 60000) {
                _lastOverheatSfxMs = now;
                SoundService.playOverheat();
            }
        }
        _lastOverheatAlert = overheatAlert;
    }

    property string memSummary: "Mem: -- / -- GB"
    property string memDetail: "-- / -- GB"
    property string swapSummary: "Swap: -- / -- GB"
    property string uptimeText: "Up: 0h 0m"

    // System & Hardware Specs
    property string osName: "Linux"
    property string arch: "x86_64"
    property string kernel: ""
    property string hostname: "localhost"
    property string hyprVersion: CompositorService.compositorVersion
    property string shellName: "zsh"
    property string cpuModel: "Processor"
    property string cpuCores: ""
    property string gpuName: "Integrated Graphics"
    property string storageTotal: "-- GB"
    property string storageDetail: ""

    property var cpuHistory: [0, 0]
    property var ramHistory: [0, 0]
    property var gpuHistory: [0, 0]
    property var netDownRawHistory: [0, 0]
    property var netUpRawHistory: [0, 0]
    property var netDownHistory: [0, 0]
    property var netUpHistory: [0, 0]
    property var processList: []
    property string shellCpu: "0.0"
    property real shellCpuVal: 0
    property string shellMemText: "-- MB"
    property int shellRssKb: 0
    property string shellDetailText: ""
    property int shellProcCount: 0
    property var shellPidsMap: ({})

    function formatNetRate(bps) {
        if (bps >= 1048576) return (bps / 1048576).toFixed(1) + " MB/s";
        if (bps >= 1024) return Math.round(bps / 1024) + " KB/s";
        return Math.round(bps) + " B/s";
    }

    function _rebuildNetSparklines() {
        let peak = 65536; // 64 KB/s floor so idle noise stays low
        for (let i = 0; i < netDownRawHistory.length; ++i) {
            if (netDownRawHistory[i] > peak) peak = netDownRawHistory[i];
        }
        for (let i = 0; i < netUpRawHistory.length; ++i) {
            if (netUpRawHistory[i] > peak) peak = netUpRawHistory[i];
        }
        const dNorm = [];
        const uNorm = [];
        for (let i = 0; i < netDownRawHistory.length; ++i) {
            dNorm.push(Math.max(0, Math.min(100, Math.round((netDownRawHistory[i] / peak) * 100))));
        }
        for (let i = 0; i < netUpRawHistory.length; ++i) {
            uNorm.push(Math.max(0, Math.min(100, Math.round((netUpRawHistory[i] / peak) * 100))));
        }
        netDownHistory = dNorm;
        netUpHistory = uNorm;
    }
    property var appList: []
    property var pidStatsMap: ({})
    property var pidChildrenMap: ({})

    function formatMemKb(kb) {
        return kb >= 1048576
            ? (kb / 1048576).toFixed(1) + " GB"
            : Math.round(kb / 1024) + " MB";
    }

    function getTreePids(rootPid) {
        if (!rootPid || rootPid <= 0) return [];
        const out = [];
        const queue = [rootPid];
        const visited = {};
        while (queue.length > 0) {
            const p = queue.shift();
            if (visited[p]) continue;
            visited[p] = true;
            out.push(String(p));
            const children = pidChildrenMap[p];
            if (children) {
                for (let i = 0; i < children.length; ++i) {
                    if (!visited[children[i]]) queue.push(children[i]);
                }
            }
        }
        return out;
    }

    function _findPidForTrayItem(id, title) {
        const candidates = [];
        const idLow = (id || "").toLowerCase().replace(/[^a-z0-9._-]/g, "");
        const titleLow = (title || "").toLowerCase().split(/\s+/)[0].replace(/[^a-z0-9._-]/g, "");
        const keys = [];
        if (idLow.length >= 2) keys.push(idLow);
        if (titleLow.length >= 2 && titleLow !== idLow) keys.push(titleLow);
        if (keys.length === 0) return 0;

        for (let i = 0; i < processList.length; ++i) {
            const proc = processList[i];
            const comm = (proc.name || "").toLowerCase();
            if (!comm) continue;
            let score = 0;
            for (let k = 0; k < keys.length; ++k) {
                const key = keys[k];
                if (comm === key) { score = Math.max(score, 3); }
                else if (comm.startsWith(key) || key.startsWith(comm)) { score = Math.max(score, 2); }
            }
            if (score > 0) candidates.push({ pid: proc.pid, ppid: proc.ppid || 0, score: score, rssKb: proc.rssKb || 0 });
        }
        if (candidates.length === 0) return 0;
        const matchedPids = {};
        for (let i = 0; i < candidates.length; ++i) matchedPids[candidates[i].pid] = true;
        candidates.sort((a, b) => {
            const aRoot = matchedPids[a.ppid] ? 0 : 1;
            const bRoot = matchedPids[b.ppid] ? 0 : 1;
            if (b.score !== a.score) return b.score - a.score;
            if (bRoot !== aRoot) return bRoot - aRoot;
            return b.rssKb - a.rssKb;
        });
        return candidates[0].pid;
    }

    function _mergeBackgroundApps(windowedApps) {
        const out = windowedApps.slice();
        const seenPids = {};
        const seenNames = {};
        for (let i = 0; i < out.length; ++i) {
            if (out[i].pid > 0) seenPids[out[i].pid] = true;
            const n = (out[i].name || "").toLowerCase();
            if (n) seenNames[n] = true;
        }
        const trayValues = (SystemTray.items && SystemTray.items.values) ? SystemTray.items.values : [];
        for (let i = 0; i < trayValues.length; ++i) {
            const item = trayValues[i];
            if (!item) continue;
            const id = (item.id || "").trim();
            const title = (item.title || item.tooltipTitle || id).trim();
            if (!id && !title) continue;
            const displayName = title || id;
            const key = (id || displayName).toLowerCase();
            const pid = _findPidForTrayItem(id, title);
            if ((pid > 0 && seenPids[pid]) || seenNames[key] || seenNames[displayName.toLowerCase()]) continue;
            if (pid > 0) seenPids[pid] = true;
            seenNames[key] = true;
            const st = pid > 0 ? root.getTreeStats(pid) : null;
            out.push({
                pid: pid,
                name: displayName,
                title: "Background",
                address: "",
                workspace: 0,
                isBackground: true,
                trayItem: item,
                cpu: st ? st.cpu : "0.0",
                cpuVal: st ? st.cpuVal : 0,
                memText: st ? st.memText : "--",
                rssKb: st ? st.rssKb : 0
            });
        }
        return out;
    }

    function getTreeStats(rootPid) {
        if (!rootPid || !pidStatsMap[rootPid]) return null;
        let totalCpu = 0;
        let totalRssKb = 0;
        const queue = [rootPid];
        const visited = {};
        while (queue.length > 0) {
            const p = queue.shift();
            if (visited[p]) continue;
            visited[p] = true;
            const st = pidStatsMap[p];
            if (st) {
                totalCpu += st.cpuVal;
                totalRssKb += st.rssKb;
            }
            const children = pidChildrenMap[p];
            if (children) {
                for (let i = 0; i < children.length; ++i) {
                    if (!visited[children[i]]) queue.push(children[i]);
                }
            }
        }
        const normCpu = Math.min(100.0, totalCpu / Math.max(1, root.cpuThreadCount));
        return {
            cpu: normCpu.toFixed(1),
            cpuVal: normCpu,
            memText: formatMemKb(totalRssKb),
            rssKb: totalRssKb
        };
    }
    property bool monitorActive: false

    property real lastIdle: 0
    property real lastTotal: 0

    function setMonitorActive(active) {
        monitorActive = active;
        if (active) {
            statsProc.running = true;
            psProc.running = true;
            appsProc.running = true;
        }
    }

    function pushPoint(arr, val) {
        const copy = arr.slice(-19);
        copy.push(val);
        return copy;
    }

    function _recordHistory(histProp, seededProp, val) {
        if (!root[seededProp]) {
            root[histProp] = [val, val];
            root[seededProp] = true;
        } else {
            root[histProp] = pushPoint(root[histProp], val);
        }
    }

    function _parseTempOutput(txt) {
        const rawT = parseInt((txt || "").trim(), 10);
        if (!isNaN(rawT) && rawT > 0) {
            root.cpuTempC = rawT > 1000 ? Math.round(rawT / 1000) : rawT;
        }
    }

    readonly property string _tempCmd:
        "t=''; " +
        "for h in /sys/class/hwmon/hwmon*; do " +
        "  n=$(cat \"$h/name\" 2>/dev/null); " +
        "  case \"$n\" in coretemp|k10temp|zenpower|cpu_thermal|soc_thermal) " +
        "    v=$(cat \"$h/temp1_input\" 2>/dev/null); " +
        "    if [ -n \"$v\" ] && [ \"$v\" -gt 0 ] 2>/dev/null; then t=\"$v\"; break; fi ;; " +
        "  esac; " +
        "done; " +
        "if [ -z \"$t\" ]; then " +
        "  for z in /sys/class/thermal/thermal_zone*; do " +
        "    ty=$(cat \"$z/type\" 2>/dev/null); " +
        "    case \"$ty\" in x86_pkg_temp|Tctl|Tdie|*cpu*|*CPU*|*soc*|*core*) " +
        "      v=$(cat \"$z/temp\" 2>/dev/null); " +
        "      if [ -n \"$v\" ] && [ \"$v\" -gt 0 ] 2>/dev/null; then t=\"$v\"; break; fi ;; " +
        "    esac; " +
        "  done; " +
        "fi; " +
        "if [ -z \"$t\" ]; then " +
        "  for z in /sys/class/thermal/thermal_zone*; do " +
        "    v=$(cat \"$z/temp\" 2>/dev/null); " +
        "    if [ -n \"$v\" ] && [ \"$v\" -gt 0 ] 2>/dev/null; then t=\"$v\"; break; fi; " +
        "  done; " +
        "fi; " +
        "[ -n \"$t\" ] && printf '%s\\n' \"$t\" || true"

    Process {
        id: tempProc
        command: ["sh", "-c", root._tempCmd]
        stdout: StdioCollector {
            onStreamFinished: root._parseTempOutput(text)
        }
    }

    Process {
        id: statsProc
        command: [
            "sh", "-c",
            "head -n1 /proc/stat; " +
            "grep -E 'MemTotal|MemAvailable|SwapTotal|SwapFree' /proc/meminfo; " +
            "cat /proc/uptime; " +
            "t=$(" + root._tempCmd + "); [ -n \"$t\" ] && printf 'TEMP=%s\\n' \"$t\"; " +
            "awk -F'[: ]+' 'NR>2 && $1!=\"\" && $1!=\"lo\" {rx+=$2; tx+=$10} END {printf \"NET=%s %s\\n\", rx+0, tx+0}' /proc/net/dev 2>/dev/null; " +
            "if command -v nvidia-smi >/dev/null 2>&1; then " +
            "  nv=$(nvidia-smi --query-gpu=utilization.gpu,memory.used,memory.total,temperature.gpu --format=csv,noheader,nounits 2>/dev/null | head -n1); " +
            "  [ -n \"$nv\" ] && printf 'GPU_NV=%s\\n' \"$nv\"; " +
            "else " +
            "  gdone=0; " +
            "  for c in /sys/class/drm/card*/device; do " +
            "    if [ -r \"$c/gpu_busy_percent\" ]; then " +
            "      u=$(cat \"$c/gpu_busy_percent\" 2>/dev/null); " +
            "      vu=$(cat \"$c/mem_info_vram_used\" 2>/dev/null || echo 0); " +
            "      vt=$(cat \"$c/mem_info_vram_total\" 2>/dev/null || echo 0); " +
            "      gt=$(cat \"$c\"/hwmon/hwmon*/temp1_input 2>/dev/null | head -n1 || echo 0); " +
            "      printf 'GPU_AMD=%s,%s,%s,%s\\n' \"$u\" \"$vu\" \"$vt\" \"$gt\"; gdone=1; break; " +
            "    fi; " +
            "  done; " +
            "  if [ \"$gdone\" -eq 0 ]; then " +
            "    for c in /sys/class/drm/card*; do " +
            "      if [ -r \"$c/gt_act_freq_mhz\" ] && [ -r \"$c/gt_max_freq_mhz\" ]; then " +
            "        fa=$(cat \"$c/gt_act_freq_mhz\" 2>/dev/null || echo 0); " +
            "        fn=$(cat \"$c/gt_min_freq_mhz\" 2>/dev/null || echo 0); " +
            "        fx=$(cat \"$c/gt_max_freq_mhz\" 2>/dev/null || echo 1); " +
            "        printf 'GPU_INTEL=%s,%s,%s\\n' \"$fa\" \"$fn\" \"$fx\"; break; " +
            "      fi; " +
            "    done; " +
            "  fi; " +
            "fi"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                let memTotal = 0, memAvail = 0, swapTotal = 0, swapFree = 0;
                for (let i = 0; i < lines.length; ++i) {
                    const line = lines[i].trim();
                    if (line.startsWith("cpu ")) {
                        const cols = line.split(/\s+/).slice(1).map(Number);
                        const idle = (cols[3] || 0) + (cols[4] || 0);
                        let total = 0;
                        for (let c = 0; c < cols.length; ++c) total += (cols[c] || 0);
                        if (root.lastTotal > 0 && total > root.lastTotal) {
                            const dTotal = total - root.lastTotal;
                            const dIdle = idle - root.lastIdle;
                            const pct = Math.max(0, Math.min(100, Math.round(((dTotal - dIdle) / dTotal) * 100)));
                            root.cpuPct = pct;
                            root._recordHistory("cpuHistory", "cpuHistorySeeded", pct);
                        }
                        root.lastIdle = idle;
                        root.lastTotal = total;
                    } else if (line.startsWith("MemTotal:")) {
                        memTotal = parseInt(line.split(/\s+/)[1], 10) || 0;
                    } else if (line.startsWith("MemAvailable:")) {
                        memAvail = parseInt(line.split(/\s+/)[1], 10) || 0;
                    } else if (line.startsWith("SwapTotal:")) {
                        swapTotal = parseInt(line.split(/\s+/)[1], 10) || 0;
                    } else if (line.startsWith("SwapFree:")) {
                        swapFree = parseInt(line.split(/\s+/)[1], 10) || 0;
                    } else if (line.startsWith("TEMP=")) {
                        root._parseTempOutput(line.slice(5));
                    } else if (line.startsWith("NET=")) {
                        const parts = line.slice(4).trim().split(/\s+/);
                        const rx = parseFloat(parts[0]);
                        const tx = parseFloat(parts[1]);
                        const nowMs = Date.now();
                        if (!isNaN(rx) && !isNaN(tx)) {
                            if (root._lastNetRx >= 0 && root._lastNetMs > 0 && nowMs > root._lastNetMs) {
                                const dt = Math.max(0.2, (nowMs - root._lastNetMs) / 1000.0);
                                const dRx = Math.max(0, rx - root._lastNetRx) / dt;
                                const dTx = Math.max(0, tx - root._lastNetTx) / dt;
                                root.netDownText = root.formatNetRate(dRx);
                                root.netUpText = root.formatNetRate(dTx);
                                root.netDownRawHistory = root.pushPoint(root.netDownRawHistory, dRx);
                                root.netUpRawHistory = root.pushPoint(root.netUpRawHistory, dTx);
                                root._rebuildNetSparklines();
                            }
                            root._lastNetRx = rx;
                            root._lastNetTx = tx;
                            root._lastNetMs = nowMs;
                        }
                    } else if (line.startsWith("GPU_NV=")) {
                        const p = line.slice(7).split(",").map(s => parseFloat(s.trim()));
                        const util = Math.max(0, Math.min(100, Math.round(p[0] || 0)));
                        root.gpuPct = util;
                        if (p[2] > 0) root.gpuDetail = (p[1] / 1024).toFixed(1) + "/" + (p[2] / 1024).toFixed(0) + "G";
                        root._recordHistory("gpuHistory", "gpuHistorySeeded", util);
                    } else if (line.startsWith("GPU_AMD=")) {
                        const p = line.slice(8).split(",").map(s => parseFloat(s.trim()));
                        const util = Math.max(0, Math.min(100, Math.round(p[0] || 0)));
                        root.gpuPct = util;
                        if (p[2] > 0) root.gpuDetail = (p[1] / 1073741824).toFixed(1) + "/" + (p[2] / 1073741824).toFixed(0) + "G";
                        root._recordHistory("gpuHistory", "gpuHistorySeeded", util);
                    } else if (line.startsWith("GPU_INTEL=")) {
                        const p = line.slice(10).split(",").map(s => parseFloat(s.trim()));
                        const act = p[0] || 0;
                        const maxF = Math.max(1, p[2] || 1);
                        const util = Math.max(0, Math.min(100, Math.round((act / maxF) * 100)));
                        root.gpuPct = util;
                        root.gpuDetail = Math.round(act) + "/" + Math.round(maxF) + " MHz";
                        root._recordHistory("gpuHistory", "gpuHistorySeeded", util);
                    } else if (/^\d+\.\d+\s+\d+\.\d+$/.test(line)) {
                        const secs = Math.floor(parseFloat(line.split(/\s+/)[0]));
                        const d = Math.floor(secs / 86400);
                        const h = Math.floor((secs % 86400) / 3600);
                        const m = Math.floor((secs % 3600) / 60);
                        root.uptimeText = d > 0 ? ("Up: " + d + "d " + h + "h") : ("Up: " + h + "h " + m + "m");
                    }
                }
                if (memTotal > 0) {
                    const usedGb = (memTotal - memAvail) / (1024 * 1024);
                    const totGb = memTotal / (1024 * 1024);
                    const pct = Math.max(0, Math.min(100, Math.round(((memTotal - memAvail) / memTotal) * 100)));
                    root.ramPct = pct;
                    root._recordHistory("ramHistory", "ramHistorySeeded", pct);
                    root.memDetail = usedGb.toFixed(1) + " / " + totGb.toFixed(0) + " GB";
                    root.memSummary = "Mem: " + root.memDetail;
                }
                if (swapTotal > 0) {
                    const sUsed = (swapTotal - swapFree) / (1024 * 1024);
                    const sTot = swapTotal / (1024 * 1024);
                    root.swapSummary = "Swap: " + sUsed.toFixed(1) + " / " + sTot.toFixed(0) + " GB";
                } else {
                    root.swapSummary = "Swap: 0 / 0 GB";
                }
            }
        }
    }

    Process {
        id: psProc
        command: ["sh", "-c", "ps -eo pid=,ppid=,%cpu=,rss=,comm= --sort=-%cpu; printf '%s\\n' '---ARGS---'; ps -eo pid=,args="]
        stdout: StdioCollector {
            onStreamFinished: {
                const rawLines = text.trim().split("\n");
                const out = [];
                const pmap = {};
                const cmap = {};
                const argsMap = {};
                const commMap = {};
                const qsRoots = [];
                let inArgs = false;
                for (let i = 0; i < rawLines.length; ++i) {
                    const line = rawLines[i].trim();
                    if (line === "---ARGS---") {
                        inArgs = true;
                        continue;
                    }
                    if (inArgs) {
                        const am = line.match(/^(\d+)\s+(.+)$/);
                        if (am) argsMap[parseInt(am[1], 10)] = am[2].trim();
                        continue;
                    }
                    const m = line.match(/^(\d+)\s+(\d+)\s+([\d.]+)\s+(\d+)\s+(.+)$/);
                    if (!m) continue;
                    const pid = parseInt(m[1], 10);
                    const ppid = parseInt(m[2], 10);
                    const rawCpu = parseFloat(m[3]) || 0;
                    const normCpu = Math.min(100.0, rawCpu / Math.max(1, root.cpuThreadCount));
                    const cpu = normCpu.toFixed(1);
                    const rssKb = parseInt(m[4], 10);
                    const name = m[5].trim();
                    const memStr = root.formatMemKb(rssKb);
                    pmap[pid] = { cpuVal: rawCpu, rssKb: rssKb, memText: memStr };
                    commMap[pid] = name;
                    if (!cmap[ppid]) cmap[ppid] = [];
                    cmap[ppid].push(pid);
                    if (name === "qs" || name === "quickshell") qsRoots.push(pid);
                    out.push({ pid: pid, ppid: ppid, name: name, cpu: cpu, cpuVal: normCpu, memText: memStr, rssKb: rssKb });
                }
                root.pidStatsMap = pmap;
                root.pidChildrenMap = cmap;
                root.processList = out;

                // Aggregate shell footprint: qs tree (excluding launched windowed apps) + orphaned paithosh/paisho daemons
                const appPids = {};
                for (let i = 0; i < root.appList.length; ++i) {
                    const a = root.appList[i];
                    if (!a.isBackground && a.pid > 0) appPids[a.pid] = true;
                }
                const shellSet = {};
                const qsSet = {};
                const queue = [];
                for (let i = 0; i < qsRoots.length; ++i) {
                    const rp = qsRoots[i];
                    qsSet[rp] = true;
                    queue.push(rp);
                }
                while (queue.length > 0) {
                    const p = queue.shift();
                    if (shellSet[p] || (!qsSet[p] && appPids[p])) continue;
                    shellSet[p] = true;
                    const children = cmap[p];
                    if (children) {
                        for (let i = 0; i < children.length; ++i) {
                            if (!shellSet[children[i]]) queue.push(children[i]);
                        }
                    }
                }
                const ignoredComms = {
                    sh: true, bash: true, zsh: true, fish: true, dash: true,
                    ps: true, awk: true, grep: true, rg: true, sed: true,
                    "sddm-helper": true, cargo: true, rustc: true,
                    node: true, vim: true, nvim: true
                };
                for (let i = 0; i < out.length; ++i) {
                    const pid = out[i].pid;
                    if (shellSet[pid]) continue;
                    const comm = (commMap[pid] || "").toLowerCase();
                    if (ignoredComms[comm]) continue;
                    const args = argsMap[pid] || "";
                    if (args.indexOf("---ARGS---") !== -1) continue;
                    if (comm === "paisho" || comm === "paithosh" || comm.indexOf("paithosh-") === 0
                        || /(?:^|\/)paisho(?:\s|$)/.test(args)
                        || /(?:^|\/)paithosh(?:[-_][^\s]*)?(?:\s|$)/.test(args)) {
                        shellSet[pid] = true;
                    }
                }
                let shRawCpu = 0;
                let shRssKb = 0;
                let qsRssKb = 0;
                let shCount = 0;
                let daemonCount = 0;
                for (const k in shellSet) {
                    const pid = parseInt(k, 10);
                    const st = pmap[pid];
                    if (!st) continue;
                    shRawCpu += st.cpuVal;
                    shRssKb += st.rssKb;
                    shCount += 1;
                    if (qsSet[pid]) qsRssKb += st.rssKb;
                    else daemonCount += 1;
                }
                const shNormCpu = Math.min(100.0, shRawCpu / Math.max(1, root.cpuThreadCount));
                const daemonRssKb = Math.max(0, shRssKb - qsRssKb);
                root.shellCpuVal = shNormCpu;
                root.shellCpu = shNormCpu.toFixed(1);
                root.shellRssKb = shRssKb;
                root.shellMemText = root.formatMemKb(shRssKb);
                root.shellProcCount = shCount;
                root.shellDetailText = daemonCount > 0
                    ? ("qs " + root.formatMemKb(qsRssKb) + " • " + daemonCount + " daemons " + root.formatMemKb(daemonRssKb))
                    : ("qs " + root.formatMemKb(qsRssKb));
                root.shellPidsMap = shellSet;

                if (root.appList.length > 0) {
                    const updatedApps = [];
                    for (let i = 0; i < root.appList.length; ++i) {
                        const a = root.appList[i];
                        const pid = a.pid > 0 ? a.pid : (a.isBackground ? root._findPidForTrayItem(a.name, a.name) : 0);
                        const st = root.getTreeStats(pid);
                        updatedApps.push({
                            pid: pid,
                            name: a.name,
                            title: a.title,
                            address: a.address,
                            workspace: a.workspace,
                            isBackground: !!a.isBackground,
                            trayItem: a.trayItem || null,
                            cpu: st ? st.cpu : a.cpu,
                            cpuVal: st ? st.cpuVal : (a.cpuVal || 0),
                            memText: st ? st.memText : a.memText,
                            rssKb: st ? st.rssKb : (a.rssKb || 0)
                        });
                    }
                    root.appList = updatedApps;
                }
            }
        }
    }

    function _pruneFromLists(address, pidsSet) {
        const nextProcs = [];
        for (let i = 0; i < processList.length; ++i) {
            if (!pidsSet[processList[i].pid]) nextProcs.push(processList[i]);
        }
        processList = nextProcs;

        const nextApps = [];
        for (let i = 0; i < appList.length; ++i) {
            const a = appList[i];
            if (address && a.address === address) continue;
            if (a.pid > 0 && pidsSet[a.pid]) continue;
            nextApps.push(a);
        }
        appList = nextApps;
    }

    function killProcess(pid, killTree, deferPrune) {
        if (!pid || pid <= 0) return;
        const pids = killTree ? getTreePids(pid) : [String(pid)];
        Quickshell.execDetached(["kill", "-KILL"].concat(pids));
        if (!deferPrune) {
            const set = {};
            for (let i = 0; i < pids.length; ++i) set[parseInt(pids[i], 10)] = true;
            _pruneFromLists("", set);
        }
    }

    Process {
        id: appsProc
        command: CompositorService.isHyprland ? ["hyprctl", "clients", "-j"] : ["true"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!CompositorService.isHyprland) {
                    const tls = CompositorService.toplevelsList();
                    const out = [];
                    for (let i = 0; i < tls.length; ++i) {
                        const tl = tls[i];
                        out.push({
                            pid: tl.pid || 0,
                            name: tl.appClass || tl.appId || "App",
                            title: tl.title || "",
                            address: tl.address || "",
                            workspace: tl.workspaceId || 1,
                            cpu: "0.0",
                            cpuVal: 0,
                            memText: "--",
                            rssKb: 0
                        });
                    }
                    root.appList = root._mergeBackgroundApps(out);
                    return;
                }
                try {
                    const clients = JSON.parse(text);
                    const out = [];
                    for (let i = 0; i < clients.length; ++i) {
                        const c = clients[i];
                        if (!c || !c.mapped) continue;
                        const pid = c.pid || 0;
                        const st = root.getTreeStats(pid);
                        out.push({
                            pid: pid,
                            name: c["class"] || c.initialClass || "App",
                            title: c.title || "",
                            address: c.address || "",
                            workspace: c.workspace ? c.workspace.id : 0,
                            isBackground: false,
                            trayItem: null,
                            cpu: st ? st.cpu : "0.0",
                            cpuVal: st ? st.cpuVal : 0,
                            memText: st ? st.memText : "--",
                            rssKb: st ? st.rssKb : 0
                        });
                    }
                    root.appList = root._mergeBackgroundApps(out);
                } catch (e) {
                    // ignore malformed hyprctl output
                }
            }
        }
    }

    function focusApp(address, trayItem) {
        if (address) {
            CompositorService.focusWindow(address);
        } else if (trayItem && typeof trayItem.activate === "function") {
            trayItem.activate();
        }
    }

    function closeApp(address, pid, deferPrune) {
        if (address) {
            CompositorService.closeWindow(address);
        }
        const pids = pid > 0 ? getTreePids(pid) : [];
        if (pids.length > 0) {
            Quickshell.execDetached(["kill", "-TERM"].concat(pids));
        }
        if (!deferPrune) {
            const set = {};
            for (let i = 0; i < pids.length; ++i) set[parseInt(pids[i], 10)] = true;
            _pruneFromLists(address || "", set);
        }
    }

    function pruneItem(address, pid, killTree) {
        const pids = (pid > 0) ? (killTree ? getTreePids(pid) : [String(pid)]) : [];
        const set = {};
        for (let i = 0; i < pids.length; ++i) set[parseInt(pids[i], 10)] = true;
        _pruneFromLists(address || "", set);
    }

    Process {
        id: specsProc
        command: [
            "sh", "-c",
            "printf 'OS=%s\\n' \"$(. /etc/os-release 2>/dev/null && printf '%s' \"$PRETTY_NAME\")\"; " +
            "printf 'KERNEL=%s\\n' \"$(uname -r)\"; " +
            "printf 'ARCH=%s\\n' \"$(uname -m)\"; " +
            "printf 'HOST=%s\\n' \"$(uname -n)\"; " +
            "printf 'SHELL=%s\\n' \"$(basename \"${SHELL:-sh}\")\"; " +
            (CompositorService.isHyprland
                ? "printf 'HYPR=%s\\n' \"$(hyprctl version 2>/dev/null | head -n1 | sed 's/Hyprland \\([^, ]*\\).*/Hyprland \\1/')\"; "
                : "") +
            "printf 'CPU=%s\\n' \"$(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2- | sed 's/^ *//')\"; " +
            "printf 'THREADS=%s\\n' \"$(nproc 2>/dev/null || echo 1)\"; " +
            "printf 'CORES=%s\\n' \"$(grep -m1 'cpu cores' /proc/cpuinfo | cut -d: -f2- | tr -d ' ')\"; " +
            "printf 'GPU=%s\\n' \"$(lspci 2>/dev/null | grep -iE 'vga|3d|display' | head -n1 | cut -d: -f3- | sed 's/^ *//; s/ (rev .*//')\"; " +
            "printf 'DF=%s\\n' \"$(df -hT / 2>/dev/null | tail -n1)\""
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                let cores = "";
                let threads = "";
                for (let i = 0; i < lines.length; ++i) {
                    const line = lines[i];
                    const eq = line.indexOf("=");
                    if (eq === -1) continue;
                    const k = line.slice(0, eq);
                    const v = line.slice(eq + 1).trim();
                    if (!v) continue;
                    if (k === "OS") root.osName = v;
                    else if (k === "KERNEL") root.kernel = v;
                    else if (k === "ARCH") root.arch = v;
                    else if (k === "HOST") root.hostname = v;
                    else if (k === "SHELL") root.shellName = v;
                    else if (k === "HYPR") root.hyprVersion = v + " (Wayland)";
                    else if (k === "CPU") root.cpuModel = v.replace(/\(R\)|\(TM\)|CPU @.*/g, "").replace(/\s+/g, " ").trim();
                    else if (k === "CORES") cores = v;
                    else if (k === "THREADS") threads = v;
                    else if (k === "GPU") root.gpuName = v.replace(/Corporation |Integrated Graphics Controller/g, "").replace(/\s+/g, " ").trim();
                    else if (k === "DF") {
                        const cols = v.split(/\s+/);
                        // Filesystem Type Size Used Avail Use% Mounted
                        if (cols.length >= 6) {
                            const fs = cols[1];
                            const size = cols[2];
                            const used = cols[3];
                            const avail = cols[4];
                            const pct = cols[5];
                            root.storageTotal = size + " (" + fs + ")";
                            root.storageDetail = used + " used • " + avail + " free (" + pct + ")";
                        }
                    }
                }
                if (cores && threads) root.cpuCores = cores + " Cores / " + threads + " Threads";
                else if (threads) root.cpuCores = threads + " Threads";
                const np = parseInt(threads, 10);
                if (np > 0) root.cpuThreadCount = np;
            }
        }
    }

    function refreshSpecs() {
        specsProc.running = true;
        statsProc.running = true;
    }

    Timer {
        interval: 3000
        running: root.monitorActive && !root.suspended
        repeat: true
        onTriggered: {
            statsProc.running = true;
            psProc.running = true;
            appsProc.running = true;
        }
    }

    Timer {
        interval: 10000
        running: !root.monitorActive && !root.suspended
        repeat: true
        onTriggered: tempProc.running = true
    }

    Timer {
        interval: 1500
        running: true
        repeat: false
        onTriggered: {
            statsProc.running = true;
            specsProc.running = true;
        }
    }
}
