import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import "../.."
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

    signal moved(real newVal)

    spacing: 10
    opacity: enabled ? 1.0 : 0.38

    Slider {
        id: sl
        Layout.preferredWidth: root.fillSlider ? -1 : root.sliderWidth
        Layout.fillWidth: root.fillSlider
        implicitHeight: 22
        padding: 0
        from: root.from
        to: root.to
        value: root.value
        stepSize: root.stepSize
        onMoved: {
            const d = Math.max(0, root.decimals);
            if (d > 0) {
                const f = Math.pow(10, d);
                root.moved(Math.round(value * f) / f);
            } else {
                root.moved(Math.round(value));
            }
        }

        HoverHandler {
            cursorShape: Qt.ArrowCursor
        }

        background: Rectangle {
            x: sl.leftPadding
            y: sl.topPadding + sl.availableHeight / 2 - height / 2
            implicitWidth: root.sliderWidth
            implicitHeight: Theme.sliderTrackHeight
            width: sl.availableWidth
            height: Theme.sliderTrackHeight
            radius: Math.round(height / 2)
            color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.14)
            clip: true

            Rectangle {
                width: Math.max(0, Math.min(parent.width, sl.visualPosition * parent.width))
                height: parent.height
                radius: parent.radius
                clip: true
                color: Theme.accent

                ThemeGradientFill {
                    anchors.fill: parent
                    enabled: Theme.effectiveAccentGradient
                    color1: Theme.accent
                    colorMid: Theme.accentMid
                    color2: Theme.accent2
                    cornerRadius: parent.radius
                }
            }
        }

        handle: Rectangle {
            x: sl.leftPadding + sl.visualPosition * (sl.availableWidth - width)
            y: sl.topPadding + sl.availableHeight / 2 - height / 2
            implicitWidth: Theme.sliderHandleSize
            implicitHeight: Theme.sliderHandleSize
            width: Theme.sliderHandleSize
            height: Theme.sliderHandleSize
            radius: Math.round(Theme.sliderHandleSize / 2)
            color: Theme.accent
            border.width: 1
            border.color: Qt.rgba(0, 0, 0, 0.45)
            scale: sl.pressed ? 1.18 : (sl.hovered ? 1.08 : 1.0)
            Behavior on scale {
                NumberAnimation {
                    duration: Theme.animMs(140, 90)
                    easing.type: Theme.reduceMotion ? Easing.OutCubic : Easing.OutBack
                    easing.overshoot: Theme.springOvershoot
                }
            }
        }
    }

    Text {
        visible: root.showValue
        Layout.preferredWidth: root.valueText !== "" ? 64 : 44
        horizontalAlignment: Text.AlignRight
        text: root.valueText !== "" ? root.valueText : ((root.decimals > 0 ? Number(root.value).toFixed(root.decimals) : Math.round(root.value)) + root.unit)
        color: Theme.textSub
        font.family: Theme.fontMono
        font.pixelSize: 11
        elide: Text.ElideRight
    }
}
