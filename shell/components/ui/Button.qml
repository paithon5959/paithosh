import QtQuick
import QtQuick.Layouts
import "../.."
import "../../services"
import "../common"

Item {
    id: root

    property string text: ""
    property string iconName: ""
    property int iconSize: 13
    property string variant: "secondary" // "primary" | "secondary" | "subtle" | "danger"
    property bool active: false
    property bool subtle: false
    property bool danger: false
    property color textColorOverride: "transparent"
    property color bgOverride: "transparent"
    property int horizontalPadding: 12
    property int verticalPadding: 6
    property int fixedWidth: 0
    property int fixedHeight: Theme.controlHeight
    property int radius: Theme.radiusControl
    property int fontSize: 12
    property string fontFamily: Theme.fontSans
    property bool fillWidth: false
    property bool soundEnabled: true
    property string soundFile: ""

    readonly property bool _isDanger: danger || variant === "danger"
    readonly property bool _isPrimary: (variant === "primary" || active) && !subtle
    readonly property bool _isSubtle: subtle || (variant === "subtle" && !active)

    signal clicked()

    function _triggerClick() {
        if (!root.enabled) return;
        if (root.soundEnabled && root.soundFile !== "") {
            SoundService.playFile(root.soundFile, 0.62, false);
            root.clicked();
            return;
        }
        SoundService._customSfxPlayed = false;
        root.clicked();
        if (root.soundEnabled && !SoundService._customSfxPlayed) {
            SoundService.playButtonClick();
        }
    }

    implicitWidth: fixedWidth > 0 ? fixedWidth : (contentRow.implicitWidth + horizontalPadding * 2)
    implicitHeight: fixedHeight > 0 ? fixedHeight : Math.max(Theme.controlHeight - 2, contentRow.implicitHeight + verticalPadding * 2)
    Layout.fillWidth: fillWidth
    activeFocusOnTab: root.enabled

    opacity: root.enabled ? 1.0 : 0.36
    scale: (root.enabled && mouseArea.pressed) ? Theme.pressScaleBtn : 1.0

    Keys.onSpacePressed: (event) => {
        if (root.enabled) {
            root._triggerClick();
            event.accepted = true;
        }
    }
    Keys.onReturnPressed: (event) => {
        if (root.enabled) {
            root._triggerClick();
            event.accepted = true;
        }
    }
    Keys.onEnterPressed: (event) => {
        if (root.enabled) {
            root._triggerClick();
            event.accepted = true;
        }
    }

    Behavior on opacity {
        NumberAnimation { duration: Theme.animMs(150, 90); easing.type: Easing.OutCubic }
    }
    Behavior on scale {
        NumberAnimation {
            duration: Theme.animMs(180, 90)
            easing.type: Theme.reduceMotion ? Easing.OutCubic : Easing.OutBack
            easing.overshoot: Theme.springOvershoot
        }
    }

    Rectangle {
        id: bg
        anchors.fill: parent
        radius: root.radius
        clip: true
        color: {
            if (root._isDanger) {
                if (root.active || root.variant === "primary") {
                    return (root.enabled && mouseArea.containsMouse) ? Qt.darker(Theme.danger, 1.12) : Theme.danger;
                }
                if (root.enabled && mouseArea.containsMouse) return Theme.danger;
                return Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.10);
            }
            if (root._isPrimary) return Theme.accent;
            if (root.enabled && mouseArea.containsMouse) {
                if (root._isSubtle) return Theme.cardBg;
                return Qt.tint(Theme.surfaceRaised, Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.08));
            }
            if (root.bgOverride.a > 0) return root.bgOverride;
            if (root._isSubtle) return "transparent";
            return Theme.surfaceRaised;
        }
        border.width: (root._isSubtle && (!root.enabled || !mouseArea.containsMouse) && !root._isPrimary && !root._isDanger) ? 0 : ((root._isPrimary && !root._isDanger) ? 0 : 1)
        border.color: {
            if (root._isDanger) {
                if (root.active || root.variant === "primary") {
                    return (root.enabled && mouseArea.containsMouse) ? Qt.darker(Theme.danger, 1.12) : Theme.danger;
                }
                if (root.enabled && mouseArea.containsMouse) return Theme.danger;
                return Qt.rgba(Theme.danger.r, Theme.danger.g, Theme.danger.b, 0.35);
            }
            if (root.enabled && mouseArea.containsMouse) {
                return Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.42);
            }
            return Theme.borderSubtle;
        }

        Behavior on color {
            ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic }
        }
        Behavior on border.color {
            ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic }
        }

        ThemeGradientFill {
            anchors.fill: parent
            enabled: root._isPrimary && !root._isDanger && Theme.effectiveAccentGradient
            color1: Theme.accent
            colorMid: Theme.accentMid
            color2: Theme.accent2
            cornerRadius: root.radius
        }

        RowLayout {
            id: contentRow
            anchors.centerIn: parent
            width: Math.min(implicitWidth, Math.max(0, parent.width - (root.fixedWidth > 0 ? 4 : root.horizontalPadding * 2)))
            spacing: (root.iconName !== "" && root.text !== "") ? 6 : 0

            SvgIcon {
                visible: root.iconName !== ""
                sourceName: root.iconName
                iconSize: root.iconSize
                color: label.color
                Layout.alignment: Qt.AlignVCenter
            }

            Text {
                id: label
                visible: root.text !== ""
                text: root.text
                font.family: root.fontFamily
                font.pixelSize: root.fontSize
                font.weight: Font.DemiBold
                color: {
                    if (root.textColorOverride.a > 0) return root.textColorOverride;
                    if (root._isDanger) {
                        return (root.active || root.variant === "primary" || (root.enabled && mouseArea.containsMouse))
                            ? Theme.fgOn(Theme.danger)
                            : Theme.dangerText;
                    }
                    if (root._isPrimary) return Theme.accentFg;
                    return Theme.text;
                }
                Behavior on color {
                    ColorAnimation { duration: Theme.hoverMs; easing.type: Easing.OutCubic }
                }
                elide: Text.ElideRight
                Layout.fillWidth: root.fillWidth
                Layout.minimumWidth: 0
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
        }

        Rectangle {
            anchors.fill: parent
            radius: root.radius
            color: "transparent"
            border.width: 1.5
            border.color: Theme.accent
            opacity: (root.activeFocus && root.focusReason !== Qt.MouseFocusReason) ? 0.85 : 0.0
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: Theme.animMs(120, 90); easing.type: Easing.OutCubic } }
        }
    }

    MouseArea {
        id: mouseArea
        anchors.fill: parent
        enabled: root.enabled
        hoverEnabled: true
        cursorShape: Qt.ArrowCursor
        onClicked: root._triggerClick()
    }
}
