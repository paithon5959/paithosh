#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHELL_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
SVC_QML="$SHELL_DIR/services/KdeConnectService.qml"

echo "[1/3] Checking real kdeconnect-cli under LC_ALL=C.UTF-8..."
LOCALE_OUT="$(env LC_ALL=C.UTF-8 kdeconnect-cli -l 2>&1)"
if echo "$LOCALE_OUT" | grep -qi "Detected locale"; then
    echo "FAIL: Locale warning emitted by kdeconnect-cli: $LOCALE_OUT" >&2
    exit 1
fi
env LC_ALL=C.UTF-8 kdeconnect-cli -a --id-name-only >/dev/null
env LC_ALL=C.UTF-8 kdeconnect-cli -b >/dev/null

echo "[2/3] Unit-testing KdeConnectService parsers & URI normalization..."
node - "$SVC_QML" <<'NODE'
const fs = require("fs");
const assert = require("assert");

const src = fs.readFileSync(process.argv[2], "utf8");

function extractFn(name) {
    const start = src.indexOf(`function ${name}(`);
    if (start === -1) throw new Error(`Missing function ${name}`);
    let i = src.indexOf("{", start);
    let depth = 0;
    for (; i < src.length; i++) {
        if (src[i] === "{") depth++;
        else if (src[i] === "}") {
            depth--;
            if (depth === 0) return src.slice(start, i + 1);
        }
    }
    throw new Error(`Unbalanced braces for ${name}`);
}

const helpers = new Function(`
    ${extractFn("parseDeviceList")}
    ${extractFn("parseAvailableList")}
    ${extractFn("parseBackendList")}
    ${extractFn("normalizeDropTargets")}
    return { parseDeviceList, parseAvailableList, parseBackendList, normalizeDropTargets };
`)();

// 1. Device list parsing (exact kdeconnect-cli 26.08.3 format: "on <addr> via <backend>" BEFORE "(status)", incl. IPv6 & colons in name)
const devs = helpers.parseDeviceList(
    "- Paithon: d5be4275_3341_412e_85bd_c53e92f9835c on 192.168.17.145 via LAN (paired and reachable)\n" +
    "- Old Phone: dev_2 (paired)\n" +
    "- My: Tablet: dev_3 on fe80::1%wlan0 via LAN (reachable)\n" +
    "- Stranger: dev_4 (unpaired)\n" +
    "4 devices found\n"
);
assert.strictEqual(devs.length, 4);
assert.deepStrictEqual(devs[0], { id: "d5be4275_3341_412e_85bd_c53e92f9835c", name: "Paithon", paired: true, reachable: true, online: true });
assert.deepStrictEqual(devs[1], { id: "dev_2", name: "Old Phone", paired: true, reachable: false, online: false });
assert.deepStrictEqual(devs[2], { id: "dev_3", name: "My: Tablet", paired: false, reachable: true, online: false });
assert.deepStrictEqual(devs[3], { id: "dev_4", name: "Stranger", paired: false, reachable: false, online: false });
assert.deepStrictEqual(helpers.parseDeviceList("0 devices found\n"), []);

// 2. Available list parsing
const avail = helpers.parseAvailableList("dev_1 Pixel 8 Pro\ndev_4 My: Fold 6\n2 devices found\n");
assert.strictEqual(avail.length, 2);
assert.strictEqual(avail[0].id, "dev_1");
assert.strictEqual(avail[0].name, "Pixel 8 Pro");
assert.strictEqual(avail[1].id, "dev_4");
assert.strictEqual(avail[1].name, "My: Fold 6");
assert.deepStrictEqual(helpers.parseAvailableList("0 devices found\n"), []);

// 3. Backend list parsing
const backends = helpers.parseBackendList("Bluetooth (beta)|bluetooth|disabled\nLAN|lan|enabled\n");
assert.deepStrictEqual(backends, [
    { label: "Bluetooth (beta)", id: "bluetooth", enabled: false },
    { label: "LAN", id: "lan", enabled: true }
]);

