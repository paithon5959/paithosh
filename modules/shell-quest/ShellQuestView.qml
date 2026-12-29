import QtQuick
import QtQuick.Layouts
import qs
import qs.components
import qs.components.common
import qs.components.ui as UI
import "pq.js" as PQ

FocusScope {
    id: root

    required property var shellState
    required property var api
    required property var moduleService
    required property string moduleDir

    implicitWidth: 820
    implicitHeight: 600
    focus: true

    readonly property var svc: root.moduleService
    readonly property bool running: svc ? svc.running : true
    readonly property int curDay: svc ? svc.day : 1
    readonly property int curHour: svc ? svc.hour : 6
    readonly property string curPhase: svc ? svc.currentPhase : "Adventure"
    readonly property string clockText: "D" + curDay + " " + (curHour < 10 ? "0" : "") + curHour + ":00"
    property string activeTab: "quest" // "quest" | "map" | "skills" | "shop" | "formula" | "settings"
    readonly property var hero: svc ? svc.hero : PQ.createHero()

    // User-editable multi-point curve (sorted by x between fixed P0=(0,0.15) and P_end=(1,0.85))
    readonly property var controlPoints: svc ? svc.controlPoints : [
        { x: 0.28, y: 0.38 },
        { x: 0.65, y: 0.72 }
    ]
    property int draggingIndex: -1
    property int applyCooldown: 0
    property string formulaFeedback: ""
    property bool formulaOk: false

    readonly property var mapZones: svc ? svc.mapZones : PQ.MAP_ZONES
    readonly property string prevZoneId: svc ? svc.prevZoneId : "town"
    property real routePhase: 0

    readonly property var currentZone: {
        for (var i = 0; i < root.mapZones.length; i++) {
            if (root.mapZones[i].id === root.hero.zoneId) return root.mapZones[i];
        }
        return root.mapZones[0];
    }

    function zoneById(id) {
        for (var i = 0; i < root.mapZones.length; i++) {
            if (root.mapZones[i].id === id) return root.mapZones[i];
        }
        return root.mapZones[0];
    }

    function setControlPoints(next) {
        if (svc) svc.controlPoints = next;
    }

    function regenerateMap() {
        if (svc) svc.regenerateMap();
        if (mapEdgeCanvas) mapEdgeCanvas.requestPaint();
        if (api && api.playSound) api.playSound("key");
    }

    function allCurvePoints() {
        var pts = [{ x: 0.0, y: 0.15 }];
        var sorted = root.controlPoints.slice().sort(function(a, b) { return a.x - b.x; });
        for (var i = 0; i < sorted.length; i++) pts.push(sorted[i]);
        pts.push({ x: 1.0, y: 0.85 });
        return pts;
    }

    function evaluateCurveStats() {
        var pts = allCurvePoints();
        var advSum = 0;
        var restSum = 0;
        var actSum = 0;
        var samples = 30;

        for (var s = 0; s < samples; s++) {
            var x = (s + 0.5) / samples;
            var y = pts[pts.length - 1].y;
            for (var i = 1; i < pts.length; i++) {
                if (x <= pts[i].x) {
                    var span = Math.max(0.001, pts[i].x - pts[i - 1].x);
                    var t = (x - pts[i - 1].x) / span;
                    y = pts[i - 1].y + (pts[i].y - pts[i - 1].y) * t;
                    break;
                }
            }
            if (x < 0.333) advSum += y;
            else if (x < 0.667) restSum += y;
            else actSum += y;
        }

        var total = Math.max(0.01, advSum + restSum + actSum);
        var advW = advSum / total;
        var restW = restSum / total;
        var actW = actSum / total;

        // Reward a balanced mix of Adventure, Rest, and Action (ideal ~1/3 each)
        var spread = Math.abs(advW - 0.33) + Math.abs(restW - 0.34) + Math.abs(actW - 0.33);

        // Penalize chaotic zig-zag / sawtooth curves (high total vertical variation or steep slopes)
        var totalVar = 0;
        var slopePenalty = 0;
        for (var j = 1; j < pts.length; j++) {
            var dy = Math.abs(pts[j].y - pts[j - 1].y);
            var dx = Math.max(0.02, pts[j].x - pts[j - 1].x);
            totalVar += dy;
            var slope = dy / dx;
            if (slope > 2.2) slopePenalty += (slope - 2.2) * 3.5;
        }
        var zigzagPenalty = Math.max(0, (totalVar - 1.5) * 14) + Math.min(35, slopePenalty);

        var acc = Math.max(25, Math.min(100, Math.round(100 - spread * 95 - zigzagPenalty)));
        var bonusMult = Number(((acc / 100) * 0.25).toFixed(2));
        return {
            accuracy: acc,
            bonusMult: bonusMult,
            advW: advW,
            restW: restW,
            actW: actW,
            zigzag: Math.round(zigzagPenalty),
            count: root.controlPoints.length
        };
    }

    function addLog(h, msg) {
        if (svc) svc.addLog(h, msg);
    }

    function recalcHighScore(h) {
        if (svc) svc.recalcHighScore(h);
    }

    function moveHeroToZone(h, zoneId) {
        if (svc) svc.moveHeroToZone(h, zoneId);
        if (mapEdgeCanvas) mapEdgeCanvas.requestPaint();
    }

    function resetCurve() {
        setControlPoints([
            { x: 0.28, y: 0.38 },
            { x: 0.65, y: 0.72 }
        ]);
        draggingIndex = -1;
        formulaFeedback = "";
        if (svc) svc.saveState();
        if (curveCanvas) curveCanvas.requestPaint();
    }

    function removeLastPoint() {
        if (controlPoints.length <= 1) return;
        setControlPoints(controlPoints.slice(0, controlPoints.length - 1));
        if (svc) svc.saveState();
        if (curveCanvas) curveCanvas.requestPaint();
    }

    function rerollHero() {
        if (svc) svc.rerollHero();
        formulaFeedback = "";
        if (api && api.playSound) api.playSound("key");
    }

    function setSkillFocus(skillId) {
        if (svc) svc.setSkillFocus(skillId);
        if (api && api.playSound) api.playSound("key");
    }

    function buyUpgrade(item) {
        if (svc) svc.buyUpgrade(item);
        if (api && api.playSound) api.playSound("key");
    }

    function applyCurve() {
        if (!svc || root.applyCooldown > 0) return;
        var st = evaluateCurveStats();
        svc.applyCurveBalance(st.advW, st.restW, st.actW, st.accuracy);

        var h = Object.assign({}, svc.hero);
        h.challengeCount += 1;
        h.accuracySum += st.accuracy;
        h.accuracy = Math.round(h.accuracySum / h.challengeCount);

        var scoreGain = Math.round((4000 + (st.accuracy / 100) * 12000) * Math.min(h.multiplier, 6.0));
        var goldGain = st.accuracy >= 75 ? Math.round(14 * h.level) : 0;

        formulaOk = st.accuracy >= 75;
        formulaFeedback = "A " + Math.round(st.advW * 100) + "% • R " + Math.round(st.restW * 100) + "% • Act " + Math.round(st.actW * 100) + "% • Q " + st.accuracy + "%" + (st.zigzag > 10 ? " (zigzag penalty)" : "") + " • +" + PQ.formatScore(scoreGain);
        svc.addLog(h, "Curve applied (Q " + st.accuracy + "%) • +" + PQ.formatScore(scoreGain));

        h.score += scoreGain;
        h.gold += goldGain;
        svc.recalcHighScore(h);
        svc.hero = h;
        svc.saveState();
        svc.updateSplitPill();
        root.applyCooldown = 8;
        if (curveCanvas) curveCanvas.requestPaint();
        if (api && api.playSound) api.playSound("key");
    }

    Component.onCompleted: {
        if (svc) svc.viewOpen = root.visible;
    }
    onVisibleChanged: {
        if (svc) svc.viewOpen = root.visible;
    }
    Component.onDestruction: {
        if (svc) {
            svc.viewOpen = false;
            svc.saveState();
        }
    }

    onCurHourChanged: {
        if (curveCanvas && root.activeTab === "formula") {
            curveCanvas.requestPaint();
        }
    }

    Timer {
        interval: 1000
        repeat: true
        running: root.applyCooldown > 0
        onTriggered: root.applyCooldown = Math.max(0, root.applyCooldown - 1)
    }

    Timer {
        interval: 90
        repeat: true
        running: root.visible && root.activeTab === "map"
        onTriggered: {
            root.routePhase = (root.routePhase + 1) % 24;
            if (mapEdgeCanvas) mapEdgeCanvas.requestPaint();
        }
    }

    Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Escape) {
            if (root.api && root.api.closeModule) root.api.closeModule("shell-quest");
            event.accepted = true;
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        // Canonical Paithosh Left Sidebar
        UI.Sidebar {
            Layout.preferredWidth: 220
            Layout.fillHeight: true
            currentKey: root.activeTab
            navItems: [
                { key: "quest", label: "Quest", iconName: "activity" },
                { key: "map", label: "World Map", iconName: "grid" },
                { key: "skills", label: "Skills", iconName: "bolt" },
                { key: "shop", label: "Shop", iconName: "layers" },
                { key: "formula", label: "Formula", iconName: "gauge" },
                { key: "settings", label: "Settings", iconName: "settings" }
            ]
            onItemClicked: function(item) {
                root.activeTab = item.key;
                if (item.key === "formula" && curveCanvas) {
                    Qt.callLater(function() { curveCanvas.requestPaint(); });
                }
            }

            header: RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Rectangle {
                    Layout.preferredWidth: 34
                    Layout.preferredHeight: 34
                    radius: 17
                    color: Theme.accent

                    SvgIcon {
                        anchors.centerIn: parent
                        sourceName: "shell-quest"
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
                        text: root.hero.name
                        font.family: Theme.fontSans
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        color: Theme.text
                        elide: Text.ElideRight
                    }

                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: root.clockText + " • " + root.curPhase + " • Lv." + root.hero.level
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        color: Theme.textSub
                        elide: Text.ElideRight
                    }
                }
            }

            footer: RowLayout {
                Layout.fillWidth: true
                spacing: 6

                UI.Button {
                    Layout.fillWidth: true
                    fillWidth: true
                    variant: "secondary"
                    iconName: root.running ? "media-pause" : "media-play"
                    text: root.running ? "Pause" : "Resume"
                    onClicked: {
                        if (root.svc) root.svc.setRunning(!root.svc.running);
                    }
                }

                UI.Button {
                    variant: "primary"
                    text: "Reroll"
                    onClicked: root.rerollHero()
                }
            }
        }

        // Right Workspace Pane
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: Theme.surfaceBg
            clip: true

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 10

                // KPI Strip (unified theme colors; SPEED replaces HIGH)
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Repeater {
                        model: [
                            { label: "SCORE", value: PQ.formatScore(root.hero.score), tone: Theme.text, grow: 1.5 },
                            {
                                label: "SPEED",
                                value: (root.svc && root.svc.scorePerSec < 0 ? "" : "+") + (root.svc ? root.svc.scorePerSec.toLocaleString() : "0") + "/s",
                                tone: (root.svc && root.svc.scorePerSec < 0) ? Theme.dangerText : Theme.accent,
                                grow: 1.35
                            },
                            { label: "MULT", value: root.hero.multiplier.toFixed(2) + "x", tone: Theme.text, grow: 1.0 },
                            { label: "ACC", value: root.hero.accuracy + "%", tone: root.hero.accuracy < 60 ? Theme.dangerText : Theme.text, grow: 0.9 },
                            { label: "GOLD", value: root.hero.gold + "g", tone: Theme.text, grow: 0.9 }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.preferredWidth: Math.round(90 * modelData.grow)
                            implicitHeight: 42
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
                                    text: modelData.label
                                    font.family: Theme.fontSans
                                    font.pixelSize: 9
                                    font.letterSpacing: 0.5
                                    font.weight: Font.DemiBold
                                    color: Theme.textMuted
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: modelData.value
                                    font.family: Theme.fontMono
                                    font.pixelSize: 13
                                    font.weight: Font.Bold
                                    color: modelData.tone
                                }
                            }
                        }
                    }
                }

                // Tab 1: Quest
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 10
                    visible: root.activeTab === "quest"

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 84
                            radius: Theme.radiusCard
                            color: Theme.cardBg
                            border.width: 1
                            border.color: Theme.borderSubtle
                            clip: true

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 12
                                spacing: 5

                                UI.SectionLabel { text: "CHARACTER" }
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    Text {
                                        Layout.fillWidth: true; Layout.minimumWidth: 0
                                        text: "STR " + root.hero.str
                                        font.family: Theme.fontMono; font.pixelSize: 11; color: Theme.text; elide: Text.ElideRight
                                    }
                                    Text {
                                        Layout.fillWidth: true; Layout.minimumWidth: 0
                                        text: "DEX " + root.hero.dex
                                        font.family: Theme.fontMono; font.pixelSize: 11; color: Theme.text; elide: Text.ElideRight
                                    }
                                    Text {
                                        Layout.fillWidth: true; Layout.minimumWidth: 0
                                        text: "INT " + root.hero.intStat
                                        font.family: Theme.fontMono; font.pixelSize: 11; color: Theme.text; elide: Text.ElideRight
                                    }
                                }
                                Text {
                                    text: "Bag " + root.hero.encumbrance + "/" + root.hero.maxEncumbrance + " • " + root.currentZone.label
                                    font.family: Theme.fontMono; font.pixelSize: 11; color: Theme.textSub
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 84
                            radius: Theme.radiusCard
                            color: Theme.cardBg
                            border.width: 1
                            border.color: Theme.borderSubtle
                            clip: true

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 12
                                spacing: 5

                                UI.SectionLabel { text: "EQUIPMENT" }
                                Text {
                                    Layout.fillWidth: true; Layout.minimumWidth: 0
                                    text: "W: " + root.hero.weapon
                                    font.family: Theme.fontSans; font.pixelSize: 11; color: Theme.text; elide: Text.ElideRight
                                }
                                Text {
                                    Layout.fillWidth: true; Layout.minimumWidth: 0
                                    text: "A: " + root.hero.armor
                                    font.family: Theme.fontSans; font.pixelSize: 11; color: Theme.text; elide: Text.ElideRight
                                }
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: progressCol.implicitHeight + 24
                        radius: Theme.radiusCard
                        color: Theme.cardBg
                        border.width: 1
                        border.color: Theme.borderSubtle
                        clip: true

                        ColumnLayout {
                            id: progressCol
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 10

                            UI.ProgressBar {
                                label: root.hero.actionText
                                value: root.hero.actionProgress
                                maxValue: root.hero.actionTarget
                                tone: "accent"
                                showPercent: true
                            }
                            UI.ProgressBar {
                                label: "Quest • " + root.hero.questName
                                value: root.hero.questProgress
                                maxValue: root.hero.questTarget
                                tone: "ok"
                                showPercent: true
                            }
                            UI.ProgressBar {
                                label: "Experience • " + root.hero.xp + " / " + root.hero.xpNeeded
                                value: root.hero.xp
                                maxValue: root.hero.xpNeeded
                                tone: "warn"
                                showPercent: true
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: Theme.radiusCard
                        color: Theme.cardBg
                        border.width: 1
                        border.color: Theme.borderSubtle
                        clip: true

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 4

                            UI.SectionLabel { text: "ACTIVITY LOG" }

                            Repeater {
                                model: root.hero.logs
                                delegate: Rectangle {
                                    required property string modelData
                                    required property int index
                                    Layout.fillWidth: true
                                    implicitHeight: 25
                                    radius: 6
                                    color: index === 0 ? Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.05) : "transparent"
                                    clip: true

                                    Text {
                                        anchors.fill: parent
                                        anchors.leftMargin: 8
                                        anchors.rightMargin: 8
                                        verticalAlignment: Text.AlignVCenter
                                        text: modelData
                                        font.family: Theme.fontSans
                                        font.pixelSize: 11
                                        color: index === 0 ? Theme.text : Theme.textSub
                                        opacity: Math.max(0.45, 1.0 - index * 0.08)
                                        elide: Text.ElideRight
                                    }
                                }
                            }

                            Item { Layout.fillHeight: true }
                        }
                    }
                }

                // Tab 2: Dedicated 2D World Map
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 10
                    visible: root.activeTab === "map"

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: Theme.radiusCard
                        color: Theme.cardBg
                        border.width: 1
                        border.color: Theme.borderSubtle
                        clip: true

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 14
                            spacing: 10

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                UI.SectionLabel { text: "WORLD MAP (2D)" }
                                Item { Layout.fillWidth: true }
                                Text {
                                    text: "Current: " + root.currentZone.label
                                    font.family: Theme.fontMono
                                    font.pixelSize: 11
                                    color: Theme.accent
                                }
                                UI.Button {
                                    variant: "secondary"
                                    text: "New Map"
                                    fixedHeight: 26
                                    fontSize: 11
                                    onClicked: root.regenerateMap()
                                }
                            }

                            Item {
                                id: mapArea
                                Layout.fillWidth: true
                                Layout.fillHeight: true

                                readonly property int cols: 5
                                readonly property int rows: 4
                                readonly property real cellW: width / cols
                                readonly property real cellH: height / rows

                                Grid {
                                    anchors.fill: parent
                                    columns: mapArea.cols
                                    rows: mapArea.rows
                                    spacing: 6
                                    Repeater {
                                        model: mapArea.cols * mapArea.rows
                                        delegate: Rectangle {
                                            width: (mapArea.width - 24) / mapArea.cols
                                            height: (mapArea.height - 18) / mapArea.rows
                                            radius: 8
                                            color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.035)
                                        }
                                    }
                                }

                                // Dynamic edge canvas connecting exact zone centers
                                Canvas {
                                    id: mapEdgeCanvas
                                    anchors.fill: parent
                                    z: 1

                                    onPaint: {
                                        var ctx = getContext("2d");
                                        ctx.clearRect(0, 0, width, height);

                                        function center(zone) {
                                            return {
                                                x: zone.col * mapArea.cellW + mapArea.cellW * 0.5,
                                                y: zone.row * mapArea.cellH + mapArea.cellH * 0.5
                                            };
                                        }

                                        for (var i = 0; i < PQ.MAP_EDGES.length; i++) {
                                            var e = PQ.MAP_EDGES[i];
                                            var a = root.zoneById(e[0]);
                                            var b = root.zoneById(e[1]);
                                            var pa = center(a);
                                            var pb = center(b);
                                            var isActive = (e[0] === root.hero.zoneId && e[1] === root.prevZoneId)
                                                || (e[1] === root.hero.zoneId && e[0] === root.prevZoneId)
                                                || (e[0] === root.hero.zoneId || e[1] === root.hero.zoneId);

                                            ctx.save();
                                            ctx.beginPath();
                                            ctx.moveTo(pa.x, pa.y);
                                            ctx.lineTo(pb.x, pb.y);
                                            if (isActive) {
                                                ctx.strokeStyle = Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.65).toString();
                                                ctx.lineWidth = 2.5;
                                                ctx.setLineDash([6, 6]);
                                                ctx.lineDashOffset = -root.routePhase;
                                            } else {
                                                ctx.strokeStyle = Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.14).toString();
                                                ctx.lineWidth = 1.8;
                                            }
                                            ctx.stroke();
                                            ctx.restore();
                                        }
                                    }
                                }

                                // Zone cards
                                Repeater {
                                    model: root.mapZones
                                    delegate: Rectangle {
                                        required property var modelData
                                        readonly property bool isHere: root.hero.zoneId === modelData.id

                                        x: modelData.col * mapArea.cellW + 4
                                        y: modelData.row * mapArea.cellH + 4
                                        width: mapArea.cellW - 8
                                        height: mapArea.cellH - 8
                                        z: 2
                                        radius: 10
                                        color: isHere
                                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.22)
                                            : Theme.surfaceRaised
                                        border.width: isHere ? 1.5 : 1
                                        border.color: isHere ? Theme.accent : Theme.borderSubtle

                                        Behavior on x { NumberAnimation { duration: Theme.animMs(360, 90); easing.type: Easing.OutCubic } }
                                        Behavior on y { NumberAnimation { duration: Theme.animMs(360, 90); easing.type: Easing.OutCubic } }
                                        Behavior on color { ColorAnimation { duration: Theme.animMs(180, 60); easing.type: Easing.OutCubic } }

                                        Column {
                                            anchors.centerIn: parent
                                            spacing: 2
                                            Text {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                text: modelData.shortTag
                                                font.family: Theme.fontMono
                                                font.pixelSize: 11
                                                font.weight: Font.Bold
                                                color: isHere ? Theme.accent : Theme.text
                                            }
                                            Text {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                text: modelData.label
                                                font.family: Theme.fontSans
                                                font.pixelSize: 10
                                                color: isHere ? Theme.text : Theme.textSub
                                            }
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.ArrowCursor
                                            onClicked: {
                                                var h = Object.assign({}, root.hero);
                                                root.moveHeroToZone(h, modelData.id);
                                                if (modelData.skill !== "") h.activeSkill = modelData.skill;
                                                root.hero = h;
                                            }
                                        }
                                    }
                                }

                                // Live hero marker dot + subtle pulse ring
                                Item {
                                    width: 22
                                    height: 22
                                    x: root.hero.heroCol * mapArea.cellW + mapArea.cellW * 0.5 - width * 0.5
                                    y: root.hero.heroRow * mapArea.cellH + 6
                                    z: 5

                                    Behavior on x { NumberAnimation { duration: Theme.animMs(380, 90); easing.type: Easing.OutCubic } }
                                    Behavior on y { NumberAnimation { duration: Theme.animMs(380, 90); easing.type: Easing.OutCubic } }

                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: 18
                                        height: 18
                                        radius: 9
                                        color: "transparent"
                                        border.width: 1.5
                                        border.color: Theme.accent
                                        opacity: 0.45 + 0.35 * Math.sin(root.routePhase * 0.52)
                                        scale: 0.8 + 0.35 * Math.sin(root.routePhase * 0.52)
                                    }

                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: 10
                                        height: 10
                                        radius: 5
                                        color: Theme.accent
                                        border.width: 2
                                        border.color: Theme.surfaceBg
                                    }
                                }
                            }

                            Text {
                                text: "Click any zone node to travel there and focus its skill."
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                                color: Theme.textMuted
                            }
                        }
                    }
                }

                // Tab 3: Skills
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 10
                    visible: root.activeTab === "skills"

                    Repeater {
                        model: root.hero.skills
                        delegate: Rectangle {
                            required property var modelData
                            readonly property bool isFocused: root.hero.activeSkill === modelData.id

                            Layout.fillWidth: true
                            implicitHeight: skCol.implicitHeight + 24
                            radius: Theme.radiusCard
                            color: Theme.cardBg
                            border.width: isFocused ? 1.5 : 1
                            border.color: isFocused ? Theme.accent : Theme.borderSubtle
                            clip: true

                            ColumnLayout {
                                id: skCol
                                anchors.fill: parent
                                anchors.margins: 12
                                spacing: 8

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: modelData.name + "  •  Lv." + modelData.level
                                        font.family: Theme.fontSans
                                        font.pixelSize: 13
                                        font.weight: Font.DemiBold
                                        color: Theme.text
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        text: modelData.xp + " / " + modelData.xpNeeded + " XP"
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                        color: Theme.textSub
                                    }

                                    UI.Button {
                                        variant: isFocused ? "primary" : "secondary"
                                        text: isFocused ? "Training" : "Focus"
                                        fixedHeight: 26
                                        fontSize: 11
                                        onClicked: root.setSkillFocus(modelData.id)
                                    }
                                }

                                UI.ProgressBar {
                                    value: modelData.xp
                                    maxValue: modelData.xpNeeded
                                    tone: isFocused ? "accent" : "info"
                                    showPercent: true
                                }
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }
                }

                // Tab 4: Shop
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 8
                    visible: root.activeTab === "shop"

                    Repeater {
                        model: PQ.SHOP_ITEMS
                        delegate: Rectangle {
                            required property var modelData
                            readonly property int owned: root.hero.shop[modelData.id] || 0
                            readonly property int cost: PQ.itemCost(modelData, owned)

                            Layout.fillWidth: true
                            implicitHeight: 66
                            radius: Theme.radiusCard
                            color: Theme.cardBg
                            border.width: 1
                            border.color: Theme.borderSubtle
                            clip: true

                            RowLayout {
                                anchors.fill: parent
                                anchors.margins: 12
                                spacing: 10

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    spacing: 2

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: modelData.name + (owned > 0 ? "  Lv." + owned : "")
                                        font.family: Theme.fontSans
                                        font.pixelSize: 13
                                        font.weight: Font.DemiBold
                                        color: Theme.text
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: modelData.desc
                                        font.family: Theme.fontSans
                                        font.pixelSize: 11
                                        color: Theme.textSub
                                        elide: Text.ElideRight
                                    }
                                }

                                UI.Button {
                                    variant: root.hero.gold >= cost ? "primary" : "secondary"
                                    enabled: root.hero.gold >= cost
                                    text: cost + "g"
                                    fontFamily: Theme.fontMono
                                    onClicked: root.buyUpgrade(modelData)
                                }
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }
                }

                // Tab 5: Interactive Formula Curve Optimizer
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 10
                    visible: root.activeTab === "formula"

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: Theme.radiusCard
                        color: Theme.cardBg
                        border.width: 1
                        border.color: Theme.borderSubtle
                        clip: true

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 14
                            spacing: 10

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                UI.SectionLabel { text: "CURVE OPTIMIZER" }
                                Item { Layout.fillWidth: true }
                                Text {
                                    text: root.controlPoints.length + " control pts"
                                    font.family: Theme.fontMono
                                    font.pixelSize: 11
                                    color: Theme.textSub
                                }
                            }

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: "f(t) = spline(P0, " + root.controlPoints.map(function(pt, idx) {
                                    return "P" + (idx + 1) + "(" + pt.x.toFixed(2) + "," + pt.y.toFixed(2) + ")";
                                }).join(", ") + ", End)"
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                                color: Theme.textSub
                                elide: Text.ElideRight
                            }

                            // Interactive Multi-Point Curve Canvas
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.minimumHeight: 200
                                radius: 10
                                color: Theme.surfaceRaised
                                border.width: 1
                                border.color: Theme.borderSubtle
                                clip: true

                                Canvas {
                                    id: curveCanvas
                                    anchors.fill: parent
                                    anchors.margins: 10

                                    onPaint: {
                                        var ctx = getContext("2d");
                                        var w = width;
                                        var h = height;
                                        ctx.clearRect(0, 0, w, h);

                                        // Subtle Adventure / Rest / Action phase bands
                                        ctx.fillStyle = Qt.rgba(Theme.info.r, Theme.info.g, Theme.info.b, 0.05).toString();
                                        ctx.fillRect(0, 0, w / 3, h);
                                        ctx.fillStyle = Qt.rgba(Theme.ok.r, Theme.ok.g, Theme.ok.b, 0.05).toString();
                                        ctx.fillRect(w / 3, 0, w / 3, h);
                                        ctx.fillStyle = Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.05).toString();
                                        ctx.fillRect((w * 2) / 3, 0, w / 3, h);

                                        ctx.fillStyle = Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.36).toString();
                                        ctx.font = "bold 9px monospace";
                                        ctx.fillText("ADVENTURE (00-08h)", 8, h - 8);
                                        ctx.fillText("REST (08-16h)", w / 3 + 8, h - 8);
                                        ctx.fillText("ACTION (16-24h)", (w * 2) / 3 + 8, h - 8);

                                        // Live Day/Hour time cursor
                                        var nowX = (root.curHour / 24) * w;
                                        ctx.save();
                                        ctx.strokeStyle = Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.55).toString();
                                        ctx.lineWidth = 1.5;
                                        ctx.setLineDash([4, 3]);
                                        ctx.beginPath();
                                        ctx.moveTo(nowX, 0);
                                        ctx.lineTo(nowX, h);
                                        ctx.stroke();
                                        ctx.restore();

                                        ctx.fillStyle = Theme.text.toString();
                                        ctx.font = "bold 10px monospace";
                                        ctx.fillText(root.clockText, Math.min(w - 58, nowX + 4), 13);

                                        // Subtle grid
                                        ctx.strokeStyle = Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.08).toString();
                                        ctx.lineWidth = 1;
                                        for (var i = 1; i < 4; i++) {
                                            ctx.beginPath();
                                            ctx.moveTo(w * i / 4, 0);
                                            ctx.lineTo(w * i / 4, h);
                                            ctx.stroke();

                                            ctx.beginPath();
                                            ctx.moveTo(0, h * i / 4);
                                            ctx.lineTo(w, h * i / 4);
                                            ctx.stroke();
                                        }

                                        function px(nx) { return nx * w; }
                                        function py(ny) { return (1 - ny) * h; }

                                        var pts = root.allCurvePoints();

                                        // Smooth Catmull-Rom spline through all control points
                                        ctx.strokeStyle = Theme.accent.toString();
                                        ctx.lineWidth = 3;
                                        ctx.beginPath();
                                        ctx.moveTo(px(pts[0].x), py(pts[0].y));
                                        for (var k = 0; k < pts.length - 1; k++) {
                                            var p0 = k > 0 ? pts[k - 1] : pts[k];
                                            var p1 = pts[k];
                                            var p2 = pts[k + 1];
                                            var p3 = k + 2 < pts.length ? pts[k + 2] : p2;

                                            var cp1x = p1.x + (p2.x - p0.x) / 6;
                                            var cp1y = p1.y + (p2.y - p0.y) / 6;
                                            var cp2x = p2.x - (p3.x - p1.x) / 6;
                                            var cp2y = p2.y - (p3.y - p1.y) / 6;
                                            ctx.bezierCurveTo(px(cp1x), py(cp1y), px(cp2x), py(cp2y), px(p2.x), py(p2.y));
                                        }
                                        ctx.stroke();

                                        // Fixed endpoints
                                        ctx.fillStyle = Theme.textSub.toString();
                                        ctx.beginPath();
                                        ctx.arc(px(0), py(0.15), 4, 0, Math.PI * 2);
                                        ctx.arc(px(1), py(0.85), 4, 0, Math.PI * 2);
                                        ctx.fill();

                                        // Draggable interior control points
                                        var sorted = root.controlPoints;
                                        for (var m = 0; m < sorted.length; m++) {
                                            var cp = sorted[m];
                                            ctx.fillStyle = Theme.accent.toString();
                                            ctx.beginPath();
                                            ctx.arc(px(cp.x), py(cp.y), 7, 0, Math.PI * 2);
                                            ctx.fill();
                                            ctx.strokeStyle = Theme.surfaceBg.toString();
                                            ctx.lineWidth = 2;
                                            ctx.stroke();

                                            ctx.fillStyle = Theme.text.toString();
                                            ctx.font = "bold 10px monospace";
                                            ctx.fillText("P" + (m + 1), px(cp.x) + 10, py(cp.y) + 4);
                                        }
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        cursorShape: Qt.ArrowCursor

                                        function findHit(nx, ny) {
                                            var bestIdx = -1;
                                            var bestDist = 0.075;
                                            for (var i = 0; i < root.controlPoints.length; i++) {
                                                var cp = root.controlPoints[i];
                                                var d = Math.hypot(nx - cp.x, ny - cp.y);
                                                if (d < bestDist) {
                                                    bestDist = d;
                                                    bestIdx = i;
                                                }
                                            }
                                            return bestIdx;
                                        }

                                        onPressed: function(mouse) {
                                            var nx = Math.max(0.05, Math.min(0.95, mouse.x / curveCanvas.width));
                                            var ny = Math.max(0.05, Math.min(0.95, 1 - mouse.y / curveCanvas.height));
                                            var hit = findHit(nx, ny);

                                            if (mouse.button === Qt.RightButton) {
                                                if (hit >= 0 && root.controlPoints.length > 1) {
                                                var rem = root.controlPoints.slice();
                                                rem.splice(hit, 1);
                                                root.setControlPoints(rem);
                                                if (root.svc) root.svc.saveState();
                                                curveCanvas.requestPaint();
                                                }
                                                return;
                                            }

                                            if (hit >= 0) {
                                                root.draggingIndex = hit;
                                            } else if (root.controlPoints.length < 8) {
                                                var next = root.controlPoints.slice();
                                                next.push({ x: Number(nx.toFixed(2)), y: Number(ny.toFixed(2)) });
                                                next.sort(function(a, b) { return a.x - b.x; });
                                                root.setControlPoints(next);
                                                // Track newly inserted point for immediate dragging
                                                root.draggingIndex = findHit(nx, ny);
                                                curveCanvas.requestPaint();
                                            }
                                        }

                                        onPositionChanged: function(mouse) {
                                            if (pressed && root.draggingIndex >= 0 && root.draggingIndex < root.controlPoints.length) {
                                                var nx = Math.max(0.05, Math.min(0.95, mouse.x / curveCanvas.width));
                                                var ny = Math.max(0.05, Math.min(0.95, 1 - mouse.y / curveCanvas.height));
                                                var next = root.controlPoints.slice();
                                                next[root.draggingIndex] = { x: Number(nx.toFixed(2)), y: Number(ny.toFixed(2)) };
                                                next.sort(function(a, b) { return a.x - b.x; });
                                                root.setControlPoints(next);
                                                curveCanvas.requestPaint();
                                            }
                                        }

                                        onReleased: {
                                            root.draggingIndex = -1;
                                            if (root.svc) root.svc.saveState();
                                        }
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                Text {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: root.formulaFeedback !== "" ? root.formulaFeedback : "Click canvas to add points • Drag to bend • Right-click to remove."
                                    font.family: Theme.fontSans
                                    font.pixelSize: 11
                                    color: root.formulaFeedback !== "" ? (root.formulaOk ? Theme.ok : Theme.dangerText) : Theme.textMuted
                                    elide: Text.ElideRight
                                }

                                UI.Button {
                                    variant: "secondary"
                                    text: "Undo Pt"
                                    enabled: root.controlPoints.length > 1
                                    onClicked: root.removeLastPoint()
                                }

                                UI.Button {
                                    variant: "secondary"
                                    text: "Reset"
                                    onClicked: root.resetCurve()
                                }

                                UI.Button {
                                    variant: "primary"
                                    enabled: root.applyCooldown <= 0
                                    text: root.applyCooldown > 0 ? ("Apply (" + root.applyCooldown + "s)") : "Apply Curve"
                                    onClicked: root.applyCurve()
                                }
                            }
                        }
                    }
                }

                // Tab 6: Settings (Background Pill, Stat Decay, Save Data)
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 10
                    visible: root.activeTab === "settings"

                    UI.SectionLabel { text: "GAMEPLAY" }

                    UI.SettingGroup {
                        UI.SettingRow {
                            title: "Allow in background"
                            subtitle: "Keep progressing when closed and show a compact pill next to the island."
                            UI.Toggle {
                                checked: root.svc ? root.svc.allowBackground : false
                                onToggled: function(val) {
                                    if (root.svc) root.svc.setAllowBackground(val);
                                }
                            }
                        }

                        UI.SettingRow {
                            title: "Gradual stat decay"
                            subtitle: "Slowly reduces multiplier and accuracy over time so active optimization stays rewarding."
                            showDivider: false
                            UI.Toggle {
                                checked: root.svc ? root.svc.decayEnabled : true
                                onToggled: function(val) {
                                    if (root.svc) root.svc.setDecayEnabled(val);
                                }
                            }
                        }
                    }

                    UI.SectionLabel { text: "SAVE DATA" }

                    UI.SettingGroup {
                        UI.SettingRow {
                            title: "Persistent save"
                            subtitle: root.svc ? root.svc.lastSavedText : "Auto-saves locally"
                            showDivider: false
                            RowLayout {
                                spacing: 8
                                UI.Button {
                                    variant: "secondary"
                                    text: "Save Now"
                                    onClicked: {
                                        if (root.svc) root.svc.saveState();
                                    }
                                }
                                UI.Button {
                                    variant: "danger"
                                    text: "Reset Save"
                                    onClicked: {
                                        if (root.svc) root.svc.resetAllData();
                                    }
                                }
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }
                }
            }
        }
    }
}
