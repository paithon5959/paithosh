import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: runner

    property string shellPid: Quickshell.env("PVT_SHELL_PID") || ""
    property string repoRoot: Quickshell.env("PVT_REPO_ROOT") || ""
    property string compositor: Quickshell.env("PVT_COMPOSITOR") || "hyprland"
    property string ctlScript: repoRoot + "/tests/visual/vtest-ctl.sh"

    property real rate: 1.0
    property bool loopEnabled: false
    property bool runningAll: false
    property bool busy: false
    property var currentScene: null
    property int currentStepIndex: -1
    property var stepStates: ({})   // idx -> "idle" | "running" | "passed" | "failed"
    property var stepMessages: ({}) // idx -> diagnostic string
    property string lastStatus: "Ready"

    signal shellReloaded(string newPid)

    property var _cmdQueue: []
    property int _cmdIdx: 0
    property int _activeStepIdx: -1
    property var _activeStepObj: null
    property bool _continueSequence: false
    property string _lastStdout: ""

    function _toList(v) {
        if (!v || typeof v.length !== "number") return [];
        const out = [];
        for (let i = 0; i < v.length; ++i) out.push(v[i]);
        return out;
    }

    function _setStepState(idx, st, msg) {
        const nextS = Object.assign({}, stepStates);
        nextS[idx] = st;
        stepStates = nextS;
        if (msg !== undefined) {
            const nextM = Object.assign({}, stepMessages);
            nextM[idx] = msg;
            stepMessages = nextM;
        }
    }

    function clearStepStates() {
        stepStates = ({});
        stepMessages = ({});
        currentStepIndex = -1;
    }

    function loadScene(sceneObj) {
        stop();
        currentScene = sceneObj;
        clearStepStates();
        lastStatus = sceneObj ? ("Loaded " + sceneObj.title) : "No scene";
    }

    function stop() {
        runningAll = false;
        _continueSequence = false;
        _cmdQueue = [];
        _cmdIdx = 0;
        waitTimer.stop();
        nextStepTimer.stop();
        if (execProc.running) execProc.running = false;
        busy = false;
        lastStatus = "Stopped";
    }

    function applyRate(newRate) {
        rate = Math.max(0.1, Math.min(2.0, newRate));
        if (shellPid !== "") {
            rateShellProc.command = ["qs", "ipc", "--pid", shellPid, "call", "visualtest", "setSpeed", String(rate)];
            rateShellProc.running = false;
            rateShellProc.running = true;
        }
        rateHyprProc.command = ["bash", ctlScript, "compositor-speed", String(rate)];
        rateHyprProc.running = false;
        rateHyprProc.running = true;
    }

    function sendBridge(fnName, args) {
        if (shellPid === "") return;
        const argv = ["qs", "ipc", "--pid", shellPid, "call", "visualtest", fnName];
        const list = _toList(args);
        for (let i = 0; i < list.length; ++i) argv.push(String(list[i]));
        adhocProc.command = argv;
        adhocProc.running = false;
        adhocProc.running = true;
    }

    function runCtl(subcmd, args, cb) {
        const argv = ["bash", ctlScript, subcmd];
        const list = _toList(args);
        for (let i = 0; i < list.length; ++i) argv.push(String(list[i]));
        ctlProc._cb = cb || null;
        ctlProc.outBuf = "";
        ctlProc.command = argv;
        ctlProc.running = false;
        ctlProc.running = true;
    }

    function hotReload() {
        stop();
        lastStatus = "Hot reloading nested shell...";
        runCtl("hot-reload", [], function(ok, out) {
            const npid = (out || "").trim().split("\n").pop();
            if (ok && npid && /^\d+$/.test(npid)) {
                runner.shellPid = npid;
                runner.shellReloaded(npid);
                runner.applyRate(runner.rate);
                runner.lastStatus = "Reloaded (PID " + npid + ")";
            } else {
                runner.lastStatus = "Reload failed";
            }
        });
    }

    function resetScene() {
        stop();
        clearStepStates();
        sendBridge("resetAll", []);
        runCtl("dummy-close-all", []);
        runCtl("sandbox-close", []);
        lastStatus = "Reset stage";
    }

    function runStep(idx, autoContinue) {
        if (!currentScene || !currentScene.steps || idx < 0 || idx >= currentScene.steps.length) {
            if (autoContinue && loopEnabled && currentScene && currentScene.steps && currentScene.steps.length > 0) {
                clearStepStates();
                runStep(0, true);
                return;
            }
            runningAll = false;
            busy = false;
            lastStatus = "Completed";
            return;
        }
        const step = currentScene.steps[idx];
        _activeStepIdx = idx;
        _activeStepObj = step;
        _continueSequence = Boolean(autoContinue);
        currentStepIndex = idx;
        busy = true;
        _setStepState(idx, "running", "");
        lastStatus = "Step " + (idx + 1) + "/" + currentScene.steps.length + ": " + step.label;

        if (step.type === "wait") {
            const baseMs = Number(step.ms || 420);
            const scaled = Math.min(12000, Math.max(40, Math.round(baseMs / Math.max(0.1, rate))));
            waitTimer.interval = scaled;
            waitTimer.restart();
            return;
        }

        const cmds = _toList(step.cmds);
        if (cmds.length === 0) {
            _finishActiveStep(true, "");
            return;
        }
        _cmdQueue = cmds;
        _cmdIdx = 0;
        _runNextQueuedCmd();
    }

    function runSingleStep(idx) {
        runningAll = false;
        runStep(idx, false);
    }

    function runAll() {
        if (!currentScene || !currentScene.steps || currentScene.steps.length === 0) return;
        clearStepStates();
        runningAll = true;
        runStep(0, true);
    }

    function stepNext() {
        if (!currentScene || !currentScene.steps || currentScene.steps.length === 0) return;
        runningAll = false;
        let nextIdx = currentStepIndex + 1;
        if (nextIdx >= currentScene.steps.length) nextIdx = 0;
        runStep(nextIdx, false);
    }

    function triggerToggle(idx, checked) {
        if (!currentScene || !currentScene.steps || idx < 0 || idx >= currentScene.steps.length) return;
        const step = currentScene.steps[idx];
        const cmds = _toList(checked ? (step.onCmds || step.cmds) : step.offCmds);
        if (cmds.length === 0) return;
        _activeStepIdx = idx;
        _activeStepObj = step;
        _continueSequence = false;
        currentStepIndex = idx;
        _setStepState(idx, "running", "");
        _cmdQueue = cmds;
        _cmdIdx = 0;
        _runNextQueuedCmd();
    }

    function triggerSlider(idx, val) {
        if (!currentScene || !currentScene.steps || idx < 0 || idx >= currentScene.steps.length) return;
        const step = currentScene.steps[idx];
        const tpl = _toList(step.cmds);
        const built = [];
        for (let i = 0; i < tpl.length; ++i) {
            const c = tpl[i];
            const args = [];
            const rawArgs = _toList(c.args);
            for (let j = 0; j < rawArgs.length; ++j) {
                args.push(String(rawArgs[j]).replace("{val}", String(val)));
            }
            built.push({ target: c.target, fn: c.fn, args: args });
        }
        if (built.length === 0) return;
        _activeStepIdx = idx;
        _activeStepObj = step;
        _continueSequence = false;
        currentStepIndex = idx;
        _cmdQueue = built;
        _cmdIdx = 0;
        _runNextQueuedCmd();
    }

    function _buildArgv(cmd) {
        const tgt = cmd.target || "visualtest";
        const fn = cmd.fn || "";
        const rawArgs = _toList(cmd.args);
        const args = [];
        for (let i = 0; i < rawArgs.length; ++i) args.push(String(rawArgs[i]));
        if (tgt === "ctl") {
            return ["bash", ctlScript, fn].concat(args);
        }
        if (tgt === "wm" || tgt === "hypr") {
            return ["bash", ctlScript, "wm-dispatch", fn].concat(args);
        }
        if (tgt === "sandbox") {
            return ["bash", ctlScript, "sandbox-call", fn].concat(args);
        }
        return ["qs", "ipc", "--pid", shellPid, "call", tgt, fn].concat(args);
    }

    function _runNextQueuedCmd() {
        const list = _toList(_cmdQueue);
        if (_cmdIdx >= list.length) {
            _evaluateStepResult();
            return;
        }
        const nextCmd = list[_cmdIdx];
        _cmdIdx += 1;
        _lastStdout = "";
        execProc.command = _buildArgv(nextCmd);
        execProc.outBuf = "";
        execProc.errBuf = "";
        execProc.running = false;
        execProc.running = true;
    }

    function _evaluateStepResult() {
        const step = _activeStepObj;
        if (step && step.type === "assert") {
            try {
                const state = JSON.parse((_lastStdout || "").trim());
                const actual = state[step.prop];
                const expected = step.expect;
                const ok = (String(actual) === String(expected));
                _finishActiveStep(ok, ok ? (step.prop + " = " + actual) : ("Expected " + expected + ", got " + actual));
            } catch (e) {
                _finishActiveStep(false, "Invalid state JSON");
            }
            return;
        }
        _finishActiveStep(true, "");
    }

    function _finishActiveStep(ok, msg) {
        _setStepState(_activeStepIdx, ok ? "passed" : "failed", msg);
        busy = false;
        if (_continueSequence && runningAll) {
            const baseGap = Number((_activeStepObj && _activeStepObj.afterMs !== undefined) ? _activeStepObj.afterMs : 360);
            const scaledGap = Math.min(12000, Math.max(50, Math.round(baseGap / Math.max(0.1, rate))));
            nextStepTimer.interval = scaledGap;
            nextStepTimer.restart();
        }
    }

    Timer {
        id: waitTimer
        repeat: false
        onTriggered: runner._finishActiveStep(true, "")
    }

    Timer {
        id: nextStepTimer
        repeat: false
        onTriggered: {
            if (runner.runningAll) {
                runner.runStep(runner._activeStepIdx + 1, true);
            }
        }
    }

    Process {
        id: execProc
        property string outBuf: ""
        property string errBuf: ""
        stdout: SplitParser {
            onRead: line => { execProc.outBuf += line + "\n"; }
        }
        stderr: SplitParser {
            onRead: line => { execProc.errBuf += line + "\n"; }
        }
        onExited: (exitCode) => {
            runner._lastStdout = execProc.outBuf;
            if (exitCode !== 0) {
                const detail = (execProc.errBuf || execProc.outBuf || ("Exit code " + exitCode)).trim().split("\n")[0];
                runner._finishActiveStep(false, detail);
                return;
            }
            Qt.callLater(() => runner._runNextQueuedCmd());
        }
    }

    Process { id: rateShellProc }
    Process { id: rateHyprProc }
    Process { id: adhocProc }

    Process {
        id: ctlProc
        property var _cb: null
        property string outBuf: ""
        stdout: SplitParser {
            onRead: line => { ctlProc.outBuf += line + "\n"; }
        }
        onExited: (exitCode) => {
            if (typeof _cb === "function") {
                const fn = _cb;
                _cb = null;
                fn(exitCode === 0, ctlProc.outBuf);
            }
        }
    }
}
