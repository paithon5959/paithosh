import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import qs
import qs.components.common
import qs.components.ui as UI

PanelWindow {
    id: overlay

    property var service: null

    readonly property bool shown: service ? service.overlayVisible : false
    readonly property bool isPinned: service ? service.pinned : false
    readonly property real boxOpacity: service ? service.overlayOpacity : 0.94

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "paithosh-translator"
    WlrLayershell.keyboardFocus: isPinned ? WlrKeyboardFocus.None : WlrKeyboardFocus.OnDemand
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"

    // In pinned mode, only the floating toolbar accepts input so the desktop stays interactive
    mask: isPinned ? pinnedMask : null

    Region {
        id: pinnedMask
        item: toolbarCard
    }

    FocusScope {
        id: rootScope
        anchors.fill: parent
        focus: !overlay.isPinned
        opacity: overlay.shown ? 1.0 : 0.0
        visible: opacity > 0.01

        Behavior on opacity {
            NumberAnimation {
                duration: Theme.smoothMs
                easing.type: Easing.OutCubic
            }
        }

        Keys.onEscapePressed: function(event) {
            if (overlay.service) {
                overlay.service.dismissOverlay();
                event.accepted = true;
            }
        }

        Keys.onPressed: function(event) {
            if (!overlay.service) return;
            const mods = event.modifiers & ~Qt.KeypadModifier;
            if (mods !== Qt.NoModifier && mods !== Qt.ControlModifier) return;
            if (event.key === Qt.Key_C) {
                overlay.service.copyAll();
                event.accepted = true;
            } else if (event.key === Qt.Key_P) {
                overlay.service.togglePin();
                event.accepted = true;
            } else if (event.key === Qt.Key_R) {
                overlay.service.recapture();
                event.accepted = true;
            }
        }

        // One-shot backdrop: subtle dim + click outside to dismiss
        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, overlay.isPinned ? 0.0 : 0.14)
            Behavior on color { ColorAnimation { duration: Theme.smoothMs; easing.type: Easing.OutCubic } }

            MouseArea {
                anchors.fill: parent
                enabled: !overlay.isPinned
                onClicked: {
                    if (overlay.service) overlay.service.dismissOverlay();
                }
            }
        }

        // Pinned region frame indicator
        Rectangle {
            visible: overlay.isPinned && overlay.service && overlay.service.regionWidth > 0
            x: overlay.service ? overlay.service.offsetX : 0
            y: overlay.service ? overlay.service.offsetY : 0
            width: overlay.service ? overlay.service.regionWidth : 0
            height: overlay.service ? overlay.service.regionHeight : 0
            radius: 10
            color: "transparent"
            border.width: 1.5
            border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.55)
        }

        // Translated text blocks overlaid at exact OCR bounding boxes
        Repeater {
            model: overlay.service ? overlay.service.blocks : []

            delegate: Item {
                id: blockWrap
                required property var modelData

                x: (overlay.service ? overlay.service.offsetX : 0) + (modelData.x || 0) - 3
                y: (overlay.service ? overlay.service.offsetY : 0) + (modelData.y || 0) - 2
                width: Math.max(32, (modelData.w || 40) + 6)
                height: Math.max(20, (modelData.h || 20) + 4)
                z: blockMouse.containsMouse ? 20 : 5

                Rectangle {
                    id: blockBg
                    anchors.fill: parent
                    radius: 5
                    clip: true
                    color: modelData.bgHex || Theme.pillBg
                    opacity: overlay.boxOpacity
                    border.width: blockMouse.containsMouse ? 1.5 : 0
                    border.color: Theme.accent
                    scale: blockMouse.pressed ? 0.96 : 1.0

                    Behavior on border.width { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }
                    Behavior on scale { enabled: !Theme.reduceMotion; NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: Theme.springOvershoot } }

                    Text {
                        anchors.fill: parent
                        anchors.leftMargin: 4
                        anchors.rightMargin: 4
                        anchors.topMargin: 1
                        anchors.bottomMargin: 1
                        text: modelData.trans || modelData.orig || ""
                        color: modelData.fgHex || Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: modelData.fontSize || 13
                        fontSizeMode: Text.Fit
                        minimumPixelSize: 9
                        verticalAlignment: Text.AlignVCenter
                        wrapMode: Text.WordWrap
                        elide: Text.ElideRight
                    }
                }

                // Hover tooltip showing original text
                Rectangle {
                    id: origTip
                    anchors.bottom: parent.top
                    anchors.bottomMargin: 6
                    anchors.left: parent.left
                    width: Math.min(360, origText.implicitWidth + 18)
                    height: origText.implicitHeight + 10
                    radius: 8
                    clip: true
                    color: Theme.pillBg
                    border.width: 1
                    border.color: Theme.borderSubtle
                    opacity: blockMouse.containsMouse && !overlay.isPinned ? 1.0 : 0.0
                    visible: opacity > 0.01

                    Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic } }

                    Text {
                        id: origText
                        anchors.centerIn: parent
                        width: Math.min(342, implicitWidth)
                        text: modelData.orig || ""
                        color: Theme.textSub
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        elide: Text.ElideRight
                    }
                }

                MouseArea {
                    id: blockMouse
                    anchors.fill: parent
                    enabled: !overlay.isPinned
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (overlay.service) {
                            overlay.service.copyText(modelData.trans || modelData.orig, "Copied block");
                        }
                    }
                }
            }
        }

        // Floating compact control toolbar
        Rectangle {
            id: toolbarCard
            readonly property real anchorX: overlay.service && overlay.service.regionWidth > 0
                ? Math.max(16, Math.min(parent.width - width - 16, overlay.service.offsetX + (overlay.service.regionWidth - width) / 2))
                : (parent.width - width) / 2
            readonly property real anchorY: overlay.service && overlay.service.regionHeight > 0
                ? Math.max(16, Math.min(parent.height - height - 16, overlay.service.offsetY + overlay.service.regionHeight + 12))
                : (parent.height - height - 48)

            x: anchorX
            y: anchorY
            z: 50
            width: toolbarRow.implicitWidth + 16
            height: 44
            radius: 14
            clip: true
            color: Theme.pillBg
            border.width: 1
            border.color: Theme.borderSubtle

            RowLayout {
                id: toolbarRow
                anchors.centerIn: parent
                spacing: 6

                UI.Button {
                    text: "Copy All"
                    iconName: "copy"
                    variant: "secondary"
                    onClicked: if (overlay.service) overlay.service.copyAll()
                }

                UI.Button {
                    text: overlay.isPinned ? "Unpin" : "Pin Live"
                    iconName: overlay.isPinned ? "pause" : "play"
                    variant: overlay.isPinned ? "primary" : "secondary"
                    onClicked: if (overlay.service) overlay.service.togglePin()
                }

                UI.Button {
                    text: "Refresh"
                    iconName: "refresh"
                    variant: "subtle"
                    onClicked: if (overlay.service) overlay.service.recapture()
                }

                UI.Button {
                    text: "Close"
                    iconName: "close"
                    variant: "danger"
                    onClicked: if (overlay.service) overlay.service.dismissOverlay()
                }
            }
        }
    }
}
