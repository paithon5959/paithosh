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
    readonly property real maxBarLen: baseRadius * 1.35
    readonly property int barCount: service ? service.barCount : 64
    readonly property string activePreset: service ? service.preset : "classic"
    // Overlapping full-circle peak passes: Classic = 4 (90 deg), Minimal = 3 (120 deg), Ambient = 5 (72 deg)
    readonly property int rounds: activePreset === "minimal" ? 3 : (activePreset === "ambient" ? 5 : 4)
    // Fixed high-resolution 200-bar ring for silky peak silhouettes and smooth valleys
    readonly property int renderCount: 200
    readonly property real bass: service ? service.bassLevel : 0.0
    readonly property real beatPunch: service ? service.beatPunch : 0.0
    readonly property real pulseScale: 1.0 + bass * 0.085 + beatPunch * 0.09
    // Crisp rays packed tightly around the circle
    readonly property real barWidth: Math.max(2.0, Math.min(4.0, (2 * Math.PI * baseRadius / Math.max(1, renderCount)) * 0.80))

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

    // Persistent 200-bin amplitude buffer + counter-clockwise indexOffset state
    property var freqAmps: []
    property var linearTemp: []
    property int indexOffset: 0
    property int frameCounter: 0
    property real previewPhase: 0.0

    // Single lightweight GPU shockwave ring state
    property real waveProgress: 1.0
    property real waveStrength: 0.0

    function _ensureBuffers(total) {
        if (!overlay.freqAmps || overlay.freqAmps.length !== total) {
            const buf = new Array(total);
            const tmp = new Array(total);
            for (let i = 0; i < total; ++i) {
                buf[i] = 0.0;
                tmp[i] = 0.0;
            }
            overlay.freqAmps = buf;
            overlay.linearTemp = tmp;
        }
    }

    // Remap CAVA's logarithmic 40Hz..14kHz bars onto a 200-bin linear frequency grid
    // with natural 1/f spectral roll-off so bass/low-mids form prominent smooth peaks
    // and higher frequencies remain low and silky.
    function _buildLinearSpectrum(bars, count, total, previewIdle) {
        const tmp = overlay.linearTemp;
        if (previewIdle) {
            for (let k = 0; k < total; ++k) {
                const slope = 1.0 / (1.0 + Math.pow(k / 14.0, 1.55));
                const pulse = 0.55 + 0.45 * Math.sin(overlay.previewPhase * 2.4 - k * 0.14);
                tmp[k] = Math.max(0.0, slope * pulse * 0.85);
            }
            return;
        }

        if (bars.length === 0 || count <= 0) {
            for (let k = 0; k < total; ++k) tmp[k] = 0.0;
            return;
        }

        const fMin = 40.0;
        const fMax = 14000.0;
        const logRatio = Math.log(fMax / fMin);
        const maxIdx = Math.min(bars.length - 1, count - 1);

        for (let k = 0; k < total; ++k) {
            const freq = fMin + (k / Math.max(1, total - 1)) * (fMax - fMin);
            const cavaPos = (Math.log(freq / fMin) / logRatio) * maxIdx;
            const i0 = Math.max(0, Math.min(maxIdx, Math.floor(cavaPos)));
            const i1 = Math.min(maxIdx, i0 + 1);
            const frac = cavaPos - i0;
            const raw = bars[i0] + (bars[i1] - bars[i0]) * frac;

            // Natural linear-FFT spectral roll-off (strong bass peak, smooth low valleys)
            const slope = 1.0 / (1.0 + Math.pow(k / 13.0, 1.48));
            tmp[k] = Math.pow(Math.max(0.0, raw), 1.35) * slope;
        }
    }

    function _stepAnimation(liveFrame) {
        const b = overlay.bass;
        const punch = overlay.beatPunch;
        const bars = (overlay.service && overlay.service.bars) ? overlay.service.bars : [];
        const count = overlay.barCount;
        const previewIdle = overlay.service && overlay.service.previewActive && !overlay.service.audioActive;

        if (previewIdle) {
            overlay.previewPhase += 0.05;
        }

        // Trigger lightweight GPU shockwave on crisp kick/bass transient
        if (liveFrame && overlay.waveProgress >= 1.0 && punch > 0.14 && b > 0.28) {
            overlay.waveProgress = 0.0;
            overlay.waveStrength = Math.min(1.0, (b * 0.75 + punch * 0.65));
        }
        if (overlay.waveProgress < 1.0) {
            overlay.waveProgress = Math.min(1.0, overlay.waveProgress + 0.028);
        }

        const total = barRepeater.count;
        if (total <= 0) return;
        overlay._ensureBuffers(total);
        const amps = overlay.freqAmps;
        const tmp = overlay.linearTemp;

        // 1. Per-frame smooth decay: decayFactor * (amp + 0.03), where decayFactor = 16.67ms * 0.0024
        const decayFactor = 0.04;
        for (let i = 0; i < total; ++i) {
            if (amps[i] > 0.0) {
                amps[i] = Math.max(0.0, amps[i] - decayFactor * (amps[i] + 0.03));
            }
        }

        // 2. Every ~50ms (3 frames at 60fps), sample linear spectrum into ring with
        //    (i + indexOffset) % total and increment indexOffset by +5 -> glides COUNTER-CLOCKWISE
        overlay.frameCounter = (overlay.frameCounter + 1) % 3;
        if (overlay.frameCounter === 0) {
            overlay._buildLinearSpectrum(bars, count, total, previewIdle);

            for (let i = 0; i < total; ++i) {
                const targetAmp = tmp[(i + overlay.indexOffset) % total];
                if (targetAmp > amps[i]) {
                    amps[i] = targetAmp;
                }
            }
            overlay.indexOffset = (overlay.indexOffset + 5) % total;
        }

        // 3. Composite overlapping full-circle rounds (3, 4, or 5 peaks) with gentle shoulder smoothing
        const rounds = overlay.rounds;
        const stride = total / rounds;
        const comp = new Array(total);
        for (let i = 0; i < total; ++i) {
            let maxA = 0.0;
            let sumA = 0.0;
            for (let r = 0; r < rounds; ++r) {
                const src = Math.floor(i + r * stride) % total;
                const a = amps[src];
                if (a > maxA) maxA = a;
                sumA += a;
            }
            // Dominant peak height + subtle overlap boost from trailing passes
            comp[i] = Math.min(1.0, maxA + (sumA - maxA) * 0.22);
        }

        // Gentle 3-tap feathering keeps valleys and peak shoulders silky smooth
        for (let i = 0; i < total; ++i) {
            const item = barRepeater.itemAt(i);
            if (!item) continue;
            const prevA = comp[(i - 1 + total) % total];
            const nextA = comp[(i + 1) % total];
            item.amp = prevA * 0.14 + comp[i] * 0.72 + nextA * 0.14;
        }
    }

    // Fullscreen dimmed backdrop scrim (stays 100% edge-to-edge, never scales inward)
    Rectangle {
        id: backdropScrim
        anchors.fill: parent
        opacity: overlay.shown ? 1.0 : 0.0
        color: Qt.rgba(
            Theme.pillBg.r,
            Theme.pillBg.g,
            Theme.pillBg.b,
            overlay.service ? overlay.service.backdropOpacity : 0.55
        )
        Behavior on opacity {
            NumberAnimation {
                duration: Theme.reduceMotion ? 110 : Math.max(80, Math.round((overlay.shown ? 620 : 220) / Math.max(0.1, Theme.speedMultiplier)))
                easing.type: Easing.OutCubic
            }
        }
        Behavior on color {
            ColorAnimation { duration: 240; easing.type: Easing.OutCubic }
        }
    }

    // Master fade/scale container for ring, shockwave, and centered logo
    Item {
        id: stage
        anchors.fill: parent
        opacity: overlay.shown ? 1.0 : 0.0
        scale: overlay.shown ? 1.0 : 0.94

        Behavior on opacity {
            NumberAnimation {
                duration: Theme.reduceMotion ? 110 : Math.max(80, Math.round((overlay.shown ? 620 : 220) / Math.max(0.1, Theme.speedMultiplier)))
                easing.type: Easing.OutCubic
            }
        }
        Behavior on scale {
            NumberAnimation {
                duration: Theme.reduceMotion ? 110 : Math.max(80, Math.round((overlay.shown ? 660 : 240) / Math.max(0.1, Theme.speedMultiplier)))
                easing.type: Easing.OutCubic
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

        // Pure-GPU stationary radial spectrum ring (peaks glide counter-clockwise via indexOffset)
        Item {
            id: ringRoot
            anchors.centerIn: parent
            width: 1
            height: 1
            scale: overlay.pulseScale

            Repeater {
                id: barRepeater
                model: overlay.renderCount

                Item {
                    id: spoke
                    required property int index
                    property real amp: 0.0

                    readonly property real barLen: amp > 0.002 ? (amp * overlay.maxBarLen) : 0.0

                    anchors.centerIn: parent
                    width: overlay.barWidth
                    height: 1
                    rotation: index * (360.0 / Math.max(1, overlay.renderCount))

                    // Single flat Theme.accent ray (clean dead-zone at 0 for smooth valleys)
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: -(overlay.baseRadius + spoke.barLen)
                        width: overlay.barWidth
                        height: spoke.barLen
                        radius: 1
                        color: overlay.barColor
                        opacity: spoke.amp > 0.002 ? (0.24 + spoke.amp * 0.66) : 0.0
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