// 4. Drop URI / path / URL / text normalization
const items = helpers.normalizeDropTargets([
    "# comment\r\nfile:///tmp/%E1%BA%A2nh%20m%C3%A0n%20h%C3%ACnh/T%E1%BB%87p%20th%E1%BB%AD%20%231.png\r\nfile://localhost/tmp/plain%20doc.pdf\r\n",
    "https://example.org/hello?a=1",
    "/tmp/malformed%ZZfile.txt",
    "quick note"
]);
assert.strictEqual(items.length, 5);
assert.deepStrictEqual(items[0], {
    kind: "file",
    value: "/tmp/Ảnh màn hình/Tệp thử #1.png",
    baseName: "Tệp thử #1.png"
});
assert.deepStrictEqual(items[1], {
    kind: "file",
    value: "/tmp/plain doc.pdf",
    baseName: "plain doc.pdf"
});
assert.strictEqual(items[2].kind, "url");
assert.strictEqual(items[2].value, "https://example.org/hello?a=1");
assert.strictEqual(items[3].kind, "file");
assert.strictEqual(items[3].value, "/tmp/malformed%ZZfile.txt");
assert.strictEqual(items[4].kind, "text");
assert.strictEqual(items[4].value, "quick note");

// 5. Small-file / fast-finish poll-gap guard in _finishWatch
const runFinishWatch = new Function("root", "dropHideTimer", `
    ${extractFn("_finishWatch")}
    _finishWatch();
`);
function checkInterrupted(sockSeen, watchTotal, lastSum, speedEma) {
    let fellBack = false;
    const root = {
        _sockSeen: sockSeen, _watchTotal: watchTotal, _lastSum: lastSum, _speedEma: speedEma,
        _stopWatch() {}, _finishShareFallback() { fellBack = true; },
        dropStatusChanged() {}, sending: true, transferActive: true, transferProgress: 1, transferSpeedText: "", lastError: ""
    };
    runFinishWatch(root, { restart() {} });
    return !fellBack && root.lastError === "Transfer interrupted";
}
assert.strictEqual(checkInterrupted(true, 39100, 0, 0), false, "39 KB file seen at handshake must not be marked interrupted");
assert.strictEqual(checkInterrupted(true, 187400, 50000, 0), false, "187 KB file finishing between 400ms polls must not be marked interrupted");
assert.strictEqual(checkInterrupted(true, 10 * 1024 * 1024, 3.8 * 1024 * 1024, 3 * 1024 * 1024), true, "10 MB file stalled at 38% must be marked interrupted");
assert.strictEqual(checkInterrupted(true, 10 * 1024 * 1024, 9.5 * 1024 * 1024, 3 * 1024 * 1024), false, "10 MB file at 95% must not be marked interrupted");
console.log("Unit assertions passed.");
NODE

echo "[3/3] End-to-end Quickshell + mock kdeconnect-cli pre-flight drop test..."
TMP_DIR="$(mktemp -d /tmp/kdec-test-XXXXXX)"
MOCK_BIN="$TMP_DIR/bin"
MOCK_LOG="$TMP_DIR/cli.log"
MOCK_MODE="$TMP_DIR/mode"
RESULT_JSON="$TMP_DIR/result.json"
mkdir -p "$MOCK_BIN"
echo "offline" > "$MOCK_MODE"
: > "$MOCK_LOG"

cleanup() {
    if [[ -n "${QS_PID:-}" ]]; then
        kill "$QS_PID" 2>/dev/null || true
        wait "$QS_PID" 2>/dev/null || true
    fi
    rm -rf "$TMP_DIR"
}
trap cleanup EXIT

cat > "$MOCK_BIN/kdeconnect-cli" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
LOG_FILE="__MOCK_LOG__"
MODE_FILE="__MOCK_MODE__"
{
    printf "CALL:"
    for a in "$@"; do
        printf " [%s]" "$a"
    done
    printf "\n"
} >> "$LOG_FILE"

MODE="$(cat "$MODE_FILE" 2>/dev/null || echo offline)"
ARGS=" $* "

if [[ "$ARGS" == *" -l "* ]] || [[ "${1:-}" == "-l" ]]; then
    if [[ "$MODE" == "online" ]]; then
        printf -- "- My: Pixel 9: dev_999 on 192.168.1.42 via LAN (paired and reachable)\n1 device found\n"
    else
        printf -- "- My: Pixel 9: dev_999 (paired)\n1 device found\n"
    fi
    exit 0
fi

if [[ "$ARGS" == *" --list-available "* ]]; then
    if [[ "$MODE" == "online" ]]; then
        printf -- "dev_999 My: Pixel 9\n"
    else
        printf -- "0 devices found\n"
    fi
    exit 0
fi

