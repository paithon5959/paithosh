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

    readonly property int _enterMs: Math.max(60, Math.round((Theme.reduceMotion ? 110 : 300) / Math.max(0.1, Theme.speedMultiplier)))
    readonly property int _exitMs: Math.max(50, Math.round((Theme.reduceMotion ? 90 : 170) / Math.max(0.1, Theme.speedMultiplier)))
    readonly property int _fadeMs: Math.max(50, Math.round((Theme.reduceMotion ? 95 : 220) / Math.max(0.1, Theme.speedMultiplier)))
    readonly property real _overshoot: Theme.reduceMotion ? 0.0 : 0.8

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

    // Audio Stage
    Item {
        id: audioStage
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: controlBar.top
        anchors.bottomMargin: 10
        clip: true
        scale: root.entered ? 1.0 : 0.95
        opacity: root.entered ? 1.0 : 0.0
        Behavior on scale { NumberAnimation { duration: root.entered ? root._enterMs : root._exitMs; easing.type: (root.entered && !Theme.reduceMotion) ? Easing.OutBack : Easing.OutCubic; easing.overshoot: root._overshoot } }
        Behavior on opacity { NumberAnimation { duration: root.entered ? root._fadeMs : root._exitMs; easing.type: Easing.OutCubic } }

        // Centered Audio Card
        Rectangle {
            id: audioCard
            anchors.centerIn: parent
            width: Math.min(420, Math.max(240, parent.width - 32))
            height: Math.min(248, Math.max(172, parent.height - 24))
            radius: Theme.radiusCard
            color: cardMouse.containsMouse ? Theme.cardHover : Theme.cardBg
            border.width: 1
            border.color: cardMouse.containsMouse
                ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.40)
                : Theme.borderSubtle
            clip: true
            opacity: player.error === MediaPlayer.NoError ? 1.0 : 0.0
            visible: opacity > 0.01
            scale: cardMouse.pressed ? 0.985 : 1.0
            Behavior on color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
            Behavior on border.color { ColorAnimation { duration: 160; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 180; easing.type: Theme.reduceMotion ? Easing.OutCubic : Easing.OutBack; easing.overshoot: Theme.reduceMotion ? 0.0 : Theme.springOvershoot } }

            MouseArea {
                id: cardMouse
                anchors.fill: parent
                hoverEnabled: true
                enabled: player.error === MediaPlayer.NoError
                cursorShape: Qt.PointingHandCursor
                onClicked: root.togglePlay()
            }

            ColumnLayout {
                anchors.centerIn: parent
                width: Math.max(120, parent.width - 36)
                spacing: 12

                // Concentric Icon Well
                Rectangle {
                    id: iconWell
                    Layout.alignment: Qt.AlignHCenter
                    width: 68; height: 68; radius: 18
                    color: Theme.surfaceRaised
                    border.width: root.isPlaying ? 1.5 : 1
                    border.color: root.isPlaying
                        ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.55)
                        : Theme.borderSubtle
                    clip: true
                    scale: root.isPlaying ? 1.0 : 0.96
                    Behavior on border.color { ColorAnimation { duration: 220; easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: 240; easing.type: Theme.reduceMotion ? Easing.OutCubic : Easing.OutBack; easing.overshoot: Theme.reduceMotion ? 0.0 : 0.75 } }

                    SvgIcon {
                        anchors.centerIn: parent
                        sourceName: "music"
                        iconSize: 28
                        color: root.isPlaying ? Theme.accent : Theme.textSub
                        Behavior on color { ColorAnimation { duration: 200; easing.type: Easing.OutCubic } }
                    }
                }

                // Track Title & Metadata
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        horizontalAlignment: Text.AlignHCenter
                        text: root.title !== "" ? root.title : "Audio Preview"
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: 15
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }

                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        horizontalAlignment: Text.AlignHCenter
                        text: root.metaText
                        visible: text !== ""
                        color: Theme.textMuted
                        font.family: Theme.fontMono
                        font.pixelSize: 11
                        elide: Text.ElideRight
                    }
                }

                // Minimalist 5-Bar Activity Indicator
                Row {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 4
                    height: 18

                    Repeater {
                        model: 5

                        Rectangle {
                            id: eqBar
                            required property int index
                            readonly property var baseHeights: [6, 10, 14, 9, 7]
                            readonly property var peakHeights: [14, 18, 12, 17, 13]
                            readonly property int cycleMs: Math.max(120, Math.round((460 + index * 95) / Math.max(0.1, Theme.speedMultiplier)))

                            width: 3
                            radius: 1.5
                            anchors.verticalCenter: parent.verticalCenter
                            height: root.isPlaying
                                ? (Theme.reduceMotion ? peakHeights[index] : baseHeights[index])
                                : 4
                            color: root.isPlaying ? Theme.accent : Theme.textMuted
                            opacity: root.isPlaying ? 0.9 : 0.45

                            Behavior on color { ColorAnimation { duration: 200; easing.type: Easing.OutCubic } }
                            Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                            Behavior on height { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                            SequentialAnimation on height {
                                running: root.isPlaying && !Theme.reduceMotion && root.active
                                loops: Animation.Infinite
                                NumberAnimation {
                                    to: eqBar.peakHeights[eqBar.index]
                                    duration: eqBar.cycleMs
                                    easing.type: Easing.InOutSine
                                }
                                NumberAnimation {
                                    to: eqBar.baseHeights[eqBar.index]
                                    duration: eqBar.cycleMs
                                    easing.type: Easing.InOutSine
                                }
                            }
                        }
                    }
                }
            }
        }

        // Transient Play/Pause center pulse
        Rectangle {
            id: pulseBadge
            width: 54; height: 54; radius: 27
            anchors.centerIn: parent
            color: Theme.pillBg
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

        // Error state (monochrome, plain consumer copy, smooth fade)
        ColumnLayout {
            anchors.centerIn: parent
            spacing: 10
            opacity: player.error !== MediaPlayer.NoError ? 1.0 : 0.0
            visible: opacity > 0.01
            width: Math.min(320, parent.width - 32)
            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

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

    // Minimalist Floating Control Bar (matches MediaVideoPane 1:1)
    Rectangle {
        id: controlBar
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        width: Math.min(620, Math.max(260, parent.width - 24))
        height: 68
        radius: 12
        color: Theme.pillBg
        border.width: 1; border.color: Theme.borderSubtle
        clip: true
        opacity: root.entered ? 1.0 : 0.0
        scale: root.entered ? 1.0 : 0.96
        transform: Translate {
            y: root.entered ? 0 : 14
            Behavior on y { NumberAnimation { duration: root.entered ? root._enterMs : root._exitMs; easing.type: (root.entered && !Theme.reduceMotion) ? Easing.OutBack : Easing.OutCubic; easing.overshoot: root._overshoot } }
        }
        Behavior on opacity { NumberAnimation { duration: root.entered ? root._fadeMs : root._exitMs; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: root.entered ? root._enterMs : root._exitMs; easing.type: (root.entered && !Theme.reduceMotion) ? Easing.OutBack : Easing.OutCubic; easing.overshoot: root._overshoot } }

        ThemeGradientFill {
            anchors.fill: parent
            anchors.margins: 1
            enabled: Theme.effectiveShellGradient
            color1: Theme.pillBg
            colorMid: Theme.pillBgMid
            color2: Theme.pillBg2
            cornerRadius: 11
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.leftMargin: 12; anchors.rightMargin: 12
            anchors.topMargin: 8; anchors.bottomMargin: 8
            spacing: 6

            // Seek Bar
            Item {
                id: seekTrackHit
                Layout.fillWidth: true
                Layout.preferredHeight: 16

                readonly property real liveRatio: player.duration > 0 ? Math.max(0, Math.min(1, player.position / player.duration)) : 0
                readonly property real displayRatio: root.scrubbing ? root.scrubRatio : liveRatio

                Rectangle {
                    id: seekTrack
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left; anchors.right: parent.right
                    height: 6; radius: 3
                    color: Theme.cardBg
                    clip: true

                    Rectangle {
                        anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
                        width: Math.round(parent.width * seekTrackHit.displayRatio)
                        radius: 3
                        color: Theme.accent
                    }
                }

                Rectangle {
                    id: seekHandle
                    width: 14; height: 14; radius: 7
                    anchors.verticalCenter: parent.verticalCenter
                    x: Math.max(0, Math.min(parent.width - width, Math.round(parent.width * seekTrackHit.displayRatio - width / 2)))
                    color: Theme.text
                    border.width: 1; border.color: Theme.borderSubtle
                    scale: seekMouse.pressed ? 1.15 : (seekMouse.containsMouse ? 1.0 : 0.78)
                    opacity: (seekMouse.containsMouse || seekMouse.pressed || player.duration > 0) ? 1.0 : 0.0
                    Behavior on scale { NumberAnimation { duration: 140; easing.type: Theme.reduceMotion ? Easing.OutCubic : Easing.OutBack; easing.overshoot: Theme.reduceMotion ? 0.0 : Theme.springOvershoot } }
                    Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                }

                MouseArea {
                    id: seekMouse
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

            // Bottom Controls Row
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                UI.Button {
                    iconName: root.isPlaying ? "media-pause" : "media-play"
                    iconSize: 13
                    fixedWidth: 32; fixedHeight: 28; radius: 8
                    onClicked: root.togglePlay()
                }

                Text {
                    readonly property real shownMs: root.scrubbing ? (root.scrubRatio * player.duration) : player.position
                    text: root.formatTime(shownMs) + " / " + root.formatTime(player.duration)
                    color: Theme.textSub
                    font.family: Theme.fontMono; font.pixelSize: 11
                    elide: Text.ElideRight
                    Layout.minimumWidth: 0
                }

                Item { Layout.fillWidth: true }

                // Playback Speed Selector (click cycles, right-click resets to 1x)
                Item {
                    implicitWidth: speedBtn.implicitWidth
                    implicitHeight: speedBtn.implicitHeight

                    UI.Button {
                        id: speedBtn
                        text: root.formatSpeed(root.speedSteps[root.speedIdx])
                        fontFamily: Theme.fontMono
                        fontSize: 11
                        fixedHeight: 28; horizontalPadding: 9; radius: 8
                        active: root.speedIdx !== 2
                        onClicked: root.cycleSpeed(1)
                    }

                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.RightButton
                        onClicked: root.resetSpeed()
                    }
                }

                // Mute Toggle
                UI.Button {
                    iconName: (audioOut.muted || audioOut.volume <= 0.01)
                        ? "media-vol-mute"
                        : (audioOut.volume < 0.5 ? "media-vol-low" : "media-vol-high")
                    iconSize: 14
                    fixedWidth: 28; fixedHeight: 28; radius: 8; variant: "subtle"
                    onClicked: root.toggleMute()
                }

                // Compact Volume Slider
                Item {
                    id: volHit
                    Layout.preferredWidth: 64
                    Layout.preferredHeight: 20

                    readonly property real volRatio: audioOut.muted ? 0 : Math.max(0, Math.min(1, audioOut.volume))

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left; anchors.right: parent.right
                        height: 4; radius: 2
                        color: Theme.cardBg
                        clip: true

                        Rectangle {
                            anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
                            width: Math.round(parent.width * volHit.volRatio)
                            radius: 2
                            color: Theme.accent
                        }
                    }

                    Rectangle {
                        width: 12; height: 12; radius: 6
                        anchors.verticalCenter: parent.verticalCenter
                        x: Math.max(0, Math.min(parent.width - width, Math.round(parent.width * volHit.volRatio - width / 2)))
                        color: Theme.text
                        border.width: 1; border.color: Theme.borderSubtle
                        scale: volMouse.pressed ? 1.15 : (volMouse.containsMouse ? 1.0 : 0.85)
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
}
