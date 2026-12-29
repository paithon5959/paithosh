import QtQuick
import QtQuick.Layouts
import qs
import qs.components
import qs.components.common
import qs.components.ui as UI
import "game2048.js" as Game

FocusScope {
    id: root

    required property var shellState
    required property var api
    required property var moduleService
    required property string moduleDir

    implicitWidth: 420
    implicitHeight: 580
    focus: true

    property var tiles: []
    property int score: 0
    property int bestScore: 0
    property bool gameOver: false
    property bool hasWon: false
    property bool keepPlaying: false
    property var prevTiles: null
    property int prevScore: 0

    readonly property bool overlayActive: root.gameOver || (root.hasWon && !root.keepPlaying)
    readonly property int slideDuration: Theme.animMs(135, 65)

    // Sync JS tiles array into ListModel by stable tileId so Behavior on x/y slides smoothly
    function syncModel(nextTiles) {
        var seen = {};
        var i;

        for (i = 0; i < nextTiles.length; i++) {
            var t = nextTiles[i];
            seen[t.id] = true;
            var foundIdx = -1;
            for (var j = 0; j < tileModel.count; j++) {
                if (tileModel.get(j).tileId === t.id) {
                    foundIdx = j;
                    break;
                }
            }
            if (foundIdx >= 0) {
                tileModel.setProperty(foundIdx, "row", t.row);
                tileModel.setProperty(foundIdx, "col", t.col);
                tileModel.setProperty(foundIdx, "value", t.value);
                tileModel.setProperty(foundIdx, "merged", !!t.merged);
                tileModel.setProperty(foundIdx, "removing", !!t.removing);
            } else {
                tileModel.append({
                    tileId: t.id,
                    value: t.value,
                    row: t.row,
                    col: t.col,
                    merged: !!t.merged,
                    isNew: !!t.isNew,
                    removing: !!t.removing
                });
            }
        }

        for (i = tileModel.count - 1; i >= 0; i--) {
            if (!seen[tileModel.get(i).tileId]) {
                tileModel.remove(i);
            }
        }
    }

    function cleanupRemoved() {
        for (var i = tileModel.count - 1; i >= 0; i--) {
            if (tileModel.get(i).removing) {
                tileModel.remove(i);
            }
        }
        var kept = [];
        for (var j = 0; j < tiles.length; j++) {
            if (!tiles[j].removing) {
                kept.push(tiles[j]);
            }
        }
        tiles = kept;
    }

    function startNew() {
        cleanupTimer.stop();
        var state = Game.newGame();
        tiles = state.tiles;
        tileModel.clear();
        syncModel(tiles);
        score = state.score;
        gameOver = false;
        hasWon = false;
        keepPlaying = false;
        prevTiles = null;
        prevScore = 0;
        Qt.callLater(function() { root.forceActiveFocus(); });
    }

    function undoMove() {
        if (!prevTiles) return;
        cleanupTimer.stop();
        tiles = prevTiles;
        tileModel.clear();
        syncModel(tiles);
        score = prevScore;
        gameOver = false;
        prevTiles = null;
        prevScore = 0;
        if (api && api.playSound) api.playSound("key");
        root.forceActiveFocus();
    }

    function doMove(dir) {
        if (gameOver) return;
        if (hasWon && !keepPlaying) return;

        // Flush any pending merged source tiles before starting the next move
        if (cleanupTimer.running) {
            cleanupTimer.stop();
            cleanupRemoved();
        }

        var snapshot = Game.cloneTiles(tiles);
        var res = Game.move(tiles, dir);
        if (!res.moved) return;

        prevTiles = snapshot;
        prevScore = score;
        tiles = res.tiles;
        syncModel(tiles);
        if (res.removedIds.length > 0) {
            cleanupTimer.restart();
        }

        score += res.gained;
        if (score > bestScore) bestScore = score;
        if (res.won && !hasWon) hasWon = true;
        gameOver = res.over;
        if (api && api.playSound) api.playSound("key");
    }

    // Opaque theme-derived tile colors so sliding tiles cleanly occlude empty slots
    function tileBg(v) {
        if (v === 2) return Theme.surfaceRaised;
        if (v === 4) return Qt.tint(Theme.surfaceRaised, Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.10));
        if (v === 8) return Qt.tint(Theme.surfaceRaised, Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.24));
        if (v === 16) return Qt.tint(Theme.surfaceRaised, Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.36));
        if (v === 32) return Qt.tint(Theme.surfaceRaised, Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.48));
        if (v === 64) return Qt.tint(Theme.surfaceRaised, Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.60));
        if (v === 128) return Qt.tint(Theme.surfaceRaised, Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.72));
        if (v === 256) return Qt.tint(Theme.surfaceRaised, Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.82));
        if (v === 512) return Qt.tint(Theme.surfaceRaised, Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.90));
        if (v === 1024) return Qt.tint(Theme.surfaceRaised, Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.95));
        return Theme.accent;
    }

    function tileBorder(v) {
        if (v === 2 || v === 4) return Theme.borderSubtle;
        if (v >= 2048) return Theme.accent;
        return Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42);
    }

    function tileFg(v) {
        if (v >= 256) return Theme.accentFg;
        return Theme.text;
    }

    function tileFontSize(v) {
        if (v >= 1024) return 20;
        if (v >= 128) return 24;
        return 27;
    }

    ListModel {
        id: tileModel
    }

    Timer {
        id: cleanupTimer
        interval: root.slideDuration + 20
        repeat: false
        onTriggered: root.cleanupRemoved()
    }

    Component.onCompleted: startNew()
    onVisibleChanged: {
        if (visible) Qt.callLater(function() { root.forceActiveFocus(); });
    }
    Component.onDestruction: cleanupTimer.stop()

    Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Escape) {
            if (root.api && root.api.closeModule) root.api.closeModule("game2048");
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_Left || event.key === Qt.Key_A) {
            doMove("left");
            event.accepted = true;
        } else if (event.key === Qt.Key_Right || event.key === Qt.Key_D) {
            doMove("right");
            event.accepted = true;
        } else if (event.key === Qt.Key_Up || event.key === Qt.Key_W) {
            doMove("up");
            event.accepted = true;
        } else if (event.key === Qt.Key_Down || event.key === Qt.Key_S) {
            doMove("down");
            event.accepted = true;
        } else if (event.key === Qt.Key_Z && (event.modifiers & Qt.ControlModifier)) {
            undoMove();
            event.accepted = true;
        } else if (event.key === Qt.Key_R) {
            startNew();
            event.accepted = true;
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.surfaceBg
        clip: true

        MouseArea {
            anchors.fill: parent
            z: -1
            cursorShape: Qt.ArrowCursor
            onClicked: root.forceActiveFocus()
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 14
            spacing: 12

            // Canonical Paithosh App Header
            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Rectangle {
                    Layout.preferredWidth: 34
                    Layout.preferredHeight: 34
                    radius: 17
                    color: Theme.accent

                    SvgIcon {
                        anchors.centerIn: parent
                        sourceName: "game2048"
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
                        text: "2048"
                        font.family: Theme.fontSans
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        color: Theme.text
                        elide: Text.ElideRight
                    }

                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: "Puzzle • Keyboard-first"
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        color: Theme.textSub
                        elide: Text.ElideRight
                    }
                }

                // Score & Best chips
                Rectangle {
                    implicitWidth: 64
                    implicitHeight: 38
                    radius: Theme.radiusControl
                    color: Theme.cardBg
                    border.width: 1
                    border.color: Theme.borderSubtle
                    clip: true

                    Column {
                        anchors.centerIn: parent
                        spacing: 1
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "SCORE"
                            font.family: Theme.fontSans
                            font.pixelSize: 9
                            font.letterSpacing: 0.5
                            font.weight: Font.DemiBold
                            color: Theme.textMuted
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: String(root.score)
                            font.family: Theme.fontMono
                            font.pixelSize: 13
                            font.weight: Font.Bold
                            color: Theme.text
                        }
                    }
                }

                Rectangle {
                    implicitWidth: 64
                    implicitHeight: 38
                    radius: Theme.radiusControl
                    color: Theme.cardBg
                    border.width: 1
                    border.color: Theme.borderSubtle
                    clip: true

                    Column {
                        anchors.centerIn: parent
                        spacing: 1
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "BEST"
                            font.family: Theme.fontSans
                            font.pixelSize: 9
                            font.letterSpacing: 0.5
                            font.weight: Font.DemiBold
                            color: Theme.textMuted
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: String(root.bestScore)
                            font.family: Theme.fontMono
                            font.pixelSize: 13
                            font.weight: Font.Bold
                            color: Theme.accent
                        }
                    }
                }
            }

            // Game board container — always square and strictly contained
            Item {
                id: boardSlot
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: 160

                Rectangle {
                    id: board
                    readonly property real side: Math.max(0, Math.min(boardSlot.width, boardSlot.height))
                    readonly property real pad: 8
                    readonly property real gap: 8
                    readonly property real cellSize: Math.max(0, (side - pad * 2 - gap * 3) / 4)

                    width: side
                    height: side
                    anchors.centerIn: parent
                    radius: Theme.radiusCard
                    color: Theme.cardBg
                    border.width: 1
                    border.color: Theme.borderSubtle
                    clip: true

                    // Static empty cell slots
                    Grid {
                        anchors.fill: parent
                        anchors.margins: board.pad
                        columns: 4
                        rows: 4
                        spacing: board.gap

                        Repeater {
                            model: 16
                            delegate: Rectangle {
                                width: board.cellSize
                                height: board.cellSize
                                radius: Math.max(4, Theme.radiusCard - 4)
                                color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.045)
                            }
                        }
                    }

                    // Sliding foreground tiles
                    Item {
                        anchors.fill: parent
                        anchors.margins: board.pad

                        Repeater {
                            model: tileModel
                            delegate: Rectangle {
                                id: tileItem
                                required property int tileId
                                required property int value
                                required property int row
                                required property int col
                                required property bool merged
                                required property bool isNew
                                required property bool removing

                                width: board.cellSize
                                height: board.cellSize
                                x: col * (board.cellSize + board.gap)
                                y: row * (board.cellSize + board.gap)
                                z: removing ? 1 : (merged ? 3 : 2)
                                radius: Math.max(4, Theme.radiusCard - 4)
                                color: root.tileBg(value)
                                border.width: 1
                                border.color: root.tileBorder(value)
                                clip: true
                                opacity: removing ? 0.0 : 1.0
                                scale: 1.0

                                Behavior on x {
                                    NumberAnimation {
                                        duration: root.slideDuration
                                        easing.type: Easing.OutCubic
                                    }
                                }
                                Behavior on y {
                                    NumberAnimation {
                                        duration: root.slideDuration
                                        easing.type: Easing.OutCubic
                                    }
                                }
                                Behavior on opacity {
                                    NumberAnimation {
                                        duration: Theme.animMs(110, 50)
                                        easing.type: Easing.OutCubic
                                    }
                                }
                                Behavior on color {
                                    ColorAnimation {
                                        duration: Theme.animMs(140, 60)
                                        easing.type: Easing.OutCubic
                                    }
                                }

                                SequentialAnimation {
                                    id: popAnim
                                    NumberAnimation {
                                        target: tileItem
                                        property: "scale"
                                        from: tileItem.isNew ? 0.45 : 1.0
                                        to: tileItem.isNew ? 1.0 : 1.12
                                        duration: Theme.animMs(tileItem.isNew ? 160 : 85, 50)
                                        easing.type: Theme.reduceMotion ? Easing.OutCubic : Easing.OutBack
                                        easing.overshoot: Theme.reduceMotion ? 0.0 : Theme.springOvershoot
                                    }
                                    NumberAnimation {
                                        target: tileItem
                                        property: "scale"
                                        to: 1.0
                                        duration: Theme.animMs(95, 50)
                                        easing.type: Easing.OutCubic
                                    }
                                }

                                Component.onCompleted: {
                                    if (tileItem.isNew && !Theme.reduceMotion) {
                                        popAnim.restart();
                                    }
                                }

                                onMergedChanged: {
                                    if (merged && !Theme.reduceMotion) {
                                        popAnim.restart();
                                    }
                                }

                                Text {
                                    anchors.centerIn: parent
                                    text: String(tileItem.value)
                                    color: root.tileFg(tileItem.value)
                                    font.family: Theme.fontMono
                                    font.pixelSize: root.tileFontSize(tileItem.value)
                                    font.weight: Font.Bold
                                }
                            }
                        }
                    }

                    // Animated state overlay (Zero instant mount/unmount)
                    Rectangle {
                        id: stateOverlay
                        anchors.fill: parent
                        radius: board.radius
                        color: Qt.rgba(Theme.surfaceBg.r, Theme.surfaceBg.g, Theme.surfaceBg.b, 0.86)
                        opacity: root.overlayActive ? 1.0 : 0.0
                        visible: opacity > 0.01
                        z: 10
                        clip: true

                        Behavior on opacity {
                            NumberAnimation {
                                duration: Theme.smoothMs
                                easing.type: Easing.OutCubic
                            }
                        }

                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 12

                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: root.gameOver ? "Game Over" : "2048 Reached"
                                font.family: Theme.fontSans
                                font.pixelSize: 17
                                font.weight: Font.Bold
                                color: Theme.text
                            }

                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: "Score " + root.score
                                font.family: Theme.fontMono
                                font.pixelSize: 12
                                color: Theme.textSub
                            }

                            RowLayout {
                                Layout.alignment: Qt.AlignHCenter
                                spacing: 8

                                UI.Button {
                                    visible: root.hasWon && !root.keepPlaying && !root.gameOver
                                    variant: "primary"
                                    text: "Keep Going"
                                    onClicked: {
                                        root.keepPlaying = true;
                                        root.forceActiveFocus();
                                    }
                                }

                                UI.Button {
                                    variant: root.gameOver ? "primary" : "secondary"
                                    text: "New Game"
                                    onClicked: root.startNew()
                                }
                            }
                        }
                    }
                }
            }

            // Action row
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                UI.Button {
                    Layout.fillWidth: true
                    fillWidth: true
                    variant: "secondary"
                    iconName: "arrow-left"
                    text: "Undo"
                    enabled: root.prevTiles !== null
                    onClicked: root.undoMove()
                }

                UI.Button {
                    Layout.fillWidth: true
                    fillWidth: true
                    variant: "primary"
                    text: "New Game"
                    onClicked: root.startNew()
                }
            }

            // Compact mono keycap hint
            Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                horizontalAlignment: Text.AlignHCenter
                text: "WASD / Arrows  •  Ctrl+Z Undo  •  R Reset"
                font.family: Theme.fontMono
                font.pixelSize: 10
                color: Theme.textMuted
                elide: Text.ElideRight
            }
        }
    }
}
