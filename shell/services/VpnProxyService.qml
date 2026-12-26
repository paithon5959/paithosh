pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    // WireGuard state
    property var tunnels: []          // [{ name, path, active, endpoint, dns, address, allowedIps, userOwned }]
    property string activeTunnel: ""
    readonly property bool vpnActive: activeTunnel !== ""
    readonly property bool anyVpnActive: vpnActive || tsConnected
    property bool busy: false
    property string busyTunnel: ""
    property string lastError: ""

    // Tailscale Remote Access state
    property bool tsInstalled: false
    property bool tsDaemonRunning: false
    property bool tsOperatorReady: false
    property string tsBackendState: ""
    property bool tsLoggedIn: false
    property bool tsConnected: false
    property string tsSelfIp: ""
    property string tsSelfDns: ""
    property string tsSelfHostname: ""
    property string tsAccountName: ""
    property string tsTailnetName: ""
    property bool tsShieldsUp: false
    property string tsConnectionMode: "p2p"
    property string tsAuthUrl: ""
    property var tsPeers: []
    property bool tsBusy: false
    property bool tsMethodsBusy: false
    property bool tsWaitingLogin: false
    property string tsError: ""
    property bool tsPageOpen: false
    property bool tsPreviewMode: false
    onTsPageOpenChanged: {
        if (tsPageOpen && !tsPreviewMode && BackendService.ready) refreshTailscale();
    }

    signal importCompleted()

    // Selected / active tunnel details for summary
    readonly property var currentTunnelObj: {
        for (let i = 0; i < tunnels.length; ++i) {
            if (tunnels[i].active) return tunnels[i];
        }
        return tunnels.length > 0 ? tunnels[0] : null;
    }
    readonly property string vpnEndpoint: currentTunnelObj && currentTunnelObj.endpoint ? currentTunnelObj.endpoint : "—"
    readonly property string vpnDns: currentTunnelObj && currentTunnelObj.dns ? currentTunnelObj.dns : "—"

    // Proxy state
    property bool proxyEnabled: false
    property string proxyHost: "127.0.0.1"
    property int proxyPort: 7890
    property string socksHost: "127.0.0.1"
    property int socksPort: 7891
    property string noProxy: "localhost,127.0.0.1,::1"
    property bool proxyBusy: false

    readonly property string userWgDir: (Quickshell.env("HOME") || "/tmp") + "/.config/paithosh/wg"
    readonly property string proxyEnvPath: (Quickshell.env("HOME") || "/tmp") + "/.config/paithosh/proxy.env"

    Timer {
        interval: 1800
        running: true
        repeat: false
        onTriggered: {
            root.refresh();
            if (BackendService.ready && !root.tsPreviewMode) root.refreshTailscale();
        }
    }

    Connections {
        target: BackendService
        function onReadyChanged() {
            if (BackendService.ready && !root.tsPreviewMode) root.refreshTailscale();
        }
    }

    function refresh() {
        listProc.running = true;
    }

    function parseWgConfig(text) {
        const res = { endpoint: "", dns: "", address: "", allowedIps: "" };
        const lines = text.split("\n");
        for (let i = 0; i < lines.length; ++i) {
            const line = lines[i].trim();
            if (!line || line.startsWith("#") || line.startsWith(";")) continue;
            const eq = line.indexOf("=");
            if (eq === -1) continue;
            const key = line.slice(0, eq).trim().toLowerCase();
            const val = line.slice(eq + 1).trim();
            if (key === "endpoint" && !res.endpoint) res.endpoint = val;
            else if (key === "dns" && !res.dns) res.dns = val;
            else if (key === "address" && !res.address) res.address = val;
            else if (key === "allowedips" && !res.allowedIps) res.allowedIps = val;
        }
        return res;
    }

    function sanitizeName(name) {
        return name.trim().replace(/[^a-zA-Z0-9_-]/g, "").slice(0, 15);
    }

    function toggleTunnel(name) {
        if (busy) return;
        let target = null;
        for (let i = 0; i < tunnels.length; ++i) {
            if (tunnels[i].name === name) {
                target = tunnels[i];
                break;
            }
        }
        if (!target) return;

        lastError = "";
        busy = true;
        busyTunnel = name;
        const action = target.active ? "down" : "up";
        const disconnectingTs = !target.active && root.tsConnected;
        const title = target.active ? "Disconnect WireGuard" : "Connect WireGuard";
        const desc = (target.active ? "Disconnect" : "Connect") + " tunnel \"" + name + "\" using wg-quick."
            + (disconnectingTs ? " Tailscale will be disconnected first to avoid routing conflicts." : "");
        BackupService.runPrivileged(
            title,
            desc,
            target.active ? "Disconnect" : "Connect",
            [
                "bash", "-c",
                (disconnectingTs ? "tailscale down >/dev/null 2>&1 || true; " : "") +
                "wg-quick \"$1\" \"$2\" || exit $?; " +
                "ss -4 -tK state established 'not dst 127.0.0.0/8 and not dst 192.168.0.0/16 and not dst 10.0.0.0/8 and not dst 172.16.0.0/12' >/dev/null 2>&1 || true; " +
                "ss -4 -uK state established 'not dst 127.0.0.0/8 and not dst 192.168.0.0/16 and not dst 10.0.0.0/8 and not dst 172.16.0.0/12 and dport = :443' >/dev/null 2>&1 || true; " +
                "resolvectl flush-caches >/dev/null 2>&1 || true",
                "sh", action, target.path
            ],
            (ok, parsed, out, err, code) => {
                root.busy = false;
                root.busyTunnel = "";
                if (!ok) {
                    const errText = (err || "").trim();
                    if (errText) {
                        root.lastError = errText.split("\n").slice(-2).join(" ");
                    } else if (!root.lastError) {
                        root.lastError = "wg-quick failed (exit " + code + ")";
                    }
                    SoundService.playActionError();
                } else {
                    if (action === "up") SoundService.playVpnOn();
                    else SoundService.playVpnOff();
                }
                root.refresh();
                if (disconnectingTs) root.refreshTailscale();
            },
            null,
            true
        );
    }

    function importConfigFile() {
        if (busy) return;
        lastError = "";
        filePickerProc.running = true;
    }

    function normalizeConfig(content) {
        let out = content.split("\n").map(line => {
            const m = line.match(/^(\s*(?:Address|DNS|AllowedIPs)\s*=\s*)(.+)$/i);
            if (!m) return line;
            const parts = m[2].split(",").map(s => s.trim()).filter(Boolean);
            const v4 = parts.filter(p => p.indexOf(":") === -1);
            return v4.length > 0 ? (m[1] + v4.join(", ")) : line;
        }).join("\n");
        if (!/^\s*MTU\s*=/im.test(out)) {
            out = out.replace(/(\[Interface\][^\n]*\n?)/i, "$1MTU = 1280\n");
        }
        return out;
    }

    function _shellSingleQuote(val) {
        return "'" + String(val ?? "").replace(/[\r\n\0]/g, "").replace(/'/g, "'\\''") + "'";
    }

    function _btoaUtf8(str) {
        return Qt.btoa(unescape(encodeURIComponent(String(str ?? ""))));
    }

    function saveConfigText(rawName, content) {
        const name = sanitizeName(rawName);
        if (!name) {
            lastError = "Invalid tunnel name (use letters, numbers, - or _).";
            return false;
        }
        if (!content || content.indexOf("[Interface]") === -1) {
            lastError = "Invalid wg-quick config: missing [Interface] section.";
            return false;
        }
        lastError = "";
        const b64 = _btoaUtf8(normalizeConfig(content));
        const dest = userWgDir + "/" + name + ".conf";
        saveConfigProc.command = [
            "bash", "-c",
            "mkdir -p \"$1\" && (umask 077 && printf '%s' \"$2\" | base64 -d > \"$3\") && chmod 600 \"$3\"",
            "sh", userWgDir, b64, dest
        ];
        saveConfigProc.running = true;
        return true;
    }

    function deleteConfig(name) {
        if (busy) return;
        const target = tunnels.find(t => t.name === name);
        if (!target || !target.userOwned) return;
        if (target.active) {
            lastError = "Disconnect tunnel before deleting.";
            return;
        }
        lastError = "";
        deleteProc.command = ["rm", "-f", target.path];
        deleteProc.running = true;
    }

    function loadProxySettings() {
        proxyReadProc.running = true;
    }

    function applyProxySettings(enabled, hHost, hPort, sHost, sPort, noProx) {
        proxyEnabled = enabled;
        proxyHost = hHost.trim() || "127.0.0.1";
        proxyPort = parseInt(hPort, 10) || 7890;
        socksHost = sHost.trim() || proxyHost;
        socksPort = parseInt(sPort, 10) || 7891;
        noProxy = noProx.trim() || "localhost,127.0.0.1,::1";

        proxyBusy = true;
        const mode = proxyEnabled ? "manual" : "none";
        const envContent = proxyEnabled
            ? ("export HTTP_PROXY=" + _shellSingleQuote("http://" + proxyHost + ":" + proxyPort) + "\n" +
               "export HTTPS_PROXY=" + _shellSingleQuote("http://" + proxyHost + ":" + proxyPort) + "\n" +
               "export ALL_PROXY=" + _shellSingleQuote("socks5://" + socksHost + ":" + socksPort) + "\n" +
               "export NO_PROXY=" + _shellSingleQuote(noProxy) + "\n")
            : "# Proxy disabled\n";
        const b64Env = _btoaUtf8(envContent);

        proxyWriteProc.command = [
            "bash", "-c",
            "gsettings set org.gnome.system.proxy mode \"$1\" && " +
            "gsettings set org.gnome.system.proxy.http host \"$2\" && " +
            "gsettings set org.gnome.system.proxy.http port \"$3\" && " +
            "gsettings set org.gnome.system.proxy.https host \"$2\" && " +
            "gsettings set org.gnome.system.proxy.https port \"$3\" && " +
            "gsettings set org.gnome.system.proxy.socks host \"$4\" && " +
            "gsettings set org.gnome.system.proxy.socks port \"$5\" && " +
            "mkdir -p \"$(dirname \"$6\")\" && printf '%s' \"$7\" | base64 -d > \"$6\"",
            "sh",
            mode,
            proxyHost,
            String(proxyPort),
            socksHost,
            String(socksPort),
            proxyEnvPath,
            b64Env
        ];
        proxyWriteProc.running = true;
    }

    // List active wireguard interfaces & .conf files
    Process {
        id: listProc
        command: [
            "bash", "-c",
            "mkdir -p \"$1\"; " +
            "echo '===ACTIVE==='; " +
            "ip -o link show type wireguard 2>/dev/null | awk -F': ' '{print $2}' | cut -d'@' -f1; " +
            "echo '===FILES==='; " +
            "for f in \"$1\"/*.conf /etc/wireguard/*.conf; do " +
            "  [ -e \"$f\" ] || continue; " +
            "  echo \"---FILE:$f---\"; " +
            "  cat \"$f\" 2>/dev/null || echo '__UNREADABLE__'; " +
            "done",
            "sh", root.userWgDir
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.split("\n");
                let section = "";
                const activeSet = {};
                const parsed = [];
                let curPath = "";
                let curLines = [];

                function flushFile() {
                    if (!curPath) return;
                    const base = curPath.split("/").pop();
                    const name = base.replace(/\.conf$/, "");
                    const content = curLines.join("\n");
                    const meta = content.indexOf("__UNREADABLE__") !== -1
                        ? { endpoint: "Requires root to read", dns: "—", address: "—", allowedIps: "—" }
                        : root.parseWgConfig(content);
                    parsed.push({
                        name: name,
                        path: curPath,
                        active: !!activeSet[name],
                        endpoint: meta.endpoint || "—",
                        dns: meta.dns || "—",
                        address: meta.address || "—",
                        allowedIps: meta.allowedIps || "—",
                        userOwned: curPath.indexOf(root.userWgDir) === 0
                    });
                    curPath = "";
                    curLines = [];
                }

                for (let i = 0; i < lines.length; ++i) {
                    const l = lines[i];
                    if (l === "===ACTIVE===") { section = "active"; continue; }
                    if (l === "===FILES===") { section = "files"; continue; }
                    if (section === "active") {
                        const iface = l.trim();
                        if (iface) activeSet[iface] = true;
                    } else if (section === "files") {
                        if (l.startsWith("---FILE:") && l.endsWith("---")) {
                            flushFile();
                            curPath = l.slice(8, -3);
                        } else if (curPath) {
                            curLines.push(l);
                        }
                    }
                }
                flushFile();

                let act = "";
                for (let j = 0; j < parsed.length; ++j) {
                    if (parsed[j].active) {
                        act = parsed[j].name;
                        break;
                    }
                }
                if (!act) {
                    const keys = Object.keys(activeSet);
                    if (keys.length > 0) act = keys[0];
                }
                root.activeTunnel = act;
                root.tunnels = parsed;
            }
        }
    }

    Process {
        id: filePickerProc
        command: [
            "zenity", "--file-selection",
            "--title=Import WireGuard (.conf) Config",
            "--file-filter=WireGuard Config (*.conf) | *.conf",
            "--file-filter=All Files | *"
        ]
        property bool pickedFile: false
        onRunningChanged: if (running) pickedFile = false
        stdout: StdioCollector {
            onStreamFinished: {
                const picked = text.trim();
                if (!picked) return;
                filePickerProc.pickedFile = true;
                const base = picked.split("/").pop().replace(/\.conf$/i, "");
                filePickerProc.pendingName = root.sanitizeName(base) || "wg0";
                importReadProc.command = ["cat", picked];
                importReadProc.running = true;
            }
        }
        property string pendingName: "wg0"
        onExited: () => {
            if (!pickedFile) root.importCompleted();
        }
    }

    Process {
        id: importReadProc
        property string _buf: ""
        stdout: StdioCollector {
            onStreamFinished: importReadProc._buf = text || ""
        }
        onExited: (exitCode) => {
            if (exitCode !== 0 || !root.saveConfigText(filePickerProc.pendingName, importReadProc._buf)) {
                if (root.lastError === "") root.lastError = "Failed to import config file.";
            }
            root.importCompleted();
        }
    }

    Process {
        id: saveConfigProc
        onExited: (exitCode) => {
            if (exitCode !== 0) root.lastError = "Failed to save config file.";
            root.refresh();
        }
    }

    Process {
        id: deleteProc
        onExited: () => root.refresh()
    }

    Process {
        id: proxyReadProc
        command: [
            "bash", "-c",
            "echo \"mode=$(gsettings get org.gnome.system.proxy mode 2>/dev/null)\"; " +
            "echo \"hhost=$(gsettings get org.gnome.system.proxy.http host 2>/dev/null)\"; " +
            "echo \"hport=$(gsettings get org.gnome.system.proxy.http port 2>/dev/null)\"; " +
            "echo \"shost=$(gsettings get org.gnome.system.proxy.socks host 2>/dev/null)\"; " +
            "echo \"sport=$(gsettings get org.gnome.system.proxy.socks port 2>/dev/null)\""
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                for (let i = 0; i < lines.length; ++i) {
                    const eq = lines[i].indexOf("=");
                    if (eq === -1) continue;
                    const k = lines[i].slice(0, eq);
                    const v = lines[i].slice(eq + 1).trim().replace(/^'|'$/g, "");
                    if (k === "mode") root.proxyEnabled = (v === "manual");
                    else if (k === "hhost" && v) root.proxyHost = v;
                    else if (k === "hport" && parseInt(v, 10) > 0) root.proxyPort = parseInt(v, 10);
                    else if (k === "shost" && v) root.socksHost = v;
                    else if (k === "sport" && parseInt(v, 10) > 0) root.socksPort = parseInt(v, 10);
                }
            }
        }
    }

    Process {
        id: proxyWriteProc
        onExited: (exitCode) => {
            root.proxyBusy = false;
            if (exitCode !== 0) root.lastError = "Failed to update system proxy.";
        }
    }

    // ==================== TAILSCALE REMOTE ACCESS ====================

    function refreshTailscale() {
        if (tsPreviewMode || !BackendService.ready || tsStatusProc.running) return;
        tsStatusProc.command = BackendService.internalCmd("tailscale", ["status"]);
        tsStatusProc.running = true;
    }

    function setupTailscale() {
        if (tsPreviewMode || tsBusy) return;
        tsError = "";
        tsBusy = true;
        const user = (Quickshell.env("USER") || "").trim();
        BackupService.runPrivileged(
            "Enable Tailscale Remote VPN",
            "Start the Tailscale background service and allow your user to connect/disconnect without password prompts.",
            "Enable Service",
            [
                "bash", "-c",
                "systemctl enable --now tailscaled || exit $?; " +
                "if [ -n \"$1\" ]; then tailscale set --operator=\"$1\" || exit $?; fi",
                "sh", user
            ],
            (ok, parsed, out, err, code) => {
                root.tsBusy = false;
                root.tsMethodsBusy = false;
                if (!ok) {
                    const msg = (err || "").trim();
                    root.tsError = msg ? msg.split("\n").slice(-2).join(" ") : ("Setup failed (exit " + code + ")");
                }
                root.refreshTailscale();
            },
            null,
            true
        );
    }

    function disableTailscale() {
        if (tsPreviewMode || tsBusy) return;
        tsError = "";
        tsBusy = true;
        tsWaitingLogin = false;
        BackupService.runPrivileged(
            "Disable Tailscale Service",
            "Disconnect Tailscale and stop/disable the background daemon until you enable it again.",
            "Disable Service",
            [
                "bash", "-c",
                "tailscale down >/dev/null 2>&1 || true; systemctl disable --now tailscaled || exit $?"
            ],
            (ok, parsed, out, err, code) => {
                root.tsBusy = false;
                root.tsMethodsBusy = false;
                if (!ok) {
                    const msg = (err || "").trim();
                    root.tsError = msg ? msg.split("\n").slice(-2).join(" ") : ("Disable failed (exit " + code + ")");
                }
                root.refreshTailscale();
            },
            null,
            true
        );
    }

    function _ensureWireGuardDownThen(nextFn) {
        if (!root.vpnActive) {
            nextFn();
            return;
        }
        const activeObj = root.tunnels.find(t => t.active);
        const targetArg = activeObj ? activeObj.path : root.activeTunnel;
        root.tsBusy = true;
        BackupService.runPrivileged(
            "Switch to Tailscale",
            "Disconnect active WireGuard tunnel \"" + root.activeTunnel + "\" before connecting Tailscale to avoid routing conflicts.",
            "Switch",
            [
                "bash", "-c",
                "wg-quick down \"$1\" || exit $?; resolvectl flush-caches >/dev/null 2>&1 || true",
                "sh", targetArg
            ],
            (ok, parsed, out, err, code) => {
                root.tsBusy = false;
                root.tsMethodsBusy = false;
                root.refresh();
                if (!ok) {
                    const msg = (err || "").trim();
                    root.tsError = msg ? msg.split("\n").slice(-2).join(" ") : ("Failed to disconnect WireGuard (exit " + code + ")");
                    return;
                }
                nextFn();
            },
            null,
            true
        );
    }

    function tailscaleSignIn(authKey) {
        if (tsPreviewMode || !BackendService.ready || tsBusy) return;
        tsError = "";
        const key = String(authKey || "").trim();
        _ensureWireGuardDownThen(() => {
            root.tsBusy = true;
            const args = ["up"];
            if (key !== "") {
                args.push("--auth-key", key);
            }
            tsActionProc.actionKind = "up";
            tsActionProc.command = BackendService.internalCmd("tailscale", args);
            tsActionProc.running = true;
        });
    }

    function tailscaleCancelLogin() {
        tsWaitingLogin = false;
    }

    function tailscaleSetConnected(enable) {
        if (tsPreviewMode || !BackendService.ready || tsBusy) return;
        tsError = "";
        if (enable) {
            _ensureWireGuardDownThen(() => {
                root.tsBusy = true;
                tsActionProc.actionKind = "up";
                tsActionProc.command = BackendService.internalCmd("tailscale", ["up"]);
                tsActionProc.running = true;
            });
            return;
        }
        tsBusy = true;
        tsActionProc.actionKind = "down";
        tsActionProc.command = BackendService.internalCmd("tailscale", ["down"]);
        tsActionProc.running = true;
    }

    function tailscaleSetShieldsUp(enable) {
        if (tsPreviewMode || !BackendService.ready || tsBusy) return;
        tsError = "";
        tsBusy = true;
        tsActionProc.actionKind = "shields";
        tsActionProc.command = BackendService.internalCmd("tailscale", ["shields", enable ? "on" : "off"]);
        tsActionProc.running = true;
    }

    function tailscaleSetConnectionMode(mode) {
        const m = String(mode || "p2p");
        if (m === tsConnectionMode && tsPreviewMode) return;
        tsConnectionMode = m;
        if (tsPreviewMode || !BackendService.ready || tsBusy || tsMethodsBusy) return;
        tsError = "";
        tsMethodsBusy = true;
        tsActionProc.actionKind = "methods";
        tsActionProc.command = BackendService.internalCmd("tailscale", [
            "methods",
            "--peer-relay=" + (m === "peer_relay" ? "true" : "false"),
            "--accept-routes=" + (m === "subnet_routes" ? "true" : "false"),
            "--lan-access=" + (m === "lan_access" ? "true" : "false")
        ]);
        tsActionProc.running = true;
    }

    function tailscaleSignOut() {
        if (tsPreviewMode || !BackendService.ready || tsBusy) return;
        tsError = "";
        tsBusy = true;
        tsWaitingLogin = false;
        tsActionProc.actionKind = "logout";
        tsActionProc.command = BackendService.internalCmd("tailscale", ["logout"]);
        tsActionProc.running = true;
    }

    function openTailscaleLoginUrl() {
        if (tsAuthUrl !== "") {
            Quickshell.execDetached(["xdg-open", tsAuthUrl]);
        }
    }

    function setTailscalePreview(mode) {
        const m = String(mode || "off");
        if (m === "off") {
            tsPreviewMode = false;
            tsWaitingLogin = false;
            tsError = "";
            if (BackendService.ready) refreshTailscale();
            return;
        }
        tsPreviewMode = true;
        tsBusy = false;
        tsMethodsBusy = false;
        tsError = "";
        tsInstalled = true;
        if (m === "needs_setup") {
            tsDaemonRunning = false;
            tsOperatorReady = false;
            tsBackendState = "DaemonStopped";
            tsLoggedIn = false;
            tsConnected = false;
            tsWaitingLogin = false;
            tsSelfIp = "";
            tsSelfDns = "";
            tsAccountName = "";
            tsTailnetName = "";
            tsShieldsUp = false;
            tsConnectionMode = "p2p";
            tsAuthUrl = "";
            tsPeers = [];
        } else if (m === "needs_login") {
            tsDaemonRunning = true;
            tsOperatorReady = true;
            tsBackendState = "NeedsLogin";
            tsLoggedIn = false;
            tsConnected = false;
            tsWaitingLogin = true;
            tsSelfIp = "";
            tsSelfDns = "";
            tsAccountName = "";
            tsTailnetName = "";
            tsShieldsUp = false;
            tsAuthUrl = "https://login.tailscale.com/a/preview-token";
            tsPeers = [];
        } else {
            tsDaemonRunning = true;
            tsOperatorReady = true;
            tsBackendState = "Running";
            tsLoggedIn = true;
            tsConnected = true;
            tsWaitingLogin = false;
            tsSelfIp = "100.64.0.10";
            tsSelfDns = "paithosh-pc.tailnet.ts.net";
            tsSelfHostname = "paithosh-pc";
            tsAccountName = "user@example.com";
            tsTailnetName = "tailnet.ts.net";
            tsShieldsUp = (m === "shields_up");
            tsConnectionMode = "p2p";
            tsAuthUrl = "";
            tsPeers = [
                { id: "peer-1", name: "pixel-phone", dnsName: "pixel-phone.tailnet.ts.net", ip: "100.64.0.18", os: "android", online: true },
                { id: "peer-2", name: "workstation-backup", dnsName: "workstation-backup.tailnet.ts.net", ip: "100.64.0.24", os: "linux", online: false }
            ];
        }
    }

    Timer {
        id: tsPollTimer
        interval: root.tsWaitingLogin ? 2000 : 5000
        repeat: true
        running: !root.tsPreviewMode && BackendService.ready && (root.tsPageOpen || root.tsWaitingLogin)
        onTriggered: root.refreshTailscale()
    }

    Process {
        id: tsStatusProc
        stdout: StdioCollector {
            onStreamFinished: {
                if (root.tsPreviewMode) return;
                try {
                    const d = JSON.parse(this.text);
                    root.tsInstalled = Boolean(d.installed);
                    root.tsDaemonRunning = Boolean(d.daemonRunning);
                    root.tsOperatorReady = Boolean(d.operatorReady);
                    root.tsBackendState = String(d.backendState || "");
                    root.tsLoggedIn = Boolean(d.loggedIn);
                    root.tsConnected = Boolean(d.connected);
                    root.tsSelfIp = String(d.selfIp || "");
                    root.tsSelfDns = String(d.selfDns || "");
                    root.tsSelfHostname = String(d.selfHostname || "");
                    root.tsAccountName = String(d.accountName || "");
                    root.tsTailnetName = String(d.tailnetName || "");
                    root.tsShieldsUp = Boolean(d.shieldsUp);
                    root.tsConnectionMode = d.peerRelay
                        ? "peer_relay"
                        : (d.acceptRoutes
                            ? "subnet_routes"
                            : (d.allowLanAccess ? "lan_access" : "p2p"));
                    if (d.authUrl) root.tsAuthUrl = String(d.authUrl);
                    root.tsPeers = Array.isArray(d.peers) ? d.peers : [];
                    if (d.error) root.tsError = String(d.error);
                    if (root.tsConnected || root.tsLoggedIn) {
                        root.tsWaitingLogin = false;
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: tsActionProc
        property string actionKind: ""
        property bool _stdoutHandled: false
        onRunningChanged: if (running) _stdoutHandled = false
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = (this.text || "").trim();
                if (raw === "") return;
                tsActionProc._stdoutHandled = true;
                root.tsBusy = false;
                root.tsMethodsBusy = false;
                try {
                    const d = JSON.parse(raw);
                    if (d.ok) {
                        root.tsError = "";
                        if (d.needsLogin) {
                            if (d.authUrl) root.tsAuthUrl = String(d.authUrl);
                            root.tsWaitingLogin = true;
                            if (root.tsAuthUrl !== "") {
                                Quickshell.execDetached(["xdg-open", root.tsAuthUrl]);
                            }
                        } else if (tsActionProc.actionKind === "up" || tsActionProc.actionKind === "logout") {
                            root.tsWaitingLogin = false;
                        }
                    } else if (d.error) {
                        root.tsError = String(d.error);
                    }
                } catch (e) {
                    root.tsError = "Tailscale command failed";
                }
                root.refreshTailscale();
            }
        }
        onExited: function(code) {
            Qt.callLater(function() {
                if (tsActionProc.running || tsActionProc._stdoutHandled) return;
                root.tsBusy = false;
                root.tsMethodsBusy = false;
                if (code !== 0) {
                    root.tsError = "Tailscale command failed (exit " + code + ")";
                }
                root.refreshTailscale();
            });
        }
    }
}
