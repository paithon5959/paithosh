import QtQuick
import "../.."

Canvas {
    id: root

    property real progress: 0
    property real maxValue: 0
    property bool active: false
    property bool indeterminate: false
    property real cornerRadius: Theme.islandRadius
    property string tone: "accent" // "accent" | "ok" | "info" | "warn" | "danger"
    property color activeColorOverride: "transparent"
    property real strokeWidth: 2.5
    property real pad: 4

    readonly property real _targetFrac: {
        const raw = Number(progress || 0);
        if (!isFinite(raw) || raw <= 0) return 0.0;
        const norm = maxValue > 0 ? (raw / maxValue) : (raw > 1.0 ? (raw / 100.0) : raw);
        return Math.max(0.0, Math.min(1.0, norm));
    }

    property real _displayFrac: _targetFrac
    property real _indetPhase: 0.0

    Behavior on _displayFrac {
        NumberAnimation { duration: Theme.animMs(180, 90); easing.type: Easing.OutCubic }
    }

    readonly property color _resolvedColor: {
        if (activeColorOverride.a > 0) return activeColorOverride;
        if (tone === "ok") return Theme.ok;
        if (tone === "info") return Theme.info;
        if (tone === "warn") return Theme.warn;
        if (tone === "danger") return Theme.danger;
        return Theme.accent;
    }

    property color activeColor: _resolvedColor
    readonly property color trackColor: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.14)

    opacity: active ? 1.0 : 0.0
    visible: opacity > 0.01

    Behavior on opacity {
        NumberAnimation { duration: Theme.animMs(180, 90); easing.type: Easing.OutCubic }
    }
    Behavior on activeColor {
        ColorAnimation { duration: Theme.animMs(180, 90); easing.type: Easing.OutCubic }
    }

    NumberAnimation on _indetPhase {
        from: 0.0
        to: 1.0
        duration: Math.max(400, Math.round(1400 / Math.max(0.1, Theme.speedMultiplier)))
        loops: Animation.Infinite
        running: root.active && root.indeterminate && !Theme.reduceMotion && root.visible
    }

    onWidthChanged: if (visible) requestPaint()
    onHeightChanged: if (visible) requestPaint()
    onCornerRadiusChanged: if (visible) requestPaint()
    on_DisplayFracChanged: if (visible) requestPaint()
    on_IndetPhaseChanged: if (visible && indeterminate) requestPaint()
    onIndeterminateChanged: if (visible) requestPaint()
    onActiveColorChanged: if (visible) requestPaint()
    onTrackColorChanged: if (visible) requestPaint()
    onVisibleChanged: if (visible) requestPaint()

    onPaint: {
        const ctx = getContext("2d");
        ctx.reset();
        const rx = pad - 0.5;
        const ry = pad - 0.5;
        const rw = Math.max(2, width - pad * 2 + 1);
        const rh = Math.max(2, height - pad * 2 + 1);
        const rr = Math.max(0, Math.min(cornerRadius + 0.5, rw / 2, rh / 2));

        ctx.lineWidth = strokeWidth;
        ctx.lineCap = "round";
        ctx.lineJoin = "round";

        // Full perimeter track
        ctx.beginPath();
        ctx.roundedRect(rx, ry, rw, rh, rr, rr);
        ctx.strokeStyle = trackColor.toString();
        ctx.stroke();

        const topHalf = Math.max(0, rw / 2 - rr);
        const rightLen = Math.max(0, rh - 2 * rr);
        const bottomLen = Math.max(0, rw - 2 * rr);
        const leftLen = rightLen;
        const arcLen = Math.PI * rr / 2;
        const total = topHalf * 2 + rightLen + bottomLen + leftLen + arcLen * 4;
        if (total <= 0) return;

        function pointAt(dist) {
            let d = ((dist % total) + total) % total;
            const cx = rx + rw / 2;
            if (d <= topHalf) return [cx + d, ry];
            d -= topHalf;
            if (d <= arcLen && rr > 0) {
                const a = -Math.PI / 2 + (d / rr);
                return [rx + rw - rr + Math.cos(a) * rr, ry + rr + Math.sin(a) * rr];
            }
            d -= arcLen;
            if (d <= rightLen) return [rx + rw, ry + rr + d];
            d -= rightLen;
            if (d <= arcLen && rr > 0) {
                const a = (d / rr);
                return [rx + rw - rr + Math.cos(a) * rr, ry + rh - rr + Math.sin(a) * rr];
            }
            d -= arcLen;
            if (d <= bottomLen) return [rx + rw - rr - d, ry + rh];
            d -= bottomLen;
            if (d <= arcLen && rr > 0) {
                const a = Math.PI / 2 + (d / rr);
                return [rx + rr + Math.cos(a) * rr, ry + rh - rr + Math.sin(a) * rr];
            }
            d -= arcLen;
            if (d <= leftLen) return [rx, ry + rh - rr - d];
            d -= leftLen;
            if (d <= arcLen && rr > 0) {
                const a = Math.PI + (d / rr);
                return [rx + rr + Math.cos(a) * rr, ry + rr + Math.sin(a) * rr];
            }
            d -= arcLen;
            return [rx + rr + d, ry];
        }

        ctx.strokeStyle = activeColor.toString();

        if (indeterminate) {
            const segLen = total * 0.24;
            const startD = _indetPhase * total;
            const steps = 28;
            ctx.beginPath();
            const p0 = pointAt(startD);
            ctx.moveTo(p0[0], p0[1]);
            for (let i = 1; i <= steps; ++i) {
                const pt = pointAt(startD + (segLen * i) / steps);
                ctx.lineTo(pt[0], pt[1]);
            }
            ctx.stroke();
            return;
        }

        const frac = _displayFrac;
        if (frac <= 0.001) return;

        if (frac >= 0.999) {
            ctx.beginPath();
            ctx.roundedRect(rx, ry, rw, rh, rr, rr);
            ctx.stroke();
            return;
        }

        let rem = total * frac;
        const cx = rx + rw / 2;
        ctx.beginPath();
        ctx.moveTo(cx, ry);

        function lineSeg(x0, y0, x1, y1, len) {
            if (rem <= 0 || len <= 0) return;
            const t = Math.min(1, rem / len);
            ctx.lineTo(x0 + (x1 - x0) * t, y0 + (y1 - y0) * t);
            rem -= len;
        }
        function arcSeg(acx, acy, a0, a1) {
            if (rem <= 0 || rr <= 0) return;
            const len = (a1 - a0) * rr;
            const t = Math.min(1, rem / len);
            ctx.arc(acx, acy, rr, a0, a0 + (a1 - a0) * t, false);
            rem -= len;
        }

        // Clockwise from top-center
        lineSeg(cx, ry, rx + rw - rr, ry, topHalf);
        arcSeg(rx + rw - rr, ry + rr, -Math.PI / 2, 0);
        lineSeg(rx + rw, ry + rr, rx + rw, ry + rh - rr, rightLen);
        arcSeg(rx + rw - rr, ry + rh - rr, 0, Math.PI / 2);
        lineSeg(rx + rw - rr, ry + rh, rx + rr, ry + rh, bottomLen);
        arcSeg(rx + rr, ry + rh - rr, Math.PI / 2, Math.PI);
        lineSeg(rx, ry + rh - rr, rx, ry + rr, leftLen);
        arcSeg(rx + rr, ry + rr, Math.PI, 1.5 * Math.PI);
        lineSeg(rx + rr, ry, cx, ry, topHalf);

        ctx.stroke();
    }
}
