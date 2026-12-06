import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import qs
import qs.components
import qs.components.common

FocusScope {
    id: root

    required property var shellState
    required property var api
    required property var moduleService
    property string moduleDir: ""

    readonly property var chess: root.moduleService
    readonly property string filesStr: "abcdefgh"
    readonly property string ranksStr: "87654321"
    readonly property bool isDetached: !!(root.shellState && root.shellState.detachedApp === "chess")
    readonly property bool isIslandTop: !!(root.shellState && root.shellState.islandApp === "chess" && root.shellState.barPosition !== "bottom")
    readonly property bool isIslandBottom: !!(root.shellState && root.shellState.islandApp === "chess" && root.shellState.barPosition === "bottom")

    implicitWidth: 920
    implicitHeight: 626
    focus: true

    property string selectedSq: ""
    property bool showHint: false
    property bool showExplain: true
    property string hoverExplainKind: ""
    property string hoverExplainText: ""
    property int expandedScenarioRank: -1
    property bool savedFlash: false
    property bool sidebarCollapsed: true

    Timer {
        id: sidebarCollapseDelay
        interval: 120
        repeat: false
        onTriggered: {
            if (!sidebarHover.hovered) root.sidebarCollapsed = true;
        }
    }

    Connections {
        target: chess
        function onDeepDataChanged() { root.expandedScenarioRank = -1; }
    }

    // Right-click arrows & circles
    property var userArrows: []   // [{ from: "e2", to: "e4" }]
    property var userCircles: []  // ["e4"]
    property string rDragFrom: ""
    property string rDragTo: ""

    // Left-click drag-and-drop state
    property string lDragFrom: ""
    property string lDragPiece: ""
    property real lDragStartX: 0
    property real lDragStartY: 0
    property real lDragX: 0
    property real lDragY: 0
    property bool isDraggingPiece: false
    property bool _justDraggedMove: false

    // Piece slide animation state
    property string animFromSq: ""
    property string animToSq: ""
    property string animPieceCode: ""
    property bool animActive: false

    // Root-hoisted Pawn Promotion Modal state
    property bool promoModalOpen: false
    property string promoFromSq: ""
    property string promoToSq: ""

    function tierColor(t) {
        if (t === "Force") return Theme.info;
        if (t === "Best" || t === "Good") return Theme.ok;
        if (t === "Mistake") return Theme.warn;
        if (t === "Blunder") return Theme.dangerText;
        return Theme.textSub;
    }

    function sqToVisualRC(sq) {
        if (!sq || sq.length < 2) return null;
        const c = filesStr.indexOf(sq.charAt(0));
        const r = ranksStr.indexOf(sq.charAt(1));
        if (c < 0 || r < 0) return null;
        return {
            vr: chess.boardFlipped ? (7 - r) : r,
            vc: chess.boardFlipped ? (7 - c) : c
        };
    }

    function sqAtBoardPos(mx, my, sqSize) {
        if (sqSize <= 0) return "";
        const vc = Math.floor(mx / sqSize);
        const vr = Math.floor(my / sqSize);
        if (vc < 0 || vc > 7 || vr < 0 || vr > 7) return "";
        const r = chess.boardFlipped ? (7 - vr) : vr;
        const c = chess.boardFlipped ? (7 - vc) : vc;
        return sqNameAt(r, c);
    }

    function pieceAtSq(sq) {
        if (!sq || sq.length < 2 || !chess.board || chess.board.length !== 64) return "";
        const c = filesStr.indexOf(sq.charAt(0));
        const r = ranksStr.indexOf(sq.charAt(1));
        if (c < 0 || r < 0) return "";
        return chess.board[r * 8 + c] || "";
    }

    Connections {
        target: chess
        function onLastMoveChanged() {
            if (!chess.lastMove || chess.lastMove.length < 4) return;
            if (root._justDraggedMove) {
                root._justDraggedMove = false;
                return;
            }
            const fr = chess.lastMove.slice(0, 2);
            const to = chess.lastMove.slice(2, 4);
            const pc = root.pieceAtSq(to);
            if (pc) {
                root.animFromSq = fr;
                root.animToSq = to;
                root.animPieceCode = pc;
                root.animActive = true;
                slideAnim.restart();
            }
        }
    }

    readonly property var activeTargets: {
        if (!root.selectedSq || !chess.legalMoves) return [];
        return chess.legalMoves[root.selectedSq] || [];
    }

    function sqNameAt(r, c) {
        return filesStr.charAt(c) + ranksStr.charAt(r);
    }

    function pieceAsset(code) {
        if (!code || !root.moduleDir) return "";
        const col = (code === code.toUpperCase()) ? "w" : "b";
        return root.moduleDir + "/assets/pieces/" + col + code.toUpperCase() + ".svg";
    }

    function isOwnPiece(code) {
        if (!code) return false;
        const col = (code === code.toUpperCase()) ? "w" : "b";
        return col === chess.turn;
    }

    function canSelectSq(sq, code) {
        if (chess.gameOver !== "" || chess.busy) return false;
        if (chess.playMode === "ai" && chess.turn !== chess.playerColor) return false;
        return isOwnPiece(code) && (chess.legalMoves[sq] && chess.legalMoves[sq].length > 0);
    }

    function isTargetSq(sq) {
        for (let i = 0; i < activeTargets.length; i++) {
            if (activeTargets[i].slice(0, 2) === sq) return true;
        }
        return false;
    }

    function handleSquareClick(sq, code) {
        if (root.promoModalOpen) return;

        if (root.selectedSq && isTargetSq(sq)) {
            const hasPromo = activeTargets.indexOf(sq + "q") >= 0;
            if (hasPromo) {
                root.promoFromSq = root.selectedSq;
                root.promoToSq = sq;
                root.promoModalOpen = true;
                return;
            }
            const fromSq = root.selectedSq;
            root.selectedSq = "";
            root.showHint = false;
            chess.makeMove(fromSq, sq, "");
            return;
        }

        if (sq === root.selectedSq) {
            root.selectedSq = "";
            return;
        }

        if (canSelectSq(sq, code)) {
            root.selectedSq = sq;
        } else {
            root.selectedSq = "";
        }
    }

    function activePresetId() {
        if (chess.playMode === "analysis") return "analysis";
        if (chess.skillLevel <= 5) return "casual";
        if (chess.skillLevel <= 13) return "club";
        return "master";
    }

    function activeDeepPresetId() {
        if (chess.deepHorizonPly <= 20) return "tactical";
        if (chess.deepHorizonPly <= 40) return "grandmaster";
        if (chess.deepHorizonPly >= 50) return "fullgame";
        return "";
    }

    Keys.onEscapePressed: event => {
        if (root.promoModalOpen) {
            root.promoModalOpen = false;
            event.accepted = true;
        } else if (root.selectedSq !== "") {
            root.selectedSq = "";
            event.accepted = true;
        }
    }

    Keys.onLeftPressed: event => {
        if (chess.activeSection === "play" && !root.promoModalOpen && chess.history.length > 0 && chess.viewPly > 0) {
            root.selectedSq = "";
            chess.jumpToPly(chess.viewPly - 1);
            event.accepted = true;
        }
    }

    Keys.onRightPressed: event => {
        if (chess.activeSection === "play" && !root.promoModalOpen && chess.history.length > 0 && chess.viewPly < chess.history.length) {
            root.selectedSq = "";
            chess.jumpToPly(chess.viewPly + 1);
            event.accepted = true;
        }
    }

    Keys.onPressed: event => {
        if (chess.activeSection !== "play" || root.promoModalOpen || chess.history.length === 0) return;
        if (event.key === Qt.Key_Home && chess.viewPly > 0) {
            root.selectedSq = "";
            chess.jumpToPly(0);
            event.accepted = true;
        } else if (event.key === Qt.Key_End && chess.viewPly < chess.history.length) {
            root.selectedSq = "";
            chess.jumpToPly(chess.history.length);
            event.accepted = true;
        }
    }

    Timer {
        id: savedFlashTimer
        interval: 1600
        onTriggered: root.savedFlash = false
    }

    // ─── Settings-Unified Inline Primitives ──────────────────────────────────
    component SectionLabel: Text {
        Layout.fillWidth: true
        Layout.topMargin: 4
        font.family: Theme.fontSans
        font.pixelSize: 11
        font.weight: Font.DemiBold
        color: Theme.textMuted
        elide: Text.ElideRight
    }

    component SettingGroup: Rectangle {
        default property alias rows: groupCol.data
        Layout.fillWidth: true
        implicitHeight: groupCol.implicitHeight
        radius: 12
        color: Theme.cardBg
        border.width: 1
        border.color: Theme.borderSubtle
        clip: true
        Behavior on implicitHeight { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

        ColumnLayout {
            id: groupCol
            width: parent.width
            spacing: 0
        }
    }

    component SettingRow: Item {
        id: sRow
        property string iconName: ""
        property color iconColor: Theme.textSub
        property string title: ""
        property string subtitle: ""
        property bool showDivider: true
        default property alias control: ctrlSlot.data

        Layout.fillWidth: true
        implicitHeight: Math.max(54, rowLayout.implicitHeight + 20)
        clip: true

        Rectangle {
            visible: sRow.showDivider
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: 1
            color: Theme.borderSubtle
        }

        RowLayout {
            id: rowLayout
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            anchors.topMargin: 10
            anchors.bottomMargin: 10
            spacing: 12

            Rectangle {
                visible: sRow.iconName !== ""
                width: 30; height: 30; radius: 8
                color: Theme.surfaceRaised
                border.width: 1; border.color: Theme.borderSubtle
                SvgIcon {
                    anchors.centerIn: parent
                    sourceName: sRow.iconName
                    iconSize: 15
                    color: sRow.iconColor
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 2
                Text {
                    Layout.fillWidth: true
                    text: sRow.title
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: 13
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                }
                Text {
                    visible: sRow.subtitle !== ""
                    Layout.fillWidth: true
                    text: sRow.subtitle
                    color: Theme.textSub
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    elide: Text.ElideRight
                }
            }

            RowLayout {
                id: ctrlSlot
                spacing: 6
            }
        }
    }

    component PresetCard: Rectangle {
        id: pCard
        property string title: ""
        property string subtitle: ""
        property string badge: ""
        property string iconName: ""
        property bool active: false
        signal triggered()

        Layout.fillWidth: true
        implicitHeight: 74
        radius: 11
        clip: true
        color: active ? Theme.cardHover : (pMouse.containsMouse ? Theme.cardHover : Theme.cardBg)
        border.width: active ? 2 : 1
        border.color: active ? Theme.accent : (pMouse.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45) : Theme.borderSubtle)
        scale: pMouse.pressed ? 0.98 : 1.0
        Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
        Behavior on border.color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 11
            spacing: 4
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                SvgIcon {
                    visible: pCard.iconName !== ""
                    sourceName: pCard.iconName
                    iconSize: 15
                    color: pCard.active ? Theme.accent : Theme.textSub
                }
                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: pCard.title
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Rectangle {
                    visible: pCard.active || pCard.badge !== ""
                    implicitWidth: badgeLbl.implicitWidth + 10
                    height: 18
                    radius: 9
                    clip: true
                    color: pCard.active ? Theme.accent : Theme.pillBg
                    ThemeGradientFill {
                        anchors.fill: parent
                        enabled: pCard.active && Theme.accentGradientEnabled
                        color1: Theme.accent
                        colorMid: Theme.accentMid
                        color2: Theme.accent2
                        cornerRadius: 9
                    }
                    Text {
                        id: badgeLbl
                        anchors.centerIn: parent
                        text: pCard.active ? "Active" : pCard.badge
                        color: pCard.active ? Theme.accentFg : Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: 10
                        font.weight: Font.DemiBold
                    }
                }
            }
            Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: pCard.subtitle
                color: Theme.textSub
                font.family: Theme.fontSans
                font.pixelSize: 11
                elide: Text.ElideRight
            }
        }

        MouseArea {
            id: pMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: pCard.triggered()
        }
    }

    component AdvancedSection: Rectangle {
        id: advRoot
        property bool expanded: false
        property string title: "Advanced Engine Tuning"
        property string subtitle: "Fine-tune raw skill level and search duration"
        default property alias content: advCol.data

        Layout.fillWidth: true
        implicitHeight: advHeader.height + (expanded ? advBody.implicitHeight : 0)
        radius: 12
        color: Theme.cardBg
        border.width: 1
        border.color: advMouse.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.40) : Theme.borderSubtle
        scale: advMouse.pressed ? 0.99 : 1.0
        clip: true
        Behavior on implicitHeight { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Behavior on border.color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

        Rectangle {
            id: advHeader
            width: parent.width
            height: 50
            color: advMouse.containsMouse ? Theme.cardHover : "transparent"
            Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 14
                anchors.rightMargin: 14
                spacing: 10
                SvgIcon {
                    sourceName: "settings"
                    iconSize: 15
                    color: advMouse.containsMouse ? Theme.text : Theme.textMuted
                    Behavior on color { ColorAnimation { duration: 140 } }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 1
                    Text { Layout.fillWidth: true; text: advRoot.title; color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.DemiBold; elide: Text.ElideRight }
                    Text { Layout.fillWidth: true; text: advRoot.subtitle; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 11; elide: Text.ElideRight }
                }
                Rectangle {
                    implicitWidth: advToggleRow.implicitWidth + 14
                    height: 24
                    radius: 12
                    color: advMouse.containsMouse ? Theme.surfaceRaised : Theme.pillBg
                    border.width: 1
                    border.color: advMouse.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.35) : Theme.borderSubtle
                    Behavior on color { ColorAnimation { duration: 140 } }
                    Behavior on border.color { ColorAnimation { duration: 140 } }
                    RowLayout {
                        id: advToggleRow
                        anchors.centerIn: parent
                        spacing: 4
                        Text {
                            text: advRoot.expanded ? "Hide" : "Show"
                            color: advMouse.containsMouse ? Theme.text : Theme.textSub
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            font.weight: Font.Medium
                        }
                        SvgIcon {
                            sourceName: "chevron-right"
                            iconSize: 11
                            color: advMouse.containsMouse ? Theme.text : Theme.textSub
                            rotation: advRoot.expanded ? 90 : 0
                            Behavior on rotation { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                        }
                    }
                }
            }

            MouseArea {
                id: advMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: advRoot.expanded = !advRoot.expanded
            }
        }

        Item {
            id: advBody
            y: advHeader.height
            width: parent.width
            implicitHeight: advCol.implicitHeight
            visible: advRoot.expanded
            Rectangle { width: parent.width; height: 1; color: Theme.borderSubtle }
            ColumnLayout {
                id: advCol
                width: parent.width
                spacing: 0
            }
        }
    }

    component CtrlSwitch: Rectangle {
        id: sw
        property bool checked: false
        signal toggled(bool nextVal)

        width: 38
        height: 22
        radius: 11
        clip: true
        color: checked ? Theme.accent : (swMouse.containsMouse ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.22) : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.14))
        border.width: 1
        border.color: checked ? Theme.accent : (swMouse.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45) : Theme.borderSubtle)
        scale: swMouse.pressed ? 0.94 : 1.0
        Behavior on color { ColorAnimation { duration: 150 } }
        Behavior on border.color { ColorAnimation { duration: 150 } }
        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

        ThemeGradientFill {
            anchors.fill: parent
            anchors.margins: 1
            enabled: sw.checked && Theme.accentGradientEnabled
            color1: Theme.accent
            colorMid: Theme.accentMid
            color2: Theme.accent2
            cornerRadius: 10
        }

        Rectangle {
            width: 16; height: 16; radius: 8
            y: 3
            x: sw.checked ? 19 : 3
            color: sw.checked ? Theme.accentFg : Theme.text
            Behavior on x { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
        }

        MouseArea {
            id: swMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: sw.toggled(!sw.checked)
        }
    }

    component CtrlSlider: RowLayout {
        id: cSlider
        property real from: 0
        property real to: 20
        property real value: 10
        property real stepSize: 1
        property string unit: ""
        property int sliderWidth: 136
        signal moved(real newVal)

        spacing: 10
        Slider {
            id: sl
            Layout.preferredWidth: cSlider.sliderWidth
            implicitHeight: 22
            padding: 0
            from: cSlider.from
            to: cSlider.to
            value: cSlider.value
            stepSize: cSlider.stepSize
            onMoved: cSlider.moved(Math.round(value))

            HoverHandler { cursorShape: Qt.PointingHandCursor }

            background: Rectangle {
                x: sl.leftPadding
                y: sl.topPadding + sl.availableHeight / 2 - height / 2
                width: sl.availableWidth
                height: 6
                radius: 3
                color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.14)
                clip: true

                Rectangle {
                    width: Math.max(0, Math.min(parent.width, sl.visualPosition * parent.width))
                    height: parent.height
                    radius: 3
                    color: Theme.accent
                    ThemeGradientFill {
                        anchors.fill: parent
                        enabled: Theme.accentGradientEnabled
                        color1: Theme.accent
                        colorMid: Theme.accentMid
                        color2: Theme.accent2
                        cornerRadius: 3
                    }
                }
            }

            handle: Rectangle {
                x: sl.leftPadding + sl.visualPosition * (sl.availableWidth - width)
                y: sl.topPadding + sl.availableHeight / 2 - height / 2
                width: 14; height: 14; radius: 7
                color: Theme.text
                border.width: 1
                border.color: Theme.pillBg
                scale: sl.pressed ? 1.15 : 1.0
                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
            }
        }

        Text {
            Layout.preferredWidth: 54
            horizontalAlignment: Text.AlignRight
            text: Math.round(sl.value) + cSlider.unit
            color: Theme.textSub
            font.family: Theme.fontMono
            font.pixelSize: 11
        }
    }

    component CtrlBtn: Rectangle {
        id: cBtn
        property string text: ""
        property string iconName: ""
        property bool ghost: true
        property bool active: false
        property bool danger: false
        property bool fillWidth: false
        signal clicked()

        readonly property bool isSolid: !ghost || active

        Layout.fillWidth: fillWidth
        height: 30
        implicitWidth: Math.max(30, btnRow.implicitWidth + (cBtn.text !== "" ? 20 : 12))
        radius: 8
        clip: true
        color: danger
            ? (ghost && !active
                ? (bMouse.containsMouse && cBtn.enabled ? Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.20) : Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.10))
                : Theme.danger)
            : (isSolid ? Theme.accent : (bMouse.containsMouse && cBtn.enabled ? Theme.cardHover : Theme.surfaceRaised))
        border.width: 1
        border.color: danger
            ? (ghost && !active ? Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, (bMouse.containsMouse && cBtn.enabled) ? 0.70 : 0.40) : Theme.danger)
            : (isSolid ? Theme.accent : (bMouse.containsMouse && cBtn.enabled ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45) : Theme.borderSubtle))
        opacity: !cBtn.enabled ? 0.42 : (bMouse.containsMouse && isSolid ? 0.90 : 1.0)
        scale: (bMouse.pressed && cBtn.enabled) ? 0.96 : 1.0

        Behavior on color { ColorAnimation { duration: 130; easing.type: Easing.OutCubic } }
        Behavior on border.color { ColorAnimation { duration: 130; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

        ThemeGradientFill {
            anchors.fill: parent
            anchors.margins: 1
            enabled: cBtn.isSolid && !cBtn.danger && Theme.accentGradientEnabled
            color1: Theme.accent
            colorMid: Theme.accentMid
            color2: Theme.accent2
            cornerRadius: 7
        }

        RowLayout {
            id: btnRow
            anchors.centerIn: parent
            spacing: 6
            SvgIcon {
                visible: cBtn.iconName !== ""
                sourceName: cBtn.iconName
                iconSize: 13
                color: cBtn.danger ? (cBtn.isSolid ? Theme.accentFg : Theme.dangerText) : (cBtn.isSolid ? Theme.accentFg : Theme.text)
            }
            Text {
                visible: cBtn.text !== ""
                text: cBtn.text
                color: cBtn.danger ? (cBtn.isSolid ? Theme.accentFg : Theme.dangerText) : (cBtn.isSolid ? Theme.accentFg : Theme.text)
                font.family: Theme.fontSans
                font.pixelSize: 12
                font.weight: Font.Medium
                elide: Text.ElideRight
            }
        }

        MouseArea {
            id: bMouse
            anchors.fill: parent
            enabled: cBtn.enabled
            hoverEnabled: cBtn.enabled
            cursorShape: cBtn.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: cBtn.clicked()
        }
    }

    component MiniBoardThumb: Rectangle {
        id: miniRoot
        property var boardArray: []
        property var arrows: []
        property bool flipped: false
        readonly property real sqSize: width / 8.0

        width: 112
        height: 112
        radius: 8
        clip: true
        color: Theme.surfaceRaised
        border.width: 1
        border.color: Theme.borderSubtle

        Grid {
            anchors.fill: parent
            columns: 8
            rows: 8

            Repeater {
                model: 64
                delegate: Rectangle {
                    required property int index
                    readonly property int vr: Math.floor(index / 8)
                    readonly property int vc: index % 8
                    readonly property int br: miniRoot.flipped ? (7 - vr) : vr
                    readonly property int bc: miniRoot.flipped ? (7 - vc) : vc
                    readonly property string pCode: (miniRoot.boardArray && miniRoot.boardArray.length === 64) ? (miniRoot.boardArray[br * 8 + bc] || "") : ""
                    readonly property bool isLight: ((br + bc) % 2) === 0

                    width: miniRoot.sqSize
                    height: miniRoot.sqSize
                    color: isLight ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.20) : Theme.surfaceRaised

                    Image {
                        anchors.centerIn: parent
                        width: Math.max(8, miniRoot.sqSize * 0.84)
                        height: width
                        visible: pCode !== ""
                        source: root.pieceAsset(pCode)
                        sourceSize: Qt.size(width * 2, height * 2)
                        smooth: true
                    }
                }
            }
        }

        Canvas {
            id: miniCanvas
            anchors.fill: parent
            z: 5
            property var _d1: miniRoot.arrows
            property bool _d2: miniRoot.flipped
            on_D1Changed: requestPaint()
            on_D2Changed: requestPaint()
            onWidthChanged: requestPaint()

            onPaint: {
                const ctx = getContext("2d");
                ctx.clearRect(0, 0, width, height);
                const arr = miniRoot.arrows || [];
                const s = miniRoot.sqSize;
                if (s <= 0) return;

                for (let i = 0; i < arr.length; i++) {
                    const a = arr[i];
                    if (!a || !a.from || !a.to) continue;
                    const fc = "abcdefgh".indexOf(a.from[0]);
                    const fr = "87654321".indexOf(a.from[1]);
                    const tc = "abcdefgh".indexOf(a.to[0]);
                    const tr = "87654321".indexOf(a.to[1]);
                    if (fc < 0 || fr < 0 || tc < 0 || tr < 0) continue;
                    const x1 = ((miniRoot.flipped ? 7 - fc : fc) + 0.5) * s;
                    const y1 = ((miniRoot.flipped ? 7 - fr : fr) + 0.5) * s;
                    const x2 = ((miniRoot.flipped ? 7 - tc : tc) + 0.5) * s;
                    const y2 = ((miniRoot.flipped ? 7 - tr : tr) + 0.5) * s;
                    const dx = x2 - x1;
                    const dy = y2 - y1;
                    const dist = Math.sqrt(dx * dx + dy * dy);
                    if (dist < 2) continue;
                    const ux = dx / dist, uy = dy / dist;
                    const px = -uy, py = ux;
                    const lw = a.kind === "move" ? 2.8 : 2.2;
                    const hw = lw * 0.45;
                    const hl = Math.min(dist * 0.5, 6.2);
                    const hhw = Math.max(hw * 2.1, hl * 0.58);
                    const bx = x2 - ux * hl, by = y2 - uy * hl;

                    let col = Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.88);
                    if (a.kind === "attack") col = Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.88);
                    else if (a.kind === "defend") col = Qt.rgba(Theme.ok.r, Theme.ok.g, Theme.ok.b, 0.88);
                    else if (a.kind === "threat") col = Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.88);

                    ctx.save();
                    ctx.beginPath();
                    ctx.moveTo(x1 + px * hw, y1 + py * hw);
                    ctx.lineTo(bx + px * hw, by + py * hw);
                    ctx.lineTo(bx + px * hhw, by + py * hhw);
                    ctx.lineTo(x2, y2);
                    ctx.lineTo(bx - px * hhw, by - py * hhw);
                    ctx.lineTo(bx - px * hw, by - py * hw);
                    ctx.lineTo(x1 - px * hw, y1 - py * hw);
                    ctx.closePath();
                    ctx.fillStyle = col;
                    ctx.fill();
                    ctx.restore();
                }
            }
        }
    }

    // ─── Main Two-Pane Shell (Unified with SettingsView) ─────────────────────
    RowLayout {
        anchors.fill: parent
        spacing: 0

        // Left Sidebar (Collapsible Nested Rail: 58px icon rail <-> 212px expanded)
        Rectangle {
            id: leftSidebar
            Layout.preferredWidth: root.sidebarCollapsed ? 58 : 212
            Layout.fillHeight: true
            color: Theme.pillBg
            bottomLeftRadius: root.isDetached ? 13 : (root.isIslandTop ? 17 : 0)
            topLeftRadius: root.isIslandBottom ? 17 : 0
            clip: true

            Behavior on Layout.preferredWidth {
                NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic }
            }

            HoverHandler {
                id: sidebarHover
                onHoveredChanged: {
                    if (hovered) {
                        sidebarCollapseDelay.stop();
                        root.sidebarCollapsed = false;
                    } else {
                        sidebarCollapseDelay.restart();
                    }
                }
            }

            ThemeGradientFill {
                anchors.fill: parent
                enabled: Theme.shellGradientEnabled
                color1: Theme.pillBg
                colorMid: Theme.pillBgMid
                color2: Theme.pillBg2
                cornerRadius: 0
            }

            Rectangle {
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: 1
                color: Theme.borderSubtle
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.leftMargin: root.sidebarCollapsed ? 10 : 12
                anchors.rightMargin: root.sidebarCollapsed ? 10 : 12
                anchors.topMargin: 12
                anchors.bottomMargin: 12
                spacing: 10

                Behavior on anchors.leftMargin { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                Behavior on anchors.rightMargin { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }

                // Settings-style Identity Header (click logo to toggle sidebar)
                RowLayout {
                    Layout.fillWidth: true
                    spacing: root.sidebarCollapsed ? 0 : 10

                    Rectangle {
                        id: logoBtn
                        Layout.preferredWidth: 34
                        Layout.preferredHeight: 34
                        Layout.alignment: Qt.AlignHCenter | Qt.AlignVCenter
                        radius: 17
                        color: Theme.accent
                        scale: logoMouse.pressed ? 0.92 : (logoMouse.containsMouse ? 1.04 : 1.0)
                        Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                        ThemeGradientFill {
                            anchors.fill: parent
                            enabled: Theme.accentGradientEnabled
                            color1: Theme.accent
                            colorMid: Theme.accentMid
                            color2: Theme.accent2
                            cornerRadius: 17
                        }
                        SvgIcon {
                            anchors.centerIn: parent
                            sourceName: "chess"
                            iconSize: 17
                            color: Theme.accentFg
                        }
                        MouseArea {
                            id: logoMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.sidebarCollapsed = !root.sidebarCollapsed
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 1
                        opacity: root.sidebarCollapsed ? 0.0 : 1.0
                        visible: opacity > 0.01
                        Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: "Chess"
                            font.family: Theme.fontSans
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            color: Theme.text
                            elide: Text.ElideRight
                        }
                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: (chess.playMode === "ai" ? "vs Engine" : (chess.playMode === "local" ? "Local 2P" : "Analysis")) + " • " + chess.history.length + " ply"
                            font.family: Theme.fontMono
                            font.pixelSize: 10
                            color: Theme.textSub
                            elide: Text.ElideRight
                        }
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: Theme.borderSubtle }

                // Navigation List (nested icon rail <-> full nav rows)
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Repeater {
                        model: [
                            { id: "play", label: "Board", icon: "grid" },
                            { id: "deep", label: "Deep Analyze", icon: "flask" },
                            { id: "openings", label: "Openings", icon: "sparkles" },
                            { id: "saved", label: "Saved States", icon: "archive" },
                            { id: "engine", label: "Engine", icon: "sliders" }
                        ]

                        delegate: Rectangle {
                            id: navItem
                            required property var modelData
                            readonly property bool isActive: chess.activeSection === modelData.id

                            Layout.fillWidth: true
                            height: 36
                            radius: 8
                            clip: true
                            color: isActive ? Theme.cardBg : (navMouse.containsMouse ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.05) : "transparent")
                            scale: navMouse.pressed ? 0.95 : 1.0

                            Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                            Rectangle {
                                anchors.left: parent.left
                                anchors.leftMargin: 3
                                anchors.verticalCenter: parent.verticalCenter
                                width: 3
                                height: navItem.isActive ? 15 : 0
                                radius: 2
                                color: Theme.accent
                                opacity: navItem.isActive ? 1.0 : 0.0
                                Behavior on height { NumberAnimation { duration: 180; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }
                                Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: root.sidebarCollapsed ? 0 : 12
                                anchors.rightMargin: root.sidebarCollapsed ? 0 : 10
                                spacing: root.sidebarCollapsed ? 0 : 10

                                Item {
                                    Layout.alignment: Qt.AlignVCenter
                                    Layout.fillWidth: root.sidebarCollapsed
                                    implicitWidth: 15
                                    implicitHeight: 15

                                    SvgIcon {
                                        anchors.centerIn: parent
                                        sourceName: navItem.modelData.icon
                                        iconSize: 15
                                        color: navItem.isActive ? Theme.accent : Theme.textSub
                                        Behavior on color { ColorAnimation { duration: 140 } }
                                    }
                                }
                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: navItem.modelData.label
                                    color: navItem.isActive ? Theme.text : Theme.textSub
                                    font.family: Theme.fontSans
                                    font.pixelSize: 13
                                    font.weight: navItem.isActive ? Font.DemiBold : Font.Medium
                                    elide: Text.ElideRight
                                    opacity: root.sidebarCollapsed ? 0.0 : 1.0
                                    visible: opacity > 0.01
                                    Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                }
                                Rectangle {
                                    readonly property bool shouldShow: !root.sidebarCollapsed && navItem.modelData.id === "saved" && chess.savedSlots.length > 0
                                    opacity: shouldShow ? 1.0 : 0.0
                                    visible: opacity > 0.01
                                    Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                    implicitWidth: cntLbl.implicitWidth + 10
                                    height: 18
                                    radius: 9
                                    color: Theme.surfaceRaised
                                    border.width: 1
                                    border.color: Theme.borderSubtle
                                    Text {
                                        id: cntLbl
                                        anchors.centerIn: parent
                                        text: chess.savedSlots.length
                                        color: Theme.textSub
                                        font.family: Theme.fontMono
                                        font.pixelSize: 10
                                    }
                                }
                            }

                            MouseArea {
                                id: navMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: chess.activeSection = navItem.modelData.id
                            }
                        }
                    }
                }

                Item { Layout.fillHeight: true }

                // Monochrome Engine Readiness Footer (zero green dots, zero CLI jargon)
                Rectangle {
                    Layout.fillWidth: true
                    height: 36
                    radius: 8
                    clip: true
                    color: Theme.surfaceRaised
                    border.width: 1
                    border.color: chess.hasStockfish ? Theme.borderSubtle : Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.40)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: root.sidebarCollapsed ? 0 : 10
                        anchors.rightMargin: root.sidebarCollapsed ? 0 : 10
                        spacing: root.sidebarCollapsed ? 0 : 8

                        Item {
                            Layout.alignment: Qt.AlignVCenter
                            Layout.fillWidth: root.sidebarCollapsed
                            implicitWidth: 14
                            implicitHeight: 14

                            SvgIcon {
                                anchors.centerIn: parent
                                sourceName: chess.hasStockfish ? "cpu" : "alert-triangle"
                                iconSize: 14
                                color: chess.hasStockfish ? Theme.textSub : Theme.warn
                            }
                        }
                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: chess.hasStockfish ? "Analysis engine ready" : "Local board only"
                            color: chess.hasStockfish ? Theme.textSub : Theme.warn
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            elide: Text.ElideRight
                            opacity: root.sidebarCollapsed ? 0.0 : 1.0
                            visible: opacity > 0.01
                            Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                        }
                    }
                }
            }
        }

        // Right Workspace (Theme.surfaceBg + concentric Island/Detached corners)
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: Theme.surfaceBg
            bottomRightRadius: root.isDetached ? 13 : (root.isIslandTop ? 17 : 0)
            topRightRadius: root.isIslandBottom ? 17 : 0
            clip: true

            ThemeGradientFill {
                anchors.fill: parent
                enabled: Theme.surfaceGradientEnabled
                color1: Theme.surfaceBg
                colorMid: Theme.surfaceBgMid
                color2: Theme.surfaceBg2
                cornerRadius: 0
            }

            // ═══ PAGE 1: BOARD ═══════════════════════════════════════════════
            RowLayout {
                anchors.fill: parent
                anchors.margins: 10
                spacing: 10
                visible: chess.activeSection === "play"
                opacity: visible ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                // Vertical Evaluation Gauge
                ColumnLayout {
                    Layout.fillHeight: true
                    Layout.preferredWidth: 24
                    spacing: 4

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: chess.evalData.evalLabel || "0.0"
                        color: Theme.textSub
                        font.family: Theme.fontMono
                        font.pixelSize: 10
                        font.weight: Font.DemiBold
                    }

                    Rectangle {
                        Layout.fillHeight: true
                        Layout.preferredWidth: 12
                        Layout.alignment: Qt.AlignHCenter
                        radius: 6
                        clip: true
                        color: Theme.surfaceRaised
                        border.width: 1
                        border.color: Theme.borderSubtle

                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: chess.boardFlipped ? undefined : parent.bottom
                            anchors.top: chess.boardFlipped ? parent.top : undefined
                            height: Math.max(0, Math.min(parent.height, parent.height * ((chess.evalData.winPct !== undefined ? chess.evalData.winPct : 50.0) / 100.0)))
                            color: Theme.text
                            opacity: 0.90
                            Behavior on height { NumberAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }
                        }

                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            height: 1
                            color: Theme.accent
                            opacity: 0.50
                        }
                    }
                }

                // Responsive 8x8 Simulated Chessboard
                Item {
                    id: boardWrap
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumWidth: 240

                    readonly property int sqSize: Math.floor(Math.min(width, height) / 8)

                    Rectangle {
                        id: boardFrame
                        anchors.centerIn: parent
                        width: boardWrap.sqSize * 8
                        height: boardWrap.sqSize * 8
                        radius: 12
                        clip: true
                        color: Theme.surfaceRaised
                        border.width: 1
                        border.color: Theme.borderSubtle

                        Grid {
                            anchors.fill: parent
                            columns: 8
                            rows: 8

                            Repeater {
                                model: 64
                                delegate: Rectangle {
                                    id: sqTile
                                    required property int index

                                    readonly property int visRow: Math.floor(index / 8)
                                    readonly property int visCol: index % 8
                                    readonly property int boardRow: chess.boardFlipped ? (7 - visRow) : visRow
                                    readonly property int boardCol: chess.boardFlipped ? (7 - visCol) : visCol
                                    readonly property int boardIdx: boardRow * 8 + boardCol
                                    readonly property string sqName: root.sqNameAt(boardRow, boardCol)
                                    readonly property string pieceCode: (chess.board && chess.board.length === 64) ? (chess.board[boardIdx] || "") : ""

                                    readonly property bool isLight: ((boardRow + boardCol) % 2) === 0
                                    readonly property bool isSelected: root.selectedSq === sqName
                                    readonly property bool isLastMove: chess.lastMove && (chess.lastMove.slice(0, 2) === sqName || chess.lastMove.slice(2, 4) === sqName)
                                    readonly property bool isBestHint: root.showHint && chess.evalData.bestMove && (chess.evalData.bestMove.slice(0, 2) === sqName || chess.evalData.bestMove.slice(2, 4) === sqName)
                                    readonly property bool isCheckSq: chess.inCheck && chess.kingSq === sqName
                                    readonly property bool isLegalTarget: root.isTargetSq(sqName)

                                    width: boardWrap.sqSize
                                    height: boardWrap.sqSize
                                    clip: true
                                    color: isLight ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.20) : Theme.surfaceRaised

                                    Rectangle {
                                        anchors.fill: parent
                                        color: {
                                            if (sqTile.isCheckSq) return Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.44);
                                            if (sqTile.isSelected) return Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.32);
                                            if (sqTile.isLastMove) return Qt.rgba(Theme.info.r, Theme.info.g, Theme.info.b, 0.24);
                                            if (sqTile.isBestHint) return Qt.rgba(Theme.ok.r, Theme.ok.g, Theme.ok.b, 0.22);
                                            return "transparent";
                                        }
                                        border.width: sqTile.isLastMove ? 1 : 0
                                        border.color: sqTile.isLastMove ? Qt.rgba(Theme.info.r, Theme.info.g, Theme.info.b, 0.45) : "transparent"
                                        Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                    }

                                    Text {
                                        visible: sqTile.visCol === 0
                                        anchors.top: parent.top
                                        anchors.left: parent.left
                                        anchors.margins: 3
                                        text: root.ranksStr.charAt(sqTile.boardRow)
                                        color: Theme.textMuted
                                        font.family: Theme.fontMono
                                        font.pixelSize: 9
                                    }

                                    Text {
                                        visible: sqTile.visRow === 7
                                        anchors.bottom: parent.bottom
                                        anchors.right: parent.right
                                        anchors.margins: 3
                                        text: root.filesStr.charAt(sqTile.boardCol)
                                        color: Theme.textMuted
                                        font.family: Theme.fontMono
                                        font.pixelSize: 9
                                    }

                                    Image {
                                        anchors.centerIn: parent
                                        width: Math.round(boardWrap.sqSize * 0.78)
                                        height: width
                                        visible: sqTile.pieceCode !== ""
                                            && !(root.isDraggingPiece && root.lDragFrom === sqTile.sqName)
                                            && !(root.animActive && root.animToSq === sqTile.sqName)
                                        source: root.pieceAsset(sqTile.pieceCode)
                                        sourceSize: Qt.size(width * 2, height * 2)
                                        smooth: true
                                    }

                                    Rectangle {
                                        visible: sqTile.isLegalTarget && sqTile.pieceCode === ""
                                        anchors.centerIn: parent
                                        width: Math.round(boardWrap.sqSize * 0.28)
                                        height: width
                                        radius: width / 2
                                        color: Theme.accent
                                        opacity: 0.48
                                    }

                                    Rectangle {
                                        visible: sqTile.isLegalTarget && sqTile.pieceCode !== ""
                                        anchors.centerIn: parent
                                        width: Math.round(boardWrap.sqSize * 0.86)
                                        height: width
                                        radius: width / 2
                                        color: "transparent"
                                        border.width: 2.5
                                        border.color: Theme.accent
                                        opacity: 0.58
                                    }
                                }
                            }
                        }

                        // Vector Arrows Overlay (User Right-Click + Stockfish MultiPV + Opening Guide)
                        Canvas {
                            id: arrowCanvas
                            anchors.fill: parent
                            z: 20

                            property var _dep1: root.userArrows
                            property var _dep2: root.userCircles
                            property string _dep3: root.rDragFrom + root.rDragTo
                            property var _dep4: chess.candidates
                            property bool _dep5: root.showHint || chess.playMode === "analysis"
                            property var _dep6: chess.currentOpeningStepObj
                            property bool _dep7: chess.boardFlipped
                            property color _dep8: Theme.accent
                            property var _dep9: chess.moveExplain
                            property bool _dep10: root.showExplain
                            property string _dep11: root.hoverExplainKind + "|" + root.hoverExplainText
                            property real bestArrowPulse: 0.92

                            on_Dep11Changed: requestPaint()
                            onBestArrowPulseChanged: requestPaint()

                            SequentialAnimation on bestArrowPulse {
                                running: (root.showHint || chess.playMode === "analysis") && chess.candidates && chess.candidates.length > 0 && !Theme.reduceMotion
                                loops: Animation.Infinite
                                NumberAnimation { from: 0.92; to: 0.36; duration: 900; easing.type: Easing.InOutSine }
                                NumberAnimation { from: 0.36; to: 0.92; duration: 900; easing.type: Easing.InOutSine }
                            }

                            on_Dep1Changed: requestPaint()
                            on_Dep2Changed: requestPaint()
                            on_Dep3Changed: requestPaint()
                            on_Dep4Changed: requestPaint()
                            on_Dep5Changed: requestPaint()
                            on_Dep6Changed: requestPaint()
                            on_Dep7Changed: requestPaint()
                            on_Dep8Changed: requestPaint()
                            on_Dep9Changed: requestPaint()
                            on_Dep10Changed: requestPaint()
                            onWidthChanged: requestPaint()

                            function explainColor(kind, alpha) {
                                const a = alpha !== undefined ? alpha : 0.88;
                                if (kind === "attack") return Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, a);
                                if (kind === "defend") return Qt.rgba(Theme.ok.r, Theme.ok.g, Theme.ok.b, a);
                                if (kind === "threat") return Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, a);
                                return Qt.rgba(Theme.info.r, Theme.info.g, Theme.info.b, a);
                            }

                            function drawArrowBadge(ctx, fromSq, toSq, label, colorStr) {
                                if (!label) return;
                                const a = root.sqToVisualRC(fromSq);
                                const b = root.sqToVisualRC(toSq);
                                if (!a || !b) return;
                                const s = boardWrap.sqSize;
                                const x1 = (a.vc + 0.5) * s;
                                const y1 = (a.vr + 0.5) * s;
                                const x2 = (b.vc + 0.5) * s;
                                const y2 = (b.vr + 0.5) * s;
                                const mx = x1 + (x2 - x1) * 0.56;
                                const my = y1 + (y2 - y1) * 0.56;

                                ctx.save();
                                ctx.font = "600 9px " + Theme.fontSans;
                                const tw = ctx.measureText(label).width;
                                const pw = tw + 10;
                                const ph = 15;
                                const rx = mx - pw / 2;
                                const ry = my - ph / 2;
                                const r = 6;

                                ctx.beginPath();
                                ctx.moveTo(rx + r, ry);
                                ctx.lineTo(rx + pw - r, ry);
                                ctx.quadraticCurveTo(rx + pw, ry, rx + pw, ry + r);
                                ctx.lineTo(rx + pw, ry + ph - r);
                                ctx.quadraticCurveTo(rx + pw, ry + ph, rx + pw - r, ry + ph);
                                ctx.lineTo(rx + r, ry + ph);
                                ctx.quadraticCurveTo(rx, ry + ph, rx, ry + ph - r);
                                ctx.lineTo(rx, ry + r);
                                ctx.quadraticCurveTo(rx, ry, rx + r, ry);
                                ctx.closePath();

                                ctx.fillStyle = Theme.surface;
                                ctx.globalAlpha = 0.92;
                                ctx.fill();
                                ctx.strokeStyle = colorStr;
                                ctx.globalAlpha = 0.95;
                                ctx.lineWidth = 1.2;
                                ctx.stroke();

                                ctx.fillStyle = Theme.text;
                                ctx.globalAlpha = 1.0;
                                ctx.textAlign = "center";
                                ctx.textBaseline = "middle";
                                ctx.fillText(label, mx, my + 0.5);
                                ctx.restore();
                            }

                            function drawArrow(ctx, fromSq, toSq, colorStr, lineW) {
                                const a = root.sqToVisualRC(fromSq);
                                const b = root.sqToVisualRC(toSq);
                                if (!a || !b) return;
                                const s = boardWrap.sqSize;
                                const x1 = (a.vc + 0.5) * s;
                                const y1 = (a.vr + 0.5) * s;
                                const x2 = (b.vc + 0.5) * s;
                                const y2 = (b.vr + 0.5) * s;
                                const dx = x2 - x1;
                                const dy = y2 - y1;
                                const dist = Math.sqrt(dx * dx + dy * dy);
                                if (dist < 4) return;
                                const ux = dx / dist;
                                const uy = dy / dist;
                                const px = -uy;
                                const py = ux;
                                const ang = Math.atan2(dy, dx);

                                const halfW = lineW * 0.44;
                                const headLen = Math.min(dist * 0.55, Math.max(13, lineW * 2.15));
                                const headHalfW = Math.max(halfW * 2.0, headLen * 0.56);
                                const bx = x2 - ux * headLen;
                                const by = y2 - uy * headLen;

                                ctx.save();
                                ctx.beginPath();
                                // Single unified path (no overlapping alpha seams at origin or arrowhead)
                                ctx.arc(x1, y1, halfW, ang + Math.PI / 2, ang - Math.PI / 2, false);
                                ctx.lineTo(bx - px * halfW, by - py * halfW);
                                ctx.lineTo(bx - px * headHalfW, by - py * headHalfW);
                                ctx.lineTo(x2, y2);
                                ctx.lineTo(bx + px * headHalfW, by + py * headHalfW);
                                ctx.lineTo(bx + px * halfW, by + py * halfW);
                                ctx.closePath();

                                ctx.fillStyle = colorStr;
                                ctx.fill();

                                // Crisp subtle edge outline
                                ctx.strokeStyle = colorStr;
                                ctx.lineWidth = 1.0;
                                ctx.lineJoin = "round";
                                ctx.stroke();
                                ctx.restore();
                            }

                            function drawReticle(ctx, sq, colorStr) {
                                const rc = root.sqToVisualRC(sq);
                                if (!rc) return;
                                const s = boardWrap.sqSize;
                                const pad = s * 0.10;
                                const x = rc.vc * s + pad;
                                const y = rc.vr * s + pad;
                                const w = s - pad * 2;
                                const r = Math.max(6, w * 0.24);

                                ctx.save();
                                ctx.beginPath();
                                ctx.moveTo(x + r, y);
                                ctx.lineTo(x + w - r, y);
                                ctx.quadraticCurveTo(x + w, y, x + w, y + r);
                                ctx.lineTo(x + w, y + w - r);
                                ctx.quadraticCurveTo(x + w, y + w, x + w - r, y + w);
                                ctx.lineTo(x + r, y + w);
                                ctx.quadraticCurveTo(x, y + w, x, y + w - r);
                                ctx.lineTo(x, y + r);
                                ctx.quadraticCurveTo(x, y, x + r, y);
                                ctx.closePath();

                                // Soft translucent fill
                                ctx.fillStyle = colorStr;
                                ctx.globalAlpha = 0.12;
                                ctx.fill();

                                // Crisp dashed concentric squircle border
                                ctx.strokeStyle = colorStr;
                                ctx.globalAlpha = 0.88;
                                ctx.lineWidth = 2.2;
                                ctx.setLineDash([6, 4]);
                                ctx.stroke();
                                ctx.setLineDash([]);
                                ctx.restore();
                            }

                            onPaint: {
                                const ctx = getContext("2d");
                                ctx.clearRect(0, 0, width, height);
                                const s = boardWrap.sqSize;
                                if (s <= 0) return;

                                // 1. Opening Tree Branch Arrows (Mainline + Alternative Branches)
                                if (chess.activeOpening && chess.openingBranches.length > 0) {
                                    const brs = chess.openingBranches;
                                    for (let i = Math.min(3, brs.length - 1); i >= 0; i--) {
                                        const u = brs[i].uci || "";
                                        if (u.length < 4) continue;
                                        const col = (i === 0)
                                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.92)
                                            : Qt.rgba(Theme.info.r, Theme.info.g, Theme.info.b, 0.52);
                                        const lw = (i === 0) ? Math.max(5, s * 0.14) : Math.max(3.2, s * 0.09);
                                        drawArrow(ctx, u.slice(0, 2), u.slice(2, 4), col, lw);
                                    }
                                }

                                // 2. Stockfish MultiPV Candidate Arrows
                                if (root.showHint || chess.playMode === "analysis") {
                                    const cands = chess.candidates || [];
                                    for (let i = cands.length - 1; i >= 0; i--) {
                                        const c = cands[i];
                                        if (!c.uci || c.uci.length < 4) continue;
                                        const col = (c.rank === 1)
                                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, arrowCanvas.bestArrowPulse)
                                            : (c.rank === 2 ? Qt.rgba(Theme.textSub.r, Theme.textSub.g, Theme.textSub.b, 0.55)
                                                            : Qt.rgba(Theme.textSub.r, Theme.textSub.g, Theme.textSub.b, 0.35));
                                        const lw = (c.rank === 1) ? Math.max(7.5, s * 0.21) : Math.max(5.0, s * 0.14);
                                        drawArrow(ctx, c.uci.slice(0, 2), c.uci.slice(2, 4), col, lw);
                                    }
                                }

                                // 2.5 Tactical Move Explanation Arrows & Reticles (Attack / Defend / Threat / Control)
                                if (root.showExplain && chess.moveExplain) {
                                    const fKind = root.hoverExplainKind;
                                    const fText = root.hoverExplainText;
                                    const allArrows = chess.moveExplain.arrows || [];
                                    let exArrows = fKind === "" ? allArrows : allArrows.filter(ea => ea.kind === fKind);
                                    if (fKind !== "" && fText !== "") {
                                        const exact = exArrows.filter(ea => fText.indexOf(ea.to) >= 0 || fText.indexOf(ea.from) >= 0);
                                        if (exact.length > 0) exArrows = exact;
                                    }
                                    const allRets = chess.moveExplain.reticles || [];
                                    let rets = fKind === "" ? allRets : allRets.filter(r => r.kind === fKind);
                                    if (fKind !== "" && fText !== "") {
                                        const exactRets = rets.filter(r => fText.indexOf(r.sq) >= 0);
                                        if (exactRets.length > 0) rets = exactRets;
                                    }
                                    for (let i = 0; i < rets.length; i++) {
                                        drawReticle(ctx, rets[i].sq, explainColor(rets[i].kind, 0.92));
                                    }
                                    for (let i = 0; i < exArrows.length; i++) {
                                        const ea = exArrows[i];
                                        const col = explainColor(ea.kind, ea.kind === "control" ? 0.62 : 0.88);
                                        const lw = ea.kind === "control" ? Math.max(3.0, s * 0.08) : Math.max(4.2, s * 0.115);
                                        drawArrow(ctx, ea.from, ea.to, col, lw);
                                    }
                                    for (let i = 0; i < exArrows.length; i++) {
                                        const ea = exArrows[i];
                                        if (ea.badge) {
                                            drawArrowBadge(ctx, ea.from, ea.to, ea.badge, explainColor(ea.kind, 0.95));
                                        }
                                    }
                                }

                                // 3. User Right-Click Concentric Reticles
                                for (let i = 0; i < root.userCircles.length; i++) {
                                    drawReticle(ctx, root.userCircles[i], Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 1.0));
                                }

                                // 4. User Right-Click Arrows
                                for (let i = 0; i < root.userArrows.length; i++) {
                                    const a = root.userArrows[i];
                                    drawArrow(ctx, a.from, a.to, Qt.rgba(Theme.accent2.r, Theme.accent2.g, Theme.accent2.b, 0.82), Math.max(4.5, s * 0.12));
                                }

                                // 5. Live Right-Drag Preview
                                if (root.rDragFrom && root.rDragTo && root.rDragFrom !== root.rDragTo) {
                                    drawArrow(ctx, root.rDragFrom, root.rDragTo, Qt.rgba(Theme.accent2.r, Theme.accent2.g, Theme.accent2.b, 0.55), Math.max(4.5, s * 0.12));
                                }
                            }
                        }

                        // Smooth Piece Slide Animation Layer
                        Image {
                            id: animPieceImg
                            z: 22
                            visible: root.animActive && root.animPieceCode !== ""
                            width: Math.round(boardWrap.sqSize * 0.78)
                            height: width
                            source: root.pieceAsset(root.animPieceCode)
                            sourceSize: Qt.size(width * 2, height * 2)
                            smooth: true

                            property real progress: 1.0
                            readonly property var fromRC: root.sqToVisualRC(root.animFromSq)
                            readonly property var toRC: root.sqToVisualRC(root.animToSq)
                            readonly property real pad: (boardWrap.sqSize - width) / 2

                            x: (fromRC && toRC) ? ((fromRC.vc + (toRC.vc - fromRC.vc) * progress) * boardWrap.sqSize + pad) : 0
                            y: (fromRC && toRC) ? ((fromRC.vr + (toRC.vr - fromRC.vr) * progress) * boardWrap.sqSize + pad) : 0

                            NumberAnimation {
                                id: slideAnim
                                target: animPieceImg
                                property: "progress"
                                from: 0.0
                                to: 1.0
                                duration: Theme.reduceMotion ? 60 : 200
                                easing.type: Easing.OutCubic
                                onFinished: root.animActive = false
                            }
                        }

                        // Floating Dragged Piece Layer
                        Image {
                            id: dragPieceImg
                            z: 30
                            visible: root.isDraggingPiece && root.lDragPiece !== ""
                            width: Math.round(boardWrap.sqSize * 0.86)
                            height: width
                            x: root.lDragX - width / 2
                            y: root.lDragY - height / 2
                            source: root.pieceAsset(root.lDragPiece)
                            sourceSize: Qt.size(width * 2, height * 2)
                            smooth: true
                            scale: root.isDraggingPiece ? 1.12 : 1.0
                            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                        }

                        // Unified Board Pointer Handler (Left-Click/Drag Pieces + Right-Click/Drag Arrows)
                        MouseArea {
                            id: boardMouse
                            anchors.fill: parent
                            z: 25
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            hoverEnabled: true

                            onPressed: mouse => {
                                const sq = root.sqAtBoardPos(mouse.x, mouse.y, boardWrap.sqSize);
                                if (!sq) return;

                                if (mouse.button === Qt.RightButton) {
                                    root.rDragFrom = sq;
                                    root.rDragTo = sq;
                                    return;
                                }

                                // Left button clears user annotations
                                if (root.userArrows.length > 0 || root.userCircles.length > 0) {
                                    root.userArrows = [];
                                    root.userCircles = [];
                                }

                                const pc = root.pieceAtSq(sq);
                                if (root.canSelectSq(sq, pc)) {
                                    root.lDragFrom = sq;
                                    root.lDragPiece = pc;
                                    root.lDragStartX = mouse.x;
                                    root.lDragStartY = mouse.y;
                                    root.lDragX = mouse.x;
                                    root.lDragY = mouse.y;
                                    root.isDraggingPiece = false;
                                } else {
                                    root.lDragFrom = "";
                                    root.lDragPiece = "";
                                    root.isDraggingPiece = false;
                                }
                            }

                            onPositionChanged: mouse => {
                                const sq = root.sqAtBoardPos(mouse.x, mouse.y, boardWrap.sqSize);
                                if (mouse.buttons & Qt.RightButton) {
                                    if (sq) root.rDragTo = sq;
                                    return;
                                }
                                if ((mouse.buttons & Qt.LeftButton) && root.lDragFrom !== "") {
                                    root.lDragX = mouse.x;
                                    root.lDragY = mouse.y;
                                    if (!root.isDraggingPiece) {
                                        const dx = mouse.x - root.lDragStartX;
                                        const dy = mouse.y - root.lDragStartY;
                                        if (dx * dx + dy * dy > 36) {
                                            root.isDraggingPiece = true;
                                            root.selectedSq = root.lDragFrom;
                                        }
                                    }
                                }
                            }

                            onReleased: mouse => {
                                const sq = root.sqAtBoardPos(mouse.x, mouse.y, boardWrap.sqSize);
                                if (mouse.button === Qt.RightButton) {
                                    const fr = root.rDragFrom;
                                    const to = sq || root.rDragTo;
                                    root.rDragFrom = "";
                                    root.rDragTo = "";
                                    if (!fr || !to) return;
                                    if (fr === to) {
                                        const circs = root.userCircles.slice();
                                        const idx = circs.indexOf(fr);
                                        if (idx >= 0) circs.splice(idx, 1);
                                        else circs.push(fr);
                                        root.userCircles = circs;
                                    } else {
                                        const arrs = root.userArrows.slice();
                                        let found = -1;
                                        for (let i = 0; i < arrs.length; i++) {
                                            if (arrs[i].from === fr && arrs[i].to === to) { found = i; break; }
                                        }
                                        if (found >= 0) arrs.splice(found, 1);
                                        else arrs.push({ from: fr, to: to });
                                        root.userArrows = arrs;
                                    }
                                    return;
                                }

                                if (root.isDraggingPiece) {
                                    const fr = root.lDragFrom;
                                    root.isDraggingPiece = false;
                                    root.lDragFrom = "";
                                    root.lDragPiece = "";
                                    if (sq && sq !== fr && root.isTargetSq(sq)) {
                                        const hasPromo = root.activeTargets.indexOf(sq + "q") >= 0;
                                        if (hasPromo) {
                                            root.promoFromSq = fr;
                                            root.promoToSq = sq;
                                            root.promoModalOpen = true;
                                            return;
                                        }
                                        root.selectedSq = "";
                                        root.showHint = false;
                                        root._justDraggedMove = true;
                                        chess.makeMove(fr, sq, "");
                                    }
                                    return;
                                }

                                root.lDragFrom = "";
                                root.lDragPiece = "";
                                if (sq) root.handleSquareClick(sq, root.pieceAtSq(sq));
                            }
                        }
                    }
                }

                // Right Column (Settings-styled Opening Coach, Evaluation, Moves & Controls)
                ColumnLayout {
                    Layout.preferredWidth: 244
                    Layout.minimumWidth: 210
                    Layout.maximumWidth: 260
                    Layout.fillHeight: true
                    spacing: 8

                    // Interactive Opening Tree Coach (visible during Guided Practice)
                    Rectangle {
                        visible: chess.activeOpening !== null
                        Layout.fillWidth: true
                        implicitHeight: coachCol.implicitHeight + 20
                        radius: 12
                        clip: true
                        color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.12)
                        border.width: 1.5
                        border.color: Theme.accent

                        ColumnLayout {
                            id: coachCol
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 6

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                SvgIcon { sourceName: "sparkles"; iconSize: 13; color: Theme.accent }
                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: chess.activeOpening ? (chess.activeOpening.currentName || chess.activeOpening.family) : ""
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    font.weight: Font.Bold
                                    elide: Text.ElideRight
                                }
                                Text {
                                    text: chess.openingPath.length + " ply"
                                    color: Theme.textSub
                                    font.family: Theme.fontMono
                                    font.pixelSize: 10
                                }
                            }

                            Text {
                                Layout.fillWidth: true
                                wrapMode: Text.WordWrap
                                text: chess.openingFeedback !== ""
                                    ? chess.openingFeedback
                                    : (chess.currentOpeningStepObj
                                        ? (chess.currentOpeningStepObj.san + " — " + chess.currentOpeningStepObj.tip)
                                        : "End of variation. Step back to explore other branches.")
                                color: chess.openingFeedback !== "" ? Theme.warn : Theme.textSub
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                            }

                            // Clickable Tree Branches at current position
                            Flow {
                                Layout.fillWidth: true
                                visible: chess.openingBranches.length > 0
                                spacing: 4

                                Repeater {
                                    model: chess.openingBranches.slice(0, 6)
                                    delegate: CtrlBtn {
                                        required property var modelData
                                        height: 24
                                        active: !!modelData.isMain
                                        text: modelData.san + " (" + modelData.count + ")"
                                        onClicked: chess.playOpeningMove(modelData.uci)
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                CtrlBtn {
                                    fillWidth: true
                                    height: 26
                                    text: "Back"
                                    iconName: "undo"
                                    enabled: chess.openingPath.length > 0 && !chess.busy
                                    onClicked: chess.rewindOpeningStep()
                                }
                                CtrlBtn {
                                    fillWidth: true
                                    height: 26
                                    text: "Exit"
                                    iconName: "close"
                                    onClicked: chess.stopOpening()
                                }
                            }
                        }
                    }

                    SectionLabel { text: "Evaluation"; Layout.topMargin: 0 }

                    SettingGroup {
                        Item {
                            Layout.fillWidth: true
                            implicitHeight: evalInner.implicitHeight + 22
                            clip: true

                            ColumnLayout {
                                id: evalInner
                                anchors.fill: parent
                                anchors.margins: 11
                                spacing: 6

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Text {
                                        text: chess.evalData.evalLabel || "0.0"
                                        color: Theme.text
                                        font.family: Theme.fontMono
                                        font.pixelSize: 18
                                        font.weight: Font.Bold
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: chess.evalData.verdict || "Balanced position"
                                        color: Theme.textSub
                                        font.family: Theme.fontSans
                                        font.pixelSize: 12
                                        font.weight: Font.DemiBold
                                        elide: Text.ElideRight
                                    }
                                    // Move Quality Tier Badge (Force / Best / Good / Average / Mistake / Blunder)
                                    Rectangle {
                                        visible: chess.lastMoveTier !== ""
                                        implicitWidth: tierLbl.implicitWidth + 10
                                        height: 18
                                        radius: 9
                                        color: Qt.rgba(root.tierColor(chess.lastMoveTier).r, root.tierColor(chess.lastMoveTier).g, root.tierColor(chess.lastMoveTier).b, 0.16)
                                        border.width: 1
                                        border.color: Qt.rgba(root.tierColor(chess.lastMoveTier).r, root.tierColor(chess.lastMoveTier).g, root.tierColor(chess.lastMoveTier).b, 0.45)
                                        Text {
                                            id: tierLbl
                                            anchors.centerIn: parent
                                            text: chess.lastMoveTier
                                            color: root.tierColor(chess.lastMoveTier)
                                            font.family: Theme.fontSans
                                            font.pixelSize: 10
                                            font.weight: Font.DemiBold
                                        }
                                    }
                                }

                                Text {
                                    Layout.fillWidth: true
                                    readonly property real wPct: chess.evalData.winPct !== undefined ? chess.evalData.winPct : 50.0
                                    readonly property real bPct: Math.max(0, Math.round((100.0 - wPct) * 10) / 10)
                                    text: "White " + wPct + "% • Black " + bPct + "%" + (chess.evalData.depth > 0 ? " • d" + chess.evalData.depth : "")
                                    color: Theme.textMuted
                                    font.family: Theme.fontMono
                                    font.pixelSize: 10
                                    elide: Text.ElideRight
                                }

                                Sparkline {
                                    Layout.fillWidth: true
                                    height: 26
                                    points: chess.evalHistory
                                    lineColor: Theme.accent
                                }

                                // Clickable Stockfish Candidate Move Chips
                                RowLayout {
                                    Layout.fillWidth: true
                                    visible: (root.showHint || chess.playMode === "analysis") && chess.candidates.length > 0
                                    spacing: 4

                                    Repeater {
                                        model: chess.candidates
                                        delegate: CtrlBtn {
                                            required property var modelData
                                            fillWidth: true
                                            height: 24
                                            text: modelData.san + " " + modelData.evalLabel
                                            onClicked: {
                                                const u = modelData.uci || "";
                                                if (u.length >= 4) {
                                                    root.selectedSq = "";
                                                    chess.makeMove(u.slice(0, 2), u.slice(2, 4), u.length > 4 ? u.slice(4) : "");
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Tactical Move Explanation Card (synced with board arrows)
                    Rectangle {
                        visible: root.showExplain && chess.moveExplain && chess.moveExplain.tags && chess.moveExplain.tags.length > 0
                        Layout.fillWidth: true
                        implicitHeight: explainCol.implicitHeight + 16
                        radius: 10
                        clip: true
                        color: Theme.cardBg
                        border.width: 1
                        border.color: Theme.borderSubtle

                        ColumnLayout {
                            id: explainCol
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 4

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                Text {
                                    text: (chess.moveExplain ? ((chess.moveExplain.perspective === "b" ? "Black • " : "White • ") + chess.moveExplain.san) : "")
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                }
                                // Mode toggle: B&B (Branch & Bound) vs All (Brute-force)
                                CtrlBtn {
                                    height: 20
                                    text: chess.explainMode === "all" ? "Brute" : "B&B"
                                    active: chess.explainMode === "all"
                                    onClicked: chess.updatePrefs({ explainMode: chess.explainMode === "all" ? "pruned" : "all" })
                                }
                                // Compact color legend (hover to filter arrows by kind)
                                Row {
                                    spacing: 4
                                    Repeater {
                                        model: [
                                            { kind: "attack", label: "Atk", col: Theme.danger },
                                            { kind: "defend", label: "Def", col: Theme.ok },
                                            { kind: "threat", label: "Threat", col: Theme.warn },
                                            { kind: "control", label: "Ctrl", col: Theme.info }
                                        ]
                                        delegate: Rectangle {
                                            required property var modelData
                                            implicitWidth: legRow.implicitWidth + 6
                                            height: 16
                                            radius: 4
                                            color: legMouse.containsMouse ? Qt.rgba(modelData.col.r, modelData.col.g, modelData.col.b, 0.18) : "transparent"
                                            Row {
                                                id: legRow
                                                anchors.centerIn: parent
                                                spacing: 3
                                                Rectangle { width: 6; height: 6; radius: 3; anchors.verticalCenter: parent.verticalCenter; color: modelData.col }
                                                Text { text: modelData.label; color: legMouse.containsMouse ? Theme.text : Theme.textMuted; font.family: Theme.fontSans; font.pixelSize: 9 }
                                            }
                                            MouseArea {
                                                id: legMouse
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onEntered: {
                                                    root.hoverExplainKind = modelData.kind;
                                                    root.hoverExplainText = "";
                                                }
                                                onExited: {
                                                    if (root.hoverExplainKind === modelData.kind && root.hoverExplainText === "") {
                                                        root.hoverExplainKind = "";
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            Repeater {
                                model: (chess.moveExplain && chess.moveExplain.tags) ? chess.moveExplain.tags : []
                                delegate: Rectangle {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    implicitHeight: tagRow.implicitHeight + 4
                                    radius: 5
                                    color: tagMouse.containsMouse ? Theme.cardHover : "transparent"
                                    RowLayout {
                                        id: tagRow
                                        anchors.fill: parent
                                        anchors.leftMargin: 4
                                        anchors.rightMargin: 4
                                        anchors.topMargin: 2
                                        anchors.bottomMargin: 2
                                        spacing: 6
                                        Rectangle {
                                            width: 6; height: 6; radius: 3
                                            color: modelData.kind === "attack" ? Theme.danger
                                                 : (modelData.kind === "defend" ? Theme.ok
                                                 : (modelData.kind === "threat" ? Theme.warn : Theme.info))
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            text: modelData.text || ""
                                            color: tagMouse.containsMouse ? Theme.text : Theme.textSub
                                            font.family: Theme.fontSans
                                            font.pixelSize: 10
                                            wrapMode: Text.WordWrap
                                        }
                                    }
                                    MouseArea {
                                        id: tagMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onEntered: {
                                            root.hoverExplainKind = modelData.kind;
                                            root.hoverExplainText = modelData.text || "";
                                        }
                                        onExited: {
                                            if (root.hoverExplainText === (modelData.text || "")) {
                                                root.hoverExplainKind = "";
                                                root.hoverExplainText = "";
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    SectionLabel { text: "Move History" }

                    // Move History Card (Settings SettingGroup card)
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: 12
                        clip: true
                        color: Theme.cardBg
                        border.width: 1
                        border.color: chess.gameOver !== "" ? Theme.accent : Theme.borderSubtle
                        Behavior on border.color { ColorAnimation { duration: 160 } }

                        ColumnLayout {
                            anchors.fill: parent
                            spacing: 0

                            // Status Header Row
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.margins: 10
                                spacing: 8
                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: {
                                        if (chess.gameOver === "checkmate") return "Checkmate • " + (chess.winner === "w" ? "White wins" : "Black wins");
                                        if (chess.gameOver === "stalemate") return "Stalemate • Draw";
                                        if (chess.gameOver === "draw") return "Draw";
                                        if (chess.busy) return "Thinking...";
                                        return (chess.turn === "w" ? "White" : "Black") + " to move" + (chess.inCheck ? " • Check" : "");
                                    }
                                    color: chess.inCheck && chess.gameOver === "" ? Theme.dangerText : Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }
                                CtrlBtn {
                                    text: "Why"
                                    height: 24
                                    active: root.showExplain
                                    onClicked: root.showExplain = !root.showExplain
                                }
                                CtrlBtn {
                                    text: "PGN"
                                    iconName: "copy"
                                    height: 24
                                    visible: chess.history.length > 0
                                    onClicked: chess.copyPgn()
                                }
                                CtrlBtn {
                                    text: "FEN"
                                    iconName: "copy"
                                    height: 24
                                    onClicked: chess.copyFen()
                                }
                            }

                            Rectangle { Layout.fillWidth: true; height: 1; color: Theme.borderSubtle }

                            ListView {
                                id: movesList
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.margins: 10
                                clip: true
                                boundsBehavior: Flickable.StopAtBounds
                                spacing: 4
                                model: Math.ceil((chess.history || []).length / 2)

                                onCountChanged: Qt.callLater(() => { if (count > 0) positionViewAtEnd(); })

                                delegate: RowLayout {
                                    required property int index
                                    width: movesList.width
                                    spacing: 6

                                    readonly property int wPly: index * 2 + 1
                                    readonly property int bPly: index * 2 + 2
                                    readonly property var wMove: chess.history[index * 2]
                                    readonly property var bMove: (index * 2 + 1 < chess.history.length) ? chess.history[index * 2 + 1] : null

                                    Text {
                                        Layout.preferredWidth: 24
                                        text: (index + 1) + "."
                                        color: Theme.textMuted
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                    }
                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        height: 22
                                        radius: 5
                                        color: chess.viewPly === wPly ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.22) : (wMouse.containsMouse && wMove ? Theme.cardHover : "transparent")
                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 5
                                            anchors.rightMargin: 5
                                            spacing: 4
                                            Text {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                text: wMove ? wMove.san : ""
                                                color: chess.viewPly === wPly ? Theme.accent : Theme.text
                                                font.family: Theme.fontMono
                                                font.pixelSize: 12
                                                font.weight: chess.viewPly === wPly ? Font.DemiBold : Font.Normal
                                                elide: Text.ElideRight
                                            }
                                            Rectangle {
                                                visible: !!(wMove && wMove.tier)
                                                width: 6; height: 6; radius: 3
                                                color: root.tierColor(wMove ? wMove.tier : "")
                                            }
                                        }
                                        MouseArea {
                                            id: wMouse
                                            anchors.fill: parent
                                            enabled: !!wMove
                                            hoverEnabled: true
                                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                            onClicked: chess.jumpToPly(wPly)
                                        }
                                    }
                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        height: 22
                                        radius: 5
                                        color: chess.viewPly === bPly ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.22) : (bMouse.containsMouse && bMove ? Theme.cardHover : "transparent")
                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 5
                                            anchors.rightMargin: 5
                                            spacing: 4
                                            Text {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                text: bMove ? bMove.san : ""
                                                color: chess.viewPly === bPly ? Theme.accent : Theme.textSub
                                                font.family: Theme.fontMono
                                                font.pixelSize: 12
                                                font.weight: chess.viewPly === bPly ? Font.DemiBold : Font.Normal
                                                elide: Text.ElideRight
                                            }
                                            Rectangle {
                                                visible: !!(bMove && bMove.tier)
                                                width: 6; height: 6; radius: 3
                                                color: root.tierColor(bMove ? bMove.tier : "")
                                            }
                                        }
                                        MouseArea {
                                            id: bMouse
                                            anchors.fill: parent
                                            enabled: !!bMove
                                            hoverEnabled: true
                                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                            onClicked: chess.jumpToPly(bPly)
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                visible: chess.history.length > 0
                                Layout.fillWidth: true
                                height: 1
                                color: Theme.borderSubtle
                            }

                            RowLayout {
                                visible: chess.history.length > 0
                                Layout.fillWidth: true
                                Layout.leftMargin: 8
                                Layout.rightMargin: 8
                                Layout.topMargin: 6
                                Layout.bottomMargin: 6
                                spacing: 4

                                CtrlBtn {
                                    fillWidth: true
                                    height: 24
                                    text: "|<"
                                    enabled: chess.viewPly > 0
                                    onClicked: chess.jumpToPly(0)
                                }
                                CtrlBtn {
                                    fillWidth: true
                                    height: 24
                                    text: "<"
                                    enabled: chess.viewPly > 0
                                    onClicked: chess.jumpToPly(chess.viewPly - 1)
                                }
                                Text {
                                    Layout.preferredWidth: 46
                                    horizontalAlignment: Text.AlignHCenter
                                    text: chess.viewPly + "/" + chess.history.length
                                    color: Theme.textMuted
                                    font.family: Theme.fontMono
                                    font.pixelSize: 10
                                }
                                CtrlBtn {
                                    fillWidth: true
                                    height: 24
                                    text: ">"
                                    enabled: chess.viewPly < chess.history.length
                                    onClicked: chess.jumpToPly(chess.viewPly + 1)
                                }
                                CtrlBtn {
                                    fillWidth: true
                                    height: 24
                                    text: ">|"
                                    enabled: chess.viewPly < chess.history.length
                                    onClicked: chess.jumpToPly(chess.history.length)
                                }
                                CtrlBtn {
                                    visible: chess.hasStockfish && chess.history.length > 0
                                    height: 24
                                    text: "Grade"
                                    enabled: !chess.busy
                                    onClicked: chess.gradeGame()
                                }
                                CtrlBtn {
                                    visible: chess.hasMainlineBackup
                                    height: 24
                                    text: "PGN"
                                    iconName: "undo"
                                    ghost: false
                                    onClicked: {
                                        root.selectedSq = "";
                                        root.showHint = false;
                                        chess.restoreMainline();
                                    }
                                }
                            }
                        }
                    }

                    // Uniform Settings CtrlBtn Action Grid
                    GridLayout {
                        Layout.fillWidth: true
                        columns: 3
                        rowSpacing: 6
                        columnSpacing: 6

                        CtrlBtn {
                            fillWidth: true
                            text: "New"
                            iconName: "plus"
                            onClicked: {
                                root.selectedSq = "";
                                root.showHint = false;
                                chess.newGame("");
                            }
                        }
                        CtrlBtn {
                            fillWidth: true
                            text: "Undo"
                            iconName: "undo"
                            enabled: !chess.busy && chess.history.length > 0
                            onClicked: {
                                root.selectedSq = "";
                                root.showHint = false;
                                chess.undoMove();
                            }
                        }
                        CtrlBtn {
                            fillWidth: true
                            text: "Hint"
                            iconName: "sparkles"
                            active: root.showHint
                            enabled: chess.hasStockfish && !chess.busy && chess.gameOver === ""
                            onClicked: {
                                root.showHint = !root.showHint;
                                if (root.showHint) chess.requestAnalyze();
                            }
                        }
                        CtrlBtn {
                            fillWidth: true
                            text: "Flip"
                            iconName: "refresh"
                            onClicked: chess.updatePrefs({ boardFlipped: !chess.boardFlipped })
                        }
                        CtrlBtn {
                            fillWidth: true
                            text: root.savedFlash ? "Saved" : "Save"
                            iconName: root.savedFlash ? "check" : "download"
                            active: root.savedFlash
                            onClicked: {
                                chess.saveSlot("");
                                root.savedFlash = true;
                                savedFlashTimer.restart();
                            }
                        }
                        CtrlBtn {
                            fillWidth: true
                            text: chess.deepBusy ? "Thinking" : "Deep"
                            iconName: "flask"
                            active: chess.deepBusy
                            enabled: chess.hasStockfish && !chess.deepBusy
                            onClicked: {
                                chess.activeSection = "deep";
                                chess.requestDeepAnalyze();
                            }
                        }
                    }
                }
            }

            // ═══ PAGE 1.25: DEEP ANALYSIS (Multi-Scenario Rollouts & Positional Breakdown) ═
            Flickable {
                anchors.fill: parent
                anchors.margins: 18
                contentHeight: deepCol.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                visible: chess.activeSection === "deep"
                opacity: visible ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                ColumnLayout {
                    id: deepCol
                    width: parent.width
                    spacing: 10

                    // Header Row
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 2
                            Text {
                                text: "Deep Analysis"
                                color: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: 20
                                font.weight: Font.Bold
                            }
                            Text {
                                Layout.fillWidth: true
                                text: "Full-horizon tactical rollouts, weakness detection, coordination & square valuation."
                                color: Theme.textSub
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                elide: Text.ElideRight
                            }
                        }
                        CtrlBtn {
                            text: "Settings"
                            iconName: "sliders"
                            onClicked: chess.activeSection = "engine"
                        }
                        CtrlBtn {
                            text: chess.deepBusy ? "Thinking..." : "Run Deep Think"
                            iconName: "flask"
                            ghost: false
                            enabled: chess.hasStockfish && !chess.deepBusy
                            onClicked: chess.requestDeepAnalyze()
                        }
                    }

                    // Stale Board Warning Banner (animated height)
                    Rectangle {
                        readonly property bool isStale: !!(chess.deepData && chess.deepData.sourceFen !== chess.fen && !chess.deepBusy && !chess.hasMainlineBackup)
                        Layout.fillWidth: true
                        implicitHeight: isStale ? 40 : 0
                        opacity: isStale ? 1.0 : 0.0
                        visible: opacity > 0.01
                        radius: 10
                        clip: true
                        color: Theme.cardBg
                        border.width: 1
                        border.color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.40)
                        Behavior on implicitHeight { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                        Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 10
                            spacing: 8
                            SvgIcon { sourceName: "alert-triangle"; iconSize: 14; color: Theme.warn }
                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: "Board position has changed since the last deep scan."
                                color: Theme.textSub
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                                elide: Text.ElideRight
                            }
                            CtrlBtn {
                                height: 24
                                text: "Re-analyze"
                                iconName: "refresh"
                                enabled: chess.hasStockfish && !chess.deepBusy
                                onClicked: chess.requestDeepAnalyze()
                            }
                        }
                    }

                    // Animated Deep Thinking Progress Card
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: chess.deepBusy ? 72 : 0
                        opacity: chess.deepBusy ? 1.0 : 0.0
                        visible: opacity > 0.01
                        radius: 12
                        clip: true
                        color: Theme.cardBg
                        border.width: 1
                        border.color: Theme.accent
                        Behavior on implicitHeight { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                        Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 8

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                SvgIcon {
                                    sourceName: "cpu"
                                    iconSize: 15
                                    color: Theme.accent
                                    SequentialAnimation on opacity {
                                        running: chess.deepBusy && !Theme.reduceMotion
                                        loops: Animation.Infinite
                                        NumberAnimation { from: 1.0; to: 0.35; duration: 700; easing.type: Easing.InOutSine }
                                        NumberAnimation { from: 0.35; to: 1.0; duration: 700; easing.type: Easing.InOutSine }
                                    }
                                }
                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: (chess.deepProgress && chess.deepProgress.phase) ? chess.deepProgress.phase : "Calculating deep continuations..."
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                    elide: Text.ElideRight
                                }
                                Text {
                                    text: (chess.deepProgress && chess.deepProgress.pct !== undefined ? chess.deepProgress.pct : 0) + "%"
                                    color: Theme.accent
                                    font.family: Theme.fontMono
                                    font.pixelSize: 12
                                    font.weight: Font.Bold
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                height: 6
                                radius: 3
                                clip: true
                                color: Theme.surfaceRaised
                                Rectangle {
                                    height: parent.height
                                    radius: 3
                                    color: Theme.accent
                                    width: Math.max(12, parent.width * Math.min(1.0, Math.max(0.05, (chess.deepProgress ? chess.deepProgress.pct : 5) / 100.0)))
                                    Behavior on width { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                                }
                            }
                        }
                    }

                    // Position Overview Breakdown Card
                    Rectangle {
                        visible: !!(chess.deepData && chess.deepData.overview)
                        Layout.fillWidth: true
                        implicitHeight: ovCol.implicitHeight + 24
                        radius: 12
                        clip: true
                        color: Theme.cardBg
                        border.width: 1
                        border.color: Theme.borderSubtle

                        ColumnLayout {
                            id: ovCol
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 10

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                SvgIcon { sourceName: "activity"; iconSize: 14; color: Theme.accent }
                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: "Current Position Breakdown"
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }
                                Text {
                                    text: chess.deepData ? ("Depth " + (chess.deepData.depth || 0) + " • Up to " + (chess.deepData.horizonPly || 60) + " ply") : ""
                                    color: Theme.textMuted
                                    font.family: Theme.fontMono
                                    font.pixelSize: 11
                                }
                            }

                            // 5 Positional Dimension Bars
                            GridLayout {
                                Layout.fillWidth: true
                                columns: 5
                                columnSpacing: 8

                                Repeater {
                                    model: {
                                        const bd = (chess.deepData && chess.deepData.overview && chess.deepData.overview.breakdown) ? chess.deepData.overview.breakdown : null;
                                        if (!bd) return [];
                                        return [
                                            { label: "Material", val: bd.material || 0 },
                                            { label: "Activity", val: bd.activity || 0 },
                                            { label: "King Safety", val: bd.kingSafety || 0 },
                                            { label: "Structure", val: bd.structure || 0 },
                                            { label: "Center", val: bd.center || 0 }
                                        ];
                                    }
                                    delegate: Rectangle {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        height: 48
                                        radius: 8
                                        clip: true
                                        color: Theme.surfaceRaised
                                        border.width: 1
                                        border.color: Theme.borderSubtle

                                        ColumnLayout {
                                            anchors.fill: parent
                                            anchors.margins: 6
                                            spacing: 3
                                            Text {
                                                Layout.fillWidth: true
                                                text: modelData.label
                                                color: Theme.textMuted
                                                font.family: Theme.fontSans
                                                font.pixelSize: 10
                                                elide: Text.ElideRight
                                            }
                                            Text {
                                                readonly property real v: modelData.val
                                                text: (v > 0 ? "+" : "") + v.toFixed(1)
                                                color: v > 0.2 ? Theme.ok : (v < -0.2 ? Theme.dangerText : Theme.text)
                                                font.family: Theme.fontMono
                                                font.pixelSize: 13
                                                font.weight: Font.Bold
                                            }
                                        }
                                    }
                                }
                            }

                            // Weaknesses & Coordination summary
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12
                                visible: (chess.deepData && chess.deepData.overview) ? ((chess.deepData.overview.weaknesses || []).length > 0 || (chess.deepData.overview.coordination || []).length > 0) : false

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    Layout.alignment: Qt.AlignTop
                                    spacing: 3
                                    Text { text: "KEY WEAKNESSES"; color: Theme.textMuted; font.family: Theme.fontSans; font.pixelSize: 9; font.weight: Font.Bold; font.letterSpacing: 0.5 }
                                    Repeater {
                                        model: (chess.deepData && chess.deepData.overview && chess.deepData.overview.weaknesses) ? chess.deepData.overview.weaknesses.slice(0, 3) : []
                                        delegate: Text {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            text: "• " + (modelData.text || "")
                                            color: modelData.kind === "hanging" ? Theme.dangerText : Theme.warn
                                            font.family: Theme.fontSans
                                            font.pixelSize: 11
                                            wrapMode: Text.WordWrap
                                        }
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    Layout.alignment: Qt.AlignTop
                                    spacing: 3
                                    Text { text: "PIECE COORDINATION"; color: Theme.textMuted; font.family: Theme.fontSans; font.pixelSize: 9; font.weight: Font.Bold; font.letterSpacing: 0.5 }
                                    Repeater {
                                        model: (chess.deepData && chess.deepData.overview && chess.deepData.overview.coordination) ? chess.deepData.overview.coordination.slice(0, 3) : []
                                        delegate: Text {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            text: "• " + (modelData.text || "")
                                            color: Theme.info
                                            font.family: Theme.fontSans
                                            font.pixelSize: 11
                                            wrapMode: Text.WordWrap
                                        }
                                    }
                                }
                            }
                        }
                    }

                    SectionLabel {
                        visible: !!(chess.deepData && chess.deepData.scenarios && chess.deepData.scenarios.length > 0)
                        text: "Forecasted Scenarios (" + ((chess.deepData && chess.deepData.scenarios) ? chess.deepData.scenarios.length : 0) + ")"
                    }

                    // Scenario Cards List
                    Repeater {
                        model: (chess.deepData && chess.deepData.scenarios) ? chess.deepData.scenarios : []
                        delegate: Rectangle {
                            id: scenCard
                            required property int index
                            required property var modelData
                            readonly property bool isExpanded: root.expandedScenarioRank === modelData.rank

                            Layout.fillWidth: true
                            implicitHeight: scenMainCol.implicitHeight + 24
                            radius: 12
                            clip: true
                            color: scenHover.containsMouse ? Theme.cardHover : Theme.cardBg
                            border.width: isExpanded ? 1.5 : 1
                            border.color: isExpanded ? Theme.accent : (scenHover.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42) : Theme.borderSubtle)
                            scale: scenHover.pressed ? 0.988 : 1.0

                            Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                            Behavior on border.color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
                            Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                            MouseArea {
                                id: scenHover
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.NoButton
                            }

                            ColumnLayout {
                                id: scenMainCol
                                anchors.fill: parent
                                anchors.margins: 12
                                spacing: 10

                                // Card Top Summary Row: MiniBoard + Forecast Details
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    MiniBoardThumb {
                                        Layout.alignment: Qt.AlignTop
                                        boardArray: modelData.endBoard || []
                                        arrows: modelData.previewArrows || []
                                        flipped: chess.boardFlipped
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        spacing: 5

                                        // Title & Metric Pills
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 6

                                            Text {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                text: "#" + modelData.rank + " " + (modelData.title || "Scenario")
                                                color: Theme.text
                                                font.family: Theme.fontSans
                                                font.pixelSize: 14
                                                font.weight: Font.DemiBold
                                                elide: Text.ElideRight
                                            }

                                            // Likelihood Pill
                                            Rectangle {
                                                implicitWidth: lkLbl.implicitWidth + 10
                                                height: 20
                                                radius: 5
                                                color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.16)
                                                border.width: 1
                                                border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42)
                                                Text {
                                                    id: lkLbl
                                                    anchors.centerIn: parent
                                                    text: (modelData.likelihoodPct || 0) + "% likely"
                                                    color: Theme.accent
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 10
                                                    font.weight: Font.Bold
                                                }
                                            }

                                            // Eval Transition Pill
                                            Rectangle {
                                                implicitWidth: evLbl.implicitWidth + 10
                                                height: 20
                                                radius: 5
                                                color: Theme.surfaceRaised
                                                border.width: 1
                                                border.color: Theme.borderSubtle
                                                Text {
                                                    id: evLbl
                                                    anchors.centerIn: parent
                                                    text: (modelData.evalLabel || "0.0") + " → " + (modelData.endEvalLabel || "0.0")
                                                    color: Theme.text
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 10
                                                    font.weight: Font.DemiBold
                                                }
                                            }

                                            // Horizon Pill
                                            Rectangle {
                                                implicitWidth: plLbl.implicitWidth + 10
                                                height: 20
                                                radius: 5
                                                color: Theme.surfaceRaised
                                                border.width: 1
                                                border.color: Theme.borderSubtle
                                                Text {
                                                    id: plLbl
                                                    anchors.centerIn: parent
                                                    text: (modelData.totalPlies || 0) + " ply • d" + (modelData.depth || 0)
                                                    color: Theme.textSub
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 10
                                                }
                                            }
                                        }

                                        // Outcome & Move Line Preview
                                        Text {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            text: (modelData.outcome || "") + (modelData.materialDelta !== 0 ? (" • Material " + (modelData.materialDelta > 0 ? "+" : "") + modelData.materialDelta) : "")
                                            color: (modelData.outcome || "").indexOf("Checkmate") >= 0 ? Theme.accent : Theme.textSub
                                            font.family: Theme.fontSans
                                            font.pixelSize: 11
                                            font.weight: Font.Medium
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            text: modelData.pvSanText || ""
                                            color: Theme.textMuted
                                            font.family: Theme.fontMono
                                            font.pixelSize: 11
                                            maximumLineCount: 2
                                            wrapMode: Text.WordWrap
                                            elide: Text.ElideRight
                                        }

                                        // Trade-offs (Gain vs Loss)
                                        Text {
                                            visible: (modelData.gains || []).length > 0
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            text: "Gain: " + ((modelData.gains || [])[0] || "")
                                            color: Theme.ok
                                            font.family: Theme.fontSans
                                            font.pixelSize: 11
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            visible: (modelData.losses || []).length > 0
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            text: "Risk: " + ((modelData.losses || [])[0] || "")
                                            color: Theme.warn
                                            font.family: Theme.fontSans
                                            font.pixelSize: 11
                                            elide: Text.ElideRight
                                        }

                                        // Action Buttons Row
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Layout.topMargin: 2
                                            spacing: 8

                                            CtrlBtn {
                                                height: 28
                                                text: scenCard.isExpanded ? "Hide Details" : "Inspect Details"
                                                iconName: "chevron-right"
                                                active: scenCard.isExpanded
                                                onClicked: root.expandedScenarioRank = (scenCard.isExpanded ? -1 : modelData.rank)
                                            }
                                            CtrlBtn {
                                                height: 28
                                                text: "Simulate on Board"
                                                iconName: "play"
                                                ghost: false
                                                onClicked: {
                                                    const ucis = (modelData.pvMoves || []).map(m => m.uci);
                                                    root.selectedSq = "";
                                                    root.showHint = false;
                                                    chess.applyScenario(ucis);
                                                }
                                            }
                                            Item { Layout.fillWidth: true }
                                        }
                                    }
                                }

                                // Expandable Tactical & Positional Drawer (Zero Dead Animations + Strict Containment)
                                Item {
                                    Layout.fillWidth: true
                                    implicitHeight: scenCard.isExpanded ? detailCol.implicitHeight + 12 : 0
                                    opacity: scenCard.isExpanded ? 1.0 : 0.0
                                    visible: opacity > 0.01
                                    clip: true
                                    Behavior on implicitHeight { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                                    Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

                                    ColumnLayout {
                                        id: detailCol
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        spacing: 10

                                        Rectangle { Layout.fillWidth: true; height: 1; color: Theme.borderSubtle }

                                        // Full Move Sequence + Turning Points
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 4
                                            Text { text: "FULL CONTINUATION"; color: Theme.textMuted; font.family: Theme.fontSans; font.pixelSize: 9; font.weight: Font.Bold; font.letterSpacing: 0.5 }
                                            Text {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                text: modelData.pvSanText || ""
                                                color: Theme.textSub
                                                font.family: Theme.fontMono
                                                font.pixelSize: 11
                                                wrapMode: Text.WordWrap
                                            }
                                            Flow {
                                                Layout.fillWidth: true
                                                visible: (modelData.turningPoints || []).length > 0
                                                spacing: 6
                                                Repeater {
                                                    model: modelData.turningPoints || []
                                                    delegate: Rectangle {
                                                        required property string modelData
                                                        implicitWidth: tpLbl.implicitWidth + 10
                                                        height: 20
                                                        radius: 5
                                                        color: Theme.surfaceRaised
                                                        border.width: 1
                                                        border.color: Theme.borderSubtle
                                                        Text {
                                                            id: tpLbl
                                                            anchors.centerIn: parent
                                                            text: modelData
                                                            color: Theme.text
                                                            font.family: Theme.fontMono
                                                            font.pixelSize: 10
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        // Piece & Square Valuation + Defense Map
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 12

                                            // Piece Valuation Column
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                Layout.alignment: Qt.AlignTop
                                                spacing: 4
                                                Text { text: "PIECE & SQUARE SCORES"; color: Theme.textMuted; font.family: Theme.fontSans; font.pixelSize: 9; font.weight: Font.Bold; font.letterSpacing: 0.5 }
                                                Repeater {
                                                    model: modelData.pieceScores || []
                                                    delegate: Rectangle {
                                                        required property var modelData
                                                        Layout.fillWidth: true
                                                        height: 24
                                                        radius: 6
                                                        clip: true
                                                        color: Theme.surfaceRaised
                                                        RowLayout {
                                                            anchors.fill: parent
                                                            anchors.leftMargin: 8
                                                            anchors.rightMargin: 8
                                                            spacing: 6
                                                            Text {
                                                                text: (modelData.side === "w" ? "W " : "B ") + modelData.piece + " " + modelData.sq
                                                                color: Theme.text
                                                                font.family: Theme.fontMono
                                                                font.pixelSize: 10
                                                                font.weight: Font.DemiBold
                                                            }
                                                            Text {
                                                                Layout.fillWidth: true
                                                                Layout.minimumWidth: 0
                                                                text: modelData.note || ""
                                                                color: Theme.textSub
                                                                font.family: Theme.fontSans
                                                                font.pixelSize: 10
                                                                elide: Text.ElideRight
                                                            }
                                                            Text {
                                                                readonly property real pb: modelData.posBonus || 0
                                                                text: modelData.total.toFixed(1) + " (" + (pb >= 0 ? "+" : "") + pb.toFixed(2) + ")"
                                                                color: pb >= 0.2 ? Theme.ok : (pb <= -0.15 ? Theme.dangerText : Theme.textSub)
                                                                font.family: Theme.fontMono
                                                                font.pixelSize: 10
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            // Defense & Attack Map Column
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                Layout.alignment: Qt.AlignTop
                                                spacing: 4
                                                Text { text: "DEFENSE & ATTACK MAP"; color: Theme.textMuted; font.family: Theme.fontSans; font.pixelSize: 9; font.weight: Font.Bold; font.letterSpacing: 0.5 }
                                                Repeater {
                                                    model: modelData.defenseMap || []
                                                    delegate: Rectangle {
                                                        required property var modelData
                                                        Layout.fillWidth: true
                                                        height: 24
                                                        radius: 6
                                                        clip: true
                                                        color: Theme.surfaceRaised
                                                        RowLayout {
                                                            anchors.fill: parent
                                                            anchors.leftMargin: 8
                                                            anchors.rightMargin: 8
                                                            spacing: 6
                                                            Text {
                                                                text: modelData.piece + " " + modelData.sq
                                                                color: modelData.status === "danger" ? Theme.dangerText : (modelData.status === "contested" ? Theme.warn : Theme.text)
                                                                font.family: Theme.fontMono
                                                                font.pixelSize: 10
                                                                font.weight: Font.DemiBold
                                                            }
                                                            Text {
                                                                Layout.fillWidth: true
                                                                Layout.minimumWidth: 0
                                                                text: "Def: " + ((modelData.defenders || []).length > 0 ? modelData.defenders.join(", ") : "None") +
                                                                      ((modelData.attackers || []).length > 0 ? (" • Atk: " + modelData.attackers.join(", ")) : "")
                                                                color: Theme.textSub
                                                                font.family: Theme.fontSans
                                                                font.pixelSize: 10
                                                                elide: Text.ElideRight
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        // Gains, Losses & Coordination
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 12
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                Layout.alignment: Qt.AlignTop
                                                spacing: 2
                                                Text { text: "GAINS & COORDINATION"; color: Theme.textMuted; font.family: Theme.fontSans; font.pixelSize: 9; font.weight: Font.Bold; font.letterSpacing: 0.5 }
                                                Repeater {
                                                    model: modelData.gains || []
                                                    delegate: Text {
                                                        required property string modelData
                                                        Layout.fillWidth: true
                                                        Layout.minimumWidth: 0
                                                        text: "+ " + modelData
                                                        color: Theme.ok
                                                        font.family: Theme.fontSans
                                                        font.pixelSize: 11
                                                        wrapMode: Text.WordWrap
                                                    }
                                                }
                                                Repeater {
                                                    model: modelData.coordination || []
                                                    delegate: Text {
                                                        required property var modelData
                                                        Layout.fillWidth: true
                                                        Layout.minimumWidth: 0
                                                        text: "• " + (modelData.text || "")
                                                        color: Theme.info
                                                        font.family: Theme.fontSans
                                                        font.pixelSize: 11
                                                        wrapMode: Text.WordWrap
                                                    }
                                                }
                                            }
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                Layout.alignment: Qt.AlignTop
                                                spacing: 2
                                                Text { text: "RISKS & END WEAKNESSES"; color: Theme.textMuted; font.family: Theme.fontSans; font.pixelSize: 9; font.weight: Font.Bold; font.letterSpacing: 0.5 }
                                                Repeater {
                                                    model: modelData.losses || []
                                                    delegate: Text {
                                                        required property string modelData
                                                        Layout.fillWidth: true
                                                        Layout.minimumWidth: 0
                                                        text: "- " + modelData
                                                        color: Theme.warn
                                                        font.family: Theme.fontSans
                                                        font.pixelSize: 11
                                                        wrapMode: Text.WordWrap
                                                    }
                                                }
                                                Repeater {
                                                    model: modelData.weaknesses || []
                                                    delegate: Text {
                                                        required property var modelData
                                                        Layout.fillWidth: true
                                                        Layout.minimumWidth: 0
                                                        text: "• " + (modelData.text || "")
                                                        color: modelData.kind === "hanging" ? Theme.dangerText : Theme.textSub
                                                        font.family: Theme.fontSans
                                                        font.pixelSize: 11
                                                        wrapMode: Text.WordWrap
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Empty State
                    Rectangle {
                        visible: !chess.deepData && !chess.deepBusy
                        Layout.fillWidth: true
                        implicitHeight: 220
                        radius: 12
                        clip: true
                        color: Theme.cardBg
                        border.width: 1
                        border.color: Theme.borderSubtle

                        ColumnLayout {
                            anchors.centerIn: parent
                            width: Math.min(420, parent.width - 48)
                            spacing: 10

                            SvgIcon {
                                Layout.alignment: Qt.AlignHCenter
                                sourceName: "flask"
                                iconSize: 28
                                color: Theme.textSub
                            }
                            Text {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: "No deep analysis run yet"
                                color: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: 15
                                font.weight: Font.DemiBold
                            }
                            Text {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.WordWrap
                                text: "Run a multi-scenario search up to the endgame to inspect likely continuations, weaknesses, piece coordination, and defense maps."
                                color: Theme.textSub
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                            }
                            CtrlBtn {
                                Layout.alignment: Qt.AlignHCenter
                                text: "Start Deep Analysis"
                                iconName: "flask"
                                ghost: false
                                enabled: chess.hasStockfish && !chess.deepBusy
                                onClicked: chess.requestDeepAnalyze()
                            }
                        }
                    }
                }
            }

            // ═══ PAGE 1.5: OPENING DICTIONARY (Searchable + 3 Difficulty Levels) ═
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 18
                spacing: 10
                visible: chess.activeSection === "openings"
                opacity: visible ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text { text: "Opening Dictionary"; color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 20; font.weight: Font.Bold }
                    Text {
                        Layout.fillWidth: true
                        text: (chess.openingMeta.count || 0) + " openings & variations • Source: " + (chess.openingMeta.source || "lichess-org/chess-openings (CC0)")
                        color: Theme.textSub
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        elide: Text.ElideRight
                    }
                }

                // Search + 3-Level Filter Bar
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Rectangle {
                        Layout.fillWidth: true
                        height: 32; radius: 8; clip: true
                        color: Theme.cardBg
                        border.width: 1
                        border.color: openingSearchInput.activeFocus ? Theme.accent : Theme.borderSubtle
                        Behavior on border.color { ColorAnimation { duration: 140 } }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 8
                            spacing: 6

                            SvgIcon { sourceName: "search"; iconSize: 13; color: openingSearchInput.activeFocus ? Theme.accent : Theme.textMuted }

                            AnimatedTextInput {
                                id: openingSearchInput
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                verticalAlignment: TextInput.AlignVCenter
                                selectByMouse: true
                                textColor: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                clip: true
                                onTextChanged: chess.searchOpenings(text, chess.openingLevel)
                                Text {
                                    anchors.fill: parent
                                    verticalAlignment: Text.AlignVCenter
                                    text: "Search opening, variation, or ECO (e.g. Sicilian, C50)..."
                                    color: Theme.textMuted
                                    font: openingSearchInput.font
                                    visible: openingSearchInput.text.length === 0
                                    elide: Text.ElideRight
                                }
                            }

                            SvgIcon {
                                visible: openingSearchInput.text.length > 0
                                sourceName: "close"
                                iconSize: 12
                                color: Theme.textMuted
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: openingSearchInput.text = ""
                                }
                            }
                        }
                    }

                    CtrlBtn { text: "All"; active: chess.openingLevel === "all"; onClicked: chess.searchOpenings(chess.openingQuery, "all", chess.openingSort) }
                    CtrlBtn { text: "Beginner"; active: chess.openingLevel === "beginner"; onClicked: chess.searchOpenings(chess.openingQuery, "beginner", chess.openingSort) }
                    CtrlBtn { text: "Ordinary"; active: chess.openingLevel === "ordinary"; onClicked: chess.searchOpenings(chess.openingQuery, "ordinary", chess.openingSort) }
                    CtrlBtn { text: "Advanced"; active: chess.openingLevel === "advanced"; onClicked: chess.searchOpenings(chess.openingQuery, "advanced", chess.openingSort) }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    SectionLabel {
                        Layout.topMargin: 0
                        text: "Showing " + (chess.openingResults ? chess.openingResults.length : 0) + " of " + chess.openingTotal + " openings"
                    }

                    Text {
                        text: "Sort:"
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                    }
                    CtrlBtn { height: 24; text: "Most Played"; iconName: "sparkles"; active: chess.openingSort === "popular"; onClicked: chess.searchOpenings(chess.openingQuery, chess.openingLevel, "popular") }
                    CtrlBtn { height: 24; text: "Level"; active: chess.openingSort === "level"; onClicked: chess.searchOpenings(chess.openingQuery, chess.openingLevel, "level") }
                    CtrlBtn { height: 24; text: "ECO"; active: chess.openingSort === "eco"; onClicked: chess.searchOpenings(chess.openingQuery, chess.openingLevel, "eco") }
                }

                // Dictionary Results List
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: 12
                    clip: true
                    color: Theme.cardBg
                    border.width: 1
                    border.color: Theme.borderSubtle

                    ListView {
                        id: openingList
                        anchors.fill: parent
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        model: chess.openingResults || []

                        delegate: Item {
                            id: opRow
                            required property int index
                            required property var modelData
                            readonly property color lvlColor: modelData.level === "beginner" ? Theme.ok : (modelData.level === "ordinary" ? Theme.info : Theme.warn)
                            readonly property string lvlLabel: modelData.level === "beginner" ? "Beginner" : (modelData.level === "ordinary" ? "Ordinary" : "Advanced")

                            width: openingList.width
                            height: 58
                            clip: true

                            Rectangle {
                                visible: opRow.index > 0
                                anchors.top: parent.top
                                anchors.left: parent.left
                                anchors.right: parent.right
                                height: 1
                                color: Theme.borderSubtle
                            }

                            Rectangle {
                                anchors.fill: parent
                                color: opMouse.containsMouse ? Theme.cardHover : "transparent"
                                Behavior on color { ColorAnimation { duration: 120 } }
                            }

                            MouseArea {
                                id: opMouse
                                anchors.fill: parent
                                hoverEnabled: true
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                spacing: 10

                                // ECO Badge
                                Rectangle {
                                    Layout.preferredWidth: 38
                                    height: 26
                                    radius: 7
                                    color: Theme.surfaceRaised
                                    border.width: 1
                                    border.color: Theme.borderSubtle
                                    Text {
                                        anchors.centerIn: parent
                                        text: opRow.modelData.eco || ""
                                        color: Theme.textSub
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    spacing: 2

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        Text {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            text: opRow.modelData.name || ""
                                            color: Theme.text
                                            font.family: Theme.fontSans
                                            font.pixelSize: 13
                                            font.weight: Font.Medium
                                            elide: Text.ElideRight
                                        }
                                        Rectangle {
                                            implicitWidth: lvlTxt.implicitWidth + 10
                                            height: 18
                                            radius: 9
                                            color: Qt.rgba(opRow.lvlColor.r, opRow.lvlColor.g, opRow.lvlColor.b, 0.14)
                                            border.width: 1
                                            border.color: Qt.rgba(opRow.lvlColor.r, opRow.lvlColor.g, opRow.lvlColor.b, 0.40)
                                            Text {
                                                id: lvlTxt
                                                anchors.centerIn: parent
                                                text: opRow.lvlLabel
                                                color: opRow.lvlColor
                                                font.family: Theme.fontSans
                                                font.pixelSize: 10
                                                font.weight: Font.DemiBold
                                            }
                                        }
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: (opRow.modelData.side === "w" ? "White" : "Black") + " • " + (opRow.modelData.varCount || 1) + " branches • " + (opRow.modelData.pgn || "")
                                        color: Theme.textMuted
                                        font.family: Theme.fontMono
                                        font.pixelSize: 10
                                        elide: Text.ElideRight
                                    }
                                }

                                CtrlBtn {
                                    text: "Practice"
                                    iconName: "play"
                                    onClicked: chess.startOpening(opRow.modelData.id)
                                }
                            }
                        }

                        Text {
                            anchors.centerIn: parent
                            visible: (chess.openingResults || []).length === 0
                            text: "No openings match your search"
                            color: Theme.textMuted
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                        }
                    }
                }
            }

            // ═══ PAGE 2: SAVED STATES (Settings Page Layout) ═════════════════
            Flickable {
                anchors.fill: parent
                anchors.margins: 18
                contentHeight: savedCol.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                visible: chess.activeSection === "saved"
                opacity: visible ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                ColumnLayout {
                    id: savedCol
                    width: parent.width
                    spacing: 10

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Text { text: "Saved States"; color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 20; font.weight: Font.Bold }
                        Text { text: "Snapshot current positions, restore saved games, or load a custom FEN string."; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 12; elide: Text.ElideRight; Layout.fillWidth: true }
                    }

                    SectionLabel { text: "Capture & Import" }

                    SettingGroup {
                        SettingRow {
                            showDivider: false
                            iconName: "archive"
                            title: "Save current board"
                            subtitle: "Store position, move history, and evaluation"

                            Rectangle {
                                Layout.preferredWidth: 190
                                Layout.preferredHeight: 30
                                height: 30; radius: 8; clip: true
                                color: Theme.surfaceRaised
                                border.width: 1
                                border.color: slotNameInput.activeFocus ? Theme.accent : Theme.borderSubtle
                                Behavior on border.color { ColorAnimation { duration: 140 } }

                                AnimatedTextInput {
                                    id: slotNameInput
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    verticalAlignment: TextInput.AlignVCenter
                                    selectByMouse: true
                                    textColor: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    clip: true
                                    onAccepted: {
                                        chess.saveSlot(slotNameInput.text);
                                        slotNameInput.text = "";
                                    }
                                    Text {
                                        anchors.fill: parent
                                        verticalAlignment: Text.AlignVCenter
                                        text: "Position name..."
                                        color: Theme.textMuted
                                        font: slotNameInput.font
                                        visible: slotNameInput.text.length === 0
                                        elide: Text.ElideRight
                                    }
                                }
                            }

                            CtrlBtn {
                                text: "Save"
                                iconName: "plus"
                                ghost: false
                                onClicked: {
                                    chess.saveSlot(slotNameInput.text);
                                    slotNameInput.text = "";
                                }
                            }
                        }

                        SettingRow {
                            iconName: "code"
                            title: "Load FEN position"
                            subtitle: chess.errorMessage !== "" ? chess.errorMessage : "Paste a standard FEN string to simulate any board"

                            Rectangle {
                                Layout.preferredWidth: 190
                                Layout.preferredHeight: 30
                                height: 30; radius: 8; clip: true
                                color: Theme.surfaceRaised
                                border.width: 1
                                border.color: fenInput.activeFocus ? Theme.accent : Theme.borderSubtle
                                Behavior on border.color { ColorAnimation { duration: 140 } }

                                AnimatedTextInput {
                                    id: fenInput
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    verticalAlignment: TextInput.AlignVCenter
                                    selectByMouse: true
                                    textColor: Theme.text
                                    font.family: Theme.fontMono
                                    font.pixelSize: 11
                                    clip: true
                                    onAccepted: {
                                        const cleaned = fenInput.text.trim();
                                        if (cleaned.length > 0) {
                                            root.selectedSq = "";
                                            root.userArrows = [];
                                            root.userCircles = [];
                                            root.showHint = false;
                                            chess.newGame(cleaned);
                                            fenInput.text = "";
                                            chess.activeSection = "play";
                                        }
                                    }
                                    Text {
                                        anchors.fill: parent
                                        verticalAlignment: Text.AlignVCenter
                                        text: "Paste FEN..."
                                        color: Theme.textMuted
                                        font: fenInput.font
                                        visible: fenInput.text.length === 0
                                        elide: Text.ElideRight
                                    }
                                }
                            }

                            CtrlBtn {
                                text: "Load"
                                iconName: "upload"
                                onClicked: {
                                    const cleaned = fenInput.text.trim();
                                    if (cleaned.length > 0) {
                                        root.selectedSq = "";
                                        root.userArrows = [];
                                        root.userCircles = [];
                                        root.showHint = false;
                                        chess.newGame(cleaned);
                                        fenInput.text = "";
                                        chess.activeSection = "play";
                                    }
                                }
                            }
                        }

                        SettingRow {
                            iconName: "file-text"
                            title: "Load PGN game"
                            subtitle: "Paste a full Chess.com / Lichess PGN to replay every move"

                            Rectangle {
                                Layout.preferredWidth: 220
                                Layout.preferredHeight: 62
                                height: 62; radius: 8; clip: true
                                color: Theme.surfaceRaised
                                border.width: 1
                                border.color: pgnInput.activeFocus ? Theme.accent : Theme.borderSubtle
                                Behavior on border.color { ColorAnimation { duration: 140 } }

                                Flickable {
                                    id: pgnFlick
                                    anchors.fill: parent
                                    anchors.margins: 6
                                    contentWidth: width
                                    contentHeight: Math.max(height, pgnInput.contentHeight)
                                    clip: true
                                    boundsBehavior: Flickable.StopAtBounds

                                    TextEdit {
                                        id: pgnInput
                                        width: pgnFlick.width
                                        height: Math.max(pgnFlick.height, contentHeight)
                                        wrapMode: TextEdit.Wrap
                                        selectByMouse: true
                                        color: Theme.text
                                        selectionColor: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.32)
                                        font.family: Theme.fontMono
                                        font.pixelSize: 10
                                        Text {
                                            anchors.fill: parent
                                            text: "Paste PGN..."
                                            color: Theme.textMuted
                                            font: pgnInput.font
                                            visible: pgnInput.text.length === 0
                                        }
                                    }
                                }
                            }

                            CtrlBtn {
                                text: "Load"
                                iconName: "upload"
                                ghost: false
                                onClicked: {
                                    const cleaned = pgnInput.text.trim();
                                    if (cleaned.length > 0) {
                                        root.selectedSq = "";
                                        root.userArrows = [];
                                        root.userCircles = [];
                                        root.showHint = false;
                                        chess.loadPgn(cleaned);
                                        pgnInput.text = "";
                                        chess.activeSection = "play";
                                    }
                                }
                            }
                        }
                    }

                    SectionLabel { text: "Saved Snapshots (" + (chess.savedSlots ? chess.savedSlots.length : 0) + ")" }

                    SettingGroup {
                        Repeater {
                            model: chess.savedSlots || []
                            delegate: SettingRow {
                                required property int index
                                required property var modelData
                                showDivider: index > 0
                                iconName: "chess"
                                title: modelData.name || "Saved Position"
                                subtitle: (modelData.turn === "w" ? "White" : "Black") + " • " + (modelData.moveCount || 0) + " moves • " + (modelData.evalLabel || "0.0") + " • " + (modelData.savedAt || "")

                                CtrlBtn {
                                    text: "Load"
                                    iconName: "upload"
                                    onClicked: {
                                        chess.loadSlot(modelData.id);
                                        chess.activeSection = "play";
                                    }
                                }
                                CtrlBtn {
                                    iconName: "trash"
                                    danger: true
                                    onClicked: chess.deleteSlot(modelData.id)
                                }
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                            implicitHeight: 68
                            visible: (chess.savedSlots || []).length === 0
                            Text {
                                anchors.centerIn: parent
                                text: "No saved board states yet"
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                            }
                        }
                    }
                }
            }

            // ═══ PAGE 3: ENGINE SETTINGS (100% SettingsView Pattern) ═════════
            Flickable {
                anchors.fill: parent
                anchors.margins: 18
                contentHeight: engineCol.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                visible: chess.activeSection === "engine"
                opacity: visible ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                ColumnLayout {
                    id: engineCol
                    width: parent.width
                    spacing: 10

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Text { text: "Engine & Simulator"; color: Theme.text; font.family: Theme.fontSans; font.pixelSize: 20; font.weight: Font.Bold }
                        Text { text: "Choose a difficulty preset, switch play modes, or fine-tune engine search depth."; color: Theme.textSub; font.family: Theme.fontSans; font.pixelSize: 12; elide: Text.ElideRight; Layout.fillWidth: true }
                    }

                    SectionLabel { text: "Difficulty & Mode Presets" }

                    GridLayout {
                        Layout.fillWidth: true
                        columns: 2
                        rowSpacing: 8
                        columnSpacing: 8

                        PresetCard {
                            title: "Casual"
                            subtitle: "Skill 3 • Forgiving play for relaxed games"
                            iconName: "chess"
                            active: root.activePresetId() === "casual"
                            onTriggered: chess.applyPreset("casual")
                        }
                        PresetCard {
                            title: "Club"
                            subtitle: "Skill 10 • Balanced tactical challenge"
                            iconName: "bolt"
                            active: root.activePresetId() === "club"
                            onTriggered: chess.applyPreset("club")
                        }
                        PresetCard {
                            title: "Master"
                            subtitle: "Skill 17 • Strong positional & tactical play"
                            iconName: "sparkles"
                            active: root.activePresetId() === "master"
                            onTriggered: chess.applyPreset("master")
                        }
                        PresetCard {
                            title: "Analysis Board"
                            subtitle: "Free play • Full-strength live evaluation"
                            iconName: "activity"
                            active: root.activePresetId() === "analysis"
                            onTriggered: chess.applyPreset("analysis")
                        }
                    }

                    SectionLabel { text: "Deep Thinking Presets" }

                    GridLayout {
                        Layout.fillWidth: true
                        columns: 3
                        rowSpacing: 8
                        columnSpacing: 8

                        PresetCard {
                            title: "Tactical Deep"
                            subtitle: "2.5s • 3 lines • 16 ply"
                            iconName: "bolt"
                            active: root.activeDeepPresetId() === "tactical"
                            onTriggered: chess.applyDeepPreset("tactical")
                        }
                        PresetCard {
                            title: "Grandmaster"
                            subtitle: "4.5s • 4 lines • 32 ply"
                            iconName: "sparkles"
                            active: root.activeDeepPresetId() === "grandmaster"
                            onTriggered: chess.applyDeepPreset("grandmaster")
                        }
                        PresetCard {
                            title: "Full Game"
                            subtitle: "6.0s • 4 lines • To end (60 ply)"
                            iconName: "flask"
                            active: root.activeDeepPresetId() === "fullgame"
                            onTriggered: chess.applyDeepPreset("fullgame")
                        }
                    }

                    SectionLabel { text: "General" }

                    SettingGroup {
                        SettingRow {
                            showDivider: false
                            iconName: "grid"
                            title: "Play Mode"
                            subtitle: "Play against the engine, local 2-player, or free analysis"

                            CtrlBtn { text: "vs Engine"; active: chess.playMode === "ai"; onClicked: chess.updatePrefs({ playMode: "ai" }) }
                            CtrlBtn { text: "Local 2P"; active: chess.playMode === "local"; onClicked: chess.updatePrefs({ playMode: "local" }) }
                            CtrlBtn { text: "Analysis"; active: chess.playMode === "analysis"; onClicked: chess.updatePrefs({ playMode: "analysis" }) }
                        }

                        SettingRow {
                            iconName: "chess"
                            title: "Your Side"
                            subtitle: "Piece color when playing against the engine"

                            CtrlBtn { text: "White"; active: chess.playerColor === "w"; onClicked: chess.updatePrefs({ playerColor: "w", boardFlipped: false }) }
                            CtrlBtn { text: "Black"; active: chess.playerColor === "b"; onClicked: chess.updatePrefs({ playerColor: "b", boardFlipped: true }) }
                        }

                        SettingRow {
                            iconName: "activity"
                            title: "Auto-Evaluate Moves"
                            subtitle: "Update win probability and best line after each move"

                            CtrlSwitch {
                                checked: chess.autoAnalyze
                                onToggled: nextVal => chess.updatePrefs({ autoAnalyze: nextVal })
                            }
                        }

                        SettingRow {
                            iconName: "refresh"
                            title: "Flip Board Orientation"
                            subtitle: "View the chessboard from Black's perspective"

                            CtrlSwitch {
                                checked: chess.boardFlipped
                                onToggled: nextVal => chess.updatePrefs({ boardFlipped: nextVal })
                            }
                        }
                    }

                    SectionLabel { text: "Chess.com Auto-Import" }

                    SettingGroup {
                        SettingRow {
                            showDivider: false
                            iconName: "globe"
                            title: "Auto-Import Finished Games"
                            subtitle: chess.chessComError !== ""
                                ? chess.chessComError
                                : (chess.chessComStatus !== ""
                                    ? chess.chessComStatus
                                    : "Open Dynamic Island, import PGN, and grade automatically after each game")

                            CtrlSwitch {
                                checked: chess.chessComAutoImport
                                onToggled: nextVal => chess.saveChessComConfig(chessComUserInput.text, nextVal)
                            }
                        }

                        SettingRow {
                            iconName: "grid"
                            title: "Show Board After Finishing a Game"
                            subtitle: "Automatically open the Chess board in Dynamic Island when a game is imported"

                            CtrlSwitch {
                                checked: chess.chessComOpenBoard
                                onToggled: nextVal => chess.updatePrefs({ chessComOpenBoard: nextVal })
                            }
                        }

                        SettingRow {
                            iconName: "chess"
                            title: "Chess.com Username"
                            subtitle: "Public profile username used to watch finished games"

                            Rectangle {
                                width: 170
                                height: 30
                                radius: 8
                                clip: true
                                color: Theme.surfaceRaised
                                border.width: 1
                                border.color: chessComUserInput.activeFocus
                                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.55)
                                    : Theme.borderSubtle
                                Behavior on border.color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }

                                AnimatedTextInput {
                                    id: chessComUserInput
                                    anchors.fill: parent
                                    anchors.leftMargin: 9
                                    anchors.rightMargin: 9
                                    verticalAlignment: TextInput.AlignVCenter
                                    text: chess.chessComUsername
                                    textColor: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    clip: true
                                    onAccepted: chess.saveChessComConfig(text, chess.chessComAutoImport)

                                    Text {
                                        anchors.fill: parent
                                        verticalAlignment: Text.AlignVCenter
                                        text: "username"
                                        color: Theme.textMuted
                                        font: chessComUserInput.font
                                        visible: chessComUserInput.text.length === 0
                                        elide: Text.ElideRight
                                    }
                                }
                            }

                            CtrlBtn {
                                text: "Save"
                                active: chessComUserInput.text.trim() !== chess.chessComUsername
                                onClicked: chess.saveChessComConfig(chessComUserInput.text, chessComUserInput.text.trim() !== "" ? true : chess.chessComAutoImport)
                            }

                            CtrlBtn {
                                text: chess.chessComPolling ? "Syncing..." : "Import Latest"
                                enabled: !chess.chessComPolling && chessComUserInput.text.trim() !== ""
                                onClicked: {
                                    if (chessComUserInput.text.trim() !== chess.chessComUsername) {
                                        chess.saveChessComConfig(chessComUserInput.text, chess.chessComAutoImport);
                                    }
                                    chess.pollChessCom(true);
                                }
                            }
                        }

                        SettingRow {
                            iconName: "layers"
                            title: "Instant Browser Bridge (Optional)"
                            subtitle: "Skips Chess.com API cache (<1s import). Open brave://extensions, turn on Developer mode, click Load unpacked, and paste the copied folder path."

                            CtrlBtn {
                                text: "Copy Path"
                                onClicked: chess.copyExtensionPath()
                            }

                            CtrlBtn {
                                text: "Open Folder"
                                onClicked: chess.openExtensionFolder()
                            }
                        }
                    }

                    AdvancedSection {
                        SettingRow {
                            showDivider: false
                            iconName: "sliders"
                            title: "Engine Skill Level"
                            subtitle: "Raw engine strength from 0 (beginner) to 20 (maximum)"

                            CtrlSlider {
                                from: 0
                                to: 20
                                stepSize: 1
                                value: chess.skillLevel
                                unit: " / 20"
                                onMoved: v => chess.updatePrefs({ skillLevel: v })
                            }
                        }

                        SettingRow {
                            iconName: "clock"
                            title: "Search Think Time"
                            subtitle: "Time allocated per engine move and evaluation pass"

                            CtrlSlider {
                                from: 100
                                to: 2500
                                stepSize: 100
                                value: chess.thinkTimeMs
                                unit: " ms"
                                onMoved: v => chess.updatePrefs({ thinkTimeMs: v })
                            }
                        }

                        SettingRow {
                            iconName: "flask"
                            title: "Deep Root Search Time"
                            subtitle: "Initial deep MultiPV search duration before rolling out scenarios"

                            CtrlSlider {
                                from: 1000
                                to: 12000
                                stepSize: 500
                                value: chess.deepThinkMs
                                unit: " ms"
                                onMoved: v => chess.updatePrefs({ deepThinkMs: v })
                            }
                        }

                        SettingRow {
                            iconName: "layers"
                            title: "Deep Scenario Branches"
                            subtitle: "Number of highest-likelihood continuations to forecast"

                            CtrlSlider {
                                from: 2
                                to: 5
                                stepSize: 1
                                value: chess.deepScenarios
                                unit: " lines"
                                onMoved: v => chess.updatePrefs({ deepScenarios: v })
                            }
                        }

                        SettingRow {
                            iconName: "activity"
                            title: "Deep Rollout Horizon"
                            subtitle: "Maximum plies simulated forward per scenario (up to endgame)"

                            CtrlSlider {
                                from: 8
                                to: 80
                                stepSize: 4
                                value: chess.deepHorizonPly
                                unit: " ply"
                                onMoved: v => chess.updatePrefs({ deepHorizonPly: v })
                            }
                        }

                        SettingRow {
                            iconName: "clock"
                            title: "Deep Rollout Chunk Time"
                            subtitle: "Engine budget per continuation chunk during full-game rollout"

                            CtrlSlider {
                                from: 150
                                to: 800
                                stepSize: 50
                                value: chess.deepRolloutMs
                                unit: " ms"
                                onMoved: v => chess.updatePrefs({ deepRolloutMs: v })
                            }
                        }
                    }
                }
            }
        }
    }

    // ─── Root-Hoisted Pawn Promotion Modal (z >= 80) ──────────────────────────
    Rectangle {
        anchors.fill: parent
        z: 85
        visible: root.promoModalOpen
        color: Qt.rgba(Theme.pillBg.r, Theme.pillBg.g, Theme.pillBg.b, 0.72)
        opacity: visible ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

        MouseArea {
            anchors.fill: parent
            onClicked: root.promoModalOpen = false
        }

        Rectangle {
            anchors.centerIn: parent
            width: 280
            height: 136
            radius: 14
            clip: true
            color: Theme.surfaceBg
            border.width: 1
            border.color: Theme.borderSubtle

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 12

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: "Promote Pawn"
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                }

                RowLayout {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 8

                    Repeater {
                        model: ["q", "r", "b", "n"]
                        delegate: CtrlBtn {
                            required property string modelData
                            text: modelData.toUpperCase()
                            implicitWidth: 48
                            height: 44
                            onClicked: {
                                root.promoModalOpen = false;
                                const fr = root.promoFromSq;
                                const to = root.promoToSq;
                                root.selectedSq = "";
                                chess.makeMove(fr, to, modelData);
                            }
                        }
                    }
                }
            }
        }
    }
}
