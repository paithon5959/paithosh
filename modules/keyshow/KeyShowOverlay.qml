import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import qs

PanelWindow {
    id: overlay

    property var service: null

    property bool entered: false
    readonly property bool shown: entered && (service ? service.overlayVisible : false)
    readonly property string anchorEdge: service ? service.anchor : "bottom"
    readonly property int edgeMargin: service ? service.margin : 28
    readonly property int maxBarWidth: service ? service.maxWidth : 560
    readonly property int keyFontSize: service ? service.fontSize : 18
    readonly property var keyItems: service ? service.keyItems : []
    readonly property bool isChromatic: Theme.accent.hslSaturation >= 0.08

    Component.onCompleted: Qt.callLater(function() {
        overlay.entered = true;
    })

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "paithosh-keyshow"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"

    // 100% click-through
    mask: Region {}

    Item {
        id: stage
        anchors.fill: parent

        Rectangle {
            id: pill
            readonly property real padX: Math.max(12, Math.round(overlay.keyFontSize * 0.72))
            readonly property real padY: Math.max(8, Math.round(overlay.keyFontSize * 0.44))
            readonly property real targetW: Math.min(overlay.maxBarWidth, Math.max(56, keyRow.implicitWidth + padX * 2))
            readonly property real targetH: Math.max(40, keyRow.implicitHeight + padY * 2)

            width: targetW
            height: targetH
            radius: 16
            clip: true
            color: Theme.pillBg
            border.width: 1
            border.color: Theme.borderSubtle

            // Anchor positioning (4 edges + 4 corners)
            readonly property bool isLeft: overlay.anchorEdge === "left" || overlay.anchorEdge === "top-left" || overlay.anchorEdge === "bottom-left"
            readonly property bool isRight: overlay.anchorEdge === "right" || overlay.anchorEdge === "top-right" || overlay.anchorEdge === "bottom-right"
            readonly property bool isTop: overlay.anchorEdge === "top" || overlay.anchorEdge === "top-left" || overlay.anchorEdge === "top-right"
            readonly property bool isBottom: overlay.anchorEdge === "bottom" || overlay.anchorEdge === "bottom-left" || overlay.anchorEdge === "bottom-right"

            x: {
                if (isLeft) return overlay.edgeMargin;
                if (isRight) return Math.max(0, stage.width - width - overlay.edgeMargin);
                return Math.round((stage.width - width) / 2);
            }
            y: {
                if (isTop) return overlay.edgeMargin;
                if (isBottom) return Math.max(0, stage.height - height - overlay.edgeMargin);
                return Math.round((stage.height - height) / 2);
            }

            // Smooth enter/exit & resize (Zero Dead Animations)
            opacity: overlay.shown ? 1.0 : 0.0
            visible: opacity > 0.01
            scale: overlay.shown ? 1.0 : (Theme.reduceMotion ? 1.0 : 0.92)

            property real slideOffset: overlay.shown ? 0.0 : (Theme.reduceMotion ? 0.0 : 12.0)
            transform: Translate {
                x: pill.isLeft ? -pill.slideOffset : (pill.isRight ? pill.slideOffset : 0)
                y: pill.isTop ? -pill.slideOffset : (pill.isBottom ? pill.slideOffset : 0)
            }

            Behavior on width {
                NumberAnimation {
                    duration: Theme.reduceMotion ? 90 : Theme.smoothMs
                    easing.type: Easing.OutCubic
                }
            }
            Behavior on opacity {
                NumberAnimation {
                    duration: overlay.shown ? (Theme.reduceMotion ? 90 : Theme.smoothMs) : (Theme.reduceMotion ? 90 : Theme.smoothMs)
                    easing.type: Easing.OutCubic
                }
            }
            Behavior on scale {
                NumberAnimation {
                    duration: overlay.shown ? Theme.springMs : Theme.smoothMs
                    easing.type: overlay.shown && !Theme.reduceMotion ? Easing.OutBack : Easing.OutCubic
                    easing.overshoot: Theme.springOvershoot
                }
            }
            Behavior on slideOffset {
                NumberAnimation {
                    duration: overlay.shown ? Theme.springMs : Theme.smoothMs
                    easing.type: overlay.shown && !Theme.reduceMotion ? Easing.OutBack : Easing.OutCubic
                    easing.overshoot: Theme.springOvershoot
                }
            }

            Item {
                id: innerClip
                anchors.fill: parent
                anchors.leftMargin: pill.padX
                anchors.rightMargin: pill.padX
                clip: true

                RowLayout {
                    id: keyRow
                    anchors.verticalCenter: parent.verticalCenter
                    x: implicitWidth > innerClip.width ? (innerClip.width - implicitWidth) : Math.round((innerClip.width - implicitWidth) / 2)
                    spacing: 0

                    Repeater {
                        model: overlay.keyItems

                        delegate: Rectangle {
                            required property var modelData
                            readonly property bool isSpecial: !!modelData.special

                            Layout.preferredWidth: keyLabel.implicitWidth + (isSpecial ? Math.max(12, Math.round(overlay.keyFontSize * 0.65)) : 0)
                            Layout.preferredHeight: keyLabel.implicitHeight + (isSpecial ? 6 : 2)
                            Layout.leftMargin: isSpecial ? 4 : 0
                            Layout.rightMargin: isSpecial ? 4 : 0
                            Layout.alignment: Qt.AlignVCenter
                            radius: isSpecial ? 7 : 0
                            color: isSpecial ? Theme.surfaceRaised : "transparent"
                            border.width: isSpecial ? 1 : 0
                            border.color: isSpecial
                                ? (overlay.isChromatic ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.35) : Theme.borderSubtle)
                                : "transparent"

                            Text {
                                id: keyLabel
                                anchors.centerIn: parent
                                text: modelData.label || ""
                                color: isSpecial
                                    ? (overlay.isChromatic ? Theme.accent : Theme.text)
                                    : Theme.text
                                font.family: Theme.fontMono
                                font.pixelSize: isSpecial ? Math.max(11, overlay.keyFontSize - 2) : overlay.keyFontSize
                                font.weight: isSpecial ? Font.DemiBold : Font.Medium
                            }
                        }
                    }
                }
            }
        }
    }
}
