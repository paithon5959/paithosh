import QtQuick

// Preserves drag-release flick momentum when Wayland event batching drops
// QQuickFlickable's release velocity sample to zero (uses native Flickable.flick).
Flickable {
    id: root

    flickableDirection: Flickable.VerticalFlick

    property var _samples: []
    readonly property int _windowMs: 80
    readonly property int _maxReleaseLagMs: 70
    readonly property real _minFlickVelocity: 220

    function _computeFlickVelocity(samples, nowMs, maxVel) {
        if (!samples || samples.length < 2) return 0;
        const newest = samples[samples.length - 1];
        if (nowMs - newest.t > _maxReleaseLagMs) return 0;
        const oldest = samples[0];
        const dtMs = newest.t - oldest.t;
        if (dtMs < 12) return 0;
        // Flickable.flick() yVelocity has opposite sign to d(contentY)/dt.
        const rawV = -((newest.y - oldest.y) / (dtMs / 1000.0));
        const clampedV = Math.max(-maxVel, Math.min(maxVel, rawV));
        return Math.abs(clampedV) >= _minFlickVelocity ? clampedV : 0;
    }

    function _recordSample() {
        const now = Date.now();
        const cutoff = now - _windowMs;
        const prev = _samples;
        const next = [];
        for (let i = 0; i < prev.length; ++i) {
            if (prev[i].t >= cutoff) next.push(prev[i]);
        }
        if (next.length === 0 && prev.length > 0) next.push(prev[prev.length - 1]);
        next.push({ y: contentY, t: now });
        _samples = next;
    }

    onContentYChanged: {
        if (dragging) _recordSample();
    }

    onDraggingChanged: {
        if (dragging) {
            _samples = [{ y: contentY, t: Date.now() }];
            return;
        }
        const v = _computeFlickVelocity(_samples, Date.now(), maximumFlickVelocity);
        _samples = [];
        // Only rescue when Qt genuinely dropped release velocity to ~0.
        if (v !== 0 && !flicking && Math.abs(verticalVelocity) < 15) {
            flick(0, v);
        }
    }
}
