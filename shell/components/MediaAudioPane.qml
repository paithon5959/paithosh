import QtQuick
import QtQuick.Layouts
import QtMultimedia
import ".."
import "common"
import "ui" as UI
import "../services"

Item {
    id: root

    property url source: ""
    property string title: ""
    property string metaText: ""
    property bool active: false
    property bool entered: false
    property real lastVolume: 0.85
    property bool looping: false

    readonly property var speedSteps: [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]
    property int speedIdx: 2
    property bool scrubbing: false
    property real scrubRatio: 0
    property string pulseIcon: ""

    readonly property bool isPlaying: player.playbackState === MediaPlayer.PlayingState
    readonly property bool _shouldDuckMusic: root.active
        && isPlaying
        && !audioOut.muted
        && audioOut.volume > 0.01

    readonly property int _enterMs: Math.max(60, Math.round((Theme.reduceMotion ? 105 : 280) / Math.max(0.1, Theme.speedMultiplier)))
    readonly property int _exitMs: Math.max(50, Math.round((Theme.reduceMotion ? 90 : 165) / Math.max(0.1, Theme.speedMultiplier)))
    readonly property int _fadeMs: Math.max(50, Math.round((Theme.reduceMotion ? 95 : 210) / Math.max(0.1, Theme.speedMultiplier)))
    readonly property real _overshoot: Theme.reduceMotion ? 0.0 : 0.78

    readonly property real _liveRatio: player.duration > 0 ? Math.max(0, Math.min(1, player.position / player.duration)) : 0
    readonly property real _displayRatio: root.scrubbing ? root.scrubRatio : _liveRatio
    readonly property int _waveCount: 52

    // Deterministic envelope seeded gently from track title so every file feels distinct
    readonly property int _waveSeed: {
        const s = root.title || "audio";
        let h = 17;
        for (let i = 0; i < s.length; i++) h = (h * 31 + s.charCodeAt(i)) & 0x7fff;
        return h;
    }

    on_ShouldDuckMusicChanged: ModuleApi.emit("audio.duck", {
        source: "files-audio",
        active: _shouldDuckMusic,
        label: "File Manager Audio"
    })

    signal openExternalRequested()

    function formatTime(ms) {
        const totalSec = Math.max(0, Math.floor((ms || 0) / 1000));
        const h = Math.floor(totalSec / 3600);
        const m = Math.floor((totalSec % 3600) / 60);
        const s = totalSec % 60;
        const mm = (h > 0 && m < 10 ? "0" : "") + m;
        const ss = (s < 10 ? "0" : "") + s;
        return h > 0 ? (h + ":" + mm + ":" + ss) : (mm + ":" + ss);
    }

    function formatSpeed(val) {
        return (Math.round(val * 100) / 100) + "×";
    }

    function triggerPulse(iconName) {
        pulseIcon = iconName;
        pulseAnim.stop();
        pulseAnim.restart();
    }

    function togglePlay() {
        if (player.error !== MediaPlayer.NoError) return;
        if (player.playbackState === MediaPlayer.PlayingState) {
            player.pause();
            triggerPulse("media-pause");
        } else {
            if (player.mediaStatus === MediaPlayer.EndOfMedia) player.position = 0;
            player.play();
            triggerPulse("media-play");
        }
    }

    function toggleLoop() {
        looping = !looping;
    }

    function seekRelative(deltaMs) {
        if (player.duration <= 0) return;
        const next = Math.max(0, Math.min(player.duration, player.position + deltaMs));
        player.position = next;
    }

    function toggleMute() {
        if (audioOut.muted || audioOut.volume <= 0.01) {
            audioOut.muted = false;
            if (audioOut.volume <= 0.01) audioOut.volume = Math.max(0.2, lastVolume);
        } else {
            lastVolume = audioOut.volume;
            audioOut.muted = true;
        }
    }

    function cycleSpeed(delta) {
        const len = speedSteps.length;
        speedIdx = ((speedIdx + delta) % len + len) % len;
        player.playbackRate = speedSteps[speedIdx];
    }

    function resetSpeed() {
        speedIdx = 2;
        player.playbackRate = 1.0;
    }

    function stopMedia() {
        player.stop();
        player.source = "";
        ModuleApi.emit("audio.duck", { source: "files-audio", active: false, label: "" });
    }

    onSourceChanged: {
        scrubbing = false;
        scrubRatio = 0;
        player.stop();
        player.source = source;
        player.playbackRate = speedSteps[speedIdx];
        if (active && source.toString() !== "") {
            player.play();
        }
    }

    onActiveChanged: {
        if (!active) {
            player.pause();
        } else if (source.toString() !== "" && player.source.toString() !== source.toString()) {
            player.source = source;
            player.playbackRate = speedSteps[speedIdx];
            player.play();
        }
    }

    Component.onCompleted: {
        if (active && source.toString() !== "") {
            player.source = source;
            player.playbackRate = speedSteps[speedIdx];
            player.play();
        }
    }

    Component.onDestruction: stopMedia()

    AudioOutput {
        id: audioOut
        volume: 0.85
        muted: false
    }

    MediaPlayer {
        id: player
        audioOutput: audioOut
        loops: root.looping ? MediaPlayer.Infinite : 1
        playbackRate: root.speedSteps[root.speedIdx]
    }

    SequentialAnimation {
        id: pulseAnim
        ParallelAnimation {
            NumberAnimation { target: pulseBadge; property: "opacity"; from: 0.0; to: 0.92; duration: Math.max(40, Math.round(120 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutCubic }
            NumberAnimation { target: pulseBadge; property: "scale"; from: 0.78; to: 1.0; duration: Math.max(50, Math.round(190 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Theme.reduceMotion ? Easing.OutCubic : Easing.OutBack; easing.overshoot: Theme.reduceMotion ? 0.0 : Theme.springOvershoot }
        }
        PauseAnimation { duration: Math.max(40, Math.round(180 / Math.max(0.1, Theme.speedMultiplier))) }
        ParallelAnimation {
            NumberAnimation { target: pulseBadge; property: "opacity"; to: 0.0; duration: Math.max(50, Math.round(200 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutCubic }
            NumberAnimation { target: pulseBadge; property: "scale"; to: 1.14; duration: Math.max(50, Math.round(200 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutCubic }
        }
    }

    // FULL-BLEED AUDIO STAGE
    Rectangle {
        id: audioStage
        anchors.fill: parent
        anchors.margins: 8
        radius: 12
        color: Theme.surfaceBg
        border.width: 1
        border.color: Theme.borderSubtle
        clip: true
        scale: root.entered ? 1.0 : 0.96
        opacity: root.entered ? 1.0 : 0.0
        Behavior on scale { NumberAnimation { duration: root.entered ? root._enterMs : root._exitMs; easing.type: (root.entered && !Theme.reduceMotion) ? Easing.OutBack : Easing.OutCubic; easing.overshoot: root._overshoot } }
        Behavior on opacity { NumberAnimation { duration: root.entered ? root._fadeMs : root._exitMs; easing.type: Easing.OutCubic } }

        ColumnLayout {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: -20
            width: Math.min(540, Math.max(220, parent.width - 140))
            spacing: 16
            opacity: player.error === MediaPlayer.NoError ? 1.0 : 0.0
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: Math.max(60, Math.round(180 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutCubic } }

            // Tactile Concentric Disc Well (click to toggle play/pause)
            Rectangle {
                id: discWell
                Layout.alignment: Qt.AlignHCenter
                width: 112; height: 112; radius: 26
                color: discMouse.containsMouse ? Theme.cardHover : Theme.surfaceRaised
                border.width: root.isPlaying ? 1.5 : 1
                border.color: root.isPlaying
                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45)
                    : Theme.borderSubtle
                scale: discMouse.pressed ? 0.94 : 1.0
                clip: true
                Behavior on color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
                Behavior on border.color { ColorAnimation { duration: 200; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: Math.max(60, Math.round(180 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Theme.reduceMotion ? Easing.OutCubic : Easing.OutBack; easing.overshoot: Theme.reduceMotion ? 0.0 : Theme.springOvershoot } }

                Rectangle {
                    id: vinylRing
                    anchors.centerIn: parent
                    width: 76; height: 76; radius: 38
                    color: Theme.pillBg
                    border.width: 1; border.color: Theme.borderSubtle

                    RotationAnimator on rotation {
                        from: 0
                        to: 360
                        duration: Math.max(4000, Math.round(18000 / Math.max(0.1, Theme.speedMultiplier)))
                        loops: Animation.Infinite
                        running: root.isPlaying && root.active && !Theme.reduceMotion
                    }

                    // Subtle groove tick so slow rotation is perceptibly tactile
                    Rectangle {
                        width: 4; height: 4; radius: 2
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.top: parent.top
                        anchors.topMargin: 8
                        color: root.isPlaying ? Theme.accent : Theme.textMuted
                        opacity: root.isPlaying ? 0.75 : 0.35
                    }

                    Rectangle {
                        anchors.centerIn: parent
                        width: 34; height: 34; radius: 17
                        color: root.isPlaying
                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.16)
                            : Theme.surfaceRaised
                        border.width: 1
                        border.color: root.isPlaying
                            ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.38)
                            : Theme.borderSubtle

                        SvgIcon {
                            anchors.centerIn: parent
                            sourceName: "music"
                            iconSize: 16
                            color: root.isPlaying ? Theme.accent : Theme.textSub
                            Behavior on color { ColorAnimation { duration: 180; easing.type: Easing.OutCubic } }
                        }
                    }
                }

                MouseArea {
                    id: discMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: player.error === MediaPlayer.NoError
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.togglePlay()
                }
            }

            // Quiet Monochrome Format + Playback State
            Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                horizontalAlignment: Text.AlignHCenter
                text: [root.metaText, root.isPlaying ? "Playing" : "Paused"].filter(Boolean).join(" • ")
                color: Theme.textMuted
                font.family: Theme.fontMono
                font.pixelSize: 11
                elide: Text.ElideRight
            }

            // Interactive Waveform Scrubber
            Rectangle {
                id: waveBox
                Layout.fillWidth: true
                Layout.preferredHeight: 58
                radius: 12
                color: Theme.pillBg
                border.width: 1
                border.color: waveMouse.containsMouse
                    ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.32)
                    : Theme.borderSubtle
                clip: true
                Behavior on border.color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }

                Row {
                    id: waveRow
                    anchors.fill: parent
                    anchors.leftMargin: 10; anchors.rightMargin: 10
                    spacing: 3

                    readonly property int activeIndex: Math.floor(root._displayRatio * root._waveCount)

                    Repeater {
                        model: root._waveCount

                        Rectangle {
                            required property int index
                            readonly property real t: index / Math.max(1, root._waveCount - 1)
                            readonly property real env: Math.sin(t * Math.PI) * 0.68 + 0.32
                            readonly property real detail: Math.abs(
                                Math.sin((index + root._waveSeed * 0.13) * 0.58) * 0.55
                                + Math.cos((index + root._waveSeed * 0.07) * 1.33) * 0.35
                                + Math.sin(index * 2.09) * 0.10
                            )
                            readonly property real barNorm: Math.max(0.16, Math.min(1.0, env * 0.42 + detail * 0.58))
                            readonly property bool played: index <= waveRow.activeIndex && (root._displayRatio > 0.002)

                            width: Math.max(2, (waveRow.width - (root._waveCount - 1) * waveRow.spacing) / root._waveCount)
                            height: Math.round(barNorm * 36)
                            radius: width / 2
                            anchors.verticalCenter: parent.verticalCenter
                            color: played ? Theme.accent : Theme.textMuted
                            opacity: played ? 0.94 : (waveMouse.containsMouse ? 0.48 : 0.34)
                            Behavior on color { ColorAnimation { duration: 90; easing.type: Easing.OutCubic } }
                            Behavior on opacity { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                        }
                    }
                }

                MouseArea {
                    id: waveMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    enabled: player.duration > 0

                    function ratioForX(mx) {
                        return Math.max(0, Math.min(1, mx / Math.max(1, width)));
                    }

                    onPressed: (mouse) => {
                        root.scrubbing = true;
                        root.scrubRatio = ratioForX(mouse.x);
                    }
                    onPositionChanged: (mouse) => {
                        if (pressed) root.scrubRatio = ratioForX(mouse.x);
                    }
                    onReleased: (mouse) => {
                        const r = ratioForX(mouse.x);
                        root.scrubRatio = r;
                        if (player.duration > 0) player.position = Math.round(r * player.duration);
                        root.scrubbing = false;
                    }
                }
            }
        }

        // Transient Play/Pause center pulse
        Rectangle {
            id: pulseBadge
            width: 54; height: 54; radius: 27
            anchors.centerIn: parent
            color: Qt.rgba(Theme.pillBg.r, Theme.pillBg.g, Theme.pillBg.b, 0.88)
            border.width: 1; border.color: Theme.borderSubtle
            opacity: 0.0
            scale: 0.82
            visible: opacity > 0.01
            clip: true

            SvgIcon {
                anchors.centerIn: parent
                sourceName: root.pulseIcon || "media-play"
                iconSize: 22
                color: Theme.text
            }
        }

        // Error state
        ColumnLayout {
            anchors.centerIn: parent
            spacing: 10
            opacity: player.error !== MediaPlayer.NoError ? 1.0 : 0.0
            visible: opacity > 0.01
            width: Math.min(320, parent.width - 32)
            Behavior on opacity { NumberAnimation { duration: Math.max(60, Math.round(180 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutCubic } }

            Rectangle {
                Layout.alignment: Qt.AlignHCenter
                width: 44; height: 44; radius: 12
                color: Theme.surfaceRaised
                border.width: 1; border.color: Theme.borderSubtle
                SvgIcon {
                    anchors.centerIn: parent
                    sourceName: "music"
                    iconSize: 20
                    color: Theme.warn
                }
            }

            Text {
                Layout.fillWidth: true; Layout.minimumWidth: 0
                horizontalAlignment: Text.AlignHCenter
                text: "Unable to play this audio file"
                color: Theme.text
                font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.DemiBold
                elide: Text.ElideRight
            }

            UI.Button {
                Layout.alignment: Qt.AlignHCenter
                text: "Open Externally"
                iconName: "external-link"
                onClicked: root.openExternalRequested()
            }
        }
    }

    // ZONE 4/5/6 — IDENTICAL 3-COLUMN FLOATING DOCK (Left=Telemetry, Center=Primary, Right=Modifiers)
    Rectangle {
        id: controlBar
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 14
        width: Math.min(760, Math.max(260, parent.width - 28))
        height: 50
        radius: 18
        color: Qt.rgba(Theme.pillBg.r, Theme.pillBg.g, Theme.pillBg.b, 0.88)
        border.width: 1; border.color: Theme.borderSubtle
        clip: true
        opacity: root.entered ? 1.0 : 0.0
        scale: root.entered ? 1.0 : 0.96
        transform: Translate {
            y: root.entered ? 0 : 12
            Behavior on y { NumberAnimation { duration: root.entered ? root._enterMs : root._exitMs; easing.type: (root.entered && !Theme.reduceMotion) ? Easing.OutBack : Easing.OutCubic; easing.overshoot: root._overshoot } }
        }
        Behavior on opacity { NumberAnimation { duration: root.entered ? root._fadeMs : root._exitMs; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: root.entered ? root._enterMs : root._exitMs; easing.type: (root.entered && !Theme.reduceMotion) ? Easing.OutBack : Easing.OutCubic; easing.overshoot: root._overshoot } }

        // Zone 4: Bottom-Left (Telemetry — Time)
        Text {
            anchors.left: parent.left
            anchors.leftMargin: 14
            anchors.right: centerCluster.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            readonly property real shownMs: root.scrubbing ? (root.scrubRatio * player.duration) : player.position
            text: root.formatTime(shownMs) + " / " + root.formatTime(player.duration)
            color: Theme.textSub
            font.family: Theme.fontMono; font.pixelSize: 11
            elide: Text.ElideRight
        }

        // Zone 5: Bottom-Center (Primary Action — -5s / Play / +5s)
        Row {
            id: centerCluster
            anchors.centerIn: parent
            spacing: 4

            UI.Button {
                iconName: "media-prev"; iconSize: 13
                fixedWidth: 28; fixedHeight: 28; radius: 14; variant: "subtle"
                enabled: player.duration > 0
                onClicked: root.seekRelative(-5000)
            }

            UI.Button {
                iconName: root.isPlaying ? "media-pause" : "media-play"
                iconSize: 13
                fixedWidth: 32; fixedHeight: 32; radius: 16
                variant: "primary"
                onClicked: root.togglePlay()
            }

            UI.Button {
                iconName: "media-next"; iconSize: 13
                fixedWidth: 28; fixedHeight: 28; radius: 14; variant: "subtle"
                enabled: player.duration > 0
                onClicked: root.seekRelative(5000)
            }
        }

        // Zone 6: Bottom-Right (Modifiers — Loop / Speed / Volume)
        RowLayout {
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4

            UI.Button {
                iconName: "media-repeat"; iconSize: 13
                fixedWidth: 28; fixedHeight: 28; radius: 14
                variant: root.looping ? "primary" : "subtle"
                onClicked: root.toggleLoop()
            }

            Item {
                implicitWidth: speedBtn.implicitWidth
                implicitHeight: speedBtn.implicitHeight

                UI.Button {
                    id: speedBtn
                    text: root.formatSpeed(root.speedSteps[root.speedIdx])
                    fontFamily: Theme.fontMono
                    fontSize: 11
                    fixedHeight: 28; horizontalPadding: 8; radius: 14
                    variant: root.speedIdx !== 2 ? "primary" : "subtle"
                    onClicked: root.cycleSpeed(1)
                }

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.RightButton
                    onClicked: root.resetSpeed()
                }
            }

            UI.Button {
                iconName: (audioOut.muted || audioOut.volume <= 0.01)
                    ? "media-vol-mute"
                    : (audioOut.volume < 0.5 ? "media-vol-low" : "media-vol-high")
                iconSize: 14
                fixedWidth: 28; fixedHeight: 28; radius: 14; variant: "subtle"
                onClicked: root.toggleMute()
            }

            Item {
                id: volHit
                Layout.preferredWidth: 56
                Layout.preferredHeight: 20
                visible: controlBar.width >= 520

                readonly property real volRatio: audioOut.muted ? 0 : Math.max(0, Math.min(1, audioOut.volume))

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left; anchors.right: parent.right
                    height: 3; radius: 1.5
                    color: Theme.cardHover
                    clip: true

                    Rectangle {
                        anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
                        width: Math.round(parent.width * volHit.volRatio)
                        radius: 1.5
                        color: Theme.accent
                    }
                }

                Rectangle {
                    width: 10; height: 10; radius: 5
                    anchors.verticalCenter: parent.verticalCenter
                    x: Math.max(0, Math.min(parent.width - width, Math.round(parent.width * volHit.volRatio - width / 2)))
                    color: Theme.text
                    border.width: 1; border.color: Theme.borderSubtle
                    scale: volMouse.pressed ? 1.2 : (volMouse.containsMouse ? 1.05 : 0.85)
                    Behavior on scale { NumberAnimation { duration: 140; easing.type: Theme.reduceMotion ? Easing.OutCubic : Easing.OutBack; easing.overshoot: Theme.reduceMotion ? 0.0 : Theme.springOvershoot } }
                }

                MouseArea {
                    id: volMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor

                    function setVol(mx) {
                        const r = Math.max(0, Math.min(1, mx / Math.max(1, width)));
                        audioOut.muted = (r <= 0.01);
                        audioOut.volume = r;
                        if (r > 0.01) root.lastVolume = r;
                    }

                    onPressed: (mouse) => setVol(mouse.x)
                    onPositionChanged: (mouse) => { if (pressed) setVol(mouse.x); }
                }
            }
        }
    }
}
