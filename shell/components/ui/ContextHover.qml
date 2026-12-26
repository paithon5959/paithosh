import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtMultimedia
import "../.."
import "../common"

Item {
    id: root
    visible: false
    width: 0
    height: 0

    property Item target: null
    property bool enabled: true
    property string title: ""
    property string description: ""
    property var details: [] // [{ label: string, value: string }]
    property url mediaSource: ""
    property string mediaType: "auto" // "auto" | "image" | "gif" | "video"
    property real mediaHeight: 140
    property string placement: "auto" // "auto" | "top" | "bottom" | "left" | "right"
    property bool followCursor: false
    property int delayMs: 500
    property real maxWidth: 280
    property Component contentItem: null
    property bool forceOpen: false

    readonly property bool hasMedia: root.mediaSource.toString().trim() !== ""
    readonly property bool hasContent: root.title.trim() !== ""
        || root.description.trim() !== ""
        || (Array.isArray(root.details) && root.details.length > 0)
        || root.hasMedia
        || root.contentItem !== null

    readonly property string resolvedMediaType: {
        const mt = String(root.mediaType || "auto").toLowerCase();
        if (mt === "video" || mt === "gif" || mt === "image") return mt;
        const src = root.mediaSource.toString().toLowerCase().split("?")[0].split("#")[0];
        if (src.endsWith(".mp4") || src.endsWith(".webm") || src.endsWith(".mkv") || src.endsWith(".mov") || src.endsWith(".m4v")) {
            return "video";
        }
        if (src.endsWith(".gif")) return "gif";
        return "image";
    }

    property bool _hoverOpen: false
    readonly property Item resolvedTarget: root.target
        || (root.parent && root.parent._contextHoverHost ? root.parent._contextHoverHost : root.parent)
    readonly property bool isOpen: (root.forceOpen || (root.enabled && root._hoverOpen)) && root.hasContent

    property real _cursorX: 0
    property real _cursorY: 0
    property string _resolvedSide: "bottom"

    function _attachToHost() {
        if (!root.target && root.parent && root.parent._contextHoverHost && root.parent._contextHoverHost !== root.parent) {
            root.parent = root.parent._contextHoverHost;
        }
    }

    Component.onCompleted: _attachToHost()
    onParentChanged: _attachToHost()

    function _reposition() {
        const tgt = root.resolvedTarget;
        const ov = Overlay.overlay;
        if (!ov || !tgt) return;

        const w = Math.max(120, Math.min(root.maxWidth, card.implicitWidth > 0 ? card.implicitWidth : root.maxWidth));
        const h = Math.max(40, card.implicitHeight > 0 ? card.implicitHeight : 64);
        const margin = 8;
        const gap = 8;

        const topLeft = tgt.mapToItem(ov, 0, 0);
        const pw = tgt.width;
        const ph = tgt.height;

        let x = 0;
        let y = 0;
        let side = String(root.placement || "auto").toLowerCase();

        if (root.followCursor && !root.forceOpen) {
            const pt = tgt.mapToItem(ov, root._cursorX, root._cursorY);
            x = pt.x + 14;
            y = pt.y + 18;
            if (x + w + margin > ov.width) x = pt.x - w - 12;
            if (y + h + margin > ov.height) {
                y = pt.y - h - 12;
                side = "top";
            } else {
                side = "bottom";
            }
        } else {
            const availBelow = ov.height - (topLeft.y + ph) - gap - margin;
            const availAbove = topLeft.y - gap - margin;
            const availRight = ov.width - (topLeft.x + pw) - gap - margin;
            const availLeft = topLeft.x - gap - margin;

            if (side === "auto") {
                side = (availBelow >= h || availBelow >= availAbove) ? "bottom" : "top";
            } else if (side === "bottom" && availBelow < h && availAbove > availBelow) {
                side = "top";
            } else if (side === "top" && availAbove < h && availBelow > availAbove) {
                side = "bottom";
            } else if (side === "right" && availRight < w && availLeft > availRight) {
                side = "left";
            } else if (side === "left" && availLeft < w && availRight > availLeft) {
                side = "right";
            }

            if (side === "top") {
                x = topLeft.x + (pw - w) * 0.5;
                y = topLeft.y - gap - h;
            } else if (side === "bottom") {
                x = topLeft.x + (pw - w) * 0.5;
                y = topLeft.y + ph + gap;
            } else if (side === "left") {
                x = topLeft.x - gap - w;
                y = topLeft.y + (ph - h) * 0.5;
            } else {
                x = topLeft.x + pw + gap;
                y = topLeft.y + (ph - h) * 0.5;
            }
        }

        root._resolvedSide = side;
        popup.x = Math.round(Math.max(margin, Math.min(x, Math.max(margin, ov.width - w - margin))));
        popup.y = Math.round(Math.max(margin, Math.min(y, Math.max(margin, ov.height - h - margin))));
    }

    onIsOpenChanged: {
        if (isOpen) {
            _reposition();
            Qt.callLater(_reposition);
        }
    }

    onEnabledChanged: {
        if (!enabled) {
            openTimer.stop();
            _hoverOpen = false;
        }
    }

    function _inExcluded(px, py) {
        const tgt = root.resolvedTarget;
        const ex = tgt && tgt._contextHoverExclude ? tgt._contextHoverExclude : null;
        if (!ex || !ex.visible || ex.width <= 0 || ex.height <= 0) return false;
        const pt = tgt.mapToItem(ex, px, py);
        return pt.x >= 0 && pt.y >= 0 && pt.x <= ex.width && pt.y <= ex.height;
    }

    Timer {
        id: openTimer
        interval: Math.max(0, root.delayMs)
        repeat: false
        onTriggered: {
            if (root.enabled && hoverHandler.hovered && root.hasContent && !root._inExcluded(root._cursorX, root._cursorY)) {
                root._hoverOpen = true;
            }
        }
    }

    HoverHandler {
        id: hoverHandler
        parent: root.resolvedTarget
        enabled: root.enabled && root.hasContent && root.resolvedTarget !== null
        onHoveredChanged: {
            if (hovered) {
                root._cursorX = point.position.x;
                root._cursorY = point.position.y;
                if (root._inExcluded(root._cursorX, root._cursorY)) {
                    openTimer.stop();
                    root._hoverOpen = false;
                    return;
                }
                if (root.delayMs <= 0) {
                    root._hoverOpen = true;
                } else {
                    openTimer.restart();
                }
            } else {
                openTimer.stop();
                root._hoverOpen = false;
            }
        }
        onPointChanged: {
            if (!hovered) return;
            const dx = point.position.x - root._cursorX;
            const dy = point.position.y - root._cursorY;
            root._cursorX = point.position.x;
            root._cursorY = point.position.y;
            if (root._inExcluded(root._cursorX, root._cursorY)) {
                openTimer.stop();
                root._hoverOpen = false;
                return;
            }
            if (root.followCursor && root.isOpen) {
                root._reposition();
            } else if (!root._hoverOpen) {
                if (root.delayMs <= 0) {
                    root._hoverOpen = true;
                } else if (!openTimer.running || (dx * dx + dy * dy) > 4) {
                    openTimer.restart();
                }
            }
        }
    }

    Popup {
        id: popup
        parent: Overlay.overlay
        modal: false
        focus: false
        dim: false
        padding: 0
        margins: 0
        z: 95
        closePolicy: Popup.NoAutoClose
        visible: root.isOpen || card.opacity > 0.01
        width: card.implicitWidth
        height: card.implicitHeight
        background: null

        onVisibleChanged: {
            if (visible) Qt.callLater(root._reposition);
        }

        Rectangle {
            id: card
            readonly property real _maxInnerW: Math.max(40, root.maxWidth - 20)
            readonly property real _detailsNaturalW: {
                const arr = Array.isArray(root.details) ? root.details : [];
                if (arr.length === 0) return 0;
                let longest = 0;
                for (let i = 0; i < arr.length; ++i) {
                    const d = arr[i];
                    if (!d) continue;
                    const len = String(d.label || "").length + String(d.value || "").length;
                    if (len > longest) longest = len;
                }
                return Math.min(_maxInnerW, Math.max(120, Math.ceil(longest * 7.2 + 24)));
            }
            readonly property real _naturalW: Math.max(
                root.hasMedia ? Math.min(_maxInnerW, 260) : 0,
                titleText.visible ? titleText.implicitWidth : 0,
                descText.visible ? descText.implicitWidth : 0,
                _detailsNaturalW,
                (customLoader.visible && customLoader.item) ? customLoader.item.implicitWidth : 0
            )
            readonly property real _cardW: Math.min(root.maxWidth, Math.max(40, Math.ceil(_naturalW) + 20))
            width: _cardW
            implicitWidth: _cardW
            implicitHeight: contentCol.implicitHeight + 20
            height: implicitHeight
            radius: 12
            clip: true
            color: Theme.pillBg
            border.width: 1
            border.color: Theme.borderSubtle

            transformOrigin: root._resolvedSide === "top"
                ? Item.Bottom
                : (root._resolvedSide === "left"
                    ? Item.Right
                    : (root._resolvedSide === "right" ? Item.Left : Item.Top))

            opacity: root.isOpen ? 1.0 : 0.0
            scale: root.isOpen ? 1.0 : 0.94

            Behavior on opacity {
                NumberAnimation {
                    duration: Theme.animMs(175, 90)
                    easing.type: Easing.OutCubic
                }
            }
            Behavior on scale {
                NumberAnimation {
                    duration: Theme.animMs(250, 90)
                    easing.type: Theme.reduceMotion ? Easing.OutCubic : Easing.OutBack
                    easing.overshoot: Theme.springOvershoot
                }
            }

            onImplicitWidthChanged: if (popup.visible) root._reposition()
            onImplicitHeightChanged: if (popup.visible) root._reposition()

            ColumnLayout {
                id: contentCol
                x: 10
                y: 10
                width: Math.max(0, card._cardW - 20)
                spacing: 8

                // Optional Media Preview (Image / GIF / Video), lazy-loaded only while visible
                Rectangle {
                    visible: root.hasMedia
                    Layout.fillWidth: true
                    Layout.preferredWidth: Math.min(root.maxWidth - 20, 260)
                    Layout.preferredHeight: root.hasMedia ? Math.max(60, root.mediaHeight) : 0
                    radius: 6
                    clip: true
                    color: Theme.surfaceBg
                    border.width: 1
                    border.color: Theme.borderSubtle

                    Loader {
                        id: mediaLoader
                        anchors.fill: parent
                        active: root.hasMedia && (root.isOpen || card.opacity > 0.01)
                        sourceComponent: root.resolvedMediaType === "video"
                            ? videoComp
                            : (root.resolvedMediaType === "gif" ? gifComp : imageComp)
                    }
                }

                // Optional Title
                Text {
                    id: titleText
                    visible: root.title.trim() !== ""
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: root.title
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    wrapMode: Text.WordWrap
                }

                // Optional Description
                Text {
                    id: descText
                    visible: root.description.trim() !== ""
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: root.description
                    color: Theme.textSub
                    font.family: Theme.fontSans
                    font.pixelSize: 12
                    wrapMode: Text.WordWrap
                    lineHeight: 1.25
                }

                // Optional Key-Value Details (osu!-style mono metrics)
                ColumnLayout {
                    visible: Array.isArray(root.details) && root.details.length > 0
                    Layout.fillWidth: true
                    spacing: 4

                    Rectangle {
                        visible: root.title.trim() !== "" || root.description.trim() !== ""
                        Layout.fillWidth: true
                        height: 1
                        color: Theme.borderSubtle
                    }

                    Repeater {
                        model: Array.isArray(root.details) ? root.details : []
                        delegate: RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: 10

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: modelData && modelData.label !== undefined ? String(modelData.label) : ""
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                                elide: Text.ElideRight
                            }

                            Text {
                                text: modelData && modelData.value !== undefined ? String(modelData.value) : ""
                                color: Theme.text
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                                font.weight: Font.Medium
                                elide: Text.ElideRight
                            }
                        }
                    }
                }

                // Optional Custom Content Slot
                Loader {
                    id: customLoader
                    visible: root.contentItem !== null
                    active: root.contentItem !== null && (root.isOpen || card.opacity > 0.01)
                    Layout.fillWidth: true
                    sourceComponent: root.contentItem
                }
            }
        }
    }

    Component {
        id: imageComp
        Image {
            anchors.fill: parent
            source: root.mediaSource
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            smooth: true
            cache: true
        }
    }

    Component {
        id: gifComp
        AnimatedImage {
            anchors.fill: parent
            source: root.mediaSource
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            playing: root.isOpen
        }
    }

    Component {
        id: videoComp
        Item {
            anchors.fill: parent

            MediaPlayer {
                id: vidPlayer
                source: root.mediaSource
                loops: MediaPlayer.Infinite
                videoOutput: vidOut
                onMediaStatusChanged: {
                    if (root.isOpen && (mediaStatus === MediaPlayer.LoadedMedia || mediaStatus === MediaPlayer.BufferedMedia)) {
                        vidPlayer.play();
                    }
                }
            }

            VideoOutput {
                id: vidOut
                anchors.fill: parent
                fillMode: VideoOutput.PreserveAspectCrop
            }

            Connections {
                target: root
                function onIsOpenChanged() {
                    if (root.isOpen) vidPlayer.play();
                    else vidPlayer.stop();
                }
            }

            Component.onCompleted: {
                if (root.isOpen) vidPlayer.play();
            }
            Component.onDestruction: vidPlayer.stop()
        }
    }
}
