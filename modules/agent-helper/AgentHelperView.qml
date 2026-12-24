import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import qs
import qs.components
import qs.components.common
import qs.components.ui as UI

FocusScope {
    id: root

    required property var shellState
    required property var api
    required property var moduleService
    required property string moduleDir

    implicitWidth: 920
    implicitHeight: 626

    // "questions" | "plans" | "sessions" | "settings"
    property string activeSection: "questions"
    property int selectedPlanIndex: 0

    // Map of "<requestId>:<qIdx>" -> string | array<string>
    property var draftSelections: ({})
    property var customDrafts: ({})
    property int draftRev: 0

    readonly property bool isBottomBar: Boolean(shellState && shellState.barPosition === "bottom")
    readonly property var pendingQuestions: (moduleService && moduleService.pendingQuestions) ? moduleService.pendingQuestions : []
    readonly property var plans: (moduleService && moduleService.plans) ? moduleService.plans : []
    readonly property var sessions: (moduleService && moduleService.sessions) ? moduleService.sessions : []
    readonly property bool hooksInstalled: Boolean(moduleService && moduleService.hooksInstalled)
    readonly property bool daemonConnected: Boolean(moduleService && moduleService.daemonConnected)

    readonly property var activePlan: {
        if (plans.length === 0) return null;
        const idx = Math.max(0, Math.min(selectedPlanIndex, plans.length - 1));
        return plans[idx];
    }

    function _syncRequestedSection() {
        if (!moduleService || !moduleService.requestedSection) return;
        const sec = String(moduleService.requestedSection);
        if (sec === "questions" || sec === "plans" || sec === "sessions" || sec === "settings") {
            root.activeSection = sec;
        }
        moduleService.requestedSection = "";
    }

    Connections {
        target: root.moduleService
        function onRequestedSectionChanged() {
            root._syncRequestedSection();
        }
        function onRevisionChanged() {
            if (root.selectedPlanIndex >= root.plans.length) {
                root.selectedPlanIndex = 0;
            }
        }
    }

    Component.onCompleted: {
        _syncRequestedSection();
        if (pendingQuestions.length === 0 && plans.length > 0 && activeSection === "questions") {
            activeSection = "plans";
        }
    }

    function _toList(val) {
        return (val && typeof val !== "string" && typeof val.length === "number") ? val : [];
    }

    function _selKey(reqId, qIdx) {
        return String(reqId) + ":" + String(qIdx);
    }

    function _isOptionSelected(reqId, qIdx, optText, isMulti) {
        void draftRev;
        const k = _selKey(reqId, qIdx);
        const cur = draftSelections[k];
        if (isMulti) {
            return _toList(cur).indexOf(optText) !== -1;
        }
        return cur === optText;
    }

    function _toggleOption(reqId, qIdx, optText, isMulti) {
        const k = _selKey(reqId, qIdx);
        const next = Object.assign({}, draftSelections);
        if (isMulti) {
            const curArr = _toList(next[k]);
            const arr = [];
            for (let i = 0; i < curArr.length; ++i) arr.push(curArr[i]);
            const idx = arr.indexOf(optText);
            if (idx === -1) arr.push(optText);
            else arr.splice(idx, 1);
            next[k] = arr;
        } else {
            next[k] = (next[k] === optText) ? "" : optText;
        }
        draftSelections = next;
        draftRev += 1;
    }

    function _setCustomText(reqId, qIdx, txt) {
        const k = _selKey(reqId, qIdx);
        const next = Object.assign({}, customDrafts);
        next[k] = String(txt || "");
        customDrafts = next;
        draftRev += 1;
    }

    function _hasAnswer(qReq) {
        void draftRev;
        if (!qReq) return false;
        const qs = _toList(qReq.questions);
        for (let i = 0; i < qs.length; ++i) {
            const k = _selKey(qReq.requestId, i);
            const custom = String(customDrafts[k] || "").trim();
            if (custom !== "") return true;
            const sel = draftSelections[k];
            if (typeof sel === "string" && sel.trim() !== "") return true;
            if (_toList(sel).length > 0) return true;
        }
        return false;
    }

    function _submitQuestion(qReq) {
        if (!moduleService || !qReq) return;
        const qs = _toList(qReq.questions);
        const answers = {};
        for (let i = 0; i < qs.length; ++i) {
            const k = _selKey(qReq.requestId, i);
            const custom = String(customDrafts[k] || "").trim();
            const sel = draftSelections[k];
            const selList = _toList(sel);
            if (custom !== "") {
                if (selList.length > 0) {
                    const merged = [];
                    for (let j = 0; j < selList.length; ++j) merged.push(selList[j]);
                    merged.push(custom);
                    answers[String(i)] = merged;
                } else {
                    answers[String(i)] = custom;
                }
            } else if (sel !== undefined && sel !== "") {
                answers[String(i)] = sel;
            }
        }
        moduleService.answerQuestion(qReq.requestId, answers);
    }

    function _formatRelativeTime(ms) {
        if (!ms || ms <= 0) return "";
        const diffSec = Math.max(0, Math.floor((Date.now() - ms) / 1000));
        if (diffSec < 60) return diffSec + "s ago";
        const diffMin = Math.floor(diffSec / 60);
        if (diffMin < 60) return diffMin + "m ago";
        const diffHr = Math.floor(diffMin / 60);
        return diffHr + "h ago";
    }

    function _shortCwd(path) {
        const s = String(path || "").trim();
        if (s === "") return "Workspace";
        const parts = s.split("/").filter(function(p) { return p.length > 0; });
        return parts.length > 0 ? parts[parts.length - 1] : s;
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        UI.Sidebar {
            id: sidebar
            compact: true
            currentKey: root.activeSection
            bottomLeftCorner: root.isBottomBar ? 0 : 18
            topLeftCorner: root.isBottomBar ? 18 : 0
            navItems: [
                {
                    key: "questions",
                    label: "Questions",
                    iconName: "message-square",
                    badge: root.pendingQuestions.length > 0 ? String(root.pendingQuestions.length) : ""
                },
                {
                    key: "plans",
                    label: "Plans",
                    iconName: "file",
                    badge: root.plans.length > 0 ? String(root.plans.length) : ""
                },
                {
                    key: "sessions",
                    label: "Sessions",
                    iconName: "terminal",
                    badge: root.sessions.length > 0 ? String(root.sessions.length) : ""
                },
                {
                    key: "settings",
                    label: "Settings",
                    iconName: "settings"
                }
            ]
            onItemClicked: function(item) {
                if (item && item.key) {
                    root.activeSection = item.key;
                }
            }

            header: [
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
                            sourceName: "sparkles"
                            iconSize: 17
                            color: Theme.accentFg
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: "Agent Helper"
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: root.hooksInstalled ? "Antigravity 2.0" : "Setup needed"
                            color: root.hooksInstalled ? Theme.textSub : Theme.warn
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                    }
                }
            ]

            footer: [
                Rectangle {
                    Layout.fillWidth: true
                    height: 36
                    radius: 10
                    clip: true
                    color: Theme.surfaceRaised
                    border.width: 1
                    border.color: root.hooksInstalled ? Theme.borderSubtle : Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.45)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 8
                        SvgIcon {
                            sourceName: root.hooksInstalled ? "check" : "bell"
                            iconSize: 14
                            color: root.hooksInstalled ? Theme.textSub : Theme.warn
                        }
                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: root.hooksInstalled ? "Hooks connected" : "Hooks disconnected"
                            color: root.hooksInstalled ? Theme.textSub : Theme.warn
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                    }
                }
            ]
        }

        // Right Workspace
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: Theme.surfaceBg
            clip: true

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 18
                spacing: 14

                // Header Bar
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: {
                                if (root.activeSection === "questions") return "Agent Questions";
                                if (root.activeSection === "plans") return "Generated Plans";
                                if (root.activeSection === "sessions") return "Active Sessions";
                                return "Helper Settings";
                            }
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 20
                            font.weight: Font.Bold
                            elide: Text.ElideRight
                        }
                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: {
                                if (root.activeSection === "questions") return "Reply to Antigravity prompts directly from Dynamic Island";
                                if (root.activeSection === "plans") return "Inspect implementation plans and walkthroughs as they are written";
                                if (root.activeSection === "sessions") return "Live status of Antigravity Agent 2.0 conversations";
                                return "Manage Antigravity hook integration and Island behavior";
                            }
                            color: Theme.textSub
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            elide: Text.ElideRight
                        }
                    }

                    UI.Button {
                        visible: !root.hooksInstalled && root.activeSection !== "settings"
                        text: "Connect Hooks"
                        iconName: "sparkles"
                        variant: "primary"
                        onClicked: {
                            if (root.moduleService) root.moduleService.setHooksEnabled(true);
                        }
                    }
                }

                // ==========================================================
                // TAB 1: QUESTIONS
                // ==========================================================
                Flickable {
                    visible: opacity > 0.01
                    opacity: root.activeSection === "questions" ? 1.0 : 0.0
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    contentWidth: width
                    contentHeight: questionsCol.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true

                    Behavior on opacity {
                        enabled: !Theme.reduceMotion
                        NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
                    }

                    ColumnLayout {
                        id: questionsCol
                        width: parent.width
                        spacing: 12

                        // Empty state
                        Rectangle {
                            visible: root.pendingQuestions.length === 0
                            Layout.fillWidth: true
                            height: 220
                            radius: Theme.radiusCard
                            clip: true
                            color: Theme.cardBg
                            border.width: 1
                            border.color: Theme.borderSubtle

                            ColumnLayout {
                                anchors.centerIn: parent
                                width: Math.min(parent.width - 48, 380)
                                spacing: 10
                                SvgIcon {
                                    Layout.alignment: Qt.AlignHCenter
                                    sourceName: "message-square"
                                    iconSize: 28
                                    color: Theme.textMuted
                                }
                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    horizontalAlignment: Text.AlignHCenter
                                    text: root.hooksInstalled ? "No pending agent questions" : "Antigravity hooks are not connected"
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 14
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }
                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    horizontalAlignment: Text.AlignHCenter
                                    wrapMode: Text.WordWrap
                                    text: root.hooksInstalled
                                        ? "When Antigravity asks a question, it will appear on Dynamic Island so you can reply here."
                                        : "Connect hooks to intercept agent questions and plans automatically."
                                    color: Theme.textSub
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                }
                                UI.Button {
                                    visible: !root.hooksInstalled
                                    Layout.alignment: Qt.AlignHCenter
                                    text: "Connect Hooks Now"
                                    variant: "primary"
                                    onClicked: {
                                        if (root.moduleService) root.moduleService.setHooksEnabled(true);
                                    }
                                }
                            }
                        }

                        // Pending Question Cards
                        Repeater {
                            model: root.pendingQuestions
                            delegate: Rectangle {
                                id: qCard
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: qCardInner.implicitHeight + 28
                                radius: Theme.radiusCard
                                clip: true
                                color: Theme.cardBg
                                border.width: 1
                                border.color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.45)

                                ColumnLayout {
                                    id: qCardInner
                                    anchors.fill: parent
                                    anchors.margins: 14
                                    spacing: 12

                                    // Card Meta Header
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Rectangle {
                                            width: 28
                                            height: 28
                                            radius: 8
                                            color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.14)
                                            SvgIcon {
                                                anchors.centerIn: parent
                                                sourceName: "message-square"
                                                iconSize: 14
                                                color: Theme.warn
                                            }
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            text: root._shortCwd(qCard.modelData.cwd)
                                            color: Theme.text
                                            font.family: Theme.fontSans
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            text: root._formatRelativeTime(qCard.modelData.createdAtMs)
                                            color: Theme.textMuted
                                            font.family: Theme.fontMono
                                            font.pixelSize: 11
                                        }
                                    }

                                    // Questions List
                                    Repeater {
                                        model: root._toList(qCard.modelData.questions)
                                        delegate: Item {
                                            id: qItemWrap
                                            required property var modelData
                                            required property int index
                                            Layout.fillWidth: true
                                            implicitHeight: qItemCol.implicitHeight

                                            ColumnLayout {
                                                id: qItemCol
                                                width: parent.width
                                                spacing: 8

                                                Text {
                                                    Layout.fillWidth: true
                                                    Layout.minimumWidth: 0
                                                    wrapMode: Text.WordWrap
                                                    text: qItemWrap.modelData.question || ""
                                                    color: Theme.text
                                                    font.family: Theme.fontSans
                                                    font.pixelSize: 13
                                                    font.weight: Font.Medium
                                                }

                                                // Option Pills
                                                Flow {
                                                    visible: root._toList(qItemWrap.modelData.options).length > 0
                                                    Layout.fillWidth: true
                                                    spacing: 8

                                                    Repeater {
                                                        model: root._toList(qItemWrap.modelData.options)
                                                        delegate: Rectangle {
                                                            id: optPill
                                                            required property var modelData
                                                            readonly property bool selected: root._isOptionSelected(
                                                                qCard.modelData.requestId,
                                                                qItemWrap.index,
                                                                String(optPill.modelData),
                                                                Boolean(qItemWrap.modelData.isMultiSelect)
                                                            )
                                                            implicitWidth: Math.min(qCardInner.width, optRow.implicitWidth + 24)
                                                            implicitHeight: Math.max(34, optRow.implicitHeight + 16)
                                                            height: implicitHeight
                                                            radius: 9
                                                            clip: true
                                                            color: selected
                                                                ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.16)
                                                                : (optMouse.containsMouse ? Theme.cardHover : Theme.surfaceRaised)
                                                            border.width: selected ? 1.5 : 1
                                                            border.color: selected
                                                                ? Theme.accent
                                                                : (optMouse.containsMouse ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.24) : Theme.borderSubtle)
                                                            scale: optMouse.pressed ? 0.96 : 1.0

                                                            Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                                            Behavior on scale {
                                                                enabled: !Theme.reduceMotion
                                                                NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot }
                                                            }

                                                            RowLayout {
                                                                id: optRow
                                                                anchors.centerIn: parent
                                                                width: Math.min(implicitWidth, qCardInner.width - 24)
                                                                spacing: 6
                                                                SvgIcon {
                                                                    visible: optPill.selected
                                                                    sourceName: "check"
                                                                    iconSize: 13
                                                                    color: Theme.accent
                                                                }
                                                                Text {
                                                                    Layout.fillWidth: true
                                                                    Layout.minimumWidth: 0
                                                                    text: String(optPill.modelData)
                                                                    color: Theme.text
                                                                    font.family: Theme.fontSans
                                                                    font.pixelSize: 12
                                                                    font.weight: optPill.selected ? Font.DemiBold : Font.Normal
                                                                    wrapMode: Text.Wrap
                                                                }
                                                            }

                                                            MouseArea {
                                                                id: optMouse
                                                                anchors.fill: parent
                                                                hoverEnabled: true
                                                                cursorShape: Qt.ArrowCursor
                                                                onClicked: root._toggleOption(
                                                                    qCard.modelData.requestId,
                                                                    qItemWrap.index,
                                                                    String(optPill.modelData),
                                                                    Boolean(qItemWrap.modelData.isMultiSelect)
                                                                )
                                                            }
                                                        }
                                                    }
                                                }

                                                // Custom Answer Input
                                                UI.InputField {
                                                    placeholder: "Or type a custom response..."
                                                    surface: "pill"
                                                    fieldHeight: 36
                                                    radius: 9
                                                    onTextChanged: root._setCustomText(qCard.modelData.requestId, qItemWrap.index, text)
                                                    onAccepted: root._submitQuestion(qCard.modelData)
                                                }
                                            }
                                        }
                                    }

                                    // Action Row
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Item { Layout.fillWidth: true }
                                        UI.Button {
                                            text: "Answer in Antigravity"
                                            variant: "subtle"
                                            onClicked: {
                                                if (root.moduleService) root.moduleService.dismissQuestion(qCard.modelData.requestId);
                                            }
                                        }
                                        UI.Button {
                                            readonly property bool canSend: root._hasAnswer(qCard.modelData)
                                            visible: opacity > 0.01
                                            opacity: canSend ? 1.0 : 0.0
                                            enabled: canSend
                                            text: "Send Reply"
                                            iconName: "check"
                                            variant: "primary"
                                            onClicked: root._submitQuestion(qCard.modelData)

                                            Behavior on opacity {
                                                enabled: !Theme.reduceMotion
                                                NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ==========================================================
                // TAB 2: PLANS (Full-width reader + horizontal switcher)
                // ==========================================================
                ColumnLayout {
                    visible: opacity > 0.01
                    opacity: root.activeSection === "plans" ? 1.0 : 0.0
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 10

                    Behavior on opacity {
                        enabled: !Theme.reduceMotion
                        NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
                    }

                    // Empty state
                    Rectangle {
                        visible: root.plans.length === 0
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: Theme.radiusCard
                        clip: true
                        color: Theme.cardBg
                        border.width: 1
                        border.color: Theme.borderSubtle

                        ColumnLayout {
                            anchors.centerIn: parent
                            width: Math.min(parent.width - 48, 360)
                            spacing: 8
                            SvgIcon {
                                Layout.alignment: Qt.AlignHCenter
                                sourceName: "file"
                                iconSize: 28
                                color: Theme.textMuted
                            }
                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                horizontalAlignment: Text.AlignHCenter
                                text: "No plans captured yet"
                                color: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: 14
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.WordWrap
                                text: "When Antigravity writes an implementation plan or walkthrough, it appears here automatically."
                                color: Theme.textSub
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                            }
                        }
                    }

                    // Horizontal Plan Switcher (shown when 2+ plans exist)
                    Flickable {
                        visible: root.plans.length > 1
                        Layout.fillWidth: true
                        Layout.preferredHeight: 38
                        contentWidth: planTabsRow.implicitWidth
                        contentHeight: height
                        boundsBehavior: Flickable.StopAtBounds
                        clip: true

                        RowLayout {
                            id: planTabsRow
                            height: parent.height
                            spacing: 8

                            Repeater {
                                model: root.plans
                                delegate: Rectangle {
                                    id: planTab
                                    required property var modelData
                                    required property int index
                                    readonly property bool selected: index === root.selectedPlanIndex
                                    implicitWidth: Math.min(260, planTabRow.implicitWidth + 20)
                                    height: 34
                                    radius: 9
                                    clip: true
                                    color: selected
                                        ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.16)
                                        : (planMouse.containsMouse ? Theme.cardHover : Theme.cardBg)
                                    border.width: selected ? 1.5 : 1
                                    border.color: selected ? Theme.accent : Theme.borderSubtle
                                    scale: planMouse.pressed ? 0.96 : 1.0

                                    Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                    Behavior on scale {
                                        enabled: !Theme.reduceMotion
                                        NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot }
                                    }

                                    RowLayout {
                                        id: planTabRow
                                        anchors.centerIn: parent
                                        width: Math.min(implicitWidth, 240)
                                        spacing: 6
                                        SvgIcon {
                                            sourceName: "file"
                                            iconSize: 13
                                            color: planTab.selected ? Theme.accent : Theme.textSub
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            maximumLineCount: 1
                                            text: planTab.modelData.title || "Plan"
                                            color: Theme.text
                                            font.family: Theme.fontSans
                                            font.pixelSize: 12
                                            font.weight: planTab.selected ? Font.DemiBold : Font.Normal
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            text: root._formatRelativeTime(planTab.modelData.updatedAtMs)
                                            color: Theme.textMuted
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
                                        }
                                    }

                                    MouseArea {
                                        id: planMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.ArrowCursor
                                        onClicked: root.selectedPlanIndex = planTab.index
                                    }
                                }
                            }
                        }
                    }

                    // Full-Width Plan Reader Card
                    Rectangle {
                        visible: root.activePlan !== null
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: Theme.radiusCard
                        clip: true
                        color: Theme.cardBg
                        border.width: 1
                        border.color: Theme.borderSubtle

                        ColumnLayout {
                            anchors.fill: parent
                            spacing: 0

                            // Compact Metadata Toolbar
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 46
                                color: Theme.surfaceRaised

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 14
                                    anchors.rightMargin: 12
                                    spacing: 10

                                    Rectangle {
                                        Layout.preferredHeight: 24
                                        implicitWidth: wsLbl.implicitWidth + 16
                                        radius: 6
                                        color: Theme.cardBg
                                        border.width: 1
                                        border.color: Theme.borderSubtle
                                        Text {
                                            id: wsLbl
                                            anchors.centerIn: parent
                                            text: root.activePlan ? root._shortCwd(root.activePlan.cwd) : ""
                                            color: Theme.text
                                            font.family: Theme.fontSans
                                            font.pixelSize: 11
                                            font.weight: Font.DemiBold
                                        }
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        maximumLineCount: 1
                                        text: root.activePlan ? (root.activePlan.path || "") : ""
                                        color: Theme.textMuted
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                        elide: Text.ElideMiddle
                                    }

                                    Text {
                                        text: root.activePlan ? root._formatRelativeTime(root.activePlan.updatedAtMs) : ""
                                        color: Theme.textSub
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                    }

                                    UI.Button {
                                        text: "Copy"
                                        iconName: "copy"
                                        variant: "secondary"
                                        fixedHeight: 28
                                        onClicked: {
                                            if (root.api && root.activePlan) {
                                                root.api.copyToClipboard(root.activePlan.content || "", "Plan copied");
                                            }
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                height: 1
                                color: Theme.borderSubtle
                            }

                            Flickable {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                contentWidth: width
                                contentHeight: planBodyText.implicitHeight + 36
                                boundsBehavior: Flickable.StopAtBounds
                                clip: true

                                TextEdit {
                                    id: planBodyText
                                    x: 18
                                    y: 16
                                    width: Math.max(0, parent.width - 36)
                                    readOnly: true
                                    selectByMouse: true
                                    wrapMode: TextEdit.Wrap
                                    textFormat: TextEdit.MarkdownText
                                    text: root.activePlan ? (root.activePlan.content || "") : ""
                                    color: Theme.text
                                    selectedTextColor: Theme.accentFg
                                    selectionColor: Theme.accent
                                    font.family: Theme.fontSans
                                    font.pixelSize: 13
                                }
                            }

                            // Plan Approval Bar (shown when agent requests feedback)
                            Rectangle {
                                visible: Boolean(root.activePlan && root.activePlan.awaitingApproval)
                                Layout.fillWidth: true
                                height: 1
                                color: Theme.borderSubtle
                            }

                            Rectangle {
                                visible: Boolean(root.activePlan && root.activePlan.awaitingApproval)
                                Layout.fillWidth: true
                                Layout.preferredHeight: 56
                                color: Theme.surfaceRaised

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 14
                                    anchors.rightMargin: 14
                                    spacing: 8

                                    UI.InputField {
                                        id: planFeedbackInput
                                        Layout.fillWidth: true
                                        placeholder: "Request changes (optional)..."
                                        surface: "pill"
                                        fieldHeight: 34
                                        radius: 9
                                        onAccepted: {
                                            if (root.moduleService && root.activePlan && text.trim() !== "") {
                                                root.moduleService.rejectPlan(root.activePlan.requestId, text.trim());
                                                text = "";
                                            }
                                        }
                                    }

                                    UI.Button {
                                        readonly property bool hasFeedback: planFeedbackInput.text.trim() !== ""
                                        visible: opacity > 0.01
                                        opacity: hasFeedback ? 1.0 : 0.0
                                        enabled: hasFeedback
                                        text: "Request Changes"
                                        variant: "secondary"
                                        fixedHeight: 34
                                        onClicked: {
                                            if (root.moduleService && root.activePlan) {
                                                root.moduleService.rejectPlan(root.activePlan.requestId, planFeedbackInput.text.trim());
                                                planFeedbackInput.text = "";
                                            }
                                        }
                                        Behavior on opacity {
                                            enabled: !Theme.reduceMotion
                                            NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
                                        }
                                    }

                                    UI.Button {
                                        text: "Approve & Proceed"
                                        iconName: "check"
                                        variant: "primary"
                                        fixedHeight: 34
                                        onClicked: {
                                            if (root.moduleService && root.activePlan) {
                                                root.moduleService.approvePlan(root.activePlan.requestId);
                                                planFeedbackInput.text = "";
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ==========================================================
                // TAB 3: SESSIONS
                // ==========================================================
                Flickable {
                    visible: opacity > 0.01
                    opacity: root.activeSection === "sessions" ? 1.0 : 0.0
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    contentWidth: width
                    contentHeight: sessionsCol.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true

                    Behavior on opacity {
                        enabled: !Theme.reduceMotion
                        NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
                    }

                    ColumnLayout {
                        id: sessionsCol
                        width: parent.width
                        spacing: 8

                        Rectangle {
                            visible: root.sessions.length === 0
                            Layout.fillWidth: true
                            height: 160
                            radius: Theme.radiusCard
                            clip: true
                            color: Theme.cardBg
                            border.width: 1
                            border.color: Theme.borderSubtle

                            Text {
                                anchors.centerIn: parent
                                text: "No Antigravity sessions recorded yet"
                                color: Theme.textSub
                                font.family: Theme.fontSans
                                font.pixelSize: 13
                            }
                        }

                        Repeater {
                            model: root.sessions
                            delegate: Rectangle {
                                id: sessRow
                                required property var modelData
                                Layout.fillWidth: true
                                height: 60
                                radius: 12
                                clip: true
                                color: Theme.cardBg
                                border.width: 1
                                border.color: sessRow.modelData.status === "waiting"
                                    ? Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.45)
                                    : Theme.borderSubtle

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.margins: 12
                                    spacing: 10

                                    Rectangle {
                                        Layout.preferredWidth: 34
                                        Layout.preferredHeight: 34
                                        Layout.alignment: Qt.AlignVCenter
                                        radius: 10
                                        color: Theme.surfaceRaised
                                        SvgIcon {
                                            anchors.centerIn: parent
                                            sourceName: "terminal"
                                            iconSize: 16
                                            color: sessRow.modelData.status === "waiting" ? Theme.warn : Theme.textSub
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        Layout.alignment: Qt.AlignVCenter
                                        spacing: 2
                                        Text {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            maximumLineCount: 1
                                            text: String(sessRow.modelData.lastUserInput || "").replace(/\s+/g, " ").trim() || root._shortCwd(sessRow.modelData.cwd)
                                            color: Theme.text
                                            font.family: Theme.fontSans
                                            font.pixelSize: 13
                                            font.weight: Font.Medium
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            maximumLineCount: 1
                                            text: String(sessRow.modelData.cwd || "")
                                            color: Theme.textMuted
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
                                            elide: Text.ElideMiddle
                                        }
                                    }

                                    Text {
                                        Layout.alignment: Qt.AlignVCenter
                                        Layout.leftMargin: 8
                                        text: String(sessRow.modelData.status || "idle").toUpperCase()
                                        color: sessRow.modelData.status === "waiting" ? Theme.warn : Theme.textSub
                                        font.family: Theme.fontMono
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                    }
                                }
                            }
                        }
                    }
                }

                // ==========================================================
                // TAB 4: SETTINGS
                // ==========================================================
                Flickable {
                    visible: opacity > 0.01
                    opacity: root.activeSection === "settings" ? 1.0 : 0.0
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    contentWidth: width
                    contentHeight: settingsCol.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true

                    Behavior on opacity {
                        enabled: !Theme.reduceMotion
                        NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
                    }

                    ColumnLayout {
                        id: settingsCol
                        width: parent.width
                        spacing: 14

                        UI.SectionLabel {
                            text: "ANTIGRAVITY INTEGRATION"
                        }

                        UI.SettingGroup {
                            UI.SettingRow {
                                showDivider: false
                                title: "Connect Antigravity Hooks"
                                subtitle: "Receive agent questions, plan updates, and session state automatically"
                                UI.Toggle {
                                    checked: root.hooksInstalled
                                    onToggled: function(val) {
                                        if (root.moduleService) root.moduleService.setHooksEnabled(val);
                                    }
                                }
                            }

                            UI.SettingRow {
                                title: "Auto-open Island on Question"
                                subtitle: "Expand Agent Helper immediately when Antigravity asks a question"
                                UI.Toggle {
                                    checked: Boolean(root.moduleService && root.moduleService.autoOpenOnQuestion)
                                    onToggled: function(val) {
                                        if (root.moduleService) root.moduleService.setAutoOpenOnQuestion(val);
                                    }
                                }
                            }

                            UI.SettingRow {
                                title: "Sync Theme to Antigravity"
                                subtitle: {
                                    const ts = (root.moduleService && root.moduleService.themeSync) ? root.moduleService.themeSync : null;
                                    if (!root.moduleService || !root.moduleService.themeSyncEnabled) return "Auto-sync paused";
                                    if (ts && ts.error) return String(ts.error);
                                    if (ts && ts.accent) return "Paithosh Sync · " + String(ts.mode || "dark") + " · " + String(ts.accent);
                                    return "Keep Antigravity palette aligned with Paithosh";
                                }
                                RowLayout {
                                    spacing: 8
                                    UI.Button {
                                        text: "Sync Now"
                                        variant: "secondary"
                                        fixedHeight: 30
                                        onClicked: {
                                            if (root.moduleService) root.moduleService.syncThemeNow();
                                        }
                                    }
                                    UI.Toggle {
                                        checked: Boolean(root.moduleService && root.moduleService.themeSyncEnabled)
                                        onToggled: function(val) {
                                            if (root.moduleService) root.moduleService.setThemeSyncEnabled(val);
                                        }
                                    }
                                }
                            }
                        }

                        UI.AdvancedSection {
                            title: "Diagnostics"
                            expanded: false

                            UI.SettingRow {
                                showDivider: false
                                title: "Bridge Service"
                                subtitle: root.daemonConnected ? "Connected" : "Offline"
                                UI.Button {
                                    text: "Refresh"
                                    variant: "secondary"
                                    onClicked: {
                                        if (root.moduleService) root.moduleService.refreshState();
                                    }
                                }
                            }

                            UI.SettingRow {
                                title: "Socket Path"
                                subtitle: root.moduleService ? (root.moduleService.socketPath || "Unavailable") : ""
                            }
                        }
                    }
                }
            }
        }
    }
}
