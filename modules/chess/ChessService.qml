import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root

    required property var api
    required property string moduleId
    required property string moduleDir

    readonly property string _scriptPath: root.moduleDir + "/scripts/paithosh-chess.py"

    property bool ready: false
    property bool busy: false
    property bool hasStockfish: false
    property string engineName: ""
    property string errorMessage: ""
    property string activeSection: "play" // "play" | "saved" | "engine"

    // Board & Game State
    property var board: []
    property string turn: "w"
    property string fen: "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"
    property bool inCheck: false
    property string kingSq: "e1"
    property string gameOver: "" // "" | "checkmate" | "stalemate" | "draw"
    property string winner: ""   // "" | "w" | "b"
    property var legalMoves: ({})
    property var history: []
    property int viewPly: 0
    property bool hasMainlineBackup: false
    property var moveExplain: null
    property string lastMove: ""
    property var savedSlots: []

    // Evaluation State
    property var evalData: ({
        cp: 0,
        mate: null,
        winPct: 50.0,
        evalLabel: "0.0",
        verdict: "Balanced position",
        bestMove: "",
        pvSan: "",
        depth: 0,
        candidates: []
    })
    property var evalHistory: [50.0]
    readonly property var candidates: (evalData && evalData.candidates) ? evalData.candidates : []
    readonly property string lastMoveTier: (history && viewPly > 0 && viewPly <= history.length && history[viewPly - 1].tier) ? history[viewPly - 1].tier : ""

    // Visual Opening Dictionary & Tree Guide State
    property var openingResults: []
    property int openingTotal: 0
    property var openingMeta: ({ source: "lichess-org/chess-openings (CC0)", sourceUrl: "https://github.com/lichess-org/chess-openings", count: 0, familyCount: 0 })
    property string openingQuery: ""
    property string openingLevel: "all" // "all" | "beginner" | "ordinary" | "advanced"
    property string openingSort: "popular" // "popular" | "level" | "eco"
    property var activeOpening: null      // { family, currentName, currentEco, side, path, branches, totalBranches }
    property var openingPath: []
    property string openingFeedback: ""
    readonly property var openingBranches: (activeOpening && activeOpening.branches) ? activeOpening.branches : []
    readonly property var currentOpeningStepObj: (openingBranches.length > 0) ? openingBranches[0] : null

    Timer {
        id: openingAutoReplyTimer
        interval: 400
        onTriggered: {
            if (!root.activeOpening || root.openingBranches.length === 0 || root.busy) return;
            const mainBr = root.openingBranches[0];
            root.playOpeningMove(mainBr.uci);
        }
    }

    // Preferences
    property string playMode: "ai" // "ai" | "local" | "analysis"
    property string playerColor: "w"
    property int skillLevel: 10
    property int thinkTimeMs: 500
    property bool boardFlipped: false
    property bool autoAnalyze: true
    property string explainMode: "pruned" // "pruned" (Branch & Bound) | "all" (Brute-force)

    // Deep Analysis State & Settings
    property bool deepBusy: false
    property var deepProgress: ({ phase: "", done: 0, total: 1, pct: 0 })
    property var deepData: null
    property int deepThinkMs: 5000
    property int deepScenarios: 4
    property int deepHorizonPly: 60
    property int deepRolloutMs: 280

    property bool _pendingAiAfterMove: false
    property bool _pendingAnalyzeAfterMove: false
    property bool _pendingGradeAfterImport: false
    property string _pendingSaveNameAfterImport: ""

    // Chess.com Auto-Import State
    property string chessComUsername: ""
    property bool chessComAutoImport: false
    property bool chessComOpenBoard: true
    property string chessComStatus: ""
    property string chessComError: ""
    property bool chessComPolling: false
    property double _chessComPollStartedAt: 0
    property int _chessComBgTicks: 0

    Timer {
        id: chessComPollTimer
        repeat: true
        interval: 2500
        running: root.ready && root.chessComAutoImport && root.chessComUsername.trim() !== ""
        onTriggered: {
            if (root.chessComPolling && (Date.now() - root._chessComPollStartedAt) > 15000) {
                root.chessComPolling = false;
            }
            if (root.busy || root.deepBusy || root.chessComPolling) return;
            const hasChessWin = Boolean(root.api && root.api.hasWindowTitle && root.api.hasWindowTitle("chess.com"));
            if (!hasChessWin) {
                root._chessComBgTicks += 1;
                if (root._chessComBgTicks < 24) return;
            }
            root._chessComBgTicks = 0;
            root.pollChessCom(false);
        }
    }

    Process {
        id: daemonProc
        command: ["python3", "-u", root._scriptPath]
        stdinEnabled: true
        running: false

        stdout: SplitParser {
            onRead: line => {
                const trimmed = line.trim();
                if (!trimmed) return;
                try {
                    const msg = JSON.parse(trimmed);
                    root._handleResponse(msg);
                } catch (e) {
                    root.errorMessage = "Engine parse error";
                    root.busy = false;
                    root.chessComPolling = false;
                }
            }
        }

        onRunningChanged: {
            if (running) {
                root._send({ cmd: "init" });
                root._send({ cmd: "search_openings", query: "", level: "all", sort: "popular", limit: 80 });
            } else {
                root.ready = false;
                root.busy = false;
                root.chessComPolling = false;
            }
        }
    }

    function _send(payload) {
        if (!daemonProc.running) daemonProc.running = true;
        daemonProc.write(JSON.stringify(payload) + "\n");
    }

    function _handleResponse(msg) {
        if (msg.deepProgress !== undefined) {
            root.deepProgress = msg.deepProgress;
            return;
        }
        if (msg.deepAnalysis !== undefined) {
            root.deepBusy = false;
            root.deepProgress = { phase: "", done: 0, total: 1, pct: 100 };
            root.deepData = msg.deepAnalysis;
            return;
        }
        if (msg.chessComPoll !== undefined) {
            root.chessComPolling = false;
            const cp = msg.chessComPoll;
            if (cp.status === "error") {
                root.chessComError = cp.message || "Unable to reach Chess.com";
                root.chessComStatus = "";
            } else if (cp.status === "empty" || cp.status === "idle" || cp.status === "syncing") {
                root.chessComError = "";
                root.chessComStatus = cp.message || "";
            } else if (cp.status === "seeded") {
                root.chessComError = "";
                root.chessComStatus = "Watching for finished games";
            } else if (cp.status === "imported" && cp.game) {
                const g = cp.game;
                const summary = "vs " + g.opponent + " (" + g.result + ")";
                root.chessComError = "";
                root.chessComStatus = "Imported " + summary;
                if (root.api) {
                    if (root.api.playSound) root.api.playSound("done");
                    root.api.setStatus(root.moduleId, {
                        icon: "chess",
                        text: "Imported " + summary,
                        tone: "ok",
                        autoHideMs: 6500,
                        onClick: function() { root.api.openModule(root.moduleId, { source: "chesscom" }); }
                    });
                    if (root.chessComOpenBoard) {
                        root.api.openModule(root.moduleId, { source: "chesscom" });
                    }
                }
                root.activeSection = "play";
                root.updatePrefs({ playMode: "analysis", boardFlipped: g.playerColor === "b" });
                root._pendingSaveNameAfterImport = root.chessComAutoImport ? ("Chess.com • " + summary) : "";
                root._pendingGradeAfterImport = true;
                root.loadPgn(g.pgn);
            }
            return;
        }
        root.busy = false;
        if (!msg.ok) {
            root.errorMessage = msg.error || "Unknown engine error";
            if (root.deepBusy) root.deepBusy = false;
        } else {
            root.errorMessage = "";
        }

        if (msg.board !== undefined) root.board = msg.board;
        if (msg.turn !== undefined) root.turn = msg.turn;
        if (msg.fen !== undefined) root.fen = msg.fen;
        if (msg.inCheck !== undefined) root.inCheck = msg.inCheck;
        if (msg.kingSq !== undefined) root.kingSq = msg.kingSq;
        if (msg.gameOver !== undefined) root.gameOver = msg.gameOver;
        if (msg.winner !== undefined) root.winner = msg.winner;
        if (msg.legalMoves !== undefined) root.legalMoves = msg.legalMoves;
        if (msg.history !== undefined) {
            root.history = msg.history;
            const pts = [50.0];
            for (let i = 0; i < msg.history.length; i++) {
                const v = msg.history[i].winPct;
                pts.push(typeof v === "number" ? v : 50.0);
            }
            root.evalHistory = pts;
        }
        if (msg.viewPly !== undefined) root.viewPly = msg.viewPly;
        if (msg.hasMainlineBackup !== undefined) root.hasMainlineBackup = msg.hasMainlineBackup;
        if (msg.moveExplain !== undefined) root.moveExplain = msg.moveExplain;
        if (msg.lastMove !== undefined) root.lastMove = msg.lastMove;
        if (msg.eval !== undefined) root.evalData = msg.eval;
        if (msg.hasStockfish !== undefined) root.hasStockfish = msg.hasStockfish;
        if (msg.engineName !== undefined) root.engineName = msg.engineName;
        if (msg.savedSlots !== undefined) root.savedSlots = msg.savedSlots;
        if (msg.openingMeta !== undefined) root.openingMeta = msg.openingMeta;
        if (msg.openingResults !== undefined) root.openingResults = msg.openingResults;
        if (msg.openingTotal !== undefined) root.openingTotal = msg.openingTotal;
        if (msg.openingTree !== undefined) {
            const tree = msg.openingTree;
            const firstOpen = (root.activeOpening === null || root.activeOpening.family !== tree.family);
            root.activeOpening = tree;
            root.openingPath = tree.path || [];
            root.openingFeedback = (tree.branches && tree.branches.length === 0) ? "End of variation — use Back to explore other branches!" : "";
            if (firstOpen) {
                root.activeSection = "play";
                root.updatePrefs({ boardFlipped: tree.side === "b" });
                root.newGame("");
            }
            if (tree.branches && tree.branches.length > 0) {
                const nextTurn = (root.openingPath.length % 2 === 0) ? "w" : "b";
                if (nextTurn !== tree.side) {
                    openingAutoReplyTimer.restart();
                }
            }
            return;
        }

        if (msg.prefs !== undefined) {
            const p = msg.prefs;
            if (p.playMode !== undefined) root.playMode = p.playMode;
            if (p.playerColor !== undefined) root.playerColor = p.playerColor;
            if (p.skillLevel !== undefined) root.skillLevel = p.skillLevel;
            if (p.thinkTimeMs !== undefined) root.thinkTimeMs = p.thinkTimeMs;
            if (p.boardFlipped !== undefined) root.boardFlipped = p.boardFlipped;
            if (p.autoAnalyze !== undefined) root.autoAnalyze = p.autoAnalyze;
            if (p.explainMode !== undefined) root.explainMode = p.explainMode;
            if (p.deepThinkMs !== undefined) root.deepThinkMs = p.deepThinkMs;
            if (p.deepScenarios !== undefined) root.deepScenarios = p.deepScenarios;
            if (p.deepHorizonPly !== undefined) root.deepHorizonPly = p.deepHorizonPly;
            if (p.deepRolloutMs !== undefined) root.deepRolloutMs = p.deepRolloutMs;
            if (p.chessComUsername !== undefined) root.chessComUsername = String(p.chessComUsername || "");
            if (p.chessComAutoImport !== undefined) root.chessComAutoImport = Boolean(p.chessComAutoImport);
            if (p.chessComOpenBoard !== undefined) root.chessComOpenBoard = Boolean(p.chessComOpenBoard);
        }

        root.ready = true;

        if (root._pendingGradeAfterImport && msg.history !== undefined) {
            root._pendingGradeAfterImport = false;
            if (root.hasStockfish && root.history.length > 0) {
                root.gradeGame(50);
                return;
            }
            if (root._pendingSaveNameAfterImport !== "") {
                const saveName = root._pendingSaveNameAfterImport;
                root._pendingSaveNameAfterImport = "";
                root.saveSlot(saveName);
            }
        } else if (root._pendingSaveNameAfterImport !== "" && !root._pendingGradeAfterImport && (msg.history !== undefined || !msg.ok)) {
            const saveName = root._pendingSaveNameAfterImport;
            root._pendingSaveNameAfterImport = "";
            if (root.history.length > 0) {
                root.saveSlot(saveName);
            }
        }

        if (root._pendingAiAfterMove) {
            root._pendingAiAfterMove = false;
            if (root.gameOver === "" && root.hasStockfish && root.playMode === "ai" && root.turn !== root.playerColor) {
                root.requestAiMove();
                return;
            }
        }
        if (root._pendingAnalyzeAfterMove) {
            root._pendingAnalyzeAfterMove = false;
            if (root.gameOver === "" && root.hasStockfish && root.autoAnalyze) {
                root.requestAnalyze();
            }
        }
    }

    function newGame(customFen) {
        if (customFen) {
            root.stopOpening();
        }
        root._pendingAiAfterMove = false;
        root._pendingAnalyzeAfterMove = false;
        root.busy = true;
        root._send({ cmd: "new_game", fen: customFen || "" });
        if (root.playMode === "ai" && root.playerColor === "b" && !customFen) {
            root._pendingAiAfterMove = true;
        } else if (root.autoAnalyze && root.hasStockfish) {
            root._pendingAnalyzeAfterMove = true;
        }
    }

    function makeMove(fromSq, toSq, promo) {
        if (root.busy || root.gameOver !== "") return false;
        const uci = fromSq + toSq + (promo || "");
        const targets = root.legalMoves[fromSq] || [];
        const valid = targets.indexOf(toSq + (promo || "")) >= 0 || targets.indexOf(toSq + "q") >= 0;
        if (!valid) return false;

        // Opening Tree validation & branch navigation
        if (root.activeOpening && root.openingBranches.length > 0) {
            let matched = null;
            for (let i = 0; i < root.openingBranches.length; i++) {
                if (root.openingBranches[i].uci === uci) { matched = root.openingBranches[i]; break; }
            }
            if (!matched) {
                const hintNames = root.openingBranches.slice(0, 3).map(b => b.san).join(", ");
                root.openingFeedback = "Off-tree move. Try: " + hintNames;
                return false;
            }
            root.playOpeningMove(uci);
            return true;
        }

        root.busy = true;
        if (root.playMode === "ai" && root.hasStockfish) {
            root._pendingAiAfterMove = true;
        } else if (root.autoAnalyze && root.hasStockfish) {
            root._pendingAnalyzeAfterMove = true;
        }
        root._send({ cmd: "make_move", uci: uci });
        return true;
    }

    function searchOpenings(query, level, sortBy) {
        root.openingQuery = query !== undefined ? query : root.openingQuery;
        root.openingLevel = level !== undefined ? level : root.openingLevel;
        root.openingSort = sortBy !== undefined ? sortBy : root.openingSort;
        root._send({ cmd: "search_openings", query: root.openingQuery, level: root.openingLevel, sort: root.openingSort, limit: 80 });
    }

    function startOpening(familyName) {
        openingAutoReplyTimer.stop();
        root.activeOpening = null;
        root.openingPath = [];
        root.openingFeedback = "";
        root._send({ cmd: "tree_state", family: familyName, path: [] });
    }

    function playOpeningMove(uci) {
        if (!root.activeOpening || root.busy) return;
        openingAutoReplyTimer.stop();
        const nextPath = root.openingPath.slice();
        nextPath.push(uci);
        root.openingPath = nextPath;
        root.openingFeedback = "";
        root.busy = true;
        root._send({ cmd: "make_move", uci: uci });
        root._send({ cmd: "tree_state", family: root.activeOpening.family, path: nextPath });
    }

    function rewindOpeningStep() {
        if (!root.activeOpening || root.openingPath.length === 0 || root.busy) return;
        openingAutoReplyTimer.stop();
        const steps = (root.openingPath.length >= 2 && (root.openingPath.length % 2 === 0) === (root.activeOpening.side === "w")) ? 2 : 1;
        const nextPath = root.openingPath.slice(0, Math.max(0, root.openingPath.length - steps));
        root.openingPath = nextPath;
        root.openingFeedback = "";
        root.busy = true;
        root._send({ cmd: "undo", steps: steps });
        root._send({ cmd: "tree_state", family: root.activeOpening.family, path: nextPath });
    }

    function stopOpening() {
        openingAutoReplyTimer.stop();
        root.activeOpening = null;
        root.openingPath = [];
        root.openingFeedback = "";
    }

    function stepOpeningForward() {
        if (!root.activeOpening || root.openingBranches.length === 0 || root.busy) return;
        root.playOpeningMove(root.openingBranches[0].uci);
    }

    function undoMove() {
        if (root.busy || root.history.length === 0) return;
        root._pendingAiAfterMove = false;
        root._pendingAnalyzeAfterMove = false;
        const steps = (root.playMode === "ai" && root.turn === root.playerColor && root.history.length >= 2) ? 2 : 1;
        root.busy = true;
        if (root.autoAnalyze && root.hasStockfish) {
            root._pendingAnalyzeAfterMove = true;
        }
        root._send({ cmd: "undo", steps: steps });
    }

    function requestAnalyze() {
        if (!root.hasStockfish || root.busy) return;
        root.busy = true;
        root._send({ cmd: "analyze", movetime: Math.min(800, root.thinkTimeMs) });
    }

    function gradeGame(movetimeMs) {
        if (!root.hasStockfish || root.busy || root.history.length === 0) return;
        root._pendingAiAfterMove = false;
        root._pendingAnalyzeAfterMove = false;
        root.busy = true;
        root._send({ cmd: "grade_game", movetime: movetimeMs || 120 });
    }

    function requestAiMove() {
        if (!root.hasStockfish || root.busy || root.gameOver !== "") return;
        root.busy = true;
        root._send({ cmd: "ai_move", skill: root.skillLevel, movetime: root.thinkTimeMs });
    }

    function saveSlot(name) {
        root._send({ cmd: "save_slot", name: name || "" });
    }

    function loadSlot(slotId) {
        root._pendingAiAfterMove = false;
        root.busy = true;
        if (root.autoAnalyze && root.hasStockfish) {
            root._pendingAnalyzeAfterMove = true;
        }
        root._send({ cmd: "load_slot", id: slotId });
    }

    function deleteSlot(slotId) {
        root._send({ cmd: "delete_slot", id: slotId });
    }

    function updatePrefs(patch) {
        root._send({ cmd: "update_prefs", prefs: patch });
    }

    function applyPreset(presetId) {
        if (presetId === "casual") {
            updatePrefs({ playMode: "ai", skillLevel: 3, thinkTimeMs: 300, autoAnalyze: true });
        } else if (presetId === "club") {
            updatePrefs({ playMode: "ai", skillLevel: 10, thinkTimeMs: 500, autoAnalyze: true });
        } else if (presetId === "master") {
            updatePrefs({ playMode: "ai", skillLevel: 17, thinkTimeMs: 900, autoAnalyze: true });
        } else if (presetId === "analysis") {
            updatePrefs({ playMode: "analysis", skillLevel: 20, thinkTimeMs: 800, autoAnalyze: true });
        }
    }

    function applyDeepPreset(presetId) {
        if (presetId === "tactical") {
            updatePrefs({ deepThinkMs: 2500, deepScenarios: 3, deepHorizonPly: 16, deepRolloutMs: 200 });
        } else if (presetId === "grandmaster") {
            updatePrefs({ deepThinkMs: 4500, deepScenarios: 4, deepHorizonPly: 32, deepRolloutMs: 280 });
        } else if (presetId === "fullgame") {
            updatePrefs({ deepThinkMs: 6000, deepScenarios: 4, deepHorizonPly: 60, deepRolloutMs: 320 });
        }
    }

    function requestDeepAnalyze() {
        if (!root.hasStockfish || root.deepBusy) return;
        root.deepBusy = true;
        root.deepProgress = { phase: "Starting deep search...", done: 0, total: root.deepScenarios + 1, pct: 5 };
        root._send({ cmd: "deep_analyze" });
    }

    function applyScenario(uciList) {
        if (!uciList || uciList.length === 0) return;
        root.stopOpening();
        root._pendingAiAfterMove = false;
        root._pendingAnalyzeAfterMove = (root.autoAnalyze && root.hasStockfish);
        root.busy = true;
        root._send({ cmd: "apply_scenario", moves: uciList });
        root.activeSection = "play";
    }

    function copyFen() {
        if (root.api && root.api.copyToClipboard) {
            root.api.copyToClipboard(root.fen, "FEN copied");
        }
    }

    function copyPgn() {
        if (!root.api || !root.api.copyToClipboard) return;
        const parts = [];
        for (let i = 0; i < root.history.length; i += 2) {
            const num = Math.floor(i / 2) + 1;
            const w = root.history[i] ? root.history[i].san : "";
            const b = (i + 1 < root.history.length && root.history[i + 1]) ? (" " + root.history[i + 1].san) : "";
            parts.push(num + ". " + w + b);
        }
        root.api.copyToClipboard(parts.join(" "), "PGN copied");
    }

    function loadPgn(pgnText) {
        root.stopOpening();
        root._pendingAiAfterMove = false;
        root._pendingAnalyzeAfterMove = false;
        root.busy = true;
        root._send({ cmd: "load_pgn", pgn: pgnText || "" });
    }

    function jumpToPly(ply) {
        root._pendingAiAfterMove = false;
        root._pendingAnalyzeAfterMove = (root.autoAnalyze && root.hasStockfish);
        root._send({ cmd: "jump_ply", ply: ply });
    }

    function restoreMainline() {
        root._pendingAiAfterMove = false;
        root._pendingAnalyzeAfterMove = (root.autoAnalyze && root.hasStockfish);
        root._send({ cmd: "restore_mainline" });
    }

    function pollChessCom(manual) {
        const user = root.chessComUsername.trim();
        if (user === "") {
            root.chessComError = "Enter a Chess.com username first";
            return;
        }
        root.chessComPolling = true;
        root._chessComPollStartedAt = Date.now();
        root.chessComError = "";
        root._send({ cmd: "chesscom_poll", username: user, manual: Boolean(manual) });
    }

    function saveChessComConfig(username, autoImport) {
        const clean = String(username || "").trim();
        root.chessComUsername = clean;
        root.chessComAutoImport = Boolean(autoImport);
        root.chessComError = "";
        root.chessComStatus = (clean !== "" && root.chessComAutoImport) ? "Watching for finished games" : "";
        root.updatePrefs({ chessComUsername: clean, chessComAutoImport: root.chessComAutoImport });
        if (clean !== "" && root.chessComAutoImport) {
            root.pollChessCom(false);
        }
    }

    function copyExtensionPath() {
        const extDir = root.moduleDir + "/extension";
        if (root.api && root.api.copyToClipboard) {
            root.api.copyToClipboard(extDir, "Extension folder copied");
        }
        root.chessComError = "";
        root.chessComStatus = "Copied extension path — load unpacked in brave://extensions";
    }

    function openExtensionFolder() {
        const extDir = root.moduleDir + "/extension";
        if (root.api && root.api.copyToClipboard) {
            root.api.copyToClipboard(extDir, "Extension folder copied");
        }
        Qt.openUrlExternally("file://" + extDir);
        root.chessComError = "";
        root.chessComStatus = "Opened extension folder — drag or Load unpacked in brave://extensions";
    }

    Component.onCompleted: {
        daemonProc.running = true;
    }

    function stopTasks() {
        chessComPollTimer.stop();
        openingAutoReplyTimer.stop();
        root.busy = false;
        root.deepBusy = false;
        root.chessComPolling = false;
        if (daemonProc.running) {
            daemonProc.running = false;
        }
    }

    Component.onDestruction: {
        stopTasks();
        if (root.api) {
            root.api.offAll(root.moduleId);
            root.api.clearStatus(root.moduleId);
        }
    }
}
