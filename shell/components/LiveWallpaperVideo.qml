import QtQuick
import QtMultimedia
import ".."

Item {
    id: root

    property url source: ""
    property bool playing: true
    readonly property bool ready: player.error === MediaPlayer.NoError
        && (player.mediaStatus === MediaPlayer.LoadedMedia
            || player.mediaStatus === MediaPlayer.BufferedMedia
            || player.mediaStatus === MediaPlayer.BufferingMedia
            || player.playbackState === MediaPlayer.PlayingState)

    function _syncPlayback() {
        if (root.source.toString() === "" || player.error !== MediaPlayer.NoError) {
            player.stop();
            return;
        }
        if (root.playing) {
            player.play();
        } else {
            player.pause();
        }
    }

    onSourceChanged: _syncPlayback()
    onPlayingChanged: _syncPlayback()
    Component.onCompleted: _syncPlayback()
    Component.onDestruction: player.stop()

    MediaPlayer {
        id: player
        source: root.source
        loops: MediaPlayer.Infinite
        videoOutput: videoOut
        onMediaStatusChanged: {
            if (root.playing && (mediaStatus === MediaPlayer.LoadedMedia || mediaStatus === MediaPlayer.BufferedMedia)) {
                player.play();
            }
        }
    }

    VideoOutput {
        id: videoOut
        anchors.fill: parent
        fillMode: VideoOutput.PreserveAspectCrop
        opacity: root.ready ? 1.0 : 0.0
        Behavior on opacity {
            NumberAnimation {
                duration: Theme.reduceMotion ? 120 : Theme.smoothMs * 1.5
                easing.type: Easing.OutCubic
            }
        }
    }
}
