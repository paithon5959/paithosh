import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs

Scope {
    id: root

    required property var api
    required property string moduleId
    required property string moduleDir

    readonly property string workerScript: root.moduleDir + "/scripts/paithosh-translate.py"

    // Persisted settings
    property string targetLang: "vi"
    property string ocrLangs: "eng+vie"
    property int autoRefreshMs: 2000
    property real overlayOpacity: 0.94

    // Runtime state
    property bool busy: false
    property bool selectingRegion: false
    property bool overlayVisible: false
    property bool pinned: false
    property bool previewActive: false
    property string lastMode: "region"
    property string lastError: ""
    property string lastHash: ""
    property int offsetX: 0
    property int offsetY: 0
    property int regionWidth: 0
    property int regionHeight: 0
    property var blocks: []
    property string plainOrig: ""
    property string plainTrans: ""
    property var history: []
    property int revision: 0

    property bool _pendingExtractOnly: false
    property bool _pendingSilent: false
    property bool _selectExtractOnly: false
    property string _pendingBbox: ""
    property string _stdoutBuf: ""
    property string _stderrBuf: ""

    Component.onCompleted: {
        _loadConfig();
        if (root.api && typeof root.api.on === "function") {
            root.api.on("translator:action", root.moduleId, root._handleActionEvent);
        }
    }

    Component.onDestruction: {
        captureDelayTimer.stop();
        refreshTimer.stop();
        root.selectingRegion = false;
        if (captureProc.running) captureProc.running = false;
        if (root.api) {
            if (typeof root.api.off === "function") root.api.off("translator:action", root.moduleId);
            if (typeof root.api.clearStatus === "function") root.api.clearStatus(root.moduleId);
            if (typeof root.api.clearSplitPill === "function") root.api.clearSplitPill(root.moduleId);
        }
    }

    function _handleActionEvent(payload) {
        const act = String(payload || "").trim().toLowerCase();
        if (act === "region") captureRegion();
        else if (act === "screen") captureScreen();
        else if (act === "extract") extractTextOnly();
        else if (act === "dismiss") {
            if (root.selectingRegion || root.busy) cancelCapture();
            else if (root.overlayVisible) dismissOverlay();
        } else if (act === "toggle") {
            if (root.overlayVisible) dismissOverlay();
            else captureRegion();
        } else if (act === "pin") togglePin();
        else if (act === "recapture") recapture();
        else if (act === "copy") copyAll();
        else if (act === "open" && root.api && typeof root.api.openModule === "function") {
            root.api.openModule(root.moduleId, null);
        }
    }

    function _loadConfig() {
        if (!root.api || typeof root.api.readConfig !== "function") return;
        try {
            root.api.readConfig(root.moduleId, {
                targetLang: root.targetLang,
                ocrLangs: root.ocrLangs,
                autoRefreshMs: root.autoRefreshMs,
                overlayOpacity: root.overlayOpacity
            }, function(raw, ok) {
                if (!ok || !raw || typeof raw !== "object") return;
                if (typeof raw.targetLang === "string" && raw.targetLang !== "") root.targetLang = raw.targetLang;
                if (typeof raw.ocrLangs === "string" && raw.ocrLangs !== "") root.ocrLangs = raw.ocrLangs;
                if (typeof raw.autoRefreshMs === "number") root.autoRefreshMs = Math.max(1000, Math.min(5000, Math.round(raw.autoRefreshMs)));
                if (typeof raw.overlayOpacity === "number") root.overlayOpacity = Math.max(0.70, Math.min(1.0, raw.overlayOpacity));
            });
        } catch (e) {}
    }

    function _saveConfig() {
        if (!root.api || typeof root.api.writeConfig !== "function") return;
        try {
            root.api.writeConfig(root.moduleId, {
                targetLang: root.targetLang,
                ocrLangs: root.ocrLangs,
                autoRefreshMs: root.autoRefreshMs,
                overlayOpacity: root.overlayOpacity
            });
        } catch (e) {}
    }

    function setTargetLang(code) {
        if (!code || code === root.targetLang) return;
        root.targetLang = String(code);
        _saveConfig();
    }

    function setOcrLangs(langs) {
        if (!langs || langs === root.ocrLangs) return;
        root.ocrLangs = String(langs);
        _saveConfig();
    }

    function setAutoRefreshMs(ms) {
        const clamped = Math.max(1000, Math.min(5000, Math.round(ms)));
        if (clamped === root.autoRefreshMs) return;
        root.autoRefreshMs = clamped;
        if (root.pinned) refreshTimer.interval = clamped;
        _saveConfig();
    }

    function setOverlayOpacity(val) {
        const clamped = Math.max(0.70, Math.min(1.0, Number(val)));
        if (Math.abs(clamped - root.overlayOpacity) < 0.005) return;
        root.overlayOpacity = clamped;
        _saveConfig();
    }

    function _setIslandStatus(text, tone, autoHideMs, onClickFn) {
        if (!root.api || typeof root.api.setStatus !== "function") return;
        root.api.setStatus(root.moduleId, {
            icon: "globe",
            text: text,
            tone: tone || "info",
            autoHideMs: autoHideMs || 0,
            onClick: onClickFn || null
        });
    }

    function _updatePinnedSplitPill() {
        if (!root.api || typeof root.api.setSplitPill !== "function") return;
        if (root.pinned && root.overlayVisible) {
            root.api.setSplitPill(root.moduleId, {
                icon: "globe",
                text: "Live Translate",
                tone: "accent",
                actionIcon: "close",
                onClick: function() { root.dismissOverlay(); },
                onActionClick: function() { root.dismissOverlay(); }
            });
        } else if (typeof root.api.clearSplitPill === "function") {
            root.api.clearSplitPill(root.moduleId);
        }
    }

    function _startWorker(mode, extractOnly, silent, bboxStr) {
        if (root.busy || captureProc.running) return;
        root.previewActive = false;
        root.lastError = "";
        root.busy = true;
        root._pendingExtractOnly = Boolean(extractOnly);
        root._pendingSilent = Boolean(silent);
        root._stdoutBuf = "";
        root._stderrBuf = "";

        if (!silent) {
            if (root.api && typeof root.api.closeModule === "function") {
                root.api.closeModule(root.moduleId);
            }
            _setIslandStatus(
                extractOnly ? "Extracting text..." : "Translating screen...",
                "info",
                0,
                function() { root.cancelCapture(); }
            );
        }

        const cmd = [
            "sh",
            "-c",
            "PY=\"$HOME/.local/share/paithosh/translator-venv/bin/python3\"; [ -x \"$PY\" ] || PY=python3; exec \"$PY\" \"$@\"",
            "_",
            root.workerScript,
            "--mode", mode,
            "--ocr-langs", root.ocrLangs,
            "--target", root.targetLang
        ];
        if (extractOnly) cmd.push("--extract-only");
        if (mode === "bbox" && bboxStr) {
            cmd.push("--bbox", bboxStr);
            if (root.lastHash !== "") cmd.push("--prev-hash", root.lastHash);
        }

        captureProc.command = cmd;
        captureProc.running = true;
    }

    function cancelCapture() {
        captureDelayTimer.stop();
        root.selectingRegion = false;
        root._pendingBbox = "";
        if (captureProc.running) captureProc.running = false;
        root.busy = false;
        if (root.api && typeof root.api.clearStatus === "function") {
            root.api.clearStatus(root.moduleId);
        }
    }

    function _beginRegionSelect(extractOnly) {
        if (root.busy || captureProc.running) return;
        root.pinned = false;
        root.previewActive = false;
        root.overlayVisible = false;
        _updatePinnedSplitPill();
        refreshTimer.stop();
        root.lastMode = "region";
        root.lastHash = "";
        root.lastError = "";
        root._selectExtractOnly = Boolean(extractOnly);
        if (root.api && typeof root.api.closeModule === "function") {
            root.api.closeModule(root.moduleId);
        }
        root.selectingRegion = true;
    }

    function captureRegion() {
        _beginRegionSelect(false);
    }

    function captureScreen() {
        root.pinned = false;
        refreshTimer.stop();
        root.lastMode = "screen";
        root.lastHash = "";
        _startWorker("screen", false, false, "");
    }

    function extractTextOnly() {
        _beginRegionSelect(true);
    }

    function recapture() {
        if (root.regionWidth > 0 && root.regionHeight > 0 && root.lastMode === "region") {
            const bbox = root.offsetX + "," + root.offsetY + "," + root.regionWidth + "," + root.regionHeight;
            root.lastHash = "";
            _startWorker("bbox", false, false, bbox);
        } else {
            _startWorker(root.lastMode === "screen" ? "screen" : "region", false, false, "");
        }
    }

    function togglePin() {
        if (!root.overlayVisible) return;
        root.pinned = !root.pinned;
        if (root.pinned && !root.previewActive) {
            refreshTimer.interval = root.autoRefreshMs;
            refreshTimer.restart();
        } else {
            refreshTimer.stop();
        }
        _updatePinnedSplitPill();
    }

    function dismissOverlay() {
        refreshTimer.stop();
        root.pinned = false;
        root.previewActive = false;
        root.overlayVisible = false;
        _updatePinnedSplitPill();
    }

    function copyText(text, label) {
        const s = String(text || "").trim();
        if (s === "" || !root.api || typeof root.api.copyToClipboard !== "function") return;
        root.api.copyToClipboard(s, label || "Copied translation");
    }

    function copyAll() {
        copyText(root.plainTrans || root.plainOrig, "Copied all translated text");
    }

    function reopenHistoryItem(idx) {
        if (idx < 0 || idx >= root.history.length) return;
        const item = root.history[idx];
        if (!item) return;
        root.pinned = false;
        refreshTimer.stop();
        root.offsetX = item.offsetX || 0;
        root.offsetY = item.offsetY || 0;
        root.regionWidth = item.regionWidth || 0;
        root.regionHeight = item.regionHeight || 0;
        root.blocks = item.blocks || [];
        root.plainOrig = item.plainOrig || "";
        root.plainTrans = item.plainTrans || "";
        root.overlayVisible = true;
        root.revision += 1;
    }

    // Opt-in preview hook for VisualTestBridge (PAITHOSH_VISUAL_TEST=1)
    function setPreviewState(enabled, mode) {
        refreshTimer.stop();
        if (!enabled) {
            root.previewActive = false;
            root.pinned = false;
            root.overlayVisible = false;
            _updatePinnedSplitPill();
            return;
        }
        root.previewActive = true;
        root.pinned = (mode === "pinned");
        root.offsetX = 180;
        root.offsetY = 160;
        root.regionWidth = 540;
        root.regionHeight = 260;
        root.blocks = [
            { x: 24, y: 28, w: 320, h: 32, orig: "Welcome to Paithosh", trans: "Chào mừng đến với Paithosh", bgHex: "#141418", fgHex: "#f5f5f7", fontSize: 18 },
            { x: 24, y: 84, w: 460, h: 28, orig: "Screen text is translated in place.", trans: "Văn bản màn hình được dịch trực tiếp tại chỗ.", bgHex: "#1e1f26", fgHex: "#f5f5f7", fontSize: 14 },
            { x: 24, y: 144, w: 410, h: 28, orig: "Hover to peek original, click to copy.", trans: "Di chuột để xem bản gốc, nhấp để sao chép.", bgHex: "#f2f3f7", fgHex: "#121216", fontSize: 14 }
        ];
        root.plainOrig = "Welcome to Paithosh\nScreen text is translated in place.\nHover to peek original, click to copy.";
        root.plainTrans = "Chào mừng đến với Paithosh\nVăn bản màn hình được dịch trực tiếp tại chỗ.\nDi chuột để xem bản gốc, nhấp để sao chép.";
        root.overlayVisible = true;
        root.revision += 1;
        _updatePinnedSplitPill();
    }

    function _pushHistory(entry) {
        const next = [entry].concat(root.history.slice(0, 9));
        root.history = next;
        root.revision += 1;
    }

    function _formatNow() {
        const d = new Date();
        const pad = function(n) { return n < 10 ? ("0" + n) : String(n); };
        return pad(d.getHours()) + ":" + pad(d.getMinutes()) + ":" + pad(d.getSeconds());
    }

    Timer {
        id: captureDelayTimer
        interval: 90
        repeat: false
        onTriggered: {
            if (root._pendingBbox === "") return;
            const bbox = root._pendingBbox;
            root._pendingBbox = "";
            root._startWorker("bbox", root._selectExtractOnly, false, bbox);
        }
    }

    Timer {
        id: refreshTimer
        interval: root.autoRefreshMs
        repeat: true
        onTriggered: {
            if (!root.pinned || !root.overlayVisible || root.previewActive || root.busy) return;
            if (root.regionWidth > 0 && root.regionHeight > 0) {
                const bbox = root.offsetX + "," + root.offsetY + "," + root.regionWidth + "," + root.regionHeight;
                root._startWorker("bbox", false, true, bbox);
            }
        }
    }

    Process {
        id: captureProc
        stdout: SplitParser {
            splitMarker: ""
            onRead: function(chunk) { root._stdoutBuf += chunk; }
        }
        stderr: SplitParser {
            splitMarker: ""
            onRead: function(chunk) { root._stderrBuf += chunk; }
        }
        onExited: function(exitCode) {
            root.busy = false;
            const raw = root._stdoutBuf.trim();
            if (!root._pendingSilent && root.api && typeof root.api.clearStatus === "function") {
                root.api.clearStatus(root.moduleId);
            }
            if (raw === "") {
                if (!root._pendingSilent) {
                    root.lastError = root._stderrBuf.trim() || "Translation worker returned no output.";
                    root._setIslandStatus("Translation failed", "danger", 3200);
                }
                return;
            }
            let res = null;
            try {
                res = JSON.parse(raw);
            } catch (e) {
                if (!root._pendingSilent) {
                    root.lastError = "Invalid worker response.";
                    root._setIslandStatus("Translation failed", "danger", 3200);
                }
                return;
            }

            if (!res.ok) {
                if (res.cancelled) return;
                root.lastError = String(res.error || "Translation failed.");
                if (!root._pendingSilent) {
                    root._setIslandStatus(root.lastError, "danger", 3600);
                }
                return;
            }

            if (res.unchanged) return;

            root.lastHash = String(res.hash || "");
            const nextBlocks = Array.isArray(res.blocks) ? res.blocks : [];

            if (root._pendingExtractOnly) {
                const extracted = String(res.plainOrig || "").trim();
                if (extracted === "") {
                    root._setIslandStatus("No text detected", "warn", 2600);
                } else {
                    root.copyText(extracted, "Copied extracted text");
                    root._pushHistory({
                        time: root._formatNow(),
                        mode: "extract",
                        count: nextBlocks.length,
                        offsetX: res.offsetX || 0,
                        offsetY: res.offsetY || 0,
                        regionWidth: res.imageWidth || 0,
                        regionHeight: res.imageHeight || 0,
                        plainOrig: extracted,
                        plainTrans: extracted,
                        blocks: nextBlocks
                    });
                }
                return;
            }

            if (nextBlocks.length === 0) {
                if (!root._pendingSilent) {
                    root._setIslandStatus("No text detected in area", "warn", 2600);
                }
                return;
            }

            root.offsetX = res.offsetX || 0;
            root.offsetY = res.offsetY || 0;
            root.regionWidth = res.imageWidth || 0;
            root.regionHeight = res.imageHeight || 0;
            root.blocks = nextBlocks;
            root.plainOrig = String(res.plainOrig || "");
            root.plainTrans = String(res.plainTrans || "");
            root.overlayVisible = true;
            root.revision += 1;

            if (!root._pendingSilent) {
                root._pushHistory({
                    time: root._formatNow(),
                    mode: root.lastMode,
                    count: nextBlocks.length,
                    offsetX: root.offsetX,
                    offsetY: root.offsetY,
                    regionWidth: root.regionWidth,
                    regionHeight: root.regionHeight,
                    plainOrig: root.plainOrig,
                    plainTrans: root.plainTrans,
                    blocks: nextBlocks
                });
            }
        }
    }

    Component {
        id: regionSelectorComp

        PanelWindow {
            id: selectorWin

            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "paithosh-translator-select"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"

            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            property bool dragging: false
            property real startX: 0
            property real startY: 0
            property real curX: 0
            property real curY: 0

            readonly property real selX: Math.min(startX, curX)
            readonly property real selY: Math.min(startY, curY)
            readonly property real selW: Math.abs(curX - startX)
            readonly property real selH: Math.abs(curY - startY)
            readonly property color scrimColor: Qt.rgba(0, 0, 0, 0.42)

            FocusScope {
                anchors.fill: parent
                focus: true

                Keys.onEscapePressed: function(event) {
                    event.accepted = true;
                    root.selectingRegion = false;
                    root._pendingBbox = "";
                }

                Rectangle {
                    anchors.fill: parent
                    color: selectorWin.scrimColor
                    visible: !selectorWin.dragging
                }

                Rectangle {
                    visible: selectorWin.dragging
                    x: 0; y: 0
                    width: parent.width
                    height: Math.max(0, selectorWin.selY)
                    color: selectorWin.scrimColor
                }
                Rectangle {
                    visible: selectorWin.dragging
                    x: 0; y: selectorWin.selY + selectorWin.selH
                    width: parent.width
                    height: Math.max(0, parent.height - (selectorWin.selY + selectorWin.selH))
                    color: selectorWin.scrimColor
                }
                Rectangle {
                    visible: selectorWin.dragging
                    x: 0; y: selectorWin.selY
                    width: Math.max(0, selectorWin.selX)
                    height: selectorWin.selH
                    color: selectorWin.scrimColor
                }
                Rectangle {
                    visible: selectorWin.dragging
                    x: selectorWin.selX + selectorWin.selW; y: selectorWin.selY
                    width: Math.max(0, parent.width - (selectorWin.selX + selectorWin.selW))
                    height: selectorWin.selH
                    color: selectorWin.scrimColor
                }

                Rectangle {
                    visible: selectorWin.dragging && selectorWin.selW > 2 && selectorWin.selH > 2
                    x: selectorWin.selX
                    y: selectorWin.selY
                    width: selectorWin.selW
                    height: selectorWin.selH
                    color: "transparent"
                    border.width: 2
                    border.color: Theme.accent
                    radius: 4
                }

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: parent.top
                    anchors.topMargin: 28
                    height: 34
                    width: hintText.implicitWidth + 28
                    radius: 17
                    color: Qt.rgba(0.08, 0.08, 0.10, 0.88)
                    border.width: 1
                    border.color: Theme.borderSubtle

                    Text {
                        id: hintText
                        anchors.centerIn: parent
                        text: selectorWin.dragging
                            ? (Math.round(selectorWin.selW) + " × " + Math.round(selectorWin.selH))
                            : "Drag to select region  •  Esc to cancel"
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: 12
                        font.weight: Font.Medium
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: Qt.CrossCursor

                    onPressed: function(mouse) {
                        if (mouse.button === Qt.RightButton) {
                            root.selectingRegion = false;
                            root._pendingBbox = "";
                            return;
                        }
                        selectorWin.startX = mouse.x;
                        selectorWin.startY = mouse.y;
                        selectorWin.curX = mouse.x;
                        selectorWin.curY = mouse.y;
                        selectorWin.dragging = true;
                    }

                    onPositionChanged: function(mouse) {
                        if (!selectorWin.dragging) return;
                        selectorWin.curX = Math.max(0, Math.min(parent.width, mouse.x));
                        selectorWin.curY = Math.max(0, Math.min(parent.height, mouse.y));
                    }

                    onReleased: function(mouse) {
                        if (!selectorWin.dragging) return;
                        selectorWin.dragging = false;
                        if (selectorWin.selW >= 12 && selectorWin.selH >= 12) {
                            const sx = (selectorWin.screen && typeof selectorWin.screen.x === "number") ? selectorWin.screen.x : 0;
                            const sy = (selectorWin.screen && typeof selectorWin.screen.y === "number") ? selectorWin.screen.y : 0;
                            const bx = Math.round(sx + selectorWin.selX);
                            const by = Math.round(sy + selectorWin.selY);
                            const bw = Math.round(selectorWin.selW);
                            const bh = Math.round(selectorWin.selH);
                            root.selectingRegion = false;
                            root._pendingBbox = bx + "," + by + "," + bw + "," + bh;
                            captureDelayTimer.restart();
                        } else {
                            root.selectingRegion = false;
                            root._pendingBbox = "";
                        }
                    }
                }
            }
        }
    }

    Loader {
        id: regionSelectorLoader
        active: root.selectingRegion
        sourceComponent: regionSelectorComp
    }

    Loader {
        id: overlayLoader
        active: root.overlayVisible
        source: Qt.resolvedUrl("TranslatorOverlay.qml")
        onLoaded: {
            if (item) {
                item.service = root;
            }
        }
    }
}
