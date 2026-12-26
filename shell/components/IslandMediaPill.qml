import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import ".."
import "../services"
import "common"

LiquidSplitSlot {
    id: mediaSlot

    property bool animActive: true
    property bool lockMode: false
    signal hoveredChangedTo(bool isHovered)
    signal rightClicked()

    targetWidth: Math.min(248, Math.max(176, Math.ceil(mediaTextCol.implicitWidth) + 104))

    Item {
        id: mediaPill
        anchors.fill: parent
        clip: true
        scale: mediaMouse.pressed ? 0.96 : 1.0
        Behavior on scale {
            NumberAnimation {
                duration: Theme.reduceMotion ? 90 : Math.max(80, Math.round(180 / Math.max(0.1, Theme.speedMultiplier)))
                easing.type: Theme.reduceMotion ? Easing.OutCubic : Easing.OutBack
                easing.overshoot: Theme.reduceMotion ? 0.0 : Theme.springOvershoot
            }
        }

        // Subtle hover wash inside clipped pill bounds
        Rectangle {
            anchors.fill: parent
            radius: Theme.islandRadius
            color: Theme.cardHover
            opacity: mediaMouse.containsMouse ? 0.55 : 0.0
            Behavior on opacity {
                NumberAnimation {
                    duration: Math.max(60, Math.round(160 / Math.max(0.1, Theme.speedMultiplier)))
                    easing.type: Easing.OutCubic
                }
            }
        }

        RowLayout {
            id: mediaRow
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 14
            spacing: 10

            // 36x36 live progress ring wrapping 28x28 circular cover art
            Item {
                id: artRingWrap
                Layout.preferredWidth: 36
                Layout.preferredHeight: 36
                Layout.alignment: Qt.AlignVCenter

                Canvas {
                    id: progressRing
                    anchors.fill: parent
                    property real pct: Math.max(0, Math.min(1, Number(MediaService.progress || 0)))
                    property color ringColor: MediaService.isPlaying ? Theme.accent : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.45)
                    property color trackColor: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.14)
                    onPctChanged: if (mediaSlot.open && mediaSlot.visible) requestPaint()
                    onRingColorChanged: if (mediaSlot.open && mediaSlot.visible) requestPaint()
                    onTrackColorChanged: if (mediaSlot.open && mediaSlot.visible) requestPaint()
                    onWidthChanged: if (mediaSlot.open && mediaSlot.visible) requestPaint()
                    Component.onCompleted: if (mediaSlot.open && mediaSlot.visible) requestPaint()
                    Connections {
                        target: mediaSlot
                        function onOpenChanged() {
                            if (mediaSlot.open && mediaSlot.visible) progressRing.requestPaint();
                        }
                        function onVisibleChanged() {
                            if (mediaSlot.open && mediaSlot.visible) progressRing.requestPaint();
                        }
                    }

                    SequentialAnimation {
                        id: mixRingPulse
                        running: MediaService.isMixing && mediaSlot.open && !Theme.reduceMotion && mediaSlot.animActive
                        loops: Animation.Infinite
                        onStopped: progressRing.opacity = 1.0
                        NumberAnimation {
                            target: progressRing
                            property: "opacity"
                            to: 0.25
                            duration: Math.max(80, Math.round(450 / Math.max(0.1, Theme.speedMultiplier)))
                            easing.type: Easing.InOutSine
                        }
                        NumberAnimation {
                            target: progressRing
                            property: "opacity"
                            to: 1.0
                            duration: Math.max(80, Math.round(450 / Math.max(0.1, Theme.speedMultiplier)))
                            easing.type: Easing.InOutSine
                        }
                    }

                    onPaint: {
                        const ctx = getContext("2d");
                        ctx.reset();
                        const cx = width / 2;
                        const cy = height / 2;
                        const r = Math.min(cx, cy) - 1.5;

                        ctx.lineWidth = 2;
                        ctx.lineCap = "round";

                        ctx.beginPath();
                        ctx.strokeStyle = trackColor;
                        ctx.arc(cx, cy, r, 0, Math.PI * 2);
                        ctx.stroke();

                        if (pct > 0.005) {
                            ctx.beginPath();
                            ctx.strokeStyle = ringColor;
                            ctx.arc(cx, cy, r, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * pct);
                            ctx.stroke();
                        }
                    }
                }

                Rectangle {
                    id: artCircle
                    width: 28
                    height: 28
                    radius: 14
                    anchors.centerIn: parent
                    color: Theme.surfaceRaised
                    border.width: 1
                    border.color: Theme.borderSubtle
                    clip: true

                    Image {
                        id: artImg
                        anchors.fill: parent
                        source: MediaService.trackArtUrl
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        smooth: true
                        visible: false
                        layer.enabled: mediaSlot.open && mediaSlot.visible && artImg.status === Image.Ready
                    }

                    Rectangle {
                        id: artMask
                        anchors.fill: parent
                        radius: width / 2
                        color: "white"
                        visible: false
                        layer.enabled: artImg.layer.enabled
                    }

                    MultiEffect {
                        anchors.fill: parent
                        source: artImg
                        maskEnabled: true
                        maskSource: artMask
                        maskThresholdMin: 0.5
                        maskSpreadAtMin: 1.0
                        visible: artImg.status === Image.Ready
                    }

                    SvgIcon {
                        anchors.centerIn: parent
                        sourceName: "music"
                        iconSize: 13
                        color: Theme.textSub
                        visible: artImg.status !== Image.Ready
                    }
                }
            }

            // Dual-line track info with strict containment & animated mix sequence
            // _displayMixPhase: 0 = current track, 1 = "Next track...", 2 = next title & artist
            ColumnLayout {
                id: mediaTextCol
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.alignment: Qt.AlignVCenter
                spacing: 0
                clip: true

                readonly property bool mixActive: MediaService.isMixing && MediaService.nextTrackTitle !== ""
                property int _displayMixPhase: 0
                property int _targetMixPhase: 0

                transform: Translate { id: mediaTextSlide; y: 0 }

                function transitionToPhase(nextPhase) {
                    if (nextPhase === _displayMixPhase && !_mixSwapAnim.running) return;
                    _targetMixPhase = nextPhase;
                    _mixSwapAnim.stop();
                    _mixSwapAnim.restart();
                }

                onMixActiveChanged: {
                    _mixRevealTimer.stop();
                    if (mixActive) {
                        transitionToPhase(1);
                        _mixRevealTimer.restart();
                    } else {
                        transitionToPhase(0);
                    }
                }

                Timer {
                    id: _mixRevealTimer
                    repeat: false
                    interval: Theme.reduceMotion ? 1000 : Math.max(250, Math.round(1350 / Math.max(0.1, Theme.speedMultiplier)))
                    onTriggered: {
                        if (mediaTextCol.mixActive) {
                            mediaTextCol.transitionToPhase(2);
                        }
                    }
                }

                SequentialAnimation {
                    id: _mixSwapAnim
                    ParallelAnimation {
                        NumberAnimation {
                            target: mediaTextCol
                            property: "opacity"
                            to: 0.0
                            duration: Theme.reduceMotion ? 90 : Math.max(60, Math.round(140 / Math.max(0.1, Theme.speedMultiplier)))
                            easing.type: Easing.OutCubic
                        }
                        NumberAnimation {
                            target: mediaTextSlide
                            property: "y"
                            to: Theme.reduceMotion ? 0 : -5
                            duration: Theme.reduceMotion ? 90 : Math.max(60, Math.round(140 / Math.max(0.1, Theme.speedMultiplier)))
                            easing.type: Easing.OutCubic
                        }
                    }
                    ScriptAction {
                        script: {
                            mediaTextCol._displayMixPhase = mediaTextCol._targetMixPhase;
                            mediaTextSlide.y = Theme.reduceMotion ? 0 : 5;
                        }
                    }
                    ParallelAnimation {
                        NumberAnimation {
                            target: mediaTextCol
                            property: "opacity"
                            to: 1.0
                            duration: Theme.reduceMotion ? 90 : Math.max(80, Math.round(220 / Math.max(0.1, Theme.speedMultiplier)))
                            easing.type: Easing.OutCubic
                        }
                        NumberAnimation {
                            target: mediaTextSlide
                            property: "y"
                            to: 0
                            duration: Theme.reduceMotion ? 90 : Math.max(80, Math.round(220 / Math.max(0.1, Theme.speedMultiplier)))
                            easing.type: Easing.OutCubic
                        }
                    }
                }

                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: mediaTextCol._displayMixPhase === 1
                        ? "Next track..."
                        : (mediaTextCol._displayMixPhase === 2 && MediaService.nextTrackTitle !== ""
                            ? MediaService.nextTrackTitle
                            : MediaService.trackTitle)
                    color: mediaTextCol._displayMixPhase > 0
                        ? Theme.accent
                        : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.94)
                    font.family: Theme.fontSans
                    font.pixelSize: 13
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    Behavior on color {
                        ColorAnimation {
                            duration: Math.max(60, Math.round(200 / Math.max(0.1, Theme.speedMultiplier)))
                            easing.type: Easing.OutCubic
                        }
                    }
                }

                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: mediaTextCol._displayMixPhase === 1
                        ? ""
                        : (mediaTextCol._displayMixPhase === 2
                            ? MediaService.nextTrackArtist
                            : MediaService.trackArtist)
                    visible: text !== ""
                    color: Theme.textSub
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    font.weight: Font.Normal
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }
            }

            // Compact 3-bar equalizer glyph on the right
            Row {
                id: eq
                Layout.alignment: Qt.AlignVCenter
                spacing: 2.5
                height: 16
                readonly property var maxH: [10, 16, 12]
                readonly property var durs: [420, 340, 480]
                Repeater {
                    model: 3
                    delegate: Rectangle {
                        required property int index
                        id: bar
                        width: 2.5
                        radius: 1.25
                        height: eq.maxH[index]
                        y: Math.round((eq.height - height) / 2)
                        color: MediaService.isPlaying ? Theme.accent : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.40)
                        Behavior on color {
                            ColorAnimation {
                                duration: Math.max(60, Math.round(200 / Math.max(0.1, Theme.speedMultiplier)))
                                easing.type: Easing.OutCubic
                            }
                        }
                        transform: Scale { id: sc; origin.y: bar.height / 2; yScale: 0.3 }

                        SequentialAnimation {
                            running: MediaService.isPlaying && mediaSlot.open && !Theme.reduceMotion && mediaSlot.animActive
                            loops: Animation.Infinite
                            onStopped: sc.yScale = 0.3
                            NumberAnimation { target: sc; property: "yScale"; to: 1.0; duration: eq.durs[index]; easing.type: Easing.InOutSine }
                            NumberAnimation { target: sc; property: "yScale"; to: 0.3; duration: eq.durs[index]; easing.type: Easing.InOutSine }
                        }
                    }
                }
            }
        }

        MouseArea {
            id: mediaMouse
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: mediaSlot.lockMode ? Qt.LeftButton : (Qt.LeftButton | Qt.RightButton)
            cursorShape: Qt.ArrowCursor
            onEntered: mediaSlot.hoveredChangedTo(true)
            onExited: mediaSlot.hoveredChangedTo(false)
            onClicked: function(mouse) {
                if (!mediaSlot.lockMode && mouse.button === Qt.RightButton) {
                    mediaSlot.rightClicked();
                } else if (mediaSlot.lockMode && MediaService.isPlaying) {
                    SoundService.fadeOutMediaAndRun(550, function() {
                        if (MediaService.isPlaying) MediaService.togglePlay();
                    });
                } else {
                    MediaService.togglePlay();
                }
            }
        }
    }
}
