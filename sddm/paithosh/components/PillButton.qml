import QtQuick
import QtQuick.Layouts
import ".."

Item {
    id: root

    property string text: ""
    property string iconName: ""
    property int iconSize: 14
    property bool active: false
    property bool subtle: false
    property bool danger: false
    property color textColorOverride: "transparent"
    property color bgOverride: "transparent"
    property int horizontalPadding: 12
    property int verticalPadding: 6
    property int fixedWidth: 0
    property int fixedHeight: 0
    property int radius: 10
    property int fontSize: 12
    property int fontWeight: Font.DemiBold
    property string fontFamily: SddmTheme.fontSans
    property bool fillWidth: false
    property bool alignLeft: false

    signal clicked()

    implicitWidth: fixedWidth > 0 ? fixedWidth : (contentRow.implicitWidth + horizontalPadding * 2)
    implicitHeight: fixedHeight > 0 ? fixedHeight : Math.max(28, contentRow.implicitHeight + verticalPadding * 2)
    Layout.fillWidth: fillWidth

    opacity: root.enabled ? 1.0 : 0.36
    scale: (root.enabled && mouseArea.pressed) ? 0.94 : 1.0

    Behavior on opacity {
        NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
    }
    Behavior on scale {
        NumberAnimation {
            duration: 180
            easing.type: Easing.OutBack
            easing.overshoot: SddmTheme.springOvershoot
        }
    }

    Rectangle {
        id: bg
        anchors.fill: parent
        radius: root.radius
        clip: true
        color: {
            if (root.danger && root.active) {
                return (root.enabled && mouseArea.containsMouse) ? Qt.darker(SddmTheme.danger, 1.12) : SddmTheme.danger;
            }
            if (root.active) return SddmTheme.accent;
            if (root.enabled && mouseArea.containsMouse) {
                if (root.danger) return Qt.rgba(SddmTheme.danger.r, SddmTheme.danger.g, SddmTheme.danger.b, 0.18);
                return root.subtle ? SddmTheme.cardBg : SddmTheme.cardHover;
            }
            if (root.bgOverride.a > 0) return root.bgOverride;
            return root.subtle ? "transparent" : SddmTheme.cardBg;
        }
        border.width: (root.subtle && (!root.enabled || !mouseArea.containsMouse) && !root.active) ? 0 : (root.active && !root.danger ? 0 : 1)
        border.color: {
            if (root.danger && root.active) return SddmTheme.danger;
            if (root.danger) return Qt.rgba(SddmTheme.danger.r, SddmTheme.danger.g, SddmTheme.danger.b, 0.35);
            if (root.subtle && mouseArea.containsMouse && root.enabled) return SddmTheme.borderSubtle;
            return Qt.rgba(SddmTheme.text.r, SddmTheme.text.g, SddmTheme.text.b, 0.08);
        }

        Behavior on color {
            ColorAnimation { duration: 160; easing.type: Easing.OutCubic }
        }
        Behavior on border.color {
            ColorAnimation { duration: 160; easing.type: Easing.OutCubic }
        }

        RowLayout {
            id: contentRow
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: root.alignLeft ? parent.left : undefined
            anchors.right: root.alignLeft ? parent.right : undefined
            anchors.leftMargin: root.alignLeft ? root.horizontalPadding : 0
            anchors.rightMargin: root.alignLeft ? root.horizontalPadding : 0
            anchors.horizontalCenter: root.alignLeft ? undefined : parent.horizontalCenter
            spacing: (root.iconName !== "" && root.text !== "") ? 8 : 0

            SvgIcon {
                visible: root.iconName !== ""
                sourceName: root.iconName
                iconSize: root.iconSize
                color: {
                    if (root.textColorOverride.a > 0) return root.textColorOverride;
                    if (root.danger) return root.active ? SddmTheme.text : SddmTheme.dangerText;
                    if (root.active) return SddmTheme.accentFg;
                    return SddmTheme.text;
                }
            }

            Text {
                visible: root.text !== ""
                Layout.fillWidth: root.alignLeft
                Layout.minimumWidth: 0
                text: root.text
                elide: Text.ElideRight
                color: {
                    if (root.textColorOverride.a > 0) return root.textColorOverride;
                    if (root.danger) return root.active ? SddmTheme.text : SddmTheme.dangerText;
                    if (root.active) return SddmTheme.accentFg;
                    return SddmTheme.text;
                }
                font.family: root.fontFamily
                font.pixelSize: root.fontSize
                font.weight: root.fontWeight
            }
        }
    }

    MouseArea {
        id: mouseArea
        anchors.fill: parent
        enabled: root.enabled
        hoverEnabled: true
        cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: root.clicked()
    }
}
