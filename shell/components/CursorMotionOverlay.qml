import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import ".."
import "../services"

Variants {
    model: Quickshell.screens

    PanelWindow {
        id: overlayWin
        property var modelData
        screen: modelData

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        color: "transparent"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "paithosh-cursor-motion"
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        Item {
            id: emptyMask
            width: 0
            height: 0
        }

        mask: Region {
            item: emptyMask
        }

        readonly property var hyprMon: CompositorService.isHyprland && modelData ? Hyprland.monitorFor(modelData) : null
        readonly property real monX: hyprMon ? (hyprMon.x || 0) : 0
        readonly property real monY: hyprMon ? (hyprMon.y || 0) : 0
        readonly property real monW: modelData ? (modelData.width || 1920) : 1920
        readonly property real monH: modelData ? (modelData.height || 1080) : 1080

        readonly property real sz: CursorService.size
        readonly property real quadSize: Math.max(200, Math.ceil(sz * 4.5 + 148))
        readonly property real maxStreakPx: Math.min(quadSize * 0.34, Math.max(72, sz * 2.8))

        // Vsync-smoothed render state (only active while moving or collapsing)
        property real targetX: CursorService.cursorX - monX
        property real targetY: CursorService.cursorY - monY
        property real renderX: targetX
        property real renderY: targetY
        property real renderVx: 0
        property real renderVy: 0
        property real renderPrevVx: 0
        property real renderPrevVy: 0
        property real ctrl1X: 0
        property real ctrl1Y: 0
        property real ctrl2X: 0
        property real ctrl2Y: 0
        property real ctrl3X: 0
        property real ctrl3Y: 0
        property var _posHist: []
        property real renderBlurOpacity: 0
        property bool activeOnScreen: false

        // Osu tablet pen cursor & trail ring-buffer state
        readonly property int trailCount: 28
        readonly property color osuRingColor: Theme.accent.hslSaturation < 0.08 ? Theme.text : Theme.accent
        property int _trailHead: 0
        property real _lastTrailX: -1
        property real _lastTrailY: -1
        property bool _hasLiveTrail: false

        Component.onCompleted: {
            if (CursorService.penCursorActive) {
                const lx = CursorService.cursorX - monX;
                const ly = CursorService.cursorY - monY;
                const onScr = lx >= -quadSize && lx <= monW + quadSize
                    && ly >= -quadSize && ly <= monH + quadSize;
                activeOnScreen = onScr;
                if (onScr) {
                    targetX = lx;
                    targetY = ly;
                    renderX = lx;
                    renderY = ly;
                    _lastTrailX = lx;
                    _lastTrailY = ly;
                }
            }
        }

        function _pushTrailPoint(px, py) {
            const dot = trailRepeater.itemAt(_trailHead);
            if (dot) {
                dot.ptX = px;
                dot.ptY = py;
                dot.life = 1.0;
            }
            _trailHead = (_trailHead + 1) % trailCount;
            _hasLiveTrail = true;
        }

        function _emitTrailSegment(nx, ny) {
            if (Theme.reduceMotion || !CursorService.penCursorActive) return;
            if (_lastTrailX < 0 || _lastTrailY < 0) {
                _lastTrailX = nx;
                _lastTrailY = ny;
                _pushTrailPoint(nx, ny);
                return;
            }
            const dx = nx - _lastTrailX;
            const dy = ny - _lastTrailY;
            const dist = Math.hypot(dx, dy);
            if (dist < 3.5) return;
            const steps = Math.min(6, Math.max(1, Math.floor(dist / 5.5)));
            for (let s = 1; s <= steps; ++s) {
                const t = s / steps;
                _pushTrailPoint(_lastTrailX + dx * t, _lastTrailY + dy * t);
            }
            _lastTrailX = nx;
            _lastTrailY = ny;
        }

        function _clampVec(vx, vy, maxLen) {
            const len = Math.hypot(vx, vy);
            if (len <= maxLen || len < 0.0001) return [vx, vy];
            const k = maxLen / len;
            return [vx * k, vy * k];
        }

        function _pushPosHist(lx, ly) {
            const hist = _posHist;
            if (hist.length > 0) {
                const dist = Math.hypot(lx - hist[0].x, ly - hist[0].y);
                if (dist > quadSize * 1.5) {
                    _posHist = [{ x: lx, y: ly }];
                    return;
                }
                if (dist < 0.5) return;
            }
            const next = [{ x: lx, y: ly }];
            const cap = Math.min(hist.length, 15);
            for (let i = 0; i < cap; ++i) next.push(hist[i]);
            _posHist = next;
        }

        function _sampleHistAtDist(targetDist) {
            const hist = _posHist;
            if (hist.length < 2) return [0, 0];
            let accum = 0.0;
            for (let i = 0; i < hist.length - 1; ++i) {
                const a = hist[i];
                const b = hist[i + 1];
                const segLen = Math.hypot(b.x - a.x, b.y - a.y);
                if (segLen > 0.0001 && accum + segLen >= targetDist) {
                    const u = (targetDist - accum) / segLen;
                    return [
                        a.x + (b.x - a.x) * u - renderX,
                        a.y + (b.y - a.y) * u - renderY
                    ];
                }
                accum += segLen;
            }
            const last = hist[hist.length - 1];
            return [last.x - renderX, last.y - renderY];
        }

        function _updateCurveControls() {
            const speed = Math.hypot(renderVx, renderVy);
            const shutterScale = 0.55 + 0.85 * CursorService.motionBlurStrength;
            const desiredLen = Math.min(maxStreakPx * 1.35, speed * shutterScale * 1.42);
            if (desiredLen < 0.5) {
                ctrl1X = 0; ctrl1Y = 0;
                ctrl2X = 0; ctrl2Y = 0;
                ctrl3X = 0; ctrl3Y = 0;
                return;
            }
            if (_posHist.length < 2) {
                const dirX = -renderVx / Math.max(0.0001, speed);
                const dirY = -renderVy / Math.max(0.0001, speed);
                ctrl1X = dirX * desiredLen / 3.0;
                ctrl1Y = dirY * desiredLen / 3.0;
                ctrl2X = dirX * desiredLen * 2.0 / 3.0;
                ctrl2Y = dirY * desiredLen * 2.0 / 3.0;
                ctrl3X = dirX * desiredLen;
                ctrl3Y = dirY * desiredLen;
                return;
            }
            const q1 = _sampleHistAtDist(desiredLen / 3.0);
            const q2 = _sampleHistAtDist(desiredLen * 2.0 / 3.0);
            const q3 = _sampleHistAtDist(desiredLen);
            // Exact cubic Bezier control points interpolating (0,0) -> q1 (t=1/3) -> q2 (t=2/3) -> q3 (t=1)
            ctrl1X = (18.0 * q1[0] - 9.0 * q2[0] + 2.0 * q3[0]) / 6.0;
            ctrl1Y = (18.0 * q1[1] - 9.0 * q2[1] + 2.0 * q3[1]) / 6.0;
            ctrl2X = (-9.0 * q1[0] + 18.0 * q2[0] - 5.0 * q3[0]) / 6.0;
            ctrl2Y = (-9.0 * q1[1] + 18.0 * q2[1] - 5.0 * q3[1]) / 6.0;
            ctrl3X = q3[0];
            ctrl3Y = q3[1];
        }

        Connections {
            target: CursorService
            function onCursorSampleSeqChanged() {
                const lx = CursorService.cursorX - overlayWin.monX;
                const ly = CursorService.cursorY - overlayWin.monY;
                const onScr = lx >= -overlayWin.quadSize && lx <= overlayWin.monW + overlayWin.quadSize
                    && ly >= -overlayWin.quadSize && ly <= overlayWin.monH + overlayWin.quadSize;
                overlayWin.activeOnScreen = onScr;
                if (!onScr) return;

                // Snap directly to latest pointer position (zero exponential position lag)
                overlayWin.targetX = lx;
                overlayWin.targetY = ly;
                overlayWin.renderX = lx;
                overlayWin.renderY = ly;
                overlayWin.renderVx = CursorService.cursorVx;
                overlayWin.renderVy = CursorService.cursorVy;
                overlayWin.renderPrevVx = CursorService.cursorPrevVx;
                overlayWin.renderPrevVy = CursorService.cursorPrevVy;
                overlayWin._pushPosHist(lx, ly);
                overlayWin._updateCurveControls();
                if (CursorService.penCursorActive) {
                    overlayWin._emitTrailSegment(lx, ly);
                }
                if (!frameAnim.running) frameAnim.running = true;
            }
            function onCursorMovingChanged() {
                if (CursorService.cursorMoving && overlayWin.activeOnScreen && !frameAnim.running) {
                    frameAnim.running = true;
                }
            }
            function onPenCursorActiveChanged() {
                if (CursorService.penCursorActive) {
                    const lx = CursorService.cursorX - overlayWin.monX;
                    const ly = CursorService.cursorY - overlayWin.monY;
                    const onScr = lx >= -overlayWin.quadSize && lx <= overlayWin.monW + overlayWin.quadSize
                        && ly >= -overlayWin.quadSize && ly <= overlayWin.monH + overlayWin.quadSize;
                    overlayWin.activeOnScreen = onScr;
                    if (onScr) {
                        overlayWin.targetX = lx;
                        overlayWin.targetY = ly;
                        overlayWin.renderX = lx;
                        overlayWin.renderY = ly;
                        overlayWin._lastTrailX = lx;
                        overlayWin._lastTrailY = ly;
                    }
                } else {
                    overlayWin._lastTrailX = -1;
                    overlayWin._lastTrailY = -1;
                }
                if (!frameAnim.running && (overlayWin._hasLiveTrail || CursorService.penCursorActive)) {
                    frameAnim.running = true;
                }
            }
        }

        // Vsync-locked per-frame integration & clean collapse on stop (0% CPU/GPU when idle)
        FrameAnimation {
            id: frameAnim
            running: false
            onTriggered: {
                const dt = Math.max(0.002, Math.min(0.05, frameTime));
                const hz = Math.max(30.0, Math.min(360.0, CursorService.cursorRefreshHz || 60.0));

                // Exponentially collapse velocity and curved trail into cursor as soon as pointer stops (~2 frames)
                if (!CursorService.cursorMoving) {
                    const decay = Math.exp(-dt * hz * 1.45);
                    overlayWin.renderVx *= decay;
                    overlayWin.renderVy *= decay;
                    overlayWin.renderPrevVx *= decay;
                    overlayWin.renderPrevVy *= decay;
                    overlayWin.ctrl1X *= decay;
                    overlayWin.ctrl1Y *= decay;
                    overlayWin.ctrl2X *= decay;
                    overlayWin.ctrl2Y *= decay;
                    overlayWin.ctrl3X *= decay;
                    overlayWin.ctrl3Y *= decay;
                }

                const speed = Math.hypot(overlayWin.renderVx, overlayWin.renderVy);
                const speedPxPerSec = speed * hz;
                const threshold = Math.max(0, CursorService.motionBlurThreshold);
                const strength = CursorService.motionBlurStrength;
                // Strictly 0 below activation threshold; smoothstep ramp above it (refresh-rate independent)
                const rampSpan = Math.max(450.0, 900.0 * (1.0 - 0.25 * strength));
                const rawAct = Math.min(1.0, Math.max(0.0, (speedPxPerSec - threshold) / rampSpan));
                const smoothAct = rawAct * rawAct * (3.0 - 2.0 * rawAct);
                const targetOp = (CursorService.motionBlur && !CursorService.penCursorActive && !Theme.reduceMotion && overlayWin.activeOnScreen)
                    ? smoothAct * (0.40 + 0.55 * strength)
                    : 0.0;

                const opAlpha = 1.0 - Math.exp(-dt * hz * (targetOp > overlayWin.renderBlurOpacity ? 2.2 : 1.55));
                overlayWin.renderBlurOpacity += (targetOp - overlayWin.renderBlurOpacity) * opAlpha;

                // Decay Osu cursor trail particles smoothly over time
                let anyTrail = false;
                if (overlayWin._hasLiveTrail) {
                    const decayStep = dt * 6.5;
                    for (let i = 0; i < overlayWin.trailCount; ++i) {
                        const dot = trailRepeater.itemAt(i);
                        if (dot && dot.life > 0.0) {
                            const nextLife = dot.life - decayStep;
                            dot.life = nextLife > 0.005 ? nextLife : 0.0;
                            if (dot.life > 0.0) anyTrail = true;
                        }
                    }
                    overlayWin._hasLiveTrail = anyTrail;
                }

                if (!CursorService.cursorMoving && speed < 0.75 && overlayWin.renderBlurOpacity < 0.008 && !anyTrail) {
                    overlayWin.renderVx = 0;
                    overlayWin.renderVy = 0;
                    overlayWin.renderPrevVx = 0;
                    overlayWin.renderPrevVy = 0;
                    overlayWin.ctrl1X = 0;
                    overlayWin.ctrl1Y = 0;
                    overlayWin.ctrl2X = 0;
                    overlayWin.ctrl2Y = 0;
                    overlayWin.ctrl3X = 0;
                    overlayWin.ctrl3Y = 0;
                    overlayWin._posHist = [];
                    overlayWin.renderBlurOpacity = 0;
                    frameAnim.running = false;
                }
            }
        }

        // Offscreen cursor sprite (rasterized once per style/color/size change, zero per-frame SVG cost)
        Image {
            id: spriteImg
            visible: true
            width: overlayWin.sz
            height: overlayWin.sz
            sourceSize: Qt.size(Math.max(32, Math.round(overlayWin.sz * 2)), Math.max(32, Math.round(overlayWin.sz * 2)))
            source: CursorService.previewTag !== ""
                ? ("file://" + CursorService.previewDir + "/active-" + CursorService.previewTag + ".svg")
                : ""
            smooth: true
            asynchronous: false
            cache: false
            function _refreshTexture() {
                if (status === Image.Ready) Qt.callLater(() => spriteSource.scheduleUpdate());
            }
            Component.onCompleted: _refreshTexture()
            onStatusChanged: _refreshTexture()
            onSourceChanged: _refreshTexture()
            onWidthChanged: _refreshTexture()
        }

        ShaderEffectSource {
            id: spriteSource
            visible: false
            sourceItem: spriteImg
            width: overlayWin.sz
            height: overlayWin.sz
            textureSize: Qt.size(Math.max(32, Math.round(overlayWin.sz * 2)), Math.max(32, Math.round(overlayWin.sz * 2)))
            live: false
            hideSource: true
            smooth: true
            mipmap: false
        }

        // Local 32-tap GPU directional shutter-blur quad (only visible & rendered while moving)
        ShaderEffect {
            id: blurQuad
            readonly property real shutterScale: 0.55 + 0.85 * CursorService.motionBlurStrength
            readonly property var clampedV: overlayWin._clampVec(
                overlayWin.renderVx * shutterScale,
                overlayWin.renderVy * shutterScale,
                overlayWin.maxStreakPx
            )
            readonly property var clampedPrevV: overlayWin._clampVec(
                overlayWin.renderPrevVx * shutterScale,
                overlayWin.renderPrevVy * shutterScale,
                overlayWin.maxStreakPx
            )

            // Center quad on the cursor's visual center (compensating hotspot offset)
            x: overlayWin.renderX - (CursorService.hotspotX * overlayWin.sz) + (overlayWin.sz * 0.5) - (overlayWin.quadSize * 0.5)
            y: overlayWin.renderY - (CursorService.hotspotY * overlayWin.sz) + (overlayWin.sz * 0.5) - (overlayWin.quadSize * 0.5)
            width: overlayWin.quadSize
            height: overlayWin.quadSize

            visible: overlayWin.activeOnScreen && overlayWin.renderBlurOpacity > 0.008 && spriteImg.status === Image.Ready
            opacity: 1.0

            property variant source: spriteSource
            property real blurOpacity: overlayWin.renderBlurOpacity
            property vector2d cursorUvSize: Qt.vector2d(
                overlayWin.sz / overlayWin.quadSize,
                overlayWin.sz / overlayWin.quadSize
            )
            property vector2d velUv: Qt.vector2d(
                clampedV[0] / overlayWin.quadSize,
                clampedV[1] / overlayWin.quadSize
            )
            property vector2d ctrl1Uv: Qt.vector2d(
                overlayWin.ctrl1X / overlayWin.quadSize,
                overlayWin.ctrl1Y / overlayWin.quadSize
            )
            property vector2d ctrl2Uv: Qt.vector2d(
                overlayWin.ctrl2X / overlayWin.quadSize,
                overlayWin.ctrl2Y / overlayWin.quadSize
            )
            property vector2d ctrl3Uv: Qt.vector2d(
                overlayWin.ctrl3X / overlayWin.quadSize,
                overlayWin.ctrl3Y / overlayWin.quadSize
            )
            // Predictive lead compensates ~0.65 frame of IPC + Wayland overlay latency so smear stays glued to real cursor
            property real leadFactor: 0.65

            fragmentShader: "../assets/shaders/cursor_blur.frag.qsb"
        }

        // Osu-style cursor trail (GPU-batched ring buffer)
        Repeater {
            id: trailRepeater
            model: overlayWin.trailCount

            Rectangle {
                property real ptX: 0
                property real ptY: 0
                property real life: 0

                readonly property real dotSize: 4 + 10 * life
                x: ptX - dotSize * 0.5
                y: ptY - dotSize * 0.5
                width: dotSize
                height: dotSize
                radius: dotSize * 0.5
                visible: life > 0.005 && !Theme.reduceMotion
                color: overlayWin.osuRingColor
                opacity: life * life * 0.48
            }
        }

        // Osu-style tablet pen cursor (compact ring + bold solid fill + pressure pop)
        Item {
            id: osuCursor
            readonly property bool shown: CursorService.penCursorActive && overlayWin.activeOnScreen
            readonly property real baseDiameter: Math.max(16, Math.min(22, Math.round(overlayWin.sz * 0.62)))
            readonly property real pressBoost: CursorService.penPressure > 0.02 ? (0.14 + 0.16 * CursorService.penPressure) : 0.0

            x: overlayWin.renderX - width * 0.5
            y: overlayWin.renderY - height * 0.5
            width: baseDiameter + 10
            height: baseDiameter + 10
            visible: opacity > 0.005
            opacity: shown ? 1.0 : 0.0
            scale: shown ? (1.0 + pressBoost) : 0.65

            Behavior on opacity {
                NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
            }
            Behavior on scale {
                NumberAnimation { duration: 140; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot }
            }

            // Soft outer halo
            Rectangle {
                anchors.centerIn: parent
                width: osuCursor.baseDiameter + 6
                height: width
                radius: width * 0.5
                color: Qt.rgba(overlayWin.osuRingColor.r, overlayWin.osuRingColor.g, overlayWin.osuRingColor.b, 0.22)
            }

            // Compact osu ring with bold inner fill and theme-colored border
            Rectangle {
                anchors.centerIn: parent
                width: osuCursor.baseDiameter
                height: width
                radius: width * 0.5
                color: Qt.rgba(overlayWin.osuRingColor.r, overlayWin.osuRingColor.g, overlayWin.osuRingColor.b, 0.78)
                border.width: 2
                border.color: overlayWin.osuRingColor
            }
        }
    }
}