if [[ "$ARGS" == *" -b "* ]] || [[ "${1:-}" == "-b" ]]; then
    printf -- "Bluetooth (beta)|bluetooth|disabled\nLAN|lan|enabled\n"
    exit 0
fi

if [[ "$ARGS" == *" --my-id "* ]]; then
    printf -- "host_local_123\n"
    exit 0
fi

exit 0
MOCK
sed -i "s|__MOCK_LOG__|$MOCK_LOG|g; s|__MOCK_MODE__|$MOCK_MODE|g" "$MOCK_BIN/kdeconnect-cli"
chmod +x "$MOCK_BIN/kdeconnect-cli"

cat > "$TMP_DIR/shell.qml" <<QML
import QtQuick
import Quickshell
import Quickshell.Io
import "file://$SHELL_DIR/services"

Scope {
    id: root
    property int phase: 0
    property var events: []

    Connections {
        target: KdeConnectService
        function onDropStatusChanged(active, message, tone) {
            root.events.push({ phase: root.phase, active: active, message: message, tone: tone });
            if (root.phase === 1 && active && tone === "warn") {
                root.phase = 2;
                switchOnlineProc.running = true;
            } else if (root.phase === 2 && active && tone === "ok") {
                root.phase = 3;
                writeResultProc.command = ["sh", "-c", "printf '%s' \"\$1\" > '$RESULT_JSON'", "sh", JSON.stringify(root.events)];
                writeResultProc.running = true;
            }
        }
    }

    Process {
        id: switchOnlineProc
        command: ["sh", "-c", "printf 'online' > '$MOCK_MODE'"]
        onExited: {
            KdeConnectService.handleIslandDrop([
                "file:///tmp/%E1%BA%A2nh%20m%C3%A0n%20h%C3%ACnh/test%20file.png",
                "file:///tmp/doc%20%232.pdf"
            ]);
        }
    }

    Process {
        id: writeResultProc
    }

    Timer {
        interval: 200
        running: true
        repeat: false
        onTriggered: {
            root.phase = 1;
            KdeConnectService.handleIslandDrop(["file:///tmp/%E1%BA%A2nh%20m%C3%A0n%20h%C3%ACnh/test%20file.png"]);
        }
    }
}
QML

PATH="$MOCK_BIN:$PATH" qs -p "$TMP_DIR/shell.qml" >"$TMP_DIR/qs.log" 2>&1 &
QS_PID=$!

for _ in $(seq 1 120); do
    if [[ -s "$RESULT_JSON" ]]; then
        break
    fi
    sleep 0.1
done

if [[ ! -s "$RESULT_JSON" ]]; then
    echo "FAIL: Quickshell mock test timed out. Log:" >&2
    cat "$TMP_DIR/qs.log" >&2 || true
    cat "$MOCK_LOG" >&2 || true
    exit 1
fi

node - "$RESULT_JSON" "$MOCK_LOG" <<'NODE'
const fs = require("fs");
const assert = require("assert");

const events = JSON.parse(fs.readFileSync(process.argv[2], "utf8"));
const calls = fs.readFileSync(process.argv[3], "utf8").trim().split("\n");

// Phase 1 (offline): must warn "No phone connected" and NEVER call --share
const p1Warn = events.find(e => e.phase === 1 && e.tone === "warn");
assert.ok(p1Warn, "Expected offline warning event");
assert.strictEqual(p1Warn.message, "No phone connected");

const shareCalls = calls.filter(l => l.includes("[--share]"));
assert.strictEqual(shareCalls.length, 2, `Expected exactly 2 --share calls (only in online phase), got ${shareCalls.length}`);
assert.ok(shareCalls[0].includes("[-d] [dev_999] [--share] [/tmp/Ảnh màn hình/test file.png]"), shareCalls[0]);
assert.ok(shareCalls[1].includes("[-d] [dev_999] [--share] [/tmp/doc #2.pdf]"), shareCalls[1]);

// Phase 2 (online): must emit final ok status with file count and device name
const p2Ok = events.find(e => e.phase === 2 && e.tone === "ok");
assert.ok(p2Ok, "Expected online ok event");
assert.strictEqual(p2Ok.message, "Sent 2 files → My: Pixel 9");
console.log("End-to-end Quickshell pre-flight drop checks passed.");
NODE

echo "PASS: KDE Connect CLI, parser, URI decode, and pre-flight drop guard verified."
