import QtQuick
import QtQuick.Layouts
import "../.."
import "../common"

ColumnLayout {
    id: root

    property real value: 0
    property real maxValue: 0
    property string tone: "accent" // "accent" | "ok" | "info" | "warn" | "danger"
    property bool indeterminate: false
    property string label: ""
    property bool showPercent: false
    property int barHeight: Theme.progressHeight
    property color trackColor: Theme.cardBg

    readonly property real normalizedValue: {
        const raw = Number(value || 0);
        if (!isFinite(raw) || raw <= 0) return 0.0;
        const norm = maxValue > 0 ? (raw / maxValue) : (raw > 1.0 ? (raw / 100.0) : raw);
        return Math.max(0.0, Math.min(1.0, norm));
    }

    readonly property color fillColor: {
        if (tone === "ok") return Theme.ok;
        if (tone === "info") return Theme.info;
        if (tone === "warn") return Theme.warn;
        if (tone === "danger") return Theme.danger;
        return Theme.accent;
    }

    readonly property color labelTint: {
        if (tone === "danger") return Theme.dangerText;
        return fillColor;
    }

    Layout.fillWidth: true
    spacing: (label !== "" || showPercent) ? 5 : 0
    opacity: enabled ? 1.0 : 0.38

    RowLayout {
        visible: root.label !== "" || root.showPercent
        Layout.fillWidth: true
        spacing: 8

        Text {
            visible: root.label !== ""
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            text: root.label
            color: Theme.textSub
            font.family: Theme.fontSans
            font.pixelSize: 11
            elide: Text.ElideRight
        }

        Item {
            visible: root.label === "" && root.showPercent
            Layout.fillWidth: true
        }

        Text {
            visible: root.showPercent && !root.indeterminate
            text: Math.round(root.normalizedValue * 100) + "%"
            color: root.labelTint
            font.family: Theme.fontMono
            font.pixelSize: 11
            font.weight: Font.DemiBold
        }
    }

    Rectangle {
        id: track
        Layout.fillWidth: true
        implicitWidth: 160
        implicitHeight: root.barHeight
        height: root.barHeight
        radius: Math.max(2, Math.ceil(root.barHeight / 2))
        color: root.trackColor
        clip: true

        Rectangle {
            id: fillBar
            height: parent.height
            radius: parent.radius
            clip: true
            color: root.fillColor

            x: root.indeterminate ? (-fillBar.width + _indetPhase * (track.width + fillBar.width)) : 0
            width: root.indeterminate
                ? Math.max(24, track.width * 0.32)
                : (root.normalizedValue <= 0.001 ? 0 : Math.max(parent.height, track.width * Math.max(0.04, root.normalizedValue)))

            property real _indetPhase: 0

            Behavior on width {
                enabled: !root.indeterminate
                NumberAnimation { duration: Theme.animMs(240, 90); easing.type: Easing.OutCubic }
            }

            SequentialAnimation on _indetPhase {
                running: root.indeterminate && root.visible && !Theme.reduceMotion
                loops: Animation.Infinite
                NumberAnimation {
                    from: 0.0
                    to: 1.0
                    duration: Math.max(400, Math.round(1150 / Math.max(0.1, Theme.speedMultiplier)))
                    easing.type: Easing.InOutCubic
                }
            }

            ThemeGradientFill {
                anchors.fill: parent
                enabled: root.tone === "accent" && Theme.effectiveAccentGradient
                color1: Theme.accent
                colorMid: Theme.accentMid
                color2: Theme.accent2
                cornerRadius: fillBar.radius
            }
        }
    }
}
