import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.components.common

PanelWindow {
    id: overlay

    required property var service

    property bool entered: false
    readonly property bool shown: entered && (service ? service.overlayVisible : false)
    readonly property bool backgroundOnly: service && !service.previewActive && service.visibleMode === "background"

    readonly property real minDim: Math.min(width, height)
    readonly property real logoScale: service ? service.logoScale : 1.0
    readonly property real baseRadius: Math.max(92, Math.min(176, minDim * 0.16)) * logoScale
    readonly property real maxBarLen: baseRadius * 1.15
    readonly property int barCount: service ? service.barCount : 64
    // High-density visual spokes (2x cava bins, min 128) for fine, closely-packed osu!lazer rays
    readonly property int renderCount: Math.max(128, barCount * 2)
    readonly property real bass: service ? service.bassLevel : 0.0
    readonly property real pulseScale: 1.0 + bass * 0.115
    // Thin, crisp rays packed tightly around the circle
    readonly property real barWidth: Math.max(2.0, Math.min(4.0, (2 * Math.PI * baseRadius / Math.max(1, renderCount)) * 0.78))

    readonly property bool isChromatic: Theme.accent.hslSaturation >= 0.08
    readonly property color barColor: isChromatic ? Theme.accent : Theme.text

    Component.onCompleted: Qt.callLater(function() {
        overlay.entered = true;
    })

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    WlrLayershell.layer: backgroundOnly ? WlrLayer.Bottom : WlrLayer.Overlay
    WlrLayershell.namespace: "paithosh-visualizer"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"

    // 100% click-through so input never gets intercepted
    mask: Region {}

    // Clockwise rotation in degrees (pure GPU transform on ringRoot)
    property real rotationDeg: 0.0
    property real spinVelocityDeg: 0.14

    // Smoothed energy & climax tracking
    property real prevBass: 0.0
    property real prevEnergy: 0.0
    property real beatFlux: 0.0

    // Single lightweight GPU shockwave ring state
    property real waveProgress: 1.0
    property real waveStrength: 0.0

    function _stepAnimation(liveFrame) {
        const b = overlay.bass;
        const bars = (overlay.service && overlay.service.bars) ? overlay.service.bars : [];
        const count = overlay.barCount;
        const previewIdle = overlay.service && overlay.service.previewActive && !overlay.service.audioActive;

        // Compute overall music energy & spectral flux for non-linear climax spin
        let energySum = 0.0;
        for (let i = 0; i < bars.length; ++i) energySum += bars[i];
        const energy = bars.length > 0 ? (energySum / bars.length) : 0.0;
        const deltaE = Math.max(0.0, energy - overlay.prevEnergy);
        overlay.prevEnergy = overlay.prevEnergy * 0.80 + energy * 0.20;
        overlay.beatFlux = overlay.beatFlux * 0.86 + deltaE * 2.0;

        // Non-linear clockwise rotation speed (degrees/frame at 60fps):
        // Calm & slow during quiet parts (~0.12 deg/f), smoothly accelerates on climax (~0.68 deg/f)
        const intensity = Math.max(0.0, Math.min(1.0, energy * 1.15 + b * 0.40));
        const climaxCurve = Math.pow(intensity, 2.2);
        const fluxCurve = Math.pow(Math.min(1.0, overlay.beatFlux * 1.8), 1.8);
        const targetDeg = liveFrame
            ? (0.12 + climaxCurve * 0.48 + fluxCurve * 0.18)
            : 0.16;
        overlay.spinVelocityDeg = overlay.spinVelocityDeg * 0.92 + targetDeg * 0.08;
        overlay.rotationDeg = (overlay.rotationDeg + overlay.spinVelocityDeg) % 360.0;

        // Trigger lightweight GPU shockwave on strong bass hit
        if (liveFrame && overlay.waveProgress >= 1.0 && b > 0.30 && (b - overlay.prevBass) > 0.06) {
            overlay.waveProgress = 0.0;
            overlay.waveStrength = Math.min(1.0, b * 1.15);
        }
        overlay.prevBass = overlay.prevBass * 0.72 + b * 0.28;
        if (overlay.waveProgress < 1.0) {
            overlay.waveProgress = Math.min(1.0, overlay.waveProgress + 0.028);
        }

        // Update GPU bar delegates directly (4-fold mirrored osu!lazer symmetry + neighbor smoothing)
        const total = barRepeater.count;
        const quadrant = Math.max(1, Math.floor(total / 4));
        const halfQuad = Math.max(1, Math.floor(quadrant / 2));
        const phaseRad = overlay.rotationDeg * 0.01745329;

        const rawVals = new Array(total);
        for (let i = 0; i < total; ++i) {
            const qPos = i % quadrant;
            const mirrored = qPos < halfQuad ? qPos : (quadrant - 1 - qPos);
            const freqNorm = mirrored / Math.max(1, halfQuad - 1);
            const fIdx = freqNorm * Math.max(0, count - 1) * 0.72;
            const i0 = Math.floor(fIdx);
            const i1 = Math.min(Math.max(0, count - 1), i0 + 1);
            const frac = fIdx - i0;

            let v = 0.0;
            if (bars.length > 0 && i0 < bars.length) {
                const v0 = bars[i0];
                const v1 = i1 < bars.length ? bars[i1] : v0;
                v = v0 + (v1 - v0) * frac;
            }
            if (previewIdle) {
                v = 0.14 + 0.09 * Math.sin(phaseRad * 4.0 + i * 0.25)
                  + 0.05 * Math.cos(phaseRad * 7.0 - i * 0.15);
            }
            rawVals[i] = v;
        }

        const n = rawVals.length;
        for (let i = 0; i < n; ++i) {
            const item = barRepeater.itemAt(i);
            if (!item) continue;
            const prevV = rawVals[(i - 1 + n) % n];
            const nextV = rawVals[(i + 1) % n];
            const v = prevV * 0.20 + rawVals[i] * 0.60 + nextV * 0.20;

            if (v > item.peakVal) {
                item.peakVal = item.peakVal * 0.35 + v * 0.65;
            } else {
                item.peakVal = Math.max(0.0, item.peakVal * 0.915 - 0.004);
            }
            item.liveVal = v;
        }
    }

    // Master fade/scale container
    Item {
        id: stage
        anchors.fill: parent
        opacity: overlay.shown ? 1.0 : 0.0
        scale: overlay.shown ? 1.0 : 0.94

        Behavior on opacity {
            NumberAnimation {
                duration: overlay.shown ? 620 : 220
                easing.type: Easing.OutCubic
            }
        }
        Behavior on scale {
            NumberAnimation {
                duration: overlay.shown ? 660 : 240
                easing.type: Easing.OutCubic
            }
        }

        // Dimmed backdrop scrim synced with Theme.pillBg
        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(
                Theme.pillBg.r,
                Theme.pillBg.g,
                Theme.pillBg.b,
                overlay.service ? overlay.service.backdropOpacity : 0.55
            )
            Behavior on color {
                ColorAnimation { duration: 240; easing.type: Easing.OutCubic }
            }
        }

        // Pure-GPU expanding bass shockwave ring
        Rectangle {
            anchors.centerIn: parent
            width: overlay.baseRadius * 2.0
            height: width
            radius: width * 0.5
            color: "transparent"
            border.width: 2
            border.color: overlay.barColor
            visible: overlay.waveProgress < 1.0
            scale: 1.0 + (1.0 - Math.pow(1.0 - overlay.waveProgress, 2.4)) * 1.25
            opacity: (1.0 - overlay.waveProgress) * 0.20 * overlay.waveStrength
        }

        // Pure-GPU rotating radial spectrum ring (1 batched Scene Graph draw call!)
        Item {
            id: ringRoot
            anchors.centerIn: parent
            width: 1
            height: 1
            rotation: overlay.rotationDeg
            scale: overlay.pulseScale

            Repeater {
                id: barRepeater
                model: overlay.renderCount

                Item {
                    id: spoke
                    required property int index
                    property real liveVal: 0.0
                    property real peakVal: 0.0

                    readonly property real shapedLive: Math.pow(Math.max(0.0, Math.min(1.0, liveVal)), 0.80)
                    readonly property real shapedPeak: Math.pow(Math.max(0.0, Math.min(1.0, peakVal)), 0.82)
                    readonly property real liveLen: Math.max(4.0, shapedLive * overlay.maxBarLen)
                    readonly property real peakLen: Math.max(liveLen + 2.0, shapedPeak * overlay.maxBarLen * 1.06)

                    anchors.centerIn: parent
                    width: overlay.barWidth
                    height: 1
                    rotation: index * (360.0 / Math.max(1, overlay.renderCount))

                    // Layer A: Subtle translucent outer peak-hold echo bar
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: -(overlay.baseRadius + spoke.peakLen)
                        width: overlay.barWidth * 1.08
                        height: spoke.peakLen
                        radius: 1.5
                        color: overlay.barColor
                        opacity: 0.07 + spoke.shapedPeak * 0.14
                    }

                    // Layer B: Fine, crisp osu!-style main live spectrum bar
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: -(overlay.baseRadius + spoke.liveLen)
                        width: overlay.barWidth
                        height: spoke.liveLen
                        radius: 1
                        color: overlay.barColor
                        opacity: 0.18 + spoke.shapedLive * 0.36
                    }
                }
            }
        }

        // Centered full-bleed Paithosh shell logo:
        // Fixed iconSize (rasterized ONCE, zero CPU work per frame!) + pure GPU scale pulse
        Item {
            id: medallion
            anchors.centerIn: parent
            width: overlay.baseRadius * 2.0
            height: width
            scale: overlay.pulseScale

            SvgIcon {
                anchors.centerIn: parent
                sourceName: "paithosh"
                iconSize: Math.round(overlay.baseRadius * 2.0 / 0.75)
                preserveColor: true
            }
        }
    }

    // Drive 60fps updates on live spectrum frames
    Connections {
        target: overlay.service
        function onFrameTickChanged() {
            overlay._stepAnimation(true);
        }
    }

    // Keep smooth clockwise animation alive during Preview even if audio is silent
    Timer {
        interval: 16
        repeat: true
        running: overlay.shown && overlay.service && overlay.service.previewActive && !overlay.service.audioActive
        onTriggered: overlay._stepAnimation(false)
    }
}
