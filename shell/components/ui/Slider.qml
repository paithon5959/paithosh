import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import "../.."
import "../../services"
import "../common"

RowLayout {
    id: root

    property real from: 0
    property real to: 100
    property real value: 50
    property real stepSize: 0
    property string unit: "%"
    property string valueText: ""
    property bool showValue: true
    property int sliderWidth: 136
    property bool fillSlider: false
    property int decimals: 0
    property bool soundEnabled: true
    property string soundFile: ""
    property real _lastSfxValue: 0

    signal moved(real newVal)

    Component.onCompleted: _lastSfxValue = value
    onValueChanged: {
        if (!sl.pressed) _lastSfxValue = value;
    }

    spacing: 10
    opacity: enabled ? 1.0 : 0.38

    Slider {
        id: sl
        Layout.preferredWidth: root.fillSlider ? -1 : root.sliderWidth
        Layout.fillWidth: root.fillSlider
        implicitHeight: Math.max(22, Theme.sliderTrackHeight + 8)
        padding: 0
        from: root.from
        to: root.to
        value: root.value
        stepSize: root.stepSize
        activeFocusOnTab: root.enabled
        onMoved: {
            const d = Math.max(0, root.decimals);
            const nextVal = d > 0
                ? Math.round(value * Math.pow(10, d)) / Math.pow(10, d)
                : Math.round(value);
            const range = Math.max(0.0001, Math.abs(root.to - root.from));
            const threshold = root.stepSize > 0 ? root.stepSize * 0.5 : range * 0.02;
            const crossed = Math.abs(nextVal - root._lastSfxValue) >= threshold;
            const goingUp = nextVal > root._lastSfxValue;
            if (crossed) root._lastSfxValue = nextVal;

            if (root.soundEnabled && root.soundFile !== "") {
                if (crossed) SoundService.playFile(root.soundFile, goingUp ? 0.58 : 0.50, false);
                root.moved(nextVal);
                return;
            }
            SoundService._customSfxPlayed = false;
            root.moved(nextVal);
            if (root.soundEnabled && crossed && !SoundService._customSfxPlayed) {
                SoundService.playSliderTick(goingUp);
            }
        }

        HoverHandler {
            cursorShape: Qt.ArrowCursor
        }

        background: Item {
            x: sl.leftPadding
            y: sl.topPadding + sl.availableHeight / 2 - height / 2
            implicitWidth: root.sliderWidth
            implicitHeight: Theme.sliderTrackHeight
            width: sl.availableWidth
            height: Theme.sliderTrackHeight

            Rectangle {
                id: trackRect
                anchors.fill: parent
                radius: Math.round(height / 2)
                color: sl.hovered
                    ? Qt.tint(Theme.surfaceRaised, Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.06))
                    : Theme.surfaceRaised
                border.width: 1
                border.color: sl.pressed
                    ? Theme.accent
                    : (sl.hovered
                        ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42)
                        : Theme.borderSubtle)
                clip: true

                transform: Scale {
                    origin.x: trackRect.width / 2
                    origin.y: trackRect.height / 2
                    xScale: sl.pressed ? 1.01 : 1.0
                    yScale: sl.pressed ? 1.14 : 1.0
                    Behavior on xScale {
                        NumberAnimation {
                            duration: Theme.animMs(200, 90)
                            easing.type: Theme.reduceMotion ? Easing.OutCubic : Easing.OutBack
                            easing.overshoot: Theme.springOvershoot
                        }
                    }
                    Behavior on yScale {
                        NumberAnimation {
                            duration: Theme.animMs(200, 90)
                            easing.type: Theme.reduceMotion ? Easing.OutCubic : Easing.OutBack
                            easing.overshoot: Theme.springOvershoot
                        }
                    }
                }

                Behavior on color {
                    ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic }
                }
                Behavior on border.color {
                    ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic }
                }

                Item {
                    anchors.fill: parent
                    anchors.margins: 2
                    clip: true

                    Rectangle {
                        id: fillRect
                        height: parent.height
                        width: sl.visualPosition <= 0.001
                            ? 0
                            : Math.max(Math.min(parent.height, parent.width), Math.min(parent.width, sl.visualPosition * parent.width))
                        radius: Math.max(2, Math.round(height / 2))
                        clip: true
                        color: Theme.accent

                        ThemeGradientFill {
                            anchors.fill: parent
                            enabled: Theme.effectiveAccentGradient
                            color1: Theme.accent
                            colorMid: Theme.accentMid
                            color2: Theme.accent2
                            cornerRadius: fillRect.radius
                        }
                    }
                }
            }

            Rectangle {
                anchors.fill: trackRect
                anchors.margins: -2
                radius: trackRect.radius + 2
                color: "transparent"
                border.width: 1.5
                border.color: Theme.accent
                opacity: (sl.activeFocus && sl.focusReason !== Qt.MouseFocusReason) ? 0.85 : 0.0
                visible: opacity > 0.01
                Behavior on opacity {
                    NumberAnimation { duration: Theme.animMs(120, 90); easing.type: Easing.OutCubic }
                }
            }
        }

        handle: Item {
            implicitWidth: 0
            implicitHeight: 0
            width: 0
            height: 0
            visible: false
        }
    }

    Text {
        visible: root.showValue
        Layout.preferredWidth: root.valueText !== "" ? 64 : 44
        horizontalAlignment: Text.AlignRight
        text: root.valueText !== "" ? root.valueText : ((root.decimals > 0 ? Number(root.value).toFixed(root.decimals) : Math.round(root.value)) + root.unit)
        color: (sl.pressed || sl.hovered) ? Theme.text : Theme.textSub
        font.family: Theme.fontMono
        font.pixelSize: 11
        font.weight: (sl.pressed || sl.hovered) ? Font.DemiBold : Font.Normal
        elide: Text.ElideRight

        Behavior on color {
            ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic }
        }
    }
}
