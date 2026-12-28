import QtQuick
import QtQuick.Layouts
import qs
import qs.components
import qs.components.common
import qs.components.ui as UI
import "calc.js" as Calc

FocusScope {
    id: root

    required property var shellState
    required property var api
    required property var moduleService
    required property string moduleDir

    implicitWidth: 380
    implicitHeight: 516
    focus: true

    property string expression: ""
    property string lastResult: ""
    property string errorText: ""
    property bool justEvaluated: false
    property bool historyOpen: false
    property int historyCursor: -1
    property var history: [] // [{ expr, result, raw }]
    property string pressedKey: ""
    property string copiedText: ""
    property real shakeOffset: 0

    readonly property var liveEval: {
        if (expression === "" || justEvaluated) return null;
        const r = Calc.evaluate(expression);
        return r.ok ? r : null;
    }

    readonly property string mainDisplay: {
        if (expression === "") return lastResult !== "" ? lastResult : "0";
        return Calc.displayExpr(expression);
    }

    readonly property string subDisplay: {
        if (errorText !== "") return errorText;
        if (liveEval) return "= " + liveEval.formatted;
        if (justEvaluated && history.length > 0) return Calc.displayExpr(history[0].expr) + " =";
        return "";
    }

    function flashKey(id) {
        pressedKey = id;
        keyFlashTimer.restart();
    }

    function triggerShake() {
        shakeAnim.restart();
    }

    function playTap() {
        if (api && api.playSound) api.playSound("key");
    }

    function clearAll() {
        expression = "";
        lastResult = "";
        errorText = "";
        justEvaluated = false;
        historyCursor = -1;
        flashKey("AC");
        playTap();
    }

    function backspace() {
        errorText = "";
        historyCursor = -1;
        if (justEvaluated) {
            expression = "";
            justEvaluated = false;
        } else if (expression.length > 0) {
            expression = expression.slice(0, -1);
        }
        flashKey("BS");
        playTap();
    }

    function isBinaryOp(ch) {
        return ch === "+" || ch === "-" || ch === "*" || ch === "/" || ch === "^";
    }

    function appendInput(token) {
        errorText = "";
        historyCursor = -1;
        if (justEvaluated) {
            if (isBinaryOp(token) || token === "%") {
                expression = lastResult.replace(/,/g, "");
            } else {
                expression = "";
            }
            justEvaluated = false;
        }
        if (token === ".") {
            const m = /([0-9.]*)$/.exec(expression);
            if (m && m[1].indexOf(".") !== -1) {
                flashKey(".");
                return;
            }
            if (!m || m[1] === "") token = "0.";
        }
        if (isBinaryOp(token) && expression.length > 0) {
            const last = expression.charAt(expression.length - 1);
            if (isBinaryOp(last) && !(token === "-" && last !== "-")) {
                expression = expression.slice(0, -1);
            }
        }
        expression += token;
        flashKey(token === "0." ? "." : token);
        playTap();
    }

    function appendParens() {
        errorText = "";
        historyCursor = -1;
        if (justEvaluated) {
            expression = "";
            justEvaluated = false;
        }
        const openCount = (expression.match(/\(/g) || []).length;
        const closeCount = (expression.match(/\)/g) || []).length;
        const last = expression.length > 0 ? expression.charAt(expression.length - 1) : "";
        const insertClose = openCount > closeCount && /[0-9)%]/.test(last);
        expression += insertClose ? ")" : "(";
        flashKey("()");
        playTap();
    }

    function evaluateNow() {
        flashKey("=");
        if (expression.trim() === "") return;
        const r = Calc.evaluate(expression);
        if (!r.ok) {
            errorText = r.error || "Invalid expression";
            triggerShake();
            return;
        }
        const entry = {
            expr: expression,
            result: r.formatted,
            raw: String(r.value)
        };
        const next = [entry];
        for (let i = 0; i < history.length && next.length < 30; ++i) {
            next.push(history[i]);
        }
        history = next;
        lastResult = r.formatted;
        expression = r.formatted.replace(/,/g, "");
        errorText = "";
        justEvaluated = true;
        historyCursor = -1;
        playTap();
    }

    function copyResult() {
        const value = liveEval
            ? liveEval.formatted.replace(/,/g, "")
            : (expression !== "" && justEvaluated
                ? lastResult.replace(/,/g, "")
                : (lastResult !== "" ? lastResult.replace(/,/g, "") : expression));
        if (value === "") return;
        if (api && api.copyToClipboard) {
            api.copyToClipboard(value, "Copied " + value);
        }
        copiedText = value;
        copiedResetTimer.restart();
    }

    function recallHistory(index) {
        if (index < 0 || index >= history.length) return;
        historyCursor = index;
        expression = history[index].expr;
        errorText = "";
        justEvaluated = false;
    }

    function stepHistory(delta) {
        if (history.length === 0) return;
        if (delta > 0) {
            const next = Math.min(history.length - 1, historyCursor + 1);
            recallHistory(next);
        } else {
            if (historyCursor <= 0) {
                historyCursor = -1;
                expression = "";
                justEvaluated = false;
                errorText = "";
            } else {
                recallHistory(historyCursor - 1);
            }
        }
        playTap();
    }

    Timer {
        id: keyFlashTimer
        interval: Math.max(70, Math.round(115 / Theme.speedMultiplier))
        onTriggered: root.pressedKey = ""
    }

    Timer {
        id: copiedResetTimer
        interval: 1200
        onTriggered: root.copiedText = ""
    }

    SequentialAnimation {
        id: shakeAnim
        NumberAnimation { target: root; property: "shakeOffset"; to: -8; duration: 45; easing.type: Easing.OutCubic }
        NumberAnimation { target: root; property: "shakeOffset"; to: 8; duration: 45; easing.type: Easing.OutCubic }
        NumberAnimation { target: root; property: "shakeOffset"; to: -6; duration: 45; easing.type: Easing.OutCubic }
        NumberAnimation { target: root; property: "shakeOffset"; to: 0; duration: 45; easing.type: Easing.OutCubic }
    }

    Component.onCompleted: Qt.callLater(function() { root.forceActiveFocus(); })
    onVisibleChanged: {
        if (visible) Qt.callLater(function() { root.forceActiveFocus(); });
    }
    Component.onDestruction: {
        keyFlashTimer.stop();
        copiedResetTimer.stop();
        shakeAnim.stop();
    }

    Keys.onPressed: function(event) {
        const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;

        if (ctrl && event.key === Qt.Key_C) {
            root.copyResult();
            event.accepted = true;
            return;
        }
        if (ctrl && event.key === Qt.Key_H) {
            root.historyOpen = !root.historyOpen;
            event.accepted = true;
            return;
        }
        if (ctrl && event.key === Qt.Key_Backspace) {
            root.clearAll();
            event.accepted = true;
            return;
        }

        if (event.key === Qt.Key_Escape) {
            if (root.historyOpen) {
                root.historyOpen = false;
            } else if (root.expression !== "" || root.errorText !== "") {
                root.clearAll();
            } else if (root.api && root.api.closeModule) {
                root.api.closeModule("calculator");
            }
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Equal) {
            root.evaluateNow();
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_Backspace) {
            root.backspace();
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_Delete) {
            root.clearAll();
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_Up) {
            root.stepHistory(1);
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_Down) {
            root.stepHistory(-1);
            event.accepted = true;
            return;
        }

        const t = event.text || "";
        if (t === "c" || t === "C") {
            root.clearAll();
            event.accepted = true;
            return;
        }
        if (t === "h" || t === "H") {
            root.historyOpen = !root.historyOpen;
            event.accepted = true;
            return;
        }
        if (t === "x" || t === "X") {
            root.appendInput("*");
            event.accepted = true;
            return;
        }
        if (t === ",") {
            root.appendInput(".");
            event.accepted = true;
            return;
        }
        if (t === "(" || t === ")") {
            root.appendInput(t);
            root.flashKey("()");
            event.accepted = true;
            return;
        }
        if (t.length === 1 && "0123456789.+-*/^%".indexOf(t) !== -1) {
            root.appendInput(t);
            event.accepted = true;
        }
    }

    component CalcKey: Rectangle {
        id: keyItem

        property string label: ""
        property string keyId: ""
        property string kind: "num" // "num" | "op" | "fn" | "eq"
        property string iconName: ""
        signal triggered()

        readonly property bool isFlashed: root.pressedKey !== "" && root.pressedKey === keyItem.keyId
        readonly property bool isPressed: keyMouse.pressed || isFlashed

        Layout.fillWidth: true
        Layout.fillHeight: true
        radius: 10
        clip: true

        color: {
            if (kind === "eq") {
                return isPressed
                    ? Qt.darker(Theme.accent, 1.12)
                    : (keyMouse.containsMouse ? Qt.lighter(Theme.accent, 1.08) : Theme.accent);
            }
            if (isFlashed) return Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.22);
            if (kind === "op") return keyMouse.containsMouse ? Theme.cardHover : Theme.surfaceRaised;
            if (kind === "fn") return keyMouse.containsMouse ? Theme.cardHover : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.05);
            return keyMouse.containsMouse ? Theme.cardHover : Theme.cardBg;
        }

        border.width: 1
        border.color: {
            if (kind === "eq") return Theme.accent;
            if (isFlashed) return Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.55);
            if (keyMouse.containsMouse) return Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.2);
            return Theme.borderSubtle;
        }

        scale: isPressed ? 0.92 : 1.0

        Behavior on color { ColorAnimation { duration: Math.max(60, Math.round(120 / Theme.speedMultiplier)); easing.type: Easing.OutCubic } }
        Behavior on border.color { ColorAnimation { duration: Math.max(60, Math.round(120 / Theme.speedMultiplier)); easing.type: Easing.OutCubic } }
        Behavior on scale {
            NumberAnimation {
                duration: Math.max(60, Math.round(160 / Theme.speedMultiplier))
                easing.type: Theme.reduceMotion ? Easing.OutCubic : Easing.OutBack
                easing.overshoot: Theme.reduceMotion ? 0.0 : Theme.springOvershoot
            }
        }

        Item {
            anchors.centerIn: parent
            width: keyItem.iconName !== "" ? 18 : keyLabel.implicitWidth
            height: keyItem.iconName !== "" ? 18 : keyLabel.implicitHeight

            SvgIcon {
                anchors.centerIn: parent
                visible: keyItem.iconName !== ""
                sourceName: keyItem.iconName
                iconSize: 16
                color: keyItem.kind === "eq" ? Theme.accentFg : (keyItem.kind === "op" ? Theme.accent : Theme.text)
            }

            Text {
                id: keyLabel
                anchors.centerIn: parent
                visible: keyItem.iconName === ""
                text: keyItem.label
                font.family: Theme.fontMono
                font.pixelSize: keyItem.kind === "op" || keyItem.kind === "eq" ? 18 : (keyItem.kind === "fn" ? 13 : 16)
                font.weight: keyItem.kind === "eq" || keyItem.kind === "op" ? Font.Bold : Font.DemiBold
                color: {
                    if (keyItem.kind === "eq") return Theme.accentFg;
                    if (keyItem.kind === "op") return Theme.accent;
                    if (keyItem.kind === "fn") return Theme.textSub;
                    return Theme.text;
                }
            }
        }

        MouseArea {
            id: keyMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.ArrowCursor
            onClicked: {
                root.forceActiveFocus();
                keyItem.triggered();
            }
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.surfaceBg

        MouseArea {
            anchors.fill: parent
            z: -1
            onClicked: root.forceActiveFocus()
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 14
            spacing: 10

            // Top bar (canonical Paithosh App Header)
            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Rectangle {
                    width: 34
                    height: 34
                    radius: 17
                    color: Theme.accent

                    SvgIcon {
                        anchors.centerIn: parent
                        sourceName: "calculator"
                        iconSize: 17
                        color: Theme.accentFg
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 1

                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: "Calculator"
                        font.family: Theme.fontSans
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        color: Theme.text
                        elide: Text.ElideRight
                    }

                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: "Quick • Keyboard"
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        color: Theme.textSub
                        elide: Text.ElideRight
                    }
                }

                UI.Button {
                    variant: "subtle"
                    iconName: root.copiedText !== "" ? "check" : "copy"
                    text: root.copiedText !== "" ? "Copied" : "Copy"
                    fixedHeight: 28
                    horizontalPadding: 9
                    fontSize: 11
                    onClicked: {
                        root.forceActiveFocus();
                        root.copyResult();
                    }
                }

                UI.Button {
                    variant: root.historyOpen ? "secondary" : "subtle"
                    iconName: "clock"
                    text: root.history.length > 0 ? String(root.history.length) : ""
                    fixedHeight: 28
                    horizontalPadding: 9
                    fontSize: 11
                    onClicked: {
                        root.forceActiveFocus();
                        root.historyOpen = !root.historyOpen;
                    }
                }
            }

            // Display card
            Rectangle {
                id: displayCard
                Layout.fillWidth: true
                Layout.preferredHeight: 96
                radius: 12
                clip: true
                color: Theme.pillBg
                border.width: 1
                border.color: root.errorText !== ""
                    ? Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.7)
                    : Theme.borderSubtle

                transform: Translate { x: root.shakeOffset }

                Behavior on border.color {
                    ColorAnimation {
                        duration: Math.max(80, Math.round(160 / Theme.speedMultiplier))
                        easing.type: Easing.OutCubic
                    }
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    anchors.topMargin: 10
                    anchors.bottomMargin: 10
                    spacing: 4

                    Text {
                        id: mainText
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        horizontalAlignment: Text.AlignRight
                        verticalAlignment: Text.AlignVCenter
                        text: root.mainDisplay
                        font.family: Theme.fontMono
                        font.pixelSize: text.length > 18 ? 19 : (text.length > 13 ? 23 : 28)
                        font.weight: Font.Bold
                        color: root.expression === "" && root.lastResult === "" ? Theme.textMuted : Theme.text
                        elide: Text.ElideLeft

                        Behavior on font.pixelSize {
                            NumberAnimation {
                                duration: Math.max(60, Math.round(140 / Theme.speedMultiplier))
                                easing.type: Easing.OutCubic
                            }
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        Layout.preferredHeight: 18
                        horizontalAlignment: Text.AlignRight
                        verticalAlignment: Text.AlignVCenter
                        text: root.subDisplay
                        font.family: root.errorText !== "" ? Theme.fontSans : Theme.fontMono
                        font.pixelSize: 12
                        font.weight: Font.Medium
                        color: root.errorText !== "" ? Theme.dangerText : Theme.textSub
                        elide: Text.ElideRight
                        opacity: root.subDisplay !== "" ? 1.0 : 0.0

                        Behavior on opacity {
                            NumberAnimation {
                                duration: Math.max(60, Math.round(140 / Theme.speedMultiplier))
                                easing.type: Easing.OutCubic
                            }
                        }
                    }
                }
            }

            // Collapsible history drawer (smooth height + opacity, never hard-snapped)
            Rectangle {
                id: historyDrawer
                Layout.fillWidth: true
                Layout.preferredHeight: root.historyOpen ? Math.min(136, Math.max(60, historyCol.implicitHeight + 16)) : 0
                radius: 12
                clip: true
                color: Theme.pillBg
                border.width: opacity > 0.05 ? 1 : 0
                border.color: Theme.borderSubtle
                opacity: root.historyOpen ? 1.0 : 0.0
                visible: opacity > 0.01 || height > 1

                Behavior on Layout.preferredHeight {
                    NumberAnimation {
                        duration: Theme.smoothMs
                        easing.type: Easing.OutCubic
                    }
                }
                Behavior on opacity {
                    NumberAnimation {
                        duration: Math.max(60, Math.round(200 / Theme.speedMultiplier))
                        easing.type: Easing.OutCubic
                    }
                }

                Flickable {
                    anchors.fill: parent
                    anchors.margins: 8
                    contentHeight: historyCol.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true

                    ColumnLayout {
                        id: historyCol
                        width: parent.width
                        spacing: 4

                        RowLayout {
                            Layout.fillWidth: true
                            visible: root.history.length > 0

                            Text {
                                text: "HISTORY"
                                font.family: Theme.fontMono
                                font.pixelSize: 9
                                font.weight: Font.DemiBold
                                font.letterSpacing: 0.6
                                color: Theme.textMuted
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                elide: Text.ElideRight
                            }

                            UI.Button {
                                variant: "subtle"
                                text: "Clear"
                                fixedHeight: 24
                                horizontalPadding: 8
                                fontSize: 10
                                onClicked: {
                                    root.history = [];
                                    root.historyCursor = -1;
                                    root.forceActiveFocus();
                                }
                            }
                        }

                        Text {
                            visible: root.history.length === 0
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Layout.topMargin: 8
                            horizontalAlignment: Text.AlignHCenter
                            text: "No calculations yet"
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            color: Theme.textMuted
                            elide: Text.ElideRight
                        }

                        Repeater {
                            model: root.history
                            delegate: Rectangle {
                                id: hRow
                                required property var modelData
                                required property int index

                                Layout.fillWidth: true
                                Layout.preferredHeight: 30
                                radius: 8
                                clip: true
                                color: hMouse.containsMouse ? Theme.cardHover : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.035)
                                scale: hMouse.pressed ? 0.98 : 1.0

                                Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                Behavior on scale {
                                    NumberAnimation {
                                        duration: 140
                                        easing.type: Theme.reduceMotion ? Easing.OutCubic : Easing.OutBack
                                        easing.overshoot: Theme.reduceMotion ? 0.0 : Theme.springOvershoot
                                    }
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    spacing: 8

                                    Text {
                                        text: Calc.displayExpr(hRow.modelData.expr)
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                        color: Theme.textSub
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        elide: Text.ElideLeft
                                    }

                                    Text {
                                        text: "= " + hRow.modelData.result
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                        color: Theme.text
                                    }
                                }

                                MouseArea {
                                    id: hMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.ArrowCursor
                                    onClicked: {
                                        root.recallHistory(hRow.index);
                                        root.historyOpen = false;
                                        root.forceActiveFocus();
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Keypad (5x4 grid)
            GridLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                columns: 4
                rowSpacing: 8
                columnSpacing: 8

                CalcKey { label: "AC"; keyId: "AC"; kind: "fn"; onTriggered: root.clearAll() }
                CalcKey { label: "( )"; keyId: "()"; kind: "fn"; onTriggered: root.appendParens() }
                CalcKey { label: "%"; keyId: "%"; kind: "fn"; onTriggered: root.appendInput("%") }
                CalcKey { label: "÷"; keyId: "/"; kind: "op"; onTriggered: root.appendInput("/") }

                CalcKey { label: "7"; keyId: "7"; kind: "num"; onTriggered: root.appendInput("7") }
                CalcKey { label: "8"; keyId: "8"; kind: "num"; onTriggered: root.appendInput("8") }
                CalcKey { label: "9"; keyId: "9"; kind: "num"; onTriggered: root.appendInput("9") }
                CalcKey { label: "×"; keyId: "*"; kind: "op"; onTriggered: root.appendInput("*") }

                CalcKey { label: "4"; keyId: "4"; kind: "num"; onTriggered: root.appendInput("4") }
                CalcKey { label: "5"; keyId: "5"; kind: "num"; onTriggered: root.appendInput("5") }
                CalcKey { label: "6"; keyId: "6"; kind: "num"; onTriggered: root.appendInput("6") }
                CalcKey { label: "−"; keyId: "-"; kind: "op"; onTriggered: root.appendInput("-") }

                CalcKey { label: "1"; keyId: "1"; kind: "num"; onTriggered: root.appendInput("1") }
                CalcKey { label: "2"; keyId: "2"; kind: "num"; onTriggered: root.appendInput("2") }
                CalcKey { label: "3"; keyId: "3"; kind: "num"; onTriggered: root.appendInput("3") }
                CalcKey { label: "+"; keyId: "+"; kind: "op"; onTriggered: root.appendInput("+") }

                CalcKey { label: "0"; keyId: "0"; kind: "num"; onTriggered: root.appendInput("0") }
                CalcKey { label: "."; keyId: "."; kind: "num"; onTriggered: root.appendInput(".") }
                CalcKey { iconName: "arrow-left"; keyId: "BS"; kind: "fn"; onTriggered: root.backspace() }
                CalcKey { label: "="; keyId: "="; kind: "eq"; onTriggered: root.evaluateNow() }
            }

            // Compact keyboard hint strip
            Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                horizontalAlignment: Text.AlignHCenter
                text: "Enter =  •  Esc Clear  •  ↑↓ History  •  Ctrl+C Copy  •  ^ Pow"
                font.family: Theme.fontMono
                font.pixelSize: 9
                color: Theme.textMuted
                elide: Text.ElideRight
            }
        }
    }
}
