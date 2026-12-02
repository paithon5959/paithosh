import QtQuick
import ".."
import "common"

Item {
    id: root

    property bool open: false
    property string side: "right" // "right" (buds from mainPill right edge) or "left" (buds from mainPill left edge)
    property real targetWidth: 160
    property real pillHeight: Theme.islandHeight
    property real splitGap: Theme.splitGap
    property bool gooeyActive: Theme.effectiveGooey
    property color fallbackBorderColor: Theme.borderSubtle
    default property alias content: innerContent.data

    // Smoothly tracks live content width changes (e.g., track title switch) while already open
    property real _smoothTargetWidth: Math.max(pillHeight, targetWidth)
    onTargetWidthChanged: _smoothTargetWidth = Math.max(pillHeight, targetWidth)
    Behavior on _smoothTargetWidth {
        enabled: root.open && root._initialized
        NumberAnimation {
            duration: Theme.smoothMs
            easing.type: Easing.OutCubic
        }
    }

    // Animated choreography state (synced 1:1 with gooSource background Rectangle)
    property real bgOffsetX: -pillHeight
    property real expandProgress: 0.0
    property real contentOpacity: 0.0
    property real contentScale: 0.80
    property real _fallbackOpacity: 0.0
    property bool _initialized: false

    readonly property real bgWidth: Math.max(pillHeight, pillHeight + (_smoothTargetWidth - pillHeight) * expandProgress)
    readonly property real bgX: side === "left" ? (width - bgWidth - bgOffsetX) : bgOffsetX
    readonly property bool bgVisible: open || bgOffsetX > (-pillHeight + 0.5) || _fallbackOpacity > 0.01
    readonly property real bgOpacity: gooeyActive ? (bgVisible ? 1.0 : 0.0) : _fallbackOpacity

    function _ms(base) {
        if (Theme.reduceMotion) return Math.min(Theme.smoothMs, 110);
        return Math.max(40, Math.round(base / Math.max(0.5, Theme.speedMultiplier)));
    }

    // Layout footprint in parent Row (grows seamlessly from 0 -> splitGap + targetWidth so stageContainer re-centers smoothly)
    implicitHeight: pillHeight
    height: pillHeight
    width: Math.max(0, bgOffsetX + bgWidth)
    visible: bgVisible
    clip: false

    Component.onCompleted: {
        if (open) {
            bgOffsetX = splitGap;
            expandProgress = 1.0;
            contentOpacity = 1.0;
            contentScale = 1.0;
            _fallbackOpacity = 1.0;
        } else {
            bgOffsetX = -pillHeight;
            expandProgress = 0.0;
            contentOpacity = 0.0;
            contentScale = 0.80;
            _fallbackOpacity = 0.0;
        }
        _initialized = true;
    }

    onOpenChanged: {
        if (!_initialized) return;
        if (open) {
            closeAnim.stop();
            openAnim.restart();
        } else {
            openAnim.stop();
            closeAnim.restart();
        }
    }

    onSplitGapChanged: {
        if (open && !openAnim.running && !closeAnim.running) {
            bgOffsetX = splitGap;
        }
    }

    // Open choreography: 1) Droplet buds gently from inside mainPill -> stretches hourglass neck (~5 frames) -> snaps with elastic overshoot
    //                    2) Droplet expands smoothly to full pill width
    //                    3) Foreground content fades & scales cleanly from center once pill has room (zero clipped glyphs)
    ParallelAnimation {
        id: openAnim

        NumberAnimation {
            target: root
            property: "bgOffsetX"
            to: root.splitGap
            duration: root._ms(520)
            easing.type: Theme.reduceMotion ? Easing.OutCubic : Easing.BezierSpline
            easing.bezierCurve: [0.32, 0.08, 0.26, 1.22, 1.0, 1.0]
        }

        SequentialAnimation {
            PauseAnimation { duration: Theme.reduceMotion ? 0 : root._ms(150) }
            NumberAnimation {
                target: root
                property: "expandProgress"
                to: 1.0
                duration: root._ms(390)
                easing.type: Theme.reduceMotion ? Easing.OutCubic : Easing.OutBack
                easing.overshoot: Theme.reduceMotion ? 0.0 : 0.65
            }
        }

        SequentialAnimation {
            PauseAnimation { duration: Theme.reduceMotion ? 0 : root._ms(210) }
            ParallelAnimation {
                NumberAnimation {
                    target: root
                    property: "contentOpacity"
                    to: 1.0
                    duration: root._ms(220)
                    easing.type: Easing.OutCubic
                }
                NumberAnimation {
                    target: root
                    property: "contentScale"
                    to: 1.0
                    duration: root._ms(320)
                    easing.type: Theme.reduceMotion ? Easing.OutCubic : Easing.OutBack
                    easing.overshoot: Theme.reduceMotion ? 0.0 : 0.85
                }
            }
        }

        NumberAnimation {
            target: root
            property: "_fallbackOpacity"
            to: 1.0
            duration: root._ms(200)
            easing.type: Easing.OutCubic
        }
    }

    // Close choreography: 1) Content fades immediately (zero mid-letter clip)
    //                     2) Pill collapses back to round droplet
    //                     3) Droplet pulls back into mainPill, re-forming liquid neck before merging cleanly
    ParallelAnimation {
        id: closeAnim

        NumberAnimation {
            target: root
            property: "contentOpacity"
            to: 0.0
            duration: root._ms(110)
            easing.type: Easing.OutCubic
        }

        NumberAnimation {
            target: root
            property: "contentScale"
            to: 0.82
            duration: root._ms(140)
            easing.type: Easing.OutCubic
        }

        NumberAnimation {
            target: root
            property: "expandProgress"
            to: 0.0
            duration: root._ms(210)
            easing.type: Easing.InOutCubic
        }

        SequentialAnimation {
            PauseAnimation { duration: Theme.reduceMotion ? 0 : root._ms(65) }
            NumberAnimation {
                target: root
                property: "bgOffsetX"
                to: -root.pillHeight
                duration: root._ms(340)
                easing.type: Easing.InOutCubic
            }
        }

        SequentialAnimation {
            PauseAnimation { duration: Theme.reduceMotion ? 0 : root._ms(180) }
            NumberAnimation {
                target: root
                property: "_fallbackOpacity"
                to: 0.0
                duration: root._ms(180)
                easing.type: Easing.OutCubic
            }
        }
    }

    // Foreground clipped pill frame (1:1 synced with gooSource background)
    AdaptiveClipRect {
        id: pillFrame
        x: root.bgX
        y: 0
        width: root.bgWidth
        height: root.pillHeight
        radius: Theme.islandRadius
        color: "transparent"
        border.width: root.gooeyActive ? 0 : 1
        border.color: root.fallbackBorderColor
        opacity: root.gooeyActive ? 1.0 : root._fallbackOpacity
        clip: true

        Item {
            id: innerContent
            anchors.fill: parent
            opacity: root.contentOpacity
            scale: root.contentScale
            transformOrigin: Item.Center
        }
    }
}
