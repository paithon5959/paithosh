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
    property bool savedFlash: false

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

    Keys.onEscapePressed: event => {
        if (root.promoModalOpen) {
            root.promoModalOpen = false;
            event.accepted = true;
        } else if (root.selectedSq !== "") {
            root.selectedSq = "";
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

    // ─── Main Two-Pane Shell (Unified with SettingsView) ─────────────────────
    RowLayout {
        anchors.fill: parent
        spacing: 0

        // Left Sidebar (Theme.pillBg + concentric Island/Detached corners)
        Rectangle {
            Layout.preferredWidth: 212
            Layout.fillHeight: true
            color: Theme.pillBg
            bottomLeftRadius: root.isDetached ? 13 : (root.isIslandTop ? 17 : 0)
            topLeftRadius: root.isIslandBottom ? 17 : 0
            clip: true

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
                anchors.margins: 12
                spacing: 10

                // Settings-style Identity Header
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    Rectangle {
                        width: 34; height: 34; radius: 17
                        color: Theme.accent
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
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 1
                        Text {
                            Layout.fillWidth: true
                            text: "Chess"
                            font.family: Theme.fontSans
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            color: Theme.text
                            elide: Text.ElideRight
                        }
                        Text {
                            Layout.fillWidth: true
                            text: (chess.playMode === "ai" ? "vs Engine" : (chess.playMode === "local" ? "Local 2P" : "Analysis")) + " • " + chess.history.length + " ply"
                            font.family: Theme.fontMono
                            font.pixelSize: 10
                            color: Theme.textSub
                            elide: Text.ElideRight
                        }
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: Theme.borderSubtle }

                // Navigation List (matching Settings nav rows)
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Repeater {
                        model: [
                            { id: "play", label: "Board", icon: "grid" },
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
                            scale: navMouse.pressed ? 0.97 : 1.0

                            Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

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
                                anchors.leftMargin: 12
                                anchors.rightMargin: 10
                                spacing: 10

                                SvgIcon {
                                    sourceName: navItem.modelData.icon
                                    iconSize: 15
                                    color: navItem.isActive ? Theme.accent : Theme.textSub
                                    Behavior on color { ColorAnimation { duration: 140 } }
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
                                }
                                Rectangle {
                                    visible: navItem.modelData.id === "saved" && chess.savedSlots.length > 0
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
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 8

                        SvgIcon {
                            sourceName: chess.hasStockfish ? "cpu" : "alert-triangle"
                            iconSize: 14
                            color: chess.hasStockfish ? Theme.textSub : Theme.warn
                        }
                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: chess.hasStockfish ? "Analysis engine ready" : "Local board only"
                            color: chess.hasStockfish ? Theme.textSub : Theme.warn
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            elide: Text.ElideRight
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
                anchors.margins: 14
                spacing: 12
                visible: chess.activeSection === "play"
                opacity: visible ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                // Vertical Evaluation Gauge
                ColumnLayout {
                    Layout.fillHeight: true
                    Layout.preferredWidth: 26
                    spacing: 5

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

                            on_Dep1Changed: requestPaint()
                            on_Dep2Changed: requestPaint()
                            on_Dep3Changed: requestPaint()
                            on_Dep4Changed: requestPaint()
                            on_Dep5Changed: requestPaint()
                            on_Dep6Changed: requestPaint()
                            on_Dep7Changed: requestPaint()
                            on_Dep8Changed: requestPaint()
                            onWidthChanged: requestPaint()

                            function drawArrow(ctx, fromSq, toSq, colorStr, lineW) {
                                const a = root.sqToVisualRC(fromSq);
                                const b = root.sqToVisualRC(toSq);
                                if (!a || !b) return;
                                const s = boardWrap.sqSize;
                                const x1 = (a.vc + 0.5) * s;
                                const y1 = (a.vr + 0.5) * s;
                                const x2 = (b.vc + 0.5) * s;
                                const y2 = (b.vr + 0.5) * s;
                                const ang = Math.atan2(y2 - y1, x2 - x1);
                                const headLen = Math.max(11, s * 0.30);
                                const ex = x2 - Math.cos(ang) * (headLen * 0.62);
                                const ey = y2 - Math.sin(ang) * (headLen * 0.62);

                                ctx.save();
                                // 1. Soft outer halo
                                ctx.strokeStyle = colorStr;
                                ctx.globalAlpha = 0.20;
                                ctx.lineWidth = lineW + 5;
                                ctx.lineCap = "round";
                                ctx.beginPath();
                                ctx.moveTo(x1, y1);
                                ctx.lineTo(ex, ey);
                                ctx.stroke();

                                // 2. Core shaft
                                ctx.globalAlpha = 0.92;
                                ctx.lineWidth = lineW;
                                ctx.beginPath();
                                ctx.moveTo(x1, y1);
                                ctx.lineTo(ex, ey);
                                ctx.stroke();

                                // 3. Subtle dashed inner texture core
                                ctx.strokeStyle = Theme.accentFg;
                                ctx.globalAlpha = 0.28;
                                ctx.lineWidth = Math.max(1.2, lineW * 0.26);
                                ctx.setLineDash([5, 5]);
                                ctx.beginPath();
                                ctx.moveTo(x1, y1);
                                ctx.lineTo(ex, ey);
                                ctx.stroke();
                                ctx.setLineDash([]);

                                // 4. Origin anchor dot
                                ctx.fillStyle = colorStr;
                                ctx.globalAlpha = 0.95;
                                ctx.beginPath();
                                ctx.arc(x1, y1, lineW * 0.62, 0, Math.PI * 2);
                                ctx.fill();

                                // 5. Sleek notched chevron arrowhead
                                const notchX = x2 - Math.cos(ang) * (headLen * 0.52);
                                const notchY = y2 - Math.sin(ang) * (headLen * 0.52);
                                ctx.lineJoin = "round";
                                ctx.beginPath();
                                ctx.moveTo(x2, y2);
                                ctx.lineTo(x2 - headLen * Math.cos(ang - Math.PI / 5.5), y2 - headLen * Math.sin(ang - Math.PI / 5.5));
                                ctx.lineTo(notchX, notchY);
                                ctx.lineTo(x2 - headLen * Math.cos(ang + Math.PI / 5.5), y2 - headLen * Math.sin(ang + Math.PI / 5.5));
                                ctx.closePath();
                                ctx.fill();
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
                                            ? Qt.rgba(Theme.ok.r, Theme.ok.g, Theme.ok.b, 0.82)
                                            : (c.rank === 2 ? Qt.rgba(Theme.info.r, Theme.info.g, Theme.info.b, 0.62)
                                                            : Qt.rgba(Theme.textSub.r, Theme.textSub.g, Theme.textSub.b, 0.45));
                                        const lw = (c.rank === 1) ? Math.max(5, s * 0.14) : Math.max(3.5, s * 0.10);
                                        drawArrow(ctx, c.uci.slice(0, 2), c.uci.slice(2, 4), col, lw);
                                    }
                                }

                                // 3. User Right-Click Concentric Reticles
                                for (let i = 0; i < root.userCircles.length; i++) {
                                    drawReticle(ctx, root.userCircles[i], Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 1.0));
                                }

                                // 4. User Right-Click Arrows
                                for (let i = 0; i < root.userArrows.length; i++) {
                                    const a = root.userArrows[i];
                                    drawArrow(ctx, a.from, a.to, Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.82), Math.max(4.5, s * 0.12));
                                }

                                // 5. Live Right-Drag Preview
                                if (root.rDragFrom && root.rDragTo && root.rDragFrom !== root.rDragTo) {
                                    drawArrow(ctx, root.rDragFrom, root.rDragTo, Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.55), Math.max(4.5, s * 0.12));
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
                                    spacing: 8

                                    readonly property var wMove: chess.history[index * 2]
                                    readonly property var bMove: (index * 2 + 1 < chess.history.length) ? chess.history[index * 2 + 1] : null

                                    Text {
                                        Layout.preferredWidth: 24
                                        text: (index + 1) + "."
                                        color: Theme.textMuted
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: wMove ? wMove.san : ""
                                        color: Theme.text
                                        font.family: Theme.fontMono
                                        font.pixelSize: 12
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: bMove ? bMove.san : ""
                                        color: Theme.textSub
                                        font.family: Theme.fontMono
                                        font.pixelSize: 12
                                        elide: Text.ElideRight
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
                            Layout.columnSpan: 2
                            fillWidth: true
                            text: root.savedFlash ? "State Saved" : "Save State"
                            iconName: root.savedFlash ? "check" : "download"
                            active: root.savedFlash
                            onClicked: {
                                chess.saveSlot("");
                                root.savedFlash = true;
                                savedFlashTimer.restart();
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
                            subtitle: "Paste a standard FEN string to simulate any board"

                            Rectangle {
                                Layout.preferredWidth: 190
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
                                    textColor: Theme.text
                                    font.family: Theme.fontMono
                                    font.pixelSize: 11
                                    clip: true
                                    onAccepted: {
                                        if (fenInput.text.trim().length > 0) {
                                            chess.newGame(fenInput.text.trim());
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
                                    if (fenInput.text.trim().length > 0) {
                                        chess.newGame(fenInput.text.trim());
                                        fenInput.text = "";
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
