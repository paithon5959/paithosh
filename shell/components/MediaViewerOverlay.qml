import QtQuick
import QtQuick.Layouts
import ".."
import "common"
import "ui" as UI
import "../services"

FocusScope {
    id: root

    property bool open: false
    property var item: null
    property int currentIndex: -1
    property int totalCount: 0
    property int stepDir: 0
    property int topRadius: 0
    property int bottomRadius: 0

    // Deferred entrance flag so first-load via Loader always animates instead of snapping on frame 0
    property bool _entered: false

    readonly property bool isImage: Boolean(item && item.type === "image")
    readonly property bool isVideo: Boolean(item && item.type === "video")
    readonly property bool isAudio: Boolean(item && item.type === "music")
    readonly property string mediaPath: item ? String(item.path || "") : ""
    readonly property string mediaUrl: mediaPath !== "" ? FileService.fileUrl(mediaPath) : ""
    readonly property string posText: (root.totalCount > 1 && root.currentIndex >= 0)
        ? ((root.currentIndex + 1) + "/" + root.totalCount)
        : ""
    readonly property string imageTelemetryText: {
        const dimStr = (root.isImage && viewerImg.status === Image.Ready && viewerImg.implicitWidth > 0)
            ? (viewerImg.implicitWidth + "×" + viewerImg.implicitHeight)
            : "";
        const sizeStr = root.item ? FileService.formatSize(root.item.size) : "";
        return [dimStr, sizeStr].filter(Boolean).join(" • ");
    }
    readonly property string audioMetaText: {
        if (!item) return "";
        const name = String(item.name || "");
        const dot = name.lastIndexOf(".");
        const ext = (dot > 0 && dot < name.length - 1) ? name.slice(dot + 1).toUpperCase() : "";
        const sizeStr = FileService.formatSize(item.size);
        return [ext, sizeStr].filter(Boolean).join(" • ");
    }

    // Shared Theme-scaled motion timings
    readonly property int _enterMs: Math.max(60, Math.round((Theme.reduceMotion ? 105 : 280) / Math.max(0.1, Theme.speedMultiplier)))
    readonly property int _exitMs: Math.max(50, Math.round((Theme.reduceMotion ? 90 : 165) / Math.max(0.1, Theme.speedMultiplier)))
    readonly property int _fadeMs: Math.max(50, Math.round((Theme.reduceMotion ? 95 : 210) / Math.max(0.1, Theme.speedMultiplier)))
    readonly property real _overshoot: Theme.reduceMotion ? 0.0 : 0.78

    // Image zoom & pan state
    readonly property real minZoom: 0.5
    readonly property real maxZoom: 6.0
    property real zoom: 1.0
    property real panX: 0
    property real panY: 0
    property bool smoothTransform: false
    property int transformDuration: 180

    signal closeRequested()
    signal stepRequested(int delta)
    signal openExternalRequested(string path)

    opacity: _entered ? 1.0 : 0.0
    visible: open || opacity > 0.01
    Behavior on opacity { NumberAnimation { duration: root._entered ? root._fadeMs : root._exitMs; easing.type: Easing.OutCubic } }

    Component.onCompleted: {
        if (open) {
            Qt.callLater(() => {
                if (root && root.open) root._entered = true;
            });
        }
    }

    function resetView(animate) {
        transformDuration = Math.max(60, Math.round((Theme.reduceMotion ? 90 : 190) / Math.max(0.1, Theme.speedMultiplier)));
        smoothTransform = Boolean(animate);
        zoom = 1.0;
        panX = 0;
        panY = 0;
    }

    function clampPan(nextX, nextY, targetZoom) {
        const z = targetZoom !== undefined ? targetZoom : zoom;
        if (z <= 1.01) return { x: 0, y: 0 };
        const baseW = viewerImg.paintedWidth > 0 ? viewerImg.paintedWidth : imageStage.width;
        const baseH = viewerImg.paintedHeight > 0 ? viewerImg.paintedHeight : imageStage.height;
        const maxX = Math.max(0, (baseW * z - imageStage.width) / 2);
        const maxY = Math.max(0, (baseH * z - imageStage.height) / 2);
        return {
            x: Math.max(-maxX, Math.min(maxX, nextX)),
            y: Math.max(-maxY, Math.min(maxY, nextY))
        };
    }

    function applyZoom(targetZoom, anchorX, anchorY, animate, durationMs) {
        const clamped = Math.max(minZoom, Math.min(maxZoom, targetZoom));
        const prev = zoom;
        if (Math.abs(clamped - prev) < 0.001) return;

        const baseDur = durationMs !== undefined ? durationMs : 180;
        transformDuration = Math.max(50, Math.round((Theme.reduceMotion ? 90 : baseDur) / Math.max(0.1, Theme.speedMultiplier)));
        smoothTransform = Boolean(animate);
        let nextX = panX;
        let nextY = panY;
        if (anchorX !== undefined && anchorY !== undefined && imageStage.width > 0 && imageStage.height > 0) {
            const cx = anchorX - imageStage.width / 2;
            const cy = anchorY - imageStage.height / 2;
            const ratio = clamped / prev;
            nextX = cx - (cx - panX) * ratio;
            nextY = cy - (cy - panY) * ratio;
        }
        const bounded = clampPan(nextX, nextY, clamped);
        zoom = clamped;
        panX = bounded.x;
        panY = bounded.y;
    }

    function zoomBy(factor, anchorX, anchorY, animate, durationMs) {
        applyZoom(zoom * factor, anchorX, anchorY, animate, durationMs);
    }

    onItemChanged: {
        resetView(false);
        if (_entered && stepDir !== 0) {
            stageSwitchAnim.stop();
            stageSwitchAnim.restart();
        }
    }

    onOpenChanged: {
        if (open) {
            resetView(false);
            root.forceActiveFocus();
            Qt.callLater(() => {
                if (root && root.open) root._entered = true;
            });
        } else {
            _entered = false;
            if (videoLoader.item && videoLoader.item.stopMedia) {
                videoLoader.item.stopMedia();
            }
            if (audioLoader.item && audioLoader.item.stopMedia) {
                audioLoader.item.stopMedia();
            }
        }
    }

    Keys.onPressed: (event) => {
        if (!root.open) return;

        if (event.key === Qt.Key_Escape) {
            root.closeRequested();
            event.accepted = true;
            return;
        }

        const shift = (event.modifiers & Qt.ShiftModifier) !== 0;

        if (root.isImage) {
            if (event.key === Qt.Key_Left) {
                if (root.totalCount > 1) root.stepRequested(-1);
                event.accepted = true;
            } else if (event.key === Qt.Key_Right) {
                if (root.totalCount > 1) root.stepRequested(1);
                event.accepted = true;
            } else if (event.key === Qt.Key_Plus || event.key === Qt.Key_Equal) {
                root.zoomBy(1.25, undefined, undefined, true);
                event.accepted = true;
            } else if (event.key === Qt.Key_Minus || event.key === Qt.Key_Underscore) {
                root.zoomBy(1 / 1.25, undefined, undefined, true);
                event.accepted = true;
            } else if (event.key === Qt.Key_0 || event.key === Qt.Key_Space) {
                root.resetView(true);
                event.accepted = true;
            }
            return;
        }

        const mediaPane = root.isVideo ? videoLoader.item : (root.isAudio ? audioLoader.item : null);
        if (mediaPane) {
            if (event.key === Qt.Key_Space) {
                mediaPane.togglePlay();
                event.accepted = true;
            } else if (event.key === Qt.Key_Left) {
                if (shift && root.totalCount > 1) root.stepRequested(-1);
                else mediaPane.seekRelative(-5000);
                event.accepted = true;
            } else if (event.key === Qt.Key_Right) {
                if (shift && root.totalCount > 1) root.stepRequested(1);
                else mediaPane.seekRelative(5000);
                event.accepted = true;
            } else if (event.key === Qt.Key_M) {
                mediaPane.toggleMute();
                event.accepted = true;
            } else if (event.key === Qt.Key_L && mediaPane.toggleLoop) {
                mediaPane.toggleLoop();
                event.accepted = true;
            } else if (event.key === Qt.Key_BracketLeft) {
                mediaPane.cycleSpeed(-1);
                event.accepted = true;
            } else if (event.key === Qt.Key_BracketRight) {
                mediaPane.cycleSpeed(1);
                event.accepted = true;
            } else if (event.key === Qt.Key_Backspace) {
                mediaPane.resetSpeed();
                event.accepted = true;
            }
        }
    }

    // Root Backdrop
    Rectangle {
        id: backdrop
        anchors.fill: parent
        topLeftRadius: root.topRadius
        topRightRadius: root.topRadius
        bottomLeftRadius: root.bottomRadius
        bottomRightRadius: root.bottomRadius
        color: Theme.surfaceBg
        clip: true

        ThemeGradientFill {
            anchors.fill: parent
            enabled: Theme.effectiveSurfaceGradient
            color1: Theme.surfaceBg
            colorMid: Theme.surfaceBgMid
            color2: Theme.surfaceBg2
            cornerRadius: Math.max(root.topRadius, root.bottomRadius)
        }

        // Block pointer pass-through to FilesView beneath
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.AllButtons
            onClicked: (m) => { m.accepted = true; }
            onWheel: (w) => { w.accepted = true; }
        }

        // FULL-BLEED MEDIA STAGE
        Item {
            id: mediaStageHost
            anchors.fill: parent
            clip: true

            transform: Translate { id: stageSlide }

            ParallelAnimation {
                id: stageSwitchAnim
                NumberAnimation {
                    target: stageSlide
                    property: "x"
                    from: Theme.reduceMotion ? 0 : (root.stepDir * 22)
                    to: 0
                    duration: Math.max(60, Math.round((Theme.reduceMotion ? 95 : 220) / Math.max(0.1, Theme.speedMultiplier)))
                    easing.type: Easing.OutCubic
                }
                NumberAnimation {
                    target: mediaStageHost
                    property: "opacity"
                    from: 0.25
                    to: 1.0
                    duration: Math.max(60, Math.round((Theme.reduceMotion ? 95 : 200) / Math.max(0.1, Theme.speedMultiplier)))
                    easing.type: Easing.OutCubic
                }
            }

            // 1. IMAGE VIEWER MODE (Full-bleed canvas + bottom 3-column spatial dock)
            Item {
                id: imageStage
                anchors.fill: parent
                visible: root.isImage
                clip: true

                onWidthChanged: {
                    const b = root.clampPan(root.panX, root.panY);
                    root.panX = b.x; root.panY = b.y;
                }
                onHeightChanged: {
                    const b = root.clampPan(root.panX, root.panY);
                    root.panX = b.x; root.panY = b.y;
                }

                Rectangle {
                    id: imageFrame
                    anchors.fill: parent
                    anchors.margins: 8
                    radius: 12
                    color: Theme.pillBg
                    border.width: 1
                    border.color: Theme.borderSubtle
                    clip: true
                    scale: root._entered ? 1.0 : 0.96
                    opacity: root._entered ? 1.0 : 0.0
                    Behavior on scale { NumberAnimation { duration: root._entered ? root._enterMs : root._exitMs; easing.type: (root._entered && !Theme.reduceMotion) ? Easing.OutBack : Easing.OutCubic; easing.overshoot: root._overshoot } }
                    Behavior on opacity { NumberAnimation { duration: root._entered ? root._fadeMs : root._exitMs; easing.type: Easing.OutCubic } }

                    Image {
                        id: viewerImg
                        anchors.centerIn: parent
                        width: imageFrame.width
                        height: imageFrame.height
                        source: (root.open && root.isImage) ? root.mediaUrl : ""
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                        smooth: true
                        mipmap: true
                        opacity: status === Image.Ready ? 1.0 : 0.0
                        Behavior on opacity { NumberAnimation { duration: Math.max(60, Math.round(180 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutCubic } }

                        transform: [
                            Scale {
                                origin.x: viewerImg.width / 2
                                origin.y: viewerImg.height / 2
                                xScale: root.zoom
                                yScale: root.zoom
                                Behavior on xScale { enabled: root.smoothTransform; NumberAnimation { duration: root.transformDuration; easing.type: Easing.OutCubic } }
                                Behavior on yScale { enabled: root.smoothTransform; NumberAnimation { duration: root.transformDuration; easing.type: Easing.OutCubic } }
                            },
                            Translate {
                                x: root.panX
                                y: root.panY
                                Behavior on x { enabled: root.smoothTransform; NumberAnimation { duration: root.transformDuration; easing.type: Easing.OutCubic } }
                                Behavior on y { enabled: root.smoothTransform; NumberAnimation { duration: root.transformDuration; easing.type: Easing.OutCubic } }
                            }
                        ]
                    }

                    // Subtle neutral edge scrims so floating capsules stay readable on bright photos
                    Rectangle {
                        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                        height: 76
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.42) }
                            GradientStop { position: 1.0; color: "transparent" }
                        }
                    }
                    Rectangle {
                        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                        height: 92
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: "transparent" }
                            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.48) }
                        }
                    }

                    // Error fallback for Image
                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 8
                        opacity: viewerImg.status === Image.Error ? 1.0 : 0.0
                        visible: opacity > 0.01
                        Behavior on opacity { NumberAnimation { duration: Math.max(60, Math.round(180 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Easing.OutCubic } }

                        SvgIcon {
                            Layout.alignment: Qt.AlignHCenter
                            sourceName: "image"; iconSize: 28; color: Theme.warn
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: "Unable to display this image"
                            color: Theme.textSub
                            font.family: Theme.fontSans; font.pixelSize: 12; font.weight: Font.Medium
                        }
                    }

                    // Wheel Zoom + Drag Pan + Double-Click Zoom
                    MouseArea {
                        id: imageMouse
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton
                        hoverEnabled: true
                        preventStealing: true
                        cursorShape: root.zoom > 1.01
                            ? (pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor)
                            : Qt.ArrowCursor

                        property real dragStartX: 0
                        property real dragStartY: 0
                        property real panStartX: 0
                        property real panStartY: 0

                        onPressed: (mouse) => {
                            root.forceActiveFocus();
                            dragStartX = mouse.x;
                            dragStartY = mouse.y;
                            panStartX = root.panX;
                            panStartY = root.panY;
                        }

                        onPositionChanged: (mouse) => {
                            if (!pressed || root.zoom <= 1.01) return;
                            root.smoothTransform = false;
                            const bounded = root.clampPan(
                                panStartX + (mouse.x - dragStartX),
                                panStartY + (mouse.y - dragStartY)
                            );
                            root.panX = bounded.x;
                            root.panY = bounded.y;
                        }

                        onDoubleClicked: (mouse) => {
                            if (root.zoom > 1.05) {
                                root.resetView(true);
                            } else {
                                root.applyZoom(2.5, mouse.x, mouse.y, true);
                            }
                        }

                        onWheel: (wheel) => {
                            const dy = wheel.angleDelta.y;
                            if (dy === 0) return;
                            const factor = dy > 0 ? 1.18 : (1 / 1.18);
                            root.zoomBy(factor, wheel.x, wheel.y, true, 95);
                            wheel.accepted = true;
                        }
                    }
                }

                // ZONE 4/5/6 — IMAGE BOTTOM 3-COLUMN DOCK (Left=Telemetry, Center=Primary, Right=Modifiers)
                Rectangle {
                    id: imageDock
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 14
                    width: Math.min(760, Math.max(260, parent.width - 28))
                    height: 50
                    radius: 18
                    color: Qt.rgba(Theme.pillBg.r, Theme.pillBg.g, Theme.pillBg.b, 0.88)
                    border.width: 1; border.color: Theme.borderSubtle
                    clip: true
                    opacity: root._entered ? 1.0 : 0.0
                    scale: root._entered ? 1.0 : 0.96
                    transform: Translate {
                        y: root._entered ? 0 : 12
                        Behavior on y { NumberAnimation { duration: root._entered ? root._enterMs : root._exitMs; easing.type: (root._entered && !Theme.reduceMotion) ? Easing.OutBack : Easing.OutCubic; easing.overshoot: root._overshoot } }
                    }
                    Behavior on opacity { NumberAnimation { duration: root._entered ? root._fadeMs : root._exitMs; easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: root._entered ? root._enterMs : root._exitMs; easing.type: (root._entered && !Theme.reduceMotion) ? Easing.OutBack : Easing.OutCubic; easing.overshoot: root._overshoot } }

                    // Zone 4: Bottom-Left (Telemetry)
                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: 14
                        anchors.right: imgZoomCluster.left
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.imageTelemetryText
                        visible: text !== ""
                        color: Theme.textSub
                        font.family: Theme.fontMono
                        font.pixelSize: 11
                        elide: Text.ElideRight
                    }

                    // Zone 5: Bottom-Center (Primary Action — Zoom)
                    Row {
                        id: imgZoomCluster
                        anchors.centerIn: parent
                        spacing: 4

                        UI.Button {
                            iconName: "minus"; iconSize: 12
                            fixedWidth: 28; fixedHeight: 28; radius: 14; variant: "subtle"
                            enabled: root.zoom > root.minZoom + 0.01
                            onClicked: root.zoomBy(1 / 1.25, undefined, undefined, true)
                        }

                        UI.Button {
                            text: Math.round(root.zoom * 100) + "%"
                            fontFamily: Theme.fontMono
                            fontSize: 11
                            fixedWidth: 56; fixedHeight: 28; radius: 14
                            variant: Math.abs(root.zoom - 1.0) > 0.02 ? "primary" : "subtle"
                            onClicked: root.resetView(true)
                        }

                        UI.Button {
                            iconName: "plus"; iconSize: 12
                            fixedWidth: 28; fixedHeight: 28; radius: 14; variant: "subtle"
                            enabled: root.zoom < root.maxZoom - 0.01
                            onClicked: root.zoomBy(1.25, undefined, undefined, true)
                        }
                    }

                    // Zone 6: Bottom-Right (Modifiers — Fit / 100%)
                    UI.Button {
                        anchors.right: parent.right
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        iconName: "maximize"; iconSize: 12
                        text: Math.abs(root.zoom - 1.0) > 0.02 ? "Fit" : "100%"
                        fontSize: 11
                        fixedHeight: 28; horizontalPadding: 10; radius: 14
                        variant: "subtle"
                        onClicked: {
                            if (Math.abs(root.zoom - 1.0) > 0.02) root.resetView(true);
                            else root.applyZoom(1.5, undefined, undefined, true);
                        }
                    }
                }
            }

            // 2. VIDEO WATCHER MODE (lazy-loaded so QtMultimedia only imports on demand)
            Loader {
                id: videoLoader
                anchors.fill: parent
                active: root.open && root.isVideo
                visible: root.isVideo
                source: "MediaVideoPane.qml"
                onLoaded: {
                    if (item) {
                        item.active = Qt.binding(() => root.open && root.isVideo);
                        item.entered = Qt.binding(() => root._entered && root.isVideo);
                        item.source = Qt.binding(() => (root.open && root.isVideo) ? root.mediaUrl : "");
                        item.openExternalRequested.connect(() => {
                            if (root.mediaPath !== "") root.openExternalRequested(root.mediaPath);
                        });
                    }
                }
            }

            // 3. AUDIO PREVIEW MODE (lazy-loaded so QtMultimedia only imports on demand)
            Loader {
                id: audioLoader
                anchors.fill: parent
                active: root.open && root.isAudio
                visible: root.isAudio
                source: "MediaAudioPane.qml"
                onLoaded: {
                    if (item) {
                        item.active = Qt.binding(() => root.open && root.isAudio);
                        item.entered = Qt.binding(() => root._entered && root.isAudio);
                        item.source = Qt.binding(() => (root.open && root.isAudio) ? root.mediaUrl : "");
                        item.title = Qt.binding(() => root.item ? String(root.item.name || "") : "");
                        item.metaText = Qt.binding(() => root.audioMetaText);
                        item.openExternalRequested.connect(() => {
                            if (root.mediaPath !== "") root.openExternalRequested(root.mediaPath);
                        });
                    }
                }
            }

            // Graceful fallback if QtMultimedia plugin is missing
            ColumnLayout {
                anchors.centerIn: parent
                spacing: 10
                visible: (root.isVideo && videoLoader.status === Loader.Error)
                    || (root.isAudio && audioLoader.status === Loader.Error)
                width: Math.min(320, parent.width - 32)

                Rectangle {
                    Layout.alignment: Qt.AlignHCenter
                    width: 44; height: 44; radius: 12
                    color: Theme.surfaceRaised
                    border.width: 1; border.color: Theme.borderSubtle
                    SvgIcon {
                        anchors.centerIn: parent
                        sourceName: root.isAudio ? "music" : "video"; iconSize: 20; color: Theme.warn
                    }
                }

                Text {
                    Layout.fillWidth: true; Layout.minimumWidth: 0
                    horizontalAlignment: Text.AlignHCenter
                    text: root.isAudio ? "Audio playback unavailable" : "Video playback unavailable"
                    color: Theme.text
                    font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }

                Text {
                    Layout.fillWidth: true; Layout.minimumWidth: 0
                    horizontalAlignment: Text.AlignHCenter
                    text: root.isAudio
                        ? "Re-run the Paithosh installer to enable built-in audio playback."
                        : "Re-run the Paithosh installer to enable built-in video playback."
                    color: Theme.textSub
                    font.family: Theme.fontSans; font.pixelSize: 11
                    wrapMode: Text.WordWrap
                }

                UI.Button {
                    Layout.alignment: Qt.AlignHCenter
                    text: "Open Externally"
                    iconName: "external-link"
                    onClicked: {
                        if (root.mediaPath !== "") root.openExternalRequested(root.mediaPath);
                    }
                }
            }
        }

        // ============================================================
        // INVARIANT SPATIAL CHROME (Locked pixel positions across all 3 modes)
        // ============================================================

        // ZONE 1: TOP-LEFT — IDENTITY (Icon + Filename + Index)
        Rectangle {
            id: identityPill
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.topMargin: 16
            anchors.leftMargin: 16
            height: 36
            width: Math.min(identityRow.implicitWidth + 24, Math.max(120, parent.width - exitPill.width - 52))
            radius: 18
            color: Qt.rgba(Theme.pillBg.r, Theme.pillBg.g, Theme.pillBg.b, 0.86)
            border.width: 1; border.color: Theme.borderSubtle
            clip: true
            opacity: root._entered ? 1.0 : 0.0
            transform: Translate {
                y: root._entered ? 0 : -10
                Behavior on y { NumberAnimation { duration: root._entered ? root._enterMs : root._exitMs; easing.type: Easing.OutCubic } }
            }
            Behavior on opacity { NumberAnimation { duration: root._entered ? root._fadeMs : root._exitMs; easing.type: Easing.OutCubic } }

            RowLayout {
                id: identityRow
                anchors.fill: parent
                anchors.leftMargin: 12; anchors.rightMargin: 12
                spacing: 8

                SvgIcon {
                    sourceName: root.isVideo ? "video" : (root.isAudio ? "music" : "image")
                    iconSize: 15
                    color: Theme.textSub
                }

                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: root.item ? String(root.item.name || "") : ""
                    color: Theme.text
                    font.family: Theme.fontSans; font.pixelSize: 12; font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }

                Rectangle {
                    visible: root.posText !== ""
                    width: 1; height: 14
                    color: Theme.borderSubtle
                }

                Text {
                    visible: root.posText !== ""
                    text: root.posText
                    color: Theme.textMuted
                    font.family: Theme.fontMono; font.pixelSize: 11
                }
            }
        }

        // ZONE 2: TOP-RIGHT — EXIT / SYSTEM (Open Externally + Close)
        Rectangle {
            id: exitPill
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: 16
            anchors.rightMargin: 16
            height: 36
            width: exitRow.implicitWidth + 8
            radius: 18
            color: Qt.rgba(Theme.pillBg.r, Theme.pillBg.g, Theme.pillBg.b, 0.86)
            border.width: 1; border.color: Theme.borderSubtle
            clip: true
            opacity: root._entered ? 1.0 : 0.0
            transform: Translate {
                y: root._entered ? 0 : -10
                Behavior on y { NumberAnimation { duration: root._entered ? root._enterMs : root._exitMs; easing.type: Easing.OutCubic } }
            }
            Behavior on opacity { NumberAnimation { duration: root._entered ? root._fadeMs : root._exitMs; easing.type: Easing.OutCubic } }

            RowLayout {
                id: exitRow
                anchors.centerIn: parent
                spacing: 2

                UI.Button {
                    iconName: "external-link"; iconSize: 13
                    fixedWidth: 28; fixedHeight: 28; radius: 14; variant: "subtle"
                    onClicked: {
                        if (root.mediaPath !== "") root.openExternalRequested(root.mediaPath);
                    }
                }

                Rectangle {
                    width: 1; height: 14
                    color: Theme.borderSubtle
                }

                UI.Button {
                    iconName: "close"; iconSize: 13
                    fixedWidth: 28; fixedHeight: 28; radius: 14; variant: "subtle"
                    onClicked: root.closeRequested()
                }
            }
        }

        // ZONE 3A: LEFT EDGE — PREVIOUS IN SEQUENCE
        Rectangle {
            id: prevEdgeBtn
            anchors.left: parent.left
            anchors.leftMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            width: 36; height: 36; radius: 18
            color: prevEdgeMouse.containsMouse ? Theme.cardHover : Qt.rgba(Theme.pillBg.r, Theme.pillBg.g, Theme.pillBg.b, 0.84)
            border.width: 1
            border.color: prevEdgeMouse.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.40) : Theme.borderSubtle
            clip: true
            opacity: (root._entered && root.totalCount > 1) ? 1.0 : 0.0
            visible: opacity > 0.01
            scale: prevEdgeMouse.pressed ? 0.92 : 1.0
            Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
            Behavior on border.color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: root._fadeMs; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: Math.max(60, Math.round(180 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Theme.reduceMotion ? Easing.OutCubic : Easing.OutBack; easing.overshoot: Theme.reduceMotion ? 0.0 : Theme.springOvershoot } }

            SvgIcon {
                anchors.centerIn: parent
                sourceName: "arrow-left"; iconSize: 15
                color: prevEdgeMouse.containsMouse ? Theme.text : Theme.textSub
            }

            MouseArea {
                id: prevEdgeMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.stepRequested(-1)
            }
        }

        // ZONE 3B: RIGHT EDGE — NEXT IN SEQUENCE
        Rectangle {
            id: nextEdgeBtn
            anchors.right: parent.right
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            width: 36; height: 36; radius: 18
            color: nextEdgeMouse.containsMouse ? Theme.cardHover : Qt.rgba(Theme.pillBg.r, Theme.pillBg.g, Theme.pillBg.b, 0.84)
            border.width: 1
            border.color: nextEdgeMouse.containsMouse ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.40) : Theme.borderSubtle
            clip: true
            opacity: (root._entered && root.totalCount > 1) ? 1.0 : 0.0
            visible: opacity > 0.01
            scale: nextEdgeMouse.pressed ? 0.92 : 1.0
            Behavior on color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
            Behavior on border.color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: root._fadeMs; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: Math.max(60, Math.round(180 / Math.max(0.1, Theme.speedMultiplier))); easing.type: Theme.reduceMotion ? Easing.OutCubic : Easing.OutBack; easing.overshoot: Theme.reduceMotion ? 0.0 : Theme.springOvershoot } }

            SvgIcon {
                anchors.centerIn: parent
                sourceName: "arrow-right"; iconSize: 15
                color: nextEdgeMouse.containsMouse ? Theme.text : Theme.textSub
            }

            MouseArea {
                id: nextEdgeMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.stepRequested(1)
            }
        }
    }
}
